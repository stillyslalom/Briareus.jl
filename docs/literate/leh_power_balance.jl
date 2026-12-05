# # Entrance-hole size and the power balance
#
# X rays emitted by a hohlraum wall can return to the wall, reach the capsule, or escape
# through the laser entrance holes (LEHs). The holes must be large enough to admit the
# beams, and any radiation that reaches an open hole is lost. NIF shot N210808, the
# HYBRID-E design that first reached ignition by Lawson's criterion, shrank its LEHs from
# 3.64 mm to 3.1 mm in diameter, which reduced their area by 27%. The shot spent the saved
# radiation on a lower peak power at a similar radiation temperature: 441 TW, against
# 487 TW for N210307 with 3.64 mm holes (Kritcher et al., Phys. Rev. E 106, 025201
# (2022), Table I and Sec. II A).
#
# The holes in this tutorial are open, static, and at their nominal geometric size. In a
# shot, plasma blown off the LEH rim and the expanding wall (the "gold bubble") shrink each
# hole during the pulse and re-emit part of the radiation that reaches it. The effective
# hole is therefore smaller than the as-built hole, and so is the loss through it. The
# fractions below are an open-hole bound for each size, and their variation with size
# isolates the geometric change from plasma effects.
#
# This tutorial sweeps the N210808 LEH diameter over realistic sizes from 3.0 to 3.6 mm.
# For each size, it computes the fraction of the x-ray source that escapes through the
# holes and the fraction that the capsule absorbs. It checks the Briareus view factors and
# radiosity solve against an independent Monte Carlo photon walk in the exact geometry,
# and it compares both with the closed-form power balance for a uniform flux. Finally, it
# compares the predicted change in required power between the two shots with the
# published peak powers. The tutorial prescribes the x-ray source on the wall instead of
# modeling laser propagation, so the sweep isolates the radiation power balance from beam
# clipping and pointing.

using Briareus
using Briareus.Benchmarks
using CairoMakie
using LinearAlgebra
using Printf
using Random
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers
set_theme!(fontsize = 15, linewidth = 2.5)

# ## The N210808 hohlraum
#
# According to Kritcher et al. (Table I and Sec. II C), the hohlraum wall is gold-lined
# depleted uranium, 6.4 mm in diameter and 11.24 mm long, with 3.1 mm LEHs. The diamond
# capsule has an inner radius of 1.05 mm and an ablator 76–80 µm thick, and this tutorial
# takes its outer radius as 1.13 mm. The `n210808` function below builds this hohlraum
# for a given LEH diameter and wall mesh size `h`, with a capsule mesh three times finer.
#
# The albedos are engineering estimates and do not come from shot data. The wall albedo is
# the Au-lined depleted-uranium wall loss from [`du_wall_loss`](@ref) at 300 eV, 6 ns into
# the pulse. That model multiplies Lindl's gold wall loss by a factor that represents the
# lower uranium loss. The capsule uses the [`ablator`](@ref) default albedo, 0.3. Because
# the conversion efficiency only scales the source, the wall converts all absorbed laser
# power, and every fraction below is a fraction of the x-ray source.
#
# The wall loss depends on the effective wall age rather than on the time since the pulse
# began. The effective age is the time that the wall would need at the present
# temperature to store its present energy,
# ``t_\mathrm{eff} = \int (T/T_\mathrm{now})^{5.32}\,dt``, and [`drive_history`](@ref)
# evaluates it in the same way. The code below computes this integral over the measured
# Dante history of the same design (N221204, Pak et al., Phys. Rev. E 109, 025203 (2024),
# Fig. 1). At 6 ns the effective age is about 1 ns, well short of the elapsed 6 ns,
# because the foot stores little energy.

const N210808 = (radius = 3.2, length = 11.24, leh_diameter = 3.1, capsule_radius = 1.13)
const N210307_LEH = 3.64
pak = n221204_pulse()
measured = findall(isfinite, pak.dante1)
T6 = pak.dante1[findfirst(≈(6.0), pak.t)]
wt = [t <= 6.0 ? (T / T6)^(3.3 / 0.62) : 0.0 for (t, T) in zip(pak.t[measured], pak.dante1[measured])]
t_eff = sum(diff(pak.t[measured]) .* (wt[1:end-1] .+ wt[2:end]) ./ 2)
αw = albedo(du_wall_loss(), t_eff, 300.0)
@printf("effective wall age at 6 ns: %.2f ns\n", t_eff)
αc = 0.3
@printf("wall albedo %.4f, capsule albedo %.2f\n", αw, αc)

function n210808(leh_diameter; h = 0.4, wall_albedo = αw)
    return hohlraum(; length = N210808.length, radius = N210808.radius,
                    leh_radius = leh_diameter / 2, capsule_radius = N210808.capsule_radius,
                    h, capsule_h = h / 3,
                    wall = Material(:Au; albedo = wall_albedo, conversion = 1.0),
                    capsule = Material(:ablator; albedo = αc, conversion = 0.0))
end
nothing #hide

# ## The x-ray source
#
# The beams heat two bands on each half of the wall. The inner cones (23.5° and 30°) heat
# a band near the waist, and the outer cones (44.5° and 50°) heat a band near each LEH.
# The source is uniform within each band, and the inner bands carry 33% of the source,
# the inner-cone fraction at the N210808 peak (Kritcher et al., Sec. II A). The band
# positions are representative rather than taken from the shot, and a check below shows
# that the fractions change little when the bands move. Each wall element receives source
# power in proportion to its overlap with the bands, so Briareus and the Monte Carlo
# reference solve the same problem with this piecewise-constant source.

const BANDS = ((fraction = 0.33, z = (0.6, 1.8)),    # inner cones, |z| (mm)
               (fraction = 0.67, z = (3.4, 4.6)))    # outer cones

element_points(t, e) = [p for k in t.elem_tris[e]
                        for p in (t.tri_v0[k], t.tri_v0[k] + t.tri_e1[k], t.tri_v0[k] + t.tri_e2[k])]

"Axial and azimuthal extent of a wall element: (z0, z1, φa, φb)."
function wall_patch(t, e)
    pts = element_points(t, e)
    φc = atan(t.elem_centroid[e][2], t.elem_centroid[e][1])
    δ = [rem2pi(atan(p[2], p[1]) - φc, RoundNearest) for p in pts]
    return (extrema(p[3] for p in pts)..., φc + minimum(δ), φc + maximum(δ))
end

function wall_source(t; shift = 0.0)
    P = zeros(nelements(t))
    for e in elements(t, :wall)
        z0, z1, φa, φb = wall_patch(t, e)
        for band in BANDS, s in (-1, 1)
            a, b = band.z .+ (band === BANDS[2] ? shift : 0.0)
            lo, hi = s > 0 ? (a, b) : (-b, -a)
            P[e] += band.fraction / 2 * max(0.0, min(z1, hi) - max(z0, lo)) / (b - a) *
                    (φb - φa) / 2π
        end
    end
    return P
end
nothing #hide

# ## Briareus
#
# [`RadiationModel`](@ref) computes the view factors over the true cylinder, end-cap
# annuli, holes, and sphere, and [`solve`](@ref) computes the incident flux.
# [`energy_balance`](@ref) then splits the source into the power that each component
# absorbs, the power that escapes through each hole, and the power that the view factors
# lose because their rows sum to less than one. The `briareus_fractions` function below
# divides these terms by the source.

function briareus_fractions(leh_diameter; h = 0.4, closed = false, shift = 0.0)
    t = n210808(leh_diameter; h)
    model = RadiationModel(t; closed)
    b = energy_balance(solve(model, wall_source(t; shift)))
    return (; leh = (b.escaped[:leh_top] + b.escaped[:leh_bottom]) / b.source,
            capsule = b.absorbed[:capsule] / b.source, lost = b.lost / b.source,
            elements = nelements(t), target = t)
end
nothing #hide

# ## The closed-form power balance
#
# If the incident flux ``H`` were the same on every surface, the source would balance the
# absorption in the wall and capsule plus the escape through the holes (Lindl et al.,
# Phys. Plasmas 11, 339 (2004), Sec. IV):
#
# ```math
# S = H\left[(1-\alpha_w)A_w + (1-\alpha_c)A_c + A_L\right],
# \qquad
# f_L = \frac{A_L}{(1-\alpha_w)A_w + (1-\alpha_c)A_c + A_L}.
# ```
#
# Here ``A_w`` is the combined wall and end-cap area, ``A_c`` is the capsule area, and
# ``A_L`` is the combined area of both holes. This balance applies the integrating-sphere
# result from the [Integrating sphere](@ref) tutorial to a cylinder, where the result is
# no longer exact. The capsule shadows parts of the wall, and the outer-cone source sits
# close to the holes.

function power_balance(leh_diameter; wall_albedo = αw)
    R, L, rc, rL = N210808.radius, N210808.length, N210808.capsule_radius, leh_diameter / 2
    AL, Ac = 2π * rL^2, 4π * rc^2
    Aw = 2π * R * L + 2π * (R^2 - rL^2)
    D = (1 - wall_albedo) * Aw + (1 - αc) * Ac + AL
    return (; leh = AL / D, capsule = (1 - αc) * Ac / D)
end
nothing #hide

# ## The Monte Carlo reference
#
# Photons start from the source. The walk draws each starting element with a probability
# proportional to its source power and then samples the start point uniformly over the
# element's true curved area. Photons leave every surface in a cosine-distributed
# direction. Each step intersects the exact cylinder, end planes, and sphere analytically,
# so the walk needs neither a mesh nor view factors.
#
# A photon that strikes the wall or the capsule deposits a fraction ``1-\alpha`` of its
# weight there and continues with the remainder. A photon that crosses a hole escapes
# with its remaining weight. Russian roulette terminates photons whose weight falls below
# 10⁻³ without biasing the result. The walk solves the same gray, diffuse radiosity
# problem by a different method, so it is exact up to its sampling error, which the
# output reports with each result.

const V3 = Briareus.Vec3     # Makie also exports a `Vec3`

"Cosine-distributed unit vector about the unit normal `n`."
function lambertian(rng, n)
    u, φ = rand(rng), 2π * rand(rng)
    a = abs(n[1]) < 0.9 ? V3(1, 0, 0) : V3(0, 1, 0)
    t1 = normalize(cross(n, a))
    t2 = cross(n, t1)
    return sqrt(u) * (cos(φ) * t1 + sin(φ) * t2) + sqrt(1 - u) * n
end

"Next surface hit from `p` along `d` inside the hohlraum: (kind, point, normal into the cavity)."
function next_hit(p, d, g)
    s, kind = Inf, :none
    b, c = dot(p, d), dot(p, p) - g.rc^2               # capsule
    if b^2 > c && -b - sqrt(b^2 - c) > 0
        s, kind = -b - sqrt(b^2 - c), :capsule
    end
    a2 = d[1]^2 + d[2]^2                               # cylinder, from inside
    if a2 > 0
        bb, cc = p[1] * d[1] + p[2] * d[2], p[1]^2 + p[2]^2 - g.R^2
        sw = (-bb + sqrt(bb^2 - a2 * cc)) / a2
        sw < s && abs(p[3] + sw * d[3]) <= g.H && ((s, kind) = (sw, :wall))
    end
    if d[3] != 0                                       # end planes: cap or hole
        se = (copysign(g.H, d[3]) - p[3]) / d[3]
        if se < s
            q = p + se * d
            s, kind = se, hypot(q[1], q[2]) < g.rL ? :leh : :wall
        end
    end
    q = p + s * d
    n = kind === :capsule ? q / g.rc :
        abs(abs(q[3]) - g.H) < 1e-9 ? V3(0, 0, -sign(q[3])) : -V3(q[1], q[2], 0) / g.R
    return kind, q, n
end

function monte_carlo(leh_diameter, histories; h = 0.4, shift = 0.0, seed = 1)
    t = n210808(leh_diameter; h)
    g = (; R = N210808.radius, H = N210808.length / 2, rc = N210808.capsule_radius,
         rL = leh_diameter / 2, αw, αc)
    wall = elements(t, :wall)
    P = wall_source(t; shift)[wall]
    cdf = cumsum(P) ./ sum(P)
    patches = [wall_patch(t, e) for e in wall]
    return _monte_carlo(g, cdf, patches, histories, seed)
end

function _monte_carlo(g, cdf, patches, histories, seed)    # function barrier for the threads
    chunks = 16 * Threads.nthreads()
    sums = zeros(chunks, 4)              # escaped, escaped², capsule, capsule²
    Threads.@threads for k in 1:chunks
        rng = Xoshiro(seed + k)
        for _ in 1:(histories ÷ chunks)
            z0, z1, φa, φb = patches[min(searchsortedfirst(cdf, rand(rng)), length(cdf))]
            φ, z = φa + (φb - φa) * rand(rng), z0 + (z1 - z0) * rand(rng)
            p, n = V3(g.R * cos(φ), g.R * sin(φ), z), -V3(cos(φ), sin(φ), 0)
            w, escaped, capsule = 1.0, 0.0, 0.0
            while true
                kind, p, n = next_hit(p, lambertian(rng, n), g)
                kind === :leh && (escaped = w; break)
                α = kind === :capsule ? g.αc : g.αw
                kind === :capsule && (capsule += (1 - α) * w)
                w *= α
                if w < 1e-3                    # Russian roulette
                    rand(rng) < 0.1 || break
                    w *= 10
                end
                p += 1e-10 * n
            end
            sums[k, 1] += escaped; sums[k, 2] += escaped^2
            sums[k, 3] += capsule; sums[k, 4] += capsule^2
        end
    end
    total = chunks * (histories ÷ chunks)
    S = vec(sum(sums; dims = 1)) ./ total
    return (; leh = S[1], leh_σ = sqrt((S[2] - S[1]^2) / total),
            capsule = S[3], capsule_σ = sqrt((S[4] - S[3]^2) / total))
end
nothing #hide

# ## The nominal hohlraum
#
# The code below compares the three calculations at the N210808 hole size. Briareus uses
# a 0.4 mm wall mesh with 4,600 elements, and the Monte Carlo walk uses 10⁷ photon
# histories. The last output line gives the fraction of the source that the view factors
# lose.

nominal = briareus_fractions(N210808.leh_diameter)
mc_time = @elapsed mc_nominal = monte_carlo(N210808.leh_diameter, 10^7)
pb_nominal = power_balance(N210808.leh_diameter)
@printf("%-14s %10s %18s %10s\n", "", "Briareus", "Monte Carlo", "closed form")
@printf("%-14s %10.5f %10.5f ± %.5f %10.5f\n", "LEH escape", nominal.leh, mc_nominal.leh,
        mc_nominal.leh_σ, pb_nominal.leh)
@printf("%-14s %10.5f %10.5f ± %.5f %10.5f\n", "capsule", nominal.capsule, mc_nominal.capsule,
        mc_nominal.capsule_σ, pb_nominal.capsule)
@printf("view factors lose %.1e of the source; Monte Carlo took %.0f s\n", nominal.lost, mc_time)

# Briareus and the photon walk agree to 2×10⁻⁴ of the source, within the 7×10⁻⁴ that the
# view factors lose to their quadrature. This loss appears as view-factor rows that sum
# to slightly less than one. The closed form underestimates the LEH loss by 9% (0.249
# against 0.273) and overestimates the capsule share by 0.3%. Its uniform-flux assumption
# fails for the holes, because the flux that reaches them comes mostly from the end caps
# and from the wall near the ends, where the outer-cone source sits.
#
# ## Mesh convergence
#
# The view-factor loss is a discretization error. Refining the wall mesh brings Briareus
# within a few 10⁻⁴ of the photon walk. Rescaling the view factors so that every row sums
# to one (`closed = true`) reduces the difference to the sampling error, and this
# rescaling is valid here because the holes close the enclosure. Each mesh has a separate
# piecewise-constant source, so the loop below runs a separate Monte Carlo walk on each
# one. The output lists the difference between Briareus and the walk in each fraction,
# the sampling error, and the view-factor loss.

convergence = map([(0.6, false), (0.4, false), (0.25, false), (0.4, true)]) do (h, closed)
    b = briareus_fractions(N210808.leh_diameter; h, closed)
    m = monte_carlo(N210808.leh_diameter, 10^7; h, seed = 2)
    @printf("h %.2f mm%-9s %6d elements: LEH %+.1e ± %.0e, capsule %+.1e ± %.0e, lost %.1e\n",
            h, closed ? ", closed" : "", b.elements, b.leh - m.leh, m.leh_σ,
            b.capsule - m.capsule, m.capsule_σ, b.lost)
    (; h, closed, b, m)
end
nothing #hide

# On the coarsest mesh, the view-factor rows sum to more than one, which gives a negative
# loss, and both fractions are about 2×10⁻³ too high. The error falls to a few 10⁻⁴ at
# 0.4 mm and stays there at 0.25 mm, where it is 3×10⁻⁴ for both the LEH and the capsule.
# These errors are within the fraction that the view factors lose on each mesh
# (1.2×10⁻³ at 0.25 mm). Balancing the rows at 0.4 mm brings both fractions within the
# sampling error.
#
# ## The sweep
#
# The sweep covers LEH diameters from 3.0 to 3.6 mm around the 3.1 mm N210808 holes, and
# it adds the 3.64 mm N210307 size. Briareus uses balanced rows (`closed = true`)
# throughout. The upper panel compares the escape and capsule fractions from the closed
# form (dashed lines), Briareus (solid lines), and the Monte Carlo walk (black points),
# with vertical lines at the two shot sizes. The lower panel shows the difference between
# Briareus and the walk in units of the Monte Carlo standard deviation, and the shaded
# band spans ±2σ.

diameters = sort(unique([collect(3.0:0.1:3.6); N210808.leh_diameter; N210307_LEH]))
sweep = map(diameters) do d
    (; d, b = briareus_fractions(d; closed = true), m = monte_carlo(d, 10^7; seed = 3),
     pb = power_balance(d))
end

fig = Figure(size = (820, 620))
ax = Axis(fig[1, 1], ylabel = "fraction of the x-ray source",
          title = "N210808 hohlraum, wall albedo $(round(αw; digits = 3))",
          xticklabelsvisible = false)
for (key, label, color) in ((:leh, "escapes through the LEHs", Makie.wong_colors()[1]),
                            (:capsule, "absorbed by the capsule", Makie.wong_colors()[2]))
    lines!(ax, diameters, [getproperty(s.pb, key) for s in sweep]; color, linestyle = :dash,
           label = "$label, closed form")
    lines!(ax, diameters, [getproperty(s.b, key) for s in sweep]; color, label = "$label, Briareus")
    scatter!(ax, diameters, [getproperty(s.m, key) for s in sweep]; color = :black,
             markersize = 7)
end
scatter!(ax, [NaN], [NaN]; color = :black, markersize = 7, label = "Monte Carlo")
vlines!(ax, [N210808.leh_diameter, N210307_LEH]; color = :gray60, linewidth = 1)
text!(ax, [N210808.leh_diameter, N210307_LEH], [0.155, 0.155]; text = [" N210808", "N210307 "],
      align = (:center, :bottom), fontsize = 12, color = :gray30)
ylims!(ax, 0.15, 0.5)
axislegend(ax; position = :lt, framevisible = false, labelsize = 12)
err = Axis(fig[2, 1], xlabel = "LEH diameter (mm)", ylabel = "(Briareus − MC)/σ_MC")
scatterlines!(err, diameters, [(s.b.leh - s.m.leh) / s.m.leh_σ for s in sweep];
              color = Makie.wong_colors()[1], label = "LEH")
scatterlines!(err, diameters, [(s.b.capsule - s.m.capsule) / s.m.capsule_σ for s in sweep];
              color = Makie.wong_colors()[2], label = "capsule")
hspan!(err, -2, 2; color = (:gray, 0.15))
ylims!(err, -5, 5)
axislegend(err; position = :rb, orientation = :horizontal, framevisible = false, labelsize = 12)
linkxaxes!(ax, err)
rowsize!(fig.layout, 2, Relative(0.3))
fig

# Over the whole sweep, Briareus matches the photon walk within its sampling error, with
# 10⁷ histories per point, while the closed form stays 9% below both on the LEH loss.
# From 3.0 to 3.6 mm, the hole area grows by 44% but the LEH loss grows by only 33%,
# because a larger hole also lowers the flux that drives the loss. Each 0.1 mm increase
# in diameter sends another 1.4% of the source out through the holes and reduces the
# capsule share by 0.3% of the source. The output below lists the fractions at every
# diameter.

for s in sweep
    @printf("LEH %.2f mm: escape %.4f (MC %.4f ± %.4f, closed form %.4f), capsule %.4f (MC %.4f)\n",
            s.d, s.b.leh, s.m.leh, s.m.leh_σ, s.pb.leh, s.b.capsule, s.m.capsule)
end

# ## Where the source sits
#
# N210808 moved its 50° beams toward the waist to clear the smaller hole. The loop below
# moves the outer-cone bands 0.5 mm toward the holes and then 0.5 mm toward the waist,
# and it lists the resulting change in each fraction from the nominal band positions.

at_nominal = sweep[findfirst(s -> s.d == N210808.leh_diameter, sweep)].b
for shift in (0.5, -0.5)
    b = briareus_fractions(N210808.leh_diameter; closed = true, shift)
    @printf("outer bands %+.1f mm: LEH escape %+.4f, capsule %+.4f\n", shift,
            b.leh - at_nominal.leh, b.capsule - at_nominal.capsule)
end

# A half-millimeter shift changes either fraction by less than 0.5% of the source. This
# change is about a third of the LEH-loss change from 0.1 mm of hole diameter, so the
# representative band positions do not determine the sweep results.

# ## N210307 to N210808
#
# At the same radiation temperature, the capsule absorbs the same power. The required
# x-ray source therefore scales inversely with the capsule fraction, and the laser power
# scales with the source if conversion and coupling do not change. Shrinking the holes
# from 3.64 to 3.1 mm then changes the required power by the ratio of the capsule
# fractions. The published peak powers are 441 TW for N210808 and 487 TW for N210307.
#
# The `power_ratio` function below predicts the N210808/N210307 power ratio as the
# capsule fraction at 3.64 mm divided by the capsule fraction at 3.1 mm. The loop
# evaluates this ratio with Briareus and with the closed form over a range of wall
# albedos.

function power_ratio(wall_albedo; model = :briareus)
    f(d) = model === :briareus ?
        begin
            t = n210808(d; wall_albedo)
            b = energy_balance(solve(RadiationModel(t; closed = true), wall_source(t)))
            b.absorbed[:capsule] / b.source
        end : power_balance(d; wall_albedo).capsule
    return f(N210307_LEH) / f(N210808.leh_diameter)
end
albedos = [0.8, 0.85, 0.9, αw, 0.95]
ratios = [(a, power_ratio(a), power_ratio(a; model = :closed)) for a in albedos]
@printf("published peak-power ratio 441/487 = %.3f\n", 441 / 487)
for (a, r, rc) in ratios
    @printf("wall albedo %.3f: Briareus %.3f, closed form %.3f\n", a, r, rc)
end

# At the estimated wall albedo, Briareus predicts an 8.3% power saving (ratio 0.917), and
# at an albedo of 0.9 it predicts 9.5%. The published peak powers of the two shots differ
# by 9.4%. The closed form gives nearly the same prediction, because its error largely
# cancels in the ratio.
#
# This comparison is approximate. Besides the LEH size, the shots changed the wavelength
# separation from 1.55 to 1.8 Å, the outer-cone pointing, and the pulse duration. The
# paper describes the radiation temperatures as similar, which is a qualitative statement
# rather than a measured equality. The holes also shrink during the pulse, so their
# effective sizes, and the difference between them, are smaller than the as-built values.
# The comparison therefore confirms the magnitude of the effect, not a precise number.
#
# ## What this checks
#
# - **Code verification.** On the N210808 hohlraum, the LEH escape fraction and the
#   capsule absorption fraction agree with an independent Monte Carlo photon walk in the
#   exact geometry. With a 0.4 mm wall mesh, the difference is 2×10⁻⁴ of the source,
#   within the 7×10⁻⁴ that the view factors lose. With balanced rows (`closed = true`),
#   the difference stays within the 2σ sampling band (σ ≈ 10⁻⁴) at every LEH diameter
#   from 3.0 to 3.64 mm.
# - **Solution verification.** The difference from the reference falls from 2×10⁻³ on a
#   0.6 mm wall mesh to a few 10⁻⁴ on the 0.4 and 0.25 mm meshes, within the fraction
#   that the view factors lose.
# - **Closed-form comparison.** The closed-form power balance with a uniform flux is not
#   a valid reference for the LEH loss in a hohlraum, because it underestimates that loss
#   by 9–9.5% for diameters from 3.0 to 3.64 mm. It matches the capsule share within 0.5%.
# - **Approximate validation.** For open, static holes, the capsule-coupling gain from
#   shrinking the LEH from 3.64 to 3.1 mm predicts a peak-power saving of 8.3% at the
#   estimated Au-lined DU wall albedo (0.875) and 9.5% at 0.90. The published peak powers
#   of N210307 and N210808 differ by 9.4% (Kritcher et al. 2022, Table I). Those shots
#   also changed other parts of the design, and their holes shrank during the pulse, but
#   this power balance models neither effect.
