# Tests for the plot chart code (the solver-time-vs-n SVGs embedded in the
# binding README). Mirrors the Julia/Python harness chart tests.
#
# Run from bindings/r:
#
#   Rscript benchmarks/test_plots.R

SCRIPT_DIR <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)))
source(file.path(SCRIPT_DIR, "plots.R"))

# The log-transform corners: the domain extremes map to the plot-area
# extremes (chart geometry: x 70..690, y 70..374).
stopifnot(xpix(64, 64, 4096) == 70)
stopifnot(xpix(4096, 64, 4096) == 690)
stopifnot(ypix(1e-6, 1e-6, 1e1) == 374)
stopifnot(ypix(1e1, 1e-6, 1e1) == 70)
# The geometric mean of the y domain maps to the vertical centre.
stopifnot(abs(ypix(sqrt(1e-6 * 1e1), 1e-6, 1e1) - 222) < 1e-9)

stopifnot(tick_label_seconds(1e-6) == "1 µs")
stopifnot(tick_label_seconds(1e-3) == "1 ms")
stopifnot(tick_label_seconds(1) == "1 s")
# 10^e can land an ulp off the decimal literal; the ticks are only ever
# formatted or logged, so compare with a tolerance.
values <- sapply(decade_ticks(1e-6, 1e-1), function(tick) tick[[1]])
stopifnot(max(abs(values - c(1e-6, 1e-5, 1e-4, 1e-3, 1e-2, 1e-1))) < 1e-15)

svg <- svg_log_log_chart(
  title = "t",
  subtitle = "s",
  x_label = "x",
  y_label = "y",
  x_ticks = list(list(64, "64"), list(4096, "4096")),
  y_ticks = list(list(1e-6, "1 µs"), list(1e1, "10 s")),
  series = list(
    list(name = "a", color = "#54aeff", points = list(c(64, 1e-6), c(4096, 1e1))),
    list(name = "b", color = "#4ac26b", points = list(c(64, 1e-5)))
  )
)
stopifnot(startsWith(svg, "<svg"))
stopifnot(endsWith(substring(svg, 1, nchar(svg)), "</svg>"))
stopifnot(lengths(regmatches(svg, gregexpr("<polyline ", svg, fixed = TRUE))) == 2)
# Two legend circles plus the three data-point markers.
stopifnot(lengths(regmatches(svg, gregexpr("<circle ", svg, fixed = TRUE))) == 5)
stopifnot(grepl(">t</text>", svg, fixed = TRUE))
stopifnot(grepl(">64</text>", svg, fixed = TRUE) && grepl(">4096</text>", svg, fixed = TRUE))
stopifnot(grepl(">1 µs</text>", svg, fixed = TRUE) && grepl(">10 s</text>", svg, fixed = TRUE))
# The domain corner maps to the axis origin (70, 374).
stopifnot(grepl('points="70.0,374.0', svg, fixed = TRUE))
stopifnot(grepl('cx="70.0" cy="374.0"', svg, fixed = TRUE))
# A point outside the axis domain is a hard error.
err <- tryCatch(
  svg_log_log_chart(
    title = "t",
    subtitle = "s",
    x_label = "x",
    y_label = "y",
    x_ticks = list(list(64, "64"), list(4096, "4096")),
    y_ticks = list(list(1e-6, "1 µs"), list(1e1, "10 s")),
    series = list(list(name = "a", color = "#54aeff", points = list(c(1e5, 1e-6))))
  ),
  error = function(e) e
)
stopifnot(inherits(err, "error"))

cat("test_plots.R: all assertions passed\n")