# Radiation

[`view_factors`](@ref) computes occluded view factors using an exact point-to-polygon
kernel near the emitter and adaptive quadrature toward shared edges. A 3,000-element
hohlraum takes a fraction of a second. [`solve`](@ref) then computes the gray diffuse
radiosity. For closed enclosures, `closed = true` removes discretization leakage while
preserving reciprocity.

Wall albedo can be constant, tabulated in time, or given by the Marshak wall-loss
scaling [`WallLossAlbedo`](@ref), which iterates to self-consistency with the local
radiation temperature. [`flux_response`](@ref) precomputes the linear map from
deposition to capsule flux, so optimizers never re-solve the radiosity. A
[`RadiationModel`](@ref) stores its view factors as a hierarchical [`HMatrix`](@ref) by
default, and `storage = Float64` selects the dense matrix for validation. Up to 10⁴
elements the model factors its radiosity matrix, and above that it solves iteratively
and is never densified. [`spectral_solve`](@ref) adds multigroup radiosity around a gray
solution, including the laser-produced gold M-band.

[`drive_history`](@ref) tracks the drive in time from a [`PulseShape`](@ref) per cone,
quad, or beam. Each wall element loses energy according to its temperature history and
re-emits stored energy when the drive falls. The history can include wall motion
([`WallMotion`](@ref)), entrance holes that close as prescribed ([`GapClosure`](@ref))
or as computed ([`LipClosure`](@ref)), and a capsule that absorbs on a shrinking radius
([`CapsuleAlbedo`](@ref)). [`dante1`](@ref) and [`dante_unfold`](@ref) record the drive
as the Dante instrument would. [`uniform_drive_history`](@ref) estimates the wall albedo and
radiation temperature against time for a uniform flux, without view factors.

[`retune_drive`](@ref) finds the power histories that maintain a drive quantity through
time under per-key power limits. The quantity is the capsule modes
([`CapsuleModes`](@ref)), the x-ray flux on a flat face ([`FaceFlux`](@ref)), or the
laser irradiance on a backlighter foil ([`FoilIrradiance`](@ref)). The retuned drive
either matches the values of a reference shot or stays uniform at a prescribed level.
With NIF bundle 31 down, retuning the other 46 quads reduces the mode-1 drive asymmetry
at the peak from 2% to 0.02%.

```@autodocs
Modules = [Briareus]
Pages = ["src/viewfactors.jl", "src/hmatrix_tree.jl", "src/hmatrix.jl", "src/enclosure.jl", "src/cad_apertures.jl", "src/radiation.jl", "src/pulses.jl", "src/history.jl", "src/spectral.jl", "src/xray_optics.jl", "src/dante.jl", "src/dante_response.jl", "src/dynamics.jl", "src/retune.jl", "src/montecarlo.jl"]
Private = false
```
