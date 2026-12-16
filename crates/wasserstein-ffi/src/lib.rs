//! C ABI bindings for the [`wasserstein`](https://docs.rs/wasserstein) core crate.
//!
//! The public C interface — flat buffers plus shape arrays, status codes,
//! caller-owned memory, and explicit free functions — is generated with
//! cbindgen and lands in milestone M3. The binding strategy and its
//! alternatives are recorded in `docs/adr/0003-pyo3-for-python-cabi-for-rest.md`.
