# One-dimensional ablating walls for `drive_history`: a planar Lagrangian gold wall with
# flux-limited radiation diffusion behind a layer of helium fill gas, one wall per band of
# wall elements. Inside this file, lengths are in cm, times in ns, masses in g, energies
# in MJ, and temperatures in units of 100 eV (heV).

"""
    AblatingWall(; fill = 0.0, column = nothing, path = nothing, band = 0.8,
                 flux_limiter = 0.15, zones = 220, gas_zones = 20)

A wall model for [`drive_history`](@ref) (its `ablating` keyword) that replaces the
effective-time closure of [`WallLossAlbedo`](@ref) walls by one-dimensional radiation
hydrodynamics. The history groups the wall elements into bands of size `band` (mm) and
advances one planar wall for each band under the area-mean incident flux of that band.
The net flux into each wall element is the flux of its band, linearized about the band
state, so the radiosity solve of a step converges as it does for a fixed albedo.

**The gold wall.** Each wall is a Lagrangian gold slab of `zones` zones with the power laws
of Hammer and Rosen, Phys. Plasmas 10, 1829 (2003), `e = 3.4 T^1.6 ρ^-0.14` MJ/g and
`κ_R = 7200 T^-1.5 ρ^0.2` cm²/g (T in units of 100 eV), with `P = 0.25 e/V` (Rosen,
OSTI 885380 (2005), Lecture 1). Radiation diffuses through it with a sum flux limiter
and a Marshak boundary at the incident temperature. This wall reproduces the ablative
self-similar solution of Hammer and Rosen to 1–3% in stored energy. A wall of another
material, such as the depleted uranium of `du_wall_loss()`, scales the net flux of the
gold wall by the loss ratio of its `WallLossAlbedo`. The ratio blends from 1 to the
material `factor` as the heated mass of the gold wall passes the `liner`.

**The fill gas.** With `fill > 0` (mg/cm³), a layer of fully ionized helium lies in front of
each gold wall and ends at a rigid, reflecting plane. The gold blow-off compresses the
gas, so the kinetic energy of the blow-off goes partly into the gas and partly back into
the wall as heat and radiation. The gas is transparent to the x-rays. Its column `column`
(mm) is the gas volume per wall area by default: the volume that the wall elements,
apertures, and lips enclose, less the volume of every capsule (a component with a
`CapsuleAlbedo` or a spherical surface), divided by the wall area. This planar column conserves the gas inventory, and it ignores the
convergence of the cylinder and the ablator blow-off.

The laser heats the gas by inverse bremsstrahlung at 351 nm. A beam crosses the gas over
the path `path` (mm), which is the mean chord `4V/S` of the gas volume by default, and
the gas of a band absorbs the fraction `1 − exp(−κ_ib ℓ)` of the power `P/A_w` that
reaches each unit of wall area. The coefficient `κ_ib` takes the mass-mean density and
temperature of the band gas. The collision rate is `2.91e-6 Z n_e lnΛ T_e^-3/2` s⁻¹,
with the electron–ion Coulomb logarithm of the NRL Plasma Formulary. The light that the
gas absorbs is removed from the laser deposition of the step.

**Heat conduction.** Electrons conduct heat through the gas and from the gas into the
gold surface zone. The conductivity is the Spitzer–Härm value for a Z = 2 plasma,
`κ = 4.890 n_e T_e τ_e / m_e` (Braginskii, Rev. Plasma Phys. 1, 205 (1965)), with the
Coulomb logarithm above. A sum limiter caps the flux at `flux_limiter` times the
free-streaming flux `n_e T_e (T_e/m_e)^1/2`. The default 0.15 is the limiter of the
high-flux model (Rosen et al., High Energy Density Phys. 7, 180 (2011)), and
`flux_limiter = 0` turns conduction off. Thomson scattering in gas-filled hohlraums found
steep electron temperature gradients, which indicate inhibited heat transport (Glenzer et
al., Phys. Rev. Lett. 79, 1277 (1997)).

The energy that crosses the interface heats the gold surface zone, and the radiation
transport of the wall re-emits it. The model gives electrons and ions in the gas one
temperature. It neglects the gas emission and electron conduction inside the gold, where
radiation carries the heat. It also omits the laser heating of the gold corona. The gold
surface zone remains near the radiation temperature everywhere, whereas the laser heats
the gold at the beam spots far above it, so the model overstates the heat that the gas
loses to the wall.

`zones` and `gas_zones` set the resolution. The gold zones grow in areal mass by 4% from
2e-6 g/cm² at the surface, and the gas zones have equal mass. `fill = 0` gives a free
blow-off into vacuum. The wall model is an *engineering* reference with no fitted
constant. The band size, column, and path are geometric, the flux limiter is the
published high-flux value, and the gas temperature results from the laser heating,
compression, and conduction.
"""
struct AblatingWall
    fill::Float64
    column::Union{Nothing,Float64}
    path::Union{Nothing,Float64}
    band::Float64
    flux_limiter::Float64
    zones::Int
    gas_zones::Int
    function AblatingWall(; fill::Real = 0.0, column::Union{Nothing,Real} = nothing,
                          path::Union{Nothing,Real} = nothing, band::Real = 0.8,
                          flux_limiter::Real = 0.15, zones::Integer = 220, gas_zones::Integer = 20)
        fill >= 0 || throw(ArgumentError("fill must not be negative"))
        column === nothing || column > 0 || throw(ArgumentError("column must be positive"))
        path === nothing || path > 0 || throw(ArgumentError("path must be positive"))
        band > 0 || throw(ArgumentError("band must be positive"))
        flux_limiter >= 0 || throw(ArgumentError("flux_limiter must not be negative"))
        zones >= 10 || throw(ArgumentError("zones must be at least 10"))
        fill == 0 || gas_zones >= 2 || throw(ArgumentError("gas_zones must be at least 2"))
        return new(Float64(fill), column === nothing ? nothing : Float64(column),
                   path === nothing ? nothing : Float64(path), Float64(band), Float64(flux_limiter),
                   Int(zones), Int(gas_zones))
    end
end

const _AW_SIGMA = SIGMA_SB * 1e7      # σ (100 eV)⁴ in MJ/(ns cm²)
const _AW_C2 = 1e-5                   # (cm/ns)² per MJ/g
const _AW_R = 0.25                    # gold: P = r e/V
const _AW_T0 = 0.02                   # initial temperature (heV)
const _AW_RHO = 19.3                  # gold density (g/cm³)
# Fully ionized helium: Z = 2, A = 4.002602. Specific energy per unit temperature
# (3/2)(1 + Z) k (100 eV)/(A m_u) in MJ/g, and electrons per gram.
const _AW_HE_Z = 2.0
const _AW_HE_E = 1.5 * (1 + _AW_HE_Z) * 1.602176634e-17 / (4.002602 * 1.66053906660e-24) * 1e-6
const _AW_HE_NE = _AW_HE_Z / (4.002602 * 1.66053906660e-24)
const _AW_NC = 1.1148e21 / 0.351^2    # critical density at 351 nm (cm⁻³)
# Spitzer–Härm conduction in helium, q = (_AW_SH/lnΛ) T^5/2 dT/dx in MJ/(ns cm²) with T in
# heV and x in cm: Braginskii's γ0 = 4.890 at Z = 2 times n_e T_e τ_e/m_e, where
# τ_e = 3.44e5 T_e^3/2/(Z n_e lnΛ) s (T_e in eV). The free-streaming flux is
# n_e T_e (T_e/m_e)^1/2 = _AW_FS n_e T^3/2.
const _AW_SH = 4.890 / _AW_HE_Z * 3.44e5 * 1.602176634e-12^2 / 9.1093837015e-28 * 1e-15
const _AW_FS = 1.602176634e-17 * 100 * sqrt(1.602176634e-17 / 9.1093837015e-31) * 1e-15

_aw_e(T, V) = 3.4 * T^1.6 * V^0.14
_aw_temperature(e, V) = (max(e, 1e-12) / (3.4 * V^0.14))^(1 / 1.6)
_aw_kappa(T, V) = 7200 * T^-1.5 * V^-0.2
_aw_cv(T, V) = 3.4 * 1.6 * T^0.6 * V^0.14

# The electron–ion Coulomb logarithm at electron density `ne` (cm⁻³) and temperature `T`
# (heV), for T_e above 10 Z² eV (NRL Plasma Formulary), and at least 1.
_aw_coulomb(ne, T) = max(1.0, 24 - log(sqrt(ne) / (100 * max(T, 1e-4))))

# Returns the inverse-bremsstrahlung coefficient (cm⁻¹) of helium at specific volume `V`
# (cm³/g) and temperature `T` (heV).
function _aw_ib(V, T)
    ne = _AW_HE_NE / V
    Te = 100 * max(T, 1e-4)
    ν = 2.91e-6 * _AW_HE_Z * ne * _aw_coulomb(ne, T) * Te^-1.5 * 1e-9     # ns⁻¹
    r = min(ne / _AW_NC, 0.99)
    return ν * r / (29.9792458 * sqrt(1 - r))
end

# The state of one wall. Gold zone 1 lies at the surface, and node 1 is the surface node;
# node n+1 is rigid. Gas zone 1 lies next to the gold, its inner node is gold node 1, and
# `gx[k]` is the outer node of gas zone k. The outer node of the last gas zone is the
# reflecting plane. `work` contains scratch vectors: the tridiagonal system and the old
# energies of the radiation solve, the gold and gas pressures, the gas absorption, and
# the tridiagonal system, iterate, and old temperatures of the conduction solve.
mutable struct _Wall1D
    dm::Vector{Float64}
    x::Vector{Float64}
    u::Vector{Float64}
    V::Vector{Float64}
    T::Vector{Float64}
    e::Vector{Float64}
    gm::Vector{Float64}
    gx::Vector{Float64}
    gu::Vector{Float64}
    gV::Vector{Float64}
    ge::Vector{Float64}
    gas_laser::Float64     # laser energy absorbed by the gas (MJ/cm²)
    gas_fraction::Float64  # fraction of the laser that the gas absorbs at the last time
    gas_conducted::Float64 # energy conducted from the gas into the gold (MJ/cm²)
    work::NTuple{14,Vector{Float64}}
end

_aw_work(n, ng) = (zeros(n - 1), zeros(n), zeros(n - 1), zeros(n), zeros(n), zeros(n), zeros(ng), zeros(ng),
                   zeros(ng), zeros(ng + 1), zeros(ng), zeros(ng + 1), zeros(ng + 1), zeros(ng + 1))

# Returns a cold wall with `n` gold zones, and `ng` gas zones of total areal mass `mgas`
# (g/cm²) over the column `L` (cm).
function _Wall1D(n::Integer, ng::Integer, mgas::Real, L::Real; dm0 = 2e-6, q = 1.04)
    dm = [dm0 * q^(i - 1) for i in 1:n]
    V = fill(1 / _AW_RHO, n)
    T = fill(_AW_T0, n)
    ng = mgas > 0 ? ng : 0
    gm = fill(mgas / max(ng, 1), ng)
    gV = fill(L / max(mgas, eps()), ng)
    gx = [-L * k / ng for k in 1:ng]
    return _Wall1D(dm, [0.0; cumsum(dm .* V)], zeros(n + 1), V, T, _aw_e.(T, V), gm, gx, zeros(ng),
                   gV, fill(_AW_HE_E * _AW_T0, ng), 0.0, 0.0, 0.0, _aw_work(n, ng))
end

Base.copy(w::_Wall1D) =
    _Wall1D(copy(w.dm), copy(w.x), copy(w.u), copy(w.V), copy(w.T), copy(w.e), copy(w.gm), copy(w.gx),
            copy(w.gu), copy(w.gV), copy(w.ge), w.gas_laser, w.gas_fraction, w.gas_conducted,
            _aw_work(length(w.dm), length(w.gm)))

# Energies per unit area (MJ/cm²) above the cold wall: the internal and kinetic energy of
# the gold, and the internal and kinetic energy of the gas.
_aw_gold_internal(w::_Wall1D) = sum(w.dm[i] * (w.e[i] - _aw_e(_AW_T0, 1 / _AW_RHO)) for i in eachindex(w.dm))
_aw_gold_kinetic(w::_Wall1D) =
    sum(((w.u[i] + w.u[i+1]) / 2)^2 / (2_AW_C2) * w.dm[i] for i in eachindex(w.dm))
function _aw_gas_energy(w::_Wall1D)
    E = 0.0
    for k in eachindex(w.gm)
        uin = k == 1 ? w.u[1] : w.gu[k-1]
        E += w.gm[k] * (w.ge[k] - _AW_HE_E * _AW_T0 + ((uin + w.gu[k]) / 2)^2 / (2_AW_C2))
    end
    return E
end
_aw_gas_temperature(w::_Wall1D) =
    isempty(w.gm) ? 0.0 : sum(w.gm[k] * w.ge[k] for k in eachindex(w.gm)) / sum(w.gm) / _AW_HE_E

# Returns the heated areal mass (g/cm²): the gold above half the incident temperature `T`.
function _aw_heated_mass(w::_Wall1D, T)
    m = 0.0
    for i in eachindex(w.dm)
        w.T[i] >= T / 2 || break
        m += w.dm[i]
    end
    return m
end

_aw_thickness(w::_Wall1D, k) = (k == 1 ? w.x[1] : w.gx[k-1]) - w.gx[k]

function _aw_dt(w::_Wall1D)
    dt = Inf
    for i in eachindex(w.dm)
        c = sqrt((1 + _AW_R) * _AW_R * w.e[i] * _AW_C2) + abs(w.u[i+1] - w.u[i])
        dt = min(dt, 0.25 * (w.x[i+1] - w.x[i]) / (c + 1e-30))
    end
    for k in eachindex(w.gm)
        uin = k == 1 ? w.u[1] : w.gu[k-1]
        c = sqrt(10 / 9 * w.ge[k] * _AW_C2) + abs(uin - w.gu[k])
        dt = min(dt, 0.25 * _aw_thickness(w, k) / (c + 1e-30))
    end
    return dt
end

# Takes one explicit Lagrangian step with quadratic viscosity. Without gas the surface
# pressure is zero; with gas, the gas pressure acts on the surface node and the outer
# node of the last gas zone stays at rest.
function _aw_hydro!(w::_Wall1D, dt)
    n, ng = length(w.dm), length(w.gm)
    P, Pg = w.work[6], w.work[7]
    for i in 1:n
        P[i] = _AW_R * w.e[i] / w.V[i] +
               (w.u[i+1] < w.u[i] ? 2.0 * (w.u[i+1] - w.u[i])^2 / w.V[i] / _AW_C2 : 0.0)
    end
    # A gas zone is compressed when its inner node moves out faster than its outer node.
    for k in 1:ng
        uin = k == 1 ? w.u[1] : w.gu[k-1]
        Pg[k] = (2 / 3) * w.ge[k] / w.gV[k] +
                (uin < w.gu[k] ? 2.0 * (uin - w.gu[k])^2 / w.gV[k] / _AW_C2 : 0.0)
    end
    for j in 1:n
        mj = j == 1 ? w.dm[1] / 2 + (ng > 0 ? w.gm[1] / 2 : 0.0) : (w.dm[j-1] + w.dm[j]) / 2
        w.u[j] -= _AW_C2 * (P[j] - (j == 1 ? (ng > 0 ? Pg[1] : 0.0) : P[j-1])) / mj * dt
    end
    for k in 1:ng-1
        w.gu[k] -= _AW_C2 * (Pg[k] - Pg[k+1]) / ((w.gm[k] + w.gm[k+1]) / 2) * dt
    end
    w.x .+= w.u .* dt
    for k in 1:ng-1
        w.gx[k] += w.gu[k] * dt
    end
    for i in 1:n
        Vn = (w.x[i+1] - w.x[i]) / w.dm[i]
        w.e[i] -= P[i] * (Vn - w.V[i])
        w.V[i] = Vn
        w.T[i] = _aw_temperature(w.e[i], Vn)
    end
    for k in 1:ng
        Vn = _aw_thickness(w, k) / w.gm[k]
        w.ge[k] = max(w.ge[k] - Pg[k] * (Vn - w.gV[k]), 1e-12)
        w.gV[k] = Vn
    end
    return w
end

# Takes a backward-Euler step of flux-limited diffusion in y = T⁴ with Picard iteration
# and a Marshak boundary at the incident temperature `TD`. Returns the net flux into the
# gold (MJ/(ns cm²)).
function _aw_radiation!(w::_Wall1D, TD, dt; tol = 1e-9)
    n = length(w.dm)
    T, V, dm, e = w.T, w.V, w.dm, w.e
    dl, d, du, rhs, eold = w.work
    eold .= e
    F0 = 0.0
    for _ in 1:60
        fill!(dl, 0.0); fill!(du, 0.0)
        for i in 1:n
            dedy = _aw_cv(T[i], V[i]) / (4T[i]^3)
            d[i] = dm[i] * dedy / dt
            rhs[i] = dm[i] * (dedy * T[i]^4 - (_aw_e(T[i], V[i]) - eold[i])) / dt
        end
        g0 = 2 / (1 + 3_aw_kappa(T[1], V[1]) * dm[1] / 4)
        d[1] += _AW_SIGMA * g0
        rhs[1] += _AW_SIGMA * g0 * TD^4
        for i in 1:n-1
            τ = (_aw_kappa(T[i], V[i]) * dm[i] + _aw_kappa(T[i+1], V[i+1]) * dm[i+1]) / 2
            y0, y1 = T[i]^4, T[i+1]^4
            c = (4_AW_SIGMA / 3) / (τ + (4 / 3) * abs(y1 - y0) / ((y0 + y1) / 2))
            d[i] += c; du[i] -= c; d[i+1] += c; dl[i] -= c
        end
        LinearAlgebra.LAPACK.gtsv!(dl, d, du, rhs)
        δ = 0.0
        for i in 1:n
            Tn = max(rhs[i], 1e-12)^0.25
            δ = max(δ, abs(Tn - T[i]) / Tn)
            T[i] = Tn
        end
        F0 = _AW_SIGMA * g0 * (TD^4 - T[1]^4)
        δ < tol && break
    end
    for i in 1:n
        e[i] = _aw_e(T[i], V[i])
    end
    return F0
end

# Heats the gas for `dt` with the laser flux `Q` (MJ/(ns cm²)) that crosses a gas path
# `ℓ` (cm) per unit wall area. Each gas zone receives a share of the absorbed energy
# proportional to its absorption, κ_ib dm.
function _aw_heat_gas!(w::_Wall1D, Q, ℓ, dt)
    isempty(w.gm) && return w
    K, M = 0.0, 0.0
    κ = w.work[8]
    for k in eachindex(w.gm)
        κ[k] = _aw_ib(w.gV[k], w.ge[k] / _AW_HE_E) * w.gm[k]
        K += κ[k]
        M += w.gm[k]
    end
    f = -expm1(-ℓ * K / M)
    w.gas_fraction = f
    if Q > 0 && K > 0
        E = f * Q * dt
        for k in eachindex(w.gm)
            w.ge[k] += E * κ[k] / K / w.gm[k]
        end
        w.gas_laser += E
    end
    return w
end

# Returns the conductance (MJ/(ns cm² heV)) of helium at electron density `ne` (cm⁻³)
# over the distance `Δx` (cm) between the temperatures `Ta` and `Tb` (heV), with the flux
# limiter `f`. The Spitzer–Härm flux in the Kirchhoff form, (_AW_SH/lnΛ)(Ta^7/2 − Tb^7/2)/(7/2 Δx),
# is exact for a steady flux at a fixed Coulomb logarithm, which takes the hotter side.
function _aw_conductance(Ta, Tb, ne, Δx, f)
    Th, Tl = max(Ta, Tb), min(Ta, Tb)
    C = _AW_SH / _aw_coulomb(ne, Th) / Δx
    G = Th - Tl > 1e-9 * Th ? C * (Th^3.5 - Tl^3.5) / (3.5 * (Th - Tl)) : C * Th^2.5
    return G / (1 + G * (Th - Tl) / (f * _AW_FS * ne * Th^1.5))
end

# Takes a backward-Euler step of electron heat conduction through the gas and from gas
# zone 1 into the gold surface zone, with the flux limiter `f`. The unknowns are the
# temperature of the gold surface zone and the gas temperatures, iterated with lagged
# conductances. The gold surface zone receives the energy that the gas loses, so the
# step conserves energy at any iterate.
function _aw_conduct!(w::_Wall1D, f, dt)
    ng = length(w.gm)
    (ng == 0 || f <= 0) && return w
    dl, d, du, x, T, T0 = w.work[9], w.work[10], w.work[11], w.work[12], w.work[13], w.work[14]
    T0[1] = w.T[1]
    for k in 1:ng
        T0[k+1] = w.ge[k] / _AW_HE_E
    end
    T .= T0
    for _ in 1:30
        fill!(dl, 0.0); fill!(du, 0.0)
        d[1] = w.dm[1] * _aw_cv(T[1], w.V[1]) / dt
        x[1] = d[1] * T0[1]
        for k in 1:ng
            d[k+1] = w.gm[k] * _AW_HE_E / dt
            x[k+1] = d[k+1] * T0[k+1]
        end
        # Face k lies between unknown k (the gold for k = 1) and gas zone k.
        for k in 1:ng
            if k == 1
                Δx, ne = _aw_thickness(w, 1) / 2, _AW_HE_NE / w.gV[1]
            else
                Δx = (_aw_thickness(w, k - 1) + _aw_thickness(w, k)) / 2
                ne = _AW_HE_NE / w.gV[T[k] > T[k+1] ? k - 1 : k]
            end
            G = _aw_conductance(T[k], T[k+1], ne, Δx, f)
            d[k] += G; d[k+1] += G; du[k] -= G; dl[k] -= G
        end
        LinearAlgebra.LAPACK.gtsv!(dl, d, du, x)
        δ = 0.0
        for k in eachindex(T)
            Tn = max(x[k], 1e-6)
            δ = max(δ, abs(Tn - T[k]) / Tn)
            T[k] = Tn
        end
        δ < 1e-6 && break
    end
    E = 0.0
    for k in 1:ng
        enew = _AW_HE_E * T[k+1]
        E -= w.gm[k] * (enew - w.ge[k])
        w.ge[k] = enew
    end
    w.e[1] += E / w.dm[1]
    w.T[1] = _aw_temperature(w.e[1], w.V[1])
    w.gas_conducted += E
    return w
end

# Advances a copy of the wall from t0 to t1 while the incident temperature (heV) and the
# laser flux per unit wall area (MJ/(ns cm²)) change linearly from T0, Q0 to T1, Q1, with
# the gas path `ℓ` (cm) and the flux limiter `f`. Returns the wall and the net flux into
# the gold at t1.
function _aw_advance(w0::_Wall1D, T0, T1, Q0, Q1, ℓ, f, t0, t1)
    w = copy(w0)
    t, F = t0, 0.0
    while t1 - t > 1e-12
        dt = min(0.002, _aw_dt(w), t1 - t)
        s = (t + dt / 2 - t0) / (t1 - t0)
        _aw_hydro!(w, dt)
        _aw_heat_gas!(w, Q0 + (Q1 - Q0) * s, ℓ, dt)
        _aw_conduct!(w, f, dt)
        F = _aw_radiation!(w, T0 + (T1 - T0) * (t + dt - t0) / (t1 - t0), dt)
        t += dt
    end
    return w, F
end

# The ablating walls of a history: the bands of wall elements, the wall model of each
# band, one committed wall per band at `time` (NaN before the first step), the band
# temperatures (heV) and laser flux per unit wall area (MJ/(ns cm²)) at that time, and
# the gas column and path (cm).
mutable struct _AblatingState
    model::AblatingWall
    bands::Vector{Vector{Int}}
    materials::Vector{WallLossAlbedo}
    walls::Vector{_Wall1D}
    T::Vector{Float64}
    Q::Float64
    time::Float64
    column::Float64
    path::Float64
end

# Groups the elements `es` of target `t` into bands: per component, cells of size `band`
# in the height z and radius r about the z axis.
function _ablating_bands(t::Target, es, band)
    groups = Dict{NTuple{3,Int},Vector{Int}}()
    for e in es
        c = t.elem_centroid[e]
        key = (Int(t.elem_comp[e]), floor(Int, c[3] / band), floor(Int, hypot(c[1], c[2]) / band))
        push!(get!(groups, key, Int[]), e)
    end
    return [groups[k] for k in sort!(collect(keys(groups)))]
end

# Returns the gas volume (mm³) and its bounding area (mm²) for the wall elements `es` of
# `t`: the volume that they, the apertures, and the lips enclose, less the volume of each
# capsule (a `CapsuleAlbedo` or spherical component), from the divergence theorem about
# the wall centroid. The
# radiating side of a wall element faces the gas, and an aperture closes the volume on
# the side away from the centroid.
function _gas_volume(t::Target, es)
    A = sum(t.elem_area[e] for e in es)
    x0 = sum(t.elem_centroid[e] * t.elem_area[e] for e in es) / A
    flux(e, s) = s * dot(t.elem_centroid[e] - x0, t.elem_normal[e]) * t.elem_area[e]
    V, S = 0.0, A
    for e in es
        V += flux(e, -1)
    end
    inside = Set(es)
    for (ci, c) in enumerate(t.components)
        a = c.material.albedo
        if c.kind === :aperture || a isa LipClosure
            for e in t.comp_elems[ci]
                e in inside && continue
                V += abs(flux(e, 1))
                S += t.elem_area[e]
            end
        elseif c.kind === :surface && (a isa CapsuleAlbedo || c.surface isa SphereSurface)
            for e in t.comp_elems[ci]
                V -= flux(e, 1)
                S += t.elem_area[e]
            end
        end
    end
    return V / 3, S
end

function _AblatingState(m::AblatingWall, t::Target, es)
    bands = _ablating_bands(t, es, m.band)
    mats = [element_material(t, first(g)).albedo::WallLossAlbedo for g in bands]
    A = sum(t.elem_area[e] for e in es)
    column, path = m.column, m.path
    if m.fill > 0 && (column === nothing || path === nothing)
        V, S = _gas_volume(t, es)
        V > 0 || throw(ArgumentError("the wall elements enclose no gas volume: set the column and path of the AblatingWall"))
        column = something(column, V / A)
        path = something(path, 4V / S)
    end
    column, path = something(column, 0.0) / 10, something(path, 0.0) / 10
    walls = [_Wall1D(m.zones, m.gas_zones, m.fill * 1e-3 * column, column) for _ in bands]
    return _AblatingState(m, bands, mats, walls, zeros(length(bands)), 0.0, NaN, column, path)
end

# The loss ratio of the band material to gold at temperature `T` (heV), blended from 1
# toward the material factor as the heated gold mass `mF` passes the liner.
function _ablating_ratio(m::WallLossAlbedo, T, mF)
    m.factor == 1 && m.factor_exponent == 0 && return 1.0
    r = m.factor * (100T / m.factor_temperature)^m.factor_exponent
    m.liner > 0 || return r
    w = mF > 0 ? min(1.0, m.liner / mF) : 1.0
    return w + (1 - w) * r
end

# Band temperatures (heV) from the incident flux `H` (TW/mm²) on target `t`.
_band_temperatures(s::_AblatingState, t::Target, H) =
    [max(0.03, (sum(ForwardDiff.value(H[e]) * t.elem_area[e] for e in g) / sum(t.elem_area[e] for e in g) /
                SIGMA_SB)^0.25 / 100) for g in s.bands]

# Advances every band from the committed state at `s.time` to τ under the band
# temperatures `Tb` (heV) and laser power `P` (TW), at Tb and at 1.02 Tb. `Ab` is the
# area of each band (mm²) on the target of the step. Returns the advanced walls, the
# linear wall of each band, the laser flux per unit wall area, and the fraction of the
# laser that the gas absorbs at τ.
function _ablating_linearize(s::_AblatingState, τ, Tb, P, Ab)
    nb = length(s.bands)
    Q1 = P * 1e-3 / (sum(Ab) / 100)
    start = isnan(s.time)
    t0 = start ? min(τ, 0.0) : s.time
    walls = Vector{_Wall1D}(undef, nb)
    F0, F1 = zeros(nb), zeros(nb)
    Threads.@threads for k in 1:2nb
        j, hi = (k + 1) ÷ 2, iseven(k)
        T1 = Tb[j] * (hi ? 1.02 : 1.0)
        w, F = _aw_advance(s.walls[j], start ? T1 : s.T[j], T1, start ? Q1 : s.Q, Q1, s.path,
                           s.model.flux_limiter, t0, τ)
        hi ? (F1[j] = F) : (F0[j] = F; walls[j] = w)
    end
    lin = Vector{_LinearWall}(undef, nb)
    for j in 1:nb
        mF = _aw_heated_mass(walls[j], Tb[j])
        r0 = _ablating_ratio(s.materials[j], Tb[j], mF)
        r1 = _ablating_ratio(s.materials[j], 1.02Tb[j], mF)
        Hb = SIGMA_SB * (100Tb[j])^4
        A0 = 10 * F0[j] * r0
        a1 = clamp((10 * F1[j] * r1 - A0) / (Hb * (1.02^4 - 1)), 0.0, 0.98)
        lin[j] = _LinearWall(1 - a1, a1 * Hb - A0)
    end
    f = sum(walls[j].gas_fraction * Ab[j] for j in 1:nb) / sum(Ab)
    return walls, lin, Q1, f
end

# Commits the walls advanced to τ under the band temperatures `T` and laser flux `Q`.
function _ablating_commit!(s::_AblatingState, walls, T, Q, τ)
    s.walls, s.T, s.Q, s.time = walls, T, Q, τ
    return s
end

# Records of the ablating walls at the committed time on target `t` (kJ and eV): the
# internal and kinetic energy of the gold, the kinetic energy of the gold alone, the gas
# energy, the energy conducted from the gas into the gold since the start, and the
# mass-mean gas temperature.
function _ablating_records(s::_AblatingState, t::Target)
    Ab = [sum(t.elem_area[e] for e in g) / 100 for g in s.bands]       # cm²
    wall = 1e3 * sum((_aw_gold_internal(w) + _aw_gold_kinetic(w)) * a for (w, a) in zip(s.walls, Ab))
    kinetic = 1e3 * sum(_aw_gold_kinetic(w) * a for (w, a) in zip(s.walls, Ab))
    gas = 1e3 * sum(_aw_gas_energy(w) * a for (w, a) in zip(s.walls, Ab))
    conducted = 1e3 * sum(w.gas_conducted * a for (w, a) in zip(s.walls, Ab))
    M = sum(sum(w.gm; init = 0.0) * a for (w, a) in zip(s.walls, Ab))
    Tg = M > 0 ? 100 * sum(_aw_gas_temperature(w) * sum(w.gm) * a for (w, a) in zip(s.walls, Ab)) / M : 0.0
    return (; wall, kinetic, gas, conducted, gas_temperature = Tg)
end
