# This file builds the drive handed to a capsule-only hydrodynamics run, as in LLNL's
# two-step method. See the ROADMAP item on coupling Briareus to CompactLES, and
# reference/litreview/hydro_coupling.md §(c).

"""
    CapsuleDrive

The radiation drive on the capsule over time, for a capsule-only hydrodynamics run.
LLNL's two-step method runs an integrated hohlraum step first and then drives
capsule-only runs with its capsule flux (Clark et al., PoP 26, 050601, 2019; Masse et
al., PoP 26, 2019). Build one with [`capsule_drive`](@ref). Fields:

- `time` — uniform time grid (ns)
- `Tr` — radiation temperature of the capsule-averaged incident flux (eV),
  `radiation_temperature(flux)`
- `flux` — capsule-averaged incident flux `a₀` (TW/mm²; ×1e14 → W/cm²)
- `modes` — `(lmax+1) × nt` Legendre ratios `aₗ/a₀` (row `l+1`, so row 1 is 1), of
  the incident flux `F(θ,t) = a₀(t) Σₗ (aₗ/a₀)(t) Pₗ(cos θ)`, `θ` from the hohlraum axis
  (+z) about the capsule center. **`P2 > 0` is pole-hot** (Masse 2019's convention).
- `absorbed` — x-ray power absorbed by the capsule (TW), as in `energy_balance`
  (`NaN` where the history does not record it)
- `radius` — the radius (mm) of the sphere the flux was evaluated on (the capsule mesh),
  the initial one for a shrinking mesh (that of the reference target of the keyframes)
- `area` — the area of the observed elements (mm²)
- `provenance` — `Dict{Symbol,Any}`: code, version, git commit, the source times of
  the history, observed components, capsule material, mesh size, and whatever the caller
  adds
- `ylm` — `nothing` (axisymmetric), or the drive with every `m`: the `(lmax+1)² × nt`
  ratios `bₗₘ` (rows in [`mode_index`](@ref) order, so row 1 is 1) of
  `F(θ,φ,t) = a₀(t) Σₗₘ bₗₘ(t) Ŷₗₘ(θ,φ)`, where `Ŷₗₘ` are the real Schmidt
  semi-normalized harmonics, `Ŷₗ₀ = Pₗ(cos θ)` and
  `Ŷₗ,±ₘ = √(2(l−m)!/(l+m)!) Pₗᵐ(cos θ) (cos mφ, sin mφ)` for `m > 0`, without the
  Condon–Shortley phase, `φ` from +x toward +y (Switchyard 1 on NIF). That is the
  normalization of `modes`: the `m = 0` rows *are* `modes` (`bₗ₀ = aₗ/a₀`), and
  `√(Σₘ bₗₘ²)` is `mode_amplitude`, the rotation-invariant `|aₗ/a₀|` of degree `l`.
  From the orthonormal coefficients `cₗₘ` of `ylm_moments` (or
  `drive_history(...; ylm = true)`), `bₗₘ = √((2l+1)/4π) cₗₘ / a₀`.

- `sphere_radius` — the radius (mm) of the sphere the flux was evaluated on at each time:
  `radius` throughout for a fixed capsule mesh, and the shrinking radius for a history on
  a [`moving_hohlraum`](@ref)`(...; capsule_shrink)`, which the constructor takes as a
  keyword (default `radius` throughout), as it takes the three M-band fields (default
  `nothing`)
- `mband_flux`, `mband_modes`, `mband_ylm` — `nothing`, or the M-band: the
  capsule-averaged flux above the lower M-band edge of the history's model (TW/mm²) and
  its ratios, in the layout and normalization of `flux`, `modes` and `ylm`. The flux
  below the edge (the thermal band) is `flux − mband_flux`, with moments
  `flux .* modes − mband_flux .* mband_modes`.

With a fixed capsule mesh, the angular structure is that of the flux on the initial
capsule radius. Applying it at a moving ablation front far inside that radius changes the
geometric smoothing. A history on a shrinking capsule mesh records the structure on the
shrinking sphere instead, and `sphere_radius` gives that sphere.
"""
struct CapsuleDrive
    time::Vector{Float64}
    Tr::Vector{Float64}
    flux::Vector{Float64}
    modes::Matrix{Float64}
    absorbed::Vector{Float64}
    radius::Float64
    area::Float64
    provenance::Dict{Symbol,Any}
    ylm::Union{Nothing,Matrix{Float64}}
    sphere_radius::Vector{Float64}
    mband_flux::Union{Nothing,Vector{Float64}}
    mband_modes::Union{Nothing,Matrix{Float64}}
    mband_ylm::Union{Nothing,Matrix{Float64}}
    function CapsuleDrive(time, Tr, flux, modes, absorbed, radius, area, provenance,
                          ylm = nothing; sphere_radius = nothing, mband_flux = nothing,
                          mband_modes = nothing, mband_ylm = nothing)
        nt = length(time)
        (length(Tr) == nt && length(flux) == nt && length(absorbed) == nt && size(modes, 2) == nt) ||
            throw(ArgumentError("time, Tr, flux, absorbed and the columns of modes differ in length"))
        size(modes, 1) >= 1 || throw(ArgumentError("modes needs at least the l = 0 row"))
        issorted(time) || throw(ArgumentError("times must be sorted"))
        radius > 0 || throw(ArgumentError("radius must be positive"))
        L = size(modes, 1) - 1
        _check_ylm(ylm, modes, L, nt, "ylm", "modes")
        rs = sphere_radius === nothing ? fill(Float64(radius), nt) : collect(Float64, sphere_radius)
        length(rs) == nt && all(>(0), rs) ||
            throw(ArgumentError("sphere_radius needs a positive radius per time"))
        if mband_flux === nothing
            mband_modes === nothing && mband_ylm === nothing ||
                throw(ArgumentError("mband_modes and mband_ylm need mband_flux"))
        else
            mband_modes === nothing && throw(ArgumentError("mband_flux needs mband_modes"))
            length(mband_flux) == nt && size(mband_modes) == size(modes) ||
                throw(ArgumentError("mband_flux and mband_modes must match flux and modes in size"))
            _check_ylm(mband_ylm, mband_modes, L, nt, "mband_ylm", "mband_modes")
        end
        f64(x) = x === nothing ? nothing : x isa AbstractMatrix ? Matrix{Float64}(x) : collect(Float64, x)
        new(collect(Float64, time), collect(Float64, Tr), collect(Float64, flux),
            Matrix{Float64}(modes), collect(Float64, absorbed), Float64(radius),
            Float64(area), Dict{Symbol,Any}(provenance), f64(ylm), rs, f64(mband_flux),
            f64(mband_modes), f64(mband_ylm))
    end
end

# Checks that a Y_lm field matches its Legendre ratios: (lmax+1)² rows, and the m = 0 rows
# equal to the ratios.
function _check_ylm(ylm, modes, L, nt, name, mname)
    ylm === nothing && return nothing
    size(ylm) == ((L + 1)^2, nt) ||
        throw(ArgumentError("$name must be (lmax+1)² × nt = $((L + 1)^2) × $nt, as $mname"))
    all(l -> view(ylm, mode_index(l, 0), :) == view(modes, l + 1, :), 0:L) ||
        throw(ArgumentError("the m = 0 rows of $name must equal $mname (bₗ₀ = aₗ/a₀)"))
    return nothing
end

"Returns the highest Legendre order stored in a `CapsuleDrive`."
_lmax(d::CapsuleDrive) = size(d.modes, 1) - 1

function Base.show(io::IO, d::CapsuleDrive)
    print(io, "CapsuleDrive(", length(d.time), " times on [", first(d.time), ", ", last(d.time),
          "] ns, lmax = ", _lmax(d), d.ylm === nothing ? "" : " (all m)",
          d.mband_flux === nothing ? "" : ", M-band", ", R = ", d.radius,
          d.sphere_radius[end] == d.radius ? "" : " → $(round(d.sphere_radius[end]; digits = 3))",
          " mm, peak Tr = ", round(maximum(d.Tr); digits = 1), " eV)")
end

"""
    (d::CapsuleDrive)(t) -> (; Tr, flux, modes, ylm, sphere_radius, mband_flux, mband_modes, mband_ylm)

The drive at time `t` (ns), linear in the moments `aₗ` (and `a₀ bₗₘ`, and those of the
M-band) between grid times and held at the end values outside them, and the radius of
the observed sphere, linear in time. `ylm` is `nothing` for an axisymmetric drive and the
`mband_` fields are `nothing` without an M-band.
"""
function (d::CapsuleDrive)(t::Real)
    flux, modes = _drive_ratios(d.time, d.flux, d.modes, t)
    ylm = d.ylm === nothing ? nothing : last(_drive_ratios(d.time, d.flux, d.ylm, t))
    mf, mm = d.mband_flux === nothing ? (nothing, nothing) : _drive_ratios(d.time, d.mband_flux, d.mband_modes, t)
    my = d.mband_ylm === nothing ? nothing : last(_drive_ratios(d.time, d.mband_flux, d.mband_ylm, t))
    return (; Tr = radiation_temperature(flux), flux, modes, ylm, sphere_radius = _interp(d.time, d.sphere_radius, t),
            mband_flux = mf, mband_modes = mm, mband_ylm = my)
end

# Returns the flux and ratios at t, interpolating the moments a₀ × ratio.
function _drive_ratios(time, flux, R, t)
    a = [_interp(time, view(R, q, :) .* flux, t) for q in axes(R, 1)]
    f = _interp(time, flux, t)
    return f, f > 0 ? a ./ f : [1; zeros(length(a) - 1)]
end

"""
    capsule_drive(history, target; observe = :capsule, dt = 0.05, times = nothing,
                  lmax = size(history.moments, 1) - 1, radius = nothing,
                  ylm = history.ylm !== nothing, mband = history.mband_moments !== nothing,
                  provenance = (;)) -> CapsuleDrive

The capsule drive of a [`drive_history`](@ref) result for a capsule-only hydrodynamics
run. The drive is sampled on a uniform grid of spacing `≤ dt` ns that spans the solved
times of the history, or on the given `times`, which must lie within them. The default
`dt` is 50 ps. The Legendre moments `aₗ` are interpolated
linearly between the history steps and divided by the interpolated `a₀`. `flux` is `a₀`
and `Tr` its radiation temperature; at the history times both equal the `flux` and `Tr`
of the history exactly. Run `drive_history(...; lmax = 8)` for the moments through
`l = 8` that the hand-over requires; the `lmax` of `capsule_drive` may only truncate.

With `ylm`, the drive contains every `m` as well. `ylm` is the default when the harmonics
were recorded in the history with `drive_history(...; ylm = true)`. The orthonormal
coefficients `cₗₘ` of the history are interpolated linearly like `aₗ` and become the
Schmidt ratios `bₗₘ = √((2l+1)/4π) cₗₘ / a₀` of the `ylm` field. The `m = 0` rows of
that field are then set to `modes`, so the two agree exactly. The history integrates its
Legendre moments one sub-triangle level finer than its `Y_lm`, and the replaced rows
differ by less than 1e-3 of `a₀` on the coarse test hohlraum.

With `mband` (the default when the history recorded an M-band, `drive_history(...;
mband)`), the drive carries the flux above the lower M-band edge as well, from the
`mband_moments` (and with `ylm`, the `mband_ylm`) of the history, in the same form:
`mband_flux`, `mband_modes`, `mband_ylm`. The thermal band is the difference.

`target` is a `Target`, `RadiationModel` or `Keyframes`. The radius of the observed
sphere is taken from its `SphereSurface`. For `Keyframes` it is taken from the targets
built at the keyframe times, and when the sphere changes (a [`moving_hohlraum`](@ref)
with `capsule_shrink`), from the targets built at every history time, which are the
targets the history evaluated; `sphere_radius` then follows the shrinking sphere. A
`radius` (mm), a number or a function of time, overrides it, for example for a surface
other than a sphere. The observed area, and the capsule material and mesh recorded in
`provenance`, are taken from the target (the reference target of keyframes).
`observe` must name the components observed in the history. `provenance`, a NamedTuple
or Dict with entries such as the hohlraum, pulse and albedo model, is merged into the
recorded `provenance`.
"""
function capsule_drive(h::NamedTuple, target; observe = :capsule, dt::Real = 0.05,
                       times = nothing, lmax::Integer = size(h.moments, 1) - 1,
                       radius = nothing, ylm::Bool = get(h, :ylm, nothing) !== nothing,
                       mband::Bool = get(h, :mband_moments, nothing) !== nothing, provenance = (;))
    t = target isa RadiationModel ? target.target : target isa Keyframes ? target.reference : target
    t isa Target || throw(ArgumentError("target must be a Target, RadiationModel or Keyframes"))
    names = _sym(observe isa _Name ? (observe,) : Tuple(observe))
    elems = elements(t, names...)
    isempty(elems) && throw(ArgumentError("no elements in $(names)"))
    0 <= lmax <= size(h.moments, 1) - 1 ||
        throw(ArgumentError("the history carries moments through l = $(size(h.moments, 1) - 1); " *
                            "run drive_history(...; lmax = $lmax)"))
    th = h.time
    length(th) >= 2 || throw(ArgumentError("the history needs at least two times"))
    if times === nothing
        dt > 0 || throw(ArgumentError("dt must be positive"))
        n = max(ceil(Int, (th[end] - th[1]) / dt - 1e-9), 1)
        grid = collect(range(th[1], th[end]; length = n + 1))
    else
        grid = collect(Float64, times)
        issorted(grid) || throw(ArgumentError("times must be sorted"))
        (grid[1] >= th[1] - 1e-12 && grid[end] <= th[end] + 1e-12) ||
            throw(ArgumentError("times must lie within the history's [$(th[1]), $(th[end])] ns"))
    end
    nt = length(grid)
    C = nothing
    if ylm
        C = get(h, :ylm, nothing)
        C === nothing && throw(ArgumentError("the history has no Y_lm; run drive_history(...; ylm = true)"))
    end
    flux, modes, B = _drive_moments(th, h.moments, C, grid, lmax)
    mb = nothing
    if mband
        Mm = get(h, :mband_moments, nothing)
        Mm === nothing && throw(ArgumentError("the history has no M-band; run drive_history(...; mband)"))
        Cm = nothing
        if ylm
            Cm = get(h, :mband_ylm, nothing)
            Cm === nothing && throw(ArgumentError("the history has no M-band Y_lm; run drive_history(...; ylm = true)"))
        end
        mb = _drive_moments(th, Mm, Cm, grid, lmax)
    end
    absorbed = length(names) == 1 && haskey(h.absorbed, names[1]) ?
               [_interp(th, h.absorbed[names[1]], τ) for τ in grid] : fill(NaN, nt)
    R0, rs = _sphere_radii(radius, target, t, elems, th, grid)
    area = sum(t.elem_area[elems])
    prov = Dict{Symbol,Any}(
        :code => "Briareus", :version => string(pkgversion(@__MODULE__)), :git => _git_commit(),
        :quantity => "incident x-ray flux on the capsule (gray), Legendre about +z, P2 > 0 pole-hot" *
                     (B === nothing ? "" : "; ylm: Schmidt semi-normalized real Y_lm ratios, phi from +x") *
                     (mb === nothing ? "" : "; mband_*: the same for the flux above the M-band edge of the history's model"),
        :units => "time ns, Tr eV, flux TW/mm^2, absorbed TW, radius mm, area mm^2",
        :sphere => all(==(rs[1]), rs) ? "fixed" : "moving (sphere_radius per time)",
        :observe => collect(Symbol, names), :history_times => (th[1], th[end], length(th)),
        :interpolation => "linear in a_l between history steps",
        :capsule_material => string(element_material(t, elems[1]).albedo),
        :elements => length(elems), :target_elements => nelements(t),
        :components => [c.name for c in t.components])
    for (k, v) in pairs(provenance)
        prov[Symbol(k)] = v
    end
    return CapsuleDrive(grid, radiation_temperature.(flux), flux, modes, absorbed, R0, area, prov, B;
                        sphere_radius = rs, mband_flux = mb === nothing ? nothing : mb[1],
                        mband_modes = mb === nothing ? nothing : mb[2], mband_ylm = mb === nothing ? nothing : mb[3])
end

# Returns the flux a₀, the Legendre ratios aₗ/a₀ and, with the orthonormal coefficients C,
# the Schmidt ratios bₗₘ (m = 0 rows set to the Legendre ratios) of moments M on the grid.
function _drive_moments(th, M, C, grid, lmax)
    nt = length(grid)
    A = zeros(lmax + 1, nt)
    for l in 0:lmax, k in 1:nt
        A[l+1, k] = _interp(th, view(M, l + 1, :), grid[k])
    end
    flux = A[1, :]
    modes = A ./ reshape(map(x -> x > 0 ? x : Inf, flux), 1, :)
    modes[1, :] .= 1
    C === nothing && return flux, modes, nothing
    size(C, 1) >= (lmax + 1)^2 || throw(ArgumentError("the history's Y_lm stop below l = $lmax"))
    B = zeros((lmax + 1)^2, nt)
    for l in 0:lmax, m in -l:l
        q, s = mode_index(l, m), sqrt((2l + 1) / 4π)
        for k in 1:nt
            B[q, k] = m == 0 ? modes[l+1, k] :
                      flux[k] > 0 ? s * _interp(th, view(C, q, :), grid[k]) / flux[k] : 0.0
        end
    end
    return flux, modes, B
end

# Returns the radius of the observed sphere at each grid time: a given number or function
# of time, or the sphere of the target. For keyframes, the targets are built at the
# keyframe times; when the sphere moves, they are built at every history time (the history
# evaluates the target built at each of its times) and interpolated linearly.
function _sphere_radii(radius, target, t::Target, elems, th, grid)
    radius isa Real && return Float64(radius), fill(Float64(radius), length(grid))
    if radius !== nothing
        rs = [Float64(radius(τ)) for τ in grid]
        return rs[1], rs
    end
    R0 = _observed_radius(t, elems)
    target isa Keyframes || return R0, fill(R0, length(grid))
    all(τ -> _observed_radius(target.build(τ), elems) == R0, target.time) && return R0, fill(R0, length(grid))
    Rh = [_observed_radius(target.build(τ), elems) for τ in th]
    return R0, [_interp(th, Rh, τ) for τ in grid]
end

# Returns the radius of the sphere on which the observed elements lie.
function _observed_radius(t::Target, elems)
    s = t.components[t.elem_comp[elems[1]]].surface
    for e in elems
        se = t.components[t.elem_comp[e]].surface
        (se isa SphereSurface && se.radius == s.radius && se.center == s.center) ||
            throw(ArgumentError("the observed elements are not on one sphere; pass `radius`"))
    end
    return s.radius
end

# Returns the commit of the package checkout, with "-dirty" for uncommitted changes, or
# "unknown".
function _git_commit()
    dir = pkgdir(@__MODULE__)
    try
        sha = readchomp(pipeline(`git -C $dir rev-parse --short HEAD`; stderr = devnull))
        dirty = !isempty(readchomp(pipeline(`git -C $dir status --porcelain --untracked-files=no`;
                                            stderr = devnull)))
        return dirty ? sha * "-dirty" : sha
    catch
        return "unknown"
    end
end
