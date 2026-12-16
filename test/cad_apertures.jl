# These tests cover apertures fitted to the openings of CAD cavities by `fit_apertures`
# and `cad_target(...; apertures = true)`. They use `facet_soup` from meshops.jl and the
# CAD helpers from cadfit.jl.

# Returns a thick-walled hohlraum built from one part per face, with a washer on its upper
# end and a two-sided foil outside. The washer rests `gap` above the outer cap, and its hole
# of radius r1 is narrower or wider than the hohlraum hole of radius 1.
function apertures_washer_target(; gap, r1)
    au = gold()
    zc, zo, a, r, R = 4.0, 4.3, 1.0, 2.0, 2.3
    z = zo + gap
    washer = merge_meshes(annulus_mesh(r1, 2.0, z; nr = 2, nphi = 24, up = false),
                          annulus_mesh(r1, 2.0, z + 0.2; nr = 2, nphi = 24, up = true),
                          cylinder_mesh(r1, z, z + 0.2; nz = 1, nphi = 24, inward = true),
                          cylinder_mesh(2.0, z, z + 0.2; nz = 1, nphi = 24, inward = false))
    foil = translate(rectangle_mesh(2.0, 2.0; nu = 4, nv = 4), Vec3(5.0, 0.0, 0.0))
    return Target([Component(:inner, cylinder_mesh(r, -zc, zc; nz = 12, nphi = 24, inward = true), au),
                   Component(:outer, cylinder_mesh(R, -zo, zo; nz = 12, nphi = 24, inward = false), au),
                   Component(:cap_in, merge_meshes(annulus_mesh(a, r, zc; nr = 3, nphi = 24, up = false),
                                                   annulus_mesh(a, r, -zc; nr = 3, nphi = 24, up = true)), au),
                   Component(:cap_out, merge_meshes(annulus_mesh(a, R, zo; nr = 3, nphi = 24, up = true),
                                                    annulus_mesh(a, R, -zo; nr = 3, nphi = 24, up = false)), au),
                   Component(:rim, merge_meshes(cylinder_mesh(a, zc, zo; nz = 1, nphi = 24, inward = true),
                                                cylinder_mesh(a, -zo, -zc; nz = 1, nphi = 24, inward = true)), au),
                   Component(:capsule, sphere_mesh(0.8; ntheta = 8, nphi = 12), ablator()),
                   Component(:washer, washer, au), Component(:foil, foil, au; two_sided = true)])
end

# Returns an aperture's largest distance from the z axis, height range, and summed facet
# normal.
function aperture_shape(c::Component)
    V = c.mesh.vertices
    n = sum(cross(V[b] - V[a], V[d] - V[a]) for (a, b, d) in c.mesh.triangles)
    return (; rmax = maximum(v -> hypot(v[1], v[2]), V), z = extrema(v -> v[3], V), normal = normalize(n))
end

@testset "fit_apertures on a CAD assembly" begin
    # The cad_target test assembly has two thick-walled hohlraum halves 40 µm apart at the
    # waist. A capsule sits at the center, and a mounting block lies 0.3 mm outside the
    # waist gap.
    R, Rout, Rleh, h, t, g, rc = 2.875, 2.975, 1.55, 4.7, 0.05, 0.02, 0.9
    top = [map(v -> v + Vec3(0, 0, g), f) for f in cad_half(; R, Rout, Rleh, h, t, nphi = 72)]
    F = NTuple{3,Vec3}[]
    lo, hi = Vec3(Rout + 0.3, -1, -1.5), Vec3(Rout + 2.3, 1, 1.5)
    c = [Vec3(x, y, z) for x in (lo[1], hi[1]), y in (lo[2], hi[2]), z in (lo[3], hi[3])]
    for q in ((1, 3, 7, 5), (2, 6, 8, 4), (1, 5, 6, 2), (3, 4, 8, 7), (1, 2, 4, 3), (5, 7, 8, 6))
        cad_quad!(F, c[q[1]], c[q[2]], c[q[3]], c[q[4]], sum(c[collect(q)]) / 4 - (lo + hi) / 2)
    end
    rng = Xoshiro(7)
    soup(F) = facet_soup([rand(rng) < 0.3 ? (a, c, b) : (a, b, c) for (a, b, c) in shuffle(rng, F)])
    solids = [n => soup(f) for (n, f) in zip(["hohlraum_top", "hohlraum_bottom", "capsule", "mount"],
                                             (top, cad_mirror(top), cad_sphere(rc; ntheta = 16, nphi = 24), F))]
    zl = h + t + g
    mat = n -> n === :capsule ? ablator() : gold()
    size_of = n -> n === :capsule ? 0.2 : 0.5
    tc = cad_target(solids; inside = (0, 0, 0), remesh = size_of, material = mat, apertures = true, closed = true)

    # The two entrance holes receive disks at the outer ends of their bores, facing into
    # the cavity, and the waist gap receives a band on the cylinder of its outer edge.
    ap = [c for c in tc.components if c.kind === :aperture]
    @test [c.name for c in ap] == [:opening_1, :opening_2, :opening_3] && tc.closed
    disks = [c for c in ap if c.surface isa DiskSurface]
    band = only(c for c in ap if c.surface isa CylinderSurface)
    s = aperture_shape.(disks)
    @test length(disks) == 2
    @test sort([x.z[1] for x in s]) ≈ [-zl, zl] rtol = 1e-12
    @test all(x -> x.rmax ≈ Rleh && x.z[2] - x.z[1] < 1e-12 && x.normal[3] ≈ -sign(x.z[1]), s)
    @test band.surface.radius ≈ Rout rtol = 1e-12
    @test abs(band.surface.axis[3]) ≈ 1
    @test aperture_shape(band).z[1] ≈ -g && aperture_shape(band).z[2] ≈ g
    area(c) = sum(tc.elem_area[elements(tc, c.name)])
    @test all(c -> area(c) ≈ π * Rleh^2, disks)                  # the exact disk, not the polygon
    @test area(band) ≈ 2π * Rout * 2g rtol = 1e-10
    # The caps and the band share the rim vertices, so no ray leaks. The 24-sided disks
    # built by hand in the cad_target test leak 6.0e-4 through the cracks at the bores.
    @test open_fraction(tc).fraction == 0

    # The capsule radiates into each disk as a point source at its center would. The disk
    # then receives the fraction (1 - cos θ)/2 of its emission, where cos θ is
    # zl / √(zl² + Rleh²). This closed form is an independent check, and the raw view
    # factors lie within 4e-5 and 1.9e-4 of it.
    m = RadiationModel(tc; closed = false)
    cap = elements(tc, :capsule)
    toward(c) = sum(tc.elem_area[i] * m.F[i, j] for i in cap, j in elements(tc, c.name)) / sum(tc.elem_area[cap])
    @test all(c -> isapprox(toward(c), (1 - zl / hypot(zl, Rleh)) / 2; rtol = 1e-3), disks)
    m = nothing

    # Apertures passed with the parts close their openings, so only the gap is fitted.
    leh = [aperture(:leh_top, disk_mesh(Rleh, zl; nr = 2, nphi = 24, up = false)),
           aperture(:leh_bottom, disk_mesh(Rleh, -zl; nr = 2, nphi = 24, up = true))]
    tg = cad_target([solids; leh]; inside = (0, 0, 0), remesh = size_of, material = mat, apertures = true)
    @test [c.name for c in tg.components if c.kind === :aperture] == [:leh_top, :leh_bottom, :opening_1]
    @test tg.components[component_index(tg, :opening_1)].surface isa CylinderSurface
    # Without apertures, the target is unchanged.
    plain = cad_target(solids; inside = (0, 0, 0), remesh = size_of, material = mat)
    @test [c.name for c in plain.components] == [c.name for c in tc.components if c.kind !== :aperture]
    @test plain.elem_area == tc.elem_area[1:nelements(plain)]
end

apertures_of(t::Target) = [c for c in t.components if c.kind === :aperture]

@testset "fit_apertures at contacts and beyond openings" begin
    # The first washer bore is narrower than the hole, and the hole edge rests under the
    # washer, so only the washer bore's outer end and the bottom hole are openings. The
    # selection retains the removed faces as obstacles, which the contact tests need.
    narrow = enclosure(apertures_washer_target(; gap = 0.01, r1 = 0.6); obstacles = true).target
    cav = fit_apertures(narrow)
    ap = apertures_of(cav)
    s = aperture_shape.(ap)
    @test length(ap) == 2 && all(c -> c.surface isa DiskSurface, ap) && cav.closed
    @test sort([round(x.rmax; digits = 9) for x in s]) == [0.6, 1.0]
    @test sort([x.z[1] for x in s]) ≈ [-4.3, 4.51]
    @test all(x -> x.normal[3] ≈ -sign(x.z[1]), s)
    @test open_fraction(cav).fraction < 1e-5                # the 10 µm slit, measured 3.4e-6
    # The second washer bore is wider than the hole and lies 40 µm above the cap. The
    # hole is the narrower opening, so the cut closes the cavity there and removes the
    # washer bore beyond it.
    wide = enclosure(apertures_washer_target(; gap = 0.04, r1 = 1.2); obstacles = true).target
    cav = fit_apertures(wide)
    s = aperture_shape.(apertures_of(cav))
    @test sort([(round(x.z[1]; digits = 9), round(x.rmax; digits = 9)) for x in s]) == [(-4.3, 1.0), (4.3, 1.0)]
    @test all(c -> c.kind !== :surface || c.name !== :washer, cav.components)
    @test open_fraction(cav).fraction < 1e-4
    # A shield plate 2 mm beyond the washer faces the hole, and the selection retains it.
    # The cut closes the cavity at the washer bore and turns the plate into an obstacle,
    # since the structure seen through an opening lies outside the cavity.
    shield = Component(:shield, annulus_mesh(0.3, 3.0, 6.5; nr = 3, nphi = 24, up = false), gold())
    shielded = enclosure(Target([apertures_washer_target(; gap = 0.01, r1 = 0.6).components; shield]);
                         obstacles = true).target
    @test !isempty(elements(shielded, :shield))
    cav = fit_apertures(shielded)
    s = aperture_shape.(apertures_of(cav))
    @test sort([(round(x.z[1]; digits = 9), round(x.rmax; digits = 9)) for x in s]) == [(-4.3, 1.0), (4.51, 0.6)]
    @test [c.kind for c in cav.components if c.part === :shield] == [:obstacle]
    @test open_fraction(cav).fraction < 1e-5
    # Two hohlraum halves face each other across a 0.1 mm gap, each with an end face
    # 0.2 mm wide. The outer edge of an end face is a rim loop, and a cap across it would
    # coincide with the face. The fit therefore closes the gap with a band and the two
    # entrance holes with disks, and the cavity contains every element of both halves.
    half(s) = merge_meshes(cylinder_mesh(1.0, min(0.05s, 1.5s), max(0.05s, 1.5s); nz = 6, nphi = 24, inward = true),
                           annulus_mesh(1.0, 1.2, 0.05s; nr = 1, nphi = 24, up = s < 0),
                           annulus_mesh(0.5, 1.0, 1.5s; nr = 2, nphi = 24, up = s < 0))
    halves = Target([Component(:upper, half(1), gold()), Component(:lower, half(-1), gold())])
    cav = fit_apertures(halves)
    ap = apertures_of(cav)
    @test cav.closed && count(c -> c.surface isa DiskSurface, ap) == 2 && count(c -> c.surface isa CylinderSurface, ap) == 1
    @test sort([sum(cav.elem_area[elements(cav, c.name)]) for c in ap]) ≈ [2π * 1.2 * 0.1, π * 0.5^2, π * 0.5^2] rtol = 1e-3
    @test sum(length(cav.comp_elems[i]) for (i, c) in enumerate(cav.components) if c.kind === :surface) == nelements(halves)
    # The remaining checks cover smaller elements, names that skip those in use, and the
    # `closed` keyword.
    fine = fit_apertures(wide; size = 0.1, closed = false)
    @test sum(c -> npatches(c.mesh), apertures_of(fine)) > 2 * sum(c -> npatches(c.mesh), apertures_of(cav))
    @test !fine.closed
    ball = translate(sphere_mesh(0.1; ntheta = 4, nphi = 6), Vec3(9.0, 0.0, 0.0))
    taken = Target([wide.components; Component(:opening_1, ball, gold())])
    @test [c.name for c in apertures_of(fit_apertures(taken))] == [:opening_2, :opening_3]
    @test_throws ArgumentError fit_apertures(wide; size = 0)
    @test_throws ArgumentError fit_apertures(wide; pair = -1)
    @test_throws ArgumentError cad_target([Component(:wall, sphere_mesh(1.0; ntheta = 4, nphi = 6), gold())];
                                          apertures = true)
end

@testset "enforce_closure! on rows that no scaling closes" begin
    # Two elements of areas 1 and 2 that see only each other cannot both close, since
    # s₁ s₂ G₁₂ would have to equal both areas. The iteration diverges slowly to finite
    # factors (rows of 1.41 and 0.71), and the balancing throws instead.
    F = [0.0 0.1; 0.05 0.0]
    @test_throws ArgumentError enforce_closure!(copy(F), [1.0, 2.0])
    F3 = [0.0 0.1 0.0; 0.05 0.0 0.0; 0.0 0.0 0.0]
    @test_throws ArgumentError enforce_closure!(copy(F3), [1.0, 2.0, 1.0]; cavities = [[1, 2]])
    # Equal areas close, and a row of zeros is left as it is.
    G = enforce_closure!([0.0 0.5 0.0; 0.5 0.0 0.0; 0.0 0.0 0.0], [1.0, 1.0, 1.0])
    @test G ≈ [0.0 1.0 0.0; 1.0 0.0 0.0; 0.0 0.0 0.0] rtol = 1e-12
    # The error lists the elements whose rows do not close.
    msg = try
        enforce_closure!(copy(F), [1.0, 2.0])
        ""
    catch err
        sprint(showerror, err)
    end
    @test occursin("(elements 1, 2)", msg) && occursin("min_closure", msg)
end

@testset "enforce_closure! with min_closure" begin
    # Elements 1 and 2 form a cavity whose rows sum to 0.98 over it. Element 3 sees 0.25
    # of the enclosure, and element 4 sees 0.9, of which 0.6 is element 3. Element 3
    # leaves the balancing first, and element 4, at 0.3 without it, leaves next.
    A = [1.0, 1.0, 2.0, 0.5]
    G = [0 0.98 0.2 0.15; 0.98 0 0 0; 0.2 0 0 0.3; 0.15 0 0.3 0]   # exchange areas Aᵢ Fᵢⱼ
    F = G ./ A
    kept, open = Briareus._closable(F, [1:4], 0.5)
    @test kept == [[1, 2]] && open == [3, 4]
    # Rows 1 and 2 close over the cavity with s₁ = s₂ = 1/√0.98, and the entries with the
    # raw elements scale by those factors only.
    B = enforce_closure!(copy(F), A; min_closure = 0.5)
    s = [1, 1, √0.98, √0.98] ./ √0.98
    @test B ≈ s .* F .* s' rtol = 1e-12
    @test B[1:2, 1:2] ≈ [0 1; 1 0] rtol = 1e-12
    # Given as one cavity, the elements give the same result.
    @test enforce_closure!(copy(F), A; cavities = [1:4], min_closure = 0.5) ≈ B rtol = 1e-12
    # Rows that all close are unchanged by the threshold.
    H = [0.0 0.5 0.4; 0.5 0.0 0.45; 0.4 0.45 0.0]
    @test enforce_closure!(copy(H), ones(3); min_closure = 0.8) == enforce_closure!(copy(H), ones(3))
end
