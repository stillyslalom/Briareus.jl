# The free-space enclosure of a point: a thick-walled hohlraum built as a closed solid,
# with a shield, a recess behind it and a mount outside.

# axis-aligned box faces (one patch each) facing out of the box, or into it when `inward`
function box_faces(lo, hi; inward = false, open_top = false)
    m = Mesh()
    c = (Vec3(lo...) + Vec3(hi...)) / 2
    x, y, z = (lo[1], hi[1]), (lo[2], hi[2]), (lo[3], hi[3])
    quads = [([Vec3(x[s], y[1], z[1]), Vec3(x[s], y[2], z[1]), Vec3(x[s], y[2], z[2]), Vec3(x[s], y[1], z[2])], Vec3(s == 1 ? -1 : 1, 0, 0)) for s in 1:2]
    append!(quads, [([Vec3(x[1], y[s], z[1]), Vec3(x[2], y[s], z[1]), Vec3(x[2], y[s], z[2]), Vec3(x[1], y[s], z[2])], Vec3(0, s == 1 ? -1 : 1, 0)) for s in 1:2])
    for s in (open_top ? (1,) : (1, 2))
        push!(quads, ([Vec3(x[1], y[1], z[s]), Vec3(x[2], y[1], z[s]), Vec3(x[2], y[2], z[s]), Vec3(x[1], y[2], z[s])], Vec3(0, 0, s == 1 ? -1 : 1)))
    end
    for (q, n) in quads
        add_polygon!(m, q; facing = inward ? -n : n)
    end
    return m
end

# Inner radius r, outer R, cavity |z| ≤ zc, end walls zc ≤ |z| ≤ zo with holes of radius a.
function thick_hohlraum(; r = 2.0, R = 2.3, zc = 4.0, zo = 4.3, a = 1.0, nphi = 24, mount = true)
    au = gold()
    cs = [Component(:inner, cylinder_mesh(r, -zc, zc; nz = 12, nphi, inward = true), au),
          Component(:outer, cylinder_mesh(R, -zo, zo; nz = 12, nphi, inward = false), au),
          Component(:cap_in, merge_meshes(annulus_mesh(a, r, zc; nr = 3, nphi, up = false),
                                          annulus_mesh(a, r, -zc; nr = 3, nphi, up = true)), au),
          Component(:cap_out, merge_meshes(annulus_mesh(a, R, zo; nr = 3, nphi, up = true),
                                           annulus_mesh(a, R, -zo; nr = 3, nphi, up = false)), au),
          Component(:rim, merge_meshes(cylinder_mesh(a, zc, zo; nz = 1, nphi, inward = true),
                                       cylinder_mesh(a, -zo, -zc; nz = 1, nphi, inward = true)), au),
          Component(:capsule, sphere_mesh(0.8; ntheta = 8, nphi = 12), ablator()),
          # a two-sided shield below the capsule: the bottom cap is seen only past it
          Component(:shield, disk_mesh(1.4, -2.0; nr = 2, nphi = 12), au; two_sided = true),
          # a 0.2 mm well 0.3 mm deep on the bottom cap, under the shield: its floor is
          # one 0.2 mm patch that sees out only through the well's mouth
          Component(:well, box_faces((1.4, -0.1, -3.99), (1.6, 0.1, -3.69); inward = true, open_top = true), au),
          Component(:well_out, box_faces((1.4, -0.1, -3.99), (1.6, 0.1, -3.69); open_top = true), au)]
    if mount
        # A block on the axis beyond the top hole sees the cavity only from its near face,
        # through the hole, with a view factor ≈ (a/8)² ≈ 0.016 < 0.05.
        m = box_faces((-1.0, -1.0, 12.0), (1.0, 1.0, 14.0))
        near, far = split_mesh(m, c -> c[3] < 12.5)
        push!(cs, Component(:mount_near, near, au), Component(:mount, far, au))
    end
    return Target(cs)
end

@testset "enclosure" begin
    t = thick_hohlraum()
    enc = enclosure(t)                     # from the capsule center
    names(tt) = Set(c.name for c in tt.components)
    @test names(enc.target) == Set([:inner, :cap_in, :rim, :capsule, :shield, :well, :well_out])
    # Every element of the kept components is kept, with both sides of the shield. The
    # one exception is the outer bottom face of the well box, which rests on the cap
    # 10 µm away and is covered.
    whole = [c for c in enc.target.components if c.name !== :well_out]
    at = [component_index(t, c.name) for c in whole]
    @test all(i -> all(enc.kept[t.comp_elems[i]]), at)
    @test all(npatches(c.mesh) == npatches(t.components[i].mesh) for (c, i) in zip(whole, at))
    wo = t.comp_elems[component_index(t, :well_out)]
    @test enc.kept[wo] == [t.elem_normal[e][3] > -0.5 for e in wo]
    @test count(enc.kept) == nelements(enc.target)
    # The cap elements under the box lose its 0.2 mm × 0.2 mm footprint, to the size of a
    # sub-triangle, and every other element is unchanged.
    cut = [i for i in 1:nelements(enc.target) if enc.target.elem_area[i] < (1 - 1e-9) * t.elem_area[enc.index[i]]]
    @test !isempty(cut) && all(i -> enc.target.components[enc.target.elem_comp[i]].name === :cap_in, cut)
    @test sum(t.elem_area[enc.index[i]] - enc.target.elem_area[i] for i in cut) ≈ 0.04 rtol = 0.25
    same = setdiff(1:nelements(enc.target), cut)
    @test enc.target.elem_centroid[same] == t.elem_centroid[enc.index[same]]
    @test enc.target.elem_normal == t.elem_normal[enc.index]
    shield = t.comp_elems[component_index(t, :shield)]
    @test any(e -> t.elem_normal[e][3] < 0, shield) && any(e -> t.elem_normal[e][3] > 0, shield)
    # the point sees out through the top hole only (the shield covers the bottom one):
    # (1 - cos θ)/2 with tan θ = a/zo = 1/4.3, less the mount's 2 × 2 mm face 12 mm away
    Ωmount = 4 * asin(1 / (1 + 12^2))
    @test enc.escape ≈ (1 - cos(atan(1 / 4.3))) / 2 - Ωmount / 4π rtol = 0.03
    @test enc.back == 1.0                  # every ray starts inside the capsule
    # The open area is the two holes (radius 1), computed from the escaping rays of the
    # kept elements.
    @test enc.open_area ≈ 2π rtol = 0.1
    # the mount face sees the cavity through the hole with F ≈ 0.016: its flux,
    # about 0.9 F times the cavity flux, is below the threshold
    near = t.comp_elems[component_index(t, :mount_near)]
    @test 0.005 < only(enc.flux[near]) < 0.05
    @test all(<(0.05), enc.flux[.!enc.kept])
    @test all(>=(0.05), enc.flux[enc.kept])
    # The outer wall receives zero flux. The outer caps receive only what the mount face
    # returns, 0.9 × its flux × its view of them. The cavity flux lies about the reference.
    @test all(iszero, enc.flux[t.comp_elems[component_index(t, :outer)]])
    @test maximum(enc.flux[t.comp_elems[component_index(t, :cap_out)]]) < 0.1 * only(enc.flux[near])
    @test 0.3 < minimum(enc.flux[t.comp_elems[component_index(t, :inner)]])
    @test maximum(enc.flux[t.comp_elems[component_index(t, :inner)]]) < 1.5
    # deterministic, and the same set from a point in free space
    @test enclosure(t).kept == enc.kept
    e2 = enclosure(t, (0.0, 1.2, 1.5))
    @test e2.kept == enc.kept && e2.back == 0
    # threshold 0 keeps what is connected at all: the mount face seen through the hole
    e0 = enclosure(t; threshold = 0)
    @test all(e0.kept[near]) && :mount_near in names(e0.target)
    # (and what that face sees in turn, such as the mount's sides, may be; not its back)
    @test !e0.kept[last(t.comp_elems[component_index(t, :mount)])]
    # a bounding sphere stops the rays before the mount
    @test !any(enclosure(t; threshold = 0, radius = 8.0).kept[near])
    # components in, components out
    @test enclosure(t.components).kept == enc.kept
    # a point in nothing
    @test_throws ArgumentError enclosure(t, (0.0, 0.0, 50.0); radius = 5.0)

    # Elements that the cavity cannot see do not exchange radiation with it, so the target
    # kept by flux alone reproduces the capsule flux of the full target. Without the mount
    # the agreement is within round-off. The mount face returns the little the hole sends
    # it (leak area). The trimmed target also lacks the faces in the contact gap under the
    # well box, which changes the capsule flux by less than 10⁻³.
    P = zeros(nelements(t))
    P[t.comp_elems[component_index(t, :inner)]] .= 1.0
    cap(sol, tt) = sum(sol.H[e] * tt.elem_area[e] for e in elements(tt, :capsule)) / sum(tt.elem_area[elements(tt, :capsule)])
    full = solve(RadiationModel(t), P)
    byflux = enclosure(t; trim = false)
    @test count(byflux.kept) == count(enc.kept) + 1 && byflux.target.elem_area == t.elem_area[byflux.index]
    sub = solve(RadiationModel(byflux.target), P[byflux.index])
    tn = thick_hohlraum(mount = false)
    nomount = solve(RadiationModel(tn), P[1:nelements(tn)])
    @test cap(sub, byflux.target) ≈ cap(nomount, tn) rtol = 1e-10
    @test sub.H ≈ nomount.H[byflux.index] rtol = 1e-10
    δ = cap(full, t) / cap(sub, byflux.target) - 1
    @test 0 < δ < 1e-3
    trimmed = solve(RadiationModel(enc.target), P[enc.index])
    @test cap(trimmed, enc.target) ≈ cap(sub, byflux.target) rtol = 1e-3
    # all of the leak goes to the mount face (the only dropped element the cavity sees),
    # which would return 0.9 × its flux of it: little against the open holes
    @test enc.leak_area > 0
    @test enc.return_area ≈ 0.9 * only(enc.flux[near]) * enc.leak_area rtol = 1e-12
    @test enc.return_area < 1e-3 * enc.open_area

    # In the synthetic VisRad workspace, the cavity of the hohlraum (centered at x = -4 mm)
    # excludes the foil and the CAD tetrahedron beside it.
    path = joinpath(mktempdir(), "work.vrw")
    write(path, synthetic_workspace())
    ws = read_visrad_workspace(path)
    tv = visrad_target(ws; inside = (-4.0, 0.0, 0.0))
    @test all(startswith(String(c.name), "Cyl_Hohlraum_0") for c in tv.components)
    @test length(tv.components) >= 3
    # CAD is selected on its oriented facets and only the kept facets are remeshed: from
    # a point above the tetrahedron, the faces it sees
    cad = ws.objects[findfirst(o -> o.kind === :mesh, ws.objects)]
    q = cad.position + Vec3(0.3, 0.2, 3.0)
    mesh_only = o -> o.kind === :mesh
    ec = enclosure(visrad_target(ws; select = mesh_only, orient = true), q)
    @test 0 < nelements(ec.target) < 4
    tr = visrad_target(ws; select = mesh_only, orient = true, remesh = 0.3, inside = q)
    @test sum(tr.elem_area) ≈ sum(ec.target.elem_area) rtol = 1e-10
    @test nelements(tr) > 4nelements(ec.target)
    @test_throws ArgumentError visrad_target(ws; coarsen = 0.3, remesh = 0.3, inside = q)
    # `fit` (on by default with `remesh`) applies to the elements kept. A tetrahedron does
    # not have a curved region, so the result is the same as flat.
    tf = visrad_target(ws; select = mesh_only, orient = true, remesh = 0.3, inside = q, fit = false)
    @test [c.name for c in tf.components] == [c.name for c in tr.components] && tf.elem_area == tr.elem_area
end

# The thick-walled hohlraum with a washer on its top end, 10 µm above the outer cap, and a
# two-sided foil beside it, out of view of its holes. The washer hole (radius 0.6) is
# smaller than the hole of the end wall (radius 1), so the lower washer face is open
# inside r = 1 and lies behind the cap beyond it.
function washer_hohlraum(; gap = 0.01, r1 = 0.6, r2 = 2.0)
    cs = [c for c in thick_hohlraum(mount = false).components if !(c.name in (:well, :well_out))]
    z = 4.3 + gap
    washer = merge_meshes(annulus_mesh(r1, r2, z; nr = 2, nphi = 24, up = false),
                          annulus_mesh(r1, r2, z + 0.2; nr = 2, nphi = 24, up = true),
                          cylinder_mesh(r1, z, z + 0.2; nz = 1, nphi = 24, inward = true),
                          cylinder_mesh(r2, z, z + 0.2; nz = 1, nphi = 24, inward = false))
    foil = translate(rectangle_mesh(2.0, 2.0; nu = 4, nv = 4), Vec3(5.0, 0.0, 0.0))
    return Target([cs; Component(:washer, washer, gold()); Component(:foil, foil, gold(); two_sided = true)])
end

@testset "enclosure: contact trimming, kept parts and obstacles" begin
    t = washer_hohlraum()
    lip = π * (1.0^2 - 0.6^2)                       # the open area of the lower washer face
    lower(tg) = [e for e in elements(tg, :washer) if tg.elem_normal[e][3] < -0.5]
    corners(tg, e) = (v for k in tg.elem_tris[e] for v in (tg.tri_v0[k], tg.tri_v0[k] + tg.tri_e1[k],
                                                           tg.tri_v0[k] + tg.tri_e2[k]))
    # By flux alone, whole elements of the washer face and of the cap under it are selected
    # far into the contact gap.
    byflux = enclosure(t; trim = false)
    @test sum(byflux.target.elem_area[lower(byflux.target)]) > 2lip
    @test !isempty(elements(byflux.target, :cap_out))
    # The trimmed face ends at the edge of the hole, to the size of a sub-triangle, and
    # the cap under the washer is not selected.
    enc = enclosure(t)
    tg = enc.target
    @test sum(tg.elem_area[lower(tg)]) ≈ lip rtol = 0.15
    @test maximum(hypot(v[1], v[2]) for e in lower(tg) for v in corners(tg, e)) < 1.1
    @test isempty(intersect((:cap_out, :foil), [c.name for c in tg.components]))
    @test enclosure(t).target.elem_area == tg.elem_area              # deterministic
    # A shallow contact stays whole. A washer face that extends 0.1 mm over the cap, 40 µm
    # away from it, is nowhere deep in the contact, so trimming changes nothing.
    ts = washer_hohlraum(; gap = 0.04, r1 = 0.9, r2 = 1.1)
    shallow = enclosure(ts)
    @test shallow.kept == enclosure(ts; trim = false).kept
    @test shallow.target.elem_area == ts.elem_area[shallow.index]
    # `keep` adds the foil whole. Its elements are not part of the selection.
    held = enclosure(t; keep = (:foil,))
    foil = elements(t, :foil)
    @test !any(held.kept[foil]) && held.kept == enc.kept
    @test issubset(foil, held.index) && nelements(held.target) == nelements(tg) + length(foil)
    @test held.target.elem_area[elements(held.target, :foil)] == t.elem_area[foil]
    # With obstacles, the surface left out stays as geometry without elements.
    obs = enclosure(t; keep = (:foil,), obstacles = true)
    to = obs.target
    @test obs.kept == held.kept && to.elem_centroid == held.target.elem_centroid
    out = [c for c in to.components if c.kind === :obstacle]
    @test Set(c.name for c in out) == Set(Symbol(n, "/outside") for n in (:outer, :cap_out, :washer))
    @test all(c -> isempty(to.comp_elems[component_index(to, c.name)]), out)
    @test Set(parts(to)) == Set(parts(t)) && isempty(elements(to, :outer))
    @test sum(to.tri_area) ≈ sum(t.tri_area) rtol = 1e-12
    @test !Briareus.visible(to, Vec3(0.0, 0.0, 0.0), Vec3(4.0, 0.0, 0.0))    # through the outer wall
    @test Briareus.visible(held.target, Vec3(2.15, 0.0, 0.0), Vec3(4.0, 0.0, 0.0))
    # Laser light that meets an obstacle is the loss of its part, and the kept foil
    # absorbs as in the whole target.
    sp = SuperGaussianSpot(0.2; order = 2.0)
    beams = [Beam("top"; theta = 0, phi = 0, power = 2.0, spot = sp, fnumber = 8.0, aim = (1.5, 0.0, 4.51)),
             Beam("side"; theta = 0, phi = 0, power = 3.0, spot = sp, fnumber = 8.0, aim = (5.0, 0.0, 0.0))]
    power(tt) = component_power(deposit(DepositionOperator(tt, beams), beams), tt)
    full, cut = power(t), power(to)
    @test full[:washer] ≈ 2.0 rtol = 1e-3
    # The quadrature of a loss on an unmodeled side is coarser than that of an element.
    @test cut[:washer_outside] ≈ full[:washer] rtol = 5e-3
    # The trimmed washer face is divided at edge midpoints against undivided neighbors.
    # Those seams are closed, so the open boundary is that of the whole target.
    rims(tt) = count(!=(0), Briareus._open_boundary(tt)[1])
    @test length(to.tri_area) > length(t.tri_area) && rims(to) == rims(t) > 0
    @test cut[:foil] ≈ full[:foil] rtol = 1e-6
    @test cut[:foil] ≈ 3.0 rtol = 1e-3
    # The radiation model of the cut target has unknowns for the elements only.
    m = RadiationModel(to)
    @test size(m.F) == (nelements(to), nelements(to))
    # A line of sight from the side first meets the outer wall, an element of the whole
    # target and an obstacle of the cut one. An image takes `blocked` there, which is the
    # background value by default.
    cam = OrthoCamera((-1.0, 0.0, 0.0); up = (0.0, 0.0, 1.0), center = (0.0, 0.0, 0.0), width = 1.0, nx = 4)
    @test all(==(1.0), render(t, ones(nelements(t)), cam))
    @test all(==(0.0), render(to, ones(nelements(to)), cam; blocked = 0.0))
    @test all(isnan, render(to, ones(nelements(to)), cam))
    @test_throws ArgumentError Component(:x, t.components[1].mesh, gold(); kind = :obstacle, two_sided = true)
    @test_throws ArgumentError cad_target([:a => t.components[1].mesh]; inside = (0, 0, 0),
                                          enclosure_kw = (; obstacles = true))
end

@testset "suggested roles of CAD parts" begin
    au = gold()
    # The target contains a thick-walled hohlraum as a single closed solid part, with its
    # capsule, a solid stalk, a backlighter foil, and a pair of halfraums above it. The
    # halfraums are cups open at the waist, each a separate part.
    hz = thick_hohlraum(mount = false)
    shell = [Component(c.name, c.mesh, c.material; part = c.name in (:capsule, :shield, :well, :well_out) ? c.name : :hohlraum)
             for c in hz.components]
    stalk = merge_meshes(cylinder_mesh(0.1, 4.5, 12.0; nz = 6, nphi = 8, inward = false),
                         disk_mesh(0.1, 12.0; nr = 1, nphi = 8), disk_mesh(0.1, 4.5; nr = 1, nphi = 8))
    foil = translate(rectangle_mesh(2.0, 2.0; nu = 4, nv = 4), Vec3(0.0, 0.0, -8.0))
    cup(z, s) = merge_meshes(cylinder_mesh(1.5, min(z, z + 3s), max(z, z + 3s); nz = 6, nphi = 16, inward = true),
                             annulus_mesh(0.5, 1.5, z + 3s; nr = 2, nphi = 16, up = s < 0))
    cs = vcat(shell, [Component(:stalk, stalk, au), Component(:foil, foil, au; two_sided = true),
                      Component(:half_a, translate(cup(0.0, -1), Vec3(20.0, 0, 0)), au),
                      Component(:half_b, translate(cup(0.0, 1), Vec3(20.0, 0, 0)), au),
                      Component(:dual_a, translate(cup(-0.0, 1), Vec3(-20.0, 0, 2.0)), au),
                      Component(:dual_b, translate(cup(0.0, -1), Vec3(-20.0, 0, -2.0)), au)])
    t = Target(cs)
    r = cad_roles(t; points = [(0.0, 0.0, 0.0), (20.0, 0.0, 0.0)])
    row(p) = r.parts[findfirst(x -> x.part === p, r.parts)]
    @test row(:capsule).kind === :capsule && row(:capsule).role === :observed && row(:capsule).enclosed > 0.99
    @test row(:hohlraum).role === :wall && row(:hohlraum).kind === :wall && row(:hohlraum).front > 0.9
    @test row(:stalk).kind === :solid && row(:stalk).role === :none
    @test row(:foil).kind === :sheet && row(:foil).role === :foil
    # the two halves of one hohlraum bound the cavity at its center; two halfraums with a
    # gap each bound a separate cavity
    @test row(:half_a).role === :wall && row(:half_b).role === :wall && row(:half_a).cavity == row(:half_b).cavity
    @test row(:dual_a).role === :wall && row(:dual_b).role === :wall && row(:dual_a).cavity != row(:dual_b).cavity
    @test length(r.cavities) == 4 && all(c -> c.enclosed >= 0.75, r.cavities)
    # the shield in the hohlraum bounds its cavity too (9% of the sphere at 2 mm)
    @test r.cavities[1].walls == [:hohlraum, :shield] && r.cavities[2].walls == [:half_a, :half_b]
    # the share of rays from the center of the hohlraum that leave it, with the capsule
    # ignored: through the top hole only (the shield covers the bottom one), radius 1 at
    # the end of a 0.3 mm bore from 4 to 4.3 mm, (1 − cos atan(1/4.3))/2 of the sphere
    hc = r.cavities[1]
    @test abs((1 - hc.enclosed) - (1 - cosd(atand(1 / 4.3))) / 2) < 0.005
    @test row(:shield).kind === :wall && row(:shield).role === :wall
    @test_throws ArgumentError cad_roles(t; rays = 0)
end

@testset "suggested roles: a capsule with a stalk, and foils at aim points" begin
    au = gold()
    # A capsule with a stalk is not round about its bounding box center. Inside a closed
    # can it is a capsule, and the same shell with nothing around it is not. A closed
    # holder around the capsule is a holder, not a second capsule.
    shell = sphere_mesh(1.0; ntheta = 12, nphi = 20)
    stalk = cylinder_mesh(0.1, 0.99, 4.0; nz = 6, nphi = 8, inward = false)
    on_stalk = merge_meshes(shell, stalk)
    can = merge_meshes(cylinder_mesh(3.0, -4.0, 6.0; nz = 8, nphi = 24, inward = true),
                       disk_mesh(3.0, 6.0; nr = 2, nphi = 24), disk_mesh(3.0, -4.0; nr = 2, nphi = 24))
    foil = translate(rectangle_mesh(2.0, 2.0; nu = 2, nv = 2), Vec3(-20.0, 0.0, 0.0))
    t = Target([Component(:capsule, on_stalk, au), Component(:can, can, au; two_sided = true),
                Component(:holder, sphere_mesh(1.3; ntheta = 12, nphi = 20), au),
                Component(:lone, translate(on_stalk, Vec3(30.0, 0.0, 0.0)), au),
                Component(:foil, foil, au; two_sided = true)])
    r = cad_roles(t; points = [(0.0, 0.0, 0.0), (30.0, 0.0, 0.0)])
    row(r, p) = r.parts[findfirst(x -> x.part === p, r.parts)]
    @test row(r, :capsule).kind === :capsule && row(r, :capsule).role === :observed
    @test row(r, :holder).kind === :holder && row(r, :holder).role === :none &&
          count(x -> x.role === :observed, r.parts) == 1
    @test row(r, :lone).kind !== :capsule && row(r, :lone).role !== :observed
    @test row(r, :can).role === :wall && only(c for c in r.cavities if :can in c.walls).walls == [:can]
    # Without aim points, a sheet is a foil; with them, only a sheet that one lies on is.
    @test row(r, :foil).kind === :sheet && row(r, :foil).role === :foil && row(r, :foil).aims == 0
    on = cad_roles(t; aims = [(-20.0, 0.5, 0.0), (0.0, 0.0, 0.0)])
    off = cad_roles(t; aims = [(0.0, 0.0, 0.0)])
    @test row(on, :foil).role === :foil && row(on, :foil).aims == 1
    @test row(off, :foil).role === :none && row(off, :foil).aims == 0 && row(off, :capsule).role === :observed
end

@testset "suggested roles: halfraums open toward one package" begin
    au = gold()
    # Each halfraum is a cylinder of radius 1.5 mm and length 2 mm, open toward the package
    # and closed at the other end by a face with an entrance hole of radius 0.75 mm. From
    # its center, the open end subtends 1 − cos(atan 1.5) of the sphere's two hemispheres
    # and the entrance hole 1 − cos(atan 0.75), so the halfraum alone encloses
    # (cos(atan 1.5) + cos(atan 0.75))/2 ≈ 0.68 of the rays, under `enclosed`. The package
    # is one solid disk 0.1 mm from both open ends, and it closes each cavity.
    half(s) = merge_meshes(cylinder_mesh(1.5, min(0.1s, 2.1s), max(0.1s, 2.1s); nz = 6, nphi = 32, inward = true),
                           annulus_mesh(0.75, 1.5, 2.1s; nr = 2, nphi = 32, up = s < 0))
    pkg = merge_meshes(cylinder_mesh(1.6, -0.05, 0.05; nz = 1, nphi = 32, inward = false),
                       disk_mesh(1.6, 0.05; nr = 2, nphi = 32, up = true), disk_mesh(1.6, -0.05; nr = 2, nphi = 32, up = false))
    t = Target([Component(:upper, half(1), au), Component(:lower, half(-1), au), Component(:package, pkg, au)])
    r = cad_roles(t)
    row(p) = r.parts[findfirst(x -> x.part === p, r.parts)]
    @test all(p -> abs(row(p).enclosed - (cosd(atand(1.5)) + cosd(atand(0.75))) / 2) < 0.03, (:upper, :lower))
    # Target chamber center lies in the package, and each halfraum's center gives its cavity.
    @test sort([c.walls for c in r.cavities]) == [[:lower, :package], [:package, :upper]]
    @test all(p -> row(p).role === :wall, (:upper, :lower, :package)) && row(:upper).cavity != row(:lower).cavity
end

@testset "suggested roles: wall patches, entrance-hole washers, and films" begin
    au = gold()
    # A hohlraum in two halves, each a cylinder with an end face, and a 0.2 mm band flush
    # with the wall between them, as a window set into the wall. Washers 30 µm behind the
    # end faces narrow the entrance holes from 2 mm to 1.5 mm radius. A capsule sits in a
    # 10 µm tent, and a free-standing disk floats in front of the upper entrance hole.
    half(s) = merge_meshes(cylinder_mesh(3.0, min(0.1s, 4.0s), max(0.1s, 4.0s); nz = 8, nphi = 48, inward = true),
                           annulus_mesh(2.0, 3.0, 4.0s; nr = 2, nphi = 48, up = s < 0))
    tent = merge_meshes(sphere_mesh(1.3; ntheta = 16, nphi = 24), sphere_mesh(1.31; ntheta = 16, nphi = 24))
    t = Target([Component(:upper, half(1), au), Component(:lower, half(-1), au),
                Component(:band, cylinder_mesh(3.0, -0.1, 0.1; nz = 1, nphi = 48, inward = true), au),
                Component(:cap_a, annulus_mesh(1.5, 2.5, 4.03; nr = 2, nphi = 48, up = false), au),
                Component(:cap_b, annulus_mesh(1.5, 2.5, -4.03; nr = 2, nphi = 48, up = true), au),
                Component(:capsule, sphere_mesh(1.0; ntheta = 12, nphi = 20), au),
                Component(:tent, tent, au),
                Component(:disk, disk_mesh(0.4, 2.5; nr = 1, nphi = 16), au; two_sided = true)])
    r = cad_roles(t; aims = [(0.0, 0.0, 0.0)])
    row(p) = r.parts[findfirst(x -> x.part === p, r.parts)]
    @test only(r.cavities).walls == [:lower, :upper]
    @test row(:band).kind === :patch && row(:band).role === :wall && row(:band).cavity == 1
    @test all(p -> row(p).kind === :leh && row(p).role === :none && row(p).cavity == 1, (:cap_a, :cap_b))
    @test row(:tent).kind === :film && row(:tent).role === :none && row(:capsule).role === :observed
    # The disk borders the entrance hole as seen from the center, but it is not in contact
    # with the walls, so it stays hardware.
    @test row(:disk).kind === :sheet && row(:disk).role === :none
    hw = (:band, :cap_a, :cap_b, :disk)
    @test entrance_edges(t, (:upper, :lower); hardware = hw, transparent = (:tent,)) == [:cap_a, :cap_b]
    @test isempty(entrance_edges(t, (:upper, :lower); hardware = (:band, :disk)))
    @test_throws ArgumentError entrance_edges(t, (:upper,); opening = 0)
end
