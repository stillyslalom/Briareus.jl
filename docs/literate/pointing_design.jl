# # Designing a hohlraum pointing
#
# The pointing of an indirect-drive hohlraum sets where each beam deposits its light on the
# wall, and the wall then drives the capsule. In a design the aim and the power of every
# beam are chosen so that the x-ray flux on the capsule is as uniform as the ports allow,
# while every beam clears the entrance holes and the end caps and no part of the wall is driven
# much harder than the rest. This tutorial designs such a pointing for a NIF-like
# hohlraum. It starts from an illustrative cone pointing and measures what the cones and
# the ports give the capsule, axisymmetric modes (``P_2``, ``P_4``) first and then the
# three-dimensional modes the port symmetry allows. It then tunes the cones, balances the
# quad powers, re-points the quads within the clearance of the caps, refines the design
# from quads to their beams, and judges the result against beam-to-beam pointing noise
# and against a tolerance in physical units.
#
# It introduces three-dimensional mode analysis with real spherical harmonics, the symmetry
# of the NIF ports, scenarios on a subset of the beams, the influence matrix, optimization
# with automatic-differentiation gradients and under constraints, beam-clearance checks
# and keep-outs, and a two-stage refinement from quads to beams.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## Modes on the capsule
#
# Expand the incident flux on the capsule in real spherical harmonics,
#
# ```math
# H(\theta, \phi) = \sum_{l, m} c_{lm}\, Y_{lm}(\theta, \phi),
# ```
#
# where ``Y_{lm}`` with ``m > 0`` varies as ``\cos m\phi`` and with ``m < 0`` as
# ``\sin |m|\phi``; ``Y_{11}`` points along ``+x`` and ``Y_{1,-1}`` along ``+y``.
# [`flux_ylm`](@ref) returns the coefficients, in the order of [`mode_index`](@ref).
# The size of mode ``l`` relative to the mean is
#
# ```math
# \epsilon_l = \frac{1}{c_{00}}\sqrt{(2l + 1)\sum_m c_{lm}^2},
# ```
#
# computed by [`mode_amplitude`](@ref). For a field with azimuthal symmetry about any
# axis this is the familiar Legendre ratio ``|a_l/a_0|`` (``|P_2/P_0|`` at ``l = 2``); for
# ``l = 1`` it is the fractional amplitude ``\epsilon`` of a flux ``1 + \epsilon\cos\gamma``,
# where ``\gamma`` is the angle from the direction of the asymmetry. A mode-1 asymmetry
# pushes the hot spot sideways at about 100 km/s for each percent of ``\epsilon_1``
# (MacGowan et al., High Energy Density Physics 40, 100944, 2021), which
# [`hotspot_velocity`](@ref) applies.

# ## The hohlraum and a starting pointing
#
# The hohlraum is 10.1 mm long with a radius of 2.875 mm and 3.1 mm laser entrance
# holes, around a capsule of radius 0.9 mm. Its wall, end caps, entrance holes and
# capsule carry their exact cylindrical, planar and spherical surfaces (see the
# [Integrating sphere](@ref) tutorial). [`nif_quads`](@ref) gives the 48 quads, at 8 TW
# each, with their measured phase-plate spots. The starting pointing aims the outer quads
# on the hohlraum axis near the entrance-hole planes, at ``z = \pm 5.01`` mm (50° cone)
# and ``\pm 5.20`` mm (44.5°), and the inner quads at ``z = \pm 3.63`` mm (30°) and
# ``\pm 3.09`` mm (23.5°), displaced 0.60 and 1.09 mm from the axis away from their
# port, across the hohlraum. This pointing is an illustrative example and was not
# fielded on any shot.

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

# A [`Scenario`](@ref) holds what does not change while beams are re-aimed and their
# powers adjusted: the target, the deposition operator for these ports, the view factors,
# the linear response of the incident flux on the capsule to the power each element
# absorbs, and the mode weights of the capsule. Its parameterization, a
# [`GroupPointing`](@ref), gives each cone an axial aim `z`, a radial displacement `r` and a
# power, shared by its quads in both hemispheres.

cones = GroupPointing(quads; fields = (:z, :r, :power))
by_cone = Scenario(target, cones; observe = :capsule)
start = flux_ylm(evaluate(by_cone, quads); lmax = 4)
show_modes(label, c) = @printf("%-26s ε₁ %6.3f%%  ε₂ %6.3f%%  ε₃ %6.3f%%  ε₄ %6.3f%%  drive %.4f\n",
                               label, (100 * mode_amplitude(c, l) for l in 1:4)..., c[1] / start[1])
show_modes("starting pointing", start)

# The drive is far from round: ``\epsilon_2`` is 15%, and no other mode comes near it.

# ## What each cone gives
#
# A [`subset`](@ref) of the scenario contains some of the beams and reuses everything
# except the deposition operator, which it restricts to their ports. Without a
# laser–plasma model the capsule flux is linear in the beam powers, so the same
# coefficients follow from the full scenario with the other beams at zero power, and from
# the influence matrix: [`influence_matrix`](@ref) returns the harmonic coefficients
# produced by each quad alone at 1 TW, so the coefficients for any assignment of powers
# ``P`` are ``M P``. For the 23.5° cone the three routes agree within round-off:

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

# Summing the columns of each cone gives its share of the drive and the Legendre ratios
# ``a_l/a_0 = \sqrt{2l + 1}\,c_{l0}/c_{00}`` of the flux it makes by itself:

legendre(c, l) = sqrt(2l + 1) * c[mode_index(l, 0)] / c[1]
cone_names = (:inner23, :inner30, :outer44, :outer50)
per_cone = Dict(g => M_start[:, members(g)] * P_start[members(g)] for g in cone_names)
println("cone      quads   share of the drive   P₂/P₀     P₄/P₀")
for g in cone_names
    c = per_cone[g]
    @printf("%-8s  %5d   %17.3f   %+7.3f   %+7.3f\n", g, length(members(g)), c[1] / start[1],
            legendre(c, 2), legendre(c, 4))
end

# The inner cones light the wall around the waist, the part closest to the capsule, and
# drive it with ``P_2/P_0`` near −0.4 to −0.5: hot at the waist and cold at the poles. The
# outer quads, aimed through the axis at the entrance-hole planes, cross the hohlraum and
# land on the far wall at about 50° from the axis seen from the capsule, close to the node
# of ``P_2`` at 54.7°, so they barely raise the poles. At equal powers the inner third of
# the quads therefore sets the shape. Power alone would need the inner quads at about 1 TW
# against 8 TW for the outer ones to cancel ``P_2``:

c20(g) = per_cone[g][mode_index(2, 0)] / 8.0          # per TW of each quad of the cone
@printf("inner power for P₂ = 0 with the outer quads at 8 TW: %.2f TW\n",
        -8 * (c20(:outer44) + c20(:outer50)) / (c20(:inner23) + c20(:inner30)))

# ## Tuning the cones
#
# The axisymmetric modes are set cone by cone: the aim of a cone moves its ring of spots
# along the wall, and its power weights the ring. [`optimize_pointing`](@ref) minimizes an
# objective of an [`Evaluation`](@ref) over the parameters of the scenario, here the 12
# cone parameters, with gradients from forward-mode automatic differentiation.
# [`symmetry_objective`](@ref) adds the squares of ``P_2/P_0`` and ``P_4/P_0``, a term on
# the departure of the drive from that of the start, and penalties for light clipped by
# the entrance holes and light striking the capsule. Each cone may move its aim by up to
# 1.5 mm along the axis and 1 mm radially, and change its power by up to 40%.
#
# The beams must also clear the hardware they pass. [`HardwareKeepOut`](@ref) gives the
# worst-case clearance of each beam from named parts, here the end caps, as a shot review
# judges it: the envelope of the beam (its contour at 1% of the peak, spread by the
# f-cone) grown by 50 µm of pointing error and 25 µm of target positioning, with ±1 mm of
# focus error. [`clearance_floor`](@ref) makes its minimum, here 50 µm, a lower bound on
# the clearance of each beam: a constraint of the run, met by an augmented Lagrangian
# (described with the limits below). A [`SphereKeepOut`](@ref), passed to the objective
# as a `keepout`, adds a penalty when a beam comes close to the capsule. Every later stage
# starts from this design, so the run goes to convergence: a design stopped short of it
# depends on rounding, and so would everything built on it.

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

# Half of the parameters end at a bound. Both inner cones give up 40% of their power, the
# 30° cone also moves its aim 1 mm toward its port, to the end of its range, and toward
# the entrance hole, and the outer cones take more power, with their aims moved 1 mm off
# the axis, away from their ports, which carries their spots toward the poles. The cone
# fraction, the share of the inner cones in the total power, ends at 0.18, and the total
# power near 420 TW. The bounds and the cap keep-out stand for what the laser and the
# clearance allow: on this start the inner cones carry too much of the drive at the waist,
# and the design goes as far as they let it. ``P_2/P_0`` is left at −0.24%, since outer
# aims that would raise the poles further bring the beams within 50 µm of the caps, and
# ``P_4/P_0`` at +0.05%; the rest of ``\epsilon_2`` and ``\epsilon_4`` varies with
# azimuth (next section). The maps below show the flux on the capsule as seen from
# outside, in an equal-area (Hammer) projection, so that equal areas of the map are equal
# solid angles of the capsule. Polar angle θ is marked at the left edge and
# azimuth φ along the equator, which runs across the middle. The flux is computed per
# element, on the 1,620 triangles of the geodesic capsule mesh; the maps interpolate it
# linearly from the element values averaged onto their corners, and show it relative to
# the mean flux, ``H/\langle H\rangle - 1``, where ``\langle H\rangle = c_{00}/\sqrt{4\pi}``.
# The figure helpers `sphere_axis`, `sphere_map` and `mark_directions!` come from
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

# The start has a hot waist and cold poles: with ``P_2/P_0`` at −15%, the poles are 15%
# below the mean and the waist 7% above it. The cone design is round to within about a
# percent.

# ## The symmetry of the ports
#
# Every cone of the design is uniform in azimuth, yet the drive is not, because the ports
# of a cone are discrete. The NIF ports are not symmetric under every rotation that leaves
# the hohlraum unchanged. Rotating every port by 180° about the ``x``, ``y`` or ``z`` axis
# maps the set of ports onto itself, but rotating by 90° about ``z``, inverting through
# the center, or reflecting through the equatorial plane does not:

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

# The three rotations form the group ``D_2``. A harmonic survives the average over
# ``D_2`` only if each rotation leaves it unchanged. A rotation by 180° about ``z``
# multiplies ``Y_{lm}`` by ``(-1)^m``, and one about ``x`` multiplies it by ``(-1)^{l+m}``
# for ``m \ge 0`` and by ``(-1)^{l+m+1}`` for ``m < 0``. A drive with the symmetry of the
# ports can therefore contain only even ``m``, with ``l`` even for the cosine harmonics
# and ``l`` odd for the sine harmonics. In particular it has no mode 1. Every coefficient
# the rule forbids is zero within round-off in the cone design:

allowed(l, m) = iseven(m) && (m >= 0 ? iseven(l) : isodd(l))
forbidden = [abs(design[mode_index(l, m)]) for l in 0:4 for m in -l:l if !allowed(l, m)]
@printf("largest forbidden |c_lm|/c₀₀ %.1e\n", maximum(forbidden) / design[1])
for l in 1:4, m in -l:l
    allowed(l, m) && @printf("c(%d,%2d)/c₀₀ = %+.5f\n", l, m, design[mode_index(l, m)] / design[1])
end

# Besides the axisymmetric ``c_{20}`` and ``c_{40}``, which the cones set, the ports allow
# the cosine harmonics ``(2, 2)``, ``(4, 2)`` and ``(4, 4)`` and the sine harmonic
# ``(3, -2)``, and the ports excite them at up to about a tenth of a percent of
# ``c_{00}``, the ``(4, 4)`` harmonic most. Together with what the cones leave of
# ``c_{20}`` and ``c_{40}`` they give the design all of its remaining asymmetry. No cone
# parameter can touch them: they come from the azimuths of the ports, and only a
# quad-by-quad choice of aims or powers changes them.

# ## Three-dimensional asymmetry from one quad
#
# From here on each quad is a parameter group. The scenario below is built on the cone
# design, with a power per quad. Its deposition operator is sampled more coarsely than
# the defaults, to keep the optimizations below quick: its points lie at most 0.6 of the
# smaller spot semi-axis apart (the default is 0.3) and are refined only within 0.5 mm of
# the footprint of each beam (the default is 2 mm; no aim moves by more than 0.3 mm from
# here on); elsewhere each triangle gets one point. That cuts the operator to a fifth of
# its points and changes the modes in the fourth digit.

scenario = Scenario(target, GroupPointing(designed; by = :quad, fields = (:power,));
                    observe = :capsule, deposition_kw = (; resolution = 0.6, reach = 0.5, level = 0))
reference = evaluate(scenario, designed)
design = flux_ylm(reference; lmax = 4)
M = influence_matrix(scenario, designed; lmax = 4)
P_design = [b.power for b in designed]

# Any departure of one quad from the design breaks the port symmetry and lets every
# harmonic in. A quad that delivers 10% less than its request is a common case. With the
# influence matrix the coefficients are ``M P``, and the asymmetry it leaves is
# ``-0.1\,P_i M_{:,i}``. The 23.5° quad Q24T is the example:

low = findfirst(b -> b.quad == "Q24T", designed)
c_low = design .- 0.1 * P_design[low] .* M[:, low]
show_modes("Q24T 10% low", c_low)
dipole = normalize([c_low[mode_index(1, 1)], c_low[mode_index(1, -1)], c_low[mode_index(1, 0)]])
@printf("mode-1 direction θ = %.1f°, φ = %.1f°; port of Q24T θ = %.2f°, φ = %.2f°\n",
        acosd(dipole[3]), mod(atand(dipole[2], dipole[1]), 360), port_angles(designed[low])...)
@printf("hot-spot velocity %.0f km/s\n", norm(hotspot_velocity(c_low)))

# An inner quad crosses the hohlraum and heats the wall across from its port, near the
# waist. With less power in it that side of the capsule is colder, and the mode-1
# direction, toward the hotter side, lies at the azimuth of the port. The map below shows
# the change from the design, with the port of the quad marked:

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

# The rotations of ``D_2`` carry each quad onto three others in the same cone, so the 48
# quads fall into sets of four equivalent quads, and the same error on any member of a
# set gives modes of the same size, rotated. Each quad maps under a rotation onto the quad
# at the image of its port:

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

# A 10% shortfall on any one quad moves the hot spot by 10–18 km/s, more for the outer
# quads, which carry about twice the power of the inner ones in this design. The same
# shortfall on all four quads of a set restores the symmetry of the ports, and with it the
# selection rule: the error then has no mode 1 at all.

orbit = only(filter(o -> low in o, orbits))
c_orbit = design .- 0.1 .* M[:, orbit] * P_design[orbit]
@printf("four quads 10%% low: ε₁ %.1e\n", mode_amplitude(c_orbit, 1))

# ## Balancing the quad powers
#
# The harmonics the ports allow can be removed with the quad powers. Keeping the pointing
# of the design, the smallest change ``\delta P`` of the 48 quad powers that makes every
# coefficient through degree ``L`` that of a round drive, ``c^{\circ}_{lm} = 0`` for
# ``l \ge 1`` at the drive ``c_{00}`` of the design, is the minimum-norm solution
#
# ```math
# \delta P = M_L^{+}\,\left(c^{\circ}_L - M_L P\right),
# ```
#
# with ``M_L`` the rows of ``M`` through degree ``L`` and ``M_L^{+}`` the pseudoinverse:

round_drive = [design[1]; zeros(length(design) - 1)]
balanced = Dict{Int,Vector{Float64}}()
for L in 2:4
    rows = 1:(L+1)^2
    balanced[L] = P_design + pinv(M[rows, :]) * (round_drive[rows] - M[rows, :] * P_design)
    show_modes("balanced through l = $L", M * balanced[L])
    @printf("%26s quad powers %.2f – %.2f of the design\n", "", extrema(balanced[L] ./ P_design)...)
end

# Rounding the drive through ``l = 3`` takes power changes of up to 10%. The ``(4, 4)``
# harmonic is expensive: removing it as well needs some quads a third below the design
# and others almost 50% above, beyond what a laser run near its limit allows. The design
# and the solution are symmetric under ``D_2``, so the four quads of each set get the same
# power. Each hemisphere is shown separately against the azimuth of the port, as the ratio
# of the power to that of the design:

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

# The same answer comes from the optimizer. With the misfit of the ``l \le 2``
# coefficients as the objective and the bounds out of reach, L-BFGS-B starts from ``P``
# and moves only within the span of the gradients, which is the row space of ``M_2``; it
# therefore converges to the minimum-norm solution:

misfit(ev) = sum(abs2, flux_ylm(ev; lmax = 2) .- round_drive[1:9]) / design[1]^2
P0 = initial_parameters(scenario.param)
fit = optimize_pointing(scenario, misfit; x0 = P0, lower = fill(0.0, length(P0)),
                        upper = fill(20.0, length(P0)), g_tol = 1e-14)
@printf("misfit %.1e → %.1e,  max |P_optimizer − P_pseudoinverse| %.1e TW\n",
        fit.initial_value, fit.value, maximum(abs.(fit.x - balanced[2])))

# ## Re-pointing the quads
#
# Re-aiming quads moves drive around the hohlraum at no cost in power. Let each quad move
# its aim by up to 0.3 mm along the hohlraum axis and sideways around it, and minimize
# the modes while holding the drive. [`asymmetry_objective`](@ref) builds that objective
# from the rotation-invariant power of each degree, ``\epsilon_l^2/(2l + 1)``, here
# weighted to favor ``l = 4``, whose harmonics the ports excite most, and adds penalties
# for light clipped by the entrance holes and light striking the capsule. Each
# optimization here stops after a fixed number of L-BFGS-B iterations, 40 and then 20.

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

# Every mode is gone within 40 iterations, with a few millionths of the power clipped. But
# the clipping penalty sees only the nominal beams, and a shot review judges a pointing on
# its worst case. [`clearance`](@ref) grows the envelope of each beam (here its contour at
# 1% of the peak, the level of LMF's target-configuration rules, spread by the f-cone) by
# 50 µm of pointing error and 25 µm of target positioning, adds ±1 mm of focus error, and
# reports the smallest distance to the end caps, together with the worst-case power and
# intensity the caps receive. The scattered-light wings, which reach the entrance-hole lip
# in any design, are left out:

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

# The cone design clears the caps by 50 µm in the worst case, the minimum of its
# keep-out. The re-pointed quads have used up that margin and more: their nominal axes
# already run into the caps, 16 beams fail, and up to two thousandths of the power of a
# beam is deposited on a cap.
#
# The optimizer has to see the same worst case. An [`ApertureKeepOut`](@ref) computes
# the worst-case clearance of each beam from the rim of its entrance hole with the same
# envelope and error set, smoothly enough to differentiate. The objective adds a penalty
# when the clearance falls below a minimum, here 10 µm, with the weight given beside the
# keep-out, here 10³. On the cone design the keep-out agrees with the clearance check:

keepout = ApertureKeepOut(target; peak_fraction = 0.01, minimum = 0.01)
@printf("worst-case clearance from the keep-out %.3f mm, from clearance %.3f mm\n",
        minimum(aperture_clearance(keepout, designed)), review_design.worst)

second_try = optimize_pointing(repoint, asymmetry_objective(; goals..., keepout = keepout => 1e3); x0,
                               lower, upper, iterations = 20)
repointed = evaluate(repoint, second_try.x)
c_repointed = flux_ylm(repointed; lmax = 4)
show_modes("re-pointed, keep-out", c_repointed)
review_line("re-pointed, keep-out", cap_review(second_try.beams))

# Within the clearance the re-pointing still lowers ``\epsilon_2`` and ``\epsilon_4`` by
# about a fifth and halves ``\epsilon_3``, at the drive of the cone design. The
# worst-case clearance comes out at a few micrometers, short of the 10 µm minimum: the
# penalty is soft. These two runs stop at a fixed number of iterations, so the last digits
# of their modes depend on rounding. The maps below show the flux on the capsule before
# and after re-pointing, and the change:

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
# The optimizer worked through the deposition operator and the linear flux response.
# [`raytrace_deposition`](@ref) recomputes the deposition of the re-pointed quads by
# tracing rays from each spot through its f-cone, and [`solve`](@ref) recomputes the
# radiosity directly:

capsule = elements(target, :capsule)
traced = raytrace_deposition(target, second_try.beams; nspot = 61)
H = solve(scenario.model, traced).H[capsule]
show_modes("re-pointed, ray-traced", ylm_weights(target, capsule; lmax = 4) * H)

# ## Re-pointing within limits
#
# The objective above weighs the modes against one another and the drive by hand-set
# weights. A design review states limits instead: every mode within a tolerance of a
# round drive, the laser irradiance on the wall no higher than under the cone design, and
# within those limits as much drive as possible.
#
# The first limit is a gate per degree on the departure from the round shape,
# ``\delta_l = \sqrt{(2l+1)\sum_m (c_{lm}/c_{00} - c^{\circ}_{lm}/c^{\circ}_{00})^2}``
# ([`mode_departure`](@ref)), which from a round shape is ``\epsilon_l`` itself.
# [`mode_uncertainty`](@ref) gives the rms amplitude that random pointing errors of 50 µm
# per quad leave in each degree, and [`mode_gate`](@ref) turns it into the gate
# ``\sqrt{2l+1}`` times that rms. Asymmetry below that floor cannot be told apart from the
# noise of beam-to-beam pointing. The gate is still a lower bound: the delivery of the
# laser and the hohlraum plasma move the shape from shot to shot by more, in ways a
# view-factor model does not quantify. The usual gate is a tolerance per degree in
# physical units, a choice of the design (the last section); the floor is used here as
# the strictest case. The second limit is a ceiling on the laser irradiance over the wall
# elements ([`irradiance_ceiling`](@ref)): a hot spot on the gold drives the wall plasma
# inward. The peak under the cone design serves as the limit, an engineering choice; no
# published criterion sets it. The peak over the elements ([`peak_irradiance`](@ref)) has
# a kink wherever the hottest element changes, so the optimizer works on a smooth
# stand-in, the area-weighted 64-norm of the irradiance ([`irradiance_norm`](@ref)),
# scaled to equal the peak at the reference. Once a run has converged on the stand-in, the
# ceiling compares the peak itself with the limit and lowers the working limit of the
# stand-in while the peak exceeds it (`exact = true`, its default).

noise = mode_uncertainty(scenario, designed; pointing = 0.05, lmax = 4)
gates = mode_gate(round_drive, noise)
ceiling = irradiance_ceiling(reference, :wall)
@printf("gates for l = 1–4 (%%): %s, or %.0f km/s of hot-spot velocity at l = 1\n",
        join((@sprintf("%.3f", 100g) for g in gates.limit), ", "), 100 * 100 * gates.limit[1])
check_constraints(evaluate(repoint, x0), (ceiling, gates))

# The cone design is outside the gates at ``l = 2``, by a factor of almost two, and at
# ``l = 4``, where pointing noise feeds little and the gate is tight, by a factor of
# seven; the hottest wall element is at the ceiling by construction.
#
# [`optimize_pointing`](@ref) takes the limits as `constraints`. It handles them by an
# augmented Lagrangian: a sequence of L-BFGS-B runs on the objective plus
# multiplier-weighted terms, each run started where the last ended, with the multipliers
# updated in between until every limit is met. The objective is the drive
# ([`drive_objective`](@ref)), with the usual penalties on light clipped by the
# entrance holes.

most_drive = drive_objective(; drive = mean_flux(reference))
limited = optimize_pointing(repoint, most_drive; x0, lower, upper, constraints = (ceiling, gates),
                            iterations = 1000, evaluations = 3000)

# One call from the start meets every gate and the ceiling. The start violates the gates,
# so the run first searches for a design within the limits by minimizing only the
# violations (phase 1, `phase1` on by default) and starts its main run there. The table
# lists the value of each limit, its normalized excess and its multiplier; the outcome
# records that the run converged with every constraint met inside the box. The multipliers
# are those that best satisfy stationarity at the design, and the stationarity line gives
# the residual they leave.
#
# The same limits as penalty terms are what a hand-written objective would add: 100
# times the squared excess of each degree over its gate and of the irradiance over the
# ceiling, with a small reward, 0.01 times the squared ratio of each degree to its gate, for
# symmetry inside the gates.

function penalized(ev)
    J = most_drive(ev)
    ratio = mode_departure(ev, round_drive) ./ gates.limit
    J += sum(100 * max(0, r^2 - 1)^2 + 0.01 * r^2 for r in ratio)
    excess = ceiling.f(ev) / only(ceiling.limit) - 1
    return J + 100 * max(0, excess)^2
end
by_penalty = optimize_pointing(repoint, penalized; x0, lower, upper, iterations = 1000, evaluations = 3000)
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
# terms keep rewarding symmetry inside the gates, beyond what the limits require, and pay
# for it with drive: every degree ends far inside its gate and a quarter of a percent of
# the drive is given up.
# With the limits as constraints the binding gates, ``l = 2`` and ``l = 4``, end at their
# limits, with 0.4% more drive than the cone design. The drive is nearly flat along the
# limits, so where such a run ends in that family of designs, and with it the departures
# of the gates that do not bind, can depend on its path, down to rounding; its drive is
# the well-determined part.

# ## A pointing design, end to end
#
# The design within limits meets the shape and wall-irradiance limits, but no limit in its
# run covered the end caps. The clearance check shows what that run left unconstrained:

review_line("within limits", cap_review(limited.beams))

# The beams run into the caps. A design repeats the run with every limit a review checks,
# on the parameters the design may change, in two stages: the quads first, then each of
# their beams.
#
# ### The parameters
#
# Every quad may move by up to 0.3 mm as before, and the power of each cone may fall by up
# to 20% but not rise above that of the cone design, taken as the limit of the laser.
# [`PowerScales`](@ref) adds a power scale per cone after the pointing parameters. With
# `relative = true` the parameters of each quad are shifts from its present aim.
# [`remake`](@ref) puts the composed parameterization in the scenario and reuses its
# deposition operator, since the beams enter through the same ports.

by_quad = GroupPointing(designed; by = :quad, fields = (:phi, :z), relative = true)
scaled = remake(repoint; parameterization = PowerScales(by_quad))
lower_s, upper_s = bounds(scaled.param; phi = 0.3, z = 0.3, scale = 0.2, scale_max = 1.0)
println(nparams(scaled.param), " free parameters, ending ", join(parameter_names(scaled.param)[end-4:end], ", "))

# ### The limits
#
# The design has four limits: the gates and the wall-irradiance ceiling above, a keep-out
# from the end caps, and a ceiling on the light the caps receive. The cap keep-out of the
# cone tuning returns as a constraint, here with a minimum of 30 µm and the 1% contour,
# with one component and one multiplier per beam. The cone design, tuned to 50 µm, starts
# inside it.
# The keep-out checks the 1% contour; [`light_ceiling`](@ref) bounds all the nominal light
# on the caps, the wings of the spots included ([`light_fraction`](@ref), absorbed plus
# striking their outside), here at 10⁻⁵ of the delivered power. On the cone design the
# keep-out and the clearance check agree:

cap_keepout = HardwareKeepOut(target, (:cap_top, :cap_bottom); targets = (:wall, :capsule),
                              peak_fraction = 0.01, minimum = 0.03)
@printf("worst-case clearance from the caps: keep-out %.4f mm, clearance check %.4f mm\n",
        minimum(hardware_clearance(cap_keepout, designed)), review_design.worst)
limits = (ceiling, gates, clearance_floor(cap_keepout), light_ceiling(1e-5, :cap_top, :cap_bottom))
stage1 = optimize_pointing(scaled, most_drive; lower = lower_s, upper = upper_s, constraints = limits,
                           iterations = 1000, evaluations = 3000)

# The run ends with every limit met. The ``l = 2`` and ``l = 4`` gates are active, and so
# is the keep-out for the quads closest to the caps (the display shows the worst of the
# rows, one per quad, each with a separate multiplier, and counts the active ones). The
# light ceiling is met with room to spare. The box is active too: three cones stay at
# their power limit, and the 30° cone gives up 15% of its power for the shape. The drive
# ends about 1% below that of the cone design: the keep-out and the power limit take back
# what the free re-pointing gained, and more.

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
# So far each quad has been one beam: one aim, one power and the deposition of its four
# beams as a single f/7.9 cone. [`nif_beams`](@ref) gives the four beams of each quad,
# each through its port at f/20.7, at the aim of the quad and with a quarter of its power.
# A scenario on them needs a deposition operator for their ports: `remake` builds one,
# given the options of the first. The polish lets each outer beam move independently by up
# to 0.1 mm, along the hohlraum axis and along the tangent of its quad (a quad is the unit
# of [`GroupPointing`](@ref)'s frame by default). [`HeldParameters`](@ref) fixes at their
# values the parameters that a predicate on their names selects, here those of the beams
# of the inner quads, whose spots set the drive at the waist and pass close to the capsule.

beams = nif_beams(stage1.beams)
inner_quads = Set(b.quad for b in designed if b.group in (:inner23, :inner30))
inner_beams = Set(b.name for b in beams if b.quad in inner_quads)
by_beam = GroupPointing(beams; by = :beam, fields = (:phi, :z), relative = true)
polish = remake(scaled; parameterization = HeldParameters(by_beam, n -> first(split(n, '.')) in inner_beams),
                deposition_kw = (; resolution = 0.6, reach = 0.5, level = 0))
polish_start = evaluate(polish, initial_parameters(polish.param))
gate_line("stage 1 on beams", polish_start)
check_constraints(polish_start, limits)

# The same aims, deposited per beam, give a slightly different drive: the four beams of a
# quad enter at angles up to a few degrees apart, each with a separate, narrower f-cone,
# and the departures move by up to a few percent of a gate, or more for those inside
# their gates: a departure that was at its gate can now exceed it slightly. The limits
# are the same objects as in the first stage. The
# components of the keep-out follow the beams of the evaluation, 192 of them now, so the
# constraints carry over unchanged. The polish starts from the aims of the first stage
# (`relative = true`, all shifts zero) with a capped budget:

lower_p, upper_p = bounds(polish.param; phi = 0.1, z = 0.1)
stage2 = optimize_pointing(polish, most_drive; lower = lower_p, upper = upper_p, constraints = limits,
                           iterations = 1000, evaluations = 120)

# ### The result
#
# The report of the run above gives the value of each constrained quantity against its
# limit, with its multiplier and status. [`pointing_summary`](@ref) puts the polished
# beams beside the beams of the cone design (`nif_beams(designed)`, matched by name): the
# aim shifts, the power and cone fraction, the least keep-out clearance against that of
# the reference, and the light clipped and missed. Together they record the design:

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
@assert ceiling.f(ev2) <= only(ceiling.limit) * 1.01   # the smooth stand-in of the ceiling
@assert peak_irradiance(ev2, :wall) <= only(ceiling.limit) * 1.01   # the peak itself
@assert polished_review.fail == 0 && polished_review.worst > 0

# The polish brings the departures back within the gates, at the same drive. It stops at
# its budget; a run stopped by its budget with a limit beyond its tolerance returns its
# design of least violation, its best design within every limit (`least_violation` in the
# result). The budget is kept small to keep the tutorial short; a design to hand off runs
# to convergence. The clearance check confirms the keep-out on the worst case: no beam
# fails.
#
# Each stage was one call of [`optimize_pointing`](@ref) on exported names: a
# parameterization, its box and the limits, with the scenario of the second stage built by
# `remake` on the beams of the first stage. Both results stay at hand for a report or a
# further stage.

# ## A tolerance in physical units
#
# The gates above sit at the floor of beam-to-beam pointing noise, the strictest case. A
# design states a tolerance per degree instead, a choice made for the design and best
# stated in terms of the implosion. For mode 1 that is the hot-spot velocity: at
# 100 km/s per percent, a tolerance of 25 km/s is 0.25% in ``\epsilon_1``. For ``l = 2``,
# 0.5% in ``P_2/P_0`` is the repeat uncertainty of the modeling for one ignition design
# (research notes, "Drive asymmetry inferred from post-shot capsule simulations"). Degrees
# 3 and 4 have no published number; here, as an example, they are held to 0.3%.
# [`shift_objective`](@ref), the mean squared aim shift from the start, with the ceiling
# and the keep-out from the end caps as further constraints, gives the least re-pointing
# of the cone design that meets the tolerance, in one call:

tolerance = mode_gate(round_drive, [0.0025, 0.005, 0.003, 0.003])
smallest = optimize_pointing(repoint, shift_objective(repoint); x0, lower, upper,
                             constraints = (ceiling, tolerance, clearance_floor(cap_keepout)),
                             iterations = 1000, evaluations = 3000)
smallest_summary = pointing_summary(repoint, smallest; keepout = cap_keepout, drive_reference = round_drive)

#-

@assert smallest.outcome in (:interior, :box) && all(r -> r.status !== :violated, smallest.constraints)
@assert sqrt(smallest.value) ≈ smallest_summary.shift_rms
@printf("hot-spot velocity from the l = 1 tolerance: %.0f km/s\n",
        100 * 100 * only(filter(r -> r.name == "mode_gate[l = 1]", smallest.constraints)).limit)

# The cone design is outside the tolerance at ``l = 2`` and ``l = 4``. The least
# re-pointing brings both to the tolerance and leaves the other degrees inside it, with
# the quads moved by about 70 µm rms and the keep-out active for half of them. The floor
# of pointing noise is what made the earlier stages work hard: against the floor,
# ``l = 2`` is held to 0.3% and ``l = 4`` to 0.06%, a fraction of what anything but the
# pointing noise would let a shot reproduce. A design is judged on both: the floor marks
# the asymmetry that can be told apart from the noise of the beams, and the tolerance
# marks the asymmetry that matters to the implosion.

# ## What this checks
#
# - The cone tuning converges (asserted), with the cap keep-out as a constraint, so every
#   later stage starts from a design that does not depend on where a run was stopped.
#   The same design results with bounds checking on, which changes the rounding.
# - The NIF ports have the symmetry ``D_2`` and no more, and every harmonic that
#   ``D_2`` forbids vanishes from the computed drive of the cone design within round-off.
# - A power error on any quad of a ``D_2`` set of four gives modes of the same size, as
#   the symmetry requires (asserted), and the same error on all four has no mode 1.
# - Three routes to the drive of one cone agree within round-off: a scenario on its quads,
#   the full scenario with the other quads at zero power, and the influence matrix.
# - The power balance from the pseudoinverse and from the automatic-differentiation
#   optimizer agree, as they must for a linear least-squares problem solved from the
#   same start.
# - The worst-case clearance from the aperture keep-out and from the cap keep-out agrees
#   with that from the clearance check on the cone design, and re-pointing against the
#   keep-out passes that check.
# - The re-pointed drive, recomputed by ray tracing and a direct radiosity solve,
#   reproduces the modes from the optimizer.
# - Re-pointing within limits meets every gate and the ceiling in one call (asserted, with
#   no constraint violated, the run converged and the peak over the wall elements within
#   0.1% of the ceiling or below it). In its closed-form test (`test/constraints.jl`),
#   with the coefficients of the drive linear in the quad powers, a fit under a ceiling on
#   the total power matches the solution of the Karush–Kuhn–Tucker equations to 1e-4 and
#   its multiplier to 1e-3. On a drive-like objective linear in the powers under two
#   active ceilings, the reported multipliers match those of the closed form to 1e-3, also
#   where the estimate of the iteration has zeroed one, and a bound sensitivity matches
#   the closed form and restarts with the bound moved. The same file tests the power-mean
#   ordering of the irradiance norm, its area-mean limit at p = 1, and the gradients of
#   the constraint values against central differences.
# - The polished beams pass the clearance check with no beam failing (asserted). The
#   budget-stopped polish meets the limits it works on: the normalized violation of every
#   gate, the keep-out and the light ceiling is at most 0.01 (1% of a gate, 10 µm of the
#   keep-out), and both the smooth stand-in of the ceiling and the peak over the wall
#   elements are at most 1% over the limit (asserted). In the closed-form tests of the
#   keep-out and light constraints (`test/constraints.jl`), one free parameter, the aim of
#   the 50° cone, is pulled by the objective into the caps, and a constrained run ends
#   with the constraint active at the aim where its value reaches the limit, found by
#   bisection, to 1e-5 mm. The tests also check the values of the constraints against the
#   quantities that define them (the light on the caps against `component_power` to
#   1e-12) and their gradients against central differences to 1e-6.
# - The least re-pointing within the tolerance meets the tolerance, the ceiling and the
#   keep-out, and converges (asserted, with no constraint violated), and the square root of
#   its objective equals the rms aim shift of the summary, computed from the aims directly
#   (asserted). The closed-form test of the objective (`test/pointing_summary.jl`) checks
#   the least weighted re-pointing for one linear constraint against its solution in
#   closed form, to 1e-5 mm.
