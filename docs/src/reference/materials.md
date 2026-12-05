# Material defaults

A `Material` contains the two surface properties that the radiation model uses. The
first is the x-ray albedo, the ratio of re-emitted to incident flux, given as a number
or an albedo model. The second is the laser-to-x-ray conversion of the absorbed laser
power, given as a number or a [`Conversion`](@ref). The constructors [`gold`](@ref),
[`uranium`](@ref), [`nif_gold`](@ref), [`nif_uranium`](@ref), and [`ablator`](@ref) and
the constant [`BLACK`](@ref) provide the package defaults.

[`material_library`](@ref) lists named material defaults in which every quantity has a
published source or a stated derivation. Each entry is a [`MaterialDefault`](@ref) that
contains the `Material` it builds and a [`SourcedValue`](@ref) for each quantity. A
sourced value records the value, its basis (one of [`MATERIAL_BASES`](@ref)), its
source, and its uncertainty. Displaying an entry shows that record:

```julia
d = material_default(:gold)
display(d)                       # albedo and conversion, each with basis, source, uncertainty
t = hohlraum(; wall = d.material)
```

An entry named after a constructor builds a material identical in every field to the
one that the constructor builds, so a model built from the library gives the same
results. The foil entries are the materials of [`foil_material`](@ref), which is the
default of [`foil`](@ref) and [`backlighter_foil`](@ref). The gold foil entry comes from
published disk and sphere data. The mid-Z backlighter elements have the basis
`:suggested`, a suggested range that no measurement supports. Package defaults without a
known source, such as the capsule conversion 0.3 in [`ablator`](@ref), are not in the
library.

```@autodocs
Modules = [Briareus]
Pages = ["src/material_library.jl"]
Private = false
```
