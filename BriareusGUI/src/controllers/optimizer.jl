# The Optimize step parameterizes the enabled beams with a GroupPointing (chamber aim
# fields) or a FramePointing (aims in the aim frame of each beam), with grouping and box
# bounds. It runs `optimize_pointing` on a worker with an objective for capsule symmetry
# (axisymmetric or 3D), the uniformity of a flat face, or foil uniformity. Its callback
# reports each objective evaluation as progress and stops the optimization on cancel, which
# then returns the best design found so far.

"""
Objectives of the pointing optimization: `:legendre` (`symmetry_objective`: weighted
`(Pₗ/P₀)²` of the capsule flux, for axisymmetric designs), `:ylm` (`asymmetry_objective`:
weighted rotation-invariant mode power over all `m`, for 3D designs such as a dropped
quad), `:face` (`face_flux_objective`: the area-weighted RMS nonuniformity of a flat
observed face's x-ray flux, for halfraum packages and opacity samples), `:irradiance`
(`irradiance_objective`: foil-spot uniformity and spill).
"""
const OBJECTIVES = (:legendre, :ylm, :face, :irradiance)

const OBJECTIVE_LABELS = Dict(:legendre => "Capsule symmetry, axisymmetric (Pₗ/P₀)",
                              :ylm => "Capsule symmetry, 3D (all m)",
                              :face => "Observed face uniformity",
                              :irradiance => "Foil spot uniformity")

"""
Fields the optimizer can free: the chamber aim fields `:z`, `:r`, `:phi` (a
`GroupPointing`), the local aim fields `:u`, `:v`, `:w` (a `FramePointing` in each
beam's aim frame: on the `:backlighter` frame, `u` and `v` across the foil's face and `w`
along its normal), and `:defocus` and `:power`. The two kinds of aim field exclude each
other.
"""
const OPTIMIZE_FIELDS = (:z, :r, :phi, :u, :v, :w, :defocus, :power)

const _CHAMBER_AIM = (:z, :r, :phi)
const _LOCAL_AIM = (:u, :v, :w)

# Default bound half-widths, in mm for z, r, phi, u, v, w and defocus (engineering defaults,
# as in the core `bounds`) and as a fraction of the start for power.
const DEFAULT_DELTAS = Dict(:z => 1.0, :r => 1.0, :phi => 1.0, :u => 1.0, :v => 1.0, :w => 1.0,
                            :defocus => 2.0, :power => 0.4)

"""
    OptimizeResult

A finished or canceled optimization, with the fields `names` (parameter names), `x0`,
`x`, `lower`, `upper`, `initial_value`, `value`, and `seconds`, and the following.

- `beams`: the optimized enabled beams, and `indices`: their beam-table positions.
- `before`, `after`: quick summaries with `modes`, `mean_flux`, `spot`, `face` (area-mean
  flux and RMS nonuniformity of a flat observed face), `clipped`, `capsule` (power
  fraction on the capsule), and `capsule_clearance` (worst case, mm).
- `evaluations`: objective evaluations, and `iterations`: completed L-BFGS-B iterations.
- `reason`: the stop reason, `:converged`, `:iterations`, `:evaluations`, or `:callback`.
- `completed`: `false` when canceled, in which case the result is the best design found
  so far.
- `applied`: set by [`accept_optimum!`](@ref), and set by an undo or redo to whether the
  table contains the optimized beams.
- `key`: the design that the optimization ran on, identified by the spot radius, foil,
  and drive scenario key, or `nothing` when unknown. A result whose key differs from
  the current design is out of date ([`optimize_stale`](@ref)), and it becomes current
  again when an undo restores that design.
"""
mutable struct OptimizeResult
    names::Vector{String}
    x0::Vector{Float64}
    x::Vector{Float64}
    lower::Vector{Float64}
    upper::Vector{Float64}
    initial_value::Float64
    value::Float64
    beams::Vector{Beam{Float64}}
    indices::Vector{Int}
    before::NamedTuple
    after::NamedTuple
    evaluations::Int
    iterations::Int
    reason::Symbol
    seconds::Float64
    completed::Bool
    applied::Bool
    key::Any
end

"""
    OptimizeState()

State of the pointing optimization. Settings: `by` (grouping, one of
[`BEAM_GROUPINGS`](@ref)), `fields` (free fields, a subset of
[`OPTIMIZE_FIELDS`](@ref)), `deltas` (bound half-widths per field: mm, or for `:power` a
fraction of the start), `objective` (one of [`OBJECTIVES`](@ref)), `weights` (mode
weight per degree `l`), `hold_drive` (keep the mean drive of the capsule or face at its start value),
`keepout`/`keepout_min` (an `ApertureKeepOut` on the LEH rims with this minimum
worst-case clearance, mm), `capsule_keepout`/`capsule_min` (a `SphereKeepOut` on the
capsule, on by default: without it the optimizer may move the inner cones onto the
capsule, which the deposition penalty barely sees), `spill` (foil objective weight on
power outside the spot), `uniformity` (face objective weight on the squared RMS
nonuniformity), `iterations` (L-BFGS-B iterations) and `max_evaluations`
(objective evaluations; a line search can take many per iteration). Job: `running`,
`evaluations`, `iteration`, `current`/`best` objective values, `started`, `status`,
and `result` (an [`OptimizeResult`](@ref)).
"""
struct OptimizeState
    by::Observable{Symbol}
    fields::Observable{Vector{Symbol}}
    deltas::Observable{Dict{Symbol,Float64}}
    objective::Observable{Symbol}
    weights::Observable{Dict{Int,Float64}}
    hold_drive::Observable{Bool}
    keepout::Observable{Bool}
    keepout_min::Observable{Float64}
    capsule_keepout::Observable{Bool}
    capsule_min::Observable{Float64}
    spill::Observable{Float64}
    uniformity::Observable{Float64}
    iterations::Observable{Int}
    max_evaluations::Observable{Int}
    running::Observable{Bool}
    evaluations::Observable{Int}
    iteration::Observable{Int}
    current::Observable{Float64}
    best::Observable{Float64}
    started::Observable{Float64}
    status::Observable{String}
    error::Observable{String}
    result::Observable{Union{Nothing,OptimizeResult}}
    cancel::Threads.Atomic{Bool}
    generation::Base.RefValue{Int}
end

OptimizeState() =
    OptimizeState(Observable(:group), Observable([:z, :r]), Observable(copy(DEFAULT_DELTAS)),
                  Observable(:legendre), Observable(Dict(1 => 1.0, 2 => 1.0, 3 => 1.0, 4 => 1.0)),
                  Observable(true), Observable(false), Observable(0.0), Observable(true),
                  Observable(0.0), Observable(0.2), Observable(1.0), Observable(100), Observable(1000),
                  Observable(false), Observable(0), Observable(0), Observable(NaN),
                  Observable(NaN), Observable(0.0), Observable(""), Observable(""),
                  Observable{Union{Nothing,OptimizeResult}}(nothing), Threads.Atomic{Bool}(false),
                  Ref(0))

"""
    set_free!(st::OptimizeState, field::Symbol, on::Bool)

Free (`true`) or fix a field (one of [`OPTIMIZE_FIELDS`](@ref)). Freeing a local aim
field (`:u`, `:v`, `:w`) fixes the chamber aim fields (`:z`, `:r`, `:phi`), and the other
way around: the aims are parameterized one way or the other.
"""
function set_free!(st::OptimizeState, field::Symbol, on::Bool)
    field in OPTIMIZE_FIELDS || throw(ArgumentError("field must be one of $OPTIMIZE_FIELDS"))
    fs = filter(!=(field), st.fields[])
    if on
        field in _LOCAL_AIM && filter!(!in(_CHAMBER_AIM), fs)
        field in _CHAMBER_AIM && filter!(!in(_LOCAL_AIM), fs)
        push!(fs, field)
    end
    _assign!(st.fields, [f for f in OPTIMIZE_FIELDS if f in fs])     # canonical order
    return st
end

# Whether the free fields parameterize the aims in their frames (`FramePointing`).
_frame_fields(fields) = any(in(_LOCAL_AIM), fields)

"""
    edit_optimize!(st::OptimizeState, key::Symbol, text) -> Bool

Edit a setting from text: a bound half-width (`:z`, `:r`, `:phi`, `:u`, `:v`, `:w`,
`:defocus`, `:power`), a mode weight (`:w1`…`:w4`), `:keepout_min`, `:capsule_min`, `:spill`, `:uniformity`,
`:iterations` or `:max_evaluations`.
A rejected value sets `error` and returns `false`.
"""
function edit_optimize!(st::OptimizeState, key::Symbol, text)
    try
        if key in OPTIMIZE_FIELDS
            v = _parse_number(text, "the $key bound"; positive = true)
            key === :power && v >= 1 && throw(ArgumentError("the power bound is a fraction below 1"))
            d = copy(st.deltas[]); d[key] = v; _assign!(st.deltas, d)
        elseif key in (:w1, :w2, :w3, :w4)
            l = parse(Int, String(key)[2:end])
            w = copy(st.weights[]); w[l] = _parse_number(text, "the weight"; nonnegative = true)
            _assign!(st.weights, w)
        elseif key === :keepout_min
            _assign!(st.keepout_min, _parse_number(text, "the keep-out clearance"))
        elseif key === :capsule_min
            _assign!(st.capsule_min, _parse_number(text, "the capsule clearance"))
        elseif key === :spill
            _assign!(st.spill, _parse_number(text, "the spill weight"; nonnegative = true))
        elseif key === :uniformity
            _assign!(st.uniformity, _parse_number(text, "the uniformity weight"; nonnegative = true))
        elseif key === :iterations
            n = round(Int, _parse_number(text, "the iteration limit"; positive = true))
            _assign!(st.iterations, n)
        elseif key === :max_evaluations
            n = round(Int, _parse_number(text, "the evaluation limit"; positive = true))
            _assign!(st.max_evaluations, n)
        else
            throw(ArgumentError("unknown optimization setting :$key"))
        end
        st.error[] = ""
        return true
    catch err
        err isa ArgumentError || rethrow()
        st.error[] = _errmsg(err)
        return false
    end
end

"""
    set_objective!(st::OptimizeState, objective::Symbol)

One of [`OBJECTIVES`](@ref).
"""
function set_objective!(st::OptimizeState, objective::Symbol)
    objective in OBJECTIVES || throw(ArgumentError("objective must be one of $OBJECTIVES"))
    _assign!(st.objective, objective)
    return st
end

# The objective settings, captured on the GUI thread when a job starts (`foil`: the
# backlighter foil of the foil objective, `active_foil`; `observed`: the sphere of the
# capsule keep-out, `observed_name`).
_objective_settings(st::OptimizeState; foil::Union{Nothing,Symbol} = nothing,
                    observed::Union{Nothing,Symbol} = nothing) =
    (; kind = st.objective[], foil, observed, weights = copy(st.weights[]), hold_drive = st.hold_drive[],
     keepout = st.keepout[], keepout_min = st.keepout_min[],
     capsule_keepout = st.capsule_keepout[], capsule_min = st.capsule_min[], spill = st.spill[],
     uniformity = st.uniformity[])

# The objective for a scenario of the enabled beams, given its start evaluation `ev0`
# (`nothing`: evaluated here at the scenario's initial parameters when the drive is held).
function _make_objective(cfg::NamedTuple, s::Scenario, ev0, spot_radius::Real)
    kind = cfg.kind
    if kind === :irradiance
        foil = cfg.foil
        _has_part(s.target, foil) || throw(ArgumentError("the foil objective needs a backlighter foil"))
        # the foil side that the start pointing lights
        e0 = something(ev0, evaluate(s, initial_parameters(s.param)))
        side = _foil_side(s.target, foil, e0.deposition.element)
        c = foil_center(s.target, foil_layer(s.target, foil; side))
        return irradiance_objective(foil; center = c, radius = spot_radius, spill = cfg.spill, side)
    end
    keepouts = Any[]
    cfg.keepout && push!(keepouts, ApertureKeepOut(s.target; minimum = cfg.keepout_min))
    if kind === :face
        s.model !== nothing && _observed_flat(s) ||
            throw(ArgumentError("the face objective needs a flat observed face in the x-ray drive"))
        e0 = something(ev0, evaluate(s, initial_parameters(s.param)))
        flux = !cfg.hold_drive ? nothing : face_mean_flux(e0)
        # The nonuniformity of the start weighs `uniformity`; an exactly uniform start
        # makes the weight absolute.
        σ0 = face_nonuniformity(e0)
        rms_scale = isfinite(σ0) && σ0 > 0 ? σ0 : nothing
        return face_flux_objective(; uniformity = cfg.uniformity, rms_scale, flux,
                                   keepout = isempty(keepouts) ? nothing : Tuple(keepouts))
    end
    s.model !== nothing && !isempty(s.observed) && !_observed_flat(s) ||
        throw(ArgumentError("capsule symmetry needs a hohlraum with a capsule"))
    modes = Tuple(l => w for (l, w) in sort(collect(cfg.weights)) if w > 0)
    isempty(modes) && throw(ArgumentError("give at least one mode a positive weight"))
    o = cfg.observed
    cfg.capsule_keepout && o !== nothing && o in component_names(s.target) && !_observed_flat(s) &&
        push!(keepouts, SphereKeepOut(s.target; spheres = (o,), minimum = cfg.capsule_min))
    keepout = isempty(keepouts) ? nothing : Tuple(keepouts)
    drive = !cfg.hold_drive ? nothing :
            mean_flux(something(ev0, evaluate(s, initial_parameters(s.param))))
    kind === :legendre &&
        return symmetry_objective(; modes, odd = 0.0, lmax = max(maximum(first, modes), 2),
                                  drive, keepout)
    return asymmetry_objective(; modes, drive, keepout)
end

# Whether an evaluation has an observed x-ray flux (checked on the scenario: reading
# `ev.flux` would compute the full flux response, which the moments do not need).
_has_flux(ev::Evaluation) = ev.scenario.model !== nothing && !isempty(ev.scenario.observed)

# Whether an evaluation has capsule modes: an observed x-ray flux on a surface that is not
# a flat face (`_observed_flat`).
_has_modes(ev::Evaluation) = _has_flux(ev) && !_observed_flat(ev.scenario)

# Capsule modes / foil spot (of foil `foil`), clipping, and the power on and clearance of
# the observed sphere (`observed`) of an evaluation, for before/after tables.
function _quick_summary(ev::Evaluation, spot_radius::Real, foil::Union{Nothing,Symbol} = nothing,
                        observed::Union{Nothing,Symbol} = nothing)
    modes = NamedTuple[]
    mean = NaN
    if _has_modes(ev)
        c = flux_ylm(ev; lmax = maximum(MODE_DEGREES))
        a = flux_moments(ev; lmax = maximum(MODE_DEGREES))
        mean = a[1]
        modes = [(; l, epsilon = mode_amplitude(c, l), legendre = a[l+1] / a[1]) for l in MODE_DEGREES]
    end
    t = ev.scenario.target
    has = observed !== nothing && observed in component_names(t) && !_observed_flat(ev.scenario)
    cap = has ? minimum(sphere_clearance(SphereKeepOut(t; spheres = (observed,)), ev.beams);
                        init = Inf) : Inf
    face = nothing
    if _has_flux(ev) && _observed_flat(ev.scenario)
        H̄ = face_mean_flux(ev)
        face = (; mean = H̄, rms = H̄ > 0 ? rms_nonuniformity(face_flux(ev), t.elem_area[ev.scenario.observed]) : NaN)
        mean = H̄
    end
    return (; modes, mean_flux = mean, spot = _spot_stats(ev, spot_radius, foil), face,
            clipped = clipped_fraction(ev), capsule = has ? power_fraction(ev, observed) : 0.0,
            capsule_clearance = cap)
end

"""
    start_optimize!(st::OptimizeState, scenario, beams, indices; spot_radius = 0.5,
                    foil = nothing, clusters = nothing, frames = nothing, key = nothing,
                    deliver = f -> f(), spawn = true)

Optimize the enabled `beams` (positions `indices` in the beam table; `scenario` is
built for the whole table) with the current settings. Runs `optimize_pointing` on a
worker with `spawn`; per-group parameters follow `clusters` (the beams' group names in
the beam table) when given, otherwise the beams' cones. With a local aim field free
(`:u`, `:v`, `:w`) the aims are a `FramePointing` in `frames`, each beam's aim frame
(chamber `Frame`s, one per beam; the chamber's when not given): a group then shares its
local aim, and moves in its frame. `foil` names the backlighter foil (a part or component
of the scenario's target) whose spot the foil objective (`:irradiance`) makes uniform and
the before/after summaries report ([`active_foil`](@ref)); `observed` the sphere of the
capsule keep-out and of the summaries' capsule power and clearance
([`observed_name`](@ref); by default the part the scenario observes). Its callback hands progress (`evaluations`, `current`, `best`,
at most every 0.1 s) to `deliver`, and so does the result. [`cancel_optimize!`](@ref)
makes the callback stop the optimization after the next objective evaluation; the
result is then the best design found so far. The result carries `key`, the design the
optimization ran on ([`OptimizeResult`](@ref)).
"""
function start_optimize!(st::OptimizeState, s::Scenario, beams::AbstractVector,
                         indices::AbstractVector{<:Integer}; spot_radius::Real = 0.5,
                         foil::Union{Nothing,Symbol} = nothing,
                         observed::Union{Nothing,Symbol} = _observed_part(s), clusters = nothing,
                         frames = nothing, key = nothing, deliver = f -> f(), spawn::Bool = true)
    st.running[] && return st
    try
        isempty(beams) && throw(ArgumentError("no beams are enabled"))
        isempty(st.fields[]) && throw(ArgumentError("free at least one field"))
        _check_grouping(beams, st.by[])
    catch err
        st.status[] = uppercasefirst(_errmsg(err))
        return st
    end
    by, fields = st.by[], Tuple(st.fields[])
    iterations, evaluations = st.iterations[], st.max_evaluations[]
    st.cancel[] = false
    st.evaluations[] = 0
    st.iteration[] = 0
    st.current[] = NaN
    st.best[] = NaN
    st.started[] = time()
    st.status[] = "Starting…"
    st.running[] = true
    gen = st.generation[]
    settings = (; deltas = copy(st.deltas[]))
    cfg = _objective_settings(st; foil, observed)
    job = function ()
        t0 = time()
        group_key = by === :group && clusters !== nothing ?
              (d = Dict(b.name => c for (b, c) in zip(beams, clusters)); b -> d[b.name]) : by
        p = _parameterization(beams, frames, group_key, by, fields)
        sub = subset(s, collect(indices); parameterization = p)
        x0 = initial_parameters(p)
        lower, upper = _bounds(p, x0, settings.deltas)
        ev0 = evaluate(sub, x0)
        before = _quick_summary(ev0, spot_radius, foil, observed)
        obj = _make_objective(cfg, sub, ev0, spot_radius)
        # called on this task after every objective evaluation; `true` stops
        reported = Ref(0.0)
        progress = function (info)
            if time() - reported[] > 0.1
                reported[] = time()
                n, it, J, b = info.evaluations, info.iteration, info.value, info.best_value
                deliver(() -> st.generation[] == gen &&
                              (st.evaluations[] = n; st.iteration[] = it; st.current[] = J;
                               st.best[] = b))
            end
            return st.cancel[]
        end
        res = optimize_pointing(sub, obj; x0, lower, upper, iterations, evaluations,
                                callback = progress)
        after = _quick_summary(evaluate(sub, res.x), spot_radius, foil, observed)
        return OptimizeResult(parameter_names(p), x0, collect(Float64, res.x), lower, upper,
                              res.initial_value, res.value,
                              Beam{Float64}[_float_beam(b) for b in res.beams],
                              collect(Int, indices), before, after, res.evaluations,
                              res.iterations, res.reason, time() - t0, res.reason !== :callback,
                              false, key)
    end
    run = function ()
        out = _try_job(job)
        # A run discarded by `clear_optimize!` leaves the cleared state unchanged.
        deliver(() -> st.generation[] == gen && _finish_optimize!(st, out))
    end
    _run_job(run, spawn)
    return st
end

# Return the parameterization of the free fields: a `FramePointing` in the beam frames
# when a local aim field is free, or a `GroupPointing` (z mirrored per cone) otherwise.
function _parameterization(beams, frames, key, by::Symbol, fields)
    # (a quad's beams share one aim point: `unit = :quad`)
    _frame_fields(fields) || return GroupPointing(beams; by = key, fields, mirror = _mirror(by), unit = :quad)
    fr = frames === nothing ? CHAMBER : collect(Frame, frames)
    return FramePointing(beams, fr; by = key, fields)
end

_bounds(p::GroupPointing, x0, d) =
    bounds(p, x0; z = d[:z], r = d[:r], phi = d[:phi], defocus = d[:defocus], power = d[:power])
_bounds(p::FramePointing, x0, d) =
    bounds(p, x0; u = d[:u], v = d[:v], w = d[:w], defocus = d[:defocus], power = d[:power])

function _finish_optimize!(st::OptimizeState, out)
    if out.err === nothing
        v = out.value
        st.result[] = v
        st.evaluations[] = v.evaluations
        st.best[] = v.value
        how = v.reason === :converged ? "Converged" :
              v.reason === :iterations ? "Reached the iteration limit" :
              v.reason === :evaluations ? "Reached the evaluation limit; kept the best design" :
              "Canceled; kept the best design found"
        st.status[] = how * @sprintf(": objective %s → %s in %s, %s, %s", _sig_or_dash(v.initial_value),
                                     _sig_or_dash(v.value), counted(v.iterations, "iteration"),
                                     counted(v.evaluations, "evaluation"), _seconds(v.seconds))
    else
        st.status[] = "Failed: " * _errmsg(out.err)
    end
    st.running[] = false
    return st
end

"""
    cancel_optimize!(st::OptimizeState)

Stop the optimization after the objective evaluation in progress (the
`optimize_pointing` callback returns `true`); the best design found so far becomes
the result.
"""
cancel_optimize!(st::OptimizeState) = (st.cancel[] = true; st)

"""
    clear_optimize!(st::OptimizeState)

Forget the result and progress of the last optimization (a new or reopened target); a
run in progress stops and its result is discarded. The settings stay.
"""
function clear_optimize!(st::OptimizeState)
    st.generation[] += 1
    st.running[] && (st.cancel[] = true; st.running[] = false)
    st.evaluations[] = 0
    st.iteration[] = 0
    st.current[] = NaN
    st.best[] = NaN
    st.status[] = ""
    st.result[] === nothing || (st.result[] = nothing)
    return st
end

"""
    optimize_progress(st::OptimizeState) -> String

Return the progress text of a running optimization: the iteration, evaluation count, and
latest and best objective values. Return the status text when no optimization is running.
The status bar shows the elapsed time.
"""
function optimize_progress(st::OptimizeState)
    st.running[] || return st.status[]
    n = st.evaluations[]
    n == 0 && return "Setting up…"
    return @sprintf("Iteration %d of %d, %d of %d evaluations, objective %s (best %s)",
                    st.iteration[], st.iterations[], n, st.max_evaluations[], _sig_or_dash(st.current[]),
                    _sig_or_dash(st.best[]))
end

"""
    parameter_rows(res::OptimizeResult) -> Vector{NamedTuple}

Rows `(; name, start, optimized, lower, upper, at_bound)` of an optimization's
parameters (mm, or TW per beam for power); `at_bound` flags a parameter within 0.1%
of the bound range from a bound.
"""
function parameter_rows(res::OptimizeResult)
    return map(eachindex(res.names)) do i
        lo, hi, x = res.lower[i], res.upper[i], res.x[i]
        tol = 1e-3 * max(hi - lo, eps())
        (; name = res.names[i], start = res.x0[i], optimized = x, lower = lo, upper = hi,
         at_bound = x - lo < tol || hi - x < tol)
    end
end
