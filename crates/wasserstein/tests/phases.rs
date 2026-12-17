//! Integration tests for the doc(hidden) graph/solver seam (ADR-0006):
//! the phase-isolated path the benchmark suite drives must agree with the
//! end-to-end public API.

use ndarray::{IxDyn, arr1};
use wasserstein::solver::{LemonSolver, Solver};
use wasserstein::wasserstein::{build_network, wasserstein};

#[test]
fn construction_plus_solve_matches_end_to_end() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: two 1D histograms of equal total supply (reference: 22).
    let left = arr1(&[2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]);
    let right = arr1(&[0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]);
    let left = left.view().into_dimensionality::<IxDyn>()?;
    let right = right.view().into_dimensionality::<IxDyn>()?;
    let total_supply = left.iter().sum();

    // Act: build the network and solve it through the doc(hidden) modules.
    let mut graph = build_network(&left, &right, total_supply);
    let phased = LemonSolver.solve(&mut graph)?;
    let end_to_end = wasserstein(left, right)?;

    // Assert: both paths agree and hit the independent reference value.
    assert_close(phased, end_to_end);
    assert_close(phased, 22.0);
    Ok(())
}

fn assert_close(got: f64, want: f64) {
    assert!((got - want).abs() < 1e-9, "expected {want}, got {got}");
}
