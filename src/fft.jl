"""
    loadfft(f)

Load a PRESTO Fourier transform: the `.inf` file next to `f` (see
[`loadinf`](@ref)) and the little-endian 32-bit complex amplitudes of `f`,
whose number must be `:nt ÷ 2`.
"""
function loadfft(f::AbstractString)
    return open(f) do s
        return loadfft(s)
    end
end

function loadfft(s::IOStream)
    meta = loadinf(infpath(s))
    bytes = read(s)
    length(bytes) == 8 * (meta[:nt] ÷ 2) || throw(
        DimensionMismatch(".fft file has $(length(bytes) ÷ 8) amplitudes, but the .inf file implies $(meta[:nt] ÷ 2)"),
    )
    floats = ltoh.(collect(reinterpret(Float32, bytes)))
    return meta, collect(reinterpret(ComplexF32, floats))
end

function checkfft(meta, data)
    length(data) == meta[:nt] ÷ 2 || throw(
        DimensionMismatch("expected $(meta[:nt] ÷ 2) frequency bins, got $(length(data))"),
    )
    return htol.(collect(reinterpret(Float32, convert(Vector{ComplexF32}, vec(data)))))
end

"""
    savefft(f, meta, data)

Save a PRESTO Fourier transform and the `.inf` file next to it. Both are
checked before either is written, and each is written atomically.
"""
function savefft(f::AbstractString, meta, data::AbstractVector{<:Number})
    floats = checkfft(meta, data)
    text = inftext(meta)
    return atomically(f) do s
        write(s, floats)
        # Before the .inf file is replaced, so that a full disk changes neither.
        flush(s)
        atomically(io -> write(io, text), infpath(f))
    end
end

function savefft(s::IOStream, meta, data::AbstractVector{<:Number})
    floats = checkfft(meta, data)
    saveinf(infpath(s), meta)
    write(s, floats)
    return nothing
end
