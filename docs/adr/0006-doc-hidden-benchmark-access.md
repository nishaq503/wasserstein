# Benchmark access to graph and solver internals

`crates/wasserstein` exposes a single public entry point (`wasserstein()`);
measuring graph construction and the min-cost max-flow solve separately requires
the private `graph` and `solver` modules, and criterion benches only see the
public API. Decided 2026-12-17 (issue #14 design session): both modules become
`pub` with `#[doc(hidden)]` — still carrying doc comments, because the
workspace denies `missing_docs` — so the benchmark suite can time each phase
while the *documented* public surface stays minimal until the solver boundary
proves itself.

## Considered options

- **Fully `pub` modules**: simplest, but commits the `Graph`/`Edge`/`Vertex`/
  `Solver` shapes to the public API (semver weight) before the pure-Rust solver
  port lands (ADR-0001). Revisit promotion when that happens.
- **End-to-end-only benchmarks**: no API change, but construction and solve
  costs stay conflated — the exact split the scaling results need.

## Consequences

- `graph` and `solver` are reachable through the public API without appearing
  on docs.rs; promoting or changing them later is a semver-visible decision.
- `build_network` in the `wasserstein` module is also exposed
  `#[doc(hidden)] pub` (implemented under issue #20): the construction phase
  is not reachable through the module types alone, and timing it separately
  from the solve is the point of the split. It carries the same promotion
  caveat as the modules.
- Rust benches live in `crates/wasserstein/benches/` (criterion); each binding
  keeps its own benchmark harness beside it (per-surface convention).