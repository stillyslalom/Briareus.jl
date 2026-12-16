# This file fits aperture components to the openings of a cavity, such as one selected
# from imported CAD, so that the cavity view factors can be balanced.

"""
    fit_apertures(target, point = (0, 0, 0); size = nothing, pair = 0.25,
                  closed = true) -> Target

Return the cavity around `point` (mm) in `target`, closed by apertures fitted to its
openings, such as the entrance holes and waist gap of a cavity selected from imported
CAD. The result contains the elements of `target` inside the cavity, the apertures, and
the obstacles of `target`. It is declared closed by default, so `RadiationModel`
balances its view factors, and [`open_fraction`](@ref) on it shows the remaining leaks.
`cad_target(...; apertures = true)` and `visrad_target(...; apertures = true)` fit the
apertures in the same call.

An opening is bounded by rims, which are the triangle edges of one-sided surfaces and
apertures that only one triangle uses. Two-sided surfaces, such as foils, and obstacles
have no rims. Where parts of an assembly touch, a rim edge is a contact and not an
opening. With ρ a quarter of the rim element size, as in the contact test of
[`enclosure`](@ref), a rim edge is a contact in three cases:

- Another part lies on the front side of the edge, within 1% of the edge length, as a
  washer does over the edge of a hole that it rests on.
- Another part crosses the continuation of the rim triangle within ρ beyond the edge, as
  a washer face does just above the bore that it covers.
- A surface of another part, within 60° of parallel to the rim triangle, lies within ρ
  of the point 2ρ beyond the edge. A bore that continues in another part meets this
  test, and so does a washer face trimmed where it rests on a cap.

Surfaces of the same part never count, so an edge where the cavity selection cut a
surface remains an opening. The tests need the surfaces that the selection removed.
Select the cavity with `enclosure(...; obstacles = true)`, which retains them as
obstacles, or use `cad_target(...; apertures = true)`, which tests against every part.
On a cavity without them, a trimmed contact edge receives a spurious aperture.

The remaining edges form loops, which are split where a loop passes a vertex twice. Each
loop receives a candidate cap that spans it. Two loops at a Hausdorff distance of at
most `pair` times the smaller loop diameter also receive a candidate band of one row of
triangles between them, as across the waist gap between two hohlraum halves. Loops that
coincide within their chord sag are contacts and receive no candidates. A candidate that
lies on an aperture of `target` is dropped, and the cut may pass through that aperture
at no cost.

The apertures are the candidates that a minimum cut between `point` and the outside
passes through. The cut runs through a graph whose nodes are the elements and the two
sides of each candidate. Diffuse rays, 32 per element, join each node to the nodes that
they meet first, in proportion to exchange area. A ray that escapes, meets an obstacle,
or meets the back of a one-sided surface leaves the view factors and counts as open.
The cut costs the aperture area plus 4 times the exchange area that it leaves open or
separates from the cavity. It therefore caps an opening rather than leaving it open, and it closes each
opening where the opening is narrowest. A band around a waist gap costs less than a
disk across the cavity, and an entrance hole costs less than the edges of the structure
seen through it.

The elements beyond the apertures, such as that structure, are removed from the result.
When `target` has obstacles, the removed portions become obstacles, as in
[`enclosure`](@ref). The cost factor 4 and the thresholds above are engineering defaults,
and no facility criterion sets them.

The caps and bands take the following shapes:

- A loop of at least six vertices on one circle, within 2 × 10⁻³ of its radius or
  0.2 µm, is closed by a disk of polar elements on a [`DiskSurface`](@ref).
- Two coaxial circles of equal radius are joined by a band on a
  [`CylinderSurface`](@ref), and two of different radii and heights are joined by a band
  on a [`ConeSurface`](@ref). Two concentric circles in one plane are joined by a flat
  annulus.
- Other loops are triangulated in their mean plane and remeshed into elements of `size`
  ([`remesh_mesh`](@ref)). Other loop pairs are joined by flat triangles.

The cap and band vertices on a rim are the rim vertices, so the apertures meet the
cavity surfaces without cracks. Each aperture faces the cavity. `size` (mm) is the cap
element size, and by default it equals the median size of the rim elements of each
opening. The apertures are named `opening_1`, `opening_2`, and so on, in order of
decreasing area, and the numbers skip names that other components of `target` use.

Some openings remain open. Rim chains that do not close receive no candidate, with a
warning. An element that spans a cap, such as a capsule stalk through a hole with
clearance around it, joins the two sides of the cap, so the cut does not pass through
it. [`open_fraction`](@ref) shows such leaks. Build their apertures directly with
[`aperture`](@ref) and pass them in `target`.
"""
function fit_apertures(t::Target, point = (0.0, 0.0, 0.0); size::Union{Nothing,Real} = nothing,
                       pair::Real = 0.25, closed::Bool = true)
    return first(_close_cavity(t, point, Component[]; size, pair, closed))
end

# Returns the target of `fit_apertures` and the element of `t` for each of its elements,
# which is 0 on the fitted apertures. The components `extra` serve the contact tests only
# (`_fit_apertures`). The elements of `t` that `keep` marks remain in the result, such as
# a backlighter foil outside the cavity.
function _close_cavity(t::Target, point, extra::Vector{Component}; size = nothing, pair = 0.25,
                       closed::Bool = true, keep::AbstractVector{Bool} = falses(nelements(t)))
    length(keep) == nelements(t) || throw(ArgumentError("keep must have one entry per element"))
    holes, kept = _fit_apertures(t, point, extra; size, pair)
    kept .|= keep
    for (i, c) in enumerate(t.components)
        c.kind === :aperture && (kept[t.comp_elems[i]] .= true)
    end
    obstacles = any(c -> c.kind === :obstacle, t.components)
    cut, from = _cut_target(t, kept, Dict{Int,BitVector}(), obstacles)
    out = Target([cut.components; holes]; closed, t.visibility)
    return out, [from; zeros(Int, nelements(out) - length(from))]
end

# `_RimEdge` is a rim edge from `a` to `b`, in the winding of its triangle `tri`. The
# other fields contain the following:
# - `ka` and `kb`: the vertex keys.
# - `part`: the triangle's part.
# - `away`: the unit vector in the triangle plane that crosses the edge away from the
#   triangle.
# - `normal`: the triangle's front normal.
# - `size`: the rim element size (`_element_size`).
struct _RimEdge
    a::Vec3
    b::Vec3
    ka::NTuple{3,Int}
    kb::NTuple{3,Int}
    tri::Int
    part::Symbol
    away::Vec3
    normal::Vec3
    size::Float64
end

# `_RimLoop` is a closed loop of rim vertices `p`, in which the last vertex connects to
# the first, with the rim edges `edges` along it (indices into the edge list). `normal` is the unit
# Newell normal, which follows the loop direction. `circle` is `(; center, normal,
# radius)` when the vertices lie on one circle, and `nothing` otherwise. `_rim_loop`
# describes the other fields.
struct _RimLoop
    p::Vector{Vec3}
    edges::Vector{Int}
    center::Vec3
    normal::Vec3
    diameter::Float64
    sag::Float64
    size::Float64
    circle::Union{Nothing,@NamedTuple{center::Vec3, normal::Vec3, radius::Float64}}
end

# `_OPEN_COST` is the cost of 1 mm² of exchange area that the cut leaves open to the
# outside or separates from the cavity, relative to 1 mm² of aperture. Leaving an opening uncapped, or cutting
# the cavity through its surfaces, therefore costs more than capping the opening. The
# value is an engineering default.
const _OPEN_COST = 4.0

# Returns the apertures of `fit_apertures` and a mask of the elements of `t` inside the
# cavity. The components `extra` serve the contact tests only, such as the CAD parts
# before the cavity selection.
function _fit_apertures(t::Target, point, extra::Vector{Component}; size::Union{Nothing,Real} = nothing,
                        pair::Real = 0.25, rays::Integer = 32, cost::Real = _OPEN_COST)
    size === nothing || size > 0 || throw(ArgumentError("size must be positive"))
    pair >= 0 || throw(ArgumentError("pair must not be negative"))
    rays > 0 || throw(ArgumentError("rays must be positive"))
    edges = _rim_edges(t)
    bvh, ids = _part_bvh(t, extra)
    filter!(e -> !_contact_edge(bvh, ids[e.part], e), edges)
    loops = [_rim_loop(edges, p, es) for (p, es) in _trace_loops(edges)]
    filter!(l -> length(l.p) >= 3, loops)
    # Loops within `pair` diameters of each other form candidate pairs. Two loops that
    # coincide are contacts.
    cands = Tuple{Float64,Int,Int}[]
    for j in eachindex(loops), i in 1:j-1
        A, B = loops[i], loops[j]
        lim = pair * min(A.diameter, B.diameter)
        _box_gap(A.p, B.p) <= lim || continue
        H = max(_one_sided(A.p, B.p), _one_sided(B.p, A.p))
        H <= lim && push!(cands, (H / min(A.diameter, B.diameter), i, j))
    end
    contact = falses(length(loops))
    for (_, i, j) in cands
        first(_pair_kind(loops[i], loops[j])) === :coincident && (contact[i] = contact[j] = true)
    end
    # Each loop that is not a contact receives a candidate cap, and each pair of such loops
    # receives a candidate band. The cut chooses among them, and the apertures of `t` are
    # free candidates.
    shapes = Tuple{Mesh,Union{Nothing,CurvedSurface}}[]
    for (i, l) in enumerate(loops)
        (contact[i] || _bounds_face(l, edges)) && continue
        h = size === nothing ? l.size : Float64(size)
        m, surf = l.circle === nothing ? (_polygon_cap(l, h), nothing) :
                  (_disk_cap(l, h), DiskSurface(l.circle.center, l.circle.normal))
        isempty(m.triangles) || push!(shapes, (m, surf))
    end
    for (_, i, j) in cands
        (contact[i] || contact[j]) && continue
        push!(shapes, (_band(loops[i], loops[j]), last(_pair_kind(loops[i], loops[j]))))
    end
    # A candidate that lies on a surface or an aperture of `t` is dropped, since rays would
    # meet the two at random. A cap across the outer edge of a flat face lies on the face,
    # for example. A candidate lies on them when half of its area is within a quarter
    # element of surfaces within 60° of parallel to it.
    given = [c.mesh for c in t.components if c.kind === :aperture]
    gb = _mesh_bvh(given)
    filter!(shapes) do (m, _)
        A = [_tri_area(m, k) for k in eachindex(m.triangles)]
        reach = (size === nothing ? sqrt(sum(A) / length(m.patches)) : Float64(size)) / 4
        near = 0.0
        for (k, (a, b, c)) in enumerate(m.triangles)
            V = m.vertices
            x, n = (V[a] + V[b] + V[c]) / 3, normalize(_tri_cross(V[a], V[b], V[c]))
            (_near_other(t.bvh, x, reach, Int32(0), n) || _near_other(gb, x, reach, Int32(0), n)) && (near += A[k])
        end
        near < sum(A) / 2
    end
    inside, side = _cavity_cut(t, Vec3(point...), [first.(shapes); given], length(shapes), Int(rays), Float64(cost))
    comps = Tuple{Mesh,Union{Nothing,CurvedSurface}}[]
    for (i, (m, surf)) in enumerate(shapes)
        side[i] == 0 && continue
        # The aperture faces the side inside the cavity.
        side[i] < 0 && (m = Mesh(m.vertices, [(a, c, b) for (a, b, c) in m.triangles], m.patches))
        if surf isa DiskSurface
            n = sum(_tri_cross(m.vertices[a], m.vertices[b], m.vertices[c]) for (a, b, c) in m.triangles)
            surf = DiskSurface(surf.center, dot(n, surf.normal) < 0 ? -surf.normal : surf.normal)
        end
        push!(comps, (m, surf))
    end
    sort!(comps; by = x -> -sum(_tri_area(x[1], k) for k in eachindex(x[1].triangles)))
    used = Set(c.name for c in t.components)
    out = Component[]
    k = 0
    for (m, surf) in comps
        name = Symbol("opening_", k += 1)
        while name in used
            name = Symbol("opening_", k += 1)
        end
        push!(out, aperture(name, m; surface = surf))
    end
    return out, inside
end

# Returns the mask of elements of `t` inside the cavity around `p` and, for each of the
# first `nfit` meshes in `caps`, the side that faces the cavity. The side is 1 for the side
# that the triangle normals point to, -1 for the other side, and 0 when the cut does not
# pass through the cap. Cutting the remaining caps costs nothing.
#
# The cut is the minimum cut between `p` and the outside in a graph whose nodes are the
# elements and the two sides of each cap. Diffuse rays from each node join it to the node
# that each ray meets first, with a capacity of `cost` times the node area per ray.
# Rays that escape join the node to the outside. The two sides of a cap are joined by the
# cap area, and the point is joined to the nodes that rays from it meet first.
function _cavity_cut(t::Target, p::Vec3, caps::Vector{Mesh}, nfit::Int, rays::Int, cost::Float64)
    N, C = nelements(t), length(caps)
    src, sink = N + 2C + 1, N + 2C + 2
    cb = _mesh_bvh(caps)
    ε = _ray_eps(t)
    # Returns the node that the ray `x + s w` meets first and the distance to it. The node
    # is 0 for an obstacle or the back of a one-sided surface, and `sink` when the ray
    # escapes.
    function hit(x::Vec3, w::Vec3)
        s, j = closest_hit(t.bvh, x, w)
        sc, it = _closest_cap(cb, x, w, Float64(s), 0)
        if it != 0
            c = Int(cb.ids[it])
            return (dot(w, cross(cb.e1[it], cb.e2[it])) < 0 ? N + 2c - 1 : N + 2c), sc
        end
        j == 0 && return sink, Inf
        return Int(dot(w, t.tri_normal[j]) < 0 ? t.tri_front[j] : t.tri_back[j]), Float64(s)
    end
    corners(k) = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
    cast = trues(N)                    # aperture elements cast no rays
    for (ci, c) in enumerate(t.components)
        c.kind === :aperture && (cast[t.comp_elems[ci]] .= false)
    end
    # Each node casts rays from its triangles, along their unit normals toward its side.
    sources = Vector{Tuple{Vector{NTuple{3,Vec3}},Vector{Vec3},Float64,Int}}(undef, N + 2C)
    for e in 1:N
        ks = t.elem_tris[e]
        sources[e] = (map(corners, ks), [t.tri_front[k] == e ? t.tri_normal[k] : -t.tri_normal[k] for k in ks],
                      t.elem_area[e], cast[e] ? rays : 0)
    end
    for (c, m) in enumerate(caps)
        tris = [(m.vertices[a], m.vertices[b], m.vertices[d]) for (a, b, d) in m.triangles]
        n = [normalize(_tri_cross(x...)) for x in tris]
        A = sum(x -> norm(_tri_cross(x...)) / 2, tris)
        nr = clamp(8 * length(tris), rays, 32rays)
        sources[N+2c-1] = (tris, n, A, nr)
        sources[N+2c] = (tris, -n, A, nr)
    end
    hits = Vector{Vector{Int}}(undef, N + 2C)
    _cast_nodes!(hits, sources, hit, ε)
    # The capacities are the undirected couplings, escapes, and caps. A ray that meets an
    # obstacle or the back of a one-sided surface leaves the view factors as an escaping
    # ray does, so it joins the sink.
    couple = Dict{Tuple{Int,Int},Float64}()
    for (i, hs) in enumerate(hits)
        isempty(hs) && continue
        w = cost * sources[i][3] / length(hs)
        for h in hs
            h == i && continue
            key = h == sink || h == 0 ? (i, sink) : minmax(i, h)
            couple[key] = get(couple, key, 0.0) + w
        end
    end
    g = _FlowGraph(N + 2C + 2)
    for ((i, j), c) in couple
        _add_arc!(g, i, j, c, j == sink ? 0.0 : c)
    end
    for c in 1:C
        A = c <= nfit ? sources[N+2c][3] : 0.0
        _add_arc!(g, N + 2c - 1, N + 2c, A, A)
    end
    # Rays from the point pass through the backs of one-sided surfaces, as in `enclosure`.
    big = 1 + 1e3 * sum(g.cap)
    golden = π * (3 - sqrt(5))
    reached = Set{Int}()
    for i in 0:4095
        z = 1 - (2i + 1) / 4096
        ρ = sqrt(max(1 - z^2, 0.0))
        d = Vec3(ρ * cos(i * golden), ρ * sin(i * golden), z)
        x = p
        for _ in 1:64
            h, s = hit(x, d)
            if h != 0
                h == sink || push!(reached, h)
                break
            end
            x += (s + ε) * d
        end
    end
    foreach(h -> _add_arc!(g, src, h, big, 0.0), reached)
    tol = 1e-12 * big
    _max_flow!(g, src, sink, tol)
    S = _reachable(g, src, tol)
    side = [S[N+2c-1] == S[N+2c] ? 0 : S[N+2c-1] ? 1 : -1 for c in 1:nfit]
    return S[1:N], side
end

# Casts the rays of every node in `_cavity_cut` on all threads.
function _cast_nodes!(hits, sources, hit, ε)
    Threads.@threads for i in eachindex(sources)
        tris, n, _, nr = sources[i]
        hits[i] = _cast_from(hit, tris, n, nr, i, ε)
    end
    return hits
end

# Returns the nodes that `n` diffuse rays from the triangles `tris` meet first. The ray
# origins are distributed over the triangles in proportion to area. The directions are
# cosine-weighted about the unit normals `nrm` and drawn from a stratified set in random
# order.
function _cast_from(hit, tris::Vector{NTuple{3,Vec3}}, nrm::Vector{Vec3}, n::Int, seed::Int, ε::Float64)
    n == 0 && return Int[]
    cum = cumsum([norm(_tri_cross(x...)) / 2 for x in tris])
    rng = Random.Xoshiro(seed)
    order = Random.randperm(rng, n)
    φ0 = 2π * rand(rng)
    golden = π * (3 - sqrt(5))
    out = Vector{Int}(undef, n)
    for r in 1:n
        k = min(searchsortedfirst(cum, (r - rand(rng)) / n * cum[end]), length(tris))
        a, b, c = tris[k]
        su, v = sqrt(rand(rng)), rand(rng)
        x = (1 - su) * a + su * (1 - v) * b + su * v * c
        q = order[r]
        z = sqrt(1 - (q - 0.5) / n)
        ρ = sqrt(max(1 - z^2, 0.0))
        e1, e2 = _ortho_basis(nrm[k])
        w = z * nrm[k] + ρ * cos(φ0 + q * golden) * e1 + ρ * sin(φ0 + q * golden) * e2
        out[r] = first(hit(x + ε * nrm[k], w))
    end
    return out
end

# `_FlowGraph` is a flow network of paired arcs, in which arcs `a` and `_twin(a)` join the
# same two nodes in opposite directions.
struct _FlowGraph
    first::Vector{Int}
    next::Vector{Int}
    to::Vector{Int}
    cap::Vector{Float64}
end
_FlowGraph(n::Int) = _FlowGraph(zeros(Int, n), Int[], Int[], Float64[])
_twin(a::Int) = isodd(a) ? a + 1 : a - 1

function _add_arc!(g::_FlowGraph, u::Int, v::Int, c::Float64, back::Float64)
    push!(g.to, v); push!(g.cap, c); push!(g.next, g.first[u]); g.first[u] = length(g.to)
    push!(g.to, u); push!(g.cap, back); push!(g.next, g.first[v]); g.first[v] = length(g.to)
    return g
end

# Saturates a maximum flow from `s` to `z` by Dinic's algorithm and stores the residual
# capacities in `g`. Capacities below `tol` count as zero.
function _max_flow!(g::_FlowGraph, s::Int, z::Int, tol::Float64)
    level = zeros(Int, length(g.first))
    it = zeros(Int, length(g.first))
    queue = Int[]
    while true
        fill!(level, 0)
        level[s] = 1
        empty!(queue)
        push!(queue, s)
        head = 1
        while head <= length(queue)
            u = queue[head]
            head += 1
            a = g.first[u]
            while a != 0
                v = g.to[a]
                if level[v] == 0 && g.cap[a] > tol
                    level[v] = level[u] + 1
                    push!(queue, v)
                end
                a = g.next[a]
            end
        end
        level[z] == 0 && return g
        copyto!(it, g.first)
        while _augment!(g, s, z, Inf, level, it, tol) > tol
        end
    end
end

# Pushes flow along one path of increasing level from `u` to `z` and returns the amount.
function _augment!(g::_FlowGraph, u::Int, z::Int, f::Float64, level::Vector{Int}, it::Vector{Int}, tol::Float64)
    u == z && return f
    while it[u] != 0
        a = it[u]
        v = g.to[a]
        if g.cap[a] > tol && level[v] == level[u] + 1
            d = _augment!(g, v, z, min(f, g.cap[a]), level, it, tol)
            if d > tol
                g.cap[a] -= d
                g.cap[_twin(a)] += d
                return d
            end
        end
        it[u] = g.next[a]
    end
    return 0.0
end

# Returns the mask of nodes that arcs with residual capacity reach from `s`.
function _reachable(g::_FlowGraph, s::Int, tol::Float64)
    seen = falses(length(g.first))
    seen[s] = true
    stack = [s]
    while !isempty(stack)
        u = pop!(stack)
        a = g.first[u]
        while a != 0
            v = g.to[a]
            if !seen[v] && g.cap[a] > tol
                seen[v] = true
                push!(stack, v)
            end
            a = g.next[a]
        end
    end
    return seen
end

_tri_area(m::Mesh, k) = (tr = m.triangles[k]; norm(_tri_cross(m.vertices[tr[1]], m.vertices[tr[2]], m.vertices[tr[3]])) / 2)

# Returns the open edges of one-sided surfaces and apertures in `t`. An open edge is used
# by one triangle, with vertices keyed by position, and is not a T-junction edge
# (`_joined_edges`). The edges are sorted by triangle.
function _rim_edges(t::Target)
    tol = 1e-9 * max(t.scale, 1.0)
    key(v) = (round(Int, v[1] / tol), round(Int, v[2] / tol), round(Int, v[3] / tol))
    rim(k) = (c = t.components[t.tri_comp[k]]; c.kind === :aperture || (c.kind === :surface && !c.two_sided))
    K = NTuple{3,Int}
    count = Dict{NTuple{2,K},Int}()
    at = Dict{K,Vec3}()
    owner = Dict{NTuple{2,K},Tuple{Int,Int}}()
    for k in eachindex(t.tri_comp)
        rim(k) || continue
        x = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
        c = map(key, x)
        for j in 1:3
            a, b = c[j], c[mod1(j + 1, 3)]
            get!(at, a, x[j])
            a == b && continue
            kk = a < b ? (a, b) : (b, a)
            n = get(count, kk, 0) + 1
            count[kk] = n
            n == 1 && (owner[kk] = (k, j))
        end
    end
    joined = _joined_edges(count, at, key)
    found = [owner[kk] for (kk, n) in count if n == 1 && !(kk in joined)]
    sort!(found)
    extent = Dict{Int32,Float64}()
    return map(found) do (k, j)
        x = (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])
        a, b, c = x[j], x[mod1(j + 1, 3)], x[mod1(j + 2, 3)]
        n = t.tri_normal[k]
        u = normalize(cross(b - a, n))
        dot(u, (a + b) / 2 - c) < 0 && (u = -u)
        e = max(t.tri_front[k], t.tri_back[k])
        _RimEdge(a, b, key(a), key(b), k, t.components[t.tri_comp[k]].part, u, n,
                 e == 0 ? norm(b - a) : get!(() -> _element_size(t, e), extent, e))
    end
end

# Returns the size of element `e`, which is √2 times the largest distance from its
# centroid to a vertex. For a square element, the size equals the side length.
function _element_size(t::Target, e::Integer)
    c = t.elem_centroid[e]
    return sqrt(2) * maximum(norm(v - c) for k in t.elem_tris[e]
                             for v in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k]))
end

# Returns a hierarchy over every triangle in `t` and `extra`, identified by part index,
# and the dictionary from part name to part index.
function _part_bvh(t::Target, extra::Vector{Component})
    ids = Dict{Symbol,Int32}()
    id(p) = get!(ids, p, Int32(length(ids) + 1))
    v0, e1, e2 = copy(t.tri_v0), copy(t.tri_e1), copy(t.tri_e2)
    pid = Int32[id(t.components[c].part) for c in t.tri_comp]
    for c in extra
        V = c.mesh.vertices
        for (a, b, d) in c.mesh.triangles
            push!(v0, V[a]); push!(e1, V[b] - V[a]); push!(e2, V[d] - V[a])
            push!(pid, id(c.part))
        end
    end
    return _sah_bvh(BVH(v0, e1, e2, pid)), ids
end

# Returns whether a triangle in `b` with an identifier other than `skip` lies within `r`
# of `p`. With a unit vector `n`, only triangles within 60° of parallel to the plane
# normal to `n` count.
function _near_other(b::BVH, p::Vec3, r::Float64, skip::Int32, n::Union{Nothing,Vec3} = nothing)
    isempty(b.nodes) && return false
    r2 = r^2
    stack = Int32[1]
    @inbounds while !isempty(stack)
        node = b.nodes[pop!(stack)]
        _box_distance2(node, p) <= r2 || continue
        if node.b < 0
            for k in node.a:(node.a - node.b - 1)
                it = b.items[k]
                b.ids[it] == skip && continue
                if n !== nothing
                    c = cross(b.e1[it], b.e2[it])
                    abs(dot(c, n)) >= 0.5 * norm(c) || continue
                end
                sum(abs2, p - _closest_on_triangle(p, _corners(b, it)...)) <= r2 && return true
            end
        else
            push!(stack, node.a, node.b)
        end
    end
    return false
end

# Returns whether rim edge `e` is a contact with another part (see `fit_apertures`). The
# contact reach ρ is a quarter of the rim element size, as in the `enclosure` contact test.
function _contact_edge(b::BVH, skip::Int32, e::_RimEdge)
    L = norm(e.b - e.a)
    m = (e.a + e.b) / 2
    ρ = e.size / 4
    s = 1e-2 * L
    _near_other(b, m + s * e.normal, s / 2, skip) && return true
    any_hit(b, m, e.away, ρ, id -> id == skip) && return true
    return _near_other(b, m + 2ρ * e.away, ρ, skip, e.normal)
end

# Returns the nearest intersection of the ray `o + t d` (0 < t < tmax) with a triangle in
# `b` that has an identifier other than `skip`, and the triangle's slot (0 on a miss).
function _closest_cap(b::BVH, o::Vec3, d::Vec3, tmax::Float64, skip::Integer)
    isempty(b.nodes) && return (Inf, 0)
    inv = _safe_inv(d)
    best, slot = tmax, 0
    stack = Int32[1]
    @inbounds while !isempty(stack)
        node = b.nodes[pop!(stack)]
        _slab(node, o, inv, best) || continue
        if node.b < 0
            for k in node.a:(node.a - node.b - 1)
                it = b.items[k]
                b.ids[it] == skip && continue
                s = _intersect(o, d, b.v0[it], b.e1[it], b.e2[it], best)
                s < best && ((best, slot) = (s, Int(it)))
            end
        else
            push!(stack, node.a, node.b)
        end
    end
    return best, slot
end

# Returns a hierarchy over the triangles of the meshes `ms`, identified by mesh index.
function _mesh_bvh(ms)
    v0, e1, e2, ids = Vec3[], Vec3[], Vec3[], Int32[]
    for (i, m) in enumerate(ms), (a, b, c) in m.triangles
        V = m.vertices
        push!(v0, V[a]); push!(e1, V[b] - V[a]); push!(e2, V[c] - V[a]); push!(ids, i)
    end
    return BVH(v0, e1, e2, ids)
end

# Returns the closed loops of `edges`, as their vertex positions and edge indices. A walk
# continues at a branch point along the straightest unused edge. Chains that do not close
# are joined end to end where their ends lie within two end-edge lengths, and a chain
# without such a partner is dropped with a warning.
function _trace_loops(edges::Vector{_RimEdge})
    adj = Dict{NTuple{3,Int},Vector{Int}}()
    for (i, e) in enumerate(edges)
        push!(get!(adj, e.ka, Int[]), i)
        push!(get!(adj, e.kb, Int[]), i)
    end
    used = falses(length(edges))
    # Extends the walk from its last vertex. Returns whether it reached its first vertex.
    function extend!(ks, ps, es)
        while true
            v = ks[end]
            dir = normalize(ps[end] - ps[end-1])
            best, bd = 0, -Inf
            for i in adj[v]
                used[i] && continue
                e = edges[i]
                w = e.ka == v ? e.b : e.a
                s = dot(normalize(w - ps[end]), dir)
                s > bd && ((best, bd) = (i, s))
            end
            best == 0 && return false
            used[best] = true
            push!(es, best)
            e = edges[best]
            nk, np = e.ka == v ? (e.kb, e.b) : (e.ka, e.a)
            nk == ks[1] && return true
            push!(ks, nk)
            push!(ps, np)
        end
    end
    loops = Tuple{Vector{Vec3},Vector{Int}}[]
    chains = Tuple{Vector{Vec3},Vector{Int}}[]
    for i0 in eachindex(edges)
        used[i0] && continue
        used[i0] = true
        e = edges[i0]
        ks, ps, es = [e.ka, e.kb], [e.a, e.b], [i0]
        if extend!(ks, ps, es)
            append!(loops, _split_pinches(ks, ps, es))
            continue
        end
        reverse!(ks); reverse!(ps); reverse!(es)
        extend!(ks, ps, es) ? append!(loops, _split_pinches(ks, ps, es)) : push!(chains, (ps, es))
    end
    # The chains are joined end to end.
    endlen(ps, last) = last ? norm(ps[end] - ps[end-1]) : norm(ps[2] - ps[1])
    nopen, length_open = 0, 0.0
    while !isempty(chains)
        ps, es = popfirst!(chains)
        tol = 2 * endlen(ps, true)
        if norm(ps[end] - ps[1]) <= max(tol, 2 * endlen(ps, false))
            push!(loops, (ps, es))
            continue
        end
        best, bd, atend = 0, Inf, false
        for (j, (qs, _)) in enumerate(chains)
            for (x, isend) in ((qs[1], false), (qs[end], true))
                d = norm(x - ps[end])
                d <= max(tol, 2 * endlen(qs, isend)) && d < bd && ((best, bd, atend) = (j, d, isend))
            end
        end
        if best == 0
            nopen += 1
            length_open += sum(norm(ps[i+1] - ps[i]) for i in 1:length(ps)-1)
            continue
        end
        qs, fs = chains[best]
        deleteat!(chains, best)
        pushfirst!(chains, (vcat(ps, atend ? reverse(qs) : qs), vcat(es, fs)))
    end
    nopen > 0 && @warn @sprintf("fit_apertures: %d rim chains (%.3g mm in total) do not close and receive no aperture",
                                nopen, length_open)
    return loops
end

# Returns the closed loop with vertex keys `ks`, positions `ps`, and edges `es` (edge i
# joins vertex i to the next) split into simple loops at the vertices that it passes
# twice. Two loops that touch at a vertex, as rims do where the selection cut a fillet
# along element edges, cannot be triangulated as one polygon.
function _split_pinches(ks, ps, es)
    out = Tuple{Vector{Vec3},Vector{Int}}[]
    stack = Int[]                      # vertex indices along the remaining loop
    at = Dict{eltype(ks),Int}()        # the stack position of each key
    for i in eachindex(ks)
        j = get(at, ks[i], 0)
        if j > 0
            sub = stack[j:end]
            push!(out, (ps[sub], es[sub]))
            foreach(v -> delete!(at, ks[v]), sub)
            resize!(stack, j - 1)
        end
        push!(stack, i)
        at[ks[i]] = length(stack)
    end
    push!(out, (ps[stack], es[stack]))
    return out
end

# Returns the loop of vertices `p` along the rim edges `es` and its geometry. The geometry
# consists of the arc-length center, Newell normal, diameter about the center, largest
# chord sag, median rim element size, and fitted circle (`nothing` when the vertices lie
# on no circle). The sag of each edge is estimated as length × turning angle / 8.
function _rim_loop(edges::Vector{_RimEdge}, p::Vector{Vec3}, es::Vector{Int})
    n = length(p)
    L = [norm(p[mod1(i + 1, n)] - p[i]) for i in 1:n]
    total = sum(L)
    c = sum(L[i] * (p[i] + p[mod1(i + 1, n)]) / 2 for i in 1:n) / total
    nv = sum(cross(p[i] - c, p[mod1(i + 1, n)] - c) for i in 1:n)
    nrm = norm(nv) > 0 ? nv / norm(nv) : Vec3(0, 0, 1)
    turn(i) = (u = p[i] - p[mod1(i - 1, n)]; w = p[mod1(i + 1, n)] - p[i];
               acos(clamp(dot(u, w) / (norm(u) * norm(w) + eps()), -1.0, 1.0)))
    θ = [turn(i) for i in 1:n]
    sag = maximum(L[i] * (θ[i] + θ[mod1(i + 1, n)]) / 16 for i in 1:n)
    D = 2 * maximum(norm(q - c) for q in p)
    sizes = sort!([edges[i].size for i in es])
    return _RimLoop(p, es, c, nrm, D, sag, sizes[(length(sizes) + 1) ÷ 2], n >= 6 ? _fit_circle(p, c, nrm) : nothing)
end

# Returns whether loop `l` is the outer edge of a flat face, such as the end face of a
# wall. More than half of the loop length then belongs to triangles that lie in the loop
# plane, within 30°, on the side of the loop center. A cap across such a loop would
# coincide with the face, so the loop receives no cap. The area test in `_fit_apertures`
# misses this case when the face is narrow, because the face then covers a small part of
# the cap.
function _bounds_face(l::_RimLoop, edges::Vector{_RimEdge})
    inside = total = 0.0
    for k in l.edges
        e = edges[k]
        L = norm(e.b - e.a)
        total += L
        abs(dot(e.normal, l.normal)) > cosd(30) || continue
        dot(e.away, (e.a + e.b) / 2 - l.center) > 0 && (inside += L)
    end
    return inside > total / 2
end

# Returns the circle `(; center, normal, radius)` through the points `p`, fitted in the
# plane through `c` normal to `n` (an algebraic fit), when every point lies within
# 2 max(1e-4, 1e-3 r) of it, and `nothing` otherwise.
function _fit_circle(p::Vector{Vec3}, c::Vec3, n::Vec3)
    e1, e2 = _ortho_basis(n)
    x = [dot(q - c, e1) for q in p]
    y = [dot(q - c, e2) for q in p]
    s = [2x 2y ones(length(p))] \ (x .^ 2 .+ y .^ 2)
    r = sqrt(max(s[3] + s[1]^2 + s[2]^2, 0.0))
    r > 0 || return nothing
    o = c + s[1] * e1 + s[2] * e2
    tol = 2 * max(1e-4, 1e-3 * r)
    for q in p
        d = q - o
        h = dot(d, n)
        hypot(norm(d - h * n) - r, h) <= tol || return nothing
    end
    # Vertices that remeshing adds on the CAD chords lie inside the circle, and the CAD
    # vertices lie on it. The least-squares center leans toward the added vertices, so
    # the circle is the smallest one that encloses every vertex.
    (cx, cy), R = _enclosing_circle([SVector(a, b) for (a, b) in zip(x, y)])
    return (; center = c + cx * e1 + cy * e2, normal = n, radius = R)
end

# Returns the center and radius of the smallest circle that encloses the plane points
# `q`, by Welzl's incremental construction in a fixed shuffled order.
function _enclosing_circle(q::Vector{SVector{2,Float64}})
    q = Random.shuffle(Random.Xoshiro(1), q)
    tol = 1e-12 * maximum(norm, q)
    out(p, c, r) = norm(p - c) > r + tol
    function around(a, b, c)
        ab, ac = b - a, c - a
        d = 2 * _cross2(ab, ac)
        d == 0 && return (a + b) / 2, norm(b - a) / 2       # collinear
        u = SVector(ac[2] * sum(abs2, ab) - ab[2] * sum(abs2, ac), ab[1] * sum(abs2, ac) - ac[1] * sum(abs2, ab)) / d
        return a + u, norm(u)
    end
    c, r = q[1], 0.0
    for i in 2:length(q)
        out(q[i], c, r) || continue
        c, r = q[i], 0.0
        for j in 1:i-1
            out(q[j], c, r) || continue
            c, r = (q[i] + q[j]) / 2, norm(q[i] - q[j]) / 2
            for k in 1:j-1
                out(q[k], c, r) && ((c, r) = around(q[i], q[j], q[k]))
            end
        end
    end
    return c, r
end

# Returns the distance between the bounding boxes of two point sets (0 where they overlap).
function _box_gap(p, q)
    lo1, hi1 = reduce((a, b) -> min.(a, b), p), reduce((a, b) -> max.(a, b), p)
    lo2, hi2 = reduce((a, b) -> min.(a, b), q), reduce((a, b) -> max.(a, b), q)
    return norm(max.(lo2 - hi1, 0.0, lo1 - hi2))
end

# Returns the largest distance from a vertex of loop `p` to the closed polyline `q`.
function _one_sided(p::Vector{Vec3}, q::Vector{Vec3})
    n = length(q)
    return maximum(p) do x
        minimum(norm(x - _closest_on_segment(x, q[j], q[mod1(j + 1, n)])) for j in 1:n)
    end
end

# Returns the opening kind for two paired loops and the curved surface for their band.
# The kind is `:coincident` for a contact and `:band` otherwise. The surface is a
# cylinder, cone, or `nothing`.
function _pair_kind(A::_RimLoop, B::_RimLoop)
    if A.circle !== nothing && B.circle !== nothing
        c1, n1, r1 = A.circle.center, A.circle.normal, A.circle.radius
        c2, n2, r2 = B.circle.center, B.circle.normal, B.circle.radius
        tol = 2 * max(1e-4, 1e-3 * max(r1, r2))
        d = c2 - c1
        along = dot(d, n1)
        if norm(cross(n1, n2)) * max(r1, r2) <= tol && norm(d - along * n1) <= tol
            abs(along) <= tol && abs(r1 - r2) <= tol && return :coincident, nothing
            abs(along) <= tol && return :band, nothing
            abs(r1 - r2) <= tol && return :band, CylinderSurface(c1, n1, (r1 + r2) / 2)
            k = (r2 - r1) / along
            return :band, ConeSurface(c1 - (r1 / k) * n1, sign(k) * n1, atand(abs(k)))
        end
        return :band, nothing
    end
    H = max(_one_sided(A.p, B.p), _one_sided(B.p, A.p))
    return H <= 2 * (A.sag + B.sag) ? (:coincident, nothing) : (:band, nothing)
end

# Returns a disk of polar elements that closes the circular loop `l`, with the loop
# vertices as the outer ring and equal-area rings inside it, about `h` apart along the
# radius. Each inner ring has the angles of alternate vertices of the ring outside it
# while its arcs are shorter than h/2, keeping at least three. An element spans the
# angles between two neighboring vertices of its inner ring.
function _disk_cap(l::_RimLoop, h::Float64)
    c, n, r = l.circle.center, l.circle.normal, l.circle.radius
    m = length(l.p)
    dirs = [(d = l.p[i] - c; d -= dot(d, n) * n; d / norm(d)) for i in 1:m]
    nr = max(1, round(Int, r / h))
    ρ = [r * sqrt(k / nr) for k in 1:nr]
    sets = Vector{Vector{Int}}(undef, nr)
    sets[nr] = collect(1:m)
    for k in nr-1:-1:1
        S = sets[k+1]
        while length(S) >= 6 && 2π * ρ[k] / length(S) < h / 2
            S = S[1:2:end]
        end
        sets[k] = S
    end
    V = Vec3[c]
    at = Dict{Tuple{Int,Int},Int}()
    for k in 1:nr, i in sets[k]
        push!(V, k == nr ? l.p[i] : c + ρ[k] * dirs[i])
        at[(k, i)] = length(V)
    end
    tris = NTuple{3,Int}[]
    patches = UnitRange{Int}[]
    # Ring 0 is the center. Each element spans two neighboring angles a and b of ring k - 1
    # and every vertex of ring k between them.
    for k in 1:nr
        S = sets[max(k - 1, 1)]
        for (s, a) in enumerate(S)
            b = S[mod1(s + 1, length(S))]
            span = b > a ? (a:b) : [a:m; 1:b]
            outer = [at[(k, i)] for i in span if haskey(at, (k, i))]
            poly = k == 1 ? [1; outer] : [at[(k - 1, a)]; outer; at[(k - 1, b)]]
            t0 = length(tris) + 1
            foreach(q -> push!(tris, (poly[1], poly[q], poly[q+1])), 2:length(poly)-1)
            push!(patches, t0:length(tris))
        end
    end
    return Mesh(V, tris, patches)
end

# Returns a cap that spans the loop `l`, remeshed into elements of about `h`. The cap is
# triangulated by ear clipping in the loop plane, or as a fan from the loop center when
# ear clipping fails. A fan with a triangle that faces against the loop normal would
# overlap itself, and the cap is then empty.
function _polygon_cap(l::_RimLoop, h::Float64)
    m = length(l.p)
    tris = _earclip(l.p, collect(1:m), l.normal)
    V = copy(l.p)
    if tris === nothing
        push!(V, l.center)
        tris = [(m + 1, i, mod1(i + 1, m)) for i in 1:m]
        all(tr -> dot(_tri_cross(V[tr[1]], V[tr[2]], V[tr[3]]), l.normal) > 0, tris) ||
            return Mesh(Vec3[], NTuple{3,Int}[], UnitRange{Int}[])
    end
    return remesh_mesh(Mesh(V, tris, [k:k for k in eachindex(tris)]); size = h)
end

# Returns one row of triangles between the loops `A` and `B`, joined in the order of
# their arc-length fractions. `B` is first turned to run in the direction of `A` and to
# start at the vertex nearest the first vertex of `A`.
function _band(A::_RimLoop, B::_RimLoop)
    P = A.p
    na = length(P)
    nearest(x, Q) = argmin(j -> norm(Q[j] - x), eachindex(Q))
    Q = copy(B.p)
    nb = length(Q)
    # B runs in the direction of A when its vertex nearest the point a quarter of the way
    # along A follows its vertex nearest the start of A.
    j0, j1 = nearest(P[1], Q), nearest(P[max(2, na ÷ 4)], Q)
    mod(j1 - j0, nb) > nb ÷ 2 && reverse!(Q)
    Q = circshift(Q, 1 - nearest(P[1], Q))
    frac(X) = (L = [norm(X[mod1(i + 1, length(X))] - X[i]) for i in eachindex(X)];
               [0.0; cumsum(L)[1:end-1]] ./ sum(L))
    sa, sb = frac(P), frac(Q)
    V = [P; Q]
    ia(i) = mod1(i, na)
    ib(j) = na + mod1(j, nb)
    tris = NTuple{3,Int}[]
    i = j = 1
    while i <= na || j <= nb
        nexta = i < na ? sa[i+1] : 1.0
        nextb = j < nb ? sb[j+1] : 1.0
        if j > nb || (i <= na && nexta <= nextb)
            push!(tris, (ia(i), ia(i + 1), ib(j)))
            i += 1
        else
            push!(tris, (ia(i), ib(j + 1), ib(j)))
            j += 1
        end
    end
    return Mesh(V, tris, [k:k for k in eachindex(tris)])
end
