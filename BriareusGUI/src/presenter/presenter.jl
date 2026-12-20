# This file defines the presenter and the refresh that sets the presenter's properties and
# rows from the session, with one function per panel.

# ---------------------------------------------------------------- presenter

const _MODEL_ROWS = (treeModel = TreeItem, partFieldModel = FieldRow,
                     stepModel = StepRow,
                     windowModel = WindowRow, beamModel = BeamRow, modeModel = ModeRow,
                     powerModel = PowerRow, optModeModel = ModeRow, paramModel = ParamRow,
                     compModel = CompRow, clearModel = ClearRow, clearGroupModel = ClearGroupRow,
                     talisCompModel = CompRow, ruleModel = RuleRow, findingModel = FindingRow, talisModel = TalisRow,
                     noteModel = NoteRow, sweepModel = SweepRowItem, diagModel = DiagRow,
                     folderModel = FolderRow,
                     issueModel = IssueRow, diagImageModel = ImageRow, busyModel = BusyRow)

"""
    Presenter(sess::DesignSession; queue = Channel{Any}(Inf))

The state that a window shows for a `DesignSession`, independent of the window toolkit.

- `shown` contains the properties by key, and `rows` contains the rows of each model by
  name (`_MODEL_ROWS`).
- `emit` receives each [`Change`](@ref) immediately. Without `emit`, the changes collect
  in `changes` until [`take_changes!`](@ref) removes them.
- `view` is the consumer's 3D view for [`view_command!`](@ref) and
  [`view_camera`](@ref), or `nothing`.
- `queue` contains the background updates that [`tick!`](@ref) runs, and `dirty` contains
  the domains to refresh (`DIRTY_DOMAINS`).

The `br_*` functions in `COMMANDS` edit the session through the presenter that
[`with_presenter`](@ref) or [`use_presenter!`](@ref) sets for the calling task.
"""
mutable struct Presenter
    sess::DesignSession
    rows::Dict{Symbol,Vector}
    shown::Dict{String,Any}
    changes::Vector{Change}
    emit::Any                                      # a function of one `Change`, or `nothing`
    view::Any
    queue::Channel{Any}
    dirty::Base.RefValue{UInt16}
    session_path::String                           # the session file, once saved or opened
    last_refresh::Float64                          # `time()` at the last refresh
    domain::Symbol                                 # the dirty domain under refresh, or `:shell`
    busy_since::Dict{String,Float64}               # `time()` when a calculation first appeared (`_busy_rows`)
end

function Presenter(sess::DesignSession; queue::Channel{Any} = Channel{Any}(Inf))
    rows = Dict{Symbol,Vector}(k => R[] for (k, R) in pairs(_MODEL_ROWS))
    sh = Presenter(sess, rows, Dict{String,Any}(), Change[], nothing, nothing, queue,
                   Ref(_DIRTY_ALL), "", 0.0, :shell, Dict{String,Float64}())
    _set!(sh, "diagCategory", "xray_power")
    _set!(sh, "pulseShapeKeys", [String(k) for k in PULSE_SHAPES])
    _set!(sh, "pulseShapeLabels", [PULSE_SHAPE_LABELS[k] for k in PULSE_SHAPES])
    _set!(sh, "facilityKeys", [String(f) for f in FACILITIES])
    _set!(sh, "facilityLabels", [FACILITY_LABELS[f] for f in FACILITIES])
    _set!(sh, "resultsRequest", "")
    _set!(sh, "popupRequest", "")
    _set!(sh, "helpRequest", "")
    _set!(sh, "sessionPath", "")
    _set!(sh, "canUndo", false)
    _set!(sh, "canRedo", false)
    _set!(sh, "visradSource", "")
    _set!(sh, "cadPrompt", "")
    for k in ("compInfo", "selTitle", "partKind", "partSummary", "partName", "partFile", "bn_z", "bn_r", "bn_phi",
              "bn_defocus", "bn_power", "bn_aim_x", "bn_aim_y", "bn_aim_z", "bnInfo", "bnCluster")
        _set!(sh, k, "")
    end
    _set!(sh, "bnMirrored", false)
    _set!(sh, "bnSpread", fill("", length(SET_FIELDS)))
    _set!(sh, "bnSplit", 0)
    _set!(sh, "bnMerge", 0)
    _set!(sh, "bnPowerUnit", "beam")
    _set!(sh, "clusterNames", String[])
    _set!(sh, "aimChoices", ["Target chamber (TCC)"])
    _set!(sh, "bnAimFrame", 0)
    _set!(sh, "bnAimFrameLabel", "")
    _set!(sh, "beamNames", String[])
    _set!(sh, "cutSettingsRequest", false)
    _set!(sh, "facility", "nif")
    for k in ("partTwoSided", "partInward", "partAperture", "partCopy", "partSourceExists", "partLehClosure", "partCapsuleMesh",
              "partHohlraum")
        _set!(sh, k, false)
    end
    _set!(sh, "partMixed", String[])
    _set!(sh, "bnOn", 0)
    _set!(sh, "bnMatrix", "")
    _set!(sh, "compDisplay", 0)
    _set!(sh, "displayLabels", [DISPLAY_LABELS[m] for m in DISPLAY_MODES])
    _set!(sh, "partTopEnd", 1)
    _set!(sh, "partBottomEnd", 1)
    _set!(sh, "partProfile", 0)
    _set!(sh, "partSectionZ", String[])
    _set!(sh, "partSectionR", String[])
    _set!(sh, "partGeometryLabels", String[])
    _set!(sh, "partGeometryValues", String[])
    _set!(sh, "pairLabels", String[])
    _set!(sh, "pairValues", String[])
    _set!(sh, "pairPending", false)
    _set!(sh, "partFrame", 0)
    _set!(sh, "moveFrames", String[])
    _set!(sh, "moveFrame", 0)
    _set!(sh, "moveAxis", 2)
    _set!(sh, "moveStep", "0.1")
    _set!(sh, "triadAxes", 0)
    _set!(sh, "triadAxesLabels", collect(String, TRIAD_AXES_LABELS))
    _set!(sh, "partRole", 0)
    _set!(sh, "partRoleAllowed", fill(true, length(PART_ROLES)))
    _set!(sh, "partFilm", false)
    _set!(sh, "cavitySummary", "")
    _set!(sh, "partInDrive", true)
    _set!(sh, "partInChecks", true)
    _set!(sh, "partIncludeError", "")
    _set!(sh, "roleLabels", [PART_ROLE_LABELS[r] for r in PART_ROLES])
    _set!(sh, "pieceRoleLabels", [PIECE_ROLE_LABELS[r] for r in PIECE_ROLES])
    _set!(sh, "pieceRoleable", false)
    _set!(sh, "pieceRole", 0)
    _set!(sh, "pieceRoleAllowed", fill(false, length(PIECE_ROLES)))
    _set!(sh, "partCoords", 0)
    _set!(sh, "frameLabels", [FRAME_LABELS[:tcc]])
    _set!(sh, "stepKindLabels", [PART_STEP_LABELS[k] for k in PART_STEP_KINDS])
    _set!(sh, "placementNote", "")
    _set!(sh, "windowNumber", 0)
    _set!(sh, "hasHohlraum", false)
    _set!(sh, "cadUnprepared", false)
    _set!(sh, "framePort", "")
    _set!(sh, "frameTriad", false)
    _set!(sh, "frameInfo", "")
    _set!(sh, "assemblyInfo", "")
    _set!(sh, "assemblyChoices", ["Top level"])
    _set!(sh, "portChoices", String[])
    _set!(sh, "frameCount", 0)
    _set!(sh, "tfFrames", [FRAME_LABELS[:tcc]])
    for k in ("tfFrom", "tfTo", "tfInput", "tfOutput")
        _set!(sh, k, 0)
    end
    _set!(sh, "tfDirection", false)
    _set!(sh, "tfIn", ["0", "0", "0"])
    _set!(sh, "tfOut", ["0", "0", "0"])
    _set!(sh, "tfError", "")
    _set!(sh, "ortho", false)
    _set!(sh, "turntable", true)
    for (obs, mask) in _dirty_sources(sess)
        on(_ -> _mark!(sh.dirty, mask), obs)
    end
    _refresh!(sh)
    return sh
end

# The observables of a session that the window shows, each with the mask of the domains a
# change of it marks. Most mark every domain: only an observable whose readers are known
# marks fewer, and a new one belongs in the first list until its readers are checked
# (the test "dirty domains" compares a refresh of the marked domains with a full one).
function _dirty_sources(sess::DesignSession)
    ts, bt, dr, st, rv, tl, v, tm, sw = sess.target, sess.beams, sess.drive, sess.optimize, sess.review,
                                        sess.talis, sess.view, sess.time, sess.sweep
    cm = sess.corridor
    all = Any[sess.roe.report, sess.roe.status, sess.roe.picked, sess.roe.outage, sess.status, sess.meshing, sess.cad_changed, ts.mesh, ts.resolution,
              ts.parts, ts.target, ts.error, ts.pending, ts.building, ts.fitting, ts.active_foil,
              bt.beams, bt.enabled, bt.preset, bt.by, bt.path, bt.error, bt.warnings,
              dr.scenario, dr.building, dr.result, dr.evaluating, dr.field, dr.view,
              dr.cavity, dr.cavity_point, dr.films, dr.omitted, dr.beam_model, dr.profile,
              dr.spot_radius, dr.status, dr.retune_running, dr.unconverted_ratio,
              dr.retune_status, dr.wall_cavity,
              st.by, st.fields, st.deltas, st.objective, st.weights, st.hold_drive, st.keepout,
              st.keepout_min, st.capsule_keepout, st.capsule_min, st.spill, st.uniformity, st.iterations,
              st.max_evaluations, st.running, st.status,
              st.error, st.result, bt.cluster, bt.aim_frame, ts.frames, v.extra,
              sw.subject, sw.frame, sw.axis, sw.start, sw.stop,
              sw.step, sw.clearance, sw.los, sw.los_theta,
              sw.los_phi, sw.los_object, sw.capture, sw.optimize,
              sw.quality, sw.running, sw.status,
              sw.error, sw.result, sw.selected,
              rv.targets, rv.hardware, rv.peak_fraction, rv.wings, rv.errors, rv.quality,
              rv.running, rv.status, rv.error, rv.report, cm.radius, cm.shown, cm.map, cm.status,
              cm.surface, cm.point, cm.normal, cm.extent, cm.error,
              tl.capture, tl.hardware, tl.diagnostics, tl.tolerance, tl.pivot, tl.pivot_point, tl.omega1,
              tl.incidence_power, tl.incidence_area,
              tl.running, tl.status, tl.error, tl.report, tl.tight, tl.hide_curved, tl.focus, tl.pinch,
              v.display, v.selection, v.hidden_beams, v.shown_1w, v.shown_2w, bt.unconverted,
              v.triads, tm.pulses, tm.history, tm.retune, tm.diagnostics,
              tm.catalog, tm.issues, tm.running,
              tm.status, tm.prepulse, tm.threshold, tm.irradiance, tm.checking, tm.models]
    # the viewer's options, which the View menu and the cut settings show
    view = Any[v.beams, v.beam_color, v.show_off, v.omega1_contour, v.cut_components, v.beam_length, v.cutaway,
               v.cut_kind, v.cut_axis, v.cut_range, v.cut_point, v.cut_normal, v.cut_shift,
               v.cut_line, v.cut_rotation, v.cut_azimuth, v.cut_width, v.camera, v.color_limits, v.color_log]
    # the progress of a job: its panel, its row of the model tree and the list of running jobs
    progress(d) = _dirty_mask(d, :tree, :view)
    return Pair{Any,UInt16}[[o => _DIRTY_ALL for o in all];
                            [o => _dirty_mask(:view) for o in view];
                            # the coloring: the viewer's options, and the mode of the Time tab
                            v.color => _dirty_mask(:view, :time, :drive);
                            tm.cursor => _dirty_mask(:time);
                            tm.chart => _dirty_mask(:time);
                            v.beam_sort => _dirty_mask(:beams);
                            v.expanded => _dirty_mask(:tree);
                            v.tree_filter => _dirty_mask(:tree);
                            st.evaluations => progress(:optimize);
                            st.iteration => progress(:optimize);
                            rv.progress => progress(:review);
                            sw.progress => progress(:sweep);
                            tm.progress => progress(:time)]
end

# Report `c` to the consumer: immediately through `emit`, or through the change log.
_emit!(sh::Presenter, c::Change) = (sh.emit === nothing ? push!(sh.changes, c) : sh.emit(c); nothing)

"""
    take_changes!(sh::Presenter) -> Vector{Change}

Remove and return the changes that `sh` has collected since the last call, in order. A
presenter with an `emit` function collects none.
"""
take_changes!(sh::Presenter) = splice!(sh.changes, 1:length(sh.changes))

# Set a property and report it, unless the value is unchanged.
function _set!(sh::Presenter, key::String, val)
    haskey(sh.shown, key) && isequal(sh.shown[key], val) && return
    sh.shown[key] = val
    _emit!(sh, Change(:property, key, val, sh.domain))
    return
end

"""
    user_error(text, names = ()) -> String

Return an error message as a sentence for the window. A leading `"name: "` is removed when
`name` is in `names`, because the error is then shown beside that selected item. The first
letter is capitalized, and a final period is added. An empty text is returned unchanged.
"""
function user_error(text::AbstractString, names = ())
    isempty(text) && return ""
    m = match(r"^([\w.-]+): (.+)$"s, text)
    s = m !== nothing && m[1] in names ? m[2] : text
    s = uppercasefirst(strip(s))
    return endswith(s, r"[.!?]") ? String(s) : s * "."
end

# Set the error property `key` to `text` as a sentence ([`user_error`](@ref)). A prefix
# that names a selected node is removed.
function _set_error!(sh::Presenter, key::String, text::AbstractString)
    names = String[last(split(id, ':'; limit = 2)) for id in selected_ids(sh.sess.view)]
    _set!(sh, key, user_error(text, names))
end

# Run the refresh function `f` of dirty domain `d`. The changes that `f` reports carry `d`.
function _refresh_domain!(f, sh::Presenter, d::Symbol)
    sh.domain = d
    try
        f(sh)
    finally
        sh.domain = :shell
    end
    return
end

# Report a property or a model row again. The consumer then shows the presenter's value
# in place of an edit that the presenter rejected.
_resend!(sh::Presenter, key::String) =
    haskey(sh.shown, key) ? _emit!(sh, Change(:property, key, copy(sh.shown[key]))) : nothing
_resend_row!(sh::Presenter, name::Symbol, i::Integer) =
    i <= length(sh.rows[name]) ? _emit!(sh, Change(:row, name, Int(i))) : nothing

const _PRESENTER_KEY = :briareus_presenter

"""
    current_presenter() -> Union{Nothing,Presenter}

Return the presenter that the calling task's commands act on, or `nothing`.
"""
current_presenter() = get(task_local_storage(), _PRESENTER_KEY, nothing)::Union{Nothing,Presenter}

"""
    with_presenter(f, sh::Presenter)

Call `f()` with `sh` as the presenter for the `br_*` commands, and return its value.
"""
with_presenter(f, sh::Presenter) = task_local_storage(f, _PRESENTER_KEY, sh)

"""
    use_presenter!(sh::Union{Nothing,Presenter})

Set `sh` as the presenter for the commands that the calling task runs from now on.
`nothing` removes the setting.
"""
function use_presenter!(sh::Union{Nothing,Presenter})
    sh === nothing ? delete!(task_local_storage(), _PRESENTER_KEY) : task_local_storage(_PRESENTER_KEY, sh)
    return sh
end

# The camera for a command that needs the view direction: the consumer's camera, or the
# session's saved pose. The field of view defaults to the 3D view's 30°.
function _camera(sh::Presenter)
    pose = something(view_camera(sh.view), sh.sess.view.camera[], Some(nothing))
    pose === nothing && throw(ArgumentError("the 3D view has no camera yet"))
    return (; pose..., fov = get(pose, :fov, 30.0))
end

# The forward and up directions of a camera pose, as the 3D view derives them.
function _camera_frame(pose)
    eye, lookat, up = Briareus.Vec3(pose.eye...), Briareus.Vec3(pose.lookat...), Briareus.Vec3(pose.up...)
    f = normalize(lookat - eye)
    r = cross(f, up)
    r = norm(r) < 1e-9 ? normalize(cross(f, abs(f[3]) < 0.9 ? Briareus.Vec3(0, 0, 1) : Briareus.Vec3(1, 0, 0))) :
        normalize(r)
    return f, cross(r, f)
end

_num(x::Real) = isfinite(x) ? Controllers.display_number(x) : ""
# Format `x` to `d` decimals. A value that rounds to zero prints without a sign ("0.000",
# not "-0.000").
function _fix(x::Real, d::Integer = 3)
    isfinite(x) || return "–"
    t = @sprintf("%.*f", d, x)
    return startswith(t, "-") && all(c -> c in "0.", t[2:end]) ? t[2:end] : t
end
# A fraction as a percentage; one that rounds to zero prints without a sign ("-0.00%").
function _pct(x::Real, d::Integer = 2)
    isfinite(x) || return "–"
    t = @sprintf("%.*f%%", d, 100x)
    return startswith(t, "-") && all(c -> c in "0.", t[2:end-2]) ? t[2:end] : t
end
# A laser power (TW) and its fraction of the delivered power: four significant digits
# and two decimals of a percent; a power below 1 GW as "< 0.001" and a fraction below
# 0.005% as "< 0.01%" (when the beams reach only the wall, the other parts sum to
# round-off, ~10⁻¹³ TW).
_power_text(p::Real) = abs(p) < 1e-3 ? "< 0.001" : @sprintf("%.4g", p)
_power_pct(x::Real) = isfinite(x) && abs(x) < 5e-5 ? "< 0.01%" : _pct(x)

"""
    _refresh!(sh::Presenter, mask = _DIRTY_ALL)

Set the presenter's properties and rows from the session. Every call updates the title,
status, and undo state. The panels update for the domains in `mask`
(`DIRTY_DOMAINS`), which contains every domain by default. `sh` is the current presenter
during the refresh.
"""
_refresh!(sh::Presenter, mask::UInt16 = _DIRTY_ALL) = with_presenter(() -> _refresh_panels!(sh, mask), sh)

function _refresh_panels!(sh::Presenter, mask::UInt16)
    sess = sh.sess
    dirty(d) = _is_dirty(mask, d)
    file = isempty(sh.session_path) ? "" : basename(sh.session_path) * " | "
    _set!(sh, "title", "Briareus | " * file * target_summary(sess.target))
    _set!(sh, "sessionPath", sh.session_path)
    _set!(sh, "canUndo", can_undo(sess))
    _set!(sh, "canRedo", can_redo(sess))
    # The Edit menu's Undo and Redo lines describe the edit that they reverse or repeat,
    # such as "Undo view change (cutaway)". The lines are updated only when the history
    # steps change.
    h = sess.history
    key = (length(h.undo), length(h.redo), objectid(h.current), h.changes[] == h.seen)
    if !isequal(get(sh.shown, "_stepLabels", nothing), key)
        sh.shown["_stepLabels"] = key
        _set!(sh, "undoLabel", _step_label("Undo", undo_text(sess)))
        _set!(sh, "redoLabel", _step_label("Redo", redo_text(sess)))
    end
    _set!(sh, "visradSource", basename(cad_source(sess, sess.visrad_source[])))
    changed = sess.cad_changed[]
    _set!(sh, "cadPrompt", isempty(changed) ? "" :
                           "These CAD files changed on disk since the session was saved:\n\n" *
                           join(cad_source.(Ref(sess), changed), "\n") *
                           "\n\nThe session currently uses the saved copies. Reload the changed files from disk?")
    _set!(sh, "status", sess.status[])
    # the projection and the orbit mode follow the camera, which a session file also sets
    pose = something(view_camera(sh.view), sess.view.camera[], (; ortho = false, turntable = true))
    _set!(sh, "ortho", pose.ortho)
    _set!(sh, "turntable", pose.turntable)
    _set!(sh, "measuring", view_measuring(sh.view))
    refresh(f, d) = dirty(d) && _refresh_domain!(f, sh, d)
    refresh(_refresh_view!, :view)
    refresh(_refresh_target!, :tree)
    refresh(_refresh_beams!, :beams)
    refresh(_refresh_selection!, :selection)
    refresh(_refresh_frames!, :tree)
    refresh(_refresh_drive!, :drive)
    refresh(_refresh_time!, :time)
    refresh(_refresh_optimize!, :optimize)
    refresh(_refresh_review!, :review)
    refresh(_refresh_talis!, :talis)
    refresh(_refresh_sweep!, :sweep)
    refresh(:tree) do sh
        tree = [TreeItem(r...) for r in model_tree(sess)]
        _set!(sh, "selectionCount", length(selected_ids(sess.view)))
        _set!(sh, "treeFilter", sess.view.tree_filter[])
        _sync_rows!(sh, :treeModel, tree)
    end
    return
end

# Return an Edit menu line for an undo or redo of the edit `text` (`undo_text`), without
# the article: "Undo change to the beams", or the bare verb without a text.
_step_label(verb::AbstractString, text::AbstractString) =
    isempty(text) ? String(verb) : verb * " " * replace(text, r"^an? " => "")

function _refresh_view!(sh::Presenter)
    v = sh.sess.view
    _set!(sh, "colorBy", String(v.color[]))
    _set!(sh, "beamStyle", String(v.beams[]))
    _set!(sh, "beamColor", String(v.beam_color[]))
    rs = sh.sess.roe
    sel = selected_beams(sh.sess)
    bs = sh.sess.beams.beams[]
    _set!(sh, "roeText", rs.status[] * (roe_stale(sh.sess) ? " (out of date)" : ""))
    _set!(sh, "roeBeamText", isempty(sel) || rs.report[] === nothing ? "" : roe_beam_text(rs, bs[sel[1]].name))
    ports = plot_payload(sh.sess, :roe_ports)
    _set!(sh, "roePorts", ports === nothing ? "" : JSON.json(ports))
    _set!(sh, "roeOutageText", roe_outage_text(rs))
    _set!(sh, "roeOutageRows", _roe_rows_json(roe_outage_rows(rs)))
    _set!(sh, "beamLength", v.beam_length[] > 0 ? _num(v.beam_length[]) : "")
    _set!(sh, "cutaway", v.cutaway[])
    _set!(sh, "showOff", v.show_off[])
    _set!(sh, "omega1Contour", String(v.omega1_contour[]))
    _set!(sh, "cutWidth", v.cut_width[])
    _set!(sh, "cutAzimuth", v.cut_azimuth[])
    _set!(sh, "cutKind", String(v.cut_kind[]))
    _set!(sh, "cutAxis", String(v.cut_axis[]))
    lo, hi = v.cut_range[]
    _set!(sh, "cutLo", isfinite(lo) ? _num(lo) : "")
    _set!(sh, "cutHi", isfinite(hi) ? _num(hi) : "")
    n = v.cut_normal[]
    # Components below the digits shown print as 0 instead of -0 or 1e-17.
    _set!(sh, "cutNormal", join((@sprintf("%.3g", abs(x) < 5e-4 ? 0.0 : x) for x in n), ", "))
    _set!(sh, "cutOffset", cut_offset(v))
    θ, φ = cut_angles(v)
    _set!(sh, "cutTheta", @sprintf("%.2f", θ))
    _set!(sh, "cutPhi", @sprintf("%.2f", φ))
    _set!(sh, "cutPoint", [_num(round(x; digits = 4) + 0.0) for x in v.cut_point[]])
    line = v.cut_line[]
    _set!(sh, "cutLine", any(!=(0), line))
    lθ, lφ = acosd(clamp(line[3], -1.0, 1.0)), mod(atand(line[2], line[1]), 360)
    _set!(sh, "cutLineText", any(!=(0), line) ? @sprintf("θ = %.1f°, φ = %.1f°", lθ, lφ) : "")
    # the Direction fields start at the line's angles (or 90°, 0°), its origin at TCC or not
    _set!(sh, "cutLineTheta", any(!=(0), line) ? @sprintf("%.2f", lθ) : "90")
    _set!(sh, "cutLinePhi", any(!=(0), line) ? @sprintf("%.2f", lφ) : "0")
    _set!(sh, "cutAtTcc", norm(Briareus.Vec3(v.cut_point[]...)) < 1e-9)
    _set!(sh, "cutRotation", v.cut_rotation[])
    t = sh.sess.target.target[]
    sel = selected_component(sh.sess)
    _set!(sh, "cutSelected", sel === nothing ? "" : component_text(t, sel))
    _set!(sh, "cutScale", 1.1 * t.scale)
    _set!(sh, "cutChoices", [String(c.name) for c in t.components if c.kind === :surface])
    _set!(sh, "cutLabels", [component_text(t, c.name) for c in t.components if c.kind === :surface])
    _set!(sh, "cutSet", sort([String(n) for n in v.cut_components[]]))
    _sync_rows!(sh, :busyModel, _busy_rows(sh))
    return
end

# Return the calculations that run in the background, as the rows of the status bar. A
# calculation without a recorded start time starts when it first appears in the rows.
function _busy_rows(sh::Presenter)
    sess = sh.sess
    dr, st, rv, tl, sw, tm = sess.drive, sess.optimize, sess.review, sess.talis, sess.sweep, sess.time
    rows = BusyRow[]
    since = sh.busy_since
    add(id, label; progress = "", started = get!(since, id, time()), cancel = false) =
        push!(rows, BusyRow(id, uppercasefirst(label), progress, started, cancel))
    count((done, total)) = "$done/$total"
    isempty(sess.meshing[]) || add("meshing", rstrip(sess.meshing[], '…'))
    waiting = Controllers.target_waiting(sess.target)
    isempty(waiting) || add("target", waiting)
    if dr.building[]
        add("drive", "drive"; started = dr.started[], cancel = true)
    elseif sess.build_queued[]
        add("drive", "drive, waiting for the target"; cancel = true)
    elseif dr.evaluating[]
        add("drive", "drive evaluation")
    end
    dr.retune_running[] && add("retune", "retune")
    st.running[] && add("optimize", "optimization"; started = st.started[], cancel = true)
    rv.running[] && add("clearance", "clearance check"; progress = count(rv.progress[]), started = rv.started[],
                        cancel = true)
    sw.running[] && add("sweep", "placement sweep"; progress = count(sw.progress[]), started = sw.started[],
                        cancel = true)
    tl.running[] && add("talis", "TaLIS checks"; started = tl.started[], cancel = true)
    tm.running[] && add("history", "drive history"; progress = count(tm.progress[]), started = tm.started[],
                        cancel = true)
    tm.checking[] && add("checks", "irradiance checks")
    filter!(kv -> any(r -> r.id == first(kv), rows), since)
    return rows
end

function _refresh_target!(sh::Presenter)
    ts = sh.sess.target
    _set!(sh, "targetResolution", String(ts.resolution[]))
    _set!(sh, "mesh_h", _num(ts.mesh[].h))
    _set!(sh, "mesh_capsule_h", _num(ts.mesh[].capsule_h))
    _set!(sh, "targetSummary", target_summary(ts))
    _set_error!(sh, "targetError", ts.error[])
    # the windows of the selected window's hohlraum (or the selected or first hohlraum part)
    i = _window_part_index(sh.sess)
    ws = i === nothing ? WindowSpec[] : ts.parts[][i].windows
    rows = [WindowRow(k, String(window_name(k)), _num(w.phi), _num(w.z), _num(w.width),
                      _num(w.height), w.open, _num(w.albedo), _num(w.conversion), w.round)
            for (k, w) in enumerate(ws)]
    _sync_rows!(sh, :windowModel, rows)
    _set!(sh, "hasHohlraum", any(p -> p.kind === :hohlraum, ts.parts[]))
    _set!(sh, "partCount", length(ts.parts[]))
    # Whether the design has CAD mesh parts and no part has a role, as after an import.
    # Properties then shows Prepare CAD target.
    _set!(sh, "cadUnprepared", !isempty(cad_prep_rows(ts)) && all(p -> part_role(p) === :none, ts.parts[]))
    # where Move into assembly can put the selection: the top level, or an assembly
    _set!(sh, "assemblyChoices", ["Top level"; [String(a.name) for a in assemblies(ts)]])
    names = component_names(ts.target[])
    obs = observed_name(ts)
    # the observed surface in the calculations: a capsule or a flat face (the map, the keep-out)
    _set!(sh, "observedKind", obs !== nothing && obs in names ? (observed_flat(ts) ? "face" : "capsule") : "")
    foil = active_foil(ts)
    _set!(sh, "hasFoil", foil !== nothing && Controllers._has_part(ts.target[], foil))
    # the foils to choose the active one from (shown with two or more)
    fs = foil_names(ts)
    _set!(sh, "foilNames", String.(fs))
    _set!(sh, "activeFoil", something(findfirst(==(foil), fs), 1) - 1)
    return
end

# Return the hohlraum part whose windows the window page and Add window edit. This is the
# part of the selected window, or the selected hohlraum part or piece otherwise, or the
# first hohlraum part when neither is selected.
function _window_part_index(sess)
    ts = sess.target
    kind, key = selection_kind(sess.view.selection[])
    if kind === :window
        w = window_of(ts, Symbol(key))
        w === nothing || return w[1]
    elseif kind in (:part, :comp)
        n = Symbol(key)
        for (i, p) in enumerate(ts.parts[])
            p.kind === :hohlraum && (p.name === n || startswith(key, String(p.name) * "_")) && return i
        end
    end
    return findfirst(p -> p.kind === :hohlraum, ts.parts[])
end

function _refresh_beams!(sh::Presenter)
    bt = sh.sess.beams
    _set!(sh, "preset", String(bt.preset[]))
    _set!(sh, "beamCount", length(bt.beams[]))
    _set!(sh, "beamsBy", String(bt.by[]))
    _set!(sh, "beamsSummary", beams_summary(bt))
    _set_error!(sh, "beamsError", bt.error[])
    _set!(sh, "beamsWarnings", join(bt.warnings[], "\n"))
    _set!(sh, "hasQuads", !isempty(bt.beams[]) && all(b -> !isempty(b.quad), bt.beams[]))
    _set!(sh, "beamNames", [b.name for b in bt.beams[]])
    _set!(sh, "facility", String(bt.facility[]))
    # A results pane is shown for each analysis that applies to the facility.
    _set!(sh, "analyses", String[String(t) for t in session_tasks(sh.sess)])
    # the facility's beam sets, which the Beams page lists
    presets = FACILITY_PRESETS[bt.facility[]]
    _set!(sh, "presetKeys", String[String(p) for p in presets])
    _set!(sh, "presetLabels", String[PRESET_LABELS[p] for p in presets])
    # Rows are shown in display order, and each row keeps the number that edits use.
    br = beam_rows(bt)
    # The power column unit is per quad when every row is a whole quad, and per beam when
    # every row is a beam. A quad is the unit whether the table lists it as one beam or
    # four.
    units = unique(r.power_unit for r in br)
    _set!(sh, "beamPowerUnit", length(units) == 1 ? String(units[1]) : "mixed")
    col, desc = sh.sess.view.beam_sort[]
    _set!(sh, "beamSort", String(col))
    _set!(sh, "beamSortDesc", desc)
    # A quad or beam row is one unit; a cone row whose units differ in a field shows an
    # empty cell, and its tooltip gives the range.
    by = bt.by[]
    rows = map(beam_row_order(br, col, desc)) do i
        r, f = br[i], br[i].aim_frame
        vals = (r.z, r.r, r.phi_offset, r.defocus, r.power)
        tips = by === :group && r.count > 1 ?
               _spread_tips(Controllers.unit_values(bt, r.members; mirror = r.mirrored), _ROW_FIELDS) :
               fill("", length(_ROW_FIELDS))
        texts = [isempty(t) ? _beam_text(k, v) : "" for (k, v, t) in zip(_ROW_FIELDS, vals, tips)]
        frame, tip = f === nothing ? _mixed_frame_text(unique(bt.aim_frame[][r.members])) :
                     (_frame_column_label(f), "Aim frame: " * (f === :tcc ? "Chamber (TCC)" : _frame_column_label(f)))
        BeamRow(i, r.key, r.count, @sprintf("%.2f", r.theta), isnan(r.phi) ? "–" : @sprintf("%.2f", r.phi),
                texts..., r.enabled === missing ? 2 : r.enabled ? 1 : 0, frame, tip, tips)
    end
    _sync_rows!(sh, :beamModel, rows)
    return
end

# Return the Frame cell and its tooltip for a row whose beams aim in the frames `fs`. A
# cone of a hohlraum design spans both hemispheres, and each beam aims in the frame of the
# entrance hole that faces it (`facing_lehs`). The cell then shows the part with "facing
# LEH", and other combinations of frames show "mixed".
function _mixed_frame_text(fs)
    parts = unique(first(split(String(f), '.')) for f in fs)
    if length(parts) == 1 && Set(fs) == Set(Symbol.(parts[1], (".leh_top", ".leh_bottom")))
        p = parts[1]
        return (p * " ▸ facing LEH",
                "Upper-hemisphere beams aim in the $p ▸ top LEH and cap frame, and lower-hemisphere beams aim in " *
                "the $p ▸ bottom LEH and cap frame")
    end
    return ("mixed", "The row's beams aim in different frames")
end

# These are the `unit_values` fields of the edited beam-table columns, in column order.
const _ROW_FIELDS = (:z, :r, :phi, :defocus, :power)

# Return a beam field's value as the beam table and the beam pages show it: power as
# text-field text, and the other fields in mm to three decimals.
_beam_text(field::Symbol, v::Real) = field === :power ? _num(v) : _fix(v)

# Aim coordinates that span at most this length (mm) count as one value. Offsets computed
# from imported aim points differ by a few micrometers of round-off between quads. The
# value is an engineering default, about a tenth of the 50 µm NIF pointing accuracy.
const _SPREAD_TOLERANCE = 0.005

# Return the tooltip of a grouped field whose units show different values, such as
# "3 values from 0.000 to 5.905 mm among 8 quads". The text is "" when every unit shows
# the same value, so the field shows that value. Lengths within `_SPREAD_TOLERANCE` count
# as one value, and the field then shows their mean.
function _spread_tip(field::Symbol, vals::AbstractVector, unit::Symbol)
    n = length(unique(_beam_text(field, v) for v in vals))
    n <= 1 && return ""
    lo, hi = extrema(vals)
    field === :power || hi - lo > _SPREAD_TOLERANCE || return ""
    return "$n values from $(_beam_text(field, lo)) to $(_beam_text(field, hi)) " *
           (field === :power ? "TW" : "mm") * " among $(length(vals)) $(unit)s"
end
_spread_tips(uv, fields) = String[_spread_tip(f, getfield(uv, f), uv.unit) for f in fields]

# The inspector shows what is selected and its editable values.
function _refresh_selection!(sh::Presenter)
    sess = sh.sess
    id = sess.view.selection[]
    kind, key = selection_kind(id)
    _set!(sh, "selection", id)
    _set!(sh, "selKind", String(kind))
    _set!(sh, "selKey", key)
    # The part that the selection can move with a placement triad, or "". A consumer
    # stores the part that its triad moves and passes it to `br_triad_frame` and
    # `br_triad_move`.
    i = triad_subject(sess)
    _set!(sh, "triadSubject", i === nothing ? "" : String(sess.target.parts[][i].name))
    kind in (:comp, :part, :window) && _refresh_component_props!(sh)
    if kind in (:part, :frame, :assembly)
        _refresh_part_props!(sh, key)
    elseif kind === :window
        _refresh_window_props!(sh, key)
    elseif kind in (:group, :quad, :beam)
        _refresh_beam_props!(sh, kind, key)
    end
    return
end

# The selected component, part or window as a component: what it is, its elements and area,
# its display mode, and the role of a piece of a hohlraum part.
function _refresh_component_props!(sh::Presenter)
    sess = sh.sess
    t = sess.target.target[]
    name = selected_component(sess)
    # a component left out of the calculations is described from the ghost
    g = sess.target.ghost[]
    tc = any(c -> c.name === name || c.part === name, t.components) || g === nothing ? t : g
    ci = findfirst(c -> c.name === name, tc.components)
    if ci === nothing && any(c -> c.part === name, tc.components)
        # a part made in pieces (a hohlraum part): its pieces together
        es = elements(tc, name)
        np = count(c -> c.part === name, tc.components)
        _set!(sh, "compInfo", @sprintf("%s, %s, %.4g mm²%s", Controllers.counted(np, "piece"),
                                               Controllers.counted(length(es), "element"),
                                       sum(tc.elem_area[e] for e in es; init = 0.0),
                                       tc === t ? "" : ", excluded from calculations"))
        _set!(sh, "compDisplay", findfirst(==(display_mode(sess.view, name)), DISPLAY_MODES) - 1)
        _set!(sh, "selTitle", String(name))
    elseif ci !== nothing
        c = tc.components[ci]
        # an entrance hole is shown with its closing lip (a split for the calculations)
        li = findfirst(l -> is_lip(l) && shown_component(l.name) === name, tc.components)
        es = li === nothing ? elements(tc, name) : [elements(tc, name); elements(tc, tc.components[li].name)]
        A = sum(tc.elem_area[e] for e in es; init = 0.0)
        what = li !== nothing ?
               @sprintf("closing entrance hole (open to x-rays until %.3g ns, then re-emitting)",
                        tc.components[li].material.albedo.closure) :
               c.kind === :aperture ? "transparent aperture (rays pass and x-rays escape)" :
               c.two_sided ? "two-sided surface" : "one-sided surface"
        mat = c.kind === :aperture ? "" :
              @sprintf(", albedo %.3g, conversion %.3g", albedo(c.material), c.material.conversion)
        surf = c.surface === nothing ? "faceted" :
               "exact " * lowercase(replace(string(nameof(typeof(c.surface))), "Surface" => "")) * " surface"
        _set!(sh, "compInfo", @sprintf("%s, %s, %.4g mm², %s%s%s", what, Controllers.counted(length(es), "element"), A,
                                       surf, mat, tc === t ? "" : ", excluded from calculations"))
        _set!(sh, "compDisplay", findfirst(==(display_mode(sess.view, name)), DISPLAY_MODES) - 1)
        # The title uses the model tree's label for a component, with a piece's part
        # before the piece, as in "hohlraum ▸ Bottom cap".
        _set!(sh, "selTitle", Controllers._is_piece(c) ? String(c.part) * " ▸ " * piece_label(c.name, c.part) :
                              component_label(c.name))
    end
    # a hohlraum part's piece: its role, and those it can take (indices into PIECE_ROLES)
    pr = name === nothing ? nothing : piece_roles(sess.target, name)
    _set!(sh, "pieceRoleable", pr !== nothing && length(pr.roles) > 1)
    _set!(sh, "pieceRole", pr === nothing ? 0 : findfirst(==(pr.role), PIECE_ROLES) - 1)
    _set!(sh, "pieceRoleAllowed", [pr !== nothing && r in pr.roles for r in PIECE_ROLES])
    return
end

# Return the selected parts, frames, and assemblies. Part `i`, which the page shows, is
# first.
function _selected_peers(sh::Presenter, i)
    ps = sh.sess.target.parts[]
    return [ps[i]; [ps[j] for j in _selected_parts(sh) if j != i]]
end

# Return the Properties field rows of part `p`. The rows are the part's sizes, position in
# its coordinates, and remaining placement and surface fields. A hohlraum also has
# entrance-hole, closure, and profile fields.
function _part_field_rows(p)
    pos = Dict(part_position(p))
    fields = is_port_frame(p) ?
             [FieldRow("rotation", "Roll about the axis", "°", _num(p.values[:rotation]))] :
             [[FieldRow(String(k), label, unit, _num(p.values[k]))
               for (k, label, unit, _) in PART_SIZE_FIELDS[p.kind]];
              [FieldRow(String(k), label, unit, _num(pos[k]))
               for (k, label, unit) in PART_POSITION_FIELDS[p.coords]];
              [k === :h ? FieldRow("h", label, unit, _num(p.values[k]), part_size_tip(p)) :
                          FieldRow(String(k), label, unit, _num(p.values[k]))
               for (k, label, unit, _) in PART_FIELDS
               if !(k in (:x, :y, :z)) && haskey(p.values, k)]]
    # a hohlraum's bottom entrance hole and closing entrance holes
    hoh = p.kind === :hohlraum
    hoh && p.values[:bottom_end] == 1 &&
        insert!(fields, length(PART_SIZE_FIELDS[:hohlraum]) + 1,
                FieldRow("bottom_leh_radius", "Bottom LEH radius", "mm",
                         _num(p.values[:bottom_leh_radius])))
    hoh && p.values[:leh_closure] != 0 &&
        append!(fields, [FieldRow(String(k), label, unit, _num(p.values[k])) for (k, label, unit, _) in LEH_CLOSURE_FIELDS])
    # The profile of a hohlraum gives the waist and end radii of a frustraum, and
    # the breaks of a section list form a separate table (its radius field unused).
    prof = hoh ? Int(p.values[:profile]) : 0
    if hoh && prof != 0
        k = findfirst(f -> f.key == "radius", fields)
        if prof == 1
            fields[k] = FieldRow("radius", "Waist radius", "mm", fields[k].value)
            insert!(fields, k + 1, FieldRow("end_radius", "End radius", "mm", _num(p.values[:end_radius])))
            insert!(fields, k + 2, FieldRow("bottom_end_radius", "Bottom end radius", "mm",
                                            _num(p.values[:bottom_end_radius])))
        else
            deleteat!(fields, k)
        end
    end
    return fields
end

# The text that Properties shows in place of a value that differs among the selected parts.
const _MIXED = "mixed"

# Return the fields that every part of `ps` has, in the order of the first part's fields.
# Two fields are the same when their keys, labels, and units match. A field whose value
# differs among the parts has an empty value and the `_MIXED` placeholder, and its key is
# added to `mixed`.
function _shared_fields(ps, mixed)
    rows = [_part_field_rows(q) for q in ps]
    out = FieldRow[]
    for f in rows[1]
        others = [findfirst(g -> g.key == f.key && g.label == f.label && g.unit == f.unit, r) for r in rows[2:end]]
        any(isnothing, others) && continue
        if !all(r[k].value == f.value for (r, k) in zip(rows[2:end], others))
            f.value, f.placeholder = "", _MIXED
            push!(mixed, f.key)
        end
        push!(out, f)
    end
    return out
end

# Return whether part `p` is read from a file, as an STL mesh or a VisRad object. With
# the element size 0, such a part is meshed at the target's element size or on the VisRad
# grid, and Properties shows the average element size of the built mesh instead of 0.
_imported(p) = p.kind in (:mesh, :visrad)

# Return the built components, element count, and element area (mm²) of the parts `ps`.
# A part that is excluded from the calculations is measured on the ghost target, and a
# part that is not built yet contributes nothing.
function _built_parts(sess, ps)
    n, A, comps = 0, 0.0, Briareus.Component[]
    targets = filter(!isnothing, [sess.target.target[], sess.target.ghost[]])
    for q in ps
        k = findfirst(t -> any(c -> c.part === q.name, t.components), targets)
        k === nothing && continue
        t = targets[k]
        es = elements(t, q.name)
        n += length(es)
        A += sum(t.elem_area[e] for e in es; init = 0.0)
        append!(comps, (c for c in t.components if c.part === q.name))
    end
    return comps, n, A
end

# Return the Properties title for several selected parts, frames, or assemblies, such as
# "3 parts".
function _selection_title(ps)
    n = length(ps)
    all(q -> q.kind === :frame, ps) && return Controllers.counted(n, "frame")
    all(q -> q.kind === :assembly, ps) && return Controllers.counted(n, "assembly", "assemblies")
    return Controllers.counted(n, any(Controllers._no_geometry, ps) ? "item" : "part")
end

# Return the first line of the part page. For one part, the line gives the kind, the piece
# count of a part built from several components, the element count, the area, and the
# exact surface of a part built from one curved component. For several parts, the line
# gives the element count and area of the parts together. The page's controls show every
# other property, so the line does not repeat them.
function _parts_summary(sess, ps)
    comps, n, A = _built_parts(sess, ps)
    one = length(ps) == 1
    out = one ? [PART_KIND_LABELS[ps[1].kind]] : String[]
    isempty(comps) && return join(out)
    one && length(comps) > 1 && push!(out, Controllers.counted(length(comps), "piece"))
    push!(out, Controllers.counted(n, "element"), @sprintf("%.4g mm²", A))
    if one && length(comps) == 1 && comps[1].surface !== nothing
        push!(out, "exact " * lowercase(replace(string(nameof(typeof(comps[1].surface))), "Surface" => "")) * " surface")
    end
    return join(out, ", ")
end

# Format a length (mm) for the Geometry section with three decimals, as the hover readout
# prints positions, and a point as `(x, y, z) mm` (`point_text`). A direction's components
# have four decimals.
_mm(x::Real) = Controllers._coordinate_text(x)
_point_text(p) = Controllers.point_text(p)
_direction_text(u) = join((Controllers._coordinate_text(x, 4) for x in u), ", ")

# Return the read-only Geometry section of one selected part as label => value pairs. The
# section gives the center and size of the part's bounding box in chamber coordinates
# (TCC), and the parameters of the exact surface of a part built from one curved
# component. A selection of several parts, a frame, an assembly, or a part that is not
# built has no section.
function _part_geometry(sess, ps)
    out = Pair{String,String}[]
    (length(ps) == 1 && !(ps[1].kind in (:frame, :assembly))) || return out
    comps, _, _ = _built_parts(sess, ps)
    vs = [v for c in comps for v in c.mesh.vertices]
    isempty(vs) && return out
    lo = reduce((a, b) -> min.(a, b), vs)
    hi = reduce((a, b) -> max.(a, b), vs)
    push!(out, "Center (TCC)" => _point_text((lo + hi) / 2),
          "Size (x, y, z)" => join(_mm.(hi - lo), " × ") * " mm")
    length(comps) == 1 && append!(out, _surface_geometry(only(comps)))
    return out
end

# Return the parameters of component `c`'s exact surface as label => value pairs, with
# the extent of the component's mesh along the surface where the surface is unbounded:
# a cylinder's length and a disk's radii.
function _surface_geometry(c)
    s, vs = c.surface, c.mesh.vertices
    if s isa Briareus.SphereSurface
        return ["Sphere radius" => _mm(s.radius) * " mm", "Sphere center" => _point_text(s.center)]
    elseif s isa Briareus.CylinderSurface
        a, b = extrema(dot(v - s.origin, s.axis) for v in vs)
        return ["Cylinder radius" => _mm(s.radius) * " mm", "Cylinder length" => _mm(b - a) * " mm",
                "Axis direction" => _direction_text(s.axis),
                "Axis midpoint" => _point_text(s.origin + (a + b) / 2 * s.axis)]
    elseif s isa Briareus.DiskSurface
        rin, rout = extrema(norm((v - s.center) - dot(v - s.center, s.normal) * s.normal) for v in vs)
        out = ["Disk radius" => _mm(rout) * " mm", "Disk center" => _point_text(s.center),
               "Disk normal" => _direction_text(s.normal)]
        rin > 1e-6 * rout && insert!(out, 2, "Inner radius" => _mm(rin) * " mm")
        return out
    elseif s isa Briareus.ConeSurface
        return ["Cone half-angle" => _num(round(s.half_angle; sigdigits = 5)) * "°", "Cone apex" => _point_text(s.apex),
                "Axis direction" => _direction_text(s.axis)]
    elseif s isa Briareus.TorusSurface
        return ["Major radius" => _mm(s.major_radius) * " mm", "Minor radius" => _mm(s.minor_radius) * " mm",
                "Torus center" => _point_text(s.center), "Axis direction" => _direction_text(s.axis)]
    end
    return Pair{String,String}[]
end

# Return the read-only section for two selected parts as label => value pairs, and whether
# the minimum distance waits for a request because the parts are too large to measure on
# selection (`part_distance`). The section gives the minimum distance between the parts'
# surfaces with the nearest point on each, the distance between their bounding-box
# centers, and the angle between their axes when both parts have an exact surface with an
# axis or a normal. A selection other than two built parts has no section.
function _pair_geometry(sess)
    out = Pair{String,String}[]
    pair = selected_part_pair(sess)
    pair === nothing && return out, false
    a, b = pair
    ca, cb = built_components(sess, a), built_components(sess, b)
    (isempty(ca) || isempty(cb)) && return out, false
    r = part_distance(sess, a, b)
    if r === nothing
        push!(out, "Minimum distance" => "")
    elseif r.distance <= TOUCH_DISTANCE
        push!(out, "Minimum distance" => "0 mm, the parts touch or intersect", "Contact point" => _point_text(r.a))
    else
        push!(out, "Minimum distance" => _mm(r.distance) * " mm", "Nearest point on $a" => _point_text(r.a),
              "Nearest point on $b" => _point_text(r.b))
    end
    center(cs) = (vs = [v for c in cs for v in c.mesh.vertices];
                  (reduce((x, y) -> min.(x, y), vs) + reduce((x, y) -> max.(x, y), vs)) / 2)
    push!(out, "Distance between box centers" => _mm(norm(center(ca) - center(cb))) * " mm")
    u, w = built_axis(ca), built_axis(cb)
    if u !== nothing && w !== nothing
        # Axes are lines, so the angle lies between 0° and 90°.
        push!(out, "Angle between axes" => _num(round(acosd(clamp(abs(dot(u, w)), 0.0, 1.0)); digits = 3)) * "°")
    end
    return out, r === nothing
end

# Refresh the properties of the selected part, frame, or assembly `key`: kind, name, and
# file, parent frame and move-row frames, flags and role, fields, and placement steps.
# With several parts selected, the page shows the properties that the parts share.
# `partMixed` lists the properties and field keys whose values differ among the parts, and
# the page marks those controls instead of showing the first part's value.
function _refresh_part_props!(sh::Presenter, key)
    sess = sh.sess
    i = part_index(sess.target, Symbol(key))
    i === nothing && return
    p = sess.target.parts[][i]
    ps = _selected_peers(sh, i)
    mixed = String[]
    # Return the shown part's value of `f`, and add `name` to `mixed` when the parts differ.
    shared(name, f) = (allequal(f(q) for q in ps) || push!(mixed, name); f(p))
    kinds = unique(is_port_frame(q) ? "Port frame" : PART_KIND_LABELS[q.kind] for q in ps)
    _set!(sh, "partKind", length(kinds) == 1 ? kinds[1] : "")
    _set!(sh, "partHohlraum", any(q -> q.kind === :hohlraum, ps))
    _set!(sh, "partSummary", _parts_summary(sess, ps))
    geometry = _part_geometry(sess, ps)
    _set!(sh, "partGeometryLabels", first.(geometry))
    _set!(sh, "partGeometryValues", last.(geometry))
    pair, pending = _pair_geometry(sess)
    _set!(sh, "pairLabels", first.(pair))
    _set!(sh, "pairValues", last.(pair))
    _set!(sh, "pairPending", pending)
    if p.kind === :frame
        _set!(sh, "selTitle", String(p.name))
        _set!(sh, "framePort", p.object)
        _set!(sh, "frameTriad", p.name in sess.view.triads[])
        _set!(sh, "frameInfo", _frame_info(sess, p))
    elseif p.kind === :assembly
        _set!(sh, "selTitle", String(p.name))
        _set!(sh, "assemblyInfo", _assembly_info(sess, p))
    end
    # With several selected, the pane's title is the selection size instead of one name.
    length(ps) > 1 && _set!(sh, "selTitle", _selection_title(ps))
    _set!(sh, "partName", String(p.name))
    # The page shows the CAD file only when every selected part is read from it.
    src = all(q -> q.file == p.file, ps) ? cad_source(sess, p.file) : ""
    copied = !isempty(src) && src != p.file         # the parts use the copy saved in the session
    _set!(sh, "partFile", src)
    _set!(sh, "partCopy", copied)
    _set!(sh, "partSourceExists", copied && Controllers._file_exists(src))
    # Its frame is that of the target or of another part.
    frames = _part_frame_choices(sess, p)
    _set!(sh, "frameLabels", [_frame_label(f) for f in frames])
    _set!(sh, "partFrame", something(findfirst(==(shared("partFrame", q -> q.frame)), frames), 0) - 1)
    # The move row moves along an axis of any frame, the part frame by default.
    mf = _move_frame_choices(sess)
    _set!(sh, "moveFrames", [_frame_label(f) for f in mf])
    # (the part frame when another part is selected; kept by name as frames come and go)
    get(sh.shown, "_movePart", nothing) === p.name || (sh.shown["_movePart"] = p.name;
                                                        sh.shown["_moveFrameName"] = p.name)
    _set!(sh, "moveFrame", something(findfirst(==(_move_frame(sh)), mf), 1) - 1)
    _set!(sh, "partCoords", findfirst(==(shared("partCoords", q -> q.coords)), PART_COORDINATES) - 1)
    _set!(sh, "partTwoSided", shared("partTwoSided", q -> q.two_sided))
    _set!(sh, "partInward", shared("partInward", q -> q.inward))
    _set!(sh, "partAperture", shared("partAperture", q -> q.aperture))
    _set!(sh, "partRole", findfirst(==(shared("partRole", part_role)), PART_ROLES) - 1)
    # One part at a time has the observed role, so a selection of several parts cannot.
    _set!(sh, "partRoleAllowed", [length(ps) == 1 || r !== :observed for r in PART_ROLES])
    # A rejected inclusion change is shown beside its check boxes until the selection changes.
    get(sh.shown, "_includeErrorAt", nothing) == selected_ids(sess.view) || _set!(sh, "partIncludeError", "")
    films = sess.drive.films[]
    _set!(sh, "partFilm", shared("partFilm", q -> q.name in films))
    # The two groups of calculations that use the parts (`set_part_included!`).
    _set!(sh, "partInDrive", shared("partInDrive", q -> part_in_drive(sess, q.name)))
    _set!(sh, "partInChecks", shared("partInChecks", q -> part_in_checks(sess, q.name)))
    # `_refresh_component_props!` sets the display mode of one part. With several parts
    # selected, the modes are compared among the parts.
    if length(ps) > 1 && !(p.kind in (:frame, :assembly))
        modes = unique(display_mode(sess.view, c) for id in selected_ids(sess.view) for c in node_components(sess, id))
        length(modes) > 1 && push!(mixed, "compDisplay")
    end
    # a hohlraum's ends and closing entrance holes, and a sphere's capsule mesh
    hoh = p.kind === :hohlraum
    value(k, d) = q -> get(q.values, k, d)
    _set!(sh, "partTopEnd", hoh ? Int(shared("partTopEnd", value(:top_end, -1.0))) : 1)
    _set!(sh, "partBottomEnd", hoh ? Int(shared("partBottomEnd", value(:bottom_end, -1.0))) : 1)
    _set!(sh, "partLehClosure", hoh && shared("partLehClosure", q -> value(:leh_closure, 0.0)(q) != 0))
    _set!(sh, "partCapsuleMesh", p.kind === :sphere && shared("partCapsuleMesh", q -> value(:capsule_mesh, 0.0)(q) != 0))
    # The breaks of a section list form a separate table. The table edits one part, so
    # the page shows it for a single selected hohlraum only.
    prof = hoh ? Int(shared("partProfile", value(:profile, -1.0))) : 0
    sections = hoh && prof == 2 && length(ps) == 1
    _set!(sh, "partProfile", prof)
    _set!(sh, "partSectionZ", sections ? [_num(z) for (z, _) in p.sections] : String[])
    _set!(sh, "partSectionR", sections ? [_num(r) for (_, r) in p.sections] : String[])
    fields = _shared_fields(ps, mixed)
    # An imported mesh with the element size 0 shows the average element size of the built
    # mesh as the placeholder of the empty box. The average is the square root of the mean
    # element area, which is the side of a square element.
    k = findfirst(f -> f.key == "h", fields)
    if k !== nothing && all(q -> _imported(q) && q.values[:h] == 0, ps)
        _, n, A = _built_parts(sess, ps)
        if n > 0
            f = fields[k]
            f.value, f.placeholder = "", @sprintf("≈ %.3g", sqrt(A / n))
            f.tip *= " The gray number is the average element size of the current mesh."
        end
    end
    _sync_rows!(sh, :partFieldModel, fields)
    _set!(sh, "partMixed", mixed)
    rows, note = _step_rows(sess, i)
    _sync_rows!(sh, :stepModel, rows)
    _set!(sh, "placementNote", note)
    return
end

# The selected window `key`: its number among the windows of its hohlraum part.
function _refresh_window_props!(sh::Presenter, key)
    sess = sh.sess
    w = window_of(sess.target, Symbol(key))
    _set!(sh, "windowNumber", w === nothing ? 0 : w[2])
    return
end

# Refresh the properties of the selected beams, which may be a group, quad, beam, or
# several of them: shared values, aim frame, quads to split or merge, and the first
# beam's target surface.
function _refresh_beam_props!(sh::Presenter, kind::Symbol, key)
    sess = sh.sess
    t = sess.target.target[]
    bt = sess.beams
    idx = selected_beams(sess)
    isempty(idx) && return
    n = beam_set_values(bt, idx)
    bs = bt.beams[]
    nsel = length(selected_ids(sess.view))
    gname = split(key, '@')
    _set!(sh, "selTitle", nsel > 1 ? "$(nsel) selections, $(n.count) beams" :
                          kind === :group ? "Group " * key :
                          kind === :quad ? "Quad " * gname[1] * (length(gname) > 1 ? " (" * gname[2] * ")" : "") :
                          "Beam " * key)
    # A field whose quads (or beams, for a set of partial quads) differ is empty, and
    # `bnSpread` gives its range, one entry per field of `SET_FIELDS`.
    tips = n.count > 1 ? _spread_tips(Controllers.unit_values(bt, idx; mirror = n.mirrored), SET_FIELDS) :
           fill("", length(SET_FIELDS))
    vals = (n.z, n.r, n.phi, n.defocus, n.power, n.aim_local...)
    for (f, v, tip) in zip(SET_FIELDS, vals, tips)
        _set!(sh, "bn_" * String(f), isempty(tip) ? _beam_text(f, v) : "")
    end
    _set!(sh, "bnSpread", tips)
    _set!(sh, "bnPowerUnit", String(n.power_unit))
    _set!(sh, "bnMirrored", n.mirrored)
    _set!(sh, "bnOn", n.enabled === missing ? 2 : n.enabled ? 1 : 0)
    _set!(sh, "bnMatrix", beam_matrix(sess, idx))
    cls = unique(bt.cluster[][idx])
    _set!(sh, "bnCluster", length(cls) == 1 ? String(cls[1]) : "")
    _set!(sh, "clusterNames", String.(clusters(bt)))
    # the frame the beams aim in (its axes and origin for the aim point's fields)
    choices = _aim_choices(sess)
    _set!(sh, "aimChoices", [_frame_label(c) for c in choices])
    f = n.aim_frame
    _set!(sh, "bnAimFrame", f === nothing ? -1 : something(findfirst(==(f), choices), 1) - 1)
    _set!(sh, "bnAimFrameLabel", f === nothing ? "chamber frame; beams use different aim frames" :
                                 f === :tcc ? "chamber, TCC" : _frame_column_label(f))
    # NIF quads listed as one beam can be split, and quads listed as four beams can be merged.
    _set!(sh, "bnSplit", length(Controllers.quads_to_split(bt, idx)))
    _set!(sh, "bnMerge", length(Controllers.quads_to_merge(bt, idx)))
    b = bs[idx[1]]
    p = beam_path(t, b)
    land = n.count > 1 ? "" : p.component === :missed ? "; misses the target" :
           "; axis intersects " * _in_text(t, p.component)
    spot = @sprintf("spot %.3g × %.3g mm (order %.3g), f/%.3g", b.spot.a, b.spot.b,
                    b.spot.order, b.fnumber)
    θ, φ = port_angles(b)
    angles = n.count == 1 ? @sprintf("port θ %.2f°, φ %.2f°", θ, φ) : ""
    _set!(sh, "bnInfo", join(filter(!isempty, [@sprintf("%d beam%s", n.count, n.count == 1 ? "" : "s"),
                                                angles, spot]), "; ") * land)
    return
end

function _refresh_drive!(sh::Presenter)
    sess = sh.sess
    dr = sess.drive
    res = dr.result[]
    _set!(sh, "driveBuilding", dr.building[])
    _set!(sh, "driveEvaluating", dr.evaluating[])
    _set!(sh, "driveStale", drive_stale(sess))
    _set!(sh, "driveCurrent", Controllers._drive_current(sess))
    _set!(sh, "driveStatus", dr.status[])
    _set!(sh, "driveHasResult", res !== nothing)
    _set!(sh, "driveView", String(dr.view[]))
    _set!(sh, "spotRadius", _num(dr.spot_radius[]))
    r1, r2 = dr.unconverted_ratio[]
    _set!(sh, "ucRatio1", r1 > 0 ? _num(r1) : "")
    _set!(sh, "ucRatio2", r2 > 0 ? _num(r2) : "")
    _set!(sh, "ucLive", [r1 > 0, r2 > 0])
    p1, p2, a, b = sess.time.prepulse[]
    _set!(sh, "ppOmega1", p1 > 0 ? _num(p1) : "")
    _set!(sh, "ppOmega2", p2 > 0 ? _num(p2) : "")
    _set!(sh, "ppStart", _num(a))
    _set!(sh, "ppStop", _num(b))
    _set!(sh, "irrThreshold", _num(sess.time.threshold[]))
    _set!(sh, "unconvertedText", res === nothing ? "" : unconverted_summary(res))
    _set!(sh, "driveSummary", res === nothing ? "" : drive_summary(res))
    _set!(sh, "driveMean", res === nothing || isnan(res.mean_flux) ? "" :
                           @sprintf("%.3g W/cm², Tr %.1f eV", to_Wcm2(res.mean_flux),
                                    radiation_temperature(res.mean_flux)))
    _set!(sh, "driveFace", res !== nothing && res.face !== nothing)
    _set!(sh, "visradRows", _visrad_rows_json(visrad_parity_rows(sess)))
    # each cavity's wall temperature, the one shown chosen in the Drive panel
    cavs = res === nothing ? NamedTuple[] : res.cavities
    shown = drive_cavity(sess)
    k = something(findfirst(r -> r.name === shown, cavs), 1)
    _set!(sh, "cavityNames", String[String(r.name) for r in cavs])
    _set!(sh, "cavityIndex", k - 1)
    _set!(sh, "cavityTr", isempty(cavs) ? "" :
                          @sprintf("%.3g W/cm², Tr %.1f eV", to_Wcm2(cavs[k].flux), cavs[k].Tr))
    s = res === nothing ? nothing : res.spot
    _set!(sh, "spotText", s === nothing ? "" :
                          @sprintf("in r ≤ %.3g mm: mean %.2e W/cm², peak %.2e W/cm², RMS nonuniformity %s, %s of the delivered power",
                                   s.radius, s.mean, s.peak, _pct(s.rms, 1), _pct(s.fraction, 1)))
    modes = res === nothing ? ModeRow[] :
            [ModeRow(m.l, _pct(m.epsilon), _pct(m.legendre), "", "") for m in res.modes]
    _sync_rows!(sh, :modeModel, modes)
    power = res === nothing ? PowerRow[] :
            [PowerRow(p.name, _power_text(p.power), _power_pct(p.fraction))
             for p in res.power]
    _sync_rows!(sh, :powerModel, power)
    _set!(sh, "delivered", res === nothing ? "" : delivered_text(res))
    # The notes and the flux map's reason change with the result and the part roles only.
    obs = observed_name(sess.target)
    roled = roled_parts(sess.target)
    if !isequal(get(sh.shown, "_driveNotes", nothing), (res, obs, roled))
        sh.shown["_driveNotes"] = (res, obs, roled)
        _set!(sh, "driveNotes", res === nothing ? String[] :
                                String[n.text for n in drive_notes(res; observed = obs, roled,
                                                                   cavity = sess.drive.enclosure[] !== nothing)])
        _set!(sh, "fluxMapEmpty", flux_map_reason(res; observed = obs))
        _set!(sh, "driveSurfaceMean", res === nothing ? "" : surface_mean_text(res))
    end
    _set!(sh, "driveBlocked", drive_problem(sess))
    _set!(sh, "drivePending", dr.building[] ? "Computing the view factors…" :
                              sess.build_queued[] ? "Waiting for the target to finish before computing the drive…" :
                              dr.evaluating[] ? "Evaluating the drive for the changed beams…" : "")
    _set!(sh, "driveCavity", dr.cavity[])
    _set!(sh, "beamModel", String(dr.beam_model[]))
    _set!(sh, "cavityPoint", join((_num(x) for x in dr.cavity_point[]), ", "))
    # the cavity's account changes with the drive's build only
    if get(sh.shown, "_enclosure", missing) !== dr.enclosure[]
        sh.shown["_enclosure"] = dr.enclosure[]
        _set!(sh, "cavitySummary", cavity_summary(dr))
    end
    _set!(sh, "retuneRunning", dr.retune_running[])
    _set!(sh, "retuneStatus", dr.retune_status[])
    # Quantities that a retune can keep constant, with the dialog choice when there are
    # several and the level units.
    qs = Controllers._retune_quantities(sess)
    _set!(sh, "retuneOn", String[String(q.on) for q in qs])
    _set!(sh, "retuneKinds", String[String(q.kind) for q in qs])
    _set!(sh, "retuneLabels", String[q.label for q in qs])
    return
end

# A diagnostic's tooltip: its definition and where it comes from, and what keeps it from use.
function _diag_tip(r)
    origin = r.origin === :builtin ? "built-in" : r.origin === :user ? "from a diagnostic directory" :
             "saved with the session"
    lines = [r.id * ", " * origin * (r.public ? "" : ", not public")]
    r.usable || push!(lines, "Cannot be built: " * r.problem)
    isempty(r.changed) || push!(lines, "Differs from directory definition in " * join(r.changed, ", "))
    return join(lines, "\n")
end

# The Diagnostics tab's rows: one per instrument, its recorded configuration (or the one
# a tick would record) and its configurations.
function _diag_rows(sess)
    rows = DiagRow[]
    for r in diagnostic_instruments(sess)
        cs = r.configs
        ids, labels = join((x.id for x in cs), "|"), join((x.config for x in cs), "|")
        ks = isempty(r.recorded) ? [something(findfirst(c -> c.usable, cs), 1)] :
             [findfirst(c -> c.id == id, cs) for id in r.recorded]
        for (j, k) in enumerate(ks)
            c = cs[k]
            # (the configuration is named when there is a choice, or when it says something)
            push!(rows, DiagRow(c.id, r.instrument, String(r.kind), !isempty(r.recorded), r.usable,
                                !isempty(c.changed), _diag_tip(c),
                                length(cs) > 1 || c.config != "default" ? c.config : "", ids, labels, !r.here, j == 1))
        end
    end
    return rows
end

function _refresh_time!(sh::Presenter)
    sess = sh.sess
    tm = sess.time
    # The diagnostics chart belongs to the Diagnostics tab, so a session left on it shows
    # the drive.
    tm.chart[] === :diagnostics && set_chart!(tm, :drive)
    ch = time_chart(sess)
    h = tm.history[]
    _set!(sh, "timeChart", String(ch.chart))
    _set!(sh, "timeRunning", tm.running[])
    k, n = tm.progress[]
    _set!(sh, "timeProgress", tm.running[] ? "Step $k of $n" : "")
    _set!(sh, "timeFraction", n > 0 ? k / n : 0.0)
    _set!(sh, "timeStatus", tm.status[])
    _set!(sh, "timeHasPulses", tm.pulses[] !== nothing)
    _set!(sh, "timeChecking", tm.checking[])
    checks = irradiance_checks(sess)
    _set!(sh, "irrTexts", String[c.text for c in checks])
    _set!(sh, "irrPass", Bool[c.pass for c in checks])
    _set!(sh, "irrTips", String[c.tip for c in checks])
    _set!(sh, "irrStale", irradiance_stale(sess))
    _set!(sh, "timeHasHistory", h !== nothing)
    _set!(sh, "timeStale", history_stale(sess))
    _set!(sh, "timeSteps", h === nothing ? 0 : length(h.time))
    step = time_step(tm)
    _set!(sh, "timeStep", step === nothing ? 0 : step)
    # The time bar: the time (ns) and the total laser power (TW) of each step, for its
    # slider and the curve under it, and the cursor's time as the text of its entry field.
    _set!(sh, "timeTimes", h === nothing ? Float64[] : collect(Float64, h.time))
    _set!(sh, "timePower", time_power(sess))
    _set!(sh, "timeValue", step === nothing ? "" : @sprintf("%.2f", h.time[step]))
    # The 3D view shows the drive at the beam powers or a step of the history.
    _set!(sh, "timeMode", time_label(sess) == "" ? "beams" : "history")
    m = tm.models[]
    _set!(sh, "timeCBET", m.cbet)
    _set!(sh, "timeBubble", m.bubble)
    _set!(sh, "timeRocket", m.rocket)
    _set!(sh, "timeGain", _num(m.multiplier))
    _set!(sh, "timeFill", _num(m.fill))
    _set!(sh, "timeMass", _num(m.mass))
    _set!(sh, "timeFuel", _num(m.fuel_mass))
    _set!(sh, "timeReadouts", step === nothing || history_stale(sess) ? String[] : _model_readouts(h.models, step))
    step === nothing || (sh.shown["_lastStep"] = step)
    src = tm.pulses[]
    _set!(sh, "pulsesLabel", src === nothing ? "" : src.label)
    # Unit of the cone or quad columns in a pulse table, or "" when no choice applies: a
    # table per beam, a shape, or beams without quads.
    _set!(sh, "pulseUnit", src !== nothing && src.kind === :table && src.by !== :beam &&
                           any(b -> !isempty(b.quad), sess.beams.beams[]) ? String(src.unit) : "")
    images = diagnostic_images(sess)
    _sync_rows!(sh, :diagImageModel, ImageRow[ImageRow(r.id, r.label, r.frame) for r in images])
    rows = diagnostic_catalog(sess)
    drows = _diag_rows(sess)
    _sync_rows!(sh, :diagModel, drows)
    # the instruments recorded, per category (the tab's toggle shows the counts)
    _set!(sh, "diagCounts", [count(r -> r.ticked && r.kind == String(k), drows) for (k, _) in Controllers._DIAGNOSTIC_GROUPS])
    _set!(sh, "diagKinds", [String(k) for (k, _) in Controllers._DIAGNOSTIC_GROUPS])
    _set!(sh, "diagKindLabels", [l for (_, l) in Controllers._DIAGNOSTIC_GROUPS])
    dch = time_chart(sess, :diagnostics)
    _set!(sh, "diagEmpty", dch.empty)
    _set!(sh, "diagNotes", Controllers._diagnostic_notes(sess))
    _set!(sh, "diagTitle", dch.title)
    if get(sh.shown, "_catalog", nothing) !== rows             # the folders and problems, once per reading
        sh.shown["_catalog"] = rows
        _sync_rows!(sh, :folderModel,
                    FolderRow[FolderRow(f.path, f.saved) for f in diagnostic_folders()])
        _sync_rows!(sh, :issueModel,
                    IssueRow[IssueRow(String(i.level), basename(i.file) * (isempty(i.key) ? "" : " [" * i.key * "]"),
                                      i.message, i.file) for i in tm.issues[]])
        _set!(sh, "diagCount", length(rows))
        _set!(sh, "diagIssues", count(i -> i.level !== :warning, tm.issues[]))
    end
    return
end

function _model_readouts(models, k)
    (; cbet, bubble, rocket) = models
    rows = String[]
    cbet === nothing || push!(rows, @sprintf("CBET  %.3g TW transferred (green gain, red loss)", cbet.gained[k]))
    bubble === nothing || push!(rows, @sprintf("Bubble depth  %.3f mm, transmission  %.1f%%",
                                              bubble.depth[k], 100 * bubble.transmission[k]))
    rocket === nothing || push!(rows, isfinite(rocket.radius[k]) ?
        @sprintf("Capsule radius  %.3f mm, inward speed  %.1f km/s", rocket.radius[k], rocket.velocity[k]) :
        @sprintf("Rocket integration ended at %.3f ns", rocket.stop))
    return rows
end

function _refresh_optimize!(sh::Presenter)
    st = sh.sess.optimize
    _set!(sh, "optBy", String(st.by[]))
    for f in OPTIMIZE_FIELDS
        _set!(sh, "optFree_" * String(f), f in st.fields[])
        _set!(sh, "optDelta_" * String(f), _num(st.deltas[][f]))
    end
    _set!(sh, "optObjective", String(st.objective[]))
    for l in 1:4
        _set!(sh, "optW$l", _num(get(st.weights[], l, 0.0)))
    end
    _set!(sh, "optHold", st.hold_drive[])
    _set!(sh, "optKeepout", st.keepout[])
    _set!(sh, "optKeepoutMin", _num(st.keepout_min[]))
    _set!(sh, "optCapsule", st.capsule_keepout[])
    _set!(sh, "optCapsuleMin", _num(st.capsule_min[]))
    _set!(sh, "optSpill", _num(st.spill[]))
    _set!(sh, "optUniformity", _num(st.uniformity[]))
    _set!(sh, "optIterations", st.iterations[])
    _set!(sh, "optMaxEvaluations", st.max_evaluations[])
    _set!(sh, "optRunning", st.running[])
    _set!(sh, "optProgress", optimize_progress(st))
    _set_error!(sh, "optError", st.error[])
    r = st.result[]
    _set!(sh, "optHasResult", r !== nothing)
    _set!(sh, "optApplied", r !== nothing && r.applied)
    _set!(sh, "optStale", optimize_stale(sh.sess))
    _set!(sh, "optValues", r === nothing ? "" : st.status[])
    _set!(sh, "optClipped", r === nothing ? "" :
                            "Clipped laser power " * _pct(r.before.clipped) * " → " * _pct(r.after.clipped) *
                            (isfinite(r.after.capsule_clearance) ?
                             "; capsule absorbed power " * _pct(r.before.capsule, 3) * " → " * _pct(r.after.capsule, 3) *
                             @sprintf("; capsule worst-case clearance %.3f → %.3f mm",
                                      r.before.capsule_clearance, r.after.capsule_clearance) : ""))
    _set!(sh, "optSpot", r === nothing ? "" :
                         r.after.spot !== nothing ?
                         "Spot RMS nonuniformity " * _pct(r.before.spot.rms, 1) * " → " * _pct(r.after.spot.rms, 1) :
                         get(r.after, :face, nothing) !== nothing ?
                         "Face RMS nonuniformity " * _pct(r.before.face.rms) * " → " * _pct(r.after.face.rms) *
                         "; mean flux " * Controllers._wcm2(r.before.face.mean) * " → " *
                         Controllers._wcm2(r.after.face.mean) * " W/cm²" : "")
    modes = r === nothing || isempty(r.after.modes) ? ModeRow[] :
            [ModeRow(a.l, _pct(a.epsilon), _pct(a.legendre), _pct(b.epsilon), _pct(a.epsilon))
             for (b, a) in zip(r.before.modes, r.after.modes)]
    _sync_rows!(sh, :optModeModel, modes)
    params = r === nothing ? ParamRow[] :
             [ParamRow(p.name, _fix(p.start), _fix(p.optimized), _fix(p.lower), _fix(p.upper), p.at_bound)
              for p in parameter_rows(r)]
    _sync_rows!(sh, :paramModel, params)
    return
end

# Name a component of target `t` within a sentence. Labels such as "Top cap" are
# lowercased, and a user's part name is unchanged.
_in_text(t, n::Symbol) = (l = component_text(t, n); l == String(n) || occursin('▸', l) ? l : lowercasefirst(l))

function _clear_row(x, t, group::Integer)
    return ClearRow(x.beam, component_text(t, x.component), String(x.status), _fix(x.clearance),
                    _fix(x.nominal), @sprintf("%.3g", x.power), @sprintf("%.3g", x.peak_intensity), group)
end

# The beam table as `name => group` pairs in table order, for `beam_summary`.
_beam_groups(sess) = [b.name => c for (b, c) in zip(sess.beams.beams[], sess.beams.cluster[])]

# The rows of the clearance table and of its groups. `sh.shown["_clearGroups"]` lists the
# beams and the component of each group for `br_rv_select`.
function _sync_clearance_rows!(sh::Presenter, rv, t)
    rows = clearance_rows(rv)
    fs = clearance_findings(rv)
    groups = _beam_groups(sh.sess)
    of = zeros(Int, length(rows))
    for (j, f) in enumerate(fs)
        of[f.members] .= j - 1
    end
    _sync_rows!(sh, :clearModel, ClearRow[_clear_row(x, t, of[i]) for (i, x) in enumerate(rows)])
    refs = [(; beams = String[rows[i].beam for i in f.members], component = f.component) for f in fs]
    grows = map(fs, refs) do f, ref
        b = beam_summary(ref.beams, groups)
        w = f.worst
        ClearGroupRow(f.key, String(f.status), component_text(t, f.component), length(f.members), b.text, b.detail,
                      w.beam, _fix(w.clearance), _fix(w.nominal), @sprintf("%.3g", w.power),
                      @sprintf("%.3g", w.peak_intensity), clearance_reason(rv, f))
    end
    _sync_rows!(sh, :clearGroupModel, ClearGroupRow[grows...])
    sh.shown["_clearGroups"] = refs
    return
end

function _refresh_review!(sh::Presenter)
    sess = sh.sess
    rv = sess.review
    e = rv.errors[]
    _set!(sh, "rvPeak", @sprintf("%g", rv.peak_fraction[]))
    _set!(sh, "rvWings", rv.wings[])
    for k in (:pointing, :target_offset, :hardware_tolerance, :focus)
        _set!(sh, "rv_" * String(k), _num(e[k]))
    end
    _set!(sh, "rvQuality", String(rv.quality[]))
    _set!(sh, "rvRunning", rv.running[])
    _set!(sh, "rvDone", rv.progress[][1])
    _set!(sh, "rvTotal", rv.progress[][2])
    _set!(sh, "rvStatus", rv.status[])
    _set_error!(sh, "rvError", rv.error[])
    _set!(sh, "rvHasReport", rv.report[] !== nothing)
    _set!(sh, "rvBrief", review_brief(rv))
    _set!(sh, "rvBlocked", clearance_problem(rv, active_beams(sess.beams)))
    _set!(sh, "rvStale", review_stale(rv, sess.target.target[], active_beams(sess.beams)))
    cm = sess.corridor
    _set!(sh, "cmShown", cm.shown[])
    _set!(sh, "cmRadius", _num(cm.radius[]))
    _set!(sh, "cmText", cm.status[])
    _set!(sh, "cmSurface", String(cm.surface[]))
    _set!(sh, "cmPoint", join((_num(v) for v in cm.point[]), ", "))
    _set!(sh, "cmNormal", join((_num(v) for v in cm.normal[]), ", "))
    _set!(sh, "cmExtent", _num(cm.extent[]))
    _set_error!(sh, "cmError", cm.error[])
    _set!(sh, "cmMap", _plot_json(sess, :corridor))
    _set!(sh, "cmStale", cm.map[] !== nothing &&
                         corridor_stale(cm, rv, sess.talis, active_beams(sess.beams), corridor_sight_lines(sess);
                                        target = sess.target.target[]))
    _set!(sh, "cmShadows", cm.shadows[])
    t = sess.target.target[]
    comps = [CompRow(String(n), component_text(t, n), n in rv.targets[] ? "target" : n in rv.hardware[] ? "hardware" : "none")
             for n in surface_names(t)]
    _sync_rows!(sh, :compModel, comps)
    _sync_clearance_rows!(sh, rv, t)
    return
end

function _refresh_sweep!(sh::Presenter)
    sess = sh.sess
    sw = sess.sweep
    subs = sweep_subjects(sess)
    _set!(sh, "swSubjects", String.(subs))
    _set!(sh, "swSubject", something(findfirst(==(sweep_subject(sess)), subs), 0) - 1)
    mf = _move_frame_choices(sess)
    _set!(sh, "swFrames", [_frame_label(f) for f in mf])
    _set!(sh, "swFrame", something(findfirst(==(sweep_frame(sess)), mf), 1) - 1)
    _set!(sh, "swAxis", something(findfirst(==(sw.axis[]), SWEEP_AXES), 3) - 1)
    # a placement step's number: the subject part's steps, and the numbers of the chosen one
    _set!(sh, "swMode", sw.mode[] === :step ? 1 : 0)
    i = part_index(sess.target, sweep_subject(sess))
    psteps = i === nothing ? PlacementStep[] : sess.target.parts[][i].steps
    _set!(sh, "swStepChoices", ["$k. " * PART_STEP_LABELS[step_kind(st)] for (k, st) in enumerate(psteps)])
    k = sw.step_index[]
    _set!(sh, "swStepIndex", 1 <= k <= length(psteps) ? k - 1 : -1)
    nums = 1 <= k <= length(psteps) ? step_numbers(psteps[k]) : Tuple{Symbol,String,String}[]
    _set!(sh, "swNumbers", [l for (_, l, _) in nums])
    j = findfirst(n -> n[1] === sw.step_key[], nums)
    _set!(sh, "swNumber", something(j, 0) - 1)
    _set!(sh, "swUnit", j === nothing ? "mm" : nums[j][3])
    for k in (:start, :stop, :step, :los_theta, :los_phi)
        _set!(sh, "sw_" * String(k), _num(getfield(sw, k)[]))
    end
    for k in (:clearance, :los, :capture, :optimize)
        _set!(sh, "sw_" * String(k), getfield(sw, k)[])
    end
    objs = [:none; surface_names(sess.target.target[])]
    _set!(sh, "swObjects", [o === :none ? "(none)" : component_text(sess.target.target[], o) for o in objs])
    _set!(sh, "swObject", something(findfirst(==(sweep_los_object(sess)), objs), 1) - 1)
    _set!(sh, "swQuality", String(sw.quality[]))
    _set!(sh, "swRunning", sw.running[])
    _set!(sh, "swDone", sw.progress[][1])
    _set!(sh, "swTotal", sw.progress[][2])
    _set!(sh, "swStatus", sw.status[])
    _set_error!(sh, "swError", sw.error[])
    _set!(sh, "swHasResult", sw.result[] !== nothing)
    _set!(sh, "swBrief", sweep_brief(sw))
    _set!(sh, "swStale", sweep_stale(sess))
    _set!(sh, "swSelected", sw.selected[])
    steps = try
        length(sweep_values(sw))
    catch
        0
    end
    _set!(sh, "swSteps", steps)
    if get(sh.shown, "_sweepResult", missing) !== sw.result[]
        sh.shown["_sweepResult"] = sw.result[]
        rows = [SweepRowItem(k, @sprintf("%+.4g", w.value), _fix(w.clearance), w.worst, w.fails, w.reviews, w.los,
                             _pct(w.blocked, 1), _pct(w.covered, 1), _pct(w.captured, 2),
                             isnan(w.objective_after) ? "–" : @sprintf("%.3g → %.3g", w.objective_before, w.objective_after))
                for (k, w) in enumerate(sweep_rows(sw))]
        _sync_rows!(sh, :sweepModel, rows)
    end
    ch = sweep_chart(sess)
    _set!(sh, "swTitle", ch.title)
    return
end

_unit(u::Symbol) = u === :deg ? "°" : String(u)
# A margin or distance; ±Inf means the rule found nothing to measure (no free edge, all
# hardware downstream of the intercept point).
_val(x::Real, u::Symbol) = isfinite(x) ? @sprintf("%+.3f %s", x, _unit(u)) : x > 0 ? "n/a" : "–"
_val0(x::Real, u::Symbol) = isfinite(x) ? @sprintf("%.3f %s", x, _unit(u)) : x > 0 ? "n/a" : "–"

function _talis_row(x::TaLISRow, t, finding::Integer)
    return TalisRow(x.beam, get(TALIS_RULE_LABELS, x.rule, String(x.rule)), component_text(t, x.component),
                    String(x.status), _val(x.margin, x.unit), _val0(x.worst, x.unit),
                    _val0(x.nominal, x.unit), _val0(x.required, x.unit), x.note, finding)
end

# The rows of the TaLIS checks and of their findings. A finding on several components is
# followed by one row per component, and a finding on one component lists its checks
# directly. `sh.shown["_talisFindings"]` lists the beams and the component of each finding
# row for `br_tl_select`.
function _sync_talis_rows!(sh::Presenter, tl, t)
    rows = talis_rows(tl)
    groups = _beam_groups(sh.sess)
    frows = FindingRow[]
    refs = NamedTuple[]
    of = fill(-1, length(rows))
    function add!(key, level, status, label, scope, leaf, members, w, place, reason, requirement, component)
        beams = String[rows[i].beam for i in members]
        b = beam_summary(beams, groups)
        push!(frows, FindingRow(key, level, String(status), label, scope, component !== nothing, leaf, length(members),
                                b.text, b.detail, _val(w.margin, w.unit), place, _val0(w.worst, w.unit),
                                _val0(w.required, w.unit), uppercasefirst(reason), requirement))
        push!(refs, (; beams, component))
        leaf && (of[members] .= length(frows) - 1)
        return
    end
    for f in talis_findings(tl)
        w = f.worst
        if length(f.parts) == 1
            # A capture check of a beam that intersects no capture component has no component.
            none = w.component === :none
            add!(f.key, 0, f.status, f.label, none ? "" : component_text(t, w.component), true, f.members, w, w.beam,
                 f.reason, f.requirement, none ? nothing : w.component)
        else
            add!(f.key, 0, f.status, f.label, Controllers.counted(length(f.parts), "component"), false, f.members, w,
                 w.beam * " / " * component_text(t, w.component), f.reason, f.requirement, nothing)
            # The components of a management finding are ranked by the light that they reflect.
            reflects = f.rule === :management_1w && f.status in (:fail, :review)
            for p in f.parts
                share = reflects ? 100 * reflected_share(tl, p.members) : 0.0
                note = !reflects ? "" :
                       share < 0.05 ? "Less than 0.1% of a beam's 1ω light reflects toward an open quad." :
                       @sprintf("Up to %.1f%% of a beam's 1ω light reflects toward an open quad.", share)
                add!(p.key, 1, f.status, component_text(t, p.component), "", true, p.members, p.worst, p.worst.beam, note,
                     f.requirement, p.component)
            end
        end
    end
    _sync_rows!(sh, :findingModel, frows)
    _sync_rows!(sh, :talisModel, TalisRow[_talis_row(x, t, of[i]) for (i, x) in enumerate(rows)])
    sh.shown["_talisFindings"] = refs
    return
end

function _refresh_talis!(sh::Presenter)
    sess = sh.sess
    tl = sess.talis
    _set!(sh, "tlTolerance", _num(tl.tolerance[]))
    _set!(sh, "tlPivot", String(tl.pivot[]))
    _set!(sh, "tlPivotPoint", join((_num(v) for v in tl.pivot_point[]), ", "))
    _set!(sh, "tlIncidencePower", _num(100 * tl.incidence_power[]))
    _set!(sh, "tlIncidenceArea", _num(tl.incidence_area[]))
    _set!(sh, "tlOmega1", tl.omega1[])
    _set!(sh, "tlTight", _num(tl.tight[]))
    _set!(sh, "tlHideCurved", tl.hide_curved[])
    _set!(sh, "tlFocus", tl.focus[] === nothing ? -1 : tl.focus[].index - 1)
    _set!(sh, "tlFocusApproach", tl.focus[] !== nothing && tl.focus[].approach !== nothing)
    _set!(sh, "tlFocusText", talis_focus_text(tl))
    _set!(sh, "tlPinch", tl.pinch[])
    sl = tl.focus[] === nothing ? nothing : tl.focus[].slice
    _set!(sh, "tlSlice", _plot_json(sess, :slice))
    _set!(sh, "tlSliceText", sl === nothing ? "" : slice_text(sl, sess.target.target[]))
    _set!(sh, "tlRunning", tl.running[])
    _set!(sh, "tlStatus", tl.status[])
    _set_error!(sh, "tlError", tl.error[])
    _set!(sh, "tlHasReport", tl.report[] !== nothing)
    _set!(sh, "tlBrief", talis_brief(tl))
    _set!(sh, "tlStale", talis_stale(tl, sess.review, sess.target.target[], active_beams(sess.beams)))
    t = sess.target.target[]
    comps = [CompRow(String(n), component_text(t, n), String(talis_role(tl, n))) for n in surface_names(t)]
    _sync_rows!(sh, :talisCompModel, comps)
    # The rows, often hundreds, change only with the report, so they are not re-sent on
    # every refresh.
    if get(sh.shown, "_talisReport", missing) !== tl.report[]
        sh.shown["_talisReport"] = tl.report[]
        rules = [RuleRow(r.label, r.requirement, r.pass, r.review, r.deferred, r.fail,
                         _val(r.worst.margin, r.worst.unit), r.worst.beam * " / " * component_text(t, r.worst.component),
                         r.fail > 0 ? "fail" : r.review > 0 ? "review" : "pass")
                 for r in talis_rule_rows(tl)]
        _sync_rows!(sh, :ruleModel, rules)
        _sync_talis_rows!(sh, tl, t)
    end
    _sync_rows!(sh, :noteModel,
                NoteRow[NoteRow(String(n.kind), n.text) for n in talis_notes(tl)])
    return
end

# The rows of the hypothetical outage of the Outages tab, as the JSON its table reads.
# A plot's payload as JSON text, or "" when the plot has no content.
_plot_json(sess, name::Symbol) = (p = plot_payload(sess, name); p === nothing ? "" : JSON.json(p))

function _roe_rows_json(rows)
    item(r) = @sprintf("{\"criterion\":\"%s\",\"score\":\"%s\",\"green\":\"%s\",\"amber\":\"%s\",\"tier\":\"%s\",\"binding\":%s}",
                       escape_string(r.criterion), escape_string(r.texts.score), escape_string(r.texts.green),
                       escape_string(r.texts.amber), r.tier, r.binding)
    return "[" * join((item(r) for r in rows), ",") * "]"
end

# The summary of the comparison with VisRad in the Drive tab, as the JSON its table reads.
function _visrad_rows_json(rows)
    isempty(rows) && return ""
    pct(x) = isfinite(x) ? @sprintf("%.2f%%", 100x) : "–"
    item(o) = @sprintf("{\"object\":\"%s\",\"briareus\":\"%.4g\",\"visrad\":\"%.4g\",\"relative\":\"%s\",\"rms\":\"%s\",\"max\":\"%s\",\"correlation\":\"%s\"}",
                       escape_string(o.object), o.power_briareus, o.power_visrad,
                       o.power_briareus == 0 ? "–" : pct((o.power_visrad - o.power_briareus) / abs(o.power_briareus)),
                       pct(o.rms), pct(o.max), isfinite(o.correlation) ? @sprintf("%.4f", o.correlation) : "–")
    return "[" * join((item(o) for o in rows), ",") * "]"
end
