# A CAD workspace whose cavities lie away from TCC, prepared and driven as a user would.
# One CAD object contains two halfraum shells and the package between them, the workspace
# gives its drive beams no power, and the beams aim in cylindrical coordinates and in
# component and port frames. The checks are on outcomes: where the beams go, which beams
# fire, and each halfraum's wall temperature against an energy balance.

isdefined(@__MODULE__, :synthetic_workspace) || include(joinpath(pkgdir(Briareus), "test", "vrw_fixture.jl"))

@testset "CAD workspace away from TCC: import, split, walls, drive (no GL)" begin
    V = Briareus.Vec3
    # Geometry (mm): the halfraums share the axis through (x, y) = (-3, 2), so TCC lies
    # outside both. Each shell has inner radius 2, a 3 mm long wall from its open end at
    # |z| = 0.5, and a 0.2 mm end wall with an entrance hole of radius 1.2. The package is a
    # solid disk between the open ends, with a 0.05 mm gap to each.
    ri, ro, rl, z0, z1, th, h = 2.0, 2.2, 1.2, 0.5, 3.5, 0.2, 0.45
    ax = V(-3.0, 2.0, 0.0)
    shell(down) = halfraum_shell(; ri, ro, rl, z0, z1, t = th, x = ax[1], y = ax[2], down)
    pkg = merge_meshes(cylinder_mesh(2.2, -h, h; nz = 2, nphi = 24, inward = false),
                       disk_mesh(2.2, h; nr = 2, nphi = 24, up = true), disk_mesh(2.2, -h; nr = 2, nphi = 24, up = false))
    pkg = Mesh([v + ax for v in pkg.vertices], pkg.triangles, pkg.patches)
    obj = cad_object("Assembly", merge_meshes(shell(false), pkg, shell(true)))
    # The aim points are the entrance-hole centers (cm in the file). U1 aims in cylindrical
    # coordinates (φ in radians), L1 in the object's frame (centered on the assembly), and L2
    # in the frame of port 90-78, whose axes are the spherical basis (θ̂, φ̂, r̂) at the port.
    up, lo = (ax + V(0, 0, z1 + th)) / 10, (ax - V(0, 0, z1 + th)) / 10
    r̂, θ̂, φ̂ = V(cosd(78), sind(78), 0), V(0, 0, -1), V(-sind(78), cosd(78), 0)
    beam(name, cl, θ, φ, aim; geometry = 0, ref = "Target Chamber", power = 0.0, red = true) =
        (; name, cluster = cl, theta = θ, phi = φ, aim = Tuple(aim), geometry, ref, power, red)
    beams = [beam("U1", "Upper", 45, 0, (hypot(up[1], up[2]), up[3], atan(up[2], up[1])); geometry = 1),
             beam("U2", "Upper", 45, 90, up), beam("U3", "Upper", 50, 180, up), beam("U4", "Upper", 50, 270, up),
             beam("L1", "Lower", 135, 45, (0.0, 0.0, lo[3]); ref = "Assembly"),
             beam("L2", "Lower", 135, 135, (dot(θ̂, lo), dot(φ̂, lo), dot(r̂, lo)); ref = "P  90 -  78"),
             beam("L3", "Lower", 130, 225, lo), beam("L4", "Lower", 130, 315, lo),
             # a beam that VisRad fires at a point far from the target
             beam("S1", "Stray", 90, 0, (2.0, 2.0, 2.0); power = 0.5, red = false)]
    path = joinpath(mktempdir(), "offset.vrw")
    write(path, synthetic_workspace(; meshes = [obj], beams, defaults = false))

    sess = DesignSession(starter = :none, resolution = :coarse)
    ts, bt, dr = sess.target, sess.beams, sess.drive
    import_visrad_workspace!(sess, path; spawn = false)
    names = [b.name for b in bt.beams[]]
    U, L, S = [findall(startswith(c), names) for c in ("U", "L", "S")]
    # Every drive beam aims at its entrance hole, whatever the frame of its aim point. The
    # status names the stray beam and counts the drive beams, which VisRad does not fire
    # and the import disables.
    @test all(i -> norm(bt.beams[][i].aim - 10up) < 1e-9, U) && all(i -> norm(bt.beams[][i].aim - 10lo) < 1e-9, L)
    @test bt.enabled[] == [n == "S1" for n in names]
    @test occursin("1 firing beam intersects no part: S1.", sess.status[])
    @test occursin("8 beams without VisRad power are disabled.", sess.status[])
    # TCC lies in open space, so the drive runs on the whole target.
    @test !dr.cavity[] && occursin("open space", sess.status[])
    # The drive beams keep their red cones, at the workspace's 1ω fraction of 1/18.
    @test all(i -> bt.unconverted[][i] == (true, false), [U; L]) && bt.unconverted[][only(S)] == (false, false)
    @test dr.unconverted_ratio[][1] ≈ 1 / 18

    # The CAD object contains three bodies: the guided preparation splits it into parts.
    row = only(cad_prep_rows(ts))
    @test row.source === :visrad && row.pieces == 3
    @test split_cad_part!(ts, row.index)
    t = ts.target[]
    zmean(n) = (es = [e for e in 1:nelements(t) if t.components[t.elem_comp[e]].part === n];
                sum(t.elem_centroid[e][3] for e in es) / length(es))
    pieces = [r.name for r in cad_prep_rows(ts)]
    @test length(pieces) == 3 && all(r -> r.pieces == 1, cad_prep_rows(ts))
    upper, lower = argmax(zmean, pieces), argmin(zmean, pieces)
    @test !split_cad_part!(ts, part_index(ts, upper)) && occursin("already a single piece", ts.error[])
    # Each halfraum alone encloses about 0.69 of the rays from its center, and with the
    # package it encloses 0.9. The suggestion finds both cavities, and assigning it makes
    # the shells and the package walls. Setting the beams' power enables them.
    sug = suggest_cad_roles(sess)
    @test all(r -> r.role === :wall, sug.rows)
    apply_cad_roles!(sess, sug.rows)
    package = only(setdiff(pieces, (upper, lower)))
    @test edit_beam_set!(bt, U, :power, "1.5") && edit_beam_set!(bt, L, :power, "2")
    @test all(bt.enabled[]) && [b.power for b in bt.beams[]] == [fill(1.5, 4); fill(2.0, 4); 0.5]

    sess.spawn[] = false
    build_scenario!(sess)
    res = dr.result[]
    s = dr.scenario[]
    tg = s.target
    # Each halfraum is a cavity named after its shell, and the package, whose center lies
    # in its material, bounds both. A cavity's walls are the faces that see the shell's
    # center. On the shell, these are the inner wall and the inside of the end wall with
    # the bore of its entrance hole. On the package, this is the face toward the halfraum,
    # up to its rim elements under the gap. The outer faces of the closed solids are
    # excluded, and so is the rim of the shell's open end, which faces the package.
    @test Set(r.name for r in res.cavities) == Set((upper, lower))
    cavs = Dict(Controllers._drive_cavities(s, cavity_walls(ts), Controllers._cad_walls(ts)))
    part(e) = tg.components[tg.elem_comp[e]].part
    for (n, z) in ((upper, 1), (lower, -1))
        es = cavs[n]
        radius(e) = (x = tg.elem_centroid[e] - ax; hypot(x[1], x[2]))
        outer(e) = radius(e) > ro - 1e-3 && abs(tg.elem_normal[e][3]) < 1e-6 || abs(tg.elem_centroid[e][3]) > z1 + th - 1e-3
        @test all(e -> part(e) === n && !outer(e) || part(e) === package && z * tg.elem_normal[e][3] > 0.99, es)
        A, Ap = sum(tg.elem_area[es]), sum(tg.elem_area[e] for e in es if part(e) === package)
        @test abs(A - Ap - (2π * ri * (z1 - z0) + π * (ri^2 - rl^2) + 2π * rl * th)) < 0.03 * A
        @test 0.97 * π * ri^2 < Ap < 1.03 * π * 2.2^2
    end
    # The independent check is an energy balance with a uniform flux H in each halfraum:
    # the x-ray source of its elements equals the absorbed flux (1 − albedo) H on its walls
    # and package face, plus H on the entrance hole and the gap to the package (the walls'
    # albedo, 0.7, is the workspace value).
    sol = res.solution
    for (n, z) in ((upper, 1), (lower, -1))
        c = ax + V(0, 0, z * (z0 + z1) / 2)
        inside(e) = (x = tg.elem_centroid[e] - ax; hypot(x[1], x[2]) <= ri + 1e-6 && z * x[3] > 0 &&
                     dot(tg.elem_normal[e], c - tg.elem_centroid[e]) > 0)
        src = sum(sol.source[e] * tg.elem_area[e] for e in 1:nelements(tg) if inside(e))
        walls = 2π * ri * (z1 - z0) + π * (ri^2 - rl^2) + π * ri^2
        H = src / ((1 - 0.7) * walls + π * rl^2 + 2π * ri * (z0 - h))
        row = only(r for r in res.cavities if r.name === n)
        @test abs(row.flux / H - 1) < 0.1
    end
    # The lower halfraum receives 8 TW to the upper's 6 TW, so its walls are hotter.
    @test only(r.Tr for r in res.cavities if r.name === lower) > only(r.Tr for r in res.cavities if r.name === upper)
    # The drive beams carry 1ω light at 1/18 of their 3ω power. (The 1ω footprints are
    # those of NIF beams, which these beams are not, so the drive deposits none.)
    @test Controllers.unconverted_ratios(sess).omega1 ≈ [fill(1 / 18, 8); 0]
    # The Drive panel shows the cavity chosen.
    @test set_drive_cavity!(sess, upper) && drive_cavity(sess) === upper

    # A history with a constant albedo scales the drive by the pulse shape at each step,
    # in each cavity.
    use_pulse_shape!(sess; step = 3.0)
    start_history!(sess)
    hist = sess.time.history[]
    shape = sess.time.pulses[].shape
    @test Set(c.name for c in hist.cavities) == Set((upper, lower))
    for c in hist.cavities
        flux = only(r.flux for r in res.cavities if r.name === c.name)
        @test c.Tr ≈ [radiation_temperature(shape(τ) * flux) for τ in hist.time] rtol = 1e-4
    end

    # The package separates the halfraums, so without the lower beams the lower cavity
    # receives no flux, and the drive notes name it.
    set_set_enabled!(bt, L, false)
    @test only(r.flux for r in dr.result[].cavities if r.name === lower) == 0
    @test [n.short for n in drive_notes(dr.result[]) if occursin("cavity", n.short)] == ["no flux in the cavity of $lower"]
end

@testset "CAD import: drive cavity at TCC only where the firing beams reach it" begin
    # A hohlraum of two CAD halves encloses TCC (a 0.1 mm gap between the halves and two
    # entrance holes of radius 0.5 mm), and a halfraum with an open lower end stands
    # beside it on the axis x = 5 mm. The firing beams enter one entrance hole or the other.
    half(down; x = 0.0, rl = 0.5) = halfraum_shell(; ri = 1.0, ro = 1.2, rl, z0 = 0.05, z1 = 1.5, t = 0.2, x, down)
    objects = [cad_object("Upper", half(true)), cad_object("Lower", half(false)),
               cad_object("Side", half(true; x = 5.0, rl = 0.6))]
    beam(name, θ, φ, aim) = (; name, cluster = "Drive", theta = θ, phi = φ, aim, geometry = 0,
                              ref = "Target Chamber", power = 1.0, red = false)
    function imported(aim)
        path = joinpath(mktempdir(), "tcc.vrw")              # the assembly cannot be named tcc
        beams = [beam("B$i", θ, φ, aim) for (i, (θ, φ)) in enumerate(((30, 0), (40, 60), (40, -60)))]
        write(path, synthetic_workspace(; meshes = objects, beams, defaults = false))
        sess = DesignSession(starter = :none, resolution = :coarse)
        import_visrad_workspace!(sess, path; spawn = false)
        return sess
    end
    # beams into the upper entrance hole of the hohlraum at TCC: the drive uses its cavity
    s = imported((0.0, 0.0, 0.17))
    @test s.drive.cavity[] && !occursin("cavity around target chamber center", s.status[])
    # The cavity contains both halves. Fitted apertures close the two entrance holes and
    # the gap between the halves, and none closes the open end of a half.
    use_pulse_shape!(s; step = 3.0)
    start_history!(s)
    t = s.drive.scenario[].target
    aps = [c.name for c in t.components if c.kind === :aperture]
    height(n) = (es = elements(t, n); sum(t.elem_centroid[e][3] * t.elem_area[e] for e in es) / sum(t.elem_area[es]))
    @test sort([round(height(n); digits = 2) for n in aps]) == [-1.7, 0.0, 1.7]
    walls = [e for (ci, c) in enumerate(t.components) if c.kind === :surface for e in t.comp_elems[ci]]
    @test sum(t.elem_area[e] for e in walls if t.elem_centroid[e][3] > 0) ≈
          sum(t.elem_area[e] for e in walls if t.elem_centroid[e][3] < 0) rtol = 1e-2
    # Dante 1 is defined through the lower entrance hole of a hohlraum part, which a CAD
    # cavity lacks. The history records it through the fitted aperture on that hole, and
    # the note reports the aperture. The brightness temperature of the wall seen through
    # the hole lies near the mean wall temperature.
    h = s.time.history[]
    d = only(h.diagnostics)
    low = only(n for n in aps if height(n) < -1)
    @test d.id == "nif_dante1" && all(isfinite, d.Tr) && all(>(0), d.intensity)
    @test d.note == "Tr uses the area of aperture $low (0.785 mm² at x 0.00, y 0.00, z -1.70 mm), because the target has no leh_bottom."
    @test all(k -> 0.9 < d.Tr[k] / h.Tr[k] < 1.1, eachindex(h.Tr))
    @test Controllers._diagnostic_notes(s) == ["NIF Dante 1: " * d.note] && isempty(time_chart(s, :diagnostics).empty)
    # The image of the view is drawn on the surfaces that the diagnostic observes through
    # the hole, which are the bore of the hole (radius 0.5 mm) and the wall beyond it. No
    # pixel lies in the plane through TCC across the open cavity. The image covers the
    # region with values, which is far narrower than the 60 mm field.
    layers = scene_layers(s)
    im = show_sight!(layers, "nif_dante1")
    px = scene_layer(layers, :sight).pixels.positions
    @test im.field === :radiosity && length(px) == 6 * count(!isnan, im.values) > 0
    @test all(p -> abs(p[3]) < 1.8 && 0.45 < hypot(p[1], p[2]) < 1.25, px)
    @test im.camera.width < 4 && count(!isnan, im.values) > 0.05 * length(im.values)
    # beams into the side halfraum: no firing beam reaches the cavity at TCC
    s = imported((0.5, 0.0, 0.17))
    @test !s.drive.cavity[] &&
          occursin("No firing beam reaches the cavity around target chamber center, so the drive uses the whole target.", s.status[])
end

@testset "CAD import: a capsule tent is a translucent film" begin
    # A hohlraum of two CAD halves contains a capsule and a tent around it. The tent is a
    # closed shell 10 µm thick, as a CAD file models a film, and VisRad includes it in its
    # calculations.
    half(down) = halfraum_shell(; ri = 1.0, ro = 1.2, rl = 0.5, z0 = 0.05, z1 = 1.5, t = 0.2, down)
    tent = merge_meshes(sphere_mesh(0.5; ntheta = 12, nphi = 24), sphere_mesh(0.49; ntheta = 12, nphi = 24, outward = false))
    objects = [cad_object("Upper", half(false)), cad_object("Lower", half(true)),
               cad_object("Capsule", sphere_mesh(0.3; ntheta = 12, nphi = 24)), cad_object("Tent", tent)]
    beams = [(; name = "B$i", cluster = "Drive", theta = θ, phi = φ, aim = (0.0, 0.0, 0.17), geometry = 0,
              ref = "Target Chamber", power = 1.0, red = false) for (i, (θ, φ)) in enumerate(((30, 0), (40, 60), (40, -60)))]
    path = joinpath(mktempdir(), "film.vrw")
    write(path, synthetic_workspace(; meshes = objects, beams, defaults = false))
    s = DesignSession(starter = :none, resolution = :coarse)
    import_visrad_workspace!(s, path; spawn = false)
    ts, dr = s.target, s.drive
    # The import marks the tent, and only the tent, as a film. The tent remains in the
    # target, in neither the drive nor the checks, and the beams pass through it.
    @test dr.films[] == Set([:Tent]) && dr.cavity[] && isempty(ts.excluded[]) && isempty(dr.omitted[])
    @test endswith(s.status[], "Translucent film, excluded from drive and checks: Tent.")
    @test !part_in_drive(s, :Tent) && !part_in_checks(s, :Tent) && s.review.transparent[] == [:Tent]
    @test all(n -> part_in_drive(s, n) && part_in_checks(s, n), (:Upper, :Lower, :Capsule))
    details = Dict(r.label => r.detail for r in Controllers._tree_rows(s, Controllers._AllExpanded()))
    @test details["Tent"] == "translucent film" && details["Capsule"] == ""
    # The drive has the capsule and no tent, before any search for a film at the build.
    build_scenario!(s)
    names = component_names(dr.scenario[].target)
    @test :Capsule in names && !(:Tent in names) && dr.films[] == Set([:Tent]) && !drive_stale(s)
    # Including the tent in the drive removes the film setting, and the drive is stale.
    @test set_part_included!(s, [:Tent], :drive, true) && isempty(dr.films[]) && part_in_drive(s, :Tent) && drive_stale(s)
    # Excluding a film from the checks changes nothing. A film that is included in the
    # checks is a film no longer, and it is then in the checks only.
    set_cavity!(dr, true; films = [:Tent])
    @test set_part_included!(s, [:Tent], :checks, false) && dr.films[] == Set([:Tent]) && isempty(ts.excluded[])
    @test set_part_included!(s, [:Tent], :checks, true) && isempty(dr.films[]) && dr.omitted[] == Set([:Tent])
    @test !part_in_drive(s, :Tent) && part_in_checks(s, :Tent) && isempty(s.review.transparent[])
end
