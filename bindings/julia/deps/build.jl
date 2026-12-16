# Run by Pkg at package install (`Pkg.add`, `Pkg.build`): compiles the Rust
# cdylib and stages it where `Wasserstein.jl` loads it.
#
# Two modes:
#
# 1. In-repo (development checkout): when the cargo workspace root sits three
#    levels up, build `-p wasserstein-ffi` from it.
#
# 2. Standalone (General Registry install): the package directory lives in
#    `~/.julia/packages/Wasserstein/<hash>/`, where the Rust sources are not
#    present. Instead, generate a small wrapper cargo project that depends on
#    `wasserstein-ffi` from the repository's git at a pinned revision, and
#    build that. Cargo builds dependency crates as rlibs only (a dependency's
#    cdylib is not emitted), so the wrapper crate's own cdylib re-exports the
#    FFI's C symbols. The wrapper project lives at a stable path in the depot
#    so cargo's incremental cache survives rebuilds.
#
# Requires a Rust toolchain (cargo) on PATH; standalone mode additionally
# needs network access (a git checkout plus crates.io dependencies).

const REPO_ROOT = normpath(joinpath(@__DIR__, "..", "..", ".."))

# Pinned revision of the repository that supplies the Rust sources in
# standalone mode. Bump it when releasing a new FFI version.
const FFI_GIT_URL = "https://github.com/nishaq503/wasserstein.git"
const FFI_GIT_REV = "976cbc0e8f271b82dcabf49a10490c124d8e38cc"

# The wrapper crate's name; its cdylib is copied to the library name the
# module expects (see `libname` below).
const WRAPPER_CRATE = "wasserstein-loader"

function pkg_uuid()
    for line in eachline(joinpath(@__DIR__, "..", "Project.toml"))
        startswith(line, "uuid = ") && return strip(line[8:end], '"')
    end
    error("Project.toml has no uuid")
end
const PKG_UUID = pkg_uuid()
const SCRATCH_ROOT = joinpath(DEPOT_PATH[1], "scratchspaces", PKG_UUID)
# The installed package directory may be read-only, so the cdylib staged here
# lives in the package's named Scratch space (created on load by the module's
# `@get_scratch!`). Pkg runs build scripts in a process where an included
# module's package identity is not resolvable, so this script mirrors that
# path by hand: Scratch's macro would key the space under a zero uuid instead
# of this package's.
const SCRATCH_DIR = joinpath(SCRATCH_ROOT, "wasserstein-ffi")
const CARGO_DIR = joinpath(SCRATCH_ROOT, "cargo-build")

function libname()
    Sys.iswindows() && return "wasserstein_ffi.dll"
    Sys.isapple() && return "libwasserstein_ffi.dylib"
    return "libwasserstein_ffi.so"
end

mkpath(SCRATCH_DIR)

if isfile(joinpath(REPO_ROOT, "Cargo.toml"))
    # Mode 1: development checkout — build straight from the cargo workspace.
    run(
        `cargo build --release -p wasserstein-ffi --manifest-path $(joinpath(REPO_ROOT, "Cargo.toml"))`,
    )
    artifact = joinpath(REPO_ROOT, "target", "release", libname())
else
    # Mode 2: standalone registry install — generate the wrapper project.
    mkpath(joinpath(CARGO_DIR, "src"))
    write(
        joinpath(CARGO_DIR, "Cargo.toml"),
        """
        [package]
        name = "$WRAPPER_CRATE"
        version = "0.1.0"
        edition = "2021"
        publish = false

        [lib]
        # The wrapper exists so that cargo emits a cdylib; see the header of
        # this build script for why a dependency's cdylib is not enough.
        crate-type = ["cdylib"]

        [dependencies]
        wasserstein-ffi = { git = "$FFI_GIT_URL", rev = "$FFI_GIT_REV", package = "wasserstein-ffi" }
        """,
    )
    write(
        joinpath(CARGO_DIR, "src", "lib.rs"),
        """
        //! Julia loader wrapper for the Wasserstein FFI.
        //!
        //! Cargo builds `wasserstein-ffi` as an rlib when it is a dependency,
        //! and a dependency's cdylib is not emitted. This crate's own cdylib
        //! re-exports the FFI's C symbols; the probe below references every
        //! exported entry point so the linker keeps all of them.

        pub use wasserstein_ffi;

        /// Not part of the ABI Julia uses; its only job is to force the linker
        /// to retain every exported FFI symbol in this cdylib. A one-cell
        /// histogram against itself is a valid, trivially balanced problem.
        #[no_mangle]
        pub extern "C" fn wasserstein_loader_probe() -> u32 {
            let buf = [0.0f64; 1];
            let shape = [1i32; 1];
            let mut out = 0.0f64;
            let status = unsafe {
                wasserstein_ffi::wasserstein_distance(
                    buf.as_ptr(),
                    shape.as_ptr(),
                    1,
                    buf.as_ptr(),
                    shape.as_ptr(),
                    1,
                    &mut out,
                )
            };
            let message = wasserstein_ffi::wasserstein_last_error_message();
            unsafe { wasserstein_ffi::wasserstein_free_string(message) };
            status as u32
        }
        """,
    )
    run(`cargo build --release --manifest-path $(joinpath(CARGO_DIR, "Cargo.toml"))`)
    artifact =
        joinpath(CARGO_DIR, "target", "release", replace(libname(), "wasserstein_ffi" => "wasserstein_loader"))
end

cp(artifact, joinpath(SCRATCH_DIR, libname()); force=true)
