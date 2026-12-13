# Ray casting through the bounding-volume hierarchies (median split and surface-area
# heuristic) is checked against brute force over every triangle. The brute force uses an
# intersection written out in this file (plane, then barycentric coordinates) instead of the
# Möller–Trumbore routine of the package.

# The ray parameter where o + t d meets the triangle (v0, e1, e2), or Inf.
function _brute_t(o, d, v0, e1, e2)
    n = cross(e1, e2)
    dn = dot(n, d)
    dn == 0 && return Inf
    t = dot(n, v0 - o) / dn
    t > 0 || return Inf
    p = o + t * d - v0
    # barycentric coordinates of p in the basis (e1, e2)
    g = [dot(e1, e1) dot(e1, e2); dot(e1, e2) dot(e2, e2)]
    u, v = g \ [dot(p, e1), dot(p, e2)]
    return u >= 0 && v >= 0 && u + v <= 1 ? t : Inf
end

function _brute_closest(o, d, v0, e1, e2, ids; skip = nothing)
    best, id = Inf, Int32(0)
    for k in eachindex(v0)
        skip !== nothing && skip(ids[k]) && continue
        t = _brute_t(o, d, v0[k], e1[k], e2[k])
        t < best && (best = t; id = ids[k])
    end
    return best, id
end

@testset "BVH ray casting against brute force" begin
    # a soup of 300 random triangles in a 4 mm box, and 400 random rays through it
    rng = Xoshiro(11)
    n = 300
    v0 = [Vec3(4 .* rand(rng, 3) .- 2...) for _ in 1:n]
    e1 = [Vec3(0.6 .* randn(rng, 3)...) for _ in 1:n]
    e2 = [Vec3(0.6 .* randn(rng, 3)...) for _ in 1:n]
    ids = Int32.(1000 .+ (1:n))
    median = Briareus.BVH(v0, e1, e2, ids)
    sah = Briareus._sah_bvh(median)
    # from outside the box toward points inside it
    origins = [Vec3(3 .* randn(rng, 3)...) for _ in 1:400]
    rays = [(o, normalize(Vec3(3 .* rand(rng, 3) .- 1.5...) - o)) for o in origins]
    ref = [_brute_closest(o, d, v0, e1, e2, ids) for (o, d) in rays]
    @test count(r -> r[2] != 0, ref) > 200                 # most rays hit something
    same((t, id), (tr, idr)) = id == idr && (id == 0 ? t == Inf : isapprox(t, tr; rtol = 1e-9))
    for b in (median, sah)
        hits = [closest_hit(b, o, d) for (o, d) in rays]
        @test all(same.(hits, ref))
        @test [any_hit(b, o, d) for (o, d) in rays] == [r[2] != 0 for r in ref]
        # tmax just short of and just past the nearest hit
        hit = findall(r -> r[2] != 0, ref)
        @test !any(any_hit(b, rays[i]..., ref[i][1] * (1 - 1e-6)) for i in hit)
        @test all(any_hit(b, rays[i]..., ref[i][1] * (1 + 1e-6)) for i in hit)
        @test all(closest_hit(b, rays[i]..., ref[i][1] * (1 - 1e-6))[2] == 0 for i in hit)
        # With the nearest triangle skipped, any_hit reports on the others.
        @test all(any_hit(b, rays[i]..., Inf, id -> id == ref[i][2]) ==
                  (_brute_closest(rays[i]..., v0, e1, e2, ids; skip = id -> id == ref[i][2])[2] != 0) for i in hit)
        # t is in units of |dir|
        i = hit[1]
        @test closest_hit(b, rays[i][1], 2 * rays[i][2])[1] ≈ ref[i][1] / 2 rtol = 1e-12
    end
    # an empty hierarchy hits nothing
    e = Briareus.BVH(Vec3[], Vec3[], Vec3[], Int32[])
    @test closest_hit(e, Vec3(0, 0, 0), Vec3(0, 0, 1)) == (Inf, 0) && !any_hit(e, Vec3(0, 0, 0), Vec3(0, 0, 1))
    @test isempty(Briareus._sah_bvh(e).nodes)
    # an axis-aligned ray (zero direction components) through a known triangle
    tri = Briareus.BVH([Vec3(-1, -1, 0)], [Vec3(2, 0, 0)], [Vec3(0, 2, 0)], Int32[7])
    @test closest_hit(tri, Vec3(-0.5, -0.5, 3), Vec3(0, 0, -1)) == (3.0, 7)
    @test closest_hit(tri, Vec3(0.5, 0.5, 3), Vec3(0, 0, -1)) == (Inf, 0)   # outside the hypotenuse
end

@testset "ray casting on a target" begin
    t = hohlraum(nz = 8, nphi = 12, capsule_ntheta = 6, capsule_nphi = 8)
    rng = MersenneTwister(1)
    ops = findall(t.tri_opaque)
    rays = [(Vec3(randn(rng, 3)...) .* 2, normalize(Vec3(randn(rng, 3)...))) for _ in 1:300]
    # the target's hierarchy holds the opaque triangles, identified by triangle index
    ref = [_brute_closest(o, d, t.tri_v0[ops], t.tri_e1[ops], t.tri_e2[ops], Int32.(ops)) for (o, d) in rays]
    hits = [closest_hit(t.bvh, o, d) for (o, d) in rays]
    @test all(h[1] == r[1] == Inf || isapprox(h[1], r[1]; rtol = 1e-9) for (h, r) in zip(hits, ref))
    @test [any_hit(t.bvh, o, d) for (o, d) in rays] == [r[2] != 0 for r in ref]
    # packets (the deposition operator's visibility rays): the same answers as any_hit,
    # for coherent bundles off a facet and for scattered origins and directions
    agree = true
    cache = zeros(Int32, 16)
    for trial in 1:200
        k = rand(rng, ops)
        side = rand(rng, (-1, 1)) * t.tri_normal[k]
        k0 = normalize(Vec3(randn(rng, 3)...))
        dot(k0, side) > 0 || (k0 = -k0)
        ds = trial % 4 == 0 ? [normalize(Vec3(randn(rng, 3)...)) for _ in 1:16] :
             [normalize(k0 + 0.06 * Vec3(randn(rng, 3)...)) for _ in 1:13]
        os = trial % 4 == 0 ? [Vec3(randn(rng, 3)...) .* 2 for _ in 1:7] :
             [t.tri_v0[k] + u * t.tri_e1[k] + v * t.tri_e2[k] + 1e-6 * side
              for (u, v) in ((rand(rng), rand(rng)) for _ in 1:16) if u + v <= 1]
        m0 = [rand(rng, UInt16) & UInt16((1 << length(ds)) - 1) for _ in os]
        m = Briareus._unblocked!(copy(m0), t.bvh, os, ds, Briareus._safe_inv.(ds), cache)
        for i in eachindex(os), j in eachindex(ds)
            (m0[i] >> (j - 1)) & 1 == 1 || continue
            agree &= ((m[i] >> (j - 1)) & 1 == 1) == !any_hit(t.bvh, os[i], ds[j])
        end
        agree &= all(m .& .~m0 .== 0)
    end
    @test agree
end

@testset "BVH depth within the traversal stack" begin
    # Triangles whose sizes and spacings grow geometrically: the surface-area split peels
    # one triangle off at each level, so an unbounded build has a depth near the count.
    # The build switches to the median split below `_SAH_MAX_DEPTH`, the depth stays
    # within the 64-entry stack of the traversals, and the hits match brute force.
    n = 400
    v0 = [Vec3(1.5^k, 0.0, 0.0) for k in 1:n]
    e1 = [Vec3(0.0, 0.1 * 1.5^k, 0.0) for k in 1:n]
    e2 = [Vec3(0.0, 0.0, 0.1 * 1.5^k) for k in 1:n]
    ids = Int32.(1:n)
    b = Briareus._sah_bvh(Briareus.BVH(v0, e1, e2, ids))
    @test Briareus._SAH_MAX_DEPTH < Briareus._bvh_depth(b) <= 63
    rays = [(Vec3(0.0, 0.02 * 1.5^k, 0.02 * 1.5^k), Vec3(1.0, 0.0, 0.0)) for k in 1:n]
    @test all(r -> closest_hit(b, r[1], r[2])[2] == _brute_closest(r[1], r[2], v0, e1, e2, ids)[2], rays)
    @test all(r -> any_hit(b, r[1], r[2]), rays)
end

# The distance queries are checked against references written out in this file. The
# point–triangle distance projects the point on the triangle's plane and solves for its
# barycentric coordinates, and otherwise uses the nearest edge. The triangle–triangle
# reference samples both triangles on a barycentric grid, so it bounds the exact distance
# from above and converges to it as the grid is refined.

function _point_segment(p, a, b)
    ab = b - a
    s = dot(ab, ab) > 0 ? clamp(dot(p - a, ab) / dot(ab, ab), 0, 1) : 0.0
    return norm(p - (a + s * ab))
end

function _point_triangle(p, a, b, c)
    e1, e2 = b - a, c - a
    n = cross(e1, e2)
    edges = min(_point_segment(p, a, b), _point_segment(p, b, c), _point_segment(p, c, a))
    norm(n) > 1e-12 * norm(e1) * norm(e2) || return edges
    q = p - dot(p - a, n) / dot(n, n) * n - a
    g = [dot(e1, e1) dot(e1, e2); dot(e1, e2) dot(e2, e2)]
    u, v = g \ [dot(q, e1), dot(q, e2)]
    return u >= 0 && v >= 0 && u + v <= 1 ? abs(dot(p - a, n)) / norm(n) : edges
end

_grid(a, b, c, N) = [a + (i / N) * (b - a) + (j / N) * (c - a) for i in 0:N for j in 0:(N - i)]

# Return the sampled reference distance between triangles P and Q, and its greatest excess
# over the exact distance: the longest grid-cell edge.
function _sampled_distance(P, Q; N = 60)
    d = min(minimum(x -> _point_triangle(x, Q...), _grid(P..., N)),
            minimum(y -> _point_triangle(y, P...), _grid(Q..., N)))
    edge(T) = max(norm(T[2] - T[1]), norm(T[3] - T[2]), norm(T[1] - T[3]))
    return d, max(edge(P), edge(Q)) / N
end

_soup(tris) = Briareus.BVH([t[1] for t in tris], [t[2] - t[1] for t in tris], [t[3] - t[1] for t in tris],
                           Int32.(eachindex(tris)))

@testset "triangle distance against sampled triangles" begin
    rng = Xoshiro(5)
    rv(s = 1.0) = Vec3(s .* randn(rng, 3)...)
    pairs = Tuple{NTuple{3,Vec3},NTuple{3,Vec3}}[]
    for k in 1:120
        P = (rv(), rv(), rv())
        Q = (rv(), rv(), rv()) .+ Ref(rv(k % 3 == 0 ? 0.5 : 2.0))
        # every tenth pair has a triangle of zero area, with three collinear corners
        k % 10 == 0 && (P = (P[1], P[2], P[1] + 0.4 * (P[2] - P[1])))
        push!(pairs, (P, Q))
    end
    res = [Briareus.triangle_distance(P..., Q...) for (P, Q) in pairs]
    ref = [_sampled_distance(P, Q) for (P, Q) in pairs]
    @test count(r -> r[1] == 0, res) > 5 && count(r -> r[1] > 0, res) > 60   # both cases are present
    # The exact distance is a lower bound of the sampled one and within one grid cell of it.
    @test all(r[1] <= s[1] + 1e-12 && s[1] - r[1] <= s[2] + 1e-12 for (r, s) in zip(res, ref))
    # The nearest points lie on their triangles at the returned distance.
    @test all(abs(norm(r[2] - r[3]) - r[1]) <= 1e-12 * (1 + r[1]) for r in res)
    @test all(_point_triangle(r[2], P...) <= 1e-12 && _point_triangle(r[3], Q...) <= 1e-12
              for (r, (P, Q)) in zip(res, pairs))

    tri(a, b, c) = (Vec3(a...), Vec3(b...), Vec3(c...))
    P = tri((0, 0, 0), (1, 0, 0), (0, 1, 0))
    # coplanar triangles with parallel nearest edges on the lines x + y = 1 and x + y = 2
    @test Briareus.triangle_distance(P..., tri((2, 0, 0), (0, 2, 0), (2, 2, 0))...)[1] ≈ 1 / sqrt(2) rtol = 1e-14
    # parallel planes, one triangle above the other
    Q = P .+ Ref(Vec3(0.1, 0.1, 0.5))
    @test Briareus.triangle_distance(P..., Q...)[1] ≈ 0.5 rtol = 1e-14
    # a vertex nearest to an edge's interior: the edge z = 0 of a triangle in the plane y = 0
    d, x, y = Briareus.triangle_distance(tri((0, 0, 0), (2, 0, 0), (1, 0, -1))..., tri((1, 0.3, 0.4), (1, 3, 5), (1.5, 4, 5))...)
    @test isapprox(d, 0.5; rtol = 1e-14) && norm(x - Vec3(1, 0, 0)) < 1e-14 && y == Vec3(1, 0.3, 0.4)
    # touching at a shared corner, and an edge through the interior of the other triangle
    @test Briareus.triangle_distance(P..., tri((1, 0, 0), (2, 1, 1), (3, -1, 2))...)[1] == 0
    d, x, y = Briareus.triangle_distance(P..., tri((0.2, 0.2, -1), (0.3, 0.2, 1), (5, 5, 5))...)
    @test d == 0 && x == y && abs(x[3]) < 1e-15 && _point_triangle(x, P...) < 1e-15
    # coplanar triangles that overlap without a corner of one inside the other
    @test Briareus.triangle_distance(P..., tri((0.4, -0.2, 0), (0.4, 0.8, 0), (-0.6, 0.3, 0))...)[1] == 0
end

@testset "nearest points and mesh distances against brute force" begin
    rng = Xoshiro(17)
    rv(s = 1.0) = Vec3(s .* randn(rng, 3)...)
    soup(n, c, s) = [(c + rv(), c + rv() + rv(s), c + rv() + rv(s)) for _ in 1:n]
    A = soup(200, Vec3(0, 0, 0), 0.3)
    bvh = _soup(A)
    for b in (bvh, Briareus._sah_bvh(bvh))
        # a point against every triangle
        pts = [rv(3.0) for _ in 1:150]
        got = [Briareus.nearest_point(b, p) for p in pts]
        ref = [minimum(t -> _point_triangle(p, t...), A) for p in pts]
        @test all(isapprox(g.distance, r; rtol = 1e-12, atol = 1e-14) for (g, r) in zip(got, ref))
        @test all(abs(norm(g.point - p) - g.distance) <= 1e-12 && _point_triangle(g.point, A[g.id]...) <= 1e-12
                  for (g, p) in zip(got, pts))
        # a second soup at several offsets, from overlapping to well apart, against every pair
        for shift in (0.0, 1.5, 4.0, 9.0)
            B = soup(150, Vec3(shift, 0.3 * shift, 0), 0.3)
            m = Briareus.mesh_distance(b, _soup(B))
            brute = minimum(Briareus.triangle_distance(s..., t...)[1] for s in A, t in B)
            @test m.distance ≈ brute rtol = 1e-12 atol = 0
            @test Briareus.triangle_distance(A[m.ida]..., B[m.idb]...)[1] == m.distance
            @test abs(norm(m.a - m.b) - m.distance) <= 1e-12 * (1 + m.distance)
        end
    end
    # Two sphere meshes: apart, touching at a shared vertex, and intersecting.
    sph(R, c) = (s = sphere_mesh(R; ntheta = 10, nphi = 16);
                 [(s.vertices[i] + c, s.vertices[j] + c, s.vertices[k] + c) for (i, j, k) in s.triangles])
    S1 = sph(1.0, Vec3(0, 0, 0))
    for (c, R) in ((Vec3(0.3, 0.2, 2.6), 0.5), (Vec3(0, 0, 2.0), 1.0), (Vec3(0.5, 0, 0.9), 0.8))
        S2 = sph(R, c)
        m = Briareus.mesh_distance(_soup(S1), _soup(S2))
        @test m.distance ≈ minimum(Briareus.triangle_distance(s..., t...)[1] for s in S1, t in S2) rtol = 1e-12 atol = 0
    end
    # the spheres of radius 1 centered 2 apart share their pole vertex, and the third pair intersects
    @test Briareus.mesh_distance(_soup(S1), _soup(sph(1.0, Vec3(0, 0, 2.0)))).distance == 0
    @test Briareus.mesh_distance(_soup(S1), _soup(sph(0.8, Vec3(0.5, 0, 0.9)))).distance == 0
    # an empty hierarchy is infinitely far
    e = _soup(NTuple{3,Vec3}[])
    @test Briareus.mesh_distance(e, bvh).distance == Inf && Briareus.nearest_point(e, Vec3(0, 0, 0)).distance == Inf
end
