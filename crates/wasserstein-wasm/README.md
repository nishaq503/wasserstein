# wasserstein (WebAssembly)

Computes the **Kantorovich–Wasserstein distance** between two **one-dimensional
histograms** (discretized distributions: nonnegative **masses** on a regular
grid), exactly, via **min-cost max-flow**. An **exact** solution, unlike
approximate (Sinkhorn-style) methods.

Built with
[wasm-bindgen](https://rustwasm.github.io/docs/wasm-bindgen/) over the
[`wasserstein`](https://crates.io/crates/wasserstein) Rust core. **1D only**:
higher-dimensional histograms are served by the bindings over the C ABI
(Julia, R, MATLAB, C/C++); the strategy is recorded in `docs/adr/0003` of the
repository.

## Install

```sh
npm install wasserstein
```

## Quickstart

```js
import { wasserstein } from "wasserstein";

// Two 1D histograms with equal total supply (10.0 each).
const left = new Float64Array([2, 1, 0, 0, 3, 0, 4]);
const right = new Float64Array([0, 5, 3, 0, 2, 0, 0]);

const distance = wasserstein(left, right); // 22, verified against an LP
```

Rejected problems (different lengths, unbalanced total **supply** and
**demand**) throw a JS `Error` carrying the core's message.

## Building from source

The core compiles its C++ solver, and clang ships no C++ sysroot for
`wasm32-unknown-unknown`, so the build needs
[wasi-sdk](https://github.com/WebAssembly/wasi-sdk) as the C++ compiler:

```sh
export CXX_wasm32_unknown_unknown=<wasi-sdk>/bin/clang++
cargo build -p wasserstein-wasm --target wasm32-unknown-unknown --release
wasm-bindgen --target nodejs --out-dir dist \
  target/wasm32-unknown-unknown/release/wasserstein_wasm.wasm
node tests/node/smoke.mjs  # run from crates/wasserstein-wasm
```

The core's build script fills the freestanding gaps itself (a `wasi/version.h`
shim, the default rune table, `-DNDEBUG`) and links wasi-sdk's `libc++abi`,
`libc++`, and `libunwind`.

## How it works

The binding wraps the two buffers as 1D `ndarray` views and calls the same
core as the Rust crate: it builds the bipartite (1D) instance of the
**(d+1)-partite graph** of
[Auricchio, Bassetti, Gualandi & Veneroni](https://arxiv.org/abs/1805.07416)
and solves its **min-cost max-flow** with LEMON Network Simplex.

## API reference

- `wasserstein(left: Float64Array, right: Float64Array) -> number`
- Throws `Error` on shape mismatch, unbalanced transport, or solver failure.

## License

MIT — see the repository [LICENSE](https://github.com/nishaq503/wasserstein/blob/main/LICENSE).
