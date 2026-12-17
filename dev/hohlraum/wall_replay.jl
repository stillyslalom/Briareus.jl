# Replace the wall closure in the full model with the one-dimensional ablating wall.
# julia --project=. -t 8 dev/hohlraum/wall_replay.jl [shot [d_mm ...]]
# Each d is a distance from the initial wall surface at which the blow-off stops.
module WallReplay

using Briareus, LinearAlgebra, Printf, Test
include("blowoff.jl")
const W = Blowoff.W

module Setup
const id = get(Base.ARGS, 1, "n221204")
id in ("n221204", "n191118", "n210601") || error("unknown shot")
const ARGS = ["0.8", "0.4", "setup", id == "n221204" ? "calibrated" : "joint", "x", id, "dt=0.25"]
include(joinpath(@__DIR__, "../../examples/n221204.jl"))
end

wall_elements(t) = [e for e in 1:nelements(t) if Briareus.element_material(t, e).albedo isa WallLossAlbedo &&
                    !Briareus.is_aperture(t, e)]

# The closure variants store one history per wall element, as `drive_history` does.
# With `law`, the gold loss follows E = K T^a t^b and the material factors are unchanged.
struct ClosureWall
    name::String
    wall::Dict{Int,W.Closure}
end

function ClosureWall(name, t, law = nothing)
    wall = Dict{Int,W.Closure}()
    for e in wall_elements(t)
        m = Briareus.element_material(t, e).albedo
        law === nothing ||
            (m = WallLossAlbedo(; coefficient = law.b * law.K / W.σ1, temperature_exponent = law.a - 4,
                                time_exponent = law.b - 1, m.reference_temperature, m.t0, m.range, m.factor,
                                m.factor_exponent, m.factor_temperature, m.liner, m.front, m.release))
        wall[e] = W.Closure(m)
    end
    return ClosureWall(name, wall)
end

# Re-solve the gray balance of one step at fixed laser deposition.
function balance!(x::ClosureWall, sol)
    m, time = sol.model, sol.time
    t = m.target
    n = nelements(t)
    state = Briareus._StepState(fill(NaN, n), Vector{Union{Nothing,Briareus._WallHistory}}(nothing, n))
    hist = Dict(e => W.history(c, time) for (e, c) in x.wall)
    H, B = copy(sol.H), sol.B
    for it in 1:80
        α, _, tr, E = Briareus._albedos(t, time, H, state)
        rhs = copy(sol.converted)
        isnothing(E) || (rhs .+= E)
        absorbed = 0.0
        for (e, c) in x.wall
            α[e], Ee, _ = Briareus._wall_split(c.m, hist[e], radiation_temperature(H[e]))
            rhs[e] += Ee
            absorbed += ((1 - α[e]) * H[e] - Ee) * t.elem_area[e]
        end
        B = Briareus._iterate_solve(m, α, rhs, B)
        next = m.F * B
        residual = maximum(abs.(next .- H)) / maximum(next)
        if residual < 2e-6
            for (e, c) in x.wall
                W.advance!(c, hist[e], time, radiation_temperature(next[e]))
            end
            return (; B, H = next, tr, absorbed, kinetic = NaN)
        end
        H = it < 8 ? next : (H + next) / 2
    end
    error("$(x.name) did not converge at $time ns")
end

# One ablating wall represents each band of wall elements. The band temperature is the
# area mean of the incident flux, and the blow-off stops d cm from the initial surface.
mutable struct HydroWall
    name::String
    d::Float64
    bands::Vector{Vector{Int}}
    walls::Vector{W.Wall}
    T::Vector{Float64}
    lined::Vector{Bool}
    time::Float64
end

# Group the sidewall by 0.8 mm axial bands and each end wall by 0.8 mm radial bands.
function bands(t)
    es = wall_elements(t)
    Rmax = maximum(hypot(t.elem_centroid[e][1], t.elem_centroid[e][2]) for e in es)
    groups = Dict{NTuple{3,Int},Vector{Int}}()
    for e in es
        c = t.elem_centroid[e]
        R = hypot(c[1], c[2])
        key = R > 0.97Rmax ? (1, floor(Int, c[3] / 0.8), 0) : (2, c[3] > 0 ? 1 : -1, round(Int, R / 0.8))
        push!(get!(groups, key, Int[]), e)
    end
    return [groups[k] for k in sort(collect(keys(groups)))]
end

function HydroWall(name, t, d)
    b = bands(t)
    return HydroWall(name, d, b, [W.Wall() for _ in b], zeros(length(b)), trues(length(b)), NaN)
end

function balance!(x::HydroWall, sol)
    m, time = sol.model, sol.time
    t = m.target
    n, area = nelements(t), t.elem_area
    state = Briareus._StepState(fill(NaN, n), Vector{Union{Nothing,Briareus._WallHistory}}(nothing, n))
    nb = length(x.bands)
    mean_temperature(H) = [max(0.03, (sum(H[e] * area[e] for e in g) / sum(area[e] for e in g) / SIGMA_SB)^0.25 / 100)
                           for g in x.bands]
    mats = [Briareus.element_material(t, first(g)).albedo for g in x.bands]
    # The wall loses like gold until the heated mass exceeds the liner.
    ratio(j, T) = x.lined[j] ? 1.0 : mats[j].factor * (100T / mats[j].factor_temperature)^mats[j].factor_exponent
    H, B = copy(sol.H), sol.B
    Tb = mean_temperature(H)
    start = isnan(x.time)
    t0 = start ? 0.0 : x.time
    F0, F1, walls = zeros(nb), zeros(nb), Vector{W.Wall}(undef, nb)
    for outer in 1:20
        Threads.@threads for k in 1:2nb
            j, hi = (k + 1) ÷ 2, iseven(k)
            T1 = Tb[j] * (hi ? 1.02 : 1.0)
            w, F = Blowoff.advance(x.walls[j], start ? T1 : x.T[j], T1, t0, time, x.d)
            hi ? (F1[j] = F) : (F0[j] = F; walls[j] = w)
        end
        # The absorbed flux of an element is linear in its incident flux H near the band
        # state, A0 + a1 (H − Hb) in TW/mm². The element then has albedo 1 − a1 and the
        # source −(A0 − a1 Hb). The outer loop moves the band state to the solution.
        Hb = SIGMA_SB .* (100 .* Tb) .^ 4
        A0 = [10 * F0[j] * ratio(j, Tb[j]) for j in 1:nb]
        a1 = [clamp((10 * F1[j] * ratio(j, 1.02Tb[j]) - A0[j]) / (Hb[j] * (1.02^4 - 1)), 0.0, 0.98) for j in 1:nb]
        tr, absorbed, ok = nothing, 0.0, false
        for inner in 1:120
            α, _, tr, E = Briareus._albedos(t, time, H, state)
            rhs = copy(sol.converted)
            isnothing(E) || (rhs .+= E)
            absorbed = 0.0
            for (j, g) in enumerate(x.bands), e in g
                α[e] = 1 - a1[j]
                rhs[e] -= A0[j] - a1[j] * Hb[j]
                absorbed += (A0[j] + a1[j] * (H[e] - Hb[j])) * area[e]
            end
            B = Briareus._iterate_solve(m, α, rhs, B)
            next = m.F * B
            residual = maximum(abs.(next .- H)) / maximum(next)
            H = inner < 8 ? next : (H + next) / 2
            residual < 2e-6 && (ok = true; break)
        end
        ok || error("$(x.name): radiosity did not converge at $time ns")
        Tn = mean_temperature(H)
        if maximum(abs.(Tn .- Tb) ./ Tb) < 3e-5
            x.walls, x.T, x.time = walls, Tb, time
            for (j, w) in enumerate(walls)
                x.lined[j] = sum(w.dm[i] for i in eachindex(w.dm) if w.T[i] > 0.25; init = 0.0) < mats[j].liner
            end
            # MJ/cm² times mm² gives 10 kJ.
            kinetic = 10 * sum(Blowoff.kinetic(walls[j]) * sum(area[e] for e in x.bands[j]) for j in 1:nb)
            return (; B, H, tr, absorbed, kinetic)
        end
        Tb = Tn
    end
    error("$(x.name): wall did not converge at $time ns")
end

function study(; distances = length(ARGS) > 1 ? parse.(Float64, ARGS[2:end]) : [Inf, 0.86, 0.6, 0.45])
    S = Setup
    kf = Keyframes(moving_hohlraum(S.motion; radius = S.R0, S.geometry..., leh_closure = S.lip, S.shrink...),
                   S.keyframes, S.beams)
    t0 = model_at(kf, first(S.times)).target
    fit = W.calibrate()
    variants = Any[ClosureWall("closure", t0), ClosureWall("matched", t0, fit),
                   [HydroWall(isinf(d) ? "free" : @sprintf("stop_%.2f", d), t0, d / 10) for d in distances]...]
    cap = elements(t0, :capsule)
    println("shot=$(S.shot) wall_elements=$(length(wall_elements(t0))) bands=$(length(bands(t0)))")
    println("columns per variant: Dante 1 over the initial area, over the open area, capsule Tr (eV), ",
            "wall net power (TW), blow-off kinetic energy (kJ)")
    println("ns,laser,measured,base,base_open," * join([v.name for v in variants], ","))
    rows = []
    function record(sol)
        time, t = sol.time, sol.model.target
        @assert sol.converged
        base = dante(S.d1, sol)
        fp = Briareus._footprint(S.d1, t)
        out = map(variants) do v
            r = balance!(v, sol)
            Tr = radiation_temperature(π * Briareus._los_intensity(fp, r.B, r.tr) / (base.area * base.cos))
            Tc = radiation_temperature(sum(r.H[e] * t.elem_area[e] for e in cap) / sum(t.elem_area[e] for e in cap))
            (; Tr, open = Tr * base.Tr_open / base.Tr, Tc, r.absorbed, r.kinetic)
        end
        i = argmin(abs.(S.measured.t .- time))
        data = abs(S.measured.t[i] - time) < 1e-6 ? S.measured.dante1[i] : NaN
        if time >= 4.0
            @printf("%.2f,%.1f,%.1f,%.1f,%.1f", time, S.measured.power[i], data, base.Tr, base.Tr_open)
            for o in out
                @printf(",%.1f/%.1f/%.1f/%.0f/%.0f", o.Tr, o.open, o.Tc, o.absorbed, o.kinetic)
            end
            println()
            flush(stdout)
        end
        push!(rows, (; time, data, base = base.Tr, out))
        return nothing
    end
    drive_history(kf, S.beams_at, S.times; lpi = S.full_lpi, mband = nothing, record)
    err = maximum(abs(r.base - first(r.out).Tr) for r in rows)
    @printf("max replay error %.6f eV\n", err)
    @test err < 0.1
    @test all(r -> all(o -> isfinite(o.Tr) && isfinite(o.Tc), r.out), rows)
    return rows
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
