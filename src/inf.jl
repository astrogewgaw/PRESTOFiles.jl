const INFKEYS = [
    (:filename, "Data file name without suffix"),
    (:telescope, "Telescope used"),
    (:instrument, "Instrument used"),
    (:object, "Object being observed"),
    (:ra, "J2000 Right Ascension (hh:mm:ss.ssss)"),
    (:dec, "J2000 Declination     (dd:mm:ss.ssss)"),
    (:observer, "Data observed by"),
    (:mjd, "Epoch of observation (MJD)"),
    (:barycentered, "Barycentered?           (1 yes, 0 no)"),
    (:nt, "Number of bins in the time series"),
    (:dt, "Width of each time series bin (sec)"),
    (:breaks, "Any breaks in the data? (1 yes, 0 no)"),
    (:emband, "Type of observation (EM band)"),
    (:beamdiam, "Beam diameter (arcsec)"),
    (:dm, "Dispersion measure (cm-3 pc)"),
    (:f₀, "Central freq of low channel (MHz)"),
    (:Δf, "Total bandwidth (MHz)"),
    (:nf, "Number of channels"),
    (:δf, "Channel bandwidth (MHz)"),
    (:photofilter, "Photometric filter used"),
    (:fov, "Field-of-view diameter (arcsec)"),
    (:E₀, "Central energy (kev)"),
    (:ΔE, "Energy bandpass (kev)"),
    (:λ₀, "Central wavelength (nm)"),
    (:Δλ, "Bandpass (nm)"),
    (:analyst, "Data analyzed by"),
]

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

function loadinf(f::AbstractString)
    return open(f) do s
        return loadinf(s)
    end
end

function loadinf(s::IOStream)
    meta = Dict()
    onoffs = Vector()
    notes = String("")
    for line in readlines(s)
        m = match(r"\s+(.+?)\s+=\s+(.+)"i, line)
        if isnothing(m)
            strip(line) == "Any additional notes:" || (notes = notes * " " * strip(line))
        else
            d, v = m[1]::AbstractString, m[2]::AbstractString
            @match d begin
                "Data file name without suffix" => (meta[:filename] = String(v))
                "Telescope used" => (meta[:telescope] = String(v))
                "Instrument used" => (meta[:instrument] = String(v))
                "Object being observed" => (meta[:object] = String(v))
                "J2000 Right Ascension (hh:mm:ss.ssss)" => (meta[:ra] = String(v))
                "J2000 Declination     (dd:mm:ss.ssss)" => (meta[:dec] = String(v))
                "Data observed by" => (meta[:observer] = String(v))
                "Epoch of observation (MJD)" => (meta[:mjd] = parse(Float64, v))
                "Barycentered?           (1=yes, 0=no)" =>
                    (meta[:barycentered] = Bool(parse(Int64, v) != 0))
                "Barycentered?           (1 yes, 0 no)" =>
                    (meta[:barycentered] = Bool(parse(Int64, v) != 0))
                "Number of bins in the time series" => (meta[:nt] = parse(Int64, v))
                "Width of each time series bin (sec)" => (meta[:dt] = parse(Float64, v))
                "Any breaks in the data? (1=yes, 0=no)" =>
                    (meta[:breaks] = Bool(parse(Int64, v) != 0))
                "Any breaks in the data? (1 yes, 0 no)" =>
                    (meta[:breaks] = Bool(parse(Int64, v) != 0))
                "Type of observation (EM band)" => (meta[:emband] = String(v))
                "Beam diameter (arcsec)" => (meta[:beamdiam] = parse(Float64, v))
                "Dispersion measure (cm-3 pc)" => (meta[:dm] = parse(Float64, v))
                "Central freq of low channel (MHz)" => (meta[:f₀] = parse(Float64, v))
                "Total bandwidth (MHz)" => (meta[:Δf] = parse(Float64, v))
                "Number of channels" => (meta[:nf] = parse(Int64, v))
                "Channel bandwidth (MHz)" => (meta[:δf] = parse(Float64, v))
                "Field-of-view diameter (arcsec)" => (meta[:fov] = parse(Float64, v))
                "Central energy (kev)" => (meta[:E₀] = parse(Float64, v))
                "Energy bandpass (kev)" => (meta[:ΔE] = parse(Float64, v))
                "Photometric filter used" => (meta[:photofilter] = String(v))
                "Central wavelength (nm)" => (meta[:λ₀] = parse(Float64, v))
                "Bandpass (nm)" => (meta[:Δλ] = parse(Float64, v))
                "Data analyzed by" => (meta[:analyst] = String(v))
                _ => push!(onoffs, parse.(Int64, split(v, ",")))
            end
        end
    end
    meta[:onoffs] = onoffs
    meta[:notes] = strip(notes)
    return meta
end

infline(s::IO, label, value) = println(s, " ", rpad(label, 39), "=  ", value)

function saveinf(f::AbstractString, meta)
    return open(f, "w") do s
        return saveinf(s, meta)
    end
end

function saveinf(s::IO, meta)
    for (key, label) in INFKEYS
        haskey(meta, key) || continue
        value = meta[key]
        infline(s, label, key == :mjd ? @sprintf("%.15f", value) : fmt(value))
        if key == :breaks && value
            for (i, (on, off)) in enumerate(meta[:onoffs])
                infline(
                    s,
                    @sprintf("On/Off bin pair #%3d", i),
                    rpad(string(on), 11) * ", " * string(off),
                )
            end
        end
    end
    println(s, " Any additional notes:")
    for note in split(get(meta, :notes, ""), '\n')
        println(s, "    ", note)
    end
    return nothing
end
