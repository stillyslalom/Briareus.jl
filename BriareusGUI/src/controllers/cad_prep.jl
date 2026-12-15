# This file covers the guided preparation of a target imported from CAD: splitting its
# parts into connected pieces, suggesting roles from the geometry, and fitting curved
# surfaces to the parts that take a role.

"""
Steps of the guided preparation of a CAD target ([`cad_prep_rows`](@ref),
[`split_cad_part!`](@ref), [`suggest_cad_roles`](@ref), [`apply_cad_roles!`](@ref),
[`curvature_preview`](@ref)).

- `:split`: list the CAD mesh parts, and split each STL part into its connected pieces.
- `:detect`: detect cavities, capsules, foils, and hardware, and assign the roles that the
  user confirms.
- `:preview`: preview the curved surfaces fitted to the parts that have a role.
"""
const CAD_PREP_STEPS = (:split, :detect, :preview)

const CAD_PREP_LABELS = Dict(:split => "1. Orient and split", :detect => "2. Detect and assign roles",
                             :preview => "3. Preview curvature fits")

"""
    cad_prep_rows(ts::TargetSetup) -> Vector{NamedTuple}

Return one row `(; index, name, source, file, facets, pieces)` per CAD mesh part of the
design. These parts are the STL parts (kind `:mesh`, `source = :stl`) and the CAD meshes
of an imported VisRad workspace (`source = :visrad`). The row gives the part index, name,
source file, and facet count. `pieces` is the number of connected pieces
(`Briareus.connected_pieces`, with vertices welded), which [`split_cad_part!`](@ref)
separates. A VisRad CAD object often contains several bodies, such as two halfraums and
the package between them, so its pieces are counted in the same way. As in meshing
(`Briareus.orient_mesh`), the facets of each part face out of a closed solid, or toward
the target center for an open sheet. A part that cannot be loaded gives
`facets = pieces = 0`.
"""
function cad_prep_rows(ts::TargetSetup)
    out = NamedTuple{(:index, :name, :source, :file, :facets, :pieces),Tuple{Int,Symbol,Symbol,String,Int,Int}}[]
    for (i, p) in enumerate(ts.parts[])
        p.kind in (:mesh, :visrad) || continue
        n, k = try
            if p.kind === :visrad
                o = _visrad_object(p.file, p.object)
                o.kind === :mesh || continue
                o.mesh === nothing ? (0, 0) :
                    (npatches(o.mesh), occursin('#', p.object) ? 1 : length(_visrad_pieces(p.file, o)))
            else
                m = _stl_facets(p.file, p.object, p.values[:scale])
                occursin('#', p.object) ? (npatches(m), 1) : (npatches(m), length(_stl_pieces(p.file, p.object, m)))
            end
        catch err
            err isa ArgumentError || err isa SystemError || rethrow()
            (0, 0)
        end
        push!(out, (; index = i, name = p.name, source = p.kind === :mesh ? :stl : :visrad,
                    file = basename(p.file), facets = n, pieces = k))
    end
    return out
end

"""
    split_cad_part!(ts::TargetSetup, i) -> Bool

Replace CAD part `i`, an STL part or a VisRad CAD mesh, by one part per connected piece
of its facets, as a multi-body CAD export would give them. Each piece is named
`<part>_<k>` (made unique) and has the placement, size, scale, materials, and flags of
the part. The pieces become members of a new assembly that is named after the part and
placed in the part's assembly. A piece has no role, so assign roles afterward
([`apply_cad_roles!`](@ref)). The pieces of a part excluded from the calculations are
excluded too. A part of one piece, a part that other parts are placed in, and a split
that the geometry rejects leave the design unchanged, set `error`, and return `false`.
"""
function split_cad_part!(ts::TargetSetup, i::Integer)
    _check_part_index(ts, i)
    ps = ts.parts[]
    p = ps[i]
    try
        cad = p.kind === :mesh || (p.kind === :visrad && _visrad_object(p.file, p.object).kind === :mesh)
        cad || throw(ArgumentError("only CAD parts (STL files and VisRad CAD meshes) can be split into pieces"))
        occursin('#', p.object) && throw(ArgumentError("$(p.name) is already a single piece"))
        ownedby(f) = Symbol(first(split(String(f), '.'; limit = 2))) === p.name     # a piece frame's part
        any(q -> q !== p && (ownedby(q.frame) || any(st -> any(ownedby, Briareus.GUIAPI.step_references(st)), q.steps)), ps) &&
            throw(ArgumentError("other parts are placed in $(p.name); move them to another parent frame first"))
        n = if p.kind === :mesh
            length(_stl_pieces(p.file, p.object, _stl_facets(p.file, p.object, p.values[:scale])))
        else
            length(_visrad_pieces(p.file, _visrad_object(p.file, p.object)))
        end
        n > 1 || throw(ArgumentError("$(p.name) is a single connected piece and cannot be split"))
        taken = setdiff(union(Set(all_component_names(ts)), (q.name for q in ps), keys(part_frames(ts))),
                        (p.name,))
        asm = p.name
        push!(taken, asm)
        pieces = [_with(p; name = _free_identifier(string(p.name, "_", k), taken, "piece"),
                        object = string(p.object, "#", k), assembly = asm,
                        foil = false, observed = false, wall = false) for k in 1:n]
        new = vcat(ps[1:i-1], pieces, ps[i+1:end],
                   [PartSpec(:assembly; name = asm, frame = assembly_frame(p.assembly), assembly = p.assembly)])
        ex = ts.excluded[]
        p.name in ex || return _try_build!(ts; parts = new)
        return _try_build!(ts; parts = new, excluded = union(setdiff(ex, (p.name,)), (q.name for q in pieces)))
    catch err
        err isa ArgumentError || rethrow()
        ts.error[] = _errmsg(err)
        return false
    end
end

"""
    suggest_cad_roles(sess::DesignSession; kwargs...) -> (; rows, cavities, text)

Return the roles that the target geometry suggests for the parts of the design
(`Briareus.cad_roles`, with its keywords). Cavity detection searches from target chamber
center and from the center of each enclosing part. The aim points of the enabled beams
are the evidence for a foil: a sheet is suggested as a foil only when a beam aims at it.
A design without enabled beams has no such evidence, so every sheet is then suggested as
a foil, and its row is unchecked.

`rows` has one row per part, `(; index, name, role, kind, cavity, current, aims, checked,
tip)`, without the hohlraum parts, whose pieces have the roles.

- `role`: the suggested role, one of [`PART_ROLES`](@ref).
- `kind`: the shape kind (`:capsule`, `:holder`, `:film`, `:wall`, `:patch`, `:leh`,
  `:sheet`, `:solid`, or `:hardware`).
- `cavity`: the index of the cavity that the part bounds, or that a patch or an
  entrance-hole edge belongs to. It is 0 for a part outside every cavity.
- `current`: the part's role now.
- `aims`: the number of enabled beams that aim at a sheet.
- `checked`: whether the suggestion is unambiguous and differs from the current state.
  This is the case for the only capsule of the target, walls and patches of a cavity
  found from target chamber center, sheets that a beam aims at, and films without the
  translucent-film setting.
- `tip`: a one-line explanation of the suggestion.

For a film, such as a capsule tent, `suggest_cad_roles` suggests the role `:none`
together with the translucent-film setting. Assigning the row applies that setting to
the part ([`apply_cad_roles!`](@ref)).

`text` lists the cavities.
"""
function suggest_cad_roles(sess::DesignSession; kwargs...)
    ts = sess.target
    t = ts.target[]
    bt = sess.beams
    aimed = [b.aim for (b, on) in zip(bt.beams[], bt.enabled[]) if on && b.power > 0]
    aims = isempty(aimed) ? nothing : aimed
    r = cad_roles(t; aims, kwargs...)
    found = [x for x in r.parts if (i = part_index(ts, x.part); i !== nothing && ts.parts[][i].kind !== :hohlraum)]
    ncapsules = count(x -> x.kind === :capsule, found)
    rows = map(found) do x
        i = part_index(ts, x.part)
        current = part_role(ts.parts[][i])
        central = x.cavity > 0 && norm(r.cavities[x.cavity].center) < 1e-9 * t.scale
        film = x.kind === :film
        sure = x.kind === :capsule ? ncapsules == 1 : x.role === :wall ? central :
               film ? !(x.part in sess.drive.films[]) : x.role === :foil && x.aims > 0
        tip = _cad_role_tip(x, ncapsules, central, aims !== nothing)
        (; index = i, name = x.part, x.role, x.kind, x.cavity, current, x.aims,
         checked = sure && (film || x.role !== current), tip)
    end
    io = IOBuffer()
    if isempty(r.cavities)
        print(io, "No cavity found.")
    else
        for (k, c) in enumerate(r.cavities)
            k > 1 && println(io)
            @printf(io, "Cavity %d at %s, %.0f%% enclosed: %s", k, point_text(c.center), 100 * c.enclosed,
                    join(c.walls, ", "))
        end
    end
    return (; rows, r.cavities, text = String(take!(io)))
end

# Return the one-line explanation of the role suggested for row `x` of `cad_roles`.
# `ncapsules` is the number of capsules found, `central` is whether the part bounds a
# cavity found from target chamber center, and `beams` is whether enabled beams were
# checked for aim points on the sheets.
function _cad_role_tip(x, ncapsules::Integer, central::Bool, beams::Bool)
    if x.kind === :capsule
        ncapsules == 1 && return "Closed, nearly spherical shell; suggested as the observed capsule"
        return "One of $ncapsules nearly spherical shells; only one part can be observed, so check the capsule row"
    elseif x.kind === :holder
        return "Closed shell around the capsule (such as a tent or holder); no role suggested"
    elseif x.kind === :film
        return "Thin closed shell around the capsule (such as a tent); suggested as a translucent film"
    elseif x.kind === :patch
        central && return "Set into the wall of cavity $(x.cavity) (such as a window or plug); suggested as a wall"
        return "Set into the wall of cavity $(x.cavity), detected from a part center; confirm whether it is a wall"
    elseif x.kind === :leh
        return "Borders an entrance hole of cavity $(x.cavity); checked as an entrance-hole edge (no role suggested)"
    elseif x.role === :wall
        central && return "Bounds cavity $(x.cavity) surrounding target chamber center; suggested as a wall"
        return "Bounds cavity $(x.cavity), detected from a part center; confirm whether it is a cavity wall"
    elseif x.kind === :sheet
        x.aims > 0 && return "Thin sheet with $(counted(x.aims, "beam aim point")); suggested as a backlighter foil"
        beams || return "Thin sheet; suggested as a backlighter foil (unconfirmed without enabled beams)"
        return "Thin sheet without beam aim points; no role suggested"
    elseif x.kind === :wall
        return "Encloses its center without bounding a cavity; no role suggested"
    elseif x.kind === :solid
        return "Solid part; no role suggested"
    end
    return "Hardware that does not bound a cavity; no role suggested"
end

"""
    apply_cad_roles!(sess::DesignSession, rows = suggest_cad_roles(sess).rows) -> Vector{String}

Assign each part in `rows` the role in its `role` field ([`set_part_role!`](@ref)). The
observed role is assigned last, because only one part can have it. A CAD part with the
observed role retains its name, and the calculations use a sphere fitted to it
([`fit_sphere`](@ref)). When several rows request the observed role, `apply_cad_roles!`
skips those rows and applies the others. The return value has one line for each part
whose role is unchanged, with the reason, and a failed row does not undo the other rows.

For a row of kind `:film` with the role `:none`, `apply_cad_roles!` applies the
translucent-film setting to the part ([`set_cavity!`](@ref)), so the beams pass through
it. When the rows have no `kind` field, `apply_cad_roles!` runs `suggest_cad_roles` to
identify the films.
"""
function apply_cad_roles!(sess::DesignSession, rows = suggest_cad_roles(sess).rows)
    ts = sess.target
    failed = String[]
    plain = [x.name for x in rows if x.role === :none]
    if !isempty(plain)
        kinds = all(x -> hasproperty(x, :kind), rows) ? rows : suggest_cad_roles(sess).rows
        films = [x.name for x in kinds if x.kind === :film && x.name in plain]
        dr = sess.drive
        isempty(setdiff(films, dr.films[])) || set_cavity!(dr, dr.cavity[]; films = union(dr.films[], films))
    end
    seen = [x.name for x in rows if x.role === :observed]
    if length(seen) > 1
        push!(failed, "only one part can be observed, so " * _and_list(string.(seen)) * " remained unchanged")
        rows = [x for x in rows if x.role !== :observed]
    end
    for x in sort(collect(rows); by = x -> x.role === :observed)
        i = part_index(ts, x.name)
        i === nothing && continue
        part_role(ts.parts[][i]) === x.role && continue
        set_part_role!(ts, i, x.role) || push!(failed, string(x.name, ": ", ts.error[]))
    end
    return failed
end

"""
    curvature_preview(sess::DesignSession; roles = (:observed, :foil, :wall)) -> Vector{NamedTuple}

The curved surfaces of the parts of the target with one of `roles`, as the drive fits
them ([`FIT_CAD`](@ref): `Briareus.curved_components` on the file facets of each CAD part,
whose vertices lie on the true surfaces): one row `(; part, cylinders, cones, spheres,
tori, flat)` per part, the count of each kind of curved piece (a sphere or cylinder part
is one piece of its kind) and the share of the area of the part left flat.
"""
function curvature_preview(sess::DesignSession; roles = (:observed, :foil, :wall))
    ts = sess.target
    t = ts.target[]
    ps = [p for p in ts.parts[] if part_role(p) in roles]
    named = Set(p.name for p in ps)
    refs = filter(kv -> first(kv) in named, _fit_references(t, ts.mesh[], ts.parts[]))
    tf, _ = _fitted_target(t, refs)
    out = NamedTuple{(:part, :cylinders, :cones, :spheres, :tori, :flat),Tuple{Symbol,Int,Int,Int,Int,Float64}}[]
    for n in unique(c.part for c in tf.components if c.part in named && c.kind !== :aperture)
        cs = [c for c in tf.components if c.part === n && c.kind !== :aperture]
        kinds = [c.surface for c in cs]
        area = [sum(_mesh_areas(c.mesh)) for c in cs]
        flat = sum(area[k] for k in eachindex(cs) if kinds[k] === nothing; init = 0.0)
        push!(out, (; part = n, cylinders = count(s -> s isa CylinderSurface, kinds),
                    cones = count(s -> s isa ConeSurface, kinds), spheres = count(s -> s isa SphereSurface, kinds),
                    tori = count(s -> s isa TorusSurface, kinds), flat = flat / max(sum(area), eps())))
    end
    return out
end

# The area of each triangle of a mesh.
_mesh_areas(m::Mesh) = [norm(cross(m.vertices[b] - m.vertices[a], m.vertices[c] - m.vertices[a])) / 2
                        for (a, b, c) in m.triangles]
