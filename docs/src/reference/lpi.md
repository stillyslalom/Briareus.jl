# Laser–plasma models

The laser–plasma models correct the beams between the laser setup and the deposition.
Each model maps the setup beams, which the laser delivers to the chamber, to effective
beams whose powers reach the target and are absorbed there. The models are
differentiable in power and Δλ, so optimization gradients pass through them.
[`lpi_deposit`](@ref) deposits the beams under one model or under several models applied
in order. The package provides the following models:

- [`Backscatter`](@ref), a time-dependent backscattered power fraction per beam group,
  such as a cone.
- [`CalibratedTransfer`](@ref), an empirical cross-beam transfer as a function of Δλ.
- [`CBET`](@ref), a reduced kinetic cross-beam energy transfer model at the LEHs, with a
  multi-species ion-acoustic response, a flow Doppler shift, polarization smoothing, and
  a δn/n saturation clamp on the ion wave of each pair of quads. The electrons are
  Maxwellian by default, and [`langdon_order`](@ref) computes the super-Gaussian order of
  a laser-heated plasma for the model's `electron_order`.
- [`TwoZoneCBET`](@ref), a CBET model that separates the flowing plasma outside the LEH
  from the stagnant plasma inside it, with calibrations to published HYDRA transfer for
  HYBRID-E shots.
- [`BubbleAbsorption`](@ref), inner-beam absorption in the gold wall bubble on cylindrical
  or profiled walls, with thin-plane, azimuthal, and 3D parabolic-dome
  ([`plume_bubble`](@ref)) modes.
- [`AblatorAbsorption`](@ref), absorption and refraction of the inner beams in the plasma
  ablated from the capsule, computed by [`ablator_plasma`](@ref).

The CBET model assumes a uniform LEH plasma, and by default full pairwise beam overlap,
so that re-pointing at fixed powers barely changes the transfer.
[`GaussianOverlap`](@ref) ([`with_overlap`](@ref)) weights each pair's coupling by the
overlap of the two beams on the crossing plane in closed form, so the transfer follows
the pointing at the cost of the reduced model and with its gradients.
[`cbet_overlap`](@ref) reports the factors. [`RayBypass`](@ref) ([`ray_bypass`](@ref))
resolves the exchange cell by cell on the beam profiles instead, at about a second per
call. It matches the transfer between the cones to the reduced model at a reference
pointing, `RayBypass(reference = beams)`, which is the pointing of the calibration.

On a mock-up of the NIF N221204 peak with one bundle missing and the remaining quads moved
by up to 0.56 mm toward or away from the gap, the quad powers of `RayBypass` differ from
`VolumeCBET` by 1–2% rms and at most 5%.
[`beam_resolved_lpi`](@ref) builds this exchange together with a gold bubble that depends on
the local picket fluence. It is the recommended model when the beams of a cone differ in
pointing or power.

[`VolumeCBET`](@ref) ([`volume_cbet`](@ref)) marches the exchange through the volume of
each LEH region in layers, with each beam carrying its amplification along the beam
direction. It is the reference for the reduced models, and it is differentiable in the
beams and in the plasma parameters. [`fix_factors`](@ref) solves its normalization once for
each time, so that an optimization over the aims can call it repeatedly. On two crossed
flat beams it agrees with the exact solution of McKinstrie et al., Phys. Plasmas 3, 2686
(1996), to 0.5% at 0.05 mm cells, and to 0.05% at 0.0125 mm cells.

The unsaturated coupling of the CBET model overpredicts transfer, so calibrate it against shot data or
reference transfer points before relying on quantitative transfer magnitudes.
[`calibrate_cbet`](@ref) fits the multiplier, flow, and clamp of the CBET model to such
transfer data.

[`BubbleAbsorption`](@ref) clips inner beams on cylindrical walls or shaped axisymmetric
walls ([`HohlraumProfile`](@ref)), using one shared footprint plane or a 3D parabolic dome
per outer cone integrated along ray chords ([`plume_bubble`](@ref), with optional eikonal
dome refraction `ne_tip` and surviving-spot aim shift `spot_shift`). The tip speed scales
with a dimensionless outer picket fluence ratio, which [`picket_ratio`](@ref) computes from
the wall fluence map of [`picket_fluence`](@ref). [`PicketLinkedBubble`](@ref) recomputes
that ratio on every evaluation, so the bubble tracks a re-pointed design. With a finite
`azimuthal_width`, the linked bubble tracks the local fluence at each azimuth, which
includes the gap of a missing quad and the overlap of moved spots.

The bubble and CBET parameters are uncertain, and several of them rest on one or two
published shots. [`ModelEnsemble`](@ref) builds a set of models over given parameter ranges
and alternative models, and [`ensemble_spread`](@ref) evaluates any scalar or vector result
on every member. The result contains the change caused by each parameter separately and the
spread over random members. [`bubble_parameter_ranges`](@ref) provides sourced ranges for
the bubble. The parameters of a calibrated CBET model are strongly correlated, so use
complete calibrated models as alternatives instead of varying each parameter independently.

The largest uncertainties depend on the result under study. For the capsule-flux ``P_2`` on
a cylinder with the HYBRID-E dimensions, the opacity dominates, with a change of about 3% of
``P_0`` at 5.6 ns over its range. For the change of ``P_2`` when each outer quad is split,
the form of the CBET overlap and the speed and collision exponents dominate instead.
Therefore, evaluate the ensemble on the quantity that a design constrains, such as the
departure from a reference design under the same model.

The radiating hohlraum wall is also uncertain. [`wall_parameter_ranges`](@ref) provides ranges
for its inward displacement and for the angular distribution of its emission. For a 0.1 mm shift
of the outer cones on two NIF gas-filled capsule platforms without cross-beam transfer, the wall
causes a standard deviation of 1.4–1.8 µm in the hot-spot ``P_2`` change. On a cylinder with the
HYBRID-E dimensions and cross-beam transfer, the wall contributes less than 0.1% of ``P_0``,
because the transfer to the inner beams causes much of the response.

A change of the pointing also changes the inner-beam loss, and the models can compute this change
incorrectly. The `change` keyword of [`InnerLossError`](@ref) represents such an error in
proportion to the computed change. An error common to both pointings nearly cancels in their
difference and does not represent it. The table shows the impulse-weighted capsule flux for five
changes on the HYBRID-E cylinder with the N221204 cone powers, the bubble model, and a range of
±4 for `change`. All values are in % of ``P_0``. The ± values are standard deviations over
16 random members, which also vary the bubble, transfer, common loss error, and wall.

| Change of the pointing | ``P_2`` | Drive | Mode 1 | Mode 1 deviation |
|---|---|---|---|---|
| Outer cones 0.1 mm toward the waist | −1.0 ± 1.0 | 0.8 ± 0.4 | 0 | 0 |
| Outer cones 0.5 mm toward the waist | −5.1 ± 3.7 | 3.5 ± 1.4 | 0 | 0 |
| One upper 50° quad missing | −0.2 ± 0.2 | −2.0 ± 0.1 | 0.62 | 0.22 |
| The same, other seven quads at 8/7 power | 0.0 ± 0.2 | 0.0 ± 0.1 | 0.20 | 0.22 |
| The same, and the seven quads respaced | 0.2 ± 0.3 | −0.1 ± 0.1 | 0.12 | 0.20 |

The mode-1 columns show the root sum of squares of the three coefficients relative to the mean
coefficient. The loss change causes most of the deviation in every row. The common loss
error causes at most 0.2% of ``P_0`` in the ``P_2`` change, although it causes 2.7% in the
``P_2`` of the reference. The deviation for the 0.5 mm shift exceeds the reference deviation of
2.8%, so the models predict a large shift no better than an absolute shape. The mode 1 that
remains after the two corrections of the missing quad is smaller than its deviation.

The range of `change` is an extrapolation from shots that vary the target, pulse, and quad
splitting. A measured response to a large shift would replace it. For a pair of NIF shots that
differ only in the outer pointing (Izumi et al., Phys. Plasmas 28, 022706 (2021)), the x-ray
emission of the inner spots agrees with the computed loss change within about 1 in units of
`change`. The outer cones of that pair move only 0.2 mm, in opposite directions. The table excludes an error of
the absolute aims, which can change the ``P_2`` response by a factor of 3 or more.

The parameter ranges exclude errors in the form of the models, which are larger. For example,
the parameter spread with the ablator plasma contains only three of the six hot-spot shapes in
the table below.
[`InnerLossError`](@ref) adds such an error to the computed inner-beam loss, and the residuals
of the six shots determine the range of its `shift`. The error increases or decreases the loss of
all inner beams together, so include it in every ensemble that predicts a ``P_2``. To predict the
change to another target or pulse from a design with a measured shape, evaluate the measured
design without the error. For a change of the pointing, apply the same `shift` to both pointings
and vary `change`.

NIF shot N221204 tests this range, because it has a larger hohlraum and no part in the
calibration. The simulated capsule-flux ``P_2`` history of Kritcher et al., Phys. Rev. E 109,
025204 (2024), is within the spread over 40 members at all six times from 5.0 to 7.5 ns. The
parameter spread contains it at four of these times. Neither spread contains the history
before 5 ns or after 7.5 ns, when the inner beams lose little power or almost all of it. The
time average of the simulated history is −3.8% of ``P_0``. The nominal model has −2.4%, and
the limits of the loss error change this value to −8.5% and 5.0%.

The plasma ablated from the capsule also absorbs and refracts the inner beams, and the
effect increases with the capsule radius. [`ablator_plasma`](@ref) computes this plasma for a
given drive and set of beams, and [`AblatorAbsorption`](@ref) applies it after the bubble
model. Its parameters are not fitted to any implosion shape.

Two published results test the model. The first is the hot-spot ``P_2`` of the seven NIF
gas-filled capsules of Izumi et al., Phys. Plasmas 28, 022706 (2021), relative to the first
shot. The conversion from flux to hot-spot ``P_2`` averages the flux ``P_2`` over the main
pulse with the weight ``P_0 (t_{bang} - t)``, which approximates the contribution of each time
to the distance traveled by the shell. The table compares the measurements with both models.

| Shot | Change from the first shot | Measured ``P_2`` (µm) | Bubble (µm) | Bubble and ablator (µm) |
|---|---|---|---|---|
| N171212 | 1.5 times the picket power | −16.0 ± 1.4 | −1.6 | −4.4 |
| N180102 | 1.18 times the capsule radius | −16.9 ± 0.5 | 4.5 | −11.9 |
| N180103 | half the gas fill | 17.8 ± 1.6 | 13.5 | 16.1 |
| N180117 | split quads and cones | 23.0 ± 1.2 | 19.3 | 20.4 |
| N180705 | larger capsule, half the fill | −11.3 ± 1.0 | 10.2 | −3.3 |
| N180917 | larger capsule, half the fill, split quads and cones | 17.0 ± 3.6 | 22.7 | 11.6 |

The ablator plasma accounts for most of the capsule-radius effect and reduces the rms error
from 14 to 7 µm. The remaining errors exceed the spread over the parameter ranges for N171212,
N180102, and N180705. One outer quad fired early on
N180705 and one was missing on N180917, and the calculation includes neither fault. The
improvement depends on the time average. With equal weights from 5.0 ns, which exclude the
start of peak power, both rms errors are 14 µm.

The second result is the ``P_2`` of N221204, a larger hohlraum with a measured round hot
spot. The Izumi shots determine the average flux ``P_2`` for a round core, and the average for
N221204 should agree with it. With the bubble model, the two values are −4.8% and −2.4% of
``P_0``. With the ablator plasma, they are −2.6% and 3.5%. The rms difference from the
simulated history also increases, from 4.4% to 8.6% of ``P_0`` over 4.5 to 8.5 ns.

The two models together therefore absorb too much inner power in the larger hohlraum. The
error occurs mainly between 5.5 and 7 ns, and it remains with the simulated cone powers and
bubble trajectory as inputs. The loss error calibrated with the ablator plasma does not cover
the difference, because it changes the average of N221204 only to 0.4–6.8%. No default includes the ablator plasma. Use it to compare capsule
sizes in one hohlraum, and do not use it for an absolute ``P_2`` or to compare hohlraums of
different sizes.

[`picket_irradiance`](@ref) computes the outer-cone irradiance in a phase, and
[`picket_ceiling`](@ref) bounds it in a constrained optimization. The irradiance summary
is the peak, energy-weighted mean, spatially averaged value used by the published bubble
scalings, or mean near the inner-beam centerlines.
[`picket_hot_elements`](@ref) lists the hottest elements, and
[`callahan_p2_metric`](@ref) evaluates the Callahan–Weber semi-analytic late-time
``P_2`` symmetry control metric.

```@autodocs
Modules = [Briareus]
Pages = ["src/lpi.jl", "src/bubble.jl", "src/picket_fluence.jl", "src/ablator.jl", "src/model_ensemble.jl", "src/cbet.jl", "src/cbet_volume.jl"]
Private = false
```
