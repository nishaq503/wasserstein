# Distribute the native library as a JLL

The first `Wasserstein.jl` registration (JuliaRegistries/General#181001) was
blocked because `deps/build.jl` compiled the `wasserstein-ffi` cdylib at
install time: a registry install needed a Rust toolchain, a C++ compiler and
network access on the user's machine, and the revision it pinned (`976cbc0`,
ffi 0.1.0) was not the code in the registered tree (ffi 0.1.1). We build the
cdylib once in Yggdrasil with BinaryBuilder (`W/wasserstein_ffi`, pinned to
the registered repository commit) and ship it as `wasserstein_ffi_jll`. The
JLL uuid is deterministic (`jll_specific_uuid5`, verified against `iroh_jll`),
so `Wasserstein.jl` can declare the dependency before the JLL is registered.

## Considered Options

- Keep compiling at install time (`deps/build.jl`, the M5 design): rejected by
  the registry review; every user needs cargo and a C++ compiler, and the
  pinned revision can drift from the registered tree.
- A manual JLL (hand-registered in General without a Yggdrasil recipe):
  General is moving away from manual JLLs, and nothing would rebuild the
  binaries when the FFI changes.

## Consequences

- The Julia binding no longer touches the Rust toolchain; `deps/build.jl` and
  its Scratch staging are gone, and the CI Julia jobs no longer install Rust.
- Every `wasserstein-ffi` release needs a Yggdrasil recipe update (the JLL
  version tracks the crate version) before `Wasserstein.jl` can be
  re-registered; Windows stays excluded until a build is verified there, and
  `is_available()` gates use on the remaining platforms.