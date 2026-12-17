//! This crate provides an implementation of the Wasserstein Distance metric on multi-dimensional probability distributions.
//! This implementation follows [this paper](https://arxiv.org/pdf/1805.07416v1.pdf)
//! It uses the Network Simplex algorithm from the [LEMON](http://lemon.cs.elte.hu/trac/lemon) library,
//! although we plan on removing our reliance on LEMON in favor of a Rust implementation
//! of Network Simplex with optimizations specific to our use case in Wasserstein distance.
//!
//! # Example
//!
//! ```
//! # fn main() -> Result<(), Box<dyn std::error::Error>> {
//! use ndarray::{arr1, IxDyn};
//! use wasserstein::wasserstein::wasserstein;
//!
//! let left = arr1(&[2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]);
//! let right = arr1(&[0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]);
//! let distance = wasserstein(
//!     left.view().into_dimensionality::<IxDyn>()?,
//!     right.view().into_dimensionality::<IxDyn>()?,
//! )?;
//! assert!((distance - 22.0).abs() < 1e-9);
//! # Ok(())
//! # }
//! ```

pub mod error;

// Benchmark access (ADR-0006): reachable through the public API and by the
// criterion suite, but kept off docs.rs until the solver boundary proves
// itself (the pure-Rust port, ADR-0001, may reshape these).
#[doc(hidden)]
pub mod graph;
#[doc(hidden)]
pub mod solver;
pub mod wasserstein;
