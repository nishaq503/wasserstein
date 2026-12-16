function dist = wasserstein(left, right)
%WASSERSTEIN Kantorovich-Wasserstein distance between two histograms.
%
%   DIST = WASSERSTEIN(LEFT, RIGHT) computes the Kantorovich-Wasserstein
%   distance between two histograms of floating-point masses on a shared
%   grid. LEFT and RIGHT must describe the same grid (equal shapes) and
%   carry the same total mass; the result is the optimal transport cost
%   under Manhattan ground distances, found by a min-cost max-flow solver.
%
%   This binding calls the wasserstein-ffi C ABI through MATLAB's
%   loadlibrary/calllib interface (see docs/adr/0003). Build the shared
%   library once from the repository root:
%
%       cargo build --release -p wasserstein-ffi
%
%   The library is located relative to this file. MATLAB is not licensed in
%   CI, so the binding is verified by hand with test_wasserstein.m.

  if ~isa(left, 'double') || ~isa(right, 'double')
    error('wasserstein:type', 'LEFT and RIGHT must be double arrays.');
  end
  if ~isequal(size(left), size(right))
    error('wasserstein:shapeMismatch', ...
      'LEFT and RIGHT must describe the same grid (equal shapes).');
  end
  if any(~isfinite(left(:))) || any(~isfinite(right(:)))
    error('wasserstein:invalidMass', ...
      'histograms must not contain NaN or Inf masses.');
  end

  lib = wasserstein_library();

  % The FFI expects flat row-major buffers with one shape entry per
  % dimension. MATLAB stores arrays column-major, so the shape vector is
  % reversed -- the same axis relabelling the Julia and R bindings apply.
  % The Manhattan ground cost is invariant under a consistent relabelling of
  % both grids. Masses are passed as column vectors (Fortran order), which
  % is the row-major reading of the reversed shape.
  leftDim  = size(left);
  rightDim = size(right);
  leftShape  = int32(reshape(leftDim(end:-1:1),  1, []));
  rightShape = int32(reshape(rightDim(end:-1:1), 1, []));
  ndim = int32(numel(leftShape));

  leftPtr     = libpointer('doublePtr',  left(:));
  rightPtr    = libpointer('doublePtr', right(:));
  leftShapePtr  = libpointer('int32Ptr', leftShape);
  rightShapePtr = libpointer('int32Ptr', rightShape);
  outPtr = libpointer('doublePtr', 0);

  status = calllib(lib, 'wasserstein_distance', ...
    leftPtr, leftShapePtr, ndim, rightPtr, rightShapePtr, ndim, outPtr);

  if status == 0
    dist = outPtr.Value;
    return;
  end

  message = wasserstein_last_message(lib);
  error('wasserstein:solverFailed', '%s (status %d)', message, status);
end

function message = wasserstein_last_message(lib)
%LAST_MESSAGE Reads and releases the FFI's thread-local error string.
%
%   The C ABI owns the returned buffer; when calllib keeps it as a lib.pointer
%   the string is copied here and the buffer freed through
%   wasserstein_free_string so the next call does not leak it.

  msg = calllib(lib, 'wasserstein_last_error_message');
  if isa(msg, 'lib.pointer')
    value = msg.Value;
    if isempty(value) || (isnumeric(value) && value == 0)
      message = 'the solver failed without a message';
      return;
    end
    message = char(value);
    calllib(lib, 'wasserstein_free_string', msg);
  elseif ischar(msg) && ~isempty(msg)
    % calllib already converted the char* to a MATLAB string.
    message = msg;
  else
    message = 'the solver failed without a message';
  end
end

function lib = wasserstein_library()
%LIBRARY Loads the wasserstein-ffi cdylib and returns its calllib name.
%
%   The library is built by cargo into the workspace target directory; it is
%   found relative to this file so no environment setup is required beyond
%   the one-time cargo build documented above.

  candidates = {'wasserstein_ffi', 'libwasserstein_ffi'};
  for k = 1:numel(candidates)
    if libisloaded(candidates{k})
      lib = candidates{k};
      return;
    end
  end

  here = fileparts(mfilename('fullpath'));   % <repo>/bindings/matlab
  repo = fileparts(fileparts(here));         % <repo>
  if ispc()
    file = 'wasserstein_ffi.dll';
  elseif ismac()
    file = 'libwasserstein_ffi.dylib';
  else
    file = 'libwasserstein_ffi.so';
  end
  libpath = fullfile(repo, 'target', 'release', file);
  header  = fullfile(repo, 'crates', 'wasserstein-ffi', ...
    'include', 'wasserstein.h');
  if ~isfile(libpath)
    error('wasserstein:libraryNotFound', ...
      'cannot find %s.\nBuild the FFI first: cargo build --release -p wasserstein-ffi', ...
      file);
  end

  notfound = loadlibrary(libpath, header);
  if ~isempty(notfound)
    error('wasserstein:loadFailed', ...
      'loadlibrary could not resolve: %s', strjoin(notfound, ', '));
  end

  for k = 1:numel(candidates)
    if libisloaded(candidates{k})
      lib = candidates{k};
      return;
    end
  end
  error('wasserstein:loadFailed', 'loadlibrary did not register the library.');
end