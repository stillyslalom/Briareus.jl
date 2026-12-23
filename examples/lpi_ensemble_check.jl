# Comparison of the spread over an ensemble of bubble and CBET models with published results
# that no calibration of these models used. The outcome is in the research notes section
# "Uncertainty of the laser–plasma models (2026-12-23)".
#
#   julia --project=. -t auto examples/lpi_ensemble_check.jl izumi [samples]
#   julia --project=. -t auto examples/lpi_ensemble_check.jl n221204 [samples]
#
# - `izumi`: the hot-spot P2 of the seven symcaps of Izumi et al., Phys. Plasmas 28, 022706
#   (2021), with the bubble alone and with the plasma ablated from the capsule. The bubble is
#   fitted to the tip positions of these shots and to a simulated absorption, and not to the
#   hot-spot shape. The ablator plasma has no parameter fitted to these shapes. The
#   conversion from flux P2 to hot-spot P2 uses the 2.7 µm per 1% cone fraction of Callahan
#   et al., Phys. Plasmas 25, 056305 (2018), the capsule-size scaling of the 2021 paper, and
#   an impulse weight in time (research notes, "Ablator plasma and the capsule radius").
# - `n221204`: the capsule-flux P2/P0 of N221204 against time from the HYDRA simulation of
#   Kritcher et al., PRE 109, 025204 (2024), Fig. 10, which is a blind check of the
#   package. The CBET model is fitted to Fig. 9b of the same simulation. The ensemble has no
#   ablator plasma, and the last table shows the nominal model with it.
#
# Both cases print the impulse-weighted flux P2. The measured hot spot of N221204 is round
# (0.3 µm), so its flux should agree with the flux for a round core that `izumi` prints. This
# comparison uses no simulation.
using Briareus, Briareus.Benchmarks, Printf, Random
using Briareus: _interp

const CASE = get(ARGS, 1, "izumi")
const NSAMPLES = parse(Int, get(ARGS, 2, "24"))

contains(lo, x, hi) = lo <= x <= hi ? "yes" : "no"

# The mean flux P2/P0 (%) with the weight P0 (bang - t), which is approximately the
# contribution of the ablation pressure at time t to the distance traveled by the shell.
# The trapezoidal rule integrates over the times `t`.
function impulse_p2(t, p0, p2, bang)
    n = length(t)
    w = [(bang - t[i]) * (t[min(i + 1, n)] - t[max(i - 1, 1)]) for i in 1:n]
    return 100 * sum(w .* p2) / sum(w .* p0)
end

function izumi_check()
    P = izumi2021_pulses()
    shots = izumi2021_symcaps()
    large = shots.capsule .> 1
    isinner(b) = b.group in (:inner23, :inner30)
    aims = Dict(:outer50 => (5.55, 0.0), :outer44 => (5.68, 0.0), :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
    p = GroupPointing(nif_quads(); fields = (:z, :r))
    pointed = apply(p, reduce(vcat, [[aims[k]...] for k in p.keys]))
    # 16 inner and 32 outer quads with the total power (TW) of each cone
    powered(pin, pout) = [remake(b; power = isinner(b) ? pin / 16 : pout / 32) for b in pointed]
    # The measured capsules, their bang times, and the hot-spot scaling with the distance traveled
    capsules = ((radius = 0.908, thickness = 0.064, bang = 7.8, scale = 1.0),
                (radius = 1.068, thickness = 0.068, bang = 8.5, scale = 1.068 / 0.908))
    peak = powered(133.2, 266.8)
    # The albedos are constant, so a scenario at each time equals a step of a drive history.
    scenarios = map(capsules) do c
        t = hohlraum(; length = 10.13, radius = 2.875, leh_radius = 1.685, capsule_radius = c.radius,
                     wall = gold(albedo = 0.8, conversion = 0.9), h = 0.4, capsule_h = 0.15)
        Scenario(t, peak; observe = :capsule, radiation = true, time = 5.5)
    end
    # Radiation temperature (eV) for the ablation rate, from the balance of the converted
    # power and the losses to the 217 mm² wall, the 17.8 mm² holes, and the capsule. The wall
    # albedo against time is an engineering estimate.
    function temperature(t, c)
        α = _interp([0.0, 1.0, 2.5, 4.0, 5.0, 6.5, 9.0], [0.3, 0.55, 0.7, 0.8, 0.85, 0.89, 0.9], t)
        flux = 0.9 * (P.inner(t) + P.outer(t)) / ((1 - α) * 217 + 17.8 + 0.49 * 4π * c.radius^2)
        return (max(flux, 1e-4) * 1e14 / 1.0285e5)^0.25
    end
    ts = 0.25:0.05:6.2
    bubble_for(i; kwargs...) = BubbleAbsorption(; radius = 2.875, turn_on = 0.25, fill = shots.fill[i], picket_ratio = shots.fluence[i],
                                                capsule_radius = capsules[1+large[i]].radius, kwargs...)
    # The light that passes the bubble heats the ablator plasma.
    plasmas = map(eachindex(shots.shot)) do i
        c = capsules[1+large[i]]
        Tr = [temperature(t, c) * (t < 1.6 ? shots.power[i]^0.25 : 1.0) for t in ts]
        ablator_plasma(ts, Tr, t -> powered(P.inner(t), P.outer(t)); c.radius, c.thickness, wall_radius = 2.875, fill = shots.fill[i],
                       lpi = bubble_for(i))
    end
    times = 2.75:0.25:6.0       # the rise and the peak of the pulse
    # The impulse-weighted flux P2/P0 (%) with `extra` added to the inner cone fraction
    function p2(θ, i; extra = 0.0)
        c, s = capsules[1+large[i]], scenarios[1+large[i]]
        bubble = bubble_for(i; Base.structdiff(θ, (; ablator = nothing))...)
        lpi = θ.ablator > 0 ? (bubble, AblatorAbsorption(plasmas[i]; multiplier = θ.ablator)) : bubble
        e = map(times) do τ
            pin, pout = P.inner(τ), P.outer(τ)
            Δ = extra * (pin + pout)
            s.moment_response * lpi_deposit(lpi, s.deposition, apply_lpi(lpi, powered(pin + Δ, pout - Δ), τ), τ).element
        end
        return impulse_p2(times, first.(e), getindex.(e, 3), c.bang)
    end
    slope(θ) = 2.7 / (p2(θ, 1; extra = 0.01) - p2(θ, 1))        # µm per % of flux P2
    # Core P2 (µm) of the seven shots. The first shot is the reference, with its measured P2.
    function cores(θ)
        base, k = p2(θ, 1), slope(θ)
        return [capsules[1+large[i]].scale * (k * (p2(θ, i) - base) + shots.p2[1]) for i in eachindex(shots.shot)]
    end
    ranges = Base.structdiff(bubble_parameter_ranges(), (; azimuthal_width = nothing))
    nominal = map(v -> v[2], ranges)
    for (name, a) in (("bubble alone", 0.0), ("with the ablator plasma", 1.0))
        θ = (; nominal..., ablator = a)
        @printf("flux P2 for a round core, %s: %.1f%%\n", name, p2(θ, 1) - shots.p2[1] / slope(θ))
    end
    alone = cores((; nominal..., ablator = 0.0))
    r = ensemble_spread(cores, ModelEnsemble(identity, (; ranges..., ablator = (0.7, 1.0, 1.4)); samples = NSAMPLES))
    println("core P2 (µm)                                      bubble    with the ablator plasma")
    println("shot      capsule  fill  fluence  measured         alone   nominal    std   lower   upper   overlap")
    for i in eachindex(shots.shot)
        m, u = shots.p2[i], shots.u_p2[i]
        @printf("%-9s %7.2f %5.2f %8.2f %7.1f ± %.1f %11.1f %9.1f %6.1f %7.1f %7.1f   %s\n", shots.shot[i], shots.capsule[i], shots.fill[i],
                shots.fluence[i], m, u, alone[i], r.nominal[i], r.std[i], r.lower[i], r.upper[i],
                i == 1 ? "reference" : r.lower[i] <= m + u && r.upper[i] >= m - u ? "yes" : "no")
    end
    rms(x) = sqrt(sum(abs2, (x.-shots.p2)[2:end]) / 6)
    @printf("rms difference of the six other shots: %.1f µm with the bubble alone, %.1f µm with the ablator plasma\n", rms(alone), rms(r.nominal))
    for (name, E) in pairs(r.effects)
        @printf("  %-20s low %s   high %s\n", name, join((@sprintf("%+6.1f", x) for x in E[:, 1])), join((@sprintf("%+6.1f", x) for x in E[:, 2])))
    end
end

function n221204_check()
    # The inputs of the shot benchmark on its coarse mesh, without its runs
    empty!(ARGS)
    append!(ARGS, ["0.8", "0.4", "setup", "iraum", "table"])
    Base.include(Main, joinpath(@__DIR__, "n221204.jl"))
    return Base.invokelatest(_n221204_spread)
end

function _n221204_spread()
    M = Main
    half = M.geometry.length / 2
    # The keyframes are the solution times and all remain cached, so that the members share
    # the view factors and deposition operators.
    times = [2.0, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5]
    kl = Keyframes(moving_hohlraum(M.motion; radius = M.R0, M.geometry..., leh_closure = M.lip, M.shrink...), times, M.beams;
                   keep = length(times))
    models = Dict("iraum" => hybride_cbet_iraum(leh_z = half), "n221204" => n221204_cbet(leh_z = half))
    scaled(v, f) = v isa Tuple ? (v[1], f .* v[2]) : f * v
    function build(θ)
        c = models[θ.cbet]
        c = remake(c; outside = (; clamp = scaled(c.outside.clamp, θ.clamp)), inside = (; clamp = scaled(c.inside.clamp, θ.clamp)))
        b = remake(M.bubble; θ.speed, θ.speed_exponent, θ.opacity, θ.collision_exponent, θ.stagnation, θ.picket_ratio)
        return M.with_pre(c, b; p = M.lpi_pre("uniform"))   # the uniform cut of the HYDRA run
    end
    ranges = Base.structdiff(bubble_parameter_ranges(; radius = M.R0), (; azimuthal_width = nothing))
    # The picket fluence of HYBRID-E relative to the calibration platform is known to 0.8–1.5.
    parameters = (; ranges..., picket_ratio = (0.8, 1.1, 1.5), clamp = (0.92, 1.0, 1.08), cbet = ["iraum", "n221204"])
    t0 = time()
    function p2(lpi)
        h = drive_history(kl, M.beams_at, times; lpi, lmax = 2)
        @printf(stderr, "member solved at %.0f s\n", time() - t0)
        return 100 .* h.moments[3, :] ./ h.moments[1, :]
    end
    r = ensemble_spread(p2, ModelEnsemble(build, parameters; samples = NSAMPLES))
    @printf("%d members, %.0f s\n", 1 + size(r.samples, 2) + sum(E -> size(E, 2), r.effects), time() - t0)
    fig10 = n221204_fig10()
    ref = PulseShape(Float64.(fig10.t), 100 .* Float64.(fig10.n221204))
    println(" t (ns)  nominal    std   lower   upper   Fig. 10   within the spread")
    for (i, τ) in enumerate(times)
        @printf("%6.1f  %7.1f %6.1f %7.1f %7.1f   %7.1f   %s\n", τ, r.nominal[i], r.std[i], r.lower[i], r.upper[i], ref(τ),
                contains(r.lower[i], ref(τ), r.upper[i]))
    end
    println("largest change (% of P0) of each parameter over the times:")
    for (name, E) in pairs(r.effects)
        k = argmax(abs.(E))
        @printf("  %-20s %+6.1f at %.1f ns\n", name, E[k], times[k[1]])
    end
    # The nominal model with the ablator plasma, whose drive is the solution without it. The
    # times resolve the foot, because the ablated mass depends on its temperature.
    nominal = build((; map(v -> v[2], ranges)..., picket_ratio = 1.1, clamp = 1.0, cbet = "iraum"))
    fine = [0.8, 1.4, 2.0, 2.75, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5]
    kf = Keyframes(moving_hohlraum(M.motion; radius = M.R0, M.geometry..., leh_closure = M.lip, M.shrink...), fine, M.beams;
                   keep = length(fine))
    solved(lpi) = drive_history(kf, M.beams_at, fine; lpi, lmax = 2)
    without = solved(nominal)
    ts = collect(M.turn_on:0.05:8.6)
    drive = [_interp([M.turn_on; fine], [100.0; without.Tr], t) for t in ts]
    plasma = ablator_plasma(ts, drive, M.beams_at; radius = M.capsule_radius, thickness = M.capsule_radius - 1.05,
                            fuel_mass = 0.22, wall_radius = M.R0, lpi = nominal)
    with = solved((nominal..., AblatorAbsorption(plasma)))
    ratio(h) = 100 .* h.moments[3, :] ./ h.moments[1, :]
    println(" t (ns)  nominal   with the ablator plasma   Fig. 10")
    foreach((τ, a, b) -> @printf("%6.2f  %7.1f %12.1f %20.1f\n", τ, a, b, ref(τ)), fine, ratio(without), ratio(with))
    peak = findall(>=(4.5), fine)
    rms(h) = sqrt(sum(abs2, ratio(h)[peak] .- ref.(fine[peak])) / length(peak))
    # The bang time of the shot is 9.53 ns.
    main = findall(>=(2.75), fine)
    weighted(h, p2 = h.moments[3, main]) = impulse_p2(fine[main], h.moments[1, main], p2, 9.53)
    @printf("rms difference from 4.5 ns: %.1f%%, and %.1f%% with the ablator plasma\n", rms(without), rms(with))
    @printf("impulse-weighted flux P2: Fig. 10 %.1f%%, nominal %.1f%%, with the ablator plasma %.1f%%\n",
            weighted(without, without.moments[1, main] .* ref.(fine[main]) ./ 100), weighted(without), weighted(with))
end

CASE == "izumi" ? izumi_check() : CASE == "n221204" ? n221204_check() : error("unknown case $CASE")
