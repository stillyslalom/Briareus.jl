# # Diagnostic windows in the hohlraum wall
#
# Side-on x-ray radiography of the imploding capsule, or imaging of its self-emission,
# requires a line of sight through the hohlraum wall. A hole would lose too much drive, so
# the wall carries a thin-foil window instead. The window is a gold disk about 2 mm across
# and a few micrometers thick, backed by a low-Z material that transmits x rays above a
# few keV. Early in the pulse, the thin gold re-emits like the rest of the wall.
#
# Later in the pulse, the Marshak heat front that the x rays drive into the wall burns
# through the foil. From then on, part of the radiation that reaches the window passes
# through it and leaves the hohlraum, and the side of the capsule that faces the window
# loses drive. A single window at the waist produces a positive ``P_2``, an ``m = 1``
# asymmetry toward the window, and smaller modes at every ``m``. It also reduces the
# drive. Assembly leaves a thin annular gap around the window, which leaks from the start
# of the pulse.
#
# This tutorial meshes a circular window and its gap into the wall, then checks the
# heat-front model that predicts burnthrough against published solutions and
# measurements. It tracks one window through a NIF-scale drive for three foil thicknesses,
# with and without a gap, and measures the window's cost in drive and in low-mode
# asymmetry. A second window opposite the first shows which modes a pair cancels. The last
# sections let the transmission track the drive temperature and let the gap close during
# the pulse. The tutorial introduces `WallWindow` disks and gaps, the `BurnthroughAlbedo`
# thin-foil model with its `HeatFront` and post-burnthrough transmission, `GapClosure`,
# the window accounting in [`drive_history`](@ref) and [`energy_balance`](@ref), and a
# [`Scenario`](@ref) linearized about a solution.

using Briareus
using CairoMakie
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
include(joinpath(pkgdir(Briareus), "docs", "literate", "_plotting.jl"))   # figure helpers
set_theme!(fontsize = 15, linewidth = 2.5)

# ## A circular window on the wall
#
# A [`WallWindow`](@ref) with a `diameter` is a disk drawn on the unrolled wall, whose
# coordinates are the arc length ``s = R\phi`` along the wall and ``z`` along the axis.
# Unrolling a cylinder is an isometry, so the window area is ``\pi d^2/4``. A `gap` adds a
# ring of that width around the window. The ring is a separate component, which is an
# open aperture by default.
#
# [`hohlraum`](@ref) cuts a square box around the window and its gap out of the conforming
# wall grid, and the box extends half a wall cell beyond the gap. The function re-meshes
# the box with triangles. Polar rings fill the window, and a single band of triangles
# spans the gap. A final band joins the outer gap edge to the vertices that the box shares
# with the surrounding grid, so the mesh has no T-junctions.
#
# Every vertex lies on the cylinder. A triangle with its vertices on the cylinder has a
# curved area exactly ``R`` times its area in ``(\phi, z)``, and the radiation model
# already uses that exact area. The [Integrating sphere](@ref) tutorial shows why curved
# areas matter. The window edge is a regular polygon whose radius is enlarged to
# [`equal_area_radius`](@ref), so the polygon area equals the disk area exactly. The
# window and the gap therefore have exact areas, while their edges stay within a few
# micrometers of the circles.

R, L = 2.875, 10.1
d, gap, φw = 2.0, 0.05, 90.0                       # window diameter, gap width, azimuth
target = hohlraum(length = L, radius = R, leh_radius = 1.55, capsule_radius = 0.9,
                  windows = [WallWindow(phi = φw, diameter = d, gap = gap)])
area(name) = sum(target.elem_area[elements(target, name)])
exact = (window = π * d^2 / 4, gap = π * ((d / 2 + gap)^2 - (d / 2)^2))
for (name, ref) in ((:window_1, exact.window), (:window_1_gap, exact.gap))
    @printf("%-14s %4d elements  area %.12f mm²  exact %.12f  relative error %.1e\n", name,
            length(elements(target, name)), area(name), ref, area(name) / ref - 1)
end
@printf("wall + window + gap: %.12f mm², 2πRL = %.12f\n",
        area(:wall) + area(:window_1) + area(:window_1_gap), 2π * R * L)

# The figure below shows the unrolled mesh around the window. The outer box vertices lie
# on the wall grid, the gap is a single 50 µm band of triangles, and the window elements
# are about the same size as the wall elements.

function unrolled(target, φc)
    fig = Figure(size = (800, 640))
    ax = Axis(fig[1, 1], aspect = DataAspect(), xlabel = "arc length from the window center (mm)",
              ylabel = "z (mm)", title = "Window, gap and wall near φ = $(φc)°")
    colors = Dict(:wall => (:gray85, "wall"), :window_1 => (:goldenrod1, "window"),
                  :window_1_gap => (:dodgerblue3, "gap"))
    uv(p) = Point2f(R * (mod(atan(p[2], p[1]) - deg2rad(φc) + π, 2π) - π), p[3])
    for k in eachindex(target.tri_area)
        name = target.components[target.tri_comp[k]].name
        haskey(colors, name) || continue
        v = target.tri_v0[k]
        pts = uv.((v, v + target.tri_e1[k], v + target.tri_e2[k]))
        all(p -> abs(p[1]) < 1.6 && abs(p[2]) < 1.6, pts) || continue
        poly!(ax, collect(pts); color = colors[name][1], strokecolor = :gray20, strokewidth = 0.6)
    end
    limits!(ax, -1.6, 1.6, -1.6, 1.6)
    Legend(fig[1, 2], [PolyElement(color = c, strokecolor = :gray20, strokewidth = 0.6)
                       for (c, _) in values(colors)], [l for (_, l) in values(colors)])
    return fig
end
unrolled(target, φw)

# ## When a thin gold foil burns through
#
# Radiation at temperature ``T`` drives a subsonic, ablative heat front into a gold wall.
# Hammer and Rosen solved this Marshak wave self-similarly, using power-law fits to the
# gold opacity and equation of state (Phys. Plasmas 10, 1829, 2003). At constant ``T``,
# the areal mass behind the front is
#
# ```math
# m_F = 9.51\times10^{-4}\,\left(\frac{T}{100\ \mathrm{eV}}\right)^{1.914}
#       \left(\frac{t}{1\ \mathrm{ns}}\right)^{0.5156}\ \mathrm{g/cm^2}
# ```
#
# This is their eq. 112 for a constant drive, and it is the default [`HeatFront`](@ref). A
# window burns through when ``m_F`` reaches the window areal mass, which is
# ``19.3\ \mathrm{g/cm^3}`` times the foil thickness, or 3.86 mg/cm² for 2 µm. A hohlraum
# temperature is far from constant, so the model integrates the front over the drive
# history:
#
# ```math
# m_F(t) = c\left[\int_0^t \left(\frac{T(t')}{100\ \mathrm{eV}}\right)^{a/b} dt'\right]^b ,
# \qquad c = 9.51\times10^{-4},\ a = 1.914,\ b = 0.5156 .
# ```
#
# This form depends only on the drive history and is exact at constant ``T``. For a ramp
# ``T = T_0 t^k``, it gives ``m_F = c\,(1 + ka/b)^{-b}\,T(t)^a t^b``, so the exact
# self-similar solutions for ramps provide independent references. [`heat_front`](@ref)
# evaluates the drive integral with the trapezoidal rule. At constant temperature on an
# uneven grid, it reproduces the closed form.

front = HeatFront()
(; coefficient, temperature_exponent, time_exponent) = front
ts = [0.0, 0.05, 0.3, 0.31, 1.0, 2.2, 4.0]
m = heat_front(front, ts, fill(300.0, length(ts)))
@printf("constant 300 eV: largest relative error %.1e\n",
        maximum(abs.(m[2:end] ./ (coefficient * 3.0^temperature_exponent .* ts[2:end] .^ time_exponent) .- 1)))

# Compare the integrated front with two exact solutions for ramps:
#
# - Hammer and Rosen give ``9.51\times10^{-4}`` at constant temperature and
#   ``7.13\times10^{-4}`` for ``T \propto t^{0.182}`` (their eq. 112, ``q_0 = 1``).
# - Shussman and Heizler's exact solution of the same problem (Phys. Plasmas 22,
#   082109, 2015, eqs. 35–36) gives ``10.17\times10^{-4}`` at constant temperature and
#   ``8.32\times10^{-4}`` at constant absorbed flux, ``T \propto t^{0.123}``.
#
# The two solutions differ by 7% at constant temperature, so the test compares the ratio
# of each ramp coefficient to the matching constant-temperature coefficient. Hammer and
# Rosen also plot the ablated mass at 4 ns for ``T_s = (t/1\,\mathrm{ns})^{0.182}``
# hectovolts. Both their HYDRA simulation and their analytic curve give about
# 2.2–2.4 mg/cm² (their Fig. 4b).

ramp_mass(k, T0, t) = heat_front(front, range(0, t; length = 40001),
                                 T0 .* range(0, t; length = 40001) .^ k)[end]
for (k, exact_ratio, source) in ((0.182, 7.13 / 9.51, "Hammer & Rosen"),
                                 (0.123, 8.32 / 10.17, "Shussman & Heizler"))
    ratio = ramp_mass(k, 100.0, 1.0) / ramp_mass(0.0, 100.0, 1.0)
    @printf("T ∝ t^%.3f: m(k)/m(0) = %.4f, exact %.4f (%s): %+.1f%%\n", k, ratio, exact_ratio,
            source, 100 * (ratio / exact_ratio - 1))
end
@printf("ablated mass at 4 ns, T = t^0.182 heV: %.2f mg/cm² (HYDRA and analytic: 2.2–2.4)\n",
        1e3 * ramp_mass(0.182, 100.0, 4.0))

# The integrated front overestimates the areal mass by 2.2% for Hammer and Rosen's ramp
# and by 0.7% for Shussman and Heizler's. The residual has a known cause. The shape of the
# self-similar profile depends on the drive history, and a single temperature integral
# cannot represent that dependence. Since ``m_F`` grows roughly as ``t^{1/2}``, a 2% error
# in mass corresponds to a 4% error in burnthrough time.
#
# ### Against measured burnthrough
#
# The Nova experiments measured burnthrough of 0.8–3 µm gold foils on the wall of a
# hohlraum at about 260 eV. In those experiments, the radiation temperature rose roughly
# as ``t^{0.15}`` under a flat laser pulse (Lindl et al., Phys. Plasmas 11, 339, 2004,
# Fig. 4-6). That figure also compares the data with a heat-front curve for the same
# drive. The measured times below are half-signal times digitized from the figure, with an
# uncertainty of about ±0.03 ns. [`burnthrough_time`](@ref) returns the heat-front arrival
# for the same drive, and [`BurnthroughAlbedo`](@ref) starts its transition at that time
# and reaches half transmission `width/2` later (0.2 ns by default).

nova = [(0.77, 0.33), (1.07, 0.565), (1.55, 0.78), (1.93, 0.86), (2.05, 1.03), (2.27, 1.14),
        (3.0, 1.52)]
tn = range(0, 2.5; length = 2501)
Tnova = 260 .* tn .^ 0.15
println("  Au (µm)   measured (ns)   front arrival   + width/2   constant 260 eV")
offsets = Float64[]
for (x, measured) in nova
    model = BurnthroughAlbedo(thickness = x)
    tb = burnthrough_time(model, tn, Tnova)
    push!(offsets, measured - tb)
    @printf("  %5.2f     %5.2f           %5.2f           %5.2f       %5.2f\n", x, measured, tb,
            tb + model.width / 2, burnthrough_time(model, [0.0, 2.5], [260.0, 260.0]))
end
@printf("measured − front arrival: %.2f ns on average (%.2f–%.2f)\n",
        sum(offsets) / length(offsets), extrema(offsets)...)

# The front reproduces the thickness dependence of the data. The burnthrough time grows by
# about 0.8 ns from 0.8 to 2.3 µm and by about 1.2 ns from 0.8 to 3 µm. The measured half
# signal arrives 0.1–0.25 ns after the front, and the default transition width places half
# transmission in that interval. A constant-temperature estimate would predict burnthrough
# three times too early.
#
# This timing is calibrated on bare foils under Nova's slowly rising drive. Under an
# ignition-scale drive, a 1-D gold-foil model (`examples/tamped_foil.jl`) starts
# transmitting about 0.3 ns after the front arrives. Its transmission then rises slowly, and
# over 4–9 ns it transmits 4–11% more energy than the default transition and transmission
# predict. The [`BurnthroughAlbedo`](@ref) docstring lists the numbers. A window design for
# such a drive should therefore bracket both the start time and the transmission of the
# window.
#
# Before the front arrives, the foil absorbs exactly as much as a thick wall. In the
# diffusion picture, the cold gold ahead of a nonlinear front does not change the flux
# into the foil, and the measurements show no early transmission. The thin-foil albedo
# therefore uses the same Marshak scaling as the wall, [`WallLossAlbedo`](@ref), until
# burnthrough.
#
# ### After burnthrough
#
# A burned-through foil does not vanish. It is hot, held in place by its backing, and
# still optically thick. In the Eddington approximation with a Marshak boundary
# condition, a gray planar foil with optical depth ``\tau`` transmits the fraction
#
# ```math
# \frac{F_\mathrm{trans}}{F_\mathrm{inc}} = \frac{4/3}{\tau + 2/3} = \frac{4}{3\tau + 2}
# ```
#
# of the incident flux (R. S. Lester et al., Phys. Rev. E 114, L023201, 2026, eq. 2), and
# [`eddington_transmission`](@ref) evaluates this expression.
#
# Lester et al.'s eq. 1 sets ``\tau = L/\lambda_\mathrm{Au}(T_h)``, where
# ``\lambda_\mathrm{Au}`` is the Rosseland mean free path in gold at the hohlraum
# radiation temperature ``T_h``. They estimate ``\tau \sim 5`` for ``L = 2.5`` µm,
# assuming gold at about 1 g/cm³ and ``T_h`` of typically 300–350 eV.
# [`optical_depth`](@ref) scales ``\tau`` with the foil areal mass from this point.
#
# The Rosseland mean free path in gold grows with temperature. Hammer and Rosen fit the
# gold opacity with the power law ``1/K = g\,T^{1.5}\rho^{-0.2}``, where
# ``g = 1/7200`` g/cm² and ``T`` is in hectovolts (their eq. 31, fitted over 100–200 eV).
# Consider a 2.5 µm foil with its as-built areal mass at the expanded density of
# 1 g/cm³ that Lester et al. assume. At 325 eV, the fit gives this foil ``\tau = 5.9``,
# within 20% of their ``\tau \sim 5``, and the two estimates rest on independent physics.
#
# The default transmission of [`BurnthroughAlbedo`](@ref),
# [`DiffusionTransmission`](@ref), includes this temperature dependence twice. It scales
# ``\tau`` as ``T^{-1.5}`` with the radiation temperature of the incident flux, from the
# estimate of Lester et al. at 325 eV. It also solves the steady diffusion through the foil
# with an opacity that increases toward the colder rear, which reduces the transmission by
# up to a factor of 8/11. [`foil_transmission`](@ref) returns the resulting fraction.
#
# On a burned-through window, a fraction ``\mathcal{T}`` of the incident flux leaves the
# hohlraum. The rest interacts with the foil as it did before burnthrough and is
# re-emitted with the wall's Marshak albedo. Across the transition, the albedo therefore
# falls smoothly from ``\alpha_\mathrm{before}`` to
# ``(1 - \mathcal{T})\,\alpha_\mathrm{before}``. The loop below computes the optical depth
# and the transmission for the three foils in this tutorial, beside the constant gray
# fraction of eq. 2.

@printf("Hammer & Rosen, 2.5 µm at 1 g/cm³ and 325 eV: τ = %.2f\n", 19.3 * 2.5e-4 * 7200 * 3.25^-1.5)
println("  Au (µm)     τ    transmission at 250, 300, 325, 350 eV    constant gray")
for x in (1.7, 2.5, 3.6)
    model = BurnthroughAlbedo(thickness = x)
    @printf("  %.1f       %.1f   %s             %.3f\n", x, optical_depth(model),
            join((@sprintf("%.3f", foil_transmission(model, T)) for T in (250, 300, 325, 350)), "  "),
            eddington_transmission(optical_depth(model)))
end

# The constant gray fraction is an upper estimate for a foil at these temperatures. The
# setting `after = 0` sets the burned-through albedo to zero, so the window re-emits
# nothing and acts as an open hole. This setting bounds the loss from above.

# ## One window in a NIF-scale hohlraum
#
# The hohlraum is 10.1 mm long and 5.75 mm across, with 3.1 mm entrance holes and a
# 0.9 mm capsule. Its gold wall has the [`WallLossAlbedo`](@ref) Marshak albedo and a
# laser-to-x-ray conversion efficiency of 0.8. NIF's 48 quads are pointed by cone. The
# outer cones are aimed at points on the axis near the entrance-hole planes, and the inner
# cones are aimed across the hohlraum. Every quad delivers the same pulse, with a picket, a
# long foot, a second step, and a 2 ns peak at 9.5 TW per quad (456 TW and 1.6 MJ in
# total).
#
# This pointing is not tuned for symmetry. Every cost below is a change from the same
# hohlraum without the window, so the asymmetry of that reference drive does not affect
# the comparison. The 2 mm window sits at the waist at φ = 90°, and its foil is 1.7, 2.5,
# or 3.6 µm of gold. The mesh is coarser than the default to keep the tutorial fast.

wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
resolution = (; nz = 24, nphi = 32, capsule_ntheta = 12, capsule_nphi = 24)
build(windows) = hohlraum(; length = L, radius = R, leh_radius = 1.55,
                          capsule_radius = 0.9, wall, windows, resolution...)
foil(thickness; kw...) = Material(:Au; albedo = BurnthroughAlbedo(; thickness, kw...), conversion = 0.8)
windows(thickness; gap = 0.0, at = (φw,), kw...) =
    [WallWindow(; phi, diameter = 2.0, gap, material = foil(thickness; kw...)) for phi in at]

pointing = Dict(:outer50 => (0.0, 5.01), :outer44 => (0.0, 5.20),
                :inner30 => (0.60, 3.63), :inner23 => (1.09, 3.09))
function aimed(b)
    r, z = pointing[b.group]
    φ = port_angles(b)[2]
    return remake(b; aim = (-r * cosd(φ), -r * sind(φ), sign(b.port[3]) * z))
end
quads = aimed.(nif_quads())
pulse = PulseShape([0.0, 0.3, 1.0, 1.4, 4.5, 5.0, 6.0, 7.5, 9.5, 10.0],
                   [0.0, 1.2, 1.2, 0.3, 0.3, 1.0, 1.0, 9.5, 9.5, 0.0])
@printf("laser energy %.2f MJ, peak power %.0f TW\n", 48 * pulse_energy(pulse) / 1e3, 48 * 9.5)

# [`drive_history`](@ref) marches the radiosity through the pulse quasi-statically. Each
# window element tracks a separate heat front driven by its incident flux, so the window
# burns through at the times that this flux implies. With `ylm = true`, the history also
# records the real spherical-harmonic coefficients of the capsule flux. The three
# thicknesses share one geometry, so they also share its view factors and deposition
# operator.
#
# The time steps are 0.2 ns, but a window's albedo falls to
# ``(1 - \mathcal{T})\,\alpha_\mathrm{before}`` over the 0.4 ns transition `width`, and
# two steps of that size would cross the whole transition. With `transition = 0.05`, the
# march inserts steps wherever an element's transition would advance by more than a
# twentieth of its full range in one step. The history plans these steps from the known or
# predicted burnthrough time of each element and returns every solved time in `time`.
#
# The open-hole bound and the linearized scenario below use standalone `solve` calls,
# which evaluate the wall's [`WallLossAlbedo`](@ref) at the time since the pulse start.
# The histories here do the same (`wall_history = false`), so every comparison uses the
# same wall model. By default, a drive history instead tracks the temperature history of
# each wall element, which lowers the wall albedo early in the peak.

times = 0.2:0.2:9.8
beams_at(τ) = with_pulses(quads, pulse, τ)
history(model, op, times) = drive_history(model, op, beams_at, times; lmax = 6, ylm = true,
                                          transition = 0.05, wall_history = false)
runs = Dict{Tuple{Float64,Float64},Any}()
shared = Dict{Float64,Any}()                       # view factors and operator per gap
for g in (0.0, 0.05), thickness in (1.7, 2.5, 3.6)
    t = build(windows(thickness; gap = g))
    if !haskey(shared, g)
        shared[g] = (RadiationModel(t; closed = true).F, DepositionOperator(t, quads))
    end
    F, op = shared[g]
    runs[(thickness, g)] = history(RadiationModel(t; F), op, times)
end
@printf("steps: %d given, %d–%d taken\n", length(times),
        extrema(length(h.time) for h in values(runs))...)

# The code below also runs a two-window case for the 2.5 µm foil with its gap, with the
# second window opposite the first at φ = 270°. This case has a different geometry, so it
# needs separate view factors and a separate deposition operator. Its model requests
# dense double-precision view factors (`storage = Float64`), so that the cancellation
# between the two windows, shown further below, holds within round-off. The default
# hierarchical storage rounds each factor to single precision, which would limit the
# cancellation to about nine digits.

tpair = build(windows(2.5; gap = 0.05, at = (φw, φw + 180)))
pair = history(RadiationModel(tpair; closed = true, storage = Float64), DepositionOperator(tpair, quads), times)

# The hohlraum without windows is the reference. `rebase` solves it at every time step of
# every windowed run, so each difference below compares results at identical times.

base_target = build(())
base_model, base_op = RadiationModel(base_target; closed = true), DepositionOperator(base_target, quads)
rebase(hs) = history(base_model, base_op, sort(unique(reduce(vcat, [h.time for h in hs]))))
base = rebase([collect(values(runs)); pair])
@printf("reference steps: %d\n", length(base.time))

# The figure below shows the changes in capsule radiation temperature and in ``P_2``
# relative to the hohlraum without a window. It also shows the ``m = 1`` amplitude of the
# capsule flux, ``\sqrt{c_{11}^2 + c_{1,-1}^2}/c_{00}``, and the window's heat front as a
# fraction of the foil areal mass. Solid lines show windows without a gap, and dashed lines
# show windows with a 50 µm open gap. The first output line gives the peak capsule
# radiation temperature without the window.

on(h, x) = x[indexin(h.time, base.time)]              # base values at the times of run h
P2(h) = h.moments[3, :] ./ h.moments[1, :]
P4(h) = h.moments[5, :] ./ h.moments[1, :]
amplitude(h, l, m) = hypot.(h.ylm[mode_index(l, m), :], h.ylm[mode_index(l, -m), :]) ./ h.ylm[1, :]
m1(h) = amplitude(h, 1, 1)
m2(h) = amplitude(h, 2, 2)
palette = Makie.wong_colors()
colors = Dict(1.7 => palette[6], 2.5 => palette[2], 3.6 => palette[1])
fig = Figure(size = (820, 700))
axT = Axis(fig[1, 1], ylabel = "ΔTᵣ (eV)", title = "Change in capsule Tᵣ")
axP = Axis(fig[1, 2], ylabel = "ΔP₂/P₀ (%)", title = "Change in P₂ from the window")
axM = Axis(fig[2, 1], xlabel = "time (ns)", ylabel = "|c₁,±₁|/c₀₀ (%)", title = "m = 1 amplitude")
axF = Axis(fig[2, 2], xlabel = "time (ns)", ylabel = "heat front / foil areal mass",
           title = "Heat front in the window")
hlines!(axT, [0.0], color = :black)
hlines!(axP, [0.0], color = :black)
for thickness in (1.7, 2.5, 3.6), g in (0.0, 0.05)
    h = runs[(thickness, g)]
    kw = (; color = colors[thickness], linestyle = g == 0 ? :solid : :dash)
    lines!(axT, h.time, h.Tr .- on(h, base.Tr); kw...)
    lines!(axP, h.time, 100 .* (P2(h) .- on(h, P2(base))); kw...)
    lines!(axM, h.time, 100 .* m1(h); kw...)
    g == 0 && lines!(axF, h.time, h.front[:window_1]; kw...)
end
hlines!(axF, [1.0], color = :gray50, linestyle = :dot)
ylims!(axF, 0, 2)
Legend(fig[3, 1:2],
       [[LineElement(color = :black)];
        [LineElement(color = colors[x]) for x in (1.7, 2.5, 3.6)];
        [LineElement(color = :gray30), LineElement(color = :gray30, linestyle = :dash)]],
       ["no window (reference)", "1.7 µm", "2.5 µm", "3.6 µm", "no gap", "50 µm open gap"],
       orientation = :horizontal, framevisible = false, nbanks = 1)
@printf("capsule Tᵣ without the window: %.0f eV at the peak\n", maximum(base.Tr))
pre(h) = h.time .< minimum(h.burnthrough[:window_1])   # steps before the front arrives
for g in (0.0, 0.05)
    hs = [runs[(x, g)] for x in (1.7, 2.5, 3.6)]
    @printf("before burnthrough, gap %2.0f µm: |ΔP₂| ≤ %.3f%%, m = 1 ≤ %.3f%%, |ΔTᵣ| ≤ %.2f eV\n", 1e3g,
            maximum(maximum(abs, 100 .* (P2(h) .- on(h, P2(base)))[pre(h)]) for h in hs),
            maximum(maximum(100 .* m1(h)[pre(h)]) for h in hs),
            maximum(maximum(abs, (h.Tr .- on(h, base.Tr))[pre(h)]) for h in hs))
end
fig

# Without a gap, the window costs nothing until it burns through. An intact window
# re-emits like the wall, and ``\Delta P_2`` and the ``m = 1`` amplitude stay below
# 0.03%, comparable to the effect of remeshing the wall. After burnthrough, the side of
# the capsule that faces the window cools. Thinner foils burn through earlier and transmit
# more. The 1.7 µm foil burns through at 4.8 ns during the second pulse step, the 2.5 µm
# foil at 6.3 ns on the rise, and the 3.6 µm foil at 7.1 ns just before the peak.
#
# At the peak, ``P_2`` increases by 0.3–0.7%, the ``m = 1`` amplitude reaches 0.4–0.8%,
# and the capsule radiation temperature drops by 0.9–1.8 eV. Each range runs from the
# 3.6 µm foil to the 1.7 µm foil. An open 50 µm gap leaks from the start of the pulse.
# Before burnthrough, the gap by itself adds up to 0.26% to ``P_2``, 0.39% to the
# ``m = 1`` amplitude, and 0.8 eV to the temperature drop. At the peak, it adds 0.27% to
# ``P_2``, 0.38% to ``m = 1``, and 0.9 eV to the window's cost.
#
# Capsule shape integrates the drive asymmetry over the pulse. The table therefore lists
# the changes in ``P_2`` and ``P_4`` and the ``m = 1`` and ``m = 2`` amplitudes, each
# weighted by the capsule flux from 5 ns onward, along with the ``P_2`` change at the
# peak. The drive-cost columns give the change in peak radiation temperature, the change in
# capsule energy absorbed over the pulse, and the energy that leaves through the window
# and gap (`window_loss`). `weights` assigns each time step half the interval between its
# two neighbors and assigns a whole interval to the first and last steps. On the uniform
# `times` grid, each weighted sum therefore equals the plain sum times the step.

function weights(τ)
    w = [(τ[min(k + 1, end)] - τ[max(k - 1, 1)]) / 2 for k in eachindex(τ)]
    w[1] *= 2
    w[end] *= 2
    return w
end
integral(h, x) = sum(weights(h.time) .* x)
function flux_weighted(h, x; from = 5.0)
    w = weights(h.time) .* (h.time .>= from) .* h.moments[1, :]
    return sum(w .* x) / sum(w)
end
function peak_mean(h, x)
    w = weights(h.time) .* (7.6 .<= h.time .<= 9.4)
    return sum(w .* x) / sum(w)
end
println("  Au    gap   burnthrough  ΔTᵣ peak  capsule energy  window loss   ΔP₂     ΔP₂     ΔP₄     m=1      m=2")
println(" (µm)  (µm)     (ns)        (eV)       (%)           (kJ)       peak   weighted weighted weighted weighted")
for g in (0.0, 0.05), thickness in (1.7, 2.5, 3.6)
    h = runs[(thickness, g)]
    tb = h.burnthrough[:window_1]
    @printf(" %.1f   %3.0f     %5.2f      %+6.1f      %+6.1f        %6.0f       %+5.2f%%  %+5.2f%%  %+5.2f%%   %4.2f%%   %4.2f%%\n",
            thickness, 1e3g, sum(tb) / length(tb), peak_mean(h, h.Tr) - peak_mean(base, base.Tr),
            100 * (integral(h, h.flux) / integral(base, base.flux) - 1), integral(h, h.window_loss),
            100 * (peak_mean(h, P2(h)) - peak_mean(base, P2(base))),
            100 * (flux_weighted(h, P2(h)) - flux_weighted(base, P2(base))),
            100 * (flux_weighted(h, P4(h)) - flux_weighted(base, P4(base))),
            100 * flux_weighted(h, m1(h)), 100 * flux_weighted(h, m2(h)))
end

# A thinner foil burns through earlier and transmits more, so the thinnest foil costs the
# most. From 3.6 µm to 1.7 µm, the flux-weighted ``\Delta P_2`` rises from 0.24% to
# 0.61%, the flux-weighted ``m = 1`` amplitude rises from 0.32% to 0.77%, and the capsule
# energy loss grows from 0.9% to 2.0%. With the 50 µm gap, the same ranges are 0.50–0.87%,
# 0.70–1.15%, and 1.9–3.1%. Multiplying the ``m = 1`` amplitude by ``\sqrt 3`` gives the
# amplitude ``\varepsilon_1`` of a flux ``1 + \varepsilon_1\cos\psi`` about the window
# direction, which is 0.6–2.0% here. The [Pointing and power errors](@ref) tutorial
# relates ``\varepsilon_1`` to the hot-spot velocity, at about 100 km/s per percent.
#
# The open hole bounds these losses from above. At the peak the window has already burned
# through, so its albedo no longer depends on the burnthrough time of each element. A
# solve at each peak step with `after = 0` and every window element burned through
# therefore gives the open-hole history exactly. The `open_hole` function below reuses
# the view factors and the deposition operator from the runs above.

peak_times = filter(τ -> 7.6 <= τ <= 9.4, collect(times))
at_peak(h, x) = (w = weights(peak_times); sum(w .* x[indexin(peak_times, h.time)]) / sum(w))
function open_hole(g)
    hole = Material(:Au; albedo = BurnthroughAlbedo(thickness = 2.5, after = 0), conversion = 0.8)
    t = build([WallWindow(; phi = φw, diameter = 2.0, gap = g, material = hole)])
    F, op = shared[g]
    model = RadiationModel(t; F)
    obs = elements(t, :capsule)
    W = ylm_weights(t, obs; lmax = 6)
    burned = zeros(nelements(t))                   # burnthrough times: all at 0 ns
    sols = [solve(model, deposit(op, beams_at(τ)); time = τ, burnthrough = burned)
            for τ in peak_times]
    moments = reduce(hcat, [legendre_moments(s.H, t, obs; lmax = 6) for s in sols])
    return (; time = peak_times, moments, Tr = radiation_temperature.(moments[1, :]),
            ylm = reduce(hcat, [W * s.H[obs] for s in sols]))
end
println("  peak, 7.6–9.4 ns              gap    ΔTᵣ     ΔP₂      m=1")
println("                                (µm)   (eV)")
for g in (0.0, 0.05)
    transmitting = [(@sprintf("%.1f µm foil", x), runs[(x, g)]) for x in (1.7, 2.5, 3.6)]
    for (label, r) in [("open hole (after = 0)", open_hole(g)); transmitting]
        @printf("  %-28s  %3.0f   %+5.1f   %+5.2f%%   %4.2f%%\n", label, 1e3g,
                at_peak(r, r.Tr) - at_peak(base, base.Tr),
                100 * (at_peak(r, P2(r)) - at_peak(base, P2(base))), 100 * at_peak(r, m1(r)))
    end
end

# At the peak and without the gap, the open hole costs four to eight times as much as the
# transmitting foils. It lowers the radiation temperature by 7.0 eV, raises ``P_2`` by
# 2.7%, and produces an ``m = 1`` amplitude of 3.3%. In either model, the gap adds about
# 0.27% to ``P_2`` and 0.9 eV to the temperature drop.
#
# ### Modes from one window and from two
#
# One window at the waist is mirror-symmetric about the waist plane and about the plane
# through the axis and the window center. Its pattern on the capsule therefore contains
# every azimuthal order ``m``, but only with even ``l + m``. A second window opposite the
# first adds the same pattern rotated by 180° about the axis, which multiplies each ``m``
# component by ``1 + (-1)^m``. The pair therefore doubles the even ``m`` and cancels the
# odd ones, including ``m = 1``. The NIF ports share that 180° rotation symmetry, so the
# hohlraum without windows has no odd ``m`` either.
#
# The table below lists the peak change in each ``m`` from the reference for the 2.5 µm
# foil with its gap. Each entry is ``\sqrt{\sum_{l,\pm} (\Delta c_{l,\pm m}/c_{00})^2}``,
# summed through ``l = 6``.

shape(h, i) = h.ylm[i, :] ./ h.ylm[1, :]
function by_m(h; lmax = 6)
    Δ = [peak_mean(h, shape(h, i)) - peak_mean(base, shape(base, i)) for i in 1:(lmax+1)^2]
    return [sqrt(sum(Δ[mode_index(l, s)]^2 for l in max(m, 1):lmax for s in unique((m, -m))))
            for m in 0:lmax]
end
single, double = by_m(runs[(2.5, 0.05)]), by_m(pair)
println("  m              ", join((@sprintf("%7d", m) for m in 0:6), ""))
for (label, a) in (("one window ", single), ("two windows", double))
    @printf("  %s (%%) %s\n", label, join((@sprintf("%7.3f", 100x) for x in a), ""))
end
odd = maximum(abs(pair.ylm[mode_index(l, m), k]) / pair.ylm[1, k]
              for l in 1:6 for m in -l:l if isodd(m) for k in eachindex(pair.time))
@printf("two windows, largest odd-m |c_lm|/c₀₀ over the pulse: %.1e\n", odd)

# In these units, ``c_{l0}/c_{00}`` equals ``(P_l/P_0)/\sqrt{2l+1}``, so the 0.32% in
# ``m = 0`` comes mostly from the 0.71% rise in ``P_2/P_0``. One window contributes most
# to ``m = 1``, then to ``m = 2`` and ``m = 3``, and little above ``m = 4``. The second
# window cancels the odd ``m`` within round-off and doubles the even ones to within 3%.
# The doubling is not exact because each window also lowers the radiation temperature of
# the whole hohlraum, which changes the flux that the other window transmits. A pair thus
# trades the ``m = 1`` of one window for twice its ``P_2`` and ``m = 2``.
#
# The maps below show the capsule flux at the end of the peak in equal-area Hammer
# projections, viewed from outside and centered at φ = 180°, midway between the window
# positions. Circles mark the first window and the position of the second. The maps come
# from the spherical-harmonic coefficients through ``l = 6``, which contain the low modes
# that a capsule responds to, rather than from the coarse capsule mesh. The top row shows
# the flux relative to its mean, without windows and with the 2.5 µm window and its gap.
# The bottom row subtracts the map without windows to show the change from one window and
# from two windows.

function ylm_field(c; lmax = 6)
    C = ylm_matrix(c, lmax)
    Y = zeros(lmax + 1, 2lmax + 1)
    mean = c[1] / sqrt(4π)                          # c₀₀ Y₀₀
    return (θ, φ) -> (Briareus._real_ylm!(Y, lmax, cosd(θ), deg2rad(φ)); 100 * (sum(C .* Y) / mean - 1))
end
φ0 = 180.0                                         # map center, between the window positions
deviation_map(h) = sphere_map(ylm_field(h.ylm[:, findfirst(≈(9.4), h.time)]); φ0)
base_map = deviation_map(base)
change_map(h) = (m = deviation_map(h); (m[1], m[2], m[3] .- base_map[3]))
h = runs[(2.5, 0.05)]
rows = (["no windows" => base_map, "one window" => deviation_map(h)],
        ["one window, change" => change_map(h),"two windows, change" => change_map(pair)])
limits = [ceil(maximum(maximum(abs, filter(isfinite, m[3])) for (_, m) in row)) for row in rows]
fig = Figure(size = (800, 470))
for (i, row) in enumerate(rows), (j, (title, m)) in enumerate(row)
    ax = sphere_axis(fig[i, j]; title, φ0)
    sphere_heatmap!(ax, m; colormap = :balance, colorrange = (-limits[i], limits[i]))
    mark_directions!(ax, [(90, φw), (90, φw + 180)]; φ0, marker = :circle, markersize = 14,
                     color = :transparent, strokecolor = :black, strokewidth = 2)
end
Colorbar(fig[1, 3]; colormap = :balance, colorrange = (-limits[1], limits[1]),
         height = Relative(0.8), label = "H/⟨H⟩ − 1 (%)")
Colorbar(fig[2, 3]; colormap = :balance, colorrange = (-limits[2], limits[2]),
         height = Relative(0.8), label = "change from no windows (%)")
rowgap!(fig.layout, 6)
fig

# Without windows, this untuned pointing drives the waist harder than the poles, giving a
# ``P_2/P_0 \approx -11\%`` that cone tuning would remove. One window cools the part of
# the waist that faces it, and the rest of the capsule gains flux relative to the mean.
# The change is a cold spot centered on the window, made of the ``m = 1`` and ``P_2`` from
# the table above plus the higher ``m`` that sharpen it. With two windows, the cold spots
# face each other across the axis, and the waist between them gains flux. The resulting
# ``\cos 2(\phi - 90°)`` pattern is the ``m = 2`` asymmetry.

# ### The window energy balance
#
# At any time, [`energy_balance`](@ref) splits the thin-foil window loss
# ``(1 - \alpha) H A`` into a transmitted part and an absorbed part. The transmitted part
# is ``s\mathcal{T} H A``, where ``s`` is the transition progress, from 0 for an intact
# foil to 1 once it has burned through. The absorbed part,
# ``(1 - s\mathcal{T})(1 - \alpha_\mathrm{before}) H A``, is what the foil absorbs as the
# wall does. `window_loss` is the transmitted part plus the escape through the open gap.
# The code below evaluates the balance at the end of the peak for the 2.5 µm window with a
# 50 µm gap.

t = build(windows(2.5; gap = 0.05))
F, op = shared[0.05]
model = RadiationModel(t; F)
tb = fill(NaN, nelements(t))
tb[elements(t, :window_1)] .= h.burnthrough[:window_1]
sol = solve(model, deposit(op, beams_at(9.4)); time = 9.4, burnthrough = tb)
bal = energy_balance(sol)
@printf("source %.1f TW: absorbed %.1f, entrance holes %.1f, window transmits %.2f, gap %.2f, lost %.1e\n",
        bal.source, sum(values(bal.absorbed)), bal.escaped[:leh_top] + bal.escaped[:leh_bottom],
        bal.transmitted[:window_1], bal.escaped[:window_1_gap],
        bal.source - sum(values(bal.absorbed)) - sum(values(bal.escaped)) - sum(values(bal.transmitted)))
@printf("window loss from the history at 9.4 ns: %.2f TW\n", h.window_loss[findfirst(≈(9.4), h.time)])
on_window = [sol.H[e] * t.elem_area[e] for e in elements(t, :window_1)]
Te = [radiation_temperature(sol.H[e]) for e in elements(t, :window_1)]
law = sum(foil_transmission.(Ref(BurnthroughAlbedo(thickness = 2.5)), Te) .* on_window) / sum(on_window)
@printf("incident on the window %.2f TW at %.0f–%.0f eV, transmitted fraction %.6f (law %.6f)\n",
        sum(on_window), extrema(Te)..., bal.transmitted[:window_1] / sum(on_window), law)

# The accounting closes within round-off, and each element of the burned-through window
# transmits the fraction ``\mathcal{T}`` for the radiation temperature of its incident
# flux. The second output line gives the history's `window_loss` at the same time, for
# comparison with the sum of the transmitted and gap powers.

# ### An upper estimate of the transmission
#
# The constant gray fraction of Lester et al.'s eq. 2 keeps the mean free path at its
# 300–350 eV estimate through the whole foil and at all times. This section reruns the
# windows without gaps with this fraction, `transmission = eddington_transmission(τ)`, as
# an upper estimate. The table lists these runs beside the runs above. `costs` compares
# each history with the hohlraum without windows, solved at the same times, and computes
# the quantities from the first table.

function costs(h, b)
    on_b(x) = x[indexin(h.time, b.time)]
    return (; burnthrough = sum(h.burnthrough[:window_1]) / length(h.burnthrough[:window_1]),
            energy = 100 * (integral(h, h.flux) / integral(b, b.flux) - 1),
            loss = integral(h, h.window_loss),
            P2 = 100 * (flux_weighted(h, P2(h)) - flux_weighted(b, P2(b))),
            m1 = 100 * flux_weighted(h, m1(h)), Tr = peak_mean(h, h.Tr) - peak_mean(h, on_b(b.Tr)))
end
F0, op0 = shared[0.0]
gray(x) = eddington_transmission(optical_depth(BurnthroughAlbedo(thickness = x)))
upper = Dict(x => history(RadiationModel(build(windows(x; transmission = gray(x))); F = F0),
                          op0, times) for x in (1.7, 2.5, 3.6))
base_upper = rebase([collect(values(upper)); [runs[(x, 0.0)] for x in (1.7, 2.5, 3.6)]])
println("  Au    transmission   burnthrough  ΔTᵣ peak  capsule energy  window loss  ΔP₂ weighted  m=1 weighted")
println(" (µm)                    (ns)        (eV)       (%)            (kJ)")
for x in (1.7, 2.5, 3.6), (label, h) in (("diffusion", runs[(x, 0.0)]), ("constant gray", upper[x]))
    c = costs(h, base_upper)
    @printf(" %.1f   %-13s   %5.2f     %+5.1f      %+5.2f         %5.0f        %+5.2f%%        %4.2f%%\n",
            x, label, c.burnthrough, c.Tr, c.energy, c.loss, c.P2, c.m1)
end
@printf("wall Tᵣ at burnthrough: %s eV; at the peak %.0f eV\n",
        join((@sprintf("%.0f", runs[(x, 0.0)].wall_Tr[findfirst(≥(costs(runs[(x, 0.0)], base).burnthrough),
                                                                 runs[(x, 0.0)].time)])
              for x in (1.7, 2.5, 3.6)), ", "), peak_mean(base, base.wall_Tr))

# The windows burn through while the wall is at 150–285 eV, and even at the peak the wall
# remains near 310 eV, below the 325 eV reference of the constant fraction. The colder,
# more opaque rear of the foil lowers the transmission further. The default windows
# therefore lose 25–30% less energy than the windows with the constant fraction. For the
# 1.7 µm foil, the constant fraction raises the flux-weighted ``\Delta P_2`` from 0.61% to
# 0.85% and the capsule-energy cost from 2.0% to 2.8%. For the 3.6 µm foil, it raises the
# same two quantities from 0.24% to 0.34% and from 0.84% to 1.18%. The burnthrough times do
# not change, because the transmission starts only after the front is through.
#
# ### A gap that closes
#
# The 50 µm gap above stays open throughout the pulse, but plasma blown off its gold walls
# fills it. [`GapClosure`](@ref) keeps a gap open until a closure time, so that all the
# flux on it leaves the hohlraum. Across the following 0.4 ns step, the gap becomes
# wall-like. The closure time is an input, because this model does not compute it. The
# code below runs the 2.5 µm window with a gap that closes at 3 ns, before the window
# burns through, and at 7 ns, after burnthrough. The table lists both cases beside the
# window without a gap and the window with a gap open throughout.

closing_gap(tc) = Material(:Au; albedo = GapClosure(closure = tc), conversion = 0.8)
gapped(tc) = build([WallWindow(; phi = φw, diameter = 2.0, gap = 0.05, gap_material = closing_gap(tc),
                               material = foil(2.5))])
Fg = RadiationModel(gapped(3.0); closed = true).F          # one geometry for both closures
opg = DepositionOperator(gapped(3.0), quads)
closes = Dict(tc => history(RadiationModel(gapped(tc); F = Fg), opg, times) for tc in (3.0, 7.0))
base_closes = rebase([collect(values(closes)); runs[(2.5, 0.0)]; runs[(2.5, 0.05)]])
println("  2.5 µm window         ΔTᵣ peak  capsule energy  window loss  ΔP₂ weighted  m=1 weighted")
for (label, h) in (("no gap", runs[(2.5, 0.0)]), ("gap closing at 3 ns", closes[3.0]),
                   ("gap closing at 7 ns", closes[7.0]), ("gap open throughout", runs[(2.5, 0.05)]))
    c = costs(h, base_closes)
    @printf("  %-20s   %+5.1f      %+5.2f          %5.0f        %+5.2f%%        %4.2f%%\n",
            label, c.Tr, c.energy, c.loss, c.P2, c.m1)
end

# A gap that closes at 3 ns adds no measurable cost beyond the window, because it leaks
# only during the picket and the foot. A gap that closes at 7 ns, after the window has
# burned through but before the peak, adds 0.17% to the capsule-energy loss, 0.03% to
# ``P_2``, and 0.06% to the ``m = 1`` amplitude. These costs are a sixth or less of what a
# gap open throughout adds, which is 1.06%, 0.26%, and 0.38%. The time that a gap stays
# open therefore sets most of its cost, and the open-gap rows of the first table give the
# upper bound.

# ## A linear model about the peak
#
# Designing a drive that compensates for the window is a problem for the optimization API.
# The correction can use cone or quad powers, quad pointing, or quad pulse shapes that
# change at burnthrough. Set it up with a [`Scenario`](@ref), an objective such as
# [`asymmetry_objective`](@ref) whose `reference` is the shape without the window, and
# [`optimize_pointing`](@ref). The optimizer needs a capsule-flux model that is linear in
# the laser source. At the peak, with the window burned through and the wall at its peak
# albedo, a `Scenario` whose `albedo` holds the converged albedos of a solution provides
# exactly that model. Its flux response uses fixed albedos, so it reproduces the solution
# that supplied them.

tpeak = 8.6
twin = build(windows(2.5))
burned = fill(NaN, nelements(twin))
burned[elements(twin, :window_1)] .= runs[(2.5, 0.0)].burnthrough[:window_1]
sol_win = solve(RadiationModel(twin; F = F0), deposit(op0, beams_at(tpeak)); time = tpeak,
                burnthrough = burned)
S_win = Scenario(twin, beams_at(tpeak); observe = :capsule, time = tpeak, albedo = sol_win.albedo,
                 viewfactor_kw = (; F = F0))
a = legendre_moments(sol_win.H, twin, elements(twin, :capsule); lmax = 2)
b = flux_moments(evaluate(S_win, initial_parameters(S_win.param)); lmax = 2)
@printf("P₂/P₀ at %.1f ns with the window: solve %+.6f%%, linearized scenario %+.6f%%\n", tpeak,
        100 * a[3] / a[1], 100 * b[3] / b[1])

# This linear model holds only after burnthrough. Before burnthrough the window costs
# nothing, so a correction that acts throughout the pulse would create an asymmetry during
# that time instead of removing one. A power correction can be switched on at burnthrough,
# and the heat front above predicts that time to within about 0.2 ns of the Nova data. A
# pointing correction cannot change during the shot.

# ## What a gray view-factor model leaves out
#
# The model computes the loss geometry exactly, but its physics after burnthrough is the
# gray diffusion estimate above. The open hole, `after = 0`, bounds the loss from above.
# The model has the following limitations:
#
# - The foil is planar and steady.
# - The mean free path tracks the temperature only through the ``T^{1.5}`` scaling of the
#   opacity fit. The density stays at the assumed expansion, and the fit is extrapolated
#   beyond its 100–200 eV range.
# - The heated backing absorbs part of what the gold transmits and radiates part back,
#   but the model counts all of the transmitted flux as lost.
# - The closure time of a closing gap comes from outside the model, either from a
#   hydrodynamic estimate or from a measurement.
# - The view-factor model has no capsule hydrodynamics, so it computes flux asymmetries
#   but not the capsule shape they imprint.

# ## What this checks
#
# - A circular window and its gap have the areas ``\pi d^2/4`` and
#   ``\pi[(d/2 + g)^2 - (d/2)^2]`` within round-off. The equal-area edge polygon and the
#   exact curved triangle areas on the cylinder make these areas exact, and the wall,
#   window, and gap tile the cylinder exactly.
# - The integrated heat front reproduces the constant-temperature closed form within
#   round-off. For ramps, it agrees with Hammer and Rosen's exact self-similar solution
#   to 2.2% and with Shussman and Heizler's to 0.7%. It also agrees with Hammer and
#   Rosen's simulated ablated mass, and the residual has an identified cause.
# - Over 0.8–3 µm, the heat front and the transition width reproduce the measured
#   burnthrough times of gold foils on a 260 eV hohlraum wall within the data scatter.
#   A constant-temperature estimate does not.
# - The thin-foil energy accounting closes within round-off at a single time. The
#   burned-through window transmits the fraction ``\mathcal{T}`` for the temperature of
#   each element, and the accounting agrees with the window loss that the drive history
#   tracks.
# - Two windows related by the 180° rotation about the axis, which the ports share, add
#   no odd-``m`` harmonics, while one window produces ``m = 1``.
# - At 325 eV, Hammer and Rosen's gold opacity fit gives the 2.5 µm foil
#   ``\tau = 5.9``, within 20% of Lester et al.'s ``\tau \sim 5``.
# - A scenario linearized about the peak-solution albedos reproduces the ``P_2`` of that
#   solution within round-off.
#
# The test suite (`test/windows.jl`, `test/burnthrough.jl`) adds the following checks:
#
# - The view-factor rows of a windowed hohlraum close as well as those of a hohlraum
#   without windows.
# - The view factors of a windowed hohlraum satisfy reciprocity.
# - The burnthrough time of each window element in the drive history matches the
#   standalone estimate from the temperature history of that element.
# - With a constant transmission ``\mathcal{T}``, the drive history sends exactly that
#   fraction of the incident power on a burned-through window to `transmitted`.
# - A history refined through the transitions tracks a uniformly fine history five times
#   more closely than the unrefined steps do.
# - The default transmission of each burned-through element equals the diffusion law at
#   the converged temperature of that element, and the law matches a direct integration
#   of the diffusion equation through the foil.
# - An open `GapClosure` gap matches the open aperture gap, and a closed one matches the
#   wall. A half-closed gap transmits half of its incident power.
