"""
    loaddat(f)

Load a PRESTO time series: the `.inf` file next to `f` (see [`loadinf`](@ref))
and the little-endian 32-bit samples of `f`, whose number must match `:nt`.
"""
function loaddat(f::AbstractString)
    return open(f) do s
        return loaddat(s)
    end
end

function loaddat(s::IOStream)
    meta = loadinf(infpath(s))
    bytes = read(s)
    length(bytes) == 4 * meta[:nt] || throw(
        DimensionMismatch(".dat file has $(length(bytes) ÷ 4) samples, but the .inf file says $(meta[:nt])"),
    )
    return meta, ltoh.(collect(reinterpret(Float32, bytes)))
end

function checkdat(meta, data)
    length(data) == meta[:nt] ||
        throw(DimensionMismatch("expected $(meta[:nt]) samples, got $(length(data))"))
    return htol.(convert(Vector{Float32}, vec(data)))
end

"""
    savedat(f, meta, data)

Save a PRESTO time series and the `.inf` file next to it. Both are checked
before either is written, and each is written atomically.
"""
function savedat(f::AbstractString, meta, data::AbstractVector{<:Real})
    samples = checkdat(meta, data)
    text = inftext(meta)
    return atomically(f) do s
        write(s, samples)
        # Before the .inf file is replaced, so that a full disk changes neither.
        flush(s)
        atomically(io -> write(io, text), infpath(f))
    end
end

function savedat(s::IOStream, meta, data::AbstractVector{<:Real})
    samples = checkdat(meta, data)
    saveinf(infpath(s), meta)
    write(s, samples)
    return nothing
end
