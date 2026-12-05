# # Radiation temperature and a synthetic Dante
#
# The radiation temperature inside a hohlraum is measured from outside the target. Dante
# is an array of filtered x-ray diodes (XRDs) that views the hot wall through a laser
# entrance hole (LEH) at a fixed angle. Each channel combines filters, sometimes a
# grazing-incidence mirror, and a diode cathode, so it responds to a single band of photon
# energies. NIF has two Dantes, and OMEGA has one. NIF Dante 1 and the OMEGA Dante both
# view the hohlraum at about 37° from its axis, at 36.75° and 37.37°, respectively (NIF
# User Guide 2024-09, Table 5-1; May et al. 2012, OSTI 1226204).
#
# An unfold converts the channel voltages into a spectrum, and integrating that spectrum
# gives a power per steradian. Referring this power to the projected hole area yields a
# brightness temperature, the Dante ``T_r``. This temperature is the brightness of the
# cavity region visible through the hole, which differs from the temperature of the
# radiation that drives the capsule.
#
# This tutorial builds the 18 NIF Dante 1 channels from their hardware and checks one
# channel against its published calibration. It then tests the unfold against exact
# Planckians, computes a synthetic Dante signal from the radiation field in a driven
# hohlraum, and unfolds that signal. Finally, it shows how the view angle sets the areas
# of wall, capsule, and open hole in view, and how these areas move the Dante ``T_r`` away
# from the temperature that drives the capsule.

using Briareus
using CairoMakie
using LinearAlgebra
using Printf
CairoMakie.activate!(type = "png", px_per_unit = 2)
set_theme!(fontsize = 15, linewidth = 2)

# ## The channels
#
# [`dante1_responses`](@ref) returns the NIF Dante 1 channels as configured from October
# 2021 onward (Rubery et al., Rev. Sci. Instrum. 2023, OSTI 1975922, Fig. 4). Each
# [`DanteResponse`](@ref) combines the channel filters, the 8.8% open grid, and an Al, Cr,
# or Ni cathode, and three channels also include a mirror. The filter transmissions come
# from the Henke tables (Henke et al., At. Data Nucl. Data Tables 54, 181, 1993). The
# cathode sensitivities and mirror reflectivities are fitted to the curves in Rubery et
# al. (2023), which the repository stores in digitized form (`data/rubery2023_dante.csv`).
#
# The fields `E` (eV) and `R` (V/GW) tabulate each response. A spectrum ``dI/dE``
# (GW/sr/eV) produces the channel voltage
#
# ```math
# V = \Omega \int \frac{dI}{dE}\, R(E)\, dE,
# ```
#
# where ``\Omega`` is the channel solid angle (Harris et al., Rev. Sci. Instrum. 92,
# 033505, 2021, eq. 1). The `half_maximum_band` function below defines each channel band
# as the energy range where the response exceeds half its peak value. The table lists the
# nominal energy, the peak energy, the band, and the peak ``\Omega R`` for each channel.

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

# Most bands end at a filter absorption edge just above the nominal energy, and their
# peaks lie 7–14% above that energy. Channel 2 peaks 16% above its nominal energy, and
# channels 11, 16, and 18 have broad bands. Several channels repeat the same hardware to
# cross-check the diodes. Channels 7 and 15 are identical, as are channels 10 and 14, and
# channels 1 and 8 differ only by the grid. The figure plots each channel response
# ``\Omega R`` down to 10⁻³ of its peak.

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
# Channel 2 covers 2–4 keV with a Cr/Sc multilayer mirror at 1.9°, a 47 µm polyimide
# filter, and an Al cathode. Rubery et al. (2023, §II.D) give its calibration as
# 0.97 TW/sr in the 2–4 keV band per volt at the diode. The code below computes the model
# calibration for power spread evenly over 2–4 keV.

c2 = channels[2]
in_band = [i for i in 1:length(c2.E)-1 if 2000 <= c2.E[i] && c2.E[i+1] <= 4000]
volts_per_TWsr = c2.solid_angle * sum((c2.R[i] + c2.R[i+1]) / 2 * (c2.E[i+1] - c2.E[i]) for i in in_band) *
                 1e3 / (c2.E[in_band[end]+1] - c2.E[in_band[1]])
@printf("channel 2: %.3f TW/sr per volt (published 0.97 ± 8.7%%)\n", 1 / volts_per_TWsr)

# The model agrees with the published calibration within 0.2%. The comparison is an
# independent check, because the model does not use the calibration. The Al cathode
# sensitivity is fitted to the diode curve in Fig. 8b, and the mirror reflectivity comes
# from the curve in Fig. 8a (Rubery et al. 2023).
#
# ## Unfolding a Planckian
#
# [`dante_unfold`](@ref) converts voltages back into a spectrum in the same way as the
# standard Dante analysis. It starts from a Planckian matched to the channels below
# 1.5 keV and then adjusts the spectrum until it reproduces every voltage. With
# `method = :traditional`, the spectrum is a sum of Gaussians, one per channel, and the
# start spectrum includes an M-band Gaussian (Harris et al. 2021, §II). With
# `method = :smooth`, the spectrum is the start Planckian multiplied by a smooth positive
# factor. Both methods compute ``T_r = (\pi I / \sigma A \cos\theta)^{1/4}``, where ``I``
# is the power per steradian between 50 eV and 20 keV and ``A\cos\theta`` is the
# projected hole area.
#
# A blackbody viewed through a hole provides an exact test. The `planck_volts` function
# below computes the voltages for a Planckian at temperature ``T``, seen through a 3.1 mm
# hole at 37°, by trapezoidal quadrature of the voltage formula on each response grid.
# Because the unfold integrates from 50 eV to 20 keV, the exact answer is ``T F^{1/4}``,
# where ``F`` is the Planckian fraction in that range ([`planck_fraction`](@ref)). The
# table compares this exact value with the smooth unfold and with three traditional
# unfolds, which use the default M-band start, no M-band start, and a start scaled by the
# hole area. The misfit column gives the largest relative voltage error of the default
# traditional unfold.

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

# The smooth unfold returns the exact temperature at every ``T``, because its start
# Planckian already matches a Planckian input. The traditional unfold is exact without
# the M-band start, and with the default start it agrees within 0.07 eV from 250 eV up.
# That start, an M-band Gaussian of 1 GW/sr/eV at 2.5 keV (Harris et al. 2021), is sized
# for the signal from a large NIF hohlraum at peak power. Below about 200 eV, the start
# exceeds the entire M-band channel signal, and the unfold fails with a misfit near 100 at
# 100 eV.
#
# The signal scales with the hole area, so a smaller hole moves the failure to higher
# temperatures. A 1.2 mm hole is closer in size to OMEGA hohlraum LEHs. Through this hole,
# the default start misses by 0.45 eV at 250 eV. Scaling the start by the hole area with
# the `mband` keyword, as in the last column, restores the 3.1 mm results.

unfold_table(π * 0.6^2)           # a 1.2 mm hole

# ## A driven hohlraum
#
# The hohlraum is a gold cylinder 10.1 mm long and 5.75 mm in diameter, with 3.1 mm LEHs
# and a 0.9 mm radius capsule, meshed at 0.3 mm. The 48 NIF quads deliver 8 TW each and
# are aimed with the cone pointing that the other tutorials use. This pointing is an
# illustrative example, not a facility or shot pointing. The gray solve returns the
# radiosity and incident flux on every element, and `wall_temperature` converts mean
# incident fluxes into two cavity temperatures. The capsule temperature corresponds to the
# mean incident flux on the capsule and drives the implosion, and the wall temperature
# corresponds to the mean incident flux on the wall and caps.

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
# [`dante1`](@ref) returns NIF Dante 1 at its port. This view covers the whole target over
# a 60 mm field and refers its ``T_r`` to the initial area of the lower LEH. Applied to
# the gray solution, [`dante`](@ref) returns the power per steradian toward the detector
# and the corresponding ``T_r``. The channel voltages, however, require a spectrum.
#
# [`spectral_solve`](@ref) splits the gray solution into 42 photon-energy groups
# ([`spectral_edges`](@ref)), with converted laser x-rays and wall re-emission distributed
# as Planckians at the local temperatures. With [`nif_mband`](@ref), gold elements also
# emit laser-produced M-band x-rays above 1.8 keV, and [`mband_albedo`](@ref) sets group
# albedos calibrated to the recirculating M-band of Dewald et al. (Phys. Plasmas 27,
# 2020). This engineering model converts a fixed fraction of the laser power absorbed
# from each cone into a flat 1.8–2.85 keV band. Each fraction is the conversion efficiency
# of Dewald et al. (Phys. Plasmas 15, 072706, 2008) at the cone's mean wall irradiance in
# Dewald et al. (2020). The same split without the M-band provides the Planckian
# comparison.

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

# The loop below lists the 18 channel voltages for the spectrum with the M-band.

for (k, c) in enumerate(d1.channels)
    @printf("%3d %6.0f eV %10.3g V%s", c.number, c.energy, signals[1].d.channels[k], k % 3 == 0 ? "\n" : "    ")
end

# Both unfolds recover the input ``T_r`` within 0.8 eV. The smooth unfold agrees within
# 0.02 eV, whereas the traditional unfold returns a value 0.5–0.7 eV low because its
# Gaussians spread the high-energy channel power into the thermal band. These errors lie
# well inside the 1.5% (1σ) ``T_r`` uncertainty quoted for Dante (Rubery et al. 2023,
# §II.C).
# The color temperature from the channels below 1.5 keV sets the unfold start and lies
# 15–21 eV below ``T_r`` here. Its values, 266.8 and 272.9 eV, fall between the wall and
# capsule temperatures, so it measures neither surface temperature. The figure
# compares the synthetic spectrum in the Dante 1 view with a Planckian at the same ``T_r``
# and with both unfolds.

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

# Above 1.8 keV, the M-band adds to the thermal tail, so this range carries 15% of the
# power, compared with 9% for the Planckian split. The channels above 2 keV (2, 11, 12,
# 13, and 18) record this M-band signal, and both unfolds track the M-band shoulder up to
# 2.85 keV. Above about 3.5 keV, only the broad channels respond. In that range the
# traditional unfold goes negative, which leaves a gap in its curve, and then rises again
# in a Gaussian bump. The smooth unfold instead falls with the thermal tail of its start
# Planckian.
#
# ## Energy and line-of-sight checks
#
# The group intensities toward Dante sum to the gray intensity. Two independent methods
# compute that intensity. [`dante`](@ref) casts 400 × 400 parallel rays across the field,
# whereas [`line_of_sight_power`](@ref) samples points on every element and tests each
# point for a clear path toward the detector. An unfolded intensity covers only 50 eV to
# 20 keV, so the comparison restricts the input spectrum to the groups in that range. The
# last line recomputes ``T_r`` from the intensity with the formula above.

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
# Dante views the cavity only through the hole, and the surfaces behind the hole change
# with the view angle. [`DanteView`](@ref) places a detector at any angle, and a view
# through the lower LEH at angle ``\alpha`` from the axis has polar angle
# ``180° - \alpha``. [`visible_area`](@ref) returns the projected area of each part in
# view. The rest of the projected hole is the far LEH, through which the line of sight
# leaves the cavity. Every view in the sweep uses the Dante 1 azimuth, 274°.
#
# The upper panel compares the Dante ``T_r`` with the capsule and wall temperatures. The
# lower panel shows how the capsule, wall, far cap, and far LEH divide the projected hole.
# Thin gray lines in both panels mark the 36.75° and 37.37° views of the two Dantes.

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

# Near the axis, the view passes through both holes, and the capsule and the open far LEH
# fill most of it. The far hole is dark, but the reference area still includes it, so the
# Dante ``T_r`` falls far below both cavity temperatures. From about 27° onward, Dante sees
# only the wall, and between 22° and 57° the Dante ``T_r`` lies above the capsule
# temperature. The outer-cone laser spots, which are hotter than the mean wall, lie on the
# visible wall near the lower LEH. At the 37° view of both Dantes, the measured ``T_r``
# exceeds the temperature that drives the capsule.

@printf("Dante 1 Tr %.1f eV, capsule %.1f eV, wall and caps %.1f eV\n", gray.Tr, T_capsule, T_wall)

# The azimuth also matters, because the laser spots are discrete. The code below sweeps
# the full circle of azimuths in 7.5° steps at 36.75° from the axis.

around = [dante(DanteView(143.25, φ; through = :leh_bottom), sol).Tr for φ in 0:7.5:352.5]
@printf("Tr over azimuth: %.1f to %.1f eV\n", extrema(around)...)

# The difference between the Dante ``T_r`` and the capsule drive depends on the geometry
# and the pointing, so compute it for each design. When the LEH closes, as in a
# [`drive_history`](@ref) run with a closure model, the reference area contributes a
# second term. Dante refers ``T_r`` to the initial hole area, whereas the `Tr_open` field
# from [`dante`](@ref) refers it to the open area at each time.
#
# On OMEGA, the same functions apply once the hohlraum axis is placed relative to the Dante
# port. The built-in definition `omega_dante` holds the OMEGA channel set (Rubery et al.
# 2023, Fig. 13) and the port, but not the channel solid angles, which are not public. A
# group with access to the solid angles can supply them in a definition that extends
# `omega_dante` ([`diagnostic`](@ref)).
#
# ## What this checks
#
# - **Channel 2 calibration.** The model gives 0.968 TW/sr per volt for power spread over
#   2–4 keV, compared with the published 0.97 ± 8.7% (Rubery et al. 2023, §II.D). The
#   calibration was not a fit target.
# - **Unfolds of exact Planckians.** For Planckians at 100–350 eV seen through a 3.1 mm
#   hole at 37°, the smooth unfold returns ``T F^{1/4}`` to 10⁻³ eV, where ``F`` is the
#   Planck fraction in 50 eV – 20 keV. The traditional unfold reaches the same accuracy
#   without the M-band start and agrees within 0.07 eV from 250 eV up with the default
#   start. Through a 1.2 mm hole, the default start misses by up to 0.45 eV from 250 eV
#   up, and a start scaled by the hole area restores the 3.1 mm results.
# - **Energy accounting.** The group spectra sum to the gray intensity within 2×10⁻¹⁴.
#   Between 50 eV and 20 keV, the smooth unfold matches the input-spectrum intensity
#   to about 4×10⁻⁴, and the traditional unfold matches it within 1%, consistent with their
#   ``T_r`` errors. The relation ``T_r = (\pi I/\sigma A\cos\theta)^{1/4}`` holds exactly.
# - **Line-of-sight intensity.** The intensity toward Dante 1 from the parallel rays in
#   [`dante`](@ref) agrees within 4×10⁻⁴ with [`line_of_sight_power`](@ref), which
#   samples points on the elements.
# - **Synthetic Dante signal.** On the driven hohlraum, the traditional and smooth unfolds
#   of the 18 voltages return the input-spectrum ``T_r`` within 0.8 eV and 0.02 eV,
#   respectively. The view-angle sweep shows how the projected areas of capsule, wall, and
#   far LEH set the Dante ``T_r``. No shot data enter this comparison.
