# Frames and placement

A [`Frame`](@ref) is a rigid frame in the chamber, defined by a rotation whose columns
are its axes and by its origin. [`to_chamber`](@ref) maps local coordinates to the
chamber, and [`to_frame`](@ref) maps chamber coordinates back to the frame.
[`compose`](@ref) places one frame in another, and `inv` inverts a frame.
[`coords_of`](@ref) and [`point_of`](@ref) convert between chamber points and Cartesian,
cylindrical, or spherical coordinates in a frame. These closed-form constructors build
frames:

- [`euler_rotation`](@ref) and [`euler_frame`](@ref), from VisRad's polar, azimuthal,
  and rotation angles.
- [`port_frame`](@ref), along the axis of a port.
- [`foil_frame`](@ref), the frame in which [`backlighter_foil`](@ref) places its foil.
- [`component_frame`](@ref), a frame for a part of a scripted target, centered on its
  [`part_centroid`](@ref).

[`FrameDef`](@ref) places a named frame in a parent frame by an offset and three angles.
[`resolve_frames`](@ref) resolves a set of these definitions depth first, starting from
base frames such as target chamber center. The [`PlacementStep`](@ref)s of a definition
then move the frame relative to other frames, in order and each in closed form.
Relations ([`Coincident`](@ref), [`OnAxis`](@ref), [`Concentric`](@ref),
[`Distance`](@ref), [`Facing`](@ref), [`Parallel`](@ref), [`Roll`](@ref)) fix degrees of
freedom, and relative moves ([`Offset`](@ref), [`Rotate`](@ref)) fix none.

A relation that undoes an earlier one is an error that names both steps.
[`placement_report`](@ref) lists the degrees of freedom that each step fixes, the
redundant steps, the degrees of freedom that remain free, and the residuals left by
relative moves. The steps run in sequence, without a simultaneous solver. Every relation
has a closed form, so the result is deterministic and an error names a single step.

[`FramePointing`](@ref) parameterizes beam aims as local coordinates `(u, v, w)` in a
frame per beam, together with the non-aim fields of [`GroupPointing`](@ref). It can
optimize the beams of a backlighter across the foil face, for example, or point the
cones of a hohlraum in the frames of their entrance holes, where one local aim gives
mirrored chamber aims. It works with [`Scenario`](@ref), [`subset`](@ref), and
[`optimize_pointing`](@ref).

[`placement_sweep`](@ref) steps a design through a sequence of placements, such as a
foil moved along its line of sight together with its beams. At each step, it checks
beam clearance, line-of-sight obstruction, and beam capture, and it can re-optimize the
pointing from a warm start. [`SweepResult`](@ref) contains one [`SweepRow`](@ref) per
step, and [`write_sweep_csv`](@ref) writes the rows to a CSV file. The
[Backlighter placement sweep](@ref) tutorial runs the whole sequence.

```@autodocs
Modules = [Briareus]
Pages = ["src/frames.jl", "src/placement.jl", "src/frame_pointing.jl", "src/sweep.jl"]
Private = false
```
