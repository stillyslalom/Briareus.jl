# Hohlraum model comparisons

The studies in this directory test three assumptions from the
[literature review](../../reference/litreview/hohlraum_model_alternatives.md).
They use synthetic inputs and a one-dimensional numerical reference. No experimental
data were fitted. The package and GUI retain their existing models and defaults.

The [late Dante study](late_dante.md) extends the volume calculation to moving
hohlraums with capsules and compares prompt and delayed emission on three shots.
The [pulse comparison](fall.md) separates the deficit during the laser power
drop from the subsequent cooling and compares Dante with total x-ray escape.
The [blow-off study](blowoff.md) replaces the wall closure with the one-dimensional
wall in the full model, stops the blow-off at a boundary, and inverts Dante for the
missing x-ray source. [The ablating-wall comparison](ablating.jl) runs the closure and
`AblatingWall`, free and behind the helium fill, through `drive_history` on one shot.

Run each script from the repository root. Each prints its comparison and runs the
associated checks. The wall study also recomputes the one-dimensional reference.

```sh
julia --project=. -t 8 dev/hohlraum/wall.jl
julia --project=. -t 8 dev/hohlraum/emission.jl
julia --project=. -t 8 dev/hohlraum/views.jl
```

## Wall energy under a prescribed radiation temperature

**Retain the current closure.** A trial model that assigns the surface temperature
history to the entire heated layer releases too much energy during cooling. A second
trial that superposes the thermal response throughout the pulse gives errors similar
to the current closure. All three models overestimate energy release after the
largest drop, even with matched constant-drive scaling.

[The wall study](wall.jl) compares the net energy per unit area that enters an ablating
gold wall from 8 to 9.5 ns. Negative values indicate net release. The incident temperature
starts at 100 eV, rises linearly from 4 to 5 ns to 300 eV, and remains there until
8 ns. In the reheat case, it drops by 30% over 0.5 ns, remains low for 0.5 ns, and
returns linearly to 300 eV over 0.5 ns.

| Temperature after 8 ns | 1-D reference | Current | Front integral | Full history |
|---|---:|---:|---:|---:|
| Constant | 0.102196 | 0.114724 | 0.113551 | 0.113693 |
| 10% drop over 0.5 ns | 0.046344 | 0.051147 | 0.036444 | 0.050114 |
| 30% drop over 1 ns | −0.015521 | −0.016391 | −0.079201 | −0.017427 |
| 50% drop over 0.5 ns | −0.061794 | −0.079435 | −0.186642 | −0.080491 |
| Drop and reheat | 0.017865 | 0.007392 | 0.055345 | 0.006328 |
| Mean absolute error (MJ/cm²) | — | 0.00926 | 0.04945 | 0.00948 |

All entries are in MJ/cm². The reference integrates boundary flux on each substep of
[the existing wall solver](../../examples/late_time_wall.jl). The table uses 25 ps
steps for the reduced models. Halving the step from 50 ps changed the integrated
energy by at most 0.00022 MJ/cm². The small difference between the current and
full-history mean errors warrants no ranking. The three cooling ramps also appear in
the original release calibration. Only the reheat case tests a new pulse shape here.

The common normalization is `E = K T^a t^b`, where T is in units of 100 eV and t
is in ns. Three constant-drive reference energies give K = 0.003899, a = 3.476, and
b = 0.675. The comparison isolates thermal history by using the same scaling in each
model. Production material coefficients may differ.

- **Current.** The existing effective-time law treats heating and superposes the
  deficit below the previous maximum during cooling.

- **Front integral.** With g equal to the ratio of the two exponents in
  [HeatFront](../../src/albedo.jl), define `J = ∫ T(s)^g ds` from zero to t.
  The trial energy is `K T(t)^(a−gb) J^b`. The instantaneous temperature factor
  changes the energy of the whole layer during a rapid drop. This is an independent
  hypothesis motivated by [Shen and Lan (2026)](https://doi.org/10.1063/5.0334747).
  The full equations of that paper could not be verified.

- **Full history.** The trial energy is `K b ∫ (t−s)^(b−1) T(s)^a ds` from zero
  to t. The quadrature integrates the kernel analytically on each interval and
  samples temperature at the midpoint. This linear superposition in T^a reproduces
  the constant-drive law exactly. Both trials require further physical checks before
  coupling to a cavity, including energy availability during rapid reheating.

## Surface emission and optically thin volume emission

**Source location changes the inferred brightness even at fixed total power.**
[The emission study](emission.jl) uses a hollow cylinder of radius 2 mm and length
6 mm with two 1.2 mm radius apertures. A 1 TW source occupies equal bands on either
side of the midplane at axial distances from 1 to 2 mm. The surface source radiates
diffusely. The volume source radiates isotropically from the same axial interval at
radii from 1.1 to 1.8 mm. The wall albedo is 0.8.

| Fraction emitted in volume | Escaped through both apertures (TW) | 16° (TW/sr) | 20° (TW/sr) | 42° (TW/sr) |
|---|---:|---:|---:|---:|
| 0 | 0.365724 | 0.039995 | 0.046841 | 0.049007 |
| 0.5 | 0.349582 | 0.046174 | 0.052101 | 0.046260 |
| 1 | 0.333440 | 0.052352 | 0.057362 | 0.043513 |

Moving half the power into the volume increased the first two intensities by 15.4%
and 11.2%, decreased the third by 5.6%, and reduced total escape by 4.4%. The three
angles follow [Jing et al. (2020), Fig. 5](https://doi.org/10.1088/2058-6272/ab9a25).
The geometry and emissivity are illustrative. The comparison changes the emission
law and location together. It cannot establish a physical volume fraction, a plasma
cooling time, or agreement with the measured angular histories.

For volume fraction f, the radiosity equations are `H = Hvol + F B` and
`B = (1−f) S + α H`. Here S is the original surface source and Hvol already
includes f. Exact triangle solid angles distribute power from each volume sample.
The diagnostic adds unobstructed direct emission to the surface contribution. The
calculation assumes a convex enclosure without internal objects. A capsule would
require occlusion in the first-flight integration.

The fine calculation uses 24 axial cells, 48 azimuthal cells, 55,296 equal-volume
samples, and 768 detector pixels across the image. Changing from 18 axial cells and
384 pixels at the same source resolution changed all reported intensities by less
than 0.3%. Checks cover power balance, linearity, the surface limit, and direct
visibility using a separate integral of overlapping disks. This experiment does
not address time-dependent storage.

## Two-view inference and the full-sphere quadrupole

[The sampling study](views.jl) adds a sphere of radius 0.6 mm to the surface-only
calculation. It applies the two-direction estimate of
[Liu et al. (2026), Eq. 3](https://doi.org/10.1088/1741-4326/ae7f31) to incident
flux. The finite views average circular patches with a 15° angular radius.
Opposite poles and all equatorial azimuths contribute equally to suppress odd and
azimuthal modes. This idealization excludes instrumental response, background
subtraction, and the inference of incident flux from re-emission.

| Axial cells | Full P₂/P₀ | Full P₄/P₀ | Point views through degree 4 | Point views through degree 16 | Finite views through degree 16 | Direct patch integration |
|---|---:|---:|---:|---:|---:|---:|
| 12 | −0.034543 | −0.025881 | −0.046021 | −0.044131 | −0.041195 | −0.041996 |
| 18 | −0.036295 | −0.026421 | −0.048044 | −0.044799 | −0.042907 | −0.042797 |
| 24 | −0.036862 | −0.026998 | −0.048881 | −0.045357 | −0.043534 | −0.043568 |

On the finest mesh the finite-view result differs from the full quadrupole by
0.67 percentage points. The independent patch integral and degree-16 reconstruction
differ by 0.0034 percentage points. The sampling effect is large enough here to
justify comparing synthetic views with measured views before attributing a residual
to an error in the underlying radiation field.
