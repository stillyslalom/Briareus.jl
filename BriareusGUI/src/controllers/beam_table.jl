# The beam table contains a facility preset or an imported beam table. Its beams are
# gathered in groups, which correspond to VisRad clusters: the cones by default, or any named
# set such as "backlighter". The beams are edited per group, quad, or beam, or as any set of
# beams. Edits go through `GroupPointing` with only the edited field, so a group edit sets
# that field on every member and leaves the other fields unchanged. NIF quads can be split
# into their four beams and merged back.

# The NIF cone aims are unsourced examples (research notes, "Example NIF cone pointing:
# unsourced (2026-10-27)").
"""
The beam presets are the following.

- `:nif_quads` — the 48 NIF indirect-drive quads (`nif_quads`, 8 TW each), pointed at
  the illustrative cone (r, z) aims of `examples/nif_hohlraum.jl`, which are an example
  and not a shot pointing;
- `:nif_beams` — all 192 NIF beams (`nif_beams`, 2 TW each), same cone pointing;
- `:omega_hohlraum` — the 40 OMEGA hohlraum beams (cones 1–3, `omega_beams`, 0.5 TW),
  aimed at the centers of the entrance holes (TCC without a hohlraum);
- `:omega_backlighter` — the 60-port OMEGA set reduced to the beams that reach the
  driven face of a foil target from at least 20° off the foil axis, aimed at the foil
  center (0.4 TW, SG4 spots), as in `examples/backlighter.jl`; in the active foil's frame,
  so they follow the foil.

The hohlraum presets aim in the frames of the entrance holes, upper beams in the hole
facing up and lower beams in the one facing down, so they follow the hohlraum parts
([`preset_pointing`](@ref)).
"""
const BEAM_PRESETS = (:nif_quads, :nif_beams, :omega_hohlraum, :omega_backlighter)

const PRESET_LABELS = Dict(:nif_quads => "NIF quads (48)", :nif_beams => "NIF beams (192)",
                           :omega_hohlraum => "OMEGA hohlraum (40)",
                           :omega_backlighter => "OMEGA backlighter", :custom => "Imported table")

"""
The supported facilities are `:nif`, `:omega`, `:omega_ep`, and `:custom` (another
facility, or none). The facility determines the offered presets
([`FACILITY_PRESETS`](@ref)), listed diagnostics, and applicable checks; the TaLIS
target-configuration rules apply to NIF only. OMEGA EP port geometry is not built in, so
its beams come from a beam table or a VisRad file.
"""
const FACILITIES = (:nif, :omega, :omega_ep, :custom)

const FACILITY_LABELS = Dict(:nif => "NIF", :omega => "OMEGA", :omega_ep => "OMEGA EP",
                             :custom => "Other")

"Beam presets of each facility (the first is the default)."
const FACILITY_PRESETS = Dict(:nif => (:nif_quads, :nif_beams),
                              :omega => (:omega_hohlraum, :omega_backlighter),
                              :omega_ep => (), :custom => ())

"The facility of a preset (`nothing` for `:custom`)."
function facility_of(preset::Symbol)
    for (f, ps) in FACILITY_PRESETS
        preset in ps && return f
    end
    return nothing
end

"Row groupings of the beam table: per group (`:group`, see `BeamTable`'s `cluster`), per `:quad`, per `:beam`."
const BEAM_GROUPINGS = (:group, :quad, :beam)

"Editable beam-table columns (`GroupPointing` fields): aim z, r, tangential offset, defocus (mm), power (TW)."
const BEAM_FIELDS = (:z, :r, :phi, :defocus, :power)

# Labels of the beam fields and aim coordinates in messages, as the beam pages show them.
const _BEAM_FIELD_LABELS = Dict(:z => "z", :r => "r", :phi => "φ", :defocus => "defocus", :power => "power",
                                :aim_x => "aim x", :aim_y => "aim y", :aim_z => "aim z")

# Illustrative NIF cone pointing (r toward the port azimuth, z; mm) used by
# examples/nif_hohlraum.jl for a 10.1 mm hohlraum: an example with no published source
# (research notes, "Example NIF cone pointing: unsourced (2026-10-27)").
const NIF_CONE_POINTING = Dict(:inner23 => (-1.09, 3.09), :inner30 => (-0.60, 3.63),
                               :outer44 => (0.0, 5.20), :outer50 => (0.0, 5.01))

# NIF cone pointing (r, z; mm) for the frustraum starter at TCC
# (`starter_parts(:frustraum)`). It is an engineering default derived from
# NIF_CONE_POINTING; no published pointing exists for it (research notes, "Frustraum cone
# pointing: derived"; the tutorial docs/literate/frustum_pointing.jl). The spot centroid
# of each cone lies at the fractional wall height of the cylinder pointing where the
# entrance hole allows it, with its aim at the axial distance of the cylinder aim from the
# hole. The inner cones and the 44.5° cone stop where their clearance from the rim of the
# hole falls to the smallest clearance of the cylinder pointing (0.066 mm).
const FRUSTRAUM_CONE_POINTING = Dict(:inner23 => (-1.09, 4.16), :inner30 => (-1.16, 4.70),
                                     :outer44 => (-0.25, 6.27), :outer50 => (-0.07, 6.08))

"""
    BeamTable(beams = Beam{Float64}[]; preset = :custom)

The beam table has these fields.

- `beams`: every beam in the table, in table order.
- `enabled`: one flag per beam. Disabled beams are kept but deliver no power.
- `cluster`: each beam's group name, like a VisRad beam cluster, which is the beam's cone
  `group` by default. Group edits, `:group` rows, and the optimizer's per-group
  parameters use the cluster, while the beam `group` field stays the cone for the
  laser–plasma models.
- `preset`: one of [`BEAM_PRESETS`](@ref), or `:custom` for an imported or scripted
  table.
- `by`: the row grouping, one of [`BEAM_GROUPINGS`](@ref).
- `path`: the last imported or exported file.
- `error`: the last rejected edit.
- `warnings`: warnings from the last VisRad import, such as unmatched beams or port-angle
  mismatches.
- `facility`: one of [`FACILITIES`](@ref), set by a preset or with
  [`set_facility!`](@ref).
- `aim_frame`: per beam, the named frame that contains its aim. It is `:tcc`, a part
  frame, or a piece frame; see [`set_aim_frame!`](@ref).
- `aim_local`: each aim's coordinates in that frame.
- `frames`: the design frames that the local aims refer to ([`part_frames`](@ref)), kept
  current by [`follow_frames!`](@ref).
- `unconverted`: per beam, whether its unconverted 1ω and 2ω light enters the
  calculations. This flag is design state, saved and undone, and the drive combines it
  with the unconverted ratios; see [`set_participation!`](@ref).

Every beam keeps `aim ≈ to_chamber(frames[aim_frame], aim_local)`, within round-off, and
exactly after a frame moved, when [`follow_frames!`](@ref) sets the aims from the local
coordinates. Every write of the beams goes through one path, which re-expresses the aims
that changed in their frames, so a later move of a frame carries them along.
"""
struct BeamTable
    beams::Observable{Vector{Beam{Float64}}}
    enabled::Observable{Vector{Bool}}
    cluster::Observable{Vector{Symbol}}
    preset::Observable{Symbol}
    by::Observable{Symbol}
    path::Observable{String}
    error::Observable{String}
    warnings::Observable{Vector{String}}
    facility::Observable{Symbol}
    aim_frame::Observable{Vector{Symbol}}
    aim_local::Base.RefValue{Vector{Vec3}}
    frames::Base.RefValue{Dict{Symbol,Frame}}
    unconverted::Observable{Vector{NTuple{2,Bool}}}
end

function BeamTable(beams::AbstractVector = Beam{Float64}[]; preset::Symbol = :custom,
                   frames::AbstractDict = Dict(:tcc => CHAMBER), aim_frame = :tcc)
    bs = Beam{Float64}[_float_beam(b) for b in beams]
    fr = Dict{Symbol,Frame}(frames)
    haskey(fr, :tcc) || (fr[:tcc] = CHAMBER)
    af = aim_frame isa Symbol ? fill(aim_frame, length(bs)) : collect(Symbol, aim_frame)
    bt = BeamTable(Observable(Beam{Float64}[]), Observable(fill(true, length(bs))),
                   Observable(Symbol[b.group for b in bs]), Observable(preset),
                   Observable(:group), Observable(""), Observable(""), Observable(String[]),
                   Observable(something(facility_of(preset), :custom)),
                   Observable(Symbol[]), Ref(Vec3[]), Ref(fr),
                   Observable(fill((false, false), length(bs))))
    _set_aims!(bt, bs; aim_frame = af)
    return bt
end

# The chamber frame named `name` that the table's local aims refer to.
function _table_frame(bt::BeamTable, name::Symbol)
    F = get(bt.frames[], name, nothing)
    F === nothing && throw(ArgumentError("no frame named $name to aim in"))
    return F
end

# The one path that writes the table's beams: `bs` with each beam's aim frame
# (`aim_frame`) and local aim, `aim_local` when given (the caller's exact coordinates,
# `follow_frames!`), otherwise each aim that changed (or whose frame did) re-expressed in
# its frame and the others' kept. `force` notifies the beams' observers even when the
# beams are equal. Keeps `aim ≈ to_chamber(frame, aim_local)` for every beam.
function _set_aims!(bt::BeamTable, beams::AbstractVector; aim_frame::AbstractVector = bt.aim_frame[],
                    aim_local = nothing, force::Bool = false)
    bs = Beam{Float64}[_float_beam(b) for b in beams]
    length(aim_frame) == length(bs) || throw(DimensionMismatch("one aim frame per beam"))
    af = collect(Symbol, aim_frame)
    old, oldf, oldl = bt.beams[], bt.aim_frame[], bt.aim_local[]
    same = length(old) == length(bs) == length(oldf) == length(oldl)
    loc = if aim_local !== nothing
        length(aim_local) == length(bs) || throw(DimensionMismatch("one local aim per beam"))
        Vec3[Vec3(a...) for a in aim_local]
    else
        Vec3[same && old[i].aim == bs[i].aim && oldf[i] === af[i] ? oldl[i] :
             Vec3(to_frame(_table_frame(bt, af[i]), bs[i].aim)) for i in eachindex(bs)]
    end
    bt.aim_local[] = loc
    fchanged = af != oldf
    fchanged && (bt.aim_frame.val = af)
    (force || bs != old) && (bt.beams[] = bs)
    fchanged && notify(bt.aim_frame)
    return bt
end

_float_beam(b::Beam{Float64}) = b
_float_beam(b::Beam) = remake(b; aim = Float64.(b.aim), power = Float64(b.power),
                              defocus = Float64(b.defocus),
                              spot = with_axes(b.spot, Float64(b.spot.a), Float64(b.spot.b)),
                              dlambda = Float64(b.dlambda))

"The presets that drive hohlraums: their beams aim in the entrance holes' frames ([`preset_pointing`](@ref))."
const HOHLRAUM_PRESETS = (:nif_quads, :nif_beams, :omega_hohlraum)

"""
    preset_beams(preset; target = nothing) -> Vector{Beam}

The beams of a [`BEAM_PRESETS`](@ref) entry, pointed for the design `target` (a
[`TargetSetup`](@ref), or `nothing` for none): the beams of [`preset_pointing`](@ref).
"""
preset_beams(preset::Symbol; target = nothing) = preset_pointing(preset; target).beams

"""
    preset_pointing(preset; target = nothing) -> (; beams, aim_frame, enabled)

The beams of a [`BEAM_PRESETS`](@ref) entry pointed for the design `target` (a
[`TargetSetup`](@ref), or `nothing` for none), the frame each one aims in, and which are
enabled.

- The hohlraum presets ([`HOHLRAUM_PRESETS`](@ref)) aim in the entrance holes' frames
  ([`facing_lehs`](@ref)). Upper-hemisphere beams (port θ < 90°) aim in the frame of the
  entrance hole that faces up, and lower-hemisphere beams aim in the frame of the hole
  that faces down, so moving a hohlraum part carries its beams. The NIF beams keep the
  offsets of the example cone pointing (`NIF_CONE_POINTING`, set for the 10.1 mm
  default) from the default hohlraum part's entrance holes at TCC, and the OMEGA beams
  aim at the hole centers. For
  the default hohlraum part at TCC the aims are identical to those of the cone pointing. In
  the holes of a frustraum part the NIF beams keep instead the offsets of the frustraum
  pointing (`FRUSTRAUM_CONE_POINTING`, derived for the frustraum starter: each cone's
  spot at the cylinder pointing's fractional wall height where the hole allows it) from
  the starter's holes at TCC.
  When the target has an entrance hole facing one hemisphere only (the opacity halfraum),
  the other hemisphere's beams are disabled and aim as without a hohlraum. Without any
  entrance hole every beam aims in `:tcc`: the NIF beams at the cone pointing, the OMEGA
  beams at TCC.
- `:omega_backlighter` aims every beam at the center of the active foil
  ([`active_foil`](@ref)), in its part's frame, so the beams follow the foil; at TCC
  without one.

The aims in the entrance holes' frames are an engineering default for illustrative
designs; no facility uses this pointing.
"""
function preset_pointing(preset::Symbol; target = nothing)
    if preset in HOHLRAUM_PRESETS
        bs = _preset_cone_beams(preset, :cylinder)
        af = fill(:tcc, length(bs))
        en = fill(true, length(bs))
        target === nothing && return (; beams = bs, aim_frame = af, enabled = en)
        frames = part_frames(target)
        up, down = facing_lehs(target; frames)
        (up === nothing && down === nothing) && return (; beams = bs, aim_frame = af, enabled = en)
        fz = nothing
        out = copy(bs)
        for (i, b) in enumerate(bs)
            upper = b.port[3] > 0
            f = upper ? up : b.port[3] < 0 ? down : nothing
            if f === nothing
                en[i] = false
                continue
            end
            kind = _hole_profile(target, f)
            a = b.aim
            if kind === :frustraum
                fz === nothing && (fz = _preset_cone_beams(preset, kind))
                a = fz[i].aim
            end
            ref = _leh_reference(preset, kind)
            out[i] = remake(b; aim = _reaim(a, frames[f], upper ? ref[1] : ref[2]))
            af[i] = f
        end
        return (; beams = out, aim_frame = af, enabled = en)
    elseif preset === :omega_backlighter
        f = target === nothing ? nothing : active_foil(target)
        c = f === nothing ? Vec3(0, 0, 0) : part_frames(target)[f].origin
        bs = [remake(b; aim = c, power = 0.4)
              for b in omega_beams(cones = :all, spot = omega_spot(:SG4))
              if b.port[1] < -cosd(70)]
        return (; beams = bs, aim_frame = fill(something(f, :tcc), length(bs)), enabled = fill(true, length(bs)))
    end
    throw(ArgumentError("unknown beam preset :$preset; choose from $BEAM_PRESETS"))
end

"""
    facing_lehs(target; frames = part_frames(target)) -> (up, down)

The entrance-hole frames that the hohlraum presets' upper and lower beams aim in
([`preset_pointing`](@ref)): of the hohlraum parts' ends that are entrance holes (not
closed or open, [`HOHLRAUM_ENDS`](@ref)), `up` is the frame (`<part>.leh_top` or
`<part>.leh_bottom`) whose `z`, out of the hohlraum, points up (chamber `z > 0`), the
highest one when several do (a hole below another hohlraum is shadowed by it), the first
of the parts on a tie; `down` likewise the lowest that faces down. `nothing` when no hole
faces that way.
"""
function facing_lehs(target; frames::AbstractDict = part_frames(target))
    up = down = nothing
    zu, zd = -Inf, Inf
    for p in target.parts[]
        p.kind === :hohlraum || continue
        for (e, leh) in ((:top_end, ".leh_top"), (:bottom_end, ".leh_bottom"))
            _end_kind(p.values, e) === :leh || continue
            f = Symbol(p.name, leh)
            F = frames[f]
            z, o = F.R[3, 3], F.origin[3]
            if z > 0 && o > zu
                up, zu = f, o
            elseif z < 0 && o < zd
                down, zd = f, o
            end
        end
    end
    return up, down
end

# The entrance-hole frames a hohlraum preset's chamber aims are offsets from (upper,
# lower), for a hole in a hohlraum of profile `kind`: the default hohlraum part's at TCC
# for the NIF cone pointing, the frustraum starter's at TCC for the frustraum pointing,
# the chamber's (the holes' centers) for the OMEGA beams.
function _leh_reference(preset::Symbol, kind::Symbol = :cylinder)
    preset === :omega_hohlraum && return (CHAMBER, CHAMBER)
    p = kind === :frustraum ? first(starter_parts(:frustraum)) : PartSpec(:hohlraum; name = :hohlraum)
    fr = part_frames([p])
    return fr[Symbol(p.name, ".leh_top")], fr[Symbol(p.name, ".leh_bottom")]
end

# A hohlraum preset's beams at TCC; the NIF beams pointed for a hohlraum of profile `kind`
# (the frustraum pointing for `:frustraum`, the example cone pointing otherwise).
function _preset_cone_beams(preset::Symbol, kind::Symbol)
    preset === :omega_hohlraum && return omega_beams(power = 0.5)
    return _cone_pointing(preset === :nif_quads ? nif_quads(power = 8.0) : nif_beams(power = 2.0),
                          kind === :frustraum ? FRUSTRAUM_CONE_POINTING : NIF_CONE_POINTING)
end

# The profile kind (`HOHLRAUM_PROFILES`) of the hohlraum part whose entrance-hole frame is
# `f` (`<part>.leh_top` or `<part>.leh_bottom`).
function _hole_profile(target, f::Symbol)
    name = Symbol(first(rsplit(String(f), '.'; limit = 2)))
    for p in target.parts[]
        p.kind === :hohlraum && p.name === name && return _profile_kind(p.values)
    end
    return :cylinder
end

# The aim `a`, an offset from the reference frame `ref`, carried to frame `F`; exactly `a`
# when `F` is the reference, as for the default hohlraum at TCC.
_reaim(a, F::Frame, ref::Frame) = F == ref ? Vec3(a) : Vec3(to_chamber(F, to_frame(ref, a)))

# Point each cone at (r, z) with top/bottom mirroring, each quad's beams at one point
# (`unit = :quad`: r toward the quad's port azimuth), so the 192 beams aim where the 48
# quads do.
function _cone_pointing(bs, rz)
    p = GroupPointing(bs; by = :group, fields = (:r, :z), unit = :quad)
    x = initial_parameters(p)
    for (g, k) in enumerate(p.keys)
        haskey(rz, k) || continue
        x[2g-1], x[2g] = rz[k]
    end
    return apply(p, x)
end

"""
    set_facility!(bt::BeamTable, facility; target = nothing) -> bt

Choose the facility ([`FACILITIES`](@ref)). If the table's preset belongs to another
facility, the new facility's first preset replaces it (pointed for the design `target`,
[`preset_beams`](@ref)); a facility without presets (OMEGA EP, Other) takes the other
facility's preset beams out, leaving an empty table to import into. Imported beams
(`:custom`) are kept: the facility is then the one they are said to belong to.
"""
function set_facility!(bt::BeamTable, facility::Symbol; kwargs...)
    facility in FACILITIES || throw(ArgumentError("facility must be one of $FACILITIES"))
    ps = FACILITY_PRESETS[facility]
    old = facility_of(bt.preset[])
    if !isempty(ps)
        old === facility || load_preset!(bt, first(ps); kwargs...)
    elseif old !== nothing
        set_beams!(bt, Beam{Float64}[]; preset = :custom)
    end
    _assign!(bt.facility, facility)
    return bt
end

"""
    beams_label(bt::BeamTable) -> String

Return a label for the table contents, shown on the model tree's Beams node and in the
summaries. A preset uses its label ([`PRESET_LABELS`](@ref)), and imported or scripted
beams use the facility label followed by "(imported)". A NIF preset whose quads were
split or merged afterward is labeled by its current contents, such as "NIF quads (48) as
192 beams". The facility Other gives plain "imported table", and an empty table gives
only the facility label.
"""
function beams_label(bt::BeamTable)
    p, f = bt.preset[], bt.facility[]
    if p !== :custom
        label = get(PRESET_LABELS, p, String(p))
        p in (:nif_quads, :nif_beams) || return label
        n, nq = length(bt.beams[]), length(unique(b.quad for b in bt.beams[]))
        n == (p === :nif_quads ? nq : 4nq) && return label
        return n == nq ? "NIF quads ($nq)" : "NIF quads ($nq) as $n beams"
    end
    isempty(bt.beams[]) && return FACILITY_LABELS[f]
    return f === :custom ? PRESET_LABELS[:custom] : FACILITY_LABELS[f] * " (imported)"
end

"""
    set_aim_frame!(bt::BeamTable, idx, frame::Symbol; at = nothing) -> bt

Express the aims of beams `idx` in the frame named `frame`, so they move with that frame
when it moves or turns ([`follow_frames!`](@ref)). The frame is one of the table's
`frames`, such as `:tcc`, a part frame, or a piece frame. With `at = nothing` the aims
stay where they are and are re-expressed in the frame; with a chamber point `at` every
beam aims there. Later pointing edits change the local coordinates, and the aims keep
those coordinates as the frame moves.
"""
function set_aim_frame!(bt::BeamTable, idx, frame::Symbol; at = nothing)
    _table_frame(bt, frame)
    af, bs = copy(bt.aim_frame[]), copy(bt.beams[])
    for i in idx
        af[i] = frame
        at === nothing || (bs[i] = remake(bs[i]; aim = Vec3(at...)))
    end
    _set_aims!(bt, bs; aim_frame = af)
    return bt
end

"""
    beam_frames(bt::BeamTable) -> Vector{Frame}

The chamber frame each beam aims in (its `aim_frame` in the table's `frames`).
"""
beam_frames(bt::BeamTable) = Frame[_table_frame(bt, f) for f in bt.aim_frame[]]

"""
    follow_frames!(bt::BeamTable, frames::AbstractDict; renames = Dict()) -> Bool

Carry the aims along with the design's frames (`frames`: name → chamber `Frame`, see
[`part_frames`](@ref)): every beam whose frame moved or turned since the table last saw
it aims at its local coordinates in the frame as it is now, `to_chamber(frame,
aim_local)`, rigidly. A beam aimed in a frame named in `renames` (old name → new, a
part renamed or given a role in the same edit) aims in the new name. A beam whose frame
is gone keeps its aim and is held in `:tcc`. `frames` then become the table's. Returns
whether an aim or frame changed.
"""
function follow_frames!(bt::BeamTable, frames::AbstractDict; renames::AbstractDict = Dict{Symbol,Symbol}())
    fr = Dict{Symbol,Frame}(frames)
    haskey(fr, :tcc) || (fr[:tcc] = CHAMBER)
    old = bt.frames[]
    af, loc, bs = copy(bt.aim_frame[]), copy(bt.aim_local[]), copy(bt.beams[])
    changed = false
    for i in eachindex(bs)
        was = af[i]
        # A renamed frame comes first, since its old name may now belong to another part
        # (a role passed on).
        new = get(renames, was, was)
        new === was || (af[i] = new; changed = true)
        F = get(fr, af[i], nothing)
        if F === nothing                       # the frame went away, so the aim stays
            af[i], loc[i] = :tcc, Vec3(bs[i].aim)
            changed = true
        elseif get(old, was, nothing) != F
            a = Vec3(to_chamber(F, loc[i]))
            a == bs[i].aim || (bs[i] = remake(bs[i]; aim = a); changed = true)
        end
    end
    bt.frames[] = fr
    changed && _set_aims!(bt, bs; aim_frame = af, aim_local = loc)
    return changed
end

"""
    load_preset!(bt::BeamTable, preset; target = nothing)

Replace the table with a preset's beams pointed for the design `target`, each aimed in
its frame and enabled or not as [`preset_pointing`](@ref) gives them. With a `target`
the table's frames become the target's first ([`follow_frames!`](@ref)).
"""
function load_preset!(bt::BeamTable, preset::Symbol; target = nothing)
    target === nothing || follow_frames!(bt, part_frames(target))
    p = preset_pointing(preset; target)
    set_beams!(bt, p.beams; preset, aim_frame = p.aim_frame, enabled = p.enabled)
    return bt
end

"""
    aim_in_lehs!(bt::BeamTable, target) -> Bool

Aim the beams of a hohlraum preset ([`HOHLRAUM_PRESETS`](@ref)) that are held in `:tcc`
in the entrance holes' frames of `target` ([`facing_lehs`](@ref)), as
[`preset_pointing`](@ref) does: each keeps its offset from the preset's reference hole,
so pointing edits made at TCC carry over. In a frustraum part's hole a NIF beam's aim
first moves by the frustraum pointing's change from the cylinder pointing for that beam
(matched by name). Beams in a hemisphere that no hole faces, beams
held in another frame, and a table of another preset are left as they are, as are the
enabled flags. Returns whether an aim changed.
"""
function aim_in_lehs!(bt::BeamTable, target)
    preset = bt.preset[]
    preset in HOHLRAUM_PRESETS || return false
    frames = part_frames(target)
    follow_frames!(bt, frames)
    up, down = facing_lehs(target; frames)
    (up === nothing && down === nothing) && return false
    bs, af = copy(bt.beams[]), copy(bt.aim_frame[])
    shift = nothing
    changed = false
    for (i, b) in enumerate(bs)
        af[i] === :tcc || continue
        upper = b.port[3] > 0
        f = upper ? up : b.port[3] < 0 ? down : nothing
        f === nothing && continue
        kind = _hole_profile(target, f)
        a = b.aim
        if kind === :frustraum && preset !== :omega_hohlraum
            shift === nothing && (shift = Dict(c.name => z.aim - c.aim
                                               for (c, z) in zip(_preset_cone_beams(preset, :cylinder),
                                                                 _preset_cone_beams(preset, :frustraum))))
            a = a + get(shift, b.name, zero(a))
        end
        ref = _leh_reference(preset, kind)
        bs[i] = remake(b; aim = _reaim(a, frames[f], upper ? ref[1] : ref[2]))
        af[i] = f
        changed = true
    end
    changed && _set_aims!(bt, bs; aim_frame = af)
    return changed
end

"""
    set_beams!(bt::BeamTable, beams; preset = :custom, enabled = all, cluster = cones,
               aim_frame = :tcc, aim_local = nothing, unconverted = none)

Replace the table's beams (all enabled unless `enabled` is given, grouped by cone
unless `cluster` is given, their aims held in `aim_frame` (one name, or one per beam;
`aim_local` gives their local coordinates, otherwise the aims are re-expressed in their
frames), their unconverted light out of the calculations unless `unconverted` is
given).
"""
function set_beams!(bt::BeamTable, beams::AbstractVector; preset::Symbol = :custom,
                    enabled::AbstractVector{Bool} = fill(true, length(beams)),
                    cluster::AbstractVector{Symbol} = Symbol[b.group for b in beams],
                    aim_frame = :tcc, aim_local = nothing,
                    unconverted::AbstractVector = fill((false, false), length(beams)))
    af = aim_frame isa Symbol ? fill(aim_frame, length(beams)) : collect(Symbol, aim_frame)
    length(enabled) == length(beams) || throw(DimensionMismatch("one enabled flag per beam"))
    length(unconverted) == length(beams) || throw(DimensionMismatch("one 1ω, 2ω pair per beam"))
    length(cluster) == length(beams) || throw(DimensionMismatch("one group per beam"))
    length(af) == length(beams) || throw(DimensionMismatch("one aim frame per beam"))
    foreach(f -> _table_frame(bt, f), unique(af))
    bt.enabled.val = collect(Bool, enabled)          # observers see consistent lengths
    bt.cluster.val = collect(Symbol, cluster)
    bt.unconverted.val = NTuple{2,Bool}[(Bool(u[1]), Bool(u[2])) for u in unconverted]
    bt.preset[] = preset
    f = facility_of(preset)
    f === nothing || _assign!(bt.facility, f)
    bt.by[] === :quad && any(b -> isempty(b.quad), beams) && (bt.by[] = :group)
    _set_aims!(bt, beams; aim_frame = af, aim_local, force = true)
    notify(bt.enabled)
    notify(bt.cluster)
    notify(bt.aim_frame)
    notify(bt.unconverted)
    bt.error[] = ""
    isempty(bt.warnings[]) || (bt.warnings[] = String[])
    return bt
end

"""
    set_grouping!(bt::BeamTable, by::Symbol)

Edit the table per cone (`:group`), `:quad`, or `:beam`.
"""
function set_grouping!(bt::BeamTable, by::Symbol)
    _check_grouping(bt.beams[], by)
    _assign!(bt.by, by)
    return bt
end

function _check_grouping(beams, by::Symbol)
    by in BEAM_GROUPINGS || throw(ArgumentError("grouping must be one of $BEAM_GROUPINGS"))
    by === :quad && any(b -> isempty(b.quad), beams) &&
        throw(ArgumentError("these beams have no quad names: group per cone or per beam"))
    return nothing
end

# Return the share of each beam in its quad, which is one over the number of table beams
# with its quad name. The share is 1 for a NIF quad listed as one beam, 1/4 for each of
# the four beams of a split quad, and 1 for a beam without a quad name.
function _quad_shares(bs)
    n = Dict{String,Int}()
    for b in bs
        isempty(b.quad) || (n[b.quad] = get(n, b.quad, 0) + 1)
    end
    return Float64[isempty(b.quad) ? 1.0 : 1 / n[b.quad] for b in bs]
end

# Return the first group whose enabled beams include quads both as one beam and as
# several, or `nothing`. In such a group, one power per beam is not one power per quad.
function _mixed_quads(bt::BeamTable)
    sh = _quad_shares(bt.beams[])
    seen = Dict{Symbol,Float64}()
    for i in findall(bt.enabled[])
        c = bt.cluster[][i]
        get!(seen, c, sh[i]) == sh[i] || return c
    end
    return nothing
end

"""
    power_unit(bt::BeamTable, idx) -> Symbol

Return the power unit for the beams `idx`. The unit is `:quad` when the beams form whole
quads, meaning every beam has a quad name and `idx` contains every beam of each quad
among them; otherwise it is `:beam`. A quad is the unit of power whether the table lists
it as one beam or as its four beams, so splitting a quad into beams for the deposition
leaves the row power unchanged.
"""
function power_unit(bt::BeamTable, idx)
    bs = bt.beams[]
    (isempty(idx) || any(i -> isempty(bs[i].quad), idx)) && return :beam
    sh = _quad_shares(bs)
    return sum(sh[i] for i in idx) ≈ length(unique(bs[i].quad for i in idx)) ? :quad : :beam
end

# The power of the beams `idx` in their unit (`power_unit`): the mean per quad (the
# total over the number of quads), or the mean per beam.
function _unit_power(bt::BeamTable, idx)
    bs = bt.beams[]
    P = sum(bs[i].power for i in idx)
    return power_unit(bt, idx) === :quad ? P / length(unique(bs[i].quad for i in idx)) : P / length(idx)
end

# `bs` with the power of the beams `idx` set to `v` in their unit: every quad to `v`,
# shared equally among its beams, or every beam to `v`.
function _with_unit_power!(bs, bt::BeamTable, idx, v::Real)
    sh = power_unit(bt, idx) === :quad ? _quad_shares(bt.beams[]) : nothing
    for i in idx
        bs[i] = remake(bs[i]; power = Float64(sh === nothing ? v : v * sh[i]))
    end
    return bs
end

# The optimizer's per-group parameterization mirrors z top/bottom in every group, so one
# value describes a cone; per quad or beam, z is the aim coordinate. The beam table and
# the beam pages mirror z only for beams that span both hemispheres (`_set_mirror`).
_mirror(by::Symbol) = by === :group

# The `GroupPointing` key of a grouping: `:group` rows follow the table's clusters.
function _keyfun(bt::BeamTable, by::Symbol)
    by === :group || return by
    d = Dict(b.name => c for (b, c) in zip(bt.beams[], bt.cluster[]))
    return b -> d[b.name]
end

# With `unit = :quad`, the radial and tangential offsets are in the quad's port azimuth,
# so a row value puts each quad's beams at one aim point, whether the quad is listed as
# one beam or as four. With `mirror`, the lower beams aim at -z.
_pointing(bt::BeamTable, fields; by::Symbol = bt.by[], mirror::Bool = false) =
    GroupPointing(bt.beams[]; by = _keyfun(bt, by), fields, mirror, unit = :quad)

# Return -1 for a beam from the lower hemisphere and 1 otherwise, the sign that mirrors
# its aim z as `GroupPointing` does.
_zsign(b::Beam) = b.port[3] < 0 ? -1.0 : 1.0

"""
    mean_port_angles(beams, idx) -> (θ, φ)

Return the polar angle and azimuth (degrees, φ in [0, 360)) of the mean port direction of
`beams[idx]`. For one beam, this is its port (`port_angles`). For the beams of
a split quad, it is the quad's port, the mean of the beam port vectors, which
`GroupPointing` also uses for the quad's azimuth. The beam table and the model tree both
use this definition.
"""
function mean_port_angles(bs, idx)
    length(idx) == 1 && return port_angles(bs[first(idx)])
    p = sum(bs[i].port for i in idx)
    return acosd(clamp(p[3] / norm(p), -1, 1)), mod(atand(p[2], p[1]), 360)
end

"""
    beam_rows(bt::BeamTable; by = bt.by[]) -> Vector{NamedTuple}

Return one row per group in the grouping `by`, which defaults to the table's grouping.
Each row has these fields.

- `key`: the cone, quad, or beam name.
- `count`: the number of beams.
- `members`: the beam indices.
- `theta`, `phi`: the port angles in degrees. A cone row has the mean polar angle and a
  `NaN` azimuth, and a quad or beam row has the angles of its mean port direction
  (`Controllers.mean_port_angles`).
- `mirrored`: whether the row's beams span both hemispheres. A mirrored row gives the
  polar angle from the nearer pole and `z` mirrored below TCC, so one value describes a
  top/bottom-symmetric cone. Any other row gives the true polar angle and the signed aim
  z, as the beam pages do.
- `z`, `r`, `phi_offset`: the mean aim coordinates. The radial and tangential offsets are
  in each quad's port azimuth (`GroupPointing`'s `unit = :quad`), so a quad's beams at
  one aim point have the same values whether the quad is listed as one beam or as four.
- `defocus`: the mean defocus (mm).
- `power`: the mean power (TW) per [`power_unit`](@ref), which is per quad for rows of
  whole quads and per beam otherwise.
- `aim_frame`: the frame that the members aim in, or `nothing` when they aim in
  different frames.
- `enabled`: `true`, `false`, or `missing` when only some members are enabled.
"""
function beam_rows(bt::BeamTable; by::Symbol = bt.by[])
    bs = bt.beams[]
    isempty(bs) && return NamedTuple[]
    _check_grouping(bs, by)
    p = _pointing(bt, BEAM_FIELDS; by)
    x = initial_parameters(p)
    nf = length(BEAM_FIELDS)
    en = bt.enabled[]
    return map(enumerate(p.keys)) do (g, k)
        mem = p.members[g]
        on = count(i -> en[i], mem)
        mirrored = _set_mirror(bs, mem)
        if by === :group
            θs = (first(port_angles(bs[i])) for i in mem)
            θ = sum(t -> mirrored ? min(t, 180 - t) : t, θs) / length(mem)
            φ = NaN
        else
            θ, φ = mean_port_angles(bs, mem)
        end
        z = mirrored ? sum(i -> _zsign(bs[i]) * bs[i].aim[3], mem) / length(mem) : x[(g-1)*nf+1]
        fs = unique(bt.aim_frame[][mem])
        (; key = string(k), count = length(mem), members = mem, theta = θ, phi = φ, mirrored,
         z, r = x[(g-1)*nf+2], phi_offset = x[(g-1)*nf+3],
         defocus = x[(g-1)*nf+4], power = _unit_power(bt, mem), power_unit = power_unit(bt, mem),
         aim_frame = length(fs) == 1 ? fs[1] : nothing,
         enabled = on == length(mem) ? true : on == 0 ? false : missing)
    end
end

"""
Columns the beam table sorts by: `:row` (the table order), `:key` (the row's name,
numbers within it in numeric order, so Q31B before Q115B), `:count`, `:theta`, `:phi` (port
angles), `:aim_frame` (the frame's name; mixed frames last), `:z`, `:r`, `:phi_offset`,
`:defocus`, `:power` and `:enabled` (off, some on, on).
"""
const BEAM_SORT_COLUMNS = (:row, :key, :count, :theta, :phi, :aim_frame, :z, :r, :phi_offset,
                           :defocus, :power, :enabled)

# A name as its runs of digits and of other characters, the digits as numbers, so that
# names sort in natural order.
_natural_key(s::AbstractString) =
    [isdigit(m.match[1]) ? (0, parse(BigInt, m.match), "") : (1, big(0), m.match)
     for m in eachmatch(r"\d+|\D+", s)]

_sort_value(r, c::Symbol) =
    c === :key ? _natural_key(r.key) :
    c === :aim_frame ? (r.aim_frame === nothing ? (1, Any[]) : (0, _natural_key(String(r.aim_frame)))) :
    c === :enabled ? (r.enabled === missing ? 1 : r.enabled ? 2 : 0) :
    c === :phi_offset ? r.phi_offset : getfield(r, c)

"""
    beam_row_order(rows, column = :row, descending = false) -> Vector{Int}

The order the beam table shows [`beam_rows`](@ref) in: indices into `rows`, sorted by
`column` (one of [`BEAM_SORT_COLUMNS`](@ref)), ties and `NaN` (a cone's azimuth) in the
table's order and last. A display order only: the rows keep their numbers, which edits
refer to, and the beams their order in the table and the session.
"""
function beam_row_order(rows::AbstractVector, column::Symbol = :row, descending::Bool = false)
    column in BEAM_SORT_COLUMNS || throw(ArgumentError("sort column must be one of $BEAM_SORT_COLUMNS"))
    n = length(rows)
    column === :row && return descending ? collect(n:-1:1) : collect(1:n)
    v = [_sort_value(r, column) for r in rows]
    bad = [x isa Real && isnan(x) for x in v]
    good = sort(findall(!, bad); by = i -> v[i], rev = descending, alg = MergeSort)   # stable
    return [good; findall(bad)]
end

"""
    edit_beams!(bt::BeamTable, row, field, text; by = bt.by[]) -> Bool

Set `field` (one of [`BEAM_FIELDS`](@ref)) of every beam in `row` of
[`beam_rows`](@ref) (with grouping `by`) from text-field text. Only that field
changes. The power is in the row's unit ([`power_unit`](@ref)): per quad, shared equally
among the quad's beams, or per beam. A positive power also enables the row's disabled
beams, as [`edit_beam_set!`](@ref) does. A rejected value sets `error` and returns `false`.
"""
function edit_beams!(bt::BeamTable, row::Integer, field::Symbol, text; by::Symbol = bt.by[])
    field in BEAM_FIELDS || throw(ArgumentError("beam field must be one of $BEAM_FIELDS"))
    try
        v = _parse_number(text, _BEAM_FIELD_LABELS[field]; nonnegative = field === :power)
        p = _pointing(bt, (field,); by)
        1 <= row <= length(p.keys) || throw(ArgumentError("no beam-table row $row"))
        if field === :power
            mem = p.members[row]
            v > 0 && !all(bt.enabled[][mem]) && set_set_enabled!(bt, mem, true)
            _unit_power(bt, mem) == v || _set_aims!(bt, _with_unit_power!(copy(bt.beams[]), bt, mem, v))
            bt.error[] = ""
            return true
        end
        # The row's z is mirrored below TCC when its beams span both hemispheres, as
        # `beam_rows` shows it.
        field === :z && _set_mirror(bt.beams[], p.members[row]) && (p = _pointing(bt, (field,); by, mirror = true))
        x = initial_parameters(p)
        x[row] == v && (bt.error[] = ""; return true)
        x[row] = v
        # only the row's beams change (the others are not even re-rounded)
        new = apply(p, x)
        bs = copy(bt.beams[])
        for i in p.members[row]
            bs[i] = _float_beam(new[i])
        end
        _set_aims!(bt, bs)
        bt.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        bt.error[] = _errmsg(err)
        return false
    end
end

"""
    set_enabled!(bt::BeamTable, row, on::Bool; by = bt.by[])

Enable or disable every beam in `row` of [`beam_rows`](@ref) (with grouping `by`).
Disabled beams stay in the table and deliver no power (e.g. a dropped quad or bundle).
"""
function set_enabled!(bt::BeamTable, row::Integer, on::Bool; by::Symbol = bt.by[])
    rows = beam_rows(bt; by)
    1 <= row <= length(rows) || throw(ArgumentError("no beam-table row $row"))
    en = copy(bt.enabled[])
    en[rows[row].members] .= on
    _assign!(bt.enabled, en)
    return bt
end

"""
    active_beams(bt::BeamTable) -> Vector{Beam}
    display_beams(bt::BeamTable) -> Vector{Beam}

The enabled beams; every beam with the disabled ones at zero power (same ports and
order as the table, which the drive's deposition operator is built for).
"""
active_beams(bt::BeamTable) = bt.beams[][bt.enabled[]]
display_beams(bt::BeamTable) =
    [on ? b : remake(b; power = 0.0) for (b, on) in zip(bt.beams[], bt.enabled[])]

"""
    import_beams!(bt::BeamTable, path)

Read a beam table CSV with `read_beam_table` (canonical columns, see
`write_beam_table`); the table becomes `:custom`.
"""
function import_beams!(bt::BeamTable, path::AbstractString)
    bs = read_beam_table(path)
    isempty(bs) && throw(ArgumentError("$(basename(path)) contains no beams"))
    set_beams!(bt, bs; preset = :custom)
    bt.path[] = String(path)
    return bt
end

"""
    export_beams(bt::BeamTable, path; enabled_only = false) -> path

Write the table (or only the enabled beams) with `write_beam_table`.
"""
function export_beams(bt::BeamTable, path::AbstractString; enabled_only::Bool = false)
    write_beam_table(path, enabled_only ? active_beams(bt) : bt.beams[])
    bt.path[] = String(path)
    return path
end

# ---------------------------------------------------------------- VisRad files

# Collects the warnings logged while reading a file (the VisRad readers report
# unmatched beams, port-angle mismatches and the like with @warn).
struct _WarningCollector <: Base.CoreLogging.AbstractLogger
    messages::Vector{String}
end
Base.CoreLogging.min_enabled_level(::_WarningCollector) = Base.CoreLogging.Warn
Base.CoreLogging.shouldlog(::_WarningCollector, args...) = true
Base.CoreLogging.catch_exceptions(::_WarningCollector) = false
function Base.CoreLogging.handle_message(c::_WarningCollector, level, msg, _module, group, id,
                                         file, line; kwargs...)
    level < Base.CoreLogging.Warn && return nothing
    s = string(msg)
    kw = [(k, v) for (k, v) in kwargs if k !== :maxlog]
    isempty(kw) ||
        (s *= " (" * join(("$k = $(v isa AbstractVector ? join(first(v, 12), ", ") * (length(v) > 12 ? ", …" : "") : v)"
                           for (k, v) in kw), "; ") * ")")
    push!(c.messages, length(s) > 400 ? s[1:prevind(s, 400)] * "…" : s)
    return nothing
end

function _with_warnings(f)
    c = _WarningCollector(String[])
    v = Base.CoreLogging.with_logger(f, c)
    return v, unique(c.messages)
end

# Apply beams read from a VisRad file with the table as template. A beam the file
# turns off (absent from it, or "Off") becomes disabled at its previous power, so it
# can be switched back on; the others are enabled, as VisRad turns on the beams the
# file has data for.
function _apply_visrad!(bt::BeamTable, read, path::AbstractString)
    old = bt.beams[]
    isempty(old) && throw(ArgumentError("load a beam preset first: the VisRad file is applied to the table"))
    new, warns = _with_warnings(() -> read(old))
    length(new) == length(old) || throw(ArgumentError("$(basename(path)) did not match the beam table"))
    en = copy(bt.enabled[])
    bs = Beam{Float64}[]
    noff = 0
    for (i, (a, b)) in enumerate(zip(old, new))
        b = _float_beam(b)
        if b.power == 0 && a.power > 0
            en[i] = false
            noff += 1
            b = remake(b; power = a.power)
        elseif b.power > 0
            en[i] = true
        end
        push!(bs, b)
    end
    set_beams!(bt, bs; preset = bt.preset[], enabled = en, cluster = bt.cluster[],
               aim_frame = bt.aim_frame[], unconverted = bt.unconverted[])
    noff > 0 && pushfirst!(warns, (noff == 1 ? "1 table beam is off or absent in $(basename(path)) and was disabled (power retained)" :
                                   "$noff table beams are off or absent in $(basename(path)) and were disabled (power retained)"))
    bt.warnings[] = warns
    bt.path[] = String(path)
    return bt
end

"""
    import_visrad_sst!(bt::BeamTable, path)

Apply a NIF SST pointing CSV (`read_visrad_sst`, as VisRad exports it) to the table.
Each beam in the file gets its aim point and defocus (mm), and a quad gets the mean of its
four beams; powers and spots are unchanged. As in VisRad, beams absent from the file are
turned off, which here means disabled at their power. Warnings are stored in
`warnings`.
"""
import_visrad_sst!(bt::BeamTable, path::AbstractString) =
    _apply_visrad!(bt, old -> read_visrad_sst(path; template = old, absent = :off), path)

"""
    import_visrad_summary!(bt::BeamTable, path)

Apply a VisRad Laser Beam Summary CSV (`read_visrad_summary`) to the table, setting the
pointing, defocus, power, and spot of each beam in the file. The file's port angles are
checked against the table port angles, with a warning on a mismatch. Beams that are
"Off" or absent are disabled at their power. Warnings are stored in `warnings`.
"""
import_visrad_summary!(bt::BeamTable, path::AbstractString) =
    _apply_visrad!(bt, old -> read_visrad_summary(path; template = old, absent = :off), path)

"""
    export_visrad_sst(bt::BeamTable, path) -> path

Write the enabled beams' pointing as a NIF SST CSV (`write_visrad_sst`; quads as their
four beams, disabled beams left out so VisRad turns them off).
"""
function export_visrad_sst(bt::BeamTable, path::AbstractString)
    write_visrad_sst(path, display_beams(bt))
    bt.path[] = String(path)
    return path
end

"""
    export_visrad_summary(bt::BeamTable, path) -> path

Write the table as a VisRad Laser Beam Summary CSV (`write_visrad_summary`; disabled
beams "Off", each beam's cluster its group).
"""
function export_visrad_summary(bt::BeamTable, path::AbstractString)
    # quads are written as their four beams: those take the quad's group
    d = Dict(b.name => c for (b, c) in zip(bt.beams[], bt.cluster[]))
    dq = Dict(b.quad => c for (b, c) in zip(bt.beams[], bt.cluster[]) if !isempty(b.quad))
    write_visrad_summary(path, display_beams(bt);
                         cluster = b -> string(get(d, b.name, get(dq, b.quad, b.group))))
    bt.path[] = String(path)
    return path
end

"""
    beams_summary(bt::BeamTable) -> String

Beam count, enabled count, and total enabled power.
"""
function beams_summary(bt::BeamTable)
    n = length(bt.beams[])
    n == 0 && return "no beams"
    act = active_beams(bt)
    P = sum(b.power for b in act; init = 0.0)
    return @sprintf("%d of %d beams on, %.4g TW, %s", length(act), n, P, beams_label(bt))
end

"Return the ports of a beam list, on which a deposition operator depends."
_ports(bs) = [b.port for b in bs]

# ---------------------------------------------------------------- by name

"""
    beam_node(bt::BeamTable, by, key) -> Union{Nothing,NamedTuple}

The [`beam_rows`](@ref) row named `key` (a cone, quad or beam name) under grouping
`by`, with its index as `row`.
"""
function beam_node(bt::BeamTable, by::Symbol, key::AbstractString)
    by === :quad && any(b -> isempty(b.quad), bt.beams[]) && return nothing
    rows = beam_rows(bt; by)
    i = findfirst(r -> r.key == key, rows)
    return i === nothing ? nothing : merge(rows[i], (; row = i))
end

"""
    edit_beam_node!(bt, by, key, field, text) -> Bool
    set_node_enabled!(bt, by, key, on::Bool)

[`edit_beams!`](@ref) and [`set_enabled!`](@ref) on the cone, quad or beam named `key`.
"""
function edit_beam_node!(bt::BeamTable, by::Symbol, key::AbstractString, field::Symbol, text)
    n = beam_node(bt, by, key)
    n === nothing && (bt.error[] = "no $by named $key"; return false)
    return edit_beams!(bt, n.row, field, text; by)
end

function set_node_enabled!(bt::BeamTable, by::Symbol, key::AbstractString, on::Bool)
    n = beam_node(bt, by, key)
    n === nothing && throw(ArgumentError("no $by named $key"))
    return set_enabled!(bt, n.row, on; by)
end

# ---------------------------------------------------------------- sets of beams

"Editable fields of a set of beams: the `BEAM_FIELDS` and the Cartesian aim point."
const SET_FIELDS = (BEAM_FIELDS..., :aim_x, :aim_y, :aim_z)

function _check_set(bt::BeamTable, idx)
    isempty(idx) && throw(ArgumentError("no beams selected"))
    all(i -> 1 <= i <= length(bt.beams[]), idx) || throw(ArgumentError("no such beam"))
    return collect(Int, idx)
end

# A set spanning both hemispheres describes z as a cone does (mirrored); a set in one
# hemisphere uses the aim z.
_set_mirror(bs, idx) = any(i -> bs[i].port[3] > 0, idx) && any(i -> bs[i].port[3] < 0, idx)

function _set_pointing(bt::BeamTable, idx, fields)
    S = Set(bt.beams[][i].name for i in idx)
    p = GroupPointing(bt.beams[]; by = b -> b.name in S, fields,
                      mirror = _set_mirror(bt.beams[], idx), unit = :quad)
    return p, findfirst(==(true), p.keys)
end

"""
    beam_set_values(bt::BeamTable, idx) -> NamedTuple

Return the values of the beams `idx` as [`edit_beam_set!`](@ref) uses them.

- `z`, `r`, `phi` (tangential offset), and `defocus`: the means (mm). The `z` value is
  mirrored when the set spans both hemispheres, and `mirrored` records this.
- `power`: the mean power (TW) per [`power_unit`](@ref), which is per quad for whole
  quads and per beam otherwise.
- `aim`: the mean Cartesian aim in the chamber.
- `aim_frame`: the frame that all the beams aim in, or `nothing` when their frames differ.
- `aim_local`: the mean aim in that frame, or in the chamber when the frames differ.
- `count`: the number of beams.
- `enabled`: `true`, `false`, or `missing` when only some beams are enabled.
"""
function beam_set_values(bt::BeamTable, idx)
    idx = _check_set(bt, idx)
    p, g = _set_pointing(bt, idx, BEAM_FIELDS)
    x = initial_parameters(p)
    nf = length(BEAM_FIELDS)
    v(f) = x[(g-1)*nf+findfirst(==(f), BEAM_FIELDS)]
    bs = bt.beams[]
    aim = sum(bs[i].aim for i in idx) / length(idx)
    fs = unique(bt.aim_frame[][idx])
    aim_frame = length(fs) == 1 ? fs[1] : nothing
    aim_local = aim_frame === nothing ? aim : sum(bt.aim_local[][i] for i in idx) / length(idx)
    on = count(i -> bt.enabled[][i], idx)
    return (; z = v(:z), r = v(:r), phi = v(:phi), defocus = v(:defocus), power = _unit_power(bt, idx),
            power_unit = power_unit(bt, idx), aim,
            aim_frame, aim_local, count = length(idx), mirrored = _set_mirror(bs, idx),
            enabled = on == length(idx) ? true : on == 0 ? false : missing)
end

"""
    unit_values(bt::BeamTable, idx; mirror = false) -> NamedTuple

Return the values of each pointing unit among the beams `idx`. The unit is the quad when
the beams form whole quads ([`power_unit`](@ref)), and the beam otherwise, so the four
beams of a split quad count once. A unit's value is the mean over its beams, which is the
value that its quad row or beam row shows. The fields are the following.

- `unit`: `:quad` or `:beam`.
- `names`: the quad or beam names, in table order.
- `z`, `r`, `phi`, `defocus`: one value per unit, as [`beam_rows`](@ref) defines them.
  With `mirror`, `z` is mirrored below TCC.
- `power`: the power (TW) per unit.
- `aim_x`, `aim_y`, `aim_z`: the aim point in the frame where every beam of `idx` aims,
  or in the chamber when their frames differ, as [`edit_beam_set!`](@ref) sets it.
"""
function unit_values(bt::BeamTable, idx; mirror::Bool = false)
    idx = _check_set(bt, idx)
    bs = bt.beams[]
    unit = power_unit(bt, idx)
    key = Dict{String,String}(bs[i].name => (unit === :quad ? bs[i].quad : bs[i].name) for i in idx)
    p = GroupPointing(bs; by = b -> get(key, b.name, nothing), fields = (:z, :r, :phi, :defocus), mirror,
                      unit = :quad)
    x = initial_parameters(p)
    gs = [g for g in eachindex(p.keys) if p.keys[g] !== nothing]
    fs = unique(bt.aim_frame[][idx])
    local_aims = length(fs) == 1
    aim(i) = local_aims ? bt.aim_local[][i] : bs[i].aim
    mean_aim(g) = sum(aim, p.members[g]) / length(p.members[g])
    aims = [mean_aim(g) for g in gs]
    field(k) = [x[4(g-1)+k] for g in gs]
    return (; unit, names = String[p.keys[g] for g in gs], z = field(1), r = field(2), phi = field(3),
            defocus = field(4), power = [sum(i -> bs[i].power, p.members[g]) for g in gs],
            aim_x = [a[1] for a in aims], aim_y = [a[2] for a in aims], aim_z = [a[3] for a in aims])
end

"""
    edit_beam_set!(bt::BeamTable, idx, field, text) -> Bool

Set `field` (one of [`SET_FIELDS`](@ref)) of every beam in `idx` from text: a
[`BEAM_FIELDS`](@ref) value as a group edit does (only that field changes), or one
coordinate of the aim point (`:aim_x`, `:aim_y`, `:aim_z`, mm) in the frame the beams
aim in (the chamber when they aim in different frames), which every beam of the set then
shares, as VisRad points a cluster at a reference point. A positive power also enables
the disabled beams of the set, since a beam given power is meant to fire. An imported
VisRad workspace, for example, disables the beams that it gives no power. A rejected value
sets `error` and returns `false`.
"""
function edit_beam_set!(bt::BeamTable, idx, field::Symbol, text)
    field in SET_FIELDS || throw(ArgumentError("beam field must be one of $SET_FIELDS"))
    try
        idx = _check_set(bt, idx)
        v = _parse_number(text, _BEAM_FIELD_LABELS[field]; nonnegative = field === :power)
        bs = copy(bt.beams[])
        if field === :power
            v > 0 && !all(bt.enabled[][idx]) && set_set_enabled!(bt, idx, true)
            _unit_power(bt, idx) == v && (bt.error[] = ""; return true)
            _with_unit_power!(bs, bt, idx, v)
        elseif field in BEAM_FIELDS
            p, g = _set_pointing(bt, idx, (field,))
            x = initial_parameters(p)
            x[g] == v && (bt.error[] = ""; return true)
            x[g] = v
            new = apply(p, x)
            for i in idx
                bs[i] = _float_beam(new[i])
            end
        else
            k = field === :aim_x ? 1 : field === :aim_y ? 2 : 3
            fs = unique(bt.aim_frame[][idx])
            F = length(fs) == 1 ? _table_frame(bt, fs[1]) : CHAMBER
            for i in idx
                a = collect(F === CHAMBER ? bs[i].aim : bt.aim_local[][i])
                a[k] = v
                bs[i] = remake(bs[i]; aim = Vec3(to_chamber(F, a)))
            end
        end
        _set_aims!(bt, bs)
        bt.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        bt.error[] = _errmsg(err)
        return false
    end
end

"""
    set_set_enabled!(bt::BeamTable, idx, on::Bool)
"""
function set_set_enabled!(bt::BeamTable, idx, on::Bool)
    idx = _check_set(bt, idx)
    en = copy(bt.enabled[])
    en[idx] .= on
    _assign!(bt.enabled, en)
    return bt
end

"""
    participates(bt::BeamTable, i, harmonic) -> Bool

Whether beam `i`'s light of `harmonic` takes part in the calculations: 3 (the 3ω
drive) is its enabled flag; 1 and 2 (unconverted 1ω, 2ω light) are its `unconverted`
flags, which the drive, its histories, and the retune read with the drive's ratios
([`unconverted_ratios`](@ref)).
"""
function participates(bt::BeamTable, i::Integer, h::Integer)
    h == 3 && return bt.enabled[][i]
    1 <= h <= 2 || throw(ArgumentError("the harmonic is 1, 2, or 3"))
    return bt.unconverted[][i][h]
end

"""
    set_participation!(bt::BeamTable, idx, harmonic, on::Bool) -> bt

Include or exclude the light of `harmonic` (1, 2, or 3) of the beams `idx` in the
calculations. For 3ω, this is [`set_set_enabled!`](@ref), because the drive, clearance,
and optimization use only enabled beams. For 1ω and 2ω, the function records the choice
in the design, where it is saved and undoable. The drive, its histories, and the retune
then deposit the unconverted light of those beams at the drive ratios
([`unconverted_ratios`](@ref)).
"""
function set_participation!(bt::BeamTable, idx, h::Integer, on::Bool)
    h == 3 && return set_set_enabled!(bt, idx, on)
    1 <= h <= 2 || throw(ArgumentError("the harmonic is 1, 2, or 3"))
    idx = _check_set(bt, idx)
    uc = copy(bt.unconverted[])
    for i in idx
        uc[i] = h == 1 ? (on, uc[i][2]) : (uc[i][1], on)
    end
    _assign!(bt.unconverted, uc)
    return bt
end

"Group (cluster) names of the table, in order of first appearance."
clusters(bt::BeamTable) = unique(bt.cluster[])

"""
    set_cluster!(bt::BeamTable, idx, name) -> Bool

Move the beams `idx` into the group `name` (a new group if no beam is in it yet), as
VisRad's "Move to Cluster". A group left without beams disappears.
"""
function set_cluster!(bt::BeamTable, idx, name)
    try
        idx = _check_set(bt, idx)
        s = strip(String(name))
        isempty(s) && throw(ArgumentError("give the group a name"))
        c = copy(bt.cluster[])
        c[idx] .= Symbol(s)
        _assign!(bt.cluster, c)
        bt.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        bt.error[] = _errmsg(err)
        return false
    end
end

"""
    rename_cluster!(bt::BeamTable, old, new) -> Bool

Move every beam of group `old` into group `new` ([`set_cluster!`](@ref)): a rename, or a
merge when `new` is another group's name. The beams' cones (`Beam.group`) stay. Refused
(with `error` set) for a group without beams or a blank name.
"""
rename_cluster!(bt::BeamTable, old, new) =
    set_cluster!(bt, findall(==(Symbol(old)), bt.cluster[]), new)

"""
    split_quad!(bt::BeamTable, quad) -> Bool

Replace a NIF quad that the table lists as one beam (`nif_quads`) by its four beams
(`nif_beams`, with separate ports and f/20.7 cones). Each beam gets the quad's aim,
defocus, detuning, spot, and group, and a quarter of its power, so the beams deposit from
separate ports and can be pointed apart (split quads). The quad's enabled flag and
unconverted-light participation carry over. Ports change, so the drive must be computed
again. The quad stays the unit of pointing and power, and its node and row edit the four
beams together ([`power_unit`](@ref)).
"""
function split_quad!(bt::BeamTable, quad::AbstractString)
    try
        bs = bt.beams[]
        i = findfirst(b -> b.quad == quad, bs)
        i === nothing && throw(ArgumentError("no quad $quad in the table"))
        count(b -> b.quad == quad, bs) == 1 ||
            throw(ArgumentError("quad $quad is already split into its beams"))
        any(b -> b.quad == quad, nif_beams()) || throw(ArgumentError("$quad is not a NIF quad"))
        _split_at!(bt, [i])
        return true
    catch err
        err isa ArgumentError || rethrow()
        bt.error[] = _errmsg(err)
        return false
    end
end

"""
    split_quads!(bt::BeamTable, idx = every beam) -> Int

Split every NIF quad that the table lists as one beam among the beams `idx` into its
four beams ([`split_quad!`](@ref)) in a single edit. The beams `idx` can be a group's
quads or the whole table. Return the number of split quads, or 0 with `error` set when
there is none to split.
"""
function split_quads!(bt::BeamTable, idx = eachindex(bt.beams[]))
    todo = quads_to_split(bt, idx)
    isempty(todo) && (bt.error[] = "these beams include no quad listed as a single beam"; return 0)
    _split_at!(bt, todo)
    return length(todo)
end

const _NIF_QUAD_NAMES = Ref{Union{Nothing,Set{String}}}(nothing)
# Return the NIF quad names, which are the quads that can be split and merged.
function _nif_quad_names()
    _NIF_QUAD_NAMES[] === nothing && (_NIF_QUAD_NAMES[] = Set(String(b.quad) for b in nif_quads()))
    return _NIF_QUAD_NAMES[]
end

"""
    quads_to_split(bt::BeamTable, idx = every beam) -> Vector{Int}
    quads_to_merge(bt::BeamTable, idx = every beam) -> Vector{String}

Return the targets of [`split_quads!`](@ref) and [`merge_quads!`](@ref) among the beams
`idx`. `quads_to_split` returns the table indices of NIF quads listed as one beam, and
`quads_to_merge` returns the names of NIF quads listed as their four beams.
"""
function quads_to_split(bt::BeamTable, idx = eachindex(bt.beams[]))
    bs = bt.beams[]
    sh = _quad_shares(bs)
    nif = _nif_quad_names()
    return Int[i for i in idx if sh[i] == 1 && bs[i].quad in nif]
end

@doc (@doc quads_to_split)
function quads_to_merge(bt::BeamTable, idx = eachindex(bt.beams[]))
    bs = bt.beams[]
    sh = _quad_shares(bs)
    nif = _nif_quad_names()
    return unique(String[bs[i].quad for i in idx if sh[i] == 0.25 && bs[i].quad in nif])
end

# Replace the quad beams at table indices `at` by their four beams each.
function _split_at!(bt::BeamTable, at)
    bs = bt.beams[]
    four = Dict{String,Vector{Beam{Float64}}}()
    for b in nif_beams()
        push!(get!(four, b.quad, Beam{Float64}[]), _float_beam(b))
    end
    S = Set(at)
    nb, keep = Beam{Float64}[], Int[]              # the new beams, and the old index of each
    for (i, q) in enumerate(bs)
        if i in S
            for b in four[q.quad]
                push!(nb, remake(b; aim = q.aim, defocus = q.defocus, dlambda = q.dlambda, spot = q.spot,
                                 power = q.power / 4, group = q.group))
                push!(keep, i)
            end
        else
            push!(nb, q)
            push!(keep, i)
        end
    end
    set_beams!(bt, nb; preset = bt.preset[], enabled = bt.enabled[][keep], cluster = bt.cluster[][keep],
               aim_frame = bt.aim_frame[][keep], aim_local = bt.aim_local[][keep],
               unconverted = bt.unconverted[][keep])
    return bt
end

"""
    merge_quad!(bt::BeamTable, quad) -> Bool

Replace the four beams of a NIF quad by the quad as one beam (`nif_quads`). The quad beam's
aim and defocus are the means over the four beams, and its power is their total. Its spot,
group, enabled flag, and unconverted-light participation come from the first beam.
"""
function merge_quad!(bt::BeamTable, quad::AbstractString)
    try
        bs = bt.beams[]
        count(b -> b.quad == quad, bs) == 4 || throw(ArgumentError("quad $quad is not split into four beams"))
        any(b -> b.quad == quad, nif_quads()) || throw(ArgumentError("$quad is not a NIF quad"))
        _merge_quads!(bt, [String(quad)])
        return true
    catch err
        err isa ArgumentError || rethrow()
        bt.error[] = _errmsg(err)
        return false
    end
end

"""
    merge_quads!(bt::BeamTable, idx = every beam) -> Int

Merge every NIF quad split into its four beams that has a beam among `idx` back into
one beam ([`merge_quad!`](@ref)), in one edit. Returns how many were merged (0, with
`error` set, when there is none).
"""
function merge_quads!(bt::BeamTable, idx = eachindex(bt.beams[]))
    quads = quads_to_merge(bt, idx)
    isempty(quads) && (bt.error[] = "these beams include no quad split into its four beams"; return 0)
    _merge_quads!(bt, quads)
    return length(quads)
end

# Replace the four beams of each of `quads` by the quad as one beam, at its first beam's row.
function _merge_quads!(bt::BeamTable, quads)
    bs = bt.beams[]
    tmpl = Dict(b.quad => b for b in nif_quads())
    nb = copy(bs)
    drop = Set{Int}()
    for quad in quads
        idx = findall(b -> b.quad == quad, bs)
        b1 = bs[idx[1]]
        nb[idx[1]] = remake(tmpl[quad]; aim = sum(bs[i].aim for i in idx) / 4,
                            defocus = sum(bs[i].defocus for i in idx) / 4, dlambda = b1.dlambda,
                            power = sum(bs[i].power for i in idx), spot = b1.spot, group = b1.group)
        union!(drop, idx[2:end])
    end
    keep = setdiff(eachindex(bs), drop)
    set_beams!(bt, nb[keep]; preset = bt.preset[], enabled = bt.enabled[][keep],
               cluster = bt.cluster[][keep], aim_frame = bt.aim_frame[][keep],
               unconverted = bt.unconverted[][keep])
    return bt
end
