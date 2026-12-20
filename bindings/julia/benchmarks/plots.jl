# Regenerates the solver-time-vs-n plots embedded in
# bindings/julia/README.md (one SVG per dimension, d = 1..5, written to
# plots/).
#
#     cd bindings/julia/benchmarks
#     julia --project=. plots.jl
#
# The grid is fixed (PLOT_NS in the module); WASSERSTEIN_BENCH_PROFILE does
# not apply. Same PythonOT.jl (PyCall + POT) prerequisite as bench.jl.
using WassersteinBenchmarks

WassersteinBenchmarks.main_plots()