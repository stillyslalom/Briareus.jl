# This package extension contains the BriareusGUI Qt window: the GLMakie canvases
# (src/canvas/) and the Qt layer (src/qt/, QML and QMLMakie). Julia loads this module once
# GLMakie, QML, and QMLMakie are loaded, so `BriareusGUI`, the controllers, and the
# headless commands load without Qt or a graphics library. `BriareusGUI.window_module()`
# returns this module, and `BriareusGUI.briareus` calls `open_window`.
module BriareusGUIQtExt

using BriareusGUI
using BriareusGUI: Controllers, log_path, Presenter, Change, COMMANDS, tick!, take_changes!,
                   with_presenter, use_presenter!, current_presenter, view_command!, view_camera,
                   _MODEL_ROWS, _DIRTY_ALL, _refresh!, _same, _common_lead
# Scripts and tests call the presenter's commands and scripting functions through this
# module, so the module imports each of them by name.
for name in (COMMANDS..., :request_grab, :request_tab, :request_window_size, :request_popup,
             :request_cut_settings, :DOCS_URL)
    @eval import BriareusGUI: $name
end
using BriareusGUI.Controllers
using Briareus
using GLMakie
using QML: QML, JuliaPropertyMap, JuliaItemModel, loadqml, exec
import QMLMakie                       # registers the MakieArea QML type
import Qt6Base_jll, Qt6Declarative_jll
using Base64: base64encode
import Libdl
using Printf
using LinearAlgebra: norm, dot, cross, normalize

const SRC = joinpath(dirname(@__DIR__), "src")

include(joinpath(SRC, "canvas", "cad_camera.jl"))
include(joinpath(SRC, "canvas", "scene_canvas.jl"))
include(joinpath(SRC, "canvas", "placement_triad.jl"))   # the placement triad on the selected part
include(joinpath(SRC, "canvas", "map_canvas.jl"))
include(joinpath(SRC, "canvas", "time_canvas.jl"))
include(joinpath(SRC, "qt", "platform.jl"))               # Qt and GLFW guards, glyph and canvas warm-up, the window icon
include(joinpath(SRC, "qt", "shell.jl"))                  # the shell: the presenter's consumer
include(joinpath(SRC, "qt", "callbacks.jl"))              # the tick and the QML registration
include(joinpath(SRC, "qt", "window.jl"))                 # `open_window`
include(joinpath(SRC, "qt", "review_images.jl"))          # the `review-1w --images` Daylight pictures
include(joinpath(SRC, "qt", "shortcut.jl"))               # the shortcuts and the splash screen

using PrecompileTools: @setup_workload, @compile_workload

# The window's first frames on its screen type, which the workload cannot render (no GL
# context): the `precompile` signatures dev/gui_first_frame.jl records, each resolved
# against the loaded packages by name. The list holds no signature with a name that
# changes from one build to the next (dev/gui_first_frame_filter.jl). A signature that no
# longer resolves or compiles (an update of a dependency renamed a function) is skipped
# and counted; the counts are logged at the debug level (`JULIA_DEBUG=BriareusGUIQtExt`
# while the extension precompiles). Returns `(; compiled, failed)`.
module _PrecompileNames end                      # the loaded packages, by name
function _replay_precompiles(path)
    isfile(path) || return (; compiled = 0, failed = 0)
    include_dependency(path)                     # a new recording rebuilds the cache
    names = _PrecompileNames
    # `Base.loaded_modules` does not list this module while it precompiles
    for mod in (@__MODULE__, values(Base.loaded_modules)...)
        isdefined(names, nameof(mod)) || Core.eval(names, :(const $(nameof(mod)) = $mod))
    end
    compiled = failed = 0
    for line in eachline(path)
        startswith(line, "precompile(") || continue
        ok = try
            Core.eval(names, Meta.parse(line)) === true
        catch
            false
        end
        ok ? (compiled += 1) : (failed += 1)
    end
    @debug "replayed the first-frame precompile signatures" path compiled failed
    return (; compiled, failed)
end

# The time-to-first-window workload builds the canvas Figures on a coarse hohlraum with a
# drive and a short history. Precompilation has no GL context, so nothing is rendered. The
# BriareusGUI workload covers the controllers.
@setup_workload begin
    # BRIAREUSGUI_NO_WORKLOAD=true skips the workload (faster rebuilds while developing)
    get(ENV, "BRIAREUSGUI_NO_WORKLOAD", "") == "true" || @compile_workload begin
        sess = DesignSession(resolution = :coarse)
        set_cavity!(sess.drive, true)
        build_scenario!(sess)
        use_pulse_shape!(sess; step = 3.0)
        start_history!(sess)
        set_time_cursor!(sess, 6.0)
        sc = scene_canvas(sess)
        mc = map_canvas(sess)
        tc = time_canvas(sess)
        # the window's Julia side, short of GL: its shell, property map and item models,
        # their first refresh, and the QML callbacks (QML's `__init__` has created the Qt
        # application here as well); 14 s of compilation at the first window otherwise
        sh = BriareusShell(DesignSession(resolution = :coarse))
        _refresh!(sh)
        _register_qml_functions()
    end
    # the window's functions that only a window calls (no closure names, so these stay valid
    # when the code around them changes)
    precompile(br_tick, ())
    precompile(_set_window_icon, ())
    precompile(open_window, ())
    _replay_precompiles(joinpath(SRC, "qt", "first_frame.jl"))
end

end # module BriareusGUIQtExt
