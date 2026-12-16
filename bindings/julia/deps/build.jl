# Run by Pkg at package install (`Pkg.add`, `Pkg.build`): compiles the Rust
# cdylib and stages it where `Wasserstein.jl` loads it. The installed package
# directory may be read-only, so the library lives in the package's named
# Scratch space, which the module creates on load via `@get_scratch!`.
# This script mirrors that path by hand: Pkg runs build scripts in a process
# where an included module's package identity is not resolvable, so Scratch's
# macro would key the space under a zero uuid instead of this package's.
# Requires a Rust toolchain (cargo) on PATH.

const REPO_ROOT = normpath(joinpath(@__DIR__, "..", "..", ".."))
function pkg_uuid()
    for line in eachline(joinpath(@__DIR__, "..", "Project.toml"))
        startswith(line, "uuid = ") && return strip(line[8:end], '"')
    end
    error("Project.toml has no uuid")
end
const PKG_UUID = pkg_uuid()
const SCRATCH_DIR = joinpath(DEPOT_PATH[1], "scratchspaces", PKG_UUID, "wasserstein-ffi")

function libname()
    Sys.iswindows() && return "wasserstein_ffi.dll"
    Sys.isapple() && return "libwasserstein_ffi.dylib"
    return "libwasserstein_ffi.so"
end

mkpath(SCRATCH_DIR)
run(
    `cargo build --release -p wasserstein-ffi --manifest-path $(joinpath(REPO_ROOT, "Cargo.toml"))`,
)
cp(joinpath(REPO_ROOT, "target", "release", libname()), joinpath(SCRATCH_DIR, libname()); force=true)