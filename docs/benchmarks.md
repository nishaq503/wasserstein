# Benchmarks

Manual performance measurements for the core `wasserstein` crate (issue #20),
the Python binding (issue #21), and the Julia binding (issue #22), umbrella
#14. No CI bench job — results come from `cargo bench -p wasserstein` and the
Python/Julia harnesses below on the fixed local machine, and are recorded here
per run.

## Environment

| Item | Value |
| --- | --- |
| Date | 2026-12-17 |
| Hardware | Apple M1 Max (10 cores), 64 GB RAM, MacBookPro18,2 |
| OS | macOS 26.6.2 (arm64) |
| Toolchain | rustc 1.100.0 |
| Crate | wasserstein 0.1.5, LEMON Network Simplex (`mcmf.cpp`) |
| Harness | criterion 0.7.0 (`crates/wasserstein/benches/scaling.rs`) |
| ndarray | 0.17.2 |
| Python | 3.13.17 (uv venv; `wasserstein-distance` 0.1.3 built with maturin) |
| numpy / scipy / POT | 2.5.5 / 1.18.1 / 0.9.7.post1 |
| Julia | 1.13.5 (juliaup) |
| BenchmarkTools / ExactOptimalTransport / Tulip / PythonOT | 1.8.0 / 0.2.5 / 0.9.9 / 0.1.6 |

## Method

- **Sweep**: d = 1..5; per-dimension grid sizes are powers of two within
  ranges fixed by the benchmark profile (see Profiles below).
- **Mass patterns**: `uniform` (all cells 1.0), `sparse` (~10% of cells carry
  10.0, identical support in both histograms), `point-mass` (one unit moved
  corner to corner).
- **Phases**: `e2e` is the public `wasserstein()` call; `construction` is
  `build_network` alone; `solve` is `LemonSolver.solve` alone on a
  pre-built graph (the graph is rebuilt once per sample batch so construction
  stays outside the measured region).
- **Memory**: `memory/d{d}/n{n}` spawns an isolated child process per sample
  that builds and solves the uniform histogram, and records the child's peak
  RSS via `getrusage(RUSAGE_SELF)`.
- 1D deliberately runs past 256 to expose the dense n² edge wall of the
  bipartite construction — the motivation for the deferred 1D fast path
  (`docs/future-works.md`).
- Sample size 10 per benchmark in the `full` profile; the suite is tuned for
  a manual run, not CI.

Run the suite (filters are criterion regexes, e.g. `d1`, `solve/d1/n4096`):

```sh
cargo bench -p wasserstein --bench scaling            # full profile (default)
WASSERSTEIN_BENCH_PROFILE=quick cargo bench -p wasserstein --bench scaling
cargo bench -p wasserstein --bench scaling -- e2e    # one phase
```

## Profiles

`WASSERSTEIN_BENCH_PROFILE` selects the benchmark profile: `full` (default)
or `quick`. The variable is read from the environment or from a
repository-root `.env` file (gitignored; copy `.env.example` to `.env` to
get started). Environment variables take precedence over `.env`; an
unrecognized value is a hard error. The same convention applies to every
benchmark surface in this repository: future binding and FFI/Python
harnesses read the same variable from the same root `.env`.

| Profile | Sweep (powers of two per dimension) | Statistics |
| --- | --- | --- |
| `full` | 1D 64→4096, 2D 16→256, 3D 8→64, 4D 8→32, 5D 4→16 | 10 samples per benchmark |
| `quick` | 1D 64→4096, 2D 16→128, 3D 8→32, 4D 8→16, 5D 4→8 | criterion quick mode: stops at significance, ≤ 5 s per benchmark |

The quick profile drops each dimension's cliff size — the largest grid at
which Network Simplex pivoting degenerates and one end-to-end iteration
jumps tens of times over the next smaller size (full-run medians: 2D
n=256 417 s; 3D n=64 19 s; 4D n=32 121 s; 5D n=16 80 s) — so a quick run
gives
development feedback in minutes. The full sweep reaches the cliffs on
demand, on a dedicated machine.

## Results

Measured 2026-12-20 (full-profile run) on the environment above; 10 samples
per benchmark, 95% CI. Times are criterion medians.

### End-to-end `wasserstein()` (uniform histograms)

| Benchmark | d | n | cells | edges | time | 95% CI |
| --- | --- | --- | --- | --- | --- | --- |
| e2e | 1 | 64 | 64 | 4.1K | 82.0 µs | 81.6–82.7 µs |
| e2e | 1 | 4096 | 4.1K | 16.8M | 2.14 s | 2.13–2.15 s |
| e2e | 2 | 16 | 256 | 8.2K | 705 µs | 705–706 µs |
| e2e | 2 | 128 | 16.4K | 4.2M | 587 ms | 584–590 ms |

![End-to-end time vs. network size — quick profile run](benchmarks/e2e-scaling.svg)

Quick-profile run, 2026-12-19 (criterion quick mode; whiskers: 95% CI,
floored at 4 px where the interval is tighter): time grows superlinearly
with the network's edge count, and the d=2, d=3,
and d=4 curves converge near 4.2M edges (0.55–0.78 s) — past this size
solve time tracks edge count, not the dimension. The hollow, dashed
points — in their dimension's color — are each dimension's cliff size
(full-run medians, 2026-12-20); the dashed
segments show the jump the quick sweep drops (see Profiles).

The full sweep (all 220 benchmarks, construction/solve/memory phases) was
stopped partway; the suite re-runs from any state and no partial results are
stale. A full-profile run of all 220 benches (criterion default sampling,
7 h 33 m wall, 2026-12-20) observed:

- A cost cliff at d=2 n=256 (65K cells, 33.5M edges, 131K vertices):
  417 s per end-to-end iteration, versus 587 ms at n=128 — Network Simplex
  pivoting degenerates as vertex count and mass units grow together. The
  other cliffs: 19.1 s at d=3 n=64, 121 s at d=4 n=32, 80 s at d=5 n=16.
- Process RSS peaked around 5.0 GB at d=2 n=256, 7.1 GB at d=3 n=64,
  10.6 GB at d=4 n=32, and 14.1 GB at d=5 n=16 during solve (isolated
  child-process readings, 2026-12-20; the quick-sweep readings are charted
  below).

![Peak process RSS by network size — quick sweep](benchmarks/peak-rss.svg)

Isolated child-process peak RSS for the quick sweep (2026-12-19, one sample
per size). The criterion `memory` benches time the child and discard its RSS
reading, so these numbers come from the same child mode run directly. Peak
RSS tracks the network's edge count at ~160–190 bytes per edge past a few MB
of process baseline: d=1 n=4096 2.6 GB, d=2 n=128 662 MB, d=3 n=32 526 MB,
d=4 n=16 700 MB, d=5 n=8 247 MB. The memory cliff therefore follows the same
edge-count wall as the time cliff.

<!-- RESULTS:END -->

## Python binding (issue #21)

`crates/wasserstein-python/benchmarks/bench.py` measures two things:

- **Binding overhead**: the steady-state per-call time of
  `wasserstein.wasserstein()` on uniform histograms, plus a *scalar-floor*
  probe — a single-cell histogram short-circuits inside the core (zero ground
  cost, no solve), so it isolates the binding's fixed per-call cost (numpy
  view extraction, GIL detach/reattach, argument validation). The overhead
  against the core is derived from the end-to-end medians recorded above
  (same machine, toolchain, and inputs; a same-day re-measurement of the
  recorded core medians agreed within 4.7%).
- **Exact-solver comparison** on identical inputs: histograms expanded to
  mass-weighted supports at sizes the competitors can handle. Sparse mass
  pattern: 10% of grid cells carry integer masses (1–10), both sides share
  the support and the right side permutes the left's masses within it, so
  both totals are exactly equal (integer arithmetic in f64; fractional
  masses make the float sums drift by rounding and the solver's exact
  conservation rejects them). Fixed seed 21. The `full` profile lands at
  ~419 support points per side. Competitors:
  - `scipy.stats.wasserstein_distance` — 1D only, sorting-based. Exact
    match: the core's 1D ground cost is the index distance, which the
    sorting algorithm integrates identically.
  - `scipy.stats.wasserstein_distance_nd` — exact N-D, LP dual (HiGHS).
    **Euclidean** ground cost, ours is Manhattan (L1): its values are
    lower bounds, not the same problem, for d ≥ 2.
  - POT `ot.emd2` — exact, dense-support bipartite formulation (not the
    core's (d+1)-partite construction) with an explicit Manhattan cost
    matrix: matches our value exactly at every size.

The harness honours the same `WASSERSTEIN_BENCH_PROFILE` convention
(`quick`/`full`, default `full`; environment, else the repository-root
`.env`). Python profile sizes:

| Profile | Overhead (uniform, grid n^d) | Comparison (sparse, grid n^d) | Calls per measurement |
| --- | --- | --- | --- |
| `full` | d1 n64, n4096; d2 n16, n128 | d1 n4096, d2 n64, d3 n16 | 5 / 3 |
| `quick` | d1 n64; d2 n16 | d1 n1024, d2 n32, d3 n10 | 3 / 2 |

Run from a clean checkout:

```sh
cd crates/wasserstein-python
uv sync --group bench
uv run python benchmarks/bench.py                            # full profile
WASSERSTEIN_BENCH_PROFILE=quick uv run python benchmarks/bench.py
```

### Results (measured 2026-12-20, full profile, 5/3 calls per measurement)

Values agree exactly across solvers wherever the cost models match: ours =
POT at every size, and ours = scipy 1D at d = 1 (106297 = 106297 = 106297
at d1 n4096). `wasserstein_distance_nd` values are the Euclidean lower
bound and are reported as such.

| Measurement | d | n | support pts/side | value | time |
| --- | --- | --- | --- | --- | --- |
| binding overhead | 1 | 64 | — | — | 84.6 µs (core 82.0 µs) |
| binding overhead | 1 | 4096 | — | — | 2.11 s (core 2.14 s) |
| binding overhead | 2 | 16 | — | — | 763 µs (core 705 µs) |
| binding overhead | 2 | 128 | — | — | 591 ms (core 587 ms) |
| binding overhead | — | scalar floor | — | — | **1.6 µs** |
| comparison | 1 | 4096 | 419 | 106297 (all three agree) | ours 2.37 s · scipy 1D 49.7 µs · POT 11.7 ms |
| comparison | 2 | 64 | 419 | 4648 (ours = POT); 3716.07 Euclidean | ours 79.4 ms · scipy N-D 5.62 s · POT 11.1 ms |
| comparison | 3 | 16 | 419 | 2359 (ours = POT); 1761.26 Euclidean | ours 31.8 ms · scipy N-D 5.92 s · POT 10.1 ms |

Findings:

- **The binding is essentially free**: fixed per-call cost 1.6 µs (scalar
  floor); end-to-end per-call times agree with the recorded core medians
  within ±5% with no consistent sign (d1 n4096 measured *faster* than the
  recorded value), so the spread is cross-process measurement context
  (scheduling/cache), not binding cost.
- **1D is where competitors win big**, honestly: scipy's sorting-based path
  is O(n log n) and beats our dense n² construction by ~5 orders of
  magnitude at n = 4096 (49.7 µs vs 2.37 s); POT on the expanded support
  (11.7 ms) beats it by ~200×. This is the dense-edge wall of the deferred
  1D fast path (`docs/future-works.md`), now visible from the Python side.
- **N-D: we beat the scipy LP dual decisively** (79 ms vs 5.6 s at ~419
  support points — ~70×), and POT's network simplex on the dense support is
  the fastest exact solver overall (10–11 ms) — it works on the ~419-point
  support, not the full grid, which is a formulation advantage, not a
  faster kernel.
- Cost-model caveat for the READMEs' exactness claim: against
  `wasserstein_distance_nd` the comparison is speed + Euclidean lower
  bound, not value-for-value; against POT (Manhattan cost matrix) and
  scipy 1D it is exact.

Plots: the comparison is charted per dimension — solver time vs. n,
d = 1..5 — in `crates/wasserstein-python/README.md` ("Benchmarks").
Regenerate with `crates/wasserstein-python/benchmarks/plots.py` on the
plot grid (`PLOT_NS`) at the quick recording scale: each dimension's n
keeps n^d ≈ 1024, so the sparse expansion lands at ~20–100 support
points per side — the range of the quick-profile comparison recorded
above — with three sizes per dimension for the curves; the median of 20
timed calls per measurement (the quick profile's 2-call median is too
noisy at the µs scale). Plot data (measured 2026-12-20, quick scale; the
`plots.py` output):

| d | n | support pts/side | ours | scipy | POT emd2 |
| --- | --- | --- | --- | --- | --- |
| 1 | 64 | 8 | 135.8 µs | 17.9 µs | 47.1 µs |
| 1 | 256 | 31 | 3.4 ms | 19.2 µs | 70.4 µs |
| 1 | 1024 | 107 | 113.6 ms | 23.3 µs | 320.4 µs |
| 2 | 8 | 8 | 33.8 µs | 1.1 ms | 45.9 µs |
| 2 | 16 | 31 | 353.9 µs | 5.2 ms | 75.0 µs |
| 2 | 32 | 107 | 4.3 ms | 82.5 ms | 495.8 µs |
| 3 | 4 | 8 | 31.0 µs | 1.1 ms | 45.7 µs |
| 3 | 6 | 26 | 220.8 µs | 4.0 ms | 63.9 µs |
| 3 | 10 | 104 | 2.6 ms | 81.5 ms | 509.5 µs |
| 4 | 3 | 10 | 68.5 µs | 1.3 ms | 46.0 µs |
| 4 | 4 | 31 | 306.8 µs | 5.3 ms | 72.5 µs |
| 4 | 5 | 67 | 1.3 ms | 26.8 ms | 188.9 µs |
| 5 | 2 | 2 | 13.8 µs | 606.3 µs | 44.6 µs |
| 5 | 3 | 31 | 318.7 µs | 5.4 ms | 72.8 µs |
| 5 | 4 | 107 | 3.4 ms | 81.2 ms | 428.7 µs |

## Julia binding (issue #22)

`bindings/julia/benchmarks/` measures two things:

- **Binding overhead**, in-process — no cross-process subtraction (the
  issue #14 note for #22): the steady-state per-call time of
  `wasserstein()` on uniform histograms against the cdylib solve on the
  same inputs — a raw `ccall` to `wasserstein_distance` with the binding's
  Julia-side wrapper excluded (pre-built shape arrays and output ref). The
  difference is the binding's per-call cost; a *scalar-floor* probe — a
  single-cell histogram, a trivial problem inside the core — bounds the
  fixed portion. The recorded core e2e medians (#20) print alongside as a
  cross-process reference only.
- **Exact-solver comparison** on identical inputs: histograms expanded to
  mass-weighted supports at sizes the competitors can handle. The same
  sparse mass pattern and seed as the Python harness (10% of cells carry
  integer masses 1–10; the right side permutes the left's masses within
  the shared support, so both totals are exactly equal), generated with
  Julia's own RNG. Competitors:
  - `ExactOptimalTransport.jl` + `Tulip` — independent pure-Julia exact
    EMD, dense-support bipartite formulation with an explicit Manhattan
    cost matrix, solved as an LP by Tulip's interior-point method. The
    interior-point method stops at an optimality tolerance, so its values
    are approximate: the harness asserts agreement within 1e-6 relative
    (observed ~1e-8).
  - `PythonOT.jl` — POT via Julia (`ot.lp.emd2`, network simplex — the
    same solver as the Python harness above); an interop reference,
    labelled as such, not an independent implementation. Matches our value
    exactly at every size.

The harness honours the same `WASSERSTEIN_BENCH_PROFILE` convention
(`quick`/`full`, default `full`; environment, else the repository-root
`.env`). Timing uses BenchmarkTools trials: one warm-up evaluation, then
samples until a 5 s budget or 10 000 samples; the median is reported.
Only the `quick` profile is recorded below; the `full` profile is
available and unrecorded.

| Profile | Overhead (uniform, grid n^d) | Comparison (sparse, grid n^d) |
| --- | --- | --- |
| `quick` | d1 n64; d2 n16 | d1 n1024, d2 n32, d3 n10 (~90 support pts/side) |
| `full` | d1 n64, n4096; d2 n16, n128 | d1 n4096, d2 n64, d3 n16 (~410 support pts/side) |

Run from a clean checkout. The PythonOT.jl column needs a Python with POT
installed, which PyCall must point at (a prerequisite, noted per the issue):

```sh
cd bindings/julia/benchmarks
uv venv .venv && uv pip install --python .venv/bin/python pot
PYTHON=$PWD/.venv/bin/python julia --project=. -e 'using Pkg; Pkg.build("PyCall")'
julia --project=. bench.jl                               # full profile
WASSERSTEIN_BENCH_PROFILE=quick julia --project=. bench.jl
```

The harness's generator, formatter, profile switch, and three-solver
agreement are covered by its test suite:

```sh
julia --project=. -e 'using Pkg; Pkg.test()'
```

### Results (measured 2026-12-20, quick profile, BenchmarkTools medians)

Values agree across solvers wherever the cost models match: ours =
PythonOT exactly at every size (integer-valued distances), and ours =
ExactOptimalTransport+Tulip within the interior-point tolerance (asserted
≤ 1e-6 relative; observed ~1e-8).

| Measurement | d | n | support pts/side | value | time |
| --- | --- | --- | --- | --- | --- |
| binding overhead | 1 | 64 | — | — | 83.0 µs (cdylib 83.0 µs; core 82.0 µs) |
| binding overhead | 2 | 16 | — | — | 736.5 µs (cdylib 736.3 µs; core 705 µs) |
| binding overhead | — | scalar floor | — | — | **1.1 µs** |
| comparison | 1 | 1024 | 93 | 11324.0 (all three agree) | ours 101.9 ms · EOT+Tulip 48.7 ms · POT 354.0 µs |
| comparison | 2 | 32 | 93 | 935.0 (all three agree) | ours 3.5 ms · EOT+Tulip 40.8 ms · POT 406.1 µs |
| comparison | 3 | 10 | 89 | 680.0 (all three agree) | ours 2.1 ms · EOT+Tulip 38.8 ms · POT 345.8 µs |

Findings:

- **The binding is essentially free, measured in-process**: fixed per-call
  cost 1.1 µs (scalar floor); the binding-vs-cdylib overhead is 0.1–0.2 µs
  at both sizes (≤ 0.12% of e2e) — the issue #14 note holds: Julia times
  the core in-process and needs no cross-reference. The binding e2e agrees
  with the recorded core medians (#20) within measurement context (83.0 vs
  82.0 µs; 736.5 vs 705 µs, +4.5% — the same ±5% spread the Python harness
  saw across processes).
- **PythonOT (POT) is the fastest exact solver** (~0.35–0.41 ms) for the
  same reason as #21: it works on the ~90-point expanded support, not the
  full grid — a formulation advantage, not a faster kernel.
- **ExactOptimalTransport+Tulip pays ~40 ms of fixed LP cost** regardless
  of support size (48.7 / 40.8 / 38.8 ms at 93 / 93 / 89 points): the
  interior-point setup dominates over this size range. At d1 n1024 our
  dense n² construction (101.9 ms) loses to it — the 1D dense-edge wall
  (`docs/future-works.md`) visible from the Julia side; at d2/d3 we win
  decisively (3.5 / 2.1 ms vs ~40 ms).
- The EMD values are integers at every size (integer masses, integer grid
  coordinates), and all three solvers land on the same integer: the
  comparison is exact wherever the ground costs match (Manhattan for all
  three here).

Plots: the comparison is charted per dimension — solver time vs. n,
d = 1..5 — in `bindings/julia/README.md` ("Benchmarks"). Regenerate with
`bindings/julia/benchmarks/plots.jl` on the plot grid (`PLOT_NS`) at the
quick recording scale: each dimension's n keeps n^d ≈ 1024, so the sparse
expansion lands at ~20–100 support points per side — the range of the
quick-profile comparison recorded above — with three sizes per dimension
for the curves. Plot data (measured 2026-12-20, quick scale; the
`plots.jl` output):

| d | n | support pts/side | ours | ExactOptimalTransport+Tulip | PythonOT (POT) |
| --- | --- | --- | --- | --- | --- |
| 1 | 64 | 4 | 134.9 µs | 138.9 µs | 53.2 µs |
| 1 | 256 | 20 | 3.7 ms | 1.3 ms | 62.2 µs |
| 1 | 1024 | 93 | 104.6 ms | 48.1 ms | 353.8 µs |
| 2 | 8 | 4 | 25.6 µs | 142.1 µs | 52.5 µs |
| 2 | 16 | 20 | 337.3 µs | 1.2 ms | 66.3 µs |
| 2 | 32 | 93 | 3.5 ms | 41.1 ms | 405.8 µs |
| 3 | 4 | 4 | 26.6 µs | 140.4 µs | 52.7 µs |
| 3 | 6 | 16 | 200.7 µs | 770.9 µs | 59.9 µs |
| 3 | 10 | 89 | 2.1 ms | 38.9 ms | 347.8 µs |
| 4 | 3 | 6 | 37.1 µs | 173.1 µs | 53.7 µs |
| 4 | 4 | 20 | 282.1 µs | 1.1 ms | 67.2 µs |
| 4 | 5 | 56 | 1.1 ms | 11.1 ms | 162.0 µs |
| 5 | 2 | 1 | 12.6 µs | 50.1 µs | 51.6 µs |
| 5 | 3 | 19 | 250.9 µs | 1.0 ms | 63.2 µs |
| 5 | 4 | 93 | 3.6 ms | 38.1 ms | 326.7 µs |
## R binding (issue #23)

`bindings/r/benchmarks/bench.R` measures two things:

- **Binding overhead**: the steady-state per-call time of
  `Wasserstein::wasserstein()` on uniform histograms, plus a
  *scalar-floor* probe — a single-cell histogram short-circuits inside the
  core (zero ground cost, no solve), so it isolates the binding's fixed
  per-call cost (vector coercion, argument validation, `.Call` dispatch).
  The overhead against the core is derived from the end-to-end medians
  recorded above (issue #20; same core through the same C ABI). Timing
  uses `Sys.time()` with its ~1 µs call overhead calibrated out —
  `proc.time()` has ~1 ms granularity on this macOS R build.
- **Exact-solver comparison** on identical inputs: histograms expanded to
  mass-weighted supports at sizes the competitors can handle. Sparse mass
  pattern: 10% of grid cells carry integer masses (1–10), both sides share
  the support and the right side permutes the left's masses within it, so
  both totals are exactly equal. Fixed seed 21 (R's own RNG stream). The
  `full` profile lands at ~364 support points per side. Competitors report
  per-unit-mass distances; ours is mass-scaled (total mass = unit):
  - `transport::wasserstein1d` — 1D sorting-based. Exact per unit: the
    core's 1D ground cost is the index distance.
  - `transport::wasserstein` on `wpp()` measures — exact N-D LP.
    **Euclidean** ground cost, ours is Manhattan (L1): its values are
    lower bounds, not the same problem, for d ≥ 2.
  - `T4transport::wasserstein` / `T4transport::wassersteinD` — exact 1D
    and N-D (explicit cost matrix) with Manhattan cost: matches our
    per-unit value at every dimension.

The harness honours the same `WASSERSTEIN_BENCH_PROFILE` convention
(`quick`/`full`, default `full`; environment, else the repository-root
`.env`). R profile sizes:

| Profile | Overhead (uniform, grid n^d) | Comparison (sparse, grid n^d) | Calls per measurement |
| --- | --- | --- | --- |
| `full` | d1 n64, n4096; d2 n16, n128 | d1 n4096, d2 n64, d3 n16 | 5 / 3 |
| `quick` | d1 n64; d2 n16 | d1 n1024, d2 n32, d3 n10 | 3 / 2 |

Run from a clean checkout:

```sh
cd bindings/r
R CMD INSTALL .                    # stages the cdylib via configure (cargo)
Rscript benchmarks/bench.R        # full profile
WASSERSTEIN_BENCH_PROFILE=quick Rscript benchmarks/bench.R
```

### Results (measured 2026-12-20, full profile, 5/3 calls per measurement)

Environment: Apple M1 Max, Darwin 25.6.0 arm64, R 4.6.2, Wasserstein
0.1.0, transport 0.15.4, T4transport 0.1.8.

| d | n | cells | binding (median) | core e2e (recorded) | overhead |
| --- | --- | --- | --- | --- | --- |
| 1 | 64 | 64 | 90.5 µs | 82.0 µs (#20) | 8.5 µs |
| 1 | 4096 | 4096 | 2.12 s | 2.14 s (#20) | −24.5 ms |
| 2 | 16 | 256 | 765.1 µs | 705 µs (#20) | 60.1 µs |
| 2 | 128 | 16384 | 590.0 ms | 587 ms (#20) | 3.0 ms |

Fixed per-call binding cost (scalar floor, median of 200): 5.0 µs.

| d | n | support pts/side | ours | transport | T4transport |
| --- | --- | --- | --- | --- | --- |
| 1 | 4096 | 364 | 103328 / 2.61 s | 54.3546 / 428.9 µs | 54.3546 / 7.1 ms |
| 2 | 64 | 364 | 4171 / 71.9 ms | 1.76769 / 10.6 ms | 2.19411 / 7.9 ms |
| 3 | 16 | 364 | 2145 / 31.3 ms | 0.813611 / 12.0 ms | 1.12835 / 7.7 ms |

- **The binding is essentially free**: scalar floor 5.0 µs; end-to-end
  against the recorded core medians: +8.5 µs (d1 n64), −24.5 ms (d1 n4096,
  measured *faster*), +60.1 µs (d2 n16), +3.0 ms / +0.5% (d2 n128) — mixed
  signs, the same cross-process context spread as the Python binding's
  ±5%.
- **1D is where competitors win big**: transport's sorting path is 428.9 µs
  vs our 2.61 s at n = 4096 (dense n² construction); T4transport 7.1 ms.
  The same wall as #20/#21.
- **N-D at ~364 points: T4transport fastest** (7.7–7.9 ms), transport
  10.6–12.0 ms, ours 31.3–71.9 ms — the dense-support formulation
  advantage, the same one #21's POT comparison shows.
- Cost-model caveat: against transport N-D the comparison is speed +
  Euclidean lower bound, not value-for-value; against transport 1D and
  T4transport (Manhattan) it is exact per unit mass.

Plots: the comparison is charted per dimension — solver time vs. n,
d = 1..5 — in `bindings/r/README.md` ("Benchmarks"). Regenerate with
`bindings/r/benchmarks/plots.R` on the plot grid (`PLOT_NS`) at the quick
recording scale: each dimension's n keeps n^d ≈ 1024, so the sparse
expansion lands at ~20–100 support points per side — the range of the
comparison recorded above — with three sizes per dimension for the
curves; the median of 20 timed calls per measurement. Plot data (measured
2026-12-20, quick scale; the `plots.R` output):

| d | n | support pts/side | ours | transport | T4transport |
| --- | --- | --- | --- | --- | --- |
| 1 | 64 | 6 | 142.5 µs | 186.7 µs | 38.0 µs |
| 1 | 256 | 31 | 3.5 ms | 201.6 µs | 110.1 µs |
| 1 | 1024 | 100 | 123.6 ms | 234.6 µs | 620.1 µs |
| 2 | 8 | 6 | 38.0 µs | 288.5 µs | 37.7 µs |
| 2 | 16 | 31 | 444.3 µs | 493.4 µs | 97.0 µs |
| 2 | 32 | 100 | 4.0 ms | 1.4 ms | 615.6 µs |
| 3 | 4 | 6 | 35.9 µs | 274.5 µs | 35.4 µs |
| 3 | 6 | 23 | 215.2 µs | 393.9 µs | 61.9 µs |
| 3 | 10 | 98 | 2.7 ms | 1.4 ms | 637.5 µs |
| 4 | 3 | 6 | 47.4 µs | 275.4 µs | 37.2 µs |
| 4 | 4 | 31 | 451.4 µs | 479.3 µs | 86.1 µs |
| 4 | 5 | 65 | 1.1 ms | 892.5 µs | 267.0 µs |
| 5 | 2 | 3 | 21.0 µs | 249.1 µs | 34.1 µs |
| 5 | 3 | 30 | 346.7 µs | 474.1 µs | 84.2 µs |
| 5 | 4 | 100 | 2.8 ms | 1.5 ms | 565.1 µs |
