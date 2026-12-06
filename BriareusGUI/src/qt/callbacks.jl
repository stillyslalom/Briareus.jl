# This file defines the window's tick, the commands that only the Qt window has, and the
# registration that makes the presenter's commands callable from QML.

# The open window's shell, or `nothing`. A process shows one Qt window.
const _SHELL = Ref{Union{Nothing,BriareusShell}}(nothing)
# `_TICK_HOOK[](shell)` runs on every tick. Scripted smoke tests drive the window through
# this hook.
const _TICK_HOOK = Ref{Any}(nothing)
const _ON_SHOWN = Ref{Any}(nothing)            # `briareus(; shown)`, until the first tick
const _CLOSE_REQUESTED = Ref(false)

"""
    request_close()

Close the open Briareus window. Call this function from a command or a tick hook.
"""
request_close() = (_CLOSE_REQUESTED[] = true; nothing)

# QML calls `br_tick` on a timer. The return value is 2 to close the window, or else the
# canvases to redraw as bits: 1 for the 3D view or the map, 4 for the time chart, 8 for
# the sweep chart, and 16 for the Diagnostics tab's chart and image.
function br_tick()
    sh = _SHELL[]
    sh === nothing && return 0
    # Only thread 1 runs libuv's event loop, and that thread is inside Qt's `exec()`, so
    # the tick processes libuv's events.
    Base.process_events()
    if _ICON_TRIES[] > 0
        _ICON_TRIES[] = _set_window_icon() ? 0 : _ICON_TRIES[] - 1
    end
    if _ON_SHOWN[] !== nothing
        f, _ON_SHOWN[] = _ON_SHOWN[], nothing
        try
            f()
        catch err
            @error "shown callback failed" exception = (err, catch_backtrace())
        end
    end
    if _TICK_HOOK[] !== nothing
        try
            with_presenter(() -> _TICK_HOOK[](sh), sh.presenter)
        catch err
            @error "tick hook failed" exception = (err, catch_backtrace())
            request_close()
        end
    end
    _CLOSE_REQUESTED[] && (_CLOSE_REQUESTED[] = false; return 2)
    tick!(sh.presenter)
    redraw = sh.scene.dirty[] || sh.map.dirty[]
    chart = sh.time.dirty[]
    swchart = sh.sweep.dirty[]
    dchart = sh.diag.dirty[] || sh.diag_image.dirty[]
    sh.scene.dirty[] = false
    sh.map.dirty[] = false
    sh.time.dirty[] = false
    sh.sweep.dirty[] = false
    sh.diag.dirty[] = false
    sh.diag_image.dirty[] = false
    return (redraw ? 1 : 0) | (chart ? 4 : 0) | (swchart ? 8 : 0) | (dchart ? 16 : 0)
end

# QML calls `br_canvas_focus(false)` when the canvas loses the keyboard or the window
# loses focus. The 3D view then releases the held keys and ends any drag.
br_canvas_focus(on) = (sh = _SHELL[]; sh === nothing || Bool(on) || release_input!(sh.scene); nothing)

# Register the presenter's commands and the window's functions with QML. QML calls them
# on the task that runs Qt's `exec()`, and `open_window` sets the presenter for that task.
function _register_qml_functions()
    for name in COMMANDS
        QML.qmlfunction(String(name), getfield(BriareusGUI, name))
    end
    QML.qmlfunction("br_tick", br_tick)
    QML.qmlfunction("br_canvas_focus", br_canvas_focus)
    return
end
