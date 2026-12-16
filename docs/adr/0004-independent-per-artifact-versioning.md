# Independent per-artifact versioning

Every published artifact (the Rust crates, PyPI, Julia, R, npm, MATLAB)
carries its own version and releases on its own cadence; a core change does
not force every binding to re-release. Decided 2026-12-16 (issue #15) after
weighing a lockstep tag that would move all artifacts together.

## Considered options

- **Lockstep versions + one tag for everything**: simplest to reason about,
  but a one-line core fix would force every registry to re-release, and
  registries with slow review cycles (CRAN) would hold back the rest.
- **Independent versions (chosen)**: each artifact moves when it has a
  change or deliberately adopts a new core range.

## Consequences

- Cargo members declare explicit `version` fields; `[workspace.package]`
  carries no shared version.
- Published bindings depend on the core by version range (a path dependency
  `wasserstein = { version = "0.1.0", path = ... }` publishes as
  `wasserstein = "0.1.0"`, i.e. `^0.1.0`), so a core 0.2.0 does not force
  binding re-releases. The cost: cargo requires the local core's version to
  satisfy the workspace dependency's range, so the first core bump past
  0.1.x must update that range in the same commit.
- Release cadence per registry: an artifact re-releases when it changes
  (crates.io, PyPI, npm: automated via the release workflow; Julia:
  JuliaRegistrator PR; CRAN: manual submission; MATLAB: GitHub release
  assets). The single `v*`-tag workflow publishes everything at once;
  re-releasing one artifact on its own needs a per-artifact trigger
  (deferred, `docs/future-works.md`).
- `wasserstein-ffi` keeps the C ABI stable within a major version: the
  status enum and the three exported functions are the ABI surface; a
  breaking change bumps the major and ships a regenerated header.
