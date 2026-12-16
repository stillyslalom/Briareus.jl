# The guided preparation of a CAD target: an STL file of one solid that holds a hohlraum
# (its wall and caps with their entrance holes), a capsule and a foil, as a target
# fabrication export without bodies would give them.

@testset "guided CAD preparation (no GL)" begin
    dir = mktempdir()
    wall = merge_meshes(cylinder_mesh(2.5, -4.5, 4.5; nz = 12, nphi = 24, inward = true),
                        annulus_mesh(1.2, 2.5, 4.5; nr = 2, nphi = 24, up = false),
                        annulus_mesh(1.2, 2.5, -4.5; nr = 2, nphi = 24, up = true))
    capsule = sphere_mesh(0.9; ntheta = 10, nphi = 16)
    foil = translate(rectangle_mesh(3.0, 3.0; nu = 3, nv = 3), Briareus.Vec3(0.0, 0.0, -9.0))
    path = joinpath(dir, "assembly.stl")
    write_stl(path, merge_meshes(wall, capsule, foil))
    sess = DesignSession(starter = :none, resolution = :coarse)
    ts = sess.target
    @test add_stl_parts!(ts, path; h = 0.6)
    # step 1: one part of three connected pieces
    rows = cad_prep_rows(ts)
    p0 = rows[1].name
    @test length(rows) == 1 && rows[1].pieces == 3 &&
          rows[1].facets == sum(length(m.triangles) for m in (wall, capsule, foil))
    @test split_cad_part!(ts, rows[1].index)
    rows = cad_prep_rows(ts)
    @test [r.name for r in rows] == [Symbol(p0, :_, k) for k in 1:3] && all(r -> r.pieces == 1, rows)
    @test is_assembly(ts.parts[][end]) && ts.parts[][end].name === p0 &&
          all(p -> p.assembly === p0, ts.parts[][1:end-1])
    @test sum(r.facets for r in rows) == sum(length(m.triangles) for m in (wall, capsule, foil))
    @test !split_cad_part!(ts, rows[1].index) && occursin("already a single piece", ts.error[])
    # step 2: the wall bounds the cavity at the center, the capsule is round and closed,
    # the foil is a sheet; which piece is which is told by its reach from the axis
    reach(n) = maximum(v -> hypot(v[1], v[2]), (v for c in ts.target[].components if c.part === n for v in c.mesh.vertices))
    names = Dict(r.name => (reach(r.name) > 2.3 ? :wall : reach(r.name) < 1 ? :capsule : :foil) for r in rows)
    s = suggest_cad_roles(sess)
    @test length(s.cavities) == 1 && s.cavities[1].walls == [k for (k, v) in names if v === :wall]
    @test all(r -> r.current === :none, s.rows) && startswith(s.text, "Cavity 1 at (0.000, 0.000, 0.000) mm")
    # No enabled beam aims at the foil, so the foil's row has no suggested role.
    # The only capsule and the wall of the cavity at TCC are checked.
    row(kind) = only(r for r in s.rows if names[r.name] === kind)
    @test row(:foil).kind === :sheet && row(:foil).role === :none && !row(:foil).checked &&
          row(:foil).tip == "Thin sheet without beam aim points; no role suggested"
    @test row(:capsule).role === :observed && row(:capsule).checked && row(:wall).role === :wall && row(:wall).checked
    # Without enabled beams, the sheet is suggested as a foil but left unchecked.
    bt = sess.beams
    set_set_enabled!(bt, collect(eachindex(bt.beams[])), false)
    s = suggest_cad_roles(sess)
    @test row(:foil).role === :foil && !row(:foil).checked && occursin("unconfirmed", row(:foil).tip)
    @test all(r -> r.role === Dict(:wall => :wall, :capsule => :observed, :foil => :foil)[names[r.name]], s.rows)
    # Two observed rows assign neither observed role, and the other rows still apply.
    two = [(; name = r.name, role = names[r.name] === :foil ? :foil : :observed) for r in s.rows]
    @test length(apply_cad_roles!(sess, two)) == 1 &&
          all(r -> part_role(ts.parts[][r.index]) === (names[r.name] === :foil ? :foil : :none), s.rows)
    # Step 2 assigns the roles and fits the capsule with a sphere, and the preview shows the
    # wall cylinder.
    @test isempty(apply_cad_roles!(sess, s.rows))
    @test all(r -> part_role(ts.parts[][part_index(ts, r.name)]) === r.role, s.rows)
    @test names[observed_name(ts)] === :capsule && :foil in [names[n] for n in foil_names(ts)]
    pv = curvature_preview(sess)
    w = only(r for r in pv if get(names, r.part, :none) === :wall)
    # (the caps left flat: their share of the area of the wall)
    tri(x, y) = sqrt((x[2]y[3] - x[3]y[2])^2 + (x[3]y[1] - x[1]y[3])^2 + (x[1]y[2] - x[2]y[1])^2) / 2
    area(m) = sum(tri(m.vertices[b] - m.vertices[a], m.vertices[c] - m.vertices[a]) for (a, b, c) in m.triangles)
    caps = area(annulus_mesh(1.2, 2.5, 4.5; nr = 2, nphi = 24))
    @test w.cylinders == 1 && w.spheres == 0 && abs(w.flat - 2caps / area(wall)) < 0.005
    @test only(r for r in pv if get(names, r.part, :none) === :capsule).spheres == 1
end

@testset "guided CAD preparation: a capsule in a closed holder (no GL)" begin
    P = BriareusGUI
    dir = mktempdir()
    can = merge_meshes(cylinder_mesh(2.5, -4.5, 4.5; nz = 12, nphi = 24, inward = true),
                       annulus_mesh(1.2, 2.5, 4.5; nr = 2, nphi = 24, up = false),
                       annulus_mesh(1.2, 2.5, -4.5; nr = 2, nphi = 24, up = true))
    path = joinpath(dir, "holder.stl")
    write_stl(path, merge_meshes(can, sphere_mesh(0.9; ntheta = 10, nphi = 16), sphere_mesh(1.2; ntheta = 10, nphi = 16)))
    sess = DesignSession(starter = :none, resolution = :coarse)
    ts = sess.target
    @test add_stl_parts!(ts, path; h = 0.6) && split_cad_part!(ts, 1)
    reach(n) = maximum(v -> hypot(v...), (v for c in ts.target[].components if c.part === n for v in c.mesh.vertices))
    s = suggest_cad_roles(sess)
    capsule = only(r for r in s.rows if reach(r.name) < 1)
    holder = only(r for r in s.rows if 1 < reach(r.name) < 2)
    # Only the capsule is suggested as observed; the holder is not a second capsule.
    @test capsule.kind === :capsule && capsule.role === :observed && capsule.checked
    @test holder.kind === :holder && holder.role === :none && !holder.checked &&
          holder.tip == "Closed shell around the capsule (such as a tent or holder); no role suggested"
    # Two observed rows leave both parts unchanged, and the wall row still applies.
    sh = P.Presenter(sess)
    observed = findfirst(==(:observed), PART_ROLES) - 1
    wall = only(r for r in s.rows if r.role === :wall)
    P.with_presenter(sh) do
        P.br_cad_assign(String.([capsule.name, holder.name, wall.name]), [observed, observed, findfirst(==(:wall), PART_ROLES) - 1])
    end
    @test observed_name(ts) === nothing && part_role(ts.parts[][wall.index]) === :wall &&
          sess.status[] == "Assigned role to 1 part; only one part can be observed, so $(capsule.name) and $(holder.name) remained unchanged"
    # The checked rows assign the capsule.
    picked = [r for r in suggest_cad_roles(sess).rows if r.checked]
    P.with_presenter(sh) do
        P.br_cad_assign(String.([r.name for r in picked]), [findfirst(==(r.role), PART_ROLES) - 1 for r in picked])
    end
    # The status line reports the sphere that replaces the capsule's CAD surface.
    @test observed_name(ts) === capsule.name && startswith(sess.status[], "Assigned role to 1 part; a sphere of radius ") &&
          endswith(sess.status[], " replaces the CAD surface of $(capsule.name) in the calculations")
end

@testset "guided CAD preparation: wall patches, entrance-hole washers, and a tent (no GL)" begin
    P = BriareusGUI
    C = BriareusGUI.Controllers
    # A hohlraum in two halves with end faces, a 0.2 mm band flush with the wall between
    # them, washers 30 µm behind the end faces, a capsule, and a 10 µm tent, one STL file
    # per part.
    dir = mktempdir()
    half(s) = merge_meshes(cylinder_mesh(3.0, min(0.1s, 4.0s), max(0.1s, 4.0s); nz = 8, nphi = 48, inward = true),
                           annulus_mesh(2.0, 3.0, 4.0s; nr = 2, nphi = 48, up = s < 0))
    meshes = [half(1), half(-1), cylinder_mesh(3.0, -0.1, 0.1; nz = 1, nphi = 48, inward = true),
              annulus_mesh(1.5, 2.5, 4.03; nr = 2, nphi = 48, up = false),
              annulus_mesh(1.5, 2.5, -4.03; nr = 2, nphi = 48, up = true), sphere_mesh(1.0; ntheta = 12, nphi = 20),
              merge_meshes(sphere_mesh(1.3; ntheta = 16, nphi = 24), sphere_mesh(1.31; ntheta = 16, nphi = 24))]
    sess = DesignSession(starter = :none, resolution = :coarse)
    ts, rv, tl, dr = sess.target, sess.review, sess.talis, sess.drive
    for (k, m) in enumerate(meshes)
        path = joinpath(dir, "part$k.stl")
        write_stl(path, m)
        @test add_stl_parts!(ts, path)
    end
    C.await_target!(ts)
    upper, lower, band, cap_a, cap_b, capsule, tent = [p.name for p in ts.parts[]]
    # When no roles have been assigned, the first part is the fallback beam target and
    # capture surface.
    @test rv.targets[] == [upper] && rv.guess[] == [upper] && tl.capture[] == [upper]
    s = suggest_cad_roles(sess)
    row(n) = only(r for r in s.rows if r.name === n)
    @test row(band).kind === :patch && row(band).role === :wall && row(band).checked
    @test all(n -> row(n).kind === :leh && row(n).role === :none && !row(n).checked, (cap_a, cap_b))
    @test row(tent).kind === :film && row(tent).role === :none && row(tent).checked &&
          occursin("translucent film", row(tent).tip)
    # The checked rows assign the walls, band, and capsule, and make the tent a film. The
    # checks then exclude the tent, and the parts with roles replace the fallback target.
    picked = [r for r in s.rows if r.checked]
    P.with_presenter(P.Presenter(sess)) do
        P.br_cad_assign(String.([r.name for r in picked]), [findfirst(==(r.role), PART_ROLES) - 1 for r in picked])
    end
    C.await_target!(ts)
    @test dr.films[] == Set([tent]) && rv.transparent[] == [tent] && isempty(rv.guess[]) && isempty(tl.guess[])
    @test issetequal(rv.targets[], [upper, lower, band, capsule]) && issetequal(rv.hardware[], [cap_a, cap_b])
    @test issetequal(tl.capture[], [upper, lower, band]) && !(tent in tl.hardware[])
    @test issetequal(rv.walls[], [upper, lower, band])
    kw = clearance_kwargs(rv)
    @test kw.transparent == (tent,) && isempty(kw.leh)
    @test issetequal(C._with_entrance_edges(ts.target[], kw, rv.walls[]).leh, [cap_a, cap_b])
    # The tent is in neither the drive nor the checks, and the model tree marks it.
    @test !part_in_drive(sess, tent) && !part_in_checks(sess, tent) && part_in_drive(sess, upper)
    details = [r.detail for r in C._tree_rows(sess, C._AllExpanded())]
    @test count(==("translucent film"), details) == 1 && !("drive only" in details)
    # A part that stops being a film is checked as hardware again.
    @test set_part_included!(sess, [tent], :drive, true) && isempty(dr.films[]) && part_in_drive(sess, tent)
    @test isempty(rv.transparent[]) && tent in rv.hardware[] && tent in tl.hardware[]
end
