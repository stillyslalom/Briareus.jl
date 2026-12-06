# This file tests the `briareus` command without a window: the entry point, the argument
# parser, and the headless commands, which are checked against the core calls they make.
const A = BriareusGUI

@testset "briareus command (no window)" begin
    @testset "the app's entry point" begin
        @static if isdefined(Base, Symbol("@main"))
            @test isdefined(A, :main)
        end
        @test A._main(["--from-shortcut", "/no/such/design.briar.toml"]) == 1
    end

    @testset "arguments" begin
        c = A.parse_command(["design.briar", "--tab", "talis"])
        @test c.command == "" && c.files == ["design.briar"] && c.tab == "talis" && !c.json
        c = A.parse_command(["review-1w", "in.vrw", "--out", "dir", "--threshold", "0.5", "--json"])
        @test (c.command, c.files, c.out, c.threshold, c.json) == ("review-1w", ["in.vrw"], "dir", 0.5, true)
        @test A.parse_command(["review-1w", "in.vrw", "--out", "dir", "--images"]).images && !c.images
        @test A.parse_command(["diff", "a.briar", "b.vrw", "--out", "d"]).files == ["a.briar", "b.vrw"]
        c = A.parse_command(["run", "s.jl", "--out", "x", "talis"])
        @test c.command == "run" && c.files == ["s.jl"] && c.rest == ["--out", "x", "talis"] && c.out === nothing
        @test A.parse_command(String[]).files == String[] && A.parse_command(["--from-shortcut"]).files == String[]
        @test_throws ArgumentError A.parse_command(["talis", "a.briar", "--out"])
        @test_throws ArgumentError A.parse_command(["review-1w", "a.briar", "--threshold", "wide"])
        c = A.parse_command(["serve", "design.briar", "--port", "8123"])
        @test (c.command, c.files, c.port) == ("serve", ["design.briar"], 8123) && A.parse_command(["serve"]).port === nothing
        @test A.parse_command(["serve", "--exit-on-eof"]).exit_on_eof && !c.exit_on_eof
        @test_throws ArgumentError A.parse_command(["serve", "--port", "70000"])
        @test_throws ArgumentError A.parse_command(["serve", "--port", "http"])
        @test A._main(["serve", "a.briar", "b.briar"]) == 1 && A._main(["serve", "absent.briar"]) == 1 &&
              occursin("briareus serve", A.USAGE)
        @test A._main(["--help"]) == 0 && all(t -> occursin(t, A.USAGE), A.TABS)
        mktempdir() do dir
            f = joinpath(dir, "d.briar.toml")
            save_session(f, DesignSession(resolution = :coarse))
            @test A._main([f, "--tab", "nonesuch"]) == 1            # checked before a window opens
            @test A._main(["talis", f]) == 1                         # no --out
            @test A._main(["roe", joinpath(dir, "absent.briar"), "--out", dir]) == 1
        end
    end

    @testset "headless commands" begin
        isdefined(@__MODULE__, :synthetic_workspace) || include(joinpath(pkgdir(Briareus), "test", "vrw_fixture.jl"))
        mktempdir() do dir
            # a saved session of the hohlraum starter: the commands against the core calls
            src = joinpath(dir, "design.briar.toml")
            s0 = DesignSession(resolution = :coarse)
            save_session(src, s0)
            sess = A.load_design(src)
            @test sess isa DesignSession && length(sess.beams.beams[]) == length(s0.beams.beams[])
            @test_throws ArgumentError A.load_design(joinpath(dir, "absent.briar"))
            t, bs, kw = sess.target.target[], active_beams(sess.beams), talis_kwargs(sess.talis, sess.review)
            ref = talis_check(t, bs; kw...)
            out = A.talis_command(sess, joinpath(dir, "out", "talis.csv"); json = true)
            @test basename.(out.paths) == ["talis.csv", "talis.json"] && all(isfile, out.paths)
            @test [(x.beam, x.rule, x.status, x.margin) for x in out.report.rows] ==
                  [(x.beam, x.rule, x.status, x.margin) for x in ref.rows]
            @test length(Briareus.JSON.parsefile(out.paths[2])["rows"]) == length(ref.rows)
            rv = A.review_1w_command(sess, joinpath(dir, "review"); threshold = 2.0, json = true)
            @test rv.review.threshold == 2.0 && length(rv.review.report.rows) == length(ref.rows)
            @test basename(rv.paths[1]) == "review-1w.html" && basename(rv.paths[end]) == "review-1w.json" &&
                  count(p -> endswith(p, ".svg"), rv.paths) == length(rv.review.items)
            html = read(rv.paths[1], String)
            @test occursin("<h2>All checks</h2>", html) && count("<figure id=\"approach-", html) == length(rv.review.items)
            ro = A.roe_command(sess, joinpath(dir, "roe"); json = true)
            @test [c.name for c in ro.criteria] == [:drive, :P2, :P4, :hotspot_velocity]
            @test basename.(ro.paths) == ["roe.html", "roe.csv", "roe.md", "ports.svg", "roe.json"]
            sc = sess.drive.scenario[]
            direct = roe_scan(sc, display_beams(sess.beams), ro.criteria; stands_for = roe_stands_for(sess.beams))
            @test ro.report.tiers == direct.tiers && [o.scores for o in ro.report.singles] == [o.scores for o in direct.singles]
            @test occursin("close on themselves", ro.notes[1]) && occursin(ro.notes[1], read(ro.paths[1], String))

            # through the command line: messages, files and exit codes
            code = redirect_stdout(devnull) do
                A._main(["talis", src, "--out", joinpath(dir, "cli", "t.csv"), "--json"])
            end
            @test code == (any(x -> x.status === :fail, ref.rows) ? 2 : 0) && isfile(joinpath(dir, "cli", "t.json"))
            @test redirect_stdout(() -> A._main(["review-1w", src, "--out", joinpath(dir, "cli1w")]), devnull) == 0 &&
                  isfile(joinpath(dir, "cli1w", "review-1w.html")) && !isfile(joinpath(dir, "cli1w", "review-1w.json"))
            @test redirect_stdout(() -> A._main(["roe", src, "--out", joinpath(dir, "cliroe")]), devnull) == 0 &&
                  isfile(joinpath(dir, "cliroe", "roe.html"))

            # two designs: the second with every aim moved 0.2 mm along z
            s1 = DesignSession(resolution = :coarse)
            moved = [remake(b; aim = b.aim + Briareus.Vec3(0.0, 0.0, 0.2)) for b in s1.beams.beams[]]
            set_beams!(s1.beams, moved)
            src1 = joinpath(dir, "moved.briar.toml")
            save_session(src1, s1)
            df = A.diff_command(A.load_design(src), A.load_design(src1), joinpath(dir, "diff"); json = true)
            @test basename.(df.paths) == ["diff.html", "diff.json"] && all(isfile, df.paths)
            @test all(x -> x.status === :same, df.diff.parts)
            @test all(x -> x.changes == [:aim] && abs(x.aim_shift[3] - 0.2) < 1e-9 && abs(x.distance - 0.2) < 1e-9, df.diff.beams)
            @test !isempty(df.diff.talis) && !isempty(df.diff.physics) && isempty(df.notes)
            same = A.diff_command(A.load_design(src), A.load_design(src), joinpath(dir, "diff0"))
            @test all(x -> x.change === :same, same.diff.talis) && all(x -> x.delta == 0, same.diff.physics)
            @test redirect_stdout(() -> A._main(["diff", src, src1, "--out", joinpath(dir, "clidiff")]), devnull) == 0 &&
                  isfile(joinpath(dir, "clidiff", "diff.html"))
            @test A._main(["diff", src, "--out", joinpath(dir, "clidiff")]) == 1

            # the design as a script: run, it gives the target, beams, check and drive of the session
            sp = write_session_script(joinpath(dir, "design.jl"), s1)
            text = read(sp, String)
            @test session_script(s1; title = "design.jl") == text && !occursin("\"window\"", text)
            ms = A.run_script(sp)
            m = (; (n => Base.invokelatest(getglobal, ms, n) for n in (:target, :beams, :talis, :evaluation, :session))...)
            await_target!(s1.target)
            t1 = s1.target.target[]
            @test m.target.elem_area == t1.elem_area && [c.name for c in m.target.components] == [c.name for c in t1.components]
            @test [(b.name, b.aim, b.power, b.spot) for b in m.beams] == [(b.name, b.aim, b.power, b.spot) for b in active_beams(s1.beams)]
            ref1 = talis_check(t1, active_beams(s1.beams); talis_kwargs(s1.talis, s1.review)...)
            @test [(x.beam, x.rule, x.status, x.margin) for x in m.talis.rows] == [(x.beam, x.rule, x.status, x.margin) for x in ref1.rows]
            s1.spawn[] = false
            build_scenario!(s1)
            @test mean_flux(m.evaluation) ≈ mean_flux(evaluate(s1.drive.scenario[], display_beams(s1.beams))) rtol = 1e-12
            @test session_state(m.session)["beams"] == session_state(s1)["beams"]

            # the optimization saved in a design, run without a window for a few evaluations:
            # the optimized session, its SST pointing and the summary carry the optimum
            so = DesignSession(resolution = :coarse)
            so.optimize.max_evaluations[] = 3
            osrc = joinpath(dir, "opt.briar.toml")
            save_session(osrc, so)
            os = A.load_design(osrc)
            start = copy(os.beams.beams[])
            oo = A.optimize_command(os, joinpath(dir, "opt"); json = true)
            @test basename.(oo.paths) == ["optimized.briar", "pointing.csv", "optimize.json"] && all(isfile, oo.paths)
            @test oo.result.applied && os.optimize.max_evaluations[] == 3 && oo.result.value <= oo.result.initial_value
            @test os.beams.beams[][oo.result.indices] == oo.result.beams && any(i -> os.beams.beams[][i].aim != start[i].aim, oo.result.indices)
            back = A.load_design(oo.paths[1])
            @test [b.aim for b in back.beams.beams[]] == [b.aim for b in os.beams.beams[]]
            j = Briareus.JSON.parsefile(oo.paths[3])
            @test j["value"] == oo.result.value && j["objective"] == String(os.optimize.objective[]) &&
                  [Briareus.Vec3(x["aim_mm"]...) for x in j["beams"]] == [b.aim for b in oo.result.beams]
            @test redirect_stdout(() -> A._main(["optimize", osrc, "--out", joinpath(dir, "cliopt")]), devnull) == 0 &&
                  isfile(joinpath(dir, "cliopt", "optimized.briar")) && !isfile(joinpath(dir, "cliopt", "optimize.json"))
            @test A.parse_command(["optimize", osrc, "--out", "o"]).command == "optimize"

            # a foil design with no hohlraum: criteria from the foil, on OMEGA beams, where
            # the TaLIS rules do not apply
            fsrc = joinpath(dir, "foil.briar.toml")
            save_session(fsrc, DesignSession(starter = :foil, resolution = :coarse))
            fs = A.load_design(fsrc)
            fo = A.roe_command(fs, joinpath(dir, "foilroe"))
            @test !isempty(fo.criteria) && all(c -> occursin("irradiance", string(c.name)) || occursin("centroid", string(c.name)), fo.criteria)
            @test isfile(joinpath(dir, "foilroe", "roe.html")) && length(fo.report.units) > 0
            @test_throws ArgumentError A.talis_command(fs, joinpath(dir, "foil.csv"))
            @test A._main(["talis", fsrc, "--out", joinpath(dir, "foil.csv")]) == 1

            # a VisRad workspace mock-up
            vrw = joinpath(dir, "work.vrw")
            write(vrw, synthetic_workspace())
            vs = A.load_design(vrw)
            @test vs.visrad_source[] == vrw || !isempty(vs.beams.beams[])
            vo = A.roe_command(vs, joinpath(dir, "vrwroe"))
            @test !isempty(vo.criteria) && isfile(joinpath(dir, "vrwroe", "roe.html"))
            # an optimization that cannot run gives the reason of the Optimize page
            msg = try
                A.optimize_command(vs, joinpath(dir, "vrwopt"))
                ""
            catch err
                err isa ArgumentError || rethrow()
                err.msg
            end
            @test startswith(msg, "the optimization did not run: capsule symmetry needs a hohlraum with a capsule")

            # a script: Briareus and the controllers in scope, its arguments in ARGS
            script = joinpath(dir, "s.jl")
            write(script, "s = DesignSession(resolution = :coarse)\nwrite(ARGS[1], string(length(nif_quads()), \" \", length(s.beams.beams[])))\n")
            before = copy(ARGS)
            @test A._main(["run", script, joinpath(dir, "s.txt")]) == 0 && read(joinpath(dir, "s.txt"), String) == "48 48"
            @test ARGS == before && A._main(["run", joinpath(dir, "absent.jl")]) == 1
        end
    end
end
