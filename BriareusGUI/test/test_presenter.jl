# This file tests the presenter without a window: the change log, commands on the calling
# task's presenter, view commands, and tick.

# A view that records the presenter's commands and reports a fixed camera.
struct RecordingView
    calls::Vector{Any}
end
BriareusGUI.view_command!(v::RecordingView, name::Symbol, args...; kwargs...) = (push!(v.calls, (name, args...)); nothing)
BriareusGUI.view_camera(::RecordingView) = (; eye = (0.0, -9.0, 0.0), lookat = (0.0, 0.0, 0.0), up = (0.0, 0.0, 1.0),
                                             ortho = true, turntable = false, fov = 40.0)

@testset "presenter: the command list (no window)" begin
    P = BriareusGUI
    @test allunique(P.COMMANDS) && length(P.COMMANDS) > 200
    @test all(n -> isdefined(P, n) && getfield(P, n) isa Function, P.COMMANDS)
    # every `br_*` function is a command, apart from two helpers of `br_node_menu`
    defined = filter(n -> startswith(String(n), "br_") && getfield(P, n) isa Function, names(P; all = true))
    @test issubset(P.COMMANDS, defined) && Set(setdiff(defined, P.COMMANDS)) == Set([:br_node_flags, :br_node_quads])
end

@testset "presenter: changes, commands, and the tick (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    # The log contains the first refresh in order. The last value of each property is the
    # shown value, and each model with rows has a rows change. A key that starts with "_"
    # is the presenter's private state, which the log omits.
    log = P.take_changes!(sh)
    props = Dict{String,Any}(c.key => c.value for c in log if c.kind === :property)
    public = Dict{String,Any}(k => v for (k, v) in sh.shown if !startswith(k, "_"))
    @test first(log).key == "diagCategory" && isequal(props, public) && startswith(sh.shown["title"], "Briareus | ")
    changed = Set(c.key for c in log if c.kind === :rows)
    @test changed == Set(k for (k, rows) in sh.rows if !isempty(rows)) && :treeModel in changed
    @test isempty(P.take_changes!(sh)) && all(k -> sh.rows[k] isa Vector{P._MODEL_ROWS[k]}, keys(P._MODEL_ROWS))

    # a command runs on the calling task's presenter, and does nothing without one
    before = copy(selected_ids(s.view))
    @test P.current_presenter() === nothing && P.br_select("comp:hohlraum_wall") === nothing &&
          selected_ids(s.view) == before && P.br_port_angles(0) == ["", ""]
    r = P.with_presenter(sh) do
        P.br_select("comp:hohlraum_wall")
        P.current_presenter()
    end
    @test r === sh && P.current_presenter() === nothing && "comp:hohlraum_wall" in selected_ids(s.view)
    # the command marks the domains, and the tick refreshes them
    @test sh.dirty[] != P._DIRTY_NONE && isempty(P.take_changes!(sh))
    @test P.tick!(sh) && sh.dirty[] == P._DIRTY_NONE && P.current_presenter() === nothing
    log = P.take_changes!(sh)
    @test any(c -> c.kind === :rows && c.key === :treeModel, log) && any(r -> r.selected, sh.rows[:treeModel])
    @test !P.tick!(sh) && isempty(P.take_changes!(sh))
    # a queued background update runs in the tick, with the presenter current
    seen = Ref{Any}(nothing)
    put!(sh.queue, () -> (seen[] = P.current_presenter()))
    P.tick!(sh)
    @test seen[] === sh

    # a request sets its property to the empty value first, so the same request reports again
    P.use_presenter!(sh)
    try
        P.request_popup("retune")
        @test [(c.key, c.value) for c in P.take_changes!(sh)] == [("popupRequest", "retune")]
        P.request_popup("retune")
        @test [(c.key, c.value) for c in P.take_changes!(sh)] == [("popupRequest", ""), ("popupRequest", "retune")]
        # `emit` receives each change immediately, and the log stays empty
        got = P.Change[]
        sh.emit = c -> push!(got, c)
        P.request_help("talis.tolerance")
        @test [(c.kind, c.key, c.value) for c in got] == [(:property, "helpRequest", "topic:talis.tolerance")] &&
              isempty(sh.changes)
        sh.emit = nothing

        # a rejected edit reports the row again, and a failing command reports the error
        P.br_add_window()
        P.tick!(sh)
        P.take_changes!(sh)
        n = length(sh.rows[:windowModel])
        P.br_edit_window(n, "z", "not a number")
        @test n > 0 && any(c -> c.kind === :row && c.key === :windowModel && c.value == n, P.take_changes!(sh))
        P.br_set_color("no such mode")
        @test sh.dirty[] == P._DIRTY_ALL && startswith(s.status[], "Error")

        # without a view, a view command does nothing and a camera command reports the missing camera
        s.status[] = ""
        P.br_fit_all()
        P.br_standard_view("top")
        @test s.status[] == "" && P.view_command!(nothing, :fit_all) === nothing && P.view_camera(nothing) === nothing
        @test s.view.camera[] === nothing
        P.br_cut_toward_view()
        @test startswith(s.status[], "Error")
        # the session's saved pose serves as the camera, with the 3D view's 30° field of view
        s.view.camera[] = (; eye = (9.0, 0.0, 0.0), lookat = (0.0, 0.0, 0.0), up = (0.0, 0.0, 1.0), ortho = false,
                           turntable = true)
        c = P._camera(sh)
        f, u = P._camera_frame(c)
        @test c.fov == 30.0 && collect(f) ≈ [-1, 0, 0] && collect(u) ≈ [0, 0, 1]
        s.status[] = ""
        P.br_cut_toward_view()
        @test s.status[] == "" && s.view.cutaway[] && s.view.cut_kind[] === :sector

        # a view receives the commands and supplies the camera
        v = RecordingView(Any[])
        sh.view = v
        P.br_fit_all()
        P.br_standard_view("top")
        P.br_projection(true)
        P.br_move_step("0.25")
        P.br_clear_sight()
        @test v.calls == Any[(:fit_all,), (:standard_view, :top), (:projection, true), (:clear_sight,)]
        @test sh.shown["moveStep"] == "0.25" && P._camera(sh).fov == 40.0
        P._refresh!(sh)
        @test sh.shown["ortho"] === true && sh.shown["turntable"] === false
        f, u = P._camera_frame(P._camera(sh))
        @test collect(f) ≈ [0, 1, 0] && collect(u) ≈ [0, 0, 1]

        # The triad: a property names the part that the selection can move, and the
        # commands take the part that a consumer's triad moves.
        P.br_select("comp:hohlraum_wall")
        P._refresh!(sh)
        @test sh.shown["triadSubject"] == "hohlraum"
        F = P.br_triad_frame("hohlraum")
        tf = triad_frame(s.target, part_index(s.target, :hohlraum))
        @test F[1:3] == collect(tf.origin) && F[4:12] == vec(collect(tf.R)) && isempty(P.br_triad_frame("nowhere"))
        P.br_select("")
        P._refresh!(sh)
        @test sh.shown["triadSubject"] == ""
        P.br_triad_move("hohlraum", "move", 3, 0.3)
        @test P.br_triad_frame("hohlraum")[1:3] ≈ F[1:3] + [0, 0, 0.3] && occursin("Moved hohlraum by +0.3 mm along z", s.status[])
        P.br_triad_move("hohlraum", "plane", 3, 0.1, -0.2)
        @test P.br_triad_frame("hohlraum")[1:3] ≈ F[1:3] + [0.1, -0.2, 0.3]
        P.br_triad_move("hohlraum", "spin", 3, 1.0)                   # logs the error
        @test occursin("no triad handle spin 3", s.status[])
        # A preview makes no edit. It returns the rigid move of the part's components,
        # with the text of the status line, and the reason when the design rejects the drag.
        P._refresh!(sh)
        parts0, status0, origin0 = s.target.parts[], s.status[], P.br_triad_frame("hohlraum")[1:3]
        pv = P.br_triad_preview("hohlraum", "move", 3, 0.25)
        @test pv["ok"] && pv["moved"] && pv["text"] == "+0.25 mm along z in the hohlraum frame" &&
              all(m -> isapprox(m["matrix"], [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0.25]; atol = 1e-12), pv["moves"]) &&
              issubset(["hohlraum_wall", "capsule"], reduce(vcat, [m["components"] for m in pv["moves"]]))
        @test s.target.parts[] === parts0 && s.status[] == status0 && P.br_triad_frame("hohlraum")[1:3] == origin0
        # the entry box of a handle sends text, which the session parses
        turn = P.br_triad_preview("hohlraum", "turn", 3, "90")
        @test turn["text"] == "+90° about z in the hohlraum frame" &&
              isapprox(turn["moves"][1]["matrix"][1:9], [0, 1, 0, -1, 0, 0, 0, 0, 1]; atol = 1e-12)
        still = P.br_triad_preview("hohlraum", "plane", 1, "0", 0)
        @test still["ok"] && !still["moved"] && isempty(still["moves"])
        bad = P.br_triad_preview("hohlraum", "move", 1, "half")
        @test !bad["ok"] && occursin("the move must be a number", bad["text"]) &&
              !P.br_triad_preview("nowhere", "move", 1, 0.1)["ok"]
        P.br_triad_move("hohlraum", "move", 3, "0.25")
        @test P.br_triad_frame("hohlraum")[1:3] ≈ origin0 + [0, 0, 0.25] && occursin("by +0.25 mm along z in the hohlraum frame", s.status[])
        # The triad axes choice applies to the drawn frame, preview, and move.
        @test sh.shown["triadAxes"] == 0 && sh.shown["triadAxesLabels"] == ["Part", "Parent frame", "Chamber"]
        P.br_triad_axes(2)
        @test sh.shown["triadAxes"] == 2 && P.br_triad_preview("hohlraum", "move", 1, 0.1)["text"] == "+0.1 mm along x in the chamber frame"
        P.br_triad_move("hohlraum", "move", 1, 0.1)
        @test occursin("by +0.1 mm along x in the chamber frame", s.status[])
        P.br_triad_axes(0)

        # a plot exported by name: the status reports the file, or the reason for none
        use_pulse_shape!(s; step = 3.0)
        csv = joinpath(mktempdir(), "pulses.csv")
        P.br_export_plot("time_chart", "file:///" * replace(csv, "\\" => "/"), "pulses")
        @test s.status[] == "Exported the time chart to pulses.csv" && readlines(csv)[4] == "series,axis,x,y"
        P.br_export_plot("corridor", joinpath(dirname(csv), "map.svg"))   # logs the error
        @test occursin("no keep-out map to export: show the map first", s.status[]) && !isfile(joinpath(dirname(csv), "map.svg"))
    finally
        P.use_presenter!(nothing)
    end
    @test P.current_presenter() === nothing
end

# Return the names of observable and `Ref{Any}` fields in `st` whose values differ from
# the same fields in `fresh`, a new state of the same type. Settings listed in `kept` and
# job start times are skipped.
function leftover_state(st, fresh, kept)
    bad = Symbol[]
    for f in fieldnames(typeof(st))
        (f in kept || f === :started) && continue
        o = getfield(st, f)
        (o isa BriareusGUI.Controllers.Observables.AbstractObservable || o isa Base.RefValue{Any}) || continue
        isequal(o[], getfield(fresh, f)[]) || push!(bad, f)
    end
    return bad
end

@testset "presenter: running calculations and their cancel commands (no window)" begin
    P = BriareusGUI
    q = Channel{Any}(Inf)
    s = DesignSession(resolution = :coarse, deliver = f -> put!(q, f))
    s.spawn[] = true
    sh = P.Presenter(s; queue = q)
    P.tick!(sh)
    @test isempty(sh.rows[:busyModel])
    # A drive build is one row with the build's start time, which a consumer counts from.
    t0 = time()
    P.with_presenter(() -> P.br_run_task("drive"), sh)
    P._refresh!(sh)
    row = only(sh.rows[:busyModel])
    @test (row.id, row.label, row.progress, row.cancel) == ("drive", "Drive", "", true)
    @test row.started == s.drive.started[] && t0 <= row.started <= time()
    # The status bar counts the elapsed time from the row's start time, so the pane text and
    # the tree detail contain no time.
    @test sh.shown["drivePending"] == "Computing the view factors…" && !haskey(sh.shown, "driveElapsed") &&
          !haskey(sh.shown, "tlElapsed")
    @test task_status(s, :drive) == (:busy, "Computing view factors…")
    # The cancel command discards the build: the worker's scenario does not arrive.
    P.with_presenter(() -> P.br_cancel_task("drive"), sh)
    @test !s.drive.building[] && s.drive.status[] == "Canceled"
    P._refresh!(sh)
    @test isempty(sh.rows[:busyModel]) && isempty(sh.busy_since)
    timedwait(() -> isready(q), 120)
    drain_until(() -> true, q)
    @test s.drive.scenario[] === nothing && s.drive.status[] == "Canceled"
    # A later build is not affected, and "Cancel running analyses" also cancels a build.
    build_scenario!(s)
    drain_until(() -> s.drive.result[] !== nothing, q)
    @test s.drive.scenario[] !== nothing
    # The drive of the starter needs no note, and the flux map has no reason to be empty.
    P._refresh!(sh)
    @test sh.shown["driveNotes"] == String[] && sh.shown["fluxMapEmpty"] == "" && sh.shown["driveBlocked"] == "" &&
          sh.shown["driveSurfaceMean"] == "" && occursin("TW delivered at 3ω", sh.shown["delivered"])
    build_scenario!(s)
    P.with_presenter(P.br_cancel_all, sh)
    @test !s.drive.building[] && s.drive.status[] == "Canceled"
    # A calculation without a recorded start time starts when its row first appears, and
    # the row has no cancel command.
    s.drive.retune_running[] = true
    P._refresh!(sh)
    row = only(sh.rows[:busyModel])
    @test (row.id, row.label, row.cancel) == ("retune", "Retune", false) && row.started == sh.busy_since["retune"]
    P._refresh!(sh)
    @test only(sh.rows[:busyModel]).started == row.started
    s.drive.retune_running[] = false
    P._refresh!(sh)
    @test isempty(sh.rows[:busyModel])
    # The Drive pane and the status bar also show a drive evaluation.
    s.drive.evaluating[] = true
    P._refresh!(sh)
    @test only(sh.rows[:busyModel]).label == "Drive evaluation" &&
          sh.shown["drivePending"] == "Evaluating the drive for the changed beams…"
    s.drive.evaluating[] = false
    P._refresh!(sh)
    @test isempty(sh.rows[:busyModel]) && sh.shown["drivePending"] == ""
    # The command reports an unknown calculation, and one that cannot be canceled, as errors.
    @test_logs (:error,) match_mode = :any P.with_presenter(() -> P.br_cancel_task("retune"), sh)
end

@testset "presenter: properties of several selected parts (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh))
    shown(k) = sh.shown[k]
    keys_shown() = [f.key for f in sh.rows[:partFieldModel]]
    field(key) = only(f for f in sh.rows[:partFieldModel] if f.key == key)
    # The element count and area of a part are taken from the built target.
    function built(names...)
        t = s.target.target[]
        es = reduce(vcat, (elements(t, n) for n in names))
        return length(es), sum(t.elem_area[es])
    end
    cmd(() -> P.br_add_part("rectangle"))
    cmd(() -> P.br_add_part("rectangle"))
    cmd(() -> P.br_add_part("sphere"))

    # One part: the first line gives the kind, element count, area, and exact surface, and
    # no setting is mixed.
    n, A = built(:sphere_1)
    @test shown("partSummary") == "Sphere, $n elements, $(BriareusGUI.@sprintf("%.4g", A)) mm², exact sphere surface"
    @test isempty(shown("partMixed")) && all(f -> f.placeholder == "", sh.rows[:partFieldModel])
    cmd(() -> P.br_select("part:rectangle_1"))
    cmd(() -> P.br_edit_part("x", "1.5"))
    n, A = built(:rectangle_1)
    @test shown("partSummary") == "Rectangle, $n elements, 1 mm²" && A ≈ 1

    # Two parts of one kind: a field with different values is empty and marked, and the
    # other fields show the shared value.
    cmd(() -> P.br_select_add("part:rectangle_2"))
    @test shown("partMixed") == ["x"] && (field("x").value, field("x").placeholder) == ("", "mixed")
    @test (field("y").value, field("y").placeholder) == ("0", "") && shown("partKind") == "Rectangle"
    # The pane's title is the selection size, and the first line sums the two parts.
    @test shown("selTitle") == "2 parts" && shown("partSummary") == "$(2n) elements, 2 mm²" && !shown("partHohlraum")
    # An edit of the marked field applies to both parts, which then share the value.
    cmd(() -> P.br_edit_part("x", "0.5"))
    @test isempty(shown("partMixed")) && field("x").value == "0.5" &&
          all(p -> p.values[:x] == 0.5, s.target.parts[][end-2:end-1])

    # A flag, the coordinates, and the inclusion that differ are listed by property.
    cmd(() -> P.br_select("part:rectangle_2"))
    cmd(() -> P.br_part_flag("two_sided", true))
    cmd(() -> P.br_part_coords(1))
    cmd(() -> P.br_node_include("part:rectangle_2", false))
    cmd(() -> P.br_select("part:rectangle_1"))
    cmd(() -> P.br_select_add("part:rectangle_2"))
    @test issetequal(shown("partMixed"), ["partTwoSided", "partCoords", "partInDrive", "partInChecks"])
    # The position fields of the two coordinate systems differ, so only z is shown, and the
    # excluded part still counts in the first line.
    @test !("x" in keys_shown()) && !("pos_r" in keys_shown()) && "z" in keys_shown()
    @test shown("partSummary") == "$(3n) elements, 3 mm²"
    # A command from a marked control applies to both parts.
    cmd(() -> P.br_part_flag("two_sided", true))
    cmd(() -> P.br_part_coords(0))
    # The drive box restores the excluded part to the drive only, and the checks box then
    # gives it its roles in the checks.
    cmd(() -> P.br_part_include("drive", true))
    @test shown("partMixed") == ["partInChecks"] && shown("partInDrive") && isempty(s.target.excluded[])
    cmd(() -> P.br_part_include("checks", true))
    @test isempty(shown("partMixed")) && shown("partTwoSided") && shown("partInDrive") && shown("partInChecks") &&
          "x" in keys_shown()
    # Without the drive, both parts stay in the target for the checks.
    cmd(() -> P.br_part_include("drive", false))
    @test !shown("partInDrive") && shown("partInChecks") && s.drive.omitted[] == Set([:rectangle_1, :rectangle_2]) &&
          isempty(s.target.excluded[])
    cmd(() -> P.br_part_include("drive", true))
    @test shown("partInDrive") && isempty(s.drive.omitted[])

    # Parts of different kinds show only the fields that both have, and a hohlraum in the
    # selection is reported.
    cmd(() -> P.br_select_add("part:sphere_1"))
    @test shown("partKind") == "" && !("r1" in keys_shown()) && issubset(["x", "albedo", "h"], keys_shown())
    @test shown("selTitle") == "3 parts" && !shown("partHohlraum")
    cmd(() -> P.br_select_add("part:hohlraum"))
    @test shown("partHohlraum") && shown("selTitle") == "4 parts"
    # A single selection shows the part's name as the title again.
    cmd(() -> P.br_select("part:hohlraum"))
    @test shown("partKind") == "Hohlraum" && shown("partHohlraum") && isempty(shown("partMixed")) &&
          shown("selTitle") == "hohlraum"
    # A hohlraum needs the drive, so the page shows the rejected request beside the check
    # boxes instead of at its bottom, and the status line repeats it.
    cmd(() -> P.br_part_include("drive", false))
    refusal = "The hohlraum part hohlraum cannot be in the clearance and TaLIS checks without the laser and " *
              "x-ray drive. Exclude it from checks before excluding it from the drive."
    @test shown("partIncludeError") == refusal && s.status[] == refusal && shown("targetError") == "" &&
          shown("partInDrive") && shown("partInChecks")
    # A change of the selection clears the message.
    cmd(() -> P.br_select("part:sphere_1"))
    @test shown("partIncludeError") == ""

    # An imported mesh with the element size 0 has an empty box, and the placeholder is
    # the square root of the mean element area of the built mesh.
    mktempdir() do dir
        stl = joinpath(dir, "plate.stl")
        write_stl(stl, rectangle_mesh(2.0, 1.0; nu = 1, nv = 1))
        cmd(() -> P.br_add_stl(stl))
        n, A = built(:mesh_1)
        h = field("h")
        @test A ≈ 2 && (h.value, h.placeholder) == ("", BriareusGUI.@sprintf("≈ %.3g", sqrt(A / n)))
        @test occursin("average element size", h.tip) && shown("partFile") == stl
        @test shown("partSummary") == "Mesh (STL file), $n elements, 2 mm²"
        # A part with a set element size shows the size, and a primitive shows 0.
        cmd(() -> P.br_edit_part("h", "0.4"))
        @test (field("h").value, field("h").placeholder) == ("0.4", "")
        cmd(() -> P.br_edit_part("h", "0"))
        cmd(() -> P.br_select_add("part:rectangle_1"))
        @test (field("h").value, field("h").placeholder) == ("0", "") && shown("partFile") == ""
    end
end

@testset "presenter: roles of several selected parts, and undo text (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh); record!(s))
    shown(k) = sh.shown[k]
    ts = s.target
    role(n) = part_role(ts.parts[][part_index(ts, n)])
    index(r) = findfirst(==(r), PART_ROLES) - 1
    three = (:rectangle_1, :rectangle_2, :sphere_1)
    cmd(() -> P.br_add_part("rectangle"))
    cmd(() -> P.br_add_part("rectangle"))
    cmd(() -> P.br_add_part("sphere"))
    cmd(() -> P.br_select("part:rectangle_1"))
    cmd(() -> P.br_select_add("part:rectangle_2"))
    cmd(() -> P.br_select_add("part:sphere_1"))
    ids = selected_ids(s.view)
    # The Role list offers every role except Observed, which one part at a time has.
    @test shown("partRoleAllowed") == [r !== :observed for r in PART_ROLES]
    # A role applies to every selected part as a single undoable edit, and the selection stays.
    cmd(() -> P.br_part_role(index(:wall)))
    @test all(n -> role(n) === :wall, three) && selected_ids(s.view) == ids &&
          s.status[] == "rectangle_1, rectangle_2, and sphere_1: wall (re-emitting cavity surface)"
    # The model tree shows each part's role.
    detail(n) = only(r.detail for r in model_tree(s; all_rows = true) if r.id == "part:$n")
    @test all(n -> detail(n) == "wall", three)
    @test undo!(s) && all(n -> role(n) === :none, three) && s.status[] == "Undid a change to the parts"
    @test all(n -> detail(n) == "", three)
    @test redo!(s) && all(n -> role(n) === :wall, three) && s.status[] == "Redid a change to the parts"
    # Different roles show the mixed placeholder.
    cmd(() -> P.br_select("part:rectangle_1"))
    cmd(() -> P.br_part_role(index(:foil)))
    @test shown("partRoleAllowed") == fill(true, length(PART_ROLES))
    foreach(id -> cmd(() -> P.br_select_add(id)), ids[2:end])
    @test "partRole" in shown("partMixed")
    # Observed is rejected for several parts, and so is a role that one part cannot take.
    cmd(() -> P.br_part_role(index(:observed)))
    @test role(:rectangle_1) === :foil && role(:sphere_1) === :wall && startswith(s.status[], "Only one part can be observed")
    cmd(() -> P.br_part_role(index(:foil)))
    @test role(:sphere_1) === :wall && role(:rectangle_2) === :wall &&
          s.status[] == "No roles changed because sphere_1 cannot take that role: a backlighter foil must be a rectangle, disk, cylinder, or mesh."
    # The status line reports the part that loses the observed role.
    cmd(() -> P.br_select("part:sphere_1"))
    cmd(() -> P.br_part_role(index(:observed)))
    @test observed_name(ts) === :sphere_1 &&
          s.status[] == "sphere_1: observed (x-ray drive on a capsule or face); capsule lost the observed role"
    @test detail(:sphere_1) == "observed" && detail(:capsule) == ""
    # A view setting undone is reported as a view change.
    cmd(() -> P.br_set_grouping("quad"))
    # The Edit menu describes the step after the edit is recorded, as a window records
    # each edit.
    record!(s)
    P._refresh!(sh)
    @test sh.shown["undoLabel"] == "Undo view change (beam table rows)" && sh.shown["redoLabel"] == "Redo"
    @test undo!(s) && s.status[] == "Undid a view change (beam table rows)"
    record!(s)
    P._refresh!(sh)
    @test sh.shown["redoLabel"] == "Redo view change (beam table rows)"
end

@testset "presenter: the measured geometry of a part (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh))
    geometry() = Dict(zip(sh.shown["partGeometryLabels"], sh.shown["partGeometryValues"]))
    numbers(text, sep) = parse.(Float64, split(replace(chopsuffix(text, " mm"), "(" => "", ")" => "", "−" => "-"), sep))
    # A disk: the bounding box of its built mesh in chamber coordinates, and the radius,
    # center, and normal of its exact surface.
    cmd(() -> P.br_add_part("disk"))
    cmd(() -> P.br_edit_part("z", "5"))
    cmd(() -> P.br_edit_part("r1", "2"))
    c = only(c for c in s.target.target[].components if c.part === :disk_1)
    lo = reduce((a, b) -> min.(a, b), c.mesh.vertices)
    hi = reduce((a, b) -> max.(a, b), c.mesh.vertices)
    g = geometry()
    @test sh.shown["partGeometryLabels"] == ["Center (TCC)", "Size (x, y, z)", "Disk radius", "Disk center", "Disk normal"]
    @test isapprox(numbers(g["Center (TCC)"], ", "), (lo + hi) / 2; atol = 1e-4) &&
          isapprox(numbers(g["Size (x, y, z)"], " × "), hi - lo; atol = 1e-4)
    # Positions and sizes print with three decimals in mm, as the hover readout does.
    @test g["Disk radius"] == "2.000 mm" && g["Disk center"] == "(0.000, 0.000, 5.000) mm"
    @test occursin(r"^\(−?\d+\.\d{3}, −?\d+\.\d{3}, −?\d+\.\d{3}\) mm$", g["Center (TCC)"]) &&
          occursin(r"^\d+\.\d{3} × \d+\.\d{3} × \d+\.\d{3} mm$", g["Size (x, y, z)"])
    @test isapprox(sum(abs2, numbers(g["Disk normal"], ", ")), 1; atol = 1e-3)
    # A cylinder: its radius and its length along the axis.
    cmd(() -> P.br_add_part("cylinder"))
    p = s.target.parts[][part_index(s.target, :cylinder_1)]
    g = geometry()
    @test g["Cylinder radius"] == P._mm(p.values[:r1]) * " mm" && g["Cylinder length"] == P._mm(p.values[:length]) * " mm"
    # Several selected parts have no Geometry section.
    cmd(() -> P.br_select_add("part:disk_1"))
    @test isempty(sh.shown["partGeometryLabels"]) && isempty(sh.shown["partGeometryValues"])
end

@testset "presenter: status lines for part edits that affect the drive (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh))
    build_scenario!(s)
    # The laser power table sums its small rows (parts, pieces, and outside faces) as
    # surfaces.
    rows = power_rows(s.drive.result[].evaluation; minor = 0.2)
    @test count(r -> occursin(r"^\d+ surfaces < 20\.0%$", r.name), rows) == 1
    cap = first(p.name for p in s.target.parts[] if p.kind === :sphere)
    cmd(() -> P.br_select("part:$cap"))
    # The capsule has the observed role, so its film setting applies only to a cavity
    # selection. Without the drive's cavity, the setting does not change the drive, and
    # the status line reports only the part and the setting.
    cmd(() -> P.br_part_film(true))
    @test s.status[] == "$cap: translucent film" && !drive_stale(s)
    # A flag that rebuilds the target makes the drive out of date, and the status line
    # reports that state.
    cmd(() -> P.br_part_flag("inward", true))
    @test s.status[] == "$cap: radiating side flipped (inside or back). Drive is out of date; compute again." &&
          drive_stale(s)
    # A field edit that changes the geometry of a computed drive reports the new value.
    build_scenario!(s)
    cmd(() -> P.br_edit_part("r1", "0.8"))
    @test s.status[] == "$cap: Radius 0.8 mm. Drive is out of date; compute again."
end

@testset "presenter: titles and frames in the default design (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    cmd(f) = (P.with_presenter(f, sh); P._refresh!(sh))
    # Each cone spans both hemispheres, and its beams aim in the frames of the entrance holes
    # that face them. The Frame column shows those frames as "facing LEH".
    cmd(() -> P.br_set_grouping("group"))
    @test all(r -> r.frame == "hohlraum ▸ facing LEH" && startswith(r.frameTip, "Upper-hemisphere beams"),
              sh.rows[:beamModel])
    # A hohlraum piece's title uses the model tree's label, after the part's name.
    cmd(() -> P.br_select(component_id(s.target, :hohlraum_cap_bottom)))
    @test sh.shown["selTitle"] == "hohlraum ▸ Bottom cap"
end

@testset "presenter: a new target on another facility clears every previous result (no window)" begin
    P = BriareusGUI
    C = BriareusGUI.Controllers
    s = DesignSession(resolution = :coarse)
    layers = scene_layers(s)
    sh = P.Presenter(s)
    # Every analysis is run on a NIF hohlraum, and overlays and display modes are set.
    build_scenario!(s)
    set_color!(s, :laser)
    @test scene_layer(layers, :coloring).mode === :laser
    s.status[] = "an older message"
    start_clearance!(s; spawn = false)
    # The finished check and the exported report appear in the status line.
    @test s.status[] == "Clearance check done: " * review_brief(s.review)
    csv = joinpath(mktempdir(), "clearance.csv")
    P.with_presenter(() -> P.br_rv_export(csv), sh)
    @test isfile(csv) && s.status[] == "Wrote the clearance report to clearance.csv"
    start_talis!(s; spawn = false)
    # The tabs list the results in groups. Every TaLIS check is under one finding row, a
    # finding on several components is followed by one row per component, and every
    # clearance row is under one component group.
    P.tick!(sh)
    frows, crows = sh.rows[:findingModel], sh.rows[:talisModel]
    @test !isempty(frows) && all(r -> 0 <= r.finding < length(frows) && frows[r.finding+1].leaf, crows)
    @test all(k -> !frows[k].leaf || frows[k].checks == count(r -> r.finding == k - 1, crows), eachindex(frows))
    below(k) = (n = findnext(j -> frows[j].level == 0, eachindex(frows), k + 1);
                (k+1):(something(n, length(frows) + 1)-1))
    @test all(k -> frows[k].leaf ? isempty(below(k)) : sum(j -> frows[j].checks, below(k)) == frows[k].checks,
              [k for k in eachindex(frows) if frows[k].level == 0])
    @test sh.shown["tlBrief"] == talis_brief(s.talis) && allunique([r.key for r in frows])
    grows, prows = sh.rows[:clearGroupModel], sh.rows[:clearModel]
    @test sum(g -> g.pairs, grows) == length(prows) &&
          all(r -> grows[r.group+1].status == r.status && grows[r.group+1].component == r.component, prows)
    # A group that fails or needs review gives the threshold that set its status. The
    # component rows of a 1ω management finding give the reflected share of the 1ω light.
    @test [g.reason for g in grows] == [clearance_reason(s.review, f) for f in C.clearance_findings(s.review)]
    @test all(g -> g.status == "pass" || occursin(" threshold of ", g.reason), grows)
    fs = [f for f in talis_findings(s.talis) for _ in (length(f.parts) == 1 ? (1:1) : (0:length(f.parts)))]
    noted = [k for k in eachindex(frows) if frows[k].level == 1 && fs[k].rule === :management_1w && fs[k].status !== :pass]
    @test all(k -> occursin(r"^(Up to \d+\.\d|Less than 0\.1)% of a beam's 1ω light reflects toward an open quad\.$", frows[k].reason) &&
                   !startswith(frows[k].reason, "Up to 0.0%"), noted)
    @test all(k -> frows[k].reason == "", [k for k in eachindex(frows) if frows[k].level == 1 && !(k in noted)])
    # A link in a group selects its beams or its component in the model tree.
    P.with_presenter(() -> P.br_rv_select(0, "beams"), sh)
    @test all(startswith("beam:"), selected_ids(s.view)) &&
          length(selected_ids(s.view)) == length(unique(r.beam for r in prows if r.group == 0))
    P.with_presenter(() -> P.br_rv_select(0, "component"), sh)
    @test selected_ids(s.view) == [component_id(s.target, C.clearance_findings(s.review)[1].component)]
    wide = findfirst(r -> !r.onePart, frows)
    one = findfirst(r -> r.onePart, frows)
    P.with_presenter(() -> (P.br_tl_select(one - 1, "component"); P.br_tl_select(wide - 1, "component")), sh)
    @test first(selection_kind(s.view.selection[])) in (:comp, :part, :window)     # the second call selects nothing
    P.with_presenter(() -> P.br_tl_select(wide - 1, "beams"), sh)
    @test all(startswith("beam:"), selected_ids(s.view)) &&
          length(selected_ids(s.view)) == length(unique(r.beam for r in crows if r.finding + 1 in below(wide)))
    use_pulse_shape!(s; step = 3.0)
    start_history!(s)
    show_corridor!(s, true)
    start_roe!(s)
    set_sweep!(s.sweep; subject = :hohlraum, frame = :hohlraum)
    s.sweep.status[] = "done: 16 fail"
    s.drive.films[] = Set([:capsule])
    s.view.beams[] = :volumes
    set_review_view!(s.review, :talis)
    show_sight!(layers, "nif_dante1")
    @test s.review.report[] !== nothing && s.talis.report[] !== nothing && s.time.history[] !== nothing &&
          s.corridor.map[] !== nothing && s.roe.report[] !== nothing && layers.sight[] !== nothing
    P.with_presenter(() -> P.br_new_target("foil"), sh)
    P.tick!(sh)
    @test s.beams.facility[] === :omega && s.time.pulses[] === nothing

    # After the new target, every result and display mode matches a new session. Analysis
    # settings are unchanged.
    kept = Dict(DriveState => (:field, :spot_radius, :side, :beam_model, :profile, :unconverted_ratio),
                OptimizeState => (:by, :fields, :deltas, :objective, :weights, :hold_drive, :keepout, :keepout_min,
                                  :capsule_keepout, :capsule_min, :spill, :uniformity, :iterations, :max_evaluations),
                ReviewState => (:targets, :hardware, :transparent, :walls, :peak_fraction, :wings, :errors, :quality,
                                :known),
                TaLISState => (:capture, :hardware, :diagnostics, :tolerance, :pivot, :pivot_point, :omega1, :tight,
                               :hide_curved, :known),
                SweepState => (:axis, :start, :stop, :step, :clearance, :los, :los_theta, :los_phi, :capture, :optimize,
                               :quality),
                TimeState => (:diagnostics, :catalog, :embedded, :issues, :prepulse, :threshold),
                CorridorState => (:surface, :radius, :point, :normal, :extent, :shadows),
                ROEState => (),
                C.ViewState => C._WINDOW_VIEW_FIELDS)
    states = (s.drive, s.optimize, s.review, s.talis, s.sweep, s.time, s.corridor, s.roe, s.view)
    fresh(st) = st isa C.ViewState ? C.ViewState(; cut_components = C.default_cut(s.target)) : typeof(st)()
    @test all(st -> isempty(leftover_state(st, fresh(st), kept[typeof(st)])), states)
    # The TaLIS pane is not listed, the time bar has no history, and the color mode is
    # :component, so the toolbar label matches the drawn mesh.
    @test sh.shown["analyses"] == ["drive", "optimize", "clearance", "sweep"]
    @test sh.shown["colorBy"] == "component" && sh.shown["beamStyle"] == "rays" && !sh.shown["timeHasHistory"]
    @test scene_layer(layers, :coloring).mode === :component && isempty(scene_layer(layers, :corridor).triangles.positions)
    @test layers.sight[] === nothing && scene_layer(layers, :sight).id === nothing

    # When a drive field is chosen and the target has no drive, the body is drawn in
    # component colors, and the coloring layer's mode is :component.
    build_scenario!(s)
    set_color!(s, :incident)
    @test scene_layer(layers, :coloring).mode === :incident
    @test edit_mesh!(s.target, :h, "0.71")
    @test s.view.color[] === :incident && scene_layer(layers, :coloring).mode === :component
end

# A grouped cell whose quads differ shows no number, and its tooltip gives the range. An
# edit still sets every quad, and the status line gives the count and the previous range.
@testset "presenter: grouped beam values that differ (no window)" begin
    P = BriareusGUI
    C = BriareusGUI.Controllers
    @test P._fix(-1e-9) == "0.000" && P._fix(-0.0004) == "0.000" && P._fix(-0.0006) == "-0.001" && P._fix(2.5) == "2.500"
    # Lengths that differ by a few micrometers count as one value, and powers do not.
    @test P._spread_tip(:phi, [-0.001, 0.002, 0.0], :quad) == ""
    @test P._spread_tip(:phi, [-0.004, 0.004], :quad) == "2 values from -0.004 to 0.004 mm among 2 quads"
    @test P._spread_tip(:power, [1.0, 1.001], :quad) != ""
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    bt = s.beams
    P.use_presenter!(sh)
    try
        k = findfirst(r -> r.key == "outer44", beam_rows(bt))
        mem = beam_rows(bt)[k].members
        row() = only(r for r in sh.rows[:beamModel] if r.key == "outer44")
        @test all(isempty, row().spread) && row().z != ""
        @test !any(r -> any(==("-0.000"), (r.z, r.r, r.phiOffset, r.defocus)), sh.rows[:beamModel])
        # One quad aimed at z = 0 makes the cone's aim z mixed.
        @test edit_beam_set!(bt, mem[1:1], :z, "0")
        P.tick!(sh)
        hi = maximum(C.unit_values(bt, mem; mirror = true).z)
        n = length(mem)
        @test row().z == "" && row().spread[1] == "2 values from 0.000 to $(P._fix(hi)) mm among $n quads"
        @test row().spread[2:end] == fill("", 4)
        P.br_edit_beam(k, "z", "5.2")
        P.tick!(sh)
        @test s.status[] == "Set aim z of $n quads in group outer44 to 5.200 mm (previously 0.000 to $(P._fix(hi)) mm)"
        @test all(i -> abs(bt.beams[][i].aim[3]) ≈ 5.2, mem) && row().z == "5.200" && all(isempty, row().spread)
        P.br_edit_beam(k, "defocus", "0.5")
        P.tick!(sh)
        @test s.status[] == "Set defocus of $n quads in group outer44 to 0.500 mm"
        # The group's page follows the same rule, for the aim point as well.
        P.br_select("group:outer44")
        @test edit_beam_set!(bt, mem[1:1], :defocus, "-2")
        P.tick!(sh)
        @test sh.shown["bn_defocus"] == "" && sh.shown["bnSpread"][4] == "2 values from -2.000 to 0.500 mm among $n quads"
        # The cone aims on the axis, so the chamber aim x is shared and the aim z differs
        # between the hemispheres.
        @test sh.shown["bn_z"] == "5.200" && sh.shown["bn_aim_x"] == "0.000" && isempty(sh.shown["bnSpread"][6])
        @test sh.shown["bn_aim_z"] == "" && sh.shown["bnSpread"][8] == "2 values from -5.200 to 5.200 mm among $n quads"
        P.br_edit_node("defocus", "0")
        P.tick!(sh)
        @test s.status[] == "Set defocus of $n quads in group outer44 to 0.000 mm (previously -2.000 to 0.500 mm)"
        @test sh.shown["bn_defocus"] == "0.000" && isempty(sh.shown["bnSpread"][4])
        # A quad row is one unit, whatever its beams' aims.
        P.br_set_grouping("quad")
        P.tick!(sh)
        @test all(r -> all(isempty, r.spread), sh.rows[:beamModel])
        P.br_edit_beam(1, "power", "6")
        P.tick!(sh)
        @test s.status[] == "Set power of $(bt.beams[][1].quad) to 6 TW per quad"
    finally
        P.use_presenter!(nothing)
    end
end

# The status line reports a preset that replaced imported beams, and the beam node menu
# shows one group's beams and then every beam.
@testset "presenter: a preset over imported beams (no window)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    P.use_presenter!(sh)
    try
        set_beams!(s.beams, preset_beams(:nif_beams))
        P.tick!(sh)
        @test sh.shown["preset"] == "custom" && !("custom" in sh.shown["presetKeys"])
        P.br_load_preset("nif_quads")
        P.tick!(sh)
        @test s.status[] == "Replaced 192 imported beams with NIF quads (48) (undo to restore)."
        @test sh.shown["preset"] == "nif_quads" && length(s.beams.beams[]) == 48
        P.br_load_preset("nif_beams")
        @test s.status[] == "Loaded NIF beams (192)"
        # Show only one group's beams, then every beam again.
        P.br_show_only_beams("group:inner23")
        P.tick!(sh)
        drawn = [beam_drawn(s.view, b.name, 3) for b in s.beams.beams[]]
        @test drawn == [b.group === :inner23 for b in s.beams.beams[]]
        @test startswith(s.status[], "Drawing $(count(drawn)) beams and hiding the other $(192 - count(drawn))")
        P.br_show_only_beams("beams")
        @test all(b -> beam_drawn(s.view, b.name, 3), s.beams.beams[]) && s.status[] == "Drawing all 192 beams"
    finally
        P.use_presenter!(nothing)
    end
end

@testset "presenter: edit errors are plain sentences (no window)" begin
    P = BriareusGUI
    C = BriareusGUI.Controllers
    # The exception type is removed from the message, and only the first line is kept.
    @test C._errmsg(ArgumentError("power must be a number")) == "power must be a number"
    @test C._errmsg(ErrorException("first line\nsecond line")) == "first line"
    @test C._errmsg(DimensionMismatch("sizes differ")) == "sizes differ"
    @test P.user_error("cylinder_1: the radius must be positive", ["cylinder_1"]) == "The radius must be positive."
    @test P.user_error("cylinder_1: the radius must be positive") == "Cylinder_1: the radius must be positive."
    @test P.user_error("") == "" && P.user_error("Done.") == "Done."

    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    P.use_presenter!(sh)
    try
        # The error is set by a rejected beam table edit and cleared when the table is regrouped.
        P.br_edit_beam(1, "power", "abc")
        P.tick!(sh)
        @test sh.shown["beamsError"] == "Power must be a number."
        P.br_edit_beam(1, "power", "-5")
        P.tick!(sh)
        @test sh.shown["beamsError"] == "Power must not be negative."
        P.br_set_grouping(s.beams.by[] === :quad ? "beam" : "quad")
        P.tick!(sh)
        @test sh.shown["beamsError"] == ""
        # The part name is removed from a rejected part edit's error, because the error is
        # shown beside the selected part's field.
        @test add_part!(s.target, :cylinder)
        P.br_select("part:cylinder_1")
        P.br_edit_part("r1", "-1")
        P.tick!(sh)
        @test sh.shown["targetError"] == "The radius must be positive."
    finally
        P.use_presenter!(nothing)
    end
end

@testset "presenter: the part lists of the CAD steps (no window)" begin
    P = BriareusGUI
    s = DesignSession(starter = :none, resolution = :coarse)
    sh = P.Presenter(s)
    mktempdir() do dir
        stl = joinpath(dir, "plate.stl")
        write_stl(stl, rectangle_mesh(2.0, 1.0; nu = 1, nv = 1))
        P.with_presenter(() -> P.br_add_stl(stl), sh)
        # Step 1 lists the CAD parts as items that select their part, without a text table.
        r = P.with_presenter(() -> P.br_cad_prep(0), sh)
        item = only(r["items"])
        @test r["text"] == "" && isempty(r["rows"]) &&
              item["name"] == "mesh_1" && item["id"] == "part:mesh_1" && item["detail"] == "plate.stl, 2 facets, 1 piece"
        # Step 3 lists the parts with a role and the surfaces fitted to each.
        @test set_part_role!(s.target, part_index(s.target, :mesh_1), :foil)
        r = P.with_presenter(() -> P.br_cad_prep(2), sh)
        @test r["text"] == "" && startswith(only(r["items"])["detail"], "foil: cylinders 0, cones 0, spheres 0, tori 0")
    end
end
