using Aqua
using PRESTOFiles
using Test
using TimeDomainRadioData

include("common.jl")

i64(x) = Int64(x)

# The records of PRESTO files, in the Python priwo's keys.
function infrecord(meta)
    r = Dict{String, Any}("filename" => meta[:filename], "telescope" => meta[:telescope])
    if meta[:telescope] != PRESTOFiles.FAKE
        for k in (:instrument, :object, :ra, :dec, :observer)
            r[String(k)] = meta[k]
        end
        r["mjdi"], r["mjdf"], r["barycentered"] = meta[:mjdi], meta[:mjdf], meta[:barycentered]
    end
    r["nsamples"], r["samptime"] = meta[:nt], meta[:dt]
    if haskey(meta, :emband)
        band = r["emband"] = meta[:emband]
        names = if band == "Radio"
            (:beamdiam => "beamdiam", :dm => "dm", :f₀ => "cfreq", :Δf => "bw", :nf => "nchannels", :δf => "chanwidth")
        elseif band ∈ ("X-ray", "Gamma")
            (:fov => "fov", :E₀ => "cE", :ΔE => "bpE")
        else
            (:photofilter => "filter", :fov => "fov", :λ₀ => "cwaveln", :Δλ => "bandpass")
        end
        for (k, name) in names
            r[name] = meta[k]
        end
    end
    r["analyst"] = meta[:analyst]
    r["onoffs"] = [collect(p) for p in meta[:onoffs]]
    r["notes"], r["legacy_labels"], r["crlf"] = meta[:notes], meta[:legacy_labels], meta[:crlf]
    return r
end

position(p, names) = Dict(
    "power" => Float64(p[:power]),
    (String(n) => p[n] for n in names)...,
)

function pfdrecord(meta, data)
    r = Dict{String, Any}()
    names = (
        :ndms => "ndms", :nperiods => "nperiods", :npdots => "npdots", :nsub => "nsub",
        :npart => "npart", :nbin => "nbins", :nchan => "nchan", :pstep => "pstep",
        :pdstep => "pdstep", :dmstep => "dmstep", :ndmfact => "ndmfact", :npfact => "npfact",
        :filename => "filename", :candname => "candname", :telescope => "telescope",
        :pgdev => "pgdev", :ra => "ra", :dec => "dec", :dt => "tsamp", :T₀ => "startT",
        :Tₙ => "endT", :tepoch => "tepoch", :bepoch => "bepoch", :vavg => "avgvoverc",
        :f₀ => "lofreq", :df => "chanwid", :bestdm => "bestdm",
    )
    for (k, name) in names
        v = meta[k]
        r[name] = v isa Integer ? i64(v) : v
    end
    r["topo"] = position(meta[:topo], (:p, :pd, :pdd))
    r["bary"] = position(meta[:bary], (:p, :pd, :pdd))
    r["fold"] = position(meta[:fold], (:f, :fd, :fdd))
    r["orbital"] = Dict(String(k) => v for (k, v) in meta[:orb])
    for k in (:dms, :periods, :pdots)
        r[String(k)] = describe(meta[k], (length(meta[k]),))
    end
    nbin, nsub, npart = size(data)
    r["profs"] = describe(vec(data), (npart, nsub, nbin))
    r["stats"] = describe(vec(meta[:stats]), (npart, nsub, 7))
    r["endian"] = String(meta[:endian])
    return r
end

function record(path)
    ext = splitext(path)[2]
    if ext == ".inf"
        return infrecord(loadinf(path))
    elseif ext == ".dat"
        meta, data = loaddat(path)
        return Dict("nsamples" => meta[:nt], "data" => describe(data, (length(data),)))
    elseif ext == ".fft"
        meta, data = loadfft(path)
        return Dict("nsamples" => meta[:nt], "data" => describe(data, (length(data),)))
    elseif ext == ".pfd"
        return pfdrecord(loadpfd(path)...)
    else
        meta, data = loadbpf(path)
        header = [Any[k, string(sep), v] for (k, sep, v) in meta[:header]]
        return Dict(
            "header" => header, "crlf" => meta[:crlf], "profile" => describe(data, (length(data),)),
        )
    end
end

function rewrite(path, out)
    ext = splitext(path)[2]
    return if ext == ".inf"
        saveinf(out, loadinf(path))
    elseif ext == ".dat"
        savedat(out, loaddat(path)...)
    elseif ext == ".fft"
        savefft(out, loadfft(path)...)
    elseif ext == ".pfd"
        savepfd(out, loadpfd(path)...)
    else
        savebpf(out, loadbpf(path)...)
    end
end

crlf(text) = replace(text, "\n" => "\r\n")

@testset "PRESTOFiles.jl" begin
    formats = ("presto.inf", "presto.dat", "presto.fft", "presto.pfd", "presto.bestprof")
    @testset "Conformance: $name" for name in datafiles(formats)
        ok, identical = conforms(name, record, rewrite)
        @test ok
        @test identical
    end

    mktempdir() do dir
        @testset "inf" begin
            meta = loadinf(datafile("test.inf"))
            @test meta[:mjd] == meta[:mjdi] + meta[:mjdf]
            @test isempty(meta[:onoffs]) && !meta[:breaks]
            @test loadinf(datafile("test_radio_breaks.inf"))[:onoffs] == [(0, 14), (15, 15)]
            @test loadinf(datafile("test_xray.inf"))[:legacy_labels]

            meta[:dm] = 10.5
            meta[:onoffs] = [(0, 99), (200, 299)]
            out = joinpath(dir, "edited.inf")
            saveinf(out, meta)
            text = read(out, String)
            @test occursin(" Dispersion measure (cm-3 pc)           =  10.5\n", text)
            @test occursin(" Any breaks in the data? (1 yes, 0 no)  =  1\n", text)
            @test occursin(" On/Off bin pair #  2                   =  200        , 299        \n", text)
            @test loadinf(out)[:onoffs] == meta[:onoffs]

            # CRLF line endings are kept.
            write(joinpath(dir, "crlf.inf"), crlf(read(datafile("test.inf"), String)))
            m = loadinf(joinpath(dir, "crlf.inf"))
            @test m[:crlf]
            saveinf(joinpath(dir, "again.inf"), m)
            @test read(joinpath(dir, "again.inf")) == read(joinpath(dir, "crlf.inf"))

            # An unknown label is an error, not an on/off pair.
            bad = replace(read(datafile("test.inf"), String), "Data observed by" => "Data observed at")
            write(joinpath(dir, "bad.inf"), bad)
            @test_throws ArgumentError loadinf(joinpath(dir, "bad.inf"))
        end

        @testset "dat and fft" begin
            meta, data = loaddat(datafile("test.dat"))
            out = joinpath(dir, "short.dat")
            @test_throws DimensionMismatch savedat(out, meta, data[1:(end - 1)])
            @test !isfile(out) && !isfile(joinpath(dir, "short.inf"))
            meta, data = loadfft(datafile("test.fft"))
            out = joinpath(dir, "short.fft")
            @test_throws DimensionMismatch savefft(out, meta, data[1:10])
            @test !isfile(out)
        end

        @testset "bestprof" begin
            meta, data = loadbpf(datafile("test.bestprof"))
            @test meta[:telescope] == "GMRT"
            @test meta[:ptopo] == 5.85347537656615
            @test meta[:ptopo_err] == 5.16e-8
            meta[:telescope] = "Parkes"
            out = joinpath(dir, "edited.bestprof")
            savebpf(out, meta, data)
            @test read(out, String) ==
                replace(read(datafile("test.bestprof"), String), "GMRT\n" => "Parkes\n"; count = 1)

            write(joinpath(dir, "crlf.bestprof"), crlf(read(datafile("test.bestprof"), String)))
            m, d = loadbpf(joinpath(dir, "crlf.bestprof"))
            @test m[:crlf]
            savebpf(joinpath(dir, "again.bestprof"), m, d)
            @test read(joinpath(dir, "again.bestprof")) == read(joinpath(dir, "crlf.bestprof"))
        end

        @testset "pfd" begin
            meta, data = loadpfd(datafile("test.pfd"))
            @test size(data) == (meta[:nbin], meta[:nsub], meta[:npart])
            @test meta[:endian] == :little

            # Big-endian files.
            big = copy(meta)
            big[:endian] = :big
            savepfd(joinpath(dir, "big.pfd"), big, data)
            m, d = loadpfd(joinpath(dir, "big.pfd"))
            @test m[:endian] == :big && d == data && m[:ra] == meta[:ra]

            # Older files, without a position.
            old = copy(meta)
            old[:ra] = old[:dec] = "Unknown"
            savepfd(joinpath(dir, "old.pfd"), old, data)
            @test filesize(joinpath(dir, "old.pfd")) == filesize(datafile("test.pfd")) - 32
            m, d = loadpfd(joinpath(dir, "old.pfd"))
            @test m[:ra] == "Unknown" && m[:dt] == meta[:dt] && d == data
            @test isequal(m[:stats], meta[:stats])

            # Invalid input, truncated and padded files.
            bad = copy(meta)
            bad[:ra] = "16h46m18s"
            @test_throws ArgumentError savepfd(joinpath(dir, "bad.pfd"), bad, data)
            @test !isfile(joinpath(dir, "bad.pfd"))
            bytes = read(datafile("test.pfd"))
            write(joinpath(dir, "short.pfd"), bytes[1:(end - 8)])
            @test_throws EOFError loadpfd(joinpath(dir, "short.pfd"))
            write(joinpath(dir, "long.pfd"), vcat(bytes, zeros(UInt8, 8)))
            @test_throws ArgumentError loadpfd(joinpath(dir, "long.pfd"))
        end
    end

    @testset "Values that would be misread" begin
        mktempdir() do dir
            out = joinpath(dir, "out.inf")
            meta = loadinf(datafile("test.inf"))
            delete!(meta, :mjd)
            for frac in (1.25, -0.25)
                @test_throws ArgumentError saveinf(out, merge(meta, Dict(:mjdf => frac)))
            end
            @test_throws ArgumentError saveinf(out, merge(meta, Dict(:object => "a\nb")))
            @test !ispath(out)
            # Rounding up carries into the day.
            saveinf(out, merge(meta, Dict(:mjdi => 55000, :mjdf => prevfloat(1.0))))
            back = loadinf(out)
            @test (back[:mjdi], back[:mjdf]) == (55001, 0.0)

            src, out = datafile("test.bestprof"), joinpath(dir, "out.bestprof")
            meta, data = loadbpf(src)
            @test_throws DimensionMismatch savebpf(out, meta, data[1:(end - 1)])
            write(out, join(readlines(src; keep = true)[1:(end - 1)]))
            @test_throws DimensionMismatch loadbpf(out)

            # Epochs keep all their digits when another value of theirs changes.
            @test meta[:tepoch] == meta[:tepochi] + meta[:tepochf]
            meta[:tepochf] = 0.123456789012
            meta[:tepoch] = meta[:tepochi] + meta[:tepochf]
            savebpf(out, meta, data)
            @test loadbpf(out)[1][:tepochf] == 0.123456789012
            meta[:tepoch] = 60000.5  # Changed alone, it wins.
            savebpf(out, meta, data)
            @test loadbpf(out)[1][:tepochi] == 60000

            @test PRESTOFiles.sigma("0   (~12.3 sigma)") == 12.3
            @test PRESTOFiles.sigma("0   (~inf sigma)") == Inf
            @test PRESTOFiles.sigma("N/A") === nothing
        end
    end

    @testset "A failed .inf file leaves the data alone" begin
        ispath("/dev/full") && mktempdir() do dir
            for (ext, load, save) in ((".dat", loaddat, savedat), (".fft", loadfft, savefft))
                out = joinpath(dir, "x" * ext)
                write(out, "keep")
                islink(joinpath(dir, "x.inf")) || symlink("/dev/full", joinpath(dir, "x.inf"))
                @test_throws SystemError save(out, load(datafile("test" * ext))...)
                @test read(out, String) == "keep"
                rm(out)
                @test readdir(dir) == ["x.inf"]
            end
        end
    end

    @testset "TimeDomainRadioData extension" begin
        mktempdir() do dir
            @testset "dat <-> TimeSeries" begin
                src = joinpath(DATA, "test.dat")
                meta, data = loaddat(src)
                ts = loaddat(TimeSeries, src)
                @test ts isa TimeSeries{Float32}
                @test parent(ts) == data
                @test sampletime(ts) == meta[:dt]
                @test starttime(ts) == meta[:mjd]
                @test dm(ts) == meta[:dm]
                @test source(ts) == meta[:object]
                @test info(ts).backend == meta[:instrument]
                @test info(ts).barycentric == meta[:barycentered]

                out = joinpath(dir, "test.dat")
                savedat(out, ts)
                @test read(out) == read(src)
                @test loaddat(out) == (meta, data)

                # Edited fields are written, not the values loaded from disk.
                i = info(ts)
                moved = ObservationInfo(;
                    source = "moved", ra = 10.5, dec = -30.25, extras = i.extras
                )
                savedat(out, TimeSeries(parent(ts), 1.0e-3, 60000.5, 7.0, moved))
                back = loaddat(TimeSeries, out)
                @test (source(back), sampletime(back), starttime(back), dm(back)) ==
                    ("moved", 1.0e-3, 60000.5, 7.0)
                @test info(back).ra ≈ 10.5 atol = 1.0e-6
                @test info(back).dec ≈ -30.25 atol = 1.0e-6
                @test loadinf(joinpath(dir, "test.inf"))[:ra] == "00:42:00.0000"

                # A series built in memory, with no header to inherit.
                new = TimeSeries(
                    rand(Float32, 10); tsamp = 1.0e-4, tstart = 59000, dm = 3.0
                )
                savedat(joinpath(dir, "new.dat"), new)
                back = loaddat(TimeSeries, joinpath(dir, "new.dat"))
                @test back == new
                @test (sampletime(back), starttime(back), dm(back)) ==
                    (1.0e-4, 59000, 3.0)
            end

            @testset "pfd <-> FoldedCube" begin
                src = joinpath(DATA, "test.pfd")
                meta, data = loadpfd(src)
                cube = loadpfd(FoldedCube, src)
                @test size(cube) == (128, 128, 60)
                @test parent(cube) == data
                @test dm(cube) == 29.741
                @test source(cube) == "PSR_1646-2142"
                @test period(cube) ≈ 0.00585347537656615 rtol = 1.0e-9
                @test ephemeris(cube).epoch == meta[:tepoch]
                @test !info(cube).barycentric
                @test sampletime(cube) == 1.024e-5
                # 512 × 0.390625 MHz channels from 300 MHz, in 128 subbands of 4,
                # each referenced to its highest channel.
                @test freqs(cube)[1] ≈ 300 + 3 * 0.390625
                @test freqs(cube)[end] ≈ 300 + 511 * 0.390625
                @test times(cube)[1:3] ≈ [0, 4.3944e6, 2 * 4.3944e6] .* 1.024e-5
                @test info(cube).ra ≈ 15 * (16 + 46 / 60 + 18.125 / 3600)
                @test info(cube).dec ≈ -(21 + 42 / 60 + 8.9063 / 3600)

                out = joinpath(dir, "test.pfd")
                savepfd(out, cube)
                @test read(out) == read(src)

                shifted = FoldedCube(
                    parent(cube),
                    freqs(cube) .+ 100,
                    times(cube),
                    ephemeris(cube),
                    dm(cube),
                    info(cube),
                )
                savepfd(out, shifted)
                @test freqs(loadpfd(FoldedCube, out)) ≈ freqs(shifted)

                bare = FoldedCube(
                    zeros(8, 2, 3);
                    freqs = [1, 2],
                    subtimes = [0, 1, 2],
                    ephemeris = FoldEphemeris(1.0),
                )
                @test_throws ArgumentError savepfd(out, bare)
            end

            @testset "bestprof <-> PulseProfile" begin
                src = joinpath(DATA, "test.bestprof")
                meta, data = loadbpf(src)
                prof = loadbpf(PulseProfile, src)
                @test parent(prof) == data
                @test nbins(prof) == 128
                @test dm(prof) == 29.741
                @test period(prof) ≈ 5.85347537656615e-3
                @test ephemeris(prof).epoch == meta[:tepoch]
                @test source(prof) == "PSR_1646-2142"
                @test sampletime(prof) == 1.024e-5

                out = joinpath(dir, "test.bestprof")
                savebpf(out, prof)
                @test isequal(loadbpf(out), (meta, data))

                eph = FoldEphemeris(100.0, -1.0e-14, 0.0, 60000.0)
                savebpf(out, PulseProfile(parent(prof), eph, 5.0, info(prof)))
                back = loadbpf(PulseProfile, out)
                @test ephemeris(back).f0 ≈ 100
                @test ephemeris(back).f1 ≈ -1.0e-14
                @test ephemeris(back).epoch == 60000
                @test dm(back) == 5
                @test !haskey(loadbpf(out)[1], :ptopo_err)    # stale errors dropped

                new = PulseProfile(rand(16); ephemeris = FoldEphemeris(2.0), dm = 1.0)
                savebpf(joinpath(dir, "new.bestprof"), new)
                back = loadbpf(PulseProfile, joinpath(dir, "new.bestprof"))
                @test parent(back) ≈ parent(new) rtol = 1.0e-6
                @test period(back) ≈ 0.5
            end
        end
    end

    @testset "Saving over files, links, directories and pipes" begin
        mktempdir() do dir
            save(f) = saveinf(f, loadinf(datafile("test.inf")))
            out = joinpath(dir, "out.inf")
            save(out)
            write(joinpath(dir, "plain"), "")
            @test filemode(out) == filemode(joinpath(dir, "plain"))
            @test_throws Exception save(mkdir(joinpath(dir, "sub")))
            @test isdir(joinpath(dir, "sub"))
            if !Sys.iswindows()
                chmod(out, 0o640)
                save(out)
                @test filemode(out) & 0o777 == 0o640
                link = joinpath(dir, "link.inf")
                symlink(basename(out), link)
                save(link)
                @test islink(link) && read(link) == read(out)
                locked = joinpath(dir, "locked.inf")
                write(locked, "keep")
                chmod(locked, 0o444)
                # Root may write to read-only files.
                if !success(`test -w $locked`)
                    @test_throws SystemError save(locked)
                    @test read(locked, String) == "keep"
                end
                save("/dev/null")
                @test !isfile("/dev/null")
            end
        end
    end

    @testset "Aqua" begin
        Aqua.test_all(PRESTOFiles)
    end
end
