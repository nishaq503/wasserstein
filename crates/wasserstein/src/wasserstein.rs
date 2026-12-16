//! Wasserstein distance between histograms via min-cost max-flow.

use ndarray::Array2;

use crate::error::WassersteinError;
use crate::graph::{Edge, Graph, Vertex};

/// Computes the 1D Wasserstein distance between two equal-length
/// supply/demand histograms.
///
/// Models the histograms as a flow network and solves it with the
/// min-cost max-flow algorithm.
///
/// # Errors
///
/// Returns [`WassersteinError::ShapeMismatch`] if the histograms have
/// different lengths, [`WassersteinError::SupplyOverflow`] if the total
/// supply exceeds `i32::MAX`, or [`WassersteinError::Unbalanced`] if supply
/// does not equal demand.
pub fn wasserstein_1d(left: &[u64], right: &[u64]) -> Result<usize, WassersteinError> {
    let total_supply: u64 = left.iter().sum();
    let total_demand: u64 = right.iter().sum();

    if left.len() != right.len() {
        Err(WassersteinError::ShapeMismatch {
            left: vec![left.len()],
            right: vec![right.len()],
        })
    } else if total_supply > i32::MAX as u64 {
        Err(WassersteinError::SupplyOverflow {
            supply: total_supply,
        })
    } else if total_supply != total_demand {
        Err(WassersteinError::Unbalanced {
            supply: total_supply,
            demand: total_demand,
        })
    } else {
        let left_vertices: Vec<Vertex> = left
            .iter()
            .enumerate()
            .map(|(i, &v)| Vertex {
                index: i,
                coordinates: (i, 0),
                supply: v as i64,
            })
            .collect();
        let mut right_vertices: Vec<Vertex> = right
            .iter()
            .enumerate()
            .map(|(i, &v)| Vertex {
                index: i + left.len(),
                coordinates: (i, 0),
                supply: -(v as i64),
            })
            .collect();

        let mut edges: Vec<Edge> = Vec::new();
        for &l in &left_vertices {
            for &r in &right_vertices {
                edges.push(Edge::new(l, r));
            }
        }

        let mut vertices = left_vertices;
        vertices.append(&mut right_vertices);
        let mut graph = Graph {
            vertices,
            edges,
            max_capacity: total_supply as usize,
        };
        graph.mcmf()
    }
}

/// Computes the 2D Wasserstein distance between two equal-shaped
/// histograms.
///
/// Builds a three-layer flow network (sources, middles, sinks) and solves
/// it with the min-cost max-flow algorithm.
///
/// # Errors
///
/// Returns [`WassersteinError::ShapeMismatch`] if the histograms have
/// different shapes, [`WassersteinError::SupplyOverflow`] if the total
/// supply exceeds `i32::MAX`, or [`WassersteinError::Unbalanced`] if supply
/// does not equal demand.
///
/// # Panics
///
/// Panics if the histogram grid dimensions cannot index into the vertex
/// list built from the same dimensions.
pub fn wasserstein_2d(left: &Array2<u64>, right: &Array2<u64>) -> Result<usize, WassersteinError> {
    let total_supply: u64 = left.iter().sum();
    let total_demand: u64 = right.iter().sum();

    if left.shape() != right.shape() {
        Err(WassersteinError::ShapeMismatch {
            left: left.shape().to_vec(),
            right: right.shape().to_vec(),
        })
    } else if total_supply > i32::MAX as u64 {
        Err(WassersteinError::SupplyOverflow {
            supply: total_supply,
        })
    } else if total_supply != total_demand {
        Err(WassersteinError::Unbalanced {
            supply: total_supply,
            demand: total_demand,
        })
    } else {
        let (n, m) = (left.shape()[0], left.shape()[1]);
        let num_bins = n * m;

        // Layer layout: index = layer * num_bins + m * row + column.
        // Layer 0 = sources, layer 1 = middles, layer 2 = sinks.
        let mut vertices = vec![];
        for l in 0..3 {
            for i in 0..n {
                for j in 0..m {
                    let index = l * num_bins + m * i + j;
                    let supply = if l == 0 {
                        left[[i, j]] as i64
                    } else if l == 2 {
                        -(right[[i, j]] as i64)
                    } else {
                        0
                    };
                    vertices.push(Vertex {
                        index,
                        supply,
                        coordinates: (i, j),
                    });
                }
            }
        }

        // Edge construction mirrors the layer layout:
        // source (i, j) -> middle (i, k) for all k, and
        // middle (i, j) -> sink (k, j) for all k.
        let mut edges = vec![];
        for i in 0..n {
            for j in 0..m {
                let source = vertices[m * i + j];
                let middle = vertices[num_bins + m * i + j];
                for k in 0..m {
                    edges.push(Edge::new(source, vertices[num_bins + m * i + k]));
                }
                for k in 0..n {
                    edges.push(Edge::new(middle, vertices[2 * num_bins + m * k + j]));
                }
            }
        }

        let mut graph = Graph {
            vertices,
            edges,
            max_capacity: total_supply as usize,
        };
        graph.mcmf()
    }
}
