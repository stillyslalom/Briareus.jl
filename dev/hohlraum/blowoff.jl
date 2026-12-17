# Compare the wall closure with the one-dimensional ablating wall after a foot, and stop
# the blow-off at a rigid boundary. Temperatures are in units of 100 eV, times in ns,
# and energies in MJ/cm². Run from the repository root with
# julia --project=. -t 8 dev/hohlraum/blowoff.jl
module Blowoff

using Printf, Test
include("wall.jl")
const W = WallComparison

# Repeat the `hydro!` step with the surface node stopped at x = −d (cm). The boundary is
# rigid and does no work, so the wall energy still equals the absorbed energy.
function step!(w, dt, d)
    n = length(w.dm)
    Pt = [W.r_eos * w.e[i] / w.V[i] +
          (w.u[i+1] < w.u[i] ? 2.0 * (w.u[i+1] - w.u[i])^2 / w.V[i] / W.c2 : 0.0) for i in 1:n]
    for j in 1:n
        mj = j == 1 ? w.dm[1] / 2 : (w.dm[j-1] + w.dm[j]) / 2
        w.u[j] -= W.c2 * (Pt[j] - (j == 1 ? 0.0 : Pt[j-1])) / mj * dt
    end
    w.x[1] + w.u[1] * dt <= -d && (w.u[1] = (-d - w.x[1]) / dt)
    w.x .+= w.u .* dt
    w.x[1] <= -d + 1e-14 && (w.u[1] = 0.0)
    for i in 1:n
        Vn = (w.x[i+1] - w.x[i]) / w.dm[i]
        w.e[i] -= Pt[i] * (Vn - w.V[i])
        w.V[i] = Vn
        w.T[i] = W.Te(w.e[i], Vn)
    end
end

# Advance a copy of the wall from t0 to t1 while the incident temperature changes
# linearly from T0 to T1. Return the wall and the net flux into gold at t1.
function advance(w0, T0, T1, t0, t1, d)
    w = copy(w0)
    t, F = t0, 0.0
    while t1 - t > 1e-12
        dt = min(0.002, W.hydro_dt(w), t1 - t)
        step!(w, dt, d)
        F = W.rad!(w, T0 + (T1 - T0) * (t + dt - t0) / (t1 - t0), dt)
        t += dt
    end
    return w, F
end

kinetic(w) = sum(((w.u[i] + w.u[i+1]) / 2)^2 / (2W.c2) * w.dm[i] for i in eachindex(w.dm))
internal(w) = sum(w.dm .* (w.e .- W.eT(0.02, 1 / 19.3)))

# Return the distance (cm) from the initial surface to Rosseland optical depth 1,
# counted from the blow-off side.
function emission_depth(w)
    τ = 0.0
    for i in eachindex(w.dm)
        τ += W.κR(w.T[i], w.V[i]) * w.dm[i]
        τ > 1 && return -(w.x[i] + w.x[i+1]) / 2
    end
    return NaN
end

# Integrate the wall under the incident temperature T(t) and sample it at `times`.
# `zoning` passes keywords to `Wall`, and `limiter = false` removes the flux limiter.
function trace(T, times; d = Inf, zoning = (;), limiter = true)
    w = W.Wall(; zoning...)
    t = E = 0.0
    return map(collect(times)) do stop
        F = 0.0
        while stop - t > 1e-12
            dt = min(0.002, W.hydro_dt(w), stop - t)
            step!(w, dt, d)
            F = W.rad!(w, T(t + dt), dt; limiter)
            E += dt * F
            t += dt
        end
        (; t = stop, loss = F / (W.σ1 * T(stop)^4), E, internal = internal(w), kinetic = kinetic(w),
         depth = emission_depth(w), edge = -w.x[1])
    end
end

# The incident temperature rises linearly from the foot value to 300 eV between 4 and 5 ns.
drive(foot) = t -> foot + (3 - foot) * clamp(t - 4, 0, 1)
const feet = (("no foot", 0.02), ("100 eV foot", 1.0), ("170 eV foot", 1.7))
const stops = (Inf, 0.2, 0.086, 0.06, 0.045)      # cm
const samples = (5.5, 6.0, 7.0, 7.5, 8.0, 8.5, 9.0)

function study()
    fit = W.calibrate()
    grid = 0.025:0.025:9.0
    index(t) = findfirst(x -> abs(x - t) < 1e-9, grid)
    histories = [trace(drive(foot), samples) for (_, foot) in feet]
    println("closure loss divided by reference loss")
    println("case," * join(samples, ","))
    for ((label, foot), rows) in zip(feet, histories)
        T = drive(foot)
        F = W.current_flux(T, grid, fit)
        ratio = [F[index(r.t)] / (W.σ1 * T(r.t)^4) / r.loss for r in rows]
        println(label, ",", join([@sprintf("%.3f", x) for x in ratio], ","))
    end
    println("reference at 8 ns: absorbed, internal, and kinetic energy (MJ/cm²)")
    for ((label, _), rows) in zip(feet, histories)
        r = rows[findfirst(x -> x.t == 8.0, rows)]
        @printf("%s,%.4f,%.4f,%.4f\n", label, r.E, r.internal, r.kinetic)
    end
    println("reference loss after the 100 eV foot divided by the loss without a foot")
    println("numerics," * join(samples, ","))
    for (label, kw) in (("default", (;)), ("440 zones", (; zoning = (; n = 440, dm0 = 1e-6, q = 1.02))),
                        ("no flux limiter", (; limiter = false)))
        a, b = trace(drive(0.02), samples; kw...), trace(drive(1.0), samples; kw...)
        println(label, ",", join([@sprintf("%.3f", y.loss / x.loss) for (x, y) in zip(a, b)], ","))
    end
    stopped = [trace(drive(1.0), samples; d) for d in stops]
    println("100 eV foot with the blow-off stopped at d: loss fraction, kinetic energy (MJ/cm²), emission depth (mm)")
    println("d_mm,ns,loss,loss_over_free,kinetic,depth_mm")
    for (d, rows) in zip(stops, stopped), (r, free) in zip(rows, first(stopped))
        @printf("%.2f,%.1f,%.4f,%.3f,%.4f,%.3f\n", 10d, r.t, r.loss, r.loss / free.loss, r.kinetic, 10r.depth)
    end
    flush(stdout)
    @testset "Blow-off" begin
        T = drive(1.0)
        @test [r.E for r in trace(T, (8.0, 9.0))] ≈ collect(W.reference(T, (8.0, 9.0))) rtol = 1e-12
        @test all(r -> abs(r.E - r.internal - r.kinetic) < 2e-3 * r.E, vcat(histories..., stopped...))
        @test all(r.edge <= d + 1e-12 for (d, rows) in zip(stops, stopped) for r in rows)
        nofoot, foot = histories[1], histories[2]
        @test all(foot[k].loss < nofoot[k].loss for k in eachindex(samples))
        free, last = first(stopped), stopped[end]
        @test all(last[k].loss <= free[k].loss * (1 + 1e-9) for k in eachindex(samples))
        @test last[end].kinetic < free[end].kinetic
    end
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
