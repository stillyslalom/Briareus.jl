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
| Fast deposition against the ray trace, with shadowing and at grazing incidence far from focus | solution verification | "deposition vs ray trace"; [Laser spot on a foil](@ref); [Designing a hohlraum pointing](@ref) |
| Legendre and ``Y_{lm}`` recovery; facet integration | code verification | "mode analysis", "spherical harmonics and 3D symmetry" |
| NIF D2 selection rule; superposition; influence matrix | code verification | "spherical harmonics and 3D symmetry"; [Designing a hohlraum pointing](@ref) |
| Gradients against finite differences | code verification | "hohlraum + gradients", "CBET" |
| Optimizer against the closed-form least-squares solution | code verification | [Designing a hohlraum pointing](@ref) |
| CBET coupling against an independent Im Γ computation | code verification | "CBET" |
| CBET transfer against published points | calibration | `calibrate_cbet` |
| Two-zone CBET against the N221204 HYDRA transfer (PRE 109 Fig. 9, digitized): cone fraction over the pulse, per-cone outer ratios not fitted | calibration | `test/cbet_zones.jl`; `examples/n221204_cbet_calibration.jl` |
| Hard-sphere direct-drive illumination against Skupsky–Lee separability, Temporal et al. 2014 (one ring; LMJ), Murakami and Nishi 2017 | validation, solution verification | `test/direct_drive.jl` |
| NIF polar-direct-drive pointing (the Optimized Config of Barlow et al. 2024) against an independent plane-wave quadrature; σ₁ compared with the published σ₁, not fitted | solution verification, approximate validation | [Polar direct drive: a published NIF pointing](@ref) |
| Clearance envelopes, wings, worst-case formulas | code verification | "clearance" |
| Differentiable entrance-hole keep-out against the clearance check | code verification | "clearance"; [Designing a hohlraum pointing](@ref) |
| Laser deposition against VisRad 21 on NIF hohlraum workspaces | calibration (beam profile), validation (deposition) | [Comparison with VisRad](@ref) |
| N221204 drive history against PRE 109 Fig. 10 and Dante (blind) | approximate validation | `examples/n221204.jl`; [The N221204 benchmark](@ref) |

A quoted name in the Location column is a testset in `test/basics.jl` unless a file is
given.

## Comparison with VisRad

VisRad 21 computed the laser deposition on workspaces built from Briareus geometry, with
192 NIF beams and the built-in VisRad phase plates. The workspaces contain an
N210808-like hohlraum, its capsule, separate wall patches, a foil tilted 20°, and LEH
shields. The hohlraum has a gold wall with radius 3.2 mm and length 11.24 mm, open LEHs,
and 2388 wall triangles of about 0.6 mm. The workspaces carry two pointings of these
beams. Briareus loaded each workspace, built the same target and beams, and compared its
per-element deposition with the direct laser source that VisRad wrote into the file.

The beam profile away from focus is the one component taken from VisRad.
[`VisRadProfile`](@ref) implements the VisRad law, and its semi-axes, exponent, square
blend, and square half-width follow the parameters that VisRad exports at each
beam–target hit. Two constants, the square exponent and the cut-off, were fitted to the
VisRad deposition on 48 plates normal to single beams, and the fit matches each plate
within 0.22% rms per element. On surfaces that were not part of the fit, the law matches
the VisRad per-element deposition, over elements above 1% of the VisRad peak, as
follows:

- on 32 plates tilted up to 53° and normal plates up to 15 mm past focus, to 0.12–0.27%
  rms;
- on hohlraum walls, to 0.62% rms (N210808-like, first pointing), 0.69% (second
  pointing), and 0.45% on a 38 000-element wall;
- on the separate wall patches, to 0.20%, and on a foil, to 0.55%;
- in total wall power, which is 0.07% below the VisRad value.

Two VisRad behaviors remain unexplained: the per-beam renormalization and the shadowing,
which VisRad does not cast along the beam axis. [`write_visrad_kit`](@ref) and
[`compare_visrad_kit`](@ref) set up the same kind of comparison for any case.

## The N221204 benchmark

`examples/n221204.jl` runs the time-dependent drive for NIF shot N221204 (Kritcher et
al., Phys. Rev. E 109, 025204 (2024)) on a mock-up of the HYBRID-E pointing. The
two-zone CBET model is calibrated to Fig. 9 of that paper, and the wall motion, LEH
closure, and inner-beam bubble models are calibrated to other published data. Neither
Fig. 10 of the paper, which shows the capsule-flux P2/P0 against time, nor the measured
Dante history is a fit target.

With the default settings of a coarse mesh and measured backscatter, the P2 swing
reaches −0.181 at 5.25 ns and turns positive at 6.19 ns. Fig. 10 shows −0.170 at 5.6 ns
and a sign change at 6.67 ns. The synthetic Dante 1 at 8 ns gives 290.9 eV over the
initial LEH area and 314.2 eV over the open LEH area, against the measured 310.1 eV.
After the laser turns off, the synthetic Dante is 37–54 eV low at 9 ns on three shots,
because the quasi-static radiosity has no plasma energy store.
