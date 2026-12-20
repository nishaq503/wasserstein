# Wasserstein (R)

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. An **exact**
multi-dimensional solution: `transport::wasserstein()` is limited to one
dimension, and Sinkhorn-style methods approximate the transport.

R binding over the [`wasserstein-ffi`](https://crates.io/crates/wasserstein-ffi)
C ABI of the [`wasserstein`](https://crates.io/crates/wasserstein) Rust core
(see `docs/adr/0003` in the repository).

## Install

```r
install.packages("Wasserstein")
```

Installing from the repository source (`devtools::install()` /
`remotes::install_local()`) compiles the Rust core with cargo, so a **Rust
toolchain must be on PATH**; pre-built CRAN tarballs ship the library
staged in `inst/lib`.

## Quickstart

```r
library(Wasserstein)

# Two 1D histograms with equal total supply (10.0 each).
left <- c(2, 1, 0, 0, 3, 0, 4)
right <- c(0, 5, 3, 0, 2, 0, 0)

wasserstein(left, right)  # 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```r
left <- matrix(c(3, 0, 0, 0, 0, 0, 0, 0, 0), nrow = 3)
right <- matrix(c(0, 0, 0, 0, 0, 0, 0, 0, 3), nrow = 3)

wasserstein(left, right)  # 12 = 3 x 4
```

Inputs are numeric vectors or arrays of masses; the two arrays must share a
shape and carry equal total **supply** and **demand**. R's column-major
storage is handled internally (dimensions are reversed before the call; the
Manhattan **ground cost** is invariant under this consistent relabelling).

## How it works

The wrapper flattens the histograms and calls the C ABI, which validates the
problem and hands it to the same core as the Rust crate: it builds the
**(d+1)-partite graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416)
and solves its **min-cost max-flow** with LEMON Network Simplex.

Rejected problems raise an R condition: shape mismatch ("different shapes"),
unbalanced transport ("unbalanced"), `NA` masses, or non-numeric input.

## Benchmarks

Solver time vs. histogram size, measured as the median of 20 timed calls
per measurement (after one warm-up call) on sparse mass-weighted supports:
10% of grid cells carry integer masses 1–10, and the right side permutes
the left's masses within the shared support, so both totals are exactly
equal. All three solvers receive the same expanded support; the values
agree at every size (T4transport and the transport 1D sorting algorithm
exactly per unit mass; transport's N-D solver uses a **Euclidean** ground
cost, so for d ≥ 2 its value is a lower bound, not the same problem). The
competitors report per-unit-mass distances; ours is mass-scaled (total
mass = unit).

One color per solver:

- **Wasserstein (this binding)** — min-cost max-flow over the core's
  (d+1)-partite construction, through the C ABI.
- **transport** — the sorting-based 1D solver (`wasserstein1d`) and the
  exact N-D solver on weighted point patterns (`wasserstein` on `wpp`),
  Euclidean cost.
- **T4transport** — exact 1D and N-D solvers (`wasserstein` /
  `wassersteinD`) on an explicit cost matrix, Manhattan cost.

transport and T4transport work on the expanded support rather than the
core's (d+1)-partite graph — a formulation difference, not a faster
kernel. For each dimension, n is chosen so the expansion lands at ~20–100
support points per side (the quick recording scale of the repository's
benchmark suite); the data and methodology are recorded in
[`docs/benchmarks.md`](../../../docs/benchmarks.md).

![Solver time vs. histogram size — d=1](benchmarks/plots/d1-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=2](benchmarks/plots/d2-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=3](benchmarks/plots/d3-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=4](benchmarks/plots/d4-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=5](benchmarks/plots/d5-solver-time-vs-n.svg)

What the curves show (quick scale, 2026-12-20):

- **At d=1 transport's sorting solver wins from ~30 points up** (202–235 µs
  at 31–100 points; 429 µs at 364 points on the full profile) against
  T4transport (110 µs → 620 µs at those sizes) and the binding's dense 1D
  construction (3.5 ms → 123.6 ms; 2.61 s at n=4096 on the full profile —
  the n²-edge wall documented in `docs/future-works.md`). At the smallest
  supports (≤ 6 points) transport pays ~187–289 µs of setup while the
  binding and T4transport are both under 150 µs.
- **At d ≥ 2 T4transport is fastest from ~20 points up** (62–678 µs); at
  the smallest supports (2–10 points) the binding and T4transport are
  within ~1.6× of each other (21–47 µs vs 34–38 µs). The binding beats
  transport's N-D solver at ≤ 31 points (38–451 µs vs 275–493 µs) but
  loses from ~65 points up (0.9–1.5 ms vs 1.1–4.0 ms).
- **At ~364 points (full profile) the binding loses to both** at d ≥ 2
  (71.9 / 31.3 ms vs 7.9–12.0 ms): the dense-support formulation
  advantage, the same one the Python binding's POT comparison shows.

Regenerate the plots: `cd bindings/r && Rscript benchmarks/plots.R`.

## API reference

- `wasserstein(left, right) -> numeric`
- Help: `?wasserstein` (man page in `man/`)

## License

MIT — see [LICENSE](LICENSE).
