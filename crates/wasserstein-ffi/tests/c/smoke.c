/* C smoke test for the wasserstein-ffi cdylib: the 1D regression, an error
 * status, and the retrievable error message.
 *
 * Build and run from the repository root after building the cdylib:
 *   cargo build -p wasserstein-ffi --release
 *   cc -Wall -Werror -std=c11 -Icrates/wasserstein-ffi/include \
 *      crates/wasserstein-ffi/tests/c/smoke.c \
 *      -Ltarget/release -lwasserstein_ffi -lm \
 *      -Wl,-rpath,"$PWD/target/release" -o /tmp/ffi_smoke_c
 *   /tmp/ffi_smoke_c
 */

#include "wasserstein.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    /* 1D regression: distance 22 from an independent transportation LP. */
    static const double left[] = {2.0, 1.0, 0.0, 0.0, 3.0, 0.0, 4.0};
    static const double right[] = {0.0, 5.0, 3.0, 0.0, 2.0, 0.0, 0.0};
    static const int shape[] = {7};
    double out = 0.0;

    WassersteinStatus status =
        wasserstein_distance(left, shape, 1, right, shape, 1, &out);
    if (status != WassersteinStatus_Ok) {
        fprintf(stderr, "expected OK, got status %u\n", (unsigned)status);
        return 1;
    }
    if (fabs(out - 22.0) >= 1e-9) {
        fprintf(stderr, "expected 22, got %f\n", out);
        return 1;
    }

    /* Error path: shape mismatch returns a status plus a message. */
    static const double bad[] = {1.0, 2.0};
    static const int bad_shape[] = {2};
    status = wasserstein_distance(left, shape, 1, bad, bad_shape, 1, &out);
    if (status != WassersteinStatus_ErrShapeMismatch) {
        fprintf(stderr, "expected the shape-mismatch status, got %u\n",
                (unsigned)status);
        return 1;
    }
    char *message = wasserstein_last_error_message();
    if (message == NULL || strstr(message, "different shapes") == NULL) {
        fprintf(stderr, "expected a shape-mismatch message, got: %s\n",
                message != NULL ? message : "(null)");
        return 1;
    }
    wasserstein_free_string(message);

    puts("c smoke ok");
    return 0;
}