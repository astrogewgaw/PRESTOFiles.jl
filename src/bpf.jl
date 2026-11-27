using Match

function numerals(s)
    ms = eachmatch(r"[+-]?(?:0|[1-9]\d*)(?:\.\d*)?(?:[eE][+\-]?\d+)?", s)
    v = [parse(Float64, m.match) for m in ms]
    isempty(v) ? nothing : (length(v) == 1 ? v[1] : v)
end

function numerals!(meta, key, s)
    v = numerals(s)
    if v isa Vector
        meta[key], meta[Symbol(key, :_err)] = v
    else
        meta[key] = v
    end
end

function loadbpf(f::AbstractString)
    open(f) do s
        loadbpf(s)
    end
end

function loadbpf(s::IOStream)
    meta = Dict()
    data = Vector{Float64}()
    for line in readlines(s)
        if startswith(line, "#")
            m = match(r"#\s+(.+?)\s+[=<>]\s+(.+)", line)
            isnothing(m) && continue
            d, v = m
            v = strip(v)
            @match d begin
                "Input file" => (meta[:filename] = String(v))
                "Candidate" => (meta[:candidate] = String(v))
                "Telescope" => (meta[:telescope] = String(v))
                "Epoch_topo" => numerals!(meta, :tepoch, v)
                "Epoch_bary" => numerals!(meta, :bepoch, v)
                "T_sample" => numerals!(meta, :dt, v)
                "Data Folded" => (meta[:nsamp] = parse(Int64, v))
                "Data Avg" => numerals!(meta, :datamean, v)
                "Data StdDev" => numerals!(meta, :datastdv, v)
                "Profile Bins" => (meta[:nbin] = parse(Int64, v))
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
            isnothing(m) || push!(data, parse(Float64, m[1]))
        end
    end
    meta, data
end
