# Comparison of the spread over an ensemble of bubble and CBET models with published results
# that no calibration of these models used. The outcome is in the research notes section
# "Uncertainty of the laser–plasma models (2026-12-23)".
#
#   julia --project=. -t auto examples/lpi_ensemble_check.jl izumi [samples]
#   julia --project=. -t auto examples/lpi_ensemble_check.jl n221204 [samples]
#
# - `izumi`: the changes of the hot-spot P2 between the symcaps of Izumi et al., Rev. Sci.
#   Instrum. 89, 10K111 (2018), and Phys. Plasmas 28, 022706 (2021), when the picket energy,
#   gas fill, picket fluence (split quads), or capsule radius changes. The bubble is fitted
#   to the tip positions of these shots and to a simulated absorption, and not to the
#   hot-spot shape. The flux P2 is converted to hot-spot P2 with the 2.7 µm per 1% cone
#   fraction of Callahan et al., Phys. Plasmas 25, 056305 (2018), as in
#   `examples/izumi2018_trends.jl`.
# - `n221204`: the capsule-flux P2/P0 of N221204 against time from the HYDRA simulation of
#   Kritcher et al., PRE 109, 025204 (2024), Fig. 10, which is a blind check of the
#   package. The CBET model is fitted to Fig. 9b of the same simulation.
using Briareus, Briareus.Benchmarks, Printf, Random

const CASE = get(ARGS, 1, "izumi")
const NSAMPLES = parse(Int, get(ARGS, 2, "24"))

contains(lo, x, hi) = lo <= x <= hi ? "yes" : "no"

function izumi_check()
    P = young2020_pulses()
    side(b) = startswith(String(b.group), "inner") ? :inner : :outer
    aims = Dict(:outer50 => (5.55, 0.0), :outer44 => (5.68, 0.0), :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
    p = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
    quads = apply(p, reduce(vcat, [[aims[k]...] for k in p.keys]))
    times = 4.5:0.5:6.5
    # The albedos are constant, so a scenario at each time equals a step of a drive history.
    scenarios = map((0.908, 1.064)) do rcap
        t = hohlraum(; length = 10.13, radius = 2.875, leh_radius = 1.685, capsule_radius = rcap,
                     wall = gold(albedo = 0.8, conversion = 0.9), h = 0.45, capsule_h = 0.15)
        s = Scenario(t, quads; observe = :capsule, radiation = true, time = 5.5)
        rcap => s
    end |> Dict
    beams(f) = [with_pulses(quads, (; inner = PulseShape(P.inner.t, 4f .* P.inner.p),
                                    outer = PulseShape(P.outer.t, 4 .* P.outer.p)), τ; by = side) for τ in times]
    b1, b2 = beams(1.0), beams(1.05)
    fraction(bs) = (i = sum(b.power for v in bs for b in v if side(b) === :inner);
                    i / sum(b.power for v in bs for b in v))
    dCF = 100 * (fraction(b2) - fraction(b1))
    # The mean flux P2/P0 (%) over the peak
    function p2(θ; bs = b1, rcap = 0.908, fill = 0.3, energy = 1.0)
        m = BubbleAbsorption(; radius = 2.875, turn_on = 0.25, fill, picket_ratio = energy, capsule_radius = rcap, θ...)
        s = scenarios[rcap]
        return 100 * sum(zip(times, bs)) do (τ, b)
            # The response does not depend on the time, so only the bubble moves with it.
            e = _at(s, m, b, τ)
            e[3] / e[1]
        end / length(times)
    end
    _at(s, m, b, τ) = (eff = apply_lpi(m, b, τ);
                       s.moment_response * lpi_deposit(m, s.deposition, eff, τ).element)
    function shifts(θ)
        base = p2(θ)
        k = 2.7 / ((p2(θ; bs = b2) - base) / dCF)           # µm per % of flux P2
        return k .* ([p2(θ; energy = 1.5), p2(θ; fill = 0.15), p2(θ; energy = 0.73), p2(θ; rcap = 1.064)] .- base)
    end
    ranges = Base.structdiff(bubble_parameter_ranges(), (; azimuthal_width = nothing))
    r = ensemble_spread(shifts, ModelEnsemble(identity, ranges; samples = NSAMPLES))
    measured = ((-24, -21), (10, 15), (10, 16), (-24, -21))
    println("change                        nominal    std   lower   upper   measured (µm)   within the spread")
    for (i, name) in enumerate(("1.5x picket energy", "0.15 mg/cm³ fill", "0.73x fluence, split", "1.18x capsule"))
        lo, hi = measured[i]
        overlap = r.lower[i] <= hi && r.upper[i] >= lo ? "yes" : "no"
        @printf("%-28s %7.1f %6.1f %7.1f %7.1f   %4d to %4d    %s\n", name, r.nominal[i], r.std[i], r.lower[i], r.upper[i], lo, hi, overlap)
    end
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
end

CASE == "izumi" ? izumi_check() : CASE == "n221204" ? n221204_check() : error("unknown case $CASE")
