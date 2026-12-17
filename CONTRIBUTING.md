# Contributing

## Development setup

Two tools keep the repository's checks and versions consistent:

- **[prek](https://prek.j178.dev)** — a fast, single-binary pre-commit
  framework. Runs `cargo fmt --check` and
  `cargo clippy --workspace --all-targets -- -D warnings` on commit
  (configuration in [`prek.toml`](prek.toml)). Tests and the full
  definition-of-done stay in CI.
- **[romnn/bumpversion](https://github.com/romnn/bumpversion)** — a Rust
  rewrite of bump2version that manages each artifact's version strings
  independently (ADR-0004). One config per artifact under
  [`bump/`](bump/).

Install the tools:

```sh
# prek: brew, cargo, or a precompiled binary from its releases page
brew install j178/tap/prek        # or: cargo install prek
prek install                     # wire the git hook (run once per clone)

# bumpversion: brew, cargo, or a precompiled binary from its releases page
brew install --cask romnn/tap/bumpversion   # or: cargo install --locked bumpversion-cli

# actionlint: lints .github/workflows/*.yml on commit (the prek hook needs it)
brew install actionlint           # or: a precompiled binary from its releases page
```

## Versioning

Every published artifact carries its own version and releases on its own
cadence (ADR-0004). To bump one:

```sh
bumpversion --config-file bump/<artifact>.toml <major|minor|patch>
```

`<artifact>` is one of `wasserstein`, `ffi`, `python` (the PyO3 crate and
its PyPI distribution together), `wasm`, `npm`, `wasserstein-jl`, `r`.

A bump rewrites the artifact's version strings, refreshes `Cargo.lock` for
the cargo artifacts, and commits — it does not tag. Tags stay manual: the
release workflow (`.github/workflows/release.yml`) is single-tag, and the
first real release is tracked in issue #16.

Use `--dry-run --verbose` to preview a bump without writing anything.

Note: bumping the core (`bump/wasserstein.toml`) also moves the workspace
dependency range in the root `Cargo.toml`, which cargo requires to match the
local core version. A minor/major core bump therefore travels with the
binding dependency updates documented in ADR-0004.
