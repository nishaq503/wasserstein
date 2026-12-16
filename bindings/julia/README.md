# Wasserstein.jl

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. An **exact**
multi-dimensional solution: `OptimalTransport.jl`-style 1D tools are limited
to one dimension, and Sinkhorn-style methods approximate the transport.

Julia binding over the [`wasserstein-ffi`](https://crates.io/crates/wasserstein-ffi)
C ABI of the [`wasserstein`](https://crates.io/crates/wasserstein) Rust core
(see `docs/adr/0003` in the repository).

## Install

```julia
] add Wasserstein
```

The package compiles the Rust core at install time (`deps/build.jl`), so a
**Rust toolchain (cargo) must be on PATH**. A registry install fetches the
pinned Rust sources from the repository over the network; a development
checkout builds from the local cargo workspace instead. The compiled library
is staged in the package's named [Scratch](https://github.com/JuliaLang/Scratch.jl)
space and `dlopen`ed on first use.

## Quickstart

```julia
using Wasserstein: Wasserstein, wasserstein

# Two 1D histograms with equal total supply (10.0 each).
left = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]
right = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]

wasserstein(left, right)  # 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```julia
left = [3.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 0.0]
right = [0.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 3.0]

wasserstein(left, right)  # 12 = 3 x 4
```

Inputs are any N-dimensional arrays of floating-point masses (views and
non-`Float64` float types are copied internally); the two arrays must share a
shape and carry equal total **supply** and **demand**.

## How it works

The binding passes flat buffers and shapes through the C ABI to the same core
as the Rust crate: it validates the problem, builds the **(d+1)-partite
graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416),
and solves its **min-cost max-flow** with LEMON Network Simplex. Julia's
column-major arrays are presented to the row-major ABI by reversing the axis
order — valid because the Manhattan **ground cost** is invariant under a
consistent relabelling of both grids.

Rejected problems throw `WassersteinError` (status 1 = shape mismatch, 2 =
unbalanced, 3 = solver failure, 4 = invalid argument).

## API reference

- `wasserstein(left, right) -> Float64`
- `WassersteinError <: Exception` with `status` and `message` fields.
- Docstring: `?Wasserstein.wasserstein`

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
