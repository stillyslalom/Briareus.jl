# This file defines the Qt window's shell, which is the presenter's consumer in this
# extension. The shell copies the presenter's properties into the QML property map and
# the presenter's rows into the item models, and it runs the view commands on the canvases.

"""
    BriareusShell(sess::DesignSession; queue = Channel{Any}(Inf))

The state of the Qt window for a session: the [`Presenter`](@ref BriareusGUI.Presenter),
the canvases, the QML property map `app`, and the item models by their QML names. Each
model wraps a vector in `mirror`, which the shell updates from the presenter's rows.
A presenter field such as `sess`, `rows`, or `shown` is also a property of the shell.
"""
mutable struct BriareusShell
    presenter::Presenter
    scene::SceneCanvas
    map::MapCanvas
    time::TimeCanvas
    sweep::TimeCanvas
    diag::TimeCanvas                               # the Diagnostics tab's chart
    diag_image::MapCanvas                          # the Diagnostics tab's image, on the same QML canvas
    app::JuliaPropertyMap
    mirror::Dict{Symbol,Vector}
    models::Dict{Symbol,JuliaItemModel}
    figure::Any                                    # the figure on the main canvas
    side_figure::Any                               # the figure on the side canvas
    diag_figure::Any                               # the figure on the Diagnostics tab's canvas
    blank::Any                                     # the side canvas's figure while the side view is hidden
end

function BriareusShell(sess::DesignSession; queue::Channel{Any} = Channel{Any}(Inf))
    p = Presenter(sess; queue)
    mirror = Dict{Symbol,Vector}(k => R[] for (k, R) in pairs(_MODEL_ROWS))
    models = Dict{Symbol,JuliaItemModel}(k => JuliaItemModel(mirror[k]) for k in keys(_MODEL_ROWS))
    scene = scene_canvas(sess)
    sh = BriareusShell(p, scene, map_canvas(sess), time_canvas(sess), sweep_canvas(sess),
                       diagnostics_canvas(sess), image_canvas(), JuliaPropertyMap(), mirror, models,
                       scene.fig, nothing, nothing, Figure(size = (40, 40)))
    sh.app["canvas"] = scene.fig
    sh.app["timeCanvas"] = sh.time.fig
    sh.app["sweepCanvas"] = sh.sweep.fig
    sh.diag_figure = sh.diag.fig
    sh.app["diagCanvas"] = sh.diag.fig
    # QMLMakie shows a figure on one canvas only, so the side canvas shows a blank figure
    # unless the map is beside the 3D view.
    sh.side_figure = sh.blank
    sh.app["sideCanvas"] = sh.blank
    scene.triad_step[] = 0.1
    # Apply the changes from the presenter's first refresh, then receive each later change
    # immediately.
    foreach(c -> _apply!(sh, c), take_changes!(p))
    p.emit = c -> _apply!(sh, c)
    p.view = sh
    return sh
end

Base.getproperty(sh::BriareusShell, name::Symbol) =
    hasfield(BriareusShell, name) ? getfield(sh, name) : getproperty(getfield(sh, :presenter), name)
Base.setproperty!(sh::BriareusShell, name::Symbol, value) =
    hasfield(BriareusShell, name) ? setfield!(sh, name, convert(fieldtype(BriareusShell, name), value)) :
    setproperty!(getfield(sh, :presenter), name, value)
Base.propertynames(sh::BriareusShell) = (fieldnames(BriareusShell)..., fieldnames(Presenter)...)

BriareusGUI._refresh!(sh::BriareusShell, mask::UInt16 = _DIRTY_ALL) = _refresh!(sh.presenter, mask)

# Apply one presenter change to the property map, the item models, and the canvases.
function _apply!(sh::BriareusShell, c::Change)
    if c.kind === :property
        key = c.key::String
        sh.app[key] = c.value
        if key == "mainCanvas" || key == "sideView"
            _show_figures!(sh)
        elseif key == "diagCategory"
            _show_diagnostics_figure!(sh)
        elseif key == "triadSubject"
            # This window shows the triad on every movable selection.
            part = c.value::String
            set_triad_target!(sh.scene, sh.presenter.sess, isempty(part) ? nothing : Symbol(part))
        end
    elseif c.kind === :rows
        name = c.key::Symbol
        _sync_model!(sh.mirror[name], sh.models[name], sh.presenter.rows[name])
    elseif c.kind === :row
        name, i = c.key::Symbol, c.value::Int
        i <= length(sh.mirror[name]) && (sh.models[name][i] = sh.mirror[name][i])
    end
    return
end

# Show the flux map or the x-ray image in place of the 3D view, or beside it.
function _show_figures!(sh::BriareusShell)
    shown = sh.presenter.shown
    fig = get(shown, "mainCanvas", "scene") == "map" ? sh.map.fig : sh.scene.fig
    side = get(shown, "sideView", false) ? sh.map.fig : sh.blank
    if fig !== sh.figure
        sh.figure = fig
        sh.app["canvas"] = fig
    end
    if side !== sh.side_figure
        sh.side_figure = side
        sh.app["sideCanvas"] = side
    end
    return
end

# The Diagnostics tab's canvas shows the image for the imager category and the chart for
# every other category.
function _show_diagnostics_figure!(sh::BriareusShell)
    fig = get(sh.presenter.shown, "diagCategory", "") == "xray_imager" ? sh.diag_image.fig : sh.diag.fig
    if fig !== sh.diag_figure
        sh.diag_figure = fig
        sh.app["diagCanvas"] = fig
        sh.diag.dirty[] = true
    end
    return
end

# `QML.@deferredcall f()`: calls `f` now on the root task, else queues it for the event
# loop. The macro sets the flag with `global _called_update = true`, which Julia 1.10
# binds in the calling module instead of QML, so off the root task the macro reads a
# global that this module does not define. Here the flag is read and set in QML.
function _deferred_call(f)
    if Base.current_task() === Base.roottask
        f()
    else
        put!(QML._deferred_calls, f)
        @lock QML._queue_lock if !QML._called_update
            QML.queue_process_eventloop_updates()
            Core.eval(QML, :(_called_update = true))
        end
    end
    return nothing
end

# Update an item model and the vector `rows` that it wraps to the rows `new`. The model
# re-sends only changed rows. When the row count changes, the model inserts or removes
# rows after the common leading rows, which `_common_lead` matches on the first field
# (a tree node's id), so the view keeps the other rows' delegates. A full reset would
# rebuild every delegate in the model tree, which causes a noticeable delay on a CAD
# workspace.
function _sync_model!(rows::Vector{R}, model::JuliaItemModel, new::AbstractVector) where {R}
    new = convert(Vector{R}, new)
    n, m = length(rows), length(new)
    if n != m && n > 0 && m > 0
        p = _common_lead(rows, new)
        if m > n
            QML.begin_insert_rows(model, p + 1, p + m - n)
            for k in 1:m-n
                insert!(rows, p + k, new[p+k])
            end
            _deferred_call(() -> QML.end_insert_rows(model))
        else
            QML.remove_rows!(model, p + 1, n - m)
        end
    end
    if length(new) == length(rows)
        for (i, r) in enumerate(new)
            rows[i] === r && continue
            _same(rows[i], r) && (rows[i] = r; continue)
            rows[i] = r
            model[i] = r
        end
    else
        empty!(rows)
        append!(rows, new)
        QML.force_model_update(model)
    end
    return
end

# The presenter's view commands, on the canvases.
function BriareusGUI.view_command!(sh::BriareusShell, name::Symbol, args...; kwargs...)
    c, sess = sh.scene, sh.presenter.sess
    if name === :standard_view
        standard_view!(c, args...)
    elseif name === :fit_all
        sh.figure === sh.map.fig ? (reset_limits!(sh.map.ax); sh.map.dirty[] = true) : fit_all!(c)
    elseif name === :fit_target
        fit_all!(c)
    elseif name === :fit_selection
        fit_selection!(c, sess)
    elseif name === :look_from_port
        look_from_port!(c, sess, args...)
    elseif name === :look_from_sight
        look_from_sight!(c, args...; kwargs...)
    elseif name === :look_along_beam
        look_along_beam!(c, sess)
    elseif name === :projection
        set_projection!(c, args...)
    elseif name === :turntable
        set_turntable!(c, args...)
    elseif name === :triad_step
        c.triad_step[] = args[1]
    elseif name === :show_sight
        return show_sight!(c.layers, args...)
    elseif name === :clear_sight
        clear_sight!(c.layers)
    elseif name === :show_comparison
        show_comparison!(c.layers, args...)
    elseif name === :clear_comparison
        clear_comparison!(c.layers)
    elseif name === :diagnostic_image
        show_image!(sh.diag_image, args...; empty = "No image yet")
    elseif name === :redraw
        c.dirty[] = true
    end
    return nothing
end

BriareusGUI.view_camera(sh::BriareusShell) = (; camera_pose(sh.scene.camera)..., fov = sh.scene.camera.fov)
