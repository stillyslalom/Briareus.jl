# # Retuning a drive to a reference shot
#
# A successful shot serves as the reference for the next shot, but the next shot may not
# repeat it exactly. Some quad amplifiers may no longer reach their earlier power, a beam
# may be reserved for another purpose, or the target may change. The design problem is
# then to set the beam powers at every time in the pulse so that the capsule receives the
# same drive as in the reference shot. The retuned drive must match the reference in both
# level and low-mode shape throughout the pulse.
#
# This tutorial builds a reference shot from a total laser power history and a
# cone-fraction history, the form in which NIF pulses are specified. It then caps the peak
# power of six quads below their reference delivery and retunes the power histories of all
# 48 quads. The retuned histories match the reference capsule drive in every mode through
# ``l = 4`` while each quad stays within its power limit. The tutorial introduces
# [`cone_fraction_pulses`](@ref), pulse tables ([`write_pulse_table`](@ref) and
# [`read_pulse_table`](@ref)), drive histories that store their albedos, and
# [`retune_drive`](@ref).

using Briareus
using CairoMakie
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The reference shot
#
# The target is the NIF-like hohlraum used in other tutorials. It measures 10.1 × 5.75 mm,
# with 3.1 mm entrance holes and a capsule with a 0.9 mm radius. Its gold wall loses energy
# into the Marshak wave through [`WallLossAlbedo`](@ref), so the wall albedo rises during
# the pulse. A coarse mesh keeps the tutorial short, and the 48 quads use the pointing from
# [Designing a hohlraum pointing](@ref).

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                  wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8),
                  h = 0.45, capsule_h = 0.12)
pointing = Dict(:outer50 => (0.0, 5.01), :outer44 => (0.0, 5.20),
                :inner30 => (0.60, 3.63), :inner23 => (1.09, 3.09))
function aimed(b)
    r, z = pointing[b.group]
    φ = port_angles(b)[2]
    return remake(b; aim = (-r * cosd(φ), -r * sind(φ), sign(b.port[3]) * z))
end
quads = aimed.(nif_quads())

# The reference pulse specifies a total power history with a picket, foot, second step,
# and 420 TW peak. Its cone fraction, the inner-cone share of the total power, falls from
# 0.35 in the foot to 0.25 at the peak. [`cone_fraction_pulses`](@ref) converts these two
# histories into the power per quad for each cone. [`write_pulse_table`](@ref) then writes
# the pulses as CSV, the usual format for requested or measured reference-shot powers. The
# output below shows the start of the table.

tt = [0.0, 0.3, 1.0, 1.4, 4.5, 5.0, 6.0, 7.5, 9.5, 10.0]
total = [0.0, 60.0, 60.0, 15.0, 15.0, 50.0, 50.0, 420.0, 420.0, 0.0]
fraction = [0.35, 0.35, 0.35, 0.35, 0.33, 0.30, 0.30, 0.25, 0.25, 0.25]
reference_pulses = cone_fraction_pulses(quads, tt, total, fraction)
pulse_file = write_pulse_table(joinpath(mktempdir(), "reference.csv"), reference_pulses)
print(read(pulse_file, String)[1:300], "…\n")

# The reference drive is a [`drive_history`](@ref) of the shot, which solves the radiosity
# at each time with the wall albedos at that time. With `ylm = true`, the history stores
# the real spherical-harmonic coefficients of the capsule flux. With `keep_albedo = true`,
# it also stores the converged albedos at each step. The coefficients define the target
# drive, and the albedos define the state about which the retune linearizes. The output
# below gives the capsule radiation temperature at the peak and the wall albedo range.

model = RadiationModel(target; closed = true)
op = DepositionOperator(target, quads)
times = 0.4:0.4:9.6
reference = drive_history(model, op, τ -> with_pulses(quads, reference_pulses, τ), times;
                          lmax = 4, ylm = true, keep_albedo = true)
@printf("capsule Tᵣ at the peak: %.0f eV; wall albedo from %.2f to %.2f\n", maximum(reference.Tr),
        extrema(reference.wall_albedo)...)

# ## Six quads short of their peak power
#
# The six upper-hemisphere quads in cluster 3, Q31T to Q36T, can now deliver at most 80%
# of their cone's peak power per quad in the reference. Through the picket, foot, and
# second step, the reference pulses stay far below this ceiling, so these quads deliver
# the reference pulses unchanged. At the peak, the ceiling clips their power.
#
# With the same requested pulses on every quad, the capsule loses some drive at the peak
# and acquires a mode-1 asymmetry there. This asymmetry is a flux difference between the
# capsule side facing the capped ports and the opposite side. The output below gives the
# mode-1 amplitude ε₁ averaged over the peak from 7.6 to 9.4 ns, its maximum over the
# pulse, and the peak-averaged change in capsule Tᵣ.

capped = Set("Q3$(i)T" for i in 1:6)
ceiling(k) = 0.8 * maximum(reference_pulses[first(b.group for b in quads if b.quad == String(k))].p)
delivered(τ) = [b.quad in capped ? remake(b; power = min(b.power, ceiling(b.quad))) : b
                for b in with_pulses(quads, reference_pulses, τ)]
short = drive_history(model, op, delivered, reference.time; lmax = 4, ylm = true)
ε(h, l) = [100 * mode_amplitude(h.ylm[:, k], l) for k in eachindex(h.time)]
peak(h, x) = (k = findall(t -> 7.6 <= t <= 9.4, h.time); sum(x[k]) / length(k))
@printf("capped: ε₁ %.2f%% at the peak (%.2f%% at most), Tᵣ %+.1f eV\n",
        peak(short, ε(short, 1)), maximum(ε(short, 1)), peak(short, short.Tr .- reference.Tr))

# ## Retuning the quads
#
# With the albedos fixed, the capsule flux at any time is linear in the beam powers, and
# the reference history supplies the albedos. At each reference time,
# [`retune_drive`](@ref) therefore computes the quad powers that restore the reference
# capsule-flux shape ``c_{lm}/c_{00}`` for ``l = 1``–``4`` at the reference level
# ``c_{00}``. [`CapsuleModes`](@ref) defines this quantity. The computation is a
# least-squares problem in which each quad power lies between zero and its limit. Here the
# limit is 1.3 times the cone's reference power per quad at that time, and the six capped
# quads also cannot exceed their ceiling.
#
# With [`FaceFlux`](@ref), the same retune holds the x-ray flux on a flat face, such as the
# package face in a halfraum. With [`FoilIrradiance`](@ref), it holds the laser irradiance
# on a backlighter foil. For each quantity, `retune_drive` either matches the reference
# distribution or, with `target = :uniform` and a `level`, makes the drive as uniform as
# the powers allow at a prescribed mean. The output below gives the largest shape residual
# over the reference times and the largest departure of the predicted drive level from the
# reference level.

nominal(k, τ) = reference_pulses[first(b.group for b in quads if Symbol(b.quad) == k)](τ)
limit(k, τ) = (0.0, (String(k) in capped ? min(1.3 * nominal(k, τ), ceiling(k)) : 1.3 * nominal(k, τ)) + 1e-9)
retuned = retune_drive(CapsuleModes(model), op, quads, reference; by = :quad, limits = limit)
@printf("linear prediction: shape matched to %.1e, drive to %.1e (worst time)\n",
        maximum(retuned.residual), maximum(abs.(retuned.drive .- 1)))

# The prediction holds the albedos at their reference values. A drive history of the new
# pulses, in which the albedos respond to the new drive, checks this prediction. The
# output below gives the largest difference between the predicted and computed
# ``c_{lm}/c_{00}``.

tuned = drive_history(model, op, τ -> with_pulses(quads, retuned.pulses, τ; by = :quad),
                      reference.time; lmax = 4, ylm = true)
@printf("history against the prediction: c_lm/c₀₀ within %.1e\n",
        maximum(abs.(retuned.shape .- tuned.ylm[1:25, :] ./ tuned.ylm[1:1, :])))

# The two results agree to better than 1e-4 because the retuned drive stays close enough
# to the reference drive that the wall albedos barely change. The table below compares the
# reference, capped, and retuned shots. Retuning removes the mode-1 asymmetry at every time
# step and restores the drive lost to the power ceiling.

println("               ε₁ peak   ε₁ max   ε₂ peak   ε₄ peak   ΔTᵣ peak")
for (label, h) in (("reference", reference), ("capped", short), ("retuned", tuned))
    @printf("  %-12s  %.3f%%   %.3f%%   %.3f%%   %.3f%%   %+.2f eV\n", label, peak(h, ε(h, 1)),
            maximum(ε(h, 1)), peak(h, ε(h, 2)), peak(h, ε(h, 4)), peak(h, h.Tr .- reference.Tr))
end
@assert maximum(ε(tuned, 1)) < maximum(ε(short, 1)) / 10

# The unconstrained retune relies heavily on the power limits to reach this result. At the
# peak, half of the quads run at their limit, which is 1.3 times their reference power or
# the ceiling for a capped quad, and a few quads are almost off. Many other power sets also
# restore the drive. Given `nominal` powers, here the reference powers, and a weight
# `stay`, `retune_drive` selects the set closest to the nominal powers and trades a small
# part of the match for smaller departures. The table below lists ε₁ and the quad powers
# at 8.8 ns for several weights.

k_peak = findfirst(≈(8.8), reference.time)
println("  stay      ε₁ peak   ε₁ max   powers / reference at 8.8 ns   at the limit")
rows = Any[("unconstrained", 0.0, retuned, tuned)]
for stay in (1e-5, 1e-4, 1e-3)
    r = retune_drive(CapsuleModes(model), op, quads, reference; by = :quad, limits = limit, nominal, stay)
    h = drive_history(model, op, τ -> with_pulses(quads, r.pulses, τ; by = :quad),
                      reference.time; lmax = 4, ylm = true)
    push!(rows, (@sprintf("%.0e", stay), stay, r, h))
end
for (label, stay, r, h) in rows
    ratio = [r.power[g, k_peak] / nominal(key, r.time[k_peak]) for (g, key) in enumerate(r.keys)]
    @printf("  %-12s  %.3f%%   %.3f%%   %.2f–%.2f                      %d of %d\n", label,
            peak(h, ε(h, 1)), maximum(ε(h, 1)), extrema(ratio)...,
            count(g -> r.power[g, k_peak] >= limit(r.keys[g], r.time[k_peak])[2] - 1e-6, eachindex(r.keys)),
            length(ratio))
end

# A small `stay` keeps most of the correction, with the six capped quads at their ceiling
# and almost no other quad at its limit. Larger weights allow more mode-1 asymmetry in
# exchange for smaller power departures. At the largest weight, `stay = 1e-3`, the other
# quad powers remain within about 15% of the reference.
#
# The figure below shows the design with `stay = 1e-4`. The left panel plots the power of
# each cluster-3 quad divided by its reference power. Solid lines show the six capped
# quads, and dashed lines in the same colors show the six quads below them in the lower
# hemisphere. Dotted lines mark the ratios 0.8, 1.0, and 1.3, which correspond to the
# ceiling at the peak, the reference power, and the upper power limit. The right panel
# compares ε₁ through the pulse for the capped shot, the unconstrained retune, and the
# retune with `stay = 1e-4`.

r_stay = rows[3][3]
fig = Figure(size = (820, 420))
ax1 = Axis(fig[1, 1], xlabel = "time (ns)", ylabel = "power / reference power",
           title = "Cluster 3 quads, stay = 1e-4")
ax2 = Axis(fig[1, 2], xlabel = "time (ns)", ylabel = "ε₁ (%)", title = "Mode 1 of the capsule drive")
cluster3 = sort(filter(g -> startswith(String(r_stay.keys[g]), "Q3"), eachindex(r_stay.keys));
                by = g -> String(r_stay.keys[g]))
for g in cluster3
    key = String(r_stay.keys[g])
    lines!(ax1, r_stay.time, r_stay.power[g, :] ./ nominal.(Symbol(key), r_stay.time); label = key,
           color = Makie.to_colormap(:tab10)[parse(Int, key[3])],
           linestyle = key in capped ? :solid : :dash)
end
hlines!(ax1, [0.8, 1.0, 1.3]; color = :gray50, linestyle = :dot, linewidth = 1.5)
for (label, h, c) in (("capped", short, :firebrick), ("retuned", tuned, :seagreen),
                      ("retuned, stay = 1e-4", rows[3][4], :steelblue))
    lines!(ax2, h.time, ε(h, 1); label, color = c)
end
Legend(fig[2, 2], ax2; orientation = :vertical, framevisible = false, labelsize = 12, tellheight = false, valign = :top)
Legend(fig[2, 1], ax1; orientation = :horizontal, nbanks = 3, framevisible = false, labelsize = 11)
fig

# ## What this checks
#
# - The per-time linear model matches the drive history. The history of the retuned
#   pulses, in which the albedos respond to the drive, reproduces the predicted shape to
#   better than 1e-4. The test suite checks the same 1e-4 bound on a separate mesh.
# - Each quad stays within its limits, and the drive level remains within 0.1% of the
#   reference level at every time, as the test suite verifies. The mode-1 asymmetry from
#   the capped quads falls by more than an order of magnitude, which the tutorial asserts.
# - Weighting the departure from the reference powers trades the match monotonically for
#   smaller departures. In the test suite, a larger `stay` gives a smaller departure and a
#   larger residual.
# - The test suite (`test/retune.jl`) covers a face and a foil with two beams related by a
#   half-turn rotation, one at 0.6 times the reference power of the other. The reference
#   target recovers the powers to 1e-7. The uniform target gives equal powers at the
#   requested level to 1e-10, and its RMS nonuniformity is lower than at power ratios of
#   0.9–1.1 at that level. The reported mean and RMS match values recomputed to 1e-12 from
#   the foil depositions and from the drive-history flux on the halfraum face elements.
