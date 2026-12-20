# Model settings are immutable so a running history uses the settings at launch.
function _set_time_models!(tm::TimeState, edits, base = tm.models[])
    m = base
    for (key, value) in pairs(edits)
        k = Symbol(key)
        haskey(base, k) || throw(ArgumentError("Unknown history setting $key"))
        x = if base[k] isa Bool
            Bool(value)
        else
            label = (; multiplier = "CBET gain multiplier", fill = "Gas fill",
                     mass = "Shell mass", fuel_mass = "Fuel mass")[k]
            _parse_number(value, label; positive = k !== :fuel_mass, nonnegative = k === :fuel_mass)
        end
        m = merge(m, (; k => x))
    end
    m.fuel_mass < m.mass || throw(ArgumentError("Fuel mass must be less than total shell mass"))
    _assign!(tm.models, m)
end

# Record the change at the CBET stage, before bubble absorption redistributes power.
# A trial step that the solver repeats replaces the previous sample at the same time.
struct _RecordedCBET <: LaserPlasmaModel
    model::CBET
    changes::Dict{Float64,Vector{Float64}}
end

function Briareus.apply_lpi(c::_RecordedCBET, beams, t)
    out = apply_lpi(c.model, beams, t)
    all(b -> isfinite(b.power) && b.power >= 0, out) ||
        throw(ArgumentError("CBET returned invalid beam powers. Check the gain multiplier and pulse powers."))
    c.changes[t] = [b.power - a.power for (a, b) in zip(beams, out)]
    return out
end

# A disabled beam or an all-zero pulse cannot launch a bubble or receive absorbed
# power. The time origin is the first positive outer-cone sample in the pulse data.
function _bubble_picket(src, beams, enabled)
    key = Briareus.GUIAPI.beam_key(src.by)
    picket = Dict{String,Float64}()
    turn_on = Inf
    inner = false
    for (b, on) in zip(beams, enabled)
        p = src.kind === :table ? src.table[key(b)] : src.shape
        i = on && (src.kind === :table || b.power > 0) ? findfirst(>(0), p.p) : nothing
        picket[b.name] = Float64(i !== nothing)
        i === nothing && continue
        b.group in (:outer44, :outer50) && (turn_on = min(turn_on, p.t[i]))
        b.group in (:inner23, :inner30) && (inner = true)
    end
    isfinite(turn_on) && inner || throw(ArgumentError("Fire NIF inner and outer cones for the wall bubble"))
    return (; turn_on, picket)
end

function _history_models(sess, beams, enabled, times, src)
    m = sess.time.models[]
    m.cbet || m.bubble || m.rocket || return nothing
    s = sess.drive.scenario[]
    capsule = isempty(s.observed) ? nothing : s.target.components[s.target.elem_comp[first(s.observed)]].surface
    if m.rocket || m.bubble
        capsule isa SphereSurface || throw(ArgumentError("Select a spherical observed capsule for the bubble or rocket model"))
        m.rocket && length(times) < 2 && throw(ArgumentError("The rocket model requires at least two history steps"))
    end
    cbet = bubble = nothing
    if m.cbet || m.bubble
        vs = filter(v -> any(c -> c.part === v.name, s.target.components), _cavity_volumes(sess.target))
        length(vs) == 1 || throw(ArgumentError("CBET and bubble absorption require a single hohlraum part in the drive"))
        v = only(vs)
        norm(v.frame.origin) < 1e-9 && norm(v.frame.R[:, 3] - CHAMBER.R[:, 3]) < 1e-9 ||
            throw(ArgumentError("Center the hohlraum at TCC along the chamber z axis for CBET or bubble absorption"))
        if m.cbet
            any(b -> abs(b.port[3]) < 1e-9, beams) &&
                throw(ArgumentError("CBET requires beams that cross an entrance plane"))
            cbet = _RecordedCBET(CBET(; leh_z = v.length / 2, multiplier = m.multiplier), Dict())
        end
        if m.bubble
            v.profile === nothing || throw(ArgumentError("Use a cylindrical hohlraum for the wall bubble"))
            norm(capsule.center) < 1e-9 || throw(ArgumentError("Center the capsule at TCC for the wall bubble"))
            (; turn_on, picket) = _bubble_picket(src, beams, enabled)
            bubble = BubbleAbsorption(; radius = v.radius, capsule_radius = capsule.radius,
                                      ridge_components = (piece_name(v.name, :wall),), fill = m.fill,
                                      turn_on, picket)
        end
    end
    lpi = cbet === nothing ? bubble : bubble === nothing ? cbet : (cbet, bubble)
    return (; m, capsule, lpi, cbet, bubble)
end

function _model_samples(inputs, h, beams)
    (; m, capsule, cbet, bubble) = inputs
    if cbet !== nothing
        delta = reduce(hcat, [cbet.changes[t] for t in h.time])
        groups = unique(b.group for b in beams)
        changes = [g => vec(sum(delta[findall(b -> b.group === g, beams), :]; dims = 1)) for g in groups]
        gained = vec(sum(x -> max(0.0, x), delta; dims = 1))
        cbet = (; delta, changes, gained, peak = maximum(abs, delta), z = cbet.model.leh_z)
    end
    if bubble !== nothing
        # The thin planes are stationary. At launch the core returns their heights
        # without integrating the spot rays a second time.
        z = bubble_fractions(bubble, beams, bubble.launch).footprint_z
        bubble = (; z, radius = bubble.radius, depth = bubble_depth.(Ref(bubble), h.time),
                  transmission = bubble_transmission.(Ref(bubble), h.time))
    end
    rocket = nothing
    if m.rocket
        r = rocket_implosion(h; radius = capsule.radius, mass = m.mass, fuel_mass = m.fuel_mass)
        # The solver may terminate between history steps at burnthrough or minimum radius.
        speed = PulseShape(r.time, r.velocity)
        valid(t) = t <= last(r.time) || isapprox(t, last(r.time); atol = 1e-12, rtol = 0)
        radius = [valid(t) ? r.r0 * radius_fraction(r, t) : NaN for t in h.time]
        velocity = [valid(t) ? speed(min(t, last(r.time))) : NaN for t in h.time]
        rocket = (; center = capsule.center, radius, velocity, stop = last(r.time))
    end
    return (; cbet, bubble, rocket)
end

# Both views center each segment on the entrance plane and scale its length by
# the largest absolute change over all beams and times.
function _cbet_segments(draw, beams, cbet, k)
    (cbet === nothing || iszero(cbet.peak)) && return
    for (b, change) in zip(beams, view(cbet.delta, :, k))
        iszero(change) && continue
        d = direction(b)
        z = copysign(cbet.z, b.port[3])
        p = b.aim + ((z - b.aim[3]) / d[3]) * d
        half = (0.25 * cbet.z * abs(change) / cbet.peak) * d
        draw(p - half, p + half, change)
    end
end

function _model_chart(chart, h, stale, cursor, none)
    title = TIME_CHART_LABELS[chart]
    data = h === nothing ? nothing : h.models[chart]
    data === nothing && return none(title, "Enable $title in the Time tab and run the history.")
    t = h.time
    if chart === :cbet
        series = [_series(g, t, y, group_color(i)) for (i, (g, y)) in enumerate(data.changes)]
        left = (; label = "Power change (TW)", series)
        right = nothing
        title = "CBET power change by cone"
    elseif chart === :bubble
        left = (; label = "Depth (mm)", series = [_series("Depth", t, data.depth, "#0072B2")])
        right = (; label = "Transmission (%)",
                 series = [_series("Transmission", t, 100 .* data.transmission, "#D55E00"; style = :dash)])
    else
        left = (; label = "Radius (mm)", series = [_series("Ablation front", t, data.radius, "#0072B2")])
        right = (; label = "Speed (km/s)",
                 series = [_series("Inward speed", t, data.velocity, "#D55E00"; style = :dash)])
    end
    legend = _key.(left.series)
    right === nothing || append!(legend, _key.(right.series))
    return (; chart, title = title * stale, xlabel = "t (ns)", left, right, legend, cursor, empty = "")
end
