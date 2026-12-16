# Hook and version-bump tooling

Pre-commit checks run through **prek** with all-local hooks in `prek.toml`
(`cargo fmt --check`, `cargo clippy -D warnings`); version bumps run through
**romnn/bumpversion** — a Rust rewrite of bump2version — with one config per
artifact under `bump/` (ADR-0004's independent versions). Decided
2026-12-16 after comparing candidates; setup lives in `CONTRIBUTING.md`.

## Considered options

- **bump-my-version** (the maintained Python bump2version successor): the
  richest feature set, but it needs a Python runtime at a Rust-first repo
  root. Kept as the fallback if romnn/bumpversion proves thin.
- **release-plz**: Rust-native release automation, but it covers only the
  cargo crates (misses pyproject/Julia/CRAN/npm) and overlaps the
  `.github/workflows/release.yml` publish flow.
- **pre-commit + remote hook repos**: the ecosystem default, but prek is a
  faster drop-in replacement with the same config surface, and all-local
  hooks avoid pinning external repo revisions for repo-specific cargo
  commands.

## Consequences

- Bumps commit but do not tag: the release workflow is single-tag, so
  per-artifact tagging is deferred (`docs/future-works.md`).
- Cargo artifacts' configs carry the documented romnn/bumpversion pattern
  (`pre_commit_hooks` refresh + `additional_files`) so `Cargo.lock` stays in
  the release commit.
- The core crate's config also rewrites the root `Cargo.toml` workspace
  dependency range, which cargo requires to match the local core version.
