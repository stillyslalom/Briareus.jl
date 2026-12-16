# This file stores the window's display state:
#
# - 3D-view coloring
# - beam drawing, which sets the beams whose 1ω, 2ω, and 3ω light is drawn
# - display mode per component
# - cutaway and selection
# - model tree (target components, beams by cone and quad, and analyses) and its
#   expanded nodes
#
# The file uses no GL, and the canvas renders from this state.

"""
Color modes for the target in the 3D view.

- `:component`: one color per component.
- Drive fields ([`DRIVE_FIELDS`](@ref)): absorbed laser, x-ray radiosity, and incident
  x-ray flux.
- TaLIS 1ω disposition modes ([`DISPOSITION_MODES`](@ref)): the verdict per facet, or the
  1ω clearance margin.
- `:visrad_residual`: the absorbed-laser difference from an imported VisRad workspace.
"""
const COLOR_MODES = (:component, :laser, :radiosity, :incident, :omega1_disposition, :omega1_margin,
                     :visrad_residual)

const COLOR_LABELS = Dict(:component => "Components", :laser => "Absorbed laser",
                          :radiosity => "X-ray radiosity", :incident => "Incident x-ray flux",
                          :omega1_disposition => "1ω disposition", :omega1_margin => "1ω clearance margin",
                          :visrad_residual => "Absorbed laser, Briareus − VisRad")

"""
Beam colorings: by group (`:group`), by worst status in the clearance or TaLIS report, or
by the tier of the beam in the rules-of-engagement scan (`:roe`).
"""
const BEAM_COLORINGS = (:group, :clearance, :talis, :roe)

"""
Hex colors for target components in the 3D view, model-tree swatches, and plots. The list
starts with six Wong colors and continues with light Tableau 20 colors, cycling after 13
components. No color appears in both this list and [`GROUP_COLORS`](@ref), and neither
list contains a yellow close to [`SELECTION_COLOR`](@ref).
"""
const PART_COLORS = ("#0072B2", "#E69F00", "#009E73", "#CC79A7", "#56B4E9", "#D55E00",
                     "#AEC7E8", "#98DF8A", "#FF9896", "#C5B0D5", "#C49C94", "#9EDAE5", "#FFBB78")

"""
Hex colors for beam groups in the 3D view, model-tree swatches, and plots. The list
contains six Tableau 10 colors and one Tableau 20b indigo, each at least 0.25 from every
color in [`PART_COLORS`](@ref) in RGB, and cycles after seven groups.
"""
const GROUP_COLORS = ("#D62728", "#9467BD", "#8C564B", "#17BECF", "#2CA02C", "#393B79", "#7F7F7F")

"""
Hex color for selected parts and beams in the 3D view. Because neither
[`PART_COLORS`](@ref) nor [`GROUP_COLORS`](@ref) contains a yellow, selected objects are
easy to tell from unselected ones.
"""
const SELECTION_COLOR = "#FFF233"

part_color(k::Integer) = PART_COLORS[mod1(k, length(PART_COLORS))]
group_color(k::Integer) = GROUP_COLORS[mod1(k, length(GROUP_COLORS))]

"""
    component_colors(t::Target) -> Dict{Symbol,String}

Color of each opaque component from [`PART_COLORS`](@ref), in component order (apertures
are drawn as holes and have none).
"""
function component_colors(t::Target)
    names = [c.name for c in t.components if c.kind === :surface]
    return Dict(n => part_color(k) for (k, n) in enumerate(names))
end

"""
    cluster_colors(bt::BeamTable) -> Dict{Symbol,String}

Color of each beam group from [`GROUP_COLORS`](@ref), in order of first appearance.
"""
cluster_colors(bt::BeamTable) = Dict(c => group_color(k) for (k, c) in enumerate(clusters(bt)))

"""
Display modes of a target component in the 3D view: `:opaque`, `:transparent`
(semi-transparent), `:wireframe` (its mesh edges) and `:invisible`. A component's mode
changes the drawing only: whether it takes part in the calculations is separate
(`include_components!`).
"""
const DISPLAY_MODES = (:opaque, :transparent, :wireframe, :invisible)

const DISPLAY_LABELS = Dict(:opaque => "Opaque", :transparent => "Semi-transparent",
                            :wireframe => "Wireframe", :invisible => "Hidden")

"""
Kinds of cutaway: `:sector` (a pie slice about a coordinate axis, optionally bounded
along it) and `:plane` (everything on the side a cut plane's normal points to).
"""
const CUT_KINDS = (:sector, :plane)

"""
    ViewState(; cut_components = ())

State of the 3D view and the model tree: `color` (one of [`COLOR_MODES`](@ref)),
`beams` (one of [`BEAM_STYLES`](@ref)), `beam_color` (one of
[`BEAM_COLORINGS`](@ref)), `beam_length` (mm drawn before the aim point; 0: twice the
target's size), `display` (component name => display mode, one of
[`DISPLAY_MODES`](@ref); a component not listed is opaque; see [`set_display!`](@ref)),
`hidden_beams` (beams whose 3ω light is not drawn), `shown_1w` and `shown_2w` (beams
whose unconverted 1ω or 2ω light is drawn, none by default; see
[`set_beams_drawn!`](@ref)), `omega1_contour` (the contour that the drawn 1ω light follows,
one of [`OMEGA1_CONTOURS`](@ref)), `show_off` (draw the beams switched off, faint; an
imported VisRad workspace whose beams are mostly off turns it off), `selection` (a
tree node id, `""` for none: what Properties shows), `extra` (more nodes of the same
family, beams or components, selected with Ctrl or Shift: edited together with the
selection) and `expanded` (expanded tree node ids). Drawing never changes a
calculation: whether a beam's light takes part is the beam table's
([`set_participation!`](@ref)).

The cutaway (`cutaway` on or off) cuts the components `cut_components` (a session's
start as [`default_cut`](@ref), the hohlraum parts' shells, and follow it while the
choice is that default) and is of kind
`cut_kind` (one of [`CUT_KINDS`](@ref)): a sector of `cut_width` degrees of azimuth
centered on `cut_azimuth` about the coordinate axis `cut_axis` (`:z` by default; by
default the quadrant of a hohlraum shell facing −x −y), within `cut_range` (lo, hi)
along that axis, or the half-space in front of the plane with normal `cut_normal`
through the point `cut_shift` (mm) along it from `cut_point`. A plane set to contain a
line of sight also keeps the line's direction `cut_line` (zero otherwise) and the
plane's rotation `cut_rotation` (degrees) about it. See [`set_cut!`](@ref),
[`set_cut_plane!`](@ref) and [`set_cut_line!`](@ref).

`triads` names the frames whose axes the 3D view draws (a triad: x, y and z in red,
green and blue, and the frame's name), besides the selected frame's
([`set_triad!`](@ref), [`drawn_triads`](@ref)).

`beam_sort` is the beam table's display order, `(column, descending)` with `column`
one of [`BEAM_SORT_COLUMNS`](@ref) (`:row`: the table's order; see
[`sort_beam_rows!`](@ref)). It is a display choice, so it is neither saved nor an undo
step.

`color_limits` holds the locked range of a coloring's scale (color mode => `(lo, hi)`; a
mode not listed takes the range of the drawn values), and `color_log` names the color
modes drawn on a logarithmic scale ([`set_color_scale!`](@ref)). Both are display choices
and are not saved.

`camera` is the 3D view's camera pose, `(; eye, lookat, up, ortho, turntable)` (points
and the up direction in mm as 3-tuples; orthographic projection, turntable rotation),
or `nothing` for the default view (isometric, fitted to the target): the canvas keeps
it current without notifying, and applies a pose set with notification (a session
loaded). The pose is saved with the session but is not an undo step
([`session_state`](@ref)).

Tree node ids: `"target"`, `"comp:<name>"`, `"window:<name>"` (a hohlraum part's window
`<part>_window_k`), `"part:<name>"`, `"assembly:<name>"` (an assembly, see
[`add_assembly!`](@ref)), `"frames"` (the Frames folder), `"frame:<name>"`
(a user frame, see [`user_frames`](@ref)),
`"beams"`, `"group:<group>"` (a beam group, see `BeamTable`'s `cluster`),
`"quad:<quad>@<group>"` (a quad's beams in a group), `"beam:<name>"`, `"analyses"`,
`"task:drive"`, `"task:optimize"`, `"task:clearance"`, `"task:talis"`.
"""
struct ViewState
    color::Observable{Symbol}
    beams::Observable{Symbol}
    beam_color::Observable{Symbol}
    beam_length::Observable{Float64}
    cutaway::Observable{Bool}
    display::Observable{Dict{Symbol,Symbol}}
    selection::Observable{String}
    extra::Observable{Vector{String}}
    expanded::Observable{Set{String}}
    cut_azimuth::Observable{Float64}
    cut_width::Observable{Float64}
    cut_components::Observable{Set{Symbol}}
    hidden_beams::Observable{Set{String}}
    show_off::Observable{Bool}
    shown_1w::Observable{Set{String}}
    shown_2w::Observable{Set{String}}
    cut_kind::Observable{Symbol}
    cut_axis::Observable{Symbol}
    cut_range::Observable{NTuple{2,Float64}}
    cut_point::Observable{NTuple{3,Float64}}
    cut_normal::Observable{NTuple{3,Float64}}
    cut_shift::Observable{Float64}
    cut_line::Observable{NTuple{3,Float64}}
    cut_rotation::Observable{Float64}
    triads::Observable{Set{Symbol}}
    beam_sort::Observable{Tuple{Symbol,Bool}}
    camera::Observable{Any}
    omega1_contour::Observable{Symbol}
    tree_filter::Observable{String}
    color_limits::Observable{Dict{Symbol,NTuple{2,Float64}}}
    color_log::Observable{Set{Symbol}}
end

ViewState(; cut_components = ()) =
              ViewState(Observable(:component), Observable(:rays), Observable(:group),
                        Observable(0.0), Observable(true), Observable(Dict{Symbol,Symbol}()),
                        Observable(""), Observable(String[]),
                        Observable(Set(["target", "beams", "analyses"])), Observable(225.0),
                        Observable(90.0), Observable(Set{Symbol}(cut_components)),
                        Observable(Set{String}()), Observable(true), Observable(Set{String}()),
                        Observable(Set{String}()), Observable(:sector), Observable(:z),
                        Observable((-Inf, Inf)), Observable((0.0, 0.0, 0.0)),
                        Observable((0.0, -1.0, 0.0)), Observable(0.0),
                        Observable((0.0, 0.0, 0.0)), Observable(0.0), Observable(Set{Symbol}()),
                        Observable((:row, false)), Observable{Any}(nothing), Observable(:nominal),
                        Observable(""), Observable(Dict{Symbol,NTuple{2,Float64}}()),
                        Observable(Set{Symbol}()))

# `ViewState` fields that store window state, which is not part of the design and is kept
# for a new design:
#
# - model-tree selection, expansion, and filter
# - beam-table sort order
# - camera pose
const _WINDOW_VIEW_FIELDS = (:selection, :extra, :expanded, :tree_filter, :beam_sort, :camera)

"""
    reset_view!(v::ViewState; cut_components = ()) -> v

Reset the 3D view's display modes to the defaults of a new session. The reset covers
coloring, beam drawing, cutaway, component display modes, drawn frame axes, and color
scales. The cutaway applies to `cut_components`. Selection, model tree state, beam table
sort order, and camera pose are unchanged.
"""
function reset_view!(v::ViewState; cut_components = ())
    fresh = ViewState(; cut_components)
    for f in fieldnames(ViewState)
        f in _WINDOW_VIEW_FIELDS && continue
        _assign!(getfield(v, f), getfield(fresh, f)[])
    end
    return v
end

"""
The contours that the drawn 1ω footprints can follow ([`set_omega1_contour!`](@ref)): the
nominal footprint that the deposition uses, the 10% contour that the TaLIS rules measure
to, and that contour grown by the default errors and required clearance.
"""
const OMEGA1_CONTOURS = (:nominal, :talis_10pct, :talis_worst)

"""
    set_omega1_contour!(v::ViewState, mode::Symbol) -> v

Choose the contour that the drawn 1ω light follows, one of [`OMEGA1_CONTOURS`](@ref)
([`unconverted_footprint`](@ref)). The choice changes the drawing only: the deposition and
the TaLIS rules keep their footprints. A session file does not hold it.
"""
function set_omega1_contour!(v::ViewState, mode::Symbol)
    mode in OMEGA1_CONTOURS || throw(ArgumentError("the 1ω contour is one of $(OMEGA1_CONTOURS)"))
    _assign!(v.omega1_contour, mode)
    return v
end

"""
    set_cut!(v::ViewState; kind, azimuth, width, axis, range, components) -> v

Where the cutaway cuts: a sector (`kind = :sector`) of `width` degrees of azimuth (90 a
quadrant, 180 a half) centered on `azimuth` about the coordinate `axis` (`:x`, `:y` or
`:z`; azimuth from +y toward +z about x, from +z toward +x about y, from +x toward +y
about z, so 225 about z faces −x −y), bounded along the axis by `range` = (lo, hi) mm
(`(-Inf, Inf)`: unbounded); or a plane (`kind = :plane`, see [`set_cut_plane!`](@ref)).
The cut goes through the named `components`, clipped exactly along the cut planes
([`cut_pieces`](@ref)). Unspecified settings are kept.
"""
function set_cut!(v::ViewState; kind = v.cut_kind[], azimuth = v.cut_azimuth[], width = v.cut_width[],
                  axis = v.cut_axis[], range = v.cut_range[], components = v.cut_components[])
    kind in CUT_KINDS || throw(ArgumentError("the cut kind must be one of $CUT_KINDS"))
    0 < width <= 360 || throw(ArgumentError("the cut width must be in (0, 360] degrees"))
    axis in (:x, :y, :z) || throw(ArgumentError("the cut axis must be :x, :y, or :z"))
    lo, hi = Float64.(range)
    lo < hi || throw(ArgumentError("the cut range must have lo < hi"))
    _assign!(v.cut_kind, Symbol(kind))
    _assign!(v.cut_azimuth, mod(Float64(azimuth), 360))
    _assign!(v.cut_width, Float64(width))
    _assign!(v.cut_axis, Symbol(axis))
    _assign!(v.cut_range, (lo, hi))
    _assign!(v.cut_components, Set{Symbol}(components))
    return v
end

"""
    set_cut_plane!(v::ViewState; normal, angles, point, offset) -> v

Cut with a plane (`v.cut_kind` becomes `:plane`): the cut removes what lies on the side
the normal points to, of the plane through `point` (mm) moved `offset` (mm) along the
normal, as a section slider does. The normal is `normal`, a 3-vector or `:x`, `:y`, `:z`
(the positive axis), or `angles` = (θ, φ) in degrees, the polar angle from +z and the
azimuth from +x toward +y, as for a port (`port_vector`). A new normal releases the
plane from a line of sight ([`set_cut_line!`](@ref)). Unspecified settings are kept.
"""
function set_cut_plane!(v::ViewState; normal = nothing, angles = nothing, point = v.cut_point[],
                        offset = v.cut_shift[])
    normal === nothing || angles === nothing ||
        throw(ArgumentError("specify the cut plane normal as a vector or as angles, not both"))
    n = angles !== nothing ? port_vector(Float64.(Tuple(angles))...) :
        normal === nothing ? Vec3(v.cut_normal[]...) :
        normal isa Symbol ? _axis_vector(normal) : Vec3(Float64.(Tuple(normal))...)
    _check_plane(n, point, offset)
    (normal !== nothing || angles !== nothing) && _assign!(v.cut_line, (0.0, 0.0, 0.0))
    _set_plane!(v, n, point, offset)
    _assign!(v.cut_kind, :plane)
    return v
end

function _check_plane(n, point, offset)
    all(isfinite, n) && norm(n) > 0 || throw(ArgumentError("the cut plane needs a nonzero normal"))
    all(isfinite, point) && isfinite(offset) ||
        throw(ArgumentError("the cut plane's point and offset must be finite"))
    return nothing
end

# The cut plane's normal `n` (normalized here), point and offset, the cut's kind as it is.
function _set_plane!(v::ViewState, n, point, offset)
    _check_plane(n, point, offset)
    _assign!(v.cut_normal, Tuple(normalize(n)))
    _assign!(v.cut_point, Tuple(Vec3(Float64.(Tuple(point))...)))
    _assign!(v.cut_shift, Float64(offset))
    return v
end

function _axis_vector(a::Symbol)
    a === :x && return Vec3(1, 0, 0)
    a === :y && return Vec3(0, 1, 0)
    a === :z && return Vec3(0, 0, 1)
    throw(ArgumentError("axis must be :x, :y, or :z"))
end

"The cut plane's offset (mm) along its normal from its point `cut_point`."
cut_offset(v::ViewState) = v.cut_shift[]

"""
    cut_angles(v::ViewState) -> (θ, φ)

The cut plane's normal as port angles in degrees: the polar angle θ from +z and the
azimuth φ from +x toward +y, in [0, 360).
"""
function cut_angles(v::ViewState)
    n = v.cut_normal[]
    return acosd(clamp(n[3], -1.0, 1.0)), mod(atand(n[2], n[1]), 360)
end

"""
    set_cut_line!(v::ViewState; direction, angles, origin, rotation) -> v

Cut with a plane that contains a line of sight: the line through `origin` (mm) along
`direction` (a 3-vector) or along `angles` = (θ, φ) in degrees (as for a port), with the
plane's normal perpendicular to the line and turned `rotation` degrees about it. At
rotation 0 the normal is ẑ × d / |ẑ × d| for the unit direction d (ŷ × d for a line
along z), so the plane is vertical and contains the line and the z direction; at 90 it
is d × that normal. The plane's offset becomes 0, since it passes through the line. A
rotation by itself turns the plane of the current line. Unspecified settings are kept.
"""
function set_cut_line!(v::ViewState; direction = nothing, angles = nothing, origin = v.cut_point[],
                       rotation = v.cut_rotation[])
    direction === nothing || angles === nothing ||
        throw(ArgumentError("the line of sight is a vector or angles, not both"))
    d = angles !== nothing ? port_vector(Float64.(Tuple(angles))...) :
        direction !== nothing ? Vec3(Float64.(Tuple(direction))...) : Vec3(v.cut_line[]...)
    all(isfinite, d) && norm(d) > 0 ||
        throw(ArgumentError("the cut plane needs a line of sight (a nonzero direction)"))
    d = normalize(d)
    n = _line_normal(d, Float64(rotation))
    set_cut_plane!(v; normal = n, point = origin, offset = 0.0)
    _assign!(v.cut_line, Tuple(d))
    _assign!(v.cut_rotation, mod(Float64(rotation), 360))
    return v
end

# The unit normal perpendicular to the unit direction `d`, turned `α` degrees about it
# from the horizontal reference ẑ × d (ŷ × d for d along z).
function _line_normal(d::Vec3, α::Float64)
    e1 = cross(Vec3(0, 0, 1), d)
    norm(e1) < 1e-9 && (e1 = cross(Vec3(0, 1, 0), d))
    e1 = normalize(e1)
    return cosd(α) * e1 + sind(α) * cross(d, e1)
end

"""
    flip_cut!(v::ViewState) -> v

Keep the other side of the cut plane: the plane stays where it is and its normal turns
over (a plane on a line of sight turns 180° about the line).
"""
function flip_cut!(v::ViewState)
    line, rot = v.cut_line[], v.cut_rotation[]
    set_cut_plane!(v; normal = .-v.cut_normal[], offset = -v.cut_shift[])
    if any(!=(0), line)
        _assign!(v.cut_line, line)
        _assign!(v.cut_rotation, mod(rot + 180, 360))
    end
    return v
end

"""
    is_cut(v::ViewState, name::Symbol, point) -> Bool

Whether the cutaway removes component `name` at `point`.
"""
is_cut(v::ViewState, name::Symbol, p) = is_cut(cut_region(v), name, p)

"""
    display_mode(v::ViewState, name::Symbol) -> Symbol

How component `name` is drawn (one of [`DISPLAY_MODES`](@ref)).
"""
display_mode(v::ViewState, name::Symbol) = get(v.display[], name, :opaque)

"""
    set_display!(v::ViewState, names, mode::Symbol) -> v

Draw the components `names` (a name or a collection) in `mode` (one of
[`DISPLAY_MODES`](@ref)).
"""
function set_display!(v::ViewState, names, mode::Symbol)
    mode in DISPLAY_MODES || throw(ArgumentError("the display mode must be one of $DISPLAY_MODES"))
    d = copy(v.display[])
    for n in (names isa Symbol ? (names,) : names)
        mode === :opaque ? delete!(d, Symbol(n)) : (d[Symbol(n)] = mode)
    end
    d == v.display[] || (v.display[] = d)
    return v
end

"""
    beam_drawn(v::ViewState, name, harmonic) -> Bool

Whether the 3D view draws beam `name`'s light of `harmonic` 1 (unconverted 1ω), 2
(unconverted 2ω) or 3 (the 3ω drive).
"""
function beam_drawn(v::ViewState, name::AbstractString, h::Integer)
    h == 3 && return !(name in v.hidden_beams[])
    h == 1 && return name in v.shown_1w[]
    h == 2 && return name in v.shown_2w[]
    throw(ArgumentError("the harmonic is 1, 2, or 3"))
end

"""
    set_beams_drawn!(v::ViewState, names, harmonic, on::Bool) -> v

Show or hide the light of `harmonic` (1, 2, or 3, see [`beam_drawn`](@ref)) for the
beams `names`. This is a view setting, so a hidden beam still participates in every
calculation that includes it.
"""
function set_beams_drawn!(v::ViewState, names, h::Integer, on::Bool)
    obs = h == 3 ? v.hidden_beams : h == 1 ? v.shown_1w : h == 2 ? v.shown_2w :
          throw(ArgumentError("the harmonic is 1, 2, or 3"))
    s = copy(obs[])
    (h == 3 ? !on : on) ? union!(s, String.(names)) : setdiff!(s, String.(names))
    s == obs[] || (obs[] = s)
    return v
end

"""
    show_only_beams!(v::ViewState, beams, names) -> v

Draw the 3ω light of the beams `names` and hide it for the other beams in `beams` (all
the table's beam names), in a single change to the view ([`beam_drawn`](@ref)). Hidden
beams still take part in the calculations.
"""
function show_only_beams!(v::ViewState, beams, names)
    s = setdiff!(Set{String}(String.(beams)), String.(names))
    s == v.hidden_beams[] || (v.hidden_beams[] = s)
    return v
end

"""
    select!(v::ViewState, id) / select_add!(v, id) / toggle_expanded!(v, id)

`select!` selects one node; `select_add!` adds a node to the selection, or removes it
if already selected (Ctrl + click), when it is of the selection's family (beam nodes,
or component nodes: components, parts and windows); other nodes are selected by
themselves.
`select_range!` (Shift + click) selects the nodes of the family from the selection to
`id` in the tree's order.
"""
function select!(v::ViewState, id::AbstractString)
    isempty(v.extra[]) || (v.extra[] = String[])
    _assign!(v.selection, String(id))
    return v
end

# Nodes that can be selected together: beam nodes, or component nodes.
function _family(id)
    k = first(selection_kind(id))
    k in (:group, :quad, :beam, :beams) && return :beams
    k in (:comp, :part, :window, :assembly) && return :components
    k === :frame && return :frames
    return nothing
end

function select_add!(v::ViewState, id::AbstractString)
    id = String(id)
    cur = v.selection[]
    f = _family(id)
    (f !== nothing && f === _family(cur)) || return select!(v, id)
    ex = copy(v.extra[])
    if id == cur
        isempty(ex) && return select!(v, "")
        nxt = popfirst!(ex)
        v.extra[] = ex
        _assign!(v.selection, nxt)
    elseif id in ex
        v.extra[] = filter(!=(id), ex)
    else
        push!(ex, id)
        v.extra[] = ex
    end
    return v
end

function select_range!(v::ViewState, order::AbstractVector{<:AbstractString}, id::AbstractString)
    id, cur = String(id), v.selection[]
    f = _family(id)
    i, j = findfirst(==(cur), order), findfirst(==(id), order)
    (f !== nothing && f === _family(cur) && i !== nothing && j !== nothing) || return select!(v, id)
    span = [String(x) for x in order[min(i, j):max(i, j)] if _family(x) === f && x != cur]
    v.extra[] = span
    return v
end

"Every selected node id: the selection and the extra ones."
selected_ids(v::ViewState) = isempty(v.selection[]) ? copy(v.extra[]) : [v.selection[]; v.extra[]]

function toggle_expanded!(v::ViewState, id::AbstractString)
    e = copy(v.expanded[])
    id in e ? delete!(e, id) : push!(e, String(id))
    v.expanded[] = e
    return v
end

"""
    set_tree_filter!(v::ViewState, text)

Set the model tree's search text. While the text is not empty, [`model_tree`](@ref) lists
the matching rows wherever they are, including rows under collapsed nodes, each below its
ancestors. Expanding a matching row lists its children. An empty text restores the tree
with its expanded nodes.
"""
function set_tree_filter!(v::ViewState, text::AbstractString)
    _assign!(v.tree_filter, String(strip(text)))
    return v
end

"""
    set_color_scale!(v::ViewState, mode = v.color[]; limits = missing, log = missing)

Set the color scale of the coloring `mode` (one of [`COLOR_MODES`](@ref)). `limits = (lo,
hi)` locks the scale to that range, which needs `lo < hi`, and `limits = nothing` returns
to the range of the drawn values. `log = true` selects a logarithmic scale and `log =
false` a linear one. An argument left `missing` keeps its setting.

A logarithmic scale needs a positive low end. Where the range reaches zero or below, the
scale starts three decades below its high end. The scale of a drive field holds for
every step of a drive history, so a locked range also holds while the time cursor moves.
"""
function set_color_scale!(v::ViewState, mode::Symbol = v.color[]; limits = missing, log = missing)
    mode in COLOR_MODES || throw(ArgumentError("color mode must be one of $COLOR_MODES"))
    if limits === nothing
        haskey(v.color_limits[], mode) && (v.color_limits[] = delete!(copy(v.color_limits[]), mode))
    elseif limits !== missing
        lo, hi = Float64(limits[1]), Float64(limits[2])
        isfinite(lo) && isfinite(hi) && lo < hi ||
            throw(ArgumentError("the range of a color scale needs a low end below its high end"))
        get(v.color_limits[], mode, nothing) == (lo, hi) ||
            (v.color_limits[] = merge(v.color_limits[], Dict(mode => (lo, hi))))
    end
    if log !== missing && (mode in v.color_log[]) != log
        s = copy(v.color_log[])
        log ? push!(s, mode) : delete!(s, mode)
        v.color_log[] = s
    end
    return v
end

# The set of expanded nodes while the tree is searched: every node.
struct _AllExpanded end
Base.in(::Any, ::_AllExpanded) = true


"""
    selection_kind(id) -> (kind::Symbol, key::String)

Split a tree node id: `("comp", "wall")` becomes `(:comp, "wall")`, and `"target"` becomes
`(:target, "")`.
"""
function selection_kind(id::AbstractString)
    isempty(id) && return (:none, "")
    i = findfirst(':', id)
    i === nothing && return (Symbol(id), "")
    return (Symbol(id[1:i-1]), String(id[i+1:end]))
end

"""Return the tree node id of a target component. Window and part components get separate
kinds, and an entrance hole's closing lip gets the id of its hole."""
function component_id(ts, name::Symbol)
    window_of(ts, name) === nothing || return "window:" * String(name)
    any(p -> p.name === name, ts.parts[]) && return "part:" * String(name)
    return "comp:" * String(shown_component(name))
end

"""Tree node id of a part: `\"frame:<name>\"` for a user frame, `\"assembly:<name>\"` for an
assembly, `\"part:<name>\"` otherwise."""
part_node_id(p) = (p.kind === :frame ? "frame:" : p.kind === :assembly ? "assembly:" : "part:") * String(p.name)

# Apply renamed tree node ids (`old => new`, such as an assembly rename) to the
# selection, extra selection, and expanded nodes.
function _rename_nodes!(v::ViewState, rn::AbstractDict)
    r(id) = get(rn, id, id)
    haskey(rn, v.selection[]) && _assign!(v.selection, rn[v.selection[]])
    any(id -> haskey(rn, id), v.extra[]) && (v.extra[] = map(r, v.extra[]))
    any(id -> haskey(rn, id), v.expanded[]) && (v.expanded[] = Set{String}(map(r, collect(v.expanded[]))))
    return v
end

"""
    frame_detail(p::PartSpec, v::ViewState) -> String

Return the model-tree detail text of a user frame. For a port frame, the text gives the
port and any roll, and for other frames it gives the parent frame. The text ends with
"axes" when the frame triad is toggled on.
"""
function frame_detail(p, v)
    s = is_port_frame(p) ? "port " * p.object * (p.values[:rotation] == 0 ? "" : @sprintf(", roll %.4g°", p.values[:rotation])) :
        "in " * (p.frame === :tcc ? "TCC" : String(p.frame))
    isempty(p.steps) || (s *= ", " * (length(p.steps) == 1 ? "1 step" : "$(length(p.steps)) steps"))
    p.name in v.triads[] && (s *= ", axes")
    return s
end

"""
    set_triad!(v::ViewState, frame::Symbol, on::Bool) -> v

Draw (or stop drawing) the axes of the frame named `frame` in the 3D view (see
[`ViewState`](@ref)'s `triads`). The change affects only the drawing, and no
calculation changes.
"""
function set_triad!(v::ViewState, frame::Symbol, on::Bool)
    (frame in v.triads[]) == on && return v
    s = copy(v.triads[])
    on ? push!(s, frame) : delete!(s, frame)
    v.triads[] = s
    return v
end

"""
    drawn_triads(sess) -> Vector{Symbol}

Return the frames whose axes the 3D view draws. These are the design frames toggled on
(`triads`) and the selected user frames and assemblies, each listed once.
"""
function drawn_triads(sess)
    fr = part_frames(sess.target)
    out = Symbol[f for f in sort!(collect(sess.view.triads[])) if haskey(fr, f)]
    for id in selected_ids(sess.view)
        kind, key = selection_kind(id)
        f = Symbol(key)
        kind in (:frame, :assembly) && haskey(fr, f) && !(f in out) && push!(out, f)
    end
    return out
end

"""
    window_of(ts, name::Symbol) -> Union{Nothing,Tuple{Int,Int}}

Return the hohlraum part index in `ts.parts[]` and the window number `k` for the window
component `name` (`<part>_window_k`), or `nothing` for any other name.
"""
function window_of(ts, name::Symbol)
    s = String(name)
    for (i, p) in enumerate(ts.parts[])
        p.kind === :hohlraum || continue
        pre = String(p.name) * "_window_"
        startswith(s, pre) || continue
        k = tryparse(Int, s[ncodeunits(pre)+1:end])
        k !== nothing && 1 <= k <= length(p.windows) && return (i, k)
    end
    return nothing
end

"Tree node id of a beam."
beam_id(b::Beam) = "beam:" * b.name

"""
    picked_beam_id(sess, i) -> String

Return the tree node that a click on beam `i` in the 3D view selects. This is the beam
node, or the quad node when the quad is split into several beams and its node is
collapsed in the model tree. A quad remains the unit of pointing and power after it is
split. A click on a beam of a selected quad selects the beam, as a second click on a part
of a CAD assembly selects the part. Expanding the quad's node in the tree also makes its
beams individually selectable.
"""
function picked_beam_id(sess, i::Integer)
    bt = sess.beams
    b = bt.beams[][i]
    isempty(b.quad) && return beam_id(b)
    g = bt.cluster[][i]
    count(j -> bt.beams[][j].quad == b.quad && bt.cluster[][j] === g, eachindex(bt.beams[])) > 1 || return beam_id(b)
    qid = "quad:" * b.quad * "@" * String(g)
    v = sess.view
    (qid in v.expanded[] || qid == v.selection[] || qid in v.extra[]) && return beam_id(b)
    return qid
end

"""
    TreeRow

One visible row of the model tree, with the fields `id`, `depth`, `label`, `detail`,
`kind` (the id kind), `expandable`, `expanded`, `selected`, and the following.

- `on`: the switch state, with −1 for a row without a switch, 0 for off, 1 for on, and 2
  for partly on. The switch controls 3ω participation for a beam or beam set, and
  visibility for a component. For a part in pieces or an assembly, it covers the
  components below the row.
- `status`: `""`, or `"ok"`, `"todo"`, `"attention"`, or `"busy"` for analyses.
- `color`: the swatch, which is the 3D-view color of a component or beam group, or `""`
  when the row has no swatch.
- `display`: a component's display mode, one of [`DISPLAY_MODES`](@ref). For a part in
  pieces or an assembly, it is the mode that its components share, `"opaque"` when the
  components are shown in several modes, or `"mixed"` when only some are shown. Other
  rows have `""`.
- `matrix`: a beam row's [`beam_matrix`](@ref), or `""` for other rows.
"""
const TreeRow = NamedTuple{(:id, :depth, :label, :detail, :kind, :expandable, :expanded, :on,
                            :status, :selected, :color, :display, :matrix),
                           Tuple{String,Int,String,String,String,Bool,Bool,Int,String,Bool,String,
                                 String,String}}

_tri(on::Int, n::Int) = on == n ? 1 : on == 0 ? 0 : 2
_row(id, depth, label, detail, expandable, expanded, on, status, sel; color = "", display = "",
     matrix = "") =
    TreeRow((id, depth, label, detail, String(first(selection_kind(id))), expandable,
             expandable && expanded, on, status, id in sel, color, display, matrix))

"""
    beam_matrix(sess, idx) -> String

The participation and drawing of the beams `idx` (table indices) as VisRad's 2 × 3
matrix of dots, in six characters: whether their 1ω, 2ω and 3ω light takes part in the
calculations ([`participates`](@ref)), then whether it is drawn
([`beam_drawn`](@ref)). Each is `'1'` (every beam), `'0'` (none) or `'2'` (some); a
1ω or 2ω entry is `'-'` when no beam of the set has an unconverted-light footprint
([`has_unconverted`](@ref)).
"""
function beam_matrix(sess, idx)
    bt, v = sess.beams, sess.view
    bs = bt.beams[]
    n = length(idx)
    c(k) = k == n ? '1' : k == 0 ? '0' : '2'
    foot = any(i -> has_unconverted(bs[i]), idx)
    use = map(h -> h < 3 && !foot ? '-' : c(count(i -> participates(bt, i, h), idx)), 1:3)
    drawn = map(h -> h < 3 && !foot ? '-' : c(count(i -> beam_drawn(v, bs[i].name, h), idx)), 1:3)
    return String([use..., drawn...])
end

const _COMPONENT_LABELS = Dict(:wall => "Wall", :cap_top => "Top cap", :cap_bottom => "Bottom cap",
                               :leh_top => "Top LEH", :leh_bottom => "Bottom LEH",
                               :capsule => "Capsule", :foil => "Foil", :main => "Main target")

"""
    component_label(name::Symbol) -> String

A component as the model tree names it ("Top cap" for `:cap_top`, "Top LEH lip" for
`:leh_top_lip`); a name without a label (a CAD part, a window) as it is.
"""
function component_label(name::Symbol)
    haskey(_COMPONENT_LABELS, name) && return _COMPONENT_LABELS[name]
    hole = shown_component(name)
    hole !== name && haskey(_COMPONENT_LABELS, hole) && return _COMPONENT_LABELS[hole] * " lip"
    m = match(r"^wall_(\d+)$", String(name))       # Profiled walls are made in numbered sections.
    m === nothing || return "Wall " * m[1]
    return String(name)
end

"""
    component_text(t::Target, name::Symbol) -> String

Return the label for component `name` of target `t` in menus, tables, and status lines.
A piece of a part in pieces is labeled as in the Model Tree ("Wall" for `:hohlraum_wall`),
preceded by its part's name ("hohlraum ▸ Wall") when the target has more than one part in
pieces. Any other component is labeled by [`component_label`](@ref).
"""
function component_text(t::Target, name::Symbol)
    k = findfirst(c -> c.name === name, t.components)
    k === nothing && return component_label(name)
    c = t.components[k]
    _is_piece(c) || return component_label(name)
    several = length(unique(q.part for q in t.components if _is_piece(q))) > 1
    return several ? String(c.part) * " ▸ " * piece_label(name, c.part) : piece_label(name, c.part)
end

"""
    piece_label(name::Symbol, part::Symbol) -> String

A piece of a part made in pieces as the model tree names it under its part: the piece's
[`component_label`](@ref) without the part's prefix ("Wall" for `:hohlraum_wall` of part
`:hohlraum`, "window_1" for `:hohlraum_window_1`).
"""
function piece_label(name::Symbol, part::Symbol)
    s, pre = String(name), String(part) * "_"
    startswith(s, pre) || return component_label(name)
    return component_label(Symbol(s[ncodeunits(pre)+1:end]))
end

_nbeams(n::Integer) = n == 1 ? "1 beam" : "$n beams"

"""
    model_tree(sess; all_rows = false) -> Vector{TreeRow}

The visible rows of the model tree, depth first. A search text
([`set_tree_filter!`](@ref)) limits the tree to the rows whose label and detail contain
every word of the text, in any letter case, together with the ancestors of those rows,
which are listed open. A matching row's descendants are listed as without a search, so
the quads of a matching group appear once the group is expanded. With `all_rows = true`,
the function returns every row, as if each node were expanded, and ignores the search
text.
"""
function model_tree(sess; all_rows::Bool = false)
    all_rows && return _tree_rows(sess, _AllExpanded())
    words = split(lowercase(sess.view.tree_filter[]))
    ex = sess.view.expanded[]
    isempty(words) && return _tree_rows(sess, ex)
    rows = _tree_rows(sess, _AllExpanded())
    n = length(rows)
    hit = [all(w -> occursin(w, lowercase(r.label * " " * r.detail)), words) for r in rows]
    # The ancestors of a matching row are listed open, so that the row is visible.
    above = falses(n)
    for i in findall(hit)
        depth = rows[i].depth
        for j in i-1:-1:1
            depth == 0 && break
            rows[j].depth < depth && (above[j] = true; depth = rows[j].depth)
        end
    end
    keep = hit .| above
    # Below a matching row, a row is listed when its parent is listed and expanded.
    for i in findall(hit)
        stack = [(rows[i].depth, rows[i].id in ex)]
        j = i + 1
        while j <= n && rows[j].depth > rows[i].depth
            d = rows[j].depth
            while first(last(stack)) >= d
                pop!(stack)
            end
            listed = last(last(stack))
            keep[j] |= listed
            push!(stack, (d, listed && rows[j].id in ex))
            j += 1
        end
    end
    return TreeRow[merge(r, (; expanded = r.expandable && (above[k] || r.id in ex)))
                   for (k, r) in enumerate(rows) if keep[k]]
end

function _tree_rows(sess, ex)
    v = sess.view
    sel = Set(selected_ids(v))
    rows = TreeRow[]
    ts = sess.target
    t = ts.target[]
    push!(rows, _row("target", 0, "Target",
                     _element_summary(ts), true, "target" in ex, -1, "", sel))
    if "target" in ex
        cols = component_colors(t)
        lips = Set(shown_component(c.name) for c in t.components if is_lip(c))
        # the backlighter foils, the active one marked when there are several
        foils = foil_components(ts, t)
        act = active_foil(ts)
        several = length(foil_names(ts)) > 1
        foiltxt(c) = !(c.name in foils) ? "" :
                     several && (c.name === act || c.part === act) ? "active foil" : "foil"
        # Return the role text of a part's component, for the observed surface or a wall.
        # The foils are marked above. For a CAD capsule, the text adds the fitted sphere
        # that the calculations use. A hohlraum part's piece is marked when it has a role
        # other than its default (`piece_role`).
        function roletxt(c)
            i = part_index(ts, c.part)
            i === nothing && return ""
            p = ts.parts[][i]
            if !_is_piece(c)
                r = part_role(p)
                r === :observed && return _fitted_capsule(p) ? "observed, fitted sphere" : "observed"
                return r === :wall ? "wall" : ""
            end
            p.kind === :hohlraum || return ""
            s = Symbol(String(c.name)[ncodeunits(String(p.name))+2:end])
            haskey(p.piece_roles, s) || return ""
            r = p.piece_roles[s]
            return r === :none ? "no role" : String(r)
        end
        crow(id, lab, detail, name; color = "", depth = 1) =
            (m = display_mode(v, name);
             _row(id, depth, lab, detail, false, false, m === :invisible ? 0 : 1, "", sel; color,
                  display = String(m)))
        label(c) = _is_piece(c) ? piece_label(c.name, c.part) : component_label(c.name)
        # each part's components: in the calculations, then those left out (listed, and
        # drawn as a ghost, to be put back); lips are shown with their entrance holes
        byp = Dict{Symbol,Vector{Tuple{Component,Bool}}}()
        seen = Symbol[]
        omitted, checked = sess.drive.omitted[], _checked_parts(sess)
        for (tt, incalc) in ((t, true), (ts.ghost[], false))
            tt === nothing && continue
            for c in tt.components
                is_lip(c) && continue
                haskey(byp, c.part) || (byp[c.part] = Tuple{Component,Bool}[]; push!(seen, c.part))
                push!(byp[c.part], (c, incalc))
            end
        end
        function comp_row!(c, incalc, depth)
            if incalc
                kindtxt = c.kind === :aperture ? (c.name in lips ? "closing aperture" : "aperture") :
                          c.two_sided ? "two-sided" : ""
                # A hidden component in the calculations is marked, so a search finds it.
                # A translucent film is in neither the drive nor the checks.
                film = _is_film(sess, c.part)
                kindtxt = join(filter(!isempty, [foiltxt(c), roletxt(c), kindtxt,
                                                 film ? "translucent film" : "",
                                                 c.part in omitted ? "checks only" : "",
                                                 c.kind === :surface && !film && !(c.part in checked) ?
                                                 "drive only" : "",
                                                 display_mode(v, c.name) === :invisible ? "hidden" : ""]), ", ")
                push!(rows, crow(component_id(ts, c.name), label(c), kindtxt, c.name;
                                 color = get(cols, c.name, ""), depth))
            else
                push!(rows, crow(component_id(ts, c.name), label(c), "excluded from calculations", c.name; depth))
            end
        end
        # a node over several components (a part in pieces, an assembly): its switch and
        # display mode are its components' together, and its line says how many of them are
        # in the calculations
        function head_row(id, depth, lab, detail, expandable, cs)
            modes = Symbol[display_mode(v, c.name) for (c, _) in cs]
            n, nvis, nin = length(modes), count(!=(:invisible), modes), count(last, cs)
            m = n == 0 ? "" : nvis == 0 ? "invisible" : nvis < n ? "mixed" :
                all(==(modes[1]), modes) ? String(modes[1]) : "opaque"
            calc = nin == n ? "" : nin == 0 ? "excluded from calculations" : "partly excluded from calculations"
            hid = nvis == 0 && nin > 0 ? "hidden" : ""
            return _row(id, depth, lab, join(filter(!isempty, [detail, hid, calc]), ", "), expandable,
                        id in ex, n == 0 ? -1 : _tri(nvis, n), "", sel; display = m)
        end
        ps = ts.parts[]
        kinds = Dict{Symbol,Symbol}(p.name => p.kind for p in ps)
        # A part made in pieces, such as a hohlraum part, gets its row and then its pieces
        # under it; another part gets its components.
        function part_rows!(name, depth)
            cs = pop!(byp, name, nothing)
            cs === nothing && return
            if any(x -> _is_piece(first(x)), cs)
                k = get(kinds, name, :hohlraum)
                push!(rows, head_row("part:" * String(name), depth, String(name), PART_KIND_LABELS[k], false, cs))
                foreach(((c, inc),) -> comp_row!(c, inc, depth + 1), cs)
            else
                foreach(((c, inc),) -> comp_row!(c, inc, depth), cs)
            end
        end
        # the parts and assemblies in tree order, an assembly's members under it
        function tree_rows!(parent, depth)
            for p in assembly_children(ps, parent)
                if is_assembly(p)
                    leaves = assembly_parts(ps, p.name)
                    cs = reduce(vcat, (get(byp, n, Tuple{Component,Bool}[]) for n in leaves);
                                init = Tuple{Component,Bool}[])
                    id = "assembly:" * String(p.name)
                    nk = length(leaves)
                    push!(rows, head_row(id, depth, String(p.name), nk == 1 ? "1 part" : "$nk parts",
                                         !isempty(assembly_children(ps, p.name)), cs))
                    id in ex ? tree_rows!(p.name, depth + 1) : foreach(n -> delete!(byp, n), leaves)
                else
                    part_rows!(p.name, depth)
                end
            end
        end
        tree_rows!(TOP_LEVEL, 1)
        # components of no part (a target still being built for the parts before an edit)
        foreach(n -> part_rows!(n, 1), seen)
    end
    # the user frames (port frames among them)
    fs = user_frames(ts)
    push!(rows, _row("frames", 0, "Frames", isempty(fs) ? "TCC only" : string(length(fs)), !isempty(fs),
                     "frames" in ex, -1, "", sel))
    if "frames" in ex
        for p in fs
            push!(rows, _row(part_node_id(p), 1, String(p.name), frame_detail(p, v), false, false, -1, "", sel))
        end
    end
    bt = sess.beams
    bs, en = bt.beams[], bt.enabled[]
    brow(id, depth, label, detail, expandable, idx; color = "") =
        _row(id, depth, label, detail, expandable, id in ex, _tri(count(en[idx]), length(idx)), "", sel;
             color, matrix = beam_matrix(sess, idx))
    push!(rows, isempty(bs) ?
                _row("beams", 0, "Beams: " * beams_label(bt), "no beams: import a beam table", false, false,
                     -1, "", sel) :
                brow("beams", 0, "Beams: " * beams_label(bt),
                     all(en) ? "all on" : @sprintf("%d of %d on", count(en), length(bs)), true,
                     collect(eachindex(bs))))
    if "beams" in ex && !isempty(bs)
        cl = bt.cluster[]
        ccol = cluster_colors(bt)
        hasquads = all(b -> !isempty(b.quad), bs)
        for g in clusters(bt)
            gi = findall(==(g), cl)
            gid = "group:" * String(g)
            P = sum(bs[i].power for i in gi if en[i]; init = 0.0)
            push!(rows, brow(gid, 1, String(g), _nbeams(length(gi)) * @sprintf(", %.4g TW", P), true, gi;
                             color = ccol[g]))
            gid in ex || continue
            if hasquads
                for q in unique(bs[i].quad for i in gi)
                    qi = [i for i in gi if bs[i].quad == q]
                    single = length(qi) == 1
                    qid = single ? beam_id(bs[qi[1]]) : "quad:" * q * "@" * String(g)
                    # The quad's port is the one that the beam table gives.
                    θ, φ = mean_port_angles(bs, qi)
                    push!(rows, brow(qid, 2, single ? bs[qi[1]].name : q,
                                     single ? @sprintf("θ %.1f° φ %.1f°", θ, φ) :
                                              _nbeams(length(qi)) * @sprintf(", θ %.1f° φ %.1f°", θ, φ),
                                     !single, qi))
                    (!single && qid in ex) || continue
                    for i in qi
                        push!(rows, brow(beam_id(bs[i]), 3, bs[i].name, @sprintf("%.4g TW", bs[i].power),
                                         false, [i]))
                    end
                end
            else
                for i in gi
                    θ, φ = port_angles(bs[i])
                    push!(rows, brow(beam_id(bs[i]), 2, bs[i].name, @sprintf("θ %.1f° φ %.1f°", θ, φ),
                                     false, [i]))
                end
            end
        end
    end
    push!(rows, _row("analyses", 0, "Analyses", "", true, "analyses" in ex, -1, "", sel))
    if "analyses" in ex
        for task in session_tasks(sess)
            st, txt = task_status(sess, task)
            push!(rows, _row("task:" * String(task), 1, TASK_LABELS[task], txt, false, false, -1,
                             String(st), sel))
        end
    end
    return rows
end

"""
    node_beams(bt::BeamTable, id) -> Vector{Int}

Table indices of the beams under a tree node: a beam, a quad in a group (`quad:Q@g`,
or every beam of the quad without `@g`), a group, or every beam (`"beams"`); empty for
other nodes.
"""
function node_beams(bt::BeamTable, id::AbstractString)
    kind, key = selection_kind(id)
    bs, cl = bt.beams[], bt.cluster[]
    kind === :beam && return findall(b -> b.name == key, bs)
    if kind === :quad
        q, g = occursin('@', key) ? split(key, '@'; limit = 2) : (key, nothing)
        return [i for (i, b) in enumerate(bs) if b.quad == q && (g === nothing || String(cl[i]) == g)]
    end
    kind === :group && return findall(c -> String(c) == key, cl)
    kind === :beams && return collect(eachindex(bs))
    return Int[]
end

"""
    selected_beams(sess) -> Vector{Int}

Table indices of the beams under every selected tree node (beams, quads, groups, or
every beam), in table order; empty for other selections.
"""
selected_beams(sess) =
    sort!(unique!(reduce(vcat, (node_beams(sess.beams, id) for id in selected_ids(sess.view));
                         init = Int[])))

"""Names of the selected components (components, parts and windows; an assembly's
components, see [`node_components`](@ref))."""
function selected_components(sess)
    out = Symbol[]
    for id in selected_ids(sess.view)
        kind, key = selection_kind(id)
        kind in (:comp, :part) && push!(out, Symbol(key))
        kind === :window && push!(out, Symbol(key))
        kind === :assembly && append!(out, node_components(sess, id))
    end
    return out
end

"""
    node_components(sess, id) -> Vector{Symbol}

The components a model-tree node stands for when it is shown, hidden or given a display
mode: the name of a component or window, a part's components (a hohlraum part's
pieces), an assembly's every component of its subtree ([`assembly_parts`](@ref)); in the
calculations or left out, entrance holes' lips not listed (they follow their holes).
Empty for other nodes.
"""
function node_components(sess, id::AbstractString)
    ts = sess.target
    kind, key = selection_kind(id)
    kind in (:comp, :window) && return [Symbol(key)]
    kind in (:part, :assembly) || return Symbol[]
    n = Symbol(key)
    k = part_index(ts, n)
    parts = k !== nothing && is_assembly(ts.parts[][k]) ? Set(assembly_parts(ts.parts[], n)) : Set((n,))
    out = Symbol[]
    for t in (ts.target[], ts.ghost[])
        t === nothing && continue
        append!(out, (c.name for c in t.components if c.part in parts && !is_lip(c)))
    end
    return kind === :part && isempty(out) ? [n] : out
end

"""
    selected_component(sess) -> Union{Nothing,Symbol}

The target component of the selected tree node, if it is one.
"""
function selected_component(sess)
    kind, key = selection_kind(sess.view.selection[])
    kind in (:comp, :part) && return Symbol(key)
    kind === :window && return Symbol(key)
    return nothing
end

"""
    sort_beam_rows!(view::ViewState, column::Symbol) -> view

Sort the beam table's display by `column` (one of [`BEAM_SORT_COLUMNS`](@ref)) as a
header click does: a new column ascending, the same column again descending, and a
third time back to the table's order (`:row`). It sets `view.beam_sort` only: neither
the beams' order nor the session changes.
"""
function sort_beam_rows!(v::ViewState, column::Symbol)
    column in BEAM_SORT_COLUMNS || throw(ArgumentError("sort column must be one of $BEAM_SORT_COLUMNS"))
    c, desc = v.beam_sort[]
    v.beam_sort[] = column === :row ? (:row, false) :
                    c !== column ? (column, false) : !desc ? (column, true) : (:row, false)
    return v
end
