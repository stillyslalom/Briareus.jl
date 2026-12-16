# This file covers a session's drive. It contains the scenario with its cavities, the
# evaluation, parts left out of the calculations, and the VisRad workspace, STL, and results
# files.

# ---------------------------------------------------------------- drive

"""
    drive_stale(sess::DesignSession) -> Bool

Whether the scenario was built for another target, other beam ports, cavity, beam
model or observed surface ([`observed_name`](@ref)) (it must be computed again), or the
target of the design is still being built. A drive on the cavity is also stale when a beam
is aimed at a part outside the cavity that the scenario has no elements for
([`set_cavity!`](@ref)). The scenario is stale as well after a part enters or leaves the
drive ([`set_part_included!`](@ref)). `false` before the first build.
"""
function drive_stale(sess::DesignSession)
    k = sess.drive.key[]
    k === nothing && return false
    return sess.target.building[] || k[1] !== sess.target.target[] || k[2] != _ports(sess.beams.beams[]) ||
           k[3] != _cavity_key(sess.drive) || k[4] != _profile_state(_deposition_profile(sess.drive)) ||
           k[5] !== observed_name(sess.target) || k[7] != _omitted_parts(sess, sess.target.target[]) ||
           !_aims_resolved(sess)
end

# Return the parts of `t` that the drive is built without. These are the parts in the
# checks only (`DriveState.omitted`) and, for a drive on the whole target, the translucent
# films. A drive on a cavity excludes its films in the cavity selection (`_open_cavity`),
# which restores a film that is a shell around the cavity point.
function _omitted_parts(sess::DesignSession, t::Target)
    dr = sess.drive
    out = Set{Symbol}(n for n in dr.omitted[] if _has_part(t, n))
    dr.cavity[] || union!(out, (n for n in dr.films[] if _has_part(t, n) && _is_film(sess, n)))
    return out
end

# Whether part `name` is a translucent film through which the beams and the x-rays pass. A
# hohlraum part and a part with a role intercept the beams, so the film setting of such a
# part applies only to the cavity selection.
_is_film(sess::DesignSession, name::Symbol) = name in sess.drive.films[] && !_needs_drive(sess.target, name)

const _AIMS_MEMO = Ref{Any}(nothing)
const _AIMS_LOCK = ReentrantLock()

# Whether the scenario of a drive on the cavity has elements for every part that a beam
# is aimed at. A part outside the cavity has them when the build kept it (`_aimed_parts`),
# and a part with elements in the cavity counts as resolved, since its outer faces book
# the light as a loss. The latest answer is kept for the same enclosure and beam geometry.
function _aims_resolved(sess::DesignSession)
    dr = sess.drive
    enc, k = dr.enclosure[], dr.key[]
    (enc === nothing || k === nothing || k[3] === nothing) && return true
    t, beams = sess.target.target[], sess.beams.beams[]
    h = hash(objectid(enc), hash(objectid(t)))
    for b in beams
        h = hash((direction(b), b.aim, b.spot.a, b.spot.b), h)
    end
    return lock(_AIMS_LOCK) do
        m = _AIMS_MEMO[]
        m !== nothing && m[1] == h && return m[2]
        inside = Set(_cavity_parts(enc))
        # A beam passes through a part that the drive leaves out, as through a film.
        ok = all(p -> p in inside || p in k[6], _aimed_parts(t, beams, union(k[3][2], k[7])))
        _AIMS_MEMO[] = (h, ok)
        ok
    end
end

# The cavity settings a scenario was built with (`nothing`: the whole target).
_cavity_key(dr::DriveState) = dr.cavity[] ? (dr.cavity_point[], dr.films[]) : nothing

# Whether the scenario matches the current target and ports.
_drive_current(sess::DesignSession) = sess.drive.scenario[] !== nothing && !drive_stale(sess)

function _drive_inputs_changed!(sess::DesignSession)
    if _drive_current(sess)
        _request_evaluation!(sess)
    else
        sess.drive.eval_generation[] += 1                 # drop evaluations in flight
        sess.drive.evaluating[] = false
        sess.drive.result[] === nothing || (sess.drive.result[] = nothing)
    end
    return sess
end

"""
    build_scenario!(sess::DesignSession)

Build the core `Scenario` for the current target and every beam of the table
(deposition operator, view factors, capsule flux response; seconds to tens of
seconds), on a worker when `spawn[]` is set, then evaluate the current pointing. With
the drive's cavity on ([`set_cavity!`](@ref)) the scenario is built on the cavity's
elements, and its laser deposition uses the drive's beam model ([`set_beam_model!`](@ref)).
A target too large for the x-ray view factors ([`radiation_size`](@ref)) gets
only the laser deposition, and `status` gives the cause and the remedy.
"""
function build_scenario!(sess::DesignSession)
    dr = sess.drive
    beams = sess.beams.beams[]
    problem = drive_problem(sess)
    isempty(problem) || (dr.status[] = problem; return sess)
    ts = sess.target
    # parts left remeshing, or a target left building, when a window closed: now
    sess.spawn[] || await_target!(ts)
    if !target_ready(ts)
        sess.build_queued[] = true
        dr.generation[] += 1                              # drop a build in flight
        dr.building[] = false
        pend = ts.pending[]
        dr.status[] = !isempty(pend) ?
                      "Waiting for " * join(sort!(String.(collect(pend))), ", ") * " to be remeshed, then computing" :
                      "Waiting for the target (" * target_waiting(ts) * "), then computing"
        return sess
    end
    t = ts.target[]
    sess.build_queued[] = false
    g = (dr.generation[] += 1)
    cavity = dr.cavity[] ? (dr.cavity_point[], copy(dr.films[])) : nothing
    profile = _deposition_profile(dr)
    dr.building[] = true
    dr.started[] = time()
    dr.status[] = cavity !== nothing ? "Selecting the cavity, then computing its view factors…" :
                  radiation_size(t).feasible ? "Computing view factors…" :
                  "Computing the laser deposition (too many elements for the x-ray view factors)…"
    dr.status[] *= _facet_note(t)
    runner = _runner(sess.spawn, sess.deliver)
    t0 = time()
    cavities = _cavity_volumes(ts)
    mesh, parts = ts.mesh[], ts.parts[]
    foil = active_foil(ts)
    observed = observed_name(ts)
    # Parts with a role keep their elements outside the cavity, as do the parts that a
    # beam is aimed at (`_aimed_parts`).
    keep = unique!(Symbol[foil_names(ts); observed === nothing ? Symbol[] : [observed]])
    omit = _omitted_parts(sess, t)
    runner(function ()
               # The drive is built on the target without the parts that it leaves out,
               # and `base` is the target element of each element of that target.
               td, base = _without_parts(t, omit)
               # the CAD parts' file facets, for the drive's fit of their curved faces
               references = _fit_references(td, mesh, parts)
               out = _build_scenario(td, beams; cavities, cavity, profile, references, foil, observed, keep)
               index = base === nothing ? out.index : out.index === nothing ? base : _compose_index(base, out.index)
               return (; out..., index)
           end, function (out)
        g == dr.generation[] || return
        dr.building[] = false
        if out.err !== nothing
            dr.status[] = "Failed: " * _errmsg(out.err)
            return
        end
        (; s, lookup, enc, index, film, escape, leak, restored, moved, held) = out.value
        dr.build_seconds[] = time() - t0
        # A film found sealing the cavity joins the films, and a shell around the cavity
        # point leaves them. Both changes enter the scenario's key.
        if film !== nothing || !isempty(restored)
            _assign!(dr.films, setdiff(union(dr.films[], film === nothing ? () : (film,)), restored))
            cavity = (cavity[1], copy(dr.films[]))
        end
        dr.key[] = (t, _ports(beams), cavity, _profile_state(profile), observed, Set(held), omit)
        dr.lookup[] = lookup
        dr.enclosure[] = enc
        dr.cavity_index[] = index
        dr.scenario[] = s
        # The build status puts one item per line, and the Drive pane shows it beside
        # the results.
        lines = [@sprintf("Built in %s: %s", _seconds(dr.build_seconds[]),
                          counted(nelements(s.target), "element")) *
                 (enc === nothing ? "" : @sprintf(" (%d of %d target elements in cavity)",
                                                  count(enc.kept), nelements(t))) *
                 ", " * counted(length(beams), "beam") * "."]
        isempty(omit) || push!(lines, counted(length(omit), "part") * " excluded from the drive.")
        cavity !== nothing && enc === nothing &&
            push!(lines, @sprintf("Computed on the full target because the cavity point is in open space (%.0f%% of rays escape).",
                                  100escape))
        isempty(held) ||
            push!(lines, "Retained outside cavity for laser deposition: " * join(sort!(String.(held)), ", ") * ".")
        moved === nothing || moved.shell === nothing ||
            push!(lines, "Cavity point is inside $(moved.shell), so the cavity is selected outside it.")
        film === nothing ||
            push!(lines, "Excluded $film as a translucent film because it enclosed the cavity point (Properties).")
        enc !== nothing && cavity_sealed(dr) &&
            push!(lines, "Cavity is sealed: mark the enclosing film in Properties ▸ Translucent film.")
        enc === nothing || s.model === nothing || push!(lines, _closure_note(leak, out.value.closed))
        s.model === nothing ||
            append!(lines, _balance_note(s.target, out.value.raw, out.value.unbalanced, index))
        s.model === nothing || append!(lines, _status_lines(_cavities_note(out.value.cavities; enclosure = enc !== nothing)))
        append!(lines, _status_lines(s.model === nothing ? _radiation_note(s.target) : _facet_note(s.target); split = false))
        dr.status[] = join(filter(!isempty, lines), "\n")
        _request_evaluation!(sess)
    end)
    return sess
end

# Return the lines of the drive's build status for a note that starts with "; ", such as
# the notes of `_cavities_note` and `_radiation_note`. With `split`, each "; "-separated
# part becomes a sentence on a separate line. Without it, the whole note is one line. The
# result is empty for an empty note.
function _status_lines(note::AbstractString; split::Bool = true)
    isempty(note) && return String[]
    parts = split ? Base.split(chopprefix(note, "; "), "; ") : [chopprefix(note, "; ")]
    return [uppercasefirst(p) * (endswith(p, r"[.!?]") ? "" : ".") for p in parts]
end

"""
    drive_problem(sess::DesignSession) -> String

Return the reason why the drive cannot be computed, as status text, or `""` when
[`build_scenario!`](@ref) can compute it. The drive needs beams and a target with at
least one part.
"""
function drive_problem(sess::DesignSession)
    isempty(sess.beams.beams[]) && return "No beams: load a preset or import a beam table first"
    isempty(sess.target.parts[]) && return "The target is empty: insert a part first"
    return ""
end

"""
    cancel_drive!(sess::DesignSession) -> sess

Cancel the scenario build that is running or waiting for the target. A worker cannot be
interrupted, so a running build finishes in the background and its scenario is discarded.
The previous scenario and its result stay as they are. The call does nothing when no
build is under way.
"""
function cancel_drive!(sess::DesignSession)
    dr = sess.drive
    (dr.building[] || sess.build_queued[]) || return sess
    dr.generation[] += 1
    sess.build_queued[] = false
    dr.building[] = false
    dr.status[] = "Canceled"
    return sess
end

# A cavity volume (`_CavityVolume`, drive.jl) of a hohlraum part.
function _CavityVolume(p::PartSpec, frame::Frame, ghost)
    prof = try
        hohlraum_profile(p)
    catch err
        err isa ArgumentError || rethrow()
        nothing                               # a profile the geometry refuses
    end
    pieces = Set(piece_name(p.name, s) for s in hohlraum_pieces(p))
    v = _CavityVolume(p.name, frame, _hohlraum_length(p), p.values[:radius], prof, pieces, false)
    ghost === nothing && return v
    # a piece left out, or another element left out that would bound the cavity (a
    # package face): a hole. One wholly inside it (a capsule) leaves it closed.
    holed = any(c -> c.name in pieces, ghost.components) ||
            any(e -> _in_cavity(v, ghost, e) && _on_boundary(v, ghost, e), 1:nelements(ghost))
    return _CavityVolume(v.name, v.frame, v.length, v.radius, v.profile, v.pieces, holed)
end

# The cavities of the design (`_CavityVolume`), one per hohlraum part in the calculations
# that has a frame, in the parts' order.
function _cavity_volumes(ts::TargetSetup)
    frames = part_frames(ts)
    g = ts.ghost[]
    return _CavityVolume[_CavityVolume(p, frames[p.name], g) for p in ts.parts[]
                         if p.kind === :hohlraum && !(p.name in ts.excluded[]) && haskey(frames, p.name)]
end

# Whether point `x` (chamber) lies in the cavity's closed volume, to `tol` (mm).
function _in_volume(v::_CavityVolume, x, tol)
    q = to_frame(v.frame, x)
    L = v.length
    abs(q[3]) <= L / 2 + tol || return false
    r = v.profile === nothing ? v.radius : Briareus.GUIAPI.profile_radius(v.profile, clamp(q[3], -L / 2, L / 2))
    return hypot(q[1], q[2]) <= (isfinite(r) ? r : v.radius) + tol
end

# Whether element `e` of `t` belongs to the cavity by its place and side: its centroid in
# the closed volume (to 10⁻⁶ of the length) and its radiating side facing into it (10⁻³
# of the length in front of the centroid still inside). A package face in a halfraum's
# open end belongs to that halfraum; each side of a two-sided disk between two cavities
# to the cavity it faces.
function _in_cavity(v::_CavityVolume, t::Target, e::Integer)
    tol = 1e-6 * v.length
    x = t.elem_centroid[e]
    return _in_volume(v, x, tol) && _in_volume(v, x + 1e-3 * v.length * t.elem_normal[e], tol)
end

# Whether element `e` of the cavity lies on its boundary, as walls, caps and package faces
# do: the point one element size behind its centroid lies outside the volume. For a
# capsule that point lies inside.
_on_boundary(v::_CavityVolume, t::Target, e::Integer) =
    !_in_volume(v, t.elem_centroid[e] - sqrt(t.elem_area[e]) * t.elem_normal[e], 1e-6 * v.length)

# The elements of `t` in each cavity of `vs`: the pieces of its hohlraum part by component
# name (entrance holes, lips and windows included), and every other element by
# `_in_cavity`, the first cavity that takes it holding it.
function _cavity_elements(t::Target, vs::AbstractVector{_CavityVolume})
    pieces = Dict(n => k for (k, v) in enumerate(vs) for n in v.pieces)
    out = [Int[] for _ in vs]
    for e in 1:nelements(t)
        k = get(pieces, t.components[t.elem_comp[e]].name, 0)
        if k == 0
            k = something(findfirst(v -> _in_cavity(v, t, e), vs), 0)
        end
        k > 0 && push!(out[k], e)
    end
    return out
end

# Each cavity of `vs` on the drive's target `t`: `(; name, elements, leak, holed,
# balanced)`, `leak` the fraction of its diffuse rays that leave it (core
# `open_fraction(t; cavity)`: they meet nothing, or an element outside it first), and
# `balanced` whether the drive balances it: no element of its boundary left out, and
# `leak` at most `CAVITY_MAX_LEAK` (openings without an aperture, open ends that no part
# closes, and elements that the selection missed all show as a leak). The rays check the
# geometric selection.
function _closed_cavities(t::Target, vs::AbstractVector{_CavityVolume})
    map(zip(vs, _cavity_elements(t, vs))) do (v, es)
        leak = isempty(es) ? 1.0 : open_fraction(t; cavity = es).fraction
        (; name = v.name, elements = es, leak, v.holed, balanced = !v.holed && !isempty(es) && leak <= CAVITY_MAX_LEAK)
    end
end
_closed_cavities(ts::TargetSetup) = _closed_cavities(ts.target[], _cavity_volumes(ts))

# Return the view-factor `closed` keyword for the balanced cavities (`_closed_cavities`).
# It is `false` when no cavity is balanced, `true` when one cavity contains every
# element, and the cavity element sets otherwise.
function _closure_kw(t::Target, cs)
    sets = [c.elements for c in cs if c.balanced]
    isempty(sets) && return false
    length(sets) == 1 && length(sets[1]) == nelements(t) && return true
    return sets
end

# Return the drive-status note on cavity balancing. The note is empty when one balanced
# cavity, a hohlraum and its contents, spans the whole target. Otherwise it names each
# balanced cavity and gives the reason for each unbalanced one. With `enclosure`, for a
# cavity point, the note names the cavities balanced in it.
function _cavities_note(cs; enclosure::Bool = false)
    isempty(cs) && return ""
    length(cs) == 1 && cs[1].balanced &&
        return enclosure ? "; view factors balanced on the cavity of $(cs[1].name)" : ""
    bal = [String(c.name) for c in cs if c.balanced]
    out = isempty(bal) ? "" : "; view factors balanced per cavity: " * join(bal, ", ")
    for c in cs
        c.balanced && continue
        out *= "; cavity $(c.name) is not balanced: " *
               (c.holed ? "a boundary piece is excluded from calculations" :
                @sprintf("%.2g%% of rays escape (missing aperture or open end)", 100c.leak))
    end
    return out
end

"""
The largest element count for the x-ray view factors. The value `0` derives the limit
from the machine memory (see [`radiation_size`](@ref)). Set it to change the limit for a
session, as the tests do.
"""
const RADIATION_MAX_ELEMENTS = Ref(0)

# Storage figures: research notes, "Large radiation models" and "Hierarchical view
# factors".
"""
    radiation_size(t::Target) -> (; elements, bytes, limit, feasible)

Return whether the drive can include the x-ray radiation of `t`. The model stores
hierarchical view factors (`HMatrix`), budgeted at 250 N^1.5 bytes for `N` elements,
which is 2.5 × their storage on a hohlraum. Up to `Briareus.LARGE_MODEL[]` elements
(10⁴), the model also factors its dense radiosity matrix, and the budget adds three
`N × N` Float64 matrices (24 N² bytes) for the factorizations. Above that, the model
solves iteratively without factorizations.

`bytes` must fit in half of this machine's memory, and `limit` is the largest element
count that fits, about 160,000 elements on 32 GB. When
[`RADIATION_MAX_ELEMENTS`](@ref) is set, it gives `limit` and sets `feasible` instead.
The starter mesh presets stay far below the limit (16,000 elements at `:fine`), but an
imported CAD workspace can contain 10⁵ elements. Above the limit,
[`build_scenario!`](@ref) computes only the laser deposition.
"""
radiation_size(t::Target) = radiation_size(nelements(t))

function radiation_size(N::Integer)
    bytes = _radiation_bytes(N)
    RADIATION_MAX_ELEMENTS[] > 0 &&
        return (; elements = N, bytes, limit = RADIATION_MAX_ELEMENTS[], feasible = N <= RADIATION_MAX_ELEMENTS[])
    mem = 0.5 * Sys.total_memory()
    # The largest count that fits. An iterative model above `LARGE_MODEL[]` needs less
    # memory than a direct model just below it.
    large = Briareus.LARGE_MODEL[]
    nh = floor(Int, (mem / _HMATRIX_BYTES)^(2 / 3))
    limit = nh > large ? nh : min(large, floor(Int, sqrt(mem / 24)))
    return (; elements = N, bytes, limit, feasible = bytes <= mem)
end

# Return the byte count of a radiation model with N elements (see `radiation_size`). The
# hierarchical view factors are budgeted as `_HMATRIX_BYTES` N^1.5. On a hohlraum, their
# storage grows as N^1.5, with 92 MB at 10.5k elements and 409 MB at 28.6k, and the budget
# is 2.5 × that storage, to cover assembly and Krylov bases (research notes, "Hierarchical
# view factors"). A direct model, up to `LARGE_MODEL[]` elements, adds 24 N² bytes for
# the dense expansion and two factorizations of its radiosity matrix.
_radiation_bytes(N::Integer) =
    _HMATRIX_BYTES * Float64(N)^1.5 + (N > Briareus.LARGE_MODEL[] ? 0.0 : 24.0 * Float64(N)^2)
const _HMATRIX_BYTES = 250.0

_gb(x) = x >= 2^30 ? @sprintf("%.0f GB", x / 2^30) : @sprintf("%.0f MB", x / 2^20)

# Return the reason that a target's drive is laser only and the remedy, or "" when the
# drive includes x-rays. The note names the components with the most elements. The parts
# in `omit` are in the checks only, and the drive has none of their elements.
function _radiation_note(t::Target; prefix::Bool = true, omit = ())
    ps = [p for p in Briareus.parts(t) if !(p in omit)]      # fitted pieces count as their part
    counts = [length(elements(t, p)) for p in ps]
    r = radiation_size(isempty(omit) ? nelements(t) : sum(counts; init = 0))
    r.feasible && return ""
    big = sort(eachindex(counts); by = i -> -counts[i])[1:min(3, length(counts))]
    who = join(("$(ps[i]) ($(counts[i]))" for i in big if counts[i] > 0), ", ")
    return (prefix ? "; laser only: " : "; ") *
           "x-ray view factors for $(r.elements) elements would require " *
           "$(_gb(r.bytes)) (limit $(r.limit) elements); most are in $who. " *
           "Clear Include in laser and x-ray drive for mounting hardware (Properties) " *
           "or increase the CAD element size"
end
_radiation_note(sess::DesignSession; prefix::Bool = true) =
    _radiation_note(sess.target.target[]; prefix, omit = _omitted_parts(sess, sess.target.target[]))

"""
The average facet count per flat element above which a component's view factors are
slow. Flat elements have no fitted surface, and a curved CAD face cut into slivers
exceeds this count. The drive status lists such components ([`build_scenario!`](@ref)).
"""
const SLOW_FACETS_PER_ELEMENT = 50

# Return the reason that the view factors may be slow, or "" when no component stands
# out. Slow components are flat components whose elements carry many facets each, at
# ≈ 20× the cost of the same tube fitted (research notes).
function _facet_note(t::Target)
    ne = zeros(Int, length(t.components))
    nt = zeros(Int, length(t.components))
    for e in 1:nelements(t)
        ne[t.elem_comp[e]] += 1
    end
    for k in eachindex(t.tri_comp)
        nt[t.tri_comp[k]] += 1
    end
    # A flat piece left over by the drive's fit is listed under its part name.
    slow = [(c.part, nt[i] / ne[i]) for (i, c) in enumerate(t.components)
            if c.surface === nothing && c.kind === :surface && ne[i] > 0 && nt[i] / ne[i] > SLOW_FACETS_PER_ELEMENT]
    isempty(slow) && return ""
    return "; slow view factors on " * join((@sprintf("%s (%.0f facets per element)", n, f) for (n, f) in slow), ", ") *
           ": curved faces were tessellated as flat slivers because no cylinder, cone, or sphere fit matched"
end

"""
    unconverted_ratios(sess) -> Union{Nothing,NamedTuple}

Return the unconverted power of each table beam as a fraction of its 3ω power, as
`(; omega1, omega2)` vectors in table order. Beams whose 1ω or 2ω light participates
([`participates`](@ref)) get the drive ratio ([`set_unconverted_ratio!`](@ref)), and
the other beams get zero. The function returns `nothing` when no unconverted light
participates, in which case the drive is identical to the 3ω-only drive.
"""
function unconverted_ratios(sess)
    bt = sess.beams
    r1, r2 = sess.drive.unconverted_ratio[]
    o1 = [r1 * u[1] for u in bt.unconverted[]]
    o2 = [r2 * u[2] for u in bt.unconverted[]]
    any(>(0), o1) || any(>(0), o2) || return nothing
    return (; omega1 = o1, omega2 = o2)
end

# Return the scenario's flux-map lookup for the active foil `foil`. The lookup built with
# the scenario is reused, or rebuilt when another foil has become active since then. A
# capsule or face map is always reused.
function _foil_lookup!(dr::DriveState, s::Scenario, foil)
    lk = dr.lookup[]
    lk !== nothing && lk.kind in (:capsule, :face) && return lk
    _lookup_foil(lk) === foil && return lk
    return dr.lookup[] = flux_lookup(s; foil)
end

# Evaluate the table's current pointing on the scenario (latest request wins).
function _request_evaluation!(sess::DesignSession)
    dr = sess.drive
    _drive_current(sess) || return sess
    s, radius = dr.scenario[], dr.spot_radius[]
    foil = active_foil(sess.target)
    lookup = _foil_lookup!(dr, s, foil)
    beams = display_beams(sess.beams)
    ratio = unconverted_ratios(sess)
    cavities = cavity_walls(sess.target)
    cad = _cad_walls(sess.target)
    # The check for a shielded observed surface uses the wall components and the cavity
    # setting.
    walls = wall_components(sess.target, sess.target.target[])
    cavity = dr.cavity[]
    g = (dr.eval_generation[] += 1)
    dr.evaluating[] = true
    runner = _runner(sess.spawn, sess.deliver)
    runner(() -> _evaluate_drive(s, beams, lookup, radius; ratio, foil, cavities, cad, walls, cavity), function (out)
        g == dr.eval_generation[] || return
        dr.evaluating[] = false
        if out.err === nothing
            dr.result[] = out.value
        else
            dr.result[] = nothing
            dr.status[] = "Evaluation failed: " * _errmsg(out.err)
        end
    end)
    return sess
end

"""
    drive_cavity(sess::DesignSession) -> Union{Symbol,Nothing}

Return the cavity whose wall temperature the Drive panel shows. A cavity is a hohlraum
part ([`cavity_walls`](@ref)) or a CAD part with the wall role that bounds a cavity
([`DriveResult`](@ref)). The function returns the cavity chosen with
[`set_drive_cavity!`](@ref) if the latest drive has it, or otherwise the cavity that
contains the observed surface ([`observed_cavity`](@ref)), or otherwise the first cavity.
It returns `nothing` before a drive with a cavity. The choice affects only the display,
since the drive and its history compute the temperature of every cavity.
"""
function drive_cavity(sess::DesignSession)
    res = sess.drive.result[]
    (res === nothing || isempty(res.cavities)) && return nothing
    names = [r.name for r in res.cavities]
    c = sess.drive.wall_cavity[]
    c in names && return c
    o = observed_cavity(sess.target)
    return o in names ? o : first(names)
end

"""
    set_drive_cavity!(sess::DesignSession, name::Symbol) -> Bool

Show the wall temperature of cavity `name` in the Drive panel ([`drive_cavity`](@ref)).
The cavity is a hohlraum part in the calculations ([`cavity_walls`](@ref)) or a CAD part
with the wall role. Any other name sets the drive status and returns `false`. The choice
affects only the display, so it is neither saved with the session nor undone.
"""
function set_drive_cavity!(sess::DesignSession, name::Symbol)
    if !(name in first.(cavity_walls(sess.target)) || name in _cad_walls(sess.target))
        sess.drive.status[] = "$name is neither a hohlraum part nor a wall part in the calculations"
        return false
    end
    _assign!(sess.drive.wall_cavity, name)
    return true
end

"""
    include_components!(sess::DesignSession, names, include::Bool; spawn = sess.spawn[]) -> sess

Restore the components `names` to the calculations (`include = true`) or exclude them
(see [`set_excluded!`](@ref)). A name may be a part name, which covers the part's
components, or an assembly name, which covers the parts in its subtree, as the model
tree's include and exclude commands do. A restored part is restored whole. An excluded
CAD part is drawn from its file facets. Restoring it repairs its windings and remeshes
it, which takes tens of seconds for 10⁵ facets. With `spawn`, the meshing runs on worker
threads with progress in `meshing`, and the target is replaced when it is ready. A
rejected change sets the target's `error`.

With `checks_only`, the restored parts join the clearance and TaLIS checks without the
drive ([`set_part_included!`](@ref)). A CAD part is then built from its file facets and
is not remeshed, which takes about a second for 10⁵ facets.
"""
function include_components!(sess::DesignSession, names, include::Bool; spawn::Bool = sess.spawn[],
                             checks_only::Bool = false)
    ts = sess.target
    ex, names = _with_excluded(ts, ts.excluded[], names, !include)
    # A part restored or excluded as a whole is no longer in the checks only, unless the
    # caller restores it to the checks only.
    omit = include && checks_only ? union(sess.drive.omitted[], names) : setdiff(sess.drive.omitted[], names)
    _assign!(sess.drive.omitted, Set{Symbol}(omit))
    facets = _facet_parts(ts.parts[], omit)
    ex == ts.excluded[] && (facets == ts.facets[] || _try_build!(ts; facets); return sess)
    if !spawn || !include
        _try_build!(ts; excluded = ex, facets)
        return sess
    end
    mesh, parts = ts.mesh[], ts.parts[]
    g = (sess.mesh_generation[] += 1)
    deliver = sess.deliver[]
    label = join(string.(names), ", ")
    sess.meshing[] = "Meshing $label for the calculations…"
    report(msg) = deliver(() -> g == sess.mesh_generation[] && _assign!(sess.meshing, msg))
    job = function ()
        back = [p for p in parts if p.name in names]
        _mesh_parts(back, mesh, ex, report, label; all = parts, facets)
        return _split_components(_target_components(mesh, parts; raw = ex, facets), ex)
    end
    commit = function (out)
        g == sess.mesh_generation[] || return
        _assign!(sess.meshing, "")
        if out.err !== nothing
            ts.error[] = _errmsg(out.err)
            sess.status[] = "Could not include $label in calculations: " * ts.error[]
            return
        end
        same = ts.mesh[] == mesh && ts.parts[] === parts
        _try_build!(ts; excluded = ex, facets, prebuilt = same ? out.value : nothing) &&
            (sess.status[] = checks_only ? "Included $label in the clearance and TaLIS checks" :
                             "Included $label in calculations" * _radiation_note(sess))
    end
    _run_job(() -> _deliver_compiled(deliver, commit, _try_job(job)), true)
    return sess
end

# Return the names that the checks use for part `name` of `t`: the part's name, or the
# piece names of a part built in pieces.
_check_names(t::Target, name::Symbol) =
    unique!([_is_piece(c) ? c.name : c.part for c in t.components if c.part === name && c.kind === :surface])

"""
    part_in_drive(sess::DesignSession, name::Symbol) -> Bool

Return whether the laser deposition and the x-ray drive use part `name`
([`set_part_included!`](@ref)). The result is `false` for a translucent film
([`set_cavity!`](@ref)) without a role, because the beams and the x-rays pass through it.
"""
part_in_drive(sess::DesignSession, name::Symbol) =
    !(name in sess.target.excluded[]) && !(name in sess.drive.omitted[]) && !_is_film(sess, name)

"""
    part_in_checks(sess::DesignSession, name::Symbol) -> Bool

Return whether the clearance check or the TaLIS checks use part `name`
([`set_part_included!`](@ref)). A part is in the checks when one of its components has a
role in either check. The checks use surfaces only, so the result is `false` for an
aperture.
"""
part_in_checks(sess::DesignSession, name::Symbol) = name in _checked_parts(sess)

# Return the parts of the target with a role in the clearance check or the TaLIS checks.
function _checked_parts(sess::DesignSession)
    rv, tl = sess.review, sess.talis
    roles = union(rv.targets[], rv.hardware[], tl.capture[], tl.hardware[], tl.diagnostics[])
    return Set{Symbol}(c.part for c in sess.target.target[].components
                       if c.kind === :surface && (_is_piece(c) ? c.name : c.part) in roles)
end

# Whether part `name` has a surface that the checks can use, in the target or among the
# excluded parts.
function _checkable(ts::TargetSetup, name::Symbol)
    surface(t) = t !== nothing && any(c -> c.part === name && c.kind === :surface, t.components)
    return surface(ts.target[]) || surface(ts.ghost[])
end

# Give the components of part `name` their default roles in the clearance and TaLIS checks
# (`on`), or no role in either check.
function _set_check_roles!(sess::DesignSession, name::Symbol, on::Bool)
    ts, rv, tl = sess.target, sess.review, sess.talis
    t = ts.target[]
    l = _landing(ts, t)
    for n in _check_names(t, name)
        set_role!(rv, n, !on ? :none : n in l.lands_on ? :target : :hardware)
        set_talis_role!(tl, n, !on || n in l.observed ? :none : n in l.capture ? :capture : :hardware)
    end
    return sess
end

# Call `f` when part `name` is in the built target. A CAD part restored to the target is
# remeshed on a worker first, and `f` then runs after the default roles of the new target
# are set.
function _when_built(f, sess::DesignSession, name::Symbol)
    ts = sess.target
    built() = !(name in ts.excluded[]) && _has_part(ts.target[], name)
    built() && return f()
    listener = Ref{Any}(nothing)
    listener[] = on(ts.target) do _
        built() || return
        off(listener[])
        f()
    end
    return nothing
end

"""
    set_part_included!(sess::DesignSession, names, which::Symbol, on::Bool) -> Bool

Include the parts `names` in one group of calculations, or exclude them from it. `which`
is `:drive` for the laser deposition and the x-ray drive, or `:checks` for the clearance
and TaLIS checks.

- A part in both groups is in the target and has roles in the checks.
- A part in the checks only stays in the target, and the drive is built without it
  (`DriveState.omitted`). Beams and x-rays pass through it. A CAD part in the checks only
  is built from its file facets and is not remeshed, because the checks use triangles and
  need no elements.
- A part in the drive only has no role in either check, so the checks ignore it.
- A part in neither group is excluded from the target and drawn as a ghost
  ([`include_components!`](@ref)).
- A translucent film ([`set_cavity!`](@ref)) without a role, such as a capsule tent, is
  in neither group and remains in the target, because the beams and the x-rays pass
  through it. Including a film in a group removes its film setting, so a film that is
  included in the checks is then in the checks only. Excluding a film from a group
  leaves it unchanged.

A hohlraum part and a part with a role (observed, foil, or wall) cannot be in the checks
without the drive. Such a request leaves the design unchanged and returns `false`. It
sets the target's `error` and the session status to a message that lists the parts and
the remedy. A part in the checks only returns to the drive when a role is assigned to it.
The checks use surfaces only, so `:checks` leaves an aperture unchanged.
"""
function set_part_included!(sess::DesignSession, names, which::Symbol, on::Bool)
    which in (:drive, :checks) || throw(ArgumentError("the group must be :drive or :checks"))
    ts, dr = sess.target, sess.drive
    names = collect(Symbol, names)
    ghost(n) = n in ts.excluded[]
    # the parts that the request would leave in the checks without the drive
    alone = which === :drive ? (on ? Symbol[] : filter(n -> !ghost(n) && part_in_checks(sess, n), names)) :
            (on ? filter(n -> (ghost(n) || n in dr.omitted[]) && _checkable(ts, n), names) : Symbol[])
    held = filter(n -> _needs_drive(ts, n), alone)
    if !isempty(held)
        ts.error[] = _drive_needed_text(ts, held, which)
        sess.status[] = ts.error[]
        return false
    end
    omit = copy(dr.omitted[])
    restore, exclude, role, unrole = Symbol[], Symbol[], Symbol[], Symbol[]
    films = copy(dr.films[])
    for n in names
        # A film is in neither group, and a film that joins one is a film no longer.
        film = _is_film(sess, n)
        film && on && delete!(films, n)
        if which === :drive && film
        elseif which === :drive
            if on
                ghost(n) && (push!(restore, n); push!(unrole, n))
                delete!(omit, n)
            elseif !ghost(n)
                part_in_checks(sess, n) ? push!(omit, n) : (push!(exclude, n); delete!(omit, n))
            end
        elseif !_checkable(ts, n)
            # an aperture has no role in the checks
        elseif on
            # A ghost or a film that joins the checks is not in the drive.
            ghost(n) ? (push!(restore, n); push!(omit, n)) : (push!(role, n); film && push!(omit, n))
        elseif !ghost(n) && !film
            n in omit ? (push!(exclude, n); delete!(omit, n)) : push!(unrole, n)
        end
    end
    isempty(exclude) || include_components!(sess, exclude, false)
    isempty(restore) || include_components!(sess, restore, true; checks_only = which === :checks)
    _assign!(dr.omitted, omit)
    films == dr.films[] || set_cavity!(dr, dr.cavity[]; films)
    # A CAD part in the checks only is built from its file facets, and a part that returns
    # to the drive is remeshed.
    _facet_parts(ts.parts[], omit) == ts.facets[] || _try_build!(ts; facets = omit)
    foreach(n -> _set_check_roles!(sess, n, true), role)
    foreach(n -> _when_built(() -> _set_check_roles!(sess, n, false), sess, n), unrole)
    label = length(names) > 3 ? counted(length(names), "part") : join(names, ", ")
    sess.status[] = (on ? "Included $label in the " : "Excluded $label from the ") *
                    (which === :drive ? "laser and x-ray drive" : "clearance and TaLIS checks")
    isempty(ts.error[]) || (ts.error[] = "")
    return true
end

# Return the message for a request that would leave the parts `held` in the clearance
# and TaLIS checks without the laser and x-ray drive. `which` is the group that the
# request changes, and the message states the remedy for that group.
function _drive_needed_text(ts::TargetSetup, held, which::Symbol)
    hoh = filter(n -> ts.parts[][part_index(ts, n)].kind === :hohlraum, held)
    roled = setdiff(held, hoh)
    # The sentence starts with a noun, so a part name never takes a capital letter.
    subject(ns, kind) = length(ns) == 1 ? "The $kind $(ns[1])" :
                        length(ns) <= 3 ? "The $(kind)s " * _and_list(String.(ns)) : "$(length(ns)) $(kind)s"
    one(ns, a, b) = length(ns) == 1 ? a : b
    rest = " in the clearance and TaLIS checks without the laser and x-ray drive."
    then(ns) = which === :drive ? "exclude " * one(ns, "it", "them") * " from checks before excluding " * one(ns, "it", "them") * " from the drive" :
               "include " * one(ns, "it", "them") * " in the drive first"
    out = String[]
    if !isempty(roled)
        push!(out, subject(roled, "part") * one(roled, " has a role, so it cannot be", " have roles, so they cannot be") *
                   rest * " Set Role to None first, or " * then(roled) * ".")
    end
    if !isempty(hoh)
        push!(out, subject(hoh, "hohlraum part") * " cannot be" * rest * " " * uppercasefirst(then(hoh)) * ".")
    end
    return join(out, " ")
end

# Whether the drive needs part `name`: a hohlraum part, or a part with a role.
function _needs_drive(ts::TargetSetup, name::Symbol)
    i = part_index(ts, name)
    return i !== nothing && (ts.parts[][i].kind === :hohlraum || part_role(ts.parts[][i]) !== :none)
end

# Return the names of CAD (mesh) objects, such as mounting hardware, that reach farther
# from TCC than twice the farthest aim point among firing beams. Without firing beams,
# the list is empty.
function _far_objects(objs, beams)
    aims = [norm(b.aim) for b in beams if b.power > 0]
    isempty(aims) && return String[]
    reach = 2 * max(maximum(aims), 1.0)
    return [o.name for o in objs if o.kind === :mesh && o.mesh !== nothing &&
                                    maximum(norm, o.mesh.vertices) > reach]
end

# Return the first surface triangle of target `t` along the ray `o + s d` (s > 0) that
# belongs to no part in `pass`, or 0 when there is none. Apertures are transparent.
function _first_surface(t::Target, o::Vec3, d::Vec3, pass)
    lift = 1e-6 * t.scale
    for _ in 1:64
        s, tri = Briareus.closest_hit(t.bvh, o, d, Inf)
        tri == 0 && return 0
        c = t.components[t.tri_comp[tri]]
        (c.kind === :aperture || c.part in pass) || return Int(tri)
        o += (s + lift) * d
    end
    return 0
end

# Return the fraction of 512 directions (a Fibonacci lattice) from point `p` along which
# rays meet no surface of target `t` outside the parts `pass`.
function _escape_fraction(t::Target, p, pass = ())
    n = 512
    golden = 2π / MathConstants.golden^2           # the golden angle
    open = count(0:n-1) do k
        z = 1 - (2k + 1) / n
        r = sqrt(1 - z^2)
        _first_surface(t, Vec3(p...), Vec3(r * cos(k * golden), r * sin(k * golden), z), pass) == 0
    end
    return open / n
end

# Return the names of the firing beams (power above 0) whose axis, the line through the
# aim point along the beam direction, meets no surface of target `t` outside the parts
# `pass`. Such a beam delivers its power to nothing, which usually means an aim point
# that was read or placed wrong.
function _missing_beams(t::Target, beams, pass = ())
    out = String[]
    for b in beams
        b.power > 0 || continue
        k = normalize(direction(b))
        _first_surface(t, b.aim - 10 * t.scale * k, k, pass) == 0 && push!(out, b.name)
    end
    return out
end

# Return whether a firing beam (power above 0) reaches the cavity around TCC in target
# `t`. A beam reaches the cavity when its axis, traced from outside the target past the
# parts `pass`, first meets an element of the cavity selection (`_open_cavity`). No beam
# reaches a sealed package at TCC beside the halfraum that the beams drive. The result is
# `true` without firing beams.
function _tcc_cavity_lit(t::Target, beams, pass = ())
    firing = [b for b in beams if b.power > 0]
    isempty(firing) && return true
    enc = _open_cavity(t, (0.0, 0.0, 0.0), Symbol[]).enc
    return any(firing) do b
        k = normalize(direction(b))
        tri = _first_surface(t, b.aim - 10 * t.scale * k, k, pass)
        tri == 0 && return false
        e = dot(k, t.tri_normal[tri]) < 0 ? t.tri_front[tri] : t.tri_back[tri]
        return e > 0 && enc.kept[e]
    end
end

"""
    import_visrad_workspace!(sess::DesignSession, path; include = o -> o.radiosity || o.laser,
                             checks_only = :far, spawn = sess.spawn[], done = () -> nothing)
        -> sess

Replace the design with the target and beams of a VisRad workspace
(`read_visrad_workspace`).

- Each workspace object becomes a `:visrad` part of a custom target. Each part keeps its
  position, albedo, and conversion. CAD windings are repaired, and CAD surfaces are
  remeshed to the target element size.
- All parts form one assembly named after the file ([`add_assembly!`](@ref)). The
  assembly frame is at TCC, and the objects are placed in it, so moving the assembly
  moves all of them.
- Workspace beams are grouped by their VisRad clusters and enabled where VisRad
  delivers power. A power edit enables a disabled beam ([`edit_beam_set!`](@ref)).
- Beams whose red (1ω) or green (2ω) cone is on in VisRad participate with that light
  ([`set_participation!`](@ref)). This includes beams without 3ω power in VisRad, which
  carry the light once they are given power. The drive's unconverted ratios
  ([`set_unconverted_ratio!`](@ref)) are set to the workspace fractions
  (`visrad_unconverted`), so the 1ω checks and the unconverted deposition run on the
  beams that VisRad lights. Where the fractions differ between beams, the drive uses
  their mean weighted by the 3ω power, and `status` gives the range.

Objects for which `include` is false are imported but excluded from the calculations
and drawn as ghosts. By default, these are the objects that VisRad excludes from both
its laser and radiosity calculations. An object that VisRad hides gets the display mode
`:invisible` ([`set_display!`](@ref)). VisRad's visibility flag affects only the drawing,
so a hidden object that VisRad includes stays in the calculations, and `status` reports
how many hidden parts do. The workspace becomes the template for
[`export_visrad_workspace`](@ref). The drive deposits with the VisRad beam model and the
workspace parameters (`visrad_profile`), and [`set_beam_model!`](@ref) switches back.

The drive of a CAD workspace runs on the cavity around TCC ([`set_cavity!`](@ref)) when
the target encloses TCC and a firing beam reaches that cavity. For a target offset from
TCC, such as two halfraums beside a backlighter, or a sealed package at TCC that no beam
reaches, it runs on the whole target, and each cavity that wall parts bound reports its
temperature ([`DriveResult`](@ref)). `status` also names the firing beams whose axis
intersects no part, which points to a wrong aim point, and counts the beams disabled for
lack of power.

A CAD part that is a thin closed shell around the capsule, such as a capsule support
tent, is imported as a translucent film (`Briareus.cad_roles`, [`set_cavity!`](@ref)).
VisRad models such a part as a solid, but the beams and the x-rays pass through it, so
the drive and the checks exclude it. `status` lists these parts, and *Include in laser
and x-ray drive* returns one to the drive as a solid.

CAD workspaces include shields and mounting hardware, with parts of 10⁵ facets that
reach tens of mm from the target. In the drive, these parts would account for most of
the elements, put the x-ray view factors out of reach (see [`radiation_size`](@ref)),
and take tens of seconds to remesh. With `checks_only = :far`, the default, a CAD part
that reaches farther from TCC than twice the farthest aim point among beams that VisRad
fires is in the clearance and TaLIS checks only ([`set_part_included!`](@ref)). The part
is built from its file facets, the drive leaves it out, and it still shadows and
intercepts light in the checks. `status` lists these parts, and *Include in laser and
x-ray drive* adds one to the drive, which remeshes it. With `checks_only = :none`, every
part that VisRad includes is in the drive.

Loading a CAD workspace and remeshing its parts takes seconds. With `spawn`, which a
window sets, the file is loaded and the parts are meshed on worker threads, with
progress in `meshing`. The design is replaced on the GUI thread when it is ready, and
then `done()` runs. A later import supersedes one in progress, and errors are reported
in `status`. Inline (`spawn = false`), the import completes before returning and throws
`ArgumentError` for an unusable workspace.
"""
Base.@nospecializeinfer function import_visrad_workspace!(
        sess::DesignSession, path::AbstractString;
        @nospecialize(include = o -> o.radiosity || o.laser), checks_only::Symbol = :far,
        spawn::Bool = sess.spawn[], @nospecialize(done = () -> nothing))
    # One compiled copy serves every `include` and `done`, from a window or a script. The
    # body is long, and specializing it on each closure took 0.8 s to compile per caller.
    checks_only in (:far, :none) || throw(ArgumentError("checks_only must be :far or :none"))
    # A missing file is reported by the path as given, not as joined to the working folder.
    typed = String(path)
    path = abspath(typed)
    ts = sess.target
    mesh = ts.mesh[]
    g = (sess.mesh_generation[] += 1)
    deliver = sess.deliver[]
    file = basename(path)
    sess.meshing[] = "Reading $file…"
    report(msg) = spawn && deliver(() -> g == sess.mesh_generation[] && _assign!(sess.meshing, msg))
    job = function ()
        _file_exists(path) || throw(ArgumentError("VisRad workspace not found: $typed"))
        ws = _visrad_workspace(path)
        supported = [o for o in ws.objects if o.kind in (:mesh, :sphere, :cylinder, :disk, :rectangle, :cylindrical_hohlraum)]
        isempty(supported) && throw(ArgumentError("$file contains no supported target components"))
        any(include, supported) ||
            throw(ArgumentError("No workspace objects are enabled for calculations in VisRad"))
        # Group the objects in one assembly named after the file, with its frame at TCC.
        # An object named capsule is the observed surface, following the VisRad naming.
        # The assembly is placed in the TCC frame, so it cannot be named tcc.
        asm = _free_identifier(first(splitext(file)), Set{Symbol}([:tcc; [Symbol(o.name) for o in supported]]), "workspace")
        parts = [[PartSpec(:visrad; name = Symbol(o.name), file = path, object = o.name,
                           values = Dict(:albedo => o.albedo, :conversion => o.conversion),
                           observed = o.name == "capsule", frame = asm, assembly = asm)
                  for o in supported]; PartSpec(:assembly; name = asm)]
        # Exclude the components of objects that VisRad excludes. By default, CAD hardware
        # far from the beam aim points is in the checks only, on its file facets.
        names = Set{Symbol}(n for o in supported if !include(o) for n in visrad_component_names(o))
        far = checks_only === :far ? _far_objects(filter(include, supported), ws.beams) : String[]
        length(far) < count(include, supported) || (far = String[])
        facets = _facet_parts(parts, Set{Symbol}(Symbol.(far)))
        _mesh_parts(parts, mesh, names, report, file; facets)
        report("$file: building the target…")
        built = _split_components(_target_components(mesh, parts; raw = names, facets),
                                  names)
        # A CAD part that is a thin closed shell around the capsule, such as a tent, is a
        # translucent film. VisRad includes such an object in its calculations as a solid.
        solids = Set{Symbol}(Symbol(o.name) for o in supported if o.kind === :mesh && include(o))
        films = isempty(solids) ? Symbol[] :
                sort!(Symbol[x.part for x in cad_roles(built[1]).parts
                             if x.kind === :film && x.part in solids && !(x.part in facets)])
        # The objects that VisRad hides, and how many of them its calculations include.
        hidden = Set{Symbol}(Symbol(o.name) for o in supported if !o.visible)
        hidden_in = count(o -> !o.visible && include(o), supported)
        return (; ws, parts, names, far, facets, built, films, hidden, hidden_in, profile = visrad_profile(ws))
    end
    commit = function (out)
        g == sess.mesh_generation[] || return
        _assign!(sess.meshing, "")
        if out.err !== nothing
            sess.status[] = "Import of $file failed: " * _errmsg(out.err)
            spawn || throw(out.err)
            return
        end
        (; ws, parts, names, far, facets, built, films, hidden, hidden_in, profile) = out.value
        # After a target edit during the worker run, build again from the current settings.
        same = ts.mesh[] == mesh
        if !_try_build!(ts; parts, excluded = names, facets,
                        prebuilt = same ? built : nothing)
            sess.status[] = "The workspace target was rejected: $(ts.error[])"
            spawn || throw(ArgumentError(sess.status[]))
            return
        end
        clear_design!(sess)                       # clears the previous design's results
        # The drive leaves out the far hardware, which stays in the clearance and TaLIS checks.
        _assign!(sess.drive.omitted, copy(facets))
        # The model tree shows the workspace assembly expanded.
        _assign!(sess.view.expanded, union(sess.view.expanded[], ("assembly:" * String(parts[end].name),)))
        # A part that VisRad hides is hidden in the 3D view. Hiding affects only the
        # drawing, so a hidden part that VisRad includes stays in the calculations.
        hide = Symbol[c.name for t in built if t !== nothing for c in t.components if c.part in hidden]
        isempty(hide) || set_display!(sess.view, hide, :invisible)
        bs = ws.beams
        # Beams with a VisRad red (1ω) or green (2ω) cone participate with that light, at
        # the workspace fraction of the 3ω power. A beam without 3ω power in VisRad, which
        # the import disables, keeps its cones, so it carries that light once it is given
        # power. A beam that VisRad fires with a cone on at zero power does not participate.
        uc = visrad_unconverted(ws)
        lit(on, r, b) = on && (r > 0 || b.power <= 0)
        set_beams!(sess.beams, bs; preset = :custom, enabled = [b.power > 0 for b in bs],
                   cluster = Symbol[b.group for b in bs],
                   unconverted = [(lit(uc.on.omega1[i], uc.ratio.omega1[i], b), lit(uc.on.omega2[i], uc.ratio.omega2[i], b))
                                  for (i, b) in enumerate(bs)])
        ucnote = _set_visrad_ratio!(sess.drive, uc, bs)
        sess.beams.path[] = path
        sess.visrad_source[] = path
        # A CAD assembly's drive runs on its cavity around TCC, which excludes outer faces
        # and mounting hardware from the view factors. When TCC lies in open space, as for
        # a target offset from it, the drive uses the whole target instead, and each
        # cavity that wall parts bound reports its temperature (`_cad_cavities`). The
        # drive also uses the whole target when no firing beam reaches the cavity around
        # TCC, as for a sealed package at TCC beside a halfraum.
        # The beams and the x-rays pass through the films, so these tests run on the target
        # without them.
        t = ts.target[]
        t === nothing || (t = first(_without_parts(t, films)))
        pass = Set{Symbol}(Symbol.(far))
        cad = any(o -> o.kind === :mesh, ws.objects)
        offset = cad && t !== nothing && _escape_fraction(t, zero(Vec3), pass) > CAVITY_MAX_ESCAPE
        unlit = cad && t !== nothing && !offset && !_tcc_cavity_lit(t, bs, pass)
        set_cavity!(sess.drive, cad && !offset && !unlit; point = (0.0, 0.0, 0.0), films)
        misses = t === nothing ? String[] : _missing_beams(t, bs, pass)
        dark = count(b -> b.power <= 0, bs)
        # Deposit with the VisRad beam model, using the workspace envelopes and focal length.
        set_beam_model!(sess.drive, :visrad; profile)
        # VisRad workspaces list every port, so draw only firing beams when most beams are off.
        _assign!(sess.view.show_off, 2 * count(sess.beams.enabled[]) >= length(bs))
        # The cutaway applies to every component of an imported design, whose component
        # names come from VisRad.
        obs = observed_name(ts)
        set_cut!(sess.view; components = [n for n in surface_names(ts.target[]) if n !== obs])
        sess.status[] = "Imported $file (" * counted(length(parts) - 1, "object") * ", " * counted(length(bs), "beam") * ")." *
                        (isempty(hidden) ? "" :
                         " " * uppercasefirst(counted(length(hidden), "part")) * " hidden to match VisRad" *
                         (hidden_in == 0 ? "." :
                          " (" * (hidden_in == length(hidden) ? "all" : string(hidden_in)) *
                          " still included in calculations; use View ▸ Show all parts to display).")) *
                        (isempty(far) ? "" :
                         " Far from target, included in clearance and TaLIS checks only: " * join(far, ", ") *
                         " (enable Include in laser and x-ray drive to add to drive).") *
                        (isempty(films) ? "" :
                         " Translucent film, excluded from drive and checks: " * join(films, ", ") * ".") *
                        (isempty(misses) ? "" :
                         " " * uppercasefirst(counted(length(misses), "firing beam")) *
                         (length(misses) == 1 ? " intersects" : " intersect") * " no part: " *
                         join(first(misses, 8), ", ") * (length(misses) > 8 ? ", …" : "") *
                         ". Check the aim points.") *
                        (0 < dark < length(bs) ?
                         " " * uppercasefirst(counted(dark, "beam")) * " without VisRad power " *
                         (dark == 1 ? "is" : "are") * " disabled. Setting a power enables " *
                         (dark == 1 ? "it." : "them.") : "") *
                        (offset ? " Target chamber center is in open space, so the drive uses the whole target." : "") *
                        (unlit ? " No firing beam reaches the cavity around target chamber center, so the drive uses the whole target." : "") *
                        ucnote * _radiation_note(sess)
        done()
    end
    if spawn
        _run_job(() -> _deliver_compiled(deliver, commit, _try_job(job)), true)
    else
        commit(_try_job(job))
    end
    return sess
end

# Set the drive's unconverted ratios from the workspace ratios (`visrad_unconverted`).
# The drive stores one ratio per color for all beams, so beams with differing ratios get
# their mean weighted by the 3ω power, which preserves the unconverted power in that
# color. The returned status-line note reports this. A color that no beam carries keeps
# its current ratio.
function _set_visrad_ratio!(dr::DriveState, uc, beams)
    r = collect(dr.unconverted_ratio[])
    note = ""
    for (j, (label, v)) in enumerate((("1ω", uc.ratio.omega1), ("2ω", uc.ratio.omega2)))
        on = findall(>(0), v)
        isempty(on) && continue
        lo, hi = extrema(v[on])
        # Beams that VisRad does not fire weigh equally among themselves.
        P = [beams[i].power for i in on]
        sum(P) > 0 || (P = ones(length(on)))
        r[j] = hi - lo <= 1e-9 * hi ? hi : sum(v[on] .* P) / sum(P)
        note *= " $label light on " * counted(length(on), "beam") * " at " *
                (hi - lo <= 1e-9 * hi ? _ratio_pct(r[j]) :
                 _ratio_pct(lo) * " to " * _ratio_pct(hi) * " (power-weighted mean " *
                 _ratio_pct(r[j], 3) * ")") *
                " of 3ω power."
    end
    set_unconverted_ratio!(dr, r[1], r[2])
    return note
end

# A power ratio as a percentage with `n` significant digits and no trailing zeros, such as
# "5.6%" for 1/18 or "10%" for 0.1.
function _ratio_pct(x::Real, n::Integer = 2)
    v = round(100x; sigdigits = n)
    return (isinteger(v) ? string(Int(v)) : string(v)) * "%"
end

"""
    visrad_parity(sess::DesignSession) -> Union{Nothing,Vector{Float64}}

Return the drive's absorbed laser intensity minus the deposition saved in the imported
VisRad workspace (W/cm²), per drive-scenario element, for the `:visrad_residual`
coloring. The window remeshes the workspace objects, so the VisRad values are resampled
onto the window mesh (`Briareus.visrad_residuals` with `resample = true`). The
comparison is valid for objects that remain where the workspace placed them. Elements
of an object without saved power sources are `NaN`, as are all elements of an object
whose VisRad element order is not established, such as a hohlraum.

The function returns `nothing`, with the reason in `sess.status`, when the design does
not come from a workspace, the drive is not computed, or the workspace has no saved
deposition for the drive parts.
"""
function visrad_parity(sess::DesignSession)
    (isempty(sess.visrad_source[]) || sess.drive.result[] === nothing) && return nothing
    r = _visrad_comparison(sess)
    if r === nothing || all(isnan, r.visrad)
        sess.status[] = "No VisRad comparison: workspace contains no saved laser deposition for the drive parts" *
                        (r === nothing || isempty(r.skipped) ? "" : "; skipped " * join(r.skipped, ", "))
        return nothing
    end
    return to_Wcm2.(r.residual)
end

# The last VisRad comparison, keyed by drive result and workspace file. The resampling
# searches the VisRad triangles for every element, so it runs once per drive.
const _VISRAD_COMPARISON = Ref{Any}(nothing)

# Return the drive's resampled laser residuals against the design workspace
# (`Briareus.visrad_residuals`), or `nothing` without a workspace, drive, or saved power
# sources.
function _visrad_comparison(sess::DesignSession)
    src = sess.visrad_source[]
    res = sess.drive.result[]
    (isempty(src) || res === nothing || !_file_exists(src)) && return nothing
    c = _VISRAD_COMPARISON[]
    c !== nothing && c[1] === res && c[2] == src && c[3] == mtime(src) && return c[4]
    ev = res.evaluation
    r = try
        ws = _visrad_workspace(src)
        sources = visrad_power_sources(ws; stale = :nothing)
        sources === nothing ? nothing :
            visrad_residuals(ws, ev.scenario.target, ev.deposition.element; sources, resample = true)
    catch err
        err isa ArgumentError || rethrow()
        nothing
    end
    _VISRAD_COMPARISON[] = (res, src, mtime(src), r)
    return r
end

"""
    visrad_parity_rows(sess::DesignSession) -> Vector{NamedTuple}

Return the Drive tab's summary comparing the drive with the deposition saved in the
imported VisRad workspace, with one row per compared object. The rows are the `objects`
from `Briareus.visrad_residuals` with `resample = true`. Each row contains `object`,
the absorbed laser power on both sides (TW), and the absorbed-flux statistics: the
area-weighted rms, largest difference, and correlation. The rms and largest difference
are fractions of the VisRad mean. The result is empty when [`visrad_parity`](@ref) has
nothing to compare.
"""
function visrad_parity_rows(sess::DesignSession)
    r = _visrad_comparison(sess)
    r === nothing && return NamedTuple[]
    return [o for o in r.objects if o.n > 0]
end

"""
    export_visrad_workspace(sess::DesignSession, path) -> path

Write the design beams (pointing, focus, power, and on/off state) into a copy of the
source VisRad workspace ([`import_visrad_workspace!`](@ref)) with
`write_visrad_workspace`. The VisRad target components, frames, spots, and settings are
unchanged. Disabled beams are written as off. The export never overwrites the source
workspace, and it throws `ArgumentError` for a `path` to that file.
"""
function export_visrad_workspace(sess::DesignSession, path::AbstractString)
    src = sess.visrad_source[]
    isempty(src) && throw(ArgumentError("import a VisRad workspace first: the export writes into a copy of it"))
    _same_file(path, src) &&
        throw(ArgumentError("choose another file: the export writes a copy and does not overwrite the imported workspace $(basename(src))"))
    bs = [on ? b : remake(b; power = 0.0) for (b, on) in zip(sess.beams.beams[], sess.beams.enabled[])]
    write_visrad_workspace(path, src, bs)
    sess.status[] = "Wrote the beams into a copy of $(basename(src)): $(basename(path))"
    return path
end

# Return whether paths `a` and `b` refer to the same file. For an existing file, the
# check uses `samefile`, which also matches another spelling of the path. Otherwise it
# compares the absolute paths, ignoring case on Windows.
function _same_file(a::AbstractString, b::AbstractString)
    isfile(a) && isfile(b) && samefile(a, b) && return true
    x, y = normpath(abspath(a)), normpath(abspath(b))
    return Sys.iswindows() ? lowercase(x) == lowercase(y) : x == y
end

"""
    export_target_stl(sess::DesignSession, path; binary = true, apertures = true) -> path

Write the design target as an STL file in millimeters (`Briareus.write_stl`). Only the
components in the calculations are written, and each triangle is wound toward its
radiating side. The file is binary STL by default. With `binary = false`, the function
writes ASCII STL with one named solid per component, which `read_stl_solids` or a CAD
tool imports as parts. Apertures (entrance holes and open windows) are written as
separate solids unless `apertures = false`.
"""
function export_target_stl(sess::DesignSession, path::AbstractString; binary::Bool = true,
                           apertures::Bool = true)
    await_target!(sess.target)
    t = sess.target.target[]
    write_stl(path, t; binary, apertures)
    sess.status[] = "Wrote the target ($(length(t.components)) components, $(length(t.tri_area)) " *
                    "triangles, mm) to $(basename(path))"
    return path
end

"""
    export_results(sess::DesignSession, dir) -> Vector{String}

Write the current drive results to the folder `dir` for postprocessing.

- `Briareus.write_results` output: per-element laser and x-ray fields, per-component and
  per-beam power, capsule-flux Legendre and Y_lm modes, and a summary.
- Design file that produced them (`session.briar.toml`, see [`save_session`](@ref)).
- Drive history results ([`export_history`](@ref)), when the history is current. These
  are the drive, energy, and each recorded diagnostic against time, the fields per
  element and step, and the imager images.
- Image-view image, when there is one.

The drive must be computed and current, and disabled beams appear at zero power. The
function returns the paths of the written files.
"""
function export_results(sess::DesignSession, dir::AbstractString)
    dr = sess.drive
    _drive_current(sess) && dr.result[] !== nothing ||
        throw(ArgumentError("compute the drive first: the export writes its results"))
    res = dr.result[]
    ev = res.evaluation
    t = ev.scenario.target
    observe = _observed_parts(ev.scenario)
    files = write_results(dir, t, ev.deposition; sol = res.solution, beams = ev.effective,
                          observe = res.solution === nothing || isempty(observe) ? nothing : observe)
    h = sess.time.history[]
    with_history = h !== nothing && !history_stale(sess)
    with_history && append!(files, export_history(sess, dir))
    img = dr.image[]
    img === nothing || push!(files, write_image_csv(joinpath(dir, "image.csv"), img))
    push!(files, save_session(joinpath(dir, "session.briar.toml"), sess))
    sess.status[] = "Exported the results to $(basename(normpath(dir)))" *
                    (with_history ? ", with the drive history" :
                     h === nothing ? "" : " (the drive history is out of date and was not exported)")
    return files
end
