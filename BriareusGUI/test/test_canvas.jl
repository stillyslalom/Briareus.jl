# The 3D and map canvases (offscreen GLMakie). Plots are created up front and only
# their inputs change: the plot count never changes. The CAD camera's gestures are
# driven through their handlers, as the scene's mouse events would drive them.

const B = BriareusGUI.window_module()

@testset "scene and map canvases (offscreen)" begin
    sess = DesignSession(resolution = :coarse)
    sc = B.scene_canvas(sess)
    mc = B.map_canvas(sess)
    nplots = length(sc.lscene.scene.plots)
    finite(pts) = count(p -> all(isfinite, p), pts)
    t = sess.target.target[]
    opaque = count(t.tri_opaque)

    # every opaque triangle but the cut quadrant, colored by component as the tree's
    # swatches are; no colorbar for components
    @test 0 < sc.ntriangles[] < opaque
    @test !sc.colorbar.blockscene.visible[]
    @test length(sc.body.color[]) == 3 * sc.ntriangles[]
    pal = component_colors(t)
    @test collect(keys(pal)) ⊆ [:hohlraum_wall, :hohlraum_cap_top, :hohlraum_cap_bottom, :capsule] && length(pal) == 4
    @test B._hexcolor(pal[:capsule]) in sc.body.color[]
    sess.view.cutaway[] = false
    @test sc.ntriangles[] == opaque
    sess.view.cutaway[] = true
    # The rays are one segment per beam, from its start to where it meets the wall.
    @test finite(sc.rays[1][]) == 2 * 48 && sc.rays.visible[]
    @test finite(sc.aims[1][]) == 48 && finite(sc.hits[1][]) == 48
    @test all(p -> abs(hypot(p[1], p[2]) - 2.875) < 0.1, sc.hits[1][])
    @test !sc.volumes.visible[]
    sess.view.beams[] = :volumes
    @test sc.volumes.visible[] && !sc.rays.visible[] && length(sc.volumes[1][]) > 48 * 24
    sess.view.beams[] = :off
    @test !sc.volumes.visible[] && !sc.rays.visible[] && !sc.aims.visible[]
    sess.view.beams[] = :rays
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))

    # Drive fields are chosen in the view and computed on request.
    @test mc.ax.title[] == "Compute the drive to see the flux map"
    set_color!(sess, :laser)                          # builds the scenario (inline here)
    @test sess.drive.result[] !== nothing
    @test sc.colorbar.label[] == Controllers.DRIVE_FIELD_LABELS[:laser]
    @test sc.colorbar.blockscene.visible[]
    @test sc.colorbar.limits[][1] == 0 && sc.colorbar.limits[][2] > 1e13
    set_color!(sess, :incident)
    @test sc.colorbar.label[] == Controllers.DRIVE_FIELD_LABELS[:incident]
    m = flux_map(sess.drive)
    @test size(mc.heatmap[3][]) == size(m.values)
    @test mc.ax.title[] == "Capsule incident x-ray flux" && mc.ax.yreversed[]
    @test !isempty(colorbuffer(mc.fig; px_per_unit = 1))
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    set_color!(sess, :component)
    @test !sc.colorbar.blockscene.visible[]
    # The 1ω modes: not covered (light gray) before a TaLIS check, the verdict colors after
    # it, and the margin on its scale.
    set_color!(sess, :omega1_disposition)
    @test occursin("TaLIS", sess.status[]) && !sc.colorbar.blockscene.visible[]
    @test all(==(B._hexcolor(DISPOSITION_COLORS[:unchecked])), sc.body.color[])
    start_talis!(sess; spawn = false)
    @test disposition_of(sess.talis, sess.target.target[]) !== nothing
    verdicts = Set(disposition_status(sess.talis, sess.target.target[]))
    @test issubset(Set(sc.body.color[]), Set(B._hexcolor(DISPOSITION_COLORS[v]) for v in verdicts))
    @test B._hexcolor(DISPOSITION_COLORS[:unchecked]) ∉ sc.body.color[] || :unchecked in verdicts
    # a 1ω row under inspection is drawn, and the daylight view looks down its beamlet
    @test !sc.focus_mesh.visible[] && !sc.focus_lines.visible[]
    i1 = findfirst(x -> x.rule === :clearance_1w, talis_rows(sess.talis))
    focus_talis_row!(sess.talis, i1)
    a1 = sess.talis.focus[].approach
    @test sc.focus_mesh.visible[] && sc.focus_lines.visible[]
    talis_view!(sess, :daylight)
    kv = sc.camera.lookat - sc.camera.eye
    @test sc.camera.ortho && !sc.camera.turntable
    @test kv / sqrt(sum(abs2, kv)) ≈ a1.beamlet[1] && collect(sc.camera.lookat) ≈ (a1.x_hw + a1.x_beam) / 2
    talis_view!(sess, :grazing)
    @test abs(sum((sc.camera.lookat - sc.camera.eye) .* a1.beamlet[1])) < 1e-9
    @test_throws ArgumentError talis_view!(sess, :side)
    # the pinch mode draws the other beams near the same part with it
    n0 = length(sc.focus_lines[1][])
    set_disposition_filter!(sess.talis; tight = DISPOSITION_RANGE)
    set_talis_pinch!(sess.talis, true)
    np = length(sess.talis.focus[].pinch)
    @test length(sc.focus_lines[1][]) == n0 + sum(2 * (length(p.surface.outline) + 1) for p in sess.talis.focus[].pinch; init = 0)
    @test np == count(a -> a.beam != a1.beam,
                      pinch_approaches(sess.talis, sess.talis.focus[].row.component; threshold = DISPOSITION_RANGE))
    set_talis_pinch!(sess.talis, false)
    set_disposition_filter!(sess.talis; tight = 1.0)
    @test length(sc.focus_lines[1][]) == n0
    # a click on a facet in a 1ω color mode gives its verdict in the status line
    tk = findfirst(==(:clear), sess.talis.disposition[].status)
    @test pick_disposition!(sess, tk) && startswith(sess.status[], String(sess.target.target[].components[sess.target.target[].tri_comp[tk]].name) * ": clear")
    @test !pick_disposition!(sess, 0)
    # and the pointer over a facet labels it with that verdict, one clause per line
    tt = sess.target.target[]
    lab = disposition_label(sess, tk)
    @test startswith(lab, String(tt.components[tt.tri_comp[tk]].name) * "\nclear")
    onface(p) = B._pick(sc, B.pixel_ray(sc.camera, p)..., p).kind === :surface
    hp = first(p for p in ((Float64(x), Float64(y)) for x in 50:25:850, y in 50:25:750) if onface(p))
    B.camera_move!(sc.camera, hp)
    hk = sc.hover_tri[]
    @test hk != 0 && sc.hover_label.visible[] && only(sc.hover_label.text[]) == disposition_label(sess, hk)
    B.camera_move!(sc.camera, (-50.0, -50.0))
    @test sc.hover_tri[] == 0 && !sc.hover_label.visible[]
    B.camera_move!(sc.camera, hp)
    set_color!(sess, :component)
    @test !pick_disposition!(sess, tk) && disposition_label(sess, tk) == ""
    @test sc.hover_tri[] == 0 && !sc.hover_label.visible[]
    set_color!(sess, :omega1_disposition)
    clear_talis_focus!(sess.talis)
    @test !sc.focus_mesh.visible[] && !sc.focus_lines.visible[]
    # the keep-out map is drawn on its sphere in the colors of its classes
    @test !sc.corridor.visible[]
    show_corridor!(sess)
    gs = corridor_surface(sess.corridor.map[]; tight = sess.talis.tight[])
    @test sc.corridor.visible[] && length(sc.corridor[1][].position) == 3 * length(gs.faces)
    # the view from a diagnostic looks from the instrument toward the center of its view
    sl = sight_line("nif_sxi_upper")
    B.look_from_sight!(sc, sl)
    @test B.normalize(sc.camera.eye - sc.camera.lookat) ≈ sl.axis && sc.camera.lookat ≈ sl.center
    # and the image it sees is laid over the view: without a drive field on the body, the
    # radiosity of the drive
    im = show_sight!(sc.layers, "nif_sxi_upper")
    @test im.field === :radiosity && sc.sight_image.visible[] && sc.sight_frame.visible[]
    @test isequal(im.values, render(sess.target.target[], element_values(sess.drive.result[], :radiosity), im.camera))
    @test length(sc.sight_image.color[]) == 6 * count(!isnan, im.values) && length(sc.sight_frame[1][]) == 2 * (2 * 48 + 8)
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    clear_sight!(sc.layers)
    @test !sc.sight_image.visible[] && !sc.sight_frame.visible[] && sc.layers.sight[] === nothing
    # seen from outside, only the cells facing the eye are drawn; from inside, all of them
    clear = Makie.RGBAf(0, 0, 0, 0)
    cls = [Makie.RGBAf(Makie.RGBf(B._hexcolor(CORRIDOR_COLORS[k])), CORRIDOR_OPACITY[k]) for k in gs.fills]
    o = Makie.Point3f(sess.corridor.map[].origin...)
    ctr = [sum(Makie.Point3f(gs.vertices[i]...) for i in f) / 3 for f in gs.faces]    # as drawn, in Float32
    sc.camera.ortho = false
    B.orient_camera!(sc.camera, :iso)
    B.fit_camera!(sc.camera, Makie.Vec3d(o...), sess.corridor.map[].radius)
    eye = Makie.Point3f(sc.camera.eye...)
    @test B.norm(eye - o) > sess.corridor.map[].radius
    near = [B.dot(p - o, eye - p) > 0 for p in ctr]
    @test 0 < count(near) < length(near) / 2 && sc.corridor.color[][3:3:end] == ifelse.(near, cls, clear)
    # an orthographic view looks along one direction: half of the sphere faces it
    sc.camera.ortho = true
    sc.camera.on_change()
    back = Makie.Point3f((sc.camera.eye - sc.camera.lookat)...)
    near = [B.dot(p - o, back) > 0 for p in ctr]
    @test sc.corridor.color[][3:3:end] == ifelse.(near, cls, clear)
    sc.camera.ortho = false
    sc.camera.eye = Makie.Vec3d(o...) + 0.1 * B.normalize(sc.camera.eye - Makie.Vec3d(o...))
    sc.camera.on_change()
    @test sc.corridor.color[][3:3:end] == cls
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    show_corridor!(sess, false)
    @test !sc.corridor.visible[]
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    # and on a plane
    set_corridor_surface!(sess, :plane)
    show_corridor!(sess)
    gp = corridor_surface(sess.corridor.map[]; tight = sess.talis.tight[])
    @test sc.corridor.visible[] && length(sc.corridor[1][].position) == 3 * length(gp.faces)
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    show_corridor!(sess, false)
    set_corridor_surface!(sess, :sphere)
    set_color!(sess, :omega1_margin)
    @test sc.colorbar.blockscene.visible[] && sc.colorbar.limits[] == (-DISPOSITION_RANGE, DISPOSITION_RANGE)
    @test occursin("1ω clearance margin", sc.colorbar.label[])
    set_color!(sess, :component)
    @test !sc.colorbar.blockscene.visible[]

    # beam edits move the drawn aim; disabled beams stay drawn, dimmed
    edit_beams!(sess.beams, 3, :z, "4.0")
    mem = beam_rows(sess.beams)[3].members
    @test sc.aims[1][][mem[1]][3] ≈ sign(sess.beams.beams[][mem[1]].aim[3]) * 4.0
    set_enabled!(sess.beams, 3, false)
    @test all(c -> c.alpha < 0.5, sc.aims.color[][mem])
    set_enabled!(sess.beams, 3, true)

    # beams take their group's color; a new group gets a separate color
    pal = cluster_colors(sess.beams)
    @test sc.aims.color[][1] == B._hexcolor(pal[sess.beams.cluster[][1]])
    set_cluster!(sess.beams, [1, 2], "backlighter")
    @test sc.aims.color[][1] == B._hexcolor(cluster_colors(sess.beams)[:backlighter])
    @test sc.aims.color[][1] != sc.aims.color[][3]
    set_cluster!(sess.beams, [1, 2], String(sess.beams.beams[][1].group))

    # A selected component is highlighted, and a selected beam is drawn bold.
    @test !sc.highlight.visible[]
    select!(sess.view, "part:capsule")
    @test sc.highlight.visible[] && length(sc.highlight[1][]) == count(==(6), t.tri_comp)   # faces
    # an entrance hole is highlighted with its closing lip
    set_leh_closure!(sess.target, true)
    tl = sess.target.target[]
    select!(sess.view, "comp:hohlraum_leh_top")
    nleh = count(k -> tl.components[k].name in (:hohlraum_leh_top, :hohlraum_leh_top_lip), tl.tri_comp)
    @test sc.highlight.visible[] && length(sc.highlight[1][]) == nleh &&
          nleh > count(k -> tl.components[k].name === :hohlraum_leh_top, tl.tri_comp)
    set_leh_closure!(sess.target, false)
    # every selected component is highlighted: a part in pieces with all of them
    tn = sess.target.target[]
    ntri(names) = count(k -> tn.components[k].name in names, tn.tri_comp)
    select!(sess.view, "part:capsule")
    n1 = length(sc.highlight[1][])
    select_add!(sess.view, "comp:hohlraum_cap_top")
    @test length(sc.highlight[1][]) > n1
    sess.view.cutaway[] = false                                # whole triangles, so the highlight is not cut either
    @test length(sc.highlight[1][]) == ntri((:capsule, :hohlraum_cap_top))
    select!(sess.view, "part:hohlraum")
    nh = count(k -> tn.components[k].part === :hohlraum, tn.tri_comp)
    @test length(sc.highlight[1][]) == nh
    sess.view.cutaway[] = true                                 # cut with the body
    @test length(sc.highlight[1][]) != nh
    sess.view.cutaway[] = false
    @test selection_bounds(sess)[2] > 5                     # the part in pieces is found
    sess.view.cutaway[] = true
    # Esc on the canvas clears the selection
    ev = B.Makie.events(sc.lscene.scene)
    ev.keyboardbutton[] = B.Makie.KeyEvent(B.Makie.Keyboard.escape, B.Makie.Keyboard.press)
    @test sess.view.selection[] == "" && isempty(selected_ids(sess.view)) && !sc.highlight.visible[]
    select!(sess.view, "group:inner23")
    @test !sc.highlight.visible[] && sc.selected_rays.visible[] && finite(sc.selected_rays[1][]) == 2 * 8
    select_add!(sess.view, "group:inner30")
    @test finite(sc.selected_rays[1][]) == 2 * 16
    c0 = selection_center(sess)
    @test c0 !== nothing && abs(c0[3]) < 3.5

    # beams colored by their worst clearance status
    bt = sess.beams
    for i in eachindex(bt.enabled[])
        bt.enabled[][i] = i in (1, 2)
    end
    notify(bt.enabled)
    start_clearance!(sess; spawn = false)
    sess.view.beam_color[] = :clearance
    worst = beam_status(sess)
    status_color(k) = Makie.RGBAf(Controllers.STATUS_COLORS[k]...)
    @test Set(keys(worst)) == Set(b.name for b in active_beams(bt))
    @test sc.aims.color[][1] == status_color(worst[bt.beams[][1].name])
    sess.view.beam_color[] = :group
    @test beam_status(sess) === nothing

    # A target change gives a new mesh, and the map is cleared until the drive is computed
    # again.
    edit_part!(sess.target, 1, :radius, "3.0")
    @test sess.drive.result[] === nothing
    @test mc.ax.title[] == "Compute the drive to see the flux map"
    new_target!(sess, :foil)
    @test Set(keys(component_colors(sess.target.target[]))) == Set([:foil, :main])
    build_scenario!(sess)
    @test mc.ax.title[] == "Foil laser irradiance" && !mc.ax.yreversed[]
    # hidden components are not drawn and not picked
    n = sc.ntriangles[]
    set_display!(sess.view, :main, :invisible)
    @test sc.ntriangles[] < n
    B.reset_view!(sc)
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    @test length(sc.lscene.scene.plots) == nplots
end

@testset "CAD camera (offscreen)" begin
    sess = DesignSession(resolution = :coarse)
    sc = B.scene_canvas(sess)
    c = sc.camera
    t = sess.target.target[]
    # the view holds the whole target; near and far planes bracket it
    near, far = B.clip_planes(c)
    C, R = c.bounds
    @test 0 < near < B.norm(c.eye - C) - t.scale && far > B.norm(c.eye - C) + t.scale
    # projection and pixel rays are inverses
    p = B.Makie.Vec3d(0.5, -0.3, 1.2)
    px = B.project_point(c, p)
    o, d = B.pixel_ray(c, px)
    @test B.norm(B.cross(p - o, d)) < 1e-9
    # zooming toward a pixel keeps the point under it fixed, and moves the eye in
    B.orient_camera!(c, :front)
    mid = (c.viewport[3] / 2, c.viewport[4] / 2)
    off = (mid[1] + 60, mid[2] + 40)
    q, hit = B._point_under(c, off)
    @test hit                                          # the wall is under that pixel
    d0 = B.norm(c.eye - q)
    B.camera_scroll!(c, off, 2)
    @test all(isapprox.(B.project_point(c, q), off; atol = 1e-6))
    @test B.norm(c.eye - q) ≈ 0.85^2 * d0
    # deep inside the hohlraum the near plane follows, nothing is clipped
    for _ in 1:20
        B.camera_scroll!(c, off, 1)
    end
    near, far = B.clip_planes(c)
    @test near < 0.2 * B.norm(c.eye - q)
    # orbiting about a center keeps that center under the same pixel
    B.fit_all!(sc)
    ctr = B.Makie.Vec3d(0, 0, 2.0)
    before = B.project_point(c, ctr)
    B.orbit_camera!(c, 0.4, 0.2; center = ctr)
    @test all(isapprox.(B.project_point(c, ctr), before; atol = 1e-6))
    # turntable keeps z up on screen
    @test B.camera_frame(c)[3][3] > 0
    # a free rotation rolls the view; switching the turntable back on levels it (the eye
    # and the direction it looks along kept), and it stays level while orbiting
    B.set_turntable!(sc, false)
    B.orbit_camera!(c, 0.4, 0.5; center = ctr)
    c.up = B._rotate(c.up, B.camera_frame(c)[1], 0.8)
    c.on_change()
    eye0, f0 = c.eye, B.camera_frame(c)[1]
    @test abs(B.camera_frame(c)[2][3]) > 0.1                   # the screen's right axis is off the horizon
    B.set_turntable!(sc, true)
    fr = B.camera_frame(c)
    @test abs(fr[2][3]) < 1e-12 && fr[3][3] > 0 && c.eye == eye0 && fr[1] ≈ f0 && c.turntable
    B.orbit_camera!(c, 0.3, -0.2; center = ctr)
    @test abs(B.camera_frame(c)[2][3]) < 1e-12
    # looking straight down z, every roll is level: the view is left as it is
    B.standard_view!(sc, :top)
    up0 = c.up
    B.level_camera!(c)
    @test c.up == up0
    B.standard_view!(sc, :iso)
    # panning moves a point at the grab depth with the pointer
    g = B.Makie.Vec3d(0, 0, 0)
    pg = B.project_point(c, g)
    depth = B.dot(g - c.eye, B.camera_frame(c)[1])
    B.pan_camera!(c, 25, -10; depth)
    @test all(isapprox.(B.project_point(c, g), (pg[1] + 25, pg[2] - 10); atol = 1e-6))
    # The orthographic view takes the same gestures.
    B.set_projection!(sc, true)
    q2, _ = B._point_under(c, off)
    B.camera_scroll!(c, off, -1)
    @test all(isapprox.(B.project_point(c, q2), off; atol = 1e-6))
    B.set_projection!(sc, false)

    # clicks select what is under the pointer: the wall in front, a beam near its axis
    B.orient_camera!(c, :front)
    B.select!(sess.view, "")
    B.camera_press!(c, mid, :left)
    B.camera_release!(c, mid)
    @test startswith(sess.view.selection[], "comp:")
    i = 5
    path = scene_layer(sc.layers, :beams).paths[i]
    bpx = B.project_point(c, (path.start + path.aim) / 2)
    c.last_click = -Inf
    B.camera_press!(c, bpx, :left)
    B.camera_release!(c, bpx)
    @test sess.view.selection[] == beam_id(sess.beams.beams[][i])
    j = 9
    path2 = scene_layer(sc.layers, :beams).paths[j]
    bpx2 = B.project_point(c, (path2.start + path2.aim) / 2)
    c.last_click = -Inf
    B.camera_press!(c, bpx2, :left; ctrl = true)
    B.camera_release!(c, bpx2)
    @test selected_beams(sess) == sort([i, j])
    select!(sess.view, beam_id(sess.beams.beams[][i]))
    # a drag is not a click; it orbits about the selection
    sel = sess.view.selection[]
    e0 = c.eye
    B.camera_press!(c, mid, :left)
    B.camera_move!(c, (mid[1] + 50, mid[2]))
    B.camera_release!(c, (mid[1] + 50, mid[2]))
    @test sess.view.selection[] == sel && c.eye != e0
    # double click fits the clicked component
    B.select!(sess.view, "part:capsule")
    B.fit_selection!(sc, sess)
    @test B.norm(c.lookat) < 0.1                       # the capsule is at TCC
    @test B.norm(c.eye - c.lookat) < 0.5 * t.scale / sind(c.fov / 2)
    # standard views and the view down a beam
    B.standard_view!(sc, :top)
    @test B.camera_frame(c)[1] ≈ B.Makie.Vec3d(0, 0, -1)
    select!(sess.view, "group:outer44")
    B.look_along_beam!(sc, sess)
    b = sess.beams.beams[][first(selected_beams(sess))]
    @test B.camera_frame(c)[1] ≈ B.Makie.Vec3d(direction(b)...)
    # the triad follows the rotation
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    # The session keeps the pose, which is saved but is not an undo step. A pose set with
    # notification, as when a session is loaded, moves the camera, and `nothing` brings
    # back the default view.
    B.orbit_camera!(c, 0.3, 0.1)
    B.set_projection!(sc, true)
    p = sess.view.camera[]
    @test p == B.camera_pose(c) && p.ortho && !can_undo(sess)
    saved = (; eye = (9.0, -12.0, 4.0), lookat = (0.5, 0.0, 1.0), up = (0.0, 0.0, 1.0), ortho = false,
             turntable = false)
    sess.view.camera[] = saved
    @test (c.eye, c.lookat, c.up) == (B.Makie.Vec3d(saved.eye...), B.Makie.Vec3d(saved.lookat...), B.Makie.Vec3d(0, 0, 1))
    @test !c.ortho && !c.turntable && sess.view.camera[] == saved
    sess.view.camera[] = nothing
    @test B.camera_frame(c)[1] ≈ B._normalized(B.Makie.Vec3d(1, 1, -0.75)) && B.norm(c.lookat) < 1e-12
    @test sess.view.camera[] == B.camera_pose(c)
end

@testset "window outlines, parts and TaLIS beam colors (offscreen)" begin
    sess = DesignSession(resolution = :coarse)
    sc = B.scene_canvas(sess)
    nplots = length(sc.lscene.scene.plots)
    finite(pts) = count(p -> all(isfinite, p), pts)
    @test finite(sc.outlines[1][]) == 0
    add_window!(sess.target)
    add_window!(sess.target; phi = 200.0, open = true)
    # Round windows have inside and outside circles of 48 pieces each.
    @test finite(sc.outlines[1][]) == 2 * 2 * 48 * 2
    R = sess.target.parts[][1].values[:radius]
    @test all(p -> abs(hypot(p[1], p[2]) - R) < 0.02, filter(p -> all(isfinite, p), sc.outlines[1][]))
    @test sc.outlines.color[][end] == Makie.RGBAf(Controllers.WINDOW_COLORS.open...)
    # the closed window has a color; the open one is a hole
    pal = component_colors(sess.target.target[])
    @test haskey(pal, :hohlraum_window_1) && !haskey(pal, :hohlraum_window_2)
    # A rectangular window has two arcs and two axial edges per loop.
    set_window_round!(sess.target, 1, false)
    @test finite(sc.outlines[1][]) == 2 * 48 * 2 + 2 * (2 * 12 + 2) * 2
    set_window_round!(sess.target, 1, true)
    # a part is drawn and selectable
    add_part!(sess.target, :disk; z = 7.0, r1 = 1.0, theta = 180)
    @test haskey(component_colors(sess.target.target[]), :disk_1)
    select!(sess.view, "part:disk_1")
    @test sc.highlight.visible[]
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    # beams colored by the TaLIS report
    bt = sess.beams
    for i in eachindex(bt.enabled[])
        bt.enabled[][i] = i in (1, 2)
    end
    notify(bt.enabled)
    remove_part!(sess.target, 1)
    start_talis!(sess; spawn = false)
    @test beam_status(sess) === nothing                  # colored by cone
    sess.view.beam_color[] = :talis
    worst = beam_status(sess)
    status_color(k) = Makie.RGBAf(Controllers.STATUS_COLORS[k]...)
    @test Set(keys(worst)) == Set(b.name for b in active_beams(bt))
    @test sc.aims.color[][1] == status_color(worst[bt.beams[][1].name])
    # by the tier of the rules-of-engagement scan: green, amber and red as pass, review and fail
    start_roe!(sess)
    st = Dict(:green => :pass, :amber => :review, :red => :fail)
    @test sess.view.beam_color[] === :roe &&
          sc.aims.color[][1] == status_color(st[roe_tiers(sess.roe)[bt.beams[][1].name]])
    remove_window!(sess.target, 2)
    remove_window!(sess.target, 1)
    @test finite(sc.outlines[1][]) == 0
    @test length(sc.lscene.scene.plots) == nplots
end

@testset "frame axes (offscreen)" begin
    sess = DesignSession(resolution = :coarse)
    sc = B.scene_canvas(sess)
    nplots = length(sc.lscene.scene.plots)
    @test !sc.frame_axes.visible[] && !sc.frame_names.visible[]
    @test add_frame!(sess.target; name = :mount, x = 1.0, theta = 90.0)
    @test !sc.frame_axes.visible[]                          # neither selected nor switched on
    select!(sess.view, "frame:mount")
    L = max(0.2, 0.2 * sess.target.target[].scale)
    segs = sc.frame_axes[1][]
    # x along chamber -z, y along +y, z along +x, from (1, 0, 0), in red, green, blue
    @test sc.frame_axes.visible[] && length(segs) == 6
    @test all(isapprox.(segs[2:2:6] .- segs[1:2:5], [Point3f(0, 0, -L), Point3f(0, L, 0), Point3f(L, 0, 0)]; atol = 1e-5))
    @test sc.frame_axes.color[][1:2:5] == collect(B.TRIAD_COLORS)
    @test sc.frame_names.visible[] && sc.frame_names.text[] == ["mount"]
    # A triad switched on is drawn while another node is selected, with the end frame of
    # the hohlraum toggled too.
    set_triad!(sess.view, :mount, true)
    set_triad!(sess.view, Symbol("hohlraum.leh_top"), true)
    select!(sess.view, "target")
    @test length(sc.frame_axes[1][]) == 12 && Set(sc.frame_names.text[]) == Set(["mount", "hohlraum.leh_top"])
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    set_triad!(sess.view, :mount, false)
    set_triad!(sess.view, Symbol("hohlraum.leh_top"), false)
    @test !sc.frame_axes.visible[] && length(sc.lscene.scene.plots) == nplots
end

@testset "time chart and the 3D view at a time (offscreen)" begin
    # (a hohlraum wide enough to take in some unconverted light, for the irradiance chart)
    sess = DesignSession(resolution = :coarse)
    @test edit_part!(sess.target, 1, :radius, "6.0") && edit_part!(sess.target, 1, :leh_radius, "5.5")
    sc = B.scene_canvas(sess)
    tc = B.time_canvas(sess)
    nplots = (length(tc.ax.scene.plots), length(tc.ax2.scene.plots))
    shown(pools) = sum(count(p -> p.visible[], pool) for pool in values(pools))
    @test shown(tc.left) == 0 && !tc.cursor.visible[]
    use_pulse_shape!(sess; step = 1.0)
    @test shown(tc.left) == length(time_chart(sess).left.series) == 5 && shown(tc.right) == 0
    @test tc.ax.ylabel[] == "Laser power (TW)" && !tc.ax2.ylabelvisible[]
    start_history!(sess)
    h = sess.time.history[]
    # the drive chart: Tr and Dante 1 on the left, a2/a0 and a4/a0 on the right
    @test shown(tc.left) == 2 && shown(tc.right) == 2 && tc.ax2.ylabelvisible[]
    @test tc.left[:solid][1][1][] == [Point2f(x, y) for (x, y) in zip(h.time, h.Tr)]
    @test tc.left[:dash][1][1][] == [Point2f(x, y) for (x, y) in zip(h.time, h.diagnostics[1].Tr)]
    @test tc.left[:dash][1].visible[]                       # Dante 1, dashed
    set_chart!(sess.time, :energy)
    @test shown(tc.left) == length(h.energy) && shown(tc.right) == 0
    # The cursor is drawn on the chart, and the 3D view is colored by that step on one
    # scale.
    set_time_cursor!(sess, 7.9)
    k = time_step(sess.time)
    @test tc.cursor.visible[] && tc.cursor[1][] == [h.time[k]]
    @test sess.view.color[] === :incident
    @test sc.colorbar.label[] == Controllers.DRIVE_FIELD_LABELS[:incident] * " at " * time_label(sess)[5:end]
    @test sc.colorbar.limits[] == h.range[:incident]
    @test !isempty(colorbuffer(tc.fig; px_per_unit = 1)) && !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    set_time_cursor!(sess, NaN)
    @test !tc.cursor.visible[] && !occursin(" at ", sc.colorbar.label[])
    # the irradiance chart on a log axis (its peaks and the threshold line), and back
    set_unconverted_ratio!(sess.drive, 0.05, 0.0)
    set_participation!(sess.beams, collect(eachindex(sess.beams.beams[])), 1, true)
    start_irradiance!(sess)
    ch = time_chart(sess, :irradiance)
    @test sess.time.chart[] === :irradiance && isempty(ch.empty) && tc.ax.yscale[] === log10
    @test shown(tc.left) == length(ch.left.series) && !isempty(colorbuffer(tc.fig; px_per_unit = 1))
    set_chart!(sess.time, :energy)
    @test tc.ax.yscale[] === identity && shown(tc.left) == length(time_chart(sess).left.series)
    @test (length(tc.ax.scene.plots), length(tc.ax2.scene.plots)) == nplots
end

@testset "comparison with VisRad as a coloring (offscreen)" begin
    isdefined(@__MODULE__, :synthetic_workspace) || include(joinpath(pkgdir(Briareus), "test", "vrw_fixture.jl"))
    dir = mktempdir()
    src = joinpath(dir, "parity.vrw")
    write(src, synthetic_workspace() * "\n" * power_source_section(["CAD_0" => [10.0, 0.0, 2.5, 7.25]]))
    sess = DesignSession(resolution = :coarse)
    import_visrad_workspace!(sess, src; include = o -> o.name == "CAD_0")
    sc = B.scene_canvas(sess)
    set_color!(sess, :visrad_residual)
    build_scenario!(sess)
    r = visrad_parity(sess)
    m = maximum(abs, filter(isfinite, r))
    # a diverging scale about zero that spans the largest residual
    @test sc.colorbar.blockscene.visible[] && occursin("Briareus − VisRad", sc.colorbar.label[])
    @test sc.colorbar.limits[][1] == -sc.colorbar.limits[][2] && sc.colorbar.limits[][2] ≈ m
    @test !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    set_color!(sess, :component)
    @test !sc.colorbar.blockscene.visible[]
end

@testset "Daylight pictures of the 1ω review (offscreen)" begin
    sess = DesignSession(resolution = :coarse)
    inp = BriareusGUI._talis_inputs(sess)
    review = omega1_review(inp.target, inp.beams; threshold = 50.0, inp.kw...)
    @test length(review.items) >= 2
    pics = B.review_images(sess, review; max_images = 2)
    @test sort!(collect(keys(pics))) == [1, 2] && sess.talis.focus[] === nothing
    # a PNG as a data URI (the signature of a PNG encodes as iVBORw0KGgo), one per approach
    @test all(p -> startswith(p, "data:image/png;base64,iVBORw0KGgo"), values(pics)) && pics[1] != pics[2]
    dir = mktempdir()
    page = read(write_omega1_review(dir, review; images = pics)[1], String)
    @test count("<img alt=\"view of approach", page) == 2 && occursin(pics[1], page)
    # the camera of the last picture is the Daylight view of its approach
    a = review.items[2].approach
    cam = sess.view.camera[]
    @test cam.ortho && collect(cam.lookat) ≈ collect((a.x_hw + a.x_beam) / 2)
end

@testset "a design compared with a reference (offscreen)" begin
    ref = DesignSession(resolution = :coarse)
    sess = DesignSession(resolution = :coarse)
    @test edit_part!(sess.target, part_index(sess.target, :capsule), :z, "0.5")
    cmp = BriareusGUI.compare_design(sess, ref)
    moved = only(p for p in cmp.diff.parts if p.status !== :same)
    @test moved.part === :capsule && moved.status === :moved && collect(moved.shift) ≈ [0, 0, 0.5]
    @test [c.part for c in cmp.ghost] == [:capsule] && isempty(cmp.arrows)
    @test startswith(cmp.text, "against the reference: 1 parts moved, 0 changed, 0 removed, 0 added; 0 beams changed")
    # the reference capsule is drawn where it was, translucent
    sc = B.scene_canvas(sess)
    show_comparison!(sc.layers, cmp)
    rc = only(c for c in ref.target.target[].components if c.part === :capsule)
    @test sc.compare_ghost.visible[] && length(sc.compare_ghost[1][].position) == 3 * length(rc.mesh.triangles)
    @test !sc.compare_arrows.visible[] && !isempty(colorbuffer(sc.fig; px_per_unit = 1))
    clear_comparison!(sc.layers)
    @test !sc.compare_ghost.visible[]
end
