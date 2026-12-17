# Find the extra x-ray source that makes the synthetic Dante 1 equal the measured one.
# julia --project=. -t 8 dev/hohlraum/source_audit.jl [shot]
# The source is uniform on the cylindrical wall. One history matches Dante over the
# initial aperture area, and a second history matches it over the open area.
module SourceAudit

using Briareus, LinearAlgebra, Printf, Test
include("wall.jl")
const W = WallComparison

module Setup
const id = get(Base.ARGS, 1, "n221204")
id in ("n221204", "n191118", "n210601") || error("unknown shot")
const ARGS = ["0.8", "0.4", "setup", id == "n221204" ? "calibrated" : "joint", "x", id, "dt=0.25"]
include(joinpath(@__DIR__, "../../examples/n221204.jl"))
end

function closures(t)
    wall = Dict{Int,W.Closure}()
    for e in 1:nelements(t)
        m = Briareus.element_material(t, e).albedo
        m isa WallLossAlbedo && !Briareus.is_aperture(t, e) && (wall[e] = W.Closure(m))
    end
    return wall
end

# Solve the gray balance of one step with the source S (TW/mm² per element). The wall
# histories advance only with `commit`, so trial sources leave them unchanged.
function balance(wall, sol, S; commit = false)
    m, time = sol.model, sol.time
    t = m.target
    n = nelements(t)
    state = Briareus._StepState(fill(NaN, n), Vector{Union{Nothing,Briareus._WallHistory}}(nothing, n))
    hist = Dict(e => W.history(c, time) for (e, c) in wall)
    H, B = copy(sol.H), sol.B
    for it in 1:200
        α, _, tr, E = Briareus._albedos(t, time, H, state)
        rhs = copy(S)
        isnothing(E) || (rhs .+= E)
        for (e, c) in wall
            α[e], Ee, _ = Briareus._wall_split(c.m, hist[e], radiation_temperature(H[e]))
            rhs[e] += Ee
        end
        B = Briareus._iterate_solve(m, α, rhs, B)
        next = m.F * B
        residual = maximum(abs.(next .- H)) / maximum(next)
        if residual < 2e-6
            if commit
                for (e, c) in wall
                    W.advance!(c, hist[e], time, radiation_temperature(next[e]))
                end
            end
            return (; B, H = next, tr)
        end
        H = it < 8 ? next : (H + next) / 2
    end
    error("no convergence at $time ns")
end

function study()
    S = Setup
    kf = Keyframes(moving_hohlraum(S.motion; radius = S.R0, S.geometry..., leh_closure = S.lip, S.shrink...),
                   S.keyframes, S.beams)
    t0 = model_at(kf, first(S.times)).target
    side, cap = elements(t0, :wall), elements(t0, :capsule)
    walls = (closures(t0), closures(t0))
    energy = [0.0, 0.0]
    last = Ref(NaN)
    println("shot=$(S.shot)")
    println("ns,laser,measured,base,base_open,converted_TW,extra_TW,extra_kJ,capsule_eV,",
            "extra_open_TW,extra_open_kJ,capsule_open_eV")
    rows = []
    function record(sol)
        time, t = sol.time, sol.model.target
        @assert sol.converged
        area = t.elem_area
        base = dante(S.d1, sol)
        fp = Briareus._footprint(S.d1, t)
        i = argmin(abs.(S.measured.t .- time))
        data = abs(S.measured.t[i] - time) < 1e-6 ? S.measured.dante1[i] : NaN
        Aside = sum(area[e] for e in side)
        source(Δ) = (s = copy(sol.converted); s[side] .+= Δ / Aside; s)
        Tr(r) = radiation_temperature(π * Briareus._los_intensity(fp, r.B, r.tr) / (base.area * base.cos))
        converted = dot(sol.converted, area)
        dt = isnan(last[]) ? 0.0 : time - last[]
        last[] = time
        matched = time >= 4.0 && isfinite(data)
        out = map(1:2) do k
            scale = k == 1 ? 1.0 : base.Tr_open / base.Tr
            Δ, miss = 0.0, 0.0
            if matched
                g(Δ) = Tr(balance(walls[k], sol, source(Δ))) * scale - data
                # Secant iteration from the unchanged source.
                a, fa = 0.0, g(0.0)
                b = (fa > 0 ? -1 : 1) * max(0.2converted, 20.0)
                fb = g(b)
                for _ in 1:40
                    abs(fb) < 0.02 && break
                    c = b - fb * (b - a) / (fb - fa)
                    a, fa = b, fb
                    b = max(c, -0.95converted)
                    fb = g(b)
                end
                Δ, miss = b, fb
            end
            r = balance(walls[k], sol, source(Δ); commit = true)
            energy[k] += Δ * dt
            Tc = radiation_temperature(sum(r.H[e] * area[e] for e in cap) / sum(area[e] for e in cap))
            (; Δ, E = energy[k], Tc, miss)
        end
        if matched
            @printf("%.2f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f\n", time, S.measured.power[i], data,
                    base.Tr, base.Tr_open, converted, out[1].Δ, out[1].E, out[1].Tc, out[2].Δ, out[2].E, out[2].Tc)
            flush(stdout)
            push!(rows, (; time, converted, laser = S.measured.power[i], out))
        end
        return nothing
    end
    drive_history(kf, S.beams_at, S.times; lpi = S.full_lpi, mband = nothing, record)
    @test all(r -> all(o -> abs(o.miss) < 0.05, r.out), rows)
    return rows
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
