// C glue for the Wasserstein R package. Unpacks the flat buffers and shape
// vectors the R wrapper prepares and calls the wasserstein-ffi C ABI, raising
// an R error that carries the FFI message on failure. The header is staged
// into src/ by `configure` (or the package build) from the FFI crate.

#include <Rinternals.h>
#include <R_ext/Rdynload.h>

#include "wasserstein.h"

static SEXP wasserstein_distance_r(
    SEXP left,
    SEXP left_shape,
    SEXP right,
    SEXP right_shape) {
  const int left_ndim = (int) XLENGTH(left_shape);
  const int right_ndim = (int) XLENGTH(right_shape);
  double out = 0.0;

  const WassersteinStatus status = wasserstein_distance(
      REAL(left),
      INTEGER(left_shape),
      left_ndim,
      REAL(right),
      INTEGER(right_shape),
      right_ndim,
      &out);

  if (status == WassersteinStatus_Ok) {
    return ScalarReal(out);
  }

  // The FFI error slot is thread-local and holds the most recent failed
  // message; the returned string is caller-owned. Copy it into an R string,
  // release the FFI copy, then raise the error.
  char *message = wasserstein_last_error_message();
  if (message == NULL) {
    Rf_error("wasserstein: the solver failed without a message");
  }
  SEXP text = PROTECT(mkString(message));
  wasserstein_free_string(message);
  Rf_error("%s", CHAR(STRING_ELT(text, 0)));
  UNPROTECT(1);
  return R_NilValue; // not reached: Rf_error does not return
}

static const R_CallMethodDef CallEntries[] = {
    {"wasserstein_distance_r", (DL_FUNC) &wasserstein_distance_r, 4},
    {NULL, NULL, 0}};

void R_init_Wasserstein(DllInfo *dll) {
  R_registerRoutines(dll, NULL, CallEntries, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
}