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
    mwide = BubbleAbsorption(radius = 2.875, azimuthal_width = 1e4, reference = quads)
    m15 = BubbleAbsorption(radius = 2.875, azimuthal_width = 15.0, reference = quads)
    m45 = BubbleAbsorption(radius = 2.875, azimuthal_width = 45.0, reference = quads)
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, azimuthal_width = 0.0, reference = quads)
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, azimuthal_width = 15.0)
    @test_throws ArgumentError remake(ma; azimuthal_width = 15.0)
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, reference_picket = Dict("Q31T" => 1.0))
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, reference = filter(x -> x.group === :inner23, quads))
    @test remake(m15; speed = 0.3).azimuthal_width == 15.0
    @test remake(m15; speed = 0.3).reference === m15.reference
    @test occursin("σ_φ = 15°", sprint(show, m15))
    pa(mm, bs, τ) = [x.power for x in apply_lpi(mm, bs, τ)]
    @test pa(remake(ma; azimuthal_width = 15, reference = quads), quads, 6.0) == pa(m15, quads, 6.0)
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

    # The local fluence is relative to the reference. A lone beam has the depth of its
    # wrapped Gaussian over the kernel mean of the reference beams of its hemisphere, and a
    # missing beam does not change the bubble on the far side.
    away(φ0) = [n for n in 0:359 if abs(rem(n - φ0, 360, RoundNearest)) > 120]
    nref = count(x -> x.group in fp && x.port[3] > 0, quads)
    lone = bubble_fractions(m15, [gap], 4.0).azimuthal[1]
    gauss(φ) = sum(exp(-((φ - φg + 360n) / 15)^2 / 2) for n in -2:2) / (nref * 15 * sqrt(2π) / 360)
    @test maximum(abs, lone .- [bubble_speed(m15) * gauss(n)^0.2 * (4.0 - m15.launch) for n in 0:359]) < 1e-6
    full = bubble_fractions(m15, quads, 6.0).azimuthal[1]
    @test dv[away(φg) .+ 1] ≈ full[away(φg) .+ 1] rtol = 1e-12
    # Half of the outer quads leave the depth at the center of the remaining half.
    side(x, φ0) = (p = Briareus._axis_wall_point(x, 2.875); abs(rem(atand(p[2], p[1]) - φ0, 360, RoundNearest)))
    halfq = [x for x in quads if !(x.group in fp) || side(x, φg) < 90]
    dh = bubble_fractions(m15, halfq, 4.0).azimuthal[1]
    df = bubble_fractions(m15, quads, 4.0).azimuthal[1]
    kg = mod(round(Int, φg), 360) + 1
    @test dh[kg] ≈ df[kg] rtol = 1e-3
    @test dh[mod(kg + 179, 360) + 1] < 0.25 * df[mod(kg + 179, 360) + 1]

    # An outer quad moved along the axis moves only the bubble near it. The crossing of a
    # ray lies on the ray and on the local height of the bubble.
    axial = [x.name == gap.name ? remake(x; aim = x.aim .- (0, 0, 1.0)) : x for x in quads]
    plane(bs) = (rec = [i for (i, x) in enumerate(bs) if x.group in fp && x.port[3] > 0];
                 Briareus._azimuthal_bubble(m15, bs, rec, 6.0, Briareus._footprint_z(m15, bs, 1, 6.0), fp, 1))
    pz0, pz1 = plane(quads), plane(axial)
    @test pz1.z[away(φg) .+ 1] ≈ pz0.z[away(φg) .+ 1] rtol = 1e-12
    @test pz1.z[kg] < pz0.z[kg] - 0.3
    bi = quads[ri[1]]
    qx, qy, i0, i1, α = Briareus._plane_crossing(bi.aim, direction(bi), 2.4, pz1)
    zc = bi.aim[3] + (qx - bi.aim[1]) / direction(bi)[1] * direction(bi)[3]
    @test zc ≈ (1 - α) * pz1.z[i0] + α * pz1.z[i1] atol = 1e-3
    kup = quads[ri[1]].port[3] > 0 ? ri[1] : findfirst(x -> x.group in (:inner23, :inner30) && x.port[3] > 0, quads)
    axf(dz) = apply_lpi(m15, [x.name == gap.name ? remake(x; aim = x.aim .+ (0, 0, dz)) : x for x in quads], 5.0)[kup].power
    @test ForwardDiff.derivative(axf, -0.3) ≈ (axf(-0.3 + 1e-5) - axf(-0.3 - 1e-5)) / 2e-5 rtol = 1e-4
    # The depth follows the picket, not the powers of the call (a CBET before the bubble
    # moves power between the quads of a cone at the peak): one footprint beam at twice the
    # power leaves it, and a zero picket power makes the gap of a missing beam in depth,
    # footprint height, and transferred power.
    hot = [x.name == up44[2].name ? remake(x; power = 2x.power) : x for x in quads]
    @test bubble_fractions(m15, hot, 6.0).azimuthal == bubble_fractions(m15, quads, 6.0).azimuthal
    pk = Dict(x.name => (x.name == gap.name ? 0.0 : 1.0) for x in quads if x.group in fp)
    pk1 = Dict(x.name => 1.0 for x in quads if x.group in fp)
    @test_throws ArgumentError remake(m15; picket = pk)
    @test_throws ArgumentError remake(m15; picket = pk, reference_picket = Dict("Q31T" => 1.0))
    mp = remake(m15; picket = pk, reference_picket = pk1)
    @test bubble_fractions(mp, quads, 6.0).azimuthal[1] ≈ dv rtol = 1e-12
    @test remake(mp; speed = 0.3).picket === mp.picket
    igap = findfirst(x -> x.name == gap.name, quads)
    qzero = [i == igap ? remake(x; power = 0.0) : x for (i, x) in enumerate(quads)]
    eff_pk15 = apply_lpi(mp, qzero, 6.0)
    eff_qv15 = apply_lpi(m15, qv, 6.0)
    @test eff_pk15[igap].power == 0.0
    @test [eff_pk15[i].power for i in eachindex(quads) if i != igap] ≈ [x.power for x in eff_qv15] rtol = 1e-12
    eff_pka = apply_lpi(remake(ma; picket = pk), qzero, 6.0)
    eff_qva = apply_lpi(ma, qv, 6.0)
    @test eff_pka[igap].power == 0.0
    @test [eff_pka[i].power for i in eachindex(quads) if i != igap] ≈ [x.power for x in eff_qva] rtol = 1e-12
    # Zero picket across an entire hemisphere launches no bubble in that hemisphere.
    pk_lower = Dict(x.name => (x.port[3] > 0 ? 0.0 : 1.0) for x in quads if x.group in fp)
    fl0 = bubble_fractions(remake(m15; picket = pk_lower, reference_picket = pk1), quads, 6.0)
    @test fl0.footprint_z[1] === nothing && all(iszero, fl0.absorbed[[i for (i, x) in enumerate(quads) if x.port[3] > 0]])
    flz0 = bubble_fractions(BubbleAbsorption(radius = 2.875, footprint_z = 3.0, azimuthal_width = 15.0, picket = pk_lower,
                                             reference = quads, reference_picket = pk1), quads, 6.0)
    @test flz0.footprint_z[1] === nothing && all(iszero, flz0.absorbed[[i for (i, x) in enumerate(quads) if x.port[3] > 0]])
    @test_throws ArgumentError bubble_fractions(remake(mp; picket = Dict("Q00T" => 1.0)), quads, 6.0)
    @test_throws ArgumentError remake(mp; picket = Dict(gap.name => -1.0))

    # The ridge band follows the azimuth of the crossing, and gradients remain finite and
    # match central differences even when an inner beam aims outside the ridge cylinder.
    b1 = eff[ri[1]]
    pr = Briareus._axis_wall_point(b1, 0.73 * 2.875)
    cosφ(mm) = (w = Briareus._ridge_weights(mm, t, we, b1);
                sum(w[n] * cos(atan(t.elem_centroid[e][2], t.elem_centroid[e][1]) - atan(pr[2], pr[1]))
                    for (n, e) in enumerate(we)))
    @test cosφ(m15) > 0.9 && abs(cosφ(ma)) < 0.1
    d15 = lpi_deposit(m15, op, e15, tr)
    @test d15.delivered ≈ sum(x.power for x in quads) rtol = 1e-14
    @test sum(d15.element) + sum(d15.backside) ≈ sum(d15.per_beam) rtol = 1e-12
    R_ridge = 0.73 * 2.875
    φ_b1 = port_angles(quads[ri[1]])[2]
    eφ_b1 = Vec3(-sind(φ_b1), cosd(φ_b1), 0.0)
    miss_fn(roff) = sum(lpi_deposit(ma, op, [i == ri[1] ? remake(x; aim = roff * eφ_b1) : x
                                             for (i, x) in enumerate(eff)], tr).element .* zbar)
    @test isfinite(ForwardDiff.derivative(miss_fn, R_ridge))
    g_out = ForwardDiff.derivative(miss_fn, R_ridge + 0.15)
    @test isfinite(g_out)
    @test g_out ≈ (miss_fn(R_ridge + 0.15 + 1e-5) - miss_fn(R_ridge + 0.15 - 1e-5)) / 2e-5 rtol = 1e-5

    # Differentiable in the calibration and the pointing.
    function moved15(v, dz)
        bs = [x.group === :inner23 ? remake(x; aim = x.aim .+ (0, 0, sign(x.port[3]) * dz)) : x for x in qv]
        return sum(x.power for x in apply_lpi(remake(m15; speed = v), bs, 5.5) if x.group in fp)
    end
    p15 = [0.36, 0.0]
    g = ForwardDiff.gradient(q -> moved15(q...), p15)
    @test all(i -> begin
                  δ = [j == i ? 1e-5 : 0.0 for j in 1:2]
                  isapprox(g[i], (moved15((p15 .+ δ)...) - moved15((p15 .- δ)...)) / 2e-5; rtol = 1e-5)
              end, 1:2)
end

@testset "bubble closed forms, split quads, shaped walls, and alternate models" begin
    # 1. Closed-form iris fractions: on-axis super-Gaussian (core and core+halo) against
    # radial Simpson quadrature, and off-axis shifted Gaussian against the Marcum Q₁
    # integral.
    function exact_radial(sp::SuperGaussianSpot, ρ)
        rmax = 8.0 * sp.a * max(1.0, sp.halo_scale)
        N = 8000
        h = rmax / N
        nc = dc = nh = dh = 0.0
        for k in 0:N
            r = k * h
            w = (k == 0 || k == N ? 1 : isodd(k) ? 4 : 2) * (h / 3)
            uc = r * exp(-(r / sp.a)^sp.order)
            dc += w * uc
            r >= ρ && (nc += w * uc)
            if sp.halo > 0
                uh = r * exp(-(r / (sp.a * sp.halo_scale))^sp.halo_order)
                dh += w * uh
                r >= ρ && (nh += w * uh)
            end
        end
        return (1 - sp.halo) * (nc / dc) + (sp.halo > 0 ? sp.halo * (nh / dh) : 0.0)
    end
    function marcum_q1(a, r0, ρ)
        rmax = r0 + 8.0 * a
        N, M = 4000, 96
        h = (rmax - ρ) / N
        cs = [cos(2π * m / M) for m in 0:M-1]
        acc = 0.0
        for k in 0:N
            r = ρ + k * h
            w = (k == 0 || k == N ? 1 : isodd(k) ? 4 : 2) * (h / 3)
            s = sum(exp(-((r - r0)^2 + 2 * r * r0 * (1 - c)) / a^2) for c in cs) / M
            acc += w * (2 * r / a^2) * s
        end
        return acc
    end
    sp_sg = SuperGaussianSpot(0.55; order = 4.5)
    sp_ch = SuperGaussianSpot(0.5, 0.5; order = 4.0, halo = 0.15, halo_scale = 2.0, halo_order = 2.0)
    bsg = Beam("sg"; theta = 0.0, phi = 0.0, spot = sp_sg, fnumber = 1e6)
    bch = Beam("ch"; theta = 0.0, phi = 0.0, spot = sp_ch, fnumber = 1e6)
    boff = Beam("off"; theta = 0.0, phi = 0.0, aim = (0.7, 0.0, 0.0), spot = SuperGaussianSpot(0.45), fnumber = 1e6)
    @test all(ρ -> abs(iris_fraction(bsg, -1.0, ρ; edge = 0.002, nr = 160, nangle = 32, ncone = 1) -
                       exact_radial(sp_sg, ρ)) < 2e-3, (0.2, 0.55, 0.9))
    @test all(ρ -> abs(iris_fraction(bch, -1.0, ρ; edge = 0.002, nr = 160, nangle = 32, ncone = 1) -
                       exact_radial(sp_ch, ρ)) < 2e-3, (0.2, 0.5, 1.0))
    @test all(ρ -> abs(iris_fraction(boff, -1.0, ρ; edge = 0.002, nr = 120, nangle = 96, ncone = 1) -
                       marcum_q1(0.45, 0.7, ρ)) < 2e-3, (0.3, 0.7, 1.1))

    # 2. Split-quad consistency: 48 quads and 192 unsplit beams agree in footprint height
    # and cone-averaged absorption within 2e-3.
    unsplit = Dict(:inner23 => (z = 3.3, r = -1.3, s = 0.0), :inner30 => (z = 4.2, r = -0.8, s = 0.0),
                   :outer44 => (z = 5.7, r = 0.0, s = 0.0), :outer50 => (z = 5.8, r = 0.0, s = 0.0))
    qs48 = hybride_mock_pointing(nif_quads(power = 8.0); table = unsplit)
    bs192 = hybride_mock_pointing(nif_beams(power = 2.0); table = unsplit)
    m_hyb = BubbleAbsorption(radius = 3.2, turn_on = 0.4, picket_ratio = 1.1)
    fq48, fb192 = bubble_fractions(m_hyb, qs48, 6.0), bubble_fractions(m_hyb, bs192, 6.0)
    @test abs(fq48.footprint_z[1] - fb192.footprint_z[1]) < 0.01
    @test all(g -> abs(sum(fq48.absorbed[i] for (i, b) in enumerate(qs48) if b.group === g) / 8 -
                       sum(fb192.absorbed[i] for (i, b) in enumerate(bs192) if b.group === g) / 32) < 2e-3,
              (:inner23, :inner30))

    # 3. Shaped walls (`HohlraumProfile`): a cylindrical profile reproduces a scalar radius
    # to round-off; a recessed-pocket I-Raum profile (Robey et al., PoP 25, 012711 (2018),
    # 0.26 mm pocket over 1.1 <= |z| <= 3.9 mm) and a frustraum delay or shift absorption
    # smoothly with exact ForwardDiff derivatives.
    tab_bc = Dict(:outer50 => (z = 5.55, r = 0.0, s = 0.0), :outer44 => (z = 5.68, r = 0.0, s = 0.0),
                  :inner30 => (z = 3.63, r = -0.60, s = 0.0), :inner23 => (z = 3.09, r = -1.09, s = 0.0))
    qbc = hybride_mock_pointing(nif_quads(power = 8.0); table = tab_bc)
    p_cyl = HohlraumProfile([-5.065, 5.065], [2.875, 2.875])
    m_rad = BubbleAbsorption(radius = 2.875, turn_on = 0.3)
    m_pcyl = BubbleAbsorption(profile = p_cyl, turn_on = 0.3)
    @test m_pcyl.radius == 2.875 && occursin("[profile]", sprint(show, m_pcyl))
    @test_throws ArgumentError BubbleAbsorption()
    @test [b.power for b in apply_lpi(m_pcyl, qbc, 5.5)] ≈ [b.power for b in apply_lpi(m_rad, qbc, 5.5)] rtol = 1e-12
    p_iraum = HohlraumProfile([-5.065, -3.9, -3.9, -1.1, -1.1, 1.1, 1.1, 3.9, 3.9, 5.065],
                              [2.875, 2.875, 3.135, 3.135, 2.875, 2.875, 3.135, 3.135, 2.875, 2.875])
    m_iraum = BubbleAbsorption(profile = p_iraum, turn_on = 0.3)
    @test m_iraum.radius == 2.875 && m_iraum.collision == m_rad.collision
    ii_bc = findall(b -> b.group in (:inner23, :inner30), qbc)
    @test sum(bubble_fractions(m_iraum, qbc, 5.5).absorbed[ii_bc]) <
          sum(bubble_fractions(m_rad, qbc, 5.5).absorbed[ii_bc]) - 0.5
    p_frust = frustraum_profile(; length = 10.13, waist_radius = 3.2, end_radius = 2.4)
    m_frust = BubbleAbsorption(profile = p_frust, turn_on = 0.3)
    frust_fn(dz) = sum(x.power for x in apply_lpi(m_frust,
        [b.group === :outer50 ? remake(b; aim = b.aim .+ (0, 0, sign(b.port[3]) * dz)) : b for b in qbc], 5.5)
        if x.group in (:outer44, :outer50))
    @test ForwardDiff.derivative(frust_fn, 0.0) ≈ (frust_fn(1e-5) - frust_fn(-1e-5)) / 2e-5 rtol = 1e-5

    # 4. Per-cone multi-plane bubble (`per_cone = true`, `cone_ratios`): reduces to the
    # single-plane model for one footprint cone, reproduces Izumi 2021 Fig. 10a without
    # refitting τ_b, routes power per cone, and differentiates cleanly.
    m50_1 = BubbleAbsorption(radius = 2.875, turn_on = 0.3, footprint = (:outer50,))
    m50_pc = BubbleAbsorption(radius = 2.875, turn_on = 0.3, footprint = (:outer50,), per_cone = true)
    @test occursin("[per-cone]", sprint(show, m50_pc))
    @test [b.power for b in apply_lpi(m50_pc, qbc, 5.5)] ≈ [b.power for b in apply_lpi(m50_1, qbc, 5.5)] rtol = 1e-12
    mpc = BubbleAbsorption(radius = 2.875, turn_on = 0.3, per_cone = true,
                           cone_ratios = (:outer50 => 1.08, :outer44 => 0.92))
    mpc_str = BubbleAbsorption(radius = 2.875, turn_on = 0.3, per_cone = true,
                               inner = ("inner23", "inner30"), footprint = ["outer44", "outer50"],
                               ridge_components = "wall", cone_ratios = Dict("outer50" => 1.08, "outer44" => 0.92))
    @test [b.power for b in apply_lpi(mpc_str, qbc, 5.5)] == [b.power for b in apply_lpi(mpc, qbc, 5.5)]
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, per_cone = true, cone_ratios = (:outer50 => 0.0,))
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, per_cone = true, cone_ratios = (:inner23 => 1.0,))
    ab = izumi2021_absorption()
    hyd = findall(==("hydra"), ab.source)
    @test all(k -> abs(sum(bubble_fractions(mpc, qbc, ab.t[k]).absorbed[ii_bc]) / length(ii_bc) -
                       ab.absorbed[k]) < 0.045, hyd)
    fpc = bubble_fractions(mpc, qbc, 5.5)
    @test all(fpc.absorbed .<= fpc.clipped .+ 1e-14)
    epc = apply_lpi(mpc, qbc, 5.5)
    @test sum(b.power for b in epc if b.port[3] > 0) ≈ sum(b.power for b in qbc if b.port[3] > 0) rtol = 1e-13
    # Azimuthal localization composes with `per_cone = true`.
    mpc15 = remake(mpc; azimuthal_width = 15.0, reference = qbc)
    epc15 = apply_lpi(mpc15, qbc, 5.5)
    # Without one outer cone, the plane of the other cone is unchanged.
    no44 = [b for b in qbc if b.group !== :outer44]
    acf, ac5 = Briareus._active_cones(mpc15, qbc, 1, 5.5, Float64), Briareus._active_cones(mpc15, no44, 1, 5.5, Float64)
    k50 = findfirst(==(:outer50), acf.cones)
    @test ac5.cones == [:outer50] && ac5.weights[1] == acf.weights[k50]
    @test ac5.zs[1] ≈ acf.zs[k50] rtol = 1e-14
    @test sum(b.power for b in epc15 if b.port[3] > 0) ≈ sum(b.power for b in qbc if b.port[3] > 0) rtol = 1e-13
    pc_grad_fn(r50) = sum(b.power for b in apply_lpi(remake(mpc; cone_ratios = [2.0 - r50, r50]), qbc, 5.5)
                          if b.group === :outer50)
    @test ForwardDiff.derivative(pc_grad_fn, 1.08) ≈ (pc_grad_fn(1.08 + 1e-5) - pc_grad_fn(1.08 - 1e-5)) / 2e-5 rtol = 1e-5

    # 5. 3D parabolic-dome ray-chord model (`plume_bubble`): exact analytic chord integral
    # for a vertical pencil ray piercing a parabolic dome, calibration against Izumi 2021
    # Fig. 10a, conservation, and ForwardDiff derivatives.
    R_d, Lz_d, κ_d = 2.875, 0.90, 0.219
    pencil = [Beam("in"; theta = 0.0, phi = 0.0, aim = (1.60, 0.0, 0.0),
                   spot = SuperGaussianSpot(1e-5), fnumber = 1e7, group = :inner23, power = 1.0),
              Beam("out"; theta = 45.0, phi = 0.0, aim = (0.0, 0.0, 3.0 + 2.875),
                   spot = SuperGaussianSpot(0.5), fnumber = 20.0, group = :outer50, power = 1.0)]
    mdome_120 = plume_bubble(radius = R_d, turn_on = 0.3, footprint = (:outer50,), footprint_z = 3.0,
                             per_cone = false, opacity = κ_d, dome_width = Lz_d, dome_slices = 120,
                             edge = 1e-5, nr = 1, nangle = 4, ncone = 1, stagnation = Inf)
    mdome_1200 = remake(mdome_120; dome_slices = 1200)
    x0_d = bubble_depth(mdome_120, 5.55)
    u0_d = sqrt(1.0 - (R_d - 1.60) / x0_d)
    a2_d = R_d - x0_d
    τ_exact = κ_d * (Lz_d * R_d^2 / a2_d) * (u0_d / 1.60 + atan(u0_d * sqrt(x0_d / a2_d)) / sqrt(x0_d * a2_d))
    abs_exact = 1.0 - exp(-τ_exact)
    @test abs(bubble_fractions(mdome_120, pencil, 5.55).absorbed[1] - abs_exact) < 3.5e-3
    @test abs(bubble_fractions(mdome_1200, pencil, 5.55).absorbed[1] - abs_exact) < 4e-4
    mpl = plume_bubble(radius = 2.875, turn_on = 0.3, footprint_z = 3.0, per_cone = false)
    @test occursin("[dome 0.9 mm]", sprint(show, mpl))
    @test_throws ArgumentError plume_bubble(radius = 2.875, azimuthal_width = 15.0)
    @test all(k -> abs(sum(bubble_fractions(mpl, qbc, ab.t[k]).absorbed[ii_bc]) / length(ii_bc) -
                       ab.absorbed[k]) < 0.03, hyd)
    epl = apply_lpi(plume_bubble(radius = 2.875, turn_on = 0.3), qbc, 5.5)
    @test sum(b.power for b in epl if b.port[3] > 0) ≈ sum(b.power for b in qbc if b.port[3] > 0) rtol = 1e-13
    pl_fn(κ) = sum(b.power for b in apply_lpi(remake(mpl; opacity = κ), qbc, 5.5) if b.group in (:outer44, :outer50))
    @test ForwardDiff.derivative(pl_fn, 0.219) ≈ (pl_fn(0.219 + 1e-5) - pl_fn(0.219 - 1e-5)) / 2e-5 rtol = 1e-5

    # 5b. Dome iris spot shadowing (`spot_shift > 0`) and eikonal dome refraction (`ne_tip > 0`):
    # inward radial refraction off the dome gradient shifts surviving inner aims further
    # toward the opposite hemisphere, preserves Fig. 10a absorption and power conservation,
    # and differentiates smoothly through `lpi_deposit`.
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, ne_tip = 0.036)
    @test_throws ArgumentError BubbleAbsorption(radius = 2.875, spot_shift = 1.8)
    @test_throws ArgumentError plume_bubble(radius = 2.875, ne_tip = -0.01)
    @test_throws ArgumentError plume_bubble(radius = 2.875, spot_shift = -0.1)
    m_sh = plume_bubble(radius = 2.875, turn_on = 0.3, footprint_z = 3.0, per_cone = false, spot_shift = 1.8)
    m_rf = remake(mpl; ne_tip = 0.036)
    @test m_rf.spot_shift == 1.8 && occursin("[ne_tip = 0.036]", sprint(show, m_rf))
    f_sh = bubble_fractions(m_sh, qbc, 5.5)
    f_rf = bubble_fractions(m_rf, qbc, 5.5)
    i23_top = findfirst(b -> b.group === :inner23 && b.port[3] > 0, qbc)
    i23_bot = findfirst(b -> b.group === :inner23 && b.port[3] < 0, qbc)
    i50_top = findfirst(b -> b.group === :outer50 && b.port[3] > 0, qbc)
    @test f_sh.aim_shift[i50_top] == 0.0 && f_rf.aim_shift[i50_top] == 0.0
    @test f_rf.aim_shift[i23_top] < f_sh.aim_shift[i23_top] < -0.10
    @test f_rf.aim_shift[i23_bot] ≈ -f_rf.aim_shift[i23_top] rtol = 1e-12
    @test all(k -> abs(sum(bubble_fractions(m_rf, qbc, ab.t[k]).absorbed[ii_bc]) / length(ii_bc) -
                       ab.absorbed[k]) < 0.035, hyd)
    e_rf = apply_lpi(m_rf, qbc, 5.5)
    @test e_rf[i23_top].aim[3] ≈ qbc[i23_top].aim[3] + f_rf.aim_shift[i23_top] rtol = 1e-13
    @test sum(b.power for b in e_rf if b.port[3] > 0) ≈ sum(b.power for b in qbc if b.port[3] > 0) rtol = 1e-13
    t_rf = hohlraum(length = 10.13, radius = 2.875, leh_radius = 1.685, capsule_radius = 0.908, h = 0.8, capsule_h = 0.4)
    op_rf = DepositionOperator(t_rf, qbc)
    function rf_dep_fn(ne_val)
        mm = remake(m_rf; ne_tip = ne_val)
        ef = apply_lpi(mm, qbc, 5.75)
        dp = lpi_deposit(mm, op_rf, ef, 5.75)
        return sum(dp.element[e] * t_rf.elem_centroid[e][3]^2 for e in eachindex(dp.element))
    end
    @test ForwardDiff.derivative(rf_dep_fn, 0.036) ≈ (rf_dep_fn(0.036 + 1e-5) - rf_dep_fn(0.036 - 1e-5)) / 2e-5 rtol = 1e-5

    # 6. Izumi et al., PoP 30, 032706 (2023) 4-fold azimuthal beam phasing validation: four
    # of eight 50° quads align within 5.6° of the 23.5° crossings, and `azimuthal_width =
    # 15°` reproduces the ~+300 / -500 µm spike-and-trough modulation while 45° damps it
    # below 15 µm.
    wall_φ(b) = (p = Briareus._axis_wall_point(b, 2.875); mod(atand(p[2], p[1]), 360.0))
    cross_φ(b) = (d = direction(b); s = (3.0 - b.aim[3]) / d[3]; q = b.aim + s * d; mod(atand(q[2], q[1]), 360.0))
    u23 = [cross_φ(b) for b in qbc if b.group === :inner23 && b.port[3] > 0]
    aligned50 = [b for b in qbc if b.group === :outer50 && b.port[3] > 0 &&
                 minimum(abs(rem(wall_φ(b) - φ, 360.0, RoundNearest)) for φ in u23) < 10.0]
    @test length(aligned50) == 4
    @test all(b -> isapprox(minimum(abs(rem(wall_φ(b) - φ, 360.0, RoundNearest)) for φ in u23), 5.6; atol = 0.2), aligned50)
    pk_iz23 = Dict{String,Float64}()
    for b in qbc
        b.group in (:outer44, :outer50) || continue
        u23h = [cross_φ(x) for x in qbc if x.group === :inner23 && sign(x.port[3]) == sign(b.port[3])]
        dmin = minimum(abs(rem(wall_φ(b) - φ, 360.0, RoundNearest)) for φ in u23h)
        pk_iz23[b.name] = b.group === :outer50 ? (dmin < 10.0 ? 2.0 : 0.0) : 0.25
    end
    xref_iz = bubble_depth(BubbleAbsorption(radius = 2.875, turn_on = 0.25), 5.5)
    iz(σ) = BubbleAbsorption(radius = 2.875, turn_on = 0.25, azimuthal_width = σ, picket = pk_iz23,
                             reference = qbc, reference_picket = pk_iz23)
    d15_iz = bubble_fractions(iz(15.0), qbc, 5.5).azimuthal[1]
    d45_iz = bubble_fractions(iz(45.0), qbc, 5.5).azimuthal[1]
    @test 0.24 < maximum(d15_iz) - xref_iz < 0.34
    @test -0.58 < minimum(d15_iz) - xref_iz < -0.44
    @test maximum(d45_iz) - minimum(d45_iz) < 0.015
end
