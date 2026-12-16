# PyO3 for Python; shared C-ABI cdylib for all other languages

Julia, R, MATLAB, and C/C++ consumers can only call C ABIs, so
`wasserstein-ffi` exposes a cbindgen-generated C ABI (flat buffers plus shape
arrays, status-code errors, caller-owned memory, explicit free functions).
Python instead binds Rust directly via PyO3 + maturin, using PyO3's ndarray
feature for zero-copy numpy interop rather than marshalling through the C ABI.

## Considered Options

- One C-ABI cdylib for every language including Python: uniform, but numpy
  conversion becomes manual and Python ergonomics suffer.
- Native bindings per language with no shared ABI (PyO3, extendr for R): R and
  Julia still need the cdylib for MATLAB-style FFI anyway, and extendr would
  duplicate the boundary for one language.

## Consequences

Two binding surfaces to maintain. The C ABI becomes a versioned stability
contract, tested in CI alongside every consumer.