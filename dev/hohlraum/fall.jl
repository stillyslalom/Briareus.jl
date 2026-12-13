# Compare Dante with the total x-ray power that escapes through both entrance holes.
# Run julia --project=. -t 8 dev/hohlraum/fall.jl [shot [mesh_mm [substeps]]].
module DanteFall

using Briareus, Printf, Test

module Setup
const id = get(Base.ARGS, 1, "n221204")
id in ("n221204", "n191118", "n210601") || error("unknown shot")
const mesh = parse(Float64, get(Base.ARGS, 2, "0.8"))
const ARGS = [string(mesh), string(mesh/2), "setup", id == "n221204" ? "calibrated" : "joint", "x", id]
include(joinpath(@__DIR__, "../../examples/n221204.jl"))
end

# Use the first sample after the last crossing. The power can cross a
# threshold several times during the plateau.
function crossing(power, fraction)
    k = findlast(>=(fraction * maximum(power)), power)
    k < length(power) || error("pulse ends before crossing")
    return k + 1
end

function study(substeps = parse(Int, get(ARGS, 3, "1")))
    S = Setup
    d = S.measured
    substeps >= 1 || error("substeps must be positive")
    last = findlast(i -> d.t[i] < S.bang && isfinite(d.dante1[i]), eachindex(d.t))
    start = findfirst(>=(0.5), d.t)
    grid = collect(d.t[start:last])
    @test all(isapprox.(diff(grid), 0.05))
    times = range(first(grid), grid[end], length = (length(grid)-1)*substeps + 1)
    kf = Keyframes(moving_hohlraum(S.motion; radius = S.R0, S.geometry...,
                   leh_closure = S.lip, S.shrink...), S.keyframes, S.beams)
    function record(sol)
        sol.converged || error("failed to converge at $(sol.time) ns")
        return dante(S.d1, sol)
    end
    h = drive_history(kf, S.beams_at, times; lpi = S.full_lpi, mband = nothing, record)
    # Match only measured times, even if the solver subdivides an interval.
    idx = [argmin(abs.(h.time .- t)) for t in grid]
    @test h.time[idx] ≈ grid
    @test h.setup[idx] ≈ d.power[start:last] atol = 1e-7
    escape = sum(values(h.escaped))
    source = sum(values(h.source))
    mismatch = source - sum(values(h.absorbed)) - escape - h.lost
    @printf("Maximum balance error %.6g TW\n", maximum(abs, mismatch))
    @test isempty(h.transmitted)
    @test maximum(abs, mismatch) < 0.01
    model = [r.Tr for r in h.record]
    @test all(r -> isapprox(π*r.intensity, SIGMA_SB*r.area*r.cos*r.Tr^4; atol = 1e-10), h.record)
    at(i) = idx[i-start+1]
    anchor, half, tenth, off = crossing.(Ref(d.power), (0.9, 0.5, 0.1, 0.01))
    @test start <= anchor < half < tenth <= last
    @test all(isfinite, d.dante1[anchor:last])
    @printf("%s mesh %.3f mm, step %.3f ns\n", S.shot, S.mesh, step(times))
    println("stage,ns,laser_TW,data_eV,model_eV,open_eV,capsule_eV,escape_TW,source_TW,gap_eV,change_eV,view_eV,escape_eV")
    function report(stage, i, ref = anchor)
        k, a = at(i), at(ref)
        # If the ratio of directional intensity to total escape were fixed,
        # the initial-area temperature would scale with escape^(1/4).
        fixed = model[a]*(escape[k]/escape[a])^0.25
        gap = d.dante1[i] - model[k]
        change = gap - (d.dante1[ref] - model[a])
        view = fixed - model[k]
        bulk = (d.dante1[i] - d.dante1[ref]) - (fixed - model[a])
        @test change ≈ view + bulk atol = 1e-10
        @printf("%s,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%+.2f,%+.2f,%+.2f\n",
                stage, d.t[i], d.power[i], d.dante1[i], model[k], h.record[k].Tr_open,
                h.Tr[k], escape[k], source[k], gap, change, view, bulk)
    end
    for i in start:last
        d.t[i] >= 5 && isinteger(round(4*d.t[i], digits = 6)) && report("sample", i)
    end
    report("90%", anchor)
    report("50%", half)
    report("10%", tenth)
    if off <= last
        report("1%", off)
        report("end from 1%", last, off)
    end
    report("end", last)
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
