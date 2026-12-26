# PRESTO's prepfold .pfd files. The byte order is not recorded in the file:
# it is detected on loading and kept in `:endian`. Loading and saving a file
# reproduces it byte for byte.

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

# RA and DEC of an older .pfd file, which has no position.
const UNKNOWN = "Unknown"

fromfile(endian::Symbol) = endian === :big ? ntoh : ltoh
tofile(endian::Symbol) = endian === :big ? hton : htol

function getval(s, T, endian)
    bytes = read(s, sizeof(T))
    length(bytes) == sizeof(T) || throw(EOFError())
    return fromfile(endian)(only(reinterpret(T, bytes)))
end

function getvals(s, T, n, endian)
    bytes = read(s, n * sizeof(T))
    length(bytes) == n * sizeof(T) || throw(EOFError())
    return fromfile(endian).(collect(reinterpret(T, bytes)))
end

function getbytes(s, n)
    bytes = read(s, n)
    length(bytes) == n || throw(EOFError())
    return bytes
end

function getstr(s, endian)
    n = getval(s, Int32, endian)
    n ≥ 0 || throw(ArgumentError("invalid string length $n in .pfd file"))
    return String(getbytes(s, n))
end

# Whether 16 bytes can be a PRESTO position: digits, ':', '.', '-' and NUL
# only, as PRESTO's read_prepfoldinfo checks.
ispositiontext(bytes) = all(b -> b ∈ UInt8('0'):UInt8('9') || b ∈ codeunits(":.-\0"), bytes)

positiontext(raw) = String(raw[1:(something(findfirst(==(0x00), raw), length(raw) + 1) - 1)])

"""
    loadpfd(f)

Load a PRESTO `.pfd` file: an `OrderedDict` of its header and search results,
and its profiles, an `nbin × nsub × npart` array. Byte-swapped files, and
older files without a position (whose `:ra` and `:dec` are "Unknown"), are
detected. `:endian`, `:ra_raw` and `:dec_raw` record what is needed to write
the file back byte for byte.
"""
function loadpfd(f::AbstractString)
    return open(f) do s
        return loadpfd(s)
    end
end

function loadpfd(s::IO)
    buf = IOBuffer(read(s))
    # PRESTO writes native byte order. Five small counts come first: if they
    # look huge, the file is byte-swapped.
    counts = getvals(buf, Int32, 5, :little)
    endian = maximum(abs.(Int64.(counts))) > 100000 ? :big : :little
    seekstart(buf)
    meta = OrderedDict{Symbol, Any}()
    for (key, typ) in pairs(PFDHEADER)
        if key == :ra
            first = getbytes(buf, 16)
            if ispositiontext(first)
                meta[:ra_raw] = first
                meta[:dec_raw] = getbytes(buf, 16)
                meta[:ra] = positiontext(meta[:ra_raw])
                meta[:dec] = positiontext(meta[:dec_raw])
            else
                # An older file: these 16 bytes are already dt and T₀.
                meta[:ra] = meta[:dec] = UNKNOWN
                skip(buf, -16)
            end
        elseif key == :dec
            continue
        else
            meta[key] = typ == String ? getstr(buf, endian) : getval(buf, typ, endian)
        end
    end
    (
        meta[:ndms] < 0 || meta[:nperiods] < 0 || meta[:npdots] < 0 || meta[:nsub] < 0 ||
            meta[:npart] < 0 || meta[:nbin] < 0
    ) && throw(ArgumentError("invalid dimensions in .pfd file"))
    for (key, names) in pairs(PFDPOSITIONS)
        # The power is followed by 4 bytes of struct padding (PRESTO's
        # `position`), kept as :sigma so that they are written back as read.
        pos = Dict{Symbol, Real}(
            :power => getval(buf, Float32, endian), :sigma => getval(buf, Float32, endian)
        )
        for name in names
            pos[name] = getval(buf, Float64, endian)
        end
        meta[key] = pos
    end
    meta[:orb] = Dict(key => getval(buf, Float64, endian) for key in PFDORBIT)
    for key in (:dms, :periods, :pdots)
        meta[key] = getvals(buf, Float64, Int(meta[Symbol("n", key)]), endian)
    end
    nbin, nsub, npart = Int(meta[:nbin]), Int(meta[:nsub]), Int(meta[:npart])
    data = reshape(getvals(buf, Float64, nbin * nsub * npart, endian), nbin, nsub, npart)
    meta[:stats] = reshape(getvals(buf, Float64, 7 * nsub * npart, endian), 7, nsub, npart)
    left = bytesavailable(buf)
    left == 0 || throw(ArgumentError("$left unexpected bytes after the stats"))
    meta[:endian] = endian
    return meta, data
end

function checksize(name, x, dims)
    return size(x) == dims ||
        throw(DimensionMismatch("expected $name of size $dims, got $(size(x))"))
end

# The 16 bytes to write for a position: those it was loaded from, if the text
# is unchanged.
function positionbytes(meta, key)
    text = meta[key]
    raw = get(meta, Symbol(key, :_raw), nothing)
    raw !== nothing && positiontext(raw) == text && return raw
    bytes = codeunits(text)
    length(bytes) ≤ 16 ||
        throw(ArgumentError("$key must be at most 16 bytes long, got $(length(bytes))"))
    ispositiontext(bytes) ||
        throw(ArgumentError("$key must be digits, ':', '.' and '-' only, got `$text`"))
    return vcat(bytes, zeros(UInt8, 16 - length(bytes)))
end

function pfdbytes(meta, data)
    nsub, npart = meta[:nsub], meta[:npart]
    checksize("profiles", data, (meta[:nbin], nsub, npart))
    checksize("stats", meta[:stats], (7, nsub, npart))
    for key in (:dms, :periods, :pdots)
        checksize(key, meta[key], (meta[Symbol("n", key)],))
    end
    endian = Symbol(get(meta, :endian, :little))
    put(s, x) = write(s, tofile(endian)(x))
    # With no position, the file is written in the older layout.
    haspos = !(meta[:ra] == UNKNOWN && meta[:dec] == UNKNOWN)
    ra = haspos ? positionbytes(meta, :ra) : UInt8[]
    dec = haspos ? positionbytes(meta, :dec) : UInt8[]
    s = IOBuffer()
    for (key, typ) in pairs(PFDHEADER)
        value = meta[key]
        if key == :ra
            write(s, ra, dec)
        elseif key == :dec
            continue
        elseif typ == String
            put(s, Int32(ncodeunits(value)))
            write(s, value)
        else
            put(s, convert(typ, value))
        end
    end
    for (key, names) in pairs(PFDPOSITIONS)
        pos = meta[key]
        put(s, Float32(pos[:power]))
        put(s, Float32(get(pos, :sigma, 0)))
        for name in names
            put(s, Float64(pos[name]))
        end
    end
    for key in PFDORBIT
        put(s, Float64(meta[:orb][key]))
    end
    for array in (meta[:dms], meta[:periods], meta[:pdots], data, meta[:stats])
        foreach(x -> put(s, Float64(x)), array)
    end
    return take!(s)
end

"""
    savepfd(f, meta, data)

Save a PRESTO `.pfd` file, in the byte order of `meta[:endian]`. Every size is
checked before anything is written, and the file is written atomically.
"""
savepfd(f::AbstractString, meta, data) = atomically(s -> savepfd(s, meta, data), f)
savepfd(s::IO, meta, data::AbstractArray{<:Real, 3}) = (write(s, pfdbytes(meta, data)); nothing)
