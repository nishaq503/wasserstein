# Regenerates the solver-time-vs-n plots embedded in bindings/r/README.md
# (one SVG per dimension, d = 1..5, written to benchmarks/plots/).
#
#   cd bindings/r
#   Rscript benchmarks/plots.R
#
# The plot grid (PLOT_NS) is at the quick recording scale: per dimension
# n^d ~ 1024, so the sparse expansion lands at ~20-100 support points per
# side — the range of the recorded quick-profile comparison. Three sizes
# per dimension keep the time-vs-n curves. WASSERSTEIN_BENCH_PROFILE does
# not apply.
#
# Series colors match the Julia/Python binding plots: ours blue,
# transport pink, T4transport green. transport's N-D solver uses a
# Euclidean ground cost (values are lower bounds for d >= 2); its 1D
# solver and T4transport use the same index/Manhattan cost as ours — a
# formulation difference, noted in the README.
#
# Timing: the median of PLOT_CALLS calls per measurement after one warm-up
# call (bench::measure), because the quick profile's 2-call median is too
# noisy at the microsecond scale.

SCRIPT_DIR <-
  dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)))
source(file.path(SCRIPT_DIR, "bench.R"))

#: Dimensions for the README plots, and the per-dimension grid sizes at
#: the quick recording scale: n^d <= ~1024, so the sparse expansion lands
#: at ~20-100 support points per side — the recorded quick-profile
#: comparison range (docs/benchmarks.md). Three sizes per dimension keep
#: the curves.
PLOT_DIMS <- 1:5
PLOT_NS <- list(
  "1" = c(64, 256, 1024),
  "2" = c(8, 16, 32),
  "3" = c(4, 6, 10),
  "4" = c(3, 4, 5),
  "5" = c(2, 3, 4)
)

#: Calls per measurement (median of the timed calls after one warm-up).
PLOT_CALLS <- 20

#: Series colors for the plots (the docs/benchmarks chart palette), in
#: (ours, transport, T4transport) order — the same colors as the other
#: bindings' plots.
SOLVER_COLORS <- c("#54aeff", "#f778ba", "#4ac26b")

#: Chart geometry, matching docs/benchmarks/*.svg (760x440 viewBox).
PX0 <- 70.0
PXW <- 620.0
PY0 <- 70.0
PYH <- 304.0
PY1 <- PY0 + PYH

xpix <- function(x, xmin, xmax) {
  PX0 + (log(x) - log(xmin)) / (log(xmax) - log(xmin)) * PXW
}

ypix <- function(y, ylo, yhi) {
  PY1 - (log(y) - log(ylo)) / (log(yhi) - log(ylo)) * PYH
}

tick_label_seconds <- function(seconds) {
  if (seconds < 1e-3) return(sprintf("%d µs", as.integer(round(seconds * 1e6))))
  if (seconds < 1) return(sprintf("%d ms", as.integer(round(seconds * 1e3))))
  sprintf("%d s", as.integer(round(seconds)))
}

decade_ticks <- function(ylo, yhi) {
  ticks <- list()
  exponent <- floor(log10(ylo))
  while (10^exponent <= yhi * (1 + 1e-12)) {
    ticks[[length(ticks) + 1]] <- list(10^exponent, tick_label_seconds(10^exponent))
    exponent <- exponent + 1
  }
  ticks
}

svg_log_log_chart <- function(title, subtitle, x_label, y_label, x_ticks, y_ticks,
                              series) {
  xmin <- x_ticks[[1]][[1]]
  xmax <- x_ticks[[length(x_ticks)]][[1]]
  ylo <- y_ticks[[1]][[1]]
  yhi <- y_ticks[[length(y_ticks)]][[1]]
  for (s in series) {
    for (pt in s$points) {
      stopifnot(xmin <= pt[1], pt[1] <= xmax, ylo <= pt[2], pt[2] <= yhi)
    }
  }
  f1 <- function(v) sprintf("%.1f", v)
  lines <- c(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 440" font-family="sans-serif">',
    sprintf(
      '  <text x="70" y="24" font-size="15" font-weight="600" fill="#768390">%s</text>',
      title
    )
  )
  legend_x <- 76
  for (s in series) {
    lines <- c(
      lines,
      sprintf('  <circle cx="%s" cy="40" r="5" fill="%s"/>', f1(legend_x), s$color),
      sprintf(
        '  <text x="%s" y="44" font-size="12" fill="#768390">%s</text>',
        f1(legend_x + 12),
        s$name
      )
    )
    legend_x <- legend_x + 12 + 6.7 * nchar(s$name) + 40
  }
  lines <- c(
    lines,
    sprintf(
      '  <text x="76" y="58" font-size="11" fill="#768390" fill-opacity="0.85">%s</text>',
      subtitle
    ),
    '  <g stroke="#768390" stroke-opacity="0.25">'
  )
  for (tick in y_ticks) {
    y <- f1(ypix(tick[[1]], ylo, yhi))
    lines <- c(lines, sprintf('    <line x1="70" y1="%s" x2="690" y2="%s"/>', y, y))
  }
  lines <- c(
    lines,
    '  </g>',
    '  <g font-size="12" fill="#768390" text-anchor="end">'
  )
  for (tick in y_ticks) {
    lines <- c(
      lines,
      sprintf('    <text x="62" y="%s">%s</text>', f1(ypix(tick[[1]], ylo, yhi) + 4), tick[[2]])
    )
  }
  lines <- c(
    lines,
    '  </g>',
    '  <g stroke="#768390">',
    sprintf('    <line x1="%d" y1="%d" x2="%d" y2="%d"/>', PX0, PY0, PX0, PY1),
    sprintf('    <line x1="%d" y1="%d" x2="690" y2="%d"/>', PX0, PY1, PY1)
  )
  for (tick in x_ticks) {
    x <- f1(xpix(tick[[1]], xmin, xmax))
    lines <- c(lines, sprintf('    <line x1="%s" y1="%d" x2="%s" y2="%d"/>', x, PY1, x, PY1 + 5))
  }
  lines <- c(
    lines,
    '  </g>',
    '  <g font-size="12" fill="#768390" text-anchor="middle">'
  )
  for (tick in x_ticks) {
    lines <- c(
      lines,
      sprintf('    <text x="%s" y="394">%s</text>', f1(xpix(tick[[1]], xmin, xmax)), tick[[2]])
    )
  }
  lines <- c(
    lines,
    '  </g>',
    sprintf(
      '  <text x="380" y="414" font-size="13" fill="#768390" text-anchor="middle">%s</text>',
      x_label
    ),
    sprintf(
      '  <text x="22" y="222" font-size="13" fill="#768390" text-anchor="middle" transform="rotate(-90 22 222)">%s</text>',
      y_label
    ),
    '  <!-- measured: median of timed calls; see the module docstring -->'
  )
  for (s in series) {
    coords <- paste(
      vapply(
        s$points,
        function(pt) paste0(f1(xpix(pt[1], xmin, xmax)), ",", f1(ypix(pt[2], ylo, yhi))),
        character(1)
      ),
      collapse = " "
    )
    lines <- c(
      lines,
      sprintf(
        '  <polyline points="%s" fill="none" stroke="%s" stroke-width="2"/>',
        coords,
        s$color
      )
    )
  }
  for (s in series) {
    for (pt in s$points) {
      lines <- c(
        lines,
        sprintf(
          '  <circle cx="%s" cy="%s" r="3" fill="%s"/>',
          f1(xpix(pt[1], xmin, xmax)),
          f1(ypix(pt[2], ylo, yhi)),
          s$color
        )
      )
    }
  }
  paste(c(lines, "</svg>"), collapse = "\n")
}

sweep_comparison <- function(dims, ns) {
  data <- list()
  for (dimension in dims) {
    rows <- list()
    for (size in ns[[as.character(dimension)]]) {
      pair <- sparse_pair(dimension, size, SEED)
      left <- pair[[1]]
      right <- pair[[2]]
      expanded_left <- expand(left)
      expanded_right <- expand(right)
      unit <- sum(left)  # our distance is mass-scaled; competitors per-unit
      calls <- solver_calls(
        dimension,
        left,
        right,
        expanded_left$coords,
        expanded_left$masses,
        expanded_right$coords,
        expanded_right$masses
      )
      ours_time <- measure(calls$ours, PLOT_CALLS)
      transport_time <- measure(calls$transport, PLOT_CALLS)
      t4_time <- measure(calls$t4, PLOT_CALLS)
      check_agreement(dimension, calls$ours(), unit, calls$transport(), calls$t4())
      rows[[length(rows) + 1]] <- list(
        n = size,
        points = length(expanded_left$masses),
        ours = ours_time,
        transport = transport_time,
        t4 = t4_time
      )
    }
    data[[as.character(dimension)]] <- rows
  }
  data
}

plot_svg <- function(dimension, rows, ylo, yhi) {
  x_ticks <- lapply(rows, function(row) list(as.numeric(row$n), as.character(row$n)))
  y_ticks <- decade_ticks(ylo, yhi)
  if (dimension == 1) {
    transport_name <- "transport 1D"
    cost_note <- "transport: index distance"
  } else {
    transport_name <- "transport N-D (Euclidean)"
    cost_note <- "transport: Euclidean cost"
  }
  series <- list(
    list(
      name = "Wasserstein (this binding)",
      color = SOLVER_COLORS[1],
      points = lapply(rows, function(row) c(row$n, row$ours))
    ),
    list(
      name = transport_name,
      color = SOLVER_COLORS[2],
      points = lapply(rows, function(row) c(row$n, row$transport))
    ),
    list(
      name = "T4transport",
      color = SOLVER_COLORS[3],
      points = lapply(rows, function(row) c(row$n, row$t4))
    )
  )
  svg_log_log_chart(
    title = sprintf("Solver time vs. histogram size — d=%d", dimension),
    subtitle = sprintf(
      "sparse supports, 10%% density (seed %d) · median of %d calls · %s · %s",
      SEED,
      PLOT_CALLS,
      cost_note,
      format(Sys.Date())
    ),
    x_label = "histogram size n (cells per axis, log scale)",
    y_label = "median solve time (s, log scale)",
    x_ticks = x_ticks,
    y_ticks = y_ticks,
    series = series
  )
}

main_plots <- function() {
  data <- sweep_comparison(PLOT_DIMS, PLOT_NS)

  times <- unlist(lapply(
    data,
    function(rows) unlist(lapply(rows, function(row) c(row$ours, row$transport, row$t4)))
  ))
  ylo <- 10^floor(log10(min(times)))
  yhi <- 10^ceiling(log10(max(times)))

  plots_dir <- file.path(SCRIPT_DIR, "plots")
  dir.create(plots_dir, showWarnings = FALSE)
  for (dimension in PLOT_DIMS) {
    path <- file.path(plots_dir, sprintf("d%d-solver-time-vs-n.svg", dimension))
    writeLines(plot_svg(dimension, data[[as.character(dimension)]], ylo, yhi), path)
    cat(sprintf("wrote %s\n", sub(paste0("^", REPO_ROOT, "/"), "", normalizePath(path))))
  }

  cat("\n| d | n | support pts/side | ours | transport | T4transport |\n")
  cat("| --- | --- | --- | --- | --- | --- |\n")
  for (dimension in PLOT_DIMS) {
    for (row in data[[as.character(dimension)]]) {
      cat(sprintf(
        "| %d | %d | %d | %s | %s | %s |\n",
        dimension,
        row$n,
        row$points,
        fmt_seconds(row$ours),
        fmt_seconds(row$transport),
        fmt_seconds(row$t4)
      ))
    }
  }
}

# Run as a script (not sourced by the tests) -> regenerate the plots.
script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(script) == 1 && basename(script) == "plots.R") main_plots()