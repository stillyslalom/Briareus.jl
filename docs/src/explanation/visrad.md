# For VisRad users

VisRad, from Prism Computational Sciences, is the view-factor code used for most
hohlraum and backlighter pointing work (MacFarlane, J. Quant. Spectrosc. Radiat.
Transfer 81, 287 (2003)). Briareus covers the same core calculation of laser
deposition, 3D view-factor radiosity, and capsule drive symmetry. It also imports and
exports VisRad files, and its laser deposition has been compared with VisRad 21 on NIF
hohlraums.

This page maps VisRad concepts to Briareus, lists the files that each reader and writer
handles, summarizes how the results of the two codes compare, and states where the codes
differ, including the VisRad features that Briareus lacks. It ends with a walkthrough of
porting a VisRad study. The [Physics background](@ref) page covers the physics that both
codes compute, and [VisRad interchange](@ref) documents every reader and writer.

## Concepts

| VisRad | Briareus | Notes |
|:--|:--|:--|
| Workspace (`.vrw`) | [`VisRadWorkspace`](@ref) as loaded; then a [`Target`](@ref) and a vector of [`Beam`](@ref)s | Briareus has no workspace object (see below the table). |
| Target component (object), component tree | [`VisRadObject`](@ref); [`Component`](@ref) | One component per object, except that a cylindrical hohlraum becomes five: the wall, two end caps, and two LEH apertures. `object.folder` holds the tree folder, for selecting parts. |
| Object visibility (Show/Hide Objects) | `VisRadObject.visible`; the GUI display mode *Hidden* | Hiding changes only the drawing, as in VisRad, so a hidden object that VisRad includes stays in the calculations. |
| Surface elements, object grid ("Number of mesh pts") | Elements (radiating patch sides) | [`visrad_component`](@ref) meshes primitives on the VisRad grid, or on a Briareus grid with `primitive_h`. One-sided surfaces radiate from the front, and `two_sided` surfaces radiate from both sides. |
| Albedo, x-ray conversion efficiency | [`Material`](@ref): `albedo`, `conversion` | Constant, tabulated in time, or a model such as [`WallLossAlbedo`](@ref) (Marshak wall loss) or [`Conversion`](@ref). |
| LEH (elements of albedo 0) | [`aperture`](@ref) | Transparent. The incident flux is the flux that escapes. |
| Laser beam, beam cluster | [`Beam`](@ref), its `group` | [`nif_beams`](@ref) returns the NIF beams `B111`–`B468`, and [`nif_quads`](@ref) returns the quads. `group` is the cone. |
| Pointing Reference Point, focus offset | `aim`, `defocus` | Same sign convention: a positive value moves the focus along the propagation direction. |
| Spatial profile (super-Gaussian), built-in phase plates | [`SuperGaussianSpot`](@ref) (1/e semi-axes); [`VISRAD_PHASE_PLATES`](@ref), [`visrad_spot`](@ref) | The VisRad NIF CPP radii are half widths at half maximum, and the readers convert them. |
| Beam profile away from focus | f-cone sum (default); [`VisRadProfile`](@ref) | See "The beam away from focus" below. |
| Time-dependent beam powers, pulse shapes | [`PulseShape`](@ref), [`with_pulses`](@ref), [`drive_history`](@ref) | A pulse is piecewise linear in ns and TW. |
| Direct laser power source | `deposit(op, beams).element` ([`deposit`](@ref)) | TW absorbed per element, not TW/cm². [`visrad_deposition`](@ref) converts the VisRad values. |
| Radiosity results (Flux In, Flux Out) | [`RadiationSolution`](@ref): `H`, `B` | TW/mm². [`to_Wcm2`](@ref) converts to W/cm². |
| Surface element statistics (Legendre and ``Y_{LM}`` fits) | [`legendre_moments`](@ref), [`ylm_moments`](@ref) | See "Modes" below. [`visrad_legendre_fit`](@ref) and [`visrad_ylm_fit`](@ref) reproduce the VisRad fits. |
| Capture-clearance report | [`clearance`](@ref), [`ApertureKeepOut`](@ref) | Worst case over pointing and spot tolerances. |

A Briareus study has no workspace object. The target, beams, and precomputed operators
are separate values, and the operators are a [`DepositionOperator`](@ref), a
[`RadiationModel`](@ref), or both in a [`Scenario`](@ref). VisRad workspaces and tables
use cm, TW/cm², µm for spot radii, and seconds for pulse-shape files, while Briareus
uses mm, TW/mm², ns, and TW. The readers and writers convert between the two.

## Files

| File | Read | Written | Notes |
|:--|:--|:--|:--|
| NIF SST pointing CSV | [`read_visrad_sst`](@ref) | [`write_visrad_sst`](@ref) | Aim (without defocus) and defocus per beam. Beams absent from the file are turned off, as in VisRad. VisRad uses this format to set pointing. |
| Laser Beam Summary CSV | [`read_visrad_summary`](@ref) | [`write_visrad_summary`](@ref) | Ports, pointing, focus, power, and spots. The manual does not show the headers after "Power", so the written headers are an assumption. |
| Time-dependent beam powers CSV | [`read_visrad_powers`](@ref) | [`write_visrad_powers`](@ref) | One column per beam, in TW against ns. For NIF, VisRad assigns the powers to the 3ω cones. |
| Pulse-shape library file | [`read_visrad_pulse_shape`](@ref) | — | W against s. The column order is an assumption. |
| Workspace `.vrw` (keyed text, VisRad 20–21; JSON, VisRad 21) | [`read_visrad_workspace`](@ref), [`visrad_target`](@ref) | [`write_visrad_workspace`](@ref) | Components and beams, from either format. Components include CAD as generalized meshes, spheres, rectangles, and cylindrical hohlraums. The writer copies a text template and rewrites the beam pointing, focus, power, and on/off state, leaving everything else unchanged. A JSON template is an error, and so is writing over a workspace that holds VisRad results unless `overwrite = true`. |
| Computed power sources in a `.vrw` | [`visrad_power_sources`](@ref), [`visrad_deposition`](@ref) | — | The VisRad per-element deposition, mapped onto a target built from the same workspace. VisRad 21 saves a computed workspace as JSON, and both formats give the same tables. |
| Surface Element Properties (`.sed`), Power Summary (`.psd`) | [`read_visrad_table`](@ref) | — | The file layout is not documented, so the reader tolerates variations. |
| Benchmark kit | [`compare_visrad_kit`](@ref) | [`write_visrad_kit`](@ref) | Pointing, beam summary, powers, and target description for rebuilding a case in VisRad, with the Briareus results named after the VisRad Power Summary columns. |
| NIF CMT XML, `.bti` intersection points, beam-energy files | — | — | Not implemented. The CMT schema is undocumented, and no public sample was found. |

## How the results compare

VisRad 21 computed the laser deposition on two NIF hohlraum workspaces built from
Briareus geometry. Briareus loaded each workspace, built the same target and beams, and
compared its per-element deposition with the VisRad deposition. With
[`VisRadProfile`](@ref), wall deposition differs from the VisRad values by 0.45–0.7% rms
per element, and peaks agree within 0.1%. [Verification and validation](@ref) gives the
setup and all the numbers.

On a foil workspace with four beams, the totals agree to the table precision
(3.6000 TW), and elements above 20 TW/cm² agree within 1.4%. The faint wings near focus
(2–30 TW/cm²) differ by 8–15%. [`write_visrad_kit`](@ref) and
[`compare_visrad_kit`](@ref) set up the same comparison for any case. The comparison
covers deposition only, and the VisRad radiosity, absolute drive levels, and mode
amplitudes have not been compared with Briareus results.

**Modes.** The VisRad Surface Element Statistics fit Legendre polynomials and real
spherical harmonics to the element values by least squares, with undocumented weighting.
Briareus instead integrates the harmonics over the exact solid angle of each element.
The Legendre coefficients have the same meaning in both codes (``A_l`` and ``a_l``, with
``A_2/A_0 = a_2/a_0`` = P2/P0), but the two estimates differ on a coarse mesh. For a
matched comparison, apply [`visrad_legendre_fit`](@ref) to the element values from both
codes.

VisRad's spherical harmonics are normalized so that ``Y_{00} = 1``, which makes them the
orthonormal harmonics of [`ylm_moments`](@ref) times ``\sqrt{4\pi}``. The VisRad
documentation does not state whether VisRad includes the Condon–Shortley phase, so the
signs of odd-``M`` coefficients may differ, although the per-``L`` amplitudes do not.

## Where the codes differ

### The beam away from focus

Near best focus, both codes deposit the same super-Gaussian, but they differ away from
focus. The Briareus default is the geometric-optics model, which sums the best-focus
profile over a quadrature of f-cone directions and so convolves the focal profile with
the disk of focal points. This model conserves power at any distance from focus and
matches an exact convolution ([Laser spot on a foil](@ref)).

The VisRad model is analytic. It is a super-Gaussian whose semi-axes ``a(z)`` and
``b(z)`` and order ``n(z)`` grow with the distance ``z`` from focus, blended toward a
square whose weight also grows. VisRad cuts the profile off at 10⁻³ of its local peak
and renormalizes it in each transverse plane. The two shapes differ in kind. Away from
focus, the VisRad spot becomes square-shouldered, while the f-cone sum softens the focal
profile to about half its focal order at 15 mm.

On a hohlraum wall 3–8 mm past focus, the f-cone sum differs from the VisRad deposition
by 10% rms per element, with peaks 10% higher. [`VisRadProfile`](@ref) implements the
VisRad law. Its semi-axes, order, square weight, and square width follow the parameters
that VisRad exports, and two constants were fitted to the VisRad deposition. The
docstring gives the functional forms, and [`visrad_profile`](@ref) takes the envelope
ratios from a workspace.

Neither model is a measurement of the real beams. The default is the geometric-optics
convolution of the focal profile, and [`VisRadProfile`](@ref) is the VisRad model, so
use [`VisRadProfile`](@ref) to reproduce a VisRad calculation. The law was identified on
NIF beams at f/20.755 with the VisRad default lens ratio, and it was checked at an
envelope ratio of 1.2 and at the default.

The beam models also differ in smaller ways:

- **Spot rotation.** VisRad's rotation 0 is the quad horizontal, which is rotated from
  the beam's port frame by 1.6–5.3° depending on the cone, and the readers and writers
  convert between the two. A positive rotation turns the spot clockwise when viewed
  along the beam, which is the default `rotation_sense = :beam`. The VisRad deposition
  at ±30°, 60°, and 90° on ten beams matches this sense within 0.04°, and the opposite
  sense is off by 60°.
- **The beam axis.** The VisRad axis runs from the port on the chamber wall through the
  Reference Point, while the Briareus axis is parallel to the port direction. The
  difference at focus is under 1 µm for millimeter-scale aims.
- **Occultation.** Briareus tests each f-cone direction at each point, or with
  [`VisRadProfile`](@ref), the beam axis through each point. VisRad's shadows are
  magnified. The shadow ray from a point leans away from the axis in proportion to the
  point's position in the spot, as if cast from a source 12–19 mm upstream of focus, and
  VisRad then rescales each beam to its full power. Behind a washer or a sphere 5 mm
  upstream of a foil, the axis test differs from VisRad by 30% rms per element. VisRad
  also deposits up to 7 × 10⁻⁴ TW/cm² on LEH washers that receive no light in Briareus.
- **Beam totals.** VisRad rescales the deposited total of each beam. On surfaces that
  intercept the whole beam, at any incidence, it rescales the total to the full beam
  power. When part of the beam misses every surface, it rescales the total to a share
  within ±2.5% of the geometric share. [`VisRadProfile`](@ref) instead normalizes each
  transverse plane, which deposits 0.2% too much power on a foil at 40° incidence and
  2.2% too much at 78°.
- **Capture/clearance report.** The VisRad report applies the TaLIS margins as fixed
  0.5 mm widths around its 1% and 10% cones, with no angular allowance. Its cones match
  the Briareus envelope, which is the best-focus contour grown by the f-cone, within
  0.05 mm up to 10 mm from focus. Its incident angle is the angle of the steepest f-cone
  ray (tilt + 1.38°). [`talis_check`](@ref) applies the 70° limit to the beam axis and
  reports a steepest ray above the limit as a review. Where the facility applies the 0.5°
  insertion and assembly tolerance, [`talis_check`](@ref) adds it to the clearances and
  the capture margin.
- **Laser reflectivity.** VisRad can reflect laser light from a surface, while Briareus
  absorbs all of it by default and warns when a workspace object reflects.
- **Unconverted light.** Under the VisRad "Fraction of Total Beam Power" model, the power
  column is the total of the 3ω, 2ω, and 1ω cones, and the readers take the 3ω share,
  ``P(1 - f_G - f_R)``. The Briareus unconverted-light check,
  [`unconverted_light_check`](@ref), treats the 2ω and 1ω light separately.

### Radiation on curved surfaces

The Briareus radiation model integrates over the exact surface that a component carries.
These surfaces include the cylinder and spheres that [`hohlraum`](@ref) builds and the
cylinders, cones, and spheres that [`visrad_target`](@ref) fits to remeshed CAD
(`fit`). Flat facets misstate the exchange between neighboring elements by an amount of
order one, which appears in the flux next to a laser spot. On the curved surface, the
flux in an integrating sphere is uniform within round-off ([Integrating sphere](@ref)).
The VisRad view-factor quadrature has not been compared with Briareus, so the size of
this effect in a VisRad calculation is unknown. When rebuilding a VisRad primitive by
hand, note that VisRad sets the grid size of a sphere, cylinder, or cylindrical
hohlraum on its outer wall, and the inner wall lies inward by the wall thickness.

### Closure and visibility

A discretized view-factor matrix closes only to its quadrature error, and at high albedo
the cavity multiplies that error. For a target declared closed, with apertures over every
opening, Briareus rescales the view factors so that every row sums to one while
reciprocity holds ([`enforce_closure!`](@ref)). [`hohlraum`](@ref) declares its targets
closed, but [`visrad_target`](@ref) does not. Pass `closed = true` to `visrad_target`
once the apertures close the cavity, and check for leaks with [`open_fraction`](@ref).
Whether VisRad applies a comparable correction has not been established.

By default, the visibility between two elements is determined from their centroids
(`visibility = :centroid`). With `:sampled`, Briareus traces a grid of rays wherever the
centroid rays and probe rays disagree. This option is the default for CAD and VisRad
targets, whose LEH washers and rims partly shadow elements.

### Element values

VisRad's direct laser power source is an element average, and centroid values differ
from it by up to 13% next to a spot peak. Briareus deposits the integral over each
element. [`visrad_deposition`](@ref) multiplies the VisRad values by the element areas,
so the two codes compare in TW per element.

### What VisRad has that Briareus does not

The following VisRad features have no counterpart in Briareus:

- STEP CAD import and the NIF CMT XML. Briareus imports STL and the CAD bundled in
  workspaces.
- Most VisRad primitives, including cylinders, cones, disks, boxes, polygons,
  halfraums, rugby and slotted hohlraums, surfaces of revolution, multi-element objects,
  wall thickness, and partial spheres. Briareus provides mesh builders for most of these
  shapes, but [`read_visrad_workspace`](@ref) skips them with a warning.
- Workspace import of unconverted 2ω and 1ω beams, time-dependent beam powers,
  energy-normalized beams, DPR (split OMEGA beams), pointing toward a diagnostic port or
  in target-mount frames, and time-dependent tables of albedo, conversion, lengths, and
  power sources. Briareus provides separate time-dependent models (described above) but
  does not import the VisRad tables.
- Laser reflection and power self-emission.

The home page summarizes what Briareus adds: gradient-based optimization, laser–plasma
corrections, the moving wall and closing holes, a synthetic Dante, worst-case clearance,
and NIF's target-configuration rules.

## Porting a VisRad study

The code below sketches the usual sequence. The documentation build does not run it
because it needs a workspace, and the file and component names are placeholders.

**1. Read the workspace.** With a template beam set, the reader applies the workspace
pointing, power, and spots to the NIF beams by name, which keeps their cones as
`group`:

```julia
using Briareus

ws = read_visrad_workspace("study.vrw"; template = nif_beams())
ws.objects                  # components: name, kind, folder, albedo, conversion, flags
beams = ws.beams            # 3ω power, aim, defocus and spot per beam
profile = visrad_profile(ws)   # VisRad's beam model, with this workspace's envelopes
```

**2. Check the deposition against VisRad.** For a workspace that VisRad has computed,
build a target on the VisRad elements without remeshing so that it can take the VisRad
per-element deposition. [`visrad_deposition`](@ref) maps only onto components built on
those elements, so use this target for the comparison only and build the radiation
target in step 3. VisRad saves a computed workspace as JSON, which
[`read_visrad_workspace`](@ref) parses in the same way as the text format. VisRad
deposits on a CAD triangle regardless of its winding, and CAD windings are often
inconsistent. The comparison target therefore treats CAD meshes as two-sided, and
without that option `visrad_target` warns about inconsistent windings:

```julia
t0 = visrad_target(ws; two_sided = true)
dep = deposit(DepositionOperator(t0, beams; profile), beams)
P = visrad_deposition(ws, t0)          # TW per element, from VisRad's table
wall = elements(t0, :Hohlraum_wall)    # the wall object's name in the workspace
sum(dep.element[wall]), sum(P[wall])
```

**3. Build the radiation target.** CAD can contain far more triangles than a view-factor
matrix should hold. Select the parts that bound the cavity, repair their normals, remesh
them, and keep the surfaces that bound the free space around a point in the gas:

```julia
t = visrad_target(ws; select = o -> o.folder == "Hohlraum",
                  orient = true, remesh = 0.5, inside = (0.0, 0.0, 2.0),
                  materials = Dict("Hohlraum_wall" => nif_gold()))
open_fraction(t).fraction    # pass closed = true above only if apertures close the cavity
model = RadiationModel(t)
```

**4. Solve and analyze.**

```julia
op = DepositionOperator(t, beams; profile)    # or the default f-cone model
sol = solve(model, deposit(op, beams))
capsule = elements(t, :Capsule)
a = legendre_moments(sol.H, t, capsule)
a[3] / a[1]                                   # P2/P0
```

**5. Add time-dependent powers.** [`read_visrad_powers`](@ref) converts the VisRad power
file into one pulse per beam, keyed by beam name, and the drive history evaluates the
beams at each time. Every beam needs a column in the file:

```julia
pulses = read_visrad_powers("powers.csv"; template = beams)
beams_at(time) = with_pulses(beams, pulses, time; by = :beam)
history = drive_history(model, op, beams_at, 0.0:0.25:9.0; observe = :Capsule)
history.moments[3, :] ./ history.moments[1, :]   # P2/P0 against time
```

**6. Optimize and write back.** Repoint and rebalance by cone. Then write the design into
a copy of the original workspace, which keeps the VisRad components, spots, and
settings, and into an SST file:

```julia
pointing = GroupPointing(beams; fields = (:z, :power), relative = true)
scenario = Scenario(t, pointing; observe = :Capsule, deposition_kw = (; profile))
x0 = initial_parameters(pointing)
drive = mean_flux(evaluate(scenario, x0))
objective = symmetry_objective(; drive)   # the direct penalty is on `observe`
lower, upper = bounds(pointing, x0; power = 0.3)
result = optimize_pointing(scenario, objective; x0, lower, upper)
design = apply(pointing, result.x)
write_visrad_workspace("study_repointed.vrw", "study.vrw", design)
write_visrad_sst("study_repointed_sst.csv", design)
```

**7. Benchmark a case in both codes.** For a target built in Briareus, here a
[`hohlraum`](@ref) named `target` with a component named `capsule`, the kit contains the
inputs that VisRad needs to rebuild the case, together with the Briareus results.
[`compare_visrad_kit`](@ref) then compares the VisRad element and power summary exports
quantity by quantity:

```julia
kit = write_visrad_kit("kit", target, design; observe = :capsule)
# ... build and run the case in VisRad from kit/README.txt, export its tables ...
compare_visrad_kit("kit"; elements = "capsule_elements.txt",
               power_summary = "power_summary.psd",
               names = Dict("hohlraum_barrel" => "wall"), io = stdout)
```

The file readers and writers take their format details from the public VisRad manual,
including its screenshots and example tables. The following details have not been
confirmed on exported files:

- the Laser Beam Summary headers after "Power" for elliptical phase plates, and the
  focus-offset units when the preferences are set to mm;
- the header strings, preamble lines, and extra columns of a NIF SST file, and whether
  the file lists beams that are turned off;
- the delimiter, header spellings, and row indices of a sphere's Save Data for Object
  export.
