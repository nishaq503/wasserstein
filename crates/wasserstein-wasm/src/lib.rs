//! wasm-bindgen binding over the [`wasserstein`] core crate.
//!
//! [`wasserstein`] computes the Kantorovich–Wasserstein distance between two
//! one-dimensional histograms of floating-point masses. Higher-dimensional
//! histograms are served by the bindings over the C ABI; the binding
//! strategy is recorded in `docs/adr/0003-pyo3-for-python-cabi-for-rest.md`.
//!
//! # Building for wasm
//!
//! The core crate compiles its C++ solver with the `cc` crate, and clang
//! ships no C++ headers or runtime for `wasm32-unknown-unknown`. The build
//! therefore needs [wasi-sdk](https://github.com/WebAssembly/wasi-sdk) (or
//! any clang with a C++ sysroot) as the C++ compiler:
//!
//! ```sh
//! export CXX_wasm32_unknown_unknown=<wasi-sdk>/bin/clang++
//! cargo build -p wasserstein-wasm --target wasm32-unknown-unknown --release
//! wasm-bindgen --target nodejs --out-dir dist \
//!   target/wasm32-unknown-unknown/release/wasserstein_wasm.wasm
//! node tests/node/smoke.mjs # run from crates/wasserstein-wasm
//! ```
//!
//! The core's build script fills the freestanding gaps itself (a
//! `wasi/version.h` shim, the default rune table, `-DNDEBUG`) and links
//! wasi-sdk's `libc++abi`, `libc++`, and `libunwind`. The handful of C
//! symbols those archives reference but rustc does not provide are shimmed
//! at the bottom of this file.

use wasm_bindgen::prelude::*;
use wasserstein::wasserstein::wasserstein as core_distance;

/// Kantorovich–Wasserstein distance between two one-dimensional histograms.
///
/// `left` and `right` are flat buffers of histogram masses; they must have
/// the same length and the same total mass. The result is the optimal
/// transport cost under Manhattan ground distances.
///
/// # Errors
///
/// Throws a JS `Error` carrying the core's message when the problem is
/// rejected (shape mismatch, unbalanced transport) or the solver fails.
#[wasm_bindgen]
pub fn wasserstein(left: &[f64], right: &[f64]) -> Result<f64, JsValue> {
    let left = ndarray::ArrayView::from_shape(ndarray::IxDyn(&[left.len()]), left)
        .map_err(|error| JsValue::from_str(&error.to_string()))?;
    let right = ndarray::ArrayView::from_shape(ndarray::IxDyn(&[right.len()]), right)
        .map_err(|error| JsValue::from_str(&error.to_string()))?;
    core_distance(left, right).map_err(|error| js_sys::Error::new(&error.to_string()).into())
}

#[cfg(target_arch = "wasm32")]
mod c_shims {
    #![expect(
        unsafe_code,
        reason = "the C allocator shims for wasi-sdk's C++ runtime manipulate raw pointers"
    )]

    // ---------------------------------------------------------------------------
    // C symbols referenced by wasi-sdk's C++ runtime archives (libc++abi, libc++,
    // libunwind) that rustc's wasm32-unknown-unknown link does not provide. Only
    // C++ allocation and the error/terminate paths reach them. The allocator
    // shims forward to Rust's global allocator so C++ and Rust allocations share
    // one heap; each block carries a 16-byte header (total allocation size and
    // payload offset) so the single-argument C `free` can deallocate without
    // being told the size.
    // ---------------------------------------------------------------------------

    const HEADER: usize = 16;

    /// Allocates a `size`-byte block aligned to `align`, storing the 16-byte
    /// header behind the payload. Returns null when the allocation fails.
    ///
    /// # Safety
    ///
    /// The result must be released with [`c_free`].
    unsafe fn c_alloc(size: usize, align: usize) -> Option<*mut u8> {
        let align = align.max(8);
        let total = HEADER.checked_add(align - 1)?.checked_add(size)?;
        let layout = std::alloc::Layout::from_size_align(total, align).ok()?;
        // SAFETY: `layout` has a non-zero size and a valid alignment; the global
        // allocator returns null on failure.
        let raw = unsafe { std::alloc::alloc(layout) };
        if raw.is_null() {
            return None;
        }
        // The payload starts at the first `align`-aligned offset at least
        // HEADER bytes into the block.
        let offset = HEADER + (align - ((raw as usize + HEADER) % align)) % align;
        // SAFETY: the header and the payload both lie inside the block; the
        // block is `align`-aligned, so the u64 stores are aligned.
        unsafe {
            core::ptr::write(raw.cast::<u64>(), total as u64);
            core::ptr::write(raw.cast::<u64>().add(1), offset as u64);
            Some(raw.add(offset))
        }
    }

    /// # Safety
    ///
    /// `size` bytes with alignment 8; the block is released with [`c_free`].
    #[unsafe(export_name = "malloc")]
    extern "C" fn c_malloc(size: usize) -> *mut u8 {
        // SAFETY: alignment 8 satisfies the C malloc contract.
        unsafe { c_alloc(size, 8).unwrap_or_else(core::ptr::null_mut) }
    }

    /// # Safety
    ///
    /// `size` bytes with power-of-two `align`; the block is released with
    /// [`c_free`].
    #[unsafe(export_name = "aligned_alloc")]
    extern "C" fn c_aligned_alloc(size: usize, align: usize) -> *mut u8 {
        if !align.is_power_of_two() {
            return core::ptr::null_mut();
        }
        // SAFETY: c_alloc rounds small alignments up to the header size.
        unsafe { c_alloc(size, align).unwrap_or_else(core::ptr::null_mut) }
    }

    /// # Safety
    ///
    /// `ptr` must be null or a block from [`c_malloc`] or [`c_aligned_alloc`].
    #[unsafe(export_name = "free")]
    extern "C" fn c_free(ptr: *mut u8) {
        if ptr.is_null() {
            return;
        }
        // SAFETY: the header sits directly behind the payload, inside the
        // block; `raw .. raw + total` is exactly what c_alloc allocated, and
        // the global allocator's free ignores the recorded alignment.
        let (total, raw) = unsafe {
            let header = ptr.sub(HEADER);
            let total = core::ptr::read(header.cast::<u64>()) as usize;
            let offset = core::ptr::read(header.cast::<u64>().add(1)) as usize;
            (total, ptr.sub(offset))
        };
        if let Ok(layout) = std::alloc::Layout::from_size_align(total, 8) {
            unsafe { std::alloc::dealloc(raw, layout) };
        }
    }

    /// Terminates through Rust's abort machinery; only C++ terminate paths
    /// reach it.
    #[unsafe(export_name = "abort")]
    extern "C" fn c_abort() -> ! {
        std::process::abort()
    }

    /// A C `FILE*` slot; the value is null and nothing writes through it. The
    /// newtype provides the `Sync` a static requires.
    struct CFile(
        #[expect(dead_code, reason = "the slot is exported to C, never read in Rust")] *mut u8,
    );

    // SAFETY: the slot is never written after initialization.
    unsafe impl Sync for CFile {}

    /// A null `stderr`; nothing in this module writes to it.
    #[unsafe(export_name = "stderr")]
    static C_STDERR: CFile = CFile(core::ptr::null_mut());

    /// No-op `fwrite`; only terminate paths reference it.
    #[unsafe(export_name = "fwrite")]
    extern "C" fn c_fwrite(
        _ptr: *const u8,
        _size: usize,
        _count: usize,
        _stream: *mut u8,
    ) -> usize {
        0
    }

    /// No-op `vfprintf`; only terminate paths reference it.
    #[unsafe(export_name = "vfprintf")]
    extern "C" fn c_vfprintf(_stream: *mut u8, _fmt: *const i8, _args: *mut u8) -> i32 {
        0
    }

    /// No-op `fflush`; only terminate paths reference it.
    #[unsafe(export_name = "fflush")]
    extern "C" fn c_fflush(_stream: *mut u8) -> i32 {
        0
    }

    /// No-op `fprintf`; only terminate paths reference it.
    #[unsafe(export_name = "fprintf")]
    extern "C" fn c_fprintf(_stream: *mut u8, _fmt: *const i8, _args: *mut u8) -> i32 {
        0
    }

    /// No-op `fputc`; only terminate paths reference it.
    #[unsafe(export_name = "fputc")]
    extern "C" fn c_fputc(_ch: i32, _stream: *mut u8) -> i32 {
        0
    }

    /// Byte-wise C `strcmp`; libc++abi's typeinfo comparison uses it on the
    /// exception throw/catch path.
    ///
    /// # Safety
    ///
    /// Both pointers must be valid NUL-terminated strings.
    #[unsafe(export_name = "strcmp")]
    extern "C" fn c_strcmp(a: *const u8, b: *const u8) -> i32 {
        // SAFETY: the caller guarantees two NUL-terminated strings.
        unsafe {
            let mut i = 0usize;
            loop {
                let (x, y) = (*a.add(i), *b.add(i));
                if x != y {
                    return x as i32 - y as i32;
                }
                if x == 0 {
                    return 0;
                }
                i += 1;
            }
        }
    }

    /// `getenv` over an empty environment; only terminate paths reference it.
    #[unsafe(export_name = "getenv")]
    extern "C" fn c_getenv(_name: *const i8) -> *mut u8 {
        core::ptr::null_mut()
    }

    /// No-op `pthread_mutex_lock`; the module is single-threaded.
    #[unsafe(export_name = "pthread_mutex_lock")]
    extern "C" fn c_pthread_mutex_lock(_mutex: *mut u8) -> i32 {
        0
    }

    /// No-op `pthread_mutex_unlock`; the module is single-threaded.
    #[unsafe(export_name = "pthread_mutex_unlock")]
    extern "C" fn c_pthread_mutex_unlock(_mutex: *mut u8) -> i32 {
        0
    }
}
