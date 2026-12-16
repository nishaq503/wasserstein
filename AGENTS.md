# AGENTS.md

## Repository layout

- `crates/wasserstein` — core library: builds the (d+1)-partite flow network for two histograms and solves it with min-cost max-flow (LEMON Network Simplex via `mcmf.cpp`; LEMON is vendored under `crates/wasserstein/lemon`)
- `crates/wasserstein-ffi` — C ABI cdylib + cbindgen header for non-Rust consumers (milestone M3)
- `crates/wasserstein-python` — PyO3/maturin Python module (milestone M4)
- `bindings/` — non-cargo surfaces: `Wasserstein.jl` (M5), R package (M6), WASM/MATLAB/C/C++ (M7)
- `docs/adr/` — decision records; `GLOSSARY.md` — domain vocabulary; `docs/future-works.md` — deferred ideas
- The overarching modernization effort is issue #1; milestones are issues #2–#8

## Build, Lint & Test Commands

Always scope commands to the specific crate being modified during iteration (`-p <crate>`), then run workspace-wide checks before finishing.
This is a Rust-only project and uses `clippy` and `rustfmt` for lints and auto-formatting.

- `cargo fmt --all`
- `cargo clippy --workspace --all-targets -- -D warnings`
- `cargo test --workspace`
- `cargo deny check`

## Rust Conventions

- **Dependencies:**
  - The internal dependencies among the workspace members are already defined in the root `Cargo.toml`. Do not remove or change them.
  - For external dependencies, use `cargo add <new-dependency> -p <crate-that-needs-it>`, then run `cargo autoinherit` to move the dependency to the root `Cargo.toml` `[workspace.dependencies]` and let members inherit it.
- **Error Handling:** Use `thiserror` for typed errors in core crates (`wasserstein`, `wasserstein-ffi`); convert to language-native errors at binding boundaries (PyO3 exceptions, Julia exceptions, R conditions, C status codes). Use `anyhow` only in throwaway binaries and examples.
- **Logging:** Use `tracing` for structured logging; never `println!`/`eprintln!` (CONSTITUTION.md).
- **Lint Suppressions:** Prefer `#[expect(...)]` over `#[allow(...)]` so stale lints are caught.

## Guardrails

- **Always:** Run `cargo fmt --all` and `cargo clippy` before completing a task.
- **Ask first:** Before adding new external dependencies or changing the C ABI or the solver boundary.
- **Never:** Commit `.env` files, hardcode secrets, or edit generated files in `dist/`, `target/` (once applied).
- **Never:** Write tests for tautologies or trivial code that does not provide meaningful coverage.

## Definition of Done

A task is complete only when:

1. New or modified behavior has unit or integration test coverage.
2. Loop through the following steps until all issues are resolved:
   1. Use auto-fixers first to minimize manual writes (`cargo clippy --fix --allow-dirty`).
   2. Resolve any remaining warnings (`cargo clippy --workspace --all-targets -- -D warnings`).
   3. Ensure all tests pass (`cargo test --workspace`).
3. Auto formatter (`cargo fmt --all`).
4. If all checks pass (`git add .`, `git commit -m "..."`).

## Git Guidelines

- Commit frequently with small, self-contained units-of-work.
- Use descriptive commit messages.
- For each unit of work, squash your commits and describe it in the commit message.
- Maintain a linear Git history by using feature branches and rebasing instead of merging.