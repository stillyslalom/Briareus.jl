# Wall blow-off, stagnation, and the Dante energy audit

Three calculations separate wall physics from the remaining synthetic Dante error.
An inversion for the missing x-ray source shows that the deficit over the initial
aperture area cannot be an energy deficit. The wall closure overstates the loss of
the one-dimensional reference after a foot, which raises the drive by 5 to 7 eV
without changing its shape. Stopping the blow-off returns kinetic energy late in
the pulse. That return removes about one third of the error in the fall on
N221204 and little on the two shorter pulses. No experimental data were fitted,
and the package retains its models and defaults.

The full-model runs use the mock pointing and inputs from the
[N221204 example](../../examples/n221204.jl) with a 0.8 mm wall mesh, a 0.4 mm capsule
mesh, and 0.25 ns steps. The measured curves are the digitized data from
[Pak et al., Fig. 1](https://doi.org/10.1103/PhysRevE.109.025203) and
[Zylstra et al., Fig. 2](https://doi.org/10.1103/PhysRevE.106.025202). Each run
re-solves every step of `drive_history` at fixed laser deposition with a modified
wall or source. The replay with the unmodified closure reproduces the baseline
Dante temperature within 0.02 eV.

```sh
julia --project=. -t 8 dev/hohlraum/blowoff.jl
julia --project=. -t 8 dev/hohlraum/source_audit.jl n221204
julia --project=. -t 8 dev/hohlraum/wall_replay.jl n221204
```

The last two scripts accept `n191118` and `n210601`. The replay also accepts a list
of stop distances in mm after the shot name. A replay with four distances requires
about twenty minutes per shot on a desktop.

## Energy audit of the Dante error

**Matching Dante over the initial aperture area requires more x-ray power than the
laser delivers.** [The audit](source_audit.jl) adds a uniform x-ray source on the
cylindrical wall at every step from 4 ns. A secant iteration selects the source
power that makes synthetic Dante 1 equal the measured temperature within 0.05 eV.
The wall histories follow the matched temperatures. One history matches the
brightness over the initial aperture area, as in
[Rubery et al.](https://doi.org/10.1103/PhysRevLett.132.065104), and a second
history matches it over the open area between the prescribed lips.

| Shot | End of flat top (ns) | Initial area: extra source (TW) | X-ray source over delivered laser power | Extra energy by 9.35 ns (kJ) | Capsule Tr (eV) | Open area: lowest cumulative energy (kJ) | Cumulative energy at 9.35 ns (kJ) | Capsule Tr (eV) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| N221204 | 8.0 | +103 | 103% | +407 | 329 | −114 | −11 | 303 |
| N191118 | 7.0 | +91 | 99% | +365 | 305 | −161 | +14 | 281 |
| N210601 | 7.5 | +103 | 106% | +431 | 314 | −89 | +66 | 289 |

The source and capsule columns apply at the end of the flat top. The x-ray source
is the converted laser power plus the extra source. The baseline converts 79% to
80% of the delivered power at that time, after backscatter and the 11% degradation.

- **Initial area.** The required x-ray source equals or exceeds the delivered laser
  power on all three shots, and the extra energy reaches 365 to 431 kJ with no
  earlier withdrawal. The capsule temperature on N221204 is then 329 eV at 8 ns,
  against about 300 eV in the HYDRA simulation of
  [Kritcher et al.](https://doi.org/10.1103/PhysRevE.109.025204) The 20 eV deficit
  at 8 ns on this reading therefore measures aperture brightness and not hohlraum
  energy.

- **Open area.** The required source is 25%, 34%, and 27% below the converted power
  at 5.0 ns and between 1% and 13% below it from 5.75 ns until the laser falls. In
  the following 1 to 1.5 ns, the required source exceeds the converted power by 70
  to 160 TW. The withdrawn energy is 114, 161, and 89 kJ, and the returned energy by
  9.35 ns is 103, 174, and 155 kJ. This reading describes a store that charges on
  the rise and discharges within about 1.5 ns after the fall.

- **Time scale.** The stored energy divided by the converted power at the end of
  the flat top is 0.33, 0.46, and 0.29 ns. After the N191118 laser is off, the
  required source decreases from 161 TW at 8.25 ns to 23 TW at 9.35 ns, with an
  e-folding time near 0.55 ns.

The inversion uses Dante as its target, so these numbers are diagnostic and must
not become model constants. The real brightness lies between the two readings, and
a reading between them shifts energy from the withdrawal to the return. A source
with a different spatial profile changes the required power, because Dante views
part of the wall directly.

## Closure and reference after a foot

**The closure loses 11% to 31% more than the reference when a foot precedes the
rise.** [The wall study](blowoff.jl) drives the
[ablating wall](../../examples/late_time_wall.jl) with an incident temperature that
rises linearly from a foot value to 300 eV between 4 and 5 ns. The closure uses the
constant-temperature law of the same wall, `E = K T^a t^b` with K = 0.004594,
a = 3.419, and b = 0.643, so the comparison isolates the history. The table gives
the closure loss divided by the reference loss.

| Foot | 5.5 ns | 6.0 | 7.0 | 8.0 | 9.0 |
|---|---:|---:|---:|---:|---:|
| None | 1.079 | 1.043 | 1.034 | 1.039 | 1.045 |
| 100 eV | 1.278 | 1.218 | 1.152 | 1.120 | 1.105 |
| 170 eV | 1.287 | 1.307 | 1.260 | 1.215 | 1.187 |

The effective time of the closure weights earlier temperatures by `(T'/T)^(a/b)`.
A 4 ns foot at 100 eV therefore adds 0.014 ns to the age of a 300 eV wall. In the
reference, the foot leaves expanded gold in front of the wall, about 2 mg/cm² by
the Hammer–Rosen front mass, and the main blow-off expands against it. At 8 ns the
reference wall has absorbed 0.375 MJ/cm² after the 100 eV foot and 0.389 MJ/cm²
without a foot, and its kinetic energy is 0.100 against 0.121 MJ/cm².

The loss ratio between the 100 eV foot and no foot is 0.807 at 5.5 ns and 0.919 at
8 ns. Doubling the zone count changes these ratios by 0.002, and removing the flux
limiter lowers them by 0.003 to 0.004. A separate calculation added a cold pressure
with a 1.8 Mbar bulk modulus to the equation of state. The ratios changed by less
than 0.006, although the peak density fell from 825 to 54 g/cc.

## Stopping the blow-off

**A stopped blow-off absorbs 30% to 42% as much as a free one.** The same study
stops the surface node of the wall at a rigid boundary a distance d from the
initial surface. The boundary does no work, so the kinetic energy of the arriving
gold becomes heat and radiation. The table gives the loss with the 100 eV foot
divided by the free loss, followed by the kinetic energy at 9 ns.

| d (mm) | 6.0 ns | 7.0 | 7.5 | 8.0 | 8.5 | 9.0 | Kinetic energy (MJ/cm²) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Free | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 0.124 |
| 2.00 | 0.997 | 0.994 | 0.990 | 0.978 | 0.976 | 0.967 | 0.122 |
| 0.86 | 0.971 | 0.944 | 0.927 | 0.869 | 0.297 | 0.368 | 0.084 |
| 0.60 | 0.951 | 0.911 | 0.651 | 0.410 | 0.377 | 0.391 | 0.054 |
| 0.45 | 0.933 | 0.680 | 0.314 | 0.410 | 0.417 | 0.422 | 0.036 |

The loss decreases slowly until the bulk of the blow-off reaches the boundary and
then drops within 0.5 ns. The free wall and the rigid boundary are opposite limits.
A real tamper, such as the laser-heated fill or the ablator plasma, is compressed
and absorbs work.

Two published results indicate that the wall plasma stops. The wall radius of the
dynamic view-factor model of Young et al., Phys. Plasmas 27, 082702 (2020), which
`WallMotion` reproduces, moves in 0.45 mm and then remains constant through the peak. The wall and ablator
plasmas form a stagnation ridge near 0.73 of the hohlraum radius in
[Izumi et al.](https://doi.org/10.1063/5.0136145), which is 0.86 mm from the wall of
this hohlraum. In the free reference, the surface of optical depth 1 lies 0.15 mm
from the initial surface at 6 ns and 0.68 mm at 9 ns, and it never stops. With a
boundary at 0.45 mm, that surface stops 0.44 mm in at 7.5 ns.

## Full model with the ablating wall

[The replay](wall_replay.jl) replaces the closure on 672 wall elements with 20
ablating walls, one for each 0.8 mm band of the sidewall and end walls. Each wall
receives the area-mean incident flux of its band and applies the depleted-uranium
loss factor after the heat front crosses the gold liner. The table gives Dante 1
on N221204 over the initial aperture area in eV. The matched column uses the
closure with the constant-temperature law of the reference.

| t (ns) | Measured | Closure | Matched law | Free | Stop 0.86 mm | Stop 0.60 mm | Stop 0.45 mm |
|---|---:|---:|---:|---:|---:|---:|---:|
| 5.0 | 237.9 | 242.5 | 246.7 | 244.5 | 245.8 | 247.4 | 248.7 |
| 5.5 | 263.1 | 257.6 | 260.8 | 263.6 | 265.1 | 266.5 | 267.5 |
| 6.0 | 275.5 | 263.9 | 266.1 | 271.1 | 273.1 | 274.3 | 275.2 |
| 7.0 | 291.3 | 276.4 | 277.5 | 281.7 | 284.7 | 286.2 | 288.7 |
| 8.0 | 310.1 | 289.7 | 289.9 | 294.8 | 299.1 | 303.7 | 308.9 |
| 8.25 | 311.9 | 287.6 | 287.5 | 294.0 | 299.2 | 305.0 | 309.5 |
| 8.5 | 311.3 | 281.2 | 280.1 | 288.1 | 294.0 | 301.1 | 304.4 |
| 9.0 | 301.5 | 263.8 | 261.1 | 269.8 | 279.3 | 286.4 | 287.5 |
| 9.35 | 293.8 | 247.1 | 242.3 | 252.0 | 265.2 | 269.5 | 269.8 |
| Change from 8.0 to 9.0 ns | −8.6 | −25.9 | −28.8 | −25.0 | −19.8 | −17.3 | −21.4 |
| Open area at 8.0 ns | — | 312.9 | 313.1 | 318.4 | 323.1 | 328.1 | 333.7 |
| Capsule Tr at 8.0 ns | — | 306.3 | 306.5 | 312.0 | 316.9 | 322.1 | 327.9 |
| Blow-off kinetic energy at 9.35 ns (kJ) | — | — | — | 246 | 180 | 127 | 94 |

- **Level.** The free ablating wall raises Dante by 5 to 7 eV from 5.5 ns onward.
  Against the matched law, the history accounts for 3 to 5 eV through the flat top
  and 8 to 10 eV after the fall. The change from 8.0 to 9.0 ns remains 25 eV, so
  the free wall does not slow the fall.

- **Stagnation.** A stop at 0.86 mm adds 4 eV at 8.0 ns, 10 eV at 9.0 ns, and 13 eV
  at 9.35 ns. The peak moves from 8.0 to 8.25 ns, the time of the measured peak. The
  fall from 8.0 to 9.0 ns decreases from 25.9 to 19.8 eV against 8.6 eV measured.
  The stopped blow-off contains 66 kJ less kinetic energy at 9.35 ns than the free
  one.

- **Internal drive.** A stop at 0.45 mm reproduces the initial-area Dante
  temperature within 4 eV from 6.0 to 8.25 ns, but the capsule temperature at 8 ns
  is then 328 eV. The audit and the published internal temperature near 300 eV
  exclude that level. A stop inside 0.6 mm therefore requires sinks that the model
  does not contain.

The laser falls from 7.0 ns on N191118 and from 7.5 ns on N210601, about 1 ns and
0.5 ns earlier than on N221204. The table gives the same quantity for these shots.

| Shot | t (ns) | Measured | Closure | Matched law | Free | Stop 0.86 mm | Stop 0.60 mm | Stop 0.45 mm |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| N191118 | 7.0 | 293.0 | 277.8 | 278.6 | 283.8 | 286.2 | 287.5 | 289.6 |
| N191118 | 8.0 | 281.4 | 243.5 | 241.3 | 247.9 | 251.8 | 256.3 | 261.3 |
| N191118 | 9.0 | 238.2 | 192.5 | 186.3 | 185.8 | 198.5 | 207.1 | 206.2 |
| N191118 | 9.35 | 226.0 | 185.6 | 179.6 | 175.8 | 196.9 | 199.6 | 198.7 |
| N210601 | 7.5 | 297.1 | 276.2 | 276.9 | 281.9 | 285.4 | 288.2 | 291.5 |
| N210601 | 8.0 | 301.1 | 269.8 | 269.5 | 277.1 | 281.6 | 285.5 | 290.3 |
| N210601 | 9.0 | 277.7 | 223.6 | 217.8 | 227.0 | 236.2 | 243.8 | 244.4 |
| N210601 | 9.35 | 261.4 | 210.5 | 204.3 | 210.3 | 224.8 | 230.9 | 230.4 |

The free wall again raises the level by 6 eV at the end of the flat top. The stop
at 0.86 mm acts mainly after 8 ns, which is later than the start of the fall on
these pulses. From 7.0 to 9.0 ns on N191118, Dante falls 54.8 eV, the
closure 85.3 eV, the free wall 98.0 eV, and the stopped wall 87.7 eV. From 7.5 to
9.0 ns on N210601, the same four changes are 19.4, 52.6, 54.9, and 49.2 eV. Once
the laser is off, the closure releases more energy than the free wall, which is
9.8 eV lower at 9.35 ns on N191118.

## Consequences for the model

The wall accounts for part of each error and for neither error completely. The
closure error after a foot is a level error of 5 to 7 eV. It has the opposite sign
and a similar size to the sinks that the model omits, which are the 3 to 4 eV of
the gas fill and several smaller terms. On the open-area reading, the stop at the
ridge distance reduces the N221204 deficit at 9.35 ns from 27 to 7 eV and adds a
13 eV excess at 8 ns.

No wall variant lowers the drive on the rise, so the withdrawal in the audit has
another origin. It has the form of a conversion efficiency that starts near 0.6 at
the main rise and recovers most of its value within about 1 ns. An x-ray source
that lags the laser by 0.3 to 0.5 ns has the same form and also returns the energy
after the fall. Both descriptions are inferences from Dante and are not adopted.

An ablating wall on bands could replace the effective-time closure in
`drive_history` as an option, with the stop distance as its one physical input.
The replay demonstrates the coupling. Each band needs two wall advances per outer
iteration, and a linearized absorption makes the radiosity solve converge as it
does for a fixed albedo. Adoption requires an independent value for the stop
distance and a treatment of the work done on the tamper.

The scripts check that the free boundary reproduces the existing reference, that
each wall conserves energy within 0.2%, that the surface never passes the
boundary, and that the audit matches the measured temperature at every step.
