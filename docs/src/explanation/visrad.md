# Working with VisRad files

VisRad, from Prism Computational Sciences, is the view-factor code used for most
hohlraum and backlighter pointing work (MacFarlane, J. Quant. Spectrosc. Radiat.
Transfer 81, 287 (2003)). Briareus reads and writes VisRad workspaces, pointing tables,
and beam-power files, so a design can move between the two codes.

This page maps VisRad concepts to Briareus, lists the files that each reader and writer
handles, summarizes how the results of the two codes compare, and states where the codes
differ, including the VisRad features that Briareus lacks. It ends with a walkthrough of
a study that starts from a VisRad workspace. The [Physics background](@ref) page covers
the physics that both codes compute, and [VisRad interchange](@ref) documents every
reader and writer.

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

With [`VisRadProfile`](@ref), the laser deposition on NIF hohlraum walls agrees with
VisRad 21 within 0.7% rms per element, as [Verification and validation](@ref)
describes. The comparison covers deposition only. The radiosity, absolute drive levels,
and mode amplitudes of the two codes have not been compared. [`write_visrad_kit`](@ref)
and [`compare_visrad_kit`](@ref) set up a comparison for any case.

**Modes.** The VisRad Surface Element Statistics fit Legendre polynomials and real
spherical harmonics to the element values by least squares, and the manual does not
specify the weighting. Briareus instead integrates the harmonics over the exact solid
angle of each element. The Legendre coefficients have the same meaning in both codes
(``A_l`` and ``a_l``, with ``A_2/A_0 = a_2/a_0`` = P2/P0), but the two estimates differ
on a coarse mesh. For a matched comparison, apply [`visrad_legendre_fit`](@ref) to the
element values from both codes.

VisRad's spherical harmonics are normalized so that ``Y_{00} = 1``, which makes them the
orthonormal harmonics of [`ylm_moments`](@ref) times ``\sqrt{4\pi}``. The VisRad
documentation does not state whether VisRad includes the Condon–Shortley phase, so the
signs of odd-``M`` coefficients may differ, although the per-``L`` amplitudes do not.

## Where the codes differ

### The beam away from focus

Near best focus, both codes deposit the same super-Gaussian, but they differ away from
focus. The Briareus model is geometric optics. It sums the best-focus profile over a
quadrature of the directions that fill the image of the beam aperture, which convolves
the focal profile with a disk for a round beam or with a square for a square beam such
as a NIF beam ([`Beam`](@ref)). A NIF quad is the sum of its four square beams, which
cross at the aim point. This model conserves power at any distance from focus. It
matches the exact convolution for a round aperture ([Laser spot on a foil](@ref)) and
for a square beam and a quad (`test/aperture.jl`).

The VisRad model is an analytic profile, a super-Gaussian that widens and blends toward
a square away from focus. [`VisRadProfile`](@ref) implements it, with two constants
fitted to VisRad deposition, and [`visrad_profile`](@ref) takes the envelope ratios from
a workspace. Both models give a square spot far from the focus of a square beam, but the
analytic profile widens faster than the aperture image. On a hohlraum wall 3–8 mm past
focus, the geometric model differs from the VisRad deposition by 10% rms per element,
with peaks 10% higher. Neither model is a measurement of the real beams, so use
[`VisRadProfile`](@ref) to reproduce a VisRad calculation.

The beam models also differ in smaller ways:

- **Spot rotation.** VisRad's rotation 0 is the quad horizontal, which is rotated from
  the beam's port frame by 1.6–5.3° depending on the cone, and the readers and writers
  convert between the two. A positive rotation turns the spot clockwise when viewed
  along the beam, which is the default `rotation_sense = :beam`.
- **The beam axis.** The VisRad axis runs from the port on the chamber wall through the
  Reference Point, while the Briareus axis is parallel to the port direction. The
  difference at focus is under 1 µm for millimeter-scale aims.
- **Occultation.** Briareus tests each f-cone direction at each point, or with
  [`VisRadProfile`](@ref), the beam axis through each point. VisRad casts its shadows
  differently, so the deposition behind an occluder a few millimeters upstream of a
  surface can differ by tens of percent per element.
- **Beam totals.** VisRad rescales the deposited total of each beam, while
  [`VisRadProfile`](@ref) normalizes each transverse plane. On a foil that intercepts
  the whole beam, the two totals differ by 0.2% at 40° incidence and by 2.2% at 78°.
- **Capture/clearance report.** The VisRad report applies the TaLIS margins as fixed
  0.5 mm widths around its 1% and 10% cones, and its incident angle is the angle of the
  steepest f-cone ray. [`talis_check`](@ref) applies the 70° limit to the beam axis and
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
When rebuilding a VisRad primitive by hand, note that VisRad sets the grid size of a
sphere, cylinder, or cylindrical hohlraum on its outer wall, and the inner wall lies
inward by the wall thickness.

### Closure and visibility

A discretized view-factor matrix closes only to its quadrature error, and at high albedo
the cavity multiplies that error. For a target declared closed, with apertures over every
opening, Briareus rescales the view factors so that every row sums to one while
reciprocity holds ([`enforce_closure!`](@ref)). [`hohlraum`](@ref) declares its targets
closed, but [`visrad_target`](@ref) does not. Pass `closed = true` to `visrad_target`
once the apertures close the cavity, and check for leaks with [`open_fraction`](@ref).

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

## Starting from a VisRad workspace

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

**7. Compare a case in both codes.** For a target built in Briareus, here a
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
