"""
Julia binding over the `wasserstein-ffi` C ABI.

[`wasserstein`](@ref) computes the Kantorovich–Wasserstein distance between
two histograms of arbitrary dimensionality. The native library ships
prebuilt through `wasserstein_ffi_jll`; see `docs/adr/0007` for the
distribution decision and `docs/adr/0003` for the ABI itself.
"""
module Wasserstein

import wasserstein_ffi_jll

export wasserstein, WassersteinError

# The JLL defines its product symbols only on the platforms it builds for;
# elsewhere the JLL loads with `is_available() == false` and no product
# symbol exists. The library path is therefore resolved lazily, so the module
# loads everywhere and every call on an unsupported platform raises a clear
# error instead.
function _lib()
    if !wasserstein_ffi_jll.is_available()
        error(
            "Wasserstein.jl has no prebuilt native library for this platform " *
            "($(Base.BinaryPlatforms.triplet(Base.BinaryPlatforms.HostPlatform()))); " *
            "wasserstein_ffi_jll provides no artifact here.",
        )
    end
    return wasserstein_ffi_jll.libwasserstein_ffi
end

"""
Raised when the transport problem is rejected (shape mismatch, unbalanced
mass) or the solver fails. `status` carries the FFI status code:
1 = shape mismatch, 2 = unbalanced, 3 = solver failure, 4 = invalid argument.
"""
struct WassersteinError <: Exception
    status::UInt32
    message::String
end

Base.showerror(io::IO, e::WassersteinError) =
    print(io, "WassersteinError(status=$(e.status)): ", e.message)

# The FFI error slot is thread-local and holds the most recent failed
# message; the returned string is caller-owned.
function _last_message()
    ptr = ccall((:wasserstein_last_error_message, _lib()), Ptr{Cchar}, ())
    ptr == C_NULL && return "no error message from the FFI layer"
    message = unsafe_string(ptr)
    ccall((:wasserstein_free_string, _lib()), Cvoid, (Ptr{Cchar},), ptr)
    return message
end

# The FFI expects flat row-major buffers. Julia arrays are column-major, so
# a plain `Array{Float64}` is passed as-is with its dimensions reversed:
# column-major memory read as row-major with reversed dims is exactly the
# full axis transpose, and the Manhattan ground cost is invariant under a
# consistent axis relabelling of both grids. Anything else (views, other
# float types) is copied into a dense `Array{Float64}` first.
_flat(A::Array{Float64}) = A
_flat(A::AbstractArray{<:AbstractFloat}) = Float64.(collect(A))

"""
    wasserstein(left, right) -> Float64

Kantorovich–Wasserstein distance between two histograms. `left` and `right`
are N-dimensional arrays of floating-point masses on a shared grid (equal
shapes, equal total mass); the result is the optimal transport cost under
Manhattan ground distances. Raises [`WassersteinError`](@ref) on shape
mismatch, unbalanced transport, or solver failure.
"""
function wasserstein(
    left::AbstractArray{<:AbstractFloat},
    right::AbstractArray{<:AbstractFloat},
)::Float64
    left = _flat(left)
    right = _flat(right)
    left_shape = Cint[reverse(size(left))...]
    right_shape = Cint[reverse(size(right))...]
    out = Ref{Cdouble}(0)
    status = ccall(
        (:wasserstein_distance, _lib()),
        Cuint,
        (Ptr{Cdouble}, Ptr{Cint}, Cint, Ptr{Cdouble}, Ptr{Cint}, Cint, Ptr{Cdouble}),
        pointer(left),
        left_shape,
        ndims(left),
        pointer(right),
        right_shape,
        ndims(right),
        out,
    )
    status == 0 && return out[]
    throw(WassersteinError(status, _last_message()))
end

end # module