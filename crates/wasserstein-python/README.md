# wasserstein-distance (Python)

Computes the **Kantorovich–Wasserstein distance** between two **histograms**
(discretized distributions: nonnegative **masses** on a regular grid) of
arbitrary dimensionality, exactly, via **min-cost max-flow**. This is an
**exact** multi-dimensional solution: `scipy.stats.wasserstein_distance` is
limited to one dimension, and Sinkhorn-style methods approximate the
transport.

Built with [PyO3](https://pyo3.rs) and
[maturin](https://github.com/pyo3/maturin) over the
[`wasserstein`](https://crates.io/crates/wasserstein) Rust core. The
distribution on PyPI is `wasserstein-distance`; the import name is
`wasserstein`.

## Install

```sh
pip install wasserstein-distance
```

Requires Python 3.10+ (abi3: one wheel works across versions) and `numpy`.
Linux, macOS, and Windows wheels.

## Quickstart

```python
import numpy as np
import wasserstein

# Two 1D histograms with equal total supply (10.0 each).
left = np.array([2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0])
right = np.array([0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0])

distance = wasserstein.wasserstein(left, right)  # 22, verified against an LP
```

Any dimensionality works. A realistic 2D case — three units of mass moved
diagonally across a 3×3 grid at a Manhattan **ground cost** of 4 per unit:

```python
left = np.zeros((3, 3));  left[0, 0] = 3.0
right = np.zeros((3, 3)); right[2, 2] = 3.0

distance = wasserstein.wasserstein(left, right)  # 12 = 3 x 4
```

Inputs must be `numpy` arrays of floating-point dtype (non-contiguous arrays,
such as transposed views, are supported).

## How it works

The binding converts the `numpy` buffers to `ndarray` views and calls the
same core as the Rust crate: it validates equal shapes and equal total
**supply** and **demand**, builds the **(d+1)-partite graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416),
and solves its **min-cost max-flow** with LEMON Network Simplex. Rejected
problems raise `ValueError` (shape mismatch, unbalanced transport); wrong
input types raise `TypeError`.

## API reference

- `wasserstein.wasserstein(left: np.ndarray, right: np.ndarray) -> float`
- Errors: `ValueError` for shape mismatch / unbalanced transport,
  `TypeError` for non-float or non-array inputs.

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
