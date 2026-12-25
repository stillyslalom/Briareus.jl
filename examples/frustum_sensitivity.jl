# Response of the hot-spot P2 to four design changes in the frustum-shaped hohlraum of Baker et
# al., Phys. Plasmas 30, 092708 (2023), compared with the measured changes in
# `baker2023_symmetry`. The results are in the research notes section "Frustum: pointing,
# wavelength, cone fraction, and wall angle".
#
#   julia --project=. -t auto examples/frustum_sensitivity.jl
#
# The changes are both outer cones 0.1 mm away from the waist, inner cones 1 angstrom longer
# (1 omega), 0.01 more inner cone fraction at peak power, and a wall angle of 25 instead of 23
# degrees. The table compares the models without plasma effects, with the cross-beam transfer,
# with the wall bubble, and with both, for a fixed wall and for one half and all of the
# displacement of `WallMotion`.
#
# No parameter is fitted to the frustum shots. Published inputs:
# - the waist radius of 4.63 mm (23 degrees) and 4.88 mm (25 degrees), and the end radius of
#   2.10 mm, from Figs. 3(a) and 4(a);
# - the 50° aims of 5.99 to 6.19 mm in Fig. 3(b), with their center at 6.09 mm;
# - the total power and radiation temperature of N210117. The symcaps have unpublished pulses of
#   the same shape.
#
# Assumed inputs:
# - the 44.5° aims, equal to the 50° aims, and in one row 0.26 mm farther out. The paper states
#   only that the 44.5° aims of the layered shots are farther out;
# - the inner aims of the tutorial `docs/literate/frustum_pointing.jl`;
# - an inner cone fraction of 0.33 at all times, the reference value of the paper.
#
# `displacement_kernel` converts the flux P2 to µm. It is integrated from 2 to 6 ns, and the
# changes of the flux outside this interval are neglected (21% of the kernel).
using Briareus, Briareus.Benchmarks, Printf

const INNER = (:inner23, :inner30)
const HALF, CAPSULE = 6.12, 1.281
const PULSE = baker2023_pulse()
# The temperatures before 1.3 and after 8.4 ns are estimates. The shell is 81 µm of diamond
# around gas with 4 mg/cm³.
const KERNEL = displacement_kernel([0.2; 0.8; PULSE.time; 10.0; 14.0], [100.0; 165.0; PULSE.Tr; 150.0; 80.0]; radius = CAPSULE,
                                   mass = 4π / 3 * (CAPSULE^3 - 1.2^3) * 3.5, fuel_mass = 0.029)
const TIMES = 2.2:0.4:5.8
const WEIGHTS = [sum(KERNEL, t-0.175:0.05:t+0.2) * 0.05 for t in TIMES]        # µm per %

# ---- The beams

const AIMS = Dict(:inner23 => (4.16, -1.09), :inner30 => (4.70, -1.16), :outer44 => (6.09, 0.0), :outer50 => (6.09, 0.0))
function pointed(aims)
    p = GroupPointing(nif_quads(); fields = (:z, :r))
    return apply(p, reduce(vcat, [[aims[k]...] for k in p.keys]))
end
function powered(beams, t; cone_fraction = 0.33, change = 0.0)
    c = cone_fraction + (t >= 3.4 ? change : 0.0)
    return [remake(b; power = PULSE.power(t) * (b.group in INNER ? c / 16 : (1 - c) / 32)) for b in beams]
end
outward(beams, d) = [b.group in INNER ? b : remake(b; aim = b.aim .+ (0, 0, sign(b.port[3]) * d)) for b in beams]
longer(beams, Δλ) = [b.group in INNER ? remake(b; dlambda = Δλ / 3) : b for b in beams]

# ---- The flux on the capsule for a displaced wall, interpolated between four displacements

const WAIST = Dict(23 => 4.63, 25 => 4.88)
const DISPLACEMENTS = 0.0:0.15:0.45
profile(angle, d = 0.0) = frustraum_profile(length = 2HALF, waist_radius = WAIST[angle] - d, end_radius = 2.10 - d)
target(angle, d = 0.0; albedo = du_wall_loss()) =
    hohlraum(; profile = profile(angle, d), leh_radius = 1.55, capsule_radius = 0.87 * CAPSULE, capsule_h = 0.25,
             wall = nif_uranium(; albedo, emission_exponent = 0.6), h = 0.5)
# The wall albedo against time is from the power balance of the hohlraum with 23 degrees and the wall
# loss of depleted uranium. The scenarios are at each time of `TIMES`.
const ALBEDO = let h = uniform_drive_history(target(23), PULSE.power, 0.02:0.02:last(TIMES)+0.1)
    TabulatedAlbedo(h.time, h.wall_albedo)
end
const SCENARIOS = Dict(k => begin
    s = Scenario(target(k...; albedo = ALBEDO), pointed(AIMS); observe = :capsule, radiation = true, time = first(TIMES))
    Dict(t => remake(s; time = t) for t in TIMES)
end for k in Iterators.product(keys(WAIST), DISPLACEMENTS))

function flux_p2(angle, d, beams, t)
    p2(x) = (s = SCENARIOS[(angle, x)][t]; m = s.moment_response * deposit(s.deposition, beams).element; 100 * m[3] / m[1])
    k = clamp(searchsortedlast(DISPLACEMENTS, d), 1, length(DISPLACEMENTS) - 1)
    a = (d - DISPLACEMENTS[k]) / step(DISPLACEMENTS)
    return (1 - a) * p2(DISPLACEMENTS[k]) + a * p2(DISPLACEMENTS[k+1])
end

"Hot-spot P2 (µm) for the beams, wall angle, and laser–plasma model."
function core_p2(beams, angle, lpi, wall; kw...)
    return sum(zip(TIMES, WEIGHTS)) do (t, w)
        w * flux_p2(angle, min(wall_displacement(wall, t), 0.45), apply_lpi(lpi, powered(beams, t; kw...), t), t)
    end
end

# ---- The models

# The schedules of the transfer model are 1.1 ns earlier than for N221204. The saturation changes at
# the start of the final rise, which is at 3.04 ns here and at 4.11 ns in the delivered pulse of
# N221204 (`pulse_rise`). The picket fluence is 0.8 of the calibration platform (`picket_fluence`,
# cone fraction 0.33).
transfer(beams) = with_overlap(hybride_cbet_iraum(leh_z = HALF, delay = -1.1), GaussianOverlap(; reference = beams))
bubble(angle, wall) = BubbleAbsorption(; profile = profile(angle), turn_on = 0.2, capsule_radius = CAPSULE, picket_ratio = 0.8, wall)
const MODELS = ("no plasma effects" => (beams, angle, wall) -> nothing,
                "transfer" => (beams, angle, wall) -> transfer(beams),
                "bubble" => (beams, angle, wall) -> bubble(angle, wall),
                "transfer and bubble" => (beams, angle, wall) -> (transfer(beams), bubble(angle, wall)))

function row(label, model, fraction, aims = AIMS)
    beams, wall = pointed(aims), remake(WallMotion(); fraction)
    p2(b; angle = 23, kw...) = core_p2(b, angle, model(beams, angle, wall), wall; kw...)
    p0 = p2(beams)
    pointing = (p2(outward(beams, 0.1)) - p2(outward(beams, -0.1))) / 2
    cone = (p2(beams; change = 0.02) - p2(beams; change = -0.02)) / 4
    @printf("%-22s %8.1f %10.1f %11.1f %14.2f %11.1f %8.0f\n", label, fraction, pointing, 2 * (p2(longer(beams, 0.5)) - p0), cone,
            p2(beams; angle = 25) - p0, p0)
end

@printf("kernel %.1f µm per %%, and %.1f from 2 to 6 ns\n", sum(KERNEL, KERNEL.t[1]:0.01:KERNEL.t[end]) * 0.01, sum(WEIGHTS))
println("change of the hot-spot P2 (µm)")
println("model                      wall   pointing  wavelength  cone fraction  wall angle   P2")
m = baker2023_symmetry()
println(rpad("measured", 31), join((rpad(a == b ? "$a" : "$a to $b", 13) for (a, b) in zip(m.low, m.high))), "3 to 30")
for (label, model) in MODELS, fraction in (0.0, 0.5, 1.0)
    row(label, model, fraction)
end
println("44.5° aims 0.26 mm farther out")
for (label, model) in MODELS
    row(label, model, 1.0, merge(AIMS, Dict(:outer44 => (6.35, 0.0))))
end
