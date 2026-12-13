# The placement triad in the 3D view (assemblies design, decision 6). Its arrows move a
# part, and its rings turn it, along the part axes by default; `TRIAD_AXES` lists the
# other choices. A drag shows a preview, and on release it is applied through
# `nudge_part!` or `turn_part!` as a single undoable edit, so the placement stays
# parametric. A user interface stores which part the triad moves (`triad_target`),
# and the selection only determines which part can take a triad (`triad_subject`). The
# renderer converts the pointer position to a handle and an amount. The remaining triad
# logic is in this file.

"""
The placement triad's handles, `(kind, k)`, where `k` is an axis (1 x, 2 y, 3 z) of the
part's parent frame.

- `(:move, k)`: the arrow along axis `k`.
- `(:turn, k)`: the ring about axis `k`.
- `(:plane, k)`: the square in the plane normal to axis `k`, which moves the part along
  the other two axes simultaneously. These axes are `k + 1` and `k + 2`, taken
  cyclically, so the squares lie in the yz, zx, and xy planes.
"""
const TRIAD_HANDLES = ((:move, 1), (:move, 2), (:move, 3), (:turn, 1), (:turn, 2), (:turn, 3),
                       (:plane, 1), (:plane, 2), (:plane, 3))

"""
Axes for the placement triad's handles. With `:part`, the default, the arrows move a part
along the part axes and the rings turn it about them. With `:placed`, the handles use the
axes of the frame that the part is placed in, and with `:chamber`, the target chamber
axes. The triad is always drawn at the part origin.
"""
const TRIAD_AXES = (:part, :placed, :chamber)

"Labels for [`TRIAD_AXES`](@ref), in the same order."
const TRIAD_AXES_LABELS = ("Part", "Parent frame", "Chamber")

# The name of the frame whose axes the triad of part `p` uses.
function _triad_axes_frame(p::PartSpec, axes::Symbol)
    axes === :part && return p.name
    axes === :placed && return p.frame
    axes === :chamber && return :tcc
    throw(ArgumentError("the triad axes are :part, :placed, or :chamber"))
end

# The move (mm, in the frame's axes) of a planar handle normal to axis `k` dragged by
# `(a, b)` along axes `k + 1` and `k + 2`.
function _plane_move(k::Integer, amount)
    a, b = amount
    d = zeros(3)
    d[mod1(k + 1, 3)], d[mod1(k + 2, 3)] = a, b
    return d
end

"""
Snap increment (degrees) of a placement-triad ring; an arrow snaps to the Move-along
row's step. Ctrl held at the press divides either by [`TRIAD_FINE`](@ref). An
engineering default (15° is the arrow keys' orbit step).
"""
const TRIAD_TURN_STEP = 15.0

"Divisor of the placement triad's snap increments with Ctrl held at the press."
const TRIAD_FINE = 10

"""
Fine snap increment (degrees) of a placement-triad ring in a view that snaps on request:
an arrow's fine increment is the Move-along row's step divided by [`TRIAD_FINE`](@ref).
An engineering default.
"""
const TRIAD_FINE_TURN_STEP = 1.0

"""
    triad_subject(sess) -> Union{Nothing,Int}

Return the part that the selection can move with a placement triad, as an index into
`sess.target.parts[]`. With one node selected, the result is the part, assembly, or user
frame that the node names, or the part that a selected piece, window, or component belongs
to, because pieces do not move separately. The result is `nothing` with no node or several
nodes selected, with a beam or an analysis selected, and for a port frame, whose axis
belongs to its port.

This function only reports whether the selection is movable. A user interface activates
the triad separately and stores the part that it moves ([`triad_target`](@ref)).
"""
function triad_subject(sess)
    ids = selected_ids(sess.view)
    length(ids) == 1 || return nothing
    ts = sess.target
    kind, key = selection_kind(only(ids))
    name = Symbol(key)
    i = if kind in (:part, :assembly, :frame)
        part_index(ts, name)
    elseif kind === :window
        w = window_of(ts, name)
        w === nothing ? nothing : w[1]
    elseif kind === :comp
        _component_part(ts, name)
    else
        nothing
    end
    (i === nothing || is_port_frame(ts.parts[][i])) && return nothing
    return i
end

"""
    triad_target(sess, part::Symbol; axes = :part) -> Union{Nothing,NamedTuple}

Return the placement triad of the part named `part` as `(; index, name, frame)`: the part
index in `sess.target.parts[]`, the part name, and the [`triad_frame`](@ref) where a 3D
view draws the handles, with the [`TRIAD_AXES`](@ref) choice `axes`. The result is
`nothing` when the design has no such part, when the part is a port frame, or when the
part frames do not resolve.

The triad's target does not depend on the selection. A user interface stores the name of
the part that it moves, typically the [`triad_subject`](@ref) at the time the user
activates the triad, and calls this function after each edit to place the handles again.
"""
function triad_target(sess, part::Symbol; axes::Symbol = :part)
    ts = sess.target
    i = part_index(ts, part)
    (i === nothing || is_port_frame(ts.parts[][i])) && return nothing
    frame = try
        triad_frame(ts, i; axes)
    catch err
        err isa ArgumentError || rethrow()
        return nothing
    end
    return (; index = i, name = part, frame)
end

"""
    move_with_triad!(sess, part::Symbol, handle, amount; axes = :part) -> Bool

Commit a placement-triad drag of `amount` on `handle` ([`TRIAD_HANDLES`](@ref)) of the part
named `part` with [`commit_triad!`](@ref), and report the move on the status line. The
function returns `false` and reports the reason when the design has no such part or the
edit is rejected. A zero amount edits nothing and returns `true`.
"""
function move_with_triad!(sess, part::Symbol, handle::Tuple{Symbol,Int}, amount; axes::Symbol = :part)
    ts = sess.target
    i = part_index(ts, part)
    if i === nothing
        sess.status[] = "Could not move: no part named $part"
        return false
    end
    all(iszero, amount) && return true
    frame = _triad_axes_frame(ts.parts[][i], axes)
    ok = commit_triad!(ts, i, handle, amount; axes)
    sess.status[] = !ok ? (handle[1] === :turn ? "Could not rotate: " : "Could not move: ") * ts.error[] :
                    (handle[1] === :turn ? "Rotated " : "Moved ") * "$part by " * triad_text(handle, amount, frame)
    return ok
end

# The part a target component (drawn, or a ghost left out of the calculations) belongs to.
function _component_part(ts, name::Symbol)
    for t in (ts.target[], ts.ghost[])
        t === nothing && continue
        owner = get(_component_owners(t, ts.parts[]), name, nothing)
        owner === nothing || return part_index(ts, owner)
    end
    return nothing
end

"""
    triad_frame(parts, i; axes = :part) -> Frame
    triad_frame(ts::TargetSetup, i; axes = :part) -> Frame

Return the frame where the placement triad of part `i` is drawn. Its origin is the part
origin, and its axes are the ones that the [`TRIAD_AXES`](@ref) choice `axes` selects.
The arrows move the part along these axes, and the rings turn it about them.
"""
function triad_frame(parts::AbstractVector{PartSpec}, i::Integer; axes::Symbol = :part)
    fr = part_frames(parts)
    p = parts[i]
    return Frame(fr[_triad_axes_frame(p, axes)].R, fr[p.name].origin)
end
triad_frame(ts::TargetSetup, i::Integer; axes::Symbol = :part) = triad_frame(ts.parts[], i; axes)

"""
    triad_parts(parts, i, handle, amount; axes = :part) -> Vector{PartSpec}

Return the parts after a placement-triad drag of `amount` on `handle`
([`TRIAD_HANDLES`](@ref)) of part `i`, along the axes that `axes` selects
([`TRIAD_AXES`](@ref)). An arrow moves the part by `amount` mm ([`nudged_parts`](@ref)),
and a ring turns it by `amount` degrees ([`turned_parts`](@ref)). A square takes `amount =
(a, b)` in mm along the plane's two axes (`k + 1` and `k + 2`) and moves the part once
along their sum. The function throws `ArgumentError` for a move that the edit rejects.
"""
function triad_parts(parts::AbstractVector{PartSpec}, i::Integer, handle::Tuple{Symbol,Int}, amount;
                     axes::Symbol = :part)
    kind, k = handle
    axis = (:x, :y, :z)[k]
    frame = _triad_axes_frame(parts[i], axes)
    kind === :move && return nudged_parts(parts, i, amount; frame, axis)
    kind === :turn && return turned_parts(parts, i, amount; frame, axis)
    if kind === :plane
        d = _plane_move(k, amount)
        return nudged_parts(parts, i, norm(d); frame, axis = d)
    end
    throw(ArgumentError("a triad handle is :move, :turn or :plane"))
end

"""
    commit_triad!(ts::TargetSetup, i, handle, amount; axes = :part) -> Bool

Apply a placement-triad drag on part `i` as a single undoable edit, along the axes that
`axes` selects ([`TRIAD_AXES`](@ref)). An arrow calls [`nudge_part!`](@ref) with `amount`
in mm, and a ring calls [`turn_part!`](@ref) with `amount` in degrees. A square takes
`amount = (a, b)` in mm along the plane's two axes and calls `nudge_part!` once along their
sum. A zero amount makes no edit and returns `true`. A rejected edit sets `error` and
returns `false`.
"""
function commit_triad!(ts::TargetSetup, i::Integer, handle::Tuple{Symbol,Int}, amount; axes::Symbol = :part)
    all(iszero, amount) && return true
    kind, k = handle
    axis = (:x, :y, :z)[k]
    frame = _triad_axes_frame(ts.parts[][i], axes)
    kind === :move && return nudge_part!(ts, i, amount; frame, axis)
    kind === :turn && return turn_part!(ts, i, amount; frame, axis)
    if kind === :plane
        d = _plane_move(k, amount)
        return nudge_part!(ts, i, norm(d); frame, axis = d)
    end
    throw(ArgumentError("a triad handle is :move, :turn or :plane"))
end

"""
    triad_snap(x, step) -> Float64

Round `x` to a whole number of `step`s, returned as its decimal value at 12 significant
digits. Three steps of 0.1 mm give 0.3 mm, the same move as the Move-along row with a
step of 0.3.
"""
function triad_snap(x::Real, step::Real)
    step > 0 || throw(ArgumentError("the snap step must be positive"))
    n = round(x / step)
    return n == 0 ? 0.0 : round(n * step; sigdigits = 12)
end

"""
    triad_preview(sess, parts) -> (; components, aims)

Return the design placed by `parts` ([`triad_parts`](@ref)) without rebuilding it.
`components` contains the components of each part whose frame changes, moved rigidly by
that frame's map, for both drawn and excluded components. `aims` maps each beam index to
its aim for beams aimed in a moved frame, and these aims match a rebuilt design within
round-off.
"""
function triad_preview(sess, parts::AbstractVector{PartSpec})
    ts, bt = sess.target, sess.beams
    maps = _moved_frames(ts, parts)
    comps = Component[]
    for t in (ts.target[], ts.ghost[])
        t === nothing && continue
        owner = _component_owners(t, ts.parts[])
        for c in t.components
            M = get(maps, get(owner, c.name, :none), nothing)
            M === nothing || push!(comps, transform(c, M.R, M.origin))
        end
    end
    aims = Pair{Int,Vec3}[i => Vec3(to_chamber(maps[f], b.aim))
                          for (i, (b, f)) in enumerate(zip(bt.beams[], bt.aim_frame[])) if haskey(maps, f)]
    return (; components = comps, aims)
end

# The rigid map of each frame that `parts` places differently from the design, by frame name.
function _moved_frames(ts::TargetSetup, parts::AbstractVector{PartSpec})
    old, new = part_frames(ts), part_frames(parts)
    return Dict{Symbol,Frame}(n => compose(F, inv(old[n])) for (n, F) in new if haskey(old, n) && F != old[n])
end

"""
    triad_moves(sess, parts) -> (; moves, aims)

Return the design as `parts` ([`triad_parts`](@ref)) would place it, as rigid moves
instead of moved meshes. Each entry of `moves` is `(; components, map)`: the names of the
drawn and excluded components that share one rigid `map`, a `Frame` that takes each
chamber point `x` to `map.R * x + map.origin`. `aims` lists the new aim point of each beam
that aims in a moved frame. A renderer that holds the scene's triangles applies each map
to its components, so a drag needs no mesh from the session.
"""
function triad_moves(sess, parts::AbstractVector{PartSpec})
    ts, bt = sess.target, sess.beams
    maps = _moved_frames(ts, parts)
    moved = Dict{Symbol,Vector{Symbol}}()
    for t in (ts.target[], ts.ghost[])
        t === nothing && continue
        owner = _component_owners(t, ts.parts[])
        for c in t.components
            n = get(owner, c.name, :none)
            haskey(maps, n) && push!(get!(() -> Symbol[], moved, n), c.name)
        end
    end
    # Parts that move together share a map, so their components form one entry.
    moves = NamedTuple{(:components, :map),Tuple{Vector{Symbol},Frame}}[]
    for n in sort!(collect(keys(moved)))
        k = findfirst(m -> m.map == maps[n], moves)
        k === nothing ? push!(moves, (; components = copy(moved[n]), map = maps[n])) :
                        append!(moves[k].components, moved[n])
    end
    aims = Vec3[Vec3(to_chamber(maps[f], b.aim)) for (b, f) in zip(bt.beams[], bt.aim_frame[]) if haskey(maps, f)]
    return (; moves, aims)
end

"""
    triad_text(handle, amount, frame) -> String

Describe a placement-triad drag of `amount` on `handle` ([`TRIAD_HANDLES`](@ref)) in the
frame named `frame`, such as `"+2.5 mm along x in the hohlraum frame"`. The status line
and a renderer's readout during a drag both show this text.
"""
function triad_text(handle::Tuple{Symbol,Int}, amount, frame)
    kind, k = handle
    ax(j) = ("x", "y", "z")[mod1(j, 3)]
    fr = _frame_phrase(Symbol(frame))
    kind === :move && return @sprintf("%+g mm along %s in %s", amount, ax(k), fr)
    kind === :plane && return @sprintf("%+g mm along %s and %+g mm along %s in %s", amount[1], ax(k + 1),
                                       amount[2], ax(k + 2), fr)
    return @sprintf("%+g° about %s in %s", amount, ax(k), fr)
end
