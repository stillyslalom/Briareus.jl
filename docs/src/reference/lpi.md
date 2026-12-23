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

[`picket_irradiance`](@ref) computes the outer-cone irradiance in a phase, and
[`picket_ceiling`](@ref) bounds it in a constrained optimization. The irradiance summary
is the peak, energy-weighted mean, spatially averaged value used by the published bubble
scalings, or mean near the inner-beam centerlines.
[`picket_hot_elements`](@ref) lists the hottest elements, and
[`callahan_p2_metric`](@ref) evaluates the Callahan–Weber semi-analytic late-time
``P_2`` symmetry control metric.

```@autodocs
Modules = [Briareus]
Pages = ["src/lpi.jl", "src/bubble.jl", "src/picket_fluence.jl", "src/cbet.jl", "src/cbet_volume.jl"]
Private = false
```
