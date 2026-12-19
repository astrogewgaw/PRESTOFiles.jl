function numerals(s)
    ms = eachmatch(r"[+-]?(?:0|[1-9]\d*)(?:\.\d*)?(?:[eE][+\-]?\d+)?", s)
    v = [parse(Float64, m.match) for m in ms]
    return isempty(v) ? nothing : (length(v) == 1 ? v[1] : v)
end

function numerals!(meta, key, s)
    v = numerals(s)
    return if v isa Vector
        meta[key], meta[Symbol(key, :_err)] = v
    else
        meta[key] = v
    end
end

function loadbpf(f::AbstractString)
    return open(f) do s
        return loadbpf(s)
    end
end

function loadbpf(s::IOStream)
    meta = Dict()
    data = Vector{Float64}()
    for line in readlines(s)
        if startswith(line, "#")
            m = match(r"#\s+(.+?)\s+[=<>]\s+(.+)", line)
            isnothing(m) && continue
            d, v = m[1]::AbstractString, m[2]::AbstractString
            v = strip(v)
            @match d begin
                "Input file" => (meta[:filename] = String(v))
                "Candidate" => (meta[:candidate] = String(v))
                "Telescope" => (meta[:telescope] = String(v))
                "Epoch_topo" => numerals!(meta, :tepoch, v)
                "Epoch_bary" => numerals!(meta, :bepoch, v)
                "T_sample" => numerals!(meta, :dt, v)
                "Data Folded" => (meta[:nsamp] = v == "N/A" ? nothing : parse(Int64, v))
                "Data Avg" => numerals!(meta, :datamean, v)
                "Data StdDev" => numerals!(meta, :datastdv, v)
                "Profile Bins" => (meta[:nbin] = v == "N/A" ? nothing : parse(Int64, v))
                "Profile Avg" => numerals!(meta, :profmean, v)
                "Profile StdDev" => numerals!(meta, :profstdv, v)
                "Reduced chi-sqr" => numerals!(meta, :redchisqr, v)
                "Prob(Noise)" => (meta[:sigma] = last(numerals(v)))
                "Best DM" => numerals!(meta, :dm, v)
                "P_topo (ms)" => numerals!(meta, :ptopo, v)
                "P'_topo (s/s)" => numerals!(meta, :pdtopo, v)
                "P''_topo (s/s^2)" => numerals!(meta, :pddtopo, v)
                "P_bary (ms)" => numerals!(meta, :pbary, v)
                "P'_bary (s/s)" => numerals!(meta, :pdbary, v)
                "P''_bary (s/s^2)" => numerals!(meta, :pddbary, v)
                "P_orb (s)" => numerals!(meta, :porb, v)
                "asin(i)/c (s)" => numerals!(meta, :asinibyc, v)
                "eccentricity" => numerals!(meta, :eccentricity, v)
                "w (rad)" => numerals!(meta, :w, v)
                "T_peri" => numerals!(meta, :tperi, v)
                _ => error("Unknown key in bestprof header: $d")
            end
        else
            m = match(r"^\s*\d+\s+(\S+)", line)
            isnothing(m) || push!(data, parse(Float64, m[1]::AbstractString))
        end
    end
    return meta, data
end

const BPFKEYS = [
    ("Input file", :filename),
    ("Candidate", :candidate),
    ("Telescope", :telescope),
    ("Epoch_topo", :tepoch),
    ("Epoch_bary", :bepoch),
    ("T_sample", :dt),
    ("Data Folded", :nsamp),
    ("Data Avg", :datamean),
    ("Data StdDev", :datastdv),
    ("Profile Bins", :nbin),
    ("Profile Avg", :profmean),
    ("Profile StdDev", :profstdv),
    ("Reduced chi-sqr", :redchisqr),
    ("Prob(Noise)", :sigma),
    ("Best DM", :dm),
    ("P_topo (ms)", :ptopo),
    ("P'_topo (s/s)", :pdtopo),
    ("P''_topo (s/s^2)", :pddtopo),
    ("P_bary (ms)", :pbary),
    ("P'_bary (s/s)", :pdbary),
    ("P''_bary (s/s^2)", :pddbary),
    ("P_orb (s)", :porb),
    ("asin(i)/c (s)", :asinibyc),
    ("eccentricity", :eccentricity),
    ("w (rad)", :w),
    ("T_peri", :tperi),
]

function savebpf(f::AbstractString, meta, data)
    return open(f, "w") do s
        return savebpf(s, meta, data)
    end
end

function savebpf(s::IO, meta, data::AbstractVector{<:Real})
    for (label, key) in BPFKEYS
        value = get(meta, key, nothing)
        value = if (key in (:tepoch, :bepoch) && !isnothing(value))
            @sprintf("%.12f", value)
        else
            fmt(value)
        end
        if key == :sigma
            println(s, "# ", rpad(label, 17), "<  0   (~", value, " sigma)")
        else
            err = get(meta, Symbol(key, :_err), nothing)
            isnothing(err) || (value = rpad(value, 17) * " +/- " * fmt(err))
            println(s, "# ", rpad(label, 17), "=  ", value)
        end
    end
    println(s, "#"^54)
    for (i, x) in enumerate(data)
        @printf(s, "%4d  %.7g\n", i - 1, x)
    end
    return nothing
end
