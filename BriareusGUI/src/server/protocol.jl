# This file defines the messages of the session server. A message is a JSON object. The
# server sends the presenter's state and each later change, and a client sends requests
# that name a `br_*` command or a server method.

"The version of the session server's protocol. A client checks it on connection."
const PROTOCOL_VERSION = 1

"""
The requests that a client can send besides the `br_*` commands in `COMMANDS`.

| Method | Arguments | Result |
|---|---|---|
| `plot` | `name`, `options` | The payload of plot `name` (`Controllers.plot_payload`), or `null` |
| `pick` | `origin`, `direction`, `options` | The scene pick along a ray (`Controllers.pick_scene`) |
| `measure` | `origin`, `direction`, `options` | The measure tool's point along a ray (`Controllers.measure_point`) |
| `camera` | `pose` | `null`. Stores the client's camera for the commands that read it |
| `bounds` | | The target, overlay, and selection spheres |
| `shutdown` | | `null`. Stops the server |

The `options` of `plot` are `chart`, `id`, and `frame`. The `options` of `pick` are
`select` and `add`, which select the picked node, `describe`, which adds the readout
`text`, and `pixel`, `matrix`, and `viewport`, which add the beams to the pick. `matrix`
is the client's view-projection matrix as 16 numbers by column, `viewport` is the view's
width and height in pixels, and `pixel` is the pointer position from the view's top left
corner. The pick result has `kind`, `id`, `triangle`, `beam`, `distance`, and `point`.
`triangle` and `beam` count from 1, and 0 means no item. `point` is the picked point in
chamber coordinates (mm), or `null`.

The `options` of `measure` are `pixel`, `matrix`, and `viewport`, as for `pick`, which
let the point snap to a feature, `snap` (default `true`), and `click`. Without `click`,
the point moves the measure tool's pointer (`Controllers.measure_move!`). With `click`,
it places a point of the measurement (`Controllers.measure_click!`) and sets the status
line. The result has the readout `text` and the `point`, or `null` when the pick ray
misses every drawn surface. An inactive measure tool returns an empty text and leaves the
measurement unchanged.

The `pose` of `camera` has `eye`, `lookat`, `up`, `ortho`, `turntable`, and `fov` in
degrees.
"""
const SERVER_METHODS = ("plot", "pick", "measure", "camera", "bounds", "shutdown")

# A value as JSON data. A struct becomes an object with one member per field, and any
# other value that JSON cannot hold becomes its text.
_wire(x::Union{AbstractString,Symbol,Real,Nothing,Missing}) = json_ready(x)
_wire(x::Union{AbstractVector,Tuple}) = Any[_wire(v) for v in x]
_wire(x::AbstractMatrix) = Any[_wire(view(x, :, j)) for j in axes(x, 2)]
_wire(x::Union{NamedTuple,AbstractDict}) = Dict{String,Any}(String(k) => _wire(v) for (k, v) in pairs(x))
_wire(x) = isstructtype(typeof(x)) && fieldcount(typeof(x)) > 0 ?
    Dict{String,Any}(String(f) => _wire(getfield(x, f)) for f in fieldnames(typeof(x))) : string(x)

# A row of a presenter model as a JSON object with one member per field.
_wire_row(r) = Dict{String,Any}(String(f) => json_ready(getfield(r, f)) for f in fieldnames(typeof(r)))
_wire_rows(rows) = Any[_wire_row(r) for r in rows]

_wire_revisions(layers::SceneLayers, names) =
    Dict{String,Any}(String(n) => layer_revision(layers, n) for n in names)

"""
    state_message(sh::Presenter, layers::SceneLayers) -> Dict{String,Any}

Return the message that a client receives on connection: the protocol version, every
property, the rows of every model, and the revision of every scene layer. A key that
starts with `_` is the presenter's private state, which the message omits.
"""
function state_message(sh::Presenter, layers::SceneLayers)
    return Dict{String,Any}(
        "type" => "state", "protocol" => PROTOCOL_VERSION,
        "properties" => Dict{String,Any}(k => _wire(v) for (k, v) in sh.shown if !startswith(k, "_")),
        "rows" => Dict{String,Any}(String(k) => _wire_rows(v) for (k, v) in sh.rows),
        "layers" => _wire_revisions(layers, SCENE_LAYERS))
end

"""
    changes_message(sh::Presenter, changes, layers::SceneLayers, rebuilt) -> Dict{String,Any}

Return the message for the `changes` that `sh` reported in one tick, grouped by dirty
domain. `domains` maps each domain with changes to its changed `properties` and the new
`rows` of its changed models. `reshow` lists the rows that a client must show again, with
the row index counted from 0. `layers` maps each rebuilt scene layer to its new revision.
"""
function changes_message(sh::Presenter, changes, layers::SceneLayers, rebuilt)
    domains = Dict{String,Any}()
    reshow = Any[]
    for c in changes
        if c.kind === :row
            push!(reshow, Dict{String,Any}("model" => String(c.key), "index" => c.value - 1))
            continue
        end
        d = get!(() -> Dict{String,Any}("properties" => Dict{String,Any}(), "rows" => Dict{String,Any}()),
                 domains, String(c.domain))
        if c.kind === :property
            # the value now, which a later change of the same key in this tick has replaced
            startswith(c.key, "_") || (d["properties"][c.key] = _wire(sh.shown[c.key]))
        else
            d["rows"][String(c.key)] = _wire_rows(sh.rows[c.key])
        end
    end
    filter!(p -> !isempty(p.second["properties"]) || !isempty(p.second["rows"]), domains)
    return Dict{String,Any}("type" => "changes", "domains" => domains, "reshow" => reshow,
                            "layers" => _wire_revisions(layers, rebuilt))
end

"""
    ServerView(layers::SceneLayers)

The 3D view that a session server gives to its presenter. `view_command!` sets the sight
and comparison overlays and the measure tool in `layers`, because no session observable
stores them, and `view_measuring` returns whether the measure tool is active. Every other
view command becomes a `view` message for the clients, which own the cameras. The
`look_along_beam` and `look_from_sight` messages carry the view as the options `direction`
(view direction), `center` (look-at point), and `radius` (radius of the sphere that the
view fits, in mm).
`view_camera` returns the pose that a client last sent with the `camera` method.
"""
struct ServerView
    layers::SceneLayers
    camera::Base.RefValue{Any}                     # the pose that a client last sent, or `nothing`
    outbox::Vector{Any}                            # the view messages since the last broadcast
end
ServerView(layers::SceneLayers) = ServerView(layers, Ref{Any}(nothing), Any[])

function view_command!(v::ServerView, name::Symbol, args...; kwargs...)
    name === :show_sight && return show_sight!(v.layers, args...)
    name === :clear_sight && return (clear_sight!(v.layers); nothing)
    name === :show_comparison && return (show_comparison!(v.layers, args...); nothing)
    name === :clear_comparison && return (clear_comparison!(v.layers); nothing)
    name === :measure && return (set_measuring!(v.layers, Bool(args[1])); nothing)
    # The distance between two selected parts was computed on request, so the layer draws it.
    name === :measure_parts && return (Controllers._rebuild!(v.layers, :measure); nothing)
    options = Dict{String,Any}(String(k) => _wire(x) for (k, x) in pairs(kwargs))
    if name === :look_along_beam
        # A client owns the camera but not the beams, so the message carries the first
        # selected beam's direction and aim, and the target's size for the fit.
        sess = v.layers.sess
        idx = selected_beams(sess)
        isempty(idx) && return nothing
        b = sess.beams.beams[][idx[1]]
        options["direction"] = _wire(Tuple(direction(b)))
        options["center"] = _wire(Tuple(b.aim))
        options["radius"] = Float64(sess.target.target[].scale)
    elseif name === :look_from_sight
        # The view from the instrument toward the center of its field, fitted to `radius`.
        line = args[1]
        args = ()
        options["direction"] = _wire(Tuple(-line.axis))
        options["center"] = _wire(Tuple(line.center))
        options["radius"] = max(Float64(get(kwargs, :radius, 2 * line.radius)), 1.0)
    end
    push!(v.outbox, Dict{String,Any}("type" => "view", "command" => String(name), "args" => _wire(args),
                                     "options" => options))
    return nothing
end

view_camera(v::ServerView) = v.camera[]
view_measuring(v::ServerView) = measuring(v.layers)

_vec3(x) = (Float64(x[1]), Float64(x[2]), Float64(x[3]))

# The camera pose that a client sent, as `view_camera` returns it.
_camera_pose(p) = (; eye = _vec3(p["eye"]), lookat = _vec3(p["lookat"]), up = _vec3(p["up"]),
                   ortho = Bool(get(p, "ortho", false)), turntable = Bool(get(p, "turntable", true)),
                   fov = Float64(get(p, "fov", 30.0)))

# The projection of a client's view: a chamber point to a pixel from the view's top left
# corner. `matrix` holds the view-projection matrix by column.
function _projection(matrix, viewport)
    length(matrix) == 16 || throw(ArgumentError("the view-projection matrix has 16 numbers"))
    m = Float64.(matrix)
    w, h = Float64(viewport[1]), Float64(viewport[2])
    return function (p)
        x, y, z = Float64(p[1]), Float64(p[2]), Float64(p[3])
        cx = m[1] * x + m[5] * y + m[9] * z + m[13]
        cy = m[2] * x + m[6] * y + m[10] * z + m[14]
        cw = m[4] * x + m[8] * y + m[12] * z + m[16]
        return ((cx / cw + 1) / 2 * w, (1 - cy / cw) / 2 * h)
    end
end

# The pointer pixel and the client's projection of a `pick` or `measure` request, or
# `nothing` for each that the options do not give.
function _pointer_options(options)
    pixel = haskey(options, "pixel") ? (Float64(options["pixel"][1]), Float64(options["pixel"][2])) : nothing
    project = haskey(options, "matrix") ? _projection(options["matrix"], options["viewport"]) : nothing
    return pixel, project
end

_wire_point(p) = p === nothing ? nothing : collect(Float64, p)

function _pick_request(sh::Presenter, layers::SceneLayers, origin, direction, options)
    pixel, project = _pointer_options(options)
    pick = pick_scene(layers, _vec3(origin), _vec3(direction); pixel, project)
    if get(options, "select", false)
        select_pick!(sh.sess, pick; add = Bool(get(options, "add", false)))
        _mark!(sh.dirty, _DIRTY_OBSERVED)
    end
    reply = Dict{String,Any}("kind" => String(pick.kind), "id" => pick.id, "triangle" => pick.triangle,
                             "beam" => pick.beam, "distance" => json_ready(pick.distance),
                             "point" => _wire_point(pick.point))
    # the readout under the pointer, formatted here so that a client shows the text as is
    get(options, "describe", false) && (reply["text"] = pick_text(layers, pick))
    return reply
end

function _measure_request(sh::Presenter, layers::SceneLayers, origin, direction, options)
    measuring(layers) || return Dict{String,Any}("text" => "", "point" => nothing)
    pixel, project = _pointer_options(options)
    p = measure_point(layers, _vec3(origin), _vec3(direction); pixel, project,
                      snap = Bool(get(options, "snap", true)))
    text = if get(options, "click", false)
        status = measure_click!(layers, p)
        if !isempty(status)
            sh.sess.status[] = status
            _mark!(sh.dirty, _DIRTY_OBSERVED)
        end
        status
    else
        measure_move!(layers, p)
    end
    return Dict{String,Any}("text" => text, "point" => p === nothing ? nothing : _wire_point(p.position))
end

_wire_sphere(b) = b === nothing ? nothing : Dict{String,Any}("center" => collect(Float64, b[1]), "radius" => Float64(b[2]))

function _bounds_request(sh::Presenter, layers::SceneLayers)
    b = scene_bounds(layers)
    return Dict{String,Any}("target" => _wire_sphere(b.target), "overlay" => _wire_sphere(b.overlay),
                            "selection" => _wire_sphere(selection_bounds(sh.sess)))
end

function _plot_request(sh::Presenter, name, options)
    kwargs = (; (Symbol(k) => (k == "chart" ? Symbol(v) : k == "frame" ? Int(v) : String(v))
                 for (k, v) in options if k in ("chart", "id", "frame"))...)
    return plot_payload(sh.sess, Symbol(name); kwargs...)
end

"""
    handle_request(sh::Presenter, view::ServerView, request) -> value

Run one client request on the calling task and return its result as JSON data. `request`
has the member `call`, which names a command in `COMMANDS` or a method in
[`SERVER_METHODS`](@ref), and `args`, the list of arguments. A command runs with `sh` as
the current presenter. An unknown name throws an `ArgumentError`.
"""
function handle_request(sh::Presenter, view::ServerView, request)
    name = get(request, "call", nothing)
    name isa AbstractString || throw(ArgumentError("request must specify a string command in \"call\""))
    args = get(request, "args", Any[])
    args isa AbstractVector || throw(ArgumentError("request \"args\" must be an array"))
    arg(i, default) = length(args) >= i ? args[i] : default
    if Symbol(name) in COMMANDS
        f = getfield(@__MODULE__, Symbol(name))
        return _wire(with_presenter(() -> f(args...), sh))
    elseif name == "plot"
        return _plot_request(sh, arg(1, ""), arg(2, Dict{String,Any}()))
    elseif name == "pick"
        return _pick_request(sh, view.layers, args[1], args[2], arg(3, Dict{String,Any}()))
    elseif name == "measure"
        return _measure_request(sh, view.layers, args[1], args[2], arg(3, Dict{String,Any}()))
    elseif name == "camera"
        view.camera[] = _camera_pose(args[1])
        return nothing
    elseif name == "bounds"
        return _bounds_request(sh, view.layers)
    end
    throw(ArgumentError("no command or method \"$name\""))
end
