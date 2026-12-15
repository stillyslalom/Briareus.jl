# This file finds the radiating cavity around a point, which is the set of elements of a
# target, typically an imported CAD assembly, that bound the free space containing the
# point.

"""
    Enclosure

Result of `enclosure`: the reduced `target`, and how it was cut from `source`.

- `target`: the components of `source` cut to their kept patches. Components left empty
  are dropped, or stay as obstacles with `obstacles = true`.
- `index[i]`: the element of `source` that element `i` of `target` is. A trimmed element
  of `target` covers the lit portion of its source element.
- `kept[e]`: whether element `e` of `source` passed the selection. Both sides of a
  two-sided patch are kept when either passes, and the elements of the `keep` parts are
  kept whatever their flux, so `target` can contain elements with `kept` false.
- `flux[e]`: the relative flux on element `e` of `source` that determined the
  selection (`NaN` for elements beyond `radius`, which cast no rays); see `enclosure`.
- `escape`: the fraction of the rays from the point that leave the bounding sphere or
  reach infinity, which is the solid-angle fraction of the openings seen from the point.
- `open_area`: Σ over kept elements of area × the fraction of the rays of the element
  that escape (mm²). By reciprocity this estimates the open area of the cavity, that
  is, its entrance holes where no aperture or window closes them.
- `leak_area`: the same sum over rays that end on dropped elements (mm²), which is the
  radiation that the kept set sends to surfaces that the reduced target no longer has.
- `return_area`: the radiation that those surfaces would send back, Σ over kept
  elements of area × the mean over the rays of the element of `albedo × flux` at the
  dropped element hit (mm², in units of the reference flux). It is the error of the
  cut, to compare with `open_area`, which leaves through the openings, and with the area
  of the cavity.
- `back_area`: the sum over rays that end on one-sided surfaces seen from behind
  (mm²), which also absorb without radiating in the full target.
- `back`: the fraction of the rays from the point whose first hit was a one-sided
  surface seen from behind. It is 1 for a point inside the capsule, and otherwise a sign
  of wrongly oriented surfaces.
- `rays`: the rays cast per element.
"""
struct Enclosure
    target::Target
    source::Target
    point::Vec3
    index::Vector{Int}
    kept::BitVector
    flux::Vector{Float64}
    escape::Float64
    open_area::Float64
    leak_area::Float64
    return_area::Float64
    back_area::Float64
    back::Float64
    rays::Int
end

"""
    enclosure(target, point = (0, 0, 0); threshold = 0.05, albedo = 0.9, rays = 64,
              points = 8, point_rays = 4096, radius = Inf, seed = 1, trim = true,
              keep = (), obstacles = false) -> Enclosure
    enclosure(components, point; kwargs...)

The elements of `target` that bound the free-space region containing `point` (mm). They
are returned as a new `Target` (`enc.target`) with each component cut to those patches,
with diagnostics (`Enclosure`; `show` lists the elements and area kept per component).
Imported CAD assemblies model a target as closed solids, with outer faces, end faces
and mounting structure that cannot exchange radiation with the cavity, while view
factors cost O(n²) in the elements. Only element sides that face the free space are
found, which are the fronts of one-sided surfaces and either side of two-sided ones.
CAD windings must therefore be made consistent first (`orient_mesh`,
`visrad_target(...; orient = true)`).

The selection uses the flux that an isotropic source at the point would put on each
element, directly and after diffuse re-emission from the surfaces with the uniform
albedo `albedo`. This albedo is a geometric weight and does not come from the materials.
Every element within `radius` of the point casts `rays` rays from random points on it,
in cosine-weighted directions stratified in angle, against the facets of the target.
Apertures are transparent, as everywhere. The flux is gathered along the rays:

    Eⱼ = E⁰ⱼ + albedo × (mean of E over the element sides that the rays of j hit first).

Rays that escape, by leaving the sphere of `radius` about the point or hitting nothing,
contribute nothing, and so do rays that meet a one-sided surface from behind. `E⁰ⱼ` is
the direct flux, cos θ/(4π d²) averaged over `points` random points on the element, and
zero where the line of sight to the point is blocked. Lines of sight, and the rays from
the point, pass through surfaces seen from behind, so the point may lie inside the
capsule. The iteration (Gauss–Seidel in element order, to 10⁻⁶) starts from `E⁰`.
Elements with `E ≥ threshold × E_ref` are kept. `E_ref` is the mean flux on the element
sides that `point_rays` rays from the point (a Fibonacci lattice) first hit, which sets
the scale of the cavity. `enc.flux` contains `E/E_ref`. On a NIF CAD workspace (155k
elements) the selection takes a few seconds on a desktop.

Each element gathers through separate rays, which sample its whole view whatever its size or
shape. A small patch or sliver deep in a recess or behind a shield is therefore found
through the surfaces around it, which have a view of the cavity. Surfaces outside, such as
outer walls and the far sides of mounts, get no flux at all. A surface with a view of the
cavity only through an opening, such as mounting structure beyond an entrance hole, gets
about `albedo` × its view factor to the cavity. It also gets the flux that its neighbors
outside gather in turn, attenuated by `albedo` at each step, so structure outside is not
selected through its view of itself. The default threshold 0.05 drops a surface facing a
hole of radius a from more than about 4a away on its axis. The rim of a hole in a thick wall
has about half its view on the cavity and is kept. With `threshold = 0`, every element with
any flux at all is kept, that is, everything connected to the cavity by lines of sight,
however weakly, within the bound set by `radius`. The random numbers come from `seed` and
the element index, so the result does not depend on the thread count. An element whose flux
is within the sampling noise of the threshold can fall either way.

`trim = true` removes the selected surface that lies in contact behind another surface,
which matters where the parts of an assembly touch. A washer that rests on a hohlraum
end has a face that is open inside the hole and lies behind the wall beyond it. An
element across the edge of the hole would otherwise radiate from its hidden portion
too, and the gathered flux spreads along the gap between the parts by about one element
per reflection.

A triangle is covered when at least half of its diffuse rays end on an opaque surface
within a quarter of the element size, which is the square root of the element area. Only
surfaces within 60° of parallel to the triangle count, so the walls of a corner do not
cover it. An element whose triangles are all covered is dropped. An element with a
covered portion is cut along the contact edge: each triangle is divided into as many as
16, and the element keeps the open sub-triangles. The selection is then repeated without
the covered surface.

Trimming applies to deep contacts only. Covered elements that share a vertex or cover
one another across the gap form a contact region, and a region is trimmed when more than
7/8 of the rays from each triangle of one of its elements end on the covering surface. Two facing strips a few gap
widths wide, such as the waist faces of two hohlraum halves, therefore stay whole. The
faces of a gap wider than about a fifth of the element size are not covered. Apertures
and elements on a `DiskSurface` are not trimmed. `trim = false` selects whole elements
by their flux only.

`keep` names parts or components whose elements are all kept, whatever their flux, such
as a backlighter foil outside the cavity that the laser irradiates. With
`obstacles = true`, the portion of each opaque component that the selection leaves out
stays in `enc.target` as the obstacle component `<name>/outside` of the same part
(`Component(...; kind = :obstacle)`). The laser and lines of sight then meet the whole
assembly, while the radiation model has unknowns for the cavity and the `keep` parts
only. Laser light that meets an obstacle is the loss `<part>_outside` of
`component_power`.

Removing elements outside the view of the cavity does not change the radiosity of the
rest. Removing a surface seen through an opening turns the radiation that it would have
returned into an escape, which `return_area` estimates against `open_area`; a lower
`threshold` reduces it when it matters. Thin films that CAD models as solids, such as a
capsule tent or an entrance-hole window, bound the free space like walls. With the
point inside a tent, the result is the pocket of the tent around the capsule, with
`open_area` near zero. Such parts should be left out of the target, since they transmit
x-rays at their thickness, or the point should be placed on the side wanted.
"""
function enclosure(t::Target, point = (0.0, 0.0, 0.0); threshold::Real = 0.05, albedo::Real = 0.9,
                   rays::Integer = 64, points::Integer = 8, point_rays::Integer = 4096,
                   radius::Real = Inf, seed::Integer = 1, trim::Bool = true, keep = (),
                   obstacles::Bool = false)
    rays > 0 && points > 0 && point_rays > 0 ||
        throw(ArgumentError("rays, points and point_rays must be positive"))
    threshold >= 0 || throw(ArgumentError("threshold must not be negative"))
    0 <= albedo < 1 || throw(ArgumentError("albedo must lie in [0, 1)"))
    p = Vec3(point...)
    R = Float64(radius)
    N = nelements(t)
    held = falses(N)
    held[elements(t, (Symbol(n) for n in keep)...)] .= true
    select(tg) = _select_elements(tg, p, R, Float64(threshold), Float64(albedo), Int(rays), Int(points),
                                  Int(point_rays), UInt64(seed))
    sel = select(t)
    # `src` is the target that the selection ran on, and `from` gives the element of t for
    # each of its elements.
    src, from = t, collect(1:N)
    if trim
        open, trims = _open_elements(t, sel.kept, held, Int(rays), UInt64(seed))
        if !all(open) || !isempty(trims)
            # The selection is repeated without the covered surface, which had passed
            # flux along the contact gaps to the elements beyond them.
            src, from = _cut_target(t, open, trims, obstacles)
            sel = select(src)
        end
    end
    sub, index = _cut_target(src, sel.kept .| held[from], Dict{Int,BitVector}(), obstacles)
    kept = falses(N)
    kept[from] = sel.kept
    flux = [norm(t.elem_centroid[e] - p) <= R ? 0.0 : NaN for e in 1:N]
    flux[from] = sel.flux
    return Enclosure(sub, t, p, from[index], kept, flux, sel.escape, sel.open_area, sel.leak_area,
                     sel.return_area, sel.back_area, sel.back, Int(rays))
end

# Selects the elements of `t` by the gathered flux, as `enclosure` describes, and returns
# `(; kept, flux, escape, open_area, leak_area, return_area, back_area, back)` with the
# meanings of the fields of `Enclosure`.
function _select_elements(t::Target, p::Vec3, R::Float64, threshold::Float64, albedo::Float64, rays::Int,
                          points::Int, point_rays::Int, seed::UInt64)
    N = nelements(t)
    ε = _ray_eps(t)
    cand = Bool[norm(t.elem_centroid[e] - p) <= R for e in 1:N]
    hits = zeros(Int32, rays, N)
    E0 = zeros(N)
    _cast_elements!(hits, E0, t, cand, p, R, ε, seed, points)
    E = _gather_flux(hits, E0, albedo, threshold == 0)
    firsts, escape, back = _point_rays(t, p, R, ε, point_rays)
    seen = filter(>(0), firsts)
    Eref = isempty(seen) ? 0.0 : sum(E[e] for e in seen) / length(seen)
    Eref > 0 || throw(ArgumentError("no element front side is visible from $(Tuple(p)) " *
                                    "($(round(100back; digits = 1))% of rays first strike a " *
                                    "back face); check the cavity point and surface orientation"))
    flux = [cand[e] ? E[e] / Eref : NaN for e in 1:N]
    kept = BitVector(cand[e] && (threshold == 0 ? E[e] > 0 : flux[e] >= threshold) for e in 1:N)
    open_area = leak_area = return_area = back_area = 0.0
    for e in 1:N
        kept[e] || continue
        w = t.elem_area[e] / rays
        for h in view(hits, :, e)
            if h == 0
                open_area += w
            elseif h < 0
                back_area += w
            elseif !kept[h]
                leak_area += w
                return_area += w * albedo * E[h] / Eref
            end
        end
    end
    return (; kept, flux, escape, open_area, leak_area, return_area, back_area, back)
end

enclosure(cs::AbstractVector{<:Component}, point = (0.0, 0.0, 0.0); kwargs...) =
    enclosure(Target(collect(Component, cs)), point; kwargs...)

# Returns the parameter at which the ray o + s d (|d| = 1) leaves the sphere of radius R
# about p, with 0 when it starts outside and moves away, and Inf for an unbounded region.
@inline function _sphere_exit(o, d, p, R)
    isinf(R) && return Inf
    q = o - p
    b = dot(q, d)
    disc = b^2 - (dot(q, q) - R^2)
    return max(-b + sqrt(max(disc, 0.0)), 0.0)
end

# Returns the element side that a ray along d hits on triangle k. It is the element of
# the front when the ray meets the front, or else that of the back, with -1 for an
# unmodeled (one-sided) back.
@inline function _side_hit(t::Target, k, d)
    e = dot(d, t.tri_normal[k]) < 0 ? t.tri_front[k] : t.tri_back[k]
    return e == 0 ? Int32(-1) : Int32(e)
end

# Casts diffuse rays and computes the direct flux from every candidate element. Column e
# of `hits` (rays × elements) and E0[e] are written only by element e, in blocks handed
# out dynamically (`_tforeach`).
function _cast_elements!(hits::Matrix{Int32}, E0::Vector{Float64}, t::Target, cand::Vector{Bool},
                         p::Vec3, R::Float64, ε::Float64, seed::UInt64, npts::Int)
    N = size(hits, 2)
    block = 64
    _tforeach(cld(N, block)) do b
        for e in (b-1)*block+1:min(b * block, N)
            cand[e] && _cast_element!(hits, E0, t, e, p, R, ε, seed, npts)
        end
    end
    return hits
end

# Returns a uniform random point on element e (a triangle chosen by area, then a point
# on it), the normal of its radiating side there, and the advanced random state.
@inline function _element_point(t::Target, e, side, tris, Atot, s)
    s, u0 = _uniform(s); s, u1 = _uniform(s); s, u2 = _uniform(s)
    j, acc = 0, u0 * Atot
    for jj in tris
        t.tri_area[jj] > 0 || continue
        j = jj
        acc -= t.tri_area[jj]
        acc < 0 && break
    end
    a = sqrt(u1)
    x = t.tri_v0[j] + a * (1 - u2) * t.tri_e1[j] + a * u2 * t.tri_e2[j]
    return x, side * t.tri_normal[j], s
end

function _cast_element!(hits, E0, t::Target, e::Int, p::Vec3, R::Float64, ε::Float64, seed::UInt64,
                        npts::Int)
    k = size(hits, 1)
    tris = t.elem_tris[e]
    side = t.elem_side[e]
    Atot = sum(t.tri_area[j] for j in tris)
    s = _splitmix(seed ⊻ (UInt64(e) * 0xd1b54a32d192ed03))[2]
    for r in 1:k
        x, n, s = _element_point(t, e, side, tris, Atot, s)
        s, u3 = _uniform(s); s, u4 = _uniform(s)
        d = _stratified_direction(n, r, k, u3, u4)
        o = x + ε * n
        th, id = closest_hit(t.bvh, o, d, _sphere_exit(o, d, p, R))
        hits[r, e] = id == 0 ? Int32(0) : _side_hit(t, id, d)
    end
    # direct flux of a unit isotropic source at p
    E = 0.0
    for _ in 1:npts
        x, n, s = _element_point(t, e, side, tris, Atot, s)
        v = p - x
        L = norm(v)
        c = dot(n, v) / L
        c > 0 || continue
        _first_side(t, p, -v / L, L * (1 - 1e-9) - 2ε, ε)[1] == 0 || continue
        E += c / (4π * L^2)
    end
    E0[e] = E / npts
    return nothing
end

# Returns the cosine-weighted direction about the normal `n` for ray `r` of `k`, stratified
# in sin²θ, from the uniform numbers `u` and `v`.
@inline function _stratified_direction(n, r, k, u, v)
    w = (r - 1 + u) / k
    st, ct = sqrt(w), sqrt(1 - w)
    φ = 2π * v
    b1, b2 = _ortho_basis(n)
    return ct * n + st * (cos(φ) * b1 + sin(φ) * b2)
end

# Returns the first element side that a ray from p along d (unit) meets within `left`,
# passing through one-sided surfaces seen from behind (0 for none), and whether the first
# surface that it met was one of those.
function _first_side(t::Target, p::Vec3, d::Vec3, left::Float64, ε::Float64)
    o = p
    back = false
    for i in 1:256
        left > 0 || break
        th, id = closest_hit(t.bvh, o, d, left)
        id == 0 && break
        e = _side_hit(t, id, d)
        e > 0 && return e, back
        i == 1 && (back = true)
        o += (th + ε) * d
        left -= th + ε
    end
    return Int32(0), back
end

# Returns the element side that each of n rays from the point (a Fibonacci lattice)
# first meets (0 for none within the sphere of radius R), the escaping fraction, and the
# fraction whose first surface was seen from behind.
function _point_rays(t::Target, p::Vec3, R::Float64, ε::Float64, n::Integer)
    first = zeros(Int32, n)
    nback = 0
    golden = π * (3 - sqrt(5))
    for i in 0:n-1
        z = 1 - (2i + 1) / n
        ρ = sqrt(max(1 - z^2, 0.0))
        d = Vec3(ρ * cos(i * golden), ρ * sin(i * golden), z)
        e, back = _first_side(t, p, d, R, ε)
        first[i+1] = e
        nback += back
    end
    return first, count(==(0), first) / n, nback / n
end

# Gathers the flux E = E0 + albedo × (mean of E over the ray hits of each element), by
# Gauss–Seidel sweeps in element order from E0 (monotone from below) to a relative
# change of 1e-6. With `positive`, the sweeps also continue until no element turns
# positive.
function _gather_flux(hits::Matrix{Int32}, E0::Vector{Float64}, albedo::Float64, positive::Bool;
                      tol = 1e-6, maxiter::Integer = 100_000)
    k, N = size(hits)
    E = copy(E0)
    w = albedo / k
    for _ in 1:maxiter
        δ = 0.0
        turned = false
        for j in 1:N
            g = 0.0
            @inbounds for r in 1:k
                h = hits[r, j]
                h > 0 && (g += E[h])
            end
            v = E0[j] + w * g
            δ = max(δ, v - E[j])
            turned |= E[j] == 0 && v > 0
            E[j] = v
        end
        δ <= tol * maximum(E) && !(positive && turned) && break
    end
    return E
end

# Returns the four triangles that the edge midpoints divide the triangle (a, b, c) into,
# with its orientation. `mid` returns the midpoint of two corners.
@inline function _split4(a, b, c, mid)
    ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
    return ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))
end

# Returns the 16 triangles of two such divisions, in a fixed order.
@inline function _split16(a, b, c, mid)
    q = _split4(a, b, c, mid)
    return (_split4(q[1]..., mid)..., _split4(q[2]..., mid)..., _split4(q[3]..., mid)...,
            _split4(q[4]..., mid)...)
end

_midpoint(a::Vec3, b::Vec3) = (a + b) / 2

# Returns two fractions of the `rays` diffuse rays from the triangle (a, b, c), on the side
# of its normal `n`: the rays that end within the distance `reach` on an opaque surface
# within 60° of parallel to the triangle, and those that end on such a surface within
# `4reach`. The walls of a corner, which stand across the triangle, do not count. The
# first fraction measures the cover of the triangle. It stays below 1 in a contact,
# because a grazing ray travels farther than `reach` before it crosses the gap. The second
# fraction measures the depth of the triangle in the contact, since the rays that it
# misses leave past the contact edge. The triangles that the rays of the first fraction
# end on are added to `cover`.
function _covered_fraction(t::Target, a::Vec3, b::Vec3, c::Vec3, n::Vec3, ε::Float64, reach::Float64,
                           rays::Int, s::UInt64, cover::Vector{Int32})
    e1, e2 = b - a, c - a
    near = far = 0
    for r in 1:rays
        s, u1 = _uniform(s); s, u2 = _uniform(s); s, u3 = _uniform(s); s, u4 = _uniform(s)
        q = sqrt(u1)
        x = a + q * (1 - u2) * e1 + q * u2 * e2
        τ, id = closest_hit(t.bvh, x + ε * n, _stratified_direction(n, r, rays, u3, u4), 4reach)
        (id != 0 && abs(dot(t.tri_normal[id], n)) > 0.5) || continue
        far += 1
        if τ <= reach
            near += 1
            push!(cover, id)
        end
    end
    return near / rays, far / rays
end

# Finds the selected surface of `t` that lies in contact behind another surface, such as
# the portion of a washer face behind the wall that the washer rests on. A triangle is
# covered when at least half of its diffuse rays end on an opaque surface within a
# quarter of the element size (the square root of the element area), on each radiating
# side of its patch. The result is `(open, trims)`. `open[e]` is `false` for the elements
# of `kept` whose triangles are all covered. An element with a covered portion is cut:
# each triangle is divided into 16, and `trims` contains the mask of the open
# sub-triangles in the order of `_split16`, keyed by the first triangle of the patch.
# Apertures, elements of `held`, and elements of components on a `DiskSurface`, whose
# area comes from the patch outline, are left as they are. So are the patches of a shallow
# contact, such as two facing strips a few gap widths wide (`_keep_shallow_contacts!`).
function _open_elements(t::Target, kept::BitVector, held::BitVector, rays::Int, seed::UInt64)
    ε = _ray_eps(t)
    fronts = [e for e in 1:nelements(t) if t.elem_side[e] == 1 && !held[e] &&
              (kept[e] || (b = t.tri_back[first(t.elem_tris[e])]; b > 0 && kept[b])) &&
              (c = t.components[t.elem_comp[e]]; c.kind === :surface && !(c.surface isa DiskSurface))]
    out = Vector{Union{Nothing,Bool,BitVector}}(nothing, length(fronts))
    deep = fill(false, length(fronts))
    cover = Vector{Vector{Int}}(undef, length(fronts))
    block = 16
    _tforeach(cld(length(fronts), block)) do b
        for i in (b-1)*block+1:min(b * block, length(fronts))
            out[i], deep[i], cover[i] = _trim_patch(t, fronts[i], ε, rays, seed)
        end
    end
    _keep_shallow_contacts!(out, deep, cover, t, fronts)
    open = trues(nelements(t))
    trims = Dict{Int,BitVector}()
    for (i, f) in enumerate(fronts)
        o = out[i]
        o === nothing && continue
        k = first(t.elem_tris[f])
        if o === false
            b = t.tri_back[k]
            open[f] = false
            b > 0 && (open[b] = false)
        else
            trims[k] = o
        end
    end
    return open, trims
end

# Resets to open the covered patches of a shallow contact. A contact region is a set of
# patches with covered surface that are connected, either through a shared vertex or
# across the contact, where one patch covers the other. The region is deep when one of
# its patches is `deep`, and only deep regions are trimmed. `out`, `deep`, and `cover` are
# the outcomes of `_trim_patch` for the front elements `fronts`.
function _keep_shallow_contacts!(out, deep::Vector{Bool}, cover::Vector{Vector{Int}}, t::Target,
                                 fronts::Vector{Int})
    tol = 1e-9 * max(t.scale, 1.0)
    key(v) = (round(Int, v[1] / tol), round(Int, v[2] / tol), round(Int, v[3] / tol))
    at = Dict{NTuple{3,Int},Vector{Int}}()
    corners = Vector{Vector{NTuple{3,Int}}}(undef, length(fronts))
    across = [Int[] for _ in fronts]
    index = Dict(f => i for (i, f) in enumerate(fronts))
    for (i, f) in enumerate(fronts)
        out[i] === nothing && continue
        ks = NTuple{3,Int}[]
        for k in t.elem_tris[f]
            v0 = t.tri_v0[k]
            push!(ks, key(v0), key(v0 + t.tri_e1[k]), key(v0 + t.tri_e2[k]))
        end
        corners[i] = unique!(ks)
        for kk in corners[i]
            push!(get!(Vector{Int}, at, kk), i)
        end
        for e in cover[i]
            j = get(index, e, 0)
            (j == 0 || out[j] === nothing) && continue
            push!(across[i], j)
            push!(across[j], i)
        end
    end
    reached = copy(deep)
    queue = findall(deep)
    function reach!(j)
        reached[j] && return
        reached[j] = true
        push!(queue, j)
    end
    while !isempty(queue)
        i = pop!(queue)
        foreach(reach!, across[i])
        for kk in corners[i]
            foreach(reach!, at[kk])
        end
    end
    for i in eachindex(out)
        reached[i] || (out[i] = nothing)
    end
    return out
end

# Returns the outcome of `_open_elements` for the patch of front element `f`, whether
# the patch lies deep in a contact, and the front elements of the patches that cover it.
# The outcome is `nothing` for an open patch, `false` for a covered one, or the mask of
# its open sub-triangles. A covered patch is deep when more than 7/8 of the rays of each
# of its triangles end on the covering surface within the element size.
function _trim_patch(t::Target, f::Int, ε::Float64, rays::Int, seed::UInt64)
    tris = t.elem_tris[f]
    two = t.tri_back[first(tris)] > 0
    reach = sqrt(sum(t.tri_area[k] for k in tris)) / 4
    stream(k, j) = _splitmix(seed ⊻ (UInt64(k) * 0x9fb21c651e98df25) ⊻ (UInt64(j) * 0xd6e8feb86659fd93))[2]
    hit = Int32[]
    # A two-sided patch is covered where both of its sides are.
    function covered(k, j, a, v, w)
        n = t.tri_normal[k]
        x = _covered_fraction(t, a, v, w, n, ε, reach, rays, stream(k, j), hit)
        two || return x
        return min.(x, _covered_fraction(t, a, v, w, -n, ε, reach, rays, stream(k, j + 32), hit))
    end
    cover() = unique!(Int[t.tri_front[k] for k in hit if t.tri_front[k] > 0])
    corners(k) = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
    # The patch is divided when a triangle is covered in part, so that a contact edge
    # across large triangles is found too.
    lo, hi, depth = 1.0, 0.0, 1.0
    for k in tris
        t.tri_area[k] > 0 || continue
        x, y = covered(k, 0, corners(k)...)
        lo, hi, depth = min(lo, x), max(hi, x), min(depth, y)
    end
    hi < 1 / 8 && return nothing, false, Int[]
    lo > 7 / 8 && return false, true, cover()
    mask = falses(16 * length(tris))
    for (i, k) in enumerate(tris)
        for (j, (a, v, w)) in enumerate(_split16(corners(k)..., _midpoint))
            mask[16 * (i - 1) + j] = t.tri_area[k] > 0 ? covered(k, j, a, v, w)[1] < 0.5 : true
        end
    end
    all(mask) && return nothing, false, Int[]
    any(mask) && return mask, false, cover()
    return false, depth > 7 / 8, cover()
end

# Returns the components of t cut to the patches with a kept element (both sides of a
# two-sided patch), and the source element of each element of the result. `trims` maps
# the first triangle of a trimmed patch to the mask of its kept sub-triangles
# (`_open_elements`). With `obstacles`, the portion of each opaque component left out
# stays as the obstacle component `<name>/outside` of the same part. Obstacle components
# of t are kept as they are.
function _cut_target(t::Target, kept, trims::AbstractDict = Dict{Int,BitVector}(), obstacles::Bool = false)
    comps = Component[]
    off = 0
    keep_elem = falses(nelements(t))
    for c in t.components
        m = c.mesh
        if c.kind === :obstacle
            push!(comps, c)
            off += ntriangles(m)
            continue
        end
        keep = falses(npatches(m))
        cut = false
        for (pi, r) in enumerate(m.patches)
            isempty(r) && continue
            k = first(r) + off
            f, b = t.tri_front[k], t.tri_back[k]
            keep[pi] = (f > 0 && kept[f]) || (b > 0 && kept[b])
            if keep[pi]
                f > 0 && (keep_elem[f] = true)
                b > 0 && (keep_elem[b] = true)
                cut |= haskey(trims, k)
            end
        end
        if all(keep) && !cut
            push!(comps, c)
        else
            inside, outside = _split_patches(m, keep, trims, off)
            any(keep) && push!(comps, Component(c.name, inside, c.material; kind = c.kind, two_sided = c.two_sided,
                                                surface = c.surface, c.part))
            obstacles && c.kind === :surface && ntriangles(outside) > 0 &&
                push!(comps, Component(Symbol(c.name, "/outside"), outside, c.material; kind = :obstacle, c.part))
        end
        off += ntriangles(m)
    end
    return Target(_merge_obstacles(comps); t.visibility), findall(keep_elem)
end

# Returns `comps` with the obstacle components of one name merged into the first of them.
# A second cut of a component adds to the obstacle that the first cut left.
function _merge_obstacles(comps::Vector{Component})
    allunique(c.name for c in comps) && return comps
    out = Component[]
    at = Dict{Symbol,Int}()
    for c in comps
        i = get(at, c.name, 0)
        if i == 0
            push!(out, c)
            at[c.name] = length(out)
        else
            d = out[i]
            out[i] = Component(d.name, merge_meshes(d.mesh, c.mesh), d.material; kind = :obstacle, d.part)
        end
    end
    return out
end

# Returns two meshes cut from `m`: the patches p with keep[p], in order, and the
# remainder. A kept patch whose first triangle, counted from `off`, has a mask in `trims`
# contributes its kept sub-triangles to the first mesh and the others to the second.
# Vertices are shared as before, and the sub-triangles of a patch share their edge
# midpoints.
function _split_patches(m::Mesh, keep, trims::AbstractDict, off::Int)
    inside, outside = Mesh(), Mesh()
    verts = copy(m.vertices)
    mids = Dict{NTuple{2,Int},Int}()
    mid(i, j) = get!(mids, minmax(i, j)) do
        push!(verts, (verts[i] + verts[j]) / 2)
        length(verts)
    end
    vin, vout = Dict{Int,Int}(), Dict{Int,Int}()
    function add!(mesh, vmap, tri)
        push!(mesh.triangles, map(tri) do vi
            get!(vmap, vi) do
                push!(mesh.vertices, verts[vi])
                length(mesh.vertices)
            end
        end)
    end
    for (pi, r) in enumerate(m.patches)
        i0, o0 = length(inside.triangles) + 1, length(outside.triangles) + 1
        mask = keep[pi] && !isempty(r) ? get(trims, first(r) + off, nothing) : nothing
        if mask === nothing
            for k in r
                keep[pi] ? add!(inside, vin, m.triangles[k]) : add!(outside, vout, m.triangles[k])
            end
        else
            # A triangle is divided only as far as its mask requires: it stays whole when
            # its 16 sub-triangles are on one side, and each quarter stays whole likewise.
            emit(on, tri) = on ? add!(inside, vin, tri) : add!(outside, vout, tri)
            for (i, k) in enumerate(r)
                bits = view(mask, 16 * (i - 1) + 1:16 * i)
                if all(bits) || !any(bits)
                    emit(bits[1], m.triangles[k])
                    continue
                end
                for (q, quarter) in enumerate(_split4(m.triangles[k]..., mid))
                    qb = view(bits, 4 * (q - 1) + 1:4 * q)
                    if all(qb) || !any(qb)
                        emit(qb[1], quarter)
                    else
                        for (j, tri) in enumerate(_split4(quarter..., mid))
                            emit(qb[j], tri)
                        end
                    end
                end
            end
        end
        length(inside.triangles) >= i0 && push!(inside.patches, i0:length(inside.triangles))
        length(outside.triangles) >= o0 && push!(outside.patches, o0:length(outside.triangles))
    end
    return inside, outside
end

function Base.show(io::IO, ::MIME"text/plain", enc::Enclosure)
    t = enc.source
    nk = count(enc.kept)
    split = any(c -> c.part !== c.name, t.components)
    radiating = [c for c in enc.target.components if c.kind !== :obstacle]
    println(io, "Enclosure of ", Tuple(enc.point), ": ", nelements(enc.target), " of ", nelements(t),
            " elements (", nk, " selected), ",
            split ? length(unique(c.part for c in radiating)) : length(radiating), " of ",
            split ? length(parts(t)) : length(t.components), split ? " parts" : " components")
    @printf(io, "  escape %.4f of the rays from the point; open area %.4g mm², leak area %.4g mm² (returning %.3g mm²), back sides %.4g mm² (%d rays per element)\n",
            enc.escape, enc.open_area, enc.leak_area, enc.return_area, enc.back_area, enc.rays)
    inres = falses(nelements(t))
    inres[enc.index] .= true
    for p in parts(t)
        es = elements(t, p)
        isempty(es) && continue
        n = count(e -> inres[e], es)
        A = sum(t.elem_area[e] for e in es)
        Ak = sum(t.elem_area[e] for e in es if inres[e]; init = 0.0)
        @printf(io, "  %-20s %8d / %-8d elements  area %10.4g / %-10.4g mm²\n", p, n, length(es), Ak, A)
    end
end
Base.show(io::IO, enc::Enclosure) =
    print(io, "Enclosure(", nelements(enc.target), " of ", nelements(enc.source), " elements)")

"""
    cad_target(parts; orient = true, toward = (0, 0, 0), inside = nothing,
               remesh = nothing, coarsen = nothing, fit = remesh !== nothing, material = gold(),
               two_sided = false, visibility = :sampled, closed = false, apertures = false,
               enclosure_kw = (;)) -> Target

A radiation-ready target from CAD meshes in one call. It does what the
[Radiation in an imported CAD hohlraum](@ref) tutorial does by hand, and what
`visrad_target` does with the CAD that a VisRad workspace bundles. `parts` contains
`name => mesh` pairs, the CAD parts (as `read_stl_solids` returns them), and
`Component`s, taken as they are, such as primitives, apertures and parts prepared by
hand. The components take part in the cavity selection but are not oriented, remeshed
or fitted. `parts` may also contain solids read from STEP files ([`StepSolid`](@ref),
from [`read_step`](@ref)). Each solid gives the components of
[`step_components`](@ref), with its `material` and `two_sided` and the exact surfaces of
its curved faces, and is not oriented again, remeshed or fitted. The components of the
target follow the order of `parts`.

Each CAD part becomes a component of `material` radiating from its front (from both
sides when `two_sided`), through these steps:

1. `orient = true` repairs its windings with [`orient_mesh`](@ref): closed solids face
   out of their material, open sheets face the point `toward` (mm).
2. With `inside`, a point (mm) in the cavity, [`enclosure`](@ref) keeps only the
   elements that bound the free space around it, among the facets of all the parts as
   oriented (`enclosure_kw` are its keywords). The selection needs consistent windings.
3. `remesh` (mm) divides the kept facets into compact, near-planar elements of about
   that size ([`remesh_mesh`](@ref)), and `coarsen` (mm) instead merges whole facets
   into elements ([`coarsen_mesh`](@ref)). At most one of them may be given. Only the
   kept facets are divided, which is much cheaper when most of an assembly lies outside
   the cavity. With `inside`, the selection is then repeated on the elements, and an
   element across the edge of a contact between parts is cut to its open portion (`trim`
   of [`enclosure`](@ref)).
4. `fit` splits each remeshed part into its cylinders, cones, spheres and the rest. It
   is on by default when `remesh` is given, and it may also be a named tuple of keywords
   of [`curved_components`](@ref) and [`fit_surfaces`](@ref). An example is
   `minfraction = 0`, which also fits the curved faces of under 10⁻³ of the part area
   that stay flat by default. The fit uses the kept CAD facets, whose vertices lie on the
   true surfaces, so the radiation model integrates over the curved walls. The split is
   computational. The pieces, `<part>/cyl1`, …, `<part>/rest`, record their part, and a
   part that is one surface is not renamed. `elements`, `Scenario(...; observe)`, the
   keep-outs, the clearance and TaLIS checks and the reports (`energy_balance`,
   `component_power`, `write_results`, `report`) take and show the parts (see
   [`parts`](@ref)). `fit = false` keeps flat elements.

The view factors of the target default to `visibility = :sampled` (see
`view_factors`). CAD cavities have rims, such as entrance-hole bores and gaps, that
partly shadow element pairs, and a single centroid ray would set their visibility to all
or nothing.

`closed = true` declares the target a closed enclosure, so `RadiationModel` balances its
view factors (`enforce_closure!`). It applies when apertures (`aperture` components
among the `parts`) cover every opening of the kept cavity, and
[`open_fraction`](@ref) shows where facets leak. On a remeshed, fitted CAD cavity with
0.1 mm bores and a 20 µm waist gap closed by apertures, balancing brings the LEH and gap
loss from 0.7–0.8% above a continuum Monte Carlo to within 0.2%. It brings the capsule
drive within 0.06%, against up to 0.16% raw, and moves its a₂/a₀ by under 0.08 pp,
toward the reference at 0.5 mm. The default is `false`, with raw view factors, since a cavity selected from
CAD is open wherever no aperture was given.

`apertures = true` closes the cavity around `inside` with apertures from
[`fit_apertures`](@ref), named `opening_1`, `opening_2`, and so on. The entrance holes
receive disks at the outer ends of their bores, and a waist gap receives a band across
its outer edge. The elements beyond the apertures, such as mounting structure seen
through an entrance hole, are removed. The `fit_apertures` contact tests use every part
as oriented before the selection, so an edge where a kept face meets a removed face of
another part receives no aperture. Pass `apertures = true, closed = true` to build a
balanced cavity directly from the CAD parts. `apertures = true` requires `inside`.

`material`, `two_sided`, `remesh` and `coarsen` take one value for every CAD part, a
function of the part name (a `Symbol`), or a dictionary keyed by name (`Symbol` or
`String`). The facets of a part missing from a `remesh` or `coarsen` dictionary are kept. A
part missing from a `two_sided` dictionary is one-sided, and one missing from a
`material` dictionary is an error. For example, `remesh = n -> n === :capsule ? 0.15 :
0.5` remeshes a capsule finer than the walls. An account of what the cavity selection
drops comes from `enclosure` on the target built without `inside`.
"""
function cad_target(parts; orient::Bool = true, toward = (0.0, 0.0, 0.0), inside = nothing,
                    remesh = nothing, coarsen = nothing, fit = nothing, material = gold(),
                    two_sided = false, visibility = :sampled, closed::Bool = false, apertures::Bool = false,
                    enclosure_kw = (;))
    _check_coarsen_remesh(coarsen, remesh)
    fit isa Union{Nothing,Bool,NamedTuple} ||
        throw(ArgumentError("`fit` must be true, false or a named tuple of curved_components keywords"))
    comps = Component[]
    cad = Bool[]                         # per component, whether it is a CAD part
    for p in parts
        if p isa Component
            push!(comps, p)
            push!(cad, false)
        elseif p isa StepSolid
            name = Symbol(p.name)
            mat = _part_value(material, name, nothing)
            mat isa Material || throw(ArgumentError("no material for CAD part $name"))
            pcs = step_components(p, mat; two_sided = Bool(_part_value(two_sided, name, false)))
            append!(comps, pcs)
            append!(cad, falses(length(pcs)))
        elseif p isa Pair && last(p) isa Mesh
            name = Symbol(first(p))
            mat = _part_value(material, name, nothing)
            mat isa Material || throw(ArgumentError("no material for CAD part $name"))
            mesh = orient ? orient_mesh(last(p); toward) : last(p)
            push!(comps, Component(name, mesh, mat; two_sided = Bool(_part_value(two_sided, name, false))))
            push!(cad, true)
        else
            throw(ArgumentError("a part must be a `name => mesh` pair, a StepSolid or a Component, not a $(typeof(p))"))
        end
    end
    isempty(comps) && throw(ArgumentError("no parts given"))
    select = inside !== nothing
    (haskey(enclosure_kw, :keep) || haskey(enclosure_kw, :obstacles)) &&
        throw(ArgumentError("enclosure_kw takes no `keep` or `obstacles`: call `enclosure` on the target for those"))
    apertures && !select && throw(ArgumentError("`apertures = true` requires a cavity point `inside`"))
    assembly = comps                     # the parts before the selection, for the aperture contact tests
    if select
        # CAD facets are kept whole here: the fits need their vertices on the true surfaces.
        enc = enclosure(comps, inside; enclosure_kw..., trim = false)
        comps, cad = enc.target.components, cad[_survivors(enc)]
    end
    facets = [c.mesh for c in comps]     # the kept CAD facets, the reference for the fits
    redone = falses(length(comps))       # the parts divided into new elements
    if remesh !== nothing || coarsen !== nothing
        comps = copy(comps)
        for (i, c) in enumerate(comps)
            cad[i] || continue
            sr = remesh === nothing ? nothing : _part_value(remesh, c.name, nothing)
            sc = coarsen === nothing ? nothing : _part_value(coarsen, c.name, nothing)
            sr === nothing && sc === nothing && continue
            m = sc === nothing ? remesh_mesh(c.mesh; size = sr) : coarsen_mesh(c.mesh; size = sc)
            comps[i] = Component(c.name, m, c.material; two_sided = c.two_sided, c.part)
            redone[i] = true
        end
        if select
            # select again at element granularity
            enc = enclosure(comps, inside; enclosure_kw...)
            s = _survivors(enc)
            comps, cad, facets, redone = enc.target.components, cad[s], facets[s], redone[s]
        end
    end
    fit === nothing && (fit = remesh !== nothing)
    if fit !== false
        fkw = fit === true ? (;) : fit
        comps = reduce(vcat, (cad[i] ? curved_components(comps[i]; reference = redone[i] ? facets[i] : nothing, fkw...) :
                              [comps[i]] for i in eachindex(comps)); init = Component[])
    end
    apertures || return Target(comps; closed, visibility)
    return first(_close_cavity(Target(comps; visibility), inside, assembly; closed))
end

# Returns a per-part setting from a constant, part-name function, or name-keyed
# dictionary.
_part_value(x::AbstractDict, name::Symbol, default) =
    haskey(x, name) ? x[name] : get(x, String(name), default)
_part_value(x::Function, name::Symbol, default) = x(name)
_part_value(x, name::Symbol, default) = x

# Returns the components of `enc.source` that `enc.target` keeps (those with a kept
# element), in order.
_survivors(enc::Enclosure) = sort!(unique(enc.source.elem_comp[enc.index]))

"""
    cad_roles(target; points = [(0, 0, 0)], rays = 512, enclosed = 0.75, thin = 0.05,
              spread = 0.15) -> (; parts, cavities)

Suggest analysis roles for the parts of a target imported from CAD, as the second step of
preparing it (after orienting and splitting it, [`orient_mesh`](@ref) and
[`connected_pieces`](@ref), and before assigning roles and fitting curved surfaces,
[`curved_components`](@ref)). The suggestions are geometric and apply equally to
hohlraums, halfraums with several cavities, packages, backlighter foils, and
free-standing hardware. They are engineering heuristics, so a user confirms them.

Each part is measured by `rays` rays (a Fibonacci lattice) from the center of its
bounding box against that part alone. The share of rays that intersect the part is its
enclosure of that center. The share of hits on the front of a surface (either side of a
two-sided one) distinguishes a cavity, whose surfaces face the center, from a solid seen
from within its material.

- A part is round when the distances of its triangle centroids from that center differ
  by less than `spread` of the largest and its three principal extents agree within
  `spread`. A round part that encloses its center by at least `enclosed` is a capsule,
  suggested `:observed`.
- A closed shell with an attachment, such as a capsule with its fill tube or stalk, is
  not round about the center of its bounding box. Such a part is a capsule too when
  three conditions hold for one of the points tried for cavities (see below). At least
  `enclosed` of the rays from the point reach the part before any other part, at least
  `enclosed` of them intersect it within `spread` of their median distance, and the
  point lies in another cavity once the part and any shells around it are ignored. A stalk outside the shell
  does not change these first hits, and a fill tube that enters the shell shortens only
  a few rays. This rule does not make a shell that no other part encloses, such as a
  spherical hohlraum with a diagnostic snout, a capsule.
- The search repeats from the same point with the shells found so far ignored, so it
  also finds nested shells, such as a capsule in a tent or holder. The innermost shell is
  the capsule, suggested `:observed`. The shells around it are holders, suggested
  `:none`, and the cavity search ignores them.
- A holder whose wall is thinner than `thin` of its median distance from the capsule
  center is a film, such as a capsule tent, suggested `:none`. The beams and the x-rays
  pass through a film, so the drive and the checks exclude it.
- A part whose smallest principal extent is under `thin` of its middle one is a sheet,
  such as a foil, shield or washer, suggested `:foil` unless it bounds a cavity. A rod
  or tube is not a sheet. With `aims`, a list of beam aim points (mm), a sheet is
  suggested `:foil` only when an aim point lies within `thin` of its middle extent from
  it, and `:none` otherwise. Without `aims`, every sheet is suggested `:foil`.
- A cavity is a point from which at least `enclosed` of the rays intersect a surface on
  its front, ignoring capsules and apertures. The points tried are `points` (target
  chamber center by default) and the center of the bounding box of each part that
  encloses that center from the front, such as each halfraum of a pair. Points whose
  cavities have the same walls give one cavity. The last points are the centers of the
  other parts that half of the rays from their center reach from the front, such as a
  halfraum with an entrance hole at one end and an opening toward the package at the
  other. Such a point gives a cavity only when its part bounds no cavity found before,
  and when the walls of each earlier cavity that shares a wall with it hide the point. A
  pocket in a hohlraum wall, visible from the wall opposite its opening, is therefore part
  of the hohlraum's cavity. The walls of a cavity, suggested `:wall`, are the parts that at least 5%
  of its rays reach before any other part.
- A part that is visible from the cavity center, and whose visible face continues the
  cavity walls within `opening` (mm), is a patch, such as a window or a plug set into the
  wall, suggested `:wall`. A part that touches the walls and whose visible face borders
  an opening of the cavity at least `opening` wide, such as an entrance-hole washer, is
  an entrance-hole edge, suggested `:none` (see [`entrance_edges`](@ref)). Narrower
  openings, such as assembly gaps around a window, do not count.
- Other parts are hardware, suggested `:none`.

`parts` has one row per part, `(; part, role, kind, enclosed, front, extents, center,
cavity, aims)`. The fields are the following:

- `kind`: one of `:capsule`, `:holder`, `:film`, `:wall`, `:patch`, `:leh`, `:sheet`,
  `:solid` (the center lies inside its material), or `:hardware`.
- `extents`: the principal extents (mm, smallest first).
- `cavity`: the index of the first cavity that the part bounds, or that a patch or an
  entrance-hole edge belongs to. It is 0 for a part outside every cavity.
- `aims`: the number of `aims` on a sheet (0 for other parts and without `aims`).

`cavities` has one row per cavity, `(; center, enclosed, walls)`.
"""
function cad_roles(t::Target; points = [(0.0, 0.0, 0.0)], rays::Integer = 512, enclosed::Real = 0.75,
                   thin::Real = 0.05, spread::Real = 0.15, aims = nothing, opening::Real = 0.25)
    rays > 0 || throw(ArgumentError("rays must be positive"))
    ps = [p for p in parts(t) if any(c -> c.part === p && c.kind !== :aperture, t.components)]
    partof = Symbol[t.components[c].part for c in t.tri_comp]
    # whether a ray along `d` intersects triangle `k` on a radiating side
    facing(d, k) = dot(d, t.tri_normal[k]) < 0 || t.components[t.tri_comp[k]].two_sided
    golden = π * (3 - sqrt(5))
    dirs = map(0:rays-1) do i
        z = 1 - (2i + 1) / rays
        ρ = sqrt(max(1 - z^2, 0.0))
        Vec3(ρ * cos(i * golden), ρ * sin(i * golden), z)
    end
    ε = 1e-9 * t.scale
    aimpts = aims === nothing ? Vec3[] : Vec3[Vec3(a...) for a in aims]
    # Return the first triangle along the ray from `o` along `d` among those that `keep`
    # accepts, and the distance to it. A ray that misses every accepted triangle returns
    # 0 and `Inf`.
    function first_hit(o, d, keep)
        s = 0.0
        for _ in 1:256
            th, tri = closest_hit(t.bvh, o, d)
            tri == 0 && return 0, Inf
            keep(tri) && return Int(tri), s + th
            o += (th + ε) * d
            s += th + ε
        end
        return 0, Inf
    end
    rows = map(ps) do p
        tris = [k for k in eachindex(partof) if partof[k] === p && t.tri_opaque[k]]
        cs = [t.tri_v0[k] + (t.tri_e1[k] + t.tri_e2[k]) / 3 for k in tris]
        vs = [v for k in tris for v in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])]
        lo = Vec3(minimum(v[1] for v in vs), minimum(v[2] for v in vs), minimum(v[3] for v in vs))
        hi = Vec3(maximum(v[1] for v in vs), maximum(v[2] for v in vs), maximum(v[3] for v in vs))
        o = (lo + hi) / 2
        m = sum(vs) / length(vs)
        C = sum((v - m) * (v - m)' for v in vs) / length(vs)
        ax = eigen(Symmetric(Matrix(C))).vectors
        ext = sort([maximum(dot(v, ax[:, k]) for v in vs) - minimum(dot(v, ax[:, k]) for v in vs) for k in 1:3])
        r = [norm(c - o) for c in cs]
        isround = (maximum(r) - minimum(r)) < spread * maximum(r) && ext[1] > (1 - spread) * ext[3]
        nhit = nfront = 0
        for d in dirs
            k, _ = first_hit(o, d, tri -> partof[tri] === p)
            k == 0 && continue
            nhit += 1
            nfront += facing(d, k)
        end
        f = nhit / rays
        front = nhit == 0 ? 0.0 : nfront / nhit
        kind = isround && f >= enclosed ? :capsule :
               ext[1] < thin * ext[2] ? :sheet :
               f >= enclosed ? (front >= 0.5 ? :wall : :solid) : :hardware
        # Count the aim points within `thin` of the middle extent from a sheet.
        tol = thin * ext[2]
        naims = kind === :sheet ?
                count(a -> any(k -> _point_triangle_distance(a, t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k],
                                                             t.tri_v0[k] + t.tri_e2[k]) <= tol, tris), aimpts) : 0
        (; part = p, kind, enclosed = f, front, extents = (ext[1], ext[2], ext[3]), center = o, aims = naims)
    end
    capsules = Set(r.part for r in rows if r.kind === :capsule)
    cavities = NamedTuple{(:center, :enclosed, :walls),Tuple{Vec3,Float64,Vector{Symbol}}}[]
    tries = vcat([Vec3(x...) for x in points], [r.center for r in rows if r.kind === :wall])
    # A halfraum with an entrance hole at one end and open toward the package at the other
    # can enclose less than `enclosed` of its center by itself. The search therefore also
    # tries the center of each part that half of the rays reach from the front, after the
    # other points. Such a point gives a cavity only when its part bounds no cavity found
    # before, so the center of one half of a hohlraum does not repeat the hohlraum's
    # cavity. The point must also be hidden from the walls of each earlier cavity that
    # shares a wall with it (from the points where that cavity's rays intersect them), so
    # a pocket in a hohlraum wall is not a separate cavity.
    loose = [r for r in rows if r.kind === :hardware && r.enclosed >= 0.5 && r.front >= 0.5]
    function visible(a, b)
        L = norm(b - a)
        L > 0 || return true
        k, s = first_hit(a, (b - a) / L, tri -> !(partof[tri] in capsules))
        return k == 0 || s >= L
    end
    # Return the closed shell around `o`, ignoring the parts in `seen`, when the shell is
    # at nearly one distance in every direction. Return `nothing` when no such shell exists.
    function shell_at(o, seen)
        counts = Dict{Symbol,Int}()
        dist = Dict{Symbol,Vector{Float64}}()
        for d in dirs
            k, s = first_hit(o, d, tri -> !(partof[tri] in seen))
            k == 0 && continue
            counts[partof[k]] = get(counts, partof[k], 0) + 1
            push!(get!(dist, partof[k], Float64[]), s)
        end
        isempty(counts) && return nothing
        n, p = maximum((n, p) for (p, n) in counts)
        n >= enclosed * rays || return nothing
        # A fill tube that enters the shell shortens a few rays, so the test counts the
        # hits near the median distance.
        ds = sort!(dist[p])
        med = ds[(length(ds) + 1) ÷ 2]
        return count(s -> abs(s - med) < spread * med, ds) >= enclosed * rays ? p : nothing
    end
    # whether `o` lies in a cavity once the capsules and the parts in `seen` are ignored
    in_cavity(o, seen) = count(dirs) do d
        k, _ = first_hit(o, d, tri -> !(partof[tri] in capsules) && !(partof[tri] in seen))
        k != 0 && facing(d, k)
    end >= enclosed * rays
    # Nested shells around one point, such as a capsule in a tent or holder, are found
    # from the inside out. When the outermost one lies in a cavity, the innermost one is
    # the capsule and the others are holders.
    # Return whether shell `p` around `o` is a film. Along each ray from `o`, the wall
    # thickness is the distance from the first triangle of `p` to the next one. The shell
    # is a film when its median thickness is under `thin` of its median distance from `o`.
    function film(o, p)
        mine = tri -> partof[tri] === p
        th, ds = Float64[], Float64[]
        for d in dirs
            k, s = first_hit(o, d, mine)
            k == 0 && continue
            k2, s2 = first_hit(o + (s + ε) * d, d, mine)
            k2 == 0 && continue
            push!(th, s2 + ε)
            push!(ds, s)
        end
        isempty(th) && return false
        return sort!(th)[(length(th) + 1) ÷ 2] < thin * sort!(ds)[(length(ds) + 1) ÷ 2]
    end
    holders = Set{Symbol}()
    films = Set{Symbol}()
    for o in tries
        seen = Symbol[]
        outer = 0
        while length(seen) < 8
            p = shell_at(o, seen)
            p === nothing && break
            push!(seen, p)
            in_cavity(o, seen) && (outer = length(seen))
        end
        outer > 0 || continue
        push!(capsules, seen[1])
        union!(holders, seen[2:outer])
        union!(films, filter(p -> film(o, p), seen[2:outer]))
    end
    # The cavity search ignores holders as it ignores capsules.
    union!(capsules, holders)
    hits = Vector{Vec3}[]                            # the wall points of each cavity's rays
    for (i, o) in enumerate(vcat(tries, [r.center for r in loose]))
        i > length(tries) && any(c -> loose[i-length(tries)].part in c.walls, cavities) && continue
        counts = Dict{Symbol,Int}()
        nfront = 0
        pts = Vec3[]
        for d in dirs
            k, s = first_hit(o, d, tri -> !(partof[tri] in capsules))
            (k == 0 || !facing(d, k)) && continue
            nfront += 1
            counts[partof[k]] = get(counts, partof[k], 0) + 1
            push!(pts, o + (1 - 1e-6) * s * d)
        end
        nfront >= enclosed * rays || continue
        walls = sort!([p for (p, n) in counts if n >= 0.05 * rays])
        any(c -> c.walls == walls, cavities) && continue
        i > length(tries) && any(eachindex(cavities)) do j
            !isdisjoint(cavities[j].walls, walls) && any(p -> visible(p, o), hits[j])
        end && continue
        push!(cavities, (; center = o, enclosed = nfront / rays, walls))
        push!(hits, pts)
    end
    # The patches and entrance-hole edges of each cavity, among the parts that neither
    # bound a cavity nor are capsules, holders, or foils with aim points on them.
    patch, edge = Dict{Symbol,Int}(), Dict{Symbol,Int}()
    foil(r) = r.kind === :sheet && (aims === nothing || r.aims > 0)
    cands = [r.part for r in rows if !(r.part in capsules) && !foil(r) &&
                                     !any(c -> r.part in c.walls, cavities)]
    items = [Set(part_pieces(t, p)) for p in cands]
    for (ci, c) in enumerate(cavities)
        wallc = Set(i for p in c.walls for i in part_pieces(t, p))
        faces = _cavity_faces(t, c.center, items, wallc, tri -> !(partof[tri] in capsules); opening)
        for (p, f) in zip(cands, faces)
            f.flush && !haskey(edge, p) && get!(patch, p, ci)
            f.edge && !haskey(patch, p) && get!(edge, p, ci)
        end
    end
    out = map(rows) do r
        cav = something(findfirst(c -> r.part in c.walls, cavities), 0)
        kind = r.part in films ? :film : r.part in holders ? :holder : r.part in capsules ? :capsule :
               cav > 0 && r.kind in (:hardware, :sheet, :solid) ? :wall : foil(r) ? r.kind :
               haskey(patch, r.part) ? :patch : haskey(edge, r.part) ? :leh : r.kind
        cav = kind === :patch ? patch[r.part] : kind === :leh ? edge[r.part] : cav
        role = kind === :capsule ? :observed : kind in (:wall, :patch) && cav > 0 ? :wall :
               kind === :sheet && foil(r) ? :foil : :none
        (; part = r.part, role, kind, r.enclosed, r.front, r.extents, r.center, cavity = cav, r.aims)
    end
    return (; parts = out, cavities)
end

# Probe the surfaces of the components `items` (sets of component indices) that are
# visible from the point `o`, for `cad_roles` and `entrance_edges`. Rays from `o` pass
# through every triangle that `seen` rejects. A triangle is visible when the first
# triangle along the ray from `o` to its centroid belongs to the item, faces the ray on a
# radiating side, and lies at the centroid's distance. Each item samples at most `nmax`
# of its visible triangles. For a sampled triangle at distance r, probe rays from `o`
# are turned away from it by the angles δ = `opening`/r and 2δ, toward eight azimuths.
# Returns one row `(; visible, edge, flush)` per item:
# - `visible`: the number of visible triangles among those tested (at most `ntest`).
# - `edge`: whether, for at least two azimuths, both probes leave the target, and a probe
#   that leaves the item reaches a `walls` triangle within `opening`/2.5 of the sampled
#   triangle's plane. The item then borders an opening at least `opening` wide and is
#   in contact with the walls, as an entrance-hole washer is. A part in front of the
#   opening without that contact, such as a stalk, is not an edge.
# - `flush`: whether at least half the probes that leave the item reach a `walls`
#   triangle within `opening` of the sampled triangle's plane, without bordering an
#   opening. The item then continues the walls.
function _cavity_faces(t::Target, o::Vec3, items, walls::Set{Int}, seen; opening::Real,
                       nmax::Integer = 256, ntest::Integer = 4096)
    ε = 1e-9 * t.scale
    function hit(x, d)
        s = 0.0
        for _ in 1:256
            th, tri = closest_hit(t.bvh, x, d)
            tri == 0 && return 0, Inf
            seen(tri) && return Int(tri), s + th
            x += (th + ε) * d
            s += th + ε
        end
        return 0, Inf
    end
    centroid(k) = t.tri_v0[k] + (t.tri_e1[k] + t.tri_e2[k]) / 3
    return map(items) do item
        tris = [k for k in eachindex(t.tri_comp) if t.tri_comp[k] in item && t.tri_opaque[k] && seen(k)]
        tris = tris[1:max(1, cld(length(tris), ntest)):end]
        vis = Int[]
        for k in tris
            c = centroid(k)
            r = norm(c - o)
            r > 0 || continue
            d = (c - o) / r
            (dot(d, t.tri_normal[k]) < 0 || t.components[t.tri_comp[k]].two_sided) || continue
            j, s = hit(o, d)
            j != 0 && t.tri_comp[j] in item && s >= r * (1 - 1e-4) - ε && push!(vis, k)
        end
        edges = left = flush = touch = 0
        for k in vis[1:max(1, cld(length(vis), nmax)):end]
            c = centroid(k)
            r = norm(c - o)
            d = (c - o) / r
            u = normalize(cross(d, abs(d[1]) < 0.9 ? Vec3(1, 0, 0) : Vec3(0, 1, 0)))
            v = cross(d, u)
            n = t.tri_normal[k]
            δ = opening / r
            for j in 0:7
                sφ, cφ = sincospi(j / 4)
                w = cφ * u + sφ * v
                escaped = true
                counted = false
                for m in (1, 2)
                    dm = normalize(d + tan(m * δ) * w)
                    jj, sm = hit(o, dm)
                    jj == 0 && continue
                    escaped = false
                    if !counted && !(t.tri_comp[jj] in item)
                        counted = true
                        left += 1
                        if t.tri_comp[jj] in walls
                            h = abs(dot(o + sm * dm - c, n))
                            flush += h <= opening
                            touch += h <= opening / 2.5
                        end
                    end
                end
                edges += escaped
            end
        end
        border = edges >= 2
        (; visible = length(vis), edge = border && touch > 0, flush = !border && left > 0 && 2flush >= left)
    end
end

"""
    entrance_edges(target, walls; hardware = all other surfaces, transparent = (),
                   opening = 0.25, rays = 512, enclosed = 0.75) -> Vector{Symbol}

Return the `hardware` items, parts or components, that border an entrance hole of the
cavity that `walls` bound, such as entrance-hole washers and end caps. The result is
meant for the `leh` keyword of [`clearance`](@ref) and [`talis_check`](@ref).

The candidate cavity points are target chamber center, the center of each wall's
bounding box, and the center of the bounding box of all the walls. A point is in the
cavity when at least `enclosed` of `rays` rays from it intersect the walls or the
hardware on a radiating side. The rays pass through every other surface, so capsules,
foils, and the `transparent` items do not block them.

A hardware item borders an entrance hole when part of its surface, visible from a
cavity point, lies next to an opening at least `opening` (mm) wide and touches the
walls. The test turns probe rays from the point away from a visible triangle by
`opening` and by twice that width, in eight directions. The item borders an opening
when both probes leave the target in at least two directions. It touches the walls
when a probe that passes the item reaches a wall within `opening`/2.5 of the
triangle's plane. Narrower openings, such as assembly gaps around a window, do not
count, and neither does a part in front of an opening without contact with the walls,
such as a capsule stalk. A part that continues the walls without such an opening, such
as a window set into the wall, is not an edge. The criterion is geometric and an
engineering choice, not a facility rule.
"""
function entrance_edges(t::Target, walls; hardware = nothing, transparent = (), opening::Real = 0.25,
                        rays::Integer = 512, enclosed::Real = 0.75)
    opening > 0 || throw(ArgumentError("opening must be positive"))
    comps(n) = Set(part_pieces(t, Symbol(n)))
    wallc = isempty(walls) ? Set{Int}() : union((comps(n) for n in walls)...)
    gone = isempty(transparent) ? Set{Int}() : union((comps(n) for n in transparent)...)
    names = hardware === nothing ?
            unique!([c.part for (ci, c) in enumerate(t.components)
                     if c.kind === :surface && !(ci in wallc) && !(ci in gone)]) :
            Symbol[Symbol(n) for n in hardware]
    items = [setdiff(comps(n), wallc, gone) for n in names]
    keep = [!isempty(i) for i in items]
    names, items = names[keep], items[keep]
    (isempty(wallc) || isempty(items)) && return Symbol[]
    shown = union(wallc, items...)
    seen = tri -> t.tri_comp[tri] in shown
    # Candidate cavity points: TCC and the centers of the walls' bounding boxes.
    box(cs) = (vs = [v for k in eachindex(t.tri_comp) if t.tri_comp[k] in cs
                     for v in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])];
               (reduce((a, b) -> min.(a, b), vs) + reduce((a, b) -> max.(a, b), vs)) / 2)
    pts = unique!(Vec3[Vec3(0.0, 0.0, 0.0), (box(comps(n)) for n in walls)..., box(wallc)])
    golden = π * (3 - sqrt(5))
    dirs = map(0:rays-1) do i
        z = 1 - (2i + 1) / rays
        ρ = sqrt(max(1 - z^2, 0.0))
        Vec3(ρ * cos(i * golden), ρ * sin(i * golden), z)
    end
    ε = 1e-9 * t.scale
    function front(o, d)
        x = o
        for _ in 1:256
            th, tri = closest_hit(t.bvh, x, d)
            tri == 0 && return false
            seen(tri) && return dot(d, t.tri_normal[tri]) < 0 || t.components[t.tri_comp[tri]].two_sided
            x += (th + ε) * d
        end
        return false
    end
    border = falses(length(items))
    for o in pts
        count(d -> front(o, d), dirs) >= enclosed * rays || continue
        for (k, f) in enumerate(_cavity_faces(t, o, items, wallc, seen; opening))
            border[k] |= f.edge
        end
    end
    return names[border]
end
