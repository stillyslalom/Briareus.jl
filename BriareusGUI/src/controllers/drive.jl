# The Drive step builds the Scenario, with the deposition operator, view factors and capsule
# flux response, once per target and beam ports on a worker. It then evaluates the scenario
# for the current pointing: deposition, radiosity solve, capsule modes and power accounting.
# Pointing, power and on/off edits only re-evaluate; the scenario is rebuilt when the target
# or the beam ports change.

"""
Element fields the 3D view colors the target by (all W/cm²): `:laser` (absorbed
laser intensity), `:radiosity` (x-ray radiosity B), `:incident` (incident x-ray flux H).
"""
const DRIVE_FIELDS = (:laser, :radiosity, :incident)

const DRIVE_FIELD_LABELS = Dict(:laser => "Absorbed laser intensity (W/cm²)",
                                :radiosity => "X-ray radiosity (W/cm²)",
                                :incident => "Incident x-ray flux (W/cm²)")

"""
Beam models of the drive's laser deposition: `:fcone`, the Briareus model of the focal
spot convolved over the f-cone, and `:visrad`, the VisRad model (`VisRadProfile`), so
that a design exported to VisRad deposits in VisRad as it does in Briareus.
"""
const BEAM_MODELS = (:fcone, :visrad)

const BEAM_MODEL_LABELS = Dict(:fcone => "Briareus (f-cone)", :visrad => "VisRad profile")

"Degrees of the mode table: ε_l and P_l/P0 for l = 1…4."
const MODE_DEGREES = 1:4

"""
    DriveResult

One evaluation of the drive: `evaluation` (core `Evaluation` of the display
beams: every beam of the table, disabled ones at zero power), `solution` (the
radiosity `RadiationSolution`, or `nothing` without a radiation model), `modes` (rows
`(; l, epsilon, legendre)` of the capsule flux, empty without a capsule), `mean_flux`
(TW/mm², the observed surface's mean incident x-ray flux: the capsule's moment P0, or a
flat observed face's area mean; `NaN` without either), `power` (rows `(; name, power,
fraction)`), `spot` (foil irradiance statistics, or `nothing`), `map` (see
[`flux_map`](@ref)), `seconds`, `unconverted` (`nothing`, or the unconverted light's
share when it takes part: `(; omega1, omega2)`, each `(; absorbed, delivered,
conversion)` (TW, and its x-ray conversion relative to 3ω), and `skipped`, the beams
without a footprint; see [`set_unconverted_ratio!`](@ref)) and `face` (a flat observed
face's incident x-ray flux over the whole face, `(; mean, peak, low, rms)` in W/cm² and
the RMS nonuniformity, or `nothing`) and `cavities` (per cavity of the design whose walls
the drive's target has: `(; name, flux, Tr)`, the area-weighted mean incident x-ray flux
on the cavity's walls in TW/mm² and its radiation temperature in eV; empty without a
radiation model or a cavity). A hohlraum part's cavity ([`cavity_walls`](@ref)) has its
wall pieces as walls. A CAD part with the wall role that bounds a cavity, such as a
halfraum shell split from a CAD assembly, gives a cavity named after the part. Its walls
are the elements of the CAD wall parts that face the free space around the part's center
(core `enclosure`), so the outer faces of a closed CAD solid do not count. `foil_map` is
the active foil's map ([`foil_map`](@ref)), or
`nothing` without a foil. `shielding` describes an observed surface whose mean flux is
below [`SHIELD_FLUX_SHARE`](@ref) of the walls' mean incident flux, `(; share, parts,
cavity)`: the ratio of the two fluxes, the parts that rays from the surface toward the
walls intercept first as `(name, fraction)` pairs, largest fraction first, and whether the
drive runs on a cavity ([`set_cavity!`](@ref)). It is `nothing` otherwise, and
[`drive_notes`](@ref) reports it. With unconverted light, `evaluation`'s deposition is
the absorbed power of the 3ω light plus the 1ω and 2ω `unconverted_deposition`, and the
x-ray source (`solution`, the capsule flux) counts each unconverted color's power at the
material's conversion, at the absorbed flux of that color, times the color's `conversion`
(`UnconvertedColor`; `solve`'s `unconverted`), and `solution.laser` is the absorbed
power of every color.
"""
struct DriveResult
    evaluation::Evaluation
    solution::Any
    modes::Vector{NamedTuple}
    mean_flux::Float64
    power::Vector{NamedTuple}
    spot::Any
    map::Any
    seconds::Float64
    unconverted::Any
    face::Any
    cavities::Vector{NamedTuple}
    foil_map::Any
    shielding::Any
end

"""
    DriveState()

State of the drive analysis: `scenario` (the core `Scenario`, `nothing` before the first
build), `building`/`started`/`build_seconds`, `result` (the latest
[`DriveResult`](@ref)), `evaluating`, `field` (one of [`DRIVE_FIELDS`](@ref)), `view`
(`:scene`, the 3D target, `:map`, the capsule θ–φ map or foil face, or `:image`, an
x-ray image), `spot_radius` (mm; the foil spot over which irradiance statistics and
the foil objective are taken), `status`, the retune's
`retune_running`/`retune_status` (see [`retune_to_reference!`](@ref)), the x-ray image's
`image_request` (its camera, see [`xray_image!`](@ref)) and `image` (the latest
rendering, `(; x, y, values, title, unit)` in mm and W/cm²/sr, or `nothing`; an imager's
image also has `window`, the limits the view opens on), `side`
(show the map or the image beside the 3D target instead of in its place), and the
cavity (see [`set_cavity!`](@ref)): `cavity` (compute the drive on the elements that
bound the free space around `cavity_point` only, `Briareus.enclosure`: an imported CAD
assembly's hohlraum cavity without its outer faces and mounting hardware), `films`
(components the cavity leaves out: thin films a CAD file models as solids, such as a
capsule tent or an entrance-hole window, which would seal the point into a pocket) and
`enclosure` (the latest cavity selection, with `cavity_index`, the target element of
each drive element), `omitted` (the parts that stay in the target for the checks while the
laser deposition and the x-ray drive leave them out, see [`set_part_included!`](@ref)),
and the beam model (see [`set_beam_model!`](@ref)): `beam_model`
(one of [`BEAM_MODELS`](@ref)) and `profile` (the `VisRadProfile` of `:visrad`), and
`unconverted_ratio` (the 1ω and 2ω power as fractions of each beam's 3ω power; 0: that
color off; see [`set_unconverted_ratio!`](@ref)), and `wall_cavity` (the hohlraum part whose
wall temperature the Drive panel shows, chosen with [`set_drive_cavity!`](@ref);
`nothing`: the default, see [`drive_cavity`](@ref)).
"""
struct DriveState
    scenario::Observable{Union{Nothing,Scenario}}
    building::Observable{Bool}
    started::Observable{Float64}
    build_seconds::Observable{Float64}
    result::Observable{Union{Nothing,DriveResult}}
    evaluating::Observable{Bool}
    field::Observable{Symbol}
    view::Observable{Symbol}
    spot_radius::Observable{Float64}
    status::Observable{String}
    retune_running::Observable{Bool}
    retune_status::Observable{String}
    image_request::Observable{Any}           # the x-ray image's camera, or nothing
    image::Observable{Any}                   # its latest rendering, or nothing
    side::Observable{Bool}                   # map or image beside the 3D view
    cavity::Observable{Bool}                 # drive on the cavity around cavity_point
    cavity_point::Observable{Vec3}
    films::Observable{Set{Symbol}}           # left out of the cavity (tents, windows)
    omitted::Observable{Set{Symbol}}         # parts in the target that the drive leaves out
    beam_model::Observable{Symbol}           # :fcone or :visrad
    profile::Observable{VisRadProfile}       # the deposition profile of :visrad
    enclosure::Base.RefValue{Any}            # the latest cavity selection, or nothing
    cavity_index::Base.RefValue{Any}         # target element of each drive element
    key::Base.RefValue{Any}                  # (target, ports) of the scenario
    lookup::Base.RefValue{Any}               # flux-map raster lookup of the scenario
    generation::Base.RefValue{Int}           # build requests
    eval_generation::Base.RefValue{Int}      # evaluation requests
    unconverted_ratio::Observable{NTuple{2,Float64}}   # 1ω, 2ω power / 3ω power
    wall_cavity::Observable{Union{Nothing,Symbol}}     # the cavity the Drive panel shows
end

DriveState() = DriveState(Observable{Union{Nothing,Scenario}}(nothing), Observable(false),
                          Observable(0.0), Observable(0.0),
                          Observable{Union{Nothing,DriveResult}}(nothing), Observable(false),
                          Observable(:laser), Observable(:scene), Observable(0.5),
                          Observable(""),
                          Observable(false), Observable(""), Observable{Any}(nothing), Observable{Any}(nothing), Observable(false),
                          Observable(false), Observable(zero(Vec3)), Observable(Set{Symbol}()),
                          Observable(Set{Symbol}()),
                          Observable(:fcone), Observable(VisRadProfile()),
                          Ref{Any}(nothing), Ref{Any}(nothing),
                          Ref{Any}(nothing), Ref{Any}(nothing), Ref(0), Ref(0), Observable((0.0, 0.0)),
                          Observable{Union{Nothing,Symbol}}(nothing))

"""
    set_field!(dr::DriveState, field::Symbol)

Color the target by one of [`DRIVE_FIELDS`](@ref).
"""
function set_field!(dr::DriveState, field::Symbol)
    field in DRIVE_FIELDS || throw(ArgumentError("field must be one of $DRIVE_FIELDS"))
    _assign!(dr.field, field)
    return dr
end

"""
    set_beam_model!(dr::DriveState, model::Symbol; profile = dr.profile[]) -> dr

Deposit the laser with one of [`BEAM_MODELS`](@ref). `:visrad` uses `profile`, a
`VisRadProfile`, which a VisRad workspace import sets to the workspace profile
(`visrad_profile`). `:fcone` uses the Briareus f-cone model. `profile` is kept for a
later switch back to `:visrad`. A change makes the scenario stale.
"""
function set_beam_model!(dr::DriveState, model::Symbol; profile::VisRadProfile = dr.profile[])
    model in BEAM_MODELS || throw(ArgumentError("beam model must be one of $BEAM_MODELS"))
    _profile_state(profile) == _profile_state(dr.profile[]) || (dr.profile[] = profile)
    _assign!(dr.beam_model, model)
    return dr
end

"""
    set_unconverted_ratio!(dr::DriveState, omega1, omega2) -> dr

The unconverted 1ω and 2ω power of every beam as a fraction of its 3ω power (≥ 0; 0
turns the color off). The beams whose 1ω or 2ω light takes part
([`set_participation!`](@ref)) then add `unconverted_deposition`'s absorbed power to the
drive. There is no default, since the NIF User Guide does not give a fraction (most of
the light is 1ω, more for shaped pulses); the ratio is an input, as in VisRad.
"""
function set_unconverted_ratio!(dr::DriveState, omega1::Real, omega2::Real)
    (isfinite(omega1) && isfinite(omega2) && omega1 >= 0 && omega2 >= 0) ||
        throw(ArgumentError("the unconverted power ratios must be finite and ≥ 0"))
    _assign!(dr.unconverted_ratio, (Float64(omega1), Float64(omega2)))
    return dr
end

# The deposition profile of the drive's scenario (`nothing`: the f-cone model).
_deposition_profile(dr::DriveState) = dr.beam_model[] === :visrad ? dr.profile[] : nothing

# A `VisRadProfile` as plain data, for session files and for the key of the scenario,
# since profiles compare by value. TOML has no `nothing`, so an absent envelope is the
# default VisRad ratio.
function _profile_state(p::VisRadProfile)
    d = Dict{String,Any}()
    p.envelope === nothing ||
        (d["envelope"] = p.envelope isa AbstractDict ? Dict{String,Any}(p.envelope) : p.envelope)
    return d
end
_profile_state(::Nothing) = nothing

function _state_profile(d::AbstractDict)
    e = get(d, "envelope", nothing)
    envelope = e isa AbstractDict ? Dict{String,Float64}(String(k) => Float64(v) for (k, v) in e) : e
    return VisRadProfile(; envelope)
end

"""
    set_side_view!(dr::DriveState, on::Bool)

Show the flux map (or the x-ray image) beside the 3D target (`true`), or in its place
when chosen (`false`).
"""
set_side_view!(dr::DriveState, on::Bool) = (_assign!(dr.side, on); dr)

"""
    set_view!(dr::DriveState, view::Symbol)

Show the 3D target (`:scene`), flux map (`:map`), or x-ray image (`:image`, see
[`xray_image!`](@ref)).
"""
function set_view!(dr::DriveState, view::Symbol)
    view in (:scene, :map, :image) || throw(ArgumentError("view must be :scene, :map or :image"))
    _assign!(dr.view, view)
    return dr
end

# The x-ray image of the latest drive for the requested camera (`nothing` without one).
function _render_image(dr::DriveState)
    req, res = dr.image_request[], dr.result[]
    (req === nothing || res === nothing || res.solution === nothing) && return nothing
    sol = res.solution
    t = sol.model.target
    cam = OrthoCamera(req.direction; up = req.up, center = req.center, width = req.width,
                      nx = req.nx)
    # A line of sight through a closing entrance-hole lip is weighted by the open fraction
    # of the lip in the solution (1 in the static drive, which has no time). A target
    # without such a lip gives the same image with and without the open fractions. A
    # surface without an element, such as an outer wall of a drive on the cavity, emits
    # nothing and hides the surfaces behind it, so its pixels are dark.
    img = render(t, radiance(sol), cam; sol.transmission, blocked = 0.0)
    h = cam.width / 2
    x = range(-h, h; length = cam.nx)
    y = range(-h, h; length = cam.ny)
    # The rows run from the top, so they are turned into a matrix over (x, y) with y
    # increasing.
    values = permutedims(to_Wcm2.(img)[end:-1:1, :])
    return (; x, y, values, title = "X-ray radiance viewed from " * _view_angles(-cam.dir), unit = "W/cm²/sr")
end

# A direction as polar and azimuth angles (degrees), as ports are given; along ±z the
# azimuth is left out.
function _view_angles(d)
    θ = acosd(clamp(d[3] / norm(d), -1.0, 1.0))
    s = @sprintf("θ %.0f°", θ)
    hypot(d[1], d[2]) < 1e-3 * norm(d) && return s
    return s * @sprintf(", φ %.0f°", mod(atand(d[2], d[1]), 360))
end

"""
    set_cavity!(dr::DriveState, on::Bool; point = dr.cavity_point[], films = dr.films[]) -> dr

Compute the drive only on the cavity around `point` (mm) when `on` is set, or on the
whole target otherwise. The cavity is the element set that `Briareus.enclosure` keeps:
the elements that bound the free space around the point, without the outer faces, end
faces, and mounting hardware of an imported CAD assembly. A NIF CAD workspace's 10⁴–10⁵
elements reduce to a few thousand, which keeps the x-ray view factors affordable.

`films` (component names) are excluded first. These are thin films that a CAD file
models as closed solids, such as a capsule tent or an entrance-hole window, which would
otherwise seal the point into a pocket; they transmit x-rays at their thickness. A film
that encloses the point alone is a shell, such as a hollow capsule, and stays in the
drive: the cavity is then the free space outside it. A drive on the whole target is
built without the film parts that have no role, so the beams and the x-rays pass through
a film in both cases ([`part_in_drive`](@ref)).

The surface outside the cavity stays in the drive as obstacles without elements
(`Briareus.enclosure(...; obstacles = true)`). The laser and lines of sight therefore
meet the whole assembly, and laser light on an outer face is a loss of its part in the
laser power table. A part outside the cavity keeps all of its elements when it has the
observed or foil role or when a beam is aimed at it, so a backlighter foil shows its
laser deposition. Aiming a beam at another part outside the cavity makes the drive stale
([`drive_stale`](@ref)). The cavity is cut where its parts touch: a washer face ends at
the edge of the wall that it rests on.

A CAD cavity is open wherever its file is open, such as at its entrance holes. The drive
balances its view factors (`closed = true`, `enforce_closure!`) when apertures close
its openings and at most [`CAVITY_MAX_LEAK`](@ref) of the cavity's rays leak. When the
aperture parts of the design leave more than that, the drive fits apertures to the
openings (`Briareus.fit_apertures`) and uses them when they close the cavity. The fit
also removes the elements beyond the fitted apertures, except those of parts outside the
cavity that keep their elements for the laser. The 3D view outlines the fitted apertures
([`scene_layers`](@ref)), and the drive status reports which case applies.

When the cavity contains hohlraum parts of the design that rays find closed, the drive
instead balances each part separately, as the whole-target drive does. Elements that the
cavity reaches through an entrance hole beyond those parts retain their raw rows.
"""
function set_cavity!(dr::DriveState, on::Bool; point = dr.cavity_point[], films = dr.films[])
    _assign!(dr.cavity_point, Vec3(point...))
    _assign!(dr.films, Set{Symbol}(films))
    _assign!(dr.cavity, on)
    return dr
end

# Return target `t` without the parts named in `omit`, and the element of `t` for each
# element of the result. The elements of a component have the same order in both targets.
# Without such a part in `t`, the result is `t` and `nothing`.
function _without_parts(t::Target, omit)
    comps = [c for c in t.components if !(c.part in omit)]
    length(comps) == length(t.components) && return t, nothing
    isempty(comps) && throw(ArgumentError("every part is excluded from the laser and x-ray drive"))
    td = Target(comps)
    index = zeros(Int, nelements(td))
    for c in comps
        index[td.comp_elems[component_index(td, c.name)]] = t.comp_elems[component_index(t, c.name)]
    end
    return td, index
end

# Return the cavity of a target around `point` without the `films` (parts), as the
# enclosure and the target element of each of its elements. The surface outside the cavity
# stays in the enclosure's target as obstacles, so the laser and lines of sight meet the
# whole assembly. Each part of `keep` that has no element in the cavity, such as a
# backlighter foil, keeps all of its elements.
function _cavity(t::Target, point, films; keep = ())
    comps = [c for c in t.components if !(c.part in films || c.name in films)]
    isempty(comps) && throw(ArgumentError("every component is a film left out of the cavity"))
    src = Target(comps)
    enc = enclosure(src, point; obstacles = true)
    held = [p for p in keep if _has_part(src, p) && !any(enc.kept[elements(src, p)])]
    isempty(held) || (enc = enclosure(src, point; obstacles = true, keep = held))
    own(tg, c) = tg.comp_elems[component_index(tg, c.name)]     # the elements of a component
    pos = Dict{Symbol,Vector{Int}}(c.name => own(t, c) for c in comps)
    rank = zeros(Int, nelements(src))
    for c in comps
        for (k, e) in enumerate(own(src, c))
            rank[e] = k
        end
    end
    index = [pos[src.components[src.elem_comp[e]].name][rank[e]] for e in enc.index]
    return enc, index
end

# Return the composition of two element maps: `base[k]` for each entry `k` of `index`,
# with 0 where `index` is 0. A drive element mapped to 0 is a fitted aperture, which has
# no target element.
_compose_index(base, index) = [k == 0 ? 0 : base[k] for k in index]

# Return the drive values `vals` on the `n` elements of the target, with `NaN` on the
# elements outside the drive. `index` is the target element of each drive element, or 0.
function _on_target(n::Integer, index, vals)
    full = fill(NaN, n)
    for (e, k) in enumerate(index)
        k > 0 && (full[k] = vals[e])
    end
    return full
end

# Return the cavity of the drive closed by apertures fitted to its openings
# (`Briareus.fit_apertures`). `t` is the enclosure target, `index` is the target element
# of each element of `t`, and `point` is the cavity point. The elements that the
# enclosure retains for the laser outside the cavity remain. The result is
# `(; t, enc, index, closed, leak)`, as for the drive without the fit, with 0 in `index`
# and `enc.index` on the fitted apertures. It is `nothing` when the fit finds no opening
# or throws an `ArgumentError` on the geometry.
function _fit_openings(t::Target, enc, index, point)
    keep = .!enc.kept[enc.index]
    tf, from = try
        Briareus.GUIAPI.close_cavity(t, point, Component[]; closed = false, keep)
    catch err
        err isa ArgumentError || rethrow()
        return nothing
    end
    fitted = length(unique(tf.elem_comp[e] for e in eachindex(from) if from[e] == 0))
    fitted == 0 && return nothing
    src = _compose_index(enc.index, from)
    kept = falses(length(enc.kept))
    for s in src
        s > 0 && (kept[s] = enc.kept[s])
    end
    inside = [e for e in eachindex(src) if src[e] == 0 || kept[src[e]]]
    closed, leak = _cavity_closure(tf, inside; fitted)
    fenc = Enclosure(tf, enc.source, enc.point, src, kept, enc.flux, enc.escape, enc.open_area, enc.leak_area,
                     enc.return_area, enc.back_area, enc.back, enc.rays)
    return (; t = tf, enc = fenc, index = _compose_index(index, from), closed, leak)
end

"""
Whether the drive fits the curved faces of CAD parts (cylinders, cones, spheres:
`curved_components` on each part's file facets) in a separate target, so the x-ray view
factors integrate on the true surfaces. The window keeps showing and keying the parts;
the drive's elements map back to theirs. Set it to `false` for flat CAD elements.
"""
const FIT_CAD = Ref(true)

# The drive's target of a design's target `t`: CAD components without a surface split by
# `curved_components` on their file facets `refs` (component name => facets, chamber
# frame), and the element of `t` each of its elements is (`nothing` when nothing split:
# then `t` itself). The pieces keep their part's facets, so the elements match by side
# and centroid.
const _FIT_MEMO = Dict{Tuple{UInt,UInt},Pair{Component,Vector{Component}}}()

# The file facets of a design's CAD parts (STL, VisRad CAD) in the target `t` (one flat
# component named after the part), by name, in the chamber frame: what `_fitted_target`
# fits them on.
function _fit_references(t::Target, mesh, parts)
    refs = Dict{Symbol,Mesh}()
    FIT_CAD[] || return refs
    flat = Set(c.name for c in t.components if c.kind === :surface && c.surface === nothing)
    frames = isempty(parts) ? Dict{Symbol,Frame}() : part_frames(parts)
    for p in parts
        p.kind in (:visrad, :mesh) && p.name in flat || continue
        try
            p.kind === :visrad && _visrad_object(p.file, p.object).kind !== :mesh && continue
            cs = part_components(p, mesh.h; frame = frames[p.name], raw = true)
            length(cs) == 1 && only(cs).name === p.name && (refs[p.name] = only(cs).mesh)
        catch err
            err isa ArgumentError || rethrow()
        end
    end
    return refs
end

function _fitted_target(t::Target, refs::AbstractDict)
    isempty(refs) && return t, nothing
    comps = Component[]
    split = false
    for c in t.components
        ref = get(refs, c.name, nothing)
        if ref === nothing || c.surface !== nothing || c.kind !== :surface
            push!(comps, c)
            continue
        end
        key = (objectid(c), objectid(ref))
        lock(() -> length(_FIT_MEMO) > 256 && empty!(_FIT_MEMO), _STL_LOCK)
        e = _cached(() -> c => curved_components(c; reference = ref), _FIT_MEMO, key)
        pieces = first(e) === c ? last(e) : curved_components(c; reference = ref)
        split |= !(length(pieces) == 1 && only(pieces) === c)
        append!(comps, pieces)
    end
    split || return t, nothing
    tf = Target(comps; closed = t.closed, visibility = t.visibility)
    # Elements match by part, side, and centroid. Coincident elements, such as the two
    # faces of a zero-thickness sheet, share a key and match in order.
    at = Dict{Tuple{Symbol,Int8,Vec3},Vector{Int}}()
    for e in nelements(t):-1:1
        push!(get!(at, (t.components[t.elem_comp[e]].part, t.elem_side[e], t.elem_centroid[e]), Int[]), e)
    end
    fmap = map(1:nelements(tf)) do e
        es = get(at, (tf.components[tf.elem_comp[e]].part, tf.elem_side[e], tf.elem_centroid[e]), nothing)
        es === nothing || isempty(es) ? 0 : pop!(es)
    end
    all(>(0), fmap) && allunique(fmap) || return t, nothing      # not expected; keep the flat target
    return tf, fmap
end

"""
    cavity_rows(dr::DriveState) -> Vector{NamedTuple}

Return the portion of each component that the latest cavity selection kept, as rows
`(; name, kept, elements, area_kept, area, held)` with element counts and areas in mm².
`held` is `true` for a part outside the cavity whose elements the drive keeps for the
laser ([`set_cavity!`](@ref)). The rows are sorted by kept area, largest first, and the
result is empty before any cavity selection.
"""
function cavity_rows(dr::DriveState)
    enc = dr.enclosure[]
    enc === nothing && return NamedTuple[]
    src = enc.source
    indrive = falses(nelements(src))
    indrive[filter(>(0), enc.index)] .= true             # 0 marks a fitted aperture
    rows = map(Briareus.parts(src)) do p                  # one row per part, even if the drive's fit split it
        es = elements(src, p)
        k = [e for e in es if enc.kept[e]]
        (; name = p, kept = length(k), elements = length(es),
         area_kept = sum(src.elem_area[e] for e in k; init = 0.0),
         area = sum(src.elem_area[e] for e in es; init = 0.0),
         held = isempty(k) && any(indrive[es]))
    end
    return sort(rows; by = r -> -r.area_kept)
end

"""
    cavity_summary(dr::DriveState) -> String

The latest cavity in a few lines: elements and area kept, the open area, and per
component what was kept; with a warning when the point sits in a sealed pocket.
"""
function cavity_summary(dr::DriveState)
    enc = dr.enclosure[]
    enc === nothing && return ""
    rows = cavity_rows(dr)
    n = sum(r.kept for r in rows; init = 0)
    A = sum(r.area_kept for r in rows; init = 0.0)
    head = "Cavity around " * point_text(enc.point) *
           @sprintf(": %d of %d elements, %.4g mm², open area %.3g mm²", n, nelements(enc.source), A, enc.open_area)
    sealed = cavity_sealed(dr) ?
             "\nSealed cavity: no rays escape, and few components bound the pocket. A thin film modeled as a solid " *
             "(such as a capsule tent or entrance-hole window) likely encloses the point; enable Translucent film " *
             "for that part in Properties." : ""
    lines = [@sprintf("%s: %d of %d elements, %.3g of %.3g mm²", r.name, r.kept, r.elements,
                      r.area_kept, r.area) for r in rows if r.kept > 0]
    held = [String(r.name) for r in rows if r.held]
    isempty(held) || push!(lines, "Outside cavity (laser elements only): " * join(held, ", "))
    dropped = [String(r.name) for r in rows if r.kept == 0 && !r.held]
    isempty(dropped) || push!(lines, "Outside cavity (obstacles only): " * join(dropped, ", "))
    fitted = fitted_openings(dr)
    if !isempty(fitted)
        st = dr.scenario[].target
        A = sum(c -> sum(st.elem_area[elements(st, c.name)]), fitted)
        push!(lines, @sprintf("%s (%.3g mm² in total)", counted(length(fitted), "fitted aperture"), A))
    end
    return head * sealed * "\n" * join(lines, "\n")
end

"""
    fitted_openings(dr::DriveState) -> Vector{Component}

Return the apertures that the latest drive fitted to the openings of its cavity
([`set_cavity!`](@ref)). The result is empty when the drive fitted none or has no
cavity.
"""
function fitted_openings(dr::DriveState)
    s, index = dr.scenario[], dr.cavity_index[]
    (s === nothing || index === nothing) && return Component[]
    t = s.target
    comps = sort!(unique(t.elem_comp[e] for e in eachindex(index) if index[e] == 0))
    return Component[t.components[i] for i in comps]
end

"Whether the latest cavity is a sealed pocket (no open area: a film closes the point in)."
cavity_sealed(dr::DriveState) = dr.enclosure[] !== nothing && _sealed(dr.enclosure[])

# Return the parts that bound the selected cavity, largest selected area first.
function _cavity_parts(enc)
    src = enc.source
    area = Dict{Symbol,Float64}()
    for e in findall(enc.kept)
        p = src.components[src.elem_comp[e]].part
        area[p] = get(area, p, 0.0) + src.elem_area[e]
    end
    return sort!(collect(keys(area)); by = p -> -area[p])
end

# Whether the cavity is a pocket: nothing escapes from the point, and at most two parts
# bound it, as for a capsule in its tent.
_sealed(enc) = enc.escape < 1e-3 && length(_cavity_parts(enc)) <= 2

# Return the opaque surfaces that a ray from `o` along the unit vector `d` meets, in order,
# as `(distance, component index)` pairs. Components of `skip` are passed through.
function _ray_surfaces(t::Target, o::Vec3, d::Vec3, skip)
    out = Tuple{Float64,Int}[]
    ε = 1e-7 * max(t.scale, 1.0)
    s = 0.0
    for _ in 1:1024
        τ, tri = Briareus.closest_hit(t.bvh, o, d)
        tri == 0 && break
        s += τ
        ci = Int(t.tri_comp[tri])
        ci in skip || push!(out, (s, ci))
        o += (τ + ε) * d
        s += ε
    end
    return out
end

# Return the fraction of `rays` directions from `point` along which the ray meets no
# surface of `t`, with the components of `skip` passed through.
function _open_sky(t::Target, point::Vec3, skip; rays::Integer = 256)
    ε = 1e-7 * max(t.scale, 1.0)
    open = 0
    for d in _sphere_directions(rays)
        o, met = point, false
        for _ in 1:1024
            τ, tri = Briareus.closest_hit(t.bvh, o, d)
            tri == 0 && break
            if !(Int(t.tri_comp[tri]) in skip)
                met = true
                break
            end
            o += (τ + ε) * d
        end
        open += !met
    end
    return open / rays
end

# Return `n` unit vectors spread evenly over the sphere (a Fibonacci lattice).
function _sphere_directions(n::Integer)
    golden = π * (3 - sqrt(5))
    return map(0:n-1) do i
        z = 1 - (2i + 1) / n
        ρ = sqrt(max(1 - z^2, 0.0))
        Vec3(ρ * cos(i * golden), ρ * sin(i * golden), z)
    end
end

# Return a point in the free space outside the part `shell`, which encloses `point`, or
# `nothing` when no direction leads to one. Along each of 64 directions, the candidate is
# the middle of the gap between the last surface of the shell and the next surface, and
# the widest gap gives the result. Film components are passed through.
function _point_outside(t::Target, shell::Symbol, films, point::Vec3)
    of(names) = Set(ci for (ci, c) in enumerate(t.components) if c.part in names || c.name in names)
    mine, skip = of((shell,)), of(films)
    best = nothing
    for d in _sphere_directions(64)
        hits = _ray_surfaces(t, point, d, skip)
        i = findlast(h -> h[2] in mine, hits)
        (i === nothing || i == length(hits)) && continue
        gap = hits[i+1][1] - hits[i][1]
        (best === nothing || gap > best[1]) && (best = (gap, point + (hits[i][1] + gap / 2) * d))
    end
    return best === nothing ? nothing : best[2]
end

# Whether the film `film` alone encloses `point`: nearly every ray from the point first
# meets that part, on either side, with the other `films` passed through. Such a part is a
# shell around the point, such as a hollow capsule, and not a thin film across a cavity.
function _encloses(t::Target, film::Symbol, films, point::Vec3; rays::Integer = 256)
    of(names) = Set(ci for (ci, c) in enumerate(t.components) if c.part in names || c.name in names)
    mine, skip = of((film,)), setdiff(of(films), of((film,)))
    isempty(mine) && return false
    n = 0
    for d in _sphere_directions(rays)
        ε = 1e-7 * max(t.scale, 1.0)
        o = point
        for _ in 1:1024
            τ, tri = Briareus.closest_hit(t.bvh, o, d)
            tri == 0 && break
            ci = Int(t.tri_comp[tri])
            if !(ci in skip)
                n += ci in mine
                break
            end
            o += (τ + ε) * d
        end
    end
    return n >= 0.99 * rays
end

# Return the cavity around a point as `(; enc, index, film, point, restored)`.
# - `restored`: the parts of `films` that enclose the point alone. They are shells such as
#   a hollow capsule, and the cavity keeps them.
# - `point`: the point that the selection used. When a single part seals the point into a
#   pocket, the point lies inside a shell, and the selection moves to the free space outside
#   it (`_point_outside`).
# - `film`: when two parts seal the point into a pocket, as for a capsule in its tent, the
#   part whose omission opens the largest cavity, or `nothing`. That part is a film. A
#   pocket with a small gap is treated in the same way when the point stays enclosed
#   without the part (`_open_sky`) and the cavity without it has more than three times the area.
# `keep` is passed to `_cavity`.
function _open_cavity(t::Target, point, films; keep = ())
    point = Vec3(point...)
    restored = Symbol[f for f in films if _encloses(t, f, films, point)]
    films = setdiff(films, restored)
    enc, index = _cavity(t, point, films; keep)
    for _ in 1:3
        (_sealed(enc) && length(_cavity_parts(enc)) == 1) || break
        q = _point_outside(t, only(_cavity_parts(enc)), films, point)
        q === nothing && break
        point = q
        enc, index = _cavity(t, point, films; keep)
    end
    sealed = _sealed(enc)
    A0 = sum(enc.source.elem_area[enc.kept])
    of(names) = Set(ci for (ci, c) in enumerate(t.components) if c.part in names || c.name in names)
    sky = sealed ? 0.0 : _open_sky(t, point, of(films))
    best = nothing
    for p in _cavity_parts(enc)[1:min(3, end)]
        # A pocket with a small gap is not sealed. Its film is a part without which the
        # point stays enclosed and the cavity is several times larger. A wall of the
        # cavity fails the first test, and a capsule in the cavity fails the second.
        sealed || _open_sky(t, point, of(union(films, (p,)))) < sky + 0.1 || continue
        e2, i2 = try
            _cavity(t, point, union(films, (p,)); keep)
        catch err
            # Without the part, the point faces no element side, so the part is a wall.
            err isa ArgumentError && !sealed || rethrow()
            continue
        end
        _sealed(e2) && continue
        A = sum(e2.source.elem_area[e2.kept])
        sealed || (e2.escape < enc.escape + 0.1 && A > 3 * A0) || continue
        (best === nothing || A > best[4]) && (best = (e2, i2, p, A))
    end
    best === nothing && return (; enc, index, film = nothing, point, restored)
    return (; enc = best[1], index = best[2], film = best[3], point, restored)
end

# Whether `t` has a part or component named `name` (`false` for `nothing`).
_has_part(t::Target, name) =
    name !== nothing && (name in component_names(t) || any(c -> c.part === name, t.components))

# The names that the `observe` keywords of the core take for the observed elements of a
# scenario, `()` when it observes none. These are each part whose components are all
# observed, such as a capsule or the fitted pieces of a CAD capsule, and otherwise the
# observed components by name, such as the cap of a hohlraum part. The part itself is never
# named, since the part name stands for all of its pieces.
function _observed_parts(s::Scenario)
    t = s.target
    comps = unique([t.elem_comp[e] for e in s.observed])
    seen = Set(comps)
    out = Symbol[]
    for ci in comps
        c = t.components[ci]
        whole = all(k -> t.components[k].part !== c.part || k in seen, eachindex(t.components))
        n = whole ? c.part : c.name
        n in out || push!(out, n)
    end
    return Tuple(out)
end

# The part a scenario observes (`nothing`: none).
_observed_part(s::Scenario) = (o = _observed_parts(s); isempty(o) ? nothing : first(o))

# Return the foil that a flux-map lookup was built for, or `nothing` when the lookup is
# missing or is a capsule map.
_lookup_foil(lk) = lk !== nothing && lk.kind === :foil ? lk.foil : nothing

# A design cavity whose view factors the drive balances separately, using the core
# `RadiationModel(...; closed)` with one element set per cavity (research notes,
# "Per-cavity balancing"). There is one cavity per hohlraum part in the calculations. Its
# closed volume is the part profile about its axis, ends included, placed by the part
# frame (`_cavity_volumes` in session_drive.jl). The cavity elements are found on the
# drive's target (`_cavity_elements`), and rays determine whether the cavity is closed
# (`_closed_cavities`).
struct _CavityVolume
    name::Symbol
    frame::Frame
    length::Float64
    radius::Float64                           # cylinder radius, also for a rejected profile
    profile::Any                              # a `HohlraumProfile`, or nothing
    pieces::Set{Symbol}                       # component names of the part pieces
    holed::Bool                               # whether a boundary element is excluded from the calculations
end

# Build a scenario for a target and all the table beams. Disabled beams are evaluated at
# zero power, so switching beams on or off does not need a rebuild. `observed` is the part
# or component name of the surface that the radiation model observes
# ([`observed_name`](@ref)). `cavities` (`_cavity_volumes`) are the design cavities, whose
# view factors are balanced separately when rays find a cavity closed
# (`_closed_cavities`). Every target gets a radiation model for the B/H fields unless it is
# too large for its view factors, in which case the drive is laser only (`radiation_size`).
#
# With `cavity = (point, films)`, the scenario is built on the cavity around the point
# (see `set_cavity!`). A pocket sealed by a film is opened by also excluding that film
# (`_open_cavity`). A point in the open, where most of its rays escape, as for a
# backlighter foil and its shields, keeps the whole target. The drive balances each
# contained cavity from `cavities` that rays find closed, or otherwise balances the whole
# enclosure when apertures close it (`_cavity_closure`). When the aperture parts leave the
# enclosure open, the drive fits apertures to its openings (`_fit_openings`).
#
# `profile` is the deposition beam model: `nothing` for the f-cone, or a `VisRadProfile`
# for the VisRad model (see `set_beam_model!`). `references` (CAD part name => file facets,
# `_fit_references`) splits those parts into their fitted curved pieces in the drive's
# target (`_fitted_target`). `foil` is the flux-map backlighter foil (`active_foil`). The
# result is `(; s, lookup, enc, index, film, escape, closed, leak, raw, unbalanced,
# cavities)`, with the following fields among others.
# - `s` and `lookup`: the scenario and its flux-map lookup.
# - `enc` and `index`: the cavity enclosure and the target element of each drive element,
#   or `nothing` when the drive elements are the target elements. Both indices are 0 on
#   the fitted apertures.
# - `film`: the film found, or `nothing` without a cavity.
# - `escape`: the escaping fraction at the point.
# - `closed`: whether the view factors were balanced.
# - `raw` and `unbalanced`: the elements with unbalanced rows in a balanced cavity, and why
#   a cavity remains unbalanced (`_closed_model`).
# - `leak`: the cavity leak (`_cavity_closure`), with the fraction `NaN` without a cavity.
# - `cavities`: each entry of `cavities` on the drive's target (`_closed_cavities`), or
#   empty with a cavity point or without a radiation model.
function _build_scenario(t::Target, beams::Vector{Beam{Float64}}; cavities = _CavityVolume[],
                         radiation::Union{Bool,Nothing} = nothing, cavity = nothing,
                         profile::Union{Nothing,VisRadProfile} = nothing,
                         references::AbstractDict = Dict{Symbol,Mesh}(),
                         foil::Union{Nothing,Symbol} = nothing,
                         observed::Union{Nothing,Symbol} = nothing, keep = Symbol[])
    enc = index = film = nothing
    closed = false
    escape = NaN
    leak = (; fraction = NaN, apertures = false, fitted = 0, fit_leak = NaN)
    restored, moved, held = Symbol[], nothing, Symbol[]
    # The fit is used only for the x-ray view factors.
    t, fmap = radiation === false || !radiation_size(t).feasible && cavity === nothing ?
              (t, nothing) : _fitted_target(t, references)
    if cavity !== nothing
        # The parts are already meshed to their element sizes, so the selection runs on
        # elements. `visrad_target(...; inside)` selects on CAD facets before remeshing.
        keep = union(keep, _aimed_parts(t, beams, cavity[2]))
        c = _open_cavity(t, cavity...; keep)
        escape = c.enc.escape
        if escape <= CAVITY_MAX_ESCAPE
            enc, index, film, restored = c.enc, c.index, c.film, c.restored
            c.point == Vec3(cavity[1]...) || (moved = (; point = c.point, shell = _shell_at(t, cavity[1], cavity[2], restored)))
            t = enc.target
            # The cavity is the selection. The parts kept for the laser lie outside it.
            inside = findall(enc.kept[enc.index])
            held = unique!([enc.source.components[enc.source.elem_comp[e]].part for e in enc.index if !enc.kept[e]])
            filter!(p -> !any(enc.kept[elements(enc.source, p)]), held)
            closed, leak = _cavity_closure(t, inside)
            if closed === false
                f = _fit_openings(t, enc, index, c.point)
                if f !== nothing && f.closed !== false
                    (; t, enc, index, closed, leak) = f
                elseif f !== nothing
                    leak = merge(leak, (; fit_leak = f.leak.fraction))
                end
            end
        end
    end
    fmap === nothing || (index = index === nothing ? fmap : _compose_index(fmap, index))
    radiation === nothing && (radiation = radiation_size(t).feasible)
    observe = radiation && observed !== nothing && _has_part(t, observed) && !isempty(elements(t, observed)) ?
              observed : nothing
    cs = radiation ? _closed_cavities(t, cavities) : NamedTuple[]
    if enc === nothing
        closed = _closure_kw(t, cs)
    else
        # The drive balances each hohlraum part of the cavity that rays find closed
        # separately, as for the whole design, and leaves the enclosure unbalanced.
        # Elements that the enclosure reaches through an entrance hole, outside the
        # hohlraum, keep their raw rows. Without such parts, the drive balances the
        # enclosure as a whole.
        cs = filter(c -> !isempty(c.elements), cs)
        if any(c -> c.balanced, cs)
            closed = _closure_kw(t, cs)
            leak = merge(leak, (; fraction = NaN))
        else
            cs = NamedTuple[]
        end
    end
    model, raw, closed, unbalanced = radiation ? _closed_model(t, closed) : (nothing, Int[], false, :none)
    s = Scenario(t, beams; observe, radiation, model, deposition_kw = (; profile))
    return (; s, lookup = flux_lookup(s; foil), enc, index, film, escape, closed, leak, raw, unbalanced,
            cavities = cs, restored, moved, held)
end

"""
The smallest share of its cavity that an element's view factors must reach for the
drive to balance its row (`min_closure` of `Briareus.enforce_closure!`). The rows of
elements below it remain unbalanced, because balancing them diverges. Such elements are
often small parts in a pocket of a CAD cavity, whose rays leave through gaps.

The value is an engineering default, well above the closure error of the view factors
(about 1e-3), and no facility criterion sets it.
"""
const CAVITY_MIN_CLOSURE = 0.8

"""
The largest share of a cavity's area whose rows the drive may leave raw
([`CAVITY_MIN_CLOSURE`](@ref)) and still balance the cavity. Above it, the drive leaves
the cavity unbalanced, as the rows that fall below the threshold no longer form a small
part of it. The value is an engineering default, and no facility criterion sets it.
"""
const CAVITY_MAX_RAW = 0.1

# Return the radiation model of `t` with its view factors balanced on the cavities that
# `closed` declares (the `closed` keyword of `RadiationModel`). The result is
# `(model, raw, closed, unbalanced)`, with `raw` the elements with unbalanced rows and
# `closed` whether the drive balanced any cavity. The rows of elements that see less than
# `CAVITY_MIN_CLOSURE` of their cavity remain raw. A cavity whose raw rows cover more than
# `CAVITY_MAX_RAW` of its area remains unbalanced, and `unbalanced` is then `:raw_area`.
# When the balancing fails, every cavity remains unbalanced, and `unbalanced` is
# `:diverged`. Otherwise it is `:none`.
function _closed_model(t::Target, closed)
    m = RadiationModel(t; closed = false)
    closed === false && return m, Int[], false, :none
    sets = Briareus.GUIAPI.cavity_sets(t, closed)
    kept, _ = Briareus.GUIAPI.closable_cavities(m.F, sets, CAVITY_MIN_CLOSURE)
    A = t.elem_area
    ok = [sum(A[k]; init = 0.0) >= (1 - CAVITY_MAX_RAW) * sum(A[c]) for (c, k) in zip(sets, kept)]
    any(ok) || return m, Int[], false, :raw_area
    raw = sort!(reduce(vcat, (setdiff(c, k) for (c, k, o) in zip(sets, kept, ok) if o); init = Int[]))
    try
        enforce_closure!(m.F, A; cavities = kept[ok])
    catch err
        err isa ArgumentError || rethrow()
        return m, Int[], false, :diverged      # the balancing throws before it changes F
    end
    return m, raw, true, all(ok) ? :none : :raw_area
end

# Return the parts of `t` that a beam is aimed at, without the `films`. The aim is tested
# with the beam axis and eight rays parallel to it on the best-focus contour at 5% of the
# peak, so a spot that overlaps the edge of a part counts.
function _aimed_parts(t::Target, beams, films)
    skip = Set(ci for (ci, c) in enumerate(t.components) if c.part in films || c.name in films)
    out = Symbol[]
    for b in beams
        k = direction(b)
        e1, e2 = Briareus.spot_axes(b)
        ρ = envelope_radius(b.spot, b.power > 0 ? b.power : one(b.power); peak_fraction = 0.05)
        o = Vec3(b.aim) - 4 * (t.scale + norm(Vec3(b.aim))) * k
        for j in 0:8
            ψ = 2π * j / 8
            w = j == 0 ? zero(Vec3) : ρ * (b.spot.a * cos(ψ) * e1 + b.spot.b * sin(ψ) * e2)
            hits = _ray_surfaces(t, o + w, k, skip)
            isempty(hits) && continue
            p = t.components[first(hits)[2]].part
            p in out || push!(out, p)
        end
    end
    return out
end

# Return the part that encloses the cavity point `point`, for the drive status: a restored
# film, or otherwise the part that a ray from the point meets first.
function _shell_at(t::Target, point, films, restored)
    isempty(restored) || return first(restored)
    skip = Set(ci for (ci, c) in enumerate(t.components) if c.part in films || c.name in films)
    hits = _ray_surfaces(t, Vec3(point...), Vec3(0, 0, 1), skip)
    return isempty(hits) ? nothing : t.components[first(hits)[2]].part
end

"""
The largest fraction of rays from the cavity point that may escape for the drive to use
the cavity. Above it, the point is in the open, such as on the backlighter-foil side of
the chamber, and the drive keeps the whole target.
"""
const CAVITY_MAX_ESCAPE = 0.5

# The leak threshold is set from the fractions measured in the research notes ("Closure on
# bored, windowed and CAD cavities").
"""
The largest fraction of a cavity's diffuse rays that may leak for the drive to balance
the view factors (`closed = true`, `enforce_closure!`). The fraction is
`Briareus.open_fraction` of the selected cavity, with apertures stopping the rays. Rays
that meet an obstacle or the back of a one-sided surface count as leaks, since the view
factors lose them as they lose escaping rays. The limit applies to a cavity that has
apertures and to each cavity of the design's hohlraum parts, which are balanced
separately. Adding apertures declares that they close the cavity's openings, and this
guard leaves a cavity unbalanced when an opening has no aperture or when an aperture
faces out of the cavity and the selection drops it. The drive then fits apertures to
the openings and balances the cavity when the fitted apertures meet the limit
([`set_cavity!`](@ref)).

The value is an engineering default set from measured leak fractions; no facility
criterion sets it. Cracks where meshes meet (2–7 × 10⁻⁴, or 2.7 × 10⁻³ on a coarse
hohlraum before its entrance holes used the cap element count) and a 40 µm waist gap
(4 × 10⁻³) lie below it. The two open LEHs of a CAD cavity (7 × 10⁻²) lie well above it.
"""
const CAVITY_MAX_LEAK = 1e-2

# Return whether the drive balances the view factors of the cavity elements `inside` of
# `t`. Balancing requires apertures, either the user's declaration that aperture parts
# close the cavity or apertures fitted to its openings, and they must close it within
# `CAVITY_MAX_LEAK`. The result is `(closed, leak)`, with `closed` as the `closed` keyword
# of the view factors. It is `false`, `true` when the cavity contains every element, or
# the cavity element set otherwise. `leak` has the following fields:
# - `fraction`: the leak fraction (`open_fraction`).
# - `apertures`: whether the cavity has apertures.
# - `fitted`: the number of fitted apertures in the cavity.
# - `fit_leak`: the leak fraction with fitted apertures that did not close the cavity, or
#   `NaN` when the drive tried no fit or used the fit.
function _cavity_closure(t::Target, inside::AbstractVector{<:Integer}; fitted::Integer = 0)
    apertures = any(e -> Briareus.is_aperture(t, e), inside)
    whole = length(inside) == nelements(t)
    # With the cavity given, a ray that meets an obstacle or the back of a one-sided
    # surface leaks, as it leaves the view factors.
    fraction = isempty(inside) ? 1.0 : open_fraction(t; cavity = inside).fraction
    balanced = apertures && fraction <= CAVITY_MAX_LEAK
    return (balanced ? (whole ? true : [collect(Int, inside)]) : false),
           (; fraction, apertures, fitted = Int(fitted), fit_leak = NaN)
end

# Return the drive status line on cavity closure: balanced, or how much leaks and why.
# `closed` is whether the drive balanced the view factors, which can fail even when
# apertures close the cavity (`_closed_model`, `_balance_note`). The line is empty
# without a leak fraction.
function _closure_note(leak, closed::Bool)
    isnan(leak.fraction) && return ""
    pct = @sprintf("%.2g%%", 100leak.fraction)
    if closed || leak.apertures && leak.fraction <= CAVITY_MAX_LEAK
        how = closed ? "View factors balanced." : "View factors not balanced."
        by = leak.fitted > 0 ? counted(leak.fitted, "fitted aperture") : "apertures"
        return "Cavity closed by $by ($pct ray leak). $how"
    end
    fit = isnan(leak.fit_leak) ? "" :
          @sprintf(" Fitted apertures still leak %.2g%%.", 100leak.fit_leak)
    leak.apertures ||
        return "Open cavity ($pct ray leak).$fit Add LEH apertures to balance view factors."
    return "Open cavity: $pct ray leak past apertures (limit " *
           @sprintf("%.2g%%", 100CAVITY_MAX_LEAK) * ").$fit View factors not balanced. " *
           "An opening lacks an aperture, or an aperture faces outward (Properties ▸ Flip radiating side)."
end

# Return the drive status lines for rows left raw by closure balancing (`_closed_model`):
# elements with view-factor sum below `CAVITY_MIN_CLOSURE` and the parts containing them,
# or why a cavity remains unbalanced. `t` is the drive's target, and `index` is the target
# element of each drive element (0 on a fitted aperture), or `nothing`.
function _balance_note(t::Target, raw, unbalanced::Symbol, index)
    lines = String[]
    pct = @sprintf("%.0f%%", 100CAVITY_MIN_CLOSURE)
    unbalanced === :diverged &&
        push!(lines, "View-factor balancing did not converge.")
    unbalanced === :raw_area &&
        push!(lines, "Cavity left unbalanced: elements with view-factor sum below $pct cover more than " *
                     @sprintf("%.0f%%", 100CAVITY_MAX_RAW) * " of cavity area.")
    isempty(raw) && return lines
    fitted = index === nothing ? 0 : count(e -> index[e] == 0, raw)
    counts = Dict{Symbol,Int}()
    for e in raw
        index !== nothing && index[e] == 0 && continue
        p = t.components[t.elem_comp[e]].part
        counts[p] = get(counts, p, 0) + 1
    end
    parts = sort!(collect(counts); by = p -> (-p[2], String(p[1])))
    names = ["$(p[1]) ($(p[2]))" for p in parts[1:min(end, 4)]]
    length(parts) > 4 && push!(names, counted(length(parts) - 4, "other part"))
    fitted > 0 && push!(names, "fitted apertures ($fitted)")
    push!(lines, "$(counted(length(raw), "element")) left unbalanced (view-factor sum <$pct): " *
                 _and_list(names) * ".")
    return lines
end

# ---------------------------------------------------------------- flux map

"""
    flux_lookup(s::Scenario; foil = nothing, ntheta = 90, nphi = 180, npix = 100)

Raster lookup for [`flux_map`](@ref): for a scenario observing a capsule, the observed
element seen in each direction of a θ–φ grid about the capsule center; for one
observing a flat face (a package's face, an opacity sample: `kind = :face`), the
observed element nearest each pixel of the face, in its plane (axes `u`, `v` across it,
`u` along the chamber `z` projected on the face, or `x` when the face is normal to `z`);
otherwise, with a backlighter foil `foil` (a part or component name of the scenario's
target, see [`active_foil`](@ref)), the lookup of the foil map ([`foil_map`](@ref)), which
records the foil as `foil`. `nothing` otherwise.
"""
function flux_lookup(s::Scenario; foil::Union{Nothing,Symbol} = nothing, ntheta::Integer = 90,
                     nphi::Integer = 180, npix::Integer = 100)
    t = s.target
    if _observed_flat(s)
        es = s.observed
        n = t.elem_normal[first(es)]
        a = abs(n[3]) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        u = normalize(a - dot(a, n) * n)
        v = cross(n, u)
        A = t.elem_area[es]
        c0 = sum(A .* t.elem_centroid[es]) / sum(A)
        us = [dot(t.elem_centroid[e] - c0, u) for e in es]
        vs = [dot(t.elem_centroid[e] - c0, v) for e in es]
        idx, xs, ys = _face_raster(us, vs, npix)
        return (; kind = :face, x = xs, y = ys, index = idx, elems = es, xlabel = "u (mm)",
                ylabel = "v (mm)", title = "Observed face incident x-ray flux (W/cm²)")
    elseif !isempty(s.observed)
        obs = s.observed
        A = t.elem_area[obs]
        c0 = sum(A .* t.elem_centroid[obs]) / sum(A)
        dirs = [normalize(t.elem_centroid[e] - c0) for e in obs]
        θs = range(180 / 2ntheta, 180 - 180 / 2ntheta; length = ntheta)
        φs = range(360 / 2nphi, 360 - 360 / 2nphi; length = nphi)
        idx = Matrix{Int}(undef, nphi, ntheta)
        for (j, θ) in enumerate(θs), (i, φ) in enumerate(φs)
            d = port_vector(θ, φ)
            idx[i, j] = argmax(k -> dot(dirs[k], d), eachindex(dirs))
        end
        return (; kind = :capsule, x = collect(φs), y = collect(θs), index = idx, elems = obs,
                xlabel = "φ (°)", ylabel = "θ (°)",
                title = "Capsule incident x-ray flux (W/cm²)")
    end
    return _foil_lookup(t, foil, npix)
end

const _FOIL_LOOKUPS = WeakKeyDict{Target,Dict{Tuple{Symbol,Int},Any}}()

# Return the raster lookup of foil `foil` (a part or component name of `t`) for the foil
# map, or `nothing` without that foil. The lookup is `(; kind = :foil, foil, front, back,
# title)`, with one raster per foil side (`_foil_raster`). The result is stored per target.
function _foil_lookup(t::Target, foil::Union{Nothing,Symbol}, npix::Integer = 100)
    _has_part(t, foil) || return nothing
    key = (foil, Int(npix))
    lk = lock(() -> get(get(_FOIL_LOOKUPS, t, Dict{Tuple{Symbol,Int},Any}()), key, missing), _STL_LOCK)
    lk === missing || return lk
    front, back = _foil_raster(t, foil, 1, npix), _foil_raster(t, foil, -1, npix)
    lk = front === nothing && back === nothing ? nothing :
         (; kind = :foil, foil, front, back, title = "Foil laser irradiance (W/cm²)")
    lock(() -> get!(() -> Dict{Tuple{Symbol,Int},Any}(), _FOIL_LOOKUPS, t)[key] = lk, _STL_LOCK)
    return lk
end

# Return the raster of one side of foil `foil`: the exposed-layer element
# (`Briareus.foil_layer`) nearest each pixel. A cylinder foil is unrolled into arc length
# and axial position. Any other foil is seen along the layer's mean normal. A foil that
# faces along a chamber axis is mapped in the two other chamber coordinates, and a foil
# in another direction is mapped in `u` and `v` about its centroid, with `v` along the
# chamber `z` projected on the foil plane. The result is `nothing` when the side has no
# elements, or when a foil that is not a cylinder curves through more than about a half
# turn, which no single view shows.
function _foil_raster(t::Target, foil::Symbol, side::Integer, npix::Integer)
    es = _foil_face(t, foil, side)
    isempty(es) && return nothing
    A = t.elem_area[es]
    pad = sqrt(sum(A) / length(A)) / 2                    # half an element
    cyl = _foil_cylinder(t, es)
    if cyl !== nothing
        # A cylinder is unrolled, starting after the widest gap between its elements.
        e1 = normalize(cross(cyl.axis, abs(cyl.axis[1]) < 0.9 ? Vec3(1, 0, 0) : Vec3(0, 1, 0)))
        e2 = cross(cyl.axis, e1)
        rel = [t.elem_centroid[e] - cyl.origin for e in es]
        φ = [mod2pi(atan(dot(r, e2), dot(r, e1))) for r in rel]
        order = sortperm(φ)
        gaps = [mod2pi(φ[order[mod1(k + 1, length(order))]] - φ[order[k]]) for k in eachindex(order)]
        length(order) == 1 && (gaps[1] = 2π)
        φ0 = φ[order[mod1(argmax(gaps) + 1, length(order))]]
        us = [cyl.radius * mod2pi(a - φ0) for a in φ]
        vs = [dot(r, cyl.axis) for r in rel]
        index, x, y = _face_raster(us, vs, npix; pad)
        return (; x, y, index, elems = es, xlabel = "arc length (mm)", ylabel = "axial position (mm)")
    end
    m = sum(A .* t.elem_normal[es]) / sum(A)
    norm(m) > 0.3 || return nothing
    n = normalize(m)
    k = findfirst(i -> abs(n[i]) > 1 - 1e-9, 1:3)
    if k === nothing
        a = abs(n[3]) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        v = normalize(a - dot(a, n) * n)
        u = cross(v, n)
        c0 = sum(A .* t.elem_centroid[es]) / sum(A)
        us = [dot(t.elem_centroid[e] - c0, u) for e in es]
        vs = [dot(t.elem_centroid[e] - c0, v) for e in es]
        xlabel, ylabel = "u (mm)", "v (mm)"
    else
        i, j = setdiff(1:3, k)
        us = [t.elem_centroid[e][i] for e in es]
        vs = [t.elem_centroid[e][j] for e in es]
        xlabel, ylabel = string("xyz"[i], " (mm)"), string("xyz"[j], " (mm)")
    end
    index, x, y = _face_raster(us, vs, npix; pad)
    return (; x, y, index, elems = es, xlabel, ylabel)
end

# Return the cylinder that elements `es` of `t` lie on when they all belong to one
# component with a cylinder surface, as a curved foil does, or `nothing` otherwise.
function _foil_cylinder(t::Target, es)
    k = t.elem_comp[first(es)]
    s = t.components[k].surface
    return s isa CylinderSurface && all(e -> t.elem_comp[e] == k, es) ? s : nothing
end

const _FOIL_FACES = WeakKeyDict{Target,Dict{Symbol,Any}}()

# Return the elements on side `side` (1 front, -1 back) of foil `foil`: its exposed layer
# on that side (`Briareus.foil_layer`). Both layers are stored per target.
function _foil_face(t::Target, foil::Symbol, side::Integer)
    faces = lock(() -> get(get(_FOIL_FACES, t, Dict{Symbol,Any}()), foil, nothing), _STL_LOCK)
    if faces === nothing
        faces = (foil_layer(t, foil; side = 1), foil_layer(t, foil; side = -1))
        lock(() -> get!(() -> Dict{Symbol,Any}(), _FOIL_FACES, t)[foil] = faces, _STL_LOCK)
    end
    return side == 1 ? faces[1] : faces[2]
end

# Return the side of foil `foil` that the foil analyses use: 1 for the front, or -1 for
# the back when the foil's back face absorbs more laser power in `power` (per element of
# `t`). The laser reaches either face of a two-sided foil or a thin CAD slab.
function _foil_side(t::Target, foil::Union{Nothing,Symbol}, power::AbstractVector)
    _has_part(t, foil) || return 1
    front = sum(power[_foil_face(t, foil, 1)]; init = 0.0)
    back = sum(power[_foil_face(t, foil, -1)]; init = 0.0)
    return back > front ? -1 : 1
end

# Return the foil map of evaluation `ev` for foil `foil`: the absorbed laser irradiance
# over the lit side of the foil (`_foil_side`), or `nothing` without a foil map.
function _foil_map(ev::Evaluation, foil::Union{Nothing,Symbol})
    t = ev.scenario.target
    lk = _foil_lookup(t, foil)
    lk === nothing && return nothing
    f = _foil_side(t, foil, ev.deposition.element) == 1 ? lk.front : lk.back
    f === nothing && return nothing
    vals = to_Wcm2.(ev.deposition.element[f.elems] ./ t.elem_area[f.elems])
    return (; lk.kind, f.x, f.y, values = vals[f.index], f.xlabel, f.ylabel, lk.title)
end

# The element (index into `us`, `vs`, its in-plane coordinates) nearest each pixel of an
# `npix × npix` raster over their extent padded by half an element, and the raster's axes.
function _face_raster(us, vs, npix::Integer; pad = nothing)
    ulo, uhi = extrema(us)
    vlo, vhi = extrema(vs)
    pad === nothing && (pad = max(uhi - ulo, vhi - vlo) / (2 * sqrt(length(us))))
    xs = range(ulo - pad, uhi + pad; length = npix)
    ys = range(vlo - pad, vhi + pad; length = npix)
    idx = Matrix{Int}(undef, npix, npix)
    for (j, y) in enumerate(ys), (i, x) in enumerate(xs)
        idx[i, j] = argmin(k -> (us[k] - x)^2 + (vs[k] - y)^2, eachindex(us))
    end
    return idx, collect(xs), collect(ys)
end

# Whether elements `es` of `t` make a flat face: every one facing the first's way (a
# rectangle, a disk, a cap). The one rule for a flat observed face: a scenario's
# (`_observed_flat`) and the design's (`observed_flat`, on the built target).
function _flat_face(t::Target, es)
    isempty(es) && return false
    n = t.elem_normal[first(es)]
    return all(e -> dot(t.elem_normal[e], n) > 1 - 1e-9, es)
end

# Whether a scenario observes a flat face instead of a capsule.
_observed_flat(s::Scenario) = _flat_face(s.target, s.observed)

# A flat observed face's incident x-ray flux `H` (TW/mm²) over its elements: mean, peak
# and lowest (W/cm²) and the RMS nonuniformity; `nothing` without one.
function _face_stats(s::Scenario, sol)
    (sol === nothing || !_observed_flat(s)) && return nothing
    es = s.observed
    H = sol.H[es]
    A = s.target.elem_area[es]
    mean = sum(H .* A) / sum(A)
    return (; mean = to_Wcm2(mean), peak = to_Wcm2(maximum(H)), low = to_Wcm2(minimum(H)),
            rms = mean > 0 ? rms_nonuniformity(H, A) : NaN)
end

"""
    flux_map(dr::DriveState) -> Union{Nothing,NamedTuple}

The flux map of the latest evaluation: `(; kind, x, y, values, xlabel, ylabel,
title)` with `values[i, j]` at `(x[i], y[j])` in W/cm² — capsule incident x-ray flux
over polar angle θ and azimuth φ (degrees) for a hohlraum, absorbed laser irradiance
over the foil face for a foil. `nothing` before an evaluation or for targets with
neither.
"""
flux_map(dr::DriveState) = dr.result[] === nothing ? nothing : dr.result[].map

"""
    foil_map(dr::DriveState) -> Union{Nothing,NamedTuple}

Return the active foil's map from the latest evaluation, in the form of
[`flux_map`](@ref): the absorbed laser irradiance (W/cm²) over the foil, seen along the
foil's mean normal. The map shows the foil side that absorbs more laser power, and only
the exposed layer of a thin CAD slab (`Briareus.foil_layer`). A design with an observed
capsule and a foil has both maps. The result is `nothing` before an evaluation or
without a foil.
"""
foil_map(dr::DriveState) = dr.result[] === nothing ? nothing : dr.result[].foil_map

# The capsule flux comes from the drive's radiosity solution (`ev.flux` would solve for
# the full flux response, which only repeated evaluations repay).
function _flux_map(lk, ev::Evaluation, sol)
    lk === nothing && return nothing
    lk.kind === :foil && return _foil_map(ev, lk.foil)
    vals = to_Wcm2.(sol.H[ev.scenario.observed])
    return (; lk.kind, lk.x, lk.y, values = vals[lk.index], lk.xlabel, lk.ylabel, lk.title)
end

# ---------------------------------------------------------------- evaluation

# Evaluate beams on a scenario, computing the deposition, radiosity, modes, power
# accounting, and map. `ratio` is `nothing` or the unconverted power fractions per beam,
# `(; omega1, omega2)` as vectors, deposited with `colors`. The `UnconvertedColor`s give
# the footprints and the absorption and x-ray conversion relative to 3ω.
#
# With unconverted light, the evaluation's deposition is the absorbed power of every
# color, which the laser coloring, power accounting, and back-side losses display;
# `unconverted_deposition` has already applied each color's `absorption`. The x-ray source
# is kept per color. The 3ω power uses the material conversion, and each unconverted color
# uses the material conversion at that color's absorbed flux times the color's
# `conversion`, as `solve`'s `unconverted` keyword expects. The evaluation's capsule flux
# goes through the scenario's linear response with the equivalent 3ω power P₃ + Σ c P_c.
# This is exact, because that response contains only intensity-independent conversions.
#
# `cavities` lists the hohlraum cavities (`cavity_walls`), and `cad` the CAD wall parts
# (`_cad_walls`), for the per-cavity wall temperatures (`_cavity_rows`). `walls` lists the
# wall components (`wall_components`), and `cavity` is whether the drive runs on a cavity.
# Both serve the check for a shielded observed surface (`_shielding`).
function _evaluate_drive(s::Scenario, beams, lookup, spot_radius::Real; ratio = nothing,
                         colors = nif_unconverted(), foil = _lookup_foil(lookup), cavities = (),
                         cad = (), walls = (), cavity::Bool = false)
    t0 = time()
    ev = evaluate(s, beams)
    uc = nothing
    P3 = ev.deposition.element                       # the 3ω absorbed power
    sol_kw = (;)                                     # the solve's unconverted sources
    if ratio !== nothing
        u = unconverted_deposition(s.target, beams; ratio, colors)
        d = ev.deposition
        tot = Deposition(d.element .+ u.omega1.element .+ u.omega2.element,
                         d.backside .+ u.omega1.backside .+ u.omega2.backside,
                         d.per_beam .+ u.omega1.per_beam .+ u.omega2.per_beam,
                         d.delivered + u.omega1.delivered + u.omega2.delivered)
        conv = Dict(c.name => c.conversion for c in colors)
        source = d.element .+ conv[:omega1] .* u.omega1.element .+ conv[:omega2] .* u.omega2.element
        flux = Briareus.GUIAPI.has_radiation(s) ? Briareus.GUIAPI.observed_flux(s, source) : nothing
        ev = Evaluation(s, ev.beams, ev.effective, tot, Ref{Union{Nothing,Vector{Float64}}}(flux))
        share(x, h) = (; absorbed = sum(x.per_beam), delivered = x.delivered, conversion = conv[h])
        uc = (; omega1 = share(u.omega1, :omega1), omega2 = share(u.omega2, :omega2), u.skipped)
        sol_kw = (; unconverted = u)               # `u` carries its colors
    end
    sol = s.model === nothing ? nothing : solve(s.model, P3; sol_kw...)
    modes = NamedTuple[]
    mean = NaN
    face = _face_stats(s, sol)
    if _has_modes(ev)
        c = flux_ylm(ev; lmax = maximum(MODE_DEGREES))
        a = flux_moments(ev; lmax = maximum(MODE_DEGREES))
        mean = a[1]
        modes = [(; l, epsilon = mode_amplitude(c, l), legendre = a[l+1] / a[1]) for l in MODE_DEGREES]
    elseif face !== nothing
        mean = face.mean / to_Wcm2(1.0)                  # back to TW/mm²
    end
    fmap = _foil_map(ev, foil)
    map = _lookup_foil(lookup) === foil && foil !== nothing ? fmap : _flux_map(lookup, ev, sol)
    return DriveResult(ev, sol, modes, mean, power_rows(ev), _spot_stats(ev, spot_radius, foil),
                       map, time() - t0, uc, face, _cavity_rows(s, sol, cavities, cad), fmap,
                       _shielding(s, sol, mean, walls; cavity))
end

"""
The share of the walls' mean incident x-ray flux below which [`drive_notes`](@ref) reports
a shielded observed surface. The value is an engineering default. A capsule inside a
hohlraum receives about the walls' mean flux, and an observed face at an open end
receives a large share of it. A surface that receives less than a tenth of it is likely
shielded by a part that the beams barely heat, such as an opaque capsule tent.
"""
const SHIELD_FLUX_SHARE = 0.1

# The most observed elements and wall elements, sampled evenly, between which
# `_shielding` casts rays.
const _SHIELD_SAMPLES = 64

# Return the shielding of the observed surface of drive `s` with solution `sol`
# (`DriveResult.shielding`) when its mean incident flux `mean` (TW/mm²) is below
# `SHIELD_FLUX_SHARE` of the mean incident flux on the components `walls`. Rays from
# observed elements toward wall elements, on the radiating side of each observed element,
# are cast in the drive's target. That target contains the obstacles outside a cavity and
# excludes translucent films. A part other than a wall or the observed surface that a ray
# intercepts first counts as shielding. The result is `nothing` when the surface receives
# more flux, or when the drive has no solution, observed surface, or walls.
function _shielding(s::Scenario, sol, mean::Real, walls; cavity::Bool = false)
    (sol === nothing || isempty(s.observed) || !(mean >= 0)) && return nothing
    t = s.target
    wset = Set{Symbol}(walls)
    we = [e for e in 1:nelements(t) if t.components[t.elem_comp[e]].name in wset]
    isempty(we) && return nothing
    Hw = sum(sol.H[we] .* t.elem_area[we]) / sum(t.elem_area[we])
    (Hw > 0 && mean < SHIELD_FLUX_SHARE * Hw) || return nothing
    obs = s.observed
    clear = union(Set(t.components[t.elem_comp[e]].part for e in obs),
                  Set(t.components[t.elem_comp[e]].part for e in we))
    sample(v) = v[unique!(round.(Int, range(1, length(v); length = min(_SHIELD_SAMPLES, length(v)))))]
    hits = Dict{Symbol,Int}()
    cast = 0
    lift = 1e-6 * t.scale
    for e in sample(obs), w in sample(we)
        o, n = t.elem_centroid[e], t.elem_normal[e]
        d = t.elem_centroid[w] - o
        dot(d, n) > 0 || continue
        cast += 1
        _, tri = Briareus.closest_hit(t.bvh, o + lift * n, d, 1 - 1e-6)
        tri == 0 && continue
        p = t.components[t.tri_comp[tri]].part
        p in clear || (hits[p] = get(hits, p, 0) + 1)
    end
    parts = sort!([(p, k / max(cast, 1)) for (p, k) in hits]; by = x -> -x[2])
    return (; share = mean / Hw, parts, cavity)
end

# The cavities of the drive scenario `s`, as `name => wall elements` of its target, in the
# form that core `drive_history`'s `cavities` accepts. The hohlraum cavities of `cavities`
# (`cavity_walls`: part => wall pieces) come first, each with the wall pieces that the
# target has (a CAD cavity selection may leave some out). The cavities that the CAD wall
# parts `cad` bound follow (`_cad_cavities`).
function _drive_cavities(s::Scenario, cavities, cad = ())
    t = s.target
    names = Set(component_names(t))
    out = Pair{Symbol,Vector{Int}}[]
    for (p, ws) in cavities
        own = Symbol[w for w in ws if w in names]
        isempty(own) || push!(out, p => elements(t, own...))
    end
    append!(out, _cad_cavities(t, cad))
    return out
end

# Each cavity's wall flux (TW/mm²) and temperature (eV) in solution `sol`: `(; name, flux,
# Tr)` rows for the cavities of `_drive_cavities`, none without a solution.
function _cavity_rows(s::Scenario, sol, cavities, cad = ())
    sol === nothing && return NamedTuple[]
    t = s.target
    rows = NamedTuple[]
    for (p, es) in _drive_cavities(s, cavities, cad)
        flux = sum(sol.H[es] .* t.elem_area[es]) / sum(t.elem_area[es])
        push!(rows, (; name = p, flux, Tr = radiation_temperature(flux)))
    end
    return rows
end

# Engineering defaults for finding the cavity of a CAD wall part (`_cad_cavities`). Seen
# from the center of the part, at most `_CAD_CAVITY_ESCAPE` of the directions may be open.
# The enclosure around the center must also keep at least `_CAD_CAVITY_SHARE` of the part's
# area. A closed CAD shell has as much area outside as inside, so its inside is about half
# of it, and a plate or a hardware part fails one of the two tests.
const _CAD_CAVITY_ESCAPE = 0.5
const _CAD_CAVITY_SHARE = 0.25

# The latest result of `_cad_cavities`, kept for the same target and wall parts. The
# enclosure selections take a second or more on a CAD target, and every evaluation of the
# drive asks again.
const _CAD_CAVITIES = Ref{Any}(nothing)
const _CAD_CAVITIES_LOCK = ReentrantLock()

# Return the cavities that the CAD wall parts `walls` bound in target `t`, as
# `name => wall elements`. A CAD part is often a closed solid, such as a halfraum shell
# with its inner and outer faces, so the outer faces must not count in the cavity's wall
# temperature. For each part in turn, the free space around the center of its bounding
# box is selected with `enclosure` (bounded by twice the box diagonal). When that space
# is a cavity (`_CAD_CAVITY_ESCAPE`, `_CAD_CAVITY_SHARE`), its walls are the elements of
# the wall parts that the selection keeps. The cavity is named after the part. A later
# part whose area is already that much in a cavity belongs to it and adds no cavity. A
# later part whose center an earlier cavity's walls see adds its elements to that cavity.
# A part whose center lies in solid material or open space bounds no cavity.
function _cad_cavities(t::Target, walls)
    out = Pair{Symbol,Vector{Int}}[]
    isempty(walls) && return out
    key = (t, Tuple(walls))
    return lock(_CAD_CAVITIES_LOCK) do
        m = _CAD_CAVITIES[]
        m !== nothing && m[1][1] === t && m[1][2] == key[2] && return m[2]
        wset = Set{Symbol}(walls)
        part = [t.components[t.elem_comp[e]].kind === :surface ? t.components[t.elem_comp[e]].part : Symbol("")
                for e in 1:nelements(t)]
        inwall = [p in wset for p in part]
        owner = zeros(Int, nelements(t))                # the cavity of each wall element
        A = t.elem_area
        for w in walls
            es = findall(==(w), part)
            isempty(es) && continue
            total = sum(A[es])
            sum(A[e] for e in es if owner[e] > 0; init = 0.0) >= _CAD_CAVITY_SHARE * total && continue
            lo = reduce((a, b) -> min.(a, b), (t.elem_centroid[e] for e in es))
            hi = reduce((a, b) -> max.(a, b), (t.elem_centroid[e] for e in es))
            enc = try
                enclosure(t, (lo + hi) / 2; radius = 2 * max(norm(hi - lo), sqrt(total)))
            catch err
                err isa ArgumentError || rethrow()
                continue                                # the center is in solid material
            end
            enc.escape <= _CAD_CAVITY_ESCAPE || continue
            sum(A[e] for e in es if enc.kept[e]; init = 0.0) >= _CAD_CAVITY_SHARE * total || continue
            c = (lo + hi) / 2
            # The selection can pass narrow gaps into a neighboring volume, such as a tube
            # beside a halfraum's open end, so the walls are the selected faces that see
            # the center.
            cav = [e for e in 1:nelements(t) if enc.kept[e] && inwall[e] && owner[e] == 0 && _sees(t, e, c)]
            # A part whose center the walls of an earlier cavity see lies in that cavity,
            # as a ring at a halfraum's entrance hole does, and its selected elements
            # join it. The selection itself can reach other cavities through narrow gaps,
            # so it does not decide.
            k = findfirst(j -> _sees(t, last(out[j]), c), eachindex(out))
            if k === nothing
                push!(out, w => cav)
                owner[cav] .= length(out)
            else
                mine = filter(e -> part[e] === w, cav)
                owner[mine] .= k
                out[k] = first(out[k]) => sort!(vcat(last(out[k]), mine))
            end
        end
        _CAD_CAVITIES[] = (key, out)
        out
    end
end

# Return whether point `p` is visible from the front of element `e` of `t`.
function _sees(t::Target, e::Integer, p)
    o = t.elem_centroid[e] + 1e-6 * t.scale * t.elem_normal[e]
    d = p - o
    L = norm(d)
    dot(d, t.elem_normal[e]) > 0 || return false
    _, tri = Briareus.closest_hit(t.bvh, o, d / L, L)
    return tri == 0
end

# Return whether point `p` is visible from the front of any of the elements `es` of `t`,
# testing at most 256 of them, evenly spaced in the list.
_sees(t::Target, es::AbstractVector, p) =
    any(e -> _sees(t, e, p), es[unique!(round.(Int, range(1, length(es); length = min(256, length(es)))))])

"""
    unconverted_summary(res::DriveResult) -> String

The unconverted light's share of the drive in a line (absorbed and delivered 1ω and 2ω
power), `""` when none takes part.
"""
function unconverted_summary(res::DriveResult)
    u = res.unconverted
    u === nothing && return ""
    parts = String[]
    for (name, x) in (("1ω", u.omega1), ("2ω", u.omega2))
        x.delivered > 0 && push!(parts, @sprintf("%s: %.4g of %.4g TW absorbed", name, x.absorbed, x.delivered))
    end
    isempty(u.skipped) || push!(parts, counted(length(u.skipped), "beam") * " without a footprint omitted")
    return _nobreak("unconverted light: " * join(parts, ", "))
end

"""
    power_rows(ev::Evaluation; minor = 1e-3) -> Vector{NamedTuple}

Return the laser power accounting rows `(; name, power, fraction)` (TW, and fraction of
the delivered power) that `Briareus.report` lists. The rows give each part's absorbed
power and back-side (outside) loss in target order, named as in the model tree. Rows
below `minor` × the delivered power are summed on one row, such as "16 surfaces < 0.1%",
which counts the parts, pieces, and outside faces that it sums. The last row is the residual,
delivered less absorbed and clipped power, when it is not below that fraction. A positive
residual is `missed`, light that misses every surface. A negative residual is
`quadrature excess`, where the deposition quadrature counts more power than the beams
deliver.
"""
function power_rows(ev::Evaluation; minor::Real = 1e-3)
    t = ev.scenario.target
    d = ev.deposition
    P = d.delivered
    frac(v) = P > 0 ? v / P : 0.0
    # by part (the drive's fitted pieces summed), but each piece of a part made in pieces
    # (a hohlraum part's wall, caps, …) on a separate row, as the model tree lists them
    cp = merge(component_power(d, t), component_power(d, t; by = :component))
    ps, labels = Symbol[], String[]
    several = length(unique(c.part for c in t.components if _is_piece(c))) > 1
    for c in t.components
        c.kind === :aperture && continue
        n = _is_piece(c) ? c.name : c.part
        n in ps && continue
        push!(ps, n)
        push!(labels, !_is_piece(c) ? component_label(n) :
                      several ? String(c.part) * " ▸ " * piece_label(n, c.part) : piece_label(n, c.part))
    end
    parts = Tuple{String,Float64}[(l, get(cp, p, 0.0)) for (p, l) in zip(ps, labels)]
    for (p, l) in zip(ps, labels)
        k = Symbol(p, :_outside)
        haskey(cp, k) && push!(parts, (l * " (outside)", cp[k]))
    end
    rows = NamedTuple[]
    small = 0
    rest = 0.0
    for (name, v) in parts
        if abs(v) < minor * P
            small += 1
            rest += v
        else
            push!(rows, (; name, power = v, fraction = frac(v)))
        end
    end
    # The summed rows are parts, pieces, and outside faces, so their count is of surfaces.
    small > 0 && push!(rows, (; name = string(small, small == 1 ? " surface" : " surfaces", " < ",
                                              _pct_text(minor)), power = rest, fraction = frac(rest)))
    m = get(cp, :missed, 0.0)
    abs(m) < minor * P ||
        push!(rows, (; name = m > 0 ? "missed" : "quadrature excess", power = m, fraction = frac(m)))
    return rows
end

# A fraction as a percentage without trailing zeros; 1e-3 gives "0.1%".
_pct_text(x::Real) = _nobreak(string(round(100x; sigdigits = 3), "%"))

# Text with a no-break space before each unit and after each mode symbol (ε₂), so that a
# wrapped line keeps each number with its unit and symbol.
_nobreak(s::AbstractString) = replace(s, r"(?<=ε[₀-₉]) | (?=%|W/cm²|eV|mm|TW)" => string(Char(0xa0)))

# Return the spot of foil `foil` (a part or component name of `t`) on `side`: the elements
# of the exposed layer within `radius` of `center`, as `Briareus.FoilIrradiance` selects
# them. By default `center` is the layer's center (`Briareus.foil_center`). The result is
# `nothing` without that foil or such elements.
function _spot_elements(t::Target, foil::Union{Nothing,Symbol}, radius::Real, side::Integer = 1;
                        center = nothing)
    _has_part(t, foil) || return nothing
    front = _foil_face(t, foil, side)
    isempty(front) && return nothing
    c0 = center === nothing ? foil_center(t, front) : center
    es = [e for e in front if norm(t.elem_centroid[e] - c0) <= radius]
    return isempty(es) ? nothing : es
end

# Return the center of the laser spot on side `side` of foil `foil`: the layer element
# nearest the centroid of the absorbed power `power` (per element of `t`), or `nothing`
# for an unlit side. A ring has no elements near its center, and its spot statistics are
# taken about this point.
function _spot_center(t::Target, foil::Symbol, side::Integer, power::AbstractVector)
    front = _foil_face(t, foil, side)
    P = power[front]
    sum(P) > 0 || return nothing
    c = sum(P .* t.elem_centroid[front]) / sum(P)
    return t.elem_centroid[front[argmin([norm(t.elem_centroid[e] - c) for e in front])]]
end

# Irradiance of foil `foil` (a part or component name) within `radius` of its center, on
# the side that absorbs more laser power (`_foil_side`): mean, peak (W/cm²) and RMS
# nonuniformity; `nothing` without that foil. A ring has no elements near its center, and
# its statistics are taken about the laser spot's center (`_spot_center`).
function _spot_stats(ev::Evaluation, radius::Real, foil::Union{Nothing,Symbol})
    t = ev.scenario.target
    side = _foil_side(t, foil, ev.deposition.element)
    es = _spot_elements(t, foil, radius, side)
    if es === nothing && _has_part(t, foil)                   # a ring
        center = _spot_center(t, foil, side, ev.deposition.element)
        center === nothing || (es = _spot_elements(t, foil, radius, side; center))
    end
    es === nothing && return nothing
    I = ev.deposition.element[es] ./ t.elem_area[es]
    Ae = t.elem_area[es]
    mean = sum(I .* Ae) / sum(Ae)
    return (; radius = Float64(radius), mean = to_Wcm2(mean), peak = to_Wcm2(maximum(I)),
            rms = mean > 0 ? rms_nonuniformity(I, Ae) : NaN,
            fraction = sum(ev.deposition.element[es]) / ev.deposition.delivered)
end

"""
    element_values(res::DriveResult, field::Symbol) -> Vector{Float64}

Per-element values (W/cm²) of one of [`DRIVE_FIELDS`](@ref); `NaN` where the field
is undefined (apertures for the laser field; every element without a radiation
model).
"""
function element_values(res::DriveResult, field::Symbol)
    ev = res.evaluation
    t = ev.scenario.target
    if field === :laser
        v = to_Wcm2.(laser_flux(ev.deposition, t))
        for e in 1:nelements(t)
            t.components[t.elem_comp[e]].kind === :aperture && (v[e] = NaN)
        end
        return v
    end
    field in DRIVE_FIELDS || throw(ArgumentError("field must be one of $DRIVE_FIELDS"))
    res.solution === nothing && return fill(NaN, nelements(t))
    return to_Wcm2.(field === :radiosity ? res.solution.B : res.solution.H)
end

"""
    drive_summary(res::DriveResult; short = false) -> String

Return the drive as one line of text. The contents depend on the observed surface:

- capsule: mean flux, radiation temperature, and ε₂/ε₄, followed by the foil spot when
  the design also has a lit foil
- flat observed face: mean flux, radiation temperature, and nonuniformity
- foil: spot irradiance and nonuniformity
- none of these: delivered power and the wall radiation temperature of the first
  hohlraum part (`cavities`), or, without hohlraum walls, the radiation temperature that
  corresponds to the area-mean incident flux over all surfaces

With `short = true`, the function returns the model tree's detail instead, which gives
one of these values:

- capsule radiation temperature and ε₂
- observed-face radiation temperature and nonuniformity
- foil spot nonuniformity
- the wall Tr, or the all-surface Tr without hohlraum walls

A quantity that is undefined, such as the nonuniformity of a surface that receives no
flux, appears as an en dash. [`drive_notes`](@ref) returns the cause of such a result.
"""
function drive_summary(res::DriveResult; short::Bool = false)
    if res.face !== nothing
        f = res.face
        Tr = radiation_temperature(res.mean_flux)
        short && return _nobreak(@sprintf("Tr %.0f eV, RMS %s", Tr, _pct_or_dash(f.rms)))
        return _nobreak(@sprintf("observed face %s W/cm² (Tr %.0f eV), RMS %s, %s to %s W/cm²",
                                 _wcm2(res.mean_flux), Tr, _pct_or_dash(f.rms), _wcm2(f.low / to_Wcm2(1.0)),
                                 _wcm2(f.peak / to_Wcm2(1.0))))
    end
    if short && (!isempty(res.modes) || res.spot !== nothing)
        isempty(res.modes) && return _nobreak("spot RMS " * _pct_or_dash(res.spot.rms))
        e2 = only(r.epsilon for r in res.modes if r.l == 2)
        return _nobreak(@sprintf("Tr %.0f eV, ε₂ %s", radiation_temperature(res.mean_flux), _pct_or_dash(e2, 2)))
    end
    if !isempty(res.modes)
        m = Dict(r.l => r.epsilon for r in res.modes)
        text = @sprintf("capsule %s W/cm² (Tr %.0f eV), ε₂ %s, ε₄ %s",
                        _wcm2(res.mean_flux), radiation_temperature(res.mean_flux),
                        _pct_or_dash(get(m, 2, NaN), 2), _pct_or_dash(get(m, 4, NaN), 2))
        # a lit backlighter foil beside the capsule
        s = res.spot
        s !== nothing && s.mean > 0 &&
            (text *= @sprintf("; foil spot %.3g W/cm², RMS %s", s.mean, _pct_or_dash(s.rms)))
        return _nobreak(text)
    elseif res.spot !== nothing
        s = res.spot
        return _nobreak(@sprintf("spot %.3g W/cm², RMS %s, %s of the power in r ≤ %.2g mm",
                                 s.mean, _pct_or_dash(s.rms), _pct_or_dash(s.fraction, 0), s.radius))
    end
    # Without an observed surface, as in shock tubes, opacity-sample halfraums, and CAD
    # targets whose capsule has no role, the x-ray drive is the wall temperature. Without
    # hohlraum walls, it is the temperature of the mean flux on every surface.
    d = res.evaluation.deposition
    res.solution === nothing &&
        return _nobreak(@sprintf("%.4g TW delivered (laser only, no x-ray drive)", d.delivered))
    if isempty(res.cavities)
        Tr = radiation_temperature(_mean_surface_flux(res.solution))
        short && return _nobreak(@sprintf("all-surface Tr %.0f eV", Tr))
        return _nobreak(@sprintf("%.4g TW delivered, Tr %.0f eV from the mean flux on all surfaces", d.delivered, Tr))
    end
    c = first(res.cavities)
    short && return _nobreak(@sprintf("wall Tr %.0f eV", c.Tr))
    return _nobreak(@sprintf("%.4g TW delivered, wall Tr %.0f eV on %s", d.delivered, c.Tr, c.name))
end

# Return the area-mean incident x-ray flux (TW/mm²) on the surfaces in solution `sol`,
# excluding apertures.
function _mean_surface_flux(sol)
    t = sol.model.target
    es = [e for e in 1:nelements(t) if t.components[t.elem_comp[e]].kind !== :aperture]
    A = t.elem_area[es]
    return sum(sol.H[es] .* A) / sum(A)
end

"""
    surface_mean_text(res::DriveResult) -> String

Return the area-mean incident x-ray flux on every surface except apertures, with its
radiation temperature, for a drive that reports neither an observed surface, a foil spot,
nor a hohlraum wall. The text is empty for any other drive and for a drive without x-rays.
"""
function surface_mean_text(res::DriveResult)
    (res.solution === nothing || !isempty(res.modes) || res.face !== nothing || res.spot !== nothing ||
     !isempty(res.cavities)) && return ""
    H = _mean_surface_flux(res.solution)
    return _nobreak(@sprintf("%s W/cm², Tr %.1f eV", _wcm2(H), radiation_temperature(H)))
end

"""
    delivered_text(res::DriveResult) -> String

Return the laser power that the drive delivers, split by color. The 3ω power is the
power of the enabled beams, the total in the beam table. Unconverted 1ω and 2ω light
([`set_unconverted_ratio!`](@ref)) adds to it, so the delivered total can exceed the beam
table's total.
"""
function delivered_text(res::DriveResult)
    P = res.evaluation.deposition.delivered
    u = res.unconverted
    colors = String[]
    if u !== nothing
        for (name, x) in (("1ω", u.omega1), ("2ω", u.omega2))
            x.delivered > 0 && push!(colors, @sprintf("%.4g TW at %s", x.delivered, name))
        end
    end
    isempty(colors) && return _nobreak(@sprintf("%.4g TW delivered at 3ω by the enabled beams", P))
    extra = u.omega1.delivered + u.omega2.delivered
    return _nobreak(@sprintf("%.4g TW delivered: %.4g TW at 3ω from enabled beams, plus ",
                             P, P - extra) * join(colors, " and ") * " unconverted")
end

"""
The share of the delivered laser power above which [`drive_notes`](@ref) reports a loss:
power absorbed on outside faces, which do not radiate, power absorbed by parts without
a role, or power that misses every surface. The value is an engineering default. It
lies well above the usual entrance-hole clipping of a hohlraum design, so a note points
to a likely setup error.
"""
const DRIVE_NOTE_SHARE = 0.2

"""
    drive_notes(res::DriveResult; observed = nothing, roled = nothing, cavity = false) -> Vector{NamedTuple}

Return plain-language notes on the drive result `res`, as rows `(; text, short)`. `text`
contains two sentences for the Drive pane: the first states a fact, and the second
names the cause or a remedy. `short` is a phrase for the model tree. `observed` is the
design's observed surface ([`observed_name`](@ref)), or `nothing`. `roled` is the set of
parts that have a role or are hohlraums ([`roled_parts`](@ref)), or `nothing` to skip
the note on parts without a role. `cavity` is `true` for a drive on the cavity around a
point, which adds clearing it to the remedies for a cavity without flux. The
notes cover these cases:

- a drive with x-rays but neither an observed surface nor a foil, which therefore reports
  no flux on a capsule or sample
- an observed surface that receives no x-ray flux
- an observed surface whose mean flux is below [`SHIELD_FLUX_SHARE`](@ref) of the walls'
  mean incident flux, naming the parts that lie between them (`DriveResult.shielding`)
- a cavity (`DriveResult.cavities`) without x-ray flux, such as a sealed package around
  the cavity point that no beam reaches
- more than [`DRIVE_NOTE_SHARE`](@ref) of the delivered laser power absorbed on outside
  faces, which do not radiate, naming the parts that absorb the most
- more than that share absorbed by parts without a role, naming the parts that absorb
  the most
- more than that share of the delivered power intersecting no surface
"""
function drive_notes(res::DriveResult; observed::Union{Nothing,Symbol} = nothing,
                     roled::Union{Nothing,AbstractSet{Symbol}} = nothing, cavity::Bool = false)
    notes = @NamedTuple{text::String, short::String}[]
    ev = res.evaluation
    s = ev.scenario
    d = ev.deposition
    xray = res.solution !== nothing
    shield = _shield_note(res.shielding)
    if xray && observed === nothing && res.spot === nothing
        push!(notes, (; text = "No part has the Observed role, so the drive reports no flux on a capsule or sample. " *
                               "To compute the flux on a surface, select the part and set Role to Observed in Properties.",
                      short = "no observed surface"))
    elseif xray && !isempty(s.observed) && !(res.mean_flux > 0)
        push!(notes, shield === nothing || isempty(res.shielding.parts) ?
                     (; text = _NO_FLUX_NOTE, short = "no flux on the observed surface") : shield)
    elseif xray && shield !== nothing
        push!(notes, shield)
    end
    # A flux below 1e-6 of the largest is round-off in compressed view factors.
    Hmax = xray ? maximum(res.solution.H; init = 0.0) : 0.0
    dark = [String(c.name) for c in res.cavities if !(c.flux > 1e-6 * Hmax)]
    if !isempty(dark)
        which = length(dark) == 1 ? "The cavity of $(only(dark)) receives" : "The cavities of $(_and_list(dark)) receive"
        push!(notes, (; text = which * " no x-ray flux, because no laser light reaches " *
                               (length(dark) == 1 ? "it" : "them") * ". Check the aim points in the Beams table." *
                               (cavity ? " If the beams drive a different cavity, clear Cavity around a point on " *
                                         "the Drive page." : ""),
                      short = "no flux in the cavity of " * join(dark, ", ")))
    end
    P = d.delivered
    P > 0 || return notes
    cp = component_power(d, s.target)
    outside = [(Symbol(chop(String(k); tail = 8)), v / P) for (k, v) in cp if endswith(String(k), "_outside") && v > 0]
    sort!(outside; by = x -> -x[2])
    lost = sum(last, outside; init = 0.0)
    if lost > DRIVE_NOTE_SHARE
        top = join((component_label(n) * " " * _pct_text(f) for (n, f) in outside[1:min(3, end)]), ", ")
        push!(notes, (; text = _pct_text(lost) * " of the delivered laser power is absorbed on outside faces, " *
                               "which do not radiate: " * top * ". For a one-sided part whose outside faces the " *
                               "beams, enable Two-sided or Flip radiating side in Properties.",
                      short = _pct_text(lost) * " absorbed on outside faces"))
    end
    if roled !== nothing
        free = [(n, v / P) for (n, v) in cp
                if n !== :missed && !endswith(String(n), "_outside") && !(n in roled) && v > 0]
        sort!(free; by = x -> -x[2])
        share = sum(last, free; init = 0.0)
        if share > DRIVE_NOTE_SHARE
            top = join((component_label(n) * " " * _pct_text(f) for (n, f) in free[1:min(3, end)]), ", ")
            push!(notes, (; text = _pct_text(share) * " of the delivered laser power is absorbed by parts without a " *
                                   "role: " * top * ". If one of them is a cavity wall, set Role to Wall in its " *
                                   "Properties; if not, check the aim points in the Beams table.",
                          short = _pct_text(share) * " absorbed by parts without a role"))
        end
    end
    missed = get(cp, :missed, 0.0) / P
    missed > DRIVE_NOTE_SHARE &&
        push!(notes, (; text = _pct_text(missed) * " of the delivered laser power misses every surface. " *
                               "Check the aim points in the Beams table.",
                      short = _pct_text(missed) * " misses every surface"))
    return notes
end

# The parts that intercept at least this fraction of the rays from the observed surface
# toward the walls are named as shields, at most `_SHIELD_NAMED` of them.
const _SHIELD_MIN_RAYS = 0.05
const _SHIELD_NAMED = 3

# Return the note on a shielded observed surface (`DriveResult.shielding`) as a row of
# `drive_notes`, or `nothing` without shielding. The note lists the parts between the
# surface and the walls, followed by the remedy.
function _shield_note(sh)
    sh === nothing && return nothing
    share = _pct_text(sh.share)
    fact = "The observed surface receives $share of the wall mean incident x-ray flux"
    named = [(p, f) for (p, f) in sh.parts if f >= _SHIELD_MIN_RAYS]
    if isempty(named)
        return (; text = fact * ", although no part lies between it and the walls. Verify that the observed surface " *
                       "radiates toward the walls (Flip radiating side in Properties).",
                short = "observed flux at $share of the wall flux")
    end
    named = named[1:min(_SHIELD_NAMED, end)]
    who = _and_list([string(p, " (", _pct_text(f), " of wall rays)") for (p, f) in named])
    verb = length(named) == 1 ? " lies" : " lie"
    remedy = "For a capsule tent or entrance-hole window, enable Translucent film in Properties. To " *
             "exclude other hardware from the drive, uncheck Include in laser and x-ray drive."
    return (; text = _nobreak(fact * " because " * who * verb * " between them. " * remedy),
            short = "observed surface shielded by " * join((String(p) for (p, _) in named), ", "))
end

# The flux on an element is the view-factor sum of the radiosities that it sees, so zero
# flux means that every surface in its view has zero radiosity. No surface in its view
# absorbs laser light or receives x-rays from a surface that absorbs it.
const _NO_FLUX_NOTE = "The observed surface receives no x-ray flux because no visible surface absorbs laser " *
                      "light or receives x-rays from a heated surface. Check for shielding parts and verify the " *
                      "radiating side of heated parts (Two-sided or Flip radiating side in Properties)."

"""
    roled_parts(ts::TargetSetup) -> Set{Symbol}

Return the names of the parts of `ts` that have a role ([`part_role`](@ref)) or are
hohlraums, whose pieces have the roles. [`drive_notes`](@ref) reports the laser power
that the other parts absorb.
"""
roled_parts(ts::TargetSetup) = Set(p.name for p in ts.parts[] if p.kind === :hohlraum || part_role(p) !== :none)

"""
    flux_map_reason(res::Union{Nothing,DriveResult}; observed = nothing) -> String

Return the reason why the Flux Map pane is empty, as a sentence for the pane, or `""` when
the latest drive has a flux map. `observed` is the design's observed surface
([`observed_name`](@ref)), or `nothing`.
"""
function flux_map_reason(res::Union{Nothing,DriveResult}; observed::Union{Nothing,Symbol} = nothing)
    res === nothing && return "No flux map yet. Compute the drive first."
    res.map === nothing || return ""
    res.solution === nothing && return "No flux map: the drive is laser only, so it computes no x-ray flux."
    observed === nothing &&
        return "No flux map: no part has the Observed role. Select the capsule or sample, set Role to " *
               "Observed in Properties, and compute the drive again."
    return "No flux map: the observed surface is not in the drive. Check Include in laser and x-ray drive " *
           "in its Properties."
end

# ---------------------------------------------------------------- time

# The time panel's state (its logic is in timeline.jl, after the session).

"""
The time-panel charts.

- `:pulses`: laser power per beam group.
- `:drive`: capsule Tᵣ, recorded diagnostic Tᵣ, and a_l/a_0.
- `:cbet`: beam power change per cone before bubble absorption.
- `:bubble`: wall bubble depth and transmission.
- `:rocket`: capsule ablation-front radius and inward shell speed.
- `:diagnostics`: Tᵣ and intensity for each recorded diagnostic.
- `:energy`: the laser energy distribution at each time.
- `:irradiance`: the peak unconverted irradiance on each part against the plasma
  threshold (see [`start_irradiance!`](@ref)).
- `:retune`: the reference and retuned powers from the latest retune, with its mode 1.
"""
const TIME_CHARTS = (:pulses, :drive, :cbet, :bubble, :rocket, :diagnostics, :energy, :irradiance, :retune)

const TIME_CHART_LABELS = Dict(:pulses => "Pulses", :drive => "Drive history", :diagnostics => "Diagnostics",
                               :cbet => "CBET", :bubble => "Wall bubble", :rocket => "Capsule rocket",
                               :energy => "Energy", :irradiance => "Irradiance", :retune => "Retune")

# The illustrative shell and fuel masses (mg) match the unit scale in examples/hydro_scaling.jl.
const _MODEL_DEFAULTS = (; cbet = false, bubble = false, rocket = false, multiplier = 1.0,
                           fill = 0.3, mass = 4.55, fuel_mass = 0.22)

# Sources for the prepulse window and the threshold: research notes, "Unconverted light
# over time".
"""
The prepulse in a new session. It is off (no 1ω or 2ω power), and it runs from -5 to 0
ns once it is given a power. The window is an *engineering default*. The NIF User Guide
(§4.4) places the 1ω prepulse above 10⁸ W/cm² 3–5 ns before the nominal pulse start and
gives no level.
"""
const DEFAULT_PREPULSE = (0.0, 0.0, -5.0, 0.0)

"""
The irradiance threshold for the checks in a new session, 10⁸ W/cm². It is an
*engineering default* (confidence low), taken from the NIF User Guide's general
guideline for the onset of weakly ionized plasma on a metal surface (§4.4), as in the
Briareus `specular_check` and `preplasma_check`.
"""
const DEFAULT_THRESHOLD = 1e8

"""
    DriveHistory

A drive history of the session ([`start_history!`](@ref)): `time` (ns), `Tr` (the
observed surface's radiation temperature, eV: the capsule's from its moment P0, or a
flat observed face's from its area-mean incident flux, as [`DriveResult`](@ref)'s
`mean_flux`; without an observed surface, such as in a shock tube or an opacity
sample's halfraum, the walls' from their area-mean incident flux, or without walls that
of every surface), `label` (what `Tr` is: "Capsule Tr", "Face Tr", "Wall Tr" or
"Mean Tr"), `legendre` (rows l = 1…4 of a_l/a_0 per step; no rows for a flat
observed face or without an observed surface), `face` (a flat observed face's incident x-ray flux over the whole face
per step, `(; mean, peak, low, rms)`, vectors in W/cm² and the RMS nonuniformity, as
`DriveResult.face`; `nothing` for a capsule),
`diagnostics` (one `(; id, name, Tr, intensity, note)` per recorded diagnostic: its
brightness temperature in eV and intensity toward it in TW/sr per step, `NaN` where it
gives none, and `note` why), `energy` (series `(; name,
values)` in kJ, cumulative), `fields` (per [`DRIVE_FIELDS`](@ref) an elements × steps
matrix in W/cm², on the drive's elements), `range` (each field's finite extremes over
the history), `history` (the core `drive_history`), `key` (what it was computed for),
`seconds` and `cavities` (per cavity of the design, as in [`DriveResult`](@ref), `(; name,
Tr)`: the radiation temperature of its walls per step in eV, the core history's
`cavity_Tr`). The `models` field contains the optional CBET power changes, wall bubble
dimensions and transmission, and capsule rocket trajectory sampled at the history times.
"""
struct DriveHistory
    time::Vector{Float64}
    Tr::Vector{Float64}
    legendre::Matrix{Float64}
    face::Any
    diagnostics::Vector{NamedTuple}
    energy::Vector{NamedTuple}
    fields::Dict{Symbol,Matrix{Float32}}
    range::Dict{Symbol,Tuple{Float64,Float64}}
    history::Any
    key::Any
    seconds::Float64
    cavities::Vector{NamedTuple}
    label::String
    models::NamedTuple
end

"""
The diagnostics a new session records in a drive history: NIF Dante 1 (`nif_dante1`,
the whole target over its 60 mm field, Tr over the lower entrance hole).
"""
const DEFAULT_DIAGNOSTICS = ["nif_dante1"]

"""
    TimeState()

The time panel stores its reduced-order model switches, CBET gain multiplier, gas
fill (mg/cm³), and total shell and fuel masses (mg) in `models`. All models start
disabled. The other fields are `pulses` (the pulses the beams fire, see
[`load_pulses!`](@ref) and [`use_pulse_shape!`](@ref); `nothing` before one), `history`
(the latest [`DriveHistory`](@ref)), `retune` (the latest retune's histories, see
[`retune_to_reference!`](@ref)), `chart` (one of [`TIME_CHARTS`](@ref)), `cursor` (the
time shown in the 3D view, ns; `NaN`: the drive at the table's powers), `diagnostics`
(the ids of the diagnostic definitions recorded in the next history, see
[`set_diagnostic!`](@ref)), `catalog` (the definitions on the search path and those
saved with the session, see [`refresh_diagnostics!`](@ref)), `embedded` (the
definitions read from a saved session, by id: the ones used for those ids),
`view_parts` (the session values of the parts a definition's `[view]` names, by id:
`center_part` or `area_part` => the part; set when such a part is renamed, see
[`follow_renames!`](@ref), so that the definition, the user's file, stays as it is),
`issues`
(the search path's errors and warnings, `check_diagnostics` without the values that a
definition lacks), the history job's `running`,
`progress` (steps done, steps), `started` and `status`, the unconverted light's
`prepulse` (1ω and 2ω power per beam in TW, on from a start to a stop time in ns, see
[`set_prepulse!`](@ref)), the irradiance checks' `threshold` (W/cm², see
[`set_irradiance_threshold!`](@ref)), and the latest irradiance histories and checks,
`irradiance` (see [`start_irradiance!`](@ref); `nothing` before them), with their job's
`checking`.
"""
struct TimeState
    models::Observable{typeof(_MODEL_DEFAULTS)}
    pulses::Observable{Any}
    history::Observable{Any}
    retune::Observable{Any}
    chart::Observable{Symbol}
    cursor::Observable{Float64}
    diagnostics::Observable{Vector{String}}
    catalog::Observable{Vector{NamedTuple}}
    embedded::Observable{Dict{String,Any}}
    view_parts::Observable{Dict{String,Dict{String,String}}}
    issues::Observable{Vector{DiagnosticIssue}}
    running::Observable{Bool}
    progress::Observable{Tuple{Int,Int}}
    started::Observable{Float64}
    status::Observable{String}
    generation::Base.RefValue{Int}
    cancel::Threads.Atomic{Bool}
    queued::Base.RefValue{Bool}               # run once the drive is computed
    prepulse::Observable{NTuple{4,Float64}}   # 1ω, 2ω (TW per beam), start, stop (ns)
    threshold::Observable{Float64}            # W/cm²
    irradiance::Observable{Any}
    checking::Observable{Bool}
    check_generation::Base.RefValue{Int}
    check_queued::Base.RefValue{Bool}         # run the checks once the drive is computed
end

TimeState() = TimeState(Observable(_MODEL_DEFAULTS), Observable{Any}(nothing), Observable{Any}(nothing), Observable{Any}(nothing),
                        Observable(:pulses), Observable(NaN), Observable(copy(DEFAULT_DIAGNOSTICS)),
                        Observable(NamedTuple[]), Observable(Dict{String,Any}()),
                        Observable(Dict{String,Dict{String,String}}()),
                        Observable(DiagnosticIssue[]), Observable(false),
                        Observable((0, 0)), Observable(0.0), Observable(""), Ref(0),
                        Threads.Atomic{Bool}(false), Ref(false), Observable(DEFAULT_PREPULSE),
                        Observable(DEFAULT_THRESHOLD), Observable{Any}(nothing), Observable(false), Ref(0),
                        Ref(false))

"""
    set_chart!(tm::TimeState, chart::Symbol) -> tm

Show one of [`TIME_CHARTS`](@ref).
"""
function set_chart!(tm::TimeState, chart::Symbol)
    chart in TIME_CHARTS || throw(ArgumentError("chart must be one of $TIME_CHARTS"))
    _assign!(tm.chart, chart)
    return tm
end
