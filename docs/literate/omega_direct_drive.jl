# # Direct-drive illumination uniformity on OMEGA
#
# In symmetric direct drive, laser beams irradiate a spherical capsule from all sides.
# OMEGA has 60 beams whose ports sit at the vertices of a truncated icosahedron, the
# soccer-ball pattern. A phase plate in each beam shapes its spot into a
# super-Gaussian, and the 60 spots overlap on the target. Even with well-chosen spots,
# discrete beams leave a residual nonuniformity in the absorbed intensity. Beam power
# imbalance, pointing errors, and target position errors add to it at low modes.
#
# This tutorial computes OMEGA's illumination nonuniformity on a bare sphere, together
# with its mode spectrum. The nonuniformity ``\sigma_\mathrm{rms}`` is the rms of the
# absorbed intensity relative to its mean over the spherical-harmonic degrees
# ``1 \le l \le 30``. The tutorial checks both quantities against the separable solution
# of Skupsky and Lee and maps ``\sigma_\mathrm{rms}`` against the super-Gaussian order and
# the ratio of beam radius to target radius. It then propagates beam-to-beam power
# imbalance, pointing errors, and target offset into ``\sigma_\mathrm{rms}``.
#
# The [Polar direct drive: a published NIF pointing](@ref) tutorial treats the other case,
# in which beams from indirect-drive ports are re-pointed toward the equator. This tutorial
# uses [`omega_ports`](@ref), [`omega_beams`](@ref), and [`omega_spot`](@ref), the
# hard-sphere deposition from a [`DepositionOperator`](@ref), and [`enclosed_radius`](@ref).
# The capsule-frame metrics [`mode_rms`](@ref) and [`mode_power`](@ref) measure the
# nonuniformity.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
using Random
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The beams and the target
#
# [`omega_ports`](@ref) returns the 60 beam directions in a frame whose ``z`` axis passes
# through the centers of two opposite pentagonal faces of the truncated icosahedron.
# OMEGA hohlraums use the same frame (the P6–P7 axis). The frame is not tied to chamber
# coordinates, which a symmetric implosion does not need. The beams form four cones in
# each hemisphere:

ports = omega_ports()
for g in (:cone1, :cone2, :cone3, :cone4)
    θs = [p.theta for p in ports if p.group === g && p.theta < 90]
    @printf("%s: %2d beams per hemisphere at θ = %.3f°\n", g, length(θs), θs[1])
end

# The target is an 860 µm diameter sphere, the nominal size of OMEGA implosion targets. The
# spot comes from the `:SG4` phase plate in [`omega_spot`](@ref). It is a super-Gaussian
# ``I \propto \exp[-(r/r_0)^n]`` with ``r_0 = 0.36`` mm and ``n = 4.2``, taken from the
# OMEGA Users' Guide. The beam radius ``R_b`` is the radius of the circle that encloses 95%
# of the beam energy, following the definition of Igumenshchev et al. (Phys. Plasmas 19,
# 056314, 2012). [`enclosed_radius`](@ref) returns this radius in units of ``r_0``:

Rt = 0.43                                          # target radius (mm)
sg4 = omega_spot(:SG4)
Rb(sp) = sp.a * enclosed_radius(sp.order, 0.95)
@printf("SG4: R_b = %.1f µm, R_b/R_t = %.3f\n", 1e3Rb(sg4), Rb(sg4) / Rt)

# The SG4 plate therefore fills the target with ``R_b/R_t \approx 1``, the usual choice for
# symmetric implosions on OMEGA (Igumenshchev et al. 2012). Every beam is aimed at the
# target center and carries 0.5 TW. A bare sphere is a one-component target, and deposition
# on it is hard-sphere illumination. Rays travel in straight lines, and the sphere absorbs
# ``I\cos\psi``, the incident intensity times the incidence-angle cosine, where each ray
# first strikes it.
#
# The beams here are collimated (`ncone = 1`), which matches the parallel rays of the
# analytic models below. A later section shows the effect of OMEGA's f/6.7 cone. A
# [`DepositionOperator`](@ref) depends only on the target and the ports, so the code builds
# one operator per mesh and reuses it for every spot, power, and aim below.

beams = omega_beams(; cones = :all, spot = sg4, power = 0.5)
L = 30
sphere(n) = Target(Component(:capsule, icosphere_mesh(Rt; n), Material(:CH);
                             surface = SphereSurface(Rt)))
meshes = map((20, 30)) do n
    t = sphere(n)
    (; n, t, W = ylm_weights(t, collect(1:nelements(t)); lmax = L),
     op = DepositionOperator(t, beams; ncone = 1))
end
@printf("%d and %d elements\n", nelements(meshes[1].t), nelements(meshes[2].t))

# [`mode_rms`](@ref) computes the rms relative to the mean over ``1 \le l \le L`` from the
# real-harmonic coefficients of the absorbed intensity, and [`mode_power`](@ref) returns the
# spectrum ``\sigma_l``. The `modes` function below returns both, together with the field,
# its coefficients, and the absorbed fraction. The element representation smooths the
# field at second order in the element size. Richardson extrapolation from the two meshes
# therefore estimates the continuum limit.

function modes(m, beams)
    dep = deposit(m.op, beams)
    field = dep.element ./ m.t.elem_area
    c = m.W * field
    return (; c, field, σ = mode_rms(c, L), σl = mode_power(ylm_matrix(c, L)),
            absorbed = sum(dep.element) / dep.delivered)
end
richardson(a, b) = ((30 / 20)^2 .* b .- a) ./ ((30 / 20)^2 - 1)
nominal = [modes(m, beams) for m in meshes]
@printf("σ_rms = %.4f%% (n = 20), %.4f%% (n = 30), %.4f%% extrapolated; absorbed fraction %.4f\n",
        100nominal[1].σ, 100nominal[2].σ, 100richardson(nominal[1].σ, nominal[2].σ), nominal[2].absorbed)

# ## The separable solution
#
# When identical axisymmetric beams are all aimed at the center of a sphere, the
# illumination separates (Skupsky and Lee, J. Appl. Phys. 54, 3662, 1983). One beam along
# ``\hat U`` illuminates the sphere with
# ``f(\hat s\cdot\hat U) = \sum_l a_l P_l(\hat s\cdot\hat U)``, and the sum over beams has
# the spectrum
#
# ```math
# \sigma_l = \left|\frac{a_l}{a_0}\right| \frac{G_l}{\sqrt{2l+1}}, \qquad
# G_l^2 = \frac{1}{N^2}\sum_{i,j} P_l(\hat U_i\cdot\hat U_j).
# ```
#
# The beam factor ``a_l`` depends only on the spot and the target. For a collimated beam,
# ``f(\cos\theta) = I_L(R_t\sin\theta)\cos\theta`` on the lit hemisphere. The geometric
# factor ``G_l`` depends only on the ports. The code below computes both factors with a
# Gauss–Legendre rule and the Legendre recurrence, which share no code with the deposition
# or the mode weights.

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
function legendre(lmax, x)                           # P_0(x) … P_lmax(x)
    P = zeros(lmax + 1)
    P[1] = 1.0
    lmax > 0 && (P[2] = x)
    for l in 2:lmax
        P[l+1] = ((2l - 1) * x * P[l] - (l - 1) * P[l-1]) / l
    end
    return P
end
XG, WG = gauss_legendre(2000)
function beam_factor(sp)                             # a_l of one centered collimated beam
    a = zeros(L + 1)
    for (x, w) in zip(XG, WG)
        θ = π / 4 * (1 + x)                          # θ ∈ (0, π/2)
        f = exp(-(Rt * sin(θ) / sp.a)^sp.order) * cos(θ) * sin(θ)
        a .+= (2 .* (0:L) .+ 1) ./ 2 .* (w * π / 4 * f) .* legendre(L, cos(θ))
    end
    return a
end
U = [b.port for b in beams]
G = sqrt.(abs.(sum(legendre(L, clamp(dot(u, v), -1, 1)) for u in U, v in U))) ./ length(U)
separable(sp) = (a = beam_factor(sp); [abs(a[l+1] / a[1]) * G[l+1] / sqrt(2l + 1) for l in 0:L])
σ_rms(σl) = sqrt(sum(abs2, σl[2:end]))
@printf("degrees l ≤ %d with G_l > 0: %s\n", L, join([l for l in 1:L if G[l+1] > 1e-6], ", "))

# The 60 directions cancel every degree below ``l = 6`` exactly, along with most degrees
# above it. Only the degrees that the icosahedral group leaves invariant survive, and the
# spot then sets the amplitude of each surviving degree. The code below compares the
# deposition with the separable solution degree by degree:

ref = separable(sg4)
errs = [maximum(abs.(r.σl .- ref)) for r in nominal]
@printf("separable σ_rms = %.5f%%; Briareus extrapolated %.5f%% (%+.1e relative)\n", 100σ_rms(ref),
        100richardson(nominal[1].σ, nominal[2].σ), richardson(nominal[1].σ, nominal[2].σ) / σ_rms(ref) - 1)
@printf("largest degrees: %s\n", join((@sprintf("l = %d (%.4f%%)", l - 1, 100ref[l]) for l in sortperm(ref[2:end]; rev = true)[1:3] .+ 1), ", "))
@printf("max_l |Δσ_l| (units of the mean): n = 20 %.1e, n = 30 %.1e (ratio %.2f), extrapolated %.1e\n",
        errs..., errs[1] / errs[2], maximum(abs.(richardson(nominal[1].σl, nominal[2].σl) .- ref)))
@printf("absorbed fraction %.6f, power of one beam inside the target disk %.6f\n",
        nominal[2].absorbed, enclosed_fraction(sg4, Rt / sg4.a))

# Only even degrees survive, because the port set is symmetric under inversion. Among the
# even degrees, only those that the icosahedral group leaves invariant remain: 6, 10, 12,
# 16, 18, and every even degree from 20 on. Briareus reproduces the separable spectrum
# within 1e-5 of the mean at every degree, and the extrapolated ``\sigma_\mathrm{rms}``
# agrees within 6e-4 relative.
#
# On the hard sphere, each beam deposits the part of its spot power that falls inside the
# projected disk of the target, which is 96.3% for SG4. The absorbed fraction matches this
# value within the mesh error. The figure below shows the illumination map and its
# spectrum.

fig = Figure(size = (900, 640))
ax = sphere_axis(fig[1, 1]; title = "SG4 on an 860 µm sphere")
field = nominal[2].field ./ (sum(nominal[2].field .* meshes[2].t.elem_area) / sum(meshes[2].t.elem_area))
hm = sphere_heatmap!(ax, sphere_map(meshes[2].t, field, :capsule); colormap = :inferno)
Colorbar(fig[1, 2], hm; label = "I cos ψ / mean")
ax = Axis(fig[2, 1:2]; xlabel = "degree l", ylabel = "σ_l (% of the mean)", yscale = log10,
          xticks = 0:2:30, limits = (0.5, 30.5, 1e-5, 1))
nz(v) = max.(v, 1e-6)
scatterlines!(ax, 1:L, 100 .* nz(nominal[2].σl[2:end]); label = "Briareus, n = 30")
scatter!(ax, 1:L, 100 .* nz(ref[2:end]); marker = :xcross, color = :black, markersize = 12,
         label = "separable solution")
axislegend(ax; position = :lt)
fig

# The SG4 nonuniformity on an 860 µm target is 0.19% rms through ``l = 30``. Almost all of
# it lies in ``l = 10``, followed by ``l = 18`` and ``l = 16``. Igumenshchev et al. (Phys.
# Plasmas 24, 056307, 2017) identify OMEGA beam overlap as the source of a dominant
# ``l = 10`` mode, which both the separable solution and Briareus reproduce. The map shows
# the icosahedral symmetry of the port layout.

# ## Spot order and beam size
#
# Two spot properties set the uniformity: the spot size relative to the target and the
# steepness of the spot edge. The separable solution makes a parameter scan inexpensive.
# The scan below varies the order from 2 (near Gaussian) to 6 (near flat-top) and
# ``R_b/R_t`` from 0.6 to 1.3 at a fixed target radius, with ``r_0`` set from ``R_b``. The
# dots mark Briareus results on the finer mesh at four points on each curve. The lower
# panel shows the fraction of laser energy that passes beside the target, which is the
# cost of a large spot.

orders = (2.0, 3.0, 4.2, 6.0)
ratios = range(0.6, 1.3; length = 71)
spot(n, ratio) = SuperGaussianSpot(ratio * Rt / enclosed_radius(n, 0.95); order = n)
checks = (0.7, 0.85, 1.0, 1.15)
fig = Figure(size = (760, 640))
axσ = Axis(fig[1, 1]; ylabel = "σ_rms, l ≤ 30 (%)", yscale = log10, xticklabelsvisible = false,
           yticks = ([0.03, 0.1, 0.3, 1, 3], ["0.03", "0.1", "0.3", "1", "3"]))
axm = Axis(fig[2, 1]; xlabel = "R_b / R_t (95% energy radius / target radius)",
           ylabel = "energy missing the target (%)")
worst = 0.0
for (n, color) in zip(orders, Makie.wong_colors())
    lines!(axσ, ratios, [100σ_rms(separable(spot(n, x))) for x in ratios]; color, label = "order $n")
    lines!(axm, ratios, [100(1 - enclosed_fraction(spot(n, x), Rt / spot(n, x).a)) for x in ratios]; color)
    pts = [modes(meshes[2], [remake(b; spot = spot(n, x)) for b in beams]) for x in checks]
    scatter!(axσ, collect(checks), [100r.σ for r in pts]; color, marker = :circle)
    scatter!(axm, collect(checks), [100(1 - r.absorbed) for r in pts]; color, marker = :circle)
    global worst = max(worst, maximum(abs(r.σ / σ_rms(separable(spot(n, x))) - 1) for (r, x) in zip(pts, checks)))
end
vlines!(axσ, [Rb(sg4) / Rt]; color = :gray50, linestyle = :dash)
vlines!(axm, [Rb(sg4) / Rt]; color = :gray50, linestyle = :dash)
axislegend(axσ; position = :rt)
fig

#-

@printf("Briareus (n = 30, dots) against the separable curves: largest relative difference in σ_rms %.1f%%\n",
        100worst)

# Orders 3 to 6 have a sharp minimum where the beam coefficient ``a_{10}`` passes through
# zero. The minimum lies at ``R_b/R_t`` = 1.07 for order 3, 0.85 for order 4.2, and 0.71
# for order 6, and the nonuniformity rises steeply on the small-beam side. These minima are
# narrow, so a target that shrinks by a tenth moves off them. The SG4 spot sits on the
# large-beam side of its minimum, where ``\sigma_\mathrm{rms}`` changes slowly with
# ``R_b/R_t``, at the cost of the 4% of the energy that passes beside the target.
#
# Igumenshchev et al. (2012) found the same trade-off in implosions, with absorption and
# cross-beam energy transfer included. In their results, the deposition nonuniformity rises
# steeply as ``R_b/R_t`` falls from 0.8 to 0.7, and they place the optimum near 0.8. Their
# nonuniformity describes the pulse-averaged deposition in the corona, so it is comparable
# with the shape of these curves but not with their values.
#
# The same comparison holds for measured spots. Theobald et al. (Phys. Plasmas 29,
# 012705, 2022) fitted super-Gaussians to the measured far fields of OMEGA's SG5 phase
# plates. Their fits give ``r_0 = 0.3625`` mm with ``n = 4.74`` for SG5-850, and
# ``r_0 = 0.2856`` mm with ``n = 4.19`` for SG5-650, a smaller plate with 80% of the
# SG5-850 diameter. The loop below evaluates both fits alongside SG4 on the finer mesh.

for (name, sp) in (("SG4 (Users' Guide)", sg4), ("SG5-850 (measured fit)", SuperGaussianSpot(0.3625; order = 4.74)),
                   ("SG5-650 (measured fit)", SuperGaussianSpot(0.2856; order = 4.19)))
    r = modes(meshes[2], [remake(b; spot = sp) for b in beams])
    @printf("%-24s R_b/R_t = %.2f: σ_rms = %.3f%% (separable %.3f%%), %4.1f%% of the energy misses the target\n",
            name, Rb(sp) / Rt, 100r.σ, 100σ_rms(separable(sp)), 100(1 - r.absorbed))
end

# The measured SG5-850 spot is steeper than the Users' Guide SG4 spot and has a slightly
# smaller 95% radius. On the same target, its nonuniformity is about 1.5 times as large.
# The smaller SG5-650 plate, at ``R_b/R_t = 0.77``, deposits nearly all of its energy on
# the target. Its nonuniformity of 0.6% lies on the steep side of the curves above.
#
# ## The f-number of the beams
#
# The beams above are collimated. OMEGA focuses each beam at f/6.7, so the rays in each
# beam cross the target within a cone of about ±4°. By default, the operator sums the
# best-focus profile over 13 directions within that cone (`ncone = 13`). Here, the focus
# lies at the target center:

fcone = DepositionOperator(meshes[2].t, beams)
r13 = modes((; meshes[2]..., op = fcone), beams)
@printf("f/6.7 cone: σ_rms = %.4f%% against %.4f%% collimated (n = 30); absorbed %.4f against %.4f\n",
        100r13.σ, 100nominal[2].σ, r13.absorbed, nominal[2].absorbed)

# The f-cone lowers ``\sigma_\mathrm{rms}`` by 6%, because spreading each beam over its
# cone directions slightly smooths the illumination. The absorbed fraction does not change.
# The remaining sections keep the collimated beams, because the independent references
# assume parallel rays.

# ## Power imbalance
#
# Each beam power departs from its nominal value by a random fraction ``\delta_i`` with
# rms ``\sigma_P``. The deposition is linear in the beam powers, so the absorbed-intensity
# coefficients are a weighted sum of single-beam coefficients, ``c = \sum_i p_i c^{(i)}``.
# One deposition per beam, with all other beams at zero power, yields every ``c^{(i)}``.
# Any set of powers then requires only a matrix product.
#
# To first order, the shape ``c_{lm}/c_{00}`` changes by
# ``\sum_i \delta_i (c^{(i)}_{lm} - r_{lm} c^{(i)}_{00})/c_{00}``, where ``r_{lm}`` is the
# nominal shape. The expected power that the errors add to degree ``l`` is therefore
#
# ```math
# E\left[\delta\sigma_l^2\right] = \frac{\sigma_P^2}{c_{00}^2}\sum_i \sum_m
#   \left(c^{(i)}_{lm} - r_{lm}\,c^{(i)}_{00}\right)^2 .
# ```
#
# For identical centered beams, the separable solution gives this sum in closed form. The
# addition theorem for ``P_l`` turns the sum over beams and ``m`` into
#
# ```math
# E\left[\delta\sigma_l^2\right] = \frac{\sigma_P^2}{N}\,\left|\frac{a_l}{a_0}\right|^2
#   \frac{1 - G_l^2}{2l + 1},
# ```
#
# with the same ``a_l`` and ``G_l`` as above. The errors excite every degree that the spot
# carries, not only the degrees that survive the port symmetry, and they excite the low
# degrees most strongly.

m30 = meshes[2]
C = reduce(hcat, [m30.W * (deposit(m30.op, [remake(b; power = j == i ? b.power : 0.0)
                                             for (j, b) in enumerate(beams)]).element ./ m30.t.elem_area)
                  for i in eachindex(beams)])
c = vec(sum(C; dims = 2))
@printf("sum of the single-beam coefficients against the full deposition: %.1e relative\n",
        maximum(abs.(c .- nominal[2].c)) / c[1])
r = c ./ c[1]
D = (C .- r .* C[1:1, :]) ./ c[1]                    # ∂(c_lm/c₀₀)/∂δ_i
per_degree(M) = [sqrt(sum(abs2, M[l^2+1:(l+1)^2, :])) for l in 0:L]
linear = per_degree(D)                               # √E[δσ_l²] per unit σ_P
a = beam_factor(sg4)
closed = [abs(a[l+1] / a[1]) * sqrt(max(1 - G[l+1]^2, 0) / ((2l + 1) * length(beams))) for l in 0:L]
@printf("per unit σ_P, l = 1–4: Briareus %s; closed form %s\n",
        join((@sprintf("%.4f", x) for x in linear[2:5]), ", "), join((@sprintf("%.4f", x) for x in closed[2:5]), ", "))
@printf("max_l |Δ| over l ≤ %d: %.1e (per unit σ_P)\n", L, maximum(abs.(linear .- closed)))

# With the single-beam coefficients, a Monte Carlo estimate of the exact, nonlinear
# ``\sigma_\mathrm{rms}`` over random powers is inexpensive. For imbalances of 2%, 5%, and
# 10% rms, the code below compares the Monte Carlo mean square with the nominal value plus
# the linear estimate. Igumenshchev et al. (2017) report about 10% rms as typical for OMEGA
# beam powers. They quote 1–2% for the accuracy of the correction factors that they apply
# to those powers.

rng = MersenneTwister(60)
σ0 = nominal[2].σ
imbalance = Dict{Float64,Vector{Float64}}()
for σP in (0.02, 0.05, 0.10)
    imbalance[σP] = [mode_rms(C * (1 .+ σP .* randn(rng, length(beams))), L) for _ in 1:4000]
    s = imbalance[σP]
    @printf("σ_P = %4.1f%%: σ_rms mean %.3f%%, 90th percentile %.3f%%; √(E σ²) Monte Carlo %.3f%%, linear %.3f%%; l = 1 share %.0f%%\n",
            100σP, 100sum(s) / length(s), 100sort(s)[9end÷10], 100sqrt(sum(abs2, s) / length(s)),
            100sqrt(σ0^2 + σP^2 * sum(abs2, linear[2:end])), 100linear[2]^2 / sum(abs2, linear[2:end]))
end

# The single-beam coefficients sum to the full deposition within round-off, and the
# expected power per degree matches the closed form within 1e-4 per unit ``\sigma_P``.
# Power imbalance is a low-mode effect. Of the power that it adds, ``l = 1`` carries 57%
# and ``l = 2`` carries a third, although the nominal overlap has no power at either
# degree.
#
# The imbalance adds about ``0.23\,\sigma_P`` to the rms in quadrature. An imbalance of 2%
# therefore already gives 0.5%, more than twice the nominal beam-overlap nonuniformity, and
# an imbalance of 10% gives 2.3%. Over 4000 draws, the mean square of the exact
# ``\sigma_\mathrm{rms}`` matches the linear estimate within the sampling error. The 90th
# percentile lies about 30% above the mean.

# ## Pointing errors and target offset
#
# A pointing error shifts a beam axis across the target. OMEGA pointing accuracy is about
# 10–20 µm rms (LLE Review 100), and Igumenshchev et al. (2017) give 10 µm as typical. A
# target displaced from the pointing center shifts every aim by the same vector relative
# to the target. Offsets of 10–20 µm are typical for cryogenic targets, and room-temperature
# targets have smaller offsets (Igumenshchev et al. 2017).
#
# The code below displaces each beam at random, transverse to its axis, with rms length
# ``\sigma_p`` (``\sigma_p/\sqrt2`` along each spot axis). It runs 40 trials for each
# ``\sigma_p``. A second loop then offsets the target along ``x`` by shifting every aim the
# same distance in the opposite direction:

function mispointed(rng, σp)
    map(beams) do b
        e1, e2 = spot_axes(b)
        remake(b; aim = b.aim + σp / sqrt(2) * (randn(rng) * e1 + randn(rng) * e2))
    end
end
low(c) = (σ = mode_rms(c, L); (σ, sqrt(sum(abs2, c[2:4])) / c[1], sqrt(σ^2 - mode_rms(c, 3)^2)))
rng = MersenneTwister(70)
for σp in (0.010, 0.020)
    trials = [low(modes(m30, mispointed(rng, σp)).c) for _ in 1:40]
    ms(k) = sqrt(sum(t[k]^2 for t in trials) / length(trials))
    @printf("pointing %2.0f µm rms: σ_rms %.3f%% (rms over trials), l = 1 %.3f%%, l > 3 %.3f%%\n",
            1e3σp, 100ms(1), 100ms(2), 100ms(3))
end
for d in (0.010, 0.020)
    σ, l1, _ = low(modes(m30, [remake(b; aim = (b.aim[1] - d, b.aim[2], b.aim[3])) for b in beams]).c)
    @printf("target offset %2.0f µm: σ_rms %.3f%%, l = 1 %.3f%%\n", 1e3d, 100σ, 100l1)
end

# Pointing errors of 10 µm rms give a ``\sigma_\mathrm{rms}`` of about 0.8%, four times the
# overlap nonuniformity, and errors of 20 µm give 1.5%. The added nonuniformity therefore
# grows in proportion to the error. About a third of its power is in ``l = 1``, and
# ``l = 2`` and ``l = 3`` carry most of the rest.
#
# A target offset displaces every beam the same way relative to the target, so its errors
# add in phase and produce a nearly pure ``l = 1`` mode. The offset gives 2.1% per 10 µm,
# almost three times the value for independent pointing errors with the same rms. With the
# typical errors quoted above (10 µm pointing, 10% power imbalance, and 10–20 µm offset),
# the offset and the power balance dominate the low modes, while beam overlap sets
# ``l = 10``.
#
# ### An independent check of a perturbed realization
#
# The errors break separability, so a direct quadrature serves as the reference for a
# perturbed realization. For collimated beams, the illumination has a closed form at every
# point on the sphere. Each beam whose port faces a point ``\hat s`` contributes its
# super-Gaussian, evaluated at the distance from ``R_t\hat s`` to the beam axis, times
# ``\hat s\cdot\hat U``.
#
# The `quadrature_spectrum` function below computes the coefficients through ``l = 30``
# with a Gauss–Legendre rule in ``\mu = \cos\theta`` (256 nodes) and the trapezoid rule in
# ``\phi`` (512 points). It evaluates the normalized associated Legendre functions by their
# recurrence. The test realization combines all three errors: 20 µm pointing, 5% power
# imbalance, and a 20 µm offset.

function legendre_normalized!(P, μ)                  # P[l+1, m+1] = P̄_lm(μ), ∫ P̄² dμ = 1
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
function quadrature_spectrum(beams; nμ = 256, nφ = 512)
    spots = map(beams) do b
        sp = b.spot
        (; U = collect(b.port), aim = collect(b.aim), sp.a, n = sp.order,
         w = b.power * sp.order / (2π * sp.a^2 * Briareus.gamma(2 / sp.order)))
    end
    function I(s)
        v = 0.0
        for g in spots
            c = dot(g.U, s)
            c > 0 || continue
            d = Rt * s - g.aim
            ρ2 = dot(d, d) - dot(d, g.U)^2                # squared distance from the beam axis
            v += g.w * exp(-(ρ2 / g.a^2)^(g.n / 2)) * c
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
    return [sqrt(abs2(A[l+1, 1]) + 2sum(abs2, A[l+1, 2:l+1]; init = 0.0)) / abs(A[1, 1]) for l in 0:L]
end
rng = MersenneTwister(80)
perturbed = [remake(b; power = b.power * (1 + 0.05randn(rng)), aim = (b.aim[1] - 0.02, b.aim[2], b.aim[3]))
             for b in mispointed(rng, 0.020)]
quad = quadrature_spectrum(perturbed)
pert = [modes(m, perturbed) for m in meshes]
perrs = [maximum(abs.(p.σl .- quad)) for p in pert]
@printf("quadrature σ_rms = %.4f%%, Briareus %.4f%% (n = 30), %.4f%% extrapolated\n", 100σ_rms(quad),
        100pert[2].σ, 100richardson(pert[1].σ, pert[2].σ))
@printf("max_l |Δσ_l|: n = 20 %.1e, n = 30 %.1e, extrapolated %.1e; nominal beams: %.1e against the separable solution\n",
        perrs..., maximum(abs.(richardson(pert[1].σl, pert[2].σl) .- quad)),
        maximum(abs.(quadrature_spectrum(beams) .- ref)))

# On the finer mesh, Briareus matches the quadrature within 1.3e-5 of the mean at every
# degree. The extrapolated ``\sigma_\mathrm{rms}`` agrees with the quadrature within 1e-4
# relative. For the nominal beams, the quadrature reproduces the separable solution within
# 1e-7, so the two references agree where both apply.

# ## What hard-sphere illumination leaves out
#
# The numbers above describe the vacuum illumination of a fixed sphere. The following
# implosion effects lie outside this model:
#
# - **Corona absorption.** The light is absorbed in a corona near the critical density,
#   outside the initial target, and refraction there deflects oblique rays before they
#   reach the critical density. The `absorption` keyword of [`deposit`](@ref) gives a
#   thin-corona estimate of this effect, as the
#   [Polar direct drive: a published NIF pointing](@ref) tutorial shows.
# - **Cross-beam energy transfer.** Energy moves from the incoming light near each beam
#   center to the outgoing light at the beam edge. For this reason, smaller beams
#   (``R_b/R_t \approx 0.8``) absorb more on OMEGA despite their larger overlap
#   nonuniformity (Igumenshchev et al. 2012).
# - **Corona evolution.** The corona grows and the critical surface moves inward as the
#   target implodes, so ``R_b/R_t`` changes during the pulse.
# - **Speckle.** Phase-plate speckle and its smoothing by spectral dispersion
#   (single-beam nonuniformity and imprint) lie at degrees far above ``l = 30``. A
#   super-Gaussian spot does not include them.
# - **Beam timing.** Timing errors act like a power imbalance that changes with time.

# ## What this checks
#
# - The 60 OMEGA ports give a geometric factor ``G_l`` that vanishes at every degree
#   through ``l = 30`` except 6, 10, 12, 16, 18, and the even degrees from 20 on.
# - For identical, centered, collimated beams, Briareus reproduces the separable solution
#   of Skupsky and Lee within 4e-6 of the mean at every degree on the finer mesh. After
#   extrapolation, ``\sigma_\mathrm{rms}`` agrees within 6e-4 relative. The error falls at
#   second order in the element size, and the absorbed fraction equals the fraction of one
#   beam's power inside the target disk.
# - Across spot orders 2–6 and ``R_b/R_t`` = 0.7–1.15, Briareus results on the finer mesh
#   lie within 1.6% of the separable ``\sigma_\mathrm{rms}``.
# - The single-beam coefficients sum to the full deposition. The expected power that a
#   beam-to-beam power imbalance adds to each degree matches the separable closed form,
#   ``\sigma_P^2 |a_l/a_0|^2 (1 - G_l^2)/[(2l+1)N]``, within 1e-4 per unit ``\sigma_P``.
# - A realization with pointing errors, power imbalance, and target offset is not
#   separable. It matches an independent illumination quadrature within 1.3e-5 of the mean
#   at every degree, and the quadrature agrees with the separable solution for the
#   nominal beams within 1e-7.
# - Published values serve as inputs and as a documented comparison, never as fit targets.
#   The inputs are the SG4 spot, the SG5 spot fits, the 95% definition of ``R_b``, and the
#   typical pointing, power, and offset errors (Igumenshchev et al. 2012 and 2017, Theobald
#   et al., LLE Review 100). The comparison is the finding of Igumenshchev et al. (2017)
#   that OMEGA beam overlap produces a dominant ``l = 10`` mode, which both references
#   reproduce.
