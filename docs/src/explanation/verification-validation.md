# Verification and validation

The tutorials and the test suite contain checks of different kinds, and the kind of a
check determines what its result means. The "What this checks" section at the end of
each tutorial names the kinds of check that the tutorial performs.

- **Code verification** checks whether the implementation solves the intended discrete
  equations. Examples include exact view factors for catalog geometries, power
  conservation in the ray trace, symmetry selection rules that must hold within
  round-off, and derivatives checked against finite differences.
- **Solution verification** measures the discretization error of a given calculation.
  Examples include the closure error of a view-factor matrix and its convergence with
  mesh refinement, and the agreement between the fast deposition operator and the ray
  trace.
- **Validation** tests whether the model reproduces an independent physical or analytic
  reference for the intended use. Examples include the integrating-sphere multiplier,
  the exact convolution of a laser spot with its f-cone, the laser deposition comparison
  with VisRad calculations, and the N221204 benchmark against published shot data.
- **Calibration** fits model parameters to reference data. The cross-beam energy
  transfer model is calibrated, not validated, because its multiplier, flow, and
  saturation clamp are fitted to measured transfer.

## Where each check lives

| Check | Activity | Location |
|:--|:--|:--|
| BVH ray casting against brute force | code verification | `test/bvh.jl`, "BVH ray casting against brute force" |
| Coaxial-disk view factor, occlusion, point-to-polygon kernel | code verification | "view factors" |
| Integrating sphere, energy balance, closure enforcement | validation, code verification | "radiosity"; [Integrating sphere](@ref) |
| LEH escape and capsule fractions against a Monte Carlo photon walk over LEH size (N210808 hohlraum); peak-power saving from 3.64 to 3.1 mm against N210307/N210808 | code verification, approximate validation | `test/leh_power_balance.jl`; [Entrance-hole size and the power balance](@ref) |
| Beam power at any defocus; defocus second moments; oblique-incidence correction | code verification | "beam profile"; [Laser spot on a foil](@ref) |
| Defocused footprint against the exact f-cone convolution | validation | [Laser spot on a foil](@ref) |
| Defocused footprint of a square aperture against the closed-form convolution of a Gaussian spot with a square | validation | `test/aperture.jl` |
| Defocused footprint of a NIF quad against the same closed form summed over its four beams | validation | `test/aperture.jl` |
| Beam profile of a NIF quad on a CBET crossing plane against the same closed form | validation | `test/aperture.jl` |
| Fast deposition against the ray trace, with shadowing and at grazing incidence far from focus | solution verification | "deposition vs ray trace"; [Laser spot on a foil](@ref); [Designing a hohlraum pointing](@ref) |
| Legendre and ``Y_{lm}`` recovery; facet integration | code verification | "mode analysis", "spherical harmonics and 3D symmetry" |
| NIF D2 selection rule; superposition; influence matrix | code verification | "spherical harmonics and 3D symmetry"; [Designing a hohlraum pointing](@ref) |
| Gradients against finite differences | code verification | "hohlraum + gradients", "CBET" |
| Optimizer against the closed-form least-squares solution | code verification | [Designing a hohlraum pointing](@ref) |
| CBET coupling against an independent Im Γ computation | code verification | "CBET" |
| CBET ion-acoustic resonance against the cold-ion dispersion relation | code verification | `test/cbet_zones.jl`, "CBET against closed forms" |
| CBET gain constant against the SI expression | code verification | `test/cbet_zones.jl`, "CBET against closed forms" |
| Two-beam CBET exchange against the logistic and hard-clamp closed forms | code verification | `test/cbet_zones.jl`, "CBET against closed forms" |
| Volumetric CBET against the closed-form exchange of two crossed flat beams with pump depletion | solution verification | `test/cbet_zones.jl`, "CBET against closed forms" |
| CBET gain rates against the 24-quad uniform-plasma case of Michel et al., Phys. Plasmas 20, 056308 (2013) | validation | `test/cbet_zones.jl`, "CBET against published cases" |
| CBET clamp on a quad against the same quad split into coincident beams | code verification | `test/cbet_zones.jl`, "CBET saturation, clamp schedule and Δλ null" |
| Super-Gaussian electron susceptibility against quadrature over the distribution | code verification | `test/cbet_zones.jl`, "CBET with a super-Gaussian electron distribution" |
| Ion-acoustic resonance with a super-Gaussian electron distribution against the measured gain peak of Hansen et al., Plasma Phys. Control. Fusion 64, 034003 (2022) | validation | `test/cbet_zones.jl`, "CBET with a super-Gaussian electron distribution" |
| CBET transfer against published points | calibration | `calibrate_cbet` |
| Two-zone CBET against the N221204 HYDRA transfer (PRE 109 Fig. 9, digitized): cone fraction over the pulse, per-cone outer ratios not fitted | calibration | `test/cbet_zones.jl`; `examples/n221204_cbet_calibration.jl` |
| Gold-bubble `iris_fraction` clipping against closed-form super-Gaussian, core-halo, and off-axis Marcum ``Q_1`` integrals | code verification | `test/bubble.jl` |
| 3D parabolic-dome `plume_bubble` transmission against the analytic ray-chord optical-depth integral | code verification | `test/bubble.jl` |
| Gold-bubble tip trajectory and inner-beam absorption against Izumi et al., Phys. Plasmas 28, 022706 (2021), Figs. 8a and 10a | calibration | `test/bubble.jl` |
| Refracted ray trace of the ablator plasma against the chord integral and an independent radial quadrature; its hydrodynamics against the strong-shock relations and energy conservation | code verification | `test/ablator.jl` |
| Hot-spot P2 of seven gas-filled capsules of Izumi et al., Phys. Plasmas 28, 022706 (2021), with the bubble and ablator plasma (not fitted) | approximate validation | `examples/lpi_ensemble_check.jl` |
| Response of the hot-spot P2 to the cone fraction against the BigFoot scan of Baker et al., Phys. Rev. Lett. 121, 135001 (2018) (not fitted); the computed response is 1.1 to 2.1 times the measured response | approximate validation | `examples/lpi_ensemble_check.jl` |
| Changes of the hot-spot P2 among five gas-filled capsules in a 6.2 mm hohlraum, Berzak Hopkins, LLNL-CONF-753728 (2018), with the bubble and ablator plasma (not fitted); the rms error is 3.7 µm | approximate validation | `examples/lpi_ensemble_check.jl` |
| `uniform_drive_history` against the self-similar wall loss at constant power, the constant-albedo power balance, and a mesh `drive_history`; the wall albedo during the main pulse against the dynamic view-factor model of Young et al., Phys. Plasmas 27, 082702 (2020) | code verification, approximate validation | `test/energetics.jl` |
| Azimuthal gold-bubble spike-and-trough modulation and 50°–23.5° quad alignment against 4-fold beam phasing of Izumi et al., Phys. Plasmas 30, 032706 (2023) | validation | `test/bubble.jl` |
| Hard-sphere direct-drive illumination against Skupsky–Lee separability, Temporal et al. 2014 (one ring; LMJ), Murakami and Nishi 2017 | validation, solution verification | `test/direct_drive.jl` |
| NIF polar-direct-drive pointing (the Optimized Config of Barlow et al. 2024) against an independent plane-wave quadrature; σ₁ compared with the published σ₁, not fitted | solution verification, approximate validation | [Polar direct drive: a published NIF pointing](@ref) |
| Clearance envelopes, wings, worst-case formulas | code verification | "clearance" |
| Differentiable entrance-hole keep-out against the clearance check | code verification | "clearance"; [Designing a hohlraum pointing](@ref) |
| Laser deposition against VisRad 21 on NIF hohlraum workspaces | calibration (beam profile), validation (deposition) | [Comparison with VisRad](@ref) |
| N221204 drive history against PRE 109 Fig. 10 and Dante (not fitted) | approximate validation | `examples/n221204.jl`; [The N221204 benchmark](@ref) |

A quoted name in the Location column is a testset in `test/basics.jl` unless a file is
given.

## Comparison with VisRad

VisRad 21 computed the laser deposition of 192 NIF beams on hohlraum workspaces built
from Briareus geometry. Briareus loaded each workspace, built the same target and beams,
and compared its per-element deposition with the laser source saved in the file. The
beam profile away from focus is the one component taken from VisRad.
[`VisRadProfile`](@ref) implements the analytic profile of the VisRad manual, and two
of its constants were fitted to the deposition on 48 plates normal to single beams.

On surfaces that were not part of the fit, which include tilted plates, plates up to
15 mm past focus, and hohlraum walls, the per-element deposition agrees within 0.1–0.7%
rms, and the total wall power agrees within 0.1%. The comparison covers laser deposition
only. [`VisRadProfile`](@ref) does not model the per-beam renormalization or the
shadowing of VisRad. [`write_visrad_kit`](@ref) and [`compare_visrad_kit`](@ref) set up
the same kind of comparison for any case.

## The N221204 benchmark

`examples/n221204.jl` runs the time-dependent drive for NIF shot N221204 (Kritcher et
al., Phys. Rev. E 109, 025204 (2024)) on a mock-up of the HYBRID-E pointing. The
two-zone CBET model is calibrated to Fig. 9 of that paper, and the wall motion, LEH
closure, and inner-beam bubble models are calibrated to other published data. Neither
Fig. 10 of the paper, which shows the capsule-flux P2/P0 against time, nor the measured
Dante history is a fit target.

With the default settings of a coarse mesh and measured backscatter, the P2 swing
reaches −0.156 at 5.25 ns and turns positive at 6.13 ns. Fig. 10 shows −0.170 at 5.6 ns
and a sign change at 6.67 ns. The synthetic Dante 1 at 8 ns gives 292.5 eV over the
initial LEH area and 315.9 eV over the open LEH area, against the measured 310.1 eV.
After the laser turns off, the synthetic Dante is 35–54 eV low at 9 ns on three shots,
because the quasi-static radiosity has no plasma energy store.
