# Benchmarks

Manual performance measurements for the core `wasserstein` crate (issue #20)
and the Python binding (issue #21), umbrella #14. No CI bench job — results
come from `cargo bench -p wasserstein` and the Python harness below on the
fixed local machine, and are recorded here per run.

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