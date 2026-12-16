# Regressions and error cases for the Wasserstein R package.
# Reference values mirror crates/wasserstein/tests/wasserstein.rs (M2,
# independent transportation LP with Manhattan ground costs).

test_that("1D histograms match the M2 reference", {
  left <- c(2, 1, 0, 0, 3, 0, 4)
  right <- c(0, 5, 3, 0, 2, 0, 0)
  expect_equal(wasserstein(left, right), 22, tolerance = 1e-9)
  expect_equal(wasserstein(right, left), 22, tolerance = 1e-9)
})

test_that("2D histograms match the M2 reference", {
  row <- c(2, 1, 0, 0, 3, 0, 4)
  right_row <- c(0, 5, 3, 0, 2, 0, 0)
  # The Rust reference stacks four copies of `row` (`array![row, row, row,
  # row]`, a 4x7 grid). R is column-major, so replicate the row and fill
  # byrow to build the same 4x7 histogram; the wrapper's dimension reversal
  # makes the Manhattan cost match regardless of storage order.
  left <- matrix(rep(row, 4), nrow = 4, byrow = TRUE)
  right <- matrix(rep(right_row, 4), nrow = 4, byrow = TRUE)
  expect_equal(wasserstein(left, right), 88, tolerance = 1e-9)
})

test_that("2D corner move matches the M2 reference", {
  left <- matrix(c(3, 0, 0, 0, 0, 0, 0, 0, 0), nrow = 3)
  right <- matrix(c(0, 0, 0, 0, 0, 0, 0, 0, 3), nrow = 3)
  expect_equal(wasserstein(left, right), 12, tolerance = 1e-9)
})

test_that("3D histograms match the M2 reference", {
  # Flat row-major buffers from the Rust tests. The wrapper reverses the
  # R array's dimensions before the call (column-major memory read as
  # row-major), so an R array carrying `rev(dims)` presents the Rust
  # indexing A[i, j, k] to the FFI.
  flat_left <- c(5, rep(0, 10), 5)
  flat_right <- c(0, 0, 0, 5, 0, 0, 0, 0, 5, 0, 0, 0)
  left <- array(flat_left, dim = rev(c(2, 3, 2)))
  right <- array(flat_right, dim = rev(c(2, 3, 2)))
  expect_equal(wasserstein(left, right), 20, tolerance = 1e-9)
})

test_that("3D multi-mass matches the M2 reference", {
  flat_left <- c(0, 0, 3, 0, 0, 0, 0, 1, 0, 2, 0, 0)
  flat_right <- c(0, 0, 0, 3, 2, 0, 0, 0, 1, 0, 0, 0)
  # Non-palindromic dims: a missing dimension reversal would read the
  # buffer as (2, 2, 3) instead of (3, 2, 2) and change the answer.
  left <- array(flat_left, dim = rev(c(3, 2, 2)))
  right <- array(flat_right, dim = rev(c(3, 2, 2)))
  expect_equal(wasserstein(left, right), 8, tolerance = 1e-9)
})

test_that("rejected problems raise an error", {
  expect_error(wasserstein(c(1, 2), c(1, 2, 3)), "different shapes")
  expect_error(wasserstein(matrix(1, 2, 3), matrix(1, 3, 2)), "different shapes")
  expect_error(wasserstein(c(2, 1), c(0, 5)), "unbalanced")
})

test_that("NA masses are rejected", {
  expect_error(wasserstein(c(1, NA), c(1, 1)), "NA")
})

test_that("non-numeric histograms are rejected", {
  expect_error(wasserstein(list(1, 2), c(1, 2)))
  expect_error(wasserstein(c(1, 2), letters[1:2]))
})