# Wasserstein.jl

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. An **exact**
multi-dimensional solution: `OptimalTransport.jl`-style 1D tools are limited
to one dimension, and Sinkhorn-style methods approximate the transport.

Julia binding over the [`wasserstein-ffi`](https://crates.io/crates/wasserstein-ffi)
C ABI of the [`wasserstein`](https://crates.io/crates/wasserstein) Rust core
(see `docs/adr/0003` and `docs/adr/0007` in the repository).

## Install

```julia
] add Wasserstein
```

The native library ships **prebuilt**: `Pkg` downloads the matching artifact
from [`wasserstein_ffi_jll`](https://github.com/JuliaBinaryWrappers/wasserstein_ffi_jll.jl),
built in [Yggdrasil](https://github.com/JuliaPackaging/Yggdrasil), so no Rust
toolchain or C++ compiler is needed. Windows artifacts are not built yet; on
platforms without one, `wasserstein_ffi_jll.is_available()` is `false` and
the first `wasserstein` call raises a clear error.

## Quickstart

```julia
using Wasserstein: Wasserstein, wasserstein

# Two 1D histograms with equal total supply (10.0 each).
left = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]
right = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]

wasserstein(left, right)  # 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```julia
left = [3.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 0.0]
right = [0.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 3.0]

wasserstein(left, right)  # 12 = 3 x 4
```

Inputs are any N-dimensional arrays of floating-point masses (views and
non-`Float64` float types are copied internally); the two arrays must share a
shape and carry equal total **supply** and **demand**.

## How it works

The binding passes flat buffers and shapes through the C ABI to the same core
as the Rust crate: it validates the problem, builds the **(d+1)-partite
graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416),
and solves its **min-cost max-flow** with LEMON Network Simplex. Julia's
column-major arrays are presented to the row-major ABI by reversing the axis
order — valid because the Manhattan **ground cost** is invariant under a
consistent relabelling of both grids.

Rejected problems throw `WassersteinError` (status 1 = shape mismatch, 2 =
unbalanced, 3 = solver failure, 4 = invalid argument).

## Benchmarks

Solver time vs. histogram size, measured with BenchmarkTools (median of a
trial; 5 s budget) on sparse mass-weighted supports: 10% of grid cells
carry integer masses 1–10, and the right side permutes the left's masses
within the shared support, so both totals are exactly equal. All three
solvers receive the same expanded support and the same Manhattan ground
cost; the values agree at every size (PythonOT exactly, Tulip's
interior-point cost within 1e-6 relative — observed ~1e-8).

One color per solver:

- **Wasserstein.jl (this binding)** — min-cost max-flow over the core's
  (d+1)-partite construction, through the C ABI.
- **ExactOptimalTransport.jl + Tulip** — independent pure-Julia exact EMD:
  dense bipartite LP, interior point.
- **PythonOT.jl (POT)** — network simplex via Julia; an interop reference,
  not an independent implementation.

Both competitors work on the expanded support rather than the core's
(d+1)-partite graph — a formulation difference, not a faster kernel — and
both accept arbitrary dimensions through an explicit cost matrix. For each
dimension, n is chosen so the expansion lands at ~20–100 support points
per side (the quick recording scale of the repository's benchmark suite);
the data and methodology are recorded in
[`docs/benchmarks.md`](../../docs/benchmarks.md).

![Solver time vs. histogram size — d=1](benchmarks/plots/d1-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=2](benchmarks/plots/d2-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=3](benchmarks/plots/d3-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=4](benchmarks/plots/d4-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=5](benchmarks/plots/d5-solver-time-vs-n.svg)

What the curves show (quick scale, 2026-12-20):

- **This binding is fastest at small supports** (12.6–37.1 µs at 1–6
  points): no LP setup and no interop layer. POT pays ~51 µs of fixed
  Python interop cost; Tulip's LP setup costs 50–173 µs.
- **POT wins from ~20 points up** (62–406 µs): the dense-support network
  simplex scales gently. ExactOptimalTransport+Tulip pays tens of ms of
  interior-point cost by ~90 points (38–48 ms).
- **At ~90 points this binding beats Tulip by >10× at d ≥ 2** (2.1–3.6 ms
  vs 38–41 ms) but loses at d=1 (104.6 ms vs 48.1 ms at n=1024): the core's
  dense 1D construction builds n² edges — the wall documented in
  `docs/future-works.md`.

Regenerate the plots: `cd bindings/julia/benchmarks && julia --project=.
plots.jl` (the PythonOT.jl column needs a Python with POT — see the
harness docstring for the one-time setup).

## API reference

- `wasserstein(left, right) -> Float64`
- `WassersteinError <: Exception` with `status` and `message` fields.
- Docstring: `?Wasserstein.wasserstein`

## AI assistance

This package's JLL-based distribution — the binding rewrite, its tests, and
the accompanying `wasserstein_ffi_jll` Yggdrasil recipe — was developed with
assistance from a large language model, with the maintainer reviewing every
change.

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
The vendored LEMON solver sources are under the Boost Software License 1.0 —
see the [LEMON LICENSE](https://github.com/nishaq503/wasserstein/blob/main/crates/wasserstein/lemon/LICENSE).
