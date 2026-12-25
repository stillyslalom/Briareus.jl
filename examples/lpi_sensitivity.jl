# Sensitivity of the capsule drive shape to the uncertain parameters of the laser–plasma
# models, on four public configurations. Each parameter moves over its range one at a time,
# and random members move all of them together (`ModelEnsemble`). The results are in the
# research notes section "Uncertainty of the laser–plasma models (2026-12-23)".
#
#   julia --project=. -t auto examples/lpi_sensitivity.jl <case> [samples] [time] [h]
#
# `case` is one of the following:
# - `cylinder`: the HYBRID-E cylinder with quads at the mock pointing and no split;
# - `split`: the same cylinder with every outer quad split by ±0.5 mm in azimuth
#   (`hybride_mock_pointing`);
# - `outage`: `cylinder` without one upper 50° quad and without any correction, the
#   condition of shot N180917 of Izumi et al., Phys. Plasmas 28, 022706 (2021);
# - `frustraum`: the hohlraum of Baker et al. (2023) with the aims of the tutorial
#   `docs/literate/frustum_pointing.jl`.
# `samples` is the number of random members (24), `time` the time in ns (5.6), and `h` the
# wall mesh in mm (0.4).
#
# The cone powers are HYDRA's for N221204 at the time of the run (PRE 109, 025204 (2024),
# Fig. 9), with Δλ = 2.75 Å at 1ω. The wall albedo at this time is from
# `uniform_drive_history`. The changes from the nominal model are meaningful, but the absolute P2
# is not a prediction of a shot.
using Briareus, Briareus.Benchmarks, Printf, Random

const CASE = get(ARGS, 1, "cylinder")
const NSAMPLES = parse(Int, get(ARGS, 2, "24"))
const TIME = parse(Float64, get(ARGS, 3, "5.6"))
const H = parse(Float64, get(ARGS, 4, "0.4"))
CASE in ("cylinder", "split", "outage", "frustraum") || error("unknown case $CASE")

const UNSPLIT = Dict(k => (; v.z, v.r, s = 0.0) for (k, v) in Benchmarks.HYBRIDE_MOCK_POINTING)
const FRUSTRAUM = Dict(:inner23 => (4.16, -1.09), :inner30 => (4.70, -1.16),
                       :outer44 => (6.27, -0.06), :outer50 => (6.08, 0.15))     # (z, r), mm
powered(bs) = [remake(b; dlambda = b.group in (:inner23, :inner30) ? 2.75 / 3 : 0.0)
               for b in n221204_fig9_beams(bs, n221204_fig9(), TIME)]

# The target, the mesh of the picket map, the design, and the reference design from which
# the departure is computed under the same model
if CASE == "frustraum"
    profile = frustraum_profile(length = 12.24, waist_radius = 4.63, end_radius = 2.10)
    shape = (; profile, leh_radius = 1.55, capsule_radius = 1.281)
    half, radius = 6.12, 4.63
    quads = nif_quads()
    φ(b) = port_angles(b)[2]
    aim(b) = ((z, r) = FRUSTRAUM[b.group]; (r * cosd(φ(b)), r * sind(φ(b)), sign(b.port[3]) * z))
    reference = powered([remake(b; aim = aim(b), defocus = 0.0) for b in quads])
    design = reference
else
    shape = (; length = 11.24, radius = 3.2, leh_radius = 1.55, capsule_radius = 1.135)
    half, radius = 5.62, 3.2
    setup = CASE == "split" ? nif_beams() : nif_quads()
    reference = powered(hybride_mock_pointing(setup; table = UNSPLIT))
    gone = first(b.quad for b in reference if b.group === :outer50 && b.port[3] > 0)
    design = CASE == "split" ? powered(hybride_mock_pointing(setup)) :
             CASE == "outage" ? [b for b in reference if b.quad != gone] : reference
end
# The wall albedo at the time of the run, from the delivered power of N221204
albedo = let pulse = n221204_pulse(), used = findall(t -> 0 < t <= TIME, pulse.t), power = max.(pulse.power[used], 0.0)
    times = pulse.t[used]
    last(uniform_drive_history(hohlraum(; shape..., wall = nif_uranium()), t -> power[findfirst(==(t), times)], times).wall_albedo)
end
target = hohlraum(; shape..., wall = nif_uranium(; albedo), h = H, capsule_h = 0.25)
fine = hohlraum(; shape..., h = 0.25, capsule_h = 0.6)
s = Scenario(target, reference; observe = :capsule, time = TIME)
# The operator of an incomplete design has the ports of the remaining beams.
sd = length(design) == length(reference) ? s :
     subset(s, findall(b -> b.quad != gone, reference))

ranges = bubble_parameter_ranges(; radius)
bubble = BubbleAbsorption(; (haskey(shape, :profile) ? (; shape.profile) : (; radius))..., turn_on = 0.4,
                          capsule_radius = shape.capsule_radius, picket_ratio = 1.1)
picket(b) = CASE == "split" ? 0.5 : 2.0       # equal picket powers of the outer beams (TW)
_, linked = beam_resolved_lpi(bubble, fine, reference; cbet = hybride_cbet_iraum(), power = picket)

scaled(v, f) = v isa Tuple ? (v[1], f .* v[2]) : f * v
iraum = hybride_cbet_iraum(leh_z = half)
overlap = GaussianOverlap(; reference)
const CBET_MODELS = Dict("Gaussian" => with_overlap(iraum, overlap),
                         "cone-averaged" => iraum,
                         "ray" => ray_bypass(iraum, RayBypass(; reference)),
                         "n221204" => with_overlap(n221204_cbet(leh_z = half), overlap))
function build(θ)
    c = CBET_MODELS[θ.cbet]
    # `clamp_fit` moves the clamp over its ±29% error together with the inside multiplier,
    # along the correlation of the calibration, where their product is constant. `clamp`
    # scales the clamp alone by the error that remains at a correlation of −0.95.
    f = θ.clamp * θ.clamp_fit
    c = remake(c; outside = (; clamp = scaled(c.outside.clamp, f)),
               inside = (; clamp = scaled(c.inside.clamp, f), multiplier = scaled(c.inside.multiplier, 1 / θ.clamp_fit)))
    # The width follows the exponent along the phasing data (`bubble_parameter_ranges`).
    width = max(θ.azimuthal_width + 45 * (θ.speed_exponent - 0.2), 9.0)
    return (c, remake(linked; θ.speed, θ.speed_exponent, θ.opacity, azimuthal_width = width,
                      θ.collision_exponent, θ.stagnation))
end
parameters = (; ranges..., clamp = (0.92, 1.0, 1.08), clamp_fit = (0.775, 1.0, 1.29),
              cbet = ["Gaussian", "cone-averaged", "ray", "n221204"])

# The drive (relative), P2/P0, P4/P0, and the departure from the reference design under the
# same model for l = 1:4, in %
function outputs(lpi)
    ev = evaluate(remake(sd; lpi), design)
    c, m = flux_ylm(ev; lmax = 4), flux_moments(ev; lmax = 4)
    dep = design === reference ? zeros(4) :
          100 .* mode_departure(c, flux_ylm(evaluate(remake(s; lpi), reference); lmax = 4))
    return [c[1]; 100m[3] / m[1]; 100m[5] / m[1]; dep]
end
t0 = time()
ensemble = ModelEnsemble(build, parameters; samples = NSAMPLES)
r = ensemble_spread(outputs, ensemble)
@printf("%s at %.1f ns, h = %.2f mm: %d models, %.0f s\n", CASE, TIME, H, length(ensemble.models), time() - t0)
row(name, v) = @printf("%-26s %7.2f %7.2f %7.2f  | %6.2f %6.2f %6.2f %6.2f\n", name, v...)
println("                             drive%      P2      P4  | departure l = 1 to 4 (%)")
rel(v) = [100v[1] / r.nominal[1]; v[2:end]]
row("nominal", rel(r.nominal))
for (name, E) in pairs(r.effects), (k, col) in enumerate(eachcol(E))
    label = parameters[name] isa Tuple ? (k == 1 ? "low" : "high") : parameters[name][k+1]
    row("$name $label", rel(col))
end
row("std over random members", rel(r.std))
row("lower", rel(r.lower))
row("upper", rel(r.upper))
