# Comparison of the spread over an ensemble of bubble and CBET models with published results
# that no calibration of these models used. The outcome is in the research notes section
# "Uncertainty of the laser–plasma models (2026-12-23)".
#
#   julia --project=. -t auto examples/lpi_ensemble_check.jl izumi [samples]
#   julia --project=. -t auto examples/lpi_ensemble_check.jl midscale [samples]
#   julia --project=. -t auto examples/lpi_ensemble_check.jl wall [samples] [bubble|ablator]
#   julia --project=. -t auto examples/lpi_ensemble_check.jl change
#   julia --project=. -t auto examples/lpi_ensemble_check.jl signal
#   julia --project=. -t auto examples/lpi_ensemble_check.jl n221204 [samples]
#
# - `izumi`: the hot-spot P2 of the seven symcaps of Izumi et al., Phys. Plasmas 28, 022706
#   (2021), with the bubble alone and with the plasma ablated from the capsule. The bubble is
#   fitted to the tip positions of these shots and to a simulated absorption, and not to the
#   hot-spot shape. The ablator plasma has no parameter fitted to these shapes. The
#   conversion from flux P2 to hot-spot P2 uses the 2.7 µm per 1% cone fraction of Callahan
#   et al., Phys. Plasmas 25, 056305 (2018), the capsule-size scaling of the 2021 paper, and
#   an impulse weight in time (research notes, "Ablator plasma and the capsule radius").
# - `midscale`: the hot-spot P2 of the five symcaps of Berzak Hopkins, 45th EPS Conference on
#   Plasma Physics (2018), LLNL-CONF-753728, in a 6.2 mm hohlraum. The predictions are changes
#   from the first shot. No parameter of the models and no range is fitted to these shots.
# - `wall`: the two series above and the response of the hot-spot P2 to the outer pointing, with
#   the uncertainty of the hohlraum wall (`wall_parameter_ranges`). The ranges were fixed
#   before the comparison. The upper limit of the displacement is fitted to the radius of a
#   simulation, and one published response to the pointing motivated the lower limit, so this
#   response is no independent check of the wall ranges.
# - `change`: the calibration of the error in proportion to the computed change of the inner loss
#   (`change` of `InnerLossError`) on the shots of both series.
# - `signal`: the same error from the x-ray emission of the inner spots, which was measured
#   through a thin wall on the first series. No calibration uses these signals.
# - `n221204`: the capsule-flux P2/P0 of N221204 against time from the HYDRA simulation of
#   Kritcher et al., PRE 109, 025204 (2024), Fig. 10, which is a blind check of the
#   package. The CBET model is fitted to Fig. 9b of the same simulation. The ensemble has no
#   ablator plasma, and the last table shows the nominal model with it.
#
# The `izumi` case also calibrates the range of `InnerLossError`, the error in the form of the
# models. The symcaps are therefore no check of this range, except with each shot left out in
# turn, and the `midscale` and `n221204` cases are checks.
#
# The cases `izumi` and `n221204` print the impulse-weighted flux P2. The measured hot spot of
# N221204 is round (0.3 µm), so its flux should agree with the flux for a round core that
# `izumi` prints. This comparison uses no simulation.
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

# ---- Symcap models of the cases `izumi` and `midscale`

# The hohlraum of the calibration platform, its aims (z and r, mm), and its base capsule. The
# outer aims are fitted to the published wall intensity (`izumi2021_wall_intensity`).
const BASECAMP = (length = 10.13, radius = 2.875, leh_radius = 1.685)
const BASECAMP_AIMS = Dict(:outer50 => (5.30, 0.0), :outer44 => (5.56, 0.0),:inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
const BASECAMP_CAPSULE = (radius = 0.908, thickness = 0.064, bang = 7.8)

function pointed_quads(aims)
    p = GroupPointing(nif_quads(); fields = (:z, :r))
    return apply(p, reduce(vcat, [[aims[k]...] for k in p.keys]))
end

# 16 inner and 32 outer quads with the total power (TW) of each cone
powered(beams, pin, pout) = [remake(b; power = b.group in (:inner23, :inner30) ? pin / 16 : pout / 32) for b in beams]

# The albedos are constant, so a scenario at each time equals a step of a drive history.
function symcap_scenario(hohl, capsule, beams)
    t = hohlraum(; hohl..., capsule_radius = capsule.radius, wall = gold(albedo = 0.8, conversion = 0.9), h = 0.4, capsule_h = 0.15)
    return Scenario(t, powered(beams, 133.2, 266.8); observe = :capsule, radiation = true, time = 5.5)
end

p0_p2(s::Scenario, lpi, beams, τ, θ) = (m = s.moment_response * lpi_deposit(lpi, s.deposition, apply_lpi(lpi, beams, τ), τ).element; m[[1, 3]])

# A scenario for each displacement of the wall and a flux response for each emission exponent.
# The moments for other values are interpolated, linearly in the displacement and
# quadratically in the exponent, so that a member of the ensemble needs no view factors.
struct WallTable
    displacement::Vector{Float64}
    exponent::Vector{Float64}
    scenarios::Vector{Scenario}
    responses::Matrix{Matrix{Float64}}      # P0 and P2, displacement × exponent
end
const WALL_MOTION = WallMotion(start = 1.05)           # the turn-on of the outer beams plus 0.8 ns
function WallTable(hohl, capsule, beams)
    displacement, exponent = [0.0, 0.15, 0.3, 0.45], [0.0, 0.5, 1.0]
    scenarios = map(d -> symcap_scenario((; hohl..., radius = hohl.radius - d), capsule, beams), displacement)
    responses = map(Iterators.product(eachindex(displacement), exponent)) do (i, β)
        s = scenarios[i]
        t = hohlraum(; hohl..., radius = hohl.radius - displacement[i], capsule_radius = capsule.radius,
                     wall = gold(albedo = 0.8, conversion = 0.9, emission_exponent = β), h = 0.4, capsule_h = 0.15)
        flux_response(RadiationModel(t, s.model.F), s.observed; time = 5.5, weights = s.moment_weights[[1, 3], :])
    end
    return WallTable(displacement, exponent, scenarios, responses)
end
function p0_p2(w::WallTable, lpi, beams, τ, θ)
    d, x, β = wall_displacement(remake(WALL_MOTION; fraction = θ.wall_fraction), τ), w.exponent, θ.emission_exponent
    i = clamp(searchsortedlast(w.displacement, d), 1, length(w.displacement) - 1)
    f = (d - w.displacement[i]) / (w.displacement[i+1] - w.displacement[i])
    lagrange = [prod((β - x[k]) / (x[j] - x[k]) for k in 1:3 if k != j) for j in 1:3]
    sources = apply_lpi(lpi, beams, τ)
    return sum(((i, 1 - f), (i + 1, f))) do (k, u)
        u == 0 && return zeros(2)
        E = lpi_deposit(lpi, w.scenarios[k].deposition, sources, τ).element
        u .* sum(lagrange[j] .* (w.responses[k, j] * E) for j in 1:3)
    end
end

# A symcap with its bubble and its ablator plasma. `pulses` contains the cone powers (TW),
# `fluence` and `picket` are the picket fluence and power relative to the calibration
# platform, and `stop` is the end of the pulse (ns).
function symcap(hohl, capsule, beams, scenario, pulses; fill, fluence, picket = 1.0, stop, times)
    # Radiation temperature (eV) for the ablation rate, from the balance of the converted
    # power and the losses to the wall, the entrance holes, and the capsule. The wall albedo
    # against time is an engineering estimate.
    holes = 2π * hohl.leh_radius^2
    wall = 2π * hohl.radius * (hohl.length + hohl.radius) - holes
    function temperature(t)
        α = _interp([0.0, 1.0, 2.5, 4.0, 5.0, 6.5, 9.0], [0.3, 0.55, 0.7, 0.8, 0.85, 0.89, 0.9], t)
        flux = 0.9 * (pulses.inner(t) + pulses.outer(t)) / ((1 - α) * wall + holes + 0.49 * 4π * capsule.radius^2)
        return (max(flux, 1e-4) * 1e14 / 1.0285e5)^0.25
    end
    bubble(; kwargs...) = BubbleAbsorption(; radius = hohl.radius, turn_on = 0.25, fill, picket_ratio = fluence,
                                           capsule_radius = capsule.radius, kwargs...)
    ts = 0.25:0.05:stop
    Tr = [temperature(t) * (t < 1.6 ? picket^0.25 : 1.0) for t in ts]
    # The light that passes the bubble heats the ablator plasma.
    plasma = ablator_plasma(ts, Tr, t -> powered(beams, pulses.inner(t), pulses.outer(t)); capsule.radius, capsule.thickness,
                            wall_radius = hohl.radius, fill, lpi = bubble())
    return (; capsule, beams, scenario, pulses, bubble, plasma, times)
end

# The impulse-weighted flux P2/P0 (%) of a symcap with the parameters `θ` and with `extra`
# added to the inner cone fraction
function flux_p2(s, θ; extra = 0.0, bang = s.capsule.bang)
    # The footprint of the bubble is on the moving wall.
    wall = haskey(θ, :wall_fraction) ? (; wall = remake(WALL_MOTION; fraction = θ.wall_fraction)) : (;)
    bubble = s.bubble(; Base.structdiff(θ, (; ablator = nothing, loss_shift = nothing, wall_fraction = nothing, emission_exponent = nothing))...,
                      wall...)
    lpi = InnerLossError(θ.ablator > 0 ? (bubble, AblatorAbsorption(s.plasma; multiplier = θ.ablator)) : bubble, θ.loss_shift)
    m = map(s.times) do τ
        pin, pout = s.pulses.inner(τ), s.pulses.outer(τ)
        Δ = extra * (pin + pout)
        p0_p2(s.scenario, lpi, powered(s.beams, pin + Δ, pout - Δ), τ, θ)
    end
    return impulse_p2(s.times, first.(m), last.(m), bang)
end

# Hot-spot P2 (µm) per % of flux P2, from 2.7 µm per 1% cone fraction
p2_slope(s, θ) = 2.7 / (flux_p2(s, θ; extra = 0.01) - flux_p2(s, θ))

symcap_ranges() = Base.structdiff(bubble_parameter_ranges(), (; azimuthal_width = nothing))
symcap_nominal() = (; map(v -> v[2], symcap_ranges())..., loss_shift = 0.0)

# The error of the inner loss (log-odds) with which `core(shift)` equals `measured`, by
# bisection. The core becomes more prolate as the transmitted inner power increases.
function loss_shift(core, measured; limit = 6.0)
    lo, hi = -limit, limit
    for _ in 1:10
        mid = (lo + hi) / 2
        core(mid) > measured ? (hi = mid) : (lo = mid)
    end
    return (lo + hi) / 2
end

# The seven shots with the scenarios that `make` constructs, `symcap_scenario` or `WallTable`,
# and with the time step `step` (ns)
function izumi_symcaps(make; step = 0.25)
    P = izumi2021_pulses()
    shots = izumi2021_symcaps()
    large = shots.capsule .> 1
    beams = pointed_quads(BASECAMP_AIMS)
    # On the shots with a lower fluence, the 44.5° spots are 0.2 mm nearer to the waist and the 50°
    # spots 0.2 mm farther from it. Each quad is also split by ±0.4 mm in azimuth. That split
    # reduces the fluence and hardly changes P2, so the aims omit it.
    aims = BASECAMP_AIMS
    split = pointed_quads(merge(aims, Dict(:outer44 => aims[:outer44] .- (0.2, 0.0), :outer50 => aims[:outer50] .+ (0.2, 0.0))))
    # The measured capsules, their bang times, and the hot-spot scaling with the distance traveled
    capsules = ((; BASECAMP_CAPSULE..., scale = 1.0), (radius = 1.068, thickness = 0.068, bang = 8.5, scale = 1.068 / 0.908))
    scenarios = map(c -> make(BASECAMP, c, beams), capsules)
    models = map(eachindex(shots.shot)) do i
        symcap(BASECAMP, capsules[1+large[i]], shots.fluence[i] < 1 ? split : beams, scenarios[1+large[i]], P; fill = shots.fill[i], fluence = shots.fluence[i],
               picket = shots.power[i], stop = 6.2, times = 2.75:step:6.0)       # the rise and the peak of the pulse
    end
    return shots, models
end

function izumi_check()
    shots, models = izumi_symcaps(symcap_scenario)
    # Core P2 (µm) of the seven shots. The first shot is the reference, with its measured P2
    # and without an error of the inner loss. The error is therefore the error of a change.
    core(θ, i, base, k) = models[i].capsule.scale * (k * (flux_p2(models[i], θ) - base) + shots.p2[1])
    function cores(θ)
        θ0 = (; θ..., loss_shift = 0.0)
        base, k = flux_p2(models[1], θ0), p2_slope(models[1], θ0)
        return [core(i == 1 ? θ0 : θ, i, base, k) for i in eachindex(shots.shot)]
    end
    nominal = symcap_nominal()
    # The loss error that reproduces each measured P2, and the half-width of a uniform
    # distribution with the rms of the six errors
    function loss_shifts(ablator)
        θ0 = (; nominal..., ablator)
        base, k = flux_p2(models[1], θ0), p2_slope(models[1], θ0)
        return map(2:length(shots.shot)) do i
            x = loss_shift(s -> core((; θ0..., loss_shift = s), i, base, k), shots.p2[i])
            abs(x) < 5.9 || error("no loss error reproduces the measured P2 of $(shots.shot[i])")
            x
        end
    end
    halfwidth(x) = sqrt(3 * sum(abs2, x) / length(x))
    for (name, a) in (("bubble alone", 0.0), ("with the ablator plasma", 1.0))
        x = loss_shifts(a)
        println("loss error (log-odds) of the six other shots, ", name, ": ", join([@sprintf("%.2f", v) for v in x], " "))
        left_out = [abs(x[i]) <= halfwidth(x[1:6 .!= i]) for i in 1:6]
        @printf("  rms %.2f, half-width %.2f; %d of 6 shots within the half-width of the other five\n",
                halfwidth(x) / sqrt(3), halfwidth(x), count(left_out))
    end
    for (name, a) in (("bubble alone", 0.0), ("with the ablator plasma", 1.0))
        θ = (; nominal..., ablator = a)
        @printf("flux P2 for a round core, %s: %.1f%%\n", name, flux_p2(models[1], θ) - shots.p2[1] / p2_slope(models[1], θ))
    end
    alone = cores((; nominal..., ablator = 0.0))
    r = ensemble_spread(cores, ModelEnsemble(θ -> (; θ..., loss_shift = 0.0), (; symcap_ranges()..., ablator = (0.7, 1.0, 1.4)); samples = NSAMPLES))
    println("core P2 (µm)                                      bubble    with the ablator plasma")
    println("shot      capsule  fill  fluence  measured         alone   nominal    std   lower   upper   overlap")
    for i in eachindex(shots.shot)
        m, u = shots.p2[i], shots.u_p2[i]
        @printf("%-9s %7.2f %5.2f %8.2f %7.1f ± %.1f %11.1f %9.1f %6.1f %7.1f %7.1f   %s\n", shots.shot[i], shots.capsule[i], shots.fill[i],
                shots.fluence[i], m, u, alone[i], r.nominal[i], r.std[i], r.lower[i], r.upper[i],
                i == 1 ? "reference" : r.lower[i] <= m + u && r.upper[i] >= m - u ? "yes" : "no")
    end
    rms(x) = sqrt(sum(abs2, (x.-shots.p2)[2:end]) / 6)
    @printf("rms difference of the six other shots: %.1f µm with the bubble alone, %.1f µm with the ablator plasma, %.1f µm without absorption\n",
            rms(alone), rms(r.nominal), rms(cores((; nominal..., opacity = 1e-9, ablator = 0.0))))
    for (name, E) in pairs(r.effects)
        @printf("  %-20s low %s   high %s\n", name, join((@sprintf("%+6.1f", x) for x in E[:, 1])), join((@sprintf("%+6.1f", x) for x in E[:, 2])))
    end
end

# The choices below were fixed before the first comparison with the measured P2, except the
# outer aims of the calibration platform, which were corrected afterward, and the last variant:
# - The absolute pointing is unpublished. The aims of the calibration platform are scaled with
#   the length in z and with the radius in r. One variant moves them with the entrance hole.
#   Another uses the outer aims of Zylstra et al. (2018, OSTI 1484649) in a hohlraum of 6.72 mm
#   diameter with nearly the same length (11.24 mm).
# - The bang time is 8.1 ns for all shots, near the time of the symcap image in Fig. 2 of
#   Le Pape et al. (LLNL-JRNL, OSTI 1570425) for the same target. The variants are 7.8 and 8.4 ns.
# - The conversion from flux P2 to hot-spot P2 is the value of the calibration shot N170427
#   times the ratio of the capsule radii. It uses no result of this series.
# - The ranges of the loss error are ±1.4 with the bubble and ±0.65 with the ablator plasma.
# - The unpublished error of each P2 is 4 µm, from the scatter of repeated shots.
#
# `make` and `step` are the arguments of `izumi_symcaps`.
function midscale_symcaps(make; step = 0.25)
    shots = berzakhopkins2018_symcaps()
    n = length(shots.shot)
    hohl = (length = 11.3, radius = 3.1, leh_radius = 1.825)
    capsule = (radius = 0.98, thickness = 0.07, bang = 8.1)
    scaled = Dict(k => (z * hohl.length / BASECAMP.length, r * hohl.radius / BASECAMP.radius) for (k, (z, r)) in BASECAMP_AIMS)
    moved = Dict(k => (z + (hohl.length - BASECAMP.length) / 2, r) for (k, (z, r)) in BASECAMP_AIMS)
    published = merge(scaled, Dict(:outer44 => (5.523, 0.0), :outer50 => (5.775, 0.0)))
    shifted(aims, i) = merge(aims, Dict(k => (aims[k][1] - d, aims[k][2]) for (k, d) in ((:outer44, shots.shift44[i]), (:outer50, shots.shift50[i]))))
    pulses = [berzakhopkins2018_pulses(s) for s in shots.shot]
    total(P, t) = P.inner(t) + P.outer(t)
    # The outer picket fluence in the first ns after the turn-on, relative to the calibration platform
    fluence_operator(h, c, beams) = DepositionOperator(hohlraum(; h..., capsule_radius = c.radius, h = 0.2, capsule_h = 0.4), beams)
    picket(P) = sum(P.outer(t) for t in 0.255:0.01:1.245) * 0.01                # kJ
    base_beams = pointed_quads(BASECAMP_AIMS)
    base_pulses = izumi2021_pulses()
    base_fluence = picket_fluence(fluence_operator(BASECAMP, BASECAMP_CAPSULE, base_beams), powered(base_beams, 0.0, picket(base_pulses)))
    base = symcap(BASECAMP, BASECAMP_CAPSULE, base_beams, make(BASECAMP, BASECAMP_CAPSULE, base_beams), base_pulses;
                  fill = 0.3, fluence = 1.0, stop = 6.2, times = 2.75:step:6.0)
    # The deposition operator serves every aim, so one scenario and one operator are sufficient.
    first_beams = pointed_quads(scaled)
    scenario, operator = make(hohl, capsule, first_beams), fluence_operator(hohl, capsule, first_beams)
    function design(beams, P, fill)
        f = picket_fluence(operator, powered(beams, 0.0, picket(P)))
        times = filter(t -> total(P, t) > 50, 2.75:step:7.75)
        s = symcap(hohl, capsule, beams, scenario, P; fill, fluence = f.mean / base_fluence.mean, stop = last(times) + 0.05, times)
        return (; s..., fluence = f.mean / base_fluence.mean)
    end
    series(aims) = [design(pointed_quads(shifted(aims, i)), pulses[i], shots.fill[i]) for i in 1:n]
    return (; shots, n, hohl, capsule, scaled, moved, published, shifted, pulses, total, picket, base, design, series)
end

function midscale_check()
    (; shots, n, hohl, capsule, scaled, moved, published, pulses, total, picket, base, design, series) = midscale_symcaps(symcap_scenario)
    u = 4.0
    models = series(scaled)
    ratio = capsule.radius / BASECAMP_CAPSULE.radius
    # Core P2 (µm) of the five shots as changes from the first one
    function cores(θ; models = models, bang = capsule.bang, k = nothing)
        θ0 = (; θ..., loss_shift = 0.0)
        k = something(k, ratio * p2_slope(base, θ0))
        F = [flux_p2(models[i], i == 1 ? θ0 : θ; bang) for i in 1:n]
        return shots.p2[1] .+ k .* (F .- F[1])
    end
    rms(x) = sqrt(sum(abs2, (x.-shots.p2)[2:end]) / (n - 1))
    row(x) = join((@sprintf("%8.1f", v) for v in x))
    println("shot                    ", join(lpad.(shots.shot, 8)))
    println("relative picket fluence ", join((@sprintf("%8.2f", m.fluence) for m in models)))
    println("measured core P2 (µm)   ", row(shots.p2), "   rms error of the four changes")
    nominal = symcap_nominal()
    # Two references without a model of the plasma: no change, and the fit of Callahan et al.
    # with the picket energy, fill, pulse length, and mean cone fraction at the peak
    @printf("no change               %s   %.1f\n", row(fill(shots.p2[1], n)), rms(fill(shots.p2[1], n)))
    callahan = map(1:n) do i
        P = pulses[i]
        stop = last(filter(t -> total(P, t) > 200, 5:0.01:7.9))
        peak = filter(t -> total(P, t) > 350, 4:0.05:7.8)
        cf = sum(P.inner, peak) / sum(t -> total(P, t), peak)
        S = callahan_p2_metric(; picket_fluence = picket(P) / 53, fill = shots.fill[i], pulse_length = stop, capsule_radius = capsule.radius, hohlraum_radius = hohl.radius)
        85 * (1.2 - S) + 270 * (cf - 1 / 3)
    end
    x = callahan .- callahan[1] .+ shots.p2[1]
    @printf("Callahan et al. fit     %s   %.1f\n", row(x), rms(x))
    # The same calculation with a transparent bubble, which was added after the first comparison
    x = cores((; nominal..., opacity = 1e-9, ablator = 0.0))
    @printf("no plasma absorption    %s   %.1f\n", row(x), rms(x))
    # The change of core P2 for one change of the design at a time, also added afterward. The
    # paper estimates the individual contributions of the last four steps from the shots and
    # from earlier experiments.
    long, reshaped = pulses[4], pulses[5]
    outer(d44, d50; aims = scaled) = pointed_quads(merge(aims, Dict(k => (aims[k][1] - d, aims[k][2]) for (k, d) in ((:outer44, d44), (:outer50, d50)))))
    extended, repointed = design(outer(0.0, 0.0), long, 0.3), design(outer(0.35, 0.0), reshaped, 0.3)
    nearer = [design(outer(d...; aims = published), P, 0.3) for (d, P) in (((0.0, 0.0), long), ((0.35, 0.0), long), ((0.35, 0.0), reshaped), ((0.45, 0.10), reshaped))]
    steps = (("cone fraction", 1, 3, "9.8 measured"), ("fill 0.45 mg/cc", 3, 2, "-3.1 measured"), ("longer pulse", 3, 6, "-4 estimated"),
             ("44 deg beams by 0.35 mm", 6, 4, "9 expected"), ("  aims of Zylstra", 8, 9, "9 expected"), ("lower picket", 4, 7, "7 estimated"),
             ("outer beams by 0.10 mm", 7, 5, "5 expected"), ("  aims of Zylstra", 10, 11, "5 expected"))
    println("\nchange of core P2 (µm)       no absorption   bubble   with ablator   paper")
    all_models = [models; extended; repointed; nearer]
    columns = map(((1e-9, 0.0), (nominal.opacity, 0.0), (nominal.opacity, 1.0))) do (opacity, ablator)
        θ = (; nominal..., opacity, ablator)
        ratio * p2_slope(base, θ) .* [flux_p2(m, θ) for m in all_models]
    end
    for (name, i, j, paper) in steps
        @printf("  %-26s %12.1f %8.1f %14.1f   %s\n", name, (c[j] - c[i] for c in columns)..., paper)
    end
    variants = (("bang time 7.8 ns", (; bang = 7.8)), ("bang time 8.4 ns", (; bang = 8.4)), ("aims move with the LEH", (; models = series(moved))),
                ("aims of Zylstra", (; models = series(published))))
    for (name, a, range) in (("bubble alone", 0.0, 1.4), ("with the ablator plasma", 1.0, 0.65))
        θ = (; nominal..., ablator = a)
        x = cores(θ)
        @printf("\n%-24s%s   %.1f\n", name, row(x), rms(x))
        ends = [cores((; θ..., loss_shift = s)) for s in (-range, range)]
        println("  loss error ", @sprintf("%+5.2f", -range), "      ", row(ends[1]))
        println("  loss error ", @sprintf("%+5.2f", range), "      ", row(ends[2]))
        k = ratio * p2_slope(base, θ)
        F1 = flux_p2(models[1], θ)
        shifts = [loss_shift(s -> shots.p2[1] + k * (flux_p2(models[i], (; θ..., loss_shift = s)) - F1), shots.p2[i]) for i in 2:n]
        println("  loss error required           ", join((@sprintf("%8.2f", s) for s in shifts)), @sprintf("   rms %.2f", sqrt(sum(abs2, shifts) / (n - 1))))
        for (label, kwargs) in variants
            y = cores(θ; kwargs...)
            @printf("  %-22s%s   %.1f\n", label, row(y), rms(y))
        end
        y = cores(θ; k = p2_slope(models[1], θ))
        @printf("  %-22s%s   %.1f\n", "conversion at 6.2 mm", row(y), rms(y))
        # Prediction from the 5.75 mm calibration shot, which has a measured P2 of 9.4 µm
        absolute = ratio * (izumi2021_symcaps().p2[1] - k / ratio * flux_p2(base, θ)) .+ k .* [flux_p2(m, θ) for m in models]
        println("  from N170427 (5.75 mm)", row(absolute))
        parameters = (; symcap_ranges()..., loss_shift = (-range, 0.0, range))
        parameters = a > 0 ? (; parameters..., ablator = (0.7, 1.0, 1.4)) : parameters
        r = ensemble_spread(cores, ModelEnsemble(θ -> (; ablator = a, θ...), parameters; samples = NSAMPLES))
        println("  ensemble, standard dev.", row(r.std))
        println("  ensemble, lowest      ", row(r.lower))
        println("  ensemble, highest     ", row(r.upper))
        println("  measured ± 4 µm within ", join((lpad(i == 1 ? "ref." : r.lower[i] <= shots.p2[i] + u && r.upper[i] >= shots.p2[i] - u ? "yes" : "no", 8) for i in 1:n)))
    end
end

# The error in proportion to the computed change of the inner loss (`change` of `InnerLossError`)
# with which the models reproduce the measured change of each shot in both series. A change of 0
# is the model without an error.
function change_check()
    izumi, first_series = izumi_symcaps(symcap_scenario; step = 0.5)
    m = midscale_symcaps(symcap_scenario; step = 0.5)
    ratio = m.capsule.radius / BASECAMP_CAPSULE.radius
    series = (("Izumi", izumi.shot, izumi.p2, first_series, [s.capsule.scale for s in first_series]),
              ("6.2 mm", m.shots.shot, m.shots.p2, m.series(m.scaled), fill(ratio, m.n)))
    for a in (0.0, 1.0)
        θ = (; symcap_nominal()..., ablator = a)
        k0 = p2_slope(first_series[1], θ)
        plasma(s) = (b = s.bubble(; Base.structdiff(θ, (; ablator = nothing, loss_shift = nothing))...);
                     a > 0 ? (b, AblatorAbsorption(s.plasma)) : b)
        println("\n", a > 0 ? "bubble and ablator plasma" : "bubble", ": core P2 (µm) for a change error of 0, 1, and 2")
        required = Float64[]
        for (name, shot, p2, models, scale) in series
            reference = models[1]
            function flux(s, change)
                lpi = InnerLossError(plasma(s), 0.0; change, reference = reference.beams, reference_model = plasma(reference))
                e = map(τ -> p0_p2(s.scenario, lpi, powered(s.beams, s.pulses.inner(τ), s.pulses.outer(τ)), τ, θ), s.times)
                return impulse_p2(s.times, first.(e), last.(e), s.capsule.bang)
            end
            base = flux(reference, 0.0)
            # The Izumi changes scale with the capsule radius after the reference value is added.
            core(i, change) = name == "Izumi" ? scale[i] * (k0 * (flux(models[i], change) - base) + p2[1]) :
                              p2[1] + scale[i] * k0 * (flux(models[i], change) - base)
            X = [core(i, c) for i in 2:length(models), c in (0.0, 1.0, 2.0)]
            for i in 2:length(models)
                lo, hi = -6.0, 6.0
                flo, fhi = core(i, lo) - p2[i], core(i, hi) - p2[i]
                x = NaN
                if flo * fhi < 0
                    for _ in 1:10
                        x = (lo + hi) / 2
                        (core(i, x) - p2[i]) * flo > 0 ? (lo = x) : (hi = x)
                    end
                    push!(required, x)
                end
                @printf("%-7s %s measured %6.1f %s   required %s\n", name, shot[i], p2[i], join((@sprintf("%7.1f", v) for v in X[i-1, :])),
                        isnan(x) ? "none" : @sprintf("%5.2f", x))
            end
            println(name, " rms error ", join((@sprintf("%7.1f", sqrt(sum(abs2, x .- p2[2:end]) / length(x))) for x in eachcol(X))))
        end
        q = sqrt(sum(abs2, required) / length(required))
        @printf("%d of 10 shots with a solution, rms %.2f, half-width %.2f\n", length(required), q, sqrt(3) * q)
    end
end

# The value of `change` with which the models reproduce the x-ray signal of the inner spots
# through the thin wall at the waist, and the value for the core P2 of the same shots. The signal
# is the mean of I^3 over the window of the measurement (|z| = 0.4-1.6 mm, φ = 285-325°). The
# exponent is from Izumi et al. (2021). The gated signal is at 5.35 ns, and the integrated signal
# is a sum over the pulse. The errors of the ratio are the 23% comparison accuracy of the camera
# (2021 paper) and 15% for the image plate, from the error bars in Fig. 6(b) of Izumi et al.,
# Rev. Sci. Instrum. 89, 10K111 (2018). The first pair changes only the pointing.
function signal_check()
    shots, models = izumi_symcaps(symcap_scenario; step = 0.5)
    isinner(b) = b.group in (:inner23, :inner30)
    power(beams) = sum(b.power for b in beams if isinner(b))
    grid = -4.0:2.0:6.0
    # The first position on the grid where the interpolated curve `y` equals `target`, or NaN if
    # no value on the grid reproduces the measurement
    function crossing(y, target)
        i = findfirst(i -> (y[i] - target) * (y[i+1] - target) <= 0, 1:length(y)-1)
        return i === nothing ? NaN : grid[i] + step(grid) * (target - y[i]) / (y[i+1] - y[i])
    end
    for a in (0.0, 1.0)
        θ = (; symcap_nominal()..., ablator = a)
        k0 = p2_slope(models[1], θ)
        plasma(s) = (b = s.bubble(; Base.structdiff(θ, (; ablator = nothing, loss_shift = nothing))...);
                     a > 0 ? (b, AblatorAbsorption(s.plasma)) : b)
        function observe(s, reference, change)
            lpi = InnerLossError(plasma(s), 0.0; change, reference = reference.beams, reference_model = plasma(reference))
            t = s.scenario.model.target
            window = filter(eachindex(t.elem_area)) do e
                x, y, z = t.elem_centroid[e]
                hypot(x, y) > 2.7 && 0.4 <= abs(z) <= 1.6 && 285 <= mod(atand(y, x), 360) <= 325
            end
            function at(τ)
                beams = powered(s.beams, s.pulses.inner(τ), s.pulses.outer(τ))
                sources = apply_lpi(lpi, beams, τ)
                E = lpi_deposit(lpi, s.scenario.deposition, sources, τ).element
                m = s.scenario.moment_response * E
                return (; transmission = power(sources) / power(beams), p0 = m[1], p2 = m[3],
                        signal = sum(E[e]^3 / t.elem_area[e]^2 for e in window) / sum(t.elem_area[e] for e in window))
            end
            gated, r = at(5.35), map(at, s.times)
            return (; gated.transmission, gated = gated.signal, integrated = sum(x.signal for x in r),
                    p2 = impulse_p2(s.times, [x.p0 for x in r], [x.p2 for x in r], s.capsule.bang))
        end
        println("\n", a > 0 ? "bubble and ablator plasma" : "bubble", ": ratios of the thin-wall signals, and the change error for each measurement")
        for (r, i) in ((1, 5), (1, 2), (1, 3), (1, 4), (1, 6), (1, 7), (6, 7))
            s = models[i]
            base = observe(models[r], models[r], 0.0)
            x = map(c -> observe(s, models[r], c), grid)
            zero = findfirst(iszero, grid)
            @printf("%s/%s transmission at 5.35 ns %.2f, reference %.2f\n", shots.shot[i], shots.shot[r], x[zero].transmission, base.transmission)
            for (name, data, u) in ((:gated, shots.gated, 0.23), (:integrated, shots.integrated, 0.15))
                y, m = [getfield(v, name) / getfield(base, name) for v in x], data[i] / data[r]
                @printf("  %-10s  measured %5.2f, computed %5.2f, change %5.2f (%5.2f to %5.2f)\n", name, m, y[zero],
                        crossing(y, m), crossing(y, m * (1 - u)), crossing(y, m * (1 + u)))
            end
            # The Izumi changes scale with the capsule radius after the reference value is added.
            y = [s.capsule.scale * k0 * (v.p2 - base.p2) for v in x]
            m = r == 1 ? shots.p2[i] - s.capsule.scale * shots.p2[1] : shots.p2[i] - shots.p2[r]
            @printf("  %-10s  measured %5.1f, computed %5.1f, change %5.2f\n", "P2 (µm)", m, y[zero], crossing(y, m))
        end
    end
end

# The changes of core P2 of both series and the response to both outer cones 0.1 mm toward the
# waist, for an ensemble of the plasma and wall parameters. The reference is a fixed Lambertian
# wall, as in the other cases. A third argument, `bubble` or `ablator`, selects one model.
function wall_check()
    izumi, first_series = izumi_symcaps(WallTable; step = 0.5)
    m = midscale_symcaps(WallTable; step = 0.5)
    ratio = m.capsule.radius / BASECAMP_CAPSULE.radius
    outer(aims, d) = merge(aims, Dict(k => (aims[k][1] - d, aims[k][2]) for k in (:outer44, :outer50)))
    b = first_series[1]
    near = (; b..., beams = pointed_quads(outer(BASECAMP_AIMS, 0.1)))
    sets = [(name, m.series(aims), m.design(pointed_quads(outer(m.shifted(aims, 4), 0.1)), m.pulses[4], m.shots.fill[4]))
            for (name, aims) in (("scaled aims", m.scaled), ("aims of Zylstra", m.published))]
    labels = [["Izumi " .* izumi.shot[2:end]; "Izumi, response"];
              reduce(vcat, [[name .* " " .* m.shots.shot[2:end]; name * ", response"] for (name, _, _) in sets])]
    measured = [izumi.p2[2:end]; NaN; repeat([m.shots.p2[2:end]; 5.0], 2)]
    # The unpublished error of the second series is 4 µm, as in the case `midscale`.
    error = [izumi.u_p2[2:end]; NaN; repeat([fill(4.0, m.n - 1); 1.0], 2)]
    scale = [izumi.capsule[i] > 1 ? 1.068 / 0.908 : 1.0 for i in eachindex(izumi.shot)]
    function results(θ)
        θ0 = (; θ..., loss_shift = 0.0)
        k = p2_slope(b, θ0)
        base = flux_p2(b, θ0)
        x = [scale[i] * (k * (flux_p2(first_series[i], θ) - base) + izumi.p2[1]) for i in 2:length(izumi.shot)]
        push!(x, k * (flux_p2(near, θ) - flux_p2(b, θ)))
        for (_, models, moved) in sets
            F = [flux_p2(models[i], θ) for i in 2:m.n]
            append!(x, m.shots.p2[1] .+ ratio * k .* (F .- flux_p2(models[1], θ0)))
            push!(x, ratio * k * (flux_p2(moved, θ) - F[3]))
        end
        return x
    end
    walls = wall_parameter_ranges()
    for (name, a, range) in (("bubble", 0.0, 1.4), ("ablator", 1.0, 0.65))
        get(ARGS, 3, name) == name || continue
        plasma = (; symcap_ranges()..., loss_shift = (-range, 0.0, range))
        plasma = a > 0 ? (; plasma..., ablator = (0.7, 1.0, 1.4)) : plasma
        r = ensemble_spread(results, ModelEnsemble(θ -> (; ablator = a, θ...), (; plasma..., walls...); samples = NSAMPLES))
        fixed = results((; ablator = a, map(v -> v[2], plasma)..., wall_fraction = 0.0, emission_exponent = 1.0))
        # The standard deviation that the parameters `names` cause, from the change over the
        # range of each parameter and a uniform distribution
        deviation(names) = sqrt.(sum(abs2.(r.effects[k][:, 2] .- r.effects[k][:, 1]) ./ 12 for k in names))
        println("\n", a > 0 ? "bubble and ablator plasma" : "bubble", ": core P2 and response to 0.1 mm (µm)")
        println("                                    fixed      std from the       range of the ensemble")
        println("                         measured    wall     plasma   wall     lower nominal   upper   contains")
        for i in eachindex(labels)
            inside = isnan(measured[i]) ? "" : r.lower[i] <= measured[i] + error[i] && r.upper[i] >= measured[i] - error[i] ? "yes" : "no"
            @printf("%-24s %8.1f %8.1f %9.1f %6.1f %9.1f %7.1f %7.1f   %s\n", labels[i], measured[i], fixed[i], deviation(keys(plasma))[i],
                    deviation(keys(walls))[i], r.lower[i], r.nominal[i], r.upper[i], inside)
        end
        groups = (1:6, 8:11, 13:16)
        rms(x) = join((@sprintf("%5.1f", sqrt(sum(abs2, x[g] .- measured[g]) / length(g))) for g in groups), " ")
        println("rms error of the changes (µm) for Izumi, scaled aims, and aims of Zylstra, and the three responses")
        row(label, x) = println("  ", rpad(label, 28), rms(x), "    ", join((@sprintf("%5.1f", x[i]) for i in (7, 12, 17)), " "))
        row("fixed Lambertian wall", fixed)
        row("nominal", r.nominal)
        for parameter in keys(walls), k in 1:2
            row("$parameter = $(walls[parameter][2k-1])", r.nominal .+ r.effects[parameter][:, k])
        end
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
        # The uniform cut of the HYDRA run precedes the models.
        return M.with_pre(c, InnerLossError(b, θ.loss_shift); p = M.lpi_pre("uniform"))
    end
    ranges = Base.structdiff(bubble_parameter_ranges(; radius = M.R0), (; azimuthal_width = nothing))
    # The picket fluence of HYBRID-E relative to the calibration platform is known to 0.8–1.5.
    # The range of the loss error is from the `izumi` case and not from this shot.
    parameters = (; ranges..., picket_ratio = (0.8, 1.1, 1.5), clamp = (0.92, 1.0, 1.08), cbet = ["iraum", "n221204"],
                  loss_shift = (-1.4, 0.0, 1.4))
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
    E = r.effects.loss_shift
    println("change of P2 (% of P0) for a loss shift of -1.4: ", join((@sprintf("%+.1f", x) for x in E[:, 1]), " "))
    println("change of P2 (% of P0) for a loss shift of +1.4: ", join((@sprintf("%+.1f", x) for x in E[:, 2]), " "))
    println("largest change (% of P0) of each parameter over the times:")
    for (name, E) in pairs(r.effects)
        k = argmax(abs.(E))
        @printf("  %-20s %+6.1f at %.1f ns\n", name, E[k], times[k[1]])
    end
    # The nominal model with the ablator plasma, whose drive is the solution without it. The
    # times resolve the foot, because the ablated mass depends on its temperature.
    θ = (; map(v -> v[2], ranges)..., picket_ratio = 1.1, clamp = 1.0, cbet = "iraum", loss_shift = 0.0)
    nominal = build(θ)
    fine = [0.8, 1.4, 2.0, 2.75, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5]
    kf = Keyframes(moving_hohlraum(M.motion; radius = M.R0, M.geometry..., leh_closure = M.lip, M.shrink...), fine, M.beams;
                   keep = length(fine))
    solved(lpi) = drive_history(kf, M.beams_at, fine; lpi, lmax = 2)
    without = solved(nominal)
    ts = collect(M.turn_on:0.05:8.6)
    drive = [_interp([M.turn_on; fine], [100.0; without.Tr], t) for t in ts]
    plasma = ablator_plasma(ts, drive, M.beams_at; radius = M.capsule_radius, thickness = M.capsule_radius - 1.05,
                            fuel_mass = 0.22, wall_radius = M.R0, lpi = nominal)
    # The loss error applies to the bubble and the ablator plasma together. Its range with
    # the ablator plasma is also from the `izumi` case.
    ablated(shift) = solved((nominal[1:end-1]..., InnerLossError((last(nominal).model, AblatorAbsorption(plasma)), shift)))
    with, low, high = ablated(0.0), ablated(-0.65), ablated(0.65)
    ratio(h) = 100 .* h.moments[3, :] ./ h.moments[1, :]
    println(" t (ns)  nominal   with the ablator plasma, and a loss shift of -0.65 and 0.65   Fig. 10")
    foreach((τ, a, b, c, d) -> @printf("%6.2f  %7.1f %12.1f %20.1f %8.1f %18.1f\n", τ, a, b, c, d, ref(τ)), fine, ratio(without), ratio(with),
            ratio(low), ratio(high))
    peak = findall(>=(4.5), fine)
    rms(h) = sqrt(sum(abs2, ratio(h)[peak] .- ref.(fine[peak])) / length(peak))
    # The bang time of the shot is 9.53 ns.
    main = findall(>=(2.75), fine)
    weighted(h, p2 = h.moments[3, main]) = impulse_p2(fine[main], h.moments[1, main], p2, 9.53)
    @printf("rms difference from 4.5 ns: %.1f%%, and %.1f%% with the ablator plasma\n", rms(without), rms(with))
    @printf("impulse-weighted flux P2: Fig. 10 %.1f%%, nominal %.1f%%, with the ablator plasma %.1f%%\n",
            weighted(without, without.moments[1, main] .* ref.(fine[main]) ./ 100), weighted(without), weighted(with))
    @printf("  nominal with a loss shift of -1.4 and 1.4: %.1f%% and %.1f%%\n",
            (weighted(solved(build((; θ..., loss_shift = s)))) for s in (-1.4, 1.4))...)
    @printf("  with the ablator plasma and a loss shift of -0.65 and 0.65: %.1f%% and %.1f%%\n", weighted(low), weighted(high))
end

CASE == "izumi" ? izumi_check() : CASE == "midscale" ? midscale_check() : CASE == "wall" ? wall_check() : CASE == "change" ? change_check() : CASE == "signal" ? signal_check() : CASE == "n221204" ? n221204_check() : error("unknown case $CASE")
