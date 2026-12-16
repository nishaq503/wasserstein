# wasserstein

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. This is an
**exact** multi-dimensional solution: tools such as
`scipy.stats.wasserstein_distance` are limited to one dimension, and
Sinkhorn-style methods approximate the transport.

The construction follows
[Auricchio, Bassetti, Gualandi & Veneroni, "Linear Programming Formulations
for the Multi-Dimensional Wasserstein Distance"](https://arxiv.org/abs/1805.07416):
two d-dimensional **histograms** become a **(d+1)-partite graph** whose
**min-cost max-flow** equals their distance. The flow is solved with the
LEMON Network Simplex implementation (vendored, behind the solver boundary).

## Install

```sh
cargo add wasserstein
```

Requires Rust 1.85+. A C++ toolchain is needed to compile the vendored LEMON
solver (built with the `cc` crate).

## Quickstart

```rust
use ndarray::{arr1, IxDyn};
use wasserstein::wasserstein::wasserstein;

// Two 1D histograms with equal total supply (10.0 each).
let left = arr1(&[2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]);
let right = arr1(&[0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]);

let distance = wasserstein(
    left.view().into_dimensionality::<IxDyn>()?,
    right.view().into_dimensionality::<IxDyn>()?,
)?;
assert!((distance - 22.0).abs() < 1e-9); // verified against an independent LP
```

Any dimensionality works — d arrays, d+1 graph layers. A realistic 2D case:
three units of mass moved diagonally across a 3×3 grid cost a Manhattan
**ground cost** of 4 per unit:

```rust
use ndarray::{array, IxDyn};
use wasserstein::wasserstein::wasserstein;

let left = array![[3.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]];
let right = array![[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 3.0]];

let distance = wasserstein(
    left.view().into_dimensionality::<IxDyn>()?,
    right.view().into_dimensionality::<IxDyn>()?,
)?;
assert!((distance - 12.0).abs() < 1e-9); // 3 units x Manhattan distance 4
```

## How it works

1. Validate that both histograms share a shape and carry equal total
   **supply** and **demand** (within a float tolerance scaled by cell count).
2. Build the **(d+1)-partite graph**: d+1 layers, one per grid axis, plus
   source and sink carrying the **supply** and **demand**; edge capacities are
   the cell **masses**, edge costs are **ground costs** derived from grid
   coordinates (Manhattan distance).
3. Solve the **min-cost max-flow** with LEMON Network Simplex. The optimal
   cost is the Kantorovich–Wasserstein distance.

Errors (`WassersteinError`): `ShapeMismatch`, `Unbalanced`, `SolverFailure`.

## API reference

- `wasserstein::wasserstein::wasserstein(left: ArrayViewD<f64>, right: ArrayViewD<f64>) -> Result<f64, WassersteinError>`
- `wasserstein::error::WassersteinError`
- Full rustdoc: <https://docs.rs/wasserstein>

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
