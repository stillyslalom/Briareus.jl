# Compare the wall closure of `drive_history` with `AblatingWall` in the full model of a
# shot. The walls with the laser-heated gold corona are free, behind the helium fill
# without electron conduction (the tamper), behind the fill with conduction at the flux
# limiter `f` (0.15 by default), and behind the fill with the ablator exhaust of the
# default `RocketModel` at the same limiter. One more wall has the fill and conduction
# without the corona. Dante 1 and the HYDRA capsule temperature are checks; nothing is
# fitted to them.
# julia --project=. -t 8 dev/hohlraum/ablating.jl [shot [fill_mg_cc [f]]]
module Ablating

using Briareus, Printf, Test

module Setup
const id = get(Base.ARGS, 1, "n221204")
id in ("n221204", "n191118", "n210601") || error("unknown shot")
const ARGS = ["0.8", "0.4", "setup", id == "n221204" ? "calibrated" : "iraum", "x", id, "dt=0.25"]
include(joinpath(@__DIR__, "../../examples/n221204.jl"))
end

function study(; fill = length(ARGS) > 1 ? parse(Float64, ARGS[2]) : 0.3,
               f = length(ARGS) > 2 ? parse(Float64, ARGS[3]) : 0.15)
    S = Setup
    kf = Keyframes(moving_hohlraum(S.motion; radius = S.R0, S.geometry..., leh_closure = S.lip, S.shrink...),
                   S.keyframes, S.beams)
    t0 = model_at(kf, first(S.times)).target
    cap = elements(t0, :capsule)
    function record(sol)
        d = dante(S.d1, sol)
        t = sol.model.target
        Tc = radiation_temperature(sum(sol.H[e] * t.elem_area[e] for e in cap) / sum(t.elem_area[e] for e in cap))
        return (; dante = d.Tr, open = d.Tr_open, capsule = Tc)
    end
    variants = [("closure", nothing), ("free", AblatingWall()), ("tamper", AblatingWall(; fill, flux_limiter = 0)),
                ("cold", AblatingWall(; fill, flux_limiter = f, corona = false)),
                ("gas", AblatingWall(; fill, flux_limiter = f)),
                ("exhaust", AblatingWall(; fill, flux_limiter = f, exhaust = RocketModel()))]
    runs = map(variants) do (name, ablating)
        t = @elapsed h = drive_history(kf, S.beams_at, S.times; lpi = S.full_lpi, mband = nothing, record, ablating)
        b = energy_budget(h)
        @printf("%s: %.0f s, coupled %.1f kJ, gas %.1f kJ, wall absorbed %.1f kJ\n", name, t, b.coupled, b.gas,
                sum(v for (k, v) in b.absorbed if k !== :capsule; init = 0.0))
        flush(stdout)
        (; name, h, b)
    end
    println("shot=$(S.shot) fill=$fill mg/cc flux limiter=$f")
    println("columns per variant: Dante 1 over the initial area, over the open area, capsule Tr (eV); ",
            "then for the free wall the blow-off kinetic energy and corona heat (kJ); then for the ",
            "gas and exhaust variants the blow-off kinetic energy, gas or exhaust energy, conducted ",
            "energy, corona heat, and laser energy deposited in the corona (kJ), gas and corona ",
            "temperatures (eV), and gas power (TW)")
    println("ns,laser,measured," * join(first.(variants), ",") * ",kinetic_free,corona_free" *
            ",kinetic_gas,gas_kJ,conducted_kJ,corona_kJ,deposited_kJ,gas_eV,corona_eV,gas_TW" *
            ",kinetic_ex,exhaust_kJ,conducted_ex,corona_ex,deposited_ex,gas_eV_ex,corona_eV_ex,gas_TW_ex")
    free, gas, ex = runs[2].h, runs[5].h, runs[6].h
    for (k, τ) in enumerate(runs[1].h.time)
        τ >= 4.0 || continue
        i = argmin(abs.(S.measured.t .- τ))
        data = abs(S.measured.t[i] - τ) < 1e-6 ? S.measured.dante1[i] : NaN
        @printf("%.2f,%.1f,%.1f", τ, S.measured.power[i], data)
        for r in runs
            x = r.h.record[k]
            @printf(",%.1f/%.1f/%.1f", x.dante, x.open, x.capsule)
        end
        @printf(",%.0f,%.0f", free.ablating.kinetic[k], free.ablating.corona[k])
        for (h, stored) in ((gas, gas.ablating.gas), (ex, ex.ablating.exhaust))
            a = h.ablating
            @printf(",%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.1f", a.kinetic[k], stored[k], a.conducted[k], a.corona[k],
                    a.corona_deposited[k], a.gas_temperature[k], a.corona_temperature[k], h.gas[k])
        end
        println()
    end
    @testset "Ablating walls on $(S.shot)" begin
        for r in runs
            b = r.b
            total = b.backscattered + b.unabsorbed + b.gas + sum(values(b.heating)) + sum(values(b.escaped)) +
                    sum(values(b.transmitted); init = 0.0) + b.lost
            @test total ≈ b.setup rtol = 1e-6
        end
        @test runs[2].b.gas == 0 && all(r -> r.b.gas > 0, runs[3:6])
        @test ex.ablating.exhaust_injected[end] > 0 && gas.ablating.corona_deposited[end] > 0
        @test runs[4].h.ablating.corona_deposited[end] == 0
        @test all(r -> all(x -> isfinite(x.dante) && isfinite(x.capsule), r.h.record), runs)
    end
    return runs
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
