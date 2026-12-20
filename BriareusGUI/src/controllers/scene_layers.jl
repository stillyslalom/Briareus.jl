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
const HIGHLIGHT = scene_color(SELECTION_COLOR, 0.8)
const HIDDEN_HIGHLIGHT = scene_color(SELECTION_COLOR, 0.2)  # a selected part that is hidden
const HIGHLIGHT_OUTLINE = scene_color(SELECTION_COLOR, 0.9) # its outline, drawn over other parts
const GHOST = _rgba(0.6, 0.6, 0.65, 0.18)              # components left out of the calculations
const SWEEP_GHOST = _rgba(0.9, 0.6, 0.0, 0.35)         # the moved parts at the selected sweep step
const COMPARE_GHOST = _rgba(0.55, 0.3, 0.75, 0.3)      # the differing parts of a reference design
const COMPARE_ARROW = _rgba(0.45, 0.15, 0.65)          # and the shifts of its beam aims
const BEAM_SELECTED = scene_color(SELECTION_COLOR)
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
const SIGHT_LIFT = 0.25                                # image lift off the surfaces, in pixel sizes
const SIGHT_PIXELS = 256                               # pixels across the image of the view
const SIGHT_GRAZING = 0.15                             # least cosine in the projection of an image pixel
const FOCUS_SHEET = _rgba(0.84, 0.37, 0.0, 0.3)
const FOCUS_PINCH = _rgba(0.8, 0.47, 0.65, 0.3)
const FOCUS_CONE = _rgba(0.9, 0.62, 0.0, 0.22)
const FOCUS_CONTOUR = _rgba(0.84, 0.37, 0.0)
const FOCUS_CALIPER = _rgba(0.0, 0.0, 0.0)
const FOCUS_RAY = _rgba(0.8, 0.0, 0.0)
const FOCUS_PORT = _rgba(0.0, 0.45, 0.7)
const WINDOW_COLORS = (closed = _rgba(0.08, 0.08, 0.08), open = _rgba(0.9, 0.3, 0.1))
const OPENING_COLORS = (fill = _rgba(0.9, 0.3, 0.1, 0.2), edge = _rgba(0.9, 0.3, 0.1))
const TRIAD_COLORS = (_rgba(0.85, 0.2, 0.2), _rgba(0.2, 0.65, 0.25), _rgba(0.2, 0.4, 0.9))

"How near (pixels) a click must fall to a drawn beam axis to pick the beam."
const PICK_PIXELS = 7.0

# ---------------------------------------------------------------- the layers

"""
Names of the scene layers, in the order [`scene_layers`](@ref) first builds them.
"""
const SCENE_LAYERS = (:frames, :ghost, :body, :cut, :coloring, :beams, :unconverted, :selected_beams, :windows,
                      :openings, :highlight, :sweep, :focus, :corridor, :comparison, :sight, :measure, :models)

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
    MeasurePoint(position, feature, snapped)

An end of a measurement in the 3D view: `position` in chamber coordinates (mm), and the
words for the point. A point snapped to a feature (`snapped`) has the feature's name as
`feature`, such as `"TCC"`, `"the aim point of Q31T"`, or `"the center of capsule"`. A
point on a drawn surface has the component's name.
"""
struct MeasurePoint
    position::Vec3
    feature::String
    snapped::Bool
end

# The state of the measure tool. It is stored beside the scene layers and outside the
# session, so a measurement is neither an undo step nor saved with the session. `start`
# is the first point, and `stop` is the second point, which follows the pointer until a
# click fixes it (`fixed`). `pointer` is the point under the pointer, and `snaps` caches
# the snap points for the scene in `snaps_key`.
mutable struct MeasureState
    active::Bool
    start::Union{Nothing,MeasurePoint}
    stop::Union{Nothing,MeasurePoint}
    fixed::Bool
    pointer::Union{Nothing,MeasurePoint}
    snaps::Vector{MeasurePoint}
    snaps_key::Any
end
MeasureState() = MeasureState(false, nothing, nothing, false, nothing, MeasurePoint[], nothing)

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
    measure::MeasureState                            # the measure tool (`set_measuring!`)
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
    scene_layers(sess::DesignSession) -> SceneLayers

Build the 3D scene of `sess` as data and keep it current. Each layer is rebuilt when one
of its input session observables changes. A layer is a `NamedTuple` whose geometry fields
are [`SceneTriangles`](@ref), [`SceneSegments`](@ref), [`ScenePoints`](@ref), or
[`SceneLabels`](@ref) values.

| Layer | Fields |
|---|---|
| `:body` | `opaque`, `translucent` (triangles), `wire` (segments), their source triangles (`opaque_source`, `translucent_source`, `wire_source`), `target`, `components` (names), `component` (per target triangle), `drawn` (for picking) |
| `:cut` | `region` (a [`CutRegion`](@ref), for picking), `kind`, `axis`, `from`, `toward`, `azimuth`, `width`, `range`, `normal`, `offset`, `components`, `sections` |
| `:coloring` | `kind`, `mode`, `colors` or `values`, `limits`, `colormap`, `nan_color`, `label`, `colorbar`, `scale`, `log`, `locked`, `adjustable` |
| `:highlight` | `triangles` (the selected components) and `source` (the target triangle of each, or 0 for a part left out of the calculations), `hidden` (hidden selected parts), and `outline` (the selection's boundary and sharp edges) with `outline_source` |
| `:ghost` | `triangles` (components left out of the calculations) |
| `:sweep` | `triangles` (the moved parts at the selected sweep step) |
| `:comparison` | `triangles` (the differing parts of a reference design), `arrows` (the shifts of its beam aims) |
| `:beams` | `style`, `paths`, `colors` (one per beam), `rays`, `aims`, `hits`, `volumes` |
| `:unconverted` | `lines`, `volumes` (the 1ω and 2ω light) |
| `:models` | `cbet` (power changes along beam axes), `bubble` (annuli), and `rocket` (ablation front) at the time cursor |
| `:selected_beams` | `rays` |
| `:windows` | `outlines` (the diagnostic windows of the hohlraum parts) |
| `:openings` | `triangles` and `outlines` (the apertures that the drive fitted to its cavity's openings, [`fitted_openings`](@ref)) |
| `:frames` | `axes`, `names` (the drawn frame triads) |
| `:focus` | `triangles`, `lines` (the TaLIS row under inspection) |
| `:corridor` | `triangles` (the keep-out map), `surface`, `origin`, `radius` |
| `:sight` | `id`, `image`, `frame` (the outline of the line of sight), `pixels` (two triangles per image pixel), `values` (one per pixel, or empty when `pixels` has colors), `limits`, `colormap`, `opacity` |
| `:measure` | `active`, `segment` and `points` (the measure tool's measurement and the point under the pointer), `pair` and `pair_points` (the nearest points of two selected parts), `labels` (their distances) |

In the `:body` layer, the source fields give the target triangle of every drawn piece, and
`component` gives the component index of each target triangle. The body pieces take
their colors from the `:coloring` layer through their source triangles, so a change of
the displayed field rebuilds only that layer. A renderer draws the `rays` of the
`:beams` layer in the `:rays` style and its `volumes` in the `:volumes` style.
[`show_sight!`](@ref), [`show_comparison!`](@ref), and [`set_measuring!`](@ref) set the
three overlays that are not stored in session observables.

The `:coloring` fields are the following.

- `kind`: `:colors` or `:values`.
- `mode`: the color mode drawn on the body, which is `:component` when the chosen drive
  field has no values for the target.
- `colors` or `values`: one entry per target triangle. `limits`, `colormap`, and
  `nan_color` apply to values.
- `colorbar`: whether a renderer shows a scale, with `label` as its title.
- `scale`: the scale texts at the low end, middle, and high end.
- `log`: whether the scale is logarithmic between the limits.
- `locked`: whether the user set the limits.
- `adjustable`: whether the scale accepts both settings (see [`set_color_scale!`](@ref)).

The body and highlight layers contain whole triangles, and the `:cut` layer describes the
region that the cutaway removes, for a renderer that discards it while drawing. A change
of the cut therefore rebuilds only the `:cut` layer. Its `kind` is `:none`, `:sector`, or
`:plane`. A sector has `axis`, azimuth basis `from` and `toward`, `azimuth` and `width`
(degrees), and `range` along the axis, and a plane has `normal` and `offset`.
`components` has 1 for each target component that the cut applies to, and `sections`
contains segments where the cut crosses a surface. These segments are the edges of the
pieces that [`cut_triangle`](@ref) keeps.

[`is_cut`](@ref) defines which points of a cut component are removed. In a sector, a
point is removed within `width / 2` of `azimuth` about `axis`, measured from `from`
toward `toward`, and within `range` along the axis. For a plane, a point is removed where
`normal · p > offset`.
"""
function scene_layers(sess::DesignSession)
    s = SceneLayers(sess, Dict(n => SceneLayer(0, 0.0, nothing) for n in SCENE_LAYERS), Any[],
                    Ref{Union{Nothing,String}}(nothing), Ref{Any}(nothing), MeasureState())
    foreach(n -> _set_layer!(s, n), SCENE_LAYERS)
    dr, v, tl = sess.drive, sess.view, sess.talis
    sight() = s.sight[] === nothing ? () : (:sight,)
    cuts = (v.cutaway, v.cut_azimuth, v.cut_width, v.cut_components, v.cut_kind, v.cut_axis, v.cut_range,
            v.cut_point, v.cut_normal, v.cut_shift)
    # No session observable stores the sight, comparison, and measurement overlays, so they
    # are cleared here on a new design. The measure tool stays active.
    on(sess.designs) do _
        s.sight[] = nothing
        s.comparison[] = nothing
        _clear_measurement!(s.measure)
        _rebuild!(s, :sight, :comparison, :measure)
    end
    # The nearest points of two selected parts follow the selection and the parts.
    onany((_...) -> _rebuild!(s, :measure), v.selection, v.extra, sess.target.target, sess.target.ghost)
    on(_ -> _rebuild!(s, :focus), tl.focus)
    onany((_...) -> _rebuild!(s, :corridor), sess.corridor.map, tl.tight)
    onany((_...) -> v.color[] in DISPOSITION_MODES && _rebuild!(s, :coloring), tl.disposition, tl.tight,
          tl.hide_curved)
    on(_ -> _rebuild!(s, :body, :cut, :coloring, sight()...), sess.target.target)
    on(_ -> _rebuild!(s, :body, :cut, :coloring, :highlight), v.display)
    onany((_...) -> _rebuild!(s, :cut), cuts...)
    onany((_...) -> _rebuild!(s, :coloring, sight()...), dr.result, v.color)
    onany((_...) -> _rebuild!(s, :coloring), dr.field, v.color_limits, v.color_log)
    tm, bt, ts = sess.time, sess.beams, sess.target
    function playback()
        h = tm.history[]
        visible = any(!isempty, values(scene_layer(s, :models)))
        active = h !== nothing && any(!isnothing, h.models) && !isnan(tm.cursor[])
        visible || active ? _rebuild!(s, :coloring, :models) : _rebuild!(s, :coloring)
    end
    onany((_...) -> playback(), tm.cursor, tm.history)
    # Clear the overlays and restore static coloring when an edit invalidates playback.
    onany(tm.models, tm.pulses, tm.prepulse, bt.beams, bt.enabled, bt.unconverted, dr.scenario,
          dr.unconverted_ratio, dr.cavity, dr.cavity_point, dr.films, dr.omitted, dr.beam_model,
          dr.profile, ts.target, ts.building, ts.parts) do _...
        time_step(tm) === nothing || playback()
    end
    onany((_...) -> _rebuild!(s, :beams, :unconverted, :selected_beams), sess.target.target, sess.beams.beams,
          sess.beams.enabled, sess.beams.cluster, v.beams, v.beam_color, v.beam_length, sess.roe.report,
          sess.review.report, tl.report, v.hidden_beams, v.show_off, v.shown_1w, v.shown_2w, v.omega1_contour)
    onany((_...) -> _rebuild!(s, :highlight, :selected_beams), v.selection, v.extra, sess.target.target,
          sess.beams.beams, sess.beams.cluster)
    on(_ -> _rebuild!(s, :windows), sess.target.target)
    # A drive without fitted apertures leaves an empty layer empty, without a rebuild.
    onany(dr.scenario, sess.target.target) do _...
        isempty(fitted_openings(dr)) && isempty(scene_layer(s, :openings).triangles.positions) && return
        _rebuild!(s, :openings)
    end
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

Return two bounding spheres, each as `(center, radius)` in mm. The `target` sphere bounds
the drawn parts of the target, and a 3D view fits its home view (Fit, the standard views,
and the view from a port) to this sphere. Hidden parts and parts outside the calculations
do not enlarge it. The sphere is centered on the drawn parts' bounding box, or on target
chamber center when that gives a smaller sphere. The `overlay` sphere, about target
chamber center, bounds every point in every layer, including the whole target, the beams
at their drawn length, 1ω and 2ω light, excluded parts, keep-out map, and other
overlays. A 3D view that sets its clip planes from the `overlay` sphere clips no layer
content.
"""
function scene_bounds(s::SceneLayers)
    body = s.layers[:body]
    return (; target = body.data.home,
            overlay = (Vec3(0.0, 0.0, 0.0), maximum(l -> l.reach, values(s.layers))))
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
    name === :body && return _body_layer(sess)
    name === :cut && return _cut_layer(sess, scene_layer(s, :body))
    name === :coloring && return _coloring_layer(sess, scene_layer(s, :body))
    name === :highlight && return _highlight_layer(sess, scene_layer(s, :body))
    name === :ghost && return _ghost_layer(sess)
    name === :sweep && return _sweep_layer(sess)
    name === :comparison && return _comparison_layer(s.comparison[])
    name === :beams && return _beams_layer(sess)
    name === :unconverted && return _unconverted_layer(sess)
    name === :selected_beams && return _selected_beams_layer(sess, scene_layer(s, :beams).paths)
    name === :windows && return _windows_layer(sess)
    name === :openings && return _openings_layer(sess)
    name === :frames && return _frames_layer(sess)
    name === :focus && return _focus_layer(sess)
    name === :corridor && return _corridor_layer(sess)
    name === :sight && return _sight_layer(s)
    name === :measure && return _measure_layer(s)
    name === :models && return _models_layer(sess)
    throw(ArgumentError("no scene layer $name; the layers are $(join(SCENE_LAYERS, ", "))"))
end

# These overlays describe the history on the fixed design. They do not change the
# target mesh, ray intersections, or picking.
function _models_layer(sess)
    k = time_step(sess.time)
    (k === nothing || history_stale(sess)) &&
        return (; cbet = SceneSegments(), bubble = SceneTriangles(), rocket = SceneSegments())
    (; cbet, bubble, rocket) = sess.time.history[].models
    rays, colors = ScenePoint[], SceneColor[]
    _cbet_segments(sess.beams.beams[], cbet, k) do a, b, change
        color = scene_color(change > 0 ? "#00CD87" : "#FF4270")
        push!(rays, _point(a), _point(b))
        push!(colors, color, color)
    end
    annuli, front = ScenePoint[], ScenePoint[]
    if bubble !== nothing && bubble.depth[k] > 0
        R = bubble.radius
        r = R - bubble.depth[k]
        point(a, radius, z) = _point((radius * cosd(a), radius * sind(a), z))
        for z in bubble.z
            z === nothing && continue
            for a in 0:5:355
                p, q = point(a, r, z), point(a + 5, R, z)
                push!(annuli, p, point(a, R, z), q, p, q, point(a + 5, r, z))
            end
        end
    end
    if rocket !== nothing && isfinite(rocket.radius[k])
        r = rocket.radius[k]
        for (u, v) in ((1, 2), (2, 3), (3, 1))
            circle(a) = _point(rocket.center + r * (cosd(a) * CHAMBER.R[:, u] + sind(a) * CHAMBER.R[:, v]))
            for a in 0:5:355
                push!(front, circle(a), circle(a + 5))
            end
        end
    end
    return (; cbet = SceneSegments(rays, colors),
            bubble = SceneTriangles(annuli, [scene_color("#00B4FF", 0.42)]),
            rocket = SceneSegments(front, [scene_color("#00FFEF")]))
end

"""
    show_sight!(s::SceneLayers, id) -> image
    clear_sight!(s::SceneLayers) -> s

Show the view from diagnostic `id` in the `:sight` layer, or remove it. The layer contains
the outline of the line-of-sight volume and the diagnostic image ([`sight_image`](@ref)).
Each image pixel is drawn on the surface that its line of sight meets, so the image
covers the observed surfaces from every camera direction. The outline consists of the
field of view at the view center, generators toward the optic, and the pinhole when it
lies within reach of the target.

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

Show a reference design in the `:comparison` layer, or remove it. The layer contains the
reference parts that moved, changed, or were removed (`comparison.ghost`), drawn at their
reference positions. For each beam whose aim moved, it also contains a segment from the
reference aim to the current aim (`comparison.arrows`).
"""
show_comparison!(s::SceneLayers, comparison) = (s.comparison[] = comparison; _rebuild!(s, :comparison))
clear_comparison!(s::SceneLayers) = (s.comparison[] = nothing; _rebuild!(s, :comparison))

# ---------------------------------------------------------------- the target

# Return the draw code of each triangle from its component's display mode: 0 for a
# triangle that is not drawn (invisible, or an aperture), 1 for opaque, and 2 for
# see-through (semi-transparent or wireframe). An entrance hole's closing lip is drawn
# like its hole.
function _drawn_triangles(t::Target, v::ViewState)
    out = zeros(UInt8, length(t.tri_area))
    for k in eachindex(t.tri_area)
        t.tri_opaque[k] || continue
        m = display_mode(v, shown_component(t.components[t.tri_comp[k]].name))
        out[k] = m === :opaque ? 0x01 : m === :invisible ? 0x00 : 0x02
    end
    return out
end

# Return the target with each drawn triangle whole, in its component's display mode:
# opaque, semi-transparent, or as three edges. The cut is described separately, in the
# `:cut` layer.
function _body_layer(sess::DesignSession)
    t = sess.target.target[]
    v = sess.view
    drawn = _drawn_triangles(t, v)
    # Triangles drawn in each mode, each with its target index.
    opaque, otri = ScenePoint[], Int32[]
    clear, ctri = ScenePoint[], Int32[]
    wire, wtri = ScenePoint[], Int32[]
    for k in eachindex(t.tri_area)
        drawn[k] == 0 && continue
        mode = display_mode(v, shown_component(t.components[t.tri_comp[k]].name))
        a, b, c = _point(t.tri_v0[k]), _point(t.tri_v0[k] + t.tri_e1[k]), _point(t.tri_v0[k] + t.tri_e2[k])
        if mode === :opaque
            push!(opaque, a, b, c)
            push!(otri, k)
        elseif mode === :transparent
            push!(clear, a, b, c)
            push!(ctri, k)
        elseif mode === :wireframe
            push!(wire, a, b, b, c, c, a)
            push!(wtri, k, k, k)
        end
    end
    return (; target = t, drawn, components = Symbol[c.name for c in t.components],
            component = t.tri_comp, opaque = SceneTriangles(opaque), opaque_source = otri,
            translucent = SceneTriangles(clear), translucent_source = ctri,
            wire = SceneSegments(wire, SceneColor[]), wire_source = wtri, home = _drawn_sphere(t, drawn))
end

# Return the sphere `(center, radius)` that a 3D view fits (`scene_bounds`): a sphere
# about the drawn triangles of `t`, so that hidden parts do not enlarge it. The sphere is
# centered on the triangles' bounding box, or on TCC when that gives the smaller radius.
# Without a drawn triangle, it is the target's bounding sphere about TCC.
function _drawn_sphere(t::Target, drawn::AbstractVector{UInt8})
    lo, hi = fill(Inf, 3), fill(-Inf, 3)
    corners(k) = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
    for k in eachindex(drawn)
        drawn[k] == 0 && continue
        for p in corners(k)
            lo .= min.(lo, p)
            hi .= max.(hi, p)
        end
    end
    origin = Vec3(0.0, 0.0, 0.0)
    all(isfinite, lo) || return (origin, Float64(t.scale))
    c = Vec3((lo .+ hi) ./ 2)
    rc, r0 = 0.0, 0.0
    for k in eachindex(drawn)
        drawn[k] == 0 && continue
        for p in corners(k)
            rc = max(rc, norm(p - c))
            r0 = max(r0, norm(p))
        end
    end
    return rc < r0 ? (c, rc) : (origin, r0)
end

# Return the cutaway layer. It contains the region for picking, the region that a
# renderer removes from the whole body and highlight triangles, and the cut edges in
# `sections`.
function _cut_layer(sess::DesignSession, body)
    t = sess.target.target[]
    r = cut_region(sess.view; scale = t.scale)
    kind = r.kind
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

# Return whether the triangle (a, b, c) reaches a plane that bounds the cut. Only such a
# triangle can contain a cut edge.
_touches_cut(r::CutRegion, a, b, c) =
    any(r.planes) do (n, d)
        fa, fb, fc = dot(n, a) - d, dot(n, b) - d, dot(n, c) - d
        min(fa, fb, fc) <= r.tol && max(fa, fb, fc) >= -r.tol
    end

# Return the body coloring: a drive field when one is chosen and computed for this
# target. When the drive history is shown, the values are taken at the time cursor's step
# (`cursor_values`).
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
    return _on_target(nelements(t), idx, vals)
end

# `log` draws the values on a logarithmic scale, `locked` states that the user set the
# limits, and `adjustable` that the scale takes a locked range and a logarithmic scale
# (`set_color_scale!`).
_coloring(kind::Symbol; mode::Symbol = :component, colors = SceneColor[], values = Float64[], limits = (0.0, 1.0),
          colormap::Symbol = FIELD_COLORMAP, nan_color = NAN_COLOR, label = "", colorbar = kind === :values,
          log::Bool = false, locked::Bool = false, adjustable::Bool = false) =
    (; kind, mode, colors, values, limits, colormap, nan_color, label, colorbar,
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

Return the texts for the low end, middle, and high end of a color scale with the limits
`(lo, hi)` ([`scale_text`](@ref)). The middle of a logarithmic scale (`log`, which needs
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
    label = parity ? "Absorbed laser intensity, Briareus − VisRad (W/cm²)" :
            DRIVE_FIELD_LABELS[v.color[]] * (isempty(at) ? "" : " at " * at[5:end])
    return _coloring(:values; mode = v.color[], values, limits = (lo, hi),
                     colormap = parity ? MARGIN_COLORMAP : FIELD_COLORMAP,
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
            # MOCK-UP: a flat face under review is red, and 2 added to its opacity marks the
            # triangle for the renderer's hatch.
            flat = scene_color("#C8102E", 3)
            for k in used
                colors[k] = (st[k] === :review && d.R1[k] == Inf) ? flat : pal[st[k]]
            end
        end
        return _coloring(:colors; mode = sess.view.color[], colors)
    end
    lim = DISPOSITION_RANGE
    values = fill(NaN, n)
    for k in used
        d.status[k] === :unchecked || (values[k] = clamp(d.margin[k], -lim, lim))
    end
    return _coloring(:values; mode = sess.view.color[], values, limits = (-lim, lim), colormap = MARGIN_COLORMAP,
                     nan_color = unchecked,
                     label = "Worst-case 1ω clearance margin (mm)")
end

# Every selected component, part, and window, with the components of an assembly's parts.
# Apertures and hidden parts are not drawn, and they are highlighted anyway. The
# `triangles` are whole, and `source` contains the target triangle index of each, so
# that the `:cut` layer can cut its component. The triangles of a hidden part are in
# `hidden` and are drawn faintly, so that they do not cover the drawn parts around them.
function _highlight_layer(sess::DesignSession, body)
    t = sess.target.target[]
    v = sess.view
    names = Set{Symbol}(selected_components(sess))
    pts = ScenePoint[]
    source = Int32[]
    faint = ScenePoint[]
    edges, edge_source = ScenePoint[], Int32[]
    if !isempty(names) && length(body.drawn) == length(t.tri_area)
        lipped = Set{Symbol}(with_lips(names))        # an entrance hole with its closing lip
        # in the calculations, or left out of them (highlighted on the ghost, drawn whole:
        # no cut); a part made in pieces with all of them
        for tt in (t, sess.target.ghost[])
            tt === nothing && continue
            cis = findall(x -> x.name in lipped || x.part in names, tt.components)
            isempty(cis) && continue
            hidden = Set(i for i in cis if display_mode(v, shown_component(tt.components[i].name)) === :invisible &&
                                           tt.components[i].kind !== :aperture)
            tris = Int[]
            for k in eachindex(tt.tri_area)
                tt.tri_comp[k] in cis || continue
                push!(tris, k)
                v0, e1, e2 = tt.tri_v0[k], tt.tri_e1[k], tt.tri_e2[k]
                if tt.tri_comp[k] in hidden
                    push!(faint, _point(v0), _point(v0 + e1), _point(v0 + e2))
                else
                    push!(pts, _point(v0), _point(v0 + e1), _point(v0 + e2))
                    push!(source, tt === t ? k : 0)
                end
            end
            _outline!(edges, edge_source, tt, tris, tt === t)
        end
    end
    return (; triangles = SceneTriangles(pts, [HIGHLIGHT]), source,
            hidden = SceneTriangles(faint, [HIDDEN_HIGHLIGHT]),
            outline = SceneSegments(edges, [HIGHLIGHT_OUTLINE]), outline_source = edge_source)
end

# The angle between the normals of two triangles above which their shared edge belongs
# to the outline of a selection (`_outline!`).
const OUTLINE_ANGLE = 30.0

# Add the outline of the triangles `tris` of `tt` to `segs`: the edges that bound the
# selection, and the edges where the surface bends by more than `OUTLINE_ANGLE`. Edges
# match by the positions of their ends, rounded to 1e-6 of the target's size, since a
# triangle's corners `v0 + e1` and `v0 + e2` can differ from its neighbor's in the last
# bit. A mesh whose triangles do not share vertices therefore has the same outline.
# `source` receives the target triangle of each edge when `tt` is the target
# (`intarget`), or 0 for the ghost, as for the highlighted triangles.
function _outline!(segs, source, tt::Target, tris, intarget::Bool)
    isempty(tris) && return segs
    q = 1e-6 * max(tt.scale, 1e-3)
    grid(p) = (round(Int, p[1] / q), round(Int, p[2] / q), round(Int, p[3] / q))
    Key = NTuple{2,NTuple{3,Int}}
    seen = Dict{Key,Tuple{Int,Int,Vec3,Vec3}}()   # edge => (uses, first triangle, ends)
    sharp = Set{Key}()
    cosmax = cosd(OUTLINE_ANGLE)
    normal(k) = normalize(cross(tt.tri_e1[k], tt.tri_e2[k]))
    for k in tris
        v0 = tt.tri_v0[k]
        ps = (v0, v0 + tt.tri_e1[k], v0 + tt.tri_e2[k])
        for (a, b) in ((ps[1], ps[2]), (ps[2], ps[3]), (ps[3], ps[1]))
            ga, gb = grid(a), grid(b)
            key = ga < gb ? (ga, gb) : (gb, ga)
            n, first, _, _ = get(seen, key, (0, k, a, b))
            n == 1 && dot(normal(first), normal(k)) < cosmax && push!(sharp, key)
            seen[key] = (n + 1, first, a, b)
        end
    end
    for (key, (n, k, a, b)) in seen
        n == 2 && !(key in sharp) && continue
        push!(segs, _point(a), _point(b))
        push!(source, intarget ? k : 0)
    end
    return segs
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
A 1ω clearance row that does not clear is also skipped, because the 1ω management row of
the same beam and part gives its outcome.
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
        row isa TaLISRow && row.rule === :clearance_1w && row.status === :review && continue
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
# and intercept points) and as volumes (each envelope cut where it meets the target).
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
        # intercept markers just in front of the surface, so they do not show through it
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

# Return the highlighted axes of the selected beams whose 3ω light is drawn.
function _selected_beams_layer(sess::DesignSession, paths)
    segs = ScenePoint[]
    bs = sess.beams.beams[]
    if sess.view.beams[] !== :off
        for i in selected_beams(sess)
            (i <= length(paths) && beam_drawn(sess.view, bs[i].name, 3)) || continue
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

# Return the apertures that the drive fitted to its cavity's openings as a faint fill and
# their outlines, which are the mesh edges that one triangle uses. The layer is empty
# while the drive is not current for the target.
function _openings_layer(sess::DesignSession)
    dr = sess.drive
    tris, segs = ScenePoint[], ScenePoint[]
    k = dr.key[]
    if k !== nothing && k[1] === sess.target.target[]
        for c in fitted_openings(dr)
            vs = c.mesh.vertices
            uses = Dict{NTuple{2,Int},Int}()
            for (i, j, l) in c.mesh.triangles
                push!(tris, _point(vs[i]), _point(vs[j]), _point(vs[l]))
                for e in ((i, j), (j, l), (l, i))
                    uses[minmax(e...)] = get(uses, minmax(e...), 0) + 1
                end
            end
            for ((i, j), n) in uses
                n == 1 && push!(segs, _point(vs[i]), _point(vs[j]))
            end
        end
    end
    return (; triangles = SceneTriangles(tris, [OPENING_COLORS.fill]), outlines = SceneSegments(segs, [OPENING_COLORS.edge]))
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
    # Use the body field, or the drive default otherwise. A removed definition gives no image.
    im = try
        f in DRIVE_FIELDS ? sight_image(sess, id; field = f, pixels = SIGHT_PIXELS) :
        sight_image(sess, id; pixels = SIGHT_PIXELS)
    catch err
        err isa ArgumentError || rethrow()
        try
            sight_image(sess, id; pixels = SIGHT_PIXELS)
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
    # The image is drawn on the surfaces that the diagnostic observes, with one
    # quadrilateral per pixel that has a value (row 1 at the top). Each pixel is projected
    # along the line of sight onto the plane of the facet that its center ray meets, and is
    # lifted toward the instrument so that it does not coincide with the facet.
    vals = im.values
    ny, nx = size(vals)
    w, h = cam.width / nx, cam.height / ny
    far = 4 * (t.scale + norm(cam.center)) + 1
    lift = SIGHT_LIFT * max(w, h)
    pts, cols, values = ScenePoint[], SceneColor[], Float64[]
    for j in 1:nx, i in 1:ny
        x = vals[i, j]
        isnan(x) && continue
        o = cam.center + ((j - 0.5) * w - cam.width / 2) * e1 + (cam.height / 2 - (i - 0.5) * h) * e2 - far * cam.dir
        τ, tri = Briareus.closest_hit(t.bvh, o, cam.dir)
        # A pixel without a facet on its ray lies in the plane through the view center.
        p = tri == 0 ? o + far * cam.dir : o + τ * cam.dir
        n = tri == 0 ? cam.dir : t.tri_normal[tri]
        # Near grazing incidence the projection is limited, or a pixel would extend far
        # beyond its facet.
        dn = dot(cam.dir, n)
        dn = (dn < 0 ? -1 : 1) * max(abs(dn), SIGHT_GRAZING)
        corner(u, v) = _point(p + u * e1 + v * e2 - ((u * dot(e1, n) + v * dot(e2, n)) / dn + lift) * cam.dir)
        a, b, c, d = corner(-w / 2, h / 2), corner(w / 2, h / 2), corner(w / 2, -h / 2), corner(-w / 2, -h / 2)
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
    pick_beam(s::SceneLayers, origin, direction, pixel, project; pixels = PICK_PIXELS, depth = Inf)
        -> Union{Nothing,Int}

Return the index of the beam whose drawn axis passes nearest `pixel`, or `nothing` when no
axis passes within `pixels`. The pointer ray runs from `origin` along `direction`, and
`project(point)` returns the pixel of a scene point for the renderer's camera. On each
axis, the point nearest the ray is measured: its pixel distance from `pixel` ranks the
beams, and a beam counts only when that point lies in front of the eye and nearer than
`depth` along the ray. With `depth` the distance to the first drawn surface, a part in
front of a beam hides the beam from the pick, as it does in the drawing.
"""
function pick_beam(s::SceneLayers, o, d, px, project; pixels::Real = PICK_PIXELS, depth::Real = Inf)
    sess = s.sess
    sess.view.beams[] === :off && return nothing
    o, d = Vec3(o...), Vec3(d...)
    best, bi = Float64(pixels), nothing
    bs = sess.beams.beams[]
    en, off = sess.beams.enabled[], sess.view.show_off[]
    for (i, p) in enumerate(scene_layer(s, :beams).paths)
        i <= length(bs) && (!beam_drawn(sess.view, bs[i].name, 3) || !(off || en[i])) && continue
        t, q = _ray_segment(o, d, Vec3(p.start), Vec3(p.stop))
        (t > 0 && t < depth) || continue
        x = project(q)
        r = hypot(x[1] - px[1], x[2] - px[2])
        r < best && ((best, bi) = (r, i))
    end
    return bi
end

# The point `q` of the segment from `a` to `b` nearest the ray `o + t d` (t ≥ 0), and the
# ray parameter `t` of the projection of `q` onto the ray. A point behind the origin has
# t ≤ 0. Projecting the segment's ends onto the screen instead fails when an end lies
# behind the eye, where the perspective division mirrors it.
function _ray_segment(o, d, a, b)
    u = b - a
    w = a - o
    dd, uu, du = dot(d, d), dot(u, u), dot(d, u)
    dw, uw = dot(d, w), dot(u, w)
    den = dd * uu - du^2
    # the segment parameter of the closest approach between the two lines, or the end
    # nearest the ray when the lines are parallel
    σ = den > 1e-12 * dd * uu ? clamp((du * dw - dd * uw) / den, 0.0, 1.0) :
        (dot(d, a - o) <= dot(d, b - o) ? 0.0 : 1.0)
    q = a + σ * u
    t = dot(q - o, d) / dd
    # with the ray clamped to t ≥ 0, the segment point nearest the origin
    if t < 0 && uu > 0
        q = a + clamp(-uw / uu, 0.0, 1.0) * u
        t = dot(q - o, d) / dd
    end
    return t, q
end

"""
    pick_scene(s::SceneLayers, origin, direction; pixel = nothing, project = nothing) -> NamedTuple

Return the pick result for a pointer ray as `(; kind, id, triangle, beam, distance, point)`.
`kind` is `:beam`, `:ghost`, `:surface`, or `:none`, and `id` is the model-tree node to
select. A beam near `pixel` takes precedence over the drawn surface behind it
([`pick_beam`](@ref)), and the beam check runs when both `pixel` and `project` are given. A
drawn surface in the
calculations ([`pick_surface`](@ref)) takes precedence over a component excluded from
them, even when the excluded component's faint drawing lies in front of it. An excluded
component ([`pick_ghost`](@ref)) is picked only when the pick ray misses every drawn
surface. `triangle` is the target triangle of a `:surface` pick, and `distance` is
measured along the ray. `point` is the picked point on the drawn facet in chamber
coordinates (mm). It is `nothing` for a picked beam and when the pick is empty.
"""
function pick_scene(s::SceneLayers, o, d; pixel = nothing, project = nothing)
    sess = s.sess
    o, d = Vec3(o...), Vec3(d...)
    τ, tri = pick_surface(s, o, d)
    bi = pixel === nothing || project === nothing ? nothing : pick_beam(s, o, d, pixel, project; depth = τ)
    bi === nothing ||
        return (; kind = :beam, id = picked_beam_id(sess, bi), triangle = 0, beam = bi, distance = NaN, point = nothing)
    if tri == 0
        τg, ghost = pick_ghost(sess, o, d)
        isfinite(τg) && return (; kind = :ghost, id = component_id(sess.target, ghost), triangle = 0, beam = 0,
                                distance = τg, point = o + τg * d)
        return (; kind = :none, id = "", triangle = 0, beam = 0, distance = Inf, point = nothing)
    end
    t = sess.target.target[]
    return (; kind = :surface, id = component_id(sess.target, t.components[t.tri_comp[tri]].name), triangle = tri,
            beam = 0, distance = τ, point = o + τ * d)
end

# Format a coordinate in mm with `d` decimals (three by default, a micrometer) and a minus
# sign, without the sign of a value that rounds to zero. Positions, lengths, and sizes in
# mm all use this format.
function _coordinate_text(x::Real, d::Integer = 3)
    isfinite(x) || return "–"
    y = round(Float64(x); digits = d)
    text = @sprintf("%.*f", d, abs(y))
    return y < 0 ? "−" * text : text
end

"""
    point_text(p) -> String

Format a point in chamber coordinates as `(x, y, z) mm`, with three decimals, such as
`(1.204, −0.310, 3.050) mm`.
"""
point_text(p) = "(" * join((_coordinate_text(x) for x in p), ", ") * ") mm"

"""
    pick_text(s::SceneLayers, pick) -> String

Describe what [`pick_scene`](@ref) returned in one line, for a readout under the pointer.
A beam is named with its group and port angles. A surface is named by its component,
followed by the value that colors the picked triangle (with the unit from the scale's
label) or, in a 1ω color mode, by the facet's verdict. A surface pick ends with the picked
point in chamber coordinates ([`point_text`](@ref)), as in `hohlraum, 2.3×10¹⁴ W/cm², at
(1.204, −0.310, 3.050) mm`. The point lies on the drawn facet, which deviates from a
curved part's exact surface by the facet sag. The text is empty when the pick is empty.
"""
function pick_text(s::SceneLayers, pick)
    sess = s.sess
    at = get(pick, :point, nothing) === nothing ? "" : ", at " * point_text(pick.point)
    if pick.kind === :beam
        b = sess.beams.beams[][pick.beam]
        θ, φ = port_angles(b)
        group = sess.beams.cluster[][pick.beam]
        return @sprintf("%s, group %s, port θ %.4g°, φ %.4g°", b.name, group, θ, mod(φ, 360))
    elseif pick.kind === :ghost
        name = Symbol(split(pick.id, ':'; limit = 2)[end])
        g = sess.target.ghost[]
        return (g === nothing ? component_label(name) : component_text(g, name)) * ", excluded from calculations" * at
    elseif pick.kind === :surface
        t = sess.target.target[]
        c = t.components[t.tri_comp[pick.triangle]]
        name = component_text(t, c.name)
        verdict = _disposition_text(sess, pick.triangle)
        isempty(verdict) || return name * ": " * verdict * at
        col = scene_layer(s, :coloring)
        (col.kind === :values && isfinite(col.values[pick.triangle])) || return name * at
        unit = match(r"\(([^)]*)\)", col.label)
        return name * ", " * scale_text(col.values[pick.triangle]) * (unit === nothing ? "" : " " * unit[1]) * at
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
and intercept points of the selected beams. The result is `nothing` without a component or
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
