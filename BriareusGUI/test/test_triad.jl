# This file tests the placement triad's edits. A drag commits the edit of the Move-along
# row (`nudge_part!`) or its rotational counterpart (`turn_part!`), checked against that
# edit and against a `Rotate` placement step. The frontend's tests cover the handles.

using LinearAlgebra: norm

# Parts equal field by field, the fields of the geometry included (a `PartSpec` holds a
# Dict: `==` would compare identities).
_same_parts(a, b) = length(a) == length(b) &&
    all(isequal(getproperty(p, f), getproperty(q, f)) for (p, q) in zip(a, b)
        for f in propertynames(p) if f !== :geometry)

# A design with a tilted disk at x = 3 mm, a plate placed in its frame and four beams
# aimed in the disk's frame.
function _triad_design()
    s = DesignSession(starter = :none, resolution = :coarse)
    ts = s.target
    @assert add_part!(ts, :disk; name = :shield, x = 3.0, theta = 90, phi = 20, r1 = 0.5)
    @assert add_part!(ts, :rectangle; name = :plate, frame = :shield, z = 0.4, theta = 30, r1 = 0.3, r2 = 0.3)
    set_aim_frame!(s, 1:4, :shield; keep = false)
    edit_beam_set!(s.beams, 1:4, :aim_y, "0.2")
    return s
end

@testset "placement triad: edits (no GL)" begin
    a, b = _triad_design(), _triad_design()
    i = part_index(a.target, :shield)
    @test a.target.parts[][i].frame === :tcc
    # an arrow drag of three 0.1 mm steps is the Move-along row's 0.3 mm move, exactly
    Δ = triad_snap(0.287, 0.1)
    @test Δ === 0.3 && triad_snap(0.04, 0.1) === 0.0 && triad_snap(-0.26, 0.05) === -0.25
    @test commit_triad!(a.target, i, (:move, 2), Δ; axes = :placed)
    @test nudge_part!(b.target, i, 0.3; frame = :tcc, axis = :y)
    @test _same_parts(a.target.parts[], b.target.parts[])
    # the beams aimed in the moved frame follow, as the Move-along row's move takes them
    @test a.beams.beams[] == b.beams.beams[] && a.beams.aim_frame[] == b.beams.aim_frame[]
    aims0 = [x.aim for x in _triad_design().beams.beams[][1:4]]
    @test all(isapprox(x.aim, y + Briareus.Vec3(0, 0.3, 0); atol = 1e-12) for (x, y) in zip(a.beams.beams[][1:4], aims0))
    # The preview places the parts and the beams where the edit puts them, within
    # round-off.
    c = _triad_design()
    parts = triad_parts(c.target.parts[], i, (:move, 2), 0.3; axes = :placed)
    @test _same_parts(parts, b.target.parts[])
    pv = triad_preview(c, parts)
    @test sort(unique(x.name for x in pv.components)) == [:plate, :shield]
    @test first.(pv.aims) == 1:4
    @test all(isapprox(aim, b.beams.beams[][k].aim; atol = 1e-12) for (k, aim) in pv.aims)
    byname(t, n) = t.components[findfirst(x -> x.name === n, t.components)]
    moved = Dict(x.name => x for x in pv.components)
    @test all(isapprox(u, v; atol = 1e-12) for n in (:plate, :shield)
              for (u, v) in zip(moved[n].mesh.vertices, byname(b.target.target[], n).mesh.vertices))
    # The same preview as rigid moves: each map takes a component of the design to its
    # place after the edit, and the aims are those of the moved beams in beam order.
    mv = triad_moves(c, parts)
    @test sort(reduce(vcat, [m.components for m in mv.moves])) == [:plate, :shield]
    placed(m, n) = [m.map.R * v + m.map.origin for v in byname(c.target.target[], n).mesh.vertices]
    @test all(isapprox(u, v; atol = 1e-12) for m in mv.moves for n in m.components
              for (u, v) in zip(placed(m, n), byname(b.target.target[], n).mesh.vertices))
    @test all(isapprox(aim, b.beams.beams[][k].aim; atol = 1e-12) for (k, aim) in zip(1:4, mv.aims)) && length(mv.aims) == 4
    @test triad_text((:move, 2), 0.3, :tcc) == "+0.3 mm along y in the chamber frame" &&
          triad_text((:turn, 1), -15.0, :shield) == "-15° about x in the shield frame" &&
          triad_text((:plane, 3), (0.1, -0.2), :tcc) == "+0.1 mm along x and -0.2 mm along y in the chamber frame"
    @test TRIAD_FINE_TURN_STEP == 1.0 && TRIAD_FINE_TURN_STEP < TRIAD_TURN_STEP
    # A zero drag does not make an edit.
    @test commit_triad!(c.target, i, (:turn, 1), 0.0) && _same_parts(c.target.parts[], _triad_design().target.parts[])

    # a ring drag of θ about axis k equals a `Rotate` step about the same chamber axis
    θ, k = 30.0, 1
    d, r = _triad_design(), _triad_design()
    fr = part_frames(d.target)
    e = fr[:tcc].R[:, k]                                       # the parent frame's x
    @test commit_triad!(d.target, i, (:turn, k), θ; axes = :placed)
    ps = copy(r.target.parts[])
    ps[i] = Controllers._with(ps[i]; steps = Briareus.PlacementStep[Briareus.Rotate(fr[:shield].R' * e, θ)])
    @test Controllers._try_build!(r.target; parts = ps)
    Fd, Fr = part_frames(d.target), part_frames(r.target)
    @test all(n -> isapprox(Fd[n].R, Fr[n].R; atol = 1e-12) && isapprox(Fd[n].origin, Fr[n].origin; atol = 1e-12),
              [:shield, :plate])
    @test Fd[:shield].origin == fr[:shield].origin                       # it turns about its origin
    @test d.target.parts[][i].values[:x] == 3.0                          # its center as typed
    @test all(isapprox(u.aim, v.aim; atol = 1e-12) for (u, v) in zip(d.beams.beams[], r.beams.beams[]))
    # the triad's commit is turn_part! itself
    t2 = _triad_design()
    @test turn_part!(t2.target, i, θ; frame = :tcc, axis = :x) && _same_parts(t2.target.parts[], d.target.parts[])
    # a part placed in a tilted frame turns about that frame's axes, through its origin
    j = part_index(d.target, :plate)
    F0 = part_frames(d.target)
    @test commit_triad!(d.target, j, (:turn, 3), -45.0; axes = :placed)
    F1 = part_frames(d.target)
    Q = Briareus.GUIAPI.axis_rotation(F0[:shield].R[:, 3], deg2rad(-45))
    @test isapprox(F1[:plate].R, Q * F0[:plate].R; atol = 1e-12) && isapprox(F1[:plate].origin, F0[:plate].origin; atol = 1e-12)
    @test triad_frame(d.target, j; axes = :placed).R == F1[:shield].R &&
          triad_frame(d.target, j; axes = :placed).origin == F1[:plate].origin

    # one drag, one undo: undo returns the design exactly
    u = _triad_design()
    record!(u)
    parts0, beams0 = u.target.parts[], u.beams.beams[]
    n0 = length(u.history.undo)
    @test commit_triad!(u.target, i, (:turn, 2), 15.0)
    @test record!(u) && length(u.history.undo) == n0 + 1
    @test !record!(u)
    @test undo!(u)
    @test _same_parts(u.target.parts[], parts0) && u.beams.beams[] == beams0

    # The drag of a square is one nudge along the sum of its two components, as the two
    # Move-along moves make it within round-off. Its preview shows the parts of the edit,
    # and one undo reverts it.
    q, w = _triad_design(), _triad_design()
    record!(q)
    n0 = length(q.history.undo)
    pq = triad_parts(q.target.parts[], i, (:plane, 3), (0.3, -0.2); axes = :placed)
    @test commit_triad!(q.target, i, (:plane, 3), (0.3, -0.2); axes = :placed) && _same_parts(q.target.parts[], pq)
    @test nudge_part!(w.target, i, 0.3; frame = :tcc, axis = :x) && nudge_part!(w.target, i, -0.2; frame = :tcc, axis = :y)
    Fq, Fw = part_frames(q.target), part_frames(w.target)
    @test all(n -> isapprox(Fq[n].origin, Fw[n].origin; atol = 1e-12) && Fq[n].R == Fw[n].R, [:shield, :plate])
    @test all(isapprox(u.aim, v.aim; atol = 1e-12) for (u, v) in zip(q.beams.beams[], w.beams.beams[]))
    @test record!(q) && length(q.history.undo) == n0 + 1 && undo!(q) &&
          _same_parts(q.target.parts[], _triad_design().target.parts[])
    @test commit_triad!(q.target, i, (:plane, 1), (0.0, 0.0)) && _same_parts(q.target.parts[], _triad_design().target.parts[])

    # A missing frame is refused, and so is a port frame, whose axis is that of its port.
    @test !turn_part!(u.target, i, 1.0; frame = :nowhere) && occursin("no frame", u.target.error[])
    @test add_port_frame!(u.target, "Q31T", 23.5, 78.75)
    pf = findfirst(is_port_frame, u.target.parts[])
    @test !turn_part!(u.target, pf, 10.0) && occursin("port", u.target.error[])

    # The triad's target is a named part, whatever is selected. The selection only
    # determines which part it can move.
    m, ref = _triad_design(), _triad_design()
    select!(m.view, "")
    at = triad_target(m, :shield)
    @test triad_subject(m) === nothing && at.index == i && at.name === :shield && at.frame == triad_frame(m.target, i)
    @test triad_target(m, :nowhere) === nothing
    select!(m.view, "part:plate")
    @test triad_subject(m) == part_index(m.target, :plate) && triad_target(m, :shield).index == i
    # A move of the named part is the Move-along row's edit, and the status line reports it.
    @test nudge_part!(ref.target, i, 0.3; frame = :tcc, axis = :y)
    @test move_with_triad!(m, :shield, (:move, 2), 0.3; axes = :placed) && _same_parts(m.target.parts[], ref.target.parts[])
    @test m.status[] == "Moved shield by +0.3 mm along y in the chamber frame"
    m.status[] = ""
    @test move_with_triad!(m, :shield, (:plane, 3), (0.0, 0.0)) && m.status[] == "" &&
          _same_parts(m.target.parts[], ref.target.parts[])
    @test !move_with_triad!(m, :nowhere, (:move, 1), 0.1) && m.status[] == "Could not move: no part named nowhere"
    @test add_port_frame!(m.target, "Q31T", 23.5, 78.75)
    @test triad_target(m, m.target.parts[][findfirst(is_port_frame, m.target.parts[])].name) === nothing

    # By default the handles use the part axes. An arrow drag along the tilted shield's z
    # moves it along its normal, and a ring drag about that z leaves the normal unchanged.
    # With `:chamber`, the handles use the chamber axes, which are also the axes of the
    # frame that the shield is placed in.
    p, n = _triad_design(), _triad_design()
    F = part_frames(p.target)[:shield]
    @test triad_frame(p.target, i).R == F.R && triad_frame(p.target, i).origin == F.origin
    @test triad_frame(p.target, i; axes = :chamber).R == part_frames(p.target)[:tcc].R
    @test move_with_triad!(p, :shield, (:move, 3), 0.5)
    G = part_frames(p.target)[:shield]
    @test isapprox(G.origin, F.origin + 0.5 * F.R[:, 3]; atol = 1e-12) && G.R == F.R
    @test p.status[] == "Moved shield by +0.5 mm along z in the shield frame"
    @test commit_triad!(n.target, i, (:turn, 3), 40.0)
    H = part_frames(n.target)[:shield]
    @test isapprox(H.R[:, 3], F.R[:, 3]; atol = 1e-12) && !isapprox(H.R[:, 1], F.R[:, 1]; atol = 1e-6)
    @test isapprox(H.origin, F.origin; atol = 1e-12)
    c1, c2 = _triad_design(), _triad_design()
    @test commit_triad!(c1.target, i, (:move, 1), 0.2; axes = :chamber) &&
          commit_triad!(c2.target, i, (:move, 1), 0.2; axes = :placed) && _same_parts(c1.target.parts[], c2.target.parts[])
    @test_throws ArgumentError triad_parts(c1.target.parts[], i, (:move, 1), 0.1; axes = :nowhere)
end
