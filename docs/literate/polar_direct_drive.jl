# # Polar direct drive: a published NIF pointing
#
# NIF's beams enter through ports within 50° of the poles, a layout designed for indirect
# drive. To drive a bare capsule directly, polar direct drive (PDD) re-points the beams
# toward the equator and balances the cone powers, so that the sphere's illumination is as
# uniform as the port layout allows. Barlow et al. (Phys. Rev. Lett. 133, 175101, 2024;
# Ba24 below) optimized such a pointing with a genetic algorithm and published it as their
# "Optimized Config" (OC). For each cone, their Table I lists the aim point on the capsule
# surface, a defocus, and a power.
#
# One term in the Ba24 fitness function is σ₁, the rms deviation of the vacuum illumination
# on the 1.1 mm sphere relative to its mean, taken over spherical-harmonic degrees l ≤ 30.
# The OC reaches σ₁ = 6.03% (their Table II). This tutorial builds the OC on a bare sphere,
# computes σ₁, its mode spectrum, and its split into m = 0 and m ≠ 0 parts with Briareus,
# and compares the results with Ba24. Along the way, it introduces the spherical pointing
# fields in [`GroupPointing`](@ref) and the capsule-frame metrics [`mode_rms`](@ref) and
# [`mode_power`](@ref).
#
# The comparison is a documented example rather than a test, for three reasons. Ba24's
# best-focus spots are unpublished internal models in their ray tracer, Ifriit, whereas
# Briareus uses the public LMF-measured fits. The Briareus defocus model also differs from
# theirs. Finally, the illumination omits cross-beam energy transfer (CBET), as σ₁ does.
# Within those limits, the tutorial settles how to read the Table I angles, measures how far
# the spot model moves σ₁, and checks Briareus on this facility case against an independent
# quadrature. The example `examples/ba24_pdd_optimization.jl` runs a pointing optimization
# that starts from the OC.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers

# ## The target and the metric
#
# A bare sphere is a one-component target. An icosphere with subdivision `n` has `20n²`
# triangles, so `n = 30` gives 18 000 elements with edges of about 40 µm on R = 1.1 mm.
# Element values average the illumination over each facet, which lowers σ by about 0.5% at
# `n = 30`. This error is second order in the element size, and a Richardson extrapolation
# from `n = 20` and `n = 30` removes it. [`ylm_weights`](@ref) projects any per-element
# field onto real spherical harmonics up to l = 30 using exact facet solid angles, and the
# code below builds these weights once per mesh.

R, L = 1.1, 30
sphere(n) = Target(Component(:capsule, icosphere_mesh(R; n), Material(:CH);
                             surface = SphereSurface(R)))
meshes = map((20, 30)) do n
    t = sphere(n)
    (; n, t, W = ylm_weights(t, collect(1:nelements(t)); lmax = L))
end
target = meshes[2].t
@printf("%d and %d elements\n", nelements(meshes[1].t), nelements(target))

# A deposition on the sphere models hard-sphere illumination. Rays travel in straight
# lines, and each ray deposits the incident intensity times the cosine of the incidence
# angle, ``I\cos\psi``, where it first strikes the sphere. Applied to the flux
# coefficients, [`mode_rms`](@ref) returns the rms deviation relative to the mean over
# ``1 \le l \le 30``, and [`mode_power`](@ref) returns the spectrum ``σ_l``. Both quantities
# split into a zonal part (m = 0) and a remainder (m ≠ 0). The zonal part is the azimuthal
# average, which the cone polar angles and powers determine, and the m ≠ 0 part arises
# because the beams are discrete in azimuth.

function modes(m, op, beams; kw...)
    dep = deposit(op, beams; kw...)
    c = m.W * (dep.element ./ m.t.elem_area)
    (; σ = mode_rms(c, L), zero = mode_rms(c, L; m = :zero), nonzero = mode_rms(c, L; m = :nonzero),
       σl = mode_power(ylm_matrix(c, L)), absorbed = sum(dep.element) / dep.delivered,
       field = dep.element ./ m.t.elem_area)
end
richardson(a, b) = ((30 / 20)^2 * b - a) / ((30 / 20)^2 - 1)

# ## The Optimized Config
#
# For each cone pair, Ba24's Table I lists the aim point's polar angle and azimuthal offset
# on the 1.1 mm sphere, a defocus, and a power as a percentage of 4 TW per quad. According
# to the caption, the polar angle is measured from the pole and the offset from the port
# azimuth. These definitions match the `:theta_s` and `:dphi_s` fields of `GroupPointing`
# with `radius = R`, which place the aim at the sphere point with those angles. In the
# lower hemisphere, `GroupPointing` mirrors the aim to ``180° - \theta_s`` and keeps the
# offset in the same sense, matching Ba24's choice of offsets that rotate in the same
# direction in both hemispheres. The loop below lists the port, aim, defocus, and power for
# one upper-hemisphere quad in each cone.

oc = Dict(:inner23 => (6.36, 52.02, 8.22, 66.26), :inner30 => (14.95, 160.75, 9.07, 66.26),
          :outer44 => (52.48, -12.14, 4.67, 95.05), :outer50 => (85.62, 6.90, 6.83, 82.88))
p = GroupPointing(nif_quads(); fields = (:theta_s, :dphi_s, :defocus, :power), radius = R)
x_oc = reduce(vcat, [[oc[k][1], oc[k][2], oc[k][3], 4 * oc[k][4] / 100] for k in p.keys])
quads = apply(p, x_oc)
for k in p.keys
    q = quads[findfirst(b -> b.group == k && b.port[3] > 0, quads)]
    θ, φ = port_angles(q)
    @printf("%-8s port (%5.1f°, %6.2f°) -> aim (%5.2f°, %6.2f°), defocus %.2f mm, %.2f TW/quad\n",
            k, θ, φ, acosd(q.aim[3] / R), mod(atand(q.aim[2], q.aim[1]), 360), q.defocus, q.power)
end

# Ba24 assume that the four beams in a quad overlap exactly at the aim point, with the
# beams re-pointed after defocusing. The `oc_beams` function below therefore builds all 192
# NIF beams. Each beam enters along its port direction and takes its quad's aim and defocus
# together with a quarter of the quad power.

quad_of = Dict(q.quad => q for q in quads)
function oc_beams(; spot = b -> b.spot, defocus = q -> q.defocus, aims = Dict(q.quad => q.aim for q in quads))
    map(nif_beams()) do b
        q = quad_of[b.quad]
        remake(b; aim = aims[b.quad], defocus = defocus(q), power = q.power / 4, spot = spot(b))
    end
end
beams = oc_beams()
length(beams)

# ## Two spot models
#
# **The Briareus beams.** The best-focus spots are the LMF-measured fits to the continuous
# phase plate (CPP) spots in [`nif_spot`](@ref), which are elliptical super-Gaussians of
# orders 4.5–8. A defocus blurs the best-focus profile over each beam's f/20.7 cone using
# geometric optics, which is in substance the model of Cok et al. (Phys. Plasmas 15,
# 082705, 2008). Best focus lies beyond the aim point, at a distance equal to the defocus.
#
# **Ba24's beams, emulated.** Ba24 treat each beam as a plane wave whose super-Gaussian 1/e
# radii grow linearly with defocus, ``w(d) = w_0 (1 + \kappa d)``. Their appendix gives
# κ = 0.30, 0.40, 0.80, and 0.95 per 50 mm for the 23.5°, 30°, 44.5°, and 50° cones, fitted
# to pF3D simulations. The emulation takes the same LMF fits as ``w_0``, scales the radii
# explicitly, sets the defocus to zero, and makes the beams collimated (`ncone = 1`).

κ = Dict(:inner23 => 0.30 / 50, :inner30 => 0.40 / 50, :outer44 => 0.80 / 50, :outer50 => 0.95 / 50)
grown(b) = (g = 1 + κ[b.group] * quad_of[b.quad].defocus; with_axes(b.spot, g * b.spot.a, g * b.spot.b))
emulated = oc_beams(; spot = grown, defocus = q -> 0.0)

# A [`DepositionOperator`](@ref) depends only on the target and the ports, so the code
# builds one operator per mesh and beam model and reuses it for every pointing below. The
# output lists σ₁ on both meshes, its extrapolated value with the zonal and m ≠ 0 parts,
# and the absorbed fraction.

ops = [(; native = DepositionOperator(m.t, beams), plane = DepositionOperator(m.t, beams; ncone = 1))
       for m in meshes]
native = [modes(m, o.native, beams) for (m, o) in zip(meshes, ops)]
plane = [modes(m, o.plane, emulated) for (m, o) in zip(meshes, ops)]
for (name, r) in (("Briareus beams", native), ("Ba24 emulated", plane))
    @printf("%-15s σ₁ = %.3f%% (n = 20), %.3f%% (n = 30), %.3f%% extrapolated; m = 0 %.3f%%, m ≠ 0 %.3f%%; absorbed %.3f\n",
            name, 100r[1].σ, 100r[2].σ, 100richardson(r[1].σ, r[2].σ),
            100richardson(r[1].zero, r[2].zero), 100richardson(r[1].nonzero, r[2].nonzero), r[2].absorbed)
end

# The Briareus beams give σ₁ ≈ 6.6%, and the emulated beams give 7.9%, compared with 6.03%
# in Ba24. In both models, the zonal part dominates. The absorbed fraction, 0.92–0.94, is
# the fraction of the light that strikes the sphere. The rest passes beside the sphere,
# because the model includes no plasma.

# ## An independent check
#
# For collimated beams, the illumination has a closed form at every point on the sphere.
# Each beam whose port faces a point ``\hat s`` illuminates that point. The intensity there
# is the beam's super-Gaussian, evaluated at the point's distance from the beam axis and
# multiplied by ``\hat s \cdot \hat U`` to give the projected intensity.
#
# The `plane_wave_modes` function below computes the coefficients up to l = 30 with a
# 256-node Gauss–Legendre rule in ``\mu = \cos\theta`` and a 512-point trapezoid rule in φ.
# It evaluates the normalized associated Legendre functions by recurrence. This code shares
# nothing with the deposition operator or the mode weights. It can also return the
# *incident* intensity ``I`` without the cosine factor, which `deposit` does not provide.

function gauss_legendre(n)
    x, w = zeros(n), zeros(n)
    for i in 1:n
        z, dp = cos(π * (i - 0.25) / (n + 0.5)), 0.0
        for _ in 1:100
            p0, p1 = 1.0, z
            for k in 2:n
                p0, p1 = p1, ((2k - 1) * z * p1 - (k - 1) * p0) / k
            end
            dp = n * (z * p1 - p0) / (z^2 - 1)
            δ = p1 / dp
            z -= δ
            abs(δ) < 1e-15 && break
        end
        x[i], w[i] = z, 2 / ((1 - z^2) * dp^2)
    end
    return x, w
end

function legendre_normalized!(P, μ)          # P[l+1, m+1] = P̄_lm(μ), ∫ P̄² dμ = 1
    s = sqrt(max(0.0, 1 - μ^2))
    P[1, 1] = sqrt(0.5)
    for m in 0:L
        m > 0 && (P[m+1, m+1] = -sqrt((2m + 1) / (2m)) * s * P[m, m])
        m < L && (P[m+2, m+1] = sqrt(2m + 3) * μ * P[m+1, m+1])
        for l in m+2:L
            P[l+1, m+1] = sqrt((4l^2 - 1) / (l^2 - m^2)) *
                          (μ * P[l, m+1] - P[l-1, m+1] / sqrt((4(l - 1)^2 - 1) / ((l - 1)^2 - m^2)))
        end
    end
    return P
end

function plane_wave_modes(beams; incident = false, nμ = 256, nφ = 512)
    spots = map(beams) do b
        θ, φ = port_angles(b)
        U = [sind(θ) * cosd(φ), sind(θ) * sind(φ), cosd(θ)]
        eθ, eφ = [cosd(θ) * cosd(φ), cosd(θ) * sind(φ), -sind(θ)], [-sind(φ), cosd(φ), 0.0]
        sp = b.spot
        ea = cos(sp.angle) * eθ + sin(sp.angle) * eφ
        n = sp.order
        (; U, aim = collect(b.aim), ea, eb = cross(U, ea), sp.a, sp.b, n,
           w = b.power * n / (2π * sp.a * sp.b * Briareus.gamma(2 / n)))
    end
    function I(s)
        v = 0.0
        for g in spots
            c = dot(g.U, s)
            c > 0 || continue
            d = R * s - g.aim
            v += g.w * exp(-((dot(d, g.ea) / g.a)^2 + (dot(d, g.eb) / g.b)^2)^(g.n / 2)) * (incident ? 1 : c)
        end
        return v
    end
    xg, wg = gauss_legendre(nμ)
    P = zeros(L + 1, L + 1)
    A = zeros(ComplexF64, L + 1, L + 1)
    vals = zeros(nφ)
    for (μ, wμ) in zip(xg, wg)
        st = sqrt(1 - μ^2)
        Threads.@threads for j in 1:nφ
            vals[j] = I([st * cospi(2(j - 1) / nφ), st * sinpi(2(j - 1) / nφ), μ])
        end
        legendre_normalized!(P, μ)
        for m in 0:L
            F = sum(vals[j] * cispi(-2m * (j - 1) / nφ) for j in 1:nφ) / nφ
            for l in m:L
                A[l+1, m+1] += wμ * sqrt(2π) * F * P[l+1, m+1]
            end
        end
    end
    zonal = [abs(A[l+1, 1]) / abs(A[1, 1]) for l in 0:L]
    rest = [sqrt(2sum(abs2, A[l+1, 2:l+1]; init = 0.0)) / abs(A[1, 1]) for l in 0:L]
    rms(v) = sqrt(sum(abs2, v[2:end]))
    return (; σ = rms(hypot.(zonal, rest)), zero = rms(zonal), nonzero = rms(rest), σl = hypot.(zonal, rest))
end

reference = plane_wave_modes(emulated)
incident = plane_wave_modes(emulated; incident = true)
@printf("plane-wave quadrature: σ₁ = %.4f%% (m = 0 %.4f%%, m ≠ 0 %.4f%%); Briareus extrapolated %.4f%%\n",
        100reference.σ, 100reference.zero, 100reference.nonzero, 100richardson(plane[1].σ, plane[2].σ))
@printf("max |Δσ_l|: n = 20 %.1e, n = 30 %.1e, extrapolated %.1e (units of the mean)\n",
        maximum(abs.(plane[1].σl .- reference.σl)), maximum(abs.(plane[2].σl .- reference.σl)),
        maximum(abs.(richardson.(plane[1].σl, plane[2].σl) .- reference.σl)))
@printf("incident intensity I instead of I cos ψ: σ₁ = %.2f%%\n", 100incident.σ)

# The Briareus spectrum converges to the quadrature at second order in the element size.
# From n = 20 to n = 30, the largest error falls by a factor of 2.2, close to the expected
# (30/20)² = 2.25. The extrapolated σ₁ agrees with the quadrature value to 6 parts in 10⁵.
# With the incident intensity, σ₁ is 14%, far from the 6.03% in Ba24. The Ba24 σ₁ is
# therefore computed from the projected (absorbed) intensity, which is the quantity that the
# hard-sphere deposition returns.

# ## Which azimuth reading
#
# The Ba24 methods section describes the pointing differently from the table caption. It
# measures each aim relative to the sphere point nearest the quad's port, as an angle away
# from that point and a direction around it. Their code, Polaris, first rotates the port's
# surface point by that angle and then rotates the result about the port axis by the
# offset. Polaris defines this rotation in the lower hemisphere and mirrors it to the upper
# one. Under this reading, the 85.62° listed in Table I for the 50° cone would aim those
# beams 85.6° away from their ports, near the limb of the sphere as seen from those ports.

function about_port(q)
    θp, φp = port_angles(q)
    U = q.port
    eθ, eφ = Briareus.port_basis(U)
    toward_equator = U[3] > 0 ? eθ : -eθ
    θo, ψ = oc[q.group][1], oc[q.group][2]
    d = -cosd(ψ) * toward_equator + sind(ψ) * eφ     # Polaris's lower-hemisphere frame, mirrored
    return R * (cosd(θo) * U + sind(θo) * d)
end
aims_b = Dict(q.quad => about_port(q) for q in quads)
reading_b = (; native = modes(meshes[2], ops[2].native, oc_beams(; aims = aims_b)),
             plane = modes(meshes[2], ops[2].plane, oc_beams(; aims = aims_b, spot = grown, defocus = q -> 0.0)))
@printf("about the port: σ₁ = %.0f%% (Briareus beams), %.0f%% (Ba24 emulated), n = 30\n",
        100reading_b.native.σ, 100reading_b.plane.σ)

# With the aims placed about the port, the outer beams graze the sphere and σ₁ exceeds
# 100%. Two variants of this reading give 145% and 30% with the emulated spots. The first
# variant uses Polaris's other hemisphere convention, and the second counts the direction
# from the side that faces the equator. The caption reading, with the polar angle from the
# pole and the azimuthal offset from the port, is the only one that comes close to 6.03%.
#
# The caption reading also places the cones in the usual PDD arrangement: the inner cones
# near the pole, one outer cone at mid-latitude, and the other near the equator. It is
# therefore the published design, and `:theta_s` and `:dphi_s` implement it. Reversing the
# offset sense in the lower hemisphere changes σ₁ by 0.3 points, all of it in the m ≠ 0
# part, so σ₁ cannot fix the sense. Ba24's statement that the offsets rotate in the same
# direction in both hemispheres settles it.

# ## How much the spots matter
#
# Because Ba24's best-focus spots are unpublished, the comparison depends on how far σ₁
# moves when the spots vary within a plausible range. The first loop below scales all
# emulated spots by ±10%. The second replaces their super-Gaussian orders with a common
# order and keeps the 1/e radii unchanged.

for s in (0.9, 1.1)
    r = modes(meshes[2], ops[2].plane, oc_beams(; spot = b -> (g = grown(b); with_axes(g, s * g.a, s * g.b)),
                                                defocus = q -> 0.0))
    @printf("spots × %.1f: σ₁ = %.2f%% (m = 0 %.2f%%, m ≠ 0 %.2f%%)\n", s, 100r.σ, 100r.zero, 100r.nonzero)
end
for n in (3.0, 4.0)
    r = modes(meshes[2], ops[2].plane, oc_beams(; spot = b -> (g = grown(b);
                                                                SuperGaussianSpot(g.a, g.b; order = n, angle = g.angle)),
                                                defocus = q -> 0.0))
    @printf("order %.0f: σ₁ = %.2f%% (m = 0 %.2f%%, m ≠ 0 %.2f%%)\n", n, 100r.σ, 100r.zero, 100r.nonzero)
end

# A 10% change in spot size, in either direction, raises σ₁ by 0.9 to 1.4 points. The LMF
# spot size therefore lies near the σ₁ minimum for the OC, which suggests that Ba24's spots
# are about the same size. The profile steepness matters more: order-3 spots with the same
# 1/e radii bring the emulated σ₁ to the Ba24 value. Because the OC was optimized for the
# Ba24 spots, their σ₁ sits at an optimum that other spots need not share. The Briareus
# values of 6.6–7.9% lie within the spread that the unpublished spots allow.
#
# The absorption convention matters even more. The `absorption` keyword of `deposit`
# applies the thin-corona absorption weight
# ``\eta_a(\psi) = 1 - (1 - \eta_\perp)^{\cos^3\psi}`` from Murakami and Nishi (Matter
# Radiat. Extremes 2, 55, 2017), which reduces the contribution of oblique light near the
# equator. The value η⊥ = 0.9 comes from Murakami and Nishi, not from Ba24.

ηa = modes(meshes[2], ops[2].native, beams; absorption = 0.9)
@printf("absorbed with η⊥ = 0.9: σ₁ = %.2f%%, absorbed fraction %.3f\n", 100ηa.σ, ηa.absorbed)

# With this weight, σ₁ more than doubles, because the OC drives the equator with grazing
# light that the weight discounts. Ba24's σ₁ uses the vacuum intensity without such a
# weight. The thin-corona weight also underestimates grazing absorption in coronas with a
# finite density scale length. At sin ψ = 0.9 and a scale length of 0.1 critical radii, ray
# tracing through a spherical exponential corona absorbs 0.33 of the ray power, whereas the
# weight gives 0.18.

# ## The illumination
#
# The upper panels show the two models side by side on equal-area (Hammer) maps, with the
# field normalized to its mean and the north pole at the top. The lower panel plots both
# spectra together with the plane-wave quadrature for the emulated beams. The discrete
# outer-cone spots near the equator form the m ≠ 0 part. The f-cone blur in the Briareus
# defocus model smooths these spots more than the linear radius growth in Ba24 does.

fig = Figure(size = (900, 640))
for (j, (title, r)) in enumerate((("Briareus beams (f-cone defocus)", native[2]),
                                 ("Ba24 spots emulated (plane waves)", plane[2])))
    ax = sphere_axis(fig[1, j]; title)
    hm = sphere_heatmap!(ax, sphere_map(target, r.field ./ (sum(r.field .* target.elem_area) / sum(target.elem_area)),
                                        :capsule); colormap = :inferno, colorrange = (0.7, 1.3))
    j == 2 && Colorbar(fig[1, 3], hm; label = "I cos ψ / mean")
end
ax = Axis(fig[2, 1:3]; xlabel = "degree l", ylabel = "σ_l (% of the mean)", yscale = log10,
          xticks = 0:2:30, limits = (0.5, 30.5, 1e-2, 10))
scatterlines!(ax, 1:L, 100 .* max.(native[2].σl[2:end], 1e-4); label = "Briareus beams")
scatterlines!(ax, 1:L, 100 .* max.(plane[2].σl[2:end], 1e-4); label = "Ba24 emulated")
scatter!(ax, 1:L, 100 .* max.(reference.σl[2:end], 1e-4); marker = :xcross, color = :black,
         label = "plane-wave quadrature (emulated)")
axislegend(ax; position = :rt)
fig

# The odd degrees have no zonal part, because every cone has polar angles and powers that
# are mirrored about the equator. The odd degrees that remain, l = 9, 11, and 13 at about
# 1%, come entirely from the m ≠ 0 part. NIF's lower ports are the upper ports rotated
# about a horizontal axis rather than mirrored, so the spots in the two hemispheres sit at
# different azimuths.

# ## Optimizing from the OC
#
# The OC is not a pure σ₁ minimum. Ba24's fitness also rewards a uniform ablation pressure
# in a 4-ns plasma with CBET and a high mean pressure, which Briareus cannot yet compute.
# The example `examples/ba24_pdd_optimization.jl` therefore minimizes only σ₁ over Ba24's
# 16 parameters, within their bounds. For each cone, the parameters are ``θ_s``,
# ``Δφ_s``, a defocus of 0–10 mm, and a power of 2–4 TW/quad, and the example uses the
# Briareus beams on the n = 20 sphere.
#
# L-BFGS-B with ForwardDiff gradients through `deposit` reduces σ₁ from 6.49% to 2.61% in
# 50 evaluations and to 2.11% in 229, which takes a few minutes on a desktop. Each
# gradient costs about four evaluations. Nelder–Mead needs about 700 evaluations to reach
# 2.1%, and a particle swarm reaches 2.5% in 1 200. Four random starts end at 2.4–5.3%
# after 75 evaluations each, so σ₁ has several optima. Ba24 report that their genetic
# algorithm with coordinate descent needs more than 10 000 evaluations to converge with σ₁
# as the only objective.

# ## Briareus against Ba24
#
# | quantity | Ba24 | Briareus beams | Ba24 spots emulated | likely cause of the difference |
# |---|---|---|---|---|
# | σ₁ (l ≤ 30) | 6.03% | 6.57% | 7.87% | best-focus spots (Ifriit internal vs LMF fits): ±10% in size adds ~1 point, order 3 gives 6.0% |
# | σ₁, m = 0 | n/a | 5.27% | 6.94% | the cone balance at the poles and equator, through the spot widths |
# | σ₁, m ≠ 0 | n/a | 3.93% | 3.71% | discrete quads near the equator |
# | dominant modes | Fig. 2a (figure only) | l = 8, 6, 4 | l = 4, 10, 6 | defocus convention: f-cone blur vs linear radius growth |
# | absorbed fraction | 77% (3-D, with plasma and CBET) | 93.6% (vacuum, light meeting the sphere) | 92.4% | no plasma, no CBET here |
#
# The Briareus values are extrapolated from n = 20 and n = 30. The Briareus beams come
# within 0.5 points of the Ba24 σ₁, and the emulated beams come within 1.8 points. The
# measured spot sensitivity exceeds both differences, so the comparison supports both the
# caption reading of Table I and the Briareus hard-sphere deposition. It cannot calibrate
# either model, and the package does not use it for calibration.

# ## What this checks
#
# - Read as the caption states, with the polar angle from the pole and the azimuthal offset
#   from the port azimuth, Ba24's Table I gives σ₁ = 6.57% with the Briareus beams and
#   7.87% with the emulated Ba24 defocus, compared with 6.03% in Ba24. Read about the
#   port, as their methods section and code describe the search parameters, the table gives
#   30–150%. The caption reading is therefore the published design, and the `:theta_s` and
#   `:dphi_s` fields of `GroupPointing` implement it.
# - For the emulated (collimated) beams, the Briareus spectrum ``σ_l`` (l ≤ 30) matches an
#   independent plane-wave quadrature to 3.3e-4 of the mean at n = 30 and to 4e-6 after
#   extrapolation, and σ₁ matches to 6e-5 relative. The error converges at second order in
#   the element size, as in the analytic cases of the test suite (Skupsky–Lee, Temporal et
#   al. 2014, Murakami and Nishi 2017).
# - σ₁ measures the projected intensity ``I\cos\psi``. The incident intensity gives
#   σ₁ = 14.25%, and the thin-corona absorption weight at η⊥ = 0.9 gives 14.36%.
# - The difference from Ba24 lies within the spot-model uncertainty. A ±10% change in spot
#   size adds about one point to σ₁, and order-3 spots give 6.0%. Ba24's numbers serve
#   only as a comparison and never as a fit target.
