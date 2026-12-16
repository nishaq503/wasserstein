//! Crate-internal boundary to the min-cost flow solver.
//!
//! The boundary isolates the C++ solver so implementations are
//! interchangeable (ADR-0001): the deferred pure-Rust port replaces
//! [`LemonSolver`] drop-in, and solver-specific concerns such as numeric
//! ranges live here rather than in the FFI or the network construction.

use crate::error::WassersteinError;
use crate::graph::Graph;

/// Solves the min-cost flow instance described by a [`Graph`].
///
/// Implementations route exactly the graph's supply at minimum total cost
/// and write the per-edge flows back into the graph.
pub trait Solver {
    /// Routes the graph's supply and writes the per-edge flows into the
    /// graph, returning the total cost of the flow.
    ///
    /// # Errors
    ///
    /// Returns [`WassersteinError::SolverFailure`] if the solver does not
    /// find an optimal flow or assigns a meaningfully negative flow to an
    /// edge.
    fn solve(&self, graph: &mut Graph) -> Result<f64, WassersteinError>;
}

/// Default [`Solver`]: LEMON's Network Simplex via the `mcmf.cpp` shim.
#[derive(Debug, Default)]
pub struct LemonSolver;

impl Solver for LemonSolver {
    fn solve(&self, graph: &mut Graph) -> Result<f64, WassersteinError> {
        let num_vertices = graph.vertices.len();
        let num_edges = graph.edges.len();
        tracing::debug!(
            num_vertices,
            num_edges,
            max_capacity = graph.max_capacity,
            "solving min-cost max-flow"
        );
        let vertex_supplies: Vec<f64> = graph.vertices.iter().map(|v| v.supply).collect();
        let edges_left: Vec<i64> = graph.edges.iter().map(|e| e.left as i64).collect();
        let edges_right: Vec<i64> = graph.edges.iter().map(|e| e.right as i64).collect();
        let edge_costs: Vec<f64> = graph.edges.iter().map(|e| e.cost).collect();
        let mut edge_flows = vec![0.0_f64; num_edges];
        let total_cost = min_cost_max_flow_f64(
            num_vertices as i64,
            num_edges as i64,
            graph.max_capacity,
            vertex_supplies.as_ptr(),
            edges_left.as_ptr(),
            edges_right.as_ptr(),
            edge_costs.as_ptr(),
            edge_flows.as_mut_ptr(),
        );
        if total_cost.is_nan() {
            return Err(WassersteinError::SolverFailure {
                reason: "the solver did not find an optimal flow".to_owned(),
            });
        }
        // Rounding-level negative flows are solver noise; anything larger
        // violates the flow invariant.
        let tolerance = f64::EPSILON * num_edges.max(1) as f64 * graph.max_capacity.max(1.0);
        for (edge, &flow) in graph.edges.iter_mut().zip(edge_flows.iter()) {
            if flow < -tolerance {
                return Err(WassersteinError::SolverFailure {
                    reason: format!(
                        "solver assigned negative flow {flow} on edge {} -> {}",
                        edge.left, edge.right
                    ),
                });
            }
            edge.flow = flow.max(0.0);
        }
        tracing::debug!(total_cost, "min-cost max-flow solved");
        Ok(total_cost)
    }
}

#[link(name = "wasserstein")]
#[expect(unsafe_code, reason = "FFI boundary: declarations for the C++ solver")]
unsafe extern "C" {
    /// FFI: solves the min-cost max-flow problem and writes per-edge flows
    /// into `edge_flows`, returning the total cost, or `NaN` if the solver
    /// did not reach an optimal flow.
    ///
    /// Callers must pass valid, non-null, distinct pointers; `vertex_supplies`
    /// must have `num_vertices` slots and `edges_left`, `edges_right`,
    /// `edge_costs`, and `edge_flows` must have `num_edges` slots.
    safe fn min_cost_max_flow_f64(
        num_vertices: i64,
        num_edges: i64,
        max_capacity: f64,
        vertex_supplies: *const f64,
        edges_left: *const i64,
        edges_right: *const i64,
        edge_costs: *const f64,
        edge_flows: *mut f64,
    ) -> f64;
}
