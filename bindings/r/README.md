# Wasserstein (R)

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. An **exact**
multi-dimensional solution: `transport::wasserstein()` is limited to one
dimension, and Sinkhorn-style methods approximate the transport.

R binding over the [`wasserstein-ffi`](https://crates.io/crates/wasserstein-ffi)
C ABI of the [`wasserstein`](https://crates.io/crates/wasserstein) Rust core
(see `docs/adr/0003` in the repository).

## Install

```r
install.packages("Wasserstein")
```

Installing from the repository source (`devtools::install()` /
`remotes::install_local()`) compiles the Rust core with cargo, so a **Rust
toolchain must be on PATH**; pre-built CRAN tarballs ship the library
staged in `inst/lib`.

## Quickstart

```r
library(Wasserstein)

# Two 1D histograms with equal total supply (10.0 each).
left <- c(2, 1, 0, 0, 3, 0, 4)
right <- c(0, 5, 3, 0, 2, 0, 0)

wasserstein(left, right)  # 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```r
left <- matrix(c(3, 0, 0, 0, 0, 0, 0, 0, 0), nrow = 3)
right <- matrix(c(0, 0, 0, 0, 0, 0, 0, 0, 3), nrow = 3)

wasserstein(left, right)  # 12 = 3 x 4
```

Inputs are numeric vectors or arrays of masses; the two arrays must share a
shape and carry equal total **supply** and **demand**. R's column-major
storage is handled internally (dimensions are reversed before the call; the
Manhattan **ground cost** is invariant under this consistent relabelling).

## How it works

The wrapper flattens the histograms and calls the C ABI, which validates the
problem and hands it to the same core as the Rust crate: it builds the
**(d+1)-partite graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416)
and solves its **min-cost max-flow** with LEMON Network Simplex.

Rejected problems raise an R condition: shape mismatch ("different shapes"),
unbalanced transport ("unbalanced"), `NA` masses, or non-numeric input.

## API reference

- `wasserstein(left, right) -> numeric`
- Help: `?wasserstein` (man page in `man/`)

## License

MIT — see [LICENSE](LICENSE).
