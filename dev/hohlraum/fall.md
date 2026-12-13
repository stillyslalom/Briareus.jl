# When does the late Dante deficit develop?

**The largest increase in the deficit occurs while laser power is falling.**
Briareus already underpredicts Dante by 17–25 eV near the start of the fall.
The model then cools by 46–53 eV while the measured brightness temperature
falls by about 19 eV. On the two shots with data after laser power drops below
1% of peak, the deficit decreases overall from that point to the last sample
before bang. A model that releases additional energy only after shutoff would
miss the earlier discrepancy.

## Comparison at the same stage of each pulse

The [earlier comparison](late_dante.md) uses common times. At 9 ns N221204
still receives 173 TW, while N191118 and N210601 each receive less than 1 TW.
The [calculation here](fall.jl) locates the first sample after the last
crossing below each fraction of peak delivered power. The gap is measured
minus modeled Dante temperature, so a positive gap means that the model is
too cold. All temperatures in the tables are in eV.

| Shot | Interval from 90% to 10% (ns) | Initial gap | Gap at 50% | Gap at 10% | Measured drop | Modeled drop | Gap increase |
|---|---:|---:|---:|---:|---:|---:|---:|
| N221204 | 8.25–9.40 | 23.95 | 35.14 | 50.78 | 18.89 | 45.72 | 26.83 |
| N191118 | 7.10–8.20 | 17.10 | 31.82 | 50.52 | 19.54 | 52.96 | 33.42 |
| N210601 | 7.80–8.90 | 24.89 | 38.30 | 51.39 | 19.05 | 45.55 | 26.50 |

The 50 ps sampling interval matters on the steep final edge. The first
samples below 10% have 16.65, 16.41, and 16.16 TW in table order, or about
4% of peak. These are sampled values, and their close agreement does not
establish a universal 51 eV offset. The gap has already increased by
11–15 eV at the half-power marker. At 5.25 ns, by contrast, all three
model temperatures are within 6 eV of the measurements.

## Directional and total emission

For a fixed reference area, the fraction of radiant intensity remaining is
`(T_end / T_start)^4`. A constant calibration factor or a constant change in
reference area cancels in this ratio. The table uses the same 90% and 10%
markers as above. The escape column sums the modeled x-ray power through
both entrance holes, including the transmitted fraction at the lips.

| Shot | Measured intensity remaining | Modeled intensity remaining | Total escape remaining in model | Contribution from changing view (eV) |
|---|---:|---:|---:|---:|
| N221204 | 77.9% | 50.1% | 47.8% | −2.83 |
| N191118 | 75.9% | 42.8% | 43.1% | +0.48 |
| N210601 | 77.0% | 48.5% | 47.0% | −1.90 |

To isolate changes in the modeled angular distribution, fix the ratio of
Dante intensity to total escaping power P at the 90% marker a. The resulting
temperature is `T_fixed(t) = T_model(a) (P(t)/P(a))^(1/4)`. The contribution
to the gap is `T_fixed(t) − T_model(t)`. It is negative when the modeled view
partly compensates for the decline in total power. The modeled temperature
from mean incident capsule flux also falls by 44–47 eV over these intervals.

Thus the rapid decline appears in several model outputs. The measurement
constrains one direction, so it cannot establish the angular distribution
in the experiment or determine the total missing energy. In particular,
switching to the open area in synthetic Dante changes the absolute
temperature but changes the retained intensity fraction by less than
0.4 percentage points on these intervals.

## After power falls below 1%

| Shot | Interval (ns) | Gap at 1% | Final gap | Measured drop | Modeled drop | Measured intensity remaining | Modeled intensity remaining |
|---|---:|---:|---:|---:|---:|---:|---:|
| N191118 | 8.25–9.35 | 53.59 | 40.58 | 46.53 | 33.52 | 47.3% | 51.4% |
| N210601 | 8.95–9.45 | 53.79 | 48.95 | 23.45 | 18.61 | 70.5% | 70.9% |

The gap briefly grows further. It reaches 55.83 eV at 8.50 ns on N191118
and 54.78 eV at 9.00 ns on N210601. The subsequent decrease leaves a large
absolute deficit even on N210601, where the fractional decay across this
interval agrees closely. N221204 has no corresponding comparison. Its
Dante trace ends at 9.40 ns and the first sample below 1% occurs at 9.45 ns.

## Interpretation and checks

The [delayed emission study](late_dante.md) found that delaying some of the
converted radiation reduces the late deficit at the expense of the rise.
The timing here suggests a separate test of the radiation available during
the high-power plateau and falling edge. A time history of stored energy and
net wall exchange from an independent calculation would test that hypothesis.
A simultaneous second view or a measured emitting area would help distinguish
changes in angular emission. The three traces cannot identify a unique plasma
energy inventory or release time.

The inputs are the digitized curves from [Pak et al., Fig. 1](https://doi.org/10.1103/PhysRevE.109.025203)
and [Zylstra et al., Fig. 2](https://doi.org/10.1103/PhysRevE.106.025202).
The calculation uses the [benchmark](../../examples/n221204.jl) with mock
pointing, prescribed aperture motion, and a 0.8 mm wall mesh with a 0.4 mm
capsule mesh. Synthetic Dante uses the initial aperture area as in
[Rubery et al.](https://doi.org/10.1103/PhysRevLett.132.065104). Applying
that convention to both Zylstra curves is an assumption. The 50 ps samples
interpolate published figures and provide no independent error estimates.

The script checks the time grid, delivered power, solver convergence,
intensity conversion, and instantaneous x-ray power balance. The largest
absolute balance residual on the three runs was below 2 × 10⁻¹⁰ TW.
Wall absorption is already net of re-emission in this balance. At 9 ns,
the temperatures differ by less than 0.8 eV from the 250 ps baseline
in the earlier comparison. No coefficients were fitted to Dante.

Refining the N221204 wall and capsule mesh spacings to 0.6 and 0.3 mm
changes the gap at the 10% marker from 50.78 to 50.66 eV. The increase
over the falling edge changes from 26.83 to 27.20 eV. This test checks
sensitivity to one refinement on one shot. It leaves the mock pointing
and prescribed aperture history unchanged.

Run from the repository root. The optional second argument sets the wall
mesh spacing in mm, and the third divides each 50 ps interval into equal
steps. Each output row reports changes relative to the 90% marker except
for `end from 1%`, which uses the first sample below 1%.

```sh
julia --project=. -t 8 dev/hohlraum/fall.jl n221204
julia --project=. -t 8 dev/hohlraum/fall.jl n191118
julia --project=. -t 8 dev/hohlraum/fall.jl n210601
julia --project=. -t 8 dev/hohlraum/fall.jl n221204 0.6
```
