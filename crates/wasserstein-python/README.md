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

## Benchmarks

Solver time vs. histogram size, measured as the median of 20 timed calls
per measurement (after one warm-up call) on sparse mass-weighted supports:
10% of grid cells carry integer masses 1–10, and the right side permutes
the left's masses within the shared support, so both totals are exactly
equal. All three solvers receive the same expanded support; the values
agree at every size (POT and the scipy 1D sorting algorithm exactly; the
scipy N-D LP dual uses a **Euclidean** ground cost, so for d ≥ 2 its
value is a lower bound, not the same problem).

One color per solver:

- **wasserstein-distance (this binding)** — min-cost max-flow over the
  core's (d+1)-partite construction, through the C ABI.
- **scipy.stats.wasserstein_distance / _nd** — the sorting-based 1D
  solver and the N-D LP dual (HiGHS, Euclidean cost).
- **POT ot.emd2** — exact network simplex on a dense bipartite
  formulation with an explicit Manhattan cost matrix.

scipy and POT work on the expanded support rather than the core's
(d+1)-partite graph — a formulation difference, not a faster kernel. For
each dimension, n is chosen so the expansion lands at ~20–100 support
points per side (the quick recording scale of the repository's benchmark
suite); the data and methodology are recorded in
[`docs/benchmarks.md`](../../../docs/benchmarks.md).

![Solver time vs. histogram size — d=1](benchmarks/plots/d1-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=2](benchmarks/plots/d2-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=3](benchmarks/plots/d3-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=4](benchmarks/plots/d4-solver-time-vs-n.svg)

![Solver time vs. histogram size — d=5](benchmarks/plots/d5-solver-time-vs-n.svg)

What the curves show (quick scale, 2026-12-20):

- **At d=1 the scipy sorting algorithm wins everywhere** (17.9–23.3 µs):
  O(n log n) over ~100 points, against the binding's dense 1D
  construction (135.8 µs at n=64, 113.6 ms at n=1024 — the n²-edge wall
  documented in `docs/future-works.md`) and POT's dense bipartite setup
  (47.1–320.4 µs).
- **At d ≥ 2 POT is fastest from ~16 points up** (72.5–509.5 µs). At the
  smallest supports (2–10 points) the binding and POT are within ~2× of
  each other (13.8–68.5 µs vs 44.6–46.0 µs): two different fixed costs.
- **The scipy N-D LP dual is the slowest exact solver at d ≥ 2** at every
  size (0.6–82.5 ms) — ~20× slower than the binding at ~100 points — and
  its value is a Euclidean lower bound anyway.

Regenerate the plots: `cd crates/wasserstein-python && uv sync --group
bench && uv run python benchmarks/plots.py`.

## API reference

- `wasserstein.wasserstein(left: np.ndarray, right: np.ndarray) -> float`
- Errors: `ValueError` for shape mismatch / unbalanced transport,
  `TypeError` for non-float or non-array inputs.

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
