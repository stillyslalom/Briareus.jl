# Beams and facilities

Beams enter from facility ports. [`nif_quads`](@ref) and [`nif_beams`](@ref) build NIF
beams from the LMF beam table with measured phase-plate fits, and [`nif_bundle`](@ref)
builds NIF bundles. [`omega_beams`](@ref) builds OMEGA beams, and
[`beams_from_table`](@ref) builds beams from any port table. Each beam has an elliptical
super-Gaussian spot, f-number cone, pointing, and defocus. The `aperture` of a beam
sets the shape of its spot away from best focus. It is round by default, square for a
NIF beam, and the array of four square beams for a NIF quad. `nif_beams(quads)`
splits a quad model into its facility beams, and `nif_quads(beams)` joins beams into
quads at their mean aim.

The port fixes the beam direction (``\mathbf{k} = -\hat{\mathbf{p}}``), and pointing
translates the beam axis through `aim`. Best focus lies at `aim + defocus·k`, so positive
defocus moves the focus along the beam, as in VisRad and the NIF CMT. The spot axes are
given in the (``\hat\theta``, ``\hat\phi``) frame of the port. [`VisRadProfile`](@ref)
reproduces the VisRad beam away from focus. It takes the spot shape from the parameters
that VisRad exports at each beam–target hit and uses two constants fitted to VisRad
deposition on plates normal to single beams ([Verification and validation](@ref)).

```@autodocs
Modules = [Briareus]
Pages = ["src/beams.jl", "src/facilities.jl"]
Private = false
```
