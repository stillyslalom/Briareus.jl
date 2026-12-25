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
#   julia --project=. -t auto examples/lpi_ensemble_check.jl bigfoot
#   julia --project=. -t auto examples/lpi_ensemble_check.jl kernel
#
# - `izumi`: the hot-spot P2 of the seven symcaps of Izumi et al., Phys. Plasmas 28, 022706
#   (2021), with the bubble alone and with the plasma ablated from the capsule. The bubble is
#   fitted to the tip positions of these shots and to a simulated absorption, and not to the
#   hot-spot shape. The ablator plasma has no parameter fitted to these shapes. The
#   conversion from flux P2 to hot-spot P2 (`displacement_kernel`) uses the rocket model and no
#   measured shape. The published sensitivity to the cone fraction is a check of it.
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
# - `bigfoot`: the hot-spot P2 against the cone fraction in hohlraums of 5.75 and 5.40 mm diameter,
#   Baker et al., Phys. Rev. Lett. 121, 135001 (2018). No parameter is fitted to these shots.
# - `kernel`: a test of `displacement_kernel` without a hohlraum model. The flux histories of
#   published HYDRA simulations are converted to the P2 of the shell in flight, and compared with
#   published values for the shell and the hot spot.
#
# The `izumi` case also calibrates the range of `InnerLossError`, the error in the form of the
# models. The symcaps are therefore no check of this range, except with each shot left out in
# turn, and the `midscale` and `n221204` cases are checks.
#
# The cases `izumi` and `n221204` print the mean flux P2 with the kernel. The measured hot spot of
# N221204 is round (0.3 µm), so its flux should agree with the flux for a round core that
# `izumi` prints. This comparison uses no simulation.
using Briareus, Briareus.Benchmarks, Printf, Random
using Briareus: _interp

const CASE = get(ARGS, 1, "izumi")
const NSAMPLES = parse(Int, get(ARGS, 2, "24"))
# The ranges of the inner-loss error, rounded up from the half-widths of the `izumi` case and of
# the same case with the outer aims 0.12 to 0.25 mm nearer to the entrance holes
const SHIFT_RANGE = (bubble = 0.9, ablator = 0.3)

contains(lo, x, hi) = lo <= x <= hi ? "yes" : "no"

# The P2 (µm) of the shell for the moments P0 and P2 of the capsule flux at the times `t`, with
# a `displacement_kernel`. The integral of the kernel over the same times converts this P2 to a
# mean flux P2/P0 (%).
kernel_integral(kernel, t, p0, p2) =
    swing_metrics((; time = t, moments = permutedims([p0 zero(p0) p2])); kernels = (; shell = kernel)).response.shell
mean_flux(kernel, t, p0, p2) = kernel_integral(kernel, t, p0, p2) / kernel_integral(kernel, t, p0, p0 ./ 100)

# ---- Symcap models of the cases `izumi` and `midscale`

# The hohlraum of the calibration platform, its aims (z and r, mm), and its base capsule. The
# outer aims are fitted to the published wall intensity (`izumi2021_wall_intensity`).
const BASECAMP = (length = 10.13, radius = 2.875, leh_radius = 1.685)
const BASECAMP_AIMS = Dict(:outer50 => (5.30, 0.0), :outer44 => (5.56, 0.0),:inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
const BASECAMP_CAPSULE = (radius = 0.908, thickness = 0.064)

function pointed_quads(aims)
    p = GroupPointing(nif_quads(); fields = (:z, :r))
    return apply(p, reduce(vcat, [[aims[k]...] for k in p.keys]))
end

# 16 inner and 32 outer quads with the total power (TW) of each cone
powered(beams, pin, pout) = [remake(b; power = b.group in (:inner23, :inner30) ? pin / 16 : pout / 32) for b in beams]

capsule_mesh(capsule) = (; capsule_radius = capsule.radius, capsule_h = 0.165 * capsule.radius)
symcap_target(hohl, capsule; kwargs...) = hohlraum(; hohl..., capsule_mesh(capsule)..., wall = gold(; conversion = 0.9, kwargs...), h = 0.4)

# A target and a deposition operator for each displacement of the wall, and the response of P0 and
# P2 of the capsule flux to the deposited power for each emission exponent and wall albedo. The
# moments for other values are interpolated linearly in the displacement and with a polynomial
# in the exponent and albedo, so a member of the ensemble needs no view factors. The interpolated
# quantity is the response multiplied by `power_loss`, which is nearly independent of the albedo.
# The view factors are not stored, because they would require several gigabytes.
struct WallTable
    displacement::Vector{Float64}
    exponent::Vector{Float64}
    albedo::Vector{Float64}
    targets::Vector{Target}
    operators::Vector{DepositionOperator}
    responses::Array{Matrix{Float64},3}      # displacement × exponent × albedo
end
const WALL_MOTION = WallMotion(start = 1.05)           # the turn-on of the outer beams plus 0.8 ns
power_loss(albedo) = 1 - albedo + 0.12                 # to the wall, and approximately to the holes and capsule
function WallTable(hohl, capsule, beams; displacement, exponent, albedo = [0.72, 0.82, 0.92])
    target(d; kwargs...) = symcap_target((; hohl..., radius = hohl.radius - d), capsule; kwargs...)
    targets = Target[target(d; albedo = 0.8) for d in displacement]
    responses = Array{Matrix{Float64},3}(undef, length(displacement), length(exponent), length(albedo))
    for (i, t) in enumerate(targets)
        F, observed = RadiationModel(t).F, elements(t, :capsule)
        weights = legendre_weights(t, observed; lmax = 2)[[1, 3], :]
        for (j, β) in enumerate(exponent), (k, α) in enumerate(albedo)
            model = RadiationModel(target(displacement[i]; albedo = α, emission_exponent = β), F)
            responses[i, j, k] = power_loss(α) .* flux_response(model, observed; weights)
        end
    end
    return WallTable(displacement, exponent, albedo, targets, [DepositionOperator(t, beams) for t in targets], responses)
end
fixed_wall(hohl, capsule, beams) = WallTable(hohl, capsule, beams; displacement = [0.0], exponent = [1.0])
moving_wall(hohl, capsule, beams) = WallTable(hohl, capsule, beams; displacement = [0.0, 0.15, 0.3, 0.45], exponent = [0.0, 0.5, 1.0])

lagrange(x, v) = [prod((v - x[k]) / (x[j] - x[k]) for k in eachindex(x) if k != j; init = 1.0) for j in eachindex(x)]
# P0 and P2 of the capsule flux for the wall albedo `α` and the beams `sources` after the losses,
# `apply_lpi(lpi, beams, τ)`
function p0_p2(w::WallTable, lpi, sources, τ, θ, α)
    moments(k) = (E = lpi_deposit(lpi, w.operators[k], sources, τ).element;
                  sum(a * b .* (w.responses[k, i, j] * E) for (i, a) in enumerate(x), (j, b) in enumerate(y)) ./ power_loss(α))
    y = lagrange(w.albedo, α)
    x = lagrange(w.exponent, length(w.exponent) == 1 ? only(w.exponent) : θ.emission_exponent)
    length(w.displacement) == 1 && return moments(1)
    d = wall_displacement(remake(WALL_MOTION; fraction = θ.wall_fraction), τ)
    i = clamp(searchsortedlast(w.displacement, d), 1, length(w.displacement) - 1)
    f = (d - w.displacement[i]) / (w.displacement[i+1] - w.displacement[i])
    return sum(u .* moments(k) for (k, u) in ((i, 1 - f), (i + 1, f)) if u != 0)
end

# The wall tables that `make` constructs for a converging capsule. The moments are linear in the
# radius of the ablation front between the fractions of the initial radius.
struct CapsuleTable
    fraction::Vector{Float64}
    tables::Vector{WallTable}
end
function CapsuleTable(make, hohl, capsule, beams)
    fraction = [1.0, 0.7, 0.4]
    return CapsuleTable(fraction, [make(hohl, (; capsule..., radius = f * capsule.radius), beams) for f in fraction])
end
function p0_p2(c::CapsuleTable, lpi, sources, τ, θ, α, fraction)
    x = clamp(fraction, c.fraction[end], 1.0)
    i = findlast(f -> x < f, c.fraction[1:end-1])
    i === nothing && return p0_p2(c.tables[1], lpi, sources, τ, θ, α)
    u = (c.fraction[i] - x) / (c.fraction[i] - c.fraction[i+1])
    return (1 - u) .* p0_p2(c.tables[i], lpi, sources, τ, θ, α) .+ u .* p0_p2(c.tables[i+1], lpi, sources, τ, θ, α)
end

# A symcap with its bubble, its ablator plasma, and the kernel from the flux P2 to the shell P2.
# `pulses` contains the cone powers (TW), `fluence` and `picket` are the picket fluence and
# power relative to the calibration platform, and `stop` is the end of the pulse (ns). The
# argument of `kernel_to` is the final shell radius relative to the initial capsule radius.
function symcap(hohl, capsule, beams, table, pulses; fill, fluence, picket = 1.0, stop, times)
    # The radiation temperature for the ablation rate and the wall albedo for the capsule flux
    # are from one power balance with the wall loss of gold. The floor of the temperature
    # applies after the pulse.
    power(t) = (pulses.inner(t) + pulses.outer(t)) * (t < 1.6 ? picket : 1.0)
    history = uniform_drive_history(symcap_target(hohl, capsule; albedo = WallLossAlbedo()), power, 0.02:0.02:14.0)
    drive(t) = max(_interp(history.time, history.Tr, t), 20.0)
    albedo(t) = _interp(history.time, history.wall_albedo, t)
    bubble(; kwargs...) = BubbleAbsorption(; radius = hohl.radius, turn_on = 0.25, fill, picket_ratio = fluence,
                                           capsule_radius = capsule.radius, kwargs...)
    ts = 0.25:0.05:stop
    # The light that passes the bubble heats the ablator plasma.
    plasma = ablator_plasma(ts, drive.(ts), t -> powered(beams, pulses.inner(t), pulses.outer(t)); capsule.radius, capsule.thickness,
                            wall_radius = hohl.radius, fill, lpi = bubble())
    whole = 0.25:0.05:14.0                              # with the coast after the pulse
    kernel_to(f) = displacement_kernel(whole, drive.(whole); capsule.radius, plasma.implosion.mass, end_radius = f * capsule.radius)
    return (; capsule, beams, table, pulses, albedo, bubble, plasma, times, kernel = kernel_to(0.2), kernel_to)
end

# The bubble of a symcap, with or without its ablator plasma, for the parameters `θ`
function symcap_plasma(s, θ)
    # The footprint of the bubble is on the moving wall.
    wall = haskey(θ, :wall_fraction) ? (; wall = remake(WALL_MOTION; fraction = θ.wall_fraction)) : (;)
    bubble = s.bubble(; Base.structdiff(θ, (; ablator = nothing, loss_shift = nothing, wall_fraction = nothing, emission_exponent = nothing))...,
                      wall...)
    return θ.ablator > 0 ? (bubble, AblatorAbsorption(s.plasma; multiplier = θ.ablator)) : bubble
end

# P0 and P2 of the capsule flux of a symcap at its times. `extra` is added to the inner cone
# fraction while the total power is above half of its maximum. The flux is evaluated at the
# ablation front, or at the initial capsule radius with `converging = false`.
function flux_history(s, θ; lpi = InnerLossError(symcap_plasma(s, θ), θ.loss_shift), extra = 0.0, converging = true)
    total(τ) = s.pulses.inner(τ) + s.pulses.outer(τ)
    half = maximum(total, s.times) / 2
    m = map(s.times) do τ
        Δ = total(τ) > half ? extra * total(τ) : 0.0
        beams = powered(s.beams, s.pulses.inner(τ) + Δ, s.pulses.outer(τ) - Δ)
        p0_p2(s.table, lpi, apply_lpi(lpi, beams, τ), τ, θ, s.albedo(τ), converging ? radius_fraction(s.plasma.implosion, τ) : 1.0)
    end
    return first.(m), last.(m)
end

# The P2 of the shell (µm). It has a constant error that is similar for all shots, so the hot
# spot is predicted from a reference shot. This error is proportional to the capsule radius.
shell_p2(s, θ; kwargs...) = kernel_integral(s.kernel, s.times, flux_history(s, θ; kwargs...)...)
core_p2(shell, s, reference_shell, reference, measured) =
    shell + s.capsule.radius / reference.capsule.radius * (measured - reference_shell)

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

# The seven shots with the tables that `make` constructs, `fixed_wall` or `moving_wall`, and with
# the time step `step` (ns)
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
    capsules = (BASECAMP_CAPSULE, (radius = 1.068, thickness = 0.068))
    tables = map(c -> CapsuleTable(make, BASECAMP, c, beams), capsules)
    models = map(eachindex(shots.shot)) do i
        symcap(BASECAMP, capsules[1+large[i]], shots.fluence[i] < 1 ? split : beams, tables[1+large[i]], P; fill = shots.fill[i], fluence = shots.fluence[i],
               picket = shots.power[i], stop = 6.2, times = 2.75:step:6.0)       # the rise and the peak of the pulse
    end
    return shots, models
end

function izumi_check()
    shots, models = izumi_symcaps(fixed_wall)
    # Core P2 (µm) of the seven shots. The first shot is the reference, with its measured P2
    # and without an error of the inner loss. The error is therefore the error of a change.
    core(θ, i, base) = core_p2(shell_p2(models[i], θ), models[i], base, models[1], shots.p2[1])
    function cores(θ)
        θ0 = (; θ..., loss_shift = 0.0)
        base = shell_p2(models[1], θ0)
        return [core(i == 1 ? θ0 : θ, i, base) for i in eachindex(shots.shot)]
    end
    nominal = symcap_nominal()
    # The loss error that reproduces each measured P2, and the half-width of a uniform
    # distribution with the rms of the six errors
    function loss_shifts(ablator)
        θ0 = (; nominal..., ablator)
        base = shell_p2(models[1], θ0)
        return map(2:length(shots.shot)) do i
            x = loss_shift(s -> core((; θ0..., loss_shift = s), i, base), shots.p2[i])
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
        s = models[1]
        # The mean flux with which the reference would have a round hot spot, for comparison with
        # N221204, whose flux is evaluated at the initial capsule radius
        round_core(converging) = mean_flux(s.kernel, s.times, flux_history(s, θ; converging)...) -
                                 shots.p2[1] / kernel_integral(s.kernel, s.times, ones(length(s.times)), fill(0.01, length(s.times)))
        @printf("mean flux P2 for a round core, %s: %.1f%%, and %.1f%% at the initial capsule radius\n", name, round_core(true), round_core(false))
        # This sensitivity is a check. The published values are 2.7 µm (Callahan et al. 2018, a
        # range of 2.0–3.7) and about 3 µm per 0.01 of the peak cone fraction.
        @printf("  P2 per 0.01 of the peak cone fraction: %.1f µm\n", shell_p2(s, θ; extra = 0.01) - shell_p2(s, θ))
        for f in (0.1, 0.3)
            x = map(m -> (m = (; m..., kernel = m.kernel_to(f)); shell_p2(m, θ)), models)
            y = [core_p2(x[i], models[i], x[1], models[1], shots.p2[1]) for i in 2:7]
            @printf("  rms with the shell at %.1f of the initial radius: %.1f µm\n", f, sqrt(sum(abs2, y .- shots.p2[2:7]) / 6))
        end
        # The error of each shot without a reference shot, per unit of the relative capsule radius
        x = [(shots.p2[i] - shell_p2(m, θ)) * BASECAMP_CAPSULE.radius / m.capsule.radius for (i, m) in enumerate(models)]
        @printf("  measured minus computed P2: mean %.1f µm, standard deviation %.1f µm\n", sum(x) / 7, sqrt(sum(abs2, x .- sum(x) / 7) / 6))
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
# - The conversion from flux P2 to hot-spot P2 is the displacement kernel until the shell is at
#   0.2 of the initial capsule radius. The rocket model reaches this radius at 8.1 ns, near the
#   time of the symcap image in Fig. 2 of Le Pape et al. (LLNL-JRNL, OSTI 1570425) for the same
#   target. The variants are 0.1 and 0.3. This conversion replaced a fit to the published
#   sensitivity to the cone fraction after the first comparison (research notes, "Conversion
#   from the flux P2 to the hot-spot P2"). It uses no result of this series.
# - The ranges of the loss error are from the Izumi shots (`SHIFT_RANGE`).
# - The unpublished error of each P2 is 4 µm, from the scatter of repeated shots.
#
# `make` and `step` are the arguments of `izumi_symcaps`.
function midscale_symcaps(make; step = 0.25)
    shots = berzakhopkins2018_symcaps()
    n = length(shots.shot)
    hohl = (length = 11.3, radius = 3.1, leh_radius = 1.825)
    capsule = (radius = 0.98, thickness = 0.07)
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
    base = symcap(BASECAMP, BASECAMP_CAPSULE, base_beams, CapsuleTable(make, BASECAMP, BASECAMP_CAPSULE, base_beams), base_pulses;
                  fill = 0.3, fluence = 1.0, stop = 6.2, times = 2.75:step:6.0)
    # The deposition operator serves every aim, so one table and one operator are sufficient.
    first_beams = pointed_quads(scaled)
    table, operator = CapsuleTable(make, hohl, capsule, first_beams), fluence_operator(hohl, capsule, first_beams)
    function design(beams, P, fill)
        f = picket_fluence(operator, powered(beams, 0.0, picket(P)))
        times = filter(t -> total(P, t) > 50, 2.75:step:7.75)
        s = symcap(hohl, capsule, beams, table, P; fill, fluence = f.mean / base_fluence.mean, stop = last(times) + 0.05, times)
        return (; s..., fluence = f.mean / base_fluence.mean)
    end
    series(aims) = [design(pointed_quads(shifted(aims, i)), pulses[i], shots.fill[i]) for i in 1:n]
    return (; shots, n, hohl, capsule, scaled, moved, published, shifted, pulses, total, picket, base, design, series)
end

function midscale_check()
    (; shots, n, hohl, capsule, scaled, moved, published, pulses, total, picket, base, design, series) = midscale_symcaps(fixed_wall)
    u = 4.0
    models = series(scaled)
    # Core P2 (µm) of the five shots as changes from the first one
    function cores(θ; models = models)
        x = [shell_p2(models[i], i == 1 ? (; θ..., loss_shift = 0.0) : θ) for i in 1:n]
        return shots.p2[1] .+ x .- x[1]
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
        [shell_p2(m, θ) for m in all_models]
    end
    for (name, i, j, paper) in steps
        @printf("  %-26s %12.1f %8.1f %14.1f   %s\n", name, (c[j] - c[i] for c in columns)..., paper)
    end
    until(f) = [(; m..., kernel = m.kernel_to(f)) for m in models]
    variants = (("shell to 0.1 radius", until(0.1)), ("shell to 0.3 radius", until(0.3)), ("aims move with the LEH", series(moved)),
                ("aims of Zylstra", series(published)))
    for (name, a, range) in (("bubble alone", 0.0, SHIFT_RANGE.bubble), ("with the ablator plasma", 1.0, SHIFT_RANGE.ablator))
        θ = (; nominal..., ablator = a)
        x = cores(θ)
        @printf("\n%-24s%s   %.1f\n", name, row(x), rms(x))
        ends = [cores((; θ..., loss_shift = s)) for s in (-range, range)]
        println("  loss error ", @sprintf("%+5.2f", -range), "      ", row(ends[1]))
        println("  loss error ", @sprintf("%+5.2f", range), "      ", row(ends[2]))
        first_shell = shell_p2(models[1], θ)
        shifts = [loss_shift(s -> shots.p2[1] + shell_p2(models[i], (; θ..., loss_shift = s)) - first_shell, shots.p2[i]) for i in 2:n]
        println("  loss error required           ", join((@sprintf("%8.2f", s) for s in shifts)), @sprintf("   rms %.2f", sqrt(sum(abs2, shifts) / (n - 1))))
        for (label, changed) in variants
            y = cores(θ; models = changed)
            @printf("  %-22s%s   %.1f\n", label, row(y), rms(y))
        end
        # Prediction from the 5.75 mm calibration shot, which has a measured P2 of 9.4 µm. The
        # rms error includes all five shots.
        first_series = shell_p2(base, θ)
        absolute = [core_p2(shell_p2(m, θ), m, first_series, base, izumi2021_symcaps().p2[1]) for m in models]
        @printf("  from N170427 (5.75 mm)%s   %.1f\n", row(absolute), sqrt(sum(abs2, absolute .- shots.p2) / n))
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
    izumi, first_series = izumi_symcaps(fixed_wall; step = 0.5)
    m = midscale_symcaps(fixed_wall; step = 0.5)
    series = (("Izumi", izumi.shot, izumi.p2, first_series), ("6.2 mm", m.shots.shot, m.shots.p2, m.series(m.scaled)))
    for a in (0.0, 1.0)
        θ = (; symcap_nominal()..., ablator = a)
        println("\n", a > 0 ? "bubble and ablator plasma" : "bubble", ": core P2 (µm) for a change error of 0, 1, and 2")
        required = Float64[]
        for (name, shot, p2, models) in series
            reference = models[1]
            shell(s, change) = shell_p2(s, θ; lpi = InnerLossError(symcap_plasma(s, θ), 0.0; change, reference = reference.beams,
                                                                   reference_model = symcap_plasma(reference, θ)))
            base = shell(reference, 0.0)
            core(i, change) = core_p2(shell(models[i], change), models[i], base, reference, p2[1])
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
    shots, models = izumi_symcaps(fixed_wall; step = 0.5)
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
        function observe(s, reference, change)
            lpi = InnerLossError(symcap_plasma(s, θ), 0.0; change, reference = reference.beams, reference_model = symcap_plasma(reference, θ))
            # The wall signals use the initial capsule radius.
            table = s.table.tables[1]
            t, operator = only(table.targets), only(table.operators)
            window = filter(eachindex(t.elem_area)) do e
                x, y, z = t.elem_centroid[e]
                hypot(x, y) > 2.7 && 0.4 <= abs(z) <= 1.6 && 285 <= mod(atand(y, x), 360) <= 325
            end
            function at(τ)
                beams = powered(s.beams, s.pulses.inner(τ), s.pulses.outer(τ))
                sources = apply_lpi(lpi, beams, τ)
                E = lpi_deposit(lpi, operator, sources, τ).element
                return (; transmission = power(sources) / power(beams),
                        signal = sum(E[e]^3 / t.elem_area[e]^2 for e in window) / sum(t.elem_area[e] for e in window))
            end
            gated, r = at(5.35), map(at, s.times)
            return (; gated.transmission, gated = gated.signal, integrated = sum(x.signal for x in r),
                    p2 = shell_p2(s, θ; lpi))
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
            y = [core_p2(v.p2, s, base.p2, models[r], shots.p2[r]) for v in x]
            @printf("  %-10s  measured %5.1f, computed %5.1f, change %5.2f\n", "P2 (µm)", shots.p2[i], y[zero], crossing(y, shots.p2[i]))
        end
    end
end

# The changes of core P2 of both series and the response to both outer cones 0.1 mm toward the
# waist, for an ensemble of the plasma and wall parameters. The reference is a fixed Lambertian
# wall, as in the other cases. A third argument, `bubble` or `ablator`, selects one model.
function wall_check()
    izumi, first_series = izumi_symcaps(moving_wall; step = 0.5)
    m = midscale_symcaps(moving_wall; step = 0.5)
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
    function results(θ)
        θ0 = (; θ..., loss_shift = 0.0)
        base = shell_p2(b, θ0)
        x = [core_p2(shell_p2(first_series[i], θ), first_series[i], base, b, izumi.p2[1]) for i in 2:length(izumi.shot)]
        push!(x, shell_p2(near, θ) - shell_p2(b, θ))
        for (_, models, moved) in sets
            y = [shell_p2(models[i], θ) for i in 2:m.n]
            append!(x, m.shots.p2[1] .+ y .- shell_p2(models[1], θ0))
            push!(x, shell_p2(moved, θ) - y[3])
        end
        return x
    end
    walls = wall_parameter_ranges()
    for (name, a, range) in (("bubble", 0.0, SHIFT_RANGE.bubble), ("ablator", 1.0, SHIFT_RANGE.ablator))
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
                  loss_shift = (-SHIFT_RANGE.bubble, 0.0, SHIFT_RANGE.bubble))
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
    println("change of P2 (% of P0) for a loss shift of ", -SHIFT_RANGE.bubble, ": ",join((@sprintf("%+.1f", x) for x in E[:, 1]), " "))
    println("change of P2 (% of P0) for a loss shift of +", SHIFT_RANGE.bubble, ": ",join((@sprintf("%+.1f", x) for x in E[:, 2]), " "))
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
    with, low, high = ablated(0.0), ablated(-SHIFT_RANGE.ablator), ablated(SHIFT_RANGE.ablator)
    ratio(h) = 100 .* h.moments[3, :] ./ h.moments[1, :]
    println(" t (ns)  nominal   with the ablator plasma, and a loss shift of ∓", SHIFT_RANGE.ablator, "          Fig. 10")
    foreach((τ, a, b, c, d) -> @printf("%6.2f  %7.1f %12.1f %20.1f %8.1f %18.1f\n", τ, a, b, c, d, ref(τ)), fine, ratio(without), ratio(with),
            ratio(low), ratio(high))
    peak = findall(>=(4.5), fine)
    rms(h) = sqrt(sum(abs2, ratio(h)[peak] .- ref.(fine[peak])) / length(peak))
    main = findall(>=(2.75), fine)
    # The temperatures after the last solution are an estimate for the end of the pulse and the
    # coast. The kernel is small at these times.
    kernel = displacement_kernel([ts; 8.9; 9.4; 14.0], [drive; drive[end]; 150.0; 80.0]; radius = M.capsule_radius,
                                 plasma.implosion.mass, fuel_mass = 0.22)
    weighted(h, p2 = h.moments[3, main]) = mean_flux(kernel, fine[main], h.moments[1, main], p2)
    @printf("rms difference from 4.5 ns: %.1f%%, and %.1f%% with the ablator plasma\n", rms(without), rms(with))
    @printf("displacement kernel: %.1f µm per %%, shell at 0.2 of the initial radius at %.2f ns (measured bang time 9.53 ns)\n",
            -kernel_integral(kernel, fine[main], ones(length(main)), fill(0.01, length(main))), kernel.t[end])
    @printf("mean flux P2 with the displacement kernel: Fig. 10 %.1f%%, nominal %.1f%%, with the ablator plasma %.1f%%\n",
            weighted(without, without.moments[1, main] .* ref.(fine[main]) ./ 100), weighted(without), weighted(with))
    @printf("  nominal with a loss shift of ∓%.1f: %.1f%% and %.1f%%\n", SHIFT_RANGE.bubble,
            (weighted(solved(build((; θ..., loss_shift = s)))) for s in (-SHIFT_RANGE.bubble, SHIFT_RANGE.bubble))...)
    @printf("  with the ablator plasma and a loss shift of ∓%.2f: %.1f%% and %.1f%%\n", SHIFT_RANGE.ablator, weighted(low), weighted(high))
end

# ---- Cone-fraction scan of the BigFoot platform

# Total power (TW) of the 0.85 MJ pulse in Fig. 1 of Baker et al. (2018). The times are 0.15 ns
# earlier than in the figure, so that the picket starts at the time of the calibration platform.
const BIGFOOT_TIME = [0.3, 0.41, 0.48, 0.56, 0.63, 0.7, 0.85, 1.0, 1.14, 1.32, 1.5, 1.65, 1.79, 1.94, 2.08, 2.44, 2.52, 2.59, 2.66,
                      2.74, 2.88, 3.03, 3.17, 3.32, 3.46, 3.61, 3.75, 3.9, 4.04, 5.13, 5.2, 5.28, 5.35, 5.42, 5.49, 5.57, 5.64, 5.71,
                      5.78, 5.86, 5.93] .- 0.15
const BIGFOOT_POWER = [2, 6.1, 17.1, 33.3, 39.4, 40.7, 37.2, 29.7, 25.5, 19.4, 26.2, 38.1, 51.4, 59.2, 61.7, 62.4, 64.7, 70.5, 79.2,
                       91.2, 119, 148.4, 175.9, 203.7, 232.1, 261.5, 282.2, 291.3, 294.5, 293.2, 291.3, 284.2, 268.6, 240.5, 197.2,
                       150.3, 99.6, 60.2, 26.5, 9.7, 0.0]

# The 5.40 mm shots had 1.0 MJ, with a peak of 320 TW and a pulse that is 0.55 ns longer (N161030,
# Fig. 4 of Casey et al., Phys. Plasmas 25, 056308, 2018).
function bigfoot_case(diameter)
    small = diameter < 5.5
    hohl = (length = 10.13, radius = diameter / 2, leh_radius = 1.725)
    time = [t > 4.85 ? t + 0.55small : t for t in BIGFOOT_TIME]
    power = BIGFOOT_POWER .* (small ? 320 / 294.5 : 1.0)
    total(t) = first(time) <= t <= last(time) ? _interp(time, power, t) : 0.0
    # The cone fraction is 0.16 in the foot and increases during the rise (N170109, Haan et al.,
    # LLNL-TR-741418, Fig. 4.14).
    function pulses(cf)
        c(t) = _interp([2.45, 3.1], [0.16, cf], clamp(t, 2.45, 3.1))
        return (inner = t -> c(t) * total(t), outer = t -> (1 - c(t)) * total(t))
    end
    # The outer aims are read from the rays in Fig. 1(b) of Berger et al., Phys. Plasmas 26, 012709
    # (2019), and scaled from a target 1.125 times larger. The inner aims are assumed.
    s = hohl.radius / BASECAMP.radius
    inner(k) = (BASECAMP_AIMS[k][1], BASECAMP_AIMS[k][2] * s)
    beams = pointed_quads(Dict(:outer50 => (5.46, 0.0), :outer44 => (4.88, 0.0), :inner30 => inner(:inner30), :inner23 => inner(:inner23)))
    table = CapsuleTable(moving_wall, hohl, BASECAMP_CAPSULE, beams)
    # The relative picket fluence of 0.6 is an estimate between 0.5 and 0.9.
    return cf -> symcap(hohl, BASECAMP_CAPSULE, beams, table, pulses(cf); fill = 0.3, fluence = 0.6, stop = last(time) - 0.02,
                        times = 2.5:0.25:(last(time) - 0.1))
end

# Slope of `y` against the cone fraction `x` (µm per 0.01)
cone_slope(x, y) = (dx = x .- sum(x) / length(x); 0.01 * sum(dx .* y) / sum(abs2, dx))

function bigfoot_check()
    data = baker2018_cone_fraction()
    for (diameter, energy) in ((5.75, 0.85), (5.40, 1.0))
        k = findall(i -> data.diameter[i] == diameter && data.energy[i] == energy, eachindex(data.p2))
        x = data.cone_fraction[k]
        shots = map(bigfoot_case(diameter), x)
        s = first(shots)
        @printf("\n%.2f mm, %.1f µm per %% of flux P2. P2 (µm) at cone fractions of %s, and slope (µm per 0.01)\n", diameter,
                kernel_integral(s.kernel, s.times, ones(length(s.times)), fill(0.01, length(s.times))), join(x, ", "))
        row(name, y) = println(rpad(name, 30), join((@sprintf("%7.1f", v) for v in y)), @sprintf("%8.2f", cone_slope(x, y)))
        row("measured, Baker", data.p2[k])
        row("measured, Casey", data.p2_casey[k])
        row("HYDRA", data.p2_simulated[k])
        for (name, plasma) in (("no plasma effects", (; opacity = 1e-9)), ("bubble", (;)), ("bubble and ablator", (; ablator = 1.0))),
            wall in (0.0, 0.5, 1.0)

            θ = (; symcap_nominal()..., ablator = 0.0, emission_exponent = 0.6, wall_fraction = wall, plasma...)
            row("$name, wall $wall", [shell_p2(m, θ) for m in shots])
        end
    end
end

# ---- Flux P2 of HYDRA simulations and the P2 of the shell and the hot spot

function kernel_check()
    HDC, CH = 3.5, 1.05                                     # densities, g/cm³ = mg/mm³
    layer(r, d, ρ) = 4π / 3 * (r^3 - (r - d)^3) * ρ
    # The HYBRID-E hot spots are measured (Pak et al., PRE 109, 025203, 2024). The temperature is that
    # of N221204, and its values before 3 ns and after 9 ns are estimates.
    f = n221204_fig10()
    hybride = ([0.3, 1.0, 2.2, 3.2, 3.9, 4.4, 5.0, 5.5, 6.0, 7.0, 8.3, 9.0, 9.6, 10.5, 14.0],
               [60.0, 125, 115, 140, 170, 200, 245, 270, 285, 298, 312, 295, 240, 180, 90])
    report(shot) = (h = haan2017_flux(shot); keep = findall(!isnan, h.p2); ((h.time, h.Tr), h.time[keep], h.p2[keep], h.hot_spot))
    # The kernel computes the P2 of the shell in flight, which exceeds the hot-spot P2. The shell of
    # the first four shots is the simulated hot spot plus the simulated difference between shell
    # and hot spot. This difference is 13 µm for N151020 (Haan et al., Sec. 4.1). For the others,
    # it is from the radiography shot of the same campaign (N161120, N160816, and N131118 in
    # Figs. 4.13, 4.11, and 4.7). The shells of N210808 and N221204 were measured on their
    # surrogates N220618 and N240304 (Ruof et al., Phys. Plasmas 33, 052706, 2026, Table IV).
    cases = [("N170109", report("N170109")..., -8 + 7, 7.25, 0.908, layer(0.908, 0.064, HDC), layer(0.844, 0.040, 0.25)),
             ("N161023", report("N161023")..., -7 + 5, 7.74, 0.908, layer(0.908, 0.064, HDC), layer(0.844, 0.050, 0.25)),
             ("N151020", report("N151020")..., -11.5 + 13, 14.97, 1.105, layer(1.105, 0.177, CH), layer(0.928, 0.069, 0.25)),
             ("N140520", report("N140520")..., -4 + 26.5, 16.0, 1.125, layer(1.125, 0.177, CH), layer(0.948, 0.069, 0.25)),
             ("N210808", hybride, f.t, 100 .* f.n210808, -2.3, 9.1, 9.3, 1.135, layer(1.135, 0.080, HDC), 0.22),
             ("N220919", hybride, f.t, 100 .* f.n220919, -10.8, NaN, 9.4, 1.135, layer(1.135, 0.085, HDC), 0.22),
             ("N221204", hybride, f.t, 100 .* f.n221204, 0.3, 21.7, 9.4, 1.135, layer(1.135, 0.085, HDC), 0.22)]
    # The last column is the constant flux P2 that would remove the difference from the shell.
    println("shot       scale of Tr   µm per %   shell from the flux (µm)   shell (µm)   hot spot (µm)   required flux P2 (%)")
    difference = map(cases) do (shot, (time, Tr), t, p2, hot_spot, reference, bang, radius, mass, fuel_mass)
        # The temperature is scaled so that the shell reaches 0.2 of its radius at bang time.
        kernels = map(0.8:0.01:1.25) do x
            try
                x => displacement_kernel([time; 30.0], x .* [Tr; 100.0]; radius, mass, fuel_mass)
            catch err
                err isa ArgumentError ? nothing : rethrow()
            end
        end
        x, kernel = argmin(k -> abs(last(k[2].t) - bang), filter(!isnothing, kernels))
        ts = max(0.5, first(t)):0.01:min(last(kernel.t), last(t))
        shell = sum(kernel(τ) * _interp(t, p2, τ) for τ in ts) * step(ts)
        gain = sum(kernel(τ) for τ in ts) * step(ts)
        @printf("%s %10.2f %12.1f %18.1f %18.1f %13.1f %18.1f\n", shot, x, gain, shell, reference, hot_spot, (reference - shell) / gain)
        (; shell = shell - reference, hot_spot = shell - hot_spot, flux = (reference - shell) / gain)
    end
    for (name, key, unit) in (("computed shell minus shell", :shell, " µm"), ("computed shell minus hot spot", :hot_spot, " µm"), ("required flux P2", :flux, "%"))
        x = filter(isfinite, getproperty.(difference, key))
        mean = sum(x) / length(x)
        println(name, @sprintf(": %.1f%s, standard deviation %.1f%s", mean, unit, sqrt(sum(abs2, x .- mean) / (length(x) - 1)), unit))
    end
end

const CASES = Dict("izumi" => izumi_check, "midscale" => midscale_check, "wall" => wall_check, "change" => change_check,
                   "signal" => signal_check, "n221204" => n221204_check, "bigfoot" => bigfoot_check, "kernel" => kernel_check)
get(() -> error("case must be one of $(join(sort(collect(keys(CASES))), ", "))"), CASES, CASE)()
