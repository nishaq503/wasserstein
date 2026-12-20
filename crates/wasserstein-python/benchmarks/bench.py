#!/usr/bin/env python3
"""Benchmark harness for the wasserstein Python binding (issue #21, umbrella #14).

Two measurements on the fixed local machine (docs/benchmarks.md "Environment"):

1. **Binding overhead.** Steady-state per-call time of
   ``wasserstein.wasserstein()`` on uniform histograms, minus the core
   end-to-end time recorded for the same inputs in docs/benchmarks.md
   (issue #20, same machine and toolchain), plus a scalar-floor probe: a
   single-cell histogram short-circuits inside the core (zero ground cost,
   no solve), so it times the binding's fixed per-call cost — numpy view
   extraction, GIL detach/reattach, argument validation. The binding is a
   thin wrapper; the floor bounds its fixed overhead.

2. **Exact-solver comparison** on identical inputs: histograms expanded to
   mass-weighted supports at sizes the competitors can handle (per run):

   - ``scipy.stats.wasserstein_distance`` — 1D only, sorting-based. Exact
     match: our 1D ground cost is the index distance, which the sorting
     algorithm integrates identically.
   - ``scipy.stats.wasserstein_distance_nd`` — exact N-D, LP dual (HiGHS).
     Euclidean ground cost, ours is Manhattan (L1): values differ for
     d >= 2 and are reported, not asserted equal.
   - POT ``ot.emd2`` — exact, dense-support bipartite formulation with an
     explicit Manhattan cost matrix: matches our value exactly.

   Weights are passed to scipy normalized (relative frequencies) and the
   comparison uses our distance divided by the total mass, so the result is
   independent of whether scipy normalizes internally.

Profile via ``WASSERSTEIN_BENCH_PROFILE`` (environment, else the
repository-root ``.env``; ``quick`` or ``full``, default ``full``; an
unrecognized value is a hard error) — the repository-wide benchmark
convention (docs/benchmarks.md "Profiles").

Run from a clean checkout::

    cd crates/wasserstein-python
    uv sync --group bench
    uv run python benchmarks/bench.py
"""

from __future__ import annotations

import os
import platform
import statistics
import subprocess
import sys
import time
from datetime import date
from importlib import metadata
from pathlib import Path

import numpy as np
import ot
import scipy
from scipy import stats as sps
from scipy.spatial.distance import cdist

import wasserstein

REPO_ROOT = Path(__file__).resolve().parents[3]

#: Fraction of grid cells carrying mass in the comparison histograms
#: (the `sparse` mass pattern of the issue #20 core sweep).
DENSITY = 0.1

#: Fixed generator seed: comparison inputs are reproducible across runs.
SEED = 21

#: Core end-to-end medians for uniform histograms, recorded from the
#: issue #20 full-profile criterion run (docs/benchmarks.md "Results").
#: Same machine, toolchain, and inputs — update together with that table.
CORE_E2E: dict[tuple[int, int], tuple[str, float]] = {
    (1, 64): ("82.0 µs", 82.0e-6),
    (1, 4096): ("2.14 s", 2.14),
    (2, 16): ("705 µs", 705e-6),
    (2, 128): ("587 ms", 587e-3),
}

#: Per-profile measurement plans. Overhead sizes are uniform histograms;
#: comparison sizes are grid sizes whose sparse expansion lands at sizes
#: the competitors can handle (recorded per run in docs/benchmarks.md).
PROFILES: dict[str, dict] = {
    "quick": {
        "overhead": [(1, 64), (2, 16)],
        "overhead_calls": 3,
        "compare": [(1, 1024), (2, 32), (3, 10)],
        "compare_calls": 2,
    },
    "full": {
        "overhead": [(1, 64), (1, 4096), (2, 16), (2, 128)],
        "overhead_calls": 5,
        "compare": [(1, 4096), (2, 64), (3, 16)],
        "compare_calls": 3,
    },
}


def read_profile() -> str:
    """Resolve WASSERSTEIN_BENCH_PROFILE: environment, else the root .env."""
    value = os.environ.get("WASSERSTEIN_BENCH_PROFILE")
    if value is None:
        env_file = REPO_ROOT / ".env"
        if env_file.is_file():
            for line in env_file.read_text().splitlines():
                key, _, val = line.partition("=")
                if key.strip() == "WASSERSTEIN_BENCH_PROFILE":
                    value = val.strip()
    if value is None:
        return "full"
    if value not in PROFILES:
        sys.exit(f"unrecognized WASSERSTEIN_BENCH_PROFILE={value!r} (expected quick or full)")
    return value


def measure(fn, calls: int) -> float:
    """Median per-call wall time of `fn` after one warm-up call."""
    fn()
    times = []
    for _ in range(calls):
        start = time.perf_counter()
        fn()
        times.append(time.perf_counter() - start)
    return statistics.median(times)


def uniform_histogram(dimension: int, size: int) -> np.ndarray:
    """All cells carry mass 1.0 (the issue #20 `uniform` pattern)."""
    return np.ones((size,) * dimension)


def sparse_pair(dimension: int, size: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """A balanced pair on a shared `DENSITY` support with integer masses.

    Masses are integers and the right side is a permutation of the left's
    masses within the support, so both totals are exactly equal (integer
    arithmetic in f64) — fractional masses make the two float sums drift
    apart by rounding, which the solver's exact conservation rejects.
    """
    rng = np.random.default_rng(seed)
    shape = (size,) * dimension
    support = rng.random(shape) < DENSITY
    masses = rng.integers(1, 11, size=int(support.sum())).astype(float)
    left = np.zeros(shape)
    left[support] = masses
    right = np.zeros(shape)
    right[support] = rng.permutation(masses)
    return left, right


def expand(histogram: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Mass-weighted support: (coordinates, masses) of the nonzero cells."""
    indices = np.nonzero(histogram)
    return np.stack(indices, axis=-1).astype(float), histogram[indices]


def fmt_seconds(seconds: float) -> str:
    if seconds < 1e-3:
        return f"{seconds * 1e6:.1f} µs"
    if seconds < 1.0:
        return f"{seconds * 1e3:.1f} ms"
    return f"{seconds:.2f} s"


def environment_block() -> str:
    cpu = ""
    if platform.system() == "Darwin":
        cpu = subprocess.run(
            ["sysctl", "-n", "machdep.cpu.brand_string"], capture_output=True, text=True
        ).stdout.strip()
    if not cpu:
        cpu = platform.processor() or "n/a"
    rows = [
        ("Date", date.today().isoformat()),
        ("Host", f"{platform.system()} {platform.release()} ({platform.machine()})"),
        ("CPU", cpu or "n/a"),
        ("Python", platform.python_version()),
        ("wasserstein-distance", metadata.version("wasserstein-distance")),
        ("numpy", np.__version__),
        ("scipy", scipy.__version__),
        ("pot", metadata.version("pot")),
    ]
    return "\n".join(f"| {name} | {value} |" for name, value in rows)


def bench_overhead(plan: dict) -> list[str]:
    # The scalar floor: a single-cell histogram short-circuits inside the
    # core, so this is the binding's fixed per-call cost with no solve.
    scalar = np.array([5.0])
    floor = measure(
        lambda: wasserstein.wasserstein(scalar, scalar), plan["overhead_calls"] * 40
    )
    lines = [
        f"Fixed per-call binding cost (scalar floor, median of "
        f"{plan['overhead_calls'] * 40}): {fmt_seconds(floor)}",
        "",
        "| d | n | cells | binding (median) | core e2e (recorded) | overhead |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for dimension, size in plan["overhead"]:
        histogram = uniform_histogram(dimension, size)
        seconds = measure(
            lambda: wasserstein.wasserstein(histogram, histogram), plan["overhead_calls"]
        )
        core = CORE_E2E.get((dimension, size))
        core_text = f"{core[0]} (#{20})" if core else "not recorded"
        overhead = fmt_seconds(seconds - core[1]) if core else "n/a"
        lines.append(
            f"| {dimension} | {size} | {size**dimension} | {fmt_seconds(seconds)} "
            f"| {core_text} | {overhead} |"
        )
    return lines


def bench_comparison(plan: dict) -> list[str]:
    lines = [
        "| d | n | support pts/side | ours | scipy 1D | scipy N-D | POT emd2 |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for dimension, size in plan["compare"]:
        left, right = sparse_pair(dimension, size, SEED)
        points_left, mass_left = expand(left)
        points_right, mass_right = expand(right)
        n_points = len(mass_left)
        unit = left.sum()  # our distance is mass-scaled; competitors per-unit

        # Normalized weights: invariant to scipy's internal normalization.
        weight_left = mass_left / unit
        weight_right = mass_right / unit

        our_seconds = measure(
            lambda: wasserstein.wasserstein(left, right), plan["compare_calls"]
        )
        our_value = wasserstein.wasserstein(left, right)

        # POT: dense bipartite formulation with the same Manhattan cost.
        cost = cdist(points_left, points_right, metric="cityblock")
        pot_seconds = measure(lambda: ot.emd2(mass_left, mass_right, cost), plan["compare_calls"])
        pot_value = ot.emd2(mass_left, mass_right, cost)
        assert abs(our_value - pot_value) <= 1e-6 * max(1.0, abs(our_value)), (
            f"POT disagrees with ours: {pot_value} vs {our_value}"
        )

        # scipy: 1D sorting algorithm (d = 1 only) and the N-D LP dual.
        if dimension == 1:
            scipy_seconds = measure(
                lambda: sps.wasserstein_distance(
                    points_left[:, 0], points_right[:, 0], weight_left, weight_right
                ),
                plan["compare_calls"],
            )
            scipy_unit = sps.wasserstein_distance(
                points_left[:, 0], points_right[:, 0], weight_left, weight_right
            )
            assert abs(our_value / unit - scipy_unit) <= 1e-9 * max(1.0, scipy_unit), (
                f"scipy 1D disagrees with ours: {scipy_unit} vs {our_value / unit}"
            )
            scipy_text = f"{scipy_unit * unit:.6g} / {fmt_seconds(scipy_seconds)}"
        else:
            scipy_seconds = measure(
                lambda: sps.wasserstein_distance_nd(
                    points_left, points_right, weight_left, weight_right
                ),
                plan["compare_calls"],
            )
            scipy_unit = sps.wasserstein_distance_nd(
                points_left, points_right, weight_left, weight_right
            )
            # Euclidean cost is a lower bound on the Manhattan optimum.
            assert our_value / unit >= scipy_unit - 1e-9, (
                f"Manhattan optimum below Euclidean: {our_value / unit} vs {scipy_unit}"
            )
            scipy_text = f"{scipy_unit * unit:.6g} / {fmt_seconds(scipy_seconds)}"

        lines.append(
            f"| {dimension} | {size} | {n_points} | {our_value:.6g} / {fmt_seconds(our_seconds)} "
            f"| {scipy_text if dimension == 1 else '—'} | "
            f"{'—' if dimension == 1 else scipy_text} | "
            f"{pot_value:.6g} / {fmt_seconds(pot_seconds)} |"
        )
    return lines


def main() -> None:
    profile = read_profile()
    plan = PROFILES[profile]
    print(f"<!-- wasserstein-python benchmarks, profile `{profile}`, {date.today().isoformat()} -->")
    print()
    print("## Environment")
    print()
    print("| Item | Value |")
    print("| --- | --- |")
    print(environment_block())
    print()
    print("## Binding overhead (uniform histograms)")
    print()
    print("\n".join(bench_overhead(plan)))
    print()
    print("## Exact-solver comparison (sparse histograms, expanded to mass-weighted supports)")
    print()
    print("\n".join(bench_comparison(plan)))


if __name__ == "__main__":
    main()
