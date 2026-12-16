# Session files and undo/redo (no GL).

using LinearAlgebra: norm

@testset "session files (no GL)" begin
    s = DesignSession(resolution = :coarse)
    # a design touching every part of the state
    edit_part!(s.target, 1, :length, "10.4")
    add_window!(s.target; phi = 40.0, width = 1.5)
    set_window_open!(s.target, 1, true)
    add_part!(s.target, :disk; z = 7.5)
    edit_part!(s.target, part_index(s.target, :disk_1), :theta, "20")
    split_quad!(s.beams, "Q31T")
    set_cluster!(s.beams, findall(b -> b.group === :inner23, s.beams.beams[]), :backlighter)
    edit_beam_set!(s.beams, findall(==(:backlighter), s.beams.cluster[]), :z, "3.4")
    set_enabled!(s.beams, 3, false; by = :beam)
    s.optimize.iterations[] = 37
    s.optimize.weights[] = Dict(2 => 1.0, 4 => 0.5)
    s.optimize.fields[] = [:z, :r, :power]
    s.review.peak_fraction[] = 3e-4
    s.talis.tolerance[] = 0.7
    s.talis.incidence_power[] = 0.02
    s.talis.incidence_area[] = 0.1
    s.drive.spot_radius[] = 0.6
    s.view.beams[] = :volumes
    set_display!(s.view, :capsule, :invisible)
    path = joinpath(mktempdir(), "design.briar.toml")
    save_session(path, s)
    @test occursin("BriareusGUI session", read(path, String))

    # A fresh session restored from the file has an identical design.
    s2 = DesignSession()
    load_session!(s2, path)
    @test session_state(s2) == session_state(s)
    @test s2.view.omega1_contour[] === :nominal                   # a choice of the window, not saved
    @test s2.beams.beams[] == s.beams.beams[]                # ports and aims exact
    @test s2.beams.enabled[] == s.beams.enabled[] && s2.beams.cluster[] == s.beams.cluster[]
    @test hohlraum_windows(s2.target) == hohlraum_windows(s.target) && s2.target.mesh[] == s.target.mesh[]
    @test [p.values for p in s2.target.parts[]] == [p.values for p in s.target.parts[]]
    @test nelements(s2.target.target[]) == nelements(s.target.target[])
    @test s2.optimize.weights[] == Dict(2 => 1.0, 4 => 0.5) && s2.optimize.iterations[] == 37
    @test s2.talis.incidence_power[] == 0.02 && s2.talis.incidence_area[] == 0.1
    @test s2.view.beams[] === :volumes && display_mode(s2.view, :capsule) === :invisible
    @test count(b -> b.quad == "Q31T", s2.beams.beams[]) == 4    # the split quad
    @test !can_undo(s2)                                          # history starts at the load
    # Results are not saved, so the drive is computed again.
    @test s2.drive.scenario[] === nothing

    # other files are refused
    bad = joinpath(mktempdir(), "other.toml")
    write(bad, "format = \"something else\"\n")
    @test_throws ArgumentError load_session!(DesignSession(resolution = :coarse), bad)
    # Only the current schema loads: the error names the version found and the one supported.
    refused(v) = "session version $v is not supported: this program loads version $(Controllers.SESSION_VERSION) only"
    for v in (99, Controllers.SESSION_VERSION - 1)
        write(bad, "format = \"BriareusGUI session\"\nversion = $v\n")
        @test_throws ArgumentError(refused(v)) load_session!(DesignSession(resolution = :coarse), bad)
    end
    write(bad, "format = \"BriareusGUI session\"\n")
    @test_throws ArgumentError(refused("none")) load_session!(DesignSession(resolution = :coarse), bad)
    old = session_state(s)
    old["version"] = Controllers.SESSION_VERSION - 1
    @test_throws ArgumentError(refused(Controllers.SESSION_VERSION - 1)) restore!(s2, old)
    @test session_state(s2) == session_state(s)                   # refused before anything is set
end

# A session file of the current schema, kept in the repository: the current code loads it
# as the design it was saved from, and saves that design as the same file. A change of
# session-file contents fails this test until the version and the file change with it.
include("session_fixture.jl")

@testset "the session file of the current schema (no GL)" begin
    file = joinpath(@__DIR__, "data", "session_v$(Controllers.SESSION_VERSION).briar.toml")
    saved = TOML.parsefile(file)
    @test saved["version"] == Controllers.SESSION_VERSION
    s = _fixture_design()
    f = joinpath(mktempdir(), "again.briar.toml")
    save_session(f, s)
    @test _same_state(TOML.parsefile(f), saved)
    s2 = DesignSession(starter = :none, resolution = :coarse)
    load_session!(s2, file)
    @test _same_state(session_state(s2), session_state(s))
    ts, bt = s2.target, s2.beams
    @test [p.name for p in ts.parts[]] == [:hohlraum, :capsule, :frame_1, :shield, :mount]
    @test only(ts.parts[][1].windows).phi == 60 && ts.parts[][1].values[:leh_closure] == 1
    @test ts.parts[][4].frame === Symbol("hohlraum.leh_top") && ts.parts[][4].assembly === :mount &&
          :shield in ts.excluded[]
    @test piece_role(ts.parts[][1], :cap_bottom) === :none
    @test bt.aim_frame[] == [:tcc, :tcc, Symbol("hohlraum.leh_bottom"), Symbol("hohlraum.leh_bottom")]
    @test bt.enabled[] == [true, true, true, false] && bt.unconverted[][2] == (true, false)
    @test all(i -> isapprox(bt.beams[][i].aim, to_chamber(bt.frames[][bt.aim_frame[][i]], bt.aim_local[][i]); atol = 1e-12),
              eachindex(bt.beams[]))
    @test s2.drive.beam_model[] === :visrad && s2.drive.cavity[] && s2.drive.films[] == Set([:hohlraum_window_1])
    @test s2.time.pulses[].kind === :shape && s2.time.chart[] === :energy && isempty(s2.time.diagnostics[])
    @test s2.sweep.subject[] === :shield && s2.sweep.step[] == 0.25 && s2.sweep.los[]
    @test s2.view.cut_kind[] === :plane && :frame_1 in s2.view.triads[] && s2.view.camera[].ortho
    @test nelements(ts.target[]) == nelements(s.target.target[]) && !can_undo(s2)
end

# The window state as the user left it (the camera, drive view, and Time chart) is saved
# with the session and restored, and it is never an undo step.
@testset "the window saved with the session (no GL)" begin
    s = DesignSession(resolution = :coarse)
    reset_history!(s)
    pose = (; eye = (12.5, -3.25, 6.0), lookat = (0.0, 0.5, 1.0), up = (0.0, 0.0, 1.0), ortho = true,
            turntable = false)
    s.view.camera[] = pose
    req = (; direction = Briareus.Vec3(0.0, 1.0, 0.0), up = Briareus.Vec3(0.0, 0.0, 1.0),
           center = Briareus.Vec3(0.0, 0.0, 0.5), width = 6.0, nx = 64)
    s.drive.image_request[] = req
    set_view!(s.drive, :image)
    set_chart!(s.time, :energy)
    @test !record!(s) && !can_undo(s)                       # not edits
    path = joinpath(mktempdir(), "window.briar")
    save_session(path, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, path)
    @test s2.view.camera[] == pose && s2.drive.view[] === :image && s2.drive.image_request[] == req
    @test s2.time.chart[] === :energy && !can_undo(s2)
    st = session_state(s2)
    @test st["version"] == Controllers.SESSION_VERSION == 16 && st == session_state(s)
    # an undo takes back the edit and leaves the window as it is
    edit_part!(s2.target, 1, :length, "10.6")
    record!(s2)
    pose2 = merge(pose, (; eye = (1.0, 2.0, 3.0)))
    s2.view.camera[] = pose2
    set_view!(s2.drive, :map)
    @test !record!(s2)
    @test undo!(s2) && s2.target.parts[][1].values[:length] == 10.1
    @test s2.view.camera[] == pose2 && s2.drive.view[] === :map && s2.time.chart[] === :energy
    # An empty window section restores the default camera, 3D view, and Pulses chart.
    w = session_state(s)
    w["window"] = Dict{String,Any}()
    restore!(s2, w)
    @test s2.view.camera[] === nothing && s2.drive.view[] === :scene && s2.drive.image_request[] === nothing
    @test s2.time.chart[] === :pulses
    # a state with no window section leaves the window as it is
    set_view!(s2.drive, :map)
    restore!(s2, delete!(session_state(s), "window"))
    @test s2.drive.view[] === :map && s2.view.camera[] === nothing
    # an image view without its camera (a diagnostic's image is not saved) opens on the 3D view
    w = session_state(s)
    delete!(w["window"], "image")
    restore!(s2, w)
    @test s2.drive.view[] === :scene && s2.view.camera[] == pose && s2.time.chart[] === :energy
end

@testset "undo and redo (no GL)" begin
    s = DesignSession(resolution = :coarse)
    @test !can_undo(s) && !can_redo(s) && !undo!(s) && !redo!(s)
    L0 = s.target.parts[][1].values[:length]
    # each recorded edit is one step
    edit_part!(s.target, 1, :length, "11.0")
    @test record!(s)
    @test !record!(s)                                    # nothing new
    add_window!(s.target; phi = 90.0)
    record!(s)
    b0 = s.beams.beams[][1]
    edit_beams!(s.beams, 1, :power, "5.5"; by = :beam)
    record!(s)
    @test s.beams.beams[][1].power == 5.5
    # a selection is not an edit; a view change (the beam drawing) is a separate step,
    # undone without rebuilding the target
    select!(s.view, "beams")
    @test !record!(s)
    s.view.beams[] = :volumes
    @test record!(s)
    t0 = s.target.target[]
    @test undo!(s) && s.view.beams[] !== :volumes && s.target.target[] === t0 && s.beams.beams[][1].power == 5.5
    @test redo!(s) && s.view.beams[] === :volumes
    # a slider dragged (the cut's azimuth, event by event) is one step back to its start
    az0 = s.view.cut_azimuth[]
    for az in (10.0, 20.0, 30.0)
        set_cut!(s.view; azimuth = az)
        record!(s)
    end
    @test undo!(s) && s.view.cut_azimuth[] == az0 && s.view.beams[] === :volumes
    # a diagnostic ticked is saved but not a step, and an undo keeps the ticks
    ids = copy(s.time.diagnostics[])
    set_diagnostic!(s, first(ids), false)
    @test !record!(s) && session_state(s)["time"]["diagnostics"] == ids[2:end]
    @test undo!(s) && s.time.diagnostics[] == ids[2:end] && s.view.beams[] !== :volumes
    set_diagnostic!(s, first(ids), true)
    @test redo!(s) && s.view.beams[] === :volumes && Set(s.time.diagnostics[]) == Set(ids)
    @test undo!(s)
    # Undo reverts the power, window, and length edits in turn.
    @test undo!(s) && s.beams.beams[][1] == b0
    @test undo!(s) && isempty(hohlraum_windows(s.target))
    @test can_redo(s)
    @test undo!(s) && s.target.parts[][1].values[:length] == L0
    @test !undo!(s) && !can_undo(s)
    # redo walks forward again, and the target is rebuilt each time
    @test redo!(s) && s.target.parts[][1].values[:length] == 11.0
    @test redo!(s) && length(hohlraum_windows(s.target)) == 1
    @test :hohlraum_window_1 in component_names(s.target.target[])
    # a new edit drops the redo steps
    edit_part!(s.target, 2, :r1, "0.8")
    @test !can_redo(s) || (record!(s); !can_redo(s))
    @test undo!(s) && s.target.parts[][2].values[:r1] == 0.9
    @test undo!(s) && isempty(hohlraum_windows(s.target))
    # an edit that is not recorded yet is undone too (undo records first)
    set_resolution!(s.target, :standard)
    @test undo!(s) && s.target.resolution[] === :coarse
    # A drive computed before an undo of the target is stale after it.
    reset_history!(s)
    @test !can_undo(s)
end

# `record!` and `can_undo` answer from the history's count of changes between edits: over
# a scripted sequence of edits of each kind, undos and redos, they agree with the
# definitions that take a snapshot each time, and whenever no change is counted since
# the last snapshot the design is that snapshot.
@testset "undo bookkeeping without snapshots (no GL)" begin
    s = DesignSession(resolution = :coarse)
    h = s.history
    snap() = Controllers._history_state(s)
    old_can_undo() = !isempty(h.undo) || (h.current !== nothing && !isequal(snap(), h.current))
    q = findfirst(b -> b.group === :inner23, s.beams.beams[])
    ids = copy(s.time.diagnostics[])
    steps = Any[
        () -> edit_part!(s.target, 1, :length, "10.6"),                 # design
        () -> record!(s),
        () -> set_display!(s.view, :capsule, :wireframe),                # view
        () -> edit_beams!(s.beams, q, :z, "2.9"; by = :beam),            # beams
        () -> record!(s),
        () -> select!(s.view, "beams"),                                  # not an edit
        () -> (s.view.camera[] = (; eye = (9.0, 0.0, 1.0), lookat = (0.0, 0.0, 0.0), up = (0.0, 0.0, 1.0),
                                  ortho = false, turntable = true)),       # the window
        () -> set_diagnostic!(s, first(ids), false),                     # a tick
        () -> record!(s),
        () -> set_cut!(s.view; azimuth = 15.0), () -> record!(s),
        () -> set_cut!(s.view; azimuth = 25.0), () -> record!(s),        # a drag, merged
        () -> undo!(s), () -> undo!(s), () -> redo!(s),
        () -> (s.optimize.iterations[] = 12),                            # a setting, which is not recorded
        () -> undo!(s),
        () -> redo!(s), () -> redo!(s), () -> redo!(s),
        () -> build_scenario!(s),                                        # results, which add no step
        () -> record!(s),
        () -> set_cut!(s.view; azimuth = 15.0),                          # back to the noted state
        () -> set_cut!(s.view; azimuth = 25.0),
        () -> record!(s),
        () -> (undo!(s); undo!(s); undo!(s); undo!(s); undo!(s)),
        () -> (s.visrad_source[] = "workspace.vrw"),
        () -> reset_history!(s),
        () -> (s.visrad_source[] = ""),
    ]
    checks = map(steps) do f
        f()
        # old and new answers, each before the other could note anything
        a = (old_can_undo(), !isempty(h.redo))
        consistent = h.changes[] != h.seen || isequal(snap(), h.current)
        b = (can_undo(s), can_redo(s))
        (; a, b, consistent)
    end
    @test all(c -> c.a == c.b && c.consistent, checks)
    @test any(c -> c.b[1], checks) && any(c -> !c.b[1], checks) && any(c -> c.b[2], checks)
    # between edits neither takes a snapshot
    record!(s)
    @test h.changes[] == h.seen && !record!(s)
end

# An undo whose target is the design's keeps the target (no rebuild, the parts as they
# are) and ends where a full restore of the step ends; restoring the view leaves a sector
# cut a sector cut throughout.
@testset "undo keeps an unchanged target (no GL)" begin
    s = DesignSession(resolution = :coarse)
    before = Controllers._history_state(s)
    t0, p0 = s.target.target[], s.target.parts[]
    edit_beams!(s.beams, 1, :power, "4.5"; by = :beam)
    s.optimize.iterations[] = 21
    record!(s)
    kinds = Symbol[]
    f = on(k -> push!(kinds, k), s.view.cut_kind)
    @test undo!(s)
    off(f)
    @test s.target.target[] === t0 && s.target.parts[] === p0 && isempty(kinds)
    @test Controllers._history_state(s) == before
    # The same step restored in full, with the target rebuilt from the state, gives the
    # same result.
    s2 = DesignSession(resolution = :coarse)
    restore!(s2, session_state(s))
    @test Controllers._history_state(s2) == Controllers._history_state(s)
    # a part edit undone rebuilds the target
    @test redo!(s) && s.beams.beams[][1].power == 4.5
    edit_part!(s.target, 1, :length, "10.8")
    record!(s)
    @test undo!(s) && s.target.parts[] !== p0 && s.target.parts[][1].values[:length] != 10.8
end

@testset "STL mesh parts (no GL)" begin
    # a closed cube (2 × 2 × 2 file units), half its facets wound backward, ASCII STL
    corners = [Briareus.Vec3(x, y, z) for x in (-1, 1), y in (-1, 1), z in (-1, 1)]
    quads = ((1, 3, 4, 2), (5, 6, 8, 7), (1, 2, 6, 5), (3, 7, 8, 4), (1, 5, 7, 3), (2, 4, 8, 6))
    path = joinpath(mktempdir(), "shield.stl")
    open(path, "w") do io
        println(io, "solid shield")
        for (i, q) in enumerate(quads)
            a, b, c, d = corners[collect(q)]
            for tri in ((a, b, c), isodd(i) ? (a, c, d) : (a, d, c))
                println(io, "facet normal 0 0 0\nouter loop")
                foreach(v -> println(io, "vertex ", join(v, " ")), tri)
                println(io, "endloop\nendfacet")
            end
        end
        println(io, "endsolid")
    end
    s = DesignSession(resolution = :coarse)
    ts = s.target
    @test !add_part!(ts, :mesh)                                   # no file
    @test occursin("STL", ts.error[])
    @test add_part!(ts, :mesh; file = path, scale = 0.125, z = 7.5)
    name = ts.parts[][end].name
    t = ts.target[]
    es = elements(t, name)
    # a 0.25 mm cube at z = 7.5, every face out of the solid; with elements of the
    # coarse mesh's 0.6 mm each face is one element, never one across its edges
    @test length(es) == 6
    @test all(sum(t.elem_normal[e] .* (t.elem_centroid[e] - Briareus.Vec3(0, 0, 7.5))) > 0 for e in es)
    @test sum(t.elem_area[es]) ≈ 6 * 0.25^2 rtol = 1e-12
    # at 1 mm each face is remeshed into four elements of about the 0.6 mm size
    @test edit_part!(ts, length(ts.parts[]), :scale, "0.5")
    @test sum(ts.target[].elem_area[elements(ts.target[], name)]) ≈ 6 * 1.0^2 rtol = 1e-12
    @test length(elements(ts.target[], name)) == 24
    @test !edit_part!(ts, length(ts.parts[]), :scale, "-1")       # rejected
    # in a session file
    f = joinpath(mktempdir(), "with_stl.briar.toml")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test s2.target.parts[][end].file == path && s2.target.parts[][end].kind === :mesh
    @test nelements(s2.target.target[]) == nelements(ts.target[])
end

@testset "CAD files saved in sessions (no GL)" begin
    # The mock CAD is a tube 1 mm in radius, taller in each later version (binary STL).
    tube(h) = cylinder_mesh(1.0, 0.0, h; nz = 1, nphi = 8)
    dir = mktempdir()
    src = joinpath(dir, "shield.stl")
    write_stl(src, tube(1.0))
    bytes = read(src)
    s = DesignSession(resolution = :coarse)
    ts = s.target
    @test add_part!(ts, :mesh; file = src, z = 7.5)
    @test add_part!(ts, :mesh; file = src, z = -9.5)       # the same file twice
    n0 = nelements(ts.target[])
    f = joinpath(dir, "design.briar")
    save_session(f, s)
    @test occursin("1 CAD file", s.status[])                              # stored once
    zr = ZipReader(read(f))
    @test zip_names(zr) == ["session.toml", "cad/" * bytes2hex(sha256(bytes)) * ".stl"]
    @test zip_readentry(zr, zip_names(zr)[2]) == bytes

    # Opened where the source is gone, the design loads the saved copy.
    mv(src, src * ".moved")
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    copy = s2.target.parts[][end].file
    @test copy != src && isfile(copy) && read(copy) == bytes
    @test all(p -> p.file == copy, filter(p -> p.kind === :mesh, s2.target.parts[])) && cad_source(s2, copy) == src
    @test isempty(s2.cad_changed[]) && nelements(s2.target.target[]) == n0
    # saved again, the parts keep the path they were first read from
    f2 = joinpath(dir, "again.briar")
    save_session(f2, s2)
    s2b = DesignSession(resolution = :coarse)
    load_session!(s2b, f2)
    @test cad_source(s2b, s2b.target.parts[][end].file) == src

    # the source changed since the save: listed, and read only on request
    write_stl(src, tube(2.0))
    s3 = DesignSession(resolution = :coarse)
    load_session!(s3, f)
    @test s3.cad_changed[] == [copy] && occursin("shield.stl", s3.status[])
    @test nelements(s3.target.target[]) == n0
    @test reload_cad_sources!(s3)
    @test all(p -> p.file == src, filter(p -> p.kind === :mesh, s3.target.parts[])) && isempty(s3.cad_changed[])
    @test nelements(s3.target.target[]) > n0                              # the taller tube
    @test undo!(s3) && all(p -> p.file == copy, filter(p -> p.kind === :mesh, s3.target.parts[]))        # back to the copy
    # relinked to another file, or refused a missing one
    other = joinpath(dir, "other.stl")
    write_stl(other, tube(1.0))
    @test relink_cad!(s3, copy, other) && all(p -> p.file == other, filter(p -> p.kind === :mesh, s3.target.parts[]))
    @test !relink_cad!(s3, other, joinpath(dir, "missing.stl"))
    @test all(p -> p.file == other, filter(p -> p.kind === :mesh, s3.target.parts[]))

    # Without the CAD files the session stores only paths, and a changed file is named on
    # load.
    g = joinpath(dir, "refs.briar.toml")
    save_session(g, s3)
    @test startswith(read(g, String), "# BriareusGUI session")
    write_stl(other, tube(3.0))
    s4 = DesignSession(resolution = :coarse)
    load_session!(s4, g)
    @test all(p -> p.file == other, filter(p -> p.kind === :mesh, s4.target.parts[])) && isempty(s4.cad_changed[])
    @test occursin("changed on disk since save (loaded from disk): other.stl", s4.status[])
end

@testset "x-ray image (no GL)" begin
    s = DesignSession(resolution = :coarse)
    @test s.drive.image[] === nothing
    # looking down the axis through the top entrance hole: computes the drive first
    xray_image!(s; direction = (0, 0, -1), up = (0, 1, 0), width = 6.0, nx = 64)
    @test s.drive.view[] === :image && s.drive.result[] !== nothing
    im = s.drive.image[]
    @test im !== nothing && size(im.values) == (64, 64)
    @test extrema(im.x) == (-3.0, 3.0)
    seen = count(>(0), im.values)
    # Through the top hole only the capsule (0.9 mm) is seen. Around it the rays leave
    # through the bottom hole, straight below.
    @test 0.9 < seen / (π * 0.9^2 / 36 * 64^2) < 1.1
    # The outside of the top cap has no elements, so the cap is dark (0) in the image from
    # the entrance hole to the wall. A pixel whose line of sight meets no surface is NaN.
    p = only(q for q in s.target.parts[] if q.kind === :hohlraum).values
    dark = count(==(0), im.values)
    @test 0.9 < dark / (π * (p[:radius]^2 - p[:leh_radius]^2) / 36 * 64^2) < 1.1
    @test all(>=(0), filter(isfinite, im.values)) && any(isnan, im.values)
    # The image follows the drive, brighter with more power.
    peak = maximum(filter(isfinite, im.values))
    edit_beams!(s.beams, 1, :power, string(2 * s.beams.beams[][1].power); by = :beam)
    for b in 2:length(s.beams.beams[])
        edit_beams!(s.beams, b, :power, string(2 * s.beams.beams[][b].power); by = :beam)
    end
    @test s.drive.image[] !== im
    @test maximum(filter(isfinite, s.drive.image[].values)) ≈ 2peak rtol = 1e-6
    # the image as a plot, and in the exported results
    px = plot_payload(s, :xray_image)
    @test px["title"] == s.drive.image[].title && px["unit"] == "W/cm²/sr" && length(px["values"]) == 64
    dir = mktempdir()
    @test length(readlines(export_plot(s, :xray_image, joinpath(dir, "xray.csv")))) == 66
    @test "image.csv" in basename.(export_results(s, dir))
    set_view!(s.drive, :scene)
    @test s.drive.view[] === :scene
    @test_throws ArgumentError xray_image!(s; direction = (0, 0, 0), width = 1.0)
    @test_throws ArgumentError xray_image!(s; direction = (0, 0, 1), width = 0.0)
end

@testset "part frames (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts = s.target
    L = ts.parts[][1].values[:length]
    center(name) = (t = ts.target[]; es = elements(t, name);
                    sum(t.elem_centroid[e] * t.elem_area[e] for e in es) / sum(t.elem_area[es]))
    normal(name) = (t = ts.target[]; t.elem_normal[first(elements(t, name))])
    # shields 0.5 mm outside each entrance hole, from the same placement
    @test add_part!(ts, :disk; name = :shield_top, frame = Symbol("hohlraum.leh_top"), z = 0.5, r1 = 2.0)
    @test add_part!(ts, :disk; name = :shield_bottom, frame = Symbol("hohlraum.leh_bottom"), z = 0.5, r1 = 2.0)
    @test center(:shield_top) ≈ Briareus.Vec3(0, 0, L / 2 + 0.5) atol = 1e-12
    @test center(:shield_bottom) ≈ Briareus.Vec3(0, 0, -L / 2 - 0.5) atol = 1e-12
    @test normal(:shield_top) ≈ Briareus.Vec3(0, 0, 1) && normal(:shield_bottom) ≈ Briareus.Vec3(0, 0, -1)
    # they follow the hohlraum's length
    @test edit_part!(ts, 1, :length, "11.0")
    @test center(:shield_top)[3] ≈ 6.0 && center(:shield_bottom)[3] ≈ -6.0
    # to the chamber frame, staying put
    i = part_index(ts, :shield_bottom)
    @test set_part_frame!(ts, i, :tcc)
    p = ts.parts[][i]
    @test p.frame === :tcc && p.values[:z] ≈ -6.0 && p.values[:theta] ≈ 180
    @test center(:shield_bottom) ≈ Briareus.Vec3(0, 0, -6.0) atol = 1e-12
    @test normal(:shield_bottom) ≈ Briareus.Vec3(0, 0, -1)
    # a frame the design lacks is refused; removing a part whose frames are used would
    # place what is in them elsewhere (`replaced_parts`)
    @test !set_part_frame!(ts, i, :backlighter) && occursin("backlighter", ts.error[])
    @test !isempty(replaced_parts(ts, [ts.parts[][1].name])) && length(ts.parts[]) == 4
    # in a session file
    f = joinpath(mktempdir(), "frames.briar.toml")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test [p.frame for p in s2.target.parts[]] == [:tcc, :hohlraum, Symbol("hohlraum.leh_top"), :tcc]
    @test s2.target.target[].elem_centroid == ts.target[].elem_centroid
    # a backlighter's foil frame: z along the foil's front normal, toward TCC; a disk
    # turned over (θ = 180°) 0.3 mm behind the foil faces away from TCC
    b = DesignSession(starter = :foil, resolution = :coarse)
    @test add_part!(b.target, :disk; frame = :foil, z = -0.3, theta = 180, r1 = 1.5, name = :substrate)
    d = b.target.parts[][1].values[:x]
    t = b.target.target[]
    es = elements(t, :substrate)
    @test sum(t.elem_centroid[e] for e in es) / length(es) ≈ Briareus.Vec3(d + 0.3, 0, 0) atol = 1e-9
    @test t.elem_normal[first(es)] ≈ Briareus.Vec3(1, 0, 0)
end

@testset "cutaway, exclusion and multi-selection (no GL)" begin
    s = DesignSession(resolution = :coarse)
    v, ts = s.view, s.target
    # The cut is the quadrant facing −x −y by default, then a half facing +x.
    @test v.cutaway[] && v.cut_width[] == 90 && v.cut_azimuth[] == 225
    @test is_cut(v, :hohlraum_wall, (-1.0, -1.0, 0.0)) && !is_cut(v, :hohlraum_wall, (1.0, -1.0, 0.0))
    @test !is_cut(v, :capsule, (-1.0, -1.0, 0.0))                # not a cut component
    # a profiled hohlraum's numbered wall sections are cut with the wall
    @test is_cut(v, :hohlraum_wall_2, (-1.0, -1.0, 0.0)) && !is_cut(v, :hohlraum_wallx_2, (-1.0, -1.0, 0.0))
    set_cut!(v; width = 180, azimuth = 0, components = [:hohlraum_wall, :capsule])
    @test is_cut(v, :capsule, (1.0, 0.9, 0.0)) && !is_cut(v, :hohlraum_wall, (-1.0, 0.2, 0.0))
    @test_throws ArgumentError set_cut!(v; width = 0)
    v.cutaway[] = false
    @test !is_cut(v, :hohlraum_wall, (1.0, 0.0, 0.0))
    # leaving the capsule out of the calculations: gone from the target, drawn as a ghost,
    # still listed in the tree
    n0 = nelements(ts.target[])
    @test set_excluded!(ts, :capsule, true)
    @test !(:capsule in component_names(ts.target[])) && ts.ghost[] !== nothing
    @test :capsule in all_component_names(ts) && nelements(ts.target[]) < n0
    rows = model_tree(s)
    @test any(r -> r.id == "part:capsule" && occursin("excluded from calculations", r.detail), rows)
    select!(v, "part:capsule")
    edit_part!(ts, 1, :length, "10.5")                             # a rebuild keeps both
    @test v.selection[] == "part:capsule" && ts.ghost[] !== nothing
    f = joinpath(mktempdir(), "excluded.briar.toml")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test s2.target.excluded[] == Set([:capsule]) && s2.target.ghost[] !== nothing
    @test s2.view.cut_width[] == 180 && s2.view.cut_components[] == Set([:hohlraum_wall, :capsule])
    @test set_excluded!(ts, :capsule, false) && ts.ghost[] === nothing
    @test :capsule in component_names(ts.target[])
    for c in Briareus.parts(ts.target[])
        set_excluded!(ts, c, true)
    end
    @test occursin("every component", ts.error[])                   # the last one stays
    @test length(component_names(ts.target[])) == 1
    for c in collect(ts.excluded[])
        set_excluded!(ts, c, false)
    end
    @test ts.ghost[] === nothing
    # Ctrl adds components to components (and beams to beams), Shift a range in tree order
    select!(v, "comp:hohlraum_wall")
    select_add!(v, "comp:hohlraum_cap_top")
    @test selected_components(s) == [:hohlraum_wall, :hohlraum_cap_top]
    select_add!(v, "beams")                                          # another family, selected by itself
    @test selected_ids(v) == ["beams"]
    order = [r.id for r in model_tree(s)]
    select!(v, "comp:hohlraum_wall")
    select_range!(v, order, "part:capsule")
    sel = selected_components(s)
    @test first(sel) === :hohlraum_wall && :capsule in sel && :hohlraum_cap_bottom in sel && length(sel) >= 4
    # hidden beams are a view setting, separate from switching them off
    set_beams_drawn!(v, [b.name for b in s.beams.beams[][1:3]], 3, false)
    @test length(v.hidden_beams[]) == 3 && all(s.beams.enabled[])
    set_beams_drawn!(v, [s.beams.beams[][1].name], 3, true)
    @test length(v.hidden_beams[]) == 2
end

@testset "exported results and facilities (no GL)" begin
    s = DesignSession(resolution = :coarse)
    @test_throws ArgumentError export_results(s, mktempdir())        # no drive yet
    build_scenario!(s)
    dir = mktempdir()
    files = export_results(s, dir)
    @test Set(basename.(files)) == Set(["elements.csv", "components.csv", "beams.csv", "legendre.csv",
                                        "ylm.csv", "summary.txt", "session.briar.toml"])
    @test length(readlines(joinpath(dir, "elements.csv"))) == nelements(s.target.target[]) + 1
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, joinpath(dir, "session.briar.toml"))
    @test session_state(s2) == session_state(s)
    # Presets set the facility, and the facility gates the TaLIS rules.
    @test s.beams.facility[] === :nif && :talis in session_tasks(s)
    set_facility!(s.beams, :omega)
    @test s.beams.preset[] === :omega_hohlraum && s.beams.facility[] === :omega
    @test !(:talis in session_tasks(s))
    @test !any(r -> r.id == "task:talis", model_tree(s))
    set_facility!(s.beams, :omega_ep)                                  # no presets, so the beams of the other facility go
    @test isempty(s.beams.beams[]) && s.beams.preset[] === :custom && s.beams.facility[] === :omega_ep
    load_preset!(s.beams, :nif_quads)
    @test s.beams.facility[] === :nif
    @test_throws ArgumentError set_facility!(s.beams, :lmj)
end

@testset "coordinate systems and aim references (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts = s.target
    V = Briareus.Vec3
    center(name) = (t = ts.target[]; es = elements(t, name);
                    sum(t.elem_centroid[e] * t.elem_area[e] for e in es) / sum(t.elem_area[es]))
    # a part in cylindrical coordinates: r, φ, z edit the same position
    @test add_part!(ts, :sphere; name = :post, x = 3.5, r1 = 0.2)
    i = part_index(ts, :post)
    @test set_part_coords!(ts, i, :cylindrical)
    @test Dict(part_position(ts.parts[][i]))[:pos_r] ≈ 3.5
    @test edit_part!(ts, i, :pos_phi, "90")
    @test center(:post) ≈ V(0, 3.5, 0) atol = 1e-9
    @test set_part_coords!(ts, i, :spherical) && edit_part!(ts, i, :pos_theta, "0")
    @test center(:post) ≈ V(0, 0, 3.5) atol = 1e-9
    @test !edit_part!(ts, i, :pos_r, "-1")
    # a part in another part's frame moves and turns with it
    @test add_part!(ts, :disk; name = :shield, frame = Symbol("hohlraum.leh_top"), z = 0.5, r1 = 2.0)
    @test add_part!(ts, :sphere; name = :marker, frame = :shield, z = 1.0, r1 = 0.1)
    L = ts.parts[][1].values[:length]
    @test center(:marker) ≈ V(0, 0, L / 2 + 1.5) atol = 1e-9
    @test edit_part!(ts, part_index(ts, :shield), :theta, "90")       # tilt the shield
    @test center(:marker) ≈ V(1.0, 0, L / 2 + 0.5) atol = 1e-9
    # renaming the frame's part keeps its children attached; loops are refused
    @test edit_part!(ts, part_index(ts, :shield), :name, "lid")
    @test ts.parts[][part_index(ts, :marker)].frame === :lid
    @test !set_part_frame!(ts, part_index(ts, :lid), :marker) && occursin("loop", ts.error[])
    @test replaced_parts(ts, [:lid]) == [:marker]                     # its child would move out of it
    # Backlighter-style aiming puts beams at the center of a part, held in its frame, so
    # they follow it.
    idx = findall(==(:outer50), s.beams.cluster[])[1:2]
    set_aim_frame!(s, idx, :lid; keep = false)
    p0 = part_centroid(ts.target[], :lid)
    @test all(i -> s.beams.beams[][i].aim ≈ p0, idx)
    edit_beam_set!(s.beams, idx, :aim_x, "0.3")                         # 0.3 mm along the lid's x
    a0 = [s.beams.beams[][i].aim for i in idx]
    # the lid's x axis: tilted by θ = 90° in the entrance hole's frame, along chamber -z
    @test all(a -> a ≈ p0 + V(0, 0, -0.3), a0)
    @test edit_part!(ts, part_index(ts, :lid), :z, "1.5")              # move the lid up 1 mm
    p1 = part_centroid(ts.target[], :lid)
    @test p1 - p0 ≈ V(0, 0, 1.0) atol = 1e-9
    @test all(k -> s.beams.beams[][idx[k]].aim - a0[k] ≈ V(0, 0, 1.0), eachindex(idx))
    @test s.beams.aim_frame[][idx] == [:lid, :lid] && count(==(:lid), s.beams.aim_frame[]) == 2
    f = joinpath(mktempdir(), "refs.briar.toml")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test s2.beams.aim_frame[] == s.beams.aim_frame[] && s2.beams.beams[] == s.beams.beams[]
    @test s2.beams.aim_local[] == s.beams.aim_local[]
    @test s2.target.parts[][part_index(s2.target, :post)].coords === :spherical
    set_aim_frame!(s, idx, :tcc)
    @test all(==(:tcc), s.beams.aim_frame[][idx]) && s.beams.beams[] == s2.beams.beams[]
    @test_throws ArgumentError set_aim_frame!(s, idx, :nothing_here)
end

include(joinpath(pkgdir(Briareus), "test", "vrw_fixture.jl"))

@testset "beam model (no GL)" begin
    s = DesignSession(resolution = :coarse)
    dr = s.drive
    @test dr.beam_model[] === :fcone && BEAM_MODELS == (:fcone, :visrad)
    @test_throws ArgumentError set_beam_model!(dr, :gaussian)
    build_scenario!(s)
    @test dr.scenario[].deposition.profile === nothing && !drive_stale(s)
    # the scenario receives the profile; a change of model or profile makes it stale
    prof = VisRadProfile(; envelope = Dict("Q15T1" => 1.2))
    set_beam_model!(dr, :visrad; profile = prof)
    @test drive_stale(s) && dr.result[] === nothing
    @test task_status(s, :drive)[1] === :attention
    build_scenario!(s)
    @test dr.scenario[].deposition.profile === prof && !drive_stale(s)
    @test dr.result[] isa DriveResult
    set_beam_model!(dr, :visrad; profile = VisRadProfile(; envelope = Dict("Q15T1" => 1.2)))
    @test !drive_stale(s)                                 # profiles compare by value
    set_beam_model!(dr, :visrad; profile = VisRadProfile())
    @test drive_stale(s)
    # an undoable edit; the profile is kept for a switch back
    set_beam_model!(dr, :visrad; profile = prof)
    record!(s)
    set_beam_model!(dr, :fcone)
    @test record!(s) && drive_stale(s)
    @test dr.profile[] === prof
    @test undo!(s) && dr.beam_model[] === :visrad && dr.profile[] === prof
    @test redo!(s) && dr.beam_model[] === :fcone
    # session files keep the model and its envelope ratios
    set_beam_model!(dr, :visrad)
    path = joinpath(mktempdir(), "model.briar.toml")
    save_session(path, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, path)
    @test s2.drive.beam_model[] === :visrad
    p2 = s2.drive.profile[]
    @test p2 == prof
    @test session_state(s2) == session_state(s)
end

@testset "VisRad red and green cones on import (no GL)" begin
    # the red cone of the first beam and the green cone of the second, switched on in
    # the rows of the synthetic workspace (red/green model 2: fractions of the total)
    cols = (rg_model = 20, on_green = 22, on_red = 23, power_green = 31)      # of the beam row
    ls = split(synthetic_workspace(), '\n')
    rows = [i for (i, l) in enumerate(ls) if length(split(l)) in (52, 53) && tryparse(Float64, split(l)[2]) !== nothing]
    for (j, e) in (1 => (:on_red => 1,), 2 => (:rg_model => 2, :on_green => 1, :power_green => 0.02))
        f = collect(String, split(ls[rows[j]]))
        for (n, v) in e
            f[cols[n]] = string(v)
        end
        ls[rows[j]] = "    " * join(f, "     ")
    end
    src = joinpath(mktempdir(), "lit.vrw")
    write(src, join(ls, '\n'))
    s = DesignSession(resolution = :coarse)
    import_visrad_workspace!(s, src)
    @test s.beams.unconverted[] == [(true, false), (false, true), (false, false)]
    @test participates(s.beams, 1, 1) && !participates(s.beams, 1, 2) && participates(s.beams, 2, 2)
    r1, r2 = s.drive.unconverted_ratio[]
    @test r1 ≈ 0.05 / 0.9 && r2 ≈ 0.02 / 0.93
    u = unconverted_ratios(s)
    @test u.omega1 ≈ [0.05 / 0.9, 0, 0] && u.omega2 ≈ [0, 0.02 / 0.93, 0]
    # The ratios print as percentages of the 3ω power, 0.05/0.9 as 5.6%.
    @test occursin("1ω light on 1 beam at 5.6% of 3ω power", s.status[]) &&
          occursin("2ω light on 1 beam at 2.2% of 3ω power", s.status[])
    # beams whose fractions differ: the mean weighted by the 3ω power
    uc = (; ratio = (; omega1 = [0.1, 0.2, 0.0], omega2 = [0.0, 0.0, 0.0]))
    note = Controllers._set_visrad_ratio!(s.drive, uc, [(; power = 1.0), (; power = 3.0), (; power = 2.0)])
    @test s.drive.unconverted_ratio[][1] ≈ (0.1 + 0.6) / 4 && s.drive.unconverted_ratio[][2] ≈ r2
    @test occursin("10% to 20% (power-weighted mean 17.5%)", note)
end

@testset "comparison with the deposition a VisRad workspace saves (no GL)" begin
    dir = mktempdir()
    src = joinpath(dir, "parity.vrw")
    qcad = [10.0, 0.0, 2.5, 7.25]                                  # TW/cm² on the four facets
    write(src, synthetic_workspace() * "\n" * power_source_section(["CAD_0" => qcad]))
    s = DesignSession(resolution = :coarse)
    @test visrad_parity(s) === nothing
    set_color!(s, :visrad_residual)
    @test occursin("imported from a VisRad workspace", s.status[])
    import_visrad_workspace!(s, src; include = o -> o.name == "CAD_0")
    @test visrad_parity(s) === nothing                              # no drive yet
    set_color!(s, :visrad_residual)
    build_scenario!(s)
    res = s.drive.result[]
    @test res !== nothing
    t = res.evaluation.scenario.target
    r = visrad_parity(s)
    ec = [e for e in elements(t, :CAD_0) if t.elem_side[e] == 1]
    mine = element_values(res, :laser)
    # The VisRad facet of an element of the window's mesh is the one whose plane holds its
    # centroid, found without the nearest-centroid search of the comparison.
    tv = visrad_target(read_visrad_workspace(src); select = o -> o.name == "CAD_0")
    facet(c) = argmin(k -> abs(sum(tv.elem_normal[k] .* (c - tv.elem_centroid[k]))), 1:4)
    theirs = [1e12 * qcad[facet(t.elem_centroid[e])] for e in ec]
    @test r !== nothing && length(ec) >= 4 && nelements(tv) == 4
    @test r[ec] ≈ mine[ec] .- theirs rtol = 1e-9
    @test all(isnan, r[setdiff(1:nelements(t), ec)])
    # the Drive tab summary gives the object, its powers on both sides, and the element
    # agreement, as the core comparison computes them
    row = only(visrad_parity_rows(s))
    @test row.object == "CAD_0" && row.n == length(ec)
    @test isapprox(row.power_briareus, sum(res.evaluation.deposition.element[ec]); rtol = 1e-12)
    @test isapprox(row.power_visrad, sum(qcad[k] / 100 * tv.elem_area[k] for k in 1:4); rtol = 1e-12)
    # without saved power sources there is no comparison
    src0 = joinpath(dir, "none.vrw")
    write(src0, synthetic_workspace())
    import_visrad_workspace!(s, src0; include = o -> o.name == "CAD_0")
    build_scenario!(s)
    @test visrad_parity(s) === nothing && occursin("contains no saved laser deposition", s.status[])
    @test isempty(visrad_parity_rows(s))
end

@testset "VisRad workspaces in the window (no GL)" begin
    dir = mktempdir()
    src = joinpath(dir, "work.vrw")
    write(src, synthetic_workspace())
    s = DesignSession(resolution = :coarse)
    @test_throws ArgumentError export_visrad_workspace(s, joinpath(dir, "out.vrw"))
    import_visrad_workspace!(s, src)
    # no red or green cone is on in this file: no unconverted light takes part
    @test !any(any, s.beams.unconverted[]) && unconverted_ratios(s) === nothing
    ts = s.target
    # the objects, in one assembly named after the file (its frame at TCC)
    objs = ts.parts[][1:end-1]
    @test all(p -> p.kind === :visrad && p.assembly === :work && p.frame === :work, objs)
    @test is_assembly(ts.parts[][end]) && ts.parts[][end].name === :work
    @test assembly_parts(ts.parts[], :work) == [p.name for p in objs] && part_frames(ts)[:work] ≈ CHAMBER
    @test "assembly:work" in s.view.expanded[]
    names = component_names(ts.target[])
    # the calculations include the foil, five hohlraum components, and the CAD
    # tetrahedron; the reference cone (not meshed) is skipped, and the marker sphere,
    # which VisRad excludes from its calculations, is a ghost
    @test :Rectangle_0 in names && :Cyl_Hohlraum_0_wall in names && :CAD_0 in names
    @test :Marker in all_component_names(ts) && !(:Marker in names)
    @test length(s.beams.beams[]) == 3 && s.beams.enabled[] == [true, true, false]
    @test s.beams.cluster[] == [:Ring_050, :Ring_050, :Ring_045]
    # the drive deposits with VisRad's beam model and the workspace's parameters
    @test s.drive.beam_model[] === :visrad
    @test Controllers._profile_state(s.drive.profile[]) ==
          Controllers._profile_state(visrad_profile(read_visrad_workspace(src)))
    @test s.drive.profile[].envelope isa Dict
    # the hohlraum keeps its place (x = -4 mm) and the CAD its winding repaired, outward
    t = ts.target[]
    w = elements(t, :Cyl_Hohlraum_0_wall)
    @test sum(t.elem_centroid[e] * t.elem_area[e] for e in w) / sum(t.elem_area[w]) ≈
          Briareus.Vec3(-4, 0, 0) atol = 1e-6
    # a VisRad primitive keeps VisRad's grid (81 foil elements) unless given a size
    i = part_index(ts, :Rectangle_0)
    @test length(elements(t, :Rectangle_0)) == 81
    @test occursin("grid of the VisRad workspace", part_size_tip(ts.parts[][i]))
    @test occursin("target's element size", part_size_tip(ts.parts[][part_index(ts, :CAD_0)]))
    @test edit_part!(ts, i, :h, "0.5") && length(elements(ts.target[], :Rectangle_0)) == 64
    @test sum(ts.target[].elem_area[elements(ts.target[], :Rectangle_0)]) ≈ 16
    @test edit_mesh!(ts, :h, "0.4") && length(elements(ts.target[], :Rectangle_0)) == 64
    @test edit_part!(ts, i, :h, "0") && length(elements(ts.target[], :Rectangle_0)) == 81
    set_resolution!(ts, :coarse)
    t = ts.target[]
    # an edit to a beam goes back into a copy of the workspace, the rest unchanged
    edit_beams!(s.beams, 1, :power, "3.0"; by = :beam)
    out = joinpath(dir, "out.vrw")
    # The export writes a copy: the imported workspace, under any spelling of its path, is
    # refused and left as it was.
    before = read(src, String)
    @test_throws ArgumentError export_visrad_workspace(s, src)
    @test_throws ArgumentError export_visrad_workspace(s, joinpath(dirname(src), ".", basename(src)))
    @test read(src, String) == before
    export_visrad_workspace(s, out)
    back = read_visrad_workspace(out)
    @test back.beams[1].power ≈ 3.0 rtol = 1e-4
    @test back.beams[3].power == 0
    @test count(k -> readlines(src)[k] != readlines(out)[k], eachindex(readlines(src))) == 3
    # sessions remember the template
    f = joinpath(dir, "vrw.briar.toml")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test s2.visrad_source[] == abspath(src)
    @test s2.drive.beam_model[] === :visrad && s2.drive.profile[].envelope == s.drive.profile[].envelope
    @test component_names(s2.target.target[]) == names
    # With its CAD, the parts and the export template share one saved copy.
    fz = joinpath(dir, "vrw.briar")
    save_session(fz, s)
    @test length(zip_names(ZipReader(read(fz)))) == 2
    s3 = DesignSession(resolution = :coarse)
    load_session!(s3, fz)
    @test s3.visrad_source[] != abspath(src) && cad_source(s3, s3.visrad_source[]) == abspath(src)
    @test all(p -> p.file == s3.visrad_source[], filter(!is_assembly, s3.target.parts[]))
    @test component_names(s3.target.target[]) == names
    # a design's targets are built once: an edit to a part left out of the calculations
    # keeps the calculation target, and an undo or a redo finds its target again
    t1 = ts.target[]
    @test edit_part!(ts, part_index(ts, :Marker), :x, "0.5") && ts.target[] === t1
    record!(s)
    @test edit_part!(ts, part_index(ts, :CAD_0), :h, "0.45")
    t2 = ts.target[]
    @test t2 !== t1
    record!(s)
    @test undo!(s) && ts.target[] === t1
    @test redo!(s) && ts.target[] === t2
end

@testset "VisRad objects that VisRad hides, and a quoted path (no GL)" begin
    P = BriareusGUI
    dir = mktempdir()
    src = joinpath(dir, "hidden.vrw")
    # VisRad hides the foil, which its calculations include, and the marker, which they
    # exclude.
    obj = ""
    lines = map(split(synthetic_workspace(), '\n')) do l
        startswith(l, "Begin Parameters for Object") && (obj = String(strip(split(l, '=')[2])))
        return occursin("Object visibility", l) && obj in ("Rectangle_0", "Marker") ? replace(l, "= 1" => "= 0") : l
    end
    write(src, join(lines, '\n'))
    s = DesignSession(resolution = :coarse)
    sh = P.Presenter(s)
    # A session is saved before the import. The imported design replaces it, so Save
    # session must not overwrite that file, and the session path is cleared.
    saved = joinpath(dir, "before.briar")
    P.with_presenter(() -> P.br_save_session(saved, false), sh)
    @test sh.session_path == saved
    # A path in quotes, as Windows' "Copy as path" gives it, is read without them.
    P.with_presenter(() -> P.br_import_visrad_workspace(" \"" * src * "\" "), sh)
    P._refresh!(sh)
    ts = s.target
    @test s.visrad_source[] == abspath(src)
    @test sh.session_path == "" && sh.shown["sessionPath"] == ""
    # Hiding changes only the drawing: the hidden foil stays in the calculations.
    @test display_mode(s.view, :Rectangle_0) === :invisible && display_mode(s.view, :Marker) === :invisible
    @test display_mode(s.view, :CAD_0) === :opaque && display_mode(s.view, :Cyl_Hohlraum_0_wall) === :opaque
    @test :Rectangle_0 in component_names(ts.target[]) && !(:Marker in component_names(ts.target[]))
    @test occursin("2 parts hidden to match VisRad (1 still included in calculations; use View ▸ Show all parts to display).",
                   s.status[])
    # The model tree marks the hidden foil, and not the hidden marker, which the
    # calculations exclude.
    rows = model_tree(s; all_rows = true)
    foil, marker = (only(r for r in rows if r.label == n) for n in ("Rectangle_0", "Marker"))
    @test foil.on == 0 && foil.detail == "hidden" && marker.detail == "excluded from calculations"
    # Show all parts draws every hidden part, and the other display modes stay.
    set_display!(s.view, :CAD_0, :wireframe)
    P.with_presenter(P.br_show_all_parts, sh)
    @test s.view.display[] == Dict(:CAD_0 => :wireframe)
    # A missing file is reported by the path as typed, not as joined to the working folder.
    err = try
        import_visrad_workspace!(s, "nowhere.vrw")
    catch e
        e
    end
    @test err isa ArgumentError && err.msg == "VisRad workspace not found: nowhere.vrw"
    @test s.status[] == "Import of nowhere.vrw failed: VisRad workspace not found: nowhere.vrw"
    # A new target also replaces the saved design.
    P.with_presenter(() -> P.br_save_session(saved, false), sh)
    P.with_presenter(() -> P.br_new_target("empty"), sh)
    @test sh.session_path == ""
end

@testset "VisRad import in the background, roles, laser-only drive (no GL)" begin
    dir = mktempdir()
    src = joinpath(dir, "work.vrw")
    write(src, synthetic_workspace())
    # As in a window, the import runs on a worker and is applied from the queue.
    s = DesignSession(resolution = :coarse)
    queue = Channel{Any}(Inf)
    s.deliver[] = f -> put!(queue, f)
    s.spawn[] = true
    before = s.target.target[]
    done = Ref(false)
    import_visrad_workspace!(s, src; done = () -> (done[] = true))
    @test !isempty(s.meshing[]) && s.target.target[] === before     # not yet replaced
    t0 = time()
    while !done[] && time() - t0 < 120
        f = take!(queue)
        f()
    end
    @test done[] && isempty(s.meshing[]) && startswith(s.status[], "Imported work.vrw")
    # (the objects in one assembly)
    @test all(p -> p.kind === :visrad, s.target.parts[][1:end-1]) && is_assembly(s.target.parts[][end]) &&
          :CAD_0 in component_names(s.target.target[])
    @test length(s.beams.beams[]) == 3 && s.visrad_source[] == abspath(src)
    # a failed import says why and keeps the design
    bad = joinpath(dir, "empty.vrw")
    write(bad, "Workspace Format ID  = 11\n")
    t = s.target.target[]
    import_visrad_workspace!(s, bad)
    while isempty(s.status[]) || !isempty(s.meshing[]) || startswith(s.status[], "Imported")
        take!(queue)()
    end
    @test occursin("Import of empty.vrw failed", s.status[]) && s.target.target[] === t
    s.spawn[] = false
    s.deliver[] = f -> f()
    @test_throws ArgumentError import_visrad_workspace!(s, bad)              # inline, so it throws

    # The imported rectangle takes the backlighter foil role and keeps its name.
    ts = s.target
    i = part_index(ts, :Rectangle_0)
    @test part_role(ts.parts[][i]) === :none && active_foil(ts) === nothing
    @test set_part_role!(ts, i, :foil)
    @test ts.parts[][i].name === :Rectangle_0 && part_role(ts.parts[][i]) === :foil &&
          active_foil(ts) === :Rectangle_0 && :Rectangle_0 in component_names(ts.target[])
    @test !set_part_role!(ts, part_index(ts, :Cyl_Hohlraum_0), :observed)      # not a sphere
    @test occursin("must be a sphere", ts.error[])
    # A CAD capsule keeps its name and its place in the parts, and the sphere fitted to
    # its file facets is its component in the calculations.
    np = length(ts.parts[])
    k = part_index(ts, :CAD_0)
    component(name) = only(c for c in ts.target[].components if c.name === name)
    cad = component(:CAD_0)
    facets = only(part_components(ts.parts[][k], ts.mesh[].h; frame = part_frames(ts)[:CAD_0], raw = true)).mesh.vertices
    # The guided CAD preparation lists the workspace's CAD mesh beside any STL part.
    @test only(r for r in cad_prep_rows(ts) if r.name === :CAD_0).source === :visrad &&
          all(r -> r.facets > 0, cad_prep_rows(ts))
    old = ts.parts[]
    @test set_part_role!(ts, k, :observed)
    @test length(ts.parts[]) == np && part_index(ts, :CAD_0) == k && observed_name(ts) === :CAD_0 &&
          !(:CAD_0 in ts.excluded[]) && !observed_flat(ts)
    cap = component(:CAD_0)
    center = sum(cap.mesh.vertices) / length(cap.mesh.vertices)
    @test cap.surface isa Briareus.SphereSurface && cap !== cad
    @test all(v -> abs(norm(v - center) - cap.surface.radius) < 1e-6, facets)
    @test all(v -> abs(norm(v - center) - cap.surface.radius) < 1e-9, cap.mesh.vertices)
    # The status line reports the sphere that replaces the CAD surface.
    text = Controllers._role_change_text(ts, old, [:CAD_0], PART_ROLE_LABELS[:observed])
    @test startswith(text, "CAD_0: observed") &&
          occursin(BriareusGUI.@sprintf("a sphere of radius %.3f mm fitted at (", cap.surface.radius), text)
    # The excluded marker sphere can take the role. The CAD capsule then loses the role
    # and returns to its CAD surface, and the marker stays excluded.
    m = part_index(ts, :Marker)
    old = ts.parts[]
    @test set_part_role!(ts, m, :observed)
    @test Controllers._role_change_text(ts, old, [:Marker], PART_ROLE_LABELS[:observed]) ==
          "Marker: observed (x-ray drive on a capsule or face); CAD_0 lost the observed role and returns to its CAD surface"
    @test :Marker in ts.excluded[] && part_role(ts.parts[][m]) === :observed &&
          !(:Marker in component_names(ts.target[])) && part_role(ts.parts[][k]) === :none &&
          observed_name(ts) === nothing && component(:CAD_0) === cad
    @test set_part_role!(ts, m, :none) && ts.parts[][m].name === :Marker && :Marker in ts.excluded[]
    # fit_sphere ignores a minority of points off the sphere (a fill tube)
    pts = [Briareus.Vec3(1.1sin(θ)cos(φ) + 0.2, 1.1sin(θ)sin(φ), 1.1cos(θ)) for θ in 0.1:0.2:3.1 for φ in 0:0.3:6.2]
    append!(pts, [Briareus.Vec3(x, 0.0, 0.0) for x in 1.6:0.1:4.0])
    c0, r0 = fit_sphere(pts)
    @test sqrt(sum(abs2, c0 - Briareus.Vec3(0.2, 0, 0))) < 1e-9 && r0 ≈ 1.1

    # A drive too large for the x-ray view factors computes only the laser.
    RADIATION_MAX_ELEMENTS[] = 50
    try
        @test !radiation_size(ts.target[]).feasible
        build_scenario!(s)
        dr = s.drive
        @test dr.scenario[] !== nothing && dr.scenario[].model === nothing
        @test occursin("\nLaser only: x-ray view factors", dr.status[]) && occursin("most are in", dr.status[])
        res = dr.result[]
        @test res !== nothing && res.solution === nothing && res.spot !== nothing   # the foil's spot
        @test all(isnan, element_values(res, :radiosity))
        xray_image!(s; direction = (1, 0, 0), width = 4.0)
        @test s.drive.image[] === nothing && startswith(s.status[], "No x-ray image")
        set_objective!(s.optimize, :legendre)
        start_optimize!(s; spawn = false)
        @test occursin("laser only", s.optimize.status[]) && s.optimize.result[] === nothing
    finally
        RADIATION_MAX_ELEMENTS[] = 0
    end
    @test radiation_size(ts.target[]).feasible
    # the foil objective runs on the imported foil once it has its role
    build_scenario!(s)
    @test s.drive.scenario[].model !== nothing
    st = s.optimize
    set_objective!(st, :irradiance)
    st.fields[] = [:r]
    st.by[] = :beam
    st.iterations[] = 2
    start_optimize!(s; spawn = false)
    @test st.result[] !== nothing && st.result[].before.spot !== nothing

    # The target as STL has one named solid per part (ASCII) and is read back as parts.
    f = joinpath(dir, "target.stl")
    export_target_stl(s, f; binary = false)
    solids = read_stl_solids(f)
    @test [Symbol(n) for (n, _) in solids] == Briareus.parts(ts.target[])
    @test sum(length(m.triangles) for (_, m) in solids) == length(ts.target[].tri_area)
    fb = joinpath(dir, "target_binary.stl")
    export_target_stl(s, fb)                                                  # binary
    @test length(read_stl(fb).triangles) == length(ts.target[].tri_area)
    # Back in as parts, there is one part per solid of the ASCII file and one for the
    # binary file.
    ts2 = TargetSetup(starter = :none)
    n0 = length(ts2.parts[])
    @test add_stl_parts!(ts2, f; h = 0.5)
    # (in one assembly named after the file)
    new = ts2.parts[][n0+1:end]
    @test count(p -> p.kind === :mesh && !isempty(p.object), new) == length(solids) == length(new) - 1
    @test is_assembly(new[end]) && new[end].name === :target && all(p -> p.assembly === :target, new[1:end-1])
    @test :Rectangle_0 in component_names(ts2.target[])                       # named after its solid
    @test add_stl_parts!(ts2, fb) && isempty(ts2.parts[][end].object)
end

# A synthetic CAD workspace with a part of `n` sliver triangles (long thin strips of a
# tube of radius `radius` cm, as tessellated CAD writes thin shells), placed through a
# reference cone like a STEP import: mounting hardware when the tube is wide.
function sliver_workspace(n::Integer; radius = 0.3)
    txt = synthetic_workspace()
    nodes = NTuple{3,Float64}[]
    faces = NTuple{3,Int}[]
    m = n ÷ 2
    for k in 0:m-1          # two triangles per strip of a cylinder, z ∈ ±0.5 cm
        φ = 2π * k / m
        push!(nodes, (radius * cos(φ), radius * sin(φ), -0.5), (radius * cos(φ), radius * sin(φ), 0.5))
    end
    for k in 0:m-1
        a, b, c, d = 2k, 2k + 1, 2mod(k + 1, m), 2mod(k + 1, m) + 1
        push!(faces, (a, c, b), (b, c, d))
    end
    io = IOBuffer()
    println(io, "Begin Parameters for Object = BIG_CAD")
    println(io, "Object type                 = 13\n")
    # copy the CAD tetrahedron's parameter block, then the big mesh
    blk = match(r"Begin Parameters for Object = CAD_0\n.*?Number of Bounding Volumes = 0\n"s, txt).match
    body = split(blk, '\n'; limit = 3)[3]
    print(io, body)
    println(io, "\n   Gen. mesh object origin: x     = -0.1\n   Gen. mesh object origin: y     = 0\n   Gen. mesh object origin: z     = 0")
    println(io, "Number of vertices = ", length(nodes))
    println(io, "Number of surfaces = ", length(faces), "\n\nNode positions:")
    for (i, v) in enumerate(nodes)
        println(io, "  ", i - 1, "  ", join(v, "  "))
    end
    println(io, "Surface element connectivity:")
    for (i, f) in enumerate(faces)
        println(io, "  ", i - 1, "  ", join(f, "  "), "  -1")
    end
    println(io, "\nEnd Parameters for Object: BIG_CAD\n")
    big = String(take!(io))
    txt = replace(txt, "Number of View Factor Objects =  5" => "Number of View Factor Objects =  6")
    i = findfirst("Begin Parameters for Object = Marker", txt)
    return txt[1:first(i)-1] * big * txt[first(i):end]
end

@testset "a CAD workspace of 10⁵ triangles (no GL)" begin
    dir = mktempdir()
    src = joinpath(dir, "cad.vrw")
    # mounting hardware: 10⁵ slivers on a tube 60 mm across, far beyond the aim points
    write(src, sliver_workspace(100_000; radius = 3.0))
    s = DesignSession(resolution = :coarse)
    t1 = @elapsed import_visrad_workspace!(s, src)          # compiles too
    ts = s.target
    # Far hardware is in the clearance and TaLIS checks only. The part is in the target on
    # the facets of its file, without remeshing, and the drive leaves it out, so its
    # facets do not count toward the x-ray limit.
    big = only(c for c in ts.target[].components if c.name === :BIG_CAD)
    @test !(:BIG_CAD in ts.excluded[]) && ts.facets[] == Set([:BIG_CAD])
    @test length(big.mesh.triangles) == 100_000 && npatches(big.mesh) == 100_000
    @test s.drive.omitted[] == Set([:BIG_CAD]) && !part_in_drive(s, :BIG_CAD) && part_in_checks(s, :BIG_CAD)
    @test :BIG_CAD in s.talis.hardware[] && :BIG_CAD in s.review.hardware[]
    @test occursin("included in clearance and TaLIS checks only", s.status[]) && occursin("BIG_CAD", s.status[])
    @test !occursin("laser only", s.status[])
    @test endswith(target_summary(ts), "$(nelements(ts.target[]) - 100_000) elements, 100000 facets in the checks only")
    @test t1 < 60
    # A saved session restores the part on its file facets.
    mktempdir() do d
        path = joinpath(d, "far.briar.toml")
        save_session(path, s)
        sr = DesignSession(resolution = :coarse)
        load_session!(sr, path)
        @test sr.target.facets[] == Set([:BIG_CAD]) && sr.drive.omitted[] == Set([:BIG_CAD])
        @test length(sr.target.target[].tri_area) == length(ts.target[].tri_area)
    end
    # again, from the caches (a second import in the window): seconds
    s2 = DesignSession(resolution = :coarse)
    @test (@elapsed import_visrad_workspace!(s2, src)) < 10
    @test (@elapsed model_tree(s2)) < 0.5
    # With only the VisRad flags, the part is in the calculations but has too many
    # elements for the x-ray drive.
    small = joinpath(dir, "cad_small.vrw")                  # remeshing 10⁵ slivers takes a minute
    write(small, sliver_workspace(20_000))
    RADIATION_MAX_ELEMENTS[] = 500
    try
        s3 = DesignSession(resolution = :coarse)
        import_visrad_workspace!(s3, small; checks_only = :none)
        @test :BIG_CAD in component_names(s3.target.target[]) && isempty(s3.target.facets[])
        @test occursin("laser only", s3.status[]) && occursin("BIG_CAD", s3.status[])
        n = nelements(s3.target.target[])
        # A part moved to the checks only is rebuilt on its 20,000 file facets, and a part
        # returned to the drive is remeshed.
        remeshed = length(s3.target.target[].tri_area)
        @test set_part_included!(s3, [:BIG_CAD], :drive, false) && s3.target.facets[] == Set([:BIG_CAD])
        facets = only(c for c in s3.target.target[].components if c.name === :BIG_CAD).mesh
        @test length(facets.triangles) == 20_000 && !occursin("laser only", Controllers._radiation_note(s3))
        @test set_part_included!(s3, [:BIG_CAD], :drive, true) && isempty(s3.target.facets[])
        @test length(s3.target.target[].tri_area) == remeshed && nelements(s3.target.target[]) == n
        # Leaving it out again is cheap, since its facets are used as they are.
        @test (@elapsed include_components!(s3, [:BIG_CAD], false)) < 10
        @test :BIG_CAD in s3.target.excluded[] && nelements(s3.target.target[]) < n
    finally
        RADIATION_MAX_ELEMENTS[] = 0
    end
end

@testset "CAD parts that are one cylinder or sphere (no GL)" begin
    dir = mktempdir()
    # an STL tube of 400 slivers (r = 1.5 mm): its cylinder, under its name
    tube = joinpath(dir, "tube.stl")
    write_stl(tube, cylinder_mesh(1.5, -2.0, 2.0; nz = 1, nphi = 400); binary = false)
    ts = TargetSetup(starter = :none)
    @test add_part!(ts, :mesh; name = :tube, file = tube, h = 0.5)
    c = only(c for c in ts.target[].components if c.name === :tube)
    @test c.surface isa Briareus.CylinderSurface && isapprox(c.surface.radius, 1.5; rtol = 1e-9)
    # a sphere shell too; a can with a lid (two faces) stays flat
    shell = joinpath(dir, "shell.stl")
    write_stl(shell, sphere_mesh(0.9; ntheta = 24, nphi = 48); binary = false)
    @test add_part!(ts, :mesh; name = :shell, file = shell, h = 0.3, x = 4.0)
    c = only(c for c in ts.target[].components if c.name === :shell)
    @test c.surface isa Briareus.SphereSurface && isapprox(c.surface.radius, 0.9; rtol = 1e-6)
    can = joinpath(dir, "can.stl")
    write_stl(can, merge_meshes(cylinder_mesh(1.0, -1.0, 1.0; nz = 1, nphi = 200),
                                disk_mesh(1.0, 1.0; nr = 2, nphi = 200)); binary = false)
    @test add_part!(ts, :mesh; name = :can, file = can, h = 0.4, x = -4.0)
    @test only(c for c in ts.target[].components if c.name === :can).surface === nothing
    # The drive fits a part of several faces, the wall and lid of the can, in a
    # separate target. The pieces map back to the elements of the part, and the drive
    # reports the part.
    t = ts.target[]
    refs = Controllers._fit_references(t, ts.mesh[], ts.parts[])
    @test collect(keys(refs)) == [:can]                     # the tube and the shell are fitted whole
    tf, fmap = Controllers._fitted_target(t, refs)
    @test length(tf.components) == length(t.components) + 1 && Briareus.parts(tf) == Briareus.parts(t)
    @test any(c -> c.part === :can && c.surface isa Briareus.CylinderSurface, tf.components)
    @test sort(fmap) == 1:nelements(t) && all(e -> tf.elem_centroid[e] == t.elem_centroid[fmap[e]], 1:nelements(tf))
    can1(tg) = first(c for c in tg.components if c.part === :can)
    @test can1(Controllers._fitted_target(t, refs)[1]) === can1(tf)           # fitted once
    beams = nif_quads()[1:4]
    out = Controllers._build_scenario(t, beams; references = refs)
    @test out.index == fmap && component_names(out.s.target) == component_names(t)
    ev = evaluate(out.s, beams)
    @test all(r -> !occursin('/', r.name), power_rows(ev))
    @test Controllers._build_scenario(t, beams).index === nothing
    Controllers.FIT_CAD[] = false
    try
        @test isempty(Controllers._fit_references(t, ts.mesh[], ts.parts[]))
    finally
        Controllers.FIT_CAD[] = true
    end
    # a VisRad CAD tube of slivers (the slow flat case): fitted when in the calculations
    src = joinpath(dir, "tube.vrw")
    write(src, sliver_workspace(4000))
    s = DesignSession(resolution = :coarse)
    import_visrad_workspace!(s, src; checks_only = :none)
    c = only(c for c in s.target.target[].components if c.name === :BIG_CAD)
    @test c.surface isa Briareus.CylinderSurface && isapprox(c.surface.radius, 3.0; rtol = 1e-6)
    # the drive's status names flat components of many facets per element
    rim = [Briareus.Vec3(cos(a), sin(a), 0) for a in range(0, π / 2; length = 61)]
    fan = Briareus.Mesh(pushfirst!(rim, Briareus.Vec3(0, 0, 0)), [(1, k, k + 1) for k in 2:61], [1:60])
    t = Target([Component(:fan, fan, gold())])
    @test occursin("fan (60 facets per element)", Controllers._facet_note(t))
    @test Controllers._facet_note(s.target.target[]) == ""
end

@testset "a CAD cavity balanced when apertures close it (no GL)" begin
    # A mock CAD hohlraum is one STL part with a wall and caps that have 0.6 mm entrance
    # holes. The drive fits apertures to the holes that no aperture part closes, and it
    # balances the cavity around TCC.
    dir = mktempdir()
    can = joinpath(dir, "hohlraum.stl")
    write_stl(can, merge_meshes(cylinder_mesh(1.5, -2.0, 2.0; nz = 4, nphi = 96),
                                annulus_mesh(0.6, 1.5, 2.0; nr = 2, nphi = 96),
                                annulus_mesh(0.6, 1.5, -2.0; nr = 2, nphi = 96)); binary = false)
    ts = TargetSetup(starter = :none)
    @test add_part!(ts, :mesh; name = :hohlraum, file = can, h = 0.5)
    beams = nif_quads()[1:4]
    function drive()
        refs = Controllers._fit_references(ts.target[], ts.mesh[], ts.parts[])
        return Controllers._build_scenario(ts.target[], beams; references = refs,
                                           cavity = (Briareus.Vec3(0, 0, 0), Set{Symbol}()))
    end
    rowsums(o) = vec(sum(o.s.model.F; dims = 2))
    fitted(o) = [c for (k, c) in enumerate(o.s.target.components)
                 if any(e -> o.index[e] == 0, o.s.target.comp_elems[k])]
    disk(o, c) = c.surface isa Briareus.DiskSurface &&
                 isapprox(sum(o.s.target.elem_area[elements(o.s.target, c.name)]), π * 0.6^2; rtol = 1e-9)
    # Without aperture parts, both entrance holes receive fitted disks. The disks share
    # the rim vertices, so no ray leaks.
    o = drive()
    @test o.closed && o.leak.fitted == 2 && o.leak.fraction < 1e-9
    @test all(c -> disk(o, c), fitted(o)) && all(x -> isapprox(x, 1; atol = 1e-9), rowsums(o))
    @test count(==(0), o.index) == sum(c -> length(c.mesh.patches), fitted(o)) &&
          all(k -> k == 0 || 1 <= k <= nelements(ts.target[]), o.index)
    @test occursin("Cavity closed by 2 fitted apertures", Controllers._closure_note(o.leak, o.closed))
    # With the top hole closed by a part that faces into the cavity, only the bottom hole
    # receives a fitted disk.
    @test add_part!(ts, :disk; name = :leh_top, aperture = true, inward = true, z = 2.0, r1 = 0.6, h = 0.3)
    o = drive()
    @test o.closed && o.leak.fitted == 1 && only(fitted(o)).surface.center[3] ≈ -2.0
    # With both holes closed by parts, the drive fits nothing, and the leak is down to the
    # cracks where the disks meet the caps.
    @test add_part!(ts, :disk; name = :leh_bottom, aperture = true, z = -2.0, r1 = 0.6, h = 0.3)
    o = drive()
    @test o.closed && o.leak.fitted == 0 && o.leak.fraction < Controllers.CAVITY_MAX_LEAK / 4
    @test o.index === nothing || all(>(0), o.index)
    @test all(x -> isapprox(x, 1; atol = 1e-9), rowsums(o))
    @test occursin("Cavity closed by apertures", Controllers._closure_note(o.leak, o.closed))
    # The selection drops an aperture part that faces out of the cavity, and the drive fits
    # a disk in its place.
    @test set_part_flag!(ts, part_index(ts, :leh_top), :inward, false)
    o = drive()
    @test o.closed && o.leak.fitted == 1 && !any(c -> c.part === :leh_top, o.s.target.components)
    # The notes for a cavity that the fit does not close, and no note without a cavity.
    open = (; fraction = 0.04, apertures = false, fitted = 0, fit_leak = 0.02)
    @test occursin("Fitted apertures still leak 2%. Add LEH apertures",
                   Controllers._closure_note(open, false))
    @test occursin("past apertures", Controllers._closure_note(merge(open, (; apertures = true)), false))
    @test Controllers._closure_note(merge(open, (; fraction = NaN)), false) == ""
end

@testset "raw rows of elements that see little of their cavity (no GL)" begin
    # The design hohlraum is balanced as before: no row falls below the threshold, and the
    # drive's model matches RadiationModel's balancing.
    s = DesignSession(resolution = :coarse)
    ts = s.target
    t = ts.target[]
    closed = Controllers._closure_kw(t, Controllers._closed_cavities(ts))
    m, raw, ok, why = Controllers._closed_model(t, closed)
    @test ok && isempty(raw) && why === :none && m.F == RadiationModel(t; closed).F
    # A plate beyond the upper entrance hole, declared part of the enclosure, sees little
    # of it. Its rows remain raw, and the other rows close over the rest.
    @test add_part!(ts, :disk; name = :plate, z = 6.5, r1 = 0.5, inward = true)
    t = ts.target[]
    plate = elements(t, :plate)
    m, raw, ok, why = Controllers._closed_model(t, true)
    @test ok && why === :none && raw == plate
    rest = setdiff(1:nelements(t), plate)
    q = vec(sum(m.F[rest, rest]; dims = 2))
    @test all(x -> abs(x - 1) < 1e-10 || x == 0, q)
    note = Controllers._balance_note(t, raw, why, nothing)
    @test only(note) == "$(length(plate)) elements left unbalanced (view-factor sum <80%): plate ($(length(plate)))."
    # A plate that is larger than a tenth of the enclosure leaves it unbalanced.
    @test edit_part!(ts, part_index(ts, :plate), :r1, "8")
    t = ts.target[]
    m, raw, ok, why = Controllers._closed_model(t, true)
    @test !ok && isempty(raw) && why === :raw_area && m.F == RadiationModel(t; closed = false).F
    @test occursin("Cavity left unbalanced", only(Controllers._balance_note(t, raw, why, nothing)))
    # A cavity that its apertures close, but whose balancing fails, is reported as such.
    leak = (; fraction = 0.005, apertures = true, fitted = 3, fit_leak = NaN)
    @test Controllers._closure_note(leak, false) ==
          "Cavity closed by 3 fitted apertures (0.5% ray leak). View factors not balanced."
end

@testset "fitted apertures in a session (no GL)" begin
    # The drive on the cavity of a mock CAD hohlraum fits disks to its two entrance holes.
    # The cavity summary counts them, the 3D view outlines them, and drive fields map
    # back to the target elements.
    dir = mktempdir()
    can = joinpath(dir, "hohlraum.stl")
    write_stl(can, merge_meshes(cylinder_mesh(1.5, -2.0, 2.0; nz = 4, nphi = 96),
                                annulus_mesh(0.6, 1.5, 2.0; nr = 2, nphi = 96),
                                annulus_mesh(0.6, 1.5, -2.0; nr = 2, nphi = 96)); binary = false)
    s = DesignSession(starter = :none, resolution = :coarse)
    @test add_part!(s.target, :mesh; name = :hohlraum, file = can, h = 0.5)
    sl = scene_layers(s)
    @test isempty(scene_layer(sl, :openings).outlines.positions)
    set_cavity!(s.drive, true; point = (0, 0, 0))
    build_scenario!(s)
    ops = fitted_openings(s.drive)
    @test length(ops) == 2 && occursin("\n2 fitted apertures (", cavity_summary(s.drive))
    @test occursin("Cavity closed by 2 fitted apertures", s.drive.status[])
    layer = scene_layer(sl, :openings)
    @test length(layer.triangles.positions) == 3 * sum(c -> length(c.mesh.triangles), ops) &&
          length(layer.outlines.positions) == 4 * 96                # two rims of 96 edges
    t = s.target.target[]
    vals = Controllers._field_on_target(s, :laser)
    @test length(vals) == nelements(t) && all(isfinite, vals)
    # A change of the target makes the drive stale and clears the outlines.
    @test add_part!(s.target, :sphere; name = :capsule, r1 = 0.3, h = 0.2)
    @test isempty(scene_layer(sl, :openings).outlines.positions)
end

@testset "a cavity drive with parts outside the cavity (no GL)" begin
    # The design is a mock CAD hohlraum with apertures on its entrance holes, a foil at
    # x = 5 mm, and a shield at x = −5 mm. The beams enter through the hole centers, and
    # one quad is aimed at the foil.
    dir = mktempdir()
    can = joinpath(dir, "hohlraum.stl")
    write_stl(can, merge_meshes(cylinder_mesh(1.5, -2.0, 2.0; nz = 4, nphi = 96),
                                annulus_mesh(0.6, 1.5, 2.0; nr = 2, nphi = 96),
                                annulus_mesh(0.6, 1.5, -2.0; nr = 2, nphi = 96)); binary = false)
    @test Controllers._file_exists(can) && !Controllers._file_exists(joinpath(dir, "absent.stl"))
    s = DesignSession(starter = :none, resolution = :coarse)
    ts, bt, dr = s.target, s.beams, s.drive
    @test add_part!(ts, :mesh; name = :hohlraum, file = can, h = 0.5) &&
          add_part!(ts, :disk; name = :leh_top, aperture = true, inward = true, z = 2.0, r1 = 0.6, h = 0.3) &&
          add_part!(ts, :disk; name = :leh_bottom, aperture = true, z = -2.0, r1 = 0.6, h = 0.3) &&
          add_part!(ts, :rectangle; name = :foil, two_sided = true, x = 5.0, r1 = 1.0, r2 = 1.0, h = 0.25, theta = 90.0) &&
          add_part!(ts, :disk; name = :shield, two_sided = true, x = -5.0, r1 = 1.0, h = 0.5, theta = 90.0)
    # Without an observed surface or a foil, the visible-area image has nothing to mark.
    im = sight_image(s, "nif_sxi_upper")
    @test im.field === :visible && all(isnan, im.values) && im.visible_area == 0
    @test set_part_role!(ts, part_index(ts, :foil), :foil)
    @test any(==(1.0), sight_image(s, "nif_sxi_upper").values)
    ports = [b.port for b in bt.beams[]]
    up = findall(p -> p[3] > 0, ports)
    edit_beam_set!(bt, up, :aim_z, "2.0")
    edit_beam_set!(bt, setdiff(eachindex(ports), up), :aim_z, "-2.0")
    aim_at(k, x) = (edit_beam_set!(bt, [k], :aim_x, x); edit_beam_set!(bt, [k], :aim_z, "0.0"))
    aim_at(argmax(k -> ports[k][1], eachindex(ports)), "5.0")
    power() = Dict(r.name => r.power for r in power_rows(dr.result[].evaluation))
    set_cavity!(dr, false)
    build_scenario!(s)
    whole = power()
    @test whole["Foil"] > 1 && whole["hohlraum"] > 100

    # On the cavity, the foil keeps its elements because of its role, and the shield is an
    # obstacle without elements. The laser power per part is the whole target's.
    set_cavity!(dr, true; point = (0, 0, 0))
    build_scenario!(s)
    t, st = ts.target[], dr.scenario[].target
    rows = Dict(r.name => r for r in cavity_rows(dr))
    @test rows[:hohlraum].kept == rows[:hohlraum].elements && !rows[:hohlraum].held
    @test rows[:foil].kept == 0 && rows[:foil].held && rows[:shield].kept == 0 && !rows[:shield].held
    @test length(elements(st, :foil)) == length(elements(t, :foil))
    @test all(c -> c.kind === :obstacle, [c for c in st.components if c.part === :shield])
    @test nelements(st) == nelements(t) - length(elements(t, :shield))
    # The build status has one sentence per line.
    @test "Retained outside cavity for laser deposition: foil." in split(dr.status[], '\n') &&
          occursin("\nCavity closed by apertures (", dr.status[]) &&
          occursin("View factors balanced.", dr.status[])
    sum_lines = split(cavity_summary(dr), '\n')
    @test "Outside cavity (laser elements only): foil" in sum_lines &&
          "Outside cavity (obstacles only): shield" in sum_lines
    cut = power()
    # The far wing of a quad deposits about 1e-20 TW on the shield, whose surfaces are on
    # the row of surfaces below 0.1%. The label of that row counts its surfaces, and the
    # count differs between the two targets, so the row is compared by its power.
    minor(d) = sum((v for (k, v) in d if occursin("< 0.1%", k)); init = 0.0)
    named(d) = filter(p -> !occursin("< 0.1%", p.first), d)
    @test keys(named(cut)) == keys(named(whole)) && abs(minor(cut) - minor(whole)) < 1e-9 &&
          all(k -> isapprox(cut[k], whole[k]; rtol = 1e-9, atol = 1e-9), keys(named(whole)))
    # The drive balances the cavity's view factors and leaves the foil's rows raw.
    F = dr.scenario[].model.F
    inside = [e for e in 1:nelements(st) if st.components[st.elem_comp[e]].part !== :foil]
    @test all(x -> isapprox(x, 1; atol = 1e-9), sum(F[inside, :]; dims = 2))
    @test all(<(0.5), sum(F[elements(st, :foil), :]; dims = 2))

    # A beam aimed at the shield makes the drive stale. The next build gives the shield
    # elements, and the shield then absorbs that quad.
    @test !drive_stale(s)
    aim_at(argmin(k -> ports[k][1], eachindex(ports)), "-5.0")
    @test drive_stale(s) && dr.result[] === nothing
    build_scenario!(s)
    @test !drive_stale(s) && all(r -> r.held, [r for r in cavity_rows(dr) if r.name in (:foil, :shield)])
    @test occursin("\nRetained outside cavity for laser deposition: foil, shield.", dr.status[])
    @test power()["shield"] > 1 && nelements(dr.scenario[].target) == nelements(t)
end

@testset "a cavity point inside a hollow capsule (no GL)" begin
    # The capsule is a shell with an outer face and an inner face that faces the cavity
    # point at its center. The cavity is the space between the shell and the hohlraum.
    can = merge_meshes(cylinder_mesh(1.5, -2.0, 2.0; nz = 4, nphi = 48),
                       annulus_mesh(0.6, 1.5, 2.0; nr = 2, nphi = 48, up = false),
                       annulus_mesh(0.6, 1.5, -2.0; nr = 2, nphi = 48))
    shell = merge_meshes(sphere_mesh(0.5; ntheta = 12, nphi = 24),
                         sphere_mesh(0.45; ntheta = 12, nphi = 24, outward = false))
    t = Target([Component(:hohlraum, can, gold()), Component(:shell, shell, gold())])
    O = Briareus.Vec3(0, 0, 0)
    beams = nif_quads()[1:4]
    @test Controllers._encloses(t, :shell, Set([:shell]), O)
    @test !Controllers._encloses(t, :hohlraum, Set([:hohlraum, :shell]), O)      # open at its entrance holes
    # The selection moves from the sealed pocket inside the shell to the space outside it.
    o = Controllers._build_scenario(t, beams; cavity = (O, Set{Symbol}()))
    outer = count(e -> norm(t.elem_centroid[e]) > 0.47, elements(t, :shell))
    @test isempty(o.restored) && o.film === nothing && o.moved.shell === :shell && norm(o.moved.point) > 0.5
    @test length(elements(o.s.target, :shell)) == outer && length(elements(o.s.target, :hohlraum)) == length(elements(t, :hohlraum))
    # A shell marked as a thin film is not a film across the cavity, and the drive keeps it.
    f = Controllers._build_scenario(t, beams; cavity = (O, Set([:shell])))
    @test f.restored == [:shell] && f.film === nothing && nelements(f.s.target) == nelements(o.s.target)
    # A tent around the capsule closes the space outside the shell into a pocket. A hole at
    # each pole lets a few rays from a point in the pocket escape, so the pocket is not
    # sealed. The hohlraum still encloses the point without the tent, and the cavity
    # without the tent is several times larger, so the tent is treated as a film.
    tent = merge_meshes(cylinder_mesh(0.7, -0.7, 0.7; nz = 4, nphi = 24),
                        annulus_mesh(0.25, 0.7, 0.7; nr = 2, nphi = 24, up = false),
                        annulus_mesh(0.25, 0.7, -0.7; nr = 2, nphi = 24))
    tt = Target([Component(:hohlraum, can, gold()), Component(:shell, shell, gold()), Component(:tent, tent, gold())])
    Q = Briareus.Vec3(0.6, 0, 0)
    pocket = Controllers._cavity(tt, Q, Set{Symbol}())[1]
    @test pocket.escape > 1e-3 && !Controllers._sealed(pocket) && Controllers._cavity_parts(pocket) == [:tent, :shell]
    p = Controllers._build_scenario(tt, beams; cavity = (Q, Set{Symbol}()))
    @test p.film === :tent && p.moved === nothing && isempty(p.restored) && !(:tent in component_names(p.s.target))
    @test length(elements(p.s.target, :shell)) == outer && length(elements(p.s.target, :hohlraum)) == length(elements(tt, :hohlraum))
    @test sum(p.enc.source.elem_area[p.enc.kept]) > 3 * sum(pocket.source.elem_area[pocket.kept])
end

@testset "CAD remeshing in the background (no GL)" begin
    # a key asked for while it is being computed is computed once
    calls = Threads.Atomic{Int}(0)
    cache = Dict{Any,Any}()
    tasks = [Threads.@spawn Controllers._cached(() -> (Threads.atomic_add!(calls, 1); sleep(0.3); 42),
                                                cache, :k) for _ in 1:4]
    @test all(==(42), fetch.(tasks)) && calls[] == 1

    dir = mktempdir()
    src = joinpath(dir, "work.vrw")
    write(src, synthetic_workspace())
    s = DesignSession(resolution = :coarse)
    import_visrad_workspace!(s, src)
    record!(s)                                                # as a window does after each event
    ts = s.target
    set_cavity!(s.drive, false)
    queue = Channel{Any}(Inf)
    s.deliver[] = f -> put!(queue, f)
    s.spawn[] = true
    i = part_index(ts, :CAD_0)
    n0 = length(elements(ts.target[], :CAD_0))
    # For an element size not meshed yet, the edit is committed immediately, and the part is
    # drawn from the facets of its file (4) until it is remeshed on a worker. A drive
    # requested meanwhile waits for it.
    @test edit_part!(ts, i, :h, "0.31")
    record!(s)
    @test ts.parts[][i].values[:h] == 0.31 && ts.pending[] == Set([:CAD_0])
    @test length(elements(ts.target[], :CAD_0)) == 4 && occursin("remeshing CAD_0", target_summary(ts))
    build_scenario!(s)
    @test s.build_queued[] && !s.drive.building[] && task_status(s, :drive)[1] === :busy
    @test occursin("Waiting for CAD_0", s.drive.status[])
    drain_until(() -> isempty(ts.pending[]) && s.drive.scenario[] !== nothing && !s.drive.building[] &&
                      s.drive.result[] !== nothing, queue)
    n1 = length(elements(ts.target[], :CAD_0))
    @test n1 > 4 && n1 != n0 && !drive_stale(s) && !s.build_queued[]
    # Both sizes are meshed now, so undo and redo start no job.
    @test undo!(s) && isempty(ts.pending[]) && ts.parts[][i].values[:h] == 0
    @test length(elements(ts.target[], :CAD_0)) == n0
    @test redo!(s) && isempty(ts.pending[]) && length(elements(ts.target[], :CAD_0)) == n1
    # With two edits in a row, the job of the second supersedes that of the first. The
    # target is built from the design as it is when the meshing is done, so a move made
    # meanwhile is kept.
    @test edit_part!(ts, i, :h, "0.27") && edit_part!(ts, i, :h, "0.23")
    j = part_index(ts, :Marker)
    @test edit_part!(ts, j, :x, "1.0") && ts.pending[] == Set([:CAD_0])
    drain_until(() -> isempty(ts.pending[]), queue)
    @test ts.parts[][i].values[:h] == 0.23 && ts.parts[][j].values[:x] == 1.0
    n2 = length(elements(ts.target[], :CAD_0))
    # the same as an inline build
    s.spawn[] = false
    s.deliver[] = f -> f()
    ref = build_target(ts)
    @test n2 == count(==(findfirst(c -> c.name === :CAD_0, ref.components)), ref.elem_comp)
    # A session saved with a size not meshed yet loads immediately in a window.
    f = joinpath(dir, "cad.briar.toml")
    edit_part!(ts, i, :h, "0.19")
    save_session(f, s)
    s2 = DesignSession(resolution = :coarse)
    s2.deliver[] = g -> put!(queue, g)
    s2.spawn[] = true
    clear_caches!()                                           # as in a new window
    load_session!(s2, f)
    @test s2.target.pending[] == Set([:CAD_0]) && length(elements(s2.target.target[], :CAD_0)) == 4
    drain_until(() -> isempty(s2.target.pending[]), queue)
    @test length(elements(s2.target.target[], :CAD_0)) == length(elements(ts.target[], :CAD_0))
    # a window closed while a part remeshes: the drive meshes it inline
    @test edit_part!(s2.target, i, :h, "0.17") && !isempty(s2.target.pending[])
    Controllers._abandon_jobs!(s2)
    s2.spawn[] = false
    s2.deliver[] = g -> g()
    build_scenario!(s2)
    @test isempty(s2.target.pending[]) && s2.drive.scenario[] !== nothing
    while isready(queue)                                      # the dropped job's delivery
        take!(queue)()
    end
end

@testset "bounded caches of CAD and targets (no GL)" begin
    # the cache keeps its most recently used entries: a lookup makes an entry the most recent
    c = Controllers._LRU{Int,String}(3)
    foreach(k -> (c[k] = string(k)), 1:3)
    @test length(c) == 3 && get(c, 1, nothing) == "1" && get(c, 9, nothing) === nothing
    c[4] = "4"                                               # 2 is the least recent
    @test !haskey(c, 2) && all(k -> haskey(c, k), (1, 3, 4)) && length(c) == 3
    @test c[3] == "3"
    c[5] = "5"                                               # then 1
    @test !haskey(c, 1) && c.order == [4, 3, 5]
    c[4] = "four"                                            # stored again: no entry dropped
    @test c[4] == "four" && length(c) == 3 && c.order == [3, 5, 4]
    delete!(c, 3)
    @test !haskey(c, 3) && c.order == [5, 4] && isempty(empty!(c)) && isempty(c.order)
    # the CAD caches are bounded and typed
    caches = (Controllers._VRW_PARTS, Controllers._VRW_CACHE, Controllers._STL_CACHE,
              Controllers._STL_SOLIDS, Controllers._TARGETS)
    @test all(x -> x isa Controllers._LRU && x.kept > 0 && isconcretetype(valtype(x.data)), caches)
    @test all(x -> keytype(x.data) !== Any, caches)
    # `_cached` computes an entry once and takes it from the cache afterwards
    n = Ref(0)
    lru = Controllers._LRU{Int,Vector{Int}}(2)
    f(k) = Controllers._cached(() -> (n[] += 1; [k]), lru, k)
    @test f(1) == [1] && f(1) === f(1) && n[] == 1
    @test f(2) == [2] && f(3) == [3] && n[] == 3 && !Controllers._iscached(lru, 1)
    @test f(1) == [1] && n[] == 4                             # dropped, so computed again
    # a build fills the caches, and clear_caches! empties every one of them
    dir = mktempdir()
    stl = joinpath(dir, "plate.stl")
    write_stl(stl, cylinder_mesh(0.5, -0.5, 0.5; nz = 2, nphi = 16))
    s = DesignSession(resolution = :coarse)
    @test add_part!(s.target, :mesh; name = :plate, file = stl, z = 8.0)
    filled = (Controllers._PART_MEMO, Controllers._STL_CACHE, Controllers._TARGETS)
    @test all(!isempty, filled)
    @test all(k -> k isa Controllers._StlKey, Controllers._STL_CACHE.order)
    t = s.target.target[]
    @test clear_caches!() === nothing
    @test all(isempty, (filled..., caches..., Controllers._FIT_MEMO))
    # The design is unchanged, and the next edit reads and meshes the file again.
    @test s.target.target[] === t && edit_part!(s.target, part_index(s.target, :plate), :z, "8.5")
    @test all(!isempty, filled) && :plate in component_names(s.target.target[])
end

@testset "target builds and capsule fits in the background (no GL)" begin
    dir = mktempdir()
    src = joinpath(dir, "work.vrw")
    write(src, synthetic_workspace())
    s = DesignSession(resolution = :coarse)
    import_visrad_workspace!(s, src)
    set_cavity!(s.drive, false)
    record!(s)
    ts = s.target
    queue = Channel{Any}(Inf)
    s.deliver[] = f -> put!(queue, f)
    s.spawn[] = true
    BACKGROUND_TRIANGLES[] = 0                                # every new target on a worker
    try
        # An edit commits its inputs immediately, and the target arrives later from a
        # worker. A drive requested before that waits for the target.
        j = part_index(ts, :Marker)
        t0, g0 = ts.target[], ts.ghost[]
        @test edit_part!(ts, j, :x, "0.7")
        record!(s)
        @test ts.parts[][j].values[:x] == 0.7 && ts.building[] && !target_ready(ts)
        @test ts.target[] === t0 && ts.ghost[] === g0 && occursin("building the target", target_summary(ts))
        build_scenario!(s)
        @test s.build_queued[] && occursin("Waiting for the target", s.drive.status[])
        drain_until(() -> target_ready(ts) && s.drive.result[] !== nothing && !s.drive.building[], queue)
        @test ts.ghost[] !== g0 && !drive_stale(s)
        @test only(c for c in ts.ghost[].components if c.name === :Marker).mesh.vertices ≈
              only(c for c in g0.components if c.name === :Marker).mesh.vertices .+ Ref(Briareus.Vec3(0.7, 0, 0))
        # With two edits in a row, the build of the second supersedes that of the first.
        t1 = ts.target[]
        @test edit_part!(ts, part_index(ts, :Rectangle_0), :y, "0.1") &&
              edit_part!(ts, part_index(ts, :Rectangle_0), :y, "0.2")
        @test drive_stale(s)                                  # the target is not the drive's
        drain_until(() -> target_ready(ts), queue)
        ref = Target([c for c in build_target(ts).components if !(c.name in ts.excluded[])])
        @test ts.target[] !== t1 && ts.target[].elem_centroid ≈ ref.elem_centroid
        # parts added while the target builds get distinct names
        @test add_part!(ts, :disk; z = 3.0) && add_part!(ts, :disk; z = 4.0)
        @test [p.name for p in ts.parts[][end-1:end]] == [:disk_1, :disk_2]
        # The checks wait for the target, which in this test is built on the spot.
        @test remove_part!(ts, length(ts.parts[]) - 1) && ts.building[]     # a design not built yet
        start_clearance!(s; spawn = false)
        @test !ts.building[] && !(:disk_1 in component_names(ts.target[])) &&
              :disk_2 in component_names(ts.target[])
        drain_until(() -> target_ready(ts), queue)            # (the dropped job's delivery)
        remove_part!(ts, length(ts.parts[]))
        drain_until(() -> target_ready(ts), queue)
        @test !any(p -> p.kind === :disk, ts.parts[]) && !(:disk_2 in component_names(ts.target[]))
        # an undo bringing a component back restores the checks' roles of the saved design
        # once its target is built (not the defaults a new component gets)
        record!(s)
        set_role!(s.review, :Rectangle_0, :none)
        record!(s)
        @test remove_part!(ts, part_index(ts, :Rectangle_0))
        drain_until(() -> target_ready(ts), queue)
        record!(s)
        empty!(Controllers._TARGETS)                          # built again, on a worker
        @test undo!(s) && part_index(ts, :Rectangle_0) !== nothing && ts.building[]
        drain_until(() -> target_ready(ts), queue)
        @test :Rectangle_0 in component_names(ts.target[])
        @test !(:Rectangle_0 in s.review.targets[]) && !(:Rectangle_0 in s.review.hardware[])

        # For the capsule role of a CAD part, its sphere is fitted on a worker and the role
        # is given then.
        np = length(ts.parts[])
        i = part_index(ts, :CAD_0)
        given = Ref(false)
        @test set_part_role!(ts, i, :observed; done = () -> (given[] = true))
        @test ts.fitting[] == Set([:CAD_0]) && length(ts.parts[]) == np && !target_ready(ts) && !given[]
        @test occursin("fitting the capsule to CAD_0", target_summary(ts))
        build_scenario!(s)
        @test s.build_queued[]
        drain_until(() -> target_ready(ts) && !s.build_queued[] && s.drive.result[] !== nothing &&
                          !s.drive.building[], queue)
        capsule(t) = only(c for c in t.components if c.name === :CAD_0)
        middle(c) = sum(c.mesh.vertices) / length(c.mesh.vertices)
        cap = capsule(s.drive.scenario[].target)
        @test given[] && length(ts.parts[]) == np && observed_name(ts) === :CAD_0 && !(:CAD_0 in ts.excluded[])
        @test cap.surface isa Briareus.SphereSurface && capsule(ts.target[]) === cap
        tri = only(part_components(ts.parts[][i], ts.mesh[].h; frame = part_frames(ts)[:CAD_0], raw = true)).mesh.vertices
        @test all(v -> abs(norm(v - middle(cap)) - cap.surface.radius) < 1e-6, tri)
        # a fit made stale by an undo is dropped
        record!(s)
        @test undo!(s) && observed_name(ts) === nothing
        @test set_part_role!(ts, part_index(ts, :CAD_0), :observed) && !isempty(ts.fitting[])
        @test undo!(s) && isempty(ts.fitting[])
        sleep(0.5)                                            # the fit's delivery arrives, dropped
        drain_until(() -> target_ready(ts), queue)
        @test observed_name(ts) === nothing && !(capsule(ts.target[]).surface isa Briareus.SphereSurface)
        # a part moved while its sphere is fitted is fitted again where it is
        @test set_part_role!(ts, part_index(ts, :CAD_0), :observed)
        @test edit_part!(ts, part_index(ts, :CAD_0), :x, "0.5")
        drain_until(() -> target_ready(ts) && observed_name(ts) === :CAD_0, queue)
        cap2 = capsule(ts.target[])
        @test middle(cap2) ≈ middle(cap) + Briareus.Vec3(0.5, 0, 0) && cap2.surface.radius ≈ cap.surface.radius
        # When a window closes during a target build, the session still contains the
        # design's target.
        @test edit_part!(ts, j, :x, "0.9") && ts.building[]
        Controllers._abandon_jobs!(s)
        s.spawn[] = false
        s.deliver[] = f -> f()
        @test await_target!(ts) && !ts.building[]
        @test only(c for c in ts.ghost[].components if c.name === :Marker).mesh.vertices ≈
              only(c for c in g0.components if c.name === :Marker).mesh.vertices .+ Ref(Briareus.Vec3(0.9, 0, 0))
        while isready(queue)                                  # the dropped jobs' deliveries
            take!(queue)()
        end
        @test !ts.building[]
    finally
        BACKGROUND_TRIANGLES[] = 30_000
    end
end

@testset "retune to a reference drive (no GL)" begin
    s = DesignSession(resolution = :coarse)
    dir = mktempdir()
    beams = s.beams.beams[]
    pul = cone_fraction_pulses(beams, [0.0, 1.0, 3.0, 4.0], [0.0, 100.0, 300.0, 0.0],
                               [0.3, 0.3, 0.25, 0.25])
    table = write_pulse_table(joinpath(dir, "reference.csv"), pul)
    out = joinpath(dir, "retuned.csv")
    retune_to_reference!(s, table, out)                                 # no drive yet
    @test occursin("Compute the drive first", s.drive.retune_status[])
    @test !isfile(out)
    build_scenario!(s)
    s.beams.enabled[] = [nif_bundle(b) != "31" for b in beams]          # bundle 31 down
    retune_to_reference!(s, table, out; cap = 1.5)
    @test !s.drive.retune_running[]
    @test startswith(s.drive.retune_status[], "46 quad powers")
    back = read_pulse_table(out)
    # every quad keyed (the table loads for the whole beam table), bundle 31's off
    @test length(back) == 48
    @test all(iszero, back[:Q31T].p) && all(iszero, back[:Q31B].p)
    @test all(p -> iszero(p(0.0)) && iszero(p(4.0)), values(back))   # off where the reference is
    # The job removes mode 1 of the dropped bundle and keeps the drive, within the limits.
    v = retune_pulses(s.drive.scenario[], beams, s.beams.enabled[], pul; cap = 1.5)
    ε1(h) = maximum(mode_amplitude(h.ylm[:, k], 1) for k in eachindex(h.time))
    @test ε1(v.before) > 0.01
    @test ε1(v.after) < ε1(v.before) / 10
    @test maximum(abs.(v.after.Tr .- v.reference.Tr)) < 0.5
    @test all(v.pulses[k](τ) <= 1.5 * pul[first(b.group for b in beams if Symbol(b.quad) == k)](τ) + 1e-9
              for k in keys(v.pulses) for τ in (1.0, 3.0))
    # per group, from the same table
    vg = retune_pulses(s.drive.scenario[], beams, s.beams.enabled[], pul; by = :group, cap = 1.5)
    @test Set(keys(vg.pulses)) == Set(keys(pul))
    @test_throws ArgumentError retune_pulses(s.drive.scenario[], beams, s.beams.enabled[],
                                             Dict(:x => PulseShape([0.0, 1.0], [1.0, 1.0])))
    @test_throws ArgumentError retune_pulses(s.drive.scenario[], beams, fill(false, length(beams)), pul)
end
