# # Direct-drive illumination uniformity on OMEGA
#
# In symmetric direct drive the laser beams irradiate a spherical capsule from every side.
# OMEGA has 60 beams whose ports sit at the vertices of a truncated icosahedron, the
# pattern of a soccer ball. A phase plate in each beam shapes the spot into a
# super-Gaussian, and the 60 spots overlap on the target. However well the spots are
# chosen, discrete beams leave a residual nonuniformity of the absorbed intensity. Errors
# in the power balance of the beams, in their pointing and in the position of the target
# add to it at low modes.
#
# This tutorial computes the illumination nonuniformity of OMEGA on a bare sphere, the rms
# ``\sigma_\mathrm{rms}`` of the absorbed intensity relative to its mean over the
# spherical-harmonic degrees ``1 \le l \le 30``, and its mode spectrum. It checks both
# against the separable solution of Skupsky and Lee, maps ``\sigma_\mathrm{rms}`` against
# the order of the super-Gaussian and the ratio of beam to target radius, and propagates
# beam-to-beam power imbalance, pointing errors and target offset into it. The
# [Polar direct drive: a published NIF pointing](@ref) tutorial treats the other case,
# beams from indirect-drive ports re-pointed toward the equator. This one uses
# [`omega_ports`](@ref), [`omega_beams`](@ref) and [`omega_spot`](@ref), the hard-sphere
# deposition of a [`DepositionOperator`](@ref), [`enclosed_radius`](@ref) and the
# capsule-frame metrics [`mode_rms`](@ref) and [`mode_power`](@ref).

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
# [`omega_ports`](@ref) gives the 60 beam directions in a frame whose ``z`` axis passes
# through the centers of two opposite pentagons of the truncated icosahedron. The frame is
# the one OMEGA hohlraums use (the P6–P7 axis), and it is not tied to chamber coordinates,
# which a symmetric implosion does not need. The beams fall in four cones per hemisphere:

ports = omega_ports()
for g in (:cone1, :cone2, :cone3, :cone4)
    θs = [p.theta for p in ports if p.group === g && p.theta < 90]
    @printf("%s: %2d beams per hemisphere at θ = %.3f°\n", g, length(θs), θs[1])
end

# The target is an 860 µm sphere, the nominal diameter of OMEGA implosion targets. The
# spot is the `:SG4` phase plate of [`omega_spot`](@ref), a super-Gaussian
# ``I \propto \exp[-(r/r_0)^n]`` with ``r_0 = 0.36`` mm and ``n = 4.2`` from the OMEGA
# Users' Guide. The beam radius ``R_b`` is that of the circle enclosing 95% of the beam
# energy (the definition of Igumenshchev et al., Phys. Plasmas 19, 056314, 2012), which
# [`enclosed_radius`](@ref) gives in units of ``r_0``:

Rt = 0.43                                          # target radius (mm)
sg4 = omega_spot(:SG4)
Rb(sp) = sp.a * enclosed_radius(sp.order, 0.95)
@printf("SG4: R_b = %.1f µm, R_b/R_t = %.3f\n", 1e3Rb(sg4), Rb(sg4) / Rt)

# The SG4 plate thus fills the target: ``R_b/R_t \approx 1``, the usual choice for
# symmetric implosions on OMEGA (Igumenshchev et al. 2012). Every beam is aimed at the center of the target and
# carries 0.5 TW. A bare sphere is a one-component target, and the deposition on it is
# hard-sphere illumination: rays travel straight, and the incident intensity times the
# cosine of the incidence angle, ``I\cos\psi``, is absorbed where each ray first meets
# the sphere. The beams here are collimated (`ncone = 1`), the parallel rays of the
# analytic models below; the effect of the f/6.7 cone of OMEGA is shown later. A
# [`DepositionOperator`](@ref) depends on the target and the ports only, so one operator
# per mesh is built and used for every spot, power and aim below.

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

# The rms relative to the mean over ``1 \le l \le L`` is [`mode_rms`](@ref) of the
# real-harmonic coefficients of the absorbed intensity, and [`mode_power`](@ref) is the
# spectrum ``\sigma_l``. The element representation smooths the field at second order in
# the element size, so the results on the two meshes extrapolate (Richardson) to the
# continuum.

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
# When identical axisymmetric beams all aim at the center of a sphere, the illumination
# separates (Skupsky and Lee, J. Appl. Phys. 54, 3662, 1983). One beam along ``\hat U``
# lights the sphere with ``f(\hat s\cdot\hat U) = \sum_l a_l P_l(\hat s\cdot\hat U)``, and
# the sum over beams has the spectrum
#
# ```math
# \sigma_l = \left|\frac{a_l}{a_0}\right| \frac{G_l}{\sqrt{2l+1}}, \qquad
# G_l^2 = \frac{1}{N^2}\sum_{i,j} P_l(\hat U_i\cdot\hat U_j).
# ```
#
# The beam factor ``a_l`` depends on the spot and the target only: for a collimated beam,
# ``f(\cos\theta) = I_L(R_t\sin\theta)\cos\theta`` on the lit hemisphere. The geometric
# factor ``G_l`` depends on the ports only. Both are computed below with a Gauss–Legendre
# rule and the Legendre recurrence, which share no code with the deposition or the mode
# weights.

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

# The 60 directions cancel every degree below ``l = 6`` exactly, and most above it. Only
# the degrees that the icosahedral group leaves invariant survive, and the spot then sets
# how much of each is left. The deposition is compared with the separable solution
# degree by degree:

ref = separable(sg4)
errs = [maximum(abs.(r.σl .- ref)) for r in nominal]
@printf("separable σ_rms = %.5f%%; Briareus extrapolated %.5f%% (%+.1e relative)\n", 100σ_rms(ref),
        100richardson(nominal[1].σ, nominal[2].σ), richardson(nominal[1].σ, nominal[2].σ) / σ_rms(ref) - 1)
@printf("largest degrees: %s\n", join((@sprintf("l = %d (%.4f%%)", l - 1, 100ref[l]) for l in sortperm(ref[2:end]; rev = true)[1:3] .+ 1), ", "))
@printf("max_l |Δσ_l| (units of the mean): n = 20 %.1e, n = 30 %.1e (ratio %.2f), extrapolated %.1e\n",
        errs..., errs[1] / errs[2], maximum(abs.(richardson(nominal[1].σl, nominal[2].σl) .- ref)))
@printf("absorbed fraction %.6f, power of one beam inside the target disk %.6f\n",
        nominal[2].absorbed, enclosed_fraction(sg4, Rt / sg4.a))

# Only even degrees survive, because the port set is symmetric under inversion, and of
# those only the ones the icosahedral group leaves invariant: 6, 10, 12, 16, 18 and every
# even degree from 20 on. Briareus reproduces the separable spectrum within 1e-5 of the
# mean at every degree, and the extrapolated ``\sigma_\mathrm{rms}`` within 6e-4 of
# itself. On the hard sphere each beam deposits the power of its spot that falls inside the
# disk of the target, 96.3% for SG4, and the absorbed fraction matches that within the mesh
# error. The illumination and its spectrum are shown below.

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

# The nonuniformity of SG4 on an 860 µm target is 0.19% rms through ``l = 30``, almost all
# of it in ``l = 10``, with ``l = 18`` and ``l = 16`` next. Igumenshchev et al. (Phys.
# Plasmas 24, 056307, 2017) name the overlap of the OMEGA beams as the source of a dominant
# mode ``l = 10``, which the separable solution and Briareus both give. The map shows the
# icosahedral symmetry of the port layout.

# ## Spot order and beam size
#
# Two properties of the spot set the uniformity: its size relative to the target and the
# steepness of its edge. The separable solution makes a scan cheap. Below, the order runs
# from 2 (near Gaussian) to 6 (near flat-top), and ``R_b/R_t`` from 0.6 to 1.3 at fixed
# target, with ``r_0`` set from ``R_b``. Briareus is evaluated on the finer mesh at a few
# points of each curve. The lower panel gives the fraction of the laser energy that passes
# beside the target, the price of a large spot.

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

# Orders 3 to 6 have a sharp minimum where the coefficient ``a_{10}`` of the beam passes
# through zero, at 1.07 for order 3, 0.85 for order 4.2 and 0.71 for order 6, and the
# nonuniformity rises steeply on the small-beam side. The minima are narrow: a target that
# shrinks by a tenth moves off them. The SG4 spot sits on the large-beam side of its
# minimum, where ``\sigma_\mathrm{rms}`` changes slowly with ``R_b/R_t``, at the cost of the
# 4% of the energy that passes beside the target. Igumenshchev et al. (2012) found the same
# trade in implosions, with absorption and cross-beam energy transfer included: the
# deposition nonuniformity rises steeply as ``R_b/R_t`` falls from 0.8 to 0.7, and they put
# the optimum near 0.8. Their nonuniformity is that of the deposition in a corona averaged
# over the pulse, so it is compared with the shape of these curves and not with their
# values.
#
# The same comparison holds for measured spots. Theobald et al. fit super-Gaussians to the
# measured far fields of the SG5 phase plates of OMEGA (OSTI 1846973; research notes, "Far
# field"): ``r_0 = 0.3625`` mm with ``n = 4.74`` for SG5-850, and ``r_0 = 0.2856`` mm with
# ``n = 4.19`` for SG5-650, a plate with 80% of the diameter.

for (name, sp) in (("SG4 (Users' Guide)", sg4), ("SG5-850 (measured fit)", SuperGaussianSpot(0.3625; order = 4.74)),
                   ("SG5-650 (measured fit)", SuperGaussianSpot(0.2856; order = 4.19)))
    r = modes(meshes[2], [remake(b; spot = sp) for b in beams])
    @printf("%-24s R_b/R_t = %.2f: σ_rms = %.3f%% (separable %.3f%%), %4.1f%% of the energy misses the target\n",
            name, Rb(sp) / Rt, 100r.σ, 100σ_rms(separable(sp)), 100(1 - r.absorbed))
end

# The measured SG5-850 spot is steeper than the SG4 of the Users' Guide, with a slightly
# smaller 95% radius, and its nonuniformity on the same target is half again as large. The
# smaller SG5-650 plate, at ``R_b/R_t = 0.77``, puts nearly all of its energy on the target
# and gives 0.6%, on the steep side of the curves above.
#
# ## The f-number of the beams
#
# The beams above are collimated. OMEGA focuses each beam at f/6.7, so the rays of a beam
# cross the target over a cone of about ±4°. The default operator sums the best-focus
# profile over 13 directions of that cone (`ncone = 13`), here with the focus at the
# center of the target:

fcone = DepositionOperator(meshes[2].t, beams)
r13 = modes((; meshes[2]..., op = fcone), beams)
@printf("f/6.7 cone: σ_rms = %.4f%% against %.4f%% collimated (n = 30); absorbed %.4f against %.4f\n",
        100r13.σ, 100nominal[2].σ, r13.absorbed, nominal[2].absorbed)

# The f-cone lowers ``\sigma_\mathrm{rms}`` by 6%: spreading each beam over the directions
# of its cone smooths the illumination a little. The absorbed fraction does not change.
# The collimated beams are kept below, because the independent references are for
# parallel rays.

# ## Power imbalance
#
# The power of each beam departs from its nominal value by a random fraction ``\delta_i``
# of rms ``\sigma_P``. The deposition is linear in the beam powers, so the coefficients of
# the absorbed intensity are those of the separate beams, ``c = \sum_i p_i c^{(i)}``. One
# deposition per beam, with the other beams at zero power, gives every ``c^{(i)}``, and
# any set of powers then costs a matrix product. To first order the shape
# ``c_{lm}/c_{00}`` changes by ``\sum_i \delta_i (c^{(i)}_{lm} - r_{lm} c^{(i)}_{00})/c_{00}``,
# with ``r_{lm}`` the nominal shape, so the expected power of degree ``l`` added by the
# errors is
#
# ```math
# E\left[\delta\sigma_l^2\right] = \frac{\sigma_P^2}{c_{00}^2}\sum_i \sum_m
#   \left(c^{(i)}_{lm} - r_{lm}\,c^{(i)}_{00}\right)^2 .
# ```
#
# For identical centered beams the separable solution gives this sum in closed form. The
# addition theorem for ``P_l`` turns the sum over beams and ``m`` into
#
# ```math
# E\left[\delta\sigma_l^2\right] = \frac{\sigma_P^2}{N}\,\left|\frac{a_l}{a_0}\right|^2
#   \frac{1 - G_l^2}{2l + 1},
# ```
#
# with the same ``a_l`` and ``G_l`` as above. The errors excite every degree the spot
# carries, not only those the port symmetry leaves, and the low degrees most.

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

# A Monte Carlo of the exact (nonlinear) ``\sigma_\mathrm{rms}`` over random powers is cheap
# with the single-beam coefficients. Its mean square is compared with the nominal value
# plus the linear estimate, for imbalances of 2%, 5% and 10% rms; Igumenshchev et al.
# (Phys. Plasmas 24, 056307, 2017) give about 10% rms as typical of the beam power on
# OMEGA, and quote 1–2% for the accuracy of the correction factors they apply to it.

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
# Power imbalance is a low-mode effect: ``l = 1`` carries 57% of the power it adds and
# ``l = 2`` a third, where the nominal overlap has none. It adds about
# ``0.23\,\sigma_P`` to the rms, so that 2% of imbalance already gives 0.5%, more than
# twice the overlap nonuniformity of the nominal beams, and 10% gives 2.3%. The mean square
# of the exact ``\sigma_\mathrm{rms}`` over 4000 draws matches the linear estimate within
# the sampling error; the 90th percentile lies about 30% above the mean.

# ## Pointing errors and target offset
#
# A pointing error moves the axis of a beam across the target. OMEGA points its beams to
# about 10–20 µm rms (LLE Review 100; Igumenshchev et al. 2017 give 10 µm as typical). A
# target displaced from the pointing center moves every aim by the same vector relative
# to the target; offsets of 10–20 µm are typical of cryogenic targets and are smaller for
# room-temperature ones (Igumenshchev et al. 2017). Below, each beam is displaced at
# random transverse to its axis, with rms length ``\sigma_p`` (``\sigma_p/\sqrt2`` along
# each spot axis), in 40 trials for each ``\sigma_p``, and the target is offset along
# ``x``:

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

# Pointing errors of 10 µm rms give ``\sigma_\mathrm{rms}`` of about 0.8%, four times the
# overlap nonuniformity, and 20 µm give 1.5%: the added nonuniformity grows in proportion
# to the error. About a third of its power is in ``l = 1`` and most of the rest in ``l = 2``
# and ``l = 3``. A target offset moves every beam the same way relative to the target, so
# its errors add up in phase into nearly pure ``l = 1``: 2.1% per 10 µm, almost three times
# the same rms of independent pointing errors. With the typical errors quoted above (10 µm
# of pointing, 10% of power imbalance and 10–20 µm of offset), the offset and the power
# balance dominate the low modes, and the overlap of the beams sets ``l = 10``.
#
# ### An independent check of a perturbed realization
#
# The errors break the separability, so the check of a perturbed realization is a direct
# quadrature. For collimated beams the illumination has a closed form at every point of the
# sphere. A point ``\hat s`` is lit by each beam whose port it faces, with the
# super-Gaussian of the beam evaluated at the distance of ``R_t\hat s`` from the beam
# axis, times ``\hat s\cdot\hat U``. The coefficients to ``l = 30`` follow from a
# Gauss–Legendre rule in ``\mu = \cos\theta`` (256 nodes) and the trapezoid rule in
# ``\phi`` (512 points), with the normalized associated Legendre functions by their
# recurrence. One realization combines all three errors: 20 µm pointing, 5% power
# imbalance and a 20 µm offset.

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

# Briareus matches the quadrature within 1.3e-5 of the mean at every degree on the finer
# mesh, and the extrapolated ``\sigma_\mathrm{rms}`` within 1e-4 of itself. The
# quadrature in turn reproduces the separable solution for the nominal beams within 1e-7,
# so the two references agree where both apply.

# ## What hard-sphere illumination leaves out
#
# The numbers above are the vacuum illumination of a fixed sphere. In an implosion the
# light is absorbed in a corona near the critical density, outside the initial target, and
# refraction there turns oblique rays away before they reach it; the absorption weight of
# `deposit` (`absorption`, see the polar-direct-drive tutorial) is a thin-corona estimate of
# that. Cross-beam energy transfer moves energy from the incoming light near the center of
# each beam to the outgoing light at its edge, which is why smaller beams
# (``R_b/R_t \approx 0.8``) absorb more on OMEGA despite the larger overlap nonuniformity
# (Igumenshchev et al. 2012). The corona grows and the critical surface moves inward as the
# target implodes, so ``R_b/R_t`` changes during the pulse. The speckle of a phase plate and
# its smoothing by spectral dispersion (single-beam nonuniformity, imprint) are at far
# higher degrees than ``l = 30`` and are not in a super-Gaussian spot. Errors of beam timing
# act like a power imbalance that changes with time.

# ## What this checks
#
# - The 60 OMEGA ports give a geometric factor ``G_l`` that vanishes at every degree
#   through ``l = 30`` except 6, 10, 12, 16, 18 and the even degrees from 20 on.
# - For identical centered collimated beams, Briareus reproduces the separable solution of
#   Skupsky and Lee degree by degree, within 4e-6 of the mean on the finer mesh, and in
#   ``\sigma_\mathrm{rms}`` within 6e-4 relative after extrapolation. The error falls at
#   second order in the element size, and the absorbed fraction equals the power of one
#   beam inside the disk of the target.
# - Across spot orders 2–6 and ``R_b/R_t`` = 0.7–1.15, Briareus on the finer mesh is within
#   1.6% of the separable ``\sigma_\mathrm{rms}``.
# - The single-beam coefficients sum to the full deposition, and the expected power that a
#   beam-to-beam power imbalance adds to each degree matches the closed form from the
#   separable solution, ``\sigma_P^2 |a_l/a_0|^2 (1 - G_l^2)/[(2l+1)N]``, to 1e-4 per unit
#   ``\sigma_P``.
# - A realization with pointing errors, power imbalance and target offset, which is not
#   separable, matches an independent quadrature of the illumination to 1.3e-5 of the
#   mean at every degree. The quadrature itself matches the separable solution for the
#   nominal beams to 1e-7.
# - Published values are used as inputs and as a documented comparison, never as a fit:
#   the SG4 and SG5 spot fits, the 95% definition of ``R_b``, the typical pointing, power
#   and offset errors (Igumenshchev et al. 2012 and 2017, Theobald et al., LLE Review
#   100), and the statement of Igumenshchev et al. (2017) that the overlap of the OMEGA beams
#   gives a dominant mode ``l = 10``, which both references reproduce.
