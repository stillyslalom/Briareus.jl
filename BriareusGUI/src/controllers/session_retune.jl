# The functions in this file retune a session's pulses to a reference drive.

# ---------------------------------------------------------------- retune

# Return the key of a pulse table's columns: the beam groups, quads, or names.
function _pulse_key(beams, pulses)
    for by in (:group, :quad, :beam)
        key = Briareus.GUIAPI.beam_key(by)
        all(b -> haskey(pulses, key(b)), beams) && return by
    end
    throw(ArgumentError("the pulse table's columns are not the beam groups, quads, or names"))
end

"""
    retune_pulses(s::Scenario, beams, enabled, pulses; by = :quad, cap = 1.3, stay = 0.0,
                  target = :reference, level = nothing, wall = (), unconverted = nothing,
                  prepulse = nothing, foil = nothing, spot_radius = 0.5, on = :auto) -> NamedTuple

Retune the enabled beam powers to the drive of a reference shot. In the reference shot,
every beam in `beams` (the scenario's beams, in scenario order) fired `pulses`, which give
power per beam against time keyed by group, quad, or beam name (for example from
`read_pulse_table`).

The retune works on the steps of a reference drive history ([`start_history!`](@ref)).
These steps are the pulse times, the prepulse window every 0.5 ns with one step after it,
and the zero-power steps between them, from the first firing time to the last. Wherever
the reference 3ω light fires, `Briareus.retune_drive` holds the drive with one power per
`by` key (`:quad`, `:group`, or `:beam`). Each power stays within `cap` times its
reference power, and the weight `stay` favors the reference powers. The retuned powers
are zero where the reference light does not fire. Disabled beams are the dropped beams.

`target = :reference` keeps the reference drive shape, and `:uniform` targets a uniform
drive (no modes and a flat flux) with the least nonuniformity that the powers allow.
`level` sets the drive level at every step in TW/mm². The level is the mean over the face
or foil spot, or the capsule's mean incident flux, whose `c_00` is `√(4π)` times the
level. With `level = nothing`, the retune keeps the reference level at each step. Where
the power limits cannot reach the level, the retune reports the reachable level
(`retune.drive`).

A cone or quad column in `pulses` gives the power per `unit` ([`PULSE_UNITS`](@ref)), which
is per quad by default and shared among the quad's beams. The new pulse columns use the
same unit (the result's `unit`). A key that lists some quads as one beam and others as four
beams is rejected, because its beams would not share one power. The retune keeps one of
these quantities constant (`kind`).

- `:capsule`: an observed sphere's modes through l = 4 (`Briareus.CapsuleModes`).
- `:face`: an observed flat face ([`observed_flat`](@ref)) and its incident x-ray flux on
  each element, which sets its RMS nonuniformity, peak-to-mean ratio, and mean
  (`Briareus.FaceFlux`).
- `:foil`: the absorbed laser irradiance on the backlighter foil `foil`, which is a part
  or component of the scenario's target such as [`active_foil`](@ref). The irradiance
  includes 3ω light and the unconverted light described below, within `spot_radius` (mm)
  of the area centroid on the foil front, as in the drive's spot statistics
  (`Briareus.FoilIrradiance`). This kind needs only the laser and no radiation model.

With `on = :auto`, the retune holds the observed-surface quantity when the scenario has a
radiation model and an observed surface, and the foil quantity otherwise; `:observed` or
`:foil` selects one explicitly. The result has these fields.

- `pulses`: the new pulses keyed by `by`, on the table times and the steps. The pulses
  are zero outside the steps and for the keys of dropped beams, so every beam in `beams`
  has a pulse.
- `kind`, `retune`, and `reference`.
- `before` and `after`: the enabled beams on the reference pulses and on the new pulses.
  For a capsule these are drive histories, whose wall temperature comes from the names
  `wall` in the scenario's target, or from the capsule when no wall is present. A
  session passes its [`wall_names`](@ref). For a face or a foil they are
  `(; time, mean, peak, low, rms)` per time in W/cm², with a relative RMS, as in the
  drive's face and spot statistics. The face statistics come from drive histories.
- `target` and `level`: the requested values.

`unconverted` gives, per color, the unconverted power as a fraction of each beam's 3ω
power, as `(; omega1, omega2)`. Each entry is a number for every beam or a vector with
one entry per beam in `beams`. With it, every history and the retune include the
unconverted 1ω and 2ω light (the `unconverted` keyword of `drive_history` and
`retune_drive`, with NIF colors), and the retune uses the enabled beams' fractions. For a
foil, each color's absorbed power adds to the spot irradiance in the reference, retune,
and statistics, as `drive_history` deposits it.

`prepulse` adds light that is not proportional to the 3ω pulse, as
`(; omega1, omega2, window)`. Each color has a power per beam in `beams` (TW, a vector),
flat over `window = (start, stop)` (ns). The histories and the retune include it as the
`prepulse` keyword of `drive_history` and `retune_drive`, keyed by `by`, so all beams of
one key must carry the same prepulse. The retune does not change the prepulse. Without
`unconverted` and `prepulse`, the histories are identical to the 3ω histories.
"""
function retune_pulses(s::Scenario, beams::AbstractVector{<:Beam}, enabled::AbstractVector{Bool},
                       pulses::AbstractDict; by::Symbol = :quad, cap::Real = 1.3, stay::Real = 0.0,
                       unit::Symbol = :quad,
                       target::Symbol = :reference, level::Union{Nothing,Real} = nothing,
                       wall = (), unconverted::Union{Nothing,NamedTuple} = nothing,
                       prepulse::Union{Nothing,NamedTuple} = nothing, foil::Union{Nothing,Symbol} = nothing,
                       spot_radius::Real = 0.5, on::Symbol = :auto)
    kind = _retune_kind(s, foil, on)
    kind === nothing && throw(ArgumentError(_RETUNE_NONE))
    by in (:quad, :group, :beam) || throw(ArgumentError("retune by :quad, :group, or :beam, not :$by"))
    target in (:reference, :uniform) || throw(ArgumentError("the retune's target is :reference or :uniform, not :$target"))
    level === nothing || (isfinite(level) && level > 0) || throw(ArgumentError("the level must be positive"))
    cap > 0 || throw(ArgumentError("the power limit must be positive"))
    any(enabled) || throw(ArgumentError("every beam is disabled"))
    unit in PULSE_UNITS || throw(ArgumentError("a pulse table's unit is one of $PULSE_UNITS"))
    ref_by = _pulse_key(beams, pulses)
    refkey, key = Briareus.GUIAPI.beam_key(ref_by), Briareus.GUIAPI.beam_key(by)
    # Compute each beam's share of its column in the reference table and in the retuned
    # table (`_pulse_shares`). A retuned key gives one power to its beams, so all of them
    # need equal shares, which a cone that lists some quads as one beam and others as four
    # beams cannot provide.
    rsh, osh = _pulse_shares(beams, ref_by, unit), _pulse_shares(beams, by, unit)
    keyshare = Dict{Any,Float64}()
    for (b, sh) in zip(beams, osh)
        get!(keyshare, key(b), sh) == sh ||
            throw(ArgumentError("$(key(b)) has quads both as one beam and as four beams: split or merge them all, " *
                                "or retune with one power per beam"))
    end
    nodes = sort(unique(reduce(vcat, [p.t for p in values(pulses)])))
    # the steps of a drive history of the reference (`_history_times`): the table's times,
    # the prepulse window and one step after it, gaps where nothing fires; a step without
    # 3ω light in the reference has none in the retune (its limits are zero)
    times = _history_times((; kind = :table, table = pulses, by = ref_by, times = nodes, unit), prepulse, beams,
                           fill(true, length(beams)))
    any(τ -> sum(b -> pulses[refkey(b)](τ), beams) > 0, times) ||
        throw(ArgumentError("the reference pulses have no power"))
    op = s.deposition
    keep = findall(enabled)
    kept = beams[keep]
    opk = op[keep]
    # a key's reference power: its beams' mean (the table may be finer than the retune)
    members = Dict(k => [(refkey(beams[i]), rsh[i]) for i in keep if key(beams[i]) == k] for k in unique(key.(kept)))
    nominal(k, τ) = sum(sh * pulses[r](τ) for (r, sh) in members[k]) / length(members[k])
    limits(k, τ) = (0.0, cap * nominal(k, τ))
    # the level in the quantity's units: a capsule's c_00 = √(4π) × its mean flux
    lv = level === nothing ? nothing : kind === :capsule ? sqrt(4π) * Float64(level) : Float64(level)
    lkw = (; by, limits, stay, nominal = stay > 0 ? nominal : nothing, target, level = lv)
    refbeams(τ) = _table_beams(beams, pulses, τ; by = ref_by, shares = rsh)
    oldbeams(τ) = _table_beams(kept, pulses, τ; by = ref_by, shares = rsh[keep])
    # The unconverted light of every beam (for the reference) and of the kept beams, as
    # keywords of `drive_history`; the light of the kept beams also goes to the retune,
    # with a separate `by`.
    uc = _light_kw(unconverted, prepulse, beams; by)
    uck = _light_kw(_kept_unconverted(unconverted, keep), _kept_unconverted(prepulse, keep), kept; by)
    ucr = Base.structdiff(uck, NamedTuple{(:by,)})
    if kind === :foil
        t = s.target
        ref = (; time = times, deposition = _absorbed_light(op, refbeams, times, uc, by))
        # the foil side that the reference shot lights
        side = _foil_side(t, foil, sum(d.element for d in ref.deposition))
        es = _spot_elements(t, foil, spot_radius, side)
        es === nothing && throw(ArgumentError("the foil $foil has no elements within $spot_radius mm of its center"))
        r = retune_drive(FoilIrradiance(foil; radius = spot_radius, side), opk, kept, ref; lkw..., ucr...)
        newbeams(τ) = with_pulses(kept, r.pulses, τ; by)
        series(o, at, kw) = _spot_series(t, es, times, [d.element for d in _absorbed_light(o, at, times, kw, by)])
        reference, before, after = series(op, refbeams, uc), series(opk, oldbeams, uck), series(opk, newbeams, uck)
    else
        observe = _observed_parts(s)
        # The history wall is the set of walls in the scenario's target (`wall_names`), or
        # the observed surface otherwise.
        names = component_names(s.target)
        walls = Tuple(n for n in wall if n in names)
        wall = isempty(walls) ? observe : walls
        face = kind === :face
        # a face's statistics per step, as the drive's (`_face_stats`)
        hkw = face ? (; record = sol -> _face_stats(s, sol)) : (; ylm = true)
        hist(o, at, kw) = drive_history(s.model, o, at, times; observe, wall, lmax = 4, hkw..., kw...)
        ref = hist(op, refbeams, (; keep_albedo = true, observed_flux = face, uc...))
        q = face ? FaceFlux(s.model, observe) : CapsuleModes(s.model; observe)
        r = retune_drive(q, opk, kept, ref; lkw..., ucr...)
        newbeams2(τ) = with_pulses(kept, r.pulses, τ; by)
        reference, before, after = ref, hist(opk, oldbeams, uck), hist(opk, newbeams2, uck)
        if face
            reference, before, after = _face_series(reference), _face_series(before), _face_series(after)
        end
    end
    # the new pulses on the table's times and the steps, off outside the steps, and off
    # for the keys of the dropped beams (so that the table keys every beam); in the
    # table's unit: a key's power per beam over its beams' share of the column
    at(g, τ) = (k = findfirst(==(τ), times); k === nothing ? 0.0 : r.power[g, k])
    ts = sort(unique([nodes; times]))
    out = Dict{Symbol,PulseShape}(Symbol(k) => PulseShape(ts, [at(g, τ) / keyshare[k] for τ in ts])
                                  for (g, k) in enumerate(r.keys))
    for k in unique(key.(beams))
        haskey(out, k) || (out[k] = PulseShape(ts, zeros(length(ts))))
    end
    return (; pulses = out, unit = by === :beam ? :beam : unit, kind, target, level, retune = r, reference, before,
            after)
end

# Return the quantity that a retune of scenario `s` keeps constant (`retune_pulses`'s
# `kind`) for `on` set to `:auto`, `:observed`, or `:foil`. Return `nothing` when the
# scenario has neither an observed surface under a radiation model nor the foil `foil`.
function _retune_kind(s::Scenario, foil, on::Symbol)
    on in (:auto, :observed, :foil) || throw(ArgumentError("retune on :auto, :observed, or :foil, not :$on"))
    observed = s.model !== nothing && !isempty(s.observed) ? (_observed_flat(s) ? :face : :capsule) : nothing
    hasfoil = _has_part(s.target, foil) ? :foil : nothing
    on === :observed && return observed
    on === :foil && return hasfoil
    return something(observed, hasfoil, Some(nothing))
end

# Return the quantities that a retune of the drive scenario can keep constant, with a
# `(; on, kind, label)` entry per choice, where `on` is `retune_pulses`'s `:observed` or
# `:foil`.
# The first entry is the choice for `on = :auto`, and the list is empty without a scenario.
function _retune_quantities(sess::DesignSession)
    s = sess.drive.scenario[]
    s === nothing && return NamedTuple[]
    foil = active_foil(sess.target)
    out = NamedTuple[]
    obs = _retune_kind(s, foil, :observed)
    name = String(something(observed_name(sess.target), :observed))
    obs === nothing ||
        push!(out, (; on = :observed, kind = obs, label = obs === :capsule ? "$name's modes" : "$name's flux"))
    _retune_kind(s, foil, :foil) === nothing || push!(out, (; on = :foil, kind = :foil, label = "$foil's irradiance"))
    return out
end

# Parse a retune `level` from the dialog text in the units of the quantity `kind`. A
# capsule level is a Tᵣ (eV), returned as the mean flux σTᵣ⁴, and a face or foil-spot level
# is a mean flux (TW/mm²). Empty text gives the reference level (`nothing`).
function _retune_level(kind::Symbol, text::AbstractString)
    isempty(strip(text)) && return nothing
    x = _parse_number(text, kind === :capsule ? "the level's Tᵣ" : "the level"; positive = true)
    return kind === :capsule ? Briareus.SIGMA_SB * x^4 : x
end

# The status shown when a drive has no quantity for the retune to keep constant.
const _RETUNE_NONE = "The retune keeps an observed surface's x-ray drive or a backlighter foil's laser " *
                     "irradiance constant: observe a part (Properties ▸ Role), or make one a backlighter foil"

# A face's statistics per step of a drive history recorded with `_face_stats`.
_finite_max(x) = maximum(filter(isfinite, x); init = 0.0)

_face_series(h) = (; time = h.time, mean = [f.mean for f in h.record], peak = [f.peak for f in h.record],
                   low = [f.low for f in h.record], rms = [f.rms for f in h.record])

# A foil spot's statistics (W/cm²; the RMS relative) at each of `times` from each time's
# absorbed laser power per element `P`, over the spot elements `es`, as `_spot_stats`.
function _spot_series(t::Target, es, times, Ps)
    A = t.elem_area[es]
    I = [P[es] ./ A for P in Ps]
    mean = [sum(i .* A) / sum(A) for i in I]
    return (; time = collect(times), mean = to_Wcm2.(mean), peak = to_Wcm2.(maximum.(I)),
            low = to_Wcm2.(minimum.(I)), rms = [m > 0 ? rms_nonuniformity(i, A) : NaN for (i, m) in zip(I, mean)])
end

# Return the absorbed laser power on the target of `op` from the beams `at(τ)` (3ω setup
# powers) at each of `times`. Without unconverted light (`kw` empty), each entry is the 3ω
# `Deposition`. With the unconverted light `kw` from `_light_kw`, each entry is
# `(; element)`, with each color's absorbed power added per element as `drive_history`
# deposits it. One `_UnconvertedLight` per call serves every time with its unit-power
# patterns.
function _absorbed_light(op, at, times, kw, by)
    isempty(kw) && return [deposit(op, at(τ)) for τ in times]
    ul = Briareus.GUIAPI.UnconvertedLight(kw.unconverted, get(kw, :prepulse, nothing), get(kw, :by, by), kw.colors, (;))
    return map(times) do τ
        bs = at(τ)
        E = copy(deposit(op, bs).element)
        u = Briareus.GUIAPI.unconverted_at!(ul, op.target, bs, τ)
        for c in ul.colors
            E .+= u[c.name].element
        end
        (; element = E)
    end
end

# Return, for a retune's face or foil statistics `f` (`retune_pulses`'s `before` or
# `after`), the relative departure of the mean at each step from the reference mean
# `ref.mean`. With a `level` (TW/mm²), the departure is from that level at the steps that
# the retune solved (`solved`) and NaN elsewhere.
_mean_departure(f, level, solved, ref) =
    level === nothing ? f.mean ./ ref.mean .- 1 : [s ? m / to_Wcm2(level) - 1 : NaN for (m, s) in zip(f.mean, solved)]

# Return the retune level as text, either the reference level or the set level.
_level_text(v) = v.level === nothing ? "the reference level" :
                 v.kind === :capsule ? @sprintf("Tᵣ %.1f eV", radiation_temperature(v.level)) :
                 @sprintf("%.3g TW/mm²", v.level)

# The unconverted light `u` (`retune_pulses`'s `unconverted`) of the beams `keep`: each
# color's fraction per beam, if it has one, at those beams.
_kept_unconverted(::Nothing, keep) = nothing
_kept_unconverted(u::NamedTuple, keep) = map(f -> f isa AbstractVector ? f[keep] : f, u)

"""
    retune_to_reference!(sess::DesignSession, table, out; by = :quad, cap = 1.3, stay = 0.0,
                         unit = :quad, target = :reference, level = nothing, on = :auto, load = true)

Retune the enabled beams to the reference shot whose pulses are in the table `table`, and
write the new pulses to `out` (`write_pulse_table`), on a worker when `spawn[]` is set.
The table (`read_pulse_table`) has a `time_ns` column and one column per group, quad, or
beam. A cone or quad column gives the power per `unit` ([`PULSE_UNITS`](@ref)), and the
written table uses the same unit. The retune runs [`retune_pulses`](@ref) with the drive
scenario, which must be current, and with the drive's spot radius and the active foil
([`active_foil`](@ref)). It aims for the reference drive shape (`target = :reference`)
or a uniform drive (`:uniform`), at the reference level or at `level` (TW/mm², as in
`retune_pulses`).

With `load`, the retune loads the new pulses into the session as the Time panel pulses (as
[`load_pulses!`](@ref) of `out`, before the CSV rounding). Undo reverts this edit. The
disabled beams are the beams that the shot loses. When the drive has a radiation model,
the retune keeps the observed surface's drive constant: a capsule's modes or a flat
face's flux. Otherwise it keeps the active foil's irradiance. When the design has both,
`on = :observed` or `:foil` selects one (`retune_pulses`'s `on`).

The unconverted 1ω and 2ω light enters as in the drive ([`set_unconverted_ratio!`](@ref)
and `retune_pulses`'s `unconverted`), together with the prepulse ([`set_prepulse!`](@ref)
and `retune_pulses`'s `prepulse`). It applies in both the reference shot and the retune,
on the beams whose 1ω or 2ω light participates ([`participates`](@ref)), and for a foil
as each color's absorbed irradiance on the spot. Progress and the outcome are stored in
`drive.retune_running` and `retune_status`. For a capsule, the status reports the
worst-time mode 1 before and after. For a face or a foil, it reports the worst RMS
nonuniformity and the worst departure of the mean from the reference mean, or from
`level` when it is set, and a capsule reports its Tᵣ departure in the same way. A drive
with neither an observed surface nor a foil is rejected with a status message.
"""
function retune_to_reference!(sess::DesignSession, table::AbstractString, out::AbstractString;
                              by::Symbol = :quad, cap::Real = 1.3, stay::Real = 0.0, unit::Symbol = :quad,
                              target::Symbol = :reference, level::Union{Nothing,Real} = nothing,
                              on::Symbol = :auto, load::Bool = true)
    dr = sess.drive
    dr.retune_running[] && return sess
    if !_drive_current(sess)
        dr.retune_status[] = "Compute the drive first: the retune reuses its operator and radiation model"
        return sess
    end
    s = dr.scenario[]
    foil = active_foil(sess.target)
    kind = _retune_kind(s, foil, on)
    kind === nothing && (dr.retune_status[] = on === :auto ? _RETUNE_NONE :
                                              "The design has no $(on === :foil ? "foil" : "observed surface") to keep constant";
                                              return sess)
    # the unconverted light of every beam (the reference fires them all)
    unconverted = _history_unconverted(sess, eachindex(sess.beams.beams[]))
    prepulse = _history_prepulse(sess, eachindex(sess.beams.beams[]))
    pulses = read_pulse_table(table)
    beams = sess.beams.beams[]
    enabled = copy(sess.beams.enabled[])
    out = String(out)
    spot_radius = dr.spot_radius[]
    dr.retune_running[] = true
    dr.retune_status[] = "Retuning to $(basename(table))…"
    runner = _runner(sess.spawn, sess.deliver)
    wall = Tuple(wall_names(sess.target))
    runner(() -> retune_pulses(s, beams, enabled, pulses; by, cap, stay, unit, target, level, wall, unconverted,
                               prepulse, foil, spot_radius, on), function (res)
        dr.retune_running[] = false
        if res.err !== nothing
            dr.retune_status[] = "Retune failed: " * _errmsg(res.err)
            return
        end
        v = res.value
        write_pulse_table(out, v.pulses)
        # the time panel plots the retune
        bt = sess.beams
        nodes = sort(unique(reduce(vcat, [p.t for p in values(pulses)])))
        sess.time.retune[] = (; label = basename(table), v.kind, v.target, v.level,
                              solved = isfinite.(v.retune.residual), by, unit, pulses = v.pulses, reference_pulses = pulses,
                              reference_by = _pulse_key(beams, pulses), nodes, beams, enabled,
                              table = (; cluster = copy(bt.cluster[]), colors = cluster_colors(bt)),
                              before = v.before, after = v.after, reference = v.reference)
        # The session loads the new pulses if the table beams did not change during the run.
        loaded = load && length(bt.beams[]) == length(beams) &&
                 all(b -> haskey(v.pulses, Briareus.GUIAPI.beam_key(by)(b)), bt.beams[])
        loaded && _set_pulses!(sess, _table_pulses(v.pulses, by, basename(out); unit))
        set_chart!(sess.time, :retune)
        n = length(v.retune.keys)
        aim = v.target === :uniform ? "uniform, " : ""
        solved = isfinite.(v.retune.residual)
        if v.kind === :capsule
            ε1(h) = 100 * maximum(mode_amplitude(h.ylm[:, k], 1) for k in eachindex(h.time))
            # Compare Tᵣ with the reference Tᵣ, or with the level's Tᵣ where the retune solves.
            ΔT(h) = v.level === nothing ? maximum(abs.(h.Tr .- v.reference.Tr)) :
                    _finite_max(abs.(h.Tr[solved] .- radiation_temperature(v.level)))
            dr.retune_status[] = @sprintf("%s (%s%s): worst ε₁ %.2f%% → %.2f%%, |ΔTᵣ| %.1f → %.1f eV; wrote %s",
                                          counted(n, "$by power"), aim, _level_text(v), ε1(v.before), ε1(v.after),
                                          ΔT(v.before), ΔT(v.after), basename(out))
        else
            # (over the steps where the reference lights the face or the spot)
            rms(f) = 100 * _finite_max(f.rms)
            Δ(f) = 100 * _finite_max(abs.(_mean_departure(f, v.level, solved, v.reference)))
            dr.retune_status[] = @sprintf("%s (%s%s): %s worst RMS %.2f%% → %.2f%% (reference %.2f%%), |Δmean| %.2f%% → %.2f%%; wrote %s",
                                          counted(n, "$by power"), aim, _level_text(v),
                                          v.kind === :face ? "face" : "foil spot", rms(v.before), rms(v.after),
                                          rms(v.reference), Δ(v.before), Δ(v.after), basename(out))
        end
        sess.status[] = "Wrote the retuned pulses to " * basename(out) *
                        (loaded ? "; loaded them into the session (Undo restores the previous pulses)" : "")
    end)
    return sess
end
