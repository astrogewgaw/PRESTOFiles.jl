# PRESTO's .bestprof files: prepfold's summary of a fold, and its best
# profile. The header is kept as text, entry by entry, so that every value
# keeps the digits prepfold printed; the typed keys are parsed from it.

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

# The typed keys and values of one header entry. Unknown entries have none.
function typedvalues(label, value)
    meta = Dict{Symbol, Any}()
    v = String(strip(value))
    @match label begin
        "Input file" => (meta[:filename] = v)
        "Candidate" => (meta[:candidate] = v)
        "Telescope" => (meta[:telescope] = v)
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
        _ => nothing
    end
    return meta
end

# Width of the key column, after "# ".
const KEYWIDTH = 17

"""
    loadbpf(f)

Load a PRESTO `.bestprof` file: an `OrderedDict` of its header, and the
profile. `meta[:header]` holds the header entries verbatim, as
`(key, sep, value)` tuples; the other keys (`:ptopo`, `:ptopo_err`, `:dm`, …)
are parsed from them. `meta[:crlf]` records the line endings.
"""
function loadbpf(f::AbstractString)
    return open(f) do s
        return loadbpf(s)
    end
end

function loadbpf(s::IO)
    raw = read(s, String)
    crlf = occursin("\r\n", raw)
    text = crlf ? replace(raw, "\r\n" => "\n") : raw
    lines = split(chomp(text), '\n')
    meta = OrderedDict{Symbol, Any}()
    header = Tuple{String, Char, String}[]
    data = Float64[]
    i = 1
    ruled = false
    while i ≤ length(lines)
        line = lines[i]
        i += 1
        if startswith(line, "##")
            ruled = true
            break
        end
        startswith(line, "# ") || throw(ArgumentError("line $(i - 1): expected `# key = value`"))
        body = line[3:end]
        at = if length(body) > KEYWIDTH && body[KEYWIDTH + 1] ∈ ('=', '<')
            KEYWIDTH + 1
        else
            findfirst(∈(('=', '<')), body)
        end
        at === nothing && throw(ArgumentError("line $(i - 1): no `=` or `<`"))
        value = body[(at + 1):end]
        value = startswith(value, "  ") ? value[3:end] : lstrip(value)
        push!(header, (String(strip(body[1:(at - 1)])), body[at], String(value)))
    end
    ruled || throw(ArgumentError("no profile"))
    for line in lines[i:end]
        isempty(strip(line)) && continue
        words = split(line)
        length(words) == 2 || throw(ArgumentError("expected `bin value`, got `$line`"))
        parse(Int64, words[1]) == length(data) ||
            throw(ArgumentError("expected bin $(length(data)), got `$line`"))
        push!(data, parse(Float64, words[2]))
    end
    for (key, _, value) in header
        merge!(meta, typedvalues(key, value))
    end
    meta[:header] = header
    meta[:crlf] = crlf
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

# A header entry formatted afresh from the typed values of `meta`.
function bpfentry(meta, label, key)
    value = get(meta, key, nothing)
    value = if key in (:tepoch, :bepoch) && !isnothing(value)
        @sprintf("%.12f", value)
    else
        fmt(value)
    end
    key == :sigma && return (label, '<', "0   (~" * value * " sigma)")
    err = get(meta, Symbol(key, :_err), nothing)
    isnothing(err) || (value = rpad(value, 17) * " +/- " * fmt(err))
    return (label, '=', value)
end

# The header to write: each entry as read, unless the typed values it gives
# have changed since; then it is formatted afresh. A known entry missing from
# the header is added in its place if its typed value is set.
function bpfheader(meta)
    haskey(meta, :header) || return [bpfentry(meta, label, key) for (label, key) in BPFKEYS]
    out = Tuple{String, Char, String}[]
    for (label, sep, value) in meta[:header]
        derived = typedvalues(label, value)
        changed = any(!isequal(get(meta, k, nothing), v) for (k, v) in derived)
        i = findfirst(p -> first(p) == label, BPFKEYS)
        push!(out, changed && i !== nothing ? bpfentry(meta, BPFKEYS[i]...) : (label, sep, value))
    end
    for (i, (label, key)) in enumerate(BPFKEYS)
        any(e -> first(e) == label, out) && continue
        isnothing(get(meta, key, nothing)) && continue
        prev = findlast(e -> any(p -> first(p) == first(e), BPFKEYS[1:(i - 1)]), out)
        insert!(out, prev === nothing ? 1 : prev + 1, bpfentry(meta, label, key))
    end
    return out
end

function bpftext(meta, data)
    s = IOBuffer()
    for (label, sep, value) in bpfheader(meta)
        print(s, "# ", rpad(label, KEYWIDTH), sep, "  ", value, "\n")
    end
    print(s, "#"^54, "\n")
    for (i, x) in enumerate(data)
        @printf(s, "%4d  %.7g\n", i - 1, x)
    end
    text = String(take!(s))
    return get(meta, :crlf, false) ? replace(text, "\n" => "\r\n") : text
end

"""
    savebpf(f, meta, data)

Save a PRESTO `.bestprof` file. A file loaded with [`loadbpf`](@ref) is
written back byte for byte; an edited typed value reformats only its own
entry. The file is written atomically.
"""
savebpf(f::AbstractString, meta, data) = atomically(s -> savebpf(s, meta, data), f)
savebpf(s::IO, meta, data::AbstractVector{<:Real}) = (write(s, bpftext(meta, data)); nothing)
