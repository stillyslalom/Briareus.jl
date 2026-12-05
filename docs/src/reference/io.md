# Input and output

[`write_beam_table`](@ref) and [`read_beam_table`](@ref) write and load beam tables in a
canonical CSV format, with column and unit mapping for foreign tables.
[`read_stl`](@ref), [`read_stl_solids`](@ref), and [`write_stl`](@ref) load and write
STL files. [`write_results`](@ref) exports per-element laser power, radiosity, and flux,
per-component and per-beam power, and the capsule Legendre and ``Y_{lm}`` modes as CSV
for postprocessing. The [VisRad interchange](@ref) page documents the VisRad file
formats.

```@autodocs
Modules = [Briareus]
Pages = ["src/csv.jl", "src/io.jl"]
Private = false
```
