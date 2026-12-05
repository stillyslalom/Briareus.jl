# # Radiation in an imported CAD hohlraum
#
# Target designers draw hohlraums in CAD, and the assembly that reaches a view-factor code
# is a set of tessellated solids. A typical assembly contains two thick-walled hohlraum
# halves, entrance-hole washers, the capsule, the tent films that hold the capsule, and the
# structure that mounts the target. As a radiation model, such an assembly has three
# problems. First, every part is a closed solid, so most of its surface never exchanges
# radiation with the cavity. The outer walls, back faces, and mount still add elements,
# and the view-factor cost grows with the square of the element count.
#
# Second, the tessellation serves drawing rather than radiosity. CAD exports a cylindrical
# wall as strips that run its full length and a flat ring as radial slivers, and the facet
# windings, which define the front side of each facet, are mixed. Third, the curved walls
# are polygons. Flat facets that represent a cylinder or a sphere misstate the exchange
# between nearby elements, as the [Integrating sphere](@ref) tutorial shows.
#
# This tutorial builds such an assembly with the flaws of real exports, writes it as a
# multi-solid STL file, and carries it through a radiation calculation. The following
# functions perform the steps:
#
# - [`orient_mesh`](@ref) repairs the windings.
# - [`enclosure`](@ref) selects the surfaces that bound the cavity around the capsule.
# - [`remesh_mesh`](@ref) divides those surfaces into compact elements.
# - [`fit_surfaces`](@ref) and [`curved_components`](@ref) find the cylinders and spheres
#   and attach their exact surfaces.
# - [`cad_target`](@ref) performs all of these steps in a single call.
#
# The tutorial checks the radiosity solution against the same hohlraum built from Briareus
# primitives and against closed-form results.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
using Random
using Briareus: Vec3                     # Makie exports a Vec3 too
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## A CAD-like assembly
#
# The hohlraum cavity has a radius of 2.875 mm, a length of 9.4 mm, and 1.55 mm laser
# entrance holes (LEHs), which match the defaults for the primitive [`hohlraum`](@ref). In
# CAD, the hohlraum consists of two halves with 50 µm walls that meet at the waist across a
# 20 µm gap. Each end wall is 50 µm thick, and a 50 µm washer on each end wall extends the
# LEH, so the holes are bores 0.1 mm deep. The capsule has a radius of 0.9 mm. Its tent is
# a 15 µm film, 30 µm off the capsule surface, made of two cups that meet at the equator.
# A mounting block sits beside the waist, and all lengths are in millimeters.

R, Rout, Rleh, h = 2.875, 2.925, 1.55, 4.7   # cavity and outer radius, LEH radius, half length
te, tw, Rw = 0.05, 0.05, 2.4                 # end wall and washer thickness, washer radius
g2 = 0.01                                    # half the waist gap
rc, ri, ro = 0.9, 0.93, 0.945                # capsule, tent film inside and outside
zL = h + te + tw                             # the outer end of the LEH bores
nothing #hide

# Every part except the mount is a solid of revolution, tessellated the way CAD exports
# cylinders. Each azimuthal step and profile segment produces one facet pair, whatever the
# segment length. A wall segment therefore becomes strips that run its full length, a flat
# ring becomes radial slivers, and a sphere becomes latitude bands with fans of slivers at
# the poles. The `revolve` function below turns a closed profile of ``(r, z)`` points into
# such facets, and `arc` samples a circular profile. The `mirror` function reflects each
# top-half part to give the bottom half, and `block` tessellates the rectangular mount.

pt(r, φ, z) = Vec3(r * cos(φ), r * sin(φ), z)
function revolve(profile; nphi)
    facets = NTuple{3,Vec3}[]
    φs = range(0, 2π; length = nphi + 1)
    for (i, (r1, z1)) in enumerate(profile)
        r2, z2 = profile[mod1(i + 1, length(profile))]
        r1 == r2 == 0 && continue                               # along the axis
        for j in 1:nphi
            a, b = pt(r1, φs[j], z1), pt(r1, φs[j+1], z1)
            c, d = pt(r2, φs[j+1], z2), pt(r2, φs[j], z2)
            r1 == 0 ? push!(facets, (a, c, d)) :                # fans at the poles
            r2 == 0 ? push!(facets, (a, b, c)) : push!(facets, (a, b, c), (a, c, d))
        end
    end
    return facets
end
arc(r, a, b, n) = [(r * sinpi(x), r * cospi(x)) for x in range(a, b; length = n + 1)]  # polar angles in units of π
mirror(facets) = [map(v -> v .* Vec3(1, 1, -1), f) for f in facets]
function block(lo, hi)
    c = [Vec3(x, y, z) for x in (lo[1], hi[1]), y in (lo[2], hi[2]), z in (lo[3], hi[3])]
    quads = ((1, 3, 7, 5), (2, 6, 8, 4), (1, 5, 6, 2), (3, 4, 8, 7), (1, 2, 4, 3), (5, 7, 8, 6))
    return [f for q in quads for f in ((c[q[1]], c[q[2]], c[q[3]]), (c[q[1]], c[q[3]], c[q[4]]))]
end
nothing #hide

half = revolve([(R, g2), (Rout, g2), (Rout, h + te), (Rleh, h + te), (Rleh, h), (R, h)]; nphi = 120)
washer = revolve([(Rleh, h + te), (Rw, h + te), (Rw, zL), (Rleh, zL)]; nphi = 120)
capsule = revolve(arc(rc, 0, 1, 40); nphi = 80)
cup = revolve([arc(ro, 0, 1 / 2, 20); reverse(arc(ri, 0, 1 / 2, 20))]; nphi = 80)
assembly = ["hohlraum_top" => half, "hohlraum_bottom" => mirror(half),
         "washer_top" => washer, "washer_bottom" => mirror(washer),
         "capsule" => capsule, "tent_top" => cup, "tent_bottom" => mirror(cup),
         "mount" => block((Rout + 0.3, -1.0, -1.5), (Rout + 2.3, 1.0, 1.5))]
nothing #hide

# CAD exports stitch faces with either orientation. Here, 30% of the facets, chosen at
# random, are wound the other way, and the facet order is shuffled. [`write_stl`](@ref)
# with `binary = false` writes one `solid … endsolid` block per part, as CAD exporters
# write assemblies, and [`read_stl_solids`](@ref) loads the blocks back as named meshes.
# STL lists three separate vertices for every facet, so the file does not record which
# facets are neighbors.

rng = Xoshiro(2026)
function cad_mesh(facets)
    m = Briareus.Mesh()
    for (a, b, c) in shuffle(rng, facets)
        add_polygon!(m, rand(rng) < 0.3 ? [a, c, b] : [a, b, c])
    end
    return m
end
path = joinpath(mktempdir(), "assembly.stl")
write_stl(path, [name => cad_mesh(f) for (name, f) in assembly]; binary = false)
solids = read_stl_solids(path)

# The table below lists the facet shapes and signed volume of each part before and after
# [`orient_mesh`](@ref). The facet aspect ratio is the longest edge divided by the height
# across it, which is 1.15 for an equilateral triangle. The signed volume,
# ``\sum a\cdot(b\times c)/6`` over the facets, equals the material volume for a closed
# solid whose facets face out of the material.

function aspect(m, k)
    a, b, c = (m.vertices[i] for i in m.triangles[k])
    L = maximum(norm, (b - a, c - b, a - c))
    return L^2 / norm(cross(b - a, c - a))
end
signed_volume(m) = sum(dot(m.vertices[a], cross(m.vertices[b], m.vertices[c])) for (a, b, c) in m.triangles) / 6
volume(name) = name == "capsule" ? 4π / 3 * rc^3 : startswith(name, "hohlraum") ?
               π * (Rout^2 - R^2) * (h - g2) + π * (Rout^2 - Rleh^2) * te :
               startswith(name, "washer") ? π * (Rw^2 - Rleh^2) * tw :
               startswith(name, "tent") ? 2π / 3 * (ro^3 - ri^3) : 2 * 2 * 3
oriented = [name => orient_mesh(m) for (name, m) in solids]
println("part              facets  aspect: median   max    volume (mm³): as read  oriented   exact")
for ((name, m), (_, o)) in zip(solids, oriented)
    as = sort([aspect(m, k) for k in eachindex(m.triangles)])
    @printf("%-16s %7d %13.1f %7.0f %19.4f %9.4f %8.4f\n", name, length(m.triangles), as[end ÷ 2],
            as[end], signed_volume(m), signed_volume(o), volume(name))
end

# The wall strips are 4.7 mm long and 0.15 mm wide. As read, the signed volumes are
# meaningless. [`orient_mesh`](@ref) welds vertices by position, makes the windings
# consistent across every shared edge, and orients each closed surface to face out of the
# volume that it encloses. Every part here is closed, so its oriented volume equals the
# exact solid volume less the faceting deficit. A 120-gon has ``1 - (2\pi/120)^2/6`` times
# the area of its circle, which is 0.05% less. The inner wall of a hohlraum half belongs to
# the same closed surface as the outer wall, so it now faces the axis, on the cavity side.
#
# Because `orient_mesh` orients each closed surface as a whole, a hollow part whose inner
# surface is a separate closed surface also gets an inner surface that faces into the
# material. A shell modeled together with its gas volume is an example. None of these
# parts has such a surface, because each tent cup and each washer is a single closed
# surface.

# ## The cavity
#
# The radiation problem is the free space around the capsule, and [`enclosure`](@ref)
# finds the element sides that bound it. Each element casts 64 diffuse rays and gathers
# the flux that an isotropic source at a given point would deposit on it, both directly
# and after re-emission. `enclosure` keeps the elements that receive at least 5% of the
# typical flux in the cavity. Here the point is the capsule center. Lines of sight from
# that point pass through surfaces seen from behind, such as the capsule surface itself.

part_target(ps) = Target([Component(Symbol(n), m, n == "capsule" ? ablator() : gold()) for (n, m) in ps])
with_tent = enclosure(part_target(oriented))

# The two tent cups are closed solids, and their inner faces enclose the capsule
# completely. Seen from the center, the free space is the 30 µm pocket between the capsule
# and the film, and no radiation escapes it. CAD gives the film a thickness to make it a
# solid, but the real tent is a polymer film thin enough for the drive x rays to cross. The
# code below therefore leaves the tent out of the radiation model, as it would leave out
# an entrance-hole window. Removing the tent opens the cavity.

no_tent = filter(p -> !startswith(p[1], "tent"), oriented)
cavity = enclosure(part_target(no_tent))

# For the open cavity, `enclosure` keeps the inner wall and end cap of each half, the
# end-wall and washer bores, and the two faces of the waist gap. It drops the outer walls,
# the washer faces, and the mount. By reciprocity, the rays that escape estimate the open
# cavity area. This area consists of the two LEHs, which are 120-gons with radius 1.55 mm,
# and the outer end of the waist gap, ``2\pi r g``. Rays that leave the gap and strike the
# mount end on dropped elements, and `enclosure` sums them separately as `leak_area`.
#
# The open-area estimate is a Monte Carlo sum with a spread of about 2% at 64 rays per
# element and 0.4% at 512. The output below compares the estimate at both ray counts with
# the expected open area, the LEH and gap-exit areas less `leak_area`. It also counts the
# elements that the selection at 512 rays classifies differently.

leh_area = 2 * 60 * Rleh^2 * sin(2π / 120)
gap_exit = 2π * Rout * 2g2
@printf("LEHs %.3f mm² + gap exit %.3f mm² - leak to the mount %.3f mm² = %.3f mm²\n",
        leh_area, gap_exit, cavity.leak_area, leh_area + gap_exit - cavity.leak_area)
for rays in (64, 512)
    e = rays == 64 ? cavity : enclosure(part_target(no_tent); rays)
    @printf("%3d rays per element: open area %.3f mm² (%+.1f%%), %d elements chosen otherwise\n", rays,
            e.open_area, 100 * (e.open_area / (leh_area + gap_exit - cavity.leak_area) - 1),
            count(e.kept .!= cavity.kept))
end

# The cutaways below show the far half of the assembly, viewed from the front and slightly
# above. Each panel draws the elements that its selection keeps in color and the dropped
# elements in gray. The left panel shows the pocket close up, with the upper half of the
# capsule removed to reveal the inner face of the tent behind it. The right panel shows the
# cavity with the tent left out.

colors = Dict{String,Any}(zip(first.(assembly), Makie.wong_colors()[[1, 1, 3, 3, 6, 4, 4, 2]]))
function cutaway_panel(pos, enc, title; limits, show = (name, poly) -> true)
    ax = Axis(pos; title, aspect = DataAspect(), limits)
    hidedecorations!(ax); hidespines!(ax)
    t = enc.source
    polys, cols = Vector{Vec3}[], Any[]
    for (i, c) in enumerate(t.components), (p, e) in zip(eachindex(c.mesh.patches), t.comp_elems[i])
        poly = patch_outline(c.mesh, p)
        show(c.name, poly) || continue
        push!(polys, poly)
        push!(cols, enc.kept[e] ? colors[String(c.name)] : :gray88)
    end
    cutaway!(ax, polys, cols; strokewidth = 0.1)
    return ax
end
far_half(name, poly) = name in (:capsule, :mount) || sum(v[2] for v in poly) > 0
lower_capsule(name, poly) = name === :capsule ? sum(v[3] for v in poly) < 0 : far_half(name, poly)
fig = Figure(size = (800, 500))
cutaway_panel(fig[1, 1], with_tent, "with the tent: a pocket";
              limits = ((-1.6, 1.6), (-1.2, 1.6)), show = lower_capsule)
cutaway_panel(fig[1, 2], cavity, "tent left out: the cavity"; limits = ((-3.3, 5.4), (-5.0, 5.7)),
              show = far_half)
colsize!(fig.layout, 1, Relative(0.42))
fig

# ## Elements
#
# The kept facets are still the CAD facets, 960 per half, and a quarter of them are wall
# strips. Radiosity elements must be compact, because the radiosity is constant over each
# element and the view factor between two elements is integrated over both.
# [`coarsen_mesh`](@ref) only groups whole facets into elements, so it cannot shorten a
# strip. [`remesh_mesh`](@ref) instead divides the surface itself into near-planar
# elements of about the given size. The table below measures element shape as the element
# diameter divided by the square root of its area, which is 1.4 for a square and grows
# with elongation.

kept = cavity.target.components
facets = Dict(c.name => c.mesh for c in kept)
size_of(name) = name === :capsule ? 0.15 : 0.5
function shape(m)
    d = map(m.patches) do r
        vs = unique(v for k in r for v in m.triangles[k])
        A = sum(norm(cross(m.vertices[b] - m.vertices[a], m.vertices[c] - m.vertices[a])) / 2 for (a, b, c) in m.triangles[r])
        maximum(norm(m.vertices[u] - m.vertices[v]) for u in vs, v in vs) / sqrt(A)
    end
    sort!(d)
    return d[end ÷ 2], d[end]
end
println("part              facets   size | remesh_mesh  diam/√A: median  max | coarsen_mesh  median   max")
for c in kept
    s = size_of(c.name)
    rm, cm = remesh_mesh(c.mesh; size = s), coarsen_mesh(c.mesh; size = s)
    @printf("%-16s %7d %6.2f | %8d %20.2f %5.1f | %9d %10.2f %5.1f\n", c.name, npatches(c.mesh), s,
            npatches(rm), shape(rm)..., npatches(cm), shape(cm)...)
end

# On the walls and the capsule, the remeshed elements are as compact as squares, with
# about one element per size². For example, the 104.5 mm² cavity side of a half becomes
# about 470 elements at 0.5 mm. Faces narrower than the element size, namely the 50 µm
# bores and gap faces, give equally narrow elements, because the geometry sets that scale.
# Coarsening leaves the strips whole and produces five times as many capsule elements as
# remeshing. The `size_of` function sets 0.15 mm on the capsule, finer than the 0.5 mm on
# the walls, as the primitive hohlraum also does.
#
# The code below then repeats the selection on the elements, since an element that
# straddles the edge of the lit region averages its flux over its whole area. Selecting
# on the facets first and remeshing only the kept facets avoids remeshing the mount and
# the outer surfaces. The remeshed surface has the same area as the kept facets within
# round-off.

remesh_cavity(wall, capsule) =
    enclosure([Component(c.name, remesh_mesh(c.mesh; size = c.name === :capsule ? capsule : wall), c.material)
               for c in kept])
remeshed = remesh_cavity(0.5, 0.15)
@printf("%d elements, %.2f mm² (the kept facets: %.2f mm²), all kept: %s\n", nelements(remeshed.target),
        sum(remeshed.target.elem_area), sum(cavity.target.elem_area), all(remeshed.kept))

# ## Curved surfaces
#
# [`fit_surfaces`](@ref) finds the planes, cylinders, and spheres in a mesh by region
# growing with least-squares fits. Remeshing adds new points inside the CAD facets, and on
# a curved wall these points lie inside the true surface by up to the facet sagitta. The
# fits therefore use the CAD facets, passed as `reference`, and transfer the regions to
# the elements. The output below lists the regions for the top half.

regions = Dict(c.name => fit_surfaces(c.mesh; reference = facets[c.name]) for c in remeshed.target.components)
foreach(println, regions[:hohlraum_top])

# For the top half, `fit_surfaces` finds the inward-facing inner wall with radius
# 2.875 mm, the LEH bore in the end wall with radius 1.55 mm, and two planes for the end
# cap and the gap face. The CAD vertices lie on the true surfaces, so the fitted radii are
# exact. The residuals measure the faceting instead, because the facet midpoints lie
# inside the wall by up to the sagitta, ``2.875 (2\pi/120)^2/8`` = 0.98 µm.
#
# [`curved_components`](@ref) splits each part into its curved regions and the rest, and
# each curved region carries the fitted `CylinderSurface` or `SphereSurface`. Planar faces
# stay flat elements, which are exact there. Curved regions smaller than 10⁻³ of the part
# area, the `minfraction` default, also stay flat. In real CAD, such regions are fillet
# pieces, small holes, and edge faces, and each would otherwise become a separate
# component. The bore here covers about 5×10⁻³ of the kept area of its half, so
# `curved_components` fits it.

fitted = reduce(vcat, [curved_components(c; regions = regions[c.name]) for c in remeshed.target.components])
nothing #hide

# The loop below lists the element count of each fitted component, together with the
# radius and axis of each cylinder, the radius and center of the sphere, or `flat` for the
# rest.

for c in fitted
    @printf("%-22s %4d elements  %s\n", c.name, npatches(c.mesh),
            c.surface isa CylinderSurface ? @sprintf("cylinder r = %.9f mm, axis %s", c.surface.radius, round.(c.surface.axis; digits = 9)) :
            c.surface isa SphereSurface ? @sprintf("sphere r = %.9f mm at %s", c.surface.radius, round.(c.surface.center; digits = 9)) : "flat")
end

# The figure below cuts away the top half as before and shows three stages. The left panel
# shows the CAD facets as read, drawn dark where a facet front faces away from the viewer,
# which reveals the mixed windings. The middle panel shows the remeshed elements. The right
# panel colors the fitted components by kind, with the large and small cylinders and the
# sphere in separate colors and the flat elements in gray.

function stage_panel(pos, meshes, colorof, title; strokewidth = 0.25)
    ax = Axis(pos; title, aspect = DataAspect(), limits = ((-3.1, 3.1), (-0.4, 5.6)))
    hidedecorations!(ax); hidespines!(ax)
    polys, cols = Vector{Vec3}[], Any[]
    for (key, m) in meshes, p in eachindex(m.patches)
        poly = patch_outline(m, p)
        (key === :capsule || sum(v[2] for v in poly) > 0) && sum(v[3] for v in poly) > 0 || continue
        push!(polys, poly)
        push!(cols, colorof(key, m, p))
    end
    cutaway!(ax, polys, cols; strokewidth)
end
function facing(m, p)
    a, b, c = (m.vertices[i] for i in m.triangles[first(m.patches[p])])
    return dot(cross(b - a, c - a), Vec3(0, 1, -0.3)) < 0          # toward the viewer
end
top = (:hohlraum_top, :washer_top, :capsule)
raw = [Symbol(n) => m for (n, m) in solids if Symbol(n) in top]
fig = Figure(size = (820, 330))
stage_panel(fig[1, 1], raw, (k, m, p) -> facing(m, p) ? colors[String(k)] : :gray20, "CAD facets as read";
            strokewidth = 0.05)
stage_panel(fig[1, 2], [c.name => c.mesh for c in remeshed.target.components if c.name in top],
            (k, m, p) -> colors[String(k)], "remeshed elements")
kind_color(c) = c.surface isa CylinderSurface ? Makie.wong_colors()[c.surface.radius > 2 ? 1 : 3] :
                c.surface isa SphereSurface ? Makie.wong_colors()[6] : :gray70
fitted_top = [c for c in fitted if c.part in top]      # the pieces record their part
stage_panel(fig[1, 3], [c.name => c.mesh for c in fitted_top],
            (k, m, p) -> kind_color(fitted_top[findfirst(c -> c.name === k, fitted_top)]),
            "fitted: cylinders, sphere, flat")
fig

# ## In one call
#
# [`cad_target`](@ref) takes the parts as read and runs the same steps. It orients each
# part, selects the cavity around the point `inside` on the facets, remeshes the kept
# facets, and repeats the selection on the elements. Because it remeshes, it also fits the
# curved surfaces on the kept facets, and `fit = false` keeps flat elements instead. Pass
# element sizes and materials per part as functions of the part name, as the call below
# does.
#
# `visrad_target` makes the same call for the CAD that a VisRad workspace bundles.
# Components built in other ways, such as primitives, can be passed along with the parts,
# and they enter the selection unchanged. The output below compares the target
# from `cad_target` with the target built by hand above.

one_call = cad_target(filter(p -> !startswith(p[1], "tent"), solids); inside = (0, 0, 0),
                      remesh = size_of, material = n -> n === :capsule ? ablator() : gold())
by_hand = Target(fitted)
@printf("%d elements in %d components (by hand: %d in %d); same names, areas and normals: %s\n",
        nelements(one_call), length(one_call.components), nelements(by_hand), length(by_hand.components),
        [c.name for c in one_call.components] == [c.name for c in by_hand.components] &&
        one_call.elem_area == by_hand.elem_area && one_call.elem_normal == by_hand.elem_normal)

# The split into curved pieces is computational only. Each piece records its part, so
# [`parts`](@ref), `elements(target, :hohlraum_top)`, the keep-outs, and the clearance
# checks accept the part names as read. The reports from `energy_balance`,
# `component_power`, and `write_results` also list results by part, and each piece
# remains reachable by name. A part that is one surface, such as the capsule, keeps its
# name, as the output below shows.

println(parts(one_call))
one_call

# ## Openings and references
#
# Apertures close the cavity where radiation leaves it, with one LEH aperture at the outer
# end of each bore and one aperture at the outer end of the waist gap. Apertures are
# transparent and record the flux through them. With the apertures in place, the view
# factors from each element should sum to one, so Sinkhorn scaling can balance them.

openings = [aperture(:leh_top, disk_mesh(Rleh, zL; nr = 3, nphi = 24, up = false); surface = DiskSurface(center = (0, 0, zL))),
            aperture(:leh_bottom, disk_mesh(Rleh, -zL; nr = 3, nphi = 24, up = true); surface = DiskSurface(center = (0, 0, -zL))),
            aperture(:gap, cylinder_mesh(Rout, -g2, g2; nz = 1, nphi = 180, inward = true); surface = CylinderSurface(Rout))]
flat = Target([remeshed.target.components; openings])
curved = Target([fitted; openings])
nothing #hide

# A second CAD model repeats the same steps at half the element size on the walls,
# 0.25 mm, and at 0.1 mm on the capsule.

fine = remesh_cavity(0.25, 0.1).target
curved_fine = Target([reduce(vcat, [curved_components(c; reference = facets[c.name]) for c in fine.components]);
                      openings])
@printf("%d elements\n", nelements(curved_fine))

# The reference model is the same cavity built from Briareus primitives on structured
# grids, with every piece on its exact surface. It contains the walls of the two halves,
# the end caps, the bores, the two waist-gap faces, and the capsule. The primitive
# [`hohlraum`](@ref) with the same dimensions is the thin-walled idealization of this
# cavity, with flush LEHs and no gap. The `models` list collects every target that the
# comparison below uses.

function primitives(; hw, hc)
    nphi = 8 * ceil(Int, 2π * R / hw / 8)
    nz, nr = ceil(Int, (h - g2) / hw), ceil(Int, (R - Rleh) / hw)
    (; capsule_ntheta, capsule_nphi) = capsule_counts(rc, hc)
    au = gold()
    wall(z0, z1) = cylinder_mesh(R, z0, z1; nz, nphi, inward = true)
    disk(z) = DiskSurface(center = (0, 0, z))
    parts = [Component(:wall_top, wall(g2, h), au; surface = CylinderSurface(R)),
             Component(:wall_bottom, wall(-h, -g2), au; surface = CylinderSurface(R)),
             Component(:cap_top, annulus_mesh(Rleh, R, h; nr, nphi, up = false), au; surface = disk(h)),
             Component(:cap_bottom, annulus_mesh(Rleh, R, -h; nr, nphi, up = true), au; surface = disk(-h)),
             Component(:bore_top, cylinder_mesh(Rleh, h, zL; nz = 1, nphi = nphi ÷ 2), au; surface = CylinderSurface(Rleh)),
             Component(:bore_bottom, cylinder_mesh(Rleh, -zL, -h; nz = 1, nphi = nphi ÷ 2), au; surface = CylinderSurface(Rleh)),
             Component(:gap_top, annulus_mesh(R, Rout, g2; nr = 1, nphi, up = false), au; surface = disk(g2)),
             Component(:gap_bottom, annulus_mesh(R, Rout, -g2; nr = 1, nphi, up = true), au; surface = disk(-g2)),
             Component(:capsule, sphere_mesh(rc; ntheta = capsule_ntheta, nphi = capsule_nphi), ablator();
                       surface = SphereSurface(rc))]
    return Target([parts; openings])
end
models = ["flat 0.5" => flat, "fitted 0.5" => curved, "prim. 0.5" => primitives(hw = 0.5, hc = 0.15),
          "fitted 0.25" => curved_fine, "prim. 0.25" => primitives(hw = 0.25, hc = 0.05),
          "hohlraum()" => hohlraum(; length = 2h, radius = R, leh_radius = Rleh, capsule_radius = rc,
                                   h = 0.25, capsule_h = 0.05)]
nothing #hide

# ## Radiation from a prescribed wall source
#
# A diffusely emitting sphere irradiates every surface that sees the whole sphere as a
# point source at its center would. The capsule view factors to the LEHs, bores, caps,
# and wall therefore equal the solid angles that these surfaces subtend from the center,
# divided by 4π. For the LEH at each end, this fraction is ``(1 - \cos\theta_L)/2``, with
# ``\cos\theta_L = z_L/\sqrt{z_L^2 + r_L^2}``. Differences of such cosines give the
# fractions for the bore, the cap, and the wall.
#
# The identity does not hold for the waist-gap faces and exit, which see the capsule
# through a 20 µm slot and are partly hidden from it. The `group` function below sorts
# elements by location, so that the comparison treats the CAD components and the
# primitive components in the same way.

function group(t, e)
    c = t.components[t.elem_comp[e]]
    c.kind === :aperture && return startswith(String(c.name), "leh") ? :leh : :gap_exit
    startswith(String(c.name), "capsule") && return :capsule
    p, n = t.elem_centroid[e], t.elem_normal[e]
    abs(n[3]) > 0.5 && return abs(p[3]) > h - 0.01 ? :cap : :gap_faces
    return hypot(p[1], p[2]) < (Rleh + R) / 2 ? :bore : :wall
end
cosine(z, r) = z / hypot(z, r)
solid_angle_fraction = Dict(:leh => 1 - cosine(zL, Rleh), :bore => cosine(zL, Rleh) - cosine(h, Rleh),
                            :cap => cosine(h, Rleh) - cosine(h, R), :wall => cosine(h, R) - cosine(g2, R))
nothing #hide

# In place of the laser, a prescribed source heats the inner wall with two Gaussian rings
# per half, at ``|z| = 3.9`` mm and 2.2 mm. These rings represent the outer-cone and
# inner-cone spots. The `drive` function integrates the source over each wall element by
# quadrature, so every model receives the same power wherever its elements lie. The gold
# converts 90% of that power into x rays. A laser drive works the same way, with
# [`DepositionOperator`](@ref) tracing the beams onto the CAD elements, including the
# washers and bores.

source(z) = exp(-((abs(z) - 3.9) / 0.8)^2) + 0.6 * exp(-((abs(z) - 2.2) / 0.8)^2)   # TW/mm²
function drive(t)
    P = zeros(nelements(t))
    for e in 1:nelements(t)
        group(t, e) === :wall || continue
        points, weights, _ = element_quadrature(t, e, 2)
        P[e] = sum(w * source(p[3]) for (p, w) in zip(points, weights))
    end
    return P
end
nothing #hide

# The table below compares the models. Its first rows describe the geometry and the view
# factors before balancing:
#
# - the element count and the time to compute the view factors;
# - the largest row-sum error, separately for the wall, caps, and capsule and for the
#   bores, gap faces, and LEHs;
# - the largest relative error in the capsule view factors to the LEHs, bores, caps, and
#   wall, measured against the solid angles;
# - the capsule area relative to ``4\pi r^2``.
#
# After Sinkhorn balancing, the remaining rows give the radiosity solution. They list the
# mean incident flux on the capsule and its deviation from the primitives at 0.25 mm.
# [`legendre_moments`](@ref) gives the capsule moments ``a_2/a_0`` and ``a_4/a_0``, and
# [`energy_balance`](@ref) returns the fractions of the x-ray source lost through the LEHs
# and the gap.

function analyze(t)
    seconds = @elapsed F = view_factors(t)
    groups = [group(t, e) for e in 1:nelements(t)]
    ce = closure_error(F)
    closure(gs) = maximum(abs(ce[e]) for e in eachindex(ce) if groups[e] in gs)
    cap = findall(==(:capsule), groups)
    A = t.elem_area
    row(g) = sum(A[i] * F[i, j] for i in cap for j in findall(==(g), groups); init = 0.0) / sum(A[cap])
    rows = :bore in groups ? maximum(abs(row(g) / f - 1) for (g, f) in solid_angle_fraction) : NaN
    enforce_closure!(F, A)
    sol = solve(RadiationModel(t; F), drive(t))
    a = legendre_moments(sol.H, t, cap; lmax = 4)
    b = energy_balance(sol)
    lost(prefix) = sum((v for (k, v) in b.escaped if startswith(String(k), prefix)); init = 0.0) / b.source
    return (; N = nelements(t), seconds, closure = closure((:wall, :cap, :capsule)),
            closure_narrow = closure((:bore, :gap_faces, :leh)), rows, area = sum(A[cap]) / (4π * rc^2) - 1,
            H = sum(sol.H[cap] .* A[cap]) / sum(A[cap]), P2 = a[3] / a[1], P4 = a[5] / a[1],
            leh = lost("leh"), gap = lost("gap"), sol, cap, t)
end
results = [name => analyze(t) for (name, t) in models]
let ref = results[5][2]
    function rowfmt(label, f, fmt)
        print(rpad(label, 34))
        foreach(r -> print(lpad(Printf.format(Printf.Format(fmt), f(r[2])), 12)), results)
        println()
    end
    print(rpad("", 34)); foreach(r -> print(lpad(r[1], 12)), results); println()
    rowfmt("elements", r -> r.N, "%d")
    rowfmt("view factors (s)", r -> r.seconds, "%.1f")
    rowfmt("|row sum - 1|: wall, caps, capsule", r -> r.closure, "%.1e")
    rowfmt("  bores, gap faces, LEHs", r -> r.closure_narrow, "%.1e")
    rowfmt("capsule rows / solid angles - 1", r -> r.rows, "%.1e")
    rowfmt("capsule area / 4πr² - 1", r -> r.area, "%.1e")
    rowfmt("capsule flux H (TW/mm²)", r -> r.H, "%.5f")
    rowfmt("H / H(prim. 0.25) - 1", r -> r.H / ref.H - 1, "%+.1e")
    rowfmt("a₂/a₀ (%)", r -> 100r.P2, "%+.3f")
    rowfmt("a₄/a₀ (%)", r -> 100r.P4, "%+.3f")
    rowfmt("LEH loss / source", r -> r.leh, "%.5f")
    rowfmt("gap loss / source", r -> r.gap, "%.5f")
end

# The first three columns compare the flat CAD model, the fitted CAD model, and the
# primitives, all at 0.5 mm on the walls and 0.15 mm on the capsule. The next two columns
# repeat the fitted CAD model and the primitives at 0.25 mm on the walls, with 0.1 mm and
# 0.05 mm on their capsules. The thin-walled [`hohlraum`](@ref) at 0.25 mm fills the last
# column.
#
# - The capsule view factors match the solid angles within 1.2e-3 in every CAD and
#   primitive model. Before balancing, the wall, cap, and capsule row sums miss one by up
#   to 1%, in the primitives as in the CAD models, compared with 0.14% in `hohlraum()`.
#   The rows for the narrow faces and the LEHs miss by up to 7%. These elements see other
#   elements only partly, past the rim of a bore or into the gap, where a single line of
#   sight determines visibility. Balancing restores the row sums.
# - At the same element size, the CAD models and the primitives agree on the capsule flux
#   within 0.06%, on ``a_2/a_0`` within 0.1 percentage points, and on the LEH loss within
#   0.11%. At 0.25 mm, the corresponding differences are 0.03%, 0.05 points, and 0.03%.
#   Both kinds of model change by more than these margins between 0.5 mm and 0.25 mm,
#   where ``a_2/a_0`` rises by 0.35 points. The primitives at 0.2 mm give 10.92%, so
#   ``a_2/a_0`` has not yet converged at 0.25 mm.
# - The capsule mesh sets ``a_4/a_0``. The remeshed CAD capsule, with compact elements,
#   gives −0.78% to −0.81% at both sizes tried, 0.15 mm and 0.1 mm. The primitives'
#   latitude-longitude capsule gives −1.01% at 0.15 mm and −0.82% at 0.05 mm.
# - The flat and fitted CAD models agree on these integrated quantities within the same
#   margins, although the flat capsule falls 0.13% short of the true capsule area. Flat
#   facets misstate the exchange between neighboring elements, but that error sums out
#   over a cavity, as the [Integrating sphere](@ref) tutorial shows. The view factors cost
#   about the same in both models. Neighboring flat elements, folded across the wall
#   strips, exchange through the exact double contour integral over their outlines, which
#   average 14 edges. Curved elements exchange point to point on the fitted surface.
# - The thin-walled `hohlraum()` loses 3.3% more through its flush LEHs, and its
#   ``a_2/a_0`` is 0.77 points lower. The 0.1 mm bores and the waist gap matter at this
#   level, and the CAD model retains them.
#
# The figure below plots the incident flux on the capsule, normalized by its mean, against
# the cosine of the polar angle. The CAD models appear as one point per element. The
# primitive capsule is divided into latitude bands, and the flux on each band is the same
# at every azimuth. Straight lines through the band means form the reference curves for
# the primitives, dashed at 0.5 mm and solid at 0.25 mm. The right panel shows the
# difference between each model and the curve for the primitives at 0.25 mm.

function band_curve(r)
    μ = [round(normalize(r.t.elem_centroid[e])[3]; digits = 6) for e in r.cap]
    bands = sort(unique(μ))
    mean_H = [sum(r.sol.H[r.cap][μ .== b]) / count(==(b), μ) / r.H for b in bands]
    return function (x)
        bands[1] <= x <= bands[end] || return NaN                 # beyond the polar bands
        k = min(searchsortedlast(bands, x), length(bands) - 1)
        w = (x - bands[k]) / (bands[k+1] - bands[k])
        return (1 - w) * mean_H[k] + w * mean_H[k+1]
    end
end
reference = band_curve(results[5][2])
fig = Figure(size = (820, 380))
ax = Axis(fig[1, 1], xlabel = "cos θ on the capsule", ylabel = "H / ⟨H⟩", title = "Incident flux on the capsule")
dx = Axis(fig[1, 2], xlabel = "cos θ on the capsule", ylabel = "difference (%)",
          title = "Difference from prim. 0.25")
for (name, marker, markersize) in (("flat 0.5", :rect, 5), ("fitted 0.5", :circle, 5), ("fitted 0.25", :circle, 3))
    r = Dict(results)[name]
    μ = [normalize(r.t.elem_centroid[e])[3] for e in r.cap]
    y = r.sol.H[r.cap] ./ r.H
    scatter!(ax, μ, y; marker, markersize, label = "CAD, $name")
    scatter!(dx, μ, 100 .* (y .- reference.(μ)); marker, markersize)
end
μs = range(-1, 1; length = 401)
for (k, linestyle) in ((3, :dash), (5, :solid))
    name, r = results[k]
    curve = band_curve(r)
    lines!(ax, μs, curve.(μs); color = :black, linestyle, label = name)
    lines!(dx, μs, 100 .* (curve.(μs) .- reference.(μs)); color = :black, linestyle)
end
axislegend(ax; position = :ct)
fig

# Element by element, the CAD model at 0.25 mm tracks the primitives at 0.25 mm within a
# few hundredths of a percent of the mean flux. At 0.5 mm, the CAD models and the
# primitives depart from that curve by similar amounts, up to 0.3% toward the poles. This
# departure comes from the wall resolution, which the CAD models share with the
# primitives. The flat and fitted elements differ from each other by less than the
# departure.

# ## What this checks
#
# - [`orient_mesh`](@ref) repairs the windings. Every part, loaded with 30% of its facets
#   reversed, becomes a closed solid whose signed volume falls short of its exact volume
#   only by the faceting deficit. The deficit is 5e-4 for the 120-gon walls and washers
#   and about 3e-3 for the coarser capsule and tent spheres.
# - The cavity selection passes two checks. From the capsule center, the tent cups seal a
#   pocket with no open area. Without the tent, [`enclosure`](@ref) keeps exactly the
#   cavity surfaces, namely the inner walls, caps, bores, gap faces, and capsule. Its
#   open-area estimate at 512 rays per element matches the LEH area plus the gap-exit
#   area, less the part that the mount intercepts, within 0.6%. This deviation is
#   consistent with the sampling spread.
# - [`remesh_mesh`](@ref) turns 4.7 mm strips into elements as compact as squares, which
#   [`coarsen_mesh`](@ref) cannot do, and conserves the area within round-off.
# - [`fit_surfaces`](@ref) recovers the 2.875 mm wall radius, the 1.55 mm bore radius, and
#   the 0.9 mm capsule radius to nine digits from the CAD facets. The fitted capsule area
#   equals 4πr² within round-off.
# - [`cad_target`](@ref), applied to the parts as read, reproduces the target built by
#   hand in a single call, with exactly the same component names, element areas, and
#   normals. Its [`parts`](@ref) are the parts as read, in their original order.
# - In the radiation solution, the capsule view factors to the LEHs, bores, caps, and wall
#   match the solid angles that these surfaces subtend from the capsule center within
#   1.2e-3. For the flat and fitted CAD models, the capsule flux, its ``a_2/a_0`` and
#   ``a_4/a_0``, and the LEH and gap losses match the same cavity built from Briareus
#   primitives at the same element size. The differences are smaller than the change that
#   halving the element size makes, and the flat and fitted view factors cost about the
#   same.
# - The thin-walled [`hohlraum`](@ref) differs from both the CAD models and the primitives
#   by more. Its LEH loss is 3.3% larger, and its ``a_2/a_0`` is 0.8 points lower.
