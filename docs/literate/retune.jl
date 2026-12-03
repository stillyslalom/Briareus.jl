# # Retuning a drive to a reference shot
#
# A shot that worked is the reference for the next one. The next one may not repeat it
# exactly: the amplifiers of some quads may no longer reach the power they gave before, a
# beam may be held back for another use, or the target may change. The question is then
# how to set the powers of the beams, at every moment of the pulse, so that the capsule
# receives the drive it received before: the same level and the same low-mode shape
# through time.
#
# This tutorial builds a reference shot from a total laser power and a cone fraction
# against time (the way NIF pulses are written), caps the peak power of six quads below
# what they delivered in the reference, and retunes the power histories of all 48 quads to
# match the capsule drive of the reference in every mode through ``l = 4``, within the
# power limit of each quad. It introduces [`cone_fraction_pulses`](@ref), pulse tables
# ([`write_pulse_table`](@ref), [`read_pulse_table`](@ref)), drive histories that keep
# their albedos, and [`retune_drive`](@ref).

using Briareus
using CairoMakie
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The reference shot
#
# The target is the NIF-like hohlraum of the other tutorials (10.1 × 5.75 mm, with 3.1 mm
# entrance holes and a 0.9 mm capsule). Its gold wall loses energy into the Marshak wave
# ([`WallLossAlbedo`](@ref), with an albedo that rises through the pulse), and the mesh is
# coarse to keep the tutorial quick. The 48 quads are pointed as in [Designing a hohlraum
# pointing](@ref).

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

# The reference pulse is a total power with a picket, foot, second step and 420 TW peak,
# and a cone fraction, the share of the inner cones, that falls from 0.35 in the foot to
# 0.25 at the peak. [`cone_fraction_pulses`](@ref) turns them into the power per quad of
# each cone; [`write_pulse_table`](@ref) writes them as CSV, the form in which the
# requested or measured powers of a reference shot come:

tt = [0.0, 0.3, 1.0, 1.4, 4.5, 5.0, 6.0, 7.5, 9.5, 10.0]
total = [0.0, 60.0, 60.0, 15.0, 15.0, 50.0, 50.0, 420.0, 420.0, 0.0]
fraction = [0.35, 0.35, 0.35, 0.35, 0.33, 0.30, 0.30, 0.25, 0.25, 0.25]
reference_pulses = cone_fraction_pulses(quads, tt, total, fraction)
pulse_file = write_pulse_table(joinpath(mktempdir(), "reference.csv"), reference_pulses)
print(read(pulse_file, String)[1:300], "…\n")

# The reference drive is a [`drive_history`](@ref) of the shot, which solves the radiosity
# at each time with the albedos the wall has then. With `ylm = true` it stores the real
# spherical harmonics of the capsule flux, and with `keep_albedo = true` the converged
# albedos of each step. Together these are the target drive and the state to linearize
# about.

model = RadiationModel(target; closed = true)
op = DepositionOperator(target, quads)
times = 0.4:0.4:9.6
reference = drive_history(model, op, τ -> with_pulses(quads, reference_pulses, τ), times;
                          lmax = 4, ylm = true, keep_albedo = true)
@printf("capsule Tᵣ at the peak: %.0f eV; wall albedo from %.2f to %.2f\n", maximum(reference.Tr),
        extrema(reference.wall_albedo)...)

# ## Six quads short of their peak power
#
# The six quads of cluster 3 in the upper hemisphere (Q31T to Q36T) can now deliver at most
# 80% of the peak power per quad of their cone in the reference. Through the picket, foot
# and second step they follow the reference pulses, which stay far below that ceiling; at
# the peak they are clipped to it. With the same requested pulses on every quad, the
# capsule loses some drive at the peak and gains a mode-1 asymmetry there, a flux
# difference between its sides toward and away from the capped ports:

capped = Set("Q3$(i)T" for i in 1:6)
ceiling(k) = 0.8 * maximum(reference_pulses[first(b.group for b in quads if b.quad == String(k))].p)
delivered(τ) = [b.quad in capped ? remake(b; power = min(b.power, ceiling(b.quad))) : b
                for b in with_pulses(quads, reference_pulses, τ)]
short = drive_history(model, op, delivered, reference.time; lmax = 4, ylm = true)
ε(h, l) = [100 * mode_amplitude(h.ylm[:, k], l) for k in eachindex(h.time)]
peak(h, x) = (k = findall(t -> 7.6 <= t <= 9.4, h.time); sum(x[k]) / length(k))
@printf("capped: ε₁ %.2f%% at the peak (%.2f%% at most), Tᵣ %+.1f eV
",
        peak(short, ε(short, 1)), maximum(ε(short, 1)), peak(short, short.Tr .- reference.Tr))

# ## Retuning the quads
#
# At any moment the capsule flux is linear in the powers of the beams once the albedos are
# fixed, and the reference history gives the albedos. So at each reference time
# [`retune_drive`](@ref) finds the power of each quad that brings the shape of the capsule
# flux, ``c_{lm}/c_{00}``, back to that of the reference for ``l = 1``–``4`` at the
# reference level ``c_{00}`` (the quantity [`CapsuleModes`](@ref)). That is a
# least-squares problem with the power of each quad between zero and its limit, here 1.3
# times the power per quad of its cone in the reference at that time, and for the six
# capped quads no more than their ceiling. The same retune
# constrains the x-ray flux of a flat face ([`FaceFlux`](@ref), such as the package face
# in a halfraum) or the laser irradiance of a backlighter foil ([`FoilIrradiance`](@ref)).
# It matches either the distribution of the reference or, with `target = :uniform` and a
# `level`, as uniform as the powers allow at a prescribed mean.

nominal(k, τ) = reference_pulses[first(b.group for b in quads if Symbol(b.quad) == k)](τ)
limit(k, τ) = (0.0, (String(k) in capped ? min(1.3 * nominal(k, τ), ceiling(k)) : 1.3 * nominal(k, τ)) + 1e-9)
retuned = retune_drive(CapsuleModes(model), op, quads, reference; by = :quad, limits = limit)
@printf("linear prediction: shape matched to %.1e, drive to %.1e (worst time)\n",
        maximum(retuned.residual), maximum(abs.(retuned.drive .- 1)))

# The prediction fixes the albedos at those of the reference; a drive history of the new
# pulses, where the albedos follow the new drive, is the check:

tuned = drive_history(model, op, τ -> with_pulses(quads, retuned.pulses, τ; by = :quad),
                      reference.time; lmax = 4, ylm = true)
@printf("history against the prediction: c_lm/c₀₀ within %.1e\n",
        maximum(abs.(retuned.shape .- tuned.ylm[1:25, :] ./ tuned.ylm[1:1, :])))

# The two agree to better than 1e-4: the drive stays close enough to that of the
# reference that the wall albedos do not move. The retune takes the mode 1 out at every time
# and gives back the drive the ceiling took:

println("               ε₁ peak   ε₁ max   ε₂ peak   ε₄ peak   ΔTᵣ peak")
for (label, h) in (("reference", reference), ("capped", short), ("retuned", tuned))
    @printf("  %-12s  %.3f%%   %.3f%%   %.3f%%   %.3f%%   %+.2f eV\n", label, peak(h, ε(h, 1)),
            maximum(ε(h, 1)), peak(h, ε(h, 2)), peak(h, ε(h, 4)), peak(h, h.Tr .- reference.Tr))
end
@assert maximum(ε(tuned, 1)) < maximum(ε(short, 1)) / 10

# But it gets there by using the limits: at the peak half of the quads run at their limit,
# 1.3 times their reference power or the ceiling of a capped quad, and a few almost off. Many power sets restore the drive; with
# `nominal` (the powers of the reference) and a weight `stay`, the retune selects the one
# closest to the reference, trading a little of the match for smaller departures:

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
# and hardly any other quad at its limit. Larger ones give back mode 1 for powers of the
# other quads within about 15% of those of the reference. The power histories of one
# design are plotted below as the power of each quad over its reference power, for the
# quads of cluster 3: the six capped ones (solid) and the six below them in the other
# hemisphere (dashed, same color).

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
# - The per-time linear model is that of the drive history: the history of the retuned
#   pulses, with albedos that follow the drive, reproduces the predicted shape to better
#   than 1e-4 (the test suite checks 1e-4 on a separate mesh).
# - Each quad stays within its limits and the drive level within 0.1% of the reference
#   level at every time (test suite), and the mode 1 of the capped quads falls by more
#   than an order of magnitude (asserted).
# - Weighting the departure from the reference powers trades the match for smaller
#   departures monotonically; in the test suite a larger `stay` gives a smaller departure
#   and a larger residual.
# - A face and a foil (test suite, `test/retune.jl`) are tested with two beams symmetric
#   by a half turn, one at 0.6 of the power of the other in the reference. The reference
#   target recovers the powers to 1e-7. The uniform target gives equal powers at the
#   requested level (1e-10), with the RMS below its value at power ratios of 0.9–1.1 on
#   that level. The reported mean and RMS equal those recomputed from the depositions
#   (foil) and from the flux of the drive history on the face elements (halfraum face) to
#   1e-12.
