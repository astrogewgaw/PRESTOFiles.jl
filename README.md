<div align="center">
<h1><code>PRESTOFiles.jl</code></h1>
<h4><i>I/O for PRESTO's data files, in Julia.</i></h4>
<br/>

![License][license]
![GitHub Stars][stars]
[![Gitmoji Badge][gitmoji_badge]][gitmoji]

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

meta = loadinf("obs.inf")                # a Dict of the header's fields
meta, data = loaddat("obs.dat")          # reads obs.inf too
meta, data = loadfft("obs.fft")          # nt ÷ 2 frequency bins
meta, data = loadbpf("obs.bestprof")     # the profile, and the header of the fold
meta, data = loadpfd("obs.pfd")          # an nbin × nsub × npart cube

savedat("copy.dat", meta, data)          # writes copy.inf too
```

Every `save*` function takes the `meta, data` that its `load*` function returns, and writes a file that loads back to the same values. `.dat` and `.fft` files are written alongside their `.inf` headers, as `PRESTO` expects.

## TimeDomainData

The files that hold time-domain data also load into, and save from, the containers of [**`TimeDomainData.jl`**][tdd], which keep their metadata (sampling time, start time, DM, source, telescope, position) and are taken by other packages, such as [**`EpochFolding.jl`**][epochfolding] and [**`Crunch.jl`**][crunch]:

```julia
using PRESTOFiles, TimeDomainData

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
[tdd]: https://github.com/astrogewgaw/TimeDomainData.jl
[epochfolding]: https://github.com/astrogewgaw/EpochFolding.jl
[crunch]: https://github.com/astrogewgaw/Crunch.jl
[gitmoji_badge]: https://img.shields.io/badge/gitmoji-%20😜%20😍-FFDD67.svg?style=for-the-badge
[stars]: https://img.shields.io/github/stars/astrogewgaw/PRESTOFiles.jl?style=for-the-badge
[license]: https://img.shields.io/github/license/astrogewgaw/PRESTOFiles.jl?style=for-the-badge
