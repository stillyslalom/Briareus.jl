# # Integrating sphere
#
# An integrating sphere is a hollow sphere with a diffusely reflecting interior and a
# small port. Light that enters through the port and scatters from any wall point
# illuminates every other wall point equally. For two points a distance ``r`` apart on a
# sphere with radius ``R``, ``\cos\theta_i = \cos\theta_j = r/2R``, so the view-factor
# kernel ``\cos\theta_i\cos\theta_j/\pi r^2`` reduces to the constant ``1/4\pi R^2``.
# Ulbricht built photometers on this property in 1900, and the same property makes the
# sphere an exact test for a radiosity calculation.
#
# A hohlraum is a cavity of the same kind. Its gold wall re-emits most of the x rays that
# it absorbs, and its laser entrance holes let radiation escape. This tutorial heats a spot
# on a spherical cavity wall with a laser that enters through a port, solves for the x-ray
# flux, and compares the result with the integrating-sphere solution. The comparison shows
# why Briareus integrates radiation over the true curved surface: flat mesh facets misstate
# the exchange between nearby elements. The tutorial introduces materials, apertures,
# curved surfaces, view factors, the radiosity solve, and the energy balance.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## The sphere multiplier
#
# Let the wall absorb laser power ``P`` and convert a fraction ``\eta`` of that power into
# x rays. The wall also re-emits a fraction ``\alpha``, the albedo, of the x-ray flux that
# reaches it. Every wall point sees the whole interior through the same kernel, so the
# incident flux ``H`` is uniform. This flux equals the total power ``\Phi`` that the wall
# radiates, divided by the full sphere area ``A`` with the port included.
#
# The radiated power is the x-ray source plus the re-emitted power,
# ``\Phi = \eta P + \alpha H A_w``. Here ``A_w = (1 - f)A`` is the wall area, and ``f`` is
# the fraction of the sphere area that the port occupies. Solving for ``H`` gives
#
# ```math
# H = \frac{\eta P}{A}\,\frac{1}{1 - \alpha (1 - f)} .
# ```
#
# The first factor is the direct flux ``\eta P/A``, and the second is the sphere
# multiplier ``1/[1 - \alpha(1 - f)]``. The flux does not depend on where the laser
# deposits its power, and the power ``H f A`` escapes through the port.

# ## Geometry
#
# The sphere has a radius of 2 mm. [`cubed_sphere_mesh`](@ref) divides the sphere into
# triangles projected from cube faces, and their normals point inward because the
# interior radiates. [`split_mesh`](@ref) separates the patches within 30° of ``+z``, and
# [`aperture`](@ref) turns them into a transparent port. The flux incident on the port is
# the flux that escapes the sphere. The wall is a [`Material`](@ref) with albedo 0.5 and
# conversion efficiency 0.7.
#
# A component can carry the exact surface that its mesh approximates. With a
# [`SphereSurface`](@ref), the radiation model integrates over the curved patches, using
# their true points, normals, and areas. Without one, the model integrates over the flat
# triangles. Ray casting uses the triangles in both cases. The `cavity` function below
# builds both versions.

R = 2.0
α, η = 0.5, 0.7
function cavity(n; curved = true)
    sphere = cubed_sphere_mesh(R; n, outward = false)
    port, wall = split_mesh(sphere, c -> c[3] > R * cosd(30))
    surface = curved ? SphereSurface(R) : nothing
    return Target(Component(:wall, wall, Material(:wall; albedo = α, conversion = η); surface),
                  aperture(:port, port; surface))
end
curved_target = cavity(16)
flat_target = cavity(16; curved = false)

# ## Heating a spot
#
# A beam enters through the port from directly above and heats a spot on the lower
# hemisphere. The beam is aimed at ``(0.3, 0, -1)`` mm, slightly off the sphere axis.
# [`raytrace_deposition`](@ref), the reference ray trace, delivers the beam power to the
# wall, except for a few far-wing rays that graze the port rim and strike the sphere's
# outer surface. For each target, the `sphere_solution` function below computes the
# deposition, the exact flux from the sphere-multiplier formula, and the radiosity
# solution. The output below gives the laser power that the wall absorbs.

beam = Beam("B"; theta = 0, phi = 0, power = 1.0, spot = omega_spot(:SG4), fnumber = 6.7,
            aim = (0.3, 0.0, -1.0))

function sphere_solution(target)
    dep = raytrace_deposition(target, [beam]; nspot = 61)
    wall = elements(target, :wall)
    A = sum(target.elem_area)
    f = sum(target.elem_area[elements(target, :port)]) / A
    H_exact = η * sum(dep.element[wall]) / A / (1 - α * (1 - f))
    model = RadiationModel(target; storage = Float64)
    return (; target, dep, wall, A, f, H_exact, model, solution = solve(model, dep))
end
curved = sphere_solution(curved_target)
flat = sphere_solution(flat_target)
@printf("laser power on the wall %.6f TW\n", sum(curved.dep.element[curved.wall]))

# ## Uniformity
#
# [`RadiationModel`](@ref) computes the view factors between all elements, and
# [`solve`](@ref) returns the radiosity ``B`` and the incident flux ``H`` on every
# element. This comparison at round-off uses `storage = Float64`, the dense
# double-precision view factors. The default hierarchical storage rounds each factor to
# single precision, which would limit the agreement to about ``10^{-8}``. The plot below shows the relative error in the incident flux on each wall
# element against the element's angular distance from the heated-spot center. Its
# logarithmic scale covers the errors from both calculations. Elements where the curved
# calculation is exact to the last bit appear at ``10^{-17}``.

function angle_from_spot(s)
    center = normalize(sum(s.dep.element .* s.target.elem_centroid))
    return [acosd(clamp(dot(normalize(s.target.elem_centroid[e]), center), -1, 1)) for e in s.wall]
end
fig = Figure(size = (800, 400))
ax = Axis(fig[1, 1], xlabel = "angle from the heated spot (degrees)",
          ylabel = "|H/H_exact − 1|", title = "Incident flux on the wall", yscale = log10,
          yticks = LogTicks(-17:2:-1), xticks = 0:30:180, limits = ((0, 180), (4e-18, 0.4)))
for (s, label, marker, markersize) in ((flat, "flat facets", :circle, 4),
                                       (curved, "curved surface", :diamond, 5))
    rel_error = abs.(s.solution.H[s.wall] ./ s.H_exact .- 1)
    scatter!(ax, angle_from_spot(s), max.(rel_error, 1e-17); marker, markersize, label)
end
hlines!(ax, [eps()], color = :gray40, linestyle = :dash, label = "machine ε")
Legend(fig[1, 2], ax; framevisible = false)
fig

# With flat facets, the flux is uniform far from the spot but scatters by up to 13% near
# it. Next to a flat facet, a neighboring facet is tilted by about half an element's
# angular size, whereas on the sphere the cosines between nearby points are only of order
# ``r/2R``. The facets therefore misstate the exchange between nearby elements by an
# amount of order one. The spot concentrates most of the source in a few elements, so this
# error becomes visible in the flux on neighboring elements. Refining the facets reduces
# the scatter only in proportion to the element size. On the curved surface, the flux is
# uniform within round-off, about 10⁻¹⁴, as the output below shows.

for (label, s) in (("flat facets", flat), ("curved surface", curved))
    h = s.solution.H[s.wall] ./ s.H_exact
    @printf("%-15s H/H_exact %.6f – %.6f\n", label, extrema(h)...)
end

# ## Global quantities
#
# The loop below compares the area-weighted mean wall flux and the power that escapes
# through the port with their exact values, so each ratio equals one for an exact
# calculation. It also computes the energy-balance residual from the terms that
# [`energy_balance`](@ref) returns: the x-ray source minus the absorbed, escaped, and lost
# power.

for (label, s) in (("flat facets", flat), ("curved surface", curved))
    Aw = s.target.elem_area[s.wall]
    b = energy_balance(s.solution)
    @printf("%-15s mean H/H_exact %.6f   escape/(H f A) %.6f   source − sinks %.1e TW\n", label,
            sum(s.solution.H[s.wall] .* Aw) / sum(Aw) / s.H_exact,
            b.escaped[:port] / (s.H_exact * s.f * s.A),
            b.source - sum(values(b.absorbed)) - sum(values(b.escaped)) - b.lost)
end

# The faceted cavity reproduces the mean flux within 0.1% because the misstated local
# exchanges nearly cancel in sums. The sphere multiplier grows rapidly as the albedo
# approaches one, and so does the amplification of any radiation that the view factors
# lose. The `mean_ratio` function below solves a model again with a given wall albedo and
# returns the mean wall flux divided by its exact value. The code evaluates this ratio for
# both calculations at albedos from 0 to 0.95.

function mean_ratio(s, a)
    sol = solve(s.model, s.dep; albedo = [e in s.wall ? a : 0.0 for e in 1:nelements(s.target)])
    Aw = s.target.elem_area[s.wall]
    exact = η * sum(s.dep.element[s.wall]) / s.A / (1 - a * (1 - s.f))
    return sum(sol.H[s.wall] .* Aw) / sum(Aw) / exact
end
albedos = 0.0:0.05:0.95
ratios = [[mean_ratio(s, a) for a in albedos] for s in (flat, curved)]
multiplier(a) = 1 / (1 - a * (1 - curved.f))
nothing #hide

# The upper panel compares the computed multiplier, which is the mean wall flux divided
# by the direct flux ``\eta P/A``, with the exact multiplier. The lower panel shows the
# relative error in the mean flux, and exact results appear at ``10^{-17}``.

fig = Figure(size = (800, 520))
ax = Axis(fig[1, 1], ylabel = "⟨H⟩ / (ηP/A)", title = "Sphere multiplier",
          xticklabelsvisible = false)
αs = range(0, 0.96; length = 200)
lines!(ax, αs, multiplier.(αs), color = :black, label = "exact 1/[1 − α(1 − f)]")
scatter!(ax, albedos, ratios[1] .* multiplier.(albedos), marker = :rect, markersize = 11,
         label = "flat facets")
scatter!(ax, albedos, ratios[2] .* multiplier.(albedos), marker = :circle, markersize = 6,
         label = "curved surface")
axislegend(ax, position = :lt)
err = Axis(fig[2, 1], xlabel = "albedo α", ylabel = "|⟨H⟩/⟨H⟩_exact − 1|", yscale = log10,
           yticks = LogTicks(-16:4:-2), limits = (nothing, (4e-18, 1e-2)))
scatterlines!(err, albedos, max.(abs.(ratios[1] .- 1), 1e-17), marker = :rect, markersize = 9)
scatterlines!(err, albedos, max.(abs.(ratios[2] .- 1), 1e-17), marker = :circle, markersize = 7)
hlines!(err, [eps()], color = :gray40, linestyle = :dash)
text!(err, 0.5, eps(); text = "machine ε", align = (:center, :top), fontsize = 12,
      color = :gray30)
linkxaxes!(ax, err)
rowsize!(fig.layout, 2, Relative(0.4))
rowgap!(fig.layout, 8)
fig

# At the right edge of the plot, the multiplier reaches
# ``1/[1 - 0.95(1-f)] \approx 9``, where the port occupies ``f = 6.3\%`` of the sphere
# area. The faceted-cavity error grows with the multiplier and increases tenfold over
# these albedos. The curved calculation matches the multiplier within round-off. Because
# the sphere kernel is integrated exactly, the rows of the curved view-factor matrix also
# sum to one within round-off. The loop below computes the largest row-sum error for both
# matrices with [`closure_error`](@ref).

for (label, s) in (("flat facets", flat), ("curved surface", curved))
    @printf("%-15s largest |closure error| %.1e\n", label, maximum(abs.(closure_error(s.model.F))))
end

# ## Images
#
# An imager that looks down into the sphere through the port views the lower wall
# hemisphere. [`radiance`](@ref) converts radiosity to the Lambertian radiance that the
# imager records, and [`render`](@ref) projects any per-element field through an
# [`OrthoCamera`](@ref). Because the port is cut from the mesh along element edges, its rim
# is a staircase. The code below crops the images to the largest circle inside that rim,
# and the output gives the crop radius beside the port radius.
#
# The radiance image shows the heated spot, which is about four elements across. Briareus
# computes radiance per element, so the left image smooths the element values with a
# Gaussian of standard deviation 90 µm, about half an element. The smoothing keeps the
# facets of this coarse mesh from hiding the spot shape, and it lowers the peak by 7%.
#
# The other two images show the magnitude of the incident-flux error on each element,
# without smoothing. They share one logarithmic scale, like the wall-flux plot above. With
# flat facets, the error ranges from ``10^{-3}`` to ``10^{-1}`` and varies from triangle
# to triangle. On the curved surface, the error is at round-off, near ``10^{-15}``
# everywhere.

camera = OrthoCamera((0, 0, -1); up = (0, 1, 0), width = 2.1, nx = 420)
B = render_smoothed(curved.target, to_Wcm2.(radiance(curved.solution)) ./ 1e12, :wall, camera;
                    σ = 0.09)
log_error(s) = log10.(max.(abs.(s.solution.H ./ s.H_exact .- 1), 1e-17))
images = [B, render(flat.target, log_error(flat), camera), render(curved.target, log_error(curved), camera)]
rim = minimum(inscribed_radius(img, camera) for img in images)
foreach(img -> crop_to_circle!(img, camera, rim), images)
@printf("images cropped to a radius of %.2f mm; the port's radius is %.2f mm\n", rim, R * sind(30))

fig = Figure(size = (800, 360))
panels = [Axis(fig[1, j]; title, aspect = DataAspect(), limits = (-1.05, 1.05, -1.05, 1.05))
          for (j, title) in enumerate(("radiance B/π", "H error, flat facets", "H error, curved surface"))]
foreach(hidedecorations!, panels)
foreach(hidespines!, panels)
hm = camera_image!(panels[1], images[1], camera; colormap = :inferno,
                   colorrange = (0, maximum(filter(isfinite, images[1]))))
Colorbar(fig[2, 1], hm; vertical = false, flipaxis = false, width = Relative(0.85),
         label = "B/π (10¹² W/cm²/sr)")
for j in 2:3
    camera_image!(panels[j], images[j], camera; colormap = :viridis, colorrange = (-16, -1))
end
Colorbar(fig[2, 2:3]; colormap = :viridis, colorrange = (-16, -1), vertical = false,
         flipaxis = false, width = Relative(0.6), ticks = -16:3:-1,
         label = "log₁₀ |H/H_exact − 1|")
for ax in panels
    lines!(ax, Circle(Point2f(0, 0), rim); color = :black, linewidth = 1)
end
rowgap!(fig.layout, 6)
fig

# ## What this checks
#
# - On the curved surface, the radiosity solve reproduces the integrating-sphere flux on
#   every element within round-off. The exact flux does not depend on where the laser
#   deposits its power, and the tutorial tests one off-axis spot. The solve also
#   reproduces the sphere multiplier for albedos from 0 to 0.95.
# - Energy is conserved within round-off. The x-ray source equals the sum of three
#   powers: wall absorption, escape through the port, and loss.
# - Flat facets that approximate the sphere reproduce the mean flux within 0.1% but
#   misstate the local exchange near a concentrated source by up to 13%. For this
#   reason, hohlraum walls, end caps, entrance holes, and capsules carry their exact
#   surfaces.
