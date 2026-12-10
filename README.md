# Briareus.jl

[![CI](https://github.com/stillyslalom/Briareus.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/stillyslalom/Briareus.jl/actions/workflows/CI.yml)
[![Docs](https://img.shields.io/badge/docs-dev-blue.svg)](https://stillyslalom.github.io/Briareus.jl/dev/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl)

Briareus computes view-factor radiation transport and designs laser pointing for
high-energy-density experiments, including indirect-drive hohlraums, backlighter foils,
and other laser-irradiated targets. It covers the main uses of VisRad (MacFarlane, JQSRT
81, 287 (2003)): laser deposition, 3D view-factor radiosity, capsule drive symmetry, and
synthetic x-ray images. It also reads and writes VisRad files.

Beyond that core, the laser deposition in Briareus is differentiable, so the optimizer
adjusts pointing, defocus, power balance, and wavelength detuning using exact gradients.
Clearance checks evaluate beams against the NIF target-configuration rules at the worst
case over tolerances. The time-dependent drive model adds laser–plasma corrections, a
moving wall, closing laser entrance holes (LEHs), and a synthetic Dante.

![The Briareus window](docs/src/assets/gui/overview.png)

## Install

```julia
pkg> add Briareus
```

Briareus requires Julia 1.10 or later. The desktop application, BriareusGUI, combines
target setup, beams, drive, optimization, and shot review in a single window. Install it
separately as described in
[Desktop application](https://stillyslalom.github.io/Briareus.jl/dev/gui/) and
[BriareusGUI/README.md](BriareusGUI/README.md).

## First calculation

This example drives a NIF hohlraum with all 48 quads at 8 TW each, starting from an
illustrative cone pointing that was not used on a shot. Each cone has an aim height `z`
and a radial offset `r` in mm. The optimization then groups the cones into an inner ring
(23.5° and 30°) and an outer ring (44.5° and 50°), each of which moves as a unit along
the hohlraum axis with a single power. The objective nulls the capsule-flux P2 and P4 at
a fixed mean flux while keeping the beams clear of the LEH rims and the capsule. At the
optimum, these three targets and the LEH keep-out together determine all four
parameters.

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
lower, upper = bounds(pointing, x0; power = 0.6)     # ±1 mm of aim, ±60% of power
result = optimize_pointing(scenario, objective; x0, lower, upper)  # 20 iterations
report(evaluate(scenario, result.x)) # 422.1 TW, P2/P0 = -0.000%, P4/P0 = +0.000%
parameter_names(pointing) .=> result.x  # inner.z -0.135 mm, inner.power 3.97 TW,
                                        # outer.z +0.298 mm, outer.power 11.21 TW
```

The starting P2/P0 of −15.7% is expected. Equal power per quad puts one third of the
power on the inner cones, close to the HYBRID-E peak cone fraction, and a static solve
without cross-beam energy transfer (CBET) or hohlraum dynamics is not balanced at that
fraction. The N221204 benchmark in the repository, for example, has a static P2/P0 of
−26% at 5.5 ns. On that shot, wavelength-detuned CBET, wall motion, the gold bubble, and
LEH closure restore the balance, and `drive_history` models all four effects.

In the static example, the optimum lowers the inner-cone fraction to 0.15 and stops where
the 30° beams reach the LEH keep-out, leaving P6/P0 at +0.08%. `examples/nif_hohlraum.jl`
runs the same case and checks it against a ray trace. On a desktop, loading the package
takes a few seconds, and so does building the scenario's deposition operator and view
factors. The first optimization call takes several seconds, mostly for compilation, and
later calls take about a second.

The [documentation](https://stillyslalom.github.io/Briareus.jl/dev/) begins with
tutorials on indirect drive, direct drive on OMEGA and NIF, backlighters, and
diagnostics. Each tutorial checks its results against an exact or independent reference.
The documentation home page also includes a short glossary that defines view factor,
radiosity, P2/P0, LEH, cone fraction, and CBET.

### Units and conventions

- Lengths are in mm, times in ns, and powers in TW (so TW·ns = kJ).
- Fluxes and intensities are in TW/mm². `to_Wcm2` converts them to W/cm² by multiplying by 10¹⁴.
- Temperatures are in eV.
- Angles are in degrees: θ is measured from +z, and φ counterclockwise from +x.
- The port fixes each beam direction. Pointing translates the beam axis, and a positive
  defocus moves the focus along the beam propagation direction.

## Capabilities

- **Targets**: Hohlraums, foils, and windows on exact curved surfaces, plus CAD import
  from STL files or VisRad bundles with orientation, cavity extraction, remeshing, and
  cylinder and sphere fitting.
- **Beams**: NIF port tables (per beam or per quad, with measured phase-plate spots),
  OMEGA port tables, f-number cones, pointing, defocus, and the VisRad beam profile.
- **Deposition**: A differentiable quadrature operator that conserves each beam's power,
  with an energy-conserving ray trace as its reference.
- **Radiation**: Occluded view factors and gray or multigroup radiosity with Marshak wall
  loss and re-emission, using Float32 or hierarchical matrices above 10⁴ elements.
- **Analysis**: Legendre and real spherical-harmonic moments integrated over each facet's
  exact solid angle, energy balance, and synthetic x-ray and laser images.
- **Optimization**: Bounded L-BFGS-B with ForwardDiff gradients for aim, defocus, power,
  spot scale, and Δλ per cone, quad, or beam, plus robust design over beam errors and
  retuning to a reference shot's drive.
- **Laser–plasma corrections**: Backscatter, inner-beam absorption in the gold bubble,
  and a reduced kinetic CBET model calibrated to published HYDRA transfer.
- **Time dependence**: Pulses, wall motion, LEH closure, wall re-emission, capsule
  absorption, a synthetic Dante, and capsule-drive export for hydrodynamics codes.
- **Shot review**: Worst-case beam clearance, TaLIS rules, unconverted light, the LEH
  keep-out as an optimization objective, and backlighter lines of sight and signals.

## Coming from VisRad

The table maps common VisRad files and tasks to the corresponding Briareus functions.

| VisRad | Briareus |
|---|---|
| Workspace (`.vrw`): components, bundled CAD, beams | `read_visrad_workspace`, `visrad_target`; `write_visrad_workspace` writes a design back |
| NIF SST pointing, Laser Beam Summary, power files | `read_visrad_sst`/`write_visrad_sst`, `…_summary`, `…_powers` |
| Beam profile away from focus | `VisRadProfile`, `visrad_profile(ws)` |
| Computed per-element deposition | `visrad_power_sources`, `visrad_deposition` |
| One case run in both codes | `write_visrad_kit`, `compare_visrad` |

## Verification and validation

Each check below compares Briareus with an exact or independent reference. The
[Verification and validation](https://stillyslalom.github.io/Briareus.jl/dev/explanation/verification-validation/)
page lists each check with its kind and the test, example, or tutorial that runs it.

- **Exact references**: The integrating-sphere flux matches the closed form within
  round-off. The defocused spot agrees with the exact f-cone convolution to about 1% of
  the beam power. Harmonics that the NIF port symmetry forbids vanish within round-off,
  and gradients agree with finite differences.
- **VisRad**: With the VisRad beam profile law, wall deposition differs from VisRad 21 by
  0.45–0.7% rms per element on three NIF hohlraum workspaces. On plates up to 15 mm from
  focus, the difference is 0.1–0.3% rms.
- **Monte Carlo**: LEH escape and capsule fractions agree with a photon random walk in
  the exact N210808 geometry within its sampling error (10⁻⁴ of the source).
- **N221204** (Kritcher et al., PRE 109, 025204 (2024)): No model parameter is fitted to
  Fig. 10 or to the Dante data. The capsule-flux P2/P0 swing reaches −0.181 at 5.25 ns
  and turns positive at 6.19 ns, against −0.170 at 5.6 ns and 6.67 ns in Fig. 10.
  Synthetic Dante 1 at 8 ns gives 291–314 eV between the initial and open LEH areas,
  against 310 eV measured.

## Scope and limitations

Briareus is a geometric view-factor and ray-trace code with reduced laser–plasma
corrections. It does not solve hydrodynamics, so wall motion, LEH closure, and the
inner-beam bubble enter as reduced models calibrated to published simulations and
measurements. The following limitations apply to specific parts of the model:

- **Radiation energy storage**: The radiosity solve is quasi-static and has no plasma
  energy store. After the laser turns off, the synthetic Dante therefore falls 37–54 eV
  below the measured signal at 9 ns on three shots.
- **Laser propagation**: `DepositionOperator` traces straight rays through the hohlraum
  without refraction. For direct drive, `CoronaOperator` refracts rays in a spherical
  corona.
- **CBET**: The model assumes a uniform LEH plasma and full pairwise beam overlap. Its
  unsaturated coupling overpredicts transfer, so calibrate it with `calibrate_cbet`
  before relying on quantitative transfer magnitudes.
- **Spectrum**: The radiosity is gray by default. `spectral_solve` computes multigroup
  radiosity starting from a gray solution.
- **Clearance criteria**: The `clearance` thresholds and wing models are engineering
  defaults, not facility criteria.

## Facility data and sources

| Data | Source | Notes |
|---|---|---|
| NIF quad ports | NIF User Guide §4.1, Table 4-1 | The table misprints port 63 as 62. |
| NIF quad names, beam directions, CPP spots | LMF Shot RI Resources (2020), chamber-geometry figures | `data/nif_beams.csv`; spots converted from HWHM to 1/e. |
| NIF target-configuration rules | LMF "TCC Configuration Requirements" (2018) | [PDF](https://lmf.llnl.gov/sites/lmf/files/2023-05/TCC-configuration-requirements.pdf). The 0.5° tolerance for a component rotated off nominal applies to the clearances, not to the 70° incidence limit. See `talis_check`. |
| OMEGA beams and phase plates | Truncated icosahedron reproducing the 21.4°, 42.0°, 58.9°, and 81.2° cones; OMEGA Users' Guide (2014) | The azimuthal origin is not tied to the chamber. Load real ports with `beams_from_table`. |
| VisRad formats and beam profile | VisRad manual (v21.1.1); VisRad 21 runs on NIF hohlraums and a beam-profile probe | |
| Published shot and simulation data | The cited papers, digitized or tabulated in `data/*.csv` with source headers | Each file header names its source. |
| HYBRID-E pointing in the examples | Illustrative mock-up (`hybride_mock_pointing`) | Not a facility pointing. |

## Tests, citation, and license

Run the test suite with the command below. Setting `BRIAREUS_TEST_SHARD` to 1, 2, or 3
runs one third of the suite, and setting `BRIAREUS_LONG_TESTS=true` adds the Monte Carlo
and convergence checks that CI runs.

```bash
julia --project=. -t auto -e 'using Pkg; Pkg.test()'
```

Briareus does not yet have a companion paper, so cite the repository using the metadata
in [CITATION.cff](CITATION.cff). The package is released under the MIT license
([LICENSE](LICENSE)).
