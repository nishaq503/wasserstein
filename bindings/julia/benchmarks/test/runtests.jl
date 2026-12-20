# Tests for the benchmark harness (issue #22): the input generator, the
# support expansion, the cost matrix, the formatter, the profile switch, and
# the three-solver agreement on a fixed small case.
#
# Run from bindings/julia/benchmarks:
#
#     julia --project=. -e 'using Pkg; Pkg.test()'
using Test
using Random: seed!
using WassersteinBenchmarks

const WB = WassersteinBenchmarks

@testset "input generation" begin
    # Same seed, different global RNG state: the generator must be driven
    # only by its seed argument.
    seed!(111)
    left_a, right_a = WB.sparse_pair(2, 32, WB.SEED)
    seed!(999)
    left_b, right_b = WB.sparse_pair(2, 32, WB.SEED)
    @test left_a == left_b && right_a == right_b

    left, right = WB.sparse_pair(2, 32, WB.SEED)
    @test size(left) == (32, 32) == size(right)

    # Exact balance: integer masses, and the right side permutes the left's
    # masses within the shared support (the issue #14 lesson: fractional
    # masses drift by rounding and the solver's conservation check rejects
    # them).
    @test sum(left) == sum(right)
    @test all(isinteger, left) && all(isinteger, right)
    @test sort(left[left .≠ 0]) == sort(right[right .≠ 0])

    # The shared support carries ~DENSITY of the cells.
    density = count(!iszero, left) / length(left)
    @test 0.05 < density < 0.15
end

@testset "support expansion" begin
    h = [0.0 3.0; 2.0 0.0]
    points, masses = WB.expand(h)
    # Column-major scan order, matching the FFI's flat buffers.
    @test collect(points) == [(2, 1), (1, 2)]
    @test masses == [2.0, 3.0]
end

@testset "Manhattan cost matrix" begin
    @test WB.cityblock_matrix([(0.0,)], [(2.0,), (5.0,)]) == [2.0 5.0]
    C = WB.cityblock_matrix([(0.0, 0.0), (2.0, 1.0)], [(1.0, 3.0)])
    @test size(C) == (2, 1)
    @test C[:] == [4.0, 3.0]
end

@testset "time formatting" begin
    @test WB.fmt_seconds(5e-7) == "0.5 µs"
    @test WB.fmt_seconds(82e-6) == "82.0 µs"
    @test WB.fmt_seconds(0.587) == "587.0 ms"
    @test WB.fmt_seconds(2.14) == "2.14 s"
end

@testset "profile switch" begin
    withenv("WASSERSTEIN_BENCH_PROFILE" => "quick") do
        @test WB.read_profile() == "quick"
    end
    withenv("WASSERSTEIN_BENCH_PROFILE" => "bogus") do
        @test_throws ErrorException WB.read_profile()
    end
    # Unset: the repository-root .env decides when present, else the default.
    @test WB.read_profile() in ("quick", "full")
end

@testset "solver agreement on a fixed case" begin
    # The README example: three units of mass moved diagonally across a 3×3
    # grid at Manhattan ground cost 4 per unit → 12. Expanded to a 1-point
    # support, all three solvers must agree.
    left = [3.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 0.0]
    right = [0.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 3.0]
    result = WB.compare_pair(left, right)
    @test result.ours == 12.0
    @test result.eot ≈ 12.0 atol = 1e-6
    @test result.pot ≈ 12.0 atol = 1e-6
end

@testset "chart coordinates and tick labels" begin
    # The log-transform corners: the domain extremes map to the plot-area
    # extremes (chart geometry: x 70..690, y 70..374).
    @test WB.xpix(64, 64, 4096) == 70.0
    @test WB.xpix(4096, 64, 4096) == 690.0
    @test WB.ypix(1e-6, 1e-6, 1e1) == 374.0
    @test WB.ypix(1e1, 1e-6, 1e1) == 70.0
    # The geometric mean of the y domain maps to the vertical centre.
    @test WB.ypix(sqrt(1e-6 * 1e1), 1e-6, 1e1) ≈ 222.0 atol = 1e-9
    @test WB.tick_label_seconds(1e-6) == "1 µs"
    @test WB.tick_label_seconds(1e-3) == "1 ms"
    @test WB.tick_label_seconds(1.0) == "1 s"
    # 10.0^exponent can land an ulp off the decimal literal; the ticks are
    # only ever formatted or logged, so compare with a tolerance.
    @test first.(WB.decade_ticks(1e-6, 1e-1)) ≈ [1e-6, 1e-5, 1e-4, 1e-3, 1e-2, 1e-1]
end

@testset "svg chart structure" begin
    svg = WB.svg_log_log_chart(
        title = "t",
        subtitle = "s",
        x_label = "x",
        y_label = "y",
        x_ticks = [(64.0, "64"), (4096.0, "4096")],
        y_ticks = [(1e-6, "1 µs"), (1e1, "10 s")],
        series = [
            ("a", "#54aeff", [(64.0, 1e-6), (4096.0, 1e1)]),
            ("b", "#4ac26b", [(64.0, 1e-5)]),
        ],
    )
    @test startswith(svg, "<svg")
    @test endswith(strip(svg), "</svg>")
    @test length(collect(eachmatch(r"<polyline ", svg))) == 2
    # Two legend circles plus the three data-point markers.
    @test length(collect(eachmatch(r"<circle ", svg))) == 5
    @test occursin(">t</text>", svg)
    @test occursin(">64</text>", svg) && occursin(">4096</text>", svg)
    @test occursin(">1 µs</text>", svg) && occursin(">10 s</text>", svg)
    # The domain corner maps to the axis origin (70, 374).
    @test occursin("points=\"70.0,374.0", svg)
    @test occursin("cx=\"70.0\" cy=\"374.0\"", svg)
    # A point outside the axis domain is a hard error.
    @test_throws AssertionError WB.svg_log_log_chart(
        title = "t",
        subtitle = "s",
        x_label = "x",
        y_label = "y",
        x_ticks = [(64.0, "64"), (4096.0, "4096")],
        y_ticks = [(1e-6, "1 µs"), (1e1, "10 s")],
        series = [("a", "#54aeff", [(1e5, 1e-6)])],
    )
end
