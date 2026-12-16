#![expect(unsafe_code, reason = "the C ABI entry points take raw pointers")]

//! Integration tests for the C ABI surface of `wasserstein-ffi`.
//!
//! These call the `#[no_mangle] extern "C"` entry points exactly as a C
//! consumer would; the C and C++ smoke tests under `tests/c` and `tests/cpp`
//! cover the generated header and the convenience wrapper on top.

use wasserstein_ffi::{
    WassersteinStatus, wasserstein_distance, wasserstein_free_string,
    wasserstein_last_error_message,
};

// 1D regression pair: distance 22 from an independent transportation LP
// (scipy HiGHS) with Manhattan ground costs.
const LEFT: [f64; 7] = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0];
const RIGHT: [f64; 7] = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0];
const ONE: [i32; 1] = [7];

fn distance(
    left: &[f64],
    left_shape: &[i32],
    right: &[f64],
    right_shape: &[i32],
) -> (WassersteinStatus, f64) {
    let mut out = f64::NAN;
    let status = unsafe {
        wasserstein_distance(
            left.as_ptr(),
            left_shape.as_ptr(),
            left_shape.len() as i32,
            right.as_ptr(),
            right_shape.as_ptr(),
            right_shape.len() as i32,
            &raw mut out,
        )
    };
    (status, out)
}

/// Takes ownership of the current thread's last error message and frees it.
fn take_last_error() -> String {
    let ptr = wasserstein_last_error_message();
    assert!(!ptr.is_null(), "expected a retrievable error message");
    let message = unsafe { std::ffi::CStr::from_ptr(ptr) }
        .to_string_lossy()
        .into_owned();
    unsafe { wasserstein_free_string(ptr) };
    message
}

fn assert_close(got: f64, want: f64) {
    assert!((got - want).abs() < 1e-9, "expected {want}, got {got}");
}

#[test]
fn one_dimensional_histograms_match_the_reference() {
    let (status, distance) = distance(&LEFT, &ONE, &RIGHT, &ONE);
    assert_eq!(status, WassersteinStatus::Ok);
    assert_close(distance, 22.0);
}

#[test]
fn two_dimensional_histograms_match_the_reference() {
    // 4x7 grids from the core's 2D regression (distance 88).
    let left: Vec<f64> = (0..4).flat_map(|_| LEFT).collect();
    let right: Vec<f64> = (0..4).flat_map(|_| RIGHT).collect();
    let (status, distance) = distance(&left, &[4, 7], &right, &[4, 7]);
    assert_eq!(status, WassersteinStatus::Ok);
    assert_close(distance, 88.0);
}

#[test]
fn shape_mismatch_returns_status_and_retrievable_message() {
    let (status, _) = distance(&LEFT, &ONE, &[1.0, 2.0], &[2]);
    assert_eq!(status, WassersteinStatus::ErrShapeMismatch);
    let message = take_last_error();
    assert!(
        message.contains("different shapes"),
        "message should explain the mismatch, got: {message}"
    );
}

#[test]
fn unbalanced_transport_returns_status_and_retrievable_message() {
    // Same shape as LEFT, total mass 6 against LEFT's 10.
    let right = [0.0, 5.0, 0.0, 1.0, 0.0, 0.0, 0.0];
    let (status, _) = distance(&LEFT, &ONE, &right, &ONE);
    assert_eq!(status, WassersteinStatus::ErrUnbalanced);
    let message = take_last_error();
    assert!(message.contains("unbalanced"), "got: {message}");
}

#[test]
fn null_pointer_arguments_are_rejected() {
    let mut out = 0.0;
    let status = unsafe {
        wasserstein_distance(
            std::ptr::null(),
            ONE.as_ptr(),
            1,
            RIGHT.as_ptr(),
            ONE.as_ptr(),
            1,
            &raw mut out,
        )
    };
    assert_eq!(status, WassersteinStatus::ErrInvalidArgument);
}

#[test]
fn negative_shape_entries_are_rejected() {
    let (status, _) = distance(&LEFT, &[-1], &RIGHT, &ONE);
    assert_eq!(status, WassersteinStatus::ErrInvalidArgument);
}

#[test]
fn success_clears_the_previous_error() {
    let (status, _) = distance(&LEFT, &ONE, &[1.0, 2.0], &[2]);
    assert_eq!(status, WassersteinStatus::ErrShapeMismatch);

    let (status, _) = distance(&LEFT, &ONE, &RIGHT, &ONE);
    assert_eq!(status, WassersteinStatus::Ok);

    let ptr = wasserstein_last_error_message();
    assert!(ptr.is_null(), "success should clear the last error");
}

#[test]
fn last_error_message_is_null_on_a_fresh_thread() {
    std::thread::scope(|scope| {
        scope.spawn(|| {
            let ptr = wasserstein_last_error_message();
            assert!(ptr.is_null(), "no failed call has occurred on this thread");
        });
    });
}
