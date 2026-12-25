# # Pointing a frustraum from a cylinder pointing
#
# Hohlraums are not always cylinders. A frustraum consists of two conical frusta joined at
# the capsule equator, wide at the waist and narrow at the laser entrance holes (Amendt
# et al., Phys. Plasmas 26, 082707 (2019); Baker et al., Phys. Plasmas 30, 092708
# (2023)). Other designs bulge at the waist or join sections with different radii. Each
# new shape needs a starting pointing, and the usual choice is a pointing already tuned
# on a cylinder.
#
# The cylinder aim points cannot be copied unchanged. The beams enter through holes of
# the same size, but the wall lies at a different radius and angle, and a different
# hohlraum length moves the holes. This tutorial carries a cone pointing from a cylinder
# to a frustraum with a single geometric rule. The rule places each cone's spot at the
# same fraction of the hohlraum half-length, as long as the beams stay as far from the
# entrance-hole rim as they do on the cylinder.
#
# Under this rule, the mean height of each cone's laser power on the wall, relative to
# the half-length, is unchanged. To first order, that height sets the low-order drive
# symmetry. The rule needs only the beam geometry, deposition, and hole, so it
# applies to any wall profile that [`hohlraum`](@ref) accepts as a
# [`HohlraumProfile`](@ref). The result is a derived engineering default for a first
# design that still needs tuning, not a facility or shot pointing. The desktop
# application uses it for the frustraum starter.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## Two hohlraums
#
# The cylinder is 10.1 mm long and 5.75 mm in diameter, with laser entrance holes (LEHs)
# of 1.55 mm radius and a capsule of 0.9 mm radius. The frustraum uses the dimensions of
# the shots with 23° walls in Baker et al. (2023). It is 12.24 mm long and 9.26 mm in
# diameter at the waist, and its holes are 3.1 mm in diameter. Its capsule has a 1.2 mm
# inner radius and an 81 µm shell, which gives a 1.281 mm outer radius.
#
# The paper lists the waist diameter of 9.26 mm in its Fig. 5, and the end radius of
# 2.10 mm is read from Fig. 3(a). These radii correspond to a wall angle of 22.5° from the
# axis, which agrees with the stated 23° within the accuracy of the figure. The text also
# states a diameter of 9.76 mm, which matches the frustraum with 25° walls in Fig. 4(a).
# [`frustraum_profile`](@ref) returns the profile, and `hohlraum` meshes each wall
# frustum on the exact conical surface. Both hohlraums are meshed at 0.2 mm and use the
# default gold wall and ablator capsule. The output below lists the element count and
# the combined wall and cap area for each hohlraum.

const Lc, Lf = 10.1, 12.24
cyl = hohlraum(length = Lc, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9, h = 0.2)
profile = frustraum_profile(length = Lf, waist_radius = 4.63, end_radius = 2.10)
fr = hohlraum(; profile, leh_radius = 1.55, capsule_radius = 1.281, h = 0.2)
wall_area(t) = sum(t.elem_area[elements(t, :wall, :cap_top, :cap_bottom)])
@printf("cylinder:  %5d elements, wall and caps %.1f mm²\n", nelements(cyl), wall_area(cyl))
@printf("frustraum: %5d elements, wall and caps %.1f mm²\n", nelements(fr), wall_area(fr))

# ## The cylinder pointing
#
# The cylinder pointing is the illustrative example pointing from the other tutorials,
# and no shot fielded it. Each cone is aimed in its port plane, the plane that contains
# the hohlraum axis and the port. The aim lies at a height ``z`` above the waist and an
# offset ``r`` toward the port azimuth, and negative offsets lie across the axis.
# [`GroupPointing`](@ref) with the fields `(:z, :r)` applies one aim per cone and mirrors
# it into the lower hemisphere. Because the target and the ports are symmetric about the
# waist, the derivation uses only the upper-hemisphere quads.

const CONES = (:inner23, :inner30, :outer44, :outer50)
const CYL = Dict(:inner23 => (3.09, -1.09), :inner30 => (3.63, -0.60),
                 :outer44 => (5.20, 0.0), :outer50 => (5.01, 0.0))
quads = nif_quads(power = 8.0)
upper = [b for b in quads if b.port[3] > 0]
function pointed(tab, beams = upper)
    p = GroupPointing(beams; fields = (:z, :r))
    return apply(p, parameters(p; (k => (z = tab[k][1], r = tab[k][2]) for k in CONES)...))
end
cone_angle = Dict(c => port_angles(first(b for b in upper if b.group === c))[1] for c in CONES)
bc = pointed(CYL)
nothing #hide

# ## The spot position of a cone
#
# A cone's spot centroid is the power-weighted mean height of the laser power that its
# quads deposit on the wall, and its spot fraction is that height divided by the
# half-length. Light that crosses the axis is absorbed in the other half of the hohlraum
# and contributes a negative fraction. The bisection below evaluates many pointings,
# so each target's deposition comes from a [`DepositionOperator`](@ref). The operator is
# built once for the upper-quad ports and is valid for every aim. The output below lists
# the cylinder spot fractions, which the frustraum pointing must reproduce.

function fraction(t, deposition, beams, cone, halfL)
    d = deposition([remake(b; power = b.group === cone ? b.power : 0.0) for b in beams])
    w = elements(t, :wall)
    P = d.element[w]
    return (fraction = sum(P .* [t.elem_centroid[e][3] for e in w]) / sum(P) / halfL,
            wall_share = sum(P) / sum(b.power for b in beams if b.group === cone))
end
opc, opf = DepositionOperator(cyl, upper), DepositionOperator(fr, upper)
want = Dict(c => fraction(cyl, b -> deposit(opc, b), bc, c, Lc / 2).fraction for c in CONES)
for c in CONES
    @printf("%-8s spot centroid at %+.4f of the half-length\n", c, want[c])
end

# ## Entrance-hole clearance
#
# [`ApertureKeepOut`](@ref) measures each beam's closest approach to the entrance-hole
# rim in the worst case, the same way a shot review evaluates it. The beam envelope is
# the best-focus contour at 1% of the peak, grown by the f-cone. The clearance is the
# smallest distance from the envelope to the rim, minus a 75 µm transverse error and the
# ±1 mm focus error. The transverse error combines 50 µm of pointing error and 25 µm of
# target offset. The smallest clearance over all cylinder cones sets the margin that the
# frustraum pointing must keep.

kc, kf = ApertureKeepOut(cyl), ApertureKeepOut(fr)
clearance_of(k, beams, c) = minimum(aperture_clearance(k, [b for b in beams if b.group === c]))
margin = minimum(clearance_of(kc, bc, c) for c in CONES)
for c in CONES
    @printf("%-8s cylinder clearance %.4f mm\n", c, clearance_of(kc, bc, c))
end

# ## Carrying each cone over
#
# The port fixes each beam's direction, so a single number sets the line along which a
# cone passes through the hole. That number is ``r_0``, the offset toward the port
# azimuth at which the beam axis crosses the hole plane. The aim point, which is the best
# focus, keeps the same axial distance from the hole as the cylinder aim. As a result,
# the spot size where the beam passes through the hole is the same as on the cylinder.
#
# For each cone, a bisection on ``r_0`` matches the frustraum fraction to the cylinder
# fraction. Where the matching line would pass closer to the rim than the margin, a second
# bisection instead places ``r_0`` at the margin, on the side toward the cylinder
# fraction. The final aims are rounded to 0.01 mm. The table below compares the cylinder
# and frustraum aims and marks the cones that stop at the margin.

aim_of(c, r0) = (za = Lf / 2 + (CYL[c][1] - Lc / 2); (za, r0 - (Lf / 2 - za) * tand(cone_angle[c])))
crossing(c) = CYL[c][2] + (Lc / 2 - CYL[c][1]) * tand(cone_angle[c])   # r₀ on the cylinder
function bisect(g, a, b)
    ga = g(a)
    while b - a > 1e-6
        m = (a + b) / 2
        gm = g(m)
        sign(gm) == sign(ga) ? (a = m; ga = gm) : (b = m)
    end
    return (a + b) / 2
end
tab = Dict(c => aim_of(c, crossing(c)) for c in CONES)
limited = Dict{Symbol,Bool}()
for c in CONES
    with(r0) = pointed(merge(tab, Dict(c => aim_of(c, r0))))
    r0 = bisect(r -> fraction(fr, b -> deposit(opf, b), with(r), c, Lf / 2).fraction - want[c], -1.5, 1.0)
    limited[c] = clearance_of(kf, with(r0), c) < margin
    if limited[c]
        r0 = bisect(r -> clearance_of(kf, with(r), c) - margin, -1.0, 0.0)
    end
    za, ra = aim_of(c, r0)
    tab[c] = (round(za; digits = 2), round(ra; digits = 2))
end
bf = pointed(tab)
println("cone      cylinder aim (z, r)   frustraum aim (z, r)   at the margin")
for c in CONES
    @printf("%-8s  (%5.2f, %5.2f)        (%5.2f, %5.2f)         %s\n", c, CYL[c]..., tab[c]...,
            limited[c] ? "yes" : "no")
end

# The outer aims move up by the half-length difference, and their lines through the hole
# shift by at most 0.15 mm. The inner cones cannot reach the cylinder fractions. On the
# frustraum, the 23.5° beams run nearly parallel to the upper wall, so they cross the
# waist and are absorbed in the lower half. Matching the cylinder fraction would require
# a crossing ``r_0`` near the rim. Both inner cones therefore stop at the margin.
#
# The figure below compares the two pointings, with each cone drawn in its port plane.
# Each line traces the axis of one quad in the cone from above the hole to the wall, and
# each dot marks the cone's spot centroid on the wall.

function wall_radius(t, z)
    t === cyl && return 2.875
    zs, rs = profile.z, profile.r
    i = clamp(searchsortedlast(zs, z), 1, length(zs) - 1)
    return rs[i] + (z - zs[i]) * (rs[i+1] - rs[i]) / (zs[i+1] - zs[i])
end
function draw_hohlraum!(ax, t, L, aims, op, beams)
    zs = range(-L / 2, L / 2; length = 101)
    R = [wall_radius(t, z) for z in zs]
    for s in (-1, 1)
        lines!(ax, s .* R, zs; color = :black)
        for e in (-1, 1)                         # the end caps, outside the holes
            lines!(ax, s .* [1.55, wall_radius(t, e * L / 2)], fill(e * L / 2, 2); color = :black)
        end
    end
    poly!(ax, Circle(Point2f(0, 0), t === cyl ? 0.9 : 1.281); color = (:gray, 0.4))
    for (i, c) in enumerate(CONES)
        za, ra = aims[c]
        p = (sind(cone_angle[c]), cosd(cone_angle[c]))    # toward the port, in the axis plane
        x(u) = (ra - u * p[1], za - u * p[2])             # u along the beam from the aim
        u0 = (za - L / 2) / p[2]                          # the plane of the hole
        u = u0
        while true                                        # to the wall, in steps of 10 µm
            (xu, zu) = x(u + 0.01)
            (abs(zu) > L / 2 || abs(xu) > wall_radius(t, zu)) && break
            u += 0.01
        end
        lines!(ax, [Point2f(x(v)...) for v in range(u0 - 1.5, u; length = 50)];
               color = Makie.wong_colors()[i], linewidth = 1.5, label = string(c))
        zc = fraction(t, b -> deposit(op, b), beams, c, L / 2).fraction * L / 2
        scatter!(ax, [sign(x(u)[1]) * wall_radius(t, zc)], [zc]; color = Makie.wong_colors()[i],
                 markersize = 11)
    end
end
fig = Figure(size = (900, 560))
ax1 = Axis(fig[1, 1]; aspect = DataAspect(), title = "cylinder", ylabel = "z (mm)",
           xlabel = "r toward the port azimuth (mm)")
ax2 = Axis(fig[1, 2]; aspect = DataAspect(), title = "frustraum", xlabel = "r toward the port azimuth (mm)")
draw_hohlraum!(ax1, cyl, Lc, CYL, opc, bc)
draw_hohlraum!(ax2, fr, Lf, tab, opf, bf)
linkyaxes!(ax1, ax2)
Legend(fig[1, 3], ax2; framevisible = false)
fig

# ## The ray-trace check
#
# The bisection relies on the deposition operator, and [`raytrace_deposition`](@ref)
# provides the independent reference. The ray trace samples each spot on a 121 × 121
# grid of best-focus points and launches a ray from each point along 16 f-cone
# directions, four in each beam of the quad. Each ray stops at the first surface in its
# path. The table below lists the ray-traced fractions on both hohlraums, the frustraum
# operator error relative to the ray trace, and each cone's wall share, the fraction of
# its power deposited on the wall.

rt(t, beams) = raytrace_deposition(t, beams; nspot = 121)
check = map(CONES) do c
    fc = fraction(cyl, b -> rt(cyl, b), [b for b in bc if b.group === c], c, Lc / 2)
    ff = fraction(fr, b -> rt(fr, b), [b for b in bf if b.group === c], c, Lf / 2)
    fo = fraction(fr, b -> deposit(opf, b), bf, c, Lf / 2)
    (; c, fc, ff, fo)
end
println("cone      cylinder  frustraum  operator − ray trace  wall share")
for k in check
    @printf("%-8s  %+.4f   %+.4f    %+.1e              %.6f\n", k.c, k.fc.fraction, k.ff.fraction,
            k.fo.fraction - k.ff.fraction, k.ff.wall_share)
end

# Both outer cones reach the cylinder fraction to within 0.001. The 23.5° and 30° spots
# lie 0.14 and 0.07 of the half-length farther past the waist than on the cylinder. The
# operator agrees with the ray trace to within 3×10⁻⁵ of the half-length, and every cone
# deposits all of its power on the wall.
#
# The derived 50° aim height, ``z`` = 6.08 mm, lies within the 5.99–6.19 mm range that
# Baker et al. (2023, Fig. 3(b)) report for the 50° pointing on their frustraum shots.
# The 44.5° aim lies farther from the capsule than the 50° aim, as their text states.
# The derivation used neither result, and the inner-cone pointing for those shots is not
# public.
#
# ## Three clearance checks
#
# The keep-out above is a smooth function of the aims, designed for optimization. Shot
# reviews check a pointing with [`clearance`](@ref), which grows each beam envelope by the
# same error set and measures the distance to the hardware meshes. Here the hardware is
# the frustraum's two end caps, and the call omits the beam wings so that the envelope
# matches the keep-out envelope. The ray trace provides the third check, the nominal
# laser power that reaches either side of the caps.

kept = [clearance_of(kf, bf, c) for c in CONES]
rep = clearance(fr, bf; targets = (:wall,), hardware = (:cap_top, :cap_bottom),
                peak_fraction = 0.01, wings = [])
cone_rows(c) = [r for r in rep.rows if r.beam in Set(b.name for b in bf if b.group === c)]
cap_power = component_power(rt(fr, bf), fr)
println("cone      keep-out (mm)  clearance (mm)  worst-case power on the caps (TW)")
for (i, c) in enumerate(CONES)
    @printf("%-8s  %.4f         %.4f          %.1e\n", c, kept[i],
            minimum(r.clearance for r in cone_rows(c)), maximum(r.power for r in cone_rows(c)))
end
@printf("ray trace at the nominal aims: %.1e TW on the caps of %.0f TW\n",
        sum(get(cap_power, k, 0.0) for k in (:cap_top, :cap_bottom, :cap_top_outside, :cap_bottom_outside)),
        sum(b.power for b in bf))

# The keep-out and `clearance` results agree within 3 µm on every cone, consistent with
# the agreement stated in the [`ApertureKeepOut`](@ref) documentation. Even in the worst
# case over the error set, at most about 3×10⁻⁷ TW from any quad reaches the caps. At
# the nominal aims, the ray trace deposits only about 2×10⁻⁹ TW on the caps.
#
# ## Wall deposition along the hohlraum
#
# The rule matches only one number per cone, the spot centroid. The deposited power per
# unit height, summed around the wall, shows the footprint behind that number. The
# `along` function below spreads each wall element's ray-traced power as a Gaussian
# centered at the element height, with a width of 0.03 of the half-length. This
# smoothing removes the steps between mesh rows.

function along(t, beams, c, halfL; x = range(-1, 1; length = 401), σ = 0.03)
    d = rt(t, [b for b in beams if b.group === c])
    P = sum(b.power for b in beams if b.group === c)
    y = zeros(length(x))
    for e in elements(t, :wall)
        ze = t.elem_centroid[e][3] / halfL
        y .+= d.element[e] / P .* exp.(-((x .- ze) ./ σ) .^ 2 ./ 2) ./ (σ * sqrt(2π))
    end
    return x, y
end
fig = Figure(size = (820, 440))
ax = Axis(fig[1, 1]; xlabel = "height over the half-length",
          ylabel = "power per unit height (cone power)")
for (i, c) in enumerate(CONES)
    lines!(ax, along(cyl, bc, c, Lc / 2)...; color = Makie.wong_colors()[i], label = "$c, cylinder")
    lines!(ax, along(fr, bf, c, Lf / 2)...; color = Makie.wong_colors()[i], linestyle = :dash,
           label = "$c, frustraum")
end
Legend(fig[1, 2], ax; framevisible = false, labelsize = 12)
fig

# The outer centroids match, but the footprint shape depends on the angle at which the
# beams strike the wall. A beam with cone angle θ strikes the cylinder wall at 90° − θ
# from the wall normal. On the frustraum, the upper wall leans 22.5° over the outer beams,
# which therefore strike it at 90° − θ + 22.5°. For the 50° cone this angle is about 62°,
# compared with 40° on the cylinder, so the outer footprints are broader and lower. The
# inner beams strike the lower wall at 90° − θ − 22.5°, which is 44° for the 23.5° cone
# compared with 66°, so the inner footprints are narrower.
#
# ## Drive and capsule symmetry
#
# With all 48 quads at 8 TW and the default materials, [`RadiationModel`](@ref) and
# [`solve`](@ref) compute each hohlraum's x-ray drive. The default materials are a gold
# wall with albedo 0.8 and conversion 0.9, and an ablator capsule. The `drive` function
# below ray-traces the laser deposition at 121 × 121 spot points twice, once for the
# inner cones and once for the outer cones. Because the radiosity solve is linear in the
# source, the drive for any split of the 384 TW between inner and outer cones is a
# weighted sum of the two solutions.

is_inner(b) = b.group in (:inner23, :inner30)
function drive(t, tab)
    beams = pointed(tab, quads)
    model = RadiationModel(t)
    inner = solve(model, rt(t, [remake(b; power = is_inner(b) ? b.power : 0.0) for b in beams]))
    outer = solve(model, rt(t, [remake(b; power = is_inner(b) ? 0.0 : b.power) for b in beams]))
    return (; t, model, beams, inner, outer)
end
dc, df = drive(cyl, CYL), drive(fr, tab)
nothing #hide

# At equal quad powers, the inner cones carry a third of the total power. At that split,
# [`energy_balance`](@ref) divides each hohlraum's x-ray source among the wall and caps,
# the LEHs, and the capsule. The radiation temperatures follow from the mean flux on the
# wall and on the capsule, and [`legendre_moments`](@ref) returns the capsule-flux
# asymmetry. The last line of each output block compares the sum of the inner and outer
# solutions with the full-power solve.

capsule_moments(d, H) = legendre_moments(H, d.t, elements(d.t, :capsule); lmax = 4)
for (name, d) in (("cylinder", dc), ("frustraum", df))
    sol = solve(d.model, rt(d.t, d.beams))
    b = energy_balance(sol)
    a = capsule_moments(d, sol.H)
    S = b.source
    @printf("%-9s x-ray source %.1f TW: wall and caps %.3f, LEHs %.3f, capsule %.3f, unbalanced %.0e\n",
            name, S, (b.absorbed[:wall] + b.absorbed[:cap_top] + b.absorbed[:cap_bottom]) / S,
            (b.escaped[:leh_top] + b.escaped[:leh_bottom]) / S, b.absorbed[:capsule] / S,
            (S - sum(values(b.absorbed)) - sum(values(b.escaped)) - b.lost) / S)
    @printf("          Tr wall %.1f eV, capsule %.1f eV; P2/P0 %+.4f, P4/P0 %+.4f\n",
            wall_temperature(sol, :wall, :cap_top, :cap_bottom), radiation_temperature(a[1]),
            a[3] / a[1], a[5] / a[1])
    lin = capsule_moments(d, d.inner.H .+ d.outer.H)
    @printf("          inner + outer solutions against the full solve: %.1e of P0\n",
            maximum(abs.(lin .- a)) / a[1])
end

# The frustraum spreads the same laser power over 33% more wall and cap area, so its
# radiation temperature is lower, by 17 eV on the wall. Its LEHs are the same size, and
# at the lower temperature a smaller share of the source escapes through them, 17%
# compared with 25%. The larger frustraum capsule absorbs 18% of the source, compared
# with 12%. At equal quad powers, both hohlraums are waist-hot, with negative P2, and
# the frustraum asymmetry is half as large.
#
# Shifting power between the inner and outer cones at a fixed total changes the moments
# linearly in the inner fraction ``f``. The sweep weights the inner solution by ``3f``
# and the outer solution by ``\tfrac{3}{2}(1 - f)``. These weights hold because each
# solution was computed at equal quad powers, which put a third of the total power in
# the inner cones and two thirds in the outer cones. The figure below plots the capsule
# P2/P0 and P4/P0 against ``f``, with a dashed line at the equal-power split.

fs = range(0.0, 0.5; length = 51)
function swept(d)
    ai, ao = capsule_moments(d, d.inner.H), capsule_moments(d, d.outer.H)
    a = [3f .* ai .+ 1.5(1 - f) .* ao for f in fs]
    return (P2 = [x[3] / x[1] for x in a], P4 = [x[5] / x[1] for x in a],
            f0 = 1.5ao[3] / (1.5ao[3] - 3ai[3]))
end
sc, sf = swept(dc), swept(df)
fig = Figure(size = (820, 480))
ax1 = Axis(fig[1, 1]; ylabel = "capsule P2/P0", xticklabelsvisible = false)
ax2 = Axis(fig[2, 1]; xlabel = "inner-cone fraction of the laser power", ylabel = "capsule P4/P0")
for (s, name, color) in ((sc, "cylinder", Makie.wong_colors()[1]), (sf, "frustraum", Makie.wong_colors()[2]))
    lines!(ax1, fs, s.P2; color, label = name)
    lines!(ax2, fs, s.P4; color)
end
for a in (ax1, ax2)
    hlines!(a, [0.0]; color = :gray60, linewidth = 1)
    vlines!(a, [1 / 3]; color = :gray60, linewidth = 1, linestyle = :dash)
end
axislegend(ax1; position = :lb, framevisible = false)
linkxaxes!(ax1, ax2)
fig

#-

@printf("P2 = 0 at an inner fraction of %.3f (cylinder) and %.3f (frustraum)\n", sc.f0, sf.f0)

# With the carried-over pointing, P2 vanishes at an inner fraction of 0.082 on the cylinder
# and 0.144 on the frustraum. Without inner-cone power, the two hohlraums have nearly the
# same P2, as the matched outer spot heights suggest. The frustraum P2 changes about two
# thirds as fast with the split, so it vanishes at a larger inner fraction. The slower
# change is consistent with the larger case-to-capsule
# ratio at the frustraum waist, 3.6 compared with 3.2, which smooths the drive more, and
# with inner spots that lie farther from the waist.
#
# The frustraum P4 is more negative at every split, and the cone powers alone cannot
# remove it. These splits come from a static hohlraum whose walls do not move, and every
# ray is absorbed where it first strikes the wall. The pointing is also an untuned
# example. The splits therefore compare the two shapes under the same assumptions and
# are not design values.
#
# ## What this checks
#
# - **The derivation.** The table of frustraum aims is the pointing that the desktop
#   application uses for its frustraum starter, a derived engineering default. The 50°
#   and 44.5° cones are carried over to within 0.001 of the half-length. The inner cones
#   stop at the cylinder clearance margin, 0.0655 mm.
# - **Deposition against the ray trace.** The deposition operator used in the bisection
#   matches each cone fraction from the converged ray trace to within 3×10⁻⁵ of the
#   half-length. The ray trace uses 121 × 121 spot points and 16 f-cone directions. Every
#   cone deposits its full power on the wall to within 10⁻⁶.
# - **Clearance by two methods.** The keep-out on the exact hole rim and
#   [`clearance`](@ref) on the cap meshes use the same envelope and error set, and they
#   agree within 3 µm on every cone. The worst-case power on the caps is at most
#   3.3×10⁻⁷ TW per quad. At the nominal aims, the ray trace deposits 2×10⁻⁹ TW of the
#   192 TW from the upper quads on the caps.
# - **Power balance.** In each radiation solve, the x-ray power balance closes to within
#   10⁻¹⁴ of the source. The balance counts wall, cap, and capsule absorption, LEH
#   escape, and the view-factor loss. The sum of the inner-cone and outer-cone solutions
#   matches the full solve within 3×10⁻¹⁴ of P0, so the sweep over the cone split is
#   exact.
# - **Published data as a check only.** The derived 50° aim lies within the 50° pointing
#   range that Baker et al. (2023, Fig. 3(b)) report for their frustraum shots. The
#   44.5° aim lies farther from the capsule, as their text states. The derivation used
#   neither result as a target.
