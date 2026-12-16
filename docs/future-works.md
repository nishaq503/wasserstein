# Future work

Deferred features and optimizations, recorded during the 2026-12 modernization
design (see `docs/adr/` for what was decided instead).

## Metrics beyond Kantorovich–Wasserstein

- **Sinkhorn divergence / entropic regularization**: approximate optimal
  transport; cheaper per iteration and GPU-friendly, scales past exact
  min-cost max-flow to large supports.
- **Sliced Wasserstein**: compares 1D projections of the distributions;
  O(n log n) per projection, scales to very large samples at the cost of
  being a weaker metric.
- **Gromov–Wasserstein**: compares distributions living over different metric
  spaces by matching their internal distance structure, not their coordinates.

## Optimizations

- **1D fast path**: the current 1D construction is a dense bipartite graph
  (n² edges); the sorting/CDF identity computes 1D Wasserstein in
  O(n log n). Worth a specialized path once the generalized core lands.
- **Specialized (d+1)-partite solver**: the flow network has exploitable
  structure (per-dimension middle layers, uniform capacities). A purpose-built
  Rust min-cost flow may beat general Network Simplex — this is the deferred
  LEMON replacement (ADR-0001).

## Deferred packaging options

- BinaryBuilder JLL for prebuilt Julia binaries (instead of building the
  cdylib at `Pkg` install time).
- CRAN submission for the R package (install via devtools/remotes for now).
- Prebuilt WASM bundle published to npm.