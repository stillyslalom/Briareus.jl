# Uncertainty of the change of the capsule drive when the pointing changes, for small and large
# changes and for a missing quad. The results are in the research notes subsection "Small and
# large pointing changes".
#
#   julia --project=. -t auto examples/pointing_change.jl [samples] [h] [response]
#
# The configuration is public: the HYBRID-E cylinder with quads at `hybride_mock_pointing`
# without a split, and the HYDRA cone powers of N221204 (PRE 109, 025204 (2024), Fig. 9). The
# wall albedo against time is from `uniform_drive_history` with the delivered power of the shot.
# The results are means over time with the weight of `displacement_kernel` for the measured
# radiation temperature of the shot, so a single phase of the pulse does not determine them.
#
# One ensemble varies the bubble, the cross-beam transfer, the error of the inner loss, and the
# wall together. The error of the inner loss has two parts (`InnerLossError`):
# - `shift` is common to both pointings;
# - `change` is proportional to the change of the loss that the model computes for each beam.
#
# The option `response` prints the response of P2 to the outer pointing against time for three
# wall displacements, with and without each plasma model.
using Briareus, Briareus.Benchmarks, Printf, Random

const NSAMPLES = parse(Int, get(ARGS, 1, "16"))
const H = parse(Float64, get(ARGS, 2, "0.45"))
const INNER = (:inner23, :inner30)
const TIMES = 4.0:0.75:8.5
const R0 = 3.2
const SHAPE = (; length = 11.24, leh_radius = 1.55, capsule_radius = 1.135)
# The kernel for the Dante 1 temperature. The temperatures before 3.3 ns and after 9.3 ns, outside
# the measurement, are estimates. The kernel has little weight at these times. The ablator is
# 85 µm of diamond around 0.22 mg of fuel.
const KERNEL = let pulse = n221204_pulse(), used = findall(i -> isfinite(pulse.dante1[i]) && pulse.t[i] <= 9.3, eachindex(pulse.t))
    t, Tr = Float64.(pulse.t[used]), Float64.(pulse.dante1[used])
    displacement_kernel([0.4; 1.0; 2.0; t; 9.5; 14.0], [100.0; 150.0; 140.0; Tr; 150.0; 80.0]; radius = SHAPE.capsule_radius,
                        mass = 4π / 3 * (SHAPE.capsule_radius^3 - 1.05^3) * 3.5, fuel_mass = 0.22)
end
const WEIGHTS = KERNEL.(TIMES) ./ sum(KERNEL.(TIMES))
const MOTION = WallMotion(start = 1.2, saturation = 0.38)      # as in examples/n221204.jl

# ---- The reference and the changed pointings. `powered` sets the beam powers.

const UNSPLIT = Dict(k => (; v.z, v.r, s = 0.0) for (k, v) in Benchmarks.HYBRIDE_MOCK_POINTING)
reference = [remake(b; dlambda = b.group in INNER ? 2.75 / 3 : 0.0) for b in hybride_mock_pointing(nif_quads(); table = UNSPLIT)]
toward_waist(d) = [b.group in INNER ? b : remake(b; aim = b.aim .- (0, 0, sign(b.port[3]) * d)) for b in reference]

# One upper 50° quad is missing, as in N180917 of Izumi et al., Phys. Plasmas 28, 022706 (2021).
in_ring(b) = b.group === :outer50 && b.port[3] > 0
azimuth(b) = atand(b.port[2], b.port[1])
const GONE = first(b.name for b in reference if in_ring(b))
const GAP = first(azimuth(b) for b in reference if b.name == GONE)
incomplete = [b for b in reference if b.name != GONE]
# Each of the seven other spots moves toward the gap by half of the way to an even spacing. The
# beams cross the axis near the entrance hole, so a spot is on the wall opposite its port, and
# the motion along the azimuthal direction of the port has the opposite sign there.
function respaced(b)
    in_ring(b) || return b
    φ = azimuth(b)
    s = -0.5 * deg2rad((mod(φ - GAP, 360) - 180) * (8 / 7 - 1)) * R0
    return remake(b; aim = b.aim .+ s .* (-sind(φ), cosd(φ), 0.0))
end
# The aims and, for each beam, the factor of the power per beam of its cone
raised(b) = in_ring(b) ? 8 / 7 : 1.0
const CASES = (("outer cones 0.1 mm", toward_waist(0.1), b -> 1.0),
               ("outer cones 0.5 mm", toward_waist(0.5), b -> 1.0),
               ("quad missing", incomplete, b -> 1.0),
               ("ring at 8/7 power", incomplete, raised),
               ("ring respaced", map(respaced, incomplete), raised))
const FIG9 = n221204_fig9()
# The powers of the full design at time `t`, so that a missing quad reduces the total
function powered(beams, factor, t)
    P = Dict(b.name => b.power for b in n221204_fig9_beams(reference, FIG9, t))
    return [remake(b; power = P[b.name] * factor(b)) for b in beams]
end

# ---- Models

const FINE = hohlraum(; SHAPE..., radius = R0, h = 0.25, capsule_h = 0.6)
const BUBBLE = BubbleAbsorption(; radius = R0, turn_on = 0.4, SHAPE.capsule_radius, picket_ratio = 1.1)
const LINKED = last(beam_resolved_lpi(BUBBLE, FINE, reference; power = b -> 2.0))
const IRAUM = hybride_cbet_iraum(leh_z = SHAPE.length / 2)
const OVERLAP = GaussianOverlap(; reference)
const TRANSFER = Dict("ray" => ray_bypass(IRAUM, RayBypass(; reference)), "Gaussian" => with_overlap(IRAUM, OVERLAP),
                      "n221204" => with_overlap(n221204_cbet(leh_z = SHAPE.length / 2), OVERLAP))

# The scenarios at all times for a wall fraction in steps of 0.25 and three emission exponents.
# The wall has almost stopped at 4 ns, so one displacement applies to all times.
const ALBEDO = let pulse = n221204_pulse(), used = findall(t -> t > 0, pulse.t)
    h = uniform_drive_history(hohlraum(; SHAPE..., radius = R0, wall = nif_uranium()), t -> max(pulse.power[findfirst(==(t), pulse.t)], 0.0), pulse.t[used])
    TabulatedAlbedo(h.time, h.wall_albedo)
end
const FRACTIONS, EXPONENTS = 0:0.25:1, (0.0, 0.6, 1.0)
nearest(x, values) = values[argmin(abs.(values .- x))]
const FACTORS, SCENARIOS = Dict{Float64,Any}(), Dict{Tuple{Float64,Float64},Any}()
function scenarios(fraction, exponent)
    f, β = nearest(fraction, FRACTIONS), nearest(exponent, EXPONENTS)
    return get!(SCENARIOS, (f, β)) do
        build = moving_hohlraum(remake(MOTION; fraction = f); radius = R0, SHAPE..., wall = nif_uranium(albedo = ALBEDO, emission_exponent = β), h = H, capsule_h = 0.3)
        target = build(6.0)
        model = haskey(FACTORS, f) ? RadiationModel(target, FACTORS[f]) : RadiationModel(target)
        FACTORS[f] = model.F
        s = Scenario(target, reference; observe = :capsule, time = first(TIMES), model)
        full = [remake(s; time = t) for t in TIMES]
        keep = findall(b -> b.name != GONE, reference)
        return (; full, incomplete = [subset(x, keep) for x in full])
    end
end

scaled(v, f) = v isa Tuple ? (v[1], f .* v[2]) : f * v
transfer(θ) = (c = TRANSFER[θ.cbet]; remake(c; outside = (; clamp = scaled(c.outside.clamp, θ.clamp)), inside = (; clamp = scaled(c.inside.clamp, θ.clamp))))
absorption(θ) = remake(LINKED; wall = remake(MOTION; fraction = θ.wall_fraction), θ.speed, θ.speed_exponent, θ.opacity, θ.azimuthal_width,
                       θ.collision_exponent, θ.stagnation)

# The real spherical-harmonic coefficients (l = 0 to 4) of the flux at each time
function coefficients(s, lpi, beams, factor)
    sets = length(beams) == length(reference) ? s.full : s.incomplete
    return [flux_ylm(evaluate(remake(sc; lpi), powered(beams, factor, t)); lmax = 4) for (t, sc) in zip(TIMES, sets)]
end

# The shape of the reference, and for each case the change of the shape and of the drive (%)
function results(θ)
    s = scenarios(θ.wall_fraction, θ.emission_exponent)
    lpi = (transfer(θ), InnerLossError(absorption(θ), θ.loss_shift; change = θ.loss_change, reference))
    history = coefficients(s, lpi, reference, b -> 1.0)
    # The kernel applies to the flux relative to the mean flux of the reference at each time
    weighted(ys) = sum(w .* y ./ first(h) for (w, y, h) in zip(WEIGHTS, ys, history))
    y0 = weighted(history)
    out = 100 .* y0 ./ y0[1]
    for (_, beams, factor) in CASES
        y = weighted(coefficients(s, lpi, beams, factor))
        append!(out, 100 .* (y ./ y[1] .- y0 ./ y0[1]), 100 * (y[1] / y0[1] - 1))
    end
    return out
end

const RANGES = bubble_parameter_ranges(; radius = R0)
const PARAMETERS = (; RANGES..., clamp = (0.92, 1.0, 1.08), cbet = ["ray", "Gaussian", "n221204"], loss_shift = (-0.9, 0.0, 0.9),
                    loss_change = (-4.0, 0.0, 4.0), wall_parameter_ranges()...)
const SOURCES = ("bubble" => keys(RANGES), "transfer" => (:clamp, :cbet), "shift" => (:loss_shift,), "change" => (:loss_change,),
                 "wall" => (:wall_fraction, :emission_exponent))

# The variance that a parameter causes, for a uniform distribution over its range or over its
# alternatives
function variance(r, p)
    E = r.effects[p]
    PARAMETERS[p] isa Tuple && return abs2.(E[:, 2] .- E[:, 1]) ./ 12
    X = [zeros(size(E, 1)) E]
    return vec(sum(abs2, X .- sum(X; dims = 2) ./ size(X, 2); dims = 2)) ./ size(X, 2)
end

function spread()
    t0 = time()
    r = ensemble_spread(results, ModelEnsemble(identity, PARAMETERS; samples = NSAMPLES))
    @printf("h = %.2f mm, %d random members, %.0f s\n", H, NSAMPLES, time() - t0)
    V = [sum(variance(r, p) for p in ps) for (_, ps) in SOURCES]
    mean = sum(r.samples; dims = 2) ./ NSAMPLES
    total = vec(sum(abs2, r.samples .- mean; dims = 2)) ./ (NSAMPLES - 1)
    modes(l) = l^2+1:(l+1)^2
    amplitude(v) = @sprintf("%9.2f", sqrt(sum(v)))
    println("The amplitudes are the rms over m of the coefficients of degree l in % of the mean flux, and P2/P0")
    println("and the drive are in %. The columns after `change` are standard deviations.")
    println("                        change   members", join((lpad(n, 9) for (n, _) in SOURCES)))
    row(label, x, scale, I) = println(rpad(label, 22), @sprintf("%8.2f ", x), amplitude(scale^2 .* total[I]), join((amplitude(scale^2 .* v[I]) for v in V)))
    for l in 1:4
        row("reference          l=$l", sqrt(sum(abs2, r.nominal[modes(l)])), 1, modes(l))
    end
    for (i, (name, _, _)) in enumerate(CASES)
        o = 25 + 26 * (i - 1)
        for l in 1:4
            row("$(rpad(name, 18)) l=$l", sqrt(sum(abs2, r.nominal[o .+ modes(l)])), 1, o .+ modes(l))
        end
        row("$(rpad(name, 18)) P2", sqrt(5) * r.nominal[o+7], sqrt(5), o+7:o+7)
        row("$(rpad(name, 18)) P0", r.nominal[o+26], 1, o+26:o+26)
    end
    @printf("reference P2/P0 %.1f%%, members %.1f to %.1f%%\n", sqrt(5) * r.nominal[7], sqrt(5) * r.lower[7], sqrt(5) * r.upper[7])
end

function response()
    θ = map(p -> p isa Tuple ? p[2] : first(p), PARAMETERS)
    p2(sc, lpi, beams, t) = (m = flux_moments(evaluate(remake(sc; lpi), powered(beams, b -> 1.0, t)); lmax = 2); 100 * m[3] / m[1])
    println("change of P2/P0 (%) for the outer cones 0.1 mm toward the waist, with a Lambertian wall")
    println("fraction  t (ns)     none   transfer    bubble      both")
    for f in (0.0, 0.5, 1.0)
        s, x = scenarios(f, 1.0), (; θ..., wall_fraction = f)
        for (t, sc) in zip(TIMES, s.full)
            models = (nothing, transfer(x), absorption(x), (transfer(x), absorption(x)))
            @printf("%8.1f %7.2f %s\n", f, t, join((@sprintf("%8.2f  ", p2(sc, m, toward_waist(0.1), t) - p2(sc, m, reference, t)) for m in models)))
        end
    end
end

"response" in ARGS ? response() : spread()
