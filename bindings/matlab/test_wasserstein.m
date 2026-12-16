function test_wasserstein()
%TEST_WASSERSTEIN Manual regression script for the Wasserstein MATLAB binding.
%
%   Runs the M2 reference regressions -- the same values the Rust, Julia, and
%   R suites assert -- plus the rejected-problem cases. Reference values come
%   from crates/wasserstein/tests/wasserstein.rs (an independent transportation
%   LP with Manhattan ground costs).
%
%   MATLAB is not licensed in CI, so this script is run by hand after building
%   the FFI shared library:
%
%       cargo build --release -p wasserstein-ffi
%       matlab -batch "addpath(bindings/matlab); test_wasserstein"
%
%   Each check prints PASS or FAIL; the function errors at the end if any
%   check failed.

  nFail = 0;

  % 1D regression; the Manhattan cost is symmetric in its two arguments.
  left  = [2, 1, 0, 0, 3, 0, 4];
  right = [0, 5, 3, 0, 2, 0, 0];
  nFail = nFail + check('1D',           wasserstein(left, right),  22);
  nFail = nFail + check('1D symmetric', wasserstein(right, left), 22);

  % 2D regression: four stacked copies of the 1D row (a 4x7 grid). MATLAB is
  % column-major like R, so repmat reproduces the R matrix(..., byrow=true).
  row      = [2, 1, 0, 0, 3, 0, 4];
  rightRow = [0, 5, 3, 0, 2, 0, 0];
  nFail = nFail + check('2D', ...
    wasserstein(repmat(row, 4, 1), repmat(rightRow, 4, 1)), 88);

  % 2D corner move.
  nFail = nFail + check('2D corner', wasserstein(...
    [3 0 0; 0 0 0; 0 0 0], [0 0 0; 0 0 0; 0 0 3]), 12);

  % 3D regression: the dims [2 3 2] are palindromic, so a missing reversal
  % would not change the answer.
  flatLeft  = [5, zeros(1, 10), 5];
  flatRight = [0, 0, 0, 5, 0, 0, 0, 0, 5, 0, 0, 0];
  nFail = nFail + check('3D', wasserstein(...
    reshape(flatLeft, [2, 3, 2]), reshape(flatRight, [2, 3, 2])), 20);

  % 3D multi-mass: the dims [2 2 3] are not palindromic, so the binding's
  % dimension reversal is load-bearing (it presents [3 2 2] to the FFI).
  flatLeft  = [0, 0, 3, 0, 0, 0, 0, 1, 0, 2, 0, 0];
  flatRight = [0, 0, 0, 3, 2, 0, 0, 0, 1, 0, 0, 0];
  nFail = nFail + check('3D multi-mass', wasserstein(...
    reshape(flatLeft, [2, 2, 3]), reshape(flatRight, [2, 2, 3])), 8);

  % Rejected problems.
  nFail = nFail + checkThrows('shape mismatch',   @() wasserstein([1, 2], [1, 2, 3]));
  nFail = nFail + checkThrows('2D shape mismatch', @() wasserstein(ones(2, 3), ones(3, 2)));
  nFail = nFail + checkThrows('unbalanced',        @() wasserstein([2, 1], [0, 5]));

  if nFail > 0
    error('test:wasserstein', '%d regression check(s) failed.', nFail);
  end
  fprintf('all Wasserstein MATLAB regression checks passed\n');
end

function nFail = check(name, actual, expected)
%CHECK Asserts one distance against its reference value.
  if abs(actual - expected) < 1e-9
    fprintf('PASS  %-16s = %g\n', name, actual);
    nFail = 0;
  else
    fprintf('FAIL  %-16s expected %g, got %g\n', name, expected, actual);
    nFail = 1;
  end
end

function nFail = checkThrows(name, fcn)
%CHECK Asserts that a call raises an error.
  try
    fcn();
    fprintf('FAIL  %-16s expected an error\n', name);
    nFail = 1;
  catch
    fprintf('PASS  %-16s raised\n', name);
    nFail = 0;
  end
end