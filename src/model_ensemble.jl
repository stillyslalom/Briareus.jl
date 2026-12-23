# This file evaluates any result over an ensemble of laser–plasma models whose uncertain
# parameters vary over ranges. The beam errors of `uncertainty.jl` are separate.

"""
    ModelEnsemble(build, parameters; samples = 0, rng = Xoshiro(1)) -> ModelEnsemble

An ensemble of laser–plasma models that represents the uncertainty of their parameters.
`parameters` is a named tuple with one entry per uncertain parameter:

- A tuple `(low, nominal, high)` is a range for a number, with `low ≤ nominal ≤ high`.
- A vector contains alternatives of any type, and its first entry is the nominal one.
  Alternatives suit a choice between models and sets of correlated parameters.

`build(θ)` constructs a model from a named tuple `θ` with one value per parameter. The model
is any value that the evaluated function accepts, such as the `lpi` of a [`Scenario`](@ref)
or [`drive_history`](@ref). The ensemble contains three kinds of members:

- The nominal member has every parameter at its nominal value.
- The one-at-a-time members move one parameter to its `low` and `high` values, or to each
  other alternative, with the other parameters at their nominal values.
- The `samples` random members move all parameters together in a Latin hypercube. A number
  lies below and above its nominal value with equal probability and is uniform on each side.
  Alternatives have equal probability.

[`ensemble_spread`](@ref) evaluates a function over the members, and `ensemble.models`
contains the models in the order nominal, one-at-a-time, and random. The parameters are
sampled independently, which overstates the spread of parameters that a calibration
correlates. Express such a correlation in `build`, or pass calibrated sets as alternatives.

```julia
linked = PicketLinkedBubble(bubble, fine_target, reference; pulses, window = (0.5, 1.5))
ranges = bubble_parameter_ranges(; radius = 2.875)
ensemble = ModelEnsemble(ranges; samples = 32) do θ
    (cbet, remake(linked; θ...))
end
r = ensemble_spread(ensemble) do lpi
    mode_departure(evaluate(remake(scenario; lpi), beams), reference_shape)
end
```
"""
struct ModelEnsemble
    parameters::NamedTuple
    values::Vector{NamedTuple}           # the parameter values of each member
    models::Vector{Any}                  # build(θ) of each member
    changed::Vector{Symbol}              # the parameter of each one-at-a-time member
end

Base.@nospecializeinfer function ModelEnsemble(@nospecialize(build), parameters::NamedTuple; samples::Integer = 0,
                                               rng = Random.Xoshiro(1))
    isempty(parameters) && throw(ArgumentError("parameters must contain at least one entry"))
    samples >= 0 || throw(ArgumentError("samples must not be negative"))
    foreach(_check_parameter, keys(parameters), parameters)
    names = keys(parameters)
    nominal = NamedTuple{names}(map(_nominal_value, values(parameters)))
    θs = NamedTuple[nominal]
    changed = Symbol[]
    for (name, p) in pairs(parameters), v in _other_values(p)
        push!(θs, merge(nominal, NamedTuple{(name,)}((v,))))
        push!(changed, name)
    end
    # One stratum of [0, 1] per sample and parameter, in an independent random order.
    u = [(randperm(rng, samples) .- rand(rng, samples)) ./ samples for _ in names]
    for k in 1:samples
        push!(θs, NamedTuple{names}(ntuple(i -> _sampled_value(parameters[i], u[i][k]), length(names))))
    end
    return ModelEnsemble(parameters, θs, Any[build(θ) for θ in θs], changed)
end

function _check_parameter(name, p)
    if p isa Tuple
        length(p) == 3 && all(x -> x isa Real, p) && p[1] <= p[2] <= p[3] ||
            throw(ArgumentError("parameter $name must be (low, nominal, high) in increasing order"))
    elseif p isa AbstractVector
        isempty(p) && throw(ArgumentError("parameter $name must have at least one alternative"))
    else
        throw(ArgumentError("parameter $name must be a tuple (low, nominal, high) or a vector of alternatives"))
    end
    return
end

_nominal_value(p::Tuple) = p[2]
_nominal_value(p::AbstractVector) = first(p)
_other_values(p::Tuple) = (p[1], p[3])
_other_values(p::AbstractVector) = p[2:end]
_sampled_value(p::Tuple, u) =
    u < 0.5 ? p[1] + 2u * (p[2] - p[1]) : p[2] + (2u - 1) * (p[3] - p[2])
_sampled_value(p::AbstractVector, u) = p[clamp(ceil(Int, u * length(p)), 1, length(p))]

function Base.show(io::IO, e::ModelEnsemble)
    n = length(e.changed)
    print(io, "ModelEnsemble(", join(keys(e.parameters), ", "), ": nominal, ", n, " one-at-a-time, and ",
          length(e.models) - n - 1, " random members)")
end

"""
    ensemble_spread(f, ensemble::ModelEnsemble) -> NamedTuple

Evaluates `f(model)` for every member of `ensemble` and summarizes the spread of the result.
`f` returns a number or a vector of numbers, for example an objective, a set of mode
amplitudes, or a drive history at fixed times. Returns
`(; nominal, effects, samples, lower, upper, std)`:

- `nominal` is the result of the nominal member.
- `effects` is a named tuple with one matrix per parameter. Its columns are the changes from
  `nominal` for the `low` and `high` values of a range, or for each other alternative.
- `samples` is a matrix with one column per random member.
- `lower` and `upper` are the extremes of each component over all members.
- `std` is the standard deviation over the random members, or `NaN` for fewer than two.

`nominal`, `lower`, `upper`, and `std` are vectors when `f` returns a vector and numbers
otherwise. The matrices have one row per component of the result.

The members are evaluated in sequence, because the evaluations use threads internally. An
objective for a design that must perform well over the ensemble can combine the members in
any way, such as the largest `f` over `ensemble.models`. The package sets no acceptance
criterion.
"""
Base.@nospecializeinfer function ensemble_spread(@nospecialize(f), e::ModelEnsemble)
    results = Any[f(m) for m in e.models]
    scalar = first(results) isa Real
    n = length(first(results))
    all(r -> length(r) == n, results) ||
        throw(ArgumentError("the function must return the same number of values for every model"))
    Y = Matrix{Float64}(undef, n, length(results))
    for (k, r) in enumerate(results)
        Y[:, k] .= r
    end
    nom = Y[:, 1]
    names = keys(e.parameters)
    effects = NamedTuple{names}(map(name -> Y[:, 1 .+ findall(==(name), e.changed)] .- nom, names))
    S = Y[:, length(e.changed)+2:end]
    m = size(S, 2)
    sd = m < 2 ? fill(NaN, n) : [(μ = sum(r) / m; sqrt(sum(x -> (x - μ)^2, r) / (m - 1))) for r in eachrow(S)]
    out(v) = scalar ? only(v) : v
    return (; nominal = out(nom), effects, samples = S, lower = out(vec(minimum(Y; dims = 2))),
            upper = out(vec(maximum(Y; dims = 2))), std = out(sd))
end

"""
    bubble_parameter_ranges(; radius = 2.875) -> NamedTuple

Uncertainty ranges `(low, nominal, high)` of the parameters of [`BubbleAbsorption`](@ref)
for a [`ModelEnsemble`](@ref). The names are keywords of [`remake`](@ref), and the nominal
values are the defaults for a wall of radius `radius` (mm) with the thin-plane bubble.

| Parameter | Low | Nominal | High | Source of the range |
|:--|--:|--:|--:|:--|
| `speed` (mm/ns) | 0.347 | 0.36 | 0.372 | statistical, Izumi 2021 Fig. 8a |
| `speed_exponent` | 0.15 | 0.2 | 0.30 | shot pairs of Izumi 2021, with Izumi 2023 below 0.2 |
| `opacity` | 0.07 | 0.111 | 0.158 | fit to Izumi 2021 Fig. 10a and bubble temperature |
| `azimuthal_width` (degrees) | 11 | 15 | 18 | beam phasing, Izumi 2023 |
| `collision_exponent` | −0.26 | −0.16 | −0.07 | one shot pair, Izumi 2018 |
| `stagnation` (mm) | 0.75 `radius` | 0.80 `radius` | 0.88 `radius` | engineering, and Chen 2020 |

The references are Izumi et al., Rev. Sci. Instrum. 89, 10K111 (2018), Phys. Plasmas 28,
022706 (2021), and Phys. Plasmas 30, 032706 (2023), and Chen et al., Phys. Plasmas 27,
022702 (2020). *Derived* in Briareus from the published data; no facility criterion sets
the ranges.

- **Opacity.** The upper limit includes the uncertainty of the bubble position and launch
  time in the calibration. The nominal value is fitted to a simulation, and the measured
  electron temperature of the gold bubble is about 1 keV above a simulated 2.7 keV
  (Swadling et al., arXiv:2501.10350). Inverse bremsstrahlung scales as ``T_e^{-3/2}``,
  which sets the lower limit.
- **Speed exponent and azimuthal width.** The phasing data constrain the two together. The
  width that reproduces the measured modulation of the bubble tip is about 13° at an
  exponent of 0.2, 18° at 0.3, and 20° at 0.36. Independent ranges therefore overstate the
  uncertainty of a design with an incomplete or uneven cone. To follow the data, let
  `build` shift the width by `45 * (θ.speed_exponent - 0.2)` degrees and sample only the
  remainder.
- **Azimuthal width.** This range applies only to a bubble with a finite `azimuthal_width`.
  Remove the entry for an axisymmetric bubble, for example with `Base.structdiff`.

The ranges describe the model on the calibration platform. They exclude the picket fluence
ratio of a design and the terms that the model omits.
"""
function bubble_parameter_ranges(; radius::Real = _BASECAMP.radius)
    radius > 0 || throw(ArgumentError("radius must be positive"))
    R = Float64(radius)
    return (; speed = (0.347, _BUBBLE_SPEED, 0.372),
            speed_exponent = (0.15, _BUBBLE_SPEED_EXPONENT, 0.30),
            opacity = (0.07, _BUBBLE_OPACITY, 0.158),
            azimuthal_width = (11.0, 15.0, 18.0),
            collision_exponent = (-0.26, _BUBBLE_COLLISION_EXPONENT, -0.07),
            stagnation = (0.75R, 0.80R, 0.88R))
end
