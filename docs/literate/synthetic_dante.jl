# # Radiation temperature and a synthetic Dante
#
# The radiation temperature of a hohlraum is measured from outside. Dante is an array of
# filtered x-ray diodes (XRDs) that views the hot wall through a laser entrance hole (LEH)
# at a fixed angle. Each channel combines filters, sometimes a grazing-incidence mirror,
# and a diode cathode, and so responds to one band of photon energies. An unfold turns the
# channel voltages into a spectrum, its integral into a power per steradian, and that
# power over the projected area of the hole into a brightness temperature, the Dante
# ``T_r``. NIF has two Dantes, and OMEGA has one. NIF Dante 1 and the OMEGA Dante both view
# the hohlraum at about 37° from its axis (36.75° and 37.37°; NIF User Guide 2024-09,
# Table 5-1; May et al. 2012, OSTI 1226204).
#
# The Dante ``T_r`` is the brightness of the part of the cavity seen through the hole,
# and it differs from the temperature of the radiation that drives the capsule. This
# tutorial builds the 18 channels of NIF Dante 1 from their hardware, checks one of them
# against its published calibration and the unfold against exact Planckians, makes a
# synthetic Dante signal from the radiation field of a driven hohlraum, unfolds it, and
# shows how the view angle, through the areas of wall, capsule and open hole in view,
# moves the Dante ``T_r`` away from the temperature that the capsule sees.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2)

# ## The channels
#
# [`dante1_responses`](@ref) returns the channels of NIF Dante 1 as configured from
# October 2021 (Rubery et al., Rev. Sci. Instrum. 2023, OSTI 1975922, Fig. 4). Each
# [`DanteResponse`](@ref) is built from its filters (Henke transmissions), the 8.8% open
# grid, a mirror on three channels and an Al, Cr or Ni cathode. The cathode sensitivities
# and the mirror reflectivities are fitted to the curves of that paper, digitized in the
# repository (research notes, "Dante channel responses and the unfold"). The fields `E`
# (eV) and `R` (V/GW) tabulate each response, and a spectrum ``dI/dE`` (GW/sr/eV) gives
# the voltage
#
# ```math
# V = \Omega \int \frac{dI}{dE}\, R(E)\, dE,
# ```
#
# with ``\Omega`` the solid angle of the channel (Harris et al., Rev. Sci. Instrum. 92,
# 033505 (2021), eq. 1). The band of each channel is where the response exceeds half of
# its peak:

channels = dante1_responses()
function half_maximum_band(c)
    m = argmax(c.R)
    i, j = m, m
    while i > 1 && c.R[i] > c.R[m] / 2; i -= 1; end
    while j < length(c.R) && c.R[j] > c.R[m] / 2; j += 1; end
    return c.E[i], c.E[m], c.E[j]
end
println("channel  nominal (eV)  peak (eV)  half-maximum band (eV)  peak ΩR (V per GW/sr)")
for c in channels
    lo, pk, hi = half_maximum_band(c)
    @printf("%5d    %8.0f    %8.0f    %6.0f – %6.0f          %.2e\n", c.number, c.energy, pk, lo, hi,
            c.solid_angle * maximum(c.R))
end

# Most bands close at an absorption edge of the filter just above the nominal energy, and
# their peaks lie 7–14% above it (16% for channel 2). Channels 11, 16 and 18 are broad.
# Several channels repeat the same hardware (1 and 8 differ only by the grid, 7 and 15,
# 10 and 14 are identical), as cross-checks of the diodes.

fig = Figure(size = (860, 460))
energy_ticks = ([100, 300, 1000, 3000, 10_000, 30_000], ["100", "300", "1000", "3000", "10⁴", "3×10⁴"])
ax = Axis(fig[1, 1]; xscale = log10, yscale = log10, xlabel = "photon energy (eV)", xticks = energy_ticks,
          ylabel = "ΩR (V per GW/sr)", title = "NIF Dante 1 channels (from October 2021)")
colors = cgrad(:viridis, length(channels); categorical = true)
order = sortperm([c.energy for c in channels])
peak = maximum(c.solid_angle * maximum(c.R) for c in channels)
for (k, i) in enumerate(order)
    c = channels[i]
    y = c.solid_angle .* c.R
    y[y .< 1e-3 * maximum(y)] .= NaN              # each channel down to 10⁻³ of its peak
    lines!(ax, c.E, y; color = colors[k], label = "$(c.number) ($(round(Int, c.energy)) eV)")
end
ylims!(ax, peak * 1e-4, peak * 2)
xlims!(ax, 50, 30_000)
Legend(fig[1, 2], ax; framevisible = false, labelsize = 11, nbanks = 2, rowgap = 0)
fig

# ## Channel 2 against its calibration
#
# Channel 2 is the 2–4 keV channel, a Cr/Sc multilayer mirror at 1.9° behind 47 µm of
# polyimide on an Al cathode. Rubery et al. (2023, §II.D) give its calibration as
# 0.97 TW/sr in the 2–4 keV band per volt at the diode. For power spread evenly over
# 2–4 keV the model gives:

c2 = channels[2]
in_band = [i for i in 1:length(c2.E)-1 if 2000 <= c2.E[i] && c2.E[i+1] <= 4000]
volts_per_TWsr = c2.solid_angle * sum((c2.R[i] + c2.R[i+1]) / 2 * (c2.E[i+1] - c2.E[i]) for i in in_band) *
                 1e3 / (c2.E[in_band[end]+1] - c2.E[in_band[1]])
@printf("channel 2: %.3f TW/sr per volt (published 0.97 ± 8.7%%)\n", 1 / volts_per_TWsr)

# The model is within 0.2% of the published calibration, which was not used in building
# it: the cathode sensitivity was fitted to the Al diode curve and the mirror read from its
# reflectivity curve (Rubery et al. 2023, Fig. 8).
#
# ## Unfolding a Planckian
#
# [`dante_unfold`](@ref) turns voltages back into a spectrum as the Dante analysis does.
# It starts from a Planckian matched to the channels below 1.5 keV, then adjusts the
# spectrum until it reproduces every voltage. With `method = :traditional` the spectrum
# is a sum of Gaussians, one per channel, with an M-band Gaussian in the start spectrum
# (Harris et al. 2021, §II). With `method = :smooth` the spectrum is the start Planckian
# times a smooth positive factor. ``T_r = (\pi I / \sigma A \cos\theta)^{1/4}``, with
# ``I`` the power per steradian between 50 eV and 20 keV and ``A\cos\theta`` the
# projected area of the hole.
#
# A blackbody seen through a hole is the exact test. The voltages of a Planckian at
# temperature ``T`` follow from the formula above by trapezoidal quadrature on the grid of
# each response, through a 3.1 mm hole seen at 37°. The unfold integrates from 50 eV to
# 20 keV, so the exact answer is ``T F^{1/4}``, with ``F`` the fraction of the Planckian
# in that range ([`planck_fraction`](@ref)).

planck_shape(E, T) = (x = E / T; x > 700 ? 0.0 : 15 / π^4 * x^3 / expm1(x) / T)   # per eV
function planck_volts(c, T; area, cosv)
    f = [c.R[i] * 1e3 * area * cosv / π * SIGMA_SB * T^4 * planck_shape(c.E[i], T) for i in eachindex(c.E)]
    return c.solid_angle * sum((f[i] + f[i+1]) / 2 * (c.E[i+1] - c.E[i]) for i in 1:length(f)-1)
end
cos37 = cosd(37)
function unfold_table(hole)
    println("  T (eV)   exact      smooth     traditional (misfit)   no M-band start   start × area")
    for T in (100.0, 150.0, 200.0, 250.0, 300.0, 350.0)
        V = [planck_volts(c, T; area = hole, cosv = cos37) for c in channels]
        exact = T * planck_fraction(T, 50.0, 20_000.0)^0.25
        sm = dante_unfold(channels, V; area = hole, cos = cos37, method = :smooth)
        tr = dante_unfold(channels, V; area = hole, cos = cos37)
        t0 = dante_unfold(channels, V; area = hole, cos = cos37, mband = (0.0, 2500.0, 600.0))
        ts = dante_unfold(channels, V; area = hole, cos = cos37, mband = (hole / (π * 1.55^2), 2500.0, 600.0))
        @printf("%7.0f   %8.3f   %8.3f   %8.3f (%.0e)     %8.3f          %8.3f\n", T, exact, sm.Tr, tr.Tr,
                tr.misfit, t0.Tr, ts.Tr)
    end
end
unfold_table(π * 1.55^2)          # a 3.1 mm hole

# The smooth unfold returns the exact temperature at every ``T``, since a Planckian
# reproduces itself. The traditional unfold is exact without the M-band start, and with
# the default start it is within 0.07 eV from 250 eV up. That start, an M-band Gaussian of
# 1 GW/sr/eV at 2.5 keV (Harris et al. 2021), is sized for the signal of a large NIF
# hohlraum at peak power. Below about 200 eV it exceeds the whole signal of the M-band
# channels, and the unfold fails (misfit near 100 at 100 eV). The signal scales with the
# area of the hole, so a smaller hole moves the failure to higher temperatures. Through a
# hole 1.2 mm in diameter, a size closer to those of OMEGA hohlraums, the default start
# misses by 0.45 eV at 250 eV, and a start scaled by the area of the hole (the `mband`
# keyword; last column) gives back the results of the 3.1 mm hole:

unfold_table(π * 0.6^2)           # a 1.2 mm hole
#
# ## A driven hohlraum
#
# The hohlraum is a gold cylinder 10.1 mm long and 5.75 mm in diameter, with 3.1 mm LEHs
# and a capsule of 0.9 mm radius, meshed at 0.3 mm. The 48 NIF quads at 8 TW each are
# aimed at the illustrative example pointing of the other tutorials (research notes,
# "Example NIF cone pointing: unsourced"). The gray solve gives the radiosity of every
# element, and two temperatures inside the cavity. One is that of the mean incident flux
# on the capsule, the temperature that drives it; the other is that of the mean incident
# flux on the wall and caps.

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9, h = 0.3)
pointing = Dict(:outer50 => (5.01, 0.0), :outer44 => (5.20, 0.0), :inner30 => (3.63, -0.60),
                :inner23 => (3.09, -1.09))
quads = nif_quads(power = 8.0)
p = GroupPointing(quads; fields = (:z, :r))
beams = apply(p, parameters(p; (k => (z = v[1], r = v[2]) for (k, v) in pointing)...))
model = RadiationModel(target)
op = DepositionOperator(target, beams)
sol = solve(model, deposit(op, beams))
T_capsule = wall_temperature(sol, :capsule)
T_wall = wall_temperature(sol, :wall, :cap_top, :cap_bottom)
@printf("%d elements; capsule Tr %.1f eV, wall Tr %.1f eV\n", nelements(target), T_capsule, T_wall)

# ## The synthetic signal
#
# [`dante1`](@ref) is NIF Dante 1 at its port, viewing the whole target over a 60 mm
# field with its ``T_r`` referred to the initial area of the lower LEH. [`dante`](@ref)
# on the gray solution gives the power per steradian toward the detector and ``T_r``.
# The channel voltages need a spectrum. [`spectral_solve`](@ref) splits the gray solution
# into 42 photon-energy groups ([`spectral_edges`](@ref)): converted laser x-rays and
# re-emission as Planckians at the local temperatures, and the laser-produced gold M-band
# above 1.8 keV of [`nif_mband`](@ref), with the group albedos of [`mband_albedo`](@ref)
# calibrated to the recirculating M-band of Dewald et al. (Phys. Plasmas 27, 2020). The
# M-band model is an engineering model (research notes, "Spectral radiosity, M-band and
# a synthetic Dante"). The same split without the M-band is the Planckian comparison.

d1 = dante1()
gray = dante(d1, sol)
E = spectral_edges()
mb = nif_mband()
with_mband = spectral_solve(sol; edges = E, mband = mb, mband_power = mband_power(mb, op, beams),
                            albedo = mband_albedo(target, mb, E), thermalize = true)
planckian = spectral_solve(sol; edges = E)
signals = map((("with the M-band", with_mband), ("Planckian only", planckian))) do (name, s)
    d = dante(d1, s)
    smooth = dante_unfold(d1.channels, d.channels; area = d.area, cos = d.cos, method = :smooth)
    (; name, d, smooth)
end
@printf("gray: I %.4f TW/sr, Tr %.2f eV\n", gray.intensity, gray.Tr)
for s in signals
    @printf("%-16s I %.4f TW/sr; Tr %.2f eV, unfolded %.2f (traditional), %.2f (smooth)\n",
            s.name, s.d.intensity, s.d.Tr, s.d.Tr_unfold, s.smooth.Tr)
    @printf("%-16s share above 1.8 keV %.3f; color temperature %.1f eV\n", "",
            s.d.mband_fraction, s.d.color_temperature)
end

# The voltages of the 18 channels, for the spectrum with the M-band:

for (k, c) in enumerate(d1.channels)
    @printf("%3d %6.0f eV %10.3g V%s", c.number, c.energy, signals[1].d.channels[k], k % 3 == 0 ? "\n" : "    ")
end

# Both unfolds return the ``T_r`` of the input within 0.8 eV: the smooth one within
# 0.02 eV, the traditional one 0.5–0.7 eV low, since its Gaussians spread the power of the
# high channels into the thermal band. That is well inside the 1.5% (1σ) in ``T_r``
# quoted for Dante (Rubery et al. 2023, §II.C). The color temperature of the channels below
# 1.5 keV, the start of the unfold, is 15–21 eV below ``T_r`` here, so it is not a measure
# of the wall temperature. The figure compares the spectrum seen through the hole with a
# Planckian at the same ``T_r`` and with the two unfolds.

let s = signals[1], d = s.d
    fig = Figure(size = (820, 480))
    ax = Axis(fig[1, 1]; xscale = log10, yscale = log10, xlabel = "photon energy (eV)", xticks = energy_ticks,
              ylabel = "dI/dE (GW/sr/eV)", title = "Dante 1 view, Tr = $(round(d.Tr; digits = 1)) eV")
    g = [k for k in 1:length(d.edges)-1 if d.edges[k] >= 50 && isfinite(d.edges[k+1])]
    for k in g
        lines!(ax, [d.edges[k], d.edges[k+1]], fill(1e3 * d.spectrum[k] / (d.edges[k+1] - d.edges[k]), 2);
               color = :black, linewidth = 2.5, label = k == g[1] ? "synthetic spectrum (groups)" : nothing)
    end
    x = exp.(range(log(50), log(20_000), 400))
    lines!(ax, x, [1e3 * d.area * d.cos / π * SIGMA_SB * d.Tr^4 * planck_shape(e, d.Tr) for e in x];
           color = :gray50, linestyle = :dash, label = "Planckian at Tr")
    lines!(ax, d.unfold.energy, max.(d.unfold.spectrum, 1e-12); color = Makie.wong_colors()[1],
           label = "traditional unfold")
    lines!(ax, s.smooth.energy, s.smooth.spectrum; color = Makie.wong_colors()[2], label = "smooth unfold")
    top = maximum(s.smooth.spectrum)
    ylims!(ax, 1e-5top, 2top)
    xlims!(ax, 50, 20_000)
    axislegend(ax; position = :lb, framevisible = false, labelsize = 12)
    fig
end

# Above 1.8 keV the spectrum has the M-band on top of the thermal tail, 15% of the power
# against 9% for the Planckian split, and the channels above 2 keV (2, 11, 12, 13, 18)
# record it. Both unfolds follow the M-band shoulder up to 2.85 keV. Above about 3.5 keV
# only the broad channels respond: the traditional unfold goes negative there (the gap in
# its curve) and rises again in a Gaussian bump, and the smooth unfold falls with the
# thermal tail of its start Planckian.
#
# ## Energy and line-of-sight checks
#
# Summed over the groups, the intensity of the spectrum seen by Dante equals that of the
# gray solution. The intensity is also computed a second way. [`dante`](@ref) casts
# 400 × 400 parallel rays across the field, while
# [`line_of_sight_power`](@ref) samples points on every element and tests each for a
# clear path toward the detector. The intensity of an unfold covers 50 eV to 20 keV, so
# the input spectrum is cut to the groups in that range for comparison.

los = line_of_sight_power(target, sol.B, d1.direction)
@printf("groups summed against the gray intensity: %.1e relative\n",
        maximum(abs(s.d.intensity - gray.intensity) for s in signals) / gray.intensity)
@printf("dante against line_of_sight_power: %.4f and %.4f TW/sr (%.1e relative)\n",
        gray.intensity, los, (gray.intensity - los) / los)
for s in signals
    d = s.d
    band = sum(d.spectrum[k] for k in 1:length(d.edges)-1 if d.edges[k] >= 50 && d.edges[k+1] <= 20_000)
    @printf("%-16s spectrum 50 eV – 20 keV %.4f TW/sr; unfolds %.4f (traditional), %.4f (smooth)\n",
            s.name, band, d.unfold.intensity, s.smooth.intensity)
end
@printf("Tr from the intensity: %.4f eV (dante %.4f eV)\n",
        (π * gray.intensity / (SIGMA_SB * gray.area * gray.cos))^0.25, gray.Tr)

# ## What Dante sees
#
# Dante measures the cavity only through the hole, and what lies behind the hole depends on
# the view angle. [`DanteView`](@ref) places a detector at any angle; through the lower
# LEH, at an angle ``\alpha`` from the axis, its polar angle is ``180° - \alpha``.
# [`visible_area`](@ref) gives the projected area of each part in view, and what remains
# of the projected hole is the far LEH, through which the view leaves the cavity. The
# azimuth is that of Dante 1 throughout.

αs = 0.0:2.5:60.0
sweep = map(αs) do α
    v = DanteView(180 - α, 274; through = :leh_bottom)
    d = dante(v, sol)
    seen = visible_area(v, target)
    open = d.area * d.cos
    parts = Dict(k => get(seen, k, 0.0) / open for k in (:wall, :cap_top, :capsule))
    (; α, Tr = d.Tr, parts..., dark = 1 - sum(values(seen)) / open)
end
fig = Figure(size = (820, 620))
ax1 = Axis(fig[1, 1]; ylabel = "Tr (eV)", xticklabelsvisible = false)
lines!(ax1, αs, [s.Tr for s in sweep]; color = :black, label = "Dante Tr through the lower LEH")
hlines!(ax1, [T_capsule]; color = Makie.wong_colors()[2], linestyle = :dash, label = "capsule")
hlines!(ax1, [T_wall]; color = Makie.wong_colors()[1], linestyle = :dash, label = "wall and caps")
vlines!(ax1, [36.75, 37.37]; color = :gray60, linewidth = 1)
axislegend(ax1; position = :rb, framevisible = false, labelsize = 12)
ax2 = Axis(fig[2, 1]; xlabel = "view angle from the hohlraum axis (°)", ylabel = "share of the projected LEH")
lower = zeros(length(sweep))
for (k, label, color) in ((:capsule, "capsule", Makie.wong_colors()[2]), (:wall, "wall", Makie.wong_colors()[1]),
                          (:cap_top, "far cap", Makie.wong_colors()[3]), (:dark, "far LEH (dark)", :gray30))
    upper = lower .+ [getproperty(s, k) for s in sweep]
    band!(ax2, collect(αs), lower, upper; color = (color, 0.6), label)
    global lower = upper
end
vlines!(ax2, [36.75, 37.37]; color = :gray60, linewidth = 1)
ylims!(ax2, 0, 1)
axislegend(ax2; position = :rt, framevisible = false, labelsize = 12)
linkxaxes!(ax1, ax2)
rowsize!(fig.layout, 2, Relative(0.4))
fig

# Near the axis the view passes through both holes, and the capsule and the open far
# LEH fill most of it, so the Dante ``T_r`` falls far below both temperatures inside: the
# far hole is dark, and the reference area counts it. From about 27° on, Dante sees only
# the wall, and between 22° and 57° ``T_r`` lies above the capsule temperature. The
# outer-cone laser spots, hotter than the mean wall, lie on the wall in view near the
# lower LEH. At the 37° of both Dantes the measured ``T_r`` exceeds the temperature that
# drives the capsule:

@printf("Dante 1 Tr %.1f eV, capsule %.1f eV, wall and caps %.1f eV\n", gray.Tr, T_capsule, T_wall)

# The azimuth matters too, since the laser spots are discrete. At 36.75° from the axis
# around the full circle of azimuths:

around = [dante(DanteView(143.25, φ; through = :leh_bottom), sol).Tr for φ in 0:7.5:352.5]
@printf("Tr over azimuth: %.1f to %.1f eV\n", extrema(around)...)

# The difference between the Dante ``T_r`` and the drive on the capsule is a property of
# the geometry and the pointing, so it is computed for each design. With a closing LEH
# ([`drive_history`](@ref) with a closure model) the reference area adds a second term:
# Dante refers ``T_r`` to the initial area of the hole, and `Tr_open` of [`dante`](@ref)
# refers it to the open area at each time.
#
# On OMEGA the same functions apply, with the hohlraum axis placed relative to the Dante
# port. The OMEGA channel set (Rubery et al. 2023, Fig. 13) and the port are in the
# built-in definition `omega_dante`, without the solid angles, which are not public. A
# group that has them extends the definition ([`diagnostic`](@ref)).
#
# ## What this checks
#
# - **Channel 2 against its published calibration.** The model gives 0.968 TW/sr per volt
#   for power spread over 2–4 keV against 0.97 ± 8.7% (Rubery et al. 2023, §II.D). The
#   calibration was not a fit target.
# - **The unfold against exact Planckians.** For Planckians at 100–350 eV seen through a
#   3.1 mm hole at 37°, the smooth unfold returns ``T F^{1/4}`` (the Planck fraction in
#   50 eV – 20 keV) to 10⁻³ eV, and so does the traditional unfold without the M-band
#   start; with the default start it is within 0.07 eV from 250 eV up. Through a 1.2 mm
#   hole the default start misses by up to 0.45 eV from 250 eV up, and a start scaled by
#   the area of the hole gives back the results of the 3.1 mm hole.
# - **Energy.** The group spectra sum to the gray intensity within 10⁻¹⁴. Between 50 eV
#   and 20 keV the smooth unfold matches the intensity of the input spectrum within
#   4×10⁻⁴ and the traditional unfold within 1%, consistent with their ``T_r``.
#   ``T_r = (\pi I/\sigma A\cos\theta)^{1/4}`` holds exactly.
# - **The line of sight, two methods.** The intensity toward Dante 1 from the parallel
#   rays of [`dante`](@ref) agrees with [`line_of_sight_power`](@ref), which samples
#   points on the elements, within 4×10⁻⁴.
# - **The synthetic Dante.** On the driven hohlraum, the traditional and smooth unfolds of
#   the 18 voltages return the ``T_r`` of the input spectrum within 0.8 and 0.02 eV. The
#   view-angle sweep shows the Dante ``T_r`` set by the projected areas of capsule, wall
#   and far LEH; no shot data enter it.
