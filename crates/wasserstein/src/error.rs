//! Error types for the Wasserstein crate.

/// Errors produced while validating a transport problem, building its flow
/// network, or solving it.
#[derive(Debug, PartialEq, thiserror::Error)]
#[non_exhaustive]
pub enum WassersteinError {
    /// A flow network was built without a positive maximum capacity.
    #[error("need a positive max-capacity on the graph, got {capacity}")]
    ZeroCapacity {
        /// The rejected capacity.
        capacity: usize,
    },
    /// A vertex index did not refer to a vertex of the network.
    #[error("vertex index {index} is out of range: the network has {len} vertices")]
    IndexOutOfRange {
        /// The rejected index.
        index: usize,
        /// The number of vertices the network holds.
        len: usize,
    },
    /// The solver assigned a negative flow to some edge.
    #[error("solver assigned negative flow {flow} on edge {left} -> {right}")]
    NegativeFlow {
        /// The negative flow found.
        flow: i64,
        /// Index of the edge's left endpoint.
        left: usize,
        /// Index of the edge's right endpoint.
        right: usize,
    },
    /// The two histograms have different shapes.
    #[error(
        "Wasserstein distance is not defined between histograms of different shapes: \
         {left:?} vs {right:?}"
    )]
    ShapeMismatch {
        /// Shape of the left histogram.
        left: Vec<usize>,
        /// Shape of the right histogram.
        right: Vec<usize>,
    },
    /// The total mass exceeds the range the solver can represent.
    #[error("total supply {supply} exceeds the solver's representable range")]
    SupplyOverflow {
        /// The total supply.
        supply: u64,
    },
    /// Total supply and total demand differ.
    #[error("unbalanced transport: total supply {supply} differs from total demand {demand}")]
    Unbalanced {
        /// Total supply.
        supply: u64,
        /// Total demand.
        demand: u64,
    },
}
