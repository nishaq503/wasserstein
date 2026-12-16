#' Kantorovich-Wasserstein distance between two histograms
#'
#' Computes the Kantorovich-Wasserstein distance between two histograms of
#' floating-point masses on a shared grid. The result is the optimal transport
#' cost under Manhattan ground distances, found by a min-cost max-flow solver.
#'
#' @param left,right Numeric vectors or arrays of histogram masses. They must
#'   describe the same grid (equal shapes) and carry the same total mass.
#'   Arrays may have any number of dimensions; R's column-major storage is
#'   handled internally.
#'
#' @return A single numeric value: the optimal transport cost.
#'
#' @examples
#' wasserstein(c(2, 1, 0, 0, 3, 0, 4), c(0, 5, 3, 0, 2, 0, 0))
#'
#' @export
wasserstein <- function(left, right) {
  if (!is.numeric(left) || !is.numeric(right)) {
    stop("left and right must be numeric vectors or arrays")
  }
  if (anyNA(left) || anyNA(right)) {
    stop("histograms must not contain NA masses")
  }

  left_dims <- dim(left)
  right_dims <- dim(right)
  if (is.null(left_dims)) left_dims <- length(left)
  if (is.null(right_dims)) right_dims <- length(right)

  # R stores arrays column-major while the FFI expects flat row-major
  # buffers. Reversing the dimensions presents the column-major memory as the
  # row-major transpose; the Manhattan ground cost is invariant under this
  # consistent axis relabelling of both grids.
  left_dims <- rev(left_dims)
  right_dims <- rev(right_dims)

  .Call(
    C_wasserstein_distance_r,
    as.double(left),
    as.integer(left_dims),
    as.double(right),
    as.integer(right_dims)
  )
}