# This file models inner-beam absorption in the wall bubble. The laser–plasma model moves
# part of the power of the inner cones to the footprint of the outer cones as the Au
# bubble grows into their path.
#
# The model follows Izumi et al., Phys. Plasmas 28, 022706 (2021), Eqs. 3 and 6, with the
# clipping computed from the Briareus beams instead of an annulus. See
# `reference/research-notes.md`, "Inner-beam bubble absorption".

# Calibration (research notes, "Hohlraum dynamics calibrated to published data
# (2026-10-24)"). The tip speed and launch are fitted to Izumi 2021 Fig. 8a (28 measured
# points, seven shots, `izumi2021_bubble()`). The opacity is fitted to the HYDRA absorbed
# fraction of Fig. 10a (`izumi2021_absorption()`) on the basecamp geometry with the
# bubble at z = ±3 mm.
const _BUBBLE_SPEED = 0.36      # mm/ns at 0.3 mg/cc and the basecamp picket (0.347–0.372)
const _BUBBLE_DELAY = 0.25      # ns after the outer turn-on (0.07–0.42)
const _BUBBLE_OPACITY = 0.111   # τ_b (0.100–0.124 statistical; 0.085–0.158 with the plane and launch)
const _BUBBLE_Q = 1.8           # ρ_bub² ∝ (S ρ₀)², S ∝ ρ₀^-0.1 (Izumi 2021 Eq. 7)

# Basecamp geometry of Izumi 2018/2021: hohlraum and capsule outer radius (mm), and the
# ablator–wall collision 5.5 ns after the outer turn-on (inner spots separate at 5.8 ns).
const _BASECAMP = (radius = 2.875, capsule = 0.908, collision = 5.5)

"""
    BubbleAbsorption(; radius, turn_on = 0.0, fill = 0.3, picket_ratio = 1.0, kwargs...)

Inner-beam absorption in the wall bubble (a [`LaserPlasmaModel`](@ref)). The picket of
the outer cones launches a bubble of wall plasma from the wall under their footprint.
Its tip has moved

    x_bal(t) = v_b · max(0, t − t_L),   t_L = turn_on + delay,
    v_b = speed · E^0.2 · (fill / 0.3)^-0.2

in from the initial wall `radius` R (mm, ns) while it is ballistic. E = `picket_ratio`
is the picket fluence of the outer cones over that of the calibration platform, the HDC
basecamp of Izumi 2021, and is dimensionless. `fill` is the gas fill in mg/cc. E is set
by hand by default. [`picket_ratio`](@ref) computes it from the picket fluence of a
pointing on the wall ([`picket_fluence`](@ref)), for `remake(m; picket_ratio)`, and
[`PicketLinkedBubble`](@ref) computes it for the beams of every evaluation; both are
opt-in. The tip stagnates smoothly at the depth `stagnation` ``x_{max}``
([`bubble_depth`](@ref)). It is ballistic up to ``x_{max} - w`` (w = `stagnation_width`),
then at ``x_{max} - w e^{-(x_{bal} - x_{max} + w)/w}``. In the plane `z_b` of the outer
footprint, at the axial position where the beam axes of the footprint cones reach the
wall, the bubble fills the annulus from R in to radius R − ``x_{bub}``. Each inner beam
loses

    absorbed = f · (1 − T_b),
    T_b = exp(−τ_b (fill/0.3)^q (x_bub/x_ref)^p (R/(R − x_bub))²),

where `f` is the fraction of its power crossing `z_b` inside the bubble and `T_b` the
transmission of the bubble. `f` is computed from the beam itself, with its best-focus
spot carried along its `ncone` f-cone directions, as in the deposition. `T_b` uses the
`opacity` ``τ_b``, the exponent q = `density_exponent` of the fill density and the
exponent p = `depth_exponent` of the depth. The absorbed power is conducted to the wall
under the outer footprint (Ralph et al. 2018). It is shared equally by the `footprint`
beams in the hemisphere of the inner beam, those whose port is on the same side, so it
is deposited where those beams land (or by azimuth, below). Beam powers are conserved, since the model moves
power between beams and loses none. The fraction of the footprint beams that misses the
wall, a few 1e-4 through the entrance holes, applies to the moved power as well.

**Ridge stop.** After the ablator–wall collision at `collision` ``t_c``, the inner power
that leaves the bubble stops at the stagnation ridge, at radius `ridge`·R about the axis
(Izumi 2023), and does not reach the wall. A fraction g(t) of it
([`ridge_fraction`](@ref), rising over ±`ridge_rise` ns about ``t_c``) is deposited by
[`lpi_deposit`](@ref) on an axisymmetric band of the `ridge_components` (the hohlraum
wall). The band is centered on the height where the beam axis crosses that radius,
Gaussian in z with rms `ridge_width` (mm), and area-weighted. The heated ridge radiates
at the conversion of the wall, from the wall just outside it. The rest of the beam power
is deposited as usual. Power is conserved, and the ridge power is booked to the
`per_beam` of the beam. The ridge stop acts only where the deposition goes through
`lpi_deposit`: in [`drive_history`](@ref), in `Scenario` evaluations, in the beam-error
sensitivities ([`mode_sensitivity`](@ref) and the rest of `uncertainty.jl`) and in
[`influence_matrix`](@ref).

**Azimuthal localization.** By default (`azimuthal_width = Inf`) the bubble is
axisymmetric: one depth, the absorbed power shared equally by the footprint beams of the
hemisphere, and a ridge band around the whole wall. With a finite `azimuthal_width`
``σ_φ`` (degrees), each footprint beam has a Gaussian kernel of rms ``σ_φ`` in the azimuth
φ about the hohlraum axis, centered where its axis reaches the wall, and the three steps
follow φ:
- The depth: the local picket ratio is E e(φ), with e(φ) the picket-weighted sum of the
  kernels of the footprint beams of the hemisphere over its mean in φ. The tip is at
  ``v_b e(φ)^{0.2} \\max(0, t - t_L)`` before the stagnation, and ``T_b`` follows the local
  depth. A sector without footprint beams, such as the gap of a set of missing outer quads,
  grows a shallower bubble.
- The clipping: each spot point of an inner beam is clipped by the bubble at its azimuth
  and loses 1 − ``T_b`` there.
- The transfer: the power absorbed at φ goes to the footprint beams of the hemisphere in
  proportion to their kernels at φ.
- The ridge band is also Gaussian in φ, of rms ``σ_φ``, about the azimuth where the beam
  axis crosses the ridge radius.
The weight of a footprint beam in e(φ) is its picket power, from `picket` (a `Dict` of
beam name to power, TW) or 1 for every footprint beam present (`picket = nothing`), so
that a gap of missing quads counts and per-beam picket powers do not. The powers of the
beams at the time of the call do not enter: the bubble grows from the picket, while the
beams of a later call carry the pulse of that time, after any CBET before the bubble in
`lpi`, which exchanges power between the quads of a cone at the peak.
The localization adds no fitted parameter: no 3D bubble data
constrain ``σ_φ``, so it is meant as a bracket (quad-local at 15°, laterally spread at
45°) and not as a fit. As ``σ_φ`` grows the model tends to the axisymmetric one. On a
symmetric NIF pointing, ``σ_φ`` = 15° changes the mean absorbed fraction of the inner
beams by less than 10⁻³, so the calibration of `opacity` carries over. The depth, the
clipping radius and ``T_b`` are tabulated on 1° bins of φ and interpolated linearly.

The edge of the bubble is smoothed over `edge` (mm, a logistic step), which keeps `f`
smooth in time, in the bubble depth and in the pointing of the beams. Everything is
generic in the number type. `speed`, `opacity`, `stagnation`, `collision` and
`picket_ratio`, and the beams, can carry ForwardDiff duals ([`remake`](@ref)), so the
model can be used in [`drive_history`](@ref)`(...; lpi)`, `Scenario(...; lpi)` and
calibrations. The model composes with CBET as `lpi = (cbet, bubble)`. The transfer acts
first, and the bubble then takes its share of the power in the inner beams.

**Keywords**, by role (defaults in parentheses):
- Shot and geometry: `radius` R (required, the initial wall radius in mm), `turn_on`
  (0.0; the turn-on of the outer cones, ns), `fill` (0.3 mg/cc), `picket_ratio` E (1.0),
  `capsule_radius` ``r_{cap}`` (0.908 mm), `inner` (`(:inner23, :inner30)`) and
  `footprint` (`(:outer44, :outer50)`), the beam groups that lose and receive the power;
  `wall` (`nothing`), a [`WallMotion`](@ref) that moves the footprint plane with the
  radiating wall. The axes of the outer beams reach the moved wall nearer the entrance
  hole. The bubble tip, the density factor R/(R − ``x_{bub}``) and the ridge stay on the
  initial wall radius in either case: every radius of the model is a laboratory radius
  about the hohlraum axis. The tip positions of Izumi 2021 and the ridge radius of Izumi
  2023 were measured from the initial wall of hohlraums whose walls moved, so the fitted
  `speed`, `opacity` and `ridge` already contain that motion, and a tip measured from
  the moved wall would count it twice. `footprint_z` (`nothing`) fixes |``z_b``| instead.
- Calibration: `speed` (0.36 mm/ns), `delay` (0.25 ns), `opacity` ``τ_b`` (0.111),
  `density_exponent` q (1.8), `depth_exponent` p (0.5) and its reference depth `x_ref`
  (1.0 mm).
- Tip stagnation: `stagnation` (0.80 R) and `stagnation_width` (0.08 R), both defaulting
  to fractions of `radius`; with `stagnation = Inf` the tip stays ballistic.
- Ridge sub-model: `collision` ``t_c`` (derived from the other keywords, below;
  `collision = Inf` turns the ridge stop off), `ridge` (0.73), `ridge_width` (0.5 mm),
  `ridge_rise` (0.2 ns), `ridge_components` (`(:wall,)`).
- Localization: `azimuthal_width` ``σ_φ`` (Inf, degrees; above), and `picket`
  (`nothing`), the picket power of each footprint beam by name for the depth.
- Numerics: `edge` (0.05 mm); spot points, `nr` (12) equal-power radii by `nangle` (24)
  angles per f-cone direction, over `ncone` (13) directions.

Defaults (the data are [`izumi2021_bubble`](@ref Briareus.Benchmarks.izumi2021_bubble) and [`izumi2021_absorption`](@ref Briareus.Benchmarks.izumi2021_absorption)):
- `speed` 0.36 mm/ns at 0.3 mg/cc and the basecamp picket, ∝ E^0.2 ρ₀^-0.2, and
  `delay` 0.25 ns after the outer turn-on are *fitted* to the 28 measured tip positions
  of Izumi et al., PoP 28, 022706 (2021) Fig. 8a. The data cover seven HDC SymCap shots
  at 0.15–0.3 mg/cc with pickets of 0.73–1.5×, and the fit has χ²/dof 0.89 with the
  ±40 µm of the paper. It gives 0.360 (0.347–0.372) mm/ns and a delay of 0.25
  (0.07–0.42) ns, with the two correlated. Meezan et al. 2020 measured 321–461 µm/ns on
  the same shots.
- `density_exponent` q = 1.8: inverse-bremsstrahlung absorption goes as ``ρ_{bub}^2``,
  and Eq. 7 of Izumi has ``ρ_{bub}`` = S ρ₀ R/(R − x) with the shock compression
  S ∝ ρ₀^-0.1, so ``ρ_{bub}^2`` ∝ ρ₀^1.8 (R/(R − x))². `depth_exponent` 0.5 is the chord
  (``x_{bub}``/1 mm)^0.5 of Eq. 6.
- `opacity` ``τ_b`` 0.111 is *fitted* to the inner-power fraction absorbed in the bubble
  in the 2D HYDRA simulation by Izumi of the 0.3 mg/cc basecamp (Fig. 10a: 0.02, 0.23,
  0.55 at 4, 5, 6 ns). The fit uses the clipping that this model computes for NIF beams
  pointed for a 5.75 mm hohlraum, with the bubble plane at z = ±3 mm as in Izumi
  (`footprint_z = 3.0`). The fitted model absorbs 0.03, 0.20, 0.36 and 0.56 at 4, 5, 5.5
  and 6 ns, with χ² 1.1 at ±0.03. The statistical range is 0.100–0.124. The plane
  (2.8–3.2 mm) and the launch move ``τ_b`` over 0.085–0.158 but leave the absorbed
  fraction, the calibrated quantity, within 0.01. ``T_b`` at 5.5 ns is then 0.36 at
  0.3 mg/cc and 0.58 at 0.15 mg/cc; the model of Izumi gives 0.29 and 0.54, with an
  annulus for f.
- `footprint` `(:outer44, :outer50)` is an *engineering* default. The plane ``z_b`` of a
  hemisphere is the mean height at which the axes of its footprint beams reach the
  wall, so on a NIF pointing it lies between the 44.5° and 50° spots. The published
  bubble scalings use the picket fluence of both outer cones (Callahan et al., Phys.
  Plasmas 25, 056305 (2018); Izumi et al. 2021), and no published measurement separates
  the two cones quantitatively. The fit of `opacity` fixes the plane with `footprint_z`,
  so it does not depend on `footprint`.
- `stagnation` 0.80 R and `stagnation_width` 0.08 R are *engineering* values. The tip is
  exactly ballistic to 0.72 R (2.07 mm in a 2.88 mm hohlraum), past the measured depths
  at 0.3 mg/cc (2.07 mm at 6.2 ns) and near those at 0.15 mg/cc (up to 2.28 mm,
  0.79 R). In Izumi 2023 the tip slows on back-pressure near the axis. A depth of
  R − 0.73 R, the depth of the ridge at the waist, would stop the tip before it reaches
  the inner beams at ``z_b``, 1.3 mm from the wall.
- `collision` ``t_c`` = `turn_on` + 5.5 ns · (R − ``r_{cap}``)/(2.875 − 0.908 mm) · E^-0.16
  is *fitted* to Izumi et al., RSI 89, 10K111, 2018. There the inner spots separate at
  5.8 ns for the 0.3 ns turn-on of the basecamp, at 5.45 ns with a 1.5× picket, and about
  0.4 ns earlier with the 1.18× capsule. The gap between the outer radius of the capsule
  `capsule_radius` ``r_{cap}`` and the wall gives 0.44 ns for that capsule, so a constant
  closing speed of ablator and wall plasma, 0.36 mm/ns, accounts for the capsule shot.
  `ridge` 0.73 corresponds to the ridge of Izumi 2023 at r ≈ 2.1 mm in a 2.88 mm
  hohlraum. `ridge_width` 0.5 mm and `ridge_rise` 0.2 ns are engineering choices and
  were not measured.
"""
struct BubbleAbsorption{S<:Real} <: LaserPlasmaModel
    radius::Float64
    turn_on::Float64
    launch::Float64
    speed::S
    opacity::S
    fill::Float64
    picket_ratio::S
    density_exponent::Float64
    depth_exponent::Float64
    x_ref::Float64
    stagnation::S
    stagnation_width::Float64
    collision::S
    ridge::Float64
    ridge_width::Float64
    ridge_rise::Float64
    inner::Vector{Symbol}
    footprint::Vector{Symbol}
    ridge_components::Vector{Symbol}
    wall::Union{Nothing,WallMotion}
    footprint_z::Union{Nothing,Float64}
    edge::Float64
    nr::Int
    nangle::Int
    ncone::Int
    azimuthal_width::Float64
    picket::Union{Nothing,Dict{String,Float64}}
end

# Returns the ablator–wall collision time (Izumi 2018), 5.5 ns after the outer turn-on for
# the basecamp, scaled with the capsule–wall gap and the picket fluence ratio.
_collision_time(turn_on, radius, capsule_radius, picket_ratio) =
    turn_on + _BASECAMP.collision * (radius - capsule_radius) /
              (_BASECAMP.radius - _BASECAMP.capsule) * picket_ratio^-0.16

function BubbleAbsorption(; radius::Real, turn_on::Real = 0.0, delay::Real = _BUBBLE_DELAY,
                          speed::Real = _BUBBLE_SPEED, opacity::Real = _BUBBLE_OPACITY,
                          fill::Real = 0.3, picket_ratio::Real = 1.0,
                          density_exponent::Real = _BUBBLE_Q,
                          depth_exponent::Real = 0.5, x_ref::Real = 1.0,
                          stagnation::Real = 0.80 * radius,
                          stagnation_width::Real = 0.08 * radius,
                          capsule_radius::Real = _BASECAMP.capsule,
                          collision::Real = _collision_time(turn_on, radius, capsule_radius, picket_ratio),
                          ridge::Real = 0.73, ridge_width::Real = 0.5, ridge_rise::Real = 0.2,
                          inner = (:inner23, :inner30), footprint = (:outer44, :outer50),
                          ridge_components = (:wall,),
                          wall::Union{Nothing,WallMotion} = nothing, footprint_z = nothing,
                          edge::Real = 0.05, nr::Integer = 12, nangle::Integer = 24,
                          ncone::Integer = 13, azimuthal_width::Real = Inf, picket = nothing)
    radius > 0 || throw(ArgumentError("radius must be positive"))
    fill > 0 && picket_ratio > 0 || throw(ArgumentError("fill and picket_ratio must be positive"))
    edge > 0 || throw(ArgumentError("edge must be positive"))
    stagnation_width > 0 && stagnation > stagnation_width ||
        throw(ArgumentError("stagnation must exceed stagnation_width > 0"))
    0 < ridge < 1 && ridge_width > 0 && ridge_rise > 0 ||
        throw(ArgumentError("need 0 < ridge < 1, ridge_width > 0, ridge_rise > 0"))
    nr >= 1 && nangle >= 1 && 1 <= ncone <= 16 || throw(ArgumentError("bad sampling counts"))
    azimuthal_width > 0 ||
        throw(ArgumentError("azimuthal_width must be positive (Inf for the axisymmetric bubble)"))
    s, τ, xs, tc, E = promote(speed, opacity, stagnation, collision, picket_ratio)
    return BubbleAbsorption(Float64(radius), Float64(turn_on), Float64(turn_on + delay), s, τ,
                            Float64(fill), E, Float64(density_exponent), Float64(depth_exponent),
                            Float64(x_ref), xs, Float64(stagnation_width), tc, Float64(ridge),
                            Float64(ridge_width), Float64(ridge_rise), Symbol[inner...],
                            Symbol[footprint...], Symbol[ridge_components...], wall,
                            footprint_z === nothing ? nothing : Float64(abs(footprint_z)),
                            Float64(edge), Int(nr), Int(nangle), Int(ncone), Float64(azimuthal_width),
                            _picket_dict(picket))
end

# Returns the picket powers by beam name, or nothing.
function _picket_dict(p)
    p === nothing && return nothing
    d = Dict{String,Float64}(String(k) => Float64(v) for (k, v) in pairs(p))
    all(>=(0), values(d)) || throw(ArgumentError("picket powers must be nonnegative"))
    return d
end

"""
    remake(m::BubbleAbsorption; speed = m.speed, opacity = m.opacity,
           stagnation = m.stagnation, collision, picket_ratio = m.picket_ratio,
           azimuthal_width = m.azimuthal_width, picket = m.picket)

The model with new calibration parameters (e.g. ForwardDiff duals in a fit), a new
picket fluence ratio E (`picket_ratio`, e.g. from [`picket_ratio`](@ref) for a
re-pointed design), or a new azimuthal localization (`azimuthal_width`, degrees, and the
picket powers `picket` by beam name). With a new E, the picket dependence of the model
enters the ridge stop as in the constructor, with ``t_c`` − `turn_on` ∝ E^-0.16. `collision` defaults
to `turn_on + (m.collision − turn_on)·(E/m.picket_ratio)^-0.16`. That is the stored
value when E is unchanged, whether the constructor derived it or it was given, and
`Inf` stays `Inf`. An explicit `collision` sets the value. Every argument may be a
ForwardDiff dual.
"""
function remake(m::BubbleAbsorption; speed = m.speed, opacity = m.opacity,
                stagnation = m.stagnation, picket_ratio = m.picket_ratio,
                collision = _rescaled_collision(m, picket_ratio),
                azimuthal_width::Real = m.azimuthal_width, picket = m.picket)
    azimuthal_width > 0 ||
        throw(ArgumentError("azimuthal_width must be positive (Inf for the axisymmetric bubble)"))
    s, τ, xs, tc, E = promote(speed, opacity, stagnation, collision, picket_ratio)
    return BubbleAbsorption(m.radius, m.turn_on, m.launch, s, τ, m.fill, E, m.density_exponent,
                            m.depth_exponent, m.x_ref, xs, m.stagnation_width, tc, m.ridge,
                            m.ridge_width, m.ridge_rise, m.inner, m.footprint, m.ridge_components,
                            m.wall, m.footprint_z, m.edge, m.nr, m.nangle, m.ncone,
                            Float64(azimuthal_width), picket === m.picket ? picket : _picket_dict(picket))
end

# Returns the collision time at picket ratio E, scaled from the stored time
# (t_c − turn_on ∝ E^-0.16). It is identical to the stored value when E is the stored
# ratio or the ridge stop is off.
function _rescaled_collision(m::BubbleAbsorption, E)
    E > 0 || throw(ArgumentError("picket_ratio must be positive"))
    (E === m.picket_ratio || isinf(m.collision)) && return m.collision + zero(E)
    return m.turn_on + (m.collision - m.turn_on) * (E / m.picket_ratio)^-0.16
end

function Base.show(io::IO, m::BubbleAbsorption)
    @printf(io, "BubbleAbsorption(R = %.3g mm, v_b = %.3g mm/ns from %.3g ns, τ_b = %.3g, x_max = %.3g mm, ridge from %.3g ns, %s → %s)",
            m.radius, ForwardDiff.value(bubble_speed(m)), m.launch, ForwardDiff.value(m.opacity),
            ForwardDiff.value(m.stagnation), ForwardDiff.value(m.collision),
            join(m.inner, "/"), join(m.footprint, "/"))
    isfinite(m.azimuthal_width) && @printf(io, " [σ_φ = %.3g°]", m.azimuthal_width)
end

"Bubble tip speed (mm/ns): `speed · picket_ratio^0.2 · (fill/0.3)^-0.2`."
bubble_speed(m::BubbleAbsorption) = m.speed * m.picket_ratio^0.2 * (m.fill / 0.3)^-0.2

"""
    bubble_depth(m::BubbleAbsorption, t)

Bubble tip displacement from the initial wall (mm) at time `t` (ns). It is the ballistic
depth ``v_b (t - t_L)`` up to the knee `stagnation − stagnation_width`, and beyond the
knee `stagnation − w·exp(−(x − knee)/w)`, which stops at `stagnation` (C¹ at the knee).
"""
function bubble_depth(m::BubbleAbsorption, t)
    x = bubble_speed(m) * max(zero(t), t - m.launch)
    return _stagnate(x, m.stagnation, m.stagnation_width)
end

"""
    ridge_fraction(m::BubbleAbsorption, t) -> g

The fraction of the remaining power of the inner beams that stops at the ablator–wall
ridge at time `t` (ns). It is a C¹ smoothstep from 0 at `collision − ridge_rise` to 1 at
`collision + ridge_rise`, and 0 throughout with `collision = Inf`.
"""
function ridge_fraction(m::BubbleAbsorption, t)
    s = (t - m.collision + m.ridge_rise) / (2 * m.ridge_rise)
    s <= 0 && return zero(s)
    s >= 1 && return one(s)
    return s^2 * (3 - 2s)
end

"""
    bubble_transmission(m::BubbleAbsorption, t) -> T_b

Transmission of the bubble for the inner-beam light it clips, at time `t` (ns); see
[`BubbleAbsorption`](@ref). 1 before the launch, 0 once the tip reaches the axis.
"""
bubble_transmission(m::BubbleAbsorption, t) = _transmission(m, bubble_depth(m, t))

# Returns the transmission of the bubble at the depth x (mm).
function _transmission(m::BubbleAbsorption, x)
    x <= 0 && return one(x)
    R = m.radius
    x >= R && return zero(x)
    return exp(-m.opacity * (m.fill / 0.3)^m.density_exponent * (x / m.x_ref)^m.depth_exponent *
               (R / (R - x))^2)
end

# Hemisphere of a beam: +1 for ports above the equator.
_hemisphere(b::Beam) = b.port[3] >= 0 ? 1 : -1

# Returns the point at which the axis of a beam reaches the cylinder of radius R, at the
# far crossing, and its height.
function _axis_wall_point(b::Beam, R)
    k = direction(b)
    a = b.aim
    kk = k[1]^2 + k[2]^2
    ak = a[1] * k[1] + a[2] * k[2]
    aa = a[1]^2 + a[2]^2
    s = (-ak + sqrt(max(ak^2 - kk * (aa - R^2), zero(ak)))) / kk
    return a + s * k
end
_axis_wall_z(b::Beam, R) = _axis_wall_point(b, R)[3]

# Returns the angle d wrapped to [-π, π].
_wrap_angle(d) = d - 2π * round(_fvalue(d) / 2π)

# Bins of azimuth of the azimuthal bubble, φ_k = 2π (k − 1)/n.
const _AZIMUTH_BINS = 360

# Returns the azimuthal bubble of the hemisphere of the footprint beams `rec` at time t,
# on the bins of azimuth: the depth x(φ), the inner radius R − x(φ), the absorbed fraction
# 1 − T_b(x(φ)) of the clipped light, and the share W[k, j] of the light absorbed in bin k
# that goes to the footprint beam rec[j]. The kernel of a footprint beam is a Gaussian of
# rms `azimuthal_width` in the azimuth from where its axis reaches the wall. The local
# picket ratio is E e(φ), with e(φ) the picket-weighted kernel sum over its azimuthal mean.
function _azimuthal_bubble(m::BubbleAbsorption, beams, rec, t)
    σ = deg2rad(m.azimuthal_width)
    n = _AZIMUTH_BINS
    φr = [(p = _axis_wall_point(beams[j], m.radius); atan(p[2], p[1])) for j in rec]
    K = [exp(-_wrap_angle(2π * (k - 1) / n - φ)^2 / (2σ^2)) for k in 1:n, φ in φr]
    F = K * [_picket_weight(m.picket, beams[j]) for j in rec]
    Fm = sum(F) / n
    v = bubble_speed(m) * max(zero(t), t - m.launch)
    x = [_stagnate(v * (Fm > 0 ? f / Fm : one(f))^0.2, m.stagnation, m.stagnation_width) for f in F]
    return (; depth = x, rho = m.radius .- x, absorb = [1 - _transmission(m, xk) for xk in x],
            W = K ./ sum(K; dims = 2))
end

# Returns the picket weight of a footprint beam: its picket power, or 1 without one.
_picket_weight(::Nothing, b::Beam) = 1.0
function _picket_weight(p::Dict{String,Float64}, b::Beam)
    w = get(p, b.name, nothing)
    w === nothing && throw(ArgumentError("no picket power for the footprint beam $(b.name)"))
    return w
end

# Returns the clipped fraction of beam b in the plane z of the azimuthal bubble `az`, as
# `iris_fraction` with the bubble radius at the azimuth of each spot point, and adds the
# fraction of its power absorbed in each bin of azimuth to A.
function _iris_azimuthal!(A, b::Beam, z, az, m::BubbleAbsorption)
    k = direction(b)
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, m.ncone)
    foci = _cone_foci(b, length(ds))      # best focus, or that of each beam of a quad
    sp = b.spot
    cs = [cos(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    sn = [sin(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    f = _iris_azimuthal_component!(A, foci, e1, e2, ds, wd, sp.a, sp.b,
                                   _equal_power_radii(sp.order, m.nr), cs, sn, z, az, m.edge, 1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        f += _iris_azimuthal_component!(A, foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                                        _equal_power_radii(sp.halo_order, m.nr), cs, sn, z, az, m.edge,
                                        sp.halo)
    end
    return f
end

function _iris_azimuthal_component!(A, foci, e1, e2, ds, wd, a, b, radii, cs, sn, z, az, edge, scale)
    n = length(az.rho)
    f = zero(eltype(A))
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci), r in radii, j in eachindex(cs)
        p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
        s = (z - p[3]) / d[3]
        qx, qy = p[1] + s * d[1], p[2] + s * d[2]
        u = atan(qy, qx) * (n / 2π)          # linear in the bins, periodic
        _fvalue(u) < 0 && (u += n)
        i = floor(Int, _fvalue(u))
        α = u - i
        i0, i1 = mod(i, n) + 1, mod(i + 1, n) + 1
        c = wj * w * _logistic((sqrt(qx^2 + qy^2) - ((1 - α) * az.rho[i0] + α * az.rho[i1])) / edge)
        ab = c * ((1 - α) * az.absorb[i0] + α * az.absorb[i1])
        f += c
        A[i0] += (1 - α) * ab
        A[i1] += α * ab
    end
    return f
end

# Returns the bubble localized in azimuth at time t: per beam the clipped and absorbed
# fractions, the matrix M of the fraction M[i, j] of the power of beam i that moves to
# beam j, and the depth x(φ) of each hemisphere (`nothing` without footprint beams).
function _azimuthal_fractions(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, t, ::Type{Tf}) where {Tf}
    nb = length(beams)
    clipped, absorbed, M = zeros(Tf, nb), zeros(Tf, nb), zeros(Tf, nb, nb)
    depth = Union{Nothing,Vector{Tf}}[nothing, nothing]
    A = zeros(Tf, _AZIMUTH_BINS)
    for (hi, h) in enumerate((1, -1))
        z = _footprint_z(m, beams, h, t)
        rec = [j for (j, b) in enumerate(beams) if b.group in m.footprint && _hemisphere(b) == h]
        (z === nothing || isempty(rec)) && continue
        az = _azimuthal_bubble(m, beams, rec, t)
        depth[hi] = Vector{Tf}(az.depth)
        for (i, b) in enumerate(beams)
            b.group in m.inner && _hemisphere(b) == h || continue
            fill!(A, zero(Tf))
            clipped[i] = _iris_azimuthal!(A, b, z, az, m)
            absorbed[i] = sum(A)
            M[i, rec] .= vec(A' * az.W)
        end
    end
    return (; clipped, absorbed, M, depth = (depth[1], depth[2]))
end

# Returns the footprint plane height in hemisphere h (signed), or nothing without
# footprint beams.
function _footprint_z(m::BubbleAbsorption, beams, h, t)
    fz, wall = m.footprint_z, m.wall          # locals, since Julia 1.10 narrows these and not fields
    fz !== nothing && return h * fz
    R = wall === nothing ? m.radius : wall_radius(wall, m.radius, t)
    zs = [_axis_wall_z(b, R) for b in beams if b.group in m.footprint && _hemisphere(b) == h]
    isempty(zs) && return nothing
    return sum(zs) / length(zs)
end

# Returns the equal-power radii (core 1/e units) of a super-Gaussian of order n, the
# midpoints in the enclosed fraction P(2/n, ρⁿ).
_equal_power_radii(n, nr) =
    [gamma_inc_inv(2 / n, (i - 0.5) / nr, 1 - (i - 0.5) / nr)^(1 / n) for i in 1:nr]

@inline _logistic(x) = x > 0 ? 1 / (1 + exp(-x)) : exp(x) / (1 + exp(x))

"""
    iris_fraction(beam, z, ρ; edge = 0.05, nr = 12, nangle = 24, ncone = 13)

Fraction of the power of `beam` that crosses the plane at height `z` (mm) outside the
cylinder of radius `ρ` about the hohlraum axis. The best-focus spot of the beam (core
and halo) is carried along `ncone` f-cone directions, and the edge of the cylinder is
smoothed over `edge` mm. Generic in the number type of the beam, `z` and `ρ`.
"""
function iris_fraction(b::Beam, z, ρ; edge = 0.05, nr::Integer = 12, nangle::Integer = 24,
                       ncone::Integer = 13)
    k = direction(b)
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, ncone)
    foci = _cone_foci(b, length(ds))      # best focus, or that of each beam of a quad
    sp = b.spot
    cs = [cos(2π * (j - 0.5) / nangle) for j in 1:nangle]
    sn = [sin(2π * (j - 0.5) / nangle) for j in 1:nangle]
    acc = _iris_component(foci, e1, e2, ds, wd, sp.a, sp.b, _equal_power_radii(sp.order, nr),
                          cs, sn, z, ρ, edge) * (1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        acc += sp.halo * _iris_component(foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                                         _equal_power_radii(sp.halo_order, nr), cs, sn, z, ρ, edge)
    end
    return acc
end

# Returns `iris_fraction` for `bubble_fractions`. A dual beam whose aim, focus, and spot
# carry no partials is evaluated on its values, since the fraction does not depend on its
# power. With no partials in the height `z` and radius `ρ` either, the result equals the
# dual evaluation exactly. With partials in `z` alone, they are the derivative in z, from
# one dual partial, times those of `z`, and they agree with the dual evaluation to
# rounding. In a gradient chunk the footprint height carries partials whenever the chunk
# seeds a footprint beam, and the inner beams then carry them only in their power.
_iris_fraction(b::Beam, z, ρ; kw...) = iris_fraction(b, z, ρ; kw...)
function _iris_fraction(b::Beam{D}, z::Union{Float64,D}, ρ::Union{Float64,D};
                        kw...) where {D<:ForwardDiff.Dual{<:Any,Float64}}
    (_no_partials(b.aim..., b.defocus, b.spot.a, b.spot.b) && _no_partials(ρ)) ||
        return iris_fraction(b, z, ρ; kw...)
    bv, ρv = _value_beam(b), ForwardDiff.value(ρ)
    _no_partials(z) && return D(iris_fraction(bv, ForwardDiff.value(z), ρv; kw...))
    f = iris_fraction(bv, ForwardDiff.Dual{_IrisTag}(ForwardDiff.value(z), 1.0), ρv; kw...)
    return D(ForwardDiff.value(f), ForwardDiff.partials(f, 1) * ForwardDiff.partials(z))
end

struct _IrisTag end

function _iris_component(foci, e1, e2, ds, wd, a, b, radii, cs, sn, z, ρ, edge)
    acc = zero(promote_type(eltype(eltype(foci)), typeof(a), typeof(z), typeof(ρ)))
    w = 1 / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci)
        sub = zero(acc)
        for r in radii, j in eachindex(cs)
            p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
            s = (z - p[3]) / d[3]
            qx, qy = p[1] + s * d[1], p[2] + s * d[2]
            sub += _logistic((sqrt(qx^2 + qy^2) - ρ) / edge)
        end
        acc += wj * w * sub
    end
    return acc
end

"""
    bubble_fractions(m::BubbleAbsorption, beams, t) -> NamedTuple

The bubble at time `t` (ns) and its effect on `beams`. The fields are `depth` ``x_{bub}``
(mm), `transmission` ``T_b``, `footprint_z` (``z_b`` of the upper and lower hemispheres,
`nothing` where there are no footprint beams), `ridge` (the [`ridge_fraction`](@ref) g),
and per beam `clipped` (f, zero for beams that are not inner) and `absorbed`
(``f (1 - T_b)``). Of the power of an inner beam, `absorbed` goes to the footprint beams,
and g(1 − absorbed) stops at the ridge. `azimuthal` is `(nothing, nothing)` for the
axisymmetric bubble. With a finite `azimuthal_width` it contains the depth x(φ) (mm) of the
upper and lower hemispheres on 1° bins of φ from 0 (`nothing` for a hemisphere without
footprint beams, or before the launch); `depth` and `transmission` are then those of the
mean picket ratio E, and `absorbed` is integrated over the spot of each beam with the
local ``T_b``.
"""
function bubble_fractions(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, t) where {S<:Real}
    x = bubble_depth(m, t)
    T = bubble_transmission(m, t)
    zb = (_footprint_z(m, beams, 1, t), _footprint_z(m, beams, -1, t))
    ρ = m.radius - x
    Tf = promote_type(typeof(x), typeof(T), S)
    if isfinite(m.azimuthal_width)
        if x > 0
            loc = _azimuthal_fractions(m, beams, t, Tf)
            return (depth = x, transmission = T, footprint_z = zb, ridge = ridge_fraction(m, t),
                    clipped = loc.clipped, absorbed = loc.absorbed, azimuthal = loc.depth)
        end
        z0 = zeros(Tf, length(beams))
        return (depth = x, transmission = T, footprint_z = zb, ridge = ridge_fraction(m, t),
                clipped = z0, absorbed = copy(z0), azimuthal = (nothing, nothing))
    end
    clipped = zeros(Tf, length(beams))
    if x > 0
        for (i, b) in enumerate(beams)
            b.group in m.inner || continue
            z = zb[_hemisphere(b) == 1 ? 1 : 2]
            z === nothing && continue
            clipped[i] = _iris_fraction(b, z, ρ; edge = m.edge, nr = m.nr, nangle = m.nangle,
                                        ncone = m.ncone)
        end
    end
    return (depth = x, transmission = T, footprint_z = zb, ridge = ridge_fraction(m, t),
            clipped = clipped, absorbed = clipped .* (1 - T), azimuthal = (nothing, nothing))
end
# Beams of mixed number types are first converted to one type, which the quantities of
# the bubble then carry.
bubble_fractions(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, t) =
    bubble_fractions(m, _common_type(beams), t)

function apply_lpi(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, time = 0.0) where {S<:Real}
    isfinite(m.azimuthal_width) && return _apply_azimuthal(m, beams, time)
    # (The named tuple of the fractions is not concrete, since `footprint_z` may be
    # `nothing`, so the closures below capture only its concrete field.)
    absorbed = bubble_fractions(m, beams, time).absorbed
    P = [b.power * one(eltype(absorbed)) for b in beams]
    for h in (1, -1)
        rec = [i for (i, b) in enumerate(beams) if b.group in m.footprint && _hemisphere(b) == h]
        isempty(rec) && continue
        moved = zero(eltype(P))
        for (i, b) in enumerate(beams)
            if b.group in m.inner && _hemisphere(b) == h
                δ = b.power * absorbed[i]
                P[i] -= δ
                moved += δ
            end
        end
        for i in rec
            P[i] += moved / length(rec)
        end
    end
    return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
end
apply_lpi(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, time = 0.0) =
    apply_lpi(m, _common_type(beams), time)

# The bubble localized in azimuth: each inner beam loses its absorbed power, and the
# power absorbed at each azimuth goes to the footprint beams of its hemisphere by their
# kernels there.
function _apply_azimuthal(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, time) where {S<:Real}
    x = bubble_depth(m, time)
    Tf = promote_type(typeof(x), typeof(bubble_transmission(m, time)), S)
    P0 = Vector{Tf}([b.power for b in beams])          # (a closure over Tf infers as DataType on Julia 1.10)
    x > 0 || return [remake(b; power = P0[i]) for (i, b) in enumerate(beams)]
    loc = _azimuthal_fractions(m, beams, time, Tf)
    P = P0 .* (1 .- loc.absorbed) .+ transpose(loc.M) * P0
    return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
end

_deposits(::BubbleAbsorption) = true

# The ridge stop. The power of the inner beams times g(t) goes to a band of the ridge
# components at the height where the axis of each beam crosses the ridge radius. The rest
# of every beam is deposited by the operator. Power is conserved and booked per beam.
function _lpi_deposit(m::BubbleAbsorption, op::DepositionOperator,
                      beams::AbstractVector{Beam{S}}, time, split) where {S<:Real}
    g = ridge_fraction(m, time)
    g == 0 && return _deposit(op, beams, split)
    return _ridge_add(m, op, beams, g, _deposit(op, _operator_beams(m, beams, time), split), split)
end
_lpi_deposit(m::BubbleAbsorption, op::DepositionOperator, beams::AbstractVector{<:Beam}, time, split) =
    _lpi_deposit(m, op, _common_type(beams), time, split)

# The operator deposits the inner beams less their ridge fraction g(t) (`_lpi_deposit`).
function _operator_beams(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, time)
    g = ridge_fraction(m, time)
    g == 0 && return beams
    return [remake(b; power = b.power * (b.group in m.inner ? 1 - g : one(g))) for b in beams]
end

function _add_off_operator(m::BubbleAbsorption, op::DepositionOperator, beams::AbstractVector{<:Beam}, time, dep)
    g = ridge_fraction(m, time)
    return g == 0 ? dep : _ridge_add(m, op, beams, g, dep, nothing)
end

# Returns `dep`, the deposition of the operator beams, with the ridge band of each inner
# beam of `beams` added (ridge fraction g), also to the per-beam split `split`.
function _ridge_add(m::BubbleAbsorption, op::DepositionOperator, beams::AbstractVector{<:Beam}, g, dep, split)
    es = _ridge_elements(m, op.target)
    T = promote_type(eltype(dep.element), typeof(g), typeof(first(beams).power))
    E, L, PB = Vector{T}(dep.element), Vector{T}(dep.backside), Vector{T}(dep.per_beam)
    added = zero(T)
    for (i, b) in enumerate(beams)
        b.group in m.inner || continue
        P = b.power * g
        # The band depends on the beam axis only. An aim without partials gives Float64
        # weights, which equal the dual weights to rounding.
        δ = _fixed_aim(b) ? P .* _ridge_weights(m, op.target, es, _value_beam(b)) :
            P .* _ridge_weights(m, op.target, es, b)
        E[es] .+= δ
        split === nothing || split[1][i] == 0 || (split[2][es, split[1][i]] .+= ForwardDiff.value.(δ))
        PB[i] += P
        added += P
    end
    return Deposition(E, L, PB, convert(T, dep.delivered + added))
end

# Whether the aim of a dual beam carries no partials. Nested duals are not tested.
_fixed_aim(::Beam) = false
_fixed_aim(b::Beam{<:ForwardDiff.Dual{<:Any,Float64}}) = _no_partials(b.aim...)

function _ridge_elements(m::BubbleAbsorption, t)
    es = reduce(vcat, (t.comp_elems[ci] for (ci, c) in enumerate(t.components)
                       if c.name in m.ridge_components || c.part in m.ridge_components); init = Int[])
    isempty(es) && throw(ArgumentError("no ridge components $(m.ridge_components) in the target"))
    return es
end

# Returns the weights (sum 1) of the ridge band of beam b over the ridge elements `es`.
function _ridge_weights(m::BubbleAbsorption, t, es, b::Beam)
    p = _axis_wall_point(b, m.ridge * m.radius)
    zr, φr = p[3], atan(p[2], p[1])
    w = if isfinite(m.azimuthal_width)          # localized about the azimuth of the crossing
        σ = deg2rad(m.azimuthal_width)
        [t.elem_area[e] * exp(-((t.elem_centroid[e][3] - zr) / m.ridge_width)^2 / 2 -
                              _wrap_angle(atan(t.elem_centroid[e][2], t.elem_centroid[e][1]) - φr)^2 / (2σ^2))
         for e in es]
    else
        [t.elem_area[e] * exp(-((t.elem_centroid[e][3] - zr) / m.ridge_width)^2 / 2) for e in es]
    end
    W = sum(w)
    W > 0 || throw(ArgumentError("ridge band of $(b.name) misses the ridge components"))
    return w ./ W
end

function _ridge_split(m::BubbleAbsorption, op::DepositionOperator, b::Beam, time)
    g = ridge_fraction(m, time)
    (g == 0 || !(b.group in m.inner)) && return nothing
    es = _ridge_elements(m, op.target)
    return (; g, es, w = _ridge_weights(m, op.target, es, b))
end
