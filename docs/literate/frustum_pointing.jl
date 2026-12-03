# # Pointing a frustraum from a cylinder pointing
#
# Hohlraums are not always cylinders. A frustraum is made of two conical frusta joined at
# the equator of the capsule, wide at the waist and narrow at the entrance holes (Amendt
# et al., Phys. Plasmas 26, 082707 (2019); Baker et al., Phys. Plasmas 30, 092708
# (2023)). Other designs bulge at the waist or are built in sections of different radii.
# Each new shape needs a starting pointing, and a pointing tuned on a cylinder is the
# usual place to start. Its aim points cannot be copied unchanged. The beams enter through
# holes of the same size, but the wall lies at another radius and another angle, and a
# different length moves the holes.
#
# In this tutorial a cone pointing is carried from a cylinder to a frustraum by one
# geometric rule. The spot of each cone is placed at the same fraction of the half-length
# of the hohlraum, as long as the beams stay as far from the rim of the entrance hole as
# on the cylinder. Under this rule the mean height of the laser power of each cone on the
# wall, relative to the half-length, is unchanged, and that height sets the low-order
# symmetry of the drive to first order. The rule needs only the beam geometry, the
# deposition and the hole, so it applies to any wall profile that [`hohlraum`](@ref)
# accepts as a [`HohlraumProfile`](@ref). The result is a derived engineering default for
# a first design, to be tuned afterwards. It is not a facility or shot pointing. The
# desktop application uses it for the frustraum starter (research notes, "Frustraum cone
# pointing: derived").

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2.5)

# ## Two hohlraums
#
# The cylinder is 10.1 mm long and 5.75 mm in diameter, with entrance holes (LEHs) of
# 1.55 mm radius and a capsule of 0.9 mm radius. The frustraum has the dimensions stated
# by Baker et al. (2023), 12.24 mm long and 9.76 mm in diameter at the waist, with 23°
# wall angles and holes 3.1 mm in diameter, around a capsule of 1.2 mm inner radius with
# an 81 µm shell (1.281 mm outer radius).
# The paper does not state the reference of the wall angle. Measured from the axis, the
# angle gives an end radius of 4.88 − 6.12 tan 23° = 2.282 mm (research notes, "Hohlraum
# profiles: frustraums and multi-section walls"). [`frustraum_profile`](@ref) gives the
# profile, and each frustum of the wall is meshed on the exact conical surface. Both walls
# are meshed at 0.2 mm, with the default gold wall and ablator capsule.

const Lc, Lf = 10.1, 12.24
cyl = hohlraum(length = Lc, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9, h = 0.2)
profile = frustraum_profile(length = Lf, waist_radius = 4.88, end_radius = 2.282)
fr = hohlraum(; profile, leh_radius = 1.55, capsule_radius = 1.281, h = 0.2)
wall_area(t) = sum(t.elem_area[elements(t, :wall, :cap_top, :cap_bottom)])
@printf("cylinder:  %5d elements, wall and caps %.1f mm²\n", nelements(cyl), wall_area(cyl))
@printf("frustraum: %5d elements, wall and caps %.1f mm²\n", nelements(fr), wall_area(fr))

# ## The cylinder pointing
#
# The cylinder pointing is the illustrative example pointing of the other tutorials
# (research notes, "Example NIF cone pointing: unsourced"), and no shot fielded it. Each
# cone is aimed in the axis plane of its port, at a height ``z`` above the waist and an
# offset ``r`` toward the azimuth of the port (negative values lie across the axis).
# [`GroupPointing`](@ref) with the fields `(:z, :r)` applies one aim per cone and mirrors
# it into the lower hemisphere. The target and the ports are symmetric about the waist,
# so only the quads of the upper hemisphere enter the derivation.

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
# The spot centroid of a cone is the power-weighted mean height of the laser power that
# its quads deposit on the wall. Its fraction is that height over the half-length. Light
# that crosses the axis is absorbed in the other half of the hohlraum, at a negative
# fraction. The bisection below evaluates many pointings, so the deposition comes from
# the [`DepositionOperator`](@ref) of each target, built once for the ports of the upper
# quads and valid for every aim.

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

# ## The clearance of the entrance hole
#
# [`ApertureKeepOut`](@ref) measures how close each beam comes to the rim of the entrance
# hole, on the worst case, as a shot review judges it. The beam envelope is the
# best-focus contour at 1% of the peak, grown by the f-cone. The clearance is the
# smallest distance of the envelope from the rim, less 75 µm of transverse error (50 µm
# of pointing and 25 µm of target offset) and the ±1 mm focus error. The smallest
# clearance of the cylinder pointing is the margin that the frustraum pointing must keep.

kc, kf = ApertureKeepOut(cyl), ApertureKeepOut(fr)
clearance_of(k, beams, c) = minimum(aperture_clearance(k, [b for b in beams if b.group === c]))
margin = minimum(clearance_of(kc, bc, c) for c in CONES)
for c in CONES
    @printf("%-8s cylinder clearance %.4f mm\n", c, clearance_of(kc, bc, c))
end

# ## Carrying each cone over
#
# The port fixes the direction of a beam, so one number sets the line of each cone
# through the hole. That number is the crossing ``r_0`` of the axis with the plane of the
# hole, toward the port azimuth. The aim, the best focus, stays at the axial distance of
# the cylinder aim from the hole, so the spot size where the beam passes the hole is the
# same as on the cylinder. For each cone, a bisection on ``r_0`` matches the frustraum
# fraction to the cylinder fraction. Where that line would come closer to the rim than
# the margin, ``r_0`` stops at the margin instead, on the side toward the cylinder
# fraction. The aims are rounded to 0.01 mm.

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

# The outer aims move up by the difference of the half-lengths, with almost the same
# line. The inner cones cannot reach the cylinder fractions. On the frustraum the 23.5°
# beams run nearly parallel to the 23° wall of the upper half, so they cross the waist and
# are absorbed in the lower half. Holding the cylinder fraction would take a crossing
# near the rim. Both inner cones and the 44.5° cone therefore stop at the margin.
#
# The figure shows each pointing in the axis plane of each cone. A line is the axis of
# one quad of the cone, from above the hole to the wall, and the dot is the spot centroid
# of the cone on the wall.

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
# The bisection used the deposition operator. [`raytrace_deposition`](@ref) is the
# independent reference. It samples each spot on a 121 × 121 grid of best-focus points,
# launches each point along 13 f-cone directions, and stops every ray on the first surface
# in its path. The table lists the fractions from the ray trace, the difference of the
# operator from it, and the share of the power of each cone deposited on the wall.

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

# The 50° cone sits at the cylinder fraction, and the 44.5° cone within 0.005 of it
# (0.03 mm along the wall). The inner spots lie 0.11 and 0.18 of the half-length farther
# past the waist than on the cylinder. The operator agrees with the ray trace to 5×10⁻⁵
# of the half-length, and every cone deposits all of its power on the wall.
#
# The derived 50° aim, ``z`` = 6.08 mm, lies within the 5.99–6.19 mm of the 50° pointing
# that Baker et al. (2023, Fig. 3(b)) report for their frustraum shots, and the 44.5° aim
# lies farther from the capsule than the 50° aim, as their text states. The derivation
# used neither. The inner-cone pointing of those shots is not public.
#
# ## The clearance, three ways
#
# The keep-out above is a smooth function of the aims, made for optimization. A shot
# review checks a pointing with [`clearance`](@ref), which grows the envelope of each beam
# by the same error set and measures the distance to the hardware meshes. The hardware
# here is the pair of end caps of the frustraum, and the wings are left out so that the
# envelope is the same as that of the keep-out. The ray trace gives the third view, the
# nominal laser power on the caps, on either side.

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

# The two clearances agree within 3 µm on every cone, the agreement that the
# [`ApertureKeepOut`](@ref) documentation gives. Even on the worst case of the error set,
# at most about 10⁻⁶ TW of a cone reaches the caps.
#
# ## The wall deposition along the hohlraum
#
# The rule matches one number per cone, the centroid. The deposited power per unit
# height, summed around the wall, shows the footprint behind that number. Each wall
# element contributes a Gaussian of width 0.03 of the half-length at its height, which
# smooths the steps of the mesh rows.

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

# The centroids match, but the footprints change shape with the angle at which the beams
# meet the wall. A beam of cone angle θ meets the cylinder wall at 90° − θ from the wall
# normal. On the frustraum the upper half of the wall leans 23° over the outer beams, which
# meet it at 90° − θ + 23° (63° for the 50° cone, against 40°), so the outer footprints are
# broader and lower. The inner beams meet the lower half at 90° − θ − 23° (43° for the
# 23.5° cone, against 66°), so the inner footprints are narrower.
#
# ## Drive and capsule symmetry
#
# With all 48 quads at 8 TW and the default materials (a gold wall of albedo 0.8 and
# conversion 0.9, and an ablator capsule), [`RadiationModel`](@ref) and [`solve`](@ref)
# give the x-ray drive of each hohlraum. The laser deposition is the ray trace at
# 121 × 121 points, once for the inner and once for the outer cones. The radiosity solve
# is linear in the source, so the drive at any split of the 384 TW between inner and
# outer cones is a weighted sum of the two solutions.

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

# At equal quad powers a third of the power is in the inner cones. At that split,
# [`energy_balance`](@ref) divides the x-ray source of each hohlraum between the wall and
# caps, the LEHs and the capsule. The radiation temperatures follow from the mean flux on
# the wall and on the capsule, and [`legendre_moments`](@ref) gives the asymmetry of the
# capsule flux. The last line of each block compares the sum of the inner and outer
# solutions with the solve at the full power.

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

# The frustraum spreads the same laser power over 44% more wall and cap area, so its
# radiation temperature is lower, by 20 eV on the wall. Its holes are the same size, and
# at the lower temperature they let out a smaller share of the source, 16% against 25%.
# The larger capsule absorbs 17% of the source against 12%. Both hohlraums are
# waist-hot (negative P2) at equal quad powers, the frustraum half as much.
#
# Moving power between the inner and the outer cones at a fixed total changes the
# moments linearly in the inner fraction ``f``. The inner and outer solutions are
# weighted by ``3f`` and ``\tfrac{3}{2}(1 - f)``, since each was solved with the power
# of its cones at equal quad powers.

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

# With the carried-over pointing, P2 vanishes at nearly the same split on both
# hohlraums, 0.086 and 0.078: the rule moves the balance between the cones only a little.
# Away from that split, P2 changes about half as fast with the split on the frustraum,
# consistent with its larger case-to-capsule ratio at the waist (3.8 against 3.2), which
# smooths the drive more. The P4 of the frustraum is more negative at every split, which
# the cone powers alone cannot remove. These splits belong to a static hohlraum whose
# walls do not move, with every ray absorbed where it first meets the wall and with an
# untuned example pointing. They compare the two shapes under the same assumptions and
# are not design values.
#
# ## What this checks
#
# - **The derivation.** The table of frustraum aims is the pointing of the frustraum
#   starter of the desktop application, a derived engineering default (research notes,
#   "Frustraum cone pointing: derived"). The 50° and 44.5° cones are carried over within
#   0.005 of the half-length; the inner cones and the 44.5° cone stop at the clearance
#   margin of the cylinder pointing (0.0655 mm).
# - **Deposition, against the ray trace.** The deposition operator used in the bisection
#   gives each cone fraction within 5×10⁻⁵ of the half-length of the converged ray trace
#   (121 × 121 spot points, 13 f-cone directions), and every cone deposits its power on
#   the wall to 10⁻⁶.
# - **Clearance, two methods.** The keep-out on the exact rim of the hole and
#   [`clearance`](@ref) on the cap meshes, with the same envelope and error set, agree
#   within 3 µm on every cone. The worst-case power on the caps is at most 1.2×10⁻⁶ TW per
#   quad, and the nominal ray trace puts 8×10⁻¹¹ of the 192 TW of the upper quads on them.
# - **Power balance.** In each radiation solve the x-ray power absorbed by the wall, caps
#   and capsule, the power escaping through the LEHs and the view-factor loss add up to
#   the source within 10⁻¹⁴ of it. The sum of the inner-cone and outer-cone solutions
#   matches the full solve within 3×10⁻¹⁴ of P0, so the sweep over the cone split is
#   exact.
# - **Published data, used as a check only.** The derived 50° aim lies within the range
#   of the 50° pointing of the frustraum shots of Baker et al. (2023, Fig. 3(b)), and the
#   44.5° aim lies farther from the capsule, as their text states. Neither was a target of
#   the derivation.
