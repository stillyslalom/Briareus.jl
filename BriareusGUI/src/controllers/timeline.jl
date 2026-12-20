# Time dependence in the window. The functions in this file set the beam pulses, from a
# pulse table or from a pulse shape scaled to the table powers, and compute the drive
# history that these pulses give on the drive scenario. The history contains the capsule
# Tᵣ and its Legendre modes, or the Tᵣ and nonuniformity of a flat observed face. It also
# contains the synthetic diagnostics checked in the diagnostic-definition list and the
# energy split (`drive_history` and `energy_budget`). The file also covers the power
# histories from the latest retune and the time cursor, which colors the 3D view by a
# history step. The element fields at each step are stored with the history, so moving
# the cursor recomputes nothing.

# ---------------------------------------------------------------- pulses

"""
The units for the power in a pulse table's cone or quad column.

- `:quad` (default): the power of each quad, shared equally among the table's beams in
  that quad, so the pulses fire the same whether a quad is listed as one beam or as its
  four beams.
- `:beam`: every beam in the column fires the column power, as `with_pulses` treats a
  table.

A column for a beam name is that beam's power in either unit, and so is any column for
beams without quad names.
"""
const PULSE_UNITS = (:quad, :beam)

"""
    load_pulses!(sess::DesignSession, path; unit = :quad) -> sess

Fire the beams with the pulses from a pulse table (`read_pulse_table`). The table gives
power in TW against `time_ns`, with one column per cone group, quad, or beam in the beam
table, and disabled beams stay off. A cone or quad column gives the power per `unit`
([`PULSE_UNITS`](@ref)), which is per quad by default and changed by
[`set_pulse_unit!`](@ref). The time panel plots the pulses, and
[`start_history!`](@ref) computes the resulting drive.
"""
function load_pulses!(sess::DesignSession, path::AbstractString; unit::Symbol = :quad)
    table = read_pulse_table(path)
    _set_pulses!(sess, _table_pulses(table, _pulse_key(sess.beams.beams[], table), basename(path); unit))
    return sess
end

"""
    set_pulse_unit!(sess::DesignSession, unit::Symbol) -> sess

Read the loaded pulse table's cone or quad columns as powers per `unit`
([`PULSE_UNITS`](@ref)). Nothing changes for a table keyed by beam or a pulse shape.
"""
function set_pulse_unit!(sess::DesignSession, unit::Symbol)
    unit in PULSE_UNITS || throw(ArgumentError("a pulse table's unit is one of $PULSE_UNITS"))
    src = sess.time.pulses[]
    (src === nothing || src.kind !== :table || src.by === :beam || src.unit === unit) && return sess
    _set_pulses!(sess, _table_pulses(src.table, src.by, src.label; unit))
    return sess
end

# Return the unit for the cone and quad columns of a session's pulse tables. It is the
# loaded table's unit if there is one, or per quad otherwise.
_pulse_unit(sess::DesignSession) =
    (src = sess.time.pulses[]; src !== nothing && src.kind === :table && src.by !== :beam ? src.unit : :quad)

# The pulses of a pulse table (`Dict{Symbol,PulseShape}`, keyed by `by`), named `label`,
# with its cone or quad columns as powers per `unit`; a table keyed by beam is per beam.
function _table_pulses(table::AbstractDict, by::Symbol, label::AbstractString; unit::Symbol = :quad)
    unit in PULSE_UNITS || throw(ArgumentError("a pulse table's unit is one of $PULSE_UNITS"))
    nodes = sort(unique(reduce(vcat, [p.t for p in values(table)])))
    return (; kind = :table, table, by, shape = nothing, nodes, times = nodes, step = 0.0, label = String(label),
            unit = by === :beam ? :beam : unit)
end

# Each beam's share of its pulse-table column's power: 1 for a column per beam name or a
# table read per beam; else its share of its quad (`_quad_shares`: 1 for a quad held as
# one beam or a beam without a quad name, 1/4 for one of a quad's four).
_pulse_shares(beams, by::Symbol, unit::Symbol) =
    by === :beam || unit === :beam ? ones(length(beams)) : _quad_shares(beams)

# `beams` at time τ of the pulse table `table` keyed by `by`, each firing its `shares` of
# its column (`_pulse_shares`); with all shares one, the result is identical to
# `with_pulses`.
function _table_beams(beams, table, τ; by, shares)
    bs = with_pulses(beams, table, τ; by)
    all(==(1.0), shares) && return bs
    return [remake(b; power = b.power * s) for (b, s) in zip(bs, shares)]
end

"""
Published pulse shapes a session can fire ([`use_pulse_shape!`](@ref)), each the total
delivered laser power of a NIF shot against time, read from a figure
([`PULSE_SHAPE_LABELS`](@ref) names the paper): `:n221204` (Pak et al., PRE 109, 025203
(2024) Fig. 1, `n221204_pulse`), `:n191118` and `:n210601` (Zylstra et al., PRE 106,
025202 (2022) Fig. 2, `zylstra2022_fig2`). Only the total is published: every beam
follows the shape, scaled to its power at the peak.
"""
const PULSE_SHAPES = (:n221204, :n191118, :n210601)

"Menu labels of [`PULSE_SHAPES`](@ref): the shot and the paper its pulse is read from."
const PULSE_SHAPE_LABELS = Dict(:n221204 => "N221204 (Pak et al. 2024)",
                                :n191118 => "N191118 (Zylstra et al. 2022)",
                                :n210601 => "N210601 (Zylstra et al. 2022)")

# The published total power of pulse shape `key` against time: `(t, power)`.
function _published_pulse(key::Symbol)
    key === :n221204 && return (p = Briareus.Benchmarks.n221204_pulse(); (p.t, p.power))
    key in (:n191118, :n210601) && return (z = Briareus.Benchmarks.zylstra2022_fig2(); (z.t, getproperty(z, Symbol(:power_, key))))
    throw(ArgumentError("a pulse shape is one of $PULSE_SHAPES"))
end

# Published pulse shape `key`, normalized to its peak, solved every `step` ns.
function _shape_pulses(step::Real, key::Symbol = :n221204)
    step > 0 || throw(ArgumentError("the step must be positive"))
    t, power = _published_pulse(key)
    shape = PulseShape(t, power ./ maximum(power))
    times = collect(range(first(t), last(t); step))
    shot = uppercase(String(key))
    return (; kind = :shape, table = nothing, by = :beam, shape, nodes = collect(t), times,
            step = Float64(step), label = "$shot pulse shape, scaled to each beam's power", key)
end

# The pulses `src` as plain data for a session: a table's data itself (its keys' times and
# powers, so the session opens without the CSV file), or the shape's name and step;
# `nothing` for none.
function _pulse_state(src)
    src === nothing && return nothing
    src.kind === :shape &&
        return Dict{String,Any}("kind" => "shape", "step" => src.step, "shape" => String(src.key))
    return Dict{String,Any}("kind" => "table", "label" => src.label, "by" => String(src.by),
                            "unit" => String(src.unit),
                            "table" => Dict{String,Any}(String(k) => Dict{String,Any}("t" => copy(p.t), "power" => copy(p.p))
                                                        for (k, p) in src.table))
end

_state_pulses(d) =
    d["kind"] == "shape" ? _shape_pulses(Float64(d["step"]), Symbol(d["shape"])) :
    _table_pulses(Dict{Symbol,PulseShape}(Symbol(k) => PulseShape(Float64.(v["t"]), Float64.(v["power"]))
                                          for (k, v) in d["table"]),
                  Symbol(d["by"]), d["label"]; unit = Symbol(d["unit"]))

"""
    use_pulse_shape!(sess::DesignSession, shape = :n221204; step = 0.2) -> sess

Fire the beams with a published pulse shape (one of [`PULSE_SHAPES`](@ref); N221204's
delivered pulse by default) scaled so that each beam reaches its power at the peak:
a NIF pulse for a first look when no pulse table is at hand (the published curves are
the total of the 192 beams; every beam follows the shape here). The history is solved
every `step` ns.
"""
use_pulse_shape!(sess::DesignSession, shape::Symbol = :n221204; step::Real = 0.2) =
    _set_pulses!(sess, _shape_pulses(step, shape))

function _set_pulses!(sess::DesignSession, src)
    tm = sess.time
    tm.pulses[] = src
    tm.history[] === nothing && _assign!(tm.chart, :pulses)
    tm.status[] = "Pulses: " * src.label
    return sess
end

# The table's beams at time τ of the pulses `src` (disabled beams off).
function _pulse_beams(src, beams, enabled, τ)
    bs = src.kind === :table ? _table_beams(beams, src.table, τ; by = src.by,
                                            shares = _pulse_shares(beams, src.by, src.unit)) :
         [remake(b; power = b.power * src.shape(τ)) for b in beams]
    return [on ? b : remake(b; power = 0.0) for (b, on) in zip(bs, enabled)]
end

# ---------------------------------------------------------------- the history job

struct _HistoryCanceled <: Exception end

# Return the inputs that a history depends on: the scenario, beams (pointing and table
# power), enabled flags, pulses, walls, and unconverted light (fractions and prepulse).
_history_key(sess::DesignSession) = (sess.drive.scenario[], sess.beams.beams[], sess.beams.enabled[],
                                     sess.time.pulses[], wall_names(sess.target), _history_unconverted(sess),
                                     _history_prepulse(sess), sess.time.models[])

# Return the unconverted light for a drive history of the table's beams `idx`, in the form
# of the `unconverted` keyword of `drive_history` and `retune_drive`. The result is
# `(; omega1, omega2)`, where each color gives the drive's fraction of the 3ω power
# (`unconverted_ratios`). A color's value is one number when it is the same on every beam
# in `idx`, or otherwise a vector with one entry per table beam, which is zero on beams
# whose light does not participate. The result is `nothing` when no unconverted light from
# the beams `idx` participates, and the history is then identical to the 3ω history.
function _history_unconverted(sess::DesignSession, idx = findall(sess.beams.enabled[]))
    u = unconverted_ratios(sess)
    u === nothing && return nothing
    f = map((u.omega1, u.omega2)) do o
        v = unique(o[idx])
        length(v) > 1 ? copy(o) : isempty(v) ? 0.0 : v[1]
    end
    all(x -> x isa Real && iszero(x), f) && return nothing
    return (; omega1 = f[1], omega2 = f[2])
end

# The derived prepulse scale is from the research notes, "Unconverted light over time".
"""
    set_prepulse!(tm::TimeState, omega1, omega2; start = current, stop = current) -> tm

Set the prepulse of unconverted light. The prepulse is a 1ω power and a 2ω power per beam
(TW, ≥ 0, where 0 turns off that color's prepulse), flat from `start` to `stop` (ns) and
off outside. It applies to the enabled beams whose light of that color participates
([`set_participation!`](@ref)). This light is not proportional to the 3ω pulse (the
`prepulse` keyword of `drive_history`, `retune_drive`, and `unconverted_history`), so it
adds to the drive's 1ω and 2ω ratios ([`set_unconverted_ratio!`](@ref)). A beam's power
in a color is `ratio · P₃ω(t) + prepulse(t)`.

The drive histories, retune, and irradiance checks ([`start_irradiance!`](@ref)) include
the prepulse, but the drive at the table powers, which has no time dependence, does not.
A drive history ([`start_history!`](@ref)) also steps through the prepulse window, so its
Tr includes the x-rays converted from the prepulse, and the wall memory carries the heat
they deposit into the main pulse. There is no default level. The NIF User Guide (§4.4)
places the 1ω prepulse above 10⁸ W/cm² 3–5 ns before the nominal pulse start and gives
no power. As a *derived* scale, 4.8e-4 TW of 1ω on a beamlet gives 10⁸ W/cm² over its
22 mm footprint. A change makes the drive history and the checks out of date.
"""
function set_prepulse!(tm::TimeState, omega1::Real, omega2::Real; start::Real = tm.prepulse[][3],
                       stop::Real = tm.prepulse[][4])
    all(isfinite, (omega1, omega2, start, stop)) && omega1 >= 0 && omega2 >= 0 ||
        throw(ArgumentError("the prepulse powers must be finite and ≥ 0"))
    start < stop || throw(ArgumentError("the prepulse must start before it stops"))
    _assign!(tm.prepulse, (Float64(omega1), Float64(omega2), Float64(start), Float64(stop)))
    return tm
end

# The prepulse of the table's beams `idx` (`set_prepulse!`): per color, each table
# beam's power (TW; zero where the beam is not in `idx` or its light of that color does
# not take part) and the window (ns), `(; omega1, omega2, window)`; `nothing` when no
# beam of `idx` carries one.
function _history_prepulse(sess::DesignSession, idx = findall(sess.beams.enabled[]))
    p1, p2, a, b = sess.time.prepulse[]
    u = sess.beams.unconverted[]
    on = falses(length(u))
    on[collect(Int, idx)] .= true
    v1 = [on[i] && u[i][1] ? p1 : 0.0 for i in eachindex(u)]
    v2 = [on[i] && u[i][2] ? p2 : 0.0 for i in eachindex(u)]
    any(>(0), v1) || any(>(0), v2) || return nothing
    return (; omega1 = v1, omega2 = v2, window = (a, b))
end

# `drive_history`'s `prepulse` for the prepulse `pp` (`_history_prepulse`) of `beams`
# (in the order of `pp`'s vectors), keyed by `by`: per color with power, each key's flat
# pulse, one `PulseShape` per power, so that the beams on equal powers share a
# deposition. The beams of one key must carry the same power.
function _prepulse_schedules(pp, beams, by)
    key = Briareus.GUIAPI.beam_key(by)
    a, b = pp.window
    out = Dict{Symbol,Any}()
    for c in (:omega1, :omega2)
        v = pp[c]
        any(>(0), v) || continue
        shapes = Dict{Float64,PulseShape}()
        d = Dict{Any,PulseShape}()
        for (i, bm) in enumerate(beams)
            k = key(bm)
            s = get!(() -> PulseShape([a, b], [v[i], v[i]]), shapes, v[i])
            haskey(d, k) && d[k] !== s &&
                throw(ArgumentError("beams in $k have different prepulses because unconverted light " *
                                    "participates on only some of them; retune by beam"))
            d[k] = s
        end
        out[c] = d
    end
    return out
end

# `drive_history`'s keywords for the unconverted light: the fractions `u`
# (`_history_unconverted`, zero for both colors when only a prepulse is set) and the
# prepulse `pp` (`_history_prepulse`) of `beams`, keyed by `by`. Without either there are
# no keywords, so that the history is identical to the 3ω one.
_light_kw(::Nothing, ::Nothing, beams; by = :beam) = (;)
function _light_kw(u, pp, beams; by = :beam)
    kw = (; unconverted = something(u, (omega1 = 0.0, omega2 = 0.0)), colors = nif_unconverted())
    pp === nothing && return kw
    return (; kw..., prepulse = _prepulse_schedules(pp, beams, by), by)
end

# The spacing (ns) of a drive history's steps over the prepulse window. The prepulse is
# flat, so its Tr moves only with the wall's loss; on a coarse hohlraum with a 5 ns 1ω
# prepulse and the Lindl wall, 0.5 ns steps give the Tr at the window's end and early in
# the main pulse within 2.4e-4 of 0.125 ns steps (*engineering*; research notes,
# "The prepulse in the drive history").
const PREPULSE_STEP = 0.5

# The times of a drive history of the table's beams on the pulses `src` with the prepulse
# `pp` (`_history_prepulse`, `nothing` for none): the pulses' times, plus the prepulse
# window every `PREPULSE_STEP` (its ends included) and one step after it, kept from the
# first time anything fires to the last. Times between where nothing fires stay as
# zero-power steps: the wall cools through them and re-emits what it stored
# (`drive_history`'s wall memory), between a prepulse and the main pulse or within a
# pulse table.
function _history_times(src, pp, beams, enabled)
    fires(τ) = sum(b -> b.power, _pulse_beams(src, beams, enabled, τ)) > 0
    ts = Float64.(src.times)
    window = pp === nothing ? nothing : pp.window
    if window !== nothing
        a, b = window
        n = max(1, ceil(Int, (b - a) / PREPULSE_STEP - 1e-9))
        ts = sort!([ts; range(a, b; length = n + 1); b + PREPULSE_STEP])
        # Keep one step where the pulse grid and window grid have times closer than 1 ps.
        ts = ts[[i == 1 || ts[i] - ts[i-1] > 1e-3 for i in eachindex(ts)]]
    end
    on = [fires(τ) || (window !== nothing && window[1] <= τ <= window[2]) for τ in ts]
    any(on) || return Float64[]
    return ts[findfirst(on):findlast(on)]
end

"""
    history_stale(sess::DesignSession) -> Bool

Whether the drive history was computed for another scenario, other beams or on/off
states, pulses, reduced-order model settings, walls ([`wall_names`](@ref)), or unconverted light
(the drive's ratios, [`set_unconverted_ratio!`](@ref), the prepulse,
[`set_prepulse!`](@ref), and the beams' 1ω and 2ω participation) (`false` without a
history).
"""
function history_stale(sess::DesignSession)
    h = sess.time.history[]
    h === nothing && return false
    k = _history_key(sess)
    return drive_stale(sess) || h.key[1] !== k[1] || !isequal(h.key[2:end], k[2:end])
end

"""
    start_history!(sess::DesignSession) -> sess

Compute the drive history of the table's beams on the pulses ([`load_pulses!`](@ref),
[`use_pulse_shape!`](@ref)) with the drive's deposition operator and radiation model
(`drive_history`, quasi-static: one radiosity solve per time of the pulses, plus the
prepulse window every 0.5 ns and one step after it, from the first time any light fires
to the last; a time in between where nothing fires is a zero-power step, through which
the wall cools and re-emits stored energy), recording each step's element fields for
the time cursor, each ticked diagnostic
([`set_diagnostic!`](@ref); `dante` for the soft x-ray power kind), and the energy split
(`energy_budget`). The unconverted 1ω and 2ω light takes part as in the drive
([`set_unconverted_ratio!`](@ref), `drive_history`'s `unconverted`), with the prepulse
([`set_prepulse!`](@ref), `drive_history`'s `prepulse`), on the beams whose 1ω or 2ω
light takes part ([`participates`](@ref)).
The optional models in `sess.time.models[]` apply CBET and then wall bubble absorption
before deposition. The rocket model integrates the resulting capsule temperature
history after the solve, with no change to the drive geometry.
It runs on a worker when `spawn[]` is set, with progress per step and
[`cancel_history!`](@ref). A drive that is missing or stale is computed first, as a
coloring by a drive field computes it.
"""
function start_history!(sess::DesignSession)
    tm, dr = sess.time, sess.drive
    tm.running[] && return sess
    src = tm.pulses[]
    src === nothing && (tm.status[] = "Load a pulse table first (or use N221204's pulse shape)"; return sess)
    if !_drive_current(sess)
        tm.queued[] = true
        tm.status[] = "Computing the drive first…"
        dr.building[] || build_scenario!(sess)
        return sess
    end
    tm.queued[] = false
    s = dr.scenario[]
    s.model === nothing && (tm.status[] = "No drive history: drive is laser only" * _radiation_note(s.target; prefix = false);
                            return sess)
    beams, enabled = sess.beams.beams[], sess.beams.enabled[]
    pp = _history_prepulse(sess)
    times = _history_times(src, pp, beams, enabled)
    isempty(times) && (tm.status[] = "The pulses fire no enabled beam"; return sess)
    light = _light_kw(_history_unconverted(sess), pp, beams)
    models = try
        _history_models(sess, beams, enabled, times, src)
    catch err
        err isa ArgumentError || rethrow()
        tm.status[] = _errmsg(err)
        return sess
    end
    key = _history_key(sess)
    g = (tm.generation[] += 1)
    tm.cancel[] = false
    n = length(times)
    tm.running[] = true
    tm.progress[] = (0, n)
    tm.started[] = time()
    tm.status[] = "Computing the drive history: " * counted(n, "step") * "…"
    diags = _recorded_definitions(sess)
    w = _view_part_warning(sess)
    isempty(w) || (sess.status[] = w)
    deliver = sess.deliver[]
    progress(k) = deliver(() -> g == tm.generation[] && _assign!(tm.progress, (k, n)))
    cancel = tm.cancel
    runner = _runner(sess.spawn, sess.deliver)
    wall = Tuple(wall_names(sess.target))
    cavities = cavity_walls(sess.target)
    cad = _cad_walls(sess.target)
    runner(() -> _history_job(s, beams, enabled, src, times; diags, progress, cancel, key, wall, light,
                              cavities, cad, models),
           function (out)
        g == tm.generation[] || return
        tm.running[] = false
        if out.err isa _HistoryCanceled
            tm.status[] = "Drive history canceled"
        elseif out.err !== nothing
            tm.status[] = "Drive history failed: " * _errmsg(out.err)
        else
            h = out.value
            tm.history[] = h
            active = findfirst(!isnothing, values(h.models))
            _assign!(tm.chart, active === nothing ? :drive : keys(h.models)[active])
            k = argmax(h.Tr)
            if active !== nothing && !history_stale(sess) && isnan(tm.cursor[])
                set_time_step!(sess, k)
            end
            tm.status[] = @sprintf("%s in %s, peak %s %.1f eV at %.2f ns", counted(length(h.time), "step"),
                                   _seconds(h.seconds), _tr_label(h), h.Tr[k], h.time[k])
        end
    end)
    return sess
end

"""
    cancel_history!(sess::DesignSession) -> sess

Stop the drive history in progress at its next step (nothing is kept).
"""
cancel_history!(sess::DesignSession) = (sess.time.running[] && (sess.time.cancel[] = true); sess)

# Return the name of the headline Tr in history `h` for the status line. It is "Tr" for
# the observed surface, or "wall Tr" or "mean Tr" otherwise (`DriveHistory`'s `label`).
_tr_label(h::DriveHistory) = h.label in ("Capsule Tr", "Face Tr") ? "Tr" : lowercase(h.label[1:1]) * h.label[2:end]

# Compute the drive history of `beams` on the pulses `src` at `times` on scenario `s`, on
# a worker. `wall` lists the components with the wall role (`wall_names`). The ones in the
# scenario's target give the history's wall temperature, and the observed surface gives it
# otherwise. `light` contains the unconverted-light keywords of `drive_history`
# (`_light_kw`), and is empty for none. `cavities` lists the hohlraum part walls
# (`cavity_walls`), and `cad` the CAD wall parts (`_cad_walls`), for the per-step wall
# temperature of each cavity (`_drive_cavities`). When the CAD wall parts bound cavities,
# the history's wall temperature is that of the walls of every cavity, which leaves out the
# outer faces of the CAD solids.
function _history_job(s::Scenario, beams, enabled, src, times; diags = NamedTuple[],
                        progress = k -> nothing, cancel = Threads.Atomic{Bool}(false), key = nothing,
                        wall = (), light = (;), cavities = (), cad = (), models = nothing)
    t0 = time()
    t = s.target
    names = component_names(t)
    observe = _observed_parts(s)
    walls = Tuple(n for n in wall if n in names)
    wall = isempty(walls) ? observe : walls
    cavs = _drive_cavities(s, cavities, cad)
    cadcav = length(cavs) > count(c -> first(c) in first.(cavities), cavs)
    cadcav && (wall = sort!(unique!(reduce(vcat, last.(cavs)))))
    views = _diagnostic_views(diags, t)
    A = t.elem_area
    aperture = [t.components[t.elem_comp[e]].kind === :aperture for e in 1:nelements(t)]
    steps = Ref(0)
    flat = _observed_flat(s)
    # The open fraction of each step is kept only for an imager that views a target with
    # closing entrance-hole lips (`_closing_lips`), where the images weight the lines of
    # sight through a lip by it.
    lips = _closing_lips(t) && any(v -> v.view isa XrayImager, views)
    record = function (sol)
        cancel[] && throw(_HistoryCanceled())
        laser = Float32.(to_Wcm2.(sol.laser ./ A))
        laser[aperture] .= NaN32
        diag = [_record_diagnostic!(v, sol) for v in views]
        progress(steps[] += 1)
        # The record is per component, since the history sums the pieces of a part and
        # the holes of a hohlraum into its walls.
        escaped = energy_balance(sol; by = :component).escaped
        rec = (; laser, radiosity = Float32.(to_Wcm2.(sol.B)), incident = Float32.(to_Wcm2.(sol.H)), diag,
               escaped, open = lips ? Float32.(sol.transmission) : nothing)
        # For a flat observed face, the record holds its statistics over the face, as the
        # drive does (`_face_stats`).
        return flat ? merge(rec, (; face = _face_stats(s, sol))) : rec
    end
    # an observed piece of a part (a hohlraum's cap): the energy budget keeps it apart from
    # the part's other pieces (`per_component`); a whole part keeps the budget by part
    per_component = any(o -> !any(c -> c.part === o, t.components), observe)
    lpi = models === nothing ? nothing : models.lpi
    h = drive_history(s.model, s.deposition, τ -> _pulse_beams(src, beams, enabled, τ), times;
                      observe, wall, lmax = 4, record, cavities = cavs, per_component, lpi, light...)
    samples = models === nothing ? (; cbet = nothing, bubble = nothing, rocket = nothing) :
              _model_samples(models, h, beams)
    fields = Dict{Symbol,Matrix{Float32}}(f => reduce(hcat, [r[f] for r in h.record]) for f in DRIVE_FIELDS)
    ranges = Dict{Symbol,Tuple{Float64,Float64}}()
    for (f, M) in fields
        fin = filter(isfinite, M)
        lo, hi = isempty(fin) ? (0.0, 1.0) : Float64.(extrema(fin))
        f === :laser && (lo = 0.0)
        ranges[f] = (lo, hi > lo ? hi : lo + 1)
    end
    recorded = NamedTuple[_recorded(v, j, h, t) for (j, v) in enumerate(views)]
    if flat
        # the face's Tr from its area-mean incident flux, as the drive's `mean_flux` (the
        # core history's `Tr` is from the Legendre moment P0, meaningless on a plane)
        rs = [r.face for r in h.record]
        face = (; mean = [f.mean for f in rs], peak = [f.peak for f in rs], low = [f.low for f in rs],
                rms = [f.rms for f in rs])
        Tr = [radiation_temperature(m / to_Wcm2(1.0)) for m in face.mean]
        legendre = Matrix{Float64}(undef, 0, length(h.time))
        label = "Face Tr"
    elseif isempty(observe)
        # Without an observed surface, as in shock tubes, opacity-sample halfraums, and
        # CAD targets whose capsule has no role, the headline is the wall Tr
        # (the core history's `wall_Tr`). Without walls, it is the Tr of the area-mean
        # incident flux on every surface.
        face = nothing
        legendre = Matrix{Float64}(undef, 0, length(h.time))
        if isempty(walls) && !cadcav
            surf = findall(!, aperture)
            As = A[surf]
            Tr = [radiation_temperature(sum(Float64.(r.incident[surf]) .* As) / sum(As) / to_Wcm2(1.0))
                  for r in h.record]
            label = "Mean Tr"
        else
            Tr, label = h.wall_Tr, "Wall Tr"
        end
    else
        face, Tr = nothing, h.Tr
        legendre = h.moments[2:5, :] ./ h.moments[1:1, :]
        label = "Capsule Tr"
    end
    cavity_rows = NamedTuple[(; name = first(c), Tr = h.cavity_Tr[first(c)]) for c in cavs]
    return DriveHistory(h.time, Tr, legendre, face, recorded, _energy_series(h, t, observe),
                        fields, ranges, h, key, time() - t0, cavity_rows, label, samples)
end

# Return the laser energy distribution (kJ) at each history time, from `energy_budget` up
# to that time. The series are as follows.
# - delivered laser energy
# - heat in the walls, meaning every surface except the capsule (unconverted laser and
#   absorbed x-rays)
# - heat in the capsule, meaning the observed parts or pieces `observed`, which are budget
#   keys (an observed piece's history is per component)
# - x-rays escaping through the entrance holes
# - x-rays escaping through windows (other apertures and thin foils)
# - delivered unconverted 1ω and 2ω light, which is part of the laser energy
function _energy_series(h, t::Target, observed)
    holes = Set(c.name for c in t.components if c.kind === :aperture && !(c.surface isa CylinderSurface))
    capsule = Set{Symbol}(observed)
    eb = [energy_budget(h; to = τ) for τ in h.time]
    sumof(d, keep) = sum((v for (k, v) in d if keep(k)); init = 0.0)
    # the escape through each aperture up to each time, from the steps' records (the
    # budget's are by part), integrated as `energy_budget` integrates
    tt = h.time
    function upto(p)
        out, acc = zeros(length(p)), 0.0
        for k in 2:length(p)
            acc += (tt[k] - tt[k-1]) * (p[k-1] + p[k]) / 2
            out[k] = acc
        end
        return out
    end
    esc = isempty(h.record) ? Dict{Symbol,Vector{Float64}}() :
          Dict(n => upto([r.escaped[n] for r in h.record]) for n in keys(first(h.record).escaped))
    out(keep) = [sum((v[k] for (n, v) in esc if keep(n)); init = 0.0) for k in eachindex(tt)]
    series = NamedTuple[
        (; name = :laser, values = [e.setup for e in eb]),
        (; name = :wall, values = [sumof(e.heating, k -> !(k in capsule)) for e in eb]),
        (; name = :capsule, values = [sumof(e.heating, in(capsule)) for e in eb]),
        (; name = :holes, values = out(in(holes))),
        (; name = :windows, values = out(n -> !(n in holes)) .+ [sumof(e.transmitted, _ -> true) for e in eb])]
    # delivered unconverted light per color, which is part of the laser energy
    uc = h.unconverted
    uc === nothing || append!(series, [(; name = c, values = upto(uc.delivered[c])) for c in (:omega1, :omega2)])
    # A hohlraum without windows, or a target without an observed surface, does not have
    # such a series.
    return filter(s -> s.name === :laser || any(>(1e-9), s.values), series)
end

const ENERGY_LABELS = Dict(:laser => "Laser delivered", :wall => "Walls (heat)", :capsule => "Observed surface (heat)",
                           :holes => "Out of the entrance holes", :windows => "Out of windows",
                           :omega1 => "1ω delivered", :omega2 => "2ω delivered")

# ---------------------------------------------------------------- irradiance checks

"""
    set_irradiance_threshold!(tm::TimeState, threshold) -> tm

The irradiance (W/cm², > 0) the checks of [`start_irradiance!`](@ref) compare with
([`DEFAULT_THRESHOLD`](@ref) in a new session). The checks follow from the histories
kept: nothing is computed again.
"""
function set_irradiance_threshold!(tm::TimeState, x::Real)
    isfinite(x) && x > 0 || throw(ArgumentError("the threshold must be positive"))
    _assign!(tm.threshold, Float64(x))
    r = tm.irradiance[]
    r === nothing || r.threshold == x || (tm.irradiance[] = _with_checks(r, Float64(x)))
    return tm
end

# Return the inputs that the irradiance checks depend on: the scenario, beams, enabled
# flags, pulses, unconverted light (fractions and prepulse), and active foil.
_irradiance_key(sess::DesignSession) = (sess.drive.scenario[], sess.beams.beams[], sess.beams.enabled[],
                                        sess.time.pulses[], _history_unconverted(sess), _history_prepulse(sess),
                                        active_foil(sess.target))

"""
    irradiance_stale(sess::DesignSession) -> Bool

Whether the irradiance checks were computed for another drive, other beams or on/off
states, other pulses, other unconverted light (ratios, prepulse, participation) or
another active foil (`false` without them).
"""
function irradiance_stale(sess::DesignSession)
    r = sess.time.irradiance[]
    r === nothing && return false
    k = _irradiance_key(sess)
    return drive_stale(sess) || r.key[1] !== k[1] || !isequal(r.key[2:end], k[2:end])
end

"""
    start_irradiance!(sess::DesignSession) -> sess

Compute the irradiance histories of the unconverted 1ω and 2ω light on the drive target
over the pulses, and check them against the threshold
([`set_irradiance_threshold!`](@ref)). `unconverted_history` applies the drive's ratios
to the beams whose light participates ([`set_unconverted_ratio!`](@ref) and
[`participates`](@ref)), adds the prepulse ([`set_prepulse!`](@ref)), and uses one
`unconverted_deposition` per set of beams on a common schedule. The checks are the
following.

- `specular_check` per surface part.
- `threshold_crossing` for the first crossing on any part.
- `preplasma_check`, on a target with a foil, on the active foil against the 3ω arrival
  there, which is the first crossing of its `irradiance_history` on the drive's
  deposition operator.

The histories are sampled at the pulse times and knots, at the prepulse edges, and just
outside the ends of each pulse and the prepulse. At those ends the power jumps from
zero, and the extra samples keep a crossing there from spreading over the preceding
step. The histories are linear between samples, as the pulses are. The result is stored
in `sess.time.irradiance` (see [`irradiance_checks`](@ref)), from a worker when `spawn[]`
is set, and a missing or stale drive is computed first.
"""
function start_irradiance!(sess::DesignSession)
    tm, dr = sess.time, sess.drive
    tm.checking[] && return sess
    src = tm.pulses[]
    src === nothing && (tm.status[] = "Load a pulse table or published pulse shape first"; return sess)
    ratio, pp = _history_unconverted(sess), _history_prepulse(sess)
    ratio === nothing && pp === nothing &&
        (tm.status[] = "No unconverted light is enabled; set a 1ω or 2ω ratio or prepulse in Drive properties " *
                       "and enable 1ω or 2ω on at least one beam"; return sess)
    if !_drive_current(sess)
        tm.check_queued[] = true
        tm.status[] = "Computing the drive first…"
        dr.building[] || build_scenario!(sess)
        return sess
    end
    tm.check_queued[] = false
    s = dr.scenario[]
    beams, enabled = sess.beams.beams[], sess.beams.enabled[]
    foil = active_foil(sess.target)
    key = _irradiance_key(sess)
    threshold = tm.threshold[]
    g = (tm.check_generation[] += 1)
    tm.checking[] = true
    tm.status[] = "Computing the irradiance histories…"
    t0 = time()
    runner = _runner(sess.spawn, sess.deliver)
    runner(() -> _irradiance_job(s, beams, enabled, src, ratio, pp, foil; key, threshold), function (out)
        g == tm.check_generation[] || return
        tm.checking[] = false
        if out.err !== nothing
            tm.status[] = "Irradiance checks failed: " * _errmsg(out.err)
            return
        end
        r = out.value
        tm.threshold[] == r.threshold || (r = _with_checks(r, tm.threshold[]))
        tm.irradiance[] = r
        _assign!(tm.chart, :irradiance)
        tm.status[] = @sprintf("Irradiance histories at %d times in %s", length(r.history.time),
                               _seconds(time() - t0))
    end)
    return sess
end

# Each table beam's 3ω power history (TW per beam), keyed by its name (`by = :beam`):
# the pulse table's function of its key (shared by the beams of that key; scaled to the
# beam's share of a column per quad, `_pulse_shares`), or the shape scaled to the beam's
# table power (one per power), and one zero pulse for the disabled beams; beams on the
# same function share a deposition.
function _beam_pulses(src, beams, enabled)
    allunique(b.name for b in beams) || throw(ArgumentError("the irradiance checks need unique beam names"))
    off = PulseShape([0.0], [0.0])
    scaled = Dict{Float64,PulseShape}()
    shared = Dict{Any,PulseShape}()
    key = src.kind === :table ? Briareus.GUIAPI.beam_key(src.by) : nothing
    shares = src.kind === :table ? _pulse_shares(beams, src.by, src.unit) : nothing
    out = Dict{Symbol,Any}()
    for (i, (b, on)) in enumerate(zip(beams, enabled))
        out[Symbol(b.name)] =
            if !on
                off
            elseif src.kind === :table
                p = Briareus.GUIAPI.beam_pulse(src.table, key, b)
                shares[i] == 1 ? p : get!(() -> PulseShape(p.t, shares[i] .* p.p), shared, (key(b), shares[i]))
            else
                get!(() -> PulseShape(src.shape.t, b.power .* src.shape.p), scaled, b.power)
            end
    end
    return out
end

# The times of the irradiance histories: the pulses' times and knots, and the ends of
# each pulse (zero outside its knots) and of the prepulse with the instants just outside.
function _irradiance_times(src, pp)
    ts = Float64[src.times; src.nodes]
    shapes = src.kind === :table ? collect(values(src.table)) : [src.shape]
    for p in shapes
        isempty(p.t) || append!(ts, (prevfloat(p.t[1]), nextfloat(p.t[end])))
    end
    if pp !== nothing
        a, b = pp.window
        append!(ts, (prevfloat(a), a, b, nextfloat(b)))
    end
    return sort!(unique!(ts))
end

# The irradiance histories (worker): the unconverted light's on the scenario's target,
# the 3ω light's when `foil` is one of its parts, and per surface part the peak of the
# unconverted irradiance at each time (all colors summed, W/cm²), with the checks at
# `threshold` (`_with_checks`).
function _irradiance_job(s::Scenario, beams, enabled, src, ratio, pp, foil; key = nothing,
                         threshold = DEFAULT_THRESHOLD)
    t = s.target
    times = _irradiance_times(src, pp)
    pulses = _beam_pulses(src, beams, enabled)
    h = unconverted_history(t, beams, pulses, times; ratio = something(ratio, (omega1 = 0.0, omega2 = 0.0)),
                            prepulse = pp === nothing ? (;) : _prepulse_schedules(pp, beams, :beam), by = :beam)
    peak(hh, p) = vec(maximum(Briareus.GUIAPI.part_series(hh, (p,), nothing)[1]; dims = 1, init = 0.0))
    parts = unique!([c.part for c in t.components if c.kind === :surface])
    peaks = [(; part = p, values = peak(h, p)) for p in parts]
    f = foil !== nothing && any(c -> c.part === foil && c.kind === :surface, t.components) ? foil : nothing
    arrival = f === nothing ? nothing : irradiance_history(s.deposition, beams, pulses, times; by = :beam)
    r = (; history = h, arrival, foil = f, peaks, arrival_peak = arrival === nothing ? nothing : peak(arrival, f),
         key, threshold = NaN, specular = NamedTuple[], crossing = (; time = Inf, part = :none, element = 0),
         preplasma = nothing)
    return _with_checks(r, threshold)
end

# The irradiance histories `r` with their checks at `threshold`.
function _with_checks(r, threshold::Float64)
    h = r.history
    specular = specular_check(h; threshold)
    crossing = threshold_crossing(h, threshold)
    preplasma = r.arrival === nothing ? nothing : preplasma_check(h, r.arrival; foil = r.foil, threshold)
    return merge(r, (; threshold, specular, crossing, preplasma))
end

"""
    irradiance_checks(sess::DesignSession) -> Vector{NamedTuple}

The irradiance checks of the latest [`start_irradiance!`](@ref), one row `(; check,
pass, text, tip)` each: `:specular` (every surface part below the threshold through the
pulses, `specular_check`; `text` the first crossing, `threshold_crossing`, when one is
not), and on a target with a foil `:preplasma` (the unconverted light below the
threshold on the active foil until the 3ω light arrives, `preplasma_check`). `tip`
lists the parts' peaks. Empty without checks.
"""
function irradiance_checks(sess::DesignSession)
    r = sess.time.irradiance[]
    r === nothing && return NamedTuple[]
    thr = _irr_text(r.threshold)
    rows = NamedTuple[]
    c = r.crossing
    ok = isinf(c.time)
    hot = sort(r.specular; by = x -> -x.peak)
    tip = "Peak unconverted irradiance per part:\n" *
          join((@sprintf("%s: %s at %.2f ns%s", x.part, _irr_text(x.peak), x.peak_time,
                         x.specular ? "" : @sprintf(", above %s from %.2f ns", thr, x.crossing))
                for x in hot if x.peak > 0), "\n")
    text = ok ? "Specular: all parts below " * thr :
           @sprintf("Specular: %s reaches %s at %.2f ns", c.part, thr, c.time) *
           (count(x -> !x.specular, r.specular) > 1 ? @sprintf(" (%d parts)", count(x -> !x.specular, r.specular)) : "")
    push!(rows, (; check = :specular, pass = ok, text, tip))
    p = r.preplasma
    if p !== nothing
        arrive = isinf(p.arrival) ? "3ω light stays below the threshold" :
                 @sprintf("3ω light reaches the threshold at %.2f ns", p.arrival)
        text = if p.preplasma
            isinf(p.arrival) ? @sprintf("Pre-plasma on %s from %.2f ns (3ω below %s)", r.foil, p.onset, thr) :
            @sprintf("Pre-plasma on %s from %.2f ns (%.2f ns before 3ω)", r.foil, p.onset, p.lead)
        else
            isinf(p.onset) ? "No pre-plasma on $(r.foil) (below $thr)" :
            @sprintf("No pre-plasma on %s before 3ω (%s reached at %.2f ns)", r.foil, thr, p.onset)
        end
        push!(rows, (; check = :preplasma, pass = !p.preplasma,
                     text, tip = "Compares when unconverted light and 3ω light first reach $thr on $(r.foil) ($arrive)."))
    end
    return rows
end

# An irradiance (W/cm²) as text, three significant digits.
_irr_text(x::Real) = @sprintf("%.3g W/cm²", x)

# ---------------------------------------------------------------- the time cursor

"""
    set_time_cursor!(sess::DesignSession, t::Real) -> sess

Show the drive history at time `t` (ns) in the 3D view: the history step nearest `t`
([`time_step`](@ref)) colors the target by the chosen drive field (by the incident x-ray
flux when the target was colored by component), on one color scale for the whole
history. `NaN` returns to the drive at the table's powers. The fields were recorded
with the history: nothing is computed.
"""
function set_time_cursor!(sess::DesignSession, t::Real)
    tm = sess.time
    _assign!(tm.cursor, Float64(t))
    isnan(t) || tm.history[] === nothing || sess.view.color[] !== :component || set_color!(sess, :incident)
    return sess
end

"""
    set_time_step!(sess::DesignSession, k::Integer) -> sess

Put the time cursor on step `k` of the drive history.
"""
function set_time_step!(sess::DesignSession, k::Integer)
    h = sess.time.history[]
    h === nothing && return sess
    return set_time_cursor!(sess, h.time[clamp(k, 1, length(h.time))])
end

"""
    time_step(tm::TimeState) -> Union{Nothing,Int}

The history step the cursor shows: the solved time nearest it (the first or last step
outside the history); `nothing` without a history or a cursor.
"""
function time_step(tm::TimeState)
    h, c = tm.history[], tm.cursor[]
    (h === nothing || isnan(c)) && return nothing
    return argmin(abs.(h.time .- c))
end

"""
    time_power(sess::DesignSession) -> Vector{Float64}

Return the total laser power (TW) at each step of the drive history, or an empty vector
without a history. A time bar draws this curve under its slider.
"""
function time_power(sess::DesignSession)
    h = sess.time.history[]
    return h === nothing ? Float64[] : collect(Float64, h.history.setup)
end

"""
    cursor_values(sess::DesignSession, field::Symbol) -> Union{Nothing,Vector{Float64}}

Per-element values (W/cm², on the drive's elements) of `field` at the cursor's history
step, or `nothing` when the cursor is off or the history is out of date.
"""
function cursor_values(sess::DesignSession, field::Symbol)
    k = time_step(sess.time)
    (k === nothing || history_stale(sess)) && return nothing
    return Float64.(view(sess.time.history[].fields[field], :, k))
end

"""
    cursor_range(sess::DesignSession, field::Symbol) -> Union{Nothing,Tuple}

The color scale of `field` over the whole history (W/cm²) while the cursor shows it.
"""
cursor_range(sess::DesignSession, field::Symbol) =
    cursor_values(sess, field) === nothing ? nothing : sess.time.history[].range[field]

"""
    time_label(sess::DesignSession) -> String

Return the history time shown in the 3D view, such as `"t = 6.20 ns"` at the cursor
step, or `""` when the view shows the drive at the table powers.
"""
function time_label(sess::DesignSession)
    k = time_step(sess.time)
    (k === nothing || history_stale(sess)) && return ""
    return @sprintf("t = %.2f ns", sess.time.history[].time[k])
end

# ---------------------------------------------------------------- charts

const _INK = "#333333"
const _GRAY = "#8C8C8C"
# The irradiance chart draws at most this many parts, and the floor of its log axis is
# a fraction of the threshold; both are display choices.
const _IRRADIANCE_PARTS = 12
const _IRRADIANCE_FLOOR = 1e-4

_series(label, x, y, color; style = :solid) =
    (; label = String(label), x = collect(Float64, x), y = collect(Float64, y), color, style)

"""
    time_chart(sess::DesignSession, chart = sess.time.chart[]) -> NamedTuple

Return the time-panel chart as `(; chart, title, xlabel, left, right, legend, cursor,
empty)`. `left` and `right` are the y axes, each `(; label, series)`, and `right` is
`nothing` for a single axis. Each series is `(; label, x, y, color, style)` with `style`
`:solid`, `:dash`, or `:dot`. `legend` contains the key as `(; label, color, style)`
rows, and `cursor` is the time of the cursor's history step (`NaN` without a cursor).
`empty` is a message when there is nothing to plot, and the chart then has no series. A
chart whose left axis is logarithmic also has `scale = :log`.

- `:pulses`: the laser power of each beam group (the sum over its enabled beams, TW),
  with groups colored as in the model tree, and the total.
- `:drive`: the capsule Tr and each recorded diagnostic's Tr (eV, dashed), with a₂/a₀
  and a₄/a₀ (%). For a flat observed face, the chart shows the face Tr (from its
  area-mean flux) and, on the right, its RMS nonuniformity and its peak and lowest flux
  relative to its mean (%, dashed), as in [`DriveHistory`](@ref)'s `face`. Without an
  observed surface, it shows the wall Tr (or the mean Tr of every surface) and no right
  axis.
- `:cbet`, `:bubble`, and `:rocket` show the power change per cone, bubble depth and
  transmission, and capsule radius and inward speed, respectively.
- `:diagnostics`: each recorded diagnostic's Tr (eV) and the intensity toward that
  diagnostic (TW/sr, dashed).
- `:energy`: the laser energy delivered by each time and its distribution (kJ), and the
  share of delivered energy in unconverted 1ω and 2ω light (dotted) when that light
  participates.
- `:irradiance`: results from the latest [`start_irradiance!`](@ref) on a log axis
  (`scale = :log`). The chart shows the peak unconverted irradiance (1ω and 2ω summed,
  W/cm²) on the 12 most irradiated surface parts that it reaches, the 3ω irradiance on
  the active foil (dotted), and the threshold (dashed). Values below 10⁻⁴ of the
  threshold are drawn at that level.
- `:retune`: each group's power in the reference pulses (all beams, dashed) and in the
  retuned pulses (enabled beams), with the capsule's mode-1 ε₁ before and after (%). For
  a flat face or a foil spot ([`retune_pulses`](@ref)'s `kind`), the chart shows the RMS
  nonuniformity before, after, and in the reference, and the mean's departure from the
  reference mean before and after (%). Where the retune solved for a set level, the
  departure is measured from that level instead.
"""
function time_chart(sess::DesignSession, chart::Symbol = sess.time.chart[])
    chart in TIME_CHARTS || throw(ArgumentError("chart must be one of $TIME_CHARTS"))
    tm = sess.time
    h = tm.history[]
    k = time_step(tm)
    cursor = k === nothing ? NaN : h.time[k]
    stale = h !== nothing && history_stale(sess) ? " (out of date)" : ""
    none(title, msg) = (; chart, title, xlabel = "t (ns)", left = (; label = "", series = NamedTuple[]),
                        right = nothing, legend = NamedTuple[], cursor = NaN, empty = msg)
    if chart === :pulses
        src = tm.pulses[]
        src === nothing && return none("Pulses", "No pulses loaded. Open Pulses ▾ to load a pulse table or published shape.")
        series = _group_series(sess.beams, src.nodes, τ -> _pulse_beams(src, sess.beams.beams[],
                                                                       sess.beams.enabled[], τ))
        return (; chart, title = "Laser pulses: " * src.label, xlabel = "t (ns)",
                left = (; label = "Laser power (TW)", series), right = nothing,
                legend = [_key(s) for s in series], cursor, empty = "")
    elseif chart in (:cbet, :bubble, :rocket)
        return _model_chart(chart, h, stale, cursor, none)
    elseif chart === :drive
        h === nothing && return none("Drive history", tm.pulses[] === nothing ?
                                                      "No drive history yet. Load pulses from Pulses ▾, then click Run history." :
                                                      "No drive history yet. Click Run history.")
        f = h.face
        left = [_series(h.label, h.time, h.Tr, _INK)]
        # with several cavities, each one's wall temperature (colored as its wall); one
        # cavity's wall is in the drive's summary, its observed surface the headline
        if length(h.cavities) > 1
            cc = component_colors(sess.drive.scenario[] === nothing ? sess.target.target[] :
                                  sess.drive.scenario[].target)
            walls = Dict(cavity_walls(sess.target))
            for (k, c) in enumerate(h.cavities)
                # A CAD cavity is named after its wall part, whose color it takes.
                w = get(walls, c.name, [c.name])
                color = isempty(w) ? part_color(k) : get(cc, first(w), part_color(k))
                push!(left, _series(String(c.name) * " wall Tr", h.time, c.Tr, color; style = :dot))
            end
        end
        for (j, d) in enumerate(h.diagnostics)
            any(isfinite, d.Tr) && push!(left, _series(d.name, h.time, d.Tr, _diagnostic_color(j); style = :dash))
        end
        if f === nothing && isempty(h.legendre)
            # no observed surface: the wall temperature alone, and no modes
            return (; chart, title = "Drive history" * stale, xlabel = "t (ns)",
                    left = (; label = "Tr (eV)", series = left), right = nothing,
                    legend = [_key(s) for s in left], cursor, empty = "")
        elseif f === nothing
            right = [_series("a₂/a₀", h.time, 100 .* h.legendre[2, :], "#0072B2"),
                     _series("a₄/a₀", h.time, 100 .* h.legendre[4, :], "#009E73")]
            title, rlabel = "Capsule drive history", "aₗ/a₀ (%)"
        else
            # For a flat observed face the chart shows its RMS nonuniformity and its peak and
            # lowest flux relative to its mean.
            right = [_series("RMS", h.time, 100 .* f.rms, "#0072B2"),
                     _series("peak", h.time, 100 .* (f.peak ./ f.mean .- 1), "#D55E00"; style = :dash),
                     _series("lowest", h.time, 100 .* (f.low ./ f.mean .- 1), "#009E73"; style = :dash)]
            title, rlabel = "Observed face drive history", "Face nonuniformity (%)"
        end
        return (; chart, title = title * stale, xlabel = "t (ns)",
                left = (; label = "Tr (eV)", series = left), right = (; label = rlabel, series = right),
                legend = [_key(s) for s in vcat(left, right)], cursor, empty = "")
    elseif chart === :diagnostics
        h === nothing && return none("Diagnostics", "No drive history yet. Add diagnostics, then run the drive history in the Time tab.")
        isempty(h.diagnostics) && return none("Diagnostics", "No diagnostics were recorded. Add one, then run the drive history again.")
        left = [_series(d.name * " Tr", h.time, d.Tr, _diagnostic_color(j))
                for (j, d) in enumerate(h.diagnostics) if any(isfinite, d.Tr)]
        right = [_series(d.name * (d.kind === :xray_imager ? " detected" : " intensity"), h.time, d.intensity,
                         _diagnostic_color(j); style = :dash)
                 for (j, d) in enumerate(h.diagnostics) if any(isfinite, d.intensity)]
        notes = [d.name * ": " * d.note for d in h.diagnostics if !isempty(d.note)]
        isempty(left) && isempty(right) &&
            return none("Diagnostics", "The target lies outside every recorded diagnostic's view (" * join(notes, "; ") * ").")
        return (; chart, title = "Synthetic diagnostics" * stale, xlabel = "t (ns)",
                left = (; label = "Tr (eV)", series = left),
                right = isempty(right) ? nothing : (; label = "Intensity (TW/sr)", series = right),
                legend = [_key(s) for s in vcat(left, right)], cursor, empty = "")
    elseif chart === :energy
        h === nothing && return none("Energy", "No drive history yet. Click Run history.")
        cc = component_colors(sess.drive.scenario[] === nothing ? sess.target.target[] :
                              sess.drive.scenario[].target)
        # the colors of the first wall and of the observed surface
        ws = wall_names(sess.target)
        w, o = isempty(ws) ? nothing : ws[1], observed_name(sess.target)
        color = Dict(:laser => _INK, :wall => get(cc, w, part_color(1)),
                     :capsule => get(cc, o, part_color(4)), :holes => _GRAY, :windows => "#D55E00",
                     :omega1 => "#CC79A7", :omega2 => "#E69F00")
        series = [_series(ENERGY_LABELS[s.name], h.time, s.values, color[s.name];
                          style = s.name === :laser ? :dash : s.name in (:omega1, :omega2) ? :dot : :solid)
                  for s in h.energy]
        return (; chart, title = "Energy history" * stale, xlabel = "t (ns)",
                left = (; label = "Energy (kJ)", series), right = nothing,
                legend = [_key(s) for s in series], cursor, empty = "")
    elseif chart === :irradiance
        r = tm.irradiance[]
        r === nothing && return none("Irradiance", tm.pulses[] === nothing ?
                                                   "No irradiance checks yet. Load pulses from Pulses ▾, then click Run irradiance checks." :
                                                   "No irradiance checks yet. Click Run irradiance checks.")
        lit = sort(filter(p -> maximum(p.values; init = 0.0) > 0, r.peaks); by = p -> -maximum(p.values))
        isempty(lit) && r.arrival_peak === nothing &&
            return none("Irradiance", "Unconverted light does not reach any surface of the drive target.")
        ts = r.history.time
        lo = r.threshold * _IRRADIANCE_FLOOR
        cc = component_colors(r.history.target)
        pc = Dict{Symbol,String}()
        for c in r.history.target.components
            c.kind === :surface && haskey(cc, c.name) && get!(pc, c.part, cc[c.name])
        end
        series = [_series(String(p.part), ts, max.(p.values, lo), get(pc, p.part, part_color(k)))
                  for (k, p) in enumerate(first(lit, _IRRADIANCE_PARTS))]
        r.arrival_peak === nothing ||
            push!(series, _series("3ω on " * String(r.foil), ts, max.(r.arrival_peak, lo), _INK; style = :dot))
        push!(series, _series("threshold " * _irr_text(r.threshold), [ts[1], ts[end]], [r.threshold, r.threshold],
                              _GRAY; style = :dash))
        st = irradiance_stale(sess) ? " (out of date)" : ""
        return (; chart, title = "Peak unconverted-light irradiance" * st, xlabel = "t (ns)",
                left = (; label = "Irradiance (W/cm²)", series), right = nothing,
                legend = [_key(s) for s in series], cursor, empty = "", scale = :log)
    else
        r = tm.retune[]
        r === nothing && return none("Retune", "No retune yet. Choose Compute ▸ Retune to reference drive.")
        # (each beam's share of its column, for tables read per quad)
        rsh = _pulse_shares(r.beams, r.reference_by, r.unit)
        nsh = _pulse_shares(r.beams, r.by, r.unit)
        ref = _group_series(r.table, r.nodes,
                            τ -> _table_beams(r.beams, r.reference_pulses, τ; by = r.reference_by, shares = rsh);
                            total = false, style = :dash)
        new = _group_series(r.table, r.nodes,
                            τ -> [on ? remake(b; power = s * r.pulses[Briareus.GUIAPI.beam_key(r.by)(b)](τ)) : remake(b; power = 0.0)
                                  for (b, on, s) in zip(r.beams, r.enabled, nsh)]; total = false)
        if r.kind === :capsule
            ε1(hh) = [100 * mode_amplitude(hh.ylm[:, j], 1) for j in eachindex(hh.time)]
            right = [_series("ε₁ before", r.before.time, ε1(r.before), _GRAY; style = :dot),
                     _series("ε₁ retuned", r.after.time, ε1(r.after), _INK)]
            rlabel = "ε₁ (%)"
        else
            # For a face or a foil spot the chart shows its RMS nonuniformity and the departure
            # of its mean from that of the reference, or from the set level, before and after.
            Δ(f) = 100 .* _mean_departure(f, r.level, r.solved, r.reference)
            right = [_series("RMS before", r.before.time, 100 .* r.before.rms, _GRAY; style = :dot),
                     _series("RMS retuned", r.after.time, 100 .* r.after.rms, _INK),
                     _series("RMS reference", r.reference.time, 100 .* r.reference.rms, _GRAY; style = :dash),
                     _series("mean before", r.before.time, Δ(r.before), "#0072B2"; style = :dot),
                     _series("mean retuned", r.after.time, Δ(r.after), "#0072B2")]
            rlabel = (r.kind === :face ? "Face" : "Foil spot") * " RMS, mean − " *
                     (r.level === nothing ? "reference" : "level") * " (%)"
        end
        legend = vcat([_key(s) for s in new], [(; label = "reference (dashed)", color = _GRAY, style = :dash)],
                      [_key(s) for s in right])
        return (; chart, title = "Retune to " * r.label, xlabel = "t (ns)",
                left = (; label = "Laser power (TW)", series = vcat(ref, new)),
                right = (; label = rlabel, series = right), legend, cursor, empty = "")
    end
end

_key(s) = (; s.label, s.color, s.style)

# Return the power per beam group (the sum over its beams, TW) at the times `x`, for the
# beams `beams_at(τ)` in table order. Groups are colored as in the model tree, and a total
# series is added when there is more than one group. `table` is a `BeamTable`, or a
# NamedTuple with the `cluster` and `colors` of a table at that time, as the retune
# stores them.
function _group_series(table, x, beams_at; total::Bool = true, style::Symbol = :solid)
    cluster, colors = table isa BeamTable ? (table.cluster[], cluster_colors(table)) : (table.cluster, table.colors)
    groups = unique(cluster)
    P = [b.power for τ in x for b in beams_at(τ)]
    nb = length(cluster)
    M = reshape(P, nb, length(x))
    series = NamedTuple[]
    for g in groups
        rows = findall(==(g), cluster)
        y = vec(sum(M[rows, :]; dims = 1))
        any(>(0), y) || continue
        push!(series, _series(String(g), x, y, colors[g]; style))
    end
    total && length(series) > 1 && push!(series, _series("total", x, vec(sum(M; dims = 1)), _INK; style = :dash))
    return series
end
