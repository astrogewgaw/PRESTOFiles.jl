function loaddat(f::AbstractString)
    open(f) do s
        loaddat(s)
    end
end

function loaddat(s::IOStream)
    meta = loadinf(infpath(s))
    data = Array{Float32}(undef, meta[:nt])
    read!(s, data)
    meta, data
end

function savedat(f::AbstractString, meta, data)
    open(f, "w") do s
        savedat(s, meta, data)
    end
end

function savedat(s::IOStream, meta, data::AbstractVector{<:Real})
    length(data) == meta[:nt] ||
        throw(DimensionMismatch("expected $(meta[:nt]) samples, got $(length(data))"))
    saveinf(infpath(s), meta)
    write(s, convert(Vector{Float32}, data))
    nothing
end
