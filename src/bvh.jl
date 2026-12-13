# This file builds a bounding-volume hierarchy over triangles for ray casting (closest
# hit and any hit) and for nearest-point queries (a point to a mesh, and a mesh to a mesh).

struct BVHNode
    lo::Vec3
    hi::Vec3
    a::Int32   # first index into `items` for a leaf, left child for an interior node
    b::Int32   # -(item count) for a leaf, right child for an interior node
end

"""
    BVH(v0, e1, e2, ids)

Median-split BVH over triangles given by vertex `v0` and edges `e1 = v1 - v0`,
`e2 = v2 - v0`. `ids[k]` is the identifier given for triangle `k` (returned by the
hit queries).
"""
struct BVH
    nodes::Vector{BVHNode}
    items::Vector{Int32}       # triangle slots, leaf-contiguous
    v0::Vector{Vec3}
    e1::Vector{Vec3}
    e2::Vector{Vec3}
    ids::Vector{Int32}
end

const _LEAF_SIZE = 4

function BVH(v0::Vector{Vec3}, e1::Vector{Vec3}, e2::Vector{Vec3}, ids::Vector{Int32})
    n = length(v0)
    items = Int32.(collect(1:n))
    nodes = BVHNode[]
    if n == 0
        return BVH(nodes, items, v0, e1, e2, ids)
    end
    lo = [min.(v0[k], v0[k] + e1[k], v0[k] + e2[k]) for k in 1:n]
    hi = [max.(v0[k], v0[k] + e1[k], v0[k] + e2[k]) for k in 1:n]
    cen = [(lo[k] + hi[k]) / 2 for k in 1:n]
    _build!(nodes, items, lo, hi, cen, 1, n)
    return BVH(nodes, items, v0, e1, e2, ids)
end

function _build!(nodes, items, lo, hi, cen, first, last)
    blo = Vec3(Inf, Inf, Inf)
    bhi = Vec3(-Inf, -Inf, -Inf)
    clo = Vec3(Inf, Inf, Inf)
    chi = Vec3(-Inf, -Inf, -Inf)
    for k in first:last
        it = items[k]
        blo = min.(blo, lo[it]); bhi = max.(bhi, hi[it])
        clo = min.(clo, cen[it]); chi = max.(chi, cen[it])
    end
    idx = length(nodes) + 1
    count = last - first + 1
    if count <= _LEAF_SIZE || maximum(chi - clo) == 0
        push!(nodes, BVHNode(blo, bhi, Int32(first), Int32(-count)))
        return idx
    end
    push!(nodes, BVHNode(blo, bhi, 0, 0))     # placeholder
    axis = argmax(chi - clo)
    mid = (first + last) ÷ 2
    v = view(items, first:last)
    partialsort!(v, mid - first + 1; by = it -> cen[it][axis])
    l = _build!(nodes, items, lo, hi, cen, first, mid)
    r = _build!(nodes, items, lo, hi, cen, mid + 1, last)
    nodes[idx] = BVHNode(blo, bhi, Int32(l), Int32(r))
    return idx
end

@inline function _slab(node::BVHNode, o::Vec3, inv::Vec3, tmax)
    tn, tf = _slab_span(node, o, inv)
    return tn <= tf && tf >= 0 && tn <= tmax
end

# Returns the parameter interval of the ray inside the box of a node. Every operand is
# finite (`_safe_inv`), so plain comparisons select the min and max. The Base functions
# handle NaN and signed zeros, and cost twice as much in this innermost loop of every ray
# query.
@inline function _slab_span(node::BVHNode, o::Vec3, inv::Vec3)
    t1 = (node.lo - o) .* inv
    t2 = (node.hi - o) .* inv
    lo = map(_fmin, t1, t2)
    hi = map(_fmax, t1, t2)
    return _fmax(_fmax(lo[1], lo[2]), lo[3]), _fmin(_fmin(hi[1], hi[2]), hi[3])
end
@inline _fmin(a, b) = ifelse(a < b, a, b)
@inline _fmax(a, b) = ifelse(a > b, a, b)

# Zero direction components map to a huge finite slope so slab tests never form 0*Inf.
@inline _safe_inv(d::Vec3) = map(x -> iszero(x) ? 1e300 : 1 / x, d)

const _BARY_TOL = 1e-10

# Möller–Trumbore intersection, which returns (t, cosine sign) with t = Inf on a miss.
@inline function _intersect(o::Vec3, d::Vec3, v0::Vec3, e1::Vec3, e2::Vec3, tmax)
    p = cross(d, e2)
    det = dot(e1, p)
    det == 0 && return Inf
    inv = 1 / det
    s = o - v0
    u = dot(s, p) * inv
    (u < -_BARY_TOL || u > 1 + _BARY_TOL) && return Inf
    q = cross(s, e1)
    v = dot(d, q) * inv
    (v < -_BARY_TOL || u + v > 1 + _BARY_TOL) && return Inf
    t = dot(e2, q) * inv
    return (t > 0 && t < tmax) ? t : Inf
end

"""
    closest_hit(bvh, origin, dir, tmax = Inf) -> (t, id)

Nearest intersection along `origin + t*dir` for `0 < t < tmax`. Returns `id = 0` on a
miss. `t` is in units of `|dir|`.
"""
function closest_hit(b::BVH, o::Vec3, d::Vec3, tmax = Inf)
    isempty(b.nodes) && return (Inf, Int32(0))
    inv = _safe_inv(d)
    stack = MVector{64,Int32}(undef)
    sp = 1
    stack[1] = 1
    best = Float64(tmax)
    hit = Int32(0)
    @inbounds while sp > 0
        ni = stack[sp]; sp -= 1
        node = b.nodes[ni]
        _slab(node, o, inv, best) || continue
        if node.b < 0
            for k in node.a:(node.a - node.b - 1)
                it = b.items[k]
                t = _intersect(o, d, b.v0[it], b.e1[it], b.e2[it], best)
                if t < best
                    best = t
                    hit = b.ids[it]
                end
            end
        else
            stack[sp+1] = node.a
            stack[sp+2] = node.b
            sp += 2
        end
    end
    return (best, hit)
end

_skipped(::Nothing, id) = false
_skipped(f, id) = f(id)

"""
    any_hit(bvh, origin, dir, tmax = Inf, skip = nothing) -> Bool

Whether any triangle intersects `origin + t*dir` for `0 < t < tmax`, ignoring triangles
whose identifier `id` has `skip(id) == true`.
"""
function any_hit(b::BVH, o::Vec3, d::Vec3, tmax = Inf, skip::S = nothing) where {S}
    isempty(b.nodes) && return false
    inv = _safe_inv(d)
    stack = MVector{64,Int32}(undef)
    sp = 1
    stack[1] = 1
    @inbounds while sp > 0
        ni = stack[sp]; sp -= 1
        node = b.nodes[ni]
        _slab(node, o, inv, tmax) || continue
        if node.b < 0
            for k in node.a:(node.a - node.b - 1)
                it = b.items[k]
                _intersect(o, d, b.v0[it], b.e1[it], b.e2[it], tmax) < Inf &&
                    !_skipped(skip, b.ids[it]) && return true
            end
        else
            stack[sp+1] = node.a
            stack[sp+2] = node.b
            sp += 2
        end
    end
    return false
end

"""
    _unblocked!(open, bvh, origins, dirs, invs, cache) -> open

Packet form of `any_hit` with `tmax = Inf` for rays that share a few directions. On
entry, bit `j-1` of `open[i]` selects the ray `origins[i] + t*dirs[j]`, with
`length(dirs) ≤ 16` and `invs[j] = _safe_inv(dirs[j])`. On exit, only the bits of rays
that hit nothing remain, exactly as `!any_hit(bvh, origins[i], dirs[j])` would give
them. `cache[j]` is a leaf (node index) that blocked direction `j` before, or 0, and it
is tested first and updated.

The packet is traversed once. Interior nodes are culled by a slab test that is
conservative over the origins' bounding box and the inverse direction components, and
leaves by one test per direction. Each ray then takes a separate slab
test and triangle tests. Floating-point subtraction and products are monotone, so the
conservative tests never cull a node that a ray passes. The slab test is monotone in box
containment, so a ray passes the test of a leaf only if it passes the test of every
ancestor. Each ray therefore tests only the triangles that its `any_hit` traversal
reaches, and each of them until one blocks it.
"""
function _unblocked!(open::AbstractVector{UInt16}, b::BVH, os::AbstractVector{Vec3},
                     dirs::AbstractVector{Vec3}, invs::AbstractVector{Vec3},
                     cache::AbstractVector{Int32})
    n, nd = length(os), length(dirs)
    nd <= 16 || throw(ArgumentError("at most 16 directions"))
    (isempty(b.nodes) || n == 0) && return open
    alive = 0
    used = UInt16(0)
    @inbounds for i in 1:n
        m = open[i]
        for j in 1:nd
            (m >> (j - 1)) & 0x1 == 0x1 || continue
            c = cache[j]
            c > 0 && _leaf_blocks(b, b.nodes[c], os[i], dirs[j], invs[j]) &&
                (m &= ~(UInt16(1) << (j - 1)))
        end
        open[i] = m
        used |= m
        alive += count_ones(m)
    end
    alive == 0 && return open
    ilo, ihi = Vec3(Inf, Inf, Inf), Vec3(-Inf, -Inf, -Inf)
    @inbounds for j in 1:nd
        if (used >> (j - 1)) & 0x1 == 0x1
            ilo = map(_fmin, ilo, invs[j]); ihi = map(_fmax, ihi, invs[j])
        end
    end
    olo = ohi = os[1]
    @inbounds for i in 2:n
        olo = map(_fmin, olo, os[i]); ohi = map(_fmax, ohi, os[i])
    end
    stack = MVector{64,Int32}(undef)
    sp = 1
    stack[1] = 1
    @inbounds while sp > 0
        ni = stack[sp]; sp -= 1
        node = b.nodes[ni]
        _packet_slab(node, olo, ohi, ilo, ihi) || continue
        if node.b < 0
            live = UInt16(0)
            for j in 1:nd
                (used >> (j - 1)) & 0x1 == 0x1 || continue
                _packet_slab(node, olo, ohi, invs[j], invs[j]) && (live |= UInt16(1) << (j - 1))
            end
            live == 0 && continue
            for i in 1:n
                m = open[i]
                r = m & live
                r == 0 && continue
                for j in 1:nd
                    (r >> (j - 1)) & 0x1 == 0x1 || continue
                    if _leaf_blocks(b, node, os[i], dirs[j], invs[j])
                        m &= ~(UInt16(1) << (j - 1))
                        cache[j] = ni
                        alive -= 1
                    end
                end
                open[i] = m
            end
            alive == 0 && return open
        else
            stack[sp+1] = node.a
            stack[sp+2] = node.b
            sp += 2
        end
    end
    return open
end

# Whether the ray `o + t*d` (t > 0) passes the slab test of leaf `node` and hits one of its
# triangles, which is the test of `any_hit` at that leaf.
@inline function _leaf_blocks(b::BVH, node::BVHNode, o::Vec3, d::Vec3, inv::Vec3)
    _slab(node, o, inv, Inf) || return false
    @inbounds for k in node.a:(node.a - node.b - 1)
        it = b.items[k]
        _intersect(o, d, b.v0[it], b.e1[it], b.e2[it], Inf) < Inf && return true
    end
    return false
end

# A slab test passed whenever a ray with origin in [olo, ohi] and inverse direction in
# [ilo, ihi] passes `_slab(node, o, inv, Inf)`. Per axis, the plane crossings of the ray
# lie between the extreme corner products, and an axis whose inverse components change
# sign does not cull.
@inline function _packet_slab(node::BVHNode, olo::Vec3, ohi::Vec3, ilo::Vec3, ihi::Vec3)
    tn, tf = -Inf, Inf
    @inbounds for a in 1:3
        p, q = ilo[a], ihi[a]
        (p > 0 || q < 0) || continue
        x1, x2 = node.lo[a] - ohi[a], node.lo[a] - olo[a]
        x3, x4 = node.hi[a] - ohi[a], node.hi[a] - olo[a]
        lo = _fmin(_fmin(_fmin(x1 * p, x1 * q), _fmin(x2 * p, x2 * q)),
                   _fmin(_fmin(x3 * p, x3 * q), _fmin(x4 * p, x4 * q)))
        hi = _fmax(_fmax(_fmax(x1 * p, x1 * q), _fmax(x2 * p, x2 * q)),
                   _fmax(_fmax(x3 * p, x3 * q), _fmax(x4 * p, x4 * q)))
        tn = _fmax(tn, lo)
        tf = _fmin(tf, hi)
    end
    return tn <= tf && tf >= 0
end

"""
    _sah_bvh(bvh) -> BVH

The same triangles as `bvh` regrouped by a binned surface-area heuristic, which
`Target` uses for every ray query. A median-split tree has fat interior boxes inside a
concave enclosure, so a chord across a hohlraum visits about 700 nodes and 140
triangles, while this tree visits about 55 and 10. Hit results are unchanged, since the
triangle tests are the same and only the culling boxes differ. The difference matters
only for a ray that grazes a triangle within round-off.
"""
function _sah_bvh(b::BVH; leaf::Integer = 4, nbins::Integer = 16)
    n = length(b.v0)
    items = Int32.(collect(1:n))
    nodes = BVHNode[]
    n == 0 && return BVH(nodes, items, b.v0, b.e1, b.e2, b.ids)
    lo = [min.(b.v0[k], b.v0[k] + b.e1[k], b.v0[k] + b.e2[k]) for k in 1:n]
    hi = [max.(b.v0[k], b.v0[k] + b.e1[k], b.v0[k] + b.e2[k]) for k in 1:n]
    cen = [(lo[k] + hi[k]) / 2 for k in 1:n]
    bins = (zeros(Int, nbins), Vector{Vec3}(undef, nbins), Vector{Vec3}(undef, nbins),
            zeros(nbins))
    _sah_build!(nodes, items, lo, hi, cen, 1, n, leaf, bins, 0)
    return BVH(nodes, items, b.v0, b.e1, b.e2, b.ids)
end

_box_area(lo, hi) = (e = hi - lo; 2 * (e[1] * e[2] + e[2] * e[3] + e[3] * e[1]))
_bin(c, ax, clo, chi, nb) = clamp(floor(Int, (c[ax] - clo[ax]) / (chi[ax] - clo[ax]) * nb) + 1, 1, nb)

# The traversals keep their node stack in a fixed `MVector{64}`, which holds a tree of
# depth 63. The median split halves the count, so its depth is at most 31. A surface-area
# split can peel off a few triangles at a time (sizes in geometric progression), so below
# `_SAH_MAX_DEPTH` the build switches to the median split, and the depth stays within
# 32 + 31.
const _SAH_MAX_DEPTH = 32

# Returns the depth of the deepest node of a tree (0 for a single leaf or no nodes).
function _bvh_depth(b::BVH, ni::Integer = 1)
    isempty(b.nodes) && return 0
    node = b.nodes[ni]
    return node.b < 0 ? 0 : 1 + max(_bvh_depth(b, node.a), _bvh_depth(b, node.b))
end

function _sah_build!(nodes, items, lo, hi, cen, first, last, leaf, bins, depth)
    blo, bhi = Vec3(Inf, Inf, Inf), Vec3(-Inf, -Inf, -Inf)
    clo, chi = blo, bhi
    for k in first:last
        it = items[k]
        blo = min.(blo, lo[it]); bhi = max.(bhi, hi[it])
        clo = min.(clo, cen[it]); chi = max.(chi, cen[it])
    end
    idx = length(nodes) + 1
    count = last - first + 1
    if count <= leaf || maximum(chi - clo) == 0
        push!(nodes, BVHNode(blo, bhi, Int32(first), Int32(-count)))
        return idx
    end
    push!(nodes, BVHNode(blo, bhi, 0, 0))     # placeholder
    # the split between centroid bins is at the least Σ count × box area over the two sides
    bc, bl, bh, rcost = bins
    nb = length(bc)
    best, bax, bs = Inf, 0, 0
    for ax in 1:3
        depth < _SAH_MAX_DEPTH || break
        chi[ax] > clo[ax] || continue
        fill!(bc, 0); fill!(bl, Vec3(Inf, Inf, Inf)); fill!(bh, Vec3(-Inf, -Inf, -Inf))
        for k in first:last
            it = items[k]
            s = _bin(cen[it], ax, clo, chi, nb)
            bc[s] += 1; bl[s] = min.(bl[s], lo[it]); bh[s] = max.(bh[s], hi[it])
        end
        rl, rh, nr = Vec3(Inf, Inf, Inf), Vec3(-Inf, -Inf, -Inf), 0
        for s in nb:-1:2
            rl = min.(rl, bl[s]); rh = max.(rh, bh[s]); nr += bc[s]
            rcost[s] = nr == 0 ? Inf : nr * _box_area(rl, rh)
        end
        ll, lh, nl = Vec3(Inf, Inf, Inf), Vec3(-Inf, -Inf, -Inf), 0
        for s in 1:nb-1
            ll = min.(ll, bl[s]); lh = max.(lh, bh[s]); nl += bc[s]
            nl == 0 && continue
            c = nl * _box_area(ll, lh) + rcost[s+1]
            c < best && ((best, bax, bs) = (c, ax, s))
        end
    end
    v = view(items, first:last)
    if bax == 0
        mid = (first + last) ÷ 2
        axis = argmax(chi - clo)
        partialsort!(v, mid - first + 1; by = it -> cen[it][axis])
    else
        m = 0
        for k in eachindex(v)
            _bin(cen[v[k]], bax, clo, chi, nb) <= bs && (m += 1; (v[m], v[k]) = (v[k], v[m]))
        end
        mid = first + m - 1
    end
    l = _sah_build!(nodes, items, lo, hi, cen, first, mid, leaf, bins, depth + 1)
    r = _sah_build!(nodes, items, lo, hi, cen, mid + 1, last, leaf, bins, depth + 1)
    nodes[idx] = BVHNode(blo, bhi, Int32(l), Int32(r))
    return idx
end

# ---------------------------------------------------------------- nearest points

# Return the point of segment [a, b] nearest to p. A segment of zero length returns a.
@inline function _closest_on_segment(p::Vec3, a::Vec3, b::Vec3)
    ab = b - a
    L2 = dot(ab, ab)
    L2 > 0 || return a
    return a + clamp(dot(p - a, ab) / L2, 0.0, 1.0) * ab
end

# Return the point of triangle (a, b, c) nearest to p, by the Voronoi regions of the
# vertices, edges, and face (Ericson, Real-Time Collision Detection, §5.1.5). A triangle of
# zero area has no face region, so its nearest point is the nearest point on its edges.
function _closest_on_triangle(p::Vec3, a::Vec3, b::Vec3, c::Vec3)
    ab, ac = b - a, c - a
    n = cross(ab, ac)
    if !(dot(n, n) > 1e-24 * dot(ab, ab) * dot(ac, ac))
        x1, x2, x3 = _closest_on_segment(p, a, b), _closest_on_segment(p, b, c), _closest_on_segment(p, c, a)
        d1, d2, d3 = sum(abs2, p - x1), sum(abs2, p - x2), sum(abs2, p - x3)
        return d1 <= d2 && d1 <= d3 ? x1 : d2 <= d3 ? x2 : x3
    end
    ap = p - a
    d1, d2 = dot(ab, ap), dot(ac, ap)
    (d1 <= 0 && d2 <= 0) && return a
    bp = p - b
    d3, d4 = dot(ab, bp), dot(ac, bp)
    (d3 >= 0 && d4 <= d3) && return b
    vc = d1 * d4 - d3 * d2
    (vc <= 0 && d1 >= 0 && d3 <= 0) && return a + d1 / (d1 - d3) * ab
    cp = p - c
    d5, d6 = dot(ab, cp), dot(ac, cp)
    (d6 >= 0 && d5 <= d6) && return c
    vb = d5 * d2 - d1 * d6
    (vb <= 0 && d2 >= 0 && d6 <= 0) && return a + d2 / (d2 - d6) * ac
    va = d3 * d6 - d5 * d4
    (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) && return b + (d4 - d3) / ((d4 - d3) + (d5 - d6)) * (c - b)
    s = 1 / (va + vb + vc)
    return a + (vb * s) * ab + (vc * s) * ac
end

# Return the nearest points of segments [p1, q1] and [p2, q2] (Ericson, §5.1.9). Parallel
# segments return one of their nearest pairs, and a segment of zero length is a point.
function _closest_on_segments(p1::Vec3, q1::Vec3, p2::Vec3, q2::Vec3)
    d1, d2, r = q1 - p1, q2 - p2, p1 - p2
    a, e, f = dot(d1, d1), dot(d2, d2), dot(d2, r)
    a == 0 && e == 0 && return p1, p2
    if a == 0
        return p1, p2 + clamp(f / e, 0.0, 1.0) * d2
    end
    c = dot(d1, r)
    if e == 0
        return p1 + clamp(-c / a, 0.0, 1.0) * d1, p2
    end
    b = dot(d1, d2)
    denom = a * e - b * b
    s = denom > 0 ? clamp((b * f - c * e) / denom, 0.0, 1.0) : 0.0
    t = (b * s + f) / e
    if t < 0
        t, s = 0.0, clamp(-c / a, 0.0, 1.0)
    elseif t > 1
        t, s = 1.0, clamp((b - c) / a, 0.0, 1.0)
    end
    return p1 + s * d1, p2 + t * d2
end

# Return the point where segment [p, q] crosses triangle (a, b, c), or `nothing` when it
# does not. A segment in the triangle's plane returns `nothing`: the edge distances of
# `triangle_distance` find a contact in the plane.
function _segment_crossing(p::Vec3, q::Vec3, a::Vec3, b::Vec3, c::Vec3)
    d, e1, e2 = q - p, b - a, c - a
    h = cross(d, e2)
    det = dot(e1, h)
    det == 0 && return nothing
    inv = 1 / det
    s = p - a
    u = dot(s, h) * inv
    (u < 0 || u > 1) && return nothing
    g = cross(s, e1)
    v = dot(d, g) * inv
    (v < 0 || u + v > 1) && return nothing
    t = dot(e2, g) * inv
    (t < 0 || t > 1) && return nothing
    return p + t * d
end

"""
    triangle_distance(p1, p2, p3, q1, q2, q3) -> (distance, x, y)

Return the distance between triangles (p1, p2, p3) and (q1, q2, q3), a nearest point `x`
on the first and `y` on the second. Triangles that touch or intersect have distance 0,
with `x == y` at a common point.

Two disjoint triangles are nearest at a vertex of one and a point of the other, or at a
point on an edge of each. The function therefore computes the minimum of the six
vertex–triangle and nine edge–edge distances. When that minimum is positive, it tests the
six edges for a crossing of the other triangle, which detects triangles that intersect
without touching at a vertex or an edge. A triangle of zero area is treated as its edges.
"""
function triangle_distance(p1::Vec3, p2::Vec3, p3::Vec3, q1::Vec3, q2::Vec3, q3::Vec3)
    best, x, y = Inf, p1, q1
    for v in (p1, p2, p3)
        w = _closest_on_triangle(v, q1, q2, q3)
        d = sum(abs2, v - w)
        d < best && ((best, x, y) = (d, v, w))
    end
    for v in (q1, q2, q3)
        w = _closest_on_triangle(v, p1, p2, p3)
        d = sum(abs2, v - w)
        d < best && ((best, x, y) = (d, w, v))
    end
    P, Q = (p1, p2, p3), (q1, q2, q3)
    for i in 1:3, j in 1:3
        u, w = _closest_on_segments(P[i], P[mod1(i + 1, 3)], Q[j], Q[mod1(j + 1, 3)])
        d = sum(abs2, u - w)
        d < best && ((best, x, y) = (d, u, w))
    end
    if best > 0
        for i in 1:3
            z = _segment_crossing(P[i], P[mod1(i + 1, 3)], q1, q2, q3)
            z === nothing || return (0.0, z, z)
            z = _segment_crossing(Q[i], Q[mod1(i + 1, 3)], p1, p2, p3)
            z === nothing || return (0.0, z, z)
        end
    end
    return (sqrt(best), x, y)
end

# The corners of triangle slot `it` of a hierarchy.
@inline _corners(b::BVH, it) = (v = b.v0[it]; (v, v + b.e1[it], v + b.e2[it]))

# The squared distance from point p to the box of a node (0 inside the box).
@inline _box_distance2(node::BVHNode, p::Vec3) = sum(abs2, max.(node.lo - p, 0.0, p - node.hi))

# The squared distance between the boxes of two nodes (0 where they overlap).
@inline _box_distance2(a::BVHNode, b::BVHNode) = sum(abs2, max.(b.lo - a.hi, 0.0, a.lo - b.hi))

"""
    nearest_point(bvh, p) -> (; distance, point, id)

Return the triangle of `bvh` nearest to the point `p`: the distance, the nearest point on
the triangle, and the triangle's identifier (the `ids` entry given to `BVH`). The traversal skips
each box that lies farther from `p` than the nearest triangle found so far, so the result
equals the minimum over every triangle. An empty hierarchy returns distance `Inf` and
`id = 0`.
"""
function nearest_point(b::BVH, p::Vec3)
    isempty(b.nodes) && return (; distance = Inf, point = p, id = Int32(0))
    best, point, id = Inf, p, Int32(0)
    stack = Int32[1]
    @inbounds while !isempty(stack)
        node = b.nodes[pop!(stack)]
        _box_distance2(node, p) < best || continue
        if node.b < 0
            for k in node.a:(node.a - node.b - 1)
                it = b.items[k]
                x = _closest_on_triangle(p, _corners(b, it)...)
                d = sum(abs2, p - x)
                d < best && ((best, point, id) = (d, x, b.ids[it]))
            end
        else
            l, r = b.nodes[node.a], b.nodes[node.b]
            # the nearer child is popped first
            if _box_distance2(l, p) <= _box_distance2(r, p)
                push!(stack, node.b, node.a)
            else
                push!(stack, node.a, node.b)
            end
        end
    end
    return (; distance = sqrt(best), point, id)
end

"""
    mesh_distance(a::BVH, b::BVH) -> (; distance, a, b, ida, idb)

Return the minimum distance between the triangles of two hierarchies, a nearest point on
each (`a` and `b`), and the identifiers of the two triangles. Meshes that touch or
intersect have distance 0. The traversal descends both trees together and skips each
pair of boxes that lies farther apart than the nearest triangle pair found so far, so the
result equals the minimum of `triangle_distance` over every pair of triangles.
Either hierarchy empty gives distance `Inf`.
"""
function mesh_distance(A::BVH, B::BVH)
    none = (; distance = Inf, a = Vec3(NaN, NaN, NaN), b = Vec3(NaN, NaN, NaN), ida = Int32(0), idb = Int32(0))
    (isempty(A.nodes) || isempty(B.nodes)) && return none
    best, xa, xb, ia, ib = Inf, none.a, none.b, Int32(0), Int32(0)
    stack = Tuple{Int32,Int32}[(Int32(1), Int32(1))]
    @inbounds while !isempty(stack)
        i, j = pop!(stack)
        na, nb = A.nodes[i], B.nodes[j]
        _box_distance2(na, nb) < best || continue
        if na.b < 0 && nb.b < 0
            for k in na.a:(na.a - na.b - 1), m in nb.a:(nb.a - nb.b - 1)
                s, t = A.items[k], B.items[m]
                d, x, y = triangle_distance(_corners(A, s)..., _corners(B, t)...)
                if d * d < best
                    best, xa, xb, ia, ib = d * d, x, y, A.ids[s], B.ids[t]
                    best == 0 && return (; distance = 0.0, a = xa, b = xb, ida = ia, idb = ib)
                end
            end
            continue
        end
        # Split the node with the larger box, or the one that is not a leaf.
        split_a = nb.b < 0 || (na.b >= 0 && sum(abs2, na.hi - na.lo) >= sum(abs2, nb.hi - nb.lo))
        c1, c2 = split_a ? ((na.a, j), (na.b, j)) : ((i, nb.a), (i, nb.b))
        d1 = _box_distance2(A.nodes[c1[1]], B.nodes[c1[2]])
        d2 = _box_distance2(A.nodes[c2[1]], B.nodes[c2[2]])
        # the nearer pair is popped first
        d1 <= d2 ? push!(stack, c2, c1) : push!(stack, c1, c2)
    end
    return (; distance = sqrt(best), a = xa, b = xb, ida = ia, idb = ib)
end
