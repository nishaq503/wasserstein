//! This crate provides an implementation of the Wasserstein Distance metric on multi-dimensional probability distributions.
//! This implementation follows [this paper](https://arxiv.org/pdf/1805.07416v1.pdf)
//! It uses the Network Simplex algorithm from the [LEMON](http://lemon.cs.elte.hu/trac/lemon) library,
//! although we plan on removing our reliance on LEMON in favor of a Rust implementation
//! of Network Simplex with optimizations specific to our use case in Wasserstein distance.
//!
//! # Example
//!
//! ```
//! use wasserstein::wasserstein::wasserstein_1d;
//!
//! let left = [2, 1, 0, 0, 3, 0, 4];
//! let right = [0, 5, 3, 0, 2, 0, 0];
//! assert_eq!(wasserstein_1d(&left, &right), Ok(22));
//! ```

pub mod error;
pub mod graph;
pub mod wasserstein;

#[cfg(test)]
mod tests {
    use ndarray::prelude::*;

    use crate::wasserstein::{wasserstein_1d, wasserstein_2d};

    #[test]
    fn test_wasserstein_1d() {
        let left = vec![2, 1, 0, 0, 3, 0, 4];
        let right = vec![0, 5, 3, 0, 2, 0, 0];
        assert_eq!(wasserstein_1d(&left, &right), Ok(22));
    }

    #[test]
    fn test_wasserstein_2d() {
        let left = array![
            [2, 1, 0, 0, 3, 0, 4],
            [2, 1, 0, 0, 3, 0, 4],
            [2, 1, 0, 0, 3, 0, 4],
            [2, 1, 0, 0, 3, 0, 4],
        ];
        let right = array![
            [0, 5, 3, 0, 2, 0, 0],
            [0, 5, 3, 0, 2, 0, 0],
            [0, 5, 3, 0, 2, 0, 0],
            [0, 5, 3, 0, 2, 0, 0],
        ];
        assert_eq!(wasserstein_2d(&left, &right), Ok(88));

        let left = array![[3, 0, 0], [0, 0, 0], [0, 0, 0]];
        let right = array![[0, 0, 0], [0, 0, 0], [0, 0, 3]];
        assert_eq!(wasserstein_2d(&left, &right), Ok(12));
    }
}
