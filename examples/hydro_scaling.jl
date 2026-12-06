# Hohlraum hydrodynamic scaling V&V benchmark (C. R. Weber et al., arXiv:2612.00400 (2026),
# Sec. II-III, Fig. 1).
#
# Scales a public HYBRID-E-class hohlraum (all linear dimensions, mesh spacing, beam aims,
# spot sizes, and pulse times multiplied by S) across S in {1.0, 1.2, 1.5, 1.8} and compares:
#   - P_L ~ S^2.0 (E_L ~ S^3.0, geometric area scaling): overdrives Tr because wall loss
#     falls as t^-0.38 ~ S^-0.38;
#   - P_L ~ S^1.6 (E_L ~ S^2.6, Weber et al. Fig. 1 scaling): keeps Tr(t/S) close across S;
#   - effective power exponent alpha_eff required to hold peak capsule Tr constant, both at
#     constant conversion efficiency (0.9) and with time-dependent nif_conversion().
#
# Also prints a scale-lock audit listing Briareus dynamics submodels whose parameters stay
# in physical mm/ns unless rescaled by the caller.
#
# Usage:
#   julia --project=. -t auto examples/hydro_scaling.jl

using Briareus, Printf

const BASE_GEOM = (length = 11.24, radius = 3.20, leh_radius = 1.82, capsule_radius = 1.135)
const BASE_H = (h = 1.0, capsule_h = 0.5)

# Simple public N221204-class pulse shape (total power in TW vs time in ns).
const BASE_PULSE_T = [0.0, 0.3, 0.8, 1.4, 3.8, 4.8, 5.8, 8.0, 8.6]
const BASE_PULSE_P = [0.0, 35.0, 35.0, 12.0, 18.0, 160.0, 440.0, 440.0, 0.0]
const BASE_SAMPLE_T = [0.5, 1.0, 2.5, 4.5, 5.5, 6.5, 7.5, 8.0]

function scaled_hohlraum_run(S::Real, power_exp::Real;
                             wall_mat = Material(:DU; albedo = du_wall_loss(), conversion = 0.9),
                             cap_mat = Material(:ablator; albedo = 2 / 7, conversion = 0.3),
                             leh_closure = nothing)
    t = hohlraum(;
        length = BASE_GEOM.length * S,
        radius = BASE_GEOM.radius * S,
        leh_radius = BASE_GEOM.leh_radius * S,
        capsule_radius = BASE_GEOM.capsule_radius * S,
        h = BASE_H.h * S,
        capsule_h = BASE_H.capsule_h * S,
        wall = wall_mat,
        capsule = cap_mat,
        leh_closure,
    )
    quads0 = nif_quads(; power = 1.0)
    # Scale aims, spot semi-axes, and defocus with S; scale quad power as S^power_exp.
    base_aims = Dict(:outer50 => (5.01, 0.0), :outer44 => (5.20, 0.0),
                     :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
    quads = map(quads0) do b
        z0, r0 = base_aims[b.group]
        sgn = b.port[3] >= 0 ? 1.0 : -1.0
        # Place aim along port radial direction in the equatorial plane.
        ρ = hypot(b.port[1], b.port[2])
        er = ρ > 0 ? Vec3(b.port[1] / ρ, b.port[2] / ρ, 0.0) : Vec3(1.0, 0.0, 0.0)
        aim = S * (r0 * er + Vec3(0.0, 0.0, sgn * z0))
        sp = SuperGaussianSpot(b.spot.a * S, b.spot.b * S; order = b.spot.order, angle = b.spot.angle)
        remake(b; aim, spot = sp, defocus = b.defocus * S, power = 1.0)
    end
    model = RadiationModel(t; closed = true)
    op = DepositionOperator(t, quads)
    per_quad_P = (BASE_PULSE_P ./ length(quads)) .* (S^power_exp)
    pulse = PulseShape(BASE_PULSE_T .* S, per_quad_P)
    times = BASE_SAMPLE_T .* S
    hist = drive_history(model, op, τ -> with_pulses(quads, pulse, τ), times)
    bud = energy_budget(hist)
    return (; S, power_exp, hist, peak_Tr = maximum(hist.Tr), bud)
end

function run_hydro_scaling()
    scales = [1.0, 1.2, 1.5, 1.8]
    println("=== Hohlraum Hydro-Scaling V&V (Weber et al., arXiv:2612.00400, Sec. II-III) ===")
    println("Constant conversion (0.9), du_wall_loss() with wall_history = true, alpha_cap = 2/7:")
    println()
    for (label, pexp) in (("Geometric area  P_L ~ S^2.0 (E_L ~ S^3.0)", 2.0),
                          ("Weber et al.    P_L ~ S^1.6 (E_L ~ S^2.6)", 1.6))
        println(label)
        @printf("  %4s  %9s  %8s  %8s  %8s  %8s\n",
                "S", "Peak Tr", "dTr(eV)", "Wall %", "LEH %", "Cap %")
        T0 = NaN
        for S in scales
            r = scaled_hohlraum_run(S, pexp)
            isnan(T0) && (T0 = r.peak_Tr)
            Ex = sum(values(r.bud.source))
            Ewall = r.bud.absorbed[:wall] + r.bud.absorbed[:cap_top] + r.bud.absorbed[:cap_bottom]
            Eleh = sum(values(r.bud.escaped))
            Ecap = r.bud.absorbed[:capsule]
            @printf("  %4.1f  %7.2f eV  %+7.2f  %7.1f%%  %7.1f%%  %7.1f%%\n",
                    S, r.peak_Tr, r.peak_Tr - T0,
                    100 * Ewall / Ex, 100 * Eleh / Ex, 100 * Ecap / Ex)
        end
        println()
    end

    # Fit exact constant-Tr power exponent between S = 1.0 and S = 1.8 by secant in pexp.
    for (label, wmat) in (("Constant eta = 0.9", Material(:DU; albedo = du_wall_loss(), conversion = 0.9)),
                          ("nif_conversion()", nif_uranium()))
        r1 = scaled_hohlraum_run(1.0, 1.6; wall_mat = wmat)
        r_lo = scaled_hohlraum_run(1.8, 1.6; wall_mat = wmat)
        r_hi = scaled_hohlraum_run(1.8, 2.0; wall_mat = wmat)
        # Peak Tr varies smoothly and nearly linearly in pexp over [1.6, 2.0].
        α_eff = 1.6 + 0.4 * (r1.peak_Tr - r_lo.peak_Tr) / (r_hi.peak_Tr - r_lo.peak_Tr)
        @printf("Effective constant-Tr exponent (%-18s): P_L ~ S^%.2f  (E_L ~ S^%.2f)  [S=1 peak %.1f eV]\n",
                label, α_eff, α_eff + 1, r1.peak_Tr)
    end

    # Dynamic-sink check: scaled LipClosure + 2nd-pass RocketRadius shrinking capsule.
    function dynamic_run(S, pexp)
        lc = LipClosure(; depth = 0.24 * S, hold_time = 0.4 * S, hold = (6.0 * S, 17.0 * S),
                        after = du_wall_loss())
        pass1 = scaled_hohlraum_run(S, pexp; wall_mat = nif_uranium(), leh_closure = lc)
        rr = rocket_implosion(pass1.hist; radius = BASE_GEOM.capsule_radius * S,
                              mass = 4.55 * S^3, fuel_mass = 0.22 * S^3, scale = S,
                              r_min = 0.20 * BASE_GEOM.capsule_radius * S)
        cap_dyn = Material(:HDC; albedo = CapsuleAlbedo(; albedo = 2 / 7, radius = rr),
                           conversion = 0.3)
        return scaled_hohlraum_run(S, pexp; wall_mat = nif_uranium(), cap_mat = cap_dyn,
                                   leh_closure = lc)
    end
    d1 = dynamic_run(1.0, 1.6)
    d_lo = dynamic_run(1.8, 1.6)
    d_hi = dynamic_run(1.8, 2.0)
    α_dyn = 1.6 + 0.4 * (d1.peak_Tr - d_lo.peak_Tr) / (d_hi.peak_Tr - d_lo.peak_Tr)
    @printf("Effective constant-Tr exponent (%-18s): P_L ~ S^%.2f  (E_L ~ S^%.2f)  [S=1 peak %.1f eV]\n",
            "nif_u+Lip+Rocket", α_dyn, α_dyn + 1, d1.peak_Tr)

    println()
    println("=== Scale-Lock Audit of Briareus Dynamics Submodels ===")
    println("The following submodels carry physical mm/ns defaults calibrated at NIF scale (S = 1)")
    println("and require explicit rescaling when modeling S != 1 facilities:")
    println("  - WallMotion:       start (0.8 ns), saturation (0.45 mm), knee (0.05 mm) [speed is scale-invariant]")
    println("  - LipClosure:       depth (0.24 mm), hold_time (0.4 ns), hold ((6.0, 17.0) ns)")
    println("  - BubbleAbsorption: radius, capsule_radius, stagnation, stagnation_width, collision, turn_on, delay")
    println("  - nif_conversion(): reference_time (1.0 ns), t0 (0.1 ns), 0.95 cap (reached earlier at S > 1)")
    println("  - RocketRadius:     explicitly scale-aware via `scale = S` (j ~ S^-6/17, t_ref = t/S)")
end

run_hydro_scaling()
