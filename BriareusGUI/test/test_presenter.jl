# This file tests the presenter without a window: the change log, the commands on the
# calling task's presenter, the view commands, and the tick.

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
        @test sh.dirty[] == P._DIRTY_ALL && startswith(s.status[], "error")

        # without a view, a view command does nothing and a camera command reports the missing camera
        s.status[] = ""
        P.br_fit_all()
        P.br_standard_view("top")
        @test s.status[] == "" && P.view_command!(nothing, :fit_all) === nothing && P.view_camera(nothing) === nothing
        @test s.view.camera[] === nothing
        P.br_cut_toward_view()
        @test startswith(s.status[], "error")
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
        @test P.br_triad_frame("hohlraum")[1:3] ≈ F[1:3] + [0, 0, 0.3] && occursin("moved hohlraum by +0.3 mm along z", s.status[])
        P.br_triad_move("hohlraum", "plane", 3, 0.1, -0.2)
        @test P.br_triad_frame("hohlraum")[1:3] ≈ F[1:3] + [0.1, -0.2, 0.3]
        P.br_triad_move("hohlraum", "spin", 3, 1.0)                   # logs the error
        @test occursin("no triad handle spin 3", s.status[])
        # A preview makes no edit. It returns the rigid move of the part's components,
        # with the text of the status line, and the reason when the design rejects the drag.
        P._refresh!(sh)
        parts0, status0, origin0 = s.target.parts[], s.status[], P.br_triad_frame("hohlraum")[1:3]
        pv = P.br_triad_preview("hohlraum", "move", 3, 0.25)
        @test pv["ok"] && pv["moved"] && pv["text"] == "+0.25 mm along z of hohlraum" &&
              all(m -> isapprox(m["matrix"], [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0.25]; atol = 1e-12), pv["moves"]) &&
              issubset(["hohlraum_wall", "capsule"], reduce(vcat, [m["components"] for m in pv["moves"]]))
        @test s.target.parts[] === parts0 && s.status[] == status0 && P.br_triad_frame("hohlraum")[1:3] == origin0
        # the entry box of a handle sends text, which the session parses
        turn = P.br_triad_preview("hohlraum", "turn", 3, "90")
        @test turn["text"] == "+90° about z of hohlraum" &&
              isapprox(turn["moves"][1]["matrix"][1:9], [0, 1, 0, -1, 0, 0, 0, 0, 1]; atol = 1e-12)
        still = P.br_triad_preview("hohlraum", "plane", 1, "0", 0)
        @test still["ok"] && !still["moved"] && isempty(still["moves"])
        bad = P.br_triad_preview("hohlraum", "move", 1, "half")
        @test !bad["ok"] && occursin("the move must be a number", bad["text"]) &&
              !P.br_triad_preview("nowhere", "move", 1, 0.1)["ok"]
        P.br_triad_move("hohlraum", "move", 3, "0.25")
        @test P.br_triad_frame("hohlraum")[1:3] ≈ origin0 + [0, 0, 0.25] && occursin("by +0.25 mm along z of hohlraum", s.status[])
        # The triad axes choice applies to the drawn frame, the preview, and the move.
        @test sh.shown["triadAxes"] == 0 && sh.shown["triadAxesLabels"] == ["Part", "Placed in", "Chamber"]
        P.br_triad_axes(2)
        @test sh.shown["triadAxes"] == 2 && P.br_triad_preview("hohlraum", "move", 1, 0.1)["text"] == "+0.1 mm along x of tcc"
        P.br_triad_move("hohlraum", "move", 1, 0.1)
        @test occursin("by +0.1 mm along x of tcc", s.status[])
        P.br_triad_axes(0)

        # a plot exported by name: the status reports the file, or the reason for none
        use_pulse_shape!(s; step = 3.0)
        csv = joinpath(mktempdir(), "pulses.csv")
        P.br_export_plot("time_chart", "file:///" * replace(csv, "\\" => "/"), "pulses")
        @test s.status[] == "exported the time chart to pulses.csv" && readlines(csv)[4] == "series,axis,x,y"
        P.br_export_plot("corridor", joinpath(dirname(csv), "map.svg"))   # logs the error
        @test occursin("no keep-out map to export: show the map first", s.status[]) && !isfile(joinpath(dirname(csv), "map.svg"))
    finally
        P.use_presenter!(nothing)
    end
    @test P.current_presenter() === nothing
end
