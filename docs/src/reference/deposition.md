# Laser deposition

Two methods deposit laser power on a target. [`DepositionOperator`](@ref) with
[`deposit`](@ref) is a precomputed quadrature over the f-cone directions with
per-direction visibility, refined where each beam can land. Each surface point receives
the focal profile from every cone direction that reaches it unobstructed, evaluated where
that ray crosses the best-focus plane and weighted by the incidence angle of the ray. The
result is smooth in pointing, defocus, spot size, and power, so ForwardDiff gradients
pass through it. Depositing 48 quads on a 3,000-element hohlraum takes tens of
milliseconds on one thread, and the operator conserves the power of each beam to 1e-4.

[`raytrace_deposition`](@ref), an energy-conserving geometric ray trace, serves as the
reference. The [`Deposition`](@ref) result accounts separately for power that clips the
outside of a target, misses it, or strikes the capsule. The operator samples the outside
of a target only for the total, with Gauss rules graded toward the entrance-hole rims,
where clipped light concentrates. Its clipped power agrees with converged ray traces to
1% for clipped fractions from 1e-4 to 5% of a beam.

[`render`](@ref) draws orthographic images of any per-element field from any direction
or port, and [`line_of_sight_power`](@ref) computes the x-ray power toward a distant
detector.

```@autodocs
Modules = [Briareus]
Pages = ["src/deposition.jl", "src/corona.jl", "src/imaging.jl"]
Private = false
```
