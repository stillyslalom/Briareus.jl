# This file tests the window shell without a window: the rows for quads held as units, the
# row menu, and the insertion point for rows after a model-tree change.

@testset "model rows inserted where a tree changes (no window)" begin
    sess = DesignSession(resolution = :coarse)
    old = model_tree(sess)
    g = only(r.id for r in old if startswith(r.id, "group:inner23"))
    toggle_expanded!(sess.view, g)                       # its quads appear below it, or go
    new = model_tree(sess)
    length(new) < length(old) && ((old, new) = (new, old))
    p = BriareusGUI.window_module()._common_lead(old, new)
    k = length(new) - length(old)
    @test k > 0 && old[p].id == g && [r.id for r in old[p+1:end]] == [r.id for r in new[p+k+1:end]]
    @test BriareusGUI.window_module()._common_lead(new, old) == p
end

@testset "the window's rows for these (no window)" begin
    s = DesignSession(resolution = :coarse)
    B = BriareusGUI.window_module()
    sh = B.BriareusShell(s)
    B._SHELL[] = sh
    BriareusGUI.use_presenter!(sh.presenter)
    try
        refresh() = B._refresh!(sh)
        # this window shows the placement triad on every movable selection
        B.br_select("comp:hohlraum_wall")
        refresh()
        @test sh.shown["triadSubject"] == "hohlraum" && sh.scene.triad_target[] === :hohlraum &&
              sh.scene.triad_at[][2] === :hohlraum
        B.br_select("group:inner23")
        refresh()
        @test sh.shown["triadSubject"] == "" && sh.scene.triad_target[] === nothing && sh.scene.triad_at[] === nothing
        # the row menu's numbers: shown, included, quads to split and merge, piece roles
        # and the display mode that the node's components share (none for a beam node)
        # and whether the node is selected
        @test B.br_node_menu("group:inner23") == [1, 1, 8, 0, 0, 0, 0, 0, 0, -1, 1]
        m = B.br_node_menu("comp:hohlraum_cap_top")
        @test m[1:4] == [1, 1, 0, 0] && m[5] == 1 && m[6] == findfirst(==(:wall), PIECE_ROLES) - 1 && m[7:9] == [1, 1, 1]
        @test m[10:11] == [0, 0] && B.br_node_menu("part:hohlraum")[10] == 0
        B.br_set_display("comp:hohlraum_cap_top", "wireframe")
        @test B.br_node_menu("comp:hohlraum_cap_top")[10] == 2 && B.br_node_menu("part:hohlraum")[10] == 4
        B.br_set_display("comp:hohlraum_cap_top", "opaque")
        # A split from the Beams row turns the selected quad beams into the nodes of their
        # quads.
        q = s.beams.beams[][1].quad
        g = String(s.beams.cluster[][1])
        @test s.beams.beams[][1].name == q                             # a quad held as one beam is named as its quad
        B.br_select("beam:" * q)
        B.br_split_quads("beams")
        refresh()
        @test length(s.beams.beams[]) == 192 && s.view.selection[] == "quad:$q@$g"
        @test sh.shown["beamPowerUnit"] == "quad" && sh.shown["bnPowerUnit"] == "quad" && sh.shown["bn_power"] == "8"
        @test sh.shown["bnSplit"] == 0 && sh.shown["bnMerge"] == 1 && B.br_node_menu("beams")[3:4] == [0, 48]
        B.br_merge_quads("")                                           # the selection's quad
        refresh()
        @test length(s.beams.beams[]) == 192 - 3 && s.view.selection[] == "beam:" * q && sh.shown["bnSplit"] == 1
        B.br_merge_quads("beams")
        @test length(s.beams.beams[]) == 48
        # several nodes removed at once; the status says what stays where it is
        B.br_add_part("disk")
        B.br_select("part:hohlraum")
        B.br_select_add("part:disk_1")
        refresh()
        @test sh.shown["selectionCount"] == 2
        B.br_remove_selected()
        refresh()
        @test [p.name for p in s.target.parts[]] == [:capsule] && occursin("capsule keeps its place", s.status[])
        B.br_remove_selected()                                         # the target is selected, so nothing is removed
        @test occursin("nothing to remove", s.status[])
        # an empty target, a bare hohlraum part inserted, a starter with its facility's beams
        B.br_new_target("empty")
        refresh()
        @test isempty(s.target.parts[]) && sh.shown["partCount"] == 0 && !sh.shown["hasHohlraum"]
        B.br_add_part("hohlraum")
        refresh()
        @test [p.name for p in s.target.parts[]] == [:hohlraum_1] && sh.shown["hasHohlraum"] &&
              s.view.selection[] == "part:hohlraum_1"
        B.br_new_target("foil")
        refresh()
        @test sh.shown["facility"] == "omega" && s.view.selection[] == "target" && occursin("OMEGA backlighter", s.status[])
        # a facility without beams, and back
        B.br_set_facility("omega_ep")
        refresh()
        @test sh.shown["beamCount"] == 0 && sh.shown["presetLabel"] == "OMEGA EP" && occursin("import a beam table", s.status[])
        B.br_new_target("hohlraum")
        B.br_set_facility("nif")
        refresh()
        @test sh.shown["beamCount"] == 48 && sh.shown["facility"] == "nif"
        # the Diagnostics tab's rows: an instrument once, its configurations, the categories
        rows = sh.rows[:diagModel]
        d = only(r for r in rows if r.name == "NIF Dante 1")
        @test d.ticked && d.first && d.config == "default" && d.kind == "xray_power" && !d.foreign &&
              split(d.configIds, "|")[1] == "nif_dante1" && length(split(d.configLabels, "|")) == 7
        @test sh.shown["diagCounts"] == [1, 0, 0] && sh.shown["diagKinds"] == ["xray_power", "xray_imager", "radiography"]
        B.br_diag_config("nif_dante1", "nif_dante1_2021")
        B.br_diag_record("NIF SXI upper", true)
        B.br_diag_category("xray_imager")
        refresh()
        d = only(r for r in sh.rows[:diagModel] if r.name == "NIF Dante 1")
        u = only(r for r in sh.rows[:diagModel] if r.name == "NIF SXI upper")
        @test d.id == "nif_dante1_2021" && d.config == "from October 2021" && u.ticked && u.config == "hard channel"
        @test sh.shown["diagCounts"] == [1, 1, 0] && sh.shown["diagCategory"] == "xray_imager"
        B.br_diag_record("NIF Dante 2", true)                          # does not build, so not recorded
        refresh()
        @test !only(r for r in sh.rows[:diagModel] if r.name == "NIF Dante 2").ticked
        B.br_time_diagnostic("nif_dante1", true)                       # a second configuration, as a script records it
        refresh()
        ds = [r for r in sh.rows[:diagModel] if r.name == "NIF Dante 1"]
        @test length(ds) == 2 && all(r -> r.ticked, ds) && [r.first for r in ds] == [true, false]
        B.br_time_diagnostic("nif_dante1", false)
        # pulses from the menu, the history, what the 3D view shows, the tab's image
        B.br_time_chart("diagnostics")                                 # the chart of the Diagnostics tab:
        refresh()
        @test s.time.chart[] === :drive                                # the Time tab falls back to the drive's
        B.br_time_shape("n191118")
        refresh()
        @test s.time.pulses[].key === :n191118 && occursin("N191118", sh.shown["pulsesLabel"]) &&
              sh.shown["pulseShapeKeys"] == String.(collect(PULSE_SHAPES))
        use_pulse_shape!(s; step = 3.0)
        build_scenario!(s)
        start_history!(s)
        refresh()
        @test sh.shown["timeMode"] == "beams" && sh.shown["diagEmpty"] == "" && sh.shown["diagImageIndex"] == 0
        @test length(sh.rows[:diagImageModel]) == 2 && !isempty(sh.rows[:diagLegendModel])
        @test sh.diag_image.ax.title[] != "No image yet"
        B.br_time_mode("history")
        refresh()
        n = length(s.time.history[].time)
        @test sh.shown["timeMode"] == "history" && sh.shown["timeStep"] == n
        B.br_time_step(2)
        refresh()
        B.br_time_mode("beams")
        refresh()
        @test sh.shown["timeMode"] == "beams" && time_label(s) == ""
        B.br_time_mode("history")                                      # back at the step shown last
        refresh()
        @test sh.shown["timeStep"] == 2
        B.br_diag_pick_image("nif_sxi_upper", 1)
        refresh()
        @test sh.shown["diagImageIndex"] == 1 && occursin("time-integrated", sh.diag_image.ax.title[])
        # the tick's bits: the Diagnostics tab's canvases
        sh.diag.dirty[] = true
        @test B.br_tick() & 16 == 16
        # the shell's copies: the property map and the item models' rows match the presenter
        @test all(k -> startswith(k, "_") || isequal(sh.app[k], sh.shown[k]), keys(sh.shown))
        @test all(k -> length(sh.mirror[k]) == length(sh.rows[k]) && all(sh.mirror[k] .=== sh.rows[k]), keys(sh.rows))
        fig = sh.shown["diagCategory"] == "xray_imager" ? sh.diag_image.fig : sh.diag.fig
        @test sh.diag_figure === fig && sh.app["diagCanvas"] === fig
    finally
        BriareusGUI.use_presenter!(nothing)
        B._SHELL[] = nothing
    end
end
