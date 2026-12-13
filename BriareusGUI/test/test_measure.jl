# The measurements of the 3D view: the coordinates under the pointer, the distance between
# two selected parts, and the measure tool. The references are closed forms: spheres apart
# and overlapping, a disk above a tube, and tilted axes. The mesh distance itself is
# checked against brute force over every triangle pair in the core tests (test/bvh.jl).

using LinearAlgebra: dot, norm, cross, normalize

# The sag of a part's facets below its exact sphere: the radius minus the least distance
# from the center to a facet's plane.
function _facet_sag(c)
    s, vs = c.surface, c.mesh.vertices
    return s.radius - minimum(abs(dot(vs[i] - s.center, normalize(cross(vs[j] - vs[i], vs[k] - vs[i]))))
                              for (i, j, k) in c.mesh.triangles)
end

_part_comp(sess, name) = only(c for c in sess.target.target[].components if c.part === name)

@testset "measure: picked points lie on the drawn facets (no window)" begin
    @test point_text((1.2044, -0.3104, 3.05)) == "(1.204, −0.310, 3.050) mm"
    @test point_text((-0.0004, 0, 12)) == "(0.000, 0.000, 12.000) mm"
    @test measure_text((0, 0, 0), (1.0, -2.0, 2.0)) == "3.000 mm (Δx 1.000, Δy −2.000, Δz 2.000 mm)"
    sess = DesignSession(resolution = :coarse)
    @test new_target!(sess, :none) && add_part!(sess.target, :sphere; name = :ball, r1 = 1.0)
    s = scene_layers(sess)
    t = sess.target.target[]
    picks = [pick_scene(s, (5.0, 0.1k, 0.07k), (-1.0, 0.0, 0.0)) for k in -6:6]
    @test all(p -> p.kind === :surface && p.point !== nothing, picks)
    # The point lies in the plane of the picked triangle and within its edges.
    function on_facet(p)
        k = p.triangle
        v0, e1, e2 = t.tri_v0[k], t.tri_e1[k], t.tri_e2[k]
        n = normalize(cross(e1, e2))
        x = p.point - v0
        g = [dot(e1, e1) dot(e1, e2); dot(e1, e2) dot(e2, e2)]
        u, v = g \ [dot(x, e1), dot(x, e2)]
        return abs(dot(x, n)) < 1e-12 && min(u, v, 1 - u - v) > -1e-9
    end
    @test all(on_facet, picks)
    # The facets are chords of the exact sphere, so a picked point lies inside it by at
    # most the facet sag, and not on the exact surface.
    sag = _facet_sag(_part_comp(sess, :ball))
    @test all(p -> norm(p.point) <= 1 + 1e-12 && 1 - norm(p.point) <= sag + 1e-12, picks)
    @test count(p -> 1 - norm(p.point) > 1e-6, picks) > 6
    @test pick_text(s, picks[7]) == "ball, at " * point_text(picks[7].point)
end

@testset "measure: the distance between two selected parts (no window)" begin
    P = BriareusGUI
    sess = DesignSession(resolution = :coarse)
    ts = sess.target
    @test new_target!(sess, :none)
    @test add_part!(ts, :sphere; name = :a, r1 = 0.5) && add_part!(ts, :sphere; name = :b, x = 2.0, r1 = 0.3)
    @test add_part!(ts, :sphere; name = :c, x = 0.6, r1 = 0.4)                 # overlaps a
    @test add_part!(ts, :cylinder; name = :tube, x = 6.0, r1 = 0.5, length = 2.0)
    @test add_part!(ts, :disk; name = :lid, x = 6.0, z = 1.5, r1 = 1.0, theta = 180)
    @test add_part!(ts, :cylinder; name = :slant, x = 12.0, r1 = 0.3, length = 1.0, theta = 60, phi = 30)
    layers = scene_layers(sess)
    sh = P.Presenter(sess)
    sh.view = P.ServerView(layers)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh))
    select(a, b) = (cmd(() -> P.br_select("part:$a")); cmd(() -> P.br_select_add("part:$b")))
    section() = Dict(zip(sh.shown["pairLabels"], sh.shown["pairValues"]))
    mm(text) = parse(Float64, chopsuffix(text, " mm"))
    xyz(text) = parse.(Float64, split(replace(chopsuffix(text, " mm"), "(" => "", ")" => "", "−" => "-"), ", "))

    # Two spheres 2 mm apart with radii 0.5 and 0.3: the exact surfaces are 1.2 mm apart, and
    # the inscribed facets are farther apart by at most the two facet sags.
    select(:a, :b)
    g = section()
    sags = _facet_sag(_part_comp(sess, :a)) + _facet_sag(_part_comp(sess, :b))
    d = mm(g["Minimum distance"])
    @test 1.2 - 1e-4 <= d <= 1.2 + sags + 1e-4 && !sh.shown["pairPending"]
    @test sh.shown["pairLabels"] == ["Minimum distance", "Nearest point on a", "Nearest point on b", "Distance between box centers"]
    @test isapprox(xyz(g["Nearest point on a"]), [0.5, 0, 0]; atol = 0.05) &&
          isapprox(xyz(g["Nearest point on b"]), [1.7, 0, 0]; atol = 0.05)
    @test isapprox(mm(g["Distance between box centers"]), 2.0; atol = 1e-3)
    # the 3D view draws the nearest points and labels the distance at the segment's midpoint
    l = scene_layer(layers, :measure)
    r = part_distance(sess, :a, :b)
    @test l.pair.positions == [P.Controllers._point(r.a), P.Controllers._point(r.b)] && length(l.pair_points.positions) == 2
    @test l.labels.texts == [P.Controllers._coordinate_text(r.distance) * " mm"] &&
          l.labels.positions == [P.Controllers._point((r.a + r.b) / 2)] && isempty(l.segment)
    # in the other order, the nearest points swap
    @test part_distance(sess, :b, :a) == (; distance = r.distance, a = r.b, b = r.a)

    # Overlapping spheres touch or intersect.
    select(:a, :c)
    @test section()["Minimum distance"] == "0 mm, the parts touch or intersect" && haskey(section(), "Contact point")
    l = scene_layer(layers, :measure)
    @test l.labels.texts == ["0 mm, the parts touch or intersect"] && isempty(l.pair) && length(l.pair_points.positions) == 1

    # A disk facing down at 1.5 mm above a tube that ends at 1 mm: 0.5 mm apart, with
    # parallel axes. The rim and the disk are exact on the mesh.
    select(:tube, :lid)
    g = section()
    @test isapprox(mm(g["Minimum distance"]), 0.5; atol = 1e-9) && g["Angle between axes"] == "0°"
    @test isapprox(part_distance(sess, :tube, :lid).distance, 0.5; rtol = 1e-12)
    # A tube tilted 60° from the z axis against one along z.
    select(:tube, :slant)
    @test section()["Angle between axes"] == "60°"
    # A sphere has no axis, and one selected part has no section.
    select(:a, :tube)
    @test !haskey(section(), "Angle between axes")
    cmd(() -> P.br_select("part:a"))
    @test isempty(sh.shown["pairLabels"]) && isempty(scene_layer(layers, :measure).labels)

    # Parts larger than the limit are measured on request.
    limit = PAIR_AUTO_TRIANGLES[]
    try
        PAIR_AUTO_TRIANGLES[] = 10
        select(:b, :lid)
        @test sh.shown["pairPending"] && section()["Minimum distance"] == "" && isempty(scene_layer(layers, :measure).pair)
        cmd(() -> P.br_measure_parts())
        @test !sh.shown["pairPending"] && mm(section()["Minimum distance"]) > 0 &&
              length(scene_layer(layers, :measure).pair.positions) == 2
    finally
        PAIR_AUTO_TRIANGLES[] = limit
    end
end

@testset "measure: the measure tool as a scene layer (no window)" begin
    sess = DesignSession(resolution = :coarse)            # a hohlraum with a capsule, and NIF quads
    sess.view.cutaway[] = false
    s = scene_layers(sess)
    a = MeasurePoint(Briareus.Vec3(0, 0, 0), "TCC", true)
    b = MeasurePoint(Briareus.Vec3(1.0, -2.0, 2.0), "Wall", false)
    l() = scene_layer(s, :measure)
    # An inactive tool places no point.
    @test !measuring(s) && !l().active && measure_click!(s, a) == "" && measure_move!(s, b) == "" && isempty(l().points)
    set_measuring!(s, true)
    @test measuring(s) && l().active
    # The first click sets the start, and the second point follows the pointer.
    @test measure_click!(s, a) == "Measuring from TCC at (0.000, 0.000, 0.000) mm; click the second point"
    @test measure_move!(s, b) == "Distance from TCC to a point on Wall: 3.000 mm (Δx 1.000, Δy −2.000, Δz 2.000 mm)"
    @test l().segment.positions == [(0f0, 0f0, 0f0), (1f0, -2f0, 2f0)] && length(l().points.positions) == 2
    @test l().labels.texts == ["3.000 mm (Δx 1.000, Δy −2.000, Δz 2.000 mm)"] && l().labels.positions == [(0.5f0, -1f0, 1f0)]
    # The second click fixes the measurement, which a later pointer leaves in place.
    @test measure_click!(s, b) == "Distance from TCC to a point on Wall: 3.000 mm (Δx 1.000, Δy −2.000, Δz 2.000 mm)"
    c = MeasurePoint(Briareus.Vec3(0.5, 0.5, 0.5), "Capsule", false)
    @test measure_move!(s, c) == "Capsule, at (0.500, 0.500, 0.500) mm"
    @test l().segment.positions == [(0f0, 0f0, 0f0), (1f0, -2f0, 2f0)] && length(l().points.positions) == 3
    # A click on nothing changes nothing, and a third click starts a new measurement.
    @test measure_click!(s, nothing) == "" && length(l().segment.positions) == 2
    @test startswith(measure_click!(s, c), "Measuring from a point on Capsule") && isempty(l().segment) && isempty(l().labels)
    # Ending the tool clears the measurement.
    set_measuring!(s, false)
    @test !l().active && isempty(l().segment) && isempty(l().points) && isempty(l().labels)

    # Snapping, through an orthographic projection along +y: x to the right and z up, 20 px per mm.
    set_measuring!(s, true)
    project(q) = (200 + 20 * q[1], 200 - 20 * q[3])
    o, d = (0.05, -40.0, -0.05), (0.0, 1.0, 0.0)
    p = measure_point(s, o, d; pixel = (201.0, 201.0), project)
    @test p.snapped && p.feature == "TCC" && p.position == Briareus.Vec3(0, 0, 0)
    # The modifier key turns snapping off: the point is the surface under the pointer.
    q = measure_point(s, o, d; pixel = (201.0, 201.0), project, snap = false)
    t = sess.target.target[]
    τ, _ = pick_surface(s, o, d)
    @test !q.snapped && q.position ≈ Briareus.Vec3(o) + τ * Briareus.Vec3(d) && q.feature == "Wall"
    # the aim point farthest on the screen from the other features
    snaps = snap_points(s)
    apart(x) = minimum(hypot((project(y.position) .- project(x.position))...) for y in snaps if y !== x)
    aims = filter(x -> startswith(x.feature, "the aim point of "), snaps)
    aim = aims[argmax(apart.(aims))]
    @test apart(aim) > 8
    near = project(aim.position) .+ (3.0, -2.0)
    p = measure_point(s, (aim.position[1], -40.0, aim.position[3]), d; pixel = near, project)
    @test p === aim && measure_move!(s, p) == "Snapped to " * aim.feature * ", at " * point_text(aim.position)
    # Beyond the snap distance, the pointer is not snapped.
    far = project(aim.position) .+ (SNAP_PIXELS + 1, 0.0)
    @test measure_point(s, (aim.position[1], -40.0, aim.position[3]), d; pixel = far, project) !== aim
    # Every beam's aim point is a feature once, and a new design clears the measurement.
    @test count(x -> startswith(x.feature, "the aim point of "), snaps) == length(unique(x.aim for x in scene_layer(s, :beams).paths))
    measure_click!(s, p)
    @test new_target!(sess, :none) && measuring(s) && isempty(l().points)
end

@testset "measure: a measurement is neither an undo step nor saved (no window)" begin
    P = BriareusGUI
    sess = DesignSession(resolution = :coarse)
    sess.view.cutaway[] = false
    layers = scene_layers(sess)
    sh = P.Presenter(sess)
    view = P.ServerView(layers)
    sh.view = view
    reset_history!(sess)
    dir = mktempdir()
    save_session(joinpath(dir, "before.briar.toml"), sess)
    state = session_state(sess)
    request(call, args...) = P.handle_request(sh, view, Dict("call" => call, "args" => collect(Any, args)))
    # The measure method does nothing while the tool is off.
    matrix = zeros(16)
    matrix[1] = matrix[10] = 1 / 20                  # x to the right and z up, over a 40 mm wide view
    matrix[16] = 1
    at(pixel; more...) = Dict{String,Any}("pixel" => pixel, "matrix" => matrix, "viewport" => [400, 400], (String(k) => v for (k, v) in more)...)
    @test request("measure", [0.05, -40, -0.05], [0, 1, 0], at([201, 201])) == Dict("text" => "", "point" => nothing)
    @test request("br_measure", true) === nothing
    P.tick!(sh)
    @test sh.shown["measuring"] && startswith(sh.shown["status"], "Measure distance: click two points")
    # The first click snaps to TCC, and the second, without snapping, lies on the wall.
    start = request("measure", [0.05, -40, -0.05], [0, 1, 0], at([201, 201]; click = true))
    @test start["point"] == [0.0, 0.0, 0.0] && startswith(start["text"], "Measuring from TCC")
    hover = request("measure", [1.0, -40, 0.5], [0, 1, 0], at([220, 190]; snap = false))
    @test startswith(hover["text"], "Distance from TCC to a point on Wall: ")
    second = request("measure", [1.0, -40, 0.5], [0, 1, 0], at([220, 190]; click = true, snap = false))
    w = second["point"]
    @test second["text"] == "Distance from TCC to a point on Wall: " * measure_text((0, 0, 0), w) && w[2] < 0
    P.tick!(sh)
    @test sh.shown["status"] == second["text"] && scene_layer(layers, :measure).labels.texts == [measure_text((0, 0, 0), w)]
    # The design and its history are unchanged: no undo step, and the saved session is the same.
    @test !record!(sess) && !can_undo(sess) && !sh.shown["canUndo"] && isequal(session_state(sess), state)
    save_session(joinpath(dir, "after.briar.toml"), sess)
    @test read(joinpath(dir, "after.briar.toml"), String) == read(joinpath(dir, "before.briar.toml"), String)
    @test request("br_measure", false) === nothing
    P.tick!(sh)
    @test !sh.shown["measuring"] && isempty(scene_layer(layers, :measure).segment) && !can_undo(sess)
end
