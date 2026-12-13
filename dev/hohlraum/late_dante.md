# Volumetric emission and late Dante temperatures

Moving prompt emission off the wall explains little of the late Dante deficit in
these calculations. Delayed emission improves the falling drive more, even when
all the delayed radiation comes from the wall. The improvement trades against
lower brightness during the rise. The data do not identify a unique plasma
energy inventory, spatial profile, or decay time.

![Temperature residuals for three benchmark shots](dante_residuals.svg)

The dashed baseline and prompt-volume curves nearly coincide. The two delayed
curves also nearly coincide. Each curve uses the initial projected aperture area
throughout. The plot samples the measurements at the model output times.

## Results at 9 ns

The model uses the mock pointing and inputs from the [N221204 example](../../examples/n221204.jl).
The comparisons use the digitized data from [Pak et al., Fig. 1](https://doi.org/10.1103/PhysRevE.109.025203)
and [Zylstra et al., Fig. 2](https://doi.org/10.1103/PhysRevE.106.025202).
The reported powers distinguish the falling pulse on N221204 from the nearly
extinguished pulses of the other two shots.

| Shot | Delivered laser (TW) | Measured (eV) | Baseline | Prompt volume | Delayed surface | Delayed volume |
|---|---:|---:|---:|---:|---:|---:|
| N221204 | 173.03 | 301.5 | 263.7 | 264.8 | 268.3 | 269.5 |
| N191118 | 0.01 | 238.2 | 192.5 | 193.2 | 203.7 | 204.3 |
| N210601 | 0.97 | 277.7 | 223.6 | 224.2 | 233.1 | 234.3 |

All model columns give Dante 1 brightness temperature in eV. Each alternative
redirects 25% of the converted x rays from the cylindrical sidewall. The two
delayed cases use the same 0.75 ns response time and receive the same power.
Both parameters are sensitivity assumptions. The observed Dante curves played
no role in adjusting coefficients.

- **Location.** The change from the baseline to prompt volume emission is
  +1.1, +0.7, and +0.6 eV in table order. Even moving all prompt sidewall
  emission to this volume increases the 9 ns temperatures by only 4.3, 2.9,
  and 2.5 eV. These are results for one spatial distribution. They do not
  bound all possible emissivity profiles.

- **Timing.** Delaying emission on the surface increases the temperatures
  by 4.5, 11.2, and 9.6 eV. Moving that delayed emission into the volume
  adds another 1.2, 0.6, and 1.1 eV. The corresponding peak inventories in
  the sampled histories are about 64, 64, and 57 kJ.

- **Residual.** The delayed volume calculation still falls short by 32.1,
  33.9, and 43.4 eV. At fixed projected area, radiant intensity varies as the
  fourth power of temperature. Relative to the measured values, the remaining
  intensity deficits are approximately 36%, 46%, and 49%.

## Timing and sensitivity

The table gives unweighted RMS temperature discrepancy in eV at the 13 common
sample times from 4.5 to 7.5 ns and seven times from 8 to 9.35 ns. The evaluation
windows are fixed in absolute time across shots. They span different portions of
each pulse. The points are correlated samples of digitized curves.

| Shot and interval (ns) | Baseline | Prompt volume | All prompt in volume¹ | Delayed surface | Delayed volume |
|---|---:|---:|---:|---:|---:|
| N221204 4.5–7.5 | 11.42 | 10.77 | 8.86 | 13.70 | 13.39 |
| N221204 8–9.35 | 34.73 | 33.69 | 30.67 | 31.30 | 30.14 |
| N191118 4.5–7.5 | 13.41 | 13.14 | 12.41 | 13.20 | 13.33 |
| N191118 8–9.35 | 47.15 | 46.41 | 44.24 | 36.47 | 35.93 |
| N210601 4.5–7.5 | 12.21 | 11.67 | 10.06 | 14.45 | 14.21 |
| N210601 8–9.35 | 45.39 | 44.56 | 42.12 | 38.53 | 37.48 |

¹ The 100% case redirects only converted sidewall power. Wall re-emission and
cap sources remain on their respective surfaces.

The N221204 baseline is already 20.4 eV low at 8 ns while the laser still
delivers 440 TW. Delaying a quarter of the sidewall emission in the volume
changes this temperature by −0.25 eV. Increasing the delayed fraction to 75%
raises the peak inventory to 191.5 kJ. The late RMS discrepancy decreases to
21.95 eV but the early discrepancy increases to 21.75 eV. Even this stress
test remains 21.2 eV low at 9 ns. A simple delay cannot account for the
pre-existing peak deficit in these runs.

Restricting the emitting annulus to radii from 0.85 to 0.97 of the moving wall
radius changes the N221204 delayed-volume result at 9 ns from 269.5 to 268.4 eV.
The direct volume intensity falls from 0.486 to 0.292 TW/sr. Wall illumination
and re-emission compensate for part of this difference. Interpreting the direct
intensity as an additive correction to the baseline would double count power.

## Implementation and checks

[The prototype](late_dante.jl) uses the standard gray history to supply the
time-dependent mesh, deposited laser power, and converted source. The alternatives
share these inputs. Each trial recomputes the nonlinear radiosity and advances
separate wall histories. The aperture closure and effective capsule radius remain
prescribed. Each diagnostic uses the same initial-area convention described by
[Rubery et al.](https://doi.org/10.1103/PhysRevLett.132.065104). The comparison
assumes that convention also applies to the Zylstra curves.

For each patch, a fraction f of its converted sidewall power P enters a reservoir.
Its energy obeys `dE/dt = f P − E/τ`. The release is `E/τ` for a positive delay
and `f P` in the prompt case. The inventory starts empty at zero time with zero
input. The first sample is at 0.5 ns. The trapezoidal update conserves energy on
this grid. The unredirected source remains on the wall. The model never stores
or delays energy already counted as wall re-emission.

The optically thin source redistributes each axial ring's released power
uniformly in azimuth and volume between 0.55 and 0.90 of the instantaneous
wall radius. The source spans each ring's axial extent. This representation
changes angular emission and smooths azimuthal structure in addition to changing
location. It is inspired by [Jing et al.](https://doi.org/10.1088/2058-6272/ab9a25)
and uses a prescribed emissivity. It does not model plasma opacity, spectra,
advection, or changes in laser propagation induced by the heated plasma.

A deterministic Halton rule samples position and direction. First intersections
include the capsule, apertures, and closing lips. Rays toward Dante contribute
direct radiation only through the lower aperture and transmitted part of its lip.
The radiosity calculation includes first-flight incident flux in the albedo
iteration. The camera adds the direct component to the new surface signal.
The [earlier hollow-cylinder test](README.md) excluded internal obstructions.

The program checks first-flight normalization, net radiant exchange, and the
reservoir balance. Replaying the surface calculation through the experimental
solver agrees with the original histories to within 0.018 eV on the default
grid. Halving the time step and quadrupling angular and spatial samples per
ring together changed the N221204 delayed-volume temperature by at most 0.33 eV
at shared comparison times. That check leaves the 0.8/0.4 mm surface mesh
unchanged. No separate mesh convergence or experimental calibration of the
emissivity was performed.

## Reproduction

Run the following commands from the repository root. Each run reports the
baseline, replay, prompt-volume, all-prompt-volume, delayed-surface, and
delayed-volume temperatures in that order. The last three fields give direct
volume intensity, stored energy, and released power for the delayed volume.
The default cases precede the refinement, near-wall, and large-inventory cases.

```sh
julia --project=. -t 8 dev/hohlraum/late_dante.jl n221204
julia --project=. -t 8 dev/hohlraum/late_dante.jl n191118
julia --project=. -t 8 dev/hohlraum/late_dante.jl n210601
julia --project=. -t 8 dev/hohlraum/late_dante.jl n221204 32768 0.125
julia --project=. -t 8 dev/hohlraum/late_dante.jl n221204 8192 0.25 0.85 0.97
julia --project=. -t 8 dev/hohlraum/late_dante.jl n221204 8192 0.25 0.55 0.90 0.75
```
