# Helpers for the conformance tests shared by the Python, C++, Rust and Julia
# priwo. The test data, and the values every implementation must read from
# them, live in the Python priwo's tests/data.

using JSON
using SHA

"""The shared test data: `PRIWO_TEST_DATA`, or a checkout of priwo beside this one."""
const DATA = get(ENV, "PRIWO_TEST_DATA") do
    normpath(joinpath(@__DIR__, "..", "..", "..", "py", "priwo", "tests", "data"))
end

datafile(name) = joinpath(DATA, name)

"""The names of the shared test files whose expected format is in `formats`."""
function datafiles(formats)
    names = String[]
    for name in sort(readdir(DATA))
        isfile(datafile(name)) || continue
        expected(name)["format"] ∈ formats && push!(names, name)
    end
    return names
end

expected(name) = JSON.parse(read(joinpath(DATA, "expected", "$name.json"), String))

dtypename(::Type{UInt8}) = "uint8"
dtypename(::Type{Int8}) = "int8"
dtypename(::Type{UInt16}) = "uint16"
dtypename(::Type{Int16}) = "int16"
dtypename(::Type{Float32}) = "float32"
dtypename(::Type{Float64}) = "float64"
dtypename(::Type{ComplexF32}) = "complex64"

firstvalue(x::Integer) = Int64(x)
firstvalue(x::AbstractFloat) = Float64(x)

"""
    describe(samples, shape; dtype)

The record of an array whose samples are given in file order: its dtype, its
shape (in the Python priwo's order), the SHA-256 of its samples written
little-endian, and its first four values.
"""
function describe(samples::AbstractVector{T}, shape; dtype = dtypename(T)) where {T}
    bytes = reinterpret(UInt8, htol.(samples))
    first = if T <: Complex
        Any[Float64(f(z)) for z in samples[1:min(4, end)] for f in (real, imag)]
    else
        Any[firstvalue(x) for x in samples[1:min(4, end)]]
    end
    return Dict{String, Any}(
        "dtype" => dtype,
        "shape" => collect(shape),
        "sha256" => bytes2hex(sha256(collect(bytes))),
        "first" => first,
    )
end

"""
    same(a, b, at, errors)

Compare a JSON value `a` (expected) with `b` (actual): objects regardless of
key order, integers and floats by value but never with each other, and NaN
equal to NaN. Differences are pushed to `errors`.
"""
function same(a, b, at, errors)
    if a isa AbstractDict && b isa AbstractDict
        ka, kb = sort!(String.(collect(keys(a)))), sort!(String.(collect(keys(b))))
        ka == kb || return push!(errors, "$at: keys $ka != $kb")
        for k in ka
            same(a[k], b[k], "$at.$k", errors)
        end
    elseif a isa AbstractVector && b isa AbstractVector
        length(a) == length(b) ||
            return push!(errors, "$at: length $(length(a)) != $(length(b))")
        for (i, (x, y)) in enumerate(zip(a, b))
            same(x, y, "$at[$(i - 1)]", errors)
        end
    elseif a isa Bool || b isa Bool
        (a isa Bool && b isa Bool && a == b) || push!(errors, "$at: $a != $b")
    elseif a isa Integer && b isa Integer
        a == b || push!(errors, "$at: $a != $b")
    elseif a isa AbstractFloat && b isa AbstractFloat
        (a == b || (isnan(a) && isnan(b))) || push!(errors, "$at: $a != $b")
    elseif a isa Number || b isa Number
        push!(errors, "$at: $a ($(typeof(a))) != $b ($(typeof(b)))")
    else
        isequal(a, b) || push!(errors, "$at: $(repr(a)) != $(repr(b))")
    end
    return errors
end

"""Check one shared file: its record against the expected values, and its round-trip."""
function conforms(name, record, rewrite)
    exp = expected(name)
    errors = same(exp["values"], record(datafile(name)), name, String[])
    foreach(e -> @error(e), errors)
    ok = isempty(errors)
    written = mktempdir() do dir
        out = joinpath(dir, name)
        rewrite(datafile(name), out)
        read(out)
    end
    identical = written == read(datafile(name))
    identical || @error "$name: not byte-identical when written back"
    return ok, identical
end
