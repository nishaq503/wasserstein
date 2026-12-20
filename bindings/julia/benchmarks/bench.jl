# Entry point for the Wasserstein.jl benchmark harness (issue #22).
#
#     cd bindings/julia/benchmarks
#     julia --project=. bench.jl                               # full profile
#     WASSERSTEIN_BENCH_PROFILE=quick julia --project=. bench.jl
#
# See the module docstring and docs/benchmarks.md for the protocol and the
# PythonOT.jl (PyCall + POT) prerequisite.
using WassersteinBenchmarks

WassersteinBenchmarks.main()
