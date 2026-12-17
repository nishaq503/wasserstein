//! Criterion scaling suite for the core crate (issue #20, umbrella #14).
//!
//! Times distance computation phase by phase — end-to-end `wasserstein()`,
//! graph construction, and the min-cost max-flow solve — across d = 1..5 at
//! the 2^20-cell budget (per-dim grids 1D 64→4096, 2D 16→256, 3D 8→64,
//! 4D 8→32, 5D 4→16) for uniform, sparse (10% nonzero), and point-mass
//! histograms. 1D deliberately runs past 256 to expose the dense n² edge
//! wall that motivates the deferred 1D fast path (`docs/future-works.md`).
//!
//! The `memory` group records peak RSS per grid size from an isolated child
//! process (`getrusage`), so the parent's allocator state never pollutes a
//! reading.
//!
//! Manual runs only (`cargo bench -p wasserstein`); no CI bench job.

use std::hint::black_box;
use std::time::Instant;

use criterion::Criterion;
use ndarray::{ArrayD, IxDyn};
use wasserstein::solver::{LemonSolver, Solver};
use wasserstein::wasserstein::{build_network, wasserstein};

/// Per-dimension grid-size sweep ranges `[lo, hi]`, indexed by d - 1.
const GRID_RANGES: [(usize, usize); 5] = [(64, 4096), (16, 256), (8, 64), (8, 32), (4, 16)];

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
fn sizes(d: usize) -> Vec<usize> {
    let (lo, hi) = GRID_RANGES[d - 1];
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

fn scaling_benches(crit: &mut Criterion) {
    for d in 1..=GRID_RANGES.len() {
        for n in sizes(d) {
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

fn memory_benches(crit: &mut Criterion) {
    for d in 1..=GRID_RANGES.len() {
        for n in sizes(d) {
            crit.bench_function(&format!("memory/d{d}/n{n}"), |b| {
                b.iter(|| black_box(child_peak_rss(d, n)));
            });
        }
    }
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

fn main() {
    if let Ok(spec) = std::env::var(CHILD_ENV) {
        child_main(&spec);
        return;
    }
    // Ten samples per benchmark: the largest solves run for seconds per
    // iteration, and the suite is a manual run, not a CI gate.
    let mut crit = Criterion::default().sample_size(10).configure_from_args();
    scaling_benches(&mut crit);
    memory_benches(&mut crit);
    crit.final_summary();
}
