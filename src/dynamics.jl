# This file models moving targets, whose geometry changes through the pulse and is solved
# on keyframes.

"""
    WallMotion(; speed = 0.185, start = 0.8, saturation = 0.45, knee = 0.05)

Inward motion of the radiating wall of a hohlraum. The wall cylinder lies at radius
`R₀ - d(t)` (mm, ns), where `R₀` is the initial wall radius and the displacement

    d(t) = stagnate(speed · max(0, t − start), saturation, knee)

is ballistic from `start` and stops smoothly at `saturation`. It follows the straight
line up to `saturation − knee`, then approaches `saturation` as
`saturation − knee · exp(−(x − saturation + knee)/knee)`, which is C¹ at the knee and
has the form of [`bubble_depth`](@ref). With `saturation = Inf` the wall keeps moving at
`speed`.

The radius stands for that of the LLNL dynamic view-factor model (Young et al., PoP 27,
082702, 2020), which is the average of the laser-absorption and x-ray-emission surfaces
of a 2D HYDRA simulation, as a single cylinder. The defaults are *fitted* to the hohlraum
radius of that model for N170827 (Young Fig. 3a, digitized as
[`young2020_radii`](@ref Briareus.Benchmarks.young2020_radii)). The wall starts moving at the end of the picket, 0.8 ns
after the turn-on (fit 0.78, range 0.68–0.85). It moves in at 0.185 mm/ns
(0.175–0.195) and stops 0.45 mm in (0.445–0.455, ±0.03 reading), where it stays through
the peak. `start` is therefore the turn-on of the outer cones plus 0.8 ns, and the
default assumes a turn-on at 0. For HYBRID-E (N221204) the HYDRA laser-absorption edge
of the wall at the waist is 0.38 ± 0.04 mm in at 6 ns (PRE 109, 025204 Fig. 1a, digitized
as [`pre109_fig1a_wall`](@ref Briareus.Benchmarks.pre109_fig1a_wall)). The emission surface lies outside it, so this value is
an upper bound on the `saturation` of that platform. Chen et al. 2020 (G-LEH) observed
the emitting wall 0.5 mm in by 5.5 ns at 0.3 mg/cc and 0.4 mm in at 0.45 mg/cc.

The defaults describe the drive, and they do not reproduce measured pointing changes. With
fixed aims, the motion shifts the outer spots toward the entrance holes, where the P2 of
their flux on the capsule depends little on their height. At the full displacement, moving
the outer cones by 0.1 mm changes the hot-spot P2 by at most about 2 µm for the published
aims of a 6.2 mm hohlraum, whereas Berzak Hopkins et al. (LLNL-CONF-753728) report about
5 µm. The `emission_exponent` of a [`Material`](@ref) recovers part of the response. When a
result depends on the outer pointing, vary both over the ranges of
[`wall_parameter_ranges`](@ref).

[`remake`](@ref)`(motion; speed, start, saturation, knee, fraction)` replaces the given
fields. `fraction` multiplies the displacement at every time, and a `fraction` of 0 is a
fixed wall.
"""
struct WallMotion
    speed::Float64
    start::Float64
    saturation::Float64
    knee::Float64
    function WallMotion(speed, start, saturation = Inf, knee = 0.05)
        speed >= 0 || throw(ArgumentError("speed must not be negative"))
        knee > 0 && saturation > knee || throw(ArgumentError("need saturation > knee > 0"))
        return new(Float64(speed), Float64(start), Float64(saturation), Float64(knee))
    end
end
WallMotion(; speed::Real = 0.185, start::Real = 0.8, saturation::Real = 0.45,
           knee::Real = 0.05) = WallMotion(speed, start, saturation, knee)

function remake(w::WallMotion; speed::Real = w.speed, start::Real = w.start, saturation::Real = w.saturation,
                knee::Real = w.knee, fraction::Real = 1.0)
    0 <= fraction < Inf || throw(ArgumentError("fraction must be finite and not negative, got $fraction"))
    # Scaling the three lengths scales the displacement exactly. A fixed wall has zero speed,
    # because the saturation must be positive.
    fraction == 0 && return WallMotion(0.0, start, saturation, knee)
    return WallMotion(fraction * speed, start, fraction * saturation, fraction * knee)
end

"""
    wall_parameter_ranges() -> NamedTuple

Uncertainty ranges `(low, nominal, high)` of the radiating hohlraum wall for a
[`ModelEnsemble`](@ref). `wall_fraction` is the `fraction` of [`remake`](@ref) for a
[`WallMotion`](@ref), and `emission_exponent` is the keyword of [`Material`](@ref).

| Parameter | Low | Nominal | High | Source of the range |
|:--|--:|--:|--:|:--|
| `wall_fraction` | 0 | 0.5 | 1 | engineering, from a fixed wall to the fitted `WallMotion` |
| `emission_exponent` | 0 | 0.6 | 1 | engineering, from isotropic to Lambertian emission |

- **Wall fraction.** The measured and simulated displacement of the wall corresponds to a
  fraction near 1. As a displaced cylinder, however, the wall reduces the response of the hot-spot
  P2 to 0.1 mm of the outer pointing by 6 to 7 µm. The response then agrees with the 5 µm of Berzak
  Hopkins et al. (LLNL-CONF-753728) only for one of two plausible sets of aims. The fixed wall
  agrees with the other set and is the opposite limit. The frustum shots of Baker et al., Phys.
  Plasmas 30, 092708 (2023), agree better with a fraction of 1 than with a fixed wall in the
  responses to the pointing and cone fraction. In the cylinders of Baker et al., Phys. Rev. Lett.
  121, 135001 (2018), the response to the cone fraction agrees best with a fixed wall, and the
  absolute P2 requires a fraction between 0.5 and 1. The range therefore represents an error in
  the form of the model, and the nominal value is its center.
- **Emission exponent.** Planar gold is "neither isotropic nor Lambertian" at 351 nm (Shang et
  al., OSTI 1243037), and no published value was found for a hohlraum. Three NIF shots with
  measured heights of the outer spots (Pak et al., OSTI 1378553) agree best with a value near
  0.6, with an uncertainty that includes both limits. The nominal value differs from the
  default of `Material`, which is Lambertian.

A wall parameter changes the target, so `build` returns a [`Scenario`](@ref) instead of a
laser–plasma model. Give the bubble the same motion, because its footprint is on the wall. The
wall albedo at `time` is from [`uniform_drive_history`](@ref) for the laser power `power(t)`:

```julia
h = uniform_drive_history(hohlraum(radius = 2.875, wall = nif_gold()), power, 0.02:0.02:time)
ranges = (; bubble_parameter_ranges(; radius = 2.875)..., wall_parameter_ranges()...)
ensemble = ModelEnsemble(ranges; samples = 16) do θ
    wall = remake(WallMotion(start = 1.05); fraction = θ.wall_fraction)
    material = gold(; albedo = last(h.wall_albedo), emission_exponent = θ.emission_exponent)
    target = moving_hohlraum(wall; radius = 2.875, wall = material, h = 0.4)(time)
    lpi = remake(bubble; wall, θ.speed, θ.speed_exponent, θ.opacity, θ.stagnation)
    Scenario(target, beams; observe = :capsule, time, lpi)
end
r = ensemble_spread(ensemble) do scenario
    flux_moments(evaluate(scenario, moved)) .- flux_moments(evaluate(scenario, beams))
end
```

Each member constructs view factors and a deposition operator, which requires a few seconds
on a desktop for a mesh of 3,000 elements. The ranges exclude the uncertainty of the aims,
which has a comparable effect on the response to a pointing change.
"""
wall_parameter_ranges() = (; wall_fraction = (0.0, 0.5, 1.0), emission_exponent = (0.0, 0.6, 1.0))

"Wall displacement (mm) of `w` at time `t` (ns): ballistic, then stopping at `saturation`."
wall_displacement(w::WallMotion, t) =
    _stagnate(w.speed * max(zero(t), t - w.start), w.saturation, w.knee)

"Wall radius (mm) at time `t` (ns) of a wall that starts at radius `R0`."
wall_radius(w::WallMotion, R0, t) = R0 - wall_displacement(w, t)

"""
    moving_hohlraum(motion::WallMotion; radius = 2.875, kwargs...) -> (τ -> Target)

The `hohlraum(; radius, kwargs...)` at time `τ` with its wall moved in by `motion`. The
cylinder has radius `wall_radius(motion, radius, τ)`. The caps stay in their planes and
the entrance holes keep their radius, so the annuli of the caps shrink with the wall.
Rounded corners follow the wall, and the capsule stays in place. The mesh counts are
those of the initial radius (from `h` when given), so every time has the same elements,
as [`Keyframes`](@ref) requires.

`capsule_shrink` shrinks the capsule mesh itself to `R₀ R/R₀` at `τ`, with the mesh
counts of the initial radius (the frequency of the `:compact` mesh, or the lat-long
counts). It is `nothing`, a [`RadiusSchedule`](@ref), a `(times, R/R₀)` table (linear and
held at its ends), or a function `τ -> R/R₀`. The flux is then evaluated on the
shrinking sphere instead of the initial one. The albedo of the capsule should then not
shrink it again, so a `CapsuleAlbedo` is given without a `radius`.
"""
function moving_hohlraum(motion::WallMotion; radius::Real = 2.875, length::Real = 9.4,
                         leh_radius::Real = 1.55, h = nothing, corner_radius::Real = 0.0,
                         nz::Integer = 36, nphi::Integer = 48, nr_cap::Integer = 6,
                         nr_leh::Integer = 4, nr_corner = nothing, capsule_shrink = nothing,
                         kwargs...)
    grid = _hohlraum_grid(; length, radius, leh_radius, h, rc = Float64(corner_radius),
                          nz, nphi, nr_cap, nr_leh, nr_corner)
    capsule_shrink === nothing &&
        return τ -> hohlraum(; radius = wall_radius(motion, radius, τ), length, leh_radius,
                             corner_radius, grid..., kwargs...)
    kw = Dict{Symbol,Any}(kwargs)
    R0 = Float64(get(kw, :capsule_radius, 0.9))
    R0 > 0 || throw(ArgumentError("capsule_shrink needs a capsule"))
    shrink = _radius_schedule(capsule_shrink)
    hc = get(kw, :capsule_h, nothing)
    if _sym(get(kw, :capsule_mesh, :compact)) === :compact
        # the initial frequency n, which the size R atan(2)/(n − ½) at R gives again
        n = icosphere_frequency(R0, something(hc, π * R0 / get(kw, :capsule_ntheta, 24)))
        size_at = R -> R * atan(2.0) / (n - 0.5)
        delete!(kw, :capsule_h)
    else
        counts = hc === nothing ? (;) : capsule_counts(R0, hc)
        size_at = R -> nothing
        merge!(kw, Dict(pairs(counts)))
        delete!(kw, :capsule_h)
    end
    delete!(kw, :capsule_radius)
    return function (τ)
        R = R0 * _radius_fraction(shrink, τ)
        hohlraum(; radius = wall_radius(motion, radius, τ), length, leh_radius, corner_radius,
                 grid..., capsule_radius = R, capsule_h = size_at(R), kw...)
    end
end

"""
    Keyframes(build, times, beams; closed = nothing, keep = 2, deposition_kw = (;),
              viewfactor_kw = (;))

A target that changes through the pulse. `build(τ)` makes its `Target` at time `τ`
(ns), with the same elements at every time (e.g. [`moving_hohlraum`](@ref)). The view
factors and the deposition operator of `beams` are computed at the keyframe `times`.
Between two keyframes, [`model_at`](@ref) interpolates the exchange matrix `Aᵢ Fᵢⱼ`
linearly in time and divides by the areas of `build(τ)`, which preserves reciprocity.
It rebalances the matrix when `closed` is set. By default `closed` is the declaration
of the target, and it may be `true`, `false` or cavities of the elements of
`build(times[1])`, as in `RadiationModel`. Deposition between keyframes uses an operator
built at that time ([`deposition_at`](@ref)). Before the first keyframe and after the
last, the nearest keyframe is used. The error against rebuilding at every time falls as
the square of the spacing. On a NIF hohlraum whose wall moves at 0.1 mm/ns, keyframes
2, 1 and 0.5 ns apart keep P2/P0 within 0.035, 0.012 and 0.009 percentage points.

Keyframes are built when first needed, and only the `keep` most recently used keyframes
are held, since the view factors of a fine hohlraum take over 1 GB each. A keyframe stores
its model and, after a call of [`deposition_at`](@ref) at its time, its deposition
operator. The operator of 192 beams on a NIF hohlraum of 3,600 elements takes about
0.15 GB. A history advances forward in time, so each keyframe is built once, and a
released keyframe is rebuilt if it is needed again.

`drive_history(kf, beams_at, times; ...)` runs a drive history on the moving target.
"""
struct Keyframes{B}
    build::B
    time::Vector{Float64}
    beams::Vector{Beam{Float64}}
    closed::Union{Nothing,Vector{Vector{Int}}}     # the cavities balanced (`_cavities`)
    keep::Int
    deposition_kw::Any
    viewfactor_kw::Any
    reference::Target                              # build(time[1]), which fixes the elements
    models::Dict{Int,RadiationModel}
    used::Vector{Int}                              # keyframes, most recently used first
    ops::Dict{Int,DepositionOperator}              # of keyframes in `used`, built on first use
    between::Base.RefValue{Union{Nothing,Tuple{Float64,RadiationModel}}}          # (τ, model) last interpolated
    between_op::Base.RefValue{Union{Nothing,Tuple{Float64,DepositionOperator}}}   # (τ, operator) last built between keyframes
    lock::ReentrantLock
end

function Keyframes(build, times, beams::AbstractVector{<:Beam}; closed = nothing,
                   keep::Integer = 2, deposition_kw = (;), viewfactor_kw = (;))
    ts = collect(Float64, times)
    isempty(ts) && throw(ArgumentError("need at least one keyframe"))
    issorted(ts) && allunique(ts) || throw(ArgumentError("keyframe times must increase"))
    keep >= 2 || throw(ArgumentError("keep at least two keyframes"))
    ref = build(ts[1])
    return Keyframes(build, ts, collect(Beam{Float64}, beams), _cavities(ref, something(closed, ref.closed)), Int(keep),
                     deposition_kw, viewfactor_kw, ref, Dict{Int,RadiationModel}(), Int[],
                     Dict{Int,DepositionOperator}(), Ref{Union{Nothing,Tuple{Float64,RadiationModel}}}(nothing),
                     Ref{Union{Nothing,Tuple{Float64,DepositionOperator}}}(nothing),
                     ReentrantLock())
end

function Base.show(io::IO, kf::Keyframes)
    print(io, "Keyframes(", length(kf.time), " times from ", kf.time[1], " to ", kf.time[end],
          " ns, ", nelements(kf.reference), " elements)")
end

# Checks that a target has the elements of the reference, with the same components and
# element ranges.
function _check_elements(kf::Keyframes, t::Target, τ)
    r = kf.reference
    nelements(t) == nelements(r) && t.comp_elems == r.comp_elems &&
        [c.name for c in t.components] == [c.name for c in r.components] ||
        throw(ArgumentError("the target at t = $τ ns has other elements than at $(kf.time[1]) ns"))
    return t
end

# Returns the model of keyframe k, built on first use. The keyframes beyond the `keep`
# most recently used release their models and deposition operators.
function _keyframe(kf::Keyframes, k::Int)
    lock(kf.lock) do
        m = get(kf.models, k, nothing)
        if m === nothing
            τ = kf.time[k]
            t = k == 1 ? kf.reference : _check_elements(kf, kf.build(τ), τ)
            m = RadiationModel(t; closed = something(kf.closed, false), kf.viewfactor_kw...)
            kf.models[k] = m
        end
        filter!(!=(k), kf.used)
        pushfirst!(kf.used, k)
        while length(kf.used) > kf.keep
            j = pop!(kf.used)
            delete!(kf.models, j)
            delete!(kf.ops, j)
        end
        return m
    end
end

# Returns the deposition operator of keyframe k, built on first use on the target of its
# model.
function _keyframe_op(kf::Keyframes, k::Int)
    lock(kf.lock) do
        t = _keyframe(kf, k).target
        get!(() -> DepositionOperator(t, kf.beams; kf.deposition_kw...), kf.ops, k)
    end
end

# Returns the keyframes that bracket τ and the weight of the later one.
function _bracket(ts::Vector{Float64}, τ)
    τ <= ts[1] && return 1, 1, 0.0
    τ >= ts[end] && return length(ts), length(ts), 0.0
    k = searchsortedlast(ts, τ)
    w = (τ - ts[k]) / (ts[k+1] - ts[k])
    return k, k + 1, w
end

# Returns the exchange factors (1 - w) A₀F₀ + w A₁F₁ over the areas A, in the storage of
# F₀. The function is a barrier, since the matrix type of the keyframe models is known
# only at run time.
function _interpolate_exchange(F0, F1, A0, A1, A, w)
    F = similar(F0)
    Threads.@threads for j in axes(F, 2)
        @inbounds for i in axes(F, 1)
            F[i, j] = ((1 - w) * A0[i] * F0[i, j] + w * A1[i] * F1[i, j]) / A[i]
        end
    end
    return F
end

"""
    model_at(kf::Keyframes, τ) -> RadiationModel

The radiation model of the moving target at time `τ`. It is the model of a keyframe, or
between two keyframes the target `build(τ)` with interpolated exchange factors (see
[`Keyframes`](@ref)). The last interpolated model is kept, so repeated calls at one time
build it once.
"""
function model_at(kf::Keyframes, τ::Real)
    k0, k1, w = _bracket(kf.time, τ)
    w == 0 && return _keyframe(kf, k0)
    lock(kf.lock) do
        b = kf.between[]
        b !== nothing && b[1] == τ && return b[2]
        m0 = _keyframe(kf, k0)
        m1 = _keyframe(kf, k1)
        t = _check_elements(kf, kf.build(τ), τ)
        A0, A1, A = m0.target.elem_area, m1.target.elem_area, t.elem_area
        F = _interpolate_exchange(m0.F, m1.F, A0, A1, A, w)
        kf.closed === nothing || enforce_closure!(F, A; cavities = kf.closed)
        m = RadiationModel(t, F; solver = m0.iterative ? :iterative : :direct)
        kf.between[] = (Float64(τ), m)
        return m
    end
end

"""
    deposition_at(kf::Keyframes, τ) -> DepositionOperator

The deposition operator of the beams of the keyframes on the moving target at time `τ`.
It is the operator of a keyframe, held as long as the keyframe (see [`Keyframes`](@ref)),
or between two keyframes an operator built on `build(τ)`, of which only the last is
kept. Unlike the view factors, it is not interpolated. An
operator costs a tenth of the view factors, and interpolating depositions blurs
footprints that slide with the wall. On a NIF hohlraum at 0.1 mm/ns with six keyframes,
interpolation put P2/P0 off by 0.24 points, against 0.035 for the rebuilt operators.
"""
function deposition_at(kf::Keyframes, τ::Real)
    k0, _, w = _bracket(kf.time, τ)
    w == 0 && return _keyframe_op(kf, k0)
    lock(kf.lock) do
        b = kf.between_op[]
        b !== nothing && b[1] == τ && return b[2]
        op = DepositionOperator(model_at(kf, τ).target, kf.beams; kf.deposition_kw...)
        kf.between_op[] = (Float64(τ), op)
        return op
    end
end

"""
    deposit(kf::Keyframes, beams, τ) -> Deposition

Laser deposition of `beams` (on the ports of the keyframes, in order) on the moving
target at time `τ`, with [`deposition_at`](@ref).
"""
deposit(kf::Keyframes, beams, τ::Real) = deposit(deposition_at(kf, τ), beams)

"""
    drive_history(kf::Keyframes, beams_at, times; kwargs...) -> NamedTuple

[`drive_history`](@ref) on a moving target: each time is solved on `model_at(kf, τ)`
with the deposition `deposit(kf, beams_at(τ), τ)`. Keywords and results are those of the
fixed-target history, and areas, moments and spherical harmonics are taken on the target
of each time.
"""
drive_history(kf::Keyframes, beams_at, times; kwargs...) =
    _drive_history(kf.reference, τ -> model_at(kf, τ), τ -> deposition_at(kf, τ),
                   beams_at, times; kwargs...)
