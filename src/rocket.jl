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

# Right-hand side of Eqs. A7-A8 for state y = (Mr, Mb, Vsh, ra).
@inline function _rocket_rhs(t::Float64, Mr::T, Mb::T, Vsh::T, ra::T,
                             ts::Vector{Float64}, Tr::AbstractVector, ref,
                             flux_T_scale, flux_j_factor, scale_factor::Float64,
                             inv_sound_ratio::Float64, fuel_mass::T, r_min::Float64,
                             m::RocketModel, ::Type{T}) where {T}
    j, us = _rocket_flux_and_exhaust(t, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                     scale_factor, m, T)
    active = ForwardDiff.value(Mr) > ForwardDiff.value(fuel_mass) &&
             ForwardDiff.value(ra) > r_min && ForwardDiff.value(j) > 0
    dMr = active ? -T(4π) * ra^2 * j : zero(T)
    eta_pos = ForwardDiff.value(m.eta) > 0
    dMb = if !eta_pos
        zero(T)
    else
        cs = us * inv_sound_ratio
        outflow = (ForwardDiff.value(cs) > 0 && ForwardDiff.value(ra) > 0) ?
                  Mb * (T(1e-3) * cs) / (m.eta * ra) : zero(T)
        -dMr - outflow
    end
    denom = Mr + Mb
    dVsh = (active && ForwardDiff.value(denom) > 0) ? (-dMr * us) / denom : zero(T)
    dra = -T(1e-3) * Vsh
    return dMr, dMb, dVsh, dra
end

# Single classical RK4 step of size h on state (Mr, Mb, Vsh, ra).
@inline function _rocket_rk4_step(t::Float64, h::Float64, Mr::T, Mb::T, Vsh::T, ra::T,
                                  ts::Vector{Float64}, Tr::AbstractVector, ref,
                                  flux_T_scale, flux_j_factor, scale_factor::Float64,
                                  inv_sound_ratio::Float64, fuel_mass::T, r_min::Float64,
                                  m::RocketModel, ::Type{T}) where {T}
    half = 0.5 * h
    k1 = _rocket_rhs(t, Mr, Mb, Vsh, ra, ts, Tr, ref, flux_T_scale, flux_j_factor,
                     scale_factor, inv_sound_ratio, fuel_mass, r_min, m, T)
    k2 = _rocket_rhs(t + half, Mr + half * k1[1], Mb + half * k1[2],
                     Vsh + half * k1[3], ra + half * k1[4],
                     ts, Tr, ref, flux_T_scale, flux_j_factor, scale_factor,
                     inv_sound_ratio, fuel_mass, r_min, m, T)
    k3 = _rocket_rhs(t + half, Mr + half * k2[1], Mb + half * k2[2],
                     Vsh + half * k2[3], ra + half * k2[4],
                     ts, Tr, ref, flux_T_scale, flux_j_factor, scale_factor,
                     inv_sound_ratio, fuel_mass, r_min, m, T)
    k4 = _rocket_rhs(t + h, Mr + h * k3[1], Mb + h * k3[2],
                     Vsh + h * k3[3], ra + h * k3[4],
                     ts, Tr, ref, flux_T_scale, flux_j_factor, scale_factor,
                     inv_sound_ratio, fuel_mass, r_min, m, T)
    s = h / 6
    Mr_n = Mr + s * (k1[1] + 2k2[1] + 2k3[1] + k4[1])
    Mb_n = ForwardDiff.value(m.eta) > 0 ? Mb + s * (k1[2] + 2k2[2] + 2k3[2] + k4[2]) : zero(T)
    Vsh_n = Vsh + s * (k1[3] + 2k2[3] + 2k3[3] + k4[3])
    ra_n = ra + s * (k1[4] + 2k2[4] + 2k3[4] + k4[4])
    return Mr_n, Mb_n, Vsh_n, ra_n
end

# Type-stable RK4 integration barrier.
function _integrate_rocket(ts::Vector{Float64}, Tr::AbstractVector, ref,
                           r0::T, mass::T, fuel_mass::T, scale::Float64,
                           flux_scale, m::RocketModel, dt::Float64, t1::Float64,
                           r_min::Float64, ::Type{T}) where {T<:Real}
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

    Mr = mass
    Mb = zero(T)
    Vsh = zero(T)
    ra = r0

    _, us0 = _rocket_flux_and_exhaust(t0, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                      scale_factor, m, T)
    time[1] = t0
    radius[1] = ra
    velocity[1] = Vsh
    Mr_v[1] = Mr
    Mb_v[1] = Mb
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
            ra_val = Float64(ForwardDiff.value(ra))
            if cs_val > 0 && ra_val > 0
                tb_val = eta_val * ra_val / (1e-3 * cs_val)
                if h > 0.5 * tb_val
                    nsub = min(ceil(Int, h / (0.5 * tb_val)), 1000)
                end
            end
        end

        Mr_n, Mb_n, Vsh_n, ra_n = Mr, Mb, Vsh, ra
        if nsub == 1
            Mr_n, Mb_n, Vsh_n, ra_n = _rocket_rk4_step(tk, h, Mr_n, Mb_n, Vsh_n, ra_n,
                                                       ts, Tr, ref, flux_T_scale,
                                                       flux_j_factor, scale_factor,
                                                       inv_sound_ratio, fuel_mass, r_min,
                                                       m, T)
        else
            hs = h / nsub
            for j in 0:(nsub - 1)
                Mr_n, Mb_n, Vsh_n, ra_n = _rocket_rk4_step(tk + j * hs, hs, Mr_n, Mb_n,
                                                           Vsh_n, ra_n, ts, Tr, ref,
                                                           flux_T_scale, flux_j_factor,
                                                           scale_factor, inv_sound_ratio,
                                                           fuel_mass, r_min, m, T)
            end
        end

        # Stop cleanly at ablator burnthrough (Mr == fuel_mass) or minimum radius (ra == r_min).
        Mr_val = Float64(ForwardDiff.value(Mr_n))
        ra_val = Float64(ForwardDiff.value(ra_n))
        hit_mass = Mr_val <= fuel_val
        hit_rad = ra_val <= r_min
        if hit_mass || hit_rad
            Mr_p = Float64(ForwardDiff.value(Mr))
            ra_p = Float64(ForwardDiff.value(ra))
            α_m = hit_mass && Mr_p > Mr_val ? clamp((Mr_p - fuel_val) / (Mr_p - Mr_val), 0.0, 1.0) : 1.0
            α_r = hit_rad && ra_p > ra_val ? clamp((ra_p - r_min) / (ra_p - ra_val), 0.0, 1.0) : 1.0
            α = min(α_m, α_r)
            t_stop = tk + α * h
            Mr_s = Mr + α * (Mr_n - Mr)
            Mb_s = max(Mb + α * (Mb_n - Mb), zero(T))
            Vsh_s = Vsh + α * (Vsh_n - Vsh)
            ra_s = ra + α * (ra_n - ra)
            if t_stop > time[nrec]
                nrec += 1
                _, us_s = _rocket_flux_and_exhaust(t_stop, ts, Tr, ref, flux_T_scale,
                                                   flux_j_factor, scale_factor, m, T)
                time[nrec] = t_stop
                radius[nrec] = ra_s
                velocity[nrec] = Vsh_s
                Mr_v[nrec] = Mr_s
                Mb_v[nrec] = Mb_s
                us_v[nrec] = us_s
            end
            break
        end

        Mr, Mb, Vsh, ra = Mr_n, max(Mb_n, zero(T)), Vsh_n, ra_n
        tn = k == nsteps ? t1 : t0 + k * h
        _, us_n = _rocket_flux_and_exhaust(tn, ts, Tr, ref, flux_T_scale, flux_j_factor,
                                           scale_factor, m, T)
        nrec += 1
        time[nrec] = tn
        radius[nrec] = ra
        velocity[nrec] = Vsh
        Mr_v[nrec] = Mr
        Mb_v[nrec] = Mb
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
    return _integrate_rocket(ts, Tr, ref, T(radius), T(mass), T(fuel_mass), Float64(scale),
                             T(flux_scale), model, Float64(dt), t1, rmin, T)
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
    displacement_kernel(times, Tr; radius, mass, end_radius = 0.2 * radius, step = 0.1,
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

`times` (ns) must extend to the time at which the shell reaches `end_radius`, so a history
that ends with the laser pulse needs a low temperature for the coast. `step` (ns) is the
spacing of the kernel table, and the other keywords are those of `rocket_implosion`. Pass the
result to [`swing_metrics`](@ref) as an entry of `kernels`.

The kernel is *derived* and has no parameter fitted to an implosion shape. It treats each
element of the shell as an independent rocket. Lateral mass flow, shock propagation, and the
stagnation pressure are not included. Published hydrodynamic kernels for the hot-spot P2
change sign early in the pulse (Masse et al., Phys. Plasmas 26, 2019), and the displacement
kernel does not. It therefore applies to the rise and the peak of the drive.

Do not interpret the result as an absolute hot-spot shape. For the published flux histories of
seven HYDRA simulations, the kernel computes a P2 that is more prolate than the simulated or
measured hot spot by 20 µm on average, with a standard deviation of 7 µm. The difference is 12
to 15 µm for capsules with an outer radius of 0.9 mm. The directly simulated shell P2 of two
other implosions is 0.4 to 0.65 of the kernel result. Changes between similar implosions are more
reliable, but the kernel can overestimate them by up to a factor of about 2.

Evaluate the flux at the radius of the converging capsule, because the smoothing of a mode
increases as the capsule radius decreases.
"""
function displacement_kernel(times::AbstractVector{<:Real}, Tr::AbstractVector{<:Real};
                             radius::Real, mass::Real, end_radius::Real = 0.2 * radius,
                             step::Real = 0.1, fuel_mass::Real = 0.0,
                             model::RocketModel = RocketModel(), dt::Real = 0.01)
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
    # The radius at `t1` for the relative change `x` of the flux, linear between the knots
    function final_radius(x)
        T = [T0[i] * (1 + _interp(knots, x, ts[i]))^(1 / 4) for i in eachindex(ts)]
        return rocket_implosion(ts, T; radius, mass, fuel_mass, model, dt, reference_Tr = T0,
                                t_end = t1, r_min).radius[end]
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
