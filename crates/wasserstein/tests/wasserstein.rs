//! Integration tests for the public `wasserstein` API.

use ndarray::{IxDyn, arr1, arr3, array};
use wasserstein::error::WassersteinError;
use wasserstein::wasserstein::wasserstein;

fn assert_close(got: f64, want: f64) {
    assert!((got - want).abs() < 1e-9, "expected {want}, got {got}");
}

fn assert_error(result: &Result<f64, WassersteinError>, expected: WassersteinError) {
    let expected: Result<f64, WassersteinError> = Err(expected);
    assert_eq!(result, &expected);
}

#[test]
fn one_dimensional_histograms_match_the_reference() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: two 1D histograms of equal total supply.
    let left = arr1(&[2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]);
    let right = arr1(&[0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]);

    // Act: the reference value 22 comes from an independent transportation
    // LP (scipy HiGHS) with Manhattan ground costs.
    let distance = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    )?;

    // Assert
    assert_close(distance, 22.0);
    Ok(())
}

#[test]
fn two_dimensional_histograms_match_the_reference() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: two 4x7 histograms of equal total supply (regression: 88).
    let row = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0];
    let left = array![row, row, row, row];
    let right_row = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0];
    let right = array![right_row, right_row, right_row, right_row];

    // Act: the reference value 88 comes from an independent transportation
    // LP (scipy HiGHS) with Manhattan ground costs.
    let distance = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    )?;

    // Assert
    assert_close(distance, 88.0);
    Ok(())
}

#[test]
fn two_dimensional_corner_move_matches_the_reference() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: a single unit of mass moved diagonally across the grid
    // (regression: 12 = 3 * (|0-0| + |0-2|) Manhattan distance).
    let left = array![[3.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]];
    let right = array![[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 3.0]];

    let distance = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    )?;

    assert_close(distance, 12.0);
    Ok(())
}

#[test]
fn three_dimensional_histograms_match_the_reference() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: two 2x3x2 histograms (regression: 20, from scipy HiGHS).
    let left = arr3(&[
        [[5.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
        [[0.0, 0.0], [0.0, 0.0], [0.0, 5.0]],
    ]);
    let right = arr3(&[
        [[0.0, 0.0], [0.0, 5.0], [0.0, 0.0]],
        [[0.0, 0.0], [5.0, 0.0], [0.0, 0.0]],
    ]);

    let distance = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    )?;

    assert_close(distance, 20.0);
    Ok(())
}

#[test]
fn three_dimensional_multi_mass_matches_the_reference() -> Result<(), Box<dyn std::error::Error>> {
    // Arrange: two 3x2x2 histograms with several mass sources and sinks
    // (regression: 8, from scipy HiGHS).
    let left = arr3(&[
        [[0.0, 0.0], [3.0, 0.0]],
        [[0.0, 0.0], [0.0, 1.0]],
        [[0.0, 2.0], [0.0, 0.0]],
    ]);
    let right = arr3(&[
        [[0.0, 0.0], [0.0, 3.0]],
        [[2.0, 0.0], [0.0, 0.0]],
        [[1.0, 0.0], [0.0, 0.0]],
    ]);

    let distance = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    )?;

    assert_close(distance, 8.0);
    Ok(())
}

#[test]
fn shape_mismatch_is_rejected() -> Result<(), Box<dyn std::error::Error>> {
    let left = arr1(&[2.0, 1.0]);
    let right = arr1(&[1.0, 1.0, 1.0]);
    let result = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    );
    assert_error(
        &result,
        WassersteinError::ShapeMismatch {
            left: vec![2],
            right: vec![3],
        },
    );
    Ok(())
}

#[test]
fn unbalanced_transport_is_rejected() -> Result<(), Box<dyn std::error::Error>> {
    let left = arr1(&[2.0, 1.0]); // supply 3
    let right = arr1(&[1.0, 1.0]); // demand 2
    let result = wasserstein(
        left.view().into_dimensionality::<IxDyn>()?,
        right.view().into_dimensionality::<IxDyn>()?,
    );
    assert_error(
        &result,
        WassersteinError::Unbalanced {
            supply: 3.0,
            demand: 2.0,
        },
    );
    Ok(())
}
