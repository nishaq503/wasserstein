"""Tests for the plot chart code (the solver-time-vs-n SVGs embedded in
the binding README). Mirrors the Julia harness's chart tests.

Run from crates/wasserstein-python:

    uv run pytest benchmarks/test_plots.py
"""

import math

import plots
import pytest


def test_chart_coordinates() -> None:
    # The log-transform corners: the domain extremes map to the plot-area
    # extremes (chart geometry: x 70..690, y 70..374).
    assert plots.xpix(64, 64, 4096) == 70.0
    assert plots.xpix(4096, 64, 4096) == 690.0
    assert plots.ypix(1e-6, 1e-6, 1e1) == 374.0
    assert plots.ypix(1e1, 1e-6, 1e1) == 70.0
    # The geometric mean of the y domain maps to the vertical centre.
    assert plots.ypix(math.sqrt(1e-6 * 1e1), 1e-6, 1e1) == pytest.approx(222.0, abs=1e-9)


def test_tick_labels() -> None:
    assert plots.tick_label_seconds(1e-6) == "1 µs"
    assert plots.tick_label_seconds(1e-3) == "1 ms"
    assert plots.tick_label_seconds(1.0) == "1 s"
    # 10.0**exponent can land an ulp off the decimal literal; the ticks are
    # only ever formatted or logged, so compare with a tolerance.
    values = [value for value, _ in plots.decade_ticks(1e-6, 1e-1)]
    assert values == pytest.approx([1e-6, 1e-5, 1e-4, 1e-3, 1e-2, 1e-1])


def test_svg_chart_structure() -> None:
    svg = plots.svg_log_log_chart(
        title="t",
        subtitle="s",
        x_label="x",
        y_label="y",
        x_ticks=[(64.0, "64"), (4096.0, "4096")],
        y_ticks=[(1e-6, "1 µs"), (1e1, "10 s")],
        series=[
            ("a", "#54aeff", [(64.0, 1e-6), (4096.0, 1e1)]),
            ("b", "#4ac26b", [(64.0, 1e-5)]),
        ],
    )
    assert svg.startswith("<svg")
    assert svg.strip().endswith("</svg>")
    assert svg.count("<polyline ") == 2
    # Two legend circles plus the three data-point markers.
    assert svg.count("<circle ") == 5
    assert ">t</text>" in svg
    assert ">64</text>" in svg and ">4096</text>" in svg
    assert ">1 µs</text>" in svg and ">10 s</text>" in svg
    # The domain corner maps to the axis origin (70, 374).
    assert 'points="70.0,374.0' in svg
    assert 'cx="70.0" cy="374.0"' in svg
    # A point outside the axis domain is a hard error.
    with pytest.raises(AssertionError):
        plots.svg_log_log_chart(
            title="t",
            subtitle="s",
            x_label="x",
            y_label="y",
            x_ticks=[(64.0, "64"), (4096.0, "4096")],
            y_ticks=[(1e-6, "1 µs"), (1e1, "10 s")],
            series=[("a", "#54aeff", [(1e5, 1e-6)])],
        )