# Wasserstein (MATLAB)

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. An **exact**
multi-dimensional solution, unlike 1D-only or approximate (Sinkhorn-style)
tools.

MATLAB binding over the [`wasserstein-ffi`](https://crates.io/crates/wasserstein-ffi)
C ABI through MATLAB's `loadlibrary`/`calllib` interface (see
`docs/adr/0003` in the repository). There is no MATLAB registry: this binding
ships in-repo and via GitHub release assets.

## Install

There is nothing to install beyond the shared library. Build the FFI once
from the repository root (a **Rust toolchain** is required):

```sh
cargo build --release -p wasserstein-ffi
```

Then add the binding directory to your path:

```matlab
addpath('<repo>/bindings/matlab')
```

The library is located relative to `wasserstein.m`, so no further setup is
needed.

## Quickstart

```matlab
% Two 1D histograms with equal total supply (10.0 each).
left = [2, 1, 0, 0, 3, 0, 4];
right = [0, 5, 3, 0, 2, 0, 0];

d = wasserstein(left, right)  % 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```matlab
left = [3 0 0; 0 0 0; 0 0 0];
right = [0 0 0; 0 0 0; 0 0 3];

d = wasserstein(left, right)  % 12 = 3 x 4
```

Inputs must be `double` arrays of equal shape with finite masses; the two
arrays must carry equal total **supply** and **demand**. MATLAB's
column-major storage is handled internally (shape vectors are reversed
before the call; the Manhattan **ground cost** is invariant under this
consistent relabelling).

## How it works

The binding passes flat buffers and shapes through the C ABI to the same core
as the Rust crate: it validates the problem, builds the **(d+1)-partite
graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416),
and solves its **min-cost max-flow** with LEMON Network Simplex. Rejected
problems (shape mismatch, unbalanced transport, solver failure) raise MATLAB
errors carrying the FFI's message.

## API reference

- `dist = wasserstein(left, right)` — see `help wasserstein`
- Verification: `test_wasserstein.m` runs the full regression suite by hand
  (MATLAB is not licensed in CI):
  `matlab -batch "addpath(bindings/matlab); test_wasserstein"`

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
