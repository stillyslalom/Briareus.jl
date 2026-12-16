# Thin-foil burnthrough tests. The Marshak heat front is checked against closed forms and
# published self-similar solutions; the file also covers the post-burnthrough transmission,
# the albedo transition with its energy accounting, the factor cache, and per-element
# tracking in `drive_history`.

@testset "heat front" begin
    f = HeatFront()
    c, a, b = f.coefficient, f.temperature_exponent, f.time_exponent
    # At constant temperature the closed form holds on any grid.
    ts = [0.0, 0.03, 0.1, 0.4, 0.45, 1.0, 2.5, 3.0]
    @test heat_front(f, ts, fill(250.0, length(ts)))[2:end] ≈ c .* 2.5^a .* ts[2:end] .^ b rtol = 1e-13
    @test heat_front(f, ts, zeros(length(ts))) == zeros(length(ts))
    # ramp T = T₀ tᵏ: the integral rule's closed form m = c (1 + k a/b)^(-b) T(t)^a t^b,
    # reached by the trapezoidal integral on a fine grid (the integrand ~ t^(ka/b) has an
    # integrable kink at 0, so the error falls as Δt^(1 + ka/b))
    ramp(k, T0, t) = T0 * t^k
    rule(k) = c * (1 + k * a / b)^(-b)
    for k in (0.123, 0.182)
        ts = range(0, 4; length = 40001)
        m = heat_front(f, ts, ramp.(k, 100.0, ts))
        @test m[end] ≈ rule(k) * (4^k)^a * 4^b rtol = 1e-4
    end
    # The rule is checked against the exact self-similar solutions of the subsonic gold
    # wave. Hammer & Rosen, Phys. Plasmas 10, 1829 (2003), eq. 112, give m₀ = 9.51e-4 at q₀
    # = 0 (c in this package) and 7.13e-4 at q₀ = 1 (k = 0.182). Shussman & Heizler, Phys.
    # Plasmas 22, 082109 (2015), eqs. 35-36, give 10.17e-4 at constant T and 8.32e-4 at
    # constant flux (k = 0.123). The ratios m(k)/m(0) of the rule are 2.2% and 0.7% high,
    # because a single drive integral cannot carry the dependence of the profile shape on
    # the drive history.
    @test rule(0.182) / c ≈ 7.13 / 9.51 rtol = 0.025
    @test rule(0.123) / c ≈ 8.32 / 10.17 rtol = 0.01
    # and the ablated mass at 4 ns for T_s = t^0.182 heV, 2.2-2.4e-3 g/cm² in Hammer &
    # Rosen's HYDRA runs and analytic curve (their Fig. 4b)
    @test 2.2e-3 < rule(0.182) * (4^0.182)^a * 4^b < 2.45e-3
end

@testset "foil transmission" begin
    # Lester et al., Phys. Rev. E 114, L023201 (2026), eq. 2: F_trans = (4/3) F_inc / (τ + 2/3)
    for τ in (2 / 3, 1.0, 3.4, 5.0, 7.2, 20.0)
        @test eddington_transmission(τ) ≈ (4 / 3) / (τ + 2 / 3) rtol = 1e-15
    end
    @test eddington_transmission(5.0) == 4 / 17                # τ ∼ 5 at 2.5 µm: 23.5%
    @test eddington_transmission(0.0) == eddington_transmission(0.5) == 1    # capped below τ = 2/3
    @test_throws DomainError eddington_transmission(-1.0)
    @test ForwardDiff.derivative(eddington_transmission, 5.0) ≈ -12 / 17^2 rtol = 1e-14
    # the default: τ linear in areal mass from τ = 5 at 2.5 µm of solid gold
    bt = BurnthroughAlbedo(thickness = 2.5)
    @test optical_depth(bt) == 5 && bt.transmission == 4 / 17 && bt.after === nothing
    for x in (0.8, 1.7, 3.6)
        m = BurnthroughAlbedo(thickness = x)
        @test optical_depth(m) ≈ 5x / 2.5 rtol = 1e-14
        @test m.transmission ≈ 4 / (3 * 5x / 2.5 + 2) rtol = 1e-14
    end
    @test BurnthroughAlbedo(thickness = 1.7).transmission ≈ 0.328 atol = 1e-3
    @test BurnthroughAlbedo(thickness = 3.6).transmission ≈ 0.169 atol = 1e-3
    @test optical_depth(BurnthroughAlbedo(thickness = 5.0, density = 9.65)) ≈ 5   # same areal mass
    # an explicit transmission, or an explicit `after` instead
    @test BurnthroughAlbedo(thickness = 2.5, transmission = 0.4).transmission == 0.4
    bo = BurnthroughAlbedo(thickness = 2.5, after = 0)
    @test bo.transmission === nothing && bo.after isa ConstantAlbedo
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.5, after = 0, transmission = 0.2)
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.5, transmission = 1.2)
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.5, transmission = -0.1)
end

@testset "burnthrough albedo" begin
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 0.0)
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 1.0, width = -0.1)
    bt = BurnthroughAlbedo(thickness = 2.0)
    @test areal_mass(bt) ≈ 19.3 * 2e-4
    f = bt.front
    # At constant temperature, t_b = (m / c T^a)^(1/b).
    tb300 = (areal_mass(bt) / (f.coefficient * 3^f.temperature_exponent))^(1 / f.time_exponent)
    @test burnthrough_time(bt, [0.0, 0.1, 5.0], [300.0, 300.0, 300.0]) ≈ tb300 rtol = 1e-13
    @test burnthrough_time(bt, [0.0, 0.1], [300.0, 300.0]) == Inf
    # the crossing inside a step solves the trapezoid's quadratic exactly
    r(T) = (T / 100)^(f.temperature_exponent / f.time_exponent)
    times, Tr = [0.0, 2.0], [150.0, 320.0]
    tb = burnthrough_time(bt, times, Tr)
    s = (r(Tr[2]) - r(Tr[1])) / 2
    @test r(Tr[1]) * tb + s * tb^2 / 2 ≈ (areal_mass(bt) / f.coefficient)^(1 / f.time_exponent) rtol = 1e-12
    # a thicker foil burns through later; the estimate ignores an explicit time
    @test burnthrough_time(BurnthroughAlbedo(thickness = 3.6), [0.0, 5.0], [300.0, 300.0]) > tb300
    @test burnthrough_time(BurnthroughAlbedo(thickness = 2.0, burnthrough = 0.1), [0.0, 5.0],
                           [300.0, 300.0]) ≈ tb300
    # The albedo is wall-like before t_b and (1 - T) α_before from t_b + width, where the
    # transmitted part T leaves and the rest is re-emitted as before. A smooth step s joins
    # the two, and along it the transmitted fraction is s T.
    w = WallLossAlbedo()
    αw = albedo(w, 3.0, 250.0)
    T = bt.transmission                                             # 2 µm: τ = 4, T = 2/7
    @test T ≈ 2 / 7 rtol = 1e-15
    @test albedo(bt, 3.0, 250.0) == αw                              # intact without a time
    @test albedo(bt, 3.0, 250.0; burnthrough = 3.0) == αw
    @test albedo(bt, 3.0, 250.0; burnthrough = 2.5) == (1 - T) * αw
    @test albedo(bt, 3.0, 250.0; burnthrough = 2.8) ≈ αw * (1 - T / 2) rtol = 1e-15
    @test albedo(bt, 3.0, 250.0; burnthrough = NaN) == αw
    parts(m, tb) = Briareus._burnthrough_split(m, 3.0, 250.0, tb)
    @test parts(bt, 3.0) == (αw, αw, 0.0)                           # nothing transmitted intact
    @test parts(bt, 2.5) == ((1 - T) * αw, αw, T)
    @test all(parts(bt, 2.8) .≈ (αw * (1 - T / 2), αw, T / 2))
    # an explicit `after`: the albedo steps to it, and the loss beyond the intact foil's
    # counts as transmitted. `after = 0` is the open hole, the default before
    # `transmission` (these are the old default's checks).
    bo = BurnthroughAlbedo(thickness = 2.0, after = 0.0)
    @test albedo(bo, 3.0, 250.0; burnthrough = 2.5) == 0.0
    @test albedo(bo, 3.0, 250.0; burnthrough = 2.8) ≈ αw / 2
    @test parts(bo, 2.5) == (0.0, αw, αw) && parts(bo, 3.0) == (αw, αw, 0.0)
    @test albedo(BurnthroughAlbedo(thickness = 2.0, transmission = 1.0), 3.0, 250.0; burnthrough = 2.5) == 0.0
    be = BurnthroughAlbedo(thickness = 2.0, burnthrough = 1.0, after = 0.2, width = 0.0)
    @test albedo(be, 0.99, 250.0) == albedo(w, 0.99, 250.0) && albedo(be, 1.0, 250.0) ≈ 0.2
    @test albedo(be, 0.5, 250.0; burnthrough = 0.4) ≈ 0.2          # per-element time wins
    bc = BurnthroughAlbedo(thickness = 1.0, before = 0.8, burnthrough = 2.0)   # τ = 2, T = 1/2
    @test bc.before isa ConstantAlbedo && albedo(bc, 1.0) == 0.8 && albedo(bc, 3.0) == 0.4
    @test albedo(BurnthroughAlbedo(thickness = 1.0, before = 0.8, burnthrough = 2.0, after = 0), 3.0) == 0.0

    # --- in a hohlraum: solve, the factor cache, and the energy balance
    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    foil(; kwargs...) = Material(:Au; albedo = BurnthroughAlbedo(; thickness = 2.0, kwargs...), conversion = 0.8)
    windowed(material) = hohlraum(; kw..., wall, windows = [WallWindow(; phi = 0, diameter = 2.0, material)])
    t = windowed(foil(burnthrough = 1.0))
    m = RadiationModel(t; closed = true)
    src = elements(t, :wall)
    laser = zeros(nelements(t))
    laser[src] .= t.elem_area[src] .* 0.02
    ew = elements(t, :window_1)
    T = 2 / 7                                       # the default for 2 µm (τ = 4)
    # The early foil is intact, the mid foil is halfway through the transition (s = 1/2),
    # and the late foil is burned through.
    early, mid, late = (solve(m, laser; time) for time in (0.9, 1.2, 2.0))
    # The intact foil has the Marshak albedo of the wall at the window temperature, within
    # the iteration tolerance, and transmits nothing.
    wl(s) = albedo.(Ref(WallLossAlbedo()), s.time, radiation_temperature.(s.H[ew]))
    @test early.albedo[ew] == early.intact[ew] && all(==(0.0), early.transmission[ew])
    @test maximum(abs, early.albedo[ew] .- wl(early)) < 1e-4
    # The burned-through foil transmits a fraction T and re-emits the rest with the wall
    # albedo.
    @test maximum(abs, late.intact[ew] .- wl(late)) < 1e-4
    @test late.albedo[ew] == (1 - T) .* late.intact[ew] && all(≈(T; rtol = 1e-15), late.transmission[ew])
    @test mid.albedo[ew] ≈ (1 - T / 2) .* mid.intact[ew] rtol = 1e-15
    @test all(≈(T / 2; rtol = 1e-15), mid.transmission[ew])
    @test all(==(0.0), late.transmission[setdiff(1:nelements(t), ew)])
    # radiosity from the cache matches the direct solve with the converged albedo
    S = Briareus.conversions(t) .* laser ./ t.elem_area
    for s in (early, late)
        B = (I - s.albedo .* m.F) \ S
        @test maximum(abs.(B .- s.B)) <= 1e-10 * maximum(B)
    end
    # per-element burnthrough times override the model's
    pe = solve(m, laser; time = 2.0, burnthrough = fill(5.0, nelements(t)))
    @test pe.albedo[ew] == pe.intact[ew] && maximum(abs, pe.albedo[ew] .- wl(pe)) < 1e-4
    # the energy balance closes; the foil transmits s T of its incident power and absorbs
    # (1 - s T)(1 - α_before) of it
    for (s, sT) in ((early, 0.0), (mid, T / 2), (late, T))
        bal = energy_balance(s)
        @test bal.source ≈ sum(values(bal.absorbed)) + sum(values(bal.escaped)) +
                           sum(values(bal.transmitted)) + bal.lost rtol = 1e-12
        αb = s.intact[ew]
        Pin = s.H[ew] .* t.elem_area[ew]
        @test bal.absorbed[:window_1] ≈ sum((1 - sT) .* (1 .- αb) .* Pin) rtol = 1e-12
        @test bal.transmitted[:window_1] ≈ sT * sum(Pin) rtol = 1e-14 atol = 1e-15
        @test bal.absorbed[:window_1] + bal.transmitted[:window_1] ≈ sum((1 .- s.albedo[ew]) .* Pin) rtol = 1e-13
    end
    @test energy_balance(early).transmitted[:window_1] == 0
    @test energy_balance(late).transmitted[:window_1] > 0.5 * energy_balance(late).absorbed[:window_1]
    # A detector outside the window, on its normal, receives the transmitted flux as
    # diffuse emission from the outer side of the foil, and nothing from an intact foil.
    # The reference is the projection of the window facets along the line of sight.
    los = port_vector(90, 0)
    facing(e) = sum(t.tri_area[k] * abs(dot(t.tri_normal[k], los)) for k in t.elem_tris[e])
    outside = DanteView(90, 0; through = nothing, field_of_view = 2.4, center = :window_1)
    @test dante(outside, early).intensity == 0
    @test all(s -> isapprox(dante(outside, s).intensity, sum(s.transmission[e] * s.H[e] * facing(e) for e in ew) / π;
                            rtol = 2e-3), (mid, late))
    # The group intensities of a spectral solution sum to the gray intensity, since the
    # foil transmits every group with its gray transmission.
    groups = Briareus._los_spectrum(Briareus._footprint(outside, t), spectral_solve(late; edges = [0.0, 2000.0, Inf]))
    @test length(groups) == 2 && all(>(0), groups)
    @test sum(groups) ≈ dante(outside, late).intensity rtol = 1e-12
    # a burned-through window costs drive
    c = elements(t, :capsule)
    @test sum(late.H[c]) < sum(solve(m, laser; time = 2.0, burnthrough = fill(Inf, nelements(t))).H[c])

    # the open hole, `after = 0`: the old default, in both albedo and accounting (the
    # intact foil's loss stays absorbed, the excess is transmitted)
    to = windowed(foil(burnthrough = 1.0, after = 0.0))
    mo = RadiationModel(to; F = m.F)
    earlyo, lateo = solve(mo, laser; time = 0.9), solve(mo, laser; time = 2.0)
    @test earlyo.albedo == early.albedo && earlyo.B == early.B      # identical while intact
    @test all(==(0.0), lateo.albedo[ew]) && lateo.transmission[ew] == lateo.intact[ew]
    for s in (earlyo, lateo)
        bal = energy_balance(s)
        @test bal.source ≈ sum(values(bal.absorbed)) + sum(values(bal.escaped)) +
                           sum(values(bal.transmitted)) + bal.lost rtol = 1e-12
        αb = s.intact[ew]
        Pin = s.H[ew] .* t.elem_area[ew]
        @test bal.absorbed[:window_1] ≈ sum((1 .- αb) .* Pin) rtol = 1e-14
        @test bal.transmitted[:window_1] ≈ sum((αb .- s.albedo[ew]) .* Pin) rtol = 1e-14 atol = 1e-15
    end
    # it costs more drive than the default; `transmission = 1` has the same albedo but
    # books the whole loss as transmitted
    @test sum(lateo.H[c]) < sum(late.H[c])
    th = RadiationModel(windowed(foil(burnthrough = 1.0, transmission = 1.0)); F = m.F)
    lateh = solve(th, laser; time = 2.0)
    @test lateh.albedo == lateo.albedo
    @test lateh.B ≈ lateo.B rtol = 1e-14
    bh, bo = energy_balance(lateh), energy_balance(lateo)
    @test bh.absorbed[:window_1] == 0
    @test bh.transmitted[:window_1] ≈ bo.transmitted[:window_1] + bo.absorbed[:window_1] rtol = 1e-13

    # --- drive_history tracks each element's front from its flux history
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0)) for b in nif_quads()]
    pulse = PulseShape([0.0, 0.5, 2.0, 3.0, 5.0], [0.0, 1.0, 1.0, 8.0, 8.0])
    tw = hohlraum(; kw..., wall, windows = [WallWindow(phi = 0, diameter = 2.0, gap = 0.05, material = foil()),
                                             WallWindow(phi = 180, diameter = 2.0, material = foil(burnthrough = 3.5))])
    mw = RadiationModel(tw; closed = true)
    op = DepositionOperator(tw, q)
    # The checks compare the march with re-solves on the same time grid, so they hold for
    # any step.
    times = 0.25:0.25:5.0
    # each step's albedo iteration starts from the previous step's temperatures; iterated
    # tightly, the march and the cold re-solves below reach the same fixed point (the
    # re-solves evaluate the wall loss at τ, so the march does too: `wall_history = false`)
    h = drive_history(mw, op, τ -> with_pulses(q, pulse, τ), times; tol = 1e-9, wall_history = false)
    @test h.time == collect(times)
    tb = h.burnthrough[:window_1]
    @test all(isfinite, tb) && all(t -> 2.0 < t < 5.0, tb)
    @test h.burnthrough[:window_2] == fill(3.5, length(elements(tw, :window_2)))
    # re-solving each time with the final burnthrough times reproduces the march (times
    # past τ do not touch its albedos), and the temperature history of the element gives
    # back its burnthrough time through the standalone estimate
    e1 = elements(tw, :window_1)
    tbv = fill(NaN, nelements(tw))
    tbv[e1] .= tb
    Te = zeros(length(times), length(e1))
    for (k, τ) in enumerate(times)
        s = solve(mw, deposit(op, with_pulses(q, pulse, τ)); time = τ, burnthrough = tbv, tol = 1e-9)
        Te[k, :] .= radiation_temperature.(s.H[e1])
        if k == length(times)
            @test energy_balance(s).transmitted[:window_1] ≈ h.transmitted[:window_1][k] rtol = 1e-7
        end
        # once a window has burned through (its transition over), the history sends
        # exactly the fraction T of the flux on it to `transmitted`
        for (n, tbn) in ((:window_1, maximum(tb)), (:window_2, 3.5))
            τ >= tbn + 0.4 || continue
            en = elements(tw, n)
            Pin = sum(s.H[en] .* tw.elem_area[en])
            @test energy_balance(s).transmitted[n] ≈ T * Pin rtol = 1e-13
            @test h.transmitted[n][k] ≈ T * Pin rtol = 1e-7
        end
    end
    @test h.time[end] >= maximum(tb) + 0.4          # the check above ran for both windows
    model = tw.components[component_index(tw, :window_1)].material.albedo
    @test [burnthrough_time(model, collect(times), Te[:, i]) for i in eachindex(e1)] ≈ tb rtol = 1e-8
    @test h.front[:window_1][end] > 1 && h.front[:window_1][1] < 0.2
    # The window loss is the power the burned foils transmit plus the power that escapes
    # through the open gap.
    @test h.window_loss ≈ h.transmitted[:window_1] .+ h.transmitted[:window_2] .+ h.escaped[:window_1_gap]
    @test all(==(0), h.transmitted[:window_1][times .< minimum(tb)])
    @test h.transmitted[:window_2][end] > 0 && h.transmitted[:window_2][times .<= 3.5] == zeros(count(times .<= 3.5))
    @test all(>(0), h.escaped[:leh_top]) && issorted(h.Tr[1:5])

    # --- adaptive steps through the burnthrough transitions (width 0.4 ns): window 1
    # burns through at about 2.46 ns, window 2 at its explicit 3.5 ns
    f = τ -> with_pulses(q, pulse, τ)
    coarse = 0.25:0.25:5.0
    # the wall loss at τ (`wall_history = false`): the re-solves below evaluate it there
    hc = drive_history(mw, op, f, coarse; wall_history = false)
    @test hc.time == collect(coarse)                    # by default, exactly the given times
    hr = drive_history(mw, op, f, coarse; transition = 0.1, wall_history = false)
    inserted = setdiff(hr.time, coarse)
    @test issorted(hr.time) && issubset(coarse, hr.time) && !isempty(inserted)
    # refined only while a transition is under way, and no step advances one by more
    # than the tolerance (1.5 times it after the correction within a step); without
    # refinement a single step takes most of a transition
    tb1 = hr.burnthrough[:window_1]
    @test all(τ -> minimum(tb1) < τ < maximum(tb1) + 0.4 || 3.5 < τ < 3.9, inserted)
    fm = tw.components[component_index(tw, :window_1)].material.albedo
    advance(h) = maximum(Briareus._burnthrough_step(fm, h.time[k], tb) -
                         Briareus._burnthrough_step(fm, h.time[k-1], tb)
                         for tb in [h.burnthrough[:window_1]; 3.5] for k in 2:length(h.time))
    @test advance(hr) <= 0.15 && advance(hc) > 0.5
    @test length(hr.Tr) == length(hr.window_loss) == size(hr.moments, 2) == length(hr.time)
    # against a uniformly fine history: the refined one, interpolated linearly between
    # its steps, follows the window loss through the transitions 5 times more closely
    if LONG_TESTS
        fine = 0.25:1/32:5.0
        hf = drive_history(mw, op, f, fine; wall_history = false)
        interp(h, τ) = (k = clamp(searchsortedlast(h.time, τ), 1, length(h.time) - 1);
                        w = (τ - h.time[k]) / (h.time[k+1] - h.time[k]);
                        (1 - w) * h.window_loss[k] + w * h.window_loss[k+1])
        err(h) = maximum(abs(interp(h, τ) - x) for (τ, x) in zip(hf.time, hf.window_loss)) /
                 maximum(hf.window_loss)
        @test err(hr) < 0.015 && err(hr) < err(hc) / 5
        @test maximum(abs.(hr.burnthrough[:window_1] .- hf.burnthrough[:window_1])) < 2e-3
        @test hr.window_loss[end] ≈ hf.window_loss[end] rtol = 1e-3
    end

    # flux_change: the observed flux shape H/⟨H⟩ moves by at most the tolerance per
    # step (checked by re-solving at the steps with the final burnthrough times). The
    # coarse steps move it by up to 0.045 with the default transmission (over 0.05 for
    # the open hole that was the default before), so the tolerance is 0.01.
    hx = drive_history(mw, op, f, coarse; flux_change = 0.01, wall_history = false)
    @test issubset(coarse, hx.time) && length(hx.time) > length(coarse)
    obs = elements(tw, :capsule)
    function shape_change(h)
        tbv = fill(NaN, nelements(tw))
        tbv[elements(tw, :window_1)] .= h.burnthrough[:window_1]
        S = map(h.time) do τ
            s = solve(mw, deposit(op, f(τ)); time = τ, burnthrough = tbv)
            s.H[obs] ./ legendre_moments(s.H, tw, obs; lmax = 0)[1]
        end
        return maximum(maximum(abs.(S[k] .- S[k-1])) for k in 2:length(S))
    end
    @test shape_change(hx) <= 0.01 && shape_change(hc) > 0.03
    @test_throws ArgumentError drive_history(mw, op, f, coarse; transition = 0.0)
    @test_throws ArgumentError drive_history(mw, op, f, [1.0, 0.5])
end

@testset "temperature-dependent foil transmission" begin
    rt = RosselandTransmission()
    bt = BurnthroughAlbedo(thickness = 2.5, transmission = rt)
    # at the reference temperature, or without a known flux, it is the constant default
    @test foil_transmission(bt) == foil_transmission(bt, 325.0) == 4 / 17
    @test foil_transmission(BurnthroughAlbedo(thickness = 2.5)) == 4 / 17
    @test foil_transmission(BurnthroughAlbedo(thickness = 2.5), 150.0) == 4 / 17
    # τ follows gold's Rosseland opacity, K ∝ T^-1.5 (Hammer & Rosen, eq. 31)
    for T in (150.0, 250.0, 400.0), x in (1.7, 3.6)
        m = BurnthroughAlbedo(thickness = x, transmission = rt)
        @test foil_transmission(m, T) ≈ eddington_transmission(5x / 2.5 * (T / 325)^-1.5) rtol = 1e-14
    end
    @test issorted([foil_transmission(bt, T) for T in 100:50:600])   # hotter foils transmit more
    @test foil_transmission(bt, 2000.0) == 1                         # τ < 2/3: capped
    @test isnan(foil_transmission(BurnthroughAlbedo(thickness = 2.5, after = 0)))
    # Hammer & Rosen's absolute fit, 1/K = T^1.5 ρ^-0.2 / 7200 g/cm² (T in heV), for the
    # as-built areal mass of 2.5 µm of gold at Lester's expanded 1 g/cm³: τ = 5.9 at
    # 325 eV, within 20% of the τ ∼ 5 the reference is normalized to
    @test 19.3 * 2.5e-4 * 7200 * 3.25^-1.5 ≈ 5.93 atol = 0.01
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.5, transmission = rt, after = 0)
    # the albedo split, burned through: transmitted the transmission at that temperature
    bb = BurnthroughAlbedo(thickness = 2.5, transmission = rt, burnthrough = 1.0)
    for T in (180.0, 300.0)
        α, αb, τ = Briareus._burnthrough_split(bb, 3.0, T, NaN)
        @test τ == foil_transmission(bb, T)
        @test α ≈ (1 - τ) * αb rtol = 1e-15
    end
    @test Briareus._temperature_dependent(BurnthroughAlbedo(thickness = 2.5, transmission = rt,
                                                            before = 0.8))
    @test !Briareus._temperature_dependent(BurnthroughAlbedo(thickness = 2.5, before = 0.8))

    # In a hohlraum, `solve` iterates the transmission with the albedos, and each
    # burned-through element transmits the fraction for its converged temperature.
    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    windowed(transmission) =
        hohlraum(; kw..., wall,
                 windows = [WallWindow(; phi = 0, diameter = 2.0,
                                       material = Material(:Au; conversion = 0.8,
                                                           albedo = BurnthroughAlbedo(; thickness = 2.5, burnthrough = 1.0, transmission)))])
    t = windowed(rt)
    m = RadiationModel(t; closed = true)
    src = elements(t, :wall)
    ew = elements(t, :window_1)
    for (flux, label) in ((0.02, "hot"), (0.002, "cold"))
        laser = zeros(nelements(t))
        laser[src] .= t.elem_area[src] .* flux
        s = solve(m, laser; time = 2.0, tol = 1e-12)
        Te = radiation_temperature.(s.H[ew])
        @test s.transmission[ew] ≈ foil_transmission.(Ref(bb), Te) rtol = 1e-9
        bal = energy_balance(s)
        @test bal.source ≈ sum(values(bal.absorbed)) + sum(values(bal.escaped)) +
                           sum(values(bal.transmitted)) + bal.lost rtol = 1e-12
        @test bal.transmitted[:window_1] ≈ sum(s.transmission[ew] .* s.H[ew] .* t.elem_area[ew]) rtol = 1e-14
        # against the constant transmission: more where the foil is hotter than 325 eV
        sc = solve(RadiationModel(windowed(nothing); F = m.F), laser; time = 2.0, tol = 1e-12)
        @test sign(sum(s.transmission[ew]) - sum(sc.transmission[ew])) ==
              sign(sum(Te) / length(Te) - 325)
    end
end

@testset "diffusion foil transmission" begin
    # the gray limit (α = 0) is Lester et al.'s eq. 2
    τs = (0.0, 0.3, 2 / 3, 1.0, 3.4, 5.0, 7.2, 20.0, 300.0)
    @test all(diffusion_transmission(τ, 0.0) ≈ eddington_transmission(τ) for τ in τs)
    # The reference is the steady diffusion ODE dx/ds = (3/4) t x^(-α/4), integrated by RK4
    # from the rear with x(0) = t/2 for a vacuum rear. Here x = T⁴/T_D⁴ and s is the optical
    # depth at the front temperature. The ODE is shot on t until x(τ) = 1, which puts the
    # front at the drive temperature. It shares only the boundary conditions with the
    # closed-form integral.
    function shoot(τ, α; n = 4000)
        front(t) = (x = t / 2; h = τ / n; f(x) = 0.75t * max(x, 0.0)^(-α / 4);
                    for _ in 1:n
                        k1 = f(x); k2 = f(x + h * k1 / 2); k3 = f(x + h * k2 / 2); k4 = f(x + h * k3)
                        x += h * (k1 + 2k2 + 2k3 + k4) / 6
                    end; x - 1)
        lo, hi = 0.0, 2.0
        for _ in 1:80
            mid = (lo + hi) / 2
            front(mid) > 0 ? (hi = mid) : (lo = mid)
        end
        return (lo + hi) / 2
    end
    @test all(diffusion_transmission(τ, 1.5) ≈ shoot(τ, 1.5) for τ in (1.0, 5.0, 12.0))
    @test diffusion_transmission(5.0, 3.0) ≈ shoot(5.0, 3.0) rtol = 1e-9
    # optically thick: 4/(4 + α) of the gray value, 8/11 for Hammer & Rosen's α = 1.5
    @test diffusion_transmission(1e4) / eddington_transmission(1e4) ≈ 8 / 11 rtol = 1e-4
    # never above the gray value; falls with τ; capped at 1
    @test all(diffusion_transmission(τ) <= eddington_transmission(τ) for τ in τs)
    @test issorted([diffusion_transmission(τ) for τ in 0.5:0.5:20]; rev = true)
    @test diffusion_transmission(0.0) == 1
    @test_throws DomainError diffusion_transmission(-1.0)
    @test_throws DomainError diffusion_transmission(1.0, -0.5)
    # implicit derivative dt/dτ = -(3t/4) / (3τ/4 + (t/2)^(α/4) / 2) through the duals
    let τ = 5.0, t = diffusion_transmission(5.0)
        @test ForwardDiff.derivative(diffusion_transmission, τ) ≈ -(0.75t) / (0.75τ + (t / 2)^(1.5 / 4) / 2) rtol = 1e-10
    end
    # The albedo model applies the Rosseland scaling of τ with the flux temperature.
    dt = DiffusionTransmission()
    bd = BurnthroughAlbedo(thickness = 2.5, transmission = dt, burnthrough = 1.0)
    @test foil_transmission(bd) == foil_transmission(bd, 325.0) == diffusion_transmission(5.0)
    @test all(foil_transmission(BurnthroughAlbedo(thickness = x, transmission = dt), T) ≈
              diffusion_transmission(5x / 2.5 * (T / 325)^-1.5) for T in (150.0, 300.0), x in (1.7, 3.6))
    α, αb, τ = Briareus._burnthrough_split(bd, 3.0, 280.0, NaN)
    @test τ == foil_transmission(bd, 280.0)
    @test α ≈ (1 - τ) * αb rtol = 1e-15
    @test (@inferred Briareus._transmission(dt, 5.0, 280.0)) isa Float64
    @test (@inferred diffusion_transmission(5.0)) isa Float64
    @test Briareus._temperature_dependent(BurnthroughAlbedo(thickness = 2.5, transmission = dt, before = 0.8))
    # The option is opt-in, so the default and the existing choices are unchanged.
    @test BurnthroughAlbedo(thickness = 2.5).transmission == 4 / 17
end

@testset "laser on a burned-through foil" begin
    @test !BurnthroughAlbedo(thickness = 2.0).conversion_leak
    @test BurnthroughAlbedo(thickness = 2.0).laser_front == 0
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.0, after = 0, conversion_leak = true)
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.0, laser_front = 1.5)
    @test_throws ArgumentError BurnthroughAlbedo(thickness = 2.0, laser_front = -0.1)

    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    foil(; kwargs...) = Material(:Au; albedo = BurnthroughAlbedo(; thickness = 2.0, kwargs...), conversion = 0.8)
    windowed(material) = hohlraum(; kw..., wall, windows = [WallWindow(; phi = 0, diameter = 2.0, material)])
    t = windowed(foil(burnthrough = 1.0))
    m = RadiationModel(t; closed = true)
    ml = RadiationModel(windowed(foil(burnthrough = 1.0, conversion_leak = true)); F = m.F)
    ew, c = elements(t, :window_1), elements(t, :capsule)
    T = 2 / 7                                       # the default for 2 µm (τ = 4)
    # laser on the wall and on the window
    lit = zeros(nelements(t))
    src = elements(t, :wall)
    lit[src] .= t.elem_area[src] .* 0.02
    lit[ew] .= t.elem_area[ew] .* 0.05
    for time in (0.9, 1.2, 2.0)                      # intact, halfway, burned through
        s0, s1 = solve(m, lit; time), solve(ml, lit; time)
        # the foil keeps the share 1 - τ α_b/(1 + α_b) of its conversion
        g = s1.transmission[ew] .* s1.intact[ew] ./ (1 .+ s1.intact[ew])
        @test s1.converted[ew] ≈ 0.8 .* 0.05 .* (1 .- g) rtol = 1e-13
        # the balance books the leak as converted and transmitted, and closes
        b1 = energy_balance(s1)
        @test b1.source ≈ 0.8 * sum(lit) rtol = 1e-12
        @test b1.source ≈ sum(values(b1.absorbed)) + sum(values(b1.escaped)) +
                          sum(values(b1.transmitted)) + b1.lost rtol = 1e-12
        @test b1.transmitted[:window_1] ≈ sum(s1.transmission[ew] .* s1.H[ew] .* t.elem_area[ew]) +
                                          sum(0.8 .* lit[ew] .* g) rtol = 1e-12 atol = 1e-15
        if time == 0.9                                # intact: no leak, the same solution
            @test all(iszero, g)
            @test s1.B ≈ s0.B rtol = 1e-14
        end
    end
    # Burned through, the foil leaks T α_b/(1 + α_b) of its conversion (about 13%) and the
    # capsule loses drive; the wall far from it converts as before.
    s0, s1 = solve(m, lit; time = 2.0), solve(ml, lit; time = 2.0)
    share = 1 .- s1.converted[ew] ./ (0.8 * 0.05)
    @test share ≈ T .* s1.intact[ew] ./ (1 .+ s1.intact[ew]) rtol = 1e-13
    @test all(s -> 0.1 < s < 0.15, share)
    @test sum(s1.H[c]) < sum(s0.H[c])
    @test s1.converted[src] == s0.converted[src]
    # an explicit albedo carries no transmission, hence no leak
    sa = solve(ml, lit; time = 2.0, albedo = s1.albedo)
    @test sa.converted ≈ 0.8 .* lit ./ t.elem_area rtol = 1e-14

    # --- drive_history: beams aimed at the window (40% of the laser lands on it), a 1 µm
    # foil, which burns through at about 3.8 ns on this drive of about 140 eV
    thin(; kwargs...) = Material(:Au; albedo = BurnthroughAlbedo(; thickness = 1.0, kwargs...), conversion = 0.8)
    q = [remake(b; aim = (2.875, 0.0, 0.0)) for b in nif_quads()]
    pulse = PulseShape([0.0, 0.5, 2.0, 3.0, 5.0], [0.0, 1.0, 1.0, 8.0, 8.0])
    times = 0.25:0.125:5.0
    run(material) = (tw = windowed(material);
                     drive_history(RadiationModel(tw; F = m.F), DepositionOperator(tw, q),
                                   τ -> with_pulses(q, pulse, τ), times; wall_history = false))
    h0 = run(thin())
    hl = run(thin(conversion_leak = true))
    hf = run(thin(laser_front = 1.0))
    # The laser on the window speeds its front (to about 1.6 ns). The leak starts at the
    # burnthrough, so it moves the front only through the drive the burned elements lose.
    @test sum(h0.laser[:window_1]) > 0.3 * sum(sum(v) for v in values(h0.laser))
    @test all(isfinite, h0.burnthrough[:window_1])
    @test maximum(hf.burnthrough[:window_1]) < minimum(h0.burnthrough[:window_1]) - 1
    @test hl.burnthrough[:window_1] ≈ h0.burnthrough[:window_1] rtol = 1e-3
    early = times .< minimum(hf.burnthrough[:window_1])
    @test all(hf.front[:window_1][early] .>= h0.front[:window_1][early])
    # the leak adds to the window loss once the window has burned through, and the
    # budget still closes
    burned = times .> maximum(h0.burnthrough[:window_1]) + 0.4
    @test any(burned) && all(hl.window_loss[burned] .> h0.window_loss[burned])
    @test hl.window_loss[times .< minimum(h0.burnthrough[:window_1])] ==
          h0.window_loss[times .< minimum(h0.burnthrough[:window_1])]
    for h in (h0, hl, hf)
        b = energy_budget(h)
        @test b.setup ≈ b.backscattered + b.unabsorbed + sum(values(b.heating)) + sum(values(b.escaped)) +
                        sum(values(b.transmitted)) + b.lost rtol = 1e-9
    end
    # the converted laser of the window is the same with and without the leak
    @test energy_budget(hl).source[:window_1] ≈ energy_budget(h0).source[:window_1] rtol = 1e-12
end

@testset "closing gap" begin
    @test_throws ArgumentError GapClosure(closure = 1.0, width = -0.1)
    @test GapClosure(closure = 1.0).after isa WallLossAlbedo
    g = GapClosure(closure = 2.0, width = 0.4, after = 0.8)
    @test albedo(g, 1.0) == 0 && albedo(g, 2.4) == 0.8
    @test albedo(g, 2.2) ≈ 0.4 rtol = 1e-14
    split(t) = Briareus._closure_split(g, t, nothing)
    @test split(1.0) == (0.0, 0.8, 1.0) && split(3.0) == (0.8, 0.8, 0.0)
    @test all(split(2.2) .≈ (0.4, 0.8, 0.5))
    @test albedo(GapClosure(closure = 2.0, width = 0.0, after = 0.8), 2.0) == 0.8
    @test Briareus._temperature_dependent(GapClosure(closure = 1.0)) &&
          !Briareus._temperature_dependent(g)

    # In a hohlraum, an open gap is an aperture gap and a closed gap is a wall patch.
    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = 0.8, conversion = 0.8)
    with_gap(gap_material) = hohlraum(; kw..., wall, windows = [WallWindow(; phi = 0, diameter = 2.0,
                                                                          gap = 0.1, gap_material)])
    to, tc = with_gap(nothing), with_gap(Material(:Au; albedo = GapClosure(closure = 2.0, after = 0.8),
                                                   conversion = 0.8))
    tw = with_gap(wall)
    @test nelements(to) == nelements(tc) == nelements(tw)
    mo, mc, mw = (RadiationModel(t; closed = true) for t in (to, tc, tw))
    src = elements(tc, :wall)
    laser = zeros(nelements(tc))
    laser[src] .= tc.elem_area[src] .* 0.02
    c, eg = elements(tc, :capsule), elements(tc, :window_1_gap)
    so, sc = solve(mo, laser; time = 1.0), solve(mc, laser; time = 1.0)
    @test sc.H[c] ≈ so.H[c] rtol = 1e-6
    bo, bc = energy_balance(so), energy_balance(sc)
    @test bc.transmitted[:window_1_gap] ≈ bo.escaped[:window_1_gap] rtol = 1e-6
    @test bc.absorbed[:window_1_gap] ≈ 0 atol = 1e-14
    late, sw = solve(mc, laser; time = 3.0), solve(mw, laser; time = 3.0)
    @test late.H ≈ sw.H rtol = 1e-12
    @test energy_balance(late).transmitted[:window_1_gap] == 0
    # Halfway closed, the gap passes half the incident flux, and the other half meets the
    # wall albedo.
    mid = solve(mc, laser; time = 2.2)
    Pin = sum(mid.H[eg] .* tc.elem_area[eg])
    bm = energy_balance(mid)
    @test bm.transmitted[:window_1_gap] ≈ Pin / 2 rtol = 1e-12
    @test bm.absorbed[:window_1_gap] ≈ Pin / 2 * (1 - 0.8) rtol = 1e-12
    for s in (sc, mid, late)
        b = energy_balance(s)
        @test b.source ≈ sum(values(b.absorbed)) + sum(values(b.escaped)) +
                         sum(values(b.transmitted)) + b.lost rtol = 1e-12
    end
    @test sum(sc.H[c]) < sum(mid.H[c]) < sum(late.H[c])

    # drive_history: the gap's leak is window loss until it closes, and `transition`
    # resolves the closure
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0)) for b in nif_quads()]
    op = DepositionOperator(tc, q)
    f = τ -> with_pulses(q, PulseShape([0.0, 4.0], [5.0, 5.0]), τ)
    h = drive_history(mc, op, f, 0.5:0.5:3.5; transition = 0.1)
    @test h.window_loss == h.transmitted[:window_1_gap]
    @test all(>(0), h.window_loss[h.time .< 2.0]) && all(==(0), h.window_loss[h.time .>= 2.4])
    inserted = setdiff(h.time, 0.5:0.5:3.5)
    @test !isempty(inserted) && all(τ -> 2.0 < τ < 2.4, inserted)
    steps = [Briareus._closure_step(GapClosure(closure = 2.0, after = 0.8), τ) for τ in h.time]
    @test maximum(diff(steps)) <= 0.1 + 1e-12
    # The gap absorbs the 1.3 TW of laser light these beams put on it, which an aperture gap
    # would pass. The history is therefore checked against a solve; the open gap is not a
    # valid reference.
    s1 = solve(mc, deposit(op, f(1.0)); time = 1.0)
    @test h.window_loss[findfirst(==(1.0), h.time)] ≈ energy_balance(s1).transmitted[:window_1_gap] rtol = 1e-6
end

@testset "burnthrough steps leave no sliver" begin
    # A thin gold window burns through while the drive falls, so the wall cools and
    # re-emits (`wall_release`) during the transition. A planned step that ended a few
    # 1e-6 ns short of one of `times` left that sliver as a separate step; the release
    # kernel's Δ^(b-1) made the cooling wall's albedo about -30 there, and the
    # unpreconditioned GMRES of a large (iterative) model did not converge. The
    # remainder now joins the step.
    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    foil = Material(:Au; albedo = BurnthroughAlbedo(; thickness = 1.0), conversion = 0.8)
    tw = hohlraum(; kw..., wall, windows = [WallWindow(phi = 0, diameter = 2.0, material = foil)])
    mi = RadiationModel(tw; closed = true, solver = :iterative)
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0)) for b in nif_quads()]
    op = DepositionOperator(tw, q)
    f = τ -> with_pulses(q, PulseShape([0.0, 0.3, 0.6, 0.8, 5.0], [0.0, 6.0, 6.0, 2.0, 2.0]), τ)
    coarse = collect(0.25:0.25:1.0)
    h = drive_history(mi, op, f, coarse; transition = 0.05)
    # a step inserted while the wall cools (its temperature below its running maximum)
    k = findfirst(k -> !(h.time[k] in coarse) && h.wall_Tr[k] < maximum(h.wall_Tr[1:k-1]), 2:length(h.time)) + 1
    goal = h.time[k] + 5e-6
    times = sort([coarse; goal])
    minα(sol) = minimum(sol.albedo)
    hs = drive_history(mi, op, f, times; transition = 0.05, record = minα)
    @test issubset(times, hs.time) && minimum(diff(hs.time)) >= 1e-3
    @test minimum(hs.record) > -5          # a step of min_step (1e-3 ns) gives about -3
    # The sliver itself is checked with the steps of the first history and the goal given as
    # times. The albedo of the sliver is solved directly and gray, because the thermalized
    # group solve of the M-band, an unpreconditioned GMRES, does not converge at these
    # albedos either.
    md = RadiationModel(tw; F = mi.F, solver = :direct)
    hd = drive_history(md, op, f, sort([h.time; goal]); record = minα, mband = nothing)
    @test hd.record[findfirst(==(goal), hd.time)] < -10
end

@testset "intact foil follows the wall's history" begin
    # With `wall_history` on, a thin foil whose `before` is a `WallLossAlbedo` loses energy
    # as a wall element with its temperature history does. Intact it is the wall: a
    # hohlraum with the window is the same hohlraum with wall in its place (one mesh, one
    # set of view factors) at every step before any of its elements burns through.
    kw = (; nz = 12, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12)
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    x = 2.0                                  # burns through in the peak, after the trough
    foil = Material(:Au; albedo = BurnthroughAlbedo(; thickness = x), conversion = 0.8)
    build(m) = hohlraum(; kw..., wall, windows = [WallWindow(phi = 0, diameter = 2.0, material = m)])
    tw, t0 = build(foil), build(wall)
    m0 = RadiationModel(t0; closed = true)
    mw = RadiationModel(tw; F = m0.F)
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0)) for b in nif_quads()]
    op = DepositionOperator(t0, q)
    # a picket, a trough (the wall cools and re-emits) and a peak
    f = τ -> with_pulses(q, PulseShape([0.0, 0.2, 0.6, 0.8, 1.6, 2.0, 3.0], [0.0, 3.0, 3.0, 0.5, 0.5, 8.0, 8.0]), τ)
    times = collect(0.25:0.25:3.0)
    ew = elements(tw, :window_1)
    rec = sol -> (; α = copy(sol.albedo[ew]), intact = copy(sol.intact[ew]), tr = copy(sol.transmission[ew]),
                  T = radiation_temperature.(sol.H[ew]), E = sol.source[ew] .- sol.converted[ew])
    hw = drive_history(mw, op, f, times; lmax = 4, ylm = true, keep_albedo = true, record = rec)
    h0 = drive_history(m0, op, f, times; lmax = 4, ylm = true, keep_albedo = true)
    tb = hw.burnthrough[:window_1]
    @test all(isfinite, tb) && times[1] < minimum(tb) < maximum(tb) < times[end] - 0.4
    pre = findall(<(minimum(tb)), hw.time)
    @test length(pre) >= 4 && any(k -> any(!iszero, hw.record[k].E), pre)   # the trough re-emits
    @test hw.time[pre] == h0.time[pre]
    @test all(isapprox(hw.ylm[:, k], h0.ylm[:, k]; rtol = 1e-12) for k in pre)   # equal capsule modes
    @test all(isapprox(hw.albedo[k][ew], h0.albedo[k][ew]; rtol = 1e-12) for k in pre)

    # Through the transition and after it, `BurnthroughAlbedo`'s formulas with the history's
    # `before`: albedo (1 - s f) α_before, transmitted s f, the re-emitted stored energy
    # scaled by 1 - s f (here f the constant gray fraction, s the smooth step from each
    # element's burnthrough time). Reference: the wall albedo on the element history, rebuilt
    # from the recorded temperatures with `drive_history`'s documented effective time
    # (no release: `wall_release = false`, so the albedo is Lindl's at t_eff).
    hn = drive_history(mw, op, f, times; record = rec, wall_release = false, tol = 1e-10)
    bt = BurnthroughAlbedo(thickness = x)
    wm = WallLossAlbedo()
    r(T) = (T / 100)^((4 + wm.temperature_exponent) / (1 + wm.time_exponent))
    Iw = zeros(length(ew))
    ok = Bool[]
    for (k, τ) in enumerate(hn.time)
        x = hn.record[k]
        if k == 1
            teff = fill(τ, length(ew))
            Iw .= τ .* r.(x.T)
        else
            Δ = τ - hn.time[k-1]
            rp = r.(hn.record[k-1].T)
            teff = (Iw .+ Δ .* rp ./ 2) ./ r.(x.T) .+ Δ / 2
            Iw .+= Δ .* (rp .+ r.(x.T)) ./ 2
        end
        αb = [albedo(wm, te, T) for (te, T) in zip(teff, x.T)]
        s = [Briareus._burnthrough_step(bt, τ, b) for b in hn.burnthrough[:window_1]]
        push!(ok, isapprox(x.intact, αb; rtol = 1e-6) && isapprox(x.tr, s .* bt.transmission; rtol = 1e-9) &&
                  isapprox(x.α, αb .* (1 .- s .* bt.transmission); rtol = 1e-6))
    end
    @test all(ok)
    @test any(x -> any(t -> 0 < t < bt.transmission, x.tr), hn.record)   # a step inside a transition
    # a cooling foil re-emits the wall's stored energy times 1 - s f
    wh = Briareus._WallHistory(0.5, 0.05, 250.0, 0.0, 0.3, 0.1)
    αw, Ew, _ = Briareus._wall_split(wm, wh, 200.0)
    for (τ, sx) in ((0.5, 0.0), (1.2, 0.5), (3.0, 1.0))       # burnthrough at 1.0, width 0.4
        α, αi, tr, E, k = Briareus._foil_history_split(bt, τ, 200.0, Briareus._FoilHistory(1.0, wh))
        sτ = Briareus._burnthrough_step(bt, τ, 1.0)
        @test sτ ≈ sx && αi == αw && tr ≈ sτ * bt.transmission
        @test α ≈ αw * (1 - tr) && E ≈ Ew * (1 - tr) && k ≈ 1 - tr
    end
    @test Ew != 0
    # A standalone `solve` does not carry a history, so the `before` albedo of the foil is
    # Lindl's loss at `time`.
    s1 = solve(mw, deposit(op, f(2.0)); time = 2.0, tol = 1e-10)
    @test s1.albedo[ew] ≈ [albedo(wm, 2.0, T) for T in radiation_temperature.(s1.H[ew])] rtol = 1e-8
end
