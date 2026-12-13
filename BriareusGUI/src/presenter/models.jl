# This file defines the row types of the presenter's models and the helpers that replace
# a model's rows.

# ---------------------------------------------------------------- bridge rows

# One visible row of the model tree (see `Controllers.model_tree`).
mutable struct TreeItem
    id::String
    depth::Int
    label::String
    detail::String
    kind::String
    expandable::Bool
    expanded::Bool
    on::Int                                        # -1 none, 0 off, 1 on, 2 mixed
    status::String
    selected::Bool
    color::String                                  # swatch (hex), "" for none
    drawmode::String                               # a component's display mode, "" for none
    matrix::String                                 # a beam row's 2 × 3 dots, "" for none
end

# A `FieldRow` is one editable field of the inspector, with the value as text. `tip` is
# the tooltip from `_FIELD_TIPS`, or "" without one. `section` is the page section that
# shows the field, from `_FIELD_SECTIONS`: "size", "placement", "material", "mesh", or
# "closure". `placeholder` is the gray text of an empty box, or "" without one. It marks a
# value that differs among the selected parts, and it gives the average element size of
# an imported mesh whose element size is 0.
mutable struct FieldRow
    key::String
    label::String
    unit::String
    value::String
    tip::String
    section::String
    placeholder::String
end
FieldRow(key, label, unit, value, tip = get(_FIELD_TIPS, String(key), "")) =
    FieldRow(key, label, unit, value, tip, get(_FIELD_SECTIONS, String(key), "size"), "")

# The section of each part, assembly, and frame field that is not a size.
const _FIELD_SECTIONS = Dict(
    "x" => "placement", "y" => "placement", "z" => "placement",
    "pos_r" => "placement", "pos_phi" => "placement", "pos_theta" => "placement",
    "theta" => "placement", "phi" => "placement", "rotation" => "placement",
    "albedo" => "material", "conversion" => "material", "h" => "mesh",
    "leh_closure_time" => "closure", "leh_closure_width" => "closure", "leh_open_fraction" => "closure")

# The tooltips of the part, assembly and frame fields, by key.
const _FIELD_TIPS = Dict(
    "x" => "Position in the parent frame", "y" => "Position in the parent frame",
    "z" => "Position in the parent frame",
    "pos_r" => "Distance from the placement frame's z axis (cylindrical) or from its origin (spherical)",
    "pos_phi" => "Azimuth about the placement frame's z axis, measured from its +x axis",
    "pos_theta" => "Polar angle from the placement frame's +z axis",
    "theta" => "The polar tilt angle of the axis (local z), applied after the rotation about it",
    "phi" => "The azimuth of the tilted axis (local z)",
    "rotation" => "The rotation about the axis (local z), applied first",
    "albedo" => "The x-ray albedo, the fraction of the incident x-ray flux re-emitted",
    "conversion" => "The fraction of the absorbed laser power converted to x-rays",
    "h" => "The mesh element size of this part; 0 uses the target element size (Target ▸ Mesh)",
    "scale" => "The mesh file's length unit in mm (25.4 for a file in inches)",
    "leh_radius" => "The radius of the top entrance hole, and of the bottom hole unless set separately",
    "bottom_leh_radius" => "The bottom entrance hole's radius; 0 uses the LEH radius",
    "end_radius" => "The radius of the frustraum's top end, and of the bottom end unless set separately",
    "bottom_end_radius" => "The radius of the frustraum's bottom end; 0 uses the end radius",
    "leh_closure_time" => "The time when the lips start to close to x-rays",
    "leh_closure_width" => "The time that the lips take to close, from the closure time",
    "leh_open_fraction" => "The open radius of each entrance hole, as a fraction of its radius")

# A placement step's heading or field: `kind` head, number, choice or check; `choices`
# joined by "|"; `pick` the chosen index, or 1 for a checked box.
mutable struct StepRow
    step::Int
    kind::String
    key::String
    label::String
    unit::String
    value::String
    choices::String
    pick::Int
end

# One beam-table row; numbers travel as text-field text. `on`: 0 off, 1 on, 2 mixed.
mutable struct BeamRow
    number::Int                                    # the beam's index
    key::String
    count::Int
    theta::String
    phi::String
    z::String
    r::String
    phiOffset::String
    defocus::String
    power::String
    on::Int
    frame::String                                  # the aim frame's name, its label the tooltip
    frameTip::String
    # `spread` has one entry per edited column (z, r, phiOffset, defocus, power). An entry
    # is "" when the row shows its value, and it is the tooltip of an empty cell when the
    # quads of a cone row differ.
    spread::Vector{String}
end

mutable struct ModeRow
    l::Int
    epsilon::String
    legendre::String
    before::String                                 # optimization: ε_l before → after
    after::String
end

mutable struct PowerRow
    name::String
    power::String
    percent::String
end

mutable struct ParamRow
    name::String
    start::String
    optimized::String
    lower::String
    upper::String
    atBound::Bool
end

mutable struct CompRow
    name::String                                   # the component's name, for the callbacks
    label::String                                  # as the model tree names it
    role::String                                   # "target"/"capture", "hardware", "diagnostic", "none"
end

mutable struct ClearRow
    beam::String
    component::String
    status::String
    worst::String
    nominal::String
    power::String
    intensity::String
    group::Int                                     # its group's row in `clearGroupModel`, from 0
end

# A row of this model is one group of clearance rows (`clearance_findings`): the beams
# with the same status on a component. The numbers belong to the closest beam.
mutable struct ClearGroupRow
    key::String                                    # the same for a later report, for the expansion state
    status::String
    component::String
    pairs::Int
    beams::String                                  # the beams in a few words (`beam_summary`)
    beamsTip::String                               # their count per beam group
    beam::String                                   # the closest beam
    worst::String
    nominal::String
    power::String
    intensity::String
    reason::String                                 # the thresholds that set the status (`clearance_reason`)
end

# One diagnostic window; numbers as text-field text.
mutable struct WindowRow
    number::Int
    name::String
    phi::String
    z::String
    width::String
    height::String
    open::Bool
    albedo::String
    conversion::String
    round::Bool
end

# TaLIS rows: the summary of one rule, one group of checks, one check, and one note.
mutable struct RuleRow
    label::String
    requirement::String
    pass::Int
    review::Int
    deferred::Int                                  # 1ω clearance checks whose outcome is the management check
    fail::Int
    worst::String                                  # worst margin with unit
    where_::String                                 # its beam / component
    status::String                                 # worst status
end

# A row of this model is one group of TaLIS checks (`talis_findings`). A row at level 0 is
# a finding, and a row at level 1 is one part of the finding above it. The numbers belong
# to the check with the smallest margin.
mutable struct FindingRow
    key::String                                    # the same for a later report, for the expansion state
    level::Int
    status::String                                 # fail, review, deferred, or pass
    label::String                                  # the rule at level 0, the part at level 1
    scope::String                                  # at level 0: the part, or the number of parts
    onePart::Bool                                  # whether the row covers one part, which can be selected
    leaf::Bool                                     # whether the checks are listed directly below the row
    checks::Int
    beams::String                                  # the beams in a few words (`beam_summary`)
    beamsTip::String                               # their count per beam group
    margin::String
    where_::String                                 # the beam of the worst check, with its part at level 0
    worst::String
    required::String
    reason::String                                 # at level 0: the note of the worst check
    requirement::String                            # the rule's requirement
end

mutable struct TalisRow
    beam::String
    rule::String
    component::String
    status::String
    margin::String
    worst::String
    nominal::String
    required::String
    note::String
    finding::Int                                   # the row in `findingModel` that lists it, from 0
end

mutable struct NoteRow
    kind::String                                   # tolerance, settings, skipped, scope, source
    text::String
end

# One step of the placement sweep; numbers as text.
mutable struct SweepRowItem
    number::Int
    value::String
    clearance::String
    worst::String
    fails::Int
    reviews::Int
    los::String
    blocked::String
    covered::String
    captured::String
    objective::String
end

# One instrument row in the Diagnostics tab list (`diagnostic_instruments`). Each
# instrument has one row, or one row per recorded configuration when it is recorded in
# several, such as from a script or an earlier session. The list shows the `first` rows,
# and the chips show the ticked rows.
mutable struct DiagRow
    id::String                                     # recorded definition, or the one a tick records otherwise
    name::String                                   # instrument name
    kind::String                                   # diagnostic kind (the tab category)
    ticked::Bool                                   # recorded in the next drive history
    usable::Bool
    changed::Bool                                  # saved with the session, differs from the search-path copy
    tip::String
    config::String                                 # recorded configuration ("" when there is only one)
    configIds::String                              # instrument configuration ids, joined by "|"
    configLabels::String                           # instrument configuration labels, joined by "|"
    foreign::Bool                                  # belongs to a facility other than the session facility
    first::Bool                                    # first row of the instrument
end

# One folder of the diagnostic search path; one problem found in its definitions.
mutable struct FolderRow
    path::String
    saved::Bool
end

# One image of a recorded imager, stored in a drive history.
mutable struct ImageRow
    id::String
    label::String
    frame::Int
end

mutable struct IssueRow
    level::String
    where_::String                                 # file name [key]
    message::String
    file::String
end

# One calculation that runs in the background, for the status bar. `started` is the Unix
# time (s) at which it began, so a consumer shows the elapsed time without a refresh.
# `cancel` is `true` when `br_cancel_task(id)` stops the calculation.
mutable struct BusyRow
    id::String
    label::String
    progress::String                               # "3/12", or "" without a count
    started::Float64
    cancel::Bool
end

_same(a, b) = all(f -> getfield(a, f) == getfield(b, f), fieldnames(typeof(a)))

# How many leading rows of `old` and `new` are the same nodes (equal first fields): rows
# are inserted or removed after them.
function _common_lead(old::AbstractVector, new::AbstractVector)
    p = 0
    while p < min(length(old), length(new)) && getfield(old[p+1], 1) == getfield(new[p+1], 1)
        p += 1
    end
    return p
end

# Replace the rows of the presenter's model `name` and report the change to the consumer.
# Unchanged rows report nothing. The presenter never mutates a row that it has reported,
# so a consumer can compare its copy with the new rows. `new` may be an empty
# comprehension whose eltype inference gave up on (`Vector{Union{}}`).
_sync_rows!(sh, name::Symbol, new::AbstractVector) = _replace_rows!(sh, name, sh.rows[name], new)

function _replace_rows!(sh, name::Symbol, rows::Vector{R}, new::AbstractVector) where {R}
    new = convert(Vector{R}, new)
    length(rows) == length(new) && all(i -> _same(rows[i], new[i]), eachindex(rows)) && return
    empty!(rows)
    append!(rows, new)
    _emit!(sh, Change(:rows, name, nothing, sh.domain))
    return
end
