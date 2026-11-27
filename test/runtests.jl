using PRESTOFiles
using Test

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
            @test_throws DimensionMismatch savedat(out, meta, data[1:end-1])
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
            @test readlines(out) == rstrip.(readlines(joinpath(DATA, "test.bestprof")))
        end

        @testset "pfd" begin
            meta, data = loadpfd(joinpath(DATA, "test.pfd"))
            @test size(data) == (meta[:nbin], meta[:nsub], meta[:npart])
            out = joinpath(dir, "test.pfd")
            savepfd(out, meta, data)
            @test read(out) == read(joinpath(DATA, "test.pfd"))
        end
    end
end
