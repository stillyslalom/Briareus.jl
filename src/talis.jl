# NIF TaLIS target-configuration checks. They cover 3ω capture and clearance, 1ω clearance
# and unconverted-light management, and the geometric hardware rules Briareus can
# represent. Each check is judged on the worst case over pointing, positioning and focus
# errors.

"Source of the rules implemented by `talis_check`."
const TALIS_SOURCE = "NIF \"TCC Configuration Requirements\" (NIF User Forum, 27 Oct 2018)"

"""
    TALIS_OUT_OF_SCOPE

Requirements of the TCC Configuration Requirements document that `talis_check` does
not evaluate, because Briareus has no model of the hardware involved.
"""
const TALIS_OUT_OF_SCOPE = [
    "positioner clearance (25 mm inside the CIVS NFOV — within 120 mm of TCC for TANDM-124 or 150 mm otherwise — and 35 mm outside), which requires positioner and diagnostic geometry",
    "target-to-TAS clearance (5 mm axially and 10 mm radially, including insertion and retraction), which requires TAS geometry",
    "TAS withdrawal envelope (60 mm radius for TARPOS 90-239 and TANDM 90-348, or 29 mm for C-TARPOS 90-015, with a 38 mm target height), whose cylinder axis is not specified",
    "diagnostic clearance to the target shroud swept volume (10 mm), which requires shroud geometry",
    "ARC beam intersection with NIF beam footprints on target features, because ARC beams are not modeled",
]

const _TALIS_BLOWBY = "must be assessed for blow-by by the backscatter working group"
const _TALIS_LEH = "LEH clearance (entrance-hole edge, not hardware) must be assessed for blow-by by the backscatter working group"

"""
    TaLISRow

One check of `talis_check`, for a (beam, rule, component) triple.

- `beam` — beam name (`"upper beams"`/`"lower beams"` for `:tas_stay_in`)
- `rule` — `:capture_3w`, `:incidence_3w`, `:clearance_3w`, `:clearance_1w`,
  `:management_1w`, `:diagnostic_1w` or `:tas_stay_in` (see `talis_check`)
- `component` — target component (`:none` when a beam misses every capture surface)
- `status` — `:pass`; `:fail` (the criterion is violated in the worst case); or
  `:review` (a TaLIS "evaluate further" outcome, or not decidable automatically)
- `margin` — worst-case value less the requirement, in `unit` (`:mm`, or `:deg` for
  angle rules); positive passes
- `worst`, `nominal` — the measured quantity in the worst case (errors and the
  tolerance applied) and at nominal (neither applied)
- `required` — the TaLIS threshold, in `unit`
- `point` — worst location (mm)
- `note` — consequence or explanation
"""
struct TaLISRow
    beam::String
    rule::Symbol
    component::Symbol
    status::Symbol
    margin::Float64
    unit::Symbol
    worst::Float64
    nominal::Float64
    required::Float64
    point::Vec3
    note::String
end

"""
    Omega1Reflection

The specular 1ω reflection behind a `:management_1w` row of [`talis_check`](@ref) that
was decided on reflection, as [`omega1_reflection`](@ref) returns it.

- `beam`, `component` — as in the row
- `beamlet_index`, `incident` — the beamlet whose reflection comes closest to an open
  port, and its direction
- `point`, `normal` — the centroid of the sub-triangle that reflects it, and the normal
  there
- `reflected` — the direction of the specular reflection
- `port`, `port_index` — the direction to the open port nearest that reflection, and
  its place among the open ports of the check
- `angle` — the angle (degrees) between `reflected` and `port`
- `spread` — the allowance (degrees) for the turn of the normal over the sub-triangle,
  twice the spread of the normal (0 on a flat mesh)
- `worst`, `margin` — `angle - spread` less twice the rule tolerance and never below
  zero, and that less the required angle, as in the row
- `exposed_area` — the area (mm², projected along the beam) of the lit sub-triangles of
  the item that lie in the worst-case 1ω footprint and are judged on reflection; a
  sub-triangle that reaches the footprint anywhere counts whole
- `offending_area` — the part of `exposed_area` on sub-triangles whose reflection comes
  within the required angle of an open port
- `reflected_fraction` — the fraction of the 1ω power of the beam that falls on those
  sub-triangles and leaves within the required angle of an open port, an estimate that
  [`omega1_reflected_power`](@ref) turns into a power

The areas separate a reflector from a sliver: the hazard is the reflected 1ω power that
enters another beamline, which scales with `offending_area` over the area of the
footprint. `reflected_fraction` takes each beamlet as the uniform square beam of the
nominal footprint ([`omega1_contour`](@ref) with `mode = :nominal`, at the focus of the
check) that [`unconverted_deposition`](@ref) deposits. A sub-triangle counts toward a
beamlet whole when its centroid lies in the square of that beamlet and its reflection of
that beamlet comes within the required angle of an open port, with the share of the
power of the beamlet equal to its area projected along the beamlet over the area of the
square at its distance along the beam. A sub-triangle in shadow counts toward none of
these quantities. The shadow test is made at the centroid, so a sub-triangle that a shadow
edge crosses counts whole or not at all. Where several sub-triangles reflect at the same
worst angle, `point` is on the one with the largest projected area.
"""
struct Omega1Reflection
    beam::String
    component::Symbol
    beamlet_index::Int
    incident::Vec3
    point::Vec3
    normal::Vec3
    reflected::Vec3
    port::Vec3
    port_index::Int
    angle::Float64
    spread::Float64
    worst::Float64
    margin::Float64
    exposed_area::Float64
    offending_area::Float64
    reflected_fraction::Float64
end

"""
    TaLISReport

Result of `talis_check`, with `rows` (one `TaLISRow` per beam, rule and component), the
`settings` used (thresholds, error set, tolerance interpretation), `notes` on checks
that were not evaluated, and `reflections` (one [`Omega1Reflection`](@ref) per
`:management_1w` row decided on reflection). See `violations`, `write_talis_csv`.
"""
struct TaLISReport
    rows::Vector{TaLISRow}
    settings::NamedTuple
    notes::Vector{String}
    reflections::Vector{Omega1Reflection}
end

# The rule tolerance is a lateral allowance tan(α)·r, with r the distance of the point
# from the pivot.
struct _TaLISTol
    tanα::Float64
    pivot::Symbol            # :tcc, :aim, :max or :point
    point::Vec3
end

function _talis_tol(tolerance, pivot)
    pivot = _sym(pivot)
    tolerance >= 0 || throw(ArgumentError("tolerance must be ≥ 0 degrees"))
    if pivot isa Symbol
        pivot in (:tcc, :aim, :max) ||
            throw(ArgumentError("pivot must be :tcc, :aim, :max, or a point"))
        return _TaLISTol(tand(tolerance), pivot, zero(Vec3))
    end
    return _TaLISTol(tand(tolerance), :point, Vec3(pivot...))
end

(τ::_TaLISTol)(x, aim) =
    τ.tanα * (τ.pivot === :tcc ? norm(x) : τ.pivot === :aim ? norm(x - aim) :
              τ.pivot === :max ? max(norm(x), norm(x - aim)) : norm(x - τ.point))

_pivot_text(τ::_TaLISTol) =
    τ.pivot === :tcc ? "r = distance from TCC" :
    τ.pivot === :aim ? "r = distance from the beam's aim point" :
    τ.pivot === :max ? "r = maximum distance from TCC or the aim point" :
    @sprintf("r = distance from (%.3g, %.3g, %.3g) mm", τ.point...)

"""
    talis_check(target, beams; capture, hardware = all surfaces, leh = (), transparent = (),
                omega1_components = all surfaces, diagnostics = (), tolerance = 0.5, pivot = :tcc,
                pointing = 0.05, target_offset = 0.025, hardware_tolerance = 0.0,
                focus = 1.0, ssd = 0.0, gap = 0.1, incidence_power = 0.05, incidence_area = 0.0,
                offsets = nothing, open_ports = :nif, curvature = Dict(), references = Dict(),
                level = 2, resolution = 1e-4, rtol = 0.01, ...) -> TaLISReport

NIF TaLIS target-configuration checks from the "TCC Configuration Requirements"
(NIF User Forum, 27 Oct 2018, LMF Shot RI Resources). Every distance is measured
orthogonal to the beam, as the document states, and judged on the worst case over the
error set (and, except for incidence, the rule tolerance), never at nominal.

`capture` lists the components that intercept the beams, such as backlighter foils,
capture surfaces, and hohlraum walls. Together they form the capture surface of every
beam. The *landing component* of a beam is the first capture component that its nominal
axis intersects, and the capture and incidence rows are listed under it. `leh` lists the components that form the edge of a laser
entrance hole the beams pass through (the end caps or LEH lips of a hohlraum, e.g.
`(:cap_top, :cap_bottom)` for [`hohlraum`](@ref)); they are checked for 3ω clearance like
`hardware`, whether or not `hardware` names them. Here and in `hardware`, `leh`,
`omega1_components`, `diagnostics`, and `curvature`, a component may be named by its
part. A part split for computation (`curved_components`) is checked as a single
component, and its rows are listed under the part name. `transparent` names the parts or
components that the beams pass through, such as capsule tents and entrance-hole windows.
`talis_check` removes them from the target before the checks, and from every list of
components.

# Rules

- `:capture_3w` — the `capture_contour` (10%)-of-peak contour must lie ≥ `capture_margin`
  (0.5 mm) inside the substrate edge: the minimum over the substrate edges of the
  transverse distance to the beam envelope (best-focus contour grown by the f-cone at the
  axial position of each point, see `BeamEnvelope`). Substrate edges are the edges of the
  capture surface where beam light can leave it. Candidates are the free edges of the
  opaque mesh and the rims where the capture surface turns away from the beam, such as
  the edge between the inner face and the end face of a wall. Edges shared with another
  component are not candidates. A candidate counts where beam light reaches it and where
  light passing it at the distance `gap` (0.1 mm) does not intersect the capture surface
  first. A footprint that spans two capture components, such as two wall halves or a wall
  and a flush window, is therefore captured. A beam whose axis misses every capture
  component fails with component `:none`.
- `:incidence_3w` — the incidence of the beam axis must be < `max_incidence` (70°) to the
  target normal. The nominal angle is measured where the axis first intersects the
  capture surface, with exact normals on sphere, cylinder, cone, and torus surfaces. The
  worst case is the largest angle over the capture faces within the transverse error
  radius of the axis. The rule tolerance does not enter; the capture margin and the
  clearances include both the error set and the tolerance. A face counts where beam light
  reaches it. Faces inside an opening narrower than `gap`, such as the sides of a narrow
  joint, are excluded: a face counts only where a ball of diameter `gap` touches it from
  the beam side without intersecting another surface. The axis ray follows facility
  practice. The facility document states the limit without specifying a ray.

  A row that passes on the axis ray is a `:review` when the steepest ray of the f-cone
  exceeds the limit. That ray is at the axis angle plus the cone half-angle
  atan(1/(2f#)) (1.38° at NIF), which is the angle that VisRad's capture report lists
  (VisRad 21 reports tilt + 1.384–1.390° on plates tilted 68–69.7° toward either spot
  axis). The steep faces are the faces inside the nominal 10% footprint where the
  steepest ray exceeds the limit. They produce a review row only when they intercept at
  least `incidence_power` (0.05) of the beam power and cover at least `incidence_area`
  (0 mm²) of the beam cross-section. The note of the row lists both quantities. The same
  thresholds apply to the faces above the limit on the axis ray. A small steep face next
  to the axis, such as the wall of a recess or the bore of a fill-tube hole, therefore
  neither fails the rule nor produces a review row. Both thresholds are engineering
  defaults, and no facility criterion sets them.
- `:clearance_3w` — the `clearance_contour` (1%)-of-peak contour must clear each
  `hardware` component that is not a capture component by > `clearance_margin` (0.5 mm).
  Hardware downstream of the landing point is skipped, and so is hardware that beam light
  reaches only through the capture surface, such as a band outside a hohlraum wall. The
  reach test follows [`clearance`](@ref), with only the capture surface blocking the light
  and with its openings narrower than `gap` closed. Everything along the
  beam is checked if the beam misses every capture component. Capture and clearance failures have
  the TaLIS consequence, an assessment of blow-by by the backscatter working group. On an
  `leh` component the rule is an LEH-clearance assessment: not clearing it is a `:review`
  (on other hardware, a `:fail`; see "Entrance-hole edges").
- `:clearance_1w` — the 10% contour of the 1ω footprint must clear each
  `omega1_components` component by > `omega1_margin` (0.2 mm). Not clearing is a
  `:review` (the TaLIS outcome is to evaluate unconverted-light management) and is
  resolved by the next
  rule.
- `:management_1w` — for each surface the 1ω footprint does not clear: pass if its radius
  of curvature is ≤ `cylinder_radius` (2 mm, cylindrical) or ≤ `sphere_radius` (5 mm,
  spherical); otherwise the specular 1ω reflection from every lit, uncleared facet must stay >
  `reflection_angle` (20°) from every open quad (`open_ports`), less twice the tolerance
  angle (a tilt by α turns a reflection by 2α). On a curved surface the angle of each
  sub-triangle is also reduced by twice the spread of the surface normal over it (the
  largest angle between the normals at its centroid and at its vertices), so a coarse mesh
  does not clear a port that lies between the reflections of its sampled normals. The
  reported angle is zero when these reductions exceed the angle to the quad, because the
  reflection can then point at the quad. Only lit sub-triangles count: a sub-triangle is lit
  when no surface lies upstream of its centroid on the 1ω ray through it, so the far side
  of a solid and hardware behind a shield neither scatter nor reflect. A component whose
  uncleared surface is all in shadow passes. The lit test uses the nominal ray, a geometric
  choice and not a facility criterion. Both
  limits are on the unsigned radius: a concave surface diverges its reflection in the far
  field as a convex one does. The limits are inclusive, as the NIF User Guide (§5.6.2)
  words them ("not larger than"), so a shield with 5 mm dimples passes. The TaLIS
  document words them as strict. A radius up to 0.1% above a limit counts as within it,
  which is the tolerance of a surface fit. Curvature
  comes from `curvature[name]` when given, and otherwise from the `CylinderSurface`,
  `SphereSurface`, `ConeSurface` or `TorusSurface` of the component or a planar mesh. On a
  cone and a torus the radii vary over the surface, and each sub-triangle in the footprint
  is judged separately on its largest radii: it scatters if its smaller principal radius is
  ≤ `cylinder_radius` or its larger ≤ `sphere_radius`, and it is given the reflection check
  otherwise. The radius of a cone is its distance from the axis over the cosine of the
  half-angle, so a tapered stalk may scatter near its tip and reflect near its base. The
  radii of a torus are its minor radius and `|R/cos ψ + r|` at the tube angle ψ. A mesh
  with none of these, such as a CAD solid of a stalk and flat flange or a dimpled shield,
  is judged on the surfaces fitted to its faces (see "CAD meshes"), and a failing
  reflection check on it is a `:review`. A `curvature` entry is
  `(:cylinder, r)`, `(:sphere, r)`, `:flat`, or `(:dimpled, r)` / `(:dimpled, r, half_side)` for a surface covered with spherical
  dimples of radius of curvature `r`, e.g. the dimpled 1ω "sombrero" shield around the LEH
  of an ignition hohlraum, modeled as a flat `annulus_mesh`. A dimpled surface is judged
  like a sphere against `sphere_radius`. The NIF User Guide (§5.6.2) also requires a
  dimple half-side/radius ≥ 0.25, so a dimpled surface passes only with `half_side` given
  and that ratio met, and is a `:review` otherwise. A flat component without a
  `curvature` entry is given the reflection check, which a horizontal plate usually fails
  (it mirrors each beam into the conjugate port of the same hemisphere).
- `:diagnostic_1w` — the `diagnostics` components (diagnostic hardware modeled in the
  target) must stay ≥ 10 mm from 1ω light at TCC, growing linearly to 25 mm at 1 m
  (`10 + 0.015 r` mm, r the distance from TCC; interpretation of "a cone of 10 mm at TCC
  extruded to 25 mm at 1 m"). With no `diagnostics` the rule is listed in the `notes` of
  the report as not evaluated. Diagnostic hardware given only as `hardware` is checked
  for the 3ω and 0.2 mm 1ω clearances but not for this rule.
- `:tas_stay_in` — (NIF beams) no component may extend more than `stay_in` (19 mm)
  above the lowest aim point of an upper beam or below the highest aim point of a lower
  beam (TAS alignment stay-in zone; violating it may require a different alignment
  sequence or beam selection). `hardware_tolerance` is added to the extent.

The remaining requirements of the document are listed in `TALIS_OUT_OF_SCOPE`.

# CAD meshes

For a mesh component without a surface or a `curvature` entry, the `:management_1w` rule
fits planes, cylinders, cones, spheres, and tori to the faces of the mesh with
[`fit_surfaces`](@ref) and judges each facet on the surface of its face. A facet of a
flat face has no curvature and no normal spread, so a flat face is checked as the mirror
that it is. A facet of a curved face has the fitted radii, and its angle is reduced by
twice the largest angle between its normal and the fitted normals at its vertices. Each
dimple of a dimpled shield is fitted as a sphere, so the shield needs no `(:dimpled, r)`
entry. The dimple spacing rule of the User Guide is not applied to fitted dimples.

A remeshed component is fitted on the facets from which it was remeshed, because the
points that `remesh_mesh` adds lie off a curved face by more than the fit tolerance.
`references` maps component or part names to those facets as a `Mesh`, and each triangle
of the component then joins the region of its face. Without its reference, few faces of a
remeshed component are fitted.

A facet on no fitted face, such as a free-form fillet, has its radii estimated from the
turn of the vertex normals along its edges, where a vertex normal averages the facets
around the vertex within 40° of the facet. Such a facet scatters if its estimate with a
quarter added is within a limit, the fit residual is at most 0.1, and its normals spread
by at most 25°. Every other facet is given the reflection check with the spread of its
vertex normals. The estimate is exact on regular meshes of cylinders and within about 20%
on spheres. The quarter, residual, and spread limits are engineering defaults.

# 1ω footprint

The 1ω rules apply to beams whose `quad` is a NIF quad name (or that have an `offsets`
entry). A NIF quad-level beam (port within 0.1° of its quad port, as from `nif_quads`)
is expanded into its four beamlets (LMF beam table) sharing its aim and defocus. The
1ω footprint of each beamlet at its 3ω best-focus plane is a square of side `omega1_size`
whose nearest edge is `omega1_edge` = 4.45 mm (the TaLIS 10% contour) from the 3ω
axis, displaced in φ̂ toward the beamlet side of its quad (the side of the quad
axis its port lies on; NIF User Guide Fig. 4-12 — *derived*, confidence medium). The
default side is the User Guide's 22 mm footprint grown by 4.8 − 4.45 = 0.35 mm per
side, so its near edge is the TaLIS 10% contour (22.7 mm). Away from that plane the
footprint is the cone converging to the 1ω focus `omega1_focus` (default 460 mm, from
`nif_unconverted`) beyond the 3ω focus, with its center on the chief ray from the lens
center `lens_distance` (7.7 m) upstream: at axial position `s` the near edge is
`4.45 + 0.027 s` mm, i.e. closer to the 3ω axis upstream of focus (*derived*). Pass
`omega1_focus = Inf, lens_distance = Inf` for a prism (the footprint fixed in the
transverse plane). `offsets` maps beam names to a footprint direction (degrees from the
port θ̂ toward φ̂, or a vector) and overrides the NIF convention for that beam. The
focus error moves the footprint with the 3ω focal plane. The `:clearance_1w` and
`:diagnostic_1w` rules are distance rules and ignore shadowing, which is conservative. The
`:management_1w` rule counts lit surfaces only.

# Entrance-hole edges

The TaLIS document states 3ω clearance "to target features" without distinguishing the
entrance holes of a target from hardware, and gives every 3ω violation the same
consequence: the configuration "must be assessed for blow-by by the backscatter working
group". The consequence is an assessment and does not prohibit the configuration.
Reporting LEH edges as `:review` while hardware proper, such as shields, stalks,
diagnostics and closed windows, stays `:fail` **is an assumption of Briareus; the TaLIS
document does not state it**. It is based on the fact that no NIF hohlraum with 3.1
mm-diameter LEHs meets the rule on its LEH edge. The best-focus 1% contour of an inner
(23.5°) quad has a semi-axis of 1.145 mm along φ̂, which is horizontal and orthogonal to
the beam. With the axis through the LEH center, 1.55 − 1.145 = 0.405 mm remains to the lip
before the f-cone, any error or the tolerance is counted; the rule requires 0.5 mm. Light
that reaches the lip is LEH clipping, which the deposition computes as such.

# Tolerance and error set

The document adds "up to 0.5 degrees metrology/alignment/positioning tolerance" to the 3ω
and 1ω clearances; Briareus also applies it to the 3ω capture margin. The angle is an
insertion or assembly error of the target component: the beams must still clear with the
component rotated by up to 0.5° off nominal in the least favorable direction, whether the
whole target is inserted rotated or the component is assembled off-square (user, from
facility practice, 2026-10-27; the document does not give a formula). It enters as a
lateral allowance `r·tan(tolerance)`, with `r` the distance of the hardware point from the
pivot of the rotation: the largest displacement of the point that such a rotation causes,
taken in full toward the beam (conservative). The default `pivot = :tcc` is the target
inserted rotated about TCC; a component assembled off-square rotates about its mount,
given as a point (`pivot = (0, 0, 12.0)`). `:aim` (rotation about the beam aim point) and
`:max` (the larger of the TCC and aim distances) are alternatives; with `tolerance = 0`
the allowance is dropped.

It is combined with the error set of `clearance` by linear addition (no RSS):

    worst = nominal − (pointing + target_offset + hardware_tolerance) − focus/(2F) − r·tan(tolerance)

evaluated at each point and minimized over the component (for the 1ω footprint the
focus term is the footprint shift over `±focus` instead of the f-cone). The
`target_offset` and `hardware_tolerance` partly overlap what the tolerance is meant to
cover, so this double counts conservatively; set them to 0 to rely only on the
tolerance. `ssd` (mm) widens the 3ω envelopes as in `clearance`.

Distances are minimized over the whole of each triangle (and each substrate edge), not at
sample points. Every distance in these rules is Lipschitz in the point, so a
branch-and-bound subdivision bounds the minimum from below. The Lipschitz constant is √(1
+ cone²) for the beam envelope, 1 plus its taper for the 1ω footprint and tan(tolerance)
for the tolerance allowance. The reported worst and nominal values are those lower bounds,
never above the exact minimum and within `resolution` (mm) or `rtol` times the distance of
the value from the rule threshold, whichever is larger: a bound never crosses the
threshold, so the status is exact (up to `resolution`), and only large margins are
reported coarser (1% by default). A plate crossed by a beam between its vertices fails.
The incidence rule uses the `4^level` sub-triangles of the capture components, each with
its normal. The specular-reflection rule includes each sub-triangle of a component that
has any point inside the footprint, and whether a sub-triangle reaches the footprint is
determined in the same way. Clearance-only far-field
wings (`nif_wings`) are not used: the TaLIS rules refer to contours of the beam spot.
"""
function talis_check(t::Target, beams::AbstractVector{<:Beam}; capture,
                     hardware = nothing, leh = (), transparent = (), omega1_components = nothing,
                     diagnostics = (), tolerance = 0.5, pivot = :tcc,
                     pointing = 0.05, target_offset = 0.025, hardware_tolerance = 0.0,
                     focus = 1.0, ssd = 0.0, gap = 0.1,
                     capture_contour = 0.1, capture_margin = 0.5, max_incidence = 70.0,
                     incidence_power = 0.05, incidence_area = 0.0,
                     clearance_contour = 0.01, clearance_margin = 0.5,
                     omega1::Bool = true, omega1_margin = 0.2, omega1_edge = 4.45,
                     omega1_size = nothing, omega1_focus = nothing, lens_distance = NIF_LENS_DISTANCE,
                     offsets = nothing, open_ports = :nif, reflection_angle = 20.0,
                     cylinder_radius = 2.0, sphere_radius = 5.0, curvature = Dict{Symbol,Any}(),
                     references = Dict{Symbol,Mesh}(),
                     stay_in = 19.0, level::Integer = 2, resolution = 1e-4, rtol = 0.01)
    resolution > 0 || throw(ArgumentError("resolution must be > 0"))
    0 <= rtol < 1 || throw(ArgumentError("rtol must be in [0, 1)"))
    gap >= 0 || throw(ArgumentError("gap must be ≥ 0"))
    0 <= incidence_power <= 1 || throw(ArgumentError("incidence_power must be a fraction in [0, 1]"))
    incidence_area >= 0 || throw(ArgumentError("incidence_area must be ≥ 0"))
    curvature, references = _symbol_keys(curvature), _symbol_keys(references)
    if !isempty(transparent)
        # Remove the parts that the beams pass through, together with their names.
        clear = Set{Symbol}(Symbol(n) for n in transparent)
        gone = Set(ci for n in clear for ci in part_pieces(t, n))
        kept = [c for (ci, c) in enumerate(t.components) if !(ci in gone)]
        isempty(kept) && throw(ArgumentError("every component of the target is transparent"))
        t = Target(kept)
        keep = ns -> ns === nothing ? nothing : Symbol[Symbol(n) for n in ns if !(Symbol(n) in clear)]
        capture, hardware, leh = keep(capture), keep(hardware), keep(leh)
        omega1_components, diagnostics = keep(omega1_components), keep(diagnostics)
    end
    tol = _talis_tol(tolerance, pivot)
    R = pointing + target_offset + hardware_tolerance
    # Each checked item pairs a name with its components, the pieces of a part or one
    # component.
    surf = Pair{Symbol,Vector{Int}}[]
    for p in parts(t)
        cis = [ci for ci in part_pieces(t, p) if t.components[ci].kind === :surface]
        isempty(cis) || push!(surf, p => cis)
    end
    idx(names) = Pair{Symbol,Vector{Int}}[Symbol(n) => part_pieces(t, Symbol(n)) for n in names]
    cap_idx = idx(capture)
    hw_idx = hardware === nothing ? surf : idx(hardware)
    leh_idx = idx(leh)
    hw_idx = vcat(hw_idx, [g for g in leh_idx if !any(h -> first(h) === first(g), hw_idx)])
    o1_idx = omega1 ? (omega1_components === nothing ? surf : idx(omega1_components)) : empty(surf)
    dg_idx = omega1 ? idx(diagnostics) : empty(surf)
    geo = Dict(ci => _talis_samples(t, ci, level)
               for ci in unique(Int[ci for g in (cap_idx, hw_idx, o1_idx, dg_idx) for p in g for ci in last(p)]))
    # The capture surface is the union of the capture components, and only it blocks the
    # light in the reach tests of the 3ω rules.
    capset = Set{Int}(ci for g in cap_idx for ci in last(g))
    noncap = Set{Int}(ci for ci in eachindex(t.components) if !(ci in capset))
    cap_geo = [geo[ci] for ci in sort!(collect(capset))]
    o1 =omega1_contour(; edge = omega1_edge, size = omega1_size, focus = omega1_focus)
    f1 = o1.focal_shift
    on = omega1_contour(; mode = :nominal, focus = f1)   # where the light is, for its power
    vb = [_value_beam(b) for b in beams]
    table = any(_is_nif, vb) ? _nif_beam_table() : nothing
    bls = [omega1 ? _omega1_beamlets(b, offsets, table) : nothing for b in vb]
    ports = _talis_open_ports(open_ports, vb)
    cx = (; tol, R, focus = Float64(focus), ssd = Float64(ssd), cap_idx, hw_idx, o1_idx, dg_idx,
          leh = Symbol[first(g) for g in leh_idx], level = Int(level),
          capset, noncap, cedges = _capture_edges(t, capset), gap = Float64(gap),
          gc = _gap_closure(t, capset, gap), capbvh = _capture_bvh(t, capset),
          geo, cap_geo, capture_contour, capture_margin, max_incidence = Float64(max_incidence),
          incidence_power = Float64(incidence_power), incidence_area = Float64(incidence_area),
          clearance_contour, clearance_margin, tolerance = Float64(tolerance),
          omega1_margin = Float64(omega1_margin), o1.c0, o1.h0, f1,
          p0 = on.c0, q0 = on.h0,
          L = Float64(lens_distance), ports, reflection_angle = Float64(reflection_angle),
          cylinder_radius = Float64(cylinder_radius), sphere_radius = Float64(sphere_radius),
          curvature, references, curv = Dict{Int,_LazyCurvature}(), curv_lock = ReentrantLock(),
          curv_locks = Dict{Int,ReentrantLock}(), kinds = Dict{Int,Tuple{Symbol,Float64,Float64}}(),
          ε = Float64(resolution), rtol = Float64(rtol),
          lip1 = _omega1_lipschitz(o1.c0, o1.h0, f1, lens_distance))
    out = [TaLISRow[] for _ in vb]
    refl = [Omega1Reflection[] for _ in vb]
    _talis_beams!(out, refl, t, vb, bls, cx)
    rows = reduce(vcat, out; init = TaLISRow[])
    append!(rows, _talis_stay_in(t, vb, surf, Float64(stay_in), Float64(hardware_tolerance)))
    notes = String[]
    skipped = [b.name for (b, bl) in zip(vb, bls) if bl === nothing]
    omega1 && !isempty(skipped) && !isempty(o1_idx) &&
        push!(notes, "1ω rules for beams without a NIF quad name or 1ω offsets (" *
                     join(first(skipped, 12), ", ") * (length(skipped) > 12 ? ", …" : "") * ")")
    omega1 || push!(notes, "1ω rules (disabled)")
    omega1 && isempty(dg_idx) && any(!isnothing, bls) &&
        push!(notes, "diagnostics to 1ω light (no diagnostic components listed)")
    any(_is_nif, vb) || push!(notes, "TAS stay-in zone (no NIF beams)")
    settings = (; tolerance = Float64(tolerance), pivot = tol.pivot, pivot_point = tol.point,
                pivot_text = _pivot_text(tol), transverse = Float64(R),
                pointing = Float64(pointing), target_offset = Float64(target_offset),
                hardware_tolerance = Float64(hardware_tolerance), focus = Float64(focus),
                ssd = Float64(ssd), gap = Float64(gap), capture_contour = Float64(capture_contour),
                capture_margin = Float64(capture_margin), max_incidence = Float64(max_incidence),
                incidence_power = Float64(incidence_power), incidence_area = Float64(incidence_area),
                clearance_contour = Float64(clearance_contour),
                clearance_margin = Float64(clearance_margin), omega1_margin = Float64(omega1_margin),
                omega1_edge = Float64(omega1_edge), omega1_size = 2 * o1.h0, omega1_focus = f1,
                lens_distance = Float64(lens_distance), reflection_angle = Float64(reflection_angle),
                cylinder_radius = Float64(cylinder_radius), sphere_radius = Float64(sphere_radius),
                open_ports = length(ports), stay_in = Float64(stay_in),
                level = Int(level), resolution = Float64(resolution), rtol = Float64(rtol),
                capture = Symbol[first(g) for g in cap_idx], leh = cx.leh,
                diagnostics = Symbol[first(g) for g in dg_idx])
    return TaLISReport(rows, settings, notes, reduce(vcat, refl; init = Omega1Reflection[]))
end

# Runs the per-beam checks with one task per beam. The cost of a beam varies with the
# hardware in its footprints, and equal blocks of consecutive beams leave threads idle
# while the block of an expensive ring finishes.
function _talis_beams!(out, refl, t::Target, vb, bls, cx)
    @sync for bi in eachindex(vb)
        Threads.@spawn _talis_beam!(out[bi], refl[bi], t, vb[bi], bls[bi], cx)
    end
    return out
end

# Per-beam checks (3ω capture, incidence and clearance; 1ω clearance, management and
# diagnostics). `bl` contains the 1ω beamlets of the beam, or is `nothing`.
function _talis_beam!(rows, refl, t::Target, b::Beam, bl, cx)
    aim = Vec3(b.aim)
    tol = cx.tol
    k = direction(b)
    env1 = BeamEnvelope(b; peak_fraction = cx.clearance_contour, margin = cx.ssd)
    env10 = BeamEnvelope(b; peak_fraction = cx.capture_contour, margin = cx.ssd)
    shift = cx.R + cx.focus * env1.cone          # exact worst-case transverse loss
    L3 = sqrt(1 + env1.cone^2)                   # Lipschitz constant of envelope_distance
    cone = cone_directions(b, _CLEARANCE_NCONE)[1]
    land, s_stop = 0, Inf                        # index of the landing item in cap_idx
    for (j, g) in enumerate(cx.cap_idx)
        s = _landing(t, env1, last(g); miss = Inf)
        s < s_stop && ((land, s_stop) = (j, s))
    end

    # 3ω capture (with the rule tolerance) and incidence (error set only)
    if !isempty(cx.cap_idx)
        if land == 0
            push!(rows, TaLISRow(b.name, :capture_3w, :none, :fail, -Inf, :mm, -Inf, -Inf,
                                 cx.capture_margin, aim,
                                 "beam axis misses every capture component and " * _TALIS_BLOWBY))
        else
            name = first(cx.cap_idx[land])
            dist10 = x -> envelope_distance(env10, x)[1]
            edges, admit = _substrate_edges(t, env10, cone, cx)
            worst, wp = _lipschitz_minimum(x -> dist10(x) - shift - tol(x, aim), edges,
                                       L3 + tol.tanα, (cx.ε, cx.rtol, cx.capture_margin), aim; admit)
            nom, _ = _lipschitz_minimum(dist10, edges, L3, (cx.ε, cx.rtol, cx.capture_margin), aim; admit)
            m = worst - cx.capture_margin
            note = !isfinite(worst) ? "no substrate edge" : m >= 0 ? "" : _TALIS_BLOWBY
            push!(rows, TaLISRow(b.name, :capture_3w, name, m >= 0 ? :pass : :fail, m, :mm, worst,
                                 nom, cx.capture_margin, wp, note))
            # The axis ray decides the status. The steepest ray of the f-cone, at the axis
            # angle plus the cone half-angle, gives a review row.
            hc = atand(1 / (2b.fnumber))
            worst, θn, ip, steep = _talis_incidence(t, b, env10, hc, cone, cx)
            m = cx.max_incidence - worst
            note = m <= 0 ? _TALIS_BLOWBY : steep === nothing ? "" :
                   @sprintf("steepest ray in the f-cone (axis angle + %.2f°) exceeds %g° on %.3g%% of beam power (%.3g mm² cross-section)",
                            hc, cx.max_incidence, 100 * steep.power, steep.area)
            push!(rows, TaLISRow(b.name, :incidence_3w, name,
                                 m <= 0 ? :fail : steep === nothing ? :pass : :review, m, :deg, worst,
                                 θn, cx.max_incidence, ip, note))
        end
    end

    # 3ω clearance
    dist1 = x -> envelope_distance(env1, x)[1]
    axial = x -> dot(x - env1.focus, env1.k)     # s of envelope_distance
    admit = _talis_reach(t, env1, cone, s_stop, cx)
    heap = Tuple{Float64,Float64,NTuple{3,Vec3},Bool}[]      # shared by the searches of this beam
    for (name, cis) in cx.hw_idx
        any(in(cx.capset), cis) && continue
        tris = _talis_tris(cx, cis)
        worst, wp = _lipschitz_minimum(x -> dist1(x) - shift - tol(x, aim), tris, L3 + tol.tanα,
                                   (cx.ε, cx.rtol, cx.clearance_margin), aim, axial, s_stop; admit, heap)
        nom, _ = _lipschitz_minimum(dist1, tris, L3, (cx.ε, cx.rtol, cx.clearance_margin), aim, axial, s_stop;
                                    admit, heap)
        m = worst - cx.clearance_margin
        lip = name in cx.leh
        note = !isfinite(worst) ? "not reached by the beam upstream of the landing point" : m > 0 ? "" :
               lip ? _TALIS_LEH : _TALIS_BLOWBY
        push!(rows, TaLISRow(b.name, :clearance_3w, name, m > 0 ? :pass : lip ? :review : :fail, m,
                             :mm, worst, nom, cx.clearance_margin, wp, note))
    end

    bl === nothing && return rows
    # 1ω clearance and management
    fw = x -> _omega1_distance(x, bl, cx)[2] - cx.R - tol(x, aim)
    fn = x -> _omega1_distance(x, bl, cx)[1]
    for (name, cis) in cx.o1_idx
        tris = _talis_tris(cx, cis)
        worst, wp = _lipschitz_minimum(fw, tris, cx.lip1 + tol.tanα, (cx.ε, cx.rtol, cx.omega1_margin), aim; heap)
        nom, _ = _lipschitz_minimum(fn, tris, cx.lip1, (cx.ε, cx.rtol, cx.omega1_margin), aim; heap)
        m = worst - cx.omega1_margin
        if m > 0
            push!(rows, TaLISRow(b.name, :clearance_1w, name, :pass, m, :mm, worst, nom,
                                 cx.omega1_margin, wp, ""))
        else
            push!(rows, TaLISRow(b.name, :clearance_1w, name, :review, m, :mm, worst, nom,
                                 cx.omega1_margin, wp,
                                 "1ω footprint does not clear (evaluated by the 1ω management check)"))
            push!(rows, _talis_management!(refl, t, name, cis, b, bl, cx))
        end
    end
    # diagnostics to 1ω light
    for (name, cis) in cx.dg_idx
        tris = _talis_tris(cx, cis)
        best, wp = _lipschitz_minimum(x -> fw(x) - (10 + 0.015 * norm(x)), tris,
                                  cx.lip1 + tol.tanα + 0.015, (cx.ε, cx.rtol, 0.0), aim; heap)
        nom, _ = _lipschitz_minimum(fn, tris, cx.lip1, (cx.ε, cx.rtol, 10.0), aim; heap)
        req = 10 + 0.015 * norm(wp)
        worst = best + req
        push!(rows, TaLISRow(b.name, :diagnostic_1w, name, best >= 0 ? :pass : :fail,
                             best, :mm, worst, nom, req, wp,
                             "required clearance varies linearly from 10 mm at TCC to 25 mm at 1 m"))
    end
    return rows
end

# Returns the incidence of the axis ray of beam `b` on the capture surface in the worst
# case and at nominal pointing (degrees), the point of the worst case, and the steep
# region that the steepest ray of the f-cone gives, or `nothing` (see `talis_check`,
# `:incidence_3w`). `env` is the envelope of the capture contour and `hc` the cone
# half-angle in degrees.
#
# The nominal angle is the angle between the axis and the surface normal where the axis
# first intersects the capture surface. The worst case is the largest angle over the
# sub-triangles within the transverse error radius of the axis that `_talis_face`
# accepts. A sub-triangle at or above the limit counts only when the faces at or above
# the limit inside the nominal footprint reach the size thresholds (`_talis_steep`).
function _talis_incidence(t::Target, b::Beam, env::BeamEnvelope, hc, cone, cx)
    gs, k, limit = cx.cap_geo, env.k, cx.max_incidence
    tri, xl = _capture_hit(t, env, cx.capset)
    θn = acosd(clamp(abs(dot(_surface_normal(t, tri, xl, k), k)), 0.0, 1.0))
    # Collect the sub-triangles within the error radius of the axis, steepest first.
    cand = Tuple{Float64,Int,Int}[]              # (angle, sample set, sub-triangle)
    axis = x -> hypot(dot(x - env.focus, env.e1), dot(x - env.focus, env.e2))
    for (j, g) in enumerate(gs)
        nper = length(g.leaves) ÷ max(length(g.tris), 1)
        for (it, tr) in enumerate(g.tris)
            m = sum(tr) / 3
            axis(m) - maximum(x -> norm(x - m), tr) > cx.R && continue
            for i in (it - 1) * nper + 1:it * nper
                l = g.leaves[i]
                first(_line_triangle_distance(env.focus, env.e1, env.e2, l[1], l[2], l[3])) <= cx.R || continue
                push!(cand, (acosd(clamp(abs(dot(g.normals[i], k)), 0.0, 1.0)), j, i))
            end
        end
    end
    sort!(cand; by = first, rev = true)
    # The steep regions by the axis direction and by the steepest ray, computed on demand.
    regions = nothing
    region = n -> (regions === nothing &&
                   (regions = _talis_steep(t, gs, env, _unit_frame(b), cone, limit - hc, limit, cx));
                   regions[n])
    counts = s -> s.power >= cx.incidence_power && s.area >= cx.incidence_area
    # The opening test uses the normal of the mesh facet that contains the centroid.
    face = (g, i) -> (l = g.leaves[i];
                      _talis_face(t, l[4], normalize(cross(l[2] - l[1], l[3] - l[1])), env, cone, cx))
    small = θ -> θ >= limit && !counts(region(2))
    θw, ip = -Inf, xl
    small(θn) || ((θw, ip) = (θn, xl))
    for (θ, j, i) in cand
        θ <= θw && break
        (face(gs[j], i) && !small(θ)) || continue
        θw, ip = θ, gs[j].leaves[i][4]
        break
    end
    # The axis ray intersects only steep faces below the size thresholds. The accepted
    # sub-triangle below the limit nearest the axis then gives the angle.
    if !isfinite(θw)
        near = [(axis(g.leaves[i][4]), j, i) for (j, g) in enumerate(gs) for i in eachindex(g.leaves)
                if envelope_distance(env, g.leaves[i][4])[1] <= 0]
        for (_, j, i) in sort!(near; by = first)
            θ = acosd(clamp(abs(dot(gs[j].normals[i], k)), 0.0, 1.0))
            (θ < limit && face(gs[j], i)) || continue
            θw, ip = θ, gs[j].leaves[i][4]
            break
        end
        isfinite(θw) || (θw = θn)
    end
    θn = min(θn, θw)
    steep = θw < limit && region(1).area > 0 && counts(region(1)) ? region(1) : nothing
    return θw, θn, ip, steep
end

# Returns the first capture triangle that the axis of the envelope `env` intersects and
# the point of intersection. The axis intersects a capture component, because the caller
# found the landing component.
function _capture_hit(t::Target, env::BeamEnvelope, capset)
    far = 4 * (t.scale + norm(env.aim)) + 1
    o = env.aim - far * env.k
    traveled = 0.0
    while traveled <= 2far
        τ, tri = closest_hit(t.bvh, o, env.k)
        tri == 0 && break
        x = o + τ * env.k
        t.tri_comp[tri] in capset && return Int(tri), x
        o = x + _ray_eps(t) * env.k
        traveled += τ
    end
    throw(ArgumentError("the beam axis misses every capture component"))
end

# Returns the unit surface normal where a ray along `k` intersects the component of
# triangle `tri`. The ray intersects the triangle at `x`. On a sphere, cylinder, cone, or
# torus surface the normal is exact at the point where the ray intersects that surface.
# Otherwise it is the triangle normal.
function _surface_normal(t::Target, tri::Integer, x, k)
    s = t.components[t.tri_comp[tri]].surface
    s isa Union{SphereSurface,CylinderSurface,ConeSurface,TorusSurface} || return t.tri_normal[tri]
    return last(surface_point(s, _onto_surface(s, x, k)))
end

# Returns the point where the line through `p` along `k` intersects the surface `s`, for
# a point `p` near the surface. Each Newton step moves the point along the line to the
# tangent plane at its projection onto the surface.
function _onto_surface(s, p, k)
    for _ in 1:6
        q, n = surface_point(s, p)
        c = dot(k, n)
        abs(c) > 1e-6 || break
        p += (dot(q - p, n) / c) * k
    end
    return p
end

# Returns the beam frame of `b` at unit power, so that an intensity is a fraction of the
# beam power per mm².
_unit_frame(b::Beam) = BeamFrame(remake(_value_beam(b); power = 1.0))

# Returns the steep regions of the capture surface inside the nominal footprint `env` as
# two named tuples `(; power, area)`, for the faces at an incidence of at least `θlo` and
# of at least `θhi` degrees. `power` is the fraction of the beam power that the faces
# intercept, from the f-cone mean intensity of the unit-power frame `frame`. `area` is
# their area in mm², projected along the beam. A sub-triangle counts when `_talis_face`
# accepts it, and its part inside the footprint is integrated by midpoint quadrature on
# pieces at most 0.05 mm across.
function _talis_steep(t::Target, gs, env::BeamEnvelope, frame::BeamFrame, cone, θlo, θhi, cx)
    k = env.k
    lip = sqrt(1 + env.cone^2)
    plo = alo = phi = ahi = 0.0
    buf = Vec3[]
    for g in gs
        nper = length(g.leaves) ÷ max(length(g.tris), 1)
        for (it, tr) in enumerate(g.tris)
            m = sum(tr) / 3
            envelope_distance(env, m)[1] - lip * maximum(x -> norm(x - m), tr) > 0 && continue
            for i in (it - 1) * nper + 1:it * nper
                c = clamp(abs(dot(g.normals[i], k)), 0.0, 1.0)
                θ = acosd(c)
                θ >= θlo || continue
                a, bb, d, x = g.leaves[i]
                r = max(norm(a - x), norm(bb - x), norm(d - x))
                envelope_distance(env, x)[1] - lip * r > 0 && continue
                N = cross(bb - a, d - a)
                _talis_face(t, x, normalize(N), env, cone, cx) || continue
                level = clamp(ceil(Int, log2(2r / 0.05)), 0, 5)
                empty!(buf)
                _subtri_vertices!(buf, a, bb, d, level)
                A1 = c * norm(N) / 2 / 4^level       # projected area of one piece
                p = A = 0.0
                for j in 1:3:length(buf)
                    y = (buf[j] + buf[j+1] + buf[j+2]) / 3
                    envelope_distance(env, y)[1] <= 0 || continue
                    p += A1 * _cone_mean_intensity(frame, cone, y)
                    A += A1
                end
                plo += p
                alo += A
                θ >= θhi && ((phi, ahi) = (phi + p, ahi + A))
            end
        end
    end
    return (; power = plo, area = alo), (; power = phi, area = ahi)
end

# Returns the smallest distance, measured normal to the line, from the line through `o`
# to the triangle (a, b, c), and the triangle point at that distance. `e1` and `e2` are
# unit vectors normal to the line and to each other. The distance is zero where the line
# intersects the triangle.
function _line_triangle_distance(o, e1, e2, a, b, c)
    P = (a, b, c)
    u = (dot(a - o, e1), dot(b - o, e1), dot(c - o, e1))
    v = (dot(a - o, e2), dot(b - o, e2), dot(c - o, e2))
    det = (u[2] - u[1]) * (v[3] - v[1]) - (u[3] - u[1]) * (v[2] - v[1])
    if det != 0
        w2 = (u[3] * v[1] - u[1] * v[3]) / det
        w3 = (u[1] * v[2] - u[2] * v[1]) / det
        w1 = 1 - w2 - w3
        min(w1, w2, w3) >= 0 && return 0.0, w1 * a + w2 * b + w3 * c
    end
    best, x = Inf, a
    for (i, j) in ((1, 2), (2, 3), (3, 1))
        du, dv = u[j] - u[i], v[j] - v[i]
        L2 = du^2 + dv^2
        τ = L2 > 0 ? clamp(-(u[i] * du + v[i] * dv) / L2, 0.0, 1.0) : 0.0
        d = hypot(u[i] + τ * du, v[i] + τ * dv)
        d < best && ((best, x) = (d, P[i] + τ * (P[j] - P[i])))
    end
    return best, x
end

# Checks whether a face of the capture surface at the point `x`, with normal `n`, enters
# the 3ω capture rules for the beam envelope `env`. Beam light must reach `x`
# (`_talis_lit`), and `x` must lie outside every opening narrower than the gap
# (`_exposed`) on the side that the light reaches. `n` is the normal of the mesh facet
# that contains `x`. The lit side matters on faces parallel to the beam, such as the walls
# of a slot.
function _talis_face(t::Target, x, n, env::BeamEnvelope, cone, cx)
    dj = _talis_lit(t, x, env, cone, 1e3 * _ray_eps(t), cx.ε, cx.gc)
    dj === nothing && return false
    return _exposed(t, x, dot(n, dj) < 0 ? n : -n, cx.gap)
end

# Returns a direction in `cone` along which beam light from the near side of the f-cone
# reaches the surface point `x`, or `nothing` when the light does not reach it. A
# direction in `cone` counts when its ray through `x` crosses the focal plane
# within `max(d, 0) + cone·|s| + res` of the best-focus contour, where `d` and `s` are the
# envelope distance and axial position of `x`. The steepest ray toward `x` crosses it at
# about `d`, and rays from the far side of the f-cone cross it up to `2 cone·|s|` farther
# out. Such a ray must reach `x` from upstream without crossing a triangle and, with
# `gc` (`_gap_closure`), without passing through a narrow opening of the capture surface.
# Light that passes outside the target and reaches `x` only from the far side of the
# f-cone therefore does not count.
function _talis_lit(t::Target, x, env::BeamEnvelope, cone, ε, res, gc)
    d, s = envelope_distance(env, x)
    D = max(d, 0.0) + env.cone * abs(s) + res
    for dj in cone
        envelope_distance(env, x - (s / dot(dj, env.k)) * dj)[1] <= D || continue
        any_hit(t.bvh, x - ε * dj, -dj) && continue
        gc === nothing && return dj
        _through_gap(t, x, -dj, gc[2], Inf, gc[2], gc[1]) || return dj
    end
    return nothing
end

# Checks whether a ball of diameter `gap` touches the surface point `x` from the side of
# the unit normal `n` without intersecting another triangle, which places `x` outside
# every opening narrower than `gap`. `n` is the normal of the facet that contains `x`.
# The test allows 1% of the radius, so the ball also fits next to a shallow fold between
# two chord facets of a curved mesh. With `gap = 0` every point passes.
function _exposed(t::Target, x, n, gap)
    gap > 0 || return true
    ρ = gap / 2
    return nearest_point(t.bvh, x + ρ * n).distance >= 0.99ρ
end

# Returns the edges of the capture triangles as `(a, b, t1, t2)`, with the triangles on
# either side. A free edge (one opaque triangle) has `t2 = 0`. An edge between two capture
# triangles has both. Edges shared with a triangle of another component, and edges of
# three or more triangles, are not included. Vertices are merged by position.
function _capture_edges(t::Target, capset)
    out = Tuple{Vec3,Vec3,Int,Int}[]
    isempty(capset) && return out
    q = 1e-7 * max(t.scale, 1.0)
    key(v) = (round(Int, v[1] / q), round(Int, v[2] / q), round(Int, v[3] / q))
    seen = Dict{NTuple{6,Int},Tuple{Int,Int,Int,Vec3,Vec3}}()
    for k in eachindex(t.tri_area)
        (t.tri_opaque[k] && t.tri_area[k] > 0) || continue
        vs = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
        for (i, j) in ((1, 2), (2, 3), (3, 1))
            a, b = key(vs[i]), key(vs[j])
            e = a < b ? (a..., b...) : (b..., a...)
            n, t1, t2, va, vb = get(seen, e, (0, 0, 0, vs[i], vs[j]))
            seen[e] = (n + 1, n == 0 ? k : t1, n == 1 ? k : t2, va, vb)
        end
    end
    for (n, t1, t2, a, b) in values(seen)
        t.tri_comp[t1] in capset || continue
        n == 1 && push!(out, (a, b, t1, 0))
        n == 2 && t.tri_comp[t2] in capset && push!(out, (a, b, t1, t2))
    end
    return out
end

# Returns the candidate substrate edges for the beam envelope `env` and the `admit` test
# of `_lipschitz_minimum` that selects the substrate edges among them. The candidates are
# the free edges of the capture surface and the edges between two capture triangles that
# face opposite ways along the beam, where the surface turns away from it. A candidate is
# a substrate edge when `_substrate_point` accepts one of three points along it, on the
# side of either triangle.
function _substrate_edges(t::Target, env::BeamEnvelope, cone, cx)
    k = env.k
    roots = NTuple{2,Vec3}[]
    which = Dict{NTuple{2,Vec3},Int}()
    for (i, (a, b, t1, t2)) in enumerate(cx.cedges)
        (t2 == 0 || (dot(t.tri_normal[t1], k) < 0) != (dot(t.tri_normal[t2], k) < 0)) || continue
        push!(roots, (a, b))
        which[(a, b)] = i
    end
    known = Dict{Int,Bool}()
    admit = function (s)
        i = which[s]
        get!(known, i) do
            a, b, t1, t2 = cx.cedges[i]
            any(f -> (x = a + f * (b - a);
                      _substrate_point(t, x, a, b, t1, env, cone, cx) ||
                      (t2 != 0 && _substrate_point(t, x, a, b, t2, env, cone, cx))),
                (1 / 6, 1 / 2, 5 / 6))
        end
    end
    return roots, admit
end

# Checks whether the point `x` on the edge from `a` to `b` of the capture triangle `T` is
# a substrate point for the beam envelope `env`. The triangle must pass `_talis_face` next
# to `x`. Light that passes the edge at the gap distance, beyond the edge in the plane of
# `T`, must also not intersect a capture triangle first.
function _substrate_point(t::Target, x, a, b, T, env::BeamEnvelope, cone, cx)
    ε = 1e3 * _ray_eps(t)
    n = t.tri_normal[T]
    u = normalize(cross(b - a, n))
    dot(u, t.tri_v0[T] + (t.tri_e1[T] + t.tri_e2[T]) / 3 - x) > 0 && (u = -u)   # away from T
    _talis_face(t, x - ε * u, n, env, cone, cx) || return false
    _, tri = closest_hit(t.bvh, x + max(cx.gap, ε) * u - ε * env.k, env.k)
    return tri == 0 || !(t.tri_comp[tri] in cx.capset)
end

# Returns a BVH of the opaque triangles in the capture components `capset`. The
# identifiers are the target's triangle numbers. Only the capture surface blocks the rays
# of the 3ω reach tests, so those rays are cast in this BVH, and each ray result equals
# the result in the target BVH with the other components skipped.
function _capture_bvh(t::Target, capset)
    ks = Int32[id for id in sort(t.bvh.ids) if t.tri_comp[id] in capset]
    return _sah_bvh(BVH(t.tri_v0[ks], t.tri_e1[ks], t.tri_e2[ks], ks))
end

# Returns the `admit` test of `_lipschitz_minimum` for a hardware triangle in the 3ω
# clearance. The triangle counts when beam light reaches a vertex or the centroid of one
# of its `4^level` sub-triangles upstream of `s_stop` (`_reachable`, with only the capture
# surface blocking the light and its openings narrower than the gap closed). Without
# capture components every triangle counts.
function _talis_reach(t::Target, env::BeamEnvelope, cone, s_stop, cx)
    isempty(cx.capset) && return nothing
    reach = Dict{Vec3,Bool}()
    test = x -> get!(reach, x) do
        d, s = envelope_distance(env, x)
        s <= s_stop && _reachable(t, cx.noncap, env, cone, x, d, s, cx.gc, cx.capbvh)
    end
    buf = Vec3[]
    return function (tri)
        empty!(buf)
        _subtri_vertices!(buf, tri[1], tri[2], tri[3], cx.level)
        for j in 1:3:length(buf)
            p, q, r = buf[j], buf[j+1], buf[j+2]
            (test(p) || test(q) || test(r) || test((p + q + r) / 3)) && return true
        end
        return false
    end
end

# 1ω management of an uncleared item `name` made of the components `cis`. The result is the
# worst row of its components (status first, then margin), under the name of the item. If
# that row was decided on reflection, its reflection is pushed to `refl`, with the areas of
# every component of the item.
function _talis_management!(refl, t::Target, name::Symbol, cis, b::Beam, bl, cx)
    rank(r) = r.status === :fail ? 0 : r.status === :review ? 1 : 2
    best, bx = nothing, nothing
    xs = Omega1Reflection[]
    for ci in cis
        r, x = _talis_management(t, ci, b, bl, cx)
        x === nothing || push!(xs, x)
        (best === nothing || (rank(r), r.margin) < (rank(best), best.margin)) && ((best, bx) = (r, x))
    end
    r = best
    bx === nothing ||
        push!(refl, Omega1Reflection(bx.beam, name, bx.beamlet_index, bx.incident, bx.point, bx.normal,
                                     bx.reflected, bx.port, bx.port_index, bx.angle, bx.spread, bx.worst,
                                     bx.margin, sum(x -> x.exposed_area, xs), sum(x -> x.offending_area, xs),
                                     sum(x -> x.reflected_fraction, xs)))
    return r.component === name ? r :
           TaLISRow(r.beam, r.rule, name, r.status, r.margin, r.unit, r.worst, r.nominal, r.required,
                    r.point, r.note)
end

# 1ω management of an uncleared component, by curvature or else by specular reflection:
# its row and, when the row was decided on reflection, the reflection.
function _talis_management(t::Target, ci::Integer, b::Beam, bl, cx)
    c = t.components[ci]
    aim = Vec3(b.aim)
    kind, rc, half = _curvature_kind(t, ci, cx)
    lim = kind === :cylinder ? cx.cylinder_radius :
          (kind === :sphere || kind === :dimpled) ? cx.sphere_radius : NaN
    if kind !== :flat && kind !== :unknown && _within(rc, lim)
        what = kind === :dimpled ? "spherical dimple" : string(kind)
        note = @sprintf("%s curvature radius %.3g mm ≤ %.3g mm scatters 1ω light", what, rc, lim)
        m = max(lim - rc, 0.0)
        # The NIF User Guide (§5.6.2) requires a dimple half-side / radius of at least 0.25.
        if kind === :dimpled && !isfinite(half)
            return TaLISRow(b.name, :management_1w, c.name, :review, m, :mm, rc, rc, lim, aim,
                            note * ". Dimple spacing is unknown; verify half-side/radius ≥ 0.25 (NIF User Guide §5.6.2)"), nothing
        elseif kind === :dimpled && half / rc < 0.25
            return TaLISRow(b.name, :management_1w, c.name, :review, m, :mm, rc, rc, lim, aim,
                            note * @sprintf(". Dimple half-side/radius %.3g is below 0.25; periodicity is too short (NIF User Guide §5.6.2)",
                                            half / rc)), nothing
        end
        return TaLISRow(b.name, :management_1w, c.name, :pass, m, :mm, rc, rc, lim, aim, note), nothing
    end
    # A mesh without a surface is judged on the surfaces fitted to its faces. A facet that
    # no fit covers has its radii estimated from the turn of its normals. An estimate counts
    # where its residual is small and the facets are fine enough, with a quarter added to
    # the radius for its error.
    mc = kind === :unknown ? _component_curvature(t, ci, cx) : nothing
    # The surface type, the curvature kind, and the fits are known only at run time. The
    # scan over the sub-triangles is a separate function, compiled for their types.
    return _management_scan(t, c, c.surface, cx.geo[ci], kind, Float64(rc), Float64(half), Float64(lim), mc,
                            b, bl, cx)
end

# (The type parameters force a compiled copy per surface and fit type. Without them the
# compiler calls one copy for the abstract types that it infers at the call.)
function _management_scan(t::Target, c::Component, surface::S, g, kind::Symbol, rc::Float64, half::Float64,
                          lim::Float64, mc::M, b::Beam, bl, cx) where {S,M}
    aim = Vec3(b.aim)
    αw, αn, wp = Inf, Inf, aim
    aw = 0.0                                     # projected area of the witness sub-triangle
    fw = x -> _omega1_distance(x, bl, cx)[2] - cx.R - cx.tol(x, aim)
    fn = x -> _omega1_distance(x, bl, cx)[1]
    # On a cone or torus the radii of curvature vary over the surface, and each
    # sub-triangle in the footprint is judged on the largest radii over it.
    varying = kind === :cone || kind === :torus
    nl = length(g.leaves) ÷ max(length(g.tris), 1)
    scat = (Inf, NaN, NaN, aim, false)           # (limit − radius, radius, limit, point, fitted), the least
    gentle = 0.0
    kq = direction(b)
    exposed, offending, frac = 0.0, 0.0, 0.0
    planar = 0.0                                 # the part of `offending` on flat faces
    wit = (0, kq, kq, kq, 0, NaN, 0.0)           # beamlet, k, normal, reflection, port, angle, spread
    lit = falses(length(bl))
    reached = false
    for (i, (leaf, n, spread)) in enumerate(zip(g.leaves, g.normals, g.spreads))
        tri = (leaf[1], leaf[2], leaf[3])
        _talis_reaches(fw, tri, cx.lip1 + cx.tol.tanα, cx.omega1_margin, cx.ε) || continue
        reached = true
        # A sub-triangle scatters or reflects only the beamlets that light its centroid.
        for j in eachindex(bl)
            lit[j] = _omega1_lit(t, leaf[4], _omega1_ray(leaf[4], bl[j], cx))
        end
        any(lit) || continue
        flat = kind === :flat
        if varying || mc !== nothing
            class, R1, R2, spread = _leaf_curvature(surface, kind, rc, half, mc, nl, i, tri, spread, cx)
            if class === :scatter
                fitted = mc !== nothing && mc.region[(i-1)÷nl+1] != 0
                v = _within(R1, cx.cylinder_radius) ?
                    (max(cx.cylinder_radius - R1, 0.0), R1, cx.cylinder_radius, leaf[4], fitted) :
                    (max(cx.sphere_radius - R2, 0.0), R2, cx.sphere_radius, leaf[4], fitted)
                v[1] < scat[1] && (scat = v)
                continue
            end
            varying && (gentle = max(gentle, R1))
            flat = !isfinite(R1)
        end
        hitn = _talis_reaches(fn, tri, cx.lip1, 0.0, cx.ε)
        αl = Inf
        av = cross(leaf[2] - leaf[1], leaf[3] - leaf[1]) / 2
        for (j, (kb, fb, ô)) in enumerate(bl)
            lit[j] || continue
            r = kb - 2 * dot(kb, n) * n
            # A normal turned by the spread or by the tolerance turns the reflection by
            # twice that. The angle is zero once that range contains the port direction.
            raw, pj = findmin(p -> acosd(clamp(dot(r, p), -1.0, 1.0)), cx.ports)
            α = max(raw - 2 * spread - 2 * cx.tolerance, 0.0)
            αl = min(αl, α)
            # Among sub-triangles with equal angles, the largest one is the witness.
            ak = abs(dot(av, kb))
            if α < αw || (α == αw && ak > aw)
                αw, aw, wp = α, ak, leaf[4]
                wit = (j, kb, n, r, pj, raw, 2 * spread)
            end
            hitn && (αn = min(αn, max(raw - 2 * spread, 0.0)))
            if α <= cx.reflection_angle
                d = leaf[4] - fb
                if _omega1_square(d, kb, ô, cx.p0, cx.q0, cx.f1, cx.L) <= 0
                    h = cx.q0 * abs(1 - dot(d, kb) / cx.f1)
                    frac += abs(dot(av, kb)) / (4 * h^2)
                end
            end
        end
        ap = abs(dot(av, kq))
        exposed += ap
        if αl <= cx.reflection_angle
            offending += ap
            flat && (planar += ap)
        end
    end
    if reached && !isfinite(αw) && !isfinite(scat[1])
        return TaLISRow(b.name, :management_1w, c.name, :pass, Inf, :deg, Inf, Inf, cx.reflection_angle, aim,
                        "shadowed from 1ω light by upstream surfaces"), nothing
    end
    if !isfinite(αw) && isfinite(scat[1])
        prefix = varying ? string(kind) * " curvature radius" :
                 scat[5] ? "fitted curvature radius" :
                 "mesh curvature radius (+25% margin)"
        note = @sprintf("%s over the lit footprint is at most %.3g mm (limit %.3g mm) and scatters 1ω light",
                        prefix, scat[2], scat[3])
        return TaLISRow(b.name, :management_1w, c.name, :pass, scat[1], :mm, scat[2], scat[2], scat[3],
                        scat[4], note), nothing
    end
    worst = αw
    m = worst - cx.reflection_angle
    desc = kind === :unknown ? "CAD mesh (curved scattering faces excluded)" :
           kind === :flat ? "flat surface" :
           varying ? @sprintf("%s curvature radius up to %.3g mm (limit %.3g mm)", kind, gentle, cx.cylinder_radius) :
           @sprintf("%s curvature radius %.3g mm (limit %.3g mm)", kind, rc, lim)
    status = m > 0 ? :pass : kind === :unknown ? :review : :fail
    note = m > 0 ? "$desc. Specular 1ω reflection clears open quads." :
           @sprintf("%s. Specular 1ω reflection falls within %g° of an open quad from %.3g of %.3g mm² projected lit area (%.3g mm² flat), intercepting %.1f%% of beam 1ω power.",
                    desc, cx.reflection_angle, offending, exposed, planar, 100 * frac / length(bl))
    row = TaLISRow(b.name, :management_1w, c.name, status, m, :deg, worst, αn,
                   cx.reflection_angle, wp, note)
    isfinite(αw) || return row, nothing
    # (These names differ from the loop's `r`, `n`, and `kb`. A second assignment to `r`
    # would box it in the closure of the port search, which then allocates on every call.)
    wj, wk, wn, wr, wpj, wraw, wsp = wit
    return row, Omega1Reflection(b.name, c.name, wj, wk, wp, wn, wr, cx.ports[wpj], wpj, wraw, wsp, worst, m,
                                 exposed, offending, frac / length(bl))
end

"""
    omega1_reflection(report::TaLISReport, row::TaLISRow) -> Union{Omega1Reflection,Nothing}

The specular reflection behind a `:management_1w` row of `report`: the reflecting point,
the incident and reflected directions, the open port that the reflection threatens and
the projected areas in the footprint. `nothing` for a row decided on curvature and for a
row of another rule.
"""
function omega1_reflection(r::TaLISReport, row::TaLISRow)
    row.rule === :management_1w || return nothing
    i = findfirst(x -> x.beam == row.beam && x.component === row.component, r.reflections)
    return i === nothing ? nothing : r.reflections[i]
end

"""
    omega1_reflected_power(x::Omega1Reflection, power; reflectivity = 1.0) -> Float64

The 1ω power (in the unit of `power`, TW at the API) that the item of `x` reflects within
the required angle of an open port, when the beam of `x` carries `power` of 1ω light:
`reflectivity * power * x.reflected_fraction`. `power` is the 1ω power of the whole beam
(a quad, or a beamlet named by `offsets`), such as the `omega1` power of
[`visrad_unconverted`](@ref) or a fraction of the 3ω power.

`reflectivity = 1.0` is an *engineering default*, an upper bound: cold metals reflect 1ω
almost entirely before a plasma forms (gold about 0.98, aluminum about 0.94 at normal
incidence, from the optical constants of Johnson and Christy, Phys. Rev. B 6, 4370, 1972,
and Palik, Handbook of Optical Constants of Solids, 1985). A plasma absorbs most of it.
The estimate treats the reflection as specular and the light as uniform over the nominal
footprint, and it counts lit surfaces only. With full reflectivity it bounds the light
reflected toward the port. The part of that light that reaches the optics of the port is
not estimated.
"""
function omega1_reflected_power(x::Omega1Reflection, power::Real; reflectivity::Real = 1.0)
    0 <= reflectivity <= 1 || throw(ArgumentError("reflectivity must be in [0, 1]"))
    power >= 0 || throw(ArgumentError("power must not be negative"))
    return Float64(reflectivity) * Float64(power) * x.reflected_fraction
end

# The unsigned principal radii of curvature (smaller, larger) of a cone or torus, each the
# largest over the triangle `tri`. On a cone they are z sin α / cos² α, the distance from
# the axis over cos α, at height z from the apex, and Inf along the ruling. On a torus
# they are the minor radius and |R / cos ψ + r| at the tube angle ψ from the outer
# equator. Both vary monotonically between the vertices, except that the second radius of
# a torus is unbounded where the triangle crosses a pole of the tube.
function _surface_radii(s::ConeSurface, tri)
    sα, cα = sincosd(s.half_angle)
    z = maximum(p -> dot(p - s.apex, s.axis), tri)
    return max(z, 0.0) * sα / cα^2, Inf
end

function _surface_radii(s::TorusSurface, tri)
    cs = map(tri) do p
        n = last(surface_point(s, p))
        dot(n, _torus_coordinates(s, p)[3])
    end
    lo, hi = extrema(cs)
    R2 = (lo <= 0 <= hi) ? Inf : maximum(c -> abs(s.major_radius / c + s.minor_radius), cs)
    return minmax(s.minor_radius, R2)
end

# Unsigned principal radii of curvature of the triangles of a mesh without a `CurvedSurface`,
# from the turn of the vertex normals along the edges of each triangle (the per-face
# shape operator of Rusinkiewicz, 3DPVT 2004). The normal at a vertex of a triangle is the
# angle-weighted mean of the facet normals around the vertex that lie within `crease`
# degrees of the normal of that triangle, so a normal does not average across a sharp
# edge. On a regular mesh of a cylinder or sphere the vertex normals are the surface
# normals and the chords of the normals and of the points have the ratio 1/R, so the radii
# are exact.
#
# Returns, per triangle, (R1, R2, spread, quality): the radii (smaller, larger; Inf for no
# curvature), the largest angle (degrees) between the facet normal and its vertex normals,
# and the residual of the fit relative to the turn of the normals (0 for a flat triangle).
function _mesh_curvature(tris::AbstractVector{NTuple{3,Vec3}}, normals::AbstractVector{Vec3};
                         crease::Real = 40.0, scale::Real = 1.0)
    fan, q = _curvature_fan(tris, scale)
    cosc = cosd(crease)
    return [_triangle_curvature(tris, normals, fan, q, cosc, k) for k in eachindex(tris)]
end

_curvature_key(v, q) = (round(Int, v[1] / q), round(Int, v[2] / q), round(Int, v[3] / q))

# The triangles around each vertex of a mesh, with their corner angles, keyed on the
# vertex rounded to a grid of step `q` (returned beside the map).
function _curvature_fan(tris::AbstractVector{NTuple{3,Vec3}}, scale::Real)
    q = 1e-7 * max(scale, 1.0)
    fan = Dict{NTuple{3,Int},Vector{Tuple{Int,Float64}}}()      # vertex → (triangle, corner angle)
    for (k, tri) in enumerate(tris), i in 1:3
        a, b, c = tri[i], tri[mod1(i + 1, 3)], tri[mod1(i + 2, 3)]
        u, v = b - a, c - a
        lu, lv = norm(u), norm(v)
        (lu > 0 && lv > 0) || continue
        push!(get!(() -> Tuple{Int,Float64}[], fan, _curvature_key(a, q)),
              (k, acos(clamp(dot(u, v) / (lu * lv), -1.0, 1.0))))
    end
    return fan, q
end

# (R1, R2, spread, quality) of triangle `k`, as returned per triangle by `_mesh_curvature`.
function _triangle_curvature(tris, normals, fan, q, cosc, k)
    tri = tris[k]
    n = normals[k]
    vn = map(tri) do p
        m = zero(Vec3)
        for (j, w) in get(fan, _curvature_key(p, q), Tuple{Int,Float64}[])
            dot(normals[j], n) >= cosc && (m += w * normals[j])
        end
        nm = norm(m)
        nm > 0 ? m / nm : n
    end
    spread = maximum(v -> acosd(clamp(dot(v, n), -1.0, 1.0)), vn)
    e1, e2 = _ortho_basis(n)
    # Least squares for the symmetric S = [a b; b c] with Δn = S Δp over the three edges,
    # both in the tangent plane of the facet.
    A = zeros(6, 3)
    r = zeros(6)
    for (row, (i, j)) in enumerate(((1, 2), (2, 3), (3, 1)))
        dp, dn = tri[j] - tri[i], vn[j] - vn[i]
        x, y = dot(dp, e1), dot(dp, e2)
        A[2row-1, :] .= (x, y, 0.0)
        A[2row, :] .= (0.0, x, y)
        r[2row-1], r[2row] = dot(dn, e1), dot(dn, e2)
    end
    turn = norm(r)
    turn < 1e-9 && return (Inf, Inf, spread, 0.0)
    s = A \ r
    res = norm(A * s - r) / turn
    tr, det = s[1] + s[3], s[1] * s[3] - s[2]^2
    disc = sqrt(max(tr^2 / 4 - det, 0.0))
    κ1, κ2 = abs(tr / 2 + disc), abs(tr / 2 - disc)
    R1, R2 = minmax(1 / κ1, 1 / κ2)
    return (R1, R2, spread, res)
end

# The mesh curvature of the triangles of one component (in the order of
# `cx.geo[ci].tris`), fitted on first use of each triangle and shared by the beams of a
# check: only the triangles in the footprints are reached, and the others are never
# fitted. The vertex fan is built once. `state[k]` is 0 before the fit of triangle `k`, 1
# while one thread fits it and 2 once `out[k]` holds it; a thread that finds 1 fits the
# triangle for itself and stores nothing, so no lock is taken and no entry is written twice.
#
# `regions` are the surfaces that `fit_surfaces` finds in the mesh of the component, and
# `region[k]` is the index of the region of triangle `k`, or 0 for a triangle in no region.
# A triangle in a region is judged on the fitted surface, and its estimate is never used.
struct _LazyCurvature
    tris::Vector{NTuple{3,Vec3}}
    normals::Vector{Vec3}
    fan::Dict{NTuple{3,Int},Vector{Tuple{Int,Float64}}}
    q::Float64
    out::Vector{NTuple{4,Float64}}
    state::Vector{Threads.Atomic{UInt8}}   # AtomicMemory needs Julia 1.11
    regions::Vector{SurfaceRegion}
    region::Vector{Int}
end

function Base.getindex(c::_LazyCurvature, k::Integer)
    c.state[k][] == 0x02 && return c.out[k]
    fit = _triangle_curvature(c.tris, c.normals, c.fan, c.q, cosd(40.0), k)
    if Threads.atomic_cas!(c.state[k], 0x00, 0x01) == 0x00
        c.out[k] = fit
        c.state[k][] = 0x02
    end
    return fit
end

function _component_curvature(t::Target, ci, cx)::_LazyCurvature
    # Each component has a separate lock. The surface fit of a CAD part with 10⁵ facets
    # takes seconds, and the beams that need another component do not wait for it.
    mine = lock(() -> get!(ReentrantLock, cx.curv_locks, ci), cx.curv_lock)
    return lock(mine) do
        built = lock(() -> get(cx.curv, ci, nothing), cx.curv_lock)
        built === nothing || return built
        ks = [k for k in eachindex(t.tri_area) if t.tri_comp[k] == ci && t.tri_area[k] > 0]
        tris = cx.geo[ci].tris
        fan, q = _curvature_fan(tris, t.scale)
        n = length(tris)
        state = [Threads.Atomic{UInt8}(0x00) for _ in 1:n]
        regions, region = _component_regions(t, ci, cx.references)
        _drop_facet_planes!(region, regions, tris, t.tri_normal[ks], q)
        built = _LazyCurvature(tris, t.tri_normal[ks], fan, q, Vector{NTuple{4,Float64}}(undef, n), state,
                               regions, region)
        lock(() -> cx.curv[ci] = built, cx.curv_lock)
        built
    end
end

# Removes from `region` the planes that may be facets of a curved face. A tessellator
# renders a free-form extruded face as flat strips, and each strip fits a plane. Such a
# plane joins another plane or an unfitted facet across an edge at a turn between 0.5°
# and the crease angle of the mesh estimate (40°). A true flat face joins its neighbors at
# a crease, in its plane, or at a fitted curved face such as a fillet. The triangles of a
# removed plane are judged on the mesh estimate, which gives them the spread of their
# vertex normals.
function _drop_facet_planes!(region, regions, tris, normals, q)
    lo, hi = cosd(40.0), cosd(0.5)
    flat(k) = region[k] == 0 || regions[region[k]].surface === nothing
    edges = Dict{NTuple{2,NTuple{3,Int}},Vector{Int}}()
    facet = falses(length(regions))
    for (k, tri) in enumerate(tris), e in 1:3
        a, b = _curvature_key(tri[e], q), _curvature_key(tri[mod1(e + 1, 3)], q)
        a == b && continue
        seen = get!(() -> Int[], edges, minmax(a, b))
        for j in seen
            (region[j] != region[k] && flat(j) && flat(k) && lo <= dot(normals[j], normals[k]) < hi) || continue
            region[j] != 0 && (facet[region[j]] = true)
            region[k] != 0 && (facet[region[k]] = true)
        end
        push!(seen, k)
    end
    for k in eachindex(region)
        region[k] != 0 && facet[region[k]] && (region[k] = 0)
    end
    return region
end

# Returns the surfaces that `fit_surfaces` finds in the mesh of component `ci` and, for
# each component triangle with a nonzero area, its region index (0 when the triangle is in
# no region). The indices are in target-triangle order, which is the mesh order.
# `references` maps component or part names to the facets from which a component was
# remeshed.
function _component_regions(t::Target, ci, references)
    c = t.components[ci]
    ref = get(() -> get(references, c.part, nothing), references, c.name)
    regions, of = _region_fit(c.mesh, ref)
    ks = findall(==(ci), t.tri_comp)
    return regions, [of[j] for (j, k) in enumerate(ks) if t.tri_area[k] > 0]
end

# The surface fit of one mesh: the regions and, for each mesh triangle, its region index
# or 0. The fit depends only on the mesh and its reference facets, so `talis_check`,
# `omega1_disposition`, and every later call on the same geometry share it. An entry is
# found by the identity of the triangle vector and is valid while the vertex vector, patch
# vector, and reference are the same objects, which the weak references check. A mesh
# changed in place would therefore return a stale fit: the package builds a new mesh for
# every change.
struct _RegionFit
    triangles::WeakRef
    vertices::WeakRef
    patches::WeakRef
    fitted_on_reference::Bool
    reference::WeakRef                    # the reference's triangle vector, or `nothing`
    regions::Vector{SurfaceRegion}
    of::Vector{Int}
end
const _REGION_FITS = Dict{UInt,_RegionFit}()
const _REGION_FITS_LOCK = ReentrantLock()

function _region_fit(m::Mesh, ref::Union{Nothing,Mesh})
    key = objectid(m.triangles)
    rt = ref === nothing ? nothing : ref.triangles
    hit = lock(() -> get(_REGION_FITS, key, nothing), _REGION_FITS_LOCK)
    if hit !== nothing && hit.triangles.value === m.triangles && hit.vertices.value === m.vertices &&
       hit.patches.value === m.patches && hit.fitted_on_reference == (ref !== nothing) &&
       hit.reference.value === rt
        return hit.regions, hit.of
    end
    # With the reference facets, each triangle joins the region of its face separately. A
    # remeshed patch that spans two faces would join neither.
    mt = ref === nothing ? m : Mesh(m.vertices, m.triangles, [j:j for j in 1:ntriangles(m)])
    regions = fit_surfaces(mt; reference = ref)
    of = zeros(Int, ntriangles(mt))
    for (r, reg) in enumerate(regions), p in reg.patches
        of[mt.patches[p]] .= r
    end
    lock(_REGION_FITS_LOCK) do
        # The entries of collected meshes are removed here.
        filter!(kv -> kv.second.triangles.value !== nothing, _REGION_FITS)
        _REGION_FITS[key] = _RegionFit(WeakRef(m.triangles), WeakRef(m.vertices), WeakRef(m.patches),
                                       ref !== nothing, WeakRef(rt), regions, of)
    end
    return regions, of
end

# A radius is within its limit when it is not larger than the limit, up to the relative
# tolerance of a surface fit (`rtol` of `fit_surfaces`).
const _RADIUS_RTOL = 1e-3
_within(R, lim) = R <= lim * (1 + _RADIUS_RTOL)

# Checks whether a surface with the principal radii `R1 ≤ R2` scatters 1ω light. The
# surface scatters in one dimension when the smaller radius is within the cylinder limit,
# and in two when the larger radius is within the sphere limit.
_scatters(R1, R2, cx) = _within(R1, cx.cylinder_radius) || _within(R2, cx.sphere_radius)

# Returns the principal radii (smaller, larger) of a fitted surface, each at its largest
# over the vertices of `tri`.
_region_radii(s::SphereSurface, tri) = (s.radius, s.radius)
_region_radii(s::CylinderSurface, tri) = (s.radius, Inf)
_region_radii(s::Union{ConeSurface,TorusSurface}, tri) = _surface_radii(s, tri)

# Returns the largest angle (degrees) between the normal of the flat triangle `tri` and
# the normals of the fitted surface `s` at the triangle's vertices. The side that the
# triangle faces does not change the angle.
function _region_spread(s, tri)
    n = normalize(cross(tri[2] - tri[1], tri[3] - tri[1]))
    return maximum(p -> acosd(clamp(abs(dot(n, last(surface_point(s, p)))), 0.0, 1.0)), tri)
end

# How sub-triangle `i` of a component is judged for 1ω management: `:scatter` (a radius
# within its limit), `:reflect` (the specular check) or `:review` (a dimpled surface whose
# spacing is unknown or too fine), with the radii used and the normal spread. The
# radii are those of the component for a sphere, cylinder, or dimpled surface, and the
# largest over `tri` on a cone or torus. On a mesh without a surface they are the radii of
# the surface fitted to the face of the triangle, with no curvature and no spread on a
# plane. A triangle in no fitted region has the mesh estimate with a quarter added, which
# counts only if its residual is small and its facets are fine.
function _leaf_curvature(surface, kind, rc, half, mc, nl, i, tri, spread, cx)
    if kind === :flat
        return :reflect, Inf, Inf, spread
    elseif kind === :cylinder
        return (_within(rc, cx.cylinder_radius) ? :scatter : :reflect), rc, Inf, spread
    elseif kind === :sphere
        return (_within(rc, cx.sphere_radius) ? :scatter : :reflect), rc, rc, spread
    elseif kind === :dimpled
        _within(rc, cx.sphere_radius) || return :reflect, rc, rc, spread
        return ((isfinite(half) && half / rc >= 0.25) ? :scatter : :review), rc, rc, spread
    elseif kind === :cone || kind === :torus
        R1, R2 = _surface_radii(surface, tri)
        return (_scatters(R1, R2, cx) ? :scatter : :reflect), R1, R2, spread
    end
    k = (i - 1) ÷ nl + 1
    r = mc.region[k]
    if r != 0
        s = mc.regions[r].surface
        s === nothing && return :reflect, Inf, Inf, 0.0
        R1, R2 = _region_radii(s, tri)
        return (_scatters(R1, R2, cx) ? :scatter : :reflect), R1, R2, _region_spread(s, tri)
    end
    R1, R2, sp, res = mc[k]
    R1, R2 = 1.25 * R1, 1.25 * R2
    trusted = res <= _MESH_CURVATURE_RESIDUAL && sp <= _MESH_CURVATURE_SPREAD
    return ((trusted && _scatters(R1, R2, cx)) ? :scatter : :reflect), R1, R2, sp
end

# Limits on the fit residual and on the spread of the normals (degrees) below which a
# mesh estimate of the radii counts.
const _MESH_CURVATURE_RESIDUAL = 0.1
const _MESH_CURVATURE_SPREAD = 25.0

# Returns `_talis_curvature` of component `ci`, computed once per check and shared by the
# beams. For a mesh without a surface, that function reads every triangle normal, so a
# call per beam is costly on CAD hardware.
function _curvature_kind(t::Target, ci, cx)
    return lock(cx.curv_lock) do
        get!(cx.kinds, ci) do
            kind, rc, half = _talis_curvature(t, ci, cx.curvature)
            (kind, Float64(rc), Float64(half))
        end
    end
end

# Returns (kind, radius, dimple half-side), with kind :cylinder, :sphere, :dimpled, :flat,
# :unknown (radii from `_mesh_curvature`), or :cone or :torus (radii from `_surface_radii`).
function _talis_curvature(t::Target, ci, overrides)
    c = t.components[ci]
    if haskey(overrides, c.name) || haskey(overrides, c.part)
        v = haskey(overrides, c.name) ? overrides[c.name] : overrides[c.part]
        _sym(v) === :flat && return (:flat, Inf, NaN)
        kind = Symbol(v[1])
        kind in (:cylinder, :sphere, :dimpled) ||
            throw(ArgumentError("curvature kind must be :cylinder, :sphere, :dimpled or :flat"))
        return (kind, Float64(v[2]), length(v) >= 3 ? Float64(v[3]) : NaN)
    end
    c.surface isa SphereSurface && return (:sphere, c.surface.radius, NaN)
    c.surface isa CylinderSurface && return (:cylinder, c.surface.radius, NaN)
    c.surface isa DiskSurface && return (:flat, Inf, NaN)
    c.surface isa ConeSurface && return (:cone, NaN, NaN)
    c.surface isa TorusSurface && return (:torus, NaN, NaN)
    ns = [t.tri_normal[k] for k in eachindex(t.tri_area) if t.tri_comp[k] == ci && t.tri_area[k] > 0]
    all(n -> abs(dot(n, ns[1])) > 1 - 1e-9, ns) && return (:flat, Inf, NaN)
    return (:unknown, NaN, NaN)
end

# Returns the unit direction of the 1ω ray of the beamlet `(k, f3w, ô)` through the point
# `x`. The footprint square closes at the 1ω focus, which lies `f1` past the 3ω focus along
# `k` and is displaced along `ô` with the footprint center. Far from that focus, one ray
# passes through each point of the footprint, and that ray is directed at the focus. A
# prism footprint (`f1 = Inf`) has parallel rays along `k`.
function _omega1_ray(x, (k, fb, ô), cx)
    isfinite(cx.f1) || return k
    d = fb + cx.f1 * k + cx.c0 * (1 + cx.f1 / cx.L) * ô - x
    return normalize(dot(d, k) < 0 ? -d : d)
end

# Checks whether 1ω light traveling along the unit vector `d` reaches the hardware point
# `x`. The point is lit when no opaque triangle lies upstream of it on that ray. The
# triangles of its component count as well, so the far side of a solid is dark. The ray is
# the nominal one: the pointing and focus errors turn it by less than 0.2° at the 460 mm
# focal shift of NIF.
_omega1_lit(t::Target, x, d) = !any_hit(t.bvh, x - _ray_eps(t) * d, -d, Inf, nothing)

# Transverse signed distance (negative inside) from `x` to the union of the 1ω footprints
# of a beam, at nominal focus and as the minimum over focus offsets 0 and ±focus.
function _omega1_distance(x, bl, cx)
    dn, dw = Inf, Inf
    for (kb, fb, ô) in bl
        d0 = _omega1_square(x - fb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L)
        dn = min(dn, d0)
        dw = min(dw, d0)
        if cx.focus > 0
            dw = min(dw, _omega1_square(x - fb + cx.focus * kb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L),
                     _omega1_square(x - fb - cx.focus * kb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L))
        end
    end
    return dn, dw
end

# The Lipschitz constant of the 1ω footprint distance, 1 plus the taper of the center
# (c0/L) and half-side (h0/f1) of the footprint along the beam.
_omega1_lipschitz(c0, h0, f1, L) = 1 + hypot(c0 / L + h0 / f1, h0 / f1)

# Footprint square at axial position s = d·k from the 3ω focus. Its center is c0(1 + s/L)
# along ô, the chief ray from the lens center, and its half-side is h0|1 − s/f1|, from the
# cone to the 1ω focus.
function _omega1_square(d, k, ô, c0, h0, f1, L)
    s = dot(d, k)
    c = c0 * (1 + s / L)
    h = h0 * abs(1 - s / f1)
    p = dot(d, ô) - c
    q = dot(d, cross(k, ô))
    ox, oy = abs(p) - h, abs(q) - h
    return (ox > 0 || oy > 0) ? hypot(max(ox, 0.0), max(oy, 0.0)) : max(ox, oy)
end

# Returns `_omega1_square` with its witness:
# - distance;
# - axial station s;
# - offset (Δp, Δq) along ô and k × ô from the point to the closest point on the square
#   boundary;
# - mask of the square sides that contain that point.
#
# The mask bits are 0x01 for the side toward the 3ω axis (−ô), 0x02 for the far side
# (+ô), 0x04 for −k × ô, and 0x08 for +k × ô. A corner sets two bits, as does a point
# inside the square on a diagonal.
function _omega1_witness(d, k, ô, c0, h0, f1, L)
    s = dot(d, k)
    c = c0 * (1 + s / L)
    h = h0 * abs(1 - s / f1)
    p = dot(d, ô) - c
    q = dot(d, cross(k, ô))
    ox, oy = abs(p) - h, abs(q) - h
    bp = p >= 0 ? 0x02 : 0x01
    bq = q >= 0 ? 0x08 : 0x04
    if ox > 0 || oy > 0
        dist = hypot(max(ox, 0.0), max(oy, 0.0))
        mask = (ox >= 0 ? bp : 0x00) | (oy >= 0 ? bq : 0x00)
        return dist, s, clamp(p, -h, h) - p, clamp(q, -h, h) - q, mask
    end
    mask = (ox >= oy ? bp : 0x00) | (oy >= ox ? bq : 0x00)
    return ox >= oy ? (ox, s, copysign(h, p) - p, 0.0, mask) : (oy, s, 0.0, copysign(h, q) - q, mask)
end

"""
    Omega1Approach

The closest approach of the 1ω footprint of a beam to a hardware point, as
[`omega1_closest_approach`](@ref) returns it: the geometry behind one number of the 1ω
rules of [`talis_check`](@ref).

- `beam`, `component` — the beam name and the part or component of the hardware point
- `beamlet_index`, `beamlet` — the beamlet whose footprint is closest, as its number
  among the beamlets of the beam and as `(k, f3w, ô)`: its direction, its nominal 3ω
  best focus and the direction in which its footprint is displaced
- `focus_shift` — the displacement (mm along `k`) of the focal plane, out of 0 and
  `±focus`, at which the footprint is closest
- `x_hw` — the hardware point
- `x_beam` — the closest point of the boundary of the footprint square, in the plane
  through `x_hw` orthogonal to `k` (the rules measure in that plane)
- `s_star` — the axial station of that plane, in mm past the shifted 3ω focus
- `face_mask` — the sides of the square pyramid that hold `x_beam`: bit `0x01` for the
  side toward the 3ω axis, `0x02` for the far side (`+ô`), `0x04` for the side along
  `-k × ô` and `0x08` for the side along `+k × ô`. A corner sets two bits.
- `distance` — the signed transverse distance from `x_hw` to `x_beam` (mm, negative
  inside the footprint) at `focus_shift`
- `nominal` — the same distance from the footprint of that beamlet with the focal
  plane at its nominal position
- `worst` — `distance` less the transverse errors and rule tolerance of `budget`
- `required`, `margin` — the required clearance and `worst - required`
- `budget` — the terms between `nominal` and `margin`, each in mm: `pointing`,
  `target_offset`, `hardware_tolerance`, `rotation_tol` (the rule tolerance at `x_hw`),
  `focus_delta` (`nominal - distance`) and `required`, so that
  `margin = nominal - pointing - target_offset - hardware_tolerance - rotation_tol -
  focus_delta - required`
- `contour` — the footprint as `(; c0, h0, focal_shift, lens_distance)` (see
  [`omega1_contour`](@ref)), from which the square at any station follows
"""
struct Omega1Approach
    beam::String
    component::Symbol
    beamlet_index::Int
    beamlet::NTuple{3,Vec3}
    focus_shift::Float64
    x_hw::Vec3
    x_beam::Vec3
    s_star::Float64
    face_mask::UInt8
    distance::Float64
    nominal::Float64
    worst::Float64
    required::Float64
    margin::Float64
    budget::@NamedTuple{pointing::Float64, target_offset::Float64, hardware_tolerance::Float64,
                        rotation_tol::Float64, focus_delta::Float64, required::Float64}
    contour::@NamedTuple{c0::Float64, h0::Float64, focal_shift::Float64, lens_distance::Float64}
end

# The settings of the 1ω clearance that `omega1_closest_approach` shares with
# `talis_check`.
function _omega1_setup(tolerance, pivot, pointing, target_offset, hardware_tolerance, focus,
                       omega1_edge, omega1_size, omega1_focus, lens_distance)
    o = omega1_contour(; edge = omega1_edge, size = omega1_size, focus = omega1_focus)
    L = Float64(lens_distance)
    return (; tol = _talis_tol(tolerance, pivot), pointing = Float64(pointing),
            target_offset = Float64(target_offset), hardware_tolerance = Float64(hardware_tolerance),
            R = pointing + target_offset + hardware_tolerance, focus = Float64(focus),
            o.c0, o.h0, f1 = o.focal_shift, L, lip1 = _omega1_lipschitz(o.c0, o.h0, o.focal_shift, L))
end

function _omega1_named_beam(beams, id)
    i = id isa Integer ? Int(id) : findfirst(b -> b.name == String(id), beams)
    (i === nothing || !checkbounds(Bool, beams, i)) && throw(ArgumentError("no beam $(repr(id))"))
    return _value_beam(beams[i])
end

function _omega1_named_beamlets(b::Beam, offsets)
    bl = _omega1_beamlets(b, offsets, _is_nif(b) ? _nif_beam_table() : nothing)
    bl === nothing &&
        throw(ArgumentError("beam $(b.name) has no 1ω footprint (no NIF quad name or `offsets` entry)"))
    return bl
end

# The approach at the hardware point `x`, over the beamlets `bl` and the focus offsets.
function _omega1_approach(b::Beam, bl, component::Symbol, x::Vec3, cx, required::Float64)
    best, jb, δb = (Inf, 0.0, 0.0, 0.0, 0x00), 0, 0.0
    for (j, (kb, fb, ô)) in enumerate(bl), δ in (cx.focus > 0 ? (0.0, -cx.focus, cx.focus) : (0.0,))
        w = _omega1_witness(x - fb - δ * kb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L)
        w[1] < best[1] && ((best, jb, δb) = (w, j, δ))
    end
    kb, fb, ô = bl[jb]
    dist, s, Δp, Δq, mask = best
    nominal = _omega1_square(x - fb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L)
    rot = cx.tol(x, Vec3(b.aim))
    worst = dist - cx.R - rot
    budget = (; cx.pointing, cx.target_offset, cx.hardware_tolerance, rotation_tol = rot,
              focus_delta = nominal - dist, required)
    return Omega1Approach(b.name, component, jb, (kb, fb, ô), δb, x, x + Δp * ô + Δq * cross(kb, ô), s,
                          mask, dist, nominal, worst, required, worst - required, budget,
                          (; cx.c0, cx.h0, focal_shift = cx.f1, lens_distance = cx.L))
end

"""
    omega1_closest_approach(target, beams, beam => part; tolerance = 0.5, pivot = :tcc,
                            pointing = 0.05, target_offset = 0.025, hardware_tolerance = 0.0,
                            focus = 1.0, omega1_margin = 0.2, omega1_edge = 4.45,
                            omega1_size = nothing, omega1_focus = nothing,
                            lens_distance = NIF_LENS_DISTANCE, offsets = nothing,
                            resolution = 1e-4, rtol = 0.01) -> Omega1Approach
    omega1_closest_approach(target, beams, beam => point; ...)
    omega1_closest_approach(target, beams, row::TaLISRow; ...)
    omega1_closest_approach(target, beams, report::TaLISReport, row; offsets = nothing)

The closest approach of the 1ω footprint of a beam to hardware, with its witness geometry
(see [`Omega1Approach`](@ref)). `beam` is a beam name or an index into `beams`. The
keywords and footprint match the 1ω clearance in [`talis_check`](@ref).

With a part or component name, the hardware point is the point of the part with the
smallest worst-case clearance, found by the branch and bound of `talis_check` to the same
`resolution` and `rtol`. With a point (three coordinates, mm), the approach is evaluated
at that point, and its `component` is `:point`. With a `:clearance_1w`, `:management_1w`
or `:diagnostic_1w` row of a report, the hardware point is the `point` of the row. The
form that takes the report uses the settings of that report; `offsets` is not among them
and is passed again.

The approach is exact at its hardware point: `distance` is the transverse distance
between `x_hw` and `x_beam`. The `worst` and `nominal` of a row are lower bounds of minima
over the component, so the `worst` of the approach at the point of a row lies at or above
the `worst` of the row and within its accuracy of it, and its `nominal` (one beamlet, at
one point) lies at or above the `nominal` of the row.
"""
function omega1_closest_approach(t::Target, beams::AbstractVector{<:Beam}, pair::Pair;
                                 tolerance = 0.5, pivot = :tcc, pointing = 0.05, target_offset = 0.025,
                                 hardware_tolerance = 0.0, focus = 1.0, omega1_margin = 0.2,
                                 omega1_edge = 4.45, omega1_size = nothing, omega1_focus = nothing,
                                 lens_distance = NIF_LENS_DISTANCE, offsets = nothing,
                                 resolution = 1e-4, rtol = 0.01, required = nothing)
    cx = _omega1_setup(tolerance, pivot, pointing, target_offset, hardware_tolerance, focus,
                       omega1_edge, omega1_size, omega1_focus, lens_distance)
    b = _omega1_named_beam(beams, first(pair))
    bl = _omega1_named_beamlets(b, offsets)
    req = Float64(required === nothing ? omega1_margin : required)
    what = last(pair)
    what isa Union{Symbol,AbstractString} ||
        return _omega1_approach(b, bl, :point, Vec3(what...), cx, req)
    name = Symbol(what)
    tris = NTuple{3,Vec3}[]
    for ci in part_pieces(t, name)
        append!(tris, _talis_samples(t, ci, 0).tris)
    end
    isempty(tris) && throw(ArgumentError("part $(repr(name)) has no triangles"))
    aim = Vec3(b.aim)
    fw = x -> _omega1_distance(x, bl, cx)[2] - cx.R - cx.tol(x, aim)
    _, x = _lipschitz_minimum(fw, tris, cx.lip1 + cx.tol.tanα,
                              (Float64(resolution), Float64(rtol), req), aim)
    return _omega1_approach(b, bl, name, x, cx, req)
end

function omega1_closest_approach(t::Target, beams::AbstractVector{<:Beam}, row::TaLISRow; kw...)
    row.rule in (:clearance_1w, :management_1w, :diagnostic_1w) ||
        throw(ArgumentError("rule $(repr(row.rule)) is not a 1ω rule"))
    b = _omega1_named_beam(beams, row.beam)
    a = row.rule === :diagnostic_1w ?
        omega1_closest_approach(t, beams, b.name => row.point; kw..., required = row.required) :
        omega1_closest_approach(t, beams, b.name => row.point; kw...)
    return Omega1Approach(a.beam, row.component, a.beamlet_index, a.beamlet, a.focus_shift, a.x_hw,
                          a.x_beam, a.s_star, a.face_mask, a.distance, a.nominal, a.worst, a.required,
                          a.margin, a.budget, a.contour)
end

function omega1_closest_approach(t::Target, beams::AbstractVector{<:Beam}, r::TaLISReport, row::TaLISRow;
                                 offsets = nothing)
    s = r.settings
    return omega1_closest_approach(t, beams, row; s.tolerance,
                                   pivot = s.pivot === :point ? s.pivot_point : s.pivot, s.pointing,
                                   s.target_offset, s.hardware_tolerance, s.focus, s.omega1_margin,
                                   s.omega1_edge, s.omega1_size, s.omega1_focus, s.lens_distance,
                                   offsets)
end

"""
    Omega1Disposition

The disposition of hardware toward the 1ω light of a set of beams, per mesh triangle of
the target, as [`omega1_disposition`](@ref) returns it. Each vector has one entry per
triangle of the target (`target.tri_comp` gives its component).

- `status` — `:unchecked` (a triangle outside the checked components), or, from least to
  most severe:
  - `:clear` — the worst-case clearance exceeds the required one by more than the tight
    threshold
  - `:tight` — clears, by the tight threshold or less
  - `:shadowed` — inside the worst-case footprint, where surfaces upstream block the 1ω
    light
  - `:curved_safe` — inside the worst-case footprint, and scatters 1ω by its curvature
  - `:specular_clear` — inside the footprint, flat or gently curved, and its specular
    reflection stays the required angle from every open port
  - `:review` — inside the footprint, with a reflection toward a port from a flat or
    gently curved face of a mesh without a declared surface, or a dimpled surface without
    a valid spacing
  - `:fail` — inside the footprint with a reflection within the required angle of an open
    port, or a diagnostic component closer to the 1ω light than its rule allows
- `margin` — the smallest worst-case clearance margin (mm) over the beams, sampled at the
  vertices of the triangle and the centroids of its sub-triangles; `Inf` beyond
  `margin_range`
- `beam`, `beamlet` — the beam (index into the beams) and its beamlet with that margin; 0
  where the margin is `Inf`
- `R1`, `R2` — the unsigned principal radii (mm) on which a lit triangle in the footprint
  was judged (`Inf` for none); `NaN` for every other triangle
- `port`, `port_angle` — for a triangle judged on reflection, the open port (index into
  `ports`) nearest its reflection and the worst-case angle to it (degrees, less the
  normal spread and twice the rule tolerance, and never below zero); 0 and `NaN` otherwise

A sub-triangle is lit when no surface lies upstream of its centroid on the 1ω ray through
it, as in the `:management_1w` rule of [`talis_check`](@ref). The directions to the open
ports are in `ports`, and the thresholds and error set used in `settings`.
"""
struct Omega1Disposition
    status::Vector{Symbol}
    margin::Vector{Float64}
    beam::Vector{Int}
    beamlet::Vector{Int}
    R1::Vector{Float64}
    R2::Vector{Float64}
    port::Vector{Int}
    port_angle::Vector{Float64}
    ports::Vector{Vec3}
    settings::NamedTuple
end

const _DISPOSITION_RANK = (clear = 0, tight = 1, shadowed = 2, curved_safe = 3, specular_clear = 4, review = 5,
                           fail = 6)

function Base.show(io::IO, d::Omega1Disposition)
    print(io, "Omega1Disposition(", count(!=(:unchecked), d.status), " triangles checked")
    for st in (:fail, :review, :specular_clear, :curved_safe, :shadowed, :tight)
        n = count(==(st), d.status)
        n > 0 && print(io, ", ", n, " ", st)
    end
    print(io, ")")
end

"""
    omega1_disposition(target, beams; components = all surfaces, diagnostics = (),
                       tight_threshold = 1.0, margin_range = 5.0,
                       tolerance = 0.5, pivot = :tcc, pointing = 0.05, target_offset = 0.025,
                       hardware_tolerance = 0.0, focus = 1.0, omega1_margin = 0.2,
                       omega1_edge = 4.45, omega1_size = nothing, omega1_focus = nothing,
                       lens_distance = NIF_LENS_DISTANCE, offsets = nothing, open_ports = :nif,
                       reflection_angle = 20.0, cylinder_radius = 2.0, sphere_radius = 5.0,
                       curvature = Dict(), references = Dict(), level = 2,
                       resolution = 1e-4) -> Omega1Disposition

The 1ω rules of [`talis_check`](@ref) as a field over the hardware: for every mesh
triangle of `components` (parts or components; all surfaces by default), how it stands
toward the 1ω footprints of all `beams` together (see [`Omega1Disposition`](@ref)). The
footprint, error set, curvature limits, surface fits of CAD meshes, and reflection check,
with their keywords, are the same as in `talis_check`, whose `:clearance_1w` and
`:management_1w` rows give the same verdicts per beam and component. `diagnostics` names the components under
the diagnostic rule (10 mm from 1ω light at TCC, growing to 25 mm at 1 m), which fail
where they are closer.

Whether a triangle clears, is tight (within `tight_threshold` mm of the required
clearance) or lies in the footprint is decided on the whole triangle by the bound of
`talis_check`, to `resolution`. A triangle in the footprint takes the most severe
verdict of its lit sub-triangles over the beams (`4^level` sub-triangles per triangle),
and it is `:shadowed` when none of them is lit. `margin` is sampled and is
followed up to `margin_range` mm. The cost grows with the number of sub-triangles in the
footprints; `level = 0` suits CAD meshes whose facets are already fine.
"""
function omega1_disposition(t::Target, beams::AbstractVector{<:Beam}; components = nothing, diagnostics = (),
                            tight_threshold = 1.0, margin_range = 5.0,
                            tolerance = 0.5, pivot = :tcc, pointing = 0.05, target_offset = 0.025,
                            hardware_tolerance = 0.0, focus = 1.0, omega1_margin = 0.2,
                            omega1_edge = 4.45, omega1_size = nothing, omega1_focus = nothing,
                            lens_distance = NIF_LENS_DISTANCE, offsets = nothing, open_ports = :nif,
                            reflection_angle = 20.0, cylinder_radius = 2.0, sphere_radius = 5.0,
                            curvature = Dict{Symbol,Any}(), references = Dict{Symbol,Mesh}(),
                            level::Integer = 2, resolution = 1e-4)
    resolution > 0 || throw(ArgumentError("resolution must be > 0"))
    (tight_threshold >= 0 && margin_range >= tight_threshold) ||
        throw(ArgumentError("need 0 ≤ tight_threshold ≤ margin_range"))
    curvature, references = _symbol_keys(curvature), _symbol_keys(references)
    vb = [_value_beam(b) for b in beams]
    table = any(_is_nif, vb) ? _nif_beam_table() : nothing
    bls = [_omega1_beamlets(b, offsets, table) for b in vb]
    pieces(names) = Int[ci for n in names for ci in part_pieces(t, Symbol(n))]
    dg = pieces(diagnostics)
    cis = components === nothing ?
          Int[ci for (ci, c) in enumerate(t.components) if c.kind === :surface] : pieces(components)
    cis = unique(vcat(cis, dg))
    geo = Dict(ci => _talis_samples(t, ci, level) for ci in cis)
    tri_of = Dict(ci => [k for k in eachindex(t.tri_area) if t.tri_comp[k] == ci && t.tri_area[k] > 0] for ci in cis)
    ports = _talis_open_ports(open_ports, vb)
    cx = merge(_omega1_setup(tolerance, pivot, pointing, target_offset, hardware_tolerance, focus,
                             omega1_edge, omega1_size, omega1_focus, lens_distance),
               (; geo, ports, tolerance = Float64(tolerance), omega1_margin = Float64(omega1_margin),
                reflection_angle = Float64(reflection_angle), cylinder_radius = Float64(cylinder_radius),
                sphere_radius = Float64(sphere_radius), curvature, references,
                curv = Dict{Int,_LazyCurvature}(), curv_lock = ReentrantLock(),
                curv_locks = Dict{Int,ReentrantLock}(), kinds = Dict{Int,Tuple{Symbol,Float64,Float64}}(),
                ε = Float64(resolution), tight = Float64(tight_threshold), range = Float64(margin_range),
                diagnostics = Set(dg), tri_of))
    nt = length(t.tri_area)
    d = Omega1Disposition(fill(:unchecked, nt), fill(Inf, nt), zeros(Int, nt), zeros(Int, nt),
                          fill(NaN, nt), fill(NaN, nt), zeros(Int, nt), fill(NaN, nt), ports,
                          (; tolerance = Float64(tolerance), pivot = cx.tol.pivot, pivot_point = cx.tol.point,
                           pointing = Float64(pointing), target_offset = Float64(target_offset),
                           hardware_tolerance = Float64(hardware_tolerance), focus = Float64(focus),
                           omega1_margin = Float64(omega1_margin), omega1_edge = Float64(omega1_edge),
                           omega1_size = 2 * cx.h0, omega1_focus = cx.f1, lens_distance = cx.L,
                           reflection_angle = Float64(reflection_angle),
                           cylinder_radius = Float64(cylinder_radius), sphere_radius = Float64(sphere_radius),
                           tight_threshold = Float64(tight_threshold), margin_range = Float64(margin_range),
                           level = Int(level), resolution = Float64(resolution)))
    for ci in cis
        d.status[tri_of[ci]] .= :clear
    end
    found = [Tuple{Int,Symbol,Float64,Int,Float64,Float64,Int,Float64}[] for _ in vb]
    _disposition_beams!(found, t, vb, bls, cis, cx)
    for (bi, fs) in enumerate(found), (k, st, m, jb, R1, R2, pj, α) in fs
        if m < d.margin[k]
            d.margin[k], d.beam[k], d.beamlet[k] = m, bi, jb
        end
        r0, r1 = _DISPOSITION_RANK[d.status[k]], _DISPOSITION_RANK[st]
        if r1 > r0 || (r1 == r0 && pj != 0 && !(α >= d.port_angle[k]))
            d.status[k] = st
            d.R1[k], d.R2[k] = R1, R2
            d.port[k], d.port_angle[k] = pj, pj == 0 ? NaN : α
        end
    end
    return d
end

# Runs the disposition of each beam with 1ω beamlets in a separate task (see `_talis_beams!`).
function _disposition_beams!(found, t::Target, vb, bls, cis, cx)
    @sync for bi in eachindex(vb)
        bls[bi] === nothing && continue
        Threads.@spawn _disposition_beam!(found[bi], t, vb[bi], bls[bi], cis, cx)
    end
    return found
end

# The triangles that one beam brings within `margin_range` of its 1ω footprint, each as
# (triangle, status, margin, beamlet, R1, R2, port, port angle).
function _disposition_beam!(out, t::Target, b::Beam, bl, cis, cx)
    aim = Vec3(b.aim)
    lip = cx.lip1 + cx.tol.tanα
    fw = x -> _omega1_distance(x, bl, cx)[2] - cx.R - cx.tol(x, aim)
    lit = falses(length(bl))
    for ci in cis
        g = cx.geo[ci]
        isempty(g.tris) && continue
        c = t.components[ci]
        diag = ci in cx.diagnostics
        # the requirement of a diagnostic grows with the distance from TCC
        req = diag ? (x -> 10 + 0.015 * norm(x)) : (x -> cx.omega1_margin)
        f = x -> fw(x) - req(x)
        lf = lip + (diag ? 0.015 : 0.0)
        nl = length(g.leaves) ÷ length(g.tris)
        kind, rc, half = diag ? (:flat, Inf, NaN) : _curvature_kind(t, ci, cx)
        mc = nothing
        for (j, tri) in enumerate(g.tris)
            m0 = (tri[1] + tri[2] + tri[3]) / 3
            ρ = maximum(x -> norm(x - m0), tri)
            f(m0) - lf * ρ > cx.range && continue
            m = min(f(tri[1]), f(tri[2]), f(tri[3]))
            ls = (j-1)*nl+1:j*nl
            for i in ls
                m = min(m, f(g.leaves[i][4]))
            end
            m > cx.range && !_talis_reaches(f, tri, lf, cx.tight, cx.ε) && continue
            k = cx.tri_of[ci][j]
            jb = _nearest_beamlet(m0, bl, cx)
            if !_talis_reaches(f, tri, lf, 0.0, cx.ε)
                st = _talis_reaches(f, tri, lf, cx.tight, cx.ε) ? :tight : :clear
                push!(out, (k, st, max(m, 0.0), jb, NaN, NaN, 0, NaN))
                continue
            end
            if diag
                push!(out, (k, :fail, min(m, 0.0), jb, NaN, NaN, 0, NaN))
                continue
            end
            kind === :unknown && mc === nothing && (mc = _component_curvature(t, ci, cx))
            st, R1, R2, pj, α = :clear, NaN, NaN, 0, NaN
            dark = false
            for i in ls
                leaf = g.leaves[i]
                lt = (leaf[1], leaf[2], leaf[3])
                _talis_reaches(f, lt, lf, 0.0, cx.ε) || continue
                # As in the management check, a sub-triangle is judged on the beamlets that
                # light its centroid.
                for j in eachindex(bl)
                    lit[j] = _omega1_lit(t, leaf[4], _omega1_ray(leaf[4], bl[j], cx))
                end
                if !any(lit)
                    dark = true
                    continue
                end
                class, r1, r2, spread = _leaf_curvature(c.surface, kind, rc, half, mc, nl, i, lt, g.spreads[i], cx)
                s1, p1, α1 = class === :scatter ? :curved_safe : :review, 0, NaN
                if class === :reflect
                    n = g.normals[i]
                    α1 = Inf
                    for (j, (kb, _, _)) in enumerate(bl)
                        lit[j] || continue
                        r = kb - 2 * dot(kb, n) * n
                        raw, pp = findmin(p -> acosd(clamp(dot(r, p), -1.0, 1.0)), cx.ports)
                        raw - 2 * spread < α1 && ((α1, p1) = (raw - 2 * spread, pp))
                    end
                    α1 = max(α1 - 2 * cx.tolerance, 0.0)
                    s1 = α1 > cx.reflection_angle ? :specular_clear : kind === :unknown ? :review : :fail
                end
                a, a1 = _DISPOSITION_RANK[st], _DISPOSITION_RANK[s1]
                if a1 > a || (a1 == a && p1 != 0 && !(α1 >= α))
                    st, R1, R2, pj, α = s1, r1, r2, p1, α1
                end
            end
            # The bound may reach a triangle when it reaches none of the sub-triangles.
            st === :clear && (st = dark ? :shadowed : :tight)
            push!(out, (k, st, min(m, st === :tight ? cx.tight : 0.0), jb, R1, R2, pj, α))
        end
    end
    return out
end

# The beamlet of `bl` whose worst-case 1ω footprint is nearest the point `x`.
function _nearest_beamlet(x, bl, cx)
    best, jb = Inf, 0
    for (j, (kb, fb, ô)) in enumerate(bl), δ in (cx.focus > 0 ? (0.0, -cx.focus, cx.focus) : (0.0,))
        v = _omega1_square(x - fb - δ * kb, kb, ô, cx.c0, cx.h0, cx.f1, cx.L)
        v < best && ((best, jb) = (v, j))
    end
    return jb
end

function _talis_open_ports(spec, beams)
    s = _sym(spec)
    s === :nif && return [port_vector(θ, φ) for (_, θ, φ) in NIF_PORTS]
    s === :beams && return unique([_is_nif(b) ? _nif_quad_port(b.quad) : b.port for b in beams])
    s isa Symbol && throw(ArgumentError("open_ports must be :nif, :beams, or a list of ports"))
    return [x isa Beam ? x.port : normalize(Vec3(x...)) for x in s]
end

# TAS stay-in zone (NIF beams), as the extent of each component above the lowest
# upper-beam aim point and below the highest lower-beam aim point.
function _talis_stay_in(t::Target, beams, surf, limit, htol)
    rows = TaLISRow[]
    nif = [b for b in beams if _is_nif(b)]
    isempty(nif) && return rows
    for (grp, sgn) in (("upper beams", 1), ("lower beams", -1))
        bs = [b for b in nif if sgn * b.port[3] > 0]
        isempty(bs) && continue
        zref = sgn > 0 ? minimum(b.aim[3] for b in bs) : maximum(b.aim[3] for b in bs)
        for (name, cis) in surf
            ks = [k for k in eachindex(t.tri_area) if t.tri_comp[k] in cis]
            isempty(ks) && continue
            pts = [v for k in ks for v in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])]
            e, i = findmax(sgn * (p[3] - zref) for p in pts)
            m = limit - (e + htol)
            push!(rows, TaLISRow(grp, :tas_stay_in, name, m >= 0 ? :pass : :fail, m,
                                 :mm, e + htol, e, limit, pts[i],
                                 m >= 0 ? "" : "extends outside the TAS stay-in zone and may require a different alignment sequence or beam selection"))
        end
    end
    return rows
end

# Mesh triangles, sub-triangles (a, b, c, centroid) and their normals (exact on sphere,
# cylinder, cone and torus surfaces) of a component. `spreads` contains, per sub-triangle of
# a curved surface, the largest angle (degrees) between the surface normal at its centroid
# and at its vertices, which bounds the normals of the surface over it; it is 0 on a flat
# mesh.
function _talis_samples(t::Target, ci, level)
    c = t.components[ci]
    curved = c.surface isa Union{SphereSurface,CylinderSurface,ConeSurface,TorusSurface}
    tris, leaves, normals, buf = NTuple{3,Vec3}[], NTuple{4,Vec3}[], Vec3[], Vec3[]
    spreads = Float64[]
    for k in eachindex(t.tri_area)
        (t.tri_comp[k] == ci && t.tri_area[k] > 0) || continue
        v0, e1, e2 = t.tri_v0[k], t.tri_e1[k], t.tri_e2[k]
        push!(tris, (v0, v0 + e1, v0 + e2))
        empty!(buf)
        _subtri_vertices!(buf, v0, v0 + e1, v0 + e2, level)
        for j in 1:3:length(buf)
            a, bb, d = buf[j], buf[j+1], buf[j+2]
            m = (a + bb + d) / 3
            push!(leaves, (a, bb, d, m))
            if curved
                n = last(surface_point(c.surface, m))
                push!(normals, n)
                push!(spreads, maximum(x -> acosd(clamp(dot(n, last(surface_point(c.surface, x))), -1.0, 1.0)),
                                       (a, bb, d)))
            else
                push!(normals, t.tri_normal[k])
                push!(spreads, 0.0)
            end
        end
    end
    return (; tris, leaves, normals, spreads)
end

# The mesh triangles of the components `cis`.
_talis_tris(cx, cis) = length(cis) == 1 ? cx.geo[only(cis)].tris :
                       reduce(vcat, (cx.geo[ci].tris for ci in cis))

# Whether `f` (Lipschitz constant `lip`) is ≤ `thr` somewhere on the simplex `s`. A
# simplex still undecided at lip·ρ ≤ `ε` counts as reached (conservative).
function _talis_reaches(f::F, s, lip, thr, ε)::Bool where {F}
    m = sum(s) / length(s)
    fm = f(m)
    fm <= thr && return true
    ρ = maximum(x -> norm(x - m), s)
    fm - lip * ρ > thr && return false
    lip * ρ <= ε && return true
    # A loop, since a closure over the recursive call is not inferred and allocates at
    # every level.
    for c in _simplex_split(s)
        _talis_reaches(f, c, lip, thr, ε) && return true
    end
    return false
end

# Merges the samples of several components, such as the pieces of a part, into a single
# sample set.
_merge_samples(gs) = (; tris = reduce(vcat, (g.tris for g in gs)),
                      leaves = reduce(vcat, (g.leaves for g in gs)),
                      normals = reduce(vcat, (g.normals for g in gs)),
                      spreads = reduce(vcat, (g.spreads for g in gs)))

# The free edges (one opaque triangle) of the given components, as segments; vertices
# are merged by position across components.
function _free_edges(t::Target, comps)
    q = 1e-7 * max(t.scale, 1.0)
    key(v) = (round(Int, v[1] / q), round(Int, v[2] / q), round(Int, v[3] / q))
    seen = Dict{NTuple{6,Int},Tuple{Int,Int,Vec3,Vec3}}()
    for k in eachindex(t.tri_area)
        (t.tri_opaque[k] && t.tri_area[k] > 0) || continue
        vs = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
        for (i, j) in ((1, 2), (2, 3), (3, 1))
            a, b = key(vs[i]), key(vs[j])
            e = a < b ? (a..., b...) : (b..., a...)
            n, ci, va, vb = get(seen, e, (0, Int(t.tri_comp[k]), vs[i], vs[j]))
            seen[e] = (n + 1, ci, va, vb)
        end
    end
    segs = Dict(ci => NTuple{2,Vec3}[] for ci in comps)
    for (n, ci, a, b) in values(seen)
        (n == 1 && haskey(segs, ci)) || continue
        push!(segs[ci], (a, b))
    end
    return segs
end

const _TALIS_RULE_ORDER = (:capture_3w, :incidence_3w, :clearance_3w, :clearance_1w,
                           :management_1w, :diagnostic_1w, :tas_stay_in)

"""
    talis_requirement(rule, settings) -> String

Human-readable requirement of a `talis_check` rule (`:capture_3w`, `:incidence_3w`,
`:clearance_3w`, `:clearance_1w`, `:management_1w`, `:diagnostic_1w`, `:tas_stay_in`)
under the thresholds in `settings` (a `TaLISReport`'s `settings`).
"""
function talis_requirement(rule, s)
    rule = _sym(rule)
    rule === :capture_3w &&
        return @sprintf("%g%% contour ≥ %g mm inside the substrate edge", 100s.capture_contour,
                        s.capture_margin)
    rule === :incidence_3w && return @sprintf("beam-axis incidence < %g° to the surface normal", s.max_incidence)
    rule === :clearance_3w &&
        return @sprintf("%g%% contour > %g mm from the component", 100s.clearance_contour,
                        s.clearance_margin)
    rule === :clearance_1w &&
        return @sprintf("1ω 10%% footprint (%g mm off the 3ω axis) > %g mm from the component",
                        s.omega1_edge, s.omega1_margin)
    rule === :management_1w &&
        return @sprintf("cylinder radius ≤ %g mm, sphere radius ≤ %g mm, or specular 1ω reflection > %g° from open ports",
                        s.cylinder_radius, s.sphere_radius, s.reflection_angle)
    rule === :diagnostic_1w && return "diagnostics ≥ 10 mm at TCC to 25 mm at 1 m from 1ω light"
    rule === :tas_stay_in && return @sprintf("hardware ≤ %g mm beyond extreme aim points", s.stay_in)
    return string(rule)
end

_talis_rank(x::TaLISRow) = x.status === :fail ? 0 : x.status === :review ? 1 : 2

"""
    violations(report::TaLISReport; status = (:fail, :review)) -> Vector{TaLISRow}

Rows of a TaLIS report whose status is in `status`, sorted with failures first and then
by margin. `:management_1w` rows with equal margins are sorted by the share of the 1ω
light that they reflect toward an open port, largest first
(`Omega1Reflection.reflected_fraction`).
"""
function violations(r::TaLISReport; status = (:fail, :review))
    share = Dict((x.beam, x.component) => x.reflected_fraction for x in r.reflections)
    reflected(x) = x.rule === :management_1w ? get(share, (x.beam, x.component), 0.0) : 0.0
    st = _sym(status)
    return sort(filter(x -> x.status in st, r.rows); by = x -> (_talis_rank(x), x.margin, -reflected(x)))
end

function Base.show(io::IO, ::MIME"text/plain", r::TaLISReport)
    s = r.settings
    nb = length(unique(x.beam for x in r.rows if x.rule !== :tas_stay_in))
    println(io, "TaLISReport: ", nb, " beams, ", length(r.rows), " checks against ", TALIS_SOURCE)
    @printf(io, "  rule tolerance %.3g° applied as a lateral allowance r·tan(%.3g°), %s\n",
            s.tolerance, s.tolerance, s.pivot_text)
    println(io, "    (component rotated off nominal by insertion or assembly; the 70° incidence limit excluded)")
    @printf(io, "  error set (added linearly): transverse %.3g mm (pointing %.3g + target %.3g + hardware %.3g), focus ±%.3g mm, SSD %.3g mm\n",
            s.transverse, s.pointing, s.target_offset, s.hardware_tolerance, s.focus, s.ssd)
    println(io, "  rule           requirement                                           pass review fail   worst margin  beam / component")
    for rule in _TALIS_RULE_ORDER
        rs = [x for x in r.rows if x.rule === rule]
        isempty(rs) && continue
        w = rs[argmin([x.margin for x in rs])]
        @printf(io, "  %-14s %-53s %4d %6d %4d  %+9.3f %-3s  %s / %s\n", rule,
                talis_requirement(rule, s), count(x -> x.status === :pass, rs),
                count(x -> x.status === :review, rs), count(x -> x.status === :fail, rs),
                w.margin, w.unit, w.beam, w.component)
    end
    bad = violations(r)
    if !isempty(bad)
        println(io, "  fail and review rows, worst first:")
        for x in first(bad, 20)
            @printf(io, "    %-6s %-12s %-14s %-14s %+9.3f %-3s at (%.3f, %.3f, %.3f)  %s\n", x.status,
                    x.beam, x.rule, x.component, x.margin, x.unit, x.point..., x.note)
        end
        length(bad) > 20 && println(io, "    … and ", length(bad) - 20, " more (see `violations`)")
    end
    for n in r.notes
        println(io, "  not evaluated: ", n)
    end
    println(io, "  out of scope (see TALIS_OUT_OF_SCOPE): positioner clearance, targets to TAS, ",
            "TAS withdrawal envelope, diagnostics to shroud, ARC footprints, blow-by assessment")
end

"""
    write_talis_csv(path, report)

Write every row of a TaLIS report as CSV, with margins in the `unit` of each row. A
header of `#` comment lines makes the file stand alone. The header contains the source of
the rules, every setting in `settings`, the requirement of each rule, the checks not
evaluated (`notes`) and the requirements out of scope (`TALIS_OUT_OF_SCOPE`). The settings
include the thresholds, error set, rule tolerance and pivot, resolution, and the capture,
LEH, and diagnostic components. CSV readers skip the header with a comment
option, e.g. `CSV.File(path; comment = "#")`.
"""
function write_talis_csv(path::AbstractString, r::TaLISReport)
    open(path, "w") do io
        println(io, "# TaLIS checks (Briareus talis_check), rules from ", TALIS_SOURCE)
        println(io, "# partial assessment; the out-of-scope requirements listed below are not checked")
        for (k, v) in pairs(r.settings)
            println(io, "# setting ", k, " = ", v isa AbstractVector ? join(v, " ") : v)
        end
        for rule in _TALIS_RULE_ORDER
            any(x -> x.rule === rule, r.rows) &&
                println(io, "# rule ", rule, ": ", talis_requirement(rule, r.settings))
        end
        for n in r.notes
            println(io, "# not evaluated: ", n)
        end
        for n in TALIS_OUT_OF_SCOPE
            println(io, "# out of scope: ", n)
        end
        println(io, "beam,rule,component,status,margin,unit,worst,nominal,required,x_mm,y_mm,z_mm,note")
        for x in r.rows
            println(io, join((x.beam, x.rule, x.component, x.status,
                              (@sprintf("%.6g", v) for v in (x.margin,))..., x.unit,
                              (@sprintf("%.6g", v) for v in (x.worst, x.nominal, x.required, x.point...))...,
                              "\"" * replace(x.note, "\"" => "\"\"") * "\""), ","))
        end
    end
    return path
end
