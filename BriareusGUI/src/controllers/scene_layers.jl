# The 3D scene as data: the layers that a renderer draws, and picking in them. A layer
# holds plain arrays (points in mm, RGBA colors, and triangle, segment, and label lists)
# and a revision that increases each time the layer is rebuilt. `scene_layers` rebuilds a
# layer when a session observable that the layer reads changes, and it then reports the
# rebuilt layer names to its listeners. Nothing in this file needs a graphics library.

"A point of a scene layer: chamber coordinates (mm) in single precision."
const ScenePoint = NTuple{3,Float32}

"A color of a scene layer: red, green, blue, and opacity, each from 0 to 1."
const SceneColor = NTuple{4,Float32}

_point(x) = (Float32(x[1]), Float32(x[2]), Float32(x[3]))
_rgba(r, g, b, a = 1) = (Float32(r), Float32(g), Float32(b), Float32(a))

"""
    scene_color(hex, opacity = 1) -> SceneColor

Convert a color written as `#RRGGBB` to a [`SceneColor`](@ref) with the given opacity.
"""
function scene_color(hex::AbstractString, opacity::Real = 1)
    (ncodeunits(hex) == 7 && hex[1] == '#') || throw(ArgumentError("a color is written #RRGGBB, got $hex"))
    channel(i) = parse(UInt8, SubString(hex, i, i + 1); base = 16) / 255f0
    return (channel(2), channel(4), channel(6), Float32(opacity))
end

"""
    SceneTriangles(positions, faces, colors)

Triangles of a scene layer. `faces` holds index triples into `positions`, counted from 1.
With empty `faces`, each three consecutive positions form one triangle. `colors` holds one
color per position or a single color for every triangle. Empty `colors` means that another
field of the layer colors the triangles.
"""
struct SceneTriangles
    positions::Vector{ScenePoint}
    faces::Vector{NTuple{3,Int32}}
    colors::Vector{SceneColor}
end
SceneTriangles(positions::Vector{ScenePoint}, colors::Vector{SceneColor} = SceneColor[]) =
    SceneTriangles(positions, NTuple{3,Int32}[], colors)
SceneTriangles() = SceneTriangles(ScenePoint[])

"""
    SceneSegments(positions, colors)

Line segments of a scene layer, two positions per segment. `colors` holds one color per
position or a single color for every segment.
"""
struct SceneSegments
    positions::Vector{ScenePoint}
    colors::Vector{SceneColor}
end
SceneSegments() = SceneSegments(ScenePoint[], SceneColor[])

"""
    ScenePoints(positions, colors)

Markers of a scene layer, with one color per position.
"""
struct ScenePoints
    positions::Vector{ScenePoint}
    colors::Vector{SceneColor}
end
ScenePoints() = ScenePoints(ScenePoint[], SceneColor[])

"""
    SceneLabels(positions, texts)

Text labels of a scene layer, with one text per position.
"""
struct SceneLabels
    positions::Vector{ScenePoint}
    texts::Vector{String}
end
SceneLabels() = SceneLabels(ScenePoint[], String[])

Base.isempty(p::Union{SceneTriangles,SceneSegments,ScenePoints,SceneLabels}) = isempty(p.positions)

# ---------------------------------------------------------------- colors

const NAN_COLOR = _rgba(0.55, 0.55, 0.55)
const STATUS_COLORS = Dict(:fail => _rgba(0.85, 0.15, 0.15), :review => _rgba(0.95, 0.6, 0.1),
                           :pass => _rgba(0.2, 0.7, 0.3))
const FIELD_COLORMAP = :inferno
const MARGIN_COLORMAP = :RdBu
const HIGHLIGHT = _rgba(0.1, 0.6, 1.0, 0.8)
const GHOST = _rgba(0.6, 0.6, 0.65, 0.18)              # components left out of the calculations
const SWEEP_GHOST = _rgba(0.9, 0.6, 0.0, 0.35)         # the moved parts at the selected sweep step
const COMPARE_GHOST = _rgba(0.55, 0.3, 0.75, 0.3)      # the differing parts of a reference design
const COMPARE_ARROW = _rgba(0.45, 0.15, 0.65)          # and the shifts of its beam aims
const BEAM_SELECTED = _rgba(1.0, 0.95, 0.2)
const BEAM_OFF = _rgba(0.5, 0.5, 0.5, 0.25)
const BEAM_HIDDEN = _rgba(0, 0, 0, 0)
const VOLUME_ALPHA = 0.22f0
const TRANSLUCENT_ALPHA = 0.3f0                        # semi-transparent components
const SECTION_COLOR = _rgba(0.08, 0.08, 0.1)           # where a cut crosses a surface
# unconverted light: 1ω red, 2ω green (VisRad's colors), volumes faint
const UNCONVERTED_COLORS = (_rgba(0.85, 0.1, 0.1), _rgba(0.1, 0.65, 0.2))
const UNCONVERTED_ALPHA = 0.1f0
const SIGHT_FRAME = _rgba(0.0, 0.62, 0.45)
const SIGHT_SEEN = _rgba(0.0, 0.75, 0.9, 0.6)          # the observed surface and foils in the image
const SIGHT_OTHER = _rgba(0.55, 0.55, 0.55, 0.3)       # the other parts it meets
const SIGHT_OPACITY = 0.8f0                            # a field image over the geometry
const FOCUS_SHEET = _rgba(0.84, 0.37, 0.0, 0.3)
const FOCUS_PINCH = _rgba(0.8, 0.47, 0.65, 0.3)
const FOCUS_CONE = _rgba(0.9, 0.62, 0.0, 0.22)
const FOCUS_CONTOUR = _rgba(0.84, 0.37, 0.0)
const FOCUS_CALIPER = _rgba(0.0, 0.0, 0.0)
const FOCUS_RAY = _rgba(0.8, 0.0, 0.0)
const FOCUS_PORT = _rgba(0.0, 0.45, 0.7)
const WINDOW_COLORS = (closed = _rgba(0.08, 0.08, 0.08), open = _rgba(0.9, 0.3, 0.1))
const TRIAD_COLORS = (_rgba(0.85, 0.2, 0.2), _rgba(0.2, 0.65, 0.25), _rgba(0.2, 0.4, 0.9))

"How near (pixels) a click must fall to a drawn beam axis to pick the beam."
const PICK_PIXELS = 7.0

# ---------------------------------------------------------------- the layers

"""
Names of the scene layers, in the order [`scene_layers`](@ref) first builds them.
"""
const SCENE_LAYERS = (:frames, :ghost, :body, :cut, :coloring, :beams, :unconverted, :selected_beams, :windows,
                      :highlight, :sweep, :focus, :corridor, :comparison, :sight)

mutable struct SceneLayer
    revision::Int
    reach::Float64          # the greatest distance (mm) from TCC of a point in the layer
    data::Any
end

const ScenePrimitive = Union{SceneTriangles,SceneSegments,ScenePoints,SceneLabels}

# The greatest distance (mm) from TCC of a point in a layer field. A field that holds no
# primitive has no reach.
_reach(x::ScenePrimitive) =
    sqrt(maximum(p -> Float64(p[1])^2 + Float64(p[2])^2 + Float64(p[3])^2, x.positions; init = 0.0))
_reach(x) = 0.0

# The body pieces lie within the target's bounding sphere, so the body layer takes that
# radius without a pass over its points.
_layer_reach(name::Symbol, data) =
    name === :body ? Float64(data.target.scale) : maximum(_reach, values(data); init = 0.0)

"""
    SceneLayers

The 3D scene of a session as data, built by [`scene_layers`](@ref). [`scene_layer`](@ref)
returns the content of one layer, [`layer_revision`](@ref) returns its revision, and
[`on_layers`](@ref) registers a listener for rebuilt layers.
"""
struct SceneLayers
    sess::DesignSession
    layers::Dict{Symbol,SceneLayer}
    listeners::Vector{Any}
    sight::Base.RefValue{Union{Nothing,String}}      # the diagnostic whose view is shown
    comparison::Base.RefValue{Any}                   # the reference comparison that is shown
    clip::Bool                                       # whether the layers hold the clipped pieces
end

"""
    scene_layer(s::SceneLayers, name::Symbol) -> NamedTuple

Return the content of layer `name`, one of [`SCENE_LAYERS`](@ref). [`scene_layers`](@ref)
lists the fields of each layer.
"""
scene_layer(s::SceneLayers, name::Symbol) = s.layers[name].data

"""
    layer_revision(s::SceneLayers, name::Symbol) -> Int

Return the revision of layer `name`. The revision increases by one each time the layer is
rebuilt, so equal revisions mean unchanged content.
"""
layer_revision(s::SceneLayers, name::Symbol) = s.layers[name].revision

"""
    on_layers(f, s::SceneLayers) -> s

Register `f` as a listener. After each rebuild, `f(names)` receives the rebuilt layer names
as a tuple, in the order they were rebuilt.
"""
on_layers(f, s::SceneLayers) = (push!(s.listeners, f); s)

"""
    scene_layers(sess::DesignSession; clip = true) -> SceneLayers

Build the 3D scene of `sess` as data and keep it current. Each layer is rebuilt when a
session observable that it reads changes. A layer is a `NamedTuple` whose geometry fields
are [`SceneTriangles`](@ref), [`SceneSegments`](@ref), [`ScenePoints`](@ref), or
[`SceneLabels`](@ref) values.

| Layer | Fields |
|---|---|
| `:body` | `opaque`, `translucent` (triangles), `wire` (segments), and for each the target triangle of every piece (`opaque_source`, `translucent_source`, `wire_source`); `sections` (segments where the cut crosses a surface, with `clip`); `target`; `components` (names) and `component` (the component index of each target triangle); `drawn` for picking |
| `:cut` | `region` (the [`CutRegion`](@ref), for picking); without `clip`, what a renderer removes: `kind` (`:none`, `:sector`, or `:plane`), the sector's `axis`, azimuth basis `from` and `toward`, `azimuth` and `width` (degrees), and `range` along the axis, the plane's `normal` and `offset`, `components` (1 for each target component that the cut applies to), and `sections` |
| `:coloring` | `kind` (`:colors` or `:values`); per target triangle, `colors` or `values`; `limits`, `colormap`, and `nan_color` for values; `label`; `colorbar` (whether a renderer shows a scale); `scale` (the scale's texts at the low end, the middle, and the high end); `log` (a logarithmic scale between the limits), `locked` (the user set the limits), and `adjustable` (the scale accepts both, see [`set_color_scale!`](@ref)) |
| `:highlight` | `triangles` (the selected components) and `source` (the target triangle of each, or 0 for a part left out of the calculations) |
| `:ghost` | `triangles` (components left out of the calculations) |
| `:sweep` | `triangles` (the moved parts at the selected sweep step) |
| `:comparison` | `triangles` (the differing parts of a reference design), `arrows` (the shifts of its beam aims) |
| `:beams` | `style`, `paths`, `colors` (one per beam), `rays`, `aims`, `hits`, `volumes` |
| `:unconverted` | `lines`, `volumes` (the 1ω and 2ω light) |
| `:selected_beams` | `rays` |
| `:windows` | `outlines` (the diagnostic windows of the hohlraum parts) |
| `:frames` | `axes`, `names` (the drawn frame triads) |
| `:focus` | `triangles`, `lines` (the TaLIS row under inspection) |
| `:corridor` | `triangles` (the keep-out map), `surface`, `origin`, `radius` |
| `:sight` | `id`, `image`, `frame` (the outline of the line of sight), `pixels` (two triangles per image pixel), `values` (one per pixel, or empty when `pixels` has colors), `limits`, `colormap`, `opacity` |

The body pieces take their colors from the `:coloring` layer through their source
triangles, so a change of the displayed field rebuilds only that layer. A renderer draws
the `rays` of the `:beams` layer in the `:rays` style and its `volumes` in the `:volumes`
style. [`show_sight!`](@ref) and [`show_comparison!`](@ref) set the two overlays that no
session observable holds.

The cutaway reaches a renderer in one of two forms. With `clip = true`, the body and the
highlight hold the pieces that the cut keeps, clipped exactly ([`cut_triangle`](@ref)), and
a change of the cut rebuilds them. With `clip = false`, they hold whole triangles, and the
`:cut` layer describes the removed region for a renderer that discards it while drawing.
A change of the cut then rebuilds only the `:cut` layer. A point of a cut component is
removed as [`is_cut`](@ref) states: in a sector, within `width / 2` of `azimuth` about
`axis` (measured from `from` toward `toward`) and within `range` along it, and for a plane,
where `normal · p > offset`.
"""
function scene_layers(sess::DesignSession; clip::Bool = true)
    s = SceneLayers(sess, Dict(n => SceneLayer(0, 0.0, nothing) for n in SCENE_LAYERS), Any[],
                    Ref{Union{Nothing,String}}(nothing), Ref{Any}(nothing), clip)
    foreach(n -> _set_layer!(s, n), SCENE_LAYERS)
    dr, v, tl = sess.drive, sess.view, sess.talis
    sight() = s.sight[] === nothing ? () : (:sight,)
    cuts = (v.cutaway, v.cut_azimuth, v.cut_width, v.cut_components, v.cut_kind, v.cut_axis, v.cut_range,
            v.cut_point, v.cut_normal, v.cut_shift)
    on(_ -> _rebuild!(s, :focus), tl.focus)
    onany((_...) -> _rebuild!(s, :corridor), sess.corridor.map, tl.tight)
    onany((_...) -> v.color[] in DISPOSITION_MODES && _rebuild!(s, :coloring), tl.disposition, tl.tight,
          tl.hide_curved)
    on(_ -> _rebuild!(s, :body, :cut, :coloring, sight()...), sess.target.target)
    if clip
        onany((_...) -> _rebuild!(s, :body, :cut, :coloring), v.display, cuts...)
    else
        on(_ -> _rebuild!(s, :body, :cut, :coloring), v.display)
        onany((_...) -> _rebuild!(s, :cut), cuts...)
    end
    onany((_...) -> _rebuild!(s, :coloring, sight()...), dr.result, v.color)
    onany((_...) -> _rebuild!(s, :coloring), dr.field, sess.time.cursor, sess.time.history, v.color_limits,
          v.color_log)
    onany((_...) -> _rebuild!(s, :beams, :unconverted, :selected_beams), sess.target.target, sess.beams.beams,
          sess.beams.enabled, sess.beams.cluster, v.beams, v.beam_color, v.beam_length, sess.roe.report,
          sess.review.report, tl.report, v.hidden_beams, v.show_off, v.shown_1w, v.shown_2w, v.omega1_contour)
    onany((_...) -> _rebuild!(s, :highlight, :selected_beams), v.selection, v.extra, sess.target.target,
          (clip ? cuts : ())..., sess.beams.beams, sess.beams.cluster)
    on(_ -> _rebuild!(s, :windows), sess.target.target)
    onany((_...) -> _rebuild!(s, :ghost), sess.target.ghost, v.display)
    onany((_...) -> _rebuild!(s, :sweep), sess.sweep.selected, sess.sweep.result, sess.target.target,
          sess.beams.beams)
    onany((_...) -> _rebuild!(s, :frames), sess.target.frames, sess.target.target, v.triads, v.selection,
          v.extra)
    return s
end

function _set_layer!(s::SceneLayers, name::Symbol)
    l = s.layers[name]
    l.data = _build_layer(s, name)
    l.reach = _layer_reach(name, l.data)
    l.revision += 1
    return l
end

"""
    scene_bounds(s::SceneLayers) -> (; target, overlay)

Return two bounding spheres about target chamber center, each as `(center, radius)` in mm.
The `target` sphere bounds the target, and a 3D view fits its home view to this sphere.
The `overlay` sphere bounds every point in every layer: the target, the beams at their
drawn length, the 1ω and 2ω light, the parts left out of the calculations, the keep-out
map, and the other overlays. A 3D view that sets its clip planes from the `overlay` sphere
clips nothing that the layers hold.
"""
function scene_bounds(s::SceneLayers)
    center = Vec3(0.0, 0.0, 0.0)
    return (; target = (center, s.layers[:body].reach),
            overlay = (center, maximum(l -> l.reach, values(s.layers))))
end

# Rebuild the named layers in order and report them. The coloring and the cut read the body
# pieces, so a body left from another target is rebuilt first.
function _rebuild!(s::SceneLayers, names::Symbol...)
    if (:coloring in names || :cut in names) && !(:body in names) &&
       scene_layer(s, :body).target !== s.sess.target.target[]
        names = (:body, names...)
    end
    foreach(n -> _set_layer!(s, n), names)
    foreach(f -> f(names), s.listeners)
    return s
end

function _build_layer(s::SceneLayers, name::Symbol)
    sess = s.sess
    name === :body && return _body_layer(sess, s.clip)
    name === :cut && return _cut_layer(sess, scene_layer(s, :body), s.clip)
    name === :coloring && return _coloring_layer(sess, scene_layer(s, :body))
    name === :highlight && return _highlight_layer(sess, scene_layer(s, :body), s.clip)
    name === :ghost && return _ghost_layer(sess)
    name === :sweep && return _sweep_layer(sess)
    name === :comparison && return _comparison_layer(s.comparison[])
    name === :beams && return _beams_layer(sess)
    name === :unconverted && return _unconverted_layer(sess)
    name === :selected_beams && return _selected_beams_layer(sess, scene_layer(s, :beams).paths)
    name === :windows && return _windows_layer(sess)
    name === :frames && return _frames_layer(sess)
    name === :focus && return _focus_layer(sess)
    name === :corridor && return _corridor_layer(sess)
    name === :sight && return _sight_layer(s)
    throw(ArgumentError("no scene layer $name; the layers are $(join(SCENE_LAYERS, ", "))"))
end

"""
    show_sight!(s::SceneLayers, id) -> image
    clear_sight!(s::SceneLayers) -> s

Show the view from diagnostic `id` in the `:sight` layer, or remove it. The layer holds
the outline of the line-of-sight volume and the image that the diagnostic sees
([`sight_image`](@ref)), placed in the plane through the center of its view. The outline
has the field of view at that center, the generators toward the optic, and the pinhole
where it lies within reach of the target.

The image shows the body's drive field on the body's scale when the body shows one.
Otherwise it shows the drive radiosity, or without a drive the visible area of the
observed surface and the foils. `show_sight!` returns the image, or `nothing` when the
diagnostic gives no line of sight.
"""
function show_sight!(s::SceneLayers, id::AbstractString)
    s.sight[] = String(id)
    _rebuild!(s, :sight)
    return scene_layer(s, :sight).image
end

clear_sight!(s::SceneLayers) = (s.sight[] = nothing; _rebuild!(s, :sight))

"""
    show_comparison!(s::SceneLayers, comparison) -> s
    clear_comparison!(s::SceneLayers) -> s

Show a reference design in the `:comparison` layer, or remove it. The layer holds the
reference parts that moved, changed, or are gone (`comparison.ghost`), where the reference
had them, and one segment from the reference aim to the current aim of each beam whose aim
moved (`comparison.arrows`).
"""
show_comparison!(s::SceneLayers, comparison) = (s.comparison[] = comparison; _rebuild!(s, :comparison))
clear_comparison!(s::SceneLayers) = (s.comparison[] = nothing; _rebuild!(s, :comparison))

# ---------------------------------------------------------------- the target

# How each triangle is drawn, by its component's display mode: 0 not drawn (invisible,
# or an aperture), 1 opaque, 2 see-through (semi-transparent or wireframe). An entrance
# hole's closing lip is drawn as its hole.
function _drawn_triangles(t::Target, v::ViewState)
    out = zeros(UInt8, length(t.tri_area))
    for k in eachindex(t.tri_area)
        t.tri_opaque[k] || continue
        m = display_mode(v, shown_component(t.components[t.tri_comp[k]].name))
        out[k] = m === :opaque ? 0x01 : m === :invisible ? 0x00 : 0x02
    end
    return out
end

# The target, with each drawn triangle in the display mode of its component: opaque,
# semi-transparent, or as edges. With `clip`, each triangle is clipped exactly to what the
# cutaway keeps (`cut_triangle`), with the edges of the cut in `sections`. Without it, the
# triangles are whole, and the `:cut` layer holds the cut.
function _body_layer(sess::DesignSession, clip::Bool)
    t = sess.target.target[]
    v = sess.view
    drawn = _drawn_triangles(t, v)
    r = cut_region(v; scale = t.scale, on = clip && v.cutaway[])
    # the pieces drawn, each with the triangle it comes from
    opaque, otri = ScenePoint[], Int32[]
    clear, ctri = ScenePoint[], Int32[]
    wire, wtri = ScenePoint[], Int32[]
    secs = ScenePoint[]
    for k in eachindex(t.tri_area)
        drawn[k] == 0 && continue
        name = t.components[t.tri_comp[k]].name
        mode = display_mode(v, shown_component(name))
        v0, e1, e2 = t.tri_v0[k], t.tri_e1[k], t.tri_e2[k]
        if mode === :opaque && (r.kind === :none || !(name in r.components))
            push!(opaque, _point(v0), _point(v0 + e1), _point(v0 + e2))       # untouched, so no allocation
            push!(otri, k)
            continue
        end
        tris, wires, ss = cut_triangle(r, name, v0, v0 + e1, v0 + e2)
        for (a, b, c) in tris
            if mode === :opaque
                push!(opaque, _point(a), _point(b), _point(c))
                push!(otri, k)
            elseif mode === :transparent
                push!(clear, _point(a), _point(b), _point(c))
                push!(ctri, k)
            end
        end
        if mode === :wireframe
            for (a, b) in wires
                push!(wire, _point(a), _point(b))
                push!(wtri, k)
            end
        end
        for (a, b) in ss
            push!(secs, _point(a), _point(b))
        end
    end
    return (; target = t, drawn, components = Symbol[c.name for c in t.components],
            component = t.tri_comp, opaque = SceneTriangles(opaque), opaque_source = otri,
            translucent = SceneTriangles(clear), translucent_source = ctri,
            wire = SceneSegments(wire, SceneColor[]), wire_source = wtri,
            sections = SceneSegments(secs, [SECTION_COLOR]))
end

# The cutaway: the region for picking, and without `clip` what a renderer removes from the
# whole triangles of the body and the highlight, with the edges of the cut in `sections`.
# With `clip` the body holds the clipped pieces and those edges, so `kind` is `:none`.
function _cut_layer(sess::DesignSession, body, clip::Bool)
    t = sess.target.target[]
    r = cut_region(sess.view; scale = t.scale)
    kind = clip ? :none : r.kind
    flags = zeros(UInt8, length(t.components))
    secs = ScenePoint[]
    if kind !== :none
        for (i, c) in enumerate(t.components)
            flags[i] = _in_cut(r, c.name)
        end
        if body.target === t
            for k in eachindex(t.tri_area)
                (body.drawn[k] == 0 || flags[t.tri_comp[k]] == 0) && continue
                a, e1, e2 = t.tri_v0[k], t.tri_e1[k], t.tri_e2[k]
                _touches_cut(r, a, a + e1, a + e2) || continue
                for (p, q) in last(cut_triangle(r, t.components[t.tri_comp[k]].name, a, a + e1, a + e2))
                    push!(secs, _point(p), _point(q))
                end
            end
        end
    end
    return (; region = r, kind, axis = Tuple(r.u), from = Tuple(r.e1), toward = Tuple(r.e2),
            azimuth = r.azimuth, width = r.width, range = (r.lo, r.hi), normal = Tuple(r.n), offset = r.c,
            components = flags, sections = SceneSegments(secs, [SECTION_COLOR]))
end

# Whether the triangle (a, b, c) reaches a plane that bounds the cut: only such a triangle
# can hold an edge of the cut.
_touches_cut(r::CutRegion, a, b, c) =
    any(r.planes) do (n, d)
        fa, fb, fc = dot(n, a) - d, dot(n, b) - d, dot(n, c) - d
        min(fa, fb, fc) <= r.tol && max(fa, fb, fc) >= -r.tol
    end

# What the body is colored by: a drive field when chosen and computed for this target,
# at the time cursor's step of the drive history when it shows one (`cursor_values`).
function _body_coloring(sess::DesignSession)
    field = sess.view.color[]
    (field === :component || field in DISPOSITION_MODES) && return nothing
    t = sess.target.target[]
    dr = sess.drive
    vals = field === :visrad_residual ? visrad_parity(sess) : cursor_values(sess, field)
    if field === :visrad_residual
        vals === nothing && return nothing
        res = dr.result[]
        res.evaluation.scenario.target === t && return vals
        res.evaluation.scenario === dr.scenario[] || return nothing
    elseif vals === nothing
        res = dr.result[]
        res === nothing && return nothing
        s = res.evaluation.scenario
        s.target === t && return element_values(res, field)
        s === dr.scenario[] || return nothing
        vals = element_values(res, field)
    else
        dr.scenario[].target === t && return vals
    end
    # For a drive on the cavity, its elements are a subset of those of the target.
    idx = dr.cavity_index[]
    (idx !== nothing && dr.key[] !== nothing && dr.key[][1] === t) || return nothing
    full = fill(NaN, nelements(t))
    full[idx] = vals
    return full
end

# `log` draws the values on a logarithmic scale, `locked` states that the user set the
# limits, and `adjustable` that the scale takes a locked range and a logarithmic scale
# (`set_color_scale!`).
_coloring(kind::Symbol; colors = SceneColor[], values = Float64[], limits = (0.0, 1.0),
          colormap::Symbol = FIELD_COLORMAP, nan_color = NAN_COLOR, label = "", colorbar = kind === :values,
          log::Bool = false, locked::Bool = false, adjustable::Bool = false) =
    (; kind, colors, values, limits, colormap, nan_color, label, colorbar,
     scale = colorbar ? scale_texts(limits; log) : String[], log, locked, adjustable)

const _SUPERSCRIPTS = Dict(zip("-0123456789", "⁻⁰¹²³⁴⁵⁶⁷⁸⁹"))

"""
    scale_text(x::Real) -> String

Format a value on a color scale with three significant digits. A value below 0.001 or from
10,000 in magnitude is written with a power of ten (`2.5×10¹⁴`).
"""
function scale_text(x::Real)
    (x == 0 || !isfinite(x)) && return @sprintf("%.3g", x)
    # The power is that of the rounded value, so 9999 is written as 1×10⁴.
    r = round(Float64(x); sigdigits = 3)
    e = floor(Int, log10(abs(r)))
    -3 <= e < 4 && return @sprintf("%.3g", r)
    return @sprintf("%.3g", r / exp10(e)) * "×10" * map(c -> _SUPERSCRIPTS[c], string(e))
end

"""
    scale_texts(limits; log = false) -> Vector{String}

The texts of a color scale with the limits `(lo, hi)`: the low end, the middle, and the
high end ([`scale_text`](@ref)). The middle of a logarithmic scale (`log`, which needs
positive limits) is the geometric mean.
"""
scale_texts((lo, hi); log::Bool = false) =
    [scale_text(lo), scale_text(log ? sqrt(lo * hi) : (lo + hi) / 2), scale_text(hi)]

# The color of each target triangle that the body draws: the color of its component, the
# value of a drive field on its element, or its 1ω disposition.
function _coloring_layer(sess::DesignSession, body)
    t = sess.target.target[]
    v = sess.view
    n = length(t.tri_area)
    used = unique!(sort!(vcat(body.opaque_source, body.translucent_source, body.wire_source)))
    v.color[] in DISPOSITION_MODES && return _disposition_coloring(sess, used)
    vals = _body_coloring(sess)
    if vals === nothing
        # Component colors are keyed in the model tree by its swatches, so a renderer shows
        # no scale for them.
        pal = Dict(name => scene_color(hex) for (name, hex) in component_colors(t))
        colors = fill(NAN_COLOR, n)
        for k in used
            colors[k] = pal[t.components[t.tri_comp[k]].name]
        end
        return _coloring(:colors; colors)
    end
    values = Float64[(e = t.tri_front[k]; e > 0 ? vals[e] : NaN) for k in 1:n]
    fin = filter(isfinite, values[used])
    lo, hi = isempty(fin) ? (0.0, 1.0) : extrema(fin)
    v.color[] === :laser && (lo = 0.0)
    hi > lo || (hi = lo + 1)
    parity = v.color[] === :visrad_residual
    if parity                                     # a diverging scale about zero
        hi = max(abs(lo), abs(hi))
        hi > 0 || (hi = 1.0)
        lo = -hi
    end
    # a drive history's step: one scale for the whole history
    rng = parity ? nothing : cursor_range(sess, v.color[])
    rng === nothing || ((lo, hi) = rng)
    # the range that the user locked, and a logarithmic scale (not for the diverging one)
    locked = get(v.color_limits[], v.color[], nothing)
    locked === nothing || ((lo, hi) = locked)
    log = !parity && v.color[] in v.color_log[]
    if log
        # A logarithmic scale needs a positive range: three decades where it reaches zero.
        hi > 0 || (hi = 1.0)
        0 < lo < hi || (lo = hi / 1000)
    end
    at = parity ? "" : time_label(sess)
    label = parity ? "absorbed laser intensity, Briareus − VisRad (W/cm²)" :
            DRIVE_FIELD_LABELS[v.color[]] * (isempty(at) ? "" : " at " * at[5:end])
    return _coloring(:values; values, limits = (lo, hi), colormap = parity ? MARGIN_COLORMAP : FIELD_COLORMAP,
                     label, log, locked = locked !== nothing, adjustable = true)
end

# The 1ω disposition of the last TaLIS check: the verdict of each triangle, or its
# clearance margin on a diverging scale about zero. Without a disposition for this target,
# every triangle is colored as not covered.
function _disposition_coloring(sess::DesignSession, used)
    t = sess.target.target[]
    tl = sess.talis
    n = length(t.tri_area)
    d = disposition_of(tl, t)
    unchecked = scene_color(DISPOSITION_COLORS[:unchecked])
    if d === nothing || sess.view.color[] === :omega1_disposition
        st = disposition_status(tl, t)
        pal = Dict(k => scene_color(h) for (k, h) in DISPOSITION_COLORS)
        colors = fill(unchecked, n)
        if st !== nothing
            for k in used
                colors[k] = pal[st[k]]
            end
        end
        return _coloring(:colors; colors)
    end
    lim = DISPOSITION_RANGE
    values = fill(NaN, n)
    for k in used
        d.status[k] === :unchecked || (values[k] = clamp(d.margin[k], -lim, lim))
    end
    return _coloring(:values; values, limits = (-lim, lim), colormap = MARGIN_COLORMAP, nan_color = unchecked,
                     label = "worst-case 1ω clearance margin (mm)")
end

# Every selected component, part, and window, with the components of an assembly's parts.
# Apertures and invisible parts are not drawn, and they are highlighted anyway. With `clip`
# the triangles are clipped to what the cutaway keeps. Without it they are whole, and
# `source` names the target triangle of each, whose component the `:cut` layer may cut.
function _highlight_layer(sess::DesignSession, body, clip::Bool)
    t = sess.target.target[]
    names = Set{Symbol}(selected_components(sess))
    pts = ScenePoint[]
    source = Int32[]
    if !isempty(names) && length(body.drawn) == length(t.tri_area)
        lipped = Set{Symbol}(with_lips(names))        # an entrance hole with its closing lip
        # in the calculations, or left out of them (highlighted on the ghost, drawn whole:
        # no cut); a part made in pieces with all of them
        for tt in (t, sess.target.ghost[])
            tt === nothing && continue
            cis = findall(x -> x.name in lipped || x.part in names, tt.components)
            isempty(cis) && continue
            r = cut_region(sess.view; scale = t.scale, on = clip && sess.view.cutaway[] && tt === t)
            for k in eachindex(tt.tri_area)
                tt.tri_comp[k] in cis || continue
                v0, e1, e2 = tt.tri_v0[k], tt.tri_e1[k], tt.tri_e2[k]
                for (a, b, c) in first(cut_triangle(r, tt.components[tt.tri_comp[k]].name, v0, v0 + e1, v0 + e2))
                    push!(pts, _point(a), _point(b), _point(c))
                    push!(source, tt === t ? k : 0)
                end
            end
        end
    end
    return (; triangles = SceneTriangles(pts, [HIGHLIGHT]), source)
end

# Components left out of the calculations, drawn faint and whole. An invisible one is not
# drawn.
function _ghost_layer(sess::DesignSession)
    g = sess.target.ghost[]
    v = sess.view
    pts = ScenePoint[]
    if g !== nothing
        for k in eachindex(g.tri_area)
            display_mode(v, g.components[g.tri_comp[k]].name) === :invisible && continue
            v0, e1, e2 = g.tri_v0[k], g.tri_e1[k], g.tri_e2[k]
            push!(pts, _point(v0), _point(v0 + e1), _point(v0 + e2))
        end
    end
    return (; triangles = SceneTriangles(pts, [GHOST]))
end

function _component_triangles(components)
    pts = ScenePoint[]
    for comp in components, (i, j, k) in comp.mesh.triangles
        vs = comp.mesh.vertices
        push!(pts, _point(vs[i]), _point(vs[j]), _point(vs[k]))
    end
    return pts
end

# The parts that the sweep moves, as at its selected step (`sweep_ghost`), beside the
# design as it is.
_sweep_layer(sess::DesignSession) = (; triangles = SceneTriangles(_component_triangles(sweep_ghost(sess)), [SWEEP_GHOST]))

function _comparison_layer(cmp)
    cmp === nothing && return (; triangles = SceneTriangles(ScenePoint[], [COMPARE_GHOST]),
                               arrows = SceneSegments(ScenePoint[], [COMPARE_ARROW]))
    seg = ScenePoint[p for (a, b) in cmp.arrows for p in (_point(a), _point(b))]
    return (; triangles = SceneTriangles(_component_triangles(cmp.ghost), [COMPARE_GHOST]),
            arrows = SceneSegments(seg, [COMPARE_ARROW]))
end

# ---------------------------------------------------------------- beams

_beam_length(sess::DesignSession) =
    (L = sess.view.beam_length[]; L > 0 ? L : 2 * sess.target.target[].scale)

"""
    beam_status(sess) -> Union{Nothing,Dict{String,Symbol}}

The worst status (`:pass`, `:review`, or `:fail`) of each beam in the report that colors
the beams (`sess.view.beam_color[]`), or `nothing` when the beams are colored by group or
the report is missing. The TaLIS stay-in rows are per hemisphere, so they are skipped.
"""
function beam_status(sess::DesignSession)
    mode = sess.view.beam_color[]
    mode === :group && return nothing
    if mode === :roe
        sess.roe.report[] === nothing && return nothing
        st = Dict(:green => :pass, :amber => :review, :red => :fail)
        return Dict{String,Symbol}(k => st[v] for (k, v) in roe_tiers(sess.roe))
    end
    r = mode === :talis ? sess.talis.report[] : sess.review.report[]
    r === nothing && return nothing
    rank = Dict(:fail => 0, :review => 1, :pass => 2)
    out = Dict{String,Symbol}()
    for row in r.rows
        row isa TaLISRow && row.rule === :tas_stay_in && continue
        s = get(out, row.beam, :pass)
        out[row.beam] = rank[row.status] < rank[s] ? row.status : s
    end
    return out
end

# One color per beam. A beam that is not drawn, or an off beam while off beams are
# hidden, has zero opacity.
function _beam_colors(sess::DesignSession)
    bs = sess.beams.beams[]
    en = sess.beams.enabled[]
    pal = Dict(g => scene_color(h) for (g, h) in cluster_colors(sess.beams))
    status = beam_status(sess)
    v = sess.view
    function color(b, on, g)
        beam_drawn(v, b.name, 3) || return BEAM_HIDDEN
        on || return v.show_off[] ? BEAM_OFF : BEAM_HIDDEN
        status !== nothing && return get(STATUS_COLORS, get(status, b.name, :none), NAN_COLOR)
        return pal[g]
    end
    return SceneColor[color(b, on, g) for (b, on, g) in zip(bs, en, sess.beams.cluster[])]
end

# The beams as rays (each axis from its start to where it meets the target, with the aim
# and landing points) and as volumes (each envelope cut where it meets the target).
function _beams_layer(sess::DesignSession)
    t = sess.target.target[]
    bs = sess.beams.beams[]
    style = sess.view.beams[]
    L = _beam_length(sess)
    paths = isempty(bs) ? BeamPath[] : beam_paths(t, bs; length = L)
    cols = _beam_colors(sess)
    rays, aims, hits = SceneSegments(), ScenePoints(), ScenePoints()
    if style !== :off && !isempty(bs)
        segs = ScenePoint[]
        for p in paths
            push!(segs, _point(p.start), _point(p.stop))
        end
        rays = SceneSegments(segs, repeat(cols; inner = 2))
        aims = ScenePoints([_point(p.aim) for p in paths], cols)
        landed = [p.component !== :missed for p in paths]
        # landing markers just in front of the surface, so they do not show through it
        δ = 2e-3 * t.scale
        hp = ScenePoint[_point(p.stop - δ * normalize(p.stop - p.start)) for (p, l) in zip(paths, landed) if l]
        hits = ScenePoints(hp, cols[landed])
    end
    verts, faces, vcols = ScenePoint[], NTuple{3,Int32}[], SceneColor[]
    if style === :volumes
        for (b, col) in zip(bs, cols)
            col[4] == 0 && continue                  # not drawn, or an off beam not shown
            v, f = beam_volume(t, b; length = L)
            o = length(verts)
            append!(verts, (_point(x) for x in v))
            append!(faces, ((Int32(x[1] + o), Int32(x[2] + o), Int32(x[3] + o)) for x in f))
            append!(vcols, fill((col[1], col[2], col[3], col[4] * VOLUME_ALPHA), length(v)))
        end
    end
    return (; style, paths, colors = cols, rays, aims, hits, volumes = SceneTriangles(verts, faces, vcols))
end

# The unconverted 1ω and 2ω light of the beams it is drawn for (`shown_1w`, `shown_2w`):
# each beamlet's footprint square at the 3ω best-focus plane and, as rays, its center
# line or, as volumes, the converging square beam (`unconverted_light`, the geometry
# `talis_check` checks). Drawn whether or not the beam is on: no calculation uses it.
function _unconverted_layer(sess::DesignSession)
    v = sess.view
    style = v.beams[]
    L = _beam_length(sess)
    segs, scols = ScenePoint[], SceneColor[]
    verts, faces, vcols = ScenePoint[], NTuple{3,Int32}[], SceneColor[]
    for b in (style === :off ? () : sess.beams.beams[]), h in 1:2
        beam_drawn(v, b.name, h) || continue
        col = UNCONVERTED_COLORS[h]
        u = unconverted_light(b, h; length = L, mode = v.omega1_contour[])
        for (a, z) in (style === :rays ? vcat(u.outlines, u.axes) : u.outlines)
            push!(segs, _point(a), _point(z))
            push!(scols, col, col)
        end
        style === :volumes || continue
        o = length(verts)
        append!(verts, (_point(x) for x in u.vertices))
        append!(faces, ((Int32(x[1] + o), Int32(x[2] + o), Int32(x[3] + o)) for x in u.faces))
        append!(vcols, fill((col[1], col[2], col[3], UNCONVERTED_ALPHA), length(u.vertices)))
    end
    return (; lines = SceneSegments(segs, scols), volumes = SceneTriangles(verts, faces, vcols))
end

function _selected_beams_layer(sess::DesignSession, paths)
    segs = ScenePoint[]
    if sess.view.beams[] !== :off
        for i in selected_beams(sess)
            i <= length(paths) || continue
            push!(segs, _point(paths[i].start), _point(paths[i].stop))
        end
    end
    return (; rays = SceneSegments(segs, [BEAM_SELECTED]))
end

# ---------------------------------------------------------------- overlays

# Outline each diagnostic window of the hohlraum parts on their walls, just inside and
# just outside them (an open window is a hole; a closed one is a patch colored as a separate
# component): arcs along φ at its z edges and axial lines at its φ edges, in the part's
# frame.
function _windows_layer(sess::DesignSession)
    ts = sess.target
    hs = [p for p in ts.parts[] if p.kind === :hohlraum && !isempty(p.windows)]
    segs, cols = ScenePoint[], SceneColor[]
    isempty(hs) && return (; outlines = SceneSegments(segs, cols))
    frames = part_frames(ts)
    narc = 12
    for h in hs, w in h.windows, r in (_wall_radius_at(h, w.z) .+ (-0.01, 0.01))
        R, F = _wall_radius_at(h, w.z), frames[h.name]
        p(φ, z) = _point(to_chamber(F, (r * cos(φ), r * sin(φ), z)))
        col = w.open ? WINDOW_COLORS.open : WINDOW_COLORS.closed
        if w.round
            # A circle on the unrolled wall is plotted as arc length R φ against z.
            φ0, a = deg2rad(w.phi), w.width / 2
            q(t) = p(φ0 + a * cos(t) / R, w.z + a * sin(t))
            tq = range(0, 2π; length = 4narc + 1)
            for k in 1:4narc
                push!(segs, q(tq[k]), q(tq[k+1]))
                push!(cols, col, col)
            end
            continue
        end
        φa = deg2rad(w.phi) - w.width / 2R
        Δφ = w.width / R
        za, zb = w.z - w.height / 2, w.z + w.height / 2
        for z in (za, zb), k in 1:narc
            push!(segs, p(φa + (k - 1) * Δφ / narc, z), p(φa + k * Δφ / narc, z))
            push!(cols, col, col)
        end
        for φ in (φa, φa + Δφ)
            push!(segs, p(φ, za), p(φ, zb))
            push!(cols, col, col)
        end
    end
    return (; outlines = SceneSegments(segs, cols))
end

# The axes of the frames `drawn_triads` names: thin lines from each origin along x, y, z
# (red, green, blue), a fifth of the target's bounding radius long (0.2 mm at least),
# and the frame's name at its origin.
function _frames_layer(sess::DesignSession)
    names = drawn_triads(sess)
    isempty(names) && return (; axes = SceneSegments(), names = SceneLabels())
    fr = part_frames(sess.target)
    L = max(0.2, 0.2 * sess.target.target[].scale)
    segs, cols = ScenePoint[], SceneColor[]
    for n in names, k in 1:3
        F = fr[n]
        push!(segs, _point(F.origin), _point(F.origin + L * F.R[:, k]))
        push!(cols, TRIAD_COLORS[k], TRIAD_COLORS[k])
    end
    return (; axes = SceneSegments(segs, cols),
            names = SceneLabels([_point(fr[n].origin) for n in names], String.(names)))
end

# The TaLIS row under inspection (`focus_talis_row!`): the nearest sides of the 1ω beamlet
# as the outline of the 10% contour and the translucent worst-case clearance plane, the
# caliper from the hardware to the contour, and for a reflection its rays and the cone
# that open ports must stay outside.
function _focus_layer(sess::DesignSession)
    f = sess.talis.focus[]
    pts, cols = ScenePoint[], SceneColor[]
    segs, scols = ScenePoint[], SceneColor[]
    seg(s, col) = (push!(segs, _point(s[1]), _point(s[2])); push!(scols, col, col))
    function tris(g, col)
        for face in g.faces, i in face
            push!(pts, _point(g.vertices[i]))
            push!(cols, col)
        end
    end
    if f !== nothing && f.surface !== nothing
        tris(f.surface, FOCUS_SHEET)
        foreach(s -> seg(s, FOCUS_CONTOUR), f.surface.outline)
        seg(f.surface.caliper, FOCUS_CALIPER)
        for p in f.pinch                               # the other beams that pinch the part
            tris(p.surface, FOCUS_PINCH)
            foreach(s -> seg(s, FOCUS_CONTOUR), p.surface.outline)
            seg(p.surface.caliper, FOCUS_CALIPER)
        end
    end
    if f !== nothing && f.cone !== nothing
        tris(f.cone, FOCUS_CONE)
        seg(f.cone.incident, FOCUS_RAY)
        seg(f.cone.reflected, FOCUS_RAY)
        seg(f.cone.port, FOCUS_PORT)
        foreach(s -> seg(s, FOCUS_PORT), f.cone.ring)
    end
    return (; triangles = SceneTriangles(pts, cols), lines = SceneSegments(segs, scols))
end

# The keep-out map of the session on its sphere or plane (`show_corridor!`): each cell in
# the color of its drawing class, the open region faint so that the target shows through.
function _corridor_layer(sess::DesignSession)
    m = sess.corridor.map[]
    m === nothing && return (; triangles = SceneTriangles(), surface = :none, origin = _point((0, 0, 0)),
                             radius = 0f0)
    g = corridor_surface(m; tight = sess.talis.tight[])
    col = [scene_color(CORRIDOR_COLORS[k], CORRIDOR_OPACITY[k]) for k in 1:6]
    pts = ScenePoint[_point(g.vertices[i]) for f in g.faces for i in f]
    return (; triangles = SceneTriangles(pts, repeat([col[k] for k in g.fills]; inner = 3)),
            surface = m.surface, origin = _point(m.origin), radius = Float32(m.radius))
end

_no_sight() = (; id = nothing, image = nothing, frame = SceneSegments(ScenePoint[], [SIGHT_FRAME]),
               pixels = SceneTriangles(), values = Float64[], limits = (0.0, 1.0), colormap = FIELD_COLORMAP,
               opacity = SIGHT_OPACITY)

function _sight_layer(s::SceneLayers)
    sess = s.sess
    id = s.sight[]
    id === nothing && return _no_sight()
    f = sess.view.color[]
    # the field of the body, else what the drive gives; nothing once the definition is gone
    im = try
        f in DRIVE_FIELDS ? sight_image(sess, id; field = f) : sight_image(sess, id)
    catch err
        err isa ArgumentError || rethrow()
        try
            sight_image(sess, id)
        catch err2
            err2 isa ArgumentError || rethrow()
            s.sight[] = nothing
            return _no_sight()
        end
    end
    l, cam = im.line, im.camera
    t = sess.target.target[]
    # the outline: circles across the axis and generators along it
    e1, e2 = cam.right, cam.up
    circle(o, r) = [o + r * (cos(a) * e1 + sin(a) * e2) for a in range(0, 2π; length = 49)]
    seg = ScenePoint[]
    ring(o, r) = (q = circle(o, r); for k in 1:48 push!(seg, _point(q[k]), _point(q[k+1])) end)
    D = isfinite(l.distance) ? l.distance : Inf
    reach = 3 * max(t.scale, l.radius)
    L = min(D, reach)
    rad(x) = l.radius + (isfinite(D) ? (l.end_radius - l.radius) * x / D : 0.0)
    ring(l.center, l.radius)
    ring(l.center + L * l.axis, rad(L))
    D <= reach && l.end_radius == 0 &&
        foreach(w -> push!(seg, _point(l.center + D * l.axis - 0.05 * l.radius * w),
                           _point(l.center + D * l.axis + 0.05 * l.radius * w)), (e1, e2))
    s0 = l.through ? -reach : 0.0
    l.through && ring(l.center + s0 * l.axis, l.radius)
    for a in range(0, 2π; length = 9)[1:8]
        w = cos(a) * e1 + sin(a) * e2
        push!(seg, _point(l.center + s0 * l.axis + l.radius * w), _point(l.center + L * l.axis + rad(L) * w))
    end
    # the image in the plane of the center of the view, as the diagnostic sees it: one
    # square per pixel that the line of sight meets (row 1 at the top)
    vals = im.values
    ny, nx = size(vals)
    w, h = cam.width / nx, cam.height / ny
    corner(i, j) = l.center + (j - 1 - nx / 2) * w * e1 + (ny / 2 - i + 1) * h * e2
    pts, cols, values = ScenePoint[], SceneColor[], Float64[]
    for j in 1:nx, i in 1:ny
        x = vals[i, j]
        isnan(x) && continue
        a, b, c, d = _point(corner(i, j)), _point(corner(i, j + 1)), _point(corner(i + 1, j + 1)), _point(corner(i + 1, j))
        push!(pts, a, b, c, a, c, d)
        if im.field === :visible
            k = x > 0.5 ? SIGHT_SEEN : SIGHT_OTHER
            push!(cols, k, k, k, k, k, k)
        else
            push!(values, x)
        end
    end
    lo, hi = 0.0, 1.0
    if im.field !== :visible
        fin = filter(isfinite, vals)
        lo, hi = isempty(fin) ? (0.0, 1.0) : extrema(fin)
        im.field === :laser && (lo = 0.0)
        hi > lo || (hi = lo + 1)
        # on the scale of the body when it shows the same field
        body = scene_layer(s, :coloring)
        f === im.field && body.kind === :values && ((lo, hi) = body.limits)
    end
    return (; id, image = im, frame = SceneSegments(seg, [SIGHT_FRAME]), pixels = SceneTriangles(pts, cols),
            values, limits = (lo, hi), colormap = FIELD_COLORMAP, opacity = SIGHT_OPACITY)
end

# ---------------------------------------------------------------- picking

"""
    pick_surface(s::SceneLayers, origin, direction) -> (distance, triangle)

Return the first drawn target surface along a ray and the distance to it, or `(Inf, 0)`
when the ray meets none. The ray passes through cut-away points and invisible components.
An opaque surface takes precedence over a see-through one in front of it, so a click
selects through a semi-transparent or wireframe component, as CAD tools do.
"""
function pick_surface(s::SceneLayers, o, d)
    t = s.sess.target.target[]
    drawn, r = scene_layer(s, :body).drawn, scene_layer(s, :cut).region
    length(drawn) == length(t.tri_area) || return (Inf, 0)
    o, d = Vec3(o...), Vec3(d...)
    traveled = 0.0
    see = (Inf, 0)
    for _ in 1:256
        τ, tri = Briareus.closest_hit(t.bvh, o, d)
        tri == 0 && break
        traveled += τ
        x = o + τ * d
        if drawn[tri] > 0 && !is_cut(r, t.components[t.tri_comp[tri]].name, x)
            drawn[tri] == 1 && return (traveled, Int(tri))
            see[2] == 0 && (see = (traveled, Int(tri)))
        end
        step = 1e-6 * max(t.scale, 1.0)
        o = x + step * d
        traveled += step
    end
    return see
end

"""
    pick_ghost(sess, origin, direction) -> (distance, name)

Return the first shown component left out of the calculations along a ray and the
distance to it, or `(Inf, :none)` when the ray meets none. These components are drawn
whole, so the cutaway does not apply.
"""
function pick_ghost(sess::DesignSession, o, d)
    g = sess.target.ghost[]
    g === nothing && return (Inf, :none)
    v = sess.view
    o, d = Vec3(o...), Vec3(d...)
    traveled = 0.0
    for _ in 1:64
        τ, tri = Briareus.closest_hit(g.bvh, o, d)
        tri == 0 && return (Inf, :none)
        traveled += τ
        name = g.components[g.tri_comp[tri]].name
        display_mode(v, name) === :invisible || return (traveled, name)
        step = 1e-6 * max(g.scale, 1.0)
        o = o + (τ + step) * d
        traveled += step
    end
    return (Inf, :none)
end

"""
    pick_beam(s::SceneLayers, pixel, project; pixels = PICK_PIXELS) -> Union{Nothing,Int}

Return the index of the beam whose drawn axis passes nearest `pixel`, or `nothing` when no
axis passes within `pixels`. `project(point)` returns the pixel of a scene point for the
renderer's camera.
"""
function pick_beam(s::SceneLayers, px, project; pixels::Real = PICK_PIXELS)
    sess = s.sess
    sess.view.beams[] === :off && return nothing
    best, bi = Float64(pixels), nothing
    bs = sess.beams.beams[]
    en, off = sess.beams.enabled[], sess.view.show_off[]
    for (i, p) in enumerate(scene_layer(s, :beams).paths)
        i <= length(bs) && (!beam_drawn(sess.view, bs[i].name, 3) || !(off || en[i])) && continue
        d = _segment_distance(px, project(p.start), project(p.stop))
        d < best && ((best, bi) = (d, i))
    end
    return bi
end

function _segment_distance(p, a, b)
    ab = (b[1] - a[1], b[2] - a[2])
    L2 = ab[1]^2 + ab[2]^2
    s = L2 > 0 ? clamp(((p[1] - a[1]) * ab[1] + (p[2] - a[2]) * ab[2]) / L2, 0.0, 1.0) : 0.0
    return hypot(p[1] - a[1] - s * ab[1], p[2] - a[2] - s * ab[2])
end

"""
    pick_scene(s::SceneLayers, origin, direction; pixel = nothing, project = nothing) -> NamedTuple

Return what a pointer ray selects, as `(; kind, id, triangle, beam, distance)`. `kind` is
`:beam`, `:ghost`, `:surface`, or `:none`, and `id` is the model-tree node to select. A
beam near `pixel` ([`pick_beam`](@ref), checked when `pixel` and `project` are given)
takes precedence over surfaces. A component left out of the calculations is picked when it
lies in front of the first target surface. `triangle` is the target triangle of a
`:surface` pick, and `distance` is measured along the ray.
"""
function pick_scene(s::SceneLayers, o, d; pixel = nothing, project = nothing)
    sess = s.sess
    bi = pixel === nothing || project === nothing ? nothing : pick_beam(s, pixel, project)
    bi === nothing || return (; kind = :beam, id = picked_beam_id(sess, bi), triangle = 0, beam = bi, distance = NaN)
    τ, tri = pick_surface(s, o, d)
    τg, ghost = pick_ghost(sess, o, d)
    τg < τ && return (; kind = :ghost, id = component_id(sess.target, ghost), triangle = 0, beam = 0, distance = τg)
    tri == 0 && return (; kind = :none, id = "", triangle = 0, beam = 0, distance = Inf)
    t = sess.target.target[]
    return (; kind = :surface, id = component_id(sess.target, t.components[t.tri_comp[tri]].name), triangle = tri,
            beam = 0, distance = τ)
end

"""
    pick_text(s::SceneLayers, pick) -> String

Describe what [`pick_scene`](@ref) returned in one line, for a readout under the pointer.
A beam is named with its group and port angles. A surface is named by its component,
followed by the value that colors the picked triangle (with the unit from the scale's
label) or, in a 1ω color mode, by the facet's verdict. The text is empty for a pick of
nothing.
"""
function pick_text(s::SceneLayers, pick)
    sess = s.sess
    if pick.kind === :beam
        b = sess.beams.beams[][pick.beam]
        θ, φ = port_angles(b)
        group = sess.beams.cluster[][pick.beam]
        return @sprintf("%s, group %s, port θ %.4g°, φ %.4g°", b.name, group, θ, mod(φ, 360))
    elseif pick.kind === :ghost
        return component_label(Symbol(split(pick.id, ':'; limit = 2)[end])) * ", not in the calculations"
    elseif pick.kind === :surface
        t = sess.target.target[]
        c = t.components[t.tri_comp[pick.triangle]]
        # a hohlraum piece as the model tree names it, after its part when the target has several
        several = length(unique(q.part for q in t.components if _is_piece(q))) > 1
        name = !_is_piece(c) ? component_label(c.name) :
               (several ? String(c.part) * ", " : "") * piece_label(c.name, c.part)
        verdict = _disposition_text(sess, pick.triangle)
        isempty(verdict) || return name * ": " * verdict
        col = scene_layer(s, :coloring)
        (col.kind === :values && isfinite(col.values[pick.triangle])) || return name
        unit = match(r"\(([^)]*)\)", col.label)
        return name * ", " * scale_text(col.values[pick.triangle]) * (unit === nothing ? "" : " " * unit[1])
    end
    return ""
end

"""
    select_pick!(sess, pick; add = false) -> sess

Select what [`pick_scene`](@ref) returned. With `add`, the node joins the selection, and
a pick of nothing leaves the selection unchanged. Without `add`, a pick of nothing clears
the selection. In a 1ω color mode, a surface pick also reports the facet's verdict
([`pick_disposition!`](@ref)).
"""
function select_pick!(sess::DesignSession, pick; add::Bool = false)
    if pick.kind === :none
        add || select!(sess.view, "")
    else
        add ? select_add!(sess.view, pick.id) : select!(sess.view, pick.id)
        pick.kind === :surface && pick_disposition!(sess, pick.triangle)
    end
    return sess
end

"""
    selection_bounds(sess) -> Union{Nothing,Tuple{Vec3,Float64}}

Return the center and radius of a sphere that bounds the selected components, or the aim
and landing points of the selected beams. The result is `nothing` without a component or
beam selection.
"""
function selection_bounds(sess::DesignSession)
    t = sess.target.target[]
    names = with_lips(selected_components(sess))      # an entrance hole with its lip
    pts = Vec3[]
    if !isempty(names)
        # the selected components, in the calculations or excluded (drawn as ghosts)
        for tt in (t, sess.target.ghost[])
            tt === nothing && continue
            for k in eachindex(tt.tri_area)
                c = tt.components[tt.tri_comp[k]]
                (c.name in names || c.part in names) || continue     # all pieces of a part made in pieces
                push!(pts, tt.tri_v0[k], tt.tri_v0[k] + tt.tri_e1[k], tt.tri_v0[k] + tt.tri_e2[k])
            end
        end
    else
        idx = selected_beams(sess)
        isempty(idx) && return nothing
        for i in idx
            p = beam_path(t, sess.beams.beams[][i])
            push!(pts, p.aim, p.stop)
        end
    end
    isempty(pts) && return nothing
    lo = reduce((a, b) -> min.(a, b), pts)
    hi = reduce((a, b) -> max.(a, b), pts)
    return Vec3((lo + hi) / 2), max(norm(hi - lo) / 2, 0.05 * t.scale)
end

"""
    selection_center(sess) -> Union{Nothing,Vec3}

Return the center of [`selection_bounds`](@ref), which a 3D view uses as its rotation
pivot, or `nothing` without a component or beam selection.
"""
selection_center(sess::DesignSession) = (b = selection_bounds(sess); b === nothing ? nothing : b[1])
