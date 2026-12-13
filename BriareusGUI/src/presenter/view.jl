# This file defines the presenter's interface to its consumer: the changes that the
# presenter reports, commands for the consumer's 3D view, and the command list.

"""
    Change(kind, key, value)

One change that a [`Presenter`](@ref) reports to its consumer.

- `:property`: the property `key` (a `String`) has the new `value`.
- `:rows`: the rows of the model `key` (a `Symbol`) changed, and `sh.rows[key]` contains
  the new rows.
- `:row`: the consumer must show row `value` of the model `key` again, because the
  presenter rejected an edit that the consumer still displays.

`domain` is the dirty domain whose refresh made the change (`DIRTY_DOMAINS`), or `:shell`
for a change outside the panel refreshes, such as the title, the status line, or a
command's request.
"""
struct Change
    kind::Symbol
    key::Union{String,Symbol}
    value::Any
    domain::Symbol
end
Change(kind::Symbol, key, value) = Change(kind, key, value, :shell)

"""
    view_command!(view, name::Symbol, args...; kwargs...)

Run the command `name` in the consumer's 3D view. A consumer adds a method for the type
of its view. The fallback method does nothing and returns `nothing`, so a presenter
without a view accepts every command.

| Command | Arguments | Effect |
|---|---|---|
| `:standard_view` | `name::Symbol` | Turn the camera to a standard view |
| `:fit_all` | | Fit the figure on the canvas: the target, or the map when the map is shown |
| `:fit_target` | | Fit the target in the 3D view |
| `:fit_selection` | | Fit the selected parts |
| `:look_from_port` | `θ, φ` | Look at the target from a port direction |
| `:look_from_sight` | `line; radius` | Look along a diagnostic line of sight |
| `:look_along_beam` | | Look along the selected beam |
| `:projection` | `ortho::Bool` | Switch between the orthographic and perspective projections |
| `:turntable` | `on::Bool` | Switch the turntable orbit on or off |
| `:show_sight` | `id` | Draw a diagnostic's view over the scene, and return the sight image |
| `:clear_sight` | | Remove the diagnostic's view |
| `:show_comparison` | `comparison` | Draw the differences from another design |
| `:clear_comparison` | | Remove the comparison |
| `:measure` | `on::Bool` | Start or end the measure tool, and clear its measurement |
| `:measure_parts` | | Draw the distance between the two selected parts after it was computed on request |
"""
view_command!(view, name::Symbol, args...; kwargs...) = nothing

"""
    view_measuring(view) -> Bool

Return whether the measure tool of the consumer's 3D view is active. The fallback method
returns `false` for a presenter without a view.
"""
view_measuring(view) = false

"""
    view_camera(view) -> Union{Nothing,NamedTuple}

Return the camera of the consumer's 3D view as `(; eye, lookat, up, ortho, turntable,
fov)`, with `fov` in degrees. The fallback method returns `nothing` for a presenter
without a view.
"""
view_camera(view) = nothing

"""
The commands that a consumer can run on a presenter, as function names. Each command is
a `br_*` function in this module. Run a command with [`with_presenter`](@ref), or with
[`use_presenter!`](@ref) set for the calling task.
"""
const COMMANDS = Symbol[]

# Add the functions `names` to `COMMANDS`.
macro commands(names...)
    return :(append!(COMMANDS, $(Expr(:tuple, QuoteNode.(names)...))))
end
