using Aqua
using PRESTOFiles
using Test
using TimeDomainRadioData

const DATA = joinpath(@__DIR__, "data")

@testset "PRESTOFiles.jl" begin
    mktempdir() do dir
        @testset "inf" begin
            for name in ["test", "test_radio", "test_radio_breaks", "test_xray"]
                meta = loadinf(joinpath(DATA, "$name.inf"))
                out = joinpath(dir, "$name.inf")
                saveinf(out, meta)
                @test loadinf(out) == meta
            end
        end

        @testset "dat" begin
            meta, data = loaddat(joinpath(DATA, "test.dat"))
            @test length(data) == meta[:nt]
            out = joinpath(dir, "test.dat")
            savedat(out, meta, data)
            @test read(out) == read(joinpath(DATA, "test.dat"))
            @test loaddat(out) == (meta, data)
            @test_throws DimensionMismatch savedat(out, meta, data[1:(end - 1)])
        end

        @testset "fft" begin
            meta, data = loadfft(joinpath(DATA, "test.fft"))
            @test length(data) == meta[:nt] ÷ 2
            out = joinpath(dir, "test.fft")
            savefft(out, meta, data)
            @test read(out) == read(joinpath(DATA, "test.fft"))
            @test loadfft(out) == (meta, data)
        end

        @testset "bpf" begin
            meta, data = loadbpf(joinpath(DATA, "test.bestprof"))
            @test length(data) == meta[:nbin]
            out = joinpath(dir, "test.bestprof")
            savebpf(out, meta, data)
            @test isequal(loadbpf(out), (meta, data))
            @test readlines(out) ==
                rstrip.(readlines(joinpath(DATA, "test.bestprof")))
        end

        @testset "pfd" begin
            meta, data = loadpfd(joinpath(DATA, "test.pfd"))
            @test size(data) == (meta[:nbin], meta[:nsub], meta[:npart])
            out = joinpath(dir, "test.pfd")
            savepfd(out, meta, data)
            @test read(out) == read(joinpath(DATA, "test.pfd"))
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

    @testset "Aqua" begin
        Aqua.test_all(PRESTOFiles)
    end
end
