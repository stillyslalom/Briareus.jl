# The Review step's TaLIS checks: the NIF target-configuration rules of `talis_check`
# (3ω capture, incidence and clearance, 1ω clearance and management, the TAS stay-in
# zone) on chosen capture and hardware components, with the clearance check's error stack.
# One `talis_check` call runs on a worker (it takes well under a second on the GUI's
# meshes); canceling drops its result.

"""
Rule tolerance pivots of the TaLIS checks (`talis_check`'s `pivot`): the 0.5° rule
tolerance becomes a lateral allowance `r·tan(tolerance)` with `r` the distance of the
hardware point from TCC (`:tcc`), from the beam's aim point (`:aim`), the larger of
the two (`:max`, most conservative), or from a given point (`:point`, e.g. the mount
of a component).
"""
const TALIS_PIVOTS = (:tcc, :aim, :max, :point)

"Short names of the TaLIS rules (`TaLISRow.rule`), in report order."
const TALIS_RULE_LABELS = (capture_3w = "3ω capture", incidence_3w = "3ω incidence",
                           clearance_3w = "3ω clearance", clearance_1w = "1ω clearance",
                           management_1w = "1ω management", diagnostic_1w = "1ω diagnostics",
                           tas_stay_in = "TAS stay-in zone")

"""
The meaning of the rule tolerance, carried by every TaLIS report. The requirements allow
"up to 0.5 degrees" of metrology, alignment, and positioning tolerance, which the check
applies as the target component rotated off nominal (an insertion or assembly error) in
the least favorable direction. The tolerance applies to the clearances and the capture
margin, but the 70° incidence limit does not include it.
"""
const TALIS_TOLERANCE_NOTE =
    "The tolerance is the component rotated off nominal (target inserted rotated, or " *
    "assembled off-square), in the least favorable direction; it applies to the " *
    "clearances and the capture margin, not to the 70° incidence limit. For a " *
    "component assembled off-square, " *
    "set the pivot to its mount."

"""
    TaLISState()

State of the TaLIS checks. The error stack and hardware sampling come from the
[`ReviewState`](@ref).

- `capture`: components that are meant to intercept the beams, such as backlighter foils,
  capture surfaces, and a hohlraum wall.
- `hardware`: other components checked for 3ω and 1ω clearance. Capture components are
  also checked, for beams that they do not intercept.
- `diagnostics`: diagnostic hardware, checked for 3ω clearance and kept 10–25 mm from
  1ω light (the `diagnostics` keyword of `talis_check`).
- `tolerance`: the rule tolerance (degrees).
- `pivot`, `pivot_point`: one of [`TALIS_PIVOTS`](@ref), and the pivot point (mm) for
  `:point`.
- `incidence_power`, `incidence_area`: the size thresholds of the steep faces in the 3ω
  incidence rule, as a fraction of the beam power and in mm² of beam cross-section (the
  `talis_check` keywords with the same names).
- `omega1`: whether to run the 1ω rules.
- Job fields: `running`, `started`, `status`, `error`, `report` (a core `TaLISReport`),
  and `inputs` (the checked target, beams, and `talis_check` keywords).
- `disposition`: with the 1ω rules on, the 1ω verdict of every mesh triangle (a core
  `Omega1Disposition`), which the 3D view uses for coloring
  ([`DISPOSITION_MODES`](@ref)).
- `tight`: the margin (mm) up to which clearing hardware is drawn as tight.
- `hide_curved`: whether hardware that scatters by its curvature is drawn as clear.
- `focus`: the report row under inspection with its geometry
  ([`focus_talis_row!`](@ref)), or `nothing`.
- `pinch`: whether the focus also includes every beam that comes near the same part
  ([`set_talis_pinch!`](@ref)).
"""
struct TaLISState
    capture::Observable{Vector{Symbol}}
    hardware::Observable{Vector{Symbol}}
    diagnostics::Observable{Vector{Symbol}}
    tolerance::Observable{Float64}
    pivot::Observable{Symbol}
    pivot_point::Observable{NTuple{3,Float64}}
    incidence_power::Observable{Float64}
    incidence_area::Observable{Float64}
    omega1::Observable{Bool}
    running::Observable{Bool}
    started::Observable{Float64}
    status::Observable{String}
    error::Observable{String}
    report::Observable{Union{Nothing,TaLISReport}}
    disposition::Observable{Union{Nothing,Omega1Disposition}}
    tight::Observable{Float64}
    hide_curved::Observable{Bool}
    focus::Observable{Any}
    pinch::Observable{Bool}
    inputs::Base.RefValue{Any}
    known::Base.RefValue{Vector{Symbol}}
    guess::Base.RefValue{Vector{Symbol}}         # fallback capture component, used when no roles have been assigned
    generation::Base.RefValue{Int}
    findings::Base.RefValue{Any}                 # the report and its findings (`talis_findings`), or `nothing`
end

TaLISState() = TaLISState(Observable(Symbol[]), Observable(Symbol[]), Observable(Symbol[]),
                          Observable(0.5),
                          Observable(:tcc), Observable((0.0, 0.0, 0.0)), Observable(0.05), Observable(0.0),
                          Observable(true),
                          Observable(false), Observable(0.0), Observable(""), Observable(""),
                          Observable{Union{Nothing,TaLISReport}}(nothing),
                          Observable{Union{Nothing,Omega1Disposition}}(nothing), Observable(1.0),
                          Observable(false), Observable{Any}(nothing), Observable(false),
                          Ref{Any}(nothing),
                          Ref(Symbol[]), Ref(Symbol[]), Ref(0), Ref{Any}(nothing))

"""
    default_selection!(tl::TaLISState, t::Target; capture = (), observed = ())

Choose the capture components and hardware for a target's components. The surfaces `capture`
capture the beams; they are names, and a session passes the holders of the wall and foil
roles, such as the wall of a hohlraum and every backlighter foil. The observed surface
(`observed`, such as a capsule) is left out as an engineering default: light on it is drive
physics, handled by keep-outs and the drive, and is not a TaLIS hardware question.
Everything else (LEH caps and lips, closed windows, the main target) is checked. Checked LEH
caps and lips go to `talis_check` as its `leh`, so their 3ω clearance is an LEH-clearance
review; it does not count as a failure. No component is a diagnostic by default. Components
the selection was already made for keep their roles, and a selection made afresh clears the
diagnostics too.
"""
function default_selection!(tl::TaLISState, t::Target; capture = (), observed = ())
    names = surface_names(t)
    fresh = !any(in(names), tl.capture[])
    _update_roles!(tl.capture, tl.hardware, tl.known, names,
                   n -> n in capture ? 1 : n in observed ? 0 : 2; tl.guess)
    _assign!(tl.diagnostics,
             fresh ? Symbol[] : filter(n -> n in names && !(n in tl.capture[]) && !(n in tl.hardware[]),
                                       tl.diagnostics[]))
    return tl
end

# Components that form an entrance-hole edge: a hohlraum part's caps and lips
# (`<part>_cap_top`, …).
_leh_edge(n::Symbol) = occursin(r"_(cap_top|cap_bottom|leh_top_lip|leh_bottom_lip)$", String(n))

"""
    set_talis_role!(tl::TaLISState, component::Symbol, role::Symbol)

Make a component a `:capture` surface, checked `:hardware`, `:diagnostic` hardware
(the 1ω diagnostic clearance instead of the 0.2 mm one), or none of them (`:none`).
"""
function set_talis_role!(tl::TaLISState, name::Symbol, role::Symbol)
    role in (:capture, :hardware, :diagnostic, :none) ||
        throw(ArgumentError("role must be :capture, :hardware, :diagnostic, or :none"))
    tl.guess[] = filter(!=(name), tl.guess[])      # a role set by hand replaces the guess
    cp = filter(!=(name), tl.capture[])
    hw = filter(!=(name), tl.hardware[])
    dg = filter(!=(name), tl.diagnostics[])
    role === :capture && push!(cp, name)
    role === :hardware && push!(hw, name)
    role === :diagnostic && push!(dg, name)
    _assign!(tl.capture, cp)
    _assign!(tl.hardware, hw)
    _assign!(tl.diagnostics, dg)
    return tl
end

"""
    talis_role(tl::TaLISState, component::Symbol) -> Symbol

`:capture`, `:hardware`, `:diagnostic` or `:none` (see [`set_talis_role!`](@ref)).
"""
talis_role(tl::TaLISState, name::Symbol) =
    name in tl.capture[] ? :capture : name in tl.hardware[] ? :hardware :
    name in tl.diagnostics[] ? :diagnostic : :none

"""
    set_talis_pivot!(tl::TaLISState, pivot::Symbol)

One of [`TALIS_PIVOTS`](@ref).
"""
function set_talis_pivot!(tl::TaLISState, pivot::Symbol)
    pivot in TALIS_PIVOTS || throw(ArgumentError("pivot must be one of $TALIS_PIVOTS"))
    _assign!(tl.pivot, pivot)
    return tl
end

"""
    edit_talis!(tl::TaLISState, key::Symbol, text) -> Bool

Edit a TaLIS setting from text. The settings are `:tolerance` (degrees, ≥ 0),
`:pivot_point` (`"x, y, z"` in mm), `:incidence_power` (percent of the beam power, 0 to
100), and `:incidence_area` (mm², ≥ 0). A rejected value sets `error` and returns `false`.
"""
function edit_talis!(tl::TaLISState, key::Symbol, text)
    try
        if key === :tolerance
            v = _parse_number(text, "the rule tolerance"; nonnegative = true)
            v < 90 || throw(ArgumentError("the rule tolerance is an angle below 90°"))
            _assign!(tl.tolerance, v)
        elseif key === :incidence_power
            v = _parse_number(text, "the steep-face power threshold"; nonnegative = true)
            v <= 100 || throw(ArgumentError("the steep-face power threshold is a percentage of the beam power, at most 100"))
            _assign!(tl.incidence_power, v / 100)
        elseif key === :incidence_area
            _assign!(tl.incidence_area, _parse_number(text, "the steep-face area threshold"; nonnegative = true))
        elseif key === :pivot_point
            parts = split(strip(string(text)), r"[\s,;]+"; keepempty = false)
            length(parts) == 3 ||
                throw(ArgumentError("the pivot point must be three coordinates x, y, z (mm), not \"$text\""))
            _assign!(tl.pivot_point, Tuple(_parse_number(p, "a pivot coordinate") for p in parts))
        else
            throw(ArgumentError("unknown TaLIS setting :$key"))
        end
        tl.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        tl.error[] = _errmsg(err)
        return false
    end
end

"""
    talis_kwargs(tl::TaLISState, rv::ReviewState) -> NamedTuple

The keyword arguments of the `talis_check` call: capture and hardware components, the
checked LEH caps and lips (`leh`), the parts with the *Translucent film* setting
(`transparent`, as in [`clearance_kwargs`](@ref)), the diagnostics
(3ω-checked as hardware, and kept from 1ω light by the diagnostic rule instead of the
0.2 mm 1ω clearance), the rule tolerance and its pivot, the steep-face thresholds of the
incidence rule, the clearance check's error stack (pointing, positioning, hardware
tolerance, focus) and hardware sampling level.
[`start_talis!`](@ref) adds the entrance-hole edges that it finds on the cavity walls.
"""
function talis_kwargs(tl::TaLISState, rv::ReviewState)
    e = rv.errors[]
    checked = Tuple(unique([tl.capture[]; tl.hardware[]]))
    pivot = tl.pivot[] === :point ? tl.pivot_point[] : tl.pivot[]
    return (; capture = Tuple(tl.capture[]), hardware = Tuple(unique([checked...; tl.diagnostics[]])),
            leh = Tuple(n for n in tl.hardware[] if _leh_edge(n)), transparent = Tuple(rv.transparent[]),
            omega1_components = checked,
            diagnostics = Tuple(tl.diagnostics[]),
            omega1 = tl.omega1[], tolerance = tl.tolerance[], pivot,
            incidence_power = tl.incidence_power[], incidence_area = tl.incidence_area[],
            pointing = e[:pointing], target_offset = e[:target_offset],
            hardware_tolerance = e[:hardware_tolerance], focus = e[:focus],
            level = REVIEW_QUALITY[rv.quality[]].level)
end

"""
    start_talis!(tl::TaLISState, rv::ReviewState, target, beams; references = Dict(),
                 deliver = f -> f(), spawn = true)

Run `talis_check` on `beams` (on a worker with `spawn`), with the settings of `tl`
and the error stack of `rv` (see [`talis_kwargs`](@ref)). `references` maps the names of
remeshed CAD parts to their file facets ([`talis_references`](@ref)), on which the check
fits the surfaces of each part. The result arrives through `deliver`.
[`cancel_talis!`](@ref) drops it.
"""
function start_talis!(tl::TaLISState, rv::ReviewState, t::Target, beams::AbstractVector;
                      references::AbstractDict = Dict{Symbol,Mesh}(), deliver = f -> f(), spawn::Bool = true)
    tl.running[] && return tl
    msg = isempty(beams) ? "no beams are enabled" :
          isempty(tl.capture[]) ? "choose the capture components that intercept the beams" : nothing
    msg === nothing || (tl.status[] = uppercasefirst(msg); return tl)
    kw = talis_kwargs(tl, rv)
    walls = copy(rv.walls[])
    bs = collect(beams)
    g = (tl.generation[] += 1)
    tl.inputs[] = (t, bs, kw)
    tl.started[] = time()
    tl.status[] = "Checking…"
    tl.running[] = true
    job = function ()
        out = _try_job(() -> (talis_check(t, bs; _with_entrance_edges(t, kw, walls)..., references),
                              kw.omega1 ? omega1_disposition(t, bs; disposition_kwargs(t, kw)..., references) : nothing))
        deliver(() -> _finish_talis!(tl, out, g))
    end
    _run_job(job, spawn)
    return tl
end

function _finish_talis!(tl::TaLISState, out, g::Integer)
    g == tl.generation[] || return tl                  # canceled or superseded
    if out.err === nothing
        clear_talis_focus!(tl)
        tl.disposition[] = last(out.value)
        tl.report[] = first(out.value)
        tl.status[] = @sprintf("Done in %s: ", _seconds(time() - tl.started[])) * talis_brief(tl)
    else
        tl.status[] = "Failed: " * _errmsg(out.err)
    end
    tl.running[] = false
    return tl
end

"""
Color modes that draw hardware in the 3D view from the TaLIS 1ω disposition.
`:omega1_disposition` shows the verdict in the [`DISPOSITION_COLORS`](@ref), and
`:omega1_margin` shows the worst-case 1ω clearance margin (mm).
"""
const DISPOSITION_MODES = (:omega1_disposition, :omega1_margin)

"""
Hex colors of the 1ω verdicts.

- Gray: hardware that clears, and hardware in the footprint that surfaces upstream shadow.
- Bluish green: hardware in the footprint that scatters by its curvature.
- Amber: hardware that is tight, clears only by its reflection, or needs review.
- Vermilion: hardware that fails.
- Light gray: hardware that the check did not cover.
"""
const DISPOSITION_COLORS = Dict(:unchecked => "#D9D9D9", :clear => "#9E9E9E", :tight => "#E69F00",
                                :shadowed => "#9E9E9E", :curved_safe => "#009E73", :specular_clear => "#E69F00",
                                :review => "#E69F00", :fail => "#D55E00")

# Labels of the 1ω verdicts in the status line and the 3D view's labels.
const _DISPOSITION_LABELS = Dict(:clear => "clear", :tight => "tight", :shadowed => "shadowed by surfaces upstream",
                                 :curved_safe => "safe by curvature", :specular_clear => "clear by reflection",
                                 :review => "review", :fail => "fail")

"Largest margin (mm) that the disposition tracks, which is also the largest tight threshold."
const DISPOSITION_RANGE = 5.0

"""
    disposition_kwargs(target, kw) -> NamedTuple

Return the keyword arguments for the `omega1_disposition` call that accompanies a
`talis_check` call with the keywords `kw` ([`talis_kwargs`](@ref)). The call uses the
same components, diagnostics, tolerance, and error stack, and it tracks margins up to
[`DISPOSITION_RANGE`](@ref). A target with more than 20,000
triangles gets one verdict per facet, because CAD facets are already fine.
"""
disposition_kwargs(t::Target, kw) =
    (; components = kw.omega1_components, diagnostics = kw.diagnostics, tolerance = kw.tolerance,
     pivot = kw.pivot, pointing = kw.pointing, target_offset = kw.target_offset,
     hardware_tolerance = kw.hardware_tolerance, focus = kw.focus, margin_range = DISPOSITION_RANGE,
     level = length(t.tri_area) > 20_000 ? 0 : kw.level)

"""
    set_disposition_filter!(tl::TaLISState; tight = tl.tight[], hide_curved = tl.hide_curved[]) -> tl

Set the margin (mm, 0 to [`DISPOSITION_RANGE`](@ref)) up to which hardware that clears
the 1ω footprints is drawn as tight, and whether hardware that scatters by its curvature
is drawn as clear, so that a review shows only tight and failing hardware. Neither
setting changes the check.
"""
function set_disposition_filter!(tl::TaLISState; tight::Real = tl.tight[], hide_curved::Bool = tl.hide_curved[])
    0 <= tight <= DISPOSITION_RANGE ||
        throw(ArgumentError("the tight threshold is between 0 and $DISPOSITION_RANGE mm"))
    _assign!(tl.tight, Float64(tight))
    _assign!(tl.hide_curved, hide_curved)
    return tl
end

"""
    disposition_of(tl::TaLISState, target) -> Union{Nothing,Omega1Disposition}

Return the 1ω disposition of the last check if it was computed for `target`, or
`nothing` otherwise. The result is `nothing` before the first check, with the 1ω rules
off, or after a target change.
"""
function disposition_of(tl::TaLISState, t::Target)
    d = tl.disposition[]
    (d === nothing || tl.inputs[] === nothing || first(tl.inputs[]) !== t) && return nothing
    return d
end

"""
    disposition_status(tl::TaLISState, target) -> Union{Nothing,Vector{Symbol}}

Return the drawn 1ω verdict per mesh triangle of `target`. These are the check verdicts
with the tight threshold and curved-safe filter of `tl` applied
([`set_disposition_filter!`](@ref)). The result is `nothing` without a disposition for
`target`.
"""
function disposition_status(tl::TaLISState, t::Target)
    d = disposition_of(tl, t)
    d === nothing && return nothing
    thr, hide = tl.tight[], tl.hide_curved[]
    return map(d.status, d.margin) do st, m
        st in (:clear, :tight) ? (m <= thr ? :tight : :clear) :
        (st === :curved_safe && hide) ? :clear : st
    end
end

"""
    disposition_info(tl::TaLISState, target, beams, triangle) -> String

Return the 1ω check result at mesh triangle `triangle` of `target`. The text states the
verdict and the worst-case margin, with the beam and beamlet that set the margin, and it
lists the radii of curvature used for the verdict. It also gives the open port nearest to the reflection,
with its angle. The text is empty without a disposition for `target`.
"""
function disposition_info(tl::TaLISState, t::Target, beams::AbstractVector, k::Integer)
    d = disposition_of(tl, t)
    (d === nothing || !checkbounds(Bool, d.status, k)) && return ""
    st = d.status[k]
    st === :unchecked && return "not covered by the 1ω check"
    io = IOBuffer()
    print(io, get(_DISPOSITION_LABELS, st, String(st)))
    if isfinite(d.margin[k])
        b = d.beam[k]
        @printf(io, "; 1ω margin %+.3f mm (%s, beamlet %d)", d.margin[k],
                checkbounds(Bool, beams, b) ? beams[b].name : "beam $b", d.beamlet[k])
    else
        @printf(io, "; 1ω margin above %g mm", d.settings.margin_range)
    end
    rad(r) = isfinite(r) ? @sprintf("%.3g mm", r) : "flat"
    isnan(d.R1[k]) || print(io, "; radii of curvature ", rad(d.R1[k]), ", ", rad(d.R2[k]))
    d.port[k] == 0 ||
        @printf(io, "; reflection %.1f° from open port %d (%.0f° required)", d.port_angle[k], d.port[k],
                d.settings.reflection_angle)
    return String(take!(io))
end

"""
    focus_talis_row!(tl::TaLISState, i) -> tl

Put row `i` of [`talis_rows`](@ref) under inspection. `tl.focus[]` becomes `(; index, row,
approach, reflection, surface, cone, pinch, slice)`.

- For a 1ω row, `approach` is the closest approach of the 1ω footprint to the row point
  (`Briareus.omega1_closest_approach`), and `surface` is its 3D-view drawing
  ([`closest_approach_surface`](@ref)).
- For a management row decided on reflection, `reflection` is the reflection, and `cone`
  is its drawing ([`reflection_cone`](@ref)). `slice` is the plane across the beamlet
  through the hardware point (`Briareus.omega1_slice`), which the TaLIS tab draws
  ([`slice_drawing`](@ref)).
- With the pinch mode on ([`set_talis_pinch!`](@ref)), `pinch` contains the approaches of
  other beams that come within the tight threshold of the row part, each with its
  surface. Otherwise it is empty.

Fields that do not apply are `nothing`. A row out of range clears the focus, as a new
check does.
"""
function focus_talis_row!(tl::TaLISState, i::Integer)
    rows = talis_rows(tl)
    (tl.inputs[] === nothing || !checkbounds(Bool, rows, i)) && return clear_talis_focus!(tl)
    row = rows[i]
    t, bs, _ = tl.inputs[]
    r = tl.report[]
    approach = row.rule in (:clearance_1w, :management_1w, :diagnostic_1w) ?
               omega1_closest_approach(t, bs, r, row) : nothing
    reflection = omega1_reflection(r, row)
    surface = approach === nothing ? nothing : closest_approach_surface(approach)
    cone = reflection === nothing ? nothing :
           reflection_cone(reflection; length = max(2.0, 0.5 * t.scale), required = r.settings.reflection_angle,
                           tolerance = r.settings.tolerance)
    near = (tl.pinch[] && approach !== nothing) ?
           [a for a in pinch_approaches(tl, row.component; threshold = tl.tight[]) if a.beam != approach.beam] :
           Omega1Approach[]
    pinch = [(; approach = a, surface = closest_approach_surface(a)) for a in near]
    slice = approach === nothing ? nothing : omega1_slice(t, approach)
    tl.focus[] = (; index = Int(i), row, approach, reflection, surface, cone, pinch, slice)
    return tl
end

"""
    slice_drawing(slice) -> NamedTuple

Return the data that the TaLIS tab draws for the plane across a 1ω beamlet through the
hardware point (`Briareus.omega1_slice`), with lengths in mm. `window` holds the drawn
region as `p0, p1, q0, q1`. `nominal` and `worst` hold the two footprint squares, each as
the center `p`, `q` and the half side. `hardware` holds the hardware cross-section, four
numbers per segment, and `caliper` holds the two ends of the shortest distance, whose
length is `distance` and whose label is `distance_text`. `bar` is the length of a scale
bar that fits in a quarter of the region, 1, 2, or 5 times a power of ten, and `bar_text`
is its label. `caption` is [`slice_text`](@ref), with the part labeled as in target `t`.
"""
function slice_drawing(sl, t = nothing)
    sq(s) = Float64[s.center..., s.half]
    span = (sl.window[2] - sl.window[1]) / 4
    bar = exp10(floor(log10(span)))
    bar = 5bar <= span ? 5bar : 2bar <= span ? 2bar : bar
    return (; window = collect(Float64, sl.window), nominal = sq(sl.nominal), worst = sq(sl.worst),
            hardware = Float64[x for (u, v) in sl.hardware for x in (u..., v...)],
            caliper = Float64[sl.caliper[1]..., sl.caliper[2]...], distance = Float64(sl.distance),
            distance_text = @sprintf("%.3f mm", sl.distance), bar, bar_text = @sprintf("%g mm", bar),
            caption = slice_text(sl, t))
end

"""
    slice_text(slice, t = nothing) -> String

Return the caption for the TaLIS tab's slice. The caption gives the beam and part and the
worst-case 1ω margin. It also gives the plane's axial station and the focus offset at which
the footprint is closest. With
target `t`, the part is labeled by [`component_text`](@ref).
"""
slice_text(sl, t = nothing) =
    @sprintf("%s / %s: 1ω margin %+.3f mm, in the plane %.2f mm past the 3ω focus (focus %+g mm)", sl.beam,
             t === nothing ? component_label(sl.component) : component_text(t, sl.component), sl.margin, sl.s_star,
             sl.focus_shift)

"""
    pinch_approaches(tl::TaLISState, part; threshold = 1.0) -> Vector{Omega1Approach}

The closest approach to `part` (a part or component name) of every beam of the last
check that has a 1ω footprint and whose worst-case 1ω margin there is below `threshold`
(mm), by increasing margin: the beams that pinch the part. The error set and footprint
are those of the report, and the margin is measured against the 0.2 mm clearance, for a
diagnostic component too. Empty before a check.
"""
function pinch_approaches(tl::TaLISState, part; threshold::Real = 1.0)
    (tl.inputs[] === nothing || tl.report[] === nothing) && return Omega1Approach[]
    t, bs, _ = tl.inputs[]
    s = tl.report[].settings
    kw = (; s.tolerance, pivot = s.pivot === :point ? s.pivot_point : s.pivot, s.pointing, s.target_offset,
          s.hardware_tolerance, s.focus, s.omega1_margin, s.omega1_edge, s.omega1_size, s.omega1_focus,
          s.lens_distance)
    out = Omega1Approach[]
    for (i, b) in enumerate(bs)
        has_unconverted(b) || continue
        a = omega1_closest_approach(t, bs, i => Symbol(part); kw...)
        a.margin < threshold && push!(out, a)
    end
    return sort!(out; by = a -> a.margin)
end

"""
    set_talis_pinch!(tl::TaLISState, on::Bool) -> tl

Switch the pinch mode: with a 1ω row under inspection, the 3D view also draws the nearest
side of every other beam whose 1ω margin to the part of the row is below the tight
threshold ([`set_disposition_filter!`](@ref)), in place of the whole 1ω volumes of the
beams around a part.
"""
function set_talis_pinch!(tl::TaLISState, on::Bool)
    _assign!(tl.pinch, on)
    f = tl.focus[]
    f === nothing || focus_talis_row!(tl, f.index)
    return tl
end

"""
    disposition_label(sess, triangle) -> String

Return the 1ω check result at mesh triangle `triangle` as the 3D view shows it under the
pointer. The label gives the component name, followed by the clauses of
[`disposition_info`](@ref), one per line. It is empty outside a 1ω color mode
([`DISPOSITION_MODES`](@ref)) and without a disposition for the target.
"""
function disposition_label(sess, k::Integer)
    info = _disposition_text(sess, k)
    isempty(info) && return ""
    t = sess.target.target[]
    return String(t.components[t.tri_comp[k]].name) * "\n" * replace(info, "; " => "\n")
end

function _disposition_text(sess, k::Integer)
    sess.view.color[] in DISPOSITION_MODES || return ""
    t = sess.target.target[]
    tl = sess.talis
    (tl.inputs[] === nothing || !checkbounds(Bool, t.tri_comp, k)) && return ""
    return disposition_info(tl, t, tl.inputs[][2], k)
end

"""
    pick_disposition!(sess, triangle) -> Bool

With the target colored by a 1ω mode ([`DISPOSITION_MODES`](@ref)), show the check
result at mesh triangle `triangle` ([`disposition_info`](@ref)) in the status line, after
the component name. Returns whether the status changed. In another color mode or without
a disposition for the target, the function does nothing.
"""
function pick_disposition!(sess, k::Integer)
    info = _disposition_text(sess, k)
    isempty(info) && return false
    t = sess.target.target[]
    sess.status[] = String(t.components[t.tri_comp[k]].name) * ": " * info
    return true
end

"Take the row under inspection out of the 3D view ([`focus_talis_row!`](@ref))."
clear_talis_focus!(tl::TaLISState) = (tl.focus[] === nothing || (tl.focus[] = nothing); tl)

"""
    talis_focus_text(tl::TaLISState) -> String

The terms of the margin of the 1ω row under inspection, one per line from the nominal
distance to the margin, then the reflection of a management row: its angle to the
threatened port and the projected areas. Empty without such a row.
"""
function talis_focus_text(tl::TaLISState)
    f = tl.focus[]
    f === nothing && return ""
    lines = f.surface === nothing ? String[] : copy(f.surface.budget)
    x = f.reflection
    isempty(f.pinch) ||
        push!(lines, "also within the tight threshold: " *
                     join((@sprintf("%s %+.3f mm", p.approach.beam, p.approach.margin) for p in f.pinch), ", "))
    x === nothing ||
        push!(lines, @sprintf("reflection %.1f° from open port %d (θ %.1f°, φ %.1f°, circled in the 3D view), minus %.1f° normal spread; %.3g of the %.3g mm² of lit specular surface in the footprint reflect within the required angle, with %.3g%% of the beam's 1ω power",
                              x.angle, x.port_index, acosd(clamp(x.port[3] / norm(x.port), -1, 1)),
                              mod(atand(x.port[2], x.port[1]), 360), x.spread, x.offending_area, x.exposed_area,
                              100 * x.reflected_fraction))
    (f.cone === nothing || !isempty(f.cone.faces)) ||
        push!(lines, @sprintf("the cone is not drawn, because its half-angle with the normal spread is %.1f°", f.cone.half_angle))
    return join(lines, "\n")
end

"""
    talis_view!(sess, kind::Symbol) -> sess

Turn the 3D view to the 1ω row under inspection ([`focus_talis_row!`](@ref)), in
orthographic projection: `:daylight` looks down the beamlet, so that the gap seen
between the hardware and the 1ω contour is the transverse distance of the rule
([`daylight_view`](@ref)); `:grazing` looks along the nearest side of the beamlet
([`grazing_view`](@ref)). Nothing changes without such a row.
"""
function talis_view!(sess, kind::Symbol)
    kind in (:daylight, :grazing) || throw(ArgumentError("the view is :daylight or :grazing"))
    f = sess.talis.focus[]
    (f === nothing || f.approach === nothing) && return sess
    v = kind === :daylight ? daylight_view(f.approach) : grazing_view(f.approach)
    # the camera shows a height of 2 D tan(fov/2) at its look-at distance D (fov 30°)
    D = v.width / 2 / tand(15.0)
    sess.view.camera[] = (; eye = Tuple(v.center - D * v.direction), lookat = Tuple(v.center),
                          up = Tuple(v.up), ortho = true, turntable = false)
    return sess
end

"""
    cancel_talis!(tl::TaLISState)

Drop the check in progress. `talis_check` does not take a progress callback, so the
worker runs to the end and the result is discarded. The previous report stays.
"""
function cancel_talis!(tl::TaLISState)
    tl.running[] || return tl
    tl.generation[] += 1
    tl.running[] = false
    tl.status[] = "Canceled"
    return tl
end

"""
    talis_rows(tl::TaLISState) -> Vector{TaLISRow}

Every row of the report: failures first, then review, then pass, each by margin.
"""
talis_rows(tl::TaLISState) =
    tl.report[] === nothing ? TaLISRow[] : violations(tl.report[]; status = (:fail, :review, :pass))

"""
    talis_rule_rows(tl::TaLISState) -> Vector{NamedTuple}

One row per rule in the report: `(; rule, label, requirement, pass, review, deferred,
fail, worst)` with `worst` the row of smallest margin. `deferred` counts the 1ω clearance
checks that do not clear ([`FINDING_STATUSES`](@ref)), and `review` leaves them out.
"""
function talis_rule_rows(tl::TaLISState)
    r = tl.report[]
    r === nothing && return NamedTuple[]
    out = NamedTuple[]
    for rule in keys(TALIS_RULE_LABELS)
        rs = [x for x in r.rows if x.rule === rule]
        isempty(rs) && continue
        nr = count(x -> x.status === :review, rs)
        deferred = rule === :clearance_1w ? nr : 0
        push!(out, (; rule, label = TALIS_RULE_LABELS[rule],
                    requirement = talis_requirement(rule, r.settings),
                    pass = count(x -> x.status === :pass, rs),
                    review = nr - deferred, deferred,
                    fail = count(x -> x.status === :fail, rs),
                    worst = rs[argmin([x.margin for x in rs])]))
    end
    return out
end

"""
The statuses of a finding ([`talis_findings`](@ref)), in list order. A 1ω clearance check
that does not clear is `:deferred`: the 1ω management check of the same beam and part
determines the outcome, so the clearance check needs no separate review.
"""
const FINDING_STATUSES = (:fail, :review, :deferred, :pass)

"The reason shown for the deferred 1ω clearance checks ([`FINDING_STATUSES`](@ref))."
const TALIS_DEFERRED_NOTE = "The 1ω footprint does not clear the part. The 1ω management check of the same " *
                            "beam and part determines the outcome."

# A number in a check's note. Notes that differ only in their numbers state one reason.
const _NOTE_NUMBER = r"[-+]?\d+(\.\d+)?(e[-+]?\d+)?"

"""
    talis_findings(tl::TaLISState) -> Vector{NamedTuple}

Group the checks of the report into findings, so that a report with thousands of checks
is shown as a short list. A finding contains the checks that share the same status, rule,
and reason, on any part and beam. Two checks have the same reason when their notes differ
only in the numbers. The passing checks of a rule form one finding.

Each finding is `(; key, status, rule, label, requirement, reason, worst, members, parts)`.

- `status` is one of [`FINDING_STATUSES`](@ref).
- `label` and `requirement` are the rule's short name and its requirement.
- `reason` is the note of the worst check, [`TALIS_DEFERRED_NOTE`](@ref) for a deferred
  finding, or `""` for a passing one.
- `worst` is the check with the smallest margin.
- `members` are the indices of the checks in [`talis_rows`](@ref), by increasing margin.
- `parts` splits the finding by component as `(; key, component, worst, members)`, with
  the component of the worst check first.

The findings are sorted by status, then by rule in report order, then by worst margin.
`key` identifies a finding or a part across reports. The result is cached for the report.
"""
function talis_findings(tl::TaLISState)
    r = tl.report[]
    r === nothing && (tl.findings[] = nothing; return NamedTuple[])
    cached = tl.findings[]
    cached !== nothing && first(cached) === r && return last(cached)
    rows = talis_rows(tl)
    status(x) = x.rule === :clearance_1w && x.status === :review ? :deferred : x.status
    index = Dict{Tuple{Symbol,Symbol,String},Int}()
    groups = Tuple{Tuple{Symbol,Symbol,String},Vector{Int}}[]
    for (i, x) in enumerate(rows)
        k = (status(x), x.rule, x.status === :pass ? "" : replace(x.note, _NOTE_NUMBER => "#"))
        j = get!(index, k) do
            push!(groups, (k, Int[]))
            length(groups)
        end
        push!(groups[j][2], i)
    end
    rules = collect(keys(TALIS_RULE_LABELS))
    place(rule) = something(findfirst(==(rule), rules), length(rules) + 1)
    rank(st) = findfirst(==(st), FINDING_STATUSES)
    sort!(groups; by = g -> (rank(g[1][1]), place(g[1][2]), rows[g[2][1]].margin), alg = MergeSort)
    out = NamedTuple[]
    for ((st, rule, cause), members) in groups
        key = string(st, "/", rule, "/", cause)
        parts = NamedTuple[]
        at = Dict{Symbol,Int}()
        for i in members
            c = rows[i].component
            j = get!(at, c) do
                push!(parts, (; key = string(key, "/", c), component = c, worst = rows[i], members = Int[]))
                length(parts)
            end
            push!(parts[j].members, i)
        end
        worst = rows[members[1]]
        push!(out, (; key, status = st, rule, label = get(TALIS_RULE_LABELS, rule, String(rule)),
                    requirement = talis_requirement(rule, r.settings),
                    reason = st === :deferred ? TALIS_DEFERRED_NOTE : st === :pass ? "" : worst.note,
                    worst, members, parts))
    end
    tl.findings[] = (r, out)
    return out
end

"""
    reflected_share(tl::TaLISState, members) -> Float64

Return the largest share of a beam's 1ω light that one check reflects within the required
angle of an open quad, over the checks `members` (indices in [`talis_rows`](@ref)). The
share is `Omega1Reflection.reflected_fraction`. Checks that were not decided on reflection
count as zero.
"""
function reflected_share(tl::TaLISState, members)
    r = tl.report[]
    r === nothing && return 0.0
    rows = talis_rows(tl)
    share = Dict((x.beam, x.component) => x.reflected_fraction for x in r.reflections)
    return maximum(i -> rows[i].rule === :management_1w ? get(share, (rows[i].beam, rows[i].component), 0.0) : 0.0,
                   members; init = 0.0)
end

"""
    open_findings(tl::TaLISState) -> Vector{NamedTuple}

Return the findings that fail or need review ([`talis_findings`](@ref)). These are the
items that a designer acts on. The deferred and passing findings are left out.
"""
open_findings(tl::TaLISState) = [f for f in talis_findings(tl) if f.status in (:fail, :review)]

"""
The requirements the TaLIS checks leave out, in a line for the report's notes
(`Briareus.TALIS_OUT_OF_SCOPE` has each one in full, as the CSV export writes them).
"""
const TALIS_SCOPE_NOTE = "Out of scope: positioner clearance, TAS clearance and withdrawal, " *
                         "shroud swept volume, ARC beam footprints."

"""
    talis_notes(tl::TaLISState) -> Vector{NamedTuple}

Return the report's open points and assumptions as `(; kind, text)` rows, each a short
line.

- `:tolerance`: the rule tolerance as applied, always first and also present before a
  check.
- `:settings`: the error set, then the incidence ray and its steep-face thresholds.
- `:skipped`: each check that the report did not evaluate.
- `:scope`: the out-of-scope requirements in one line ([`TALIS_SCOPE_NOTE`](@ref)).
- `:source`: the rule source.

The window's Help describes the tolerance with `TALIS_TOLERANCE_NOTE`.
"""
function talis_notes(tl::TaLISState)
    r = tl.report[]
    notes = NamedTuple[]
    if r === nothing
        piv = tl.pivot[]
        txt = piv === :tcc ? "r = distance from TCC" : piv === :aim ? "r = distance from the beam's aim point" :
              piv === :max ? "r = larger of the distances from TCC and from the aim point" :
              @sprintf("r = distance from (%g, %g, %g) mm", tl.pivot_point[]...)
        push!(notes, (; kind = :tolerance,
                      text = @sprintf("Rule tolerance %g° as a lateral allowance r·tan(%g°), %s.",
                                      tl.tolerance[], tl.tolerance[], txt)))
    else
        s = r.settings
        push!(notes, (; kind = :tolerance,
                      text = @sprintf("Rule tolerance %g° as a lateral allowance r·tan(%g°), %s.",
                                      s.tolerance, s.tolerance, s.pivot_text)))
        push!(notes, (; kind = :settings,
                      text = @sprintf("Errors, added linearly: transverse %g mm (pointing %g + positioning %g + hardware %g), focus ±%g mm.",
                                      s.transverse, s.pointing, s.target_offset,
                                      s.hardware_tolerance, s.focus)))
        push!(notes, (; kind = :settings,
                      text = @sprintf("Incidence on the beam axis; steep faces count from %g%% of the beam power and %g mm² of beam cross-section.",
                                      100 * s.incidence_power, s.incidence_area)))
        for n in r.notes
            push!(notes, (; kind = :skipped, text = "Not evaluated: " * n))
        end
    end
    push!(notes, (; kind = :scope, text = TALIS_SCOPE_NOTE))
    push!(notes, (; kind = :source, text = "Rules from " * TALIS_SOURCE))
    return notes
end

"""
    talis_brief(tl::TaLISState) -> String

Return the outcome of the checks in a line: the beams and checks, then the findings that
fail or need review ([`open_findings`](@ref)) with their checks in parentheses, such as
`"48 beams, 340 checks; 2 findings: 2 review (56 checks)"`.
"""
function talis_brief(tl::TaLISState)
    r = tl.report[]
    r === nothing && return "not run"
    isempty(r.rows) && return "no checks"
    nb = length(unique(x.beam for x in r.rows if x.rule !== :tas_stay_in))
    head = string(counted(nb, "beam"), ", ", counted(length(r.rows), "check"), "; ")
    fs = open_findings(tl)
    isempty(fs) && return head * "all pass"
    tallies = String[]
    for status in (:fail, :review)
        g = [f for f in fs if f.status === status]
        isempty(g) || push!(tallies, string(length(g), " ", status, " (", counted(sum(f -> length(f.members), g), "check"), ")"))
    end
    return string(head, counted(length(fs), "finding"), ": ", join(tallies, ", "))
end

"""
    export_talis(tl::TaLISState, path) -> path

Write the report with `write_talis_csv`.
"""
function export_talis(tl::TaLISState, path::AbstractString)
    tl.report[] === nothing && throw(ArgumentError("run the TaLIS checks first"))
    write_talis_csv(path, tl.report[])
    tl.status[] = "Wrote $(basename(path))"
    return path
end

"""
    talis_stale(tl::TaLISState, rv::ReviewState, target, beams) -> Bool

Whether anything the last check depends on changed since: the target, the enabled
beams, or any setting (the `talis_kwargs` of `tl` and `rv`: component roles, rule
tolerance and pivot, 1ω rules, error stack, sampling).
"""
function talis_stale(tl::TaLISState, rv::ReviewState, t::Target, beams::AbstractVector)
    inp = tl.inputs[]
    inp === nothing && return false
    return inp[1] !== t || inp[2] != beams || inp[3] != talis_kwargs(tl, rv)
end
