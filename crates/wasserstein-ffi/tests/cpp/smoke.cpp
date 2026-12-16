/* C++ smoke test for the header-only wrapper: the 1D regression through
 * `wasserstein::distance`, and the exception path carrying the ABI message
 * and status code.
 *
 * Build and run from the repository root after building the cdylib:
 *   cargo build -p wasserstein-ffi --release
 *   c++ -std=c++17 -Wall -Werror -Icrates/wasserstein-ffi/include \
 *       crates/wasserstein-ffi/tests/cpp/smoke.cpp \
 *       -Ltarget/release -lwasserstein_ffi \
 *       -Wl,-rpath,"$PWD/target/release" -o /tmp/ffi_smoke_cpp
 *   /tmp/ffi_smoke_cpp
 */

#include "wasserstein.hpp"

#include <cmath>
#include <cstdio>
#include <string>

int main() {
    // 1D regression through the wrapper: distance 22.
    const wasserstein::histogram left{{7}, {2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0}};
    const wasserstein::histogram right{{7}, {0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0}};
    const double distance = wasserstein::distance(left, right);
    if (std::fabs(distance - 22.0) >= 1e-9) {
        std::fprintf(stderr, "expected 22, got %f\n", distance);
        return 1;
    }

    // Error path: unbalanced transport throws with message and status.
    const wasserstein::histogram unbalanced{
        {7}, {0.0, 5.0, 0.0, 1.0, 0.0, 0.0, 0.0}};
    bool threw = false;
    try {
        wasserstein::distance(left, unbalanced);
    } catch (const wasserstein::error &e) {
        threw = true;
        const std::string message = e.what();
        if (message.find("unbalanced") == std::string::npos) {
            std::fprintf(stderr, "expected an unbalanced message, got: %s\n",
                         message.c_str());
            return 1;
        }
        if (e.status() != WassersteinStatus_ErrUnbalanced) {
            std::fprintf(stderr, "expected the unbalanced status, got %u\n",
                         (unsigned)e.status());
            return 1;
        }
    }
    if (!threw) {
        std::fprintf(stderr, "expected wasserstein::error\n");
        return 1;
    }

    std::puts("cpp smoke ok");
    return 0;
}