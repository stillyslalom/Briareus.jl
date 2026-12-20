# This file defines the presenter's tick and the `br_*` commands that a window calls. Each
# command acts on the calling task's presenter (`current_presenter`).

# ---------------------------------------------------------------- commands

"""
    request_tab(key)

Show a results tab of the open window (`"beams"`, `"drive"`, `"time"`, `"optimize"`,
`"clearance"`, `"sweep"`, `"talis"`), as its menus do.
"""
request_tab(key::AbstractString) = (sh = current_presenter(); sh === nothing ||
                                    (_set!(sh, "resultsRequest", ""); _set!(sh, "resultsRequest", String(key))); nothing)

"""
    request_help(topic)

Open Help at `topic`, as a click on an ⓘ does. `topic` is a key of
`frontend/src/help/topics.ts`, such as `"talis.tolerance"`, or `""` for the first page.
"""
request_help(topic::AbstractString) = (sh = current_presenter(); sh === nothing ||
                                       (_set!(sh, "helpRequest", ""); _set!(sh, "helpRequest", "topic:" * String(topic))); nothing)

"The documentation's Desktop application page online (Help ▸ Documentation)."
const DOCS_URL = "https://stillyslalom.github.io/Briareus.jl/dev/gui/"

"""
    br_docs_url() -> String

The Desktop application page of the documentation: a local build of a development
checkout (`docs/build`, from `docs/make.jl`) when there is one, otherwise `DOCS_URL`.
"""
function br_docs_url()
    build = normpath(joinpath(@__DIR__, "..", "..", "..", "docs", "build"))
    for page in (joinpath(build, "gui.html"), joinpath(build, "gui", "index.html"))
        isfile(page) && return "file:///" * replace(page, '\\' => '/')
    end
    return DOCS_URL
end

"""
    request_popup(key)

Open a panel of the open window by `key`, as its menus do: `"retune"` (Retune to a
reference drive), `"transform"` (Coordinate transform), or `"cadprep"` (Prepare CAD target).
"""
function request_popup(key::AbstractString)
    sh = current_presenter()
    sh === nothing && return nothing
    _set!(sh, "popupRequest", "")
    _set!(sh, "popupRequest", String(key))
    return nothing
end

"""
    request_cut_settings()

Open the Cut settings panel of the open window.
"""
function request_cut_settings()
    sh = current_presenter()
    sh === nothing && return nothing
    _set!(sh, "cutSettingsRequest", false)
    _set!(sh, "cutSettingsRequest", true)
    return nothing
end

# Convert a file URL from a file dialog to a local path. A plain path is returned without
# surrounding whitespace and without one pair of surrounding double or single quotes, as
# Windows' "Copy as path" adds.
function _url_to_path(url::AbstractString)
    s = String(strip(url))
    length(s) >= 2 && s[1] in ('"', '\'') && s[end] == s[1] && (s = String(strip(s[2:prevind(s, end)])))
    startswith(s, "file://") || return s
    s = s[8:end]                                   # drop "file://"
    Sys.iswindows() && startswith(s, "/") && occursin(r"^/[A-Za-z]:", s) && (s = s[2:end])
    return _percent_decode(s)
end

function _percent_decode(s::String)
    io = IOBuffer()
    i = firstindex(s)
    while i <= lastindex(s)
        if s[i] == '%' && i + 2 <= lastindex(s)
            write(io, parse(UInt8, s[i+1:i+2]; base = 16))
            i += 3
        else
            write(io, s[i])
            i = nextind(s, i)
        end
    end
    return String(take!(io))
end

# Run a command body on the calling task's presenter. An error goes to the status line
# and the log, so no exception reaches the consumer.
function _with_shell(f, dirty::UInt16 = _DIRTY_ALL)
    sh = current_presenter()
    sh === nothing && return nothing
    try
        f(sh)
    catch err
        sh.sess.status[] = "Error: " * Controllers._errmsg(err)
        @error "BriareusGUI callback failed" exception = (err, catch_backtrace())
    end
    _mark!(sh.dirty, dirty)
    return nothing
end

# The mask of a callback that only sets observables of the session: each observable marks
# the domains that show it (`_dirty_sources`), and the callback marks the edit.
const _DIRTY_OBSERVED = _dirty_mask()

"""
    tick!(sh::Presenter) -> Bool

Run the queued background updates, then refresh what `sh` shows. After an edit, the tick records the design for undo and
refreshes the dirty domains. While a job runs, the tick refreshes every panel four times
a second. Return whether a refresh ran. `sh` is the current presenter during the tick.
"""
tick!(sh::Presenter) = with_presenter(() -> _tick!(sh), sh)

function _tick!(sh::Presenter)
    while isready(sh.queue)
        f = take!(sh.queue)
        try
            f()
        catch err
            @error "BriareusGUI background update failed" exception = (err, catch_backtrace())
        end
    end
    sess = sh.sess
    # After any action, note the design for undo and then show the new state.
    mask = _take_dirty!(sh.dirty)
    if mask != _DIRTY_NONE
        record!(sess)
        _refresh!(sh, mask)
        sh.last_refresh = time()
        return true
    elseif (sess.drive.building[] || sess.optimize.running[] || sess.review.running[] ||
            sess.talis.running[] || sess.time.running[] || sess.sweep.running[] ||
            !target_ready(sess.target)) &&
           time() - sh.last_refresh > 0.25
        # Running jobs report elapsed time four times a second. This is not a design edit,
        # since a snapshot for undo every tick took a third of the GUI thread during a drive.
        _refresh!(sh)
        sh.last_refresh = time()
        return true
    end
    return false
end

_sym(x) = Symbol(String(x))
_parse(text, what) = Controllers._parse_number(string(text), what)

# Model tree and selection
br_select(id) = _with_shell(sh -> select!(sh.sess.view, String(id)))
br_select_add(id) = _with_shell(sh -> select_add!(sh.sess.view, String(id)))
br_select_range(id) = _with_shell(sh -> select_range!(sh.sess.view, [r.id for r in model_tree(sh.sess)],
                                                      String(id)))

# The nodes a tree action on `id` applies to: the whole selection when `id` is in it.
function _acted_nodes(sh, id)
    ids = selected_ids(sh.sess.view)
    return String(id) in ids ? ids : [String(id)]
end
# Component name of a component node (`nothing` for other nodes).
function _node_component(sess, id)
    kind, key = selection_kind(id)
    kind in (:comp, :part) && return Symbol(key)
    kind === :window && return Symbol(key)
    return nothing
end
_node_beam_names(sess, id) = [sess.beams.beams[][i].name for i in node_beams(sess.beams, id)]

# Count the NIF quads that the tree's Split and Merge commands would change for the nodes
# that a menu on `id` acts on. Return the number listed as one beam and the number listed
# as their four beams.
function br_node_quads(id)
    sh = current_presenter()
    sh === nothing && return [0, 0]
    bt = sh.sess.beams
    idx = unique!(reduce(vcat, (node_beams(bt, n) for n in _acted_nodes(sh, id)); init = Int[]))
    isempty(idx) && return [0, 0]
    return [length(Controllers.quads_to_split(bt, idx)), length(Controllers.quads_to_merge(bt, idx))]
end
# Return the state that the tree's row menu needs for the rows that a menu on `id` acts on,
# as integers. The entries are the show and include flags (`br_node_flags`), the quad
# counts to split and merge (`br_node_quads`), whether the row is a hohlraum piece that
# accepts a role, its role (an index into `PIECE_ROLES`, from 0), and whether each role is
# allowed.
function br_node_menu(id)
    sh = current_presenter()
    sh === nothing && return [fill(0, 6 + length(PIECE_ROLES)); -1; 0]
    f, q = br_node_flags(id), br_node_quads(id)
    kind, key = selection_kind(String(id))
    pr = kind in (:comp, :window) ? piece_roles(sh.sess.target, Symbol(key)) : nothing
    # The last two entries serve a menu opened from the 3D view, which has no tree row to
    # read them from. The first is the display mode that the node's components share (an
    # index into `displayLabels`): -1 for a node without components, and the number of
    # modes when the components differ. The second is whether the node is selected.
    modes = Symbol[display_mode(sh.sess.view, c) for c in node_components(sh.sess, String(id))]
    display = isempty(modes) ? -1 : allequal(modes) ? findfirst(==(modes[1]), DISPLAY_MODES) - 1 :
              length(DISPLAY_MODES)
    return Int[f[1], f[2], q[1], q[2], pr !== nothing && length(pr.roles) > 1,
               pr === nothing ? 0 : findfirst(==(pr.role), PIECE_ROLES) - 1,
               (pr !== nothing && r in pr.roles for r in PIECE_ROLES)..., display,
               String(id) in selected_ids(sh.sess.view)]
end
# Whether a node is shown in the 3D view and takes part in the calculations, for the
# tree's right-click menu: [shown, included].
function br_node_flags(id)
    sh = current_presenter()
    sh === nothing && return [true, true]
    sess = sh.sess
    # For a user frame the switch shows whether its axes are drawn, in place of whether
    # it is shown.
    kind, key = selection_kind(String(id))
    kind === :frame && return [Symbol(key) in sess.view.triads[], true]
    # A part or an assembly is shown when all of its components are, and included when
    # none is left out.
    if kind in (:part, :assembly)
        cs = node_components(sess, String(id))
        g = sess.target.ghost[]
        out = g === nothing ? Set{Symbol}() : Set(c.name for c in g.components)
        return [all(c -> display_mode(sess.view, c) !== :invisible, cs), !any(in(out), cs)]
    end
    c = _node_component(sess, String(id))
    if c !== nothing
        return [display_mode(sess.view, c) !== :invisible, !(c in sess.target.excluded[])]
    end
    idx = node_beams(sess.beams, String(id))
    isempty(idx) && return [true, true]
    bs = sess.beams.beams[]
    return [all(i -> beam_drawn(sess.view, bs[i].name, 3), idx), all(i -> sess.beams.enabled[][i], idx)]
end
# Show or hide nodes: a component becomes opaque or invisible, and the 3ω light of a beam
# is drawn or not.
function br_node_show(id, on)
    _with_shell() do sh
        sess = sh.sess
        for n in _acted_nodes(sh, id)
            cs = node_components(sess, n)
            if !isempty(cs)
                foreach(c -> _show_component!(sess.view, c, Bool(on)), cs)
            else
                set_beams_drawn!(sess.view, _node_beam_names(sess, n), 3, Bool(on))
            end
        end
    end
end
# Showing an invisible component makes it opaque; another mode is kept.
_show_component!(v, c, on) = on ? (display_mode(v, c) === :invisible && set_display!(v, c, :opaque)) :
                                  set_display!(v, c, :invisible)
# Set the display mode of the components under the nodes acted on in the tree or in
# Properties, which for a part or an assembly means every component it contains.
function br_set_display(id, mode)
    _with_shell() do sh
        m = mode isa Real ? DISPLAY_MODES[round(Int, mode) + 1] : _sym(mode)
        cs = unique!(reduce(vcat, (node_components(sh.sess, n) for n in _acted_nodes(sh, id)); init = Symbol[]))
        isempty(cs) || set_display!(sh.sess.view, cs, m)
    end
end
# Draw every hidden component opaque, in the calculations or excluded from them. The
# components in another display mode keep it.
function br_show_all_parts()
    _with_shell() do sh
        v = sh.sess.view
        set_display!(v, [n for (n, m) in v.display[] if m === :invisible], :opaque)
    end
end
# Set a dot in the beam matrix for the beams under the nodes acted on, or for every beam
# on the "beams" node. `row` is "use" (participation in the calculations) or "draw", and
# `h` is the harmonic 1, 2, or 3.
function br_beam_dot(id, row, h, on)
    _with_shell() do sh
        sess = sh.sess
        idx = sort!(unique!(reduce(vcat, (node_beams(sess.beams, n) for n in _acted_nodes(sh, id));
                                   init = Int[])))
        isempty(idx) && return
        h, on = Int(h), Bool(on)
        if String(row) == "use"
            set_participation!(sess.beams, idx, h, on)
        else
            set_beams_drawn!(sess.view, [sess.beams.beams[][i].name for i in idx], h, on)
        end
    end
end
function br_node_include(id, on)
    _with_shell() do sh
        sess = sh.sess
        comps = Symbol[]
        for n in _acted_nodes(sh, id)
            # An assembly stands for the parts of its subtree.
            c = _node_component(sess, n)
            kind, key = selection_kind(n)
            if kind === :assembly
                push!(comps, Symbol(key))
            elseif c !== nothing
                push!(comps, c)
            else
                idx = node_beams(sess.beams, n)
                isempty(idx) || set_set_enabled!(sess.beams, idx, Bool(on))
            end
        end
        # CAD parts put back are remeshed on workers (the target follows when ready)
        isempty(comps) || include_components!(sess, comps, Bool(on))
    end
end
br_toggle_expand(id) = _with_shell(sh -> toggle_expanded!(sh.sess.view, String(id)), _DIRTY_OBSERVED)
br_tree_filter(text) = _with_shell(sh -> set_tree_filter!(sh.sess.view, String(text)), _DIRTY_OBSERVED)
function br_tree_on(id, on)
    _with_shell() do sh
        sess = sh.sess
        kind, key = selection_kind(String(id))
        on = Bool(on)
        if kind in (:group, :quad, :beam)
            idx = String(id) == sess.view.selection[] ? selected_beams(sess) : node_beams(sess.beams, String(id))
            isempty(idx) || set_set_enabled!(sess.beams, idx, on)
        elseif kind === :beams
            Controllers._assign!(sess.beams.enabled, fill(on, length(sess.beams.beams[])))
        elseif kind in (:comp, :part, :window, :assembly)
            # When the box belongs to a selected node, act on every selected component,
            # including every component of a selected part or assembly.
            for n in _acted_nodes(sh, id), c in node_components(sess, n)
                _show_component!(sess.view, c, on)
            end
        end
    end
end
# Target
# File ▸ New target starts from a starter with its facility beams. The starter "empty"
# starts a design without parts.
function br_new_target(starter)
    _with_shell() do sh
        s = _sym(starter)
        new_target!(sh.sess, s === :empty ? :none : s) || return
        sh.session_path = ""                  # a new design, which no session file contains yet
        select!(sh.sess.view, "target")
        sh.sess.status[] = s === :empty ? "New target: empty (Insert adds parts)" :
                           "New target: " * STARTER_LABELS[s] * ", " * Controllers.beams_label(sh.sess.beams)
    end
end
# Return the selection's frame, where Insert places a starter. For a selected part,
# window, or assembly it is that node's frame, and for a piece it is the piece frame in its
# part. Without such a selection it is TCC.
function _selected_frame(sess)
    ts = sess.target
    kind, key = selection_kind(sess.view.selection[])
    kind in (:part, :comp, :window, :frame, :assembly) || return :tcc
    n = Symbol(key)
    part_index(ts, n) === nothing || return n
    for c in ts.target[].components
        c.name === n && c.part !== n && return piece_frame(n, c.part)
    end
    return :tcc
end
br_set_resolution(r) = _with_shell(sh -> set_resolution!(sh.sess.target, _sym(r)))
br_edit_mesh(key, text) = _with_shell(sh -> edit_mesh!(sh.sess.target, _sym(key), string(text)))
# Add a window to the selected (or first) hohlraum part's wall, and select it.
function br_add_window()
    _with_shell() do sh
        ts = sh.sess.target
        i = _window_part_index(sh.sess)
        part = i === nothing ? nothing : ts.parts[][i].name
        add_window!(ts; part) || return
        p = ts.parts[][_window_part_index(sh.sess)]
        select!(sh.sess.view, "window:" * String(piece_name(p.name, window_name(length(p.windows)))))
    end
end
# The hohlraum part of the window page (`_window_part_index`).
_window_part(sh) = (i = _window_part_index(sh.sess); i === nothing ? nothing : sh.sess.target.parts[][i].name)
function br_edit_window(row, key, text)
    _with_shell() do sh
        k = round(Int, row)
        # a rejected edit keeps the window: re-send its row so the field shows it again
        edit_window!(sh.sess.target, k, _sym(key), string(text); part = _window_part(sh)) ||
            _resend_row!(sh, :windowModel, k)
    end
end
function br_window_round(row, on)
    _with_shell() do sh
        k = round(Int, row)
        set_window_round!(sh.sess.target, k, Bool(on); part = _window_part(sh)) ||
            _resend_row!(sh, :windowModel, k)
    end
end
function br_window_open(row, on)
    _with_shell() do sh
        k = round(Int, row)
        set_window_open!(sh.sess.target, k, Bool(on); part = _window_part(sh)) ||
            _resend_row!(sh, :windowModel, k)
    end
end
function br_add_part(kind)
    _with_shell() do sh
        ts = sh.sess.target
        if add_part!(ts, _sym(kind))
            "target" in sh.sess.view.expanded[] || toggle_expanded!(sh.sess.view, "target")
            select!(sh.sess.view, "part:" * String(ts.parts[][end].name))
            sh.sess.status[] = "Inserted " * String(ts.parts[][end].name) * " at TCC"
        else
            sh.sess.status[] = "Not inserted: " * ts.error[]
        end
    end
end
function br_add_stl(url)
    _with_shell() do sh
        ts = sh.sess.target
        path = _url_to_path(String(url))
        n0 = length(ts.parts[])
        # one part, or one per named solid of a multi-body export, in one assembly
        if add_stl_parts!(ts, path)
            new = ts.parts[][n0+1:end]
            n = count(!is_assembly, new)
            if n == 1
                name = String(new[1].name)
                select!(sh.sess.view, "part:" * name)
                sh.sess.status[] = "Added $name from $(basename(path)). Set scale (mm per file unit) and position in Properties."
            else
                a = new[end]
                id = part_node_id(a)
                id in sh.sess.view.expanded[] || toggle_expanded!(sh.sess.view, id)
                select!(sh.sess.view, id)
                sh.sess.status[] = "Added $n parts (one per solid) from $(basename(path)) in assembly $(a.name). " *
                                   "Set scale and positions in Properties."
            end
        end
    end
end
_resend_part_fields!(sh) = foreach(i -> _resend_row!(sh, :partFieldModel, i), eachindex(sh.rows[:partFieldModel]))
# The selected parts (indices), the one shown in Properties first: edits apply to all.
function _selected_parts(sh)
    ts = sh.sess.target
    idx = Int[]
    for id in selected_ids(sh.sess.view)
        kind, key = selection_kind(id)
        kind in (:part, :frame, :assembly) || continue
        i = part_index(ts, Symbol(key))
        i === nothing || push!(idx, i)
    end
    return idx
end
function br_edit_part(key, text)
    _with_shell() do sh
        ts = sh.sess.target
        idx = _selected_parts(sh)
        isempty(idx) && return
        k = _sym(key)
        if k === :name                                  # names are per part
            i = idx[1]
            edit_part!(ts, i, k, string(text)) ?
                select!(sh.sess.view, part_node_id(ts.parts[][i])) : _resend_part_fields!(sh)
            return
        end
        ok = true
        current = Controllers._drive_current(sh.sess)
        changed = Symbol[]
        for i in idx
            p = ts.parts[][i]
            haskey(p.values, k) || continue  # a field of other kinds
            old = copy(p.values)
            ok &= edit_part!(ts, i, k, string(text))
            ts.parts[][i].values != old && push!(changed, p.name)
        end
        ok || _resend_part_fields!(sh)
        # An edit that makes the drive out of date clears the drive results, so the status
        # line reports the edit and the out-of-date drive.
        if !isempty(changed) && current && !Controllers._drive_current(sh.sess)
            rows = _part_field_rows(ts.parts[][part_index(ts, changed[1])])
            r = findfirst(r -> r.key == String(k), rows)
            what = r === nothing ? String(k) * " " * strip(string(text)) :
                   rows[r].label * " " * rows[r].value * (isempty(rows[r].unit) ? "" : " " * rows[r].unit)
            sh.sess.status[] = _part_edit_text(sh.sess, changed, what, current)
        end
    end
end
# A hohlraum part's section list: break k's height or radius, a break added in the longest
# section, an inner break removed (the first selected part; k counts from 0).
function _section_edit(f)
    _with_shell() do sh
        idx = _selected_parts(sh)
        isempty(idx) && return
        f(sh.sess.target, idx[1]) && return
        for k in ("partSectionZ", "partSectionR")       # a rejected edit shows the table again
            _resend!(sh, k)
        end
    end
end
br_section_edit(k, field, text) =
    _section_edit((ts, i) -> edit_hohlraum_break!(ts, i, Int(k) + 1, _sym(field), string(text)))
br_section_add() = _section_edit((ts, i) -> add_hohlraum_break!(ts, i))
br_section_remove(k) = _section_edit((ts, i) -> remove_hohlraum_break!(ts, i, Int(k) + 1))
function br_part_flag(flag, on)
    _with_shell() do sh
        ts = sh.sess.target
        f = _sym(flag)
        current = Controllers._drive_current(sh.sess)
        changed = Symbol[]
        for i in _selected_parts(sh)
            p = ts.parts[][i]
            getproperty(p, f) == Bool(on) && continue
            set_part_flag!(ts, i, f, Bool(on)) && push!(changed, p.name)      # a refusal sets `ts.error`
        end
        isempty(changed) || (sh.sess.status[] = _part_edit_text(sh.sess, changed, _PART_FLAG_TEXT[f][Bool(on) ? 1 : 2], current))
    end
end
# The words for a part check box in Properties when it is checked and when it is not, for
# the status line of the edit.
const _PART_FLAG_TEXT = Dict(:two_sided => ("two-sided", "one-sided"),
                             :inward => ("radiating side flipped (inside or back)", "radiating side outside or front"),
                             :aperture => ("aperture", "not an aperture"),
                             :film => ("translucent film", "not a translucent film"))
# Return the status line for an edit of the parts `names` to the setting `what`, in the
# form of a role change's line (`Controllers._role_change_text`): the parts and the new
# setting. When the drive was current before the edit (`current`) and is not after it, the
# line adds that the drive is out of date.
function _part_edit_text(sess, names, what::AbstractString, current::Bool)
    who = length(names) > 3 ? Controllers.counted(length(names), "part") : Controllers._and_list(String.(names))
    text = who * ": " * what
    current && !Controllers._drive_current(sess) && (text *= ". Drive is out of date; compute again.")
    return text
end
# Return a frame's name in the menus: the TCC label, or the name of a user frame, part, or
# piece frame (part ▸ piece). `ts` is the design that contains the frames, which is
# the window's design by default.
function _frame_label(f::Symbol, ts = (sh = current_presenter(); sh === nothing ? nothing : sh.sess.target))
    haskey(FRAME_LABELS, f) && return FRAME_LABELS[f]
    s = String(f)
    i = findfirst('.', s)
    if i === nothing
        k = ts === nothing ? nothing : part_index(ts, f)
        p = k === nothing ? nothing : ts.parts[][k]
        p !== nothing && is_port_frame(p) && return "Port frame: " * s * " (" * p.object * ")"
        p !== nothing && p.kind === :frame && return "Frame: " * s
        p !== nothing && p.kind === :assembly && return "Assembly: " * s
        return "Part: " * s
    end
    return Controllers._piece_frame_label(s, i)
end
const _frame_column_label = Controllers._frame_column_label
# A part's frame and its pieces' (`piece_frame_defs`), in order.
_with_piece_frames(ps) = Symbol[n for q in ps for n in (q.name, first.(piece_frame_defs(q))...)]
# The parts in menu order: the user frames first, then the parts.
_frames_first(ps) = [filter(q -> q.kind === :frame, ps); filter(q -> q.kind !== :frame, ps)]
# Frames a part can be placed in: TCC, the user frames, then the other parts and their pieces.
function _part_frame_choices(sess, p)
    return [:tcc; _with_piece_frames(q for q in _frames_first(sess.target.parts[]) if q.name !== p.name)]
end
# Frames to move along or aim in: TCC, the user frames, then every part and its pieces.
function _move_frame_choices(sess)
    return [:tcc; _with_piece_frames(_frames_first(sess.target.parts[]))]
end
# A user frame's line under its name: where it is in the chamber, and what uses it.
function _frame_info(sess, p)
    F = part_frames(sess.target)[p.name]
    _, θ, φ = coords_of(F.R[:, 3], :spherical)
    nb = count(==(p.name), sess.beams.aim_frame[])
    nu = length(frame_users(sess.target, p.name))
    use = join(filter(!isempty, [nb == 0 ? "" : Controllers.counted(nb, "beam") * " aimed",
                                 nu == 0 ? "" : Controllers.counted(nu, "part or frame", "parts or frames") * " placed"]), ", ")
    return "origin " * Controllers.point_text(F.origin) * @sprintf("; z axis θ %.4g°, φ %.4g°", θ, φ) *
           (isempty(use) ? "" : "; " * use)
end
# An assembly's line under its name: its members, where its frame is, the beams aimed in it.
function _assembly_info(sess, p)
    ps = sess.target.parts[]
    nk, na = length(assembly_parts(ps, p.name)), count(is_assembly, assembly_children(ps, p.name))
    F = part_frames(sess.target)[p.name]
    nb = count(==(p.name), sess.beams.aim_frame[])
    what = join(filter(!isempty, [nk == 1 ? "1 part" : "$nk parts",
                                  na == 0 ? "" : na == 1 ? "1 assembly" : "$na assemblies",
                                  nb == 0 ? "" : nb == 1 ? "1 beam aims in it" : "$nb beams aim in it"]), ", ")
    return what * ", origin " * Controllers.point_text(F.origin)
end
# The model tree's assembly commands. New assembly: of the selected parts and assemblies
# (an empty one with none), selected and open.
function br_new_assembly()
    _with_shell() do sh
        sess = sh.sess
        ts = sess.target
        members = [ts.parts[][i].name for i in _selected_parts(sh) if ts.parts[][i].kind !== :frame]
        add_assembly!(ts; members) || return
        a = last(assemblies(ts))
        id = part_node_id(a)
        for e in ("target", id)
            e in sess.view.expanded[] || toggle_expanded!(sess.view, e)
        end
        select!(sess.view, id)
        sess.status[] = "Added assembly $(a.name)" * (isempty(members) ? "" : " containing " * join(String.(members), ", "))
    end
end
# Move the selected parts and assemblies into the assembly of `assemblyChoices`, where 0 is
# the top level.
function br_move_into_assembly(index)
    _with_shell() do sh
        sess = sh.sess
        ts = sess.target
        k = Int(index)
        as = assemblies(ts)
        0 <= k <= length(as) || return
        a = k == 0 ? TOP_LEVEL : as[k].name
        names = [ts.parts[][i].name for i in _selected_parts(sh)]
        isempty(names) && return
        move_into_assembly!(ts, names, a) || (sess.status[] = uppercasefirst(ts.error[]); return)
        a === TOP_LEVEL || (id = "assembly:" * String(a); id in sess.view.expanded[] || toggle_expanded!(sess.view, id))
        sess.status[] = "Moved " * join(String.(names), ", ") * (a === TOP_LEVEL ? " to the top level" : " into $a")
    end
end
# Ungroup the selected assembly; its members stay in its parent.
function br_ungroup_assembly()
    _with_shell() do sh
        sess = sh.sess
        kind, key = selection_kind(sess.view.selection[])
        kind === :assembly || return
        ungroup_assembly!(sess.target, Symbol(key)) || (sess.status[] = uppercasefirst(sess.target.error[]); return)
        sess.status[] = "Ungrouped $key"
    end
end
# Rename the selected part, assembly or frame (what refers to it follows).
function br_rename_node(text)
    _with_shell() do sh
        sess = sh.sess
        kind, key = selection_kind(sess.view.selection[])
        kind in (:part, :assembly, :frame) || return
        i = part_index(sess.target, Symbol(key))
        i === nothing && return
        if edit_part!(sess.target, i, :name, string(text))
            select!(sess.view, part_node_id(sess.target.parts[][i]))
        else
            sess.status[] = "Not renamed: " * sess.target.error[]
        end
    end
end
# Move the selected part to another frame, keeping it where it is (index into
# `frameLabels`).
function br_part_frame(index)
    _with_shell() do sh
        ts = sh.sess.target
        idx = _selected_parts(sh)
        isempty(idx) && return
        frame = _part_frame_choices(sh.sess, ts.parts[][idx[1]])[Int(index)+1]
        ok = true
        for i in idx
            ok &= set_part_frame!(ts, i, frame)
        end
        ok || _set!(sh, "partFrame", -1)
    end
end

# The frames a placement step of part `p` can refer to (every frame but the part frame),
# with "" first for none where the step allows it, and their menu labels.
function _step_ref_options(sess, p, st)
    frames = [f for f in _move_frame_choices(sess) if f !== p.name]
    labels = _frame_label.(frames)
    st isa Roll && return [Symbol(""); frames], ["(relative to the current roll)"; labels]
    st isa Offset && return [Symbol(""); frames], ["(the part axes)"; labels]
    return frames, labels
end

const _STEP_AXES = ("x", "y", "z")

# What step `k` fixes, from the placement report `r`, and how far the part ends from it.
function _step_note(r, k, st)
    t, q = r.fixed[k]
    plural(n, w) = "$n $w" * (n == 1 ? "" : "s")
    note = Briareus.GUIAPI.is_relative_step(st) ? "relative move" :
           k in r.redundant ? "redundant (adds no constraint)" :
           "fixes " * join(filter(!isempty, [t > 0 ? plural(t, "translation") : "",
                                            q > 0 ? plural(q, "rotation") : ""]), ", ")
    mm, deg = r.residuals[k]
    off = filter(!isempty, [mm > 1e-9 ? _num(mm) * " mm" : "", deg > 1e-7 ? _num(deg) * "°" : ""])
    isempty(off) || (note *= "; off by " * join(off, ", ") * " after later moves")
    return note
end

# The inspector rows of part `i`'s placement steps, and a note on what stays free.
function _step_rows(sess, i)
    ts = sess.target
    p = ts.parts[][i]
    rows = StepRow[]
    isempty(p.steps) && return rows, ""
    r = try
        part_placement(ts, i)
    catch err
        err isa ArgumentError || rethrow()
        nothing
    end
    for (k, st) in enumerate(p.steps)
        kind = step_kind(st)
        push!(rows, StepRow(k, "head", "", "$k. " * PART_STEP_LABELS[kind], "",
                            r === nothing ? "" : _step_note(r, k, st), "", 0))
        if hasfield(typeof(st), :ref)
            opts, labels = _step_ref_options(sess, p, st)
            cur = something(st.ref, Symbol(""))
            label = st isa Offset ? "Offset frame" : st isa Roll ? "Reference frame" : "Frame"
            push!(rows, StepRow(k, "choice", "ref", label, "", "", join(labels, "|"),
                                something(findfirst(==(cur), opts), 1) - 1))
        end
        if hasfield(typeof(st), :point)
            for (c, key) in enumerate(("px", "py", "pz"))
                push!(rows, StepRow(k, "number", key, "Point " * _STEP_AXES[c] * " (in the frame)", "mm",
                                    _num(st.point[c]), "", 0))
            end
        end
        if hasfield(typeof(st), :delta)
            for (c, key) in enumerate(("dx", "dy", "dz"))
                push!(rows, StepRow(k, "number", key, "Offset " * _STEP_AXES[c], "mm", _num(st.delta[c]), "", 0))
            end
        end
        if hasfield(typeof(st), :axis) && !(st isa Roll && st.ref === nothing)
            j = findfirst(a -> st.axis == Briareus.GUIAPI.step_axis(Symbol(a)), _STEP_AXES)
            choices = j === nothing ? [_STEP_AXES...; "(" * join(_num.(st.axis), ", ") * ")"] : [_STEP_AXES...]
            label = st isa Rotate ? "About its axis" : st isa Roll ? "Reference axis" : "Frame axis"
            push!(rows, StepRow(k, "choice", "axis", label, "", "", join(choices, "|"),
                                something(j, length(choices)) - 1))
        end
        st isa Union{OnAxis,Distance} &&
            push!(rows, StepRow(k, "number", "distance", st isa OnAxis ? "Distance along the axis" : "Distance",
                                st isa OnAxis ? "mm (blank = nearest point)" : "mm",
                                st.distance === nothing ? "" : _num(st.distance), "", 0))
        hasfield(typeof(st), :angle) &&
            push!(rows, StepRow(k, "number", "angle", "Angle", "°", _num(st.angle), "", 0))
        st isa Facing && push!(rows, StepRow(k, "choice", "side", "z axis", "", "",
                                             "toward the point|away from the point", st.side === :front ? 0 : 1))
        hasfield(typeof(st), :flip) &&
            push!(rows, StepRow(k, "check", "flip", "Opposite direction", "", "", "", st.flip ? 1 : 0))
    end
    r === nothing && return rows, ""
    nt, nr = length(r.free_translation), length(r.free_rotation)
    note = nt + nr == 0 ? "Position and orientation are fully constrained by steps." :
           "Remaining degrees of freedom: " * Controllers.counted(nt, "translation") * ", " *
           Controllers.counted(nr, "rotation") * " (set by placement fields above)."
    return rows, note
end

# Edits of the shown part's placement steps (`k` from 1); a rejected one shows the rows again.
function _step_action(f, sh)
    ts = sh.sess.target
    idx = _selected_parts(sh)
    isempty(idx) && return
    f(ts, idx[1]) === false || return
    foreach(i -> _resend_row!(sh, :stepModel, i), eachindex(sh.rows[:stepModel]))
end
br_step_add(index) = _with_shell(sh -> _step_action((ts, i) -> add_part_step!(ts, i, PART_STEP_KINDS[Int(index)+1]), sh))
br_step_remove(k) = _with_shell(sh -> _step_action((ts, i) -> remove_part_step!(ts, i, Int(k)), sh))
br_step_move(k, by) = _with_shell(sh -> _step_action((ts, i) -> move_part_step!(ts, i, Int(k), Int(by)), sh))
br_step_edit(k, key, text) =
    _with_shell(sh -> _step_action((ts, i) -> edit_part_step!(ts, i, Int(k), _sym(key), string(text)), sh))
function br_step_choice(k, key, index)
    _with_shell() do sh
        _step_action(sh) do ts, i
            st = ts.parts[][i].steps[Int(k)]
            j, key = Int(index) + 1, _sym(key)
            value = key === :ref ? String(first(_step_ref_options(sh.sess, ts.parts[][i], st))[j]) :
                    key === :axis ? (j <= 3 ? _STEP_AXES[j] : return true) :
                    key === :side ? ("front", "back")[j] :
                    key === :flip ? j == 2 : throw(ArgumentError("unknown step choice $key"))
            edit_part_step!(ts, i, Int(k), key, value)
        end
    end
end

# The move row sets the frame of motion (an index into `moveFrames`), the axis (0 x, 1 y,
# 2 z), and the step as text.
br_move_frame(index) = _with_shell(sh -> (sh.shown["_moveFrameName"] = _move_frame_choices(sh.sess)[Int(index)+1]))
# Return the frame of motion for the move row: the chosen frame if the design has it, or
# the chamber otherwise.
function _move_frame(sh)
    f = get(sh.shown, "_moveFrameName", :tcc)
    return f in _move_frame_choices(sh.sess) ? f : :tcc
end
br_move_axis(index) = _with_shell(sh -> _set!(sh, "moveAxis", Int(index)))
# (the placement triad's Shift snap uses the same step)
br_move_step(text) = _with_shell() do sh
    Controllers._parse_number(string(text), "the step"; positive = true)
    _set!(sh, "moveStep", String(strip(string(text))))
end
# Move the selected part by ± the step along the chosen axis (`sign` +1 or -1): one edit.
function br_nudge_part(sign)
    _with_shell() do sh
        ts = sh.sess.target
        idx = _selected_parts(sh)
        isempty(idx) && return
        Δ = Float64(sign) * Controllers._parse_number(sh.shown["moveStep"], "the step"; positive = true)
        frame = _move_frame(sh)
        axis = SWEEP_AXES[sh.shown["moveAxis"]+1]
        for i in idx
            nudge_part!(ts, i, Δ; frame, axis)
        end
        sh.sess.status[] = @sprintf("Moved %s by %+g mm along %s in %s", ts.parts[][idx[1]].name, Δ, axis,
                                    Controllers._frame_phrase(frame))
    end
end
# The placement triad of the part named `part`, for a consumer that draws the handles: the
# origin (mm), then the x, y, and z axes of the frame that the handles move in, 12 numbers.
# Empty when the part cannot take a triad (`triad_target`).
function br_triad_frame(part)
    sh = current_presenter()
    sh === nothing && return Float64[]
    at = triad_target(sh.sess, Symbol(String(part)); axes = _triad_axes(sh))
    at === nothing && return Float64[]
    F = at.frame
    return Float64[F.origin..., F.R[:, 1]..., F.R[:, 2]..., F.R[:, 3]...]
end
# Commit a triad drag on the part named `part`: one edit. `kind` is "move", "turn", or
# "plane", and `axis` is 1, 2, or 3 (`TRIAD_HANDLES`). `amount` is in mm for an arrow and in
# degrees for a ring. A square takes `amount` and `second`, in mm along its two axes.
# A drag sends numbers, and the entry box of a handle sends its text for the session to parse.
function br_triad_move(part, kind, axis, amount, second = 0)
    _with_shell() do sh
        handle, a = _triad_drag(kind, axis, amount, second)
        move_with_triad!(sh.sess, Symbol(String(part)), handle, a; axes = _triad_axes(sh))
    end
end
# The axes of the placement triad's handles, as an index into `TRIAD_AXES`.
br_triad_axes(index) = _with_shell(sh -> _set!(sh, "triadAxes", clamp(Int(index), 0, length(TRIAD_AXES) - 1)))
_triad_axes(sh) = TRIAD_AXES[sh.shown["triadAxes"]+1]
# The handle and the amount of a triad command.
function _triad_drag(kind, axis, amount, second)
    handle = (Symbol(String(kind)), Int(axis))
    handle in TRIAD_HANDLES || throw(ArgumentError("no triad handle $(handle[1]) $(handle[2])"))
    num(x, what) = x isa AbstractString ? _parse(x, what) : Float64(x)
    a = handle[1] === :plane ? (num(amount, "the move"), num(second, "the move")) :
        num(amount, handle[1] === :turn ? "the angle" : "the move")
    return handle, a
end
# Preview a triad drag without an edit, for a consumer that draws the preview. The
# arguments are the same as for `br_triad_move`. The reply has these entries.
# - `ok` and `text`, a description of the drag or the reason the design rejects it
# - `moved`, whether the amount is nonzero
# - `moves`, the rigid component moves from `triad_moves`
# - `aims`, the new aim points of beams that aim in a moved frame
# Each move has the component names and a `matrix` of 12 numbers, which are the rotation
# columns followed by the translation.
function br_triad_preview(part, kind, axis, amount, second = 0)
    sh = current_presenter()
    sh === nothing && return nothing
    reply(ok, text; moved = false, moves = Any[], aims = Any[]) =
        Dict{String,Any}("ok" => ok, "text" => text, "moved" => moved, "moves" => moves, "aims" => aims)
    ts = sh.sess.target
    name = Symbol(String(part))
    i = part_index(ts, name)
    i === nothing && return reply(false, "no part named $name")
    try
        handle, a = _triad_drag(kind, axis, amount, second)
        axes = _triad_axes(sh)
        text = triad_text(handle, a, Controllers._triad_axes_frame(ts.parts[][i], axes))
        all(iszero, a) && return reply(true, text)
        m = triad_moves(sh.sess, triad_parts(ts.parts[], i, handle, a; axes))
        moves = Any[Dict{String,Any}("components" => String[String(c) for c in mv.components],
                                     "matrix" => Float64[mv.map.R..., mv.map.origin...]) for mv in m.moves]
        return reply(true, text; moved = true, moves, aims = Any[collect(Float64, p) for p in m.aims])
    catch err
        err isa ArgumentError || rethrow()
        return reply(false, err.msg)
    end
end
# Set up a sweep of the selected part along the move row's axis, and show it.
function br_sweep_part()
    _with_shell() do sh
        idx = _selected_parts(sh)
        isempty(idx) && return
        p = sh.sess.target.parts[][idx[1]]
        set_sweep!(sh.sess.sweep; subject = p.name, mode = :translate,
                   frame = _move_frame(sh),
                   axis = SWEEP_AXES[sh.shown["moveAxis"]+1])
        select!(sh.sess.view, "task:sweep")
        request_tab("sweep")
    end
end
# Set the role in the analyses (an index into `roleLabels`) of every selected part as a
# single undoable edit, and keep the selection. A rejected role shows the parts' current
# role again, and the status line gives the reason.
function br_part_role(index)
    _with_shell() do sh
        idx = _selected_parts(sh)
        isempty(idx) && return
        ts = sh.sess.target
        role = PART_ROLES[Int(index)+1]
        old = ts.parts[]
        names = [old[i].name for i in idx]
        _set!(sh, "partIncludeError", "")
        # A CAD capsule's sphere may be fitted on a worker first, and the status line
        # reports the change after the role is set.
        done = function ()
            sh.sess.status[] = Controllers._role_change_text(ts, old, names, PART_ROLE_LABELS[role])
            _mark!(sh.dirty)
        end
        ok = length(idx) == 1 ? set_part_role!(ts, idx[1], role; done) :
             set_part_roles!(ts, idx, role) && (done(); true)
        if ok
            length(idx) == 1 && names[1] in ts.fitting[] && (sh.sess.status[] = "$(names[1]): fitting the capsule's sphere…")
        else
            sh.sess.status[] = user_error(ts.error[])
            delete!(sh.shown, "partRole")
        end
    end
end
# The selected piece's role (index into `pieceRoleLabels`); a refused role shows the
# current role of the piece again.
function br_piece_role(index)
    _with_shell() do sh
        name = selected_component(sh.sess)
        name === nothing && return
        role = PIECE_ROLES[Int(index)+1]
        old = sh.sess.target.parts[]
        if set_piece_role!(sh.sess.target, name, role)
            sh.sess.status[] = Controllers._role_change_text(sh.sess.target, old, [name], PIECE_ROLE_LABELS[role])
            _mark!(sh.dirty)
        else
            sh.sess.status[] = uppercasefirst(sh.sess.target.error[])
        end
        delete!(sh.shown, "pieceRole")
    end
end
# The foil the foil analyses take (index into `foilNames`).
function br_active_foil(index)
    _with_shell() do sh
        fs = foil_names(sh.sess.target)
        k = Int(index) + 1
        1 <= k <= length(fs) || return
        set_active_foil!(sh.sess.target, fs[k]) &&
            (sh.sess.status[] = "Foil analyses use $(fs[k])")
        delete!(sh.shown, "activeFoil")
    end
end
# The cavity whose wall temperature the Drive panel shows (index into `cavityNames`).
function br_drive_cavity(index)
    _with_shell() do sh
        res = sh.sess.drive.result[]
        k = Int(index) + 1
        (res === nothing || !(1 <= k <= length(res.cavities))) && return
        set_drive_cavity!(sh.sess, res.cavities[k].name)
        delete!(sh.shown, "cavityIndex")
    end
end
function br_part_coords(index)
    _with_shell() do sh
        for i in _selected_parts(sh)
            set_part_coords!(sh.sess.target, i, PART_COORDINATES[Int(index)+1])
        end
    end
end
# The Frames folder's page and the transform dialog: the ports a port frame is made from
# (once per beam table) and the transform of the current frames.
function _refresh_frames!(sh)
    bs = sh.sess.beams.beams[]
    if get(sh.shown, "_portBeams", nothing) !== bs
        sh.shown["_portBeams"] = bs
        _set!(sh, "portChoices", [@sprintf("%s, θ %.4g° φ %.4g°", q.name, q.theta, q.phi)
                                  for q in port_choices(sh.sess.beams)])
    end
    _set!(sh, "frameCount", length(user_frames(sh.sess.target)))
    haskey(sh.shown, "_tf") && _refresh_transform!(sh)
    return
end
# Frames: a user frame in the selected frame (TCC with none), a port frame of a port of
# the beam table (index into `portChoices`), a frame's axes drawn or not.
function br_add_frame()
    _with_shell() do sh
        sess = sh.sess
        frame = _selected_frame(sess)
        add_frame!(sess.target; frame) || return
        p = sess.target.parts[][end]
        "frames" in sess.view.expanded[] || toggle_expanded!(sess.view, "frames")
        select!(sess.view, part_node_id(p))
        sess.status[] = "Added frame $(p.name) " * (frame === :tcc ? "at TCC" : "in " * Controllers._frame_phrase(frame)) *
                        "; position it in Properties"
    end
end
function br_add_port_frame(index)
    _with_shell() do sh
        ports = port_choices(sh.sess.beams)
        k = Int(index) + 1
        1 <= k <= length(ports) && _add_port_frame!(sh, ports[k])
    end
end
# A port frame on the port called `name` (`find_port`): a diagnostic port, a quad, or a
# beam port of the session's facility.
br_add_named_port_frame(name) = _with_shell(sh -> _add_port_frame!(sh, find_port(sh.sess.beams, String(name))))
function _add_port_frame!(sh, q)
    sess = sh.sess
    add_port_frame!(sess.target, q.name, q.theta, q.phi) || return
    p = sess.target.parts[][end]
    "frames" in sess.view.expanded[] || toggle_expanded!(sess.view, "frames")
    select!(sess.view, part_node_id(p))
    sess.status[] = "Added port frame $(p.name): z toward port $(q.name) ($(_port_status_text(q))), origin at TCC"
end
_port_angles_text(q) = @sprintf("θ %g°, φ %g°", q.theta, q.phi)
# The angles of port `q`, after its label when users know the port by another name, such
# as "TANDM 90-124; θ 90°, φ 123.75°" for P90-123.
_port_status_text(q) = hasproperty(q, :alias) && !isempty(q.alias) ? q.label * "; " * _port_angles_text(q) : _port_angles_text(q)
# Draw the frame axes for node `id`, a user frame, or for the selection when `id` is "".
function br_set_triad(id, on)
    _with_shell() do sh
        kind, key = selection_kind(isempty(String(id)) ? sh.sess.view.selection[] : String(id))
        kind === :frame && set_triad!(sh.sess.view, Symbol(key), Bool(on))
    end
end
# The coordinate transform dialog: its state in `shown["_tf"]`, the result in `tf*`.
function _tf_state(sh)
    get!(sh.shown, "_tf") do
        Dict{String,Any}("from" => :tcc, "to" => :tcc, "input" => :cartesian, "output" => :cartesian,
                         "direction" => false, "c" => [0.0, 0.0, 0.0])
    end
end
function _refresh_transform!(sh)
    sess, st = sh.sess, _tf_state(sh)
    choices = _move_frame_choices(sess)
    for k in ("from", "to")
        st[k] in choices || (st[k] = :tcc)
    end
    _set!(sh, "tfFrames", [_frame_label(f) for f in choices])
    _set!(sh, "tfFrom", findfirst(==(st["from"]), choices) - 1)
    _set!(sh, "tfTo", findfirst(==(st["to"]), choices) - 1)
    _set!(sh, "tfInput", findfirst(==(st["input"]), PART_COORDINATES) - 1)
    _set!(sh, "tfOutput", findfirst(==(st["output"]), PART_COORDINATES) - 1)
    _set!(sh, "tfDirection", st["direction"])
    _set!(sh, "tfIn", [_num(x) for x in st["c"]])
    try
        out = transform_coordinates(sess.target, st["from"], st["to"], st["c"]; input = st["input"],
                                    output = st["output"], direction = st["direction"])
        _set!(sh, "tfOut", [@sprintf("%.6g", x) for x in out])
        _set!(sh, "tfError", "")
    catch err
        err isa ArgumentError || rethrow()
        _set!(sh, "tfOut", ["–", "–", "–"])
        _set_error!(sh, "tfError", Controllers._errmsg(err))
    end
    return
end
# Set a field of the transform: "from", "to" (indices into `tfFrames`), "input",
# "output" (indices into the coordinate systems), "direction" (Bool), "c1"–"c3" (text).
function br_tf_set(field, value)
    _with_shell() do sh
        st, f = _tf_state(sh), String(field)
        if f in ("from", "to")
            st[f] = _move_frame_choices(sh.sess)[Int(value)+1]
        elseif f in ("input", "output")
            st[f] = PART_COORDINATES[Int(value)+1]
        elseif f == "direction"
            st[f] = Bool(value)
        else
            k = parse(Int, f[2:end])
            x = tryparse(Float64, strip(string(value)))
            x === nothing ? _set_error!(sh, "tfError", "the coordinate must be a number") : (st["c"][k] = x)
        end
        _refresh_transform!(sh)
    end
end
# Open the transform from the selected frame (TCC with none) to TCC.
function br_tf_open()
    _with_shell() do sh
        st = _tf_state(sh)
        st["from"] = _selected_frame(sh.sess)
        _refresh_transform!(sh)
    end
end
# Open the transform dialog from the selected frame.
br_open_transform() = request_popup("transform")
br_open_cad_prep() = request_popup("cadprep")
# A user frame made from the transform (`add_frame_from_transform!`), selected.
function br_tf_create()
    _with_shell() do sh
        sess, st = sh.sess, _tf_state(sh)
        add_frame_from_transform!(sess.target, st["from"], st["to"], st["c"]; input = st["input"],
                                  direction = st["direction"]) || (_set_error!(sh, "tfError", sess.target.error[]); return)
        p = sess.target.parts[][end]
        "frames" in sess.view.expanded[] || toggle_expanded!(sess.view, "frames")
        select!(sess.view, part_node_id(p))
        sess.status[] = "Added frame $(p.name) in " * Controllers._frame_phrase(st["to"])
        _refresh_transform!(sh)
    end
end
# Remove all selected parts, assemblies, frames, and windows as a single undoable edit
# (`remove_nodes!`).
function br_remove_selected()
    _with_shell() do sh
        sess = sh.sess
        r = Controllers.remove_nodes!(sess)
        if isempty(r.removed)
            sess.status[] = r.ok ? "Nothing to remove. Select parts, assemblies, frames, or windows (pieces can be hidden)." :
                            "Not removed: " * sess.target.error[]
            return
        end
        n = length(r.removed)
        what = n <= 4 ? join(r.removed, ", ") : "$n items"
        kept = isempty(r.replaced) ? "" :
               "; " * join(String.(r.replaced), ", ") * (length(r.replaced) == 1 ? " remains in place" : " remain in place")
        sess.status[] = "Removed " * what * kept * (r.ok ? "" : "; " * sess.target.error[])
    end
end
# Beams
# Load a preset. Loading one over imported beams replaces them as a single undoable edit,
# and the status line reports the replacement.
function br_load_preset(name)
    _with_shell() do sh
        sess, p = sh.sess, _sym(name)
        n, imported = length(sess.beams.beams[]), sess.beams.preset[] === :custom
        load_preset!(sess, p)
        label = get(PRESET_LABELS, p, String(p))
        sess.status[] = imported && n > 0 ? "Replaced $n imported beams with $label (undo to restore)." :
                        "Loaded $label"
    end
end
br_set_grouping(by) = _with_shell(sh -> set_grouping!(sh.sess.beams, _sym(by)))

# These labels identify the edited beam field in status lines.
const _EDIT_LABELS = Dict(:z => "aim z", :r => "aim r", :phi => "tangential offset", :defocus => "defocus",
                          :power => "power", :aim_x => "aim point x", :aim_y => "aim point y",
                          :aim_z => "aim point z")

# Return the status line for an edit that set `field` of the units `uv` (`unit_values`,
# read before the edit) to `text`. `place` is the units' group, such as " in group
# outer44", or "". For several units, the line contains their number and, when their
# values differed, the previous range.
function _beam_edit_status(field::Symbol, text, uv, place::AbstractString)
    v = tryparse(Float64, strip(string(text)))
    v === nothing && return ""
    unit = field === :power ? (uv.unit === :quad ? " TW per quad" : " TW per beam") : " mm"
    new = _beam_text(field, v) * unit
    n = length(uv.names)
    n == 1 && return "Set $(_EDIT_LABELS[field]) of $(uv.names[1]) to $new"
    s = "Set $(_EDIT_LABELS[field]) of $n $(uv.unit)s$place to $new"
    vals = getfield(uv, field)
    isempty(_spread_tip(field, vals, uv.unit)) && return s
    lo, hi = extrema(vals)
    return s * " (previously $(_beam_text(field, lo)) to $(_beam_text(field, hi))$unit)"
end

function br_edit_beam(row, field, text)
    _with_shell() do sh
        k, f = round(Int, row), _sym(field)
        bt = sh.sess.beams
        rows = beam_rows(bt)
        uv = 1 <= k <= length(rows) ? Controllers.unit_values(bt, rows[k].members; mirror = rows[k].mirrored) : nothing
        before = bt.beams[]
        # A rejected edit leaves the beams unchanged, so re-send the row for the field
        # to show the unchanged value again.
        edit_beams!(bt, k, f, string(text)) || return _resend_row!(sh, :beamModel, k)
        (uv === nothing || bt.beams[] === before) && return
        place = bt.by[] === :group ? " in group " * rows[k].key : ""
        sh.sess.status[] = _beam_edit_status(f, text, uv, place)
    end
end
br_set_beam_on(row, on) = _with_shell(sh -> set_enabled!(sh.sess.beams, round(Int, row), Bool(on)))
# Edit all selected beams together: a group, quad, beam, or Ctrl-selected set.
function br_edit_node(field, text)
    _with_shell() do sh
        sess = sh.sess
        bt = sess.beams
        idx = selected_beams(sess)
        isempty(idx) && return
        f = _sym(field)
        uv = Controllers.unit_values(bt, idx; mirror = beam_set_values(bt, idx).mirrored)
        before = bt.beams[]
        edit_beam_set!(bt, idx, f, string(text)) ||
            return delete!(sh.shown, "bn_" * String(field))       # re-send the kept value
        bt.beams[] === before && return
        ids = selected_ids(sess.view)
        kind, key = selection_kind(sess.view.selection[])
        place = length(ids) == 1 && kind === :group ? " in group " * key : ""
        sess.status[] = _beam_edit_status(f, text, uv, place)
    end
end

# Draw the 3ω light of the beams under the nodes that a tree command on `id` acts on, and
# hide it for every other beam, as a single undoable edit. On the "beams" node, the
# command draws every beam. Drawing never changes a calculation.
function br_show_only_beams(id)
    _with_shell() do sh
        sess = sh.sess
        idx = _command_beams(sh, id)
        isempty(idx) && return
        bs = sess.beams.beams[]
        Controllers.show_only_beams!(sess.view, [b.name for b in bs], [bs[i].name for i in idx])
        n, m = length(idx), length(bs) - length(idx)
        sess.status[] = m == 0 ? "Drawing all $n beams" :
                        "Drawing $(Controllers.counted(n, "beam")) and hiding the other $m; the calculations are unchanged"
    end
end
function br_set_cluster(name)
    _with_shell() do sh
        sess = sh.sess
        idx = selected_beams(sess)
        isempty(idx) && return
        if set_cluster!(sess.beams, idx, string(name))
            g = strip(string(name))
            "group:" * g in sess.view.expanded[] || toggle_expanded!(sess.view, "group:" * g)
            select!(sess.view, "group:" * g)
            sess.status[] = "Moved $(Controllers.counted(length(idx), "beam")) to group $g"
        end
    end
end
function br_rename_cluster(new)
    _with_shell() do sh
        kind, key = selection_kind(sh.sess.view.selection[])
        kind === :group && rename_cluster!(sh.sess.beams, key, string(new)) &&
            select!(sh.sess.view, "group:" * strip(string(new)))
    end
end
_aim_choices(sess) = _move_frame_choices(sess)
# Hold the selected beams' aims in a frame, where they are (index into `aimChoices`).
function br_aim_frame(index)
    _with_shell() do sh
        idx = selected_beams(sh.sess)
        isempty(idx) && return
        f = _aim_choices(sh.sess)[Int(index)+1]
        set_aim_frame!(sh.sess, idx, f)
        sh.sess.status[] = f === :tcc ? "The beams aim in the chamber frame" :
                           "The beams aim in " * Controllers._frame_phrase(f) * " and move with it"
    end
end
# Aim the selected beams at their frame's point (a part's centroid, a template frame's origin).
function br_aim_at_frame()
    _with_shell() do sh
        idx = selected_beams(sh.sess)
        isempty(idx) && return
        fs = unique(sh.sess.beams.aim_frame[][idx])
        length(fs) == 1 || throw(ArgumentError("the beams aim in different frames: choose one first"))
        set_aim_frame!(sh.sess, idx, fs[1]; keep = false)
        sh.sess.status[] = "The beams aim at the center of " *
                           (fs[1] === :tcc ? "the chamber (TCC)" : _frame_column_label(fs[1]))
    end
end
function br_set_facility(f)
    _with_shell() do sh
        s = sh.sess
        f = _sym(f)
        f === s.beams.facility[] && return
        set_facility!(s.beams, f; target = s.target)
        s.status[] = "Facility: " * FACILITY_LABELS[f] * "; " *
                     (isempty(s.beams.beams[]) ? "no built-in beams: import a beam table (File)" : beams_summary(s.beams))
    end
end
# The beams under the nodes a tree command on `id` acts on ("": the selected beams).
function _command_beams(sh, id)
    isempty(String(id)) && return selected_beams(sh.sess)
    return sort!(unique!(reduce(vcat, (node_beams(sh.sess.beams, n) for n in _acted_nodes(sh, id)); init = Int[])))
end
# The selection after quads were split (`split`) or merged: the quad node in place
# of its beam's (or its beams'); other nodes as they were.
function _reselect_quads!(sh, ids, quads, split::Bool)
    sess = sh.sess
    bt = sess.beams
    group(q) = (i = findfirst(b -> b.quad == q, bt.beams[]); i === nothing ? "" : String(bt.cluster[][i]))
    out = String[]
    for id in ids
        kind, key = selection_kind(id)
        q = kind === :beam && split && key in quads ? key :
            kind === :quad && !split && first(split_at(key)) in quads ? first(split_at(key)) : nothing
        new = q === nothing ? id : split ? "quad:" * q * "@" * group(q) : "beam:" * q
        (new in out || isempty(node_beams(bt, new))) || push!(out, new)
    end
    isempty(out) && return select!(sess.view, "beams")
    select!(sess.view, out[1])
    foreach(x -> select_add!(sess.view, x), out[2:end])
    return
end
split_at(key) = split(key, '@'; limit = 2)
# Split the NIF quads listed as one beam under the nodes acted on into their four beams,
# or merge the quads listed as four beams, in a single edit. With `id` set to "", the
# command acts on the selected beams.
function br_split_quads(id)
    _with_shell() do sh
        sess = sh.sess
        bt = sess.beams
        idx = _command_beams(sh, id)
        quads = String[bt.beams[][i].quad for i in Controllers.quads_to_split(bt, idx)]
        ids = selected_ids(sess.view)
        n = Controllers.split_quads!(bt, idx)
        n == 0 && (sess.status[] = uppercasefirst(bt.error[]); return)
        _reselect_quads!(sh, ids, quads, true)
        sess.status[] = (n == 1 ? "Split $(quads[1]) into four beams" : "Split $n quads into individual beams") *
                        " (pointing and power remain per quad). Compute the drive again."
    end
end
function br_merge_quads(id)
    _with_shell() do sh
        sess = sh.sess
        bt = sess.beams
        idx = _command_beams(sh, id)
        quads = Controllers.quads_to_merge(bt, idx)
        ids = selected_ids(sess.view)
        n = Controllers.merge_quads!(bt, idx)
        n == 0 && (sess.status[] = uppercasefirst(bt.error[]); return)
        _reselect_quads!(sh, ids, quads, false)
        sess.status[] = (n == 1 ? "Merged $(quads[1]) into one beam." : "Merged $n quads into one beam each.") *
                        " Compute the drive again."
    end
end
# Session files and undo
br_undo() = _with_shell(sh -> undo!(sh.sess) || (sh.sess.status[] = "Nothing to undo"))
br_redo() = _with_shell(sh -> redo!(sh.sess) || (sh.sess.status[] = "Nothing to redo"))
function br_open_session(url)
    _with_shell() do sh
        path = _url_to_path(String(url))
        load_session!(sh.sess, path)
        sh.session_path = path
        select!(sh.sess.view, "target")
    end
end
# An empty url saves to the current session file; `refs` saves the CAD files by path only.
function br_save_session(url, refs)
    _with_shell() do sh
        path = isempty(String(url)) ? sh.session_path : _url_to_path(String(url))
        isempty(path) && throw(ArgumentError("choose a destination file for the session"))
        save_session(path, sh.sess; embed = !Bool(refs) && !endswith(path, ".toml"))
        sh.session_path = path
    end
end
# For CAD copies saved with a session, read the changed sources or keep the copies. The
# prompt is answered either way, and a file the target rejects stays a saved copy.
br_reload_cad_sources() = _with_shell(sh -> (reload_cad_sources!(sh.sess); sh.sess.cad_changed[] = String[]))
br_keep_cad_copies() = _with_shell(sh -> (sh.sess.cad_changed[] = String[]))
# The selected part's CAD file read from `newfile` (every part reading that file moves).
function _relink_part(sh, newfile)
    i = part_index(sh.sess.target, Symbol(selection_kind(sh.sess.view.selection[])[2]))
    i === nothing && return
    file = sh.sess.target.parts[][i].file
    relink_cad!(sh.sess, file, newfile) &&
        (sh.sess.status[] = "Loaded the parts that use $(basename(cad_source(sh.sess, file))) from $newfile")
end
br_relink_part(url) = _with_shell(sh -> _relink_part(sh, _url_to_path(String(url))))
function br_part_from_source()
    _with_shell() do sh
        i = part_index(sh.sess.target, Symbol(selection_kind(sh.sess.view.selection[])[2]))
        i === nothing || _relink_part(sh, cad_source(sh.sess, sh.sess.target.parts[][i].file))
    end
end
br_import_beams(url) = _with_shell(sh -> (import_beams!(sh.sess.beams, _url_to_path(String(url)));
                                          sh.sess.status[] = "Imported " * basename(sh.sess.beams.path[])))
br_export_beams(url) = _with_shell(sh -> (export_beams(sh.sess.beams, _url_to_path(String(url)));
                                          sh.sess.status[] = "Exported " * basename(sh.sess.beams.path[])))
function _visrad_io(f, url, verb)
    _with_shell() do sh
        path = _url_to_path(String(url))
        f(sh.sess.beams, path)
        sh.sess.status[] = verb * " " * basename(path)
    end
end
br_import_sst(url) = _visrad_io(import_visrad_sst!, url, "Applied VisRad pointing from")
br_import_summary(url) = _visrad_io(import_visrad_summary!, url, "Applied the VisRad beam summary from")
br_export_sst(url) = _visrad_io(export_visrad_sst, url, "Wrote VisRad pointing to")
br_export_summary(url) = _visrad_io(export_visrad_summary, url, "Wrote the VisRad beam summary to")
# Start an analysis (a `TASKS` id: the model tree's Run, the Compute commands); the sweep
# shows its panel.
br_run_task(id) = _with_shell(sh -> (k = _sym(id); run_task!(sh.sess, k); k === :sweep && request_tab("sweep")))
# Drive
br_build() = br_run_task("drive")
# Compute an x-ray image along the 3D view direction, with the same framing as the view.
function br_xray_image()
    _with_shell() do sh
        c = _camera(sh)
        f, u = _camera_frame(c)
        width = 2 * norm(Briareus.Vec3(c.lookat...) - Briareus.Vec3(c.eye...)) * tand(c.fov / 2)
        current = Controllers._drive_current(sh.sess)
        xray_image!(sh.sess; direction = Tuple(f), up = Tuple(u), center = Tuple(c.lookat), width)
        current || (sh.sess.status[] = "Computing the drive for the x-ray image…")
        current && sh.sess.drive.image[] !== nothing && (sh.sess.status[] = "X-ray image from the current view")
    end
end
br_cavity(on) = _with_shell(sh -> set_cavity!(sh.sess.drive, Bool(on)))
function br_cavity_point(text)
    _with_shell() do sh
        xs = split(strip(string(text)), r"[,\s]+")
        length(xs) == 3 || throw(ArgumentError("give the cavity point as x, y, z (mm)"))
        set_cavity!(sh.sess.drive, sh.sess.drive.cavity[];
                    point = [Controllers._parse_number(x, "a coordinate") for x in xs])
        delete!(sh.shown, "cavityPoint")
    end
end
# The selected parts as thin films (left out of the drive's cavity) or not.
function br_part_film(on)
    _with_shell() do sh
        dr = sh.sess.drive
        f = copy(dr.films[])
        names = [sh.sess.target.parts[][i].name for i in _selected_parts(sh)]
        changed = filter(n -> (n in f) != Bool(on), names)
        isempty(changed) && return
        current = Controllers._drive_current(sh.sess)
        Bool(on) ? union!(f, changed) : setdiff!(f, changed)
        set_cavity!(dr, dr.cavity[]; films = f)
        sh.sess.status[] = _part_edit_text(sh.sess, changed, _PART_FLAG_TEXT[:film][Bool(on) ? 1 : 2], current)
    end
end
# Include the selected parts in a group of calculations, or exclude them from it. `which`
# is "drive" for the laser deposition and the x-ray drive, or "checks" for the clearance
# and TaLIS checks.
function br_part_include(which, on)
    _with_shell() do sh
        ts = sh.sess.target
        names = [ts.parts[][i].name for i in _selected_parts(sh) if !Controllers._no_geometry(ts.parts[][i])]
        isempty(names) && return
        if set_part_included!(sh.sess, names, _sym(which), Bool(on))
            _set!(sh, "partIncludeError", "")
        else
            # The page shows a rejected change beside the check boxes, not at its bottom.
            _set!(sh, "partIncludeError", user_error(ts.error[]))
            sh.shown["_includeErrorAt"] = copy(selected_ids(sh.sess.view))
            ts.error[] = ""
        end
    end
end
br_beam_model(model) = _with_shell(sh -> set_beam_model!(sh.sess.drive, _sym(model)))
# The 1ω (`h` = 1) or 2ω (2) power as a fraction of the 3ω power, as text; empty when off.
function br_unconverted_ratio(h, text)
    _with_shell() do sh
        dr = sh.sess.drive
        x = isempty(strip(string(text))) ? 0.0 :
            Controllers._parse_number(string(text), "the power ratio"; nonnegative = true)
        r = collect(dr.unconverted_ratio[])
        r[round(Int, h)] = x
        set_unconverted_ratio!(dr, r...)
    end
end
# The 1ω (`h` = 1) or 2ω (2) power per beam of the prepulse in TW, empty when off, or its
# start (3) or stop (4) time in ns, as text.
function br_prepulse(h, text)
    _with_shell() do sh
        tm = sh.sess.time
        k = round(Int, h)
        s = strip(string(text))
        p = collect(tm.prepulse[])
        p[k] = k <= 2 && isempty(s) ? 0.0 :
               Controllers._parse_number(String(s), k <= 2 ? "the prepulse power" : "the prepulse time";
                                         nonnegative = k <= 2)
        set_prepulse!(tm, p[1], p[2]; start = p[3], stop = p[4])
    end
end
br_irr_threshold(text) = _with_shell(sh -> set_irradiance_threshold!(sh.sess.time,
                                                                     Controllers._parse_number(string(text), "the threshold";
                                                                                               positive = true)))
br_set_spot_radius(text) = _with_shell(sh -> (sh.sess.drive.spot_radius[] =
                                                  Controllers._parse_number(string(text), "the spot radius"; positive = true)))
function br_import_visrad_workspace(url)
    _with_shell() do sh
        # The workspace is read and meshed on a worker (seconds for CAD), and the design
        # changes when it is ready. The imported design replaces the saved session's design,
        # so it has no session file until it is saved, and Save session prompts for one.
        import_visrad_workspace!(sh.sess, _url_to_path(String(url));
                                 done = () -> (sh.session_path = ""; select!(sh.sess.view, "target");
                                               view_command!(sh.view, :fit_target)))
    end
end
br_export_visrad_workspace(url) = _with_shell(sh -> export_visrad_workspace(sh.sess, _url_to_path(String(url))))
br_export_results(url) = _with_shell(sh -> export_results(sh.sess, _url_to_path(String(url))))
br_export_stl(url) = _with_shell(sh -> export_target_stl(sh.sess, _url_to_path(String(url))))
br_export_script(url) = _with_shell(sh -> write_session_script(_url_to_path(String(url)), sh.sess))
# Retune errors appear in the retune dialog, which started the run.
function br_retune(table, out, by, cap, stay, on, target, level, load)
    _with_shell() do sh
        try
            # Find the quantity that the retune keeps constant (`auto` takes the first that
            # the design offers) and parse the level in its units: a capsule Tᵣ, or TW/mm²
            # otherwise.
            qs = Controllers._retune_quantities(sh.sess)
            which = _sym(on)
            k = which === :auto ? (isempty(qs) ? nothing : 1) : findfirst(q -> q.on === which, qs)
            lv = k === nothing ? nothing : Controllers._retune_level(qs[k].kind, String(level))
            # Read the reference table's cone and quad columns in the loaded pulses' unit.
            retune_to_reference!(sh.sess, _url_to_path(String(table)), _url_to_path(String(out));
                                 by = _sym(by), unit = Controllers._pulse_unit(sh.sess),
                                 cap = Controllers._parse_number(cap, "the power limit"; positive = true),
                                 stay = Controllers._parse_number(stay, "the weight on the reference powers";
                                                                  nonnegative = true),
                                 target = _sym(target), level = _sym(target) === :uniform ? lv : nothing, on = which,
                                 load = Bool(load))
        catch err
            sh.sess.drive.retune_status[] = "Retune failed: " * Controllers._errmsg(err)
        end
    end
end
# Time panel
# A click on a beam-table header sorts the display of the rows by that column.
br_sort_beams(key) = _with_shell(sh -> sort_beam_rows!(sh.sess.view, _sym(key)), _DIRTY_OBSERVED)
br_time_pulses(url) = _with_shell(sh -> load_pulses!(sh.sess, _url_to_path(String(url))))
# Read a pulse table's cone or quad columns as powers per "quad" or per "beam".
br_time_unit(unit) = _with_shell(sh -> set_pulse_unit!(sh.sess, _sym(unit)))
# Fire the beams with a published pulse shape, given as a `PULSE_SHAPES` key. The default
# is the N221204 shape.
br_time_shape(key = "n221204") = _with_shell(sh -> use_pulse_shape!(sh.sess, _sym(key)))
# Set the 3D view content. "history" shows the drive history at the step shown last, or at
# its last step, and "beams" shows the drive at the beam powers.
function br_time_mode(mode)
    _with_shell(_DIRTY_OBSERVED) do sh
        sess = sh.sess
        if String(mode) == "history"
            h = sess.time.history[]
            h === nothing && return
            set_time_step!(sess, clamp(get(sh.shown, "_lastStep", length(h.time)), 1, length(h.time)))
        else
            set_time_cursor!(sess, NaN)
        end
    end
end
br_time_run() = _with_shell(sh -> start_history!(sh.sess))
br_time_model(key, value) = _with_shell(sh -> Controllers._set_time_models!(sh.sess.time, Dict(String(key) => value)))
br_time_checks() = _with_shell(sh -> start_irradiance!(sh.sess))
br_time_cancel() = _with_shell(sh -> cancel_history!(sh.sess))
br_time_step(k) = _with_shell(sh -> set_time_step!(sh.sess, round(Int, k)), _DIRTY_OBSERVED)
# Show the history step nearest the time `text` (ns), as the time bar's entry field sets it.
br_time_at(text) = _with_shell(sh -> set_time_cursor!(sh.sess, _parse(text, "the time")), _DIRTY_OBSERVED)
br_time_diagnostic(id, on) = _with_shell(sh -> set_diagnostic!(sh.sess, String(id), Bool(on)))
# Record an instrument of the Diagnostics tab's list (its default configuration), or stop.
br_diag_record(instrument, on) = _with_shell(sh -> Controllers.set_instrument!(sh.sess, String(instrument), Bool(on)))
# Record definition `new` in place of the recorded `id`: a chip's configuration.
br_diag_config(id, new) = _with_shell(sh -> Controllers.set_configuration!(sh.sess, String(id), String(new)))
# The category the Diagnostics tab shows (a diagnostic kind: "xray_power", …).
br_diag_category(kind) = _with_shell(sh -> _set!(sh, "diagCategory", String(kind)))
br_diag_use_path(id) = _with_shell(sh -> use_path_diagnostic!(sh.sess, String(id)))
br_diag_reload() = _with_shell(sh -> refresh_diagnostics!(sh.sess))
br_diag_add_folder(url) = _with_shell(sh -> add_diagnostic_folder!(sh.sess, _url_to_path(String(url))))
br_diag_remove_folder(path) = _with_shell(sh -> remove_diagnostic_folder!(sh.sess, String(path)))
# Optimize
br_opt_set_by(by) = _with_shell(sh -> (by = _sym(by); by in BEAM_GROUPINGS &&
                                                      Controllers._assign!(sh.sess.optimize.by, by)))
br_opt_free(field, on) = _with_shell(sh -> set_free!(sh.sess.optimize, _sym(field), Bool(on)))
br_opt_edit(key, text) = _with_shell(sh -> edit_optimize!(sh.sess.optimize, _sym(key), string(text)))
br_opt_objective(k) = _with_shell(sh -> set_objective!(sh.sess.optimize, _sym(k)))
br_opt_hold(on) = _with_shell(sh -> (sh.sess.optimize.hold_drive[] = Bool(on)))
br_opt_keepout(on) = _with_shell(sh -> (sh.sess.optimize.keepout[] = Bool(on)))
br_opt_capsule(on) = _with_shell(sh -> (sh.sess.optimize.capsule_keepout[] = Bool(on)))
br_opt_start() = br_run_task("optimize")
br_opt_cancel() = _with_shell(sh -> cancel_optimize!(sh.sess))
br_opt_accept() = _with_shell(sh -> accept_optimum!(sh.sess))
# Clearance
br_rv_role(name, role) = _with_shell(sh -> set_role!(sh.sess.review, _sym(name), _sym(role)))
br_rv_edit(key, text) = _with_shell(sh -> edit_review!(sh.sess.review, _sym(key), string(text)))
br_roe_start() = _with_shell(sh -> start_roe!(sh.sess))
br_roe_pick(name) = _with_shell(sh -> pick_outage!(sh.sess, String(name)))
br_roe_clear() = _with_shell(sh -> clear_outage!(sh.sess))
br_cm_show(on) = _with_shell(sh -> show_corridor!(sh.sess, Bool(on)))
function br_cm_radius(text)
    _with_shell() do sh
        r = tryparse(Float64, strip(string(text)))
        r === nothing || r <= 0 || !isfinite(r) ? (sh.sess.status[] = "The keep-out map radius must be a positive length in mm") :
                                                  set_corridor_radius!(sh.sess, r)
    end
end
br_cm_surface(s) = _with_shell(sh -> set_corridor_surface!(sh.sess, _sym(s)))
# Whether the parts of the target shadow the keep-outs of the map.
function br_cm_shadows(on)
    _with_shell() do sh
        Controllers._assign!(sh.sess.corridor.shadows, Bool(on))
        sh.sess.corridor.shown[] && show_corridor!(sh.sess, true)
    end
end
br_cm_edit(key, text) = _with_shell(sh -> edit_corridor!(sh.sess, _sym(key), string(text)))
# Write the plot `name` (`PLOT_FORMATS`) to a file. Every view of a plot exports through
# this command. `key` is the chart of the time chart ("" for the chart shown) or the imager
# of a diagnostic image, and `frame` is the image's frame.
function br_export_plot(name, url, key = "", frame = 0)
    _with_shell() do sh
        plot, k = Symbol(String(name)), String(key)
        kwargs = plot === :time_chart && !isempty(k) ? (; chart = Symbol(k)) :
                 plot === :diagnostic_image ? (; id = k, frame = Int(frame)) : (;)
        export_plot(sh.sess, plot, _url_to_path(String(url)); kwargs...)
    end
end
br_rv_wings(on) = _with_shell(sh -> (sh.sess.review.wings[] = Bool(on)))
br_rv_quality(q) = _with_shell(sh -> (q = _sym(q); haskey(REVIEW_QUALITY, q) &&
                                                   Controllers._assign!(sh.sess.review.quality, q)))
br_rv_start() = br_run_task("clearance")
br_rv_cancel() = _with_shell(sh -> cancel_clearance!(sh.sess))
# The exports of the check reports also report the written file in the status line.
br_rv_export(url) = _with_shell() do sh
    path = export_clearance(sh.sess.review, _url_to_path(String(url)))
    sh.sess.status[] = "Wrote the clearance report to " * basename(path)
end
# Sweep
br_sw_subject(i) = _with_shell(sh -> set_sweep!(sh.sess.sweep; subject = sweep_subjects(sh.sess)[Int(i)+1]))
br_sw_frame(i) = _with_shell(sh -> set_sweep!(sh.sess.sweep; frame = _move_frame_choices(sh.sess)[Int(i)+1]))
br_sw_axis(i) = _with_shell(sh -> set_sweep!(sh.sess.sweep; axis = SWEEP_AXES[Int(i)+1]))
br_sw_mode(i) = _with_shell(sh -> set_sweep!(sh.sess.sweep; mode = SWEEP_MODES[Int(i)+1]))
# A `:step` sweep of placement step `k` of the subject part (its first number), or of
# the chosen step's `j`-th number (indices from 0).
function _sweep_step_number!(sess, part::Symbol, k::Integer, j::Integer = 0)
    i = part_index(sess.target, part)
    i === nothing && return (sess.sweep.error[] = "choose a part with placement steps"; false)
    steps = sess.target.parts[][i].steps
    1 <= k <= length(steps) || return false
    nums = step_numbers(steps[k])
    isempty(nums) && return (sess.sweep.error[] = "placement step $k has no parameter to sweep"; false)
    return set_sweep_step!(sess, part, k, nums[clamp(j + 1, 1, length(nums))][1])
end
br_sw_step(i) = _with_shell(sh -> _sweep_step_number!(sh.sess, sweep_subject(sh.sess), Int(i) + 1))
br_sw_number(j) = _with_shell(sh -> _sweep_step_number!(sh.sess, sweep_subject(sh.sess),
                                                        sh.sess.sweep.step_index[], Int(j)))
# Set up a sweep of the shown part's placement step `k` and show it.
function br_step_sweep(k)
    _with_shell() do sh
        idx = _selected_parts(sh)
        isempty(idx) && return
        _sweep_step_number!(sh.sess, sh.sess.target.parts[][idx[1]].name, Int(k)) || return
        select!(sh.sess.view, "task:sweep")
        request_tab("sweep")
    end
end
br_sw_edit(key, text) = _with_shell(sh -> edit_sweep!(sh.sess.sweep, _sym(key), string(text)))
br_sw_check(key, on) = _with_shell(sh -> set_sweep!(sh.sess.sweep; (_sym(key) => Bool(on),)...))
br_sw_object(i) = _with_shell(sh -> set_sweep!(sh.sess.sweep;
                                              los_object = [:none; surface_names(sh.sess.target.target[])][Int(i)+1]))
br_sw_quality(q) = _with_shell(sh -> set_sweep!(sh.sess.sweep; quality = _sym(q)))
br_sw_start() = br_run_task("sweep")
br_sw_cancel() = _with_shell(sh -> cancel_sweep!(sh.sess))
br_sw_select(k) = _with_shell(sh -> select_sweep_step!(sh.sess.sweep, round(Int, k)))
br_sw_apply(k) = _with_shell(sh -> apply_sweep_step!(sh.sess, round(Int, k)))
# TaLIS
br_tl_role(name, role) = _with_shell(sh -> set_talis_role!(sh.sess.talis, _sym(name), _sym(role)))
br_tl_edit(key, text) = _with_shell(sh -> edit_talis!(sh.sess.talis, _sym(key), string(text)))
br_tl_pivot(p) = _with_shell(sh -> set_talis_pivot!(sh.sess.talis, _sym(p)))
br_tl_omega1(on) = _with_shell(sh -> Controllers._assign!(sh.sess.talis.omega1, Bool(on)))
function br_tl_tight(text)
    _with_shell() do sh
        tl = sh.sess.talis
        try
            set_disposition_filter!(tl; tight = Controllers._parse_number(string(text), "the tight threshold";
                                                                          nonnegative = true))
            tl.error[] = ""
        catch err
            err isa ArgumentError || rethrow()
            tl.error[] = Controllers._errmsg(err)
        end
    end
end
br_tl_hide_curved(on) = _with_shell(sh -> set_disposition_filter!(sh.sess.talis; hide_curved = Bool(on)))
# Put row `i` (from 0) of the TaLIS table under inspection, or take it out when it is
# already there; turn the 3D view to it.
br_tl_focus(i) = _with_shell(sh -> (tl = sh.sess.talis; f = tl.focus[];
                                    f !== nothing && f.index == Int(i) + 1 ? clear_talis_focus!(tl) :
                                    focus_talis_row!(tl, Int(i) + 1)))
# Select in the model tree and the 3D view the beams (`what` is "beams") or the component
# ("component") of row `i` (from 0) of the TaLIS findings or of the clearance groups.
br_tl_select(i, what) = _with_shell(sh -> _select_group!(sh, get(sh.shown, "_talisFindings", ()), Int(i), String(what)))
br_rv_select(i, what) = _with_shell(sh -> _select_group!(sh, get(sh.shown, "_clearGroups", ()), Int(i), String(what)))
function _select_group!(sh, refs, i::Int, what::String)
    checkbounds(Bool, refs, i + 1) || return
    ref = refs[i+1]
    sess = sh.sess
    if what == "beams"
        bs = sess.beams.beams[]
        ids = String[]
        for name in unique(ref.beams)
            k = findfirst(b -> b.name == name, bs)
            k === nothing && continue
            id = picked_beam_id(sess, k)
            id in ids || push!(ids, id)
        end
        isempty(ids) && return
        select!(sess.view, ids[1])
        sess.view.extra[] = ids[2:end]
        sess.status[] = "Selected " * Controllers.counted(length(unique(ref.beams)), "beam")
    elseif ref.component !== nothing
        select!(sess.view, component_id(sess.target, ref.component))
    end
    return
end
br_tl_pinch(on) = _with_shell(sh -> set_talis_pinch!(sh.sess.talis, Bool(on)))
br_tl_view(kind) = _with_shell(sh -> talis_view!(sh.sess, _sym(kind)))
br_tl_start() = br_run_task("talis")
br_tl_cancel() = _with_shell(sh -> cancel_talis!(sh.sess))
br_tl_export(url) = _with_shell() do sh
    path = export_talis(sh.sess.talis, _url_to_path(String(url)))
    sh.sess.status[] = "Wrote the TaLIS report to " * basename(path)
end
# File ▸ Export writes the 1ω review report as `briareus review-1w` does: an HTML page, a
# CSV table, and one SVG slice per approach.
function br_tl_review(url)
    _with_shell() do sh
        dir = _url_to_path(String(url))
        sess = sh.sess
        inp = _talis_inputs(sess)
        inp isa String && throw(ArgumentError(inp))
        review = omega1_review(inp.target, inp.beams; threshold = sess.talis.tight[], inp.kw...)
        paths = write_omega1_review(dir, review; title = "1ω review")
        n = length(review.items)
        sess.status[] = string("Wrote the 1ω review (", n == 0 ? "no approaches" : Controllers.counted(n, "approach", "approaches"),
                               ") to ", paths[1])
    end
end

# The calculations that a command can cancel, by the `id` of their status-bar rows
# (`BusyRow`).
const _CANCEL_TASK = Dict{String,Function}("drive" => cancel_drive!, "optimize" => cancel_optimize!,
                                           "clearance" => cancel_clearance!, "sweep" => cancel_sweep!,
                                           "talis" => cancel_talis!, "history" => cancel_history!)

br_cancel_all() = _with_shell(sh -> foreach(id -> _CANCEL_TASK[id](sh.sess), sort!(collect(keys(_CANCEL_TASK)))))
# Cancel the calculation of status-bar row `id`.
br_cancel_task(id) = _with_shell() do sh
    cancel! = get(_CANCEL_TASK, String(id), nothing)
    cancel! === nothing && throw(ArgumentError("the calculation $id cannot be canceled"))
    cancel!(sh.sess)
end
# Viewer
br_set_color(mode) = _with_shell(sh -> set_color!(sh.sess, _sym(mode)), _DIRTY_OBSERVED)
# The range of the current coloring's scale, as text: locked to (lo, hi), or the range of
# the drawn values when both are empty.
function br_color_limits(lo, hi)
    _with_shell(_DIRTY_OBSERVED) do sh
        auto = isempty(strip(string(lo))) && isempty(strip(string(hi)))
        set_color_scale!(sh.sess.view; limits = auto ? nothing :
                         (_parse(lo, "the low end of the color scale"), _parse(hi, "the high end of the color scale")))
    end
end
br_color_log(on) = _with_shell(sh -> set_color_scale!(sh.sess.view; log = Bool(on)), _DIRTY_OBSERVED)
br_beam_style(s) = _with_shell(sh -> (s = _sym(s); s in BEAM_STYLES && Controllers._assign!(sh.sess.view.beams, s)), _DIRTY_OBSERVED)
br_omega1_contour(s) = _with_shell(sh -> set_omega1_contour!(sh.sess.view, _sym(s)), _DIRTY_OBSERVED)
br_beam_color(s) = _with_shell(sh -> (s = _sym(s); s in BEAM_COLORINGS &&
                                                   Controllers._assign!(sh.sess.view.beam_color, s)))
br_beam_length(text) = _with_shell(sh -> Controllers._assign!(sh.sess.view.beam_length,
                                                              isempty(strip(string(text))) ? 0.0 :
                                                              Controllers._parse_number(string(text), "the beam length";
                                                                                        nonnegative = true)))
br_show_off(on) = _with_shell(sh -> Controllers._assign!(sh.sess.view.show_off, Bool(on)), _DIRTY_OBSERVED)
br_set_cutaway(on) = _with_shell(sh -> Controllers._assign!(sh.sess.view.cutaway, Bool(on)), _DIRTY_OBSERVED)
# Cut parameters (the Cutaway button's right-click menu); any change turns the cut on.
br_cut_width(w) = _with_shell(sh -> (set_cut!(sh.sess.view; width = Float64(w), kind = :sector);
                                     Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
br_cut_azimuth(a) = _with_shell(sh -> (set_cut!(sh.sess.view; azimuth = Float64(a), kind = :sector);
                                       Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
# Center the cut on the side the 3D view looks from.
function br_cut_toward_view()
    _with_shell() do sh
        c = _camera(sh)
        d = Briareus.Vec3(c.eye...) - Briareus.Vec3(c.lookat...)
        _, e1, e2 = Controllers._cut_basis(sh.sess.view.cut_axis[])
        x, y = dot(d, e1), dot(d, e2)
        hypot(x, y) > 0 || return
        set_cut!(sh.sess.view; azimuth = atand(y, x), kind = :sector)
        Controllers._assign!(sh.sess.view.cutaway, true)
    end
end
# The cut's kind ("sector" or "plane") and the sector's axis ("x", "y", "z").
br_cut_kind(k) = _with_shell(sh -> (set_cut!(sh.sess.view; kind = _sym(k));
                                    Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
br_cut_axis(a) = _with_shell(sh -> (set_cut!(sh.sess.view; axis = _sym(a), kind = :sector);
                                    Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
# The bounds of the sector along its axis, as text; empty when unbounded.
function br_cut_range(lo, hi)
    _with_shell() do sh
        val(x, d, what) = isempty(strip(string(x))) ? d : _parse(x, what)
        set_cut!(sh.sess.view; range = (val(lo, -Inf, "the lower bound"), val(hi, Inf, "the upper bound")))
        Controllers._assign!(sh.sess.view.cutaway, true)
    end
end
# The cut plane: normal along an axis ("x", "y", "z", "-x", …) or toward the view
# ("view": the side facing the eye is removed), through the plane's point at offset 0;
# or the other side kept ("flip": the same plane, its normal turned over).
function br_cut_plane(which)
    _with_shell() do sh
        v = sh.sess.view
        w = String(which)
        if w == "flip"
            flip_cut!(v)
        else
            n = if w == "view"
                c = _camera(sh)
                Briareus.Vec3(c.eye...) - Briareus.Vec3(c.lookat...)
            else
                (startswith(w, "-") ? -1 : 1) * Controllers._axis_vector(Symbol(lstrip(w, '-')))
            end
            set_cut_plane!(v; normal = n, offset = 0.0)
        end
        Controllers._assign!(v.cutaway, true)
    end
end
br_cut_offset(x) = _with_shell(sh -> (set_cut_plane!(sh.sess.view; offset = Float64(x));
                                      Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
# The plane's normal typed as port angles θ, φ (degrees) or as a vector "x, y, z".
br_cut_angles(theta, phi) =
    _with_shell(sh -> (set_cut_plane!(sh.sess.view; angles = (_parse(theta, "the polar angle θ"),
                                                               _parse(phi, "the azimuth φ")));
                       Controllers._assign!(sh.sess.view.cutaway, true)))
br_cut_normal(text) = _with_shell(sh -> (set_cut_plane!(sh.sess.view; normal = _parse_vector(text, "the normal"));
                                         Controllers._assign!(sh.sess.view.cutaway, true)))
# The plane's point, typed (mm), or the target center (TCC).
br_cut_point(x, y, z) =
    _with_shell(sh -> (set_cut_plane!(sh.sess.view; point = (_parse(x, "x"), _parse(y, "y"), _parse(z, "z")));
                       Controllers._assign!(sh.sess.view.cutaway, true)))
function _parse_vector(text, what)
    xs = split(strip(string(text), ['(', ')', '[', ']', ' ']), r"[,\s]+"; keepempty = false)
    length(xs) == 3 || throw(ArgumentError("$what is three numbers, x, y, z"))
    return Tuple(_parse(x, what) for x in xs)
end
# The plane through the selected component's centroid, with its normal if it is flat.
function br_cut_through_selected()
    _with_shell() do sh
        name = selected_component(sh.sess)
        name === nothing && throw(ArgumentError("select a component, window, or part to cut through"))
        Controllers.await_target!(sh.sess.target)
        v = sh.sess.view
        cut_through_component!(v, sh.sess.target.target[], name)
        Controllers._assign!(v.cutaway, true)
        sh.sess.status[] = "Cut plane through $(component_text(sh.sess.target.target[], name))" *
                           (v.cut_line[] == (0.0, 0.0, 0.0) ? "" : ", containing the line of sight")
    end
end
# The plane containing the line of sight at port angles θ, φ from the target center or
# (`from_selected`) the selected component's centroid, turned `rotation` degrees about it.
function br_cut_line(theta, phi, from_selected, rotation)
    _with_shell() do sh
        v = sh.sess.view
        origin = (0.0, 0.0, 0.0)
        if Bool(from_selected)
            name = selected_component(sh.sess)
            name === nothing && throw(ArgumentError("select a component, window, or part for the line's origin"))
            Controllers.await_target!(sh.sess.target)
            origin = Tuple(component_plane(sh.sess.target.target[], name)[1])
        end
        set_cut_line!(v; angles = (_parse(theta, "the polar angle θ"), _parse(phi, "the azimuth φ")),
                      origin, rotation = Float64(rotation))
        Controllers._assign!(v.cutaway, true)
    end
end
br_cut_rotation(a) = _with_shell(sh -> (set_cut_line!(sh.sess.view; rotation = Float64(a));
                                        Controllers._assign!(sh.sess.view.cutaway, true)), _DIRTY_OBSERVED)
function br_cut_component(name, on)
    _with_shell() do sh
        v = sh.sess.view
        s = copy(v.cut_components[])
        Bool(on) ? push!(s, Symbol(String(name))) : delete!(s, Symbol(String(name)))
        set_cut!(v; components = s)
        Controllers._assign!(v.cutaway, true)
    end
end
# Open the cut settings in the window.
br_open_cut_settings() = request_cut_settings()
# Camera actions bring the 3D view back to the canvas (unless the map sits beside it).
_show_scene!(sh) = sh.sess.drive.side[] || set_view!(sh.sess.drive, :scene)
br_standard_view(name) = _with_shell(sh -> (_show_scene!(sh); view_command!(sh.view, :standard_view, _sym(name))))
br_fit_all() = _with_shell(sh -> view_command!(sh.view, :fit_all))
br_fit_selection() = _with_shell(sh -> view_command!(sh.view, :fit_selection))
# Start or end the 3D view's measure tool. The tool's state is stored in the view and not
# in the session, so the command makes no undo step.
function br_measure(on)
    _with_shell() do sh
        view_command!(sh.view, :measure, Bool(on))
        Bool(on) && (sh.sess.status[] = "Measure distance: click two points; hold Ctrl to place a point without snapping")
    end
end
# Compute the distance between the two selected parts, for parts too large to measure when
# the selection changes (`PAIR_AUTO_TRIANGLES`).
function br_measure_parts()
    _with_shell() do sh
        pair = selected_part_pair(sh.sess)
        pair === nothing && return
        part_distance(sh.sess, pair...; force = true)
        view_command!(sh.view, :measure_parts)
    end
end
# The view from a port at angles θ, φ, or from the port called `theta` when `phi` is empty
# (`find_port`).
function br_look_from_port(theta, phi)
    _with_shell() do sh
        if isempty(strip(string(phi)))
            q = find_port(sh.sess.beams, string(theta))
            θ, φ = q.theta, q.phi
            status = "Looking from port $(q.name) ($(_port_status_text(q)))"
        else
            θ, φ = _parse(theta, "the polar angle θ"), _parse(phi, "the azimuth φ")
            status = @sprintf("Looking from the port at θ = %g°, φ = %g°", θ, φ)
        end
        _show_scene!(sh)
        view_command!(sh.view, :look_from_port, θ, φ)
        sh.sess.status[] = status
    end
end
# The named ports for the Look from menu, the port lists, and the command palette: the
# diagnostic ports of the session's facility, after the beam ports when `which` is "all".
# Each port is a dictionary with its table `name`, the manipulator `role` or "", the other
# name `alias` (such as "P90-124") or "", the menu `label` of a port with a role (such as
# "DIM 90-78" or "TANDM 90-124") or "", the angles as `detail`, and the port `kind`.
function br_port_list(which)
    sh = current_presenter()
    sh === nothing && return Dict{String,Any}[]
    bt = sh.sess.beams
    entry(q, role, alias, label, kind) = Dict{String,Any}("name" => q.name, "role" => role, "alias" => alias, "label" => label,
                                                          "detail" => _port_angles_text(q), "kind" => kind)
    out = [entry(q, q.role, q.alias, q.label, "Diagnostic port") for q in facility_ports(bt)]
    String(which) == "all" && prepend!(out, [entry(q, "", "", "", "Beam port") for q in port_choices(bt)])
    return out
end
# The port called `text` (`find_port`) as its name and angles, for the cut panel's line of
# sight; three empty strings, with the reason in the status line, for an unknown name.
function br_find_port(text)
    found = Ref(["", "", ""])
    _with_shell(sh -> (q = find_port(sh.sess.beams, String(text));
                       found[] = [q.name, @sprintf("%g", q.theta), @sprintf("%g", q.phi)]), _DIRTY_OBSERVED)
    return found[]
end
# The instruments that the view can look from, as "id<TAB>name<TAB>group" lines. The group
# is empty or "Nuclear", and the Look from menu lists the nuclear lines in a submenu.
function br_diagnostic_sights()
    sh = current_presenter()
    sh === nothing && return String[]
    return String[join((r.id, r.name, r.group), "\t") for r in diagnostic_sights(sh.sess)]
end
# Every model tree row, expanded or not, as "id<TAB>kind<TAB>label<TAB>detail", for the
# command palette's search.
function br_palette_rows()
    sh = current_presenter()
    sh === nothing && return String[]
    return String[join((r.id, r.kind, r.label, r.detail), '\t') for r in model_tree(sh.sess; all_rows = true)]
end
# The view from a diagnostic: along its line of sight, the hardware that enters its view
# selected, and named in the status line with the observed parts.
function br_look_from_diagnostic(id)
    _with_shell() do sh
        sess = sh.sess
        v = look_from_diagnostic(sess, String(id))
        _show_scene!(sh)
        # The view fits the field of view. It fits the whole target where the field is wider
        # than the target or the line of sight has no width.
        whole = 1.2 * sess.target.target[].scale
        wide = v.line.radius > 0
        view_command!(sh.view, :look_from_sight, v.line; radius = wide ? min(2 * v.line.radius, whole) : whole)
        ids = [component_id(sess.target, r.part) for r in v.hardware]
        isempty(ids) ? select!(sess.view, "") : select!(sess.view, ids[1])
        foreach(i -> select_add!(sess.view, i), ids[2:end])
        # the outline of the view and the image it sees, laid over the CAD
        im = view_command!(sh.view, :show_sight, String(id))
        im === nothing && (im = sight_image(sess, String(id)))
        # A line of sight without width has no field, so the status shows no area for it.
        seen = wide ? @sprintf(" Visible observed and foil area: %.3g mm².", im.visible_area) : ""
        overlay = im.field === :visible ? "" : " Overlay: " * lowercasefirst(replace(im.label, r" \([^)]*\)$" => "")) * "."
        sess.status[] = v.text * overlay * seen
    end
end
# Return step `step` of the guided preparation of a CAD target (Target ▸ Prepare CAD
# target) as a dictionary with a `text` entry and a `rows` entry. Step 0 lists the CAD mesh
# parts and their pieces, step 1 lists the cavities and gives one row per part with the
# suggested role, and step 2 lists the curvature fits of the parts with a role. Each row
# of step 1 has the part's `name`, its model-tree `id`, the shape `kind`, the suggested
# `role` and the `current` role (indices into `roleLabels`), whether it is `checked`, and
# a one-line `tip`.
function br_cad_prep(step)
    # A reply has the step's text, the role rows of step 1, and the part list of steps 0
    # and 2, whose items select their part.
    reply(text, rows = Dict{String,Any}[], items = Dict{String,Any}[]) =
        Dict{String,Any}("text" => text, "rows" => rows, "items" => items)
    item(ts, name, detail) = (i = part_index(ts, Symbol(name));
                              Dict{String,Any}("name" => String(name), "detail" => detail,
                                               "id" => i === nothing ? "" : part_node_id(ts.parts[][i])))
    sh = current_presenter()
    sh === nothing && return reply("")
    sess = sh.sess
    k = Int(step)
    try
        if k == 0
            rows = cad_prep_rows(sess.target)
            isempty(rows) && return reply("No CAD mesh parts loaded. Choose Insert ▸ Mesh from STL file… or " *
                                          "File ▸ Import VisRad workspace… to add one.")
            detail(r) = r.file * ", " * Controllers.counted(r.facets, "facet") * ", " *
                        (r.source === :visrad ? "VisRad object, " : "") * Controllers.counted(r.pieces, "piece")
            return reply("", Dict{String,Any}[], [item(sess.target, r.name, detail(r)) for r in rows])
        elseif k == 1
            s = suggest_cad_roles(sess)
            index(r) = findfirst(==(r), PART_ROLES) - 1
            rows = [Dict{String,Any}("name" => String(r.name), "id" => part_node_id(sess.target.parts[][r.index]),
                                     "kind" => r.kind === :leh ? "LEH edge" : String(r.kind),
                                     "role" => index(r.role), "current" => index(r.current),
                                     "checked" => r.checked, "tip" => r.tip) for r in s.rows]
            return reply(s.text, rows)
        else
            pv = curvature_preview(sess)
            isempty(pv) && return reply("No parts have assigned roles yet. Assign roles in step 2.")
            role(n) = (i = part_index(sess.target, n); i === nothing ? "" : String(part_role(sess.target.parts[][i])))
            fits(r) = @sprintf("%s: cylinders %d, cones %d, spheres %d, tori %d, %.0f%% flat", role(r.part),
                               r.cylinders, r.cones, r.spheres, r.tori, 100 * r.flat)
            return reply("", Dict{String,Any}[], [item(sess.target, r.part, fits(r)) for r in pv])
        end
    catch err
        err isa ArgumentError || rethrow()
        return reply("Not available: " * Controllers._errmsg(err))
    end
end
# Run the action of step `step` of the CAD preparation and return the step again
# (`br_cad_prep`). Step 0 splits every CAD part of several pieces that the drive uses, and
# step 1 detects the roles again. Hardware in the clearance and TaLIS checks only is not
# split, since its pieces would enter the drive.
function br_cad_prep_act(step)
    sh = current_presenter()
    sh === nothing && return br_cad_prep(step)
    sess = sh.sess
    k = Int(step)
    if k == 0
        n = 0
        for r in reverse(cad_prep_rows(sess.target))          # from the last, so the indices hold
            r.pieces > 1 && part_in_drive(sess, r.name) || continue
            split_cad_part!(sess.target, r.index) ? (n += 1) :
                (sess.status[] = "Could not split part: " * sess.target.error[])
        end
        n > 0 && (sess.status[] = "Split " * Controllers.counted(n, "CAD part") * " into pieces")
        _mark!(sh.dirty)
    end
    return br_cad_prep(k)
end
# Give the parts `names` the roles `roles` (indices into `roleLabels`) as a single undoable
# edit, and return step 1 of the CAD preparation again (`br_cad_prep`).
function br_cad_assign(names, roles)
    sh = current_presenter()
    sh === nothing && return br_cad_prep(1)
    sess = sh.sess
    rows = [(; name = _sym(n), role = PART_ROLES[Int(r)+1]) for (n, r) in zip(names, roles)]
    if !isempty(rows)
        ts = sess.target
        old = ts.parts[]
        failed = apply_cad_roles!(sess, rows)
        # Several observed rows produce a single failure line for all of them.
        nobs = count(x -> x.role === :observed, rows)
        skipped = nobs > 1 ? nobs + length(failed) - 1 : length(failed)
        n = length(rows) - skipped
        base = (n == 0 ? "No roles assigned" :
                "Assigned " * (n == 1 ? "role to 1 part" : "roles to $n parts")) *
               join(("; " * f for f in failed))
        # A CAD part given the observed role is replaced by a fitted sphere in the
        # calculations, and the line reports the sphere once it is fitted (on a worker in
        # a window).
        obs = [x.name for x in rows if x.role === :observed && part_index(ts, x.name) !== nothing]
        sphere() = base * _sphere_note(ts, old, obs)
        if any(in(ts.fitting[]), obs)
            sess.status[] = base * "; fitting capsule sphere…"
            handle = Ref{Any}(nothing)
            handle[] = on(ts.fitting) do f
                any(in(f), obs) && return
                Controllers.Observables.off(handle[])
                sess.status[] = sphere()
            end
        else
            sess.status[] = sphere()
        end
        _mark!(sh.dirty)
    end
    return br_cad_prep(1)
end
# Return the role-change notes (`Controllers._role_change_text`) for the parts `obs` given
# the observed role since the part list `old`. The notes report the sphere that replaces
# a CAD part's surface and a part that lost the observed role. The first phrase of the
# line, with the parts and the role, is omitted. Each note starts with "; ", and the text
# is empty without notes.
function _sphere_note(ts, old, obs)
    isempty(obs) && return ""
    notes = split(Controllers._role_change_text(ts, old, obs, PART_ROLE_LABELS[:observed]), "; ")[2:end]
    return join(("; " * n for n in notes))
end
# Compare the design with a saved design or VisRad workspace (File ▸ Compare with design):
# the parts that differ as ghosts and the aim shifts in the 3D view, and the counts in the
# status line (`briareus diff` writes the full page).
function br_compare_design(url)
    _with_shell() do sh
        path = _url_to_path(String(url))
        ref = load_design(path)
        cmp = compare_design(sh.sess, ref)
        view_command!(sh.view, :show_comparison, cmp)
        sh.sess.status[] = cmp.text * " (" * basename(path) * ")"
    end
end
br_clear_comparison() = _with_shell(sh -> view_command!(sh.view, :clear_comparison))
# Remove the view from a diagnostic laid over the 3D view.
br_clear_sight() = _with_shell(sh -> view_command!(sh.view, :clear_sight))
# Port angles of beam `i` of the table (0-based, as the dialog lists them), as text.
function br_port_angles(i)
    sh = current_presenter()
    sh === nothing && return ["", ""]
    bs = sh.sess.beams.beams[]
    0 <= i < length(bs) || return ["", ""]
    θ, φ = port_angles(bs[i+1])
    return [@sprintf("%.3f", θ), @sprintf("%.3f", mod(φ, 360))]
end
br_look_along_beam() = _with_shell(sh -> (_show_scene!(sh); view_command!(sh.view, :look_along_beam)))
br_projection(ortho) = _with_shell(sh -> (view_command!(sh.view, :projection, Bool(ortho)); _set!(sh, "ortho", Bool(ortho))))
br_turntable(on) = _with_shell(sh -> (view_command!(sh.view, :turntable, Bool(on)); _set!(sh, "turntable", Bool(on))))

begin
    @commands br_select br_select_add br_toggle_expand br_tree_filter br_tree_on
    @commands br_select_range br_node_menu br_node_show br_node_include
    @commands br_undo br_redo br_open_session br_save_session br_reload_cad_sources br_keep_cad_copies
    @commands br_relink_part br_part_from_source
    @commands br_diagnostic_sights br_palette_rows br_look_from_diagnostic br_clear_sight br_cad_prep br_cad_prep_act br_cad_assign br_compare_design br_clear_comparison
    @commands br_set_cluster br_rename_cluster br_split_quads br_merge_quads br_window_round
    @commands br_set_facility br_aim_frame br_aim_at_frame
    @commands br_new_target br_set_resolution br_edit_mesh
    @commands br_add_window br_edit_window br_window_open
    @commands br_section_edit br_section_add br_section_remove
    @commands br_add_part br_add_stl br_edit_part br_part_flag br_part_frame br_part_coords
    @commands br_move_frame br_move_axis br_move_step br_nudge_part br_sweep_part br_triad_frame br_triad_move br_triad_preview br_triad_axes
    @commands br_step_add br_step_remove br_step_move br_step_edit br_step_choice
    @commands br_sw_subject br_sw_frame br_sw_axis br_sw_edit br_sw_check br_sw_object
    @commands br_sw_quality br_sw_start br_sw_cancel br_sw_select br_sw_apply
    @commands br_sw_mode br_sw_step br_sw_number br_step_sweep
    @commands br_part_role br_piece_role br_active_foil br_drive_cavity br_export_stl br_export_script br_cavity br_cavity_point br_part_film br_part_include
    @commands br_remove_selected br_docs_url
    @commands br_new_assembly br_move_into_assembly br_ungroup_assembly br_rename_node
    @commands br_add_frame br_add_port_frame br_add_named_port_frame br_set_triad br_tf_set br_tf_open br_tf_create br_open_transform br_open_cad_prep
    @commands br_sort_beams
    @commands br_load_preset br_set_grouping br_edit_beam br_set_beam_on br_edit_node
    @commands br_import_beams br_export_beams br_import_sst br_import_summary br_export_sst
    @commands br_export_summary br_run_task br_build br_xray_image br_set_spot_radius br_unconverted_ratio br_beam_model br_export_results
    @commands br_import_visrad_workspace br_export_visrad_workspace br_retune
    @commands br_time_pulses br_time_shape br_time_run br_time_cancel br_time_step br_time_mode
    @commands br_time_unit br_time_model
    @commands br_time_checks br_prepulse br_irr_threshold
    @commands br_time_at br_time_diagnostic br_diag_use_path br_diag_reload br_diag_add_folder
    @commands br_diag_remove_folder br_diag_record br_diag_config br_diag_category
    @commands br_opt_set_by br_opt_free br_opt_edit br_opt_objective br_opt_hold
    @commands br_opt_keepout br_opt_capsule br_opt_start br_opt_cancel br_opt_accept
    @commands br_rv_role br_rv_edit br_rv_wings br_rv_quality br_rv_start br_rv_cancel br_cm_show br_cm_radius br_roe_pick br_roe_clear br_cm_surface br_cm_shadows br_cm_edit
    @commands br_rv_export br_export_plot br_tl_role br_tl_edit br_tl_pivot br_tl_omega1 br_tl_start
    @commands br_tl_cancel br_tl_export br_tl_review br_cancel_all br_cancel_task br_tl_tight br_tl_hide_curved br_tl_focus br_tl_view br_tl_pinch
    @commands br_tl_select br_rv_select
    @commands br_color_limits br_color_log
    @commands br_set_color br_beam_style br_beam_color br_roe_start br_beam_length br_set_cutaway br_show_off br_omega1_contour
    @commands br_cut_width br_cut_azimuth br_cut_toward_view br_cut_component
    @commands br_cut_kind br_cut_axis br_cut_range br_cut_plane br_cut_offset
    @commands br_cut_angles br_cut_normal br_cut_point br_cut_through_selected br_cut_line
    @commands br_cut_rotation br_open_cut_settings
    @commands br_set_display br_show_all_parts br_beam_dot br_show_only_beams
    @commands br_standard_view br_fit_all br_fit_selection br_look_along_beam
    @commands br_measure br_measure_parts
    @commands br_look_from_port br_port_angles br_port_list br_find_port
    @commands br_projection br_turntable
end
