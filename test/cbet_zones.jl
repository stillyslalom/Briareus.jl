using Briareus, ForwardDiff, Test

@testset "CBET against closed forms" begin
    qe, me, mp, ε0, c0 = 1.602176634e-19, 9.1093837015e-31, 1.67262192369e-27, 8.8541878128e-12, 2.99792458e8
    # Cold protons and static electrons give χi = −ω_pi²/ω² and χe = 1/(kλ_De)², so the
    # ion-acoustic resonance lies at ω² = k²c_s² (1/(1 + k²λ_De²) + 3Ti/Te).
    nc = ε0 * me * (2π * c0 / 0.351e-6)^2 / qe^2
    ne, Te, Ti = 0.06nc, 3000.0, 1.0
    k = 2 * (2π / 0.351e-6) * sqrt(1 - 0.06) * sind(10)
    kλ2 = k^2 * ε0 * Te / (ne * qe)
    ωres = k * sqrt(Te * qe / (1.008mp)) * sqrt(1 / (1 + kλ2) + 3Ti / Te)
    ωs = range(0.98ωres, 1.02ωres; length = 4001)
    imΓ = [abs(imag(cbet_coupling(ω, k, 0.0; ne, Te, Ti, ions = [(1.0, 1.0, 1.008)]))) for ω in ωs]
    @test ωs[argmax(imΓ)] ≈ ωres rtol = 1e-3
    # The gain constant follows from SI units. A pump of intensity I and linear polarization
    # has |a|² = 2e²I/(ε₀ mₑ² c³ ω²), and the gain rate per unit pump intensity is
    # k₀ sin²(θ/2) |Im Γ| |a|²/I, with the vacuum wavenumber k₀.
    mk(name, θ, φ, dλ, P; a = 0.5, order = 4.0, fnumber = 8.0) =
        Beam(name; theta = float(θ), phi = float(φ), power = float(P), dlambda = float(dλ), fnumber,
             spot = SuperGaussianSpot(a; order), aim = (0.0, 0.0, 5.0))
    b, c = mk("b", 23.5, 0, 1.0, 2.0), mk("c", 50.0, 180, 0.0, 5.0)
    par = CBET(leh_z = 5.0, mach = 0.0, clamp = nothing, polarization = :parallel)
    pl = cbet_plasma(par, 0.351, 0.0)
    ωb, ωc = 2π * c0 / (wavelength(b) * 1e-6), 2π * c0 / (wavelength(c) * 1e-6)
    kb, kc = ωb / c0 * sqrt(1 - pl.ne / (ε0 * me * ωb^2 / qe^2)), ωc / c0 * sqrt(1 - pl.ne / (ε0 * me * ωc^2 / qe^2))
    Γ = cbet_coupling(ωb - ωc, norm(kb * direction(b) - kc * direction(c)), 0.0; pl.ne, pl.Te, pl.Ti, pl.ions)
    sin2h = (1 - dot(direction(b), direction(c))) / 2
    gSI = 2π / 0.351e-6 * sin2h * (-imag(Γ)) * 2qe^2 / (ε0 * me^2 * c0^3 * (2π * c0 / 0.351e-6)^2)   # 1/m per W/m²
    @test cbet_gain(par, b, c) ≈ gSI * 1e-3 * 1e18 rtol = 2e-3
    @test cbet_gain(par, b, c) > 0                           # the redder beam gains
    # The reduced exchange of two beams, dP_b/dτ = K P_b P_c at constant P_b + P_c, is a
    # logistic curve. K is the gain times the interaction length over the mean area.
    function pairK(m)
        g, D = Briareus._cbet_pair(m, b, c, 0.0)
        (wb, Ab), (wc, Ac) = Briareus._beam_at_plane(b, 5.0), Briareus._beam_at_plane(c, 5.0)
        ℓ = min(m.length, (wb + wc) / 2 / sqrt(1 - dot(direction(b), direction(c))^2))
        return g * ℓ / sqrt(Ab * Ac), D, sqrt(Ab * Ac)
    end
    Pt = b.power + c.power
    logistic(m) = (K = pairK(m)[1]; b.power * Pt * exp(K * Pt) / (c.power + b.power * exp(K * Pt)))
    lin(mult) = CBET(leh_z = 5.0, mach = 0.0, clamp = nothing, multiplier = mult)
    @test all(isapprox(apply_lpi(lin(s), [b, c])[1].power, logistic(lin(s)); rtol = 1e-10) for s in (1.0, 5.0))
    @test apply_lpi(lin(20.0), [b, c])[1].power ≈ logistic(lin(20.0)) rtol = 1e-8        # beam b reaches 3.05 TW
    @test logistic(lin(20.0)) > 1.5 * b.power
    # Where a hard clamp binds along the whole exchange, dP_b/dτ = κ √(P_b P_c) with
    # κ = K clamp Ā / D, and P_b = (P_b + P_c) sin²(φ₀ + κ/2).
    hard = CBET(leh_z = 5.0, mach = 0.0, clamp = 1e-4, saturation = :min)
    K, D, Ā = pairK(hard)
    @test ion_wave_amplitude(hard, b, c) > 5 * 1e-4
    @test apply_lpi(hard, [b, c])[1].power ≈ Pt * sin(asin(sqrt(b.power / Pt)) + K * 1e-4 * Ā / 2D)^2 rtol = 1e-12
    # Two flat round beams crossing in a uniform plasma, without a clamp (the problem of
    # McKinstrie et al., Phys. Plasmas 3, 2686 (1996)). In a plane that contains both
    # beam directions, with ξ and η the path lengths of the two beams inside the
    # overlap, ∂I₁/∂ξ = g I₁ I₂ and ∂I₂/∂η = −g I₁ I₂ have the solution
    # I₁ = I₁₀ e^{aξ}/D and I₂ = I₂₀ e^{−bη}/D, where D = e^{aξ} + e^{−bη} − e^{aξ−bη},
    # a = g I₂₀, and b = g I₁₀. Beam 1 then leaves a slice of chord lengths L₁ and L₂ with
    # the power sin θ (I₁₀/b) ln(1 + e^{aL₁}(e^{bL₂} − 1)) per unit height, which is
    # integrated here over the chords of the two round beams.
    f1 = mk("in", 23.5, 0, 1.0, 2.0; order = 4000.0, fnumber = 1e4)
    f2 = mk("out", 50.0, 180, 0.0, 5.0; a = 0.4, order = 4000.0, fnumber = 1e4)
    function crossed(z)
        g = cbet_gain(z, f1, f2)
        sinθ = sqrt(1 - dot(direction(f1), direction(f2))^2)
        a1, a2 = f1.spot.a, f2.spot.a
        I1, I2 = f1.power / (π * a1^2), f2.power / (π * a2^2)
        ym = min(a1, a2)
        function gained(t)                                   # per unit t, with y = ym sin t
            y = ym * sin(t)
            L1, L2 = 2sqrt(max(a2^2 - y^2, 0.0)) / sinθ, 2sqrt(max(a1^2 - y^2, 0.0)) / sinθ
            out = sinθ / g * log1p(exp(g * I2 * L1) * expm1(g * I1 * L2))
            return (out - sinθ * I1 * L2) * ym * cos(t)
        end
        n = 2001
        ts = range(-π / 2, π / 2; length = n)
        return step(ts) / 3 * (gained(ts[1]) + gained(ts[end]) + 4sum(gained(ts[i]) for i in 2:2:n-1) +
                               2sum(gained(ts[i]) for i in 3:2:n-2))
    end
    function marched(z)
        r = volume_cbet(VolumeCBET(TwoZoneCBET(z, z); outside = 1.5, inside = 1.5, cell = 0.05, dz = 0.05), [f1, f2], 0.0)
        return r.beams[1].power - f1.power
    end
    weak, strong = lin(1.0), lin(30.0)                       # beam 1 gains 0.04 and 1.3 of its 2 TW
    @test crossed(weak) ≈ 0.0381 rtol = 0.01
    @test crossed(strong) ≈ 1.32 rtol = 0.01
    # 0.4–0.5% at this cell, also where beam 1 gains 3.7 TW of the 5 TW of beam 2
    @test all(z -> isapprox(marched(z), crossed(z); rtol = 0.006), (weak, strong, lin(100.0)))
end

@testset "CBET against published cases" begin
    # Michel et al., Phys. Plasmas 20, 056308 (2013): the 24 quads of one LEH in uniform
    # helium at ne/nc 0.03, Te 2.8 keV, and Ti 0.8 keV without flow, with 5×10¹⁴ W/cm² on
    # the inner quads, 10¹⁵ W/cm² on the outer quads, and Δλ = 6 Å at 1ω. The paper's
    # summed linear gain rates are about +10 /mm on the inner quads, and its Fig. 3d
    # shows −6.0 /mm on four outer quads and −1.3 /mm on the other twelve (read to ±0.3).
    inner = (:inner23, :inner30)
    zone = CBET(leh_z = 5.0, ne_nc = 0.03, Te = 2800.0, Ti = 800.0, ions = [(1.0, 2.0, 4.0026)], mach = 0.0,
                clamp = nothing)
    qs = [remake(b; dlambda = b.group in inner ? 2.0 : 0.0) for b in nif_quads() if b.port[3] > 0]
    I(b) = b.group in inner ? 5.0 : 10.0
    rate = [sum(cbet_gain(zone, b, c) * I(c) for c in qs if c !== b) for b in qs]
    rin = [rate[i] for i in eachindex(qs) if qs[i].group in inner]
    rout = sort([rate[i] for i in eachindex(qs) if !(qs[i].group in inner)])
    @test length(rin) == 8 && all(9.2 .< rin .< 10.3)
    @test all(isapprox.(rout[1:4], -6.0; atol = 0.3)) && all(isapprox.(rout[5:end], -1.3; atol = 0.35))
end

@testset "CBET with a super-Gaussian electron distribution" begin
    # The factors on the electron susceptibility follow from two moments of
    # f ∝ exp(−vᵐ): the line integral ∫f du through the origin and f(0), each relative to
    # the Maxwellian of the same density and mean energy. Quadrature gives both.
    trap(f, hi; n = 40001) = (xs = range(0.0, hi; length = n); step(xs) * (sum(f, xs) - (f(xs[1]) + f(xs[end])) / 2))
    function factors(m)
        N = trap(v -> 4π * v^2 * exp(-v^m), 8.0)
        vt2 = trap(v -> 4π * v^4 * exp(-v^m), 8.0) / 3N
        return 4π * vt2 * trap(v -> exp(-v^m), 8.0) / N, (2π * vt2)^1.5 / N
    end
    @test all(isapprox(collect(Briareus._super_gaussian_factors(m)), collect(factors(m)); rtol = 1e-7)
              for m in (2.0, 2.4, 2.8, 5.0))
    @test Briareus._super_gaussian_factors(2.0) === (1.0, 1.0)
    @test_throws ArgumentError Briareus._super_gaussian_factors(1.5)
    # At order 5 the damping factor is the inverse-bremsstrahlung reduction of Langdon,
    # Phys. Rev. Lett. 44, 575 (1980), 1 − 0.553. At order 2.75 the ion-acoustic frequency
    # is 9% higher (Turnbull et al., Nat. Phys. 16, 181 (2020)).
    @test Briareus._super_gaussian_factors(5.0)[2] ≈ 1 - 0.553 atol = 2e-3
    @test 1 / sqrt(Briareus._super_gaussian_factors(2.75)[1]) ≈ 1.09 atol = 0.005
    # The cold-proton resonance moves to ω² = k²c_s² (1/(A + k²λ_De²) + 3Ti/Te).
    qe, me, mp, ε0, c0 = 1.602176634e-19, 9.1093837015e-31, 1.67262192369e-27, 8.8541878128e-12, 2.99792458e8
    ω0 = 2π * c0 / 0.351e-6
    nc = ε0 * me * ω0^2 / qe^2
    ne, Te, Ti = 0.06nc, 3000.0, 1.0
    k = 2 * (ω0 / c0) * sqrt(1 - 0.06) * sind(10)
    kλ2 = k^2 * ε0 * Te / (ne * qe)
    ωres = k * sqrt(Te * qe / (1.008mp)) * sqrt(1 / (factors(2.8)[1] + kλ2) + 3Ti / Te)
    ωs = range(0.98ωres, 1.02ωres; length = 4001)
    imΓ = [abs(imag(cbet_coupling(ω, k, 0.0; ne, Te, Ti, ions = [(1.0, 1.0, 1.008)], order = 2.8))) for ω in ωs]
    @test ωs[argmax(imΓ)] ≈ ωres rtol = 1e-3
    # The electron susceptibility against the principal-value integral over the
    # distribution, at a phase velocity of 0.05 thermal velocities. With χe well below 1
    # and no ions, Γ ≈ χe.
    function chi_e(v, m; n = 200001, umax = 10.0)
        N = trap(x -> 4π * x^2 * exp(-x^m), 8.0)
        vt = sqrt(trap(x -> 4π * x^4 * exp(-x^m), 8.0) / 3N)
        f(u) = exp(-abs(u)^m) / N
        us = range(-umax, umax; length = n)
        w = v * vt
        pv = sum((f(u) - f(w)) / (u - w) for u in us if abs(u - w) > 1e-9) * step(us) + f(w) * log((umax - w) / (umax + w))
        return complex(2π * vt^2 * (sum(f, us) * step(us) + w * pv), 2π^2 * vt^2 * w * f(w))
    end
    kbig = 1e3 * k                                           # kλ_De ≈ 300
    ω = 0.05 * kbig * sqrt(Te * qe / me)
    Γ = cbet_coupling(ω, kbig, 0.0; ne, Te, Ti, ions = [(1.0, 1.0, 1e12)], order = 2.8)
    @test Γ * kbig^2 * ε0 * Te / (ne * qe) ≈ chi_e(0.05, 2.8) rtol = 2e-3
    # Matte's fit on the heater scan of Turnbull et al. 2020 (Extended Data Fig. 1): four
    # intensities and measured temperatures in a nitrogen–hydrogen plasma of Zeff 6.11.
    orders = langdon_order.([5.1, 10.2, 15.3, 20.4], [840.0, 980.0, 1070.0, 1100.0]; Zeff = 6.11)
    @test all(abs.(orders .- [2.43, 2.60, 2.72, 2.83]) .< 0.015)      # the table's inputs are rounded
    @test langdon_order(0.0, 1000.0; Zeff = 5.3) == 2
    # Hansen et al., Plasma Phys. Control. Fusion 64, 034003 (2022), Table 1: the gain of
    # the low-damping configuration (ne/nc 0.010, Te 800 eV, Ti 150 eV, 45% N and 55% H,
    # 21° crossing) peaks at Δλ = 1.1 Å with a measured electron order near 2.8. A
    # Maxwellian places the resonance 15% lower.
    kp = 2 * (ω0 / c0) * sqrt(1 - 0.010) * sind(10.5)
    dλ = 0.6:0.002:1.6
    peak(order) = dλ[argmax([abs(imag(cbet_coupling(ω0 * d * 1e-4 / 0.351, kp, 0.0; ne = 0.010nc, Te = 800.0, Ti = 150.0,
                                                    ions = [(0.45, 7.0, 14.007), (0.55, 1.0, 1.008)], order))) for d in dλ])]
    @test peak(2.8) ≈ 1.1 rtol = 0.05
    @test peak(2.0) < 0.95
    # In a model the order is a plasma parameter. Order 2 leaves the result unchanged, a
    # higher order raises the resonance and lowers the transfer below it, and the
    # derivative with respect to the order agrees with a finite difference.
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0), dlambda = b.group in (:inner23, :inner30) ? 0.5 : 0.0)
         for b in nif_quads()]
    P(o) = sum(b.power for b in apply_lpi(CBET(leh_z = 5.05, mach = 0.0, clamp = nothing, electron_order = o), q, 0.0)
               if b.group in (:inner23, :inner30))
    P0 = sum(b.power for b in q if b.group in (:inner23, :inner30))
    @test P(2.0) == sum(b.power for b in apply_lpi(CBET(leh_z = 5.05, mach = 0.0, clamp = nothing), q, 0.0)
                        if b.group in (:inner23, :inner30))
    @test P0 < P(2.8) < P(2.0)
    @test ForwardDiff.derivative(P, 2.5) ≈ (P(2.5 + 1e-6) - P(2.5 - 1e-6)) / 2e-6 rtol = 1e-6
end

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
    # The clamp limits the ion wave of a pair of quads. A quad entered as four coincident
    # beams, each with a quarter of its power, therefore has the exchange of the unsplit
    # quad in the reduced, ray-bypass, and volumetric models.
    groups = (:inner23, :inner30, :outer44, :outer50)
    split4 = reduce(vcat, [[remake(b; name = "$(b.name)-$i", power = b.power / 4) for i in 1:4] for b in q])
    cones(bs) = [sum(b.power for b in bs if b.group === g) for g in groups]
    sats = [CBET(leh_z = 5.05, clamp = 3e-4, saturation = s) for s in (:min, :smooth)]
    @test all(cones(apply_lpi(m, split4, 0.0)) ≈ cones(apply_lpi(m, q, 0.0)) for m in sats)
    bypassed(m, bs) = cones(apply_lpi(ray_bypass(m, RayBypass(reference = bs)), bs, 0.0))
    @test all(bypassed(m, split4) ≈ bypassed(m, q) for m in sats)
    vol = VolumeCBET(TwoZoneCBET(sats[1], sats[1]); cell = 0.2, dz = 0.2)
    @test cones(volume_cbet(vol, split4, 0.0).beams) ≈ cones(volume_cbet(vol, q, 0.0).beams)
    @test abs(cones(apply_lpi(sats[1], q, 0.0))[1] / cones(q)[1] - 1) > 0.1      # the clamp binds
    @test ion_wave_amplitude(sats[1], split4[1], split4[end]; beams = split4) ≈
          ion_wave_amplitude(sats[1], q[1], q[end]) rtol = 1e-12
    @test ion_wave_amplitude(sats[1], split4[1], split4[end]) ≈ ion_wave_amplitude(sats[1], q[1], q[end]) / 4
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
    @test_throws ArgumentError RayBypass(reference = q, cell = 0)
    @test_throws ArgumentError RayBypass(reference = q, nsteps = 0)
    @test_throws ArgumentError RayBypass(reference = q, rtol = 0)
    rr = RayBypass(reference = q)
    @test rr == RayBypass(reference = q) && rr != RayBypass(reference = q[2:end])
    hard = CBET(leh_z = 5.05, clamp = 3e-4, saturation = :min)
    hb = ray_bypass(hard, rr)
    @test hard.bypass === nothing && hb.bypass == rr && ray_bypass(hb, nothing).bypass === nothing
    @test_throws ArgumentError apply_lpi(ray_bypass(hard, RayBypass(reference = q[2:end])), q, 0.0)
    two = ray_bypass(TwoZoneCBET(leh_z = 5.05, outside = (multiplier = 0.1, clamp = 3e-4, saturation = :min),
                                 inside = (clamp = 3e-4, saturation = :min)), rr)
    @test two.outside.bypass == rr == two.inside.bypass
    # Power is conserved, and at the reference pointing each cone gains or loses the same
    # power as in the reduced model, with a hard clamp and with linear gain. In two zones,
    # the inside zone receives beams that the outside zone redistributed, so the cone totals
    # depart slightly from the reduced model.
    for m in (hard, CBET(leh_z = 5.05, clamp = nothing, multiplier = 0.3))
        r1, rb = apply_lpi(m, q, 0.0), apply_lpi(ray_bypass(m, rr), q, 0.0)
        Δ1, Δb = totals(r1) .- totals(q), totals(rb) .- totals(q)
        @test sum(b.power for b in rb) ≈ sum(b.power for b in q) rtol = 1e-12
        @test maximum(abs.(Δb .- Δ1)) < 1e-4 * maximum(abs.(Δ1))
    end
    t1, tb = totals(apply_lpi(ray_bypass(two, nothing), q, 0.0)), totals(apply_lpi(two, q, 0.0))
    @test maximum(abs.(tb .- t1)) < 0.01 * maximum(abs.(t1 .- totals(q)))
    # At the default gain the overlaps carry the exchange of the reduced model, 88 TW into
    # the 50° cone. At twice the gain, the reduced model moves 60 of the 64 TW of the 23.5°
    # cone, which the overlaps cannot carry, so the cones exchange less (139 against 158 TW).
    gain50(m) = totals(apply_lpi(m, q, 0.0))[4] - totals(q)[4]
    smooth, double = CBET(leh_z = 5.05), CBET(leh_z = 5.05, multiplier = 2.0)
    @test gain50(ray_bypass(smooth, rr)) ≈ gain50(smooth) rtol = 1e-4
    @test gain50(smooth) < gain50(ray_bypass(double, rr)) < 0.95 * gain50(double)
    # the same powers for every thread count
    @test [b.power for b in Briareus._apply_cbet(hb, q, 0.0, true)] == [b.power for b in Briareus._apply_cbet(hb, q, 0.0, false)]
    # The reduced model gives every quad of a cone the same exchange. A 23.5° quad aimed 1 mm
    # to the side overlaps the outer beams less at the LEH, and keeps more of its power.
    i = findfirst(b -> b.group === :inner23 && b.port[3] > 0, q)
    moved = [j == i ? remake(b; aim = b.aim .+ (1.0, 0.0, 0.0)) : b for (j, b) in enumerate(q)]
    cone(r) = [b.power for b in r if b.group === :inner23 && b.port[3] > 0]
    p1, pb = cone(apply_lpi(hard, moved, 0.0)), cone(apply_lpi(hb, moved, 0.0))
    @test (maximum(p1) - minimum(p1)) / sum(p1) < 1e-3
    @test pb[1] > 1.15 * maximum(pb[2:end])
    # The move also reduces the total exchange of its cone.
    @test totals(apply_lpi(hb, moved, 0.0))[1] - totals(apply_lpi(hard, moved, 0.0))[1] > 0.5
    # A finer grid and the VisRad profile give nearly the same powers. The profile on
    # the plane is checked against a closed form in aperture.jl.
    pf = cone(apply_lpi(ray_bypass(hard, RayBypass(reference = q, cell = 0.05)), moved, 0.0))
    pc = cone(apply_lpi(ray_bypass(hard, RayBypass(reference = q, profile = VisRadProfile())), moved, 0.0))
    @test rr.profile === nothing
    @test pf ≈ pb rtol = 2e-3
    @test pc ≈ pb rtol = 2e-2
    # A donor cannot lose the power of its rays that miss the receiver. At a gain that
    # empties it in the reduced model, it retains most of its power, and a donor moved past
    # the receiver retains nearly all of it.
    k = findfirst(b -> b.group === :outer50 && b.port[3] > 0, q)
    strong = CBET(leh_z = 5.05, clamp = nothing, multiplier = 50.0)
    retained(m, d) = (b = remake(q[i]; aim = q[i].aim .+ (d, 0.0, 0.0)); apply_lpi(m, [q[k], b], 0.0)[2].power / b.power)
    @test retained(strong, 1.0) < 1e-3
    @test retained(ray_bypass(strong, rr), 1.0) > 0.5 && retained(ray_bypass(strong, rr), 2.0) > 0.99
    # The forward-mode derivative through the matched exchange agrees with central
    # differences. It includes the derivative of the step length, which depends on the rate.
    f(c) = sum(b.power for b in apply_lpi(ray_bypass(CBET(leh_z = 5.05, clamp = c, saturation = :min),
                                                    RayBypass(reference = q, rtol = 1e-10)), moved, 0.0) if b.group === :inner23)
    h = 1e-9
    df = ForwardDiff.derivative(f, 3e-4)
    @test df ≈ (f(3e-4 + h) - f(3e-4 - h)) / 2h rtol = 1e-7
    # The factors have the derivatives of the solution, not of the iteration: at the default
    # rtol of 1e-4 the derivative agrees with the converged one to the accuracy of rtol.
    fd(c) = sum(b.power for b in apply_lpi(ray_bypass(CBET(leh_z = 5.05, clamp = c, saturation = :min), rr), moved, 0.0)
                if b.group === :inner23)
    @test ForwardDiff.derivative(fd, 3e-4) ≈ df rtol = 1e-4
    # The derivative of a cone total in an aim agrees with central differences to the
    # accuracy of rtol.
    ga(x) = sum(b.power for b in apply_lpi(hb, [remake(b; aim = b.aim .+ Briareus.SVector(j == i ? x : zero(x), zero(x), zero(x)))
                                               for (j, b) in enumerate(q)], 0.0) if b.group === :inner23)
    @test ForwardDiff.derivative(ga, 0.7) ≈ (ga(0.7 + 1e-5) - ga(0.7 - 1e-5)) / 2e-5 rtol = 1e-4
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
    # With a bundle missing and the quads beside it moved by 0.5 mm toward the gap, the ray
    # bypass normalized at the full pointing is closer to the volume than the reduced
    # exchange.
    gone = [b for b in q if nif_bundle(b) == "11"]
    azimuth(b) = atand(b.port[2], b.port[1])
    kept = map([b for b in q if nif_bundle(b) != "11"]) do b
        Δ = [rem(azimuth(g) - azimuth(b), 360, RoundNearest) for g in gone if g.port[3] * b.port[3] > 0]
        near = isempty(Δ) ? 180.0 : argmin(abs, Δ)
        abs(near) < 60 || return b
        # The beam crosses the axis, so its spot is on the wall opposite to the port.
        return remake(b; aim = b.aim .- 0.5 * sign(near) .* (-sind(azimuth(b)), cosd(azimuth(b)), 0.0))
    end
    ref_power = [b.power for b in volume_cbet(vr, kept, 0.0).beams]
    off(m) = sqrt(sum(abs2, [b.power for b in apply_lpi(m, kept, 0.0)] ./ ref_power .- 1) / length(kept))
    @test off(ray_bypass(two, RayBypass(; reference = q, cell = 0.15))) < 0.5 * off(two)
    # A requested thickness of 0.2 mm does not divide the 1.5 mm of each region. A layer
    # across the LEH plane would change the powers by 0.3%, against 0.02% with whole layers
    # in each region. Regions of unequal extent have layers of unequal thickness.
    fine = [b.power for b in volume_cbet(VolumeCBET(two; cell = 0.15, dz = 0.05, reference = q), kept, 0.0).beams]
    coarse = volume_cbet(VolumeCBET(two; cell = 0.15, dz = 0.2, reference = q), kept, 0.0)
    @test length(coarse.depth) == 16 && coarse.depth[8] ≈ -coarse.depth[9]
    @test maximum(abs.([b.power for b in coarse.beams] ./ fine .- 1)) < 1e-3
    short(dz) = [b.power for b in volume_cbet(VolumeCBET(two; outside = 1.5, inside = 0.7, cell = 0.15, dz), q, 0.0).beams]
    @test maximum(abs.(short(0.2) ./ short(0.05) .- 1)) < 2e-3
    # Factors fixed at the powers of a call reproduce that call. The factors of the full set
    # apply to a call with fewer beams, and differ from those solved for the remaining beams.
    powers(m, bs = kept) = [b.power for b in apply_lpi(m, bs, 0.0)]
    same, full = fix_factors(vr, kept, [0.0]), fix_factors(vr, t -> q, 0.0:1.0:1.0)
    @test powers(same) == ref_power
    @test volume_cbet(full, kept, 0.0).factors == volume_cbet(vr, q, 0.0).factors
    @test 1e-5 < maximum(abs.(powers(full) ./ ref_power .- 1)) < 1e-2
    @test fetch.([Threads.@spawn powers(full) for _ in 1:3]) == fill(powers(full), 3)
    @test_throws ArgumentError apply_lpi(full, kept, 0.5)
    @test_throws ArgumentError powers(full, [remake(b; group = :other) for b in kept])
    @test_throws ArgumentError fix_factors(vn, q, [0.0])
    @test_throws ArgumentError VolumeCBET(two; normalize = :fixed)
    # The powers are smooth in the aims, so the derivative agrees with central differences
    # down to small steps. An interpolation that includes cells outside the beams makes the
    # powers jump when a beam enters or leaves a cell. The second half of `vary` changes the
    # powers, Δλ, and a clamp that limits the exchange, and its derivative includes the
    # change of the solved factors.
    dir = [Briareus.SVector(sin(i), cos(2i), sin(3i)) for i in eachindex(kept)]
    clamped(c) = VolumeCBET(TwoZoneCBET(leh_z = 5.05, outside = (mach = 1.5, multiplier = 0.15, clamp = 5e-4, saturation = :min),
                                        inside = (mach = 0.0, multiplier = 0.7, clamp = c, saturation = :min));
                            cell = 0.15, dz = 0.1, reference = q, rtol = 1e-9)
    function vary(s)
        moved = [remake(b; aim = b.aim + s * d) for (b, d) in zip(kept, dir)]
        scaled = [remake(b; power = b.power * (1 + s * sin(i)), dlambda = b.dlambda * (1 + s)) for (i, b) in enumerate(kept)]
        return [powers(full, moved) powers(clamped(1e-4 * (1 + 3s)), scaled)]
    end
    central(h) = (vary(h) - vary(-h)) / 2h
    d = ForwardDiff.derivative(vary, 0.0)
    c4, c5 = central(1e-4), central(1e-5)
    @test all(c -> norm(c[:, 1] - d[:, 1]) < 1e-3 * norm(d[:, 1]), (c4, c5))
    @test norm(c4[:, 2] - d[:, 2]) < 1e-3 * norm(d[:, 2])
    @test maximum(abs.(powers(clamped(1.1e-4)) ./ powers(clamped(1e-4)) .- 1)) > 1e-3       # the clamp limits it
    @test abs(sum(d[:, 1])) < 1e-10 * norm(d[:, 1])
    @test ForwardDiff.value.(vary(ForwardDiff.Dual(0.0, 1.0))) ≈ vary(0.0) rtol = 1e-12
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
    # A wide throat between opposed flows changes the sign of the gain within a region, so no
    # factors reproduce the zone exchange.
    slow = TwoZoneCBET(leh_z = 5.05, outside = (mach = 1.5, multiplier = 0.15, clamp = 5e-4, saturation = :min),
                       inside = (mach = -0.4, multiplier = 0.7, clamp = 5e-4, saturation = :min))
    wide = VolumeCBET(slow; cell = 0.15, dz = 0.1, throat = 1.0, reference = q)
    @test_throws "cannot reproduce the zone exchange" fix_factors(wide, q, [0.0])
    # At factors of 1000 the power of a weak beam underflows to zero in some cells. The
    # powers and their derivatives in the aims remain finite, and the total is conserved.
    top = [b for b in kept if b.port[3] > 0]
    groups = unique(b.group for b in top)
    strong = fill(1000.0, 2length(groups), 2length(groups))
    function drained(s)
        bs = [remake(b; aim = b.aim + s * dir[i]) for (i, b) in enumerate(top)]
        setup = Briareus._volume_setup(typeof(s), wide, nothing, bs, groups, 0.0)
        return setup.P .* Briareus._volume_run(setup, strong).gain
    end
    r = drained(ForwardDiff.Dual(0.0, 1.0))
    @test all(p -> isfinite(ForwardDiff.value(p)) && isfinite(ForwardDiff.partials(p, 1)), r)
    @test sum(ForwardDiff.value, r) ≈ sum(b.power for b in top) rtol = 1e-10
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
    @test_throws ArgumentError apply_lpi(ray_bypass(with_overlap(hard), RayBypass(reference = q)), q, 0.0)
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
    # error (rms 0.016, worst 0.040 at 8.4 ns; digitization ±0.01)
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

@testset "joint HYBRID-E CBET calibration (hybride_cbet_iraum)" begin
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
    m = hybride_cbet_iraum()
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
    # the fit's stated cone-fraction rms per shot (0.024 / 0.016 / 0.028)
    @test rmsres(ref, 2.75) < 0.026
    @test rmsres(n220919_fig9(), 2.5) < 0.017
    @test rmsres(t808, 1.8) < 0.03
    # the Δλ null at peak at I-Raum's ≤ 0.5 Å, and Te within the bound
    bs = [remake(b; dlambda = 0.0) for b in n221204_fig9_beams(base, ref, 5.6)]
    @test 0.15 < 3cbet_null(m, bs, 5.6; receivers = (:inner23, :inner30)) < 0.5
    @test maximum(m.inside.Te[2]) <= 5500 && m.outside.Te === m.inside.Te
    # The hard clamp binds at peak, at a value inside the 5×10⁻⁴–7.5×10⁻³ range of HYDRA
    # decks. `delay` shifts the time tables.
    peak = [remake(b; dlambda = isin(b) ? 2.75 / 3 : 0.0) for b in n221204_fig9_beams(base, ref, 5.6)]
    i23, o44 = findfirst(b -> b.group === :inner23, peak), findfirst(b -> b.group === :outer44, peak)
    @test m.inside.saturation === :min && 5e-4 < m.inside.clamp[2][2] < 7.5e-3
    @test ion_wave_amplitude(m.inside, peak[i23], peak[o44], 5.6; beams = peak) > m.inside.clamp[2][2]
    d = hybride_cbet_iraum(delay = -0.2)
    @test d.inside.Te[1] ≈ m.inside.Te[1] .- 0.2 && d.outside.clamp[1] ≈ m.outside.clamp[1] .- 0.2
    # The model was fitted on 192 beams. On the 48 quads with the same pointing and power
    # it gives the same cone powers to the difference between the quad and beam spots.
    quads = [remake(b; dlambda = isin(b) ? 2.75 / 3 : 0.0)
             for b in n221204_fig9_beams(hybride_mock_pointing(nif_quads()), ref, 5.6)]
    cones(x) = [sum(b.power for b in x if b.group === g) for g in (:inner23, :inner30, :outer44, :outer50)]
    @test cones(apply_lpi(m, quads, 5.6)) ≈ cones(apply_lpi(m, peak, 5.6)) rtol = 0.05
    @test cones(apply_lpi(m, peak, 5.6))[1] > 1.8 * cones(peak)[1]
    # The frustum of Baker et al. (2023), which is not in the fit: 38–44 µm per Å and 3.5 µm
    # per 0.01 of cone fraction require a slope of 0.11–0.13 per Å between 0 and 0.5 Å.
    frustum = apply(GroupPointing(nif_quads(); fields = (:z, :r)), [4.16, -1.09, 4.70, -1.16, 6.09, 0.0, 6.09, 0.0])
    fraction(Δλ) = cfr(apply_lpi(hybride_cbet_iraum(leh_z = 6.12, delay = -1.1),
                                 [remake(b; power = 470 * (isin(b) ? 0.33 / 16 : 0.67 / 32), dlambda = isin(b) ? Δλ / 3 : 0.0) for b in frustum], 5.0))
    @test 0.09 < (fraction(0.5) - fraction(0.0)) / 0.5 < 0.14
end
