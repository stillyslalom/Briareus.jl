# The `briareus` command: the `[apps.briareus]` entry of Project.toml runs `julia -m
# BriareusGUI`, whose `@main` is below. A bare `briareus` starts the session server with
# the window page and opens the page in the default browser. The desktop application
# (frontend/src-tauri/) shows the same page in a native window and starts `briareus serve`
# itself.

"""
    window_page() -> Union{Nothing,String}

Return the folder of the built window page (`index.html` and its assets) that `briareus`
serves, or `nothing` when none is found. The search order is:

1. the folder in the environment variable `BRIAREUS_PAGE`;
2. `share/briareus/page` beside the launcher of a compiled application
   (`dev/release/build.jl` copies the page there);
3. `frontend/dist` in a development checkout, after `npm run build`;
4. the artifact `briareus_page` of a registered release, which Pkg installs with the
   package (`dev/release/bind_page.jl` writes its entry in `Artifacts.toml`).
"""
function window_page()
    env = get(ENV, "BRIAREUS_PAGE", "")
    isempty(env) || return env
    for dir in (joinpath(Sys.BINDIR, "..", "share", "briareus", "page"),
                joinpath(@__DIR__, "..", "..", "frontend", "dist"))
        isfile(joinpath(dir, "index.html")) && return normpath(dir)
    end
    toml = Artifacts.find_artifacts_toml(@__FILE__)
    meta = toml === nothing ? nothing : Artifacts.artifact_meta("briareus_page", toml)
    if meta !== nothing
        dir = Artifacts.artifact_path(Base.SHA1(meta["git-tree-sha1"]))
        isfile(joinpath(dir, "index.html")) && return dir
    end
    return nothing
end

const _NO_PAGE = "the window page is missing: build it with `npm run build` in BriareusGUI/frontend, " *
                 "or set BRIAREUS_PAGE to a folder that contains a built page"

"""
    open_browser(url) -> Bool

Open `url` in the default browser. Returns `false` when no browser could be started.
"""
function open_browser(url::AbstractString)
    cmd = Sys.iswindows() ? `rundll32 url.dll,FileProtocolHandler $url` :
          Sys.isapple() ? `open $url` : `xdg-open $url`
    try
        run(pipeline(cmd; stdout = devnull, stderr = devnull); wait = false)
        return true
    catch
        return false
    end
end

"""
    briareus(sess = DesignSession(); port = 0, browser = true) -> SessionServer

Serve `sess` with the window page ([`window_page`](@ref)) and open the page in the
default browser. The call returns the running [`SessionServer`](@ref) immediately; `close`
stops it, and [`page_url`](@ref) returns the address to open in another browser. With
`browser = false` the page is not opened. A missing page throws an `ArgumentError`.

The window is a design tool in the manner of VisRad, not a sequence of steps. The model
tree lists the target's parts, frames, beams, and analyses, and Properties edits the
selection. The 3D view draws the target and the beams. The result panes and plot tabs
show the drive, drive history, diagnostics, optimization, clearance and TaLIS checks,
and placement sweep. The Desktop application page of the documentation describes every
panel.

While the server runs, the session's background jobs deliver their results to the
server, so edit the session through the page, or through the server's presenter
(`s.presenter`) while holding `s.lock`.
"""
function briareus(sess::DesignSession = DesignSession(); port::Integer = 0, browser::Bool = true)
    page = window_page()
    page === nothing && throw(ArgumentError(_NO_PAGE))
    s = serve_session(sess; port, page)
    url = page_url(s)
    browser && !open_browser(url) && println("Open ", url, " in a browser.")
    return s
end

# Stop the server `s` once its page has been open and no client has been connected for
# `grace` seconds, which covers a reload of the page.
function _close_when_unused(s::SessionServer; grace::Real = 10.0, poll::Real = 0.5)
    seen = false
    idle = 0.0
    while isopen(s)
        sleep(poll)
        n = lock(() -> length(s.clients), s.lock)
        seen |= n > 0
        idle = n > 0 ? 0.0 : idle + poll
        seen && idle >= grace && (close(s); break)
    end
    return
end

# Run a bare `briareus`: start the server with the page, open the page in the browser,
# and wait until the last browser tab closes or Ctrl+C.
function _open_window(c, io::IO = stdout)
    length(c.files) <= 1 || (println(stderr, "briareus: specify at most one design file\n", USAGE); return 1)
    design = isempty(c.files) ? nothing : c.files[1]
    design === nothing || isfile(design) || (println(stderr, "briareus: no such file: ", design); return 1)
    page = window_page()
    page === nothing && (println(stderr, "briareus: ", _NO_PAGE); return 1)
    println(io, "Starting Briareus…")
    s = serve_command(design, devnull; port = something(c.port, 0), page)
    url = page_url(s)
    opened = c.browser && open_browser(url)
    println(io, opened ? "Briareus is open in the browser at\n  " : "Open Briareus in a browser at\n  ", url)
    println(io, "Stops automatically when the last browser tab closes, or press Ctrl+C.")
    watcher = errormonitor(@async _close_when_unused(s))
    Base.exit_on_sigint(false)
    try
        wait(s)
    catch err
        err isa InterruptException || rethrow()
        close(s)
    end
    istaskdone(watcher) || wait(watcher)
    return 0
end

# ---------------------------------------------------------------- the command

function _main(args)
    ("--help" in args || "-h" in args) && (print(USAGE); return 0)
    c = try
        parse_command(args)
    catch err
        err isa ArgumentError || rethrow()
        println(stderr, "briareus: ", err.msg)
        return 1
    end
    try
        return c.command == "" ? _open_window(c) : _run_command(c)
    catch err
        err isa ArgumentError || rethrow()
        println(stderr, c.command == "" ? "briareus: " : "briareus $(c.command): ", err.msg)
        return 1
    end
end

"""
    julia_main() -> Cint

The entry point of a compiled `briareus` (`dev/release/build.jl`, PackageCompiler's
`create_app`): the `briareus` command on the arguments of the process, its exit code as
a `Cint`. An error that the command does not catch is shown and gives 1.
"""
function julia_main()::Cint
    try
        return Cint(_main(ARGS))
    catch err
        Base.invokelatest(Base.display_error, err, catch_backtrace())
        return Cint(1)
    end
end

@static if isdefined(Base, Symbol("@main"))         # Julia 1.11; Pkg apps need 1.12
    function (@main)(args)
        return _main(args)
    end
end
