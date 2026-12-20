//! Criterion scaling suite for the core crate (issue #20, umbrella #14).
//!
//! Times distance computation phase by phase — end-to-end `wasserstein()`,
//! graph construction, and the min-cost max-flow solve — across d = 1..5 for
//! uniform, sparse (10% nonzero), and point-mass histograms.
//!
//! The swept grid sizes (powers of two within per-dimension ranges) and the
//! statistical settings come from a benchmark profile, selected with
//! `WASSERSTEIN_BENCH_PROFILE` (`quick` or `full`, default `full`):
//!
//! - `full`: 1D 64→4096, 2D 16→256, 3D 8→64, 4D 8→32, 5D 4→16, ten samples
//!   per benchmark. 1D deliberately runs past 256 to expose the dense n²
//!   edge wall that motivates the deferred 1D fast path
//!   (`docs/future-works.md`); each dimension's high end reaches the Network
//!   Simplex degeneration cliff (~30–80× jump per iteration over the next
//!   smaller size).
//! - `quick`: drops each dimension's cliff size — 1D unchanged, 2D 16→128,
//!   3D 8→32, 4D 8→16, 5D 4→8 — and stops each benchmark at significance
//!   (criterion quick mode), for fast feedback during development.
//!
//! The profile is read from the environment or the repository-root `.env`
//! file (gitignored; see `.env.example`); environment variables take
//! precedence, and an unrecognized value is a hard error. The same
//! convention applies to every benchmark surface in this repository.
//!
//! The `memory` group records peak RSS per grid size from an isolated child
//! process (`getrusage`), so the parent's allocator state never pollutes a
//! reading.
//!
//! Manual runs only (`cargo bench -p wasserstein`); no CI bench job.

use std::hint::black_box;
use std::path::Path;
use std::process::ExitCode;
use std::time::Instant;

use criterion::Criterion;
use ndarray::{ArrayD, IxDyn};
use wasserstein::solver::{LemonSolver, Solver};
use wasserstein::wasserstein::{build_network, wasserstein};

/// Per-dimension grid-size sweep ranges `[lo, hi]`, indexed by d - 1.
type GridRanges = [(usize, usize); 5];

/// A benchmark profile: the grid-size sweep and the criterion statistics.
#[derive(Debug, Copy, Clone)]
struct Profile {
    /// Per-dimension grid-size sweep ranges, indexed by d - 1.
    grid_ranges: GridRanges,
    /// Stop each benchmark once criterion's significance level is reached.
    quick_mode: bool,
}

/// Known profiles, keyed by their `WASSERSTEIN_BENCH_PROFILE` value.
/// Adding a profile is adding one row here.
const PROFILES: [(&str, Profile); 2] = [
    (
        "full",
        Profile {
            grid_ranges: [(64, 4096), (16, 256), (8, 64), (8, 32), (4, 16)],
            quick_mode: false,
        },
    ),
    (
        "quick",
        Profile {
            // Each dimension stops one power of two below its full-sweep high
            // end: the high end is the Network Simplex degeneration cliff
            // (~30–80× jump per iteration; see docs/benchmarks.md).
            grid_ranges: [(64, 4096), (16, 128), (8, 32), (8, 16), (4, 8)],
            quick_mode: true,
        },
    ),
];

/// Environment variable selecting the benchmark profile (`quick` or `full`).
const PROFILE_ENV: &str = "WASSERSTEIN_BENCH_PROFILE";

/// Environment variable selecting child mode: `"<d>,<n>"`.
const CHILD_ENV: &str = "WASSERSTEIN_BENCH_CHILD";

/// Prefix of the child's peak-RSS report line on stdout.
const RSS_PREFIX: &str = "peak_rss_bytes=";

/// Mass patterns swept over every grid size.
#[derive(Debug, Copy, Clone)]
enum Pattern {
    /// Every cell carries mass 1.
    Uniform,
    /// ~10% of cells carry mass 10 (deterministic pseudo-random set).
    Sparse,
    /// A single unit of mass moved corner to corner.
    PointMass,
}

impl Pattern {
    /// Short slug used in benchmark ids.
    const fn slug(self) -> &'static str {
        match self {
            Self::Uniform => "uniform",
            Self::Sparse => "sparse",
            Self::PointMass => "point-mass",
        }
    }
}

/// Grid sizes for dimension `d`: powers of two within its sweep range.
fn sizes(d: usize, grid_ranges: GridRanges) -> Vec<usize> {
    let (lo, hi) = grid_ranges[d - 1];
    (lo..=hi).filter(|n| n.is_power_of_two()).collect()
}

/// Two balanced histograms over an n^d grid plus their total supply.
fn problem(dims: &[usize], pattern: Pattern) -> (ArrayD<f64>, ArrayD<f64>, f64) {
    let num_cells: usize = dims.iter().product();
    let mut left = ArrayD::from_elem(IxDyn(dims), 0.0);
    let mut right = ArrayD::from_elem(IxDyn(dims), 0.0);
    match pattern {
        Pattern::Uniform => {
            left.fill(1.0);
            right.fill(1.0);
        }
        Pattern::Sparse => {
            // Deterministic xorshift64; the same cells are nonzero in both
            // histograms, so supply and demand match exactly.
            let mut rng = 0x5EED_CAFE_F00D_BEEF_u64;
            for (cell, other) in left.iter_mut().zip(right.iter_mut()) {
                rng ^= rng << 13;
                rng ^= rng >> 7;
                rng ^= rng << 17;
                if rng % 10 == 0 {
                    *cell = 10.0;
                    *other = 10.0;
                }
            }
        }
        Pattern::PointMass => {
            for (index, (cell, other)) in left.iter_mut().zip(right.iter_mut()).enumerate() {
                if index == 0 {
                    *cell = 1.0;
                }
                if index == num_cells - 1 {
                    *other = 1.0;
                }
            }
        }
    }
    let total_supply = left.iter().sum();
    (left, right, total_supply)
}

fn scaling_benches(crit: &mut Criterion, grid_ranges: GridRanges) {
    for d in 1..=grid_ranges.len() {
        for n in sizes(d, grid_ranges) {
            for pattern in [Pattern::Uniform, Pattern::Sparse, Pattern::PointMass] {
                let histograms = problem(&vec![n; d], pattern);
                let total_supply = histograms.2;

                let id = format!("e2e/d{d}/n{n}/{}", pattern.slug());
                let (left, right, _) = histograms.clone();
                crit.bench_function(&id, move |b| {
                    b.iter(|| {
                        let _ = black_box(wasserstein(left.view(), right.view()));
                    });
                });

                let id = format!("construction/d{d}/n{n}/{}", pattern.slug());
                let (left, right, _) = histograms.clone();
                crit.bench_function(&id, move |b| {
                    b.iter(|| black_box(build_network(&left.view(), &right.view(), total_supply)));
                });

                // The solve bench rebuilds the graph once per sample batch so
                // the whole sweep never holds more than one graph at a time;
                // construction time stays outside the measured region.
                let id = format!("solve/d{d}/n{n}/{}", pattern.slug());
                let (left, right, _) = histograms;
                crit.bench_function(&id, move |b| {
                    b.iter_custom(|iters| {
                        let mut graph = build_network(&left.view(), &right.view(), total_supply);
                        let start = Instant::now();
                        for _ in 0..iters {
                            let _ = black_box(LemonSolver.solve(&mut graph));
                        }
                        start.elapsed()
                    });
                });
            }
        }
    }
}

fn memory_benches(crit: &mut Criterion, grid_ranges: GridRanges) {
    for d in 1..=grid_ranges.len() {
        for n in sizes(d, grid_ranges) {
            crit.bench_function(&format!("memory/d{d}/n{n}"), |b| {
                b.iter(|| black_box(child_peak_rss(d, n)));
            });
        }
    }
}

/// Loads the repository-root `.env` into the environment when present.
///
/// Shell exports take precedence: dotenvy never overwrites an already-set
/// variable. A missing file is normal (fresh clones, CI); a file that fails
/// to parse is reported and skipped.
fn load_dotenv() {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../.env");
    if !Path::new(path).exists() {
        return;
    }
    if let Err(err) = dotenvy::from_path(path) {
        #[expect(
            clippy::print_stderr,
            reason = "stderr is the only channel a manual bench run has"
        )]
        {
            eprintln!("bench: could not load {path}: {err}");
        }
    }
}

/// The profile named by `WASSERSTEIN_BENCH_PROFILE`, defaulting to `full`.
///
/// An unrecognized name is fatal: a typo silently running the wrong sweep is
/// worse than a failed run.
fn selected_profile() -> Result<&'static Profile, String> {
    let name = std::env::var(PROFILE_ENV).unwrap_or_else(|_| "full".to_owned());
    for (profile_name, profile) in &PROFILES {
        if name == *profile_name {
            return Ok(profile);
        }
    }
    let known: Vec<&str> = PROFILES
        .iter()
        .map(|(profile_name, _)| *profile_name)
        .collect();
    Err(format!(
        "unknown {PROFILE_ENV} value {name:?}; expected one of: {}",
        known.join(", ")
    ))
}

/// Prints `why` to stderr and builds the exit status for a failed run.
fn failed(why: &str) -> ExitCode {
    #[expect(
        clippy::print_stderr,
        reason = "stderr is the only channel a manual bench run has"
    )]
    {
        eprintln!("bench: {why}");
    }
    ExitCode::from(2)
}

/// Peak RSS (bytes) of an isolated child process that builds and solves the
/// uniform histogram for grid size `n` in dimension `d`.
fn child_peak_rss(d: usize, n: usize) -> u64 {
    let Ok(exe) = std::env::current_exe() else {
        return report(0, "no current executable");
    };
    let Ok(output) = std::process::Command::new(exe)
        .env(CHILD_ENV, format!("{d},{n}"))
        .output()
    else {
        return report(0, "child process failed to spawn");
    };
    let stdout = String::from_utf8_lossy(&output.stdout);
    stdout
        .lines()
        .find_map(|line| line.strip_prefix(RSS_PREFIX))
        .and_then(|value| value.parse().ok())
        .unwrap_or_else(|| report(0, "child reported no RSS reading"))
}

/// Warns about a failed memory measurement and returns its placeholder value.
fn report(rss: u64, why: &str) -> u64 {
    #[expect(
        clippy::print_stderr,
        reason = "stderr is the only channel a manual bench run has"
    )]
    {
        eprintln!("memory bench: {why}; recording {rss}");
    }
    rss
}

/// Child mode: build and solve one uniform histogram, report peak RSS.
fn child_main(spec: &str) {
    let Some((d, n)) = spec.split_once(',') else {
        return;
    };
    let (Ok(d), Ok(n)) = (d.parse::<usize>(), n.parse::<usize>()) else {
        return;
    };
    let (left, right, total_supply) = problem(&vec![n; d], Pattern::Uniform);
    let mut graph = build_network(&left.view(), &right.view(), total_supply);
    let _ = LemonSolver.solve(&mut graph);

    let mut usage;
    // SAFETY: `usage` is a valid `rusage` out parameter; both calls only
    // write to it. Zero-initialization stands in for the partial fill
    // `getrusage` performs.
    #[expect(unsafe_code, reason = "getrusage is the only peak-RSS source in std")]
    unsafe {
        usage = std::mem::zeroed();
        libc::getrusage(libc::RUSAGE_SELF, std::ptr::addr_of_mut!(usage));
    }
    // macOS reports ru_maxrss in bytes; Linux and friends in kilobytes.
    let rss = if cfg!(target_os = "macos") {
        usage.ru_maxrss
    } else {
        usage.ru_maxrss * 1024
    };
    #[expect(
        clippy::print_stdout,
        reason = "stdout is the child-to-parent RSS channel"
    )]
    {
        println!("{RSS_PREFIX}{rss}");
    }
}

fn main() -> ExitCode {
    if let Ok(spec) = std::env::var(CHILD_ENV) {
        child_main(&spec);
        return ExitCode::SUCCESS;
    }
    load_dotenv();
    let profile = match selected_profile() {
        Ok(profile) => profile,
        Err(why) => return failed(&why),
    };
    // Criterion exposes quick mode only through its own CLI flag, so the
    // quick profile re-execs once with `--quick` appended; the guard stops
    // the child from looping.
    if profile.quick_mode && !std::env::args_os().any(|arg| arg == "--quick") {
        let status = std::env::current_exe().map(|exe| {
            std::process::Command::new(exe)
                .args(std::env::args_os().skip(1))
                .arg("--quick")
                .status()
        });
        return match status {
            Ok(Ok(status)) => ExitCode::from(u8::try_from(status.code().unwrap_or(1)).unwrap_or(1)),
            Ok(Err(err)) => failed(&format!("cannot re-exec the bench with --quick: {err}")),
            Err(err) => failed(&format!("cannot locate the bench executable: {err}")),
        };
    }
    // Ten samples per benchmark: the largest solves run for seconds per
    // iteration, and the suite is a manual run, not a CI gate. The quick
    // profile's criterion run ignores the sample size (quick mode).
    let mut crit = Criterion::default().sample_size(10).configure_from_args();
    scaling_benches(&mut crit, profile.grid_ranges);
    memory_benches(&mut crit, profile.grid_ranges);
    crit.final_summary();
    ExitCode::SUCCESS
}
