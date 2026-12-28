# PRESTO's .inf files, as src/ioinf.c reads and writes them. Loading and
# saving a file that PRESTO wrote reproduces it byte for byte.

# The telescope name of artificial data, whose .inf files skip the
# observation fields and the EM band section.
const FAKE = "None (Artificial Data Set)"
const NOTES = "Any additional notes:"

fmt(x) = string(x)
fmt(x::Bool) = string(Int(x))
fmt(x::AbstractFloat) = @sprintf("%.15g", x)
fmt(::Nothing) = "N/A"

function infpath(s::IOStream)
    m = match(r"<file (.+)>", s.name)
    isnothing(m) && error("Cannot determine file path of stream: $(s.name)")
    f = m[1]::AbstractString
    return first(splitext(f)) * ".inf"
end

infpath(f::AbstractString) = first(splitext(f)) * ".inf"

# Write the file at `path` with `f(io)`, atomically: to a temporary file next
# to it, renamed over `path` once complete. On any error, nothing is left. A
# link is followed, and an existing file must be writable, and keeps its mode.
function atomically(f, path::AbstractString)
    if ispath(path) && !isfile(path)
        # A device or a pipe cannot be replaced. A directory is an error.
        open(f, path, "w")
        return nothing
    end
    exists = isfile(path)
    # A rename would replace even a file that may not be written.
    exists && close(open(path, "r+"))
    target = path
    for _ in 1:40  # As in Linux; ends a loop of links.
        islink(target) || break
        target = joinpath(dirname(target), readlink(target))
    end
    tmp = tempname(dirname(abspath(target)); cleanup = false)
    try
        open(tmp, "w") do io
            exists && chmod(tmp, filemode(path) & 0o7777)
            f(io)
        end
        # Not `mv`, which first deletes what is there, even a directory.
        Base.Filesystem.rename(tmp, target)
    catch
        rm(tmp; force = true)
        rethrow()
    end
    return nothing
end

# Numbers may have a Fortran exponent ("1.5D-3").
function number(v, label)
    x = tryparse(Float64, replace(v, r"[dD]" => "e"))
    x === nothing && throw(ArgumentError("`$v` is not a number ($label)"))
    return x
end

function integer(v, label)
    x = tryparse(Int64, v)
    x === nothing && throw(ArgumentError("`$v` is not an integer ($label)"))
    return x
end

# The labels of the band-specific fields, with their keys and parsers.
const RADIO = [
    ("Beam diameter (arcsec)", :beamdiam, number),
    ("Dispersion measure (cm-3 pc)", :dm, number),
    ("Central freq of low channel (MHz)", :f₀, number),
    ("Total bandwidth (MHz)", :Δf, number),
    ("Number of channels", :nf, integer),
    ("Channel bandwidth (MHz)", :δf, number),
]
const HIGHENERGY = [
    ("Field-of-view diameter (arcsec)", :fov, number),
    ("Central energy (kev)", :E₀, number),
    ("Energy bandpass (kev)", :ΔE, number),
]
const OPTICAL = [
    ("Photometric filter used", :photofilter, (v, _) -> String(v)),
    ("Field-of-view diameter (arcsec)", :fov, number),
    ("Central wavelength (nm)", :λ₀, number),
    ("Bandpass (nm)", :Δλ, number),
]

bandfields(band) =
    band == "Radio" ? RADIO : band ∈ ("X-ray", "Gamma") ? HIGHENERGY : OPTICAL

# Labels written before 2014 used "(1=yes, 0=no)" and "(Mhz)".
function modernlabel(label)
    m = replace(label, "(1=yes, 0=no)" => "(1 yes, 0 no)", "(Mhz)" => "(MHz)")
    return m, m != label
end

"""
    loadinf(f)

Load a PRESTO `.inf` file, as an `OrderedDict`. Besides the header fields, it
holds `:mjdi` and `:mjdf` (the epoch as an integer day and a fraction, with
`:mjd` their sum), `:onoffs` (the on/off bin pairs, if the data have breaks),
`:notes` (verbatim), and `:legacy_labels` and `:crlf`, which record how the
file was written.
"""
function loadinf(f::AbstractString)
    return open(f) do s
        return loadinf(s)
    end
end

function loadinf(s::IO)
    raw = read(s, String)
    crlf = occursin("\r\n", raw)
    text = crlf ? replace(raw, "\r\n" => "\n") : raw
    at = findfirst(" " * NOTES, text)
    at === nothing && throw(ArgumentError("no `$NOTES` line"))
    meta = OrderedDict{Symbol, Any}()
    legacy = false
    band = ""
    onoffs = Tuple{Int64, Int64}[]
    rest = Pair{String, String}[]
    for line in split(text[1:(first(at) - 1)], '\n')
        isempty(strip(line)) && continue
        eq = length(line) > 40 && line[41] == '=' ? 41 : findlast('=', line)
        eq === nothing && throw(ArgumentError("no `=` in line `$line`"))
        label, old = modernlabel(strip(line[1:(eq - 1)]))
        legacy |= old
        v = strip(line[(eq + 1):end])
        v = isempty(v) ? "Unknown" : String(v)
        if label == "Data file name without suffix"
            meta[:filename] = v
        elseif label == "Telescope used"
            meta[:telescope] = v
        elseif label == "Instrument used"
            meta[:instrument] = v
        elseif label == "Object being observed"
            meta[:object] = v
        elseif label == "J2000 Right Ascension (hh:mm:ss.ssss)"
            meta[:ra] = v
        elseif label == "J2000 Declination     (dd:mm:ss.ssss)"
            meta[:dec] = v
        elseif label == "Data observed by"
            meta[:observer] = v
        elseif label == "Epoch of observation (MJD)"
            dot = findfirst('.', v)
            dot === nothing && throw(ArgumentError("cannot parse MJD `$v`"))
            meta[:mjdi] = integer(v[1:(dot - 1)], label)
            meta[:mjdf] = number("0" * v[dot:end], label)
            meta[:mjd] = meta[:mjdi] + meta[:mjdf]
        elseif label == "Barycentered?           (1 yes, 0 no)"
            meta[:barycentered] = integer(v, label) != 0
        elseif label == "Number of bins in the time series"
            meta[:nt] = trunc(Int64, number(v, label))
        elseif label == "Width of each time series bin (sec)"
            meta[:dt] = number(v, label)
        elseif label == "Any breaks in the data? (1 yes, 0 no)"
            meta[:breaks] = false  # Follows from the on/off pairs, below.
        elseif startswith(label, "On/Off bin pair")
            parts = split(v, ',')
            length(parts) == 2 || throw(ArgumentError("cannot parse on/off pair `$v`"))
            push!(onoffs, Tuple(trunc.(Int64, number.(strip.(parts), label))))
        elseif label == "Type of observation (EM band)"
            band = v
            meta[:emband] = v
        elseif label == "Data analyzed by"
            meta[:analyst] = v
        else
            push!(rest, label => v)
        end
    end
    isfake = get(meta, :telescope, "") == FAKE
    isfake || haskey(meta, :mjdi) || throw(ArgumentError("no epoch (MJD)"))
    if !isempty(band)
        for (label, key, parser) in bandfields(band)
            i = findfirst(p -> first(p) == label, rest)
            i === nothing && throw(ArgumentError("missing `$label`"))
            meta[key] = parser(last(rest[i]), label)
            deleteat!(rest, i)
        end
    end
    isempty(rest) || throw(ArgumentError("unknown label `$(first(rest[1]))`"))
    haskey(meta, :breaks) && (meta[:breaks] = !isempty(onoffs))
    meta[:onoffs] = onoffs
    # PRESTO writes "    %s\n\n" after the notes label.
    notes = text[(last(at) + 1):end]
    nl = findfirst('\n', notes)
    notes = nl === nothing ? "" : notes[(nl + 1):end]
    startswith(notes, "    ") && (notes = notes[5:end])
    endswith(notes, "\n\n") && (notes = notes[1:(end - 2)])
    meta[:notes] = notes
    meta[:legacy_labels] = legacy
    meta[:crlf] = crlf
    return meta
end

# An MJD with `decimals` digits after the point, rounding the fraction and
# carrying into the day if needed.
function formatmjd(day, frac, decimals)
    0 ≤ frac < 1 || throw(ArgumentError("the fraction of an MJD must be in [0, 1), got $frac"))
    f = @sprintf("%.*f", decimals, frac)
    return string(day + (f[1] == '1')) * f[2:end]
end

# The epoch to write under `key`: from its day and fraction (e.g. :mjdi and
# :mjdf), unless their sum (:mjd) has been changed.
function epoch(meta, key = :mjd)
    ikey, fkey = Symbol(key, :i), Symbol(key, :f)
    if get(meta, ikey, nothing) !== nothing && get(meta, fkey, nothing) !== nothing
        i, f = meta[ikey], meta[fkey]
        (!haskey(meta, key) || meta[key] == i + f) && return Int64(i), Float64(f)
    end
    mjd = Float64(meta[key])
    return floor(Int64, mjd), mjd - floor(mjd)
end

function inftext(meta)
    s = IOBuffer()
    function line(label, value)
        any(in("\r\n"), value) && throw(ArgumentError("`$label` has a line break"))
        return print(s, " ", rpad(label, 39), "=  ", value, "\n")
    end
    legacy = get(meta, :legacy_labels, false)
    yn = legacy ? "(1=yes, 0=no)" : "(1 yes, 0 no)"
    mhz = legacy ? "Mhz" : "MHz"
    # Fields that a header built in memory may lack get PRESTO's defaults.
    str(key) = get(meta, key, "Unknown")
    num(key) = get(meta, key, 0.0)
    telescope = str(:telescope)
    line("Data file name without suffix", str(:filename))
    line("Telescope used", telescope)
    if telescope != FAKE
        line("Instrument used", str(:instrument))
        line("Object being observed", str(:object))
        line("J2000 Right Ascension (hh:mm:ss.ssss)", str(:ra))
        line("J2000 Declination     (dd:mm:ss.ssss)", str(:dec))
        line("Data observed by", str(:observer))
        line("Epoch of observation (MJD)", formatmjd(epoch(meta)..., 15))
        line("Barycentered?           " * yn, fmt(Bool(get(meta, :barycentered, false))))
    end
    line("Number of bins in the time series", rpad(string(meta[:nt]), 11))
    line("Width of each time series bin (sec)", fmt(Float64(meta[:dt])))
    onoffs = get(meta, :onoffs, Tuple{Int64, Int64}[])
    line("Any breaks in the data? " * yn, isempty(onoffs) ? "0" : "1")
    for (i, (on, off)) in enumerate(onoffs)
        line(@sprintf("On/Off bin pair #%3d", i), rpad(string(on), 11) * ", " * rpad(string(off), 11))
    end
    if telescope != FAKE
        band = get(meta, :emband, "Radio")
        line("Type of observation (EM band)", band)
        if band == "Radio"
            line("Beam diameter (arcsec)", @sprintf("%.0f", num(:beamdiam)))
            line("Dispersion measure (cm-3 pc)", @sprintf("%.12g", num(:dm)))
            line("Central freq of low channel ($mhz)", @sprintf("%.12g", num(:f₀)))
            line("Total bandwidth ($mhz)", @sprintf("%.12g", num(:Δf)))
            line("Number of channels", string(get(meta, :nf, 0)))
            line("Channel bandwidth ($mhz)", @sprintf("%.12g", num(:δf)))
        elseif band ∈ ("X-ray", "Gamma")
            line("Field-of-view diameter (arcsec)", @sprintf("%.2f", num(:fov)))
            line("Central energy (kev)", @sprintf("%.1f", num(:E₀)))
            line("Energy bandpass (kev)", @sprintf("%.1f", num(:ΔE)))
        else
            line("Photometric filter used", str(:photofilter))
            line("Field-of-view diameter (arcsec)", @sprintf("%.2f", num(:fov)))
            line("Central wavelength (nm)", @sprintf("%.1f", num(:λ₀)))
            line("Bandpass (nm)", @sprintf("%.1f", num(:Δλ)))
        end
    end
    line("Data analyzed by", str(:analyst))
    print(s, " ", NOTES, "\n    ", get(meta, :notes, ""), "\n\n")
    text = String(take!(s))
    return get(meta, :crlf, false) ? replace(text, "\n" => "\r\n") : text
end

"""
    saveinf(f, meta)

Save a PRESTO `.inf` file, as PRESTO's `writeinf` does. A file loaded with
[`loadinf`](@ref) is written back byte for byte. The file is written
atomically.
"""
saveinf(f::AbstractString, meta) = atomically(s -> saveinf(s, meta), f)
saveinf(s::IO, meta) = (write(s, inftext(meta)); nothing)
