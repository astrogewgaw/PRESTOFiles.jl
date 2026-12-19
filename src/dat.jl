function loaddat(f::AbstractString)
    return open(f) do s
        return loaddat(s)
    end
end

function loaddat(s::IOStream)
    meta = loadinf(infpath(s))
    data = Array{Float32}(undef, meta[:nt])
    read!(s, data)
    return meta, data
end

function savedat(f::AbstractString, meta, data)
    return open(f, "w") do s
        return savedat(s, meta, data)
    end
end

function savedat(s::IOStream, meta, data::AbstractVector{<:Real})
    length(data) == meta[:nt] ||
        throw(DimensionMismatch("expected $(meta[:nt]) samples, got $(length(data))"))
    saveinf(infpath(s), meta)
    write(s, convert(Vector{Float32}, data))
    return nothing
end
