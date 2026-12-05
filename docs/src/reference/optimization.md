# Optimization

[`GroupPointing`](@ref) maps a parameter vector to beams, with one set of parameters per
cone, quad, or beam. The parameters are the axial aim, the radial aim (toward the quad
port azimuth by default), the tangential aim, the split of a quad about its aim point,
defocus, power, spot scale, and Δλ. Top–bottom mirroring lets one value describe a
symmetric cone. [`parameters`](@ref) builds the parameter vector from values named by
group and field, and [`Scenario`](@ref) precomputes everything that an evaluation needs.
The package provides these objectives:

- [`symmetry_objective`](@ref) and [`asymmetry_objective`](@ref), for axisymmetric and
  three-dimensional capsule drive symmetry.
- [`face_flux_objective`](@ref), for x-ray drive uniformity on a flat observed face, such
  as a halfraum package or an opacity sample.
- [`irradiance_objective`](@ref), for foil irradiance uniformity.

[`optimize_pointing`](@ref) runs bounded L-BFGS-B on gradients from forward-mode
automatic differentiation, with a callback for progress and cancellation.
[`influence_matrix`](@ref) computes the mode response to each beam.
[`HeldParameters`](@ref) fixes selected parameters of a parameterization at given
values. [`PowerScales`](@ref) adds a power scale per group of beams, for example per
cone, beside the parameters of a parameterization. Both wrappers compose with
`GroupPointing`, `FramePointing`, and each other.

Pass the limits that a design must meet to [`optimize_pointing`](@ref) as
[`Constraint`](@ref)s. An augmented Lagrangian around the same L-BFGS-B enforces them,
and [`check_constraints`](@ref) reports them for any evaluation. The
[`PointingResult`](@ref) records each constraint value against its limit and the reason
that the run ended. For each parameter held at a bound of the box, it also records the
derivative of the optimum with respect to that bound.

The keyword `from = result` continues a run with its multipliers and penalty, and
`time_limit` bounds the wall time. When a scenario deposits with a
[`VisRadProfile`](@ref) at its hard cut, the run optimizes the profile tapered below the
cut and reports the design under the hard cut (`smooth_cut`). Phase 1 (`phase1`, on by
default) first searches for a design within the limits, and the run ends with
`:infeasible` when the search finds none. With `relaxation = true`, the run then reports
how far each conflicting constraint must be relaxed while the other constraints hold
([`Relaxation`](@ref)).

The package provides these constraints:

- [`irradiance_ceiling`](@ref), a ceiling on the laser irradiance over named parts. By
  default it constrains the exact value, [`peak_irradiance`](@ref). With `exact = false`
  it constrains only the smooth surrogate [`irradiance_norm`](@ref).
- [`mode_gate`](@ref), a gate per degree on the [`mode_departure`](@ref) from a reference
  drive shape. Combine it with [`drive_objective`](@ref) to find the largest drive within
  the gates. Keywords of `mode_gate` set the gates at a fraction of the pointing floor,
  set physical gates with the floor as their lower bound, or shift the target shape away
  from the reference shape with [`shift_modes`](@ref).
- [`drive_floor`](@ref), a lower bound on the capsule drive as a fraction of a reference
  drive, and [`drive_ceiling`](@ref), the matching upper bound. Together they define a
  band.
- [`clearance_floor`](@ref), a lower bound on the minimum worst-case clearance of each
  beam from a keep-out.
- [`light_ceiling`](@ref) and [`light_floor`](@ref), upper and lower bounds on the laser
  light on named parts ([`light_fraction`](@ref)).
- [`picket_ceiling`](@ref), a dedicated ceiling on the outer-cone irradiance in a phase
  such as the picket, trough, or foot. This irradiance is the quantity in the published
  gold-bubble scalings ([Laser–plasma models](@ref)).

[`mode_sensitivity`](@ref) computes the exact sensitivity of the drive shape to the
pointing and power errors of each beam. [`mode_uncertainty`](@ref) computes the
asymmetry that independent errors leave by linear propagation, and
[`sample_modes`](@ref) provides the Monte Carlo check. The `mode_uncertainty` result
includes the `floor`, which is the spread per degree in [`mode_departure`](@ref) units
and serves as the lower bound for a gate. Errors can be shared by a group of beams or come from target
positioning. The `uncertainty` keyword of the objectives optimizes the expected symmetry
over these errors, and [`infer_errors`](@ref) finds the most probable errors behind a
measured asymmetry.

```@autodocs
Modules = [Briareus]
Pages = ["src/pointing.jl", "src/scenario.jl", "src/objectives.jl", "src/optimizer.jl", "src/constraints.jl", "src/al_solver.jl", "src/uncertainty.jl", "src/parameterizations.jl"]
Private = false
```

## Re-pointing against a reference

[`pointing_summary`](@ref) reports a pointing against reference beams, such as a
re-pointing result against its starting point. It lists the aim shifts, the power and
cone fraction, the keep-out clearances, and the clipped and missed fractions. Against
the drive of a reference design, it also reports the drive ratio and the departure per
degree. [`shift_objective`](@ref) computes the mean squared aim shift from reference
beams. Minimizing it with gates as constraints gives the smallest re-pointing that meets
the gates.

```@autodocs
Modules = [Briareus]
Pages = ["src/pointing_summary.jl"]
Private = false
```

## Several phases under one pointing

A [`PhasedScenario`](@ref) applies one pointing over several phases of a pulse, such as
the picket, the foot, and the peak before and after windows burn through. Each
[`Phase`](@ref) has a separate target, radiation model, options, and beam powers, given
per beam or from pulses at a time. The parameter vector of a [`PhasedPointing`](@ref)
starts with the parameters of the shared pointing, which set the aims in every phase. A
power scale follows for each group and each phase whose powers are not fixed.

[`evaluate`](@ref) returns one evaluation per phase in a [`PerPhase`](@ref), which
[`optimize_pointing`](@ref) passes to the objective and to every constraint.
[`in_phase`](@ref) applies a constraint or objective of one evaluation to one phase and
adds the phase to its reported name. The [`clearance_floor`](@ref) of a keep-out covers
every phase in one constraint. `Phase(name, scenario; history, time)` takes the albedos
and time of a phase from a drive history, and `remake(scenario; history, time)` builds a
reference at the same time.

Further tools for phased designs are:

- `bounds(scenario.param; power_max)` caps every beam in every phase at the laser limit.
  [`pulse_ceiling`](@ref) constrains the pulses written for a design
  ([`scaled_pulse`](@ref)) to stay within that limit between the phase samples.
- [`phase_beams`](@ref) sets reference beams to the powers of each phase.
- [`power_scales`](@ref) returns the power scales inside an objective, differentiably.
  [`power_scale_objective`](@ref) penalizes their departure from a reference drive, with
  each scale weighted by the beams that it governs. [`power_scale_table`](@ref)
  tabulates them per key and phase.
- `remake(scenario; deposition_kw)` rebuilds the deposition operator in every phase, for
  example to check a finished design on a finer operator.
- [`pointing_summary`](@ref) reports each phase against its gates and pointing floor. It
  splits the departure per degree into `m = 0` and `m ≠ 0` and lists the quads moved past
  given shifts.

```@autodocs
Modules = [Briareus]
Pages = ["src/phased.jl"]
Private = false
```

## Pulse shapes

Each distinct pulse shape needs facility validation. [`pulse_shape_groups`](@ref) groups
per-key power multipliers over the phases of a pulse into a given number of shapes. The
multipliers come from power scales, with one per quad and phase. The grouping runs
k-means on the log multipliers within each class, for example the inner and the outer
cones, and splits the shapes between the classes by the best fit.
[`shape_pulses`](@ref) and [`scaled_pulse`](@ref) write the shapes as pulses for
[`write_pulse_table`](@ref). The `assignment` of the grouping ties the power scales of a
re-optimization to the shapes ([`PowerScales`](@ref)).

```@autodocs
Modules = [Briareus]
Pages = ["src/pulse_shapes.jl"]
Private = false
```
