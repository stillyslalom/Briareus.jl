# julia --project=. -t 8 dev/hohlraum/late_dante.jl [shot [samples [step [inner outer [fraction [delay]]]]]]
module LateDante

using Briareus, LinearAlgebra, Printf, Test
include("wall.jl")
const W = WallComparison

module Setup
const id = get(Base.ARGS, 1, "n221204")
id in ("n221204", "n191118", "n210601") || error("unknown shot")
const ARGS = ["0.8", "0.4", "setup", id == "n221204" ? "calibrated" : "joint", "x", id,
              "dt=" * get(Base.ARGS, 3, "0.25")]
include(joinpath(@__DIR__, "../../examples/n221204.jl"))
end

# A deterministic Halton rule in volume and solid angle. Every ray ends on a
# surface, including the aperture disks. Their transmission enters the detector
# and energy accounting separately.
function radical(k, base)
    x = 0.0
    weight = 1.0
    while k > 0
        k, digit = divrem(k, base)
        weight /= base
        x += digit * weight
    end
    return x
end

function rings(t)
    groups = Dict{Float64,Vector{Int}}()
    for e in elements(t, :wall)
        z = round(t.elem_centroid[e][3]; digits = 7)
        push!(get!(groups, z, Int[]), e)
    end
    return [groups[z] for z in sort(collect(keys(groups)))]
end

function transport(t, bands, view, samples, limits)
    all(>(0), t.tri_front) || error("study assumes inward-facing boundaries")
    bvh = Briareus.BVH(t.tri_v0, t.tri_e1, t.tri_e2, copy(t.tri_front))
    N, M = nelements(t), length(bands)
    hit = zeros(N, M)
    toward = zeros(N, M)
    lo, hi = limits
    radius = maximum(hypot(v[1], v[2]) for v in t.tri_v0)
    rmin, rmax = radius*lo, radius*hi
    Setup.capsule_radius < rmin < rmax < radius || error("annulus crosses capsule or wall")
    Threads.@threads for j in eachindex(bands)
        e = first(bands[j])
        zs = [v[3] for k in t.elem_tris[e] for v in
              (t.tri_v0[k], t.tri_v0[k]+t.tri_e1[k], t.tri_v0[k]+t.tri_e2[k])]
        zmin, zmax = extrema(zs)
        for i in 1:samples
            k = i + (j-1)*samples
            r = sqrt(rmin^2 + (rmax^2-rmin^2)*radical(k, 2))
            s, c = sincospi(2radical(k, 3))
            p = Vec3(r*c, r*s, zmin + (zmax-zmin)*radical(k, 5))
            μ = 2radical(k, 7)-1
            u, v = sincospi(2radical(k, 11))
            a = sqrt(1-μ^2)
            _, dest = Briareus.closest_hit(bvh, p, Vec3(a*v, a*u, μ))
            _, seen = Briareus.closest_hit(bvh, p, view.direction)
            min(dest, seen) > 0 || error("ray escaped mesh")
            hit[dest, j] += 1
            toward[seen, j] += 1
        end
    end
    hit ./= samples
    toward ./= 4π*samples
    @assert maximum(abs.(sum(hit; dims = 1) .- 1)) < 1e-12
    return (; hit, toward)
end

# Each sidewall patch supplies the same fraction of its converted x rays.
# Integrate dE/dt = input - E/τ with the trapezoid rule. The inventory is
# initially empty at t=0. No extra energy is assigned to the wall or volume.
mutable struct Trial
    name::Symbol
    fraction::Float64
    delay::Float64
    volume::Bool
    wall::Dict{Int,W.Closure}
    prev::Vector{Float64}
    out::Vector{Float64}
    time::Float64
end

function trial(name, fraction, delay, volume, t)
    wall = Dict{Int,W.Closure}()
    for e in 1:nelements(t)
        m = Briareus.element_material(t, e).albedo
        m isa WallLossAlbedo && !Briareus.is_aperture(t, e) && (wall[e] = W.Closure(m))
    end
    return Trial(name, fraction, delay, volume, wall, zeros(nelements(t)), zeros(nelements(t)), 0.0)
end

function release!(x, power, time)
    dt = time - x.time
    dt > 0 || error("non-increasing time grid")
    τ = x.delay
    if τ == 0
        x.out .= power
    else
        dt <= 2τ || error("step too long for positive reservoir response")
        before = sum(x.out)
        x.out .= ((τ - dt/2).*x.out .+ dt/2 .* (x.prev .+ power)) ./ (τ + dt/2)
        defect = τ*(sum(x.out) - before) - dt/2*(sum(power)+sum(x.prev)-sum(x.out)-before)
        abs(defect) < 1e-9 || error("inventory mismatch")
    end
    x.time = time
    x.prev .= power
    return x.out
end

# Re-solve the nonlinear gray balance at fixed laser deposition. The history
# of each trial is independent. The lips in the three examples are prescribed.
function balance!(x, sol, source, incident)
    m, time = sol.model, sol.time
    t = m.target
    states = Vector{Union{Nothing,Briareus._WallHistory}}(nothing, nelements(t))
    for (e, c) in x.wall
        states[e] = W.history(c, time)
    end
    state = Briareus._StepState(fill(NaN, nelements(t)), states)
    H, B = sol.H, sol.B
    for it in 1:80
        α, _, tr, E = Briareus._albedos(t, time, H, state)
        rhs = source + α .* incident
        isnothing(E) || (rhs .+= E)
        B = Briareus._iterate_solve(m, α, rhs, B)
        next = m.F * B + incident
        minimum(next) >= 0 || error("negative incident flux")
        residual = maximum(abs.(next .- H)) / maximum(next)
        if residual < 2e-6
            for (e, c) in x.wall
                W.advance!(c, states[e], time, radiation_temperature(next[e]))
            end
            return (; B, H = next, tr)
        end
        H = it < 8 ? next : (H + next)/2
    end
    error("$(x.name) did not converge at $time ns")
end

function evaluate!(x, sol, bands, transfer, view, base)
    t = sol.model.target
    area = t.elem_area
    side = elements(t, :wall)
    diverted = zeros(nelements(t))
    diverted[side] = x.fraction .* sol.converted[side] .* area[side]
    release = release!(x, diverted, sol.time)
    source = sol.converted - diverted ./ area
    direct = zeros(nelements(t))
    incident = zeros(nelements(t))
    if x.volume
        power = [sum(@view release[g]) for g in bands]
        incident = (transfer.hit * power) ./ area
        direct = transfer.toward * power
    else
        source .+= release ./ area
    end
    r = balance!(x, sol, source, incident)
    # Total incident power minus all outgoing surface power is the first
    # flight from the volume, including hits on the capsule and open disks.
    abs(dot(area, r.H - r.B) - sum(incident .* area)) < 1e-4 || error("exchange mismatch")
    aperture = elements(t, :leh_bottom)
    lips = elements(t, :leh_bottom_lip)
    Iv = sum(direct[aperture]) + dot(r.tr[lips], direct[lips])
    Is = Briareus._los_intensity(Briareus._footprint(view, t), r.B, r.tr)
    Tr = radiation_temperature(π*(Iv+Is)/(base.area * base.cos))
    return (; Tr, Iv, Is, stored = x.delay * sum(release), emitted = sum(release))
end

function study(; samples = parse(Int, get(ARGS, 2, "8192")),
               limits = (parse(Float64, get(ARGS, 4, "0.55")), parse(Float64, get(ARGS, 5, "0.9"))),
               fraction = parse(Float64, get(ARGS, 6, "0.25")), delay = parse(Float64, get(ARGS, 7, "0.75")))
    S = Setup
    samples > 0 && 0 <= fraction <= 1 && isfinite(delay) && delay >= 0 ||
        throw(ArgumentError("invalid sample count, routed fraction or delay"))
    kf = Keyframes(moving_hohlraum(S.motion; radius = S.R0, S.geometry...,
                   leh_closure = S.lip, S.shrink...), S.keyframes, S.beams)
    t0 = model_at(kf, first(S.times)).target
    bands = rings(t0)
    trials = [trial(:check, 0.0, 0.0, false, t0), trial(:prompt, fraction, 0.0, true, t0),
              trial(:all, 1.0, 0.0, true, t0), trial(:surface, fraction, delay, false, t0),
              trial(:volume, fraction, delay, true, t0)]
    cache = Dict{Float64,NamedTuple}()
    println("shot=$(S.shot) samples=$samples limits=$limits bands=$(length(bands)) fraction=$fraction delay=$delay")
    println("ns,laser,measured,base,replay,prompt,all,surface,volume,direct_TW_sr,store_kJ,emitted_TW")
    function record(sol)
        time = sol.time
        t = sol.model.target
        @assert sol.converged
        base = dante(S.d1, sol)
        transfer = get!(cache, wall_radius(S.motion, S.R0, time)) do
            transport(t, bands, S.d1, samples, limits)
        end
        out = map(x -> evaluate!(x, sol, bands, transfer, S.d1, base), trials)
        i = argmin(abs.(S.measured.t .- time))
        data = abs(S.measured.t[i]-time) < 1e-6 ? S.measured.dante1[i] : NaN
        if time >= 4.5 && isfinite(data)
            @printf("%.3f,%.2f,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.5f,%.3f,%.3f\n",
                    time, S.measured.power[i], data, base.Tr, out[1].Tr, out[2].Tr, out[3].Tr,
                    out[4].Tr, out[5].Tr, out[5].Iv, out[5].stored, out[5].emitted)
            flush(stdout)
        end
        return (; time, data, base = base.Tr, out)
    end
    history = drive_history(kf, S.beams_at, S.times; lpi = S.full_lpi, mband = nothing, record)
    rows = history.record
    err = maximum(abs(r.base - first(r.out).Tr) for r in rows)
    @printf("max replay error %.6f eV\n", err)
    @test err < 0.1
    @test all(r -> r.out[4].stored == r.out[5].stored, rows)
    @test all(r -> all(o -> o.Is >= 0 && 0 <= o.Iv <= o.emitted/(4π) + 1e-10, r.out), rows)
    @printf("peak inventory %.3f kJ\n", maximum(r.out[5].stored for r in rows))
    for (a,b) in ((4.5,7.5), (8.0,9.35))
        window = filter(r -> a <= r.time <= b && isfinite(r.data), rows)
        rms(f) = sqrt(sum((f(r)-r.data)^2 for r in window)/length(window))
        println("RMS $a-$b ns (eV): ", round.([rms(r -> r.base); [rms(r -> r.out[i].Tr) for i in 2:5]]; digits = 2))
    end
    return rows
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
