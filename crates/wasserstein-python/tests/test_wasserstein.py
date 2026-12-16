"""Regression and error-case suite for the wasserstein Python binding.

The reference distances come from the M2 core suite, which validated them
against an independent transportation LP (scipy HiGHS) with Manhattan ground
costs. The binding must reproduce those values exactly.
"""

import numpy as np
import pytest

import wasserstein


def assert_close(got: float, want: float) -> None:
    assert got == pytest.approx(want, abs=1e-9)


def test_one_dimensional_histograms_match_the_reference() -> None:
    left = np.array([2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0])
    right = np.array([0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0])
    assert_close(wasserstein.wasserstein(left, right), 22.0)


def test_two_dimensional_histograms_match_the_reference() -> None:
    row = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]
    left = np.tile(np.array(row), (4, 1))
    right_row = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]
    right = np.tile(np.array(right_row), (4, 1))
    assert_close(wasserstein.wasserstein(left, right), 88.0)


def test_two_dimensional_corner_move_matches_the_reference() -> None:
    left = np.zeros((3, 3))
    left[0, 0] = 3.0
    right = np.zeros((3, 3))
    right[2, 2] = 3.0
    # 3 units each cross a Manhattan distance of 4 (|0-2| + |0-2|): 12.
    assert_close(wasserstein.wasserstein(left, right), 12.0)


def test_three_dimensional_histograms_match_the_reference() -> None:
    left = np.zeros((2, 3, 2))
    left[0, 0, 0] = 5.0
    left[1, 2, 1] = 5.0
    right = np.zeros((2, 3, 2))
    right[0, 1, 1] = 5.0
    right[1, 1, 0] = 5.0
    assert_close(wasserstein.wasserstein(left, right), 20.0)


def test_three_dimensional_multi_mass_matches_the_reference() -> None:
    left = np.array(
        [
            [[0.0, 0.0], [3.0, 0.0]],
            [[0.0, 0.0], [0.0, 1.0]],
            [[0.0, 2.0], [0.0, 0.0]],
        ]
    )
    right = np.array(
        [
            [[0.0, 0.0], [0.0, 3.0]],
            [[2.0, 0.0], [0.0, 0.0]],
            [[1.0, 0.0], [0.0, 0.0]],
        ]
    )
    assert_close(wasserstein.wasserstein(left, right), 8.0)


def test_shape_mismatch_raises_value_error() -> None:
    left = np.array([2.0, 1.0])
    right = np.array([1.0, 1.0, 1.0])
    with pytest.raises(ValueError, match="different shapes"):
        wasserstein.wasserstein(left, right)


def test_unbalanced_transport_raises_value_error() -> None:
    left = np.array([2.0, 1.0])  # supply 3
    right = np.array([1.0, 1.0])  # demand 2
    with pytest.raises(ValueError, match="unbalanced"):
        wasserstein.wasserstein(left, right)


def test_non_float_dtype_raises_type_error() -> None:
    left = np.array([2, 1], dtype=np.int64)
    right = np.array([1, 3], dtype=np.int64)
    with pytest.raises(TypeError):
        wasserstein.wasserstein(left, right)


def test_non_ndarray_input_raises_type_error() -> None:
    with pytest.raises(TypeError):
        wasserstein.wasserstein([2.0, 1.0], np.array([1.0, 3.0]))


def test_non_contiguous_input_is_supported() -> None:
    # base.T is a strided (non-contiguous) view. Comparing it against the
    # same logical contents as a contiguous array catches a binding that
    # ignores strides: reinterpreting base's buffer as contiguous would give
    # [[1, 2], [3, 4], [5, 6]] instead of the true [[1, 4], [2, 5], [3, 6]].
    base = np.array([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]])
    left = base.T
    assert not left.flags.c_contiguous
    right = base.T.copy()
    assert_close(wasserstein.wasserstein(left, right), 0.0)