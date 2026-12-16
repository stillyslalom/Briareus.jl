# This file tests the session server: the protocol messages and layer buffers without a
# socket, the HTTP and WebSocket endpoints with two clients, the window page, and a window
# scenario driven by a WebSocket client.

const ServerHTTP = BriareusGUI.HTTP
const ServerJSON = BriareusGUI.JSON

# A WebSocket client that keeps the state that a session server sends, as a frontend does.
mutable struct MirrorClient
    socket::Any
    properties::Dict{String,Any}
    rows::Dict{String,Any}
    layers::Dict{String,Any}
    domains::Vector{String}                        # the domain of each received change group
    views::Vector{Any}                             # the view messages
    replies::Dict{Any,Any}                         # by request id
    order::Vector{String}                          # the type of each message, in arrival order
    mistyped::Set{String}                          # the properties that the generated types do not describe
    next::Int
end

# Whether the JSON value `v` has the TypeScript type `type`.
function ts_matches(type::AbstractString, v)
    endswith(type, "[]") && return v isa AbstractVector && all(x -> ts_matches(type[1:end-2], x), v)
    return type == "string" ? v isa AbstractString : type == "boolean" ? v isa Bool :
           type == "number" ? v isa Real && !(v isa Bool) : false
end

function receive!(c::MirrorClient, m, types)
    push!(c.order, m["type"])
    typed(k, v) = haskey(types, k) && ts_matches(types[k], v) || push!(c.mistyped, k)
    if m["type"] == "state"
        foreach(p -> typed(p.first, p.second), pairs(m["properties"]))
        c.properties, c.rows, c.layers = Dict(m["properties"]), Dict(m["rows"]), Dict(m["layers"])
    elseif m["type"] == "changes"
        for (domain, x) in m["domains"]
            push!(c.domains, domain)
            foreach(p -> (typed(p.first, p.second); c.properties[p.first] = p.second), pairs(x["properties"]))
            foreach(p -> c.rows[p.first] = p.second, pairs(x["rows"]))
        end
        foreach(p -> c.layers[p.first] = p.second, pairs(m["layers"]))
    elseif m["type"] == "view"
        push!(c.views, m)
    elseif m["type"] == "reply"
        c.replies[m["id"]] = m
    end
    return
end

function wait_until(done; timeout = 300)
    t0 = time()
    while !done()
        time() - t0 > timeout && return false
        sleep(0.01)
    end
    return true
end

# Connect a client and wait for the state message.
function mirror_client(server, types)
    c = MirrorClient(nothing, Dict{String,Any}(), Dict{String,Any}(), Dict{String,Any}(), String[], Any[],
                     Dict{Any,Any}(), String[], Set{String}(), 0)
    @async try
        ServerHTTP.WebSockets.open(session_url(server)) do ws
            c.socket = ws
            for text in ws
                receive!(c, ServerJSON.parse(text), types)
            end
        end
    catch                                          # the server closed the connection
    end
    wait_until(() -> "state" in c.order; timeout = 60) || error("no state message from the session server")
    return c
end

# Send a request and wait for its reply.
function call(c::MirrorClient, name, args...; timeout = 300)
    id = (c.next += 1)
    ServerHTTP.WebSockets.send(c.socket, ServerJSON.json(Dict("id" => id, "call" => name, "args" => collect(Any, args))))
    wait_until(() -> haskey(c.replies, id); timeout) || error("no reply to $name from the session server")
    return c.replies[id]
end

# Whether the client's state equals the state message that a new client would receive.
function mirror_current(c::MirrorClient, server)
    m = lock(() -> ServerJSON.parse(ServerJSON.json(BriareusGUI.state_message(server.presenter, server.layers))),
             server.lock)
    return c.properties == m["properties"] && c.rows == m["rows"] && c.layers == m["layers"]
end

server_get(url; headers = Pair{String,String}[]) = ServerHTTP.get(url; headers, status_exception = false, retry = false)

# The header and the data bytes of an encoded layer.
function decode_layer(bytes::Vector{UInt8})
    n = Int(ltoh(reinterpret(UInt32, bytes[5:8])[1]))
    return ServerJSON.parse(String(bytes[9:8+n])), bytes[9+n:end]
end
layer_array(data, d, T) = collect(reinterpret(T, data[d["offset"]+1:d["offset"]+sizeof(T)*d["length"]]))

@testset "server: messages, layer buffers, and generated types (no socket)" begin
    G = BriareusGUI
    # A layer buffer: its header, alignment, and arrays.
    square = SceneTriangles(ScenePoint[(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)], NTuple{3,Int32}[(1, 2, 3), (1, 3, 4)],
                            SceneColor[(1, 0, 0, 1)])
    loose = SceneTriangles(ScenePoint[(0, 0, 0), (0, 2, 0), (0, 0, 2)])
    layer = (; square, loose, lines = SceneSegments(ScenePoint[(0, 0, 0), (0, 0, 1)], SceneColor[(0, 0, 1, 1), (0, 1, 0, 1)]),
             names = SceneLabels(ScenePoint[(1, 2, 3)], ["tcc"]), values = [0.5, NaN, 2.0], source = Int32[2, 0, 1],
             drawn = UInt8[1, 0], kind = :values, limits = (0.0, 2.0), components = [:wall, :capsule], label = "flux",
             target = (; hidden = 1))
    bytes = encode_layer(:body, 7, layer)
    header, data = decode_layer(bytes)
    f = header["fields"]
    @test bytes[1:4] == collect(G.LAYER_MAGIC) && (length(bytes) - length(data)) % 4 == 0
    @test header["layer"] == "body" && header["revision"] == 7 && !haskey(f, "target")
    arrays = [d for x in values(f) for d in (x["kind"] == "array" ? (x,) : values(x)) if d isa AbstractDict && haskey(d, "offset")]
    @test all(d -> d["offset"] % 4 == 0 && d["offset"] + d["length"] * d["size"] <= length(data), arrays)
    @test f["square"]["kind"] == "triangles" && f["square"]["positions"]["size"] == 3 &&
          layer_array(data, f["square"]["positions"], ScenePoint) == square.positions
    @test layer_array(data, f["square"]["faces"], NTuple{3,Int32}) == [(0, 1, 2), (0, 2, 3)]
    @test layer_array(data, f["square"]["normals"], ScenePoint) == fill((0f0, 0f0, 1f0), 4)
    @test layer_array(data, f["square"]["colors"], SceneColor) == square.colors && f["square"]["colors"]["size"] == 4
    @test f["loose"]["faces"]["length"] == 0 && layer_array(data, f["loose"]["normals"], ScenePoint) == fill((1f0, 0f0, 0f0), 3)
    @test f["lines"]["kind"] == "segments" && layer_array(data, f["lines"]["colors"], SceneColor) == layer.lines.colors
    @test f["names"]["kind"] == "labels" && f["names"]["texts"] == ["tcc"]
    v = layer_array(data, f["values"], Float32)
    @test f["values"]["kind"] == "array" && f["values"]["dtype"] == "float32" && v[[1, 3]] == [0.5f0, 2f0] && isnan(v[2])
    @test f["source"]["dtype"] == "int32" && layer_array(data, f["source"], Int32) == [2, 0, 1]
    @test f["drawn"]["dtype"] == "uint8" && layer_array(data, f["drawn"], UInt8) == [1, 0]
    @test f["kind"] == Dict("kind" => "value", "value" => "values") && f["limits"]["value"] == [0.0, 2.0] &&
          f["components"]["value"] == ["wall", "capsule"] && f["label"]["value"] == "flux"

    # the messages of a presenter: the state, and the changes by dirty domain
    sess = DesignSession(resolution = :coarse)
    layers = scene_layers(sess)
    sh = G.Presenter(sess)
    view = G.ServerView(layers)
    sh.view = view
    G.take_changes!(sh)
    state = G.state_message(sh, layers)
    @test state["type"] == "state" && state["protocol"] == G.PROTOCOL_VERSION &&
          Set(keys(state["rows"])) == Set(String.(keys(G._MODEL_ROWS))) &&
          Set(keys(state["layers"])) == Set(String.(SCENE_LAYERS)) && !any(startswith("_"), keys(state["properties"]))
    @test state["rows"]["treeModel"][1] == Dict(String(k) => getfield(sh.rows[:treeModel][1], k) for k in fieldnames(G.TreeItem))
    @test G.handle_request(sh, view, Dict("call" => "br_select", "args" => ["part:hohlraum"])) === nothing
    G.tick!(sh)
    changes = G.take_changes!(sh)
    m = G.changes_message(sh, changes, layers, (:highlight,))
    @test issubset(keys(m["domains"]), ("shell", String.(G.DIRTY_DOMAINS)...)) &&
          haskey(m["domains"]["selection"]["rows"], "partFieldModel") && haskey(m["domains"]["tree"]["rows"], "treeModel") &&
          m["layers"] == Dict("highlight" => layer_revision(layers, :highlight)) && isempty(m["reshow"])
    @test all(c -> c.domain in (:shell, G.DIRTY_DOMAINS...), changes) && any(c -> c.domain === :selection, changes)
    # a rejected edit asks the client to show the row again, counted from 0
    row = G.Change(:row, :windowModel, 2)
    @test row.domain === :shell && G.changes_message(sh, [row], layers, ())["reshow"] == [Dict("model" => "windowModel", "index" => 1)]

    # requests: the server's methods, and the errors of a bad request
    b = G.handle_request(sh, view, Dict("call" => "bounds"))
    @test b["target"]["radius"] ≈ scene_bounds(layers).target[2] && b["selection"]["radius"] > 0
    @test G.handle_request(sh, view, Dict("call" => "plot", "args" => ["flux_map"])) === nothing
    @test_throws ArgumentError G.handle_request(sh, view, Dict("call" => "plot", "args" => ["no_plot"]))
    @test_throws ArgumentError G.handle_request(sh, view, Dict("call" => "br_no_command"))
    @test_throws ArgumentError G.handle_request(sh, view, Dict("args" => []))
    pose = Dict("eye" => [0, 0, 50], "lookat" => [0, 0, 0], "up" => [0, 1, 0], "ortho" => true, "fov" => 25)
    @test G.view_camera(view) === nothing && G.handle_request(sh, view, Dict("call" => "camera", "args" => [pose])) === nothing
    @test G.view_camera(view) == (; eye = (0.0, 0.0, 50.0), lookat = (0.0, 0.0, 0.0), up = (0.0, 1.0, 0.0), ortho = true,
                                  turntable = true, fov = 25.0)
    # a surface pick along a ray, and a beam pick near a pixel of an orthographic view
    hit = G.handle_request(sh, view, Dict("call" => "pick", "args" => [[0, -40, 0.3], [0, 1, 0], Dict("select" => true)]))
    @test hit["kind"] == "surface" && hit["triangle"] > 0 && hit["distance"] > 30 && sess.view.selection[] == hit["id"]
    miss = G.handle_request(sh, view, Dict("call" => "pick", "args" => [[0, -40, 30], [0, 1, 0]]))
    @test miss == Dict("kind" => "none", "id" => "", "triangle" => 0, "beam" => 0, "distance" => nothing, "point" => nothing) &&
          sess.view.selection[] == hit["id"]
    matrix = zeros(16)
    matrix[1] = matrix[10] = 1 / 20                # x to the right and z up, over a 40 mm wide view
    matrix[16] = 1
    project = G._projection(matrix, (400, 400))
    @test all(project((10.0, 3.0, -5.0)) .≈ (300.0, 250.0))
    # the pointer ray through the middle of a drawn ray, along the view direction (+y)
    ray = scene_layer(layers, :beams).rays.positions
    mid = (ray[1] .+ ray[2]) ./ 2
    pixel = collect(project(mid))
    options = Dict("pixel" => pixel, "matrix" => matrix, "viewport" => [400, 400])
    beam = G.handle_request(sh, view, Dict("call" => "pick", "args" => [[mid[1], mid[2] - 200, mid[3]], [0, 1, 0], options]))
    @test beam["kind"] == "beam" && beam["beam"] > 0 && startswith(beam["id"], "beam:")
    # the readout under the pointer: the text of a pick, on request
    said(origin, more = Dict{String,Any}()) =
        G.handle_request(sh, view, Dict("call" => "pick", "args" => [origin, [0, 1, 0], merge(more, Dict("describe" => true))]))
    b0 = sess.beams.beams[][beam["beam"]]
    # the hit point in chamber coordinates, as numbers and in the readout
    @test hit["point"] ≈ [0, -40, 0.3] + hit["distance"] * [0, 1, 0] rtol = 1e-14
    @test said([0, -40, 0.3])["text"] == "Wall, at " * point_text(hit["point"])
    @test !haskey(beam, "text") && said([0, -40, 30])["text"] == "" &&
          startswith(said([mid[1], mid[2] - 200, mid[3]], options)["text"],
                     string(b0.name, ", group ", sess.beams.cluster[][beam["beam"]], ", port θ "))

    # view commands: the overlays in the layers, the others as messages
    G.with_presenter(() -> (G.br_fit_all(); G.br_look_from_port("80", "225")), sh)
    @test [(v["command"], v["args"]) for v in view.outbox] == [("fit_all", []), ("look_from_port", [80.0, 225.0])]
    r0 = layer_revision(layers, :comparison)
    @test G.view_command!(view, :clear_comparison) === nothing && layer_revision(layers, :comparison) == r0 + 1 &&
          length(view.outbox) == 2
    # a look along a beam carries the beam's direction and aim; without a beam selected
    # there is nothing to send
    G.with_presenter(() -> (G.br_select("target"); G.br_look_along_beam()), sh)
    @test length(view.outbox) == 2
    G.with_presenter(() -> (G.br_select(beam["id"]); G.br_look_along_beam()), sh)
    b1 = sess.beams.beams[][beam["beam"]]
    look = view.outbox[end]
    @test look["command"] == "look_along_beam" && look["args"] == [] &&
          look["options"]["direction"] == collect(Briareus.direction(b1)) &&
          look["options"]["center"] == collect(b1.aim) && look["options"]["radius"] == sess.target.target[].scale
    # a look from a line of sight: toward the center of its field, fitted to at least 1 mm
    line = Briareus.SightLine("los", 90.0, 0.0; field_of_view = 0.2, center = Briareus.Vec3(0.0, 0.0, 1.0))
    G.view_command!(view, :look_from_sight, line)
    look = view.outbox[end]
    @test look["command"] == "look_from_sight" && look["args"] == [] && look["options"]["radius"] == 1.0 &&
          look["options"]["center"] == [0.0, 0.0, 1.0] && look["options"]["direction"] == collect(-line.axis)
    G.view_command!(view, :look_from_sight, line; radius = 3.5)
    @test view.outbox[end]["options"]["radius"] == 3.5
    # The view from an instrument fits its field of view. A line of sight without width
    # has no field, so the view fits the whole target and the status shows no area.
    whole = 1.2 * sess.target.target[].scale
    G.with_presenter(() -> G.br_look_from_diagnostic("nif_sxi_upper"), sh)
    look = view.outbox[end]
    @test look["command"] == "look_from_sight" &&
          look["options"]["radius"] == min(2 * Briareus.sight_line("nif_sxi_upper").radius, whole) &&
          occursin("Visible observed and foil area", sess.status[])
    G.with_presenter(() -> G.br_look_from_diagnostic("nif_ntof_spec_e"), sh)
    look = view.outbox[end]
    @test look["options"]["radius"] == whole &&
          look["options"]["direction"] ≈ collect(-Briareus.port_vector(Briareus.port_angles(:nif, "P90-174")...)) &&
          endswith(sess.status[], "field of view not specified). Observing capsule, hohlraum. Line of sight crosses no other part.")
    @test [split(s, "\t"; keepempty = true)[3] for s in G.with_presenter(G.br_diagnostic_sights, sh)] ==
          [r.group for r in diagnostic_sights(sess)]
    G.view_command!(view, :clear_sight)
    resize!(view.outbox, 2)

    # The file in the repository is the generated source, and it declares every command,
    # row type, and property.
    ts = typescript_protocol()
    @test replace(read(G.TYPESCRIPT_PROTOCOL_PATH, String), "\r\n" => "\n") == ts
    types = G.property_types()
    @test all(n -> occursin("\n  $n: [", ts), G.COMMANDS) && all(k -> occursin("\n  $k: ", ts), keys(types)) &&
          all(R -> occursin("export interface $(nameof(R)) {", ts), values(G._MODEL_ROWS))
    @test occursin("  br_export_plot: [name: CommandArg, url: CommandArg, key?: CommandArg, frame?: CommandArg];", ts) &&
          occursin("  title: string;", ts) && occursin("  where_: string;", ts) && !("unknown" in values(types))
    @test all(p -> ts_matches(types[p.first], p.second), pairs(state["properties"]))
end

@testset "server: the token, the layer endpoint, and two clients" begin
    G = BriareusGUI
    sess = DesignSession(resolution = :coarse)
    server = serve_session(sess)
    types = G.property_types()
    try
        base = "http://127.0.0.1:$(server.port)"
        @test isopen(server) && server.port > 0 && length(server.token) == 64 && sess.spawn[]
        @test server_get(base * "/layer/body").status == 401 && server_get(base * "/layer/body?token=wrong").status == 401
        @test server_get(base * "/layer/body"; headers = ["Authorization" => "Bearer " * server.token]).status == 200
        @test server_get(base * "/layer/no_layer?token=" * server.token).status == 404 &&
              server_get(base * "/other?token=" * server.token).status == 404
        @test_throws Exception ServerHTTP.WebSockets.open(ws -> nothing, "ws://127.0.0.1:$(server.port)/session")
        r = server_get(layer_url(server, :body))
        etag = ServerHTTP.header(r, "ETag")
        @test r.status == 200 && r.body == lock(() -> layer_buffer(server.layers, :body), server.lock) &&
              etag == "\"$(layer_revision(server.layers, :body))\"" &&
              ServerHTTP.header(r, "Access-Control-Allow-Origin") == "*"
        @test server_get(layer_url(server, :body); headers = ["If-None-Match" => etag]).status == 304

        # Two clients share the presenter. The changes that a request causes reach both
        # clients, and they reach the caller before the reply.
        a, b = mirror_client(server, types), mirror_client(server, types)
        @test mirror_current(a, server) && mirror_current(b, server) && a.properties["title"] == b.properties["title"]
        reply = call(a, "br_select", "part:hohlraum")
        @test reply["ok"] && reply["result"] === nothing && a.order[end-1:end] == ["changes", "reply"] &&
              "selection" in a.domains && any(r -> r["selected"] && r["id"] == "part:hohlraum", a.rows["treeModel"])
        @test wait_until(() -> mirror_current(b, server); timeout = 30) && a.rows["partFieldModel"] == b.rows["partFieldModel"] &&
              !isempty(b.rows["partFieldModel"]) && isempty(b.replies)
        # an edit rebuilds the target on a worker, and the body layer's new revision follows
        body = a.layers["body"]
        @test call(b, "br_edit_part", "length", "10.0")["ok"]
        @test wait_until(() -> a.layers["body"] > body && lock(() -> target_ready(sess.target), server.lock); timeout = 120)
        header, data = decode_layer(server_get(layer_url(server, :body)).body)
        @test header["revision"] == a.layers["body"] && sess.target.parts[][1].values[:length] == 10.0 &&
              header["fields"]["component"]["length"] == length(sess.target.target[].tri_comp)
        # a command reports a rejected edit in the status line, and a bad request in its reply
        @test call(a, "br_edit_part", "length", "-1")["ok"] && sess.target.parts[][1].values[:length] == 10.0
        bad = call(a, "br_no_command")
        @test !bad["ok"] && occursin("no command or method \"br_no_command\"", bad["error"])
        @test !call(a, "br_select")["ok"]                        # an argument is missing
        ServerHTTP.WebSockets.send(a.socket, "not json")
        @test wait_until(() -> haskey(a.replies, nothing); timeout = 30) && !a.replies[nothing]["ok"]
        @test call(a, "br_fit_all")["ok"] && a.views[end]["command"] == "fit_all" &&
              wait_until(() -> !isempty(b.views); timeout = 30)
        @test wait_until(() -> mirror_current(a, server) && mirror_current(b, server); timeout = 60)
        @test isempty(a.mistyped) && isempty(b.mistyped)

        # the shutdown request stops the server and restores the session's job settings
        @test call(a, "shutdown")["ok"]
        wait(server)
        @test !isopen(server) && !sess.spawn[] && isempty(server.clients)
        @test_throws Exception ServerHTTP.get(layer_url(server, :body); retry = false, connect_timeout = 2, readtimeout = 2)
    finally
        close(server)
    end
end

@testset "server: the serve command" begin
    G = BriareusGUI
    mktempdir() do dir
        file = joinpath(dir, "design.briar.toml")
        saved = DesignSession(resolution = :coarse)
        edit_part!(saved.target, 1, :length, "10.4")
        save_session(file, saved)
        io = IOBuffer()
        server = G.serve_command(file, io)
        try
            # the ready line gives a parent process the port and the token
            ready = ServerJSON.parse(String(take!(io)))
            @test ready == Dict("briareus" => "serve", "protocol" => G.PROTOCOL_VERSION, "port" => server.port,
                                "token" => server.token)
            c = mirror_client(server, G.property_types())
            @test server.presenter.sess.target.parts[][1].values[:length] == 10.4 &&
                  server.presenter.session_path == abspath(file) && occursin("design", c.properties["title"])
            @test call(c, "shutdown")["ok"]
            wait(server)
            @test !isopen(server)
        finally
            close(server)
        end
    end
    # a server with a lifetime stream stays open while the stream is open and closes at its end
    input = Base.BufferStream()
    server = G.serve_command(nothing, IOBuffer(); lifetime = input)
    try
        write(input, "ignored")
        sleep(0.2)
        @test isopen(server)
        close(input)
        @test timedwait(() -> !isopen(server), 30) === :ok
        wait(server)
    finally
        close(server)
    end
end

@testset "server: the window page" begin
    G = BriareusGUI
    page = mktempdir()
    write(joinpath(page, "index.html"), "<!doctype html><title>Briareus</title>")
    mkpath(joinpath(page, "assets"))
    write(joinpath(page, "assets", "index.js"), "export {};")
    write(joinpath(dirname(page), "secret.txt"), "not served")
    @test_throws ArgumentError serve_session(DesignSession(resolution = :coarse); page = mktempdir())
    server = serve_session(DesignSession(resolution = :coarse); page)
    get(path) = ServerHTTP.get(string("http://127.0.0.1:", server.port, path); status_exception = false, retry = false)
    try
        url = page_url(server)
        @test url == string("http://127.0.0.1:", server.port, "/?port=", server.port, "&token=", server.token)
        # the page's files without the token; the session's layers still need it
        r = get("/")
        @test r.status == 200 && occursin("Briareus", String(r.body)) &&
              startswith(ServerHTTP.header(r, "Content-Type"), "text/html")
        r = get("/assets/index.js")
        @test r.status == 200 && startswith(ServerHTTP.header(r, "Content-Type"), "text/javascript")
        @test get("/assets/absent.js").status == 404 && get("/../secret.txt").status == 404 &&
              get("/assets/%2e%2e/%2e%2e/secret.txt").status == 404
        @test get("/layer/body").status == 401
        @test ServerHTTP.get(layer_url(server, :body); retry = false).status == 200
        # The bare `briareus` command stops the server once its last client has gone.
        watcher = @async G._close_when_unused(server; grace = 0.3, poll = 0.05)
        sleep(0.5)
        @test isopen(server)                           # no client yet
        c = mirror_client(server, G.property_types())
        sleep(0.3)
        close(c.socket)
        @test timedwait(() -> !isopen(server), 30) === :ok
        wait(watcher)
    finally
        close(server)
    end
    # without a page, the server answers only the session's paths
    server = serve_session(DesignSession(resolution = :coarse))
    try
        @test ServerHTTP.get(string("http://127.0.0.1:", server.port, "/"); status_exception = false,
                             retry = false).status == 401
        @test_throws ArgumentError page_url(server)
    finally
        close(server)
    end
end

# A window scenario driven by one client. The client sends each command as a request and
# checks the state that the server sent, and the session where the scenario checks the
# design. For the camera and the drawings, the client sends a `pick`, `camera`, or `plot`
# request, reads a `view` message, or fetches a layer.
@testset "server: the window scenario over a WebSocket" begin
    G = BriareusGUI
    s = DesignSession(resolution = :coarse)
    server = serve_session(s)
    seen = Symbol[]
    files = mktempdir()
    sst = joinpath(files, "pointing.csv")
    talis_csv = joinpath(files, "talis.csv")
    session_file = joinpath(files, "design.briar")
    reference_csv = joinpath(files, "reference.csv")
    retuned_csv = joinpath(files, "retuned.csv")
    target_stl = joinpath(files, "target.stl")
    truth(f) = lock(f, server.lock)                     # read or edit the session between the server's ticks
    settled(f; timeout = 600) = wait_until(() -> truth(f); timeout)
    shown(f; timeout = 60) = wait_until(f; timeout)     # the client has received a state
    see(name, ok) = ok ? push!(seen, name) : @info "server scenario: failed stage" name
    t0 = time()
    try
        c = mirror_client(server, G.property_types())
        cmd(name, args...) = (r = call(c, name, args...); r["ok"] || error("$name: $(r["error"])"); r["result"])
        layer(name) = decode_layer(server_get(layer_url(server, name)).body)
        last_views(n) = [v["command"] for v in last(c.views, n)]
        inner_quad() = truth() do
            q = first(b.quad for b in s.beams.beams[] if b.group === :inner23)
            count(b -> b.quad == q, s.beams.beams[])
        end

        # the hohlraum and two diagnostic windows
        cmd("br_select", "part:hohlraum")
        cmd("br_edit_part", "length", "10.0")
        cmd("br_add_window")                                   # closed, at φ = 90°
        cmd("br_add_window")                                   # at φ = 270°
        cmd("br_edit_window", 1, "phi", "60")
        cmd("br_window_open", 2, true)
        cmd("br_edit_window", 2, "z", "9")                     # off the wall, so rejected
        see(:target, truth(() -> s.target.parts[][1].values[:length] == 10.0))
        see(:windows, length(c.rows["windowModel"]) == 2 && truth() do
            ws = hohlraum_windows(s.target)
            ws[1].phi == 60 && ws[2].z == 0 && ws[2].open && occursin("past the end", s.target.error[])
        end)
        # a shield disk above the top LEH, edited from the inspector
        cmd("br_add_part", "disk")
        name = truth(() -> String(s.target.parts[][end].name))
        cmd("br_edit_part", "z", "7.5")
        cmd("br_edit_part", "r1", "2.5")
        cmd("br_edit_part", "r1", "-1")                        # rejected
        see(:part, any(r -> r["id"] == "part:" * name, c.rows["treeModel"]) && truth() do
            p = s.target.parts[][end]
            s.view.selection[] == "part:" * name && p.values[:z] == 7.5 && p.values[:r1] == 2.5 && !isempty(s.target.error[])
        end)
        # Placement steps face the part toward TCC and then place it 6 mm from TCC. A step
        # that undoes the facing is refused.
        cmd("br_step_add", findfirst(==(:facing), PART_STEP_KINDS) - 1)
        cmd("br_step_add", findfirst(==(:distance), PART_STEP_KINDS) - 1)
        cmd("br_step_edit", 2, "distance", "6")
        cmd("br_step_add", findfirst(==(:coincident), PART_STEP_KINDS) - 1)
        cmd("br_step_edit", 3, "px", "1")
        refused = truth(() -> occursin("conflicts", s.target.error[]))
        cmd("br_edit_mesh", "h", "0.5")
        see(:mesh, truth(() -> s.target.resolution[] === :custom && s.target.mesh[].h == 0.5))
        cmd("br_set_resolution", "coarse")
        see(:steps, refused && count(r -> r["kind"] == "head", c.rows["stepModel"]) == 3 && truth() do
            p = s.target.parts[][end]
            F = part_frames(s.target)[p.name]
            length(p.steps) == 3 && isapprox(F.origin, Briareus.Vec3(0, 0, 6); atol = 1e-12) &&
                isapprox(F.R[:, 3], Briareus.Vec3(0, 0, 1); atol = 1e-12)
        end)
        n_parts = truth(() -> length(s.target.parts[]))
        cmd("br_remove_selected")
        see(:remove, truth(() -> length(s.target.parts[]) == n_parts - 1 && s.view.selection[] == "target" &&
                                 !any(p -> String(p.name) == name, s.target.parts[])))

        # Select a quad from the tree, show the table per group, and run a VisRad round trip.
        cmd("br_toggle_expand", "group:inner23")
        cmd("br_select", "group:inner23")
        cmd("br_edit_node", "z", "3.0")
        q = truth(() -> first(b.name for b in s.beams.beams[] if b.group === :inner23))
        cmd("br_tree_on", "beam:" * q, false)
        see(:tree_beams, truth() do
            bs = s.beams.beams[]
            s.view.selection[] == "group:inner23" && count(!, s.beams.enabled[]) == 1 &&
                abs(bs[findfirst(b -> b.group === :inner23, bs)].aim[3]) ≈ 3.0
        end)
        cmd("br_set_grouping", "group")
        cmd("br_export_sst", sst)
        row = truth(() -> findfirst(r -> r.enabled === true, beam_rows(s.beams)))
        z = truth(() -> beam_rows(s.beams)[row].z)
        cmd("br_edit_beam", row, "z", "4.0")
        cmd("br_import_sst", sst)
        see(:visrad, isfile(sst) && truth(() -> beam_rows(s.beams)[row].z ≈ z && count(!, s.beams.enabled[]) == 1 &&
                                                !isempty(s.beams.warnings[])))
        cmd("br_tree_on", "beams", true)
        cmd("br_beam_style", "volumes")
        cmd("br_select", "beams")
        header, _ = layer(:beams)
        see(:volumes, truth(() -> all(s.beams.enabled[])) && c.properties["beamStyle"] == "volumes" &&
                      header["fields"]["style"]["value"] == "volumes" && header["fields"]["volumes"]["positions"]["length"] > 0)

        # a standard view as a message, and a pick that selects the surface under a ray
        cmd("br_beam_style", "rays")
        cmd("br_select", "")
        cmd("br_standard_view", "front")
        settled(() -> target_ready(s.target))
        hit = cmd("pick", [0, -40, 0.3], [0, 1, 0], Dict("select" => true))
        see(:pick, c.views[end]["command"] == "standard_view" && c.views[end]["args"] == ["front"] &&
                   hit["kind"] == "surface" && count(r -> r["selected"], c.rows["treeModel"]) == 1 &&
                   truth(() -> s.view.selection[] == hit["id"] && (startswith(hit["id"], "comp:") || startswith(hit["id"], "part:"))))
        cmd("br_fit_all")
        cmd("br_set_cutaway", true)
        # Coloring by the laser computes the drive on request, and the coloring layer then
        # holds one value per target triangle.
        coloring = c.layers["coloring"]
        cmd("br_set_color", "laser")
        see(:drive, settled(() -> s.drive.result[] !== nothing && !s.drive.evaluating[]) && truth(() -> s.drive.scenario[] !== nothing))
        see(:field, shown() do
            c.layers["coloring"] > coloring || return false
            header, data = layer(:coloring)
            f = header["fields"]
            f["kind"]["value"] == "values" && f["values"]["length"] == truth(() -> length(s.target.target[].tri_comp)) &&
                any(>(0), layer_array(data, f["values"], Float32))
        end)
        # a locked range on a logarithmic scale arrives with the layer, and the automatic
        # linear scale returns
        cmd("br_color_limits", "1e13", "4e14")
        cmd("br_color_log", true)
        see(:scale, shown() do
            f = layer(:coloring)[1]["fields"]
            f["limits"]["value"] == [1e13, 4e14] && f["locked"]["value"] === true && f["log"]["value"] === true &&
                f["adjustable"]["value"] === true && f["scale"]["value"] == ["1×10¹³", "6.32×10¹³", "4×10¹⁴"]
        end)
        cmd("br_color_limits", "", "")
        cmd("br_color_log", false)
        see(:autoscale, shown() do
            f = layer(:coloring)[1]["fields"]
            f["locked"]["value"] === false && f["log"]["value"] === false && f["limits"]["value"][1] == 0
        end)
        cmd("br_select", "task:drive")
        see(:map, cmd("plot", "flux_map") isa AbstractDict)

        # the optimization with the capsule keep-out
        cmd("br_set_color", "component")
        cmd("br_select", "task:optimize")
        cmd("br_opt_edit", "iterations", "6")
        cmd("br_opt_edit", "max_evaluations", "40")
        cmd("br_opt_start")
        settled(() -> !s.optimize.running[] && s.optimize.result[] !== nothing)
        r = truth(() -> s.optimize.result[])
        see(:optimize, r.iterations <= 6 && r.evaluations <= 40)
        see(:capsule, r.after.capsule_clearance > -0.05)
        cmd("br_opt_accept")
        see(:applied, truth(() -> s.optimize.result[].applied))
        # the clearance check of two quads (the check takes about a second per beam)
        cmd("br_set_grouping", "quad")
        foreach(i -> cmd("br_set_beam_on", i, i <= 2), 1:48)
        cmd("br_select", "task:clearance")
        cmd("br_rv_start")
        settled(() -> !s.review.running[] && s.review.report[] !== nothing)
        see(:clearance, shown(() -> length(c.rows["clearModel"]) == 2 * truth(() -> length(s.review.hardware[]))) &&
                        truth(() -> s.view.beam_color[] === :clearance))
        # TaLIS rows, the slice for a 1ω row, and the keep-out map.
        cmd("br_select", "task:talis")
        cmd("br_tl_edit", "tolerance", "0.4")
        cmd("br_tl_start")
        settled(() -> !s.talis.running[] && s.talis.report[] !== nothing)
        see(:talis, truth(() -> s.talis.report[].settings.tolerance == 0.4) && shown() do
            !isempty(c.rows["talisModel"]) && !isempty(c.rows["ruleModel"]) && !isempty(c.rows["noteModel"]) &&
                c.rows["noteModel"][1]["kind"] == "tolerance"
        end)
        i1 = truth(() -> findfirst(x -> x.rule === :clearance_1w, talis_rows(s.talis)))
        i1 === nothing || cmd("br_tl_focus", i1 - 1)
        cmd("br_cm_radius", "40")
        cmd("br_cm_show", true)
        see(:slice, shown() do
            p = c.properties
            occursin("\"window\":[", p["tlSlice"]) && p["tlSliceText"] != "" && p["cmShown"] && startswith(p["cmText"], "Sphere (radius 40 mm")
        end)
        see(:plots, haskey(cmd("plot", "slice"), "window") && haskey(cmd("plot", "corridor"), "fills") &&
                    layer(:corridor)[1]["fields"]["triangles"]["positions"]["length"] > 0)
        cmd("br_cm_show", false)
        focus = truth(() -> s.talis.focus[])
        focus === nothing || cmd("br_tl_focus", focus.index - 1)
        cmd("br_tl_export", talis_csv)
        see(:talis_csv, isfile(talis_csv))
        cmd("br_select", "group:outer44")
        cmd("br_look_along_beam")
        cmd("br_projection", true)
        see(:along_beam, last_views(2) == ["look_along_beam", "projection"] && c.views[end]["args"] == [true])

        # a backlighter group from two Ctrl-selected quads, pointed at one point
        cmd("br_projection", false)
        cmd("br_tree_on", "beams", true)
        q1, q2 = truth(() -> first([b.name for b in s.beams.beams[] if b.group === :outer50], 2))
        cmd("br_select", "beam:" * q1)
        cmd("br_select_add", "beam:" * q2)
        cmd("br_set_cluster", "backlighter")
        grouped = truth(() -> s.view.selection[] == "group:backlighter" && length(node_beams(s.beams, "group:backlighter")) == 2)
        cmd("br_edit_node", "aim_x", "6.0")
        cmd("br_edit_node", "aim_z", "0.0")
        # The preset aims both quads in the frame of the top entrance hole, so the edit is
        # in that frame.
        see(:group, grouped && truth() do
            aims = s.beams.aim_local[]
            all(i -> aims[i] ≈ Briareus.Vec3(6.0, aims[i][2], 0.0), node_beams(s.beams, "group:backlighter"))
        end)
        # A split quad, a saved session, and undo. Each request is one undo step, so the
        # defocus edit and the split take two steps.
        q = truth(() -> first(b.name for b in s.beams.beams[] if b.group === :inner23))
        cmd("br_select", "beam:" * q)
        cmd("br_split_quads", "")                              # the selected quad
        see(:split, inner_quad() == 4 && truth(() -> startswith(s.view.selection[], "quad:")))
        cmd("br_edit_node", "defocus", "0.5")
        cmd("br_save_session", session_file, false)
        cmd("br_undo")
        split_kept = inner_quad() == 4
        cmd("br_undo")
        see(:undo, split_kept && inner_quad() == 1 && c.properties["canRedo"])
        cmd("br_redo")
        cmd("br_redo")
        see(:redo, inner_quad() == 4)
        # a change, then the saved session back
        cmd("br_select", "part:hohlraum")
        cmd("br_edit_part", "length", "11.0")
        cmd("br_open_session", session_file)
        see(:session, inner_quad() == 4 && truth(() -> s.target.parts[][1].values[:length] == 10.0 &&
                                                       server.presenter.session_path == session_file))

        # An x-ray image down the axis, from the camera that the client reports. The drive
        # is stale after the load, so the command computes it first.
        cmd("br_standard_view", "top")
        cmd("camera", Dict("eye" => [0, 0, 60], "lookat" => [0, 0, 0], "up" => [0, 1, 0], "ortho" => true, "fov" => 30))
        cmd("br_xray_image")
        see(:xray, settled(() -> s.drive.image[] !== nothing && !s.drive.building[] && !s.drive.evaluating[]) &&
                   truth(() -> count(isfinite, s.drive.image[].values) > 100) && cmd("plot", "xray_image") isa AbstractDict)
        # a cut half the shell wide, and the view from a port
        cmd("br_cut_width", 180)
        cmd("br_look_from_port", "80", "225")                  # into the cut
        see(:port, c.views[end]["command"] == "look_from_port" && c.views[end]["args"] == [80.0, 225.0] &&
                   startswith(c.properties["status"], "Looking from the port") &&
                   truth(() -> s.view.cut_width[] == 180 && s.view.cutaway[]))

        # a retune to a reference drive with bundle 31 down, on a worker
        truth() do
            bs = s.beams.beams[]
            pulses = cone_fraction_pulses(bs, [0.0, 1.0, 3.0, 4.0], [0.0, 100.0, 300.0, 0.0], [0.3, 0.3, 0.25, 0.25])
            write_pulse_table(reference_csv, pulses)
            s.beams.enabled[] = [nif_bundle(b) != "31" for b in bs]
        end
        cmd("br_retune", reference_csv, retuned_csv, "quad", "1.5", "0", "auto", "reference", "", true)
        see(:retune_started, truth(() -> s.drive.retune_running[] || isfile(retuned_csv)))
        settled(() -> !s.drive.retune_running[])
        see(:retune, isfile(retuned_csv) && truth(() -> occursin("quad powers", s.drive.retune_status[]) &&
                                                         s.time.pulses[].label == "retuned.csv" && s.time.chart[] === :retune) &&
                     shown(() -> c.properties["retuneStatus"] == truth(() -> s.drive.retune_status[]) &&
                                 c.properties["timeChart"] == "retune"))
        # the shape of N221204 and its history, with a second Dante
        cmd("br_time_shape")
        cmd("br_time_diagnostic", "nif_dante1_2012", true)
        cmd("br_time_run")
        see(:history_started, truth(() -> s.time.running[]))
        settled(() -> !s.time.running[] && s.time.history[] !== nothing)
        cmd("br_time_step", truth(() -> argmax(s.time.history[].Tr)))      # the peak, in the 3D view
        see(:history, truth(() -> s.view.color[] !== :component) && shown() do
            label = truth(() -> time_label(s))
            c.properties["timeMode"] == "history" && startswith(label, "t = ") &&
                c.properties["timeValue"] == label[5:end-3] &&
                count(r -> r["first"], c.rows["diagModel"]) == truth(() -> length(diagnostic_instruments(s))) &&
                count(r -> r["ticked"], c.rows["diagModel"]) == 2
        end)
        see(:time_chart, !isempty(cmd("plot", "time_chart")["left"]["series"]) &&
                         !isempty(cmd("plot", "time_chart", Dict("chart" => "energy"))["left"]["series"]))
        # One scrub of the time bar reaches every view of the history: a single group of
        # changes carries the 3D view's coloring and the bar's properties, and the time
        # chart and the diagnostics chart then have their cursors at the same time.
        k = truth(() -> (n = argmax(s.time.history[].Tr); n > 1 ? n - 1 : n + 1))
        t = truth(() -> s.time.history[].time[k])
        coloring, received = c.layers["coloring"], length(c.order)
        cmd("br_time_step", k)
        see(:scrub, count(==("changes"), c.order[received+1:end]) == 1 && c.layers["coloring"] > coloring &&
                    c.properties["timeStep"] == k && c.properties["timeTimes"][k] == t &&
                    c.properties["timeMode"] == "history" &&
                    length(c.properties["timePower"]) == c.properties["timeSteps"] &&
                    maximum(c.properties["timePower"]) > 0 &&
                    cmd("plot", "time_chart")["cursor"] == t &&
                    cmd("plot", "time_chart", Dict("chart" => "diagnostics"))["cursor"] == t)
        # the bar's entry field sets the time from text, and the session shows the nearest step
        cmd("br_time_at", string(truth(() -> s.time.history[].time[end]) + 1))
        see(:time_at, c.properties["timeStep"] == c.properties["timeSteps"] &&
                      c.properties["timeValue"] == truth(() -> time_label(s))[5:end-3])
        cmd("br_time_mode", "beams")
        see(:time_beams, truth(() -> time_label(s) == "") && c.properties["timeMode"] == "beams")
        # no parts, then a sphere; File ▸ Export target as STL; beams that are off hidden
        cmd("br_new_target", "empty")
        truth(() -> isempty(s.target.parts[])) && cmd("br_add_part", "sphere")
        see(:custom, truth(() -> [p.name for p in s.target.parts[]] == [:sphere_1]) &&
                     shown(() -> !c.properties["hasHohlraum"] && isempty(c.rows["windowModel"])))
        cmd("br_export_stl", target_stl)
        cmd("br_show_off", false)
        see(:stl, isfile(target_stl) && truth(() -> !s.view.show_off[]))

        # The client's state equals a new client's state, every property has its generated
        # type, and the changes arrived under the dirty domains that the scenario edits.
        @test wait_until(() -> mirror_current(c, server); timeout = 120)
        @test isempty(c.mistyped)
        @test issubset(c.domains, ("shell", String.(G.DIRTY_DOMAINS)...)) &&
              issubset(("shell", "tree", "selection", "beams", "drive", "time", "optimize", "review", "talis", "view"), c.domains)
        cmd("shutdown")
        wait(server)
    finally
        close(server)
    end
    @info "server scenario" seconds = round(time() - t0; digits = 1)
    expected = [:target, :windows, :part, :mesh, :steps, :remove, :tree_beams, :visrad, :volumes, :pick, :drive, :field,
                :scale, :autoscale, :map, :optimize, :capsule, :applied, :clearance, :talis, :slice, :plots, :talis_csv, :along_beam, :group,
                :split, :undo, :redo, :session, :xray, :port, :retune_started, :retune, :history_started,
                :history, :time_chart, :scrub, :time_at, :time_beams, :custom, :stl]
    seen == expected || @info "server scenario stages" missing = setdiff(expected, seen) extra = setdiff(seen, expected)
    @test seen == expected
    @test !s.spawn[]                                 # restored when the server closed
end
