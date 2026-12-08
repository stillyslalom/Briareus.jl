# The precompile run of the release build (build.jl): what it runs is compiled into the
# system image, so a first call of each command needs no compilation. It runs every
# headless command of `briareus` on a starter design and on a copy with one beam moved, in
# a temporary folder.

using BriareusGUI, BriareusGUI.Controllers, BriareusGUI.Briareus
const A = BriareusGUI

mktempdir() do dir
    sess = DesignSession(resolution = :coarse)
    a = joinpath(dir, "a.briar")
    save_session(a, sess)
    bs = sess.beams.beams[]
    set_beams!(sess.beams, [k == 1 ? remake(b; power = 0.9 * b.power) : b for (k, b) in enumerate(bs)])
    b = joinpath(dir, "b.briar")
    save_session(b, sess)
    out(name) = joinpath(dir, name)
    redirect_stdout(devnull) do
        A._main(["--help"])
        A._main(["talis", a, "--out", out("talis.csv"), "--json"])
        A._main(["review-1w", a, "--out", out("review"), "--json"])
        A._main(["roe", a, "--out", out("roe"), "--json"])
        A._main(["diff", a, b, "--out", out("diff"), "--json"])
        script = out("script.jl")
        write(script, "sess = DesignSession(resolution = :coarse); save_session(ARGS[1], sess)\n")
        A._main(["run", script, out("c.briar")])
    end
    # `briareus serve`: start the server as the command does, fetch two layers, and run
    # requests over the WebSocket until the shutdown request stops the server.
    HTTP, JSON = A.HTTP, A.JSON
    c = A.parse_command(["serve", a, "--port", "0"])
    server = A.serve_command(c.files[1], IOBuffer(); port = c.port)
    server.page === nothing || HTTP.get(string("http://127.0.0.1:", server.port, "/"))
    HTTP.get(layer_url(server, :body))
    HTTP.get(layer_url(server, :coloring))
    HTTP.WebSockets.open(session_url(server)) do ws
        HTTP.WebSockets.receive(ws)
        requests = (("br_select", ["part:hohlraum"]), ("br_edit_part", ["length", "10.0"]), ("bounds", []),
                    ("pick", [[0, -40, 0.3], [0, 1, 0]]), ("plot", ["flux_map"]), ("shutdown", []))
        for (id, (name, args)) in enumerate(requests)
            HTTP.WebSockets.send(ws, JSON.json(Dict("id" => id, "call" => name, "args" => args)))
        end
        foreach(identity, ws)                      # read until the server closes the connection
    end
    wait(server)
end
