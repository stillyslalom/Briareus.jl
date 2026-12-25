# Absorption and refraction of the inner beams in the plasma ablated from the capsule. The
# plasma is computed by one-dimensional hydrodynamics in independent radial sectors, and the
# beams are traced through it.

# Pressure of an ideal gas is ρ k_B T (Z + 1) / (A m_p), in mg/(mm ns²) for ρ in mg/mm³ and
# T in eV. An energy of 1 mg mm²/ns² is 1 MJ.
const _KB_MP = 9.5788e-5                      # k_B (1 eV) / m_p (mm²/ns²)
const _N_PER_MG = 6.02214076e23               # nucleons per cm³ at 1 mg/mm³

# The electron–ion Coulomb logarithm of the NRL Plasma Formulary for the electron density
# `ne` (cm⁻³), temperature `T` (eV), and ion charge `Z`.
_coulomb_logarithm(ne, T, Z) =
    max(2.0, T > 10Z^2 ? 24 - log(sqrt(ne) / T) : 23 - log(sqrt(ne) * Z / (T * sqrt(T))))

"""
    AblatorPlasma

Electron density and absorption rate of the plasma around an imploding capsule against
time, computed by [`ablator_plasma`](@ref) for [`AblatorAbsorption`](@ref). The fields are:

- `time`: snapshot times (ns);
- `r`: radii of the grid (mm, uniform);
- `mu`: ``|\\cos θ|`` of the radial sectors, with 0 at the hohlraum waist;
- `ne`: electron density as a fraction of the critical density, indexed by radius, sector,
  and time;
- `rate`: inverse-bremsstrahlung rate ``(ν_{ei}/c)(n_e/n_c)`` (``\\mathrm{mm}^{-1}``), with
  the same indices;
- `Te`: electron temperature (eV), with the same indices;
- `front`: radius of the ablation front (mm) at each time;
- `contact`: outer radius of the ablated material at the waist (mm) at each time;
- `wall`: inner radius of the wall plasma (mm) at each time;
- `implosion`: the [`RocketRadius`](@ref) that supplies the ablated mass.
"""
struct AblatorPlasma
    time::Vector{Float64}
    r::Vector{Float64}
    mu::Vector{Float64}
    ne::Array{Float64,3}
    rate::Array{Float64,3}
    Te::Array{Float64,3}
    front::Vector{Float64}
    contact::Vector{Float64}
    wall::Vector{Float64}
    implosion::RocketRadius
end

function Base.show(io::IO, p::AblatorPlasma)
    @printf(io, "AblatorPlasma(%d times %.2f–%.2f ns, %d radii to %.2f mm, %d sectors)", length(p.time),
            p.time[1], p.time[end], length(p.r), p.r[end], length(p.mu))
end

# The Lagrangian zones of one radial sector, from the innermost to the outermost. Zones
# 1:nc are ablator and the others are fill gas. Zones below `i0` are not ablated yet.
# Masses, volumes, and powers are those of the full sphere.
mutable struct _AblatorSector
    r::Vector{Float64}        # node radii (mm)
    u::Vector{Float64}        # node velocities (mm/ns)
    T::Vector{Float64}        # temperature (eV)
    dm::Vector{Float64}       # zone mass (mg)
    vol::Vector{Float64}      # zone volume (mm³)
    ne::Vector{Float64}       # electron density (n_c)
    rate::Vector{Float64}     # (ν_ei/c)(n_e/n_c) (mm⁻¹)
    heat::Vector{Float64}     # absorbed laser power (TW)
    Z::Vector{Float64}
    A::Vector{Float64}
    q::Vector{Float64}        # artificial viscous pressure
    p::Vector{Float64}        # total pressure
    a::Vector{Float64}        # bands of the implicit conduction matrix
    b::Vector{Float64}
    c::Vector{Float64}
    nc::Int
    i0::Int
end

function _AblatorSector(radius, thickness, density, Z, A, fill, outer, T0, nc, nh)
    n = nc + nh
    rin = radius - thickness
    r = zeros(n + 1)
    for i in 1:nc+1
        r[i] = cbrt(rin^3 + (i - 1) / nc * (radius^3 - rin^3))
    end
    for i in 1:nh
        r[nc+1+i] = radius + (outer - radius) * i / nh
    end
    vol = [4π / 3 * (r[i+1]^3 - r[i]^3) for i in 1:n]
    dm = [vol[i] * (i <= nc ? density : 1e-3 * fill) for i in 1:n]
    z() = zeros(n)
    return _AblatorSector(r, zeros(n + 1), fill!(z(), T0), dm, vol, z(), z(), z(),
                          [i <= nc ? Z : 2.0 for i in 1:n], [i <= nc ? A : 4.0 for i in 1:n],
                          z(), z(), z(), z(), z(), nc, nc + 1)
end

# Updates the electron density and absorption rate of the free zones.
function _update_rates!(s::_AblatorSector, nc_cc)
    for i in s.i0:length(s.T)
        ne = s.dm[i] / s.vol[i] / s.A[i] * s.Z[i] * _N_PER_MG
        s.ne[i] = ne / nc_cc
        s.rate[i] = _NU_EI * s.Z[i] * _coulomb_logarithm(ne, s.T[i], s.Z[i]) * nc_cc * s.ne[i]^2 /
                    (s.T[i] * sqrt(s.T[i])) / (10 * _C_CM)
    end
    return
end

# Advances the sector from `t` to `t1` with explicit hydrodynamics and implicit
# flux-limited conduction. `front`, `ablated`, and `Trad` are functions of time for the
# front radius (mm), ablated mass (mg), and radiation temperature (eV), and `outer(t)` is the
# radius of the outer boundary.
function _advance!(s::_AblatorSector, t, t1, front::F, ablated::G, Trad::H, outer::R, density, fl) where {F,G,H,R}
    (; r, u, T, dm, vol, Z, A, q, p, a, b, c, nc) = s
    n = length(T)
    while t < t1 - 1e-9
        TR = Trad(t)
        # A newly ablated zone starts at solid density beneath the front.
        i0 = nc - min(nc - 1, floor(Int, ablated(t) / dm[1])) + 1
        for i in s.i0-1:-1:i0
            vol[i] = dm[i] / density
            r[i] = cbrt(r[i+1]^3 - vol[i] / (4π / 3))
            T[i] = TR
        end
        i0 = s.i0 = min(i0, s.i0)
        dt = min(0.01, t1 - t)
        @inbounds for i in i0:n
            cs = sqrt((Z[i] + 1) / A[i] * _KB_MP * T[i])
            du = u[i+1] - u[i]
            ρ = dm[i] / vol[i]
            q[i] = du < 0 ? ρ * (2du^2 - 0.5 * cs * du) : 0.0
            p[i] = ρ * cs^2 + q[i]
            dt = min(dt, 0.35 * (r[i+1] - r[i]) / (cs + 2abs(du)))
        end
        u[i0] = (front(t + dt) - front(t)) / dt
        t += dt
        @inbounds for i in i0+1:n
            u[i] -= dt * 4π * r[i]^2 * (p[i] - p[i-1]) / (0.5 * (dm[i] + dm[i-1]))
        end
        u[n+1] = (outer(t) - r[n+1]) / dt
        @inbounds for i in i0:n+1
            r[i] += dt * u[i]
        end
        @inbounds for i in i0:n
            v = 4π / 3 * (r[i+1]^3 - r[i]^3)
            v > 0 || error("the ablator plasma calculation failed at $t ns: a zone inverted")
            cv = 1.5 * dm[i] * (Z[i] + 1) / A[i] * _KB_MP
            # The viscous heating uses the new velocities, which moved the zone.
            du = u[i+1] - u[i]
            if du < 0 && v < vol[i]
                cs = sqrt((Z[i] + 1) / A[i] * _KB_MP * T[i])
                T[i] += 2dm[i] / (vol[i] + v) * (2du^2 - 0.5 * cs * du) * (vol[i] - v) / cv
            end
            T[i] *= cbrt(vol[i] / v)^2
            vol[i] = v
            T[i] = max(T[i], TR) + dt * 1e-3 * s.heat[i] / cv
            a[i], b[i], c[i] = 0.0, 1.0, 0.0
        end
        # The Spitzer conductivity γ₀ n T τ_e/m_e with γ₀ = 8 near Z = 6, limited to the
        # fraction `fl` of the free-streaming flux n T v_th, in cgs units with T in eV
        @inbounds for i in i0:n-1
            Tm, h = 0.5 * (T[i] + T[i+1]), 0.05 * (r[i+2] - r[i])
            nm = 0.5 * (dm[i] / vol[i] * Z[i] / A[i] + dm[i+1] / vol[i+1] * Z[i+1] / A[i+1]) * _N_PER_MG
            κ = 8.0 * 9.69e8 * Tm^2 * sqrt(Tm) / (Z[i] * _coulomb_logarithm(nm, Tm, Z[i]))
            limit = fl * nm * Tm * _EV_ERG * 4.19e7 * sqrt(Tm)
            κ /= 1 + κ * abs(T[i+1] - T[i]) / (h * limit)
            K = dt * κ * 4π * (0.1r[i+1])^2 / h * 1e-22                  # MJ/eV
            k1 = K / (1.5 * dm[i] * (Z[i] + 1) / A[i] * _KB_MP)
            k2 = K / (1.5 * dm[i+1] * (Z[i+1] + 1) / A[i+1] * _KB_MP)
            c[i] = -k1
            b[i] += k1
            a[i+1] = -k2
            b[i+1] += k2
        end
        @inbounds for i in i0+1:n
            w = a[i] / b[i-1]
            b[i] -= w * c[i-1]
            T[i] -= w * T[i-1]
        end
        T[n] /= b[n]
        @inbounds for i in n-1:-1:i0
            T[i] = (T[i] - c[i] * T[i+1]) / b[i]
        end
    end
    return
end

# The density and absorption rate at one time on the grid of radius and |cos θ|, with the
# spacings `dr` and `dmu`. The density is zero beyond the last radius. The derivatives of the
# density at the nodes are interpolated in the same way as the density, so that the gradient
# is continuous and the path of a ray is a continuous function of its start.
struct _AblatorSlice
    r0::Float64
    dr::Float64
    dmu::Float64
    ne::Matrix{Float64}
    rate::Matrix{Float64}
    nr::Matrix{Float64}      # ∂ne/∂r
    nmu::Matrix{Float64}     # ∂ne/∂|cos θ|, zero at the waist and beyond the last sector
end
_AblatorSlice(r0, dr, dmu, ne, rate) =
    _slice_gradients!(_AblatorSlice(r0, dr, dmu, ne, rate, zero(ne), zero(ne)))

function _slice_gradients!(g::_AblatorSlice)
    n, m = size(g.ne)
    @inbounds for j in 1:m, i in 1:n
        a, b = max(i - 1, 1), min(i + 1, n)
        g.nr[i, j] = (g.ne[b, j] - g.ne[a, j]) / ((b - a) * g.dr)
        g.nmu[i, j] = 1 < j < m ? (g.ne[i, j+1] - g.ne[i, j-1]) / 2g.dmu : 0.0
    end
    return g
end

const _ABLATOR_MU = collect(0.0:0.2:0.8)      # sector centers, |cos θ|
# The solid-angle fraction of each sector, for boundaries midway between the centers
const _ABLATOR_FRACTION = [0.1, 0.2, 0.2, 0.2, 0.3]

# Interpolates the zone-centered quantity `f` of a sector to the grid radii. Radii inside
# the front have the value of the first free zone.
function _to_grid!(out, x, s::_AblatorSector, f; most = Inf)
    i, n = s.i0, length(s.T)
    mid(i) = 0.5 * (s.r[i] + s.r[i+1])
    for (k, xk) in enumerate(x)
        while i < n && mid(i + 1) < xk
            i += 1
        end
        v = if i == n || xk <= mid(i)
            f[i]
        else
            w = (xk - mid(i)) / (mid(i + 1) - mid(i))
            (1 - w) * f[i] + w * f[i+1]
        end
        out[k] = min(v, most)
    end
    return out
end

# Returns the density, its gradient, and the absorption rate at the point `x`.
@inline function _ablator_state(g::_AblatorSlice, x::SVector{3,T}) where {T}
    r = norm(x)
    fr = (r - g.r0) / g.dr + 1
    nr, nm = size(g.ne)
    v = ForwardDiff.value(fr)
    # Rays enter at the last radius, so the grid includes it with a margin for round-off.
    v > nr + 1e-6 && return zero(T), zero(x), zero(T)
    i = clamp(floor(Int, v), 1, nr - 1)
    wr = v < 1 ? zero(T) : fr - i
    s = ForwardDiff.value(x[3]) < 0 ? -1 : 1
    μ = s * x[3] / r
    fm = μ / g.dmu + 1
    j = clamp(floor(Int, ForwardDiff.value(fm)), 1, nm - 1)
    wm = ForwardDiff.value(fm) >= nm ? one(T) : fm - j
    at(f) = @inbounds (1 - wr) * ((1 - wm) * f[i, j] + wm * f[i, j+1]) + wr * ((1 - wm) * f[i+1, j] + wm * f[i+1, j+1])
    er = x / r
    grad = at(g.nr) * er + at(g.nmu) / r * (SVector(zero(T), zero(T), T(s)) - μ * er)
    return at(g.ne), grad, at(g.rate)
end

# Traces a ray from the point `p` along the unit vector `d` through the slice until it
# reaches the cylinder of radius `R`, or leaves the grid on the far side. In the parameter u,
# with dx/du equal to the refractive index times the ray direction, the ray obeys
# d²x/du² = -∇(n_e/n_c)/2, and its optical depth grows by the absorption rate per unit u.
# Returns the transmission and the heights at which the ray and the straight ray reach the
# cylinder, or `nothing` for a ray that does not pass through the plasma. With a matrix
# `flux`, the ray of power `P` adds its power times path length in each grid cell.
function _trace_ablator(g::_AblatorSlice, p::SVector{3,T}, d::Vec3, R, scale, step; flux = nothing, P = 1.0) where {T}
    rmax = g.r0 + (size(g.ne, 1) - 1) * g.dr
    pd = dot(p, d)
    b2 = dot(p, p) - pd^2
    A, B, C = d[1]^2 + d[2]^2, p[1] * d[1] + p[2] * d[2], p[1]^2 + p[2]^2 - R^2
    disc = B^2 - A * C
    (ForwardDiff.value(b2) < rmax^2 && ForwardDiff.value(disc) > 0) || return nothing
    s0 = -pd - sqrt(rmax^2 - b2)              # entry into the grid
    s1 = (-B - sqrt(disc)) / A                # entry into the cylinder
    ForwardDiff.value(s1) > ForwardDiff.value(s0) && (s0 = s1)
    sw = (-B + sqrt(disc)) / A                # the wall on the straight path
    ForwardDiff.value(sw) > ForwardDiff.value(s0) || return nothing
    z0 = p[3] + sw * d[3]
    x, v = p + s0 * d, T.(d)
    ne, grad, rate = _ablator_state(g, x)
    v *= sqrt(max(1 - ne, T(1e-3)))
    TT = promote_type(T, typeof(scale))
    τ = zero(TT)
    ρ0 = x[1]^2 + x[2]^2
    for _ in 1:ceil(Int, 6rmax / step)
        v = v - step / 4 * grad
        y = x + step * v
        ne, grad, rate1 = _ablator_state(g, y)
        ρ1 = y[1]^2 + y[2]^2
        wall = ForwardDiff.value(ρ1) >= R^2 && ForwardDiff.value(ρ1) > ForwardDiff.value(ρ0)
        f = one(T)
        if wall                               # the fraction of the step inside the cylinder
            e = y - x
            a1, b1 = e[1]^2 + e[2]^2, x[1] * e[1] + x[2] * e[2]
            f = clamp((-b1 + sqrt(max(b1^2 + a1 * (R^2 - ρ0), zero(T)))) / a1, zero(T), one(T))
        end
        dτ = scale * f * step * (rate + rate1) / 2
        if flux !== nothing
            m = (x + y) / 2
            rm = norm(m)
            i = clamp(round(Int, (rm - g.r0) / g.dr) + 1, 1, size(flux, 1))
            j = clamp(round(Int, abs(m[3]) / rm / g.dmu) + 1, 1, size(flux, 2))
            flux[i, j] += P * exp(-τ) * f * step * (dτ < 1e-6 ? 1.0 : -expm1(-dτ) / dτ)
        end
        τ += dτ
        wall && return exp(-τ), x[3] + f * (y[3] - x[3]), z0
        dot(ForwardDiff.value.(y), ForwardDiff.value.(v)) > 0 && ForwardDiff.value(dot(y, y)) > rmax^2 &&
            return exp(-τ), z0 + zero(T), z0
        v = v - step / 4 * grad
        x, ρ0, rate = y, ρ1, rate1
        ForwardDiff.value(τ) > 30 && return zero(TT), z0 + zero(T), z0
    end
    return exp(-τ), z0 + zero(T), z0
end

# Calls `f(p, d, w)` for rays of the best-focus spot of `b`, which pass through the point
# `p` along the f-cone direction `d` with the power fraction `w`.
function _spot_rays(f::F, b::Beam, nr, nangle, ncone) where {F}
    e1, e2 = spot_axes(b)
    ds, wd = cone_directions(b, ncone)
    foci = _cone_foci(b, length(ds))
    sp = b.spot
    for (order, scale, share) in ((sp.order, 1.0, 1 - sp.halo), (sp.halo_order, sp.halo_scale, sp.halo))
        share > 0 || continue
        radii = _equal_power_radii(order, nr)
        for (d, wj, focus) in zip(ds, wd, foci), (i, ρ) in enumerate(radii), j in 1:nangle
            φ = 2π * (j - (isodd(i) ? 0.5 : 0.0)) / nangle
            p = focus + (scale * ρ * sp.a * cos(φ)) * e1 + (scale * ρ * sp.b * sin(φ)) * e2
            f(p, d, share * wj / (nr * nangle))
        end
    end
    return
end

"""
    ablator_plasma(times, Tr, beams_at; radius, thickness, wall_radius, kwargs...) -> AblatorPlasma
    ablator_plasma(history::NamedTuple, beams_at; kwargs...) -> AblatorPlasma

Compute the plasma that a capsule ablates into the hohlraum, for
[`AblatorAbsorption`](@ref). `Tr` is the radiation temperature (eV) at the capsule at
`times` (ns), or a [`drive_history`](@ref) result supplies both. `beams_at(t)` returns the
beams at time `t`, whose `inner` groups heat the plasma.

[`rocket_implosion`](@ref) supplies the ablated mass and front radius. The ablated material
then expands into the fill gas in five independent radial sectors between the waist and the
hohlraum axis, each with one-dimensional Lagrangian hydrodynamics. Every sector ends at the
cylindrical surface of the wall plasma, which moves inward from `wall_radius` at
`wall_speed`, so the material stagnates near the waist and expands freely toward the laser
entrance holes. The inner beams are traced through the plasma with refraction and heat it by
inverse bremsstrahlung, and electrons conduct the heat with a flux limit. The temperature
does not fall below the radiation temperature.

Keywords:

- `radius` and `thickness`: outer radius and thickness of the ablator (mm);
- `wall_radius`: initial inner radius of the hohlraum wall at the waist (mm);
- `density` (`3.5` mg/mm³), `charge` (`6.0`), and `mass_number` (`12.0`): ablator material,
  with defaults for fully ionized high-density carbon;
- `fuel_mass` (`0.0` mg): fuel mass inside the ablator;
- `fill` (`0.3` mg/cm³): helium density;
- `wall_speed` (`0.13` mm/ns) and `wall_delay` (`0.25` ns): speed of the wall plasma at the
  waist and its start after the first time;
- `flux_limit` (`0.15`): conducted heat flux limit, as a fraction of ``n_e T_e v_{th}``;
- `inner` (`(:inner23, :inner30)`): beam groups that heat the plasma;
- `lpi` (`nothing`): laser–plasma model applied to the beams before the plasma, such as
  cross-beam transfer and [`BubbleAbsorption`](@ref);
- `rocket` (`RocketModel()`): ablation-rate calibration;
- `save` (`0.1` ns): interval between snapshots;
- `zones` (`(360, 90)`): ablator and fill-gas zones per sector, and `step` (`0.04` mm): ray
  step.

The defaults are *engineering* values for a gold hohlraum with an HDC capsule. The ablation
rate is fitted to radiation-hydrodynamic simulations of N240210 by Weber et al.,
arXiv:2612.00400 (2026). `flux_limit = 0.15` is the value that Izumi et al., Phys. Plasmas
28, 022706 (2021), infer for the ablator plasma. `wall_speed` places the contact between
the ablated material and the wall plasma near the 2.1 mm radius that they measure at
5.4 ns. No parameter is fitted to a measured implosion shape. The model excludes the axial
flow between sectors, mixing at the contact, and the reduction of the absorption by strong
laser fields.

The result depends on the drive and on the reference beams. Recompute it for a different
pulse, capsule, or wall radius, and reuse it for small changes of the pointing.
"""
Base.@nospecializeinfer function ablator_plasma(times::AbstractVector{<:Real}, Tr::AbstractVector{<:Real},
                                                @nospecialize(beams_at); radius::Real, thickness::Real, wall_radius::Real,
                                                density::Real = 3.5, charge::Real = 6.0, mass_number::Real = 12.0,
                                                fuel_mass::Real = 0.0, fill::Real = 0.3,
                                                wall_speed::Real = 0.13, wall_delay::Real = 0.25,
                                                flux_limit::Real = 0.15, inner = (:inner23, :inner30),
                                                @nospecialize(lpi = nothing), rocket::RocketModel = RocketModel(),
                                                save::Real = 0.1, zones::Tuple{Integer,Integer} = (360, 90),
                                                step::Real = 0.04)
    0 < thickness < radius < wall_radius ||
        throw(ArgumentError("the capsule and hohlraum must satisfy 0 < thickness < radius < wall_radius"))
    density > 0 && charge > 0 && mass_number > 0 && fill > 0 && flux_limit > 0 ||
        throw(ArgumentError("density, charge, mass_number, fill, and flux_limit must be positive"))
    wall_speed >= 0 || throw(ArgumentError("wall_speed must not be negative"))
    save > 0 && step > 0 && minimum(zones) >= 5 ||
        throw(ArgumentError("save and step must be positive, with at least 5 zones of each kind"))
    ts, Ts = collect(Float64, times), collect(Float64, Tr)
    ts[end] - ts[1] >= save || throw(ArgumentError("times must span at least one interval of save"))
    mass = 4π / 3 * (radius^3 - (radius - thickness)^3) * density + fuel_mass
    implosion = rocket_implosion(ts, Ts; radius, mass, fuel_mass, model = rocket)
    wall = let t0 = ts[1] + wall_delay, v = Float64(wall_speed), R0 = Float64(wall_radius)
        t -> R0 - v * max(0.0, t - t0)
    end
    wall(ts[end]) > radius || throw(ArgumentError("the wall plasma reaches the capsule before the last time"))
    groups = Symbol[_sym(inner)...]
    lit(t) = Beam{Float64}[_value_beam(b) for b in apply_lpi(lpi, beams_at(t), t) if b.group in groups && ForwardDiff.value(b.power) > 0]
    setup = (; radius = Float64(radius), thickness = Float64(thickness), density = Float64(density), charge = Float64(charge),
             mass_number = Float64(mass_number), fill = Float64(fill), flux_limit = Float64(flux_limit))
    return _ablator_plasma(ts, Ts, implosion, wall, lit, setup, Float64(save), Int.(zones), Float64(step))
end

ablator_plasma(h::NamedTuple, beams_at; kwargs...) = ablator_plasma(h.t, h.Tr, beams_at; kwargs...)

Base.@nospecializeinfer function _ablator_plasma(ts, Ts, implosion, wall, @nospecialize(lit), setup, save, zones, step)
    (; radius, density) = setup
    x = collect(0.3radius:0.025:1.5wall(ts[1]))
    μ = _ABLATOR_MU
    nr, nμ = length(x), length(μ)
    Trad = t -> _interp(ts, Ts, t)
    front = t -> _interp(implosion.time, implosion.radius, t)
    ablated = t -> _interp(implosion.time, implosion.ablated, t)
    outer(j) = let s = sqrt(1 - μ[j]^2), most = x[end]
        t -> min(wall(t) / s, most)
    end
    sectors = [_AblatorSector(radius, setup.thickness, density, setup.charge, setup.mass_number, setup.fill,
                              outer(j)(ts[1]), Trad(ts[1]), zones...) for j in 1:nμ]
    nc_cc = _critical_density(0.351)
    g = _AblatorSlice(x[1], x[2] - x[1], μ[2] - μ[1], zeros(nr, nμ), zeros(nr, nμ))
    Te = zeros(nr, nμ)
    flux = zeros(nr, nμ)
    nt = floor(Int, (ts[end] - ts[1]) / save + 1e-9)
    ne, rate, temp = zeros(nr, nμ, nt), zeros(nr, nμ, nt), zeros(nr, nμ, nt)
    contact = zeros(nt)
    per = max(1, ceil(Int, save / 0.02 - 1e-9))              # laser updates per snapshot
    t = ts[1]
    for k in 1:nt
        for l in 1:per
            _ablator_heating!(sectors, g, flux, lit(t)::Vector{Beam{Float64}}, wall(t), step)
            t1 = ts[1] + save * (k - 1 + l / per)
            for (j, s) in enumerate(sectors)
                _advance!(s, t, t1, front, ablated, Trad, outer(j), density, setup.flux_limit)
                _update_rates!(s, nc_cc)
                _to_grid!(view(g.ne, :, j), x, s, s.ne; most = 2.0)
                _to_grid!(view(g.rate, :, j), x, s, s.rate)
            end
            _slice_gradients!(g)
            t = t1
        end
        for (j, s) in enumerate(sectors)
            _to_grid!(view(Te, :, j), x, s, s.T)
        end
        ne[:, :, k], rate[:, :, k], temp[:, :, k] = g.ne, g.rate, Te
        contact[k] = sectors[1].r[sectors[1].nc+1]
    end
    time = [ts[1] + save * k for k in 1:nt]
    return AblatorPlasma(time, x, copy(μ), ne, rate, temp, front.(time), contact, wall.(time), implosion)
end

# Computes the absorbed power in every zone of the sectors for the beams `beams`.
function _ablator_heating!(sectors, g::_AblatorSlice, flux, beams::Vector{Beam{Float64}}, R::Float64, step::Float64)
    fill!(flux, 0.0)
    for b in beams
        _spot_rays(b, 2, 6, 1) do p, d, w
            _trace_ablator(g, p, d, R, 1.0, step; flux, P = w * b.power)
            return
        end
    end
    for (j, s) in enumerate(sectors), i in s.i0:length(s.T)
        k = clamp(round(Int, (0.5 * (s.r[i] + s.r[i+1]) - g.r0) / g.dr) + 1, 1, size(flux, 1))
        r = g.r0 + (k - 1) * g.dr
        cell = 4π / 3 * ((r + g.dr / 2)^3 - (r - g.dr / 2)^3) * _ABLATOR_FRACTION[j]
        s.heat[i] = s.rate[i] * flux[k, j] / cell * s.vol[i]
    end
    return
end

"""
    AblatorAbsorption(plasma::AblatorPlasma; inner = (:inner23, :inner30), multiplier = 1.0,
                      shift = true, nr = 4, nangle = 12, ncone = 5)

Absorption and refraction of the inner beams in the plasma ablated from the capsule (a
[`LaserPlasmaModel`](@ref)). [`ablator_plasma`](@ref) computes `plasma`. Rays of the
best-focus spot along `ncone` f-cone directions are traced through the plasma by cold-plasma
geometric optics, ``n^2 = 1 - n_e/n_c``, until they reach the wall plasma. Each ray loses
power by inverse bremsstrahlung at the rate of Kruer, *The Physics of Laser Plasma
Interactions*, ch. 5.

Every beam of the `inner` groups loses the absorbed fraction of its power. Low-Z plasma
converts little of the absorbed energy to x rays, so the model removes this power from the
hohlraum drive. With `shift = true`, the aim also moves along the hohlraum axis by the
displacement of the mean arrival height of the light. This displacement includes the
refraction away from the capsule and the stronger absorption of the light that passes close
to it. [`ablator_fractions`](@ref) returns both quantities for each beam.

Place the model after the models of the entrance hole and the wall bubble, as in
`lpi = (cbet, bubble, AblatorAbsorption(plasma))`. The absorption of a beam depends on its
pointing, because a beam aimed closer to the waist passes closer to the capsule.

Use the model to compare capsules of different sizes in one hohlraum. For the seven
gas-filled capsules of Izumi et al., Phys. Plasmas 28, 022706 (2021), it reduces the rms error
of the hot-spot ``P_2`` from 13 to 4 µm relative to the bubble model without it. The computed
shift for the 1.18 times larger capsule is −33 µm, against −26 µm measured and −8 µm without
the model.

Do not use the model for an absolute ``P_2`` or to compare hohlraums of different sizes. In
the larger hohlraum of N221204, the bubble and ablator plasma together absorb too much inner
power. The mean flux ``P_2`` with the weight of [`displacement_kernel`](@ref) is then about 6% of
``P_0`` above the value that the gas-filled capsules require for a round hot spot, against 3%
without the model. The model is therefore not part of any default.

`multiplier` scales the optical depth. *Derived*, with a suggested range of 0.7 to 1.4 for a
[`ModelEnsemble`](@ref). The range is an engineering estimate for the uncertainties of the
ablation rate, wall motion, flux limit, ionization, and Coulomb logarithm, and for the
reduction of the absorption by strong laser fields. The keywords `nr` and `nangle` are the numbers of radii and angles
of the rays in the spot. `multiplier` and the beams accept ForwardDiff dual numbers
([`remake`](@ref)).
"""
struct AblatorAbsorption{S<:Real} <: LaserPlasmaModel
    plasma::AblatorPlasma
    inner::Vector{Symbol}
    multiplier::S
    shift::Bool
    nr::Int
    nangle::Int
    ncone::Int
end

function AblatorAbsorption(plasma::AblatorPlasma; inner = (:inner23, :inner30), multiplier::Real = 1.0,
                           shift::Bool = true, nr::Integer = 4, nangle::Integer = 12, ncone::Integer = 5)
    ForwardDiff.value(multiplier) >= 0 || throw(ArgumentError("multiplier must not be negative"))
    min(nr, nangle, ncone) >= 1 || throw(ArgumentError("nr, nangle, and ncone must be at least 1"))
    m = float(multiplier)
    return AblatorAbsorption{typeof(m)}(plasma, Symbol[_sym(inner)...], m, shift, nr, nangle, ncone)
end

"""
    remake(m::AblatorAbsorption; plasma, inner, multiplier, shift, nr, nangle, ncone) -> AblatorAbsorption

Return a copy of `m` with the given keywords replaced.
"""
remake(m::AblatorAbsorption; plasma = m.plasma, inner = m.inner, multiplier = m.multiplier, shift = m.shift,
       nr = m.nr, nangle = m.nangle, ncone = m.ncone) =
    AblatorAbsorption(plasma; inner, multiplier, shift, nr, nangle, ncone)

Base.show(io::IO, m::AblatorAbsorption) =
    print(io, "AblatorAbsorption(", m.plasma, ", multiplier = ", ForwardDiff.value(m.multiplier), ")")

# Returns the density and absorption rate of the plasma and its wall radius at time `t`,
# interpolated between the snapshots.
function _ablator_slice(p::AblatorPlasma, t::Real)
    k = clamp(searchsortedlast(p.time, t), 1, max(1, length(p.time) - 1))
    k1 = min(k + 1, length(p.time))
    w = k1 == k ? 0.0 : clamp((t - p.time[k]) / (p.time[k1] - p.time[k]), 0.0, 1.0)
    mixed(f) = (1 - w) .* view(f, :, :, k) .+ w .* view(f, :, :, k1)
    return _AblatorSlice(p.r[1], p.r[2] - p.r[1], p.mu[2] - p.mu[1], mixed(p.ne), mixed(p.rate)),
           (1 - w) * p.wall[k] + w * p.wall[k1]
end

"""
    ablator_fractions(m::AblatorAbsorption, beams, t) -> NamedTuple

Effect of the ablator plasma on `beams` at time `t` (ns). Returns `(; absorbed, shift)` with
one entry per beam: the absorbed power fraction, and the axial displacement (mm) of the mean
height at which the transmitted light reaches the wall. Both are zero for beams outside the
`inner` groups of `m`.
"""
function ablator_fractions(m::AblatorAbsorption, beams::AbstractVector{Beam{S}}, t::Real) where {S<:Real}
    T = promote_type(S, typeof(m.multiplier))
    g, R = _ablator_slice(m.plasma, Float64(ForwardDiff.value(t)))
    absorbed, shift = zeros(T, length(beams)), zeros(T, length(beams))
    _ablator_beams!(absorbed, shift, m, g, R, beams)
    return (; absorbed, shift)
end
ablator_fractions(m::AblatorAbsorption, beams::AbstractVector{<:Beam}, t::Real) =
    ablator_fractions(m, _common_type(beams), t)

function _ablator_beams!(absorbed::Vector{T}, shift, m, g, R, beams) where {T}
    Threads.@threads for i in eachindex(beams)
        beams[i].group in m.inner || continue
        absorbed[i], shift[i] = _ablator_beam(m, g, R, beams[i], T)
    end
    return
end

# A dual beam without partials in its geometry is traced on its values, because the result
# does not depend on the beam power.
function _ablator_beam(m, g, R, b::Beam{D}, ::Type{T}) where {D<:ForwardDiff.Dual{<:Any,Float64},T}
    _no_partials(b.aim..., b.defocus, b.spot.a, b.spot.b) || return _ablator_rays(m, g, R, b, T)
    return _ablator_rays(m, g, R, _value_beam(b), T)
end
_ablator_beam(m, g, R, b::Beam, ::Type{T}) where {T} = _ablator_rays(m, g, R, b, T)

function _ablator_rays(m, g, R, b::Beam, ::Type{T}) where {T}
    acc = Ref((zero(T), zero(T), zero(T), zero(T)))       # Σw, ΣwT, ΣwTz, Σwz₀ over the traced rays
    _spot_rays(b, m.nr, m.nangle, m.ncone) do p, d, w
        ray = _trace_ablator(g, p, d, R, m.multiplier, 0.04)
        ray === nothing && return
        # Names separate from the sums below, which the closure would otherwise share
        tr, z, z0 = ray
        a = acc[]
        acc[] = (a[1] + w, a[2] + w * tr, a[3] + w * tr * z, a[4] + w * z0)
        return
    end
    s, st, sz, s0 = acc[]
    ForwardDiff.value(s) > 0 || return zero(T), zero(T)
    Δ = m.shift && ForwardDiff.value(st) > 1e-6 ? sz / st - s0 / s : zero(T)
    return s - st, Δ
end

function apply_lpi(m::AblatorAbsorption, beams::AbstractVector{<:Beam}, time = 0.0)
    f = ablator_fractions(m, beams, time)
    return [b.group in m.inner ?
            remake(b; power = b.power * (1 - f.absorbed[i]),
                   aim = SVector(b.aim[1], b.aim[2], b.aim[3] + f.shift[i])) : b
            for (i, b) in enumerate(beams)] |> _common_type
end
