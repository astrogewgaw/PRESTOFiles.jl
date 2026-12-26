# Methods on TimeDomainRadioData's containers.

# A header value with a typed counterpart is kept raw in `info.extras` as well.
# On save the raw value is written back when it still agrees with the typed
# field, so an unchanged file round-trips exactly. Otherwise the value is
# rebuilt from the typed field.

# --- sky positions: "hh:mm:ss.ssss" / "-dd:mm:ss.ssss" <-> degrees -------------

function sexa2deg(s::AbstractString, scale::Real)
    parts = parse.(Float64, split(strip(s), ':'))
    a = sum(abs(p) / 60^(i - 1) for (i, p) in enumerate(parts))
    return (startswith(strip(s), '-') ? -1 : 1) * scale * a
end

function deg2sexa(v::Real, scale::Real)
    total = round(abs(v) / scale * 3600; digits = 4)
    d = fld(total, 3600)
    m = fld(total - 3600d, 60)
    s = total - 3600d - 60m
    return @sprintf("%s%02d:%02d:%07.4f", v < 0 ? "-" : "", d, m, s)
end

parseangle(meta, key, scale) =
    haskey(meta, key) && meta[key] != UNKNOWN ? sexa2deg(meta[key], scale) : NaN

function angle(i::ObservationInfo, key, deg, scale)
    isnan(deg) && return nothing
    raw = get(i.extras, key, nothing)
    return if raw !== nothing && isapprox(sexa2deg(raw, scale), deg; atol = 1.0e-9)
        raw
    else
        deg2sexa(deg, scale)
    end
end

function setangles!(meta, i::ObservationInfo)
    delete!(meta, :ra)
    delete!(meta, :dec)
    # PRESTO writes "Unknown" for a position it does not have.
    meta[:ra] = something(angle(i, :ra, i.ra, 15), UNKNOWN)
    meta[:dec] = something(angle(i, :dec, i.dec, 1), UNKNOWN)
    return meta
end

function extras(meta, typed)
    return Dict{Symbol, Any}(Symbol(k) => v for (k, v) in meta if Symbol(k) ∉ typed)
end

# Optional string keys: written if they were in the original header or are now set.
function setstring!(meta, key, value)
    (haskey(meta, key) || !isempty(value)) && (meta[key] = value)
    return meta
end

# --- .dat / .inf <-> TimeSeries ----------------------------------------------

const DATTYPED = (:nt, :dt, :mjd)

function loaddat(::Type{TimeSeries}, f)
    meta, data = loaddat(f)
    i = ObservationInfo(;
        source = get(meta, :object, ""),
        telescope = get(meta, :telescope, ""),
        backend = get(meta, :instrument, ""),
        ra = parseangle(meta, :ra, 15),
        dec = parseangle(meta, :dec, 1),
        barycentric = get(meta, :barycentered, false),
        extras = extras(meta, DATTYPED),
    )
    return TimeSeries(data, meta[:dt], meta[:mjd], get(meta, :dm, 0.0), i)
end

function savedat(f, ts::TimeSeries)
    i = info(ts)
    meta = Dict{Symbol, Any}(i.extras)
    meta[:nt] = nsamples(ts)
    meta[:dt] = sampletime(ts)
    meta[:mjd] = starttime(ts)
    (haskey(meta, :dm) || dm(ts) != 0) && (meta[:dm] = dm(ts))
    setstring!(meta, :object, i.source)
    setstring!(meta, :telescope, i.telescope)
    setstring!(meta, :instrument, i.backend)
    (haskey(meta, :barycentered) || i.barycentric) &&
        (meta[:barycentered] = i.barycentric)
    haskey(meta, :breaks) || (meta[:breaks] = false)
    haskey(meta, :onoffs) || (meta[:onoffs] = [])
    f isa AbstractString &&
        !haskey(meta, :filename) &&
        (meta[:filename] = first(splitext(basename(f))))
    setangles!(meta, i)
    return savedat(f, meta, parent(ts))
end

# --- .pfd <-> FoldedCube -------------------------------------------------------

const PFDTYPED = (:nbin, :nsub, :npart, :bestdm, :candname, :telescope)
const PFDREQUIRED = (
    :ndms,
    :nperiods,
    :npdots,
    :nchan,
    :pstep,
    :pdstep,
    :dmstep,
    :ndmfact,
    :npfact,
    :filename,
    :pgdev,
    :ra,
    :dec,
    :dt,
    :T₀,
    :Tₙ,
    :tepoch,
    :bepoch,
    :vavg,
    :f₀,
    :df,
    :topo,
    :bary,
    :fold,
    :orb,
    :dms,
    :periods,
    :pdots,
    :stats,
)

# prepfold's subband frequencies: each subband is referenced to its highest
# channel, the frequency its channels were dedispersed to.
function subfreqs(f₀, df, nchan, nsub)
    subdf = df * (nchan ÷ nsub)
    lo = f₀ + subdf - df
    return [lo + k * subdf for k in 0:(nsub - 1)]
end

function loadpfd(::Type{FoldedCube}, f)
    meta, data = loadpfd(f)
    nsub = Int(meta[:nsub])
    freqs = subfreqs(meta[:f₀], meta[:df], Int(meta[:nchan]), nsub)
    numdata = meta[:stats][1, 1, :]
    subtimes = meta[:dt] .* (cumsum(numdata) .- numdata)
    bary = meta[:bepoch] != 0
    fold = meta[:fold]
    eph = FoldEphemeris(
        fold[:f], fold[:fd], fold[:fdd], bary ? meta[:bepoch] : meta[:tepoch]
    )
    i = ObservationInfo(;
        source = meta[:candname],
        telescope = meta[:telescope],
        ra = parseangle(meta, :ra, 15),
        dec = parseangle(meta, :dec, 1),
        barycentric = bary,
        extras = extras(meta, PFDTYPED),
    )
    return FoldedCube(data, freqs, subtimes, eph, meta[:bestdm], i, NaN, meta[:dt])
end

function savepfd(f, cube::FoldedCube)
    i = info(cube)
    absent = [k for k in PFDREQUIRED if !haskey(i.extras, k)]
    isempty(absent) || throw(
        ArgumentError(
            "saving a FoldedCube as .pfd needs PRESTO's header in info(cube).extras " *
                "(load the cube with loadpfd(FoldedCube, f)); missing: " *
                "$(join(absent, ", "))",
        ),
    )
    meta = Dict{Symbol, Any}(i.extras)
    nbin, nsub, npart = size(cube)
    meta[:nbin], meta[:nsub], meta[:npart] = nbin, nsub, npart
    meta[:bestdm] = dm(cube)
    isnan(sampletime(cube)) || (meta[:dt] = sampletime(cube))
    meta[:candname] = i.source
    meta[:telescope] = i.telescope
    eph = ephemeris(cube)
    meta[:fold] = merge(
        meta[:fold], Dict(:f => eph.f0, :fd => eph.f1, :fdd => eph.f2)
    )
    meta[i.barycentric ? :bepoch : :tepoch] = eph.epoch
    # Keep f₀ and df unless the cube's frequencies no longer follow from them.
    nchan = Int(meta[:nchan])
    if !(subfreqs(meta[:f₀], meta[:df], nchan, nsub) ≈ freqs(cube))
        fs = freqs(cube)
        subdf = nsub > 1 ? fs[2] - fs[1] : meta[:df] * (nchan ÷ nsub)
        nsub > 1 && all(≈(subdf), diff(fs)) || throw(
            ArgumentError(
                ".pfd needs uniformly spaced ascending subband frequencies"
            ),
        )
        meta[:df] = subdf / (nchan ÷ nsub)
        meta[:f₀] = fs[1] - subdf + meta[:df]
    end
    setangles!(meta, i)
    return savepfd(f, meta, parent(cube))
end

# --- .bestprof <-> PulseProfile ---------------------------------------------------

const BPFTYPED = (:nbin, :dm, :candidate, :telescope)
const BPFPERIOD = (
    :ptopo,
    :pdtopo,
    :pddtopo,
    :pbary,
    :pdbary,
    :pddbary,
    :ptopo_err,
    :pdtopo_err,
    :pddtopo_err,
    :pbary_err,
    :pdbary_err,
    :pddbary_err,
)

nz(x) = something(x, 0.0)

# Period (s), its derivative and second derivative <-> f, ḟ, f̈. The map is its own inverse.
pderivs(p, pd, pdd) = (1 / p, -pd / p^2, 2pd^2 / p^3 - pdd / p^2)

function bpfephemeris(meta)
    bary = get(meta, :pbary, nothing) !== nothing
    s = bary ? "bary" : "topo"
    p = get(meta, Symbol(:p, s), nothing)
    p === nothing && return nothing, bary
    f0, f1, f2 = pderivs(
        p / 1000,
        nz(get(meta, Symbol(:pd, s), 0.0)),
        nz(get(meta, Symbol(:pdd, s), 0.0)),
    )
    epoch = nz(get(meta, bary ? :bepoch : :tepoch, 0.0))
    return FoldEphemeris(f0, f1, f2, epoch), bary
end

function loadbpf(::Type{PulseProfile}, f)
    meta, data = loadbpf(f)
    eph, bary = bpfephemeris(meta)
    eph === nothing && throw(ArgumentError("the .bestprof file has no period"))
    i = ObservationInfo(;
        source = something(get(meta, :candidate, ""), ""),
        telescope = something(get(meta, :telescope, ""), ""),
        barycentric = bary,
        extras = extras(meta, BPFTYPED),
    )
    return PulseProfile(
        data,
        eph,
        nz(get(meta, :dm, 0.0)),
        i,
        NaN,
        something(get(meta, :dt, nothing), NaN),
    )
end

function sameephemeris(a::FoldEphemeris, b::FoldEphemeris)
    return isapprox(a.f0, b.f0; rtol = 1.0e-12) &&
        isapprox(a.f1, b.f1; rtol = 1.0e-9, atol = 1.0e-30) &&
        isapprox(a.f2, b.f2; rtol = 1.0e-9, atol = 1.0e-40) &&
        a.epoch == b.epoch
end

function savebpf(f, prof::PulseProfile)
    i = info(prof)
    meta = Dict{Symbol, Any}(i.extras)
    meta[:nbin] = nbins(prof)
    meta[:dm] = dm(prof)
    isnan(sampletime(prof)) || (meta[:dt] = sampletime(prof))
    setstring!(meta, :candidate, i.source)
    setstring!(meta, :telescope, i.telescope)
    eph = ephemeris(prof)
    raw, _ = bpfephemeris(meta)
    if raw === nothing ||
            !sameephemeris(raw, eph) ||
            i.barycentric != (get(meta, :pbary, nothing) !== nothing)
        for k in BPFPERIOD
            delete!(meta, k)
        end
        s = i.barycentric ? "bary" : "topo"
        p, pd, pdd = pderivs(eph.f0, eph.f1, eph.f2)
        meta[Symbol(:p, s)] = 1000p
        meta[Symbol(:pd, s)] = pd
        meta[Symbol(:pdd, s)] = pdd
        meta[i.barycentric ? :bepoch : :tepoch] = eph.epoch
    end
    return savebpf(f, meta, parent(prof))
end
