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
  or profiled walls, with thin-plane, per-cone, azimuthal, and 3D parabolic-dome
  ([`plume_bubble`](@ref)) modes.

The CBET model assumes a uniform LEH plasma, and by default full pairwise beam overlap,
so that re-pointing at fixed powers barely changes the transfer.
[`GaussianOverlap`](@ref) ([`with_overlap`](@ref)) weights each pair's coupling by the
overlap of the two beams on the crossing plane in closed form, so the transfer follows
the pointing at the cost of the reduced model and with its gradients;
[`cbet_overlap`](@ref) reports the factors. [`RayBypass`](@ref) ([`ray_bypass`](@ref))
resolves the exchange cell by cell on the beam profiles instead, at about a second per
call, and keeps the transfer between the cones at the reduced model's.
[`VolumeCBET`](@ref) ([`volume_cbet`](@ref)) marches the exchange through the volume of
each LEH region in layers, with each beam carrying its amplification along the beam
direction: a reference for the reduced models, evaluated on values only, without
derivatives. The
unsaturated coupling of the CBET model overpredicts transfer, so calibrate it against shot data or
reference transfer points before relying on quantitative transfer magnitudes.
[`calibrate_cbet`](@ref) fits the multiplier, flow, and clamp of the CBET model to such
transfer data.

[`BubbleAbsorption`](@ref) clips inner beams on cylindrical walls or shaped axisymmetric
walls ([`HohlraumProfile`](@ref)), using one shared footprint plane, separate per-cone
planes (`per_cone = true`), or a 3D parabolic dome integrated along ray chords
([`plume_bubble`](@ref), with optional eikonal dome refraction `ne_tip` and surviving-spot
aim shift `spot_shift`). The tip speed scales with a dimensionless outer picket fluence
ratio, which [`picket_ratio`](@ref) computes from the wall fluence map of
[`picket_fluence`](@ref). [`PicketLinkedBubble`](@ref) recomputes that ratio (and
per-cone fluence ratios when `per_cone = true`) on every evaluation so the bubble tracks
a re-pointed design. [`bubble_prediction`](@ref) summarizes how re-pointing shifts the
picket fluence, bubble trajectory, and capsule ``P_2`` swing.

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
