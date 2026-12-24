# The scaling exponents of the bubble as fields, copies of linked and CBET models with other
# parameters, and results over an ensemble of laser–plasma models.

@testset "scaling exponents of the bubble" begin
    kw = (; radius = 3.2, turn_on = 0.4, capsule_radius = 1.135, picket_ratio = 1.3, fill = 0.15)
    m = BubbleAbsorption(; kw...)
    @test bubble_speed(m) == 0.36 * 1.3^0.2 * 0.5^-0.2
    t0 = 5.5 * (3.2 - 1.135) / (2.875 - 0.908)              # collision delay at E = 1
    n = BubbleAbsorption(; kw..., speed_exponent = 0.3, fill_exponent = -0.1, collision_exponent = -0.25)
    @test bubble_speed(n) ≈ 0.36 * 1.3^0.3 * 0.5^-0.1 rtol = 1e-14
    @test n.collision ≈ 0.4 + t0 * 1.3^-0.25 rtol = 1e-14
    # A copy has the values of a new model, with the exponents changed alone or with E.
    r = remake(m; speed_exponent = 0.3, fill_exponent = -0.1, collision_exponent = -0.25)
    @test bubble_speed(r) == bubble_speed(n)
    @test r.collision ≈ n.collision rtol = 1e-14
    re = remake(m; picket_ratio = 0.7, collision_exponent = -0.25)
    @test re.collision ≈ 0.4 + t0 * 0.7^-0.25 rtol = 1e-14
    @test remake(m; speed_exponent = 0.3).collision === m.collision
    @test remake(m; collision_exponent = -0.25, collision = 6.5).collision == 6.5
    @test remake(BubbleAbsorption(; kw..., collision = Inf); collision_exponent = -0.25).collision == Inf
    @test remake(remake(m; speed_exponent = 0.3); opacity = 0.2).speed_exponent == 0.3
    dE = ForwardDiff.derivative(E -> bubble_speed(remake(r; picket_ratio = E)), 1.3)
    @test dE ≈ 0.3 * bubble_speed(r) / 1.3 rtol = 1e-12

    # The local bubble uses the same exponent. A lone beam has the depth of its wrapped
    # Gaussian over the kernel mean of the reference beams of its hemisphere.
    quads = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 5.0)) for b in nif_quads(power = 8.0)]
    fp = (:outer44, :outer50)
    up = [x for x in quads if x.group in fp && x.port[3] > 0]
    lone(s) = bubble_fractions(BubbleAbsorption(; radius = 2.875, azimuthal_width = 15.0, reference = quads,
                                                speed_exponent = s), up[1:1], 4.0).azimuthal[1]
    p = Briareus._axis_wall_point(up[1], 2.875)
    φ0 = atand(p[2], p[1])
    e(φ) = sum(exp(-((φ - φ0 + 360k) / 15)^2 / 2) for k in -2:2) / (length(up) * 15 * sqrt(2π) / 360)
    @test all(maximum(abs, lone(s) .- [0.36 * e(φ)^s * (4.0 - 0.25) for φ in 0:359]) < 1e-6 for s in (0.2, 0.35))
end

@testset "copies of linked and CBET models" begin
    t = hohlraum(; length = 10.13, radius = 2.875, leh_radius = 1.685, capsule_radius = 0.908, h = 0.5, capsule_h = 0.6)
    quads = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group === :outer44 ? 5.2 : 5.01))) for b in nif_quads(power = 8.0)]
    missing_one = quads[findall(b -> b.quad != first(b.quad for b in quads if b.group === :outer50), quads)]
    base = BubbleAbsorption(; radius = 2.875, turn_on = 0.3, reference = quads)
    link(b) = PicketLinkedBubble(b, t, quads; power = b -> 2.0)
    depths(m) = bubble_fractions(linked_bubble(m, missing_one), missing_one, 5.0).azimuthal
    # A copy with other parameters equals a model built with them, also between an
    # axisymmetric and a local bubble.
    m0, m15 = link(base), link(remake(base; azimuthal_width = 15.0))
    kw = (; azimuthal_width = 18.0, speed_exponent = 0.3, opacity = 0.15)
    m18 = link(remake(base; kw...))
    @test all(m -> depths(remake(m; kw...)) == depths(m18), (m0, m15))
    @test depths(remake(m15; speed_exponent = 0.3)) == depths(link(remake(base; azimuthal_width = 15.0, speed_exponent = 0.3)))
    @test linked_bubble(remake(m15; azimuthal_width = Inf), missing_one).picket_ratio ==
          linked_bubble(m0, missing_one).picket_ratio
    @test remake(m15; opacity = 0.2).operator === m15.operator
    narrow = PicketLinkedBubble(base, t, quads; power = b -> 2.0, groups = (:outer50,))
    @test_throws ArgumentError remake(narrow; azimuthal_width = 15.0)

    c = CBET(leh_z = 5.0, clamp = 0.002, multiplier = 0.5)
    c2 = remake(c; clamp = 0.004, saturation = "min")
    @test (c2.clamp, c2.saturation, c2.multiplier, c2.leh_z) == (0.004, :min, 0.5, 5.0)
    z = hybride_cbet_iraum()
    z2 = remake(z; inside = (; multiplier = 2.0))
    @test z2.inside.multiplier == 2.0 && z2.inside.Te === z.inside.Te && z2.outside.multiplier == z.outside.multiplier
    @test [b.power for b in apply_lpi(remake(z), quads, 5.0)] == [b.power for b in apply_lpi(z, quads, 5.0)]
end

@testset "error of the inner-beam loss" begin
    t = hohlraum(; length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9, h = 0.6, capsule_h = 0.5)
    quads = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in (:inner23, :inner30) ? 3.4 : 5.1)))
             for b in nif_quads(power = 8.0)]
    # Unequal hemispheres, so that a transfer between them would be visible
    quads = [remake(b; power = b.power * (b.port[3] > 0 ? 1.0 : 0.6)) for b in quads]
    bubble = BubbleAbsorption(; radius = 2.875, turn_on = 0.3)
    inner = [b.group in (:inner23, :inner30) for b in quads]
    P(bs) = [b.power for b in bs]
    hemisphere(p, s) = sum(p[[sign(b.port[3]) == s for b in quads]])
    odds(p) = [log(x / (b.power - x)) for (x, b) in zip(p[inner], quads[inner])]
    τ = 5.0
    p0 = P(apply_lpi(bubble, quads, τ))
    @test P(apply_lpi(InnerLossError(bubble, 0.0), quads, τ)) == p0
    # The log-odds of each transmission change by the shift. The bubble transfers its light
    # within a hemisphere, so the power of each hemisphere is conserved.
    for s in (-1.4, 0.65)
        p = P(apply_lpi(InnerLossError(bubble, s), quads, τ))
        @test odds(p) ≈ odds(p0) .+ s rtol = 1e-10
        @test hemisphere(p, 1) ≈ hemisphere(P(quads), 1) rtol = 1e-12
        @test hemisphere(p, -1) ≈ hemisphere(P(quads), -1) rtol = 1e-12
    end
    far = P(apply_lpi(InnerLossError(bubble, 60.0), quads, τ))
    @test far ≈ P(quads) rtol = 1e-12
    # The derivative of the transmission at zero shift is T(1 − T).
    T = p0[inner] ./ P(quads)[inner]
    dT = ForwardDiff.derivative(s -> P(apply_lpi(InnerLossError(bubble, s), quads, τ)), 0.0)[inner] ./ P(quads)[inner]
    @test dT ≈ T .* (1 .- T) rtol = 1e-10
    # An absorption without a transfer changes only the inner beams, and the shift applies to
    # the combined loss of several models.
    loss = Backscatter(:inner23 => 0.2, :inner30 => 0.1)
    p = P(apply_lpi(InnerLossError(loss, 1.0), quads, τ))
    @test p[.!inner] == P(quads)[.!inner]
    both = (bubble, loss)
    @test odds(P(apply_lpi(InnerLossError(both, 1.0), quads, τ))) ≈ odds(P(apply_lpi(both, quads, τ))) .+ 1.0 rtol = 1e-10
    @test_throws ArgumentError apply_lpi(InnerLossError(CalibratedTransfer([:outer50], [:inner23], (Δ, t) -> 0.1), 0.5), quads, τ)

    # The ridge stop at late time and the resolved picket fluence are those of the enclosed
    # model, also inside a tuple.
    s = Scenario(t, quads; observe = :capsule, time = 7.5, albedo = :reference)
    @test ridge_fraction(bubble, 7.5) > 0
    P2(lpi) = flux_moments(evaluate(remake(s; lpi), quads); lmax = 2)
    linked = PicketLinkedBubble(remake(bubble; reference = quads), t, quads; power = b -> 2.0)
    @test P2((InnerLossError(both, 0.0),)) ≈ P2(both) rtol = 1e-12
    @test P2(InnerLossError(linked, 0.8)) ≈ P2(InnerLossError(linked_bubble(linked, quads), 0.8)) rtol = 1e-12
    @test P2(InnerLossError(bubble, 0.8)) != P2(bubble)
    op, e = s.deposition, InnerLossError(both, 0.8)
    eff = apply_lpi(e, quads, 7.5)
    whole = lpi_deposit(e, op, eff, 7.5)
    split = Briareus._add_off_operator(e, op, eff, 7.5, deposit(op, Briareus._operator_beams(e, eff, 7.5)))
    @test split.element ≈ whole.element rtol = 1e-12
    @test sum(whole.per_beam) ≈ sum(deposit(op, eff).per_beam) rtol = 1e-2
    m = remake(e; shift = 0.1)
    @test m.shift == 0.1 && m.model === e.model && m.inner == e.inner
    @test startswith(sprint(show, e), "InnerLossError(")

    # An error in proportion to the change of the loss from a reference. With losses of 0.2 and
    # 0.1 the log-odds of the loss change by log(9/4), which the limit 3 tanh(x/3) reduces
    # slightly.
    light, heavy = (Backscatter(:inner23 => x, :inner30 => x) for x in (0.1, 0.2))
    changed(k; kw...) = InnerLossError(heavy, 0.0; change = k, reference = quads, reference_model = light, kw...)
    x = 3 * tanh(log(9 / 4) / 3)
    @test all(k -> isapprox(odds(P(apply_lpi(changed(k), quads, τ))), fill(log(4) - k * x, count(inner)); rtol = 1e-10),
              (-4.0, -1.0, 0.0, 2.0))
    @test ForwardDiff.derivative(k -> P(apply_lpi(changed(k), quads, τ))[findfirst(inner)], 0.0) ≈
          -quads[findfirst(inner)].power * 0.8 * 0.2 * x rtol = 1e-10
    # The error is zero at the reference, and the two errors add.
    @test P(apply_lpi(InnerLossError(bubble, 0.3; change = 4.0, reference = quads), quads, τ)) ==
          P(apply_lpi(InnerLossError(bubble, 0.3), quads, τ))
    @test odds(P(apply_lpi(remake(changed(2.0); shift = 0.3), quads, τ))) ≈ fill(log(4) - 2x + 0.3, count(inner)) rtol = 1e-10
    # A missing beam and reference beams without power are valid. The error changes the inner
    # loss of a moved design and conserves the power of each hemisphere.
    zeroed = [remake(b; power = 0.0) for b in quads]
    @test P(apply_lpi(changed(2.0; reference = zeroed), quads[2:end], τ)) ≈ P(apply_lpi(changed(2.0), quads, τ))[2:end] rtol = 1e-12
    moved = [b.group in (:inner23, :inner30) ? b : remake(b; aim = b.aim .- (0, 0, 0.5 * sign(b.port[3]))) for b in quads]
    far = P(apply_lpi(InnerLossError(linked, 0.0; change = 1.0, reference = quads), moved, τ))
    @test hemisphere(far, 1) ≈ hemisphere(P(quads), 1) rtol = 1e-12
    @test abs(sum(far[inner]) / sum(P(apply_lpi(linked, moved, τ))[inner]) - 1) > 1e-3
    # `remake` retains the reference and its model.
    m = remake(changed(2.0); change = 1.0)
    @test m.change == 1.0 && P(apply_lpi(m, quads, τ)) == P(apply_lpi(changed(1.0), quads, τ))
    @test_throws ArgumentError InnerLossError(bubble, 0.0; change = 1.0)
    @test_throws ArgumentError InnerLossError(bubble, 0.0; change = 1.0, reference = [quads; quads[1]])
    @test_throws ArgumentError apply_lpi(changed(1.0; reference = quads[.!inner]), quads, τ)
end

@testset "spread over an ensemble of models" begin
    # On a linear function the changes are the coefficients times the range, and the
    # standard deviation of independent uniform parameters is √Σ(cᵢ wᵢ)²/12.
    ranges = (; a = (1.0, 2.0, 3.0), b = (-0.5, 0.0, 0.5))
    ens = ModelEnsemble(identity, ranges; samples = 400)
    @test length(ens.models) == 1 + 4 + 400 && ens.models[1] == (; a = 2.0, b = 0.0)
    r = ensemble_spread(θ -> 3θ.a + 4θ.b, ens)
    @test r.nominal == 6.0 && r.effects.a == [-3.0 3.0] && r.effects.b == [-2.0 2.0]
    @test r.std ≈ sqrt((3 * 2)^2 / 12 + (4 * 1)^2 / 12) rtol = 0.05
    @test 1.0 <= r.lower <= 3.0 && 9.0 <= r.upper <= 11.0
    # Each parameter has one sample in every stratum of its probability.
    strata(x, lo, hi) = sort(clamp.(floor.(Int, (x .- lo) ./ (hi - lo) .* 400), 0, 399))
    @test strata([θ.a for θ in ens.models[6:end]], 1.0, 3.0) == 0:399
    # An uneven range has its nominal value as the median, and each side is uniform.
    skew = ModelEnsemble(θ -> θ.x, (; x = (0.0, 1.0, 5.0)); samples = 400)
    x = [m for m in skew.models[4:end]]
    @test count(<(1.0), x) == 200
    @test sum(x) / 400 ≈ (0.5 + 3.0) / 2 rtol = 1e-2
    # Alternatives of any type have equal probability, and vector results have one row per
    # component.
    alt = ModelEnsemble((; kind = ["one", "two", "three"], a = (1.0, 2.0, 3.0)); samples = 30) do θ
        θ.kind == "two" ? [10θ.a, 0.0] : [θ.a, 1.0]
    end
    v = ensemble_spread(identity, alt)
    @test v.nominal == [2.0, 1.0] && v.effects.kind == [18.0 0.0; -1.0 0.0] && size(v.samples) == (2, 30)
    @test count(==(0.0), v.samples[2, :]) == 10 && v.lower[2] == 0.0
    @test ensemble_spread(identity, ModelEnsemble(θ -> θ.a, ranges)).std |> isnan
    # The same generator state gives the same ensemble.
    same(k) = ModelEnsemble(identity, ranges; samples = 5, rng = MersenneTwister(k)).models
    @test same(3) == same(3) && same(3) != same(4)
    @test occursin("4 one-at-a-time, and 400 random", sprint(show, ens))
    @test_throws ArgumentError ModelEnsemble(identity, (;))
    @test_throws ArgumentError ModelEnsemble(identity, (; a = (2.0, 1.0, 3.0)))
    @test_throws ArgumentError ModelEnsemble(identity, (; a = 1.0))
    @test_throws ArgumentError ModelEnsemble(identity, (; a = Float64[]))
    @test_throws ArgumentError ensemble_spread(θ -> θ.a > 2 ? [1.0] : [1.0, 2.0], ens)

    # A new closure does not recompile either function (see `test/inference.jl`).
    instances(f, nargs) = sum(m -> count(_ -> true, Base.specializations(m)),
                              Iterators.filter(m -> m.nargs == nargs, methods(f)))
    body = Base.bodyfunction(only(m for m in methods(ModelEnsemble) if !isempty(Base.kwarg_decl(m))))
    count_all() = (sum(m -> count(_ -> true, Base.specializations(m)), methods(body)), instances(ensemble_spread, 3))
    before = count_all()
    ensemble_spread(θ -> 5θ.a, ModelEnsemble(θ -> merge(θ, (; c = 1.0)), ranges; samples = 2))
    @test count_all() == before

    # The nominal values of the bubble ranges are the defaults of the model.
    R = 3.2
    br, m = bubble_parameter_ranges(; radius = R), BubbleAbsorption(; radius = R)
    names = filter(!=(:azimuthal_width), keys(br))
    @test all(k -> br[k][2] ≈ getfield(m, k), names) && all(p -> p[1] < p[2] < p[3], br)

    # Members of a scenario equal evaluations with the same models by hand.
    t = hohlraum(; length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9, h = 0.6, capsule_h = 0.5)
    quads = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in (:inner23, :inner30) ? 3.4 : 5.1)))
             for b in nif_quads(power = 8.0)]
    s = Scenario(t, quads; observe = :capsule, time = 5.0, albedo = :reference)
    b0 = BubbleAbsorption(; radius = 2.875, turn_on = 0.3)
    p2(lpi) = flux_moments(evaluate(remake(s; lpi), quads); lmax = 2)[3]
    sub = (; br.speed, br.opacity)
    rs = ensemble_spread(p2, ModelEnsemble(θ -> remake(b0; θ...), sub))
    @test rs.nominal == p2(b0) && rs.effects.opacity[2] == p2(remake(b0; opacity = br.opacity[3])) - p2(b0)
    @test rs.effects.opacity[1] * rs.effects.opacity[2] < 0      # monotonic in the absorption
end

@testset "an ensemble of hohlraum walls" begin
    wr = wall_parameter_ranges()
    @test all(p -> p[1] <= p[2] <= p[3], wr) && wr.wall_fraction[3] == 1 == gold().emission_exponent
    # The outer spots are near 3 mm, where the motion of the cylinder reduces the response of P2
    # to the outer pointing and isotropic emission increases it.
    τ, motion = 5.5, WallMotion(start = 1.05)
    bubble = BubbleAbsorption(radius = 2.875, turn_on = 0.25, capsule_radius = 0.9)
    aims = Dict(:inner23 => 3.1, :inner30 => 3.6, :outer44 => 5.7, :outer50 => 5.5)
    quads = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * aims[b.group])) for b in nif_quads(power = 8.0)]
    moved = [b.group in (:outer44, :outer50) ? remake(b; aim = 0.98 .* b.aim) : b for b in quads]
    function build(θ)
        wall = remake(motion; fraction = θ.wall_fraction)
        target = moving_hohlraum(wall; radius = 2.875, length = 10.1, capsule_radius = 0.9, h = 0.6, capsule_h = 0.4,
                                 wall = gold(; albedo = 0.8, emission_exponent = θ.emission_exponent))(τ)
        return Scenario(target, quads; observe = :capsule, time = τ, lpi = remake(bubble; wall), albedo = :reference)
    end
    p2(s, beams) = (m = flux_moments(evaluate(s, beams); lmax = 2); 100 * m[3] / m[1])
    r = ensemble_spread(s -> p2(s, moved) - p2(s, quads), ModelEnsemble(build, wr))
    # The member with zero displacement equals a scenario with a fixed wall.
    fixed = hohlraum(; radius = 2.875, length = 10.1, capsule_radius = 0.9, h = 0.6, capsule_h = 0.4,
                     wall = gold(; albedo = 0.8, emission_exponent = 0.6))
    s = Scenario(fixed, quads; observe = :capsule, time = τ, lpi = bubble, albedo = :reference)
    @test r.nominal + r.effects.wall_fraction[1] ≈ p2(s, moved) - p2(s, quads) rtol = 1e-9
    @test r.nominal < 0 && r.effects.wall_fraction[1] < 0 < r.effects.wall_fraction[2]
    @test r.effects.emission_exponent[1] < 0 < r.effects.emission_exponent[2]
end
