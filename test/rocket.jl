# Tests for the blowoff-inertia rocket model (src/rocket.jl; Weber et al., arXiv:2612.00400,
# Appendix A). Checked against closed-form solutions, RK4 convergence, hydrodynamic scaling
# laws, ForwardDiff derivatives, and RadiusSchedule integration.

@testset "rocket implosion model" begin
    @testset "RocketModel presets, validation, and remake" begin
        m = RocketModel()
        @test m == RocketModel(:n240210)
        @test m.Cj == 3.657e-7
        @test m.Cu == 12.25
        @test m.eta == 0.0771
        @test m.gamma == 5 / 3
        @test m.drive_exponent == 63 / 17
        @test m.scale_exponent == -6 / 17
        @test occursin("2612.00400", m.source)

        m0 = RocketModel(:n240210_no_blowoff)
        @test m0.Cj == 3.336e-7
        @test m0.Cu == 9.596
        @test m0.eta == 0.0

        m_ov = RocketModel(:n240210; eta = 0.09)
        @test m_ov.eta == 0.09 && m_ov.Cj == m.Cj

        m_rm = remake(m; Cu = 11.5, eta = 0.05)
        @test m_rm.Cu == 11.5 && m_rm.eta == 0.05 && m_rm.Cj == m.Cj && m_rm.source == m.source
        @test occursin("RocketModel", sprint(show, m))

        @test_throws ArgumentError RocketModel(:unknown_preset)
        @test_throws ArgumentError RocketModel(; Cj = 0.0)
        @test_throws ArgumentError RocketModel(; Cu = -1.0)
        @test_throws ArgumentError RocketModel(; eta = -0.01)
        @test_throws ArgumentError RocketModel(; gamma = 0.0)
    end

    @testset "closed-form rocket equation (eta = 0, constant Tr) and RK4 order" begin
        # At constant Tr and eta = 0, dV/dt = (-dMr/dt) u_s / Mr integrates exactly to
        # V(t) = u_s * ln(M0 / Mr(t)) at every time step regardless of r_a(t).
        ts = [0.0, 2.5]
        Tr = [280.0, 280.0]
        m0 = RocketModel(:n240210_no_blowoff)
        r = rocket_implosion(ts, Tr; radius = 1.1, mass = 4.0, fuel_mass = 0.22,
                             model = m0, dt = 0.01)
        us_exact = m0.Cu * sqrt(280.0)
        V_exact = us_exact .* log.(4.0 ./ r.Mr)
        @test maximum(abs.(r.velocity .- V_exact)) / r.peak_velocity < 1e-10
        @test all(iszero, r.Mb)
        @test isapprox(r.mass_logarithm, log(4.0 / r.Mr[end]); rtol = 1e-12)
        @test isapprox(r.remaining_ablator, (r.Mr[end] - 0.22) / (4.0 - 0.22); rtol = 1e-12)
        @test r.peak_time == 2.5
        @test occursin("RocketRadius", sprint(show, r))

        # Classical RK4 O(dt^4) convergence on a smooth (constant) drive with nonzero blowoff inertia,
        # using step sizes below 0.5 * tb so no internal substepping activates.
        m = RocketModel()
        ref = rocket_implosion([0.0, 2.0], [280.0, 280.0]; radius = 1.1, mass = 4.0,
                               fuel_mass = 0.22, model = m, dt = 0.002)
        e_coarse = abs(rocket_implosion([0.0, 2.0], [280.0, 280.0]; radius = 1.1, mass = 4.0,
                                        fuel_mass = 0.22, model = m, dt = 0.08).peak_velocity -
                       ref.peak_velocity)
        e_mid = abs(rocket_implosion([0.0, 2.0], [280.0, 280.0]; radius = 1.1, mass = 4.0,
                                     fuel_mass = 0.22, model = m, dt = 0.04).peak_velocity -
                    ref.peak_velocity)
        @test e_coarse / e_mid > 14.0
        @test e_mid < 1e-6
    end

    @testset "subsonic blowoff inertia physics and stability" begin
        ts = [0.0, 1.0, 4.0, 5.5, 8.5]
        Tr = [0.0, 95.0, 130.0, 295.0, 305.0]
        m_with = RocketModel()
        m_zero = remake(m_with; eta = 0.0)
        r_with = rocket_implosion(ts, Tr; radius = 1.13, mass = 4.0, fuel_mass = 0.22,
                                  model = m_with)
        r_zero = rocket_implosion(ts, Tr; radius = 1.13, mass = 4.0, fuel_mass = 0.22,
                                  model = m_zero)

        # At identical (Cj, Cu), subsonic blowoff mass Mb > 0 absorbs thrust and lowers V_sh.
        @test maximum(r_with.Mb) > 0.1
        @test r_with.peak_velocity < r_zero.peak_velocity
        @test (r_zero.peak_velocity - r_with.peak_velocity) / r_with.peak_velocity > 0.15

        # Small eta approaches the eta = 0 trajectory continuously, and automatic substepping
        # keeps RK4 stable even when dt exceeds tb.
        r_tiny = rocket_implosion(ts, Tr; radius = 1.13, mass = 4.0, fuel_mass = 0.22,
                                  model = remake(m_with; eta = 1e-3), dt = 0.05)
        @test isfinite(r_tiny.peak_velocity)
        @test isapprox(r_tiny.peak_velocity, r_zero.peak_velocity; rtol = 0.02)
        @test maximum(r_tiny.Mb) < 0.02

        # Zero-temperature prefix and post-pulse coast produce no NaNs and plateau V_sh.
        ts_coast = [0.0, 0.5, 1.5, 4.0, 5.5, 8.0, 8.2, 9.0]
        Tr_coast = [0.0, 0.0, 100.0, 130.0, 290.0, 295.0, 0.0, 0.0]
        r_c = rocket_implosion(ts_coast, Tr_coast; radius = 1.13, mass = 4.0, fuel_mass = 0.22)
        @test all(isfinite, r_c.velocity) && all(isfinite, r_c.Mb)
        @test r_c.velocity[1] == 0.0 && r_c.Mb[1] == 0.0
        @test r_c.peak_time <= 8.2 + 1e-9
        @test isapprox(r_c.velocity[end], r_c.peak_velocity; rtol = 1e-12)
        @test r_c.radius[end] < r_c.radius[findfirst(>=(8.2), r_c.time)]
    end

    @testset "Weber et al. (2026) Appendix A hydro-scaling and drive tuning" begin
        # Representative N240210-like NIF HDC capsule (1.135 mm outer radius, ~85 um HDC +
        # 0.22 mg DT) stopped at a fixed convergence ratio r_a / r_0 = 0.20 across scales
        # (Weber et al. 2026, Appendix A, Figs. 16-17).
        ts1 = [0.0, 0.5, 1.5, 4.0, 5.2, 6.2, 7.2, 8.2, 9.2, 11.0]
        Tr1 = [0.0, 105.0, 115.0, 145.0, 210.0, 260.0, 295.0, 305.0, 285.0, 220.0]
        r0_1, M0_1, Mf_1 = 1.135, 4.55, 0.22
        m_mb = RocketModel(:n240210)
        m_no = RocketModel(:n240210_no_blowoff)

        scales = [0.8, 1.0, 1.2, 1.5, 1.8, 2.0]
        res_mb = [rocket_implosion(ts1 .* S, Tr1; radius = r0_1 * S, mass = M0_1 * S^3,
                                   fuel_mass = Mf_1 * S^3, scale = S, model = m_mb,
                                   r_min = 0.20 * r0_1 * S) for S in scales]
        res_no = [rocket_implosion(ts1 .* S, Tr1; radius = r0_1 * S, mass = M0_1 * S^3,
                                   fuel_mass = Mf_1 * S^3, scale = S, model = m_no,
                                   r_min = 0.20 * r0_1 * S) for S in scales]

        # Fit log-log power-law exponents over 0.8 <= S <= 2.0 (Weber Fig. 17).
        slope(xs, ys) = begin
            lx, ly = log.(xs), log.(ys)
            mx, my = sum(lx) / length(lx), sum(ly) / length(ly)
            sum((lx .- mx) .* (ly .- my)) / sum((lx .- mx) .^ 2)
        end
        p_lnM = slope(scales, [r.mass_logarithm for r in res_mb])
        p_V_mb = slope(scales, [r.peak_velocity for r in res_mb])
        p_V_no = slope(scales, [r.peak_velocity for r in res_no])

        # With Mb, velocity declines noticeably more slowly with S than without Mb
        # (Weber Fig. 17: ln(M0/Mr) ~ S^-0.45, V_sh ~ S^-0.34 with Mb vs S^-0.44 without).
        @test -0.55 < p_lnM < -0.35
        @test -0.42 < p_V_mb < -0.28
        @test p_V_no < p_V_mb - 0.05

        # Drive-tuned S = 1.8 case (+28.9% source flux) recovers S = 1 velocity (Weber Fig. 17).
        S_big = 1.8
        r_s1 = res_mb[2]
        r_s18_tuned = rocket_implosion(ts1 .* S_big, Tr1; radius = r0_1 * S_big,
                                       mass = M0_1 * S_big^3, fuel_mass = Mf_1 * S_big^3,
                                       scale = S_big, flux_scale = 1.289, model = m_mb,
                                       r_min = 0.20 * r0_1 * S_big)
        @test isapprox(r_s18_tuned.peak_velocity, r_s1.peak_velocity; rtol = 0.04)
        @test 0.04 < r_s18_tuned.remaining_ablator < 0.10

        # Equivalent specification via explicit reference_Tr (tuple on S=1 time, vector on
        # physical time, and NamedTuple) agrees to machine precision.
        Tr_scaled = 1.289^(1 / 4) .* Tr1
        r_ref_tup = rocket_implosion(ts1 .* S_big, Tr_scaled; radius = r0_1 * S_big,
                                     mass = M0_1 * S_big^3, fuel_mass = Mf_1 * S_big^3,
                                     scale = S_big, reference_Tr = (ts1, Tr1), model = m_mb,
                                     r_min = 0.20 * r0_1 * S_big)
        r_ref_vec = rocket_implosion(ts1 .* S_big, Tr_scaled; radius = r0_1 * S_big,
                                     mass = M0_1 * S_big^3, fuel_mass = Mf_1 * S_big^3,
                                     scale = S_big, reference_Tr = Tr1, model = m_mb,
                                     r_min = 0.20 * r0_1 * S_big)
        r_ref_nt = rocket_implosion(ts1 .* S_big, Tr_scaled; radius = r0_1 * S_big,
                                    mass = M0_1 * S_big^3, fuel_mass = Mf_1 * S_big^3,
                                    scale = S_big, reference_Tr = (; time = ts1, Tr = Tr1),
                                    model = m_mb, r_min = 0.20 * r0_1 * S_big)
        @test isapprox(r_ref_tup.peak_velocity, r_s18_tuned.peak_velocity; rtol = 1e-12)
        @test isapprox(r_ref_vec.peak_velocity, r_s18_tuned.peak_velocity; rtol = 1e-12)
        @test isapprox(r_ref_nt.peak_velocity, r_s18_tuned.peak_velocity; rtol = 1e-12)
    end

    @testset "early termination and input validation" begin
        ts = [0.0, 1.0, 15.0]
        Tr = [320.0, 320.0, 320.0]
        # Thin ablator burns through well before 15 ns.
        r_burn = rocket_implosion(ts, Tr; radius = 1.0, mass = 1.0, fuel_mass = 0.4)
        @test r_burn.time[end] < 15.0
        @test isapprox(r_burn.Mr[end], 0.4; atol = 1e-6)
        @test abs(r_burn.remaining_ablator) < 1e-5
        # RadiusSchedule holds final r_fraction beyond termination.
        @test radius_fraction(r_burn, 20.0) == r_burn.r_fraction[end]

        # Stopping by r_min and by t_end.
        r_rad = rocket_implosion(ts, Tr; radius = 1.0, mass = 10.0, fuel_mass = 0.1, r_min = 0.5)
        @test r_rad.time[end] < 15.0
        @test isapprox(r_rad.radius[end], 0.5; atol = 1e-6)
        r_cut = rocket_implosion(ts, Tr; radius = 1.0, mass = 10.0, t_end = 2.0)
        @test r_cut.time[end] == 2.0

        @test_throws ArgumentError rocket_implosion([0.0], [100.0]; radius = 1.0, mass = 4.0)
        @test_throws ArgumentError rocket_implosion([1.0, 1.0], [100.0, 200.0]; radius = 1.0, mass = 4.0)
        @test_throws ArgumentError rocket_implosion([0.0, 1.0], [-1.0, 200.0]; radius = 1.0, mass = 4.0)
        @test_throws ArgumentError rocket_implosion([0.0, 1.0], [100.0, 200.0]; radius = 1.0, mass = 1.0, fuel_mass = 1.0)
        @test_throws ArgumentError rocket_implosion([0.0, 1.0], [100.0, 200.0]; radius = 1.0, mass = 4.0, t_end = 2.0)
        @test_throws ArgumentError rocket_implosion([0.0, 1.0], [100.0, 200.0]; radius = 1.0, mass = 4.0, r_min = 1.0)
    end

    @testset "ForwardDiff sensitivities" begin
        ts = [0.0, 1.0, 4.0, 5.5, 8.0]
        Tr = [0.0, 100.0, 140.0, 295.0, 300.0]
        kw = (; radius = 1.13, mass = 4.0, fuel_mass = 0.22, dt = 0.02)
        fd(f, x; h = 1e-6 * max(abs(x), 1.0)) = (f(x + h) - f(x - h)) / (2h)

        f_flux(x) = rocket_implosion(ts, Tr; kw..., flux_scale = x).peak_velocity
        f_mass(x) = rocket_implosion(ts, Tr; kw..., mass = x).peak_velocity
        f_rad(x) = rocket_implosion(ts, Tr; kw..., radius = x).peak_velocity
        f_eta(x) = rocket_implosion(ts, Tr; kw..., model = remake(RocketModel(); eta = x)).peak_velocity
        f_Cu(x) = rocket_implosion(ts, Tr; kw..., model = remake(RocketModel(); Cu = x)).peak_velocity

        @test isapprox(ForwardDiff.derivative(f_flux, 1.0), fd(f_flux, 1.0); rtol = 1e-6)
        @test isapprox(ForwardDiff.derivative(f_mass, 4.0), fd(f_mass, 4.0); rtol = 1e-6)
        @test isapprox(ForwardDiff.derivative(f_rad, 1.13), fd(f_rad, 1.13); rtol = 1e-6)
        @test isapprox(ForwardDiff.derivative(f_eta, 0.0771), fd(f_eta, 0.0771); rtol = 1e-6)
        @test isapprox(ForwardDiff.derivative(f_Cu, 12.25), fd(f_Cu, 12.25); rtol = 1e-6)
    end

    @testset "displacement kernel" begin
        integral(k) = sum((k.g[1:end-1] .+ k.g[2:end]) ./ 2 .* diff(k.t))
        # A heavy shell that moves 0.1% of its radius has a constant acceleration a, so the
        # kernel is -a (t_end - t) times the logarithmic derivative of the thrust.
        m0 = RocketModel(:n240210_no_blowoff)
        T, M, r0 = 280.0, 2000.0, 1.1
        k = displacement_kernel([0.0, 20.0], [T, T]; radius = r0, mass = M, end_radius = 0.999r0, model = m0)
        a = 4π * r0^2 * 1e-2 * m0.Cj * T^3 * 1e-3 * m0.Cu * sqrt(T) / M          # mm/ns²
        @test isapprox(k.t[end], sqrt(2e-3 * r0 / a); rtol = 5e-3)
        exact = -10 * a * (m0.drive_exponent / 4 + 1 / 8) .* (k.t[end] .- k.t)
        @test maximum(abs.(k.g .- exact)) < 0.01 * abs(exact[1])

        # An implosion with mass loss and blowoff: the integral is the derivative with respect
        # to a scale factor of the whole flux for l = 0.
        ts = [0.0, 1.0, 4.0, 5.5, 7.5, 7.6, 12.0]
        Tr = [0.0, 100.0, 140.0, 295.0, 300.0, 100.0, 80.0]
        kw = (; radius = 1.13, mass = 4.0, fuel_mass = 0.22)
        k = displacement_kernel(ts, Tr; kw..., l = 0)
        t1 = k.t[end]
        R(; Tr = Tr, times = ts, kwargs...) = rocket_implosion(times, Tr; kw..., t_end = t1, kwargs...).radius[end]
        @test isapprox(R(), 0.2 * 1.13; rtol = 1e-4)
        ε = 1e-4
        @test isapprox(integral(k), 10 * (R(flux_scale = 1 + ε) - R(flux_scale = 1 - ε)) / 2ε; rtol = 1e-4)
        @test all(<=(0), k.g)

        # A flux mode with a time dependence, against the trajectories with that perturbation
        fine = collect(0.0:0.01:12.0)
        T0 = [Briareus._interp(ts, Tr, t) for t in fine]
        mode = sin.(fine) .* 0.5
        run(s) = R(; times = fine, Tr = T0 .* (1 .+ s .* mode) .^ 0.25, reference_Tr = T0)
        h = (; time = fine, moments = permutedims([ones(length(fine)) zeros(length(fine)) mode]))
        response = swing_metrics(h; kernels = (; shell = k)).response.shell
        @test isapprox(response, 1e3 * (run(ε) - run(-ε)) / 2ε; rtol = 5e-3)

        # A rigid displacement of the shell (l = 1) is an exact solution, because the ablation
        # pressure is normal to the surface.
        shift = ForwardDiff.Dual{Nothing}(0.0, 1.0)
        D = typeof(shift)
        function displaced(model, φ)
            y = Briareus.SVector{6,D}(4.0, 0, 0, 1.13 + shift, φ * shift, 0)
            return Briareus._integrate_rocket(y, 1, ts, Tr, Briareus._RocketNoRef(), D(0.22), 1.0, one(D), model, 0.01, t1, 0.05).radius
        end
        for model in (RocketModel(), m0)
            @test maximum(abs.(ForwardDiff.partials.(displaced(model, 1 / 1.13), 1) .- 1)) < 1e-6
        end
        # The solution depends on the lateral motion.
        @test abs(ForwardDiff.partials(displaced(RocketModel(), 0.0)[end], 1) - 1) > 0.5

        # The lateral motion increases the response to early flux, and the response during the
        # last nanosecond does not depend on the mode.
        k2 = displacement_kernel(ts, Tr; kw...)
        weight(k, a, b) = Briareus._kernel_integral([a, b], ones(2), k, (a, b))
        @test k2.t == k.t
        @test all(<=(0), k2.g)
        @test weight(k2, 0.0, 4.0) < 1.1 * weight(k, 0.0, 4.0) < 0
        @test isapprox(weight(k2, t1 - 1, t1), weight(k, t1 - 1, t1); rtol = 0.02)

        # High Foot capsule of Pak et al. (OSTI 1378553): their 2D simulation computes a shell P2
        # of 6.3 µm at a radius of 200 µm for a flux P2 of -8.5% during the first shock, and
        # their thin-shell model computes 4.8 µm. The peak contributes 8.5 µm per % of flux P2.
        # With 0.95 of the temperature of N140520, the shell has mass left at this radius.
        h = haan2017_flux("N140520")
        layer(r, d, ρ) = 4π / 3 * (r^3 - (r - d)^3) * ρ
        ice = layer(0.93, 0.069, 0.25)
        k3 = displacement_kernel([h.time; 40.0], 0.95 .* [h.Tr; 100.0]; radius = 1.125, mass = layer(1.125, 0.195, 1.05) + ice,
                                 fuel_mass = ice, end_radius = 0.2)
        @test 4.8 < -8.5 * weight(k3, 0.5, 8.0) < 8.0
        @test isapprox(weight(k3, 12.5, k3.t[end]), -8.5; rtol = 0.15)

        @test displacement_kernel((; time = ts, Tr); kw..., l = 0).g == k.g
        @test_throws ArgumentError displacement_kernel(ts, Tr; kw..., l = -1)
        @test_throws ArgumentError displacement_kernel(ts[1:5], Tr[1:5]; kw...)
        @test_throws ArgumentError displacement_kernel(ts, Tr; kw..., end_radius = 2.0)
        @test_throws ArgumentError displacement_kernel(ts, Tr; kw..., step = 0.0)
    end

    @testset "RadiusSchedule, CapsuleDrive, and drive_history integration" begin
        ts = [0.0, 1.0, 4.0, 5.5, 8.0]
        Tr = [0.0, 100.0, 140.0, 295.0, 300.0]
        r = rocket_implosion(ts, Tr; radius = 1.1, mass = 4.0, fuel_mass = 0.22)
        @test r isa RadiusSchedule
        @test radius_fraction(r, 0.0) == 1.0
        @test 0.0 < radius_fraction(r, 7.0) < 1.0
        @test radius_fraction(r, 10.0) == r.r_fraction[end]

        # RocketRadius constructor forwards to rocket_implosion.
        r_ctor = RocketRadius(ts, Tr; radius = 1.1, mass = 4.0, fuel_mass = 0.22)
        @test r_ctor.peak_velocity == r.peak_velocity

        # CapsuleAlbedo consumes RocketRadius directly.
        ca = CapsuleAlbedo(; albedo = 0.25, radius = r)
        @test radius_fraction(ca, 7.0) == radius_fraction(r, 7.0)
        @test albedo(ca, 7.0) ≈ 1 - (1 - 0.25) * radius_fraction(r, 7.0)^2

        # moving_hohlraum shrinks the capsule mesh using RocketRadius.
        build = moving_hohlraum(WallMotion(); radius = 2.875, length = 10.1, leh_radius = 1.55,
                                capsule_radius = 1.1, h = 2.0, capsule_h = 0.9,
                                capsule_shrink = r)
        t0 = build(0.0)
        t7 = build(7.0)
        R7 = t7.components[component_index(t7, :capsule)].surface.radius
        @test isapprox(R7, 1.1 * radius_fraction(r, 7.0); rtol = 1e-12)
        @test nelements(t7) == nelements(t0)

        # drive_history NamedTuple and CapsuleDrive overloads.
        hist = (; time = ts, Tr = Tr, flux = Briareus.SIGMA_SB .* Tr .^ 4,
                moments = reshape(Briareus.SIGMA_SB .* Tr .^ 4, 1, :),
                absorbed = Dict(:capsule => zeros(length(ts))), ylm = nothing)
        r_h = rocket_implosion(hist; radius = 1.1, mass = 4.0, fuel_mass = 0.22)
        @test r_h.peak_velocity == r.peak_velocity

        cd = CapsuleDrive(ts, Tr, Briareus.SIGMA_SB .* Tr .^ 4, ones(1, length(ts)),
                          zeros(length(ts)), 1.1, 4π * 1.1^2, Dict{Symbol,Any}())
        r_cd = rocket_implosion(cd; mass = 4.0, fuel_mass = 0.22)
        @test r_cd.peak_velocity == r.peak_velocity
        @test r_cd.r0 == cd.radius
        @test RocketRadius(cd; mass = 4.0, fuel_mass = 0.22).peak_velocity == r.peak_velocity
    end
end
