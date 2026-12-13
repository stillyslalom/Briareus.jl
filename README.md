# Briareus.jl

[![CI](https://github.com/stillyslalom/Briareus.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/stillyslalom/Briareus.jl/actions/workflows/CI.yml)
[![Docs](https://img.shields.io/badge/docs-dev-blue.svg)](https://stillyslalom.github.io/Briareus.jl/dev/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

Briareus.jl is a Julia package for 3D view-factor radiation transport and laser-pointing
design in high-energy-density experiments, including indirect-drive hohlraums,
backlighter foils, and other laser-irradiated targets. It handles the core VisRad
workflow (MacFarlane, JQSRT 81, 287 (2003)): laser deposition, 3D view-factor radiosity,
capsule drive symmetry, synthetic x-ray imaging, and reading and writing VisRad files.

Because laser deposition is differentiable, Briareus optimizes pointing, defocus, power
balance, and wavelength detuning with exact gradients. It also runs worst-case beam
clearance and NIF target-configuration checks, and models time-dependent drive with
laser–plasma corrections, wall motion, closing laser entrance holes (LEHs), and synthetic
Dante signals.

![The Briareus window](docs/src/assets/gui/overview.png)

## Install

```julia
pkg> add Briareus
```

Briareus requires Julia 1.10 or later.

A standalone desktop application, **BriareusGUI**, combines target setup, beam pointing,
drive, optimization, and shot review in one interface without requiring a Julia
installation. Download the latest release build:

- Windows x64: [briareus-windows-x64-setup.exe](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-windows-x64-setup.exe)
- macOS (Apple silicon): [briareus-macos-arm64.dmg](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-macos-arm64.dmg)
- Linux x64 (archive): [briareus-linux-x64.tar.gz](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-linux-x64.tar.gz)

See [Desktop application](https://stillyslalom.github.io/Briareus.jl/dev/gui/) and
[BriareusGUI/README.md](BriareusGUI/README.md) for installation instructions, the CLI
app, and launching from Julia.

## First calculation

This example drives a NIF hohlraum with all 48 quads at 8 TW each, starting from an
illustrative (non-shot) cone pointing with aim height `z` and radial offset `r` in mm.
The optimization groups the cones into an inner ring (23.5° and 30°) and an outer ring
(44.5° and 50°), with a shared axial shift and beam power per ring. The objective nulls
capsule-flux P2 and P4 at fixed mean flux while keeping beams clear of the LEH rims and
capsule.

```julia
using Briareus

target = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9)
cones = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
quads = apply(cones, parameters(cones; inner23 = (z = 3.09, r = -1.09),
                                inner30 = (z = 3.63, r = -0.60),
                                outer44 = (z = 5.20,), outer50 = (z = 5.01,)))

ring(b) = b.group in (:inner23, :inner30) ? :inner : :outer
pointing = GroupPointing(quads; by = ring, fields = (:z, :power), relative = true)
scenario = Scenario(target, pointing; observe = :capsule)

x0 = initial_parameters(pointing)    # no aim shift, 8 TW per quad
report(evaluate(scenario, x0))       # 384 TW, Tr = 262.7 eV, P2/P0 = -15.737%

drive = mean_flux(evaluate(scenario, x0))    # mean capsule flux, held fixed
keepout = (ApertureKeepOut(target), SphereKeepOut(target))
objective = symmetry_objective(modes = (2 => 1.0, 4 => 1.0); drive, keepout)
lower, upper = bounds(pointing, x0; power = 0.6)     # ±1 mm aim, ±60% power
result = optimize_pointing(scenario, objective; x0, lower, upper)  # 20 iterations
report(evaluate(scenario, result.x)) # 422.1 TW, P2/P0 = -0.000%, P4/P0 = +0.000%
parameter_names(pointing) .=> result.x  # inner.z -0.135 mm, inner.power 3.97 TW,
                                        # outer.z +0.298 mm, outer.power 11.21 TW
```

Equal power per quad puts one-third of total power on the inner cones, near the HYBRID-E
peak cone fraction. At that fraction, a static solve without cross-beam energy transfer
(CBET) or hohlraum dynamics is asymmetric, producing the starting P2/P0 of −15.7%. For
comparison, the N221204 benchmark has a static P2/P0 of −26% at 5.5 ns;
wavelength-detuned CBET, wall motion, the gold bubble, and LEH closure restore symmetry
in `drive_history`.

In this static case, the optimum lowers the inner-cone fraction to 0.15 and stops where
the 30° beams meet the LEH keep-out, leaving P6/P0 at +0.08% (`examples/nif_hohlraum.jl`
runs the same problem and verifies it against a ray trace). On a desktop, package load
and scenario construction each take a few seconds, and after compilation an optimization
runs in roughly a second.

The [documentation](https://stillyslalom.github.io/Briareus.jl/dev/) provides tutorials
on indirect drive, OMEGA and NIF direct drive, backlighters, and diagnostics, each
verified against an exact or independent reference, along with a short glossary of
view-factor and ICF terms (P2/P0, LEH, cone fraction, and CBET).

### Units and conventions

- Lengths are in mm, times are in ns, powers are in TW (1 TW·ns = 1 kJ), and temperatures
  are in eV.
- Fluxes and intensities are in TW/mm² (`to_Wcm2` converts to W/cm² by multiplying by 10¹⁴).
- Angles are in degrees, with θ measured from +z and φ counterclockwise from +x.
- Beam direction is fixed by the port. Pointing translates the beam axis, and positive
  defocus shifts best focus along the propagation direction.

## Capabilities

- **Targets**: Hohlraums, foils, and windows on exact curved surfaces, plus CAD import
  from STL files or VisRad bundles with normal orientation, cavity extraction, remeshing,
  and analytic cylinder, cone, and sphere fitting.
- **Beams**: NIF port tables (per beam or per quad, with measured phase-plate spots),
  OMEGA port tables, f-number cones, pointing, defocus, and VisRad beam profiles.
- **Deposition**: Power-conserving differentiable quadrature operator, checked against an
  energy-conserving ray trace.
- **Radiation**: Occluded view factors and gray or multigroup radiosity with Marshak wall
  loss and re-emission, using Float32 or hierarchical matrices above 10⁴ elements.
- **Analysis**: Legendre and real spherical-harmonic moments integrated over exact facet
  solid angles, energy balance, and synthetic x-ray and laser images.
- **Optimization**: Bounded L-BFGS-B with ForwardDiff gradients for aim, defocus, power,
  spot scale, and Δλ per cone, quad, or beam, plus robust optimization over beam
  uncertainties and retuning to a reference shot.
- **Laser–plasma corrections**: Backscatter, inner-beam absorption in the gold bubble,
  and a reduced kinetic CBET model calibrated to published HYDRA transfer results.
- **Time dependence**: Pulses, wall motion, LEH closure, wall re-emission, capsule
  absorption, synthetic Dante signals, and capsule-drive export for hydrodynamics codes.
- **Shot review**: Worst-case beam clearance, NIF TaLIS checks, unconverted 1ω and 2ω
  light, LEH keep-out objectives, and backlighter lines of sight and signals.

## Coming from VisRad

| VisRad | Briareus |
|---|---|
| Workspace (`.vrw`): components, bundled CAD, beams | `read_visrad_workspace`, `write_visrad_workspace`, `visrad_target` |
| NIF SST pointing, Laser Beam Summary, power files | `read_visrad_sst`/`write_visrad_sst`, `…_summary`, `…_powers` |
| Off-focus beam profile | `VisRadProfile`, `visrad_profile(ws)` |
| Per-element laser deposition | `visrad_power_sources`, `visrad_deposition` |
| Cross-code comparison | `write_visrad_kit`, `compare_visrad` |

## Verification and validation

The checks below compare Briareus against exact solutions or independent codes and data;
the [Verification and validation](https://stillyslalom.github.io/Briareus.jl/dev/explanation/verification-validation/)
page links each item to its test, example, or tutorial.

- **Exact references**: Integrating-sphere flux matches the closed form within round-off.
  Defocused spots agree with the exact f-cone convolution to about 1% of beam power.
  Symmetry-forbidden NIF port harmonics vanish within round-off, and gradients agree with
  finite differences.
- **VisRad**: Using the VisRad beam profile, wall deposition differs from VisRad 21 by
  0.45–0.7% rms per element across three NIF hohlraum workspaces, and by 0.1–0.3% rms on
  plates up to 15 mm from focus.
- **Monte Carlo**: LEH escape and capsule fractions agree with a photon random walk in
  the exact N210808 geometry within sampling error (10⁻⁴ of source power).
- **N221204** (Kritcher et al., PRE 109, 025204 (2024)): No parameter is fitted to
  Fig. 10 or the Dante data. The capsule-flux P2/P0 swing reaches −0.181 at 5.25 ns and
  turns positive at 6.19 ns (compared with −0.170 at 5.6 ns and 6.67 ns in Fig. 10). At
  8 ns, synthetic Dante 1 yields 291–314 eV across the initial and open LEH area bounds
  (310 eV measured).

## Scope and limitations

Briareus is a geometric view-factor and ray-trace code with reduced laser–plasma
corrections. Because it does not solve hydrodynamics, wall motion, LEH closure, and the
inner-beam bubble enter as reduced models calibrated to published simulations and
measurements.

- **Radiation energy storage**: The radiosity solve is quasi-static with no plasma energy
  storage, so synthetic Dante temperatures fall 37–54 eV below measurements at 9 ns
  (after laser shutoff) across three benchmark shots.
- **Laser propagation**: `DepositionOperator` traces straight rays through the hohlraum
  without refraction. For direct drive, `CoronaOperator` refracts rays in a spherical
  corona.
- **CBET**: The model assumes a uniform LEH plasma and full pairwise beam overlap.
  Uncalibrated coupling overpredicts transfer; run `calibrate_cbet` before relying on
  quantitative transfer magnitudes.
- **Spectrum**: Radiosity is gray by default; `spectral_solve` computes multigroup
  radiosity starting from a gray solution.
- **Clearance criteria**: `clearance` thresholds and wing models are engineering
  defaults, not facility criteria.

## Facility data and sources

| Data | Source | Notes |
|---|---|---|
| NIF quad ports | NIF User Guide §4.1, Table 4-1 | The table misprints port 63 as 62. |
| NIF quad names, beam directions, CPP spots | LMF Shot RI Resources (2020), chamber-geometry figures | `data/nif_beams.csv`; spots converted from HWHM to 1/e. |
| NIF target-configuration rules | LMF "TCC Configuration Requirements" (2018) | [PDF](https://lmf.llnl.gov/sites/lmf/files/2023-05/TCC-configuration-requirements.pdf). The 0.5° rotation tolerance applies to clearances, not the 70° incidence limit (see `talis_check`). |
| OMEGA beams and phase plates | Truncated icosahedron reproducing the 21.4°, 42.0°, 58.9°, and 81.2° cones; OMEGA Users' Guide (2014) | Azimuthal origin is arbitrary; load facility ports with `beams_from_table`. |
| VisRad formats and beam profile | VisRad manual (v21.1.1); VisRad 21 runs on NIF hohlraums and a beam-profile probe | |
| Published shot and simulation data | Cited papers, digitized or tabulated in `data/*.csv` | Each CSV header cites its source. |
| HYBRID-E pointing in examples | Illustrative mock-up (`hybride_mock_pointing`) | Not a facility pointing. |

## Tests, citation, and license

```bash
julia --project=. -t auto -e 'using Pkg; Pkg.test()'
```

Set `BRIAREUS_TEST_SHARD` to `1`, `2`, or `3` to run one-third of the suite, or
`BRIAREUS_LONG_TESTS=true` to include the Monte Carlo and convergence checks run in CI.

Until a companion paper is published, cite this repository using [CITATION.cff](CITATION.cff).
Briareus is released under the MIT license ([LICENSE](LICENSE)).
