# This file extends user frames beyond `add_frame!` with the port choices for a port
# frame and the coordinate transform between any two named frames, modeled on the VisRad
# coordinate transform tool. A frame can also be made from a transform.

"""
    port_choices(bt::BeamTable) -> Vector{NamedTuple}

Return the ports of the beam-table beams, one per port and sorted by name, as
`(; name, theta, phi)` in degrees. A port is named by its quad for NIF quads, or by its
beam otherwise. NIF quad angles come from the facility table
(`Briareus.port_angles(:nif, quad)`, the NIF User Guide port table), and other port
angles come from the beam (`port_angles`).
"""
function port_choices(bt::BeamTable)
    seen = Dict{String,NTuple{2,Float64}}()
    nif = bt.facility[] === :nif
    for b in bt.beams[]
        name = isempty(b.quad) ? b.name : b.quad
        haskey(seen, name) && continue
        θφ = nif && haskey(_NIF_QUAD_PORTS, name) ? port_angles(:nif, name) : port_angles(b)
        seen[name] = (Float64(θφ[1]), Float64(θφ[2]))
    end
    return [(; name, theta = seen[name][1], phi = seen[name][2]) for name in sort!(collect(keys(seen)))]
end

const _NIF_QUAD_PORTS = Dict(q => p for (p, q) in NIF_QUAD_NAMES)

"""
    facility_ports(bt::BeamTable) -> Vector{NamedTuple}

Return the diagnostic ports of the beam table's facility as `(; name, theta, phi, role,
alias, label)` (`Briareus.diagnostic_ports`), in the order of the facility table. `role`
is the manipulator on the port, such as `"DIM"`, or `""`, and `alias` is the port's other
name, such as `"P90-124"`, or `""`. `label` names a port with a role by the role and the
name that users know, such as `"DIM 90-78"` or `"TANDM 90-124"` for P90-123, and is `""`
for a port without a role. A facility without a diagnostic-port table has no ports.
"""
facility_ports(bt::BeamTable) = [_port_row(p) for p in diagnostic_ports(bt.facility[])]

_port_row(p) = (; p.name, p.theta, p.phi, p.role, p.alias,
                label = isempty(p.role) ? "" : p.role * " " * lstrip(isempty(p.alias) ? p.name : p.alias, 'P'))

"""
    find_port(bt::BeamTable, text) -> (; name, theta, phi, role, alias, label, beam)

Return the port called `text` for the beam table's facility, with its angles in degrees.
The name is a diagnostic port of the facility, written as `"P90-78"`, `"90-78"`, or
`"090-078"` (or an alias such as `"90-124"`); a NIF quad such as `"Q31B"`; or a beam port
of [`port_choices`](@ref). Letter case is ignored. `name` is the table name, and `role`,
`alias`, and `label` are those of [`facility_ports`](@ref), empty for a beam port. `beam`
is `true` for a beam port. An unknown name throws an `ArgumentError` whose message lists
the accepted forms.
"""
function find_port(bt::BeamTable, text::AbstractString)
    name = strip(text)
    facility = bt.facility[]
    d = diagnostic_port(facility, name)
    d === nothing || return (; _port_row(d)..., beam = false)
    quad = uppercase(name)
    if facility === :nif && haskey(_NIF_QUAD_PORTS, quad)
        θ, φ = port_angles(:nif, quad)
        return (; name = quad, theta = Float64(θ), phi = Float64(φ), role = "", alias = "", label = "", beam = true)
    end
    beams = port_choices(bt)
    k = findfirst(q -> lowercase(q.name) == lowercase(name), beams)
    k === nothing || return (; beams[k]..., role = "", alias = "", label = "", beam = true)
    throw(ArgumentError(_port_forms(bt, name)))
end

# The error message of `find_port`, with the name forms that the facility accepts.
function _port_forms(bt::BeamTable, name)
    beams = port_choices(bt)
    forms = String[]
    isempty(diagnostic_ports(bt.facility[])) || push!(forms, "a diagnostic port name (P90-78, 90-78, or 090-078)")
    if bt.facility[] === :nif
        push!(forms, "a quad name (Q31B)")
    elseif !isempty(beams)
        push!(forms, "a beam port name ($(first(beams).name))")
    end
    push!(forms, "the angles θ, φ")
    return "no port named \"$name\"; enter " * join(forms, ", ", length(forms) > 2 ? ", or " : " or ")
end

"""
    transform_coordinates(ts::TargetSetup, from, to, c; input = :cartesian,
                          output = :cartesian, direction = false) -> NTuple{3,Float64}

Coordinates in the design's frame `to` of the point (or, with `direction`, the vector)
with coordinates `c` in frame `from`: `Briareus.transform_point` on the design's frames
([`part_frames`](@ref)); `input` and `output` are one of [`PART_COORDINATES`](@ref).
An unknown frame is an `ArgumentError`.
"""
transform_coordinates(ts::TargetSetup, from::Symbol, to::Symbol, c; kwargs...) =
    transform_point(part_frames(ts), from, to, Tuple(Float64.(c)); kwargs...)

"""
    add_frame_from_transform!(ts::TargetSetup, from, to, c; input = :cartesian,
                              direction = false, name = nothing) -> Bool

Add a user frame ([`add_frame!`](@ref)) made from a transform, placed in frame `to`:
for a point `c` (in `from`, coordinates `input`) its origin is the point and its axes
are those of `from`; for a direction its origin is `to`'s and its `z` axis the
direction (its `x` the direction's θ̂ in `to`). A rejected frame sets `error` and
returns `false`.
"""
function add_frame_from_transform!(ts::TargetSetup, from::Symbol, to::Symbol, c; input::Symbol = :cartesian,
                                   direction::Bool = false, name = nothing)
    try
        fr = part_frames(ts)
        for f in (from, to)
            haskey(fr, f) || throw(ArgumentError("no frame named $f"))
        end
        if direction
            r, θ, φ = transform_point(fr[from], fr[to], Tuple(Float64.(c)); input, output = :spherical, direction = true)
            r > 0 || throw(ArgumentError("a frame's axis needs a nonzero direction"))
            return add_frame!(ts; name, frame = to, theta = θ, phi = φ)
        end
        x, y, z = transform_point(fr[from], fr[to], Tuple(Float64.(c)); input)
        θ, φ, ψ = _euler_angles(fr[to].R' * fr[from].R)
        return add_frame!(ts; name, frame = to, x, y, z, theta = θ, phi = φ, rotation = ψ)
    catch err
        err isa ArgumentError || rethrow()
        ts.error[] = _errmsg(err)
        return false
    end
end
