@testset "inner-beam bubble absorption" begin
    pointing = Dict(:outer50 => (0.0, 5.01), :outer44 => (0.0, 5.20),
                    :inner30 => (0.60, 3.63), :inner23 => (1.09, 3.09))
    function aimed(b)
        r, z = pointing[b.group]
        φ = port_angles(b)[2]
        return remake(b; aim = (-r * cosd(φ), -r * sind(φ), sign(b.port[3]) * z))
    end
    quads = aimed.(nif_quads())
    inner(bs) = [b.group in (:inner23, :inner30) for b in bs]

    # The tip is calibrated against Izumi 2021 Fig. 8a (seven shots, ±40 µm), and the
    # absorbed fraction against the HYDRA run of that paper (Fig. 10a) with the bubble at z
    # = ±3 mm as in Izumi.
    m3 = BubbleAbsorption(radius = 2.88, turn_on = 0.3)
    m15 = BubbleAbsorption(radius = 2.88, turn_on = 0.3, fill = 0.15)
    tr = izumi2021_bubble()
    meas = findall(==("data"), tr.source)
    @test length(meas) == 28
    res = [bubble_depth(BubbleAbsorption(radius = 2.88, turn_on = 0.3, picket_ratio = tr.energy[i],
                                         fill = tr.fill[i], stagnation = Inf), tr.t[i]) - tr.x_bub[i]
           for i in meas]
    @test sqrt(sum(abs2, res) / length(res)) < 0.045 && maximum(abs, res) < 0.1
    ab = izumi2021_absorption()
    mz = BubbleAbsorption(radius = 2.875, turn_on = 0.3, footprint_z = 3.0)
    ii = findall(inner(quads))
    for i in findall(==("hydra"), ab.source)
        @test sum(bubble_fractions(mz, quads, ab.t[i]).absorbed[ii]) / length(ii) ≈ ab.absorbed[i] atol = 0.03
    end
    @test 0.3 < bubble_transmission(m3, 5.5) < 0.4             # Izumi's model: 0.29
    @test 0.5 < bubble_transmission(m15, 5.5) < 0.62           # and 0.54
    @test bubble_depth(m3, 5.5) ≈ 0.36 * (5.5 - 0.55)
    @test bubble_speed(m15) / bubble_speed(m3) ≈ 2^0.2
    @test bubble_speed(BubbleAbsorption(radius = 2.88, picket_ratio = 1.5)) ≈ 0.36 * 1.5^0.2
    @test m3.density_exponent == 1.8                            # IB ∝ ρ², S ∝ ρ₀^-0.1
    @test bubble_transmission(m3, 0.4) == 1 && bubble_depth(m3, 0.4) == 0
    @test bubble_transmission(BubbleAbsorption(radius = 2.88, stagnation = Inf), 20.0) == 0

    # At stagnation the motion is exactly ballistic up to the knee, C¹ at the knee, and
    # bounded by x_max.
    mb = BubbleAbsorption(radius = 2.88, turn_on = 0.3, stagnation = Inf)
    @test bubble_depth(m3, 5.5) == bubble_depth(mb, 5.5)
    @test bubble_depth(m15, 5.5) == bubble_depth(BubbleAbsorption(radius = 2.88, turn_on = 0.3,
                                                                   fill = 0.15, stagnation = Inf), 5.5)
    xmax, w = m3.stagnation, m3.stagnation_width
    @test xmax ≈ 0.80 * 2.88 && w ≈ 0.08 * 2.88
    tk = m3.launch + (xmax - w) / bubble_speed(m3)               # time at the knee
    @test bubble_depth(m3, tk) ≈ xmax - w
    d(m, t) = ForwardDiff.derivative(τ -> bubble_depth(m, τ), t)
    @test d(m3, tk + 1e-9) ≈ bubble_speed(m3) rtol = 1e-6
    @test all(bubble_depth(m3, t) < xmax for t in 0.0:0.5:20.0)
    @test bubble_depth(m3, 50.0) <= xmax
    @test bubble_depth(m3, 50.0) ≈ xmax rtol = 1e-12
    @test bubble_transmission(m3, 50.0) > 0
    @test all(diff([bubble_depth(m3, t) for t in 0.0:0.1:20.0]) .>= 0)

    # the ridge stop's timing: Izumi 2018's 5.8 ns for a 0.3 ns turn-on, ~0.4 ns earlier
    # for the 1.18× capsule (outer radius 1.064 mm), 5.45 ns with a 1.5× picket
    mc = BubbleAbsorption(radius = 2.875, turn_on = 0.3)
    @test mc.collision ≈ 5.8
    @test BubbleAbsorption(radius = 2.875, turn_on = 0.3, capsule_radius = 1.064).collision ≈ 5.4 atol = 0.05
    @test BubbleAbsorption(radius = 2.875, turn_on = 0.3, picket_ratio = 1.5).collision ≈ 5.45 atol = 0.01
    # A wider capsule–wall gap collides later (HYBRID-E has a 3.2 mm wall and a 1.135 mm
    # capsule).
    @test BubbleAbsorption(radius = 3.2, turn_on = 0.4, capsule_radius = 1.135).collision ≈
          0.4 + 5.5 * (3.2 - 1.135) / (2.875 - 0.908)
    @test m3.collision ≈ 0.3 + 5.5 * (2.88 - 0.908) / (2.875 - 0.908)
    @test ridge_fraction(mc, 5.8 - mc.ridge_rise) == 0 && ridge_fraction(mc, 5.5) == 0
    @test ridge_fraction(mc, 5.8) ≈ 0.5
    @test ridge_fraction(mc, 5.8 + mc.ridge_rise) == 1
    @test ridge_fraction(BubbleAbsorption(radius = 2.88, collision = Inf), 1e3) == 0

    # a new picket ratio by `remake`: the constructor's speed and collision time, the
    # stored model when unchanged, a given or disabled collision kept as asked, and
    # derivatives in E (speed ∝ E^0.2, t_c − turn_on ∝ E^-0.16)
    mh = BubbleAbsorption(radius = 3.2, turn_on = 0.4, capsule_radius = 1.135, picket_ratio = 1.1)
    mr = remake(mh; picket_ratio = 1.23)
    mn = BubbleAbsorption(radius = 3.2, turn_on = 0.4, capsule_radius = 1.135, picket_ratio = 1.23)
    @test isapprox(mr.collision, mn.collision; rtol = 1e-14) && isapprox(bubble_speed(mr), bubble_speed(mn); rtol = 1e-14)
    @test remake(mh).collision === mh.collision && remake(mh; picket_ratio = 1.1).collision === mh.collision
    @test remake(mh; picket_ratio = 1.23, collision = 6.5).collision == 6.5
    @test remake(BubbleAbsorption(radius = 3.2, collision = Inf); picket_ratio = 2.0).collision == Inf
    @test_throws ArgumentError remake(mh; picket_ratio = 0.0)
    dE = ForwardDiff.derivative(E -> bubble_speed(remake(mh; picket_ratio = E)), 1.1)
    @test dE ≈ 0.2 * bubble_speed(mh) / 1.1 rtol = 1e-12
    dc = ForwardDiff.derivative(E -> remake(mh; picket_ratio = E).collision, 1.1)
    @test dc ≈ -0.16 * (mh.collision - 0.4) / 1.1 rtol = 1e-12

    # the clipped fraction against a closed form: a Gaussian spot (1/e radius a) on a
    # vertical, nearly collimated beam keeps exp(-ρ²/a²) of its power outside radius ρ
    b = Beam("v"; theta = 0.0, phi = 0.0, spot = SuperGaussianSpot(0.5), fnumber = 1e6)
    for ρ in (0.2, 0.5, 0.8)
        @test iris_fraction(b, -1.0, ρ; edge = 0.01, nr = 400, nangle = 8, ncone = 1) ≈
              exp(-(ρ / 0.5)^2) atol = 3e-3
    end
    # On a dual beam whose aim, focus, and spot carry no partials, `bubble_fractions`
    # evaluates the clipped fraction on the beam values (`_iris_fraction`), with the
    # partials of the footprint height by the chain rule. They agree with the dual
    # evaluation to rounding: with partials in the height, without them, and with a dual
    # radius that carries none.
    Dz = ForwardDiff.Dual{:z,Float64,3}
    qi = first(x for x in quads if x.group === :inner23)
    qd = remake(qi; power = Dz(qi.power, ForwardDiff.Partials((1.0, 0.0, 2.0))))
    zd = Dz(2.6, ForwardDiff.Partials((0.3, -1.0, 0.0)))
    vpz(y) = [ForwardDiff.value(y); collect(ForwardDiff.partials(y))]
    @test all(((z, ρ),) -> isapprox(vpz(Briareus._iris_fraction(qd, z, ρ)), vpz(iris_fraction(qd, z, ρ)); rtol = 1e-12),
              [(zd, 1.9), (Dz(2.6), 1.9), (zd, Dz(1.9))])
    @test 0 < ForwardDiff.value(iris_fraction(qd, zd, 1.9)) < 1 && ForwardDiff.partials(iris_fraction(qd, zd, 1.9), 1) != 0

    m = BubbleAbsorption(radius = 2.875)
    # before the launch nothing moves
    @test [x.power for x in apply_lpi(m, quads, 0.1)] == [x.power for x in quads]
    # An abstract vector of beams is converted to one number type first and gives the same
    # powers as a concrete vector.
    @test [x.power for x in apply_lpi(m, Beam[quads...], 5.0)] == [x.power for x in apply_lpi(m, quads, 5.0)]
    # Power is conserved in each hemisphere and moves from the inner beams to both outer
    # cones, the default footprint. With the 50° cone as the footprint, the 44.5° beams
    # keep their power.
    @test m.footprint == [:outer44, :outer50]
    m50 = BubbleAbsorption(radius = 2.875, footprint = (:outer50,))
    for t in (3.0, 5.0, 7.0)
        eff = apply_lpi(m, quads, t)
        for h in (1, -1)
            side(bs) = sum(x.power for x in bs if (x.port[3] > 0) == (h > 0))
            @test side(eff) ≈ side(quads) rtol = 1e-13
        end
        @test all(x.power < y.power for (x, y) in zip(eff, quads) if x.group in (:inner23, :inner30))
        @test all(x.power > y.power for (x, y) in zip(eff, quads) if x.group in (:outer44, :outer50))
        eff50 = apply_lpi(m50, quads, t)
        @test all(x.power > y.power for (x, y) in zip(eff50, quads) if x.group === :outer50)
        @test all(x.power == y.power for (x, y) in zip(eff50, quads) if x.group === :outer44)
    end
    # the absorbed fraction grows with time, from zero to all of the inner power when
    # ballistic, to a plateau below it with the stagnation
    ts = 0.0:0.25:12.0
    absorbed(mm) = [sum(bubble_fractions(mm, quads, t).absorbed) / count(inner(quads)) for t in ts]
    A, Ab = absorbed(m), absorbed(BubbleAbsorption(radius = 2.875, stagnation = Inf))
    @test A[1] == 0
    @test all(diff(A) .>= 0) && all(diff(Ab) .>= 0)
    @test Ab[end] > 0.99
    @test A[end] < 0.98 && A[end] - A[end-4] < 1e-3                 # stagnated
    @test all(A .<= Ab .+ 1e-15)
    fr = bubble_fractions(m, quads, 5.0)
    # The footprint plane is the mean height at which the axes of the footprint beams
    # reach the wall: both outer cones by default, with as many 44.5° quads as 50° quads.
    z50, z44 = 5.01 - 2.875 / tand(50), 5.20 - 2.875 / tand(44.5)
    @test fr.footprint_z[1] ≈ (z44 + z50) / 2 rtol = 1e-3
    @test fr.footprint_z[2] ≈ -fr.footprint_z[1]
    @test bubble_fractions(m50, quads, 5.0).footprint_z[1] ≈ z50 rtol = 1e-3
    @test all(fr.absorbed .<= fr.clipped)
    # a moving wall moves the footprint plane toward the entrance hole
    mw = BubbleAbsorption(radius = 2.875, wall = WallMotion(speed = 0.1))
    @test bubble_fractions(mw, quads, 5.0).footprint_z[1] > fr.footprint_z[1]

    # differentiable in the calibration (speed, opacity) and in the pointing
    function moved(v, τ, dz)
        bs = [x.group === :inner23 ? remake(x; aim = x.aim .+ (0, 0, sign(x.port[3]) * dz)) : x for x in quads]
        eff = apply_lpi(remake(m; speed = v, opacity = τ), bs, 5.0)
        return sum(x.power for x in eff if x.group in (:outer44, :outer50))
    end
    p = [0.35, 0.144, 0.0]
    g = ForwardDiff.gradient(q -> moved(q...), p)
    for i in 1:3
        δ = zeros(3)
        δ[i] = 1e-5
        @test g[i] ≈ (moved((p .+ δ)...) - moved((p .- δ)...)) / 2e-5 rtol = 1e-5
    end
    @test g[1] > 0 && g[2] > 0 && g[3] != 0

    # in a drive history the moved power raises the pole drive late in the pulse
    t = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                 h = 0.8, capsule_h = 0.4, wall = Material(:Au; albedo = 0.9, conversion = 0.8))
    model, op = RadiationModel(t), DepositionOperator(t, quads)
    times = [1.0, 6.0]
    h0 = drive_history(model, op, τ -> quads, times)
    h1 = drive_history(model, op, τ -> quads, times; lpi = m)
    p2(h) = h.moments[3, :] ./ h.moments[1, :]
    @test p2(h1)[1] ≈ p2(h0)[1] atol = 1e-6
    @test p2(h1)[2] > p2(h0)[2] + 0.02

    # At the ridge stop, after t_c, the inner power left by the bubble is deposited on a
    # wall band at the height where each inner axis crosses r = 0.73 R. Power is conserved.
    tr = 7.0
    eff = apply_lpi(m, quads, tr)
    noridge = BubbleAbsorption(radius = 2.875, collision = Inf)
    d0 = lpi_deposit(noridge, op, apply_lpi(noridge, quads, tr), tr)
    @test d0.element == deposit(op, eff).element                   # no ridge, no change
    @test lpi_deposit(m, op, eff, 1.0).element == deposit(op, eff).element   # before t_c
    d1 = lpi_deposit(m, op, eff, tr)
    @test d1.delivered ≈ sum(x.power for x in quads) rtol = 1e-14
    @test sum(d1.element) + sum(d1.backside) ≈ sum(d1.per_beam) rtol = 1e-12
    Pin = sum(x.power for x in eff if x.group in (:inner23, :inner30))
    ri = [i for (i, x) in enumerate(eff) if x.group in (:inner23, :inner30)]
    @test sum(d1.per_beam[ri]) ≈ Pin + sum(deposit(op, [x.group in (:inner23, :inner30) ? remake(x; power = 0.0) : x
                                                       for x in eff]).per_beam[ri]) rtol = 1e-12
    # the inner beams' wall power moves to the band: up the wall (z_r between the
    # inner spots and the entrance hole's side of the waist), none to the caps or capsule
    we = t.comp_elems[findfirst(c -> c.name === :wall, t.components)]
    other = setdiff(1:nelements(t), we)
    zr = [Briareus._axis_wall_z(eff[i], 0.73 * 2.875) for i in ri]
    @test all(0.3 .< abs.(zr) .< 1.5)
    Δ = d1.element .- deposit(op, [x.group in (:inner23, :inner30) ? remake(x; power = 0.0) : x for x in eff]).element
    @test sum(Δ[we]) ≈ Pin rtol = 1e-3          # all the inner power lands on the wall
    zc = [t.elem_centroid[e][3] for e in we]
    @test sum(Δ[we] .* abs.(zc)) / sum(Δ[we]) < 1.5

    # composes with other models, and at most one may deposit
    @test lpi_deposit((Backscatter(:outer44 => 0.0), m), op, eff, tr).element ≈ d1.element
    @test_throws ArgumentError lpi_deposit((m, m), op, eff, tr)

    # differentiable in the stagnation depth and the collision time (and the pointing)
    zbar = [t.elem_centroid[e][3]^2 for e in 1:nelements(t)]
    function ridge_moment(xs, tc, dz)
        bs = [x.group === :inner30 ? remake(x; aim = x.aim + (sign(x.port[3]) * dz) * Vec3(0, 0, 1)) : x for x in quads]
        mm = remake(m; stagnation = xs, collision = tc)
        dd = lpi_deposit(mm, op, apply_lpi(mm, bs, 6.9), 6.9)
        return sum(dd.element .* zbar)
    end
    q = [2.2, 6.85, 0.0]
    gq = ForwardDiff.gradient(v -> ridge_moment(v...), q)
    for i in 1:3
        δ = zeros(3)
        δ[i] = 1e-5
        @test gq[i] ≈ (ridge_moment((q .+ δ)...) - ridge_moment((q .- δ)...)) / 2e-5 rtol = 1e-4
    end
    @test all(gq .!= 0)

    # Azimuthal localization. Wide kernels give the axisymmetric bubble, and 15° keeps the
    # mean absorbed fraction of the symmetric pointing with the default footprint of both
    # outer cones.
    fp = (:outer44, :outer50)
    ma = m
    mwide = BubbleAbsorption(radius = 2.875, azimuthal_width = 1e4)
    m15 = BubbleAbsorption(radius = 2.875, azimuthal_width = 15.0)
    m45 = BubbleAbsorption(radius = 2.875, azimuthal_width = 45.0)
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, azimuthal_width = 0.0)
    @test remake(m15; speed = 0.3).azimuthal_width == 15.0
    @test occursin("σ_φ = 15°", sprint(show, m15))
    pa(mm, bs, τ) = [x.power for x in apply_lpi(mm, bs, τ)]
    @test pa(remake(ma; azimuthal_width = 15), quads, 6.0) == pa(m15, quads, 6.0)
    @test_throws ArgumentError remake(ma; azimuthal_width = -1)
    @test pa(mwide, quads, 6.0) ≈ pa(ma, quads, 6.0) rtol = 1e-3
    @test bubble_fractions(mwide, quads, 6.0).absorbed ≈ bubble_fractions(ma, quads, 6.0).absorbed rtol = 1e-6
    fa, f15 = bubble_fractions(ma, quads, 6.0), bubble_fractions(m15, quads, 6.0)
    @test abs(sum(f15.absorbed) / sum(fa.absorbed) - 1) < 1e-3
    @test all(f15.absorbed .<= f15.clipped)
    @test fa.azimuthal == (nothing, nothing) && length(f15.azimuthal[1]) == 360
    @test bubble_fractions(m15, quads, 0.1).azimuthal == (nothing, nothing)
    @test pa(m15, quads, 0.1) == [x.power for x in quads]
    e15 = @inferred apply_lpi(m15, quads, 6.0)
    hemi(bs, h) = sum(x.power for x in bs if (x.port[3] > 0) == (h > 0))
    @test hemi(e15, 1) ≈ hemi(quads, 1) rtol = 1e-13
    @test hemi(e15, -1) ≈ hemi(quads, -1) rtol = 1e-13

    # The power absorbed from one inner beam goes mostly to the footprint beams near it.
    one_on = [x.group in (:inner23, :inner30) && x.name != quads[ri[1]].name ? remake(x; power = 0.0) : x for x in quads]
    gain(mm) = pa(mm, one_on, 6.0) .- [x.power for x in one_on]
    g15, ga = gain(m15), gain(ma)
    rec = [i for (i, x) in enumerate(quads) if x.group in fp]
    @test maximum(g15[rec]) / sum(g15[rec]) > 3 * maximum(ga[rec]) / sum(ga[rec])

    # A gap of a missing outer quad grows a shallower bubble at its azimuth, and the inner
    # beam that loses least is the one facing it, more so at 15° than at 45°.
    up44 = [x for x in quads if x.group === :outer44 && x.port[3] > 0]
    gap = up44[1]
    pg = Briareus._axis_wall_point(gap, 2.875)
    φg = atand(pg[2], pg[1])
    qv = [x for x in quads if x.name != gap.name]
    dv = bubble_fractions(m15, qv, 6.0).azimuthal[1]
    @test abs(rem(argmin(dv) - 1 - φg, 360, RoundNearest)) < 20
    up = [i for (i, x) in enumerate(qv) if x.group in (:inner23, :inner30) && x.port[3] > 0]
    av(mm) = bubble_fractions(mm, qv, 6.0).absorbed[up]
    a15, a45, aa = av(m15), av(m45), av(ma)
    k = argmin(a15 .- aa)
    @test a15[k] < a45[k] < aa[k] - 0.02
    # The depth follows the picket, not the powers of the call (a CBET before the bubble
    # moves power between the quads of a cone at the peak): one footprint beam at twice the
    # power leaves it, and a zero picket power makes the gap of a missing beam.
    hot = [x.name == up44[2].name ? remake(x; power = 2x.power) : x for x in quads]
    @test bubble_fractions(m15, hot, 6.0).azimuthal == bubble_fractions(m15, quads, 6.0).azimuthal
    pk = Dict(x.name => (x.name == gap.name ? 0.0 : 1.0) for x in quads if x.group in fp)
    mp = remake(m15; picket = pk)
    @test bubble_fractions(mp, quads, 6.0).azimuthal[1] ≈ dv rtol = 1e-12
    @test remake(mp; speed = 0.3).picket === mp.picket
    @test_throws ArgumentError bubble_fractions(remake(m15; picket = Dict("Q00T" => 1.0)), quads, 6.0)
    @test_throws ArgumentError remake(m15; picket = Dict(gap.name => -1.0))

    # The ridge band follows the azimuth of the crossing.
    b1 = eff[ri[1]]
    pr = Briareus._axis_wall_point(b1, 0.73 * 2.875)
    cosφ(mm) = (w = Briareus._ridge_weights(mm, t, we, b1);
                sum(w[n] * cos(atan(t.elem_centroid[e][2], t.elem_centroid[e][1]) - atan(pr[2], pr[1]))
                    for (n, e) in enumerate(we)))
    @test cosφ(m15) > 0.9 && abs(cosφ(ma)) < 0.1
    d15 = lpi_deposit(m15, op, e15, tr)
    @test d15.delivered ≈ sum(x.power for x in quads) rtol = 1e-14
    @test sum(d15.element) + sum(d15.backside) ≈ sum(d15.per_beam) rtol = 1e-12

    # differentiable in the calibration and the pointing
    function moved15(v, dz)
        bs = [x.group === :inner23 ? remake(x; aim = x.aim .+ (0, 0, sign(x.port[3]) * dz)) : x for x in qv]
        return sum(x.power for x in apply_lpi(remake(m15; speed = v), bs, 5.5) if x.group in fp)
    end
    p15 = [0.36, 0.0]
    g = ForwardDiff.gradient(q -> moved15(q...), p15)
    for i in 1:2
        δ = zeros(2)
        δ[i] = 1e-5
        @test g[i] ≈ (moved15((p15 .+ δ)...) - moved15((p15 .- δ)...)) / 2e-5 rtol = 1e-5
    end
end
