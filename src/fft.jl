function loadfft(f::AbstractString)
    open(f) do s
        loadfft(s)
    end
end

function loadfft(s::IOStream)
    meta = loadinf(infpath(s))
    data = Array{ComplexF32}(undef, meta[:nt] ÷ 2)
    read!(s, data)
    meta, data
end

function savefft(f::AbstractString, meta, data)
    open(f, "w") do s
        savefft(s, meta, data)
    end
end

function savefft(s::IOStream, meta, data::AbstractVector{<:Number})
    length(data) == meta[:nt] ÷ 2 ||
        throw(DimensionMismatch("expected $(meta[:nt] ÷ 2) frequency bins, got $(length(data))"))
    saveinf(infpath(s), meta)
    write(s, convert(Vector{ComplexF32}, data))
    nothing
end
