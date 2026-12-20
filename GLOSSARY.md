# Wasserstein

Computes Kantorovich–Wasserstein distances between multi-dimensional histograms,
exactly, via min-cost flow on the (d+1)-partite graph construction of Auricchio,
Bassetti, Gualandi & Veneroni (arXiv:1805.07416).

## Language

**Kantorovich–Wasserstein distance**:
The minimal total cost of transporting mass from one **histogram** to another
against a **ground cost**, computed exactly as a **min-cost max-flow**.
_Avoid_: Earth mover's distance, Kantorovich metric, optimal transport cost

**Histogram**:
A discretized distribution: an array of nonnegative **masses** over a regular
grid in d dimensions. Its total mass is its **supply**.
_Avoid_: Distribution (when unnormalized), weight map

**Grid size**:
The number of **histogram** cells along one dimension of its regular grid;
a **histogram** in d dimensions with grid size n has n^d cells.
_Avoid_: Resolution

**Supply**:
The **masses** to be moved out of a **histogram**. A transport is *balanced*
when the compared histograms have equal total **supply** and **demand**.
_Avoid_: Source mass

**Demand**:
The **masses** to be received by a **histogram**. Balanced transport requires
equal total **supply** and **demand**.
_Avoid_: Sink mass

**Ground cost**:
The per-unit cost of moving mass between two grid cells, derived from their
coordinates.
_Avoid_: Cost matrix, distance matrix

**(d+1)-partite graph**:
The flow network built from two d-dimensional **histograms**: d+1 layers whose
**min-cost max-flow** equals their **Kantorovich–Wasserstein distance**.
The 1D case is the bipartite graph; the current three-layer 2D network is the
d=2 instance.
_Avoid_: Tripartite graph (for general d), flow graph

**Min-cost max-flow**:
The flow problem solved on the **(d+1)-partite graph**: route exactly the
**supply** at minimal total **ground cost**.
_Avoid_: Transportation problem, MCMF on first use

**Network Simplex**:
The algorithm that solves **min-cost max-flow** instances.

**Solver**:
The component that solves the min-cost flow instance produced by the core,
isolated so implementations are interchangeable.
_Avoid_: Engine, backend