//! Min-cost max-flow network structures and FFI bindings to the C++ solver.

/// A vertex in the flow network.
///
/// Supplies are positive for source vertices and negative for demand
/// (sink) vertices.
#[derive(Eq, PartialEq, Copy, Clone, Debug)]
pub struct Vertex {
    /// Position of this vertex in the graph's vertex list.
    pub index: usize,
    /// `(row, column)` coordinates of this vertex in the histogram grid.
    pub coordinates: (usize, usize),
    /// Signed supply: positive for sources, `-demand` for sinks.
    pub supply: i64,
}

impl Vertex {
    /// Creates a zero-supply vertex at coordinate origin with the given index.
    #[must_use]
    pub const fn new(index: usize) -> Self {
        Self {
            index,
            coordinates: (0, 0),
            supply: 0,
        }
    }
}

/// An edge in the flow network between two vertices.
///
/// The ground cost across an edge is the Manhattan distance between
/// endpoint coordinates.
#[derive(Debug, Clone, Copy)]
pub struct Edge {
    /// The source endpoint.
    pub left: Vertex,
    /// The target endpoint.
    pub right: Vertex,
    /// Ground cost of shipping along this edge.
    pub cost: usize,
    /// Flow assigned to this edge by the solver.
    pub flow: usize,
}

impl Edge {
    /// Creates an edge between `left` and `right` whose cost is the
    /// Manhattan distance between their coordinates.
    #[must_use]
    pub const fn new(left: Vertex, right: Vertex) -> Self {
        let cost = left.coordinates.0.abs_diff(right.coordinates.0)
            + left.coordinates.1.abs_diff(right.coordinates.1);
        Self {
            left,
            right,
            cost,
            flow: 0,
        }
    }
}

/// A flow network: vertices, candidate edges, and the maximum capacity
/// the solver may use.
#[derive(Debug)]
pub struct Graph {
    /// All vertices in the network.
    pub vertices: Vec<Vertex>,
    /// All candidate edges.
    pub edges: Vec<Edge>,
    /// Upper bound on the total flow the solver may route.
    pub max_capacity: usize,
}

impl Graph {
    /// Creates an empty graph with `num_vertices` zero-supply vertices.
    ///
    /// # Errors
    ///
    /// Returns an error if `max_capacity` is zero.
    pub fn new(num_vertices: usize, max_capacity: usize) -> Result<Self, String> {
        if max_capacity == 0 {
            Err(format!(
                "Need a positive max-capacity on the graph. Got {max_capacity}"
            ))
        } else {
            Ok(Self {
                vertices: (0..num_vertices).map(Vertex::new).collect(),
                edges: Vec::new(),
                max_capacity,
            })
        }
    }

    /// Adds an edge between the vertices at `left.index` and `right.index`.
    ///
    /// # Errors
    ///
    /// Returns an error if either index is out of range.
    pub fn add_edge(
        &mut self,
        left: Vertex,
        right: Vertex,
        cost: usize,
        flow: usize,
    ) -> Result<(), String> {
        let num_vertices = self.vertices.len();
        if left.index >= num_vertices {
            Err(format!(
                "left index {} is out of range {num_vertices}",
                left.index
            ))
        } else if right.index >= num_vertices {
            Err(format!(
                "right index {} is out of range {num_vertices}",
                right.index
            ))
        } else {
            self.edges.push(Edge {
                left,
                right,
                cost,
                flow,
            });
            Ok(())
        }
    }

    /// Sets the supply of `vertex`.
    ///
    /// # Panics
    ///
    /// Panics if `vertex.index` is out of range.
    pub fn designate_supply(&mut self, vertex: Vertex, supply: i64) {
        self.vertices[vertex.index].supply = supply;
    }

    /// Sets the supply of `vertex` to the negated demand.
    ///
    /// # Panics
    ///
    /// Panics if `vertex.index` is out of range.
    pub fn designate_demand(&mut self, vertex: Vertex, demand: i64) {
        self.vertices[vertex.index].supply = -demand;
    }

    /// Routes the minimum-cost max-flow through the network and returns
    /// its total cost.
    ///
    /// Updates each edge's `flow` field with the solver's assignment.
    ///
    /// # Errors
    ///
    /// Returns an error if the solver assigns a negative flow to any edge.
    pub fn mcmf(&mut self) -> Result<usize, String> {
        let num_vertices = self.vertices.len() as i64;
        let num_edges = self.edges.len() as i64;
        let max_capacity = self.max_capacity as i64;
        let vertex_supplies: Vec<i64> = self
            .vertices
            .iter()
            .map(|v| clamp_to_i32(v.supply))
            .collect();
        let edges_left: Vec<i64> = self.edges.iter().map(|e| e.left.index as i64).collect();
        let edges_right: Vec<i64> = self.edges.iter().map(|e| e.right.index as i64).collect();
        let edge_costs: Vec<i64> = self
            .edges
            .iter()
            .map(|e| clamp_to_i32(e.cost as i64))
            .collect();
        let mut edge_flows: Vec<i64> = vec![0; self.edges.len()];
        let total_cost = min_cost_max_flow_i64(
            num_vertices,
            num_edges,
            max_capacity,
            vertex_supplies.as_ptr(),
            edges_left.as_ptr(),
            edges_right.as_ptr(),
            edge_costs.as_ptr(),
            edge_flows.as_mut_ptr(),
        );
        for (edge, &flow) in self.edges.iter_mut().zip(edge_flows.iter()) {
            if flow < 0 {
                return Err(format!(
                    "found negative flow {flow} on edge {left} -> {right}",
                    left = edge.left.index,
                    right = edge.right.index,
                ));
            }
            edge.flow = flow as usize;
        }
        Ok(total_cost as usize)
    }
}

/// Clamps `value` into the `i32` range; the C++ solver requires cost,
/// supply and demand values to fit in `i32`.
fn clamp_to_i32(value: i64) -> i64 {
    let max = i64::from(i32::MAX);
    value.clamp(-max, max)
}

#[link(name = "wasserstein")]
#[expect(unsafe_code, reason = "FFI boundary: declarations for the C++ solver")]
unsafe extern "C" {
    /// FFI: solves the min-cost max-flow problem and writes per-edge flows
    /// into `edge_flows`, returning the total cost.
    ///
    /// Callers must pass valid, non-null, distinct pointers; `edge_flows`
    /// must have `num_edges` writable slots.
    safe fn min_cost_max_flow_i64(
        num_vertices: i64,
        num_edges: i64,
        max_capacity: i64,
        vertex_supplies: *const i64,
        edges_left: *const i64,
        edges_right: *const i64,
        edge_costs: *const i64,
        edge_flows: *mut i64,
    ) -> i64;
}
