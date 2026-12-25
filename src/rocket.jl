# Blowoff-inertia rocket model for indirect-drive capsule implosions (C. R. Weber et al.,
# arXiv:2612.00400 (2026), Appendix A, Eqs. A1-A8).
#
# Integrates the four-ODE inertial rocket system with subsonic blowoff mass M_b in
# physical time (ns), radius (mm), mass (mg), velocity (km/s), and radiation temperature
# (eV). The result `RocketRadius` subtypes `RadiusSchedule`, so it reports implosion
# observables and plugs directly into `CapsuleAlbedo` and `moving_hohlraum`.

const _ROCKET_N240210_SOURCE =
    "Weber et al., arXiv:2612.00400 (2026), Appendix A: N240210 HDC 1D HYDRA fit with subsonic blowoff inertia"
const _ROCKET_N240210_NO_BLOWOFF_SOURCE =
    "Weber et al., arXiv:2612.00400 (2026), Appendix A: N240210 HDC 1D HYDRA fit without subsonic blowoff inertia (eta = 0)"

"""
    RocketModel(; Cj = 3.657e-7, Cu = 12.25, eta = 0.0771, gamma = 5/3,
                  drive_exponent = 63/17, scale_exponent = -6/17, source = ...)
    RocketModel(preset; kwargs...)

Calibrated ablation and subsonic-blowoff parameters for [`rocket_implosion`](@ref),
following C. R. Weber et al., arXiv:2612.00400 (2026), Appendix A (Eqs. A6–A8).

In this model, newly ablated mass enters a subsonic layer of mass ``M_b`` between the
ablation front and the sonic surface before exhausting with transit time
``t_b = \\eta r_a / c_s``. Both the remaining shell ``M_r`` and ``M_b`` share the rocket
thrust ``-\\dot{M}_r u_{s,\\mathrm{mom}}``. Omitting ``M_b`` overpredicts the shell
velocity gain by 27–33% on NIF-to-NGHED hydrodynamic scalings; including it reproduces 1D
HYDRA velocity gains within 4.4%.

Fields and units:

- `Cj`: ablation mass-flux coefficient in ``\\mathrm{g\\,cm^{-2}\\,\\mu s^{-1}\\,eV^{-3}}``
  (internally converted by ``10^{-2}`` to ``\\mathrm{mg\\,mm^{-2}\\,ns^{-1}\\,eV^{-3}}``);
- `Cu`: sonic exhaust momentum coefficient in ``\\mathrm{km\\,s^{-1}\\,eV^{-1/2}}``, with
  ``u_{s,\\mathrm{mom}} = C_u \\sqrt{T_{r,\\mathrm{src}}}``;
- `eta`: dimensionless subsonic transit-time coefficient ``\\eta``; set `eta = 0` to omit
  subsonic blowoff inertia (``M_b \\equiv 0``);
- `gamma`: polytropic index ``\\gamma`` relating sound speed to exhaust momentum velocity,
  ``c_s = u_{s,\\mathrm{mom}} / (1 + 1/\\gamma)``;
- `drive_exponent`: exponent on ``T_{r,\\mathrm{src}} / T_{r,\\mathrm{ref}}`` in the
  ablation mass flux (``63/17`` in Eq. A6);
- `scale_exponent`: exponent on the hydrodynamic scale factor ``S`` in the ablation mass
  flux (``-6/17`` in Eq. A6);
- `source`: calibration source string naming the simulation or experimental fit.

Named presets select published N240210 HDC calibrations from Weber et al. (2026),
Appendix A, and accept keyword overrides:

- `:n240210` (default): `Cj = 3.657e-7`, `Cu = 12.25`, `eta = 0.0771`, fitted to N240210
  (``S = 1``) peak shell velocity (377.4 km/s), mass logarithm (2.329), and subsonic
  blowoff history over ``0.55 \\le t/S \\le 9`` ns;
- `:n240210_no_blowoff`: `Cj = 3.336e-7`, `Cu = 9.596`, `eta = 0.0`, fitted to the same
  N240210 peak shell velocity and mass logarithm with ``M_b = 0``.

`Cj`, `Cu`, and `eta` are generic in the number type and support ForwardDiff duals via
[`remake`](@ref).
"""
struct RocketModel{T<:Real}
    Cj::T
    Cu::T
    eta::T
    gamma::Float64
    drive_exponent::Float64
    scale_exponent::Float64
    source::String
    function RocketModel(Cj::Real, Cu::Real, eta::Real, gamma::Real, drive_exponent::Real,
                         scale_exponent::Real, source::AbstractString)
        ForwardDiff.value(Cj) > 0 || throw(ArgumentError("Cj must be positive"))
        ForwardDiff.value(Cu) > 0 || throw(ArgumentError("Cu must be positive"))
        ForwardDiff.value(eta) >= 0 || throw(ArgumentError("eta must not be negative"))
        gamma > 0 || throw(ArgumentError("gamma must be positive"))
        isfinite(drive_exponent) && isfinite(scale_exponent) ||
            throw(ArgumentError("exponents must be finite"))
        T = promote_type(Float64, typeof(Cj), typeof(Cu), typeof(eta))
        return new{T}(T(Cj), T(Cu), T(eta), Float64(gamma), Float64(drive_exponent),
                      Float64(scale_exponent), String(source))
    end
end

function RocketModel(; Cj::Real = 3.657e-7, Cu::Real = 12.25, eta::Real = 0.0771,
                     gamma::Real = 5 / 3, drive_exponent::Real = 63 / 17,
                     scale_exponent::Real = -6 / 17,
                     source::AbstractString = _ROCKET_N240210_SOURCE)
    return RocketModel(Cj, Cu, eta, gamma, drive_exponent, scale_exponent, source)
end

function RocketModel(preset::Symbol; kwargs...)
    if preset === :n240210
        return RocketModel(; Cj = 3.657e-7, Cu = 12.25, eta = 0.0771, gamma = 5 / 3,
                           drive_exponent = 63 / 17, scale_exponent = -6 / 17,
                           source = _ROCKET_N240210_SOURCE, kwargs...)
    elseif preset === :n240210_no_blowoff
        return RocketModel(; Cj = 3.336e-7, Cu = 9.596, eta = 0.0, gamma = 5 / 3,
                           drive_exponent = 63 / 17, scale_exponent = -6 / 17,
                           source = _ROCKET_N240210_NO_BLOWOFF_SOURCE, kwargs...)
    end
    throw(ArgumentError("unknown RocketModel preset $(repr(preset)); expected :n240210 or :n240210_no_blowoff"))
end
RocketModel(preset::AbstractString; kwargs...) = RocketModel(Symbol(preset); kwargs...)

function Base.show(io::IO, m::RocketModel)
    @printf(io, "RocketModel(Cj = %.4g, Cu = %.4g, eta = %.4g, gamma = %.4g)",
            ForwardDiff.value(m.Cj), ForwardDiff.value(m.Cu), ForwardDiff.value(m.eta), m.gamma)
end

"""
    remake(m::RocketModel; Cj = m.Cj, Cu = m.Cu, eta = m.eta, gamma = m.gamma,
           drive_exponent = m.drive_exponent, scale_exponent = m.scale_exponent,
           source = m.source) -> RocketModel

Build a [`RocketModel`](@ref) from `m` with updated calibration parameters. `Cj`, `Cu`,
and `eta` may be ForwardDiff duals for sensitivity analysis or fitting.
"""
function remake(m::RocketModel; Cj::Real = m.Cj, Cu::Real = m.Cu, eta::Real = m.eta,
                gamma::Real = m.gamma, drive_exponent::Real = m.drive_exponent,
                scale_exponent::Real = m.scale_exponent,
                source::AbstractString = m.source)
    return RocketModel(Cj, Cu, eta, gamma, drive_exponent, scale_exponent, source)
end

"""
    RocketRadius{T,M} <: RadiusSchedule

Integrated capsule implosion trajectory returned by [`rocket_implosion`](@ref). It
subtypes [`RadiusSchedule`](@ref) and implements [`radius_fraction`](@ref), so a
trajectory plugs directly into [`CapsuleAlbedo`](@ref)`(; radius = ...)` and
[`moving_hohlraum`](@ref)`(...; capsule_shrink = ...)`.

Fields:

- `time`: physical time grid (ns);
- `radius`: ablation-front radius ``r_a(t)`` (mm);
- `r_fraction`: normalized radius ``r_a(t) / r_0``;
- `velocity`: inward shell velocity ``V_{\\mathrm{sh}}(t)`` (km/s);
- `Mr`: remaining shell mass ``M_r(t)`` (mg), including `fuel_mass`;
- `Mb`: subsonic blowoff mass ``M_b(t)`` (mg);
- `ablated`: cumulative ablated mass ``M_0 - M_r(t)`` (mg);
- `exhaust_velocity`: sonic exhaust momentum velocity ``u_{s,\\mathrm{mom}}(t)`` (km/s);
- `mass_logarithm`: ``\\ln(M_0 / M_r)`` at `peak_time`;
- `remaining_ablator`: remaining ablator fraction ``(M_r - M_{\\mathrm{fuel}}) / (M_0 - M_{\\mathrm{fuel}})``
  at `peak_time`;
- `peak_velocity`: peak inward shell velocity (km/s);
- `peak_time`: earliest time at which `velocity` attains `peak_velocity` (ns);
- `r0`: initial outer ablator radius (mm);
- `mass`: initial total shell mass ``M_0`` (mg);
- `fuel_mass`: DT fuel mass ``M_{\\mathrm{fuel}}`` (mg);
- `model`: [`RocketModel`](@ref) calibration used for the trajectory;
- `source`: calibration source string.

Calling `RocketRadius(args...; kwargs...)` forwards to [`rocket_implosion`](@ref).
"""
struct RocketRadius{T<:Real,M<:RocketModel} <: RadiusSchedule
    time::Vector{Float64}
    radius::Vector{T}
    r_fraction::Vector{T}
    velocity::Vector{T}
    Mr::Vector{T}
    Mb::Vector{T}
    ablated::Vector{T}
    exhaust_velocity::Vector{T}
    mass_logarithm::T
    remaining_ablator::T
    peak_velocity::T
    peak_time::Float64
    r0::T
    mass::T
    fuel_mass::T
    model::M
    source::String
end

radius_fraction(s::RocketRadius, t) = _interp(s.time, s.r_fraction, t)

function Base.show(io::IO, s::RocketRadius)
    @printf(io, "RocketRadius(peak %.1f km/s at %.2f ns, %.1f%% ablator left, ln(M0/Mr) = %.3f, R0 = %.3g mm)",
            ForwardDiff.value(s.peak_velocity), s.peak_time,
            100 * ForwardDiff.value(s.remaining_ablator),
            ForwardDiff.value(s.mass_logarithm), ForwardDiff.value(s.r0))
end

# Concrete reference-temperature adapters so the RK4 inner loop stays type-stable.
struct _RocketNoRef end
struct _RocketVecRef{V<:AbstractVector}
    t::Vector{Float64}
    Tr::V
end
struct _RocketTableRef{V<:AbstractVector}
    t::Vector{Float64}
    Tr::V
    inv_scale::Float64
end

_rocket_ref(::Nothing, ts, scale) = _RocketNoRef()
function _rocket_ref(ref::AbstractVector, ts, scale)
    length(ref) == length(ts) ||
        throw(ArgumentError("reference_Tr vector must have the same length as times"))
    return _RocketVecRef(ts, ref)
end
function _rocket_ref(ref::Tuple{AbstractVector,AbstractVector}, ts, scale)
    rt, rT = ref
    length(rt) == length(rT) >= 2 ||
        throw(ArgumentError("reference_Tr table needs at least two times and matching temperatures"))
    all(>(0), diff(rt)) || throw(ArgumentError("reference_Tr times must increase strictly"))
    return _RocketTableRef(collect(Float64, rt), rT, 1.0 / Float64(scale))
end
_rocket_ref(ref::CapsuleDrive, ts, scale) = _rocket_ref((ref.time, ref.Tr), ts, scale)
function _rocket_ref(ref::NamedTuple, ts, scale)
    haskey(ref, :time) && haskey(ref, :Tr) ||
        throw(ArgumentError("reference_Tr NamedTuple must contain :time and :Tr fields"))
    return _rocket_ref((ref.time, ref.Tr), ts, scale)
end

_ref_eltype(::_RocketNoRef) = Float64
_ref_eltype(r::_RocketVecRef) = eltype(r.Tr)
_ref_eltype(r::_RocketTableRef) = eltype(r.Tr)

# Evaluate ablation rate (mg/mm²/ns) and sonic exhaust momentum velocity (km/s) at time t.
@inline function _rocket_flux_and_exhaust(t::Float64, ts::Vector{Float64},
                                          Tr::AbstractVector, ref::_RocketNoRef,
                                          flux_scale, flux_factor, scale_factor::Float64,
                                          m::RocketModel, ::Type{T}) where {T}
    Tbase = _interp(ts, Tr, t)
    ForwardDiff.value(Tbase) <= 0 && return zero(T), zero(T)
    Tsrc = flux_scale * Tbase
    j = (1e-2 * scale_factor) * m.Cj * Tbase^3 * flux_factor
    us = m.Cu * sqrt(Tsrc)
    return T(j), T(us)
end

@inline function _rocket_flux_and_exhaust(t::Float64, ts::Vector{Float64},
                                          Tr::AbstractVector, ref::_RocketVecRef,
                                          flux_scale, flux_factor, scale_factor::Float64,
                                          m::RocketModel, ::Type{T}) where {T}
    Tbase = _interp(ts, Tr, t)
    ForwardDiff.value(Tbase) <= 0 && return zero(T), zero(T)
    Tsrc = flux_scale * Tbase
    Tref = _interp(ref.t, ref.Tr, t)
    j_cgs = if ForwardDiff.value(Tref) > 0
        m.Cj * Tref^3 * (Tsrc / Tref)^m.drive_exponent
    else
        m.Cj * Tsrc^3
    end
    j = (1e-2 * scale_factor) * j_cgs
    us = m.Cu * sqrt(Tsrc)
    return T(j), T(us)
end

@inline function _rocket_flux_and_exhaust(t::Float64, ts::Vector{Float64},
                                          Tr::AbstractVector, ref::_RocketTableRef,
                                          flux_scale, flux_factor, scale_factor::Float64,
                                          m::RocketModel, ::Type{T}) where {T}
    Tbase = _interp(ts, Tr, t)
    ForwardDiff.value(Tbase) <= 0 && return zero(T), zero(T)
    Tsrc = flux_scale * Tbase
    Tref = _interp(ref.t, ref.Tr, t * ref.inv_scale)
    j_cgs = if ForwardDiff.value(Tref) > 0
        m.Cj * Tref^3 * (Tsrc / Tref)^m.drive_exponent
    else
        m.Cj * Tsrc^3
    end
    j = (1e-2 * scale_factor) * j_cgs
    us = m.Cu * sqrt(Tsrc)
    return T(j), T(us)
end

# Right-hand side of Eqs. A7-A8 for the state y = (Mr, Mb, Vsh, ra).
#
# A state with six components also has the lateral motion of a perturbation with the mode l
# (`mode`), whose radial displacement ξ is the partial part of ra. The tangential displacement
# of an element is ra φ ∂Yₗ/∂θ, and the last component is ω = ra² dφ/dt. The two additions to
# the equations are:
# - The mass and thrust are proportional to the area ra² (1 - l(l+1) φ).
# - The ablation pressure is normal to the tilted surface, so its tangential component results
#   in dω/dt = (dVsh/dt) ξ.
# A rigid displacement of the shell (l = 1, φ = ξ/ra, ω = 1e-3 Vsh ξ) is an exact solution. The
# transit length of the blowoff is a property of the whole shell and is not perturbed.
@inline function _rocket_rhs(t::Float64, y::SVector{N,T}, mode::Int,
                             ts::Vector{Float64}, Tr::AbstractVector, ref,
                             flux_T_scale, flux_j_factor, scale_factor::Float64,
                             inv_sound_ratio::Float64, fuel_mass::T, r_min::Float64,
                             m::RocketModel) where {N,T}
    Mr, Mb, Vsh, ra = y[1], y[2], y[3], y[4]
    j, us = _rocket_flux_and_exhaust(t, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                     scale_factor, m, T)
    active = ForwardDiff.value(Mr) > ForwardDiff.value(fuel_mass) &&
             ForwardDiff.value(ra) > r_min && ForwardDiff.value(j) > 0
    dMr = active ? -T(4π) * ra^2 * j : zero(T)
    N == 6 && (dMr *= 1 - mode * (mode + 1) * y[5])
    transit = N == 6 ? T(ForwardDiff.value(ra)) : ra
    eta_pos = ForwardDiff.value(m.eta) > 0
    dMb = if !eta_pos
        zero(T)
    else
        cs = us * inv_sound_ratio
        outflow = (ForwardDiff.value(cs) > 0 && ForwardDiff.value(ra) > 0) ?
                  Mb * (T(1e-3) * cs) / (m.eta * transit) : zero(T)
        -dMr - outflow
    end
    denom = Mr + Mb
    dVsh = (active && ForwardDiff.value(denom) > 0) ? (-dMr * us) / denom : zero(T)
    dra = -T(1e-3) * Vsh
    if N == 6
        r = ForwardDiff.value(ra)
        dω = T(1e-3) * ForwardDiff.value(dVsh) * (ra - r)
        return SVector{N,T}(dMr, dMb, dVsh, dra, r > 0 ? y[6] / r^2 : zero(T), dω)
    else
        return SVector{N,T}(dMr, dMb, dVsh, dra)
    end
end

# Single classical RK4 step of size h
@inline function _rocket_rk4_step(t::Float64, h::Float64, y::SVector, args...)
    half = 0.5 * h
    k1 = _rocket_rhs(t, y, args...)
    k2 = _rocket_rhs(t + half, y + half * k1, args...)
    k3 = _rocket_rhs(t + half, y + half * k2, args...)
    k4 = _rocket_rhs(t + h, y + h * k3, args...)
    return y + (h / 6) * (k1 + 2k2 + 2k3 + k4)
end

# Type-stable RK4 integration barrier. The initial state `y` has four components, or six for the
# lateral motion of a mode.
function _integrate_rocket(y::SVector{N,T}, mode::Int, ts::Vector{Float64}, Tr::AbstractVector,
                           ref, fuel_mass::T, scale::Float64,
                           flux_scale, m::RocketModel, dt::Float64, t1::Float64,
                           r_min::Float64) where {N,T<:Real}
    mass, r0 = y[1], y[4]
    t0 = ts[1]
    nsteps = max(ceil(Int, (t1 - t0) / dt - 1e-9), 1)
    h = (t1 - t0) / nsteps
    flux_T_scale = flux_scale^(1 / 4)
    flux_j_factor = flux_scale^(m.drive_exponent / 4)
    scale_factor = scale^m.scale_exponent
    inv_sound_ratio = 1.0 / (1.0 + 1.0 / m.gamma)
    eta_val = Float64(ForwardDiff.value(m.eta))
    fuel_val = Float64(ForwardDiff.value(fuel_mass))

    time = Vector{Float64}(undef, nsteps + 1)
    radius = Vector{T}(undef, nsteps + 1)
    velocity = Vector{T}(undef, nsteps + 1)
    Mr_v = Vector{T}(undef, nsteps + 1)
    Mb_v = Vector{T}(undef, nsteps + 1)
    us_v = Vector{T}(undef, nsteps + 1)

    _, us0 = _rocket_flux_and_exhaust(t0, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                      scale_factor, m, T)
    time[1] = t0
    Mr_v[1], Mb_v[1], velocity[1], radius[1] = y[1], y[2], y[3], y[4]
    us_v[1] = us0

    nrec = 1
    for k in 1:nsteps
        tk = t0 + (k - 1) * h
        # Subdivide the step if the subsonic relaxation time tb is shorter than 2h,
        # preserving explicit RK4 stability on primal values without altering normal steps.
        nsub = 1
        if eta_val > 0
            _, us_est = _rocket_flux_and_exhaust(tk + 0.5 * h, ts, Tr, ref, flux_T_scale,
                                                 flux_j_factor, scale_factor, m, T)
            cs_val = Float64(ForwardDiff.value(us_est)) * inv_sound_ratio
            ra_val = Float64(ForwardDiff.value(y[4]))
            if cs_val > 0 && ra_val > 0
                tb_val = eta_val * ra_val / (1e-3 * cs_val)
                if h > 0.5 * tb_val
                    nsub = min(ceil(Int, h / (0.5 * tb_val)), 1000)
                end
            end
        end

        y_n = y
        hs = h / nsub
        for j in 0:(nsub - 1)
            y_n = _rocket_rk4_step(tk + j * hs, hs, y_n, mode, ts, Tr, ref, flux_T_scale,
                                   flux_j_factor, scale_factor, inv_sound_ratio, fuel_mass,
                                   r_min, m)
        end

        # Stop cleanly at ablator burnthrough (Mr == fuel_mass) or minimum radius (ra == r_min).
        Mr_val = Float64(ForwardDiff.value(y_n[1]))
        ra_val = Float64(ForwardDiff.value(y_n[4]))
        hit_mass = Mr_val <= fuel_val
        hit_rad = ra_val <= r_min
        if hit_mass || hit_rad
            Mr_p = Float64(ForwardDiff.value(y[1]))
            ra_p = Float64(ForwardDiff.value(y[4]))
            α_m = hit_mass && Mr_p > Mr_val ? clamp((Mr_p - fuel_val) / (Mr_p - Mr_val), 0.0, 1.0) : 1.0
            α_r = hit_rad && ra_p > ra_val ? clamp((ra_p - r_min) / (ra_p - ra_val), 0.0, 1.0) : 1.0
            α = min(α_m, α_r)
            t_stop = tk + α * h
            y_s = y + α * (y_n - y)
            if t_stop > time[nrec]
                nrec += 1
                _, us_s = _rocket_flux_and_exhaust(t_stop, ts, Tr, ref, flux_T_scale,
                                                   flux_j_factor, scale_factor, m, T)
                time[nrec] = t_stop
                radius[nrec] = y_s[4]
                velocity[nrec] = y_s[3]
                Mr_v[nrec] = y_s[1]
                Mb_v[nrec] = max(y_s[2], zero(T))
                us_v[nrec] = us_s
            end
            break
        end

        y = Base.setindex(y_n, max(y_n[2], zero(T)), 2)
        tn = k == nsteps ? t1 : t0 + k * h
        _, us_n = _rocket_flux_and_exhaust(tn, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                           scale_factor, m, T)
        nrec += 1
        time[nrec] = tn
        Mr_v[nrec], Mb_v[nrec], velocity[nrec], radius[nrec] = y[1], y[2], y[3], y[4]
        us_v[nrec] = us_n
    end

    if nrec < nsteps + 1
        resize!(time, nrec)
        resize!(radius, nrec)
        resize!(velocity, nrec)
        resize!(Mr_v, nrec)
        resize!(Mb_v, nrec)
        resize!(us_v, nrec)
    end

    r_fraction = radius ./ r0
    ablated = mass .- Mr_v
    peak_idx = 1
    peak_val = Float64(ForwardDiff.value(velocity[1]))
    for i in 2:nrec
        v = Float64(ForwardDiff.value(velocity[i]))
        if v > peak_val
            peak_val = v
            peak_idx = i
        end
    end
    peak_velocity = velocity[peak_idx]
    peak_time = time[peak_idx]
    Mr_peak = Mr_v[peak_idx]
    mass_logarithm = log(mass / Mr_peak)
    remaining_ablator = (Mr_peak - fuel_mass) / (mass - fuel_mass)
    return RocketRadius(time, radius, r_fraction, velocity, Mr_v, Mb_v, ablated, us_v,
                        mass_logarithm, remaining_ablator, peak_velocity, peak_time,
                        r0, mass, fuel_mass, m, m.source)
end

"""
    rocket_implosion(times, Tr; radius, mass, fuel_mass = 0.0, scale = 1.0,
                     reference_Tr = nothing, flux_scale = 1.0, model = RocketModel(),
                     dt = 0.01, t_end = nothing, r_min = 0.05 * radius) -> RocketRadius
    rocket_implosion(history::NamedTuple; radius, mass, kwargs...) -> RocketRadius
    rocket_implosion(drive::CapsuleDrive; radius = drive.radius, mass, kwargs...) -> RocketRadius

Integrate the spherical blowoff-inertia rocket model of C. R. Weber et al.,
arXiv:2612.00400 (2026), Appendix A (Eqs. A6–A8), driven by a capsule radiation
temperature history `Tr` (eV) on strictly increasing `times` (ns).

The model integrates four coupled ordinary differential equations in physical time using
fourth-order Runge–Kutta steps:

```math
\\dot{M}_r = -4\\pi r_a^2 j, \\qquad
\\dot{M}_b = -\\dot{M}_r - \\frac{M_b}{t_b}, \\qquad
\\dot{V}_{\\mathrm{sh}} = \\frac{-\\dot{M}_r u_{s,\\mathrm{mom}}}{M_r + M_b}, \\qquad
\\dot{r}_a = -V_{\\mathrm{sh}},
```

with ``t_b = \\eta r_a / c_s`` and ``c_s = u_{s,\\mathrm{mom}} / (1 + 1/\\gamma)``. The
ablation rate is

```math
j(S, \\tau) = C_j T_{r,\\mathrm{ref}}(\\tau)^3
  \\left[\\frac{T_{r,\\mathrm{src}}(S, \\tau)}{T_{r,\\mathrm{ref}}(\\tau)}\\right]^{63/17}
  S^{-6/17}, \\qquad
u_{s,\\mathrm{mom}}(S, \\tau) = C_u \\sqrt{T_{r,\\mathrm{src}}(S, \\tau)}.
```

Inputs and keywords:

- `radius`: initial outer ablator radius ``r_0`` (mm); defaults to `drive.radius` for a
  [`CapsuleDrive`](@ref);
- `mass`: initial total shell mass ``M_0`` (mg, ablator plus fuel);
- `fuel_mass`: DT fuel mass ``M_{\\mathrm{fuel}}`` (mg, default `0.0`);
- `scale`: hydrodynamic scale factor ``S > 0`` (default `1.0`);
- `reference_Tr`: optional ``S = 1`` reference temperature history
  ``T_{r,\\mathrm{ref}}(\\tau)`` (eV), given as a vector matching `times`, a
  `(ref_times, ref_Tr)` tuple evaluated at scaled time ``\\tau = t/S``, a `drive_history`
  result, or a `CapsuleDrive`. When omitted, ``T_{r,\\mathrm{ref}}`` equals the unscaled
  input `Tr`;
- `flux_scale`: positive scalar multiplier ``f`` on the input radiation flux
  (``T_{r,\\mathrm{src}} = f^{1/4} T_r``, default `1.0`);
- `model`: [`RocketModel`](@ref) calibration (default `RocketModel()`, Weber et al.'s
  N240210 HDC fit with subsonic blowoff inertia);
- `dt`: maximum Runge–Kutta step size (ns, default `0.01`); shorter internal substeps are
  taken automatically whenever ``t_b < 2\\,\\mathrm{dt}``;
- `t_end`: optional integration stop time (ns, defaults to `times[end]`), useful when a
  drive history continues past peak velocity because the rocket model includes no
  stagnation back-pressure;
- `r_min`: minimum ablation-front radius (mm, default `0.05 * radius`) at which
  integration terminates.

The returned [`RocketRadius`](@ref) subtypes [`RadiusSchedule`](@ref), so it plugs
directly into [`CapsuleAlbedo`](@ref) and [`moving_hohlraum`](@ref) without coupling
into [`drive_history`](@ref)'s inner loop. Generic in the number type of `Tr`, `mass`,
`fuel_mass`, `flux_scale`, and `model` (`Cj`, `Cu`, `eta`), supporting ForwardDiff
sensitivities.
"""
function rocket_implosion(times::AbstractVector{<:Real}, Tr::AbstractVector{<:Real};
                          radius::Real, mass::Real, fuel_mass::Real = 0.0,
                          scale::Real = 1.0, reference_Tr = nothing,
                          flux_scale::Real = 1.0, model::RocketModel = RocketModel(),
                          dt::Real = 0.01, t_end = nothing,
                          r_min::Real = 0.05 * Float64(ForwardDiff.value(radius)))
    length(times) == length(Tr) >= 2 ||
        throw(ArgumentError("times and Tr must have equal length of at least 2"))
    ts = collect(Float64, times)
    all(>(0), diff(ts)) || throw(ArgumentError("times must increase strictly"))
    all(x -> isfinite(ForwardDiff.value(x)) && ForwardDiff.value(x) >= 0, Tr) ||
        throw(ArgumentError("Tr must be finite and non-negative"))
    r0_val = Float64(ForwardDiff.value(radius))
    r0_val > 0 || throw(ArgumentError("radius must be positive"))
    ForwardDiff.value(mass) > 0 || throw(ArgumentError("mass must be positive"))
    0 <= ForwardDiff.value(fuel_mass) < ForwardDiff.value(mass) ||
        throw(ArgumentError("fuel_mass must satisfy 0 <= fuel_mass < mass"))
    scale > 0 || throw(ArgumentError("scale must be positive"))
    ForwardDiff.value(flux_scale) > 0 || throw(ArgumentError("flux_scale must be positive"))
    dt > 0 || throw(ArgumentError("dt must be positive"))
    rmin = Float64(ForwardDiff.value(r_min))
    0 < rmin < r0_val || throw(ArgumentError("r_min must satisfy 0 < r_min < radius"))
    t1 = t_end === nothing ? ts[end] : Float64(t_end)
    ts[1] < t1 <= ts[end] ||
        throw(ArgumentError("t_end ($t1) must lie in ($(ts[1]), $(ts[end])]"))

    ref = _rocket_ref(reference_Tr, ts, scale)
    T = promote_type(Float64, eltype(Tr), _ref_eltype(ref), typeof(radius), typeof(mass),
                     typeof(fuel_mass), typeof(flux_scale), typeof(model.Cj),
                     typeof(model.Cu), typeof(model.eta))
    return _integrate_rocket(SVector{4,T}(mass, 0, 0, radius), 0, ts, Tr, ref, T(fuel_mass),
                             Float64(scale), T(flux_scale), model, Float64(dt), t1, rmin)
end

function rocket_implosion(h::NamedTuple; kwargs...)
    haskey(h, :time) && haskey(h, :Tr) ||
        throw(ArgumentError("drive history NamedTuple must contain :time and :Tr fields"))
    return rocket_implosion(h.time, h.Tr; kwargs...)
end

function rocket_implosion(d::CapsuleDrive; radius::Real = d.radius, kwargs...)
    return rocket_implosion(d.time, d.Tr; radius, kwargs...)
end

"""
    displacement_kernel(times, Tr; radius, mass, l = 2, end_radius = 0.2 * radius, step = 0.1,
                        fuel_mass = 0.0, model = RocketModel(), dt = 0.01) -> ResponseKernel
    displacement_kernel(history::NamedTuple; radius, mass, kwargs...) -> ResponseKernel
    displacement_kernel(drive::CapsuleDrive; radius = drive.radius, mass, kwargs...) -> ResponseKernel

Response of the shell shape to a flux asymmetry, in µm per % per ns, from the rocket model of
[`rocket_implosion`](@ref). For a flux mode ``a_l(t)/a_0(t)`` in percent at the ablation
front, the same mode of the shell radius is

```math
\\Delta R_l = \\int K(t) \\, \\frac{a_l(t)}{a_0(t)} \\, dt .
```

The kernel is the derivative of the shell radius with respect to the relative flux at each
time. It is evaluated at the time when the unperturbed shell reaches `end_radius` (mm), which
is close to the bang time. The kernel is negative, because additional flux drives the shell
farther inward: a waist-hot flux (negative P2) produces a prolate shell (positive P2). An
increase of the flux multiplies the ablation rate and the exhaust velocity as in
`rocket_implosion` with `reference_Tr = Tr`. Early flux acts for a longer time, but on a
heavier shell. The largest magnitude therefore occurs in the first half of the peak drive.

The shell elements also move laterally, because the ablation pressure is normal to the perturbed
surface. For a displacement ``\\xi`` of the mode `l` and an inward acceleration ``a``, the lateral
displacement ``r \\varphi \\, \\partial P_l / \\partial \\theta`` and the element area ``A`` are

```math
\\frac{d}{dt} \\left( r^2 \\frac{d\\varphi}{dt} \\right) = a \\xi, \\qquad
A = r^2 \\left[ 1 - l(l + 1) \\varphi \\right] .
```

This motion increases the response to early flux, and a rigid displacement of the shell (`l = 1`)
remains constant during the implosion. With `l = 0`, the kernel is the response of a spherical
shell to a uniform change of the flux.

`times` (ns) must extend to the time at which the shell reaches `end_radius`, so a history
that ends with the laser pulse needs a low temperature for the coast. `step` (ns) is the
spacing of the kernel table, and the other keywords are those of `rocket_implosion`. Pass the
result to [`swing_metrics`](@ref) as an entry of `kernels`.

The kernel is *derived* and has no parameter fitted to an implosion shape. The two-dimensional
simulations of Pak et al. (OSTI 1378553) test its two phases for a plastic capsule with a
radius of 1.125 mm. A flux P2 of −8.5% during the first shock results in a shell P2 of 6.3 µm at
a radius of 200 µm, and the kernel computes 5 to 7 µm. At peak drive, their response is
−8.5 µm per %, and the kernel computes −8.1 to −8.6 µm per %. The simulations of Masse et al.
(Phys. Plasmas 26, 2019) do not agree with the kernel. The computed shell P2 of their two
implosions is 1.6 to 2.5 times the direct simulation, and the cause is unknown.

The result describes the shell in flight and not the hot spot. The hot-spot P2 changes sign for
flux early in the pulse (Masse et al.), because the stagnation reverses the phase of a
perturbation from the foot. In published HYDRA simulations of four NIF implosion designs (Haan
et al., LLNL-TR-741418, 2017), the hot-spot P2 is 5 to 27 µm more negative than the shell P2.

Do not interpret the result as an absolute shape. For the published flux histories of six HYDRA
simulations, the computed shell P2 exceeds the published shell P2 by 12 µm on average, with a
standard deviation of 9 µm. This difference corresponds to an error of 1% in the flux P2. A
constant error cancels in the change between similar implosions, but an error of the response
does not. The perturbation is linear, and the finite shell thickness and the ablative
stabilization of short wavelengths are not included, so use the kernel for low modes.

Evaluate the flux at the radius of the converging capsule, because the smoothing of a mode
increases as the capsule radius decreases.
"""
function displacement_kernel(times::AbstractVector{<:Real}, Tr::AbstractVector{<:Real};
                             radius::Real, mass::Real, l::Integer = 2,
                             end_radius::Real = 0.2 * radius,
                             step::Real = 0.1, fuel_mass::Real = 0.0,
                             model::RocketModel = RocketModel(), dt::Real = 0.01)
    l >= 0 || throw(ArgumentError("l must not be negative"))
    0 < end_radius < radius || throw(ArgumentError("end_radius must satisfy 0 < end_radius < radius"))
    step > 0 || throw(ArgumentError("step must be positive"))
    r_min = 0.5 * end_radius
    base = rocket_implosion(times, Tr; radius, mass, fuel_mass, model, dt, r_min)
    k = findfirst(<=(end_radius), base.radius)
    k === nothing &&
        throw(ArgumentError("the shell does not reach end_radius before the last time or before the ablator is consumed"))
    f = (base.radius[k-1] - end_radius) / (base.radius[k-1] - base.radius[k])
    t0, t1 = base.time[1], base.time[k-1] + f * (base.time[k] - base.time[k-1])
    n = max(ceil(Int, (t1 - t0) / step - 1e-9), 1) + 1
    knots = collect(range(t0, t1; length = n))
    ts = sort!(unique!(vcat(collect(Float64, times), knots)))
    T0 = [_interp(times, Tr, t) for t in ts]
    # The radius at `t1` for the relative amplitude `x` of the flux mode, linear between the knots
    function final_radius(x)
        T = [T0[i] * (1 + _interp(knots, x, ts[i]))^(1 / 4) for i in eachindex(ts)]
        S = eltype(T)
        y = l == 0 ? SVector{4,S}(mass, 0, 0, radius) : SVector{6,S}(mass, 0, 0, radius, 0, 0)
        return _integrate_rocket(y, Int(l), ts, T, _RocketVecRef(ts, T0), S(fuel_mass), 1.0, one(S),
                                 model, Float64(dt), t1, Float64(r_min)).radius[end]
    end
    g = ForwardDiff.gradient(final_radius, zeros(n))
    # The gradient is the integral of the kernel with the hat function of each knot. Divide it
    # by the integral of the hat function, and convert from mm per unit to µm per %.
    h = (t1 - t0) / (n - 1)
    return ResponseKernel(knots, [10 * g[i] / (i in (1, n) ? h / 2 : h) for i in 1:n])
end

function displacement_kernel(h::NamedTuple; kwargs...)
    haskey(h, :time) && haskey(h, :Tr) ||
        throw(ArgumentError("drive history NamedTuple must contain :time and :Tr fields"))
    return displacement_kernel(h.time, h.Tr; kwargs...)
end

displacement_kernel(d::CapsuleDrive; radius::Real = d.radius, kwargs...) =
    displacement_kernel(d.time, d.Tr; radius, kwargs...)

RocketRadius(times::AbstractVector{<:Real}, Tr::AbstractVector{<:Real}; kwargs...) =
    rocket_implosion(times, Tr; kwargs...)
RocketRadius(h::NamedTuple; kwargs...) = rocket_implosion(h; kwargs...)
RocketRadius(d::CapsuleDrive; kwargs...) = rocket_implosion(d; kwargs...)
