# # From drive asymmetry to implosion metrics
#
# Briareus computes the x-ray flux on the capsule, whereas NIF measures the implosion.
# Neutron time-of-flight (nToF) detectors measure the hot-spot velocity through the
# Doppler shift of the fusion neutrons, x-ray and neutron images record the hot-spot shape,
# and neutron diagnostics record the yield. Published transfer functions connect the flux
# to these measurements for the low modes. This tutorial applies them through a thin layer
# of reduced models:
#
# - a hot-spot velocity from the flux mode 1 ([`hotspot_velocity`](@ref)), either static
#   or weighted over a [`drive_history`](@ref) with a Green's function
#   ([`ResponseKernel`](@ref));
# - piston-model yield factors ([`implosion_metrics`](@ref), [`mode1_tolerance`](@ref));
# - P2 swing metrics over a pulse ([`swing_metrics`](@ref)) and the P2 of the shell from the
#   rocket model ([`displacement_kernel`](@ref));
# - a velocity budget for beam errors ([`velocity_uncertainty`](@ref)), its inverse from a
#   measured velocity ([`infer_velocity_errors`](@ref)), and a velocity penalty for
#   objectives ([`VelocityPenalty`](@ref)).
#
# Each model is a published fit for particular NIF platforms, and each section below cites
# the paper behind it. The sensitivities are engineering defaults. Replace them with
# design-specific numbers whenever those are available.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
using Random
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The hohlraum
#
# This tutorial reuses the hohlraum and pointing from the [Pointing and power errors](@ref)
# tutorial on a coarser mesh. The hohlraum measures 10.1 × 5.75 mm, with 3.1 mm entrance
# holes and a capsule of radius 0.9 mm. Its 48 quads each carry 8 TW.

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                  wall = gold(albedo = 0.85, conversion = 0.8), h = 0.6, capsule_h = 0.2)
p = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
example = Dict(:outer50 => (5.01, 0.0), :outer44 => (5.20, 0.0),
               :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
quads = apply(p, reduce(vcat, [[example[k]...] for k in p.keys]))
scenario = Scenario(target, quads; observe = :capsule, viewfactor_kw = (; closed = true))
@printf("%d elements, %d quads\n", nelements(target), length(quads))

# ## Mode 1 as a hot-spot velocity
#
# A dipole drive ``1 + \varepsilon\cos\gamma`` pushes the shell harder on its bright
# side, so the hot spot moves away from that side (Casey et al., PRL 126, 025002, 2021).
# The published sensitivity is about 100 km/s per percent of ``\varepsilon`` over the
# rise and peak. Young et al. (Phys. Plasmas 27, 082702, 2020) found a 0.44% rise-and-peak
# mode 1 on N170601. From view factors and their Green's function, they predicted
# 44.7 km/s, while 3D HYDRA simulations gave 37.6 km/s. Kritcher et al. (2024) report
# about 0.7% on N230729, which corresponds to 70–75 km/s without burn.
#
# By default, `hotspot_velocity` applies [`HOTSPOT_VELOCITY_PER_PERCENT`](@ref), which
# is 100 km/s per percent. Its input is [`mode1_vector`](@ref),
# ``\sqrt3\,(c_{11}, c_{1,-1}, c_{10})/c_{00}``, whose norm `mode_amplitude(c, 1)` is the
# ``\varepsilon`` used in these papers. The test below lights a sphere with a known
# dipole and compares the velocity with each published case.

sphere = Target(Component(:s, icosphere_mesh(1.0; n = 8), gold()))
W = ylm_weights(sphere, 1:nelements(sphere); lmax = 1)
n̂ = normalize([0.3, -0.5, 0.8])
dipole(ε) = W * [1 + ε * dot(n̂, normalize(sphere.elem_centroid[e])) for e in 1:nelements(sphere)]
for (case, ε, published_v) in (("Young N170601", 0.0044, "37.6 (3D HYDRA), 44.7 (VF + G)"),
                               ("Kritcher N230729", 0.007, "70–75 (burn-off)"),
                               ("Spears 2014, peak", 0.02, "120 (saturated)"))
    v = hotspot_velocity(dipole(ε))
    @printf("%-18s %.2f%%: %5.1f km/s, direction · n̂ = %+.4f; published %s\n", case,
            100ε, norm(v), dot(normalize(v), n̂), published_v)
end

# The first two velocities fall within the published ranges. Spears et al. (Phys.
# Plasmas 21, 042702, 2014) applied a 2% mode 1 in 2D simulations and obtained 120 km/s.
# The linear rule gives 200 km/s for that case, which lies outside its range of validity,
# because Young et al. found the response linear only below about 0.75%. Treat
# velocities above about 80 km/s from this rule as upper bounds.

# ## One unpowered quad and a displaced target
#
# Setting one quad to zero power leaves a mode 1 of 1.4–2.1%, beyond the linear
# range, but the comparison between cones remains valid. On N170827, Young et al. found
# that an unpowered inner quad produces about twice the hot-spot velocity of an unpowered
# outer quad. The loop below sets each quad to zero power in turn and averages the
# velocity over the quads in each cone.

for g in (:inner23, :inner30, :outer44, :outer50)
    vs = [norm(hotspot_velocity(evaluate(scenario, [j == i ? remake(b; power = 0.0) : b
                                                    for (j, b) in enumerate(quads)])))
          for (i, q) in enumerate(quads) if q.group === g]
    @printf("%-8s quad without power: %4.0f km/s (%.1f%% mode 1)\n", g, sum(vs) / length(vs),
            sum(vs) / length(vs) / 100)
end

# In this hohlraum, an unpowered inner quad produces 1.2–1.5 times the velocity of an
# unpowered outer quad, compared with Young's factor of 2. The difference comes from the
# hohlraum rather than from the model. The test suite reproduces Young's static model of
# N170827: an 11.3 × 5.27 mm hohlraum whose hohlraum, entrance-hole, and capsule radii
# are reduced to 85%, with albedo 0.8, the requested pulses, and the digitized Green's
# function [`young2020_kernel`](@ref Briareus.Benchmarks.young2020_kernel). On that setup,
# Briareus gives 336, 349, 161, and 152 km/s for the four cones, against Young's 317,
# 337, 170, and 146 km/s, so the inner/outer ratio is 2.2 against Young's 2.07.
#
# Young et al. also report the velocity sensitivity to a whole-target offset from chamber
# center: 1.3 km/s per µm vertically and 0.1 km/s per µm horizontally. Propagating the
# `positioning` error in `mode_uncertainty` to a velocity yields the same derivative. The
# loop below evaluates it along each axis.

for (axis, d) in (("vertical (z)", (0.0, 0.0, 1.0)), ("horizontal (x)", (1.0, 0.0, 0.0)),
                  ("horizontal (y)", (0.0, 1.0, 0.0)))
    u = velocity_uncertainty(scenario, quads; pointing = 0.0, positioning = d)
    @printf("target offset %-15s %.2f km/s per µm\n", axis, u.rms / 1000)
end

# The vertical sensitivity lies within 25% of Young's value, while the horizontal ones
# are six times larger. A horizontal offset shifts the inner and outer footprints so that
# their mode-1 contributions oppose each other, and the degree of cancellation depends on
# the hohlraum and pointing. On Young's N170827 setup, a whole-target offset gives 0.09
# and 1.30 km/s per µm in Briareus, against Young's 0.1 and 1.3. A capsule offset inside
# the hohlraum gives 0.10 and 1.07 km/s per µm, against Young's 0.1 and 1.1. Compute this
# derivative for each new platform before using it in a tolerance.

# ## The piston model
#
# Hurricane et al. (Phys. Plasmas 27, 062704, 2020) model mode 1 as two pistons with
# unequal areal density. In this model, the ratio of hot-spot velocity to implosion
# velocity, ``f = v_{HS}/v_{imp}``, also equals the shell ρR asymmetry. The model gives
# the residual kinetic energy and two yield factors:
#
# - the residual kinetic energy ``\mathrm{RKE} = c f^2\,\mathrm{KE}``, with
#   ``c \approx 0.66``;
# - the no-α yield factor ``(1-f^2)^a``, with ``a = 3.3``;
# - the α-heating factor ``\exp(-(a-1)\chi^{1.2} f^2)``, where ``\chi`` is the 1D
#   generalized Lawson parameter.
#
# Their Table I lists the allowed f and ``v_{HS}`` for a 5–20% yield loss at
# ``v_{imp} = 380`` km/s, "near ignition" (``\chi \approx 1``–2).
# [`mode1_tolerance`](@ref) inverts the yield loss, and at ``\chi = 2`` it reproduces
# the table.

println("ΔY/Y   f (Table I)   v_HS (Table I)")
for (loss, f, v) in ((0.05, 0.08, 30), (0.10, 0.11, 40), (0.15, 0.14, 50), (0.20, 0.16, 60))
    tol = mode1_tolerance(loss; vimp = 380, chi = 2.0)
    @printf("%.2f   %.3f (%.2f)   %4.1f km/s (%d)\n", loss, tol.f, f, tol.velocity, v)
end

# At ``\chi = 1.5``, the 5% row would allow f = 0.09 instead, so the table's ``\chi``
# is about 2. For a single velocity vector, [`implosion_metrics`](@ref) returns all of
# these factors together. The example below uses 75 km/s along z at ``\chi = 1``.

m = implosion_metrics([0.0, 0.0, 75.0]; vimp = 380, chi = 1.0)
@printf("75 km/s: f = %.3f, RKE/KE = %.3f, no-α yield ×%.3f, α ×%.3f, total ×%.3f\n",
        m.f, m.rke_fraction, m.yield_factor, m.alpha_factor, m.total)

# α heating also amplifies the measured velocity. Nora et al. (Phys. Plasmas 30, 092705,
# 2023) fit this amplification as [`burn_amplification`](@ref)(``Y_{amp}``), which is
# about 1.8 at ``Y_{amp} = 30``. Their Table IV divides the measured N210808 velocity by
# 1.75. Burn-on and burn-off simulations by Kritcher et al. give 1.27–1.39 for the
# 2022–23 shots, so treat the fit as an upper estimate.
#
# The hot-spot shape at stagnation also changes the amplification.
# [`shape_amplification`](@ref)(P2, θ) implements Nora's 3D table, which gives about
# 0.8–1.2 for ``|P_2| < 0.4``. To compare a computed velocity with an nToF measurement,
# pass the product of the two factors to `hotspot_velocity` as `amplification`.

# ## A velocity budget for the errors
#
# [`velocity_uncertainty`](@ref) propagates `mode_uncertainty` to the hot-spot velocity.
# It returns the 3 × 3 velocity covariance, the rms velocity for each error source, and
# the yield factor expected over the errors. The example below uses NIF's 50 µm pointing
# error, 3% power imbalance, and 30 µm target positioning error.

ub = velocity_uncertainty(scenario, quads; pointing = 0.05, power = 0.03, positioning = 0.03,
                          vimp = 380, chi = 1.0)
@printf("velocity rms %.0f km/s (beams %.0f, positioning %.0f); per axis %s km/s\n", ub.rms,
        ub.rms_by.beam, ub.rms_by.positioning, join((@sprintf("%.0f", x) for x in ub.sigma), ", "))
@printf("expected yield factor: no α %.3f, with α (χ = 1) %.3f\n", ub.expected_yield, ub.expected_total)

# MacGowan et al. (HEDP 40, 100944, 2021) found that each error source contributes about
# 0.5% mode 1 (about 50 km/s), and that all sources combined contribute up to 100 km/s.
# The expected yield factor uses the approximation ``(1-f^2)^a \approx e^{-a f^2}``,
# whose Gaussian average has a closed form. A Monte Carlo sample of full evaluations
# checks this result below. The test suite runs the same check at a smaller
# ``v_{imp}``, where the yield factor is far from 1.

samples = sample_modes(scenario, quads; pointing = 0.05, power = 0.03, positioning = 0.03,
                       n = 200, lmax = 1, rng = MersenneTwister(1))
vmc = [hotspot_velocity(samples[:, k]) for k in axes(samples, 2)]
@printf("Monte Carlo: velocity rms %.0f km/s, mean yield factor %.3f (exact (1 − f²)^3.3: %.3f)\n",
        sqrt(sum(v -> sum(abs2, v), vmc) / length(vmc)),
        sum(v -> exp(-3.3 * sum(abs2, v) / 380^2), vmc) / length(vmc),
        sum(v -> yield_factor(norm(v) / 380), vmc) / length(vmc))

# ## Weighting the drive over the pulse
#
# The static rule weights mode 1 equally at all times. Young et al. instead convolved the
# mode-1 history with a Green's function ``G_1(t)``, in km/s per % per ns, computed for
# their platform: ``v = -\int G_1(t)\,100\,\vec p_1(t)\,dt``. Their ``G_1`` is negative in
# the foot and largest during the rise and peak. Because the paper gives ``G_1`` only as
# a figure, Briareus ships no default ``G_1``, and the digitized N170827 kernel serves as a
# benchmark fixture. The default kernel, [`flat_kernel`](@ref), applies a flat weight over
# a window and gives 100 km/s for a constant 1% mode 1.
#
# The test pulse consists of a picket, foot, and peak. Each inner quad carries 0.8 times the
# nominal quad power in the picket and 0.3 times afterward, while each outer quad carries
# 1.2 and then 1.7 times. In this hohlraum, equal quad powers drive the waist harder than
# the poles, and the cone power split at the peak brings P2 to about −1%.
# During the peak, at 7 ns, one inner quad loses a quarter of its power.

pulse_times = [0.0, 0.5, 1.5, 2.0, 5.0, 6.5, 9.0, 9.5]
pulse(picket, rest) = PulseShape(pulse_times, [1.5picket, 2.0picket, 2.0picket,
                                               0.6rest, 0.6rest, 8.0rest, 8.0rest, 4.0rest])
pulses = Dict(:inner23 => pulse(0.8, 0.3), :inner30 => pulse(0.8, 0.3),
              :outer44 => pulse(1.2, 1.7), :outer50 => pulse(1.2, 1.7))
lost = quads[3].name
beams_at(t) = [b.name == lost && t >= 7.0 ? remake(b; power = 0.75b.power) : b
               for b in with_pulses(quads, pulses, t)]
times = collect(0.25:0.25:9.25)
hist = drive_history(scenario.model, scenario.deposition, beams_at, times; ylm = true, lmax = 4)
p1 = [norm(mode1_vector(hist.ylm[:, k])) for k in eachindex(hist.time)]
P2 = hist.moments[3, :] ./ hist.moments[1, :]

fig = Figure(size = (680, 340))
ax = Axis(fig[1, 1], xlabel = "time (ns)", ylabel = "% of the mean flux",
          title = "Capsule flux modes through the pulse")
lines!(ax, hist.time, 100 .* P2; label = "P₂/P₀")
lines!(ax, hist.time, 100 .* p1; label = "mode 1 (ε₁)")
axislegend(ax; position = :lt)
fig

# With the flat kernel over the rise and peak (5–9.25 ns), the power loss at 7 ns
# contributes in proportion to the part of the window that it spans. A kernel that is
# negative in the foot, like Young's kernel, changes nothing here because the foot
# carries no mode 1. The kernel table below is invented for illustration and does not
# reproduce Young's ``G_1``.

v_flat = hotspot_velocity(hist; window = (5.0, 9.25))
young_like = ResponseKernel([0.0, 4.5, 4.5, 6.0, 9.25], [-3.0, -3.0, 5.0, 40.0, 20.0])
v_kernel = hotspot_velocity(hist; kernel = young_like)
v_peak = hotspot_velocity(evaluate(scenario, beams_at(8.0)))
@printf("static at 8 ns %.0f km/s; flat over 5–9.25 ns %.0f km/s; illustrative kernel %.0f km/s\n",
        norm(v_peak), norm(v_flat), norm(v_kernel))

# The same convolution applies to P2, given a kernel for the corresponding observable.
# [`swing_metrics`](@ref) returns the time-averaged P2 over a window and its swing, the
# difference between maximum and minimum. It also compares the picket average with the
# 7.5% limit from Milovich et al. (Phys. Plasmas 23, 032701, 2016), which is the
# early-time P2 that keeps margin loss below 10%.

sw = swing_metrics(hist; window = (5.0, 9.25), picket = (0.25, 2.0))
@printf("P2/P0 over the rise and peak: mean %+.2f%%, swing %.2f%%; picket mean %+.2f%% (within 7.5%%: %s)\n",
        100sw.mean, 100sw.swing, 100sw.picket_mean, sw.picket_ok)
whole = swing_metrics(hist)
@printf("over the whole pulse: mean %+.2f%%, swing %.2f%%, mean |P2 − mean| %.2f%%\n",
        100whole.mean, 100whole.swing, 100whole.deviation)

# The drive is nearly round at the peak, but the picket average lies outside Milovich's
# limit. Over the whole pulse, the time average hides a swing of about 9%.
#
# Without kernels, the `response` field is empty, because a flux P2 history alone does
# not determine a hot-spot shape in µm. Masse et al. (Phys. Plasmas 26, 2019) found that
# the hot-spot response changes sign before about 4.5 ns while the shell ρR response does
# not. The same flux history can therefore produce an oblate hot spot and a prolate ρR.
# Pass kernels for another platform as `kernels = (; hotspot = …, rhoR = …)`.
#
# [`displacement_kernel`](@ref) computes a kernel for the shell from the rocket model and
# has no parameter fitted to a measured shape. It includes the lateral motion of the shell
# elements, because the ablation pressure is normal to the perturbed surface. The kernel
# describes the shell in flight, so it does not reproduce the sign change of the hot-spot
# kernel. The mass of the capsule below is for 64 µm of diamond, and two later temperatures
# extend the history over the coast.

shell_mass = 4π / 3 * (0.9^3 - 0.836^3) * 3.5
kernel = displacement_kernel([hist.time; 10.0; 14.0], [hist.Tr; 150.0; 80.0];
                             radius = 0.9, mass = shell_mass)
shape = swing_metrics(hist; kernels = (; shell = kernel)).response.shell
weights = (kernel.g[1:end-1] .+ kernel.g[2:end]) ./ 2 .* diff(kernel.t)
early = sum(weights[kernel.t[2:end] .<= 3.0])
@printf("a constant 1%% P2 of the flux: %.1f µm; this history: %+.1f µm; weight before 3 ns: %.0f%%\n",
        sum(weights), shape, 100early / sum(weights))

# A constant pole-hot P2 of 1% produces an oblate shell with a P2 of several micrometers. The
# picket of this example is hot, so about 40% of the weight is before 3 ns, and the waist-hot
# picket causes much of the prolate result. For the first shock of a plastic capsule, the
# kernel agrees with the simulated shell P2 of 6.3 µm in Pak et al. (OSTI 1378553) within
# about 1 µm. The stagnation reverses the effect of the picket on the hot spot, which the
# kernel does not include. Use the kernel for differences between similar implosions.

# ## Inferring the errors from a measured velocity
#
# [`infer_velocity_errors`](@ref) applies [`infer_errors`](@ref) to a measured velocity
# in km/s. Its default measurement error is the NIF nToF uncertainty from
# [`ntof_covariance`](@ref): ±14 km/s in magnitude, 13° in θ, and 29° in φ. The function
# also fits a capsule-thickness mode 1 as a nuisance error. This thickness mode moves the
# hot spot toward the thicker side at about 110 km/s per percent (Casey et al. 2021),
# with the opposite sign to a flux mode 1. In the synthetic shot below, the target sits
# 40 µm low and the shell is 0.3% thicker toward +x.

shifted = [remake(b; aim = b.aim + [0.0, 0.0, 0.04]) for b in quads]
v_meas = hotspot_velocity(evaluate(scenario, shifted)) + 100 * 110 * [0.003, 0.0, 0.0]
r = infer_velocity_errors(scenario, quads, v_meas; pointing = 0.05, power = 0.03,
                          positioning = 0.03, thickness = 0.003)
@printf("measured v = (%.0f, %.0f, %.0f) km/s; χ²_ν of the nominal %.1f, against the prior spread %.2f\n",
        v_meas..., r.velocity.chi2, r.velocity.chi2_prior)
@printf("inferred: thickness (%+.2f, %+.2f, %+.2f)%%, target offset z %+.0f µm\n",
        (100 .* r.thickness)..., 1000r.positioning[3])
for s in r.sources[1:3]
    @printf("  %-22s explains %5.1f%%\n", s.source, 100s.fraction)
end

# A ``χ^2_ν`` of 4.5 shows that the nominal design does not account for the measured
# velocity. Compared with the spread that the priors allow, 0.38, the shot is
# unremarkable. The inverse then distributes the residual among the error sources
# according to their prior sizes. A three-component velocity cannot separate a thicker
# shell from a brighter opposite side. In this case, the inverse assigns about half the
# true thickness to x, a spurious thickness to z in place of the offset, and only 4 µm of
# the 40 µm offset.
#
# Even when the beam errors are known to be small (zero prior), the offset and the
# thickness remain hard to separate along z. Capsule metrology must supply the
# separation through a tighter `thickness` prior. The loop below sets the pointing prior
# to zero and compares two thickness priors.

for σt in (0.003, 0.0005)
    rk = infer_velocity_errors(scenario, quads, v_meas; pointing = 0.0, positioning = 0.05, thickness = σt)
    @printf("beams known, thickness prior %.2f%%: thickness (%+.2f, %+.2f, %+.2f)%%, offset z %+.0f µm\n",
            100σt, (100 .* rk.thickness)..., 1000rk.positioning[3])
end

# A tight prior centered on zero recovers 30 of the 40 µm offset, but it also suppresses
# the real 0.3% thickness along x, which then remains in the residual. Because the prior
# is centered on zero, a measured thickness mode belongs in the nominal model. Subtract
# its velocity, `100 * 110 * t`, from the measurement before running the inverse.

# ## A velocity penalty for objectives
#
# [`VelocityPenalty`](@ref) adds ``w\,|v|^2/s^2`` to an objective. The penalty weights
# mode 1 through its hot-spot velocity, independently of the weights on the other modes.
# When `uncertainty` is set, it also adds the expected ``|\delta v|^2`` from the errors
# that `uncertainty` lists. The penalty is generic in the number type, so
# `optimize_pointing` can differentiate it. The objective below combines it with P2 and
# P4 asymmetry terms.

penalty = VelocityPenalty(; scale = 20.0, uncertainty = (; pointing = 0.05, power = 0.03))
symmetry = asymmetry_objective(; modes = (2 => 1.0, 4 => 1.0))
objective(ev) = symmetry(ev) + penalty(ev)
ev = evaluate(scenario, quads)
@printf("objective %.4f = modes %.2e + velocity %.4f (rms %.0f km/s over 20 km/s, squared)\n",
        objective(ev), symmetry(ev), penalty(ev), sqrt(penalty(ev)) * 20)

# ## What this checks
#
# - A 0.44% dipole drive gives 44 km/s, between Young et al.'s 37.6 km/s (3D HYDRA) and
#   44.7 km/s (view factors and Green's function) for N170601. A 0.7% dipole gives
#   70 km/s, against Kritcher et al.'s 70–75 km/s burn-off value for N230729. The
#   computed hot-spot direction points away from the bright side to 1e-6. The linear rule
#   over-predicts Spears et al.'s saturated 120 km/s at 2% with 200 km/s, as expected
#   outside its linear range (test suite).
# - [`mode1_tolerance`](@ref) at ``\chi = 2`` reproduces Hurricane et al.'s Table I. It
#   matches f to two digits and ``v_{HS}`` within the table's 10 km/s rounding
#   (29.4/42.0/52.2/61.1 against 30/40/50/60). Casey et al.'s ``a = 6 - 1.5\ln T`` gives
#   Hurricane's 3.3 at 6 keV (test suite).
# - On this hohlraum, the inner/outer velocity ratio for one unpowered quad is 1.2–1.5,
#   and the horizontal target-offset sensitivity is about 0.6 km/s/µm, against Young's
#   ~2 and 0.1 for N170827. On Young's static N170827 setup with the digitized pulses and
#   Green's function, Briareus reproduces Young's Fig. 10a mode-1 histories to
#   0.05–0.21% rms. It also matches the unpowered-quad velocities within 6% (ratio 2.2
#   against 2.07). The four offset sensitivities are 0.09 and 1.30 km/s/µm for the
#   target and 0.10 and 1.07 km/s/µm for the capsule, against 0.1/1.3 and 0.1/1.1 (test
#   suite).
# - Kernel integrals are exact for tabulated kernels, compared with hand integration of a
#   step kernel on time steps that miss its breakpoints. For a function kernel, they
#   match a 2×10⁵-point midpoint rule. A constant drive history reproduces the static
#   velocity to 1e-6, and swing metrics match dense sampling to 1e-6 (test suite).
# - The velocity covariance matches a Monte Carlo sample of full evaluations to 8%. The
#   closed-form expected yield factor matches the Monte Carlo mean to 3%, or to 5% with
#   α heating, at a ``v_{imp}`` where the factor is far from 1 (test suite).
# - The velocity inverse recovers a 20 µm vertical target offset from a full-evaluation
#   velocity to 5%, and the thickness in a thickness-only shot to 1%. The penalty's
#   dual-number gradient matches central differences to 1e-5, and its uncertainty term
#   equals the propagated variance to 1e-8 (test suite).
