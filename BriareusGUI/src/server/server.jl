# This file defines the session server: one presenter for a design session, served to
# local clients over a WebSocket for the state and commands, and over HTTP for the scene
# layers.

# One WebSocket client. A writer task sends the messages in `outbox`, so a slow client
# does not delay the session.
mutable struct ServerClient
    const socket::HTTP.WebSockets.WebSocket
    const outbox::Channel{String}
    writer::Union{Nothing,Task}
end

# Send the messages that `c` still holds, then close its socket.
function _finish(c::ServerClient)
    close(c.outbox)
    try
        c.writer === nothing || wait(c.writer)
        close(c.socket)
    catch
    end
    return
end

"""
    SessionServer

A running session server, returned by [`serve_session`](@ref). `port` is the TCP port on
127.0.0.1, `token` is the secret that every request must carry, and `presenter` is the
session's presenter. `close` stops the server, and `wait` blocks until it has stopped.
"""
mutable struct SessionServer
    presenter::Presenter
    layers::SceneLayers
    view::ServerView
    token::String
    port::Int
    http::Any                                      # the `HTTP.Server`
    lock::ReentrantLock                            # held for every use of the presenter
    clients::Vector{ServerClient}
    rebuilt::Vector{Symbol}                        # the layers rebuilt since the last broadcast
    ticker::Union{Nothing,Task}
    closed::Base.RefValue{Bool}
    done::Base.Event
    restore::Any                                   # the session's `deliver` and `spawn` before the server
end

Base.wait(s::SessionServer) = wait(s.done)
Base.isopen(s::SessionServer) = !s.closed[]

"""
    session_url(s::SessionServer; scheme = "ws") -> String

Return the address of the server's WebSocket endpoint with the token, such as
`ws://127.0.0.1:50123/session?token=…`.
"""
session_url(s::SessionServer; scheme::AbstractString = "ws") =
    string(scheme, "://127.0.0.1:", s.port, "/session?token=", s.token)

"""
    layer_url(s::SessionServer, name::Symbol) -> String

Return the address of the HTTP endpoint that serves scene layer `name` as a binary buffer
([`encode_layer`](@ref)).
"""
layer_url(s::SessionServer, name::Symbol) = string("http://127.0.0.1:", s.port, "/layer/", name, "?token=", s.token)

"""
    serve_session(sess::DesignSession; port = 0, token = …, tick = 1 / 60) -> SessionServer

Start a session server for `sess` and return immediately. The server listens on 127.0.0.1
only. With `port = 0` the operating system assigns a free port, which the returned server
reports in `port`. `token` defaults to 32 random bytes in hexadecimal. `tick` is the
interval in seconds at which the server runs the presenter's tick for background jobs.

A client opens the WebSocket at `/session` and passes the token as the `token` query
parameter, or as a bearer token in the `Authorization` header. The server first sends a
`state` message ([`state_message`](@ref)). After each tick with changes it sends a
`changes` message ([`changes_message`](@ref)), and it sends a `view` message for each
command to the 3D view, with `command`, `args`, and `options`.

A client sends a request as `{"id": …, "call": name, "args": […]}`, where `name` is a
command in `COMMANDS` or a method in [`SERVER_METHODS`](@ref). The server runs the
request, sends the resulting changes to every client, and then answers the caller with
`{"type": "reply", "id": …, "ok": true, "result": …}`, or with `"ok": false` and an
`error` text. A command reports a rejected edit in the status line, as in the window, so
its reply is still `ok`. Each request is one undo step.

`GET /layer/<name>` returns a scene layer as a binary buffer ([`encode_layer`](@ref)). The
response's `ETag` is the layer's revision, and a request with that revision in
`If-None-Match` receives status 304 without a body.

Every client shares the one presenter, so a second window shows the same session. While
the server runs, the session's background jobs deliver their results to the server's tick.
`close` restores the session's job settings.
"""
function serve_session(sess::DesignSession; port::Integer = 0,
                       token::AbstractString = bytes2hex(rand(Random.RandomDevice(), UInt8, 32)),
                       tick::Real = 1 / 60)
    isempty(token) && throw(ArgumentError("a session server needs a token"))
    queue = Channel{Any}(Inf)
    restore = (sess.deliver[], sess.spawn[])
    presenter = Presenter(sess; queue)
    layers = scene_layers(sess; clip = false)       # a client discards the cut while drawing
    view = ServerView(layers)
    presenter.view = view
    take_changes!(presenter)                       # a client starts from the state message
    s = SessionServer(presenter, layers, view, String(token), 0, nothing, ReentrantLock(), ServerClient[],
                      Symbol[], nothing, Ref(false), Base.Event(), restore)
    on_layers(names -> append!(s.rebuilt, names), layers)
    socket = Sockets.listen(Sockets.InetAddr(Sockets.IPv4(127, 0, 0, 1), port))
    s.port = Int(Sockets.getsockname(socket)[2])
    sess.deliver[] = f -> put!(queue, f)
    sess.spawn[] = true
    s.http = HTTP.listen!(http -> _handle_stream(s, http); server = socket, verbose = -1)
    s.ticker = errormonitor(Threads.@spawn _tick_loop(s, Float64(tick)))
    return s
end

function Base.close(s::SessionServer)
    clients = lock(s.lock) do
        s.closed[] && return nothing
        s.closed[] = true
        sess = s.presenter.sess
        Controllers._abandon_jobs!(sess)
        sess.deliver[], sess.spawn[] = s.restore
        copy(s.clients)
    end
    clients === nothing && return
    foreach(_finish, clients)
    try
        HTTP.forceclose(s.http)
    catch
    end
    s.ticker === nothing || wait(s.ticker)
    notify(s.done)
    return
end

function _tick_loop(s::SessionServer, interval::Float64)
    while !s.closed[]
        sleep(interval)
        lock(s.lock) do
            s.closed[] || _pump!(s)
        end
    end
    return
end

# Run the presenter's tick and send what changed to every client. The caller holds the
# server's lock.
function _pump!(s::SessionServer)
    try
        tick!(s.presenter)
    catch err
        @error "BriareusGUI server tick failed" exception = (err, catch_backtrace())
    end
    changes = take_changes!(s.presenter)
    rebuilt = unique!(splice!(s.rebuilt, 1:length(s.rebuilt)))
    isempty(changes) && isempty(rebuilt) ||
        _broadcast(s, JSON.json(changes_message(s.presenter, changes, s.layers, rebuilt)))
    foreach(m -> _broadcast(s, JSON.json(m)), splice!(s.view.outbox, 1:length(s.view.outbox)))
    return
end

_broadcast(s::SessionServer, text::String) = foreach(c -> _post(c, text), s.clients)
_post(c::ServerClient, text::String) = (isopen(c.outbox) && put!(c.outbox, text); nothing)

# Whether two texts are equal, in a time that does not depend on where they differ.
function _same_secret(a::AbstractString, b::AbstractString)
    x, y = codeunits(a), codeunits(b)
    length(x) == length(y) || return false
    diff = 0x00
    for i in eachindex(x)
        diff |= x[i] ⊻ y[i]
    end
    return diff == 0x00
end

function _authorized(s::SessionServer, request, query)
    token = get(query, "token", "")
    if isempty(token)
        bearer = HTTP.header(request, "Authorization", "")
        startswith(bearer, "Bearer ") && (token = bearer[8:end])
    end
    return _same_secret(token, s.token)
end

function _handle_stream(s::SessionServer, http::HTTP.Stream)
    request = http.message
    uri = HTTP.URI(request.target)
    query = HTTP.queryparams(uri)
    if _authorized(s, request, query) && uri.path == "/session" && HTTP.WebSockets.isupgrade(request)
        return HTTP.WebSockets.upgrade(ws -> _serve_client(s, ws), http)
    end
    return HTTP.streamhandler(r -> _respond(s, r, uri.path, query))(http)
end

_response(status::Integer, body, headers...) =
    HTTP.Response(status, ["Access-Control-Allow-Origin" => "*", "Cache-Control" => "no-store",
                           "Content-Length" => string(sizeof(body)), headers...], body)
_text_response(status::Integer, text::String) = _response(status, text, "Content-Type" => "text/plain; charset=utf-8")

function _respond(s::SessionServer, request, path::AbstractString, query)
    _authorized(s, request, query) || return _text_response(401, "the token is missing or wrong")
    request.method == "GET" || return _text_response(405, "this server answers GET requests")
    if startswith(path, "/layer/")
        name = Symbol(path[8:end])
        name in SCENE_LAYERS || return _text_response(404, "no scene layer \"$(path[8:end])\"")
        # The lock gives a matching revision and content. The encoding runs outside it.
        revision, data = lock(() -> (layer_revision(s.layers, name), scene_layer(s.layers, name)), s.lock)
        etag = string('"', revision, '"')
        HTTP.header(request, "If-None-Match", "") == etag && return _response(304, UInt8[], "ETag" => etag)
        return _response(200, encode_layer(name, revision, data), "Content-Type" => "application/octet-stream",
                         "ETag" => etag, "Access-Control-Expose-Headers" => "ETag")
    end
    return _text_response(404, "no such path")
end

function _serve_client(s::SessionServer, ws)
    client = ServerClient(ws, Channel{String}(Inf), nothing)
    client.writer = @async try
        for text in client.outbox
            HTTP.WebSockets.send(ws, text)
        end
    catch
        close(client.outbox)                       # the client has gone
    end
    lock(s.lock) do
        _pump!(s)                                  # the earlier clients receive what is pending
        _post(client, JSON.json(state_message(s.presenter, s.layers)))
        push!(s.clients, client)
    end
    try
        for message in ws
            message isa AbstractString && _handle_message(s, client, message)
        end
    finally
        lock(() -> filter!(c -> c !== client, s.clients), s.lock)
        close(client.outbox)
        wait(client.writer)
    end
    return
end

"""
    serve_command(design, io = stdout; port = 0, lifetime = nothing) -> SessionServer

Start the session server of `briareus serve` and return it. `design` is a design file to
load first, or `nothing` for the starter session. Once the server listens, the command
prints one line of JSON on `io` with the members `briareus` (`"serve"`), `protocol`,
`port`, and `token`. A parent process reads that line to connect.

With a stream as `lifetime`, the server closes when that stream reaches its end.
`briareus serve --exit-on-eof` passes the standard input. A parent process that keeps the
other end of that pipe open therefore stops the server when the parent ends, including
after a crash.
"""
function serve_command(design::Union{Nothing,AbstractString}, io::IO = stdout; port::Integer = 0,
                       lifetime::Union{Nothing,IO} = nothing)
    sess = design === nothing ? DesignSession() : load_design(design)
    s = serve_session(sess; port)
    lifetime === nothing || errormonitor(@async _close_at_end(s, lifetime))
    if design !== nothing && !endswith(lowercase(design), ".vrw")
        lock(s.lock) do
            s.presenter.session_path = abspath(design)
            _mark!(s.presenter.dirty, _DIRTY_OBSERVED)
        end
    end
    println(io, JSON.json(Dict{String,Any}("briareus" => "serve", "protocol" => PROTOCOL_VERSION, "port" => s.port,
                                           "token" => s.token)))
    flush(io)
    return s
end

# Read `input` to its end and close the server. A read error also ends the stream.
function _close_at_end(s::SessionServer, input::IO)
    try
        while !eof(input)
            readavailable(input)
        end
    catch
    end
    close(s)
    return
end

function _handle_message(s::SessionServer, client::ServerClient, message::AbstractString)
    request = try
        JSON.parse(message)
    catch
        nothing
    end
    request isa AbstractDict ||
        return _post(client, JSON.json(Dict{String,Any}("type" => "reply", "id" => nothing, "ok" => false,
                                                         "error" => "a request is a JSON object")))
    reply = Dict{String,Any}("type" => "reply", "id" => get(request, "id", nothing), "ok" => true, "result" => nothing)
    shutdown = get(request, "call", nothing) == "shutdown"
    lock(s.lock) do
        s.closed[] && return
        try
            shutdown || (reply["result"] = handle_request(s.presenter, s.view, request))
        catch err
            err isa InterruptException && rethrow()
            reply["ok"] = false
            reply["error"] = Controllers._errmsg(err)
        end
        _pump!(s)                                  # the changes reach the caller before the reply
        _post(client, JSON.json(reply))
    end
    shutdown && @async close(s)
    return
end
