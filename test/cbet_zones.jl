using Briareus, ForwardDiff, Test

@testset "two-zone CBET" begin
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in (:inner23, :inner30) ? 3.3 : 5.0)))
         for b in nif_quads()]
    inner = (:inner23, :inner30)
    out = CBET(leh_z = 5.55, mach = 2.0, multiplier = 0.1, clamp = nothing)
    ins = CBET(leh_z = 4.55, mach = 0.0, clamp = nothing)
    two = TwoZoneCBET(out, ins)
    r(m, dl) = receiver_ratio(m, q, dl; receivers = inner)
    # Without flow or detuning there is no transfer.
    @test r(ins, 0.0) ≈ 1 atol = 1e-12
    # Supersonic outflow by itself moves power from the inner to the outer cones, and inflow
    # (negative Mach) moves it the other way.
    @test r(out, 0.0) < 0.98
    @test r(CBET(leh_z = 5.55, mach = -2.0, multiplier = 0.1, clamp = nothing), 0.0) > 1.02
    # inside, the red-detuned inner cones gain
    @test r(ins, 0.5) > 1.02
    # With two zones, Δλ = 0 still transfers power, net from inner to outer, and detuning
    # reverses the transfer.
    @test r(two, 0.0) ≈ r(out, 0.0) rtol = 1e-12
    @test r(two, 0.0) < 0.98
    @test r(two, 1.0) > 1.02
    # the zones apply in the order the beams meet them; power is conserved
    shifted = [remake(b; dlambda = b.group in inner ? 0.6 : 0.0) for b in q]
    eff = apply_lpi(two, shifted, 5.0)
    @test [b.power for b in eff] == [b.power for b in apply_lpi(ins, apply_lpi(out, shifted, 5.0), 5.0)]
    @test sum(b.power for b in eff) ≈ sum(b.power for b in shifted) rtol = 1e-12
    kz = TwoZoneCBET(leh_z = 5.05, offset = 0.5, inside = (multiplier = 0.5,))
    @test kz.outside.leh_z ≈ 5.55 && kz.inside.leh_z ≈ 4.55
    @test kz.outside.mach == 2.0 && kz.inside.mach == 0.0 && kz.inside.multiplier == 0.5
    @test TwoZoneCBET(leh_z = t -> 5.0 + t, offset = 0.5).inside.leh_z(1.0) ≈ 5.5
    # forward-mode gradients through both zones, including a plasma-state table
    function obj(x)
        m = TwoZoneCBET(CBET(leh_z = 5.55, mach = x[1], multiplier = x[2],
                             Te = ([0.0, 10.0], [x[3], x[3] + 2000])),
                        CBET(leh_z = 4.55, mach = x[4], multiplier = x[5]))
        return sum(b.power^2 for b in apply_lpi(m, shifted, 5.0) if b.group in inner)
    end
    x = [1.8, 0.1, 4000.0, 0.2, 0.9]
    g = ForwardDiff.gradient(obj, x)
    hs = [1e-6, 1e-6, 1e-2, 1e-6, 1e-6]
    fd = [(obj(x .+ hs[i] .* (1:5 .== i)) - obj(x .- hs[i] .* (1:5 .== i))) / 2hs[i] for i in 1:5]
    @test g ≈ fd rtol = 1e-5
    @test all(abs.(g) .> 0)
    # multi-epoch calibration recovers a known outside multiplier and a shared Te history
    # from synthetic cone fractions
    truth = TwoZoneCBET(leh_z = 5.05, outside = (multiplier = 0.1, clamp = nothing,
                                                 Te = ([0.0, 10.0], [3000.0, 6000.0])),
                        inside = (clamp = nothing, Te = ([0.0, 10.0], [3000.0, 6000.0])))
    beams_at(t) = [remake(b; power = b.power * (1 + 0.1t)) for b in shifted]
    frac(m, t) = (e = apply_lpi(m, beams_at(t), t);
                  sum(b.power for b in e if b.group in inner) / sum(b.power for b in e))
    data = [(t, frac(truth, t)) for t in 0.0:2.0:10.0]
    start = TwoZoneCBET(leh_z = 5.05, outside = (multiplier = 0.2, clamp = nothing,
                                                 Te = ([0.0, 10.0], [4000.0, 4000.0])),
                        inside = (clamp = nothing, Te = ([0.0, 10.0], [4000.0, 4000.0])))
    fitted, res = calibrate_cbet(start, beams_at, data; receivers = inner,
                                 fit = ((:outside, :multiplier), (:both, :Te)))
    @test fitted.outside.multiplier ≈ 0.1 rtol = 1e-3
    @test fitted.inside.Te[2] ≈ [3000.0, 6000.0] rtol = 1e-3
    @test fitted.outside.Te[2] == fitted.inside.Te[2]
    @test fitted.inside.multiplier == 1.0                     # not fitted
    @test_throws ArgumentError calibrate_cbet(start, beams_at, data; receivers = inner,
                                              fit = ((:outside, :length),))
    # A joint multi-shot calibration on two shots with different powers, detunings and
    # timing (the second 0.5 ns early) recovers one model. The penalty enters the loss.
    isin2(b) = b.group in inner
    shot2(t) = [remake(b; power = b.power * (1 + 0.15t), dlambda = isin2(b) ? 0.4 : 0.0) for b in shifted]
    frac2(m, t, d) = (e = apply_lpi(m, shot2(t), t - d);
                      sum(b.power for b in e if b.group in inner) / sum(b.power for b in e))
    shots = [(; beams_at, data), (; beams_at = shot2, data = [(t, frac2(truth, t, -0.5)) for t in 0.0:2.0:10.0], delay = -0.5)]
    jfit, jres = calibrate_cbet(start, shots; receivers = inner, fit = ((:outside, :multiplier), (:both, :Te)))
    @test jfit.outside.multiplier ≈ 0.1 rtol = 1e-3
    @test jfit.inside.Te[2] ≈ [3000.0, 6000.0] rtol = 1e-3
    loss = Briareus._joint_loss(shots, inner, m -> 0.25)
    @test loss(truth) ≈ 0.25 atol = 1e-12
    @test Briareus._joint_loss(shots, inner, nothing)(start) > 1e-6
end

@testset "CBET saturation, clamp schedule and Δλ null" begin
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in (:inner23, :inner30) ? 3.3 : 5.0)),
                dlambda = b.group in (:inner23, :inner30) ? 0.5 : 0.0) for b in nif_quads()]
    inner = (:inner23, :inner30)
    P(m) = sum(b.power for b in apply_lpi(m, q, 0.0) if b.group in inner)
    lin = P(CBET(leh_z = 5.05, clamp = nothing))
    # The hard minimum has no effect while δn stays below the clamp, where the result is the
    # linear theory up to summation order. It never gives less transfer than the smooth
    # factor.
    @test P(CBET(leh_z = 5.05, clamp = 1.0, saturation = :min)) ≈ lin rtol = 1e-12
    @test P(CBET(leh_z = 5.05, clamp = 1.0)) != lin
    P0 = sum(b.power for b in q if b.group in inner)
    for c in (1e-4, 3e-4, 1e-3)
        hard, smooth = P(CBET(leh_z = 5.05, clamp = c, saturation = :min)), P(CBET(leh_z = 5.05, clamp = c))
        @test 0 < abs(smooth - P0) < abs(hard - P0) < abs(lin - P0)
    end
    @test_throws ArgumentError P(CBET(leh_z = 5.05, saturation = :hard))
    # forward-mode gradients through the hard clamp
    g = ForwardDiff.derivative(c -> sum(b.power for b in apply_lpi(CBET(leh_z = 5.05, clamp = c, saturation = :min), q, 0.0)
                                        if b.group in inner), 3e-4)
    h = 1e-9
    fd = (P(CBET(leh_z = 5.05, clamp = 3e-4 + h, saturation = :min)) -
          P(CBET(leh_z = 5.05, clamp = 3e-4 - h, saturation = :min))) / 2h
    @test g ≈ fd rtol = 1e-4
    # For the pulse-driven clamp schedule, the knee of the rise is at 4.1 ns on the
    # delivered pulse of N221204 and at 4.0 ns on the degraded inputs of PRE 109 Fig. 9. The
    # HYDRA deck switches from 0.002 to 0.0075 at 3.9–4.1 ns.
    p = n221204_pulse()
    @test pulse_rise((p.t, p.power)) ≈ 4.11 atol = 0.03
    f9 = n221204_fig9()
    @test pulse_rise((f9.t, (f9.p44_in .+ f9.p50_in) ./ (1 .- f9.cf_in))) ≈ 4.0 atol = 0.06
    @test pulse_rise(PulseShape([0.0, 1.0, 2.0], [0.0, 0.0, 10.0])) ≈ 1.0      # the knee
    @test pulse_rise(PulseShape([0.0, 1.0, 2.0], [0.0, 0.0, 10.0])) ≈
          pulse_rise(PulseShape([0.0, 1.0, 2.0], [0.0, 0.0, 3.0])) rtol = 1e-12    # scale-free
    sch = cbet_clamp_schedule((p.t, p.power))
    @test sch[2] == [0.002, 0.0075]
    @test sch[1] ≈ [4.01, 4.21] atol = 0.03
    m = CBET(leh_z = 5.05, clamp = sch)
    @test Briareus._tvalue(m.clamp, 1.0) == 0.002 && Briareus._tvalue(m.clamp, 8.0) == 0.0075
    # the Δλ null: where the two-zone model leaves the inner power unchanged
    two = TwoZoneCBET(leh_z = 5.05, outside = (multiplier = 0.1, clamp = nothing), inside = (clamp = nothing,))
    d0 = cbet_null(two, q, 0.0; receivers = inner)
    @test 0 < d0 < 1.5
    @test receiver_ratio(two, q, d0; receivers = inner) ≈ 1 atol = 1e-4
    @test isnan(cbet_null(two, q, 0.0; receivers = inner, lo = 0.0, hi = d0 / 2))
end

@testset "ray-bypass CBET" begin
    inner = (:inner23, :inner30)
    groups = (:inner23, :inner30, :outer44, :outer50)
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in inner ? 3.3 : 5.0)),
                dlambda = b.group in inner ? 0.5 : 0.0) for b in nif_quads()]
    totals(bs) = [sum(b.power for b in bs if b.group === g) for g in groups]
    @test_throws ArgumentError RayBypass(cell = 0)
    @test_throws ArgumentError RayBypass(normalize = :cone)
    @test_throws ArgumentError RayBypass(nsteps = 0)
    @test_throws ArgumentError RayBypass(rtol = 0)
    hard = CBET(leh_z = 5.05, clamp = 3e-4, saturation = :min)
    hb = ray_bypass(hard)
    @test hard.bypass === nothing && hb.bypass == RayBypass() && ray_bypass(hb, nothing).bypass === nothing
    two = ray_bypass(TwoZoneCBET(leh_z = 5.05, outside = (multiplier = 0.1, clamp = 3e-4, saturation = :min),
                                 inside = (clamp = 3e-4, saturation = :min)))
    @test two.outside.bypass isa RayBypass && two.inside.bypass isa RayBypass
    # Power is conserved, and each cone gains or loses what it does in the reduced model,
    # with a hard clamp and with linear gain. In two zones the inside zone receives beams
    # that the outside zone redistributed, so the totals depart from the reduced model's
    # by a small amount.
    for m in (hard, CBET(leh_z = 5.05, clamp = nothing, multiplier = 0.3))
        r1, rb = apply_lpi(m, q, 0.0), apply_lpi(ray_bypass(m), q, 0.0)
        Δ1, Δb = totals(r1) .- totals(q), totals(rb) .- totals(q)
        @test sum(b.power for b in rb) ≈ sum(b.power for b in q) rtol = 1e-12
        @test maximum(abs.(Δb .- Δ1)) < 1e-4 * maximum(abs.(Δ1))
    end
    t1, tb = totals(apply_lpi(ray_bypass(two, nothing), q, 0.0)), totals(apply_lpi(two, q, 0.0))
    @test maximum(abs.(tb .- t1)) < 0.01 * maximum(abs.(t1 .- totals(q)))
    # At the default gain the overlaps carry the exchange of the reduced model, 88 TW into
    # the 50° cone, and unscaled overlaps exchange less. At twice the gain the reduced
    # model moves 60 of the 64 TW of the 23.5° cone, which the overlaps cannot carry, so
    # the cones exchange less (139 against 158 TW), and unscaled overlaps less still.
    smooth = CBET(leh_z = 5.05)
    Δ1 = totals(apply_lpi(smooth, q, 0.0)) .- totals(q)
    Δb = totals(apply_lpi(ray_bypass(smooth), q, 0.0)) .- totals(q)
    Δn = totals(apply_lpi(ray_bypass(smooth, RayBypass(normalize = :none)), q, 0.0)) .- totals(q)
    @test abs(Δn[4]) < abs(Δb[4]) && isapprox(Δb[4], Δ1[4]; rtol = 1e-4)
    double = CBET(leh_z = 5.05, multiplier = 2.0)
    Δ1 = totals(apply_lpi(double, q, 0.0)) .- totals(q)
    Δb = totals(apply_lpi(ray_bypass(double), q, 0.0)) .- totals(q)
    Δn = totals(apply_lpi(ray_bypass(double, RayBypass(normalize = :none)), q, 0.0)) .- totals(q)
    @test abs(Δn[4]) < abs(Δb[4]) < 0.95 * abs(Δ1[4])
    # the same powers for every thread count
    @test [b.power for b in Briareus._apply_cbet(hb, q, 0.0, true)] == [b.power for b in Briareus._apply_cbet(hb, q, 0.0, false)]
    # The reduced model gives every quad of a cone the same exchange. A 23.5° quad aimed 1 mm
    # to the side overlaps the outer beams less at the LEH, and keeps more of its power.
    i = findfirst(b -> b.group === :inner23 && b.port[3] > 0, q)
    moved = [j == i ? remake(b; aim = b.aim .+ (1.0, 0.0, 0.0)) : b for (j, b) in enumerate(q)]
    cone(r) = [b.power for b in r if b.group === :inner23 && b.port[3] > 0]
    p1, pb = cone(apply_lpi(hard, moved, 0.0)), cone(apply_lpi(hb, moved, 0.0))
    @test (maximum(p1) - minimum(p1)) / sum(p1) < 1e-3
    @test pb[1] > 1.2 * maximum(pb[2:end])
    # A finer grid and the VisRad profile give nearly the same powers. The profile on
    # the plane is checked against a closed form in aperture.jl.
    pf = cone(apply_lpi(ray_bypass(hard, RayBypass(cell = 0.05)), moved, 0.0))
    pc = cone(apply_lpi(ray_bypass(hard, RayBypass(profile = VisRadProfile())), moved, 0.0))
    @test RayBypass().profile === nothing
    @test pf ≈ pb rtol = 2e-3
    @test pc ≈ pb rtol = 2e-2
    # A donor cannot lose the power of its rays that miss the receiver: at a gain that
    # empties it in the reduced model, it keeps most of its power.
    pair = [q[findfirst(b -> b.group === :outer50 && b.port[3] > 0, q)], moved[i]]
    strong = CBET(leh_z = 5.05, clamp = nothing, multiplier = 50.0)
    @test apply_lpi(strong, pair, 0.0)[2].power < 1e-3 * pair[2].power
    @test apply_lpi(ray_bypass(strong, RayBypass(normalize = :none)), pair, 0.0)[2].power > 0.5 * pair[2].power
    # forward-mode derivative through the matched exchange, against central differences
    f(c) = sum(b.power for b in apply_lpi(ray_bypass(CBET(leh_z = 5.05, clamp = c, saturation = :min),
                                                    RayBypass(rtol = 1e-10)), moved, 0.0) if b.group === :inner23)
    h = 1e-9
    @test ForwardDiff.derivative(f, 3e-4) ≈ (f(3e-4 + h) - f(3e-4 - h)) / 2h rtol = 1e-6
    # The factors take the derivatives of the solution, not of the iteration: at the
    # default rtol the derivative agrees with central differences to the accuracy of rtol.
    fd(c) = sum(b.power for b in apply_lpi(ray_bypass(CBET(leh_z = 5.05, clamp = c, saturation = :min)), moved, 0.0)
                if b.group === :inner23)
    @test ForwardDiff.derivative(fd, 3e-4) ≈ (fd(3e-4 * (1 + 1e-7)) - fd(3e-4 * (1 - 1e-7))) / 6e-11 rtol = 1e-4
    # Reference normalization: the factors are those of the reference pointing, so that at
    # it the powers are those of `:group`, and a moved quad changes the cone totals too.
    @test_throws ArgumentError RayBypass(normalize = :reference)
    @test_throws ArgumentError RayBypass(reference = q, normalize = :group)
    rr = RayBypass(reference = q)
    @test rr.normalize === :reference && rr == RayBypass(reference = q) && rr != RayBypass()
    hr = ray_bypass(hard, rr)
    @test [b.power for b in apply_lpi(hr, q, 0.0)] ≈ [b.power for b in apply_lpi(hb, q, 0.0)] rtol = 1e-12
    t1 = totals(apply_lpi(hard, moved, 0.0))
    @test maximum(abs.(totals(apply_lpi(hb, moved, 0.0)) .- t1)) < 1e-4 * maximum(abs.(t1 .- totals(moved)))   # rtol of the factors
    @test totals(apply_lpi(hr, moved, 0.0))[1] - t1[1] > 0.5
    @test_throws ArgumentError apply_lpi(ray_bypass(hard, RayBypass(reference = q[2:end])), q, 0.0)
    # The derivative of a cone total in an aim: zero under `:group`, and under `:reference`
    # that of central differences to the accuracy of rtol.
    shift(x) = [remake(b; aim = b.aim .+ Briareus.SVector(j == i ? x : zero(x), zero(x), zero(x))) for (j, b) in enumerate(q)]
    ga(m, x) = sum(b.power for b in apply_lpi(m, shift(x), 0.0) if b.group === :inner23)
    @test abs(ForwardDiff.derivative(x -> ga(hb, x), 0.7)) < 1e-12
    @test ForwardDiff.derivative(x -> ga(hr, x), 0.7) ≈ (ga(hr, 0.7 + 1e-5) - ga(hr, 0.7 - 1e-5)) / 2e-5 rtol = 1e-4
end

@testset "volume CBET" begin
    inner = (:inner23, :inner30)
    groups = (:inner23, :inner30, :outer44, :outer50)
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * (b.group in inner ? 3.3 : 5.0)), power = 1.0,
                dlambda = b.group in inner ? 1.0 : 0.0) for b in nif_quads()]
    totals(bs) = [sum(b.power for b in bs if b.group === g) for g in groups]
    two = TwoZoneCBET(leh_z = 5.05, outside = (mach = 1.5, multiplier = 0.15, clamp = 5e-4, saturation = :min),
                      inside = (mach = 0.0, multiplier = 0.7, clamp = 5e-4, saturation = :min))
    @test_throws ArgumentError VolumeCBET(two; cell = 0)
    @test_throws ArgumentError VolumeCBET(two; outside = 0, inside = 0)
    @test_throws ArgumentError VolumeCBET(two; throat = -1)
    @test_throws ArgumentError VolumeCBET(two; normalize = :reference)
    @test_throws ArgumentError VolumeCBET(two; reference = q, normalize = :none)
    @test_throws ArgumentError VolumeCBET(two; normalize = :group)
    vn = VolumeCBET(two; cell = 0.15, dz = 0.1)
    @test_throws ArgumentError apply_lpi(vn, [remake(b; power = ForwardDiff.Dual(1.0, 1.0)) for b in q], 0.0)
    # Unscaled gains: the power is conserved, the inner cones gain and the 44.5° cone loses as
    # in the reduced model (the 50° cone, a weak donor here, can go either way), and the
    # exchange by depth sums to the change of each group.
    r = volume_cbet(vn, q, 0.0)
    Δ1, Δn = totals(apply_lpi(two, q, 0.0)) .- totals(q), totals(r.beams) .- totals(q)
    @test sum(b.power for b in r.beams) ≈ sum(b.power for b in q) rtol = 1e-12
    @test sign.(Δn[1:3]) == sign.(Δ1[1:3])
    @test length(r.exchange) == 2 && size(r.exchange[1]) == (length(r.depth), 4)
    top = [b.port[3] > 0 for b in q]
    Δtop = [sum(b.power - c.power for (b, c, t) in zip(r.beams, q, top) if t && b.group === g) for g in r.groups[1]]
    @test vec(sum(r.exchange[1]; dims = 1)) ≈ Δtop rtol = 1e-10
    @test abs(r.transport) < 0.01
    # At the reference pointing, each cone exchanges as in the reduced model.
    vr = VolumeCBET(two; cell = 0.15, dz = 0.1, reference = q)
    @test maximum(abs.(totals(apply_lpi(vr, q, 0.0)) .- totals(apply_lpi(two, q, 0.0)))) < 1e-3 * maximum(abs.(Δ1))
    # The reduced model gives every quad of a cone the same exchange. A 23.5° quad aimed 1 mm
    # to the side overlaps the outer beams less in the volume and gains less than the
    # aligned quads, and the cone gains less in total.
    i = findfirst(b -> b.group === :inner23 && b.port[3] > 0, q)
    moved = [j == i ? remake(b; aim = b.aim .+ (1.0, 0.0, 0.0)) : b for (j, b) in enumerate(q)]
    rm = volume_cbet(vr, moved, 0.0)
    others = [rm.gain[j] for (j, b) in enumerate(q) if b.group === :inner23 && b.port[3] > 0 && j != i]
    @test minimum(others) > 1.05 && rm.gain[i] - 1 < 0.5 * (minimum(others) - 1)
    @test totals(rm.beams)[1] < totals(apply_lpi(vr, q, 0.0))[1]
    # A beam alone at its LEH passes unchanged.
    lone = [q[i]; [b for b in q if b.port[3] < 0]]
    rl = volume_cbet(vn, lone, 0.0)
    @test rl.gain[1] == 1 && rl.shift[1] == Briareus.SVector(0.0, 0.0) && length(rl.exchange) == 1
    # With a throat between the two plasmas, the inner cones keep the reference calibration.
    # The outer cones (equal Δλ) also exchange inside the LEH plane, where the flow now
    # reaches and where the stagnant zone of the reduced model gives them no exchange to match.
    vt = VolumeCBET(two; cell = 0.15, dz = 0.1, throat = 0.3, reference = q)
    tt, t1 = totals(apply_lpi(vt, q, 0.0)), totals(apply_lpi(two, q, 0.0))
    @test abs(tt[1] + tt[2] - t1[1] - t1[2]) < 1e-3 * maximum(abs.(Δ1))
    @test abs(tt[4] - t1[4]) > 1e-3 * maximum(abs.(Δ1))
    # Linear polarizations (inside region only, where the inner beam gains): a pair polarized
    # normal to both beams couples at the factor 1, more than the smoothed average
    # (1 + cos²θ)/4 ≤ 1/2, and a pair with orthogonal polarizations does not couple.
    a = findfirst(b -> b.group === :inner23 && b.port[3] > 0, q)
    c = findfirst(b -> b.group === :outer50 && b.port[3] > 0, q)
    pair = [q[a], q[c]]
    n12 = normalize(cross(direction(q[a]), direction(q[c])))
    gain(pol) = volume_cbet(VolumeCBET(two; outside = 0, cell = 0.15, dz = 0.1, polarization = pol), pair, 0.0).gain[1]
    g0, gpar = gain(nothing), gain(b -> n12)
    gperp = gain(b -> b.name == q[a].name ? n12 : cross(direction(b), n12))
    @test gpar - 1 > 1.2 * (g0 - 1) > 0      # √ of the gain ratio where the clamp binds, the ratio where not
    @test gperp == 1
    @test_throws ArgumentError gain(b -> direction(b))
end

@testset "Gaussian-overlap CBET" begin
    inner = (:inner23, :inner30)
    groups = (:inner23, :inner30, :outer44, :outer50)
    zl = 5.05
    # every beam axis through the center of its LEH plane
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * zl), dlambda = b.group in inner ? 0.5 : 0.0) for b in nif_quads()]
    pw(bs) = [b.power for b in bs]
    totals(bs) = [sum(b.power for b in bs if b.group === g) for g in groups]
    @test_throws ArgumentError GaussianOverlap(planes = 0)
    @test_throws ArgumentError GaussianOverlap(depth = -1)
    hard = CBET(leh_z = zl, clamp = 3e-4, saturation = :min)
    lin = CBET(leh_z = zl, clamp = nothing, multiplier = 0.3)
    one = GaussianOverlap(planes = 1)
    @test with_overlap(hard).overlap == GaussianOverlap() && with_overlap(with_overlap(hard), nothing).overlap === nothing
    two = with_overlap(TwoZoneCBET(leh_z = zl), one)
    @test two.outside.overlap == one && two.inside.overlap == one
    @test_throws ArgumentError apply_lpi(ray_bypass(with_overlap(hard)), q, 0.0)
    # Axes that meet on the plane couple as in the reduced model (one plane), as does a
    # reference that is the pointing itself. Power is conserved.
    for m in (hard, lin)
        r = pw(apply_lpi(m, q, 0.0))
        @test pw(apply_lpi(with_overlap(m, one), q, 0.0)) ≈ r rtol = 1e-12
        @test pw(apply_lpi(with_overlap(m, GaussianOverlap(reference = q, planes = 1)), q, 0.0)) ≈ r rtol = 1e-12
        @test sum(pw(apply_lpi(with_overlap(m), q, 0.0))) ≈ sum(pw(q)) rtol = 1e-12
    end
    # A 23.5° quad aimed aside overlaps the other cones less on the plane and exchanges
    # less; 10 mm aside it exchanges nothing. The reduced model does not see the aim.
    i = findfirst(b -> b.group === :inner23 && b.port[3] > 0, q)
    aside(d) = [j == i ? remake(b; aim = b.aim .+ (d, 0.0, 0.0)) : b for (j, b) in enumerate(q)]
    ex(m, bs) = apply_lpi(m, bs, 0.0)[i].power - bs[i].power
    @test ex(hard, aside(1.0)) ≈ ex(hard, q) rtol = 1e-12
    @test abs(ex(with_overlap(hard), aside(1.0))) < 0.6 * abs(ex(with_overlap(hard), q))
    @test abs(ex(with_overlap(hard), aside(10.0))) < 1e-12 * q[i].power
    # the same powers for every thread count
    ov = with_overlap(hard)
    @test pw(Briareus._apply_cbet(ov, aside(0.4), 0.0, true)) == pw(Briareus._apply_cbet(ov, aside(0.4), 0.0, false))
    # forward-mode derivative in the aim, against central differences
    f(x) = apply_lpi(ov, aside(x), 0.0)[i].power
    h = 1e-6
    @test abs(ForwardDiff.derivative(f, 0.4)) > 0.1
    @test ForwardDiff.derivative(f, 0.4) ≈ (f(0.4 + h) - f(0.4 - h)) / 2h rtol = 1e-6
    # The plane Gaussian carries the moments of `intensity` on the plane, and the closed
    # forms are its overlap integrals relative to the centered pair.
    b, c = aside(0.3)[i], q[findfirst(x -> x.group === :outer50 && x.port[3] > 0, q)]
    gb, gc = Briareus._plane_gaussian(b, zl), Briareus._plane_gaussian(c, zl)
    hx = 0.01
    xs, ys = range(-3.0, 3.0; step = hx), range(-3.0, 3.0; step = hx)
    W = [intensity(b, Briareus.Vec3(x, y, zl)) for x in xs, y in ys]
    mx = sum(W[k, l] * xs[k] for k in axes(W, 1), l in axes(W, 2)) / sum(W)
    vx = sum(W[k, l] * (xs[k] - mx)^2 for k in axes(W, 1), l in axes(W, 2)) / sum(W)
    @test mx ≈ gb[1] rtol = 1e-3
    @test vx ≈ gb[3] rtol = 1e-3
    N(g, x, y) = (d = g[3] * g[5] - g[4]^2; dx = x - g[1]; dy = y - g[2];
                  exp(-(g[5] * dx^2 - 2g[4] * dx * dy + g[3] * dy^2) / 2d) / (2π * sqrt(d)))
    gc0 = (gb[1], gb[2], gc[3], gc[4], gc[5])          # c centered on b
    ∫(f) = sum(f(x, y) for x in xs, y in ys) * hx^2
    o, s = Briareus._gauss_overlap(gb, gc)
    @test o ≈ ∫((x, y) -> N(gb, x, y) * N(gc, x, y)) / ∫((x, y) -> N(gb, x, y) * N(gc0, x, y)) rtol = 1e-6
    @test s ≈ ∫((x, y) -> sqrt(N(gb, x, y) * N(gc, x, y))) / ∫((x, y) -> sqrt(N(gb, x, y) * N(gc0, x, y))) rtol = 1e-6
    # With a reference, the factors average 1 over each pair of cones at the reference
    # pointing (here with unit gains), and the moved quad's factors fall.
    top = [k for (k, x) in enumerate(q) if x.port[3] > 0]
    bs = q[top]
    fK, _ = Briareus._overlap_factors(ones(length(bs), length(bs)), bs, GaussianOverlap(reference = bs), zl)
    pairs(g1, g2) = [(p, r) for p in eachindex(bs), r in eachindex(bs) if p < r && minmax(bs[p].group, bs[r].group) == minmax(g1, g2)]
    @test sum(fK[p, r] for (p, r) in pairs(:inner23, :outer50)) / length(pairs(:inner23, :outer50)) ≈ 1 rtol = 1e-12
    co = cbet_overlap(with_overlap(hard, GaussianOverlap(reference = q)), aside(0.5), 0.0)
    o50 = findfirst(x -> x.group === :outer50 && x.port[3] > 0, q)
    @test co.linear[i, o50] < co.clamped[i, o50] < 1
    @test co.linear[i, findfirst(x -> x.port[3] < 0, q)] == 0
    @test cbet_overlap(two, q, 0.0).inside.linear ≈ cbet_overlap(two.inside, q, 0.0).linear rtol = 1e-14
end

@testset "N221204 CBET calibration (PRE 109 Fig. 9)" begin
    fig9 = n221204_fig9()
    @test fig9.t[1] ≈ 0.7 && fig9.t[end] ≈ 9.0 && length(fig9.t) == 84
    k = argmin(abs.(fig9.t .- 5.6))
    @test 0.33 < fig9.cf_in[k] < 0.34 && 0.63 < fig9.cf_post[k] < 0.67
    # Fig. 9a and 9b agree: per-cone powers give the plotted cone fraction at peak
    cfa = (fig9.p23_post[k] + fig9.p30_post[k]) /
          (fig9.p23_post[k] + fig9.p30_post[k] + fig9.p44_post[k] + fig9.p50_post[k])
    @test cfa ≈ fig9.cf_post[k] atol = 0.02
    base = [remake(b; dlambda = b.group in (:inner23, :inner30) ? 2.75 / 3 : 0.0)
            for b in hybride_mock_pointing(nif_beams())]
    m = n221204_cbet()
    isin(b) = b.group in (:inner23, :inner30)
    cfr(x) = sum(b.power for b in x if isin(b)) / sum(b.power for b in x)
    # the calibrated model reproduces Fig. 9b over 0.8–8.4 ns within the fit's stated
    # error (rms 0.016, worst 0.041 at 8.4 ns; digitization ±0.01)
    ts = 0.8:0.2:8.4
    res = map(ts) do t
        bs = n221204_fig9_beams(base, fig9, t)
        i = argmin(abs.(fig9.t .- t))
        @test cfr(bs) ≈ fig9.cf_in[i] rtol = 1e-12
        return cfr(apply_lpi(m, bs, t)) - fig9.cf_post[i]
    end
    @test sqrt(sum(abs2, res) / length(res)) < 0.02
    @test maximum(abs, res) < 0.045
    @test all(abs(res[findfirst(≈(t), ts)]) < 0.03 for t in (2.0, 3.0, 5.6, 7.0, 8.0))
    # This is not fitted: the 44° cone gives up more than the 50° cone at peak, as in
    # Fig. 9a.
    bs = n221204_fig9_beams(base, fig9, fig9.t[k])
    e = apply_lpi(m, bs, fig9.t[k])
    ratio(g) = sum(b.power for b in e if b.group === g) / sum(b.power for b in bs if b.group === g)
    @test ratio(:outer44) ≈ fig9.p44_post[k] / fig9.p44_in[k] atol = 0.05
    @test ratio(:outer50) ≈ fig9.p50_post[k] / fig9.p50_in[k] atol = 0.05
    @test ratio(:outer44) < ratio(:outer50)
    # Δλ = 0 moves power the other way (the outside zone's flow)
    cf0 = cfr(apply_lpi(m, [remake(b; dlambda = 0.0) for b in bs], fig9.t[k]))
    @test cf0 < fig9.cf_in[k] - 0.1
end

@testset "HYBRID-E multi-shot CBET data" begin
    a, b, f1, k22 = n221204_fig9(), n220919_fig9(), pre109_fig1(), n210808_fig1()
    at(tab, c, t) = getfield(tab, c)[argmin(abs.(tab.t .- t))]
    # N220919 (Fig. 9, black): same peak input cone fraction as N221204, slightly less
    # transfer at 2.5 Å; its curves end at 7.4 ns
    @test maximum(b.t) ≈ 7.4 && all(isnan, b.cf_post[b.t .> 7.45])
    @test at(b, :cf_in, 5.6) ≈ at(a, :cf_in, 5.6) atol = 0.01
    @test 0 < at(a, :cf_post, 5.6) - at(b, :cf_post, 5.6) < 0.03
    @test at(b, :cf_in, 3.4) < at(a, :cf_in, 3.4) - 0.02          # lower rise cone fraction
    @test all(x -> x in ("v", "p", "m", "i", "c", "h", ""), b.f_cf_post)
    # PRE 109 Fig. 1e reproduces Fig. 9b's N221204 curves (two rasters) to 0.01
    for t in (2.0, 3.4, 5.6, 7.0)
        @test at(f1, :cf_post_n221204, t) ≈ at(a, :cf_post, t) atol = 0.01
        @test at(f1, :cf_in_n210808, t) ≈ at(k22, :cf_in, t) atol = 0.01   # same incident pulse
    end
    # N210808 at 1.8 Å: less transfer than N221204 at 2.75 Å, but only ~0.05 at peak start
    d = at(a, :cf_post, 5.6) - at(f1, :cf_post_n210808, 5.6)
    @test 0.02 < d < 0.08
    # the two papers' N210808 post-CBET curves differ (different HYDRA runs)
    @test at(k22, :cf_post, 3.4) - at(f1, :cf_post_n210808, 3.4) > 0.05
    # PRE 106 Fig. 1d per-cone powers reproduce its Fig. 1e cone fraction at peak
    k = argmin(abs.(k22.t .- 5.6))
    cfa = (k22.p23_post[k] + k22.p30_post[k]) / (k22.p23_post[k] + k22.p30_post[k] + k22.p44_post[k] + k22.p50_post[k])
    @test cfa ≈ k22.cf_post[k] atol = 0.02
    s = hybride_shots()
    @test s.shot == ["N210808", "N220919", "N221204", "N230729"]
    @test s.dlambda == [1.8, 2.5, 2.75, 2.9]
    @test s.hs_p2[2] ≈ -10.8 && isnan(s.u_hs_p2[4]) && s.clamp_peak[3] == 0.0075
end

@testset "PRE 109 Fig. 10 capsule flux P2/P0" begin
    f = n221204_fig10()
    @test keys(f) == (:t, :n210808, :u210808, :n220919, :u220919, :n221204, :u221204)
    @test all(length(c) == length(f.t) for c in f) && length(f.t) > 80
    @test issorted(f.t; lt = <=) && f.t[1] ≈ 0.8 && f.t[end] ≈ 8.9
    @test all(0 < u <= 0.015 for u in (f.u210808..., f.u220919..., f.u221204...))
    # N221204's minimum: −0.17 near 5.5 ns, deeper than the other two shots'
    k = argmin(f.n221204)
    @test f.n221204[k] ≈ -0.173 atol = 0.005
    @test 5.45 < f.t[k] < 5.7
    @test minimum(f.n220919) ≈ -0.149 atol = 0.005
    @test minimum(f.n210808) > f.n221204[k] + 0.02
    # foot near zero, late positive swing
    foot = 1.0 .<= f.t .<= 3.0
    @test all(abs.(f.n221204[foot]) .< 0.02)
    @test f.n221204[findfirst(≈(8.0), f.t)] ≈ 0.095 atol = 0.01
    @test maximum(f.n220919) ≈ 0.153 atol = 0.005
end

@testset "joint HYBRID-E CBET calibration (hybride_cbet)" begin
    base = hybride_mock_pointing(nif_beams())
    isin(b) = b.group in (:inner23, :inner30)
    cfr(x) = sum(b.power for b in x if isin(b)) / sum(b.power for b in x)
    k22, f1 = n210808_fig1(), pre109_fig1()
    at(c, t) = (i = argmin(abs.(k22.t .- t)); abs(k22.t[i] - t) < 0.051 ? c[i] : NaN)
    t808 = (t = f1.t, cf_in = f1.cf_in_n210808, cf_post = f1.cf_post_n210808,
            p44_in = [at(k22.p44_in, t) for t in f1.t], p50_in = [at(k22.p50_in, t) for t in f1.t])
    total(tab) = (ok = isfinite.(tab.cf_in) .& isfinite.(tab.p44_in) .& isfinite.(tab.p50_in);
                  (tab.t[ok], ((tab.p44_in .+ tab.p50_in) ./ (1 .- tab.cf_in))[ok]))
    ref = n221204_fig9()
    m = hybride_cbet()
    function rmsres(tab, dλ)
        delay = pulse_rise(total(tab)) - pulse_rise(total(ref))
        r = Float64[]
        for t in 0.8:0.2:8.4
            i = argmin(abs.(tab.t .- t))
            (abs(tab.t[i] - t) < 0.051 && all(isfinite, (tab.cf_post[i], tab.cf_in[i], tab.p44_in[i], tab.p50_in[i]))) || continue
            bs = [remake(b; dlambda = isin(b) ? dλ / 3 : 0.0) for b in n221204_fig9_beams(base, tab, t)]
            push!(r, cfr(apply_lpi(m, bs, t - delay)) - tab.cf_post[i])
        end
        return sqrt(sum(abs2, r) / length(r))
    end
    # the joint fit's stated cone-fraction rms per shot (0.027 / 0.016 / 0.047)
    @test rmsres(ref, 2.75) < 0.03
    @test rmsres(n220919_fig9(), 2.5) < 0.02
    @test rmsres(t808, 1.8) < 0.05
    # the Δλ null at peak inside (or at the edge of) NC24's 1–1.55 Å
    bs = [remake(b; dlambda = 0.0) for b in n221204_fig9_beams(base, ref, 5.6)]
    @test 0.85 < 3cbet_null(m, bs, 5.6; receivers = (:inner23, :inner30)) < 1.1
    # hard clamp, binding at peak; delay shifts the time tables
    @test m.inside.saturation === :min && m.inside.clamp[2][2] < 1e-3
    d = hybride_cbet(delay = -0.2)
    @test d.inside.Te[1] ≈ m.inside.Te[1] .- 0.2 && d.outside.clamp[1] ≈ m.outside.clamp[1] .- 0.2
    # the same fit with the null at I-Raum's ≤ 0.5 Å (0.024 / 0.016 / 0.028): better on
    # every shot, null 0.24 Å at peak, Te within the bound
    m = hybride_cbet_iraum()
    @test rmsres(ref, 2.75) < 0.026
    @test rmsres(n220919_fig9(), 2.5) < 0.017
    @test rmsres(t808, 1.8) < 0.03
    @test 0.15 < 3cbet_null(m, bs, 5.6; receivers = (:inner23, :inner30)) < 0.5
    @test maximum(m.inside.Te[2]) <= 5500 && m.outside.Te === m.inside.Te
end
