# The Review step computes the worst-case beam-to-hardware clearance (`clearance`) of the
# enabled beams on chosen hardware components, on a worker. `clearance` checks the beams in
# batches and reports progress through its callback between them; canceling returns the
# rows of the beams already checked. The TaLIS checks of the step are in talis.jl.

"""
Clearance-check quality presets: `:quick` (hardware sampled at triangle vertices and
4 sub-triangle points, 8 pointing-error angles, a 31-point spot grid for power) and
`:standard` (`clearance`'s defaults: 16 sub-points, 16 angles, 61-point grid).
"""
const REVIEW_QUALITY = Dict(:quick => (; level = 1, nangles = 8, nspot = 31),
                            :standard => (; level = 2, nangles = 16, nspot = 61))

"""
    review_batch() -> Int

Beams per `clearance` batch (its `batch` keyword): the progress and cancel
granularity of the clearance check. One beam per thread, at least 4.
"""
review_batch() = max(4, Threads.nthreads())

"Views of the Review step: worst-case clearance, or the TaLIS rule checks."
const REVIEW_VIEWS = (:clearance, :talis)

"""
    ReviewState()

State of the clearance check.

- `targets`: components that should intercept the beams. Hardware beyond a beam's
  intercept with its target is not checked.
- `hardware`: checked components.
- `transparent`: the parts with the *Translucent film* setting, such as capsule tents,
  except hohlraum windows. The beams pass through them, so the checks remove them from
  the target.
- `walls`: the cavity walls, whose entrance-hole edges the checks find
  (`Briareus.entrance_edges`) and report as review items.
- `peak_fraction`: envelope contour, as a fraction of each spot's peak.
- `wings`: whether to include the clearance-only `nif_wings` far field.
- `pointing`, `target_offset`, `hardware_tolerance`, `focus`: the error stack (mm), which
  the TaLIS checks also use.
- `quality`: a [`REVIEW_QUALITY`](@ref) key.
- `view`: the shown part of the step, one of [`REVIEW_VIEWS`](@ref).
- Job fields: `running`, `progress` `(beams done, total)`, `started`, `status`, `report`
  (a core `ClearanceReport`, partial with `canceled` set after a cancel), and `inputs`
  (the checked target, beams, and `clearance` keywords).
"""
struct ReviewState
    targets::Observable{Vector{Symbol}}
    hardware::Observable{Vector{Symbol}}
    transparent::Observable{Vector{Symbol}}
    walls::Observable{Vector{Symbol}}
    peak_fraction::Observable{Float64}
    wings::Observable{Bool}
    errors::Observable{Dict{Symbol,Float64}}
    quality::Observable{Symbol}
    view::Observable{Symbol}
    running::Observable{Bool}
    progress::Observable{Tuple{Int,Int}}
    started::Observable{Float64}
    status::Observable{String}
    error::Observable{String}
    report::Observable{Union{Nothing,ClearanceReport}}
    inputs::Base.RefValue{Any}
    known::Base.RefValue{Vector{Symbol}}         # components the roles were chosen for
    guess::Base.RefValue{Vector{Symbol}}         # fallback target, used when no roles have been assigned
    cancel::Threads.Atomic{Bool}
end

ReviewState() = ReviewState(Observable(Symbol[]), Observable(Symbol[]), Observable(Symbol[]),
                            Observable(Symbol[]), Observable(1e-4), Observable(true),
                            Observable(Dict(:pointing => 0.05, :target_offset => 0.025,
                                            :hardware_tolerance => 0.0, :focus => 1.0)),
                            Observable(:quick), Observable(:clearance), Observable(false),
                            Observable((0, 0)), Observable(0.0), Observable(""), Observable(""),
                            Observable{Union{Nothing,ClearanceReport}}(nothing), Ref{Any}(nothing),
                            Ref(Symbol[]), Ref(Symbol[]), Threads.Atomic{Bool}(false))

# Update two role lists (`first`, `second`) to match a target's components. Known
# components retain their roles. A new component is assigned `role(name)`, which is `1`
# for the first list, `2` for the second list, and `0` for neither. If no component
# retains the first role, the function reassigns every role. When role 1 has not been
# assigned to any component, the first component is added to the first list as a
# fallback and recorded in `guess`. `_drop_guess!` removes the fallback from the first
# list once role 1 has been assigned to another component.
function _update_roles!(first::Observable, second::Observable, known::Base.RefValue,
                        names::Vector{Symbol}, role; guess::Base.RefValue = Ref(Symbol[]))
    a = filter(in(names), first[])
    b = filter(in(names), second[])
    g = filter(in(a), guess[])
    fresh = isempty(a) || (!isempty(g) && any(n -> !(n in g) && role(n) == 1, names))
    fresh && (g = Symbol[])
    for n in names
        (fresh || !(n in known[])) || continue
        fresh && (filter!(!=(n), a); filter!(!=(n), b))
        r = role(n)
        r == 1 ? push!(a, n) : r == 2 && push!(b, n)
    end
    if isempty(a) && !isempty(names)              # without a default beam target
        a = names[1:1]
        b = filter(!=(a[1]), b)
        g = copy(a)
    end
    guess[] = g
    known[] = copy(names)
    _assign!(first, a)
    _assign!(second, b)
    return nothing
end

# Move the guessed first-role components (`_update_roles!`) to the second list once
# another component has the first role. A guessed component listed in `keep` stays in
# the first list, and one listed in `none` is removed from both lists.
function _drop_guess!(first::Observable, second::Observable, guess::Base.RefValue; keep = (), none = ())
    g = guess[]
    (isempty(g) || all(in(g), first[])) && return nothing
    guess[] = Symbol[]
    g = filter(!in(keep), g)
    _assign!(first, filter(!in(g), first[]))
    _assign!(second, unique!([second[]; [n for n in g if !(n in none)]]))
    return nothing
end

"""
    default_selection!(rv::ReviewState, t::Target; lands_on = (), none = ())

Choose the beam targets and hardware among a target's components. The surfaces listed in
`lands_on` intercept the beams. A session passes the parts with the wall, observed, and
foil roles, such as the wall and capsule of a hohlraum and every backlighter foil. The
check ignores the components in `none`, such as translucent films. All other
components, such as LEH caps, closed diagnostic windows, and a main-target sphere, are
checked as hardware. Components with an earlier selection retain their roles, and new
components are assigned the default role. Without a surface in `lands_on`, the first
component intercepts the beams until another component is assigned a role that
intercepts them.
"""
function default_selection!(rv::ReviewState, t::Target; lands_on = (), none = ())
    _update_roles!(rv.targets, rv.hardware, rv.known, surface_names(t),
                   n -> n in lands_on ? 1 : n in none ? 0 : 2; rv.guess)
    return rv
end

"""
    set_review_view!(rv::ReviewState, view::Symbol)

Show the clearance check or the TaLIS checks (one of [`REVIEW_VIEWS`](@ref)); the
viewer colors the beams by the shown report.
"""
function set_review_view!(rv::ReviewState, view::Symbol)
    view in REVIEW_VIEWS || throw(ArgumentError("view must be one of $REVIEW_VIEWS"))
    _assign!(rv.view, view)
    return rv
end

"""
    set_role!(rv::ReviewState, component::Symbol, role::Symbol)

Make a component a beam `:target`, checked `:hardware`, or neither (`:none`).
"""
function set_role!(rv::ReviewState, name::Symbol, role::Symbol)
    role in (:target, :hardware, :none) || throw(ArgumentError("role must be :target, :hardware, or :none"))
    rv.guess[] = filter(!=(name), rv.guess[])      # a role set by hand replaces the guess
    tg = filter(!=(name), rv.targets[])
    hw = filter(!=(name), rv.hardware[])
    role === :target && push!(tg, name)
    role === :hardware && push!(hw, name)
    _assign!(rv.targets, tg)
    _assign!(rv.hardware, hw)
    return rv
end

# The error-stack entries as the Clearance page labels them, for error messages.
const _REVIEW_ERROR_LABELS = Dict(:pointing => "the pointing error", :target_offset => "the target positioning",
                                  :hardware_tolerance => "the hardware tolerance", :focus => "the focus error")

"""
    edit_review!(rv::ReviewState, key::Symbol, text) -> Bool

Edit `:peak_fraction` or an error-stack entry (`:pointing`, `:target_offset`,
`:hardware_tolerance`, `:focus`, mm) from text. A rejected value sets `error` and
returns `false`.
"""
function edit_review!(rv::ReviewState, key::Symbol, text)
    try
        if key === :peak_fraction
            v = _parse_number(text, "the contour level"; positive = true)
            v < 1 || throw(ArgumentError("the contour level must be a fraction of peak below 1"))
            _assign!(rv.peak_fraction, v)
        elseif haskey(rv.errors[], key)
            v = _parse_number(text, get(_REVIEW_ERROR_LABELS, key, "the error"); nonnegative = true)
            e = copy(rv.errors[]); e[key] = v; _assign!(rv.errors, e)
        else
            throw(ArgumentError("unknown review setting :$key"))
        end
        rv.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        rv.error[] = _errmsg(err)
        return false
    end
end

"""
    clearance_kwargs(rv::ReviewState) -> NamedTuple

The keyword arguments of the `clearance` call the clearance check makes. The checked caps
and lips of hohlraum parts are the entrance-hole edges (`leh`). `transparent` lists the
parts with the *Translucent film* setting, except hohlraum windows.
[`start_clearance!`](@ref) adds the entrance-hole edges that it finds on the cavity walls.
"""
function clearance_kwargs(rv::ReviewState)
    e = rv.errors[]
    return (; targets = Tuple(rv.targets[]), hardware = Tuple(rv.hardware[]),
            leh = Tuple(n for n in rv.hardware[] if _leh_edge(n)), transparent = Tuple(rv.transparent[]),
            peak_fraction = rv.peak_fraction[], wings = rv.wings[] ? nif_wings() : SpotWing[],
            pointing = e[:pointing], target_offset = e[:target_offset],
            hardware_tolerance = e[:hardware_tolerance], focus = e[:focus],
            REVIEW_QUALITY[rv.quality[]]...)
end

"""
    clearance_problem(rv::ReviewState, beams) -> String

Return the reason why the clearance check cannot run on the enabled `beams`, as status
text, or `""` when [`start_clearance!`](@ref) can run it. The check needs an enabled
beam, a component that intercepts the beams, and a component to check.
"""
function clearance_problem(rv::ReviewState, beams::AbstractVector)
    isempty(beams) && return "No beams are enabled"
    isempty(rv.targets[]) && return "Choose the components that intercept the beams"
    isempty(rv.hardware[]) && return "Choose the hardware to check"
    return ""
end

"""
    start_clearance!(rv::ReviewState, target, beams; deliver = f -> f(), spawn = true,
                     batch = review_batch())

Check `beams` against the selected hardware of `target` with `clearance` (on a worker
with `spawn`). `clearance` checks `batch` beams at a time and reports `(; done,
total)` through its callback after each batch, which updates `progress` through
`deliver`; [`cancel_clearance!`](@ref) makes the callback stop the check after the
batch in flight, and the report keeps the rows already computed (`canceled` set). The
hardware that borders an entrance hole of the cavity that the `walls` field bounds
(`Briareus.entrance_edges`) joins the entrance-hole edges, whose rows are at most review
items.
"""
function start_clearance!(rv::ReviewState, t::Target, beams::AbstractVector;
                          deliver = f -> f(), spawn::Bool = true, batch::Integer = review_batch())
    rv.running[] && return rv
    msg = clearance_problem(rv, beams)
    isempty(msg) || (rv.status[] = msg; return rv)
    kw = clearance_kwargs(rv)
    walls = copy(rv.walls[])
    bs = collect(beams)
    rv.cancel[] = false
    rv.inputs[] = (t, bs, kw)
    rv.progress[] = (0, length(bs))
    rv.started[] = time()
    rv.status[] = "Checking…"
    rv.running[] = true
    job = function ()
        # runs on the job's task between batches: report progress, poll the cancel flag
        progress = function (p)
            done, total = p.done, p.total
            deliver(() -> (rv.progress[] = (done, total)))
            return rv.cancel[]
        end
        out = _try_job(() -> clearance(t, bs; _with_entrance_edges(t, kw, walls)..., callback = progress, batch))
        deliver(() -> _finish_clearance!(rv, out))
    end
    _run_job(job, spawn)
    return rv
end

# Return the keywords `kw` of a `clearance` or `talis_check` call with the hardware that
# borders an entrance hole of the cavity bounded by `walls` (`Briareus.entrance_edges`)
# added to `leh`. The keywords are unchanged without walls.
function _with_entrance_edges(t::Target, kw, walls)
    isempty(walls) && return kw
    hw = setdiff(kw.hardware, kw.leh)
    isempty(hw) && return kw
    found = entrance_edges(t, walls; hardware = hw, kw.transparent)
    return merge(kw, (; leh = Tuple(unique!([kw.leh...; found]))))
end

function _finish_clearance!(rv::ReviewState, out)
    rv.running[] || return rv                         # the check was canceled by `clear_design!`
    rep = out.value
    if out.err !== nothing
        rv.status[] = "Failed: " * _errmsg(out.err)
    elseif rep.canceled
        # Nothing has been checked yet, so no report is kept.
        rv.report[] = isempty(rep.rows) ? nothing : rep
        done, total = rv.progress[]
        rv.status[] = "Canceled after $done of " * counted(total, "beam")
    else
        rv.report[] = rep
        rv.status[] = "Done: " * review_brief(rv)
    end
    rv.running[] = false
    return rv
end

"""
    cancel_clearance!(rv::ReviewState)

Stop after the batch of beams in flight (`clearance`'s callback returns `true`); the
rows already computed are kept.
"""
cancel_clearance!(rv::ReviewState) = (rv.cancel[] = true; rv)

"""
    clearance_rows(rv::ReviewState) -> Vector{ClearanceRow}

Every row of the report, failures first, then review, then pass, each by worst-case
clearance.
"""
clearance_rows(rv::ReviewState) =
    rv.report[] === nothing ? ClearanceRow[] : violations(rv.report[]; status = (:fail, :review, :pass))

"""
    worst_rows(rv::ReviewState) -> Vector{ClearanceRow}

The closest beam for each checked component (`min_clearance`), in component order.
"""
function worst_rows(rv::ReviewState)
    rv.report[] === nothing && return ClearanceRow[]
    m = min_clearance(rv.report[])
    return [m[k] for k in rv.hardware[] if haskey(m, k)]
end

"""
    clearance_findings(rv::ReviewState) -> Vector{NamedTuple}

Group the rows of the report by status and component, so that a component that many
beams approach is one item to review. Each group is `(; key, status, component, worst,
members)`.

- `key` identifies the group across reports with the same components.
- `worst` is the group's row with the least clearance.
- `members` are the indices of the group's rows in [`clearance_rows`](@ref), by
  increasing clearance.

The groups are in the order of their worst rows: failures first, then reviews, then
passes.
"""
function clearance_findings(rv::ReviewState)
    out = NamedTuple[]
    index = Dict{Tuple{Symbol,Symbol},Int}()
    for (i, x) in enumerate(clearance_rows(rv))
        j = get!(index, (x.status, x.component)) do
            push!(out, (; key = string(x.status, "/", x.component), status = x.status, component = x.component,
                        worst = x, members = Int[]))
            length(out)
        end
        push!(out[j].members, i)
    end
    return out
end

# Return a positive number as text with two significant digits and a power of ten, such
# as "2.7 × 10¹²", or "10⁹" when the leading factor is one.
function _power_of_ten(x::Real)
    (isfinite(x) && x > 0) || return _sig_or_dash(x, 2)
    e = floor(Int, log10(x))
    m = round(x / 10.0^e; sigdigits = 2)
    m >= 10 && ((m, e) = (m / 10, e + 1))
    digits = ('⁰', '¹', '²', '³', '⁴', '⁵', '⁶', '⁷', '⁸', '⁹')
    power = "10" * (e < 0 ? "⁻" : "") * join(digits[d-'0'+1] for d in string(abs(e)))
    return m == 1 ? power : string(@sprintf("%.2g", m), " × ", power)
end

"""
    clearance_reason(rv::ReviewState, finding) -> String

Return the reason for the status of the group `finding` ([`clearance_findings`](@ref)).
The status of a pair depends on the peak intensity and on the fraction of the beam power
on the component, and not on the clearance distance. The text gives each quantity that
exceeds its threshold, with the largest value over the group's pairs. A passing group has
an empty text unless its worst-case envelope overlaps the component. The text then gives
the cause of the pass: the light stays below the review thresholds.
"""
function clearance_reason(rv::ReviewState, f)
    r = rv.report[]
    r === nothing && return ""
    rows = clearance_rows(rv)
    xs = [rows[i] for i in f.members]
    if f.status === :pass
        return minimum(x -> x.clearance, xs) < 0 ?
               "The worst-case envelope overlaps the component, but peak intensity and intercepted power remain below the review thresholds." :
               ""
    end
    th = r.thresholds
    peak, share = maximum(x -> x.peak_intensity, xs), maximum(x -> x.intercepted, xs)
    # A pair on an entrance-hole edge is a review item even above the fail thresholds.
    capped = f.status === :review && f.component in r.leh &&
             (peak > th.fail_intensity || share > th.fail_fraction)
    tier = f.status === :fail || capped ? "fail" : "review"
    Ilim, flim = tier == "fail" ? (th.fail_intensity, th.fail_fraction) : (th.review_intensity, th.review_fraction)
    pct(x) = string(round(100 * x; sigdigits = 2), "%")
    parts = String[]
    peak > Ilim &&
        push!(parts, string("The peak intensity reaches ", _power_of_ten(peak), " W/cm², above the ", tier,
                            " threshold of ", _power_of_ten(Ilim), " W/cm²."))
    share > flim &&
        push!(parts, string("A beam deposits up to ", pct(share), " of its power on the component, above the ", tier,
                            " threshold of ", pct(flim), "."))
    capped && push!(parts, "An entrance-hole edge is at most a review item.")
    return join(parts, " ")
end

"""
    beam_summary(names, groups = ()) -> (; text, detail)

Summarize the beams `names` for a table cell. `groups` lists the beam table as
`name => group` pairs in table order.

- `text` lists up to six beams by name. A longer list becomes a count with its group, such
  as `"all 16 beams of inner23"` or `"8 of 16 beams of inner23"`, or with the number of
  groups, such as `"92 beams in 4 groups"`. A list with every beam of the table becomes
  `"all 192 beams"`.
- `detail` gives the count per group, such as `"inner23: all 16; inner30: 4 of 16"`. It is
  empty when a name is not in `groups`.
"""
function beam_summary(names, groups = ())
    group = Dict{String,Symbol}(String(first(p)) => Symbol(last(p)) for p in groups)
    order = Dict{String,Int}(String(first(p)) => i for (i, p) in enumerate(groups))
    # The groups are listed in table order, and the names of a short list in natural order,
    # so that B9 comes before B10.
    natural(x) = [isdigit(first(m.match)) ? (0, something(tryparse(Int, m.match), 0), "") : (1, 0, String(m.match))
                  for m in eachmatch(r"\d+|\D+", x)]
    names = sort!(unique(String.(names)); by = natural)
    n = length(names)
    n == 0 && return (; text = "", detail = "")
    all(x -> haskey(group, x), names) ||
        return (; text = n <= 6 ? join(names, ", ") : counted(n, "beam"), detail = "")
    size = Dict{Symbol,Int}()
    for g in values(group)
        size[g] = get(size, g, 0) + 1
    end
    gs = sort!(unique(group[x] for x in names); by = g -> minimum(order[x] for x in names if group[x] === g))
    share(g) = (k = count(x -> group[x] === g, names); k == size[g] ? "all $k" : "$k of $(size[g])")
    detail = join((string(g, ": ", share(g)) for g in gs), "; ")
    text = n <= 6 ? join(names, ", ") :
           n == length(group) ? string("all ", n, " beams") :
           length(gs) > 1 ? string(n, " beams in ", length(gs), " groups") :
           n == size[gs[1]] ? string("all ", n, " beams in ", gs[1]) :
           string(n, " of ", size[gs[1]], " beams in ", gs[1])
    return (; text, detail)
end

"""
    review_brief(rv::ReviewState) -> String

Return the outcome of the check in a line: the beams checked, the components with pairs
that fail or need review, and the worst-case clearance. A pair is one beam and one
component, and one row of the report. The line counts the components
([`clearance_findings`](@ref)) and gives the pairs in parentheses.
"""
function review_brief(rv::ReviewState)
    r = rv.report[]
    r === nothing && return "not run"
    isempty(r.rows) && return "no rows"
    fs = clearance_findings(rv)
    function tally(status)
        g = [f for f in fs if f.status === status]
        isempty(g) && return string("0 ", status)
        return string(length(g), " ", status, " (", counted(sum(f -> length(f.members), g), "pair"), ")")
    end
    worst = minimum(x -> x.clearance, r.rows)
    nb = length(unique(x.beam for x in r.rows))
    return @sprintf("%s checked%s; components: %s, %s; worst clearance %.3f mm",
                    counted(nb, "beam"), r.canceled ? " (canceled, partial)" : "", tally(:fail), tally(:review), worst)
end

"""
    export_clearance(rv::ReviewState, path) -> path

Write the report with `write_clearance_csv`.
"""
function export_clearance(rv::ReviewState, path::AbstractString)
    rv.report[] === nothing && throw(ArgumentError("run the clearance check first"))
    write_clearance_csv(path, rv.report[])
    rv.status[] = "Wrote $(basename(path))"
    return path
end

"""
    review_stale(rv::ReviewState, target, beams) -> Bool

Whether anything the last check depends on changed since: the target, the enabled
beams, or any `clearance_kwargs` setting, such as the beam targets, hardware, contour,
wings, error stack, or sampling.
"""
function review_stale(rv::ReviewState, t::Target, beams::AbstractVector)
    inp = rv.inputs[]
    inp === nothing && return false
    return inp[1] !== t || inp[2] != beams || inp[3] != clearance_kwargs(rv)
end
