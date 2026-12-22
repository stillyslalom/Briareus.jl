# Volumetric CBET: a reference model of the LEH regions, evaluated on values only.

"""
    VolumeCBET(zones::TwoZoneCBET; outside = 1.5, inside = 1.5, cell = 0.1, dz = 0.1,
               profile = nothing, throat = 0.0, reference = nothing,
               normalize = reference === nothing ? :none : :reference, nsteps = 5,
               rtol = 1e-4, polarization = nothing)

Cross-beam energy transfer resolved in the volume of each LEH region, a reference for the
reduced models ([`TwoZoneCBET`](@ref), [`RayBypass`](@ref), [`GaussianOverlap`](@ref)).
It is evaluated on values only (no derivatives) at seconds to minutes per call.

Every beam of an LEH travels toward the hohlraum, so the exchange is marched in layers
normal to the axis, from `outside` mm outside the LEH plane to `inside` mm inside it. The
thickness of the layers is the value nearest `dz` (mm) that divides each region into a
whole number of layers. The LEH plane is midway between the planes of the two zones. Each
layer is a lattice of square cells of side `cell` (mm), anchored on the axis. In each cell
the beams present exchange power as in the cells of [`RayBypass`](@ref), at their local
intensities at the depth of the layer, with the clamp applied to the local δn/n. The
intensities come from the f-cone sum for `profile = nothing`, or from a
[`VisRadProfile`](@ref). Each beam carries an
amplification field from layer to layer along the beam direction (straight rays, no
refraction), so a ray amplified in one cell stays amplified downstream, and the power of
the beam leaves the region with the transverse distribution that the exchange gave it.
The coupling of a pair of beams in a cell of a layer of thickness ``\\Delta z`` is

```math
K_{pq} = \\lambda_{pq} \\frac{g_{pq} \\Delta z}{a\\, |k_{z,p}|\\, |k_{z,q}|},
```

with ``g_{pq}`` the linear gain of the zone of the layer (`CBET`'s pair gain, multiplier
included), ``a`` the cell area and ``k_z`` the axial direction cosines, so that the power
exchanged per unit volume is ``g_{pq} I_p I_q``. Layers outside the LEH plane take the
plasma and clamp of `zones.outside`, those inside take those of `zones.inside`; with
`throat > 0` (mm) the flow speed changes between the two as
``(1 + \\tanh(\\zeta / w)) / 2``, with ``\\zeta`` the distance outside the LEH plane and
``w`` = `throat`. The zone `length` does not enter: the crossing lengths are those of the
beams in the volume.

`normalize` sets the factors ``\\lambda``. With `:none` they are 1, and the gains are those
of the zones as calibrated for the reduced model, a different geometry. With
`:reference` (set by passing `reference`, a vector of beams that contains every beam by
name), the factors for each group (cone) pair and each of the two regions are solved with
the beams at the reference-pointing aims and with the call's powers, Δλ, and plasma, so
that each region exchanges between each pair of groups what the corresponding
zone of `zones` exchanges in the reduced model (to `rtol`). The factors then apply to the
beams at the aims of the call. A pair of groups that the reduced zone does not exchange
(below 10⁻⁹ of the power), or exchanges the other way at unit factors, keeps the factor 1:
with a throat, for example, the outer cones of equal Δλ exchange in the inside region,
where the flow reaches and the stagnant inside zone has no exchange to match. Each cell's
exchange takes at most `1 / nsteps` of the layer per RK4 step.

`polarization` is `nothing` (the zones' polarization, smoothed by default: the average
``(1 + \\cos^2\\theta)/4`` of two beams of random linear polarizations at angle ``\\theta``)
or a function of a beam that returns its linear polarization direction, a 3-vector
(projected normal to the beam and normalized). A pair then couples with
``(\\hat e_p \\cdot \\hat e_q)^2`` on the gain and its square root on the ion-wave amplitude,
so that beams of one quad with orthogonal polarizations, split apart by their pointing,
couple to each partner by the polarizations they carry, not by the quad average.

[`volume_cbet`](@ref) returns the beams with the gains of each beam, the shift of each
beam's centroid on the exit layer, the exchange of each group by depth and the factors.
`apply_lpi` returns the beams only.
"""
struct VolumeCBET <: LaserPlasmaModel
    zones::TwoZoneCBET
    outside::Float64
    inside::Float64
    cell::Float64
    dz::Float64
    profile::Union{Nothing,VisRadProfile}
    throat::Float64
    normalize::Symbol
    reference::Union{Nothing,Dict{String,Beam{Float64}}}
    nsteps::Int
    rtol::Float64
    polarization::Union{Nothing,Function}
    function VolumeCBET(zones, outside, inside, cell, dz, profile, throat, normalize, reference, nsteps, rtol,
                        polarization = nothing)
        (outside >= 0 && inside >= 0 && outside + inside > 0) ||
            throw(ArgumentError("outside and inside must be ≥ 0, one of them > 0"))
        (cell > 0 && dz > 0) || throw(ArgumentError("cell and dz must be positive"))
        throat >= 0 || throw(ArgumentError("throat must be ≥ 0"))
        normalize in (:none, :reference) ||
            throw(ArgumentError("normalize must be :none or :reference (got $normalize)"))
        (normalize === :reference) == (reference !== nothing) ||
            throw(ArgumentError("normalize = :reference takes a reference pointing, and only it"))
        nsteps >= 1 || throw(ArgumentError("nsteps must be ≥ 1"))
        rtol > 0 || throw(ArgumentError("rtol must be positive"))
        strip(z) = _cbet_with(z, Dict{Symbol,Any}(:bypass => nothing, :overlap => nothing))
        ref = reference === nothing ? nothing :
              Dict{String,Beam{Float64}}(b.name => _value_beam(b) for b in reference)
        return new(TwoZoneCBET(strip(zones.outside), strip(zones.inside)), outside, inside, cell, dz,
                   profile, throat, normalize, ref, nsteps, rtol, polarization)
    end
end

VolumeCBET(zones::TwoZoneCBET; outside::Real = 1.5, inside::Real = 1.5, cell::Real = 0.1, dz::Real = 0.1,
           profile = nothing, throat::Real = 0.0, reference = nothing,
           normalize::_Name = reference === nothing ? :none : :reference, nsteps::Integer = 5,
           rtol::Real = 1e-4, polarization = nothing) =
    VolumeCBET(zones, outside, inside, cell, dz, profile, throat, _sym(normalize), reference, nsteps, rtol, polarization)

apply_lpi(m::VolumeCBET, beams::AbstractVector{<:Beam}, time = 0.0) = volume_cbet(m, beams, time).beams

"""
    volume_cbet(m::VolumeCBET, beams, time = 0.0)
        -> (; beams, gain, shift, depth, exchange, groups, factors, transport)

The exchange of [`VolumeCBET`](@ref) `m` with its diagnostics:

- `beams`: the beams with their powers after the exchange (Float64);
- `gain`: the power of each beam after the exchange over its power before, from the
  exchange of its cells, so that the total power is conserved;
- `shift`: the shift (mm, x and y) of each beam's power centroid on the exit layer, from
  its centroid without exchange (zero for a beam alone at its LEH), from the transported
  amplification;
- `depth`: the distance (mm) of each layer outside its LEH plane (negative inside);
- `exchange`: per LEH (top, then bottom), the power (TW) gained in each layer by each
  group, a matrix of layers by `groups`;
- `groups`: per LEH, the groups in the order of `exchange`;
- `factors`: per LEH, the factors of the pairs of groups, outside (first `ng` indices)
  and inside (last `ng`);
- `transport`: the total power that the amplification on the exit layer carries, less
  the total after the exchange, over the total power: the error of the interpolation of
  the amplification between layers (zero for an exact transport), which falls with `cell`.
"""
function volume_cbet(m::VolumeCBET, beams::AbstractVector{<:Beam}, time = 0.0)
    all(b -> b.power isa Float64 && eltype(b.aim) === Float64 && b.dlambda isa Float64, beams) ||
        throw(ArgumentError("VolumeCBET is evaluated on Float64 beams only (no derivatives)"))
    t = Float64(time)
    bs = [_value_beam(b) for b in beams]
    zL = (_tvalue(m.zones.outside.leh_z, t) + _tvalue(m.zones.inside.leh_z, t)) / 2
    depth, dz = _volume_layers(m)
    P = [b.power for b in bs]
    gain = ones(length(bs))
    shift = [SVector(0.0, 0.0) for _ in bs]
    exchange, groups, factors = Matrix{Float64}[], Vector{Symbol}[], Matrix{Float64}[]
    transport = 0.0
    for top in (true, false)
        idx = [i for (i, b) in enumerate(bs) if (b.port[3] > 0) == top && b.power > 0]
        length(idx) < 2 && continue
        bl = bs[idx]
        σ = top ? 1.0 : -1.0
        gr = unique(b.group for b in bl)
        ng = length(gr)
        λ = ones(2ng, 2ng)
        if m.normalize === :reference
            rb = map(bl) do b
                r = get(m.reference, b.name, nothing)
                r === nothing && throw(ArgumentError("the volume reference has no beam $(b.name)"))
                remake(b; aim = r.aim)
            end
            Sr = _volume_setup(m, rb, gr, σ, zL, depth, dz, t)
            E1 = _volume_target(m, rb, gr, t)
            runv(l) = _volume_run(Sr, l)[1]
            pairs, y = _bypass_solve(runv, E1, sum(b.power for b in rb), m.rtol)
            for (k, (i, j)) in enumerate(pairs)
                λ[i, j] = λ[j, i] = exp(y[k])
            end
        end
        S = _volume_setup(m, bl, gr, σ, zL, depth, dz, t)
        _, gl, sh, ex, tr = _volume_run(S, λ)
        gain[idx] .= gl
        shift[idx] .= sh
        P[idx] .*= gl
        transport += tr
        push!(exchange, ex)
        push!(groups, gr)
        push!(factors, λ)
    end
    out = [remake(b; power = P[i]) for (i, b) in enumerate(bs)]
    return (; beams = out, gain, shift, depth, exchange, groups, factors,
            transport = transport / sum(b.power for b in bs))
end

# The reduced model's exchange between groups (E[i, j]: power gained by group i from
# group j) of each zone of m at the beams `bl` of one LEH, the outside zone in the first
# ng indices, the inside zone (on the beams the outside zone leaves) in the last ng.
function _volume_target(m::VolumeCBET, bl, gr, t)
    ng = length(gr)
    E = zeros(2ng, 2ng)
    x = bl
    for (r, z) in enumerate((m.zones.outside, m.zones.inside))
        gi = [findfirst(==(b.group), gr) for b in x]
        zz = _tvalue(z.leh_z, t) * (x[1].port[3] > 0 ? 1 : -1)
        geo = [_beam_at_plane(b, zz) for b in x]
        n = length(x)
        K, D = [zeros(n, n)], [zeros(n, n)]
        _cbet_couplings!(K, D, _cbet_state(z, t), z.length, x, [collect(1:n)], [geo],
                         [(1, p, q) for p in 1:n for q in p+1:n], false)
        cl = z.clamp === nothing ? nothing : (Float64(_tvalue(z.clamp, t)), z.saturation === :min)
        Ez = _reduced_exchange([b.power for b in x], K[1], D[1], [g[2] for g in geo], cl, z.nsteps, gi, _quad_ids(x), ng)
        o = (r - 1) * ng
        E[o+1:o+ng, o+1:o+ng] .= Ez
        x = apply_lpi(z, x, t)
    end
    return E
end

# Returns the center depth and the thickness of every layer. Each region contains a whole
# number of layers, because a layer across the LEH plane would use the plasma of one zone
# over its full thickness.
function _volume_layers(m::VolumeCBET)
    count(L) = L > 0 ? max(1, round(Int, L / m.dz)) : 0
    no, ni = count(m.outside), count(m.inside)
    dzo, dzi = m.outside / max(no, 1), m.inside / max(ni, 1)
    depth = [[m.outside - (l - 0.5) * dzo for l in 1:no]; [-(l - 0.5) * dzi for l in 1:ni]]
    return depth, [fill(dzo, no); fill(dzi, ni)]
end

# Everything of the march at the beams `bl` of one LEH that does not depend on the
# factors: the lattice, the weights of every beam on every layer (sparse, per cell), the
# step of each beam to each layer from the previous one, and the pair coefficients of each
# layer.
function _volume_setup(m::VolumeCBET, bl, gr, σ, zL, depth, dz, t)
    n, h = length(bl), m.cell
    ng = length(gr)
    gi = [findfirst(==(b.group), gr) for b in bl]
    kd = [direction(b) for b in bl]
    kz = [abs(k[3]) for k in kd]
    # transverse step of each beam to each layer from the previous one (toward the hohlraum)
    step = [[SVector(k[1], k[2]) * ((dz[max(l - 1, 1)] + dz[l]) / 2 / abs(k[3])) for k in kd] for l in eachindex(dz)]
    # the lattice covers the footprint of every beam on the first and last layer
    xlo, xhi, ylo, yhi = Inf, -Inf, Inf, -Inf
    for (b, k) in zip(bl, kd), d in (depth[1], depth[end])
        z = σ * (zL + d)
        τ = (z - b.aim[3]) / k[3]
        c = b.aim + τ * k
        R = _bypass_reach(b, τ - b.defocus) / abs(k[3])
        xlo, xhi = min(xlo, c[1] - R), max(xhi, c[1] + R)
        ylo, yhi = min(ylo, c[2] - R), max(yhi, c[2] + R)
    end
    is = floor(Int, xlo / h):ceil(Int, xhi / h) - 1
    js = floor(Int, ylo / h):ceil(Int, yhi / h) - 1
    nx, ny = length(is), length(js)
    xs, ys = [(i + 0.5) * h for i in is], [(j + 0.5) * h for j in js]
    layers = map(depth) do d
        pts = [Vec3(x, y, σ * (zL + d)) for y in ys for x in xs]
        W = _bypass_weights(Float64, bl, pts, m.profile, Threads.nthreads() > 1)
        thr = [1e-6 * maximum(view(W, :, p)) for p in 1:n]
        acts = Vector{Int}[]
        cells = Int[]
        for c in axes(W, 1)
            act = [p for p in 1:n if W[c, p] > thr[p] && W[c, p] > 0]
            isempty(act) && continue
            push!(cells, c)
            push!(acts, act)
        end
        ws = [W[c, act] for (c, act) in zip(cells, acts)]
        (; cells, acts, ws, outside = d > 0)
    end
    # pair coefficients: g dz / (a kz_p kz_q) and D, per region, or per layer with a throat
    zo, zi = m.zones.outside, m.zones.inside
    so, si = _cbet_state(zo, t), _cbet_state(zi, t)
    # linear polarizations: the pair factor (e_p · e_q)² in place of the zones' polarization
    ev = m.polarization === nothing ? nothing : map(zip(bl, kd)) do (b, k)
        e = SVector{3,Float64}(m.polarization(b))
        e = e - dot(e, k) * k
        norm(e) > 1e-9 || throw(ArgumentError("the polarization of beam $(b.name) is along the beam"))
        e / norm(e)
    end
    function coeffs(st, dz)
        K, D = zeros(n, n), zeros(n, n)
        stp = ev === nothing ? st : merge(st, (; polarization = :parallel))
        for p in 1:n, q in p+1:n
            g, d = _cbet_pair(stp, bl[p], bl[q])
            if ev !== nothing
                f = dot(ev[p], ev[q])^2
                g, d = g * f, d * sqrt(f)
            end
            K[p, q] = g * dz / (h^2 * kz[p] * kz[q])
            K[q, p] = -K[p, q]
            D[p, q] = D[q, p] = d
        end
        return K, D
    end
    if m.throat > 0
        KD = map(depth, dz) do d, dzl
            w = (1 + tanh(d / m.throat)) / 2
            st = merge(d > 0 ? so : si, (; u = si.u + (so.u - si.u) * w))
            coeffs(st, dzl)
        end
    else
        ko, ki = coeffs(so, dz[1]), coeffs(si, dz[end])
        KD = [d > 0 ? ko : ki for d in depth]
    end
    sat(z) = z.clamp === nothing ? nothing : (Float64(_tvalue(z.clamp, t)), z.saturation === :min)
    return (; n, ng, gi, qid = _quad_ids(bl), kz, step, xs, ys, nx, ny, h, layers, KD, sat = (sat(zo), sat(zi)),
            nsteps = m.nsteps, P = [b.power for b in bl], aim = [b.aim for b in bl])
end

# Bilinear interpolation of the field A (nx × ny, column-major in x) at (x, y); 1 outside.
function _volume_interp(A, S, x, y)
    fx = (x - S.xs[1]) / S.h + 1
    fy = (y - S.ys[1]) / S.h + 1
    i, j = floor(Int, fx), floor(Int, fy)
    (1 <= i < S.nx && 1 <= j < S.ny) || return 1.0
    u, v = fx - i, fy - j
    @inbounds a = (1 - u) * (1 - v) * A[i, j] + u * (1 - v) * A[i+1, j] + (1 - u) * v * A[i, j+1] + u * v * A[i+1, j+1]
    return a
end

# The march of the setup S at the factors λ (2ng × 2ng, outside then inside). Returns the
# exchange between groups per region (as λ), the gain of each beam, its centroid shift on
# the exit layer, and the power gained by each group in each layer.
function _volume_run(S, λ)
    n, ng, nx, ny = S.n, S.ng, S.nx, S.ny
    nz = length(S.layers)
    # the amplification of every beam on the lattice, on the previous layer and this one
    bufs = ([ones(nx, ny) for _ in 1:n], [ones(nx, ny) for _ in 1:n])
    E = zeros(2ng, 2ng)
    prof = zeros(nz, ng)
    nch = max(1, Threads.nthreads())
    Ech = [zeros(2ng, 2ng) for _ in 1:nch]
    Pch = [zeros(ng) for _ in 1:nch]
    Gch = [zeros(n) for _ in 1:nch]          # power gained by each beam, summed over the cells
    for (l, lay) in enumerate(S.layers)
        A, B = bufs[mod1(l, 2)], bufs[mod1(l + 1, 2)]
        r = lay.outside ? 1 : 2
        K0, D = S.KD[l]
        o = (r - 1) * ng
        Kλ = [K0[p, q] * λ[o+S.gi[p], o+S.gi[q]] for p in 1:n, q in 1:n]
        gir = S.gi .+ o
        for p in 1:n
            fill!(B[p], 1.0)
        end
        for k in 1:nch
            fill!(Ech[k], 0.0)
            fill!(Pch[k], 0.0)
        end
        nc = length(lay.cells)
        chunks = [k:nch:nc for k in 1:nch]
        Threads.@threads for k in 1:nch
            for ci in chunks[k]
                c = lay.cells[ci]
                act, w = lay.acts[ci], lay.ws[ci]
                ix, iy = mod1(c, nx), (c - 1) ÷ nx + 1
                x, y = S.xs[ix], S.ys[iy]
                a = [l == 1 ? 1.0 : _volume_interp(A[p], S, x - S.step[l][p][1], y - S.step[l][p][2]) for p in act]
                x0 = [S.P[p] * wi * ai for (p, wi, ai) in zip(act, w, a)]
                if length(act) >= 2
                    xc = copy(x0)
                    _bypass_cell!(xc, view(Kλ, act, act), view(D, act, act), S.kz[act] .* S.h^2, S.sat[r],
                                  S.nsteps, gir[act], S.qid[act], Ech[k])
                    for (i, p) in enumerate(act)
                        B[p][ix, iy] = x0[i] > 0 ? a[i] * xc[i] / x0[i] : a[i]
                        Pch[k][S.gi[p]] += xc[i] - x0[i]
                        Gch[k][p] += xc[i] - x0[i]
                    end
                else
                    B[act[1]][ix, iy] = a[1]
                end
            end
        end
        for k in 1:nch
            E .+= Ech[k]
            prof[l, :] .+= Pch[k]
        end
    end
    # exit layer: the power of each beam and its centroid, with and without the exchange
    A = bufs[mod1(nz + 1, 2)]
    lay = S.layers[end]
    Pw, Pa = zeros(n), zeros(n)
    Mw, Ma = [zeros(2) for _ in 1:n], [zeros(2) for _ in 1:n]
    for (ci, c) in enumerate(lay.cells)
        ix, iy = mod1(c, nx), (c - 1) ÷ nx + 1
        xy = (S.xs[ix], S.ys[iy])
        for (p, wi) in zip(lay.acts[ci], lay.ws[ci])
            Pw[p] += wi
            Pa[p] += wi * A[p][ix, iy]
            Mw[p] .+= wi .* xy
            Ma[p] .+= (wi * A[p][ix, iy]) .* xy
        end
    end
    # The power of each beam after the exchange is its power plus what it gained in the
    # cells, which conserves the total exactly. The amplification on the exit layer carries
    # the interpolation error of the transport between layers; it gives the centroids and
    # the transport error.
    G = reduce(+, Gch)
    gain = [S.P[p] > 0 ? 1 + G[p] / S.P[p] : 1.0 for p in 1:n]
    transported = sum(S.P[p] * (Pw[p] > 0 ? Pa[p] / Pw[p] : 1.0) for p in 1:n)
    shift = [Pw[p] > 0 ? SVector((Ma[p] ./ Pa[p] .- Mw[p] ./ Pw[p])...) : SVector(0.0, 0.0) for p in 1:n]
    return E, gain, shift, prof, transported - sum(S.P[p] * gain[p] for p in 1:n)
end
