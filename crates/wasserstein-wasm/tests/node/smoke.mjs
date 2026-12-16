// Node smoke test for the wasserstein-wasm module: the 1D M2 regression
// and the error path. Build the module first (see the crate's docs):
//   cargo build -p wasserstein-wasm --target wasm32-unknown-unknown --release
//   wasm-bindgen --target nodejs --out-dir crates/wasserstein-wasm/dist \
//     target/wasm32-unknown-unknown/release/wasserstein_wasm.wasm
//   node crates/wasserstein-wasm/tests/node/smoke.mjs
import { createRequire } from "node:module";
import assert from "node:assert";

const require = createRequire(import.meta.url);
const { wasserstein } = require("../../dist/wasserstein_wasm.js");

const left = new Float64Array([2, 1, 0, 0, 3, 0, 4]);
const right = new Float64Array([0, 5, 3, 0, 2, 0, 0]);
const distance = wasserstein(left, right);
assert.ok(Math.abs(distance - 22) < 1e-9, `expected 22, got ${distance}`);

assert.throws(
  () => wasserstein(new Float64Array([1, 2]), new Float64Array([1, 2, 3])),
  /different shapes/,
);

console.log("node smoke ok");