# This file computes Monte Carlo radiosity, an independent reference for the view factors
# and the radiosity solve, by ray tracing diffuse transport on the facets.

"""
    montecarlo_incident(target, laser_power, receivers; paths = 10_000, batches = 32,
                        reemit = :hit, albedo = albedos(target), seed = 1)
        -> (H, batch)

Element-averaged incident x-ray flux (TW/mm²) on the `receivers` by Monte Carlo
transport, with no view factors, for checking `view_factors` and `solve` against
independent ray tracing. Sources are those of `solve`, `ηPᵢ/Aᵢ` uniform over each
element, from the absorbed laser power `laser_power` (per element). They radiate with the
`emission_exponent` of their [`Material`](@ref), evaluated at the exact angle of each path.

Paths are traced backward from the receivers, by reciprocity of the Lambertian kernel.
Each path starts at a uniform point on the facets of the receiver, in a cosine-weighted
direction, and finds the first facet hit (`closest_hit` over every triangle, apertures
included), whose element contributes its source. The path continues diffusely with its
weight multiplied by the albedo of the element, with Russian roulette below 1/20. It
ends on an aperture (escape), on the back of a one-sided surface, or on a miss. A
closing lip (`aperture(...; closure)`, a `GapClosure`) is the exception among
apertures. Like a surface, it re-emits diffusely the fraction `albedo` of the radiation
that reaches it, its ``α(t) = s α_{after}`` from `albedos(target, time)` as `solve`
uses it, and the rest escapes. The lip has no source. Apertures stay transparent to
laser rays and lines of sight elsewhere, and here the lip plane is the boundary of the
enclosure. `albedo` defaults to the albedos at time 0. `albedos(target, time)` (or the
`albedo` of a solution) gives a comparison with a solve at a later time. The sum of each
path is an unbiased estimate of the incident flux, as a forward photon tally would be,
but every sample is scored on a receiver.

`reemit = :hit` continues from the hit point. This is the transport of the continuum,
with radiosity varying within elements, which is the limit to which the element model
converges. `reemit = :element` continues from a uniform point on the hit element. This
is the element model with exact view factors, visibility included, which `solve` should
reproduce up to its view-factor error.

Geometry is the facets throughout. A `CurvedSurface` is ignored, so the comparison
should use a target with flat elements (the same meshes without surfaces). `H` is the
mean over `batches` independent batches of `paths ÷ batches` paths per receiver.
`batch`, with one row per batch, gives the statistical errors of any functional of `H`.
Batch `b` draws from a separate `Xoshiro` stream (from `seed` and `b`), and batches run
on threads, so the results do not depend on the thread count.
"""
function montecarlo_incident(t::Target, P::AbstractVector, receivers::AbstractVector{<:Integer};
                             paths::Integer = 10_000, batches::Integer = 32, reemit::_Name = :hit,
                             albedo = albedos(t), seed::Integer = 1)
    rs = _sym(reemit)   # a new name, since the threaded loop captures it
    rs in (:hit, :element) || throw(ArgumentError("reemit must be :hit or :element, got :$rs"))
    length(P) == nelements(t) || throw(DimensionMismatch("one laser power per element"))
    S = conversions(t) .* P ./ t.elem_area
    α = collect(Float64, albedo)
    law = Float64[element_material(t, e).emission_exponent for e in 1:nelements(t)]
    nt = ntriangles(t)
    bvh = _sah_bvh(BVH(t.tri_v0, t.tri_e1, t.tri_e2, Int32.(1:nt)))   # apertures included
    # Open apertures end a path, and a closing lip re-emits its albedo like a surface.
    aper = [(c = t.components[t.tri_comp[k]]; c.kind === :aperture && !_transmits(c.material.albedo))
            for k in 1:nt]
    # facet choice by area within each element
    cum = [cumsum(t.tri_area[t.elem_tris[e]]) for e in 1:nelements(t)]
    n = max(1, paths ÷ batches)
    out = zeros(batches, length(receivers))
    Threads.@threads for b in 1:batches
        _mc_batch!(view(out, b, :), t, bvh, aper, cum, S, α, law, receivers, n, rs,
                   Random.Xoshiro(1_000_003 * seed + b))
    end
    return vec(sum(out; dims = 1)) ./ batches, out
end

function _mc_batch!(out, t, bvh, aper, cum, S, α, law, receivers, n, reemit, rng)
    eps = _ray_eps(t)
    for (r, e) in enumerate(receivers)
        acc = 0.0
        for _ in 1:n
            x, nrm = _mc_point(t, cum, e, rng)
            w = 1.0
            while true
                d = _cosine_direction(nrm, rng)
                s, k = closest_hit(bvh, x + eps * nrm, d)
                (k == 0 || aper[k]) && break                  # lost, or out through an open aperture
                dn = dot(d, t.tri_normal[k])
                e2 = dn < 0 ? t.tri_front[k] : t.tri_back[k]
                e2 == 0 && break                              # back of a one-sided surface
                β = law[e2]
                acc += β == 1 ? w * S[e2] : w * S[e2] * (β + 1) / 2 * abs(dn)^(β - 1)
                w *= α[e2]
                w == 0 && break                               # at a black element, or an open lip
                if w < 0.05
                    rand(rng) < 20w || break
                    w = 0.05
                end
                if reemit === :hit
                    x = x + eps * nrm + s * d
                    nrm = dn < 0 ? t.tri_normal[k] : -t.tri_normal[k]
                else
                    x, nrm = _mc_point(t, cum, e2, rng)
                end
            end
        end
        out[r] = acc / n
    end
    return out
end

# Returns a uniform point on the facets of element e, with the normal of its radiating
# side.
function _mc_point(t, cum, e, rng)
    c = cum[e]
    i = min(searchsortedfirst(c, rand(rng) * c[end]), length(c))
    k = t.elem_tris[e][i]
    u, v = rand(rng), rand(rng)
    u + v > 1 && ((u, v) = (1 - u, 1 - v))
    return t.tri_v0[k] + u * t.tri_e1[k] + v * t.tri_e2[k], t.elem_side[e] * t.tri_normal[k]
end

function _cosine_direction(n::Vec3, rng)
    t1, t2 = _ortho_basis(n)
    u, φ = rand(rng), 2π * rand(rng)
    ρ = sqrt(u)
    return ρ * cos(φ) * t1 + ρ * sin(φ) * t2 + sqrt(1 - u) * n
end
