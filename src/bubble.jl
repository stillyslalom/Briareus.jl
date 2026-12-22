# This file models inner-beam absorption in the wall bubble. The laser–plasma model moves
# part of the power of the inner cones to the footprint of the outer cones as the gold
# bubble grows into their path.
#
# The model follows Izumi et al., Phys. Plasmas 28, 022706 (2021), Eqs. 3 and 6, with the
# clipping computed from the Briareus beams instead of an annulus. It also provides a
# per-cone multi-plane option, shaped-wall support via `HohlraumProfile`, and a 3D
# parabolic-dome chord-integrated option (`plume_bubble`).

# Calibration (research notes, "Hohlraum dynamics calibrated to published data
# (2026-10-24)" and "Gold bubble validation, shaped walls, and alternate models
# (2026-12-19)"). The tip speed and launch are fitted to Izumi 2021 Fig. 8a (28 measured
# points, seven shots, `izumi2021_bubble()`). The thin-plane opacity `_BUBBLE_OPACITY` and
# the 3D parabolic-dome inverse-bremsstrahlung opacity `_PLUME_OPACITY` (at `_PLUME_WIDTH`
# = 0.9 mm) are fitted to the HYDRA absorbed fraction of Fig. 10a
# (`izumi2021_absorption()`) on the basecamp geometry with the bubble at z = ±3 mm.
const _BUBBLE_SPEED = 0.36      # mm/ns at 0.3 mg/cc and the basecamp picket (0.347–0.372)
const _BUBBLE_DELAY = 0.25      # ns after the outer turn-on (0.07–0.42)
const _BUBBLE_OPACITY = 0.111   # τ_b (0.100–0.124 statistical; 0.085–0.158 with the plane and launch)
const _BUBBLE_Q = 1.8           # ρ_bub² ∝ (S ρ₀)², S ∝ ρ₀^-0.1 (Izumi 2021 Eq. 7)
const _PLUME_OPACITY = 0.219    # mm^-1 at dome_width = 0.9 mm on Izumi 2021 Fig. 10a (rms 0.012)
const _PLUME_WIDTH = 0.9        # mm, axial half-width of each outer-cone parabolic dome
const _PLUME_NE_TIP = 0.036     # Kruer n_e/n_c at 0.3 mg/cc, T_e ≈ 3 keV, Z ≈ 50 matching _PLUME_OPACITY
const _PLUME_SPOT_SHIFT = 1.8   # mm, smooth tanh cap on inner aim shift (within 2.0 mm operator reach)

# Basecamp geometry of Izumi 2018/2021: hohlraum and capsule outer radius (mm), and the
# ablator–wall collision 5.5 ns after the outer turn-on (inner spots separate at 5.8 ns).
const _BASECAMP = (radius = 2.875, capsule = 0.908, collision = 5.5)

# The footprint beams of the pointing whose picket fluence ratio is `picket_ratio`, which
# normalize the local picket of the azimuthal bubble. `weight` is the picket power of each
# beam, or 1 without `reference_picket` (`picketed = false`).
struct _FootprintReference
    name::Vector{String}
    group::Vector{Symbol}
    hemisphere::Vector{Int}
    weight::Vector{Float64}
    picketed::Bool
end

function _FootprintReference(beams, footprint::Vector{Symbol}, picket)
    fp = [b for b in beams if b.group in footprint]
    isempty(fp) && throw(ArgumentError("reference has no beams in the footprint $(Tuple(footprint))"))
    return _FootprintReference(String[b.name for b in fp], Symbol[b.group for b in fp],
                               Int[_hemisphere(b) for b in fp],
                               Float64[_picket_weight(picket, b) for b in fp], picket !== nothing)
end

# Returns the reference `r` with the picket powers `picket` by beam name.
function _FootprintReference(r::_FootprintReference, picket)
    w = map(r.name) do n
        picket === nothing && return 1.0
        haskey(picket, n) || throw(ArgumentError("missing picket power for the footprint beam $n"))
        return picket[n]
    end
    return _FootprintReference(r.name, r.group, r.hemisphere, Vector{Float64}(w), picket !== nothing)
end

# Sum of the reference picket weights of the cones `groups` in hemisphere `h`.
function _reference_sum(r::_FootprintReference, groups, h)
    s = 0.0
    for i in eachindex(r.weight)
        (r.group[i] in groups && r.hemisphere[i] == h) && (s += r.weight[i])
    end
    return s
end

# Checks that an azimuthal bubble has a reference whose weights are in the units of `picket`.
function _check_reference(ref, width, picket)
    isfinite(width) || return
    ref === nothing &&
        throw(ArgumentError("a finite azimuthal_width requires reference, the beams of the pointing " *
                            "at which picket_ratio applies"))
    ref.picketed == (picket !== nothing) ||
        throw(ArgumentError("picket and reference_picket must be passed together"))
    return
end

"""
    BubbleAbsorption(; radius = nothing, profile = nothing, turn_on = 0.0, fill = 0.3,
                     picket_ratio = 1.0, kwargs...)

Inner-beam absorption in the wall bubble (a [`LaserPlasmaModel`](@ref)). The picket of
the outer cones launches a bubble of wall plasma inward from the wall under their
footprint. Its ballistic displacement is

    x_bal(t) = v_b · max(0, t − t_L),   t_L = turn_on + delay,
    v_b = speed · E^0.2 · (fill / 0.3)^-0.2

measured inward from the initial wall radius `R` (mm, ns). `E = picket_ratio` is the outer
picket fluence relative to the HDC basecamp calibration platform of Izumi et al., Phys.
Plasmas 28, 022706 (2021), and is dimensionless. `fill` is the gas-fill density in mg/cm³.
`E` defaults to 1.0; [`picket_ratio`](@ref) computes it from [`picket_fluence`](@ref) for
`remake(m; picket_ratio)`, and [`PicketLinkedBubble`](@ref) recomputes it for every
evaluation. The tip stagnates smoothly at depth `stagnation` ``x_{max}``
([`bubble_depth`](@ref)), remaining ballistic up to ``x_{max} - w`` (`w = stagnation_width`)
and approaching ``x_{max} - w e^{-(x_{bal} - x_{max} + w)/w}`` beyond the knee.

In the plane `z_b` of the outer footprint, at the axial position where the active
footprint beam axes reach the wall, the bubble occupies the annulus from `R` inward to
radius ``R - x_{bub}``. Each inner beam loses the power fraction

    absorbed = f · (1 − T_b),
    T_b = exp(−τ_b (fill/0.3)^q (x_bub/x_ref)^p (R/(R − x_bub))²),

where `f` is the beam power fraction crossing `z_b` inside the bubble and ``T_b`` is the
bubble transmission. `f` is integrated over the best-focus spot carried along `ncone`
f-cone directions, matching the laser deposition model. ``T_b`` uses `opacity` ``τ_b``,
`density_exponent` `q`, and `depth_exponent` `p`. The absorbed power conducts to the wall
under the outer footprint (Ralph et al., Phys. Plasmas 25, 082701 (2018)) and is
distributed among the active `footprint` beams in the hemisphere of the inner beam,
conserving beam power.

**Shaped walls.** Supplying `profile`, a [`HohlraumProfile`](@ref), generalizes the
cylinder to shaped axisymmetric walls such as frustraums ([`frustraum_profile`](@ref)) and
recessed-pocket I-Raums (Robey et al., Phys. Plasmas 25, 012711 (2018)). When `profile` is
given, `radius` defaults to the waist radius ``R(0)``, which sets the waist collision time
and stagnation ridge. Footprint beam axes intersect `profile` (shifted inward by `wall`
when set), and the bubble at height `z` launches inward from the local initial wall radius
``R(z)``, scaling the convergence factor ``(R(z)/(R(z) - x_{bub}))^2`` and local
stagnation depth proportionally.

**Per-cone planes and 3D dome.** By default (`per_cone = false`, `dome_width = 0.0`), all
footprint cones in a hemisphere share one plane at their picket-weighted mean height. With
`per_cone = true`, each active cone in `footprint` forms a separate plane at its wall
crossing height, weighted by its share of the hemisphere picket weight and optionally
scaled in speed by `cone_ratios` (each cone's picket fluence relative to the footprint
mean, populated automatically by [`PicketLinkedBubble`](@ref)). Each inner spot ray is
attenuated sequentially from the entrance hole toward the waist, and power absorbed at a
cone plane transfers to that cone's beams. With `dome_width > 0` (mm,
[`plume_bubble`](@ref)), the thin plane is replaced by a 3D parabolic dome of axial
half-width `dome_width` around each cone height, integrating inverse-bremsstrahlung
optical depth along 3D ray chords across `dome_slices` axial slices without the empirical
``(x_{bub}/x_{ref})^p`` chord factor. Setting `ne_tip > 0` (``n_{e0}/n_c`` at 0.3 mg/cm³
before cylindrical convergence, `0.036` for gold at ``T_e \\approx 3`` keV and ``Z \\approx
50``) integrates 3D eikonal ray refraction ``d\\mathbf{p}/du = -\\tfrac{1}{2}\\nabla(n_e/n_c)``
across the dome slices and shifts surviving inner-beam aims axially by up to `spot_shift`
(mm) to track differential iris spot shadowing and inward dome deflection.

**Ridge stop.** After the ablator–wall collision at `collision` ``t_c``, inner-beam power
transmitted past the bubble stops at the stagnation ridge at radius `ridge * R` centered on
the hohlraum axis (Izumi et al., Phys. Plasmas 30, 032706 (2023)). A smoothstep fraction
`g(t)` ([`ridge_fraction`](@ref), rising over ``±`` `ridge_rise` ns around ``t_c``) is
deposited by [`lpi_deposit`](@ref) onto an area-weighted Gaussian axial band of rms
`ridge_width` (mm) on `ridge_components`, centered where each inner beam axis reaches
`ridge * R`. Power is conserved and recorded per beam.

**Azimuthal localization.** By default (`azimuthal_width = Inf`), the bubble is
axisymmetric. With a finite `azimuthal_width` ``σ_φ`` (degrees), each active footprint
beam carries a Gaussian azimuthal kernel of rms ``σ_φ`` centered at its wall hit azimuth:

- Local picket fluence is ``E e(φ)``, where ``e(φ)`` is the picket-weighted kernel sum
  divided by the azimuthal mean of the same sum over the `reference` beams. The ballistic
  displacement is ``v_b e(φ)^{0.2} \\max(0, t - t_L)`` before stagnation. A missing beam
  therefore leaves a shallower bubble at its azimuth and does not change the bubble far
  from it.
- The bubble lies at the local height ``z(φ)``, the kernel-weighted mean of the wall
  crossing heights of the nearby footprint beams, so a beam re-pointed along the axis moves
  only the bubble near it. A fixed `footprint_z` replaces ``z(φ)``.
- Each inner spot ray is clipped and attenuated where it crosses the surface ``z(φ)``.
- Power absorbed at azimuth `φ` transfers to active footprint beams in proportion to their
  picket-weighted kernels at `φ`.
- The ridge deposition band is localized in `φ` with rms ``σ_φ`` around the beam crossing
  azimuth at `ridge * R`.

A finite `azimuthal_width` requires `reference`, the beams of the pointing whose picket
fluence ratio is `picket_ratio`. Pass the full design here before dropping beams from it.
Only the names, cones, and hemispheres of the reference beams are used. With
`per_cone = true`, the reference also sets the optical-depth share of each cone.

Footprint picket weights come from `picket` (a dictionary mapping beam name to picket
power in TW, where 0 marks an inactive or missing beam) or equal 1 for every footprint
beam present when `picket = nothing`. With `picket`, also pass `reference_picket`, the
picket powers of the reference beams in the same units. [`PicketLinkedBubble`](@ref)
replaces the kernel sum with the picket fluence deposited on the wall.

Under 4-fold 50° picket phasing on NIF, ``σ_φ = 15°`` with the kernel sum reproduces the ``+300`` and ``-500\\,\\mu\\mathrm{m}`` spike-and-trough
modulation measured by Izumi et al. (2023).

The bubble edge is smoothed over `edge` (mm, logistic step), keeping clipping smooth in
time, depth, and beam aims. `speed`, `opacity`, `stagnation`, `collision`, `picket_ratio`,
`ne_tip`, `cone_ratios`, and the beams accept ForwardDiff dual numbers ([`remake`](@ref)).
The model composes with CBET as `lpi = (cbet, bubble)`.

**Keywords** (defaults in parentheses):

- Geometry and shot: `radius` `R` (mm, required unless `profile` is supplied), `profile`
  (`nothing`, a [`HohlraumProfile`](@ref)), `turn_on` (`0.0` ns), `fill` (`0.3` mg/cm³),
  `picket_ratio` `E` (`1.0`), `capsule_radius` (`0.908` mm), `inner`
  (`(:inner23, :inner30)`), `footprint` (`(:outer44, :outer50)`), `wall` (`nothing`, a
  [`WallMotion`](@ref) that shifts the footprint intersection with the radiating wall while
  keeping tip displacements on the laboratory initial-wall frame of the calibration data),
  and `footprint_z` (`nothing`, fixes ``|z_b|`` in mm).
- Calibration: `speed` (`0.36` mm/ns), `delay` (`0.25` ns), `opacity` (`0.111`
  dimensionless for thin planes, or ``\\mathrm{mm^{-1}}`` when `dome_width > 0`),
  `density_exponent` (`1.8`), `depth_exponent` (`0.5`), and `x_ref` (`1.0` mm).
- Stagnation and ridge: `stagnation` (`0.80 * radius`), `stagnation_width`
  (`0.08 * radius`), `collision` (derived from gap and picket scaling, or `Inf` to disable
  the ridge stop), `ridge` (`0.73`), `ridge_width` (`0.5` mm), `ridge_rise` (`0.2` ns), and
  `ridge_components` (`(:wall,)`).
- Structure and localization: `per_cone` (`false`), `cone_ratios` (`nothing`, dictionary,
  pairs, or vector of per-cone picket ratios aligned with `footprint`), `dome_width`
  (`0.0` mm), `dome_slices` (`24`), `ne_tip` (`0.0`, tip ``n_{e0}/n_c`` for dome
  refraction), `spot_shift` (`0.0` mm when `ne_tip == 0`, or `1.8` mm when `ne_tip > 0`),
  `azimuthal_width` (`Inf` degrees), `picket` (`nothing`), `reference` (`nothing`, beams,
  required by a finite `azimuthal_width`), and `reference_picket` (`nothing`).
- Numerics: `edge` (`0.05` mm), `nr` (`12`), `nangle` (`24`), and `ncone` (`13`).

Calibrated and engineering defaults:

- `speed = 0.36` mm/ns and `delay = 0.25` ns are *fitted* to 28 measured tip positions
  from seven HDC SymCap shots in Izumi et al., Phys. Plasmas 28, 022706 (2021), Fig. 8a
  ([`izumi2021_bubble`](@ref Briareus.Benchmarks.izumi2021_bubble), ``χ^2/\\mathrm{dof} =
  0.89`` at ``±40\\,\\mu\\mathrm{m}``).
- `density_exponent = 1.8` and `depth_exponent = 0.5` follow Izumi et al. (2021), Eqs. 6–7
  (inverse bremsstrahlung ``∝ ρ_{bub}^2`` with shock compression ``S ∝ ρ_0^{-0.1}``).
- `opacity = 0.111` is *fitted* to the 2D HYDRA basecamp absorbed fraction in Izumi et al.
  (2021), Fig. 10a ([`izumi2021_absorption`](@ref Briareus.Benchmarks.izumi2021_absorption))
  at `footprint_z = 3.0` mm.
- `footprint = (:outer44, :outer50)`, `stagnation = 0.80 * radius`, and
  `stagnation_width = 0.08 * radius` are *engineering* defaults consistent with Callahan
  et al., Phys. Plasmas 25, 056305 (2018), and Izumi et al. (2021, 2023).
- `collision` scales as `turn_on + 5.5 * (R - r_cap) / (2.875 - 0.908) * E^-0.16`,
  *fitted* to inner-spot separation times in Izumi et al., Rev. Sci. Instrum. 89, 10K111
  (2018), with `ridge = 0.73` from Izumi et al. (2023) and *engineering* values
  `ridge_width = 0.5` mm and `ridge_rise = 0.2` ns.
"""
struct BubbleAbsorption{S<:Real} <: LaserPlasmaModel
    radius::Float64
    profile::Union{Nothing,HohlraumProfile}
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
    per_cone::Bool
    cone_ratios::Union{Nothing,Vector{S}}
    dome_width::Float64
    dome_slices::Int
    ne_tip::S
    spot_shift::Float64
    reference::Union{Nothing,_FootprintReference}
    # The local picket fluence ratio e by azimuth bin, hemisphere (upper, lower), and
    # footprint cone (one entry unless `per_cone`), or `nothing` for the kernel sum.
    fluence::Union{Nothing,Array{S,3}}
end

# Returns `m` with the local picket fluence ratio `e` and the collision time `collision`.
function _with_fluence(m::BubbleAbsorption{S}, e::Array{T,3}, collision::Tc = m.collision) where {S,T<:Real,Tc<:Real}
    R = promote_type(S, T, Tc)
    cr = m.cone_ratios
    return BubbleAbsorption{R}(m.radius, m.profile, m.turn_on, m.launch, R(m.speed), R(m.opacity), m.fill,
                               R(m.picket_ratio), m.density_exponent, m.depth_exponent, m.x_ref,
                               R(m.stagnation), m.stagnation_width, R(collision), m.ridge, m.ridge_width,
                               m.ridge_rise, m.inner, m.footprint, m.ridge_components, m.wall,
                               m.footprint_z, m.edge, m.nr, m.nangle, m.ncone, m.azimuthal_width,
                               m.picket, m.per_cone, cr === nothing ? nothing : Vector{R}(cr),
                               m.dome_width, m.dome_slices, R(m.ne_tip), m.spot_shift, m.reference,
                               Array{R,3}(e))
end

# Returns the ablator–wall collision time (Izumi 2018), 5.5 ns after the outer turn-on for
# the basecamp, scaled with the capsule–wall gap and the picket fluence ratio.
_collision_time(turn_on, radius, capsule_radius, picket_ratio) =
    turn_on + _BASECAMP.collision * (radius - capsule_radius) /
              (_BASECAMP.radius - _BASECAMP.capsule) * picket_ratio^-0.16

# Evaluates the wall radius R(z) of a HohlraumProfile at height z, carrying duals in z.
# At a radial step (z0 == z1, such as the rim of a recessed pocket), takes the outer radius.
function _bubble_profile_radius(p::HohlraumProfile, z)
    zv = ForwardDiff.value(z)
    zv <= p.z[1] && return p.r[1] + zero(z)
    zv >= p.z[end] && return p.r[end] + zero(z)
    rmax = zero(Float64)
    on_step = false
    for i in 1:length(p.z)-1
        z0, z1 = p.z[i], p.z[i+1]
        if z0 == z1 && zv == z0
            rmax = max(rmax, p.r[i], p.r[i+1])
            on_step = true
        elseif z0 < z1 && z0 <= zv <= z1 && !on_step
            return p.r[i] + (p.r[i+1] - p.r[i]) * (z - z0) / (z1 - z0)
        end
    end
    on_step && return rmax + zero(z)
    return p.r[end] + zero(z)
end

function _local_radius(m::BubbleAbsorption, z)
    p = m.profile          # a local variable lets the branch narrow the `Union` field
    return p === nothing ? m.radius : _bubble_profile_radius(p, z)
end

# Parses per-cone picket fluence ratios aligned with `fp`, or returns `nothing`.
_parse_cone_ratios(::Nothing, fp::Vector{Symbol}) = nothing
function _parse_cone_ratios(cr::AbstractVector{<:Real}, fp::Vector{Symbol})
    length(cr) == length(fp) ||
        throw(ArgumentError("cone_ratios has $(length(cr)) entries for $(length(fp)) footprint cones"))
    all(x -> ForwardDiff.value(x) > 0, cr) ||
        throw(ArgumentError("cone_ratios must be positive"))
    return cr
end
_cone_ratio_pairs(cr::NamedTuple) = pairs(cr)
_cone_ratio_pairs(cr) = cr

function _parse_cone_ratios(cr::Union{AbstractDict,NamedTuple,Tuple{Vararg{Pair}},AbstractVector{<:Pair}}, fp::Vector{Symbol})
    T = Float64
    for (_, v) in _cone_ratio_pairs(cr)
        v isa Real || throw(ArgumentError("cone_ratios values must be real numbers"))
        ForwardDiff.value(v) > 0 || throw(ArgumentError("cone_ratios must be positive"))
        T = promote_type(T, typeof(v))
    end
    out = ones(T, length(fp))
    for (k, v) in _cone_ratio_pairs(cr)
        sk = Symbol(k)
        idx = findfirst(==(sk), fp)
        idx === nothing && throw(ArgumentError("cone_ratios names $sk outside footprint $(Tuple(fp))"))
        out[idx] = v
    end
    return out
end

function _promote_bubble_params(speed, opacity, stagnation, collision, picket_ratio, ne_tip, ::Nothing)
    s0, τ0, xs0, tc0, E0, ne0 = promote(speed, opacity, stagnation, collision, picket_ratio, ne_tip)
    return s0, τ0, xs0, tc0, E0, ne0, nothing
end
function _promote_bubble_params(speed, opacity, stagnation, collision, picket_ratio, ne_tip, cr_raw::AbstractVector)
    s0, τ0, xs0, tc0, E0, ne0 = promote(speed, opacity, stagnation, collision, picket_ratio, ne_tip)
    S = promote_type(typeof(s0), eltype(cr_raw))
    return convert(S, s0), convert(S, τ0), convert(S, xs0), convert(S, tc0), convert(S, E0),
           convert(S, ne0), Vector{S}(cr_raw)
end

function BubbleAbsorption(; radius::Union{Nothing,Real} = nothing,
                          profile::Union{Nothing,HohlraumProfile} = nothing,
                          turn_on::Real = 0.0, delay::Real = _BUBBLE_DELAY,
                          speed::Real = _BUBBLE_SPEED, opacity::Real = _BUBBLE_OPACITY,
                          fill::Real = 0.3, picket_ratio::Real = 1.0,
                          density_exponent::Real = _BUBBLE_Q,
                          depth_exponent::Real = 0.5, x_ref::Real = 1.0,
                          stagnation::Union{Nothing,Real} = nothing,
                          stagnation_width::Union{Nothing,Real} = nothing,
                          capsule_radius::Real = _BASECAMP.capsule,
                          collision::Union{Nothing,Real} = nothing,
                          ridge::Real = 0.73, ridge_width::Real = 0.5, ridge_rise::Real = 0.2,
                          inner = (:inner23, :inner30), footprint = (:outer44, :outer50),
                          ridge_components = (:wall,),
                          wall::Union{Nothing,WallMotion} = nothing, footprint_z = nothing,
                          edge::Real = 0.05, nr::Integer = 12, nangle::Integer = 24,
                          ncone::Integer = 13, azimuthal_width::Real = Inf, picket = nothing,
                          per_cone::Bool = false, cone_ratios = nothing,
                          dome_width::Real = 0.0, dome_slices::Integer = 24,
                          ne_tip::Real = 0.0, spot_shift::Union{Nothing,Real} = nothing,
                          reference = nothing, reference_picket = nothing)
    if radius === nothing
        profile === nothing && throw(ArgumentError("radius or profile must be provided"))
        R0 = Float64(_bubble_profile_radius(profile, 0.0))
    else
        radius > 0 || throw(ArgumentError("radius must be positive"))
        R0 = Float64(radius)
    end
    stag = stagnation === nothing ? 0.80 * R0 : stagnation
    stag_w = stagnation_width === nothing ? 0.08 * R0 : Float64(stagnation_width)
    coll = collision === nothing ? _collision_time(turn_on, R0, capsule_radius, picket_ratio) : collision
    sh = spot_shift === nothing ? (ForwardDiff.value(ne_tip) > 0 ? _PLUME_SPOT_SHIFT : 0.0) : Float64(spot_shift)
    fill > 0 && ForwardDiff.value(picket_ratio) > 0 ||
        throw(ArgumentError("fill and picket_ratio must be positive"))
    edge > 0 || throw(ArgumentError("edge must be positive"))
    stag_w > 0 && ForwardDiff.value(stag) > stag_w ||
        throw(ArgumentError("stagnation must exceed stagnation_width > 0"))
    0 < ridge < 1 && ridge_width > 0 && ridge_rise > 0 ||
        throw(ArgumentError("need 0 < ridge < 1, ridge_width > 0, ridge_rise > 0"))
    nr >= 1 && nangle >= 1 && 1 <= ncone <= 16 || throw(ArgumentError("bad sampling counts"))
    azimuthal_width > 0 ||
        throw(ArgumentError("azimuthal_width must be positive (Inf for the axisymmetric bubble)"))
    dome_width >= 0 || throw(ArgumentError("dome_width must not be negative"))
    dome_slices >= 2 || throw(ArgumentError("dome_slices must be at least 2"))
    (dome_width > 0 && isfinite(azimuthal_width)) &&
        throw(ArgumentError("dome_width > 0 requires azimuthal_width = Inf"))
    ForwardDiff.value(ne_tip) >= 0 || throw(ArgumentError("ne_tip must not be negative"))
    sh >= 0 || throw(ArgumentError("spot_shift must not be negative"))
    (ForwardDiff.value(ne_tip) > 0 || sh > 0) && dome_width == 0 &&
        throw(ArgumentError("ne_tip > 0 and spot_shift > 0 require dome_width > 0"))
    fp = collect(Symbol, _symbols(footprint))
    cr = _parse_cone_ratios(cone_ratios, fp)
    pk = _picket_dict(picket)
    reference === nothing && reference_picket !== nothing &&
        throw(ArgumentError("reference_picket requires reference"))
    ref = reference === nothing ? nothing : _FootprintReference(reference, fp, _picket_dict(reference_picket))
    _check_reference(ref, azimuthal_width, pk)
    s, τ, xs, tc, E, ne0, cr_vec = _promote_bubble_params(speed, opacity, stag, coll, picket_ratio, ne_tip, cr)
    return BubbleAbsorption(R0, profile, Float64(turn_on), Float64(turn_on + delay), s, τ,
                            Float64(fill), E, Float64(density_exponent), Float64(depth_exponent),
                            Float64(x_ref), xs, stag_w, tc, Float64(ridge),
                            Float64(ridge_width), Float64(ridge_rise), collect(Symbol, _symbols(inner)),
                            fp, collect(Symbol, _symbols(ridge_components)), wall,
                            footprint_z === nothing ? nothing : Float64(abs(footprint_z)),
                            Float64(edge), Int(nr), Int(nangle), Int(ncone), Float64(azimuthal_width),
                            pk, per_cone, cr_vec, Float64(dome_width), Int(dome_slices),
                            ne0, sh, ref, nothing)
end

"""
    plume_bubble(; opacity = 0.219, dome_width = 0.9, dome_slices = 24,
                 per_cone = true, ne_tip = 0.0, spot_shift = nothing,
                 kwargs...) -> BubbleAbsorption

Constructs a 3D parabolic-dome chord-integrated [`BubbleAbsorption`](@ref) model. Instead
of attenuating inner beams at thin axial plane(s) with an empirical ``(x_{bub}/x_{ref})^p``
chord factor, each outer footprint cone launches a compact parabolic dome of axial
half-width `dome_width` (mm),

    x(z, t) = x_0(t) · max(0, 1 − ((z − z_c) / dome_width)²),

and inverse-bremsstrahlung optical depth is integrated along each inner spot ray's 3D
chord across `dome_slices` axial slices at local attenuation rate
``opacity · (fill/0.3)^q · (R(z)/(R(z) − x(z, t)))²`` (``\\mathrm{mm^{-1}}``).

With `ne_tip > 0` (``n_{e0}/n_c`` at 0.3 mg/cm³ before cylindrical convergence, where
`ne_tip = 0.036` corresponds to Kruer inverse bremsstrahlung in gold at ``T_e \\approx 3``
keV and ``Z \\approx 50`` at `opacity = 0.219` ``\\mathrm{mm^{-1}}``), each ray also
refracts radially inward off the dome gradient via ``d\\mathbf{p}/du =
-\\tfrac{1}{2}\\nabla(n_e/n_c)``, and surviving inner-beam aims shift axially (up to
`spot_shift` mm, defaulting to `1.8` mm when `ne_tip > 0`) to track differential iris spot
shadowing and inward ray deflection. Passing `spot_shift = 1.8` with `ne_tip = 0.0` models
geometric iris spot and ridge shadowing without refraction.

The defaults `dome_width = 0.9` mm (set by the NIF outer-spot axial footprint) and
`opacity = 0.219` ``\\mathrm{mm^{-1}}`` are *fitted* to the 2D HYDRA basecamp absorbed
fraction of Izumi et al., Phys. Plasmas 28, 022706 (2021), Fig. 10a
([`izumi2021_absorption`](@ref Briareus.Benchmarks.izumi2021_absorption)), achieving an rms
residual of 0.012 on the four HYDRA points and 0.020 against Eq. 6 of that paper. All
other keywords match [`BubbleAbsorption`](@ref).
"""
plume_bubble(; opacity::Real = _PLUME_OPACITY, dome_width::Real = _PLUME_WIDTH,
             dome_slices::Integer = 24, per_cone::Bool = true, ne_tip::Real = 0.0,
             spot_shift::Union{Nothing,Real} = nothing, kwargs...) =
    BubbleAbsorption(; opacity, dome_width, dome_slices, per_cone, ne_tip, spot_shift, kwargs...)

# Returns the picket powers by beam name, or nothing.
function _picket_dict(p)
    p === nothing && return nothing
    d = Dict{String,Float64}(String(k) => Float64(v) for (k, v) in pairs(p))
    all(>=(0), values(d)) || throw(ArgumentError("picket powers must be nonnegative"))
    return d
end

struct _KeepBubble end
_keep_bubble(::_KeepBubble, default) = default
_keep_bubble(val, _) = val

"""
    remake(m::BubbleAbsorption; speed = m.speed, opacity = m.opacity,
           stagnation = m.stagnation, picket_ratio = m.picket_ratio, collision,
           azimuthal_width = m.azimuthal_width, picket = m.picket,
           per_cone = m.per_cone, cone_ratios = m.cone_ratios,
           dome_width = m.dome_width, dome_slices = m.dome_slices,
           ne_tip = m.ne_tip, spot_shift = m.spot_shift,
           profile = m.profile, reference, reference_picket)

Returns a modified copy of `m` with updated calibration parameters, picket fluence ratio
`picket_ratio`, azimuthal localization, per-cone settings, dome and refraction parameters,
or wall `profile`. Updating `picket_ratio` rescales `collision` by default via
`turn_on + (m.collision - turn_on) * (E / m.picket_ratio)^-0.16`, preserving the stored
value when `E` is unchanged and keeping `Inf` unchanged; passing an explicit `collision`
sets it directly. Calibration arguments, `picket_ratio`, `ne_tip`, and `cone_ratios` accept
ForwardDiff dual numbers. The reference footprint of `m` is preserved unless `reference` or
`reference_picket` is passed, and `reference_picket` applies to the stored reference beams
when `reference` is omitted.

A bubble resolved by [`linked_bubble`](@ref) with a finite `azimuthal_width` also contains
the local picket fluence of its beams. Changing `azimuthal_width`, `picket`, `per_cone`,
`cone_ratios`, or the reference removes it, and the kernel sum applies again.
"""
function remake(m::BubbleAbsorption; speed = _KeepBubble(), opacity = _KeepBubble(),
                stagnation = _KeepBubble(), picket_ratio = _KeepBubble(),
                collision = _KeepBubble(), azimuthal_width = _KeepBubble(),
                picket = _KeepBubble(), per_cone = _KeepBubble(),
                cone_ratios = _KeepBubble(), dome_width = _KeepBubble(),
                dome_slices = _KeepBubble(), ne_tip = _KeepBubble(),
                spot_shift = _KeepBubble(), profile = _KeepBubble(),
                reference = _KeepBubble(), reference_picket = _KeepBubble())
    s_in = _keep_bubble(speed, m.speed)
    τ_in = _keep_bubble(opacity, m.opacity)
    xs_in = _keep_bubble(stagnation, m.stagnation)
    E_in = _keep_bubble(picket_ratio, m.picket_ratio)
    ne_in = _keep_bubble(ne_tip, m.ne_tip)
    tc_in = collision isa _KeepBubble ? _rescaled_collision(m, E_in) : collision
    aw = Float64(_keep_bubble(azimuthal_width, m.azimuthal_width))
    dw = Float64(_keep_bubble(dome_width, m.dome_width))
    ds = Int(_keep_bubble(dome_slices, m.dome_slices))
    pc = Bool(_keep_bubble(per_cone, m.per_cone))
    sh = spot_shift isa _KeepBubble ?
         ((!(ne_tip isa _KeepBubble) && ForwardDiff.value(ne_in) > 0 && m.spot_shift == 0) ? _PLUME_SPOT_SHIFT : m.spot_shift) :
         Float64(spot_shift)
    prof = _keep_bubble(profile, m.profile)
    aw > 0 ||
        throw(ArgumentError("azimuthal_width must be positive (Inf for the axisymmetric bubble)"))
    dw >= 0 || throw(ArgumentError("dome_width must not be negative"))
    ds >= 2 || throw(ArgumentError("dome_slices must be at least 2"))
    (dw > 0 && isfinite(aw)) &&
        throw(ArgumentError("dome_width > 0 requires azimuthal_width = Inf"))
    ForwardDiff.value(ne_in) >= 0 || throw(ArgumentError("ne_tip must not be negative"))
    sh >= 0 || throw(ArgumentError("spot_shift must not be negative"))
    (ForwardDiff.value(ne_in) > 0 || sh > 0) && dw == 0 &&
        throw(ArgumentError("ne_tip > 0 and spot_shift > 0 require dome_width > 0"))
    cr = cone_ratios isa _KeepBubble ? m.cone_ratios : _parse_cone_ratios(cone_ratios, m.footprint)
    pk = picket isa _KeepBubble ? m.picket : _picket_dict(picket)
    ref = _remake_reference(m, reference, reference_picket)
    _check_reference(ref, aw, pk)
    s, τ, xs, tc, E, ne0, cr_vec = _promote_bubble_params(s_in, τ_in, xs_in, tc_in, E_in, ne_in, cr)
    out = BubbleAbsorption(m.radius, prof, m.turn_on, m.launch, s, τ, m.fill, E,
                           m.density_exponent, m.depth_exponent, m.x_ref, xs,
                           m.stagnation_width, tc, m.ridge, m.ridge_width, m.ridge_rise,
                           m.inner, m.footprint, m.ridge_components, m.wall, m.footprint_z,
                           m.edge, m.nr, m.nangle, m.ncone, aw,
                           pk, pc, cr_vec, dw, ds, ne0, sh, ref, nothing)
    # The local fluence depends on these arguments, so changing one returns to the kernel sum.
    fl = m.fluence
    same = azimuthal_width isa _KeepBubble && picket isa _KeepBubble && per_cone isa _KeepBubble &&
           cone_ratios isa _KeepBubble && reference isa _KeepBubble && reference_picket isa _KeepBubble
    return same && fl !== nothing ? _with_fluence(out, fl) : out
end

# Returns the reference footprint of a remade bubble.
function _remake_reference(m::BubbleAbsorption, reference, reference_picket)
    old = m.reference
    if reference isa _KeepBubble
        reference_picket isa _KeepBubble && return old
        old === nothing && throw(ArgumentError("reference_picket requires reference"))
        return _FootprintReference(old, _picket_dict(reference_picket))
    end
    pk = reference_picket isa _KeepBubble ? nothing : _picket_dict(reference_picket)
    reference === nothing && pk !== nothing && throw(ArgumentError("reference_picket requires reference"))
    return reference === nothing ? nothing : _FootprintReference(reference, m.footprint, pk)
end

# Returns the collision time at picket ratio E, scaled from the stored time
# (t_c − turn_on ∝ E^-0.16). It is identical to the stored value when E is the stored
# ratio or the ridge stop is off.
function _rescaled_collision(m::BubbleAbsorption, E)
    ForwardDiff.value(E) > 0 || throw(ArgumentError("picket_ratio must be positive"))
    (E === m.picket_ratio || isinf(m.collision)) && return m.collision + zero(E)
    return m.turn_on + (m.collision - m.turn_on) * (E / m.picket_ratio)^-0.16
end

function Base.show(io::IO, m::BubbleAbsorption)
    @printf(io, "BubbleAbsorption(R = %.3g mm, v_b = %.3g mm/ns from %.3g ns, τ_b = %.3g, x_max = %.3g mm, ridge from %.3g ns, %s → %s)",
            m.radius, ForwardDiff.value(bubble_speed(m)), m.launch, ForwardDiff.value(m.opacity),
            ForwardDiff.value(m.stagnation), ForwardDiff.value(m.collision),
            join(m.inner, "/"), join(m.footprint, "/"))
    m.profile !== nothing && print(io, " [profile]")
    m.per_cone && print(io, " [per-cone]")
    m.dome_width > 0 && @printf(io, " [dome %.3g mm]", m.dome_width)
    ForwardDiff.value(m.ne_tip) > 0 && @printf(io, " [ne_tip = %.3g]", ForwardDiff.value(m.ne_tip))
    isfinite(m.azimuthal_width) && @printf(io, " [σ_φ = %.3g°]", m.azimuthal_width)
    m.fluence !== nothing && print(io, " [local fluence]")
end

"Bubble tip speed (mm/ns): `speed · picket_ratio^0.2 · (fill/0.3)^-0.2`."
bubble_speed(m::BubbleAbsorption) = m.speed * m.picket_ratio^0.2 * (m.fill / 0.3)^-0.2

# Stagnates ballistic depth `x_bal` at local wall radius `R_loc`, scaling the waist
# `stagnation` and `stagnation_width` proportionally when `R_loc != m.radius`.
function _stagnate_at(m::BubbleAbsorption, x_bal, R_loc)
    R_loc == m.radius && return _stagnate(x_bal, m.stagnation, m.stagnation_width)
    scale = R_loc / m.radius
    return _stagnate(x_bal, m.stagnation * scale, m.stagnation_width * scale)
end

function _depth_at(m::BubbleAbsorption, t, ratio_scale, R_loc)
    f = ForwardDiff.value(ratio_scale) > 0 ? ratio_scale^0.2 : zero(ratio_scale)
    x_bal = bubble_speed(m) * f * max(zero(t), t - m.launch)
    return _stagnate_at(m, x_bal, R_loc)
end

"""
    bubble_depth(m::BubbleAbsorption, t)

Bubble tip displacement from the initial wall (mm) at time `t` (ns) for the waist radius
`m.radius`. Displacement is ballistic ``v_b (t - t_L)`` up to the knee
`stagnation − stagnation_width` and approaches `stagnation` smoothly as
`stagnation − w·exp(−(x − knee)/w)` beyond it (``C^1`` at the knee).
"""
function bubble_depth(m::BubbleAbsorption, t)
    x = bubble_speed(m) * max(zero(t), t - m.launch)
    return _stagnate(x, m.stagnation, m.stagnation_width)
end

"""
    ridge_fraction(m::BubbleAbsorption, t) -> g

Fraction of the transmitted inner-beam power that stops at the ablator–wall ridge at time
`t` (ns). Evaluated as a ``C^1`` cubic smoothstep from 0 at `collision − ridge_rise` to 1
at `collision + ridge_rise`, and 0 throughout when `collision = Inf`.
"""
function ridge_fraction(m::BubbleAbsorption, t)
    s = (t - m.collision + m.ridge_rise) / (2 * m.ridge_rise)
    s <= 0 && return zero(s)
    s >= 1 && return one(s)
    return s^2 * (3 - 2s)
end

"""
    bubble_transmission(m::BubbleAbsorption, t) -> T_b

Transmission of the thin-plane bubble at the waist radius for clipped inner-beam light at
time `t` (ns); see [`BubbleAbsorption`](@ref). Equals 1 before launch and 0 once the tip
reaches the axis.
"""
bubble_transmission(m::BubbleAbsorption, t) = _transmission_at(m, bubble_depth(m, t), m.radius)

# Returns thin-plane transmission at depth x (mm) for local initial wall radius R.
_transmission(m::BubbleAbsorption, x) = _transmission_at(m, x, m.radius)
function _transmission_at(m::BubbleAbsorption, x, R)
    ForwardDiff.value(x) <= 0 && return one(x + zero(R))
    ForwardDiff.value(x) >= ForwardDiff.value(R) && return zero(x + zero(R))
    return exp(-m.opacity * (m.fill / 0.3)^m.density_exponent * (x / m.x_ref)^m.depth_exponent *
               (R / (R - x))^2)
end

# Hemisphere of a beam: +1 for ports above the equator.
_hemisphere(b::Beam) = b.port[3] >= 0 ? 1 : -1

# Returns the point at which the axis of beam `b` reaches the cylinder of radius `R` at
# the far crossing (or the closest approach to the axis when the ray misses the cylinder,
# avoiding a square-root singularity in dual partials).
function _axis_wall_point(b::Beam, R)
    k = direction(b)
    a = b.aim
    kk = k[1]^2 + k[2]^2
    kk == 0 && return SVector(a[1], a[2], a[3]) * one(R)
    ak = a[1] * k[1] + a[2] * k[2]
    aa = a[1]^2 + a[2]^2
    disc = ak^2 - kk * (aa - R^2)
    s = (ForwardDiff.value(disc) > 0 ? -ak + sqrt(disc) : -ak) / kk
    return a + s * k
end
_axis_wall_z(b::Beam, R) = _axis_wall_point(b, R)[3]

# Intersects the axis of beam `b` with a `HohlraumProfile` shifted inward by `dr`, taking
# the far forward crossing (`s > 0`) across cylindrical, conical-frustum, and radial-step
# sections. Falls back to the end cylinder if the axis passes beyond the profile ends.
function _axis_profile_point(b::Beam, p::HohlraumProfile, dr)
    k = direction(b)
    a = b.aim
    T = promote_type(eltype(a), typeof(dr))
    best_s = zero(T)
    has_hit = false
    kk_xy = k[1]^2 + k[2]^2
    ak_xy = a[1] * k[1] + a[2] * k[2]
    aa_xy = a[1]^2 + a[2]^2
    for i in 1:length(p.z)-1
        z0, z1 = p.z[i], p.z[i+1]
        r0 = max(p.r[i] - dr, 1e-6)
        r1 = max(p.r[i+1] - dr, 1e-6)
        if z0 == z1
            abs(k[3]) > 1e-12 || continue
            s = (z0 - a[3]) / k[3]
            sv = ForwardDiff.value(s)
            sv > 0 || continue
            qx, qy = a[1] + s * k[1], a[2] + s * k[2]
            rv = hypot(ForwardDiff.value(qx), ForwardDiff.value(qy))
            rlo, rhi = minmax(ForwardDiff.value(r0), ForwardDiff.value(r1))
            if rlo <= rv <= rhi && (!has_hit || sv > ForwardDiff.value(best_s))
                best_s = T(s)
                has_hit = true
            end
        elseif r0 == r1
            kk_xy > 0 || continue
            disc = ak_xy^2 - kk_xy * (aa_xy - r0^2)
            ForwardDiff.value(disc) > 0 || continue
            sq = sqrt(disc)
            for s in ((-ak_xy - sq) / kk_xy, (-ak_xy + sq) / kk_xy)
                sv = ForwardDiff.value(s)
                sv > 0 || continue
                zv = ForwardDiff.value(a[3] + s * k[3])
                if z0 <= zv <= z1 && (!has_hit || sv > ForwardDiff.value(best_s))
                    best_s = T(s)
                    has_hit = true
                end
            end
        else
            μ = (r1 - r0) / (z1 - z0)
            Ra = r0 + μ * (a[3] - z0)
            Rk = μ * k[3]
            A = kk_xy - Rk^2
            B = ak_xy - Ra * Rk
            C = aa_xy - Ra^2
            if abs(ForwardDiff.value(A)) > 1e-12
                disc = B^2 - A * C
                ForwardDiff.value(disc) > 0 || continue
                sq = sqrt(disc)
                for s in ((-B - sq) / A, (-B + sq) / A)
                    sv = ForwardDiff.value(s)
                    sv > 0 || continue
                    zv = ForwardDiff.value(a[3] + s * k[3])
                    if z0 <= zv <= z1 && (!has_hit || sv > ForwardDiff.value(best_s))
                        best_s = T(s)
                        has_hit = true
                    end
                end
            elseif abs(ForwardDiff.value(B)) > 1e-12
                s = -C / (2B)
                sv = ForwardDiff.value(s)
                zv = ForwardDiff.value(a[3] + s * k[3])
                if sv > 0 && z0 <= zv <= z1 && (!has_hit || sv > ForwardDiff.value(best_s))
                    best_s = T(s)
                    has_hit = true
                end
            end
        end
    end
    has_hit && return a + best_s * k
    end_r = max((k[3] >= 0 ? p.r[end] : p.r[1]) - dr, 1e-6)
    return _axis_wall_point(b, end_r)
end

# Wall hit point of a footprint beam on the (possibly moving and profiled) wall at time `t`.
function _footprint_wall_point(m::BubbleAbsorption, b::Beam, t)
    prof, wall = m.profile, m.wall
    dr = wall === nothing ? 0.0 : wall_displacement(wall, t)
    prof === nothing && return _axis_wall_point(b, max(m.radius - dr, 1e-6))
    return _axis_profile_point(b, prof, dr)
end

# Initial-wall hit point (at t = 0, without wall motion), used for azimuthal kernel centers.
function _initial_wall_point(m::BubbleAbsorption, b::Beam)
    prof = m.profile
    prof === nothing && return _axis_wall_point(b, m.radius)
    return _axis_profile_point(b, prof, 0.0)
end

# Returns the angle d wrapped to [-π, π].
_wrap_angle(d) = d - 2π * round(_fvalue(d) / 2π)

# Bins of azimuth of the azimuthal bubble, φ_k = 2π (k − 1)/n.
const _AZIMUTH_BINS = 360

# Returns the picket weight of a footprint beam: its picket power, or 1 without one.
_picket_weight(::Nothing, b::Beam) = 1.0
function _picket_weight(p::Dict{String,Float64}, b::Beam)
    w = get(p, b.name, nothing)
    w === nothing && throw(ArgumentError("no picket power for the footprint beam $(b.name)"))
    return w
end

# Sum of picket weights for beams in `groups` in hemisphere `h`.
function _hemisphere_picket_sum(m::BubbleAbsorption, beams, h, groups = m.footprint)
    s = 0.0
    for b in beams
        (b.group in groups && _hemisphere(b) == h) || continue
        s += _picket_weight(m.picket, b)
    end
    return s
end

# Cone ratio e_c for footprint cone `c` (`1` when `cone_ratios === nothing`).
function _cone_ratio(m::BubbleAbsorption{S}, c::Symbol) where {S}
    cr = m.cone_ratios
    cr === nothing && return one(S)
    idx = findfirst(==(c), m.footprint)
    return idx === nothing ? one(S) : cr[idx]
end

# The azimuthal bubble of one footprint plane on `_AZIMUTH_BINS` bins: tip depth, tip
# radius, absorbed fraction, transfer shares (bin × receiver), and signed height `z`. `flat`
# marks a height that is the same in every bin.
struct _AzimuthalPlane{T,Tw}
    depth::Vector{T}
    rho::Vector{T}
    absorb::Vector{T}
    W::Matrix{Tw}
    z::Vector{T}
    flat::Bool
end

# Returns the azimuthal bubble for receiver indices `rec` of the cones `groups` in
# hemisphere `h`, with mean height `z0`, cone fluence factor `cone_e`, and chord exponent
# `chord_w`. The kernel sum is normalized by its azimuthal mean over the reference
# footprint, so beams that are missing from `beams` do not change the bubble far from them.
# A local fluence (`m.fluence`) replaces both the kernel sum and `cone_e`. Receiver
# transfer shares `W` weight each Gaussian kernel by its picket weight when `m.picket` is set, so zero-picket beams receive zero transferred power and active beams
# share continuously. The local height is the mean of the receiver heights under the same
# shares. When all picket weights in `rec` are zero (`Fm == 0`), depth, absorption, and
# transfer are zero.
function _azimuthal_bubble(m::BubbleAbsorption, beams::AbstractVector{Beam{Sb}}, rec::Vector{Int},
                           t, z0, groups, h, cone_e = one(m.picket_ratio),
                           chord_w::Float64 = 1.0) where {Sb<:Real}
    σ = deg2rad(m.azimuthal_width)
    n = _AZIMUTH_BINS
    nr = length(rec)
    φr = Vector{Sb}(undef, nr)
    zr = Vector{Sb}(undef, nr)
    w = Vector{Float64}(undef, nr)
    flat = m.footprint_z !== nothing
    for j in 1:nr
        b = beams[rec[j]]
        p = _initial_wall_point(m, b)
        φr[j] = atan(p[2], p[1])
        zr[j] = flat ? zero(Sb) : _footprint_wall_point(m, b, t)[3]
        w[j] = _picket_weight(m.picket, b)
    end
    K = Matrix{Sb}(undef, n, nr)
    F = zeros(Sb, n)
    inv_2σ2 = 1 / (2σ^2)
    for j in 1:nr
        φj = φr[j]
        wj = w[j]
        for k in 1:n
            kv = exp(-_wrap_angle(2π * (k - 1) / n - φj)^2 * inv_2σ2)
            K[k, j] = kv
            F[k] += kv * wj
        end
    end
    # The azimuthal mean over the reference, whose beams have the kernel mean of those here.
    ref = m.reference::_FootprintReference
    wsum = sum(w)
    Fm = wsum > 0 ? (sum(F) / n) * (_reference_sum(ref, groups, h) / wsum) : zero(Sb)
    Te = promote_type(Sb, typeof(m.picket_ratio), typeof(z0), typeof(_local_radius(m, z0)), typeof(cone_e))
    if ForwardDiff.value(Fm) <= 0
        z = zeros(Te, n)
        return _AzimuthalPlane{Te,Sb}(z, fill(Te(_local_radius(m, z0)), n), copy(z), zeros(Sb, n, nr),
                                      fill(Te(z0), n), true)
    end
    W = Matrix{Sb}(undef, n, nr)
    zφ = fill(Te(z0), n)
    has_pk = m.picket !== nothing
    for k in 1:n
        srow = zero(Sb)
        for j in 1:nr
            vkw = has_pk ? K[k, j] * w[j] : K[k, j]
            W[k, j] = vkw
            srow += vkw
        end
        if ForwardDiff.value(srow) <= 0      # every kernel underflows in a wide gap
            W[k, :] .= zero(Sb)
            continue
        end
        invs = inv(srow)
        zk = zero(Sb)
        for j in 1:nr
            W[k, j] *= invs
            zk += W[k, j] * zr[j]
        end
        flat || (zφ[k] = Te(zk))
    end
    v = bubble_speed(m) * max(zero(t), t - m.launch)
    fl = m.fluence
    hi = h > 0 ? 1 : 2
    ci = 1
    if fl !== nothing && m.per_cone
        i = findfirst(in(groups), m.footprint)
        i === nothing || (ci = i)
    end
    x = Vector{Te}(undef, n)
    rho = Vector{Te}(undef, n)
    absorb = Vector{Te}(undef, n)
    for k in 1:n
        R_loc = _local_radius(m, zφ[k])
        ratio = Te(fl === nothing ? cone_e * (F[k] / Fm) : fl[k, hi, ci])
        fac = ForwardDiff.value(ratio) > 0 ? ratio^0.2 : zero(ratio)
        xk = Te(_stagnate_at(m, v * fac, R_loc))
        x[k] = xk
        rho[k] = Te(R_loc - xk)
        absorb[k] = Te(1 - _transmission_at(m, xk, R_loc)^chord_w)
    end
    return _AzimuthalPlane{Te,Sb}(x, rho, absorb, W, zφ, flat)
end

# Returns the lower and upper bins of the azimuth of (qx, qy) and the weight of the upper.
function _azimuth_bin(qx, qy, n)
    u = atan(qy, qx) * (n / 2π)          # linear in the bins, periodic
    _fvalue(u) < 0 && (u += n)
    i = floor(Int, _fvalue(u))
    return mod(i, n) + 1, mod(i + 1, n) + 1, u - i
end

const _PLANE_PASSES = 8

# Returns the point (x, y) at which the ray from `p` along `d` crosses the plane `az`, and
# its bins as in `_azimuth_bin`. The height of the plane varies with azimuth, so the
# crossing starts at the mean height `z0` and is iterated `_PLANE_PASSES` times. On a NIF
# pointing with one outer quad moved by 1 mm along the axis, the last step is 0.3 µm.
function _plane_crossing(p, d, z0, az::_AzimuthalPlane)
    n = length(az.z)
    s = (z0 - p[3]) / d[3]
    qx, qy = p[1] + s * d[1], p[2] + s * d[2]
    i0, i1, α = _azimuth_bin(qx, qy, n)
    az.flat && return qx, qy, i0, i1, α
    for _ in 1:_PLANE_PASSES
        s = ((1 - α) * az.z[i0] + α * az.z[i1] - p[3]) / d[3]
        qx, qy = p[1] + s * d[1], p[2] + s * d[2]
        i0, i1, α = _azimuth_bin(qx, qy, n)
    end
    return qx, qy, i0, i1, α
end

# Returns the clipped fraction of beam `b` in the plane `z` of the azimuthal bubble `az`,
# and adds the power fraction absorbed in each azimuth bin to `A`.
function _iris_azimuthal!(A, b::Beam, z, az, m::BubbleAbsorption)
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
    f = zero(eltype(A))
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci), r in radii, j in eachindex(cs)
        p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
        qx, qy, i0, i1, α = _plane_crossing(p, d, z, az)
        c = wj * w * _logistic((sqrt(qx^2 + qy^2) - ((1 - α) * az.rho[i0] + α * az.rho[i1])) / edge)
        ab = c * ((1 - α) * az.absorb[i0] + α * az.absorb[i1])
        f += c
        A[i0] += (1 - α) * ab
        A[i1] += α * ab
    end
    return f
end

# Returns the single-plane azimuthal bubble at time `t`.
function _azimuthal_fractions(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, t, ::Type{Tf}) where {Tf}
    nb = length(beams)
    clipped, absorbed, M = zeros(Tf, nb), zeros(Tf, nb), zeros(Tf, nb, nb)
    depth = Union{Nothing,Vector{Tf}}[nothing, nothing]
    A = zeros(Tf, _AZIMUTH_BINS)
    for (hi, h) in enumerate((1, -1))
        z = _footprint_z(m, beams, h, t)
        rec = [j for (j, b) in enumerate(beams) if b.group in m.footprint && _hemisphere(b) == h]
        (z === nothing || isempty(rec) || _hemisphere_picket_sum(m, beams, h) <= 0) && continue
        az = _azimuthal_bubble(m, beams, rec, t, z, m.footprint, h)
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

# Returns the picket-weighted footprint plane height in hemisphere `h` (signed) for
# footprint groups `groups`, or `nothing` without active footprint beams.
function _footprint_z(m::BubbleAbsorption, beams::AbstractVector{Beam{Sb}}, h, t,
                      groups = m.footprint) where {Sb<:Real}
    fz = m.footprint_z
    if fz !== nothing
        # When `picket` is given and all footprint beams in hemisphere `h` have zero picket
        # power, no bubble was launched in that hemisphere.
        (m.picket !== nothing && any(b -> b.group in groups && _hemisphere(b) == h, beams) &&
         _hemisphere_picket_sum(m, beams, h, groups) <= 0) && return nothing
        return h * fz
    end
    num = zero(Sb)
    den = 0.0
    for b in beams
        (b.group in groups && _hemisphere(b) == h) || continue
        w = _picket_weight(m.picket, b)
        w > 0 || continue
        z = _footprint_wall_point(m, b, t)[3]
        num += w * z
        den += w
    end
    den > 0 || return nothing
    return num / den
end

# Collects active cone planes in hemisphere `h` ordered from the entrance hole toward the
# waist (`|z|` descending): `(; cones, recs, zs, weights, ratios, share_vecs)`.
function _active_cones(m::BubbleAbsorption, beams::AbstractVector{Beam{Sb}}, h, t,
                       ::Type{Tf}) where {Sb<:Real,Tf}
    cones = Symbol[]
    recs = Vector{Int}[]
    zs = Tf[]
    picket_sums = Float64[]
    ratios = Tf[]
    share_vecs = Vector{Float64}[]
    groups_iter = m.per_cone ? m.footprint : Symbol[:_combined]
    for c in groups_iter
        # Julia 1.10 inferred filtered comprehensions here as `Vector`, so explicit loops
        # build `rec` and `ws`.
        gs = c === :_combined ? m.footprint : Symbol[c]
        rec = Int[]
        for (j, b) in enumerate(beams)
            (b.group in gs && _hemisphere(b) == h) && push!(rec, j)
        end
        isempty(rec) && continue
        ws = Vector{Float64}(undef, length(rec))
        for (i, j) in enumerate(rec)
            ws[i] = _picket_weight(m.picket, beams[j])
        end
        wsum = sum(ws)
        wsum > 0 || continue
        zc = _footprint_z(m, beams, h, t, gs)
        zc === nothing && continue
        ec = c === :_combined ? one(Tf) : Tf(_cone_ratio(m, c))
        push!(cones, c)
        push!(recs, rec)
        push!(zs, Tf(zc))
        push!(picket_sums, wsum)
        push!(ratios, ec)
        push!(share_vecs, m.picket === nothing ? fill(1.0 / length(rec), length(rec)) : ws ./ wsum)
    end
    if length(cones) > 1
        ord = sortperm([abs(ForwardDiff.value(z)) for z in zs]; rev = true)
        cones, recs, zs = cones[ord], recs[ord], zs[ord]
        picket_sums, ratios, share_vecs = picket_sums[ord], ratios[ord], share_vecs[ord]
    end
    # The optical-depth shares of the azimuthal planes are those of the reference, since the
    # local fluence already contains the gap of a missing beam.
    if m.per_cone && isfinite(m.azimuthal_width)
        ref = m.reference::_FootprintReference
        tot_ref = _reference_sum(ref, m.footprint, h)
        weights = Float64[tot_ref > 0 ? _reference_sum(ref, (c,), h) / tot_ref : 0.0 for c in cones]
    else
        tot_w = sum(picket_sums; init = 0.0)
        weights = tot_w > 0 ? [w / tot_w for w in picket_sums] : Float64[]
    end
    return (; cones, recs, zs, weights, ratios, share_vecs)
end

# Per-cone multi-plane clipping and absorption (axisymmetric and azimuthal).
function _per_cone_fractions(m::BubbleAbsorption, beams::AbstractVector{Beam{Sb}}, t,
                             ::Type{Tf}) where {Sb<:Real,Tf}
    nb = length(beams)
    clipped, absorbed, M = zeros(Tf, nb), zeros(Tf, nb), zeros(Tf, nb, nb)
    depth = Union{Nothing,Vector{Tf}}[nothing, nothing]
    cs = [cos(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    sn = [sin(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    az_on = isfinite(m.azimuthal_width)
    for (hi, h) in enumerate((1, -1))
        ac = _active_cones(m, beams, h, t, Tf)
        nc = length(ac.cones)
        nc == 0 && continue
        if az_on
            azs = Vector{_AzimuthalPlane{Tf,Sb}}(undef, nc)
            d_mean = zeros(Tf, _AZIMUTH_BINS)
            Ak = Vector{Vector{Tf}}(undef, nc)
            for k in 1:nc
                azk = _azimuthal_bubble(m, beams, ac.recs[k], t, ac.zs[k], (ac.cones[k],), h,
                                        ac.ratios[k], ac.weights[k])
                azs[k] = azk
                d_mean .+= ac.weights[k] .* azk.depth
                Ak[k] = zeros(Tf, _AZIMUTH_BINS)
            end
            depth[hi] = d_mean
            for (i, b) in enumerate(beams)
                (b.group in m.inner && _hemisphere(b) == h) || continue
                for k in 1:nc
                    fill!(Ak[k], zero(Tf))
                end
                clipped[i] = _per_cone_ray_azimuthal!(Ak, b, ac.zs, azs, cs, sn, m)
                ab_sum = zero(Tf)
                for k in 1:nc
                    ab_sum += sum(Ak[k])
                    M[i, ac.recs[k]] .+= vec(Ak[k]' * azs[k].W)
                end
                absorbed[i] = ab_sum
            end
        else
            ρc = Vector{Tf}(undef, nc)
            αc = Vector{Tf}(undef, nc)
            for k in 1:nc
                Rk = _local_radius(m, ac.zs[k])
                xk = _depth_at(m, t, ac.ratios[k], Rk)
                ρc[k] = Rk - xk
                αc[k] = 1 - _transmission_at(m, xk, Rk)^ac.weights[k]
            end
            gains = zeros(Tf, nc)
            for (i, b) in enumerate(beams)
                (b.group in m.inner && _hemisphere(b) == h) || continue
                fill!(gains, zero(Tf))
                clipped[i] = _per_cone_ray_axisym!(gains, b, ac.zs, ρc, αc, cs, sn, m)
                absorbed[i] = sum(gains)
                for k in 1:nc, (rj, sj) in zip(ac.recs[k], ac.share_vecs[k])
                    M[i, rj] += gains[k] * sj
                end
            end
        end
    end
    return (; clipped, absorbed, M, depth = (depth[1], depth[2]))
end

function _per_cone_ray_axisym!(gains::Vector{Tf}, b::Beam, zs, ρc, αc, cs, sn,
                               m::BubbleAbsorption) where {Tf}
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, m.ncone)
    foci = _cone_foci(b, length(ds))
    sp = b.spot
    f = _per_cone_component_axisym!(gains, foci, e1, e2, ds, wd, sp.a, sp.b,
                                    _equal_power_radii(sp.order, m.nr), cs, sn, zs, ρc, αc,
                                    m.edge, 1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        f += _per_cone_component_axisym!(gains, foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                                         _equal_power_radii(sp.halo_order, m.nr), cs, sn, zs,
                                         ρc, αc, m.edge, sp.halo)
    end
    return f
end

function _per_cone_component_axisym!(gains::Vector{Tf}, foci, e1, e2, ds, wd, a, b, radii,
                                     cs, sn, zs, ρc, αc, edge, scale) where {Tf}
    nc = length(zs)
    f = zero(Tf)
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci), r in radii, j in eachindex(cs)
        p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
        w0 = wj * w
        rem_w = Tf(w0)
        unclipped = one(Tf)
        for k in 1:nc
            s = (zs[k] - p[3]) / d[3]
            qx, qy = p[1] + s * d[1], p[2] + s * d[2]
            ck = _logistic((sqrt(qx^2 + qy^2) - ρc[k]) / edge)
            unclipped *= 1 - ck
            loss = rem_w * ck * αc[k]
            gains[k] += loss
            rem_w -= loss
        end
        f += w0 * (1 - unclipped)
    end
    return f
end

function _per_cone_ray_azimuthal!(Ak, b::Beam, zs, azs, cs, sn, m::BubbleAbsorption)
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, m.ncone)
    foci = _cone_foci(b, length(ds))
    sp = b.spot
    f = _per_cone_component_azimuthal!(Ak, foci, e1, e2, ds, wd, sp.a, sp.b,
                                       _equal_power_radii(sp.order, m.nr), cs, sn, zs, azs,
                                       m.edge, 1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        f += _per_cone_component_azimuthal!(Ak, foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                                            _equal_power_radii(sp.halo_order, m.nr), cs, sn,
                                            zs, azs, m.edge, sp.halo)
    end
    return f
end

function _per_cone_component_azimuthal!(Ak::Vector{Vector{Tf}}, foci, e1, e2, ds, wd, a, b,
                                        radii, cs, sn, zs, azs, edge, scale) where {Tf}
    nc = length(zs)
    f = zero(Tf)
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci), r in radii, j in eachindex(cs)
        p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
        w0 = wj * w
        rem_w = Tf(w0)
        unclipped = one(Tf)
        for k in 1:nc
            az = azs[k]
            qx, qy, i0, i1, α = _plane_crossing(p, d, zs[k], az)
            ρ_loc = (1 - α) * az.rho[i0] + α * az.rho[i1]
            ab_loc = (1 - α) * az.absorb[i0] + α * az.absorb[i1]
            ck = _logistic((sqrt(qx^2 + qy^2) - ρ_loc) / edge)
            unclipped *= 1 - ck
            loss = rem_w * ck * ab_loc
            Ak[k][i0] += (1 - α) * loss
            Ak[k][i1] += α * loss
            rem_w -= loss
        end
        f += w0 * (1 - unclipped)
    end
    return f
end

function _eval_dome_F(z, zs::Vector{Tf}, es::Vector{Tf}, Lz::Float64) where {Tf}
    acc = zero(Tf)
    for k in eachindex(zs)
        dzk = z - zs[k]
        if abs(ForwardDiff.value(dzk)) < Lz
            acc += es[k] * (1 - (dzk / Lz)^2)
        end
    end
    return acc
end

# Exact analytic maximum of `F(z) = sum_k e_k * max(0, 1 - ((z - z_k)/Lz)^2)`.
# On any sub-interval between the breakpoints `z_k ± Lz`, `F(z)` is a downward parabola
# whose vertex lies at the weighted centroid `(sum_{k in S} e_k z_k) / (sum_{k in S} e_k)`.
function _parabolic_dome_peak(zs::Vector{Tf}, es::Vector{Tf}, Lz::Float64) where {Tf}
    nc = length(zs)
    nc == 1 && return es[1]
    best = _eval_dome_F(zs[1], zs, es, Lz)
    for k in 2:nc
        v = _eval_dome_F(zs[k], zs, es, Lz)
        ForwardDiff.value(v) > ForwardDiff.value(best) && (best = v)
    end
    # Check vertices of every active interval determined by sorted breakpoints z_k ± Lz
    bps = Float64[]
    for k in 1:nc
        zk = ForwardDiff.value(zs[k])
        push!(bps, zk - Lz, zk + Lz)
    end
    sort!(bps)
    for m in 1:length(bps)-1
        bps[m+1] - bps[m] > 1e-12 || continue
        zmid = 0.5 * (bps[m] + bps[m+1])
        num, den = zero(Tf), zero(Tf)
        for k in 1:nc
            if abs(zmid - ForwardDiff.value(zs[k])) < Lz
                num += es[k] * zs[k]
                den += es[k]
            end
        end
        ForwardDiff.value(den) > 0 || continue
        zstar = num / den
        if bps[m] <= ForwardDiff.value(zstar) <= bps[m+1]
            v = _eval_dome_F(zstar, zs, es, Lz)
            ForwardDiff.value(v) > ForwardDiff.value(best) && (best = v)
        end
    end
    return best
end

# 3D parabolic-dome ray-chord integration and eikonal refraction (`m.dome_width > 0`).
function _dome_fractions(m::BubbleAbsorption, beams::AbstractVector{Beam{Sb}}, t,
                         ::Type{Tf}) where {Sb<:Real,Tf}
    nb = length(beams)
    clipped, absorbed, M = zeros(Tf, nb), zeros(Tf, nb), zeros(Tf, nb, nb)
    dz_aim = zeros(Tf, nb)
    cs = [cos(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    sn = [sin(2π * (j - 0.5) / m.nangle) for j in 1:m.nangle]
    Lz = m.dome_width
    ns = m.dome_slices
    v_bal = bubble_speed(m) * max(zero(t), t - m.launch)
    fill_q = (m.fill / 0.3)^m.density_exponent
    dens_fac = m.opacity * fill_q
    ne_fac = Tf(m.ne_tip * sqrt(fill_q))
    do_refract = ForwardDiff.value(m.ne_tip) > 0
    do_shift = m.spot_shift > 0
    wall = m.wall
    dr_w = wall === nothing ? 0.0 : wall_displacement(wall, t)
    R_wh = max(m.radius - dr_w, 0.5)
    for h in (1, -1)
        ac = _active_cones(m, beams, h, t, Tf)
        nc = length(ac.cones)
        nc == 0 && continue
        F_peak = _parabolic_dome_peak(ac.zs, ac.ratios, Lz)
        zlo = ac.zs[argmin(ForwardDiff.value.(ac.zs))] - Lz
        zhi = ac.zs[argmax(ForwardDiff.value.(ac.zs))] + Lz
        dz_step = (zhi - zlo) / ns
        zs_mid = Vector{Tf}(undef, ns)
        ρz = Vector{Tf}(undef, ns)
        κz = Vector{Tf}(undef, ns)
        nez = Vector{Tf}(undef, ns)
        shares = zeros(Tf, ns, nc)
        for mi in 1:ns
            zm = zlo + (mi - 0.5) * dz_step
            zs_mid[mi] = zm
            fsum = zero(Tf)
            for k in 1:nc
                dzk = zm - ac.zs[k]
                fk = abs(ForwardDiff.value(dzk)) < Lz ? ac.ratios[k] * (1 - (dzk / Lz)^2) : zero(Tf)
                shares[mi, k] = fk
                fsum += fk
            end
            Rm = _local_radius(m, zm)
            if ForwardDiff.value(fsum) > 0 && ForwardDiff.value(F_peak) > 0
                xm = _stagnate_at(m, v_bal * (fsum / F_peak), Rm)
                ρz[mi] = Rm - xm
                κz[mi] = ForwardDiff.value(xm) >= ForwardDiff.value(Rm) ? Tf(1e6) :
                         dens_fac * (Rm / (Rm - xm))^2
                conv_ne = ForwardDiff.value(xm) >= 0.88 * ForwardDiff.value(Rm) ?
                          Tf(1 / 0.12) : Tf(Rm / (Rm - xm))
                nez[mi] = ne_fac * conv_ne
                for k in 1:nc
                    shares[mi, k] /= fsum
                end
            else
                ρz[mi] = Tf(Rm)
                κz[mi] = zero(Tf)
                nez[mi] = zero(Tf)
            end
        end
        ord = sortperm(Float64[abs(ForwardDiff.value(z)) for z in zs_mid]; rev = true)
        gains = zeros(Tf, nc)
        z_start = h == 1 ? zhi : zlo
        for (i, b) in enumerate(beams)
            (b.group in m.inner && _hemisphere(b) == h) || continue
            fill!(gains, zero(Tf))
            if do_refract || do_shift
                c_i, dz_i = _dome_refract_ray!(gains, b, z_start, h, dz_step, ρz, κz, nez,
                                               shares, ord, cs, sn, R_wh, m)
                clipped[i] = c_i
                dz_aim[i] = dz_i
            else
                clipped[i] = _dome_ray!(gains, b, zs_mid, dz_step, ρz, κz, shares, ord, cs, sn, m)
            end
            absorbed[i] = sum(gains)
            for k in 1:nc, (rj, sj) in zip(ac.recs[k], ac.share_vecs[k])
                M[i, rj] += gains[k] * sj
            end
        end
    end
    return (; clipped, absorbed, M, dz_aim)
end

function _dome_refract_ray!(gains::Vector{Tf}, b::Beam, z_start, h::Int, dz_step, ρz, κz, nez,
                            shares, ord, cs, sn, R_wh::Float64, m::BubbleAbsorption) where {Tf}
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, m.ncone)
    foci = _cone_foci(b, length(ds))
    sp = b.spot
    w_ref = max(m.edge, ForwardDiff.value(dz_step))
    f1, sr1, sz1 = _dome_refract_component!(gains, foci, e1, e2, ds, wd, sp.a, sp.b,
                                            _equal_power_radii(sp.order, m.nr), cs, sn,
                                            z_start, h, dz_step, ρz, κz, nez, shares, ord,
                                            m.edge, w_ref, R_wh, 1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        f2, sr2, sz2 = _dome_refract_component!(gains, foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                                                _equal_power_radii(sp.halo_order, m.nr), cs, sn,
                                                z_start, h, dz_step, ρz, κz, nez, shares, ord,
                                                m.edge, w_ref, R_wh, sp.halo)
        f1 += f2
        sr1 += sr2
        sz1 += sz2
    end
    dz_i = if m.spot_shift > 0 && ForwardDiff.value(sr1) > 1e-9
        z_axis0 = _axis_wall_point(b, R_wh)[3]
        raw_dz = (sz1 / sr1) - z_axis0
        m.spot_shift * tanh(raw_dz / m.spot_shift)
    else
        zero(Tf)
    end
    return f1, dz_i
end

function _dome_refract_component!(gains::Vector{Tf}, foci, e1, e2, ds, wd, a, b, radii, cs, sn,
                                  z_start, h::Int, dz_step, ρz, κz, nez, shares, ord,
                                  edge::Float64, w_ref::Float64, R_wh::Float64, scale) where {Tf}
    nc = length(gains)
    f = zero(Tf)
    sum_rem = zero(Tf)
    sum_zw = zero(Tf)
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci)
        w0 = Tf(wj * w)
        for r in radii, j in eachindex(cs)
            p0 = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
            s0 = (z_start - p0[3]) / d[3]
            qx = Tf(p0[1] + s0 * d[1])
            qy = Tf(p0[2] + s0 * d[2])
            qz = Tf(z_start)
            px = Tf(d[1])
            py = Tf(d[2])
            pz = Tf(d[3])
            rem_w = w0
            max_clip = zero(Tf)
            for mi in ord
                du = dz_step / max(abs(pz), Tf(0.15))
                qxm = qx + (du / 2) * px
                qym = qy + (du / 2) * py
                has_ne = ForwardDiff.value(nez[mi]) > 0
                if ForwardDiff.value(κz[mi]) > 0 || has_ne
                    rm = sqrt(qxm^2 + qym^2 + Tf(1e-16))
                    cm = _logistic((rm - ρz[mi]) / edge)
                    ForwardDiff.value(cm) > ForwardDiff.value(max_clip) && (max_clip = cm)
                    if has_ne
                        cr = _logistic((rm - ρz[mi]) / w_ref)
                        dne_dr = nez[mi] * (cr * (1 - cr) / w_ref)
                        kick = -Tf(0.5) * dne_dr * du / rm
                        qx += du * (px + (kick / 2) * qxm)
                        qy += du * (py + (kick / 2) * qym)
                        qz -= h * dz_step
                        px += kick * qxm
                        py += kick * qym
                    else
                        qx += du * px
                        qy += du * py
                        qz -= h * dz_step
                    end
                    dτ = cm * κz[mi] * du
                    loss = rem_w * (1 - exp(-dτ))
                    for k in 1:nc
                        gains[k] += loss * shares[mi, k]
                    end
                    rem_w -= loss
                else
                    qx += du * px
                    qy += du * py
                    qz -= h * dz_step
                end
            end
            f += w0 * max_clip
            kk = px^2 + py^2
            ak = qx * px + qy * py
            aa = qx^2 + qy^2
            disc = ak^2 - kk * (aa - R_wh^2)
            s_w = (ForwardDiff.value(disc) > 0 ? -ak + sqrt(disc) : -ak) / max(kk, Tf(1e-12))
            zw = qz + s_w * pz
            sum_rem += rem_w
            sum_zw += rem_w * zw
        end
    end
    return f, sum_rem, sum_zw
end

function _dome_ray!(gains::Vector{Tf}, b::Beam, zs_mid, dz_step, ρz, κz, shares, ord, cs, sn,
                    m::BubbleAbsorption) where {Tf}
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, m.ncone)
    foci = _cone_foci(b, length(ds))
    sp = b.spot
    f = _dome_component!(gains, foci, e1, e2, ds, wd, sp.a, sp.b,
                         _equal_power_radii(sp.order, m.nr), cs, sn, zs_mid, dz_step, ρz,
                         κz, shares, ord, m.edge, 1 - sp.halo)
    if sp.halo > 0
        sc = sp.halo_scale
        f += _dome_component!(gains, foci, e1, e2, ds, wd, sc * sp.a, sc * sp.b,
                              _equal_power_radii(sp.halo_order, m.nr), cs, sn, zs_mid,
                              dz_step, ρz, κz, shares, ord, m.edge, sp.halo)
    end
    return f
end

function _dome_component!(gains::Vector{Tf}, foci, e1, e2, ds, wd, a, b, radii, cs, sn,
                          zs_mid, dz_step, ρz, κz, shares, ord, edge, scale) where {Tf}
    nc = length(gains)
    f = zero(Tf)
    w = scale / (length(radii) * length(cs))
    for (d, wj, focus) in zip(ds, wd, foci)
        ds_ray = dz_step / abs(d[3])
        for r in radii, j in eachindex(cs)
            p = focus + (a * r * cs[j]) * e1 + (b * r * sn[j]) * e2
            w0 = wj * w
            rem_w = Tf(w0)
            max_clip = zero(Tf)
            for mi in ord
                ForwardDiff.value(κz[mi]) > 0 || continue
                s = (zs_mid[mi] - p[3]) / d[3]
                qx, qy = p[1] + s * d[1], p[2] + s * d[2]
                cm = _logistic((sqrt(qx^2 + qy^2) - ρz[mi]) / edge)
                ForwardDiff.value(cm) > ForwardDiff.value(max_clip) && (max_clip = cm)
                dτ = cm * κz[mi] * ds_ray
                loss = rem_w * (1 - exp(-dτ))
                for k in 1:nc
                    gains[k] += loss * shares[mi, k]
                end
                rem_w -= loss
            end
            f += w0 * max_clip
        end
    end
    return f
end

# Returns the equal-power radii (core 1/e units) of a super-Gaussian of order n, the
# midpoints in the enclosed fraction P(2/n, ρⁿ).
_equal_power_radii(n, nr) =
    [gamma_inc_inv(2 / n, (i - 0.5) / nr, 1 - (i - 0.5) / nr)^(1 / n) for i in 1:nr]

@inline _logistic(x) = x > 0 ? 1 / (1 + exp(-x)) : exp(x) / (1 + exp(x))

"""
    iris_fraction(beam, z, ρ; edge = 0.05, nr = 12, nangle = 24, ncone = 13)

Fraction of the power of `beam` that crosses the plane at height `z` (mm) outside the
cylinder of radius `ρ` centered on the hohlraum axis. The best-focus spot (core and halo)
is carried along `ncone` f-cone directions, and the cylinder boundary is smoothed over
`edge` mm. Generic in the number type of `beam`, `z`, and `ρ`.
"""
function iris_fraction(b::Beam, z, ρ; edge = 0.05, nr::Integer = 12, nangle::Integer = 24,
                       ncone::Integer = 13)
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
# carry no partials is evaluated on its values, since the fraction does not depend on beam
# power. With no partials in `z` and `ρ` either, the result equals the dual evaluation
# exactly. With partials in `z` only, they equal the z-derivative from one dual partial
# times the partials of `z`, matching the dual evaluation to round-off.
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

Evaluates the bubble state at time `t` (ns) and its effect on `beams`. Returns a named
tuple with fields `depth` ``x_{bub}`` (mm, at the waist radius), `transmission` ``T_b``,
`footprint_z` (upper and lower hemisphere footprint heights, or `nothing` where no active
footprint beams exist), `ridge` ([`ridge_fraction`](@ref)), per-beam `clipped` and
`absorbed` fractions, `aim_shift` (axial aim shift in mm from dome spot shadowing and
refraction), and `azimuthal`. For each inner beam, `absorbed` transfers to the footprint
beams and `ridge * (1 - absorbed)` stops at the ridge. `azimuthal` is `(nothing, nothing)`
for an axisymmetric bubble and contains 360-bin azimuthal depth vectors (mm, upper and
lower hemispheres) when `azimuthal_width` is finite.
"""
function bubble_fractions(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, t) where {S<:Real}
    x = bubble_depth(m, t)
    T = bubble_transmission(m, t)
    zb = (_footprint_z(m, beams, 1, t), _footprint_z(m, beams, -1, t))
    Tf = promote_type(typeof(x), typeof(T), S)
    rg = ridge_fraction(m, t)
    z0 = zeros(Tf, length(beams))
    if ForwardDiff.value(x) <= 0
        return (depth = x, transmission = T, footprint_z = zb, ridge = rg,
                clipped = z0, absorbed = copy(z0), aim_shift = copy(z0),
                azimuthal = (nothing, nothing))
    end
    if m.dome_width > 0
        dm = _dome_fractions(m, beams, t, Tf)
        return (depth = x, transmission = T, footprint_z = zb, ridge = rg,
                clipped = dm.clipped, absorbed = dm.absorbed, aim_shift = dm.dz_aim,
                azimuthal = (nothing, nothing))
    end
    if m.per_cone
        pc = _per_cone_fractions(m, beams, t, Tf)
        return (depth = x, transmission = T, footprint_z = zb, ridge = rg,
                clipped = pc.clipped, absorbed = pc.absorbed, aim_shift = z0,
                azimuthal = pc.depth)
    end
    if isfinite(m.azimuthal_width)
        loc = _azimuthal_fractions(m, beams, t, Tf)
        return (depth = x, transmission = T, footprint_z = zb, ridge = rg,
                clipped = loc.clipped, absorbed = loc.absorbed, aim_shift = z0,
                azimuthal = loc.depth)
    end
    clipped = zeros(Tf, length(beams))
    absorbed = zeros(Tf, length(beams))
    if m.profile === nothing
        ρ = m.radius - x
        for (i, b) in enumerate(beams)
            b.group in m.inner || continue
            z = zb[_hemisphere(b) == 1 ? 1 : 2]
            z === nothing && continue
            c = _iris_fraction(b, z, ρ; edge = m.edge, nr = m.nr, nangle = m.nangle,
                               ncone = m.ncone)
            clipped[i] = c
            absorbed[i] = c * (1 - T)
        end
    else
        for (hi, h) in enumerate((1, -1))
            z = zb[hi]
            z === nothing && continue
            R_loc = _local_radius(m, z)
            x_loc = _stagnate_at(m, bubble_speed(m) * max(zero(t), t - m.launch), R_loc)
            T_loc = _transmission_at(m, x_loc, R_loc)
            ρ_loc = R_loc - x_loc
            for (i, b) in enumerate(beams)
                (b.group in m.inner && _hemisphere(b) == h) || continue
                c = _iris_fraction(b, z, ρ_loc; edge = m.edge, nr = m.nr, nangle = m.nangle,
                                   ncone = m.ncone)
                clipped[i] = c
                absorbed[i] = c * (1 - T_loc)
            end
        end
    end
    return (depth = x, transmission = T, footprint_z = zb, ridge = rg,
            clipped = clipped, absorbed = absorbed, aim_shift = z0,
            azimuthal = (nothing, nothing))
end
# Beams of mixed number types are first converted to one type, which the quantities of
# the bubble then carry.
bubble_fractions(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, t) =
    bubble_fractions(m, _common_type(beams), t)

function apply_lpi(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, time = 0.0) where {S<:Real}
    m.dome_width > 0 && return _apply_dome_bubble(m, beams, time)
    m.per_cone && return _apply_matrix_bubble(m, beams, time, _per_cone_fractions)
    isfinite(m.azimuthal_width) && return _apply_matrix_bubble(m, beams, time, _azimuthal_fractions)
    # (The named tuple of the fractions is not concrete, since `footprint_z` may be
    # `nothing`, so the closures below capture only its concrete field.)
    absorbed = bubble_fractions(m, beams, time).absorbed
    P = Vector{eltype(absorbed)}([b.power for b in beams])
    for h in (1, -1)
        rec = [i for (i, b) in enumerate(beams) if b.group in m.footprint && _hemisphere(b) == h]
        isempty(rec) && continue
        wsum = m.picket === nothing ? Float64(length(rec)) :
               sum(_picket_weight(m.picket, beams[i]) for i in rec)
        wsum > 0 || continue
        moved = zero(eltype(P))
        for (i, b) in enumerate(beams)
            if b.group in m.inner && _hemisphere(b) == h
                δ = b.power * absorbed[i]
                P[i] -= δ
                moved += δ
            end
        end
        if m.picket === nothing
            for i in rec
                P[i] += moved / length(rec)
            end
        else
            for i in rec
                P[i] += moved * (_picket_weight(m.picket, beams[i]) / wsum)
            end
        end
    end
    return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
end
apply_lpi(m::BubbleAbsorption, beams::AbstractVector{<:Beam}, time = 0.0) =
    apply_lpi(m, _common_type(beams), time)

# Applies any matrix-transfer bubble mode (`_azimuthal_fractions` or `_per_cone_fractions`)
# whose helper returns `(; absorbed, M, ...)`.
function _apply_matrix_bubble(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, time,
                              fractions_fn) where {S<:Real}
    x = bubble_depth(m, time)
    Tf = promote_type(typeof(x), typeof(bubble_transmission(m, time)), S)
    P0 = Vector{Tf}([b.power for b in beams])          # (a closure over Tf infers as DataType on Julia 1.10)
    ForwardDiff.value(x) > 0 || return [remake(b; power = P0[i]) for (i, b) in enumerate(beams)]
    loc = fractions_fn(m, beams, time, Tf)
    P = P0 .* (1 .- loc.absorbed) .+ transpose(loc.M) * P0
    return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
end

function _apply_dome_bubble(m::BubbleAbsorption, beams::AbstractVector{Beam{S}}, time) where {S<:Real}
    x = bubble_depth(m, time)
    Tf = promote_type(typeof(x), typeof(bubble_transmission(m, time)), S)
    P0 = Vector{Tf}([b.power for b in beams])
    ForwardDiff.value(x) > 0 || return [remake(b; power = P0[i]) for (i, b) in enumerate(beams)]
    dm = _dome_fractions(m, beams, time, Tf)
    P = P0 .* (1 .- dm.absorbed) .+ transpose(dm.M) * P0
    m.spot_shift > 0 || return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
    # Julia 1.10 infers a closure over `Tf` as `DataType`, so `SVector` promotes the
    # shifted aim to `Tf` instead.
    dz = dm.dz_aim
    return [remake(b; power = P[i], aim = SVector(b.aim[1], b.aim[2], b.aim[3] + dz[i]))
            for (i, b) in enumerate(beams)]
end

_deposits(::BubbleAbsorption) = true

_cone_averaged(m::BubbleAbsorption) = isfinite(m.azimuthal_width) ? String[] : ["axisymmetric gold bubble"]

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
