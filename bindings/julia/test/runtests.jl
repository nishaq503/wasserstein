# Regressions and error cases for the Wasserstein.jl binding.
# Reference values mirror crates/wasserstein/tests/wasserstein.rs (M2,
# independent transportation LP with Manhattan ground costs).

using Test
using Wasserstein: Wasserstein, wasserstein, WassersteinError

const ATOL = 1e-9

@testset "Wasserstein.jl" begin
    @testset "1D histograms match the M2 reference" begin
        left = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]
        right = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]
        @test wasserstein(left, right) ≈ 22.0 atol=ATOL
        @test wasserstein(right, left) ≈ 22.0 atol=ATOL
    end

    @testset "2D histograms match the M2 reference" begin
        row = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0]
        right_row = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0]
        left = [row[j] for _ in 1:4, j in 1:7]
        right = [right_row[j] for _ in 1:4, j in 1:7]
        @test wasserstein(left, right) ≈ 88.0 atol=ATOL
    end

    @testset "2D corner move matches the M2 reference" begin
        left = [3.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 0.0]
        right = [0.0 0.0 0.0; 0.0 0.0 0.0; 0.0 0.0 3.0]
        @test wasserstein(left, right) ≈ 12.0 atol=ATOL
    end

    @testset "3D histograms match the M2 reference" begin
        # Flat row-major buffers from the Rust tests, indexed as A[i,j,k] so
        # the Julia axes carry the same meaning as the Rust arrays.
        flat_left = [5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 5.0]
        flat_right = [0.0, 0.0, 0.0, 5.0, 0.0, 0.0, 0.0, 0.0, 5.0, 0.0, 0.0, 0.0]
        left = [flat_left[6*i + 2*j + k + 1] for i in 0:1, j in 0:2, k in 0:1]
        right = [flat_right[6*i + 2*j + k + 1] for i in 0:1, j in 0:2, k in 0:1]
        @test wasserstein(left, right) ≈ 20.0 atol=ATOL
    end

    @testset "3D multi-mass matches the M2 reference" begin
        flat_left = [0.0, 0.0, 3.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 2.0, 0.0, 0.0]
        flat_right = [0.0, 0.0, 0.0, 3.0, 2.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0]
        left = [flat_left[4*i + 2*j + k + 1] for i in 0:2, j in 0:1, k in 0:1]
        right = [flat_right[4*i + 2*j + k + 1] for i in 0:2, j in 0:1, k in 0:1]
        @test wasserstein(left, right) ≈ 8.0 atol=ATOL
    end

    @testset "rejected problems raise WassersteinError" begin
        # Shape mismatch.
        @test_throws WassersteinError wasserstein([1.0, 2.0], [1.0, 2.0, 3.0])
        @test_throws WassersteinError wasserstein(fill(1.0, 2, 3), fill(1.0, 3, 2))
        # Unbalanced transport.
        @test_throws WassersteinError wasserstein([2.0, 1.0], [0.0, 5.0])
    end

    @testset "views are accepted" begin
        left = [2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0, 9.9]
        right = [0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0, 9.9]
        @test wasserstein(@view(left[1:7]), @view(right[1:7])) ≈ 22.0 atol=ATOL
    end

    @testset "non-float histograms are rejected" begin
        @test_throws MethodError wasserstein([1, 2], [1.0, 2.0])
    end
end