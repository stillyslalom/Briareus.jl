# This file defines placement steps, which are relations to other frames (coincident, on
# an axis, concentric, at a distance, facing, parallel, rolled) and relative moves. The
# steps are applied in order to a frame after its offset and rotation. The file also
# reports the degrees of freedom that each step fixes and conflicts between steps.

"""
    PlacementStep

A step of the placement of a frame (the `steps` of a [`FrameDef`](@ref)), applied in
order after the offset and rotation of the frame in its parent. Relations fix degrees
of freedom: [`Coincident`](@ref), [`OnAxis`](@ref), [`Concentric`](@ref),
[`Distance`](@ref), [`Facing`](@ref), [`Parallel`](@ref) and [`Roll`](@ref) with a
reference direction. Relative moves do not fix any: [`Offset`](@ref), [`Rotate`](@ref)
and [`Roll`](@ref) without a reference direction. Each step has a closed form, and a
rotation turns the frame about its origin. Frames named by steps (`ref`) are resolved
first, so a frame follows them as it follows its parent. [`placement_report`](@ref)
gives the degrees of freedom that each step fixes.
"""
PlacementStep

# Unit vector of an axis given as :x, :y, :z or a 3-vector (local coordinates).
function _step_axis(axis)
    axis = _sym(axis)
    axis === :x && return Vec3(1, 0, 0)
    axis === :y && return Vec3(0, 1, 0)
    axis === :z && return Vec3(0, 0, 1)
    axis isa Symbol && throw(ArgumentError("axis must be :x, :y, :z or a 3-vector, not :$axis"))
    v = Vec3(axis...)
    n = norm(v)
    n > 0 && isfinite(n) || throw(ArgumentError("an axis must be a nonzero vector"))
    return v / n
end

"""
    Coincident(ref; point = (0, 0, 0))

Move the origin of the frame onto the local `point` of the frame `ref` (mm). Fixes the
three translations.
"""
struct Coincident <: PlacementStep
    ref::Symbol
    point::Vec3
end
Coincident(ref::Symbol; point = (0.0, 0.0, 0.0)) = Coincident(ref, Vec3(point...))
Coincident(ref::AbstractString; kwargs...) = Coincident(Symbol(ref); kwargs...)

"""
    OnAxis(ref; axis = :z, distance = nothing)

Move the origin of the frame onto the line through the origin of `ref` along its `axis`
(`:x`, `:y`, `:z` or a vector in the coordinates of `ref`). With `distance` (mm), the
origin moves to that signed distance from the origin of `ref` along the axis, which
fixes the three translations. Without it, the origin moves to the nearest point of the
line, which fixes the two translations across it.
"""
struct OnAxis <: PlacementStep
    ref::Symbol
    axis::Vec3
    distance::Union{Nothing,Float64}
end
OnAxis(ref::Symbol; axis = :z, distance = nothing) =
    OnAxis(ref, _step_axis(axis), distance === nothing ? nothing : Float64(distance))
OnAxis(ref::AbstractString; kwargs...) = OnAxis(Symbol(ref); kwargs...)

"""
    Concentric(ref; axis = :z, flip = false)

Turn the frame by the smallest rotation so that its `z` axis lies along the `axis` of
`ref` (against it with `flip`), and move its origin onto that axis line at the nearest
point. Fixes the two translations and two rotations across the axis. The position
along the axis and the roll about it stay free.
"""
struct Concentric <: PlacementStep
    ref::Symbol
    axis::Vec3
    flip::Bool
end
Concentric(ref::Symbol; axis = :z, flip::Bool = false) = Concentric(ref, _step_axis(axis), flip)
Concentric(ref::AbstractString; kwargs...) = Concentric(Symbol(ref); kwargs...)

"""
    Distance(ref, distance; point = (0, 0, 0))

Move the origin of the frame along the line from the local `point` of `ref` through the
origin, to `distance` (mm, ≥ 0) from the point. Fixes the translation along that line.
An origin at the point is an `ArgumentError`, since the line is then undefined.
"""
struct Distance <: PlacementStep
    ref::Symbol
    distance::Float64
    point::Vec3
end
function Distance(ref::Symbol, distance::Real; point = (0.0, 0.0, 0.0))
    distance >= 0 || throw(ArgumentError("a distance must not be negative"))
    return Distance(ref, Float64(distance), Vec3(point...))
end
Distance(ref::AbstractString, distance::Real; kwargs...) = Distance(Symbol(ref), distance; kwargs...)

"""
    Facing(ref; point = (0, 0, 0), side = :front)

Turn the frame by the smallest rotation so that its `z` axis points at the local `point`
of `ref` (`side = :front`) or away from it (`side = :back`). Fixes the two rotations
across that direction, and the roll about it stays free. A point at the origin of the
frame is an `ArgumentError`.
"""
struct Facing <: PlacementStep
    ref::Symbol
    point::Vec3
    side::Symbol
end
function Facing(ref::Symbol; point = (0.0, 0.0, 0.0), side::_Name = :front)
    side = _sym(side)
    side in (:front, :back) || throw(ArgumentError("side must be :front or :back"))
    return Facing(ref, Vec3(point...), side)
end
Facing(ref::AbstractString; kwargs...) = Facing(Symbol(ref); kwargs...)

"""
    Parallel(ref; axis = :z, flip = false)

Turn the frame by the smallest rotation so that its `z` axis is parallel to the `axis` of
`ref` (antiparallel with `flip`). Fixes the two rotations across the axis.
"""
struct Parallel <: PlacementStep
    ref::Symbol
    axis::Vec3
    flip::Bool
end
Parallel(ref::Symbol; axis = :z, flip::Bool = false) = Parallel(ref, _step_axis(axis), flip)
Parallel(ref::AbstractString; kwargs...) = Parallel(Symbol(ref); kwargs...)

"""
    Roll(angle; from = nothing)

Turn the frame about its `z` axis. With `from` (a frame name for its `x` axis, or
`(name, axis)`), the `x` axis of the frame is set to `angle` degrees from the projection
of that direction across `z`, turning toward `y`, which fixes the roll. A direction
along `z` has no projection and is an `ArgumentError`. Without `from`, the frame turns
by `angle` from the current roll, a relative move.
"""
struct Roll <: PlacementStep
    angle::Float64
    ref::Union{Nothing,Symbol}
    axis::Vec3
end
function Roll(angle::Real; from = nothing)
    from === nothing && return Roll(Float64(angle), nothing, Vec3(1, 0, 0))
    from isa _Name && return Roll(Float64(angle), _sym(from), Vec3(1, 0, 0))
    return Roll(Float64(angle), Symbol(from[1]), _step_axis(from[2]))
end

"""
    Offset(dx, dy, dz; frame = nothing)

Move the frame by `(dx, dy, dz)` (mm) along its axes, or along the axes of the frame
named `frame`. This is a relative move and does not fix a degree of freedom.
"""
struct Offset <: PlacementStep
    delta::Vec3
    ref::Union{Nothing,Symbol}
end
Offset(dx::Real, dy::Real, dz::Real; frame::Union{Nothing,_Name} = nothing) =
    Offset(Vec3(dx, dy, dz), _sym(frame))

"""
    Rotate(axis, angle)

Turn the frame by `angle` degrees (right-handed) about its `axis` (`:x`, `:y`, `:z`
or a vector in its coordinates) through its origin. This is a relative move and does not
fix a degree of freedom.
"""
struct Rotate <: PlacementStep
    axis::Vec3
    angle::Float64
end
Rotate(axis, angle::Real) = Rotate(_step_axis(axis), Float64(angle))

_step_refs(s::PlacementStep) = s.ref === nothing ? () : (s.ref,)
_step_refs(::Rotate) = ()
_relative(::PlacementStep) = false
_relative(::Union{Offset,Rotate}) = true
_relative(s::Roll) = s.ref === nothing

function _step_label(k, s::PlacementStep)
    refs = _step_refs(s)
    return "step $k ($(nameof(typeof(s)))" * (isempty(refs) ? "" : " $(only(refs))") * ")"
end

# Angle between two vectors (degrees).
_angle_between(a, b) = atand(norm(cross(a, b)), dot(a, b))

# Rotation by `angle` (rad) about the unit vector `k` (Rodrigues).
function _axis_rotation(k::Vec3, angle)
    K = SMatrix{3,3,Float64}(0, k[3], -k[2], -k[3], 0, k[1], k[2], -k[1], 0)
    return cos(angle) * SMatrix{3,3,Float64}(I) + sin(angle) * K + (1 - cos(angle)) * (k * k')
end

# Returns the frame turned about its origin by the smallest rotation that takes its z
# axis to the unit vector `t`. A z axis opposite to `t` turns by 180° about the x axis of
# the frame.
function _turn_z(f::Frame, t::Vec3)
    z = f.R[:, 3]
    c = cross(z, t)
    s, d = norm(c), dot(z, t)
    s <= 1e-15 && d > 0 && return f
    Q = s <= 1e-15 ? _axis_rotation(f.R[:, 1], π) : _axis_rotation(c / s, atan(s, d))
    return Frame(Q * f.R, f.origin)
end

_ref_axis(fr, ref::Symbol, axis::Vec3) = Vec3(to_chamber(fr[ref], axis; direction = true))
_ref_point(fr, ref::Symbol, p::Vec3) = Vec3(to_chamber(fr[ref], p))

const _AXES3 = (Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1))
_across(a::Vec3) = port_basis(a)

# Each step returns the new frame, the chamber directions of the translations that it
# fixes and the axes of the rotations that it fixes.
function _place(s::Coincident, f::Frame, fr)
    return Frame(f.R, _ref_point(fr, s.ref, s.point)), _AXES3, ()
end

function _place(s::OnAxis, f::Frame, fr)
    p0, a = fr[s.ref].origin, _ref_axis(fr, s.ref, s.axis)
    s.distance === nothing || return Frame(f.R, p0 + s.distance * a), _AXES3, ()
    return Frame(f.R, p0 + dot(f.origin - p0, a) * a), _across(a), ()
end

function _place(s::Concentric, f::Frame, fr)
    p0, a = fr[s.ref].origin, _ref_axis(fr, s.ref, s.axis)
    g = _turn_z(f, s.flip ? -a : a)
    return Frame(g.R, p0 + dot(g.origin - p0, a) * a), _across(a), _across(a)
end

function _place(s::Distance, f::Frame, fr)
    q = _ref_point(fr, s.ref, s.point)
    r = f.origin - q
    n = norm(r)
    n > 1e-12 * max(1.0, norm(q)) ||
        throw(ArgumentError("the origin is at the point, so the line to it is undefined"))
    u = r / n
    return Frame(f.R, q + s.distance * u), (u,), ()
end

function _place(s::Facing, f::Frame, fr)
    t = _ref_point(fr, s.ref, s.point) - f.origin
    n = norm(t)
    n > 1e-12 * max(1.0, norm(f.origin)) ||
        throw(ArgumentError("the point is at the frame's origin, so it has no direction"))
    t = s.side === :front ? t / n : -t / n
    return _turn_z(f, t), (), _across(t)
end

function _place(s::Parallel, f::Frame, fr)
    a = _ref_axis(fr, s.ref, s.axis)
    a = s.flip ? -a : a
    return _turn_z(f, a), (), _across(a)
end

function _place(s::Roll, f::Frame, fr)
    z = f.R[:, 3]
    s.ref === nothing &&
        return Frame(_axis_rotation(z, deg2rad(s.angle)) * f.R, f.origin), (), ()
    e = _roll_x(s, z, fr)
    x = cosd(s.angle) * e + sind(s.angle) * cross(z, e)
    return Frame(hcat(x, cross(z, x), z), f.origin), (), (z,)
end

function _roll_x(s::Roll, z::Vec3, fr)
    r = _ref_axis(fr, s.ref, s.axis)
    p = r - dot(r, z) * z
    norm(p) > 1e-9 || throw(ArgumentError("the reference direction lies along the frame's z axis"))
    return normalize(p)
end

function _place(s::Offset, f::Frame, fr)
    R = s.ref === nothing ? f.R : fr[s.ref].R
    return Frame(f.R, f.origin + R * s.delta), (), ()
end

_place(s::Rotate, f::Frame, fr) =
    Frame(_axis_rotation(f.R * s.axis, deg2rad(s.angle)) * f.R, f.origin), (), ()

# Returns how far the frame is from satisfying a step, as (mm, degrees). It is zero for
# relative moves.
_residual(::PlacementStep, f::Frame, fr) = (0.0, 0.0)
_residual(s::Coincident, f::Frame, fr) = (norm(f.origin - _ref_point(fr, s.ref, s.point)), 0.0)
function _residual(s::OnAxis, f::Frame, fr)
    p0, a = fr[s.ref].origin, _ref_axis(fr, s.ref, s.axis)
    s.distance === nothing && return (norm(cross(f.origin - p0, a)), 0.0)
    return (norm(f.origin - (p0 + s.distance * a)), 0.0)
end
function _residual(s::Concentric, f::Frame, fr)
    p0, a = fr[s.ref].origin, _ref_axis(fr, s.ref, s.axis)
    return (norm(cross(f.origin - p0, a)), _angle_between(f.R[:, 3], s.flip ? -a : a))
end
_residual(s::Distance, f::Frame, fr) =
    (abs(norm(f.origin - _ref_point(fr, s.ref, s.point)) - s.distance), 0.0)
function _residual(s::Facing, f::Frame, fr)
    t = _ref_point(fr, s.ref, s.point) - f.origin
    return (0.0, _angle_between(f.R[:, 3], s.side === :front ? t : -t))
end
function _residual(s::Parallel, f::Frame, fr)
    a = _ref_axis(fr, s.ref, s.axis)
    return (0.0, _angle_between(f.R[:, 3], s.flip ? -a : a))
end
function _residual(s::Roll, f::Frame, fr)
    s.ref === nothing && return (0.0, 0.0)
    z = f.R[:, 3]
    e = _roll_x(s, z, fr)
    return (0.0, _angle_between(f.R[:, 1], cosd(s.angle) * e + sind(s.angle) * cross(z, e)))
end

# Tolerances on the residual of a step (mm, degrees), for a satisfied step and for one
# disturbed by a later step.
const _PLACE_TOL = (1e-9, 1e-7)

# Adds the directions `vs` to the orthonormal basis `B` and returns the number added.
function _extend!(B::Vector{Vec3}, vs)
    n = 0
    for v in vs
        w = v - sum((dot(v, b) * b for b in B); init = zero(Vec3))
        norm(w) > 1e-9 || continue
        push!(B, normalize(w))
        n += 1
    end
    return n
end

# Returns an orthonormal basis of the directions not in the orthonormal basis `B`.
function _complement(B::Vector{Vec3})
    C = copy(B)
    _extend!(C, _AXES3)
    return C[length(B)+1:end]
end

"""
    PlacementReport

The degrees of freedom that the placement steps of a frame fix
([`placement_report`](@ref)). Fields:

- `frame`: the name of the frame;
- `steps`;
- `fixed`: per step, the translations and rotations that it fixes and no earlier step
  fixed, as `(translations, rotations)`;
- `redundant`: indices of relations that fix nothing new;
- `free_translation` and `free_rotation`: orthonormal chamber directions and rotation
  axes that no step fixes. They keep the values of the offset and rotation of the frame;
- `residuals`: per step, how far the final frame is from it, as `(mm, degrees)`. The
  residual is zero for a relation that no later relative move disturbs, and for every
  relative move.

The rotations that a step fixes are counted at the orientation of the frame after the
step. They are the axes across a `z` axis set by [`Facing`](@ref), [`Parallel`](@ref) or
[`Concentric`](@ref), and that `z` axis for [`Roll`](@ref).
"""
struct PlacementReport
    frame::Symbol
    steps::Vector{PlacementStep}
    fixed::Vector{NTuple{2,Int}}
    redundant::Vector{Int}
    free_translation::Vector{Vec3}
    free_rotation::Vector{Vec3}
    residuals::Vector{NTuple{2,Float64}}
end

function Base.show(io::IO, r::PlacementReport)
    nt, nr = length(r.free_translation), length(r.free_rotation)
    print(io, "PlacementReport(", r.frame, ": ", length(r.steps), " steps, free: ", nt,
          " translation", nt == 1 ? "" : "s", ", ", nr, " rotation", nr == 1 ? "" : "s")
    isempty(r.redundant) || print(io, "; redundant: ", join(r.redundant, ", "))
    print(io, ")")
end

# Applies `steps` in order to the frame `f` of the frame `name` and returns the placed
# frame and its report. A relation that disturbs an earlier one, raising its residual
# past the tolerance, is an `ArgumentError` that names both steps and the size of the
# change.
function _apply_steps(name::Symbol, f::Frame, steps::AbstractVector{<:PlacementStep}, fr)
    T, Rb = Vec3[], Vec3[]
    fixed, redundant = NTuple{2,Int}[], Int[]
    res = NTuple{2,Float64}[]
    for (k, s) in enumerate(steps)
        g, tf, rf = try
            _place(s, f, fr)
        catch err
            err isa ArgumentError || rethrow()
            throw(ArgumentError("frame $name, $(_step_label(k, s)): $(err.msg)"))
        end
        now = [_residual(steps[j], g, fr) for j in 1:k-1]
        if !_relative(s)
            for j in 1:k-1
                _relative(steps[j]) && continue
                dmm, ddeg = now[j] .- res[j]
                (dmm > _PLACE_TOL[1] || ddeg > _PLACE_TOL[2]) || continue
                what = dmm > _PLACE_TOL[1] ? @sprintf("moves it by %.4g mm", dmm) :
                       @sprintf("turns it by %.4g°", ddeg)
                throw(ArgumentError("frame $name: $(_step_label(k, s)) conflicts with " *
                                    "$(_step_label(j, steps[j])) ($what); placement steps apply in order"))
            end
        end
        nt, nr = _extend!(T, tf), _extend!(Rb, rf)
        push!(fixed, (nt, nr))
        !_relative(s) && nt + nr == 0 && push!(redundant, k)
        res = push!(now, _residual(s, g, fr))
        f = g
    end
    return f, PlacementReport(name, collect(PlacementStep, steps), fixed, redundant,
                              _complement(T), _complement(Rb), res)
end

"""
    placement_report(defs, base = Dict(:tcc => CHAMBER)) -> Dict{Symbol,PlacementReport}

A [`PlacementReport`](@ref) for every definition in `defs`, as in
[`resolve_frames`](@ref), which raises the same errors. The report contains the degrees of
freedom that each placement step fixes. It also contains the redundant steps, free
degrees of freedom, and residuals.
"""
placement_report(defs, base::AbstractDict = Dict(:tcc => CHAMBER)) = last(_resolve_frames(defs, base))
