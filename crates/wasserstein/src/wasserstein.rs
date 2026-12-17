//! Wasserstein distance between histograms via min-cost max-flow.

use ndarray::ArrayViewD;

use crate::error::WassersteinError;
use crate::graph::{Edge, Graph, Vertex};
use crate::solver::{LemonSolver, Solver};

/// Computes the Kantorovich–Wasserstein distance between two histograms
/// of arbitrary dimensionality.
///
/// Builds the (d+1)-partite flow network of Auricchio, Bassetti, Gualandi &
/// Veneroni for the two d-dimensional histograms — the min-cost max-flow on
/// that network equals the distance — and solves it with the crate's
/// default min-cost flow solver. The 1D case is the bipartite graph; the
/// 2D case is the three-layer network.
///
/// # Errors
///
/// Returns [`WassersteinError::ShapeMismatch`] if the histograms have
/// different shapes, [`WassersteinError::Unbalanced`] if total supply does
/// not equal total demand, or [`WassersteinError::SolverFailure`] if the
/// solver fails.
#[expect(
    clippy::needless_pass_by_value,
    reason = "ArrayViewD is a Copy view; by-value is the idiomatic way to pass ndarray views"
)]
pub fn wasserstein(
    left: ArrayViewD<'_, f64>,
    right: ArrayViewD<'_, f64>,
) -> Result<f64, WassersteinError> {
    let dims = left.shape();
    if dims != right.shape() {
        return Err(WassersteinError::ShapeMismatch {
            left: dims.to_vec(),
            right: right.shape().to_vec(),
        });
    }

    let d = dims.len();
    let num_cells: usize = dims.iter().product();
    let total_supply: f64 = left.iter().sum();
    let total_demand: f64 = right.iter().sum();

    // Float sums of the same multiset of masses can differ by rounding;
    // compare with a relative tolerance scaled by the number of cells.
    let cell_count = num_cells.max(1) as f64;
    let tolerance = f64::EPSILON * cell_count * total_supply.abs().max(total_demand.abs());
    if (total_supply - total_demand).abs() > tolerance {
        return Err(WassersteinError::Unbalanced {
            supply: total_supply,
            demand: total_demand,
        });
    }
    if d == 0 || num_cells == 0 {
        // Scalar histograms: a single cell, zero ground cost. Empty grids:
        // no mass to move.
        return Ok(0.0);
    }

    let mut graph = build_network(&left, &right, total_supply);
    LemonSolver.solve(&mut graph)
}

/// Builds the (d+1)-partite flow network for two histograms over the
/// shared grid.
///
/// Layer 0 holds the sources (+supply), layer d the sinks (-demand), and
/// each intermediate layer k holds transshipment vertices that keep the
/// first d-k grid coordinates and have shifted the last k. Every edge
/// shifts exactly one coordinate, so a source-to-sink path costs exactly
/// the Manhattan distance between the two cells.
#[must_use]
#[doc(hidden)]
pub fn build_network(
    left: &ArrayViewD<'_, f64>,
    right: &ArrayViewD<'_, f64>,
    total_supply: f64,
) -> Graph {
    let dims = left.shape();
    let d = dims.len();
    let num_cells: usize = dims.iter().product();

    // Row-major strides over the shared grid.
    let mut strides = vec![0_usize; d];
    let mut stride = 1_usize;
    for k in (0..d).rev() {
        strides[k] = stride;
        stride *= dims[k];
    }

    // Vertex position = layer * num_cells + flat cell index. Layer 0 holds
    // the sources (+supply), layer d the sinks (-demand); the intermediate
    // layers are zero-supply transshipment vertices.
    let mut vertices = Vec::with_capacity((d + 1) * num_cells);
    for &mass in left {
        vertices.push(Vertex { supply: mass });
    }
    vertices.extend((0..(d - 1) * num_cells).map(|_| Vertex { supply: 0.0 }));
    for &mass in right {
        vertices.push(Vertex { supply: -mass });
    }

    // Transition from layer k-1 to layer k shifts coordinate d-k, so each
    // edge changes a single coordinate and costs that coordinate's
    // absolute difference.
    let mut edges = Vec::with_capacity(num_cells * dims.iter().sum::<usize>());
    for layer in 1..=d {
        let coord = d - layer;
        let dim = dims[coord];
        let step = strides[coord];
        let from = (layer - 1) * num_cells;
        let to = layer * num_cells;
        for flat in 0..num_cells {
            let value = (flat / step) % dim;
            let base = flat - value * step;
            for next in 0..dim {
                edges.push(Edge {
                    left: from + flat,
                    right: to + base + next * step,
                    cost: value.abs_diff(next) as f64,
                    flow: 0.0,
                });
            }
        }
    }

    Graph {
        vertices,
        edges,
        max_capacity: total_supply,
    }
}
