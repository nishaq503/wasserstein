#!/usr/bin/env python3
"""Regenerates the solver-time-vs-n plots embedded in
crates/wasserstein-python/README.md (one SVG per dimension, d = 1..5,
written to benchmarks/plots/).

    cd crates/wasserstein-python
    uv sync --group bench
    uv run python benchmarks/plots.py

The plot grid (PLOT_NS) is at the quick recording scale: per dimension
n^d ~ 1024, so the sparse expansion lands at ~20-100 support points per
side — the range of the recorded quick-profile comparison. Three sizes
per dimension keep the time-vs-n curves. WASSERSTEIN_BENCH_PROFILE does
not apply.

Series colors match the Julia binding's plots: ours blue, scipy pink,
POT green. POT receives the same Manhattan cost matrix as the binding's
core; scipy's 1D algorithm works on the sorted coordinates and the N-D
LP dual on a Euclidean ground cost (values are lower bounds for d >= 2) —
a formulation difference, noted in the README.

Timing: the median of PLOT_CALLS calls per measurement after one warm-up
call (bench.measure), because the quick profile's 2-call median is too
noisy at the microsecond scale.
"""

from __future__ import annotations

import math
from collections import namedtuple
from datetime import date
from pathlib import Path

import ot
from scipy import stats as sps
from scipy.spatial.distance import cdist

import wasserstein
from bench import REPO_ROOT, SEED, expand, fmt_seconds, measure, sparse_pair

#: Dimensions for the README plots, and the per-dimension grid sizes at
#: the quick recording scale: n^d <= ~1024, so the sparse expansion lands
#: at ~20-100 support points per side — the recorded quick-profile
#: comparison range (docs/benchmarks.md). Three sizes per dimension keep
#: the curves.
PLOT_DIMS = range(1, 6)
PLOT_NS: dict[int, list[int]] = {
    1: [64, 256, 1024],
    2: [8, 16, 32],
    3: [4, 6, 10],
    4: [3, 4, 5],
    5: [2, 3, 4],
}

#: Calls per measurement (median of the timed calls after one warm-up).
PLOT_CALLS = 20

#: Series colors for the plots (the docs/benchmarks chart palette), in
#: (ours, scipy, POT) order — the same colors as the Julia binding's plots.
SOLVER_COLORS = ("#54aeff", "#f778ba", "#4ac26b")

#: Chart geometry, matching docs/benchmarks/*.svg (760x440 viewBox).
PX0 = 70.0
PXW = 620.0
PY0 = 70.0
PYH = 304.0
PY1 = PY0 + PYH

PlotRow = namedtuple("PlotRow", "n points ours scipy pot")


def sweep_comparison(dims, ns) -> dict[int, list[PlotRow]]:
    """The timed per-call seconds of the three solvers on the plot grid,
    with the bench harness's agreement asserts (POT exact, scipy 1D exact
    per unit mass, the Euclidean N-D value a lower bound)."""
    data: dict[int, list[PlotRow]] = {}
    for dimension in dims:
        rows: list[PlotRow] = []
        for n in ns[dimension]:
            left, right = sparse_pair(dimension, n, SEED)
            points_left, mass_left = expand(left)
            points_right, mass_right = expand(right)
            unit = left.sum()  # our distance is mass-scaled; competitors per-unit
            weight_left = mass_left / unit
            weight_right = mass_right / unit

            ours_time = measure(lambda: wasserstein.wasserstein(left, right), PLOT_CALLS)
            our_value = wasserstein.wasserstein(left, right)

            cost = cdist(points_left, points_right, metric="cityblock")
            pot_time = measure(lambda: ot.emd2(mass_left, mass_right, cost), PLOT_CALLS)
            pot_value = ot.emd2(mass_left, mass_right, cost)
            assert abs(our_value - pot_value) <= 1e-6 * max(1.0, abs(our_value)), (
                f"POT disagrees with ours: {pot_value} vs {our_value}"
            )

            if dimension == 1:
                scipy_time = measure(
                    lambda: sps.wasserstein_distance(
                        points_left[:, 0], points_right[:, 0], weight_left, weight_right
                    ),
                    PLOT_CALLS,
                )
                scipy_unit = sps.wasserstein_distance(
                    points_left[:, 0], points_right[:, 0], weight_left, weight_right
                )
                assert abs(our_value / unit - scipy_unit) <= 1e-9 * max(1.0, scipy_unit), (
                    f"scipy 1D disagrees with ours: {scipy_unit} vs {our_value / unit}"
                )
            else:
                scipy_time = measure(
                    lambda: sps.wasserstein_distance_nd(
                        points_left, points_right, weight_left, weight_right
                    ),
                    PLOT_CALLS,
                )
                scipy_unit = sps.wasserstein_distance_nd(
                    points_left, points_right, weight_left, weight_right
                )
                # Euclidean cost is a lower bound on the Manhattan optimum.
                assert our_value / unit >= scipy_unit - 1e-9, (
                    f"Manhattan optimum below Euclidean: {our_value / unit} vs {scipy_unit}"
                )

            rows.append(PlotRow(n, len(mass_left), ours_time, scipy_time, pot_time))
        data[dimension] = rows
    return data


def xpix(x: float, xmin: float, xmax: float) -> float:
    """Log-scale pixel transform, chart geometry above."""
    return PX0 + (math.log(x) - math.log(xmin)) / (math.log(xmax) - math.log(xmin)) * PXW


def ypix(y: float, ylo: float, yhi: float) -> float:
    return PY1 - (math.log(y) - math.log(ylo)) / (math.log(yhi) - math.log(ylo)) * PYH


def tick_label_seconds(seconds: float) -> str:
    if seconds < 1e-3:
        return f"{round(seconds * 1e6)} µs"
    if seconds < 1:
        return f"{round(seconds * 1e3)} ms"
    return f"{round(seconds)} s"


def decade_ticks(ylo: float, yhi: float) -> list[tuple[float, str]]:
    """Tick (value, label) pairs at every power of ten within [ylo, yhi]."""
    ticks: list[tuple[float, str]] = []
    exponent = math.floor(math.log10(ylo))
    while 10.0**exponent <= yhi * (1 + 1e-12):
        ticks.append((10.0**exponent, tick_label_seconds(10.0**exponent)))
        exponent += 1
    return ticks


def svg_log_log_chart(
    *,
    title: str,
    subtitle: str,
    x_label: str,
    y_label: str,
    x_ticks: list[tuple[float, str]],
    y_ticks: list[tuple[float, str]],
    series: list[tuple[str, str, list[tuple[float, float]]]],
) -> str:
    """A hand-authored log-log line chart in the docs/benchmarks chart
    style: 760x440 viewBox, GitHub palette, no background (renders on both
    themes). `x_ticks` and `y_ticks` are monotone (value, label) pairs; the
    plot domain spans the tick range on each axis, and every data point
    must fall inside it. `series` entries are (name, color, points) with
    `points` the (x, y) data pairs; each is drawn as a polyline plus point
    markers."""
    xmin, xmax = x_ticks[0][0], x_ticks[-1][0]
    ylo, yhi = y_ticks[0][0], y_ticks[-1][0]
    for _, _, points in series:
        for x, y in points:
            assert xmin <= x <= xmax and ylo <= y <= yhi, (
                f"point ({x}, {y}) outside the axis domain"
            )

    out: list[str] = []
    out.append(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 440" font-family="sans-serif">'
    )
    out.append(
        f'  <text x="70" y="24" font-size="15" font-weight="600" fill="#768390">{title}</text>'
    )
    legend_x = 76
    for name, color, _ in series:
        out.append(f'  <circle cx="{legend_x}" cy="40" r="5" fill="{color}"/>')
        out.append(
            f'  <text x="{legend_x + 12}" y="44" font-size="12" fill="#768390">{name}</text>'
        )
        legend_x += 12 + 6.7 * len(name) + 40
    out.append(
        f'  <text x="76" y="58" font-size="11" fill="#768390" fill-opacity="0.85">{subtitle}</text>'
    )

    out.append('  <g stroke="#768390" stroke-opacity="0.25">')
    for value, _ in y_ticks:
        y = round(ypix(value, ylo, yhi), 1)
        out.append(f'    <line x1="{int(PX0)}" y1="{y}" x2="690" y2="{y}"/>')
    out.append("  </g>")
    out.append('  <g font-size="12" fill="#768390" text-anchor="end">')
    for value, label in y_ticks:
        out.append(f'    <text x="62" y="{round(ypix(value, ylo, yhi) + 4, 1)}">{label}</text>')
    out.append("  </g>")

    out.append('  <g stroke="#768390">')
    out.append(
        f'    <line x1="{int(PX0)}" y1="{int(PY0)}" x2="{int(PX0)}" y2="{int(PY1)}"/>'
    )
    out.append(f'    <line x1="{int(PX0)}" y1="{int(PY1)}" x2="690" y2="{int(PY1)}"/>')
    for value, _ in x_ticks:
        x = round(xpix(value, xmin, xmax), 1)
        out.append(f'    <line x1="{x}" y1="{int(PY1)}" x2="{x}" y2="{int(PY1) + 5}"/>')
    out.append("  </g>")
    out.append('  <g font-size="12" fill="#768390" text-anchor="middle">')
    for value, label in x_ticks:
        out.append(f'    <text x="{round(xpix(value, xmin, xmax), 1)}" y="394">{label}</text>')
    out.append("  </g>")
    out.append(
        f'  <text x="380" y="414" font-size="13" fill="#768390" text-anchor="middle">{x_label}</text>'
    )
    out.append(
        f'  <text x="22" y="222" font-size="13" fill="#768390" text-anchor="middle" '
        f'transform="rotate(-90 22 222)">{y_label}</text>'
    )

    out.append("  <!-- measured: median of timed calls; see the module docstring -->")
    for _, color, points in series:
        coords = " ".join(
            f"{round(xpix(x, xmin, xmax), 1)},{round(ypix(y, ylo, yhi), 1)}" for x, y in points
        )
        out.append(
            f'  <polyline points="{coords}" fill="none" stroke="{color}" stroke-width="2"/>'
        )
    for _, color, points in series:
        for x, y in points:
            out.append(
                f'  <circle cx="{round(xpix(x, xmin, xmax), 1)}" '
                f'cy="{round(ypix(y, ylo, yhi), 1)}" r="3" fill="{color}"/>'
            )
    out.append("</svg>")
    return "\n".join(out) + "\n"


def plot_svg(dimension: int, rows: list[PlotRow], ylo: float, yhi: float) -> str:
    x_ticks = [(float(row.n), str(row.n)) for row in rows]
    y_ticks = decade_ticks(ylo, yhi)
    if dimension == 1:
        scipy_name = "scipy 1D"
        cost_note = "scipy 1D: index distance"
    else:
        scipy_name = "scipy N-D (Euclidean)"
        cost_note = "scipy N-D: Euclidean cost"
    series = [
        ("wasserstein-distance", SOLVER_COLORS[0], [(float(r.n), r.ours) for r in rows]),
        (scipy_name, SOLVER_COLORS[1], [(float(r.n), r.scipy) for r in rows]),
        ("POT ot.emd2", SOLVER_COLORS[2], [(float(r.n), r.pot) for r in rows]),
    ]
    return svg_log_log_chart(
        title=f"Solver time vs. histogram size — d={dimension}",
        subtitle=(
            f"sparse supports, 10% density (seed {SEED}) · median of {PLOT_CALLS} calls "
            f"· {cost_note} · {date.today().isoformat()}"
        ),
        x_label="histogram size n (cells per axis, log scale)",
        y_label="median solve time (s, log scale)",
        x_ticks=x_ticks,
        y_ticks=y_ticks,
        series=series,
    )


def main_plots() -> None:
    data = sweep_comparison(PLOT_DIMS, PLOT_NS)

    times = [t for rows in data.values() for row in rows for t in (row.ours, row.scipy, row.pot)]
    ylo = 10.0 ** math.floor(math.log10(min(times)))
    yhi = 10.0 ** math.ceil(math.log10(max(times)))

    plots_dir = Path(__file__).resolve().parent / "plots"
    plots_dir.mkdir(exist_ok=True)
    for dimension in sorted(data):
        path = plots_dir / f"d{dimension}-solver-time-vs-n.svg"
        path.write_text(plot_svg(dimension, data[dimension], ylo, yhi))
        print(f"wrote {path.relative_to(REPO_ROOT)}")

    print()
    print("| d | n | support pts/side | ours | scipy | POT emd2 |")
    print("| --- | --- | --- | --- | --- | --- |")
    for dimension in sorted(data):
        for row in data[dimension]:
            print(
                f"| {dimension} | {row.n} | {row.points} "
                f"| {fmt_seconds(row.ours)} "
                f"| {fmt_seconds(row.scipy)} "
                f"| {fmt_seconds(row.pot)} |"
            )


if __name__ == "__main__":
    main_plots()