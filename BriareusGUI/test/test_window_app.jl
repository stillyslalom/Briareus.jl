# This file tests the window side of the `briareus` command: the shortcuts and the shortcut
# script (written to temporary folders, never the real desktop or menu), the splash's quit
# protocol, the shipped icons, the Help topics, and the first-frame precompile list. The
# splash opens a window for a few seconds unless QT_QPA_PLATFORM=offscreen.
const WA = BriareusGUI.window_module()

@testset "briareus command" begin
    icons = WA.icons_dir()
    shim = "/home/x/.julia/bin/briareus"
    log = "/home/x/.local/state/briareus/briareus.log"

    @testset "icons" begin
        @test all(isfile, joinpath.(icons, ("briareus.ico", "briareus.png", "briareus.icns")))
        # ICNS uses big-endian lengths, with the file length in its header and each entry
        # length including the entry header.
        b = read(joinpath(icons, "briareus.icns"))
        len(i) = Int(ntoh(reinterpret(UInt32, b[i:i+3])[1]))
        @test String(b[1:4]) == "icns" && len(5) == length(b)
        offsets = Int[]
        i = 9
        while i < length(b)
            push!(offsets, i)
            i += len(i + 4)
        end
        @test i == length(b) + 1
        @test Set(String(b[o:o+3]) for o in offsets) ==
              Set(["icp4", "icp5", "icp6", "ic07", "ic08", "ic09", "ic10"])
        @test all(b[o+8:o+11] == [0x89, UInt8('P'), UInt8('N'), UInt8('G')] for o in offsets)
        @test isfile(WA.SPLASH_QML)
    end

    @testset "the session briareus() starts without one" begin
        # the keywords briareus() passes on construct a session (a renamed keyword once
        # broke the launch with no session while every test built a separate session)
        s = WA._launch_session(; starter = :hohlraum, resolution = :coarse, preset = nothing, beams = nothing)
        @test s isa DesignSession && :hohlraum in [p.name for p in s.target.parts[]]
        s = WA._launch_session(; starter = :none, resolution = :coarse, preset = :nif_quads, beams = nothing)
        @test s isa DesignSession && isempty(s.target.parts[]) && length(s.beams.beams[]) == 48
    end


    @testset "shortcut scripts" begin
        sh = WA.posix_script(shim, log; tool = "/qt/bin/qml")
        @test startswith(sh, "#!/bin/sh\n") && occursin("$(Base.shell_escape(shim)) --from-shortcut >\"\$log\" 2>&1\n", sh)
        @test occursin("export BRIAREUS_SPLASH\n", sh) && occursin("exec /qt/bin/qml $(Base.shell_escape(WA.SPLASH_QML)) -- ", sh)
        bare = WA.posix_script(shim, log; tool = nothing)
        @test !occursin("qml", bare) && occursin("$(Base.shell_escape(shim)) --from-shortcut", bare)
        cmd = WA.windows_script("C:\\x\\briareus.bat", "C:\\x\\Briareus\\briareus.log"; tool = "C:\\qt\\qml.exe")
        @test occursin("\r\ncall \"C:\\x\\briareus.bat\" --from-shortcut >\"%log%\" 2>&1\r\n", cmd)
        @test occursin("start \"\" /b \"C:\\qt\\qml.exe\" ", cmd) && !occursin(r"[^\r]\n", cmd)
    end

    @testset "freedesktop entry" begin
        mktempdir() do dir
            path = withenv("XDG_DATA_HOME" => dir) do
                only(WA.desktop_entry("/x/briareus-shortcut.sh", joinpath(icons, "briareus.png")))
            end
            @test path == joinpath(dir, "applications", "briareus.desktop")
            text = read(path, String)
            @test occursin("Exec=\"/x/briareus-shortcut.sh\"\n", text) && occursin("Terminal=false", text)
        end
    end

    @testset "macOS app bundle" begin
        mktempdir() do dir
            script = WA.posix_script(shim, log; tool = nothing)
            app = only(WA.mac_app(script, joinpath(icons, "briareus.icns"); applications = dir))
            @test app == joinpath(dir, "Briareus.app")
            contents = joinpath(app, "Contents")
            plist = read(joinpath(contents, "Info.plist"), String)
            @test occursin("<key>CFBundleExecutable</key><string>briareus</string>", plist)
            @test read(joinpath(contents, "MacOS", "briareus"), String) == script
            @test read(joinpath(contents, "Resources", "briareus.icns")) ==
                  read(joinpath(icons, "briareus.icns"))
        end
    end

    if Sys.iswindows()
        @testset "Windows shortcut" begin
            mktempdir() do dir
                folder = "'" * replace(dir, "'" => "''") * "'"
                made = WA.windows_shortcuts("C:\\x\\briareus-shortcut.cmd", joinpath(icons, "briareus.ico");
                                           folders = folder)
                @test made == [joinpath(dir, "Briareus.lnk")] && isfile(only(made))
            end
        end
    end

    @testset "splash quits on \"quit\"" begin
        if WA.qml_tool() !== nothing
            status = tempname() * ".txt"
            write(status, "Testing the splash")
            p = run(pipeline(WA.splash_cmd(status); stdout = devnull, stderr = devnull); wait = false)
            sleep(2)
            alive = process_running(p)
            write(status, "quit")
            t = time()
            while process_running(p) && time() - t < 10
                sleep(0.1)
            end
            @test alive && !process_running(p) && p.exitcode == 0
            rm(status; force = true)
        end
    end

    # The script itself runs with a stand-in for the shim of the app. The stand-in reads the
    # status file of the splash from BRIAREUS_SPLASH, sends "quit" as the window would, and
    # exits with the code given. The script passes the code on and removes the status file.
    @testset "shortcut script runs the app" begin
        tool = WA.qml_tool()
        mktempdir() do dir
            log = joinpath(dir, "logs", "briareus.log")
            runs = Pair{Int,Bool}[]
            for code in (0, 3), splash in (true, false)
                splash || code == 0 || continue      # a failure without a splash opens the log
                if Sys.iswindows()
                    fake = joinpath(dir, "fake.bat")
                    write(fake, "@echo off\r\necho args %*\r\n" *
                                "if defined BRIAREUS_SPLASH (>\"%BRIAREUS_SPLASH%\" echo quit)\r\n" *
                                "ping -n 2 127.0.0.1 >nul\r\nexit /b $code\r\n")
                    script = joinpath(dir, "briareus-shortcut.cmd")
                    write(script, WA.windows_script(fake, log; tool = splash ? tool : nothing))
                    cmd = `cmd /c $script`
                else
                    fake = joinpath(dir, "fake.sh")
                    write(fake, "#!/bin/sh\necho args \"\$@\"\n" *
                                "[ -z \"\$BRIAREUS_SPLASH\" ] || echo quit >\"\$BRIAREUS_SPLASH\"\n" *
                                "sleep 1\nexit $code\n")
                    chmod(fake, 0o755)
                    script = joinpath(dir, "briareus-shortcut.sh")
                    write(script, WA.posix_script(fake, log; tool = splash ? tool : nothing))
                    chmod(script, 0o755)
                    cmd = `$script`
                end
                tmp = mkpath(joinpath(dir, "tmp"))
                p = withenv("TEMP" => tmp, "TMPDIR" => tmp) do
                    run(pipeline(ignorestatus(cmd); stdout = devnull, stderr = devnull))
                end
                ok = p.exitcode == code && isempty(readdir(tmp)) &&
                     strip(read(log, String)) == "args --from-shortcut"
                push!(runs, code => ok)
            end
            @test length(runs) == 3 && all(last, runs)
        end
    end
end

# The Help topics (qml/common/help.js) against the QML that shows them: every topic an ⓘ,
# a section heading, the inspector's title, a menu or the Help window names exists; every
# topic is shown by one of them, but for those of the first page of the Help window
# (Getting around), which its page list reaches; each has a one-line hint for the hover
# and a text in short paragraphs; and the topics of the survey's pages are there.
@testset "Help topics" begin
    qml = WA.QML_DIR
    js = read(joinpath(qml, "common", "help.js"), String)
    keys_ = Set(m[1] for m in eachmatch(r"key: \"([a-z_]+\.[a-z_]+)\"", js))
    refs = Set{String}()
    for (dir, _, files) in walkdir(qml), f in files
        endswith(f, ".qml") || continue
        src = read(joinpath(dir, f), String)
        for m in eachmatch(r"\b(?:topic|info):\s*([^;\n}]*)", src), k in eachmatch(r"\"([a-z_]+\.[a-z_]+)\"", m[1])
            push!(refs, k[1])
        end
        # a menu or a command that opens the Help window at a topic
        union!(refs, (m[1] for m in eachmatch(r"(?:openAt|br_help)\(\"([a-z_]+\.[a-z_]+)\"\)", src)))
        # the inspector's title ⓘ: its `intro` (a task's is "<task>.intro")
        if f == "Inspector.qml"
            intro = match(r"property string intro: \{(.*?)\n    \}"s, src)[1]
            union!(refs, (m[1] for m in eachmatch(r"return \"([a-z_]+\.[a-z_]+)\"", intro)))
            union!(refs, (t * ".intro" for t in ("drive", "optimize", "clearance", "sweep", "talis")))
        end
    end
    # the Time tab's ⓘ: the chart shown ("time." + app.timeChart; the diagnostics chart is
    # the Diagnostics tab's)
    union!(refs, ("time." * String(c) for c in Controllers.TIME_CHARTS if c !== :diagnostics))
    @test isempty(setdiff(refs, keys_))                 # every topic shown exists
    @test all(startswith("start."), setdiff(keys_, refs))   # every topic is shown somewhere
    # Each topic has a hint of one short line and a text without a long unbroken paragraph.
    topics = collect(eachmatch(r"key: \"([a-z_]+\.[a-z_]+)\", title: \"[^\"]*\",\s*tip: \"([^\"]*)\",\s*text: md\(`(.*?)`\)"s, js))
    @test length(topics) == length(keys_)
    @test all(m -> 0 < length(m[2]) <= 64, topics)
    paragraphs(t) = filter(!isempty, strip.(split(t, r"\n\s*\n")))
    @test all(m -> all(p -> length(p) < 560, paragraphs(m[3])), topics)
    survey = ["time.pulses", "time.drive", "diagnostics.chart", "time.energy", "time.retune", "diagnostics.images",
              "diagnostics.record", "diagnostics.config", "diagnostics.folders", "part.windows", "beams.intro", "beams.nodes",
              "beams.table", "optimize.results", "clearance.results", "view.cutaway", "view.display",
              "part.leh_closure"]
    @test issubset(survey, keys_)
end

@testset "the first-frame precompile list" begin
    list = joinpath(pkgdir(BriareusGUI), "src", "qt", "first_frame.jl")
    lines = filter(l -> startswith(l, "precompile("), readlines(list))
    @test !isempty(lines) && issorted(lines) && allunique(lines)
    # no anonymous closure named by its numbers, no closure of the GUI, no function of the GUI
    # as the callee (those are explicit statements in the workload)
    @test !any(l -> occursin(r"#\d+#\d+\"", l), lines)
    @test !any(l -> occursin(r"BriareusGUI\w*(\.\w+)*\.var\"#", l), lines)
    @test !any(l -> occursin(r"^precompile\(Tuple\{typeof\(BriareusGUI\w*\.", l), lines)
    # each GUI name in the list is defined in the module that the list names for it
    named(mod) = unique(Symbol(m[1]) for l in lines for m in eachmatch(Regex("\\b" * mod * "\\.(\\w+)"), l))
    @test all(n -> isdefined(WA, n), named("BriareusGUIQtExt")) && all(n -> isdefined(BriareusGUI, n), named("BriareusGUI"))
    # the recorder's filter keeps the whole list (in the repository, where dev/ exists)
    filter_file = joinpath(pkgdir(BriareusGUI), "..", "dev", "gui_first_frame_filter.jl")
    if isfile(filter_file)
        m = Module()
        Base.include(m, filter_file)
        @test Base.invokelatest(m.filter_signatures, lines) == lines
        keep(l) = Base.invokelatest(m.keep_signature, l)
        @test !keep("precompile(Tuple{BriareusGUIQtExt.var\"#95#96\"{BriareusGUIQtExt.BriareusShell}, Bool})")
        @test !keep("precompile(Tuple{GLMakie.var\"#_#81#83\", Base.Dict{String, String}})")
        @test !keep("precompile(Tuple{typeof(Base._all), BriareusGUIQtExt.var\"#f##0#f##1\"{Int64}, Base.Colon})")
        @test !keep("precompile(Tuple{typeof(Base._all), BriareusGUI.var\"#f##0#f##1\"{Int64}, Base.Colon})")
        @test !keep("precompile(Tuple{typeof(BriareusGUIQtExt.open_window)})")
        @test !keep("precompile(Tuple{typeof(BriareusGUI.briareus)})")
        @test !keep("# a comment")
        @test keep("precompile(Tuple{typeof(QML.rowcount), QML.ItemModelData{Array{BriareusGUI.TreeItem, 1}}})")
        @test keep("precompile(Tuple{GLMakie.var\"#add_scene!##2#add_scene!##3\"{GLMakie.Screen{QMLMakie.QMLWindow}}, Bool})")
    end
    # the replay counts what compiles and what does not
    f = joinpath(mktempdir(), "list.jl")
    write(f, "# header\nprecompile(Tuple{typeof(Base.sin), Float64})\nprecompile(Tuple{typeof(NoSuchModule.f), Int64})\n" *
             "precompile(Tuple{typeof(Base.no_such_function_here), Int64})\n")
    @test WA._replay_precompiles(f) == (; compiled = 1, failed = 2)
    @test WA._replay_precompiles(joinpath(dirname(f), "missing.jl")) == (; compiled = 0, failed = 0)
end
