# Mode analysis

[`legendre_moments`](@ref) computes Legendre moments, and [`ylm_moments`](@ref) and
[`flux_ylm`](@ref) compute real spherical-harmonic moments. All three integrate over the
exact solid angle of each facet. [`mode_amplitude`](@ref) returns the fractional
amplitude of each mode, such as the mode-1 drive asymmetry. [`energy_balance`](@ref)
accounts for the source, wall and capsule absorption, LEH loss, and leakage, and
[`radiation_temperature`](@ref) converts flux to temperature.

```@autodocs
Modules = [Briareus]
Pages = ["src/analysis.jl"]
Private = false
```
