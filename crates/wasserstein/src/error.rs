//! Error types for the Wasserstein crate.

/// Errors produced while validating a transport problem or solving it.
#[derive(Debug, PartialEq, thiserror::Error)]
#[non_exhaustive]
pub enum WassersteinError {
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
    /// Total supply and total demand differ.
    #[error("unbalanced transport: total supply {supply} differs from total demand {demand}")]
    Unbalanced {
        /// Total supply.
        supply: f64,
        /// Total demand.
        demand: f64,
    },
    /// The solver failed to find an optimal flow.
    #[error("solver failure: {reason}")]
    SolverFailure {
        /// What went wrong inside the solver.
        reason: String,
    },
}
