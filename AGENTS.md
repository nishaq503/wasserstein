# AGENTS.md

## Build, Lint & Test Commands

Always scope commands to the specific crate being modified during iteration (`-p <crate>`), then run workspace-wide checks before finishing.
This is a Rust-only project and uses `clippy` and `rustfmt` for lints and auto-formatting.

## Rust & Web Conventions

- **Dependencies:**
  - The internal dependencies among the three workspace members have already been defined. Do not remove or change them.
  - For external dependencies, use `cargo` to add a new dependency to the relevant crate, i.e. `cargo add <new-dependency> -p <crate-that-needs-it>". Then run`cargo autoinherit` to move the dependency to the root Cargo.toml and allow the crate to inherit it.
- **Error Handling:** Use `thiserror` for typed errors in `shared` and `backend`; convert to HTTP responses or `anyhow::Result` only at the `frontend` boundary.
- **Lint Suppressions:** Prefer `#[expect(...)]` over `#[allow(...)]` so stale lints are caught.

## Guardrails

- **Always:** Run `cargo fmt --all` and `cargo clippy` before completing a task.
- **Ask first:** Before adding new external dependencies, modifying database migrations, or changing auth/session logic.
- **Never:** Commit `.env` files, hardcode secrets, or edit generated files in `dist/`, `target/` (once applied).
- **Never:** Write tests for tautologies or trivial code that does not provide meaningful coverage.

## Definition of Done

A task is complete only when:

1. New or modified behavior has unit or integration test coverage.
2. Loop through the following steps until all issues are resolved:
  1. Use auto-fixers first to minimize manual writes (`cargo clippy --fix --allow-dirty`).
  2. Resolve any remaining warnings (`cargo clippy <crates or features or targets> -- -D warnings`)
  3. Ensure all tests pass (`cargo test -p <crate> <any features or targets>`)
3. Auto formatter (`cargo fmt --all`)
4. If all checks pass (`git add .`, `git commit -m "..."`)

## Git Guidelines

- Commit frequently with small, self-contained units-of-work.
- Use descriptive commit messages.
- For each unit of work, squash your commits and describe it in the commit message.
- Maintain a linear Git history by using feature branches and rebasing instead of merging.
