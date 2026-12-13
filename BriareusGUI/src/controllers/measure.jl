# This file implements the 3D view's measurements. The measure tool measures the distance
# between two points that the user clicks, and the part distance is the minimum distance
# between two selected parts. The tool's state (`MeasureState`) is stored beside the scene layers and outside the session,
# so a measurement is neither an undo step nor saved with the session. The `:measure`
# layer draws both measurements.

"The measure tool snaps the pointer to a feature within this distance (pixels) on the screen."
const SNAP_PIXELS = 8.0

const MEASURE_COLOR = _rgba(0.0, 0.42, 0.85)            # the measured segment and its ends
const POINTER_COLOR = _rgba(0.0, 0.42, 0.85, 0.55)      # the point under the pointer
const PAIR_COLOR = _rgba(0.85, 0.3, 0.05)               # the nearest points of two selected parts

"""
    PAIR_AUTO_TRIANGLES

The largest triangle count of two selected parts for which [`part_distance`](@ref)
computes their distance when the selection changes, as a `Ref`. The distance between
larger parts is computed on request. Two parts of several thousand triangles each take a
few milliseconds on a desktop.
"""
const PAIR_AUTO_TRIANGLES = Ref(60_000)

# ---------------------------------------------------------------- parts

"""
    built_components(sess, name::Symbol) -> Vector{Component}

Return the built components of part `name`: those in the target, or those in the target
of excluded parts when the part is left out of the calculations. A part that is not built
has none.
"""
function built_components(sess::DesignSession, name::Symbol)
    for t in (sess.target.target[], sess.target.ghost[])
        t === nothing && continue
        cs = Briareus.Component[c for c in t.components if c.part === name]
        isempty(cs) || return cs
    end
    return Briareus.Component[]
end

# Return the corners of the box around the vertices of `comps`.
function _box(comps)
    vs = (v for c in comps for v in c.mesh.vertices)
    return reduce((a, b) -> min.(a, b), vs), reduce((a, b) -> max.(a, b), vs)
end

"""
    built_center(comps) -> Vec3

Return the center of a part built from the components `comps`. A part built from one
component with an exact sphere, disk, or torus surface has that surface's center, and a
cylinder has the midpoint of its axis over the mesh. Every other part has the center of
its bounding box along the chamber axes.
"""
function built_center(comps)
    if length(comps) == 1
        sf = comps[1].surface
        sf isa Union{SphereSurface,DiskSurface,TorusSurface} && return sf.center
        if sf isa CylinderSurface
            a, b = extrema(dot(v - sf.origin, sf.axis) for v in comps[1].mesh.vertices)
            return sf.origin + (a + b) / 2 * sf.axis
        end
    end
    lo, hi = _box(comps)
    return (lo + hi) / 2
end

"""
    built_axis(comps) -> Union{Nothing,Vec3}

Return the axis of a part built from one component with an exact cylinder, cone, or
torus surface, or the normal of an exact disk, as a unit vector. Every other part returns
`nothing`.
"""
function built_axis(comps)
    length(comps) == 1 || return nothing
    sf = comps[1].surface
    sf isa Union{CylinderSurface,ConeSurface,TorusSurface} && return sf.axis
    sf isa DiskSurface && return sf.normal
    return nothing
end

"""
    selected_part_pair(sess) -> Union{Nothing,Tuple{Symbol,Symbol}}

Return the names of the two selected parts when the selection consists of exactly two
parts, or `nothing` otherwise. Frames and assemblies do not count as parts.
"""
function selected_part_pair(sess::DesignSession)
    ids = selected_ids(sess.view)
    length(ids) == 2 || return nothing
    names = Symbol[]
    for id in ids
        kind, key = selection_kind(id)
        kind === :part || return nothing
        k = part_index(sess.target, Symbol(key))
        (k === nothing || sess.target.parts[][k].kind in (:frame, :assembly)) && return nothing
        push!(names, Symbol(key))
    end
    names[1] === names[2] && return nothing
    return (names[1], names[2])
end

# The triangles of a part's surfaces as a hierarchy for distance queries. Apertures, such
# as entrance holes, are openings and not surfaces, unless the part consists only of
# apertures.
function _part_bvh(comps)
    solid = filter(c -> c.kind !== :aperture, comps)
    v0, e1, e2 = Vec3[], Vec3[], Vec3[]
    for c in (isempty(solid) ? comps : solid), (i, j, k) in c.mesh.triangles
        vs = c.mesh.vertices
        push!(v0, vs[i]); push!(e1, vs[j] - vs[i]); push!(e2, vs[k] - vs[i])
    end
    return Briareus.BVH(v0, e1, e2, Int32.(eachindex(v0)))
end

_triangle_count(comps) = sum(c -> length(c.mesh.triangles), comps; init = 0)

# Each cache entry contains the target, the target of excluded parts, the two part names,
# and the result. The targets are weakly referenced, so a replaced target is released.
const _PAIR_CACHE = Tuple{WeakRef,WeakRef,Symbol,Symbol,Any}[]
const _PAIR_CACHE_SIZE = 8
const _PAIR_LOCK = ReentrantLock()

"""
    part_distance(sess, a::Symbol, b::Symbol; force = false) -> Union{Nothing,NamedTuple}

Return the minimum distance (mm) between the surfaces of parts `a` and `b` as
`(; distance, a, b)`, where `a` and `b` are the nearest points on the two parts in
chamber coordinates. `Briareus.mesh_distance` computes the distance between the parts'
triangle meshes, so it is exact for the facets as drawn. Apertures, such as entrance
holes, are excluded unless a part consists only of apertures. Parts that touch or
intersect have distance 0.

The result is cached for the current target. Without `force`, two parts with more than
[`PAIR_AUTO_TRIANGLES`](@ref) triangles together return `nothing` until a call with
`force` computes their distance. A part that is not built also returns `nothing`.
"""
function part_distance(sess::DesignSession, a::Symbol, b::Symbol; force::Bool = false)
    t, g = sess.target.target[], sess.target.ghost[]
    x, y = a <= b ? (a, b) : (b, a)
    hit = lock(_PAIR_LOCK) do
        filter!(e -> e[1].value !== nothing, _PAIR_CACHE)
        k = findfirst(e -> e[1].value === t && e[2].value === g && e[3] === x && e[4] === y, _PAIR_CACHE)
        k === nothing ? nothing : _PAIR_CACHE[k][5]
    end
    hit === nothing || return a === x ? hit : (; distance = hit.distance, a = hit.b, b = hit.a)
    ca, cb = built_components(sess, x), built_components(sess, y)
    (isempty(ca) || isempty(cb)) && return nothing
    (force || _triangle_count(ca) + _triangle_count(cb) <= PAIR_AUTO_TRIANGLES[]) || return nothing
    m = Briareus.mesh_distance(_part_bvh(ca), _part_bvh(cb))
    isfinite(m.distance) || return nothing
    r = (; distance = m.distance, a = m.a, b = m.b)
    lock(_PAIR_LOCK) do
        pushfirst!(_PAIR_CACHE, (WeakRef(t), WeakRef(g), x, y, r))
        length(_PAIR_CACHE) > _PAIR_CACHE_SIZE && pop!(_PAIR_CACHE)
    end
    return a === x ? r : (; distance = r.distance, a = r.b, b = r.a)
end

"Distances (mm) at or below this value mean that two parts touch or intersect."
const TOUCH_DISTANCE = 1e-9

# ---------------------------------------------------------------- the measure tool

"""
    set_measuring!(s::SceneLayers, on::Bool) -> s

Start or end the measure tool. Either way, the measurement is cleared and the `:measure`
layer is rebuilt. While the tool is active, [`measure_click!`](@ref) and
[`measure_move!`](@ref) place the points of a measurement.
"""
function set_measuring!(s::SceneLayers, on::Bool)
    s.measure.active = on
    _clear_measurement!(s.measure)
    _rebuild!(s, :measure)
    return s
end

"""
    measuring(s::SceneLayers) -> Bool

Return whether the measure tool is active.
"""
measuring(s::SceneLayers) = s.measure.active

function _clear_measurement!(m::MeasureState)
    m.start = m.stop = m.pointer = nothing
    m.fixed = false
    return m
end

"""
    snap_points(s::SceneLayers) -> Vector{MeasurePoint}

Return the features that the measure tool snaps to: TCC, drawn beams' aim points, and
shown parts' centers ([`built_center`](@ref)). Beams that share an aim point give one
feature. The function caches the list until the target, beam drawing, parts, or display
modes change.
"""
function snap_points(s::SceneLayers)
    sess = s.sess
    m = s.measure
    key = (sess.target.target[], sess.target.ghost[], layer_revision(s, :beams), sess.target.parts[],
           sess.view.display[])
    m.snaps_key !== nothing && all(map(===, m.snaps_key, key)) && return m.snaps
    out = [MeasurePoint(Vec3(0, 0, 0), "TCC", true)]
    beams = scene_layer(s, :beams)
    bs = sess.beams.beams[]
    if beams.style !== :off
        for (i, p) in enumerate(beams.paths)
            (i <= length(bs) && beams.colors[i][4] > 0) || continue
            any(q -> norm(q.position - p.aim) <= 1e-9, out) && continue
            push!(out, MeasurePoint(p.aim, "the aim point of " * bs[i].name, true))
        end
    end
    for p in sess.target.parts[]
        p.kind in (:frame, :assembly) && continue
        comps = built_components(sess, p.name)
        isempty(comps) && continue
        all(c -> display_mode(sess.view, shown_component(c.name)) === :invisible, comps) && continue
        push!(out, MeasurePoint(built_center(comps), "the center of " * String(p.name), true))
    end
    m.snaps, m.snaps_key = out, key
    return out
end

"""
    measure_point(s::SceneLayers, origin, direction; pixel = nothing, project = nothing, snap = true)
        -> Union{Nothing,MeasurePoint}

Return the point that the measure tool places for a pointer ray. With `snap`, and with
`pixel` and `project` given as for [`pick_scene`](@ref), the feature of
[`snap_points`](@ref) nearest to `pixel` on the screen is returned when it lies within
[`SNAP_PIXELS`](@ref) and in front of the eye, whether or not a surface hides it.
Otherwise the point is where the ray meets the first drawn surface or excluded part, as a
click would pick it. A point on a surface lies on a drawn facet. The result is `nothing`
when the ray meets nothing.
"""
function measure_point(s::SceneLayers, o, d; pixel = nothing, project = nothing, snap::Bool = true)
    o, d = Vec3(o...), Vec3(d...)
    if snap && pixel !== nothing && project !== nothing
        best, hit = Float64(SNAP_PIXELS), nothing
        for q in snap_points(s)
            dot(q.position - o, d) > 0 || continue
            px = project(q.position)
            r = hypot(px[1] - pixel[1], px[2] - pixel[2])
            r < best && ((best, hit) = (r, q))
        end
        hit === nothing || return hit
    end
    sess = s.sess
    τ, tri = pick_surface(s, o, d)
    if tri > 0
        t = sess.target.target[]
        return MeasurePoint(o + τ * d, component_text(t, t.components[t.tri_comp[tri]].name), false)
    end
    τg, ghost = pick_ghost(sess, o, d)
    isfinite(τg) || return nothing
    g = sess.target.ghost[]
    return MeasurePoint(o + τg * d, component_text(g, ghost), false)
end

"""
    measure_text(a, b) -> String

Format the distance from point `a` to point `b` and its components along the chamber
axes, in mm with three decimals, such as `3.000 mm (Δx 1.000, Δy −2.000, Δz 2.000 mm)`.
"""
function measure_text(a, b)
    δ = Vec3(b...) - Vec3(a...)
    c = _coordinate_text.(δ)
    return _coordinate_text(norm(δ)) * " mm (Δx " * c[1] * ", Δy " * c[2] * ", Δz " * c[3] * " mm)"
end

# Return the words for a point in a sentence, which are a snapped feature's name or "a
# point on" a component.
_point_phrase(p::MeasurePoint) = p.snapped ? p.feature : "a point on " * p.feature

# Return the readout for a point under the pointer, with the feature or component and the
# point's coordinates.
_pointer_text(p::MeasurePoint) =
    (p.snapped ? "Snapped to " * p.feature : p.feature) * ", at " * point_text(p.position)

# Return the sentence for a measurement from `a` to `b`, for the readout and status line.
_measurement_text(a::MeasurePoint, b::MeasurePoint) =
    "Distance from " * _point_phrase(a) * " to " * _point_phrase(b) * ": " * measure_text(a.position, b.position)

"""
    measure_move!(s::SceneLayers, point) -> String

Move the measure tool's pointer to `point`, a [`MeasurePoint`](@ref) or `nothing`, and
return the readout for it. After the first click, the second point follows the pointer,
and the readout gives the distance from the first point. Otherwise the readout gives the
feature or component under the pointer and the point's coordinates. The `:measure` layer is rebuilt when its drawing
changes. An inactive tool returns an empty text.
"""
function measure_move!(s::SceneLayers, p::Union{Nothing,MeasurePoint})
    m = s.measure
    m.active || return ""
    live = m.start !== nothing && !m.fixed
    old = live ? m.stop : m.pointer
    m.pointer = p
    live && (m.stop = p)
    (old === nothing ? p === nothing : p !== nothing && old.position == p.position) || _rebuild!(s, :measure)
    p === nothing && return ""
    return live ? _measurement_text(m.start, p) : _pointer_text(p)
end

"""
    measure_click!(s::SceneLayers, point) -> String

Place a point of the measure tool at `point`, a [`MeasurePoint`](@ref). The first click
sets the start, the second click fixes the measurement, and a third click starts a new
one. Return the status line for the click, which gives the distance and its components
after the second click. A click that meets nothing (`point` is `nothing`) or an inactive
tool returns an empty text and changes nothing.
"""
function measure_click!(s::SceneLayers, p::Union{Nothing,MeasurePoint})
    m = s.measure
    (m.active && p !== nothing) || return ""
    if m.start === nothing || m.fixed
        m.start, m.stop, m.fixed, m.pointer = p, nothing, false, p
        _rebuild!(s, :measure)
        return "Measuring from " * _point_phrase(p) * " at " * point_text(p.position) * "; click the second point"
    end
    m.stop, m.fixed, m.pointer = p, true, nothing
    _rebuild!(s, :measure)
    return _measurement_text(m.start, p)
end

# ---------------------------------------------------------------- the layer

# Build the `:measure` layer. It contains the measure tool's segment, its ends, and the
# point under the pointer, and the nearest points of two selected parts. A label gives
# each distance at its segment's midpoint.
function _measure_layer(s::SceneLayers)
    m = s.measure
    seg, pts, cols = ScenePoint[], ScenePoint[], SceneColor[]
    at, texts = ScenePoint[], String[]
    if m.active
        a, b = m.start, m.stop
        a === nothing || (push!(pts, _point(a.position)); push!(cols, MEASURE_COLOR))
        if a !== nothing && b !== nothing
            push!(seg, _point(a.position), _point(b.position))
            push!(pts, _point(b.position)); push!(cols, MEASURE_COLOR)
            push!(at, _point((a.position + b.position) / 2)); push!(texts, measure_text(a.position, b.position))
        end
        if m.pointer !== nothing && (a === nothing || m.fixed)
            push!(pts, _point(m.pointer.position)); push!(cols, POINTER_COLOR)
        end
    end
    pseg, ppts = ScenePoint[], ScenePoint[]
    pair = selected_part_pair(s.sess)
    r = pair === nothing ? nothing : part_distance(s.sess, pair...)
    if r !== nothing
        if r.distance <= TOUCH_DISTANCE
            push!(ppts, _point(r.a))
            push!(at, _point(r.a)); push!(texts, "0 mm, the parts touch or intersect")
        else
            push!(pseg, _point(r.a), _point(r.b))
            push!(ppts, _point(r.a), _point(r.b))
            push!(at, _point((r.a + r.b) / 2)); push!(texts, _coordinate_text(r.distance) * " mm")
        end
    end
    return (; active = m.active, segment = SceneSegments(seg, [MEASURE_COLOR]), points = ScenePoints(pts, cols),
            pair = SceneSegments(pseg, [PAIR_COLOR]), pair_points = ScenePoints(ppts, fill(PAIR_COLOR, length(ppts))),
            labels = SceneLabels(at, texts))
end
