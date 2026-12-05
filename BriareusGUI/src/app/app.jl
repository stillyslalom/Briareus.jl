# The `briareus` command: the `[apps.briareus]` entry of Project.toml runs `julia -m
# BriareusGUI`, whose `@main` is below. The package loads without the window, so the
# headless commands start immediately. A bare `briareus` first loads the window packages
# (15-20 s, most of it GLMakie's and QML's package images) and shows nothing in a terminal
# until the window appears. A desktop launch goes through a script that `briareus
# --shortcut` writes (`install_shortcut` in src/qt/shortcut.jl, part of the window
# extension). The script shows a splash with Qt's `qml` tool within about a second, runs
# the app with `--from-shortcut` and the splash's status file in `BRIAREUS_SPLASH`, and
# sends the app's output to `log_path()`. The app writes its stage to that file: "quit"
# once the window shows, and "error: <message>" on a failure, which the splash then shows
# with the log's location.

const SPLASH_ENV = "BRIAREUS_SPLASH"

"""
    log_path() -> String

Where a launch from a shortcut (`briareus --shortcut`) writes its output:
`%LOCALAPPDATA%\\Briareus` on Windows, `~/Library/Logs/Briareus` on macOS,
`\$XDG_STATE_HOME/briareus` elsewhere.
"""
function log_path()
    dir = Sys.iswindows() ? joinpath(get(ENV, "LOCALAPPDATA", homedir()), "Briareus") :
          Sys.isapple() ? joinpath(homedir(), "Library", "Logs", "Briareus") :
          joinpath(get(ENV, "XDG_STATE_HOME", joinpath(homedir(), ".local", "state")), "briareus")
    return joinpath(dir, "briareus.log")
end

# ---------------------------------------------------------------- the command

# Returns the window module. When the window packages are missing, prints the reason to
# stderr and returns `nothing`.
function _window_or_report()
    try
        return window_module()
    catch err
        err isa ArgumentError || rethrow()
        println(stderr, "briareus: ", err.msg)
        return nothing
    end
end

function _main(args)
    if "--shortcut" in args
        _window_or_report() === nothing && return 1
        foreach(p -> println("created ", p), window_call(:install_shortcut))
        return 0
    end
    ("--help" in args || "-h" in args) && (print(USAGE); return 0)
    c = try
        parse_command(args)
    catch err
        err isa ArgumentError || rethrow()
        println(stderr, "briareus: ", err.msg)
        return 1
    end
    if c.command != ""
        try
            return _run_command(c)
        catch err
            err isa ArgumentError || rethrow()
            println(stderr, "briareus ", c.command, ": ", err.msg)
            return 1
        end
    end
    # the status file of the splash a shortcut's script shows
    splash = "--from-shortcut" in args ? get(ENV, SPLASH_ENV, "") : ""
    stage(text) = isempty(splash) || try write(splash, text) catch end
    files = c.files
    if !isempty(files) && !isfile(files[1])
        println(stderr, "briareus: no such file: ", files[1])
        return 1
    end
    if c.tab !== nothing && !(c.tab in TABS)
        println(stderr, "briareus: --tab must be one of ", join(TABS, ", "))
        return 1
    end
    if _window_or_report() === nothing
        stage("error: Briareus could not start: the window packages are not installed. The log is $(log_path()).")
        return 1
    end
    try
        stage("Opening the window")
        sess = DesignSession()
        isempty(files) || load_session!(sess, files[1])
        briareus(sess; shown = () -> (stage("quit"); c.tab === nothing || window_call(:request_tab, c.tab)))
    catch err
        @error "Briareus could not start" exception = (err, catch_backtrace())
        # the message on one line (a TOML error's first line is only "TOML Parser error:")
        msg = replace(strip(sprint(showerror, err)), r"\s+" => " ")
        length(msg) > 160 && (msg = first(msg, 159) * "…")
        stage("error: Briareus could not start: $msg. The log is $(log_path()).")
        return 1
    end
    return 0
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
