# Physics background

This page summarizes the physics behind a Briareus calculation, at the level needed to
set up a calculation and judge its results. It assumes familiarity with electromagnetism
and thermal radiation but not with inertial-confinement fusion. Each section ends with a
summary of what Briareus computes for that physics and links to the relevant tutorials
and reference pages. The tutorials derive and check the formulas used here, and the
texts listed under "Further reading" treat each subject in full.

## Indirect drive and the hohlraum

In indirect drive, x rays implode a fuel capsule, and the laser light does not reach the
capsule directly. The capsule sits at the center of a hohlraum, a high-Z cylinder a few
millimeters across that is made of gold or of depleted uranium lined with gold. Laser
beams enter through a laser entrance hole (LEH) at each end and strike the inner wall.
The laser-heated wall plasma converts the absorbed light into soft x rays with a
conversion efficiency of roughly 0.7–0.95, depending on intensity and time (Lindl et al.
2004; Dewald et al., Phys. Plasmas 15, 072706 (2008)).

The x rays fill the cavity, where the wall absorbs part of them and re-emits the rest,
and they bathe the capsule. The capsule ablator absorbs the x rays and ablates outward,
and the reaction drives the shell and fuel inward. NIF's ignition-era hohlraums reach
radiation temperatures near 300 eV, and Dante measured about 307–313 eV on the HYBRID-E
shots (Abu-Shawareb et al., Phys. Rev. Lett. 132, 065102 (2024), Table I).

The cavity makes the drive uniform. The capsule views the wall from a distance
comparable to the hohlraum radius, so each capsule point receives flux from a wide patch
of wall, and the fine structure of the laser spots averages out. The remaining
variations are low order and depend on where the laser power lands on the wall, which
the beam layout controls. The cost is efficiency: most of the x-ray energy is absorbed
by the wall or escapes through the LEHs, and only the remainder reaches the capsule
(Lindl 1995; Lindl et al. 2004, Sec. IV).

NIF's 192 beams are grouped into 48 quads of four. The indirect-drive ports lie on four
cones in each hemisphere, at polar angles of 23.5° and 30° (the *inner* cones) and
44.5° and 50° (the *outer* cones). Outer-cone beams strike the wall near the LEHs, while
inner-cone beams cross the hohlraum at a shallower angle and strike the wall near the
waist. The inner-cone share of the laser power, called the **cone fraction**, is the
main control of the pole-to-waist balance of the drive. HYBRID-E designs typically
operate near a 33% peak inner-cone fraction (Kritcher et al., Phys. Rev. E 109, 025204
(2024)).

**In Briareus.** A [`Target`](@ref) is a list of [`Component`](@ref)s. Each component
is a meshed surface with a [`Material`](@ref) that sets its albedo and conversion
efficiency, and a curved wall also carries the exact surface that its mesh approximates.
LEHs are [`aperture`](@ref)s, transparent elements that record the flux escaping through
them. [`hohlraum`](@ref) builds the standard cylinder with LEHs and a capsule, and
[`nif_quads`](@ref) and [`nif_beams`](@ref) return the NIF beams with their cones stored
as `group`. The tutorial [Designing a hohlraum pointing](@ref) works through a NIF
hohlraum, and the reference pages are [Geometry and targets](@ref) and [Beams and
facilities](@ref).

## Laser spots

A high-power laser beam focused by a lens alone produces a spot shaped by the beam's
aberrations. A phase plate before the lens splits the beam into many small, mutually
phased beamlets, each of which illuminates the whole focal region. Averaged over the
resulting speckle, the spot is smooth, and the plate sets its shape. NIF's continuous
phase plates (CPPs) produce elliptical, flat-topped spots, and most of OMEGA's
distributed phase plates (DPPs) produce round ones. A super-Gaussian of order ``n`` with
semi-axes ``a`` and ``b`` describes these spots well,

```math
I(u, v) \propto \exp\!\left[-\left(\frac{u^2}{a^2} + \frac{v^2}{b^2}\right)^{n/2}\right],
```

where ``u`` and ``v`` are transverse coordinates. Briareus quotes ``a`` and ``b`` at
1/e of the peak, while facility tables quote radii at other levels. VisRad's NIF CPP
table, for example, gives half widths at half maximum. A radius ``r_f`` at the fraction
``f`` of the peak converts as ``a = r_f/(\ln 1/f)^{1/n}``.

The **f-number** ``F``, the ratio of focal length to beam width at the lens, sets the
half-angle ``\arctan(1/2F)`` of the cone in which light converges onto the focus. A NIF
beam has ``F \approx 20``, and the four beams of a quad fill a cone with ``F \approx 8``.
Away from best focus, each point receives light from the focal points inside the image
of the beam aperture. At a distance ``s`` along the beam, that image is a disk of radius
``|s|/2F`` for a round beam and a square of the same half-width for a square beam. In
geometric optics, the defocused spot is therefore the focal profile convolved with that
image ([`Beam`](@ref)). **Defocus** deliberately moves
best focus along the beam to enlarge the wall spot and lower its intensity, and in both
Briareus and VisRad a positive defocus moves the focus along the propagation direction.

Each beam of a NIF quad has a separate final focus lens. The quad model of
[`nif_quads`](@ref) points the four beams at one aim point, and a defocus moves the
focus of each beam along the axis of that beam. Barlow et al. (Phys. Rev. Lett. 133,
175101, 2024) assume the same overlap for a polar-direct-drive pointing, with the beams
re-pointed onto the aim point after defocusing. A defocused quad is therefore four
overlapped spots, each widened at the ``F \approx 20`` of one beam, and not one spot
widened at ``F \approx 8``. Away from the aim point, the four beams separate at the
angles between their axes, which are 0.082 rad along ``\hat\theta`` and 0.072 rad along
``\hat\phi`` of the quad port.

A beam striking a surface at incidence angle ``\iota`` spreads its power over a
footprint stretched by ``1/\cos\iota``, so the absorbed power per unit area is the beam
intensity times ``\cos\iota``. In a hohlraum, inner-cone beams strike the wall at
grazing incidence, and their footprints are long and faint.

**In Briareus.** A [`Beam`](@ref) has a port that fixes its direction, plus an aim,
defocus, power, f-number, and [`SuperGaussianSpot`](@ref). A
[`DepositionOperator`](@ref) carries out the f-cone convolution by summing the focal
profile over a quadrature of cone directions at points fixed on the target. The operator
conserves each beam's power and is differentiable in aim, defocus, and power, and
[`raytrace_deposition`](@ref) provides the reference calculation. By default, each lit
surface absorbs all the light that reaches it, the model traces no reflections, and
backscatter enters as a laser–plasma correction (described below). The tutorial [Laser
spot on a foil](@ref) checks the spot power, growth through focus, and footprint at
oblique incidence against exact results, and the reference page is [Laser
deposition](@ref).

## View factors and radiosity

Hohlraum walls emit diffusely, with a direction-independent radiance (Lambertian
emission). Briareus treats the radiation as gray, in a single energy group, unless a
multigroup solve is requested. The exchange of diffuse radiation between surfaces is
then purely geometric. The **view factor** ``F_{ij}`` is the fraction of the radiation
leaving surface element ``i`` that arrives at element ``j``:

```math
F_{ij} = \frac{1}{A_i}\int_{A_i}\!\int_{A_j} \frac{\cos\theta_i\,\cos\theta_j}{\pi r^2}\,
V(\mathbf{x}_i, \mathbf{x}_j)\; dA_j\, dA_i ,
```

where ``\theta_i`` and ``\theta_j`` are the angles between the surface normals and the
line joining the two points, ``r`` is the length of that line, and ``V`` is 1 where the
two points see each other and 0 where another surface blocks the line. Two identities
follow from the definition. **Reciprocity**, ``A_i F_{ij} = A_j F_{ji}``, holds because
the integrand is symmetric. **Closure**, ``\sum_j F_{ij} = 1``, holds in a closed
enclosure, where all radiation leaving an element lands somewhere, and a hohlraum is
closed once its LEHs are counted as elements. A discretized view-factor matrix satisfies
closure only to its quadrature error, which makes that error a useful measure of its
accuracy.

The **radiosity** ``B_i`` is the power per unit area leaving element ``i``, and the
incident flux ``H_i`` is the power per unit area arriving there. Consider an element
that absorbs laser power ``P_i`` over area ``A_i``, converts a fraction ``\eta_i`` of it
to x rays, and re-emits a fraction ``\alpha_i`` (the **albedo**) of the x rays it
receives. Its radiosity and incident flux obey

```math
B_i = \frac{\eta_i P_i}{A_i} + \alpha_i H_i, \qquad H_i = \sum_j F_{ij} B_j .
```

The two equations combine into the linear system ``(I - \operatorname{diag}(\alpha)F)B =
S`` with the source ``S_i = \eta_i P_i / A_i``. An LEH has ``\alpha = \eta = 0``, so the
flux that it receives is the flux that escapes. The radiation temperature corresponding
to a flux is ``T_r = (H/\sigma)^{1/4}``.

The albedo of a hohlraum wall is not a surface property in the ordinary sense. X rays
absorbed by the wall drive a radiative heat wave, called a Marshak wave, into the wall.
The energy stored in that wave is the wall loss, and the wall re-emits the rest. The
loss falls as the wall heats up and as time passes, so the albedo rises through the
pulse and reaches about 0.8–0.9 for gold at peak drive. The Briareus default for gold is
Lindl's power-law fit,
``1 - \alpha = 0.32\,(T_r/100\ \mathrm{eV})^{-0.7}(t/1\ \mathrm{ns})^{-0.38}`` (Lindl et
al. 2004, Sec. IV.A), and Hammer and Rosen, Phys. Plasmas 10, 1829 (2003), describe the
self-similar wave.

A sphere is the one cavity with a closed-form answer. Every point on the inner surface
of a sphere sees every other point through the same kernel, so the incident flux is
uniform wherever the source lies. With a port that takes a fraction ``f`` of the sphere
area, the incident flux is

```math
H = \frac{\eta P}{A}\,\frac{1}{1 - \alpha(1 - f)} .
```

The factor ``1/[1 - \alpha(1 - f)]`` is the cavity multiplier, which is about 9 at
``\alpha = 0.95`` and ``f = 6\,\%``. It also multiplies any radiation that a
discretization spuriously removes or adds, so a closure error of 10⁻³ per row matters at
high albedo. At ``\alpha = 0.925``, a 5 × 10⁻⁴ shift in the mean wall row sum changes
the capsule drive of a NIF hohlraum by 0.3% and its P2 by about 0.05%
([`RadiationModel`](@ref)).

As long as the albedos are fixed, the capsule flux is linear in the laser deposition,
``H_{\text{capsule}} = R\,P``, with a response matrix ``R`` that depends only on the
geometry and the albedos. A pointing study that changes only where the laser power lands
therefore needs ``R`` only once. A temperature-dependent albedo makes the problem
nonlinear. The solve then iterates the albedos to self-consistency with the flux, and
``R`` becomes the linearization about one albedo state.

**In Briareus.** [`view_factors`](@ref) computes occluded view factors with the exact
point-to-polygon kernel near the emitter. Where a component carries an exact curved
surface, the calculation integrates over that surface. On a sphere, flat facets
misstate the exchange between neighboring elements by an amount of order one, while the
curved calculation is exact within round-off. The option `closed = true` removes the closure
error while preserving reciprocity ([`enforce_closure!`](@ref)), and
[`closure_error`](@ref) reports the error.

[`solve`](@ref) solves the radiosity system, [`WallLossAlbedo`](@ref) models the Marshak
wall loss, and [`flux_response`](@ref) returns the matrix ``R``. The tutorials
[Integrating sphere](@ref) and [Entrance-hole size and the power balance](@ref) check
these functions against the closed-form sphere solution, the uniform-flux power balance,
and a Monte Carlo photon walk. The reference page is [Radiation](@ref).

## Drive symmetry

A capsule converges to a small fraction of its initial radius, so a small drive
variation around it grows into a large distortion of the compressed fuel. The tolerance
for the lowest modes is of order 1% in the time-integrated flux (Lindl 1995; Lindl et
al. 2004). Briareus measures the flux variations over the capsule by expanding the flux
about the capsule center. For an azimuthally symmetric hohlraum, a Legendre expansion in
the polar angle ``\theta`` from the hohlraum axis suffices,

```math
H(\theta) = \sum_l a_l P_l(\cos\theta), \qquad
a_l = \frac{2l + 1}{4\pi}\int H\,P_l(\cos\theta)\,d\Omega ,
```

and the mode-``l`` asymmetry is the ratio ``a_l/a_0``, written P2/P0 for ``l = 2``.
Because ``P_2(\pm 1) = 1`` and ``P_2(0) = -1/2``, a positive P2/P0 means that the poles
are hotter than the waist, which is a pole-hot drive and an oblate implosion. A negative
P2/P0 means that the waist is hotter, which is a waist-hot drive and a prolate
implosion. Real spherical harmonics ``Y_{lm}`` extend the expansion to flux that also
varies in azimuth, such as the mode 1 left by a missing bundle or by a power imbalance
between hemispheres.

The geometry filters the modes. Each capsule point integrates the wall emission over a
wide solid angle, which suppresses high orders. The modes ``l = 2`` and ``l = 4``
therefore dominate the flux that reaches the capsule, and P6 is smaller still. A drive
that is symmetric between the two hemispheres has no odd Legendre modes.

The low modes have different consequences. Mode 1 pushes the hot spot sideways, at
about 100 km/s of hot-spot velocity per percent of mode-1 flux over the rise and peak
(Casey et al., Phys. Rev. Lett. 126, 025002 (2021); MacGowan et al., High Energy Density
Phys. 40, 100944 (2021); Young et al., Phys. Plasmas 27, 082702 (2020)). This velocity
carries kinetic energy that the hot spot does not convert to heat. P2 and P4 distort the
hot spot and shell, with the same loss of stagnation pressure and yield.

Pointing controls P2 because each cone deposits its power at a particular wall latitude
as seen from the capsule. Raising the cone fraction places more power near the waist and
drives P2 negative, and moving a ring's aim along the axis shifts its spots in latitude.
With two rings per hemisphere, the cone fraction and the axial aims of the two rings
suffice to null P2 and P4 together, as the first calculation on the home page does. On
NIF, each percent of cone fraction at peak power changes the hot-spot P2 by about 2.7 µm
(Callahan et al., Phys. Plasmas 25, 056305 (2018)).

**In Briareus.** [`legendre_moments`](@ref) and [`ylm_moments`](@ref) integrate the
harmonics over the exact solid angle of each facet as seen from the capsule center, since
a centroid rule leaks P0 into P2 at the 0.5% level. [`mode_amplitude`](@ref) returns the
rotation-invariant amplitude of each degree, and [`flux_moments`](@ref) returns the
capsule-flux moments of a scenario. [`symmetry_objective`](@ref) and
[`optimize_pointing`](@ref) null chosen modes at a fixed drive, and
[`hotspot_velocity`](@ref) converts mode 1 to a velocity. The tutorials are [Designing a
hohlraum pointing](@ref), which covers port symmetry, mode 1, power balance, and
pointing, [Pointing and power errors](@ref), and [From drive asymmetry to implosion
metrics](@ref). The reference pages are [Mode analysis](@ref), [Optimization](@ref), and
[Implosion metrics](@ref).

## Time dependence

A NIF hohlraum laser pulse lasts several nanoseconds, from 5.5 to 14.1 ns over the 39
shots in Callahan et al. (2018). A low-power picket launches the first shock, the drive
stays steady through a trough, and a rise to peak power sets the final implosion
velocity. Each cone has a separate pulse, so the cone fraction varies through the shot.
Light crosses a hohlraum in tens of picoseconds, so the radiation field tracks the drive
at each instant. The slow parts of the problem are the energy stored in the wall and the
plasma in the hohlraum.

Several changes to the hohlraum during the pulse shift the drive symmetry:

- **Wall motion.** The ablated wall plasma moves the x-ray emission surface inward at
  about 50–100 µm/ns (Chen et al., Phys. Plasmas 27, 022702 (2020)).
- **LEH closure.** Gold blown off the LEH rims shrinks the holes, which lowers the loss
  through them and moves the outer-cone footprints.
- **The gold bubble.** The outer-cone picket blows off a bubble of high-Z plasma under
  the outer-cone footprints. The bubble tip moves inward at 300–460 µm/ns, and the
  bubble absorbs inner-cone light before that light reaches the waist. The inner-cone
  deposition therefore moves toward the LEHs, and the drive turns pole-hot (Callahan et
  al. 2018). On N221204, the capsule-flux P2/P0 swings from waist-hot to pole-hot during
  peak power (Kritcher et al., Phys. Rev. E 109, 025204 (2024)).
- **Cross-beam energy transfer (CBET).** Where beams cross in the LEH plasma, the beat
  between two beams drives an ion-acoustic wave that scatters power from one beam into
  the other. The transfer runs from the higher frequency to the lower one, in the frame
  of the flowing plasma. A wavelength detuning Δλ between cones sets the direction and
  size of the transfer, and a positive Δλ = λ(inner) − λ(outer) moves power from the
  outer cones to the inner ones. On NIF, Δλ is quoted at 1ω, which is three times its 3ω
  value (Michel et al., Phys. Rev. Lett. 102, 025004 (2009)), and N221204 used 2.75 Å at
  1ω (Kritcher et al., Phys. Rev. E 109, 025204 (2024)).
- **Backscatter.** Stimulated Brillouin and Raman scattering return part of a beam's
  power out of the LEH before it reaches the wall (Kruer 1988).

**What Briareus models, and what it does not.** The drive is quasi-static: at each
time, Briareus solves the radiosity for the deposition, wall albedos, and geometry at
that time. The loss of each wall element depends on its temperature history. Wall
motion, LEH closure, the bubble, CBET, and backscatter are reduced models, calibrated to
published simulations and measurements that each model's docstring cites. Briareus does
not solve hydrodynamics, trace refraction, or store energy in the hohlraum plasma.

As a result, the synthetic Dante is 35–54 eV low at 9 ns on three shots after the laser
turns off ([Verification and validation](@ref)). The CBET model assumes a uniform LEH
plasma, so calibrate it before relying on its transfer magnitudes. Briareus does not
model the implosion itself, and [`capsule_drive`](@ref) prepares the capsule flux
history as input for a capsule-only hydrodynamics code.

**In Briareus.** [`PulseShape`](@ref) and [`with_pulses`](@ref) set the powers in time,
and [`drive_history`](@ref) runs the quasi-static history. [`WallMotion`](@ref),
[`LipClosure`](@ref), [`GapClosure`](@ref), [`BubbleAbsorption`](@ref), [`CBET`](@ref),
[`TwoZoneCBET`](@ref), and [`Backscatter`](@ref) are the reduced models. `Beam.dlambda`
is the detuning at the beam wavelength, which is 3ω on NIF. [`dante1`](@ref) defines the
NIF Dante 1 instrument for synthetic measurements of the drive. The tutorial [Retuning a
drive to a reference shot](@ref) runs a history, and `examples/n221204.jl` is the
benchmark against N221204. The reference pages are [Radiation](@ref) and [Laser–plasma
models](@ref).

## Further reading

- J. D. Lindl, "Development of the indirect-drive approach to inertial confinement
  fusion and the target physics basis for ignition and gain", Phys. Plasmas 2, 3933
  (1995). It sets out the physics basis of indirect drive, including hohlraum
  energetics, symmetry, and capsule stability.
- J. D. Lindl et al., "The physics basis for ignition using indirect-drive targets on
  the National Ignition Facility", Phys. Plasmas 11, 339 (2004). It updates that basis
  for NIF, and Sec. IV covers hohlraum energetics and wall loss.
- S. Atzeni and J. Meyer-ter-Vehn, *The Physics of Inertial Fusion* (Oxford University
  Press, 2004). This textbook treats implosions, ignition, and indirect drive.
- M. F. Modest, *Radiative Heat Transfer*, 3rd ed. (Academic Press, 2013), and J. R.
  Howell, M. P. Mengüç and R. Siegel, *Thermal Radiation Heat Transfer*, 6th ed. (CRC
  Press, 2015). Both texts cover view factors, their identities, and the radiosity
  method.
- W. L. Kruer, *The Physics of Laser Plasma Interactions* (Addison-Wesley, 1988). It
  covers laser absorption, stimulated scattering, and the ion-acoustic coupling behind
  CBET.
- J. J. MacFarlane, "VISRAD—A 3-D view factor code and design tool for high-intensity
  laser and particle beam target experiments", J. Quant. Spectrosc. Radiat. Transfer
  81, 287 (2003). It describes the view-factor method as VisRad implements it.
- A. L. Kritcher et al., Phys. Rev. E 109, 025204 (2024). It describes the modeling
  chain behind the N221204 symmetry tuning and provides the benchmark data that Briareus
  checks against.

The docstrings cite the primary source of each default and calibrated number, and they
state when a value is an engineering default or a derived model rather than a published
measurement.
