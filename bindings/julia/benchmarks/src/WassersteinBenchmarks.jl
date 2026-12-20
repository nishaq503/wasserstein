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

The README plots (``plots.jl``) re-run the comparison on a fixed
per-dimension grid (``PLOT_NS``) at the quick recording scale: each
dimension's ``n`` keeps ``n^d`` ≈ 1024, so the expanded support (~``n^d
/ 10`` points at ``DENSITY``) lands at ~20–100 points per side — the
range of the recorded quick-profile comparison (docs/benchmarks.md).
Three sizes per dimension keep the time-vs-n curves. One SVG per
dimension is written to ``plots/``.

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
        (:wasserstein_distance, Wasserstein._lib()),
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

#: Dimensions for the README plots, and the per-dimension grid sizes at the
#: quick recording scale: n^d ≤ ~1024, so the sparse expansion lands at
#: ~20–100 support points per side — the recorded quick-profile comparison
#: range (docs/benchmarks.md). Three sizes per dimension keep the curves.
const PLOT_DIMS = 1:5
const PLOT_NS = Dict(
    1 => [64, 256, 1024],
    2 => [8, 16, 32],
    3 => [4, 6, 10],
    4 => [3, 4, 5],
    5 => [2, 3, 4],
)

#: Series colors for the plots (the docs/benchmarks chart palette), in
#: (ours, ExactOptimalTransport+Tulip, PythonOT) order.
const SOLVER_COLORS = ("#54aeff", "#f778ba", "#4ac26b")

#: Chart geometry, matching docs/benchmarks/*.svg (760×440 viewBox).
const PX0 = 70.0
const PXW = 620.0
const PY0 = 70.0
const PYH = 304.0
const PY1 = PY0 + PYH

struct PlotRow
    n::Int
    points::Int
    comparison::Comparison
end

"""
    sweep_comparison(dims, ns) -> Dict{Int, Vector{PlotRow}}

The three-solver comparison on the plot grid: for every dimension, every
grid size, the timed values and times from `compare_pair` (agreement
asserts included), plus the expanded support size.
"""
function sweep_comparison(dims, ns)
    data = Dict{Int, Vector{PlotRow}}()
    for dimension in dims
        rows = PlotRow[]
        for n in ns[dimension]
            left, right = sparse_pair(dimension, n, SEED)
            comparison = compare_pair(left, right)
            points, _ = expand(left)
            push!(rows, PlotRow(n, length(points), comparison))
        end
        data[dimension] = rows
    end
    return data
end

# Log-scale pixel transforms (chart geometry above).
xpix(x, xmin, xmax) = PX0 + (log(x) - log(xmin)) / (log(xmax) - log(xmin)) * PXW
ypix(y, ylo, yhi) = PY1 - (log(y) - log(ylo)) / (log(yhi) - log(ylo)) * PYH

function tick_label_seconds(seconds::Real)
    if seconds < 1e-3
        return string(round(Int, seconds * 1e6), " µs")
    elseif seconds < 1
        return string(round(Int, seconds * 1e3), " ms")
    else
        return string(round(Int, seconds), " s")
    end
end

"""
    decade_ticks(ylo, yhi) -> Vector{Tuple{Float64, String}}

Tick (value, label) pairs at every power of ten within `[ylo, yhi]`.
"""
function decade_ticks(ylo, yhi)
    ticks = Tuple{Float64, String}[]
    exponent = floor(Int, log10(ylo))
    while 10.0^exponent <= yhi * (1 + 1e-12)
        push!(ticks, (10.0^exponent, tick_label_seconds(10.0^exponent)))
        exponent += 1
    end
    return ticks
end

"""
    svg_log_log_chart(; title, subtitle, x_label, y_label, x_ticks, y_ticks, series) -> String

A hand-authored log–log line chart in the docs/benchmarks chart style:
760×440 viewBox, GitHub palette, no background (renders on both themes).
`x_ticks` and `y_ticks` are monotone `(value, label)` pairs; the plot
domain spans the tick range on each axis, and every data point must fall
inside it. `series` entries are `(name, color, points)` with `points` the
`(x, y)` data pairs; each is drawn as a polyline plus point markers.
"""
function svg_log_log_chart(; title, subtitle, x_label, y_label, x_ticks, y_ticks, series)
    xmin, xmax = first(x_ticks)[1], last(x_ticks)[1]
    ylo, yhi = first(y_ticks)[1], last(y_ticks)[1]
    for (_, _, points) in series
        for (x, y) in points
            @assert xmin <= x <= xmax && ylo <= y <= yhi "point ($x, $y) outside the axis domain"
        end
    end

    out = String[]
    push!(out, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 760 440\" font-family=\"sans-serif\">")
    push!(out, "  <text x=\"70\" y=\"24\" font-size=\"15\" font-weight=\"600\" fill=\"#768390\">$title</text>")
    legend_x = 76
    for (name, color, _) in series
        push!(out, "  <circle cx=\"$legend_x\" cy=\"40\" r=\"5\" fill=\"$color\"/>")
        push!(out, "  <text x=\"$(legend_x + 12)\" y=\"44\" font-size=\"12\" fill=\"#768390\">$name</text>")
        legend_x += 12 + 6.7 * length(name) + 40
    end
    push!(out, "  <text x=\"76\" y=\"58\" font-size=\"11\" fill=\"#768390\" fill-opacity=\"0.85\">$subtitle</text>")

    push!(out, "  <g stroke=\"#768390\" stroke-opacity=\"0.25\">")
    for (value, _) in y_ticks
        y = round(ypix(value, ylo, yhi); digits = 1)
        push!(out, "    <line x1=\"$(Int(PX0))\" y1=\"$y\" x2=\"690\" y2=\"$y\"/>")
    end
    push!(out, "  </g>")
    push!(out, "  <g font-size=\"12\" fill=\"#768390\" text-anchor=\"end\">")
    for (value, label) in y_ticks
        push!(out, "    <text x=\"62\" y=\"$(round(ypix(value, ylo, yhi) + 4; digits = 1))\">$label</text>")
    end
    push!(out, "  </g>")

    push!(out, "  <g stroke=\"#768390\">")
    push!(out, "    <line x1=\"$(Int(PX0))\" y1=\"$(Int(PY0))\" x2=\"$(Int(PX0))\" y2=\"$(Int(PY1))\"/>")
    push!(out, "    <line x1=\"$(Int(PX0))\" y1=\"$(Int(PY1))\" x2=\"690\" y2=\"$(Int(PY1))\"/>")
    for (value, _) in x_ticks
        x = round(xpix(value, xmin, xmax); digits = 1)
        push!(out, "    <line x1=\"$x\" y1=\"$(Int(PY1))\" x2=\"$x\" y2=\"$(Int(PY1) + 5)\"/>")
    end
    push!(out, "  </g>")
    push!(out, "  <g font-size=\"12\" fill=\"#768390\" text-anchor=\"middle\">")
    for (value, label) in x_ticks
        push!(out, "    <text x=\"$(round(xpix(value, xmin, xmax); digits = 1))\" y=\"394\">$label</text>")
    end
    push!(out, "  </g>")
    push!(out, "  <text x=\"380\" y=\"414\" font-size=\"13\" fill=\"#768390\" text-anchor=\"middle\">$x_label</text>")
    push!(out, "  <text x=\"22\" y=\"222\" font-size=\"13\" fill=\"#768390\" text-anchor=\"middle\" transform=\"rotate(-90 22 222)\">$y_label</text>")

    push!(out, "  <!-- measured: median of a BenchmarkTools trial; see the harness docstring -->")
    for (_, color, points) in series
        coords = join(
            ["$(round(xpix(x, xmin, xmax); digits = 1)),$(round(ypix(y, ylo, yhi); digits = 1))" for (x, y) in points],
            " ",
        )
        push!(out, "  <polyline points=\"$coords\" fill=\"none\" stroke=\"$color\" stroke-width=\"2\"/>")
    end
    for (_, color, points) in series
        for (x, y) in points
            push!(
                out,
                "  <circle cx=\"$(round(xpix(x, xmin, xmax); digits = 1))\" cy=\"$(round(ypix(y, ylo, yhi); digits = 1))\" r=\"3\" fill=\"$color\"/>",
            )
        end
    end
    push!(out, "</svg>")
    return join(out, "\n") * "\n"
end

function plot_svg(dimension, rows, ylo, yhi)
    x_ticks = [(float(row.n), string(row.n)) for row in rows]
    y_ticks = decade_ticks(ylo, yhi)
    series = (
        ("Wasserstein.jl (this binding)", SOLVER_COLORS[1], [(float(row.n), row.comparison.ours_time) for row in rows]),
        ("ExactOptimalTransport.jl + Tulip", SOLVER_COLORS[2], [(float(row.n), row.comparison.eot_time) for row in rows]),
        ("PythonOT.jl (POT)", SOLVER_COLORS[3], [(float(row.n), row.comparison.pot_time) for row in rows]),
    )
    return svg_log_log_chart(
        title = "Solver time vs. histogram size — d=$dimension",
        subtitle = "sparse supports, 10% density (seed $SEED) · median of a BenchmarkTools trial · $(today())",
        x_label = "histogram size n (cells per axis, log scale)",
        y_label = "median solve time (s, log scale)",
        x_ticks = x_ticks,
        y_ticks = y_ticks,
        series = series,
    )
end

"""
    main_plots()

Measures the three solvers on the `PLOT_NS` grid for every dimension in
`PLOT_DIMS` and writes one SVG per dimension to `plots/` (embedded in
`bindings/julia/README.md`). Prints the measured data as a markdown
table. The grid is fixed; `WASSERSTEIN_BENCH_PROFILE` does not apply.
"""
function main_plots()
    data = sweep_comparison(PLOT_DIMS, PLOT_NS)

    times = Float64[]
    for rows in values(data)
        for row in rows
            push!(times, row.comparison.ours_time, row.comparison.eot_time, row.comparison.pot_time)
        end
    end
    ylo = 10.0^floor(Int, log10(minimum(times)))
    yhi = 10.0^ceil(Int, log10(maximum(times)))

    plots_dir = joinpath(@__DIR__, "..", "plots")
    mkpath(plots_dir)
    for dimension in sort(collect(keys(data)))
        path = joinpath(plots_dir, "d$dimension-solver-time-vs-n.svg")
        write(path, plot_svg(dimension, data[dimension], ylo, yhi))
        println("wrote ", relpath(path, REPO_ROOT))
    end

    println()
    println("| d | n | support pts/side | ours | ExactOptimalTransport+Tulip | PythonOT (POT) |")
    println("| --- | --- | --- | --- | --- | --- |")
    for dimension in sort(collect(keys(data)))
        for row in data[dimension]
            comparison = row.comparison
            println(
                "| $dimension | $(row.n) | $(row.points) " *
                "| $(fmt_seconds(comparison.ours_time)) " *
                "| $(fmt_seconds(comparison.eot_time)) " *
                "| $(fmt_seconds(comparison.pot_time)) |",
            )
        end
    end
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