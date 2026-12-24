# Briareus.jl

Briareus computes laser deposition, view-factor radiation transport, and drive symmetry
for laser-driven high-energy-density experiments, including indirect-drive hohlraums,
backlighter foils, and other laser-irradiated targets. Beyond these core calculations,
Briareus adds:

- Gradient-based optimization of pointing, defocus, power balance, and wavelength
  detuning.
- Reduced laser–plasma corrections for backscatter, cross-beam energy transfer, and
  inner-beam absorption.
- A time-dependent drive with a moving wall, closing entrance holes, and a synthetic
  Dante.
- Shot-review checks of worst-case beam clearance, NIF's target-configuration rules, and
  unconverted light.

Install the package with the Julia package manager. The same workflows also run in a
graphical window, which [Desktop application](gui.md) describes.

```julia
pkg> add Briareus
```

The first calculation below evaluates a NIF hohlraum at an illustrative cone pointing,
given as an aim height `z` and a radial offset `r` in mm for each cone. This pointing is
an example and was not fielded on any shot. The calculation then moves the inner and
outer cone rings along the axis and rebalances their power to null the capsule-flux P2
and P4 at the same mean flux, while keeping the beams clear of the entrance-hole rims and
the capsule. After the package loads, the scenario builds in a few seconds on a desktop.
The optimization takes a few seconds on its first call, mostly for compilation, and
about a second on later calls:

```julia
using Briareus

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9)
cones = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
quads = apply(cones, parameters(cones; inner23 = (z = 3.09, r = -1.09),
                                inner30 = (z = 3.63, r = -0.60),
                                outer44 = (z = 5.20,), outer50 = (z = 5.01,)))

ring(b) = b.group in (:inner23, :inner30) ? :inner : :outer
pointing = GroupPointing(quads; by = ring, fields = (:z, :power), relative = true)
scenario = Scenario(target, pointing; observe = :capsule)

x0 = initial_parameters(pointing)    # no aim shift, 8 TW per quad
report(evaluate(scenario, x0))       # 384 TW, Tr = 274.9 eV, P2/P0 = -15.576%

drive = mean_flux(evaluate(scenario, x0))    # mean capsule flux, held fixed
keepout = (ApertureKeepOut(target), SphereKeepOut(target))
objective = symmetry_objective(modes = (2 => 1.0, 4 => 1.0); drive, keepout)
lower, upper = bounds(pointing, x0; power = 0.6)     # ±1 mm of aim, ±60% of power
result = optimize_pointing(scenario, objective; x0, lower, upper)  # 24 iterations
report(evaluate(scenario, result.x)) # 422.2 TW, P2/P0 = -0.000%, P4/P0 = -0.000%
```

The starting P2/P0 of −15.6% is expected. Equal power per quad places one third of the
total power on the inner cones, close to the HYBRID-E peak cone fraction, and a static
solve without cross-beam energy transfer or hohlraum dynamics is not balanced at that
fraction. The N221204 benchmark has a static P2/P0 of −28% at 5.5 ns. On the shot,
wavelength-detuned energy transfer, wall motion, the gold bubble, and closing entrance
holes restore the balance, and [`drive_history`](@ref) models all four effects. The
optimum lowers the inner-cone fraction to 0.15 and stops where the 30° beams reach the
entrance-hole keep-out.

## Start here

[Physics background](@ref) introduces indirect and direct drive,
laser spots, view factors, drive symmetry, and hohlraum time dependence, with pointers
into the code and further reading. Every tutorial ends with a "What this checks" section
that lists the exact references it is tested against. Two fundamental tutorials have
exact answers and introduce the objects that the others use. [Laser spot on a
foil](@ref) covers a phase-plate spot, defocus, and oblique incidence, and [Integrating
sphere](@ref) covers view factors and radiosity in a cavity. The remaining tutorials are
grouped by experiment and can be read in any order.

- **Indirect drive.** [Designing a hohlraum pointing](@ref) takes a NIF hohlraum from a
  starting cone pointing, through the port symmetry, to a pointing and power balance
  optimized within beam clearance. [Pointing a frustraum from a cylinder
  pointing](@ref) transfers the same cone pointing to another hohlraum shape.
  [Entrance-hole size and the power balance](@ref) checks the radiation power balance
  against a Monte Carlo calculation and published shots, and [Radiation in an imported
  CAD hohlraum](@ref) builds a radiation model from tessellated CAD solids. [Diagnostic
  windows in the hohlraum wall](@ref) tracks a thin-foil window through burnthrough, and
  [Retuning a drive to a reference shot](@ref) matches a reference capsule drive through
  time when some quads cannot reach their former power.
- **Direct drive.** [Direct-drive illumination uniformity on OMEGA](@ref) computes the
  sphere illumination from the 60 OMEGA beams, compares it with the separable solution,
  and adds power and pointing errors. [Polar direct drive: a published NIF
  pointing](@ref) reproduces a published pointing and checks it against an independent
  quadrature.
- **Backlighters and diagnostics.** [Backlighter placement sweep](@ref) places an OMEGA
  backlighter foil so that its beams clear the hardware, and [Radiation temperature and
  a synthetic Dante](@ref) computes the Dante channel signals and unfolds them.
- **Uncertainty and implosion response.** [Pointing and power errors](@ref) propagates
  beam errors to the drive asymmetry, and [From drive asymmetry to implosion
  metrics](@ref) converts that asymmetry into hot-spot velocity and yield factors.

The reference pages document every exported name. [Verification and validation](@ref)
lists every check by kind: code verification, solution verification, validation, and
calibration. These checks include the N221204 benchmark against published data. For a
design that moves between Briareus and VisRad, [Working with VisRad files](@ref) maps the
concepts, units, and file formats of the two codes.

## The model in brief

- **Targets** are assembled from meshed surfaces (cylinders, annuli, spheres,
  rectangles, and frusta) or from imported CAD. Each radiating patch side is an element
  of the radiation model. Curved components carry the exact surface that their mesh
  approximates, and the radiation model integrates over that surface. Laser entrance
  holes are transparent apertures that record the flux escaping through them.
- **Beams** enter from facility ports with elliptical super-Gaussian phase-plate spots,
  an f-number cone, pointing, and defocus. A precomputed quadrature over the cone
  directions makes deposition a smooth function of these parameters, so automatic
  differentiation supplies the derivatives. An energy-conserving ray trace serves as the
  reference.
- **Radiation** is diffuse and either gray or multigroup. View factors account for
  occlusion, and a radiosity solve gives the incident flux on every element. Wall albedo
  can depend on time and on the local radiation temperature. Because the system is
  linear in the laser source, Briareus computes the capsule-flux response to deposition
  once, and optimizers reuse it. A material can also emit its converted x-rays with a
  different angular distribution.
- **Symmetry** is measured by Legendre and real spherical-harmonic moments, integrated
  exactly over the solid angle of each facet.
- **Time dependence** is quasi-static. At each time, Briareus solves the radiosity for
  the deposition, wall state, and geometry at that time.

## Glossary

- **View factor** ``F_{ij}``: the fraction of the diffuse radiation leaving element
  ``i`` that arrives at element ``j``, set only by geometry and occlusion.
- **Radiosity**: the power per unit area leaving a surface, which is the sum of emission
  and reflection (re-emission, for a hohlraum wall). Together with the view factors, it
  closes a linear system for the flux on every element. [Integrating sphere](@ref)
  solves a case with an exact answer.
- **Albedo**: the fraction of the incident x-ray flux that a wall re-emits. Gold
  hohlraum walls reach 0.8–0.9 at peak drive.
- **LEH**: the laser entrance hole at each end of a hohlraum. It admits the beams, and
  the x rays that reach it escape the hohlraum.
- **P2/P0** (and Pₗ/P0): the ratio of the degree-``l`` Legendre moment of the capsule
  flux to the mean flux. A positive P2 means a pole-hot drive, and a negative P2 means a
  waist-hot drive. Real spherical harmonics ``Y_{lm}`` extend this description to
  three-dimensional asymmetry, such as the mode 1 from a missing bundle.
- **Cone fraction**: the inner-cone share of the total laser power on NIF. It is the
  main control of P2 through the pulse.
- **CBET**: cross-beam energy transfer, the exchange of power between crossing beams
  through ion-acoustic waves in the LEH plasma. A wavelength detuning Δλ between cones
  sets the direction and size of the transfer. See [Laser–plasma models](@ref).
- **Dante**: the absolutely calibrated, filtered x-ray diode array that measures the
  radiation temperature seen through an LEH.

Lindl et al., Phys. Plasmas 11, 339 (2004) review indirect-drive hohlraum physics, and
each tutorial cites the primary sources for its topic.

## Units and conventions

Briareus works in mm, ns, and TW, so TW·ns is kJ. Flux is in TW/mm², and `to_Wcm2`
multiplies by 10¹⁴ to convert it to W/cm². Temperatures are in eV. Port angles are in
degrees, with the polar angle measured from +z and the azimuth measured counterclockwise
from +x, which points to Switchyard 1 on NIF.

A beam's port fixes its direction, ``\mathbf{k} = -\hat{\mathbf{p}}``, and pointing
translates the beam axis through `aim`. Best focus is at `aim + defocus·k`, so a
positive defocus moves the focus along the beam, as in VisRad and the NIF CMT. Spot axes
are given in the port's (``\hat\theta``, ``\hat\phi``) frame.

Every argument that names something accepts a Symbol or a string. Names of parts,
components, groups, and fields work this way, and so do option values such as
`observe = :capsule` or `solver = :auto`, so `observe = "capsule"` is equivalent.
Results report names as Symbols. Beam names, quad names, and file paths are strings.

Away from focus, the spot is the focal profile convolved with the image of the beam
aperture ([`Beam`](@ref)). The aperture is round by default, a NIF beam is square, and a
NIF quad is its four square beams, which cross at the aim point. The deposition
operator samples this convolution at the cone directions. Each surface point sums the
focal profile over every cone direction that reaches it unobstructed, evaluated where
that ray crosses the best-focus plane and weighted by the ray's incidence angle. Power
is conserved at any focus distance and incidence angle, and shadows near focus are
correlated with the part of the spot that they block.

## Sources

The docstrings cite the primary source of each facility value and physics default, name
the data that each calibrated model was fitted to, and state when a value is an
engineering default or a derived model. The HYBRID-E pointing in the examples is an
illustrative mock-up
([`hybride_mock_pointing`](@ref Briareus.Benchmarks.hybride_mock_pointing)), not a
facility pointing.
