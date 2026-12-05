# # Laser spot on a foil
#
# A phase plate placed in front of a high-power laser's focusing lens splits the beam into
# many small, mutually phased beamlets. Each beamlet illuminates the entire focal region, so
# their speckle-averaged sum forms a smooth spot whose shape depends on the plate rather
# than on beam aberrations. Continuous phase plates on NIF and distributed phase plates on
# OMEGA produce flat-topped spots that are elliptical or round, and an elliptical
# super-Gaussian describes them well. A foil placed in such a beam, as in an area
# backlighter, absorbs the spot's power distribution as projected onto the foil surface.
#
# The total power, the spot growth away from best focus, and the footprint stretch at
# oblique incidence each have an exact form. This tutorial computes the foil deposition
# with both Briareus deposition methods and compares each property with its exact value.
# It introduces beams, spot profiles, the deposition operator, the reference ray trace, and
# rendered images.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## The spot and its defocus
#
# A spot with semi-axes ``a`` and ``b`` and super-Gaussian order ``n`` has the
# best-focus intensity
#
# ```math
# I(u, v) = \frac{P}{N_n\,a b}\,\exp\!\left[-\left(\frac{u^2}{a^2} + \frac{v^2}{b^2}\right)^{n/2}\right],
# \qquad N_n = \frac{2\pi\,\Gamma(2/n)}{n},
# ```
#
# where ``u`` and ``v`` are transverse coordinates and ``P`` is the beam power. The
# profile's second moment along ``u`` is ``\langle u^2\rangle = a^2 m_n``, with
# ``m_n = \Gamma(4/n)/[2\Gamma(2/n)]``.
#
# Because every point on the lens illuminates the whole spot, light reaching a point at
# distance ``s`` from best focus comes from a disk of focal-plane points with radius
# ``|s|/2F``, where ``F`` is the f-number. In geometric optics, the defocused profile is
# therefore the focal profile convolved with a uniform disk. Second moments add under
# convolution, and a uniform disk with radius ``\rho`` has ``\langle u^2 \rangle =
# \rho^2/4``. As a result, the mean squared radius of a round spot grows as
#
# ```math
# \langle r^2 \rangle(s) = 2 a^2 m_n + \frac{s^2}{8F^2}.
# ```
#
# Briareus evaluates deposition in two ways, and both rely on an f-cone quadrature. The
# quadrature uses equally weighted directions spread over the lens, chosen so that their
# spread reproduces the disk's second moment exactly. A [`DepositionOperator`](@ref)
# samples every lit surface at points fixed by the target and the beam directions. Each
# point sums the focal profile over every cone direction that reaches it, evaluated where
# the ray along that direction crosses the best-focus plane. This sum performs the
# convolution and is differentiable in pointing, focus, and power.
#
# [`raytrace_deposition`](@ref) provides the reference calculation. It launches rays from a
# grid of focal points along the same cone directions and traces each ray to the first
# surface that it strikes. The beam in this tutorial enters from directly above through
# OMEGA's SG4 phase plate, which produces a round spot with a 1/e radius of 0.36 mm and
# super-Gaussian order 4.2 at f/6.7.

spot = omega_spot(:SG4)
F = 6.7
P = 0.5                                  # TW
m_n = Briareus._sg_moment(spot.order)
moment(s) = 2 * spot.a^2 * m_n + s^2 / (8F^2)
nothing #hide

# The foil is a 6 mm square in the ``z = 0`` plane. It faces up and is divided into
# ``120 \times 120`` patches. [`foil`](@ref) builds the [`Component`](@ref), and
# [`Target`](@ref) assembles components into the geometry that every calculation uses.

W, N = 6.0, 120
target = Target(foil(:foil, (0, 0, 0), (0, 0, 1); width = W, n = N, two_sided = false))

# ## Power and centroid
#
# A [`Beam`](@ref) is defined by its port angles, power, spot, f-number, and aim point.
# This beam is aimed off center, at ``(0.3, -0.2, 0)`` mm.

beam = Beam("B"; theta = 0, phi = 0, power = P, spot, fnumber = F, aim = (0.3, -0.2, 0.0))
op = DepositionOperator(target, [beam])
fast = deposit(op, [beam])
ray = raytrace_deposition(target, [beam]; nspot = 61, ncone = 61)
nothing #hide

# Both methods return a deposition whose `element` field holds the absorbed power on each
# element, and the sum of that vector is the power that reaches the foil. The ray trace
# conserves power exactly, whereas the operator integrates the profile by quadrature. The
# loop below computes the total power and the power-weighted centroid for each method.

centroid(d) = sum(d.element .* target.elem_centroid) / sum(d.element)
for (label, d) in (("operator", fast), ("ray trace", ray))
    c = centroid(d)
    @printf("%-9s  power %.6f TW   centroid (%.4f, %.4f) mm\n", label, sum(d.element), c[1], c[2])
end

# ## Spot size through focus
#
# Moving the focus a distance ``s`` along the beam places the foil at distance ``s`` from
# best focus. The `spread` function below computes the second moment of the deposited
# power from the patch centroids. Assigning each patch's power to its centroid adds the
# variance of a uniform distribution across the patch, which is ``\Delta^2/12`` per axis
# for a patch with side ``\Delta``. `spread` subtracts this term, a step known as
# Sheppard's correction.

Δ = W / N
function spread(d)
    c = centroid(d)
    return sum(d.element .* [sum(abs2, x - c) for x in target.elem_centroid]) /
           sum(d.element) - 2Δ^2 / 12
end

shifts = range(-4.0, 4.0; length = 9)
fast_spread, ray_spread = Float64[], Float64[]
for s in shifts
    b = Beam("B"; theta = 0, phi = 0, power = P, spot, fnumber = F, defocus = -s)
    o = DepositionOperator(target, [b])
    push!(fast_spread, spread(deposit(o, [b])))
    push!(ray_spread, spread(raytrace_deposition(target, [b]; nspot = 61, ncone = 61)))
end

# The upper panel compares the second moments from both methods with the exact growth.
# The lower panel shows their relative errors,
# ``\langle r^2\rangle/\langle r^2\rangle_{\rm exact} - 1``.

fig = Figure(size = (800, 520))
ax = Axis(fig[1, 1], ylabel = "⟨r²⟩ (mm²)", title = "Spot growth through focus",
          xticklabelsvisible = false)
ss = range(-4.4, 4.4; length = 200)
lines!(ax, ss, moment.(ss), color = :black, label = "exact: 2a²mₙ + s²/8F²")
scatter!(ax, shifts, fast_spread, marker = :rect, markersize = 12, label = "deposition operator")
scatter!(ax, shifts, ray_spread, marker = :circle, markersize = 7, label = "ray trace")
axislegend(ax, position = :ct)
err = Axis(fig[2, 1], xlabel = "distance from best focus s (mm)", ylabel = "relative error (10⁻³)")
hlines!(err, [0.0], color = :black)
scatterlines!(err, shifts, 1e3 .* (fast_spread ./ moment.(shifts) .- 1), marker = :rect,
              markersize = 10)
scatterlines!(err, shifts, 1e3 .* (ray_spread ./ moment.(shifts) .- 1), marker = :circle,
              markersize = 8)
linkxaxes!(ax, err)
xlims!(ax, -4.5, 4.5)
rowsize!(fig.layout, 2, Relative(0.3))
rowgap!(fig.layout, 8)
fig

# The output below lists the largest relative error over the scan for each method.

@printf("operator  %.1e\nray trace %.1e\n",
        maximum(abs.(fast_spread ./ moment.(shifts) .- 1)),
        maximum(abs.(ray_spread ./ moment.(shifts) .- 1)))

# Both methods reproduce the exact growth because the cone quadrature matches the disk's
# second moment exactly. The small residuals arise from integrating a flat-topped profile
# over finite patches and from the approximation behind Sheppard's correction. The ray
# trace has a further error from sampling the focal plane on a grid.
#
# ## Shape far from focus
#
# Matching second moments does not guarantee the correct shape. At 4 mm from focus, the
# f-cone disk has a radius of 0.3 mm, comparable to the spot itself. The convolution
# rounds the flat top into a lower, broader peak with soft shoulders. The
# `exact_deposition` function below evaluates the exact convolution directly. For each
# patch near the spot, it averages the focal profile over 3000 points in the focal-point
# disk at each of 16 sample points within the patch.

function exact_deposition(s; ndisk = 3000, nsub = 4)
    golden = π * (3 - sqrt(5))
    disk = [sqrt((i - 0.5) / ndisk) .* (cos(i * golden), sin(i * golden)) for i in 1:ndisk]
    ρ = abs(s) / 2F
    E = zeros(nelements(target))
    Threads.@threads for e in 1:nelements(target)
        c = target.elem_centroid[e]
        hypot(c[1], c[2]) < 1.5 || continue
        acc = 0.0
        for i in 1:nsub, j in 1:nsub, (u, v) in disk
            x = c[1] + Δ * ((i - 0.5) / nsub - 0.5) - ρ * u
            y = c[2] + Δ * ((j - 0.5) / nsub - 0.5) - ρ * v
            acc += focal_profile(spot, P, hypot(x, y) / spot.a)
        end
        E[e] = acc / (nsub^2 * ndisk) * target.elem_area[e]
    end
    return E
end
s_far = 4.0
far = Beam("B"; theta = 0, phi = 0, power = P, spot, fnumber = F, defocus = -s_far)
exact_far = exact_deposition(s_far)
@printf("exact convolution: power %.6f TW\n", sum(exact_far))

# The operator error, measured as the fraction of beam power deposited in the wrong place,
# decreases as the number of cone directions increases. The default is 13 directions.

misplaced(E) = sum(abs.(E .- exact_far)) / P
for ncone in (7, 13, 16)
    E = deposit(DepositionOperator(target, [far]; ncone), [far]).element
    @printf("operator, %2d directions: misplaced %.4f, peak/exact %.3f\n", ncone,
            misplaced(E), maximum(E) / maximum(exact_far))
end

# A natural smooth model for a defocused spot is a super-Gaussian of the same order whose
# axes grow to reproduce the second moments. [`intensity`](@ref) evaluates this
# moment-matched profile, which has the correct size but the wrong shape.

moment_matched = [intensity(far, x) * a for (x, a) in zip(target.elem_centroid, target.elem_area)]
@printf("moment-matched super-Gaussian: misplaced %.4f, peak/exact %.3f\n",
        misplaced(moment_matched), maximum(moment_matched) / maximum(exact_far))

# A cut through the spot shows the difference. Each curve plots the absorbed power divided
# by the patch area for the row of patches just above ``y = 0``. The dashed curve shows the
# best-focus profile for reference.

operator_far = deposit(DepositionOperator(target, [far]), [far]).element
focus = Beam("B"; theta = 0, phi = 0, power = P, spot, fnumber = F)
focus_dep = deposit(DepositionOperator(target, [focus]), [focus]).element
cut = sort([e for e in 1:nelements(target) if abs(target.elem_centroid[e][2] - Δ / 2) < Δ / 4];
           by = e -> target.elem_centroid[e][1])
x_cut = [target.elem_centroid[e][1] for e in cut]
flux_cut(E) = to_Wcm2.(E[cut] ./ target.elem_area[cut]) ./ 1e14
fig = Figure(size = (800, 380))
ax = Axis(fig[1, 1], xlabel = "x (mm)", ylabel = "absorbed flux (10¹⁴ W/cm²)",
          title = "Cut through the spot, 4 mm from focus", limits = ((-1.2, 1.2), (0, 1.5)))
lines!(ax, x_cut, flux_cut(focus_dep), color = :gray55, linestyle = :dash, label = "best focus")
lines!(ax, x_cut, flux_cut(exact_far), color = :black, linewidth = 2, label = "exact convolution")
scatter!(ax, x_cut, flux_cut(operator_far), color = Makie.wong_colors()[1], markersize = 8,
         label = "operator, 13 directions")
lines!(ax, x_cut, flux_cut(moment_matched), color = Makie.wong_colors()[2], linewidth = 2,
       label = "moment-matched\nsuper-Gaussian")
Legend(fig[1, 2], ax; framevisible = false)
fig

# The moment-matched spot has a flat top more than a quarter below the exact peak, and it
# misplaces a sixth of its power. For this reason, deposition sums over cone directions
# instead of using the moment-matched profile. Hohlraum walls lie several millimeters from
# focus, often at grazing incidence, and a moment-matched spot on those walls deposits up
# to 2% more power than the beam carries.

# ## Oblique incidence
#
# A beam arriving at polar angle ``\theta`` projects its spot onto the same horizontal
# foil. Along the plane of incidence, the footprint stretches by ``1/\cos\theta``, while
# across that plane the footprint is unchanged. The absorbed power per unit area equals the
# beam intensity times ``\cos\theta``. The footprint second moments at best focus are
# therefore ``\langle x^2 \rangle = a^2 m_n/\cos^2\theta`` and
# ``\langle y^2 \rangle = a^2 m_n``, apart from one geometric correction.
#
# The correction arises because a tilted foil lies above the focal plane on one side of
# the aim point and below it on the other, and the spot is wider at both locations.
# Consider a ray that leaves the focal plane at transverse offset ``u`` with slope ``t``
# in the plane of incidence. This ray meets the foil at
# ``x = u/(\cos\theta - t\sin\theta)``. Averaging over the f-cone, where
# ``\langle t^2 \rangle = 1/16F^2``, gives to leading order
#
# ```math
# \frac{\langle x^2 \rangle \cos^2\theta}{a^2 m_n} = 1 + \frac{3\tan^2\theta}{16F^2}.
# ```
#
# This ratio is 1.0059 at f/6.7 and 1.0001 for a nearly collimated f/50 beam. In this
# check, the ray trace samples the spot on a 241-point grid with points spaced a sixth of
# a patch apart. Rays from a nearly collimated beam land on a regular lattice. A lattice
# with spacing comparable to the patches beats against them and biases the second moment
# by about 2%.

θ = 50.0
function footprint(d)
    c = centroid(d)
    w = d.element ./ sum(d.element)
    x2 = sum(w .* [(x[1] - c[1])^2 for x in target.elem_centroid]) - Δ^2 / 12
    y2 = sum(w .* [(x[2] - c[2])^2 for x in target.elem_centroid]) - Δ^2 / 12
    return x2 * cosd(θ)^2 / (spot.a^2 * m_n), y2 / (spot.a^2 * m_n)
end
println("                     ⟨x²⟩cos²θ/a²mₙ   ⟨y²⟩/a²mₙ")
for fnum in (F, 50.0)
    b = Beam("B"; theta = θ, phi = 0, power = P, spot, fnumber = fnum)
    for (label, d) in (("operator", deposit(DepositionOperator(target, [b]), [b])),
                       ("ray trace", raytrace_deposition(target, [b]; nspot = 241, ncone = 61)))
        x, y = footprint(d)
        @printf("f/%-4.1f %-10s      %.4f          %.4f\n", fnum, label, x, y)
    end
end

# The transverse moment matches the projection. The in-plane moment matches the corrected
# value to 0.05% for the operator and to 0.2% for the ray trace, the limit set by its
# sampling.

tilted = Beam("B"; theta = θ, phi = 0, power = P, spot, fnumber = F)
tilted_dep = deposit(DepositionOperator(target, [tilted]), [tilted])
nothing #hide

# The peak absorbed flux equals the peak beam intensity times ``\cos\theta``. The output
# below compares the normal-incidence peak and the oblique peak divided by ``\cos\theta``
# with the exact peak intensity.

flux_peak(d) = maximum(laser_flux(d, target))
I0 = focal_profile(spot, P, 0.0)
@printf("peak absorbed flux: normal %.4f, oblique/cos θ %.4f, exact %.4f TW/mm²\n",
        flux_peak(fast), flux_peak(tilted_dep) / cosd(θ), I0)

# ## Images
#
# [`render`](@ref) draws any per-element field as seen by an [`OrthoCamera`](@ref). Here
# the camera points down at the central 2.5 mm of a foil, and the field is the absorbed
# laser flux from [`laser_flux`](@ref), converted to W/cm² by [`to_Wcm2`](@ref). For the
# images, a separate foil covers only that central 2.5 mm with 20 µm patches, finer than
# the 50 µm patches used in the calculations above, and each patch displays the flux that
# it absorbs. All three images share a color scale running from zero to the best-focus
# peak. The best-focus beam is aimed at ``(0.3, -0.2)`` mm, and the other two beams are
# aimed at the origin.

camera = OrthoCamera((0, 0, -1); up = (0, 1, 0), width = 2.5, nx = 500)
fine = Target(foil(:foil, (0, 0, 0), (0, 0, 1); width = 2.5, n = 125, two_sided = false))
defocused = Beam("B"; theta = 0, phi = 0, power = P, spot, fnumber = F, defocus = -4.0)
cases = ("best focus" => beam, "4 mm from focus" => defocused, "θ = 50°" => tilted)
fine_flux(b) = laser_flux(deposit(DepositionOperator(fine, [b]), [b]), fine)
images = [render(fine, to_Wcm2.(fine_flux(b)) ./ 1e14, camera) for (_, b) in cases]
peak = maximum(maximum(filter(isfinite, img)) for img in images)
fig = Figure(size = (800, 300))
for (i, (label, _)) in enumerate(cases)
    panel = Axis(fig[1, i], title = label, aspect = DataAspect(), xlabel = "x (mm)",
                 ylabel = i == 1 ? "y (mm)" : "", yticklabelsvisible = i == 1)
    camera_image!(panel, images[i], camera; colormap = :inferno, colorrange = (0, peak))
end
Colorbar(fig[1, 4], colormap = :inferno, colorrange = (0, peak),
         label = "absorbed flux (10¹⁴ W/cm²)")
fig

# ## What this checks
#
# - The deposition operator and the ray trace both deliver the full beam power to the foil
#   and center the deposition on the aim point.
# - Through focus, the spot second moment from both methods matches the exact
#   geometric-optics growth ``2a^2m_n + s^2/8F^2``, which checks the cone quadrature.
# - At 4 mm from focus, the operator footprint matches the exact convolution of the focal
#   spot with the f-cone in every patch. With the default 13 directions, the misplaced
#   power is about 1% of the beam power, and it decreases as directions are added. A
#   moment-matched super-Gaussian of the correct size has the wrong shape.
# - At oblique incidence, the footprint stretches by ``1/\cos\theta`` along the plane of
#   incidence, the transverse width is unchanged, and the absorbed flux scales by
#   ``\cos\theta``. Defocus across the tilted footprint adds ``3\tan^2\theta/16F^2`` to the
#   in-plane moment, and the operator reproduces this term to 0.05%, which checks the
#   operator's incidence factor for each cone direction.
