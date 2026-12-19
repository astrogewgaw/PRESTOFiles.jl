const PFDHEADER = OrderedDict(
    :ndms => Int32,
    :nperiods => Int32,
    :npdots => Int32,
    :nsub => Int32,
    :npart => Int32,
    :nbin => Int32,
    :nchan => Int32,
    :pstep => Int32,
    :pdstep => Int32,
    :dmstep => Int32,
    :ndmfact => Int32,
    :npfact => Int32,
    :filename => String,
    :candname => String,
    :telescope => String,
    :pgdev => String,
    :ra => String,
    :dec => String,
    :dt => Float64,
    :T₀ => Float64,
    :Tₙ => Float64,
    :tepoch => Float64,
    :bepoch => Float64,
    :vavg => Float64,
    :f₀ => Float64,
    :df => Float64,
    :bestdm => Float64,
)

const PFDPOSITIONS = OrderedDict(
    :topo => (:p, :pd, :pdd), :bary => (:p, :pd, :pdd), :fold => (:f, :fd, :fdd)
)

const PFDORBIT = (:p, :e, :x, :w, :t, :pd, :wd)

str(s) = String(read(s, read(s, Int32)))
str(s, n) = rstrip(String(read(s, n)), Char(0))

function loadpfd(f::AbstractString)
    return open(f) do s
        return loadpfd(s)
    end
end

function loadpfd(s::IOStream)
    meta = Dict()
    for (key, typ) in pairs(PFDHEADER)
        if (key == :ra) || (key == :dec)
            meta[key] = str(s, 16)
        else
            meta[key] = (typ == String) ? str(s) : read(s, typ)
        end
    end
    for (key, names) in pairs(PFDPOSITIONS)
        pos = Dict{Symbol, Real}(:power => read(s, Float32), :sigma => read(s, Float32))
        for name in names
            pos[name] = read(s, Float64)
        end
        meta[key] = pos
    end
    meta[:orb] = Dict(key => read(s, Float64) for key in PFDORBIT)
    for key in [:dms, :periods, :pdots]
        meta[key] = read!(s, Array{Float64}(undef, meta[Symbol("n", key)]))
    end
    data = read!(s, Array{Float64}(undef, (meta[:nbin], meta[:nsub], meta[:npart])))
    meta[:stats] = read!(s, Array{Float64}(undef, (7, meta[:nsub], meta[:npart])))
    return meta, data
end

function checksize(name, x, dims)
    return size(x) == dims ||
        throw(DimensionMismatch("expected $name of size $dims, got $(size(x))"))
end

function savepfd(f::AbstractString, meta, data)
    return open(f, "w") do s
        return savepfd(s, meta, data)
    end
end

function savepfd(s::IO, meta, data::AbstractArray{<:Real, 3})
    for (key, typ) in pairs(PFDHEADER)
        value = meta[key]
        if (key == :ra) || (key == :dec)
            bytes = codeunits(value)
            length(bytes) ≤ 16 || throw(
                ArgumentError("$key must be at most 16 bytes long, got $(length(bytes))"),
            )
            write(s, bytes, zeros(UInt8, 16 - length(bytes)))
        elseif typ == String
            write(s, Int32(ncodeunits(value)), value)
        else
            write(s, convert(typ, value))
        end
    end
    for (key, names) in pairs(PFDPOSITIONS)
        pos = meta[key]
        write(s, Float32(pos[:power]), Float32(get(pos, :sigma, 0)))
        for name in names
            write(s, Float64(pos[name]))
        end
    end
    for key in PFDORBIT
        write(s, Float64(meta[:orb][key]))
    end
    for key in [:dms, :periods, :pdots]
        checksize(key, meta[key], (meta[Symbol("n", key)],))
        write(s, convert(Array{Float64}, meta[key]))
    end
    nsub, npart = meta[:nsub], meta[:npart]
    checksize("profiles", data, (meta[:nbin], nsub, npart))
    checksize("stats", meta[:stats], (7, nsub, npart))
    write(s, convert(Array{Float64}, data))
    write(s, convert(Array{Float64}, meta[:stats]))
    return nothing
end
