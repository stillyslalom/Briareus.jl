# # Pointing and power errors
#
# Beam pointing differs from shot to shot. Each NIF beam lands with an rms error of about
# 50 µm from its aim point, and beam powers differ from their requested values by a few
# percent. These errors are independent from beam to beam, so they do not cancel the way
# the symmetric design does. Instead, they leave a random low-mode asymmetry in the drive.
# Its mode-1 part is a flux difference between opposite sides of the capsule, and it gives
# the hot spot a velocity of about 100 km/s per percent of mode-1 flux (MacGowan et al.,
# High Energy Density Physics 40, 100944, 2021).
#
# This tutorial computes the drive asymmetry that such errors leave in a NIF hohlraum and
# checks the linear estimate against a Monte Carlo sample of full evaluations. It then
# applies the estimate in two ways: to infer the errors behind a measured asymmetry, and
# to design a pointing that is less sensitive to them. The tutorial introduces
# [`mode_sensitivity`](@ref), [`mode_uncertainty`](@ref), [`sample_modes`](@ref),
# [`infer_errors`](@ref), and the `uncertainty` keyword for symmetry objectives.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
using Random
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The hohlraum
#
# The hohlraum and starting pointing come from the [Designing a hohlraum pointing](@ref)
# tutorial. The hohlraum is 10.1 × 5.75 mm with 3.1 mm entrance holes and a capsule with a
# 0.9 mm radius. It is driven by 48 quads at 8 TW with their phase-plate spots. The outer
# cones are aimed at points on the axis near the entrance-hole planes, and the inner cones
# are aimed across the hohlraum. The mesh is coarser than the default to keep the run time
# short.

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                  wall = gold(albedo = 0.85, conversion = 0.8), h = 0.45, capsule_h = 0.12)
p = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
example = Dict(:outer50 => (5.01, 0.0), :outer44 => (5.20, 0.0),
               :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
x0 = reduce(vcat, [[example[k]...] for k in p.keys])
quads = apply(p, x0)
scenario = Scenario(target, quads; observe = :capsule, viewfactor_kw = (; closed = true))
@printf("%d elements, %d quads\n", nelements(target), length(quads))

# ## How beam errors move the drive
#
# The incident flux on the capsule is expanded in real spherical harmonics with
# coefficients ``c_{lm}`` (see [Designing a hohlraum pointing](@ref)), and the ratios
# ``c_{lm}/c_{00}`` describe its shape. Each beam carries three errors. Two are
# displacements transverse to the beam along the axes of its elliptical spot, and the
# third is a fractional power error. A beam's deposition depends only on its errors, so
# [`mode_sensitivity`](@ref) computes the exact derivatives in one forward-mode pass per
# beam with three dual partials. The code below compares these sensitivities with central
# differences of full evaluations for four beams, one error each.

lmax = 4
sens = mode_sensitivity(scenario, quads; lmax)
shape(bs) = (c = flux_ylm(evaluate(scenario, bs); lmax); c ./ c[1])
worst = 0.0
for (bi, k) in ((3, 1), (17, 2), (30, 3), (44, 1))
    b = quads[bi]
    e1, e2 = spot_axes(b)
    move(δ) = k == 3 ? remake(b; power = b.power * (1 + δ)) :
              remake(b; aim = b.aim + δ * (k == 1 ? e1 : e2))
    h = 1e-4
    fd = (shape([j == bi ? move(h) : quads[j] for j in eachindex(quads)]) .-
          shape([j == bi ? move(-h) : quads[j] for j in eachindex(quads)])) ./ 2h
    global worst = max(worst, maximum(abs, fd .- sens.J[:, 3(bi-1)+k]) / maximum(abs, fd))
end
@printf("largest relative difference from central differences: %.1e\n", worst)

# Each column of the sensitivity matrix ``J`` holds the drive response to one error. For
# mode 1, the largest pointing columns belong to the inner quads, whose spots land near
# the waist on the wall across from their ports. The loop below averages the mode-1
# response magnitude over the quads in each cone, separately for pointing and power.

l1 = 2:4                                      # c_1,-1, c_10, c_11
per_beam(k) = [norm(sens.J[l1, 3(b-1)+k]) for b in eachindex(quads)]
for g in (:inner23, :inner30, :outer44, :outer50)
    idx = findall(b -> b.group === g, quads)
    @printf("%-8s |∂c₁/∂(pointing)| %.3f per mm, |∂c₁/∂(power)| %.3f per unit fraction\n", g,
            sum(per_beam(1)[idx] .+ per_beam(2)[idx]) / 2length(idx), sum(per_beam(3)[idx]) / length(idx))
end

# ## Asymmetry from random errors
#
# For independent errors with rms sizes ``\sigma_j``, the shape covariance is
# ``J\,\mathrm{diag}(\sigma_j^2)\,J^\mathsf{T}`` to first order.
# [`mode_uncertainty`](@ref) takes the rms pointing error as a displacement length, which
# corresponds to ``\sigma/\sqrt 2`` along each axis, together with the rms fractional
# power error. For each degree ``l``, it returns the rms of
# ``\sqrt{\sum_m (\delta c_{lm}/c_{00})^2}``, which is the share of the mode-``l`` budget
# that the errors consume. The code below evaluates this budget for NIF's 50 µm pointing
# specification and a 3% power imbalance, and it also separates the pointing and power
# contributions to mode 1.

errors = (; pointing = 0.05, power = 0.03)
u = mode_uncertainty(scenario, quads; errors..., lmax)
for l in 1:lmax
    @printf("l = %d: rms %.3f%% of the mean flux\n", l, 100 * u.rms_mode[l])
end
pointing_only = mode_uncertainty(scenario, quads; pointing = 0.05, power = 0.0, lmax)
@printf("mode 1 from pointing alone %.3f%%, from power alone %.3f%%\n", 100 * pointing_only.rms_mode[1],
        100 * mode_uncertainty(scenario, quads; pointing = 0.0, power = 0.03, lmax).rms_mode[1])

# The linear estimate holds while the errors remain small compared with the spot size. As
# an independent check, [`sample_modes`](@ref) runs a Monte Carlo sample of full
# evaluations, each with fresh random errors on every beam.

samples = sample_modes(scenario, quads; errors..., n = 300, lmax, rng = MersenneTwister(2026))
mc = [sqrt(sum(abs2, samples[l^2+1:(l+1)^2, :] .- u.c[l^2+1:(l+1)^2]) / size(samples, 2))
      for l in 1:lmax]
for l in 1:lmax
    @printf("l = %d: linear %.3f%%, Monte Carlo %.3f%% (ratio %.2f)\n", l, 100u.rms_mode[l],
            100mc[l], mc[l] / u.rms_mode[l])
end

# The two estimates agree within the sampling error of 300 shots, which is a few percent.
# The histogram below shows the mode-1 amplitude ``\epsilon_1`` over the samples, and the
# dashed line marks the linear rms amplitude. At 100 km/s per percent, this distribution
# is also a hot-spot velocity budget. The output after the figure converts its 90th
# percentile to a velocity.

ε1 = [sqrt(3 * sum(abs2, samples[2:4, k])) for k in axes(samples, 2)]   # mode_amplitude
fig = Figure(size = (640, 330))
ax = Axis(fig[1, 1], xlabel = "mode-1 amplitude ε₁ (%)", ylabel = "shots",
          title = "Mode 1 from 50 µm pointing and 3% power errors")
hist!(ax, 100 .* ε1; bins = 30, color = (:steelblue, 0.8))
vlines!(ax, [100 * sqrt(3) * u.rms_mode[1]]; color = :black, linestyle = :dash)
fig

#-

@printf("ε₁: median %.2f%%, 90th percentile %.2f%% (≈ %.0f km/s); linear rms √3 × %.3f%% = %.2f%%\n",
        100 * sort(ε1)[end÷2], 100 * sort(ε1)[9end÷10], 100 * 100 * sort(ε1)[9end÷10],
        100 * u.rms_mode[1], 100 * sqrt(3) * u.rms_mode[1])

# ## Correlated errors
#
# Some errors are shared among beams. All beams in a cone can be off in the same
# direction, all beams in a quad can carry the same power error, and a target displaced
# from chamber center moves every aim by the same vector relative to the target.
# `mode_uncertainty` accepts these sources as `group_pointing`, `group_power`, and
# `positioning`, where `positioning` is an rms length. The `groups` keyword defines the
# groups by a beam field such as `:quad` or by a function of the beam. The `rms_by` field
# in the result splits the budget by source.
#
# A shared displacement is transverse to the group's mean beam direction, so each group
# needs a well-defined mean direction. A cone in one hemisphere has one, but a whole cone
# over both hemispheres (`groups = :group`) does not. Beams at an angle to the mean
# direction also move along their axes, and their focus moves with the aim. The shared
# errors therefore propagate through a fourth per-beam sensitivity. The code below
# combines 50 µm of independent pointing error per beam, 20 µm of shared pointing per cone
# in each hemisphere, and 30 µm of target positioning, then checks the result against a
# 200-sample Monte Carlo.

cone(b) = (b.group, b.port[3] > 0)
shared = (; pointing = 0.05, group_pointing = 0.02, groups = cone, positioning = 0.03)
us = mode_uncertainty(scenario, quads; shared..., lmax)
for l in 1:lmax
    @printf("l = %d: total %.3f%% = beams %.3f, cones %.3f, positioning %.3f (in quadrature)\n", l,
            100us.rms_mode[l], 100us.rms_by.beam[l], 100us.rms_by.group[l], 100us.rms_by.positioning[l])
end
ss = sample_modes(scenario, quads; shared..., n = 200, lmax, rng = MersenneTwister(7))
@printf("Monte Carlo / linear, l = 1..4: %s\n",
        join((@sprintf("%.2f", sqrt(sum(abs2, ss[l^2+1:(l+1)^2, :] .- us.c[l^2+1:(l+1)^2]) / size(ss, 2)) /
                                us.rms_mode[l]) for l in 1:lmax), " "))

# A shared displacement adds coherently over the beams that it moves. As a result, 20 µm
# shared by each half-cone produces about 40% of the ``l = 1`` budget from 50 µm of
# independent displacement on every beam. The two halves of a cone move independently, so
# they also feed ``l = 2``. The target offset translates the whole drive pattern, which
# excites the odd modes (``l = 1, 3``) and leaves ``l = 2`` unchanged.

# ## Inferring errors from a measured mode
#
# After a shot, the inverse question arises: if the implosion showed a mode-1 asymmetry,
# which errors could have caused it? Trending measured low modes against beam and target
# data over many shots starts from this question for each shot, as in the NIF mode-1
# study by MacGowan et al. (2021). [`infer_errors`](@ref) computes a linear answer. Its
# inputs are the measured departure ``\Delta c``, defined as measured minus nominal
# ``c_{lm}/c_{00}``, the measurement error, and the same error priors as
# `mode_uncertainty`. From these inputs, it returns the most probable errors and their
# posterior spread.
#
# The synthetic measurement below displaces the target 30 µm along −x, so every aim moves
# 30 µm along +x relative to the target. A full evaluation provides the "measured"
# ``l = 1`` departure, with an assumed measurement error of 0.01 percentage points per
# component. The prior includes every error source from the previous section.

prior = shared
offset = [0.03, 0.0, 0.0]
moved = [remake(b; aim = b.aim + offset) for b in quads]
c_nom, c_meas = shape(quads), shape(moved)
Δc(l) = c_meas[l^2+1:(l+1)^2] .- c_nom[l^2+1:(l+1)^2]
inv1 = infer_errors(scenario, quads, (1 => Δc(1),); sigma = 1e-4, prior...)
pos(r) = join((@sprintf("%+.1f ± %.1f", 1000r.positioning[i], 1000r.sigma[end-3+i]) for i in 1:3), ", ")
@printf("measured l = 1: positioning (µm) %s; %.2f of 3 combinations resolved\n", pos(inv1), inv1.resolved)
for t in inv1.sources[1:4]
    @printf("  %-28s explains %5.1f%%\n", t.source, 100t.fraction)
end

# The inferred direction is correct, and positioning is the largest single source. It
# accounts for less than a quarter of the measurement, however, and its estimate falls
# well short of 30 µm. The three ``l = 1`` components cannot separate a target offset from
# the same mode-1 pattern produced by the 96 independent beam displacements and the shared
# cone displacements. The prior allows all of these sources, so the most probable
# explanation distributes the departure among them. Adding the ``l = 3`` components,
# which a translation also drives, separates the sources a little further.

inv13 = infer_errors(scenario, quads, (1 => Δc(1), 3 => Δc(3)); sigma = 1e-4, prior...)
@printf("measured l = 1, 3: positioning (µm) %s; %.2f of 10 resolved\n", pos(inv13), inv13.resolved)
for t in inv13.sources[1:3]
    @printf("  %-28s explains %5.1f%%\n", t.source, 100t.fraction)
end
ratios = sort(filter(isfinite, inv13.sigma ./ inv13.prior_sigma))   # power errors have no prior spread
@printf("posterior/prior rms: positioning %.2f %.2f %.2f; median over the %d errors with a prior spread %.3f\n",
        (inv13.sigma[end-2:end] ./ inv13.prior_sigma[end-2:end])..., length(ratios),
        ratios[(end + 1) ÷ 2])

# The three ``l = 1`` and seven ``l = 3`` components determine at most ten error
# combinations, so most errors keep their prior spread. The answer is only as specific as
# the prior. If the beams are known to have pointed accurately, for example from measured
# pointing errors, a prior that includes only positioning recovers the offset from the
# ``l = 1`` components.

inv_pos = infer_errors(scenario, quads, (1 => Δc(1),); sigma = 1e-4, pointing = 0.0,
                       positioning = 0.03)
@printf("positioning-only prior: positioning (µm) %s; residual %.4f%% of |Δc| %.4f%%\n",
        pos(inv_pos), 100norm(inv_pos.residual), 100norm(inv_pos.measured))

# The estimate is 29 ± 3 µm, against the true 30 µm. With the broad prior, the posterior
# rms for positioning along x falls only to 0.8 of its prior value. Among the 115 errors
# with a prior spread, the median error keeps 97% of it. The power errors have no prior
# spread here and stay fixed at zero. The measurement constrains any one error only weakly
# unless the prior holds the others small. For the broad-prior case, the `beams` field
# applies the inferred errors to the beams, and a full evaluation of these beams
# reproduces the measurement.

c_back = shape(inv13.beams)
rows13 = [mode_index(l, m) for (l, m) in inv13.components]
@printf("|Δc| %.4f%%, |prediction J x̂ − Δc| %.4f%%, full evaluation − prediction %.4f%%\n",
        100norm(inv13.measured), 100norm(inv13.residual),
        100norm(c_back[rows13] .- c_nom[rows13] .- inv13.predicted))

# ## Pointing and the error budget
#
# The share of each mode that the errors consume depends on where the spots are placed. A
# spot on a steep part of the drive response moves the shape more for the same
# displacement. To test this effect, the code below first tunes the cones to null
# ``l = 1``–``4`` at fixed drive, with keep-out penalties for the entrance holes and the
# capsule. The parameters are an aim and a power per cone, with aims bounded within
# 1.5 mm axially and 1 mm radially and powers within 40%. The code then compares the error
# budgets for the example and tuned designs.

p3 = GroupPointing(quads; fields = (:z, :r, :power))
s3 = Scenario(target, p3; observe = :capsule, viewfactor_kw = (; closed = true))
x3 = initial_parameters(p3)
a0 = mean_flux(evaluate(s3, x3))
lo, hi = bounds(p3, x3; z = 1.5, r = 1.0, power = 0.4)
keepout = (ApertureKeepOut(target), SphereKeepOut(target))
modes = (1 => 1.0, 2 => 1.0, 3 => 1.0, 4 => 1.0)
tuned = optimize_pointing(s3, symmetry_objective(; modes, odd = 0.0, drive = a0, keepout);
                          x0 = x3, lower = lo, upper = hi, iterations = 400)
function budget_row(label, x)
    ev = evaluate(s3, x)
    a = flux_moments(ev; lmax = 4)
    ur = mode_uncertainty(s3, ev.beams; errors..., lmax)
    @printf("  %-10s %+7.3f%%  %+7.3f%%          %s\n", label, 100a[3] / a[1], 100a[5] / a[1],
            join((@sprintf("%.3f%%", 100x) for x in ur.rms_mode), "  "))
    return ur.rms_mode
end
println("  design      P₂/P₀     P₄/P₀    rms from the errors: l = 1     2      3      4")
budget_row("example", x3)
tuned_budget = budget_row("tuned", tuned.x);
for (name, before, after) in zip(parameter_names(p3), x3, tuned.x)
    endswith(name, "power") && @printf("  %-14s %.2f → %.2f TW per quad\n", name, before, after)
end

# The tuned design is less sensitive to the errors. Its ``l = 1`` budget falls from 0.28%
# to 0.23%. The tuning also moves power from the inner cones, whose errors weigh most per
# beam (see above), to the outer cones. As the output lists, the inner quads drop to
# their lower bound of 4.8 TW and the outer quads rise to 10–11 TW. With the inner powers
# and several aims at their bounds, the tuning leaves ``P_2/P_0`` at −0.006% and
# ``P_4/P_0`` at +0.021%.
#
# With `uncertainty`, [`symmetry_objective`](@ref) instead minimizes the expected squared
# amplitude of each mode over the errors, which equals the nominal value plus the variance
# that the errors add. The nested dual numbers make each evaluation more expensive. The
# run below starts from the tuned design.

robust = optimize_pointing(s3, symmetry_objective(; modes, odd = 0.0, drive = a0, keepout,
                                                  uncertainty = errors);
                           x0 = tuned.x, lower = lo, upper = hi, iterations = 30)
robust_budget = budget_row("robust", robust.x)
@printf("largest change of a cone parameter: %.3f; of the l = 1 budget: %+.1f%%\n",
        maximum(abs, robust.x .- tuned.x), 100 * (robust_budget[1] / tuned_budget[1] - 1))

# The robust objective barely moves the tuned design. Within these bounds, further changes
# to the cone pointing hardly change the asymmetry that independent beam errors leave.
# These errors set a floor of about a quarter of a percent of mode 1 in this hohlraum, and
# only better pointing accuracy and power balance can lower it.

# ## What this checks
#
# - The per-beam sensitivities from dual numbers match central differences of full
#   evaluations, as shown above, and the test suite checks them to 1e-6.
# - The linear propagation of independent errors matches a Monte Carlo sample of full
#   evaluations within its sampling error in every mode. The propagation of the shared
#   cone and target-positioning errors matches as well. The test suite also checks that a
#   group of one beam reproduces the independent errors exactly and that a shared target
#   displacement matches central differences.
# - With a positioning-only prior, the inverse recovers a known 30 µm target offset from
#   the mode-1 departure in a full evaluation (29 ± 3 µm, shown above). With the broad
#   prior, a full evaluation of the inferred errors departs from their linear prediction
#   by 0.0003 percentage points. The test suite also recovers the shared displacement of a
#   cone in one hemisphere and checks the data-space posterior against the dense
#   error-space solve, ``(\Sigma_p^{-1} + J^\mathsf{T}\Sigma_m^{-1}J)^{-1}``, to 1e-8.
#   In addition, it confirms that full evaluations of the inferred beams depart from
#   ``J\hat x`` only at second order.
# - The robust objective adds exactly the propagated variance to the nominal value, as the
#   test suite checks, and its gradients through nested dual numbers match finite
#   differences.
