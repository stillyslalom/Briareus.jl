# The functions in this file manage the observed, foil, and wall roles of parts and
# hohlraum pieces, find the components with each role, and fit a capsule to a CAD part.

"""
The roles that a part can take in the analyses. The part flags store the role, and the
part name carries none.

- `:none`: no role.
- `:observed`: the surface whose x-ray drive is analyzed (flag `observed`), one part at a
  time (see [`observed_name`](@ref)). It is a sphere or a flat face. A sphere is a
  capsule, with drive modes, a θ–φ map, and the capsule keep-out. A flat face is a
  rectangle or disk, such as a package face or an opacity sample, with a face map of
  its incident x-ray flux and flux statistics over the face (see
  [`observed_flat`](@ref)).
- `:foil`: a backlighter foil, either a flat part or a mesh. Any number of parts can be
  foils. The analyses use the active foil ([`active_foil`](@ref)) for spot statistics,
  map, objective, line of sight, and captured power.
- `:wall`: a re-emitting cavity surface, which sets the drive history's wall temperature
  and receives the beams in the clearance and TaLIS checks. Any number of parts can be
  walls (see [`wall_names`](@ref)).

The pieces of a hohlraum part have separate roles ([`PIECE_ROLES`](@ref),
[`set_piece_role!`](@ref)).
"""
const PART_ROLES = (:none, :observed, :foil, :wall)

const PART_ROLE_LABELS = Dict(:none => "None", :observed => "Observed (x-ray drive on a capsule or face)",
                              :foil => "Backlighter foil (spot uniformity)",
                              :wall => "Wall (re-emitting cavity surface)")

"Role of a part (one of [`PART_ROLES`](@ref)), from its flags."
part_role(p::PartSpec) = p.observed ? :observed : p.foil ? :foil : p.wall ? :wall : :none

"""
The roles that a hohlraum piece can take ([`set_piece_role!`](@ref)). `:none` sets no
role. `:observed` applies to a flat cap and gives the observed-surface face map and flux
statistics, as for a package face. `:wall` marks a re-emitting cavity wall, which sets
the wall temperature of the drive history and of its cavity. The foil role applies only
to parts.
"""
const PIECE_ROLES = (:none, :observed, :wall)

const PIECE_ROLE_LABELS = Dict(:none => "None", :observed => "Observed (x-ray drive: a flat face)",
                               :wall => "Wall (re-emitting cavity surface)")

"""
    piece_role(p::PartSpec, piece::Symbol) -> Symbol

Return the role, one of [`PIECE_ROLES`](@ref), of piece `piece` in hohlraum part `p`.
`piece` is a name from [`hohlraum_pieces`](@ref) without the prefix. The role is the one
set on the piece's model-tree row (`p.piece_roles`), or the default otherwise. The
default is `:wall` for the wall, each wall section, and the caps, and `:none` for the
entrance holes, lips, and windows.
"""
piece_role(p::PartSpec, piece::Symbol) = get(p.piece_roles, piece, _default_piece_role(p, piece))

_default_piece_role(p::PartSpec, piece::Symbol) =
    piece in (:cap_top, :cap_bottom) || piece in _wall_pieces(p) ? :wall : :none

# The pieces of hohlraum part `p` that are flat (the caps, which can be observed).
const _FLAT_PIECES = (:cap_top, :cap_bottom)

# The piece of hohlraum part `p` that holds the observed role (`nothing`: none). A role
# given to a piece the part no longer has (a cap of an end since opened) is held by
# nothing until the piece is back.
function _observed_piece(p::PartSpec)
    p.kind === :hohlraum || return nothing
    ps = hohlraum_pieces(p)
    for s in ps
        piece_role(p, s) === :observed && return s
    end
    return nothing
end

"""
    piece_roles(ts::TargetSetup, name::Symbol) -> Union{Nothing,NamedTuple}

The role of component `name` when it is a piece of a hohlraum part (`<part>_<piece>`):
`(; part, piece, role, roles)`, `role` the piece's ([`piece_role`](@ref)) and `roles`
those it can take ([`PIECE_ROLES`](@ref): an entrance hole, its lip or an open window is
an aperture and takes none; only a cap, flat, can be observed). `nothing` for any other
component.
"""
function piece_roles(ts::TargetSetup, name::Symbol)
    w = _hohlraum_piece(ts, name)
    w === nothing && return nothing
    p, s = w
    return (; part = p.name, piece = s, role = piece_role(p, s), roles = _piece_roles_allowed(p, s))
end

# The hohlraum part and piece (without the prefix) of component `name`, or `nothing`.
function _hohlraum_piece(ts::TargetSetup, name::Symbol)
    n = String(name)
    for p in ts.parts[]
        p.kind === :hohlraum || continue
        pre = String(p.name) * "_"
        startswith(n, pre) || continue
        s = Symbol(n[ncodeunits(pre)+1:end])
        s in hohlraum_pieces(p) && return (p, s)
    end
    return nothing
end

# The roles piece `s` of hohlraum part `p` can take.
function _piece_roles_allowed(p::PartSpec, s::Symbol)
    _piece_aperture(p, s) && return (:none,)
    return s in _FLAT_PIECES ? PIECE_ROLES : (:none, :wall)
end

# Whether piece `s` of hohlraum part `p` is an aperture: an entrance hole, its lip, an
# open window.
function _piece_aperture(p::PartSpec, s::Symbol)
    str = String(s)
    startswith(str, "leh_") && return true
    k = findfirst(i -> window_name(i) === s, eachindex(p.windows))
    return k !== nothing && p.windows[k].open
end

"""
    set_piece_role!(ts::TargetSetup, name::Symbol, role::Symbol) -> Bool

Give piece `name` of a hohlraum part (its component, `<part>_<piece>`) a separate role
(one of [`PIECE_ROLES`](@ref)) in place of its default ([`piece_role`](@ref)): a cap
`:observed` becomes the observed surface ([`observed_name`](@ref): a flat face, its face
map and flux statistics) and leaves the wall role, so its cavity's wall temperature
([`cavity_walls`](@ref)) no longer counts it; a wall section or a cap given `:none`
leaves the walls too; a closed window given `:wall` joins them. One observed surface at
a time: a part or piece that held it gives it up. The components (and so the target)
are unchanged. Saved with the session, and undone like any edit. A role the piece cannot
take (an aperture takes none; only a cap can be observed), or a component that is not a
hohlraum part's piece, sets `error` and returns `false`.
"""
function set_piece_role!(ts::TargetSetup, name::Symbol, role::Symbol)
    role in PIECE_ROLES || throw(ArgumentError("a piece's role must be one of $PIECE_ROLES"))
    w = _hohlraum_piece(ts, name)
    if w === nothing
        ts.error[] = "$name is not a piece of a hohlraum part: a part's role is set on the part"
        return false
    end
    p, s = w
    piece_role(p, s) === role && (ts.error[] = ""; return true)
    if !(role in _piece_roles_allowed(p, s))
        ts.error[] = _piece_aperture(p, s) ? "$name is a transparent aperture and cannot have a role" :
                     "only a flat cap can be the observed surface; $name is curved"
        return false
    end
    ps = copy(ts.parts[])
    role === :observed && _drop_observed!(ps)            # one observed surface at a time
    i = findfirst(q -> q.name === p.name, ps)
    q = ps[i]
    roles = copy(q.piece_roles)
    role === _default_piece_role(q, s) ? delete!(roles, s) : (roles[s] = role)
    ps[i] = _with(q; piece_roles = roles)
    # A CAD capsule that loses the observed role to the piece returns to its CAD surface.
    _capsule_changed(ts.parts[], ps) && return _try_build!(ts; parts = ps)
    ts.error[] = ""
    ts.parts[] = ps                                      # the geometry is unchanged
    return true
end

"""
    observed_flat(ts::TargetSetup) -> Bool

Whether the observed surface ([`observed_name`](@ref)) is a flat face (a rectangle or a
disk, a VisRad rectangle, a hohlraum part's cap) instead of a sphere: the drive then
maps its face and gives its flux's statistics over the face, and the capsule-only views
(modes, keep-out, the θ–φ map) have no capsule. Decided on the built target's elements of
the observed surface, by the rule the drive applies to the elements its scenario
observes (every element facing one way), so the two agree; `false` when the observed
surface is not in the calculations.
"""
function observed_flat(ts::TargetSetup)
    o = observed_name(ts)
    o === nothing && return false
    t = ts.target[]
    o in component_names(t) || return false
    return _flat_face(t, elements(t, o))
end

# Part kinds that take the observed role as a flat face (`set_part_role!`).
const _FLAT_OBSERVED = (:rectangle, :disk)

"""
    observed_name(ts::TargetSetup) -> Union{Symbol,Nothing}

Return the surface whose x-ray drive the analyses observe. These analyses include the
drive's modes and θ–φ map, capsule keep-out and summaries, drive history, retune, and
results export. The surface is the part with the observed role (`PartSpec.observed`, set
by [`set_part_role!`](@ref)), such as a starter's capsule. It can also be a hohlraum
piece given the role by [`set_piece_role!`](@ref), returned by its component name, such
as `<part>_cap_top`. The surface must be in the calculations, and the result is
`nothing` otherwise. Only one surface is observed at a time.
"""
function observed_name(ts::TargetSetup)
    ex = ts.excluded[]
    for p in ts.parts[]
        p.name in ex && continue
        p.observed && return p.name
        s = _observed_piece(p)
        s === nothing && continue
        n = piece_name(p.name, s)
        n in ex || return n
    end
    return nothing
end

"""
    wall_names(ts::TargetSetup) -> Vector{Symbol}

Return the re-emitting cavity walls in the calculations, in part order. These walls set
the drive history's wall temperature and receive the beams in the clearance and TaLIS
checks. The list contains each part with the role `:wall` and each hohlraum piece with
that role ([`piece_role`](@ref)). By default, a hohlraum part's wall pieces are its wall
and caps (`<part>_wall`, `<part>_cap_top`, `<part>_cap_bottom`), and an open end has no
cap. A piece given another role in the model tree leaves the list, but the checks still
treat the caps as hardware at the entrance-hole edges.
"""
function wall_names(ts::TargetSetup)
    ex = ts.excluded[]
    out = Symbol[]
    for p in ts.parts[]
        p.name in ex && continue
        p.wall && push!(out, p.name)
        p.kind === :hohlraum && append!(out, _hohlraum_walls(p))
    end
    return out
end

# Return the hohlraum pieces with the wall role (`piece_role`) in piece order. By default
# these are the wall, each wall section, and the existing caps.
_hohlraum_walls(p) = [piece_name(p.name, s) for s in hohlraum_pieces(p) if piece_role(p, s) === :wall]

"""
    default_cut(ts::TargetSetup) -> Set{Symbol}

Return the components that the cutaway cuts by default. These are the shell of each
hohlraum part, meaning the wall (each section of a profile) and the caps of ends that
are not open, regardless of piece roles. The entrance holes, lips, and windows are not
cut. A session's cutaway starts with this set and follows it through edits while the cut
components equal this default.
"""
function default_cut(ts::TargetSetup)
    out = Set{Symbol}()
    for p in ts.parts[]
        p.kind === :hohlraum || continue
        for s in hohlraum_pieces(p)
            (s in _wall_pieces(p) || s in (:cap_top, :cap_bottom)) && push!(out, piece_name(p.name, s))
        end
    end
    return out
end

"""
    cavity_walls(ts::TargetSetup) -> Vector{Pair{Symbol,Vector{Symbol}}}

The cavities of the design for the drive's per-cavity wall temperature: one per
hohlraum part in the calculations, in the parts' order, `part => its wall pieces` (the
pieces holding the wall role, [`piece_role`](@ref): by default its wall, each section of
it, and the caps it has, so a cap made the observed surface is not among them;
[`wall_names`](@ref) lists them all together). Parts that hold the wall role without being a hohlraum part (a shield, a
VisRad hohlraum) count in the drive history's wall temperature but do not form a
separate cavity. A cavity's walls are named piece by piece: every piece of a hohlraum part,
its entrance holes included, carries the part's name as `Component.part`.
"""
cavity_walls(ts::TargetSetup) =
    Pair{Symbol,Vector{Symbol}}[p.name => _hohlraum_walls(p) for p in ts.parts[]
                                if p.kind === :hohlraum && !(p.name in ts.excluded[])]

# Return the parts in the calculations that have the wall role and are not hohlraum parts,
# such as the pieces of a CAD assembly, in part order. The drive reports a wall temperature
# for each cavity that they bound (`_cad_cavities`).
_cad_walls(ts::TargetSetup) =
    Symbol[p.name for p in ts.parts[] if p.wall && p.kind !== :hohlraum && !(p.name in ts.excluded[])]

"""
    observed_cavity(ts::TargetSetup) -> Union{Symbol,Nothing}

The hohlraum part ([`cavity_walls`](@ref)) that holds the observed surface
([`observed_name`](@ref)): the first whose closed volume (its profile about its axis, ends
included, to 10⁻⁶ of its length) contains the observed part's area-weighted centroid in
the built target. A capsule at a hohlraum's center is in it; a shock-tube package's face
closing a halfraum's open end lies in that end's plane, so it is in that halfraum, and so
does an observed cap. `nothing` without an observed surface or when no cavity holds it.
"""
function observed_cavity(ts::TargetSetup)
    o = observed_name(ts)
    t = ts.target[]
    (o === nothing || t === nothing || !_has_part(t, o)) && return nothing
    c = Briareus.part_centroid(t, o)
    frames = part_frames(ts)
    for p in ts.parts[]
        (p.kind === :hohlraum && !(p.name in ts.excluded[]) && haskey(frames, p.name)) || continue
        q = to_frame(frames[p.name], c)
        L = _hohlraum_length(p)
        tol = 1e-6 * L
        abs(q[3]) <= L / 2 + tol && hypot(q[1], q[2]) <= _wall_radius_at(p, clamp(q[3], -L / 2, L / 2)) + tol &&
            return p.name
    end
    return nothing
end

"""
    foil_names(ts::TargetSetup) -> Vector{Symbol}

The backlighter foils of the design in the calculations: each part with the role
`:foil`, in the parts' order. Foils left out of the calculations are not listed.
"""
foil_names(ts::TargetSetup) = Symbol[p.name for p in ts.parts[] if p.foil && !(p.name in ts.excluded[])]

"""
    active_foil(ts::TargetSetup) -> Union{Symbol,Nothing}

Return the foil that the foil analyses use. These analyses are the foil objective, drive
spot statistics and foil map, and sweep line of sight and captured power. The
result is the foil chosen with [`set_active_foil!`](@ref) if it is still a foil in the
calculations, or the first of [`foil_names`](@ref) otherwise, or `nothing` without
foils. A part given the foil role when the design has no foil becomes the chosen foil.
"""
function active_foil(ts::TargetSetup)
    fs = foil_names(ts)
    isempty(fs) && return nothing
    a = ts.active_foil[]
    return a in fs ? a : first(fs)
end

"""
    set_active_foil!(ts::TargetSetup, name::Symbol) -> Bool

Make foil `name` (one of [`foil_names`](@ref)) the one the foil analyses take
([`active_foil`](@ref)). A name that is not a foil in the calculations sets `error` and
returns `false`. Saved with the session, and undone like any edit.
"""
function set_active_foil!(ts::TargetSetup, name::Symbol)
    if !(name in foil_names(ts))
        ts.error[] = "$name is not a backlighter foil in the calculations"
        return false
    end
    ts.error[] = ""
    ts.active_foil[] === name || (ts.active_foil[] = name)
    return true
end

"""
    foil_components(ts::TargetSetup, t = ts.target[]) -> Vector{Symbol}

Return the components of `t` that belong to a backlighter foil, active or not. These are
the components of each part with the foil role, and VisRad part components carry the
part name as a prefix. The clearance and TaLIS checks treat them as surfaces that
intercept the beams.
"""
foil_components(ts::TargetSetup, t::Target = ts.target[]) = _held_components(ts, t, p -> p.foil, ())

"""
    observed_components(ts::TargetSetup, t = ts.target[]) -> Vector{Symbol}
    wall_components(ts::TargetSetup, t = ts.target[]) -> Vector{Symbol}

The components of `t` that hold the observed role ([`observed_name`](@ref)) or the wall
role ([`wall_names`](@ref)): the components of the parts with the role (a VisRad part's
carry its name as a prefix) and, for the wall, each hohlraum part's wall and caps.
"""
function observed_components(ts::TargetSetup, t::Target = ts.target[])
    o = observed_name(ts)
    o === nothing && return Symbol[]
    part_index(ts, o) === nothing && return Symbol[c.name for c in t.components if c.name === o]   # a piece
    return _held_components(ts, t, p -> p.name === o, ())
end

wall_components(ts::TargetSetup, t::Target = ts.target[]) =
    _held_components(ts, t, p -> p.wall,
                     [n for p in ts.parts[] if p.kind === :hohlraum for n in _hohlraum_walls(p)])

# The components of `t` of the parts `holds(p)` selects (a VisRad part's carry its name as
# a prefix), and the components named `named` (a hohlraum part's walls).
function _held_components(ts::TargetSetup, t::Target, holds, named)
    fs = Set{Symbol}(p.name for p in ts.parts[] if holds(p))
    vr = Set{Symbol}(p.name for p in ts.parts[] if holds(p) && p.kind === :visrad)
    out = Symbol[]
    for c in t.components
        n = c.name
        if n in named || n in fs || c.part in fs || any(v -> startswith(String(n), String(v)), vr)
            push!(out, n)
        end
    end
    return out
end

# The default surfaces that intercept the beams in the clearance check (`lands_on`, which
# lists walls, the observed surface, and foils) and the surfaces that the TaLIS check
# excludes (`observed`), as part and component names of `t` (the checks list parts: the
# parts of the wall and observed components join them; the foils by component).
function _landing(ts::TargetSetup, t::Target = ts.target[])
    obs = _with_parts(t, observed_components(ts, t))
    # The caps of a hohlraum part hold the wall role for the drive, but the checks keep
    # them as hardware, since they are the edges of the entrance holes, as the caps of
    # the former template were.
    walls = filter(n -> !occursin(r"_cap_(top|bottom)$", String(n)) || !_piece_of_hohlraum(ts, n),
                   wall_components(ts, t))
    capture = unique!([_with_parts(t, walls); foil_components(ts, t)])
    return (; lands_on = unique!([capture; obs]), capture, observed = obs)
end

# Components `ns` of `t` and their parts; a piece of a part in pieces is listed by itself.
_with_parts(t::Target, ns) = unique!([ns; [c.part for c in t.components if c.name in ns && !_is_piece(c)]])

# Whether component `name` is a piece of one of the design's hohlraum parts.
_piece_of_hohlraum(ts::TargetSetup, name::Symbol) =
    any(p -> p.kind === :hohlraum && startswith(String(name), String(p.name) * "_"), ts.parts[])

# The walls' and the observed surface's components and parts, as sets.
_held_sets(ts::TargetSetup, t::Target = ts.target[]) =
    (; walls = Set(setdiff(_landing(ts, t).capture, foil_components(ts, t))),
     observed = Set(_with_parts(t, observed_components(ts, t))))

# The object kind a part stands for (the kind of a VisRad object).
function _part_shape(p::PartSpec)
    p.kind === :visrad || return p.kind
    k = _visrad_object(p.file, p.object).kind
    return k === :mesh ? :mesh : k
end

"""
    set_part_role!(ts::TargetSetup, i, role::Symbol; done = () -> nothing) -> Bool

Give part `i` a role in the analyses, one of [`PART_ROLES`](@ref). The part keeps its
name and its place in the model tree. Its components, and therefore the target, are
unchanged, except for a CAD part that gains or loses the observed role. A hohlraum part
cannot be assigned a role. Its pieces have separate roles, and the wall and caps have
the wall role by default (see [`set_piece_role!`](@ref)).

- `:foil` marks the part as a foil, which is a backlighter whose spot the foil objective
  makes uniform. It applies to a disk, rectangle, cylinder, or mesh, or to a VisRad
  object of one of these shapes. A cylinder is a curved foil, such as a band around the
  target. The part becomes the active foil ([`active_foil`](@ref)) when the design had
  none.
- `:observed` makes the part the observed surface ([`observed_name`](@ref)), and the
  previous observed part or piece loses the role. The observed surface is a sphere or a
  flat face. For a sphere, which is a capsule, the mode analysis and keep-out use its
  center and radius. A flat face is a one-sided rectangle or disk, or a VisRad rectangle
  ([`observed_flat`](@ref)). A CAD part, such as a capsule with its fill tube, also
  takes the role. The calculations then use the sphere fitted to its file facets
  ([`fit_sphere`](@ref)) as the part's component, with the target's capsule element
  size and the part's albedo and conversion. The part returns to its CAD surface when it
  loses the role.
- `:wall` marks a re-emitting cavity wall ([`wall_names`](@ref)) and applies to any
  surface except an aperture.
- `:none` clears the part's role.

A role that the part cannot take sets `error` and returns `false`. In a window
(`spawn[]`), a large CAD capsule is first fitted on a worker (see [`TargetSetup`](@ref)).
The result `true` then means that the fit is under way, and `done()` runs once the role
is set, or immediately when no fit is needed.
"""
function set_part_role!(ts::TargetSetup, i::Integer, role::Symbol; done = () -> nothing)
    _check_part_index(ts, i)
    role in PART_ROLES || throw(ArgumentError("a part's role must be one of $PART_ROLES"))
    p = ts.parts[][i]
    part_role(p) === role && (done(); return true)
    why = _role_refusal(p, role)
    why === nothing || (ts.error[] = why; return false)
    role === :observed && _part_shape(p) === :mesh && return _capsule_from_part!(ts, i; done)
    _commit_roles!(ts, [i], role) || return false
    done()
    return true
end

"""
    set_part_roles!(ts::TargetSetup, idx, role::Symbol) -> Bool

Give each part of `idx` the role `role` ([`set_part_role!`](@ref)) as one change of the
design. Any number of parts can have the roles `:none`, `:foil`, and `:wall`. One part at
a time has the observed role, so `:observed` with more than one part sets `error` and
returns `false`. When a part cannot take the role, no role changes, and `error` names the
part and the reason. For a single part, the call is [`set_part_role!`](@ref).
"""
function set_part_roles!(ts::TargetSetup, idx, role::Symbol)
    idx = unique!(collect(Int, idx))
    foreach(i -> _check_part_index(ts, i), idx)
    role in PART_ROLES || throw(ArgumentError("a part's role must be one of $PART_ROLES"))
    length(idx) == 1 && return set_part_role!(ts, idx[1], role)
    if role === :observed
        ts.error[] = "only one part can be observed: select one part to give it the observed role"
        return false
    end
    ps = ts.parts[]
    change = [i for i in idx if part_role(ps[i]) !== role]
    isempty(change) && (ts.error[] = ""; return true)
    refused = [(ps[i].name, why) for i in change for why in (_role_refusal(ps[i], role),) if why !== nothing]
    if !isempty(refused)
        n, why = refused[1]
        more = length(refused) > 1 ? " ($(counted(length(refused) - 1, "other part")) as well)" : ""
        ts.error[] = "no roles changed because $n cannot take that role$more: $why"
        return false
    end
    return _commit_roles!(ts, change, role)
end

# Return why part `p` cannot take `role`, or `nothing` when it can. A CAD mesh can take the
# observed role, which fits a sphere to it (`_capsule_from_part!`).
function _role_refusal(p::PartSpec, role::Symbol)
    role === :none && return nothing
    _no_geometry(p) && return "$(_kind_phrase(p.kind)) has no surface, so it cannot have a role"
    p.kind === :hohlraum &&
        return "hohlraum roles are assigned per piece (wall and caps default to Wall); " *
               "select a piece to change its role"
    shape = try
        _part_shape(p)
    catch err
        err isa ArgumentError || rethrow()
        return _errmsg(err)
    end
    if role === :observed
        shape === :sphere || shape === :mesh || shape in _FLAT_OBSERVED ||
            return "the observed surface must be a sphere, flat face (rectangle or disk), or CAD mesh with a fitted sphere"
        # (a two-sided face faces both ways: not a flat face, `observed_flat`)
        shape in _FLAT_OBSERVED && p.two_sided && return "the observed face must be one-sided; make the part one-sided first"
    end
    role === :foil && !(shape in (:rectangle, :disk, :cylinder, :mesh)) &&
        return "a backlighter foil must be a rectangle, disk, cylinder, or mesh"
    role === :wall && p.aperture && return "an aperture is transparent and cannot be a wall"
    return nothing
end

# Give the parts `idx` role `role` after `_role_refusal` accepted it for each. A part that
# gives up the observed role to one of them loses it, and the target is built again only
# when a CAD capsule gains or loses its fitted sphere.
function _commit_roles!(ts::TargetSetup, idx, role::Symbol)
    ps = copy(ts.parts[])
    role === :observed && _drop_observed!(ps)            # one observed surface at a time
    for i in idx
        ps[i] = _with(ps[i]; foil = role === :foil, observed = role === :observed, wall = role === :wall)
    end
    first_foil = role === :foil && active_foil(ts) === nothing
    if _capsule_changed(ts.parts[], ps)
        # A CAD capsule that loses the observed role returns to its CAD surface.
        _try_build!(ts; parts = ps) || return false
    else
        # The geometry is unchanged, so the parts are committed without building the target.
        ts.error[] = ""
        ts.parts[] = ps
    end
    first_foil && (ts.active_foil[] = ps[first(idx)].name)
    return true
end

# Return the parts of `ps` and the pieces (by component name) that have the observed role.
function _observed_holders(ps)
    out = Symbol[]
    for p in ps
        p.observed && push!(out, p.name)
        s = _observed_piece(p)
        s === nothing || push!(out, piece_name(p.name, s))
    end
    return out
end

# Return the status line for a role change of the parts or pieces `names` to the role
# labeled `label`, from the part list `old` to the current one. The line names the parts
# and their new role. It also reports a part or piece that lost the observed role to them,
# a CAD capsule that returns to its CAD surface, and a CAD part whose surface the
# calculations replace by a fitted sphere, with the sphere's radius and center.
function _role_change_text(ts::TargetSetup, old::AbstractVector, names, label::AbstractString)
    names = collect(Symbol, names)
    new = ts.parts[]
    who = length(names) > 3 ? counted(length(names), "part") : _and_list(String.(names))
    out = [who * ": " * lowercase(label)]
    fitted(ps) = Set(p.name for p in ps if _fitted_capsule(p))
    for n in setdiff(_observed_holders(old), _observed_holders(new), names)
        push!(out, n in fitted(old) && !(n in fitted(new)) ?
                   "$n lost the observed role and returns to its CAD surface" : "$n lost the observed role")
    end
    for n in intersect(names, setdiff(fitted(old), fitted(new)))
        push!(out, "$n returns to its CAD surface")
    end
    for n in setdiff(fitted(new), fitted(old))
        s = _fitted_sphere(ts, n)
        push!(out, s === nothing ? "a fitted sphere replaces the CAD surface of $n in the calculations" :
                   "a sphere of radius " * _coordinate_text(s.radius) * " mm fitted at " * point_text(s.center) *
                   " replaces the CAD surface of $n in the calculations")
    end
    return join(out, "; ")
end

# Join `xs` as a list in a sentence: "a", "a and b", or "a, b, and c".
_and_list(xs) = length(xs) <= 2 ? join(xs, " and ") : join(xs[1:end-1], ", ") * ", and " * xs[end]

# Return the sphere fitted to CAD capsule `name` (a `SphereSurface` in chamber
# coordinates), or `nothing` when the part has no fitted sphere. The fit is cached with
# the part's components, so this call does not fit the sphere again.
function _fitted_sphere(ts::TargetSetup, name::Symbol)
    i = part_index(ts, name)
    i === nothing && return nothing
    p = ts.parts[][i]
    _fitted_capsule(p) || return nothing
    cs = try
        part_components(p, ts.mesh[].h; frame = part_frames(ts)[name], capsule_h = ts.mesh[].capsule_h)
    catch err
        err isa ArgumentError || rethrow()
        return nothing
    end
    k = findfirst(c -> c.surface isa SphereSurface, cs)
    return k === nothing ? nothing : cs[k].surface
end

# Clear the observed role of every part of `ps` and of their pieces (in place; a piece
# returns to its default role).
function _drop_observed!(ps::Vector{PartSpec})
    for k in eachindex(ps)
        ps[k].observed && (ps[k] = _with(ps[k]; observed = false))
        r = ps[k].piece_roles
        any(==(:observed), values(r)) &&
            (ps[k] = _with(ps[k]; piece_roles = filter(kv -> last(kv) !== :observed, r)))
    end
    return ps
end

"""
    fit_sphere(points, weights = ones; inlier = 0.1) -> (center, radius)

A sphere through most of `points` (mm), weighted by `weights` (e.g. the surface area
each point stands for, so a finely tessellated fill tube does not outweigh the capsule
it is attached to): a sphere fitted to every point (weighted least squares, algebraic,
solved from the 4 × 4 normal equations about the weighted centroid),
then refitted to the points within 0.3, then four times within `inlier`, × its radius.
Robust to a minority of the weight off the sphere. A shell modeled with both faces
fits between them; the radius returned is the outer face's (the weighted 75th
percentile of the distances within 20% of the fit).
"""
function fit_sphere(points::AbstractVector, weights::AbstractVector = ones(length(points));
                    inlier::Real = 0.1)
    P = [Vec3(p...) for p in points]
    w = Float64.(weights)
    length(P) >= 4 && length(w) == length(P) && all(>=(0), w) && sum(w) > 0 ||
        throw(ArgumentError("a sphere needs at least four points with nonnegative weights"))
    m = sum(w .* P) / sum(w)
    c = m
    r = _weighted_quantile([norm(p - m) for p in P], w, 0.5)
    M, g = zeros(4, 4), zeros(4)
    for it in 1:6
        # every point first, then those near the sphere
        band = (it == 1 ? Inf : it == 2 ? 0.3 : Float64(inlier)) * r
        # |y|² = 2 d·y + (r² − |d|²) with y = p − m and d = c − m: linear in (d, k). The
        # weighted normal equations MᵀM x = Mᵀb are summed point by point (rows 2y, 1).
        fill!(M, 0.0)
        fill!(g, 0.0)
        n = 0
        for k in eachindex(P)
            (w[k] > 0 && abs(norm(P[k] - c) - r) <= band) || continue
            n += 1
            y = P[k] - m
            a = (2y[1], 2y[2], 2y[3], 1.0)
            q = dot(y, y)
            for j in 1:4
                g[j] += w[k] * a[j] * q
                for i in 1:4
                    M[i, j] += w[k] * a[i] * a[j]
                end
            end
        end
        n >= 4 || break
        # (pivoted, so points that fix no sphere, such as coplanar ones, give a finite answer)
        x = qr(M, ColumnNorm()) \ g
        d = Vec3(x[1], x[2], x[3])
        c = m + d
        r = sqrt(max(x[4] + dot(d, d), 0.0))
    end
    # a shell's inner and outer faces fit in between: take the outer one (the radiating
    # surface), the weighted 75th percentile of the distances near the sphere
    # (the fit under names assigned once: a closure over `c` or `r` would box them)
    cf, rf = c, r
    near = [k for k in eachindex(P) if abs(norm(P[k] - cf) - rf) <= 0.2rf]
    length(near) >= 4 || return cf, rf
    return cf, _weighted_quantile([norm(P[k] - cf) for k in near], w[near], 0.75)
end

# The value of `x` at fraction `q` of the total weight `w`, in the order of `x`.
function _weighted_quantile(x::AbstractVector, w::AbstractVector, q::Real)
    o = sortperm(x)
    cw = cumsum(w[o])
    return x[o[searchsortedfirst(cw, q * cw[end])]]
end

# Give CAD part `i` the observed role, with a sphere fitted to it in the calculations
# (`_apply_capsule!`). With `spawn[]`, a part of more than `BACKGROUND_TRIANGLES` facets is
# fitted on a worker first (`fitting`), which checks that the part has a sphere. The role
# is set when that fit is done, on the part as it is then. A part edited during the fit is
# fitted again, and a part removed during the fit is not assigned the role.
function _capsule_from_part!(ts::TargetSetup, i::Integer; done = () -> nothing)
    p = ts.parts[][i]
    mesh, frame = ts.mesh[], part_frames(ts)[p.name]
    cs = part_components(p, mesh.h; frame, raw = true)
    if ts.spawn[] && sum(c -> length(c.mesh.triangles), cs; init = 0) > BACKGROUND_TRIANGLES[]
        job = ts.fit_jobs[p.name] = get(ts.fit_jobs, p.name, 0) + 1
        _assign!(ts.fitting, union(ts.fitting[], (p.name,)))
        ts.error[] = ""
        deliver = ts.deliver[]
        # The worker stores the fitted component in the part cache, where the build reads it.
        q = _with(p; foil = false, observed = true, wall = false)
        fit = () -> part_components(q, mesh.h; frame, capsule_h = mesh.capsule_h)
        _run_job(() -> (out = _try_job(fit); deliver(() -> _capsule_fitted!(ts, p, job, out, done))), true)
        return true
    end
    ok = _apply_capsule!(ts, i)
    ok && done()
    return ok
end

# The sphere (center, radius) of a CAD capsule's components (raw facets in the chamber).
function _fit_capsule(cs, name)
    # each triangle's vertices weighted by a third of its area
    pts, wts = Vec3[], Float64[]
    for comp in cs, (a, b, d) in comp.mesh.triangles
        va, vb, vd = comp.mesh.vertices[a], comp.mesh.vertices[b], comp.mesh.vertices[d]
        A = norm(cross(vb - va, vd - va)) / 6
        push!(pts, va, vb, vd)
        append!(wts, (A, A, A))
    end
    c, r = fit_sphere(pts, wts)
    r > 0 || throw(ArgumentError("the sphere fit to $name failed"))
    return c, r
end

# A worker fitted the capsule to part `p` (job `job`): give it the role now.
function _capsule_fitted!(ts::TargetSetup, p::PartSpec, job::Integer, out, done = () -> nothing)
    get(ts.fit_jobs, p.name, 0) == job || return false       # asked again, or canceled
    delete!(ts.fit_jobs, p.name)
    ok = try
        i = findfirst(q -> q === p, ts.parts[])
        j = part_index(ts, p.name)
        if out.err !== nothing
            ts.error[] = _errmsg(out.err)
            false
        elseif i !== nothing
            _apply_capsule!(ts, i) && (done(); true)
        elseif j !== nothing                                  # edited meanwhile, so fit it again
            set_part_role!(ts, j, :observed; done)
        else
            ts.error[] = "$(p.name) was removed before its capsule sphere was fitted"
            false
        end
    catch err
        err isa ArgumentError || rethrow()
        ts.error[] = _errmsg(err)
        false
    end
    # the role is committed (its target building, or built) before the fit stops
    # holding the drive back, unless the part is being fitted again
    haskey(ts.fit_jobs, p.name) || _assign!(ts.fitting, setdiff(ts.fitting[], (p.name,)))
    return ok
end

# Drop the capsule fits in flight, as after an undo, session load, or window close.
function _cancel_fits!(ts::TargetSetup)
    empty!(ts.fit_jobs)
    _assign!(ts.fitting, Set{Symbol}())
    return ts
end

# Give CAD part `i` the observed role. The part keeps its name and its place in the model
# tree, and the target is built with the sphere fitted to it (`_capsule_components`).
function _apply_capsule!(ts::TargetSetup, i::Integer)
    ps = _drop_observed!(copy(ts.parts[]))
    ps[i] = _with(ps[i]; foil = false, observed = true, wall = false)
    return _try_build!(ts; parts = ps)
end

# Whether a CAD capsule gains or loses its fitted sphere between the part lists `old` and
# `new`, which contain the same parts in the same order. The target is then built again.
_capsule_changed(old, new) = any(k -> _fitted_capsule(old[k]) != _fitted_capsule(new[k]), eachindex(new))
