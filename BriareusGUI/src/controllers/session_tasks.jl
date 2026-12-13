# The functions in this file run a session's optimization, checks, and tasks, and handle new
# targets, starters, and removed nodes.

# ---------------------------------------------------------------- optimize

"""
    start_optimize!(sess::DesignSession; spawn = true)

Optimize the enabled beams on the current scenario (see
[`start_optimize!(::OptimizeState, …)`](@ref start_optimize!)).
"""
function start_optimize!(sess::DesignSession; spawn::Bool = true)
    st = sess.optimize
    # A group's power is one power per member beam (`GroupPointing`'s `:power`), which is one
    # power per quad only when all the group's quads are listed the same way.
    if :power in st.fields[] && st.by[] === :group
        mixed = _mixed_quads(sess.beams)
        mixed === nothing ||
            (st.status[] = "$mixed has quads both as one beam and as four beams: split or merge them all, " *
                           "or free the power per quad or per beam"; return sess)
    end
    if !_drive_current(sess)
        st.status[] = "Compute the drive first (Compute ▸ Drive)"
        return sess
    end
    s = sess.drive.scenario[]
    # For an objective that the drive cannot serve, report the cause and the remedy instead
    # of starting a job that fails.
    foil = active_foil(sess.target)
    if st.objective[] === :irradiance
        _has_part(s.target, foil) ||
            (st.status[] = "The foil objective needs a foil: a foil target or a part with the role " *
                           "Backlighter foil (Properties ▸ Role)"; return sess)
    elseif s.model === nothing
        st.status[] = (st.objective[] === :face ? "Face uniformity" : "Capsule symmetry") *
                      " requires an x-ray drive, but this target's drive is laser only" *
                      _radiation_note(s.target; prefix = false)
        return sess
    elseif st.objective[] === :face
        _observed_flat(s) ||
            (st.status[] = "The face objective needs a flat observed face: a disk or rectangle part with " *
                           "the role Observed (Properties ▸ Role)"; return sess)
    elseif isempty(s.observed) || _observed_flat(s)
        _observed_flat(s) &&
            (st.status[] = "The observed surface is a flat face: choose the objective Observed face uniformity";
             return sess)
        st.status[] = "Capsule symmetry needs a hohlraum with a capsule, or a sphere part with the " *
                      "role Observed (Properties ▸ Role)" *
                      (isempty(s.observed) ? "" : ": the observed surface is a flat face")
        return sess
    end
    bt = sess.beams
    idx = findall(bt.enabled[])
    start_optimize!(st, s, bt.beams[][idx], idx;
                    spot_radius = sess.drive.spot_radius[], foil,
                    observed = observed_name(sess.target), clusters = bt.cluster[][idx],
                    frames = beam_frames(bt)[idx], key = _optimize_key(sess), deliver = sess.deliver[], spawn)
    return sess
end

cancel_optimize!(sess::DesignSession) = cancel_optimize!(sess.optimize)

"""
    accept_optimum!(sess::DesignSession)

Put the optimized pointing into the beam table (the enabled beams it was computed
for); the drive then re-evaluates.
"""
function accept_optimum!(sess::DesignSession)
    r = sess.optimize.result[]
    r === nothing && throw(ArgumentError("run the optimization first"))
    bt = sess.beams
    bs = copy(bt.beams[])
    all(i -> i <= length(bs), r.indices) && all(k -> bs[r.indices[k]].port == r.beams[k].port,
                                                eachindex(r.indices)) ||
        throw(ArgumentError("the beam table changed since the optimization; run it again"))
    bs[r.indices] = r.beams
    _set_aims!(bt, bs)
    r.applied = true
    notify(sess.optimize.result)
    sess.status[] = "Applied the optimized pointing to " * counted(length(r.indices), "beam")
    return sess
end

# ---------------------------------------------------------------- review

"""
    start_clearance!(sess::DesignSession; spawn = true, batch = review_batch())

Check the enabled beams' clearance from the selected hardware (see
[`start_clearance!(::ReviewState, …)`](@ref start_clearance!)).
"""
start_clearance!(sess::DesignSession; spawn::Bool = true, batch::Integer = review_batch()) =
    (await_target!(sess.target);
     start_clearance!(sess.review, sess.target.target[], active_beams(sess.beams);
                      deliver = sess.deliver[], spawn, batch); sess)

cancel_clearance!(sess::DesignSession) = cancel_clearance!(sess.review)

"""
    start_talis!(sess::DesignSession; spawn = true)

Run the TaLIS checks on the enabled beams with the clearance check's error stack (see
[`start_talis!(::TaLISState, …)`](@ref start_talis!)). The check fits the surfaces of the
design's CAD parts on their file facets ([`talis_references`](@ref)).
"""
start_talis!(sess::DesignSession; spawn::Bool = true) =
    (await_target!(sess.target);
     start_talis!(sess.talis, sess.review, sess.target.target[], active_beams(sess.beams);
                  references = talis_references(sess), deliver = sess.deliver[], spawn); sess)

"""
    talis_references(sess::DesignSession) -> Dict{Symbol,Mesh}

Return the file facets of the design's CAD parts by part name, in the chamber frame.
These are the `references` of `Briareus.talis_check` and `Briareus.omega1_disposition`,
which fit planes, cylinders, cones, spheres, and tori to the faces of each remeshed CAD
part on its file facets. The 1ω management rule then judges a flat face as a mirror and a
dimple or a stalk on its fitted radius.
"""
talis_references(sess::DesignSession) =
    _fit_references(sess.target.target[], sess.target.mesh[], sess.target.parts[])

cancel_talis!(sess::DesignSession) = (cancel_talis!(sess.talis); sess)

# The lines of sight of the ticked diagnostics, and the ticked diagnostics that give none
# with the reason.
function _corridor_lines(sess::DesignSession)
    lines, omitted = SightLine[], String[]
    for d in _recorded_definitions(sess)
        if d.def === nothing
            push!(omitted, string(d.name, " (", d.note, ")"))
            continue
        end
        try
            push!(lines, sight_line(d.def; name = d.name))
        catch e
            e isa ArgumentError || rethrow()
            push!(omitted, string(d.name, " (", e.msg, ")"))
        end
    end
    return lines, omitted
end

"""
    corridor_sight_lines(sess::DesignSession) -> Vector{SightLine}

The lines of sight of the ticked diagnostics of the session (`Briareus.sight_line`), in
the order ticked. A definition without a direction or a field of view, or with a field
centered on a part, gives none: [`corridor_omitted`](@ref) lists those.
"""
corridor_sight_lines(sess::DesignSession) = first(_corridor_lines(sess))

"""
    corridor_omitted(sess::DesignSession) -> Vector{String}

The ticked diagnostics that the keep-out map leaves out, each as its name with the reason
in parentheses. The status line of the map names them.
"""
corridor_omitted(sess::DesignSession) = last(_corridor_lines(sess))

"""
    show_corridor!(sess::DesignSession, on::Bool = true) -> sess

Draw the keep-out map of the enabled beams and the ticked diagnostics in the 3D view
([`update_corridor!`](@ref)), with the parts of the target shadowing the keep-outs when
`corridor.shadows` is set, or take it away. Showing it again updates it.
"""
function show_corridor!(sess::DesignSession, on::Bool = true)
    cs = sess.corridor
    _assign!(cs.shown, on)
    if on
        lines, omitted = _corridor_lines(sess)
        update_corridor!(cs, sess.review, sess.talis, active_beams(sess.beams), lines; omitted,
                         target = sess.target.target[])
    else
        clear_corridor!(cs)
    end
    return sess
end

"""
    set_corridor_radius!(sess::DesignSession, radius) -> sess

Set the radius (mm) of the keep-out map, and update the map if it is shown.
"""
function set_corridor_radius!(sess::DesignSession, radius::Real)
    radius > 0 && isfinite(radius) || throw(ArgumentError("the radius must be a positive length in mm"))
    _assign!(sess.corridor.radius, Float64(radius))
    sess.corridor.shown[] && show_corridor!(sess, true)
    return sess
end

"""
    set_corridor_surface!(sess::DesignSession, surface::Symbol) -> sess

Map the keep-outs on the sphere about TCC (`:sphere`) or on the plane of the corridor
settings (`:plane`), and update the map if it is shown.
"""
function set_corridor_surface!(sess::DesignSession, surface::Symbol)
    surface in (:sphere, :plane) || throw(ArgumentError("the keep-out map lies on a :sphere or a :plane"))
    _assign!(sess.corridor.surface, surface)
    sess.corridor.shown[] && show_corridor!(sess, true)
    return sess
end

"""
    edit_corridor!(sess::DesignSession, key::Symbol, text) -> Bool

Edit a setting of the plane of the keep-out map from text: `:point` and `:normal` as
`"x, y, z"` (mm; the normal need not be a unit vector), `:extent` as a positive length (mm
on each side of the point). The map is updated if it is shown. A rejected value sets
`sess.corridor.error` and returns `false`.
"""
function edit_corridor!(sess::DesignSession, key::Symbol, text)
    cs = sess.corridor
    try
        if key === :extent
            v = _parse_number(text, "the plane half-width")
            v > 0 && isfinite(v) || throw(ArgumentError("the plane half-width must be a positive length in mm"))
            _assign!(cs.extent, v)
        elseif key === :point || key === :normal
            what = key === :point ? "the plane point" : "the plane normal"
            parts = split(strip(string(text)), r"[\s,;]+"; keepempty = false)
            length(parts) == 3 || throw(ArgumentError("$what must be three numbers x, y, z, not \"$text\""))
            v = Tuple(_parse_number(p, what) for p in parts)
            key === :normal && !(hypot(v...) > 0) && throw(ArgumentError("the plane normal must not be zero"))
            _assign!(key === :point ? cs.point : cs.normal, v)
        else
            throw(ArgumentError("unknown keep-out map setting :$key"))
        end
        cs.error[] = ""
        cs.shown[] && show_corridor!(sess, true)
        return true
    catch err
        err isa ArgumentError || rethrow()
        cs.error[] = _errmsg(err)
        return false
    end
end

"""
    run_task!(sess::DesignSession, task::Symbol; spawn = true) -> sess

Start analysis `task`, one of [`TASKS`](@ref): `:drive` builds the scenario
([`build_scenario!`](@ref)), `:optimize`, `:clearance`, `:sweep` and `:talis` start their
jobs ([`start_optimize!`](@ref), [`start_clearance!`](@ref), [`start_sweep!`](@ref),
[`start_talis!`](@ref)); the clearance and TaLIS checks color the beams by their reports.
The model tree's *Run* and the Compute commands go through it.
"""
function run_task!(sess::DesignSession, task::Symbol; spawn::Bool = true)
    task in TASKS || throw(ArgumentError("unknown analysis :$task (one of $TASKS)"))
    if task === :drive
        build_scenario!(sess)
    elseif task === :optimize
        start_optimize!(sess; spawn)
    elseif task === :clearance
        start_clearance!(sess; spawn)
        _assign!(sess.view.beam_color, :clearance)
    elseif task === :sweep
        start_sweep!(sess; spawn)
    else
        start_talis!(sess; spawn)
        _assign!(sess.view.beam_color, :talis)
    end
    return sess
end

"""
    start_roe!(sess::DesignSession) -> sess

Scan the session's beam rules of engagement in place, over the beams with power. The
scan evaluates the drive scenario against the criteria that
`Briareus.roe_default_criteria` selects from the observed part and the design foils.
[`build_scenario!`](@ref) first rebuilds the scenario when it is out of date. The report
is stored in `sess.roe`, and the 3D view colors the beams by tier. A design whose drive
cannot be computed, or whose beams intersect no surface, leaves the reason in
`sess.roe.status` and no report. The thresholds are engineering defaults.
"""
function start_roe!(sess::DesignSession)
    rs = sess.roe
    # A current scenario serves as it is. Otherwise it is built here, its completion
    # delivered in place too: a window queues completions for its GUI thread, which would
    # leave the scan without a scenario.
    if !_drive_current(sess) || sess.drive.building[]
        old, oldd = sess.spawn[], sess.deliver[]
        sess.spawn[], sess.deliver[] = false, f -> f()
        try
            build_scenario!(sess)
        finally
            sess.spawn[], sess.deliver[] = old, oldd
        end
    end
    s = sess.drive.scenario[]
    if s === nothing
        rs.report[] = nothing
        rs.status[] = "The drive could not be computed: " * lowercasefirst(sess.drive.status[])
        return sess
    end
    beams = display_beams(sess.beams)
    choice = roe_default_criteria(s, beams; foils = [f for f in foil_names(sess.target) if f in parts(s.target)])
    rs.notes[] = choice.notes
    if isempty(choice.criteria)
        rs.report[] = nothing
        rs.status[] = join(choice.notes, " ")
        return sess
    end
    held = roe_stands_for(sess.beams)
    r = roe_scan(s, beams, choice.criteria; stands_for = held)
    rs.inputs[] = (sess.target.target[], beams, s, held)
    _assign!(rs.picked, String[])
    rs.outage[] === nothing || (rs.outage[] = nothing)
    rs.report[] = r
    rs.status[] = roe_summary(r)
    _assign!(sess.view.beam_color, :roe)
    return sess
end

"""
    roe_summary(report) -> String

Return the Outages summary of a rules-of-engagement scan as lines of text. The first line
is the list of criteria ([`roe_criterion_label`](@ref)). Each later line is for quads or
for beams, with counts of critical units, units that need approval, and units that may
drop. Beams that are a share of a quad listed as one beam are counted as "single beams
(one of four in a quad)" ([`roe_stands_for`](@ref)).
"""
function roe_summary(r::ROEReport)
    part(kind) = (is = [i for i in eachindex(r.units) if r.units[i].kind === kind];
                  n(t) = count(i -> r.tiers[i] === t, is);
                  word = kind === :quad ? "quads" : any(i -> r.units[i].share < 1, is) ? "single beams (one of four in a quad)" : "beams";
                  isempty(is) ? nothing : string(length(is), " ", word, ": ", n(:red), " critical, ", n(:amber),
                                                 " need approval, ", n(:green), " may drop"))
    kinds = filter(!isnothing, [part(:quad), part(:beam)])
    criteria = _word_list([_in_sentence(roe_criterion_label(c)) for c in r.criteria])
    return string(counted(length(r.units), "unit"), " scored on ", criteria, " (engineering defaults)\n", join(kinds, "\n"))
end

"""
    roe_stale(sess::DesignSession) -> Bool

Whether the target or the beams changed since the last rules-of-engagement scan.
"""
function roe_stale(sess::DesignSession)
    sess.roe.report[] === nothing && return false
    t, beams, _ = sess.roe.inputs[]
    return t !== sess.target.target[] || beams != display_beams(sess.beams)
end

"""
    pick_outage!(sess::DesignSession, name) -> sess

Add the unit `name` (a beam or a quad of the last rules-of-engagement scan) to the
hypothetical outage of the Outages tab, or take it out if it is there, and score the
outage again (`Briareus.roe_outage`, a full evaluation of the drive scenario of the scan
with every picked unit at zero power).
"""
function pick_outage!(sess::DesignSession, name::AbstractString)
    rs = sess.roe
    r = rs.report[]
    r === nothing && throw(ArgumentError("no outage scan: scan the outages first"))
    any(u -> u.name == name, r.units) || throw(ArgumentError("$name is not a unit of the scan"))
    p = copy(rs.picked[])
    i = findfirst(==(name), p)
    i === nothing ? push!(p, String(name)) : deleteat!(p, i)
    rs.picked[] = p
    _, beams, s = rs.inputs[]
    rs.outage[] = isempty(p) ? nothing : roe_outage(r, s, beams, p)
    return sess
end

"""
    clear_outage!(sess::DesignSession) -> sess

Empty the hypothetical outage of the Outages tab.
"""
function clear_outage!(sess::DesignSession)
    _assign!(sess.roe.picked, String[])
    sess.roe.outage[] === nothing || (sess.roe.outage[] = nothing)
    return sess
end

"""
    review_stale(sess::DesignSession) -> Bool

Whether the target, the enabled beams, or a setting changed since the clearance or TaLIS
check.
"""
function review_stale(sess::DesignSession)
    t, bs = sess.target.target[], active_beams(sess.beams)
    return review_stale(sess.review, t, bs) || talis_stale(sess.talis, sess.review, t, bs)
end

"""
    load_preset!(sess::DesignSession, preset::Symbol)

Load a beam preset pointed for the current target (see [`preset_beams`](@ref)).
"""
load_preset!(sess::DesignSession, preset::Symbol) =
    (load_preset!(sess.beams, preset; target = sess.target); sess)

"""
The facility each starter is a mock-up for, and the beam preset a new target of it gets
when the beams are another facility's ([`new_target!`](@ref)): the hohlraum, frustraum
and halfraum starters are at NIF scale (the NIF quads), the backlighter foil is the
OMEGA example's (the OMEGA backlighter beams). No OMEGA-scale hohlraum starter yet: it
needs published dimensions.
"""
const STARTER_PRESETS = Dict(:hohlraum => :nif_quads, :frustraum => :nif_quads, :shock_tube => :nif_quads,
                             :opacity => :nif_quads, :foil => :omega_backlighter)

"""
    new_target!(sess::DesignSession, starter = :hohlraum) -> Bool

Start a new target from `starter` ([`new_target!`](@ref) on the session's target). The
previous target's results and display modes are cleared with [`clear_design!`](@ref).
Pulses written for another facility's beams are also cleared.

The starters belong to a facility ([`STARTER_PRESETS`](@ref)): when the beams are another facility's preset, or a preset
of the same facility that does not drive this kind of target (the OMEGA hohlraum beams
on a foil), the preset of the starter replaces them, pointed for the new target; a
hohlraum preset whose beams do not aim in the new target's entrance holes as
[`preset_pointing`](@ref) aims them (a halfraum pair after a hohlraum) is loaded again
for the new target. Imported beams are kept, as are the beams of an empty target
(`:none`).
"""
function new_target!(sess::DesignSession, starter::Symbol = :hohlraum)
    new_target!(sess.target, starter) || return false
    clear_design!(sess)                          # clears the previous target's results
    p = sess.beams.preset[]
    want = get(STARTER_PRESETS, starter, nothing)
    (want === nothing || p === :custom) && return true
    drives = starter === :foil ? p === :omega_backlighter : p in HOHLRAUM_PRESETS
    if facility_of(p) !== facility_of(want) || !drives
        # Pulses written for another facility's beams are not valid for the new beams.
        facility_of(p) === facility_of(want) || (sess.time.pulses[] === nothing || (sess.time.pulses[] = nothing))
        load_preset!(sess, want)
    elseif p in HOHLRAUM_PRESETS && sess.beams.aim_frame[] != preset_pointing(p; target = sess.target).aim_frame
        load_preset!(sess, p)
    end
    return true
end

"""
    clear_design!(sess::DesignSession) -> sess

Clear the session's results and display modes before a new design is loaded. The
commands that create a new target, open a session file, and import a VisRad workspace each
call this function.
Running jobs are stopped, and their results are discarded on arrival. The cleared results
are listed below.

  - Drive result, scenario, and x-ray image.
  - Optimization result.
  - Clearance and TaLIS reports, 1ω disposition, and inspected row.
  - Placement sweep result.
  - Drive history, retune histories, and irradiance checks.
  - Keep-out map, which is also hidden.
  - Rules-of-engagement scan and outage.

Settings that name parts of the previous design are reset to their defaults. They are
listed below.

  - Sweep subject, frame, line-of-sight object, and placement step.
  - Drive cavity, films, parts excluded from the drive, and wall cavity.
  - Parts named in the diagnostics' views.

Other analysis settings and the pulses are unchanged. The 3D view's display modes are
reset with [`reset_view!`](@ref). The counter `sess.designs` is incremented, and the
scene layers clear the diagnostic and comparison overlays after that change.
"""
function clear_design!(sess::DesignSession)
    _clear_drive!(sess.drive)
    clear_optimize!(sess.optimize)
    _assign!(sess.optimize.error, "")
    _clear_review!(sess.review)
    _clear_talis!(sess.talis)
    _clear_sweep!(sess.sweep)
    _clear_time!(sess.time)
    _assign!(sess.corridor.shown, false)
    clear_corridor!(sess.corridor)
    _assign!(sess.corridor.error, "")
    _clear_roe!(sess.roe)
    reset_view!(sess.view; cut_components = default_cut(sess.target))
    sess.designs[] += 1
    return sess
end

function _clear_drive!(dr::DriveState)
    dr.generation[] += 1                         # discards a running build's result
    dr.eval_generation[] += 1                    # discards a running evaluation's result
    _assign!(dr.building, false)
    _assign!(dr.evaluating, false)
    for r in (dr.enclosure, dr.cavity_index, dr.key, dr.lookup)
        r[] = nothing
    end
    dr.scenario[] === nothing || (dr.scenario[] = nothing)
    dr.result[] === nothing || (dr.result[] = nothing)
    dr.image_request[] === nothing || (dr.image_request[] = nothing)
    dr.image[] === nothing || (dr.image[] = nothing)
    _assign!(dr.view, :scene)
    _assign!(dr.build_seconds, 0.0)
    _assign!(dr.status, "")
    dr.retune_running[] || _assign!(dr.retune_status, "")
    _assign!(dr.cavity, false)
    _assign!(dr.cavity_point, zero(Vec3))
    _assign!(dr.films, Set{Symbol}())
    _assign!(dr.omitted, Set{Symbol}())
    _assign!(dr.wall_cavity, nothing)
    return dr
end

function _clear_review!(rv::ReviewState)
    # A running check is canceled at its next batch, and `_finish_clearance!` discards
    # its rows.
    rv.running[] && (rv.cancel[] = true; rv.running[] = false)
    rv.inputs[] = nothing
    rv.report[] === nothing || (rv.report[] = nothing)
    _assign!(rv.progress, (0, 0))
    _assign!(rv.status, "")
    _assign!(rv.error, "")
    _assign!(rv.view, :clearance)
    return rv
end

function _clear_talis!(tl::TaLISState)
    tl.generation[] += 1                         # discards a running check's result
    _assign!(tl.running, false)
    tl.inputs[] = nothing
    clear_talis_focus!(tl)
    tl.report[] === nothing || (tl.report[] = nothing)
    tl.disposition[] === nothing || (tl.disposition[] = nothing)
    _assign!(tl.pinch, false)
    _assign!(tl.status, "")
    _assign!(tl.error, "")
    return tl
end

function _clear_sweep!(sw::SweepState)
    # A running sweep is canceled after its current step, and `_finish_sweep!` discards
    # its rows.
    sw.running[] && (sw.cancel[] = true; sw.running[] = false)
    sw.inputs[] = nothing
    sw.result[] === nothing || (sw.result[] = nothing)
    _assign!(sw.selected, 0)
    _assign!(sw.progress, (0, 0))
    _assign!(sw.status, "")
    _assign!(sw.error, "")
    for (o, v) in ((sw.subject, :none), (sw.frame, :none), (sw.los_object, :none), (sw.mode, :translate),
                   (sw.step_index, 0), (sw.step_key, :none))
        _assign!(o, v)
    end
    return sw
end

function _clear_time!(tm::TimeState)
    tm.generation[] += 1                         # discards a running history's result
    tm.check_generation[] += 1                   # discards running irradiance checks
    tm.queued[] = false
    tm.check_queued[] = false
    tm.running[] && (tm.cancel[] = true)
    _assign!(tm.running, false)
    _assign!(tm.checking, false)
    tm.history[] === nothing || (tm.history[] = nothing)
    tm.retune[] === nothing || (tm.retune[] = nothing)
    tm.irradiance[] === nothing || (tm.irradiance[] = nothing)
    _assign!(tm.cursor, NaN)
    _assign!(tm.chart, :pulses)
    _assign!(tm.progress, (0, 0))
    _assign!(tm.status, "")
    _assign!(tm.view_parts, Dict{String,Dict{String,String}}())
    return tm
end

function _clear_roe!(rs::ROEState)
    rs.inputs[] = nothing
    rs.report[] === nothing || (rs.report[] = nothing)
    _assign!(rs.notes, String[])
    _assign!(rs.status, "")
    _assign!(rs.picked, String[])
    rs.outage[] === nothing || (rs.outage[] = nothing)
    return rs
end

"""
    remove_nodes!(sess::DesignSession, ids = selected_ids(sess.view)) -> NamedTuple

Remove the removable model-tree nodes in `ids` in a single edit. Parts, assemblies (with
their contents), and user frames go through [`remove_parts!`](@ref), and diagnostic
windows go through [`remove_window!`](@ref). Other nodes, such as pieces, beams, and
analyses, are skipped. The result is `(; removed, replaced, skipped, ok)`.

- `removed`: the removed names.
- `replaced`: the remaining parts that were re-placed in another frame at their current
  position ([`replaced_parts`](@ref)).
- `skipped`: the skipped ids.
- `ok`: whether the design accepted the removal. If not, `sess.target.error` gives the
  reason.

The axes of a removed frame are no longer drawn, and the selection moves to the target.
"""
function remove_nodes!(sess::DesignSession, ids = selected_ids(sess.view))
    ts = sess.target
    names, windows, skipped = Symbol[], Tuple{Symbol,Int}[], String[]
    for id in ids
        kind, key = selection_kind(id)
        if kind in (:part, :assembly, :frame) && part_index(ts, Symbol(key)) !== nothing
            push!(names, Symbol(key))
        elseif kind === :window && window_of(ts, Symbol(key)) !== nothing
            i, k = window_of(ts, Symbol(key))
            push!(windows, (ts.parts[][i].name, k))
        else
            push!(skipped, String(id))
        end
    end
    unique!(names)
    removed = String[]
    ok = true
    # the windows of the parts that stay, the highest number first (the others keep theirs)
    for (part, k) in sort!(unique!(windows); by = w -> (w[1], -w[2]))
        part in names && continue
        label = String(piece_name(part, window_name(k)))
        remove_window!(ts, k; part) ? push!(removed, label) : (ok = false)
    end
    replaced = Symbol[]
    if !isempty(names)
        replaced = replaced_parts(ts, names)
        if remove_parts!(ts, names)
            append!(removed, String.(names))
            foreach(n -> set_triad!(sess.view, n, false), names)
        else
            ok = false
            empty!(replaced)
        end
    end
    isempty(removed) || select!(sess.view, "target")
    return (; removed, replaced, skipped, ok)
end

"""
    insert_starter!(sess::DesignSession, kind; frame = :tcc) -> Bool

Insert starter `kind` ([`insert_starter!`](@ref) on the session's target). When a hohlraum
preset is active ([`HOHLRAUM_PRESETS`](@ref)) and no beam aimed in an entrance hole
before, the beams held in `:tcc` then aim in the new entrance holes
([`aim_in_lehs!`](@ref)); beams that already drive a hohlraum stay with it.
"""
function insert_starter!(sess::DesignSession, kind::Symbol; frame::Symbol = :tcc)
    bt = sess.beams
    driving = any(f -> occursin(r"\.leh_(top|bottom)$", String(f)), bt.aim_frame[])
    insert_starter!(sess.target, kind; frame) || return false
    driving || aim_in_lehs!(bt, sess.target)
    return true
end

# Abandon jobs in flight. Their results are dropped when they arrive, and a closing window
# restores inline delivery.
function _abandon_jobs!(sess::DesignSession)
    sess.mesh_generation[] += 1
    _assign!(sess.meshing, "")
    # parts still remeshing stay `pending`, and a target being built `building`: the
    # drive and the checks finish them inline (`await_target!`); capsule fits are dropped
    sess.target.mesh_job[] += 1
    isempty(sess.target.fitting[]) ||
        (sess.status[] = "The capsule fit for " * join(sort!(String.(collect(sess.target.fitting[]))), ", ") *
                         " was abandoned when the window closed; set the role again")
    _cancel_fits!(sess.target)
    sess.build_queued[] = false
    sess.drive.generation[] += 1
    sess.drive.eval_generation[] += 1
    sess.drive.building[] = false
    sess.drive.evaluating[] = false
    sess.sweep.cancel[] = true
    for (job, cancel!) in ((sess.optimize, cancel_optimize!), (sess.review, cancel_clearance!),
                           (sess.talis, cancel_talis!), (sess.sweep, _ -> nothing))
        job.running[] || continue
        cancel!(job)                       # the worker stops at its next check
        job.running[] = false
        job.status[] = "Abandoned when the window closed"
    end
    tm = sess.time
    tm.queued[] = false
    tm.check_queued[] = false
    tm.running[] && (tm.generation[] += 1; tm.cancel[] = true; tm.running[] = false;
                     tm.status[] = "Abandoned when the window closed")
    tm.checking[] && (tm.check_generation[] += 1; tm.checking[] = false;
                      tm.status[] = "Abandoned when the window closed")
    return sess
end
