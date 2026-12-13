# Alternative hohlraum models and calibration measurements

This review supplements the Briareus literature notes as of December 12, 2026. The most
useful new experiments isolate the gold wall, resolve the source in space, or sample
the drive near the capsule. A single entrance-hole brightness history cannot distinguish
source location, wall loss, and aperture history. The papers below provide separate
constraints on these quantities, although several require a model to interpret the
measurement.

The comparisons below are proposals. No model coefficients were fitted and no curves
were digitized for this review. Figure references identify specific material to
extract. Each section distinguishes observations from quantities inferred through
simulation. Descriptions based on abstracts have an explicit qualification.

## Wall energy and the falling drive

[Shen and Lan (2026), Phys. Plasmas 33, 063302](https://doi.org/10.1063/5.0334747)
describe a model with two ordinary differential equations for Marshak wave propagation
and the overall energy balance. A self-similar temperature profile reduces the material
response to one dimensionless parameter calibrated against a reference re-emission
factor. The abstract and published figure descriptions support this interpretation.
The model provides a useful independent implementation of thermal memory, although it
shares the self-similarity assumption with Briareus.

The present [wall history](../../src/history.jl) uses an effective time during heating
and superposes a response to cooling below the maximum temperature. A comparison with
the coupled equations could isolate the effect of the thermal history approximation
in a uniform cavity. Compare the net wall energy, time of peak emission, and emitted
energy after the pulse under the same incident history. A discrepancy in an integrated
hohlraum calculation would also depend on the laser conversion, aperture, and capsule
histories.

[Z. Zhang et al. (2024), Matter Radiat. Extremes 9, 037601](https://doi.org/10.1063/5.0177038)
used a separate gold cavity illuminated by two primary cavities. Figures 3(b,c) and 4
provide the source and re-emission histories, inferred incident drive, and shock
velocity comparison. The authors estimate about 20% uncertainty in the flux-balance
albedo and about 11% after using shock velocity to constrain the incident drive. The
two estimates share the re-emission signal. Their difference tests the inference
method, and treating them as independent measurements would overstate the precision.

Use one reference value for the material calibration and reserve the evolution of the
albedo for a consistency check. For a separate low-temperature test,
[Dewald et al. (2004)](https://pubmed.ncbi.nlm.nih.gov/15323638/) report absolute wall
albedo measurements at 70–100 eV (abstract). Neither experiment establishes the
cooling response of a gold-lined uranium wall at peak drive. A time-integrated ratio
of re-emitted to incident energy also differs from a time average of the instantaneous
albedo.

## Emission from the gold plasma

[L. Jing et al. (2020), Plasma Sci. Technol. 22, 105202](https://doi.org/10.1088/2058-6272/ab9a25)
extend IRAD3D with a radiating volume for the expanding gold plasma. Section 2.3 and
[Fig. 5 in the paper](https://pst.hfcas.ac.cn/cn/article/pdf/preview/10.1088/2058-6272/ab9a25.pdf)
provide a direct precedent for including plasma emission in a view-factor model.
The calculation assumes radial expansion, a static wall, and optically thin emission
without internal x-ray absorption or re-emission. This later work supplements the
earlier IRAD3D abstracts discussed in [the dynamics review](hohlraum_dynamics.md).

The important test is the contrast between views. In a gas-filled hollow hohlraum,
the authors report agreement within the quoted ±3% temperature accuracy for three
views when they include the volume source. The 16° and 20° views respond much more
strongly than the 42° view. Figures 6–7 show sensitivity to assumed plasma profiles
and expansion speed. Matching those curves would test angular emission in that
experiment. It would provide limited evidence about inner-beam absorption in a
capsule-bearing hohlraum.

In [BubbleAbsorption](../../src/bubble.jl), absorbed laser power contributes to wall
footprints and the ridge emits from a wall band. For a comparison at fixed emitted
power, assign the same energy to either the surface or volume representation.
Adding a volume source to an unchanged surface source would count the energy twice.
Changing the emission location can change a diagnostic reading without changing
total power. A delayed release of stored energy is a separate physical hypothesis.

[K. Ren et al. (2019), Scientific Reports](https://www.nature.com/articles/s41598-019-41424-6)
give a second spatial test. Figure 4 compares local views of a laser spot and a
re-emitting wall with three views of the entire source. Figure 5 reports the
temperature differences. Reproducing the local contrast and its evolution tests how
the model partitions prompt and reprocessed light. A change in overall normalization
can improve the absolute brightness while leaving this contrast inaccurate.

## Drive at the capsule

[Z. Li et al. (2022), Phys. Rev. Lett. 128, 075001](https://doi.org/10.1103/PhysRevLett.128.075001)
combined local re-emission with shock velocity in a layered sample at the cavity
center (abstract). This technique reduces sensitivity to the changing entrance
aperture. It constrains the central drive through a material response and does not
directly measure the energy absorbed by an imploding capsule.

[Y. Liu et al. (2026), Nuclear Fusion](https://doi.org/10.1088/1741-4326/ae7f31)
provide a particularly useful test of symmetry on Shenguang-100 kJ. Figure 6 shows
polar and equatorial re-emission measurements on a gold sphere and the background
signal. Figures 8 and 9 give the inferred drive and its quadrupole ratio. The authors
report average relative uncertainties in the ratio of about 22% during the picket and
trough and 16% during the main pulse. The bubble background becomes significant late
in the pulse. Preserve that signal and the correction when extracting the data.

**A derived check on angular sampling.** Liu et al. use two directions and truncate
the Legendre series after the quadrupole in Eqs. 2–3. For an axisymmetric incident
flux with only degrees 0, 2, and 4, write `p = a₂/a₀` and `q = a₄/a₀` in the
[Briareus convention](../../src/analysis.jl). At the pole and equator, the degree-4
polynomial equals 1 and 3/8, respectively. Substitution gives

    p_two_views = 2(F_pole − F_equator)/(F_pole + 2F_equator)
                = (p + 5q/12)/(1 + 7q/12).

For example, a pure 1% degree-4 perturbation contributes about 0.414 percentage
points to the apparent quadrupole. This example illustrates the sampling effect and
does not estimate the experimental bias. Compare the two-view estimate and the
full-sphere projection on the same simulated field. Finite detector acceptance,
background subtraction, and the conversion from re-emission to incident flux introduce
additional differences. Near a zero crossing, report absolute errors in the ratio.

[Q. Li et al. (2026), Matter Radiat. Extremes 11, 067401](https://doi.org/10.1063/5.0309655)
combine geometry, wall albedo, plasma expansion, and shell velocity in an analytic
symmetry model. Figure 5 compares the early drive inferred from shock measurements
with the model. The later shell and stagnation comparisons concern different
observables. Treating shell shape as another measurement of instantaneous flux would
conflate the drive history with the capsule response.

## Cross-beam energy transfer

The [two-zone calibration](../../src/benchmarks.jl) constrains net transfer with
prescribed plasma histories. Several papers separate the physical mechanisms that
can produce similar net transfer. The evidence in this section comes from journal
abstracts and a conference record.

| Reference | Evidence or model | Limitation for Briareus |
|---|---|---|
| [Hansen et al. (2022)](https://doi.org/10.1088/1361-6587/ac493b) | Simultaneous transfer and Thomson scattering measurements distinguish ion heating from pump depletion in two geometries. | The plasma state is measured independently in a controlled experiment. Its history cannot be assumed in a hohlraum. |
| [Yin et al. (2023)](https://doi.org/10.1063/5.0134867) | A nonlinear model based on kinetic simulations predicts gain and energy deposition in the plasma from local conditions. | This is a simulation reference. Briareus would still require independent plasma histories. |
| [Debayle et al. (2025)](https://doi.org/10.1063/5.0228994) | Laser Mégajoule measurements infer time-resolved transmission from calibrated gold-foil emission with and without a frequency shift. The authors recover the signal without imposing wave-amplitude saturation. | The strongly damped two-beam regime differs from NIF. The measurements could not distinguish two treatments of speckles. |
| [APS DPP 2025](https://meetings-archive.aps.org/dpp/2025/uo08/1/) and [EPS 2026](https://indico.ukaea.uk/event/449/contributions/2079/) | The NIF campaign varied detuning and fill density. The EPS abstract describes gated images of inner-cone footprints after transfer. | The EPS entry is unscheduled and has no presentation materials. No numerical transfer histories or uncertainties were verified. |

These results support testing transfer and plasma response separately. An empirical
saturation parameter inferred from cone totals can absorb an error in either one.
The EPS experiment is the closest match to the missing NIF observable, but the
abstract provides insufficient information for a calibration.

## Spectral emission and independent checks

[L. Li et al. (2026), Plasma Sci. Technol. 28, 025201](https://doi.org/10.1088/2058-6272/ae3162)
report simultaneous aperture temperature and M-band histories in Fig. 2. The
instrument covers 1.6–4.4 keV. Compare a synthetic signal in the same band and
view, since the standard [spectral history](../../src/spectral.jl) integrates above
1.8 keV. The authors derive the sample temperature by scaling the aperture history
with an IRAD3D calculation. Only the aperture observations provide an independent
experimental comparison for a view-factor model.

[Farmer et al. (2026), Phys. Plasmas 33, 102708](https://doi.org/10.1063/5.0349061)
report agreement in bang time within 150 ps for 12 of 14 simulated shots after
optimizing material multipliers. The abstract also reports unresolved discrepancies
in implosion symmetry. The result illustrates why agreement in timing, broadband
emission, and angular structure warrants separate assessment even in a more detailed
simulation.

## Order of comparison

1. Compare the gold wall models against Zhang's time histories and Dewald's early
   drive measurements. Record the incident history and its uncertainty alongside the
   inferred wall response.
2. Compare wall and volume emission using Jing's three views and Ren's local contrast.
   Account for any parameters inferred from the same shots before assigning a
   validation status.
3. Reserve Liu's polar and equatorial histories for a separate test. Score the two
   traces, their ratio, and the effect of angular sampling. The inferred drive and
   quadrupole share the same measurements.
4. Retain the existing N221204 and Zylstra histories as regression comparisons.
   Their residuals have already informed model selection. A prospective validation
   requires additional shots excluded from both model selection and fitting.

The search did not establish an independent time-resolved inventory of plasma energy
after the laser falls in the benchmark shots. The [late-time review](late_time_drive.md)
describes the missing measurements. Neither the volume-emission comparison nor the
coupled wall model establishes a unique plasma energy reservoir or return time.
