# Research notes: Hohlraum geometry in time: wall motion, bubbles, LEH closure and windows

This file is one part of the research notes. The index, the confidence levels and the
table of current defaults are in [research-notes.md](../research-notes.md).

## HYBRID-E (N210808) hohlraum and LEH size (2026-10-20)

Source: Kritcher et al., Phys. Rev. E 106, 025201 (2022), Table I, Secs. II A and II C
(full text, MIT PSFC copy). **H**
- Hohlraum: Au-lined depleted uranium, 6.4 mm diameter, 11.24 mm long, 0.3 mg/cm³ He.
- LEH diameter: 3.64 mm on N210207 and N210307, 3.1 mm on N210808. Callahan's HEDS
  slides (2022) quote 3.65 → 3.1 mm, 27% less area. **H**
- Capsule: HDC, 1.05 mm inner radius, ablator 76–80 µm (density 3.5 MCD / 3.32 NCD);
  the tutorial's 1.13 mm outer radius is *derived*.
- Peak laser power / energy: N210307 487 TW / 1.909 MJ; N210808 441 TW / 1.917 MJ.
  The smaller LEH "was used to operate at lower peak power ... while still achieving
  similar radiation temperature" (qualitative). Δλ 1.55 → 1.8 Å (1ω); the 50° beams
  moved toward the midplane to clear the smaller LEH; peak cone fraction 33%.

`docs/literate/leh_power_balance.jl` and `test/leh_power_balance.jl` (*derived*):
- Inputs that are engineering estimates, not shot data: wall albedo 0.925
  (`WallLossAlbedo` at 300 eV, 6 ns; the Au-lined DU wall is not modeled), capsule
  albedo 0.3, the x-ray source as uniform bands at 0.6 ≤ |z| ≤ 1.8 mm (inner, 33%)
  and 3.4 ≤ |z| ≤ 4.6 mm (outer). Moving the outer bands ±0.5 mm moves the fractions
  by < 0.005.
- Holes are open and static; LEH closure and the gold bubble shrink the effective hole
  during the pulse, so the computed LEH loss is the open-hole bound.
- At 3.1 mm: 34.4% of the x-ray source escapes through the LEHs, 23.7% is absorbed by
  the capsule; per 0.1 mm of diameter over 3.0–3.6 mm, +1.6% escape, −0.5% capsule.
- Briareus (`closed = true`, h = 0.4) against a Monte Carlo photon walk in the exact
  geometry: within 1e-4 (10⁸ histories, σ 3.5e-5). The uniform-flux power balance
  gives the LEH loss 6.5–7% low and the capsule's share ~1% high.
- Required-power ratio 3.1 vs 3.64 mm at fixed capsule drive: 0.890 (α_w 0.925),
  0.905 (α_w 0.90), against 441/487 = 0.906. This is consistent in size only, since the
  shots also changed Δλ, pointing and pulse length. **L**

## Literature review against Kritcher et al. 2024 (2026-10-22)

Kritcher et al., Phys. Plasmas 31, 070502 (2024), doi:10.1063/5.0210904 (the N221204
design review; CC-BY, full text **H**) was read for the modeling gaps it exposes in a
view-factor code, and six focused reviews were run against it. The full reports, with
every number's source and confidence, are in `reference/litreview/`:
`kritcher2024_notes.md` (the paper), `hohlraum_dynamics.md`, `cbet_calibration.md`,
`energetics.md`, `asymmetry_transfer.md`, `n221204_benchmark.md`, `hydro_coupling.md`.
What follows is the digest that sets roadmap items 9–13 and 16–17.

### The modeling chain of the paper **H**
- Symmetry is held to ~1% time-varying flux asymmetry; the wall "ingresses into the path
  of laser beams"; late-time symmetry comes from a semi-empirical model (Callahan 2018)
  calibrated on years of data, not first-principles LPI.
- The P2 swing (time-varying P2) is the largest unknown, calibrated by in-flight
  radiography at ~200 µm; for N221204 that calibration was missing, and the N230729
  post-shot was matched by reducing the swing by hand.
- HYDRA settings: inline CBET with δn/n clamp 0.002 until the rise, 0.0075 after (PRE 109
  rounds to 0.008 in the PoP); electron flux limiter 0.15 (conduction, not radiation);
  laser multipliers fit to in-flight symmetry, velocity and keyhole shock velocities;
  the laser is degraded 9–13% to match data (PRE 109, 025204).
- Mode-1 sources named: laser delivery imbalance, capsule and ice thickness, non-axisymmetric
  diagnostic windows, "manufacturing gaps on the waist" (Hurricane PRL 132, 065103).
- An applied drive mode 1 of ~0.7% reproduces >100 km/s burn-on (≈75 km/s burn-off).

### Hohlraum dynamics (`hohlraum_dynamics.md`)
Two surfaces move at different speeds, and a view-factor model should treat them apart:
- **Au/He bubble tip** (absorbs the inner beams): ballistic at 300–460 µm/ns. 182 ± 11
  µm/ns on a 3× picket CH shot (Ralph PoP 25, 082701, 2018, **H**); 350/400 µm/ns at
  0.3/0.15 mg/cc (Izumi RSI 89, 10K111, 2018, **H**); 321–461 km/s measured against
  LASNEX f = 0.03/0.15 (Meezan PoP 27, 2020, **H**); x_bub ∝ E_picket^0.2 ρ₀^−0.2
  (Izumi PoP 28, 022706, 2021, **H**). Izumi 2021 gives an "opaque iris" clipping
  fraction of the inner cones and an absorbed fraction with bubble transparency 29%
  (0.3 mg/cc) and 54% (0.15) at 5.5 ns; Ralph puts inner-beam absorption in the bubble
  at 51–62% and finds a view factor at the measured peak wall position needs cone
  fraction 18.5% for zero flux P2.
- **X-ray-emitting wall**: 50–100 µm/ns; 400–600 µm inward by peak, and VisRad models of
  LEH images needed the wall radius reduced by 300–700 µm (Chen PoP 27, 022702, 2020, **H**).
- **LEH**: closes in the low-power foot, reopens at the rise, varies ≤ 4% through peak,
  about 0.84 r₀ at peak (Schneider PoP 22, 122705, 2015, **H**); closure runs ~100 µm in
  diameter faster than simulated (Swadling "Build-A-Hohlraum", PoP 32, 052707, 2025, **H**).
- **Callahan's metric** (PoP 25, 056305, 2018, **H**): P2 = 0 at cone fraction 33% when
  √(E_pic,out/(A_out ρ_fill))·(τ/R)(r_cap/R) ≈ 1.2 (kJ, mm², mg/cc, ns, mm); 39 shots,
  σ = 8 µm; 2.7 µm hot-spot P2 per 1% cone fraction. Izumi restates it as
  P2 − 270(CF − 0.333) = 85(1.2 − FoM) µm.
- **Prior art**: Young et al., PoP 27, 082702 (2020, **H**) is LLNL's "dynamic view factor":
  VisRad at 100 times with as-delivered powers, the cylinder shrinking to the mean of the
  absorption and emission surfaces from HYDRA, LEH closure from SXI; a static model with
  all radii at 85%, albedo 0.8/0.3 and conversion 0.9 agrees to 0.14% in mode 1 at peak
  and < 5% in hot-spot velocity. The research-notes entry crediting IRAD3D with spot
  motion is not supported by its abstracts (**L**).
- A simulated flux P2/P0(t) for N210808/N220919/N221204 exists only as PRE 109, 025204
  Fig. 10 (**L**, by eye): ≈ 0 in the foot, −0.17 at 5.5 ns, 0 at 6.5 ns, +0.12–0.15 at
  8 ns. No tabulated swing is public.

### CBET calibration (`cbet_calibration.md`)
- **Clamps are per-phase effective gains, not limits** (**L**): linear δn/n at NIF
  conditions is 1e-4 to 1e-3, below every ignition-era clamp. Values: Kritcher PRE 98,
  053206 (2018, 0.6 mg/cc CH, **H**): 0.01 in the foot; 5e-4 to 2e-3 in rise/peak gives
  1.36–1.6× inner power, 2–3e-3 gives 1.67–1.9× (all HYDRA). Pickworth PoP 27, 102702
  (2020, **H**): 0.01 throughout plus peak cone-fraction multipliers 0.86 (0 Å) and 0.80
  (1 Å). N221204: 0.002 foot, 0.0075 from the rise (PRE 109, 025204, **H**). Strozzi PRL
  118, 025002 (2017) caps δn with a hard minimum; Briareus's smooth clamp is √2 lower at
  the clamp.
- **N221204 transfer** (PRE 109 Figs. 9–10, by eye, **L**): cone fraction input → post-CBET
  0.13–0.15 → 0.18 (foot), 0.34 → 0.64 (5.5 ns), 0.34 → 0.52 (8 ns); per cone at early
  peak 23° ×2.0, 30° ×1.9, 44° ×0.45, 50° ×0.76; late peak 44° ×0.62, 50° ×0.84. Symmetry
  by power alone would need the outers cut to 150–200 TW (**H**).
- **Hot-spot P2 per Å** (**H**): 40–50 µm (HYBRID-E, 0.3 mg/cc), 24 ± 3 µm (CH, 0.6 mg/cc,
  Pickworth), 14 µm (CH, 0.45 mg/cc, Izumi, at 30–40% lower peak power: transfer scales
  with intensity). Converted at 2.7 µm per % cone fraction: dCF_eff/dΔλ ≈ 0.15–0.18 per Å
  for HYBRID-E, 0.085 (0.6 mg/cc CH), 0.05 (0.45 mg/cc) (**L**).
- **Where it happens**: outside the LEH the supersonic outflow drives transfer from inner to
  outer (into the 50° cone), and inside it the transfer runs from outer to inner, so Δλ = 0
  is not zero transfer; I-Raum needed 0.5 Å to null the flow-driven part (Pickworth HYDRA;
  Ralph Nat. Commun. 2024, **H**). The 44° cone gives up more than the 50°.
- **Plasma state**: no measured low-fill LEH ne, Te, Ti or flow history is public; Michel
  PoP 20, 056308 (2013, high fill, **H**) gives ne 0.03 nc, Te 2.8 keV, Ti 0.8 keV at the
  start of the main pulse with ion heating at 6–7 keV/ns, after which the gain is linear in
  Δλ; Barrios PoP 23, 056307 (2016) measured peak Te 4.2 keV, 0.5 keV above HYDRA.
- **Backscatter** (PRE 106, 025201, **H**): N210808 total 13.4 kJ of 1.92 MJ (0.7%); 50°
  SBS 4.8 ± 2.4 kJ (9.5 ± 3.4 on N210207); the only damage number found is ~1 J/cm² SBS
  fluence (Pickworth); the criterion that limited N220919 is not public.

### Energetics (`energetics.md`)
- **N221204 energy split** (HYDRA calibrated to data; PRE 109, 025204 App. 3, **H**):
  wall 54.1% (Au lining 4.4, DU 49.7), LEH 25.2%, He 4.5%, capsule 16.2% of incident
  laser energy; 246 kJ "coupled to the implosion". The 245–258 kJ "capsule absorbed
  energy" quoted elsewhere (PoP 31 Table III; Hurricane PRL 132 Table I, Y/G_cap) is the
  energy left in the unablated shell, not total x-ray absorption. A 0-D estimate with
  capsule albedo 0.2–0.3 on the outer area and Dante's T(t) gives 316–361 kJ, bracketing
  the 16.2% (≈ 290–330 kJ): calibrate a capsule model to the 16.2%, not to 246 kJ (**L**).
- **Wall material**: U-rich and cocktail walls lose 0.83–0.88 × gold at 270–310 eV, ratio
  ∝ T^−0.22 t^−0.05 (Rosen 2005; Schein PRL 98, 175003, 2007, **H**); DU is worth 6.5% of
  laser power at peak (Döppner PRL 115, 055001, 2015, **H**, 0.7 µm Au liner). Implied
  multiplier on gold's 1 − α at HYBRID-E peak ≈ 0.80–0.85 (**L**).
- **Conversion efficiency**: 0.7 t^0.12–0.2 (Lindl 2004; Rosen 2005), 0.85 t^0.2 (Schein),
  plateau 95% at 10¹⁴ and 80% at 10¹⁵ W/cm² (Dewald 2008, **M**), 85–90% in NIF vacuum
  hohlraums (Olson 2012, **M**). The Briareus default 0.75 is a Nova 1 ns number.
- **The only published VisRad energetics calibration**: η = 0.95, wall albedo 0.77 match
  Dante 1/2 peak intensity on a 5.75 mm Au hohlraum at 400 TW (Swadling 2025, **H**); its
  0-D model uses capsule albedo ≈ 0.2 and gives α_wall ≈ 0.84 at 288 eV, with
  (1/P_cap) dP_cap/dα_w ≈ 4.5.
- **Trad**: drive Trad 307 eV (N210808 average) and 313 eV (N220919, N221204)
  (Abu-Shawareb PRL 132, 065102 Table I, **H**); Dante 1 313 ± 2 eV at θ 143°, φ 274°
  (37° through the LEH), Dante 2 308 ± 3 eV (Rubery PRL 132, 065104, **H**); the simulated
  internal Trad is ~13 eV below Dante 1 at peak and 15–20 eV below in the trough (PRE 109
  Fig. 1c, **L**). LEH pair at fixed Trad: 3.64 mm at 465 TW → 295 eV, 3.1 mm at 390 TW →
  300 eV (Zylstra PRE 106, 025202 Fig. 2, **H-img**).

### Flux asymmetry → implosion observables (`asymmetry_transfer.md`)
- **Mode 1 and the hot-spot velocity**: ~100 km/s per 1% of a₁/a₀ (burn-off), linear to about
  0.75% then saturating (Young 2020: 0.44% → 37.6 km/s 3D HYDRA vs 44.7 km/s model;
  Kritcher 2024: 0.7% → 75 km/s burn-off, **H**; ratio **L**). Young's recipe is a
  Green's function G(t) in km/s per % per ns from 59 capsule-only impulse runs: negative in
  the foot, dominated by rise and peak. Source sensitivities (N170827): 5.4 km/s per 10%
  wall–window albedo mismatch; 0.1 / 1.1–1.3 km/s per µm horizontal / vertical offset;
  1.6 km/s per degree of tilt; a dropped inner quad ≈ 2× an outer one.
- **Capsule thickness** mode 1: 110 (sim) to 140 ± 30 (data) km/s per %, opposite in
  sign to a flux mode 1 (+1% thickness at a pole ≈ −1% flux there) (Casey PRL 126,
  025002, 2021, **H**).
- **Piston model** (Hurricane PoP 27, 062704, 2020; PoP 29, 012703, 2022, **H**):
  f = v_HS/v_imp = √(RKE/(c·KE)), c ≈ 0.66; no-α yield ∝ (1 − f²)^3.3; α factor
  exp(−(a − 1)χ^1.2 f²) (Casey PRE 108, L053203, 2023 has an extra 1.2 in the exponent);
  at v_imp 380 km/s, 30/40/50/60 km/s cost 5/10/15/20% of yield. For general asymmetry
  RKE/(c·KE) = 1 − ρR_WHM/ρR_ave.
- **Burn-on amplification**: Nora PoP 30, 092705 (2023, **H**) fits
  0.324 ln(Y_amp + 2.239) + 0.653; Kritcher 2024 Table II implies 1.27–1.39 (**L**).
- **P2/P4**: Masse PoP 26 (2019, **H**) Green's functions: hot-spot P2 response flips sign
  for drive before ~4.5 ns (an early waist-hot drive makes it oblate), ρR response keeps one
  sign; sensitivity peaks at the rise. Milovich PoP 23, 032701 (2016, **H**): picket P2 <
  7.5%; +6% P2 per 200 µm outward outer pointing; 2% P2 per 10% albedo change. Scott PRL
  110, 075001 (2013, **H**): 10% flux P4 → ~20 µm a₄, up to 15× yield loss, sign set by
  timing. Ralph Nat. Commun. 15, 2975 (2024, **H**): yield vs hot-spot P2/P0 is Gaussian, W
  = 0.306, optimum +11.8% (HYBRID-E).

### N221204 benchmark (`n221204_benchmark.md`)
- Input deck (**H** unless marked): hohlraum 11.24 mm × 3.2 mm radius, LEH radius 1.55 mm,
  0.3 mg/cc He; capsule outer radius 1.135 mm (N210808: 1.1285), inner 1.050 mm, ablator
  85.4 µm (7.7 / 15.1 doped / 62.6; Pak PRE 109, 025203 Table I); W 0.54–0.6 at.%; DT ice
  64.5 µm; Δλ 2.75 Å at 1ω (0.917 Å at 3ω); 2.05 MJ, 440 TW; SBS 42 ± 11 kJ (inner, early
  peak), SRS 6 ± 1 kJ, 98% coupled. Per-cone delivered powers are digitizable from Di
  Nicola et al., HEDP (2024), OSTI 2440791, Fig. 1 (outer 296 TW and inner 146 TW at
  peak, cone fraction 1/3; tabulated by eye in the report, **L**). PRE 109 Fig. 9 gives
  the design cone fraction vs time, input and post-CBET (~0.65 at 5.5 ns, **L**).
- Validation targets (**H**): bang time 9.53 ± 0.07 ns (N210808 9.28 ± 0.07); drive Trad
  313 eV; capsule 16.2% / 258 kJ; hot-spot P2 0.3 ± 0.1 µm, velocity 36 ± 6 km/s at
  (151°, 54°); keyhole N230110 shock-1 breakout 3.864 ns (equator) / 3.906 ns (pole);
  2DConA N240304 (2.9 Å) shell velocity 355 ± 5 km/s, shell P2 21.7 ± 1.3 µm, stagnation
  9.876 ns; rise cone fraction 0.21 → 0.24 raises shell P2 9.1 → 27.5 µm, 0.21 → 0.16
  leaves it (Ruof et al., PoP 2026, OSTI 3367476).
- These remain unpublished: absolute pointing, defocus and CPPs per cone; any 23.5°/30° or
  44.5°/50° wavelength split; window sizes and azimuths; corner/lip geometry; Au liner
  thickness; tabulated powers (data "available on request"). The benchmark uses
  an illustrative pointing, `hybride_mock_pointing()` ("Mock HYBRID-E pointing").

### Briareus → CompactLES (`hydro_coupling.md`)
- LLNL's capsule-only step applies "a prescribed inward x-ray flux" on a spherical
  boundary, tuned to shock timing, in-flight velocity and shape, the M-band fraction and
  the DT bang time (Clark PoP 26, 050601, 2019, **H**), with asymmetries as
  F = Σ a_l(t) P_l at 100 µm from the ablation front (Masse 2019, **H**). Briareus's
  T_r(t) + a_l(t) export already has that shape; bang time, an input there, becomes the
  first prediction here.
- Stage-0 closures: P_abl ≈ 3 T_heV^3.5 Mbar, ṁ ≈ 3×10⁵ T³ g cm⁻² s⁻¹ (Lindl 2004 eqs.
  6-2/6-3, **H**, exponents partly reconstructed); carbon P_abl ∝ T^3.3 t^−0.09 to 360 eV
  (Trickey HEDP 44, 100995, 2022, **H**, no prefactor); NIC point design P_abl 140 Mbar,
  HYBRID-E hydro efficiency ~14%, imploding KE 19–33 kJ (Lindl PoP 33, 050503, 2026, **H**).
- The one fully specified public imposed-drive capsule test: Shestakov et al.,
  UCRL-JC-131429 (1998), Be/D capsule, gray diffusion, Marshak BC E − (2/c)F·n = aT_r⁴ at
  160 eV (**H**). M-band is ~15% of the spectrum above 1.8 keV at peak and pole-hot with
  a distinct P2 (+0.53 at the wall) (Dewald PoP 27, 2020, **H**).
- CompactLES (2026-10-22) has no radiation, laser, plasma EOS or ablation model; its
  SESAME/IONMIX readers exist but no solver uses them.

## Moving wall on keyframes (2026-10-23) *derived*

`WallMotion` / `moving_hohlraum` / `Keyframes` (ROADMAP "The P2 swing", first piece). The radiating
wall cylinder shrinks at `speed` from `start`; caps keep their planes, LEHs their radius,
the capsule stays; mesh counts are frozen at R₀ so every time has the same elements.
Between keyframes the exchange matrix Aᵢ Fᵢⱼ is interpolated linearly in time and divided
by the areas at that time (reciprocity kept; rebalanced for closed targets); deposition
operators are built at each time.

**Default speed 0.10 mm/ns** (superseded 2026-10-24 by a saturating wall fitted to Young 2020: "Hohlraum dynamics calibrated to published data" below; engineering default, **M**): Chen 2020 (500 µm in by 5.5 ns
at 0.3 mg/cc, 400 at 0.45: ~0.07–0.09 mm/ns); PRE 109, 025204 Fig. 1a (HYBRID-E,
measured off the figure ±0.15 mm: wall-material edge at the waist 2.80–2.85 mm at 6 ns from
3.2 mm, ~0.1 mm/ns; under the outer spots 2.2–2.5 mm).

**Cost** (NIF hohlraum 10.1 × 5.75 mm, WallLossAlbedo, 48 quads, 50-step history, 16
threads): coarse (0.6/0.3, 1,152 elements) view factors 0.3 s, deposition operator 0.6 s,
history 4.3 s; standard (0.28/0.16, 4,796) 2.1 / 0.7 / 63 s; fine (0.17/0.09, 12,512)
12.4 / 1.2 / 945 s. The history dominates (fresh LUs in the albedo iteration, ~19 s a step
at fine), so keyframes on the solve mesh are cheap: six fine keyframes plus per-step
deposition operators add ~14% to a fine history; a rebuild at every step ~70%.

**Accuracy** (standard mesh, 0.1 mm/ns from 0.3 ns, 39 steps 0.25–9.75 ns; max error
against a rebuild at every step):

| keyframes (spacing) | interpolated deposition: P2/P0, P4/P0 (pp) | per-time deposition: P2/P0, P4/P0 (pp), Tr (eV) |
|---|---|---|
| 3 (4.9 ns) | 1.56, 0.40 | 0.086, 0.110, 0.15 |
| 6 (1.9 ns) | 0.24, 0.060 | 0.035, 0.022, 0.03 |
| 11 (0.97 ns) | 0.068, 0.020 | 0.012, 0.007, 0.01 |
| 21 (0.49 ns) | 0.022, 0.008 | 0.009, 0.003, 0.005 |

Interpolating depositions blurs the outer footprints, which slide toward the LEH by
ΔR/tanθ; per-time operators (adopted) remove most of the error. A still wall reproduces
the fixed-target history to 1e-12.

**Effect** (tutorial pointing of `docs/literate/retune.jl`, not tuned): the moving wall
makes capsule P2/P0 more positive through the pulse, −0.091 → +0.044 at 9 ns against the
static wall's −0.091 (shift +0.13; 0.005 at 1 ns, 0.04 at 5 ns, 0.08 at 7 ns), and Tr
+1 to +7 eV (smaller cavity). For scale, PRE 109 Fig. 10's HYDRA swing (wall, bubble and
CBET together) is −0.17 at 5.5 ns to +0.08–0.10 at 8 ns.

## Closing entrance holes (2026-10-23)

- **Model** (`hohlraum(; leh_closure, leh_open_radius)`, `aperture(...; closure)`): each
  entrance hole is split into the hole that stays open (radius `leh_open_radius`) and a
  lip, the annulus out to `leh_radius`. The lip is an aperture with a `GapClosure`
  albedo: transparent to laser light, lines of sight and view-factor rays at all times,
  it lets all of its incident x-ray flux escape until `closure`, then across `width`
  re-emits α = s·α_after (s the smooth step) and lets 1 − s escape. `energy_balance`
  books τP as escaped and (1 − α − τ)P as absorbed; `drive_history` resolves the
  closure with `transition` steps and counts the lip with the entrance holes (not in
  `window_loss`). `ApertureKeepOut` keeps the full `leh_radius` rim (beams must still
  clear the hardware). It does not convert laser light. *Engineering model.* The plasma that
  closes the hole is not computed; closure time and radius are inputs. The Monte Carlo
  reference (`montecarlo_incident`) re-emits from a lip with its albedo at the time
  given (`albedo = albedos(t, time)`); test/montecarlo.jl checks it against `solve`.
- **Default `leh_open_radius` = 0.84 r₀.** Schneider et al., PoP 22, 122705 (2015): the
  LEH closes in the low-power part of the pulse and reopens at the rise. Its radius at
  peak is ~0.84 r₀ and varies ≤ 4% through peak. The measured open area is
  1.25–1.4× the modeled (HYDRA) area. **H** (via the 2026-10-22 lit review).
  Young et al., PoP 27, 082702 (2020): a static view-factor model with all radii at 85%
  reproduces the dynamic model at peak. **H**. 0.84 lies between them. **M**
- **Timing.** Chen et al., PoP 27, 022702 (2020): at 0.15 mg/cc a ~1550 µm-radius LEH stays
  open until ~4.5 ns, then its x-ray-emitting size drops rapidly over 4.5–5 ns. Where the
  laser passes, the beams keep it open. **M** (secondary transcription). Swadling et al.,
  PoP 32, 052707 (2025): closure runs faster than simulated (~100 µm in diameter). **H**
  Briareus has no default `closure`. The example below closes at 5.0 ns over 0.5 ns (the
  rise from the foot) with the wall's `WallLossAlbedo`. **L**: an engineering default
  to be set per design from SXI data.
- **What it changes** (*derived*, 2026-10-23). Hohlraum and pointing of
  `docs/literate/retune.jl` (10.1 × 5.75 mm, 3.1 mm LEH, `WallLossAlbedo` wall,
  h = 0.45, capsule_h = 0.15, its reference pulses, steps of 0.4 ns,
  `closed = true`). Compare open holes with `leh_closure = GapClosure(closure = 5.0,
  width = 0.5, after = WallLossAlbedo())` at 0.84 r₀, averaged over 7.6–9.4 ns:
  - capsule Tr goes from 310.2 to 320.4 eV (+10.2 eV, +3.3%);
  - P2/P0 goes from −9.19% to −6.67% (+2.5 points; closing the holes adds pole drive);
  - P4/P0 goes from −0.09% to −0.15%.
  Before 4.8 ns the two agree to < 0.01 eV and 0.003 points. A 16% smaller LEH radius
  is therefore worth ~2.5 points of P2, which is comparable to the cone-fraction
  retunes of the tutorials. Set the closure from data before trusting absolute P2.

## Inner-beam bubble absorption (2026-10-23)

`BubbleAbsorption` (`src/bubble.jl`, ROADMAP "The P2 swing", third piece; `test/bubble.jl`). A
laser–plasma model (`apply_lpi`), so it enters `drive_history(...; lpi)`,
`Scenario(...; lpi)` and composes with CBET (`lpi = (cbet, bubble)`). Sources are in
`reference/litreview/hohlraum_dynamics.md` §1 and "What Briareus should implement" §3.

- **Model.** Tip x_bub(t) = v_b·max(0, t − t_L), t_L = outer turn-on + 0.2 ns,
  v_b = v_ref (E/E_ref)^0.2 (ρ₀/0.3)^−0.2. In the plane z_b where the `footprint`
  (default 50° at this date, and both outer cones since 2026-12-18, "Both outer cones as
  the bubble footprint") beams' axes reach the wall (the moved wall when given a `WallMotion`),
  the bubble is the annulus r > R₀ − x_bub. Each inner beam loses f·(1 − T_b), with f its
  power crossing z_b inside the annulus, from the beam itself: best-focus spot (core and
  halo, 12 equal-power radii × 24 angles) carried along 13 f-cone directions, as the
  deposition model does. T_b = exp(−τ_b (ρ₀/0.3)^q (x/1 mm)^0.5 (R₀/(R₀ − x))²).
  *Engineering model.*
- **Departures from the lit-review spec, and why.**
  - A density factor (ρ₀/0.3)^q in T_b. Without it the 0.15 mg/cc bubble, being deeper,
    is *more* opaque, so no τ_b can meet both of Izumi's anchors. Two anchors fix τ_b and
    q: **τ_b = 0.1441, q = 1.862** (*derived*, `_bubble_anchor_fit`: R = 2.88 mm, launch
    0.5 ns, x = 1.75 / 2.01 mm at 5.5 ns). q ≈ 2 is the ρ² of inverse bremsstrahlung,
    which supports the form (**L**).
  - The absorbed power is not deposited on a separate wall band: it is moved to the
    footprint beams of the inner beam's hemisphere, in equal shares, so the existing
    deposition operator puts it where those beams land. Beam power is conserved
    exactly (per hemisphere), the band follows the outer pointing and the moving wall,
    and no new operator or keyframe data is needed. Equal shares (not power-weighted)
    keep it defined when the outer power is zero. The LEH loss of the footprint beams
    (a few 1e-4) applies to the moved power.
  - The bubble edge is a logistic step 0.05 mm wide (`edge`), so f is smooth in time,
    depth and pointing (ForwardDiff through `speed`, `opacity` and the beams).
  - The tip is measured from the initial wall; only the footprint plane follows a
    moving wall.
  - Reviewed 2026-11-25 (*decision*, user and code review): the mixed frame stays. The
    depth x_bub, the factor R/(R − x_bub) and the ridge radius 0.73 R are laboratory
    radii about the axis, anchored on the initial wall radius, because the calibration
    data are: the tip positions of Izumi 2021 Fig. 8a and the ridge of Izumi 2023 were
    measured from the initial wall of hohlraums whose walls moved. Anchoring them on
    `wall_radius(wall, R, t)` would add the wall motion to a tip position that already
    contains it, and a refit in the moved frame would need the wall trajectory of each
    calibration shot, which is not published and would tie the bubble fit to the
    separately fitted `WallMotion`. The footprint plane z_b is the one quantity set by
    where the outer beam axes reach the wall at time t, so it follows the moved wall.
- **Defaults** (superseded 2026-10-24: speed, launch, opacity, q and collision refitted, "Hohlraum dynamics calibrated to published data" below; engineering, **M**): v_ref 0.35 mm/ns at 0.3 mg/cc (Izumi PoP 28,
  022706, 2021, 345 µm/ns; Meezan 2020 measured 321–461 µm/ns); scalings E^0.2, ρ₀^−0.2
  (Izumi 2021, ±0.03 each); delay 0.2 ns (Izumi: intercept 0.5 ± 0.1 ns for a 0.3 ns
  turn-on); p = 0.5 (Izumi Eq. 6); (R/(R − x))² stands for Izumi's ρ_bub ∝ (R/R_bub)^k
  with k = 1 (the paper's k is illegible in the extraction, **L**).
- **Checks** (*derived*):
  - Anchors: T_b = 0.290 (0.3 mg/cc) and 0.540 (0.15) at 5.5 ns, exact by construction.
  - f against a closed form: a Gaussian spot on a collimated vertical beam gives
    exp(−ρ²/a²) to 3e-3 (nr = 400).
  - Ralph et al. 2018 (6.72 mm CH high-foot, 0.6 mg/cc). Geometry **L**: R = 3.36,
    L = 11.3 mm, the retune tutorial's pointing scaled in z by 11.3/10.1. On Ralph's
    measured trajectory (0.182 mm/ns, at the wall at 2.47 ns), inner absorption reaches
    Ralph's 51% and 62% at x = 1.93 and 2.05 mm, i.e. 13.1 and 13.7 ns. That is
    consistent with his anchor if mid-peak falls there (the high-foot pulse timing is
    not in our notes, **L**). The 30° cone first meets the bubble (1% clipped) at
    r = 2.11 mm, against Ralph's 2.4 mm; the scaled pointing is a guess.
  - Swing direction. Retune-tutorial hohlraum (10.1 × 5.75 mm, `WallLossAlbedo`,
    h 0.45 / capsule_h 0.15, 0.25 ns steps), wall 0.1 mm/ns from 0.3 ns (11 keyframes),
    lips `GapClosure(closure = 5.0, width = 0.5, after = WallLossAlbedo())`, bubble
    turn-on 0 (launch 0.2 ns), footprint following the wall. Capsule flux P2/P0:

    | t (ns) | static | wall | wall + lips | wall + lips + bubble | PRE 109 Fig. 10 (N221204) |
    |---|---|---|---|---|---|
    | 2.0 | −0.173 | −0.167 | −0.167 | −0.167 | ≈0 |
    | 4.0 | −0.151 | −0.129 | −0.129 | −0.107 | −0.013 |
    | 5.5 | −0.122 | −0.075 | −0.048 | +0.051 | −0.168 |
    | 6.5 | −0.099 | −0.029 | −0.004 | +0.131 | −0.057 |
    | 8.0 | −0.092 | +0.012 | +0.035 | +0.172 | +0.090 |

    The bubble moves P2/P0 positive, as HYDRA's swing does, by +0.10 at 5.5 ns and
    +0.14 from 6.5 ns. Inner absorption is 54% (23°) and 44% (30°) at 5.5 ns, 88/79%
    at 6.5 ns, and > 99% by 8 ns. Capsule Tr falls 2–8 eV against wall + lips (the moved
    power is deposited near the LEH). The tutorial pointing is not HYBRID-E's and its foot
    is not tuned (−0.17 against ≈0), so only the direction and the late rise compare.
- **Stagnation and ridge stop (added 2026-10-23, same day).** The ballistic tip crossed a
  2.9 mm hohlraum by ~8 ns and clipped every inner beam (> 99% absorbed), so late-peak
  P2 plateaued at full inner absorption. Two options, on by default (*engineering*, **M**):
  - *Stagnation depth.* `bubble_depth` is ballistic up to the knee x_max − w, then x_max −
    w·exp(−(x_bal − x_max + w)/w) (C¹, stops at x_max). Defaults x_max = 0.80 R, w = 0.08 R:
    exactly ballistic to 0.72 R (2.07 mm at R = 2.88), past both anchor depths (1.75 / 2.01
    mm at 5.5 ns), so **the anchors stay exact** (T_b 29% / 54%, tested for exact equality
    with the ballistic tip), and near the ~2.1 mm the ballistic fit to Izumi's 0.3 mg/cc
    trajectories reaches by 6.5 ns; it stops between that and the ~2.4 mm (0.83 R) of 0.15
    mg/cc (end of the measured range, 1.2–2.4 mm). In Izumi 2023, the tip slows on
    back-pressure near the axis and is not ballistic in low-contrast pulses (stall in the
    trough, relaunch ≤ 300 µm/ns at ~6 ns; not modeled, set `speed`/`turn_on` for such
    pulses). *Not* x_max = R − 0.73 R: the ridge radius is measured at the waist, and 0.78
    mm would stop the tip before it reaches the inner beams at z_b (1.3 mm from the wall,
    Izumi 2021) and contradict the measured ballistic trajectories (1.2–2.4 mm over 4.5–6.5
    ns). Izumi 2018's point that attenuation follows the line-integrated density, not the
    displacement, is what the (R/(R − x))² density factor stands for; it is not modeled
    further.
  - *Ridge stop.* After t_c a fraction g(t) (C¹ smoothstep over t_c ± 0.2 ns) of each
    inner beam's power left by the bubble is deposited on an axisymmetric band of the
    wall component centered at the height where the beam's axis crosses r = 0.73 R
    (Izumi 2023: ridge at 2.1 mm in 2.88 mm), Gaussian in z with rms 0.5 mm, area-weighted.
    The heated ridge is taken to radiate at the wall's conversion from the wall just
    outside it (Briareus has no volume emitter; a lower ridge conversion would lower
    the waist drive further). Power is conserved and booked on the beam's `per_beam`.
    t_c = turn_on + 5.5 − 2.0 (r_cap/r_basecamp − 1) − 0.7 (E − 1) ns (*derived*, Izumi
    2018: spots separate at 5.8 ns for a 0.3 ns turn-on, ~0.4 ns earlier for 1.2× r_cap,
    5.45 ns with a 1.5× picket). The 0.5 mm band width and 0.2 ns rise are engineering
    choices (**L**). It is applied by `lpi_deposit` (new, `lpi.jl`), which
    `drive_history` (fixed and keyframed) and `Scenario` evaluations now call instead
    of `deposit`. Since the same day the beam-error sensitivities (`uncertainty.jl`:
    per-beam dual partials take g of an inner beam off the operator and put it on its
    ridge band) and `influence_matrix` see it too (checked against central
    differences of `lpi_deposit` in test/uncertainty.jl).
  - `stagnation` and `collision` are generic (`remake(m; speed, opacity, stagnation,
    collision)`), for the Next 10 fits; `stagnation = Inf`, `collision = Inf` restore
    the ballistic, ridge-free model.
  - Swing rerun (same retune hohlraum, wall + lips, bubble turn-on 0 so t_c = 5.5 ns):

    | t (ns) | wall + lips | + ballistic bubble (before) | + stagnation only | + stagnation + ridge (defaults) | PRE 109 Fig. 10 |
    |---|---|---|---|---|---|
    | 2.0 | −0.167 | −0.167 | −0.167 | −0.167 | ≈0 |
    | 4.0 | −0.129 | −0.107 | −0.107 | −0.107 | −0.013 |
    | 5.5 | −0.048 | +0.051 | +0.051 | +0.057 | −0.168 |
    | 6.5 | −0.004 | +0.131 | +0.126 | +0.128 | −0.057 |
    | 8.0 | +0.035 | +0.172 | +0.152 | +0.150 | +0.090 |
    | 9.0 | +0.065 | +0.190 | +0.169 | +0.163 | |

    Inner absorption now plateaus at ~90% (23°) and ~81% (30°) from ~7.5 ns (tip
    2.29 mm at 8 ns) instead of > 99%; Ralph 2018 measured 51–62% at peak. The late
    rise from 6.5 to 9 ns falls from +0.059 to +0.035 (the wall and lips alone give
    +0.069). The ridge stop moves P2/P0 by < 0.01: its band sits ~1–2 mm from where the
    inner beams would hit the wall, both near the waist, and converts at the wall's
    efficiency. The early offset (+0.10 above Fig. 10 at 5.5 ns, where HYDRA is at its
    minimum) is unchanged: the bubble absorbs 54 / 44% of the inner power by 5.5 ns.
    Defaults were not tuned to Fig. 10, and the pointing is not HYBRID-E's.
- **Open** (addressed 2026-10-24, "Hohlraum dynamics calibrated to published data": Ralph's 51–62% is a peak average; N221204's is 0.575). The plateau absorption (~80–90%) sits above Ralph's 51–62%: with Izumi's
  anchors fixed, any stagnation past the anchor depths leaves T_b ≲ 1% on clipped
  light. Fitting v_ref, τ_b, x_max (and t_c) to shot data (Next 10) is the next step.
  Low-contrast relaunch (Izumi 2023) is not modeled.

## Mock HYBRID-E pointing (2026-10-23) *derived*

`hybride_mock_pointing()` (`src/facilities.jl`, table `HYBRIDE_MOCK_POINTING`) is an
illustrative HYBRID-E-like pointing for the N221204 benchmark (ROADMAP "Absolute energetics on N221204"), not a facility
or shot pointing. The published papers give only relative statements about the HYBRID-E
pointing (`n221204_benchmark.md`), so the rule is an engineering choice of the usual
indirect-drive form.
- Form: one rule per cone in the frame of each quad, mirrored top to bottom, defocus 0:
  aim z, aim radius r along the quad's port azimuth (inner cones across the axis) and,
  for the outer cones, a tangential split ±s with each beam aiming to the far side of
  its quad (the 450 µm outer-quad split of Kritcher et al. 2021 is this kind). No
  top/bottom difference beyond the port pattern, and each cone's quads are rotated copies
  of each other.
- Values: the seven numbers (four z, two inner r, one outer s) on a 0.1 mm grid;
  the beams clip ~1e-5 of the laser power on the LEHs.
- Geometry (`n221204_benchmark.md` §5): 11.24 × 6.4 mm hohlraum, 3.1 mm LEHs, 1.135 mm
  capsule. Corner radius, windows and the Au/DU liner are unpublished: repository
  defaults (square corners, no windows, `gold()` wall, `ablator()` capsule). All 192
  beams (`nif_beams()`, f/20.7, CPP spots), 440 TW, inner power split evenly over the
  23.5°/30° cones and outer over 44.5°/50°, one static solve per cone fraction.
- Use: a stand-in for pointing-level studies of the benchmark (moments, CBET, LEH
  clearance), not a facility pointing. **L** for any claim that it resembles the fielded
  pointing.

## LEH shield (sombrero) (2026-10-24)

`Sombrero()` and `hohlraum(; sombrero = true)`. The defaults are
representative engineering values for a NIF symcap LEH shield, measured from a CAD model
of one (design intent, not metrology). **M**
- **Identification.** Each shield is a thin sheet around one end of the hohlraum, 18.4 mm
  across. The two shields are mirror images to the tessellation's precision.
- **Measurement.** The sheet's facets were cut by meridional half-planes every 5°, and
  height maps of both faces were ray cast on a 0.02 mm grid. The r–z sections and maps
  were checked by eye.
- **Bore and rim.** Inner radius 4.000 mm, outer 9.200 mm (vertex radii 3.9997–4.0002
  and 9.2000–9.2003 over all azimuths). Over one azimuthal sector, where the shield is
  mounted, the sheet runs on past 9.2 mm; that is not modeled.
- **Thickness.** 38.7 µm median (1–99%: 37.7–40.7 µm).
- **Axial position.** The area-mean mid-plane lies 0.623 mm (±0.005 mm, grid and
  dimple sampling) inside the inner face of the entrance-hole washer. It is toward the
  waist, beside the hohlraum wall, and not beyond the hole. That face is the LEH plane
  (`length/2`) of the matching `hohlraum` model.
- **Profile.** Flat on average: no cone or axisymmetric dimple. The sheet carries a
  hexagonal array of shallow dimples, 2.48 mm pitch, their centers sunk toward the
  waist. Dimple floor to the ridges between dimples is 0.21 mm (top face: floor −0.094,
  ridge points +0.119 mm from the mean of that face). The faces stay
  within ±0.12 mm of the mid-plane (0.5–99.5%). Two mounting recesses go ~0.3 mm deeper.
  The rise from a dimple's floor is close to linear in the distance from its center:
  ~4° near the floor, ~12° toward the ridges.
- **Model.** `Sombrero` keeps the mean plane: a flat annulus (`annulus_mesh`, exact
  `DiskSurface`). The dimples are not axisymmetric; they move the true faces by up to
  ±0.12 mm, about the size of a hardware tolerance in `clearance`.
- **Material.** The CAD carries none. The default is `BLACK` (engineering default).
- **Radiation.** It has no effect on the radiation. The shield sits beside the wall, 0.623
  mm inside the LEH plane, so the hohlraum wall hides the hole from it. Its view-factor rows
  and columns with the hohlraum are exactly zero (`test/sombrero.jl`), `closed = true`
  balancing leaves those rows alone, and the hohlraum's solution is unchanged to 1e-12.
  One-sided, facing away from the waist: light from the port side is booked on its elements,
  light from the waist side (e.g. backlighter beams) as `sombrero_*_outside`.
- **Drive-beam clearance** *derived*. The test's cone-averaged NIF pointing (Build-A-
  Hohlraum example, 10.1 mm hohlraum, example cone aims) was run as 192 beams. The
  core 1e-4 envelope clears both shields by ≥ 2.09 mm in the worst case (outer 50°;
  44° 2.50, 30° 2.41, 23° 3.25), and the ray trace deposits no core power on them. With
  the engineering `nif_wings()` the envelope clearance is ≥ 1.24 mm. The wings'
  10⁻³ scatter floor puts ~1e-4 of each beam on a shield at 1.2e8 W/cm². Under the
  status tiers of that date every beam was therefore `:review` (above 1e-5). Since
  2026-12-12 the intercepted fraction leaves the floor out (`facility_visrad.md`), so the
  floor no longer sets their status (not remeasured here). Drive beams
  reach the shield only past the hohlraum's outside, so it matters for beams aimed
  outside the hohlraum (backlighters), not for the drive.

## Hohlraum dynamics calibrated to published data (2026-10-24) *derived*

ROADMAP "The P2 swing" and "Shot-data calibration". Each piece of the hohlraum dynamics (wall, LEH lips, bubble, ridge
stop, two-zone CBET) is refitted to a separate published anchor. PRE 109 Fig. 10 is not used
in any fit; it is the blind check at the end. Full texts are the accepted manuscripts.

### Anchors extracted

| Anchor | Source | Form | Value | Stored |
|---|---|---|---|---|
| Dynamic VF hohlraum radius vs t (N170827) | Young et al., PoP 27, 082702 (2020) Fig. 3a | raster, axes from frame and gridlines, overlay checked | flat to 0.9 ns, in at 0.185 mm/ns, plateau 0.43–0.48 mm in through the peak, 0.55 at 7.5 ns | `young2020_radii()` |
| LEH radius vs t (same model) | Young Fig. 3a | same | 1.83 → 1.57 mm (0.857 r₀) linearly by ~6 ns; only the end value is SXI data | same |
| HYBRID-E wall edge at 6 ns | PRE 109 Fig. 1a (HYDRA) | raster, axis/waist/outline calibration, 1 px = 0.018 mm | waist 0.38 ± 0.04 mm in (laser-absorption edge); bubble tip ≈1.85 ± 0.1 mm (N210808), ≥ 1.55 (N221204, under its rays) at z ≈ 2.9–3.5 mm | `pre109_fig1a_wall()` |
| Bubble tip x_bub(t), 7 shots | Izumi et al., PoP 28, 022706 (2021) Fig. 8a/b | vector graphics (exact) | 1.38–2.28 mm over 4.65–6.19 ns; ±40 µm | `izumi2021_bubble()` |
| Inner-power fraction absorbed in the bubble | Izumi 2021 Fig. 10a (HYDRA circles, Eq. 6 line) | vector | 0, 0.020, 0.230, 0.550 at 3, 4, 5, 6 ns (basecamp, 0.3 mg/cc) | `izumi2021_absorption()` |
| Spot separation (ablator–wall collision) | Izumi et al., RSI 89, 10K111 (2018) | text | 5.8 ns basecamp (turn-on 0.3), 5.45 ns at 1.5× picket, ~0.4 ns earlier with the 1.18× capsule | docstring, tests |
| Peak-averaged inner absorption | Ralph et al., PoP 25, 082701 (2018) | text | 51 ± 2% to 62 ± 2% (CH high foot, 6.72 mm, 0.6 mg/cc, over the peak FWHM) | notes |
| Cone fraction for zero flux P2 | Ralph 2018 (VisRad at the measured peak wall position) | text | 18.5%; peak F_in 0.34–0.38 → F' 0.14–0.18 (Fig. 5) | notes |
| Bubble density | Izumi 2021 Eq. 7 | text | ρ_bub = S ρ₀ R/(R − x), S ≈ 3 ∝ ρ₀^-0.1 (k = 1, settling the "illegible" exponent) | `density_exponent` 1.8 |

Digitization: Izumi 2021's figures are vector graphics in the accepted manuscript, so
markers and lines are read from the PDF paths (axes from the tick marks; exact to the
drawing). Young Fig. 3a and PRE 109 Fig. 1a are rasters: axes from frames, gridlines and
the drawn outline, stroke centers per column, overlays checked by eye.

### Fits (each against a separate anchor)

| Parameter | Before | Now | Uncertainty | Anchor |
|---|---|---|---|---|
| Wall speed | 0.10 mm/ns | 0.185 mm/ns | 0.175–0.195 | Young Fig. 3a |
| Wall start | outer turn-on | turn-on + 0.8 ns (fit 0.78) | 0.68–0.85 ns | Young Fig. 3a |
| Wall saturation | none | 0.45 mm (default); 0.38 for HYBRID-E | 0.445–0.455 (±0.03 reading); HYBRID-E ±0.04, upper bound | Young; PRE 109 Fig. 1a waist |
| Bubble speed | 0.35 mm/ns | 0.36 mm/ns | 0.347–0.372 | Izumi Fig. 8a, 28 points, χ²/dof 0.89 |
| Bubble launch delay | 0.2 ns | 0.25 ns | 0.07–0.42 (correlated with speed) | Izumi Fig. 8a |
| Density exponent q | 1.862 (two-anchor fit) | 1.8 (physics) | — | Izumi Eq. 7: ρ_bub² ∝ (Sρ₀)², S ∝ ρ₀^-0.1 |
| Opacity τ_b | 0.144 (fit to T_b 29%/54%) | 0.111 | 0.100–0.124 stat.; 0.085–0.158 with plane ±0.2 mm and launch | Izumi Fig. 10a HYDRA absorbed fraction |
| Collision t_c | turn_on + 5.5 − 2.0(s − 1) − 0.7(E − 1) | turn_on + 5.5 (R − r_cap)/1.967 mm · E^-0.16 | ±0.15 ns (frame spacing) | Izumi 2018: 5.8, 5.45 (1.5× picket), −0.4 ns (1.18× capsule; the gap gives −0.44) |
| HYBRID-E picket fluence `picket_ratio` | 1 | 1.1 (example) | 0.8–1.5 | 1.5× basecamp energy (DN24 vs Izumi Fig. 3a) × 0.73 for split outer quads; Fig. 1a N210808 tip 1.85 ± 0.1 mm at 6 ns |
| LEH lips (example) | 5.0 ns step over 0.5 ns to 0.84 r₀ | smoothstep from −0.1 ns over 7.85 ns to 0.857 r₀ | half-closed 3.0–3.8 ns (timing mapping) | Young Fig. 3a LEH radius (end value SXI; ramp assumed) shifted 0.8 ns |

Checks of the fits:
- *Wall.* Young's radius is flat to 0.9 ns, falls at 0.185 mm/ns to 0.45 mm in by 3.3 ns
  and then stays at 0.43–0.48 mm through the peak: the motion happens in the foot, not at
  a constant speed through the pulse. The fit's residuals are < 0.03 mm over 0.5–6.75 ns
  (`test/dynamics.jl`). On N221204 the old wall (0.10 mm/ns from the turn-on) was
  0.56 mm in at 6 ns and 0.86 at 9 ns; the new one is 0.38 from 3.3 ns on.
- *Bubble tip.* The seven shots' residuals to the global fit (E^0.2 ρ₀^-0.2 scalings,
  one speed, one launch) are −0.09 to +0.07 mm, rms 0.036 mm, inside the ±0.04 error bars.
  Per shot, the slopes are 0.33–0.43 mm/ns and the intercepts 0.14–1.02 ns.
- *Absorbed fraction.* The opacity is degenerate with the bubble's plane and launch: with
  the plane where the proxy pointing's 50° axes reach the wall (z = 2.59 mm instead of
  Izumi's 3 mm) τ_b = 0.086. The absorbed fraction against time is the same in every
  variant (0.03 / 0.20 / 0.36 / 0.56 at 4 / 5 / 5.5 / 6 ns, against HYDRA's 0.02 / 0.23 /
  – / 0.55 and Izumi's Eq. 6 0.04 / 0.20 / 0.32 / 0.56). The old defaults gave 0.09 / 0.32
  / 0.50 / 0.69 on the proxy geometry (plane 2.59 mm): too much, too early.
- *Collision.* Izumi 2018's 1.18× capsule (outer radius 1.064 mm against 0.908) narrows
  the capsule–wall gap by 8%, which at constant closing speed (0.36 mm/ns) brings the
  collision 0.44 ns earlier: the measured "roughly 400 ps". The 1.5× picket's 5.45 ns
  gives the energy exponent −0.16. HYBRID-E's gap (3.2 − 1.135 = 2.065 mm) is 5%
  *wider* than the basecamp's, so t_c = 0.4 + 5.77 · 1.1^-0.16 = 6.09 ns. The old
  extrapolation in capsule radius alone gave 5.41 ns.
- *Ralph 2018.* Energy-weighted over N221204's peak FWHM (4.62–8.76 ns), after CBET, the
  calibrated bubble absorbs 0.575 of the inner power (old defaults 0.50, E = 1.5 0.65),
  inside Ralph's 51–62%. The platforms differ (CH high foot, 0.6 mg/cc, 14 ns pulse), so
  this is a plausibility check, not a fit. The earlier "85% against 51–62%" compared an
  instantaneous value at 8 ns with a peak average. Ralph's 18.5% cone fraction for zero
  flux P2 at the measured peak wall position is not reproduced: it needs the high-foot
  pointing and the measured wall radius, neither of which is published.
- *HYBRID-E bubble (PRE 109 Fig. 1a, 6 ns).* N210808's tip is 1.85 ± 0.1 mm from the
  wall at z ≈ 2.9–3.5 mm; N221204's is ≥ 1.55 mm (its denser inner-beam rays are drawn
  over the plasma). The calibrated model with `picket_ratio` 1.1 puts it at 1.96 mm, in the
  plane z_b = 3.49 mm.

### Two-zone CBET: the 7.4 keV LEH temperature

`n221204_cbet()`'s Te(t) reaches 7.44 keV at 8 ns, above every published LEH value. Refit
to the same Fig. 9b data with Te ≤ 5.5 keV (`calibrate_cbet` with an upper bound,
16 min on 4 threads: `examples/n221204_cbet_calibration.jl` with `bounds[:Te] = (300, 5500)`):

| Fit | Fig. 9b rms | Te (keV, 1 → 8 ns) | multipliers out / in, Mach | 44° / 50° at 5.6 ns (Fig. 9a 0.43 / 0.64) | CF at Δλ 0 | Δλ null | CF at 1.8 Å, 5.6 ns |
|---|---|---|---|---|---|---|---|
| `n221204_cbet()` | 0.0163 | 2.79 → 7.44 | 0.30 / 1.23, 1.23 | 0.41 / 0.68 | 0.090 | 1.20 Å | 0.461 |
| A: Te ≤ 5.5 keV | 0.0160 | 1.75 → 5.01 | 0.07 / 0.41, 0.91 | 0.47 / 0.61 | 0.281 | 0.50 Å | 0.499 |
| B: A + ne/nc(t) | 0.0115 | 4.87, 1.87 … 5.50, 4.88 | 0.04 / 1.09, 0.33 | 0.48 / 0.58 | 0.333 | 0.05 Å | 0.513 |

- Fig. 9b does not set the absolute Te: A fits it as well with every Te ~0.67× lower,
  the outside multiplier 4× smaller and the inside one 3× smaller. The 7.4 keV is the
  overall gain scale and the balance between the zones, not a measured temperature.
  The rise of Te with time (×2.7–2.9 from 1 to 8 ns) is what the data constrain.
- What separates the fits is the Δλ response, which is not fitted. The reference puts
  the null at 1.2 Å, inside NC24's 1–1.55 Å for HYBRID-E. A moves it to 0.5 Å. A
  matches HYDRA's N210808 (1.8 Å) post-CBET cone fraction better (0.50 against ~0.55–0.6
  in Fig. 1e; the reference 0.46), i.e. it halves the excess Δλ sensitivity.
- B fits Fig. 9b better only with an unphysical density history (ne/nc 0.15 at 1 ns,
  0.01 at 4.75–5.5 ns) and moves the null to 0.05 Å: rejected.
- Not adopted: `n221204_cbet()` is unchanged. Constraining Te trades one unfitted check
  (the null) for another (N210808). A joint fit to N210808 / N220919 with the null as a
  constraint (ROADMAP "Shot-data calibration") is what can fix the temperature scale. Done: "Joint multi-shot
  CBET calibration (2026-10-24)" below. Te ≤ 5.5 keV costs the three-shot fit little; the
  null in 1–1.55 Å is what the cross-shot data resist.

### N221204 benchmark rerun: the blind check against Fig. 10

`examples/n221204.jl` (default `dynamics = calibrated`; `old` reruns the 2026-10-23
settings), calibrated two-zone CBET, mock HYBRID-E pointing, standard mesh (h 0.28 /
capsule_h 0.16, 31 min for the five runs on 4 threads). Settings: wall from 1.2 ns at
0.185 mm/ns stopping 0.38 mm in; lips to 0.857 r₀ along Young's ramp shifted 0.8 ns
(closure −0.1 ns, width 7.85 ns); bubble defaults with `picket_ratio` 1.1 and
`capsule_radius` 1.135 (t_c 6.09 ns). `picket_ratio` was set from the picket energy and quad
splitting before the comparison was run.

| t (ns) | static | +wall | +lips | +bubble (now) | +bubble (2026-10-23) | Fig. 10 |
|---|---|---|---|---|---|---|
| 2.0 | −0.057 | −0.034 | −0.031 | −0.031 | −0.032 | −0.001 |
| 4.0 | −0.072 | −0.026 | −0.017 | −0.016 | −0.029 | −0.018 |
| 4.5 | −0.088 | −0.053 | −0.040 | −0.034 | −0.043 | −0.092 |
| 5.5 | −0.258 | −0.266 | −0.239 | −0.166 | −0.086 | −0.169 |
| 6.5 | −0.227 | −0.233 | −0.202 | +0.029 | +0.031 | −0.045 |
| 7.0 | −0.207 | −0.210 | −0.179 | +0.085 | +0.093 | +0.046 |
| 8.0 | −0.177 | −0.175 | −0.145 | +0.123 | +0.168 | +0.095 |
| 8.5 | −0.220 | −0.229 | −0.196 | +0.126 | +0.176 | +0.109 |

| Swing metric (full model) | 2026-10-23 (coarse mesh) | now (standard) | Fig. 10 |
|---|---|---|---|
| minimum | −0.164 at 5.00 ns | −0.168 at 5.25 ns | −0.173 at 5.58 ns |
| upward zero crossing | 6.25 ns | 6.26 ns | 6.67 ns |
| at 8 ns | +0.162 | +0.123 | +0.095 |
| mean over 5.25–8.5 ns | +0.054 | +0.024 | −0.001 |
| rms against Fig. 10, 2–8.5 ns | 0.051 | 0.035 | — |

The coarse mesh (0.8 / 0.4) reproduces these within 0.006. Capsule Tr peaks at 301.8 eV
(5.5 ns) with everything on, 307.2 with wall and lips (drive Trad 313 eV).

**Why the swing changed.**
1. *Wall.* Saturating at 0.38 mm takes +0.09 off the late P2 (the +wall column now
   stays at the static value after 5.5 ns; before, it rose to −0.083 at 8 ns). This is
   most of the late improvement (+0.168 → +0.123 at 8 ns).
2. *Collision.* The ridge stop now starts at 6.09 ns instead of 5.41, so at 5.5 ns the
   inner light still reaches the wall where it is not absorbed: the 5.5 ns value drops
   from −0.086 to −0.166 and the minimum deepens to Fig. 10's level.
3. *Bubble.* On HYBRID-E's geometry the refitted bubble absorbs about as much as before
   by 5.5 ns (0.22 against 0.17) but more later (0.57 at 6.5 ns against 0.47, 0.92 at
   8 ns against 0.84). With the ridge on from ~6.2 ns this sets the rise from −0.17 to
   +0.03 between 5.5 and 6.5 ns, 0.4 ns ahead of HYDRA's.
4. *Lips.* Closing along Young's ramp instead of a step at 5.0 ns moves P2 by < 0.01
   from 4 ns on (sensitivity run `late_lips`: minimum −0.169 at 5.0 ns, crossing 6.25,
   +0.118 at 8 ns, coarse mesh).

**Sensitivity to the least constrained input** (coarse mesh, full model). The HYBRID-E
picket fluence `picket_ratio` is 1.1 from the picket energy (1.5×, by eye) and split outer
quads (−27%); PRE 109 Fig. 1a's N210808 bubble tip (1.85 ± 0.1 mm at 6 ns) alone gives 0.8
(0.6–1.05). E = 1.5: minimum −0.138 at 5.25 ns, crossing 5.99 ns, +0.121 at
8 ns. E = 0.8: −0.184 at 5.5 ns, 6.62 ns, +0.109 (rms 0.024). The crossing time follows
the bubble speed: 0.6 ns per factor 1.9 in E, i.e. per ±7% in speed. The default is
kept at 1.1, the value set before the comparison; 0.8 matches Fig. 10 better and is
consistent with Fig. 1a, but choosing it now would be tuning to the blind check.

**N220919 and N210808 proxies** (coarse, `shot` argument; same mock pointing, CBET
calibration and hohlraum; N220919 on N221204's pulse with Δλ 2.5 Å; N210808 with the rise
0.2 ns and the peak end 0.45 ns earlier and Δλ 1.8 Å):

| | minimum | crossing | at 8 ns | rms 2–8.5 ns |
|---|---|---|---|---|
| N220919 now (old) | −0.140 at 5.25 (−0.139 at 5.0) | 6.23 (6.14) | +0.118 (+0.165) | 0.033 (0.053) |
| Fig. 10 N220919 | −0.145 at 5.6 | 6.66 | +0.094 | |
| N210808 now (old) | −0.092 at 5.25 (−0.095 at 5.0) | 6.09 (5.67) | +0.119 (+0.166) | 0.061 (0.077) |
| Fig. 10 N210808 | −0.141 at 5.5 | 6.68 | +0.084 | |

N220919 behaves like N221204. N210808's proxy has a positive foot (+0.03 at 4 ns against
−0.05) and a shallow minimum: its pulse and foot cone fraction are only approximated
(N221204's DN24 powers, shifted), and the CBET calibration is N221204's (its Δλ
sensitivity is ~2.5× HYDRA's across shots, ROADMAP "Shot-data calibration").

**Remaining discrepancies and likely causes.**
- Crossing ~0.4 ns early: the HYBRID-E bubble speed (above), and the bubble plane:
  z_b follows the mock pointing's 50° axes (3.49 mm), which sets how much of the inner
  beams the bubble clips; the absorbed-fraction calibration was done on a 5.75 mm
  hohlraum with Izumi's plane.
- 4.5 ns 0.06 above Fig. 10: DN24's delivered input cone fraction (0.13–0.14) is below
  Fig. 9b's (0.17–0.18) in the rise, so the CBET gives less transfer there.
- Foot ~0.03 below: mock pointing and the foot cone fraction (read by eye).
- Late +0.02–0.03 high: the capsule does not shrink (Young's ablation front is at 0.83 mm
  at 5.5 ns, falling fast after 6 ns), no laser degradation or backscatter.
- Every dynamic piece is still one effective parameter set from other platforms (HDC
  SymCap in 5.75 mm Au, N170827); only the wall saturation and the bubble-tip check come
  from HYBRID-E itself, and both from the HYDRA picture of Fig. 1a.

## Computed LEH closure (2026-10-24) *calibrated*

ROADMAP "The P2 swing" ("a computed lip closure") and the late-drive suspects of ROADMAP "Absolute energetics on N221204" ("Wall
re-emission and the capsule radius": the LEH closing faster after the laser turns off,
the energy stored in the hohlraum plasma). The prescribed lips (`GapClosure`, Young's
ramp shifted 0.8 ns) stay available and remain the example's default; the computed one
is `hohlraum(; leh_closure = :computed)`. Dante 1 and Fig. 10 are checks, never fit.
Confidence: **H** primary text or vector data, **L** our construction.

### Inputs read

| Quantity | Value | Source | Conf. |
|---|---|---|---|
| Effective LEH radius vs t, 5 basecamp shots (5.75 × 10.13 mm Au, 3.37 mm LEHs, r₀ 1.685 mm, ~400 TW from 4.2 to 6.05 ns) | 1.54–1.61 mm at 3.6 ns (0.92–0.95 r₀); 1.51–1.58 at 4.0–4.2; 1.40–1.50 through the peak (mean 1.44, 0.855 r₀; shot means ±0.035); after the laser turns off (6.05 ns) N171010 1.46 → 1.44 / 1.42 / 1.43 at 7.07 / 7.44 / 7.75 ns, N171212 1.40 at 6.6–6.9 | Chen et al., PoP 27, 022702 (2020) Fig. 27, vector paths (`chen2020_leh()`, `data/chen2020_fig27.csv`); analysis error 10–20 µm (Sec. II.2b) | H |
| LASNEX on the same shots (images analyzed as the data) | closes at 0.07–0.11 mm/ns after laser-off; rms against the 31 points 0.045 (f = 0.15) to 0.056 mm (f = 0.03), after laser-off 0.09–0.12 mm, all too closed | same | H (rms: L) |
| Mechanism | a dense ridge forms on the rise where the outer beams cross the lip blow-off; "once the ridge is formed the effective LEH radius is fairly stable, closing only very slowly, until the laser turns off"; then (in LASNEX) "the ridge diffuses inward"; "heating of the plasma inside the LEH region by the lasers keeps the LEH open"; the edge is set by hydrodynamics, not opacity | Chen 2020 Sec. II.2a, Fig. 5b–6 | H |
| Closure at peak, other platforms | 1.83 → 1.57 mm (SXI end value, depth 0.26 mm; 3.64 mm LEH) | Young et al., PoP 27, 082702 (2020) Fig. 3a | H |
| | ~0.84 r₀ of 1.55 mm (depth 0.25), ≤ 4% variation through peak; closes in the low-power part, reopens at the rise | Schneider et al., PoP 22, 122705 (2015) ("Closing entrance holes" above) | H |
| SXI | time-integrated (3–5 keV clear aperture, 870 eV channel); Dante's correction f (R_LEH/R_CA)² ≈ 1.15 (+10 eV at 300 eV) | Schneider et al., HTPD 2012 (OSTI 1043636); Schneider et al., RSI 81, 10E538 (2010) (OSTI 1009651) | H |
| Hohlraum gas | He 0.3 mg/cc in N221204; 4.5% of the incident laser energy heats the gas | n221204_benchmark.md; PRE 109, 025204 App. 3 | H |
| Gas and window heat capacity | 25–30% of the picket energy in low-fill hohlraums, a small fraction of the peak's | Callahan et al., PoP 27, 072704 (2020) Sec. II | H |
| Cooling phase | the 0-D model misses the Dante data "when the laser power drops and the hohlraum starts to cool ... the radiation lost out of the LEH becomes more important" | Callahan 2020 Sec. II | H |

OSTI searches ("laser entrance hole", "hole closure", "LEH closure", hohlraum filling)
found no other time-resolved LEH-radius data; Hall et al. 2017 (OSTI 1361586) and the
SXI papers are time-integrated. No published lip temperature or blow-off speed.

### Model (`LipClosure`, `lip_depth`; `drive_history` per lip) *L*

The lip's plasma edge sits a depth d inside r₀ and moves as

    dd/dt = (1 − h) v(T) + h (depth − d)/hold_time,    v(T) = speed (T/100 eV)^½,

T the radiation temperature on the lip (the sound speed of x-ray-ablated gold, c_s ∝
T^½ at fixed Z̄), h the smooth step of the laser intensity through the hole (beams whose
port is on that side, after `lpi`, over π r₀²) between `hold` = (6, 17) TW/mm². Below
`hold[1]` (the foot, and as the power falls) the blow-off expands freely; above it the
edge is held at `depth`, from either side (a lip that closed further in a long foot is
pushed back, Schneider's reopening). The lip is meshed in `nr_lip` = 6 equal-area rings
down to 0.6 r₀; each ring's closed fraction is the share of its area outside r₀ − d,
so the open area is exact (to 1e-10 against the chord polygon, `test/leh_closure.jl`).
`drive_history` integrates d per lip with the trapezoidal mean of v and h over each step
(predictor: last step's T; corrector: the T of the current step, re-solved until d moves <
1e-5 mm), exactly in time for the hold's relaxation, and records `lip_radius`.

### Calibration (`examples`: none; scripts in the session scratchpad) *calibrated*

The lip temperature comes from the model itself: a coarse basecamp history (h 0.8 / 0.4;
10.13 × 5.75 mm, 3.37 mm LEHs, 0.908 mm capsule, `WallLossAlbedo` wall, `nif_conversion()`,
the Izumi-trends pointing, each shot's Fig. 27 power split by N170827's cone fraction from
`young2020_pulses()`, prescribed lips): lip T 120–125 eV in the foot, 170–180 at 3–3.5 ns,
275–288 through the peak, 226 / 170 / 138 eV at 6.25 / 7.0 / 7.75 ns (capsule Tr peak
292–294 eV); the five shots' lip temperatures differ by < 3 eV.

Grid fit (speed 0–0.06 mm/ns, depth 0.18–0.32 mm, hold_time 0.05–0.8 ns) of the 31 GLEH
points at hold = (6, 17) TW/mm² (107–303 TW on two 3.37 mm LEHs, the rise):

| Parameter | Fit | Range | Note |
|---|---|---|---|
| speed (at 100 eV) | 0.022 mm/ns | 0.010–0.030 (rms within +10%); 0.020–0.024 over the hold variants | ~0.55 c_s of gold at 100 eV (Z̄ ≈ 30, 39 km/s; *L*) |
| depth | 0.240 mm | 0.235–0.245 | Young 0.26 (3.64 mm LEH), Schneider 0.25 (3.1 mm) |
| hold_time | 0.40 ns | 0.2–0.6 (degenerate with `hold`) | the rise's 0.1 mm drop over ~0.5 ns |
| hold | (6, 17) TW/mm² | (3–10, 12–22) give rms 0.032–0.034 | free at 3.6 ns (110 TW), held at peak |

rms 0.033 mm over the 31 points (rise 0.034, peak 0.034, after laser-off 0.026), mean
−0.001; LASNEX 0.045–0.056 (after laser-off 0.09–0.12). The floor is the shot scatter:
at peak N171212 sits at 1.40 and N180117 at 1.49 mm with the same pulse and
temperatures. After the laser turns off the model's edge moves in at 0.02–0.03 mm/ns
(T falling from 280 to 140 eV), measured ≤ 0.02 (N171010: −0.03 mm in 1.7 ns), LASNEX
0.07–0.11: **the measured LEH does not close faster after laser-off**, and the model,
fitted to the foot and the peak, agrees with that within the analysis error. The
integrated `drive_history` on the same basecamp with `leh_closure = :computed`
reproduces the offline integration to 2e-5 mm and the data to rms 0.033 mm.

A depth of 0.24–0.26 mm on 3.1–3.64 mm LEHs is also a fraction of 0.84–0.86 r₀; the three
platforms cannot tell an absolute depth from a fraction. The depth is the model's form
(the ridge stands where the beams meet the blow-off, which does not scale with the
hole). On the Zylstra 2022 pair (§5 of "Wall material, conversion and capsule
energetics") a common depth gives ×1.143 against ×1.122 for a common fraction, the
data ≥ ×1.19: the right direction, not enough.

The thermal-band radius is smaller than the GLEH (3–5 keV, > 5 keV) edge (longer mean
free path at higher photon energy; Chen Sec. II.2); calibrating on GLEH, like Young's
SXI, makes the hole somewhat too open for the x-ray loss (unquantified, *L*).

### N221204 (check, not fit)

`examples/n221204.jl 0.8 0.4 full energetics=new` (coarse; the full model with wall
re-emission), prescribed lips (Young's ramp shifted 0.8 ns, to 0.857 r₀) against
`lips=computed`. Edge radius of the lower LEH (mm; prescribed: the radius of equal open
area):

| t (ns) | 2.0 | 4.5 | 5.5 | 8.0 | 8.5 | 9.0 |
|---|---|---|---|---|---|---|
| prescribed | 1.513 | 1.415 | 1.375 | 1.328 | 1.328 | 1.328 |
| computed | 1.513 | 1.420 | 1.320 | 1.310 | 1.310 | 1.306 |

The computed lip follows the prescribed ramp through the foot (free expansion at
120–180 eV), is held 0.24 mm in from the rise on (prescribed, still closing to 8 ns), and
stays held through the droop: the intensity through each hole is 17.8 TW/mm² at 8.6 ns
and 8.8 at 9.2 ns against the hold's 6–17, so the edge is free again only after ~9 ns.

Capsule Tr / Dante 1 over the initial / open LEH area (eV):

| t (ns) | prescribed | computed | measured Dante 1 |
|---|---|---|---|
| 5.0 | 260.9 / 248.4 / 261.8 | 261.5 / 244.0 / 261.9 | 237.9 |
| 5.5 | 279.9 / 264.4 / 280.7 | 280.9 / 259.5 / 281.1 | 263.1 |
| 6.0 | 285.8 / 271.0 / 289.4 | 286.9 / 267.0 / 290.1 | 275.5 |
| 7.0 | 297.8 / 283.5 / 305.5 | 298.7 / 281.5 / 306.2 | 291.3 |
| 8.0 | 310.6 / 294.6 / 318.2 | 311.5 / 293.2 / 319.0 | 310.1 |
| 8.5 | 299.5 / 283.1 / 305.8 | 300.4 / 281.9 / 306.6 | 311.3 |
| 9.0 | 277.0 / 260.4 / 281.3 | 278.0 / 259.0 / 282.2 | 301.5 |
| LEH / capsule share (%) | 25.5 / 11.7 | 24.8 / 11.8 | HYDRA 25.2 / 16.2 |
| Fig. 10: min (ns), zero, 8 ns, rms | −0.181 (5.25), 6.24, +0.073, 0.041 | −0.176 (5.25), 6.23, +0.073, 0.041 | −0.170 (5.6), 6.67, +0.095 |

+1 eV through the peak (the hole is 0.02 mm smaller from 5.5 ns), the LEH share 0.7
points lower (HYDRA's 25.2% lies between), Fig. 10 within 0.005. **The late gap is not
the LEH**: 8.0 → 8.5 ns the model still falls 11 eV (capsule), Dante rises 1. As a bound, to
hold the drive the losses must fall by ~4 × 3.5% ≈ 14% (T^~3.5 at fixed source); with
the LEH 25% of the loss that is −56% of the LEH area, an edge 0.44 mm further in within
0.45 ns (~1 mm/ns): 25× the fitted free speed at 300 eV, 10× LASNEX's post-laser-off
closure, and against Chen's data, which show no faster closure after the laser turns
off. Even LASNEX's 0.1 mm/ns from 8.05 ns would add ~1.5 eV by 8.5 ns.

Standard mesh (0.28 / 0.16), computed lips: capsule Tr / Dante 1 initial / open area
261.6 / 244.4 / 262.2 at 5.0 ns, 311.4 / 293.4 / 319.2 at 8.0, 300.3 / 282.0 / 306.7 at
8.5, 278.0 / 258.9 / 282.2 at 9.0 (prescribed, "Wall re-emission and the capsule radius":
261.0 / 248.8 / 262.3, 310.5 / 295.0 / 318.6, 299.4 / 283.4 / 306.1, 277.0 / 260.5 /
281.4); LEH / capsule share 24.9 / 11.8% (25.6 / 11.7); Fig. 10 −0.183 at 5.25 ns,
crossing 6.22, +0.077 at 8 ns, rms 0.042 (−0.189, 6.23, +0.077, 0.042). Coarse agrees
within 0.3 eV and 0.007 in P2.

### Plasma-stored energy (estimate; not implemented) *L*

The quasi-static radiosity converts each step's laser power immediately; energy held in the
hohlraum plasma (He gas, gold blow-off) and given back after the droop has no store.

- **He gas** (the one published inventory). 0.3 mg/cc in 0.356 cm³ (6.4 × 11.24 mm less
  the capsule) is 0.107 mg, 1.6e19 ions; fully ionized at T_e 2.5 / 3 / 5 keV (the LEH
  T_e ≤ 5.5 keV of the two-zone CBET calibration; Chen's bubble interior 3–6 keV) it
  contains 4.5 n T_e = 29 / 35 / 58 kJ. PRE 109 App. 3 books 4.5% of the incident energy
  (~92 kJ) into the gas over the pulse, consistent with a store of that size drained into
  the wall as it goes. He radiates nothing to speak of (bremsstrahlung ~0.5 TW at
  n_e 9e19 cm⁻³); it gives its energy to the gold by conduction, at most the
  flux-limited f n_e T_e v_e = 5e12 W/cm² (f 0.05, 3 keV) over ~2.75 cm², 14 TW, so
  ~35 kJ drains over ~2.5 ns: ≲ 12 TW of x-rays after conversion against the ~100 TW
  the x-ray source loses from 8.05 to 8.5 ns (laser 448 → ~320 TW × 0.89 × 0.87), worth
  ~1–2 eV at 8.5 ns. Not the gap.
- **A fast reservoir** (the laser-heated gold corona, which converts the laser at
  Te 3–5 keV) would act as a lag τ of the source with E = P τ. Sensitivity
  (`examples/n221204.jl ... lag=<ns>`, the delivered power replaced by its first-order
  lag; coarse, prescribed lips): capsule Tr / Dante 1 open area (eV), Fig. 10.

  | lag (ns) | stored at 395 TW coupled (kJ) | 4.5 ns | 5.0 ns | 8.0 ns | 8.5 ns | 9.0 ns | Fig. 10 min (5.25 ns), zero, 8 ns, rms |
  |---|---|---|---|---|---|---|---|
  | 0 | — | 216.5 / 222.1 | 260.9 / 261.8 | 310.6 / 318.2 | 299.5 / 305.8 | 277.0 / 281.3 | −0.181, 6.24, +0.073, 0.041 |
  | 0.08 | 32 | 209.9 / 216.0 | 254.9 / 256.6 | 310.4 / 318.1 | 302.7 / 309.4 | 280.8 / 285.4 | −0.169, 6.24, +0.073, 0.041 |
  | 0.15 | 59 | 204.8 / 211.1 | 249.5 / 251.9 | 310.2 / 317.9 | 304.8 / 311.7 | 284.5 / 289.4 | −0.156, 6.24, +0.074, 0.042 |
  | 0.25 | 99 | 198.9 / 205.5 | 242.3 / 245.4 | 309.7 / 317.4 | 306.6 / 313.7 | 289.3 / 294.6 | −0.138, 6.23, +0.075, 0.044 |
  | 0.15, computed lips | 59 | 204.5 / 210.9 | 249.9 / 251.8 | 311.0 / 318.6 | 305.7 / 312.5 | 285.5 / 290.3 | −0.152, 6.23, +0.074, 0.042 |
  | measured Dante 1 / Fig. 10 | | 203.4 | 237.9 | 310.1 | 311.3 | 301.5 | −0.170 (5.6), 6.67, +0.095 |

  A lag of ~0.15 ns (~60 kJ at 395 TW coupled) brings Dante 1 at 8.5 ns to the measured
  311 eV, lowers the early-peak excess at 5 ns from +24 to +14 eV (open area), puts the
  4.5 ns readings around the data (201.7 / 211.1 eV initial / open area against 203.4),
  and moves Fig. 10's minimum to −0.156 (Fig. 10 −0.170)
  without moving the crossing. One time constant explaining both the late rise and the
  early lag (the model's rise was ~0.15 ns ahead) points at a fast plasma store of
  ~60 kJ, the size of the gas inventory but needing a ~0.15 ns return, which only the
  radiating gold corona has. Its energy content and the conversion's response time are
  not published (PRE 109 gives integrals only; Callahan 2020's 0-D model notes the
  cooling phase as where it fails), so the lag stays a sensitivity in the example, not
  a model. The energy is conserved: the run's delivered energy drops by the 19 kJ the
  lag moves past the last step. 9.0 ns stays 7–12 eV low for lags of 0.15–0.25 ns (a
  slower store, the gas, would add there).

### What remains

- A measured HYBRID-E LEH history (3.1 mm, 440 TW, a longer peak) to test the hold
  depth's independence of the LEH size and power; the thermal-band radius against the
  GLEH edge.
- The hohlraum plasma's energy content and the conversion's response time (a HYDRA
  inventory, or Dante's delay behind a step in the laser power) to turn the lag into a
  model.
- Shot scatter at peak (±0.035 mm across the five shots) is not modeled: N180117's split
  quads sit 0.05 mm more open, N171212's 1.5× picket 0.05 mm more closed.

## The swing and the bubble without new data (2026-11-18) *derived*

ROADMAP items 10 (the P2 swing and the gold bubble), 36 (constrained re-pointing) and 12
(the notes fix, done in "N221204 late-time drive ▸ What remains"). What can move on the
swing without bubble-tip histories or HYDRA's multipliers: the current state remeasured,
the computed lips against the band they were fitted in, the published bubble inputs not
yet used, and what the literature ties bubble growth to. PRE 109 Fig. 10 is the blind
check throughout; nothing below is fitted to it and no default or calibrated constant
changed. Literature for §4: `reference/litreview/bubble_drivers.md`. Runs:
`examples/n221204.jl 0.8 0.4 full calibrated x n221204 [options]` (coarse mesh, full
model, defaults of commit 85866ae; ~85 s per option set on 8 threads, both the measured
backscatter and the uniform cut), and for options the example does not expose a
scratch copy that passes `BubbleAbsorption`'s `delay` and `LipClosure`'s `depth`
(nothing else changed). The coarse mesh reproduces the standard one within ~0.01 ns in
the crossing and 0.006 in P2 ("The P2 swing: capsule radius, backscatter and the
collision"); no standard-mesh run was made. Confidence: **H** primary text, **L** ours.

### 1. The current state, remeasured

| Metric (coarse, full model) | measured backscatter (default) | uniform 48 kJ cut (the setting matching Fig. 10) | PRE 109 Fig. 10 |
|---|---|---|---|
| minimum | −0.181 at 5.25 ns | −0.195 at 5.25 ns | −0.170 at 5.60 ns |
| upward zero crossing | 6.19 ns | 6.24 ns | 6.67 ns |
| P2/P0 at 8 ns | +0.080 | +0.080 | +0.095 |
| rms against Fig. 10, 2–8.5 ns | 0.047 | 0.044 | — |
| capsule / LEH share | 13.9 / 24.2% | 14.0 / 24.1% | HYDRA 16.2 / 25.2% |
| Dante 1 at 8 ns, initial / open area | 289.7 / 312.9 eV | 288.6 / 311.7 eV | measured 310.1 |

- **The swing metrics have not moved** since "Capsule absorption, conversion and the
  ablating-wall release (2026-10-25)" §2: the four swing numbers of both runs agree to
  the printed digit. Later commits (the M-band split, the entrance holes at the caps'
  azimuthal count, Dante 1 as the whole-field view) changed the energetics read-outs
  only: capsule share 13.8 → 13.9%, LEH share 24.7 → 24.2%, Dante 1 at 8 ns 290.9 /
  314.2 → 289.7 / 312.9 eV.
- **Rise and foot** (P2/P0 minus Fig. 10, measured backscatter; the uniform cut is within
  0.004):

  | t (ns) | 1.0 | 1.5 | 2.0 | 2.5 | 3.0 | 3.5 | 4.0 | 4.5 | 5.0 |
  |---|---|---|---|---|---|---|---|---|---|
  | model | +0.008 | +0.015 | −0.017 | −0.003 | +0.052 | +0.046 | +0.009 | −0.030 | −0.174 |
  | model − Fig. 10 | −0.007 | +0.003 | −0.016 | −0.005 | +0.054 | +0.015 | +0.027 | +0.063 | −0.075 |

  The roadmap's "0.06 above and ~0.03 below Fig. 10" (the 2026-10-24 baseline: 4.5 ns
  +0.058, 2.0 ns −0.030) is now: the rise +0.063 above at 4.5 ns and −0.075 below at
  5.0 ns (the model's drop into the minimum comes later and steeper than HYDRA's: Fig. 10
  falls −0.018 → −0.092 → −0.099 over 4.0–5.0 ns, the model +0.009 → −0.030 → −0.174),
  mean −0.006 over 4.25–5.0 ns; the foot within ±0.016 over 1.0–2.5 ns and *above* Fig. 10
  over 3.0–4.0 ns (+0.054, +0.015, +0.027), where the outer power steps from 30 to 60–80
  TW. The change from the 2026-10-24 baseline most likely came with the energetics of
  2026-10-24/25 (wall history, DU wall, conversion, measured pulse), not with later
  commits: the 2026-10-25 runs match today's swing metrics to the digit, but they did not
  record the foot (*L*). The foot's causes stay those named then (mock pointing, DN24's foot
  cone fraction read by eye).

### 2. The computed lips against the lip calibration band

**What was fitted to what.** `LipClosure`'s speed (0.022 mm/ns at 100 eV), depth
(0.240 mm) and hold time (0.40 ns) are fitted to Chen et al., PoP 27, 022702 (2020)
Fig. 27: 31 G-LEH effective radii on five basecamp shots, where the edge is the peak
gradient of the image in the G-LEH band, 3–5 keV (Ti filter on N171010 and N171212) or > 5 keV
(Al on N180102, N180103 and N180117) (Chen Table III, **H**); rms 0.033 mm ("Computed LEH
closure"). The example's default prescribed lips (0.857 r₀ along Young's ramp) end at
Young 2020's SXI value, the SXI's clear aperture being measured in its 3–5 keV channel
(Schneider, RSI 81, 10E538 (2010), and HTPD 2012, **H**; *L* that Young's value is that
channel's). The x-ray loss through the hole is set by the thermal band (~0.9 keV at 300 eV).

**What the literature gives for the thermal band.**
- Chen 2020 §II.2 (**H**): the apparent LEH radius grows with photon energy (the 3ω
  critical-density edge, then the ~0.9 keV thermal peak, then the few-keV tail G-LEH
  sees) because the mean free path grows. No thermal-band radius is published.
- Chen 2020 Fig. 7 (**H**, a simulated image of the 0.15 mg/cc basecamp): lowering the
  opacity of the warm (< 0.5 keV), sub-solid (< 1 g/cm³) lip blow-off a hundredfold
  moves the inferred 3–5 keV edge out to the solid LEH radius, i.e. by the whole closure
  depth (~0.24 mm on that platform at peak, *L*). The same paragraph calls the edge only
  weakly sensitive to the opacity and set by the ridge's hydrodynamics. Read as an e-folding length of the edge in opacity, Fig. 7 gives
  ≥ 0.24/ln 100 = 0.052 mm per e-fold (*L*, a lower bound since the edge cannot move past
  the solid rim).
- Opacity ratio between the bands (*L*, cold gold as a proxy for the warm blow-off):
  the NIST X-ray mass attenuation table for Z = 79 (Hubbell and Seltzer) gives μ/ρ
  4652 cm²/g at 1 keV against 2049 / 1144 / 666 at 3 / 4 / 5 keV
  and 425 at 6 keV, a ratio of 2.3–7 for the Ti band and ~7–11 above 5 keV.
- Schneider et al., HTPD 2012 (OSTI 1043636, **H**): the 870 eV SXI channel sees part of
  the thermal flux from outside the 3–5 keV clear aperture; the Dante correction
  f (R_LEH/R_CA)² is ~1.15 whatever the LEH size. With R_CA 0.84–0.86 r₀, f ≈ 0.81–0.85
  (*L*): the lip blow-off emits in the thermal band, and Dante's open-area value
  brackets that emission; it does not bound a smaller hole.

**The thermal-band radius the model implies** (*L*): the edge at the G-LEH value minus
Δ = 0.052 mm × ln(ratio), i.e. Δ ≈ 0.04–0.10 mm for the Ti-band shots and 0.10–0.13 mm
for the Al-band ones, between 0 (Chen's hydrodynamic edge) and ~0.13 mm. On N221204 the
computed lower-LEH edge is 1.513 mm at 2.0 ns, 1.420 at 4.5, 1.320 at 5.5 and stays at
1.310 mm (0.845 r₀) from 8.0 to 9.0 ns (1.305); the thermal-band edge would be
~0.06–0.12 mm further in, ~1.19–1.25 mm through the peak. Since the fit mixes the two
bands (2 Ti, 3 Al shots), the implied depth for the x-ray loss is ~0.30–0.36 mm instead
of 0.24.

**What it does** (`lips=computed`, `LipClosure(depth = …)`, the other lip parameters
fitted; coarse; measured backscatter, the uniform cut in parentheses):

| depth (mm) | edge at 5.5 / 8.0 ns (mm) | minimum (at) | upward zero | 8 ns | rms vs Fig. 10 | capsule Tr 8.0 / 8.5 ns (eV) | Dante 1 at 8 ns, initial / open area | LEH / capsule share |
|---|---|---|---|---|---|---|---|---|
| 0.24 (fitted, `lips=computed`) | 1.320 / 1.310 | −0.175 (−0.189) at 5.25 | 6.18 (6.23) | +0.081 (+0.080) | 0.047 (0.043) | 307.1 / 299.3 | 288.2 / 313.5 | 23.5 / 14.0% |
| 0.30 (thermal, Δ 0.06) | 1.265 / 1.250 | −0.170 (−0.184) at 5.25 | 6.17 (6.22) | +0.082 (+0.082) | 0.047 (0.044) | 309.4 / 301.7 | 282.8 / 314.9 | 22.1 / 14.2% |
| 0.36 (thermal, Δ 0.12) | 1.210 / 1.190 | −0.165 (−0.178) at 5.25 | 6.16 (6.21) | +0.084 (+0.083) | 0.048 (0.044) | 311.7 / 304.1 | 277.2 / 316.4 | 20.7 / 14.5% |
| prescribed lips (default) | — | −0.181 (−0.195) at 5.25 | 6.19 (6.24) | +0.080 (+0.080) | 0.047 (0.044) | 306.3 / 298.4 | 289.7 / 312.9 | 24.2 / 13.9% |
| HYDRA / measured | | −0.170 at 5.60 | 6.67 | +0.095 | — | | measured 310.1 | 25.2 / 16.2% |

- **The swing barely moves.** Per 0.06 mm of thermal offset the crossing moves −0.01 ns,
  the minimum +0.005 shallower and the 8 ns value +0.001 to +0.002: a smaller hole adds
  pole drive a little through the whole peak. The thermal band cannot carry any of the
  0.45 ns crossing gap; it moves the crossing the wrong way.
- **The energetics move.** The LEH share falls 1.4 points per 0.06 mm (23.5 → 22.1 →
  20.7%, HYDRA 25.2%), the capsule share rises 0.2–0.3 points (14.0 → 14.5%, HYDRA
  16.2%), capsule Tr rises 2.3 eV per 0.06 mm at 8 ns. Dante 1 over the initial area
  falls 5–6 eV per 0.06 mm (measured 310.1 eV at 8 ns), over the open area it rises
  1.4 eV. Only the hold depth is offset here: the edge in the foot (free expansion,
  1.513 mm at 2 ns) is unchanged, so the foot's swing is unchanged by construction.
- So the thermal band trades the LEH share against the capsule share, in opposite
  directions relative to HYDRA, and it widens the gap between Dante's initial-area
  reading and the measurement. Neither a thermal offset nor the fitted G-LEH edge is
  preferred by these checks; the band difference stays an *L* bracket, and the fitted
  depth is unchanged.

### 3. Published bubble inputs not yet used

**HYBRID-E bubble speed and collision time: still no measurement.** Searches (2026-11-18:
HYBRID-E, 6.4 mm Au-lined DU, N210808, N221204 with bubble, G-LEH, thin-wall, inner-spot
motion) found no HYBRID-E bubble trajectory or spot separation; the inputs are those of
"The P2 swing" (PRE 109 Fig. 1a's tips; the picket fluence; the collision near 6.1 ns in
Fig. 1a). One more basecamp datum: Ralph et al., PoP 28, 072704 (2021) (OSTI 1860800,
**H**) measured the Au bubble on the hohlraum-science platform with the 0.908 mm HDC
capsule (0.3 mg/cc, N190325 and repeats; the basecamp's size, *L*) at 364 km/s averaged from t = 0, and 399 km/s with a Ta₂O₅ liner (~10%
faster). The calibrated model's average from t = 0 on that geometry is 0.32–0.33 mm/ns at
5–6 ns (0.36 mm/ns from 0.55 ns), so Ralph's number points to a ~10% faster bubble
(*L*: the frame times are not in the text); it is the calibration platform, not
HYBRID-E, and the wrong direction for Fig. 10.

**Pak's picket** (`bubble_energy=1.23`: N221204's delivered pulse split by DN24's cone
fraction gives 43.0 kJ of outer power in the first ns after the turn-on, against the
basecamp's ~26 kJ, × 0.73 for split quads; "The P2 swing", not run then): t_c 5.99 ns,
tip 2.01 mm at 6 ns. Crossing 6.10 ns (−0.09; uniform cut 6.17, −0.07), minimum −0.171
(uniform −0.184) at 5.25 ns, rms 0.053 / 0.049: earlier, as expected.

**Izumi 2023's stall and relaunch** (Izumi et al., PoP 30 (2023), doi:10.1063/5.0136145,
OSTI 1971298, **H**): in a low-trough 4-shock CH design (1 TW trough after a high picket,
280 TW peak) the picket-launched tip stalls in the trough and is relaunched at ~6 ns, at
most 300 µm/ns, slowing near the axis; extrapolated ballistically it appears launched
~7 ns late. The trajectory is ballistic for foot-to-peak intensity contrasts below ~15×,
and the 3-shock HDC basecamp (the calibration platform) is in that class. N221204's
delivered pulse (`n221204_pulse()`, split by DN24's cone fraction): trough 28.3 TW total
(24.5 TW outer) at 1.90 ns, below 40 TW for ~1 ns (1.75–2.75 ns), against 433–448 TW
(outer 290–300 TW) in the peak: contrast 16× total, 12× outer, at the criterion's edge,
and 2× below the picket of that shot (55 TW). By the published criterion the bubble is
ballistic; a stall is not excluded.

*No new keyword is needed.* A stall from t_s to t_r with relaunch at the same speed
leaves the tip at v_b (t − t_L − (t_r − t_s)) from t_r on, which is `delay` + (t_r − t_s);
before t_r the two differ only while the tip is shallower than its stall depth (0.40 mm
at t_s = 1.75 ns), where the inner beams lose ≤ 3.3e-9 of their power to the bubble
(`bubble_fractions` on N221204's geometry: the inner beams start to be clipped at
1e-3 at 1.05 mm, 3.5 ns). A different relaunch speed is `speed` with the matching
`delay`. So the existing keywords carry a stall exactly where it matters, and
`src/bubble.jl` is unchanged. The collision time is kept (the waist's ablator–wall
collision does not depend on the outer bubble).

| Run (coarse; measured backscatter / uniform cut) | tip at 6 ns | minimum (at) | upward zero | 8 ns | rms vs Fig. 10 | capsule share |
|---|---|---|---|---|---|---|
| default (delay 0.25 ns) | 1.96 mm | −0.181 (5.25) / −0.195 (5.25) | 6.19 / 6.24 | +0.080 / +0.080 | 0.047 / 0.044 | 13.9 / 14.0% |
| half speed through the trough (delay +0.5 ns) | 1.78 mm | −0.217 (5.25) / −0.233 (5.50) | 6.58 / 6.73 | +0.071 / +0.070 | 0.043 / 0.046 | 14.1 / 14.3% |
| full stall through the trough (delay +1.0 ns, a bound) | 1.60 mm | −0.235 (5.25) / −0.260 (5.50) | 7.22 / 7.27 | +0.048 / +0.048 | 0.055 / 0.061 | 14.3 / 14.5% |
| Pak's picket (`bubble_energy=1.23`) | 2.01 mm | −0.171 (5.25) / −0.184 (5.25) | 6.10 / 6.17 | +0.082 / +0.081 | 0.053 / 0.049 | 13.8 / 13.9% |
| PRE 109 Fig. 10 / Fig. 1a | N210808 1.85 ± 0.1; N221204 ≥ 1.55 | −0.170 (5.60) | 6.67 | +0.095 | — | HYDRA 16.2% |

- **The crossing moves by about the delay of the tip** (+0.39 / +0.49 ns for +0.5 ns,
  +1.03 ns for +1.0 ns) with t_c held at 6.09 ns: the ridge stop alone does not turn the
  swing positive; the bubble's absorption does. A delay of ~0.5 ns, i.e. the tip at half
  speed through N221204's ~1 ns trough, puts the uniform-cut crossing at 6.73 ns against
  Fig. 10's 6.67, with the tip at 1.78 mm at 6 ns (inside N210808's 1.85 ± 0.1 of
  Fig. 1a and N221204's ≥ 1.55).
- **It deepens the minimum** by 0.036–0.038 (−0.233 against Fig. 10's −0.170): more inner
  light reaches the waist through 5–6 ns. The minimum's time moves to 5.50 ns (uniform
  cut; Fig. 10 5.6). Timing and depth do not close together; the depth's other levers
  (the backscatter history, −0.029; the lag, "Computed LEH closure") are separate.
- Capsule Tr rises by ≤ 2.0 eV (+0.5 ns) and ≤ 4.0 eV (+1.0 ns) over 5.5–7.5 ns, Dante 1
  by ≤ 1.3 eV at 8 ns: a later bubble moves less inner power to the outer footprint near
  the LEH.
- **Not adopted** (no default changed): a 0.5 ns delay is the gap Fig. 10 leaves, and
  choosing it would be fitting to the blind check; Izumi 2023's criterion puts N221204
  in the ballistic class, so no published datum supports a stall. Recorded as the size
  of what an unmodeled slow-down in the trough would have to be.

### 4. What drives bubble growth (for item 36)

From `reference/litreview/bubble_drivers.md` (Callahan 2018, Ralph 2018, Izumi 2021,
Izumi 2023, Ralph 2021; **H** unless noted):
- **Measure.** Every published scaling uses the outer cones' *picket fluence* (picket
  energy over the FWHM, net of outer backscatter, per phase-plate spot area, i.e. the
  outer irradiance integrated over the picket, Ralph 2018), not a peak irradiance.
  Izumi 2021's split-quad shot (27% lower wall fluence at the same beam energy, tip
  −120 µm) shows the fluence *on the wall* (spot overlap) counts (*L* for re-pointing:
  no published re-pointing study).
- **Epoch.** The picket, for pulses below ~15× foot-to-peak contrast (the tip then moves
  at constant speed through the rise and the peak, extrapolating back to the outer
  turn-on); the main drive as well in low-trough pulses (Izumi 2023's relaunch).
- **Scaling.** Speed ∝ fluence^0.2 ± 0.03 (Izumi 2021, seven shots); ∝ I^0.36 (Ralph
  2018's model; data fit I^1/3 to I^2/3 with I measured as the picket fluence); bubble
  size ∝ (E/A)^0.5 in Callahan 2018's 39-shot metric (R² 84%; 1/3 and 2/3 give 76 and
  79%). Laser mass ablation and exhaust speed ∝ I^1/3 (Izumi 2023); 10% less ablated
  mass extends inner-beam propagation by ~0.4 ns (Izumi 2023).
- **Against `src/bubble.jl`.** The model's only intensity dependence is the scalar
  `picket_ratio` E (speed ∝ E^0.2, Izumi 2021; collision ∝ E^-0.16, Izumi 2018), set by
  hand; it does not read the computed wall irradiance. It does follow the pointing: the
  bubble plane sits where the 50° axes reach the (moving) wall and the clipping is
  computed from the actual inner beams. On N221204, E 1.1 → 1.23 moves the crossing by
  −0.09 ns (§3).
- **For item 36** (*L*): a ceiling on the peak irradiance over wall elements during the
  peak is not the quantity the bubble data scale with. The supported measure is the
  outer picket fluence on the wall under the outer footprint, with a weak exponent
  (0.2–0.5): a 20% rise in local picket fluence is a ~4% faster tip, ~−0.15 ns in the
  crossing with the collision following E as in the model (scaled from the E = 1.23
  run, −0.09 ns for +12%). Two options: put
  `BubbleAbsorption` in the laser–plasma models of the scenario (it already moves the bubble's
  effect with the pointing) and add a picket-fluence ceiling on the outer footprint, or
  keep a peak-irradiance ceiling as an engineering limit labeled as such (LPI and
  damage thresholds scale with peak intensity; the bubble does not on the published
  data).

### 5. The bubble's speed from the pointing's picket fluence (item 10)

`picket_fluence`, `picket_ratio`, `basecamp_picket_fluence` (`src/picket_fluence.jl`,
`test/picket_fluence.jl`) and `remake(bubble; picket_ratio)` close the link of §4 as an
opt-in: E, `BubbleAbsorption`'s `picket_ratio`, from the outer picket fluence of a
pointing on the wall. *Derived*: a link built on the published definitions and exponents,
not a facility criterion; no default, exponent or calibrated constant changed, and no
new constant was fitted.

**Definition.** F is the deposition of the outer beams (44.5° and 50°) at their picket
energies (pulse integrated over a window, here the first ns after the outer turn-on)
divided by each wall element's area (kJ/mm²; ×1e5 → J/cm²). The summary the ratio reads
is the energy-weighted mean F̄ = ∫F² dA / ∫F dA = E/A_eff, with A_eff = (∫F dA)²/∫F² dA
the footprint's effective area. Which papers' definition (**H** for the definitions,
`bubble_drivers.md` §2; **L** that F̄ is their computed counterpart):

| Source | Fluence as published | F̄ reproduces |
|---|---|---|
| Ralph 2018 (speed ∝ I^0.36) | outer picket energy (FWHM, net of backscatter) over the outer phase-plate spot area | one isolated spot: its energy over its effective area (flat top: E/A exactly) |
| Callahan 2018 (size ∝ (E/A)^0.5) | outer picket energy over the one-side outer spot area, 53 mm² (all of one side's outer beams) | a footprint of many spots: energy over the footprint's effective area |
| Izumi 2021 (speed ∝ E^0.2) | picket fluence relative to the basecamp's; −27% from quad and cone splitting at the same energy | the overlap of spots on the wall: k coincident spots k× one, separated spots 1× |

The peak over elements was not chosen (it is one element and mesh-dependent; the dz −0.5 mm
variant below has a peak ratio 1.126 at h 0.4 mm and 1.143 at h 0.2 mm, where F̄'s ratio
moves 1.1629 → 1.1499), and the mean over the area above half the peak (inherits the peak's
threshold, and is not smooth in the pointing). F̄ is an integral: smooth in the aims
(ForwardDiff through the pointing, checked against central differences to 1e-5), and its
mesh error is O(h²).

**Checks** (`test/picket_fluence.jl`; flat plate, normal incidence, collimated beams,
elements 0.04 mm, 0.06 mm for the pair):
- one spot of energy 3 kJ: F̄ = 2^(−2/n) F₀ with F₀ = E/(π a b Γ(1 + 2/n)): Gaussian
  (a = 0.5 mm) −8.9e-4 relative, the element-average estimate h²/(6a²) being −1.1e-3;
  super-Gaussian (0.6 × 0.4 mm, n 4.5) −1.7e-3; both converge as h² (n = 50/100/200 cells:
  −3.6e-3/−8.9e-4/−2.2e-4 for the Gaussian);
- two Gaussian spots a distance d apart: F̄ = (1 + e^(−d²/2a²)) × one spot's: 2 exactly
  when they coincide, 1.6071 against 1.6065 at d = a, 1.1359 against 1.1353 at d = 2a,
  1.000004 at d = 5a;
- a 50° quad (four beams, `nif_beams`) on the basecamp's cylinder (h 0.2 mm), split
  tangentially by ±s per beam pair (`hybride_mock_pointing`'s rule): F̄ falls to 0.728 of
  the unsplit quad's at s = 0.25 mm, 0.549 at 0.5, 0.521 at 0.75 (pairs 1.5 mm apart,
  toward half), with the energy on the wall unchanged to 3e-4. Izumi 2021's split shot
  lost 27% of its wall fluence; a 0.5 mm separation of the pairs (Kritcher 2021: 450 µm
  on HYBRID-E) gives the same −27% on this geometry (**L**: the split geometry of Izumi's
  shot, N180117, is not published, and it split the cones as well).

**Mesh** (F̄ on the hohlraum only, separate from the radiation mesh; kJ/mm²):

| h (mm) | basecamp, 26 kJ | N221204 mock pointing, 43.04 kJ | E = ratio |
|---|---|---|---|
| 0.4 | 0.5040 | 0.5861 | 1.1629 |
| 0.2 | 0.5204 | 0.5985 | 1.1502 |
| 0.1 | 0.5250 | 0.6023 | 1.1472 |
| h² extrapolation | 0.5265 | 0.6035 | 1.1462 |

F̄ is 1.2% (basecamp) and 0.8% (N221204) low at h 0.2 mm, the ratio 0.35% high; the
ratios between pointings on the same mesh (table below) agree between h 0.2 and 0.1 to
0.1–0.7%. `basecamp_picket_fluence` defaults to h 0.2 mm (2–3 s on 8 threads; the
N221204 operator for 192 beams takes 3 s at h 0.2, 10 s at h 0.1). The coarse radiation
mesh of the benchmark (0.8 mm) is too coarse for the map.

**The reference** (`basecamp_picket_fluence`). E = 1 is where the tip speed was fitted
(Izumi 2021's basecamp, "Hohlraum dynamics calibrated to published data"): 5.75 × 10.13 mm
Au hohlraum, 3.37 mm LEHs, 0.908 mm capsule, 128 outer beams unsplit at the package's
proxy pointing for this hohlraum (z 5.20 / 5.01 mm on the axis, the pointing the opacity
calibration used; the facility's is unpublished, **L**), 26 kJ of outer picket in the
first ns after the turn-on (Izumi 2021 Fig. 3a read by eye, "The P2 swing", **L**). The
picket energy is the least certain input of an absolute E: Young 2020's requested pulse
for N170827, another 5.75 mm HDC shot (`young2020_pulses()`), carries 42.2 kJ of outer
power in the first ns after its 0.25 ns turn-on; if the basecamp's picket were that, every
absolute E would be 0.62 of the values below. Ratios between pointings do not depend on
it.

**The N221204 pointing against the hand-set value.** The delivered pulse split by
DN24's cone fraction (`examples/n221204.jl`) gives 43.04 kJ of outer picket in
0.4–1.4 ns (§3's 43.0), 1.655× the basecamp's 26 kJ. On the mock HYBRID-E pointing
(quads split ±0.5 mm) F̄ gives **E = 1.147** (h 0.1 mm) against the hand-set 1.1 (1.5×
energy by eye × 0.73 for split quads) and Pak's 1.23 (1.69 × 0.73): energy 1.655 × the
larger hohlraum and its unsplit footprint 0.826 (E 1.368 with s = 0) × the mock's split
0.839. The hand-set value is 4% below the computed one, i.e. +0.8% in tip speed.

**Re-pointing the outer cones** (h 0.1 mm; F̄ relative to the mock pointing; energy on
the wall; then the full model, coarse mesh 0.8 / 0.4, measured backscatter, E fixed at
1.1 or following the pointing, `picket_ratio(design, mock; at = 1.1)`, through
`remake(bubble; picket_ratio)` so the collision follows E^-0.16):

| Outer cones (both, mirrored) | wall picket energy (kJ) | F̄ / mock | E linked | E 1.1: min (at) / upward zero / 8 ns | E linked: min / upward zero / 8 ns | crossing, linked − 1.1 |
|---|---|---|---|---|---|---|
| mock (z 5.7 / 5.8, s 0.5) | 43.04 | 1 | 1.1 | −0.181 (5.25) / 6.19 / +0.080 | the same (E = 1.1 exactly) | 0 |
| z −0.5 mm | 43.03 | 0.9998 | 1.0998 | −0.152 (5.00) / 6.14 / +0.063 | identical to 0.0001 | +0.0002 ns |
| z −0.3 mm | 43.04 | 1.0000 | 1.1000 | −0.161 (5.25) / 6.15 / +0.074 | identical | 0.0000 ns |
| z +0.3 mm | 42.91 | 1.0015 | 1.1017 | −0.205 (5.25) / 6.25 / +0.076 | −0.205 / 6.25 / +0.076 | −0.001 ns |
| z +0.5 mm (clips 2.8% of the picket on the LEH) | 41.85 | 1.0097 | 1.1107 | −0.227 (5.25) / 6.42 / +0.067 | −0.226 / 6.41 / +0.067 | −0.013 ns |
| unsplit quads (s 0) | 43.04 | 1.1923 | 1.3115 | −0.177 (5.25) / 6.19 / +0.080 | −0.160 / 6.00 / +0.082 | −0.189 ns |
| s 0.225 (pairs 0.45 mm apart, Kritcher 2021) | 43.04 | 1.0587 | 1.1646 | −0.178 (5.25) / 6.19 / +0.080 | −0.173 / 6.15 / +0.081 | −0.041 ns |
| s 0.75 | 42.78 | 1.0869 | 1.1955 | −0.187 (5.25) / 6.21 / +0.080 | −0.180 / 6.15 / +0.082 | −0.057 ns |
| s 1.0 (not run: clips 8% on the LEH) | 39.58 | 1.1784 | (1.296) | | | |
| mock, absolute E (`basecamp_picket_fluence`, h 0.1) | 43.04 | | 1.1472 | | −0.177 (5.25) / 6.17 / +0.081 | −0.028 ns |
| PRE 109 Fig. 10 | | | | −0.170 (5.60) / 6.67 / +0.095 | | |

- **Moving both outer cones along z barely changes the picket fluence** (F̄ within
  −0.02% to +1% over ±0.5 mm: the two cones move together, so their overlap and the
  quads' splits are unchanged and the incidence changes little), and the bubble link
  moves the crossing by ≤ 0.013 ns. The same re-pointing moves the swing through the
  geometry by −0.05 to +0.23 ns (crossing 6.14–6.42 ns, minimum −0.15 to −0.23): what
  a z re-pointing does to the swing is the deposition's, not the bubble speed's.
- **Overlap is what moves it.** Unsplitting the outer quads raises F̄ 19% and moves the
  crossing −0.19 ns through the bubble only (−0.01 ns through the geometry only); a 0.45 mm
  split +6% (−0.04 ns); s 0.75 +9% (−0.06 ns: the split pairs begin to land on the
  neighboring quads' spots, so F̄ rises again past s ≈ 0.5, and at s 1.0 the beams clip
  8% on the entrance hole). Per unit of ln E the crossing moves −0.7 to −1.1 ns
  (−0.12 to −0.20 ns for +20% in F̄, against §4's −0.15 ns estimate); the minimum rises
  by 0.005–0.017 and the 8 ns value by ≤ 0.002.
- **The peak irradiance would have told a different story.** Over the same variants the
  peak element fluence moves ≤ 0.02% with z (h 0.1 mm) but +39% without the split
  (1.30 against 0.94 kJ/mm²), +19% at s 0.225 and +20% at s 0.75, i.e. 2–3× the
  mean's relative change: a ceiling on the peak follows the overlap in direction, not in
  size.
- **The computed absolute E** (1.147) moves the crossing −0.03 ns from the hand-set
  1.1; Fig. 10's crossing stays 0.5 ns later. The link cannot close the gap (it moves
  E up, not down, on this pointing), and nothing here was fitted to Fig. 10.

Confidence **L**: the exponents (E^0.2, E^-0.16) are published for pickets and splits on
one platform; applying them to a fluence changed by re-pointing at fixed energy has no
published test (Izumi 2021's split shot is the nearest, and it also split the cones);
the pointing is the mock HYBRID-E rule; the absolute E rests on a proxy basecamp pointing
and a picket energy read by eye (above). The relative numbers (F̄ between pointings on
one mesh) are **derived**, converged to < 1%. Not adopted: the example keeps the
hand-set 1.1 (`bubble_energy`); adopting the link, absolute or relative, is the user's
decision.

**The picket ceiling, the linked bubble and the prediction** (later on 2026-11-18;
`test/picket_fluence.jl`). For item 36, a ceiling can hold the *maximum laser irradiance
at the picket* (not at peak power), and the bubble model depends on the pointing. Three opt-in
pieces, *derived* (no default, exponent or calibrated constant changed; nothing fitted):
- `picket_irradiance(ev, names...; pulses, window | power, groups, measure)` and
  `picket_ceiling(reference, names...; ...)`: the irradiance during the picket, each
  beam at its mean power over the picket window (or a given picket power), the outer
  cones by default, deposited by the scenario's operator with the setup beams and
  without the scenario's laser–plasma model (set for the time of that model). Its ratios are
  the picket fluence's. `measure = :peak` (the user's quantity; the 64-norm stand-in with
  the exact peak held, `exact = true` by default) or `:weighted` (F̄, what the bubble reads; named `:mean` until 2026-11-18).
- `PicketLinkedBubble(bubble, target, reference; pulses, window)`: `BubbleAbsorption`
  with E = `bubble.picket_ratio` × F̄(beams)/F̄(reference) recomputed from the beams of
  every evaluation (two picket depositions per evaluation), so that `evaluate`, mode
  gates, objectives and `drive_history` see the bubble a re-pointing grows; at the
  reference it is exactly `bubble` (`picket_ratio` now forms `at × (F̄/F̄_ref)`, `at`
  exactly at the reference: a change of rounding only). The per-beam sensitivities
  (`mode_sensitivity`) deposit beams one at a time and refuse it (`linked_bubble`
  resolves it for given beams).
- `bubble_prediction(model, design, reference; history, fixed)`: the peak and mean
  picket ratios, E, the tip-speed ratio, the collision times and, with a drive-history
  function, P2/P0 of both pointings with the swing's minimum and upward zero crossing,
  split with `fixed = true` into the change through the deposition (E held) and through
  the bubble.

Checks: the values against `picket_fluence` to 1e-12; gradients of both ceilings and of
an evaluation through the linked bubble against central differences to 1e-5; one-
parameter constrained runs (the 50° cone's z pulled toward the waist on a 0.45 mm
hohlraum) end at the bisection root of the held quantity to 1e-5 mm with `:weighted` and with
the peak's stand-in (`exact = false`); with the exact peak the run ends 0.4% below the
limit, the stand-in running above the peak near that limit and the working limit only
being lowered (the same machinery as `irradiance_ceiling(...; exact = true)`). The linked
bubble equals `remake(bubble; picket_ratio)` by hand to 1e-12, and a drive history with
it equals that of the resolved bubble exactly.

*Inference (2026-11-18, later).* `BubbleAbsorption`'s `apply_lpi`, `lpi_deposit` and
`bubble_fractions` formed their number type by splatting over the beams in `promote_type`
and inferred abstract containers; they now dispatch on the beams' type
(`AbstractVector{Beam{S}}`; a vector of mixed types is converted to one type first, which
also fixes that conversion for beams whose aim and power differ in type). They infer
concretely on Float64 and on the optimizer's duals, for the bubble and the linked bubble
(`test/inference.jl` runs `@inferred`, and JET from Julia 1.11; the clipping is also checked
on 1.10). Results are unchanged for an evaluation with the bubble at 6 ns (Float64, and
12-partial duals' values and partials) and the N221204 coarse CSV, against the base commit.
What it bought is the guard, not time: one `evaluate` at 6 ns on the inference fixture's 48
quads (one thread, best of 10) 23.6 → 23.1 ms (22.7 ms without the bubble), with duals 44.4
→ 44.2 ms; `apply_lpi` alone 0.57 → 0.56 ms, its allocations 52 → 46 kB (Float64) and 123 →
101 kB (duals). The per-beam iris integrals were already behind a function barrier.

**The benchmark's table, linked column, through `bubble_prediction`** (coarse mesh, full
model, measured backscatter; F̄ and the peak on the h 0.1 map; the reference is the mock
pointing at E = 1.1, minimum −0.181 at 5.25 ns, upward zero 6.194 ns):

| Outer cones | F̄ / mock | peak / mock | E | tip speed | min (at) / upward zero / 8 ns | shift: min / zero |
|---|---|---|---|---|---|---|
| z −0.5 mm | 0.9998 | 0.9999 | 1.0998 | ×1.0000 | −0.152 (5.00) / 6.143 / +0.063 | +0.029 / −0.051 ns |
| z −0.3 mm | 1.0000 | 0.9999 | 1.1000 | ×1.0000 | −0.161 (5.25) / 6.154 / +0.074 | +0.020 / −0.040 ns |
| z +0.3 mm | 1.0015 | 1.0000 | 1.1017 | ×1.0003 | −0.205 (5.25) / 6.248 / +0.076 | −0.024 / +0.054 ns |
| z +0.5 mm | 1.0097 | 1.0000 | 1.1107 | ×1.0019 | −0.226 (5.25) / 6.406 / +0.067 | −0.045 / +0.212 ns |
| unsplit (s 0) | 1.1922 | 1.3913 | 1.3115 | ×1.0358 | −0.160 (5.25) / 5.996 / +0.082 | +0.021 / −0.198 ns |
| s 0.225 | 1.0587 | 1.1879 | 1.1646 | ×1.0115 | −0.173 (5.25) / 6.147 / +0.081 | +0.008 / −0.047 ns |
| s 0.75 | 1.0869 | 1.1952 | 1.1955 | ×1.0168 | −0.180 (5.25) / 6.149 / +0.081 | +0.001 / −0.045 ns |

- **Reproduced**: every E, minimum, crossing and 8 ns value of the linked column above
  (the earlier sweep set E by hand from the same map), to the digits printed there and
  to 1e-5 in the saved values; the s 0.75 row's 8 ns value is +0.0815, i.e. +0.081 (the
  table above prints +0.082). The shift columns include the deposition's change, which
  for a z re-pointing is nearly all of it (§5 above).
- **The peak does not bound the mean.** Moving the outer cones up by 0.5 mm leaves the
  picket's peak element unchanged (1.0000) and raises F̄ by 1% (with 2.8% of the
  picket clipped on the entrance hole; the causes were not separated); splitting changes the peak 2–3 times as much as
  F̄. A ceiling at the reference's peak holds the overlap of the spots, the main lever
  on F̄ here, but a design can grow its bubble by ~1% in F̄ (0.2% in tip speed) under
  it. The bubble's prediction reads F̄; the peak is the user's limit.

**The dropped-bundle tutorial's design, given a pulse** (scratch; the tutorial's `limited`
run reproduced on the mesh and options of the tutorial: 997 evaluations, ending at the box,
under its peak-power ceiling with `exact = false`). Its scenario has no pulse; Young et al.
2020's requested N170827 pulse (`young2020_pulses()`, a 5.75 mm HDC hohlraum like the
tutorial's) per quad, the picket the first ns after the outer turn-on at 0.25 ns,
`BubbleAbsorption(radius = 2.875, turn_on = 0.25, capsule_radius = 0.9)` at E = 1 for the 48
quads. On the scenario's mesh, freeing bundle 11 leaves the picket's peak (×1.0000) and
lowers F̄ to ×0.9865 (its outer quads are gone); the re-pointed design raises the picket's
peak to ×1.0110 (its peak-power irradiance ×1.0017) and F̄ to ×0.9939. On a 0.2 mm map the
design's F̄ is ×0.9934 and its peak ×0.9983 of the 48 quads': the peak's ratio depends on
the mesh by more than the change in the ratio itself. The predicted tip speed is ×0.9987,
and the collision +0.006 ns. A drive history on the tutorial's static model (constant albedo
0.85, no wall motion, 1–8 ns): the upward zero of P2/P0 moves +0.153 ns (6.176 → 6.328 ns),
of which +0.144 ns through the deposition and +0.009 ns through the bubble; the minimum
(−0.136 at 4.25 ns) moves by −0.001. The static model is a proxy for the swing's timing (no
moving wall, no closing holes, no CBET); the split between the two causes is the result.

Confidence **L** for the link itself (above); the picket powers of a design without a
separate pulse are an assumption to state with each use.

### What remains

- A HYBRID-E bubble-tip or inner-spot history (unchanged: the one datum that separates
  the picket, a trough slow-down and the collision).
- A published thermal-band (~0.9 keV) LEH radius, or the warm lip's opacity, to replace
  the 0–0.13 mm bracket of §2.
- The foot's +0.03–0.05 over 3–4 ns (mock pointing, DN24's foot cone fraction).
- §5's link: whether the example reads E from the pointing (a decision), and a published
  bubble speed at fixed picket energy with a different spot overlap or phase plate (the
  datum that would test it).

## Backed windows: what delays the emergent flux, and eq. 3 (2026-11-18) *derived*

> **Superseded in part (2026-12-22).** Every 1-D onset, emergence, and transmitted energy
> of this section used a flux limiter four times too strict. The corrected emergence of the
> published case is 6.61 ns (drive ×1) and 6.99 ns (×0.95) on the substitute drive, and
> 7.03 ns on the incident temperature published for the windows, against 7.5 ns measured.
> The corrected numbers are in
> `energetics_n221204.md`, "The ablating wall: flux limiter, corona, and release". Items 1,
> 5, and 6 stand.

ROADMAP item 28. `HeatFront` puts a 2.5 µm gold window through at 4.6–4.9 ns on an
ignition-scale drive; the window-emergent flux that Lester et al. (Phys. Rev. E 114,
L023201 (2026)) extracted from Dante 2 has its leading edge at 7.5 ns. Sources, what was
read and at what confidence: `reference/litreview/window_burnthrough.md`. Calculations:
`examples/tamped_foil.jl` (`nova`, `table [scale]`) and the closed-form testset "window
modes against the closed form" in `test/windows.jl`. Nothing below is fitted to the
7.5 ns edge except the two calibrations labeled as such; the backing's burn rates are
fitted to Olson et al.'s burnthrough measurements (SAND2007-7414C), an independent data
set. Confidence: **H** primary text, **H-img** read from a figure, **L** derived here.

### What the 7.5 ns measures **H**
- The windows are 2.5–3.6 µm of gold (2.5 µm on the two-window ignition shot in the
  Letter; Haines et al., Phys. Plasmas 33, 112712 (2026), Sec. VII, give "≈ 3 µm" for
  the same shot) backed by 35 µm of EPON at 1.185 g/cm³ (4.15 mg/cm², about the gold's
  4.83 mg/cm² at 2.5 µm). The backing was chosen to hold the membrane in place.
- The leading edge is the first emergence, seen from outside through gold and backing,
  of a background-subtracted difference signal; it is near zero to about 7 ns.

### The account
1. **Holding the gold dense does not delay its front.** In mass coordinates the diffusion
   flux depends on density only through κ(ρ)e(ρ) ∝ ρ^0.06 (Hammer & Rosen's fits), so a
   static front heats m ∝ ρ^−0.03 (*L*). The 1-D foil of `examples/tamped_foil.jl` (Hammer &
   Rosen gold, flux-limited diffusion, the backing as a radiatively inert ideal gas of its
   areal mass) on Nova's drive: transmission onset (1%) of the backed foil 0.03–0.07 ns
   *earlier* than the bare one, its rear gold at 0.8–1.1 g/cm³ against 0.30–0.35 bare (the
   backing holds it near the 1 g/cm³ the Letter assumes). Against Nova's measured
   half-signal times the 1-D onset is 0.04–0.23 ns late (bare), `HeatFront` 0.09–0.23 ns
   early. The result is converged: doubling the zones or halving the step moves the onset
   and the emergence by ≤ 0.01 ns; the backing's γ (1.4–3) by ≤ 0.005 ns.
2. **The leading edge is the backing's burnthrough.** Cold epoxy of 4.15 mg/cm² is opaque
   below ~2 keV (τ ≈ 10 at 1 keV). The flux the gold transmits burns it through at the
   measured low-Z rate ṁ = A (F/σ(200 eV)⁴)^(3/4); A = 4.8 mg/cm²/ns for an epoxy
   (Olson's polyimide, the closest CHNO polymer measured), 5.9 for Be, ×0.7–1.3 for the
   scatter and the material (**H-img**, fits **L**). After the gold's 1-D onset the burn
   takes 1.8–2.4 ns for 35 µm of epoxy and 2.7–3.3 ns for 50 µm of Be (1.5–3 µm of gold,
   table below): it is most of the delay.
3. **Prediction for the published case** (1-D gold plus the backing at Olson's rate, no
   parameter set from the 7.5 ns): on the public drive below, 2.5 µm with 35 µm of epoxy
   emerges at 7.00 ns (6.68–7.51 for A ×1.3–×0.7); with the drive ×0.95 (the waist
   wall's incident temperature a few percent below Dante's, the scale at which the bare
   front lands at the 4.8 ns the roadmap quotes) at 7.41 ns (7.06–7.97). For ≈ 3 µm
   (Haines 2026) 7.41 and 7.86 ns. Measured 7.5: the account reproduces the edge within
   its uncertainty, which is dominated by A (±0.4 ns), the drive (±0.4 ns) and the
   thickness (2.5 or 3 µm, +0.4 ns).
4. **The front-plus-backing estimate from `BurnthroughAlbedo` is about 1 ns early**
   (6.24 and 6.60 ns): its transition gives the gold its full gray transmission 0.4 ns
   after the front. In 1-D the transmission starts 0.6 ns after `HeatFront`'s arrival on
   this drive (0.2–0.45 ns on Nova's) and rises slowly: for 2.5 µm 0.04 at +0.65 ns,
   0.08 at +0.9, 0.11 at +1.4, 0.12–0.16 to the end of the peak, against 0.17–0.22 for
   `RosselandTransmission`; the energy transmitted 4–9 ns is 0.62 of the transition's
   with `RosselandTransmission` (2.0 and 2.5 µm; 0.49–0.54 of the constant default's,
   1.5–3 µm: "A diffusion transmission for burned-through windows (2026-11-18)"). The Letter's extracted window flux, about 1.3 TW/sr near 8.5–9 ns
   (**H-img**), is 0.18 of a 2 mm Lambertian disk at Dante's ~305 eV seen from Dante 2's
   angle (*L*; the Letter notes its solid-angle calibration is pending), between the two.
5. **For the hohlraum the backing changes nothing to first order.** Until the backing
   burns through, it absorbs what the gold transmits; that flux is lost to the hohlraum
   either way (what the hot backing returns through the gold is of order f² α_b ≲ 1% of
   the incident flux, *L*). The window's loss starts at the *gold's* burnthrough, not at
   the emergence. Both calibrations of the heat front to the 7.5 ns edge therefore start
   the loss too late: for 2 µm at 6.6–6.9 ns, 2.4–2.9 ns after `HeatFront`'s arrival
   (3.9–4.2 ns) and 1.6–2.1 ns after the 1-D onset (4.7–5.0 ns).
6. A tamped-foil term in `BurnthroughAlbedo` is not supported: the gold's front is not
   delayed by the backing, and the albedo does not depend on the backing. What the
   backing delays is the outside signal. The open question for the albedo is the
   transition's onset and rise under a NIF drive (item 4), whose `width` (0.4 ns) is
   calibrated on bare Nova foils at 260 eV; not changed here.

### Table: public ignition-scale drive
N221204's Dante 1 from 3.3 ns (Pak 2024 Fig. 1), before that N210601's (Zylstra 2022
Fig. 2) ×0.958 to join it, a linear rise over 0.2–0.8 ns (143, 203, 263, 283, 302,
311 eV at 2.5, 4.5, 5.5, 6.5, 7.5, 8.5 ns). Times in ns. Calibrations fitted on this
drive to 2.5 µm through at 7.5 ns: coefficient ×0.393, offset +2.89 ns (×0.434, +2.62 ns
on the drive ×0.95). "Front + backing": `HeatFront`, `BurnthroughAlbedo`'s transition and
`RosselandTransmission` drive the backing. "> 9": not through by the end of the run.

| Au (µm) | backing | `HeatFront` | coefficient cal. | offset cal. | 1-D onset | front + backing | 1-D emergence (A ×1.3–×0.7) |
|---|---|---|---|---|---|---|---|
| 1.5 | epoxy 35 µm | 2.84 | 5.67 | 5.73 | 3.71 | 5.52 | 6.14 (5.87–6.61) |
| 1.5 | Be 50 µm | 2.84 | 5.67 | 5.73 | 3.69 | 6.22 | 7.00 (6.58–7.67) |
| 2.0 | epoxy 35 µm | 3.87 | 6.57 | 6.76 | 4.67 | 5.87 | 6.57 (6.28–7.07) |
| 2.0 | Be 50 µm | 3.87 | 6.57 | 6.76 | 4.64 | 6.64 | 7.48 (7.05–8.18) |
| 2.5 | epoxy 35 µm | 4.61 | 7.50 | 7.50 | 5.21 | 6.24 | 7.00 (6.68–7.51) |
| 2.5 | Be 50 µm | 4.61 | 7.50 | 7.50 | 5.19 | 7.05 | 7.93 (7.48–8.66) |
| 3.0 | epoxy 35 µm | 5.08 | 8.42 | 7.97 | 5.60 | 6.62 | 7.41 (7.09–7.93) |
| 3.0 | Be 50 µm | 5.08 | 8.42 | 7.97 | 5.58 | 7.46 | 8.36 (7.90–> 9) |

Drive ×0.95: `HeatFront` 3.19, 4.22, 4.88, 5.32 ns; 1-D emergence with epoxy 6.46, 6.94,
7.41, 7.86 ns and with Be 7.41, 7.94, 8.43, 8.95 ns (1.5–3.0 µm); the calibrations' times
are those above to 0.1 ns (the coefficient calibration's exactly: a scaled drive scales
the drive integral, which the fitted coefficient absorbs).

**What separates the calibrations.** Neither depends on the backing; the 1-D emergence
does (50 µm of Be through 0.9–1.0 ns later than 35 µm of epoxy). Across thickness the
coefficient calibration spreads 2–3 µm by 1.85 ns, the offset by 1.2 ns, the 1-D
emergence by 0.85 ns. The decisive measurement is the emergence through windows of the
same gold with another backing (or none), then another gold thickness with the same
backing; a window shot's Dante with the backing's areal mass varied separates the
backing's burn from the gold's front directly.

### Eq. 3 in the convention of the Letter
Eq. 3 of the Letter, ΔP₂/P₀ ≈ (2.5 n A S₂/4πr²)(Δα/α)(F/(F + 1)), is the axial Legendre
moment of n small windows at 90° from the hohlraum axis: a_l/a₀ = −(2l + 1) P_l(cos θ_w)
(nΩ/4π) S_l f w, with Ω = A/r² the window's solid angle from the capsule, Δα/α = −f, S_l
the hohlraum's smoothing of mode l at the capsule and w = F/(F + 1) the re-emitted share
of the wall's radiance (*L*, derivation in the litreview §5). The 2.5 is 5 |P₂(0)|: as
printed the formula carries the sign of Δα/α, so its "−0.9%" is a magnitude. The
deficit on the waist is a **positive** P₂ of the drive about the hohlraum axis (more flux
at the poles), which pushes a prolate core rounder, as the Letter observed. In Briareus
terms the quantity is a₂/a₀ = √5 c₂₀/c₀₀ (real orthonormal Y_lm, `ylm_weights`). Two
windows at 90° are not axisymmetric about the hohlraum axis: c₂,±₂ carries three
quarters of the l = 2 power, and about the window axis the same pattern is a₂/a₀ =
−2 × (eq. 3's), the drive deficit along the window axis that the neutron image's
elongation along it reflects.

Closed-form check (`test/windows.jl`, "window modes against the closed form"): a sphere
of radius 3 mm with a uniform source, two windows of transmission 0.3 and 20° half-angle
at (90°, 150°) and (90°, 330°), a 0.6 mm absorbing capsule. Briareus's c₂₀/c₀₀ is within
1% and c₂,±₂/c₀₀ within 3–4.5% of the first-order closed form (window facets' exact
solid angles, S₂(x) from the capsule's cosine kernel, w from the sphere's energy
balance), converged over meshes 30 × 60 to 60 × 120; the residual in m = ±2 is the
capsule's shadow in the wall-to-wall exchange (order x² = 4%), which the closed form
leaves out. The m = ±2 share of the l = 2 power matches the closed form's 0.75 to 3%.

Public mock-up (scratch run): the HYBRID-E-scale hohlraum of `examples/n221204.jl`
(11.24 × 6.4 mm, 3.1 mm LEHs, 1.135 mm capsule, h = 0.25, capsule_h = 0.12),
`hybride_mock_pointing(nif_beams())`, a constant wall albedo α and conversion 0.8, two
2 mm windows at (90°, 150°) and (90°, 330°) burned through with eq. 1–2's transmission
for 2.5 µm (f = 0.235, albedo α(1 − f)), against the same hohlraum without windows:

| α | drive | c₂₀/c₀₀ | c₂,₂/c₀₀, c₂,−₂/c₀₀ | a₂/a₀ hohlraum axis | a₂/a₀ window axis | δ₂, δ₄ | w | eq. 3 with S₂(sphere), w | eq. 3's S₂ w |
|---|---|---|---|---|---|---|---|---|---|
| 0.88 | 0.976 | +0.467% | −0.397, +0.683% | +1.04% | −2.05% | 2.05, 0.56% | 0.754 | +1.20% | 0.363 |
| 0.80 | 0.983 | +0.413% | −0.361, +0.622% | +0.92% | −1.86% | 1.86, 0.51% | 0.674 | +1.07% | 0.322 |

(w: one minus the capsule flux with every albedo zero, i.e. the spots' direct share, over
the full flux. S₂ = 0.555 for a sphere at the capsule-to-wall ratio 0.355. "eq. 3's
S₂ w": the product that reproduces Briareus's a₂.) The Letter's −0.9% implies S₂ w =
0.313. **Once the sign and the axis are matched, Briareus and eq. 3 agree: +0.92 to
+1.04% against 0.9% (2–16% apart, α 0.80–0.88).** A sphere's S₂ overstates the
cylinder's by 13–14% (eq. 3 with the sphere's S₂ and Briareus's w is 1.07–1.20%); an
open hole (f = 1) gives the same ratios (the response is linear in f; a₂ 3.99–4.52%).
Scaled to 2 µm (f = 0.286) the mock-up's δ₂ is 2.5%.

The core-shape comparison is no check of this size. Haines et al. (Phys. Plasmas 33,
112712 (2026), Fig. 9; section "Drive asymmetry inferred from post-shot capsule
simulations: Haines 2026" above) put the applied flux P₂/P₀ that
reproduces each shot's neutron image at −0.024 for the reference shot, +0.003 for the
window shot and +0.022 for a nominal no-window repeat (negative: prolate in their
convention; assumed a Legendre ratio, √5 c₂₀/c₀₀): the scatter between nominal repeats
(0.046) exceeds the windows' +0.01, though the window shot's offset from the reference
has the sign above. The Letter's neutron M2/M0 along the window axis is likewise a check
only; nothing here is fitted to it.

With the 1-D foil's slower transmission (item 4 of the account above: 0.62 of the
transition's transmitted energy over 4–9 ns with `RosselandTransmission`, about half the
constant default's) the time-averaged window signal would be
about half of the static numbers here (which use the constant 0.235); that is a statement about the transition, not
about eq. 3.

## The published picket fluence, the trough and the inner-beam corridor (2026-11-18) *derived*

ROADMAP items 36 (constrained re-pointing) and 10 (the bubble). A constraint can hold the
outer cones' picket fluence as the published bubble scalings define it, an
energy over a fixed spot area; holding the energy-weighted F̄ = ∫F² dA/∫F dA of "The
swing and the bubble without new data" §5 instead penalizes uneven per-quad
picket powers and costs picket drive (§ 4 below). This
section records the definitions from the papers, the quantities added for them, what
the two summaries do on public cases, and what the bubble link would give if it read the
published one. No default, exponent or calibrated constant changed; nothing was fitted;
PRE 109 Fig. 10 is a blind check only. Confidence: **H** primary text read (Izumi 2021
and 2023 reread today from OSTI 1773252 and 1971298), **L** ours.

### 1. The published quantity

| Source | What is divided by what | Where |
|---|---|---|
| Callahan et al., PoP 25, 056305 (2018) | outer picket energy over the one-side outer spot area, 53 mm² (Table I's 60 kJ design: √(60/(53 × 0.45)) = 1.586, the outer energy of both sides over one side's area, **L** on "both sides") | Eqs. 2–4, Table I (`hohlraum_dynamics.md` §1), **H** |
| Ralph et al., PoP 25, 082701 (2018) | outer picket energy over its FWHM, net of backscatter, over the outer phase-plate spot area | absorption metric, **H** |
| Izumi et al., PoP 28, 022706 (2021) | the outer picket fluence averaged over the wall, over the first ns (Sec. III, defining the FoM); the picket as the initial ~1 ns (Sec. II) | **H** |

- **Fixed area, with one exception.** Callahan's and Ralph's areas are the phase plates'
  nominal spots, fixed for a pointing family; their ratio between two designs is the ratio
  of the outer picket energies. Izumi 2021 counts its cone- and quad-split shots as a 27%
  lower overlapped outer-cone fluence on the wall at the same energy (Sec. III B and Fig.
  8a, with the tip at −120 ± 30 µm), i.e. a larger footprint, and reduces it to 20 ± 3% for
  the best P2 fit (Sec. III A, Fig. 5b). The same paper argues for an average over the
  azimuthal structure: the 50° spots are 24% more intense (smaller spots), but by the time
  the bubble clips the inner beams it has converged 2–3× and the inner quads overlap around
  the azimuth, so an average intensity is the appropriate measure (Sec. III B, **H**). So
  the published quantity holds the energy over a fixed area and treats a split of the quads
  as a change of area; it does not resolve spikes.
- **In Briareus terms** (`picket_irradiance(...; measure = :average)`, **L** for each
  choice): the outer beams' power *absorbed on the named parts* (the wall), over a fixed
  `area`. Light clipped on the entrance holes' outside, landing on the capsule or the LEH
  hardware, or leaving the target does not ablate the wall under the outer spots, so it
  is not counted; the papers count delivered energy, and on their shots clipping in the
  picket is small, so they do not separate the two. *Net of backscatter*: the powers as
  given are taken as net (`pulses`/`power` net of the measured picket backscatter), or
  `lpi = true` deposits the evaluation's effective beams, after the scenario's
  laser–plasma model at the time of that scenario (a `Backscatter`, a transfer). The default
  `area` is Callahan's 53 mm², so that the irradiance × the picket's length (ns) is his E/A
  in kJ/mm²; a ratio to a reference does not depend on it. On the N221204 mock pointing (h
  0.1 map) the 43.04 kJ of outer picket absorbed on the wall give 0.812 kJ/mm² over 53 mm²
  (60 kJ and 1.13 kJ/mm² in Callahan's Table I design), against F̄ 0.602 kJ/mm².
- `picket_ceiling(...; measure = :average)` holds it against a reference
  (`:picket_average`), in any phase whose powers the evaluation or the keywords give
  (picket, trough, second step). It is linear in the powers and moves with the pointing only
  through clipping and the power deposited off the wall: at fixed powers it is flat until
  the outer spots reach the entrance holes (the 1-parameter test: flat over the 50° cone's z
  4.6–5.4 mm, −1% at 5.8, −7% at 6.0, −18% at 6.2 on the 0.45 mm test hohlraum).

### 2. The exponents and the size of a 10% change

- **Core P2 against fluence: P2 shift ∝ F^0.5.** Callahan 2018: R_bub ∝ √(E/(A ρ_fill)) τ/R
  (Eq. 2), P2 ∝ −R_bub r_cap/R (Eq. 3), zero at the metric 1.2 for CF 33% (Eq. 4); 39
  shots, σ 8 µm, the stated goal ±5 µm (**H**). Izumi 2021 restates it as
  P2 − 270(CF − 0.333) = 85(1.2 − FoM) µm (Eq. 1) and keeps the square root by building
  its new FoM as x_bub^2.5 with x_bub ∝ E^0.2, FoM ∝ E^0.5 (Eq. 5, Sec. III B), slope
  −115 µm per unit FoM over its seven shots (Fig. 5b; −100 in Fig. 5a, **H**).
- **Bubble position ∝ F^0.2.** Izumi 2021 Fig. 8a (Sec. III B): 1.5× picket +160 µm
  (+9 ± 1.5% at x̄ ≈ 1.8 mm) gives E^0.2±0.03; the split shots' −27% fluence −120 ± 30 µm
  (−6 ± 1.5%) E^0.2±0.05; fill ρ₀^−0.2±0.03 (**H**). Ralph 2018's speed ∝ I^0.36 (data
  fit I^1/3–I^2/3) and Izumi 2023's ablation rate ∝ I^1/3 are the alternatives (§4 of the
  bubble section).
- **Per +10% of fluence** (**L**, from the published slopes at the P2 = 0 point,
  FoM ≈ 1.2): 85 × 1.2 × (√1.1 − 1) = −5.0 µm (Eq. 1); −6.7 µm with Fig. 5b's −115 (its
  redefined FoM's value at P2 = 0 is not given); Izumi 2018's measured 1.5× picket (−21 to
  −24 µm core P2, "Callahan 2018 and Izumi 2018" above) scaled as √: −4.6 to −5.2 µm. The
  user read −4 to −7 µm per +10% from the papers' figures (2026-11-18; read from
  figures, not tabulated): consistent. Against tolerances: Callahan's ±5 µm goal
  (once attributed to Izumi; Izumi 2021's text states none, **H** for the
  search), and Kritcher 2024's −5 µm of P2 ≈ 1.9× yield on N230729 (`asymmetry_transfer.md`).
  So +10% of outer picket fluence is about one tolerance of core P2.

### 3. The trough and the corridor (Izumi et al., PoP 30, 032706 (2023), **H**)

- **The trough counts.** A sufficiently low trough lessens bubble growth by starving the
  bubble of ablated mass (Sec. II); on the 4-shock CH design the picket-launched bubble
  stalls in a 1 TW trough and is relaunched near 6 ns (Sec. III B, Fig. 9b); ballistic
  growth from the picket holds for < 15× foot-to-peak contrast. So the drive that grows
  the bubble includes the trough and the next step when they differ between designs.
  `picket_irradiance`/`picket_ceiling` take any phase's powers.
- **Spikes in line with the 23.5° beams.** With azimuthal beam phasing (half the 50°
  quads on early, at 4× power) the 50° bubble's 8-fold pattern became 4-fold, its tips
  within 5.6° of the 23.5° beams (Sec. III C, Fig. 10c); the spike regions advanced 300 µm
  and the troughs fell 500 µm behind (Fig. 9b); the 23.5° beams' thin-wall signal fell
  and the core went from a2 −17 ± 3 µm to −28 ± 3 µm (Sec. III D, Fig. 11), which the paper
  attributes to the 23.5° beams absorbed at the bubble tips. The same section's
  ablation argument (mass ∝ I^1/3, so concentrating the 50° power on half the quads
  lowers the foot's ablated mass by 2^(−2/3) at fixed energy, Sec. II) shows that
  concentration does not grow the bubble as a whole; it grows it *where* the power is.
- **Consequence for the two summaries** (**L**). F̄ rises with concentration (overlap or
  uneven powers) everywhere on the wall; the fixed-area energy ignores it; neither
  locates it. A spike matters where an inner beam passes. Hence the corridor: the outer
  irradiance near the inner centerlines, `measure = :corridor`, and the hottest
  elements with their distance from the nearest inner centerline,
  `picket_hot_elements`.
- **The corridor's form.** Mean outer irradiance ∫w I dA/∫w dA over the named parts, w the
  union over inner beams (with power) of a quintic smoothstep in the 3-D distance from the
  element centroid to the beam's centerline (aim, direction): 1 within `corridor − edge/2`,
  0 beyond `corridor + edge/2`. Chosen over membership fixed at the reference because the
  inner beams move with the design, and the quantity is meant to follow them; the smooth edge keeps it C² in their aims (a
  hard 1.3 mm membership jumps as centroids cross it). Elements beyond every edge are
  skipped exactly (the step is flat there). Defaults: `corridor = 1.3` mm, the user's
  choice (an engineering default, not published: Izumi 2021's 1.3 mm is the distance from
  the wall to the inner beams' outer edge at the bubble's z, Sec. III B, a different
  quantity), `edge = 0.3` mm (wider than an element of a 0.2 mm map; on the 0.45 mm test
  hohlraum the 0.3 mm edge gives a mean 0.7% below the hard 1.3 mm mean, and 0.1 mm a mean
  0.13% below). Checks (`test/picket_fluence.jl`): against the hard mean by hand where no
  centroid lies on the edge (1e-12), the weight against the smoothstep union by hand,
  gradients against central differences, a one-parameter run ending at the bisection root.

### 4. Published against energy-weighted on public cases

Ratios to the reference pointing on the same map; outer cones only; `measure_a.jl`
(scratch). N221204: the mock HYBRID-E pointing, 43.04 kJ of outer picket equally per
beam, h 0.1 map. Tutorial: the dropped-bundle tutorial's 48 quads in the 5.75 mm
hohlraum, Young 2020's requested picket (0.25–1.25 ns, 1.318 TW per outer quad), h 0.2
map. "Uneven": per-quad log-normal picket scales of the outer quads (seed 1), mean 1.

| Case | published (`:average`) | energy-weighted F̄ | peak | corridor (1.3 mm) |
|---|---|---|---|---|
| N221204, outer cones z −0.5 / −0.3 mm | 0.9998 / 1.0000 | 0.9998 / 1.0000 | 0.9999 / 0.9999 | 1.2045 / 1.1340 |
| N221204, z +0.3 / +0.5 mm | 0.9972 / 0.9724 | 1.0015 / 1.0097 | 1.0000 / 1.0000 | 0.8598 / 0.7612 |
| N221204, unsplit quads (s 0) | 1.0000 | 1.1922 | 1.3913 | 1.0213 |
| N221204, s 0.225 / 0.75 | 1.0000 / 0.9941 | 1.0587 / 1.0869 | 1.1879 / 1.1952 | 1.0140 / 0.9745 |
| N221204, uneven rms 0.1 / 0.2 / 0.3 / 0.5 | 1.0000 | 1.0115 / 1.0499 / 1.1186 / 1.3634 | 1.27 / 1.58 / 1.93 / 2.76 | 1.004 / 1.007 / 1.010 / 1.014 |
| N221204, bundle 11's outer quads off, the rest ×1.067 | 1.0000 | 1.0368 | 1.0667 | 1.0143 |
| tutorial, bundle 11 freed, as is | 0.9375 | 0.9873 | 1.0000 | 0.9623 |
| tutorial, freed, the rest ×1.0667 (outer energy kept) | 1.0000 | 1.0532 | 1.0667 | 1.0265 |
| tutorial, its `limited` re-pointed design | 0.9375 | 0.9933 | 1.0026 | 0.9816 |
| tutorial, outer cones z −0.3 / +0.3 mm | 1.0000 / 1.0000 | 1.0000 / 1.0000 | 0.979 / 0.982 | 1.1893 / 0.7982 |
| tutorial, 50° quads at the 44° quads' z (5.20 mm) | 1.0000 | 0.9454 | 0.9841 | 0.9235 |
| tutorial, uneven rms 0.2 / 0.5 | 1.0000 | 1.0660 / 1.4610 | 1.69 / 3.29 | 0.997 / 0.992 |

- **Uneven powers part the two most.** At the same outer energy, per-quad scales of rms
  0.1/0.2/0.3/0.5 (log) raise F̄ by 1.2/5.0/11.9/36% on N221204 and 6.6/46% (rms
  0.2/0.5) on the tutorial: holding F̄ at the reference with uniform outer powers would
  cost 1.1/4.8/10.6/27% of the outer picket energy (6.2/32% in the tutorial). Dropping a bundle and restoring its outer energy on the
  others raises F̄ 3.7% (N221204) and 5.3% (tutorial) at the same published value.
- **Spot crowding** (splits, unsplit quads, one cone on the other's ring) moves F̄ by
  −5 to +19% and the published quantity by < 0.6%: only F̄ responds to overlap, which is the
  one effect Izumi 2021 measured on the bubble (the split shot).
- **z shifts** move neither (≤ 0.2%) until the spots clip on the holes (z +0.5: the
  published quantity −2.8%, the energy that leaves the wall; F̄ +1%). They move the
  corridor most (±20% per ∓0.5 mm on N221204, ±19% per ∓0.3 mm on the tutorial): the
  outer spots slide along the wall toward or away from the inner paths.
- The peak follows neither: it moves 2–3× F̄ with overlap and 5–23× it with uneven powers.

### 5. The bubble link reading the published quantity (item 10; a measurement)

`PicketLinkedBubble` reads F̄. Read instead E = 1.1 × (published ratio), on §5 of the
bubble section's benchmark variants (`bench_pub.jl`, scratch: the coarse full model,
measured backscatter, the h 0.1 map; the reference is the mock pointing at E = 1.1,
minimum −0.181 at 5.25 ns, upward zero 6.194 ns). Variants whose published ratio is 1
to < 1e-3 (z −0.5, −0.3, unsplit, s 0.225) give E = 1.1, i.e. the "E 1.1" column of that
table: unsplit 6.19 ns against the linked 6.00, s 0.225 6.19 against 6.15.

| Outer cones | published / mock | E published | upward zero, E published (shift) | E 1.1 | E linked to F̄ | minimum, E published (at) | 8 ns |
|---|---|---|---|---|---|---|---|
| z +0.3 mm | 0.9972 | 1.0969 (speed ×0.9994, t_c 6.089 ns) | 6.250 (+0.057) | 6.25 | 6.248 | −0.205 (5.25) | +0.076 |
| z +0.5 mm | 0.9724 | 1.0697 (×0.9944, 6.112) | 6.455 (+0.262) | 6.42 | 6.406 | −0.228 (5.25) | +0.067 |
| s 0.75 | 0.9941 | 1.0935 (×0.9988, 6.092) | 6.210 (+0.016) | 6.21 | 6.149 | −0.187 (5.25) | +0.080 |
| unsplit, s 0.225, z −0.5, z −0.3 | 1.0000 | 1.1 | as E 1.1 | 6.19, 6.19, 6.14, 6.15 | 6.00, 6.15, 6.14, 6.15 | | |
| PRE 109 Fig. 10 | | | 6.67 | | | −0.170 (5.60) | +0.095 |

- **The swing moves by less than the deposition itself changes.** Through the published
  quantity the bubble responds only where light leaves the wall: z +0.5 (2.8% clipped)
  puts the crossing 0.035 ns later than E 1.1 (6.455 against 6.42) and 0.049 ns later
  than the F̄ link (6.406), the minimum 0.001–0.002 deeper; z +0.3 and s 0.75 are within
  0.01 ns of E 1.1. The F̄ link instead moves the crossing −0.19 ns for unsplit quads
  and −0.04 to −0.06 ns for the splits, which the published link does not see.

- Read through the published quantity, the link does not respond to the one measured
  re-pointing-like change (Izumi 2021's split quads: −27% in the overlapped fluence,
  −120 µm of tip), and it moves the bubble the other way from F̄ when the spots clip
  (E down where F̄ rises). Fig. 10's crossing (6.67 ns) stays 0.2–0.7 ns later under either link.
- **Recommendation (user decision; no default changed):** keep `PicketLinkedBubble` on
  F̄ (its only published re-pointing-like test is the split shot, which F̄ reproduces
  and the fixed area cannot), and use the published `:average` as a re-pointing's
  ceiling in each early phase, with the `:corridor` reported or held where the
  outer light approaches the inner paths. A link on a different summary would be a new
  model choice to test against a bubble-tip datum at fixed energy, which no paper gives
  ("The swing and the bubble without new data" §5, What remains).

### What remains

- A published bubble trajectory for a re-pointing at fixed energy (unchanged), and one
  with uneven quad powers, to choose between F̄ and the fixed-area energy for the link.
- Whether the corridor's mean, or its peak, is the better proxy for Izumi 2023's spikes;
  its 1.3 mm and 0.3 mm are engineering defaults.
- `picket_irradiance`'s `:mean` and `:average` read as synonyms: the energy-weighted measure
  is `:weighted` since 2026-11-18 (user), and its constraint `:picket_weighted`.

## A diffusion transmission for burned-through windows (2026-11-18) *derived*

> **Superseded in part (2026-12-22).** The 1-D energies of check (b) used a flux limiter
> four times too strict. Over 4–9 ns the corrected 1-D foil transmits 0.66–0.78 of the
> constant default's energy, 0.81–0.90 of `RosselandTransmission`'s energy, and 1.04–1.11
> times the energy of `DiffusionTransmission`. The law and checks (a) and (c) stand, except
> that the 1-D foil now transmits 0.21 near 8.5 ns.

ROADMAP item 28, the user's decision on the previous section's item 4: the default
transition of `BurnthroughAlbedo` stays (Nova's `width`, the constant gray `f`), its
docstring carries a caution, and a 1-D-informed transition is opt-in. Implemented:
`DiffusionTransmission` and `diffusion_transmission` (`src/target.jl`), tests in
`test/burnthrough.jl` ("diffusion foil transmission") and `test/history_state.jl`.
Existing results are unchanged (a new transmission type; the default is untouched).

### The law (*derived*, no fitted parameter)
- Steady planar diffusion through a foil whose Rosseland opacity varies as T^(−α) across
  it, the front at the drive temperature T_D and the rear radiating into vacuum
  (T_rear⁴ = t T_D⁴/2, the boundaries that give Lester et al.'s eq. 2): with x = T⁴/T_D⁴
  and s the optical depth at T_D, dx/ds = (3/4) t x^(−α/4), so
  (3τ/4) t = (4/(4 + α)) [1 − (t/2)^((4 + α)/4)]. α = 0 is eq. 2; for τ ≫ 1,
  t → 4/(4 + α) of eq. 2, 8/11 for Hammer & Rosen's α = 1.5 (their eq. 31). The rear,
  colder than the front, is more opaque. τ at T_D scales as `RosselandTransmission`'s
  (τ = 5 at 325 eV for 2.5 µm, Lester's point). The root is never above the gray value
  (h(u) = 1 − k − u + k u^p has h′ ≤ 0 on [0, 1] because k p = 1), so Newton's method
  from the gray value converges monotonically.
- Tests: α = 0 against `eddington_transmission`; α = 1.5 and 3 against an RK4 shooting
  solution of the ODE (to 1e-9); the 8/11 limit; the implicit derivative through dual
  numbers.

### What it replaces, and what it does not
- **Magnitude and its time dependence: replaced.** The fraction follows the flux
  temperature on each element and the foil's profile.
- **Onset: not replaced.** The 1-D foil's onset lag behind `HeatFront` grows with
  thickness on Nova's drive (1% transmission 0.20–0.45 ns after the front for
  0.77–3 µm), while Nova's measured half signal is 0.09–0.23 ns after it with no trend.
  A law that followed the 1-D onset would be 0.1–0.3 ns late on the data the default was
  calibrated on; an onset at a fixed ratio of the front's mass to the foil's
  (m_F/M ≈ 1.24, the measured mean) fitted to Nova scatters 0.09 ns rms against the
  default's 0.06. Nova's measurement outranks the 1-D model, so the option keeps the
  front's arrival and the 0.4 ns `width`: check (a) below is therefore met with the
  residuals of the default. (The Nova times are measured from 10% of the drive flux to
  50% of the rear flux's peak in two narrow bands, 210–240 and 430–570 eV; BUCKY
  report, fti.neep.wisc.edu fdm1017, **H**.)

### Checks
(a) Nova's half-signal times (0.77–3 µm): option and default identical, residuals
−0.11 to +0.03 ns (rms 0.06).

(b) The 1-D foil (`examples/tamped_foil.jl`, backed by 35 µm of epoxy), transmitted
energy over 4–9 ns, 1-D over each law (onset and `width` the default's):

| drive | Au (µm) | / constant default | / `RosselandTransmission` | / `DiffusionTransmission` |
|---|---|---|---|---|
| public ×1 | 1.5 / 2.0 / 2.5 / 3.0 | 0.533 / 0.536 / 0.538 / 0.532 | 0.617 / 0.624 / 0.619 / 0.606 | 0.760 / 0.784 / 0.789 / 0.779 |
| public ×0.95 | 1.5 / 2.0 / 2.5 / 3.0 | 0.501 / 0.501 / 0.499 / 0.487 | 0.620 / 0.621 / 0.611 / 0.591 | 0.768 / 0.784 / 0.781 / 0.763 |

Transmission history, 2.5 µm on the public drive ×1 (front 4.61 ns, 1-D 1% at 5.21 ns),
1-D / default / Rosseland / diffusion: 5.01 ns 0.000 / 0.235 / 0.155 / 0.119; 5.41 ns
0.069 / 0.235 / 0.174 / 0.135; 6.0 ns 0.108 / 0.235 / 0.189 / 0.147; 7.0 ns 0.129 /
0.235 / 0.203 / 0.159; 8.0 ns 0.147 / 0.235 / 0.221 / 0.174; 8.5 ns 0.157 / 0.235 /
0.222 / 0.175. From 0.8 ns after the 1-D onset the 1-D foil is 0.73–0.90 of the option
(0.90 late in the peak); the rest of the energy difference is the onset. On Nova's drive the 1-D foil
transmits less than all three laws (to 2 ns, 0.21–0.57 of the option's energy for
0.77–3 µm; at 2 ns 0.27 against 0.46 for 0.77 µm, 0.07 against 0.13 for 3 µm): no
measurement constrains the transmitted magnitude there.

(c) Blind: the Letter's extracted window flux, about 0.18 of the flux on the window near
8.5–9 ns (previous section, item 4; its solid-angle calibration pending). The option
gives 0.17–0.175 for 2.5 µm at the public drive's 305–311 eV, the 1-D foil 0.16, the
default 0.235. Nothing is fitted to it.

### What it changes for a hohlraum
Scratch run (`drive_history`, 8 threads, 35–38 s per run): the HYBRID-E-scale mock-up of
the previous section (h = 0.3, capsule_h = 0.15, `hybride_mock_pointing`, N221204's
delivered pulse shared equally by the 192 beams, gold `WallLossAlbedo` wall, conversion
0.8, `transition = 0.05`, `wall_history = false`), two 2 mm windows of 2.5 µm gold at
(90°, 150°) and (90°, 330°), against the same hohlraum with wall in place of the windows.
The windows burn through at 4.49–4.50 ns in all three. Window loss (TW) and the
capsule's change δ₂, δ₄ and a₂/a₀ about the hohlraum axis (%), default / Rosseland /
diffusion:

| t (ns) | P (TW) | Tr (eV) | window loss | δ₂ | δ₄ | a₂/a₀ |
|---|---|---|---|---|---|---|
| 4.6 | 227 | 243 | 0.76 / 0.50 / 0.38 | 0.34 / 0.22 / 0.17 | 0.09 / 0.06 / 0.05 | +0.17 / +0.11 / +0.09 |
| 5.0 | 353 | 276 | 7.63 / 5.88 / 4.60 | 2.12 / 1.62 / 1.27 | 0.58 / 0.45 / 0.35 | +1.08 / +0.83 / +0.65 |
| 5.8 | 443 | 295 | 9.99 / 8.41 / 6.63 | 2.15 / 1.80 / 1.41 | 0.59 / 0.49 / 0.39 | +1.10 / +0.92 / +0.72 |
| 7.0 | 444 | 297 | 10.31 / 8.78 / 6.93 | 2.16 / 1.83 / 1.44 | 0.59 / 0.50 / 0.39 | +1.11 / +0.94 / +0.73 |
| 7.6 | 444 | 298 | 10.44 / 8.92 / 7.04 | 2.17 / 1.84 / 1.45 | 0.60 / 0.51 / 0.40 | +1.11 / +0.94 / +0.74 |
| 8.6 | 269 | 262 | 6.23 / 4.49 / 3.50 | 2.16 / 1.54 / 1.20 | 0.59 / 0.42 / 0.33 | +1.10 / +0.79 / +0.61 |
| 9.0 | 173 | 233 | 3.90 / 2.40 / 1.86 | 2.15 / 1.30 / 1.00 | 0.59 / 0.36 / 0.28 | +1.10 / +0.67 / +0.51 |

The window loss over the pulse is 39.0 / 32.1 / 25.3 kJ. The option takes the windows' peak
δ₂ from 2.2 to 1.4% and δ₄ from 0.6 to 0.4%; the eq. 3 estimate (0.9%) lies between
the default's a₂ (+1.1%) and the option's (+0.73%). Before the windows burn through,
the three runs are the hohlraum without windows to 0.00%. With `wall_history = true`
(the default) the intact windows differ from the wall before burnthrough (δ₂ 0.44% at
4.6 ns in a coarse check): `drive_history` follows the temperature history of the wall itself
only for `WallLossAlbedo` elements, so a foil's `before` loss is evaluated at the time
since the pulse start (a brighter foil early in the peak). Not changed here (history
code); noted for the roadmap.

### history_state
`history_state` works unchanged: it reads each step's `transmission`, which `solve` computes
from the model. Tested: a drive history with a `DiffusionTransmission` window,
`keep_albedo`, and `history_state` at the last step gives each window element the option's
fraction at the flux temperature of that step (to the solve's tolerance), below the gray
value there.

## Intact windows follow the wall's history (2026-11-19) *derived*

ROADMAP item 28, the intact foil (user decision: "Can't think of a physical reason why an
intact window would be brighter than the wall"). With `wall_history` on (the default),
`drive_history` now routes a thin-foil element whose `BurnthroughAlbedo` `before` is a
`WallLossAlbedo` through the same per-element wall history as a wall element of that
loss (`src/history.jl`, `_FoilHistory` and `_foil_history_split` in `src/target.jl`, a
branch in `_albedos`). Intact it is that wall element; across the transition and after
it `α_before` is the history's, so the documented blend α = (1 − s f) α_before holds with
it; the stored energy it re-emits under a falling drive (`wall_release`) is the wall
element's scaled by α/α_before (1 − s f; with an explicit `after`, its blend). The heat
front, the transmission, a standalone `solve` (no history: `before` at the time since
the pulse start, as documented) and `wall_history = false` are unchanged; `history_state`
reads the history's recorded albedos and transmissions and does not need a change.

Decision (the release scaling): (a) the wall's emission × α/α_before, chosen: the foil's
radiosity is then (1 − s f) of the wall element's, the same factor as its albedo, and an
intact foil is the wall exactly; (b) unscaled (a burned-through foil would re-emit all of
its stored energy inward while transmitting s f of its flux); (c) no release once the
transition starts (a step in the foil's emission at burnthrough). The choice matters only
where a burned-through window is exposed to a falling drive (after the laser turns off): on
the mock-up below, the rows at 8.6–9.0 ns, where it acts together with the change of
`before` itself (the two were not separated).

Tests (`test/burnthrough.jl`, "intact foil follows the wall's history"): a small
hohlraum with a 2 µm window against the same mesh with wall in its place, through a
picket, a trough in which the wall re-emits, and a peak: capsule modes and the window
elements' albedos equal to 1e-12 at every step before the front arrives; with
`wall_release = false`, at every step, the intact albedo equals Lindl's loss at the
effective time rebuilt from the recorded temperatures (1e-6), the transmitted fraction
s f and the albedo (1 − s f) α_before; the release scaling of a cooling state; the
standalone `solve` at `time`.

Measured on the HYBRID-E-scale mock-up of "A diffusion transmission for burned-through
windows (2026-11-18)" (h = 0.3, N221204 pulse, two 2.5 µm windows at the waist,
`transition = 0.05`), now with `wall_history = true`, base (main before the change) and
new. δ₂, δ₄ and a₂/a₀ (hohlraum axis) are the capsule's change against the same
hohlraum with wall in place of the windows (%), default transmission / `DiffusionTransmission`:

| t (ns) | P (TW) | δ₂ base | δ₂ new | δ₄ base | δ₄ new | a₂/a₀ base | a₂/a₀ new |
|---|---|---|---|---|---|---|---|
| 3.0 | 58 | 0.871 / 0.871 | 0 / 0 | 0.239 / 0.239 | 0 / 0 | −0.437 / −0.437 | 0 / 0 |
| 4.0 | 92 | 0.628 / 0.628 | 0 / 0 | 0.173 / 0.173 | 0 / 0 | −0.311 / −0.311 | 0 / 0 |
| 4.6 | 227 | 0.961 / 0.961 | 0 / 0 | 0.264 / 0.264 | 0 / 0 | −0.476 / −0.476 | 0 / 0 |
| 5.0 | 353 | 0.330 / 0.307 | 1.132 / 0.581 | 0.090 / 0.085 | 0.310 / 0.159 | +0.168 / −0.151 | +0.568 / +0.292 |
| 5.4 | 434 | 1.262 / 0.341 | 1.920 / 1.084 | 0.345 / 0.092 | 0.526 / 0.297 | +0.637 / +0.174 | +0.964 / +0.544 |
| 6.2 | 433 | 1.564 / 0.693 | 2.002 / 1.183 | 0.429 / 0.189 | 0.550 / 0.325 | +0.794 / +0.353 | +1.013 / +0.598 |
| 7.0 | 444 | 1.708 / 0.877 | 2.046 / 1.252 | 0.469 / 0.240 | 0.562 / 0.344 | +0.870 / +0.448 | +1.039 / +0.636 |
| 7.6 | 444 | 1.785 / 0.971 | 2.070 / 1.287 | 0.490 / 0.266 | 0.569 / 0.353 | +0.910 / +0.497 | +1.054 / +0.657 |
| 8.2 | 405 | 1.956 / 1.128 | 2.116 / 1.307 | 0.536 / 0.309 | 0.581 / 0.359 | +1.004 / +0.580 | +1.085 / +0.670 |
| 8.6 | 269 | 2.433 / 1.504 | 2.237 / 1.288 | 0.663 / 0.409 | 0.612 / 0.353 | +1.276 / +0.790 | +1.171 / +0.675 |
| 9.0 | 173 | 2.797 / 1.752 | 2.330 / 1.231 | 0.758 / 0.474 | 0.634 / 0.336 | +1.494 / +0.937 | +1.242 / +0.656 |

- Before burnthrough the windows' signature vanishes: base δ₂ 0.25–0.96% (a₂/a₀ to
  −0.48%: the intact foils, evaluated at the time since the pulse start, re-emitted more
  than the wall around them); new 0.000 at every step.
- After it the effect of the windows alone remains, flat through the peak: δ₂ 2.0–2.1%
  (default) and 1.2–1.3% (`DiffusionTransmission`), δ₄ 0.55–0.58 and 0.32–0.36%; the base
  rows were that effect less the intact foils' opposite one, still decaying through the
  peak (it is why the base rose from 1.3 to 1.8% over 5.4–7.6 ns).
- Window loss over the pulse 30.45 → 30.31 kJ (default), 18.32 → 18.21 kJ (diffusion);
  the windows' incident flux history changes a little, and the burnthrough times move by
  +0.005 ns (mean 4.7670 → 4.7724 ns, range 4.762–4.774 → 4.767–4.779 ns).
- With `wall_history = false` (the earlier section's table, and every history in the
  diagnostic-windows tutorial) nothing changes.

Nothing changes elsewhere: histories without thin-foil windows are unchanged
(`examples/n221204.jl`, which has no `BurnthroughAlbedo`, at 0.8/0.4, `full`, `table`: CSV
identical to main's, `cmp`); the diagnostic-windows tutorial runs its histories with
`wall_history = false`, so its numbers and assertions are unchanged (run as a script against
this change).

## Both outer cones as the bubble footprint (2026-12-18) *derived*

ROADMAP item 38 (user, 2026-12-06), closed by this change. The `footprint` of
`BubbleAbsorption` now defaults to `(:outer44, :outer50)`, and it was `(:outer50,)`. The
footprint sets two things. The bubble plane z_b of a hemisphere is the mean height at
which the axes of its footprint beams reach the wall, and the footprint beams receive the
absorbed inner power in equal shares. The default is an engineering choice (**L**).

**Reasons.**

- Nothing on record justified the exclusion of the 44.5° beams. The commit that added the
  model (3f6cad26) states no reason. The one source that distinguishes the cones
  (Schneider et al., APS DPP 2015, `litreview/bubble_drivers.md`, **M**) is qualitative:
  the bubble under the 50° quads grows faster than the bubble under the 44.5° quads, with
  no numbers in the indexed text.
- The published scalings use the picket fluence of both outer cones (Callahan 2018,
  Izumi 2021), and `picket_fluence` and `PicketLinkedBubble` already count both.
- With the 50° cone as the footprint, a missing 44.5° quad changed neither the plane nor
  the receiving beams.
- The calibration is unchanged. The tip speed and launch are fitted to tip positions.
  The opacity fit fixes the plane at ±3.0 mm (`footprint_z`), and the absorbed fraction
  of an inner beam does not depend on the receiving beams, so the check of
  `test/bubble.jl` against Izumi 2021 Fig. 10a passes without a change.

**N221204, measured.** The command is `examples/n221204.jl 0.8 0.4 full` (coarse mesh,
full model, `calibrated` transfer), run on 60a9c136 and with the change. Each cell
shows the measured backscatter (the default) and then the uniform 48 kJ cut, which is the
setting that matches Fig. 10.

| Metric | 50° footprint | both outer cones | PRE 109 Fig. 10 or measured |
|---|---|---|---|
| minimum, at 5.25 ns | −0.181 / −0.194 | −0.156 / −0.169 | −0.170 at 5.60 ns |
| upward zero crossing (ns) | 6.19 / 6.24 | 6.13 / 6.18 | 6.67 |
| P2/P0 at 8 ns | +0.080 / +0.080 | +0.081 / +0.080 | +0.095 |
| rms against Fig. 10, 2–8.5 ns | 0.047 / 0.044 | 0.052 / 0.047 | — |
| capsule share (%) | 13.9 / 14.0 | 13.8 / 14.0 | HYDRA 16.2 |
| LEH share (%) | 24.2 / 24.1 | 24.2 / 24.1 | HYDRA 25.2 |
| capsule Tr at 8 ns (eV) | 306.3 / 305.1 | 307.0 / 305.8 | ~300 (HYDRA) |
| Dante 1 at 8 ns, initial area (eV) | 289.7 / 288.6 | 292.5 / 291.4 | 310.1 |
| Dante 1 at 8 ns, open area (eV) | 312.9 / 311.7 | 315.9 / 314.7 | 310.1 |

The remaining rows are for the measured backscatter:

| Metric | 50° footprint | both outer cones | measured |
|---|---|---|---|
| Dante 1, initial area, at 5.0 / 8.5 / 9.0 / 9.35 ns (eV) | 242.5 / 281.2 / 263.8 / 247.1 | 243.1 / 283.9 / 266.6 / 248.5 | 237.9 / 311.3 / 301.5 / 293.8 |
| Dante 1, open area, at 5.0 ns (eV) | 255.7 | 256.3 | 237.9 |
| inner power absorbed, 23° / 30°, at 5.0 ns | 0.105 / 0.102 | 0.152 / 0.167 | — |
| the same at 6.0 ns | 0.374 / 0.373 | 0.437 / 0.460 | — |
| the same at 7.0 ns | 0.765 / 0.768 | 0.822 / 0.842 | — |
| capsule M-band P2/P0 at 6 ns | +0.114 | +0.149 | +0.15 (Dewald 2020, another shot) |
| P2/P0 at 3.0 / 3.5 / 4.0 / 4.5 / 5.0 ns | +0.052 / +0.047 / +0.010 / −0.029 / −0.174 | +0.052 / +0.047 / +0.013 / −0.020 / −0.153 | −0.002 / +0.031 / −0.018 / −0.092 / −0.099 (Fig. 10) |

- **The swing moves earlier and up.** The plane with both cones is nearer the waist, so
  the bubble clips the inner beams earlier, and the absorbed fraction rises by 0.05–0.09
  over 5–7 ns. The minimum is 0.025 shallower and the crossing 0.06 ns earlier. With
  the uniform cut the minimum is −0.169 against −0.170 in Fig. 10, while the crossing is
  0.49 ns early (0.43 ns before) and the rms is 0.003 larger. Fig. 10 remains a blind
  check, and it did not enter the choice.
- **Dante 1 rises by 1.2–2.9 eV over 5.5–8 ns** (2.8 eV at 8 ns, initial area) and by
  1.4–2.8 eV after the laser falls. The rise from 5 to 8 ns is 49.4 eV over the initial
  area (47.2 before) and 59.6 eV over the open area (57.2 before), against 72.2 eV
  measured. The deficit at 8.5 / 9.0 / 9.35 ns is 27.4 / 34.9 / 45.3 eV (30.1 / 37.7 /
  46.8 before).
- **The measurement of 2026-12-06** (mesh 0.45 / 0.25, `joint` transfer, the footprint
  passed explicitly) shows the same shifts. The plane on the mock pointing moves from
  3.16 to 2.83 mm, and the plane of the 44.5° cone is at 2.50 mm. The inner power
  absorbed rises from 0.10 to 0.16 at 5.0 ns and from 0.37 to 0.45 at 6.0 ns. The
  minimum goes from −0.194 to −0.168, the crossing from 6.24 to 6.19 ns, the rms from
  0.042 to 0.045, and the Dante 1 peak from 290.9 to 293.8 eV. The capsule share is 14.0%
  in both.
- **The pair of Zylstra 2022** (`examples/n221204.jl 0.8 0.4 full joint x n191118` and
  `n210601`, both outer cones). Dante 1 over the initial area is 245.3 / 206.6 / 192.6 eV
  at 8.0 / 8.5 / 9.0 ns on N191118 and 272.1 / 252.8 / 223.8 eV on N210601. No run with
  the 50° footprint was made on today's code. The values of 2026-10-25 ("Late-time Dante
  on the three shots") were 244.1 / 206.8 / 192.8 eV on N191118 and 251.0 / 223.9 eV at
  8.5 / 9.0 ns on N210601. The differences are −0.2 to +1.8 eV, and they include the
  commits since that date. The capsule shares remain 14.9% and 14.7%. The deficit at 9.0 ns is 45.6 / 53.9 / 34.9 eV on N191118 /
  N210601 / N221204, and the published range is now 35–54 eV (37–54 before).

**The published −0.188 is not reproduced.** Since 5e420f19 (2026-12-16) the README and
the validation page stated a minimum of −0.188 at 5.25 ns and 290.3 / 313.6 eV for Dante 1
at 8 ns, from a scratch copy of the example (`facility_visrad.md`, "Size of the change
for the N221204 benchmark"). The example itself gives −0.181, 6.19 ns, and 289.7 / 312.9
eV at 5e420f19 and at 60a9c136 with the command above. These are the values of
2026-11-18, so no later commit moved the benchmark, and the scratch copy differed from
the example in a setting that was not recorded. Both pages now state the values of the
table above.

**Izumi 2018 trends** (`examples/izumi2018_trends.jl`, and a scratch copy that passes
`footprint = (:outer50,)`, both on today's code). The numbers recorded in
`energetics_n221204.md`, "Young 2020 validation", date from 2026-10-24 and had moved with
later commits.

| Quantity | recorded 2026-10-24 | 50° footprint, today | both outer cones |
|---|---|---|---|
| d(flux P2/P0)/dCF (% per %) | −0.293 | −0.286 | −0.283 |
| hot-spot P2 per % of flux P2 (µm) | −9.2 | −9.44 | −9.56 |
| 1.5× picket energy: flux P2 (pp), hot spot (µm) | +3.25, −30 | +3.17, −30.0 | +2.94, −28.1 |
| 1.18× capsule | +1.31, −12 | +1.23, −11.7 | +1.24, −11.8 |
| 1.18× capsule, view factors alone | −0.59, +5.5 | −0.57, +5.4 | −0.57, +5.4 |
| 0.15 mg/cc fill | −2.56, +24 | −2.53, +23.9 | −2.81, +26.9 |

The three signs still match Izumi 2018 (−21 to −24, −21 to −24, and +10 to +15 µm). The
picket response moves toward the measurement, and the fill response moves away from it,
to 1.8 times the upper measured value. `examples/n221204.jl` now converts with −9.6 µm
per % of flux P2 (`metrics=on`).

**Tests.** `test/bubble.jl` checks the default footprint, the power gained by both outer
cones, and the plane at the mean of the two heights. It keeps the 50° footprint as an
explicit case, in which the 44.5° beams keep their power and the plane is at the 50°
height. The azimuthal tests use the default. `bubble.jl`, `picket_fluence.jl`,
`uncertainty.jl`, and `phased.jl` pass (435 tests), and `inference.jl` passes without JET
(402 tests).

**Not remeasured.** The sensitivity tables of the earlier sections here and in
`energetics_n221204.md` and `lpi_cbet.md`, the studies in `dev/hohlraum/`, and the
ablating-wall numbers of ROADMAP item 12 were measured with the 50° footprint. No run on
the standard mesh (0.28 / 0.16) was made.

**Open.** A per-cone bubble would clip each inner beam at the plane of each outer cone
and weight each bubble by the picket fluence of its cone. It needs a recheck against the
absorbed fractions of Izumi 2021 (ROADMAP item 10).

## Gold bubble validation, shaped walls, and alternate models (2026-12-19) *derived*

ROADMAP item 10. This section records closed-form verification of `BubbleAbsorption`,
three edge-case defect fixes, validation against five published NIF bubble datasets, and a
blind comparison of alternate spatial, radiative, and dynamic bubble models on N221204.

### Defects fixed and code verification

1. **Zero-picket receiver leak and plane bias.** With `picket = Dict(..., gap => 0.0)` and
   `gap.power == 0.0`, `apply_lpi` previously transferred 2.346 TW at `σ_φ = 15°` and
   3.268 TW in the axisymmetric path onto the inactive `gap` beam, and `_footprint_z`
   included `gap` in the unweighted mean height. Weighting `_footprint_z`, axisymmetric
   shares, and azimuthal receiver kernels by `_picket_weight` makes a zero-picket entry
   match omitting `gap` from `beams` to round-off while preserving `picket = nothing`
   results identically.
2. **Zero-picket hemisphere fallback.** When every footprint beam in a hemisphere had
   `picket == 0.0` (`Fm = 0`), the fallback `1.0^0.2` grew a 2.070 mm phantom bubble at
   6 ns. Zero hemisphere picket weight now produces zero depth, zero absorption, and
   `footprint_z = nothing`.
3. **Dual-number `NaN` gradient at a ridge-cylinder miss.** When an inner beam's
   tangential aim offset reached or exceeded `0.73 * R` (2.099 mm at `R = 2.875` mm),
   `_axis_wall_point` evaluated `sqrt(max(disc, zero(ak)))` at a zero-valued
   `ForwardDiff.Dual`, returning `NaN` partials. Branching on `ForwardDiff.value(disc) > 0`
   yields smooth closest-approach derivatives matching central finite differences.
4. **Closed-form `iris_fraction` and quadrature convergence.** Against radial Simpson
   quadrature and the exact off-axis Marcum `Q_1` Bessel-`I_0` integral, `iris_fraction`
   converges from max error 0.0317 (default `12 × 24`, `edge = 0.05` mm) to `8.1e-4`
   (`200 × 64`, `edge = 0.002` mm) on an on-axis super-Gaussian (`n = 4.5`), from 0.0271
   to `3.1e-4` on a core-plus-halo spot (`halo = 0.15`, `scale = 2.0`), and from 0.0100 to
   `5.1e-4` on a shifted Gaussian (`a = 0.45`, `r_0 = 0.7` mm). On 192 NIF beams
   (`hybride_mock_pointing`), default `12 × 24 × 13` sampling agrees with `48 × 96 × 16`
   within `7.1e-4` over 4.5–7.5 ns (`edge = 0.05` vs. `0.005` mm within `4.2e-3`).
5. **Split-quad consistency.** Comparing 48 `nif_quads()` against 192 unsplit `nif_beams()`
   on HYBRID-E geometry at 6 ns gives `footprint_z` 2.7793 vs. 2.7735 mm (`-0.0058` mm),
   cone-averaged `inner23` / `inner30` absorption `0.5195 / 0.5605` vs. `0.5196 / 0.5616`
   (axisymmetric) and `0.5230 / 0.5561` vs. `0.5230 / 0.5573` (`σ_φ = 15°`), and azimuthal
   depth differences below `0.00078` mm. `mode_sensitivity` at `σ_φ = 15°` matches central
   differences to `1.06e-8`.

### Validation against published NIF datasets

- **Izumi et al., Phys. Plasmas 28, 022706 (2021), Figs. 8a and 8b.** Across the 28
  measured tip positions in Fig. 8a (`izumi2021_bubble()`), the mean residual is `+0.0012`
  mm and the rms residual is `0.0381` mm. Against the 20 2D HYDRA points digitized from
  Fig. 8b, the empirical trajectory sits `+0.0451` mm ahead (`0.0603` mm rms).
- **Izumi et al., Rev. Sci. Instrum. 89, 10K111 (2018), SymCap trends and N180117 split
  quads.** `examples/izumi2018_trends.jl` uses `10.1` mm length, `1.55` mm LEH radius, and
  `nif_cones` outer aims (`5.01 / 5.20` mm), placing `z_b = 2.49` mm (`0.700` inner
  absorption at 6 ns vs. `0.550` in HYDRA) and giving `-28.1`, `-11.8`, `+26.9`, and
  `+22.3` µm for `1.5×` picket, `1.18×` capsule, `0.15` mg/cm³ fill, and `0.73×` split
  picket (`N180117`). On the Izumi 2021 basecamp geometry (`10.13` mm length, `1.685` mm
  LEH radius) with outer aims (`5.55 / 5.68` mm) placing `z_b = 3.00` mm (`0.550` inner
  absorption at 6 ns, `dP_2/dCF = -0.423`, `-6.38` µm per % flux `P_2`), the predicted
  shifts move into agreement with three of the four measured perturbations:

  | Perturbation | `izumi2018_trends.jl` (`z_b = 2.49` mm) | Basecamp `z_b = 3.00` mm | Izumi 2018 / 2021 measured (µm) |
  |---|---|---|---|
  | `1.5×` outer picket energy | `+2.94` pp, `-28.1` µm | `+3.77` pp, `-24.1` µm | `-21` to `-24` |
  | `0.15` mg/cm³ gas fill | `-2.81` pp, `+26.9` µm | `-1.84` pp, `+11.7` µm | `+10` to `+15` |
  | `0.73×` picket (`N180117` split quads) | `-2.34` pp, `+22.3` µm | `-2.86` pp, `+18.2` µm | `+10` to `+16` |
  | `1.18×` capsule radius | `+1.24` pp, `-11.8` µm | `+1.48` pp, `-9.4` µm | `-21` to `-24` |

  This resolves the `1.8×` fill-sensitivity overestimate noted in "Both outer cones as the
  bubble footprint": placing the plane at `2.49` mm instead of `3.00` mm over-clipped the
  inner cones at 6 ns. Splitting NIF outer quads tangentially (`s = +0.50` to `+0.60` mm)
  and cones axially (`±0.15` to `±0.20` mm) lowers `picket_fluence.mean` to `0.780–0.794`
  of unsplit quads (`0.73` relative to coincident cones), matching N180117's `-27%` drop.
  The remaining `1.18×` capsule deficit reflects dynamic ablator expansion and inner-beam
  refraction near the larger shell, which static-radius radiosity omits ("Ablator plasma and
  the capsule radius (2026-12-23)").
- **Izumi et al., Phys. Plasmas 30, 032706 (2023), 4-fold azimuthal beam phasing.** On the
  `R = 2.875` mm basecamp wall, four of eight upper `50°` quads strike at `φ = [84.4°,
  174.4°, 264.4°, 354.4°]`, each `5.6°` from the four `23.5°` crossing azimuths (`[78.8°,
  168.8°, 258.8°, 348.8°]`), matching Sec. III C of Izumi 2023. Under 4-fold `50°` picket
  phasing (with `44.5°` foot weight `0.25`) at `5.5` ns (`x_ref = 1.80` mm), `σ_φ = 15°`
  produces `+283` µm spikes and `-510` µm troughs (`793` µm peak-to-valley; `+333 / -799`
  µm for a `50°`-only picket), matching Fig. 9b (`+300 / -500` µm, `800` µm
  peak-to-valley). Increasing `σ_φ` to `30°` or `45°` damps the modulation to `147` µm or
  `9` µm peak-to-valley, constraining `azimuthal_width ≈ 15°`.
- **Ralph et al., Phys. Plasmas 25, 082701 (2018), 18.5% high-foot cone fraction.** On the
  `6.72 × 11.3` mm CH high-foot hohlraum (`3.90` mm LEH, `1.12` mm capsule, `0.96` mg/cm³
  fill) at peak power with measured wall motion (`R_eff = 3.357 - 0.60 = 2.757` mm) and
  `z`-scaled pointing (`11.3 / 10.1`), zero capsule-flux `P_2` occurs at `CF = 19.0%–19.1%`
  (`17.7%` at Young's 85% static radii), bracketing Ralph's `18.5%` anchor (`12.6%` with
  unscaled `9.4` mm aims).
- **Robey et al., Phys. Plasmas 25, 012711 (2018), recessed-pocket I-Raum.** Passing a
  `HohlraumProfile` that recesses `1.1 ≤ |z| ≤ 3.9` mm by `+0.26` mm (`R_p = 3.135` mm vs.
  `R_w = 2.875` mm) delays 20% / 35% / 50% inner-beam absorption by `+0.38 / +0.40 / +0.42`
  ns at fixed LEH aims (where intersecting the deeper pocket shifts `|z_b|` `-0.24` mm
  toward the waist) and `+0.87` ns at fixed pocket height, matching Robey's `0.7–1.0` ns
  pocket delay.

### 3D parabolic dome (`plume_bubble`), per-cone planes, and N221204 comparison

- **3D parabolic dome (`plume_bubble`).** Replacing the thin plane and empirical
  `(x_bub / x_ref)^p` chord factor with a compact parabolic dome `x(z, t) = x_0(t) max(0,
  1 - ((z - z_c) / L_z)^2)` around each outer cone integrates inverse-bremsstrahlung
  attenuation `κ (fill / 0.3)^q (R(z) / (R(z) - x(z, t)))^2` along 3D ray chords across
  `dome_slices` axial slices. For a vertical ray at radius `r_0 < R`, the exact optical
  depth is
  `τ(r_0) = κ (fill / 0.3)^q (L_z R^2 / (R - x_0)) [u_0 / r_0 + arctan(u_0 sqrt(x_0 / (R - x_0))) / sqrt(x_0 (R - x_0))]`
  with `u_0 = sqrt(1 - (R - r_0) / x_0)`. Midpoint slice integration converges to `< 4e-4`
  at 1200 slices (`8.4e-6` on exact limits at 100 slices). At `dome_width = 0.90` mm (24
  slices) and `footprint_z = 3.0` mm, fitting Izumi 2021 Fig. 10a gives `_PLUME_OPACITY =
  0.219` mm⁻¹ (`0.039 / 0.216 / 0.369 / 0.556` at `4 / 5 / 5.5 / 6` ns; HYDRA 4-point rms
  `0.0122` vs. `0.018` single-plane; Eq. 6 32-point rms `0.0200` vs. `0.026`). A 3D
  Gaussian plume (`±3σ_z`) overpredicts 4 ns absorption (`0.084` vs. `0.020` HYDRA) because
  Gaussian tails extend to the waist where inner beams reach the wall; compact parabolic
  support eliminates that artifact.
- **Per-cone multi-plane clipping (`per_cone = true`, `cone_ratios`; removed 2026-12-22,
  "Model survey and removals").** Each active outer
  cone forms an attenuation plane at its wall crossing height with optical-depth share
  `w_c` equal to its hemisphere picket share (`T_c = T_b(x_c)^{w_c}`), so coincident cones
  with equal fluence recover the single-plane model while separate `44.5°` and `50°` planes
  reproduce Izumi 2021 Fig. 10a without refitting `τ_b`. `PicketLinkedBubble` populates
  `cone_ratios` automatically from per-cone `picket_fluence` maps when `per_cone = true`.
- **Blind comparison on N221204** (coarse `0.8 / 0.4` mesh, gray radiosity `mband =
  nothing`, measured backscatter / uniform 48 kJ cut):

  | Model | min P2/P0 at 5.25 ns (meas / unif) | upward zero (meas / unif, ns) | 8 ns P2/P0 | Fig. 10 rms (unif) | Dante 1 at 8 ns (init / open, eV) | Cap / LEH (% coupled) |
  |---|---|---|---|---|---|---|
  | 0. Single-plane baseline | `-0.155 / -0.168` | `6.13 / 6.18` | `+0.080` | `0.047` | `292.6 / 316.1` | `13.9 / 24.2` |
  | 1a. Per-cone equal `E` | `-0.152 / -0.165` | `6.11 / 6.17` | `+0.087` | `0.048` | `290.6 / 313.9` | `13.8 / 24.2` |
  | 1b. Per-cone fluence `E_c` (`1.066 / 0.934`) | `-0.153 / -0.166` | `6.12 / 6.17` | `+0.087` | `0.048` | `290.6 / 313.9` | `13.8 / 24.2` |
  | 2. 3D parabolic dome (`plume_bubble`) | `-0.157 / -0.170` | `6.16 / 6.22` | `+0.082` | `0.044` | `291.9 / 315.3` | `13.9 / 24.2` |
  | 3a. Crossing-band emission at `z_b` | `-0.155 / -0.168` | `6.13 / 6.19` | `+0.080` | `0.047` | `293.2 / 316.7` | `13.9 / 24.2` |
  | 3b. Bubble corona store (`50%` non-radiating) | `-0.176 / -0.190` | `6.21 / 6.29` | `+0.079` | `0.043` | `272.6 / 294.5` | `14.5 / 23.4` |
  | 4. Azimuthal `σ_φ = 15°` | `-0.156 / -0.168` | `6.13 / 6.18` | `+0.080` | `0.047` | `292.4 / 315.8` | `13.9 / 24.2` |
  | 5. Instantaneous `P_out(t)^0.2` ODE | `-0.200 / -0.214` | `6.26 / 6.39` | `+0.080` | `0.043` | `292.6 / 316.1` | `14.0 / 24.1` |
  | **PRE 109 Fig. 10 / measured / HYDRA** | **`-0.170` (5.60 ns)** | **`6.67`** | **`+0.095`** | — | **`310.1`** | **`16.2 / 25.2`** |

- **Dynamic trajectory and 1D wall findings.** An instantaneous `P_out(t)^0.2` velocity ODE
  accelerates at peak power, degrading Izumi 2021 Fig. 8a rms from `0.0381` to `0.0738` mm
  and deepening N221204's swing minimum to `-0.200 / -0.214`; it is not adopted. A
  trough-gated ODE `dx/dt = v_b min(1, (P_out / P_thresh)^0.5)` with `P_thresh = P_peak /
  15` (Izumi 2023's `15×` ballistic threshold) preserves Izumi 2021 Fig. 8a (`0.0381` mm
  rms), reproduces Izumi 2023's 4-shock 1 TW trough stall (`0.38` to `0.63` mm over 2–5 ns)
  and 6 ns relaunch (`1.11 / 1.65` mm at `6.5 / 8` ns), and equals the ballistic trajectory
  (`1.963` mm at 6 ns) on N221204 because N221204's `24.5` TW outer trough exceeds
  `295.2 / 15 = 19.7` TW. Driving `_Wall1D` (`AblatingWall`, `0.3` mg/cm³ He) with `4×`
  outer-spot corona flux and `f = 0.03` tamps the Au/He contact to `1.12–1.17` mm at 6 ns
  (`6×` gas compression), because a 1D planar column (`V/A = 1.40` mm) lacks 2D lateral
  helium flow away from the localized bubble dome. Re-emitting absorbed inner power on a
  wall band at `z_b` agrees with outer-footprint beam transfer within `0.001` in `P_2/P_0`
  and `0.6` eV in Dante 1, whereas retaining 50% in a non-radiating bubble corona drops
  peak Dante 1 by `20` eV (`272.6` vs. `310.1` eV measured), confirming Ralph 2018's
  conduction-to-wall conversion model.

### Inner-beam iris shadowing, 3D eikonal dome refraction, and the Kemp 2026 on-axis spike

- **Eikonal formulation and closed-form turning-point verification.** In an unmagnetized
  plasma with refractive index `μ²(x) = 1 - ñ(x)` (`ñ = n_e / n_c`), parameterizing ray
  length by `ds = μ du` (`p = μ k̂`) yields the exact Hamiltonian system
  `dx/du = p`, `dp/du = -(1/2) ∇ñ(x)`, and `dτ/du = (ν_ei / c) ñ(x)` without turning-point
  singularities. On a planar linear ramp `ñ(x) = x / L` (`α_0 = 23.5°`, `L = 1.8` mm, 400
  Velocity-Verlet steps), the integrator matches the exact turning depth `x_max = L sin² α_0`
  to `1.5e-3` mm, exit height `z_exit = -2 L sin(2α_0)` to `6.9e-3` mm, optical momentum
  conservation `|p|² = 1` to `4.0e-5`, and analytic optical depth
  `τ = (32 / 15) κ_c L sin⁵ α_0` (`ForwardDiff` `dτ/dα_0` within `1.3%`).
- **First-principles Kruer dome density scale (`ne_tip = 0.036`).** At `λ = 0.351` µm
  (`n_c = 9.05e21` cm⁻³), Kruer's inverse-bremsstrahlung coefficient for gold (`Z ≈ 50`,
  `ln Λ ≈ 6.5`, `T_e ≈ 3.0` keV) is `ν_ei(n_c) / c ≈ 173.8` mm⁻¹. Equating `(ν_ei(n_c) / c)
  (n_e0 / n_c)²` to the Izumi 2021 Fig. 10a calibrated dome opacity `_PLUME_OPACITY =
  0.219` mm⁻¹ gives `n_e0 / n_c = 0.0355 ≈ 0.036` at `0.3` mg/cm³ before cylindrical
  convergence `R(z) / (R(z) - x(z, t))` (consistent with pressure balance across a Mach
  `2.6` shocked Au/He contact). At `5.5` ns on the Izumi 2021 basecamp geometry, the radial
  density gradient `∂n_e / ∂r > 0` inside the gold dome refracts surviving `23.5°` and `30°`
  rays radially inward (away from the dense wall) by `Δθ = -2.03°` and `-1.99°` for a flat
  shelf (`β = 0`, shifting surviving wall hits by `-0.50` and `-0.30` mm and ridge crossings
  by `-0.27` and `-0.17` mm) and by `-2.63°` and `-2.47°` with a linear interior ramp
  (`β = 1.5`). Excessive deflection (`Δθ ≈ -8°`, `n_e0 / n_c ≈ 0.12`) overshoots the waist
  and drives the opposite polar ring (`|z| > 3` mm), reversing the `P_2` shift.
- **Kemp 2026 late-time on-axis compressed-He spike.** Adding the on-axis Gaussian spike of
  Kemp et al., Phys. Plasmas 33, 082705 (2026), Fig. 6a (`z = ±4.5` mm, `r_1/e = 0.65` mm,
  `n_e / n_c = 0.15` rising around `6.75` ns, where `∂n_e / ∂r < 0`) refracts `30°` and
  `23.5°` rays radially outward into the gold bubble dome, halving `30°` transmission past
  the bubble (`0.102 → 0.068` at `6.75` ns and `0.054 → 0.034` at `7.0` ns; `0.212 → 0.104`
  at `2×` gradient, matching Kemp's `2×` simulation factor). Because the refracted inner
  power is absorbed and converted in the gold bubble rather than deleted from the cavity,
  8 ns Dante 1 changes by `< 0.2` eV (eliminating the `11–18` eV artificial drop when
  `lpi_cbet.md` booked refraction as lost energy), while `7.0` ns `P_2 / P_0` rises by
  `+0.016`.
- **Decomposing geometric iris shadowing vs. dome refraction on N221204.** Tracing rays
  onto the N221204 moving-wall `Target` BVH separates two effects that beam-averaged
  attenuation omitted:
  1. *Differential iris spot-and-ridge shadowing (`ne_tip = 0`, `spot_shift = 1.8` mm)*:
     the bubble blocks the outer-radius (poleward) portion of each defocused inner quad
     while transmitting the axis-side rays, which strike the wall and the `0.73 R` ridge
     closer to the waist. Shadowing the wall spot alone (`ridge` held on the beam axis)
     deepens the `5.25` ns minimum (`-0.168 → -0.195`) without moving the `6.21` ns zero
     crossing (because `g_ridge = 0.90` by `6.21` ns); shadowing both the wall spot and the
     ridge crossing shifts the uniform-cut upward zero crossing from `6.21` to `6.45` ns
     (`Fig. 10` rms `0.044 → 0.040`).
  2. *Eikonal dome refraction (`ne_tip = 0.036`)*: inward radial bending across the dome
     shifts the uniform-cut zero crossing further from `6.45` to `6.56–6.62` ns (`6.67` ns
     in PRE 109 Fig. 10). Shifting effective inner-beam aims axially in `apply_lpi` across
     the 24 dome slices (`plume_bubble(; ne_tip = 0.036)`) reproduces the full 3D BVH ray
     trace zero crossing to `0.00–0.01` ns while preserving `DepositionOperator` speed,
     `ForwardDiff` dual gradients (`1.1e-6` relative agreement with finite differences), and
     zero JET runtime dispatch.

- **Full two-group `MBandSplit` N221204 comparison** (coarse `0.8 / 0.4` mesh, `opacity`
  calibrated only to Izumi 2021 Fig. 10a):

  | Model | `measured`: min, zero (ns), 8 ns | `history` (Kemp): min, zero (ns), rms10 | `uniform`: min, zero (ns), rms10 | Dante 1 at 8 ns (init / open, eV) | M-band P2/P0 at 6 ns |
  |---|---|---|---|---|---|
  | Default `BubbleAbsorption` | `-0.155`, `6.13`, `+0.080` | `-0.127`, `6.13`, `0.050` | `-0.168`, `6.18`, `0.047` | `292.6 / 316.1` | `+0.149` |
  | `plume_bubble(spot_shift = 1.8)` (`ne_tip = 0`) | `-0.165`, `6.30`, `+0.079` | `-0.138`, `6.33`, `0.041` | `-0.178`, `6.45`, `0.040` | `291.8 / 315.2` | `+0.119` |
  | `plume_bubble(ne_tip = 0.036)` (flat shelf) | `-0.171`, `6.49`, `+0.078` | `-0.145`, `6.56`, `0.038` | `-0.184`, `6.61`, `0.039` | `291.8 / 315.2` | `+0.113` |
  | `plume_bubble(ne_tip = 0.036)` + interior ramp | `-0.174`, `6.50`, `+0.080` | `-0.149`, `6.57`, `0.037` | `-0.187`, `6.62`, `0.038` | `291.7 / 315.1` | `+0.116` |
  | **PRE 109 Fig. 10 / measured / Dewald 2020** | — | — | **`-0.170` (5.60), `6.67`, `+0.095`** | **`310.1`** | **`+0.150`** |

  On the Izumi 2021 basecamp SymCap geometry (`z_b = 3.00` mm, `6.0` ns), `plume_bubble(;
  ne_tip = 0.036)` predicts `+10.5` µm for `0.15` mg/cm³ fill (measured `+10` to `+15` µm)
  and `+11.0` µm for `0.73×` split picket (measured `+10` to `+16` µm). Because shifting
  surviving inner spots toward the waist also moves their `0.042` wall M-band share equatorward
  (`+0.149 → +0.113` at 6 ns, pending direct M-band emission from the hot underdense outer
  bubble), `ne_tip = 0.0` and `spot_shift = 0.0` remain opt-in.

## The local gold bubble with missing or moved quads (2026-12-22) *derived*

The azimuthal bubble (`azimuthal_width`) had two errors that vanish at a symmetric pointing
and matter when quads are dropped or re-pointed individually. Both are corrected in
`bubble.jl`, and the axisymmetric default is unchanged.

1. **Normalization.** The local fluence was divided by its mean over the beams present.
   Removing quads therefore sped up the bubbles of the remaining quads, although their
   picket was unchanged, by `2^0.2` (15%) with half of the quads missing. The mean is now
   taken over `reference`, the pointing at which `picket_ratio` applies. `reference` is
   required, because the beams of a call do not show which beams are missing.
2. **Height.** All footprint beams of a hemisphere (or cone) shared one mean height, so a
   quad moved along the axis by 0.5 mm moved the entire plane by 1/16 of that distance. The
   height is now local, with the same kernel as the power transfer.

**Checks.** A lone beam matches its wrapped Gaussian over the reference kernel mean to
7e-8 mm. A missing quad changes the depth more than 120° away by 1e-15 relative. The
crossing iteration ends with a step of 2e-5 µm at the nominal pointing and 0.3 µm with one
50° quad moved by 1 mm. These checks verify the implementation of the model. No published
measurement tests the bubble with missing or re-pointed quads.

**Effect.** The table shows capsule-flux modes `l = 1, 2, 3, 4` (rms amplitude, % of the
mean) as the change from the nominal pointing at `σ_φ = 15°`. The hohlraum is similar to
N221204, with the mock HYBRID-E pointing, `n221204_cbet`, a fixed wall albedo of 0.85, and
no re-pointing. The last column is the amplitude of the difference between the two models.

| Case | Time (ns) | Before | After | After − before |
|---|---|---|---|---|
| Bundle 31 missing | 5.5 | 3.40, 2.99, 1.93, 0.62 | 3.54, 2.93, 1.96, 0.61 | 0.27, 0.34, 0.10, 0.03 |
| Bundle 31 missing | 6.5 | 1.09, 1.53, 1.26, 0.32 | 1.19, 1.54, 1.29, 0.30 | 0.15, 0.43, 0.24, 0.04 |
| Bundle 11 missing | 5.5 | 0.01, 0.23, 0.66, 0.07 | 0.39, 0.76, 0.47, 0.04 | 0.38, 0.66, 0.23, 0.05 |
| Bundle 11 missing | 6.5 | 0.75, 0.42, 0.84, 0.10 | 0.44, 1.07, 0.73, 0.11 | 0.31, 0.84, 0.11, 0.03 |
| Four upper 50° quads missing | 5.5 | 3.85, 1.19, 1.09, 0.21 | 4.79, 1.90, 0.67, 0.13 | 1.20, 1.28, 0.44, 0.11 |
| Four upper 50° quads missing | 6.5 | 5.86, 0.63, 1.35, 0.45 | 5.93, 2.24, 1.26, 0.36 | 0.66, 1.66, 0.89, 0.14 |
| Q31T moved 0.5 mm to the waist | 6.5 | 0.29, 0.31, 0.21, 0.07 | 0.20, 0.25, 0.22, 0.08 | 0.11, 0.08, 0.06, 0.02 |

The nominal shape changes by at most 0.06% (mode 2), since the 44.5° and 50° quads now have
separate heights at their azimuths. With `per_cone = true` the nominal change is below
0.005%. On the basecamp pointing at 6 ns, a missing 44.5° quad lowers the absorption of the
inner quad facing it from 0.81 to 0.62 at 15° and to 0.72 at 45° (0.67 and 0.75 before).

**Open limits** (confidence low). The kernel weight of a beam is its picket power, so a
changed spot size, defocus, or overlap on the wall does not enter the local fluence. The
linked bubble of the next subsection removes this limit. The `e^0.2` speed law is fitted at
0.73–1.5 of the basecamp fluence, and it is extrapolated to zero in the gap of a missing
quad. X-ray ablation of the unlit wall, which would set a minimum depth there, is not
modeled. The dome model (`plume_bubble`) remains axisymmetric.

### Local fluence from the deposition map (2026-12-22) *derived*

With a finite `azimuthal_width`, `PicketLinkedBubble` now computes the local fluence ratio
e(φ) from the picket deposited on the wall. It is the energy-weighted mean fluence over the
height at each azimuth, smoothed over the azimuth and divided by its azimuthal mean at the
reference. Before, the linked bubble multiplied the kernel sum by the mean picket ratio of
the design, so an overlap of moved spots changed the bubble at every azimuth.
`picket_ratio` now remains that of the reference, and the collision time still scales with
the mean ratio of the design. A bubble that is not linked, or that has an infinite width,
gives the same results as before.

**Smoothing width.** The kernel of 15° includes the spot. One 50° quad has an azimuthal rms
of 7.9° on the basecamp wall, so smoothing the map by 15° would count the spot twice. The
map is smoothed by √(15² − 7.9²) ≈ 12.8°, with the spot variance computed from the
reference beams. The phasing test of Izumi et al. (2023) then follows without a new
parameter:

| Local fluence | Spike (µm) | Trough (µm) |
|---|---|---|
| Measured (Fig. 9b) | +300 | −500 |
| Kernel sum, 15° | +280 | −487 |
| Map, 12.8° (0.2 mm mesh) | +264 | −442 |
| Map, 15° (rejected) | +226 | −372 |
| Map, 10° | +310 | −524 |

The width of 15° was chosen on these data, so the agreement is a consistency check and not
a validation. Between wall meshes of 0.4, 0.2, and 0.1 mm, the extrema of e(φ) in this test
change by at most 0.008 and the depths by at most 5 µm.

**Effect.** The hohlraum is that of the table above at 6 ns, without CBET. The remaining
quads are turned toward the gap by up to 0.56 mm by hand. The values are the capsule-flux
departure from nominal, as rms amplitudes of `l = 1, 2, 3, 4` in % of the mean.

| Case | Kernel sum | Deposition map | Difference | Range of e(φ) |
|---|---|---|---|---|
| Nominal | — | — | 0.00, 0.02, 0.00, 0.01 | 0.98–1.02 |
| Bundle 31 missing | 1.60, 1.40, 1.00, 0.29 | 1.76, 1.45, 0.99, 0.29 | 0.18, 0.12, 0.10, 0.03 | 0.60–1.03 |
| The same, re-pointed | 0.96, 1.28, 0.99, 0.40 | 1.04, 1.23, 1.00, 0.40 | 0.12, 0.24, 0.05, 0.03 | 0.86–1.27 |
| Bundle 11 missing | 0.46, 1.19, 0.74, 0.07 | 0.18, 1.04, 0.59, 0.06 | 0.28, 0.21, 0.16, 0.03 | 0.56–1.03 |
| The same, re-pointed | 1.64, 2.28, 1.12, 0.25 | 1.45, 2.29, 1.11, 0.27 | 0.19, 0.02, 0.11, 0.08 | 0.81–1.03 |

`beam_resolved_lpi` builds this bubble together with the CBET overlap normalized at the full
design ("Missing bundles with re-pointing" in `lpi_cbet.md`). `subset` warns when it removes
part of a cone from a model that does not resolve the missing beams.

### Size of the omitted terms at a gap (2026-12-22) *L*

Scratch calculations on the same hohlraum at 6 ns with a missing bundle and no
re-pointing. The numbers are changes of the capsule-flux departure from nominal, as rms
amplitudes of `l = 1, 2, 3, 4` in % of the mean.

| Term | Bundle 31 missing | Bundle 11 missing |
|---|---|---|
| X-ray share of 1/3 to 1/2 in the bubble speed | 0.02, 0.02, 0.01, 0.00 | 0.05, 0.05, 0.03, 0.01 |
| Wall recessed by 0.20 mm behind the gap | 0.30, 0.25, 0.19, 0.08 | 0.05, 0.06, 0.05, 0.01 |
| Wall recessed by 0.38 mm behind the gap | 0.56, 0.48, 0.35, 0.14 | 0.11, 0.11, 0.10, 0.01 |

- **X-ray share.** Ralph et al., Phys. Plasmas 25, 082701 (2018) (LLNL-JRNL-738440,
  **H**) write the bubble speed as U_wall + U_las. Their simulations give about equal
  parts at 0.6 mg/cm³, with U_las ∝ I^0.5 and U_wall ∝ I^0.21. The tested law is
  v ∝ w + (1 − w) e^(0.2/(1 − w)), which preserves Izumi's local exponent of 0.2 at
  e = 1 and gives a speed of w in a gap without light. The neighbors of one missing quad
  raise the local fluence to 0.6 of nominal, where the two laws agree, so the term is not
  implemented.
- **Recessed wall.** The recess is a Gaussian of 0.7 mm rms at the wall hits of the
  missing quads. `WallMotion` moves the wall in by 0.38 mm at saturation, and an x-ray
  share of one half would leave an unlit patch about 0.2 mm behind. That changes the
  modes by up to 0.3%, a tenth of the effect of the missing bundle. A design study should
  include the recess as a model uncertainty of this size. The l = 1 change for bundle 31 is
  0.297% on a 0.45 mm mesh and 0.299% on a 0.30 mm mesh. A recess of 0.38 mm with a wider
  rms of 1.0 mm changes l = 1 by 0.87%.
- **Quads or split beams.** The width of 15° was chosen with quads as single beams. With
  the 192 beams of `nif_beams(quads)`, the smoothing width is 13.5° in place of 13.2°, and
  the departure for a missing bundle 35 changes by 0.001% of the mean flux. The model
  therefore applies to per-beam pointings without a separate width.

**Published shots with missing quads.** N180917 had one top outer quad missing (Izumi et
al., Phys. Plasmas 28, 022706 (2021), Sec. II, **H**), and the paper makes no correction
because the azimuthal line of sight does not show the distortion. The 2DConA companion of
N220301 dropped a 44.5° quad for the backlighter and the diagonally opposite 44.5° quad to
cancel mode 1. The remaining 44.5° beams received 8/7 of their power, and the residual
Y₂₁ was estimated at Δa₂ ≤ 3.3 µm with no re-pointing (Izumi et al., Phys. Plasmas 30,
032706 (2023), **H**). The report LA-UR-12-22271 (OSTI 1044097, **H**) restores symmetry
and yield within a few percent by re-pointing the seven remaining quads of a cone. That
calculation is for polar direct drive, so it does not test a hohlraum model.

## Model survey and removals (2026-12-22) *derived*

The user asked for a survey of the public models and for the removal of every model that
another model beats in accuracy at no greater cost. The approved removals are listed here
with the measurement behind each. The sections that introduced the removed models remain
as records.

| Removed | Replacement | Measurement |
|---|---|---|
| `RayBypass` modes `:group` and `:none` | `reference = beams` (required) | Response of moved outer cones against `VolumeCBET`: `:group` misses it by 28–32% rms, the reference mode by 1–3% |
| `BubbleAbsorption` `per_cone`, `cone_ratios` | one plane, or the dome | rms against Izumi 2021 Fig. 10a: 0.048 for planes per cone, 0.047 for one plane at half the cost |
| `RosselandTransmission` | `DiffusionTransmission` | 1-D foil energy over 4–9 ns divided by the law's energy, 1.5–3 µm: 0.82–0.90 against 1.06–1.11 |
| Constant gray default of `BurnthroughAlbedo` | `DiffusionTransmission` as default | The same ratio is 0.72–0.78 for the constant |
| `hybride_cbet` | `hybride_cbet_iraum` | Cone-fraction rms over three shots: 0.033 against 0.024 |
| `Float32Matrix`, `storage = Float32` | `HMatrix` (default) | The hierarchical matrix is about twice as fast in a third of the memory, with capsule moments within about 1e-8 |
| `DanteChannel`, `dante1_channels` | `dante1_responses` | A Gaussian channel has no absorption edges, mirror cutoffs, or high-energy tails |
| `AblatingWall` | `WallLossAlbedo` | The l = 1 response to a missing bundle differs by 5% of its value at more than 20 times the cost |
| `TrajectoryRadius` | `ScaledRadius` | Error in R/R0: 0.019 with seven inputs against 0.006 with one |
| `shell_displacement_proxy` | `ablation_pressure_proxy` | Direct drive only, and nothing used it |
| `TemperatureAlbedo` | none | No published table was found for it |
| `linear_transfer`, `tabulated_transfer` | any function | One-line closures that only the tests used |
| `bubble_prediction` | `linked_bubble` | A comparison of two calls, without a measurement to test it |

The ratios of the foil laws are from `examples/tamped_foil.jl energy` at the unscaled
drive. The ranges over both drive scales are in "A diffusion transmission for burned-through
windows".

**Result changes.** With the new foil default, the window tutorial (one 2 mm window, no
gap) loses 21, 14, and 9 kJ for 1.7, 2.5, and 3.6 µm of gold, against 30, 20, and 12 kJ
with the constant fraction. Its flux-weighted P2 change is 0.61, 0.40, and 0.24%, against
0.85, 0.56, and 0.34%. A dome bubble with a fixed `footprint_z` that was built with
`per_cone = false` changes when quads are missing, by up to 0.14 TW of about 8 TW at
5.5 ns. `examples/n221204.jl` for the Zylstra pair now uses `hybride_cbet_iraum`. The
reference-mode ray bypass and the remaining bubbles were compared with the versions before
the removals and are identical to the last bit.

**Two errors found on the way.** `VolumeCBET` put one layer across the LEH plane when the
layer count was odd. With one quad moved by 1 mm, two beams missing, and dz = 0.2 mm, the
largest power error against dz = 0.05 mm falls from 0.31% to 0.019% with a whole number of
layers on each side. The ray-bypass integrator dropped the derivative of its step length,
which depends on the rate. Forward-mode derivatives of a clamped exchange were off by up
to 1.6e-5 relative, and they now agree with central differences to 1e-10 on one cell.

### Evidence on `AblatingWall` and the unused models

The user removed `AblatingWall`, `shell_displacement_proxy` (direct drive is not a reason
to keep it), and the other unused models after this evidence. `callahan_p2_metric`
remains.

**`AblatingWall` with a missing bundle.** N221204's pulse drives a coarse fixed hohlraum
(480 wall elements, no LPI) with and without bundle 31. The table lists the change of the
capsule flux at l = 1 relative to P0. Both ablating walls have 160 gold zones (14 µm) and
no gas or corona, with bands of 1.6 mm. The sector run also splits the bands into six
azimuthal sectors.

| Time (ns) | Closure | Ablating, ring bands | Ablating, sectors |
|---|---|---|---|
| 2 | 1.97% | 1.87% | 1.84% |
| 5 | 1.95% | 2.05% | 2.04% |
| 7 | 1.52% | 1.45% | 1.43% |
| 8 | 1.42% | 1.36% | 1.35% |

The ablating wall therefore changes the response to a missing bundle by about 5% of its
value, and the azimuthal averaging of its bands does not affect the comparison. The two
histories of the closure took 29 s. Those of the ablating wall took 678 s with rings and
1845 s with sectors, with other jobs running. The closure is therefore sufficient for this
use. The effect of the gas and corona on the response was not measured with a thick wall.

**A trap in `zones`.** The zones grow by 4% from a fixed surface mass, so `zones` also sets
the thickness of the slab: 220 zones are 145 µm of gold, 160 are 14 µm, and 120 are 2.8 µm.
A run with 120 zones burned through and gave 334 eV at 8 ns instead of 298 eV, and an l = 1
change of 0.81%. The model did not warn about it. Commit e9d551b5 is the last one that
contains the model.

**`TrajectoryRadius`.** Between 3 and 9 ns its largest error in R/R0 against Kritcher 2024
Fig. 1 is 0.019 for N221204 with seven inputs. The N210808 curve of the same figure, scaled
to the bang time of N221204 (`ScaledRadius`, one input), is within 0.006. That test is
favorable to the scaling, because both capsules have the same drive. `rocket_implosion` on
the measured Dante 1 temperature (4.55 mg, 0.22 mg of fuel) is 0.08–0.10 off without an
offset in temperature. The rocket computes the ablation front, whereas the figure shows the
ablator–fuel interface or the center of mass of the fuel, so its error includes that
difference.

**`callahan_p2_metric`.** Callahan et al., Phys. Plasmas 25, 056305 (2018), fit the
hot-spot P2 of 39 NIF shots with R² = 0.84 and a scatter of ±8 µm. The HYBRID-E design
paper (OSTI 1818404) uses the metric for the late-time P2, because its hohlraum model does
not predict that quantity. The metric is axisymmetric and has no term for a missing
bundle. **H**

**`shell_displacement_proxy`.** Yeamans et al., Nucl. Fusion 61, 046031 (2021), Eq. 3, give
the exponent 0.72 from simulations and 0.71 from experiments. The proxy takes 0.04 s
against 0.3–3 s for `ablation_pressure_proxy`. It applies to direct drive only. **H**

**`TemperatureAlbedo`, `linear_transfer`, `tabulated_transfer`, `bubble_prediction`.** Two
literature searches found no published table of albedo against temperature. Published wall
albedos are against time (Young 2020). The two transfer functions are one-line closures for
`CalibratedTransfer` that only the tests use. `bubble_prediction` runs `linked_bubble` for
two pointings and reports the difference. One search found no published measurement of a
bubble after re-pointing, so its output has no test.

## Uncertainty of the laser–plasma models (2026-12-23) *derived*

ROADMAP item 39. The scaling exponents of the bubble are now fields (`speed_exponent`,
`fill_exponent`, `collision_exponent`), `remake` also copies linked and CBET models with
other parameters, and `ModelEnsemble` with `ensemble_spread` evaluates any result over a set
of models. Results at the default values are identical to the last bit (18 power sets of six
models and two gradients against `f307ce69`).

**Ranges** (`bubble_parameter_ranges`). The evidence is in
`reference/litreview/bubble_drivers.md` §5.

| Parameter | Low, nominal, high | Basis | Confidence |
|---|---|---|---|
| speed (mm/ns) | 0.347, 0.36, 0.372 | statistical error of the fit to Izumi 2021 Fig. 8a | H |
| speed exponent | 0.15, 0.2, 0.30 | shot pairs of Izumi 2021 | M |
| opacity (mm⁻¹) | 0.07, 0.111, 0.158 | measured bubble temperature (low); plane and launch time (high) | M |
| azimuthal width (°) | 11, 15, 18 | phasing of Izumi 2023, one experiment | L |
| collision exponent | −0.26, −0.16, −0.07 | one shot pair of Izumi 2018 | L |
| stagnation (R) | 0.75, 0.80, 0.88 | engineering; Chen 2020 Fig. 15 (high) | L |

The phasing experiment constrains the width and the speed exponent together. The width that
reproduces its 800 µm peak-to-valley modulation is 13.3° at an exponent of 0.2, 17.9° at 0.3,
and 19.5° at 0.36. At 0.12, no width of 10° or more reproduces it. The default pair (0.2,
15°) gives 711 µm.

**Sensitivities** (`examples/lpi_sensitivity.jl`, 0.4 mm mesh, reference albedo, HYDRA cone
powers of N221204 at each time, 24 random members). The table shows changes of the capsule-flux
P2 in % of P0. For the split quads (±0.5 mm), it also shows changes of the l = 2 departure
from the unsplit pointing under the same model.

| Case, time (ns) | P2 | opacity | speed | speed exp. | collision exp. | stagnation | clamp ±8% | CBET model | std |
|---|---|---|---|---|---|---|---|---|---|
| Cylinder, 5.6 | −13.3 | −3.0, +2.6 | ∓1.5 | −0.2, +0.4 | 0 | 0 | ±0.6 | −0.3 to +0.4 | 2.0 |
| Cylinder, 6.1 | −6.7 | −3.3, +2.5 | ∓1.6 | −0.2, +0.5 | ±0.5 | 0 | ±0.4 | −0.2 to +0.6 | 2.1 |
| Cylinder, 7.5 | +2.4 | −1.6, +0.5 | −0.4, +0.2 | ±0.1 | 0 | −1.1, +0.4 | 0 | 0 to +0.2 | 0.9 |
| Frustraum, 5.6 | −9.7 | −1.2, +1.1 | ±0.5 | 0 to +0.1 | 0 | 0 | ±0.3 | −0.3 to 0 | 0.8 |
| Frustraum, 7.5 | −3.4 | −1.4, +0.8 | −0.6, +0.5 | 0 to +0.1 | 0 | −0.1, 0 | 0 | 0 to +0.1 | 0.7 |
| Split, 5.6 | −13.1 | −2.5, +2.2 | ±1.2 | +0.1, −0.2 | 0 | 0 | ±0.6 | −2.0 to +2.1 | 2.1 |
| Split, departure, 5.6 | 0.23 | +0.6, 0.0 | ±0.3 | +0.3, +0.2 | 0 | 0 | 0.0 | +0.7 to +1.2 | 0.6 |
| Split, departure, 6.1 | 1.83 | −0.1, −0.1 | 0.0 | −0.4, +0.8 | ±0.7 | 0 | ±0.1 | −0.4 to +1.2 | 0.7 |

> **Frustraum rows superseded (2026-12-25).** They are for a waist radius of 4.88 mm and the aims
> derived with it. With 4.63 mm and the new aims ("Frustraum cone pointing: derived" in
> `gui_cad.md`), P2 is −8.5% at 5.6 ns and −0.6% at 7.5 ns, and the std is 1.2% and 0.8%. At
> 5.6 ns the opacity changes P2 by −1.9 and +1.6%, and the speed by ±0.7%. At 7.5 ns the changes
> are −1.5 and +0.6% for the opacity and −0.6 and +0.3% for the speed. The rerun also includes the
> changes of the models since the table was computed.

- The azimuthal width changes P2 by at most 0.1% of P0 in every case, and it changes the
  departures by at most 0.05%. This includes the case with one 50° quad missing, whose
  departures are 0.9–1.1% (l = 1) and 0.4–0.5% (l = 2) with a standard deviation of
  0.01–0.09%. For one missing quad, the speed exponent matters more (+0.13% at l = 1).
- Moving the clamp over its ±29% error along the correlation of the calibration, with the
  inside multiplier in inverse proportion, changes P2 by less than 0.1%. The product of the
  two is what the transfer depends on here.
- The form of the overlap matters only when the pointing leaves that of the calibration. It
  is the largest term for the split quads and is small for the pointings without a split.
- The cone-averaged CBET model remains in the comparison to show this effect. It ignores the
  pointing, so its deviation is not an uncertainty of `GaussianOverlap`.
- The collision exponent acts only during the ±0.2 ns of the ridge stop around `collision`.

**Check against results outside the calibrations** (`examples/lpi_ensemble_check.jl`, 24
random members). The spread contains some of these results and misses others. The table of
symcap shifts below used the N170827 pulse and one conversion for both capsule sizes. The
section "Ablator plasma and the capsule radius" replaces it, and the script now computes the
new table.

| Izumi 2018 and 2021, hot-spot P2 shift (µm) | Nominal | Spread | Measured | Contained |
|---|---|---|---|---|
| 1.5× picket energy | −23.2 | −34.2 to −14.6 | −24 to −21 | yes |
| 0.15 mg/cm³ fill | +12.6 | −2.2 to +23.3 | +10 to +15 | yes |
| Split quads (0.73× fluence) | +17.8 | +10.5 to +25.8 | +10 to +16 | yes |
| 1.18× capsule radius | −9.7 | −12.9 to −6.0 | −24 to −21 | no |

The tip speed and the absorption are fitted to these shots, and their hot-spot shapes are
not. The outer aims of the comparison were chosen earlier to put the bubble plane at the
3.0 mm of the platform, so the check is only partly independent. The bubble hardly responds
to the capsule radius before the collision, and no parameter of the ensemble moves that
shift by more than 2.7 µm. The missing part is therefore in the form of the model.

N221204, P2/P0 (%) against the HYDRA curve of PRE 109 Fig. 10, with the uniform backscatter
cut, a coarse mesh, `picket_ratio` 0.8–1.5, clamp ±8%, and two CBET calibrations:

| t (ns) | 2.0 | 4.0 | 4.5 | 5.0 | 5.5 | 6.0 | 6.5 | 7.0 | 7.5 | 8.0 | 8.5 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Nominal | −2.0 | 1.3 | −5.2 | −14.3 | −17.4 | −7.4 | 3.4 | 8.0 | 8.8 | 7.6 | 4.6 |
| Lowest | −2.0 | 1.0 | −6.6 | −18.1 | −21.9 | −15.8 | −3.4 | 0.5 | 3.8 | 5.8 | 2.7 |
| Highest | −1.3 | 1.9 | −0.2 | −10.6 | −8.8 | 5.3 | 10.2 | 11.8 | 10.5 | 8.7 | 5.4 |
| Fig. 10 | −0.1 | −1.8 | −9.2 | −10.0 | −16.9 | −11.9 | −4.5 | 4.6 | 10.5 | 9.5 | 10.9 |
| Contained | no | no | no | no | yes | yes | no | yes | yes | no | no |

The spread contains 4 of 11 times. The misses at 5.0 and 8.0 ns are about equal to the
reading error of the curve or smaller (1.0 and 0.8), and the others are larger. Three observations follow:

- At 2–4.5 ns the bubble is thin and the spread is narrow, so the difference of 1–4% comes
  from terms outside the ensemble. The cone fraction in the foot, which is read from
  a published figure, and the wall conditions are candidates (L).
- The swing depends mostly on the picket fluence ratio (up to 9.3% of P0 at 6 ns), which is
  an input of the design and not a constant of the model. The opacity (4.4%), the CBET
  calibration (3.5%), and the speed (2.7%) come next.
- The curve is a simulation. It is also not independent of the CBET calibration, which is
  fitted to Fig. 9b of the same run.

The spread is therefore a lower bound on the uncertainty of an absolute P2 history. The
subsection "Error in the form of the models" below adds the missing part. For a
difference between two pointings, the only data are the split-quad and picket shifts above,
which the spread contains.

## Ablator plasma and the capsule radius (2026-12-23) *derived*

ROADMAP item 39. The bubble alone gives a hot-spot P2 shift of −7 µm for the 1.18× capsule
of Izumi et al. (2018, 2021), and the measured shift is −26 µm. `ablator_plasma` and
`AblatorAbsorption` (`src/ablator.jl`) add the plasma ablated from the capsule. They give
−21 µm with an impulse weight, for which the bubble alone gives −4 µm. The model is opt-in,
and results without it are unchanged.

**Data** (`izumi2021_symcaps`, `izumi2021_pulses`). The core P2 values are the vector
graphics of Izumi 2021 Fig. 5a (H). The pulse is read from the rendered Fig. 3a (about 5 TW,
M). The outer capsule radii are 0.908 and 1.068 mm, and the thicknesses are 64 and 68 µm.
Izumi 2018 Fig. 6 gives +5.6 µm instead of 9.4 µm for the base shot.

> **Superseded** (2026-12-24) by "Conversion from the flux P2 to the hot-spot P2". The value of k is
> too small by a factor of about 2, so every hot-spot P2 change below is too small.

**Conversion.** Izumi 2021 scale the core P2 with the distance traveled. The conversion is
therefore M (k (F − F₀) + 9.4 µm), where M is the ratio of the capsule radii, F is the
weighted flux P2 (%), and k follows from 2.7 µm per 1% cone fraction. F has the impulse weight
P0 (t_bang − t) over 2.75–6.0 ns, with bang times of 7.8 and 8.5 ns (*derived*, not from the
paper). The tables of the first version used the weight t_bang − t from 4.5 ns, a constant
peak power, and an ablator plasma heated by all inner light. The next table shows why the
arbitrary start time was removed. The earlier tables omitted M and the weight.

| Weighted mean (rms error of six shots, µm) | Bubble alone | With ablator |
|---|---|---|
| equal power, from 3.5 ns | 14.7 | 9.0 |
| equal power, from 4.0 ns | 13.5 | 7.1 |
| equal power, from 4.5 ns (first version) | 12.1 | 7.2 |
| equal power, from 4.75 ns | 11.4 | 10.1 |
| equal power, from 5.0 ns | 10.7 | 16.0 |
| equal power, from 5.25 ns | 10.3 | 26.6 |
| impulse weight, from 2.75 ns (adopted) | 14.0 | 8.6 |

All rows have the ablator plasma heated by the light behind the bubble. The first version
used all inner light and gave 7.0 µm instead of 7.2 µm. Late windows exaggerate the ablator
effect, because the flux P2 of the large capsules increases by 8–13% of P0 between 5.0 and
5.5 ns.

**Model.** The rocket model (`RocketModel()`) supplies the ablated mass and the front. Five
independent radial sectors have 1D Lagrangian hydrodynamics with flux-limited conduction and
heating by the traced inner beams. Each sector ends at the cylindrical wall plasma. Two
simpler versions failed. Straight rays overestimate the absorption (72% against 46% at an
impact parameter of 1.8 mm), and a single sphere applies the stagnation at the waist to all
directions.

| Parameter | Value | Basis | Confidence |
|---|---|---|---|
| flux limit | 0.15 | Izumi 2021 for the ablator plasma. Meezan et al. (LLNL-JRNL-810684, OSTI 1738889) exclude 0.03 in the carbon, because the inner spots are then too bright | M |
| wall speed (mm/ns) | 0.13 | chosen near the contact radius of Izumi 2021 at 5.4 ns: 2.15 and 2.19 mm computed, 2.1 and 2.19 mm published | L |
| ablation rate | `RocketModel()` | Weber et al., fitted to N240210 | M |
| radiation temperature | flux balance | assumed wall albedo history (0.3 to 0.9) | L |
| optical-depth multiplier | 0.7–1.4 | engineering estimate of all errors, including the Langdon reduction (10–18%) | L |

No parameter was adjusted to a measured hot-spot shape. The computed electron temperature at
the waist and 2.0 mm is 2.0–2.1 keV at 5–5.4 ns. The published dot measurement between the
capsule and wall is 2.7 ± 0.4 keV (APS DPP 2018 GP11.98, read only as a search excerpt, L).

**Checks.** The traced rays agree with the radial quadrature of the corona module to 1e-3,
and the strong shock ahead of a piston has the exact density, speed, and temperature within
2%. The shock test exposed a 3.4% error from the viscous heating at the old velocities, which
is corrected. The absorption changes by up to 0.01 between 360 and 480 zones up to 5.8 ns. At
120 zones the error reaches 0.06 at that time. With interpolated nodal gradients, the
derivative to the aim agrees with central differences (−0.22190 against −0.22196 mm⁻¹).
Piecewise constant gradients gave jumps with the aim.

A 2D design-code simulation with the 0.3 mg/cm³ fill transmits about 50% of the inner power
to the waist at 5 ns (Meezan et al., text of Sec. I, H; the caption of their Fig. 1 states
LASNEX, and the text states HYDRA). The bubble alone transmits 77%, and the bubble with the ablator
transmits 61%. The rest includes the helium and window plasma, which the package omits.

**Seven symcaps** (`examples/lpi_ensemble_check.jl izumi`, 24 members with the bubble ranges
above and the multiplier).

> **Superseded** for N180117 and N180917 by "Thin-wall signals and the split pointing", which
> also moves the cones of these shots, and for the aims by "Outer aims and the response to the
> outer pointing". The current table is in "Conversion from the flux P2 to the hot-spot P2".

| Shot | Change | Measured (µm) | Bubble alone | With ablator | Spread | Contained |
|---|---|---|---|---|---|---|
| N170427 | base | 9.4 ± 2.3 | reference | reference | | |
| N171212 | picket 1.5× | −16.0 ± 1.4 | −0.8 | −3.7 | −8.4 to 0.2 | no |
| N180102 | capsule 1.18× | −16.9 ± 0.5 | 5.0 | −11.4 | −14.5 to −8.5 | no |
| N180103 | fill 0.15 mg/cm³ | 17.8 ± 1.6 | 11.6 | 14.2 | 13.0 to 16.1 | no |
| N180117 | split quads | 23.0 ± 1.2 | 15.4 | 16.0 | 13.4 to 19.0 | no |
| N180705 | capsule, fill | −11.3 ± 1.0 | 8.1 | −5.0 | −7.6 to −2.4 | no |
| N180917 | capsule, fill, split | 17.0 ± 3.6 | 15.8 | 4.3 | −1.4 to 9.1 | no |

- The rms difference of the six shots falls from 14.0 to 8.6 µm. The two shots with a larger
  capsule and unsplit quads improve by 16 and 13 µm, and N180917 becomes worse by 12 µm.
- The spread contains no shot. The first version stated four of six, which depended on its
  window from 4.5 ns. The computed changes from the base shot are smaller than the measured
  changes for five shots, and the change for N180917 has the wrong sign (−5 against +8 µm).
- N180917 lacked one top outer quad. Its higher cone fraction would add about 2 µm, which
  does not explain the 13 µm. On N180705 one outer quad fired 1 ns early. The large effect
  of splitting in the measured pair (28 µm) is larger than the 9 µm of the model.
- The thin-wall signal at 5.35 ns falls to 0.40 of the base for N180102. An earlier run with
  120 zones and the I³ response of the paper gave 0.38, and the bubble alone gave 1.10.
  The signals of N180705 (1.57) and N171212 (0.55) are not reproduced (0.51 and 0.31).

**N221204 becomes worse** (`examples/lpi_ensemble_check.jl n221204`). P2/P0 (%) with the
uniform cut and the coarse mesh:

| t (ns) | 2.0 | 4.0 | 4.5 | 5.0 | 5.5 | 6.0 | 6.5 | 7.0 | 7.5 | 8.0 | 8.5 | rms, 4.5–8.5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Fig. 10 | −0.1 | −1.8 | −9.2 | −10.0 | −16.9 | −11.9 | −4.5 | 4.6 | 10.5 | 9.5 | 10.9 | |
| Without ablator | −2.6 | 1.2 | −5.3 | −14.3 | −17.4 | −7.4 | 3.4 | 8.0 | 8.8 | 7.6 | 4.6 | 4.4 |
| With ablator | −1.3 | 5.0 | 1.1 | −6.6 | −9.8 | 1.1 | 11.2 | 12.2 | 10.7 | 8.8 | 5.6 | 8.6 |

The time steps resolve the foot from 0.8 ns. With the first step at 2.0 ns, the rms with the
ablator is 8.1%. The ablated plasma is sensitive to the foot temperature: a script that
extended the 165 eV of 3.5 ns back to 0.8 ns raised the change of the mean P2 from 6 to 9% of
P0. The basecamp foot temperature is an assumption (L), so this is a real uncertainty.

### N221204 with the inputs of HYDRA

One-off runs on the coarse mesh replaced one input at a time (*derived*). The rms values are
from 4.5 to 8.5 ns, with the ablator plasma after the slash.

| Run | rms (% of P0) |
|---|---|
| models of the benchmark | 4.4 / 8.1 |
| post-transfer cone powers of PRE 109 Fig. 9 instead of the CBET model | 4.3 / 8.0 |
| also the bubble fitted to HYDRA's tips (Izumi 2021 Fig. 8b: 0.3425 mm/ns, delay 0.125 ns, opacity 0.146) | 4.3 / 8.1 |
| Fig. 9 powers, picket ratio 1.2 | 4.8 / 8.4 |
| Fig. 9 powers, opacity 0.079, for Te increasing with the larger inner power | 3.8 / 6.9 |
| Fig. 9 powers, bubble and collision 0.3 ns later | 3.6 / 6.2 |
| Fig. 9 powers, bubble and collision 0.6 ns later | 4.6 / 3.8 |
| Fig. 9 powers, bubble and collision 1.0 ns later | 7.5 / 2.3 |
| benchmark models, refracting dome bubble (`ne_tip = 0.036`) | 3.4 / 8.5 |

- **The picket ratio does not contain the ablator effect.** The outer energy in the first ns
  is 26.5 kJ on the basecamp (`izumi2021_pulses`) and 43.3 kJ delivered on N221204, or 47.1 kJ
  in Fig. 9. The ratio is 1.19–1.30 with the 0.73 of split quads and 1.6–1.8 without it. The
  hand-set 1.1 is therefore low, and a correction increases the difference.
- **The CBET model and the bubble trajectory are not the cause.** The substitutions change
  the rms by 0.1–0.2%.
- **The excess loss is late.** With the ablator plasma and no ridge stop, Fig. 10 requires a
  bubble transmission of 0.94, 0.89, 0.86, 0.85, and 0.56 at 5.0, 5.5, 6.0, 6.5, and 7.0 ns.
  The model has 0.84, 0.72, 0.55, 0.36, and 0.17.

**A test without HYDRA.** The base symcap has a hot-spot P2 of 9.4 µm, so the flux P2 for a
round core follows from its flux and k. The measured hot-spot P2 of N221204 is 0.3 µm. Its
impulse-weighted flux should agree with this value if the models are correct on both platforms.

| Impulse-weighted flux P2 (%) | Round core, basecamp | N221204 | Difference |
|---|---|---|---|
| Bubble alone | −4.0 | −2.4 | 1.6 |
| With ablator | −1.7 | 3.5 | 5.2 |

Fig. 10 has −3.8%. The ablator plasma adds an offset of about 2% on the basecamp, which a
comparison with a reference shot removes, and about 6% on N221204. The multiplier 0.7–1.4,
opacity 0.07–0.158, and a 0.3 ns later bubble change the difference with the ablator by about
2% at most and do not remove it. The test assumes one relation between flux and core shape for
a gas-filled and a cryogenic layered capsule (L), and this error is not known.

**Conclusion.** The bubble and ablator plasma together remove too much inner power on
HYBRID-E (M). The measured shape supports this result, and not only the simulation. The
independence of the two models was the first candidate, because the bubble moves through
helium, not against the ablator plasma, and a slower bubble gives the correct history. The
next subsection excludes it. A delay of 1 ns also puts the tip at 1.6 mm at 6 ns, against
1.85 ± 0.1 mm for N210808 (PRE 109 Fig. 1a). The value is not adopted, because Fig. 10 is a check and not
a fit target. The tip positions of the large-capsule symcap N180102 agree with those of the
base shot to 0.05 mm, which is evidence against a strong slowing on the basecamp.

**Decision.** The bubble models and every default remain without the ablator plasma. It is
suitable for the change of P2 with capsule size in one hohlraum. It is not suitable for an
absolute P2 or for a comparison of hohlraums with different sizes.

### Coupling of the bubble to the ablator plasma

One-off runs added one interaction at a time (*derived*). None is adopted, because no
interaction improves both platforms. The columns are the N221204 rms difference from Fig. 10
over 4.5–8.5 ns, the impulse-weighted flux P2 of N221204 (Fig. 10 has −3.8%), and the rms
difference of the six varied symcaps.

| Run | N221204 rms (%) | N221204 weighted P2 (%) | Symcaps (µm) |
|---|---|---|---|
| bubble alone | 4.4 | −2.4 | 14.0 |
| with ablator | 8.6 | 3.5 | 8.6 |
| with ablator, no ridge stop | 7.4 | 2.6 | 10.2 |
| no ridge stop, plasma removed from the volume of the bubble | 7.1 | 2.2 | not run |
| outer beams also heat the plasma | 8.6 | 3.4 | 8.7 |
| plasma confined by the bubble surface | 10.3 | 5.3 | 9.7 |
| plasma confined, no ridge stop | 9.2 | 4.3 | 10.0 |
| plasma confined, tip slowed by the ram pressure | 10.2 | 5.0 | not run |
| conduction to a cold wall | 19.1 | 12.6 | 24.0 |
| conduction to a cold wall, conducted power added to the inner beams | 6.9 | 1.2 | 12.3 |

- **Momentum.** The plasma presses on the tip with p + ρ(u + v_b)², where u is the computed
  flow speed along the hohlraum radius. The gold has a density of 0.036 n_c at the wall, a
  thickness of 0.9 mm, and radial convergence. The flow reaches the tip between 5.5 and 6 ns.
  The tip lag of N221204 is 0.006, 0.029, 0.072, and 0.134 mm at 6.0, 6.5, 7.0, and 7.5 ns.
  A bubble 0.6–1.0 ns later, which removes the difference, corresponds to a lag of
  0.2–0.3 mm. The mass of the gold (L) would have to be wrong by more than a factor of 10 to
  give this lag at 6 ns.
- **Check of the momentum estimate.** For the basecamp, the lag at 6 ns is 0.007 mm with the
  0.908 mm capsule and 0.041 mm with the 1.068 mm capsule. Izumi 2021 measure a difference
  of 10 ± 30 µm between the tips of the two capsule sizes and attribute it to the geometric
  isolation of the tips. The estimate agrees with this value.
- **Confinement.** Sectors that meet the bubble end at a parabolic dome with a half-width of
  0.9 mm instead of the wall. The boundary speed was limited to 1.5 mm/ns where the dome first
  cuts a sector, which pushes all of the helium inward. The result is therefore an upper bound.
  Confinement increases the density and the absorption, so its sign is wrong for N221204.
- **Energy.** Conduction to a wall at the radiation temperature is an upper bound, because the
  gold corona is hotter. At 5 ns it lowers the temperature at the waist and 2.0 mm from 1.9 to
  1.3 keV, against 2.7 ± 0.4 keV measured (L). It also lowers the basecamp transmission from
  59 to 16%, against about 50% in the simulation of Meezan et al.
- **Ridge stop.** The ridge stop and the stagnated ablator plasma partly represent the same
  layer. Removing the ridge stop improves N221204 and makes the symcaps worse, so the data do
  not decide between the two.

**Conclusion.** The interaction of the bubble with the ablator plasma does not explain the
excess loss on N221204 (M). The remaining difference is in the absorption of the bubble or of
the ablator plasma, and the next subsection tests the bubble.

### Scaling of the bubble optical depth

The opacity is calibrated only to the simulated absorption of the basecamp bubble (Izumi 2021
Fig. 10a). One-off runs tested whether its scaling to N221204 explains the excess loss
(*derived*). It does not, and the model is unchanged.

**Required change.** The bubble transmissions listed above are averages over all inner light.
The unclipped fraction follows from the model, and the remainder gives the optical depth τ of
the clipped light with the ablator plasma and no ridge stop.

| t (ns) | Tip depth (mm) | Clipped fraction | Model τ | Required τ | Ratio | Factor in Te |
|---|---|---|---|---|---|---|
| 5.0 | 1.60 | 0.37 | 0.56 | 0.18 | 3.2 | 2.2 |
| 5.5 | 1.78 | 0.53 | 0.75 | 0.23 | 3.2 | 2.2 |
| 6.0 | 1.96 | 0.70 | 1.03 | 0.22 | 4.6 | 2.8 |
| 6.5 | 2.15 | 0.82 | 1.51 | 0.20 | 7.5 | 3.8 |
| 7.0 | 2.33 | 0.92 | 2.29 | 0.65 | 3.5 | 2.3 |

- **Depth and convergence are excluded.** At 6 ns the tip depth is 1.96 mm on both platforms,
  within the calibrated range. The model already has a lower τ on N221204 (1.03 against 1.54)
  because the convergence is smaller. The basecamp simulation absorbs 55% of the inner power
  at this depth, and N221204 would have to absorb 14%.
- **Temperature would have to increase 2 to 4 times.** The basecamp gold is at 4–5 keV
  (Izumi 2021, and LASNEX in Meezan et al., OSTI 1738889, Figs. 11 and 12), so the required
  value is about 10 keV or more. No published value is this high.

**Temperature law.** Three loss terms balance the inverse bremsstrahlung heating Z n² I/Te^1.5
of a thin bubble. Free-free emission gives τ ∝ I^−0.75, and a radiative loss independent of Te
gives I^−1. Flux-limited conduction gives I^−0.5 with a dependence on the density. The
simulated Te of Meezan et al. Fig. 12 (read by eye, ±0.1 keV, L) is the same for fills of 0.15
and 0.3 mg/cm³, which agrees with the radiative terms. Between 3.5 and 5.9 ns it increases as
the total power to the 0.85–0.95, or as the inner power to the 0.7–0.8. The two powers rise
together, so this history does not distinguish them. The temperature map of Fig. 11 does. The
bubble and the helium are nearly isothermal (4.2–4.7 keV), although the outer beams heat
only the base of the bubble. Conduction therefore distributes the heat, and the total power is
the better variable (M). The total power of N221204 is not higher than that of the basecamp
(380–390 against 396 TW), and its inner power is up to 1.9 times higher.

| Opacity law | N221204 rms, bubble / with ablator (%) | Symcaps rms, bubble / with ablator (µm) | Fig. 10a rms |
|---|---|---|---|
| constant (model) | 4.4 / 8.6 | 14.0 / 8.6 | 0.016 |
| inner power^−0.75 | 4.0 / 7.4 | 14.3 / 9.0 | 0.028 |
| inner power^−1 | 4.2 / 7.1 | 14.4 / 9.1 | 0.033 |
| total power^−1 | 4.6 / 9.0 | not run | not run |
| total power^−1.4 | 4.7 / 9.2 | not run | not run |

The inner power improves N221204 and not the calibration data, and it contradicts the
isothermal map. It is not adopted, because the improvement on Fig. 10 would be the only
reason. The total power has the better basis and changes little.

**Ablator temperature.** The map of Fig. 11 also shows 3–3.5 keV in the ablator plasma near
the waist at 5 ns, next to gold at 3.5–4 keV. `ablator_plasma` has no heat flux from the gold
and gives 1.2–2.2 keV between 1.8 and 2.2 mm. With a gold boundary at the temperature of
Fig. 12, scaled with the total power to the 0.9, it gives 2.6–3.6 keV. The value at 2.0 mm is
3.3 keV, against 2.7 ± 0.4 keV measured (L). The basecamp transmission at 5 ns increases from
0.59 to 0.65, away from the 0.50 of the simulation. The rms of N221204 changes from 8.6 to
8.1%, and the rms of the symcaps from 8.6 to 9.0 µm. The model is colder than the simulation,
but this error does not cause the excess loss, because the inner beams heat the plasma to
about 3 keV on N221204 after 6 ns. The boundary is not adopted.

**Total transmission.** Without the ablator plasma and the ridge stop, the transmission that
Fig. 10 requires is the total of all inner losses, whatever their cause.

| t (ns) | 5.0 | 5.5 | 6.0 | 6.5 | 7.0 | 7.5 |
|---|---|---|---|---|---|---|
| Required total | 0.77 | 0.73 | 0.66 | 0.52 | 0.23 | 0.01 |
| Bubble model alone | 0.84 | 0.72 | 0.55 | 0.36 | 0.17 | 0.08 |
| Bubble and ablator models | 0.64 | 0.54 | 0.36 | 0.19 | 0.07 | |

The bubble alone is within 0.16 of the required total at every time, and it already absorbs too
much at 6.0 and 6.5 ns. The simulation therefore leaves almost no loss for the ablator plasma on
N221204, although the basecamp symcaps with large capsules need one.

**Conclusion.** Neither the bubble scaling nor the ablator temperature explains N221204. The
remaining candidates are the treatment of the power absorbed in the ablator plasma, which the
model removes from the drive, and an offset of the flux P2 that has another cause than the inner
loss. Returning conducted power to the inner beams improved N221204 (6.9%) and made the symcaps
worse (12.3 µm). The public data do not separate these candidates. The difference between the
models with and without the ablator plasma is therefore a measure of the error in the form of
the models.

### Error in the form of the models

`InnerLossError(model, shift)` adds `shift` to the log-odds of each inner transmission T, so
log(T/(1 − T)) increases by `shift`. The bubble transfer to the outer beams scales with the
total inner loss of the hemisphere, and power is conserved. The log-odds keep T between 0 and
1 and make the error small where the loss is almost none or almost complete. An error of P2
itself, in % of P0, would apply equally to the foot and to the peak and would not change the
drive or the wall. A shift of zero reproduces the enclosed model to the last bit.

**Calibration** (`examples/lpi_ensemble_check.jl izumi`). For each symcap except the base shot,
bisection finds the shift that reproduces the measured core P2. The base shot has a shift of
zero, so the values are errors of a change from a known design (*derived*, M).

> **Superseded** for N180117, N180917, and the rms by "Thin-wall signals and the split pointing", and
> for all shifts and ranges by "Conversion from the flux P2 to the hot-spot P2".

| Shot | Bubble alone | With ablator |
|---|---|---|
| N171212 | −0.88 | −0.54 |
| N180102 | −1.05 | −0.19 |
| N180103 | 0.59 | 0.19 |
| N180117 | 1.00 | 0.38 |
| N180705 | −0.97 | −0.23 |
| N180917 | 0.10 | 0.52 |
| rms | 0.83 | 0.37 |
| range, ±√3 rms | ±1.45, used as ±1.4 | ±0.65 |

- The range is the half-width of the uniform distribution that `ModelEnsemble` samples. Each
  shot is within the range of the other five, but a uniform range from an rms contains
  almost any similar set of values. This is a weak check.
- Six values determine the rms to about 30%. The rms includes the parameter uncertainty and
  the reading errors, which were not subtracted. The measurement errors (0.5 to 3.6 µm) are
  small against the 14 µm rms residual of the bubble.
- With the bubble alone, the core P2 of the six symcaps changes by −20 to −38 µm at a shift of
  −1.45 and by +10 to +18 µm at +1.45. With the ablator, it changes by −14 to −20 µm at −0.65
  and by +11 to +17 µm at +0.65. The error of the bubble is asymmetric because most light
  passes the bubble, so the loss can increase more than it can decrease.

**Check on N221204** (`examples/lpi_ensemble_check.jl n221204 22`, 40 members without the
ablator plasma, P2/P0 in %). The range and the form of the error were fixed before this run,
and no N221204 result is part of them.

| t (ns) | 2.0 | 4.0 | 4.5 | 5.0 | 5.5 | 6.0 | 6.5 | 7.0 | 7.5 | 8.0 | 8.5 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Shift −1.4 | 0.0 | 1.2 | 4.6 | 10.6 | 15.8 | 13.6 | 7.6 | 3.4 | 1.4 | 0.7 | 0.6 |
| Shift +1.4 | 0.0 | −0.3 | −1.4 | −4.1 | −8.2 | −10.6 | −9.6 | −7.3 | −4.0 | −2.3 | −1.9 |
| Lowest | −2.0 | 0.9 | −6.9 | −19.0 | −25.6 | −19.8 | −7.5 | −2.4 | 2.2 | 2.7 | 0.2 |
| Highest | −1.3 | 2.9 | 2.9 | −3.1 | 0.5 | 9.3 | 12.1 | 12.2 | 10.7 | 8.8 | 5.5 |
| Fig. 10 | −0.1 | −1.8 | −9.2 | −10.0 | −16.9 | −11.9 | −4.5 | 4.6 | 10.5 | 9.5 | 10.9 |
| Contained | no | no | no | yes | yes | yes | yes | yes | yes | no | no |

The first two rows are changes from the nominal member. The spread contains Fig. 10 at all six
times from 5.0 to 7.5 ns, against four of these six without the error. The other five times
have little loss or almost complete loss, so their differences have another cause.

| Impulse-weighted flux P2 of N221204 (%) | Low shift | Nominal | High shift | Fig. 10 | Round core, basecamp |
|---|---|---|---|---|---|
| Bubble alone, ±1.4 | 5.0 | −2.4 | −8.5 | −3.8 | −4.0 |
| With ablator, ±0.65 | 6.8 | 3.5 | 0.4 | −3.8 | −1.7 |

The range of the bubble contains both references, and the range with the ablator contains
neither. The second range is valid only for changes within the hohlraum of the symcaps, as
the decision on the ablator plasma above states. The weighted mean of the bubble has a
half-range of about 7% of P0. This is the accuracy that the public data support for the P2 of
a new design without a tuning shot, and it is not a consequence of the parameter values.

**Use.** For the change from a reference with a measured shape, the reference has no shift. A
common shift in both designs cancels most of the error and would understate it.

### Test on the symcaps in a 6.2 mm hohlraum

> **Superseded** for the computed hot-spot P2 by "Conversion from the flux P2 to the hot-spot P2".

**Data** (`berzakhopkins2018_symcaps`, `berzakhopkins2018_pulses`). Five HDC symcaps of Berzak
Hopkins (LLNL-CONF-753728, OSTI 1762874, H) differ in fill, cone fraction, pulse length,
picket, and outer pointing. The powers are digitized from the raster Fig. 6. Their energies of
1.49 and 1.60 MJ have no published value for comparison. N170827, a later layered shot with the
same target, has 1.80 MJ in the request of Young et al. (2020) at a higher peak power (455
against 410 TW).

**Method** (`examples/lpi_ensemble_check.jl midscale 12`). The predictions are changes from the
first shot, N170206. The bubble defaults, the ranges of the loss error, the bang time, the
aims, and the conversion from flux to core P2 were fixed before the first run. The measured
values were known, so the test is blind only in this sense. The conversion is the value of the
Izumi base shot times the capsule-radius ratio. Three inputs are assumptions (L): aims scaled
from the calibration platform, a bang time of 8.1 ns, and a P2 error of 4 µm. The two rows
"no absorption" and the table of single changes were added after the first comparison.

| Core P2 (µm) | N170206 | N170417 | N170702 | N170731 | N170926 | rms |
|---|---|---|---|---|---|---|
| Measured | −7.4 | −0.7 | 2.4 | 7.6 | 19.2 | |
| No change | ref. | −7.4 | −7.4 | −7.4 | −7.4 | 16.4 |
| Fit of Callahan et al. (2018) | ref. | 16.7 | −0.1 | −12.5 | −7.4 | 18.8 |
| No absorption | ref. | 1.9 | 1.9 | 6.0 | 8.5 | 5.6 |
| Bubble alone | ref. | 4.8 | 2.8 | 2.4 | 6.3 | 7.5 |
| With ablator | ref. | 3.0 | 3.6 | 4.0 | 9.0 | 5.7 |
| Required shift, bubble alone | | −0.33 | −0.02 | 0.30 | 0.83 | 0.47 |
| Required shift, with ablator | | −0.15 | −0.05 | 0.16 | 0.49 | 0.27 |

- **Range of the loss error.** Both ranges contain all four shots, and the required shifts are
  smaller than on the calibration shots (0.83 and 0.37 rms). The ranges therefore remain valid
  for changes within a second hohlraum size. They were not narrowed, because this series is a
  check and not a calibration (H for the comparison).
- **Absorption models.** The series does not test them. A calculation without absorption is as
  accurate, because most of the change follows from the cone fraction and the pointing. An
  error of 4 µm per shot alone causes an rms of 5.7 µm, so the differences between the three
  models are not significant. On the Izumi symcaps, where the capsule, fill, and picket vary,
  the rms is 18.3 µm without absorption, 14.0 µm with the bubble, and 8.6 µm with the ablator.
- **Assumptions.** Bang times of 7.8 and 8.4 ns, aims that move with the entrance hole, and a
  conversion computed at 6.2 mm change the rms to 6.7–8.1 µm (bubble) and 5.0–6.5 µm (ablator).
- **Change of the hohlraum size.** Predictions from the 5.75 mm shot N170427 are too prolate
  for the first shot, by 9.1 µm with the bubble and 5.9 µm with the ablator. Kritcher et al.
  (2018, OSTI 1463835) also needed a larger correction of the cone fraction in HYDRA for this
  platform than for the 5.75 mm platform (H).

| Change of core P2 (µm) | No absorption | Bubble | With ablator | Paper |
|---|---|---|---|---|
| Cone fraction of N170702 | 9.3 | 10.2 | 11.0 | 9.8 measured |
| Fill 0.45 mg/cm³ | 0.0 | 2.1 | −0.6 | −3.1 measured |
| Longer pulse | −0.6 | −5.1 | −6.2 | −4 estimated |
| 44° beams 0.35 mm inward | 4.7 | 4.7 | 6.5 | 9 expected |
| Lower picket | 0.4 | 2.9 | 3.1 | 7 estimated |
| Outer beams 0.10 mm inward | 2.1 | 1.0 | 1.9 | 5 expected |

**Outer pointing.** In this comparison, the response to the outer pointing is 2 to 5 times
smaller than the 5 µm of P2 per 100 µm that the paper states from earlier experiments. Its
Fig. 5b does not show this slope, because the cone fraction changed in the same shots. The next
subsection finds that the assumed aims cause most of the difference.

### Outer aims and the response to the outer pointing

> **Superseded** for the computed hot-spot P2 and the responses by "Conversion from the flux P2 to
> the hot-spot P2". The aims remain.

**Aims of the calibration platform.** The outer aims used above (5.68 mm for 44.5° and 5.55 mm
for 50°) were chosen to place the bubble at 3.0 mm. Fig. 4b of Izumi et al. (2021) shows the
calculated wall intensity of the platform at 0.5 ns, before the wall moves, and had not been
used. A fit of the two aims and the two cone powers to the traced curve
(`izumi2021_wall_intensity`) results in 5.56 and 5.30 mm, with spots centered at 2.65 and
2.91 mm. The rms difference is 0.005 for a peak of 0.865 (10¹⁴ W/cm²), and it is 0.07 for
aims 0.1 mm farther out and 0.24 for the example pointing of 5.20 and 5.01 mm (H for the
curve, M for the aims). The good agreement also checks the phase-plate spots and the deposition
against an independent calculation.

`basecamp_picket_fluence` and `lpi_ensemble_check.jl` now use these aims. The mean picket
fluence of the platform increases by 1.4%, which changes the bubble speed at a given picket by
0.3%. The bubble calibration has a fixed footprint of 3.0 mm and does not change.
`examples/izumi2018_trends.jl` still uses 5.20 and 5.01 mm, which the curve excludes.

**Effect on the symcaps.** The fit uses no measured shape. It was made after the first
comparison, so the corrected results are not predictions in the sense of the previous
subsection. The table shows the rms error of the changes of core P2 (µm).

> **Superseded** for the Izumi shots by "Thin-wall signals and the split pointing".

| Series and aims | No absorption | Bubble | With ablator |
|---|---|---|---|
| Izumi (six shots), earlier aims | 18.3 | 14.0 | 8.6 |
| Izumi (six shots), fitted aims | 18.4 | 14.1 | 7.9 |
| 6.2 mm (four shots), earlier aims | 5.6 | 7.5 | 5.7 |
| 6.2 mm (four shots), fitted aims | 4.6 | 5.5 | 3.5 |

The half-widths of the loss error on the Izumi shots become 1.21 with the bubble and 0.55 with
the ablator, instead of 1.45 and 0.65. The ranges remain ±1.4 and ±0.65, because the change
shows how much the uncertainty of the aims contributes. On the 6.2 mm shots, the required shifts
are −0.23, −0.03, 0.17, and 0.52 with the bubble and −0.10, −0.05, 0.06, and 0.28 with the
ablator. The differences between the three models remain within the error of the shapes there.

**Response in the 6.2 mm hohlraum.** The table shows the change of core P2 (µm) with a fixed
wall. The aims of Zylstra et al. (2018, OSTI 1484649) are 5.523 and 5.775 mm in a hohlraum of
6.72 mm diameter and 11.24 mm length. They are the only published aims found for this length.

| Step | Aims | No absorption | Bubble | With ablator | Paper |
|---|---|---|---|---|---|
| Both outer cones, 0.10 mm | earlier | 2.1 | 1.0 | 1.9 | 5 |
| | fitted, scaled | 2.9 | 2.4 | 3.4 | 5 |
| | Zylstra | 5.1 | 6.6 | 7.9 | 5 |
| 44° beams, 0.35 mm | earlier | 4.7 | 4.7 | 6.5 | 9 |
| | fitted, scaled | 5.9 | 6.8 | 8.9 | 9 |
| | Zylstra | 12.6 | 18.0 | 21.1 | 9 |

The published values lie between the two sets of aims, so the unpublished aims are sufficient to
explain the difference (M). From the fitted aims to the aims of Zylstra, the 44.5° spots move by
0.7 mm and the 50° spots by 0.1 mm toward the waist, and the response increases by a factor of 2
to 3. The cause is the P2 of the flux from a wall ring, which approaches a constant value at |z|
above 3 mm. A calculation of a pointing change therefore requires the absolute aims.

**Wall motion.** `examples/pointing_response.jl` moves the wall in as a cylinder with fixed
aims. The spots then move toward the entrance holes, and the response decreases. The table shows
core P2 (µm) per 100 µm without absorption, at 3.82 µm per % of P0 times the capsule-radius
ratio.

| Platform | Wall 0 mm | 0.225 mm | 0.45 mm | Published |
|---|---|---|---|---|
| 5.75 mm, fitted aims | 2.6 | 1.1 | −0.3 | |
| 6.2 mm, fitted aims scaled | 1.9 | 0.5 | −0.6 | 5 |
| 6.2 mm, aims of Zylstra | 3.7 | 2.1 | 0.6 | 5 |
| 6.2 mm, Zylstra, 44.5° beams 0.35 mm inward | 4.7 | 3.3 | 1.7 | 5 |
| 6.4 mm, mock HYBRID-E aims | 4.5 | 2.8 | 1.1 | |
| Frustum, waist radius 4.63 mm | 12.9 | 10.3 | 6.0 | 7–12 |
| Frustum, waist radius 4.88 mm | 13.5 | 13.1 | 10.7 | 7–12 |

- **Cylinders.** A displacement of 0.45 mm, the saturation of `WallMotion`, results in at most
  1.7 µm for every set of aims, against the published 5 µm. The plasma absorption increases the
  response of a fixed wall by a factor of up to 1.5, which is not sufficient. The motion of a
  smooth cylinder therefore makes the disagreement worse (M).
- **Frustum.** Baker et al. (2023) plot the 50° aims (5.99–6.19 mm). All wall positions agree
  approximately with the measured 7–12 µm, so these shots do not determine the wall motion.
- **Consequence.** `moving_hohlraum` reduces the response of the mock HYBRID-E pointing by a
  factor of 4 at its full displacement. The displacement is fitted to the hohlraum radius of
  Young et al. (2020), which describes the drive and was not tested against pointing changes.
- **Possible causes.** The bubble under the spots is not a cylinder, and its hot gold does not
  radiate as a Lambertian surface. The next subsection tests both effects.

**View factors.** Milovich et al. (OSTI 1763929) computed +10% of P0 for a picket in a hohlraum
0.7 mm longer with outer aims 0.35 mm farther out, and did not state the spot heights. Briareus
results in +5.5 to +6.6% for the wall heights of the Rev5 pointing (2.45 and 2.75 mm in a
5.44 × 10.01 mm hohlraum). It results in +9.8 to +11.9% with the same offset between the aims
and the entrance holes as Rev5 in the 5.75 × 9.43 mm hohlraum. The comparison is consistent with correct
view factors but does not test them, because the result depends on the heights (M).

### Wall motion, emission angles, and the outer pointing

> **Superseded** for the responses in µm, the rms errors, and the first two conclusions by "Conversion
> from the flux P2 to the hot-spot P2". The comparison with Pak et al. already used −8.5 µm per %.

This subsection tests whether the hohlraum wall can move as measured without the loss of the
pointing response found above. It considers the time dependence of the drive, the angular
distribution of the converted x-rays, and a local bulge under the spots. All values are core P2
in µm for both outer cones 0.1 mm toward the waist, unless a table states otherwise.

**Angular distribution of the emission.** `Material` has an `emission_exponent` β. The converted
x-rays leave the surface with a power per steradian ∝ cos^β θ, and `RadiationModel` applies this
to the first flight on every surface. The re-emission remains Lambertian. Three checks are in
`test/emission_law.jl`. The moments of the direct capsule flux from a ring agree with a
quadrature within 0.6% relative to Lambertian emission for β = 0, 0.5, and 2. The radiosity
solution conserves energy. A Monte Carlo that evaluates the distribution at the angle of each path
results in a P2/P0 change of −0.0461 ± 0.0009 from β = 1 to 0.3, against −0.0468 in the model (H).
Two approximations fail these checks. A redistribution of the capsule flux only overestimates this
change by 45%, because the wall also receives a different distribution. The angle between centroids
increases the capsule flux for β = 0 by 2 to 7%, because isotropic emission sends 5% of its power
within 3° of the surface, where the neighbors on the curved wall are. The operator therefore
averages the distribution over the points of both elements when they are close or near the horizon.

**Published exponents.** No value was found for a hohlraum wall at peak power.

- Shang et al. (OSTI 1243037) measured planar gold at 351 nm and 3 × 10¹⁴ W/cm² with five
  detectors between 22.5° and 68.3°. The emission is "neither isotropic nor Lambertian". The
  fitted power of the cosine is not stated (H for the statement).
- Search results that were not read in full report distributions between isotropic and Lambertian,
  such as a + b cos θ at 0.35 µm and a nearly isotropic M band (L).

The default remains β = 1. The value 0.6 below is a sensitivity value and not a measurement (L).

**Measured response at a known spot height.** Pak et al. (OSTI 1378553) compared three High Foot
shots of one design whose outer spots differed in height. The points of Fig. 8, read from the
figure, are (0, 0), (0.04 mm, −1.3 µm), and (0.11 mm, −3.9 µm), with errors of about 0.05 mm and
0.7 µm. The slope is −3.6 µm per 0.1 mm away from the waist. The images show the emission at
3.0–3.1 mm and at a radius of 2.33–2.38 mm. The table shows the slope of Briareus at a radius of
2.325 mm with the values of the paper, which are an albedo of 0.8, a capsule radius of 0.8 mm, a
cone fraction of 0.2, and −8.5 µm per % of P0.

| Outer spot height (mm) | β = 1 | β = 0.6 | β = 0 |
|---|---|---|---|
| 2.8 | −3.4 | −5.1 | −7.0 |
| 2.9 | −2.5 | −4.2 | −6.2 |
| 3.0 | −1.7 | −3.4 | −5.5 |
| 3.1 | −1.1 | −2.8 | −4.9 |

- **Exponent.** β = 0.6 agrees with the slope at the measured height. β = 1 agrees at 2.8 mm,
  which is 0.2 mm below the image. A cone fraction of 0.33 makes every value 1.6 to 2.2 µm weaker,
  and β = 0 then agrees at 3.0 mm. The errors of the three points allow a slope between about −2
  and −6 µm. The comparison therefore disfavors a Lambertian wall slightly and does not determine
  β (L).
- **Curvature.** The view-factor curve of the paper becomes steeper with height, whereas the
  Briareus slope becomes weaker. The cause was not found. The change over ±0.2 mm agrees with the
  1.3% of P0 of the paper only for spots near 2.87 mm and β = 1.
- **Wall position.** These shots confirm that the outer emission is 0.5 mm inside the initial wall
  while P2 still responds to the spot height.

**Displaced cylinder.** The table is from `examples/pointing_response.jl` with constant albedos and
without absorption. Each cell shows β = 1, 0.6, and 0.

| Platform | Wall 0 mm | 0.225 mm | 0.45 mm | Published |
|---|---|---|---|---|
| 5.75 mm, fitted aims | 2.6, 3.0, 3.3 | 1.1, 1.7, 2.4 | −0.3, 0.5, 1.4 | |
| 6.2 mm, fitted aims scaled | 1.9, 2.3, 2.8 | 0.5, 1.2, 1.9 | −0.6, 0.1, 1.1 | 5 |
| 6.2 mm, aims of Zylstra | 3.7, 3.9, 3.9 | 2.1, 2.7, 3.1 | 0.6, 1.3, 2.2 | 5 |
| 6.4 mm, mock HYBRID-E aims | 4.5, 4.7, 4.6 | 2.8, 3.3, 3.7 | 1.1, 1.8, 2.7 | |
| Frustum, waist radius 4.63 mm | 12.9, 12.0, 10.5 | 10.3, 10.0, 9.3 | 6.0, 6.5, 6.8 | 7–12 |

**Time-dependent wall.** The wall of the symcaps moves by the defaults of `WallMotion`, and the
flux is weighted by the impulse up to bang time as before. The table shows the rms error of the
core P2 changes (µm) and the pointing response with the ablator plasma, each for β = 1, 0.6,
and 0.

| Series, aims, and wall | No absorption | Bubble | With ablator | Response with ablator |
|---|---|---|---|---|
| Izumi (six shots), fixed | 18.5, 19.0, 19.6 | 14.7, 15.4, 16.5 | 9.2, 9.6, 10.2 | 3.6, 4.7, 6.5 |
| Izumi (six shots), moving | 17.5, 17.7, 17.9 | 14.0, 14.3, 14.5 | 11.9, 11.7, 11.4 | −0.8, 0.1, 1.5 |
| 6.2 mm, scaled aims, fixed | 5.1, 4.0, 2.7 | 5.3, 3.8, 2.2 | 3.4, 1.9, 2.3 | 3.6, 4.8, 6.7 |
| 6.2 mm, scaled aims, moving | 10.2, 9.2, 7.6 | 12.5, 11.3, 9.5 | 11.1, 9.6, 7.5 | −1.1, −0.2, 1.3 |
| 6.2 mm, aims of Zylstra, fixed | 2.8, 3.0, 3.7 | 4.3, 5.2, 6.7 | 6.5, 7.7, 9.5 | 11.4, 12.7, 14.8 |
| 6.2 mm, aims of Zylstra, moving | 7.3, 6.3, 5.0 | 8.2, 7.0, 5.2 | 6.0, 4.6, 2.7 | 2.5, 3.6, 5.5 |

A smaller capsule at late time and the albedos of Young et al. (2020) do not restore the response
(at most 0.3 µm in either series).

**N221204.** `examples/n221204.jl` on a coarse mesh (0.45 and 0.25 mm) with the uniform
backscatter cut has an rms difference in P2/P0 from the HYDRA curve of PRE 109 Fig. 10 of 0.051
for β = 1 and 0.052 for β = 0.6. The negative extreme changes from −0.159 to −0.143 (HYDRA
−0.170), and the capsule absorbs 1.9% less energy. This shot does not determine β (M).

**Local bulge.** A fixed 2.875 mm wall received a Gaussian bulge under the outer spots, 0.8 mm
wide. The bulge either moved with the aims or remained in place.

| Depth 0.45 mm | β = 1 | β = 0.6 | β = 0 |
|---|---|---|---|
| Displaced cylinder | −0.3 | 0.5 | 1.4 |
| Bulge that moves with the aims | 1.2 | 1.8 | 2.8 |
| Fixed bulge | 1.4 | 3.2 | 4.9 |

**Conclusions.**

- **A smooth moving cylinder is not suitable for changes of the outer pointing.** With the
  scaled aims, it fits the 6.2 mm series worse than a fixed wall for every β and absorption
  model. Isotropic emission restores half to two thirds of the lost response in the cylinders
  without absorption, and a third to a half with the ablator plasma (M).
- **The exponent alone cannot be determined from these series.** With the aims of Zylstra, a
  moving wall, the ablator plasma, and β = 0, both the rms error (2.7 µm) and the response
  (5.5 µm) agree with the measurements. A fixed wall with the scaled aims and β = 0.6 agrees
  equally well (1.9 and 4.8 µm). The absolute aims distinguish these cases, and they are
  unpublished (M).
- **A local bulge is not added to the package.** It recovers 1.5 µm for β = 1, about half of the
  loss. However, the HYDRA absorption edge of N221204 (`pre109_fig1a_wall`) is also 0.38 mm inside
  the initial wall at the unlit waist, which does not support a wall that moves only under the
  spots (M).
- **Recommended use.** Calculate a pointing change with a fixed and a moving wall and with β
  between 0 and 1, and treat the spread as the uncertainty of the wall.

### The wall in the ensemble

> **Superseded** for all values in µm by "Conversion from the flux P2 to the hot-spot P2". The ranges
> of the wall parameters remain.

`wall_parameter_ranges` adds the wall to a `ModelEnsemble`. The fraction of the displacement of
`WallMotion` is between 0 and 1 with a nominal value of 0.5, and β is between 0 and 1 with a
nominal value of 0.6. Both ranges are engineering estimates (L), and they were fixed before the
runs below. The upper limit of the displacement is fitted to Young et al. (2020), and the
published pointing response motivated the lower limit. The response in the 6.2 mm series is
therefore no independent check of the ranges.

**Symcaps** (`examples/lpi_ensemble_check.jl wall 16`, time step 0.5 ns). The wall and the plasma
parameters, including the error of the inner loss, vary together in one ensemble. Each standard
deviation is from the changes over the range of each parameter. The first two columns are the mean
over the changes from the first shot, and the others apply to both outer cones 0.1 mm toward the
waist. All values are in µm.

| Model, series, and aims | Change, plasma | Change, wall | Response, plasma | Response, wall | Response, range | Published |
|---|---|---|---|---|---|---|
| Bubble, Izumi | 10.1 | 1.1 | 0.5 | 1.4 | −0.7 to 3.9 | |
| Bubble, 6.2 mm scaled | 12.4 | 1.8 | 0.3 | 1.4 | −1.2 to 3.9 | 5 |
| Bubble, 6.2 mm Zylstra | 12.5 | 2.6 | 0.2 | 1.8 | 1.3 to 7.9 | 5 |
| With ablator, Izumi | 8.6 | 2.1 | 0.2 | 1.5 | −0.6 to 5.0 | |
| With ablator, 6.2 mm scaled | 8.1 | 2.0 | 0.2 | 1.5 | −0.8 to 4.9 | 5 |
| With ablator, 6.2 mm Zylstra | 7.5 | 2.7 | 0.3 | 1.8 | 2.4 to 8.6 | 5 |

The next table shows the rms error of the changes (µm) for one value of each wall parameter, with
the other parameters at their nominal values.

> **Superseded** for the Izumi column by "Thin-wall signals and the split pointing". The values
> decrease by at most 0.3 µm with the bubble and by 0.7 to 1.1 µm with the ablator plasma.

| Wall | Bubble: Izumi, scaled, Zylstra | With ablator: Izumi, scaled, Zylstra |
|---|---|---|
| Fixed, β = 1 | 14.8, 6.2, 3.1 | 9.3, 4.5, 5.3 |
| Nominal | 14.5, 9.4, 3.9 | 9.6, 7.7, 2.0 |
| Fraction 0 | 15.5, 4.6, 4.0 | 9.6, 2.7, 6.5 |
| Fraction 1 | 14.2, 12.0, 8.0 | 11.6, 10.6, 5.6 |
| β = 0 | 15.0, 7.3, 2.4 | 9.6, 5.2, 2.1 |
| β = 1 | 14.1, 10.8, 5.0 | 9.7, 9.3, 2.9 |

**N221204 in absolute terms.** The plasma models are nominal, and the wall motion has a saturation
of 0.38 mm at a fraction of 1. The comparison with PRE 109 Fig. 10 uses no fit of the wall. The
rms difference is for 4.5 to 8.5 ns, and the impulse-weighted P2 of Fig. 10 is −3.6 to −3.9%. All
values are in % of P0.

| Fraction | β | rms difference | Impulse-weighted P2 |
|---|---|---|---|
| 1 | 1 | 4.4 | −2.5 |
| 1 | 0.6 | 4.5 | −2.4 |
| 0.5 | 1 | 4.6 | −4.1 |
| 0.5 | 0.6 | 4.9 | −4.1 |
| 0.5 | 0 | 5.8 | −4.0 |
| 0 | 1 | 5.6 | −5.6 |
| 0 | 0.6 | 6.2 | −5.7 |

- **The plasma dominates the uncertainty of a shape, and the wall exceeds the parameter
  uncertainty of the plasma in a small pointing change without cross-beam transfer.** The wall
  accounts for 1.4 to 1.8 µm per 0.1 mm, and the plasma accounts for at most 0.5 µm. The second
  value applies the same error of the inner loss to both pointings, so the cancellation is
  largely an assumption. "Small and large pointing changes" removes this assumption and reaches a
  different conclusion (M).
- **The range of the response contains the published 5 ± 1 µm in three of four cases.** The upper
  limit with the bubble and the scaled aims is 3.9 µm, just below the lower limit of the published
  value (L).
- **No member is excluded.** The history of N221204 agrees slightly better with a moving wall, and
  the response and the 6.2 mm series with the scaled aims agree better with a fixed wall. One
  displaced cylinder cannot satisfy both, which supports a range instead of a fitted value (M).
- **The ensemble contains all changes of both series,** but its half-range is 12 to 24 µm, so this
  is a weak test (M).
- **The aims remain outside the ensemble.** The nominal response differs by 3.1 to 3.4 µm between
  the two sets of aims, a factor of 3 to 6. This is comparable to the change of 4.3 to 5.9 µm from
  a fixed wall to the full displacement.

The published table of the Izumi shots in the documentation still had the earlier aims, and it now
has the fitted ones. The flux P2 for a round core changes from −4.0 to −4.8% with the bubble and
from −1.7 to −2.6% with the ablator plasma. With equal weights from 5.0 ns, the rms error is
12.9 µm with the bubble and 14.7 µm with the ablator plasma, so the earlier conclusion remains. The
parameter spread with the ablator plasma (24 samples) now contains one of the six shapes, N180103,
instead of none.

### Small and large pointing changes

> **Superseded** for the calibration tables, the range of `shift`, and the values of the study by
> "Conversion from the flux P2 to the hot-spot P2". The ranges of `change` remain.

**The error of a change.** `shift` of `InnerLossError` is common to both pointings and nearly
cancels in their difference. A `shift` in the changed design only gives a standard deviation of
about 5% of P0 at 5.6 ns for every change, including a change of zero, so it is no model of a
pointing error either. `change` is an error in proportion to the computed change of the log-odds
of each inner beam's loss, with a smooth limit at a change of 3.

**Calibration** (`examples/lpi_ensemble_check.jl change`, fixed Lambertian wall, time step 0.5 ns).
The table shows the value of `change` that reproduces the measured change of core P2 from the first
shot of each series. The 6.2 mm series uses the scaled aims.

> **Superseded** for N180117 (1.14 and 0.86), N180917 (−0.46 and none), and the Izumi statistics by
> "Thin-wall signals and the split pointing". The ranges remain.

| Shot | Bubble | With ablator |
|---|---|---|
| N171212 (1.5 times the picket) | 1.49 | 1.25 |
| N180102 (capsule) | none | 0.71 |
| N180103 (half fill) | 1.70 | 0.39 |
| N180117 (split quads) | 2.17 | 1.70 |
| N180705 (capsule and fill) | −3.81 | 3.15 |
| N180917 (capsule, fill, and split) | −0.04 | none |
| N170417 | −3.46 | 0.95 |
| N170702 | none | 0.04 |
| N170731 | −0.93 | −0.76 |
| N170926 | −2.78 | −2.85 |
| Rms, half-width | 2.37, 4.10 | 1.65, 2.87 |

| Rms error (µm) for a change error of | 0 | 1 | 2 |
|---|---|---|---|
| Bubble, Izumi | 14.8 | 14.6 | 16.0 |
| Bubble, 6.2 mm | 6.2 | 9.8 | 14.4 |
| With ablator, Izumi | 9.3 | 5.2 | 8.7 |
| With ablator, 6.2 mm | 4.5 | 6.7 | 9.1 |

A value of 1 improves the Izumi series with the ablator plasma and makes the independent 6.2 mm
series worse. A correction is therefore not justified, and the ranges are ±4 with the bubble and
±3 with the ablator plasma (L). The extrapolation from changes of the target and pulse to a change
of the pointing is an assumption. Only the split quads change the pointing.

**Study** (`examples/pointing_change.jl 16 0.45`). The configuration is the HYBRID-E cylinder with the
published mock-up of the unsplit pointing, the cone powers of N221204, and the impulse weight from
4.0 to 8.5 ns. The bubble is linked to the picket, and the cross-beam transfer has three
alternatives. The ablator plasma is absent, because it absorbs too much at this hohlraum size. The
values for each source are standard deviations of the change from its range, and the column
"members" is the standard deviation of 16 random members. P2 and the drive are in % of P0.

| Quantity | Change | Members | Bubble | Transfer | `shift` | `change` | Wall |
|---|---|---|---|---|---|---|---|
| P2, outer cones 0.1 mm | −1.04 | 0.98 | 0.07 | 0.30 | 0.09 | 0.82 | 0.07 |
| P2, outer cones 0.5 mm | −5.14 | 3.69 | 0.22 | 0.69 | 0.16 | 3.34 | 0.44 |
| Drive, outer cones 0.5 mm | 3.54 | 1.38 | 0.05 | 0.28 | 0.08 | 1.20 | 0.48 |
| Mode 1, quad missing | 0.62 | 0.22 | 0.03 | 0.02 | 0.03 | 0.18 | 0.04 |
| Mode 1, ring at 8/7 power | 0.20 | 0.22 | 0.02 | 0.03 | 0.01 | 0.18 | 0.02 |
| Mode 1, ring respaced | 0.12 | 0.20 | 0.02 | 0.02 | 0.03 | 0.17 | 0.01 |
| Mode 2, ring respaced | 0.11 | 0.16 | 0.02 | 0.02 | 0.03 | 0.13 | 0.01 |

Modes 1 and 2 are the root sums of squares over m of the coefficients divided by the mean
coefficient, in %. The P2 of the reference is −5.3%, with a standard deviation of 2.8%, of which
`shift` causes 2.7%. Elements of 0.32 mm instead of 0.45 mm change no nominal value or source by
more than 0.02%.

- **The loss change dominates every pointing change.** Its range is also the weakest input, and the
  deviations scale almost linearly with it. The other sources together cause 0.3% in P2 for
  0.1 mm and 0.9% for 0.5 mm (M for these, L for the total).
- **A large shift is no better known than an absolute shape.** The deviation for 0.5 mm is 3.7%,
  against 2.8% for the reference. The sign of the P2 change is the same at one deviation, and its
  size is uncertain by about 70% (L).
- **The two corrections of the missing quad reduce mode 1 by a factor of 5,** from 0.62 to 0.12%.
  The remainder is smaller than its deviation of 0.20%, so a finer optimization of the pointing
  has no support in the models (L).
- **The wall contributes little here.** Without a plasma model, the 0.1 mm response at 5.5 ns
  decreases from −0.70 to −0.34% between no displacement and the full one. With cross-beam transfer
  and the bubble it decreases from −1.08 to −0.89% (`response` option). The transfer depends on
  the outer aims and causes much of the response before 6 ns. The symcaps have no transfer in the
  calculation, which explains the larger share of the wall there (M).
- **The direction of the azimuthal correction matters.** The beams cross the axis near the entrance
  hole, so a spot is on the wall opposite its port. A first version moved the aims in the direction
  of the gap in port azimuth, which widened the gap between the spots and nearly doubled mode 1
  of the ring at 8/7 power (H).

### Thin-wall signals and the split pointing

> **Superseded** for the computed P2, the half-widths, and the disagreement between the signals and P2
> by "Conversion from the flux P2 to the hot-spot P2". The signals and the aims remain.

A literature search (2026-12-24, `reference/litreview/symmetry_shots.md`, Sec. 5) looked for the
inner-beam loss at two pointings. The only direct measurement found was already in the repository
(`izumi2021_symcaps`). Izumi et al. (2018, 2021) recorded the emission of the inner spots above
about 7 keV through an 8 µm wall. N180117 differs from the base shot only in the outer pointing.

**Correction of the split pointing.** On N180117 and N180917, the 44.5° cone moved 0.2 mm toward
the waist and the 50° cone 0.2 mm away from it, and the pairs of beams in each quad moved by
±0.4 mm in azimuth (2021 paper, Sec. II, H). All earlier calculations of these two shots reduced
the fluence but used the aims of the base shot. `lpi_ensemble_check.jl` now moves the cones. The
wall intensity with these aims has a flat maximum of 0.64 to 0.67 at 2.75 to 3.0 mm, as the dashed
curve in Fig. 4b (about 0.65, not traced). The opposite direction results in 0.90 (H for the
direction). The split in azimuth is omitted, because it hardly changes P2.

The correction raises the core P2 of both shots. It replaces the values for these two shots, and the
statistics that include them, in "Ablator plasma and the capsule radius", "Error in the form of the
models", "Outer aims and the response to the outer pointing", "The wall in the ensemble", and
"Small and large pointing changes".

| Quantity | Before | Corrected | Measured |
|---|---|---|---|
| N180117, bubble and with ablator (µm) | 16.1, 16.6 | 19.3, 20.4 | 23.0 ± 1.2 |
| N180917, bubble and with ablator (µm) | 18.4, 6.5 | 22.7, 11.6 | 17.0 ± 3.6 |
| Rms error of six shots: no absorption, bubble, with ablator (µm) | 18.4, 14.1, 7.9 | 17.9, 14.1, 6.6 | |
| Shapes within the parameter spread with ablator | 1 of 6 | 3 of 6 | |
| Half-width of `shift`: bubble, with ablator | 1.21, 0.55 | 1.17, 0.45 | |
| The same for outer aims of 5.68 and 5.55 mm | 1.45, 0.65 | 1.32, 0.53 | |
| Half-width of `change`: bubble, with ablator | 4.10, 2.87 | 3.95, 2.74 | |
| Rms error with equal weights from 5.0 ns: bubble, with ablator (µm) | 12.9, 14.7 | 14.5, 14.3 | |
| Izumi rms error with the nominal wall: bubble, with ablator (µm) | 14.5, 9.6 | 14.3, 8.6 | |

The recommended ranges of `shift` (±1.4 and ±0.65) and `change` (±4 and ±3) contain the corrected
half-widths and remain, so no result for N221204 or `pointing_change.jl` changes. The deficit of
N180917 with the ablator plasma falls from 10.5 to 5.4 µm and is comparable to the measurement error
plus the effect of the missing quad.

**Signals** (`examples/lpi_ensemble_check.jl signal`). The computed signal is the mean of I³ over
the window of the 2018 paper (|z| = 0.4–1.6 mm, φ = 285–325°). The exponent is from the 2021 paper
(M). The error of a ratio is 23% for the camera at 5.35 ns (2021 paper, H) and 15% for the
time-integrated image plate, from the error bars of Fig. 6(b) in the 2018 paper (*derived*, M). The
last three columns show the value of `change` that each measurement requires, with the ablator
plasma. The signals had no part in any calibration.

| Shot | Camera, measured and computed | Image plate, measured and computed | Camera | Image plate | Core P2 |
|---|---|---|---|---|---|
| N180117 (split) | 1.22, 1.60 | 1.60, 1.35 | −0.8 ± 0.6 | 0.6 ± 0.6 | 0.9 |
| N171212 (picket) | 0.55, 0.26 | 0.78, 0.56 | −0.4 ± 0.2 | −0.4 ± 0.2 | 1.3 |
| N180102 (capsule) | 0.40, 0.28 | 0.45, 0.64 | −0.4 ± 0.3 | 0.9 ± 0.3 | 0.7 |
| N180103 (half fill) | 1.88, 1.55 | 1.52, 1.32 | 0.4 ± 0.6 | 0.5 ± 0.6 | 0.4 |
| N180705 (capsule and fill) | 1.57, 0.49 | 2.53, 0.87 | none | none | 3.1 |
| N180917 (capsule, fill, and split) | 1.30, 1.37 | 1.66, 1.18 | −0.3 (−1.2 to 0.5) | 2.9 ± 1.4 | none |

- **The loss change of the split pointing is approximately correct.** The two signals require
  values of opposite sign, and their mean is −0.1. The bubble without the ablator plasma results in
  −0.7 and 0.7. A `change` of 3 would result in signals about 4 and 2.5 times the base, which the
  data exclude (M).
- **The signals and P2 disagree systematically.** For the four shots without a beam fault, the
  signals require a mean of 0.1 with an rms of 0.6, and P2 requires 0.4 to 1.3, all positive. The
  computed P2 change is therefore too small by a factor of 1.4 to 2.1 although the loss change is
  approximately correct. An error of the flux conversion, of the re-emission of the absorbed power,
  or of the time average is possible. The 6.2 mm series does not show this pattern (L).
- **The bubble without the ablator plasma fails for the capsule radius.** It leaves both signals
  of N180102 unchanged, against measured ratios of 0.40 and 0.45 (H).
- **The range of `change` is not reduced.** The four shots with the ablator plasma would result in
  ±1.0 from the signals and ±1.5 from P2. The range of ±3 rests on N180705, which had an early
  quad, and N170926. The two spots of the split move in opposite directions by 0.2 mm, so the test
  does not extend to a shift of 0.5 mm in one direction (L).
- **N180917 against N180705 is not usable.** The signals fall to 0.83 and 0.66 when the quads are
  split, whereas P2 increases by 28 µm. Both shots had a beam fault (H for the data).

### Conversion from the flux P2 to the hot-spot P2

> **Superseded (2026-12-25)** for the kernel, its integrals, the ranges of `shift`, and the statistics
> of the two symcap series by "Lateral motion of the shell in `displacement_kernel`". The conclusions
> remain, except the statement that the kernel omits only the sign change of the hot-spot kernel.

The previous section found that the computed P2 changes were too small although the loss changes were
approximately correct. The cause was the conversion from flux to shape (2026-12-24).

**The error.** The former factor followed from 2.7 µm of hot-spot P2 per 0.01 of cone fraction.
Izumi et al. (2021) and Landen et al. define this value for the cone fraction at *peak power* (H). The
calculation increased the cone fraction during the whole main pulse from 2.75 ns, so its flux change
was too large and the factor too small. The result was 3.8 µm per % for the base capsule.

**The replacement.** `displacement_kernel` is the derivative of the shell radius of `rocket_implosion`
with respect to the relative flux at each time, at the time when the shell is at 0.2 of its initial
radius. The model reaches this radius at 7.8 ns for the base shot (measured bang time 7.8 ns),
8.9 ns for the large capsule (8.5 ns), and 8.1 ns for the 6.2 mm series (8.1 ns). The examples also
evaluate the flux at the radius of the converging ablation front. No measured shape is used.

| Capsule | Integral (µm per %) | Per mm of radius | Mean radius of the front |
|---|---|---|---|
| Izumi, 0.908 mm | 9.0 | 9.9 | 0.89 r₀ |
| Izumi, 1.068 mm | 10.8 | 10.1 | 0.91 r₀ |
| 6.2 mm series, 0.98 mm | 9.5–9.8 | 9.7–9.9 | 0.85–0.86 r₀ |
| N221204, 1.135 mm | 10.3 | 9.1 | |

- **Weight in time.** The normalized kernel agrees with the former weight P0 (t_bang − t). The mean
  times differ by 0.02 ns or less for the three symcap capsules. The mass that the shell loses
  is therefore no cause of the error, and only the factor changes (M).
- **Published values.** With the ablator plasma, 0.01 of the cone fraction at peak power results in
  3.0 µm, against 2.7 µm (range 2.0–3.7) and about 3 µm. The result depends on the start of the
  peak: 2.9, 2.5, and 2.1 µm for 4.0, 4.25, and 4.5 ns in a prototype with a coarser step. Pak et al.
  (OSTI 1378553) use −8.5 µm per % for a radius of 0.8 mm, and the kernel results in −8 µm (M).
- **Limits.** Each part of the shell is an independent rocket. The hot-spot kernel of Masse et al.
  changes sign early in the pulse, and this kernel does not (H for the difference).

**Symcaps** (`examples/lpi_ensemble_check.jl izumi`, 24 members, core P2 in µm).

| Shot | Measured | Bubble | With ablator | Spread | Contained |
|---|---|---|---|---|---|
| N171212 (picket) | −16.0 ± 1.4 | −8.9 | −10.7 | −17.7 to −5.7 | yes |
| N180102 (capsule) | −16.9 ± 0.5 | 1.5 | −23.0 | −27.3 to −19.4 | no |
| N180103 (half fill) | 17.8 ± 1.6 | 16.0 | 19.2 | 17.5 to 21.7 | yes |
| N180117 (split) | 23.0 ± 1.2 | 25.2 | 25.8 | 21.8 to 30.1 | yes |
| N180705 (capsule and fill) | −11.3 ± 1.0 | 10.7 | −10.9 | −15.0 to −8.0 | yes |
| N180917 (capsule, fill, and split) | 17.0 ± 3.6 | 30.6 | 11.5 | 0.9 to 19.8 | yes |

| Quantity | No absorption | Bubble | With ablator |
|---|---|---|---|
| Rms error, Izumi (µm), before and after | 17.9, 16.8 | 14.1, 13.3 | 6.6, 4.2 |
| Rms error, 6.2 mm (µm), after | 8.8 | 5.8 | 5.0 |
| Rms error, 6.2 mm from N170427 (five shots, µm), after | | 6.2 | 2.4 |
| Rms error, Izumi, with the shell at 0.1 and 0.3 r₀ (µm) | | 13.4, 13.5 | 5.7, 4.3 |
| Rms error, 6.2 mm, with the shell at 0.1 and 0.3 r₀ (µm) | | 7.0, 4.8 | 6.7, 3.5 |
| Half-width of `shift` | | 0.72 | 0.19 |
| The same for outer aims of 5.68 and 5.55 mm | | 0.79 | 0.22 |
| Rms `shift` required by the 6.2 mm series | | 0.17 | 0.13 |
| Half-width of `change`, shots with a solution | | 3.6, 8 of 10 | 3.1, 10 of 10 |
| Measured minus computed P2 without a reference shot (µm) | | −54 ± 8 | −29 ± 4 |

- **The ablator plasma is necessary.** The bubble without it has nearly the former error, because it
  does not reproduce the sign of the capsule-radius effect. With it, the residual is comparable
  to the scatter of repeated shots (M).
- **The signals and P2 now agree for three of the four shots without a beam fault.** P2 requires a
  `change` of −0.1 (N180117), 0.0 (N180102), and −0.1 (N180103), and the thin-wall signals require
  the same within their errors. N171212 is the exception, with 0.6 from P2 and −0.4 ± 0.2 from both
  signals. Its P2 change is too small although its loss change is too large, so the loss does not
  explain the error of this shot (M).
- **The ranges of `shift` decrease** to ±0.9 with the bubble and ±0.25 with the ablator plasma. The
  ranges of `change` remain ±4 and ±3 (L).
- **The absolute shape has a common offset.** All seven shots need about 29 µm more negative P2 than the
  model with the ablator plasma, in proportion to the capsule radius. A prototype resulted in −28
  and −29 µm for the two series. A round core requires a mean flux P2 of −3.5%. The cause is
  unknown. The foot, the entrance hole, and the wall albedo are candidates (M for the value).
- **Two sets of aims remain a larger uncertainty than the plasma.** The aims of Zylstra result in an rms
  error of 14.7 µm for the 6.2 mm series with the ablator plasma, against 5.0 µm (M).

**N221204** (`n221204`). The change of the conversion does not remove the disagreement of the ablator
plasma. A round core requires −5.3% with the bubble and −2.8% with the ablator plasma at the initial
capsule radius. The computed means are −2.3% and 3.4%, and the mean of Fig. 10 is −3.9%. With
±0.9, the spread contains Fig. 10 at five of the six times from 5.0 to 7.5 ns, instead of all six with
±1.4. At 6.5 ns, the lower limit is −4.4% and Fig. 10 is −4.5%. The range was not widened,
because this shot is a check (M).

**Response to the outer pointing** (`examples/pointing_response.jl`, no absorption). The factor is
−10 µm per % and per mm of initial radius, with the flux at 0.87 of that radius. Each cell shows the
change of the hot-spot P2 (µm) for β = 1, 0.6, and 0 and for both outer cones 0.1 mm toward the waist.

| Platform | Wall 0 mm | 0.225 mm | 0.45 mm | Published |
|---|---|---|---|---|
| 5.75 mm, fitted aims | 5.8, 6.6, 7.2 | 2.5, 3.8, 5.3 | −0.4, 1.2, 3.2 | |
| 6.2 mm, fitted aims scaled | 4.2, 5.2, 6.2 | 1.4, 2.8, 4.4 | −1.0, 0.5, 2.5 | 5 |
| 6.2 mm, aims of Zylstra | 8.2, 8.6, 8.7 | 4.8, 5.9, 6.9 | 1.6, 3.1, 4.8 | 5 |
| 6.4 mm, mock HYBRID-E aims | 9.9, 10.2, 10.0 | 6.3, 7.3, 8.2 | 2.6, 4.2, 6.0 | |
| Frustum, waist radius 4.63 mm | 27.8, 25.9, 22.7 | 22.2, 21.6, 20.1 | 13.1, 14.2, 14.8 | 7–12 |
| Frustum, waist radius 4.88 mm | 29.0, 26.3, 22.3 | 28.2, 26.1, 22.8 | 23.0, 22.3, 20.6 | 7–12 |

- **A moving wall is no longer excluded for the cylinders.** The scaled aims agree with the published
  5 ± 1 µm for a displacement of 0 for most β and of 0.225 mm for β = 0. The aims of Zylstra agree at
  0.225 mm for β ≥ 0.6 and at 0.45 mm for β = 0. The aims are unpublished, so the data do not
  determine the displacement (L).
- **The frustum response is too large** by a factor of 1.1 to 4 in every case. The former agreement
  resulted from the small factor. The calculation has no absorption, cross-beam transfer, or bubble
  on a conical wall, so it does not identify the cause (M).
  > **Superseded.** The waist radius of 4.88 mm is incorrect for these shots. See "Frustum:
  > pointing, wavelength, cone fraction, and wall angle".

**The wall in the ensemble** (`examples/lpi_ensemble_check.jl wall 16`). The columns have the same
meaning as in "The wall in the ensemble", and all values are in µm.

| Model, series, and aims | Response, nominal | Response, wall std | Response, plasma std | Range | Published |
|---|---|---|---|---|---|
| Bubble, Izumi | 1.9 | 2.0 | 0.6 | −1.6 to 5.2 | |
| Bubble, 6.2 mm scaled | 1.3 | 2.2 | 0.4 | −2.5 to 5.0 | 5 |
| Bubble, 6.2 mm Zylstra | 7.1 | 2.0 | 0.4 | 3.2 to 10.5 | 5 |
| With ablator, Izumi | 3.0 | 1.9 | 0.3 | −0.9 to 6.1 | |
| With ablator, 6.2 mm scaled | 3.1 | 2.0 | 0.3 | −0.9 to 6.5 | 5 |
| With ablator, 6.2 mm Zylstra | 8.7 | 1.8 | 0.3 | 5.1 to 11.6 | 5 |

| Rms error of the changes, wall | Bubble: Izumi, scaled, Zylstra | With ablator: Izumi, scaled, Zylstra |
|---|---|---|
| Fixed, β = 1 | 13.4, 4.8, 11.4 | 4.4, 3.6, 14.2 |
| Nominal | 11.3, 8.5, 6.4 | 7.8, 5.5, 9.0 |
| Fraction 0 | 14.9, 3.7, 9.8 | 6.2, 3.1, 12.3 |
| Fraction 1 | 8.8, 12.8, 5.9 | 17.7, 8.9, 5.7 |
| β = 0 | 13.2, 6.0, 5.0 | 6.6, 3.5, 7.3 |
| β = 1 | 9.7, 10.5, 6.8 | 10.4, 7.1, 9.4 |

- **The four ranges for the 6.2 mm series agree with the published 5 ± 1 µm.** Two of them agree only at
  their limits, the bubble with the scaled aims and the ablator plasma with the aims of Zylstra (L).
- **A fixed wall fits the shapes best with the ablator plasma and the fitted aims.** The full
  displacement increases the rms error of the Izumi series from 6.2 to 17.7 µm, mostly for the three
  large capsules. The aims of Zylstra reverse this preference for the 6.2 mm series, so the ranges of
  the wall parameters remain (M).

**Pointing changes on the HYBRID-E cylinder** (`examples/pointing_change.jl 16 0.45`). The weight is now
the kernel for the measured Dante 1 temperature of N221204, with estimated temperatures before 3.3 and
after 9.3 ns, and `shift` has the range ±0.9. All values are in % of P0, and the ± values are
standard deviations over 16 members. The conclusions of "Small and large pointing changes" remain.

| Quantity | Change | Bubble | Transfer | `shift` | `change` | Wall |
|---|---|---|---|---|---|---|
| P2, outer cones 0.1 mm | −0.97 ± 0.89 | 0.06 | 0.24 | 0.04 | 0.76 | 0.08 |
| P2, outer cones 0.5 mm | −5.06 ± 3.29 | 0.18 | 0.56 | 0.03 | 2.91 | 0.49 |
| Drive, outer cones 0.5 mm | 3.57 ± 1.25 | 0.06 | 0.24 | 0.08 | 1.05 | 0.49 |
| Mode 1, quad missing | 0.61 ± 0.25 | 0.03 | 0.01 | 0.01 | 0.20 | 0.04 |
| Mode 1, ring at 8/7 power | 0.17 ± 0.25 | 0.02 | 0.02 | 0.00 | 0.20 | 0.02 |
| Mode 1, ring respaced | 0.09 ± 0.22 | 0.02 | 0.02 | 0.01 | 0.17 | 0.01 |

The P2 of the reference is −3.5%, with a standard deviation of 2.1%.

### Frustum: pointing, wavelength, cone fraction, and wall angle

Baker et al., Phys. Plasmas 30, 092708 (2023) (OSTI 2222631), measured the response of the hot-spot
P2 to four design changes in one platform. `examples/frustum_sensitivity.jl` computes the four
responses (2026-12-24). No parameter is fitted to these shots.

**Inputs.** The waist radius is 4.63 mm, from the figures ("Frustraum geometry" in `gui_cad.md`,
with the correction of 2026-12-25 for the wall area). The pulse and temperature are from N210117 (Fig. 8a, `baker2023_pulse`).
The outer picket fluence is 0.78 to 0.99 of the calibration platform, computed for cone fractions of
0.33 and 0.2, and 0.8 is used. The inner aims, 44.5° aims, cone fractions, and pulses of the symcaps
are unpublished (assumed, L). `BubbleAbsorption` accepted a conical wall before this study, so the
model did not change.

**Results** in µm of hot-spot P2 with β = 0.6. The wall column is the fraction of `WallMotion`. The
last four rows have 44.5° aims 0.26 mm farther out.

| Model | Wall | Pointing, 0.1 mm outward | Wavelength, 1 Å | Cone fraction, 0.01 | Wall angle, 23° to 25° | P2 |
|---|---|---|---|---|---|---|
| Measured | | −12 to −7 | 38 to 44 | 3.5 | 38 to 52 | 3 and 30 |
| No plasma effects | 0 | −14.5 | 0 | 1.6 | 17 | 99 |
| No plasma effects | 0.5 | −13.8 | 0 | 2.4 | 18 | 68 |
| No plasma effects | 1 | −11.4 | 0 | 3.1 | 18 | 33 |
| Transfer | 0 | −17.1 | 26 | 1.6 | 20 | 89 |
| Transfer | 0.5 | −17.0 | 39 | 2.3 | 21 | 53 |
| Transfer | 1 | −15.0 | 51 | 3.1 | 21 | 14 |
| Bubble | 1 | −12.9 | 0 | 2.5 | 25 | 10 |
| Transfer and bubble | 0 | −18.2 | 22 | 1.2 | 25 | 77 |
| Transfer and bubble | 0.5 | −18.1 | 33 | 1.8 | 27 | 36 |
| Transfer and bubble | 1 | −16.2 | 44 | 2.4 | 27 | −7 |
| No plasma effects | 1 | −9.1 | 0 | 3.4 | 13 | 15 |
| Transfer | 1 | −12.5 | 56 | 3.3 | 16 | −5 |
| Bubble | 1 | −10.6 | 0 | 2.7 | 21 | −11 |
| Transfer and bubble | 1 | −13.6 | 47 | 2.6 | 23 | −29 |

The mesh error is below 0.3 µm (h = 0.3 against 0.5 mm, wall at 0.3 mm).

- **The wrong waist caused most of the former disagreement in the pointing (H).** The response with
  4.88 mm was 21 to 29 µm. With 4.63 mm and the full wall motion, it is 9 to 16 µm. With transfer
  and bubble it is 1.1 to 1.4 times the upper limit of the measurement, depending on the 44.5° aims.
> **Superseded in part (2026-12-24):** the comparison of the absolute P2 in the next item ignores the
> error of the conversion to µm. With this error, wall fractions of 0.5 to 1 agree with the absolute
> P2. The cylinders also do not support the statement that the bubble absorbs too much. See "BigFoot
> cone fraction and the error of the P2 conversion".

- **The full wall motion is preferred (M).** It improves the pointing and cone fraction for every
  model. The absolute P2 changes by 65 to 85 µm between a fixed and a fully displaced wall. The full
  displacement also agrees best with the absolute P2, except for transfer and bubble together, where
  fractions of 0.5 and 1 bracket the measurement. The cylinders do not show this preference, so the
  range of `wall_fraction` remains.
- **The transfer model passes an independent test (M).** `hybride_cbet_iraum` computes 33 to 56 µm per
  Å for wall fractions of 0.5 to 1, against 38 to 44. Its cone-fraction slope at peak power is 0.08 to
  0.13 per Å, against 0.11 to 0.13 from the two measured coefficients. This ratio does not depend on
  the conversion to µm. `n221204_cbet` transfers about three quarters of the inner power to the outer
  cones at 0 Å and computes 0.19 to 0.22 per Å. It is not usable far from 2.75 Å.
- **The computed effect of the cone fraction is too small with the bubble (M).** The bubble absorbs
  part of the inner power and deposits it under the outer spots, which reduces the effect by 20 to
  25%. The coefficient of 3.5 is an empirical fit for 14 shots without an error, so this is an
  indication of too much loss, not a proof.
- **The wall angle requires the bubble, and half of its effect is missing (M).** The bubble increases
  the response from 13–18 to 21–25 µm, against 38 to 52. Baker et al. attribute 29 µm to less loss
  and more transfer. A wavelength separation of 0.5 to 2 Å, which is unpublished for this pair,
  reduces the computed response to 24–13 µm. The paper predicts that the direction of the wall plasma
  increases the transfer, and the model has no dependence on this direction.
- **The launch direction of the bubble has no effect (H).** A bubble that leaves the cone along its
  normal, instead of radially, changes the responses to the pointing, cone fraction, and wall angle
  by at most 0.2 µm, and the absolute P2 by 0.6 µm. The option was not added to the model.
- **Limits.** The ablator plasma is not included, because it already absorbs too much in N221204. An
  ensemble of 32 members varied the bubble, transfer, wall, and assumed aims. Apart from the choice of
  `n221204_cbet`, the wall fraction causes the largest range in the pointing (3 to 4 µm) and the
  absolute P2 (65 to 87 µm).

### BigFoot cone fraction and the error of the P2 conversion

The frustum section suggested that the bubble absorbs too much inner power. Baker et al., Phys. Rev.
Lett. 121, 135001 (2018) (OSTI 1557930), varied the cone fraction in cylinders, which tests this
suggestion (2026-12-24). No parameter is fitted to these shots.

**Inputs** (`examples/lpi_ensemble_check.jl bigfoot`).

- The hohlraums are 10.13 mm long with diameters of 5.75 and 5.40 mm, and the capsule equals that of
  the first Izumi shot (H). The 0.85 MJ pulse is from Fig. 1 of the paper, and the 1.0 MJ pulse is
  scaled to the peak and length of N161030 (Casey et al., OSTI 1468912) (M).
- The outer aims are 5.46 mm (50°) and 4.88 mm (44.5°). They are read from the rays in Fig. 1(b) of
  Berger et al. (OSTI 1545352) and scaled from a target 1.125 times larger. The separation of the
  spots on the wall is 1.06 mm, against the published value of about 1 mm (M).
- The inner aims and the relative picket fluence of 0.6 are assumed (L).

**Cone fraction** in µm of hot-spot P2 per 0.01. The wall column is the fraction of `WallMotion`.

| Model | Wall | 5.75 mm | 5.40 mm |
|---|---|---|---|
| Measured, two analyses | | 2.35, 2.79 | 2.21, 1.90 |
| HYDRA (Baker et al.) | | 3.06 | 2.92 |
| No plasma effects | 0, 0.5, 1 | 3.49, 4.63, 5.45 | 4.31, 5.21, 5.62 |
| Bubble | 0, 0.5, 1 | 3.21, 4.36, 5.23 | 3.79, 4.73, 5.25 |
| Bubble and ablator | 0, 0.5, 1 | 3.17, 4.12, 4.76 | 3.57, 4.27, 4.54 |

- **The cylinders do not support a bubble that absorbs too much (M).** Every computed slope is too
  large, and the absorption reduces it. The frustum has the opposite sign of the error, so one
  multiplier of the bubble cannot correct both.
- **The wall motion increases the slope (H for the model).** The best case, a fixed wall with the bubble
  and ablator plasma, exceeds HYDRA by 4 to 22%. The full wall motion exceeds HYDRA by about 55% and
  the measurement by a factor of about 2. The uniform cylinder may displace the inner spots too much.
  > **Superseded (2026-12-25):** the last sentence is not supported. See "Displacement of the inner
  > spots".
- **The flux history agrees with HYDRA in its trend (M).** For the 5.40 mm hohlraum at a cone fraction
  of 0.31, the model with the ablator plasma and full wall motion computes −6% of P0 near 3.3 ns, zero
  at 4.6 ns, and 11% at 6.2 ns. HYDRA computes −11%, zero at 5.1 ns, and 10.5% for N170109. Without the
  wall motion and plasma, the model remains far too negative.

> **Superseded (2026-12-25)** for the conversion to µm and its consequences by "Lateral motion of the
> shell in `displacement_kernel`". The kernel now computes 5 to 35 µm for the seven shots, and about
> half of the difference from the hot spots is the difference between the shell and the hot spot. The
> kernel does not overestimate all changes by a common factor, so the factor of 0.6 has no basis.

**Conversion to µm** (`examples/lpi_ensemble_check.jl kernel`). This test uses no hohlraum model. The
flux P2 of published HYDRA simulations is integrated with `displacement_kernel`. The temperature is
scaled by 0.87 to 1.05 so that the shell reaches 0.2 of its radius at the bang time. The first four
flux histories and simulated hot spots are from Haan et al. (OSTI 1410040). The last three histories
are from Fig. 10 of Kritcher et al. (2024), and their hot spots are measured.

| Shot | Outer radius (mm) | Shell from the flux (µm) | Hot spot (µm) |
|---|---|---|---|
| N170109 (BigFoot) | 0.908 | 7.0 | −8 |
| N161023 (HDC) | 0.908 | 5.1 | −7 |
| N151020 (CH) | 1.105 | 9.6 | −11.5 |
| N140520 (CH) | 1.125 | 10.1 | −4 |
| N210808 (HYBRID-E) | 1.135 | 28.7 | −2.3 |
| N220919 (HYBRID-E) | 1.135 | 10.5 | −10.8 |
| N221204 (HYBRID-E) | 1.135 | 28.7 | 0.3 |

- **The kernel result is too prolate in every case (M).** The mean difference is −20.4 µm, with a
  standard deviation of 7.3 µm. It is −12 to −15 µm for the two capsules with a radius of 0.908 mm. A
  shift of the flux by 0.1 ns changes the shell by up to 6 µm. All seven shots are layered, and
  BigFoot layered shots are 9 µm more oblate in x-rays than gas-filled ones, so a part of the
  difference may not apply to symcaps (L).
- **The kernel also overestimates changes (M).** From N220919 to N221204, it computes 18 µm, and the
  measurement is 11 µm. Masse et al. (OSTI 1885111) show the simulated flux and shell P2 of N150105 and
  N150607. The simulated shell P2 is 0.4 to 0.65 of the kernel result at shell radii of 155 to
  270 µm.
- **The published hot-spot kernel does not correct the error (M).** Its ratio to the ablation-front
  kernel of the same paper was applied to `displacement_kernel` without the scaling of the temperature.
  The mean difference decreases from −25 µm to −10 to −14 µm, but the standard deviation increases from
  11 to 12–14 µm. Its amplitude is also unusable: Fig. 5
  with the flux of Fig. 1(b) results in −3.2 µm at the ablation front, against −6.7 µm in Fig. 1(c).
- **No correction was added.** An overall factor of 0.6 would correct the cylinder slopes and the
  frustum pointing, but the wavelength and cone fraction of the frustum would then disagree more. The
  symcap changes also agree within 4.2 µm without a factor.

**Consequences for the absolute P2.**

- **The offset of −29 µm of the symcaps has plausible causes (M).** That calculation has a fixed wall. The
  conversion accounts for 12 to 15 µm, and a wall fraction of 0.2 to 0.25 would account for the
  remainder, at the 36 µm per 0.5 of the 5.75 mm hohlraum.
- **The absolute P2 of BigFoot requires a wall fraction between 0.5 and 1 (L).** With the ablator plasma
  and 13.5 µm subtracted, the 5.40 mm values are 16, 23, and 37 µm for 0.5, and −27, −19, and −4 µm for
  1. The measured values are 7, 14, and 19 µm.
- **The frustum results are consistent with the same range (L).** A subtraction of about 24 µm, scaled
  with the capsule radius, moves the preferred wall fraction from 1 to between 0.5 and 1.

### Displacement of the inner spots

The BigFoot section suggested that a uniform `WallMotion` displaces the inner spots too much. Published
wall positions and a calculation test this suggestion (2026-12-25). The result is negative, and no
model was added.

- **HYDRA computes more displacement under the inner beams, not less (M).** In `pre109_fig1a_wall` at
  6 ns, the wall of N221204 moves 0.34 to 0.41 mm at the waist and about 0.6 mm at heights of 1.3 to
  1.9 mm. Rays that cross the plasma make the second value a lower bound.
- **The inner beams stop farther inward late in the pulse (M).** Images through a thin-wall patch show
  the upper and lower inner spots of a 5.75 mm hohlraum as one band at 5.36 ns and as separate bands
  after about 5.8 ns (Izumi et al., Rev. Sci. Instrum. 89, 10K111, 2018, OSTI 1545514). The authors
  attribute the separation to the collision of the ablator and wall plasmas.
- **A separate displacement reduces the BigFoot slope by only 3 to 14% (M).** The computed slope with
  the full wall motion is too large by a factor of about 2, so this displacement is not the cause.

### Lateral motion of the shell in `displacement_kernel`

The BigFoot section suggested that the kernel overestimates changes of the shape by a common factor.
Published simulations of the shell do not support this suggestion (2026-12-25). They show a different
error, which was the missing response to the flux before peak drive.

**The error.** The former kernel treated each element of the shell as an independent rocket. The
ablation pressure is normal to the perturbed surface, so the elements also move laterally and their
area changes. For a displacement ξ of mode l, an inward acceleration a, and a lateral displacement
r φ ∂Pₗ/∂θ, the added equations are d(r² dφ/dt)/dt = a ξ and an element area of r² [1 − l(l+1) φ]. The
exact test is a rigid displacement of the shell (l = 1), which must remain constant. In the former
equations, a displacement of 1 changed to −0.12 at a radius of 0.5 mm and to −1.15 at 0.2 mm. With
the lateral motion, it remains 1 within 1e-6 (H). No parameter was added or fitted.

**Published simulations of the shell.**

| Case | Published | Former kernel | New kernel |
|---|---|---|---|
| Pak et al., first shock (µm of shell P2 per % of flux P2) | 0.74 in 2D, 0.56 thin shell | about 0 | 0.64 to 0.86 |
| Pak et al., peak drive (µm per %) | 8.5 | 8.1 to 8.6 | 8.1 to 8.6 |
| Masse et al., N150105 at 155, 205, and 270 µm (µm) | −6.7, −7.0, −6.0 | | −16.6, −14.0, −10.1 |
| Masse et al., N150607 at 240 and 180 µm (µm) | 12.5, 11.0 | | 20.4, 24.1 |

- **The High Foot case supports the kernel (M).** Pak et al. (OSTI 1378553) simulate a plastic capsule
  with a radius of 1.125 mm. The comparison uses the temperature of N140520 times 0.9 to 1.0, which is
  assumed (L).
- **The two implosions of Masse et al. do not (M).** The kernel result is 1.6 to 2.5 times their shell
  P2. A separate one-dimensional Lagrangian calculation with a linear perturbation computes −12 to
  −13 µm for N150105, so it also exceeds the published value. The published response is about 2.6
  times smaller than a momentum balance on the published trajectory. The cause is unknown.
- **The stagnation is a separate step (M).** The same Lagrangian calculation reproduces the sign change
  of the hot-spot response to early flux in Masse et al. The kernel describes only the shell in
  flight. The calculation is not part of the package.

**Flux histories of HYDRA** (`examples/lpi_ensemble_check.jl kernel`). The shell references are the
simulated hot spots plus the simulated difference between shell and hot spot (Haan et al., OSTI
1410040), or measurements on surrogate shots (Ruof et al., Phys. Plasmas 33, 052706, 2026, OSTI
3367476, Table IV). The last column is the constant flux P2 that would remove the difference from the
shell.

| Shot | µm per % | Shell from the flux (µm) | Shell (µm) | Hot spot (µm) | Required flux P2 (%) |
|---|---|---|---|---|---|
| N170109 | −9.8 | 10.6 | −1.0 | −8.0 | 1.2 |
| N161023 | −9.3 | 5.4 | −2.0 | −7.0 | 0.8 |
| N151020 | −10.8 | 15.0 | 1.5 | −11.5 | 1.2 |
| N140520 | −11.5 | 21.7 | 22.5 | −4.0 | −0.1 |
| N210808 | −12.9 | 35.1 | 9.1 | −2.3 | 2.0 |
| N220919 | −12.6 | 13.8 | | −10.8 | |
| N221204 | −12.6 | 35.3 | 21.7 | 0.3 | 1.1 |

- **About half of the former offset is the difference between shell and hot spot (M).** The computed
  shell exceeds the hot spot by 26 ± 9 µm and the shell reference by 12 ± 9 µm. The remainder
  corresponds to 1.0 ± 0.7% of flux P2. The digitizing error is 0.5%, and Haan et al. do not state
  the radius at which the flux is evaluated.
- **The sign of the shell-to-hot-spot difference is not universal (M).** The shell is more prolate by 5 to
  27 µm for the High Foot, layered CH, HDC, and BigFoot designs. For the beryllium shot N170227, the
  simulated hot spot is more prolate by 5 µm.

**Symcaps.** The case `izumi` starts at 2.75 ns, so it omits the flux of the picket. A separate
calculation from 0.2 ns with a wall albedo of 0.8 or an albedo that increases with time from 0.35
adds at most 3.4 µm to the shell P2 of a shot. It changes the P2 relative to the first shot by at most
1.4 µm. The later start is therefore sufficient, and the picket flux does not account for the error of
N171212 (M).

| Quantity | Former kernel | New kernel |
|---|---|---|
| Izumi, rms error: no absorption, bubble, with ablator (µm) | 16.8, 13.3, 4.2 | 16.6, 13.0, 4.4 |
| N171212 with ablator, −16.0 µm measured (µm) | −10.7 | −10.7 |
| Response to 0.01 of cone fraction with ablator (µm) | 3.0 | 3.0 |
| Measured minus computed P2 with ablator (µm) | −29 ± 4 | −29 ± 4 |
| Half-width of `shift`: bubble, with ablator | 0.72, 0.19 | 0.70, 0.20 |
| Half-width of `change`: bubble, with ablator | 3.6, 3.1 | 3.6, 3.3 |
| 6.2 mm, rms error: no absorption, bubble, with ablator (µm) | 8.8, 5.8, 5.0 | 10.6, 6.3, 6.1 |
| 6.2 mm from N170427: bubble, with ablator (µm) | 6.2, 2.4 | 8.1, 3.5 |
| BigFoot 5.75 mm, slope with ablator for wall fractions of 0, 0.5, and 1 (µm per 0.01) | 3.17, 4.12, 4.76 | 3.18, 4.13, 4.77 |
| BigFoot 5.40 mm, the same | 3.57, 4.27, 4.54 | 3.64, 4.36, 4.63 |
| N221204, mean flux P2: Fig. 10, bubble, with ablator (%) | −3.9, −2.3, 3.4 | −4.1, −2.6, 3.2 |

- **The hohlraum results change little (M).** The kernel integral over the pulse of the 5.75 mm series
  increases by 1%. For the 6.2 mm series, it increases by 3 to 5%, all of it before 5 ns.
- **The error of the 6.2 mm series increases (M).** The two shots with a longer pulse are 2 to 3 µm more
  prolate. This change is smaller than the assumed error of 4 µm per shot.
- **The slope of BigFoot does not have its cause in the kernel (M).** The kernel integral at peak drive
  agrees with Pak et al. and does not change. The excess slope increases with the wall fraction, so
  the response of the flux to the wall motion is the more probable cause.

**Correction of the half-widths.** The former half-widths for outer aims of 5.68 and 5.55 mm, 0.79 and
0.22, could not be reproduced. The former kernel results in 0.66 and 0.26, and the new kernel in 0.66
and 0.27. The range of `shift` with the ablator plasma is therefore ±0.3 instead of ±0.25. The range
of ±0.9 with the bubble remains.

**Frustum** (`examples/frustum_sensitivity.jl`). The kernel integral is −15.3 µm per %, and −12.1 µm
per % from 2 to 6 ns. All responses increase by about 5%, and the conclusions remain.

| Model | Wall | Pointing | Wavelength | Cone fraction | Wall angle | P2 |
|---|---|---|---|---|---|---|
| Measured | | −12 to −7 | 38 to 44 | 3.5 | 38 to 52 | 3 and 30 |
| Bubble | 1 | −13.4 | 0 | 2.5 | 26 | 12 |
| Transfer | 1 | −15.8 | 54 | 3.1 | 22 | 14 |
| Transfer and bubble | 0.5 | −19.0 | 35 | 1.9 | 28 | 38 |
| Transfer and bubble | 1 | −17.0 | 46 | 2.5 | 28 | −7 |
| Transfer and bubble, 44.5° aims farther out | 1 | −14.3 | 50 | 2.7 | 24 | −29 |

**The wall in the ensemble** (`examples/lpi_ensemble_check.jl wall 16`). The table shows the response of
the hot-spot P2 to 0.1 mm of the outer cones in µm. The standard deviation from the wall is 1.8 to
2.3 µm, against 1.8 to 2.2 µm before. The case requires more than 8 GB of memory, so run the two
models in sequence.

| Model, series, and aims | Nominal | Wall std | Plasma std | Range | Published |
|---|---|---|---|---|---|
| Bubble, Izumi | 1.9 | 2.0 | 0.6 | −1.5 to 5.2 | |
| Bubble, 6.2 mm scaled | 1.5 | 2.3 | 0.5 | −2.5 to 5.3 | 5 |
| Bubble, 6.2 mm Zylstra | 7.5 | 2.1 | 0.4 | 3.4 to 11.0 | 5 |
| With ablator, Izumi | 3.0 | 1.9 | 0.3 | −0.9 to 6.2 | |
| With ablator, 6.2 mm scaled | 3.3 | 2.1 | 0.4 | −0.9 to 6.8 | 5 |
| With ablator, 6.2 mm Zylstra | 9.1 | 1.8 | 0.3 | 5.4 to 12.2 | 5 |

**Pointing changes on the HYBRID-E cylinder** (`examples/pointing_change.jl 16 0.45`). The P2 change is
−0.99 ± 0.90% for 0.1 mm of the outer cones and −5.10 ± 3.40% for 0.5 mm. The former values are −0.97 ±
0.89% and −5.06 ± 3.29%. The mode 1 of the three cases with a missing quad changes by 0.01%.

> **Superseded (2026-12-25)** for the tables of symcaps, BigFoot, the frustum, the wall ensemble, and
> the pointing changes by "Wall albedo against time in the shape studies". The kernel and its tests
> remain.

### Wall albedo against time in the shape studies

The computed effect of the cone fraction was too large for BigFoot and too small for the frustum. This
section examines the inputs of the flux model that control this effect (2026-12-25).

**Inconsistent albedos.** The studies used different wall albedos for the same physics. The symcaps
and BigFoot used a constant value of 0.8 for the capsule flux and a table by estimate, from 0.7 at 2.5 ns
to 0.89 at 6.5 ns, for the ablation temperature. The frustum used 0.916, the DU loss at the
reference temperature of 250 eV and 4.5 ns. The HYBRID-E pointing study used 0.91 to 0.93 in the same
way. The warning of `Scenario` about this choice was disabled with `albedo = :reference`.

**One source for all studies.** `uniform_drive_history` solves the power balance of a hohlraum
with a uniform flux and the wall loss of `drive_history` at the effective time. It has no
fitted parameter.

| Check | Result | Confidence |
|---|---|---|
| Closed sphere, constant power, self-similar solution | temperature within 0.1% from 1 ns | H |
| Mesh `drive_history` of BigFoot, 5.75 mm | wall albedo within 0.006 and temperature within 8 eV from 2.5 ns | H |
| N170827, dynamic model of Young et al. (2020) | within 0.035 at 4 to 4.5 ns and 0.02 from 5 ns; 0.05 to 0.16 too high before 4 ns | M |

| Albedo at (ns) | 2.5 | 3 | 4 | 5 | 6 | 7 | 8.5 |
|---|---|---|---|---|---|---|---|
| BigFoot, 5.75 mm | 0.77 | 0.77 | 0.83 | 0.87 | | | |
| Frustum, DU | 0.78 | 0.81 | 0.85 | 0.89 | 0.92 | | |
| N221204, DU | | | 0.81 | 0.82 | 0.87 | 0.90 | 0.92 |

**Static decomposition of the BigFoot slope.** The values are the change of the flux P2 in % for 0.01
of the cone fraction, without plasma effects, for an albedo of 0.8 and β = 0.6.

| Case | 5.75 mm | 5.40 mm |
|---|---|---|
| Fixed wall | −0.45 | −0.56 |
| Wall displaced by 0.42 mm | −0.68 | −0.72 |
| The same, outer spots at the initial height | −0.59 | −0.65 |
| Displaced wall with an albedo of 0.9 | −0.50 | −0.54 |

The motion of the outer spots toward the entrance holes causes 35 to 45% of the increase.
The smaller case radius causes the rest. An albedo of 0.9 instead of 0.8 reduces the slope by 25 to
26%, so the albedo is as important as the wall motion.

**BigFoot** (`examples/lpi_ensemble_check.jl bigfoot`), slope in µm per 0.01, with the bubble and ablator
plasma.

| Case | 5.75 mm | 5.40 mm |
|---|---|---|
| Measured, two analyses | 2.35, 2.79 | 2.21, 1.90 |
| HYDRA (Baker et al.) | 3.06 | 2.92 |
| Former constant albedo, wall fraction 0, 0.5, 1 | 3.18, 4.13, 4.77 | 3.64, 4.36, 4.63 |
| Computed albedo, wall fraction 0, 0.5, 1 | 2.91, 3.76, 4.33 | 3.34, 3.99, 4.23 |
| Albedo of Young et al. for N170827, wall fraction 0.5 | 4.10 | 4.31 |
| Computed albedo, 0.5, inner aims 0.5 mm nearer to the waist | 3.9 | 4.2 |
| Computed albedo, 0.5, inner aims 0.5 and 1 mm farther from it | 3.4, 2.7 | 3.3, 2.5 |
| Computed albedo, 0.5, inner radii of Jones et al. (2003) | 3.5 | 3.5 |
| Computed albedo, 0.5, outer aims 0.2 mm toward the waist | 3.4 | 3.6 |

- **The computed albedo removes about a tenth of the slope (M).** With half of the wall motion, the
  excess over HYDRA decreases from 35 to 23% (5.75 mm) and from 49 to 37% (5.40 mm).
- **The wall fraction of 0.5 has independent support (M).** Fig. 1(b) of Berger et al. (OSTI 1545352)
  shows the outer rays of a LASNEX simulation of N180128 at 5 ns. They end 0.32 mm inside the initial
  wall on average. Scaled to the 5.75 mm hohlraum, this is 0.28 mm, or 0.6 of the full displacement.
- **The inner aims can account for the remaining excess (L).** They are unpublished. Aims 0.5 to 1 mm
  farther from the waist result in the slope of HYDRA at both diameters. This is an explanation by an
  unknown input, not a result, and the aims were not changed.
- **Cross-beam transfer is excluded (M).** Berger et al. did not use it for BigFoot and state that it is
  small. The dependence on the diameter is not significant, because the three cone fractions
  at 5.40 mm have a range of only 0.05.

**Symcaps** (`izumi 12` and `midscale 12`), rms errors in µm. No parameter was adjusted.

| Quantity | Former albedos | Computed albedo |
|---|---|---|
| Izumi: no absorption, bubble, with ablator | 16.6, 13.0, 4.4 | 16.7, 13.2, 4.7 |
| Response to 0.01 of cone fraction with ablator (2.7 published) | 3.0 | 2.5 |
| Measured minus computed P2 with ablator | −29 ± 4 | −30 ± 4 |
| Half-width of `shift`: bubble, with ablator | 0.70, 0.20 | 0.84, 0.26 |
| 6.2 mm: no absorption, bubble, with ablator | 10.6, 6.3, 6.1 | 7.4, 4.6, 3.7 |
| 6.2 mm from N170427: bubble, with ablator | 8.1, 3.5 | 9.0, 6.1 |

- **The independent 6.2 mm series improves (M).** The error of its changes decreases by 27 to 39%,
  depending on the model. The Izumi series hardly changes. The prediction across the two series becomes worse.
- **The ranges of `shift` remain,** ±0.9 with the bubble and ±0.3 with the ablator plasma. N171212 changes
  still less than measured, −7.7 against −16.0 µm, and is now outside its spread.

> **Superseded (2026-12-25)** for the frustum table below and its three conclusions by "Frustum: timing of
> the transfer and unpublished aims". The rows without transfer remain, except for the cone fraction.

**Frustum** (`examples/frustum_sensitivity.jl`), in µm of hot-spot P2.

| Model | Wall | Pointing | Wavelength | Cone fraction | Wall angle | P2 |
|---|---|---|---|---|---|---|
| Measured | | −12 to −7 | 38 to 44 | 3.5 | 38 to 52 | 3 and 30 |
| No plasma effects | 0.5 | −18.6 | 0 | 2.9 | 25 | 65 |
| Bubble | 1 | −17.0 | 0 | 3.0 | 32 | −9 |
| Transfer | 1 | −21.0 | 72 | 3.7 | 27 | −11 |
| Transfer and bubble | 0.5 | −25.0 | 48 | 2.2 | 36 | 23 |
| Transfer and bubble | 1 | −22.4 | 63 | 3.0 | 35 | −36 |
| Transfer and bubble, 44.5° aims farther out | 1 | −18.9 | 69 | 3.2 | 29 | −65 |

- **The cone fraction and wall angle improve (M).** The response to the wall angle was 28 µm and
  is now 35 to 36 µm, near the lower limit of the measurement. The cone fraction with transfer, bubble,
  and full wall motion is 3.0 instead of 2.5 µm.
- **The pointing becomes worse (M).** It is 1.9 to 2.1 times the upper limit of the measurement with
  transfer and bubble, against 1.4 to 1.6 before. The albedo of 0.916 had hidden a part of this error.
  The response to the wavelength is also too large with the full wall motion.
- **No common factor corrects the frustum (H).** The measured ratio of the pointing to the cone fraction
  is 2.0 to 3.4, and the computed ratio is 5.9 to 11 with transfer and bubble for wall fractions of 0.5
  and 1. This ratio does not depend on the conversion to µm.

**Pointing changes on the HYBRID-E cylinder** (`examples/pointing_change.jl 16 0.45`), in % of P0. The ±
values are standard deviations over 16 members, and the next columns are the parts of the sources.

| Quantity | Former albedo | Computed albedo | Bubble | Transfer | `shift` | `change` | Wall |
|---|---|---|---|---|---|---|---|
| P2, outer cones 0.1 mm | −0.99 ± 0.90 | −1.27 ± 1.17 | 0.08 | 0.34 | 0.06 | 1.00 | 0.11 |
| P2, outer cones 0.5 mm | −5.10 ± 3.40 | −6.36 ± 4.47 | 0.24 | 0.79 | 0.08 | 3.97 | 0.62 |
| Drive, outer cones 0.5 mm | 3.57 ± 1.25 | 4.62 ± 1.75 | 0.07 | 0.35 | 0.08 | 1.51 | 0.58 |
| Mode 1, quad missing | 0.61 ± 0.25 | 0.73 ± 0.30 | 0.03 | 0.02 | 0.02 | 0.24 | 0.04 |
| Mode 1, ring at 8/7 power | 0.17 ± 0.25 | 0.25 ± 0.30 | 0.03 | 0.03 | 0.01 | 0.24 | 0.03 |
| Mode 1, ring respaced | 0.09 ± 0.22 | 0.13 ± 0.26 | 0.02 | 0.02 | 0.02 | 0.21 | 0.02 |

The former values of mode 1 and the drive are from the table with the former kernel, which changes
mode 1 by 0.01%.

- **The reference albedo understates every response to the pointing (M).** The P2 and drive responses
  increase by 25 to 29%, and the mode 1 of a missing quad by 20%. The uncertainty increases in
  proportion, so the relative uncertainty and the ranking of the sources remain.
- **A pointing study at one time needs the albedo of that time (H).** Use `uniform_drive_history` or a
  `drive_history` with `history_state`. `albedo = :reference` is adequate only for the comparison
  of numerical methods.

**The wall in the ensemble** (`wall`). The case exceeded the memory of a 15 GB machine, because each
table contained the view factors of its scenarios. The tables now contain only the responses. The results
of `signal` and `bigfoot` are identical, and the case requires about 4 GB.

The table shows the response of the hot-spot P2 to 0.1 mm of the outer cones in µm.

| Model, series, and aims | Nominal | Wall std | Plasma std | Range | Published |
|---|---|---|---|---|---|
| Bubble, Izumi | 1.9 | 1.8 | 0.6 | −1.1 to 4.9 | |
| Bubble, 6.2 mm scaled | 1.5 | 1.9 | 0.4 | −1.7 to 4.5 | 5 |
| Bubble, 6.2 mm Zylstra | 6.4 | 1.7 | 0.3 | 3.1 to 9.2 | 5 |
| With ablator, Izumi | 3.0 | 1.6 | 0.3 | −0.4 to 5.8 | |
| With ablator, 6.2 mm scaled | 2.9 | 1.7 | 0.3 | −0.6 to 5.8 | 5 |
| With ablator, 6.2 mm Zylstra | 7.8 | 1.5 | 0.3 | 4.7 to 10.2 | 5 |

The next table shows the rms error of the hot-spot P2 changes in µm for wall fractions with the nominal
emission exponent of 0.6. The fixed Lambertian wall is the model of `izumi` and `midscale`, but the time
steps here are longer.

| Model and series | Fixed Lambertian | 0 | 0.5 | 1 |
|---|---|---|---|---|
| Bubble, Izumi | 13.5 | 14.9 | 11.9 | 10.0 |
| Bubble, 6.2 mm scaled | 3.9 | 2.9 | 6.9 | 10.6 |
| With ablator, Izumi | 5.6 | 7.3 | 8.1 | 16.5 |
| With ablator, 6.2 mm scaled | 2.6 | 2.1 | 4.2 | 7.2 |

- **The wall remains the largest source for the pointing response (M).** Its standard deviation decreases
  from 1.8 to 2.3 µm to 1.5 to 1.9 µm. Every range with a published value contains it.
- **The symcaps with the ablator plasma prefer a small wall fraction (M).** The best fractions for the
  6.2 mm series with the aims of Zylstra are larger, so this preference depends on the aims. It is in
  conflict with the LASNEX result of about 0.6 for BigFoot. The ranges of the ensemble contain
  all measurements, and the range of the wall fraction therefore does not change.

**Error of the loss in a pointing change** (`change` and `signal`).

| Quantity | Former albedos | Computed albedo |
|---|---|---|
| Half-width of `change`: bubble, with ablator | 3.6, 3.3 | 3.5, 2.2 |
| `change` of N180117 from the gated signal: bubble, with ablator | | −0.7 ± 0.6, −0.8 ± 0.6 |
| `change` of N180117 from the integrated signal: bubble, with ablator | | 0.7 ± 0.7, 0.6 ± 0.6 |

The ranges of `change` remain ±4 with the bubble and ±3 with the ablator plasma. The two signals of
N180117, which changes only the pointing, agree with the computed loss within about 1 in units of
`change`, as before.

**Sensitivities at one time** (`examples/lpi_sensitivity.jl`), as changes of the capsule-flux P2 in % of P0.
The albedo at the time of the run replaces the reference albedo.

| Case, time (ns) | P2 | Opacity | Speed | Stagnation | Clamp | std | Former std |
|---|---|---|---|---|---|---|---|
| Cylinder, 5.6 | −16.4 | −3.9, +3.4 | −1.9, +1.9 | 0 | ±0.8 | 2.6 | 2.0 |
| Cylinder, 6.1 | −7.4 | −4.1, +3.1 | −2.0, +2.0 | 0 | ±0.4 | 2.6 | 2.1 |
| Cylinder, 7.5 | +3.3 | −1.8, +0.6 | −0.5, +0.3 | −1.2, +0.5 | 0 | 1.0 | 0.9 |
| Frustraum, 5.6 | −9.0 | −2.5, +2.2 | −1.0, +0.9 | 0 | ±0.5 | 1.6 | 1.2 |
| Frustraum, 7.5 | +0.4 | −1.7, +0.7 | −0.7, +0.4 | −0.6, +0.1 | 0 | 0.9 | 0.8 |
| Split quads, 5.6 | −16.1 | −3.2, +2.9 | −1.6, +1.6 | 0 | ±0.7 | 2.7 | 2.1 |
| Split quads, l = 2 departure, 5.6 | 0.28 | +0.8, 0.0 | +0.3, −0.3 | 0 | 0.0 | 0.8 | 0.6 |
| Split quads, l = 2 departure, 6.1 | 2.3 | −0.1, −0.1 | 0.0 | 0 | ±0.1 | 0.8 | 0.7 |

### Frustum: timing of the transfer and unpublished aims

The computed response of the frustum to the outer pointing is about twice the measurement of Baker et
al. (2023). This section tests whether the unpublished inputs explain the difference (2026-12-25).

**Error in the timing of the transfer model.** The saturation of `hybride_cbet_iraum` changes at the start
of the final rise. The study shifted this change by −0.5 ns relative to N221204, which placed it at
3.4 to 3.6 ns. The final rise of the frustum pulse starts at 3.06 ns, and the final rise of N221204 starts
at 4.11 ns on the delivered pulse (`pulse_rise`). The correct shift is −1.1 ns. With the former
value, the high saturation limit of the foot applied up to a power of 460 TW. The computed slope of the
cone fraction was then 0.30 per Å at 3.4 ns, against 0.09 to 0.12 per Å after the change. Shifts of −1.1 to
−1.8 ns differ by at most 0.7 µm in the pointing and 2.5 µm per Å in the wavelength.

**Time steps.** Steps of 0.8 ns omitted a part of the change of the cone fraction at peak power, which
starts at 3.4 ns. With steps of 0.4 ns, this response increases by 16 to 20%. The other responses change
by at most 2 µm.

**Results** (`examples/frustum_sensitivity.jl`), in µm of hot-spot P2.

| Model | Wall | Pointing | Wavelength | Cone fraction | Wall angle | P2 |
|---|---|---|---|---|---|---|
| Measured | | −12 to −7 | 38 to 44 | 3.5 | 38 to 52 | 3 and 30 |
| No plasma effects | 0.5 | −18.6 | 0 | 3.3 | 25 | 65 |
| No plasma effects | 1 | −15.2 | 0 | 4.4 | 23 | 18 |
| Transfer | 0.5 | −21.7 | 42 | 3.3 | 27 | 50 |
| Transfer | 1 | −18.7 | 55 | 4.3 | 26 | 0 |
| Bubble | 0.5 | −20.3 | 0 | 2.7 | 32 | 44 |
| Bubble | 1 | −17.0 | 0 | 3.6 | 32 | −9 |
| Transfer and bubble | 0 | −23.6 | 24 | 1.8 | 32 | 85 |
| Transfer and bubble | 0.5 | −23.0 | 36 | 2.7 | 34 | 31 |
| Transfer and bubble | 1 | −20.1 | 47 | 3.5 | 34 | −25 |
| Transfer and bubble, 44.5° aims farther out | 1 | −16.8 | 52 | 3.8 | 28 | −53 |

**Joint sample of the unpublished inputs.** The sample has 31 members with transfer and bubble. It varies
the inner aims by ±0.5 mm in z and ±0.3 mm in r, the 44.5° aims by 0 to 0.4 mm away from the waist, and
the outer aims by ±0.2 mm in r. It also varies the cone fraction from 0.25 to 0.4 and the wall fraction
from 0.4 to 1.

| Quantity | Range of the sample | Measured |
|---|---|---|
| Pointing (µm for 0.1 mm) | −26.7 to −13.0 | −12 to −7 |
| Wavelength (µm per Å) | 29 to 51 | 38 to 44 |
| Cone fraction (µm per 0.01) | 2.2 to 4.0 | 3.5 |
| Wall angle (µm for 2°) | 16 to 46 | 38 to 52 |
| Ratio of the pointing to the cone fraction | 3.5 to 12 | 2.0 to 3.4 |
| Ratio of the wall angle to the pointing | 1.3 to 1.8 | 3.2 to 7.4 |

- **The wavelength and cone fraction now agree (M).** With transfer and bubble, wall fractions of 0.5
  and 1 result in 36 and 47 µm per Å and in 2.7 and 3.5 µm per 0.01. These values bracket or agree with
  the measurements. The transfer model is not fitted to these shots.
- **The aims do not explain the pointing (H for the model, M for the ranges).** No member agrees with the
  measured pointing. The aims that reduce the pointing also reduce the response to the wall angle, with
  a correlation of −0.92. The members with a wall-angle response of 33 µm or more have a pointing response
  of −21 to −27 µm.
- **The two outer responses have opposite errors (H).** A larger wall angle moves the outer spots toward the
  waist, so the model computes nearly proportional responses. The measured ratio is at least 1.7 times
  the largest ratio of the sample. This result does not depend on the conversion to µm. A correction of
  the kernel, aims, or wall fraction therefore cannot correct both responses.
- **A missing effect of the wall plasma is the probable cause of the wall-angle error (L).** Baker et al.
  attribute 29 of 45 µm to a slower bubble and a larger transfer from the changed plasma flow. The model
  includes the slower bubble but no dependence of the transfer on the flow direction.
- **The 44.5° cone causes most of the pointing response (H).** Without plasma effects, it contributes
  11 of 15 µm for equal displacements of both cones. The transfer adds 3 µm, mainly from the 50° cone
  before the final rise. No data exist for the dependence of the transfer on the pointing.
- **For a design with a conical wall, the computed response to the outer pointing is probably too large by
  a factor of 1.4 to 3 (M).** The symcaps in cylinders do not show this error: the published 5 µm per
  0.1 mm is within the range of the wall ensemble.
