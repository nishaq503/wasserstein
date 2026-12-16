//! Python bindings for the [`wasserstein`](https://docs.rs/wasserstein) core
//! crate.
//!
//! Exposes a single function — `wasserstein.wasserstein(left, right)` — which
//! computes the Kantorovich–Wasserstein distance between two histograms.
//! Histograms arrive as numpy arrays and are read zero-copy through the
//! `numpy` crate's borrow-checked views (strides included), so no data is
//! copied and non-contiguous layouts work. The binding strategy and its
//! alternatives are recorded in
//! `docs/adr/0003-pyo3-for-python-cabi-for-rest.md`.
//!
//! # Errors
//!
//! Core errors become language-native exceptions: input problems (shape
//! mismatch, unbalanced transport) raise `ValueError`, non-float64 or
//! non-array arguments raise `TypeError`, and a solver failure raises
//! `RuntimeError`.

use numpy::PyReadonlyArrayDyn;
use pyo3::exceptions::{PyRuntimeError, PyValueError};
use pyo3::prelude::*;
use pyo3::types::PyModule;

// The leading `::` skips the hidden `mod wasserstein` that the `#[pymodule]`
// machinery generates at the crate root, which would shadow the core crate.
use ::wasserstein::error::WassersteinError;

/// Computes the Kantorovich–Wasserstein distance between two histograms.
///
/// `left` and `right` are float64 numpy arrays of histogram masses over a
/// regular grid in d dimensions; the grids must have the same shape and the
/// total supply must equal the total demand. The arrays are read zero-copy
/// through their strides, so views and transposed layouts are accepted.
///
/// # Errors
///
/// Raises [`ValueError`] when the histograms have different shapes or the
/// transport is unbalanced, [`TypeError`] when an argument is not a float64
/// numpy array, and [`RuntimeError`] when the solver fails.
#[expect(
    clippy::needless_pass_by_value,
    reason = "PyO3 extracts pyfunction arguments by value; the views are Copy handles"
)]
#[pyfunction]
#[pyo3(name = "wasserstein")]
fn wasserstein_distance(
    py: Python<'_>,
    left: PyReadonlyArrayDyn<'_, f64>,
    right: PyReadonlyArrayDyn<'_, f64>,
) -> PyResult<f64> {
    // The solver is pure Rust and needs no interpreter access. Release the
    // GIL so other threads can run. The zero-copy views borrow the numpy
    // buffers held by `left`/`right`, which stay alive for the whole solve.
    let left_view = left.as_array();
    let right_view = right.as_array();
    py.detach(move || {
        ::wasserstein::wasserstein::wasserstein(left_view, right_view)
            .map_err(|error| pyerr_for(&error))
    })
}

/// Maps a core error to its language-native Python exception.
fn pyerr_for(error: &WassersteinError) -> PyErr {
    let message = error.to_string();
    match error {
        // A solver failure is an internal failure, not a bad input.
        WassersteinError::SolverFailure { .. } => PyErr::new::<PyRuntimeError, _>(message),
        // Shape mismatch and unbalanced transport are input errors; the
        // non-exhaustive tail of the core error enum is validation too.
        _ => PyErr::new::<PyValueError, _>(message),
    }
}

/// The `wasserstein` Python module.
#[pymodule]
fn wasserstein(module: &Bound<'_, PyModule>) -> PyResult<()> {
    module.add_function(wrap_pyfunction!(wasserstein_distance, module)?)?;
    Ok(())
}
