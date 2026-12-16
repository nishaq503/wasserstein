\name{wasserstein}
\alias{wasserstein}
\title{Kantorovich-Wasserstein Distance Between Two Histograms}
\description{
Computes the Kantorovich-Wasserstein distance between two histograms of
floating-point masses on a shared grid. The result is the optimal transport
cost under Manhattan ground distances, found by a min-cost max-flow solver.
}
\usage{
wasserstein(left, right)
}
\arguments{
\item{left, right}{Numeric vectors or arrays of histogram masses. They must
describe the same grid (equal shapes) and carry the same total mass. Arrays
may have any number of dimensions; R's column-major storage is handled
internally.}
}
\value{
A single numeric value: the optimal transport cost.
}
\examples{
wasserstein(c(2, 1, 0, 0, 3, 0, 4), c(0, 5, 3, 0, 2, 0, 0))
}