# This file defines `open_window`, which `briareus` calls to open the window.

# ---------------------------------------------------------------- the window

# The session `briareus()` starts from when none is given (`preset = nothing`: the default).
_launch_session(; starter, resolution, preset, beams) =
    preset === nothing ? DesignSession(; starter, resolution, beams) :
    DesignSession(; starter, resolution, preset, beams)

# `BriareusGUI.briareus` calls this function. The docstring is in src/app/window.jl.
function open_window(sess::Union{Nothing,DesignSession} = nothing; starter::Symbol = :hohlraum,
                     resolution::Symbol = :standard, preset = nothing, beams = nothing,
                     build::Bool = false, shown = nothing)
    sess === nothing && (sess = _launch_session(; starter, resolution, preset, beams))
    _SHELL[] === nothing || throw(ArgumentError("a BriareusGUI window is already open"))
    _check_no_glfw_screens()
    # From here on background work goes to the window's queue.
    queue = Channel{Any}(Inf)
    previous_deliver, previous_spawn = sess.deliver[], sess.spawn[]
    sess.deliver[] = f -> put!(queue, f)
    sess.spawn[] = true
    # Windows ticks timers at 15.6 ms unless a process asks for finer: the window's 16 ms
    # tick then fires every 31 ms (30 frames per second while orbiting). Ask for 1 ms while
    # the window is open, as browsers do.
    finer = Sys.iswindows() && ccall((:timeBeginPeriod, "winmm"), UInt32, (UInt32,), 1) == 0
    try
        _qt_init!()
        _warm_glyph_atlas!()
        sh = BriareusShell(sess; queue)
        _warm_canvases!(sh)
        _SHELL[] = sh
        use_presenter!(sh.presenter)
        _CLOSE_REQUESTED[] = false
        _register_qml_functions()
        build && build_scenario!(sess)
        _ICON_TRIES[] = 120                    # about two seconds of ticks
        _ON_SHOWN[] = shown
        loadqml(joinpath(QML_DIR, "BriareusWindow.qml"); app = sh.app,
                (k => m for (k, m) in sh.models)...)
        exec()
    finally
        finer && ccall((:timeEndPeriod, "winmm"), UInt32, (UInt32,), 1)
        _SHELL[] = nothing
        use_presenter!(nothing)
        _ON_SHOWN[] = nothing
        Controllers._abandon_jobs!(sess)
        sess.deliver[] = previous_deliver
        sess.spawn[] = previous_spawn
        # For a target left building, the returned session holds the target of the
        # design, and parts left remeshing are meshed when the drive requests them.
        ts = sess.target
        ts.building[] && isempty(ts.pending[]) && await_target!(ts)
        _release_qml_screens!()
    end
    return sess
end
