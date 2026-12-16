# Wasserstein

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow** on the
**(d+1)-partite graph** construction of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416)
(solved with the LEMON Network Simplex implementation, vendored).

This is an **exact** multi-dimensional solution: tools such as
`scipy.stats.wasserstein_distance` are limited to one dimension, and
Sinkhorn-style methods approximate the transport. This implementation solves
the full transport problem — equal **supply** and **demand** moved at minimal
total **ground cost** — with no approximation.

## Packages

| Language | Package | Install | Docs |
| -------- | ------- | ------- | ---- |
| Rust | [`wasserstein`](https://crates.io/crates/wasserstein) | `cargo add wasserstein` | [README](crates/wasserstein/README.md) · [docs.rs](https://docs.rs/wasserstein) |
| Python | [`wasserstein-distance`](https://pypi.org/project/wasserstein-distance/) | `pip install wasserstein-distance` | [README](crates/wasserstein-python/README.md) |
| Julia | `Wasserstein.jl` (General Registry) | `Pkg.add("Wasserstein")` | [README](bindings/julia/README.md) |
| R | `Wasserstein` (CRAN) | `install.packages("Wasserstein")` | [README](bindings/r/README.md) |
| C / C++ | `wasserstein-ffi` (stable C ABI) | `cargo add wasserstein-ffi` | [README](crates/wasserstein-ffi/README.md) · [guide](docs/c-cpp.md) |
| WebAssembly | `wasserstein` (1D histograms) | `npm install wasserstein` | [README](crates/wasserstein-wasm/README.md) |
| MATLAB | in-repo script over the C ABI | see [README](bindings/matlab/README.md) | — |

The Julia, R, MATLAB, C/C++, and WASM bindings all sit on one shared core:
the `wasserstein` Rust crate, reached directly (Rust, WASM) or through a
single stable C ABI (`wasserstein-ffi`). The strategy is recorded in
[docs/adr/0003](docs/adr/0003-pyo3-for-python-cabi-for-rest.md).

## Repository layout

- `crates/wasserstein` — core library: builds the (d+1)-partite flow network
  and solves it with min-cost max-flow (LEMON Network Simplex)
- `crates/wasserstein-ffi` — C ABI cdylib + generated headers
- `crates/wasserstein-python` — PyO3/maturin Python module
- `crates/wasserstein-wasm` — wasm-bindgen module (1D histograms)
- `bindings/julia`, `bindings/r`, `bindings/matlab` — language bindings
- `docs/adr/` — decision records; `GLOSSARY.md` — domain vocabulary

## Status

![CI](https://github.com/nishaq503/wasserstein/actions/workflows/ci.yml/badge.svg)

All bindings reproduce the same reference distances verified against an
independent transportation LP (scipy HiGHS) with Manhattan ground costs.
Publishing to crates.io, PyPI, the Julia General Registry, CRAN, and npm is
tracked under the modernization milestones (issues #1–#8).

## License

MIT — see [LICENSE](LICENSE).
