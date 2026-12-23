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
    InnerLossError(model, shift; inner = (:inner23, :inner30)) -> InnerLossError

A [`LaserPlasmaModel`](@ref) that applies `model` with an error in the computed inner-beam
loss. `model` is an absorption model or a tuple of absorption models, such as
[`BubbleAbsorption`](@ref) or `(bubble, AblatorAbsorption(plasma))`. The error represents
physics that the form of the model omits and that the parameter ranges of a
[`ModelEnsemble`](@ref) do not cover.

For each beam of the `inner` groups with the transmission ``T`` under `model`, the
transmission becomes ``T'``, with

    log(T' / (1 − T')) = log(T / (1 − T)) + shift.

A positive `shift` therefore reduces the loss. The transmission always remains between 0 and
1, and a beam that loses no power is unchanged. The changes that `model` makes to the power
of the other beams scale with the total inner loss of their hemisphere. Light that a bubble
transfers to the outer beams is therefore conserved, and light that the ablator plasma
absorbs is not. The aims of the beams and the ridge stop of the bubble are those of `model`.

Place cross-beam transfer before this model and not inside it, because an inner beam that
gains power has no loss:

```julia
ranges = (; bubble_parameter_ranges(; radius = 3.2)..., loss_shift = (-1.4, 0.0, 1.4))
ensemble = ModelEnsemble(ranges; samples = 32) do θ
    linked = remake(bubble; Base.structdiff(θ, (; loss_shift = nothing))...)
    (cbet, InnerLossError(linked, θ.loss_shift))
end
```

The range of `shift` is *derived* in Briareus from the hot-spot ``P_2`` of six NIF gas-filled
capsules relative to a seventh (Izumi et al., Phys. Plasmas 28, 022706 (2021)). For each shot,
one value of `shift` reproduces the measurement. The half-width belongs to a uniform
distribution with the rms of the six values. The recommended range is wider, because the aims
of these shots are inferred from a published wall intensity. Outer aims 0.1 to 0.25 mm nearer
to the entrance holes increase the two half-widths to 1.45 and 0.65.

| Model | Rms shift | Half-width | Range |
|:--|--:|--:|--:|
| [`BubbleAbsorption`](@ref) | 0.70 | 1.21 | ±1.4 |
| [`BubbleAbsorption`](@ref) and [`AblatorAbsorption`](@ref) | 0.32 | 0.55 | ±0.65 |

- **Changes from a reference.** The measurements are changes from a shot with a known shape.
  To predict such a change, evaluate the reference with a `shift` of zero.
- **Other hohlraums.** Both ranges contain the changes among five gas-filled capsules in a
  6.2 mm hohlraum (Berzak Hopkins, LLNL-CONF-753728, 2018), which are not part of the
  calibration. The range with the ablator plasma applies only to changes within one hohlraum
  size. It does not contain the time-averaged ``P_2`` of NIF shot N221204, which has
  a larger hohlraum, and the range of the bubble model does.
- **Times with little loss.** The error is small when the inner beams lose little or almost
  all of their power. It does not represent errors in the foot of the pulse or errors of the
  wall and cross-beam transfer models.
- **Accuracy.** Six values determine an rms to about 30%. The six shifts also include the
  parameter uncertainty, so an ensemble that varies both overstates the spread slightly.

`shift` and the beams accept ForwardDiff dual numbers, and [`remake`](@ref) replaces `model`,
`shift`, or `inner`.
"""
struct InnerLossError{M,S<:Real} <: LaserPlasmaModel
    model::M
    shift::S
    inner::Vector{Symbol}
end
InnerLossError(model, shift::Real; inner = (:inner23, :inner30)) =
    InnerLossError(model, float(shift), collect(Symbol, _symbols(inner)))

remake(m::InnerLossError; model = m.model, shift = m.shift, inner = m.inner) = InnerLossError(model, shift; inner)

Base.show(io::IO, m::InnerLossError) =
    print(io, "InnerLossError(", m.model, ", ", ForwardDiff.value(m.shift), ")")

function apply_lpi(m::InnerLossError, beams::AbstractVector{<:Beam}, time = 0.0)
    out = apply_lpi(m.model, beams, time)
    odds = expm1(m.shift)
    T = promote_type(typeof(odds), typeof(zero(first(beams).power) + first(out).power))
    more = zeros(T, length(beams))                           # increase of each transmitted power
    lost, less = zeros(T, 2), zeros(T, 2)                    # inner loss and its decrease by hemisphere
    for (i, (b, o)) in enumerate(zip(beams, out))
        b.group in m.inner && ForwardDiff.value(b.power) > 0 || continue
        loss = 1 - o.power / b.power
        ForwardDiff.value(loss) > -1e-9 ||
            throw(ArgumentError("InnerLossError requires absorption models, but beam $(b.name) gains power"))
        more[i] = o.power * loss * odds / (1 + odds * (o.power / b.power))
        h = _hemisphere(b) == 1 ? 1 : 2
        lost[h] += b.power * loss
        less[h] += more[i]
    end
    for (i, (b, o)) in enumerate(zip(beams, out))
        h = _hemisphere(b) == 1 ? 1 : 2
        b.group in m.inner || ForwardDiff.value(lost[h]) <= 0 ||
            (more[i] = -(o.power - b.power) * less[h] / lost[h])
    end
    return [remake(o; power = o.power + Δ) for (o, Δ) in zip(out, more)]
end

# The ridge stop and the other parts of the protocol belong to the enclosed model.
_deposits(m::InnerLossError) = _deposits(m.model)
_lpi_deposit(m::InnerLossError, op, beams, time, split) = _lpi_deposit(m.model, op, beams, time, split)
_operator_beams(m::InnerLossError, beams, time) = _operator_beams(m.model, beams, time)
_add_off_operator(m::InnerLossError, op, beams, time, dep) = _add_off_operator(m.model, op, beams, time, dep)
_resolve_lpi(m::InnerLossError, beams) = InnerLossError(_resolve_lpi(m.model, beams), m.shift, m.inner)
_cone_averaged(m::InnerLossError) = _cone_averaged(m.model)
_ridge_split(m::InnerLossError, op, b, time) = _ridge_split(m.model, op, b, time)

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
ratio of a design and the terms that the model omits, which [`InnerLossError`](@ref)
represents.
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
