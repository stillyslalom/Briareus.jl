# This file tests the scene layers (controllers/scene_layers.jl): the 3D scene of a session
# as data, the layer revisions and listeners, and picking. The tests need no window.

@testset "scene layers: content, revisions, and listeners (no window)" begin
    sess = DesignSession(resolution = :coarse)
    s = scene_layers(sess)
    t = sess.target.target[]
    @test all(n -> layer_revision(s, n) == 1 && scene_layer(s, n) isa NamedTuple, SCENE_LAYERS)
    @test_throws KeyError scene_layer(s, :nowhere)
    body, col = scene_layer(s, :body), scene_layer(s, :coloring)
    # The body contains every opaque triangle whole, each with its target index, and the
    # cut layer describes the cutaway.
    nopaque = count(t.tri_opaque)
    @test length(body.opaque_source) == nopaque && length(body.opaque.positions) == 3 * nopaque
    @test body.target === t && body.components == [c.name for c in t.components]
    @test scene_layer(s, :cut).kind === :sector && !isempty(scene_layer(s, :cut).sections)
    @test all(k -> body.drawn[k] == 1, body.opaque_source) && body.component === t.tri_comp
    # colored by component, as the swatches of the model tree are
    pal = component_colors(t)
    @test col.kind === :colors && !col.colorbar && length(col.colors) == length(t.tri_area)
    @test all(k -> col.colors[k] == scene_color(pal[t.components[t.tri_comp[k]].name]), body.opaque_source)
    @test scene_color("#0072B2", 0.5) == (0.0f0, 0x72 / 255.0f0, 0xB2 / 255.0f0, 0.5f0)
    @test_throws ArgumentError scene_color("blue")
    # Part, beam-group, and selection colors are at least 0.2 apart in RGB, with each
    # channel from 0 to 1.
    rgb(h) = collect(scene_color(h)[1:3])
    apart(a, b) = sqrt(sum(abs2, rgb(a) .- rgb(b))) > 0.2
    @test all(apart(p, g) for p in PART_COLORS, g in GROUP_COLORS)
    @test all(apart(SELECTION_COLOR, c) for c in (PART_COLORS..., GROUP_COLORS...))
    @test scene_layer(s, :highlight).triangles.colors == [scene_color(SELECTION_COLOR, 0.8)]

    # a listener receives the rebuilt layers, and a revision counts the rebuilds
    seen = Any[]
    on_layers(n -> push!(seen, n), s)
    sess.view.cutaway[] = false
    @test seen == [(:cut,)] && layer_revision(s, :cut) == 2
    @test layer_revision(s, :body) == 1 && layer_revision(s, :coloring) == 1 && layer_revision(s, :beams) == 1
    @test scene_layer(s, :cut).kind === :none && isempty(scene_layer(s, :cut).sections)
    # a drive field rebuilds the coloring only: one value per triangle on one scale
    empty!(seen)
    set_color!(sess, :laser)
    col = scene_layer(s, :coloring)
    used = scene_layer(s, :body).opaque_source
    @test !isempty(seen) && all(==((:coloring,)), seen) && layer_revision(s, :body) == 1
    @test col.kind === :values && col.colorbar && col.label == Controllers.DRIVE_FIELD_LABELS[:laser]
    @test col.colormap === :inferno && col.limits == (0.0, maximum(filter(isfinite, col.values[used])))
    @test col.limits[2] > 1e13 && length(col.values) == length(t.tri_area)
    # The scale texts label the low end, middle, and high end.
    @test col.scale == Controllers.scale_texts(col.limits) && col.scale[1] == "0" && occursin("×10¹", col.scale[3])
    @test Controllers.scale_text.((0.0, 2.5e14, -1.25e-5, 9999.0, 12345.0, 0.001, 9.996e14, 1.0, -0.25)) ==
          ("0", "2.5×10¹⁴", "-1.25×10⁻⁵", "1×10⁴", "1.23×10⁴", "0.001", "1×10¹⁵", "1", "-0.25")
    # a locked range and a logarithmic scale rebuild the coloring only, and hold per color mode
    auto = col.limits
    @test col.adjustable && !col.locked && !col.log
    empty!(seen)
    set_color_scale!(sess.view; limits = (1e13, 4e14))
    col = scene_layer(s, :coloring)
    @test seen == [(:coloring,)] && col.limits == (1e13, 4e14) && col.locked && !col.log &&
          col.scale == ["1×10¹³", "2.05×10¹⁴", "4×10¹⁴"]
    set_color_scale!(sess.view; limits = (1e13, 4e14))            # the same range: no rebuild
    @test length(seen) == 1
    set_color_scale!(sess.view; log = true)
    col = scene_layer(s, :coloring)
    @test col.log && col.locked && col.limits == (1e13, 4e14) && col.scale == ["1×10¹³", "6.32×10¹³", "4×10¹⁴"]
    # without a lock, a logarithmic scale that reaches zero spans three decades
    set_color_scale!(sess.view; limits = nothing)
    col = scene_layer(s, :coloring)
    @test col.log && !col.locked && col.limits == (auto[2] / 1000, auto[2])
    @test_throws ArgumentError set_color_scale!(sess.view; limits = (2.0, 1.0))
    @test_throws ArgumentError set_color_scale!(sess.view, :nothing_like_a_mode; log = true)
    set_color_scale!(sess.view, :radiosity; limits = (0.0, 1.0))  # another mode's scale: this one stays
    @test scene_layer(s, :coloring).limits == (auto[2] / 1000, auto[2])
    set_color_scale!(sess.view; log = false)
    @test scene_layer(s, :coloring).limits == auto && !scene_layer(s, :coloring).log
    # the readout of a surface pick: the component, and the value with the unit of the scale
    col = scene_layer(s, :coloring)
    k = used[argmax(col.values[used])]
    at(k) = (; kind = :surface, id = "", triangle = Int(k), beam = 0, distance = 1.0)
    @test t.components[t.tri_comp[k]].name === :hohlraum_wall &&
          pick_text(s, at(k)) == "Wall, " * col.scale[3] * " W/cm²"         # the largest value: the scale's high end
    set_color!(sess, :component)
    @test pick_text(s, at(k)) == "Wall"
    @test !scene_layer(s, :coloring).adjustable
    @test scene_layer(s, :coloring).kind === :colors && isempty(scene_layer(s, :coloring).scale)

    # the beams: rays, aim points, and landing points, or volumes
    b = scene_layer(s, :beams)
    @test b.style === :rays && length(b.paths) == 48 && length(b.colors) == 48 && isempty(b.volumes)
    @test length(b.rays.positions) == 96 && length(b.aims.positions) == 48 && length(b.hits.positions) == 48
    pal = cluster_colors(sess.beams)
    @test b.colors[1] == scene_color(pal[sess.beams.cluster[][1]]) && b.rays.colors[1:2] == [b.colors[1], b.colors[1]]
    sess.view.beams[] = :volumes
    b = scene_layer(s, :beams)
    @test length(b.volumes.faces) > 48 * 24 && length(b.volumes.colors) == length(b.volumes.positions)
    @test maximum(maximum, b.volumes.faces) == length(b.volumes.positions) && b.volumes.colors[1][4] ≈ 0.22f0
    sess.view.beams[] = :off
    @test isempty(scene_layer(s, :beams).rays) && isempty(scene_layer(s, :beams).volumes)
    sess.view.beams[] = :rays
    set_enabled!(sess.beams, 3, false)
    mem = beam_rows(sess.beams)[3].members
    @test all(c -> c == Controllers.BEAM_OFF, scene_layer(s, :beams).colors[mem])
    sess.view.show_off[] = false
    @test all(c -> c[4] == 0, scene_layer(s, :beams).colors[mem])
    sess.view.show_off[] = true
    set_enabled!(sess.beams, 3, true)

    # the selection: a component's triangles, or the selected beams' axes
    select!(sess.view, "part:capsule")
    ncap = count(k -> t.components[k].part === :capsule, t.tri_comp)
    @test length(scene_layer(s, :highlight).triangles.positions) == 3 * ncap &&
          isempty(scene_layer(s, :highlight).hidden)
    # A closed, smooth capsule has no outline. The hohlraum's outline, which is drawn over
    # the other parts, is the two edges where the wall meets the caps, and each outline
    # edge has a triangle of the hohlraum. The entrance holes are pieces of the part, so
    # their rims lie inside the selection.
    @test isempty(scene_layer(s, :highlight).outline)
    select!(sess.view, "part:hohlraum")
    hl = scene_layer(s, :highlight)
    zs = Set(round(p[3]; digits = 3) for p in hl.outline.positions)
    @test !isempty(hl.outline) && length(hl.outline_source) == length(hl.outline.positions) ÷ 2 &&
          all(k -> t.components[t.tri_comp[k]].part === :hohlraum, hl.outline_source) && length(zs) == 2
    select!(sess.view, "part:capsule")
    # A hidden part is highlighted faintly, so that it does not cover the drawn parts.
    set_display!(sess.view, :capsule, :invisible)
    hl = scene_layer(s, :highlight)
    @test isempty(hl.triangles) && length(hl.hidden.positions) == 3 * ncap && only(hl.hidden.colors)[4] < 0.5
    set_display!(sess.view, :capsule, :opaque)
    ctr, r = selection_bounds(sess)
    @test selection_center(sess) == ctr && sqrt(sum(abs2, ctr)) < 0.1 && r > 0
    select!(sess.view, "group:inner23")
    @test isempty(scene_layer(s, :highlight).triangles) && length(scene_layer(s, :selected_beams).rays.positions) == 16
    # The highlight draws only the selected beams whose 3ω light is drawn.
    names = [b.name for b in sess.beams.beams[]]
    Controllers.show_only_beams!(sess.view, names, names[node_beams(sess.beams, "group:inner30")])
    select!(sess.view, "beams")
    @test length(scene_layer(s, :selected_beams).rays.positions) == 2 * length(node_beams(sess.beams, "group:inner30"))
    Controllers.show_only_beams!(sess.view, names, names)
    @test isempty(sess.view.hidden_beams[]) && length(scene_layer(s, :selected_beams).rays.positions) == 96
    select!(sess.view, "")
    @test selection_bounds(sess) === nothing && isempty(scene_layer(s, :selected_beams).rays)

    # The target sphere bounds the drawn triangles, within the target's bounding radius.
    # The overlay sphere reaches the farthest drawn point: a beam start, at the drawn beam
    # length.
    far() = maximum(p -> sqrt(sum(abs2, p.start)), scene_layer(s, :beams).paths)
    drawn_points(t) = [p for k in eachindex(t.tri_area) if scene_layer(s, :body).drawn[k] != 0
                       for p in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])]
    inside(sphere, pts) = all(p -> sqrt(sum(abs2, p - sphere[1])) <= sphere[2] * (1 + 1e-12), pts)
    b = scene_bounds(s)
    @test inside(b.target, drawn_points(t)) && b.target[2] <= t.scale && b.overlay[1] == Briareus.Vec3(0, 0, 0)
    @test isapprox(b.overlay[2], far(); rtol = 1e-6) && b.overlay[2] > 1.5 * t.scale
    # Hiding parts shrinks the target sphere to the drawn parts: here the capsule.
    set_display!(sess.view, [c.name for c in t.components if c.part !== :capsule], :invisible)
    bc = scene_bounds(s).target
    @test inside(bc, drawn_points(t)) && bc[2] < 0.5 * b.target[2]
    set_display!(sess.view, [c.name for c in t.components if c.part !== :capsule], :opaque)
    @test scene_bounds(s).target == b.target
    sess.view.beam_length[] = 40.0
    @test isapprox(scene_bounds(s).overlay[2], far(); rtol = 1e-6) && far() > 35
    # With no beam drawn, the overlay sphere is the target's bounding sphere. The 1ω light
    # of one beam extends it, and so does a part left out of the calculations.
    sess.view.beams[] = :off
    @test scene_bounds(s).overlay[2] == t.scale
    sess.view.beams[] = :rays
    set_beams_drawn!(sess.view, [sess.beams.beams[][1].name], 1, true)
    uc = maximum(p -> sqrt(sum(abs2, Float64.(p))), scene_layer(s, :unconverted).lines.positions)
    @test uc > far() && isapprox(scene_bounds(s).overlay[2], uc; rtol = 1e-6)
    set_beams_drawn!(sess.view, [sess.beams.beams[][1].name], 1, false)
    sess.view.beam_length[] = 0.0
    sess.view.beams[] = :off
    include_components!(sess, [:hohlraum], false; spawn = false)
    bg = scene_bounds(s)
    @test bg.target[2] <= sess.target.target[].scale * (1 + 1e-12) && sess.target.target[].scale < t.scale &&
          isapprox(bg.overlay[2], t.scale; rtol = 1e-6)
    include_components!(sess, [:hohlraum], true; spawn = false)
    sess.view.beams[] = :rays
    t = sess.target.target[]

    # window outlines and frame triads
    @test isempty(scene_layer(s, :windows).outlines) && isempty(scene_layer(s, :frames).axes)
    add_window!(sess.target)
    @test length(scene_layer(s, :windows).outlines.positions) == 2 * 48 * 2
    @test add_frame!(sess.target; name = :mount, x = 1.0, theta = 90.0)
    select!(sess.view, "frame:mount")
    f = scene_layer(s, :frames)
    @test length(f.axes.positions) == 6 && f.names.texts == ["mount"] && f.names.positions == [(1.0f0, 0.0f0, 0.0f0)]
    @test f.axes.colors[1:2:5] == collect(Controllers.TRIAD_COLORS)
end

@testset "scene layers: the cut as data for a renderer (no window)" begin
    sess = DesignSession(resolution = :coarse)
    t = sess.target.target[]
    v = sess.view
    s = scene_layers(sess)
    body, cut = scene_layer(s, :body), scene_layer(s, :cut)
    # the reference edges of the cut: every drawn triangle clipped exactly, without the
    # layer's screen for triangles that reach a bounding plane
    function clipped_sections()
        r = cut_region(v; scale = t.scale)
        pts = Controllers.ScenePoint[]
        for k in eachindex(t.tri_area)
            body.drawn[k] == 0 && continue
            a, e1, e2 = t.tri_v0[k], t.tri_e1[k], t.tri_e2[k]
            for (p, q) in last(cut_triangle(r, t.components[t.tri_comp[k]].name, a, a + e1, a + e2))
                push!(pts, Controllers._point(p), Controllers._point(q))
            end
        end
        return pts
    end
    # The body contains every drawn triangle whole, and the cut layer describes the region.
    @test length(body.opaque_source) == count(t.tri_opaque)
    @test cut.kind === :sector && cut.region.kind === :sector && cut.width == v.cut_width[]
    @test cut.axis == (0.0, 0.0, 1.0) && cut.from == (1.0, 0.0, 0.0) && cut.toward == (0.0, 1.0, 0.0)
    @test cut.azimuth == v.cut_azimuth[] && cut.range == v.cut_range[]
    @test cut.components == [UInt8(Controllers._in_cut(cut.region, c.name)) for c in t.components]
    @test 0 < count(==(1), cut.components) < length(t.components)
    # the edges of the cut are those of the exactly clipped triangles
    @test !isempty(cut.sections) && cut.sections.positions == clipped_sections()
    # a pick passes through the removed quadrant to the capsule
    o, d = (-20.0, -20.0, 0.0), (1.0, 1.0, 0.0) ./ sqrt(2)
    hit = pick_surface(s, o, d)
    @test t.components[t.tri_comp[hit[2]]].name === :capsule
    # a change of the cut rebuilds the cut layer only
    seen = Any[]
    on_layers(n -> push!(seen, n), s)
    set_cut!(v; width = 180)
    @test seen == [(:cut,)] && layer_revision(s, :body) == 1 && layer_revision(s, :highlight) == 1
    @test scene_layer(s, :cut).width == 180 && scene_layer(s, :cut).sections.positions == clipped_sections()
    # A plane cut sets the normal, offset, and edges.
    empty!(seen)
    set_cut_plane!(v; normal = (1.0, 0.0, 0.0), point = (0.0, 0.0, 0.0), offset = 0.5)
    cut = scene_layer(s, :cut)
    @test all(==((:cut,)), seen) && cut.kind === :plane && cut.normal == (1.0, 0.0, 0.0) && cut.offset == 0.5
    @test !isempty(cut.sections) && cut.sections.positions == clipped_sections()
    @test all(p -> abs(p[1] - 0.5) < 1e-5, cut.sections.positions)
    # the highlight holds whole triangles, each with its target triangle
    select!(v, "part:capsule")
    hl = scene_layer(s, :highlight)
    @test length(hl.source) == length(hl.triangles.positions) ÷ 3 > 0
    @test all(k -> t.components[t.tri_comp[k]].name === :capsule, hl.source)
    # with the cutaway off there is nothing to remove
    v.cutaway[] = false
    @test scene_layer(s, :cut).kind === :none && isempty(scene_layer(s, :cut).sections) &&
          layer_revision(s, :body) == 1
end

@testset "scene layers: picking and the overlays of a consumer (no window)" begin
    sess = DesignSession(resolution = :coarse)
    sess.view.cutaway[] = false
    s = scene_layers(sess)
    t = sess.target.target[]
    name_at(hit) = hit[2] == 0 ? :none : t.components[t.tri_comp[hit[2]]].name
    # a ray toward the axis from outside meets the wall first
    o, d = (20.0, 0.0, 0.0), (-1.0, 0.0, 0.0)
    far = (20.0, 0.0, 50.0)
    τ, tri = pick_surface(s, o, d)
    R = sess.target.parts[][1].values[:radius]
    @test name_at((τ, tri)) === :hohlraum_wall && isapprox(τ, 20 - R; atol = 0.05)
    p = pick_scene(s, o, d)
    @test p.kind === :surface && p.id == "comp:hohlraum_wall" && p.triangle == tri && p.distance == τ
    @test pick_scene(s, far, d).kind === :none && pick_surface(s, far, d) == (Inf, 0) && pick_ghost(sess, o, d) == (Inf, :none)
    @test pick_text(s, p) == "Wall, at " * point_text(Briareus.Vec3(o) + τ * Briareus.Vec3(d)) &&
          pick_text(s, pick_scene(s, far, d)) == ""
    # An invisible wall is passed through. An opaque surface behind a see-through wall is
    # picked, and without one the see-through wall is.
    set_display!(sess.view, :hohlraum_wall, :invisible)
    @test name_at(pick_surface(s, o, d)) === :capsule
    set_display!(sess.view, :hohlraum_wall, :transparent)
    @test name_at(pick_surface(s, o, d)) === :capsule
    set_display!(sess.view, :capsule, :invisible)
    @test name_at(pick_surface(s, o, d)) === :hohlraum_wall
    set_display!(sess.view, :capsule, :opaque)
    set_display!(sess.view, :hohlraum_wall, :opaque)
    # a pick selects its node; a pick of nothing clears the selection unless it adds to it
    select_pick!(sess, pick_scene(s, o, d))
    @test sess.view.selection[] == "comp:hohlraum_wall"
    select_pick!(sess, pick_scene(s, far, d); add = true)
    @test sess.view.selection[] == "comp:hohlraum_wall"
    select_pick!(sess, pick_scene(s, far, d))
    @test sess.view.selection[] == ""

    # A beam is picked by its distance on screen, through the projection of a renderer: an
    # oblique parallel projection along `db`, with the pointer ray 1 mm in front of the beam.
    project(q) = (40 * (q[1] + 0.31 * q[2]), 40 * (q[3] + 0.17 * q[2]))
    db = normalize(Briareus.Vec3(-0.31, 1.0, -0.17))
    i = 5
    path = scene_layer(s, :beams).paths[i]
    on = path.start + 0.1 * (path.aim - path.start)
    ob = on - db
    px = project(on)
    @test pick_beam(s, ob, db, px, project) == i && pick_beam(s, ob, db, (1e5, 1e5), project) === nothing
    # a beam behind the eye, or beyond the first surface, is not picked
    @test pick_beam(s, on + db, db, px, project) === nothing && pick_beam(s, ob, db, px, project; depth = 0.5) === nothing
    pb = pick_scene(s, ob, db; pixel = px, project)
    @test pb.kind === :beam && pb.beam == i && pb.id == picked_beam_id(sess, i)
    bi = sess.beams.beams[][i]
    said = match(r"^(.*), group (.*), port θ ([\d.]+)°, φ ([\d.]+)°$", pick_text(s, pb))
    θ, φ = Briareus.port_angles(bi)
    @test said !== nothing && said[1] == String(bi.name) && said[2] == String(sess.beams.cluster[][i]) &&
          isapprox(parse(Float64, said[3]), θ; atol = 0.01) && isapprox(parse(Float64, said[4]), mod(φ, 360); atol = 0.01)
    select_pick!(sess, pb)
    @test selected_beams(sess) == [i] || sess.view.selection[] == pb.id
    # A beam inside the hohlraum, behind the wall along the pointer ray, is hidden by the
    # wall. The ray runs toward the axis through the beam 0.5 mm before its intercept.
    inside = path.stop - 0.5 * normalize(path.stop - path.start)
    n = normalize(Briareus.Vec3(inside[1], inside[2], 0.0))
    e1 = normalize(cross(n, Briareus.Vec3(0.0, 0.0, 1.0)))
    flat(q) = (40 * dot(q, e1), 40 * q[3])
    ow, pw = inside + 20 * n, flat(inside)
    @test pick_beam(s, ow, -n, pw, flat) !== nothing
    @test pick_scene(s, ow, -n; pixel = pw, project = flat).id == "comp:hohlraum_wall"
    sess.view.beams[] = :off
    @test pick_beam(s, ob, db, px, project) === nothing && pick_scene(s, o, d; pixel = px, project).kind === :surface
    sess.view.beams[] = :rays
    select!(sess.view, "")

    # the view from a diagnostic: the outline of its line of sight and the image
    seen = Any[]
    on_layers(n -> push!(seen, n), s)
    build_scenario!(sess)
    im = show_sight!(s, "nif_sxi_upper")
    l = scene_layer(s, :sight)
    @test im !== nothing && l.image === im && l.id == "nif_sxi_upper" && seen[end] == (:sight,)
    @test length(l.pixels.positions) == 6 * count(!isnan, im.values) && length(l.frame.positions) == 2 * (2 * 48 + 8)
    @test im.field === :radiosity && length(l.values) == count(!isnan, im.values) && isempty(l.pixels.colors)
    # Each pixel is drawn on the surface that its line of sight meets, so the pixels span
    # a depth along the axis of the view and lie within the target.
    depth = [sum(p .* im.line.axis) for p in l.pixels.positions]
    reach = 1.05 * sess.target.target[].scale
    @test maximum(depth) - minimum(depth) > 1 && all(p -> sqrt(sum(abs2, p)) < reach, l.pixels.positions)
    # with the same field on the body, the image takes the body's scale
    set_color!(sess, :radiosity)
    @test scene_layer(s, :sight).image.field === :radiosity && scene_layer(s, :sight).limits == scene_layer(s, :coloring).limits
    set_color!(sess, :component)
    clear_sight!(s)
    @test s.sight[] === nothing && isempty(scene_layer(s, :sight).pixels) && scene_layer(s, :sight).image === nothing
    @test show_sight!(s, "no such diagnostic") === nothing && s.sight[] === nothing

    # a reference design: its parts that differ, where the reference had them
    ref = DesignSession(resolution = :coarse)
    @test edit_part!(sess.target, part_index(sess.target, :capsule), :z, "0.5")
    cmp = BriareusGUI.compare_design(sess, ref)
    show_comparison!(s, cmp)
    rc = only(c for c in ref.target.target[].components if c.part === :capsule)
    @test length(scene_layer(s, :comparison).triangles.positions) == 3 * length(rc.mesh.triangles)
    @test isempty(scene_layer(s, :comparison).arrows) && seen[end] == (:comparison,)
    clear_comparison!(s)
    @test isempty(scene_layer(s, :comparison).triangles)
end

@testset "scene layers: a part excluded from the calculations does not block a pick (no window)" begin
    sess = DesignSession(resolution = :coarse)
    sess.view.cutaway[] = false
    s = scene_layers(sess)
    o, d = (20.0, 0.0, 0.0), (-1.0, 0.0, 0.0)
    # The excluded wall's ghost lies in front of the capsule along the ray, and the click
    # and the readout give the capsule.
    @test set_excluded!(sess.target, :hohlraum_wall, true)
    τg, ghost = pick_ghost(sess, o, d)
    p = pick_scene(s, o, d)
    @test ghost === :hohlraum_wall && p.kind === :surface && p.id == component_id(sess.target, :capsule) && τg < p.distance
    @test pick_text(s, p) == "Capsule, at " * point_text(p.point)
    # Without a drawn surface under the pointer, the excluded wall is picked.
    set_display!(sess.view, :capsule, :invisible)
    g = pick_scene(s, o, d)
    @test g.kind === :ghost && g.id == component_id(sess.target, :hohlraum_wall) && g.distance == τg
    @test pick_text(s, g) == "Wall, excluded from calculations, at " * point_text(g.point)
end
