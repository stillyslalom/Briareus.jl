# Beams and facilities

Beams enter from facility ports: [`nif_quads`](@ref) and [`nif_beams`](@ref) (the LMF
beam table, with measured phase-plate fits), NIF bundles ([`nif_bundle`](@ref)), OMEGA,
or any port table ([`beams_from_table`](@ref)). Each beam has an elliptical
super-Gaussian spot, an f-number cone, pointing and defocus. A quad model splits into
its facility beams, `nif_beams(quads)`, and beams join into quads at their mean aim,
`nif_quads(beams)`.

The direction of a beam is fixed by its port (``\mathbf{k} = -\hat{\mathbf{p}}``), and
pointing translates its axis through `aim`. Best focus is at `aim + defocus·k`; positive
defocus moves the focus along the beam, as in VisRad and the NIF CMT. The spot axes are
given in the (``\hat\theta``, ``\hat\phi``) frame of the port. [`VisRadProfile`](@ref)
reproduces VisRad's beam away from focus. It takes the spot shape from the parameters
that VisRad exports at each beam–target hit, and two constants fitted to VisRad's
deposition on plates normal to single beams ([Verification and validation](@ref)).

```@autodocs
Modules = [Briareus]
Pages = ["src/beams.jl", "src/facilities.jl"]
Private = false
```
