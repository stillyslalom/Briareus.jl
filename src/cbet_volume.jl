# Volumetric CBET: the exchange marched through the LEH regions, generic in the number type.

# The gain factors of one LEH: the pair λ[i, j] of `groups`, outside in the first ng
# indices and inside in the last ng.
struct _VolumeFactors
    groups::Vector{Symbol}
    λ::Matrix{Float64}
end

"""
    VolumeCBET(zones::TwoZoneCBET; outside = 1.5, inside = 1.5, cell = 0.1, dz = 0.1,
               profile = nothing, throat = 0.0, reference = nothing,
               normalize = reference === nothing ? :none : :reference, nsteps = 5,
               rtol = 1e-4, polarization = nothing)

Cross-beam energy transfer resolved in the volume of each LEH region, a reference for the
reduced models ([`TwoZoneCBET`](@ref), [`RayBypass`](@ref), [`GaussianOverlap`](@ref)).
It is generic in the number type, so ForwardDiff derivatives in the beams and in the
plasma parameters pass through it. [`fix_factors`](@ref) solves the normalization once for
repeated calls, as in a pointing optimization.

Every beam of an LEH travels toward the hohlraum, so the exchange is marched in layers
normal to the axis, from `outside` mm outside the LEH plane to `inside` mm inside it. The
thickness of the layers is the value nearest `dz` (mm) that divides each region into a
whole number of layers. The LEH plane is midway between the planes of the two zones. Each
layer is a lattice of square cells of side `cell` (mm), anchored on the axis. In each cell
the beams present exchange power as in the cells of [`RayBypass`](@ref), at their local
intensities at the depth of the layer, with the clamp applied to the local δn/n. The
intensities come from the f-cone sum for `profile = nothing`, or from a
[`VisRadProfile`](@ref).

Each beam carries an amplification field from layer to layer along the beam direction
(straight rays, no refraction), so a ray amplified in one cell stays amplified downstream,
and the power of the beam leaves the region with the transverse distribution that the
exchange gave it. The field is interpolated between the four nearest cells of the previous
layer, with the bilinear weight of each cell multiplied by ``w / (w + 0.01\\, w_{max})``
for the beam's power ``w`` in the cell. Cells outside the beam therefore do not
contribute, and the powers vary smoothly with the aims. The factor 0.01 is an engineering
default.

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

A wide throat between two different flow speeds can make the zone exchange unreachable at
any factors, because the gain of a pair changes sign within a region. An `ArgumentError`
is thrown where the exchange between two groups differs from the zone exchange by more
than 0.1% of the beam power at the LEH, an engineering default. The check excludes pairs
that the reduced zone does not exchange.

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
    factors::Union{Nothing,Dict{Float64,NTuple{2,_VolumeFactors}}}      # time → top, bottom
    function VolumeCBET(zones, outside, inside, cell, dz, profile, throat, normalize, reference, nsteps, rtol,
                        polarization = nothing, factors = nothing)
        (outside >= 0 && inside >= 0 && outside + inside > 0) ||
            throw(ArgumentError("outside and inside must be ≥ 0, one of them > 0"))
        (cell > 0 && dz > 0) || throw(ArgumentError("cell and dz must be positive"))
        throat >= 0 || throw(ArgumentError("throat must be ≥ 0"))
        normalize in (:none, :reference, :fixed) ||
            throw(ArgumentError("normalize must be :none or :reference (got $normalize)"))
        (normalize === :reference) == (reference !== nothing) ||
            throw(ArgumentError("normalize = :reference takes a reference pointing, and only it"))
        (normalize === :fixed) == (factors !== nothing) ||
            throw(ArgumentError("fixed factors are set by fix_factors"))
        nsteps >= 1 || throw(ArgumentError("nsteps must be ≥ 1"))
        rtol > 0 || throw(ArgumentError("rtol must be positive"))
        strip(z) = _cbet_with(z, Dict{Symbol,Any}(:bypass => nothing, :overlap => nothing))
        ref = reference === nothing ? nothing :
              Dict{String,Beam{Float64}}(b.name => _value_beam(b) for b in reference)
        return new(TwoZoneCBET(strip(zones.outside), strip(zones.inside)), outside, inside, cell, dz,
                   profile, throat, normalize, ref, nsteps, rtol, polarization, factors)
    end
end

VolumeCBET(zones::TwoZoneCBET; outside::Real = 1.5, inside::Real = 1.5, cell::Real = 0.1, dz::Real = 0.1,
           profile = nothing, throat::Real = 0.0, reference = nothing,
           normalize::_Name = reference === nothing ? :none : :reference, nsteps::Integer = 5,
           rtol::Real = 1e-4, polarization = nothing) =
    VolumeCBET(zones, outside, inside, cell, dz, profile, throat, _sym(normalize), reference, nsteps, rtol, polarization)

"""
    fix_factors(m::VolumeCBET, beams, times) -> VolumeCBET

Solve the reference normalization of `m` once at each of `times` (ns), and return a model
that applies those factors to every call at these times. `beams` is a vector of beams, or
a function of time that returns one, with the powers and Δλ of each time. The aims of
these beams do not matter, because the factors are solved at the reference pointing.

The factors then no longer depend on the beams of a call. This removes most of the cost
of a call in an optimization over the aims, where the powers at each time are fixed.
Derivatives in the powers, Δλ, or plasma omit the change of the factors, and a call with
fewer beams than `beams`, as for a missing bundle, uses the factors of the full set. A
call at a time without factors, or with a beam group without factors, throws an
`ArgumentError`. Concurrent calls can share the returned model.

```julia
fixed = fix_factors(VolumeCBET(zones; reference = beams), t -> with_pulses(beams, pulses, t), [2.0, 6.0])
apply_lpi(fixed, moved, 6.0)
```
"""
function fix_factors(m::VolumeCBET, beams, times)
    m.normalize === :reference || throw(ArgumentError("fix_factors requires a model with a reference pointing"))
    factors = Dict{Float64,NTuple{2,_VolumeFactors}}()
    for time in times
        t = Float64(time)
        bs = [_value_beam(b) for b in (beams isa AbstractVector ? beams : beams(t))]
        factors[t] = map((true, false)) do top
            bl = [b for b in bs if (b.port[3] > 0) == top && b.power > 0]
            length(bl) < 2 && return _VolumeFactors(Symbol[], zeros(0, 0))
            return _VolumeFactors(_volume_factors(Float64, m, m.profile, bl, t)...)
        end
    end
    return VolumeCBET(m.zones, m.outside, m.inside, m.cell, m.dz, m.profile, m.throat, :fixed, nothing, m.nsteps,
                      m.rtol, m.polarization, factors)
end

apply_lpi(m::VolumeCBET, beams::AbstractVector{<:Beam}, time = 0.0) = volume_cbet(m, beams, time).beams

"""
    volume_cbet(m::VolumeCBET, beams, time = 0.0)
        -> (; beams, gain, shift, depth, exchange, groups, factors, transport)

The exchange of [`VolumeCBET`](@ref) `m` with its diagnostics:

- `beams`: the beams with their powers after the exchange;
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

A beam of zero power passes unchanged, including its derivatives.
"""
function volume_cbet(m::VolumeCBET, beams::AbstractVector{<:Beam}, time = 0.0)
    t = Float64(time)
    T = promote_type(Float64, _cbet_number_type(m.zones.outside, beams, t), _cbet_number_type(m.zones.inside, beams, t))
    return _volume_cbet(T, m, m.profile, beams, t)
end

# This function is a barrier: the number type and the type of the profile are parameters.
function _volume_cbet(::Type{T}, m::VolumeCBET, prof, beams, t) where {T}
    P = T[b.power for b in beams]
    Ptot = sum(P)
    gain = ones(T, length(beams))
    shift = zeros(SVector{2,T}, length(beams))
    exchange, groups, factors = Matrix{T}[], Vector{Symbol}[], Matrix{T}[]
    transport = zero(T)
    for top in (true, false)
        idx = [i for (i, b) in enumerate(beams) if (b.port[3] > 0) == top && ForwardDiff.value(b.power) > 0]
        length(idx) < 2 && continue
        bl = beams[idx]
        gr, λ = _volume_factors(T, m, prof, bl, t)
        r = _volume_run(_volume_setup(T, m, prof, bl, gr, t), λ)
        gain[idx] = r.gain
        shift[idx] = r.shift
        P[idx] .*= r.gain
        transport += r.transport
        push!(exchange, r.exchange)
        push!(groups, gr)
        push!(factors, λ)
    end
    out = [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
    return (; beams = out, gain, shift, depth = _volume_layers(m)[1], exchange, groups, factors,
            transport = transport / Ptot)
end

# Returns the groups and the gain factors of the beams `bl` of one LEH.
function _volume_factors(::Type{T}, m::VolumeCBET, prof, bl, t) where {T}
    if m.normalize === :fixed
        fs = get(m.factors, t, nothing)
        fs === nothing && throw(ArgumentError("the volume CBET has no factors at $t ns (times with factors: " *
                                              "$(join(sort!(collect(keys(m.factors))), ", ")))"))
        f = fs[bl[1].port[3] > 0 ? 1 : 2]
        for b in bl
            b.group in f.groups || throw(ArgumentError("the volume CBET has no factors for the beam group $(b.group)"))
        end
        return f.groups, T.(f.λ)
    end
    gr = unique(b.group for b in bl)
    ng = length(gr)
    m.normalize === :reference || return gr, ones(T, 2ng, 2ng)
    rb = map(bl) do b
        r = get(m.reference, b.name, nothing)
        r === nothing && throw(ArgumentError("the volume reference has no beam $(b.name)"))
        remake(b; aim = eltype(b.aim).(r.aim))
    end
    S = _volume_setup(T, m, prof, rb, gr, t)
    Sv = _volume_values(S)
    E1 = _volume_target(T, m, rb, gr, t)
    exchanged(S, l) = (E = zeros(promote_type(_number_type(S), eltype(l)), 2ng, 2ng); _volume_run(S, l, E); E)
    runv(l) = exchanged(Sv, l)
    Ptot = sum(Sv.P)
    # In an optimization over the aims, no input of the factors has a derivative.
    if all(_constant, rb) && _constant(E1) && _constant(S)
        λv, missed = _matched_factors(runv, runv, ForwardDiff.value.(E1), Ptot, m.rtol)
        λ = T.(λv)
    else
        λ, missed = _matched_factors(runv, l -> exchanged(S, l), E1, Ptot, m.rtol)
    end
    # The negated comparison also rejects NaN.
    if !(missed <= _VOLUME_MISS * Ptot)
        throw(ArgumentError("the volume CBET cannot reproduce the zone exchange at the reference pointing at $t ns. " *
                            "The exchange between two beam groups differs by $(round(missed; sigdigits = 2)) TW. " *
                            "Reduce the throat width or the flow difference between the zones."))
    end
    return gr, λ
end

# The largest accepted |E − E1| of a pair of groups at the solved factors, as a fraction of
# the beam power at the LEH. The value is an engineering default.
const _VOLUME_MISS = 1e-3

# Whether every partial derivative of a number, array, or beam is zero.
_constant(x::Real) = true
_constant(x::ForwardDiff.Dual) = iszero(ForwardDiff.partials(x))
_constant(x::AbstractArray) = all(_constant, x)
_constant(b::Beam) = _constant(b.aim) && _constant(b.power) && _constant(b.defocus) && _constant(b.dlambda) &&
                     _constant(b.spot.a) && _constant(b.spot.b)

# The reduced model's exchange between groups (E[i, j]: power gained by group i from
# group j) of each zone of m at the beams `bl` of one LEH, the outside zone in the first
# ng indices, the inside zone (on the beams the outside zone leaves) in the last ng.
function _volume_target(::Type{T}, m::VolumeCBET, bl, gr, t) where {T}
    ng = length(gr)
    E = zeros(T, 2ng, 2ng)
    x = bl
    for (r, z) in enumerate((m.zones.outside, m.zones.inside))
        gi = [findfirst(==(b.group), gr)::Int for b in x]
        zz = _tvalue(z.leh_z, t) * (x[1].port[3] > 0 ? 1 : -1)
        geo = [_beam_at_plane(b, zz) for b in x]
        n = length(x)
        K, D = [zeros(T, n, n)], [zeros(T, n, n)]
        _cbet_couplings!(K, D, _cbet_state(z, t), z.length, x, [collect(1:n)], [geo],
                         [(1, p, q) for p in 1:n for q in p+1:n], false)
        cl = z.clamp === nothing ? nothing : (T(_tvalue(z.clamp, t)), z.saturation === :min)
        Ez = _reduced_exchange(T[b.power for b in x], K[1], D[1], T[g[2] for g in geo], cl, z.nsteps, gi, _quad_ids(x), ng)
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

# One layer of the march. The beams present in the cell `cells[i]` are the entries
# `first[i]:first[i+1]-1` of `beam` and `weight`, in the order of the beams, and `slots`
# lists the entries of each beam. The weight is the fraction of the power of the beam in
# the cell, and `peak` its largest value for each beam.
struct _VolumeLayer
    z::Float64
    region::Int                        # 1 outside, 2 inside
    coupling::Int                      # index of the pair coefficients of the layer
    step::Vector{SVector{2,Float64}}   # transverse step of each beam from the previous layer
    cells::Vector{Int}
    first::Vector{Int}
    cell::Vector{Int}                  # cell of each entry
    beam::Vector{Int}
    weight::Vector{Float64}
    peak::Vector{Float64}
    slots::Vector{Vector{Int}}
end

# The lattice of one LEH and the layers on it, on the values of the beams.
struct _VolumeLattice
    n::Int                             # beams
    ng::Int                            # groups
    group::Vector{Int}
    quad::Vector{Int}
    area::Vector{Float64}              # cell area normal to each beam
    xs::Vector{Float64}
    ys::Vector{Float64}
    h::Float64
    layers::Vector{_VolumeLayer}
end
_center(L::_VolumeLattice, z, c) = Vec3(L.xs[mod1(c, length(L.xs))], L.ys[(c-1)÷length(L.xs)+1], z)

# The inputs of the march at the beams of one LEH that do not depend on the factors: the
# lattice, and in the number type T the powers, the pair coefficients K (without λ) and D,
# the clamp of each region (`_cell_clamp`), and the intensities of the beams.
struct _VolumeSetup{T,F}
    lattice::_VolumeLattice
    P::Vector{T}
    K::Vector{Matrix{T}}
    D::Vector{Matrix{T}}
    clamp::NTuple{2,Tuple{T,Int}}
    intensity::Vector{F}
    nsteps::Int
end
_number_type(::_VolumeSetup{T}) where {T} = T
_constant(S::_VolumeSetup) = _constant(S.P) && _constant_pairs(S)
_constant_pairs(S::_VolumeSetup) = all(_constant, S.K) && all(_constant, S.D) && all(c -> _constant(c[1]), S.clamp)
_volume_values(S::_VolumeSetup{Float64}) = S
function _volume_values(S::_VolumeSetup)
    val = ForwardDiff.value
    return _VolumeSetup(S.lattice, val.(S.P), [val.(K) for K in S.K], [val.(D) for D in S.D],
                        map(c -> (val(c[1]), c[2]), S.clamp), S.intensity, S.nsteps)
end

function _volume_setup(::Type{T}, m::VolumeCBET, prof, bl, gr, t) where {T}
    zo, zi = m.zones.outside, m.zones.inside
    zL = (_tvalue(zo.leh_z, t) + _tvalue(zi.leh_z, t)) / 2
    depth, dz = _volume_layers(m)
    n = length(bl)
    kd = [direction(b) for b in bl]
    kz = [abs(k[3]) for k in kd]
    L = _volume_lattice(m, prof, [_value_beam(b) for b in bl], gr, Float64(zL), depth, dz, kd, kz)
    so, si = _cbet_state(zo, t), _cbet_state(zi, t)
    # linear polarizations: the pair factor (e_p · e_q)² in place of the zones' polarization
    ev = m.polarization === nothing ? nothing : map(zip(bl, kd)) do (b, k)
        e = SVector{3,Float64}(m.polarization(b))
        e = e - dot(e, k) * k
        norm(e) > 1e-9 || throw(ArgumentError("the polarization of beam $(b.name) is along the beam"))
        e / norm(e)
    end
    # pair coefficients: g dz / (a kz_p kz_q) and D
    function coefficients(st, dz)
        K, D = zeros(T, n, n), zeros(T, n, n)
        stp = ev === nothing ? st : merge(st, (; polarization = :parallel))
        for p in 1:n, q in p+1:n
            g, d = _cbet_pair(stp, bl[p], bl[q])
            if ev !== nothing
                f = dot(ev[p], ev[q])^2
                g, d = g * f, d * sqrt(f)
            end
            K[p, q] = g * dz / (L.h^2 * kz[p] * kz[q])
            K[q, p] = -K[p, q]
            D[p, q] = D[q, p] = d
        end
        return K, D
    end
    KD = m.throat > 0 ? map(depth, dz) do d, dzl
        w = (1 + tanh(d / m.throat)) / 2
        coefficients(merge(d > 0 ? so : si, (; u = si.u + (so.u - si.u) * w)), dzl)
    end : [coefficients(so, dz[1]), coefficients(si, dz[end])]
    function clampv(z)
        c, kind = _cell_clamp(z.clamp === nothing ? nothing : (_tvalue(z.clamp, t), z.saturation === :min))
        return T(c), kind
    end
    return _VolumeSetup(L, T[b.power for b in bl], Matrix{T}[k[1] for k in KD], Matrix{T}[k[2] for k in KD],
                        (clampv(zo), clampv(zi)), [_unit_intensity(b, prof) for b in bl], m.nsteps)
end

# A beam is present in the cells where its intensity is above 10⁻⁶ of its largest value on
# the layer, and its power is divided over them.
function _volume_lattice(m::VolumeCBET, prof, bl, gr, zL, depth, dz, kd, kz)
    n, h = length(bl), m.cell
    σ = bl[1].port[3] > 0 ? 1.0 : -1.0
    zs = σ .* (zL .+ depth)
    # the lattice covers the footprint of every beam on the first and last layer
    is, js = _beam_lattice(bl, (zs[1], zs[end]), h)
    nx, ny = length(is), length(js)
    xs, ys = [(i + 0.5) * h for i in is], [(j + 0.5) * h for j in js]
    fs = [_unit_intensity(b, prof) for b in bl]
    nz = length(zs)
    present = Matrix{Tuple{Vector{Int},Vector{Float64}}}(undef, n, nz)
    Threads.@threads for j in 1:n*nz
        p, l = mod1(j, n), (j - 1) ÷ n + 1
        present[p, l] = _present_cells(fs[p], _plane_footprint(bl[p], zs[l]), xs, ys, zs[l], h)
    end
    layers = map(1:nz) do l
        count = zeros(Int, nx * ny)
        for p in 1:n, c in present[p, l][1]
            count[c] += 1
        end
        cells = findall(>(0), count)
        first = cumsum([1; count[cells]])
        next = zeros(Int, nx * ny)
        next[cells] .= first[1:end-1]
        N = first[end] - 1
        cell, beam, weight = zeros(Int, N), zeros(Int, N), zeros(N)
        slots = [zeros(Int, length(present[p, l][1])) for p in 1:n]
        for p in 1:n
            for (i, (c, w)) in enumerate(zip(present[p, l]...))
                s = next[c]
                next[c] += 1
                cell[s], beam[s], weight[s] = c, p, w
                slots[p][i] = s
            end
        end
        # transverse step of each beam from the previous layer (toward the hohlraum)
        step = [SVector(k[1], k[2]) * ((dz[max(l - 1, 1)] + dz[l]) / 2 / abs(k[3])) for k in kd]
        region = depth[l] > 0 ? 1 : 2
        return _VolumeLayer(zs[l], region, m.throat > 0 ? l : region, step, cells, first, cell, beam, weight,
                            [maximum(present[p, l][2]; init = 0.0) for p in 1:n], slots)
    end
    return _VolumeLattice(n, length(gr), [findfirst(==(b.group), gr)::Int for b in bl], _quad_ids(bl), kz .* h^2,
                          xs, ys, h, layers)
end

# The cells where a beam of intensity f is present on the plane z, within its footprint
# (center and radius), and the fraction of its power in each.
function _present_cells(f, (x0, y0, R), xs, ys, z, h)
    nx = length(xs)
    cells, w = Int[], Float64[]
    within(vs, v) = max(1, floor(Int, (v - R - vs[1]) / h) + 1):min(length(vs), ceil(Int, (v + R - vs[1]) / h) + 1)
    for j in within(ys, y0), i in within(xs, x0)
        I = f(Vec3(xs[i], ys[j], z))
        I > 0 || continue
        push!(cells, i + (j - 1) * nx)
        push!(w, I)
    end
    isempty(w) && return cells, w
    on = findall(>(1e-6 * maximum(w)), w)
    cells, w = cells[on], w[on]
    return cells, w ./ sum(w)
end

# The weights of the entries of a layer and the largest weight of each beam. For dual
# beams they are computed again, with the derivatives, in the cells where the beams are
# present.
_layer_weights(S::_VolumeSetup{Float64}, lay::_VolumeLayer) = lay.weight, lay.peak
function _layer_weights(S::_VolumeSetup{T}, lay::_VolumeLayer) where {T}
    L = S.lattice
    w, peak = zeros(T, length(lay.weight)), zeros(T, L.n)
    Threads.@threads for p in 1:L.n
        f, slots = S.intensity[p], lay.slots[p]
        total = zero(T)
        for s in slots
            w[s] = f(_center(L, lay.z, lay.cell[s]))
            total += w[s]
        end
        for s in slots
            w[s] /= total
            peak[p] = max(peak[p], w[s])
        end
    end
    return w, peak
end

# The march of the setup S at the factors λ (2ng × 2ng, outside then inside). Returns the
# gain of each beam, its centroid shift on the exit layer, the power gained by each group
# in each layer, and the transport error. The exchange between groups in each region (as
# λ) is accumulated into E where it is a matrix.
function _volume_run(S::_VolumeSetup{T}, λ::AbstractMatrix, E = nothing) where {T}
    # The pair coefficients have no derivatives in an optimization over the aims. The
    # exchange then runs with Float64 coefficients, which cost less than duals.
    if _constant(λ) && _constant_pairs(S)
        Sv = _volume_values(S)
        return _volume_march(promote_type(T, eltype(λ)), S, Sv.K, Sv.D, Sv.clamp, ForwardDiff.value.(λ), E)
    end
    return _volume_march(promote_type(T, eltype(λ)), S, S.K, S.D, S.clamp, λ, E)
end

function _volume_march(::Type{T}, S::_VolumeSetup, K0, D, clampv, λ::AbstractMatrix, E) where {T}
    L = S.lattice
    n, ng, nc = L.n, L.ng, length(L.xs) * length(L.ys)
    nz = length(L.layers)
    # φ and φ times the amplification of every beam on the lattice, on the previous layer
    # and on this one. φ = w / (w + 0.01 peak) is zero where the beam is not present.
    fields = ((zeros(T, n, nc), zeros(T, n, nc)), (zeros(T, n, nc), zeros(T, n, nc)))
    G = zeros(T, n)                            # power gained by each beam
    exchange = zeros(T, nz, ng)
    shift = zeros(SVector{2,T}, n)
    transport = zero(T)
    for (l, lay) in enumerate(L.layers)
        o = (lay.region - 1) * ng
        K = K0[lay.coupling]
        Kλ = [K[p, q] * λ[o+L.group[p], o+L.group[q]] for p in 1:n, q in 1:n]
        w, peak = _layer_weights(S, lay)
        amp, dP = zeros(T, length(w)), zeros(T, length(w))
        previous, current = fields[mod1(l, 2)], fields[mod1(l + 1, 2)]
        _volume_layer!(amp, dP, E, L, lay, previous, w, S.P, Kλ, D[lay.coupling], clampv[lay.region], S.nsteps, o)
        if l > 2                               # clear the layer before the previous one
            old = L.layers[l-2]
            for (p, c) in zip(old.beam, old.cell)
                current[1][p, c] = current[2][p, c] = zero(T)
            end
        end
        for (s, (p, c)) in enumerate(zip(lay.beam, lay.cell))
            φ = w[s] / (w[s] + _VOLUME_EDGE * peak[p])
            current[1][p, c] = φ
            current[2][p, c] = φ * amp[s]
            G[p] += dP[s]
            exchange[l, L.group[p]] += dP[s]
        end
        # On the exit layer: the power that the amplification of each beam carries, and the
        # centroid with and without the exchange.
        l == nz || continue
        for p in 1:n
            isempty(lay.slots[p]) && continue
            Pa, Ma, Mw = zero(T), zero(SVector{2,T}), zero(SVector{2,T})
            for s in lay.slots[p]
                x = _center(L, lay.z, lay.cell[s])
                xy = SVector(x[1], x[2])
                Pa += w[s] * amp[s]
                Ma += (w[s] * amp[s]) * xy
                Mw += w[s] * xy
            end
            shift[p] = Ma / Pa - Mw
            transport += S.P[p] * (Pa - 1)
        end
    end
    # The power of each beam after the exchange is its power plus what it gained in the
    # cells, which conserves the total exactly. The amplification on the exit layer carries
    # the interpolation error of the transport between layers; it gives the centroids and
    # the transport error.
    return (; gain = 1 .+ G ./ S.P, shift, exchange, transport = transport - sum(G))
end

# The weight of a cell in the interpolation of the amplification falls to zero where the
# power of the beam in the cell is well below this fraction of its largest value.
const _VOLUME_EDGE = 0.01

# The exchange of one layer: the amplification of every entry after it and the power that
# the entry gains. The number of chunks does not depend on the number of threads, so
# neither do the results.
function _volume_layer!(amp::Vector{T}, dP, E, L::_VolumeLattice, lay::_VolumeLayer, previous, w, P,
                        K::AbstractMatrix{C}, D, clampv, nsteps, o) where {T,C}
    nch = 32
    Es = E === nothing ? nothing : [zero(E) for _ in 1:nch]
    group = L.group .+ o
    most = maximum(diff(lay.first); init = 0)
    Threads.@threads for k in 1:nch
        work = _CellWork(T, C, most, E === nothing ? 0 : size(E, 1))
        for i in k:nch:length(lay.cells)
            entries = lay.first[i]:lay.first[i+1]-1
            x = _center(L, lay.z, lay.cells[i])
            for (j, s) in enumerate(entries)
                p = lay.beam[s]
                amp[s] = _amplification(previous, L, p, x[1] - lay.step[p][1], x[2] - lay.step[p][2])
                work.x[j] = P[p] * w[s] * amp[s]
            end
            length(entries) < 2 && continue
            _load_cell!(work, view(lay.beam, entries), K, D, L.area, group, L.quad)
            _cell_exchange!(work, length(entries), clampv, nsteps, Es === nothing ? nothing : Es[k])
            for (j, s) in enumerate(entries)
                x0 = P[lay.beam[s]] * w[s] * amp[s]
                dP[s] = work.x[j] - x0
                # The amplification of a weak beam that loses power can underflow to zero.
                x0 > 0 && (amp[s] *= work.x[j] / x0)
            end
        end
    end
    Es === nothing || foreach(e -> E .+= e, Es)
    return nothing
end

# The amplification of beam p on the previous layer at (x, y), interpolated between the
# cells where the beam is present. It is 1 where the beam is present in none of the four,
# as before the first layer.
@inline function _amplification((φ, φA)::NTuple{2,Matrix{T}}, L::_VolumeLattice, p, x, y) where {T}
    nx, ny = length(L.xs), length(L.ys)
    fx, fy = (x - L.xs[1]) / L.h + 1, (y - L.ys[1]) / L.h + 1
    i, j = floor(Int, fx), floor(Int, fy)
    (1 <= i < nx && 1 <= j < ny) || return one(T)
    u, v, c = fx - i, fy - j, i + (j - 1) * nx
    b = ((1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v)
    @inbounds begin
        total = b[1] * φ[p, c] + b[2] * φ[p, c+1] + b[3] * φ[p, c+nx] + b[4] * φ[p, c+nx+1]
        total > 0 || return one(T)
        return (b[1] * φA[p, c] + b[2] * φA[p, c+1] + b[3] * φA[p, c+nx] + b[4] * φA[p, c+nx+1]) / total
    end
end
