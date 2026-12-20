# Benchmarks

Manual performance measurements for the core `wasserstein` crate (issue #20,
umbrella #14). No CI bench job — results come from `cargo bench -p wasserstein`
on the fixed local machine below and are recorded here per run.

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
jumps tens of times over the next smaller size (2D n=256 ≈ 8 min; 3D
n=64 ≈ 20 s; 4D n=32 ≈ 74 s; 5D n=16 ≈ 67 s) — so a quick run gives
development feedback in minutes. The full sweep reaches the cliffs on
demand, on a dedicated machine.

## Results

Measured 2026-12-17 on the environment above; 10 samples per benchmark,
95% CI. Times are criterion point estimates.

### End-to-end `wasserstein()` (uniform histograms)

| Benchmark | d | n | cells | edges | time | 95% CI |
| --- | --- | --- | --- | --- | --- | --- |
| e2e | 1 | 64 | 64 | 4.1K | 82.6 µs | 82.2–82.9 µs |
| e2e | 1 | 4096 | 4.1K | 16.8M | 2.91 s | 2.89–2.93 s |
| e2e | 2 | 16 | 256 | 8.2K | 725 µs | 721–733 µs |
| e2e | 2 | 128 | 16.4K | 4.2M | 602 ms | 599–607 ms |

![End-to-end time vs. network size — quick profile run](benchmarks/e2e-scaling.svg)

Quick-profile run, 2026-12-19 (criterion quick mode; whiskers: 95% CI,
floored at 4 px where the interval is tighter): time grows superlinearly
with the network's edge count, and the d=2, d=3,
and d=4 curves converge near 4.2M edges (0.55–0.78 s) — past this size
solve time tracks edge count, not the dimension. The hollow, dashed
points — in their dimension's color — are each dimension's cliff size
(single-iteration wall times, no confidence interval); the dashed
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