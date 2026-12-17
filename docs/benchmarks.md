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

- **Sweep**: d = 1..5 at the 2^20-cell budget — per-dim grid sizes 1D 64→4096,
  2D 16→256, 3D 8→64, 4D 8→32, 5D 4→16 (powers of two within each range).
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
- Sample size 10 per benchmark; the suite is tuned for a manual run, not CI.

Run the suite (filters are criterion regexes, e.g. `d1`, `solve/d1/n4096`):

```sh
cargo bench -p wasserstein --bench scaling            # everything
cargo bench -p wasserstein --bench scaling -- e2e    # one phase
```

## Results

<!-- RESULTS:START -->
_pending — filled after a full `cargo bench` run_
<!-- RESULTS:END -->