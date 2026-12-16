//! C ABI bindings for the [`wasserstein`](https://docs.rs/wasserstein) core crate.
//!
//! The public C interface — flat buffers plus shape arrays, status codes,
//! caller-owned memory, and explicit free functions — is generated with
//! cbindgen into `include/wasserstein.h`, which `build.rs` regenerates on
//! every compile (the header is committed; CI fails if a
//! build leaves it differing from the commit). A header-only C++ convenience
//! wrapper with RAII and exceptions lives next to it at
//! `include/wasserstein.hpp`. The binding strategy and its alternatives are
//! recorded in `docs/adr/0003-pyo3-for-python-cabi-for-rest.md`.
//!
//! # Memory and error contract
//!
//! - Input buffers are caller-owned: the library never frees or retains them.
//! - Every entry point returns a [`WassersteinStatus`]. On failure, the
//!   message of the most recent failed call on the current thread is
//!   retrievable once via [`wasserstein_last_error_message`]; the caller
//!   releases it with [`wasserstein_free_string`].
//! - The last-error slot is thread-local: concurrent callers on different
//!   threads never observe each other's messages.

#![expect(
    unsafe_code,
    reason = "this crate is the C ABI boundary: raw-pointer marshalling is its purpose"
)]

use std::cell::RefCell;
use std::ffi::{CString, c_char, c_double, c_int};
use std::slice;

use ndarray::{ArrayViewD, IxDyn};
use wasserstein::error::WassersteinError;
use wasserstein::wasserstein::wasserstein;

/// Status codes shared by every function in this crate.
#[repr(u32)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WassersteinStatus {
    /// The operation succeeded.
    Ok = 0,
    /// The two histograms have different shapes.
    ErrShapeMismatch = 1,
    /// Total supply and total demand differ.
    ErrUnbalanced = 2,
    /// The solver failed to find an optimal flow.
    ErrSolverFailure = 3,
    /// An argument was invalid: a null pointer, a negative dimension, or a
    /// shape entry that cannot denote a grid size.
    ErrInvalidArgument = 4,
}

thread_local! {
    static LAST_ERROR: RefCell<Option<CString>> = const { RefCell::new(None) };
}

/// Computes the Kantorovich–Wasserstein distance between two histograms
/// across the C ABI.
///
/// `left` and `right` are flat, row-major buffers of histogram masses;
/// `left_shape` and `right_shape` describe their grids, one `c_int` per
/// dimension; `out` receives the distance on success. The buffers stay
/// caller-owned: the library neither frees nor retains them.
///
/// # Safety
///
/// - `left` and `right` must be non-null and point to buffers holding the
///   product of the corresponding shape in `c_double` masses, row-major.
/// - `left_shape` and `right_shape` must be non-null when the corresponding
///   `ndim` is positive, with non-negative entries; they may be null when
///   the corresponding `ndim` is `0`.
/// - `out` must be non-null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wasserstein_distance(
    left: *const c_double,
    left_shape: *const c_int,
    left_ndim: c_int,
    right: *const c_double,
    right_shape: *const c_int,
    right_ndim: c_int,
    out: *mut c_double,
) -> WassersteinStatus {
    match solve(
        left,
        left_shape,
        left_ndim,
        right,
        right_shape,
        right_ndim,
        out,
    ) {
        Ok(distance) => {
            // SAFETY: `solve` rejects a null `out` before returning `Ok`.
            unsafe { *out = distance };
            set_last_error(None);
            WassersteinStatus::Ok
        }
        Err((status, message)) => {
            set_last_error(Some(&message));
            status
        }
    }
}

/// Returns the message of the most recent failed call on the current thread.
///
/// Returns null when no failed call has occurred yet on this thread, or when
/// a successful call has since reset the slot. The returned string is owned
/// by the caller and must be released with `wasserstein_free_string`.
#[unsafe(no_mangle)]
pub extern "C" fn wasserstein_last_error_message() -> *mut c_char {
    match LAST_ERROR.try_with(|slot| slot.borrow().clone().map(CString::into_raw)) {
        Ok(Some(ptr)) => ptr,
        // No message, or the slot is unavailable (thread teardown).
        _ => std::ptr::null_mut(),
    }
}

/// Releases a string returned by `wasserstein_last_error_message`.
///
/// # Safety
///
/// `s` must be null, or a string previously returned by
/// `wasserstein_last_error_message` that has not been freed yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wasserstein_free_string(s: *mut c_char) {
    if !s.is_null() {
        // SAFETY: the caller guarantees `s` came from `CString::into_raw`
        // and has not been freed.
        drop(unsafe { CString::from_raw(s) });
    }
}

/// Validates the arguments, marshals the two histogram views, and solves.
fn solve(
    left: *const c_double,
    left_shape: *const c_int,
    left_ndim: c_int,
    right: *const c_double,
    right_shape: *const c_int,
    right_ndim: c_int,
    out: *mut c_double,
) -> Result<f64, (WassersteinStatus, String)> {
    if left.is_null() || right.is_null() || out.is_null() {
        return Err(invalid("null pointer argument"));
    }
    let left_shape = read_shape(left_shape, left_ndim, "left")?;
    let right_shape = read_shape(right_shape, right_ndim, "right")?;
    let left_cells = product(&left_shape)?;
    let right_cells = product(&right_shape)?;

    // SAFETY: the pointers are non-null, the shapes non-negative, and the
    // caller guarantees each buffer holds the product of its shape in
    // masses, row-major.
    let left_view = unsafe {
        ArrayViewD::from_shape_ptr(
            IxDyn(&left_shape),
            slice::from_raw_parts(left, left_cells).as_ptr(),
        )
    };
    let right_view = unsafe {
        ArrayViewD::from_shape_ptr(
            IxDyn(&right_shape),
            slice::from_raw_parts(right, right_cells).as_ptr(),
        )
    };

    wasserstein(left_view, right_view).map_err(|error| (status_for(&error), error.to_string()))
}

/// Reads `ndim` shape entries, rejecting null pointers and negatives.
fn read_shape(
    ptr: *const c_int,
    ndim: c_int,
    which: &str,
) -> Result<Vec<usize>, (WassersteinStatus, String)> {
    if ndim < 0 {
        return Err(invalid(format!(
            "the {which} histogram has negative dimensionality {ndim}"
        )));
    }
    let ndim = usize::try_from(ndim).map_err(|_| {
        invalid(format!(
            "the {which} histogram has too many dimensions: {ndim}"
        ))
    })?;
    if ndim > 0 && ptr.is_null() {
        return Err(invalid(format!("the {which} shape pointer is null")));
    }
    let mut shape = Vec::with_capacity(ndim);
    for index in 0..ndim {
        // SAFETY: `ptr` is non-null for `ndim > 0`, and the caller
        // guarantees `ndim` readable entries.
        let entry = unsafe { *ptr.add(index) };
        if entry < 0 {
            return Err(invalid(format!(
                "the {which} histogram has negative dimension {entry}"
            )));
        }
        shape.push(
            usize::try_from(entry)
                .map_err(|_| invalid(format!("the {which} dimension {entry} overflows")))?,
        );
    }
    Ok(shape)
}

/// Multiplies the shape entries, rejecting overflow.
fn product(shape: &[usize]) -> Result<usize, (WassersteinStatus, String)> {
    shape.iter().try_fold(1usize, |acc, &dim| {
        acc.checked_mul(dim)
            .ok_or_else(|| invalid("the histogram shape product overflows"))
    })
}

fn invalid(message: impl Into<String>) -> (WassersteinStatus, String) {
    (WassersteinStatus::ErrInvalidArgument, message.into())
}

/// Maps a core error to its status code.
const fn status_for(error: &WassersteinError) -> WassersteinStatus {
    match error {
        WassersteinError::ShapeMismatch { .. } => WassersteinStatus::ErrShapeMismatch,
        WassersteinError::Unbalanced { .. } => WassersteinStatus::ErrUnbalanced,
        // SolverFailure, and any variant a future core adds.
        _ => WassersteinStatus::ErrSolverFailure,
    }
}

/// Records, or clears with `None`, the thread's last error message.
fn set_last_error(message: Option<&str>) {
    let _ = LAST_ERROR.try_with(|slot| {
        *slot.borrow_mut() = message.and_then(|text| CString::new(text).ok());
    });
}
