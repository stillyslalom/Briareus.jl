# Response of the capsule-flux P2 to the pointing of the outer cones, compared with published
# values for cylinders and a frustum.
#
#   julia --project=. -t auto examples/pointing_response.jl
#
# Both outer cones move by 0.1 mm toward the waist. The wall has a constant albedo, and the
# plasma absorbs no light. The wall is at its initial position or moved in by 0.225 or 0.45 mm.
# The last value is the saturation of `WallMotion`, and the aims do not move with the wall.
#
# The change of the flux P2 (% of P0) converts to hot-spot P2 (µm) with -10 µm per % of P0 and
# per mm of the initial capsule radius. This value is the integral of `displacement_kernel` over
# the pulse for the symcaps in `lpi_ensemble_check.jl` (10.1 to 10.6 for radii of 0.908 to
# 1.068 mm). The flux is evaluated at 0.87 of the initial radius, the mean radius of the
# ablation front with the kernel as the weight. No measured shape is used. The simulations of
# Pak et al. (below) result in -8.5 µm per % for a plastic capsule with a radius of 1.125 mm.
# The mean displacement of `WallMotion` with the same weight is 0.42 mm.
#
# Published values:
# - Cylinder, 6.2 mm diameter: about 5 µm of P2 per 0.1 mm, Berzak Hopkins, LLNL-CONF-753728
#   (OSTI 1762874). The aims are unpublished.
# - Frustum: 12 µm per 0.1 mm (N200108 and N200217) and 7 µm, or 10-12 µm after a correction
#   for the wavelengths (N200721 and N201018), Baker et al., Phys. Plasmas 30, 092708 (2023).
#   The 50° aims in Fig. 3(b) are 5.99, 6.09, and 6.19 mm. The 44.5° aims are unpublished.
#   `frustum_sensitivity.jl` includes the plasma models and three other design changes.
# - Ignition picket: 10% of P0 from view factors, for a hohlraum that is 0.7 mm longer with
#   outer aims 0.35 mm farther out, Milovich et al., OSTI 1763929.
# - Height of the outer spots: three shots of one design whose spots differ in height, Pak et
#   al., OSTI 1378553, Fig. 8. This is the only comparison without assumed aims, because the
#   height and the radius of the emission were measured.
#
# The converted x-rays of the wall leave it as cos(θ)^β per steradian (`emission_exponent`).
# The tables compare β = 1 (Lambertian), 0.6, and 0 (isotropic).
using Briareus, Briareus.Benchmarks, Printf

function outer_scenario(; half, radius, move = 0.0, aims, capsule, leh, albedo = 0.8, waist = nothing, power = 400.0, cone_fraction = 1 / 3)
    g = GroupPointing(nif_quads(); fields = (:z, :r))
    beams = apply(g, reduce(vcat, [[aims[k]...] for k in g.keys]))
    beams = [remake(b; power = power * (b.group in (:inner23, :inner30) ? cone_fraction / 16 : (1 - cone_fraction) / 32)) for b in beams]
    shape = waist === nothing ? (; length = 2half, radius = radius - move) :
            (; profile = frustraum_profile(length = 2half, waist_radius = waist - move, end_radius = waist - half * tand(23) - move))
    target(β) = hohlraum(; shape..., leh_radius = leh, capsule_radius = capsule, wall = gold(; albedo, conversion = 0.9, emission_exponent = β),
                         h = 0.4, capsule_h = 0.15)
    s = Scenario(target(1.0), beams; observe = :capsule, radiation = true, time = 5.5)
    # Response of the flux moments for another exponent, with the same view factors
    response(β) = β == 1 ? s.moment_response :
                  flux_response(RadiationModel(target(β), s.model.F), s.observed; time = 5.5, weights = s.moment_weights)
    return beams, s, response
end

isouter(b) = b.group in (:outer44, :outer50)
"The outer aims move by `d` (mm) toward the waist."
inward(beams, d) = [isouter(b) ? remake(b; aim = b.aim - Vec3(0.0, 0.0, sign(b.aim[3]) * d)) : b for b in beams]
"Flux P2/P0 (%) on the capsule."
function flux_p2(s, beams, response = s.moment_response)
    m = response * deposit(s.deposition, beams).element
    return 100 * m[3] / m[1]
end

# ---- The aims of the calibration platform from the published wall intensity

const INNER_AIMS = (inner30 = (3.63, -0.60), inner23 = (3.09, -1.09))
"Outer aims with the inner aims of a 10.13 mm hohlraum scaled to the half-length `half` (mm)."
aims(a44, a50, half) = Dict(:outer44 => (a44, 0.0), :outer50 => (a50, 0.0), (k => (z * half / 5.065, r) for (k, (z, r)) in pairs(INNER_AIMS))...)

function wall_intensity_check()
    d = izumi2021_wall_intensity()
    t = hohlraum(; length = 10.13, radius = 2.875, leh_radius = 1.685, capsule_radius = 0.908, h = 0.12, capsule_h = 0.3)
    quads = nif_quads()
    op = DepositionOperator(t, quads)
    wall = [e for e in eachindex(t.elem_area) if hypot(t.elem_centroid[e][1], t.elem_centroid[e][2]) > 2.7]
    height = [round(abs(t.elem_centroid[e][3]); digits = 3) for e in wall]
    levels = sort(unique(height))
    rows = [wall[findall(==(l), height)] for l in levels]
    k = findall(>=(1.8), d.z)
    curve = (d.lower[k] .+ d.upper[k]) ./ 2
    println("rms difference (1e14 W/cm²) from the wall intensity of Izumi et al. (2021), Fig. 4(b), with fitted inner and outer powers")
    for (name, a44, a50) in (("fitted aims", 5.56, 5.30), ("0.1 mm nearer the hole", 5.66, 5.40), ("example pointing of the tutorials", 5.20, 5.01))
        g = GroupPointing(quads; fields = (:z, :r))
        table = aims(a44, a50, 5.065)
        beams = apply(g, reduce(vcat, [[table[c]...] for c in g.keys]))
        intensity(cone) = (E = deposit(op, [remake(b; power = Float64(cone(b))) for b in beams]).element;
                           I = [sum(E[r]) / sum(t.elem_area[r]) for r in rows];
                           [Briareus._interp(levels, I, z) for z in d.z[k]])
        A = hcat(intensity(isouter), intensity(!isouter))
        @printf("  %-34s 44.5° %.2f, 50° %.2f mm: %.3f\n", name, a44, a50, sqrt(sum(abs2, A * (A \ curve) .- curve) / length(k)))
    end
end

# ---- The response for each platform and wall position

function response_table()
    cylinder = (half = 5.65, radius = 3.1, capsule = 0.98, leh = 1.825)
    frustum = (half = 6.12, radius = 0.0, capsule = 1.281, leh = 1.55)
    cases = (("5.75 mm cylinder, fitted aims", (; half = 5.065, radius = 2.875, capsule = 0.908, leh = 1.685, aims = aims(5.56, 5.30, 5.065)), ""),
             ("6.2 mm, aims scaled with length", (; cylinder..., aims = aims(5.56 * 5.65 / 5.065, 5.30 * 5.65 / 5.065, 5.65)), "5"),
             ("6.2 mm, aims of Zylstra (2018)", (; cylinder..., aims = aims(5.523, 5.775, 5.65)), "5"),
             ("  and 44.5° beams 0.35 mm inward", (; cylinder..., aims = aims(5.173, 5.775, 5.65)), "5"),
             ("6.4 mm, mock HYBRID-E aims", (; half = 5.62, radius = 3.2, capsule = 1.1, leh = 1.55, aims = aims(5.7, 5.8, 5.62)), ""),
             ("frustum, waist radius 4.63 mm", (; frustum..., waist = 4.63, aims = aims(6.35, 6.09, 6.12)), "7-12"),
             ("  and equal 44.5° and 50° aims", (; frustum..., waist = 4.63, aims = aims(6.09, 6.09, 6.12)), "7-12"))
    println("\nChange of the hot-spot P2 (µm) for both outer cones 0.1 mm toward the waist, for β = 1, 0.6, 0")
    @printf("%-34s %20s %20s %20s   %s\n", "wall displacement (mm)", "0", "0.225", "0.45", "published")
    for (name, kw, published) in cases
        cells = map((0.0, 0.225, 0.45)) do move
            beams, s, response = outer_scenario(; kw..., capsule = 0.87 * kw.capsule, move)
            d = map((1.0, 0.6, 0.0)) do β
                M = response(β)
                -10 * kw.capsule * (flux_p2(s, inward(beams, 0.1), M) - flux_p2(s, inward(beams, -0.1), M)) / 2
            end
            @sprintf("%+5.1f %+5.1f %+5.1f", d...)
        end
        @printf("%-34s %20s %20s %20s   %s\n", name, cells..., published)
    end
end

# ---- The measured height of the outer spots of Pak et al.

# The hot-spot P2 (µm) of three shots against the change of the measured outer height (mm), read
# from Fig. 8, with errors of about 0.05 mm and 0.7 µm. The view factors of the paper use a
# wall radius of 2.325 mm, which the same images show, a capsule radius of 0.8 mm, an albedo of
# 0.8, a cone fraction of 0.2, and -8.5 µm per % of P0. The image of a companion shot (Fig. 2b)
# shows the outer emission at 3.0-3.1 mm (read from the figure, ±0.1 mm). The gradient of the
# published curve at zero is about -2.7 µm per 0.1 mm.
function spot_height_check()
    height, core = [0.0, 0.04, 0.11], [0.0, -1.3, -3.9]
    slope = 0.1 * sum((height .- sum(height) / 3) .* core) / sum(abs2, height .- sum(height) / 3)
    @printf("\nChange of the hot-spot P2 (µm) for outer spots 0.1 mm farther from the waist (measured: %.1f)\n", slope)
    R = 2.325
    at(z) = Dict(:outer44 => (z - 0.15 + R / tand(44.5), 0.0), :outer50 => (z + 0.15 + R / tand(50), 0.0), :inner30 => (3.28, -0.60), :inner23 => (2.74, -1.09))
    for cone_fraction in (0.2, 0.33)
        beams, s, response = outer_scenario(; half = 4.715, radius = R, aims = at(3.0), capsule = 0.8, leh = 1.55, cone_fraction)
        for β in (1.0, 0.6, 0.0)
            M = response(β)
            P(z) = flux_p2(s, inward(beams, 3.0 - z), M)
            @printf("  cone fraction %.2f, β %.1f:  %s\n", cone_fraction, β,
                    join((@sprintf("%.1f mm %+.1f", z, -8.5 * (P(z + 0.05) - P(z - 0.05))) for z in 2.8:0.1:3.2), "   "))
        end
    end
end

# ---- The view factors of Milovich et al. for the ignition picket

function picket_check()
    println("\nIgnition picket: change of flux P2 (% of P0) for a hohlraum 0.7 mm longer and outer aims 0.35 mm farther out (published: +10)")
    R, L = 2.875, 9.43
    # Spot heights of the Rev5 pointing in a hohlraum of 5.44 mm diameter and 10.01 mm length,
    # and the heights for the same offset between the aims and the entrance holes
    offset = R / tand(44.5) - 2.72 / tand(44.5), R / tand(50) - 2.72 / tand(50)
    for (name, z44, z50) in (("heights of Rev5", 2.45, 2.75), ("same offset from the holes", 2.45 - 0.29 - offset[1], 2.75 - 0.29 - offset[2])), albedo in (0.3, 0.5)
        P = map(((0.0, 0.0), (0.35, 0.35))) do (stretch, out)
            a = Dict(:outer44 => (z44 + R / tand(44.5) + out, 0.0), :outer50 => (z50 + R / tand(50) + out, 0.0),
                     (k => (L / 2, (L / 2 - (z + R / tand(θ))) * tand(θ)) for (k, z, θ) in ((:inner30, -0.26, 30.0), (:inner23, -0.57, 23.5)))...)
            beams, s, _ = outer_scenario(; half = L / 2 + stretch, radius = R, capsule = 1.11, leh = 1.55, albedo, aims = a, cone_fraction = 0.2)
            flux_p2(s, beams)
        end
        @printf("  %-28s spots %.2f and %.2f mm, albedo %.1f: %+.1f\n", name, z44, z50, albedo, P[2] - P[1])
    end
end

wall_intensity_check()
spot_height_check()
response_table()
picket_check()
