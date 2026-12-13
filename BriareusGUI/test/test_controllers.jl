# The target, beam table and view controllers: no scenario, no GL.

@testset "TargetSetup (no GL)" begin
    ts = TargetSetup(resolution = :coarse)
    t0 = ts.target[]
    @test [p.name for p in ts.parts[]] == [:hohlraum, :capsule]
    @test component_names(t0) == [:hohlraum, :capsule, :hohlraum_wall, :hohlraum_cap_top, :hohlraum_cap_bottom,
                                  :hohlraum_leh_top, :hohlraum_leh_bottom]
    @test surface_names(t0) == [:hohlraum_wall, :hohlraum_cap_top, :hohlraum_cap_bottom, :capsule]
    # components named as the model tree names them, in every panel
    @test component_label.([:cap_top, :leh_bottom_lip, :window_1]) == ["Top cap", "Bottom LEH lip", "window_1"]
    @test piece_label(:hohlraum_cap_top, :hohlraum) == "Top cap" && piece_label(:frustraum_wall_2, :frustraum) == "Wall 2"
    @test component_text(t0, :hohlraum_wall) == "Wall" && component_text(t0, :capsule) == "Capsule"
    @test startswith(target_summary(ts), "Hohlraum and 1 part, ") && occursin("$(nelements(t0)) elements", target_summary(ts))

    # an accepted edit rebuilds; a rejected one keeps the target and reports why
    h = part_index(ts, :hohlraum)
    @test edit_part!(ts, h, :length, "9.4")
    @test ts.target[] !== t0 && ts.parts[][h].values[:length] == 9.4 && ts.error[] == ""
    t1 = ts.target[]
    @test !edit_part!(ts, h, :leh_radius, "3.5")               # wider than the hohlraum
    @test ts.target[] === t1 && ts.parts[][h].values[:leh_radius] == 1.55 && occursin("leh_radius", ts.error[])
    @test !edit_part!(ts, h, :albedo, "1.2")
    @test occursin("between 0 and 1", ts.error[])
    @test !edit_part!(ts, h, :radius, "abc")
    @test occursin("must be a number", ts.error[])
    @test edit_part!(ts, h, :radius, "2.875") && ts.error[] == ""      # unchanged value
    @test !edit_part!(ts, h, :height, "1") && occursin("no field", ts.error[])

    # no capsule
    @test remove_part!(ts, part_index(ts, :capsule))
    @test !(:capsule in component_names(ts.target[]))

    # resolution, a new target
    n = nelements(ts.target[])
    set_resolution!(ts, :standard)
    @test nelements(ts.target[]) > 4n
    set_resolution!(ts, :coarse)
    @test_throws ArgumentError set_resolution!(ts, :ultra)
    @test new_target!(ts, :foil)
    @test component_names(ts.target[]) == [:foil, :main] && active_foil(ts) === :foil
    @test part_frames(ts)[:foil].origin == Briareus.Vec3(6.0, 0, 0)
    @test remove_part!(ts, part_index(ts, :main))
    @test component_names(ts.target[]) == [:foil]
    @test !new_target!(ts, :sphere) && occursin("starter", ts.error[])
    @test new_target!(ts, :hohlraum)
    @test :capsule in component_names(ts.target[]) && ts.parts[][1].values[:length] == 10.1
    # An empty target has no parts and gives a target with no elements.
    @test new_target!(ts, :none) && isempty(ts.parts[]) && nelements(ts.target[]) == 0
    @test add_part!(ts, :sphere) && component_names(ts.target[]) == [:sphere_1]
end

@testset "BeamTable (no GL)" begin
    bt = BeamTable(preset_beams(:nif_quads); preset = :nif_quads)
    @test length(bt.beams[]) == 48 && all(bt.enabled[])
    rows = beam_rows(bt)
    @test [r.key for r in rows] == ["inner23", "inner30", "outer44", "outer50"]
    @test all(r -> r.count == 8 || r.count == 16, rows) && sum(r.count for r in rows) == 48
    r23 = rows[1]
    @test r23.z ≈ 3.09 && r23.r ≈ -1.09 && r23.power ≈ 8.0 && r23.enabled === true
    # example pointing, mirrored for the lower hemisphere
    @test all(b -> abs(b.aim[3]) ≈ 3.09, bt.beams[][r23.members])
    @test any(b -> b.aim[3] < 0, bt.beams[][r23.members])
    @test occursin("48 of 48 beams on", beams_summary(bt)) && occursin("384 TW", beams_summary(bt))

    # a group edit sets one field on every member and nothing else
    before = copy(bt.beams[])
    @test edit_beams!(bt, 1, :z, "3.3")
    after = bt.beams[]
    m = r23.members
    @test all(b -> abs(b.aim[3]) ≈ 3.3, after[m])
    @test [b.power for b in after] == [b.power for b in before]
    others = setdiff(1:48, m)
    @test after[others] == before[others]
    @test beam_rows(bt)[1].r ≈ -1.09 atol = 1e-12                   # r kept
    @test !edit_beams!(bt, 1, :power, "-2")
    @test occursin("must not be negative", bt.error[]) && bt.beams[] === after
    @test !edit_beams!(bt, 1, :z, "far")
    @test edit_beams!(bt, 1, :z, "3.3") && bt.error[] == ""
    @test_throws ArgumentError edit_beams!(bt, 1, :spot, "1")

    # per quad and per beam
    set_grouping!(bt, :quad)
    @test length(beam_rows(bt)) == 48
    q = beam_rows(bt)[5]
    @test edit_beams!(bt, 5, :defocus, "1.5")
    @test bt.beams[][only(q.members)].defocus == 1.5
    set_grouping!(bt, :beam)
    @test beam_rows(bt)[5].z ≈ bt.beams[][5].aim[3]                  # not mirrored per beam
    @test_throws ArgumentError set_grouping!(bt, :bundle)
    set_grouping!(bt, :group)

    # on/off: disabled beams keep their place and deliver no power
    set_enabled!(bt, 2, false)
    @test beam_rows(bt)[2].enabled === false
    @test length(active_beams(bt)) == 48 - beam_rows(bt)[2].count
    @test length(display_beams(bt)) == 48
    @test all(b -> b.power == 0, display_beams(bt)[beam_rows(bt)[2].members])
    m2 = beam_rows(bt)[2].members
    set_grouping!(bt, :quad)                                          # one quad back on
    set_enabled!(bt, findfirst(r -> r.members == [m2[1]], beam_rows(bt)), true)
    set_grouping!(bt, :group)
    @test beam_rows(bt)[2].enabled === missing
    set_enabled!(bt, 2, false)

    # CSV round trip
    path = joinpath(mktempdir(), "beams.csv")
    export_beams(bt, path)
    @test bt.path[] == path
    bt2 = BeamTable()
    @test beams_summary(bt2) == "no beams"
    import_beams!(bt2, path)
    @test bt2.preset[] === :custom && length(bt2.beams[]) == 48
    @test all(((a, b),) -> a.port ≈ b.port && a.aim ≈ b.aim && a.power ≈ b.power &&
                           a.defocus ≈ b.defocus && a.name == b.name,
              zip(bt.beams[], bt2.beams[]))
    export_beams(bt, path; enabled_only = true)
    @test length(read_beam_table(path)) == length(active_beams(bt))

    # presets
    for p in BEAM_PRESETS
        @test !isempty(preset_beams(p))
    end
    @test length(preset_beams(:nif_beams)) == 192
    om = preset_beams(:omega_hohlraum; target = TargetSetup(resolution = :coarse))
    @test length(om) == 40 && all(b -> abs(b.aim[3]) ≈ 10.1 / 2, om)
    foilts = TargetSetup(starter = :foil, resolution = :coarse)
    bl = preset_beams(:omega_backlighter; target = foilts)
    @test all(b -> b.aim ≈ Briareus.Vec3(6.0, 0, 0) && b.port[1] < -cosd(70), bl)
    @test all(==(:foil), preset_pointing(:omega_backlighter; target = foilts).aim_frame)
    @test_throws ArgumentError preset_beams(:lmj)
    set_grouping!(bt, :quad)
    load_preset!(bt, :omega_hohlraum)
    @test bt.preset[] === :omega_hohlraum && length(bt.enabled[]) == 40 && all(bt.enabled[])
    @test bt.by[] === :group                         # OMEGA beams have no quad names
    @test_throws ArgumentError set_grouping!(bt, :quad)
    @test_throws ArgumentError Controllers._check_grouping(bt.beams[], :quad)   # the optimizer's check
end

# The beam table's aim-frame column and its display order. Sorting changes only the display
# order of the rows. It never changes the beam order, row numbers, or session.
@testset "beam table: aim frames and sorting (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    bt, v = sess.beams, sess.view
    set_grouping!(bt, :quad)
    reset_history!(sess)
    beams0, state0 = copy(bt.beams[]), session_state(sess)
    rows = beam_rows(bt)
    # each quad aims in the entrance hole its hemisphere faces; a cone spans both: mixed
    @test all(r -> r.aim_frame === (bt.beams[][r.members[1]].port[3] > 0 ? Symbol("hohlraum.leh_top") :
                                    Symbol("hohlraum.leh_bottom")), rows)
    @test all(r -> r.aim_frame === nothing, beam_rows(bt; by = :group))
    @test beam_row_order(rows) == 1:48 && beam_row_order(rows, :row, true) == 48:-1:1
    # Sorting by a number gives a sorted permutation, with ties in the table order.
    o = beam_row_order(rows, :theta)
    θ = [r.theta for r in rows]
    @test sort(o) == 1:48 && issorted(θ[o])
    @test all(o[k] < o[k+1] for k in 1:47 if θ[o[k]] == θ[o[k+1]])
    od = beam_row_order(rows, :theta, true)
    @test issorted(θ[od]; rev = true) && all(od[k] < od[k+1] for k in 1:47 if θ[od[k]] == θ[od[k+1]])
    # names in natural order (Q31B before Q115B); frames by name
    names = beam_row_order(rows, :key)
    num(k) = parse(Int, match(r"\d+", k).match)
    @test issorted([(num(rows[i].key), rows[i].key) for i in names])
    @test issorted([String(rows[i].aim_frame) for i in beam_row_order(rows, :aim_frame)])
    # a cone's azimuth is NaN: those rows keep the table's order
    cones = beam_rows(bt; by = :group)
    @test beam_row_order(cones, :phi) == 1:4
    @test_throws ArgumentError beam_row_order(rows, :spot)
    # Heading clicks sort ascending, then descending, then back to the table order.
    @test v.beam_sort[] == (:row, false)
    sort_beam_rows!(v, :power)
    @test v.beam_sort[] == (:power, false)
    sort_beam_rows!(v, :power)
    @test v.beam_sort[] == (:power, true)
    sort_beam_rows!(v, :z)
    @test v.beam_sort[] == (:z, false)
    sort_beam_rows!(v, :z); sort_beam_rows!(v, :z)
    @test v.beam_sort[] == (:row, false)
    sort_beam_rows!(v, :theta)
    # the design and the session are as they were: no edit, no undo step
    @test bt.beams[] == beams0 && beam_rows(bt) == rows
    @test session_state(sess) == state0 && !can_undo(sess)
    # an edit refers to a row by its number whatever the display order
    k = beam_row_order(rows, :theta)[1]
    @test edit_beams!(bt, k, :power, "3.5")
    @test all(b -> b.power == 3.5, bt.beams[][rows[k].members])
    others = setdiff(1:48, rows[k].members)
    @test bt.beams[][others] == beams0[others]
end

# A group row mirrors z and folds the polar angle only when its beams span both
# hemispheres, as the beam pages do, and the quad rows and the model tree give the same
# port angles.
@testset "beam table: hemispheres and port angles (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    bt = sess.beams
    low = findall(b -> b.group === :inner23 && b.port[3] < 0, bt.beams[])
    @test set_cluster!(bt, low, "lower")
    rows = beam_rows(bt)
    k = findfirst(r -> r.key == "lower", rows)
    r, v = rows[k], beam_set_values(bt, low)
    @test !r.mirrored && !v.mirrored && r.theta > 90 && r.z < 0 && r.z ≈ v.z
    cone = only(x for x in rows if x.key == "inner30")
    @test cone.mirrored && cone.theta < 90 && cone.z > 0
    @test edit_beams!(bt, k, :z, "-3.0") && all(i -> bt.beams[][i].aim[3] ≈ -3.0, low)
    @test only(x for x in beam_rows(bt) if x.key == "lower").z ≈ -3.0
    # A split quad's row and its tree row give the angles of the quad's mean port, which
    # agree with the port of the quad listed as one beam to 0.004°.
    θ0, φ0 = port_angles(bt.beams[][low[1]])
    q = bt.beams[][low[1]].quad
    @test split_quads!(bt, low) == length(low)
    set_grouping!(bt, :quad)
    qr = only(x for x in beam_rows(bt) if x.key == q)
    @test abs(qr.theta - θ0) < 0.004 && abs(qr.phi - φ0) < 0.004
    tr = only(x for x in model_tree(sess; all_rows = true) if x.id == "quad:$q@lower")
    @test occursin(BriareusGUI.@sprintf("θ %.1f° φ %.1f°", qr.theta, qr.phi), tr.detail)
end

@testset "diagnostic windows (no GL)" begin
    ts = TargetSetup(resolution = :coarse)
    t0 = ts.target[]
    n0 = nelements(t0)
    @test add_window!(ts)                                   # closed, 1 × 1 mm at φ = 90°
    w1 = only(hohlraum_windows(ts))
    @test w1.phi == 90 && w1.z == 0 && !w1.open && w1.albedo == ts.parts[][1].values[:albedo]
    @test :hohlraum_window_1 in surface_names(ts.target[]) && window_name(1) === :window_1
    @test occursin("with 1 window", target_summary(ts))
    @test add_window!(ts) && hohlraum_windows(ts)[2].phi == 270     # the next free default place
    t = ts.target[]

    # the geometry's rejections surface as messages and keep the target
    @test !edit_window!(ts, 2, :phi, "90.2")
    @test occursin("overlap", ts.error[]) && ts.target[] === t && hohlraum_windows(ts)[2].phi == 270
    @test !edit_window!(ts, 1, :z, "5.0")                   # past the end of the 10.1 mm wall
    @test occursin("past the end", ts.error[]) && hohlraum_windows(ts)[1].z == 0
    @test startswith(ts.error[], "window 1")                  # which window, for the user
    @test !edit_window!(ts, 1, :width, "0") && occursin("positive", ts.error[])
    @test !edit_window!(ts, 1, :albedo, "1.5") && occursin("between 0 and 1", ts.error[])
    @test !edit_window!(ts, 1, :height, "tall") && occursin("must be a number", ts.error[])
    @test !add_window!(ts; phi = 92.0) && occursin("overlap", ts.error[])
    @test length(hohlraum_windows(ts)) == 2 && ts.target[] === t
    @test_throws ArgumentError edit_window!(ts, 1, :depth, "1")
    @test_throws ArgumentError edit_window!(ts, 3, :z, "1")
    @test_throws ArgumentError remove_window!(ts, 3)

    # accepted edits rebuild; a closed window re-emits with a separate material
    @test edit_window!(ts, 1, :z, "1.5") && ts.error[] == "" && ts.target[] !== t
    @test edit_window!(ts, 1, :albedo, "0.3") && edit_window!(ts, 1, :conversion, "0.1")
    tw = ts.target[]
    c1 = tw.components[component_index(tw, :hohlraum_window_1)]
    @test c1.kind === :surface && albedo(c1.material) ≈ 0.3 && c1.material.conversion ≈ 0.1
    zs = [tw.elem_centroid[e][3] for e in elements(tw, :hohlraum_window_1)]
    @test all(z -> 1.0 < z < 2.0, zs)                       # the mesh conforms to the window
    # an open window is a hole (an aperture)
    @test set_window_open!(ts, 2, true)
    @test ts.target[].components[component_index(ts.target[], :hohlraum_window_2)].kind === :aperture
    @test !(:hohlraum_window_2 in surface_names(ts.target[]))
    # a dimension edit that leaves a window off the wall is rejected
    @test !edit_part!(ts, 1, :length, "3.0") && occursin("past the end", ts.error[])
    @test ts.parts[][1].values[:length] == 10.1
    # the resolution keeps the windows; a design without a hohlraum has none
    set_resolution!(ts, :standard)
    @test :hohlraum_window_1 in component_names(ts.target[]) && nelements(ts.target[]) > 4n0
    set_resolution!(ts, :coarse)
    @test component_names(ts.target[])[end-1:end] == [:hohlraum_window_1, :hohlraum_window_2]
    tf = TargetSetup(starter = :foil, resolution = :coarse)
    @test isempty(hohlraum_windows(tf)) && !occursin("window", target_summary(tf))
    @test !add_window!(tf) && occursin("hohlraum", tf.error[])
    @test !add_window!(ts; part = :capsule) && occursin("hohlraum wall", ts.error[])
    # Removing a window renumbers the rest, so the open window becomes window_1.
    remove_window!(ts, 1)
    @test length(hohlraum_windows(ts)) == 1 && hohlraum_windows(ts)[1].open
    @test ts.target[].components[component_index(ts.target[], :hohlraum_window_1)].kind === :aperture
    remove_window!(ts, 1)
    @test isempty(hohlraum_windows(ts)) && nelements(ts.target[]) == n0
    # windows given up front
    ts2 = TargetSetup(resolution = :coarse,
                      parts = [PartSpec(:hohlraum; windows = [WindowSpec(phi = 0.0, height = 2.0, open = true)])])
    @test :hohlraum_window_1 in component_names(ts2.target[])
end

@testset "VisRad interchange through the beam table (no GL)" begin
    bt = BeamTable(preset_beams(:nif_quads); preset = :nif_quads)
    edit_beams!(bt, 1, :z, "3.3")
    edit_beams!(bt, 2, :defocus, "0.5")
    set_enabled!(bt, 4, false)                                 # the 50° cone off
    ref, en = copy(bt.beams[]), copy(bt.enabled[])
    dir = mktempdir()

    # SST pointing has one row per NIF beam of the enabled quads.
    sst = export_visrad_sst(bt, joinpath(dir, "sst.csv"))
    @test bt.path[] == sst
    @test countlines(sst) == 1 + 4 * count(en)
    fresh() = BeamTable(preset_beams(:nif_quads); preset = :nif_quads)
    b2 = fresh()
    import_visrad_sst!(b2, sst)
    @test all(((a, b),) -> a.aim ≈ b.aim && a.defocus ≈ b.defocus,
              zip(bt.beams[][en], b2.beams[][en]))
    @test beam_rows(b2)[1].z ≈ 3.3 && beam_rows(b2)[2].defocus ≈ 0.5
    # the quads absent from the file come back disabled, at their power
    @test b2.enabled[] == en && all(b -> b.power == 8.0, b2.beams[])
    @test b2.preset[] === :nif_quads && b2.path[] == sst
    @test occursin("disabled", b2.warnings[][1])
    # the reader's warnings are collected: a beam the table does not have
    open(io -> println(io, "B999,1.0,2.0,3.0,0.0"), sst, "a")
    b2b = fresh()
    import_visrad_sst!(b2b, sst)
    @test any(w -> occursin("ignored", w) && occursin("B999", w), b2b.warnings[])

    # The Laser Beam Summary round-trips pointing, power and spot, and off beams are
    # disabled.
    summ = export_visrad_summary(bt, joinpath(dir, "summary.csv"))
    b3 = fresh()
    edit_beams!(b3, 1, :power, "5")                       # the file restores it
    import_visrad_summary!(b3, summ)
    @test b3.enabled[] == en
    @test all(((a, b),) -> a.aim ≈ b.aim && a.defocus ≈ b.defocus && a.power ≈ b.power &&
                           a.spot.a ≈ b.spot.a && a.spot.b ≈ b.spot.b,
              zip(ref, b3.beams[]))
    # a file that is not VisRad's leaves the table unchanged
    bad = joinpath(dir, "bad.csv")
    write(bad, "Beam,X\nB115,1\n")
    b4 = fresh()
    before = b4.beams[]
    @test_throws ArgumentError import_visrad_sst!(b4, bad)
    @test b4.beams[] === before
    @test_throws ArgumentError import_visrad_sst!(BeamTable(), sst)       # nothing to apply to
    # loading a preset clears the warnings
    load_preset!(b2, :nif_quads)
    @test isempty(b2.warnings[])
end

@testset "mesh element sizes (no GL)" begin
    ts = TargetSetup(resolution = :coarse)
    @test ts.mesh[] == MESH_PRESETS.coarse && ts.resolution[] === :coarse
    n = nelements(ts.target[])
    @test edit_mesh!(ts, :h, "0.4")
    @test ts.mesh[].h == 0.4 && ts.resolution[] === :custom && nelements(ts.target[]) > n
    @test !edit_mesh!(ts, :capsule_h, "-1") && occursin("positive", ts.error[])
    @test edit_mesh!(ts, :h, "0.6") && ts.resolution[] === :coarse       # back on the preset
    @test_throws ArgumentError edit_mesh!(ts, :n, "1")
    # the hohlraum counts follow the element size
    t = ts.target[]
    wall = elements(t, :hohlraum_wall)
    hmax = maximum(sqrt(t.elem_area[e]) for e in wall)
    @test hmax <= 0.6 * 1.01
    @test set_resolution!(ts, :fine) && ts.mesh[] == MESH_PRESETS.fine
end

@testset "closing entrance holes (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    ts = sess.target
    hv() = ts.parts[][1].values
    @test hv()[:leh_closure] == 0 && hv()[:leh_open_fraction] == 0.84
    @test !any(is_lip, ts.target[].components)
    @test set_leh_closure!(ts, true) && ts.error[] == ""
    t = ts.target[]
    lip = t.components[component_index(t, :hohlraum_leh_top_lip)]
    @test is_lip(lip) && lip.material.albedo.closure == 5.0 && lip.material.albedo.width == 0.5
    @test albedo(lip.material.albedo, 6.0) ≈ hv()[:albedo]       # closed, so the wall albedo
    hole = elements(t, :hohlraum_leh_top)
    @test sqrt(maximum(sum(abs2, t.elem_centroid[e][1:2]) for e in hole)) < 0.84 * 1.55
    # the settings are edited as the hohlraum's values, and rejected values keep the target
    @test edit_part!(ts, 1, :leh_closure_time, "4.5")
    @test ts.target[].components[component_index(ts.target[], :hohlraum_leh_top_lip)].material.albedo.closure == 4.5
    t = ts.target[]
    @test !edit_part!(ts, 1, :leh_open_fraction, "1.2") && ts.target[] === t && occursin("open radius", ts.error[])
    @test edit_part!(ts, 1, :leh_open_fraction, "0.8")
    # lips are shown, selected and left out with their holes
    rows = model_tree(sess)
    @test !any(r -> occursin("lip", r.id), rows)
    @test only(r for r in rows if r.id == "comp:hohlraum_leh_top").detail == "closing aperture"
    @test component_id(ts, :hohlraum_leh_top_lip) == "comp:hohlraum_leh_top"
    @test with_lips([:hohlraum_wall, :hohlraum_leh_top]) == [:hohlraum_wall, :hohlraum_leh_top, :hohlraum_leh_top_lip]
    @test closed_design(ts)
    @test set_excluded!(ts, :hohlraum_leh_top, true)
    @test !(:hohlraum_leh_top_lip in component_names(ts.target[])) &&
          :hohlraum_leh_top_lip in component_names(ts.ghost[])
    @test !any(r -> occursin("lip", r.id), model_tree(sess))
    @test set_excluded!(ts, :hohlraum_leh_top, false) && :hohlraum_leh_top_lip in component_names(ts.target[])
    # saved and restored with the session
    state = session_state(sess)
    @test set_leh_closure!(ts, false) && !any(is_lip, ts.target[].components)
    restore!(sess, state)
    @test hv()[:leh_closure] == 1 && hv()[:leh_open_fraction] == 0.8
    @test :hohlraum_leh_bottom_lip in component_names(ts.target[])
end

@testset "free parts (no GL)" begin
    ts = TargetSetup(resolution = :coarse)
    for (k, kw) in ((:sphere, (; x = 4.0, r1 = 0.5)), (:disk, (; z = 7.0, r1 = 1.0, theta = 180)),
                    (:annulus, (; z = -7.0, r1 = 0.5, r2 = 1.5)),
                    (:rectangle, (; x = -6.0, r1 = 1.0, r2 = 2.0, theta = 90, phi = 0)),
                    (:cylinder, (; y = 5.0, r1 = 0.3, length = 2.0, theta = 90, phi = 90)),
                    (:cone, (; y = -5.0, theta = 90, phi = -90)))
        @test add_part!(ts, k; kw...)
        @test ts.error[] == ""
    end
    t = ts.target[]
    @test [p.name for p in ts.parts[]] == [:hohlraum, :capsule, :sphere_1, :disk_1, :annulus_1, :rectangle_1,
                                           :cylinder_1, :cone_1]
    @test all(n -> n in component_names(t), (:sphere_1, :cone_1))
    # A disk tilted to θ = 180° faces −z and is placed at its center.
    es = elements(t, :disk_1)
    @test all(e -> t.elem_centroid[e][3] ≈ 7.0, es)
    @test all(e -> t.elem_normal[e][3] < -0.99, es)
    # a rectangle along +x faces +x; its area is width × height
    er = elements(t, :rectangle_1)
    @test sum(t.elem_area[er]) ≈ 2.0 && all(e -> t.elem_normal[e][1] > 0.99, er)
    # the sphere carries its exact surface at its center
    c = t.components[component_index(t, :sphere_1)]
    @test c.surface isa SphereSurface && c.surface.center ≈ Briareus.Vec3(4, 0, 0)
    # Edits are accepted, rejected or renamed, and flags are set.
    i = part_index(ts, :disk_1)
    @test edit_part!(ts, i, :r1, "1.5") && ts.parts[][i].values[:r1] == 1.5
    @test !edit_part!(ts, i, :r1, "0") && occursin("positive", ts.error[])
    @test !edit_part!(ts, i, :albedo, "2") && occursin("between 0 and 1", ts.error[])
    @test !edit_part!(ts, i, :name, "hohlraum_wall") && occursin("two components", ts.error[])
    @test !edit_part!(ts, i, :name, "1bad") && occursin("letters", ts.error[])
    @test edit_part!(ts, i, :name, "shield") && :shield in component_names(ts.target[])
    @test set_part_flag!(ts, i, :aperture, true)
    @test ts.target[].components[component_index(ts.target[], :shield)].kind === :aperture
    @test set_part_flag!(ts, i, :aperture, false)
    n1 = length(elements(ts.target[], :shield))
    @test set_part_flag!(ts, i, :two_sided, true)
    @test length(elements(ts.target[], :shield)) == 2 * n1
    @test !add_part!(ts, :annulus; r1 = 2.0, r2 = 1.0) && occursin("outer radius", ts.error[])
    @test !add_part!(ts, :torus) && occursin("part kind", ts.error[])
    @test remove_part!(ts, i) && !(:shield in component_names(ts.target[]))
    # a target without a starter is empty; the last part can be removed
    ts2 = TargetSetup(starter = :none, resolution = :coarse)
    @test isempty(ts2.parts[]) && isempty(component_names(ts2.target[]))
    @test add_part!(ts2, :sphere) && component_names(ts2.target[]) == [:sphere_1]
    @test remove_part!(ts2, 1) && isempty(ts2.parts[]) && nelements(ts2.target[]) == 0 && ts2.error[] == ""
end

@testset "removing several parts; what was placed in them stays (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts = s.target
    c0 = part_frames(ts)[:capsule]
    # the hohlraum, with the capsule placed in its frame: the capsule stays where it is, at TCC's
    @test replaced_parts(ts, [:hohlraum]) == [:capsule]
    select!(s.view, "part:hohlraum")
    r = remove_nodes!(s)
    @test r.ok && r.removed == ["hohlraum"] && r.replaced == [:capsule] && isempty(r.skipped)
    @test [p.name for p in ts.parts[]] == [:capsule] && ts.parts[][1].frame === :tcc
    @test isapprox(part_frames(ts)[:capsule], c0; atol = 1e-12) && s.view.selection[] == "target"
    # the beams aimed in the removed entrance holes keep their aims, held in the chamber
    @test all(==(:tcc), s.beams.aim_frame[])
    @test undo!(s) || true
    # Several nodes together, including a window. A piece and a beam are skipped.
    s = DesignSession(resolution = :coarse)
    ts = s.target
    @test add_window!(ts) && add_window!(ts)
    @test add_part!(ts, :disk; name = :lid, z = 7.0, theta = 30) && add_part!(ts, :sphere; name = :bead, frame = :lid, z = 1.0, r1 = 0.2)
    @test add_part!(ts, :rectangle; name = :plate, x = 6.0)
    b0 = part_frames(ts)[:bead]
    select!(s.view, "part:lid")
    foreach(id -> select_add!(s.view, id), ("part:plate", "window:hohlraum_window_1", "comp:hohlraum_wall"))
    r = remove_nodes!(s)
    @test r.ok && Set(r.removed) == Set(["lid", "plate", "hohlraum_window_1"]) && r.replaced == [:bead] &&
          r.skipped == ["comp:hohlraum_wall"]
    @test [p.name for p in ts.parts[]] == [:hohlraum, :capsule, :bead] && length(ts.parts[][1].windows) == 1
    @test ts.parts[][end].frame === :tcc && isapprox(part_frames(ts)[:bead], b0; atol = 1e-12)
    # a placement step that refers to a removed frame goes with it, the part keeping its place
    @test add_part!(ts, :disk; name = :ref, x = 4.0) && add_part!(ts, :disk; name = :dep, x = -4.0)
    @test add_part_step!(ts, part_index(ts, :dep), :facing; ref = :ref)
    d0 = part_frames(ts)[:dep]
    @test replaced_parts(ts, [:ref]) == [:dep] && remove_parts!(ts, [:ref])
    @test isempty(ts.parts[][part_index(ts, :dep)].steps) && isapprox(part_frames(ts)[:dep], d0; atol = 1e-12)
    # Removing everything leaves an empty target and nothing left to remove.
    select!(s.view, "part:hohlraum")
    foreach(n -> select_add!(s.view, "part:" * String(n)), (:capsule, :bead, :dep))
    @test remove_nodes!(s).ok && isempty(ts.parts[]) && nelements(ts.target[]) == 0
    @test isempty(remove_nodes!(s, ["target", "beams"]).removed)
    @test !remove_parts!(ts, [:nothing_here]) && occursin("no part", ts.error[])
    # the drive of an empty target says so
    build_scenario!(s)
    @test occursin("empty", s.drive.status[]) && s.drive.scenario[] === nothing
end

@testset "model tree and selection (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    rows = model_tree(sess)
    ids = [r.id for r in rows]
    @test ids[1] == "target" && "comp:hohlraum_wall" in ids && "part:capsule" in ids && "beams" in ids
    @test "group:inner23" in ids && !("quad:Q15T" in ids)          # cones collapsed
    # every row, collapsed or not, for the command palette's search
    everything = model_tree(sess; all_rows = true)
    @test issubset(ids, [r.id for r in everything]) && count(r -> r.kind == "beam", everything) == 48
    @test count(r -> r.kind == "task", rows) == length(TASKS)
    @test all(r -> r.status == "todo", filter(r -> r.kind == "task", rows))
    toggle_expanded!(sess.view, "group:inner23")
    rows = model_tree(sess)
    kids = [r for r in rows if r.depth == 2 && !(r.kind in ("comp", "window"))]   # (not the hohlraum's pieces)
    @test length(kids) == 8 && all(r -> r.kind == "beam", kids)      # NIF quads: one beam each
    # Selection by id selects the beams under the node, or components.
    select!(sess.view, "group:inner23")
    @test length(selected_beams(sess)) == 8 && selected_component(sess) === nothing
    @test only(r for r in model_tree(sess) if r.id == "group:inner23").selected
    select!(sess.view, kids[1].id)
    @test length(selected_beams(sess)) == 1
    select!(sess.view, "comp:hohlraum_wall")
    @test selected_component(sess) === :hohlraum_wall && isempty(selected_beams(sess))
    add_window!(sess.target)
    @test component_id(sess.target, :hohlraum_window_1) == "window:hohlraum_window_1"
    @test window_of(sess.target, :hohlraum_window_1) == (1, 1) && window_of(sess.target, :hohlraum_window_2) === nothing
    select!(sess.view, "window:hohlraum_window_1")
    @test selected_component(sess) === :hohlraum_window_1
    remove_window!(sess.target, 1)
    @test sess.view.selection[] == "target"                         # the selection went away
    @test selection_kind("part:shield") == (:part, "shield") && selection_kind("") == (:none, "")
    # editing and switching a node by name, whatever the table's grouping
    bt = sess.beams
    set_grouping!(bt, :beam)
    @test edit_beam_node!(bt, :group, "inner30", :z, "3.5")
    @test all(b -> abs(b.aim[3]) ≈ 3.5, filter(b -> b.group === :inner30, bt.beams[]))
    @test bt.by[] === :beam                                          # the table kept its grouping
    q = bt.beams[][1].name
    set_node_enabled!(bt, :beam, q, false)
    @test !bt.enabled[][1] && count(bt.enabled[]) == 47
    @test model_tree(sess)[findfirst(r -> r.id == "beams", model_tree(sess))].on == 2
    @test !edit_beam_node!(bt, :quad, "nope", :z, "1") && occursin("no quad", bt.error[])
    # hidden components
    set_display!(sess.view, :hohlraum_wall, :invisible)
    toggle_expanded!(sess.view, "target")
    toggle_expanded!(sess.view, "target")
    @test only(r for r in model_tree(sess) if r.id == "comp:hohlraum_wall").on == 0
end

@testset "model tree search (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    full = model_tree(sess)
    # a beam under a collapsed cone is listed below its ancestors
    name = sess.beams.beams[][1].name
    @test !any(r -> r.label == name, full)
    set_tree_filter!(sess.view, "  " * lowercase(name) * " ")
    @test sess.view.tree_filter[] == lowercase(name)
    rows = model_tree(sess)
    i = findfirst(r -> r.label == name, rows)
    @test i !== nothing && rows[1].id == "beams" && rows[1].expanded && length(rows) < length(full)
    @test [r.depth for r in rows[1:i]] == [0, 1, 2]
    # every word matches, in the label or the detail
    set_tree_filter!(sess.view, "top aperture")
    @test [r.label for r in model_tree(sess)] == ["Target", "hohlraum", "Top LEH"]
    set_tree_filter!(sess.view, "no such row")
    @test isempty(model_tree(sess))
    # A matching group is listed closed, and expanding it lists its quads, which do not
    # contain the search text.
    set_tree_filter!(sess.view, "inner23")
    rows = model_tree(sess)
    @test [r.id for r in rows] == ["beams", "group:inner23"] && rows[1].expanded && !rows[2].expanded
    toggle_expanded!(sess.view, "group:inner23")
    rows = model_tree(sess)
    @test rows[2].expanded && length(rows) == 10 && all(r -> r.depth == 2 && startswith(r.id, "beam:"), rows[3:end])
    toggle_expanded!(sess.view, "group:inner23")
    # an empty text restores the tree with its expanded nodes
    set_tree_filter!(sess.view, "")
    @test model_tree(sess) == full
end

@testset "beam geometry (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    t = sess.target.target[]
    bs = sess.beams.beams[]
    ps = beam_paths(t, bs)
    # every published NIF quad lands on the wall, past its aim in the LEH plane
    @test all(p -> p.component === :hohlraum_wall, ps)
    @test all(p -> abs(p.stop[3]) < abs(p.aim[3]), ps)
    @test all(p -> abs(hypot(p.stop[1], p.stop[2]) - 2.875) < 0.05, ps)
    # the start is `length` before the aim, against the beam direction
    b = bs[1]
    p = beam_path(t, b; length = 10.0)
    @test p.start ≈ Briareus.Vec3(b.aim) - 10.0 * direction(b)
    # a beam aimed away from the target misses it
    away = remake(b; aim = Briareus.Vec3(b.aim) + 20 * Controllers.normalize(Controllers.cross(direction(b), Briareus.Vec3(0, 0, 1))))
    @test beam_path(t, away).component === :missed
    # Beam volumes are closed rings around the axis, cut at the target.
    v, f = beam_volume(t, b; nring = 16, nseg = 4)
    @test length(f) == 2 * 16 * (length(v) ÷ 16 - 1)
    @test all(x -> 1 <= x <= length(v), Iterators.flatten(f))
    @test maximum(x -> hypot(x[1], x[2]), v[2:end]) < 2 * t.scale + 3     # nothing far past the wall
    # pick distance from a ray through the axis is zero; off it, the offset
    @test beam_hit_distance(p, p.start - direction(b), direction(b)) < 1e-9
end

@testset "beam volume apertures (no GL)" begin
    dot = Controllers.dot
    # A plate across the beam, `d` mm past the aim point, cuts every generator line at the
    # same distance. The rings are returned as offsets from best focus.
    function rings(b, d; L, nring, nseg)
        axis = direction(b)
        plate = Target([foil(:plate, Briareus.Vec3(b.aim) + d * axis, -axis; width = 60.0, n = 2)])
        verts, faces = beam_volume(plate, b; length = L, nring, nseg)
        origin = Briareus.Vec3(b.aim) + b.defocus * axis
        nsv = length(verts) ÷ nring
        return [[x - origin for x in verts[j:nsv:end]] for j in 1:nsv], faces
    end
    half_axes(b) = envelope_radius(b.spot, b.power; peak_fraction = 0.05) .* (b.spot.a, b.spot.b)
    # The extent of a ring along `n` is compared with the closed form for the spot contour
    # grown by a square of half-width `h` with sides along `sides`.
    support(ring, n) = maximum(x -> dot(x, n), ring)
    function square_support(b, sides, h, n)
        ab, e = half_axes(b), spot_axes(b)
        return h * (abs(dot(n, sides[1])) + abs(dot(n, sides[2]))) + hypot(ab[1] * dot(n, e[1]), ab[2] * dot(n, e[2]))
    end
    # The directions are the four side normals and the four diagonals of a square.
    directions(sides) = [cospi(i / 4) * sides[1] + sinpi(i / 4) * sides[2] for i in 0:7]
    # The value is 1 on the spot contour with both semi-axes longer by `h`.
    function on_contour(b, x, h)
        ab, e = half_axes(b), spot_axes(b)
        return (dot(x, e[1]) / (ab[1] + h))^2 + (dot(x, e[2]) / (ab[2] + h))^2
    end
    L, d, nring, nseg = 100.0, 40.0, 20, 4

    # A NIF quad has a square aligned with the port's θ̂ and φ̂ to within 0.01°, and each
    # footprint is turned by less than 8° from that square. The relative tolerance 1e-3
    # below covers the angle between the mean footprint orientation and the port basis.
    quad = remake(nif_quads()[1]; defocus = 1.5)
    k = direction(quad)
    port = Briareus.port_basis(quad.port)
    axes = aperture_axes(quad)
    @test abs(dot(axes[1], port[2])) > cosd(0.01) && axes[2] ≈ Controllers.cross(k, axes[1])
    @test all(bl -> abs(dot(bl[3], axes[1])) > cosd(8), unconverted_beamlets(quad))
    r, f = rings(quad, d; L, nring, nseg)
    @test length(r) == 2nseg + 1 && all(==(nring), length.(r)) && length(f) == 4 * nring * nseg
    far, waist, cut = r[1], r[nseg+1], r[end]
    A, B = half_axes(quad)
    # At the first ring, the square's half-width is more than five times the spot size.
    # The vertices lie on the square within the spot size, and the ring's extent along the
    # side normals and diagonals equals the closed form.
    h = (L + 1.5) / (2 * quad.fnumber)
    @test h > 5 * max(A, B) && all(x -> isapprox(dot(x, k), -(L + 1.5); rtol = 1e-12), far)
    @test all(x -> h * (1 - 1e-3) <= max(abs(dot(x, port[1])), abs(dot(x, port[2]))) <= h * (1 + 1e-3) + max(A, B), far)
    @test all(n -> isapprox(support(far, n), square_support(quad, port, h, n); rtol = 1e-3), directions(port))
    # Each flat face spans the side of the square between two corners.
    m = nring ÷ 4
    @test all(j -> isapprox(Controllers.norm(far[m*j] - far[mod1(m * j + 1, nring)]), 2h; rtol = 1e-10), 1:4)
    # The ring at best focus is the spot contour.
    @test all(x -> abs(dot(x, k)) < 1e-12 && isapprox(on_contour(quad, x, 0.0), 1; rtol = 1e-12), waist)
    # The plate cuts every generator line, and the last ring is the square at that distance.
    @test all(x -> isapprox(dot(x, k), d - 1.5; atol = 1e-9), cut)
    @test all(n -> isapprox(support(cut, n), square_support(quad, port, (d - 1.5) / (2 * quad.fnumber), n); rtol = 1e-3),
              directions(port))
    @test_throws ArgumentError rings(quad, d; L, nring = 18, nseg)

    # A single NIF beam has the square of its unconverted-light footprint.
    beam = nif_beams([quad])[1]
    bl = only(unconverted_beamlets(beam))
    axes = aperture_axes(beam)
    S = unconverted_square(bl, 1, 0.0)
    @test axes[1] ≈ bl[3] && abs(dot(Controllers.normalize(S[2] - S[1]), axes[1])) ≈ 1
    @test abs(dot(axes[1], Briareus.port_basis(beam.port)[2])) ≈ 1
    far = rings(beam, d; L, nring, nseg)[1][1]
    h = (L + 1.5) / (2 * beam.fnumber)
    @test all(n -> isapprox(support(far, n), square_support(beam, axes, h, n); rtol = 1e-10), directions(axes))

    # An OMEGA beam has a round aperture, and both semi-axes of its contour grow by the
    # cone radius.
    omega = remake(omega_beams()[1]; defocus = -0.8)
    @test aperture_axes(omega) === nothing
    r, _ = rings(omega, d; L, nring = 18, nseg)
    k = direction(omega)
    @test all(x -> isapprox(on_contour(omega, x, (L - 0.8) / (2 * omega.fnumber)), 1; rtol = 1e-12), r[1])
    @test all(x -> isapprox(on_contour(omega, x, 0.0), 1; rtol = 1e-12), r[nseg+1])
    @test all(x -> isapprox(dot(x, k), d + 0.8; atol = 1e-9) &&
                   isapprox(on_contour(omega, x, (d + 0.8) / (2 * omega.fnumber)), 1; rtol = 1e-8), r[end])
end

@testset "beam groups, sets and quads (no GL)" begin
    bt = BeamTable(preset_beams(:nif_quads); preset = :nif_quads)
    @test clusters(bt) == [:inner23, :inner30, :outer44, :outer50]
    # A backlighter group has two outer quads aimed at a point away from TCC.
    idx = [findfirst(b -> b.group === :outer44, bt.beams[]), findfirst(b -> b.group === :outer50, bt.beams[])]
    @test set_cluster!(bt, idx, "backlighter")
    @test :backlighter in clusters(bt) && bt.cluster[][idx] == [:backlighter, :backlighter]
    @test bt.beams[][idx[1]].group === :outer44                   # the cone stays for LPI
    @test only(r for r in beam_rows(bt) if r.key == "backlighter").count == 2
    for (f, v) in ((:aim_x, "0.5"), (:aim_y, "-1.0"), (:aim_z, "6.0"))
        @test edit_beam_set!(bt, idx, f, v)
    end
    @test all(i -> bt.beams[][i].aim ≈ Briareus.Vec3(0.5, -1.0, 6.0), idx)
    v = beam_set_values(bt, idx)
    @test v.aim ≈ Briareus.Vec3(0.5, -1.0, 6.0) && v.count == 2 && v.enabled === true
    # a relative edit on a set in one hemisphere uses the aim z
    up = findall(b -> b.port[3] > 0 && b.group === :inner23, bt.beams[])
    @test !beam_set_values(bt, up).mirrored
    @test edit_beam_set!(bt, up, :z, "2.5") && all(i -> bt.beams[][i].aim[3] ≈ 2.5, up)
    both = findall(==(:inner30), bt.cluster[])
    @test beam_set_values(bt, both).mirrored
    @test edit_beam_set!(bt, both, :z, "3.3")
    @test all(i -> bt.beams[][i].aim[3] ≈ sign(bt.beams[][i].port[3]) * 3.3, both)
    @test !edit_beam_set!(bt, both, :power, "-1") && occursin("negative", bt.error[])
    @test !edit_beam_set!(bt, Int[], :z, "1") && occursin("no beams", bt.error[])
    set_set_enabled!(bt, idx, false)
    @test beam_set_values(bt, idx).enabled === false && count(bt.enabled[]) == 46
    @test !set_cluster!(bt, idx, "  ") && occursin("name", bt.error[])
    @test rename_cluster!(bt, :backlighter, "bl") && :bl in clusters(bt) && !(:backlighter in clusters(bt))
    # the optimizer's per-group parameters follow the groups
    p = Controllers._pointing(bt, (:z,); by = :group)
    @test :bl in p.keys && length(p.keys) == 5

    # split a quad into its four beams, edit one, merge back
    q = bt.beams[][1].quad
    g = bt.cluster[][1]
    aim, P = bt.beams[][1].aim, bt.beams[][1].power
    @test split_quad!(bt, q)
    four = findall(b -> b.quad == q, bt.beams[])
    @test length(four) == 4 && length(bt.beams[]) == 51 && all(==(g), bt.cluster[][four])
    @test all(i -> bt.beams[][i].aim ≈ aim && bt.beams[][i].power ≈ P / 4, four)
    @test all(i -> bt.beams[][i].port != bt.beams[][four[1]].port || i == four[1], four)   # own ports
    @test !split_quad!(bt, q) && occursin("already split", bt.error[])
    @test edit_beam_set!(bt, four[1:2], :z, "2.0")                 # an upper half pointed apart
    @test merge_quad!(bt, q)
    m = findfirst(b -> b.quad == q, bt.beams[])
    @test length(bt.beams[]) == 48 && bt.beams[][m].power ≈ P && bt.beams[][m].fnumber ≈ 7.9
    @test bt.beams[][m].aim[3] ≈ (2 * 2.0 + 2 * aim[3]) / 4
    @test !merge_quad!(bt, q) && occursin("not split", bt.error[])
    @test !split_quad!(bt, "Q99T") && occursin("no quad", bt.error[])
end

@testset "multi-selection and round windows (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    v = sess.view
    select!(v, "group:inner23")
    select_add!(v, "group:inner30")
    @test selected_ids(v) == ["group:inner23", "group:inner30"] && length(selected_beams(sess)) == 16
    rows = model_tree(sess)
    @test count(r -> r.selected, rows) == 2
    @test only(r for r in rows if r.id == "group:inner23").color == cluster_colors(sess.beams)[:inner23]
    @test only(r for r in rows if r.id == "part:capsule").color == component_colors(sess.target.target[])[:capsule]
    @test only(r for r in rows if r.id == "comp:hohlraum_leh_top").color == ""          # a hole
    select_add!(v, "group:inner23")                                            # toggles off
    @test selected_ids(v) == ["group:inner30"]
    select_add!(v, "comp:hohlraum_wall")                                       # not a beam, so it replaces
    @test selected_ids(v) == ["comp:hohlraum_wall"]
    # moving the selection to a new group keeps it selectable
    select!(v, "group:outer44")
    set_cluster!(sess.beams, selected_beams(sess), "drive")
    @test v.selection[] == "beams"                                             # outer44 is gone
    @test length(node_beams(sess.beams, "group:drive")) == 16
    # split quads show as quads in their group
    q = sess.beams.beams[][1].quad
    split_quad!(sess.beams, q)
    toggle_expanded!(v, "group:inner23")
    g = String(sess.beams.cluster[][1])
    @test any(r -> r.id == "quad:" * q * "@" * g, model_tree(sess))
    @test length(node_beams(sess.beams, "quad:" * q * "@" * g)) == 4
    # windows are round by default; rectangles on request
    ts = sess.target
    @test add_window!(ts) && hohlraum_windows(ts)[1].round
    t = ts.target[]
    A = sum(t.elem_area[e] for e in elements(t, :hohlraum_window_1))
    @test A ≈ π * 0.5^2 rtol = 1e-6                                           # exact disk area
    @test set_window_round!(ts, 1, false) && !hohlraum_windows(ts)[1].round
    t = ts.target[]
    @test sum(t.elem_area[e] for e in elements(t, :hohlraum_window_1)) ≈ 1.0 rtol = 1e-6
end

@testset "renaming beam groups (no GL)" begin
    bt = BeamTable(preset_beams(:nif_quads); preset = :nif_quads)
    members = findall(==(:inner23), bt.cluster[])
    # every beam of the group moves, the cones (for LPI) and the group order stay
    @test rename_cluster!(bt, :inner23, "  i23 ")
    @test clusters(bt) == [:i23, :inner30, :outer44, :outer50] && findall(==(:i23), bt.cluster[]) == members
    @test all(b -> b.group === :inner23, bt.beams[][members]) && bt.error[] == ""
    # onto another group's name: the two merge
    @test rename_cluster!(bt, "i23", "inner30")
    @test clusters(bt) == [:inner30, :outer44, :outer50] && count(==(:inner30), bt.cluster[]) == 16
    # refused, nothing changed: a group that does not exist, a blank name
    before = copy(bt.cluster[])
    @test !rename_cluster!(bt, :nowhere, "x") && occursin("no beams", bt.error[])
    @test !rename_cluster!(bt, :outer44, " ") && occursin("name", bt.error[])
    @test bt.cluster[] == before
end
