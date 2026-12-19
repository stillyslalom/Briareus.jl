# This file defines facility beam configurations.

"""
    beams_from_table(rows; spot, fnumber, aperture, power) -> Vector{Beam}

Build beams from rows (NamedTuples or Dicts) with keys `name`, `theta`, `phi`
(degrees) and optionally `group`, `quad`, `power`, `aim`, `defocus`, `fnumber`,
`aperture`, `spot`. The keyword arguments supply defaults for rows that lack them; each
may be a value or a function `row -> value`.
"""
function beams_from_table(rows; spot = SuperGaussianSpot(0.5), fnumber = 20.0, aperture = :round,
                          power = 1.0)
    _get(r, k, default) = haskey(r, k) ? r[k] : (default isa Function ? default(r) : default)
    return [Beam(string(r[:name]); theta = r[:theta], phi = r[:phi],
                 group = _get(r, :group, :none), quad = string(_get(r, :quad, "")),
                 power = _get(r, :power, power), aim = _get(r, :aim, (0.0, 0.0, 0.0)),
                 defocus = _get(r, :defocus, 0.0), fnumber = _get(r, :fnumber, fnumber),
                 aperture = _get(r, :aperture, aperture), spot = _get(r, :spot, spot))
            for r in rows]
end

# ---------------------------------------------------------------------------------------
# NIF
# ---------------------------------------------------------------------------------------

# Indirect-drive quad ports (port number, θ, φ in degrees), NIF User Guide §4.1,
# Table 4-1, where port 63 is misprinted as "62". The lower ports are (180-θ, 360-φ) of
# the upper ports.
const NIF_PORTS = (
    (1, 23.5, 78.75), (2, 23.5, 168.75), (3, 23.5, 258.75), (4, 23.5, 348.75),
    (5, 30.58, 34.33), (6, 30.0, 123.75), (7, 30.58, 214.33), (8, 30.0, 303.75),
    (9, 44.5, 16.29), (10, 44.5, 62.46), (11, 44.5, 106.29), (12, 44.5, 152.46),
    (13, 44.5, 196.29), (14, 44.5, 242.46), (15, 44.5, 286.29), (16, 44.5, 332.46),
    (17, 50.0, 39.67), (18, 50.0, 84.38), (19, 50.0, 129.38), (20, 50.0, 174.38),
    (21, 50.0, 219.67), (22, 50.0, 264.38), (23, 50.0, 309.38), (24, 50.0, 354.38),
    (49, 130.0, 5.62), (50, 130.0, 50.62), (51, 130.0, 95.62), (52, 130.0, 140.33),
    (53, 130.0, 185.62), (54, 130.0, 230.62), (55, 130.0, 275.62), (56, 130.0, 320.33),
    (57, 135.5, 27.54), (58, 135.5, 73.71), (59, 135.5, 117.54), (60, 135.5, 163.71),
    (61, 135.5, 207.54), (62, 135.5, 253.71), (63, 135.5, 297.54), (64, 135.5, 343.71),
    (65, 150.0, 56.25), (66, 149.42, 145.67), (67, 150.0, 236.25), (68, 149.42, 325.67),
    (69, 156.5, 11.25), (70, 156.5, 101.25), (71, 156.5, 191.25), (72, 156.5, 281.25),
)

"""
    NIF_DIAGNOSTIC_PORTS

The 110 diagnostic ports of the NIF target chamber, as `(name, θ, φ, size)`. The fields
are the name, such as `"P143-274"`, the polar angle and azimuth in degrees, and the port
diameter in mm. They come from the NIF User Guide (2024-09), Table 5-1, transcribed from
the page images as published. A name rounds its angles: `"P116-250"` is at θ 116.8°,
φ 250.5°, and `"P121-83"` at θ 120.5°. [`port_angles`](@ref)`(:nif, "P143-274")` looks a
port up by name.
"""
const NIF_DIAGNOSTIC_PORTS = (
    ("P0-0", 0.0, 0.0, 533.4), ("P7-0", 7.0, 0.0, 482.6), ("P7-60", 7.0, 60.0, 482.6),
    ("P7-120", 7.0, 120.0, 482.6), ("P7-180", 7.0, 180.0, 482.6), ("P7-240", 7.0, 240.0, 482.6),
    ("P7-300", 7.0, 300.0, 482.6), ("P18-33", 18.0, 33.75, 254.0), ("P18-123", 18.0, 123.75, 254.0),
    ("P18-213", 18.0, 213.75, 254.0), ("P18-303", 18.0, 303.75, 254.0), ("P36-94", 36.75, 94.0, 254.0),
    ("P36-176", 36.75, 176.0, 533.4), ("P36-274", 36.75, 274.0, 254.0), ("P36-356", 36.75, 356.0, 533.4),
    ("P56-113", 56.0, 113.0, 254.0), ("P56-190", 56.0, 190.0, 254.0), ("P63-70", 63.2, 70.5, 533.4),
    ("P63-230", 63.0, 230.0, 177.8), ("P63-300", 63.0, 300.0, 177.8), ("P64-5", 64.0, 5.0, 533.4),
    ("P64-20", 64.0, 20.0, 533.4), ("P64-39", 64.0, 39.38, 533.4), ("P64-60", 64.0, 60.0, 533.4),
    ("P64-84", 64.0, 84.38, 533.4), ("P64-100", 64.0, 100.0, 533.4), ("P64-111", 64.0, 111.0, 533.4),
    ("P64-136", 64.0, 136.0, 533.4), ("P64-185", 64.0, 185.62, 533.4), ("P64-200", 64.0, 200.0, 533.4),
    ("P64-219", 64.0, 219.0, 533.4), ("P64-241", 64.0, 241.0, 533.4), ("P64-253", 64.0, 253.0, 533.4),
    ("P64-275", 64.0, 275.62, 533.4), ("P64-292", 64.0, 292.0, 533.4), ("P64-309", 64.0, 309.38, 533.4),
    ("P64-330", 64.0, 330.0, 533.4), ("P64-350", 64.0, 350.0, 533.4), ("P65-343", 65.0, 343.0, 254.0),
    ("P77-5", 77.5, 5.62, 482.6), ("P77-35", 77.5, 35.62, 482.6), ("P77-65", 77.5, 65.62, 482.6),
    ("P77-95", 77.5, 95.62, 482.6), ("P77-125", 77.5, 125.62, 482.6), ("P77-185", 77.5, 185.62, 482.6),
    ("P77-215", 77.5, 215.62, 482.6), ("P77-245", 77.5, 245.62, 482.6), ("P77-305", 77.5, 305.62, 482.6),
    ("P77-335", 77.5, 335.62, 482.6), ("P90-3", 90.0, 3.0, 533.4), ("P90-33", 90.0, 33.75, 533.4),
    ("P90-45", 90.0, 45.0, 533.4), ("P90-78", 90.0, 78.75, 533.4), ("P90-89", 90.0, 89.0, 533.4),
    ("P90-100", 90.0, 100.0, 533.4), ("P90-110", 90.0, 110.0, 533.4), ("P90-123", 90.0, 123.75, 533.4),
    ("P90-135", 90.0, 135.0, 533.4), ("P90-164", 90.0, 164.0, 533.4), ("P90-174", 90.0, 174.0, 533.4),
    ("P90-183", 90.0, 183.0, 533.4), ("P90-213", 90.0, 213.75, 533.4), ("P90-225", 90.0, 225.0, 533.4),
    ("P90-258", 90.0, 258.75, 533.4), ("P90-303", 90.0, 303.75, 533.4), ("P90-315", 90.0, 315.0, 533.4),
    ("P90-348", 90.0, 348.75, 533.4), ("P102-24", 102.5, 24.38, 482.6), ("P102-54", 102.5, 54.38, 482.6),
    ("P102-84", 102.5, 84.38, 482.6), ("P102-114", 102.5, 114.38, 482.6), ("P102-144", 102.5, 144.38, 482.6),
    ("P102-174", 102.5, 174.38, 482.6), ("P102-204", 102.5, 204.38, 482.6), ("P102-234", 102.5, 234.38, 482.6),
    ("P102-354", 102.5, 354.38, 482.6), ("P105-320", 105.0, 320.0, 533.4), ("P110-80", 110.0, 80.0, 254.0),
    ("P110-145", 110.0, 145.0, 254.0), ("P116-5", 116.0, 5.62, 533.4), ("P116-20", 116.0, 20.0, 533.4),
    ("P116-39", 116.0, 39.38, 533.4), ("P116-61", 116.0, 61.0, 533.4), ("P116-95", 116.0, 95.62, 533.4),
    ("P116-112", 116.0, 112.0, 533.4), ("P116-129", 116.0, 129.38, 533.4), ("P116-150", 116.0, 150.0, 533.4),
    ("P116-170", 116.0, 170.0, 533.4), ("P116-185", 116.0, 185.0, 533.4), ("P116-200", 116.0, 200.0, 533.4),
    ("P116-219", 116.0, 219.38, 533.4), ("P116-240", 116.0, 240.0, 533.4), ("P116-264", 116.0, 264.38, 533.4),
    ("P116-291", 116.0, 291.0, 533.4), ("P116-316", 116.0, 316.0, 950.8), ("P116-335", 116.0, 335.0, 533.4),
    ("P116-350", 116.0, 350.0, 533.4), ("P117-50", 117.0, 50.0, 177.8), ("P117-140", 117.0, 140.0, 177.8),
    ("P116-250", 116.8, 250.5, 533.4), ("P121-83", 120.5, 83.0, 533.4), ("P123-305", 123.0, 305.0, 254.0),
    ("P143-94", 143.25, 94.0, 533.4), ("P143-176", 143.25, 176.0, 254.0), ("P143-274", 143.25, 274.0, 533.4),
    ("P143-356", 143.25, 356.0, 254.0), ("P161-56", 161.0, 56.25, 254.0), ("P161-146", 161.0, 146.25, 254.0),
    ("P161-236", 161.0, 236.25, 254.0), ("P161-326", 161.0, 326.25, 254.0),
)

# Returns the table name of a diagnostic port written as "P143-274", "P 143-274",
# "143-274", or "090-078", or `nothing` when the text has another form. An alias of
# `NIF_PORT_ALIASES`, such as "90-124", returns the table name that it stands for.
function _diagnostic_port_key(name::AbstractString)
    m = match(r"^\s*[Pp]?\s*(\d{1,3})-(\d{1,3})\s*$", name)
    m === nothing && return nothing
    key = "P" * string(parse(Int, m.captures[1])) * "-" * string(parse(Int, m.captures[2]))
    return get(Dict(NIF_PORT_ALIASES), key, key)
end

# Returns the row of a diagnostic port by name, such as "P143-274", "P 143-274",
# "143-274" or "090-078", or `nothing` when the name is not of that form.
function _nif_diagnostic_port(name::AbstractString)
    key = _diagnostic_port_key(name)
    key === nothing && return nothing
    k = findfirst(r -> r[1] == key, NIF_DIAGNOSTIC_PORTS)
    k === nothing && throw(KeyError(name))
    return NIF_DIAGNOSTIC_PORTS[k]
end

"""
    NIF_PORT_ROLES

The NIF diagnostic ports that carry a manipulator, as `port => role` pairs. The NIF User
Guide (nifuserguide.llnl.gov) places the three diagnostic instrument manipulators (DIMs)
at ports 0-0, 90-78, and 90-315 (§5.3) and the two target and diagnostic manipulators
(TANDMs) at 90-348 and 90-124 (§5.4.3). The second TANDM port, which the guide's text
calls 90-124, is the port at φ 123.75° that Table 5-1 lists as P90-123
([`NIF_PORT_ALIASES`](@ref)). The two target
positioners (TARPOS, at 90-239 and 90-015, §5.4.1) are not diagnostic ports in Table 5-1,
so they have no entry.
"""
const NIF_PORT_ROLES = ("P0-0" => "DIM", "P90-78" => "DIM", "P90-315" => "DIM",
                        "P90-123" => "TANDM", "P90-348" => "TANDM")

"""
    NIF_PORT_ALIASES

Other names of NIF diagnostic ports, as `alias => table name` pairs. The NIF User Guide's
text (§5.4.3) and published diagnostic papers name the second TANDM port 90-124, while
Table 5-1 lists it as P90-123 at φ 123.75°: the table's names truncate the azimuth, and
the text rounds it. The identification is inferred from the angles, because P90-123 is
the only equatorial port in Table 5-1 within 11° of φ 124°. [`port_angles`](@ref) and
[`diagnostic_port`](@ref) accept an alias in each name form, such as `"90-124"`.
"""
const NIF_PORT_ALIASES = ("P90-124" => "P90-123",)

const _PortRow = NamedTuple{(:name, :theta, :phi, :diameter, :role, :alias),
                            Tuple{String,Float64,Float64,Float64,String,String}}

"""
    diagnostic_ports(facility) -> Vector{NamedTuple}

Returns the diagnostic ports of a facility as `(; name, theta, phi, diameter, role,
alias)`, in the order of the facility table. The angles are in degrees and the diameter
in mm. `role` is the manipulator on the port from [`NIF_PORT_ROLES`](@ref), such as
`"DIM"`, or `""` for a port without one. `alias` is the port's other name from
[`NIF_PORT_ALIASES`](@ref), such as `"P90-124"`, or `""`. Only `:nif` has a table
([`NIF_DIAGNOSTIC_PORTS`](@ref)), and any other facility returns an empty vector.
"""
function diagnostic_ports(facility::Symbol)
    facility === :nif || return _PortRow[]
    roles = Dict(NIF_PORT_ROLES)
    aliases = Dict(t => a for (a, t) in NIF_PORT_ALIASES)
    return [_PortRow((r[1], r[2], r[3], r[4], get(roles, r[1], ""), get(aliases, r[1], "")))
            for r in NIF_DIAGNOSTIC_PORTS]
end
diagnostic_ports(facility::AbstractString) = diagnostic_ports(Symbol(facility))

"""
    diagnostic_port(facility, name) -> NamedTuple or nothing

Returns the diagnostic port called `name` as a row of [`diagnostic_ports`](@ref), or
`nothing` when the facility has no such port. The name may be written as `"P90-78"`,
`"P 90-78"`, `"90-78"`, or `"090-078"`, and it may be an alias of
[`NIF_PORT_ALIASES`](@ref), such as `"90-124"` for P90-123.
"""
function diagnostic_port(facility::Symbol, name::AbstractString)
    key = _diagnostic_port_key(name)
    key === nothing && return nothing
    ports = diagnostic_ports(facility)
    k = findfirst(p -> p.name == key, ports)
    return k === nothing ? nothing : ports[k]
end
diagnostic_port(facility::AbstractString, name::AbstractString) = diagnostic_port(Symbol(facility), name)

function _nif_cone(θ)
    c = min(θ, 180 - θ)
    c < 27 ? :inner23 : c < 37 ? :inner30 : c < 47 ? :outer44 : :outer50
end

# Best-focus CPP spots (1/e semi-axes in mm) from the measured profiles of the LMF file
# phase-plate-table-updated-10-15-2020.xlsx (sheet "Measured profiles"). These are
# super-Gaussian fits `exp(-½ρⁿ)` to beam-normal TAS images of rod shot N151022-002-006,
# averaged per cone, and their tabulated radii are half widths at half maximum. They are
# converted here to the 1/e semi-axes of `exp(-ρⁿ)` by a = r_HWHM / (ln 2)^(1/n). The
# CPPs are Rev3 Inner (23.5°), 1.0 Rev1a Inner (30°), Rev3 Outer (44.5°) and Rev1 Outer
# (50°). The major axis is horizontal (along φ̂ of the port), and the minor axis lies in
# the polar plane.
const NIF_SPOTS = Dict(
    :inner23 => (major = 0.88585 / log(2)^(1 / 7.37167), minor = 0.65579 / log(2)^(1 / 7.37167),
                 order = 7.37167),
    :inner30 => (major = 0.85838 / log(2)^(1 / 8.046), minor = 0.60591 / log(2)^(1 / 8.046),
                 order = 8.046),
    :outer44 => (major = 0.63727 / log(2)^(1 / 4.7925), minor = 0.37234 / log(2)^(1 / 4.7925),
                 order = 4.7925),
    :outer50 => (major = 0.61910 / log(2)^(1 / 4.51833), minor = 0.36187 / log(2)^(1 / 4.51833),
                 order = 4.51833),
)

"""
    nif_spot(cone; scale = 1.0)

Best-focus CPP spot for a NIF cone (`:inner23`, `:inner30`, `:outer44`, `:outer50`),
with the major axis along φ̂ of the port and the minor axis along θ̂.
"""
function nif_spot(cone::Symbol; scale = 1.0)
    s = NIF_SPOTS[cone]
    return SuperGaussianSpot(scale * s.major, scale * s.minor; order = s.order, angle = π / 2)
end
nif_spot(cone::AbstractString; kwargs...) = nif_spot(Symbol(cone); kwargs...)

# Quad names of the NIF ports, taken from the LMF chamber-geometry figures 3 (top quads)
# and 4 (bottom quads). Both are top views with φ counterclockwise from Switchyard 1
# (https://lmf.llnl.gov/for-users/experimental-capabilities/chamber-geometry, LLNL
# 2012-040636 / 2012-040642). Each label was located by its projected radius (∝ sin θ,
# which separates the cones) and azimuth, and assigned to the nearest port of that cone.
# All 48 assignments are distinct and within 9° of the tabulated azimuth. The label
# "FABS (130-186)_36B" in the figure fixes the orientation of the bottom view
# (Q36B = port 53).
"""
    NIF_QUAD_NAMES

NIF quad name of each indirect-drive chamber port (`Dict(port => "Q11T", …)`), taken
from the labeled LMF chamber-geometry figures; see `nif_port`, `nif_bundle`.
"""
const NIF_QUAD_NAMES = Dict(
    1 => "Q15T", 2 => "Q42T", 3 => "Q33T", 4 => "Q24T",
    5 => "Q13T", 6 => "Q41T", 7 => "Q36T", 8 => "Q26T",
    9 => "Q14T", 10 => "Q12T", 11 => "Q43T", 12 => "Q45T",
    13 => "Q35T", 14 => "Q32T", 15 => "Q25T", 16 => "Q22T",
    17 => "Q11T", 18 => "Q16T", 19 => "Q46T", 20 => "Q44T",
    21 => "Q34T", 22 => "Q31T", 23 => "Q23T", 24 => "Q21T",
    49 => "Q13B", 50 => "Q11B", 51 => "Q41B", 52 => "Q46B",
    53 => "Q36B", 54 => "Q34B", 55 => "Q26B", 56 => "Q23B",
    57 => "Q14B", 58 => "Q12B", 59 => "Q43B", 60 => "Q45B",
    61 => "Q35B", 62 => "Q32B", 63 => "Q25B", 64 => "Q22B",
    65 => "Q16B", 66 => "Q44B", 67 => "Q31B", 68 => "Q21B",
    69 => "Q15B", 70 => "Q42B", 71 => "Q33B", 72 => "Q24B",
)

"""
    nif_port(quad) -> Int

Chamber port number of a NIF quad name such as `"Q31B"` (see `NIF_QUAD_NAMES`).
"""
function nif_port(quad::AbstractString)
    for (p, q) in NIF_QUAD_NAMES
        q == quad && return p
    end
    throw(KeyError(quad))
end

"""
    nif_bundle(beam_or_quad) -> String

Bundle of a NIF quad or beam, given by the cluster and bundle digits of its quad name,
e.g. `"31"` for Q31T and Q31B. The two quads of a bundle lie in opposite hemispheres and
need not share a cone.
"""
nif_bundle(quad::AbstractString) = quad[2:3]
nif_bundle(b::Beam) = nif_bundle(b.quad)

"""
    nif_bundles(beams) -> Dict{String,Vector{Int}}

Indices of `beams` (NIF quads or beams) belonging to each bundle.
"""
function nif_bundles(beams::AbstractVector{<:Beam})
    out = Dict{String,Vector{Int}}()
    for (i, b) in enumerate(beams)
        push!(get!(out, nif_bundle(b), Int[]), i)
    end
    return out
end

"""
    nif_quads(; power = 8.0, fnumber = 7.9, aperture = :quad, spot = nif_spot)

The 48 indirect-drive NIF quads as single beams (`power` in TW per quad, i.e. four
beamlines). Port angles are the NIF User Guide table; `group` is the cone (`:inner23`,
`:inner30`, `:outer44`, `:outer50`, shared by top and bottom), and `name` and `quad` are
the quad name (e.g. `"Q31B"`, see `NIF_QUAD_NAMES`; `nif_port`, `nif_bundle`). `spot`
maps a cone to its `SuperGaussianSpot`.

A quad is a 2 × 2 array of square beams with gaps between them, and the default
`aperture = :quad` is that array ([`Beam`](@ref)). Each beam is a square at f/20.7 whose
axis has the direction of the LMF beam table, so the beam centers lie ±0.0411 rad from
the quad axis along θ̂ and ±0.0362 rad along φ̂. The array is 0.131 rad wide along θ̂
and 0.121 rad along φ̂, or f/7.7 by f/8.3. `fnumber` is the round cone of the beam
envelopes, and `aperture = :round` also deposits through that cone.
"""
function nif_quads(; power = 8.0, fnumber = 7.9, aperture = :quad, spot = nif_spot)
    rows = [(name = NIF_QUAD_NAMES[p], theta = θ, phi = φ, group = _nif_cone(θ),
             quad = NIF_QUAD_NAMES[p],
             spot = spot(_nif_cone(θ))) for (p, θ, φ) in NIF_PORTS]
    return beams_from_table(rows; fnumber, aperture, power)
end

"""
    nif_beams(; power = 2.0, fnumber = 20.7, aperture = :square, spot = nif_spot,
              spot_frame = :beam)

All 192 indirect-drive NIF beams with their individual directions from the LMF beam
table (`data/nif_beams.csv`, transcribed from beam-port-locations-updated-10-15-2020.xlsx
of the LMF Shot RI Resources). Names are the facility beam names, `"B111"`–`"B468"`,
with bundle `xy` and beam `z`; beams 1–4 form quad QxyT and beams 5–8 quad QxyB. `quad`
is the quad name and `group` the cone. The mean direction of the four beams of each quad
is its port direction to within 0.004°.

`spot` maps a cone to its spot, whose `angle` is measured in the frame `spot_frame`.
With `:beam` the frame is the port θ̂ and φ̂ of the beam. With `:quad` it is that of the
quad port, and the spot is turned about the beam axis by the angle between φ̂ of the
quad port and φ̂ of the beam (1.6–5.3°, with a sign that varies by beam). This is how
VisRad orients the phase-plate spot of a NIF beam. The VisRad beams are
`nif_beams(; spot = visrad_spot, spot_frame = :quad)` ([`visrad_spot`](@ref)).
Whether the facility spots follow the quad frame is not established.

A NIF beam is square at the final optics, and its unconverted light reaches the target
as square footprints (NIF User Guide §4.5). The default `aperture = :square` models that
shape ([`Beam`](@ref)), with `fnumber` as the focal length divided by the side of the
square. `aperture = :round` is the disk of the same width.
"""
function nif_beams(; power = 2.0, fnumber = _NIF_BEAM_FNUMBER, aperture = :square, spot = nif_spot,
                   spot_frame::_Name = :beam)
    spot_frame = _sym(spot_frame)
    spot_frame in (:beam, :quad) || throw(ArgumentError("spot_frame is :beam or :quad, got :$spot_frame"))
    rows = NamedTuple[]
    for r in _nif_beam_table()
        cone = _nif_cone(r.theta)
        push!(rows, (name = r.beam, theta = r.theta, phi = r.phi, group = cone,
                     quad = "Q" * r.bundle * r.hemisphere, spot = spot(cone)))
    end
    beams = beams_from_table(rows; fnumber, aperture, power)
    spot_frame === :beam && return beams
    return [remake(b; spot = _vr_turn(b.spot, _vr_reference_angle(b))) for b in beams]
end

"""
    nif_beams(quads; fnumber = 20.7, spot = nothing, spot_frame = :beam) -> Vector{Beam}

The facility beams of NIF quads, such as a re-pointed quad model, with the beams named
and `quad`-named as by `nif_quads`. Each quad gives its four beams, in its order, from
the LMF beam table. The beams have the aim, defocus, `dlambda`, wavelength and `group`
of the quad and a quarter of its power. `spot` is `nothing`, in which case each beam
takes the spot of its quad, or a function of the cone, as for `nif_beams()`.
`spot_frame` is the frame of its `angle` (`:beam` or `:quad`, see `nif_beams()`). The
beams of a quad with a `:quad` aperture are square, and the beams of any other quad have
the aperture of the quad. `nif_beams(nif_quads())` contains the beams of `nif_beams()`.

The beams of a quad model then serve as a template for a reader of a per-beam pointing
table. An SST export (aims and defocus per beam) applied to the beams of the quads is
`read_visrad_sst(path; template = nif_beams(quads))`, which keeps the quarter of the quad
power and the `dlambda` of each beam. [`nif_quads`](@ref)`(beams)` converts back to
quads.
"""
function nif_beams(quads::AbstractVector{<:Beam}; fnumber = 20.7, spot = nothing,
                   spot_frame::_Name = :beam)
    spot_frame = _sym(spot_frame)
    spot_frame in (:beam, :quad) || throw(ArgumentError("spot_frame is :beam or :quad, got :$spot_frame"))
    table = Dict(b.name => b for b in nif_beams(; fnumber))
    members = _nif_quad_members()
    out = Beam[]
    for q in quads
        haskey(members, q.quad) ||
            throw(ArgumentError("beam $(q.name) is not a NIF quad (quad name \"$(q.quad)\")"))
        T = typeof(q.power)
        for n in members[q.quad]
            bt = table[n]
            sp = spot === nothing ? q.spot : spot(bt.group)
            b = Beam{T}(bt.name, bt.port, SVector{3,T}(q.aim), q.power / 4, q.defocus,
                        _retype(sp, T), Float64(fnumber), q.aperture === :quad ? :square : q.aperture,
                        q.group, q.quad,
                        q.wavelength, q.dlambda)
            spot_frame === :quad && (b = remake(b; spot = _vr_turn(b.spot, _vr_reference_angle(b))))
            push!(out, b)
        end
    end
    return identity.(out)
end

"""
    nif_quads(beams; fnumber = 7.9, spot = nothing, spot_frame = :beam) -> Vector{Beam}

NIF quads from their facility beams, named by `nif_beams`, with any subset of the four
beams of a quad. The result has one quad per `quad` name, in the order of the first
beams of the quads, at its port (that of the NIF User Guide, as for `nif_quads()`). Each
quad has the mean aim, defocus and `dlambda` of its beams, their summed power, and the
`group` and wavelength that they share. The mean aim of each quad in a beam list is
therefore `Dict(q.quad => q.aim for q in nif_quads(beams))`. A split quad, with beams
pointed apart as in an as-shot table, becomes one aim point at the mean. A quad of
square beams has the `:quad` aperture, and any other quad has the aperture of its first
beam.

`spot` is `nothing`, in which case each quad takes the spot of its first beam, or a
function of the cone. With `spot = nothing`, `spot_frame = :quad` takes the `angle` of
that spot in the quad frame and turns it back to the quad port, the inverse of
`nif_beams(quads; spot_frame = :quad)`. Beams of one quad in different groups are an
`ArgumentError`.
"""
function nif_quads(beams::AbstractVector{<:Beam}; fnumber = 7.9, spot = nothing,
                   spot_frame::_Name = :beam)
    spot_frame = _sym(spot_frame)
    spot_frame in (:beam, :quad) || throw(ArgumentError("spot_frame is :beam or :quad, got :$spot_frame"))
    ports = Dict(NIF_QUAD_NAMES[p] => port_vector(θ, φ) for (p, θ, φ) in NIF_PORTS)
    order = String[]
    idx = Dict{String,Vector{Int}}()
    for (i, b) in enumerate(beams)
        haskey(ports, b.quad) ||
            throw(ArgumentError("beam $(b.name) belongs to no NIF quad (quad name \"$(b.quad)\")"))
        haskey(idx, b.quad) || push!(order, b.quad)
        push!(get!(idx, b.quad, Int[]), i)
    end
    out = Beam[]
    for q in order
        bs = beams[idx[q]]
        all(b -> b.group === bs[1].group, bs) ||
            throw(ArgumentError("the beams of quad $q are in groups $(unique(b.group for b in bs))"))
        n = length(bs)
        aim = sum(b -> b.aim, bs) / n
        power = sum(b -> b.power, bs)
        defocus = sum(b -> b.defocus, bs) / n
        dlambda = sum(b -> b.dlambda, bs) / n
        sp = spot !== nothing ? spot(bs[1].group) :
             spot_frame === :quad ? _vr_turn(bs[1].spot, -_vr_reference_angle(bs[1])) : bs[1].spot
        T = promote_type(eltype(aim), typeof(power), typeof(defocus), typeof(dlambda), typeof(sp.a))
        push!(out, Beam{T}(q, ports[q], SVector{3,T}(aim), power, defocus, _retype(sp, T),
                           Float64(fnumber), bs[1].aperture === :square ? :quad : bs[1].aperture,
                           bs[1].group, q, bs[1].wavelength,
                           dlambda))
    end
    return identity.(out)
end

"""
    NIF_LENS_DISTANCE

The distance (mm) of the NIF final focus lens upstream of the 3ω focus, 7700 mm. The
unconverted-light footprints ([`unconverted_deposition`](@ref), [`talis_check`](@ref),
[`Omega1KeepOut`](@ref)) converge on the chief ray from the lens center at this distance,
and it is the default of their `lens_distance`. The value is a *derived* estimate
for the 1ω footprint model, not a facility design-rule constant.
"""
const NIF_LENS_DISTANCE = 7700.0

function _nif_beam_table()
    _, rows = read_csv(_datafile("nif_beams.csv"))
    return [(beam = r[1], bundle = r[2], hemisphere = r[3], theta = parse(Float64, r[5]),
             phi = parse(Float64, r[6])) for r in rows]
end

# The f-number of one NIF beam, the focal length divided by the side of its square
# aperture, and the half-width of the aperture image per unit distance from focus.
const _NIF_BEAM_FNUMBER = 20.7
const _NIF_BEAM_HALF_WIDTH = 1 / (2 * _NIF_BEAM_FNUMBER)

# Offsets of the four beam axes of each NIF quad from the quad axis, from the LMF beam
# table. An offset is the pair of components along θ̂ and φ̂ of the quad port, per unit
# distance along the quad axis, so the beam direction is parallel to
# k + c₁ θ̂ + c₂ φ̂. The offsets are ±0.0411 by ±0.0362 for every quad to within 0.0001.
# The table is read when the package is compiled.
const _NIF_QUAD_OFFSETS = let
    include_dependency(_datafile("nif_beams.csv"))
    ports = Dict(NIF_QUAD_NAMES[p] => port_vector(θ, φ) for (p, θ, φ) in NIF_PORTS)
    found = Dict{String,Vector{NTuple{2,Float64}}}()
    for r in _nif_beam_table()
        q = "Q" * r.bundle * r.hemisphere
        k = -ports[q]
        eθ, eφ = port_basis(ports[q])
        d = -port_vector(r.theta, r.phi)
        c = d / dot(d, k) - k
        push!(get!(found, q, NTuple{2,Float64}[]), (dot(c, eθ), dot(c, eφ)))
    end
    Dict{String,NTuple{4,NTuple{2,Float64}}}(q => Tuple(cs) for (q, cs) in found)
end

# The beam-axis offsets of the quad that `b` models, along θ̂ and φ̂ of its port
# (`_square_axes`). A quad aperture needs the name of a NIF quad. A quad moved to another
# port keeps its array, but one facility beam of the quad cannot have the aperture of
# the whole quad.
function _quad_offsets(b::Beam)
    cs = get(_NIF_QUAD_OFFSETS, b.quad, nothing)
    q = get(_NIF_QUAD_PORTS, b.quad, nothing)
    (cs === nothing || q === nothing) &&
        throw(ArgumentError("beam $(b.name) has aperture :quad but names no NIF quad"))
    cosd(_QUAD_FRAME_ANGLE) < dot(b.port, q) < cosd(0.1) &&
        throw(ArgumentError("beam $(b.name) is one beam of quad $(b.quad) and cannot have aperture :quad"))
    return cs
end

# A beam within this angle (degrees) of the port of its NIF quad is the quad or one of
# its four beams, which lie 3.1° from the quad port. Its square sides then follow the
# quad port. A beam farther away has been moved, and its sides follow its port.
const _QUAD_FRAME_ANGLE = 5.0

# ---------------------------------------------------------------------------------------
# OMEGA
# ---------------------------------------------------------------------------------------

"""
    omega_ports() -> Vector{NamedTuple}

The 60 OMEGA beam directions in a hohlraum frame whose z axis is a pentagon (P6–P7)
axis. They are the vertices of a truncated icosahedron with hexagon:pentagon edge
ratio 1.2 (cut at 1.2/3.4 of each icosahedron edge), which gives cones at 21.415°,
42.020°, 58.852° and 81.249° and their supplements (Sci. Rep. 13, 9883, 2023).
The azimuthal origin puts cone 1 at φ = 0°, 72°, …; it is not tied to chamber
coordinates. Groups are `:cone1`–`:cone4`; lower-hemisphere beams use the same groups.
"""
function omega_ports()
    ϕ = (1 + sqrt(5)) / 2
    V = [Vec3(0, 1, ϕ), Vec3(0, -1, ϕ), Vec3(0, 1, -ϕ), Vec3(0, -1, -ϕ), Vec3(1, ϕ, 0),
         Vec3(-1, ϕ, 0), Vec3(1, -ϕ, 0), Vec3(-1, -ϕ, 0), Vec3(ϕ, 0, 1), Vec3(-ϕ, 0, 1),
         Vec3(ϕ, 0, -1), Vec3(-ϕ, 0, -1)]
    V = normalize.(V)
    R = rotation_to(V[1])'                           # takes V[1] to +z
    V = [R * v for v in V]
    L = minimum(norm(V[i] - V[j]) for i in 1:12 for j in 1:12 if i != j)
    t = 1.2 / 3.4
    pts = [normalize(V[i] + t * (V[j] - V[i])) for i in 1:12 for j in 1:12
           if i != j && norm(V[i] - V[j]) < 1.01L]
    θs = [acosd(clamp(p[3], -1, 1)) for p in pts]
    φs = [mod(atand(p[2], p[1]), 360) for p in pts]
    # rotate azimuths so that cone 1 lies at φ = 0
    φ1 = minimum(φs[i] for i in eachindex(pts) if θs[i] < 30)
    φs = mod.(φs .- φ1, 360)
    cones = (21.415, 42.020, 58.852, 81.249)
    cone(θ) = Symbol(:cone, argmin(abs.(min(θ, 180 - θ) .- cones)))
    order = sortperm(collect(zip(round.(θs; digits = 3), round.(φs; digits = 3))))
    return [(name = @sprintf("B%02d", n), theta = θs[i], phi = φs[i], group = cone(θs[i]))
            for (n, i) in enumerate(order)]
end

"""
    omega_spot(name = :EIDI300)

OMEGA phase-plate spots (1/e semi-axes, mm): `:EIDI300` hohlraum elliptical plate
(n = 4.1, 1/e diameters 290 × 212 µm), `:SG4` (r₀ = 0.36 mm, n = 4.2 with SSD+PS),
`:SG8` (r₀ = 0.412 mm, n = 4.7). OMEGA Users' Guide (2014).
"""
function omega_spot(name::Symbol = :EIDI300)
    name === :EIDI300 && return SuperGaussianSpot(0.145, 0.106; order = 4.1, angle = π / 2)
    name === :SG4 && return SuperGaussianSpot(0.36; order = 4.2)
    name === :SG8 && return SuperGaussianSpot(0.412; order = 4.7)
    throw(ArgumentError("unknown OMEGA spot $name"))
end
omega_spot(name::AbstractString) = omega_spot(Symbol(name))

"""
    omega_beams(; cones = (:cone1, :cone2, :cone3), power = 0.5, fnumber = 6.7,
                spot = omega_spot(:EIDI300))

OMEGA beams in the hohlraum (P6–P7) frame (see `omega_ports`), restricted to `cones`
(the 40 indirect-drive beams by default; pass `cones = :all` for all 60).
"""
function omega_beams(; cones = (:cone1, :cone2, :cone3), power = 0.5, fnumber = 6.7,
                     spot = omega_spot(:EIDI300))
    cs = _sym(cones)   # a new name, since the comprehension captures it
    rows = [r for r in omega_ports() if cs === :all || r.group in cs]
    return beams_from_table(rows; spot, fnumber, power)
end

# These helpers test whether a beam is a NIF beam or quad, and return a NIF quad's port
# and a beam's 1ω beamlets.
_is_nif(b::Beam) = b.quad in values(NIF_QUAD_NAMES)

function _nif_quad_port(quad)
    p = nif_port(quad)
    for (n, θ, φ) in NIF_PORTS
        n == p && return port_vector(θ, φ)
    end
end

# 1ω beamlets of a beam as (k, 3ω focus, footprint direction ô), or `nothing`.
function _omega1_beamlets(b::Beam, offsets, table)
    aim = Vec3(b.aim)
    mk(port, ô) = (-port, aim - b.defocus * port, ô)
    if offsets !== nothing && haskey(offsets, b.name)
        dir = offsets[b.name]
        k = direction(b)
        e1, e2 = port_basis(b.port)
        ô = dir isa Real ? cosd(dir) * e1 + sind(dir) * e2 :
            (v = Vec3(dir...); normalize(v - dot(v, k) * k))
        return [mk(b.port, ô)]
    end
    _is_nif(b) || return nothing
    pq = _nif_quad_port(b.quad)
    pq === nothing && return nothing
    ports = acosd(clamp(dot(b.port, pq), -1.0, 1.0)) < 0.1 ?
            [port_vector(r.theta, r.phi) for r in table if "Q" * r.bundle * r.hemisphere == b.quad] :
            [b.port]
    return [mk(p, _own_side(p, pq)) for p in ports]
end

# φ̂ of the beamlet port, signed toward the side of the quad axis the port lies on.
function _own_side(p, pq)
    _, eφ = port_basis(p)
    return dot(p - pq, eφ) >= 0 ? eφ : -eφ
end
