# This file defines `Material` and the material presets.

"""
    Material(name; albedo = 0.0, conversion = 0.0, emission_exponent = 1.0)

Surface properties for the radiation model. `albedo` (a number or `AlbedoModel`) is the
x-ray re-emission fraction; `conversion` (a number or a [`Conversion`](@ref)) is the
fraction of absorbed laser power re-emitted as x-rays.

`emission_exponent` is the exponent `β` in the angular distribution of the converted
x-rays. The power per steradian at an angle `θ` from the surface normal is proportional to
`cos(θ)^β`. The default 1 is a Lambertian surface, and 0 is emission of equal power in all
outward directions, as from an optically thin plasma. X-rays from planar gold targets at
351 nm and 3 × 10¹⁴ W/cm² are neither isotropic nor Lambertian (Shang et al.,
OSTI 1243037), but that paper does not state the fitted exponent. No published value was
found for hohlraum conditions, and the default is therefore an assumption.

A [`RadiationModel`](@ref) applies the exponent to the first flight of the converted
x-rays and conserves their energy. Re-emission by the albedo is Lambertian. An exponent
other than 1 adds a dense matrix with a column per element of the material, and the target
is therefore limited to `Briareus.LARGE_MODEL[]` elements. Synthetic images and Dante
signals use the Lambertian radiance of the total radiosity for every exponent.
"""
struct Material
    name::Symbol
    albedo::AlbedoModel
    conversion::Union{Float64,Conversion}
    emission_exponent::Float64
    function Material(name, albedo, conversion, emission_exponent = 1.0)
        0 <= emission_exponent < Inf ||
            throw(ArgumentError("emission_exponent must be finite and not negative, got $emission_exponent"))
        return new(_sym(name), albedo, conversion isa Conversion ? conversion : Float64(conversion),
                   Float64(emission_exponent))
    end
end

Material(name::Symbol; albedo = 0.0, conversion = 0.0, emission_exponent = 1.0) =
    Material(name, albedo isa AlbedoModel ? albedo : ConstantAlbedo(albedo), conversion, emission_exponent)
Material(name::AbstractString; kwargs...) = Material(Symbol(name); kwargs...)

albedo(m::Material, t = 0.0) = albedo(m.albedo, t)

"""
    gold(; albedo = 0.8, conversion = 0.9, emission_exponent = 1.0)

Gold hohlraum wall for static solves. Its laser-to-x-ray `conversion` is a constant 0.9
whatever the `albedo`. Both defaults are the inputs of a published static VisRad model of
a NIF hohlraum (Young et al., PoP 27, 082702 (2020)). The conversion lies within the
0.85–0.95 published for NIF hohlraums near peak power (Olson et al., PoP 19, 053301
(2012); Swadling et al., PoP 32, 052707 (2025)). It is above the 0.68–0.85 of 1 ns Nova
and Omega hohlraums (Lindl et al., PoP 11, 339 (2004), Sec. IV), which
`gold(conversion = 0.75)` suits. For a drive history
on NIF, use [`nif_gold`](@ref), whose albedo and conversion follow the drive. For a
directly irradiated foil, use [`foil_material`](@ref). `emission_exponent` is the angular
exponent of the converted x-rays (see [`Material`](@ref)).
"""
gold(; albedo = 0.8, conversion = 0.9, emission_exponent = 1.0) =
    Material(:Au; albedo, conversion, emission_exponent)
"""
    uranium(; albedo = du_wall_loss(), conversion = 0.9, emission_exponent = 1.0)

Au-lined depleted-uranium hohlraum wall: [`du_wall_loss`](@ref)`()` and the constant
conversion 0.9 of [`gold`](@ref) (the conversion happens in the gold liner). For a
drive history on NIF use [`nif_uranium`](@ref).
"""
uranium(; albedo = du_wall_loss(), conversion = 0.9, emission_exponent = 1.0) =
    Material(:DU; albedo, conversion, emission_exponent)
"""
    nif_gold(; albedo = WallLossAlbedo(), conversion = nif_conversion(), emission_exponent = 1.0)

The gold wall of a NIF drive history: Lindl's Marshak wall loss, evaluated by
[`drive_history`](@ref) at the temperature history of each element, and the rising
[`nif_conversion`](@ref)`()`, `0.7 t^0.12 ≤ 0.95` with `t` the time since the pulse
start (at `solve`'s default `time = 0` it is 0.53, so a static solve needs
[`gold`](@ref)).
"""
nif_gold(; albedo = WallLossAlbedo(), conversion = nif_conversion(), emission_exponent = 1.0) =
    Material(:Au; albedo, conversion, emission_exponent)
"""
    nif_uranium(; albedo = du_wall_loss(), conversion = nif_conversion(), emission_exponent = 1.0)

The Au-lined depleted-uranium wall used in NIF drive histories such as HYBRID-E. It
combines [`du_wall_loss`](@ref)`()` with the rising [`nif_conversion`](@ref)`()` of the
gold liner.
"""
nif_uranium(; albedo = du_wall_loss(), conversion = nif_conversion(), emission_exponent = 1.0) =
    Material(:DU; albedo, conversion, emission_exponent)
"""
    ablator(; albedo = 0.3, conversion = 0.3) -> Material
    ablator(material; albedo = ..., conversion = 0.3) -> Material

Capsule ablator material for static solves and hohlraum baselines. The zero-argument form
uses Young et al.'s static NIF ablator albedo `0.3` (Phys. Plasmas 27, 082702 (2020)) and
an engineering default laser-to-x-ray conversion `0.3`.

Named ablator presets select the low-albedo simulation scaling
``\\alpha_c \\approx 2 / \\sum (Z + 1)`` of O. L. Landen et al., Phys. Plasmas 31, 062712
(2024):

- `:HDC` (or `:C`): high-density carbon, `albedo = 2 / 7` (``\\approx 0.286``);
- `:CH`: glow-discharge polymer plastic, `albedo = 2 / 9` (``\\approx 0.222``), enabling
  calibration against pre-HDC CH NIF campaigns.

Keyword arguments override the preset albedo or conversion. Because no published 3ω
broadband conversion measurement exists for capsule ablators, `ablator` stays outside
[`material_library`](@ref). For time-dependent implosions, wrap the ablator albedo in
[`CapsuleAlbedo`](@ref) with a [`RadiusSchedule`](@ref).
"""
ablator(; albedo = 0.3, conversion = 0.3) = Material(:ablator; albedo, conversion)

function ablator(material::Symbol; albedo = nothing, conversion = 0.3)
    if material === :HDC || material === :C
        α = albedo === nothing ? 2 / 7 : albedo
        return Material(:HDC; albedo = α, conversion)
    elseif material === :CH
        α = albedo === nothing ? 2 / 9 : albedo
        return Material(:CH; albedo = α, conversion)
    end
    throw(ArgumentError("unknown ablator preset $(repr(material)); expected :HDC, :C, or :CH"))
end
ablator(material::AbstractString; kwargs...) = ablator(Symbol(material); kwargs...)
"Perfect absorber that emits nothing."
const BLACK = Material(:black; albedo = 0.0, conversion = 0.0)
