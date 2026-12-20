# Future work

Deferred features and optimizations, recorded during the 2026-12 modernization
design (see `docs/adr/` for what was decided instead).

## Publishing switch

Every publish target (crates.io, PyPI, npm, Julia, the CRAN tarball, and the
GitHub release assets) dry-runs only until the repository variable `PUBLISH`
is flipped — one flip takes all targets live at once:

```sh
gh variable set PUBLISH --body true    # revert: --body false
```

Mechanics live in `.github/workflows/release.yml` (verified in dry-run mode,
run 49928810391). Before flipping, complete the one-time trusted-publisher
setups on crates.io, PyPI, and npm (publisher = this repository, workflow =
`release.yml`); tracked under issues #9–#13.

## Versioning (independent per-artifact, ADR-0004)

- **Workspace dependency must track the local core version**: the root
  `[workspace.dependencies]` entry `wasserstein = { version = "0.1.0",
  path = "crates/wasserstein" }` requires the local core's version to
  satisfy `^0.1.0`; cargo rejects the workspace otherwise. The first core
  bump past 0.1.x must update that range in the same commit (published
  bindings keep their old range — that is the point of independent
  versions). *Revisit when the core first moves past 0.1.x* (then decide:
  widen the range, or give each binding its own dependency override).
- **Single-tag release workflow**: `release.yml` triggers on one `v*` tag
  and publishes every artifact in one run; an artifact that needs a
  re-release while the others stay put has no trigger. *Revisit when one
  artifact must re-release independently* (then: per-artifact tags or a
  `workflow_dispatch` input selecting targets).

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
- macOS arm64 FFI/MATLAB assets: the release's FFI matrix builds x86_64
  macOS only (`macos-26-intel`), and a native Apple Silicon MATLAB cannot
  `loadlibrary` an x86_64 dylib. *Add when* an Apple Silicon MATLAB user
  needs it (then: a `macos-latest` FFI leg with arch-suffixed asset names
  and matching `loadlibrary` instructions).

## Risks and open questions

- **LEMON Network Simplex with floating-point masses**: the `Solver` boundary
  (M2) runs LEMON's Network Simplex on `f64` end-to-end, but LEMON documents
  that capacities, supplies, and costs "must be integer." Integer-valued
  instances are regression-tested; fractional masses are not. Observed
  2026-12-20 (issue #21 harness): rescaled non-integer masses whose left and
  right float totals drift by a few ULPs pass the balance check (which has a
  rounding tolerance) but reach the solver infeasible — `SolverFailure:
  "the solver did not find an optimal flow"`. *Revisit if* fractional-mass
  inputs give wrong or non-terminating results, or when the pure-Rust solver
  port lands (ADR-0001) and the constraint disappears (then: consider
  quantizing masses at the boundary instead).
- **Solver failure detection**: `LemonSolver` treats a non-`OPTIMAL` status as
  failure and flags negative flows beyond a scaled-epsilon tolerance
  (`EPSILON * num_edges * max_capacity`). The tolerance is a heuristic not
  exercised by the test suite. *Revisit if* real workloads produce spurious
  `SolverFailure`s or miss genuine negative flows.
- **Degenerate histograms**: 0-dimensional and empty-grid histograms return a
  distance of `0.0` when balanced — a design decision the M2 ticket did not
  specify. *Revisit if* a binding or user needs different behavior (e.g., an
  error on empty grids).
- **Thread-local last error**: the FFI error slot is per-thread, so a
  message never crosses between threads (M3). *Revisit if* a binding
  (M4–M7) needs cross-thread error reporting or users report lost messages.
- **Unversioned ABI**: the C ABI carries no runtime version symbol;
  stability rests on the committed header and the CI drift check. *Revisit*
  for the first ABI-breaking change, or when `bindings/` artifacts must
  coexist with more than one library version.
- **Header regenerated into the source tree**: `build.rs` writes
  `include/wasserstein.h` on every build; concurrent cargo builds can race
  on it, and the header is only as fresh as the last build. *Revisit if*
  packaging or parallel builds misbehave.
- **numpy crate / ndarray version coupling**: the Python binding reads
  histograms through `numpy`-crate views; numpy 0.30 supports
  `ndarray >= 0.15, <= 0.17` while the workspace pins `ndarray = "0.17"`.
  A workspace bump to ndarray 0.18 will type-mismatch at the binding
  boundary until the numpy crate widens its range. *Revisit if* the
  workspace's ndarray version leaves the numpy crate's supported range.
- **uv editable staleness**: `uv sync` builds the extension once; later
  Rust source changes are not picked up until
  `uv sync --reinstall-package wasserstein` (or `maturin develop`).
  *Revisit if* this keeps tripping up contributors (e.g., add a wrapper
  task, or uv gains source-change detection for editable builds).
- **Hosted macOS runner capacity**: hosted macOS arm64 runners are
  capacity-constrained (jobs queue 10-15 min and GitHub sometimes cancels
  them unacquired — run 50155151354's arm64 leg was cancelled, failing the
  release). The release's arm64 wheel is therefore cross-compiled on the
  x86_64 macOS runner (`macos-26-intel` builds `--target
  aarch64-apple-darwin`) instead of a native arm64 leg; the separate
  best-effort native arm64 CI workflow (`macos-arm64.yml`) was removed as
  redundant — it built (and smoke-tested) the native wheel, not the
  shipped cross-compiled one. The shipped cross-compiled arm64 wheel has
  no CI runtime test (arm64 code needs an arm64 machine to run); it is
  validated by the release build plus `twine check`, with runtime behavior
  checked on real arm64 hardware. *Revisit if* the x64 pool also gets
  constrained, cross-compilation breaks, or an arm64 runtime regression
  slips through (then: self-hosted arm64 Mac, or an arm64 smoke-test job).
- **Julia install needs a Rust toolchain**: `Pkg.add("Wasserstein")` compiles
  the cdylib from source (`deps/build.jl`, cargo on PATH); prebuilt artifacts
  would remove that requirement. *Revisit if* BinaryBuilder JLL prebuilts
  become desirable (the deferred option behind ADR-0003) or toolchain-less
  installs become a complaint.
- **Scratch space is garbage-collectable**: the staged cdylib lives in a
  named Scratch space; if it is collected while an environment still resolves
  the package, calls fail until `Pkg.build()` reruns. *Revisit if* users
  report missing libraries after GC (then: re-stage on load, or move to Pkg
  artifacts).
- **R install needs a Rust toolchain**: in-repo installs (devtools/remotes
  from a checkout) compile the cdylib via `configure` (cargo on PATH); only
  the pre-staged tarball installs without it. *Revisit if* prebuilt artifacts
  or a CRAN binary remove the requirement.
- **R on Windows is best-effort**: `configure.win` stages the DLL and the
  package links against it, but Windows linking and DLL resolution are not
  exercised in CI. *Revisit if* a Windows install fails to load (then stage
  into the DLL-searched `libs/` directory or `dyn.load` explicitly in
  `.onLoad`).
- **MATLAB is not exercised in CI**: CI has no MATLAB license, so the MATLAB
  binding's regression (`test_wasserstein.m`) is a manual step and the binding
  is not tested automatically. *Revisit if* a MATLAB license becomes available
  in CI or the binding drifts from the C ABI.
- **WASM C++ shims track the toolchain**: the wasm binding hand-writes the C++
  `operator new`/`delete` shims and CI pins wasi-sdk 35 to match the
  `__wasi_sdk_major__` guard; a libc++ or wasi-sdk upgrade could change the
  required shims. *Revisit if* the wasm build breaks on a toolchain bump.
- **Min-cost flow wall on large (d+1)-partite instances**: the criterion suite
  (issue #20) shows the construction is cheap relative to the LEMON solve, and
  the solve time explodes with the network's vertex/edge counts: a uniform
  d=2 n=256 instance (33.5M edges, 131k vertices) already takes minutes per
  solve, while d=4 n=32 and d=5 n=16 reach 84M–134M edges. The dense-edge
  construction, not the histogram input, is the bottleneck past ~2^16 cells.
  *Revisit when* the pure-Rust Network Simplex port (ADR-0001) or the 1D fast
  path lands — they should target exactly these sizes — or when a binding user
  hits them in production (then: measure real workloads first, per
  `perf-profile-first`).
- **Benchmark memory readings include a baseline**: the `memory` benches read
  `getrusage(RUSAGE_SELF).ru_maxrss` from a child that runs the full
  build-and-solve, so each reading includes the bench binary's own load-time
  RSS (single-digit MB, identical across sizes). *Revisit if* readings at the
  small end of the sweep start to matter (e.g., for a memory-budget claim),
  then: subtract a measured empty-child baseline.
- **Quick mode via bench re-exec**: criterion 0.7/0.8 exposes quick mode only
  through its `--quick` CLI flag (the config is private, no builder method),
  so the `quick` benchmark profile re-execs the bench binary once with
  `--quick` appended; every quick run therefore briefly spawns a second copy
  of itself, which single-process wrappers or profilers may not expect.
  *Revisit when* criterion grows a programmatic quick-mode builder (then drop
  the re-exec and its guard) or a tool breaks on the doubled process.
- **Binding overhead is measured across processes**: the Python harness
  (issue #21) derives the binding's overhead by subtracting the core
  end-to-end medians recorded from a separate criterion process (#20); the
  spread is ±5% with no consistent sign (cross-process scheduling/cache
  context), so only the scalar-floor probe (~1.6 µs) is a clean in-process
  reading. The Julia harness (issue #22) resolved this for its surface: it
  times the cdylib solve in-process (a raw `ccall` with the binding wrapper
  excluded), so its overhead reading (0.1–0.2 µs) needs no cross-reference.
  *Revisit if* a sub-µs overhead claim is needed for Python, or the R
  harness (#23) requires in-process core timing (it can interop with the
  core more directly than Python can).
- **The Julia EMD comparison is approximate for the Tulip LP backend**:
  `ExactOptimalTransport.jl` solves with Tulip's interior-point method,
  which stops at an optimality tolerance — its cost matches the exact
  optimum only within ~1e-8 relative at the recorded sizes (the harness
  asserts ≤ 1e-6 relative). `PythonOT.jl` (POT network simplex) matches
  exactly and is the value-for-value reference. *Revisit if* a
  value-for-value claim against an independent pure-Julia implementation
  is needed (then: tighten Tulip's tolerance or report the deviation
  bounds explicitly).
- **The Julia benchmark records quick-profile results only**: the recorded
  run (docs/benchmarks.md) uses the `quick` profile (~90 support points);
  the `full` profile (n4096-scale overhead, ~410-point comparisons) runs
  via `WASSERSTEIN_BENCH_PROFILE=full` but was not recorded. *Revisit if*
  the published benchmarks need Julia numbers at the core full-sweep
  sizes, or the R harness (#23) needs comparable sizes.
- **scipy's N-D comparison is not value-for-value**:
  `scipy.stats.wasserstein_distance_nd` fixes the Euclidean ground cost,
  while the core uses Manhattan (L1), so the recorded comparison reports
  speed plus a Euclidean lower bound for d ≥ 2, not an exact match (POT and
  scipy 1D do match exactly). *Revisit if* scipy grows a ground-cost
  parameter for `wasserstein_distance_nd` or the core gains an L2 cost
  option (then: rerun the comparison value-for-value).- **The R binding's overhead attribution is cross-process, like #21's**:
  the recorded end-to-end medians sit +0.5–10% above the #20 core medians
  with mixed signs (d1 n4096 measured *faster* than the recorded value),
  so the spread is measurement context, not binding cost; the scalar-floor
  probe (5.0 µs) bounds the fixed per-call cost. The #14 note suggested
  timing the core in-process via `.Call`; the harness instead reuses the
  #20 medians (the #21 shape) because the R binding's `.Call` path *is*
  the core path — the wrapper's checks are what the scalar floor measures.
  *Revisit if* an overhead regression gate above ~5% is wanted (then:
  expose a raw-ffi entry point to time directly via `.Call`, or re-measure
  the #20 medians same-day as the binding run).
- **transport's N-D path fixes the Euclidean ground cost**: the `wpp()`
  route takes no cost matrix (`costm` applies only to numeric/1D inputs),
  so the d ≥ 2 comparison reports speed plus a Euclidean lower bound, not
  value-for-value (transport 1D and T4transport match exactly). *Revisit
  if* transport grows a multi-d cost-matrix API or the core gains an L2
  cost option (then: rerun the comparison value-for-value).
