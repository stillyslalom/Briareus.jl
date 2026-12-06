# Measures the session server of a built `briareus` (build.jl). The built application runs
# this script, so the measured code is the code in the system image:
#
#     build/Briareus/bin/briareus run dev/release/serve_check.jl build/Briareus/bin/briareus
#
# The script starts `briareus serve` three times and prints the time from the process
# start to the ready line and to the state message. It then serves a disk meshed into
# at least 150,000 triangles and prints the time of an HTTP request for the body layer
# (positions, normals, and component ids) and for the coloring layer (one value per
# triangle).

const HTTP, JSON = BriareusGUI.HTTP, BriareusGUI.JSON
const exe = ARGS[1]

for k in 1:3
    t0 = time()
    process = open(`$exe serve`)
    info = JSON.parse(readline(process))
    ready = time() - t0
    state = 0.0
    HTTP.WebSockets.open("ws://127.0.0.1:$(info["port"])/session?token=$(info["token"])") do ws
        HTTP.WebSockets.receive(ws)
        state = time() - t0
        HTTP.WebSockets.send(ws, JSON.json(Dict("id" => 1, "call" => "shutdown", "args" => [])))
        foreach(identity, ws)
    end
    wait(process)
    println("start ", k, ": ready after ", round(ready; digits = 2), " s, state message after ", round(state; digits = 2), " s")
end

# A disk whose element size gives at least 150,000 triangles.
sess = DesignSession(resolution = :coarse)
new_target!(sess, :none)
add_part!(sess.target, :disk; r1 = 10.0)
triangles() = length(sess.target.target[].tri_comp)
h = 0.1
edit_mesh!(sess.target, :h, string(h))
while triangles() < 150_000
    global h *= 0.98 * sqrt(triangles() / 150_000)
    edit_mesh!(sess.target, :h, string(h))
end
println("disk: ", triangles(), " triangles at h = ", round(h; digits = 4), " mm")

server = BriareusGUI.serve_session(sess)
for name in (:body, :coloring)
    url = BriareusGUI.layer_url(server, name)
    HTTP.get(url)
    times = [@elapsed(HTTP.get(url)) for _ in 1:20]
    println(name, " layer: ", round(length(HTTP.get(url).body) / 1e6; digits = 2), " MB, ",
            round(1e3 * minimum(times); digits = 1), " ms at best and ", round(1e3 * sort(times)[10]; digits = 1),
            " ms at the median of 20 requests")
end
close(server)
