"""
Benchmark harness for the Wasserstein.jl binding (issue #22, umbrella #14).

Two measurements on the fixed local machine (docs/benchmarks.md "Environment"):

1. **Binding overhead.** Steady-state per-call time of `wasserstein()` on
   uniform histograms against the cdylib solve on the same inputs, timed
   in-process: the raw `ccall` to `wasserstein_distance` with the binding's
   Julia-side wrapper excluded (pre-built shape arrays and output ref). The
   difference is the binding's per-call cost; a scalar-floor probe — a
   single-cell histogram, a trivial problem inside the core — bounds the
   fixed portion. The recorded issue #20 core medians are printed alongside
   as a cross-process reference (the issue #14 note: Julia can time the
   core in-process, so no cross-reference is needed for the overhead claim).

2. **Exact-solver comparison** on identical inputs: histograms expanded to
   mass-weighted supports at sizes the competitors can handle (per run):

   - `ExactOptimalTransport.jl` + `Tulip` — independent pure-Julia exact
     EMD, dense bipartite formulation with an explicit Manhattan cost
     matrix (the LP interior-point method makes the value approximate; the
     agreement tolerance is asserted, not exact).
   - `PythonOT.jl` — POT via Julia (`ot.lp.emd2`, network simplex, the
     same solver as the Python harness); an interop reference, labelled
     as such, not an independent implementation. Matches our value
     exactly at every size.

   Both competitors work on the expanded support, not the core's
   (d+1)-partite construction — a formulation difference, noted in results.

Profile via ``WASSERSTEIN_BENCH_PROFILE`` (environment, else the
repository-root ``.env``; ``quick`` or ``full``, default ``full``; an
unrecognized value is a hard error) — the repository-wide benchmark
convention (docs/benchmarks.md "Profiles").

Timing uses BenchmarkTools trials (warm-up call, then samples until a
5 s budget or 10 000 samples; the median is reported).

Prerequisite for the PythonOT.jl column: a Python with POT installed,
pointed at by PyCall, e.g.::

    cd bindings/julia/benchmarks
    uv venv .venv && uv pip install --python .venv/bin/python pot
    PYTHON=\$PWD/.venv/bin/python julia --project=. -e 'using Pkg; Pkg.build("PyCall")'

Run from a clean checkout::

    cd bindings/julia/benchmarks
    julia --project=. bench.jl                               # full profile
    WASSERSTEIN_BENCH_PROFILE=quick julia --project=. bench.jl
"""
module WassersteinBenchmarks

using BenchmarkTools: median, @benchmark
using Dates: today
using ExactOptimalTransport: emd2 as eot_emd2
using Pkg
using PyCall
using PythonOT: emd2 as pythonot_emd2
using Random: MersenneTwister, shuffle
using Tulip
using Wasserstein: Wasserstein, wasserstein

export main

#: Fraction of grid cells carrying mass in the comparison histograms
#: (the `sparse` mass pattern of the issue #20 core sweep).
const DENSITY = 0.1

#: Fixed generator seed: comparison inputs are reproducible across runs.
const SEED = 21

#: Repository root (the harness lives in `bindings/julia/benchmarks/`).
const REPO_ROOT = normpath(joinpath(@__DIR__, "..", "..", "..", ".."))

#: Per-profile measurement plans. Overhead sizes are uniform histograms;
#: comparison sizes are grid sizes whose sparse expansion lands at sizes
#: the competitors can handle (recorded per run in docs/benchmarks.md).
const PROFILES = Dict(
    "quick" => (overhead = [(1, 64), (2, 16)], compare = [(1, 1024), (2, 32), (3, 10)]),
    "full" => (
        overhead = [(1, 64), (1, 4096), (2, 16), (2, 128)],
        compare = [(1, 4096), (2, 64), (3, 16)],
    ),
)

#: Core end-to-end medians for uniform histograms, recorded from the
#: issue #20 full-profile criterion run (docs/benchmarks.md "Results").
#: Same machine and inputs — a cross-process reference, not needed for
#: the in-process overhead claim.
const CORE_E2E = Dict(
    (1, 64) => ("82.0 µs", 82.0e-6),
    (1, 4096) => ("2.14 s", 2.14),
    (2, 16) => ("705 µs", 705e-6),
    (2, 128) => ("587 ms", 587e-3),
)

# Relative agreement of the Tulip interior-point cost with the exact
# optimum; POT (network simplex) matches to float rounding.
const EOT_TOLERANCE = 1e-6

"""
    read_profile() -> String

Resolve `WASSERSTEIN_BENCH_PROFILE`: environment, else the repository-root
`.env`, else `"full"`. An unrecognized value is a hard error.
"""
function read_profile()
    value = get(ENV, "WASSERSTEIN_BENCH_PROFILE", nothing)
    if value === nothing
        env_file = joinpath(REPO_ROOT, ".env")
        if isfile(env_file)
            for line in eachline(env_file)
                eq = findfirst(==('='), line)
                eq === nothing && continue
                strip(line[1:prevind(line, eq)]) == "WASSERSTEIN_BENCH_PROFILE" || continue
                value = strip(line[nextind(line, eq):end])
            end
        end
    end
    value === nothing && return "full"
    value in keys(PROFILES) ||
        error("unrecognized WASSERSTEIN_BENCH_PROFILE=$value (expected quick or full)")
    return value
end

"""
    uniform_histogram(dimension, size) -> Array{Float64}

All cells carry mass 1.0 (the issue #20 `uniform` pattern).
"""
function uniform_histogram(dimension::Int, size::Int)
    return fill(1.0, ntuple(_ -> size, dimension))
end

"""
    sparse_pair(dimension, size, seed) -> (left, right)

A balanced pair on a shared `DENSITY` support with integer masses.

Masses are integers and the right side permutes the left's masses within
the support, so both totals are exactly equal (integer arithmetic in f64) —
the issue #14 lesson from #21: fractional masses make the two float sums
drift apart by rounding, which the solver's exact conservation rejects.
"""
function sparse_pair(dimension::Int, size::Int, seed::Int)
    rng = MersenneTwister(seed)
    shape = ntuple(_ -> size, dimension)
    support = rand(rng, shape...) .< DENSITY
    masses = rand(rng, 1:10, count(support))
    left = zeros(shape...)
    left[support] = masses
    right = zeros(shape...)
    right[support] = shuffle(rng, masses)
    return left, right
end

"""
    expand(histogram) -> (points, masses)

Mass-weighted support: the coordinates and masses of the nonzero cells, in
column-major order (the order of the FFI's flat buffers).
"""
function expand(histogram::AbstractArray{Float64})
    indices = findall(!iszero, histogram)
    return Tuple.(indices), histogram[indices]
end

"""
    cityblock_matrix(points_left, points_right) -> Matrix{Float64}

Manhattan (L1) ground cost between two point sets: `C[i, j]` is the sum of
absolute coordinate differences — the core's ground cost on grid cells.
"""
function cityblock_matrix(points_left::AbstractVector, points_right::AbstractVector)
    C = zeros(length(points_left), length(points_right))
    for k in 1:length(points_left[1])
        C .+= abs.(coord(points_left, k) .- transpose(coord(points_right, k)))
    end
    return C
end

coord(points, k) = [p[k] for p in points]

"""
    fmt_seconds(seconds) -> String

Human-readable duration, matching the Python harness's formatting:
µs below 1 ms, ms below 1 s, s above.
"""
function fmt_seconds(seconds::Real)
    if seconds < 1e-3
        return string(round(seconds * 1e6; digits = 1), " µs")
    elseif seconds < 1.0
        return string(round(seconds * 1e3; digits = 1), " ms")
    else
        return string(round(seconds; digits = 2), " s")
    end
end

"""
    measure(f) -> Float64

Steady-state per-call wall time of `f` in seconds: the median of a
BenchmarkTools trial (one warm-up evaluation, then samples until a 5 s
budget or 10 000 samples). BenchmarkTools reports nanoseconds.
"""
function measure(f::Function)
    return median(@benchmark ($f)()).time / 1e9
end

"""
    cdylib_solve(left, right, left_shape, right_shape, out) -> Float64

The raw `ccall` the binding makes, minus the binding's Julia-side wrapper:
the shape arrays and the output ref are pre-built, so the measured region
is the FFI call itself (the cdylib's validation, graph construction, and
min-cost max-flow solve).
"""
function cdylib_solve(
    left::Array{Float64},
    right::Array{Float64},
    left_shape::Vector{Cint},
    right_shape::Vector{Cint},
    out::Ref{Cdouble},
)
    status = ccall(
        (:wasserstein_distance, Wasserstein._LIB),
        Cuint,
        (Ptr{Cdouble}, Ptr{Cint}, Cint, Ptr{Cdouble}, Ptr{Cint}, Cint, Ptr{Cdouble}),
        pointer(left),
        left_shape,
        ndims(left),
        pointer(right),
        right_shape,
        ndims(right),
        out,
    )
    status == 0 || error("cdylib solve failed with status $status")
    return out[]
end

"""
    compare_pair(left, right) -> Comparison

Timed values and per-call times of the three solvers on one histogram
pair, with the agreement asserts: our binding against both competitors.
"""
struct Comparison
    ours::Float64
    eot::Float64
    pot::Float64
    ours_time::Float64
    eot_time::Float64
    pot_time::Float64
end

function compare_pair(left::AbstractArray{Float64}, right::AbstractArray{Float64})
    points_left, mass_left = expand(left)
    points_right, mass_right = expand(right)
    cost = cityblock_matrix(points_left, points_right)

    ours_time = measure(() -> wasserstein(left, right))
    eot_time = measure(() -> eot_emd2(mass_left, mass_right, cost, Tulip.Optimizer()))
    pot_time = measure(() -> pythonot_emd2(mass_left, mass_right, cost))

    ours = wasserstein(left, right)
    eot = eot_emd2(mass_left, mass_right, cost, Tulip.Optimizer())
    pot = pythonot_emd2(mass_left, mass_right, cost)

    # POT's network simplex is exact: float rounding is the only gap.
    @assert abs(ours - pot) <= 1e-6 * max(1.0, abs(ours)) "POT disagrees: $pot vs $ours"
    # Tulip's interior-point method stops at an optimality tolerance, so
    # its cost is approximate; the gap must stay within the assert bound.
    @assert abs(ours - eot) <= EOT_TOLERANCE * max(1.0, abs(ours)) "EOT disagrees: $eot vs $ours"

    return Comparison(ours, eot, pot, ours_time, eot_time, pot_time)
end

function bench_overhead(plan)
    # The scalar floor: a single-cell histogram is a trivial problem inside
    # the core, so this is the binding's fixed per-call cost with no solve.
    scalar = [5.0]
    floor = measure(() -> wasserstein(scalar, scalar))

    lines = [
        "Fixed per-call binding cost (scalar floor, median of a BenchmarkTools trial): " *
        fmt_seconds(floor),
        "",
        "| d | n | cells | binding (median) | cdylib solve (median) | binding overhead | core e2e (recorded, #20) |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for (dimension, n) in plan.overhead
        left = uniform_histogram(dimension, n)
        right = copy(left)
        binding = measure(() -> wasserstein(left, right))
        # Pre-built wrapper state: the measured region is the FFI call only.
        left_shape = Cint[reverse(Base.size(left))...]
        right_shape = Cint[reverse(Base.size(right))...]
        out = Ref{Cdouble}(0)
        cdylib = measure(() -> cdylib_solve(left, right, left_shape, right_shape, out))
        core = get(CORE_E2E, (dimension, n), nothing)
        core_text = core === nothing ? "not recorded" : string(core[1], " (#20)")
        push!(
            lines,
            "| $dimension | $n | $(n^dimension) | $(fmt_seconds(binding)) " *
            "| $(fmt_seconds(cdylib)) | $(fmt_seconds(binding - cdylib)) | $core_text |",
        )
    end
    return lines
end

function fmt_value(value::Real)
    return string(round(value; sigdigits = 6))
end

function bench_comparison(plan)
    lines = [
        "| d | n | support pts/side | ours | ExactOptimalTransport+Tulip | PythonOT (POT) |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for (dimension, n) in plan.compare
        left, right = sparse_pair(dimension, n, SEED)
        result = compare_pair(left, right)
        points, _ = expand(left)
        push!(
            lines,
            "| $dimension | $n | $(length(points)) " *
            "| $(fmt_value(result.ours)) / $(fmt_seconds(result.ours_time)) " *
            "| $(fmt_value(result.eot)) / $(fmt_seconds(result.eot_time)) " *
            "| $(fmt_value(result.pot)) / $(fmt_seconds(result.pot_time)) |",
        )
    end
    return lines
end

function pkg_version(name::String)
    for (_, info) in Pkg.dependencies()
        info.name === name && return string(info.version)
    end
    return "n/a"
end

function pot_version()
    python = PyCall.python
    return readchomp(`$python -c "import ot; print(ot.__version__)"`)
end

function environment_block()
    cpu = if Sys.isapple()
        readchomp(`sysctl -n machdep.cpu.brand_string`)
    else
        String(Sys.cpu_info()[1].model)
    end
    host = if Sys.isapple()
        "macOS $(readchomp(`sw_vers -productVersion`)) ($(Sys.ARCH))"
    else
        "$(Sys.KERNEL) ($(Sys.ARCH))"
    end
    rows = [
        ("Date", string(today())),
        ("Host", host),
        ("CPU", cpu),
        ("Julia", string(VERSION)),
        ("Wasserstein.jl", pkg_version("Wasserstein")),
        ("BenchmarkTools", pkg_version("BenchmarkTools")),
        ("ExactOptimalTransport", pkg_version("ExactOptimalTransport")),
        ("Tulip", pkg_version("Tulip")),
        ("PythonOT", pkg_version("PythonOT")),
        ("PyCall Python", PyCall.python),
        ("POT", pot_version()),
    ]
    return join(["| $name | $value |" for (name, value) in rows], "\n")
end

function main()
    profile = read_profile()
    plan = PROFILES[profile]
    println("<!-- wasserstein-julia benchmarks, profile ", '`', profile, '`', ", ", today(), " -->")
    println()
    println("## Environment")
    println()
    println("| Item | Value |")
    println("| --- | --- |")
    println(environment_block())
    println()
    println("## Binding overhead (uniform histograms)")
    println()
    println(join(bench_overhead(plan), "\n"))
    println()
    println("## Exact-solver comparison (sparse histograms, expanded to mass-weighted supports)")
    println()
    println(join(bench_comparison(plan), "\n"))
end

end # module