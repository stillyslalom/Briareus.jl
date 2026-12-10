# This file covers the beam rules of engagement in the window: the scan of the drive
# scenario against the default criteria of the design, the tier of each beam for the 3D
# view, the line about a selected beam, and the port map of the Outages tab with the
# hypothetical outage of the units picked on it.

"""
    ROEState

The beam rules of engagement of a session (`Briareus.roe_scan`). `report` is the report
of the last scan (a core `ROEReport`, or `nothing`), `notes` the lines about the criteria
that were used, `status` a line about the scan and `inputs` the target, beams, drive
scenario and `stands_for` ([`roe_stands_for`](@ref)) of that scan. `picked` lists the units (beams or quads, by name) of a
hypothetical outage, and `outage` its result (`Briareus.roe_outage`, or `nothing`).
"""
struct ROEState
    report::Observable{Union{Nothing,ROEReport}}
    notes::Observable{Vector{String}}
    status::Observable{String}
    inputs::Base.RefValue{Any}
    picked::Observable{Vector{String}}
    outage::Observable{Union{Nothing,ROEOutage}}
end

ROEState() = ROEState(Observable{Union{Nothing,ROEReport}}(nothing), Observable(String[]), Observable(""), Ref{Any}(nothing),
                      Observable(String[]), Observable{Union{Nothing,ROEOutage}}(nothing))

"""
    roe_stands_for(bt::BeamTable) -> Dict{String,Int}

Return the number of facility beams that each table beam represents, for the
`stands_for` keyword of `Briareus.roe_scan`. The count is 4 for each NIF quad listed as
one beam ([`quads_to_split`](@ref)). The scan of such a table then scores the loss of
each quad, and the loss of one of its four beams as a quarter of the quad power. Beams
that represent only themselves are omitted.
"""
function roe_stands_for(bt::BeamTable)
    bs = bt.beams[]
    return Dict{String,Int}(bs[i].name => 4 for i in quads_to_split(bt))
end

# The units of a report that hold beam `name`: the beam unit and the quad unit, where present.
function _roe_units(r::ROEReport, name::AbstractString)
    k = findfirst(==(name), r.beams)
    k === nothing && return Int[]
    return [i for i in eachindex(r.units) if k in r.units[i].beams]
end

"""
    roe_tiers(rs::ROEState) -> Dict{String,Symbol}

The tier (`:green`, `:amber` or `:red`) of each beam of the last scan, for the coloring
of the 3D view: the tier of the beam as a unit, or of its quad when the scan has no unit
for single beams. Empty before a scan.
"""
function roe_tiers(rs::ROEState)
    r = rs.report[]
    out = Dict{String,Symbol}()
    r === nothing && return out
    for name in r.beams
        us = _roe_units(r, name)
        isempty(us) && continue
        i = something(findfirst(i -> r.units[i].kind === :beam, us), 1)
        out[name] = r.tiers[us[i]]
    end
    return out
end

const _ROE_CRITERION_LABELS = Dict(
    :drive => "Drive flux", :hotspot_velocity => "Hot-spot velocity", :yield => "Yield", :face_flux => "Face flux",
    :face_rms => "Face nonuniformity", :Tr => "Radiation temperature", :balance => "Flux balance",
    :irradiance => "Foil irradiance", :irradiance_rms => "Foil nonuniformity", :centroid => "Foil centroid",
    :backlighter => "Backlighter signal", :illumination_rms => "Illumination nonuniformity",
    :corona_rms => "Corona nonuniformity", :ablation_pressure_rms => "Ablation pressure nonuniformity")

"""
    roe_criterion_label(c::ROECriterion) -> String

Return the display name of a rules-of-engagement criterion, such as "Face flux" for
`:face_flux` and "P2" for `:P2`. A name without a listed label is shown with spaces in
place of underscores and with a capital first letter.
"""
roe_criterion_label(c::ROECriterion) =
    get(() -> uppercasefirst(replace(String(c.name), '_' => ' ')), _ROE_CRITERION_LABELS, c.name)

# Lowercase a label for use inside a sentence, except a label whose second letter is not
# lowercase ("P2", "TCC").
_in_sentence(s::AbstractString) = occursin(r"^[A-Z][a-z]", s) ? lowercasefirst(s) : String(s)

# Join words as a list, as in "a and b" or "a, b, and c".
_word_list(ws) = length(ws) <= 2 ? join(ws, " and ") : join(ws, ", ", ", and ")

"""
    roe_value_text(c::ROECriterion, x) -> String

Format a score or threshold `x` for criterion `c` with its unit. A fraction is shown as a
percentage ("0.75%", "1.2% of P0"), and a value in km/s, eV, or mm is shown with that unit.
"""
function roe_value_text(c::ROECriterion, x::Real)
    pct = @sprintf("%.3g%%", 100x)
    c.label in ("fraction", "balance") && return pct
    startswith(c.label, "of ") && return pct * " " * c.label
    return isempty(c.label) ? @sprintf("%.3g", x) : @sprintf("%.3g %s", x, c.label)
end

# Format the binding criterion and its score, such as "face flux is 0.75% (green ≤ 2%, amber ≤ 5%)".
function _roe_binding_text(c::ROECriterion, score::Real; thresholds::Bool = true)
    s = string(_in_sentence(roe_criterion_label(c)), " is ", roe_value_text(c, score))
    thresholds || return s
    return string(s, " (green ≤ ", roe_value_text(c, c.green), ", amber ≤ ", roe_value_text(c, c.amber), ")")
end

"""
    roe_beam_text(rs::ROEState, name) -> String

Describe beam `name` in the last scan, with one sentence for the beam and one for its
quad. Each sentence contains the outage tier, binding score, thresholds, and number of
pairs in which a joint loss is worse. The result is empty
before a scan and for a beam that the scan left out.
"""
function roe_beam_text(rs::ROEState, name::AbstractString)
    r = rs.report[]
    r === nothing && return ""
    parts = String[]
    for i in _roe_units(r, name)
        u, o = r.units[i], r.singles[i]
        s = string("Losing ", u.kind, " ", u.name, " is ", r.tiers[i], ": ",
                   _roe_binding_text(r.criteria[o.binding], o.scores[o.binding]), ".")
        n = length(r.caveats[i])
        n > 0 && (s *= string(" In ", counted(n, "pair"), ", losing it together with another unit is worse."))
        push!(parts, s)
    end
    return join(parts, " ")
end

"""
    roe_marks(rs::ROEState) -> Vector{NamedTuple}

The marks of the port map of the Outages tab (`Briareus.port_map` of the beams of the
last scan, by quad when the scan has quad units), each with its `tier` (`:green`,
`:amber`, `:red`, or `:none` for a mark that the scan left out), the worst tier `beam` of
the single beams of the mark (the tier of a beam mark, or of the beam units within a
quad, `:none` without them) and whether it or one of those beams is `picked` for the
hypothetical outage. Empty before a scan.
"""
function roe_marks(rs::ROEState)
    r = rs.report[]
    r === nothing && return NamedTuple[]
    beams = rs.inputs[][2]
    by = any(u -> u.kind === :quad, r.units) ? :quad : :beam
    unit(name) = findfirst(u -> u.name == name, r.units)
    tier(name) = (i = unit(name); i === nothing ? :none : r.tiers[i])
    # the beam units within the unit of a mark
    within(i) = r.units[i].kind === :beam ? [i] :
                [j for j in eachindex(r.units) if r.units[j].kind === :beam && r.units[j].beams ⊆ r.units[i].beams]
    function beam_tier(name)
        i = unit(name)
        i === nothing && return :none
        ts = r.tiers[within(i)]
        return isempty(ts) ? :none : ts[argmax(map(t -> t === :green ? 1 : t === :amber ? 2 : 3, ts))]
    end
    function picked(name)
        name in rs.picked[] && return true
        i = unit(name)
        return i !== nothing && any(j -> r.units[j].name in rs.picked[], within(i))
    end
    # the badge of the role of each mark, when the marks have more than one role
    role(name) = (i = unit(name); i === nothing ? :none : r.units[i].role)
    ms = port_map(beams; by)
    roles = [role(m.name) for m in ms]
    bs = length(unique(roles)) > 1 ? role_badges(roles) : Dict{Symbol,String}()
    return [(; m..., tier = tier(m.name), beam = beam_tier(m.name), picked = picked(m.name), role = roles[k],
             badge = get(bs, roles[k], "")) for (k, m) in enumerate(ms)]
end

"""
    roe_port_drawing(rs::ROEState, t = nothing) -> Union{Nothing,NamedTuple}

Return the port map data for the Outages tab, as `(; marks, legend)`, or `nothing` before
a scan. With target `t`, parts are labeled by [`component_text`](@ref). Each mark
([`roe_marks`](@ref)) has a `name` and a position `x`, `y` on the unit disk of its
hemisphere, and `upper` is true for the upper hemisphere. `tier` is the mark's tier,
`beam` is the tier of its single beams, and `picked` is true when the mark belongs to the
hypothetical outage. `role` is the mark's role, and `badge` is the role badge
(`Briareus.role_badges`), which is empty when every mark has the same role. `text` is the
line shown when the pointer is over the mark.

`legend` is the drawing's key. Its `tiers` are the tiers on the map, each with its meaning
(`(; tier, label)`), and its `notes` are lines about marks, inner dots, picked marks, and
badges.
"""
function roe_port_drawing(rs::ROEState, t = nothing)
    ms = roe_marks(rs)
    isempty(ms) && return nothing
    part(role) = _in_sentence(t === nothing ? component_label(role) : component_text(t, role))
    function text(m)
        s = string(m.name, ": ", m.tier, " if lost")
        m.beam in (:none, m.tier) || (s *= string(", ", m.beam, " if one beam is lost"))
        return m.role === :none ? s : string(s, "; most light is absorbed on ", part(m.role))
    end
    unit = any(u -> u.kind === :quad, rs.report[].units) ? "quad" : "beam"
    meaning = Dict(:green => "Green: may drop", :amber => "Amber: needs approval", :red => "Red: critical",
                   :none => "Gray: not scored")
    tiers = [(; tier = String(t), label = meaning[t]) for t in (:green, :amber, :red, :none) if any(m -> m.tier === t, ms)]
    notes = ["Each disk is one $unit. Its color is the outage tier if that $unit is lost."]
    any(m -> !(m.beam in (:none, m.tier)), ms) &&
        push!(notes, "An inner dot's color is the outage tier if only one beam of the quad is lost.")
    push!(notes, "Disks with a thick outline are in the hypothetical outage.")
    badges = unique((m.badge, m.role) for m in ms if !isempty(m.badge))
    isempty(badges) || push!(notes, "Each badge is an abbreviation for the part where most of the light is absorbed: " *
                                    _word_list([string(b, " for ", part(r)) for (b, r) in badges]) * ".")
    return (; marks = [(; name = String(m.name), x = m.x, y = m.y, upper = m.hemisphere === :upper,
                        tier = String(m.tier), beam = String(m.beam), picked = m.picked,
                        badge = String(m.badge), role = String(m.role), text = text(m)) for m in ms],
            legend = (; tiers, notes))
end

"""
    roe_outage_rows(rs::ROEState) -> Vector{NamedTuple}

Return one row per criterion for the hypothetical outage in the Outages tab. The result is
empty without an outage. Each row has these fields:

- `criterion`: the display name ([`roe_criterion_label`](@ref)).
- `score` and `label`: the score and its unit label.
- `green`, `amber`, and `tier`: the thresholds and the resulting tier.
- `binding`: `true` for the criterion that sets the outage tier.
- `texts`: the score and thresholds formatted for display ([`roe_value_text`](@ref)).
"""
function roe_outage_rows(rs::ROEState)
    r, o = rs.report[], rs.outage[]
    (r === nothing || o === nothing) && return NamedTuple[]
    return [(; criterion = roe_criterion_label(c), score = o.scores[k], label = c.label, green = c.green, amber = c.amber,
             tier = o.tiers[k], binding = k == o.binding,
             texts = (; score = roe_value_text(c, o.scores[k]), green = roe_value_text(c, c.green),
                      amber = roe_value_text(c, c.amber))) for (k, c) in enumerate(r.criteria)]
end

"""
    roe_outage_text(rs::ROEState) -> String

Describe the hypothetical outage in the Outages tab with the picked units, number of
facility beams lost, outage tier, and binding score. The result is empty without picked
units.
"""
function roe_outage_text(rs::ROEState)
    isempty(rs.picked[]) && return ""
    o, r = rs.outage[], rs.report[]
    units = _word_list(rs.picked[])
    (o === nothing || r === nothing) &&
        return string(units, length(rs.picked[]) == 1 ? " is" : " are", " in the hypothetical outage.")
    held = length(rs.inputs[]) > 3 ? rs.inputs[][4] : Dict{String,Int}()
    n = round(Int, sum(f * get(held, r.beams[b], 1) for (b, f) in zip(o.beams, o.shares)))
    return string("Losing ", units, " (", counted(n, "beam"), ") is ", o.tier, ": ",
                  _roe_binding_text(r.criteria[o.binding], o.scores[o.binding]; thresholds = false), ".")
end
