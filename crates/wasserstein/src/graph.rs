//! Min-cost max-flow network structures.

/// A vertex in the flow network.
///
/// Supplies are positive for source vertices and negative for demand
/// (sink) vertices; transshipment vertices carry zero supply.
#[derive(Debug, Copy, Clone)]
pub struct Vertex {
    /// Signed supply: positive for sources, `-demand` for sinks.
    pub supply: f64,
}

/// An edge in the flow network between two vertices.
///
/// The ground cost across an edge is the distance between the endpoint
/// grid coordinates that the edge moves.
#[derive(Debug, Copy, Clone)]
pub struct Edge {
    /// Index of the edge's tail vertex.
    pub left: usize,
    /// Index of the edge's head vertex.
    pub right: usize,
    /// Ground cost of shipping along this edge.
    pub cost: f64,
    /// Flow assigned to this edge by the solver.
    pub flow: f64,
}

/// A flow network: vertices, candidate edges, and the maximum capacity
/// the solver may use.
#[derive(Debug)]
pub struct Graph {
    /// All vertices in the network.
    pub vertices: Vec<Vertex>,
    /// All candidate edges.
    pub edges: Vec<Edge>,
    /// Upper bound on the total flow the solver may route.
    pub max_capacity: f64,
}
