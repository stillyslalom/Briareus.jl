# Reduced cross-beam energy transfer (CBET) at the laser entrance holes.
#
# The coupling is the kinetic ray-pair gain of Nguyen et al., arXiv:2304.13268, Eqs. 1–5,
# which is identical to Michel et al. 2009's γ = (Δk²/8k₀)Γ. In practical units it is
#
#     g_bc = −C λ_µm sin²(θ/2) Im Γ(Ω − k·u, k) · P_pol,   C = 4.59×10⁻¹⁸ µm⁻¹ (W/cm²)⁻¹,
#
# the spatial gain rate of beam b per unit intensity of beam c, with
# Γ = χe(1+χi)/(1+χe+χi), Maxwellian χ_s = (kλ_Ds)⁻²[1 + ξ_s Z(ξ_s)],
# ξ_s = (Ω − k·u)/(√2 k v_Ts), Ω = ω_b − ω_c, k = k_b − k_c. Power flows from the beam
# of higher frequency in the flow frame to the lower one.

const _C_LIGHT = 2.99792458e8      # m/s
const _QE = 1.602176634e-19        # C
const _ME = 9.1093837015e-31       # kg
const _MP = 1.67262192369e-27      # kg
const _EPS0 = 8.8541878128e-12     # F/m

"""
    plasma_dispersion(ξ) -> Complex

Fried–Conte plasma dispersion function for real argument, `Z(ξ) = −2 D(ξ) + i√π exp(−ξ²)`,
where D is Dawson's integral. The function is differentiable.
"""
plasma_dispersion(ξ::Real) = complex(-2 * dawson(ξ), sqrt(π) * exp(-ξ^2))

"""
    cbet_coupling(Ω, k, kdotu; ne, Te, Ti, ions, order = 2) -> Γ

Ion-acoustic response `Γ = χe(1+χi)/(1+χe+χi)` for beat frequency `Ω` (rad/s), beat
wavenumber `k` (1/m), Doppler shift `k·u` (rad/s), electron density `ne` (m⁻³),
temperatures `Te`, `Ti` (eV), and ion species `ions` — `(fraction, Z, A)` tuples with
number fractions summing to one. `χi` sums over species, each with its Landau damping;
the damping matters for CH, where the protons dominate.

`order` is the super-Gaussian order ``m`` of the electron velocity distribution,
``f ∝ \\exp[-(v/v_m)^m]`` at fixed mean energy, which inverse-bremsstrahlung heating
raises above the Maxwellian value of 2 (the Langdon effect; [`langdon_order`](@ref)). For
``m ≠ 2`` the real part of the Maxwellian `χe` is multiplied by
``A_m = Γ(1/m)Γ(5/m)/(3Γ(3/m)^2)`` and its imaginary part by
``B_m = f_m(0)/f_2(0)``. The factor ``A_m^{-1/2}`` is the ion-acoustic frequency factor of
Turnbull et al., Nat. Phys. 16, 181 (2020), Eq. 4, and ``B_m`` scales the electron Landau
damping. The ions remain Maxwellian.

*Derived*: the two factors are the leading order in the ratio of the phase velocity to
the electron thermal velocity. They agree with the principal-value integral over the
super-Gaussian distribution to 0.3% at a ratio of 0.08, and ion-acoustic waves have
ratios of 0.02–0.05.
"""
function cbet_coupling(Ω, k, kdotu; ne, Te, Ti, ions, order = 2)
    Zbar = sum(f * Z for (f, Z, _) in ions)
    ni = ne / Zbar
    ω = Ω - kdotu
    λDe2 = _EPS0 * Te * _QE / (ne * _QE^2)
    ξe = ω / (sqrt(2) * k * sqrt(Te * _QE / _ME))
    w = 1 + ξe * plasma_dispersion(ξe)
    # The factors are exactly 1 for a Maxwellian, which leaves χe unchanged.
    a, b = _super_gaussian_factors(order)
    χe = complex(a * real(w), b * imag(w)) / (k^2 * λDe2)
    χi = zero(χe)
    for (f, Z, A) in ions
        λD2 = _EPS0 * Ti * _QE / (f * ni * Z^2 * _QE^2)
        ξ = ω / (sqrt(2) * k * sqrt(Ti * _QE / (A * _MP)))
        χi += (1 + ξ * plasma_dispersion(ξ)) / (k^2 * λD2)
    end
    return χe * (1 + χi) / (1 + χe + χi)
end

# Factors on the real and imaginary parts of the Maxwellian electron susceptibility for a
# super-Gaussian distribution of order m at the same mean energy, at low phase velocity:
# the ratio of ∫f dv along a line through the origin, and the ratio of f(0).
function _super_gaussian_factors(m)
    # A dual number at 2 goes through the gamma functions, which carry its derivative.
    m isa Union{AbstractFloat,Integer} && m == 2 && return (one(float(m)), one(float(m)))
    2 <= m <= 5 || throw(ArgumentError("the electron distribution order must be in 2–5 (got $m)"))
    g1, g3, g5 = gamma(1 / m), gamma(3 / m), gamma(5 / m)
    return g1 * g5 / (3 * g3^2), (m / 2) * (sqrt(π) / (2 * g3)) * (2 * g5 / (3 * g3))^1.5
end

"""
    langdon_order(intensity, Te; Zeff, wavelength = 0.351) -> m

Super-Gaussian order ``m`` of the electron velocity distribution in a laser-heated
plasma, for the `electron_order` of [`CBET`](@ref). The fit of Matte et al., Plasma Phys.
Control. Fusion 30, 1665 (1988), gives ``m = 2 + 3/(1 + 1.66/α^{0.724})`` with
``α = Z_{eff} v_{osc}^2/v_{te}^2``, as in Turnbull et al., Nat. Phys. 16, 181 (2020),
Eqs. 1 and 3. `intensity` (TW/mm²) is the total intensity of all beams that overlap in
the plasma, `Te` (eV) is the electron temperature, `Zeff` is ``⟨Z^2⟩/⟨Z⟩``, and
`wavelength` is in µm. The order is 2 without laser light and approaches 5 at high
intensity.
"""
function langdon_order(intensity, Te; Zeff, wavelength = 0.351)
    α = Zeff * 7.31e-19 * 1e14 * intensity * wavelength^2 / (Te * _QE / (_ME * _C_LIGHT^2))
    α > 0 || return 2 + zero(α)
    return 2 + 3 / (1 + 1.66 / α^0.724)
end

"Fully ionized CH (1:1): `[(0.5, 6, 12.011), (0.5, 1, 1.008)]`."
const CH_IONS = [(0.5, 6.0, 12.011), (0.5, 1.0, 1.008)]

"""
    RayBypass(; reference, profile = nothing, cell = 0.1, nsteps = 5, rtol = 1e-4)

The exchange of a [`CBET`](@ref) zone resolved across the crossing plane (ray bypass),
set with `CBET(...; bypass)` or [`ray_bypass`](@ref). The reduced model lets every pair of
beams at an LEH exchange power as if the two beams overlapped fully, at the peak intensity
of each. At the LEH the beams of one hemisphere are about 1 mm wide, and their axes cross
the plane up to about 1 mm from the hohlraum axis, so most pairs overlap only in part, and
a repointed quad changes its overlap with the others. Here the plane of the zone is divided
into square cells of side `cell` (mm), and the power of each beam is spread over the cells
by its profile on the plane. With `profile = nothing`, the profile is the f-cone sum of
[`DepositionOperator`](@ref) on the aperture of the beam, so a quad crosses the plane as
its four beams. A [`VisRadProfile`](@ref) selects that fitted law instead. The coupled exchange of the reduced model then runs
in every cell, on the power of the beams in that cell and at their local intensities, so
that the ion-wave clamp acts on the local intensity. A beam has no exchange in the cells
that a partner misses, and its power there passes the crossing unchanged. A beam can
therefore lose no more than its power in the overlap. Where a weak ray crosses the core of
a strong beam, the local beat wave stays below the clamp and the weak ray grows at the
linear gain, many times the clamped gain of the reduced model. The exchange of a cell is
therefore integrated with RK4 steps of at most 1/`nsteps` and shorter where the local
rates are large.

The cost is that of a reduced exchange per cell and per solution of step 2 below: about
1–3 s per call (both zones) for the 192 NIF beams on 8 threads at `cell = 0.1`, and half
that at `cell = 0.15`, which changes beam powers by up to 4 × 10⁻³ (`nif_beams()` with the
cone pointing of the tests, at 4 TW per beam).

The pair coefficients (gain, interaction length, ion-wave amplitude) are those of the
reduced model, scaled so that two identical, coincident beams of uniform intensity
exchange as in the reduced model. Calibrations such as
[`hybride_cbet_iraum`](@ref Briareus.Benchmarks.hybride_cbet_iraum) fix the total transfer
between the cones at the pointing of their shots, which the partial overlaps would change.
The gains are therefore normalized with the beams at the aims of `reference`, a vector of
beams that contains every beam of the call by name. Pass the pointing of the calibration or
a symmetric design. Only the aims of the reference beams are used, with the powers, Δλ, and
plasma of the call:

1. Each pair of beam groups (`Beam.group`, the cones) takes a factor on its gains and one
   on its ion-wave amplitude. These give it the exchange of the reduced model at low gain,
   where the exchange of a pair is the gain times the overlap integral of the two
   intensities, and in the clamped limit, where it scales with the overlap of the square
   roots of the two intensities (the Bhattacharyya coefficient of the two profiles).
2. A further gain factor on each pair of different groups is then solved for (jointly,
   since the pairs share donors) until the power that each pair exchanges, summed over
   the cells, equals the exchange of the reduced model between the two groups to `rtol`.
   Pairs whose reduced exchange is below 10⁻⁹ of the total power, or has another sign
   than the first bypass solution, keep the factor of step 1. The factor is limited to
   [0.01, 100]; where the overlaps cannot carry the exchange of the reduced model even
   then, as when it moves most of a cone's power, the pair exchanges less.

The factors then apply to the beams at their actual aims. At the reference pointing, the
power of each group leaves a zone as in the reduced model, for the beams that enter it.
Away from that pointing, the overlaps change the total exchange between the groups as well
as its distribution over their beams, while the factors remain fixed. In a
[`TwoZoneCBET`](@ref), the inside zone receives beams whose powers the outside zone has
redistributed. The group totals after both zones can therefore depart slightly from the
reduced model, by less than 1% of the exchange for the NIF quads of the tests.

The factors of step 2 are found on the values of the inputs. With ForwardDiff duals, they
take the derivatives of the solution itself (implicit function theorem), so derivatives
are those of the matched exchange to the accuracy of `rtol`, not of the iteration. Pairs
left at a bound of the factor, or whose exchange the overlaps cannot carry, keep
derivatives at a fixed factor.

Sums are taken in a fixed order, so the result is the same for every thread count.
"""
struct RayBypass
    profile::Union{Nothing,VisRadProfile}
    cell::Float64
    nsteps::Int
    rtol::Float64
    reference::Dict{String,Beam{Float64}}
    function RayBypass(profile, cell, nsteps, rtol, reference)
        cell > 0 || throw(ArgumentError("cell must be positive (got $cell)"))
        nsteps >= 1 || throw(ArgumentError("nsteps must be at least 1 (got $nsteps)"))
        rtol > 0 || throw(ArgumentError("rtol must be positive (got $rtol)"))
        ref = Dict{String,Beam{Float64}}(b.name => _value_beam(b) for b in reference)
        return new(profile, Float64(cell), Int(nsteps), Float64(rtol), ref)
    end
end

RayBypass(; reference, profile = nothing, cell::Real = 0.1, nsteps::Integer = 5, rtol::Real = 1e-4) =
    RayBypass(profile, cell, nsteps, rtol, reference)

Base.:(==)(a::RayBypass, b::RayBypass) =
    all(getfield(a, f) == getfield(b, f) for f in fieldnames(RayBypass))

"""
    GaussianOverlap(; reference = nothing, planes = 3, depth = 0.5)

Pair couplings of a [`CBET`](@ref) zone weighted by the overlap of the two beams on the
crossing plane, set with `CBET(...; overlap)` or [`with_overlap`](@ref). The reduced model
couples every pair of beams at an LEH at full strength wherever the beams cross, so a
pointing change at fixed powers changes the transfer only through the beam widths at the
plane. Here each beam is a Gaussian on the plane, with the second moments of its defocused
core (the moments of [`intensity`](@ref)'s super-Gaussian, projected along the beam onto
the plane), centered where its axis crosses it. For beams p and q with centers ``μ`` and
covariances ``Σ`` on the plane, and ``Δ = μ_p - μ_q``, ``S = Σ_p + Σ_q``,

- the overlap of the two intensities, ``∫ I_p I_q dA``, relative to that of the same
  beams centered on one point, is ``O_{pq} = \\exp(-Δᵀ S^{-1} Δ / 2)``, which scales the
  exchange of the pair at low gain;
- the overlap of their square roots, ``∫ \\sqrt{I_p I_q} dA``, the Bhattacharyya
  coefficient of the two profiles, relative to the centered one, is
  ``B_{pq} = \\exp(-Δᵀ S^{-1} Δ / 4)``, which scales the clamped exchange.

The gain of the pair (K, `g ℓ / Ā`) is multiplied by ``O_{pq}`` and its ion-wave amplitude
coefficient (D) by ``O_{pq} / B_{pq}``, so the clamped exchange, ``∝ K / D``, scales with
``B_{pq}``, as when the clamp acts point by point on the local intensities. The factors are
averaged over `planes` planes spread over `depth` (mm, in z) about the plane of the zone,
since a pair can cross above or below it. Both are closed forms, smooth in the aims and
generic in the number type. The cost is a few 2 × 2 solves per pair.

Without a `reference`, beams whose axes meet on the plane (one plane) couple as in the
reduced model, and beams that cross away from it couple less. A calibrated model
([`hybride_cbet_iraum`](@ref Briareus.Benchmarks.hybride_cbet_iraum)) fixes the transfer between cones
at the pointing of its shots, where the beams cross the LEH plane up to 1 mm apart. With
`reference`, a vector of beams that contains every beam by name (the pointing of the
calibration), the factors are normalized per pair of beam groups (`Beam.group`, the
cones): each group pair's factors are divided by their mean over its pairs at the
reference pointing, weighted by the pair gains ``|K|``, for both the gain and the clamped
exchange. At the reference pointing each pair of cones then exchanges as in the reduced
model, at low gain and in the clamped limit, to the spread of the gains within it, and
departures from that pointing change both the total of each pair of cones and its split
among the beams. The reference powers do not enter.

Nothing calibrates the pointing response itself: it is the geometry of Gaussian spots,
not checked against a ray-based inline calculation. [`RayBypass`](@ref) resolves the
overlaps cell by cell on the profiles.
"""
struct GaussianOverlap
    reference::Union{Nothing,Dict{String,Beam{Float64}}}
    planes::Int
    depth::Float64
    function GaussianOverlap(reference, planes, depth)
        planes >= 1 || throw(ArgumentError("planes must be at least 1 (got $planes)"))
        depth >= 0 || throw(ArgumentError("depth must be nonnegative (got $depth)"))
        ref = reference === nothing ? nothing :
              Dict{String,Beam{Float64}}(b.name => _value_beam(b) for b in reference)
        return new(ref, Int(planes), Float64(depth))
    end
end

GaussianOverlap(; reference = nothing, planes::Integer = 3, depth::Real = 0.5) =
    GaussianOverlap(reference, planes, depth)

Base.:(==)(a::GaussianOverlap, b::GaussianOverlap) =
    a.reference == b.reference && a.planes == b.planes && a.depth == b.depth

"""
    CBET(; leh_z, ne_nc = 0.06, Te = 5000, Ti = 1500, ions = CH_IONS, electron_order = 2,
         mach = 1.0, flow = nothing, length = 1.5, polarization = :smoothed,
         multiplier = 1.0, nsteps = 20)

Reduced steady-state CBET among the beams that share each laser entrance hole, applied
as a laser–plasma model (`apply_lpi`, `Scenario(...; lpi)`).

- `leh_z` — z (mm) of the LEH planes; beams whose ports have `z > 0` cross at `+leh_z`,
  the rest at `-leh_z`.
- Plasma in the crossing region: `ne_nc` (electron density over the critical density at
  the nominal wavelength), `Te`, `Ti` (eV), and ion species `ions` (`(fraction, Z, A)`
  number fractions; default fully ionized CH). Defaults are the NIF LEH conditions of
  Michel et al. 2009; `Ti` is not given in that paper and is an assumption.
- `electron_order` — super-Gaussian order of the electron velocity distribution
  ([`cbet_coupling`](@ref)). The default of 2 is a Maxwellian, as in HYDRA's inline model.
  [`langdon_order`](@ref) computes the order of a laser-heated plasma, which raises the
  ion-acoustic frequency by up to 10% at LEH intensities and moves the resonance in Δλ
  and in Mach number by the same factor.
- `flow` — outflow speed along the hohlraum axis (km/s, away from the hohlraum), or `mach`
  times the ion sound speed `√((Z̄ Te + 3 Ti)/(Ā m_p))` when `flow` is nothing. The value
  is signed: a negative `mach` or `flow` points into the hohlraum. With outflow the inner
  (steeper) cones get the larger blue shift, so flow alone moves power from the inner to
  the outer cones; red-detuned inner cones (`dlambda > 0`) take power back.
  [`TwoZoneCBET`](@ref) puts a supersonic zone outside the LEH and a slow one inside.
- `length` — maximum interaction length (mm). A pair crossing at angle θ interacts over
  `min(length, w/sin θ)`, with `w` the mean beam width at the LEH plane.
- `polarization` — `:smoothed` for NIF polarization smoothing with uncorrelated
  speckle, which multiplies the gain by (1+cos²θ)/4, or `:parallel` for co-polarized
  beams, which leave the gain unchanged.
- `multiplier` — calibration factor on all gains. Fit it to shot data: published NIF
  designs tune CBET with saturation clamps and power multipliers.
- `clamp` — ion-wave saturation level δn/n (`nothing` = linear theory, which grossly
  overpredicts transfer at NIF intensities). The coupling of each pair is multiplied by
  `1/√(1 + (δn/clamp)²)`, a smooth version of capping the linear δn/n at `clamp`.
  The linear δn/n of a pair is computed from the quad intensities: each beam's intensity
  is summed with the intensities of the beams at the same LEH that share its `Beam.quad`
  name. A quad and the same quad split into four beams therefore reach the clamp at the
  same power, as in HYDRA's inline model, where each quad is one laser. A beam without a
  quad name is a separate quad.
  Published NIF calibrations range from 3×10⁻⁴ (2011) to 0.002 (foot) / 0.0075 (peak)
  for N221204 (Kritcher et al., PRE 109, 025204, 2024); the default is 0.002.
  [`cbet_clamp_schedule`](@ref) builds the foot/peak schedule from a `PulseShape`.
- `saturation` — how `clamp` acts: `:smooth` (default, the factor above) or `:min`,
  the hard limit `δn = min(clamp, δn_linear)` of Strozzi et al., PRL 118, 025002 (2017),
  i.e. a factor `min(1, clamp/δn)`, as in HYDRA's inline model, so its clamp values carry
  over one to one. At δn = clamp the smooth factor is √2 lower.

- `bypass` — `nothing` (default) for the reduced model, in which every pair of beams
  overlaps fully, or a [`RayBypass`](@ref) for the exchange resolved across the crossing
  plane, where the rays of a beam that miss a partner keep their power
  ([`ray_bypass`](@ref)).
- `overlap` — `nothing` (default) or a [`GaussianOverlap`](@ref), which weights each
  pair's coupling by the overlap of the two beams on the crossing plane, so the transfer
  follows the pointing ([`with_overlap`](@ref)). It excludes `bypass`.

Any plasma parameter and `multiplier` may be a number, a function of time (ns), or a
`(times, values)` table. The exchange of each pair uses the geometric-mean beam area at
the LEH, so total power is conserved. The coupled exchange is integrated with `nsteps` RK4
steps. Beam detuning comes from `Beam.dlambda` (Å at the beam wavelength — NIF
quotes Δλ at 1ω, so divide those values by 3 for 3ω beams).

The pair coefficients and the exchanges at the two LEHs are computed on threads; the
results are identical for every thread count.
"""
Base.@kwdef struct CBET <: LaserPlasmaModel
    leh_z::Any
    ne_nc::Any = 0.06
    Te::Any = 5000.0
    Ti::Any = 1500.0
    ions::Vector{NTuple{3,Float64}} = CH_IONS
    electron_order::Any = 2.0
    mach::Any = 1.0
    flow::Any = nothing
    length::Float64 = 1.5
    polarization::Symbol = :smoothed
    multiplier::Any = 1.0
    clamp::Any = 0.002
    saturation::Symbol = :smooth
    nsteps::Int = 20
    bypass::Union{Nothing,RayBypass} = nothing
    overlap::Union{Nothing,GaussianOverlap} = nothing
    # The keyword constructor calls this one, which accepts `polarization` and
    # `saturation` as strings too.
    CBET(leh_z, ne_nc, Te, Ti, ions, electron_order, mach, flow, length, polarization, multiplier,
         clamp, saturation, nsteps, bypass, overlap) =
        new(leh_z, ne_nc, Te, Ti, ions, electron_order, mach, flow, length, _sym(polarization),
            multiplier, clamp, _sym(saturation), nsteps, bypass, overlap)
end

"Plasma parameters of `m` at time `t` as a NamedTuple (SI densities, eV, m/s flow)."
cbet_plasma(m::CBET, λ0_µm, t) = _cbet_plasma(_cbet_state(m, t), λ0_µm)

# Returns the state of the model at time `t`: the schedules of the plasma (`ne_nc`, `Te`,
# `Ti`, the flow) and the `multiplier` evaluated once, with the sound speed, the flow
# speed `u` (m/s) and the fields that the pair coefficients use. The schedules of a `CBET`
# are untyped (numbers, functions, tables), so this evaluation dispatches at run time.
# The result is a NamedTuple of concrete types, and the pair loop, which takes it through
# a function barrier, is inferred for it.
function _cbet_state(m::CBET, t)
    ne_nc, Te, Ti = _tvalue(m.ne_nc, t), _tvalue(m.Te, t), _tvalue(m.Ti, t)
    Z = sum(f * Z for (f, Z, _) in m.ions)
    A = sum(f * A for (f, _, A) in m.ions)
    cs = sqrt((Z * Te + 3Ti) * _QE / (A * _MP))
    u = m.flow === nothing ? _tvalue(m.mach, t) * cs : 1e3 * _tvalue(m.flow, t)
    return (; ne_nc, Te, Ti, ions = m.ions, order = _tvalue(m.electron_order, t), u, cs,
            multiplier = _tvalue(m.multiplier, t), polarization = m.polarization)
end

function _cbet_plasma(st::NamedTuple, λ0_µm)
    ω0 = 2π * _C_LIGHT / (λ0_µm * 1e-6)
    nc = _EPS0 * _ME * ω0^2 / _QE^2
    return (; ne = st.ne_nc * nc, nc, st.Te, st.Ti, st.ions, st.order, st.u, st.cs)
end

"""
    cbet_gain(m, b, c, t) -> g

Linear (unsaturated) spatial gain rate (1/mm per TW/mm² of beam `c`) of beam `b` due to
beam `c` crossing at the LEH, at time `t`, including the polarization factor and
`multiplier`. The gain is antisymmetric: `cbet_gain(m, c, b, t) == -cbet_gain(m, b, c, t)`.
"""
cbet_gain(m::CBET, b::Beam, c::Beam, t = 0.0) = _cbet_pair(m, b, c, t)[1]

# Linear gain g and ion-wave amplitude coefficient D for a pair, with δn/n = D √(I_b I_c)
# for intensities in TW/mm². The amplitude is δn/n = (k²c²/2ω_pe²) |Γ| |a_b||a_c| with
# |a|² = 7.31e-19 I λ² for linear polarization, I in W/cm² and λ in µm. Polarization
# smoothing reduces the rms beat amplitude by √pol.
_cbet_pair(m::CBET, b::Beam, c::Beam, t) = _cbet_pair(_cbet_state(m, t), b, c)

function _cbet_pair(st::NamedTuple, b::Beam, c::Beam)
    pl = _cbet_plasma(st, b.wavelength)
    db, dc = direction(b), direction(c)
    cosθ = clamp(dot(db, dc), -1.0, 1.0)
    sin2h = (1 - cosθ) / 2                       # sin²(θ/2)
    z = zero(b.power * c.power * b.dlambda * c.dlambda)
    sin2h < 1e-12 && return (z, z)
    λb, λc = wavelength(b), wavelength(c)         # µm
    ωb, ωc = 2π * _C_LIGHT / (λb * 1e-6), 2π * _C_LIGHT / (λc * 1e-6)
    kb = ωb / _C_LIGHT * sqrt(1 - pl.ne / (_EPS0 * _ME * ωb^2 / _QE^2))
    kc = ωc / _C_LIGHT * sqrt(1 - pl.ne / (_EPS0 * _ME * ωc^2 / _QE^2))
    kvec = kb * db - kc * dc
    kmag = norm(kvec)
    # The outflow is along the hohlraum axis, away from the hohlraum at this LEH.
    uvec = Vec3(0, 0, b.port[3] > 0 ? 1.0 : -1.0) * pl.u
    Γ = cbet_coupling(ωb - ωc, kmag, dot(kvec, uvec); pl.ne, pl.Te, pl.Ti, pl.ions, pl.order)
    pol = st.polarization === :smoothed ? (1 + cosθ^2) / 4 :
          st.polarization === :parallel ? 1.0 :
          throw(ArgumentError("polarization must be :smoothed or :parallel"))
    # 4.59e-18 µm⁻¹ per W/cm²  →  ×1e3 (per mm) ×1e14 (per TW/mm²)
    g = -0.459 * b.wavelength * sin2h * imag(Γ) * pol * st.multiplier
    ωpe2 = pl.ne * _QE^2 / (_EPS0 * _ME)
    D = kmag^2 * _C_LIGHT^2 / (2ωpe2) * abs(Γ) * 7.31e-19 * 1e14 * b.wavelength^2 * sqrt(pol)
    return (g, D)
end

# Width (mm) and effective area (mm², power / peak intensity) of a beam where its axis
# crosses the plane z = zL, using the moment-matched defocused core profile.
function _beam_at_plane(b::Beam, zL)
    k = direction(b)
    τ = (zL - b.aim[3]) / k[3]
    s = τ - b.defocus
    sp = b.spot
    mf, ma = _cone_moments(b)
    c = mf / _sg_moment(sp.order)
    grow = c * s^2
    # The beam axes of a quad spread from the aim point, which the axis crosses at τ = 0.
    ma > 0 && (grow += ma / _sg_moment(sp.order) * τ^2)
    a = sqrt(sp.a^2 + grow)
    bb = sqrt(sp.b^2 + grow)
    return 2 * sqrt(a * bb), _sg_norm(sp.order) * a * bb
end

# Return the Gaussian of beam b on the plane z (`GaussianOverlap`). It consists of the
# center (x, y) where the beam axis crosses the plane and the covariance (xx, xy, yy) of
# the defocused core. The covariance comes from the moments of `_beam_at_plane`'s spot
# along the spot axes, projected along the beam.
function _plane_gaussian(b::Beam, z)
    k = direction(b)
    τ = (z - b.aim[3]) / k[3]
    s = τ - b.defocus
    sp = b.spot
    m2 = _sg_moment(sp.order)
    mf, ma = _cone_moments(b)
    grow = mf * s^2
    ma > 0 && (grow += ma * τ^2)       # a quad: the beam axes spread from the aim point
    va, vb = sp.a^2 * m2 + grow, sp.b^2 * m2 + grow
    e1, e2 = spot_axes(b)
    u1x, u1y = e1[1] - e1[3] * k[1] / k[3], e1[2] - e1[3] * k[2] / k[3]
    u2x, u2y = e2[1] - e2[3] * k[1] / k[3], e2[2] - e2[3] * k[2] / k[3]
    return (b.aim[1] + τ * k[1], b.aim[2] + τ * k[2],
            va * u1x^2 + vb * u2x^2, va * u1x * u1y + vb * u2x * u2y, va * u1y^2 + vb * u2y^2)
end

# The overlap of two plane Gaussians relative to the same two centered on one point: of
# the intensities (exp(−q/2)) and of their square roots (exp(−q/4)), q = Δᵀ S⁻¹ Δ.
function _gauss_overlap(gp, gq)
    dx, dy = gp[1] - gq[1], gp[2] - gq[2]
    a, b, c = gp[3] + gq[3], gp[4] + gq[4], gp[5] + gq[5]
    q = (c * dx^2 - 2b * dx * dy + a * dy^2) / (a * c - b^2)
    return exp(-q / 2), exp(-q / 4)
end

_overlap_planes(ov::GaussianOverlap, zl) =
    ov.planes == 1 ? [zl] : [zl + ov.depth * ((j - 1) / (ov.planes - 1) - 0.5) for j in 1:ov.planes]

# Returns the overlaps (intensity, square root) of every pair of the beams `bs` averaged
# over the planes of `ov` about z = zl, as two symmetric matrices (ones on the diagonal).
function _pair_overlaps(::Type{Tk}, bs, ov::GaussianOverlap, zl) where {Tk}
    n = length(bs)
    zs = _overlap_planes(ov, zl)
    G = [[_plane_gaussian(b, z) for z in zs] for b in bs]
    O, B = ones(Tk, n, n), ones(Tk, n, n)
    for p in 1:n, q in p+1:n
        o, s = zero(Tk), zero(Tk)
        for j in eachindex(zs)
            oj, sj = _gauss_overlap(G[p][j], G[q][j])
            o += oj
            s += sj
        end
        O[p, q] = O[q, p] = o / length(zs)
        B[p, q] = B[q, p] = s / length(zs)
    end
    return O, B
end

# Returns the factors on the gains (fK) and on the ion-wave amplitude coefficients (fD) of
# the pairs of the beams `bs` of one LEH (plane zl) under `ov`, from their exchange
# coefficients K (whose |K| weights the reference normalization).
function _overlap_factors(K::AbstractMatrix{Tk}, bs, ov::GaussianOverlap, zl) where {Tk}
    n = length(bs)
    O, B = _pair_overlaps(Tk, bs, ov, zl)
    ρK, ρD = ones(Tk, n, n), ones(Tk, n, n)
    if ov.reference !== nothing
        rb = map(bs) do b
            r = get(ov.reference, b.name, nothing)
            r === nothing && throw(ArgumentError("the overlap reference has no beam $(b.name)"))
            r
        end
        Or, Br = _pair_overlaps(Float64, rb, ov, zl)
        groups = unique(b.group for b in bs)
        gi = [findfirst(==(b.group), groups) for b in bs]
        ng = length(groups)
        sw, so, sb = (zeros(Tk, ng, ng) for _ in 1:3)
        for p in 1:n, q in p+1:n
            i, j = minmax(gi[p], gi[q])
            w = abs(K[p, q])
            sw[i, j] += w
            so[i, j] += w * Or[p, q]
            sb[i, j] += w * Br[p, q]
        end
        for p in 1:n, q in p+1:n
            i, j = minmax(gi[p], gi[q])
            rk = so[i, j] > 0 ? sw[i, j] / so[i, j] : one(Tk)
            rc = sb[i, j] > 0 ? sw[i, j] / sb[i, j] : one(Tk)
            ρK[p, q] = ρK[q, p] = rk
            ρD[p, q] = ρD[q, p] = rk / rc       # the clamped exchange scales as ρK / ρD = rc
        end
    end
    fK = ρK .* O
    fD = [B[p, q] > 0 ? ρD[p, q] * O[p, q] / B[p, q] : zero(Tk) for p in 1:n, q in 1:n]
    return fK, fD
end

apply_lpi(m::CBET, beams::AbstractVector{<:Beam}, time = 0.0) =
    _apply_cbet(m, beams, time, Threads.nthreads() > 1)

_cone_averaged(m::CBET) =
    m.bypass === nothing && m.overlap === nothing ? ["reduced CBET"] : String[]

# The promoted number type of the beams and of the model parameters, which may be dual
# numbers in a calibration.
function _cbet_number_type(m::CBET, beams, time)
    T = promote_type(mapreduce(b -> typeof(b.power), promote_type, beams),
                     mapreduce(b -> typeof(b.dlambda), promote_type, beams),
                     mapreduce(b -> eltype(b.aim), promote_type, beams))
    for f in (:ne_nc, :Te, :Ti, :electron_order, :mach, :flow, :multiplier, :clamp)
        v = getfield(m, f)
        v === nothing || (T = promote_type(T, typeof(_tvalue(v, time))))
    end
    return T
end

# `threaded = false` is the serial reference. Both paths give identical results
# for any thread count: each pair is written to separate slots of K and D, the two LEHs
# share no data, and no sum is taken in a thread-dependent order.
function _apply_cbet(m::CBET, beams::AbstractVector{<:Beam}, time, threaded::Bool)
    T = _cbet_number_type(m, beams, time)
    # every pair coefficient is built from T-typed inputs and Float64 constants
    Tk = promote_type(T, Float64)
    P = T[b.power for b in beams]
    zL = _tvalue(m.leh_z, time)
    clampv = m.clamp === nothing ? nothing : _tvalue(m.clamp, time)
    m.saturation in (:smooth, :min) ||
        throw(ArgumentError("saturation must be :smooth or :min (got $(m.saturation))"))
    sat = clampv === nothing ? nothing : (clampv, m.saturation === :min)
    idxs = Vector{Int}[]
    for top in (true, false)
        idx = [i for (i, b) in enumerate(beams) if (b.port[3] > 0) == top]
        length(idx) < 2 || push!(idxs, idx)
    end
    isempty(idxs) && return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
    geos = [[_beam_at_plane(beams[i], beams[i].port[3] > 0 ? zL : -zL) for i in idx]
            for idx in idxs]
    # The exchange coefficients K[p,q] = g_pq ℓ_pq / Ā_pq (antisymmetric) and the ion-wave
    # amplitude coefficients D[p,q] (symmetric) form one pair of matrices per LEH.
    Ks = [zeros(Tk, length(idx), length(idx)) for idx in idxs]
    Ds = [zeros(Tk, length(idx), length(idx)) for idx in idxs]
    tasks = [(l, p, q) for l in eachindex(idxs) for p in eachindex(idxs[l])
             for q in p+1:length(idxs[l])]
    _cbet_couplings!(Ks, Ds, _cbet_state(m, time), m.length, beams, idxs, geos, tasks, threaded)
    if m.overlap !== nothing
        m.bypass === nothing || throw(ArgumentError("a CBET zone takes a bypass or an overlap, not both"))
        for (l, idx) in enumerate(idxs)
            fK, fD = _overlap_factors(Ks[l], beams[idx], m.overlap, beams[idx[1]].port[3] > 0 ? zL : -zL)
            Ks[l] .*= fK
            Ds[l] .*= fD
        end
    end
    Pls = [P[idx] for idx in idxs]
    Aeffs = [[g[2] for g in geo] for geo in geos]
    if m.bypass === nothing
        qis = [_quad_ids(beams[idx]) for idx in idxs]
        _cbet_exchanges!(Pls, Ks, Ds, Aeffs, qis, sat, m.nsteps, threaded)
    else
        refs = _bypass_references(Ks, m, beams, idxs, tasks, zL, time, threaded)
        for (l, idx) in enumerate(idxs)
            bl = beams[idx]
            _bypass_exchange!(Pls[l], Ks[l], Ds[l], Aeffs[l], bl, first(bl).port[3] > 0 ? zL : -zL,
                              m.bypass, sat, m.nsteps, threaded, refs[l])
        end
    end
    for (idx, Pl) in zip(idxs, Pls)
        P[idx] = Pl
    end
    return [remake(b; power = P[i]) for (i, b) in enumerate(beams)]
end

# Returns the normalization reference at every LEH of `idxs`: the beams at the aims of the
# bypass reference, with their pair coefficients and effective areas, as (; K, D, Aeff, bs).
function _bypass_references(Ks::Vector{Matrix{Tk}}, m::CBET, beams, idxs, tasks, zL, time,
                            threaded::Bool) where {Tk}
    ref = m.bypass.reference
    atleh = falses(length(beams))
    atleh[reduce(vcat, idxs)] .= true
    rbeams = map(enumerate(beams)) do (i, b)
        atleh[i] || return b
        r = get(ref, b.name, nothing)
        r === nothing && throw(ArgumentError("the bypass reference has no beam $(b.name)"))
        remake(b; aim = eltype(b.aim).(r.aim))
    end
    geos = [[_beam_at_plane(rbeams[i], rbeams[i].port[3] > 0 ? zL : -zL) for i in idx] for idx in idxs]
    Kr = [zeros(Tk, length(idx), length(idx)) for idx in idxs]
    Dr = [zeros(Tk, length(idx), length(idx)) for idx in idxs]
    _cbet_couplings!(Kr, Dr, _cbet_state(m, time), m.length, rbeams, idxs, geos, tasks, threaded)
    return [(; K = Kr[l], D = Dr[l], Aeff = [g[2] for g in geos[l]], bs = rbeams[idx])
            for (l, idx) in enumerate(idxs)]
end

# This function is a barrier: the coefficient eltype is a type parameter of this method,
# so the threaded closure does not box it, and the state `st` of the model at this time
# (`_cbet_state`) is concretely typed in it.
function _cbet_couplings!(Ks::Vector{Matrix{Tk}}, Ds::Vector{Matrix{Tk}}, st::NamedTuple, len::Float64, beams,
                          idxs, geos, tasks, threaded::Bool) where {Tk}
    function pair!(j)
        l, p, q = tasks[j]
        idx, geo, K, D = idxs[l], geos[l], Ks[l], Ds[l]
        b, c = beams[idx[p]], beams[idx[q]]
        cosθ = clamp(dot(direction(b), direction(c)), -1.0, 1.0)
        sinθ = sqrt(max(1 - cosθ^2, 1e-12))
        ℓ = min(len, (geo[p][1] + geo[q][1]) / 2 / sinθ)
        Ā = sqrt(geo[p][2] * geo[q][2])
        g, d = _cbet_pair(st, b, c)
        kpq = g * ℓ / Ā
        K[p, q] = kpq
        K[q, p] = -kpq
        D[p, q] = D[q, p] = d
        return nothing
    end
    if threaded && length(tasks) > 1
        Threads.@threads for j in eachindex(tasks)
            pair!(j)
        end
    else
        foreach(pair!, eachindex(tasks))
    end
    return nothing
end

function _cbet_exchanges!(Pls, Ks, Ds, Aeffs, qis, clampv, nsteps, threaded::Bool)
    if threaded && length(Pls) > 1
        Threads.@threads for l in eachindex(Pls)
            _cbet_exchange!(Pls[l], Ks[l], Ds[l], Aeffs[l], qis[l], clampv, nsteps)
        end
    else
        for l in eachindex(Pls)
            _cbet_exchange!(Pls[l], Ks[l], Ds[l], Aeffs[l], qis[l], clampv, nsteps)
        end
    end
    return nothing
end

# Returns the index of the first beam of `bs` with the same `Beam.quad` name, for each
# beam. A beam without a quad name is a separate quad. The clamp limits the ion-wave
# amplitude of a pair of quads, so the beams of one quad add their intensities
# (`_quad_intensity!`).
function _quad_ids(bs)
    qi = collect(1:length(bs))
    first = Dict{String,Int}()
    for (p, b) in enumerate(bs)
        isempty(b.quad) || (qi[p] = get!(first, b.quad, p))
    end
    return qi
end

# Writes the quad intensity of each beam into I, the sum of x/Aeff over the beams of its
# quad. `qi` is the result of `_quad_ids`, in which the first beam of each quad has the
# lowest index.
function _quad_intensity!(I, x, Aeff, qi)
    fill!(I, zero(eltype(I)))
    for p in eachindex(x)
        I[qi[p]] += x[p] / Aeff[p]
    end
    for p in eachindex(x)
        qi[p] == p || (I[p] = I[qi[p]])
    end
    return I
end

# RK4 integration of dP_p/dτ = P_p Σ_q K_pq S_pq P_q over τ ∈ [0, 1] in place. The
# saturation factor is S_pq = 1/√(1 + (δn_pq/clamp)²) when smooth and min(1, clamp/δn_pq)
# when hard, with δn_pq = D_pq √(I_p I_q) on the quad intensities. It is symmetric in p
# and q, so power is conserved. `clampv` is `nothing` or (clamp, hard). Work buffers are
# allocated once per call.
function _cbet_exchange!(x::AbstractVector, K, D, Aeff, qi, clampv, nsteps)
    k1, k2, k3, k4, y = similar(x), similar(x), similar(x), similar(x), similar(x)
    I = similar(x, promote_type(eltype(x), eltype(Aeff)))
    h = 1 / nsteps
    for _ in 1:nsteps
        _cbet_rate!(k1, x, K, D, Aeff, qi, clampv, I)
        y .= x .+ (h / 2) .* k1
        _cbet_rate!(k2, y, K, D, Aeff, qi, clampv, I)
        y .= x .+ (h / 2) .* k2
        _cbet_rate!(k3, y, K, D, Aeff, qi, clampv, I)
        y .= x .+ h .* k3
        _cbet_rate!(k4, y, K, D, Aeff, qi, clampv, I)
        x .= x .+ (h / 6) .* (k1 .+ 2 .* k2 .+ 2 .* k3 .+ k4)
    end
    return x
end

function _cbet_rate!(out, x, K, D, Aeff, qi, ::Nothing, I)
    mul!(out, K, x)
    out .= x .* out
    return out
end

function _cbet_rate!(out, x, K, D, Aeff, qi, sat::Tuple, I)
    clampv, hard = sat
    n = length(x)
    _quad_intensity!(I, x, Aeff, qi)
    for p in 1:n
        acc = zero(eltype(x))
        for q in 1:n
            q == p && continue
            δn = D[p, q] * sqrt(max(I[p] * I[q], zero(I[p])))
            s = hard ? (δn <= clampv ? one(δn) : clampv / δn) : 1 / sqrt(1 + (δn / clampv)^2)
            acc += K[p, q] * x[q] * s
        end
        out[p] = x[p] * acc
    end
    return out
end

"""
    ion_wave_amplitude(m::CBET, b, c, t = 0.0; beams = (b, c)) -> δn/n

Linear ion-acoustic density perturbation driven by the quads of beams `b` and `c` at their
LEH plane intensities, for comparison with `m.clamp`. A quad's intensity is the sum over
the entries of `beams` that share the beam's `quad` name and entrance hole. Pass the full
beam list for a quad split into beams. A beam without a quad name is a separate quad.
"""
function ion_wave_amplitude(m::CBET, b::Beam, c::Beam, t = 0.0; beams = (b, c))
    zL = _tvalue(m.leh_z, t) * (b.port[3] > 0 ? 1 : -1)
    _, d = _cbet_pair(m, b, c, t)
    function quad_intensity(a)
        I = a.power / _beam_at_plane(a, zL)[2]
        isempty(a.quad) && return I
        for o in beams
            (o === a || o.quad != a.quad || (o.port[3] > 0) != (a.port[3] > 0)) && continue
            I += o.power / _beam_at_plane(o, zL)[2]
        end
        return I
    end
    return d * sqrt(quad_intensity(b) * quad_intensity(c))
end

"""
    TwoZoneCBET(outside::CBET, inside::CBET)
    TwoZoneCBET(; leh_z, offset = 0.5, outside = (;), inside = (;))

CBET in two crossing zones per entrance hole, applied in the order in which the beams meet
them. The `outside` zone lies outside the LEH, in the supersonic outflow, where the
Doppler shift of the flow moves power from the inner cones to the outer ones even without
detuning. The `inside` zone lies inside the LEH, in slow flow, where the transfer is set
by the wavelength detuning; red-detuned inner cones take power from the outer cones. Each
zone is a full [`CBET`](@ref) with a separate crossing plane, flow (signed `mach` or
`flow`), plasma state (`ne_nc`, `Te`, `Ti`, `ions`, as numbers, functions of time or
`(times, values)` tables), `clamp`, `multiplier` and `length`, and stays generic in the
number type.

The keyword form places the zones `offset` (mm) outside and inside the LEH planes
`±leh_z` and passes `outside`/`inside` (NamedTuples) to `CBET`; their defaults are
Mach 2 outflow outside (the near-sonic LEH flow turns supersonic outside, Michel et al.
2013) and Mach 0 inside. Both are engineering defaults; neither is measured. In a low-fill
hohlraum the net transfer is the balance of the two. In Pickworth et al. 2020's HYDRA
runs, power is transferred from the inner to the outer cones outside the LEH and from the
outer to the inner cones inside. For this reason Δλ = 0 does not give zero transfer in
such a hohlraum; I-Raum needed ~0.5 Å to cancel flow-driven CBET (NC24).
[`n221204_cbet`](@ref Briareus.Benchmarks.n221204_cbet) is a version calibrated to the N221204 HYDRA transfer.
"""
struct TwoZoneCBET <: LaserPlasmaModel
    outside::CBET
    inside::CBET
end

_zshift(z::Real, d) = z + d
_zshift(z, d) = t -> _tvalue(z, t) + d

function TwoZoneCBET(; leh_z, offset::Real = 0.5, outside = (;), inside = (;))
    return TwoZoneCBET(CBET(; leh_z = _zshift(leh_z, offset), mach = 2.0, outside...),
                       CBET(; leh_z = _zshift(leh_z, -offset), mach = 0.0, inside...))
end

apply_lpi(m::TwoZoneCBET, beams::AbstractVector{<:Beam}, time = 0.0) =
    apply_lpi(m.inside, apply_lpi(m.outside, beams, time), time)

_cone_averaged(m::TwoZoneCBET) = unique!([_cone_averaged(m.outside); _cone_averaged(m.inside)])

"""
    remake(m::CBET; kwargs...) -> CBET
    remake(m::TwoZoneCBET; outside = (;), inside = (;)) -> TwoZoneCBET

Returns a copy of `m` with the given fields of [`CBET`](@ref) replaced, for example
`remake(m; clamp = 0.004)`. For a two-zone model, `outside` and `inside` are named tuples
with the fields to replace in each zone, as in
`remake(hybride_cbet_iraum(); inside = (; multiplier = 1.3))`. The fitted parameters of a
calibrated model are strongly correlated, so changing one of them moves the model away from
its calibration data.
"""
remake(m::CBET; kwargs...) = _cbet_with(m, Dict{Symbol,Any}(kwargs))
remake(m::TwoZoneCBET; outside::NamedTuple = (;), inside::NamedTuple = (;)) =
    TwoZoneCBET(remake(m.outside; outside...), remake(m.inside; inside...))

"""
    ray_bypass(m::CBET, bypass) -> CBET
    ray_bypass(m::TwoZoneCBET, bypass) -> TwoZoneCBET

Return `m` with the exchange resolved across the crossing plane ([`RayBypass`](@ref)) in
every zone, for example `ray_bypass(hybride_cbet_iraum(), RayBypass(reference = beams))`
for the beams of its calibration. `bypass = nothing` restores the reduced model.
"""
ray_bypass(m::CBET, bypass::Union{Nothing,RayBypass}) =
    _cbet_with(m, Dict{Symbol,Any}(:bypass => bypass))
ray_bypass(m::TwoZoneCBET, bypass::Union{Nothing,RayBypass}) =
    TwoZoneCBET(ray_bypass(m.outside, bypass), ray_bypass(m.inside, bypass))

"""
    with_overlap(m::CBET, overlap = GaussianOverlap()) -> CBET
    with_overlap(m::TwoZoneCBET, overlap = GaussianOverlap()) -> TwoZoneCBET

`m` with its pair couplings weighted by the overlap of the beams on the crossing plane
([`GaussianOverlap`](@ref)) in every zone, e.g.
`with_overlap(hybride_cbet_iraum(), GaussianOverlap(reference = beams))` for the beams of its
calibration shots. `overlap = nothing` restores the reduced model.
"""
with_overlap(m::CBET, overlap::Union{Nothing,GaussianOverlap} = GaussianOverlap()) =
    _cbet_with(m, Dict{Symbol,Any}(:overlap => overlap))
with_overlap(m::TwoZoneCBET, overlap::Union{Nothing,GaussianOverlap} = GaussianOverlap()) =
    TwoZoneCBET(with_overlap(m.outside, overlap), with_overlap(m.inside, overlap))

"""
    cbet_overlap(m::CBET, beams, time = 0.0; overlap = m.overlap) -> (; linear, clamped)
    cbet_overlap(m::TwoZoneCBET, beams, time = 0.0; ...) -> (; outside, inside)

The factors of [`GaussianOverlap`](@ref) on the exchange of every pair of `beams` in a
zone, as two symmetric matrices in the order of `beams`: `linear` on the exchange at low
gain (the gain factor) and `clamped` on the exchange in the clamped limit. Pairs at
different LEHs are 0, and the diagonal is 1. `overlap` defaults to that of the zone, or
`GaussianOverlap()` without one. A factor below 1 marks a pair that couples less than in
the reduced model; with a `reference`, the factors of the reference beams average 1 over
each pair of cones (weighted by the gains).
"""
function cbet_overlap(m::CBET, beams::AbstractVector{<:Beam}, time = 0.0;
                      overlap::GaussianOverlap = m.overlap === nothing ? GaussianOverlap() : m.overlap)
    base = _cbet_with(m, Dict{Symbol,Any}(:overlap => nothing, :bypass => nothing))
    st = _cbet_state(base, time)
    zL = _tvalue(m.leh_z, time)
    n = length(beams)
    T = promote_type(mapreduce(b -> typeof(b.power), promote_type, beams), mapreduce(b -> eltype(b.aim), promote_type, beams),
                     Float64)
    L, C = zeros(T, n, n), zeros(T, n, n)
    for top in (true, false)
        idx = [i for (i, b) in enumerate(beams) if (b.port[3] > 0) == top]
        isempty(idx) && continue
        bs = beams[idx]
        zl = top ? zL : -zL
        geo = [_beam_at_plane(b, zl) for b in bs]
        K = zeros(T, length(idx), length(idx))
        for p in eachindex(bs), q in p+1:length(bs)
            cosθ = clamp(dot(direction(bs[p]), direction(bs[q])), -1.0, 1.0)
            ℓ = min(m.length, (geo[p][1] + geo[q][1]) / 2 / sqrt(max(1 - cosθ^2, 1e-12)))
            K[p, q] = _cbet_pair(st, bs[p], bs[q])[1] * ℓ / sqrt(geo[p][2] * geo[q][2])
            K[q, p] = -K[p, q]
        end
        fK, fD = _overlap_factors(K, bs, overlap, zl)
        L[idx, idx] = fK
        C[idx, idx] = [fD[p, q] > 0 ? fK[p, q] / fD[p, q] : zero(T) for p in eachindex(bs), q in eachindex(bs)]
    end
    return (; linear = L, clamped = C)
end
cbet_overlap(m::TwoZoneCBET, beams::AbstractVector{<:Beam}, time = 0.0; kwargs...) =
    (; outside = cbet_overlap(m.outside, beams, time; kwargs...), inside = cbet_overlap(m.inside, beams, time; kwargs...))

# The ray-bypass exchange (`RayBypass`) of the beams `bs` of one LEH, whose plane is z = zL,
# in place on their powers `x`. K, D and Aeff are the reduced model's pair coefficients
# (K = g ℓ / Ā) and effective areas. `ref` contains the same coefficients for the beams at
# the reference aims, as (; K, D, Aeff, bs). The normalization uses the beam cells at those
# aims.
function _bypass_exchange!(x::AbstractVector, K::AbstractMatrix{Tk}, D, Aeff, bs, zL, rb::RayBypass,
                           sat, nsteps, threaded::Bool, ref) where {Tk}
    n = length(bs)
    groups = unique(b.group for b in bs)
    gi = [findfirst(==(b.group), groups) for b in bs]
    ng = length(groups)
    xT = Tk.(x)
    S, Sr = _bypass_setup(Tk, bs, zL, rb, threaded), _bypass_setup(Tk, ref.bs, zL, rb, threaded)
    pair_area(A) = [sqrt(A[p] * A[q]) for p in 1:n, q in 1:n]
    Ab, Abr = pair_area(Aeff), pair_area(ref.Aeff)
    ρK, ρD = _bypass_norm(xT, ref.K, Abr, Sr.W, Sr.kz, Sr.a, gi, ng)
    # in-cell coefficients: K_c = ρK g ℓ / √(A_p A_q) with the normal areas A = |k_z| a of
    # the cell, so that identical, coincident flat beams reproduce the reduced model
    cellK(S, K, Ab) = [p == q ? zero(Tk) : ρK[p, q] * K[p, q] * Ab[p, q] / (S.a * sqrt(S.kz[p] * S.kz[q]))
                       for p in 1:n, q in 1:n]
    E1 = _reduced_exchange(xT, ref.K, ref.D, ref.Aeff, sat, nsteps, gi, Sr.qid, ng)
    λ = _bypass_factors(Sr, xT, cellK(Sr, ref.K, Abr), ρD .* ref.D, E1, gi, ng, sat, rb, threaded)
    Pc = _bypass_run(S, xT, cellK(S, K, Ab), ρD .* D, λ, gi, ng, sat, rb.nsteps, threaded)[2]
    for p in 1:n
        # a beam that misses the grid entirely (no weight) passes unchanged
        x[p] = iszero(sum(view(S.W, :, p))) ? x[p] : sum(view(Pc, :, p))
    end
    return x
end

# The cells of the bypass exchange of the beams `bs` on the plane z = zL: the cell area a,
# |k_z| of each beam, the weights W (`_bypass_weights`) and the beams present in each cell.
function _bypass_setup(::Type{Tk}, bs, zL, rb::RayBypass, threaded::Bool) where {Tk}
    pts, a = _bypass_grid(bs, zL, rb.cell)
    kz = [abs(direction(b)[3]) for b in bs]
    W = _bypass_weights(Tk, bs, pts, rb.profile, threaded)
    n = length(bs)
    thr = [1e-6 * maximum(ForwardDiff.value, view(W, :, p)) for p in 1:n]
    acts = [[p for p in 1:n if ForwardDiff.value(W[c, p]) > thr[p]] for c in axes(W, 1)]
    return (; a, kz, W, acts, qid = _quad_ids(bs))
end

# The reduced model's exchange between the groups (E[i, j]: power gained by group i from
# group j), the target of the bypass factors.
function _reduced_exchange(x, K, D, Aeff, sat, nsteps, gi, qid, ng)
    E1 = zeros(eltype(x), ng, ng)
    on = findall(v -> ForwardDiff.value(v) > 0, x)
    length(on) > 1 || return E1
    w = _CellWork(eltype(x), eltype(K), length(on), ng)
    for (i, p) in enumerate(on)
        w.x[i] = x[p]
    end
    _load_cell!(w, on, K, D, Aeff, gi, qid)
    _cell_exchange!(w, length(on), _cell_clamp(sat), nsteps, E1)
    return E1
end

# Runs the exchange of every cell of S at the group-pair gain factors λ. Returns the
# group-pair exchange (power gained by group i from group j) summed over the cells in cell
# order, and the power of every beam (column) in every cell (row). The number type is that
# of the inputs, so that the same run serves values, duals and the Jacobian in λ.
function _bypass_run(S, x, K0, Dn, λ, gi, ng, sat, nsteps, threaded::Bool)
    T = promote_type(eltype(x), eltype(K0), eltype(Dn), eltype(λ), eltype(S.W))
    n = length(x)
    Kn = T[K0[p, q] * λ[gi[p], gi[q]] for p in 1:n, q in 1:n]
    Pc = Matrix{T}(undef, size(S.W, 1), n)
    Ecs = [zeros(T, ng, ng) for _ in axes(S.W, 1)]
    _bypass_cells!(Pc, Ecs, S, x, Kn, Dn, gi, sat, nsteps, threaded)
    return reduce(+, Ecs), Pc
end

function _bypass_cells!(Pc::Matrix{T}, Ecs, S, x, Kn, Dn, gi, sat, nsteps, threaded::Bool) where {T}
    W, acts = S.W, S.acts
    A = S.kz .* S.a
    clampv = _cell_clamp(sat)
    nch = threaded ? 4 * Threads.nthreads() : 1
    function chunk!(k)
        w = _CellWork(T, T, maximum(length, acts; init = 0), size(first(Ecs), 1))
        for c in k:nch:size(Pc, 1)
            act = acts[c]
            for p in axes(Pc, 2)
                Pc[c, p] = x[p] * W[c, p]
            end
            length(act) < 2 && continue
            for (i, p) in enumerate(act)
                w.x[i] = Pc[c, p]
            end
            _load_cell!(w, act, Kn, Dn, A, gi, S.qid)
            _cell_exchange!(w, length(act), clampv, nsteps, Ecs[c])
            for (i, p) in enumerate(act)
                Pc[c, p] = w.x[i]
            end
        end
        return nothing
    end
    if threaded
        Threads.@threads for k in 1:nch
            chunk!(k)
        end
    else
        chunk!(1)
    end
    return nothing
end

# The gain factors λ_ij of the pairs of groups at which the bypass exchange on the cells S
# equals the target E1.
function _bypass_factors(S, x::AbstractVector{Tk}, K0, Dn, E1, gi, ng, sat, rb::RayBypass,
                         threaded::Bool) where {Tk}
    val = ForwardDiff.value
    Sv = (; S.a, S.kz, W = val.(S.W), S.acts, S.qid)
    xv, K0v, Dnv = val.(x), val.(K0), val.(Dn)
    satv = sat === nothing ? nothing : (val(sat[1]), sat[2])
    runv(λ) = _bypass_run(Sv, xv, K0v, Dnv, λ, gi, ng, satv, rb.nsteps, threaded)[1]
    run(λ) = _bypass_run(S, x, K0, Dn, λ, gi, ng, sat, rb.nsteps, threaded)[1]
    return _matched_factors(runv, run, E1, sum(xv), rb.rtol)[1]
end

# The factors λ_ij at which the exchange equals the target E1 (`_bypass_solve`). `run` maps
# the factors to the exchange of inputs of number type Tk, and `runv` to that of their
# values, on which the solve runs. With ForwardDiff duals the factors then receive the
# derivatives of the solution by the implicit function theorem, ∂y/∂u = −(∂f/∂y)⁻¹ ∂f/∂u
# for f = ln(E/E1) and y = ln λ, with ∂f/∂y from one run in duals of y and ∂f/∂u from one
# run at the solved factors. Pairs at a bound of λ, or whose |f| is above 10 rtol (the
# overlaps cannot carry the exchange), have the derivatives of a fixed factor. The second
# value returned is the largest |E − E1| from `_bypass_solve`.
function _matched_factors(runv, run, E1::AbstractMatrix{Tk}, Ptot, rtol) where {Tk}
    val = ForwardDiff.value
    E1v = val.(E1)
    ng = size(E1, 1)
    pairs, y, missed = _bypass_solve(runv, E1v, Ptot, rtol)
    setλ(y) = (l = ones(eltype(y), ng, ng); for (k, (i, j)) in enumerate(pairs); l[i, j] = l[j, i] = exp(y[k]); end; l)
    λv = setλ(y)
    eltype(E1v) === Tk && return λv, missed
    isempty(pairs) && return Tk.(λv), missed
    fpair(E, E1) = [log(E[i, j] / E1[i, j]) for (i, j) in pairs]
    Jy = ForwardDiff.jacobian(yy -> fpair(runv(setλ(yy)), E1v), y)
    fd = fpair(run(Tk.(λv)), E1)
    fv = val.(fd)
    lo, hi = log(0.01), log(100.0)
    free = [k for k in eachindex(y) if lo < y[k] < hi && abs(fv[k]) <= 10 * rtol]
    yT = Tk.(y)
    isempty(free) || (yT[free] .-= inv(Jy[free, free]) * (fd[free] .- fv[free]))
    return setλ(yT), missed
end

# Solves for the gain factors λ_ij of the pairs of groups (i < j) at which the bypass
# exchange E_ij equals the reduced model's E1_ij to rtol of it, jointly: the pairs share
# donors, so raising one factor lowers the exchange of the others. Broyden's method on
# y = ln λ against f = ln(E/E1), from the Jacobian I (exchange proportional to the gain),
# with steps of at most 0.7 in y and halved while a ratio E/E1 is not positive. The
# iteration stops when no halving keeps every sign, or when the largest |f| has not fallen
# by 1% in four iterations (the overlaps cannot carry the exchange), and returns the best
# factors. Pairs whose target is below 10⁻⁹ of the total power, or has a different sign
# from the first run, have λ = 1. The factors are limited to [0.01, 100]. `run` maps the
# factors to the exchange. Returns the pairs solved for, y = ln λ of each, and the largest
# |E − E1| (TW) over all pairs above 10⁻⁹. A pair of different sign enters this maximum
# with its exchange in the first run.
function _bypass_solve(run, E1, Ptot, rtol; maxiter = 30)
    ng = size(E1, 1)
    T = eltype(E1)
    val = ForwardDiff.value
    E = run(ones(T, ng, ng))
    targets = [(i, j) for i in 1:ng for j in i+1:ng if abs(val(E1[i, j])) > 1e-9 * Ptot]
    samesign((i, j)) = sign(val(E1[i, j])) == sign(val(E[i, j]))
    pairs = filter(samesign, targets)
    missed = maximum(((i, j),) -> Float64(abs(val(E[i, j] - E1[i, j]))), filter(!samesign, targets); init = 0.0)
    isempty(pairs) && return pairs, T[], missed
    npair = length(pairs)
    resid(E) = [E[i, j] / E1[i, j] for (i, j) in pairs]
    y = zeros(T, npair)
    f = log.(resid(E))
    J = Matrix{T}(LinearAlgebra.I, npair, npair)
    setλ(y) = (l = ones(T, ng, ng); for (k, (i, j)) in enumerate(pairs); l[i, j] = l[j, i] = exp(y[k]); end; l)
    lo, hi = log(0.01), log(100.0)
    norm∞(f) = maximum(v -> abs(val(v)), f)
    ybest, best, fbest, stall = y, f, norm∞(f), 0
    for _ in 1:maxiter
        norm∞(f) <= rtol && break
        dy = -(J \ f)
        dy .*= min(1.0, 0.7 / norm∞(dy))
        local ynew, r
        for _ in 1:6
            ynew = clamp.(y .+ dy, lo, hi)
            r = resid(run(setλ(ynew)))
            all(v -> val(v) > 0, r) && break
            dy ./= 2
        end
        all(v -> val(v) > 0, r) || break     # no step keeps every sign
        fnew = log.(r)
        s = ynew .- y
        ss = sum(abs2, s)
        val(ss) > 0 && (J .+= ((fnew .- f) .- J * s) * s' ./ ss)
        y, f = ynew, fnew
        # where the overlaps cannot carry the exchange, the residual stops falling
        if norm∞(f) < 0.99 * fbest
            ybest, best, fbest, stall = y, f, norm∞(f), 0
        else
            (stall += 1) >= 4 && break
        end
    end
    norm∞(f) > fbest && ((y, f) = (ybest, best))
    for (k, (i, j)) in enumerate(pairs)
        missed = max(missed, Float64(abs(val(E1[i, j]) * expm1(val(f[k])))))
    end
    return pairs, y, missed
end

# The exchange of one cell, dP_p/dτ = P_p Σ_q K_pq S_pq P_q over τ ∈ [0, 1] as in
# `_cbet_exchange!`, with the exchange between beams of different groups accumulated into
# E (E[i, j]: power gained by group i from group j). Local gains can be many times those of
# the reduced model: where a weak ray crosses the core of a strong beam, δn is below the
# clamp and the weak ray grows exponentially until it reaches it. Each RK4 step is
# therefore at most 1/nsteps and at most 0.5 over the largest rate |d ln P/dτ| at its
# start. The step count is not bounded. The power change of each beam is the RK4
# combination of its pair exchanges, so the total of the cell is conserved and the power
# change of every group equals the exchange accumulated into E, both to rounding. With
# E = nothing the exchange between groups is not computed. K is antisymmetric and D
# symmetric, so each pair is computed once.
const _BYPASS_HR = 0.5

# The state and the work arrays of one cell of at most n beams: the powers x, the pair
# coefficients K and D (upper triangles), the areas A of the beams normal to their axes,
# the group of each beam, and the index in the cell of the first beam of its quad. The
# coefficients have number type C, which is Float64 where only the powers have derivatives.
struct _CellWork{T,C}
    x::Vector{T}
    y::Vector{T}
    s::Vector{T}
    r::NTuple{4,Vector{T}}
    F::NTuple{4,Matrix{T}}
    K::Matrix{C}
    D::Matrix{C}
    A::Vector{C}
    group::Vector{Int}
    quad::Vector{Int}
end
_CellWork(::Type{T}, ::Type{C}, n, ng) where {T,C} =
    _CellWork{T,C}(zeros(T, n), zeros(T, n), zeros(T, n), ntuple(_ -> zeros(T, n), 4),
                   ntuple(_ -> zeros(T, ng, ng), 4), zeros(C, n, n), zeros(C, n, n), zeros(C, n), zeros(Int, n), zeros(Int, n))

# Copies the coefficients of the beams `act` present in a cell. `qid` labels the quad of
# each beam.
function _load_cell!(w::_CellWork, act, K, D, A, gi, qid)
    @inbounds for (j, q) in enumerate(act)
        w.A[j] = A[q]
        w.group[j] = gi[q]
        w.quad[j] = j
        for i in 1:j-1
            p = act[i]
            w.K[i, j] = K[p, q]
            w.D[i, j] = D[p, q]
            w.quad[j] == j && qid[p] == qid[q] && (w.quad[j] = i)
        end
    end
    return w
end

# The clamp of a zone as (value, kind), with the kinds 0 (none), 1 (hard) and 2 (smooth).
_cell_clamp(::Nothing) = (Inf, 0)
_cell_clamp(sat::Tuple) = (sat[1], sat[2] ? 1 : 2)

# Advances the powers w.x of the first n beams of the cell.
function _cell_exchange!(w::_CellWork{T}, n, clampv, nsteps, E) where {T}
    x, y = w.x, w.y
    r1, r2, r3, r4 = w.r
    F1, F2, F3, F4 = E === nothing ? ntuple(_ -> nothing, 4) : w.F
    val = ForwardDiff.value
    τ = zero(T)
    @inbounds while val(τ) < 1 - 1e-12
        _cell_rates!(r1, x, w, n, clampv, F1)
        # The step length depends on the rate, so it also has a derivative. Without it, the
        # derivative of a clamped exchange has a relative error of about 1e-5.
        rmax = zero(T)
        for i in 1:n
            rmax = max(rmax, abs(r1[i]))
        end
        h = min(T(1 / nsteps), 1 - τ)
        val(rmax) > 0 && (h = min(h, _BYPASS_HR / rmax))
        for i in 1:n
            r1[i] *= x[i]
            y[i] = x[i] + (h / 2) * r1[i]
        end
        _cell_rates!(r2, y, w, n, clampv, F2)
        for i in 1:n
            r2[i] *= y[i]
            y[i] = x[i] + (h / 2) * r2[i]
        end
        _cell_rates!(r3, y, w, n, clampv, F3)
        for i in 1:n
            r3[i] *= y[i]
            y[i] = x[i] + h * r3[i]
        end
        _cell_rates!(r4, y, w, n, clampv, F4)
        for i in 1:n
            x[i] += (h / 6) * (r1[i] + 2 * r2[i] + 2 * r3[i] + y[i] * r4[i])
        end
        E === nothing || (E .+= (h / 6) .* (F1 .+ 2 .* F2 .+ 2 .* F3 .+ F4))
        τ += h
    end
    return w
end

# Returns d(ln P_p)/dτ = Σ_q K_pq S_pq P_q at the powers x in `r`, and the exchange rates
# between groups in F. The clamp acts on the quad intensities in the cell.
function _cell_rates!(r::Vector{T}, x, w::_CellWork{T}, n, (clampv, kind), F) where {T}
    s, K, D, quad, group = w.s, w.K, w.D, w.quad, w.group
    F === nothing || fill!(F, zero(T))
    @inbounds begin
        for i in 1:n
            r[i] = zero(T)
            s[i] = zero(T)
        end
        if kind != 0
            for i in 1:n
                s[quad[i]] += x[i] / w.A[i]
            end
            for i in 1:n
                j = quad[i]                         # j ≤ i, and √I of the quad is taken at j = i
                s[i] = j < i ? s[j] : s[i] > 0 ? sqrt(s[i]) : zero(T)
            end
        end
        for j in 2:n, i in 1:j-1
            k = K[i, j]
            iszero(k) && continue
            g = T(k)
            if kind != 0
                δn = D[i, j] * s[i] * s[j]
                if kind == 1
                    δn > clampv && (g *= clampv / δn)
                else
                    g /= sqrt(1 + (δn / clampv)^2)
                end
            end
            r[i] += g * x[j]
            r[j] -= g * x[i]
            if F !== nothing && group[i] != group[j]
                f = g * x[i] * x[j]
                F[group[i], group[j]] += f
                F[group[j], group[i]] -= f
            end
        end
    end
    return r
end

# Cell centers and the cell area of the lattice that covers the footprint of every beam on
# the plane.
function _bypass_grid(bs, zL, h)
    is, js = _beam_lattice(bs, (zL,), h)
    pts = [Vec3((i + 0.5) * h, (j + 0.5) * h, zL) for j in js for i in is]
    return pts, h^2
end

# The index ranges in x and y of the cells that cover the footprint of every beam on the
# planes `zs`. Cell i is centered at (i + 1/2) h, so the lattice is anchored at the axis
# and its cells do not move with the beams.
function _beam_lattice(bs, zs, h)
    xlo, xhi, ylo, yhi = Inf, -Inf, Inf, -Inf
    for b in bs, z in zs
        x, y, R = _plane_footprint(b, z)
        xlo, xhi = min(xlo, x - R), max(xhi, x + R)
        ylo, yhi = min(ylo, y - R), max(yhi, y + R)
    end
    return floor(Int, xlo / h):ceil(Int, xhi / h) - 1, floor(Int, ylo / h):ceil(Int, yhi / h) - 1
end

# The center (x, y) and the radius of a circle on the plane z that contains the profile of
# the beam (`_bypass_reach`), on values.
function _plane_footprint(b::Beam, z)
    k = direction(b)
    aim = ForwardDiff.value.(b.aim)
    τ = (z - aim[3]) / k[3]
    c = aim + τ * k
    return c[1], c[2], _bypass_reach(b, τ - ForwardDiff.value(b.defocus)) / abs(k[3])
end

# Radius (mm, normal to the beam) beyond which the profile of `b` is below 10⁻⁶ of its
# peak, a distance s from best focus, under the wider of the two defocus laws (VisRad's
# a(z)² = a² + z²/(2F²)) plus the geometric reach of the aperture, with 10% margin. The
# beams of a quad spread from the aim point, which is a defocus away from best focus.
function _bypass_reach(b::Beam, s)
    sp = b.spot
    a = max(ForwardDiff.value(sp.a), ForwardDiff.value(sp.b))
    r = log(1e6)^(1 / sp.order) * a
    sp.halo > 0 && (r = max(r, log(1e6)^(1 / sp.halo_order) * sp.halo_scale * a))
    F = b.fnumber
    cone = _cone_reach(b)
    spread = b.aperture === :quad ? abs(ForwardDiff.value(b.defocus)) * cone : 0.0
    return 1.1 * (sqrt(r^2 + s^2 / (2F^2)) + abs(s) * cone + spread)
end

# Returns the intensity of the beam `b` at unit power as a function of the point: the f-cone
# sum of deposition, on the directions of the default `ncone`, or a `VisRadProfile`.
function _unit_intensity(b::Beam, ::Nothing)
    f = BeamFrame(remake(b; power = one(b.power)))
    ds, _ = cone_directions(_value_beam(b), 13)
    return x -> _cone_mean_intensity(f, ds, x)
end
function _unit_intensity(b::Beam, prof::VisRadProfile)
    u = remake(b; power = one(b.power))
    f = _VRFrame(BeamFrame(u), _vr_envelope(prof, u), prof.taper)
    return x -> _vr_intensity(f, x)
end

# Fraction of the power of each beam (column) in each cell (row): the intensity on the plane
# times |k_z|, normalized over the cells. A beam of zero power has a zero column.
function _bypass_weights(::Type{Tk}, bs, pts, prof, threaded::Bool) where {Tk}
    W = zeros(Tk, length(pts), length(bs))
    function col!(p)
        iszero(bs[p].power) && return nothing
        f = _unit_intensity(bs[p], prof)
        for (c, x) in enumerate(pts)
            W[c, p] = f(x)
        end
        s = sum(view(W, :, p))
        iszero(s) || (W[:, p] ./= s)
        return nothing
    end
    if threaded && length(bs) > 1
        Threads.@threads for p in eachindex(bs)
            col!(p)
        end
    else
        foreach(col!, eachindex(bs))
    end
    return W
end

# Per-pair scale factors (ρK on the gain, ρD on the ion-wave amplitude) that give each
# pair of groups the total exchange of the reduced model at low gain and in the clamped
# limit (`RayBypass`). Linear: Σ|K| P_p P_q over Σ|K| Ā P_p P_q Ω_pq, with
# Ω_pq = Σ_c w_cp w_cq / (a √(k_zp k_zq)) the overlap of the two intensities. Clamped,
# where the exchange of a pair is g ℓ clamp/D √(P_p P_q) times the Bhattacharyya
# coefficient B_pq = Σ_c √(w_cp w_cq) in cells: ρD = ρK Σ|K| Ā √(P_p P_q) B_pq over Σ|K| Ā √(P_p P_q).
function _bypass_norm(x, K::AbstractMatrix{Tk}, Ab, W, kz, a, gi, ng) where {Tk}
    n = length(x)
    sq(v) = v > 0 ? sqrt(v) : zero(v)
    W1 = W ./ sqrt.(a .* kz')
    Ω = W1' * W1
    W2 = sq.(W)
    B = W2' * W2
    nl, dl, nc, dc = (zeros(Tk, ng, ng) for _ in 1:4)
    for p in 1:n, q in p+1:n
        iszero(K[p, q]) && continue
        i, j = minmax(gi[p], gi[q])
        k = abs(K[p, q])
        xx = x[p] * x[q]
        nl[i, j] += k * xx
        dl[i, j] += k * Ab[p, q] * xx * Ω[p, q]
        r = k * Ab[p, q] * sq(xx)
        nc[i, j] += r
        dc[i, j] += r * B[p, q]
    end
    ρKg = [dl[i, j] > 0 ? nl[i, j] / dl[i, j] : one(Tk) for i in 1:ng, j in 1:ng]
    ρDg = [ρKg[i, j] * (nc[i, j] > 0 ? dc[i, j] / nc[i, j] : one(Tk)) for i in 1:ng, j in 1:ng]
    ρK = [ρKg[minmax(gi[p], gi[q])...] for p in 1:n, q in 1:n]
    ρD = [ρDg[minmax(gi[p], gi[q])...] for p in 1:n, q in 1:n]
    return ρK, ρD
end

"""
    pulse_rise(pulse; lookback = 1.0, delta = 0.15) -> t

Start of the rise to peak power (ns) of `pulse`, a [`PulseShape`](@ref) or
`(times, powers)`. The start is the knee where the tangent at the half-maximum crossing
t½ (slope over t½ ± `delta`) meets the power `lookback` ns before t½, the step the rise
leaves. It is
invariant to a scale factor on the power, so delivered and HYDRA-degraded inputs give
nearly the same time: 4.11 ns on N221204's delivered pulse ([`n221204_pulse`](@ref Briareus.Benchmarks.n221204_pulse)),
4.0 on PRE 109 Fig. 9's degraded input powers, where the HYDRA deck switches its CBET
clamp ("until the beginning of the rise to peak power", 3.9–4.1 ns). This is an
engineering definition for pulses with one main rise.
"""
pulse_rise(p::PulseShape; kw...) = pulse_rise((p.t, p.p); kw...)
function pulse_rise(p::Tuple{<:AbstractVector,<:AbstractVector}; lookback = 1.0, delta = 0.15)
    t, P = p
    half = maximum(P) / 2
    k = findfirst(>=(half), P)
    (k === nothing || k == 1) && throw(ArgumentError("the pulse has no rise to its maximum"))
    th = t[k-1] + (half - P[k-1]) / (P[k] - P[k-1]) * (t[k] - t[k-1])
    slope = (_interp(t, P, th + delta) - _interp(t, P, th - delta)) / 2delta
    return th - (half - _interp(t, P, th - lookback)) / slope
end

"""
    cbet_clamp_schedule(pulse; foot = 0.002, peak = 0.0075, width = 0.2) -> (times, values)

CBET saturation clamp δn/n stepping from `foot` to `peak` over `width` (ns) centered on
the start of the rise of `pulse` to peak power ([`pulse_rise`](@ref)), as a
two-knot `(times, values)` table for `CBET`'s `clamp` (constant beyond the knots, so
fitting `:clamp` fits the foot and peak values). The defaults are PRE 109's HYDRA setting
for N221204 (0.002 until the rise, 0.0075 after; PoP 31, 070502 quotes 0.008), which
on PRE 109 Fig. 9's input powers puts the switch at 3.9–4.1 ns as in the deck (4.0–4.2 ns
on the delivered pulse). The schedule is a HYDRA-equivalent setting; it is not derived
from physics. With `saturation = :min` the values mean what they mean in HYDRA.
"""
function cbet_clamp_schedule(pulse; foot = 0.002, peak = 0.0075, width = 0.2)
    tr = pulse_rise(pulse)
    return ([tr - width / 2, tr + width / 2], [foot, peak])
end

"""
    cbet_null(model, beams, t; receivers, lo = 0.0, hi = 1.5, tol = 1e-4) -> dlambda

The detuning (Å at the beam wavelength; × 3 for NIF's 1ω convention) of the `receivers`
groups, all other beams at zero, for which `model` leaves the total power of the receivers
unchanged at time `t`. This Δλ cancels flow-driven transfer ([`TwoZoneCBET`](@ref)).
NC24's I-Raum needed ~0.5 Å at 1ω "mostly to negate" it. Their 1–1.55 Å for HYBRID-E is
the Δλ of round hot spots, which also compensates bubble absorption, so it lies above the
null. The null is found by bisection on [`receiver_ratio`](@ref) over [`lo`, `hi`] and is
`NaN` when the ratio does not cross 1 on that interval.
"""
function cbet_null(m::LaserPlasmaModel, beams::AbstractVector{<:Beam}, t; receivers,
                   lo = 0.0, hi = 1.5, tol = 1e-4)
    f(x) = receiver_ratio(m, beams, x; receivers, time = t) - 1
    a, b = float(lo), float(hi)
    fa, fb = f(a), f(b)
    sign(fa) == sign(fb) && return NaN
    while b - a > tol
        c = (a + b) / 2
        fc = f(c)
        sign(fc) == sign(fa) ? ((a, fa) = (c, fc)) : ((b, fb) = (c, fc))
    end
    return a - fa * (b - a) / (fb - fa)
end

"""
    receiver_ratio(model, beams, dlambda; receivers, time = 0.0)

Ratio of the `receivers` groups' total power after/before `model` when those groups are
detuned by `dlambda` (Å, beam wavelength) and all other beams by zero.
"""
function receiver_ratio(m::LaserPlasmaModel, beams::AbstractVector{<:Beam}, dλ; receivers,
                        time = 0.0)
    rs = Set(Symbol[_sym(receivers)...])
    bs = [remake(b; dlambda = (b.group in rs ? one(dλ) : zero(dλ)) * dλ) for b in beams]
    eff = apply_lpi(m, bs, time)
    return sum(b.power for b in eff if b.group in rs) / sum(b.power for b in bs if b.group in rs)
end

"""
    calibrate_cbet(model, beams, data; receivers, fit = (:multiplier,), time = 0.0,
                   bounds = Dict(:multiplier => (1e-3, 10.0), :mach => (0.0, 3.0),
                                 :clamp => (1e-4, 0.05))) -> (model, result)

Fit CBET calibration parameters to measured or reference transfer data. `data` is a list
of `(dlambda, ratio)` pairs: with the `receivers` groups (e.g. the inner cones) detuned by
`dlambda` (Å, beam wavelength — 1ω-quoted NIF values ÷ 3), their total power should be
multiplied by `ratio` (e.g. 1.6 for "inner +60%"). The constant-valued fields in `fit`
(any of `:multiplier`, `:mach`, `:clamp`) are fitted by bounded L-BFGS-B on squared
log-ratio residuals with automatic-differentiation gradients. Returns the calibrated model
and the Optim result.
"""
function calibrate_cbet(m::Union{CBET,TwoZoneCBET}, beams::AbstractVector{<:Beam}, data;
                        receivers, fit = (:multiplier,), time = 0.0,
                        bounds = _CBET_BOUNDS, iterations = 200)
    loss(mm) = sum((log(receiver_ratio(mm, beams, dλ; receivers, time)) - log(r))^2
                   for (dλ, r) in data)
    return _calibrate(loss, m, fit, bounds, iterations)
end

"""
    calibrate_cbet(model, beams_at, data; receivers, fit = (:multiplier,), bounds,
                   iterations = 200) -> (model, result)

Multi-epoch calibration, which fits `model` (a [`CBET`](@ref) or [`TwoZoneCBET`](@ref))
to a time series of post-transfer power fractions. `beams_at(t)` gives the setup beams at
time `t` (ns); `data` lists `(t, fraction)` or `(t, fraction, weight)` rows, `fraction`
being the `receivers` groups' share of the total power after `model` (e.g. the inner
cone fraction of PRE 109 Fig. 9b). The fit minimizes the weighted sum of squared
fraction residuals.

`fit` names the parameters: fields of a `CBET` (`:multiplier`, `:mach`, `:flow`,
`:clamp`, `:Te`, `:Ti`, `:ne_nc`), or for a `TwoZoneCBET` `(zone, field)` pairs with
zone `:outside`, `:inside` or `:both` (one value shared by the two zones; a bare
field name means `:both`). A field holding a number is one parameter; a field holding
a `(times, values)` table fits every value at its fixed time, so plasma-state
histories are calibration inputs. `bounds` maps fields to `(lo, hi)`; parameters
with `lo > 0` are fitted in log space. The optimizer is bounded L-BFGS-B with
forward-mode gradients.
"""
function calibrate_cbet(m::Union{CBET,TwoZoneCBET}, beams_at::Function, data; receivers,
                        fit = (:multiplier,), bounds = _CBET_BOUNDS, iterations = 200)
    rs = Set(Symbol[_sym(receivers)...])
    rows = [(Float64(r[1]), Float64(r[2]), length(r) > 2 ? Float64(r[3]) : 1.0) for r in data]
    beams = [beams_at(t) for (t, _, _) in rows]
    function loss(mm)
        acc = 0.0
        for ((t, f, w), bs) in zip(rows, beams)
            eff = apply_lpi(mm, bs, t)
            acc += w * (sum(b.power for b in eff if b.group in rs) / sum(b.power for b in eff) - f)^2
        end
        return acc
    end
    return _calibrate(loss, m, fit, bounds, iterations)
end

"""
    calibrate_cbet(model, shots::AbstractVector; receivers, fit = (:multiplier,), bounds,
                   penalty = nothing, iterations = 200) -> (model, result)

Joint multi-shot calibration, in which one `model` (shared plasma physics) is fitted to
the post-transfer power fractions of several shots simultaneously. Each entry of `shots`
is a NamedTuple `(; beams_at, data, delay = 0.0)`: `beams_at(t)` gives the setup beams of
that shot (its powers and detuning) and `data` its `(t, fraction[, weight])` rows, as
in the multi-epoch method. `delay` (ns) shifts the shot against the time tables of the
model: the model is evaluated at `t - delay`, so a shot whose rise to peak comes 0.2 ns
earlier than that of the reference pulse has `delay = -0.2` and is evaluated with the
plasma history (and clamp schedule) of the reference 0.2 ns early. `penalty(model)`
(optional) is added to the loss, e.g. a constraint on the Δλ null; it must be generic in
the number type. `fit` and `bounds` are as in the multi-epoch method.
"""
function calibrate_cbet(m::Union{CBET,TwoZoneCBET}, shots::AbstractVector; receivers,
                        fit = (:multiplier,), bounds = _CBET_BOUNDS, penalty = nothing,
                        iterations = 200)
    loss = _joint_loss(shots, receivers, penalty)
    return _calibrate(loss, m, fit, bounds, iterations)
end

# Loss of the joint calibration, the weighted squared fraction residuals over all shots
# plus the penalty. Beams are built once.
function _joint_loss(shots, receivers, penalty)
    rs = Set(Symbol[_sym(receivers)...])
    sets = map(shots) do s
        rows = [(Float64(r[1]), Float64(r[2]), length(r) > 2 ? Float64(r[3]) : 1.0) for r in s.data]
        (rows, [s.beams_at(t) for (t, _, _) in rows], Float64(get(s, :delay, 0.0)))
    end
    function loss(mm)
        acc = penalty === nothing ? 0.0 : penalty(mm)
        for (rows, beams, delay) in sets, ((t, f, w), bs) in zip(rows, beams)
            eff = apply_lpi(mm, bs, t - delay)
            acc += w * (sum(b.power for b in eff if b.group in rs) / sum(b.power for b in eff) - f)^2
        end
        return acc
    end
    return loss
end

const _CBET_BOUNDS = Dict(:multiplier => (1e-3, 10.0), :mach => (0.0, 3.0),
                          :flow => (-1000.0, 1000.0), :clamp => (1e-4, 0.05),
                          :Te => (300.0, 2e4), :Ti => (100.0, 1e4), :ne_nc => (1e-3, 0.25))
const _CBET_FITTABLE = (:multiplier, :mach, :flow, :clamp, :Te, :Ti, :ne_nc)

# normalized (zone, field) specs of a fit
_fit_specs(::CBET, fit) = [(:self, f isa _Name ? _sym(f) : Symbol(last(f))) for f in fit]
_fit_specs(::TwoZoneCBET, fit) =
    [f isa _Name ? (:both, _sym(f)) : (Symbol(first(f)), Symbol(last(f))) for f in fit]
_zone(m::CBET, ::Symbol) = m
function _zone(m::TwoZoneCBET, z::Symbol)
    z === :inside && return m.inside
    z in (:outside, :both) && return m.outside
    throw(ArgumentError("zone must be :outside, :inside or :both (got $z)"))
end

# Parameter values of a field, which are a number or the values of a (times, values) table.
function _field_values(v, f)
    v isa Real && return [Float64(v)]
    v isa Tuple{<:AbstractVector,<:AbstractVector} && return Float64.(collect(v[2]))
    throw(ArgumentError("$f must be a number or a (times, values) table to be fitted (got $(typeof(v)))"))
end

function _calibrate(loss, m, fit, bounds, iterations)
    u0, ulo, uhi, with = _calibration_space(m, fit, bounds)
    f(u) = loss(with(u))
    g!(G, u) = ForwardDiff.gradient!(G, f, u)
    res = Optim.optimize(f, g!, ulo, uhi, u0, Optim.LBFGSB(), Optim.Options(; iterations))
    return with(Optim.minimizer(res)), res
end

# Parameter space of the fit, with the start, the bounds (log space where lo > 0) and the
# map from u to the model. It is also used for Laplace (curvature) uncertainties of a fit.
function _calibration_space(m, fit, bounds)
    specs = _fit_specs(m, fit)
    for (_, f) in specs
        f in _CBET_FITTABLE || throw(ArgumentError("cannot fit $f"))
    end
    x0, lo, hi, sizes = Float64[], Float64[], Float64[], Int[]
    for (z, f) in specs
        v = _field_values(getfield(_zone(m, z), f), f)
        append!(x0, v)
        append!(lo, fill(bounds[f][1], length(v)))
        append!(hi, fill(bounds[f][2], length(v)))
        push!(sizes, length(v))
    end
    logs = lo .> 0
    to_u(x) = [l ? log(xi) : xi for (xi, l) in zip(x, logs)]
    from_u(u) = [l ? exp(ui) : ui for (ui, l) in zip(u, logs)]
    with(u) = _cbet_set(m, specs, sizes, from_u(u))
    return to_u(clamp.(x0, lo, hi)), to_u(lo), to_u(hi), with
end

# the model with the fitted fields set from x (numbers, or the values of tables)
function _cbet_set(m, specs, sizes, x)
    vals = Dict(z => Dict{Symbol,Any}() for z in (:self, :outside, :inside))
    k = 0
    for ((z, f), n) in zip(specs, sizes)
        old = getfield(_zone(m, z), f)
        v = old isa Real ? x[k+1] : (old[1], x[k+1:k+n])
        k += n
        for zz in (z === :both ? (:outside, :inside) : (z,))
            vals[zz][f] = v
        end
    end
    m isa CBET && return _cbet_with(m, vals[:self])
    return TwoZoneCBET(_cbet_with(m.outside, vals[:outside]), _cbet_with(m.inside, vals[:inside]))
end

function _cbet_with(m::CBET, vals::AbstractDict)
    kw = Dict{Symbol,Any}(f => getfield(m, f) for f in fieldnames(CBET))
    merge!(kw, vals)
    return CBET(; kw...)
end
