# The model tree of parts and assemblies: an assembly is a part of kind `:assembly` (a
# named frame without geometry, placed and swept like a part), and each part's and
# assembly's `assembly` names the assembly it is a member of (`TOP_LEVEL`: none). The
# tree's editing commands keep the members where they are in the chamber. The analyses
# see the flattened components (`_target_components`) and never the tree.

"Whether part `p` is an assembly (an `:assembly` part, see [`PART_KINDS`](@ref))."
is_assembly(p) = p.kind === :assembly

"""
    assemblies(ts::TargetSetup) -> Vector{PartSpec}

The assemblies of a design (its `:assembly` parts), in the parts' order.
"""
assemblies(ts::TargetSetup) = PartSpec[p for p in ts.parts[] if is_assembly(p)]

"""
    check_tree(parts)

Throw `ArgumentError` unless the parts' memberships ([`PartSpec`](@ref)'s `assembly`)
form a tree: each names [`TOP_LEVEL`](@ref) or an assembly of `parts`, no assembly is
inside itself (at any depth), and no user frame is a member (frames stay in the Frames
folder).
"""
function check_tree(parts)
    kind = Dict{Symbol,Symbol}(p.name => p.kind for p in parts)
    parent = Dict{Symbol,Symbol}(p.name => p.assembly for p in parts)
    for p in parts
        a = p.assembly
        a === TOP_LEVEL && continue
        p.kind === :frame && throw(ArgumentError("$(p.name) is a user frame, and frames cannot belong to an assembly"))
        get(kind, a, nothing) === :assembly || throw(ArgumentError("$(p.name) belongs to the assembly $a, which does not exist"))
        seen = Set{Symbol}((p.name,))
        while a !== TOP_LEVEL
            a in seen && throw(ArgumentError("assembly $a is inside itself (through $(p.name))"))
            push!(seen, a)
            a = parent[a]
        end
    end
    return nothing
end

# Each part's place among its siblings in the tree: its index in the parts, an assembly's
# the least of its index and those of its members (at any depth), so an assembly is listed where
# its first member was.
function _tree_ranks(parts)
    rank = Dict{Symbol,Int}(p.name => i for (i, p) in enumerate(parts))
    parent = Dict{Symbol,Symbol}(p.name => p.assembly for p in parts)
    for (i, p) in enumerate(parts)
        a, n = p.assembly, 0
        while a !== TOP_LEVEL && haskey(rank, a) && n <= length(parts)
            rank[a] = min(rank[a], i)
            a, n = parent[a], n + 1
        end
    end
    return rank
end

"""
    assembly_children(parts, name = TOP_LEVEL) -> Vector{PartSpec}

The members of assembly `name` (with [`TOP_LEVEL`](@ref): the parts and assemblies in
none), user frames left out, in the tree's order: an assembly where its first member is
among the parts, the others in the parts' order.
"""
function assembly_children(parts, name::Symbol = TOP_LEVEL)
    rank = _tree_ranks(parts)
    kids = PartSpec[p for p in parts if p.assembly === name && p.kind !== :frame]
    return sort!(kids; by = p -> rank[p.name])
end

"""
    assembly_members(parts, name) -> Vector{Symbol}

Every part and assembly inside assembly `name`, at any depth, depth first in the tree's
order ([`assembly_children`](@ref)).
"""
function assembly_members(parts, name::Symbol)
    out = Symbol[]
    for p in assembly_children(parts, name)
        push!(out, p.name)
        is_assembly(p) && append!(out, assembly_members(parts, p.name))
    end
    return out
end

"""
    assembly_parts(parts, name) -> Vector{Symbol}

The parts with geometry inside assembly `name`, at any depth ([`assembly_members`](@ref)
without the assemblies), in the tree's order.
"""
assembly_parts(parts, name::Symbol) =
    Symbol[n for n in assembly_members(parts, name) if (k = findfirst(p -> p.name === n, parts); !is_assembly(parts[k]))]

"""
    assembly_frame(assembly::Symbol) -> Symbol

The frame a member of `assembly` is placed in by default: the frame of the assembly, or `:tcc`
at the top level ([`TOP_LEVEL`](@ref)).
"""
assembly_frame(a::Symbol) = a === TOP_LEVEL ? :tcc : a

# The assemblies `a` is inside, itself first, then its parent, … (none for TOP_LEVEL).
function _ancestors(parts, a::Symbol)
    out = Symbol[]
    while a !== TOP_LEVEL && !(a in out)
        push!(out, a)
        k = findfirst(p -> p.name === a, parts)
        k === nothing && break
        a = parts[k].assembly
    end
    return out
end

# `parts` with the parts and assemblies `names` moved into assembly `a`, where TOP_LEVEL
# moves them out of every assembly. A member placed in the frame of its old assembly, or in
# `:tcc` at the top level, is placed in the frame of the new assembly at its position in the
# chamber; `fr` holds the chamber frames (`part_frames`). A member placed in any other frame
# keeps its placement.
function _moved_into(parts::AbstractVector{PartSpec}, names, a::Symbol, fr::AbstractDict)
    out = copy(parts)
    if a !== TOP_LEVEL
        k = findfirst(p -> p.name === a, out)
        (k !== nothing && is_assembly(out[k])) || throw(ArgumentError("no assembly named $a"))
    end
    up = _ancestors(out, a)
    for n in names
        n = Symbol(n)
        k = findfirst(p -> p.name === n, out)
        k === nothing && throw(ArgumentError("no part or assembly named $n"))
        p = out[k]
        p.kind === :frame && throw(ArgumentError("$n is a user frame, and frames cannot belong to an assembly"))
        n in up && throw(ArgumentError(n === a ? "an assembly cannot be placed inside itself" :
                                       "$a is inside $n; an assembly cannot be placed inside itself"))
        p.assembly === a && continue
        q = p.frame === assembly_frame(p.assembly) ? _kept_in(p, assembly_frame(a), fr) : p
        out[k] = _with(q; assembly = a)
    end
    return out
end

# Run `f()`, an edit that returns whether it was committed; a rejected one (an
# `ArgumentError`) sets `error` and returns `false`.
function _tree_edit(f, ts::TargetSetup)
    try
        return f()
    catch err
        err isa ArgumentError || rethrow()
        ts.error[] = _errmsg(err)
        return false
    end
end

"""
    add_assembly!(ts::TargetSetup; name = nothing, members = [], parent = nothing) -> Bool

Add an assembly named `name` (default `assembly_1`, …) and put the parts and assemblies
named in `members` in it, at their current chamber positions
([`move_into_assembly!`](@ref)). The new assembly is a member of `parent`, which is an
assembly name or [`TOP_LEVEL`](@ref). By default, the parent is the assembly that all
members share, or the top level otherwise.

The assembly frame coincides with the parent frame, with the same origin and axes,
because it is placed in [`assembly_frame`](@ref)`(parent)` with zero offsets. Placing
the members in it therefore moves nothing. Afterward, the assembly frame is edited,
placed, and swept like any part frame ([`edit_part!`](@ref), [`set_part_frame!`](@ref),
and the placement steps). The function makes a single undoable edit. A rejected
assembly, such as an assembly with a taken name or a member that would contain itself, adds
nothing, sets `error`, and returns `false`.
"""
function add_assembly!(ts::TargetSetup; name = nothing, members = Symbol[], parent = nothing)
    _tree_edit(ts) do
        ps = ts.parts[]
        ms = Symbol[Symbol(m) for m in members]
        if parent === nothing
            owners = unique(p.assembly for p in ps if p.name in ms)
            par = length(owners) == 1 ? only(owners) : TOP_LEVEL
        else
            par = Symbol(parent)
        end
        nm = name === nothing ? _free_name(ts, :assembly) : Symbol(name)
        occursin(r"^[A-Za-z_][A-Za-z0-9_]*$", String(nm)) ||
            throw(ArgumentError("an assembly name must start with a letter and contain only letters, digits, and _"))
        new = [ps; PartSpec(:assembly; name = nm, frame = assembly_frame(par), assembly = par)]
        return _try_build!(ts; parts = _moved_into(new, ms, nm, part_frames(new)))
    end
end

"""
    move_into_assembly!(ts::TargetSetup, names, assembly::Symbol) -> Bool

Make the parts and assemblies `names` members of `assembly`, which is an assembly name,
or [`TOP_LEVEL`](@ref) to remove them from any assembly. They keep their chamber
positions, as with [`set_part_frame!`](@ref). A member placed in its old assembly frame,
or in TCC at the top level, is placed in the new assembly frame. A member placed in
another frame, such as a capsule in its hohlraum frame, keeps its placement. User frames
belong to no assembly, and an assembly cannot contain itself. Either case sets `error`
and returns `false`, as does any edit that the geometry rejects.
"""
move_into_assembly!(ts::TargetSetup, names, a::Symbol) =
    _tree_edit(() -> _try_build!(ts; parts = _moved_into(ts.parts[], names, a, part_frames(ts))), ts)

"""
    ungroup_assembly!(ts::TargetSetup, name::Symbol) -> Bool

Remove assembly `name` and keep its members: they become members of its parent, and
everything placed in its frame (its members by default) is placed in the parent's
([`assembly_frame`](@ref)), where it is in the chamber. Refused (with `error` set) while a
placement step refers to the assembly's frame; beams aimed in it keep their aims, held
in `:tcc` ([`follow_frames!`](@ref)).
"""
function ungroup_assembly!(ts::TargetSetup, name::Symbol)
    _tree_edit(ts) do
        ps = ts.parts[]
        k = part_index(ts, name)
        (k !== nothing && is_assembly(ps[k])) || throw(ArgumentError("no assembly named $name"))
        a = ps[k]
        refs = [q.name for q in ps if any(st -> name in Briareus.GUIAPI.step_references(st), q.steps)]
        isempty(refs) || throw(ArgumentError("a placement step of $(join(String.(refs), ", ")) refers to $name"))
        fr, into = part_frames(ts), assembly_frame(a.assembly)
        out = PartSpec[]
        for q in ps
            q === a && continue
            q.frame === name && (q = _kept_in(q, into, fr))
            q.assembly === name && (q = _with(q; assembly = a.assembly))
            push!(out, q)
        end
        return _try_build!(ts; parts = out)
    end
end
