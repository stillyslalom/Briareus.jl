# The 3D viewer draws the scene layers of a session (`Controllers.scene_layers`): the
# target mesh colored by component or by a drive field, the beams as rays or as volumes,
# the selection, and the overlays. It adds an orientation triad, the placement triad, and
# the CAD camera (cad_camera.jl), and it picks through the layers' picking functions.
#
# Under Qt a canvas has a current GL context only while Qt renders it, and GLMakie
# creates or frees GPU objects as soon as a plot is added to or removed from a
# displayed figure. So every plot is created before the figure is first shown, and
# afterwards only its inputs change, atomically through `update!` (applied lazily at
# render time).

# Atomic update of a plot's positional arguments and attributes (positional data go in
# as `arg1…argN`; a lone positional would hit the Dict method).
_update!(plot, args...; attrs...) =
    Makie.update!(plot; (Symbol(:arg, i) => a for (i, a) in enumerate(args))..., attrs...)

const GLTriangleFace = Makie.GeometryBasics.GLTriangleFace
_hexcolor(h::AbstractString) = RGBAf(Makie.to_color(h))
_color(c::SceneColor) = RGBAf(c...)
_colors(v::Vector{SceneColor}) = RGBAf[RGBAf(c...) for c in v]
_points(v::Vector{ScenePoint}) = Point3f[Point3f(p) for p in v]
const NAN_COLOR = _color(Controllers.NAN_COLOR)
const FIELD_COLORMAP = Controllers.FIELD_COLORMAP
const TRIAD_COLORS = map(_color, Controllers.TRIAD_COLORS)
const _CLEAR = RGBAf(0, 0, 0, 0)
const _NOPOINT3 = [Point3f(NaN, NaN, NaN)]
const _NOSEG3 = [Point3f(NaN, NaN, NaN), Point3f(NaN, NaN, NaN)]
const _NOTRI = ([Point3f(0, 0, 0), Point3f(0, 0, 0), Point3f(0, 0, 0)], [GLTriangleFace(1, 2, 3)])

"""
    SceneCanvas

The 3D viewer of the Briareus window. `fig`, `lscene`, and `camera` (a
[`CadCamera`](@ref)) hold the figure and its view, and `layers` holds the scene layers
that the plots show (`Controllers.scene_layers`). `colorbar` is the scale of a drive
field, `triad` is the orientation triad scene, and `dirty` is the flag that the shell reads
to request a redraw.

The placement triad (`place_arrows`, `place_rings`) is drawn on the part that
[`set_triad_target!`](@ref) names, and it shows a drag preview in `place_ghost`,
`place_beams`, and `place_label`. Its arrows and squares snap to `triad_step` (mm), which
the shell sets from the Move-along row's step, and the handle under the pointer is
highlighted (`triad_hover`). See [`TriadDrag`](@ref).
"""
struct SceneCanvas
    fig::Figure
    lscene::LScene
    camera::CadCamera
    layers::SceneLayers
    body::Any
    highlight::Any
    rays::Any
    selected_rays::Any
    aims::Any
    hits::Any
    volumes::Any
    outlines::Any
    colorbar::Colorbar
    triad::Scene
    fitted::Base.RefValue{Any}                  # the target the camera was last fitted to
    dirty::Base.RefValue{Bool}
    ntriangles::Base.RefValue{Int}               # opaque triangles drawn (tests)
    ghost::Any                                   # components left out of the calculations
    translucent::Any
    wire::Any
    sections::Any
    uc_volumes::Any
    uc_lines::Any
    sweep_ghost::Any                             # the moved parts at the selected sweep step
    frame_axes::Any                              # the drawn frames' triads (`drawn_triads`)
    frame_names::Any                             # and their names
    place_arrows::Any                            # the placement triad (placement_triad.jl)
    place_rings::Any
    place_ghost::Any                             # a triad drag's preview: the moved parts,
    place_beams::Any                             # the beams aimed in the moved frames,
    place_label::Any                             # and the amount
    triad_step::Base.RefValue{Float64}           # the arrows' snap step (the Move-along row's, mm)
    triad_target::Base.RefValue{Union{Nothing,Symbol}}   # the part that the triad moves (`set_triad_target!`)
    triad_at::Base.RefValue{Any}                 # (part index, name, frame) of the triad shown
    placing::Base.RefValue{Any}                  # the `TriadDrag` in progress, or nothing
    triad_hover::Base.RefValue{Any}              # the triad handle under the pointer, or nothing
    focus_mesh::Any                              # the TaLIS row under inspection: the clearance
    focus_lines::Any                             # plane and reflection cone, and their lines
    corridor::Any                                # the keep-out map on its sphere (`show_corridor!`)
    corridor_faces::Base.RefValue{Any}           # its triangles: (centers, origin, radius, colors)
    sight_frame::Any                             # the view from a diagnostic (`show_sight!`): the
    sight_image::Any                             # outline of its volume and the image it sees
    compare_ghost::Any                           # a reference design (`show_comparison!`): its parts
    compare_arrows::Any                          # that differ, and the shifts of the beam aims
    hover_label::Any                             # the 1ω verdict of the facet under the pointer,
    hover_tri::Base.RefValue{Int}                # and that facet (0: none)
end

"""
    scene_canvas(sess::DesignSession) -> SceneCanvas

Build the 3D viewer for `sess` and keep it in sync with the session's scene layers.
"""
function scene_canvas(sess::DesignSession)
    layers = scene_layers(sess)
    fig = Figure(size = (900, 800), figure_padding = 0)
    ls = LScene(fig[1, 1]; show_axis = false, scenekw = (camera = s -> nothing,))
    sc = ls.scene
    tri = _NOTRI
    body = mesh!(sc, tri...; color = fill(NAN_COLOR, 3))
    highlight = mesh!(sc, tri...; color = _color(Controllers.HIGHLIGHT), transparency = true, depth_shift = -1f-4,
                      visible = false)
    volumes = mesh!(sc, tri...; color = fill(_CLEAR, 3), transparency = true, visible = false)
    ghost = mesh!(sc, tri...; color = _color(Controllers.GHOST), transparency = true, visible = false)
    sweep_ghost = mesh!(sc, tri...; color = _color(Controllers.SWEEP_GHOST), transparency = true, visible = false)
    translucent = mesh!(sc, tri...; color = fill(_CLEAR, 3), transparency = true, visible = false)
    wire = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 1, visible = false)
    sections = linesegments!(sc, _NOSEG3; color = _color(Controllers.SECTION_COLOR), linewidth = 2,
                             depth_shift = -1f-4, visible = false)
    uc_volumes = mesh!(sc, tri...; color = fill(_CLEAR, 3), transparency = true, visible = false)
    uc_lines = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 1.5,
                             visible = false)
    rays = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 1.5)
    selected_rays = linesegments!(sc, _NOSEG3; color = _color(Controllers.BEAM_SELECTED), linewidth = 4)
    aims = scatter!(sc, _NOPOINT3; color = [NAN_COLOR], markersize = 6, strokewidth = 0.5,
                    strokecolor = :white)
    hits = scatter!(sc, _NOPOINT3; color = [NAN_COLOR], markersize = 8, marker = :diamond)
    outlines = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 2.5)
    # The triad is drawn over the geometry, so a frame inside a hohlraum stays visible.
    frame_axes = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 1.5, visible = false,
                               overdraw = true)
    frame_names = text!(sc, _NOPOINT3; text = [""], fontsize = 12, markerspace = :pixel,
                        align = (:left, :bottom), offset = (4, 2), visible = false, overdraw = true)
    # the placement triad and a drag's preview (thin, over the geometry)
    place_ghost = mesh!(sc, tri...; color = _TRIAD_PREVIEW, transparency = true, visible = false)
    place_beams = linesegments!(sc, _NOSEG3; color = _TRIAD_PREVIEW, linewidth = 1.5, visible = false)
    place_rings = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = fill(_TRIAD_RING_WIDTH, 2),
                                visible = false, overdraw = true)
    place_arrows = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = fill(_TRIAD_ARROW_WIDTH, 2),
                                 visible = false, overdraw = true)
    place_label = text!(sc, _NOPOINT3; text = [""], fontsize = 13, markerspace = :pixel,
                        align = (:left, :bottom), offset = (4, 2), visible = false, overdraw = true)
    focus_mesh = mesh!(sc, tri...; color = fill(_CLEAR, 3), transparency = true, visible = false)
    focus_lines = linesegments!(sc, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], linewidth = 2, visible = false,
                                overdraw = true)
    corridor = mesh!(sc, tri...; color = fill(_CLEAR, 3), transparency = true, visible = false)
    sight_frame = linesegments!(sc, _NOSEG3; color = _color(Controllers.SIGHT_FRAME), linewidth = 1.5, visible = false,
                                overdraw = true)
    sight_image = mesh!(sc, tri...; color = fill(_CLEAR, 3), shading = Makie.NoShading, overdraw = true,
                        visible = false)
    compare_ghost = mesh!(sc, tri...; color = _color(Controllers.COMPARE_GHOST), transparency = true, visible = false)
    compare_arrows = linesegments!(sc, _NOSEG3; color = _color(Controllers.COMPARE_ARROW), linewidth = 2.5,
                                   visible = false, overdraw = true)
    hover_label = text!(sc, _NOPOINT3; text = [""], fontsize = 13, markerspace = :pixel, color = :black,
                        glowcolor = RGBAf(1, 1, 1, 0.9), glowwidth = 4, align = (:left, :bottom), offset = (10, 6),
                        visible = false, overdraw = true)
    cb = Colorbar(fig[1, 2]; colormap = [NAN_COLOR, NAN_COLOR], limits = (0.0, 1.0), label = " ",
                  height = Relative(0.6), tellheight = false)
    triad = _triad_scene(sc)
    cam = CadCamera()
    c = SceneCanvas(fig, ls, cam, layers, body, highlight, rays, selected_rays, aims, hits, volumes,
                    outlines, cb, triad, Ref{Any}(nothing), Ref(true), Ref(0), ghost, translucent, wire,
                    sections, uc_volumes, uc_lines, sweep_ghost, frame_axes, frame_names,
                    place_arrows, place_rings, place_ghost, place_beams, place_label, Ref(0.1),
                    Ref{Union{Nothing,Symbol}}(nothing),
                    Ref{Any}(nothing), Ref{Any}(nothing), Ref{Any}(nothing), focus_mesh, focus_lines, corridor,
                    Ref{Any}(nothing), sight_frame, sight_image, compare_ghost, compare_arrows,
                    hover_label, Ref(0))
    cam.pick = (o, d) -> min(pick_surface(layers, o, d)[1], pick_ghost(sess, o, d)[1])
    cam.pivot = () -> (p = selection_center(sess); p === nothing ? nothing : Makie.Vec3d(p...))
    cam.on_click = (o, d, px) -> _click!(c, sess, o, d, px)
    cam.on_double = (o, d, px) -> _double_click!(c, sess, o, d, px)
    cam.handle_press = (px, ctrl) -> _triad_press!(c, sess, px, ctrl)
    cam.handle_move = px -> _triad_move!(c, sess, px)
    cam.handle_release = px -> _triad_release!(c, sess, px)
    cam.handle_cancel = () -> _triad_cancel!(c, sess)
    cam.hover = px -> (_triad_hover!(c, sess, px); _disposition_hover!(c, sess, px))
    # The triad keeps its size on screen.
    # The session keeps the pose without notifying; the pose is saved but is not an edit.
    cam.on_change = () -> (_update_triad!(c); c.triad_at[] === nothing || _draw_placement_triad!(c, sess);
                           _corridor_near_side!(c); sess.view.camera.val = camera_pose(cam); c.dirty[] = true)
    attach_cad_camera!(sc, cam)
    # Esc clears the selection (the canvas has the keyboard while the pointer is on it)
    on(sc, Makie.events(sc).keyboardbutton; priority = 90) do e
        (e.action == Makie.Keyboard.press && e.key == Makie.Keyboard.escape) || return Consume(false)
        isempty(selected_ids(sess.view)) || select!(sess.view, "")
        c.dirty[] = true
        return Consume(true)
    end
    v = sess.view
    # A pose set by a loaded session; `nothing` gives the default view, fitted to the
    # target.
    on(p -> _apply_camera!(c, p), v.camera)
    onany((_...) -> _disposition_hover!(c, sess, nothing), sess.target.target, sess.talis.disposition, v.color)
    on_layers(names -> _draw_layers!(c, sess, names), layers)
    onany((_...) -> _place_triad!(c, sess), sess.target.parts, sess.target.target, sess.target.ghost)
    _draw_layers!(c, sess, SCENE_LAYERS)
    _place_triad!(c, sess)
    return c
end

"""
    reset_view!(c::SceneCanvas) / fit_all!(c) / standard_view!(c, name)

The default isometric view fitted to the target; fit the target from the current
direction; look along a standard direction (`STANDARD_VIEWS`).
"""
reset_view!(c::SceneCanvas) = (orient_camera!(c.camera, :iso); c)
fit_all!(c::SceneCanvas) = (fit_camera!(c.camera); c)
standard_view!(c::SceneCanvas, name::Symbol) = (orient_camera!(c.camera, name); c)

"""
    fit_selection!(c::SceneCanvas, sess)

Fit the view to the selected component or beams (the whole target without a selection).
"""
function fit_selection!(c::SceneCanvas, sess::DesignSession)
    b = selection_bounds(sess)
    b === nothing ? fit_camera!(c.camera) : fit_camera!(c.camera, Makie.Vec3d(b[1]...), b[2])
    return c
end

"""
    look_along_beam!(c::SceneCanvas, sess)

Look down the first selected beam from its port toward its aim (the view of the
target the beam's lens has), fitted to the target.
"""
function look_along_beam!(c::SceneCanvas, sess::DesignSession)
    idx = selected_beams(sess)
    isempty(idx) && return c
    b = sess.beams.beams[][idx[1]]
    k = direction(b)
    up = abs(k[3]) < 0.95 ? Makie.Vec3d(0, 0, 1) : Makie.Vec3d(1, 0, 0)
    cam = c.camera
    cam.lookat = Makie.Vec3d(b.aim...)
    orient_camera!(cam, Makie.Vec3d(k...), up)
    fit_camera!(cam, Makie.Vec3d(b.aim...), sess.target.target[].scale)
    return c
end

"""
    look_from_port!(c::SceneCanvas, sess, theta, phi)

Look at the target center from the port at polar angle `theta` and azimuth `phi`
(degrees; a beam or diagnostic port), fitted to the target.
"""
function look_from_port!(c::SceneCanvas, sess::DesignSession, θ::Real, φ::Real)
    k = -port_vector(θ, φ)
    up = abs(k[3]) < 0.95 ? Makie.Vec3d(0, 0, 1) : Makie.Vec3d(1, 0, 0)
    cam = c.camera
    cam.lookat = Makie.Vec3d(0, 0, 0)
    orient_camera!(cam, Makie.Vec3d(k...), up)
    fit_camera!(cam, Makie.Vec3d(0, 0, 0), sess.target.target[].scale)
    return c
end

"""
    look_from_sight!(c::SceneCanvas, line::SightLine; radius = 2 * line.radius)

Look along a diagnostic line of sight from the side of the instrument toward the center of
its view, fitted to a sphere of `radius` (mm, at least 1 mm) about that center: by
default twice the radius of the view, the field of view and its surroundings.
"""
function look_from_sight!(c::SceneCanvas, l::SightLine; radius::Real = 2 * l.radius)
    k = -l.axis
    up = abs(k[3]) < 0.95 ? Makie.Vec3d(0, 0, 1) : Makie.Vec3d(1, 0, 0)
    cam = c.camera
    cam.lookat = Makie.Vec3d(l.center...)
    orient_camera!(cam, Makie.Vec3d(k...), up)
    fit_camera!(cam, Makie.Vec3d(l.center...), max(Float64(radius), 1.0))
    return c
end

"""
    set_projection!(c::SceneCanvas, ortho::Bool) / set_turntable!(c, on::Bool)

The projection (orthographic or perspective) and the rotation mode. Switching the
turntable on levels the view ([`level_camera!`](@ref)): a free rotation may have rolled
it, and a turntable orbit keeps whatever roll it starts from.
"""
set_projection!(c::SceneCanvas, ortho::Bool) = (c.camera.ortho = ortho; c.camera.on_change(); c)
function set_turntable!(c::SceneCanvas, on::Bool)
    c.camera.turntable = on
    on ? level_camera!(c.camera) : c.camera.on_change()
    return c
end

"""
    camera_pose(c::CadCamera) -> NamedTuple

The pose `(; eye, lookat, up, ortho, turntable)` that a session saves (`ViewState`'s
`camera`): points and the up direction as 3-tuples (mm), the projection and the
rotation mode.
"""
camera_pose(c::CadCamera) = (; eye = Tuple(Float64.(c.eye)), lookat = Tuple(Float64.(c.lookat)),
                             up = Tuple(Float64.(c.up)), ortho = c.ortho, turntable = c.turntable)

# Set the camera to a saved pose, or (`nothing`) to the default view: isometric, fitted
# to the target.
function _apply_camera!(c::SceneCanvas, p)
    cam = c.camera
    if p === nothing
        cam.lookat = Makie.Vec3d(0, 0, 0)
        orient_camera!(cam, :iso)
    else
        cam.eye, cam.lookat, cam.up = Makie.Vec3d(p.eye...), Makie.Vec3d(p.lookat...), Makie.Vec3d(p.up...)
        cam.ortho, cam.turntable = p.ortho, p.turntable
        cam.on_change()
    end
    return c
end
release_input!(c::SceneCanvas) = (release_input!(c.lscene.scene, c.camera); c)

# ---------------------------------------------------------------- picking

# What the pointer ray selects (`pick_scene`), with beams picked by their distance on
# screen from the pixel.
_pick(c::SceneCanvas, o, d, px) =
    pick_scene(c.layers, o, d; pixel = px, project = p -> project_point(c.camera, Makie.Vec3d(p...)))

function _click!(c::SceneCanvas, sess::DesignSession, o, d, px)
    select_pick!(sess, _pick(c, o, d, px); add = c.camera.click_ctrl)
    c.dirty[] = true
    return nothing
end

# Pointer moved with no button held, in a 1ω color mode: label the facet under it with its
# 1ω verdict (`disposition_label`), at the point hit; redrawn only when the facet changes.
# Over a triad handle, a beam or a part left out of the calculations, or with `px ===
# nothing` (the target, the disposition or the color mode changed), the label is hidden.
function _disposition_hover!(c::SceneCanvas, sess::DesignSession, px)
    k, at = 0, nothing
    if px !== nothing && sess.view.color[] in DISPOSITION_MODES && c.triad_hover[] === nothing
        o, d = pixel_ray(c.camera, px)
        p = _pick(c, o, d, px)
        if p.kind === :surface
            k, at = p.triangle, Point3f((Makie.Vec3d(o...) + p.distance * Makie.Vec3d(d...))...)
        end
    end
    k == c.hover_tri[] && return false
    c.hover_tri[] = k
    text = k == 0 ? "" : disposition_label(sess, k)
    isempty(text) ? _update!(c.hover_label, _NOPOINT3; text = [""], visible = false) :
                    _update!(c.hover_label, [at]; text = [text], visible = true)
    c.dirty[] = true
    return true
end

# On double click, fit the clicked component or beam, or the whole target on empty space.
function _double_click!(c::SceneCanvas, sess::DesignSession, o, d, px)
    _click!(c, sess, o, d, px)
    fit_selection!(c, sess)
    return nothing
end

# ---------------------------------------------------------------- drawing the layers

_faces(n) = [GLTriangleFace(3i - 2, 3i - 1, 3i) for i in 1:n]
_faces(t::SceneTriangles) = isempty(t.faces) ? _faces(length(t.positions) ÷ 3) : [GLTriangleFace(f...) for f in t.faces]

# Show layer triangles in a mesh plot, hidden when the layer has none. A plot with one
# color per vertex takes `colors`; a plot in a single color keeps the color it was made
# with.
function _draw_mesh!(plot, t::SceneTriangles; colors = nothing)
    if isempty(t)
        colors === nothing ? _update!(plot, _NOTRI...; visible = false) :
                             _update!(plot, _NOTRI...; color = fill(_CLEAR, 3), visible = false)
    elseif colors === nothing
        _update!(plot, _points(t.positions), _faces(t); visible = true)
    else
        _update!(plot, _points(t.positions), _faces(t); color = colors, visible = true)
    end
    return plot
end

# The same for layer segments in a line-segment plot.
function _draw_segments!(plot, s::SceneSegments; colors = nothing)
    if isempty(s)
        colors === nothing ? _update!(plot, _NOSEG3; visible = false) :
                             _update!(plot, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], visible = false)
    elseif colors === nothing
        _update!(plot, _points(s.positions); visible = true)
    else
        _update!(plot, _points(s.positions); color = colors, visible = true)
    end
    return plot
end

# Redraw the plots of the rebuilt layers `names`. The body's pieces take their colors from
# the coloring layer, so the two layers are drawn together.
function _draw_layers!(c::SceneCanvas, sess::DesignSession, names)
    _camera_bounds!(c)
    geometry = :body in names
    (geometry || :coloring in names) && _draw_body!(c, sess; geometry)
    for n in names
        (n === :body || n === :coloring) && continue
        _draw_layer!(c, sess, n, scene_layer(c.layers, n))
    end
    c.dirty[] = true
    return c
end

function _draw_layer!(c::SceneCanvas, sess::DesignSession, name::Symbol, l)
    if name === :highlight
        _draw_mesh!(c.highlight, l.triangles)
    elseif name === :ghost
        _draw_mesh!(c.ghost, l.triangles)
    elseif name === :sweep
        _draw_mesh!(c.sweep_ghost, l.triangles)
    elseif name === :comparison
        _draw_mesh!(c.compare_ghost, l.triangles)
        _draw_segments!(c.compare_arrows, l.arrows)
    elseif name === :beams
        _draw_beams!(c, l)
    elseif name === :unconverted
        _draw_segments!(c.uc_lines, l.lines; colors = _colors(l.lines.colors))
        _draw_mesh!(c.uc_volumes, l.volumes; colors = _colors(l.volumes.colors))
    elseif name === :selected_beams
        _draw_segments!(c.selected_rays, l.rays)
    elseif name === :windows
        _draw_segments!(c.outlines, l.outlines; colors = _colors(l.outlines.colors))
    elseif name === :frames
        _draw_segments!(c.frame_axes, l.axes; colors = _colors(l.axes.colors))
        isempty(l.names) ? _update!(c.frame_names, _NOPOINT3; text = [""], visible = false) :
                           _update!(c.frame_names, _points(l.names.positions); text = l.names.texts, visible = true)
    elseif name === :focus
        _draw_mesh!(c.focus_mesh, l.triangles; colors = _colors(l.triangles.colors))
        _draw_segments!(c.focus_lines, l.lines; colors = _colors(l.lines.colors))
    elseif name === :corridor
        _draw_corridor!(c, sess, l)
    elseif name === :sight
        _draw_sight!(c, l)
    end
    return c
end

# The color of each target triangle from the coloring layer: the layer's color, or its
# value on the layer's colormap and limits.
function _triangle_colors(col)
    col.kind === :colors && return k -> _color(col.colors[k])
    cmap = Makie.to_colormap(col.colormap)
    lo, hi = col.limits
    nan = _color(col.nan_color)
    return k -> (x = col.values[k]; isfinite(x) ? _cmap_color(cmap, (x - lo) / (hi - lo)) : nan)
end

# The target: opaque pieces in `body`, semi-transparent ones in `translucent`, edges in
# `wire`, and the edges of the cut in `sections`. With `geometry = false` only the colors
# changed, so the plots keep their points.
function _draw_body!(c::SceneCanvas, sess::DesignSession; geometry::Bool = true)
    body, col = scene_layer(c.layers, :body), scene_layer(c.layers, :coloring)
    if geometry
        if c.fitted[] === nothing
            _apply_camera!(c, sess.view.camera[])          # a session's pose, or the default
            c.fitted[] = body.target
        end
    end
    # The colorbar takes room only for a scale: a drive field or the 1ω margin.
    if col.colorbar
        cb = c.colorbar
        cb.colormap[] = col.colormap
        cb.limits[] = col.limits
        cb.ticks[] = Makie.automatic
        cb.label[] = col.label
    end
    _show_colorbar!(c, col.colorbar)
    color = _triangle_colors(col)
    otri, ctri, wtri = body.opaque_source, body.translucent_source, body.wire_source
    ocol = repeat(RGBAf[color(k) for k in otri]; inner = 3)
    ccol = repeat(RGBAf[(x = color(k); RGBAf(x.r, x.g, x.b, Controllers.TRANSLUCENT_ALPHA)) for k in ctri]; inner = 3)
    wcol = repeat(RGBAf[color(k) for k in wtri]; inner = 2)
    if !geometry
        isempty(otri) || _update!(c.body; color = ocol)
        isempty(ctri) || _update!(c.translucent; color = ccol)
        isempty(wtri) || _update!(c.wire; color = wcol)
        return c
    end
    if isempty(otri)
        _update!(c.body, _NOTRI...; color = fill(_CLEAR, 3))
    else
        _update!(c.body, _points(body.opaque.positions), _faces(length(otri)); color = ocol)
    end
    _draw_mesh!(c.translucent, body.translucent; colors = ccol)
    _draw_segments!(c.wire, body.wire; colors = wcol)
    _draw_segments!(c.sections, body.sections)
    c.ntriangles[] = length(otri)
    return c
end

# The beams: the axes as rays in the rays style, the aim and landing points, and the
# envelopes in the volumes style.
function _draw_beams!(c::SceneCanvas, l)
    if isempty(l.rays)
        _update!(c.rays, _NOSEG3; color = [NAN_COLOR, NAN_COLOR], visible = false)
        _update!(c.aims, _NOPOINT3; color = [NAN_COLOR], visible = false)
        _update!(c.hits, _NOPOINT3; color = [NAN_COLOR], visible = false)
    else
        _update!(c.rays, _points(l.rays.positions); color = _colors(l.rays.colors), visible = l.style === :rays,
                 linewidth = 1.5)
        _update!(c.aims, _points(l.aims.positions); color = _colors(l.aims.colors), visible = true)
        isempty(l.hits) ? _update!(c.hits, _NOPOINT3; color = [NAN_COLOR], visible = true) :
                          _update!(c.hits, _points(l.hits.positions); color = _colors(l.hits.colors), visible = true)
    end
    _draw_mesh!(c.volumes, l.volumes; colors = _colors(l.volumes.colors))
    return c
end

# The view from a diagnostic: the outline of its line of sight and the image that it sees,
# in the layer's colors or on the layer's colormap and limits.
function _draw_sight!(c::SceneCanvas, l)
    _draw_segments!(c.sight_frame, l.frame)
    cols = if isempty(l.values)
        _colors(l.pixels.colors)
    else
        cmap = Makie.to_colormap(l.colormap)
        lo, hi = l.limits
        px(x) = isfinite(x) ? (k = _cmap_color(cmap, (x - lo) / (hi - lo)); RGBAf(k.r, k.g, k.b, l.opacity)) : _CLEAR
        repeat(RGBAf[px(x) for x in l.values]; inner = 6)
    end
    _draw_mesh!(c.sight_image, l.pixels; colors = cols)
    return c
end

# Set the camera's two spheres from the scene layers (`scene_bounds`). The home view fits
# the target. The clip planes enclose every layer, with a margin, and at least 2.2 target
# radii, which leaves room for the placement triad that this canvas draws.
function _camera_bounds!(c::SceneCanvas)
    b = scene_bounds(c.layers)
    c.camera.home = (Makie.Vec3d(b.target[1]...), b.target[2])
    c.camera.bounds = (Makie.Vec3d(b.overlay[1]...), max(2.2 * b.target[2], 1.05 * b.overlay[2]))
    return c
end

# The keep-out map on its sphere or plane, each cell in the color of its drawing class.
function _draw_corridor!(c::SceneCanvas, sess::DesignSession, l)
    if isempty(l.triangles)
        c.corridor_faces[] = nothing
        _update!(c.corridor, _NOTRI...; color = fill(_CLEAR, 3), visible = false)
    else
        pts, colors = _points(l.triangles.positions), _colors(l.triangles.colors)
        n = length(pts) ÷ 3
        c.corridor_faces[] = l.surface === :plane ? nothing :
            (centers = [(pts[3i-2] + pts[3i-1] + pts[3i]) / 3 for i in 1:n], origin = Point3f(l.origin),
             radius = l.radius, colors)
        _update!(c.corridor, pts, _faces(n); color = colors, visible = true)
    end
    # an eye inside the sphere sees none of it: move the eye out until the whole map is in view
    m = sess.corridor.map[]
    m === nothing || m.surface === :plane || norm(c.camera.eye - c.camera.lookat) > 1.5 * m.radius ||
        fit_camera!(c.camera, Makie.Vec3d(m.origin...), m.radius)
    _corridor_near_side!(c)
    return c
end

# Only the side of a keep-out sphere that faces the eye is drawn. Drawn whole, the far
# side shows through the faint open region of the near side, unlit and mixed with it:
# seen from above, the open band about the equator then covers the south cap behind it,
# and the lower half looks open. From inside the sphere, in perspective, every cell faces
# the eye and all are drawn.
function _corridor_near_side!(c::SceneCanvas)
    f = c.corridor_faces[]
    f === nothing && return c
    eye = Point3f(c.camera.eye...)
    # an orthographic view draws the whole scene, behind the eye too
    inside = !c.camera.ortho && norm(eye - f.origin) <= f.radius
    colors = copy(f.colors)
    if !inside
        back = Point3f((c.camera.eye - c.camera.lookat)...)     # an orthographic view looks along it
        for (i, p) in enumerate(f.centers)
            dot(p - f.origin, c.camera.ortho ? back : eye - p) > 0 && continue
            colors[3i-2] = colors[3i-1] = colors[3i] = _CLEAR
        end
    end
    c.corridor.color[] = colors
    return c
end

_cmap_color(cmap, f) = RGBAf(cmap[clamp(round(Int, f * (length(cmap) - 1)) + 1, 1, length(cmap))])

# The colorbar takes room only for a drive field. When hidden, it has no width, ticks or
# label.
function _show_colorbar!(c::SceneCanvas, show::Bool)
    cb = c.colorbar
    cb.blockscene.visible[] == show && return
    cb.blockscene.visible[] = show
    for a in (cb.ticklabelsvisible, cb.ticksvisible, cb.labelvisible)
        a[] = show
    end
    cb.width[] = show ? Makie.Auto() : 0
    Makie.colgap!(c.fig.layout, show ? 12 : 0)
    return
end

# ---------------------------------------------------------------- triad

const _TRIAD_PX = 84

# A small scene in the viewer's lower left showing the x (red), y (green), z (blue)
# axes as the camera sees them.
function _triad_scene(parent::Scene)
    vp = lift(v -> Rect2i(Makie.origin(v) .+ 6, (_TRIAD_PX, _TRIAD_PX)), parent, Makie.viewport(parent))
    s = Scene(parent; viewport = vp, camera = s -> nothing, clear = false)
    cols = [RGBAf(0.85, 0.2, 0.2, 1), RGBAf(0.2, 0.65, 0.25, 1), RGBAf(0.2, 0.4, 0.9, 1)]
    o = Point3f(0, 0, 0)
    axes = [Point3f(1, 0, 0), Point3f(0, 1, 0), Point3f(0, 0, 1)]
    linesegments!(s, [p for a in axes for p in (o, a)]; color = repeat(cols; inner = 2), linewidth = 3)
    text!(s, [1.3f0 * a for a in axes]; text = ["x", "y", "z"], color = cols, fontsize = 14,
          align = (:center, :center))
    return s
end

function _update_triad!(c::SceneCanvas)
    f, _, u = camera_frame(c.camera)
    V = Makie.lookat(Makie.Vec3d(-3f), Makie.Vec3d(0, 0, 0), u)
    P = Makie.orthographicprojection(-1.6, 1.6, -1.6, 1.6, 0.1, 10.0)
    Makie.set_proj_view!(Makie.camera(c.triad), Makie.Mat4d(P), Makie.Mat4d(V))
    return c
end
