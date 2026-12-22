# This file tests absolute energetics. It covers the wall-material factor of
# `WallLossAlbedo`, checked for Au-lined DU against the 6.5% peak-power equivalence of
# Döppner 2015. It also covers time- and intensity-dependent conversion of laser light to
# x-rays (closed-form Marshak balance, the table of Dewald 2008, ForwardDiff), the
# effective-radius albedo of the capsule, and the time-integrated `energy_budget` of a
# `drive_history`. The source is the research notes section "Wall material, conversion and
# capsule energetics (2026-10-24)".

using Briareus, Test, ForwardDiff, LinearAlgebra

# Unit laser source on a hohlraum's wall in two pairs of bands (fraction, |z| range).
function _band_source(t, R, bands)
    P = zeros(nelements(t))
    for e in elements(t, :wall)
        pts = [p for k in t.elem_tris[e] for p in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k],
                                                    t.tri_v0[k] + t.tri_e2[k])]
        z0, z1 = extrema(p[3] for p in pts)
        for (f, a, b) in bands, (lo, hi) in ((a, b), (-b, -a))
            P[e] += f / 2 * max(0.0, min(z1, hi) - max(z0, lo)) / (b - a) *
                    t.elem_area[e] / (2π * R * (z1 - z0))
        end
    end
    return P ./ sum(P)
end
_capsule_Tr(sol, t) = (c = elements(t, :capsule);
                       radiation_temperature(sum(sol.H[c] .* t.elem_area[c]) / sum(t.elem_area[c])))

@testset "wall material factor" begin
    g = WallLossAlbedo()
    # The defaults are identical to the gold values, and the factor scales the clamped
    # gold loss.
    for (τ, T) in ((0.05, 90.0), (1.0, 150.0), (8.0, 313.0), (14.0, 300.0))
        loss = g.coefficient * (T / 100)^g.temperature_exponent * max(τ, g.t0)^g.time_exponent
        @test albedo(g, τ, T) === clamp(1 - loss, g.range...)
        @test wall_loss_factor(g, τ, T) ≈ 1
        d = WallLossAlbedo(factor = 0.8, factor_exponent = -0.2)
        @test 1 - albedo(d, τ, T) ≈ 0.8 * (T / 300)^-0.2 * (1 - albedo(g, τ, T))
    end
    # the cap applies to gold's loss: a DU wall may exceed it
    @test albedo(g, 14.0, 290.0) < 0.95 < albedo(du_wall_loss(), 14.0, 290.0)
    # A liner behaves as gold while the front is inside it and takes the substrate ratio
    # once the front is far past it.
    d = du_wall_loss()
    f = d.front
    mF(τ, T) = f.coefficient * (T / 100)^f.temperature_exponent * τ^f.time_exponent
    @test wall_loss_factor(d, 0.2, 150.0) == 1                 # m_F < liner
    w = d.liner / mF(8.0, 300.0)
    @test 0 < w < 0.1
    @test wall_loss_factor(d, 8.0, 300.0) ≈ w + (1 - w) * Briareus.DU_LOSS_FACTOR
    nl = du_wall_loss(liner = 0.0)
    @test wall_loss_factor(nl, 8.0, 250.0) ≈ Briareus.DU_LOSS_FACTOR * (250 / 300)^-0.2
    # a scaled loss above 1 absorbs everything: albedo 0, never negative. Gold's loss at
    # 300 eV and 1 ns is 0.32 × 3^-0.7 = 0.1488, so factors above 6.72 exceed 1.
    lossy(f) = albedo(WallLossAlbedo(factor = f), 1.0, 300.0)
    @test lossy(6.0) ≈ 1 - 6 * 0.32 * 3^-0.7 && lossy(10.0) == 0 && lossy(100.0) == 0
    # nonphysical parameters are refused at construction
    @test_throws ArgumentError WallLossAlbedo(factor = -0.5)
    @test_throws ArgumentError WallLossAlbedo(coefficient = -0.1)
    @test_throws ArgumentError WallLossAlbedo(range = (0.0, 1.2))
    @test albedo(WallLossAlbedo(factor = 10.0, range = (-Inf, 0.95)), 1.0, 300.0) ≈ 1 - 10 * 0.32 * 3^-0.7
    @test_throws ArgumentError WallLossAlbedo(range = (0.5, 0.4))
    @test_throws ArgumentError WallLossAlbedo(t0 = 0.0)
    @test_throws ArgumentError du_wall_loss(liner = -1e-4)
    @test uranium().name === :DU && uranium().albedo isa WallLossAlbedo
    # one fixed conversion for `gold` and `uranium`, whatever the albedo; the NIF
    # drive-history presets convert as `nif_conversion()`
    @test gold().conversion === 0.9 && gold(albedo = WallLossAlbedo()).conversion === 0.9
    @test uranium().conversion === 0.9 && uranium(albedo = 0.85).conversion === 0.9
    @test nif_uranium().name === :DU && nif_uranium().albedo isa WallLossAlbedo
    @test nif_gold().name === :Au && nif_gold().albedo isa WallLossAlbedo
    @test conversion_efficiency(nif_uranium().conversion, 5.0) == conversion_efficiency(nif_conversion(), 5.0)
    @test conversion_efficiency(nif_gold().conversion, 8.0) == conversion_efficiency(nif_conversion(), 8.0)

    # Döppner 2015: an Au-lined DU wall is worth 6.5% of peak laser power on the NIF
    # high-foot hohlraum (5.75 × 9.43 mm, 3.1 mm LEHs) at peak, the wall loss at its
    # effective time 2.5 ns (`drive_history`'s wall history; the calibration mesh was
    # h = 0.4, here a coarser one: the ratio moves by < 0.3%)
    R, h = 2.875, 0.5
    mk(alb) = hohlraum(; length = 9.43, radius = R, leh_radius = 1.55, capsule_radius = 1.125, h,
                       capsule_h = h / 3, wall = Material(:w; albedo = alb, conversion = 0.9),
                       capsule = ablator(albedo = 0.3, conversion = 0.0))
    ta, td = mk(WallLossAlbedo()), mk(du_wall_loss())
    ma = RadiationModel(ta)
    md = RadiationModel(td; F = ma.F)
    s = _band_source(ta, R, ((0.30, 0.5, 1.7), (0.70, 3.0, 4.2)))
    P = 0.86 * 390
    Tr(m, p) = _capsule_Tr(solve(m, p .* s; time = 2.5), ta)
    T0 = Tr(md, P)
    lo, hi = P, 1.2P
    for _ in 1:30
        mid = (lo + hi) / 2
        Tr(ma, mid) < T0 ? (lo = mid) : (hi = mid)
    end
    @test lo / P ≈ 1.065 atol = 0.006
    # Döppner's T-1 pair at equal power: +5 ± 6 eV measured
    @test 3.5 < T0 - Tr(ma, P) < 6.5
end

@testset "conversion models" begin
    c = Conversion(efficiency = 0.7, time_exponent = 0.12)
    @test conversion_efficiency(c, 1.0) ≈ 0.7
    @test conversion_efficiency(c, 8.0) ≈ 0.7 * 8^0.12
    @test conversion_efficiency(c, 0.0) ≈ 0.7 * 0.1^0.12                   # t clamped at t0
    @test conversion_efficiency(Conversion(efficiency = 0.7, time_exponent = 0.12, start = 1.0), 9.0) ≈
          conversion_efficiency(c, 8.0)
    n = nif_conversion()
    @test conversion_efficiency(n, 5.0) ≈ 0.85 atol = 0.005
    @test conversion_efficiency(n, 8.0) ≈ 0.90 atol = 0.005
    @test conversion_efficiency(n, 30.0) == 0.95
    d = Conversion(intensities = (1e14, 1e15), efficiencies = (0.95, 0.80))      # Dewald 2008
    @test conversion_efficiency(d, 1.0, 1e14) ≈ 0.95
    @test conversion_efficiency(d, 1.0, 1e15) ≈ 0.80
    @test conversion_efficiency(d, 1.0, sqrt(10) * 1e14) ≈ 0.875
    @test conversion_efficiency(d, 1.0, 1e13) ≈ 0.95 && conversion_efficiency(d, 1.0, 1e17) ≈ 0.80
    @test_throws ArgumentError conversion_efficiency(d, 1.0)
    @test_throws ArgumentError Conversion(intensities = (1e14, 1e15))
    @test Material(:x; conversion = 1).conversion === 1.0

    t0 = hohlraum(; h = 0.8, capsule_h = 0.4)
    mats(η) = hohlraum(; h = 0.8, capsule_h = 0.4, wall = gold(albedo = WallLossAlbedo(), conversion = η))
    P = zeros(nelements(t0))
    w = elements(t0, :wall)
    P[w] .= range(0.0, 2.0, length(w))
    # A constant Conversion gives the same results as the number.
    s1 = solve(RadiationModel(mats(0.75)), P; time = 3.0)
    m2 = RadiationModel(mats(Conversion(efficiency = 0.75)))
    s2 = solve(m2, P; time = 3.0)
    @test s1.source == s2.source && s1.H == s2.H
    @test conversions(m2.target, 3.0) == conversions(s1.model.target)
    # The default efficiency is identical to that of gold().
    @test conversion_efficiency(Conversion()) === gold().conversion === 0.9
    s3 = solve(RadiationModel(mats(Conversion()); F = s1.model.F), P; time = 3.0)
    @test s3.source == solve(RadiationModel(mats(0.9); F = s1.model.F), P; time = 3.0).source

    # time dependence in solve and flux_response
    mt = RadiationModel(mats(c); F = s1.model.F)
    st = solve(mt, P; time = 4.0)
    @test st.source[w] ≈ 0.7 * 4^0.12 .* P[w] ./ t0.elem_area[w]
    obs = elements(t0, :capsule)
    R = flux_response(mt, obs; time = 4.0, albedo = st.albedo)
    @test R * P ≈ st.H[obs]

    # The intensity dependence is checked for the per-element source, the secant response
    # and duals.
    mi = RadiationModel(mats(d); F = s1.model.F)
    si = solve(mi, P; time = 4.0)
    I = to_Wcm2.(P[w] ./ t0.elem_area[w])
    @test si.source[w] ≈ [conversion_efficiency(d, 4.0, x) for x in I] .* P[w] ./ t0.elem_area[w]
    @test_throws ArgumentError flux_response(mi, obs; time = 4.0)
    Ri = flux_response(mi, obs; time = 4.0, albedo = si.albedo, laser = P)
    @test Ri * P ≈ si.H[obs]
    α = si.albedo
    f(x) = sum(solve(mi, x .* P; time = 4.0, albedo = α).H[obs])
    g = ForwardDiff.derivative(f, 1.0)
    @test g ≈ (f(1 + 1e-6) - f(1 - 1e-6)) / 2e-6 rtol = 1e-6
    @test !(g ≈ f(1.0))                             # the intensity dependence is in the derivative

    # In the closed form, with wall loss ∝ T^-0.7 t^-0.38 dominating, η ∝ t^s gives T ∝
    # t^((0.38 + s)/3.3). In Lindl 2004, Fig. 4-4, 0.7 t^0.12 makes T ∝ t^0.15. The target
    # is a scale-1 Nova hohlraum with pinhole LEHs and a reflecting capsule, with 20 TW on
    # the wall.
    for (s, k) in ((0.0, 0.38 / 3.3), (0.12, 0.50 / 3.3))
        t = hohlraum(; length = 2.55, radius = 0.8, leh_radius = 0.05, capsule_radius = 0.25,
                     h = 0.15, capsule_h = 0.08, capsule = ablator(albedo = 0.999),
                     wall = Material(:Au; albedo = WallLossAlbedo(),
                                     conversion = Conversion(efficiency = 0.7, time_exponent = s)))
        m = RadiationModel(t)
        Q = zeros(nelements(t))
        ww = elements(t, :wall)
        Q[ww] .= 20.0 .* t.elem_area[ww] ./ sum(t.elem_area[ww])
        T3, T10 = (_capsule_Tr(solve(m, Q; time = τ), t) for τ in (0.3, 1.0))
        @test log(T10 / T3) / log(1 / 0.3) ≈ k atol = 0.008
    end
end

# The deposition operator of the coarse wall-loss hohlraum for all 192 beams is built once
# for the three testsets below, since it is most of their cost. Deposition depends only on
# the geometry, and their targets differ at most in the capsule material.
wl_beams = nif_beams()
wl_op = DepositionOperator(hohlraum(; h = 0.8, capsule_h = 0.4, wall = nif_gold()), wl_beams)

@testset "capsule radius schedules" begin
    # A table is linear between its times and constant beyond its ends. A (times, R/R₀)
    # tuple is converted to a table.
    tab = TabulatedRadius([0.0, 5.0, 9.0], [1.0, 1.0, 0.5]; source = "test")
    @test radius_fraction(tab, 7.0) == 0.75 && radius_fraction(tab, -1.0) == 1.0 &&
          radius_fraction(tab, 20.0) == 0.5 && tab.source == "test"
    @test CapsuleAlbedo(radius = ([0.0, 5.0, 9.0], [1.0, 1.0, 0.5])).radius isa TabulatedRadius
    @test radius_fraction(nothing, 3.0) == 1.0 && radius_fraction(τ -> 0.5, 3.0) == 0.5
    @test_throws ArgumentError TabulatedRadius([0.0, 5.0, 5.0], [1.0, 0.9, 0.8])
    @test_throws ArgumentError TabulatedRadius([0.0, 5.0], [1.0])
    @test_throws ArgumentError TabulatedRadius([0.0, 5.0], [1.0, -0.1])
    # scaled: R(t) = radius_scale · base(t / time_scale), on a table and on a function
    ts = 0.0:0.0371:12.0
    sc = ScaledRadius(tab; time_scale = 1.1)
    @test all(isapprox(radius_fraction(sc, 1.1t), radius_fraction(tab, t); rtol = 1e-12) for t in ts)
    f = t -> 1 - 0.05t
    @test radius_fraction(ScaledRadius(f; time_scale = 2.0, radius_scale = 0.9), 4.0) ≈ 0.81 rtol = 1e-12
    nested = ScaledRadius(ScaledRadius(tab; time_scale = 1.1); time_scale = 0.5, radius_scale = 0.8)
    @test all(isapprox(radius_fraction(nested, 0.55t), 0.8 * radius_fraction(tab, t); rtol = 1e-12) for t in ts)
    @test occursin("derived", sc.source)
    @test_throws ArgumentError ScaledRadius(tab; time_scale = 0.0)
    # The schedules of the example are identical to the tables it built before the types
    # existed, for N221204 and for the Zylstra pair (N210808 capsule, with the minimum moved
    # to bang).
    k = kritcher2024_capsule()
    ok = findall(isfinite, k.n210808)
    ya = TabulatedAlbedo([0.0, 6.0, 9.0], [0.05, 0.16, 0.4])
    same(a, b) = all(albedo(CapsuleAlbedo(albedo = ya, radius = a, outside_absorptance = 0.1), t) ==
                     albedo(CapsuleAlbedo(albedo = ya, radius = b, outside_absorptance = 0.1), t) for t in ts)
    @test same(kritcher2024_radius(), (k.t, k.n221204))
    @test all(same(ScaledRadius(kritcher2024_radius(:n210808); time_scale = bang / 9.18),
                   ([k.t[ok]; 9.18] .* (bang / 9.18), [k.n210808[ok]; 0.055])) for bang in (9.37, 9.48))
    @test_throws ArgumentError kritcher2024_radius(:n230729)
    # A kinematic trajectory passes through its anchors exactly, is at rest at start and
    # bang, and is monotone.
    tr = TrajectoryRadius(; start = 3.864, peak_time = 9.09, peak_radius = 0.197, velocity = 383.0,
                          bang = 9.53, minimum = 0.055, radius = 1.050)
    v = 0.383 / 1.050
    @test radius_fraction(tr, 3.0) == 1.0 && radius_fraction(tr, 10.0) == 0.055
    @test radius_fraction(tr, 9.09) ≈ 0.197 / 1.050 rtol = 1e-12
    @test ForwardDiff.derivative(t -> radius_fraction(tr, t), 9.09) ≈ -v rtol = 1e-10
    @test abs(ForwardDiff.derivative(t -> radius_fraction(tr, t), 3.864 + 1e-9)) < 1e-8
    @test abs(ForwardDiff.derivative(t -> radius_fraction(tr, t), 9.53 - 1e-9)) < 1e-8
    @test all(diff([radius_fraction(tr, t) for t in ts]) .<= 0)
    @test_throws ArgumentError TrajectoryRadius(; start = 3.864, peak_time = 9.09, peak_radius = 0.197,
                                                velocity = 900.0, bang = 9.53, minimum = 0.055, radius = 1.050)
    # against Kritcher 2024 Fig. 1 (independent of its anchors): within 0.02 to peak velocity
    i = findall(t -> 3.0 <= t <= 9.0, k.t)
    @test maximum(abs(radius_fraction(tr, k.t[j]) - k.n221204[j]) for j in i) < 0.02
end

@testset "capsule albedo and energy budget" begin
    ca = CapsuleAlbedo(albedo = 0.2, radius = ([0.0, 5.0, 9.0], [1.0, 1.0, 0.5]))
    @test albedo(ca, 2.0) ≈ 0.2
    @test albedo(ca, 7.0) ≈ 1 - 0.8 * 0.75^2
    @test radius_fraction(ca, 20.0) == 0.5
    @test albedo(CapsuleAlbedo(radius = τ -> 0.5), 1.0) ≈ 1 - 0.8 / 4
    # The absorption outside the front is a share of the light that misses the effective
    # sphere. It is zero without a radius, and by default only the front absorbs.
    @test albedo(CapsuleAlbedo(radius = τ -> 0.5, outside_absorptance = 0.4), 1.0) ≈ 1 - 0.8 / 4 - 0.4 * 3 / 4
    @test albedo(CapsuleAlbedo(outside_absorptance = 0.4), 1.0) == 0.2
    @test albedo(CapsuleAlbedo(radius = ca.radius, outside_absorptance = 0.0), 7.0) == albedo(ca, 7.0)
    @test_throws ArgumentError CapsuleAlbedo(outside_absorptance = 1.5)
    ta = TemperatureAlbedo([100.0, 300.0], [0.4, 0.2])
    @test albedo(ta, 0.0, 200.0) ≈ 0.3 && albedo(ta, 0.0) ≈ 0.25
    @test albedo(CapsuleAlbedo(albedo = ta), 0.0, 300.0) ≈ 0.2

    t = hohlraum(; h = 0.8, capsule_h = 0.4, wall = nif_gold(),
                 capsule = Material(:ablator; albedo = CapsuleAlbedo(albedo = ta, radius = ca.radius)))
    m = RadiationModel(t)
    P = zeros(nelements(t))
    w = elements(t, :wall)
    P[w] .= 300.0 / length(w)
    sol = solve(m, P; time = 7.0)
    c = elements(t, :capsule)
    # E_cap: the smaller sphere's absorption at its (iterated) albedo
    αc = [albedo(ta, 7.0, radiation_temperature(sol.H[e])) for e in c]
    @test energy_balance(sol).absorbed[:capsule] ≈
          sum((1 .- αc) .* 0.75^2 .* sol.H[c] .* t.elem_area[c]) rtol = 1e-3

    # drive_history records the budget; energy_budget closes it
    beams = wl_beams
    op = wl_op
    pulse = PulseShape([0.0, 1.0, 6.0, 7.0], [0.0, 1.5, 1.5, 0.0])
    lpi = Backscatter(:inner23 => 0.1, :inner30 => ([0.0, 7.0], [0.0, 0.2]))
    h = drive_history(m, op, τ -> with_pulses(beams, pulse, τ), 0.0:0.5:7.0; lpi)
    b = energy_budget(h)
    @test b.setup ≈ 192 * pulse_energy(pulse)
    @test 0 < b.backscattered < 0.1 * b.setup
    @test b.coupled ≈ b.setup - b.backscattered
    total = b.backscattered + b.unabsorbed + sum(values(b.heating)) + sum(values(b.escaped)) +
            sum(values(b.transmitted); init = 0.0) + b.lost
    @test total ≈ b.setup rtol = 1e-6
    @test b.absorbed[:capsule] > 0 && haskey(b.escaped, :leh_top)
    @test b.heating[:wall] ≈ b.laser[:wall] - b.source[:wall] + b.absorbed[:wall]
    @test energy_budget(h; from = 1.0, to = 6.0).setup ≈ 192 * 1.5 * 5
end

@testset "wall-loss history" begin
    t = hohlraum(; h = 0.8, capsule_h = 0.4, wall = nif_gold())
    m = RadiationModel(t)
    beams = wl_beams
    op = wl_op
    # a foot at 1/8 of the peak power, then a step: the wall heated in the foot holds
    # little energy at the peak temperature
    pulse = PulseShape([0.0, 0.2, 4.0, 4.2, 9.0], [0.0, 0.2, 0.2, 1.6, 1.6])
    times = [0.5:0.5:4.0; 4.25; 4.5:0.5:9.0]
    rec = sol -> [radiation_temperature(x) for x in sol.H]
    on = drive_history(m, op, τ -> with_pulses(beams, pulse, τ), times; keep_albedo = true, record = rec)
    off = drive_history(m, op, τ -> with_pulses(beams, pulse, τ), times; keep_albedo = true, record = rec,
                        wall_history = false)
    wm = WallLossAlbedo()
    w = elements(t, :wall)
    s = 3.3 / 0.62
    # each wall element's albedo is the constant-T loss at its effective time
    # t_eff = ∫ (T/1 heV)^s dt / (T/1 heV)^s (trapezoidal over the steps; constant T
    # before the first step)
    err_on = err_off = 0.0
    for e in w
        T = [r[e] for r in on.record]
        I = times[1] * (T[1] / 100)^s
        for k in eachindex(times)
            k > 1 && (I += (times[k] - times[k-1]) * ((T[k-1] / 100)^s + (T[k] / 100)^s) / 2)
            err_on = max(err_on, abs(on.albedo[k][e] - albedo(wm, I / (T[k] / 100)^s, T[k])))
            err_off = max(err_off, abs(off.albedo[k][e] - albedo(wm, times[k], off.record[k][e])))
        end
    end
    @test err_on < 2e-3 && err_off < 2e-3
    # identical in the foot's first step; after the step the wall loses more, and the
    # drive then rises toward the constant-T history's
    @test on.Tr[1] ≈ off.Tr[1] rtol = 1e-8
    k1, k2 = findfirst(==(4.5), times), findfirst(==(9.0), times)
    @test on.wall_albedo[k1] < off.wall_albedo[k1] - 0.03
    @test on.Tr[k1] < off.Tr[k1] - 5
    @test on.Tr[k2] - on.Tr[k1] > off.Tr[k2] - off.Tr[k1] + 5
    @test abs(on.Tr[k2] - off.Tr[k2]) < abs(on.Tr[k1] - off.Tr[k1])
end

@testset "wall re-emission" begin
    t = hohlraum(; h = 0.8, capsule_h = 0.4, wall = nif_gold())
    m = RadiationModel(t)
    beams = wl_beams
    op = wl_op
    w = elements(t, :wall)
    # Each step records the incident-flux temperature of each element and the net flux into
    # it, (1 − α) H − E. Here E is the emission the history adds to the source; `nif_gold()`
    # converts as `nif_conversion()` at the time of the step.
    rec = sol -> (T = radiation_temperature.(sol.H),
                  F = (1 .- sol.albedo) .* sol.H .-
                      (sol.source .- conversions(t, sol.time) .* sol.laser ./ t.elem_area))
    # Under a rising drive no element falls below its running maximum, so the albedo is
    # unchanged.
    rise = PulseShape([0.0, 0.2, 4.0, 4.2, 9.0], [0.0, 0.2, 0.2, 1.6, 1.6])
    times = [0.5:0.5:4.0; 4.25; 4.5:0.5:9.0]
    on = drive_history(m, op, τ -> with_pulses(beams, rise, τ), times; keep_albedo = true)
    off = drive_history(m, op, τ -> with_pulses(beams, rise, τ), times; keep_albedo = true,
                        wall_release = false)
    @test on.albedo == off.albedo && on.Tr == off.Tr && on.moments == off.moments
    @test all(iszero, on.released[:wall]) && energy_budget(on).released[:wall] == 0

    # a 40% droop after a flat peak
    drop = PulseShape([0.0, 0.2, 4.0, 4.2, 7.0, 7.5, 9.0], [0.0, 0.2, 0.2, 1.6, 1.6, 0.96, 0.96])
    times = [0.5:0.5:7.0; 7.1:0.1:9.0]
    on = drive_history(m, op, τ -> with_pulses(beams, drop, τ), times; record = rec, tol = 1e-10)
    off = drive_history(m, op, τ -> with_pulses(beams, drop, τ), times; wall_release = false, tol = 1e-10)
    k7, k75, k9 = (findfirst(≈(x), times) for x in (7.0, 7.5, 9.0))
    @test on.Tr[1:k7] == off.Tr[1:k7]
    # The wall gives energy back, so the drive falls less, and it never rises above the
    # peak value.
    @test on.Tr[k75] > off.Tr[k75] + 2
    # once the drive holds again the cooled wall takes energy back in: the two converge
    @test abs(on.Tr[k9] - off.Tr[k9]) < 0.25 * (on.Tr[k75] - off.Tr[k75])
    @test maximum(on.Tr[k7+1:end]) < on.Tr[k7] + 0.5
    @test on.wall_albedo[k75] > off.wall_albedo[k75]
    b = energy_budget(on)
    total = b.backscattered + b.unabsorbed + sum(values(b.heating)) + sum(values(b.escaped)) +
            sum(values(b.transmitted); init = 0.0) + b.lost
    @test total ≈ b.setup rtol = 1e-9
    @test 0 < b.released[:wall] < b.absorbed[:wall]
    @test b.absorbed[:wall] < energy_budget(off).absorbed[:wall]
    # each element's net flux is the heating loss at its running maximum less the
    # Duhamel response to its deficit, evaluated here from the recorded temperatures
    # (wall loss Lindl's: c = 0.32, p = −0.7, q = −0.38; a = 3.3, b = 0.62; the model's `release`)
    wm = WallLossAlbedo()
    a_, b_ = 3.3, 0.62
    φ(T) = (T / 100)^a_
    r(T) = (T / 100)^(a_ / b_)
    err = 0.0
    for e in w
        T = [x.T[e] for x in on.record]
        Tm = accumulate(max, T)
        D = φ.(Tm) .- φ.(T)
        I = 0.0
        for k in eachindex(times)
            I = k == 1 ? times[1] * r(T[1]) : I + (times[k] - times[k-1]) * (r(Tm[k-1]) + r(Tm[k])) / 2
            te = I / r(Tm[k])
            L = (1 - albedo(wm, te, Tm[k])) * SIGMA_SB * Tm[k]^4
            C = wm.release * L * te^(1 - b_) / (b_ * φ(Tm[k]))
            G = sum((D[j] - D[j-1]) / (times[j] - times[j-1]) *
                    ((times[k] - times[j-1])^b_ - (times[k] - times[j])^b_) for j in 2:k; init = 0.0)
            F = L - C * G
            err = max(err, abs(on.record[k].F[e] - F) / (SIGMA_SB * T[k]^4))
        end
    end
    @test err < 1e-6
    # the release converges with the step: 0.1 against 0.05 ns steps after the droop
    fine = [0.5:0.5:7.0; 7.05:0.05:9.0]
    hf = drive_history(m, op, τ -> with_pulses(beams, drop, τ), fine)
    for x in (7.5, 8.0, 9.0)
        @test hf.Tr[findfirst(≈(x), fine)] ≈ on.Tr[findfirst(≈(x), times)] atol = 0.1
    end
end

# Runs a one-dimensional wall at the incident temperature T(t) (100 eV units) with the gas
# heated by the laser flux Q(t) (MJ/(ns cm²)) over the path ℓ (cm), with the flux limiter
# f, and the exhaust mass flux and power X(t) per unit wall area. With a conversion
# efficiency η(t), the corona receives the share 1 − η of the laser that the gas passes.
# Returns, at each of `times`, the radiation energy absorbed, the laser energy that the
# gas absorbed, the gold energy and the gas and exhaust energy (MJ/cm²), and the wall.
function _ablating_run(T, times; mgas = 0.0, L = 0.129, Q = t -> 0.0, ℓ = 0.49, f = 0.15,
                       X = t -> (0.0, 0.0), η = nothing)
    B = Briareus
    w = B._Wall1D(220, 20, mgas, L)
    t = E = 0.0
    return map(times) do stop
        while stop - t > 1e-12
            dt = min(0.002, B._aw_dt(w), stop - t)
            B._aw_hydro!(w, dt)
            B._aw_heat_gas!(w, Q(t + dt / 2), ℓ, dt)
            B._aw_inject!(w, X(t + dt / 2)..., dt)
            B._aw_split!(w)
            if η === nothing
                B._aw_conduct!(w, f, dt)
            else
                ηt = η(t + dt / 2)
                B._aw_heat_corona!(w, (1 - ηt) * Q(t + dt / 2) * (1 - w.gas_fraction), dt)
                B._aw_conduct_corona!(w, f, ηt, dt)
            end
            E += dt * B._aw_radiation!(w, T(t + dt), dt)
            t += dt
        end
        (; E, laser = w.gas_laser, gold = B._aw_gold_internal(w) + B._aw_gold_kinetic(w),
         gas = B._aw_gas_energy(w), edge = -w.x[1], wall = copy(w))
    end
end

@testset "ablating wall" begin
    B = Briareus
    # Without gas the wall is the ablating gold wall of examples/late_time_wall.jl, which
    # reproduces the self-similar solution of Hammer and Rosen. Its constant-temperature
    # loss E = K T^a t^b, fitted there at 200 and 300 eV over 1–2 ns, is K = 0.004594,
    # a = 3.419, b = 0.643 (`release` mode; research notes, "The ablating wall: flux
    # limiter, corona, and release").
    e31, e32 = [r.E for r in _ablating_run(t -> 3.0, (1.0, 2.0))]
    e22 = only(_ablating_run(t -> 2.0, (2.0,))).E
    b = log2(e32 / e31)
    a = log(e32 / e22) / log(1.5)
    @test isapprox(e32 / (3^a * 2^b), 0.0045936; rtol = 2e-4) && isapprox(a, 3.4187; atol = 1e-3) &&
          isapprox(b, 0.6425; atol = 1e-3)
    # Between hot and cold gold that is optically thin, the flux limiter gives the
    # free-streaming flux c E = 4σT⁴, with T⁴ the mean of the two sides.
    w = B._Wall1D(40, 0, 0.0, 0.0; q = 1.0)
    w.V .= 1e7
    w.T .= [fill(3.0, 20); fill(0.5, 20)]
    w.e .= B._aw_e.(w.T, w.V)
    e0 = copy(w.e)
    B._aw_radiation!(w, 3.0, 1e-9)
    @test sum(w.dm[i] * (w.e[i] - e0[i]) for i in 21:40) / 1e-9 ≈ 4B._AW_SIGMA * (3.0^4 + 0.5^4) / 2 rtol = 0.01
    # The inverse-bremsstrahlung coefficient in Kruer's form, (ν_c/c)(n_e/n_c)²/√(1 − n_e/n_c),
    # with ν_c the collision rate at the critical density: 0.3 mg/cm³ of He at 3 keV.
    ne = B._AW_HE_NE * 3e-4
    lnΛ = 24 - log(sqrt(ne) / 3000)
    νc = 2.91e-6 * 2 * B._AW_NC * lnΛ * 3000^-1.5
    @test B._aw_ib(1 / 3e-4, 30.0) ≈ νc / 2.99792458e10 * (ne / B._AW_NC)^2 / sqrt(1 - ne / B._AW_NC) rtol = 1e-12
    # With the helium of a 0.3 mg/cm³ fill over a 1.29 mm column and a NIF-like laser flux,
    # the gold and the gas hold the absorbed radiation plus the laser energy in the gas, and
    # the gold surface stays inside the reflecting plane.
    Q = t -> 1e-3 * (t < 5 ? 40.0 : 440.0) / 2.75
    T = t -> 1.0 + 2clamp(t - 4, 0, 1)
    rows = _ablating_run(T, (3.0, 6.0, 8.0); mgas = 3e-4 * 0.129, Q)
    @test all(r -> abs(r.gold + r.gas - r.E - r.laser) < 2e-3 * (r.E + r.laser), rows)
    @test all(r -> 0 < r.edge < 0.129, rows)
    @test all(r -> r.wall.gas_fraction < 0.25 && r.laser > 0, rows)
    free = _ablating_run(T, (8.0,))
    # The gas tamps the blow-off: the wall loses less, and less of it is kinetic energy.
    @test rows[end].E < free[end].E
    @test B._aw_gold_kinetic(rows[end].wall) < B._aw_gold_kinetic(free[end].wall)
    # Electron conduction carries gas energy into the gold. It cools the gas, which then
    # absorbs more of the laser.
    hot = only(_ablating_run(T, (8.0,); mgas = 3e-4 * 0.129, Q, f = 0.0))
    @test rows[end].wall.gas_conducted > 0 && hot.wall.gas_conducted == 0
    @test B._aw_gas_temperature(rows[end].wall) < B._aw_gas_temperature(hot.wall) && rows[end].laser > hot.laser

    # The Spitzer conductivity: Spitzer's 1.84e-5 T^5/2/lnΛ erg/(s cm K) at Z = 1 (Physics of
    # Fully Ionized Gases, 1962) times his Z = 2 to Z = 1 ratio of ε δ_T / Z, 0.774.
    @test B._AW_SH * 1e22 / 1.160452e6^3.5 ≈ 1.84e-5 * 0.774 rtol = 0.02
    # At a small flux limiter the interface flux from hot gas into cold gold is the limiter
    # times the free-streaming flux n_e T_e (T_e/m_e)^1/2, here in SI and then MJ/(ns cm²).
    w = B._Wall1D(220, 20, 3e-4 * 0.129, 0.129)
    w.ge .= 30 * B._AW_HE_E
    ne = B._AW_HE_NE * 3e-4
    Te = 3000 * 1.602176634e-19
    qfs = ne * 1e6 * Te * sqrt(Te / 9.1093837015e-31) * 1e-4 * 1e-15
    E0 = B._aw_gold_internal(w) + B._aw_gas_energy(w)
    B._aw_conduct!(w, 1e-3, 1e-6)
    @test w.gas_conducted ≈ 1e-3 * qfs * 1e-6 rtol = 1e-3
    # Conduction alone conserves the energy of the gold and gas to round-off.
    for _ in 1:200
        B._aw_conduct!(w, 0.15, 1e-3)
    end
    @test B._aw_gold_internal(w) + B._aw_gas_energy(w) ≈ E0 rtol = 1e-12
    # The exhaust enters with exactly its power and mass, and the zone splits conserve both.
    w = B._Wall1D(220, 20, 3e-4 * 0.129, 0.129)
    M0, t, err = sum(w.gm), 0.0, 0.0
    while t < 1.0
        dt = min(2e-3, B._aw_dt(w), 1.0 - t)
        E1 = B._aw_gas_energy(w)
        B._aw_inject!(w, 4e-4, 0.014, dt)
        B._aw_split!(w)
        err = max(err, abs(B._aw_gas_energy(w) - E1 - 0.014dt) / (0.014dt))
        B._aw_hydro!(w, dt)
        t += dt
    end
    @test err < 1e-9 && length(w.gm) - w.nhe > 5 && isapprox(w.exhaust_in, 0.014; rtol = 1e-12)
    @test sum(w.gm) - M0 ≈ 4e-4 rtol = 1e-12
    # A history-like drive with the exhaust of an N221204-like capsule (1.05 mm radius,
    # 35% absorption, rocket mass flux): the column conserves energy, and the exhaust
    # stops the gold blow-off.
    X = t -> (1e-3 * RocketModel().Cj * (100T(t))^3 * 0.0503, 0.35 * B._AW_SIGMA * T(t)^4 * 0.0503)
    ex = only(_ablating_run(T, (8.0,); mgas = 3e-4 * 0.129, Q, X))
    @test abs(ex.gold + ex.gas - ex.E - ex.laser - ex.wall.exhaust_in) < 5e-3 * (ex.E + ex.laser + ex.wall.exhaust_in)
    @test ex.edge < rows[end].edge && B._aw_gold_kinetic(ex.wall) < B._aw_gold_kinetic(rows[end].wall)

    # The gold corona absorbs in Kruer's form at Z = 50 with the Coulomb logarithm of the
    # NRL Plasma Formulary for T_e < 10 Z² eV, and the light does not pass the critical
    # density, 0.0593 g/cm³ of gold.
    ne = B._AW_NC / 2
    lnΛ = 23 - log(sqrt(ne) * 50 * 2000^-1.5)
    V = B._AW_AU_NE / ne
    @test B._aw_ib_au(V, 20.0) ≈ 2.91e-6 * 50 * ne * lnΛ * 2000^-1.5 / 2.99792458e10 / 2 / sqrt(0.5) rtol = 1e-12
    @test B._aw_ib_au(0.99 / 0.0593, 20.0) == Inf && B._aw_ib_au(1.01 / 0.0593, 20.0) < Inf
    # Conduction through the corona and the gas conserves energy to round-off, with heat
    # flowing from a hot corona into the gas and from hot gas into the gold.
    w = B._Wall1D(220, 20, 3e-4 * 0.129, 0.129)
    w.V[1:10] .= 1 / 0.01
    w.x .= [0.0; cumsum(w.dm .* w.V)]
    w.h[1:10] .= 20 * B._AW_AU_E
    w.ge[11:20] .= 40 * B._AW_HE_E
    E0 = B._aw_gold_internal(w) + B._aw_gas_energy(w)
    for _ in 1:200
        B._aw_conduct_corona!(w, 0.15, 0.9, 1e-3)
    end
    @test B._aw_gold_internal(w) + B._aw_gas_energy(w) ≈ E0 rtol = 1e-12
    @test B._aw_corona_zones(w) == 10 && w.h[11] == 0 && all(>(0), w.h[1:10])
    # In a uniform corona, the light passes twice and reflects at the critical density, so
    # the share absorbed between the surface and the optical depth τ of a corona of depth τc
    # is (1 − e^−τ + e^(τ − 2τc) − e^−2τc) / (1 − e^−2τc). No light heats denser gold.
    function corona_wall(ρ, ρm)
        w = B._Wall1D(220, 20, 3e-4 * 0.129, 0.129)
        w.V[1:10] .= 1 / ρ
        w.V[10] = 1 / ρm
        w.x .= [0.0; cumsum(w.dm .* w.V)]
        w.h[1:10] .= 20 * B._AW_AU_E
        return w
    end
    w = corona_wall(0.03, 0.03)
    h0 = copy(w.h)
    τ = [0.0; cumsum(B._aw_ib_au(w.V[i], B._aw_te(w, i)) * (w.x[i+1] - w.x[i]) for i in 1:10)]
    τ[end] = τ[end-1] + B._aw_critical_share(w, 10) * (τ[end] - τ[end-1])
    B._aw_heat_corona!(w, 2e-3, 1e-3)
    absorbed = cumsum((w.h .- h0) .* w.dm)
    @test absorbed[1:10] ≈ 2e-6 .* (1 .- exp.(-τ[2:end]) .+ exp.(τ[2:end] .- 2τ[end]) .- exp(-2τ[end])) ./
                           (1 - exp(-2τ[end])) rtol = 1e-9
    @test all(iszero, w.h[11:end]) && w.corona_in ≈ 2e-6
    # A zone that expands through the critical density joins the corona without a jump in
    # the deposition.
    below, above = map((1 - 1e-9, 1 + 1e-9)) do s
        w = corona_wall(0.03, s * B._AW_AU_RHOC)
        h0 = copy(w.h)
        B._aw_heat_corona!(w, 2e-3, 1e-3)
        w.h .- h0
    end
    @test maximum(abs, below .- above) < 1e-3 * maximum(above)
    # The corona receives the unconverted laser light (1 − η, η = 0.7 t^0.12 of Lindl). It
    # heats the gas, which then absorbs less of the laser, and the column conserves energy.
    η = t -> min(0.95, 0.7 * max(t, 0.1)^0.12)
    co = only(_ablating_run(T, (8.0,); mgas = 3e-4 * 0.129, Q, η))
    @test abs(co.gold + co.gas - co.E - co.laser - co.wall.corona_in) < 3e-3 * (co.E + co.laser + co.wall.corona_in)
    @test co.wall.corona_in > 0 && B._aw_corona_energy(co.wall) > 0
    @test B._aw_gas_temperature(co.wall) > B._aw_gas_temperature(rows[end].wall) && co.laser < rows[end].laser

    # In a history the gas removes light from the deposition, the budget closes, and the
    # energy that the walls absorb equals the energy that they, the gas, and the exhaust
    # hold, less the laser energy in the gas and the corona and the exhaust energy that
    # entered. The exhaust energy equals the energy that the capsule absorbs.
    t = hohlraum(; h = 0.8, capsule_h = 0.4, wall = nif_gold())
    # The gas volume of the default hohlraum (radius 2.875, length 9.4) less its 0.9 mm
    # capsule, to the faceting of the mesh.
    @test first(B._gas_volume(t, elements(t, :wall, :cap_top, :cap_bottom))) ≈
          π * 2.875^2 * 9.4 - 4 / 3 * π * 0.9^3 rtol = 0.01
    m = RadiationModel(t)
    pulse = PulseShape([0.0, 0.2, 2.0, 2.2, 3.0], [0.0, 0.2, 0.2, 1.6, 1.6])
    times = [0.25:0.25:3.0;]
    ba = τ -> with_pulses(wl_beams, pulse, τ)
    h = drive_history(m, wl_op, ba, times; mband = nothing,
                      ablating = AblatingWall(fill = 0.3, exhaust = RocketModel()))
    eb = energy_budget(h)
    total = eb.backscattered + eb.unabsorbed + eb.gas + sum(values(eb.heating)) + sum(values(eb.escaped)) +
            sum(values(eb.transmitted); init = 0.0) + eb.lost
    @test total ≈ eb.setup rtol = 1e-6
    @test eb.gas > 0 && h.gas[end] > 0 && issorted(h.ablating.gas_temperature)
    # The records start at the first step, so the energy held then is subtracted. The gas
    # conducts its laser energy into the gold, which re-emits it, so the net x-ray
    # absorption is a small difference. The trapezoids of the step-end fluxes agree with
    # the walls to 0.3% of the laser energy in the gas at 0.25 ns steps.
    a = h.ablating
    held(k) = a.wall[k] + a.gas[k] + a.exhaust[k] - a.exhaust_injected[k] - a.corona_deposited[k]
    @test sum(eb.absorbed[c] for c in (:wall, :cap_top, :cap_bottom)) ≈ held(length(times)) - held(1) - eb.gas atol = 0.005eb.gas
    @test a.exhaust[end] > 0 && a.corona[end] > 0 && a.corona_deposited[end] > 0
    # Both are trapezoids of the converged step-end capsule absorption.
    @test a.exhaust_injected[end] - a.exhaust_injected[1] ≈ eb.absorbed[:capsule] rtol = 1e-4
    # The band iteration converges on long steps through a foot, while the gold zones pass
    # the critical density. The temperature at 1 ns differs little from that on short steps.
    foot = τ -> with_pulses(wl_beams, PulseShape([0.0, 0.2, 3.0], [0.0, 0.16, 0.16]), τ)
    walls = AblatingWall(fill = 0.3, band = 12.0, zones = 120)
    long, short = [drive_history(m, wl_op, foot, [Δ:Δ:1.0;]; mband = nothing, ablating = walls).Tr[end] for Δ in (0.5, 0.25)]
    @test long ≈ short rtol = 0.02
    @test_throws ArgumentError drive_history(m, wl_op, ba, times; ablating = AblatingWall(), wall_history = false)
    @test_throws ArgumentError AblatingWall(fill = -1)
    @test_throws ArgumentError AblatingWall(flux_limiter = -0.1)
end
wl_beams = wl_op = nothing   # the operator (~170 MB) is not kept for the rest of the suite

@testset "N221204 delivered pulse and Dante 1" begin
    p = n221204_pulse()
    @test keys(p) == (:t, :power, :dante1)
    @test p.t[1] == 0 && p.t[end] ≈ 9.6 && all(diff(p.t) .≈ 0.05)
    @test pulse_energy(PulseShape(p.t, p.power)) ≈ 2050 rtol = 0.005      # 2.05 MJ
    @test maximum(p.power) ≈ 448 atol = 3
    @test all(>(425), p.power[5.6 .<= p.t .<= 7.9])
    ok = isfinite.(p.dante1)
    @test p.t[ok][1] ≈ 3.3 && p.t[ok][end] ≈ 9.4
    k = argmax(replace(p.dante1, NaN => -Inf))
    @test p.dante1[k] ≈ 311.9 atol = 0.1
    @test p.t[k] ≈ 8.3
end

@testset "Zylstra 2022 LEH pair: pulses and Dante" begin
    z = zylstra2022_fig2()
    @test keys(z) == (:t, :power_n191118, :dante_n191118, :power_n210601, :dante_n210601, :bang)
    @test z.t[1] == 0 && z.t[end] ≈ 10.85 && all(diff(z.t) .≈ 0.05)
    @test pulse_energy(PulseShape(z.t, z.power_n191118)) ≈ 1623 rtol = 0.002
    @test pulse_energy(PulseShape(z.t, z.power_n210601)) ≈ 1663 rtol = 0.002
    @test maximum(z.power_n191118) ≈ 470.6 atol = 0.5
    @test maximum(z.power_n210601) ≈ 398.9 atol = 0.5
    for (d, t0) in ((z.dante_n191118, 3.5), (z.dante_n210601, 1.6))
        ok = isfinite.(d)
        @test z.t[ok][1] ≈ t0 atol = 0.05
        @test all(ok[findfirst(ok):end])
    end
    @test z.bang == (n191118 = 9.37, n210601 = 9.48)
    # "comparable until ~7.5 ns": the 3.64 mm LEH shot is the hotter one before it
    at(d, x) = d[findfirst(≈(x), z.t)]
    @test 0 < at(z.dante_n191118, 6.5) - at(z.dante_n210601, 6.5) < 10
    @test at(z.dante_n210601, 8.0) > at(z.dante_n191118, 8.0)
end

@testset "hohlraum hydrodynamic scaling (Weber et al. 2026)" begin
    # Under hydrodynamic scaling (all lengths and times * S), Lindl wall loss falls as
    # t^-0.38 ~ S^-0.38 while LEH and capsule areas scale as S^2. Scaling power as S^2
    # therefore overdrives Tr, whereas Weber et al. (arXiv:2612.00400, Sec. II-III) P_L ~ S^1.6
    # keeps peak Tr substantially closer to S = 1 while shifting energy share from wall to LEH/capsule.
    pulse_t = [0.0, 0.5, 4.0, 5.5, 8.0]
    pulse_p = [0.0, 25.0, 25.0, 420.0, 420.0]
    sample_t = [1.0, 4.0, 6.0, 8.0]
    function run_scale(S, pexp)
        t = hohlraum(; length = 11.24 * S, radius = 3.20 * S, leh_radius = 1.82 * S,
                     capsule_radius = 1.135 * S, h = 2.0 * S, capsule_h = 1.0 * S,
                     wall = Material(:DU; albedo = du_wall_loss(), conversion = 0.9),
                     capsule = Material(:ablator; albedo = 2 / 7, conversion = 0.3))
        m = RadiationModel(t; closed = true)
        quads = [remake(b; aim = Vec3(0.0, 0.0, (b.port[3] >= 0 ? 4.5 : -4.5) * S),
                        spot = SuperGaussianSpot(b.spot.a * S, b.spot.b * S;
                                                 order = b.spot.order, angle = b.spot.angle),
                        defocus = b.defocus * S, power = 1.0) for b in nif_quads(; power = 1.0)]
        op = DepositionOperator(t, quads)
        p = PulseShape(pulse_t .* S, (pulse_p ./ length(quads)) .* (S^pexp))
        hist = drive_history(m, op, τ -> with_pulses(quads, p, τ), sample_t .* S; mband = nothing)
        bud = energy_budget(hist)
        Ex = sum(values(bud.source))
        Ewall = bud.absorbed[:wall] + bud.absorbed[:cap_top] + bud.absorbed[:cap_bottom]
        Ecap = bud.absorbed[:capsule]
        return (; peak_Tr = maximum(hist.Tr), wall_share = Ewall / Ex, cap_share = Ecap / Ex)
    end
    r1 = run_scale(1.0, 1.6)
    r18_area = run_scale(1.8, 2.0)
    r18_weber = run_scale(1.8, 1.6)

    # S^2.0 overdrives Tr while S^1.6 underdrives at constant conversion; the constant-Tr
    # power exponent sits near the sink-weighted value f_wall * 1.62 + (1 - f_wall) * 2.0 (~1.85).
    @test r18_area.peak_Tr > r1.peak_Tr + 5.0
    @test r18_weber.peak_Tr < r1.peak_Tr - 5.0
    α_eff = 1.6 + 0.4 * (r1.peak_Tr - r18_weber.peak_Tr) / (r18_area.peak_Tr - r18_weber.peak_Tr)
    @test 1.75 < α_eff < 1.92
    # Wall loss share falls with scale as wall albedo rises (~t^0.38).
    @test r18_weber.wall_share < r1.wall_share
    @test r18_weber.cap_share > r1.cap_share
end
