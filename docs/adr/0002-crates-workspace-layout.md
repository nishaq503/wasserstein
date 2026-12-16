# crates/ workspace with bindings/ for non-cargo languages

A single-crate library is becoming a core plus six language surfaces. The repo
becomes a cargo workspace under `crates/` — `wasserstein` (core),
`wasserstein-ffi` (cdylib), `wasserstein-python` (PyO3 module), with
`wasserstein-wasm` joining when its milestone lands — plus `bindings/` for
`Wasserstein.jl`, the R package, MATLAB wrappers, and C/C++ usage docs. Julia
and R packages are not cargo members; the monorepo keeps every surface
version-locked in one CI.

## Considered Options

- Flat layout (core at repo root): cluttered root and awkward workspace globs
  once bindings multiply.
- Separate repos per binding: cleanest CI isolation, but cross-repo versioning
  pain and duplicated lint/CI configuration.