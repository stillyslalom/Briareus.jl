# # Designing a hohlraum pointing
#
# In an indirect-drive hohlraum, the beam pointing determines where each beam deposits its
# light on the wall, and the wall then drives the capsule. A pointing design sets the aim
# and power of every beam so that the x-ray flux on the capsule is as uniform as the
# ports allow. At the same time, every beam must clear the laser entrance holes and the end
# caps, and no part of the wall may be driven much harder than the rest. This tutorial
# designs such a pointing for a NIF-like hohlraum.
#
# The tutorial starts from an illustrative cone pointing and measures the drive that the
# cones and ports deliver to the capsule, first in the axisymmetric modes (``P_2``,
# ``P_4``) and then in the three-dimensional modes that the port symmetry allows. It then
# tunes the cones, balances the quad powers, re-points the quads within the end-cap
# clearance, and refines the design from quads to their individual beams. Finally, it
# judges the result against beam-to-beam pointing noise and against a tolerance in
# physical units. In the process, the tutorial introduces three-dimensional mode analysis
# with real spherical harmonics, the NIF port symmetry, scenarios on a subset of the beams,
# the influence matrix, optimization with automatic-differentiation gradients and
# constraints, beam-clearance checks and keep-outs, and a two-stage refinement from quads
# to beams.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## Modes on the capsule
#
# Expand the incident capsule flux in real spherical harmonics,
#
# ```math
# H(\theta, \phi) = \sum_{l, m} c_{lm}\, Y_{lm}(\theta, \phi),
# ```
#
# where ``Y_{lm}`` varies as ``\cos m\phi`` for ``m > 0`` and as ``\sin |m|\phi`` for
# ``m < 0``. The harmonic ``Y_{11}`` points along ``+x``, and ``Y_{1,-1}`` points along
# ``+y``. [`flux_ylm`](@ref) returns the coefficients in the order that
# [`mode_index`](@ref) defines. [`mode_amplitude`](@ref) computes the amplitude of mode
# ``l`` relative to the mean,
#
# ```math
# \epsilon_l = \frac{1}{c_{00}}\sqrt{(2l + 1)\sum_m c_{lm}^2}.
# ```
#
# For a field that is azimuthally symmetric about any axis, ``\epsilon_l`` equals the
# familiar Legendre ratio ``|a_l/a_0|``, which is ``|P_2/P_0|`` at ``l = 2``. For
# ``l = 1``, it is the fractional amplitude ``\epsilon`` of a flux
# ``1 + \epsilon\cos\gamma``, where ``\gamma`` is the angle from the asymmetry direction.
# A mode-1 asymmetry pushes the hot spot sideways at about 100 km/s per percent of
# ``\epsilon_1`` (MacGowan et al., High Energy Density Physics 40, 100944, 2021).
# [`hotspot_velocity`](@ref) applies this scaling.

# ## The hohlraum and a starting pointing
#
# The hohlraum is 10.1 mm long, with a 2.875 mm radius and 3.1 mm diameter laser entrance
# holes, and it surrounds a capsule with a 0.9 mm radius. The wall, end caps, entrance
# holes, and capsule are modeled with their exact cylindrical, planar, and spherical
# surfaces, as in the [Integrating sphere](@ref) tutorial. [`nif_quads`](@ref) returns the
# 48 quads at 8 TW each, with their measured phase-plate spots.
#
# In the starting pointing, the outer quads are aimed at points on the hohlraum axis near
# the entrance-hole planes, at ``z = \pm 5.01`` mm for the 50° cone and ``\pm 5.20`` mm
# for the 44.5° cone. The inner quads are aimed at ``z = \pm 3.63`` mm for the 30° cone
# and ``\pm 3.09`` mm for the 23.5° cone. Their aim points are displaced from the axis by
# 0.60 mm and 1.09 mm, respectively, on the side away from their ports, across the
# hohlraum. This pointing is an illustrative example and was not fielded on any shot.

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                  wall = gold(albedo = 0.85, conversion = 0.8))
pointing = Dict(:outer50 => (0.0, 5.01), :outer44 => (0.0, 5.20),
                :inner30 => (0.60, 3.63), :inner23 => (1.09, 3.09))
function aimed(b)
    r, z = pointing[b.group]
    φ = port_angles(b)[2]
    return remake(b; aim = (-r * cosd(φ), -r * sind(φ), sign(b.port[3]) * z))
end
quads = aimed.(nif_quads(power = 8.0))

# A [`Scenario`](@ref) holds everything that stays fixed while the beams are re-aimed and
# their powers adjusted. This includes the target, the deposition operator for these
# ports, the view factors, the linear response of the incident capsule flux to the power
# absorbed on each element, and the capsule mode weights. The scenario's parameterization,
# a [`GroupPointing`](@ref), gives each cone an axial aim `z`, a radial displacement `r`,
# and a power, which the cone's quads share in both hemispheres. The scenario requests
# dense double-precision view factors (`storage = Float64`), so that the symmetry checks
# below hold within round-off. The default hierarchical storage rounds each factor to
# single precision and groups the elements without regard to the port symmetry, so those
# checks would hold only to about nine digits.

cones = GroupPointing(quads; fields = (:z, :r, :power))
by_cone = Scenario(target, cones; observe = :capsule, viewfactor_kw = (; storage = Float64))
start = flux_ylm(evaluate(by_cone, quads); lmax = 4)
show_modes(label, c) = @printf("%-26s ε₁ %6.3f%%  ε₂ %6.3f%%  ε₃ %6.3f%%  ε₄ %6.3f%%  drive %.4f\n",
                               label, (100 * mode_amplitude(c, l) for l in 1:4)..., c[1] / start[1])
show_modes("starting pointing", start)

# The starting drive is far from round, with ``\epsilon_2`` at 14% and no other mode close
# to that size.

# ## Each cone's contribution
#
# A [`subset`](@ref) of the scenario contains only some of the beams. It reuses everything
# in the scenario except the deposition operator, which it restricts to the ports of
# those beams. Without a laser–plasma model, the capsule flux is linear in the beam
# powers, so the full scenario with the other beams at zero power gives the same
# coefficients. The influence matrix gives them as well. [`influence_matrix`](@ref)
# returns the harmonic coefficients that each quad produces by itself at 1 TW, so the
# coefficients for any power assignment ``P`` are ``M P``. For the 23.5° cone, the three
# routes agree within round-off.

M_start = influence_matrix(by_cone, quads; lmax = 4)
P_start = [b.power for b in quads]
members(g) = findall(b -> b.group === g, quads)
i23 = members(:inner23)
c_subset = flux_ylm(evaluate(subset(by_cone, i23), quads[i23]); lmax = 4)
c_zeroed = flux_ylm(evaluate(by_cone, [i in i23 ? b : remake(b; power = 0.0)
                                      for (i, b) in enumerate(quads)]); lmax = 4)
c_matrix = M_start[:, i23] * P_start[i23]
@printf("subset vs zero power %.1e   subset vs influence matrix %.1e\n",
        norm(c_subset - c_zeroed) / norm(c_subset), norm(c_subset - c_matrix) / norm(c_subset))

# Summing each cone's influence-matrix columns, weighted by the quad powers, gives the
# cone's share of the drive. It also gives the Legendre ratios
# ``a_l/a_0 = \sqrt{2l + 1}\,c_{l0}/c_{00}`` of the flux that the cone produces by itself.

legendre(c, l) = sqrt(2l + 1) * c[mode_index(l, 0)] / c[1]
cone_names = (:inner23, :inner30, :outer44, :outer50)
per_cone = Dict(g => M_start[:, members(g)] * P_start[members(g)] for g in cone_names)
println("cone      quads   share of the drive   P₂/P₀     P₄/P₀")
for g in cone_names
    c = per_cone[g]
    @printf("%-8s  %5d   %17.3f   %+7.3f   %+7.3f\n", g, length(members(g)), c[1] / start[1],
            legendre(c, 2), legendre(c, 4))
end

# The inner cones illuminate the wall around the waist, which is the part closest to the
# capsule. They drive the capsule with ``P_2/P_0`` between about −0.4 and −0.5, which
# makes it hot at the waist and cold at the poles. The outer quads are aimed through the
# axis at the entrance-hole planes, so they cross the hohlraum and land on the far wall.
# Seen from the capsule, their spots lie about 50° from the axis, close to the ``P_2``
# node at 54.7°, so they barely raise the pole flux. At equal powers, the inner third of
# the quads therefore sets the drive shape. As the calculation below shows, canceling
# ``P_2`` with power alone would require the inner quads at about 1 TW against 8 TW for
# the outer quads.

c20(g) = per_cone[g][mode_index(2, 0)] / 8.0          # per TW per quad in the cone
@printf("inner power for P₂ = 0 with the outer quads at 8 TW: %.2f TW\n",
        -8 * (c20(:outer44) + c20(:outer50)) / (c20(:inner23) + c20(:inner30)))

# ## Tuning the cones
#
# The cones control the axisymmetric modes. Changing a cone's aim moves its ring of spots
# along the wall, and changing its power reweights the ring. [`optimize_pointing`](@ref)
# minimizes an objective, a function of an [`Evaluation`](@ref), over the scenario
# parameters using gradients from forward-mode automatic differentiation. Here the
# scenario has 12 parameters, three per cone. [`symmetry_objective`](@ref) sums the
# squares of ``P_2/P_0`` and ``P_4/P_0``, a term for the drive's departure from the
# starting drive, and penalties for light clipped by the entrance holes and light striking
# the capsule. The bounds let each cone move its aim by up to 1.5 mm along the axis and
# 1 mm radially and change its power by up to 40%.
#
# The beams must also clear the hardware that they pass. [`HardwareKeepOut`](@ref)
# computes each beam's worst-case clearance from named parts, here the end caps, in the way
# that a shot review assesses it. The envelope is each beam's contour at 1% of peak,
# spread by the f-cone. The keep-out grows this envelope by 50 µm of pointing error and
# 25 µm of target positioning error, and it allows ±1 mm of focus error.
# [`clearance_floor`](@ref) turns the keep-out minimum, here 50 µm, into a lower bound on
# each beam's clearance.
#
# The optimizer enforces this bound as a constraint with an augmented Lagrangian, which
# the section on re-pointing within limits describes. A [`SphereKeepOut`](@ref), passed
# to the objective as `keepout`, adds a penalty when a beam comes close to the capsule.
# Every later stage starts from this design, so the run continues to convergence. A
# design stopped short of that point depends on rounding, and so would every result built
# on it.

x_start = initial_parameters(cones)
lower_c, upper_c = bounds(cones, x_start; z = 1.5, r = 1.0, power = 0.4)
cap_guard = HardwareKeepOut(target, (:cap_top, :cap_bottom); targets = (:wall, :capsule),
                            minimum = 0.05)
cone_tune = optimize_pointing(by_cone, symmetry_objective(; modes = (2 => 1.0, 4 => 1.0), odd = 0.0,
                                                          drive = mean_flux(evaluate(by_cone, x_start)),
                                                          keepout = SphereKeepOut(target));
                              x0 = x_start, lower = lower_c, upper = upper_c,
                              constraints = (clearance_floor(cap_guard),), iterations = 1000,
                              evaluations = 6000)
@assert cone_tune.outcome in (:interior, :box)        # converged
@printf("%s after %d evaluations\n", cone_tune.outcome, cone_tune.evaluations)
println("cone       z (mm)          r (mm)          power (TW)")
for (k, g) in enumerate(cones.keys)
    @printf("%-8s  %5.2f → %5.2f   %+5.2f → %+5.2f   %5.2f → %5.2f\n", g,
            (x[3k-j] for j in (2, 1, 0) for x in (x_start, cone_tune.x))...)
end
designed = cone_tune.beams
inner_power = sum(b.power for b in designed if b.group in (:inner23, :inner30))
@printf("total %.0f TW, cone fraction %.3f\n", sum(b.power for b in designed),
        inner_power / sum(b.power for b in designed))
design = flux_ylm(evaluate(by_cone, cone_tune.x); lmax = 4)
show_modes("cone design", design)

# Half of the parameters end at a bound. Both inner cones lose 40% of their power, and
# the 30° cone also moves its aim toward the entrance hole and 1 mm toward its port, the
# end of its range. The outer cones gain power, and their aims move 1 mm off the
# axis, away from their ports, which carries their spots toward the poles. The cone
# fraction, the inner cones' share of the total power, ends at 0.18, and the total power
# is near 420 TW.
#
# The bounds and the cap keep-out represent what the laser and the clearance allow. From
# this start, the inner cones carry too much of the drive at the waist, and the design
# moves as far as these limits permit. ``P_2/P_0`` stays at −0.39% because outer aims that
# would raise the poles further bring the beams within 50 µm of the caps, and ``P_4/P_0``
# ends at +0.09%. The rest of ``\epsilon_2`` and ``\epsilon_4`` varies with azimuth, as
# the next section shows.
#
# The maps below show the capsule flux as seen from outside in an equal-area (Hammer)
# projection, so equal areas on the map correspond to equal solid angles on the capsule.
# The left edge marks the polar angle θ, and the equator, which runs across the middle,
# marks the azimuth φ. The flux is computed on each of the 1,620 triangles in the geodesic
# capsule mesh. The maps average the element values onto the triangle corners, interpolate
# linearly between them, and show the flux relative to the mean,
# ``H/\langle H\rangle - 1``, where ``\langle H\rangle = c_{00}/\sqrt{4\pi}``. The figure
# helpers `sphere_axis`, `sphere_map`, and `mark_directions!` come from
# `docs/literate/_plotting.jl`.

deviation(H, c) = 100 .* (H ./ (c[1] / sqrt(4π)) .- 1)       # percent of ⟨H⟩
function capsule_panel(pos, field, range; title = "", marks = [], marker = (;))
    ax = sphere_axis(pos; title)
    hm = sphere_heatmap!(ax, sphere_map(target, field, :capsule); colormap = :balance,
                         colorrange = (-range, range))
    isempty(marks) || mark_directions!(ax, marks; marker...)
    return hm
end
fig = Figure(size = (800, 330))
for (j, (title, ev, c, range)) in enumerate((("starting pointing", evaluate(by_cone, quads), start, 20),
                                             ("cone design", evaluate(by_cone, cone_tune.x), design, 2)))
    heat = capsule_panel(fig[1, j], deviation(ev.flux, c), range; title)
    Colorbar(fig[2, j], heat; vertical = false, flipaxis = false, width = Relative(0.7),
             label = "H/⟨H⟩ − 1 (%)")
end
rowgap!(fig.layout, 6)
fig

# The starting pointing has a hot waist and cold poles. With ``P_2/P_0`` at −14%, the
# poles are 14% below the mean, and the waist is 7% above it. The cone design is round to
# within about a percent.

# ## The symmetry of the ports
#
# Each cone in the design is uniform in azimuth, but the drive is not, because each cone
# fires through a discrete set of ports. The NIF port layout is not symmetric under every
# rotation that leaves the hohlraum unchanged. A 180° rotation about the ``x``, ``y``, or
# ``z`` axis maps the port set onto itself. A 90° rotation about ``z``, an inversion
# through the center, and a reflection through the equatorial plane do not, as the loop
# below confirms.

ports = [b.port for b in quads]
maps_onto_itself(f) = all(any(norm(f(p) - q) < 1e-6 for q in ports) for p in ports)
operations = ["180° about x" => p -> [p[1], -p[2], -p[3]],
              "180° about y" => p -> [-p[1], p[2], -p[3]],
              "180° about z" => p -> [-p[1], -p[2], p[3]],
              "90° about z" => p -> [-p[2], p[1], p[3]],
              "inversion" => p -> -p,
              "reflection in z = 0" => p -> [p[1], p[2], -p[3]]]
for (name, f) in operations
    @printf("%-20s %s\n", name, maps_onto_itself(f) ? "symmetry" : "not a symmetry")
end

# The three rotations form the group ``D_2``. A harmonic survives averaging over ``D_2``
# only if every rotation in the group leaves it unchanged. A 180° rotation about ``z``
# multiplies ``Y_{lm}`` by ``(-1)^m``. A 180° rotation about ``x`` multiplies it by
# ``(-1)^{l+m}`` for ``m \ge 0`` and by ``(-1)^{l+m+1}`` for ``m < 0``. A drive with the
# port symmetry can therefore contain only even ``m``, with even ``l`` for the cosine
# harmonics and odd ``l`` for the sine harmonics, and in particular it has no mode 1. In
# the cone design, every coefficient that this selection rule forbids is zero within
# round-off.

allowed(l, m) = iseven(m) && (m >= 0 ? iseven(l) : isodd(l))
forbidden = [abs(design[mode_index(l, m)]) for l in 0:4 for m in -l:l if !allowed(l, m)]
@printf("largest forbidden |c_lm|/c₀₀ %.1e\n", maximum(forbidden) / design[1])
for l in 1:4, m in -l:l
    allowed(l, m) && @printf("c(%d,%2d)/c₀₀ = %+.5f\n", l, m, design[mode_index(l, m)] / design[1])
end

# Besides the axisymmetric ``c_{20}`` and ``c_{40}``, which the cones set, the ports allow
# the cosine harmonics ``(2, 2)``, ``(4, 2)``, and ``(4, 4)`` and the sine harmonic
# ``(3, -2)``. The ports excite these harmonics at up to about a tenth of a percent of
# ``c_{00}``, with ``(4, 4)`` the largest. Together with the residual ``c_{20}`` and
# ``c_{40}`` that the cones leave, they account for all of the design's remaining
# asymmetry. No cone parameter can change them, because they arise from the port
# azimuths. Only quad-by-quad changes in aim or power affect them.

# ## Three-dimensional asymmetry from one quad
#
# From here on, each quad is a separate parameter group. The scenario below starts from
# the cone design and has one power parameter per quad. To keep the optimizations below
# fast, its deposition operator samples the surfaces more coarsely than the defaults.
#
# The sample points lie at most 0.6 times the smaller spot semi-axis apart, instead of the
# default 0.3. Refinement covers only the region within 0.5 mm of each beam footprint
# instead of the default 2 mm, and no aim moves by more than 0.3 mm from here on.
# Elsewhere, each triangle gets a single point. These settings cut the operator to a fifth
# of its default point count and change the modes in the fourth digit.

scenario = Scenario(target, GroupPointing(designed; by = :quad, fields = (:power,));
                    observe = :capsule, model = by_cone.model,
                    deposition_kw = (; resolution = 0.6, reach = 0.5, level = 0))
reference = evaluate(scenario, designed)
design = flux_ylm(reference; lmax = 4)
M = influence_matrix(scenario, designed; lmax = 4)
P_design = [b.power for b in designed]

# Any departure of a single quad from the design breaks the port symmetry and admits every
# harmonic. A common case is a quad that delivers 10% less power than requested. With the
# influence matrix, the coefficients are ``M P``, so this shortfall on quad ``i`` changes
# them by ``-0.1\,P_i M_{:,i}``. The example below uses the 23.5° quad Q24T.

low = findfirst(b -> b.quad == "Q24T", designed)
c_low = design .- 0.1 * P_design[low] .* M[:, low]
show_modes("Q24T 10% low", c_low)
dipole = normalize([c_low[mode_index(1, 1)], c_low[mode_index(1, -1)], c_low[mode_index(1, 0)]])
@printf("mode-1 direction θ = %.1f°, φ = %.1f°; port of Q24T θ = %.2f°, φ = %.2f°\n",
        acosd(dipole[3]), mod(atand(dipole[2], dipole[1]), 360), port_angles(designed[low])...)
@printf("hot-spot velocity %.0f km/s\n", norm(hotspot_velocity(c_low)))

# An inner quad crosses the hohlraum and heats the wall opposite its port, near the waist.
# With less power in that quad, the capsule side facing that wall is colder. The mode-1
# direction points toward the hotter side, so it lies at the port azimuth. The map below
# shows the change from the design and marks the quad's port with a cross.

H_low = evaluate(scenario, [i == low ? remake(b; power = 0.9b.power) : b
                            for (i, b) in enumerate(designed)]).flux
fig = Figure(size = (420, 330))
hm = capsule_panel(fig[1, 1], deviation(H_low, c_low) - deviation(reference.flux, design), 0.5;
                   title = "Q24T 10% low: change from the design",
                   marks = [port_angles(designed[low])],
                   marker = (marker = :xcross, markersize = 12, color = :black))
Colorbar(fig[2, 1], hm; vertical = false, flipaxis = false, width = Relative(0.7),
         label = "difference in H/⟨H⟩ − 1 (%)")
rowgap!(fig.layout, 6)
fig

# The ``D_2`` rotations carry each quad onto three others in the same cone, so the 48
# quads fall into sets of four equivalent quads. The same error on any member of a set
# produces modes of the same size, rotated. Under each rotation, a quad maps onto the
# quad at the image of its port. The table below groups the quads into these sets and
# lists the modes from a 10% shortfall on any member of each set.

image(i, f) = findfirst(q -> norm(f(designed[i].port) - q.port) < 1e-6, designed)
rotations = last.(operations[1:3])
orbits = unique(sort(unique([i; [image(i, f) for f in rotations]])) for i in eachindex(designed))
ε_low(i) = [mode_amplitude(design .- 0.1 * P_design[i] .* M[:, i], l) for l in 1:4]
sort!(orbits; by = o -> (string(designed[o[1]].group), ε_low(o[1])[1]))
println("quads                cone       ε₁ (%)  ε₂ (%)  ε₃ (%)  ε₄ (%)  km/s")
for o in orbits
    ε = ε_low.(o)
    @assert all(e -> isapprox(e, ε[1]; atol = 1e-9), ε)
    @printf("%-20s %-8s  %6.3f  %6.3f  %6.3f  %6.3f  %4.0f\n", join((designed[i].quad for i in o), " "),
            designed[o[1]].group, (100 .* ε[1])..., 100 * 100 * ε[1][1])
end

# A 10% shortfall on any single quad drives the hot spot sideways at 10–18 km/s. The
# outer quads cause the larger velocities because they carry about twice the inner-quad
# power in this design. The same shortfall on all four quads in a set restores the port
# symmetry and, with it, the selection rule, so the error then has no mode 1 at all.

orbit = only(filter(o -> low in o, orbits))
c_orbit = design .- 0.1 .* M[:, orbit] * P_design[orbit]
@printf("four quads 10%% low: ε₁ %.1e\n", mode_amplitude(c_orbit, 1))

# ## Balancing the quad powers
#
# The quad powers can remove the harmonics that the ports allow. With the design's
# pointing held fixed, the target is a round drive, whose coefficients ``c^{\circ}_{lm}``
# vanish for ``l \ge 1`` and whose ``c_{00}`` equals the design's. The smallest change
# ``\delta P`` in the 48 quad powers that matches every coefficient through degree ``L``
# to this round drive is the minimum-norm solution
#
# ```math
# \delta P = M_L^{+}\,\left(c^{\circ}_L - M_L P\right),
# ```
#
# where ``M_L`` holds the rows of ``M`` through degree ``L`` and ``M_L^{+}`` is its
# pseudoinverse. The loop below computes this solution for ``L = 2``, 3, and 4.

round_drive = [design[1]; zeros(length(design) - 1)]
balanced = Dict{Int,Vector{Float64}}()
for L in 2:4
    rows = 1:(L+1)^2
    balanced[L] = P_design + pinv(M[rows, :]) * (round_drive[rows] - M[rows, :] * P_design)
    show_modes("balanced through l = $L", M * balanced[L])
    @printf("%26s quad powers %.2f – %.2f of the design\n", "", extrema(balanced[L] ./ P_design)...)
end

# Rounding the drive through ``l = 3`` needs power changes of up to 8%. The ``(4, 4)``
# harmonic is expensive. Removing it as well requires some quads 30% below their
# design power and others more than 40% above it, which exceeds what a laser operating near
# its limit allows. Both the design and the solution are symmetric under ``D_2``, so the
# four quads in each set receive the same power. The figure below plots each quad's power
# relative to the design against its port azimuth, with one panel per hemisphere.

φq = [port_angles(b)[2] for b in designed]
upper_half = [b.port[3] > 0 for b in designed]
function balance_panel(pos, hemisphere, sel; bottom)
    ax = Axis(pos; ylabel = "power / design", title = "quads in the $hemisphere hemisphere",
              xticks = 0:45:360, limits = ((0, 360), (0.6, 1.55)),
              xlabel = "port azimuth φ (degrees)", xlabelvisible = bottom,
              xticklabelsvisible = bottom)
    hlines!(ax, [1.0]; color = :gray, linewidth = 1)
    for (L, marker, dx) in ((2, :circle, -1.5), (3, :utriangle, 0.0), (4, :rect, 1.5))
        scatter!(ax, φq[sel] .+ dx, (balanced[L] ./ P_design)[sel]; marker, markersize = 9,
                 label = "round through l = $L")
    end
    return ax
end
fig = Figure(size = (800, 470))
balance_panel(fig[1, 1], "upper", upper_half; bottom = false)
ax = balance_panel(fig[2, 1], "lower", .!upper_half; bottom = true)
Legend(fig[3, 1], ax; orientation = :horizontal, framevisible = false)
rowgap!(fig.layout, 8)
fig

# The optimizer reaches the same answer. The objective below is the misfit in the
# ``l \le 2`` coefficients, and the bounds lie out of reach. L-BFGS-B starts from ``P``
# and moves only within the span of the gradients, which is the row space of ``M_2``. It
# therefore converges to the minimum-norm solution, as the comparison below confirms.

misfit(ev) = sum(abs2, flux_ylm(ev; lmax = 2) .- round_drive[1:9]) / design[1]^2
P0 = initial_parameters(scenario.param)
fit = optimize_pointing(scenario, misfit; x0 = P0, lower = fill(0.0, length(P0)),
                        upper = fill(20.0, length(P0)), g_tol = 1e-14)
@printf("misfit %.1e → %.1e,  max |P_optimizer − P_pseudoinverse| %.1e TW\n",
        fit.initial_value, fit.value, maximum(abs.(fit.x - balanced[2])))

# ## Re-pointing the quads
#
# Re-aiming the quads moves drive around the hohlraum at no cost in power. The re-pointing
# below lets each quad move its aim by up to 0.3 mm along the hohlraum axis and sideways
# around it, and it minimizes the modes while holding the drive.
# [`asymmetry_objective`](@ref) builds this objective from the rotation-invariant power in
# each degree, ``\epsilon_l^2/(2l + 1)``. The weights here favor ``l = 4``, whose
# harmonics the ports excite most, and the objective adds penalties for light clipped by
# the entrance holes and light striking the capsule. The two optimizations in this
# section stop after fixed numbers of L-BFGS-B iterations, 40 for the first and 20 for the
# second.

repoint = remake(scenario; parameterization = GroupPointing(designed; by = :quad, fields = (:phi, :z)))
x0 = initial_parameters(repoint.param)
lower, upper = bounds(repoint.param, x0; phi = 0.3, z = 0.3)
goals = (modes = (1 => 1.0, 2 => 1.0, 3 => 1.0, 4 => 10.0), drive = mean_flux(reference),
         drive_weight = 10.0)
first_try = optimize_pointing(repoint, asymmetry_objective(; goals...); x0, lower, upper,
                              iterations = 40)
show_modes("cone design", design)
show_modes("re-pointed", flux_ylm(evaluate(repoint, first_try.x); lmax = 4))
@printf("clipped %.1e of the delivered power\n", clipped_fraction(evaluate(repoint, first_try.x)))

# Within 40 iterations, every mode vanishes, and only two millionths of the power are
# clipped. However, the clipping penalty accounts only for the nominal beams, whereas a
# shot review assesses a pointing by its worst case. The `cap_review` function below
# computes that worst case for the end caps with [`clearance`](@ref).
#
# `clearance` starts from each beam's envelope, here its contour at 1% of peak, spread by
# the f-cone. The 1% level matches the NIF target-configuration requirements published on
# the LLNL user site (lmf.llnl.gov). The function grows the envelope by 50 µm of pointing
# error and 25 µm of target positioning error and adds ±1 mm of focus error. It then
# reports the smallest distance to the end caps, together with the worst-case power and
# intensity that the caps receive. The check
# excludes the scattered-light wings, which reach the entrance-hole lip in any design.

function cap_review(beams)
    report = clearance(target, beams; targets = (:wall, :capsule),
                       hardware = (:cap_top, :cap_bottom), peak_fraction = 0.01, wings = [],
                       nangles = 8)
    return (nominal = minimum(r -> r.nominal, report.rows),
            worst = minimum(r -> r.clearance, report.rows),
            power = maximum(r -> r.intercepted, report.rows),
            fail = count(r -> r.status === :fail, report.rows))
end
review_line(label, r) = @printf("%-22s nominal %6.3f mm   worst case %6.3f mm   cap power ≤ %.1e   %d fail\n",
                                label, r.nominal, r.worst, r.power, r.fail)
review_design = cap_review(designed)
review_line("cone design", review_design)
review_line("re-pointed", cap_review(first_try.beams))

# In the worst case, the cone design clears the caps by 50 µm, the minimum that its
# keep-out sets. The re-pointed quads consume that margin and more. Their nominal
# clearance is only 3 µm, 12 beams fail in the worst case, and a cap receives up to
# 6×10⁻⁴ of a beam's power.
#
# The optimization must account for the same worst case. An [`ApertureKeepOut`](@ref)
# computes each beam's worst-case clearance from the rim of its entrance hole, using the
# same envelope and error set, and does so smoothly enough to differentiate. The objective
# adds a penalty when the clearance falls below a minimum, here 10 µm, scaled by the
# weight given beside the keep-out, here 10³. On the cone design, the keep-out agrees with
# the clearance check.

keepout = ApertureKeepOut(target; peak_fraction = 0.01, minimum = 0.01)
@printf("worst-case clearance from the keep-out %.3f mm, from clearance %.3f mm\n",
        minimum(aperture_clearance(keepout, designed)), review_design.worst)

second_try = optimize_pointing(repoint, asymmetry_objective(; goals..., keepout = keepout => 1e3); x0,
                               lower, upper, iterations = 20)
repointed = evaluate(repoint, second_try.x)
c_repointed = flux_ylm(repointed; lmax = 4)
show_modes("re-pointed, keep-out", c_repointed)
review_line("re-pointed, keep-out", cap_review(second_try.beams))

# Even within the clearance, the re-pointing lowers ``\epsilon_2`` by a sixth,
# ``\epsilon_4`` by more than a quarter, and ``\epsilon_3`` by almost two thirds at the
# cone-design drive. The worst-case
# clearance comes out at a few micrometers, short of the 10 µm minimum, because the
# penalty is soft. These two runs stop after a fixed number of iterations, so the last
# digits of their modes depend on rounding. The maps below show the capsule flux before
# and after re-pointing.

fig = Figure(size = (800, 330))
for (j, (title, H, c)) in enumerate((("cone design", reference.flux, design),
                                     ("re-pointed within clearance", repointed.flux, c_repointed)))
    heat = capsule_panel(fig[1, j], deviation(H, c), 2; title)
    Colorbar(fig[2, j], heat; vertical = false, flipaxis = false, width = Relative(0.7),
             label = "H/⟨H⟩ − 1 (%)")
end
rowgap!(fig.layout, 6)
fig

# ### Independent check
#
# The optimizer works through the deposition operator and the linear flux response. As an
# independent check, [`raytrace_deposition`](@ref) recomputes the re-pointed quads'
# deposition by tracing rays from each spot through its f-cone. [`solve`](@ref) then
# recomputes the radiosity directly, and the output below lists the resulting modes.

capsule = elements(target, :capsule)
traced = raytrace_deposition(target, second_try.beams; nspot = 61)
H = solve(scenario.model, traced).H[capsule]
show_modes("re-pointed, ray-traced", ylm_weights(target, capsule; lmax = 4) * H)

# ## Re-pointing within limits
#
# The objective above balances the modes against one another and against the drive with
# hand-set weights. A design review states limits instead. Every mode must lie within a
# tolerance of a round drive, and the laser irradiance on the wall must not exceed its
# value under the cone design. Within those limits, the design should deliver as much
# drive as possible.
#
# The first limit is a gate on each degree's departure from the round shape,
# ``\delta_l = \sqrt{(2l+1)\sum_m (c_{lm}/c_{00} - c^{\circ}_{lm}/c^{\circ}_{00})^2}``,
# which [`mode_departure`](@ref) computes. When the reference shape is round, ``\delta_l``
# equals ``\epsilon_l``. [`mode_uncertainty`](@ref) computes the rms amplitude that random
# pointing errors of 50 µm per quad leave in each degree. [`mode_gate`](@ref) turns this
# amplitude into a gate equal to ``\sqrt{2l+1}`` times the rms value. Asymmetry below this
# floor cannot be distinguished from beam-to-beam pointing noise.
#
# This floor is still only a lower bound on a useful gate. Laser delivery and the hohlraum
# plasma change the shape from shot to shot by more, in ways that a view-factor model does
# not quantify. The usual gate is instead a tolerance per degree in physical units, which
# is a design choice that the last section explores. This section uses the floor as the
# strictest case.
#
# [`irradiance_ceiling`](@ref) sets the second limit, a ceiling on the laser irradiance
# over the wall elements, because a hot spot on the gold drives the wall plasma inward.
# The limit is the peak irradiance under the cone design, an engineering choice rather
# than a published criterion. The peak over the elements, which
# [`peak_irradiance`](@ref) computes, has a kink wherever the hottest element changes.
#
# The optimizer therefore works on a smooth stand-in, the area-weighted 64-norm of the
# irradiance from [`irradiance_norm`](@ref), scaled to equal the peak at the reference.
# Once a run converges on the stand-in, the ceiling compares the peak itself with the
# limit and lowers the stand-in's working limit while the peak exceeds it. This exact
# check is the default (`exact = true`).

noise = mode_uncertainty(scenario, designed; pointing = 0.05, lmax = 4)
gates = mode_gate(round_drive, noise)
ceiling = irradiance_ceiling(reference, :wall)
@printf("gates for l = 1–4 (%%): %s, or %.0f km/s of hot-spot velocity at l = 1\n",
        join((@sprintf("%.3f", 100g) for g in gates.limit), ", "), 100 * 100 * gates.limit[1])
check_constraints(evaluate(repoint, x0), (ceiling, gates))

# The cone design lies outside the gates at ``l = 2`` and ``l = 4``. At ``l = 2``, it
# exceeds the gate by about a third. At ``l = 4``, where pointing noise
# contributes little and the gate is therefore tight, it exceeds the gate by a factor of
# six. The hottest wall element sits at the ceiling by construction.
#
# [`optimize_pointing`](@ref) accepts the limits as `constraints` and enforces them with
# an augmented Lagrangian. This method runs a sequence of L-BFGS-B minimizations on the
# objective plus multiplier-weighted constraint terms. Each run starts where the previous
# one ended, and the method updates the multipliers between runs until every limit is met.
# Here the objective is [`drive_objective`](@ref), which rewards drive and includes the
# usual penalties for light clipped by the entrance holes.

most_drive = drive_objective(; drive = mean_flux(reference))
limited = optimize_pointing(repoint, most_drive; x0, lower, upper, constraints = (ceiling, gates),
                            iterations = 1000, evaluations = 3000)

# A single call from the start meets every gate and the ceiling. Because the start
# violates the gates, the run first searches for a design within the limits by minimizing
# only the violations. This first phase, controlled by the `phase1` keyword, is on by
# default, and the main run starts from its result. The table lists each limit's value,
# normalized excess, and multiplier, and the outcome records that the run converged with
# every constraint met inside the box. The reported multipliers best satisfy stationarity
# at the design, and the stationarity line gives the residual that they leave.
#
# For comparison, the `penalized` objective below expresses the same limits as penalty
# terms, as a hand-written objective would. It adds 100 times the squared excess of each
# degree over its gate and of the irradiance over the ceiling. It also adds a small term,
# 0.01 times the squared ratio of each degree to its gate, which rewards symmetry inside
# the gates. The penalized run stops after 400 evaluations. Running it to convergence
# takes more than five times as many and changes its objective by about 3×10⁻⁶.

function penalized(ev)
    J = most_drive(ev)
    ratio = mode_departure(ev, round_drive) ./ gates.limit
    J += sum(100 * max(0, r^2 - 1)^2 + 0.01 * r^2 for r in ratio)
    excess = ceiling.f(ev) / only(ceiling.limit) - 1
    return J + 100 * max(0, excess)^2
end
by_penalty = optimize_pointing(repoint, penalized; x0, lower, upper, iterations = 1000, evaluations = 400)
for (label, r) in (("within limits", limited), ("penalty terms", by_penalty))
    ev = evaluate(repoint, r.x)
    @printf("%-14s drive %.4f  δ/gate %s  peak/limit %.4f  %4d evaluations\n", label,
            mean_flux(ev) / mean_flux(reference),
            join((@sprintf("%.3f", d) for d in mode_departure(ev, round_drive) ./ gates.limit), " "),
            peak_irradiance(ev, :wall) / peak_irradiance(reference, :wall), r.evaluations)
end
@assert limited.outcome in (:interior, :box) && all(r -> r.status !== :violated, limited.constraints)
@assert peak_irradiance(evaluate(repoint, limited.x), :wall) <= only(ceiling.limit) * (1 + 1e-3)

# Both designs meet the gates, and both gain drive over the cone design. The penalty
# terms keep rewarding symmetry inside the gates beyond what the limits require, and the
# penalized design loses drive as a result. Every degree ends far inside its gate, and
# 0.3% of the drive is lost. A penalty also permits a small excess, and the peak
# irradiance ends 0.8% above the ceiling. With the limits as constraints, the
# binding gates at ``l = 2`` and ``l = 4`` end at their limits, and the drive is 0.4%
# above the cone design.
#
# The drive is nearly flat along the limits, so a whole family of designs reaches about
# the same drive. Where in that family such a run ends can depend on its path, down to
# rounding, and so can the departures for the gates that do not bind. The drive is the
# well-determined part of the result.

# ## A pointing design, end to end
#
# The design within limits meets the shape and wall-irradiance limits, but none of the
# constraints in its run covered the end caps. The clearance check below shows the effect
# of leaving the caps unconstrained.

review_line("within limits", cap_review(limited.beams))

# The beams run into the caps. A complete design repeats the run with every limit that a
# review checks, over the parameters that the design may change. It proceeds in two
# stages, first optimizing the quads and then each of their beams.
#
# ### The parameters
#
# As before, each quad may move by up to 0.3 mm. Each cone's power may fall by up to 20%
# but may not rise above its cone-design value, which represents the laser's limit.
# [`PowerScales`](@ref) appends one power scale per cone after the pointing parameters.
# With `relative = true`, each quad's parameters are shifts from its present aim.
# [`remake`](@ref) builds a scenario with the composed parameterization and reuses the
# existing deposition operator, because the beams enter through the same ports.

by_quad = GroupPointing(designed; by = :quad, fields = (:phi, :z), relative = true)
scaled = remake(repoint; parameterization = PowerScales(by_quad))
lower_s, upper_s = bounds(scaled.param; phi = 0.3, z = 0.3, scale = 0.2, scale_max = 1.0)
println(nparams(scaled.param), " free parameters, ending ", join(parameter_names(scaled.param)[end-4:end], ", "))

# ### The limits
#
# The design has four limits: the gates and the wall-irradiance ceiling from above, a
# keep-out from the end caps, and a ceiling on the light that the caps receive. The cap
# keep-out from the cone tuning returns as a constraint, here with a 30 µm minimum on the
# 1% contour and with one component and one multiplier per beam. The cone design, tuned
# to 50 µm, starts inside this keep-out.
#
# The keep-out checks only the 1% contour. [`light_ceiling`](@ref) bounds all of the
# nominal light on the caps, including the spot wings, here at 10⁻⁵ of the delivered
# power. The light that it counts is the [`light_fraction`](@ref), the power absorbed on
# the caps plus the power striking their outside. On the cone design, the keep-out and the
# clearance check agree.

cap_keepout = HardwareKeepOut(target, (:cap_top, :cap_bottom); targets = (:wall, :capsule),
                              peak_fraction = 0.01, minimum = 0.03)
@printf("worst-case clearance from the caps: keep-out %.4f mm, clearance check %.4f mm\n",
        minimum(hardware_clearance(cap_keepout, designed)), review_design.worst)
limits = (ceiling, gates, clearance_floor(cap_keepout), light_ceiling(1e-5, :cap_top, :cap_bottom))
stage1 = optimize_pointing(scaled, most_drive; lower = lower_s, upper = upper_s, constraints = limits,
                           iterations = 1000, evaluations = 3000)

# The run ends with every limit met. The ``l = 2`` and ``l = 4`` gates are active, and so
# is the keep-out for the quads closest to the caps. The keep-out has one row per quad,
# each with a separate multiplier, and the display shows the worst row and counts the
# active ones. The light ceiling is met with room to spare.
#
# The box constraints are also active. Three cones stay at their power limit, and the 30°
# cone drops 13% of its power to improve the shape. The drive ends about 1% below the
# cone-design drive, because the keep-out and the power limit cost more drive than the
# free re-pointing gained.

ev1 = evaluate(scaled, stage1.x)
@printf("%s after %d evaluations; cone powers %s of the design\n", stage1.outcome, stage1.evaluations,
        join((@sprintf("%s %.3f", n[1:7], x) for (n, x) in zip(stage1.names[end-3:end], stage1.x[end-3:end])), ", "))
gate_line(label, ev) = @printf("%-22s drive %.4f, departure / gate for l = 1–4: %s\n", label,
                               mean_flux(ev) / mean_flux(reference),
                               join((@sprintf("%.3f", d) for d in mode_departure(ev, round_drive) ./ gates.limit), " "))
gate_line("stage 1 (quads)", ev1)
review_line("stage 1 (quads)", cap_review(stage1.beams))

# ### From quads to beams
#
# So far, each quad has acted as a single beam, with one aim and one power. Its deposition
# already sums the f/20.7 cones of its four beams, with four directions in each cone.
# [`nif_beams`](@ref) splits each quad into its four beams. Each beam enters through its
# port at f/20.7, is aimed at the quad's aim point, and carries a quarter of the quad's
# power. A scenario on these beams
# needs a deposition operator for their ports, and `remake` builds one when given the
# first operator's options.
#
# The polish lets each outer beam move independently by up to 0.1 mm along the hohlraum
# axis and along its quad's tangent direction. By default, the quad is the unit for the
# [`GroupPointing`](@ref) frame. [`HeldParameters`](@ref) fixes the parameters that a
# predicate on their names selects at their current values. Here the predicate selects the
# inner-quad beams, whose spots set the drive at the waist and pass close to the capsule.

beams = nif_beams(stage1.beams)
inner_quads = Set(b.quad for b in designed if b.group in (:inner23, :inner30))
inner_beams = Set(b.name for b in beams if b.quad in inner_quads)
by_beam = GroupPointing(beams; by = :beam, fields = (:phi, :z), relative = true)
polish = remake(scaled; parameterization = HeldParameters(by_beam, n -> first(split(n, '.')) in inner_beams),
                deposition_kw = (; resolution = 0.6, reach = 0.5, level = 0))
polish_start = evaluate(polish, initial_parameters(polish.param))
gate_line("stage 1 on beams", polish_start)
check_constraints(polish_start, limits)

# Deposited per beam, the same aims give a slightly different drive. Each beam now has
# sixteen f-cone directions instead of four, and its spot axes are set by its port
# instead of the quad port. The departures move by up to a few percent of a gate, so a
# departure that sat at its gate can now exceed it slightly.
#
# The limits are the same objects as in the first stage. The keep-out has one component
# per beam in the evaluation, now 192, so the constraints carry over unchanged.
# The polish starts from the first-stage aims, with `relative = true` and all shifts zero,
# and runs with a budget of 40 evaluations. Each evaluation deposits 192 beams, and
# tripling the budget changes the drive by less than 2×10⁻⁴.

lower_p, upper_p = bounds(polish.param; phi = 0.1, z = 0.1)
stage2 = optimize_pointing(polish, most_drive; lower = lower_p, upper = upper_p, constraints = limits,
                           iterations = 1000, evaluations = 40)

# ### The result
#
# The run report above gives each constrained quantity against its limit, with its
# multiplier and status. [`pointing_summary`](@ref) compares the polished beams with the
# cone-design beams, `nif_beams(designed)`, matched by name. The summary lists the aim
# shifts, the power and cone fraction, the smallest keep-out clearance beside the
# reference value, and the clipped and missed light. Together, the report and the summary
# record the design.

pointing_summary(polish, stage2; reference = nif_beams(designed), keepout = cap_keepout)

#-

ev2 = evaluate(polish, stage2.x)
@printf("%s after %d evaluations\n", stage2.outcome, stage2.evaluations)
gate_line("polished, per beam", ev2)
@printf("peak wall irradiance %.4f of the ceiling\n", peak_irradiance(ev2, :wall) / only(ceiling.limit))
polished_review = cap_review(stage2.beams)
review_line("polished", polished_review)
held = filter(r -> r.name != "irradiance", stage2.constraints)   # gates, keep-out, light
@assert stage2.outcome in (:interior, :box, :evaluations) && all(r -> r.violation <= 0.01, held)
@assert ceiling.f(ev2) <= only(ceiling.limit) * 1.01   # the smooth stand-in for the peak
@assert peak_irradiance(ev2, :wall) <= only(ceiling.limit) * 1.01   # the peak itself
@assert polished_review.fail == 0 && polished_review.worst > 0

# The polish brings the departures back to within 0.1% of the gates and raises the drive
# by 0.1%. It stops when it reaches its evaluation budget. A run that stops at its budget with a limit still
# beyond its tolerance returns its least-violation design, which appears as
# `least_violation` in the result. If an earlier iterate met every limit, this design is
# the best such iterate. Otherwise, it is the iterate closest to the limits. The budget is
# small here to keep the tutorial short, but a design intended for hand-off should run to
# convergence. The clearance check confirms the keep-out in the worst case, with no beam
# failing.
#
# Each stage is a single [`optimize_pointing`](@ref) call that uses only exported names: a
# parameterization, its box, and the limits. `remake` builds the second-stage scenario on
# the first-stage beams. Both results remain available for a report or a further stage.

# ## A tolerance in physical units
#
# The gates above sit at the floor set by beam-to-beam pointing noise, which is the
# strictest case. A design usually states a tolerance per degree instead, chosen for that
# design and best expressed in terms of the implosion. For mode 1, the relevant measure is
# the hot-spot velocity, and at 100 km/s per percent, a 25 km/s tolerance corresponds to
# 0.25% in ``\epsilon_1``. For ``l = 2``, 0.5% in ``P_2/P_0`` is the modeling uncertainty
# for an exact repeat of one ignition design (Haines et al., Phys. Plasmas 33,
# 112712, 2026). Degrees 3 and 4 have no published tolerance, so this example holds them
# to 0.3%.
#
# [`shift_objective`](@ref) measures the mean squared aim shift from the start.
# Minimizing it with the ceiling and the end-cap keep-out as further constraints gives the
# smallest re-pointing of the cone design that meets the tolerance, in a single call.
# The run converges in about 100 evaluations, with every limit met.

tolerance = mode_gate(round_drive, [0.0025, 0.005, 0.003, 0.003])
smallest = optimize_pointing(repoint, shift_objective(repoint); x0, lower, upper,
                             constraints = (ceiling, tolerance, clearance_floor(cap_keepout)),
                             iterations = 1000, evaluations = 500)
smallest_summary = pointing_summary(repoint, smallest; keepout = cap_keepout, drive_reference = round_drive)

#-

@assert smallest.outcome in (:interior, :box, :evaluations) && all(r -> r.status !== :violated, smallest.constraints)
@assert sqrt(smallest.value) ≈ smallest_summary.shift_rms
@printf("hot-spot velocity from the l = 1 tolerance: %.0f km/s\n",
        100 * 100 * only(filter(r -> r.name == "mode_gate[l = 1]", smallest.constraints)).limit)

# The cone design lies outside the tolerance only at ``l = 4``, by a quarter. The smallest
# re-pointing brings that degree to the tolerance and leaves the other degrees inside
# it. It moves the quads by 23 µm rms, and the keep-out is active for eight of them.
#
# The earlier stages moved the quads further because they held the drive to the
# pointing-noise floor. Against the floor, ``l = 2`` is held to 0.3% and ``l = 4`` to
# 0.06%, a fraction of the shape reproducibility that a shot can achieve once sources
# other than pointing noise are included. A design is therefore judged on both measures.
# The floor marks the asymmetry that can be distinguished from beam noise, and the
# tolerance marks the asymmetry that matters to the implosion.

# ## What this checks
#
# - The cone tuning converges with the cap keep-out as a constraint (asserted), so every
#   later stage starts from a design that does not depend on where a run stopped.
# - The NIF ports have ``D_2`` symmetry and no more, and every harmonic that ``D_2``
#   forbids vanishes from the computed cone-design drive within round-off.
# - A power error on any quad in a ``D_2`` set of four produces modes of the same size, as
#   the symmetry requires (asserted). The same error on all four quads produces no mode 1.
# - Three routes to a single cone's drive agree within round-off: a scenario on its quads,
#   the full scenario with the other quads at zero power, and the influence matrix.
# - The power balances from the pseudoinverse and from the automatic-differentiation
#   optimizer agree, as they must for a linear least-squares problem solved from the same
#   start.
# - The worst-case clearances from the aperture keep-out and from the cap keep-out agree
#   with the clearance check on the cone design, and the re-pointing against the keep-out
#   passes that check.
# - The re-pointed drive, recomputed by ray tracing and a direct radiosity solve,
#   reproduces the modes from the optimizer.
# - Re-pointing within limits meets every gate and the ceiling in one call. The
#   assertions check that no constraint is violated, that the run converged, and that the
#   peak over the wall elements is below the ceiling or within 0.1% of it.
# - The closed-form tests in `test/constraints.jl` check the constrained optimizer. With
#   the drive coefficients linear in the quad powers, a fit under a ceiling on the total
#   power matches the Karush–Kuhn–Tucker solution to 1e-4 and its multiplier to 1e-3. For
#   a drive-like objective that is linear in the powers under two active ceilings, the
#   reported multipliers match the closed-form multipliers to 1e-3, including cases where
#   the iteration's estimate has zeroed one of them. A bound sensitivity matches both the
#   closed form and a restart with the bound moved. The same file tests the power-mean
#   ordering of the irradiance norm and its area-mean limit at p = 1. It also checks the
#   constraint-value gradients against central differences.
# - The polished beams pass the clearance check with no beam failing (asserted). The
#   budget-stopped polish also meets the limits that it optimizes against. The normalized
#   violation of every gate, keep-out, and light ceiling is at most 0.01, which is
#   1% of a gate or 10 µm for the keep-out. Both the smooth ceiling stand-in and the peak
#   over the wall elements are at most 1% over the limit (asserted).
# - The closed-form tests of the keep-out and light constraints in `test/constraints.jl`
#   use one free parameter, the 50° cone aim, which the objective pulls into the caps. A
#   constrained run ends with the constraint active and matches, to 1e-5 mm, the aim at
#   which the constraint value reaches the limit, located by bisection. The tests also
#   check the constraint values against the quantities that define them, such as the cap
#   light against `component_power` to 1e-12, and their gradients against central
#   differences to 1e-6.
# - The smallest re-pointing within the tolerance meets the tolerance, the ceiling, and
#   the keep-out with no constraint violated (asserted). The square root of
#   its objective equals the summary's rms aim shift, which the summary computes directly
#   from the aims (asserted). The closed-form test of the objective in
#   `test/pointing_summary.jl` checks the smallest weighted re-pointing under one linear
#   constraint against the closed-form solution to 1e-5 mm.
