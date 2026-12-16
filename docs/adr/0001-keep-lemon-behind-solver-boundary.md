# Keep LEMON behind a Solver boundary; defer the Rust port

The 2021 implementation binds LEMON's Network Simplex through a C++ shim
(`mcmf.cpp`), and `lib.rs` has promised a pure-Rust port since. During the
2026 modernization (workspace + multi-language bindings) we keep LEMON but
confine it behind a crate-internal `Solver` boundary, making the later port a
drop-in replacement instead of a prerequisite for the restructure.

## Considered Options

- Port to Rust now: adds algorithm risk to the restructure and delays every
  binding; the (d+1)-partite flow network is specialized enough that a
  purpose-built solver may beat a general Network Simplex port anyway.
- Keep LEMON with no boundary: the C++ dependency leaks into every binding's
  packaging and the future port gets harder as callers spread.

## Consequences

Consumer builds need a C++ toolchain until the port lands (cc/maturin handle
it). The i32 clamping in `graph.rs` and float support become Solver-boundary
concerns, not FFI concerns.