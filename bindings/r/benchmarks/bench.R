# Benchmark harness for the wasserstein R binding (issue #23, umbrella #14).
#
# Measures two things, in the shape of the Python and Julia harnesses:
#
# - Binding overhead: the steady-state per-call time of
#   Wasserstein::wasserstein() on uniform histograms, plus a *scalar-floor*
#   probe — a single-cell histogram short-circuits inside the core (zero
#   ground cost, no solve), so it isolates the binding's fixed per-call cost
#   (vector coercion, .Call dispatch, argument validation). The overhead
#   against the core is derived from the end-to-end medians recorded in
#   docs/benchmarks.md (issue #20; same core through the same C ABI).
# - Exact-solver comparison on identical inputs: histograms expanded to
#   mass-weighted supports at sizes the competitors can handle. Sparse mass
#   pattern: 10% of grid cells carry integer masses (1-10), both sides share
#   the support and the right side permutes the left's masses within it, so
#   both totals are exactly equal. Fixed seed 21 (R's own RNG stream).
#
# Competitors (per-unit-mass values; ours is mass-scaled, unit = total mass):
# - transport::wasserstein1d / transport::wasserstein on wpp() measures.
#   1D: exact, index distance — matches ours per unit. N-D: Euclidean ground
#   cost, so its values are lower bounds for d >= 2, not the same problem.
# - T4transport::wasserstein / wassersteinD. 1D and N-D (explicit cost
#   matrix): exact Manhattan — matches ours per unit at every dimension.
#
# Run from bindings/r:
#
#   Rscript benchmarks/bench.R                       # full profile
#   WASSERSTEIN_BENCH_PROFILE=quick Rscript benchmarks/bench.R
#
# The profile convention matches the Python/Julia harnesses: the
# WASSERSTEIN_BENCH_PROFILE environment variable, else the repository-root
# .env, else full.

SCRIPT_DIR <-
  dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)))
REPO_ROOT <- normalizePath(file.path(SCRIPT_DIR, "..", "..", ".."))

#: Fraction of grid cells carrying mass in the comparison histograms.
DENSITY <- 0.1

#: Fixed generator seed: comparison inputs are reproducible across runs.
SEED <- 21

#: Core end-to-end medians for uniform histograms, recorded from the
#: issue #20 full-profile criterion run (docs/benchmarks.md). Same core
#: through the same C ABI as the R binding — update together with that table.
core_e2e <- function(dimension, size) {
  table <- list(
    list(1, 64, "82.0 µs", 82.0e-6),
    list(1, 4096, "2.14 s", 2.14),
    list(2, 16, "705 µs", 705e-6),
    list(2, 128, "587 ms", 587e-3)
  )
  hit <- Filter(
    function(row) identical(row[[1]], dimension) && identical(row[[2]], size),
    table
  )
  if (length(hit) == 0) NULL else hit[[1]]
}

#: Per-profile measurement plans. Overhead sizes are uniform histograms;
#: comparison sizes are grid sizes whose sparse expansion lands at sizes
#: the competitors can handle (recorded per run in docs/benchmarks.md).
PROFILES <- list(
  quick = list(
    overhead = list(c(1, 64), c(2, 16)),
    overhead_calls = 3,
    compare = list(c(1, 1024), c(2, 32), c(3, 10)),
    compare_calls = 2
  ),
  full = list(
    overhead = list(c(1, 64), c(1, 4096), c(2, 16), c(2, 128)),
    overhead_calls = 5,
    compare = list(c(1, 4096), c(2, 64), c(3, 16)),
    compare_calls = 3
  )
)

read_profile <- function() {
  value <- Sys.getenv("WASSERSTEIN_BENCH_PROFILE", unset = NA)
  if (is.na(value)) {
    env_file <- file.path(REPO_ROOT, ".env")
    if (file.exists(env_file)) {
      hit <- grep("^\\s*WASSERSTEIN_BENCH_PROFILE\\s*=", readLines(env_file), value = TRUE)
      if (length(hit) > 0) value <- trimws(sub("^[^=]*=", "", hit[[1]]))
    }
  }
  if (is.na(value)) return("full")
  if (!value %in% names(PROFILES)) {
    stop(sprintf("unrecognized WASSERSTEIN_BENCH_PROFILE=%s (expected quick or full)", value))
  }
  value
}

measure <- function(fn, calls) {
  # Sys.time() is the only microsecond-resolution clock in base R on this
  # platform (proc.time() is ~1 ms), so calibrate its own call overhead
  # (the closing timestamp's cost, ~1 us) out of every measurement.
  clock <- median(vapply(seq_len(20), function(i) {
    a <- Sys.time()
    as.numeric(difftime(Sys.time(), a, units = "secs"))
  }, numeric(1)))
  fn()
  times <- numeric(calls)
  for (i in seq_len(calls)) {
    start <- Sys.time()
    fn()
    times[i] <- as.numeric(difftime(Sys.time(), start, units = "secs")) - clock
  }
  median(times)
}

uniform_histogram <- function(dimension, size) array(1, dim = rep(size, dimension))

sparse_pair <- function(dimension, size, seed) {
  set.seed(seed)
  shape <- rep(size, dimension)
  support <- array(runif(prod(shape)) < DENSITY, dim = shape)
  masses <- as.double(sample(10, sum(support), replace = TRUE))
  left <- array(0, dim = shape)
  left[support] <- masses
  right <- array(0, dim = shape)
  right[support] <- sample(masses)
  list(left, right)
}

expand <- function(histogram) {
  indices <- which(histogram != 0)
  list(
    coords = arrayInd(indices, dim(histogram)),
    masses = as.double(histogram[indices])
  )
}

manhattan_cost <- function(coords_left, coords_right) {
  t(vapply(seq_len(nrow(coords_left)), function(i) {
    rowSums(abs(coords_right - rep_each(coords_left[i, ], nrow(coords_right))))
  }, numeric(nrow(coords_right))))
}

rep_each <- function(row, n) matrix(row, nrow = n, ncol = length(row), byrow = TRUE)

fmt_seconds <- function(seconds) {
  if (seconds < 1e-3) return(sprintf("%.1f µs", seconds * 1e6))
  if (seconds < 1) return(sprintf("%.1f ms", seconds * 1e3))
  sprintf("%.2f s", seconds)
}

fmt_value <- function(value) sprintf("%.6g", value)

environment_block <- function() {
  cpu <- ""
  if (Sys.info()[["sysname"]] == "Darwin") {
    cpu <- paste(
      system2("sysctl", c("-n", "machdep.cpu.brand_string"), stdout = TRUE),
      collapse = " "
    )
  }
  if (!nzchar(cpu)) cpu <- Sys.info()[["machine"]]
  rows <- list(
    list("Date", format(Sys.Date())),
    list("Host", paste(Sys.info()[c("sysname", "release", "machine")], collapse = " ")),
    list("CPU", cpu),
    list("R", R.version.string),
    list("Wasserstein", as.character(packageVersion("Wasserstein"))),
    list("transport", as.character(packageVersion("transport"))),
    list("T4transport", as.character(packageVersion("T4transport")))
  )
  paste0(
    "| ", vapply(rows, function(row) paste(row[[1]], row[[2]], sep = " | "), character(1)),
    " |",
    collapse = "\n"
  )
}

# The three solvers as zero-argument closures on one prepared input.
solver_calls <- function(dimension, left, right, coords_left, mass_left, coords_right,
                         mass_right) {
  unit <- sum(left)
  weight_left <- mass_left / unit
  weight_right <- mass_right / unit
  if (dimension == 1) {
    x <- coords_left[, 1]
    y <- coords_right[, 1]
    transport_fn <- function() {
      transport::wasserstein1d(x, y, p = 1, wa = weight_left, wb = weight_right)
    }
    t4_fn <- function() {
      T4transport::wasserstein(x, y, p = 1, wx = weight_left, wy = weight_right)$distance
    }
  } else {
    a <- transport::wpp(coords_left, mass_left)
    b <- transport::wpp(coords_right, mass_right)
    transport_fn <- function() transport::wasserstein(a, b, p = 1)
    cost <- manhattan_cost(coords_left, coords_right)
    t4_fn <- function() {
      T4transport::wassersteinD(cost, p = 1, wx = weight_left, wy = weight_right)$distance
    }
  }
  list(
    ours = function() Wasserstein::wasserstein(left, right),
    transport = transport_fn,
    t4 = t4_fn
  )
}

# The agreement asserts: ours per unit mass against each competitor.
check_agreement <- function(dimension, ours_value, unit, transport_value, t4_value) {
  per_unit <- ours_value / unit
  if (dimension == 1) {
    stopifnot(abs(per_unit - transport_value) <= 1e-9 * max(1, abs(transport_value)))
  } else {
    # Euclidean ground cost is a lower bound on the Manhattan optimum.
    stopifnot(per_unit >= transport_value - 1e-9)
  }
  stopifnot(abs(per_unit - t4_value) <= 1e-6 * max(1, abs(t4_value)))
}

bench_overhead <- function(plan) {
  # The scalar floor: a single-cell histogram short-circuits inside the
  # core, so this is the binding's fixed per-call cost with no solve.
  scalar <- c(5)
  floor_seconds <-
    measure(function() Wasserstein::wasserstein(scalar, scalar), plan$overhead_calls * 40)
  lines <- c(
    sprintf(
      "Fixed per-call binding cost (scalar floor, median of %d): %s",
      plan$overhead_calls * 40,
      fmt_seconds(floor_seconds)
    ),
    "",
    "| d | n | cells | binding (median) | core e2e (recorded) | overhead |",
    "| --- | --- | --- | --- | --- | --- |"
  )
  for (row in plan$overhead) {
    dimension <- row[[1]]
    size <- row[[2]]
    histogram <- uniform_histogram(dimension, size)
    seconds <-
      measure(function() Wasserstein::wasserstein(histogram, histogram), plan$overhead_calls)
    core <- core_e2e(dimension, size)
    core_text <- if (is.null(core)) "not recorded" else sprintf("%s (#20)", core[[3]])
    overhead <- if (is.null(core)) "n/a" else fmt_seconds(seconds - core[[4]])
    lines <- c(
      lines,
      sprintf(
        "| %d | %d | %d | %s | %s | %s |",
        dimension,
        size,
        size^dimension,
        fmt_seconds(seconds),
        core_text,
        overhead
      )
    )
  }
  lines
}

bench_comparison <- function(plan) {
  lines <- c(
    "| d | n | support pts/side | ours | transport | T4transport |",
    "| --- | --- | --- | --- | --- | --- |"
  )
  for (row in plan$compare) {
    dimension <- row[[1]]
    size <- row[[2]]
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
    ours_time <- measure(calls$ours, plan$compare_calls)
    transport_time <- measure(calls$transport, plan$compare_calls)
    t4_time <- measure(calls$t4, plan$compare_calls)
    check_agreement(
      dimension,
      calls$ours(),
      unit,
      calls$transport(),
      calls$t4()
    )
    lines <- c(
      lines,
      sprintf(
        "| %d | %d | %d | %s / %s | %s / %s | %s / %s |",
        dimension,
        size,
        length(expanded_left$masses),
        fmt_value(calls$ours()),
        fmt_seconds(ours_time),
        fmt_value(calls$transport()),
        fmt_seconds(transport_time),
        fmt_value(calls$t4()),
        fmt_seconds(t4_time)
      )
    )
  }
  lines
}

main <- function() {
  profile <- read_profile()
  plan <- PROFILES[[profile]]
  cat(sprintf("<!-- wasserstein-r benchmarks, profile `%s`, %s -->\n\n", profile, format(Sys.Date())))
  cat("## Environment\n\n| Item | Value |\n| --- | --- |\n")
  cat(environment_block(), "\n\n")
  cat("## Binding overhead (uniform histograms)\n\n")
  cat(paste(bench_overhead(plan), collapse = "\n"), "\n\n")
  cat("## Exact-solver comparison (sparse histograms, expanded to mass-weighted supports)\n\n")
  cat(paste(bench_comparison(plan), collapse = "\n"), "\n")
}

# Run as a script (not sourced by plots.R or the tests) -> execute the sweep.
script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(script) == 1 && basename(script) == "bench.R") main()