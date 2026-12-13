# This file tests the clearance check's treatment of target openings, entrance-hole
# edges, and transparent parts on a wall split by a slot, with a beam aimed into the
# slot and a plate behind it.

@testset "clearance: narrow target openings, entrance-hole edges, and transparent parts" begin
    a = 0.3
    spot = SuperGaussianSpot(a; order = 4.0)
    b = Beam("b"; theta = 0, phi = 0, power = 1.0, spot, fnumber = 8.0)   # along −z to TCC
    plate(n, w, h, x, y, z) = Component(n, translate(rectangle_mesh(w, h; nu = 8, nv = 8), (x, y, z)), gold();
                                        two_sided = true)
    # A wall at z = 0 in two halves with a slot of width `w` along y at x = 0, a floor that
    # intercepts the light through the slot, a box under the slot, and a shield upstream
    # that clips the beam's edge.
    walls(w) = [plate(:left, 3.0, 6.0, -1.5 - w / 2, 0.0, 0.0), plate(:right, 3.0, 6.0, 1.5 + w / 2, 0.0, 0.0)]
    floor = plate(:floor, 8.0, 8.0, 0.0, 0.0, -3.0)
    box = plate(:box, 0.4, 0.4, 0.0, 0.0, -0.3)
    shield = plate(:shield, 0.4, 0.4, 0.38, 0.0, 1.0)
    nominal = (; wings = SpotWing[], pointing = 0.0, target_offset = 0.0, focus = 0.0)
    targets = (:left, :right, :floor)
    row(r, n) = only(x for x in r.rows if x.component === n)

    # A 50 µm slot is an assembly gap. The default gap of 0.1 mm closes it: the axis ends
    # at the slot, and no ray reaches the box. With the closure off, the core light
    # through the slot fails the box.
    narrow = Target([walls(0.05); floor; box])
    shut = clearance(narrow, [b]; targets, nominal...)
    open = clearance(narrow, [b]; targets, gap = 0, nominal...)
    @test shut.gap == 0.1 && open.gap == 0.0
    @test row(shut, :box).status === :pass && row(shut, :box).power == 0
    @test row(open, :box).status === :fail && row(open, :box).intercepted > 1e-3

    # A 0.5 mm slot is an opening, so the box fails with the default gap. The fraction on
    # the box matches the quadrature of the best-focus profile over the box, since the
    # slot is wider than the box and the f/8 cone spreads the light by 19 µm at the box.
    wide = clearance(Target([walls(0.5); floor; box]), [b]; targets, nominal...)
    I(x, y) = exp(-((x^2 + y^2) / a^2)^2)
    q = range(-3a, 3a; length = 1201)
    dq = step(q)
    total = sum(I(x, y) for x in q, y in q) * dq^2
    inbox = sum(I(x, y) for x in q, y in q if abs(x) <= 0.2 && abs(y) <= 0.2) * dq^2
    @test row(wide, :box).status === :fail
    @test isapprox(row(wide, :box).intercepted, inbox / total; rtol = 0.03)

    # The shield upstream clips the beam whatever the gap, and it fails. Listed as an
    # entrance-hole edge it is at most a review item. Listed as transparent it is removed.
    t = Target([walls(0.05); floor; box; shield])
    r = clearance(t, [b]; targets, nominal...)
    @test row(r, :shield).status === :fail && row(r, :shield).intercepted > 1e-3
    e = clearance(t, [b]; targets, leh = (:shield,), nominal...)
    @test row(e, :shield).status === :review && e.leh == [:shield] &&
          row(e, :shield).intercepted == row(r, :shield).intercepted
    @test row(e, :box).status === row(r, :box).status === :pass
    c = clearance(t, [b]; targets, transparent = (:shield,), nominal...)
    @test c.transparent == [:shield] && all(x -> x.component !== :shield, c.rows) && row(c, :box).status === :pass
    @test_throws ArgumentError clearance(t, [b]; targets, transparent = (:shield,),
                                         op = DepositionOperator(t, [b]))
    @test_throws ArgumentError clearance(t, [b]; targets, gap = -0.1)

    # On a target without openings, the closure leaves the full check unchanged (default
    # error set and wings).
    solid = Target([plate(:wall, 6.0, 6.0, 0.0, 0.0, 0.0), shield])
    g1 = clearance(solid, [b]; targets = (:wall,))
    g0 = clearance(solid, [b]; targets = (:wall,), gap = 0)
    key(r) = [(x.clearance, x.intercepted, x.peak_intensity) for x in r.rows]
    @test all(isapprox.(collect.(key(g1)), collect.(key(g0)); rtol = 1e-12)) &&
          [x.status for x in g1.rows] == [x.status for x in g0.rows]

    # A hole through a thick wall exposes the hardware behind it only to a beam whose rays
    # pass through the hole. The wall is two layers 0.3 mm apart, each with a 0.3 mm slot,
    # and a box lies 0.05 mm under the lower slot. A ray at angle θ to the wall normal
    # moves 0.3 tan θ sideways between the layers. At θ = 60° every ray of the f/8 cone
    # moves at least 0.3 tan(56.4°) = 0.45 mm, more than the slot width, so no light
    # reaches the box, although the box lies inside the beam envelope and the transverse
    # line to it from the beam axis passes through the lower slot. At θ = 0° and θ = 20°
    # the rays pass through both slots and the box fails.
    lower = [plate(:left2, 3.0, 6.0, -1.65, 0.0, -0.3), plate(:right2, 3.0, 6.0, 1.65, 0.0, -0.3)]
    thick = Target([walls(0.3); lower; floor; plate(:box, 0.2, 0.2, 0.0, 0.0, -0.35)])
    layers = (:left, :right, :left2, :right2, :floor)
    hole(θ; kw...) = row(clearance(thick, [Beam("b"; theta = θ, phi = 0, power = 1.0, spot, fnumber = 8.0)];
                                   targets = layers, kw...), :box)
    @test hole(60.0; nominal...).status === :pass && hole(60.0; nominal...).clearance == Inf
    @test hole(60.0).status === :pass && hole(60.0).clearance == Inf      # default error set and wings
    @test hole(0.0; nominal...).status === :fail && hole(20.0; nominal...).status === :fail
    # The same box fails the TaLIS 3ω clearance only where light reaches it.
    c3(θ) = [x.status for x in talis_check(thick, [Beam("b"; theta = θ, phi = 0, power = 1.0, spot, fnumber = 8.0)];
                                           capture = layers, omega1 = false).rows
             if x.rule === :clearance_3w && x.component === :box]
    @test c3(60.0) == [:pass] && c3(20.0) == [:fail]

    # TaLIS removes the transparent parts from the target and from its component lists.
    tr = talis_check(t, [b]; capture = targets, transparent = (:shield,), omega1 = false)
    @test all(x -> x.component !== :shield, tr.rows)
    @test any(x -> x.component === :shield, talis_check(t, [b]; capture = targets, omega1 = false).rows)
end
