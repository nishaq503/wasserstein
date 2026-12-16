#include "lemon/network_simplex.h"
#include "lemon/smart_graph.h"

#include <cassert>
#include <cstdint>
#include <limits>

#include <vector>

using namespace lemon;

template<typename T>
static T min_cost_max_flow(
        std::int64_t num_vertices,
        std::int64_t num_edges,
        T max_capacity,
        const T* vertex_supplies,
        const std::int64_t* edges_left,
        const std::int64_t* edges_right,
        const T* edge_costs,
        T* edge_flows
        ) {
    // Check that the vertices are all numbered properly
    for (std::int64_t i = 0; i < num_edges; i++) {
        assert(0 <= edges_left[i] && edges_left[i] < num_vertices);
        assert(0 <= edges_right[i] && edges_right[i] < num_vertices);
    }
    // Create a DirectedGraph
    DIGRAPH_TYPEDEFS(SmartDigraph);
    SmartDigraph graph;
    // Populate vertices
    std::vector<Node> vertices;
    vertices.reserve(num_vertices);
    for (std::int64_t i = 0; i < num_vertices; i++) {
        vertices.push_back(graph.addNode());
    }
    // populate edges
    std::vector<Arc> edges;
    edges.reserve(num_edges);
    for (std::int64_t i = 0; i < num_edges; i++) {
        edges.push_back(graph.addArc(vertices[edges_left[i]], vertices[edges_right[i]]));
    }
    // specify supply/demand vertices
    SmartDigraph::NodeMap<T> supplies(graph);
    for (std::int64_t i = 0; i < num_vertices; i++) {
        supplies[vertices[i]] = vertex_supplies[i];
    }
    // set capacities to max_capacity
    SmartDigraph::ArcMap<T> capacities(graph);
    for (std::int64_t i = 0; i < num_edges; i++) {
        capacities[edges[i]] = max_capacity;
    }
    // specify cost of flow through each edge
    SmartDigraph::ArcMap<T> costs(graph);
    for (std::int64_t i = 0; i < num_edges; i++) {
        costs[edges[i]] = edge_costs[i];
    }
    // Set up network simplex object and provide the supply, capacity and cost maps.
    NetworkSimplex<SmartDigraph, T, T> network_simplex(graph);
    network_simplex.supplyMap(supplies).upperMap(capacities).costMap(costs);
    // Run the Network Simplex algorithm. A non-optimal status (infeasible or
    // unbounded) is reported to the caller as NaN.
    if (network_simplex.run() != NetworkSimplex<SmartDigraph, T, T>::OPTIMAL) {
        return std::numeric_limits<T>::quiet_NaN();
    }
    // retrieve calculated flow over each edge and populate in array
    for (std::int64_t i = 0; i < num_edges; i++) {
        edge_flows[i] = network_simplex.flow(edges[i]);
    }
    // retrieve and return the total cost of the flow
    return network_simplex.totalCost();
}

extern "C" double min_cost_max_flow_f64(
    std::int64_t num_vertices,
    std::int64_t num_edges,
    double max_capacity,
    const double* vertex_supplies,
    const std::int64_t* edges_left,
    const std::int64_t* edges_right,
    const double* edge_costs,
    double* edge_flows
) {
    return min_cost_max_flow<double>(
        num_vertices,
        num_edges,
        max_capacity,
        vertex_supplies,
        edges_left,
        edges_right,
        edge_costs,
        edge_flows
    );
}