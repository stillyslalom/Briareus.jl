# # Backlighter placement sweep
#
# An x-ray radiograph requires a backlighter, which is a foil heated by a few laser beams.
# The foil sits behind the object on the diagnostic line of sight, and its x rays pass
# through the object to the detector. Choosing the foil position involves a trade-off.
# Close to the object, the foil subtends a wide cone, so its x-ray bundle can clip
# hardware near the line of sight. The heating beams also pass closer to that hardware.
# Far from the object, the foil emission spreads over a larger solid angle before it
# reaches the object.
#
# This tutorial designs the pointing for an OMEGA-style backlighter in foil coordinates.
# It then moves the foil and its beams together along the line of sight and checks beam
# clearance, line-of-sight obstruction, and the power captured by the foil at every
# step. The tutorial introduces frames ([`Frame`](@ref), [`foil_frame`](@ref)),
# pointing parameterized in a frame ([`FramePointing`](@ref)), and placement sweeps
# ([`placement_sweep`](@ref)).
#
# The target is a mock-up with generic dimensions, not a fielded design. It consists of a
# 2 mm square gold foil and, as the object, a plastic sphere with a 0.43 mm radius at
# target chamber center (TCC). An aperture plate sits between them. This plate is a gold
# washer whose bore limits the detector's view around the foil.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)

# ## The foil and its frame
#
# The line of sight runs from TCC toward the detector at polar angle 90° and azimuth 0°,
# in the coordinate frame that [`omega_ports`](@ref) uses. [`backlighter_foil`](@ref)
# places the foil on the far side of TCC at a standoff ``D``, facing the detector.
# [`foil_frame`](@ref) expresses the same placement as a frame. The frame origin lies at
# the foil center, its ``x`` and ``y`` axes run along the foil edges, and its ``z`` axis
# points along the front normal toward the detector. Local coordinates ``(u, v, 0)``
# therefore describe points on the foil face.

los = (90.0, 0.0)
D0 = 8.0                       # standoff of the design (mm)
foil_edge = 2.0
F = foil_frame(los; standoff = D0)
foil_part = backlighter_foil(los; standoff = D0, width = foil_edge, n = 8)
F

# The aperture plate sits 2.5 mm from TCC toward the foil, normal to the line of sight,
# with a 1.0 mm bore radius and a 1.2 mm outer radius. Its frame is the line-of-sight
# [`port_frame`](@ref), translated to that point. The plate mesh is built around the
# ``z`` axis, so this frame places the plate across the line of sight.

d = port_vector(los...)
X0, bore, outer = 2.5, 1.0, 1.2
P = port_frame(los...; origin = -X0 .* d)
washer = Component(:washer, transform(annulus_mesh(bore, outer, 0.0; nr = 2, nphi = 64), P.R, P.origin),
                   gold(); two_sided = true)
capsule = Component(:capsule, sphere_mesh(0.43; ntheta = 12, nphi = 24), ablator())
target = Target([foil_part, washer, capsule])

# ## Beams pointed in the foil frame
#
# The beams enter from the detector-side ports that lie 20° to 40° from the line of
# sight. These ports form three symmetric pairs at 25.0°, 33.2°, and 38.5°. Each beam
# delivers an illustrative 0.4 TW in an SG4 phase-plate spot ([`omega_spot`](@ref)). The
# initial aims lie on a ring with a 0.3 mm radius on the foil. The code defines them in
# the foil frame, and [`to_chamber`](@ref) maps them to chamber coordinates.

beams = [b for b in omega_beams(cones = :all, spot = omega_spot(:SG4), power = 0.4)
         if 20 < acosd(dot(b.port, d)) < 40]
ring(i) = (0.3 * cospi(2i / length(beams)), 0.3 * sinpi(2i / length(beams)), 0.0)
beams = [remake(b; aim = to_chamber(F, ring(i))) for (i, b) in enumerate(beams)]
[(b.name, round(acosd(dot(b.port, d)); digits = 1)) for b in beams]

# A [`FramePointing`](@ref) parameterizes each beam aim as a pair ``(u, v)`` in the foil
# frame. With `by = :beam`, each beam forms a group of one, so the pointing has twelve
# parameters. Each pair maps to chamber coordinates as ``R\,(u, v, 0) + o``, where ``R``
# and ``o`` are the frame rotation and origin. The parameters therefore keep their meaning
# wherever the foil moves.

pointing = FramePointing(beams, F; by = :beam, fields = (:u, :v))
scenario = Scenario(target, pointing)

# The objective measures the uniformity of the absorbed flux over the foil front as the
# squared rms nonuniformity. It adds the squared fraction of the delivered beam power that
# misses the foil front. The objective refers only to foil elements, never to chamber
# positions, so it remains valid at any placement.

function foil_objective(ev)
    t = ev.scenario.target
    front = [e for e in elements(t, :backlighter) if t.elem_side[e] == 1]
    absorbed = ev.deposition.element[front]
    area = t.elem_area[front]
    return rms_nonuniformity(absorbed ./ area, area)^2 +
           (1 - sum(absorbed) / ev.deposition.delivered)^2
end

result = optimize_pointing(scenario, foil_objective; iterations = 100)

# The optimizer spreads the spots across the foil face, and each aim stays within the
# default ±1 mm box around its starting point. The loop below lists the optimized aims in
# foil coordinates.

for (name, u, v) in zip(beams, result.x[1:2:end], result.x[2:2:end])
    @printf("%s  u = %+.3f mm  v = %+.3f mm\n", name.name, u, v)
end
designed = FramePointing(result.beams, F; by = :beam, fields = (:u, :v))

# ## Sweeping the standoff
#
# [`placement_sweep`](@ref) translates the foil along its frame's ``z`` axis, toward TCC
# for a positive shift. With `follow = true`, every beam moves with the foil. At each
# step, the sweep shifts the foil and the beam aims by the same vector, rebuilds the
# target, and runs the requested checks. The standoffs range from 4 to 9 mm.
#
# This sweep runs the [`clearance`](@ref) beam-clearance check against every part except
# the foil. It also runs the [`line_of_sight`](@ref) check through the sphere's disk and
# computes the fraction of each beam's power that the foil absorbs. The clearance check
# uses quick settings and omits the NIF clearance wings, which are engineering defaults
# for NIF.

standoffs = 4.0:0.5:9.0
checks = (; clearance_kw = (; targets = (:backlighter,), wings = (), nangles = 8, nspot = 31),
          los, los_kw = (; object = :capsule, radius = 0.43),
          capture = :backlighter, capture_kw = (; resolution = 0.6))
sweep = placement_sweep(target, designed, :backlighter, D0 .- standoffs; frame = F, axis = :z,
                        follow = true, checks...)

# Each row of the table corresponds to one shift ``D_0 - D``. The first columns hold the
# least worst-case clearance between any beam envelope and the hardware, together with the
# beam and part where it occurs. A negative clearance means that the envelope overlaps the
# hardware somewhere in the error set. The remaining columns count the failing and review
# pairs, report the line-of-sight result, and list the least captured fraction.

sweep

# The sweep reveals two limits. At 4 mm the line of sight is blocked, because the x-ray
# bundle from the foil corners widens past the aperture-plate bore. The beams set the
# tighter limit. A beam axis crosses the plate plane about ``(D - X_0) \tan\alpha`` from
# the line of sight, where ``\alpha`` is the angle between the beam port and the line of
# sight. The beam aim on the foil shifts this crossing point.
#
# A 25° beam aimed 0.71 mm off the foil center (`B31`) passes closest to the plate, and
# its worst-case envelope clears it only beyond about 8.8 mm. At the 8 mm design
# standoff, the envelope still overlaps the plate under the error set. Some light from the
# displaced envelope reaches the plate, so the check flags this beam and the plate as a
# review pair. The captured fraction stays constant from 7 to 9 mm, where the nominal
# beams miss the plate, because the foil and its beams move together. A constant capture
# does not clear a standoff, however: at 7 and 7.5 mm the worst-case envelope of B31 still
# fails the clearance check. At shorter standoffs, the plate intercepts part of the light.
#
# The figure below plots the least clearance against standoff in the left panel. The
# right panel shows the fraction of blocked line-of-sight rays and the least captured
# fraction.

fig = Figure(size = (800, 360))
ax1 = Axis(fig[1, 1], xlabel = "standoff D (mm)", ylabel = "least clearance (mm)",
           title = "Beams and the aperture plate")
clear = [r.min_clearance for r in sweep.rows]
hlines!(ax1, [0.0], color = :gray60, linestyle = :dash)
scatterlines!(ax1, collect(standoffs), clear, color = :black)
ax2 = Axis(fig[1, 2], xlabel = "standoff D (mm)", ylabel = "fraction",
           title = "Line of sight and capture")
scatterlines!(ax2, collect(standoffs), [r.blocked_fraction for r in sweep.rows],
              label = "rays blocked")
scatterlines!(ax2, collect(standoffs), [r.min_captured for r in sweep.rows],
              label = "least captured")
axislegend(ax2, position = :rc)
fig

# [`write_sweep_csv`](@ref) writes the rows to a CSV file for use in a spreadsheet. Given
# an `optimize` named tuple, `placement_sweep` also re-optimizes the pointing at each
# step, starting from the optimum found at the previous step. When the beams move rigidly
# with the foil, as in this tutorial, the design does not change, so this sweep omits the
# re-optimization.

# ## The line-of-sight threshold
#
# The sweep steps bracket the standoff at which the line of sight opens, and similar
# triangles give its exact value. The widest ray in the bundle starts at a foil corner,
# a distance ``w\sqrt{2}`` from the line of sight, where ``w`` is the foil half-width.
# On the same side of the line of sight, this ray passes through the rim of the object
# disk, a distance ``a`` from the line of sight.
# The aperture plate lies a fraction ``s = X_0/D`` of the way from the disk to the foil,
# and at the plate the ray lies ``(1 - s)\,a + s\,w\sqrt{2}`` from the axis. The ray
# reaches the bore rim, at radius ``\rho``, when the standoff equals
#
# ```math
# D^* = X_0\,\frac{w\sqrt{2} - a}{\rho - a}.
# ```

w, a = foil_edge / 2, 0.43
Dstar = X0 * (w * sqrt(2) - a) / (bore - a)
edge = placement_sweep(target, designed, :backlighter, D0 .- [Dstar + 1e-6, Dstar - 1e-6];
                       frame = F, axis = :z, follow = true, los, los_kw = checks.los_kw)
@printf("D* = %.6f mm: %s just outside, %s just inside\n", Dstar,
        edge.rows[1].los_clear ? "clear" : "blocked", edge.rows[2].los_clear ? "clear" : "blocked")

# The aims of the beams that move with the foil should shift by exactly the step
# displacement along the foil normal. The code below computes the largest deviation from
# that shift over the whole sweep.

shifts = [maximum(norm(b.aim - (c.aim + r.value * F.R[:, 3])) for (b, c) in zip(r.beams, result.beams))
          for r in sweep.rows]
@printf("largest aim error over the sweep: %.1e mm\n", maximum(shifts))

# ## What this checks
#
# - The line of sight opens at the similar-triangles standoff ``D^*``. The check through
#   the sphere's disk is clear a nanometer outside ``D^*`` and blocked a nanometer
#   inside, because the extreme ray in the bundle meets a vertex of the bore polygon.
#   That ray runs from a foil corner through the disk rim, and both the corner and the
#   rim point are sample points.
# - The aims of the beams that move with the foil equal the optimized aims plus the shift
#   along the foil normal exactly, at every step.
# - The captured fraction is the same to the five digits shown at every step where the
#   nominal beams miss the aperture plate, because the foil and its beams translate
#   together.
