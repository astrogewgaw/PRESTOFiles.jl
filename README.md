<div align="center">
<h1><code>PRESTOFiles.jl</code></h1>
<h4><i>I/O for PRESTO's data files, in Julia.</i></h4>
<br/>

![License][license]
![GitHub Stars][stars]
[![Gitmoji Badge][gitmoji_badge]][gitmoji]
[![CI][ci_badge]][ci]
[![Coverage][coverage_badge]][coverage]
[![Code Style: Blue][blue_badge]][blue]
[![Code Style: Runic][runic_badge]][runic]

<br/>
</div>

<div align="justify">

This package reads and writes the data files of [**`PRESTO`**][presto], the pulsar search and analysis software, in pure Julia:

| Extension   | Contents                                                                 | Functions                |
|:----------- |:------------------------------------------------------------------------ |:------------------------ |
| `.inf`      | the header of a time series: telescope, source, epoch, sampling, band    | `loadinf`, `saveinf`     |
| `.dat`      | a time series, as 32-bit floats, with its `.inf` header beside it         | `loaddat`, `savedat`     |
| `.fft`      | the Fourier transform of a time series, as 32-bit complex numbers         | `loadfft`, `savefft`     |
| `.bestprof` | the best profile of a fold, from `prepfold`, with its statistics           | `loadbpf`, `savebpf`     |
| `.pfd`      | a folded cube, from `prepfold`, with its search results and statistics     | `loadpfd`, `savepfd`     |

Install it by typing and running:

```bash
] add PRESTOFiles
```

in the Julia REPL.

## Usage

```julia
using PRESTOFiles

meta = loadinf("obs.inf")                # an OrderedDict of the header's fields
meta, data = loaddat("obs.dat")          # reads obs.inf too
meta, data = loadfft("obs.fft")          # nt ÷ 2 frequency bins
meta, data = loadbpf("obs.bestprof")     # the profile, and the header of the fold
meta, data = loadpfd("obs.pfd")          # an nbin × nsub × npart cube

savedat("copy.dat", meta, data)          # writes copy.inf too
```

Every `save*` function takes the `meta, data` that its `load*` function returns. Saving what was loaded writes the same file, byte for byte: `meta` keeps what is needed for that, such as the verbatim `.inf` notes and `.bestprof` entries, the line endings (`:crlf`), and the byte order and raw position of a `.pfd` file (`:endian`, `:ra_raw`, `:dec_raw`). Only the values you change are reformatted, as `PRESTO` formats them. Byte-swapped `.pfd` files, and older ones without a position, load too. `.dat` and `.fft` files are written alongside their `.inf` headers, as `PRESTO` expects. Epochs are also given as an integer day and a fraction (`:mjdi` and `:mjdf` in an `.inf` file, `:tepochi` and `:tepochf` in a `.bestprof` file), which keep all their digits. Mixed line endings, and empty or differently padded `.inf` values, are not kept. Every size is checked before anything is written, and files are written atomically.

## Testing

The test files, and the values every implementation must read from them, are shared with the [**Python**][priwo], C++ and Rust `priwo`. The tests read them from a checkout of `priwo` next to this one (`../../py/priwo/tests/data`), or from wherever `PRIWO_TEST_DATA` points.

## TimeDomainRadioData

The files that hold time-domain data also load into, and save from, the containers of [**`TimeDomainRadioData.jl`**][tdd], which keep their metadata (sampling time, start time, DM, source, telescope, position) and are taken by other packages, such as [**`EpochFolding.jl`**][epochfolding] and [**`Crunch.jl`**][crunch]:

```julia
using PRESTOFiles, TimeDomainRadioData

ts = loaddat(TimeSeries, "obs.dat")        # a TimeSeries
cube = loadpfd(FoldedCube, "obs.pfd")      # a FoldedCube, with its fold ephemeris
prof = loadbpf(PulseProfile, "obs.bestprof")

savedat("new.dat", ts)
savepfd("new.pfd", cube)
savebpf("new.bestprof", prof)
```

Fields that the containers do not hold are kept in their `info`, so they survive a round trip: a `.dat` file loaded as a `TimeSeries` and saved again is unchanged.

</div>

[gitmoji]: https://gitmoji.dev
[presto]: https://github.com/scottransom/presto
[tdd]: https://github.com/astrogewgaw/TimeDomainRadioData.jl
[epochfolding]: https://github.com/astrogewgaw/EpochFolding.jl
[crunch]: https://github.com/astrogewgaw/Crunch.jl
[gitmoji_badge]: https://img.shields.io/badge/gitmoji-%20😜%20😍-FFDD67.svg?style=for-the-badge
[stars]: https://img.shields.io/github/stars/astrogewgaw/PRESTOFiles.jl?style=for-the-badge
[license]: https://img.shields.io/github/license/astrogewgaw/PRESTOFiles.jl?style=for-the-badge
[ci]: https://github.com/astrogewgaw/PRESTOFiles.jl/actions/workflows/CI.yml
[ci_badge]: https://img.shields.io/github/actions/workflow/status/astrogewgaw/PRESTOFiles.jl/CI.yml?branch=main&label=CI&style=for-the-badge
[coverage]: https://codecov.io/gh/astrogewgaw/PRESTOFiles.jl
[coverage_badge]: https://img.shields.io/codecov/c/github/astrogewgaw/PRESTOFiles.jl?style=for-the-badge
[blue]: https://github.com/JuliaDiff/BlueStyle
[blue_badge]: https://img.shields.io/badge/code%20style-blue-4495d1.svg?style=for-the-badge
[runic]: https://github.com/fredrikekre/Runic.jl
[runic_badge]: https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black?style=for-the-badge
[priwo]: https://github.com/astrogewgaw/priwo
