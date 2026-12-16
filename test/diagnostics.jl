# This file tests diagnostic definitions. The built-in Dante 1 is checked against the
# hardware table it replaced and must be identical to it. The file also covers extends and
# shadowing on a search path, measured CSV curves against the models they tabulate, the
# schema checks, the configuration file and a registered kind. The design is in
# reference/diagnostics-design.md.

using Briareus, Test
using Briareus: _DANTE_GRID, _XRD_FIT

# NIF Dante 1 as `src/dante_response.jl` held it before the definitions (Rubery 2023
# Fig. 4): number, energy, filters (µm), grid, mirror, cathode, solid angle
const OLD_DANTE1 = [
    (1, 1170, [:Mg => 22], false, nothing, :Al, 6.51e-7),
    (2, 3060, [:polyimide => 47], false, (:mlm, 1.9), :Al, 1.90e-7),
    (3, 250, [:lexan => 4], true, (:SiO2, 3.5), :Al, 5.74e-7),
    (4, 470, [:V => 1.75], false, (:SiO2, 2.5), :Al, 5.56e-7),
    (5, 710, [:Co => 1.4, :CH => 0.2], true, nothing, :Al, 6.51e-7),
    (6, 870, [:Cu => 2], true, nothing, :Cr, 6.51e-7),
    (7, 940, [:Mg => 5, :Zn => 0.65, :CH => 0.1], true, nothing, :Ni, 6.51e-7),
    (8, 1170, [:Mg => 22], true, nothing, :Al, 6.51e-7),
    (9, 1430, [:Al => 20], true, nothing, :Ni, 6.51e-7),
    (10, 1710, [:Si => 20], false, nothing, :Al, 6.51e-7),
    (11, 3430, [:Fe => 1, :Cr => 0.65, :parylene => 5], true, nothing, :Al, 6.51e-7),
    (12, 2580, [:saran => 66], false, nothing, :Al, 6.51e-7),
    (13, 3000, [:Ag => 4.4], false, nothing, :Al, 6.51e-7),
    (14, 1700, [:Si => 20], false, nothing, :Al, 6.51e-7),
    (15, 940, [:Mg => 5, :Zn => 0.65, :CH => 0.1], true, nothing, :Ni, 6.51e-7),
    (16, 14370, [:Al => 250], false, nothing, :Ni, 1.77e-6),
    (17, 690, [:Co => 1], true, nothing, :Cr, 6.51e-7),
    (18, 3660, [:Fe => 1, :Cr => 0.65, :parylene => 5], false, nothing, :Ni, 1.77e-6)]

old_dante1() = [DanteResponse(n, E; filters = [k => 1e-3t for (k, t) in f], grid = g ? 0.088 : 1.0,
                              mirror = m, cathode = x, solid_angle = Ω)
                for (n, E, f, g, m, x, Ω) in OLD_DANTE1]

# a definition file in `dir`
put(dir, name, text) = (write(joinpath(dir, name), text); joinpath(dir, name))

# a whole xray_power definition: header, then `body` (channels), then a line of sight
defn(id, body) = "schema = 1\nid = \"$id\"\nkind = \"xray_power\"\n" * body *
                 "\n[line_of_sight]\ntheta_deg = 90.0\nphi_deg = 0.0\n"
# one channel with a Cr XRD, plus `extra` lines
chan(extra = "") = "[[channel]]\nnumber = 1\nenergy_eV = 500\nsolid_angle_sr = 1e-6\n" * extra
csv(dir, name, E, v) = (open(joinpath(dir, name), "w") do io
                            println(io, "energy_eV,value")
                            foreach((e, x) -> println(io, e, ",", x), E, v)
                        end; name)

@testset "diagnostic definitions" begin
    @testset "built-in Dante 1 is identical to the old table" begin
        new, old = dante1_responses(), old_dante1()
        @test [c.number for c in new] == 1:18
        @test all(new[i].R == old[i].R for i in 1:18)
        @test all(new[i].energy === old[i].energy && new[i].solid_angle === old[i].solid_angle &&
                  new[i].filters == old[i].filters && new[i].grid === old[i].grid &&
                  new[i].mirror == old[i].mirror && new[i].cathode === old[i].cathode for i in 1:18)
        @test dante1_responses() === dante1_responses()            # built once
        v = dante1()
        @test (v.theta, v.phi, v.through, v.pixels, v.area) == (143.25, 274.0, :leh_bottom, 400, nothing)
        @test all(v.channels .=== dante1_responses())
        # the 12 mm field of the multilayer channel (Rubery 2022), the others the view's
        @test [c.field_of_view for c in v.channels] == [n == 2 ? 12.0 : nothing for n in 1:18]
        @test dante1(pixels = 50).pixels == 50
        # Dante 2 from its definition (line of sight, the hole), with the Dante 1 channels
        # (assumed) without their per-channel fields, equals the bare view it replaced.
        d2, ref = dante2(), DanteView(64, 350; through = :leh_top)
        @test all(f -> isequal(getfield(d2, f), getfield(ref, f)),
                  (:theta, :phi, :direction, :through, :pixels, :area, :field_of_view, :center))
        @test [c.R for c in d2.channels] == [c.R for c in dante1_channels()] &&
              all(c -> c.field_of_view === nothing, d2.channels)
        @test dante2(pixels = 50).pixels == 50 && dante2(channels = old_dante1()[1:2]).channels[2].R == old_dante1()[2].R
        @test_throws ArgumentError diagnostic("nif_dante2"; paths = diagnostic_paths()[1:1])   # no channels
        # The surrogate definition is Dante 1 at the Dante 2 port, with Tr over the upper
        # entrance hole. It is a configuration of the instrument NIF Dante 2.
        sd = diagnostics(; paths = diagnostic_paths()[1:1])["nif_dante2_surrogate"]
        s2 = diagnostic(sd)
        @test diagnostic_instrument(sd) == "NIF Dante 2" && sd.name == "NIF Dante 2 (Dante 1 response)"
        @test (s2.theta, s2.phi, s2.through, s2.field_of_view, s2.area) == (d2.theta, d2.phi, :leh_top, v.field_of_view, nothing)
        @test all(s2.channels .=== v.channels)
        @test sight_line(sd).axis == d2.direction && sight_line(sd).radius == 30.0
        @test dante1(channels = dante1_channels(model = :gaussian)).channels[1] isa DanteChannel
        # the built-ins report only values that are not public ("public definitions")
        @test all(i -> i.level === :missing, check_diagnostics(; paths = diagnostic_paths(builtin = true)[1:1]))
        defs = diagnostics(; paths = diagnostic_paths()[1:1])
        @test defs["nif_dante1"].chain == [defs["nif_dante1_2021"].file, defs["nif_dante1"].file]
        @test defs["nif_dante1"].name == "NIF Dante 1" && defs["nif_dante1"].public
    end

    @testset "extends, shadowing, CSV curves" begin
        mktempdir() do dir
            builtin = diagnostic_paths()[1]
            a, b = mkpath(joinpath(dir, "a")), mkpath(joinpath(dir, "b"))
            # a campaign's channel 6 (Cu 1.1 µm + grid, as N170924-003), channel 16 removed,
            # a measured channel 19 added
            E = [100.0, 1000.0, 10_000.0, 20_000.0]
            csv(a, "ch19.csv", E, [0.0, 2.0e6, 1.0e6, 0.0])
            put(a, "campaign.toml", """
                schema = 1
                id = "group_dante1"
                extends = "nif_dante1"
                public = false
                remove_channels = [16]
                [[channel]]
                number = 6
                filters = [{ material = "Cu", thickness_um = 1.1 }]
                [[channel]]
                number = 19
                energy_eV = 1000
                solid_angle_sr = 6.5e-7
                response_csv = "ch19.csv"
                """)
            d = diagnostic("group_dante1"; paths = [builtin, a])
            base = dante1_responses()
            @test [c.number for c in d.channels] == [1:15; 17:19]
            ref6 = DanteResponse(6, 870; filters = [:Cu => 1e-3 * 1.1], grid = 0.088, cathode = :Cr,
                                 solid_angle = 6.51e-7)
            @test d.channels[6].R == ref6.R                        # filters replaced, the rest kept
            @test all(d.channels[i].R == base[i].R for i in [1:5; 7:15])
            r19 = d.channels[end]
            @test r19.response isa TabulatedCurve
            @test r19.R[1] == 0.0 && r19.R[end] == 0.0           # zero outside the table
            k = findfirst(>=(1000.0), _DANTE_GRID)
            e = _DANTE_GRID[k]
            @test r19.R[k] ≈ 2.0e6 + (e - 1000) / 9000 * (1.0e6 - 2.0e6) rtol = 1e-12
            defs = diagnostics(; paths = [builtin, a])
            @test !defs["group_dante1"].public
            @test length(defs["group_dante1"].chain) == 3
            # The instrument of a definition is stated, inherited through extends, or, when
            # the key is absent, the definition name.
            @test diagnostic_instrument(defs["nif_dante1_2012"]) == "NIF Dante 1" &&
                  diagnostic_instrument(defs["nif_dante1"]) == "NIF Dante 1" &&
                  diagnostic_instrument(defs["group_dante1"]) == "NIF Dante 1"
            @test diagnostic_instrument(DiagnosticDefinition("x", "A name", :xray_power, "", String[], true,
                                                             Dict{String,Any}())) == "A name"
            # The upper SXI extends the lower one and states a separate instrument.
            @test diagnostic_instrument(defs["nif_sxi_lower"]) == "NIF SXI lower" &&
                  diagnostic_instrument(defs["nif_sxi_upper"]) == "NIF SXI upper"
            # a later definition of an id shadows an earlier one, with a warning naming both
            put(b, "dante1.toml", defn("nif_dante1", chan("cathode = \"Cr\"\n")))
            issues = check_diagnostics(; paths = [builtin, a, b])
            @test any(i -> i.level === :warning && occursin("shadows", i.message), issues)
            @test length(diagnostic("nif_dante1"; paths = [builtin, b]).channels) == 1
            # group_dante1 now extends the one-channel nif_dante1. Its partial channel 6
            # lacks the values the built-in gave it, so the channel is reported and not
            # built.
            @test any(i -> basename(i.file) == "campaign.toml" && startswith(i.key, "channel[6].") &&
                      i.level === :missing, issues)
            @test_throws ArgumentError diagnostic("group_dante1"; paths = [builtin, a, b])
            @test length(dante1().channels) == 18                  # the built-in one is unchanged
            # measured factors that tabulate the models on the grid reproduce them
            g = _DANTE_GRID
            c1 = dante1_responses()[1]
            T = [filter_transmission([:Mg => 0.022], e / 1000; table = :henke) for e in g]
            X = [xrd_sensitivity(:Al, e) for e in g]
            put(a, "tab.toml", defn("tabulated", """
                [[channel]]
                number = 1
                energy_eV = 1170
                solid_angle_sr = 6.51e-7
                filters = [{ transmission_csv = "$(csv(a, "mg.csv", g, T))" }]
                sensitivity_csv = "$(csv(a, "al.csv", g, X))"
                """))
            t1 = diagnostic("tabulated"; paths = [a]).channels[1]
            @test t1.R ≈ c1.R rtol = 1e-12
            @test t1.cathode isa TabulatedCurve && length(t1.tables) == 1
            @test !any(i -> startswith(i.file, a) && i.level !== :warning, check_diagnostics(; paths = [builtin, a]))
        end
    end

    @testset "standalone tables (sessions)" begin
        mktempdir() do dir
            a, b = mkpath(joinpath(dir, "a")), mkpath(joinpath(dir, "b"))
            csv(a, "ch19.csv", [100.0, 1000.0, 20_000.0], [0.0, 2.0e6, 0.0])
            put(a, "campaign.toml", """
                schema = 1
                id = "group_dante1"
                extends = "nif_dante1"
                public = false
                [[channel]]
                number = 19
                energy_eV = 1000
                solid_angle_sr = 6.5e-7
                response_csv = "ch19.csv"
                """)
            d = diagnostics(; paths = [diagnostic_paths()[1], a])["group_dante1"]
            # The table, with its CSV copied beside it under another name, is read back to
            # the same definition and builds the same channels.
            t = diagnostic_table(d; csv = f -> (cp(f, joinpath(b, "copy.csv")); "copy.csv"))
            @test !haskey(t, "extends") && t["kind"] == "xray_power" && t["public"] == false
            @test t["channel"][end]["response_csv"] == "copy.csv"
            e = diagnostic_definition(t; file = "session", dir = b)
            @test e.id == d.id && e.name == d.name && !e.public && e.chain == ["session"]
            @test isempty(diagnostic_diff(d, e))
            @test all(x.R == y.R for (x, y) in zip(diagnostic(d).channels, diagnostic(e).channels))
            # the difference in keys, a CSV by content
            write(joinpath(b, "copy.csv"), "energy_eV,value\n100,0\n1000,3e6\n20000,0\n")
            t2 = deepcopy(t)
            t2["view"]["pixels"] = 200
            @test diagnostic_diff(d, diagnostic_definition(t2; dir = b)) ==
                  ["channel[19].response_csv", "view.pixels"]
            @test_throws ArgumentError diagnostic_definition(merge(t, Dict("extends" => "nif_dante1")))
            bad = deepcopy(t)
            bad["view"]["pixelz"] = 1
            @test_throws "view.pixelz" diagnostic_definition(bad; dir = b)
        end
    end

    @testset "schema checks" begin
        mktempdir() do dir
            put(dir, "typo.toml", defn("typo", chan("cathode = \"Cr\"\nthicknes_um = 3\n")))
            put(dir, "types.toml", defn("types", replace(chan("cathode = \"Cr\"\n"), "500" => "\"500\"")))
            put(dir, "material.toml", defn("material",
                chan("cathode = \"Cr\"\nfilters = [{ material = \"Unobtainium\", thickness_um = 1 }]\n")))
            put(dir, "nocathode.toml", defn("nocathode", chan()))
            put(dir, "ok.toml", defn("ok", chan("cathode = \"Cr\"\n")))
            put(dir, "nochannels.toml", "schema = 1\nid = \"nochannels\"\nextends = \"ok\"\nremove_channels = [1]\n")
            put(dir, "schema2.toml", "schema = 2\nid = \"future\"\nkind = \"xray_power\"\n")
            put(dir, "cycle.toml", "schema = 1\nid = \"x\"\nextends = \"y\"\n")
            put(dir, "cycle2.toml", "schema = 1\nid = \"y\"\nextends = \"x\"\n")
            put(dir, "kind.toml", "schema = 1\nid = \"k\"\nkind = \"spectrometer\"\n")
            put(dir, "csv.toml", defn("csv", chan("sensitivity_csv = \"missing.csv\"\n")))
            put(dir, "fov.toml", defn("fov", chan("cathode = \"Cr\"\nfield_of_view_mm = 0\n")))
            issues = check_diagnostics(; paths = [dir])
            has(file, key, level) = any(i -> basename(i.file) == file && occursin(key, i.key) && i.level === level,
                                        issues)
            @test has("typo.toml", "channel[1].thicknes_um", :error)
            @test has("types.toml", "channel[1].energy_eV", :error)
            @test has("material.toml", "channel[1].filters[1].material", :error)
            @test has("nocathode.toml", "channel[1].cathode", :missing)
            @test has("nochannels.toml", "channel", :missing)
            @test !any(i -> basename(i.file) == "ok.toml", issues)
            @test has("schema2.toml", "schema", :error)
            @test has("cycle.toml", "extends", :error) || has("cycle2.toml", "extends", :error)
            @test has("kind.toml", "kind", :error)
            @test has("csv.toml", "channel[1].sensitivity_csv", :error)
            @test has("fov.toml", "channel[1].field_of_view_mm", :error)
            @test_throws ArgumentError diagnostic("typo"; paths = [dir])
            @test_throws ArgumentError diagnostic("absent"; paths = [dir])
        end
    end

    @testset "public definitions" begin
        builtin = diagnostic_paths()[1:1]
        issues = check_diagnostics(; paths = builtin)
        # only values that are not public are reported, and nothing else
        @test all(i -> i.level === :missing, issues)
        @test Set((basename(i.file), i.key) for i in issues) ==
              Set([("nif_dante2.toml", "channel"); ("nif_sentinel_N170924.toml", "line_of_sight.phi_deg");
                   ("nif_gleh2.toml", "filters"); ("nif_inflight_radiography.toml", "line_of_sight.phi_deg");
                   ("nif_inflight_radiography.toml", "filters");
                   [("omega_dante.toml", "channel[$n].solid_angle_sr") for n in 1:18]])
        # The half-maximum midpoint of each channel, from the modeled filters, grid, mirror
        # and XRD, is checked against the energy the source tabulates. Kemp 2020 gives the
        # peak sensitivity from the calibrated responses, Fournier 2010 and May 2015 give
        # band centers, and Rubery 2023 is the fourth source. This is an independent check
        # of the transcriptions and the models; nothing is fitted.
        mid(c) = (k = argmax(c.R); i = findprev(<(c.R[k] / 2), c.R, k); j = findnext(<(c.R[k] / 2), c.R, k);
                  (c.E[i+1] + c.E[j-1]) / 2)
        ids = ["nif_dante1_2009", "nif_dante1_2012", "nif_dante1_N170924", "nif_dante1_N180129",
               "nif_dante1_N180604", "nif_dante1_2021"]
        r = [mid(c) / c.energy for id in ids for c in diagnostic(id; paths = builtin).channels]
        @test length(r) == 108
        @test all(x -> abs(x - 1) < 0.2, r)
        @test count(x -> abs(x - 1) <= 0.05, r) >= 95             # 97 of 108 (2026-10-29)
        # The values that are not public are supplied: the solid angles of the Omega Dante,
        # whose C and Be mirrors then build, and the line of sight and cathodes of Sentinel,
        # with nominal energies from the peaks of the responses.
        mktempdir() do dir
            put(dir, "o.toml", "schema = 1\nid = \"o\"\nextends = \"omega_dante\"\n" *
                join("[[channel]]\nnumber = $n\nsolid_angle_sr = 1e-6\n" for n in 1:18))
            cat = ["Ni", "Ni", "Cr", "Cr", "Al", "Cr", "Al", "Al", "Ni", "Al", "Cr", "Cr", "Ni", "Al", "Ni", "Al"]
            put(dir, "s.toml", "schema = 1\nid = \"s\"\nextends = \"nif_sentinel_N170924\"\n" *
                "[line_of_sight]\nphi_deg = 315.0\n" * join("[[channel]]\nnumber = $n\ncathode = \"$(cat[n])\"\n" for n in 1:16))
            o = diagnostic("o"; paths = [builtin; dir])
            @test o.channels[3].mirror == GrazingMirror(:Be, 3.5)
            @test all(c -> all(isfinite, c.R) && maximum(c.R) > 0, o.channels)
            s = diagnostic("s"; paths = [builtin; dir])
            @test (s.theta, s.phi) == (90.0, 315.0) && length(s.channels) == 16
            @test all(c -> c.energy == c.E[argmax(c.R)], s.channels)
            @test s.channels[3].grid == 0.35
        end
        @test_throws ArgumentError DanteResponse(1, 500; cathode = :Al, solid_angle = 1e-6, mirror = (:C, 5.0))
    end

    @testset "field of view and reference area" begin
        mktempdir() do dir
            put(dir, "base.toml", defn("base", chan("cathode = \"Cr\"\n")))
            put(dir, "wide.toml", "schema = 1\nid = \"wide\"\nextends = \"base\"\n[view]\n" *
                "field_of_view_mm = 60\ncenter_part = \"capsule\"\narea_part = \"wall\"\n")
            put(dir, "wider.toml", "schema = 1\nid = \"wider\"\nextends = \"wide\"\n[view]\n" *
                "area_mm2 = 5.0\ncenter_mm = [0, 0, 1]\nthrough = \"leh_top\"\n")
            put(dir, "both.toml", "schema = 1\nid = \"both\"\nextends = \"base\"\n[view]\n" *
                "field_of_view_mm = 60\narea_mm2 = 5.0\narea_part = \"wall\"\n")
            put(dir, "nofov.toml", "schema = 1\nid = \"nofov\"\nextends = \"base\"\n[view]\ncenter_mm = [0, 0, 1]\n")
            put(dir, "open.toml", "schema = 1\nid = \"open\"\nextends = \"wide\"\n[view]\nthrough = \"leh_bottom\"\narea_open = true\n")
            csv(dir, "a.csv", [0.0, 10.0], [8.0, 4.0])
            put(dir, "hist.toml", "schema = 1\nid = \"hist\"\nextends = \"open\"\n[view]\narea_history_csv = \"a.csv\"\n")
            @test diagnostic("open"; paths = [dir]).area === :open                # area_part dropped
            h = diagnostic("hist"; paths = [dir]).area
            @test h isa TabulatedCurve && h(5.0) == 6.0
            v = diagnostic("wide"; paths = [dir])
            @test (v.field_of_view, v.center, v.area, v.through) == (60.0, :capsule, :wall, nothing)
            w = diagnostic("wider"; paths = [dir])                  # the inherited alternatives dropped
            @test (w.field_of_view, w.center, w.area, w.through) == (60.0, Briareus.Vec3(0, 0, 1), 5.0, :leh_top)
            @test diagnostic("base"; paths = [dir]).field_of_view === nothing
            @test diagnostic("base"; paths = [dir]).through === :leh_bottom
            issues = check_diagnostics(; paths = [dir])
            @test any(i -> basename(i.file) == "both.toml" && i.key == "view.area_part" && i.level === :error, issues)
            @test any(i -> basename(i.file) == "nofov.toml" && i.key == "view" && i.level === :error, issues)
        end
    end

    @testset "named ports" begin
        # The NIF table (User Guide 2024-09, Table 5-1) has 110 ports, and each name is
        # within 1° of its angles. This checks the transcription, since the names round or
        # truncate the angles.
        P = NIF_DIAGNOSTIC_PORTS
        named(r) = parse.(Float64, split(r[1][2:end], "-"))
        @test length(P) == 110 && allunique(first.(P))
        @test all(r -> all(abs.(named(r) .- (r[2], r[3])) .< 1), P)
        @test port_angles(:nif, "P143-274") == (143.25, 274.0)
        @test port_angles(:nif, "P 143-274") == port_angles(:nif, "143-274") == (143.25, 274.0)
        @test port_angles(:nif, "090-078") == (90.0, 78.75)
        @test port_angles(:nif, "Q31B") == port_angles(:nif, nif_port("Q31B"))   # quads as before
        @test_throws KeyError port_angles(:nif, "P1-2")
        @test port_frame(:nif, "P143-274").R[:, 3] ≈ port_vector(143.25, 274.0) rtol = 1e-12
        # The port list repeats the table, and every port with a role is a table port.
        D = diagnostic_ports(:nif)
        @test [(p.name, p.theta, p.phi, p.diameter) for p in D] == collect(P)
        @test !any(a -> any(r -> r[1] == a.first, P), NIF_PORT_ALIASES)   # an alias is never a table name
        @test all(r -> any(p -> p.name == r.first && p.role == r.second, D), NIF_PORT_ROLES)
        @test sort!([p.name for p in D if p.role != ""]) == sort!(first.(collect(NIF_PORT_ROLES)))
        @test diagnostic_port(:nif, "090-078") == diagnostic_port(:nif, "p 90-78") == D[findfirst(p -> p.name == "P90-78", D)]
        @test diagnostic_port(:nif, "P90-78").role == "DIM" && diagnostic_port(:nif, "90-348").role == "TANDM"
        # The User Guide's text name 90-124 is the table's P90-123 in each name form.
        T = diagnostic_port(:nif, "P90-123")
        @test (T.role, T.alias) == ("TANDM", "P90-124") && T.phi == 123.75
        @test diagnostic_port(:nif, "90-124") == diagnostic_port(:nif, "P90-124") == diagnostic_port(:nif, "090-124") == T
        @test port_angles(:nif, "90-124") == port_angles(:nif, "P90-123") == (90.0, 123.75)
        @test all(a -> diagnostic_port(:nif, a.second) !== nothing && diagnostic_port(:nif, a.first).name == a.second, NIF_PORT_ALIASES)
        @test count(p -> p.alias != "", D) == length(NIF_PORT_ALIASES)
        @test diagnostic_port(:nif, "P1-2") === diagnostic_port(:nif, "Q31B") === diagnostic_port(:omega, "P90-78") === nothing
        @test isempty(diagnostic_ports(:omega)) && isempty(diagnostic_ports(:custom))
        # The built-in definitions name their ports. Dante 1 moves from the 143° of the
        # papers to the 143.25° of the table, and the angles of the rest are unchanged.
        builtin = diagnostic_paths()[1:1]
        ang(id) = (v = diagnostic(id; paths = builtin); (v.theta, v.phi))
        @test all(id -> ang(id) == (143.25, 274.0),
                  ["nif_dante1", "nif_dante1_2021", "nif_dante1_2012", "nif_dante1_2009", "nif_dante1_N170924",
                   "nif_dante1_N180129", "nif_dante1_N180604"])
        @test (ang("nif_sxi_lower"), ang("nif_sxi_upper")) == ((161.0, 326.25), (18.0, 123.75))
        mktempdir() do dir
            los(id, body) = "schema = 1\nid = \"$id\"\nkind = \"xray_power\"\n" * body * "\n" *
                            chan("cathode = \"Cr\"\n")
            put(dir, "named.toml", los("named", "facility = \"NIF\"\n[line_of_sight]\nport = \"P90-315\""))
            put(dir, "both.toml", los("both", "facility = \"NIF\"\n[line_of_sight]\nport = \"P90-315\"\ntheta_deg = 90.0"))
            put(dir, "nofac.toml", los("nofac", "[line_of_sight]\nport = \"P90-315\""))
            put(dir, "omega.toml", los("omega", "facility = \"Omega\"\n[line_of_sight]\nport = \"H16I\""))
            put(dir, "unknown.toml", los("unknown", "facility = \"NIF\"\n[line_of_sight]\nport = \"P91-315\""))
            # angles in a file that extends a named port replace it
            put(dir, "angles.toml", "schema = 1\nid = \"angles\"\nextends = \"nif_dante1\"\n" *
                "[line_of_sight]\ntheta_deg = 143.0\nphi_deg = 274.0\n")
            put(dir, "half.toml", "schema = 1\nid = \"half\"\nextends = \"nif_dante1\"\n[line_of_sight]\ntheta_deg = 143.0\n")
            n = diagnostic("named"; paths = [dir])
            @test (n.theta, n.phi) == (90.0, 315.0)
            a = diagnostic("angles"; paths = [builtin; dir])
            @test (a.theta, a.phi) == (143.0, 274.0) && a.channels == dante1().channels
            issues = check_diagnostics(; paths = [builtin; dir])
            has(file, key, level) = any(i -> basename(i.file) == file && i.key == key && i.level === level, issues)
            @test has("both.toml", "line_of_sight.theta_deg", :error)
            @test has("nofac.toml", "facility", :missing)
            @test has("omega.toml", "line_of_sight.port", :error)
            @test has("unknown.toml", "line_of_sight.port", :error)
            @test has("half.toml", "line_of_sight.phi_deg", :missing)
            @test !any(i -> basename(i.file) in ("named.toml", "angles.toml"), issues)
        end
    end

    @testset "configuration file and search path" begin
        mktempdir() do dir
            cfg = joinpath(dir, "cfg", "config.toml")
            # names that a random temporary directory name (`jl_` and six characters) cannot contain
            g1, g2, g3 = (mkpath(joinpath(dir, s)) for s in ("saved_path", "session_only", "env_path"))
            withenv("BRIAREUS_CONFIG" => cfg, "BRIAREUS_DIAGNOSTICS" => g3) do
                @test diagnostic_config_path() == cfg
                p = add_diagnostic_path(g1)
                @test isfile(cfg)
                @test p == [diagnostic_paths()[1], normpath(g1), normpath(g3)]
                add_diagnostic_path(g1)                                 # once only
                @test count(==(normpath(g1)), diagnostic_paths()) == 1
                add_diagnostic_path(g2; save = false)
                @test diagnostic_paths()[end] == normpath(g2)
                @test !occursin("session_only", read(cfg, String)) && occursin("saved_path", read(cfg, String))
                remove_diagnostic_path(g2; save = false)
                remove_diagnostic_path(g1)
                @test diagnostic_paths() == [diagnostic_paths()[1], normpath(g3)]
                @test diagnostic_paths(builtin = false) == [normpath(g3)]
                @test_throws ArgumentError add_diagnostic_path(joinpath(dir, "none"))
            end
        end
    end

    @testset "a registered kind" begin
        spec = Dict("gain" => DiagnosticField(Real; required = true))
        register_diagnostic_kind(:test_counter, spec, (d; scale = 1) -> scale * d.data["gain"])
        mktempdir() do dir
            put(dir, "c.toml", "schema = 1\nid = \"counter\"\nkind = \"test_counter\"\ngain = 3.0\n")
            @test diagnostic("counter"; paths = [dir]) == 3.0
            @test diagnostic("counter"; paths = [dir], scale = 2) == 6.0
            put(dir, "d.toml", "schema = 1\nid = \"counter2\"\nextends = \"counter\"\ngain = 5.0\n")
            @test diagnostic("counter2"; paths = [dir]) == 5.0
        end
        delete!(Briareus._DIAGNOSTIC_KINDS, :test_counter)
    end

    @testset "lines of sight without a field of view" begin
        # The fixed NIF instruments that are public by location only build a line without
        # width. The angles are the NIF User Guide's (2024-09, Table 6-1 and Appendix E):
        # a port of Table 5-1 where the location is one, and the printed angles otherwise.
        builtin = diagnostic_paths()[1:1]
        defs = diagnostics(; paths = builtin)
        los = sort!([id for (id, d) in defs if d.kind === :line_of_sight])
        ref = Dict("nif_spider" => (7.0, 90.0), "nif_fflex" => port_angles(:nif, "P90-110"),
                   "nif_ehxi" => port_angles(:nif, "P90-110"), "nif_nis1" => port_angles(:nif, "P90-315"),
                   "nif_nis2" => (5.0, 225.0), "nif_nis3" => port_angles(:nif, "P90-213"),
                   "nif_ntof_spec_e" => port_angles(:nif, "P90-174"), "nif_ntof_spec_a" => port_angles(:nif, "P116-316"),
                   "nif_ntof_spec_sp" => port_angles(:nif, "P161-56"), "nif_ntof_spec_np" => port_angles(:nif, "P18-303"),
                   "nif_ntof_spec_pl" => port_angles(:nif, "P63-70"), "nif_mrs" => (77.0, 324.0),
                   "nif_grh" => port_angles(:nif, "P64-20"), "nif_gcd" => port_angles(:nif, "P64-275"))
        @test los == sort!(collect(keys(ref)))
        lines = Dict(id => diagnostic(defs[id]) for id in los)
        @test all(id -> lines[id] isa SightLine && lines[id].radius == 0 && lines[id].end_radius == 0 &&
                        lines[id].distance == Inf && lines[id].center == zero(Vec3), los)
        @test all(id -> isapprox(lines[id].axis, port_vector(ref[id]...); rtol = 1e-12), los)
        @test all(id -> lines[id] == sight_line(defs[id]) && lines[id].name == defs[id].name, los)
        @test Set(get(defs[id].data, "radiation", "") for id in los) == Set(["x-ray", "neutron", "gamma"])
        # A file that extends such a definition can specify the instrument's field of view.
        mktempdir() do dir
            put(dir, "f.toml", "schema = 1\nid = \"fflex_field\"\nextends = \"nif_fflex\"\n[view]\nfield_of_view_mm = 20.0\n")
            l = diagnostic("fflex_field"; paths = [builtin; dir])
            @test l.radius == 10.0 && l.axis == lines["nif_fflex"].axis
            put(dir, "g.toml", "schema = 1\nid = \"bad\"\nkind = \"line_of_sight\"\nradiation = \"light\"\n" *
                               "[line_of_sight]\ntheta_deg = 90.0\nphi_deg = 0.0\n")
            @test ("g.toml", "radiation", :error) in
                  [(basename(i.file), i.key, i.level) for i in check_diagnostics(; paths = [builtin; dir])]
        end
        # A definition of another kind without a field of view gives no line of sight.
        @test_throws ArgumentError sight_line("nif_dante2"; paths = builtin)
    end
end
