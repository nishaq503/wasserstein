# Run by Pkg at package install (`Pkg.build`, and `Pkg.test` builds first):
# compiles the Rust cdylib and stages it in `bindings/julia/lib` so that
# `Wasserstein.jl` can dlopen it without a loader search path.
# Requires a Rust toolchain (cargo) on PATH.

const REPO_ROOT = normpath(joinpath(@__DIR__, "..", "..", ".."))
const LIBDIR = joinpath(@__DIR__, "..", "lib")

function libname()
    Sys.iswindows() && return "wasserstein_ffi.dll"
    Sys.isapple() && return "libwasserstein_ffi.dylib"
    return "libwasserstein_ffi.so"
end

mkpath(LIBDIR)
run(`cargo build --release -p wasserstein-ffi --manifest-path $(joinpath(REPO_ROOT, "Cargo.toml"))`)
cp(joinpath(REPO_ROOT, "target", "release", libname()), joinpath(LIBDIR, libname()); force=true)