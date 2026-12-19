# This file provides soft x-ray optical constants: Henke atomic scattering factors (f1,
# f2), photoabsorption of elements and compounds from 10 eV to 30 keV, and
# grazing-incidence mirror reflectivity. The Dante channel responses (`dante.jl`) use
# them, and so does `mass_attenuation` below 3 keV or for materials outside the NIST table.
#
# The data files `data/henke/<element>.nff` are copied verbatim from the CXRO database at
# https://henke.lbl.gov/optical_constants/sf/ (fetched 2026-10-24). The tables are those of
# B. L. Henke, E. M. Gullikson and J. C. Davis, "X-ray interactions: photoabsorption,
# scattering, transmission, and reflection at E = 50–30000 eV, Z = 1–92", At. Data Nucl.
# Data Tables 54, 181 (1993). CXRO later updated Mg, Si and Be, and took Cr from Delmotte
# et al., J. Appl. Phys. 124, 035107, 2018. The columns are E (eV), f1 and f2, with
# f1 = -9999 where it is not tabulated. B, F, Ca, Sc, Mn, Ge, Y and Mo were fetched
# 2026-10-29, with their line endings made LF.

const _HENKE_ELEMENTS = (:H, :B, :Be, :C, :N, :O, :F, :Mg, :Al, :Si, :Cl, :Ca, :Sc, :Ti, :V, :Cr,
                         :Mn, :Fe, :Co, :Ni, :Cu, :Zn, :Ge, :Y, :Mo, :Ag, :Au)
# standard atomic weights (g/mol)
const _ATOMIC_WEIGHT = Dict(:H => 1.008, :Be => 9.0122, :C => 12.011, :N => 14.007, :O => 15.999,
                            :Mg => 24.305, :Al => 26.982, :Si => 28.085, :Cl => 35.45, :Ti => 47.867,
                            :V => 50.942, :Cr => 51.996, :Fe => 55.845, :Co => 58.933, :Ni => 58.693,
                            :Cu => 63.546, :Zn => 65.38, :Ag => 107.87, :Au => 196.97, :B => 10.81,
                            :F => 18.998, :Ca => 40.078, :Sc => 44.956, :Mn => 54.938, :Ge => 72.630,
                            :Y => 88.906, :Mo => 95.95)
# Each compound lists its atoms per formula unit and the density (g/cm³) used for
# filters. The densities marked *assumed* are typical values; they were not measured on
# the Dante parts.
const _COMPOUNDS = Dict{Symbol,Tuple{Vector{Pair{Symbol,Int}},Float64}}(
    :CH => ([:C => 1, :H => 1], 1.05),                          # polystyrene, assumed
    :polystyrene => ([:C => 1, :H => 1], 1.05),
    :lexan => ([:C => 16, :H => 14, :O => 3], 1.20),            # polycarbonate
    :parylene => ([:C => 8, :H => 8], 1.11),                    # parylene N, assumed
    :parylene_c => ([:C => 8, :H => 7, :Cl => 1], 1.289),
    :saran => ([:C => 2, :H => 2, :Cl => 2], 1.70),             # PVDC, assumed (1.63–1.78)
    :polyimide => ([:C => 22, :H => 10, :N => 2, :O => 5], 1.42),
    :kapton => ([:C => 22, :H => 10, :N => 2, :O => 5], 1.42),
    :mylar => ([:C => 10, :H => 8, :O => 4], 1.38),
    :polyethylene => ([:C => 2, :H => 4], 0.93),
    :SiO2 => ([:Si => 1, :O => 2], 2.2),                        # fused silica
    :CaF2 => ([:Ca => 1, :F => 2], 3.18),
    :B4C => ([:B => 4, :C => 1], 2.52))                         # bulk; coating density not public
# Densities of the elements (g/cm³), for filters, mirrors and the bulk of the XRD
# cathodes. The last six are handbook values, with C as graphite (*assumed*).
const _ELEMENT_DENSITY = Dict(:Be => 1.848, :Al => 2.699, :Ti => 4.54, :Fe => 7.874, :Cu => 8.96,
                              :Mo => 10.22, :Ta => 16.65, :Mg => 1.738, :Si => 2.329, :V => 6.11,
                              :Cr => 7.19, :Co => 8.90, :Ni => 8.908, :Zn => 7.134, :Ag => 10.49,
                              :Au => 19.32, :B => 2.34, :Sc => 2.985, :Mn => 7.3, :Ge => 5.323,
                              :Y => 4.472, :C => 2.2)

# The density of a material (g/cm³): that of a compound of `_COMPOUNDS`, or of an element.
# `NaN` for a material without a tabulated density.
_density(mat::Symbol) = haskey(_COMPOUNDS, mat) ? _COMPOUNDS[mat][2] : get(_ELEMENT_DENSITY, mat, NaN)

const _HENKE_CACHE = Dict{Symbol,NTuple{3,Vector{Float64}}}()
const _HENKE_LOCK = ReentrantLock()

# Returns (E, f1, f2) of an element, read from its file once.
function _henke(el::Symbol)
    el in _HENKE_ELEMENTS || throw(ArgumentError("no Henke table for :$el"))
    lock(_HENKE_LOCK) do
        get!(_HENKE_CACHE, el) do
            E, f1, f2 = Float64[], Float64[], Float64[]
            for line in eachline(_datafile("henke", lowercase(String(el)) * ".nff"))
                w = split(line)
                length(w) == 3 || continue
                v = tryparse.(Float64, w)
                any(isnothing, v) && continue
                push!(E, v[1]); push!(f1, v[2]); push!(f2, v[3])
            end
            (E, f1, f2)
        end
    end
end

# Interpolates f2 log-log and f1 log-linear at E (eV, 10–30000).
function _henke_f(el::Symbol, E::Real)
    Et, f1, f2 = _henke(el)
    Et[1] <= E <= Et[end] || throw(ArgumentError("the Henke tables cover 10 eV – 30 keV"))
    i = clamp(searchsortedlast(Et, E), 1, length(Et) - 1)
    s = log(E / Et[i]) / log(Et[i+1] / Et[i])
    g2 = exp(log(f2[i]) + s * (log(f2[i+1]) - log(f2[i])))
    g1 = f1[i] == -9999 || f1[i+1] == -9999 ? NaN : f1[i] + s * (f1[i+1] - f1[i])
    return g1, g2
end

_composition(mat::Symbol) = haskey(_COMPOUNDS, mat) ? _COMPOUNDS[mat][1] :
                            mat in _HENKE_ELEMENTS ? [mat => 1] :
                            throw(ArgumentError("no composition for :$mat"))

const _R_E = 2.8179403262e-13        # classical electron radius (cm)
const _HC = 1.239841984e-4           # hc (eV cm)
const _N_A = 6.02214076e23

"""
    henke_mass_attenuation(material, E) -> cm²/g

Photoabsorption mass attenuation coefficient of an element (`:Al`, `:Cr`, …) or compound
(`:CH`, `:lexan`, `:parylene`, `:saran`, `:polyimide`, `:mylar`, `:SiO2`, …) at photon
energy `E` (**eV**, 10–30 000) from Henke's f₂:
μ/ρ = 2 ``r_e`` λ ``N_A`` Σ nᵢ f₂ᵢ / Σ nᵢ Aᵢ. The f₂ values come from the CXRO tables in
`data/henke/`. Scattering is not included; it is < 1% of μ below ~10 keV for the filter
materials used here. Absorption edges are tabulated as point pairs 0.2 eV apart, so they
stay sharp under log–log interpolation.
"""
function henke_mass_attenuation(mat::Symbol, E::Real)
    comp = _composition(mat)
    λ = _HC / E
    s = sum(n * _henke_f(el, E)[2] for (el, n) in comp)
    M = sum(n * _ATOMIC_WEIGHT[el] for (el, n) in comp)
    return 2 * _R_E * λ * _N_A * s / M
end
henke_mass_attenuation(mat::AbstractString, E::Real) = henke_mass_attenuation(Symbol(mat), E)

"""
    mirror_reflectivity(material, angle, E; roughness = 0, density = nothing) -> Float64

Specular reflectivity of a thick, flat `material` mirror (an element or compound, e.g.
`:SiO2`) at grazing `angle` (degrees from the surface) and photon energy `E` (eV), for
unpolarized light. The reflectivity is the mean of the s and p Fresnel reflectivities,
with the refractive index n = 1 − δ − iβ from Henke's f₁, f₂ (`data/henke/`). For an rms
`roughness` σ (nm), a Névot–Croce factor exp(−2 ``k_{z0} k_{z1}`` σ²) multiplies the
amplitudes. `density` (g/cm³) defaults
to the tabulated density of the material (`SiO2` 2.2).
"""
function mirror_reflectivity(mat::Symbol, angle::Real, E::Real; roughness::Real = 0.0,
                             density = nothing)
    comp = _composition(mat)
    ρ = density === nothing ? _density(mat) : Float64(density)
    isnan(ρ) && throw(ArgumentError("no tabulated density for :$mat; give `density`"))
    λ = _HC / E                                           # cm
    M = sum(n * _ATOMIC_WEIGHT[el] for (el, n) in comp)
    N = ρ * _N_A / M                                      # formula units per cm³
    f = sum(n * complex(_henke_f(el, E)...) for (el, n) in comp)
    isnan(real(f)) && throw(ArgumentError("f1 is not tabulated at $E eV"))
    χ = _R_E * λ^2 * N * f / π                            # 2(δ + iβ)
    ε = 1 - conj(χ)                                       # n² ≈ 1 − 2δ + 2iβ (e^{−iωt})
    θ = deg2rad(angle)
    kz0 = sin(θ)
    kz1 = sqrt(ε - cos(θ)^2)                              # principal branch: Im ≥ 0, decaying
    k = 2π / λ
    nc = exp(-2 * k^2 * kz0 * kz1 * (1e-7 * roughness)^2)
    rs = (kz0 - kz1) / (kz0 + kz1) * nc
    rp = (ε * kz0 - kz1) / (ε * kz0 + kz1) * nc
    return (abs2(rs) + abs2(rp)) / 2
end
mirror_reflectivity(mat::AbstractString, angle::Real, E::Real; kwargs...) =
    mirror_reflectivity(Symbol(mat), angle, E; kwargs...)

# ---- tabulated curves ------------------------------------------------------------------

"""
    TabulatedCurve(E, values; extrapolate = :hold, file = "")
    TabulatedCurve(file; extrapolate = :hold)

A measured curve, interpolated linearly in its abscissa `E` (increasing). Curves against
photon energy (eV) include filter transmissions, mirror reflectivities, detector
sensitivities (V/GW) and the responses of whole channels (V/GW); curves against time (ns)
include area histories ([`DanteView`](@ref)). Outside the table, the end values are held
(`extrapolate = :hold`, for factors and histories), or the curve is zero (`:zero`, for a
whole response). The file form loads a CSV file with a header line and two columns, the
abscissa and the value.

Linear interpolation is kept for every kind of curve. Henke's constants themselves are
interpolated log-log (`henke_mass_attenuation`). A transmission tabulated from them and
read back log-log, or as a power law in the attenuation, is not more accurate where an
absorption edge falls between two points, and that case dominates the error of a channel
response. On the filters of 17 of the 18 Dante 1 channels tabulated at 167 points per
decade, the worst Planck-weighted response error is 4% read linearly and 9% read
log-log. Log-log is far better only on smooth, steep curves, such as the 250 µm Al filter
of channel 16 (44% read linearly against 0.3% read log-log). Tabulate a curve at the
edge energies.
"""
struct TabulatedCurve
    E::Vector{Float64}
    v::Vector{Float64}
    extrapolate::Symbol
    file::String
    function TabulatedCurve(E::AbstractVector{<:Real}, v::AbstractVector{<:Real};
                            extrapolate::_Name = :hold, file::AbstractString = "")
        extrapolate = _sym(extrapolate)
        length(E) == length(v) || throw(ArgumentError("one value per energy"))
        length(E) >= 2 || throw(ArgumentError("a curve needs at least two points"))
        all(>(0), diff(E)) || throw(ArgumentError("energies must increase"))
        extrapolate in (:hold, :zero) || throw(ArgumentError("extrapolate must be :hold or :zero"))
        all(isfinite, v) || throw(ArgumentError("values must be finite"))
        return new(Float64.(E), Float64.(v), extrapolate, String(file))
    end
end

function TabulatedCurve(file::AbstractString; extrapolate::_Name = :hold)
    h, rows, lines = _read_csv(file)
    length(h) >= 2 || throw(ArgumentError("$file: two columns (energy eV, value) expected"))
    E = [_csv_number(r[1], file, l, h[1]) for (r, l) in zip(rows, lines)]
    v = [_csv_number(r[2], file, l, h[2]) for (r, l) in zip(rows, lines)]
    return TabulatedCurve(E, v; extrapolate, file)
end

function (c::TabulatedCurve)(E::Real)
    E < c.E[1] && return c.extrapolate === :zero ? 0.0 : c.v[1]
    E > c.E[end] && return c.extrapolate === :zero ? 0.0 : c.v[end]
    i = min(searchsortedlast(c.E, E), length(c.E) - 1)
    return c.v[i] + (E - c.E[i]) / (c.E[i+1] - c.E[i]) * (c.v[i+1] - c.v[i])
end

Base.show(io::IO, c::TabulatedCurve) =
    print(io, "TabulatedCurve(", length(c.E), " points, ", c.E[1], "–", c.E[end], " eV",
          isempty(c.file) ? "" : ", " * basename(c.file), ")")
