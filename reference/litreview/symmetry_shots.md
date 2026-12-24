# NIF shots with a measured shape and a published pulse

This literature review (2026-12-23) supports ROADMAP item 39. The range of `InnerLossError`
rests on seven symcaps in one hohlraum size (Izumi et al., Phys. Plasmas 28, 022706 (2021)).
The review lists other shots that can narrow the range or show that it depends on the
platform.

Confidence: **H** = the value or statement was checked in the accepted manuscript, **M** = read
once in the manuscript or a figure during the search and not rechecked, **L** = inference. The
sources are the OSTI copies cited below, which are not kept in the repository. No value here is
digitized to the standard of `data/`. A missing journal page number was not verified.

## 1. Requirements

A usable shot needs a measured P2 with an error, hohlraum dimensions and gas fill, capsule
radius and thickness, and either cone powers or the total power and cone fraction against
time. Shots without a wavelength separation Δλ are preferred, because cross-beam transfer adds
a separate uncertainty. About 24 shots outside the repository meet most of these requirements,
and about 17 of them have a gas fill of 0.15–0.6 mg/cm³. Few are complete.

## 2. Usable series, in order of preference

### 2.1 HDC "midscale" symcaps, 6.2 mm

The source is Berzak Hopkins, 45th EPS Conference on Plasma Physics (2018), LLNL-CONF-753728,
OSTI 1762874, Fig. 6. The P2 values are **H**.

| Shot | Change | P2 (µm) |
|---|---|---|
| N160221 | 5.75 mm "subscale", designed and measured round | −0.7 |
| N170206 | first midscale shot, designed round | −7.4 |
| N170417 | fill 0.45 mg/cm³ and a higher peak cone fraction | −0.7 |
| N170702 | higher peak cone fraction | +2.4 |
| N170731 | longer pulse, 44° beams moved 350 µm inward | +7.6 |
| N170926 | picket of 44 TW instead of 56 TW, both outer cones moved 100 µm inward | +19.2 |

- **Targets.** The hohlraum diameter is 6.2 mm, and the fill is 0.3 mg/cm³ unless listed (H).
  The capsules have an inner radius of 910 µm and a thickness of 70 µm (H). The subscale values
  are 844 and 64 µm in a 5.75 mm hohlraum (H), as for the Izumi base shot. The midscale length
  is 11.3 mm, and separate slides show an LEH diameter of 3.65 mm (M).
- **Pulse.** Fig. 6 shows the total power, picket, and cone fraction against time as raster
  images (H). N170206, N170417, and N170702 share one curve of the total power, and N170417 and
  N170702 share one curve of the cone fraction. The figure omits the cone fraction of N160221.
- **Sensitivities.** The paper states about 3 µm per 1% of peak cone fraction at 0.3 mg/cm³ and
  5 µm per 100 µm of outer pointing (H). It expects 9 µm from the 44° shift and measures 5 µm
  together with the longer pulse, and it attributes 7 µm to the picket (H).
- **Missing inputs.** The paper has no P2 errors, and several inputs change together between
  shots.
- **Shot number.** Zylstra et al. (2019) use the number N170702 for a layered beryllium shot, and
  Table V of Kritcher et al. (2018, OSTI 1463835) agrees with them (H). The number of the symcap
  may be a misprint (L).

This series is the best first test. It has the ablator of the calibration, a diameter between
the Izumi platform and N221204, and no wavelength separation. The authors attribute the
unexpected oblate shape of N170206 to hindered laser propagation late in the pulse (H). The
bubble and ablator models represent this process.

### 2.2 HYBRID-B, 6.72 mm, DT-layered

The table is from Hohenberger et al., Phys. Plasmas 27(11) (2020), doi:10.1063/5.0019083,
OSTI 1722967, Table I (**H**). Kritcher et al., Phys. Plasmas 27(5) (2020),
doi:10.1063/5.0004221, OSTI 1842432, describe the design and the tuning shots.

| Shot | Inner radius (µm) | LEH (mm) | Fill (mg/cm³) | Peak cone fraction (%) | X-ray P2 (µm) | Neutron P2 (µm) |
|---|---|---|---|---|---|---|
| N180429 | 999 | 4.0 | 0.45 | 33.5 | +13.7 ± 5.2 | |
| N180708 | 1000 | 4.0 | 0.45 | 33.5 | −2.5 ± 1.4 | 0.1 ± 1.2 |
| N181007 | 1050 | 3.64 | 0.45 | 33.9 | −18.8 ± 2.8 | −22.8 ± 3.2 |
| N181104 | 1050 | 4.0 | 0.45 | 33.6 | −8.1 ± 2.4 | −3.2 ± 1.9 |
| N181203 | 1050 | 3.64 | 0.30 | 33.1 | −17.1 ± 1.0 | −19.7 ± 3.2 |
| N181209 | 1099 | 4.0 | 0.30 | 33.5 | −14.8 ± 1.5 | |
| N190203 | 1050 | 4.0 | 0.45 | 34.0 | −11.6 ± 1.3 | −14.0 ± 1.7 |
| N190318 | 1099 | 4.0 | 0.45 | 33.8 | −13.9 ± 0.1 | −11.3 ± 1.6 |

- **Exclusions.** The authors omit N180708 for a 3D asymmetry of the laser delivery and
  N190203 for high-Z contamination of the capsule (H).
- **Pointing.** The outer quads are split by 450 µm at the LEH, and the 44° and 50° cones are
  separated by about 430 µm along the axis (H).
- **Pulse.** Only N181104 has published inner and outer powers against time (Fig. 2, M).
- **Layered capsules.** The conversion from flux to core P2 is calibrated on gas-filled
  capsules. BigFoot layered shots are 9 µm (x-ray) and 14 µm (neutron) more oblate than
  gas-filled shots at the same cone fraction (Baker et al. 2018, H). The two types therefore
  need a correction before they are combined.

**Effect of the fill.** The HYBRID-B tuning shots at 0.3 mg/cm³ were more prolate than the
shots at 0.45 mg/cm³. HYDRA has the opposite trend and needs a multiplier above 1.085 on the
peak cone fraction at the lower fill (H). The two layered pairs show a change of only about
2 µm, within the errors (H). `BubbleAbsorption` absorbs less at a lower fill, and it has the
measured sign for the Izumi symcap N180103. For HDC capsules, the open question is therefore
the size of the effect and not its sign (L).

CH capsules show the other sign. Ralph et al. (2018, OSTI 1469454) measured −29 ± 3 µm for
N160202 at 0.3 mg/cm³, which is more oblate than their shots at 0.6 mg/cm³. They attribute it
to weaker tamping of the wall and ablator plasma (H). These pulses are longer than HDC pulses,
so the expansion may dominate the opacity (L).

### 2.3 BigFoot, 5.40, 5.75, and 6.0 mm

- **Cone fraction scan.** Baker et al., Phys. Rev. Lett. 121, 135001 (2018), OSTI 1557930,
  Fig. 2a, drove one HDC capsule size in hohlraums of 5.75 and 5.40 mm. The approximate P2 at
  5.75 mm is −1, +18, and +36 µm at cone fractions of 0.185, 0.23, and 0.335. At 5.40 mm it is
  +7, +14, and +19 µm at 0.285, 0.30, and 0.335. These values are estimates from a small raster
  figure (M). The shot numbers of the symcaps and the cone powers are missing. The digitized values
  are in `data/baker2018_fig2.csv`, and `examples/lpi_ensemble_check.jl bigfoot` computes the scan.
- **Extended pulse.** Hohenberger et al., Phys. Plasmas 26(11) (2019), doi:10.1063/1.5121435,
  OSTI 1597590, compare two shots at 6.0 mm. N170705 has +0.8 ± 0.9 µm at a cone fraction of
  33.4%, and N170717 has −0.7 ± 0.8 µm at 36.9% with a foot that is 600 ps longer (H). One beam
  was missing on N170717 (H). Fig. 4 shows the inner and outer powers of both shots (M). The
  authors' flux model needs a weight of about 60% on the inner beams to reproduce N170705, and
  it predicts the wrong sign of the change (H).

### 2.4 Beryllium capsules, 6.72 mm

These shots have the best cone powers and another ablator. They test the ablator-plasma model
and are not a calibration set for HDC.

- **Large capsules.** Zylstra et al., High Energy Density Phys. 34, 100747 (2020),
  doi:10.1016/j.hedp.2020.100747, OSTI 1765280, report P2/P0 in Table 1 (H). The values are
  −8.1 (+9.5, −4.9)% for N171226-001 (outer radius 1120 µm, 0.3 mg/cm³, without a picket),
  +17.7 (+11.9, −3.7)% for N171226-002 (1025 µm, 0.6 mg/cm³), and −25.3 (+11.2, −4.2)% for
  N171227-001 (1120 µm, 0.6 mg/cm³). The bang times are later than in simulations (H), so the
  drive is uncertain.
- **Layered capsules.** Zylstra et al., Phys. Plasmas 26(5) (2019), doi:10.1063/1.5098319,
  OSTI 1729727, show the powers of four shots in Fig. 9 and their shapes in Fig. 8. The x-ray and
  neutron values differ by up to 10% of P0 (M).
- **Tuning shots.** Zylstra et al., Phys. Plasmas 25(10) (2018), doi:10.1063/1.5041285,
  OSTI 1484649, report P2/P0 between −6 and +22% for six shots (M). The pulse is nominal, and
  the energy, picket, and cone fraction are listed for each shot.
- **Full-scale capsules.** Simakov et al., Phys. Plasmas 24(5) (2017), doi:10.1063/1.4983141,
  OSTI 1357132, report P2/P0 without errors (H). The values are about −25% for N160327, −45% for
  N160831, and −16% for N151229. The last image may be saturated.

### 2.5 Near-vacuum hohlraums, 5.75 mm

Turnbull et al., Phys. Plasmas 23(5), 052710 (2016), doi:10.1063/1.4950825, OSTI 1377764, report
six shots with the capsule of the Izumi base shot and a fill of 0.032 mg/cm³. P2/P0 is between
−47 and +35% (M). The two cones have the same wavelength, and the authors expect minimal
transfer (H). Fig. 2 shows the total power and cone fraction. The bubble scaling is not
calibrated at this fill, so the series only tests an extrapolation.

## 3. Scatter between shots

The published scatter is a lower limit for the residual of any model.

| Source | Shots | Scatter of P2 (1σ unless stated) | Confidence |
|---|---|---|---|
| Landen et al., LLNL-PROC-800058, OSTI 1765276 | 10 CH symcaps, 0.96 mg/cm³ | 6 µm | H |
| Same | CH symcaps, 0.6 mg/cm³ | about 3 µm | H |
| Döppner et al., Phys. Plasmas 27(4) (2020), doi:10.1063/1.5135921, OSTI 1635085 | N180130, N180619, and N181018, with +0.7, −5.9, and −8.2 µm | 4.6 µm (*derived*) | H |
| Thomas et al., Phys. Plasmas 27(11) (2020), doi:10.1063/5.0019191, OSTI 1711432 | 4 BigFoot layered shots | range of ±8 µm | H |

- **Laser fault in 2018.** Landen et al. attribute the negative P2 in 2018 to a poor
  reproducibility of the outer-cone peak power (H). Seven pairs of layered repeats differ by
  2 to 17 µm (H). The calibration symcaps N180102, N180103, N180117, and N180705 are also from
  2018, and it is not known whether the fault affected them (L).
- **Conversion.** Landen et al. equate 3 µm of core P2 to 0.01 of peak cone fraction (H). This
  agrees with the 2.7 µm of Callahan et al. (2018) in the calibration.
- **Comparison with the models.** The rocket-model kernel results in 9 µm of shell P2 per 1% of
  flux P2 for the Izumi base shot, so 3–6 µm is about 0.3–0.7% of P0 (*derived*, M). The
  residuals of the six symcaps are 13.3 µm rms with the bubble and 4.2 µm with the ablator plasma.
  The second value is comparable to the scatter between repeated shots.

## 4. Shots that lack an essential input

| Source | Shape | Missing input |
|---|---|---|
| Döppner et al. (2020), OSTI 1635085, ten CH shots, 6.72 mm, Δλ = 0 | errors of about 1 µm | cone powers against time |
| Loomis et al. (2018), OSTI 1463550, N160717 and N160728, Be, outer radius 800 µm | about +10 and −7 µm | powers of the individual shots |
| Moore et al., Phys. Rev. E 102, 051201 (2020), OSTI 1763947, N190206-001, 6.72 mm | P2/P0 −10.5 (+0.2, −0.9)% | cone powers, Δλ |
| Ralph et al. (2018), OSTI 1469454, N160202 and N151220 | −29 ± 3 and −22 ± 3 µm | pulses |
| Sio et al. (2023), OSTI 1989991, N210912, C₅H₁₂ fill | −10 ± 3 µm | length, Δλ |
| Hall et al. (2017), OSTI 1361586, fills of 0.6–1.6 mg/cm³ | not reported | shape |
| Kritcher et al., OSTI 1756741, N190918, N191007, and N191110, HYBRID-E, Δλ 1.25–1.35 Å | P2/P0 −7, −21, and −10% | cone powers not confirmed |

The shapes of Döppner et al., Moore et al., and Ralph et al. are **H**. The other entries are
**M**.

## 5. Changes of the pointing

This search (2026-12-24) looked for a measured or simulated inner-beam loss at two pointings, to
replace the extrapolated range of `change` in `InnerLossError`.

| Source | Change of the outer pointing | Result |
|---|---|---|
| Izumi et al., Phys. Plasmas 28, 022706 (2021), OSTI 1773252, N180117 against the base shot | quads split by ±400 µm in azimuth, 44.5° cone 200 µm toward the waist, 50° cone 200 µm away from it | thin-wall signal of the inner spots 1.22 times the base (camera) and 1.60 times (image plate), P2 +13.6 µm (H) |
| Same, N180917 against N180705 | the same, with a larger capsule and half the fill | signals 0.83 and 0.66 times, P2 +28.3 µm (H). A quad fired early on one shot, and a quad was missing on the other |
| Baker et al., Phys. Plasmas 30, 092708 (2023), doi:10.1063/5.0163396, OSTI 2222631, N200217 and N200108, frustum | both outer cones 200 µm along the axis | P2 24 µm after a correction for the cone fraction (H) |
| Same, N200721 and N201018 | 100 µm | P2 7 µm, or 10–12 µm after a wavelength correction (H) |
| Same, N210608 and N210724 | wall angle 25° instead of 23°, equivalent to 130 µm and 5° of spot angle | P2 +45 µm (H). The authors explain 16 µm with the spots and assign 29 µm to less inner-beam loss and more cross-beam transfer |
| Amendt et al. (2014), OSTI 1809149, N130502 and N131011, rugby, 1.2 mg/cm³ | both outer cones 500 µm toward the waist, quads split in azimuth by 400 (unit not legible in the extracted text) | core P2/P0 from −71 to +6% (H). Neon was added to the fill |
| Peterson et al. (2014), LLNL-JRNL-654185, OSTI 1149542, simulation | one outer or inner quad missing | drive 97.5% and 100.6%, outer case 4.5% peak to valley (M). The absorption is fixed |

- **The thin-wall signals are the only direct measurement found.** They are the emission above
  about 7 keV of the inner spots at the waist and scale approximately as the intensity cubed (H
  for the statement in the 2021 paper). The camera has a comparison accuracy of 23% (H).
- **The frustum pairs are a weak limit on the loss.** View factors without absorption result in
  6 to 13 µm per 100 µm, depending on the wall displacement, which contains both measurements.
- **The largest shift is not usable.** The rugby pair changes the shift, quad splitting, and fill
  together, at a gas density 4 times the calibration.
- **I-Raum.** The abstract of Robey et al. (2018) states that the pocket increases the time for the
  inner beams by about 1 ns. The full text was not available.

## 6. Sources not found or not read

- The full texts of Divol et al. (2017), Le Pape et al. (2016), and the I-Raum papers were not
  available. Divol et al. may contain the cone fraction of N160221 that Sec. 2.1 needs (L).
- The supplement of Baker et al. (2018), which contains the BigFoot pointing, was not available. The
  outer aims can be read from the rays in Fig. 1(b) of Berger et al., Phys. Plasmas 26, 012709 (2019)
  (OSTI 1545352), for a 6.0 mm hohlraum: 5.49 mm (44.5°) and 6.14 mm (50°) on the axis (M).
- The archived data of Thomas et al. (OSTI 1886921) are on a server that was not accessible.
- Theses and conference slides were barely searched, and double-shell, wetted-foam, and 2ω
  series were not searched.

- The meeting abstracts of the APS Division of Plasma Physics were not accessible.

## 7. Use

The midscale series is digitized (`data/berzakhopkins2018_fig6.csv`), and the comparison is in
the research notes, "Test on the symcaps in a 6.2 mm hohlraum". Both ranges of
`InnerLossError` contain the four changes of P2. The series does not separate the absorption
models, because a calculation without absorption has the same accuracy. HYBRID-B is the second
test, for changes among layered shots. Its capsule radius and fill vary at a nearly constant
cone fraction, so it tests the absorption more directly (L).
