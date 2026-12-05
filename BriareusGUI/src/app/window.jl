# The `briareus` window is the package extension BriareusGUIQtExt
# (ext/BriareusGUIQtExt.jl), which contains the canvases in src/canvas/ and the Qt layer in
# src/qt/. Julia loads the extension once GLMakie, QML, and QMLMakie are loaded, so this
# module, the controllers, and the headless commands load without Qt or a graphics library.
# The functions below load the window on request and call into it.

"The packages that trigger the window extension. An environment that opens the window must contain them."
const WINDOW_PACKAGES = ("GLMakie", "QML", "QMLMakie")

"""
    window_module() -> Module

Return the Qt window module, which is the package extension `BriareusGUIQtExt`. The
module contains the canvases, the window shell, and the `request_*` functions that script
an open window.

Julia loads the extension together with GLMakie, QML, and QMLMakie. The first call loads
these packages from the active environment, which can take tens of seconds, and throws an
`ArgumentError` listing any package that the environment lacks. A function that was
already running at the first call must use [`window_call`](@ref), because the extension
functions are newer than the caller's world age.
"""
function window_module()
    ext = Base.get_extension(@__MODULE__, :BriareusGUIQtExt)
    ext === nothing || return ext
    ids = map(Base.identify_package, WINDOW_PACKAGES)
    absent = [p for (p, id) in zip(WINDOW_PACKAGES, ids) if id === nothing]
    isempty(absent) || throw(ArgumentError(string(
        "the window needs the packages ", _listed(WINDOW_PACKAGES),
        " in the active environment, which lacks ", _listed(absent),
        "; the headless commands (briareus --help) run without them")))
    foreach(Base.require, ids)
    ext = Base.get_extension(@__MODULE__, :BriareusGUIQtExt)
    ext === nothing && error(string(_listed(WINDOW_PACKAGES),
                                    " are loaded, but the BriareusGUI window extension did not load"))
    return ext
end

# Formats `names` as an English list with a serial comma.
_listed(names) = length(names) < 3 ? join(names, " and ") : join(names, ", ", ", and ")

"""
    window_call(name::Symbol, args...; kwargs...)

Call the [`window_module`](@ref) function `name` with `args` and `kwargs`, loading the
window first if necessary. The call runs in the newest world age, so it also works from a
function that started before the window loaded.
"""
window_call(name::Symbol, args...; kwargs...) =
    Base.invokelatest(_call_window, window_module(), name, args, kwargs)

_call_window(win::Module, name::Symbol, args, kwargs) = getglobal(win, name)(args...; kwargs...)

"""
    briareus(sess = DesignSession(); starter = :hohlraum, resolution = :standard,
             preset = nothing, beams = nothing, build = false, shown = nothing) -> DesignSession

Open the Briareus window and return its session when the window closes. The window is
a design tool in the manner of VisRad; it is not a sequence of steps:

- **Model tree** (left): the target's components (a hohlraum's wall, caps, LEHs and
  capsule, its diagnostic windows, free parts; each with its display mode), the beams by
  cone, quad and beam (with VisRad's dots: 1ω, 2ω and 3ω light in the calculations and
  drawn), and the analyses with their state. Selecting a node selects it in
  the 3D view and shows it in Properties.
- **Properties** (right): the selection's settings: the target template, dimensions,
  materials and mesh element sizes; a window or part's size, placement and material;
  a cone, quad or beam's pointing, defocus and power; an analysis's settings and Run.
- **3D view** (center): CAD-style navigation (wheel zooms toward the pointer, left or
  middle drag orbits about the selection or the point under the pointer, right drag
  or Shift-drag pans, double click fits the clicked part, `f` fits all), standard
  views, a perspective or orthographic projection, beams as rays to where they land
  or as volumes, coloring by component or by a drive field (computed on request), a
  cutaway (a pie slice or a section plane, clipped exactly), an orientation triad, and
  a placement triad on the selected part (arrows move it, rings turn it, one edit per
  drag).
  The capsule θ–φ (or foil) map shares the canvas.
- **Results** (bottom): the beam table, the drive (modes, power accounting), time
  (pulses, the drive history and the retune plotted against time, with a time cursor
  that colors the 3D view by that step), the optimization, the clearance check and the
  TaLIS rules.
- **Menus and toolbar**: new targets, parts and windows, beam presets and imports
  (CSV, VisRad SST and Laser Beam Summary) and exports, views, and the analyses.

The session starts from `sess`, or a fresh `DesignSession(; starter, resolution,
preset, beams)`; `build = true` starts computing the drive at once, and `shown()`, when
given, runs once on the window's first tick (the `briareus` command closes its splash
then). The call blocks while the window is open (Qt runs its event loop on this thread); start Julia with
several threads (`julia -t auto`) so background jobs leave the window responsive.
Closing the window cancels an optimization, clearance or TaLIS check in progress.

The window throws an `ArgumentError` when this Julia session already has a GLMakie
screen (a GLMakie window or an offscreen `colorbuffer`): GLMakie's windows and the Qt
window cannot share a process.

The window is the package extension `BriareusGUIQtExt`, which requires GLMakie, QML, and
QMLMakie in the active environment. The first call loads them through
[`window_module`](@ref).
"""
briareus(sess::Union{Nothing,DesignSession} = nothing; kwargs...) = window_call(:open_window, sess; kwargs...)
