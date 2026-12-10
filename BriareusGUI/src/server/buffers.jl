# This file encodes a scene layer as a single binary buffer for the session server's HTTP
# endpoint. The arrays travel as raw little-endian numbers, so a client views them as typed
# arrays without parsing.

"The four bytes that start an encoded scene layer."
const LAYER_MAGIC = b"BRL1"

# The unit normal of each triangle corner. Without faces, the three corners of a triangle
# share its normal. With faces, a corner has the area-weighted mean of the normals of the
# triangles that meet there.
function _corner_normals(positions::Vector{ScenePoint}, faces::Vector{NTuple{3,Int32}})
    normals = Vector{ScenePoint}(undef, length(positions))
    if isempty(faces)
        @inbounds for t in 1:(length(positions) ÷ 3)
            n = _unit(_face_normal(positions[3t-2], positions[3t-1], positions[3t]))
            normals[3t-2] = normals[3t-1] = normals[3t] = n
        end
        fill!(view(normals, (3 * (length(positions) ÷ 3) + 1):length(positions)), (0f0, 0f0, 0f0))
        return normals
    end
    fill!(normals, (0f0, 0f0, 0f0))
    @inbounds for (i, j, k) in faces
        n = _face_normal(positions[i], positions[j], positions[k])
        normals[i] = normals[i] .+ n
        normals[j] = normals[j] .+ n
        normals[k] = normals[k] .+ n
    end
    map!(_unit, normals, normals)
    return normals
end

function _face_normal(a::ScenePoint, b::ScenePoint, c::ScenePoint)
    u, v = b .- a, c .- a
    return (u[2] * v[3] - u[3] * v[2], u[3] * v[1] - u[1] * v[3], u[1] * v[2] - u[2] * v[1])
end

function _unit(n::ScenePoint)
    len = sqrt(n[1]^2 + n[2]^2 + n[3]^2)
    return len > 0 ? n ./ len : n
end

# Append the numbers of `values` to `data` and return the array's descriptor. `size` is the
# count of numbers per item, and each array starts at a multiple of four bytes.
function _append_array!(data::IOBuffer, values::AbstractVector, dtype::String, size::Int)
    offset = position(data)
    write(data, values)
    foreach(_ -> write(data, 0x00), 1:(-position(data) & 3))
    return Dict{String,Any}("dtype" => dtype, "offset" => offset, "length" => length(values), "size" => size)
end

_array_field(data, v::AbstractVector{<:Union{ScenePoint,SceneColor}}) =
    _append_array!(data, v, "float32", fieldcount(eltype(v)))
_array_field(data, v::AbstractVector{Float32}) = _append_array!(data, v, "float32", 1)
_array_field(data, v::AbstractVector{<:AbstractFloat}) = _append_array!(data, convert(Vector{Float32}, v), "float32", 1)
_array_field(data, v::AbstractVector{Int32}) = _append_array!(data, v, "int32", 1)
_array_field(data, v::AbstractVector{UInt8}) = _append_array!(data, v, "uint8", 1)
_array_field(data, v::AbstractVector{<:Integer}) = _append_array!(data, convert(Vector{Int32}, v), "int32", 1)

# Return the descriptor of one layer field, or `nothing` for a field that only the picking
# functions use: the target, cut region, and beam paths.
function _layer_field(data::IOBuffer, x::SceneTriangles)
    faces = NTuple{3,Int32}[f .- Int32(1) for f in x.faces]
    return Dict{String,Any}("kind" => "triangles", "positions" => _array_field(data, x.positions),
                            "normals" => _array_field(data, _corner_normals(x.positions, x.faces)),
                            "faces" => _append_array!(data, faces, "int32", 3),
                            "colors" => _array_field(data, x.colors))
end
_layer_field(data::IOBuffer, x::SceneSegments) =
    Dict{String,Any}("kind" => "segments", "positions" => _array_field(data, x.positions),
                     "colors" => _array_field(data, x.colors))
_layer_field(data::IOBuffer, x::ScenePoints) =
    Dict{String,Any}("kind" => "points", "positions" => _array_field(data, x.positions),
                     "colors" => _array_field(data, x.colors))
_layer_field(data::IOBuffer, x::SceneLabels) =
    Dict{String,Any}("kind" => "labels", "positions" => _array_field(data, x.positions), "texts" => x.texts)
_layer_field(data::IOBuffer, x::AbstractVector{<:Union{Real,ScenePoint,SceneColor}}) =
    merge!(Dict{String,Any}("kind" => "array"), _array_field(data, x))
_layer_field(::IOBuffer, x::Union{AbstractString,Symbol,Real,Nothing}) =
    Dict{String,Any}("kind" => "value", "value" => json_ready(x))
_layer_field(::IOBuffer, x::Union{Tuple{Vararg{Real}},AbstractVector{<:Union{AbstractString,Symbol}}}) =
    Dict{String,Any}("kind" => "value", "value" => json_ready(x))
_layer_field(::IOBuffer, x) = nothing

"""
    encode_layer(name::Symbol, revision::Integer, data::NamedTuple) -> Vector{UInt8}

Encode the content of a scene layer as a single buffer for a client's typed arrays.

The buffer starts with [`LAYER_MAGIC`](@ref) and the header's byte count as a
little-endian `UInt32`. The header follows as JSON, padded with spaces so that the data
starts at a multiple of four bytes. The header has the members `layer`, `revision`, and
`fields`, with one entry per layer field:

- `triangles`, `segments`, `points`, and `labels` entries describe scene primitives.
  Each member is an array descriptor, except the `texts` of labels.
- `array` entries are array descriptors for vectors of numbers, points, or colors.
- `value` entries contain numbers, texts, or short lists in `value`.

An array descriptor has `dtype` (`float32`, `int32`, or `uint8`), `offset` (bytes from the
data start), `length` (items), and `size` (numbers per item). Numbers are little-endian.
Triangles carry one unit normal per position. `faces` count positions from 0, and every
other index array counts from 1, with 0 where no item applies. The buffer omits the
fields that only the picking functions use.
"""
function encode_layer(name::Symbol, revision::Integer, layer::NamedTuple)
    data = IOBuffer()
    fields = Dict{String,Any}()
    for (key, x) in pairs(layer)
        d = _layer_field(data, x)
        d === nothing || (fields[String(key)] = d)
    end
    header = JSON.json(Dict{String,Any}("layer" => String(name), "revision" => Int(revision), "fields" => fields))
    header *= " "^(-(8 + ncodeunits(header)) & 3)
    out = IOBuffer(; sizehint = 8 + ncodeunits(header) + position(data))
    write(out, LAYER_MAGIC, htol(UInt32(ncodeunits(header))), header)
    write(out, take!(data))
    return take!(out)
end

"""
    layer_buffer(layers::SceneLayers, name::Symbol) -> Vector{UInt8}

Encode layer `name` of `layers` at its current revision ([`encode_layer`](@ref)).
"""
layer_buffer(layers::SceneLayers, name::Symbol) =
    encode_layer(name, layer_revision(layers, name), scene_layer(layers, name))
