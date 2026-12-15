# This file tests the VisRad interchange (src/visrad_io.jl, src/visrad_kit.jl) with round trips and with rows
# copied from the VisRad 21.1.1 manual, https://prism-cs.com/Manuals/VisRad/.

using Briareus: _vr_key, _vr_rotation, _vr_reference_angle

@testset "VisRad interchange" begin

vrdir = mktempdir()
vrfile(name, text) = (p = joinpath(vrdir, name); write(p, text); p)
same_spot(s, t; rtol = 1e-9) = isapprox(s.a, t.a; rtol) && isapprox(s.b, t.b; rtol) &&
    isapprox(s.order, t.order; rtol) && (s.a == s.b || isapprox(mod(s.angle - t.angle + π / 2, π) - π / 2, 0; atol = 1e-9))

@testset "names" begin
    @test _vr_key("BL115") == "B115"          # NIF "BL" prefix (laser_beam_data_files.html)
    @test _vr_key("b115") == "B115"
    @test _vr_key("Beam_10") == "Beam_10"     # OMEGA
    @test _vr_key("10") == "Beam_10"          # older "Beam #" column
    @test _vr_key("BL-25") == "Beam_25"
    @test _vr_key("Beam_25_P9") == "Beam_25_P9"
    @test _vr_key("Q31B") == "Q31B"
    @test _vr_key("B01") == "B01"
end

@testset "NIF SST pointing" begin
    # header exactly as in the SST import screenshot (revision_history.html, v21.0.0)
    @test VISRAD_SST_COLUMNS[2] == "Pointing: Beam Aim Point X (mm)"
    @test VISRAD_SST_COLUMNS[5] == "Pointing: Beam Aim Point Beam Defocus (mm)"
    # per-beam round trip, some beams off
    nb = nif_beams()
    bs = [i % 5 == 0 ? remake(b; power = 0.0) :
          remake(b; aim = (0.013i, -0.007i, 0.5 - 0.002i), defocus = 0.003i - 0.2) for (i, b) in enumerate(nb)]
    p = write_visrad_sst(joinpath(vrdir, "beams_sst.csv"), bs)
    @test count(!isempty, readlines(p)) == 1 + count(b -> b.power > 0, bs)
    rb = read_visrad_sst(p; template = nif_beams())
    @test [b.name for b in rb] == [b.name for b in bs]
    @test all(isapprox(a.aim, b.aim; atol = 1e-9) for (a, b) in zip(rb, bs))
    @test all(isapprox(a.defocus, b.defocus; atol = 1e-9) for (a, b) in zip(rb, bs) if b.power > 0)
    @test [a.power for a in rb] == [b.power for b in bs]
    @test all(a.port == b.port && a.spot == b.spot for (a, b) in zip(rb, bs))
    # Quads are expanded to four beams on write and aggregated on read.
    q = nif_quads()
    qs = [i % 7 == 0 ? remake(b; power = 0.0) : remake(b; aim = (0.1i, -0.05i, 0.3), defocus = 0.01i)
          for (i, b) in enumerate(q)]
    pq = write_visrad_sst(joinpath(vrdir, "quads_sst.csv"), qs)
    rq = read_visrad_sst(pq; template = nif_quads())
    @test all(isapprox(a.aim, b.aim; atol = 1e-9) for (a, b) in zip(rq, qs))
    @test [a.power for a in rq] == [b.power for b in qs]
    # The per-beam file of the quads is read into per-beam beams pointed like their quads.
    rbq = read_visrad_sst(pq; template = nif_beams())
    i31 = findfirst(b -> b.name == "Q31B", qs)
    @test all(b.aim ≈ qs[i31].aim for b in rbq if b.quad == "Q31B")
    # A foreign file has a preamble, BL names, cm units, an extra column and a beam without
    # pointing.
    pf = vrfile("foreign_sst.csv", """
        Shot N000000-000-999 pointing export
        Beam,Pointing: Beam Aim Point X (cm),Pointing: Beam Aim Point Y (cm),Pointing: Beam Aim Point Z (cm),Pointing: Beam Aim Point Beam Defocus (cm),Comment
        BL115,0.1,0.2,-0.3,0.05,first
        B116,,,,,no pointing
        """)
    rf = @test_logs min_level = Base.CoreLogging.Warn read_visrad_sst(pf; template = nif_beams())
    i115 = findfirst(b -> b.name == "B115", rf)
    @test rf[i115].aim ≈ [1.0, 2.0, -3.0] && rf[i115].defocus ≈ 0.5 && rf[i115].power == 2.0
    @test rf[i115+1].power == 0                      # B116 has no pointing data, so it is off
    @test count(b -> b.power > 0, rf) == 1
    @test_throws ArgumentError read_visrad_sst(vrfile("bad.csv", "Beam,X\nB115,1\n"))
end

@testset "Laser Beam Summary: manual example" begin
    # Rows copied from the v21 summary dialog in laser_summary_table.html
    # (images/laser_summary.jpg, OMEGA). Power and later columns are cut off there.
    pm = vrfile("manual_summary.csv", """
        Cluster,Beam ID,On/Off,Polar Ang,Azm Ang,Pt Ref-CS,Pt Geom,Pt Param-1,Pt Param-2,Pt Param-3,Focus offset,TC Pt Pos-x,TC Pt Pos-y,TC Pt Pos-z
        Backlighter_beams,Beam_10,On,58.85,5.94,Pb_Bi_foil,Cartesian,0,0,0,-0.215,-0.03643,0.09028,-0.004198
        Cone_3,Beam_25,On,158.59,90.00,LEH_top,Cartesian,0,0,0,0,-0.05104,0.01658,-0.02684
        Backlighter_beams,Beam_28,On,58.85,318.06,Pb_Bi_foil,Cartesian,0,0,0,-0.215,-0.08254,-0.05163,-0.004198
        Backlighter_beams,Beam_31,On,42.02,342.00,Pb_Bi_foil,Cartesian,0,0,0,-0.215,-0.08254,0.02682,0.04428
        Cone_2,Beam_40,On,81.25,185.46,LEH_top,Cartesian,0,0,0.01,0,-0.05954,0.01935,-0.03131
        Cone_3,Beam_50,On,137.98,90.00,LEH_top,Cartesian,0,0,0,0,-0.05104,0.01658,-0.02684
        """)
    mb = read_visrad_summary(pm)
    byname = Dict(b.name => b for b in mb)
    @test length(mb) == 6 && all(b -> b.power == 1.0, mb)
    @test all(isapprox.(port_angles(byname["Beam_31"]), (42.02, 342.0); atol = 1e-9))
    @test byname["Beam_10"].defocus ≈ -2.15                   # cm → mm
    # TC Pt Pos is the focus. Three beams aimed at the foil origin with focus offset
    # -0.215 cm decode to one aim point, within the 4-digit precision of the table.
    foil_aims = [byname[n].aim for n in ("Beam_10", "Beam_28", "Beam_31")]
    @test maximum(norm(a - foil_aims[1]) for a in foil_aims) < 2e-3
    # With zero focus offset, TC Pt Pos is the reference point itself.
    @test byname["Beam_25"].aim ≈ 10 .* [-0.05104, 0.01658, -0.02684]
    @test byname["Beam_50"].aim ≈ byname["Beam_25"].aim
    # Beam_40 is pointed 0.01 cm along the LEH axis from the LEH origin
    @test norm(byname["Beam_40"].aim - byname["Beam_25"].aim) ≈ 0.1 atol = 2e-3
    # The older dialog (intro/images/laser_summary.jpg) has the columns "Beam #", "Pt CS"
    # and "Ro".
    po = vrfile("old_summary.csv", """
        Cluster,Beam #,On/Off,Polar Ang,Azm Ang,Pt Ref CS,Pt CS,Pt X-1,Pt X-2,Pt X-3,Focus offset,Power,Sp Prof,Ro
        Cone_2b,16,On,98.75,318.54,end_cap_2,Cartesian,0,0,0.025,0,0.5,Uniform,50
        """)
    @test_throws ArgumentError read_visrad_summary(po)   # pointed in a component frame, no TC columns
    pt = vrfile("old_summary_tc.csv", """
        Cluster,Beam #,On/Off,Polar Ang,Azm Ang,Pt Ref CS,Pt CS,Pt X-1,Pt X-2,Pt X-3,Focus offset,Power,Sp Prof,Ro
        Cone_2b,16,On,98.75,318.54,Target Chamber,Cartesian,0,0,0.025,0.01,0.5,Uniform,50
        Cone_1b,10,Off,58.58,5.94,TCC,Cartesian,0,0,0,0.06,0.5,Uniform,50
        Cone_1b,21,On,121.15,329.94,Target Chamber,Spherical,0.1,90,90,0,T-0.45,Uniform,50
        """)
    ot = @test_logs (:warn, r"time-dependent") match_mode = :any read_visrad_summary(pt)
    @test [b.name for b in ot] == ["Beam_16", "Beam_10", "Beam_21"]
    @test ot[1].aim ≈ [0, 0, 0.25] && ot[1].defocus ≈ 0.1 && ot[1].power == 0.5
    @test ot[2].power == 0 && ot[2].aim == zeros(3)
    @test isapprox(ot[3].aim, [0, 1.0, 0]; atol = 1e-12) && ot[3].power ≈ 0.45
    @test ot[1].spot.a ≈ 0.05 && ot[1].spot.a == ot[1].spot.b   # Ro = 50 µm
    @test ot[1].spot.order == 50                                # "Uniform" is a flat top
end

@testset "Laser Beam Summary round trip" begin
    rng = Random.MersenneTwister(7)
    nb = nif_beams()
    bs = map(enumerate(nb)) do (i, b)
        sp = SuperGaussianSpot(0.5 + 0.4rand(rng), 0.3 + 0.2rand(rng); order = 2 + 6rand(rng),
                               angle = π * rand(rng))
        remake(b; aim = 0.5 .* randn(rng, 3), defocus = randn(rng), power = i % 9 == 0 ? 0.0 : 1 + rand(rng),
               spot = sp)
    end
    p = write_visrad_summary(joinpath(vrdir, "summary.csv"), bs)
    rb = read_visrad_summary(p; template = nif_beams())
    @test all(isapprox(a.aim, b.aim; atol = 1e-8) for (a, b) in zip(rb, bs))
    @test all(isapprox(a.defocus, b.defocus; atol = 1e-8) for (a, b) in zip(rb, bs))
    @test all(isapprox(a.power, b.power; atol = 1e-9) for (a, b) in zip(rb, bs))
    @test all(same_spot(a.spot, b.spot) for (a, b) in zip(rb, bs))
    # Without a template, the beams are rebuilt from the port angles in the file.
    rn = read_visrad_summary(p)
    @test [b.name for b in rn] == [b.name for b in bs]
    @test all(isapprox(a.port, b.port; atol = 1e-9) for (a, b) in zip(rn, bs))
    @test all(same_spot(a.spot, b.spot) for (a, b) in zip(rn, bs))
    # the other rotation sense is self-consistent but mirrors the spot
    pt = write_visrad_summary(joinpath(vrdir, "summary_t.csv"), bs; rotation_sense = :target)
    rt = read_visrad_summary(pt; template = nif_beams(), rotation_sense = :target)
    @test all(same_spot(a.spot, b.spot) for (a, b) in zip(rt, bs))
    # a spot with a < b is written as major/minor and read back as the same profile
    b0 = remake(nb[1]; spot = SuperGaussianSpot(0.3, 0.6; order = 4.0, angle = 0.4))
    r0 = only(read_visrad_summary(write_visrad_summary(joinpath(vrdir, "ab.csv"), [b0])))
    x = b0.aim + 0.3 * normalize(cross(b0.port, [0.2, 0.5, 0.7]))
    @test intensity(r0, x) ≈ intensity(b0, x) rtol = 1e-8
    # NIF spots (major axis along φ̂) have rotation 0 in either sense
    @test _vr_rotation(nif_spot(:outer44), :beam) == 0 == _vr_rotation(nif_spot(:outer44), :target)
    # The VisRad rotation is relative to the horizontal of the quad. At rotation 0 the major
    # axis of a NIF beam lies along the φ̂ of its quad port, which for B111 is turned -1.60°
    # from the beam φ̂. A VisRad 21 deposition on a plate normal to B111 fitted -1.58°. For
    # quads, and for beams that belong to no quad, the φ̂ of the port is used.
    b111 = nb[findfirst(b -> b.name == "B111", nb)]
    ref = _vr_reference_angle(b111)
    @test rad2deg(ref) ≈ -1.60 atol = 0.01
    @test _vr_reference_angle(nif_quads()[1]) == 0 && _vr_reference_angle(omega_beams()[1]) == 0
    @test _vr_rotation(SuperGaussianSpot(0.6, 0.4; angle = π / 2 + ref), :beam, ref) ≈ 0 atol = 1e-12
    # quads expand and aggregate, OMEGA beams keep their names
    q = nif_quads()
    q2 = [remake(b; aim = (0.02i, 0.0, -0.01i), defocus = 0.1) for (i, b) in enumerate(q)]
    rq = read_visrad_summary(write_visrad_summary(joinpath(vrdir, "q.csv"), q2); template = nif_quads())
    @test all(isapprox(a.aim, b.aim; atol = 1e-8) && isapprox(a.power, b.power; rtol = 1e-12)
              for (a, b) in zip(rq, q2))
    ob = omega_beams()
    ro = read_visrad_summary(write_visrad_summary(joinpath(vrdir, "o.csv"), ob); template = omega_beams())
    @test all(same_spot(a.spot, b.spot) && a.power ≈ b.power for (a, b) in zip(ro, ob))
end

@testset "phase plates" begin
    # VisRad's NIF CPP table (HWHM radii) against Briareus's measured-profile fits
    for (plate, cone) in (("Rev3 Inner Cone 2W CPP", :inner23), ("1.0 Rev1a Inner Cone 2W CPP", :inner30),
                          ("Rev3 Outer Cone 2W CPP", :outer44), ("1.0 Rev1 Outer Cone 2W CPP", :outer50))
        s, t = visrad_spot(plate), nif_spot(cone)
        @test isapprox(s.a, t.a; rtol = 0.02) && isapprox(s.b, t.b; rtol = 0.02)
        @test s.angle ≈ t.angle
    end
    s = visrad_spot("OMEGA E-IDI-300 DPP")
    @test s.a ≈ 0.144 && s.b ≈ 0.106 && s.order == 4.3      # 1/e radii in µm in the manual
    @test visrad_spot("Type F").a ≈ 0.315 / log(1 / 0.03)^(1 / 2)
    @test_throws ArgumentError visrad_spot("no such plate")
end

@testset "power files" begin
    q = nif_quads()
    pulses = Dict(:inner23 => PulseShape([0, 1, 5, 6], [0, 4, 8, 0]),
                  :inner30 => PulseShape([0, 2, 6], [0, 6, 0]),
                  :outer44 => PulseShape([0.5, 1, 5.5, 6.5], [0, 8, 8, 0]),
                  :outer50 => PulseShape([0, 3, 6], [0, 10, 0]))
    p = write_visrad_powers(joinpath(vrdir, "powers.csv"), q, pulses)
    @test startswith(readline(p), "time (ns),B")
    raw = read_visrad_powers(p)
    @test length(raw) == 192
    @test raw[:B115](3.0) ≈ pulses[q[findfirst(x -> x.name == "Q11B", q)].group](3.0) / 4
    rq = read_visrad_powers(p; template = nif_quads())
    ts = range(-1, 8; length = 91)
    @test all(isapprox(rq[Symbol(x.name)].(ts), pulses[x.group].(ts); atol = 1e-8) for x in q)
    # The readers key by Symbol, so the pulses compose with with_pulses by beam name.
    @test [b.power for b in with_pulses(q, rq, 3.0; by = :beam)] ≈ [b.power for b in with_pulses(q, pulses, 3.0)]
    @test_throws KeyError with_pulses(nif_beams(), rq, 3.0; by = :beam)
    rt = write_visrad_powers(joinpath(vrdir, "rt.csv"), q, rq; by = :beam)
    @test all(isapprox(read_visrad_powers(rt; template = q)[Symbol(x.name)].(ts), rq[Symbol(x.name)].(ts); atol = 1e-8) for x in q)
    # The examples of the manual have NIF "BL" names (import_tdep_laser_powers.jpg), the
    # OMEGA name "Beam_10", and negative powers set to zero (import_tdep_beam_powers.html).
    pf = vrfile("tdep.csv", "time (ns),BL115,BL116,Beam_10\n0,0,0,0\n1,2.5,-0.1,0.5\n2,0,0,0\n")
    f = read_visrad_powers(pf)
    @test f[:B115](1.0) == 2.5 && f[:B116](1.0) == 0 && f[:Beam_10](0.5) == 0.25
    fb = read_visrad_powers(pf; template = nif_beams())
    @test keys(fb) == Set([:B115, :B116])
    @test pulse_energy(fb[:B115]) ≈ 2.5
    # The next file has seconds in the header, and the one after it uses the direct Dict
    # form.
    ps = vrfile("tdep_s.csv", "time (s),B111\n0,0\n1e-9,1\n2e-9,0\n")
    @test read_visrad_powers(ps)[:B111](1.0) ≈ 1
    pd = write_visrad_powers(joinpath(vrdir, "pd.csv"), Dict(:B111 => PulseShape([0, 1, 2], [0, 3, 0])))
    @test read_visrad_powers(pd)[:B111](0.5) ≈ 1.5
    # A standard pulse-shape library file gives W versus s.
    pl = vrfile("pulse.dat", "# square\n0.0 0.0\n1.0e-10 5.0e11\n1.1e-9 5.0e11\n1.2e-9 0.0\n")
    sh = read_visrad_pulse_shape(pl)
    @test sh.t ≈ [0, 0.1, 1.1, 1.2] && sh(0.5) ≈ 0.5
end

@testset "result tables and fits" begin
    # The element table is laid out as in surf_elem_table.jpg, with whitespace separators
    # and units in the headers.
    pe = vrfile("elems.txt", """
        Z (cm) Azim. ang (deg) Radius (cm) Surf Index Emis T (eV) Rad T (eV) Flux In (TW/cm2) Flux Out (TW/cm2)
        1.0350e-01 1.5000e+01 7.8164e-02 0 6.2594e+01 9.5558e+01 8.5741e+00 1.5785e+00
        1.0350e-01 4.5000e+01 7.8164e-02 1 6.1132e+01 9.3326e+01 7.8007e+00 1.4361e+00
        1.0350e-01 7.5000e+01 7.8164e-02 2 6.1567e+01 9.3991e+01 8.0255e+00 1.4775e+00
        """)
    tb = read_visrad_table(pe)
    @test tb.header == ["Z (cm)", "Azim. ang (deg)", "Radius (cm)", "Surf Index", "Emis T (eV)",
                        "Rad T (eV)", "Flux In (TW/cm2)", "Flux Out (TW/cm2)"]
    @test size(tb.data) == (3, 8) && tb.data[2, 7] == 7.8007
    # The power summary is laid out as in power_summary_table.jpg, with object names as
    # labels.
    pp = vrfile("psd.txt", """
        Object\tSurface Area (cm2)\tIncident Rad Pwr\tEmitted Rad Pwr\tPwr Src Term\tLaser Pwr Dep
        hohlraum_barrel\t1.156e-01\t1.131e+00\t1.583e+00\t1.375e+00\t5.000e+00
        capsule\t5.027e-03\t4.894e-02\t3.426e-02\t0.000e+00\t0.000e+00
        Total (all objects)\t1.478e-01\t1.358e+00\t1.650e+00\t1.375e+00\t5.000e+00
        """)
    ts = read_visrad_table(pp)
    @test ts.labels == ["hohlraum_barrel", "capsule", "Total (all objects)"]
    @test ts.header[end] == "Laser Pwr Dep" && ts.data[1, end] == 5.0
    # The Legendre and Y_LM fits use the VisRad normalization, Y_00 = 1 and
    # A_L0 = A_L/√(2L+1).
    rng = Random.MersenneTwister(3)
    θ = acosd.(2 .* rand(rng, 400) .- 1)
    φ = 360 .* rand(rng, 400)
    f = 9.7 .+ 2.5 .* legendre.(2, cosd.(θ)) .+ 0.13 .* legendre.(4, cosd.(θ))
    A = visrad_legendre_fit(θ, f; terms = (0, 2, 4))
    @test A ≈ [9.7, 0, 2.5, 0, 0.13]
    Y = visrad_ylm_fit(θ, φ, f; lmax = 4)
    @test Y[mode_index(0, 0)] ≈ 9.7 && Y[mode_index(2, 0)] ≈ 2.5 / sqrt(5) && Y[mode_index(4, 0)] ≈ 0.13 / 3
    @test abs(1.143 * sqrt(5) - 2.563) / 2.563 < 0.005      # the example pair in the manual
    g = 1 .+ 0.2 .* sind.(θ) .* cosd.(φ) .- 0.1 .* sind.(θ) .^ 2 .* sind.(2 .* φ)
    Yg = visrad_ylm_fit(θ, φ, g; lmax = 2)
    @test Yg[mode_index(1, 1)] ≈ 0.2 / sqrt(3)               # Y_11 = √3 sinθ cosφ
    @test Yg[mode_index(2, -2)] ≈ -0.1 / (sqrt(2) * sqrt(5 / 24) * 3)
end

@testset "benchmark kit and comparison" begin
    t = hohlraum(nz = 8, nphi = 12, capsule_ntheta = 8, capsule_nphi = 12)
    q = filter(b -> b.group in (:inner30, :outer44), nif_quads())
    q = [remake(b; aim = (0, 0, sign(b.port[3]) * 4.0)) for b in q]
    pulses = Dict(:inner30 => PulseShape([0, 1, 3], [0, 6, 6]), :outer44 => PulseShape([0, 3], [0, 9]))
    kit = write_visrad_kit(joinpath(vrdir, "kit"), t, q; pulses, time = 2.0, notes = "test case")
    @test all(isfile, values(kit.files))
    @test kit.results["Laser delivered"] ≈ 6.0 * length(q)          # both pulses at 6 TW at t = 2 ns
    @test read_visrad_summary(kit.files[:summary]; template = q)[1].power ≈ 6.0
    readme = read(kit.files[:readme], String)
    @test occursin("cylinder: radius 2.875 mm", readme) && occursin("pointing_sst.csv", readme)
    # SST and summary in the kit reproduce the beams
    rq = read_visrad_sst(kit.files[:sst]; template = q)
    @test all(isapprox(a.aim, b.aim; atol = 1e-9) for (a, b) in zip(rq, q))
    # a VisRad element export made from the Briareus elements compares to zero
    _, er = read_csv(kit.files[:elements])
    io = IOBuffer()
    println(io, "Radius (cm)  Polar ang (deg)  Azim. ang (deg)  Flux In (TW/cm2)")
    for r in er
        println(io, "0.09  ", r[2], "  ", r[3], "  ", r[5])
    end
    pe = vrfile("kit_elems.txt", String(take!(io)))
    lp = kit.results["Laser Pwr Dep [wall]"]
    rows = compare_visrad_kit(kit.dir; elements = pe,
                          power_summary = Dict("hohlraum_barrel" => Dict("Laser Pwr Dep" => lp)),
                          names = Dict("hohlraum_barrel" => "wall"))
    @test length(rows) == 1 + 1 + 2 + 4 + 1
    @test all(r -> abs(r.difference) < 1e-8 * max(1, abs(r.briareus)), rows)
    @test any(r -> r.quantity == "Laser Pwr Dep [wall]", rows)
end

@testset "workspace (.vrw)" begin
    # The synthetic workspace (vrw_fixture.jl) has a primitive hohlraum and foil, a CAD
    # mesh placed through a reference cone, and NIF beam rows, with lengths in cm.
    tn, tf = TETRA_NODES, TETRA_FACES
    p = vrfile("work.vrw", synthetic_workspace())

    ws = read_visrad_workspace(p)
    @test ws.version == "21.0.0"
    @test [o.kind for o in ws.objects] == [:rectangle, :cylindrical_hohlraum, :cone, :mesh, :sphere]
    @test [o.folder for o in ws.objects] == ["Foil", "", "CAD", "CAD", ""]
    @test ws.clusters == ["Ring_050", "Ring_045"]
    # The spherical position (r, θ, φ) is in cm.
    @test ws.objects[5].position ≈ 3.2 * port_vector(90, 150)
    # The nodes of the CAD mesh, centered and in cm, are placed by its position in the
    # frame of the reference cone, which is turned 90° about z (Azimuthal) and raised 2 mm.
    cad = ws.objects[4]
    Rz = [0 -1 0; 1 0 0; 0 0 1]
    @test cad.position ≈ Vec3(0, 1, 2)
    @test cad.mesh.vertices ≈ [Vec3(Rz * (10 .* collect(v))) + Vec3(0, 1, 2) for v in tn]
    @test cad.mesh.triangles == [(1, 3, 2), (1, 2, 4), (1, 4, 3), (2, 3, 4)]
    @test cad.albedo == 0.5 && cad.radiosity && !ws.objects[3].radiosity
    # The VisRad element counts for these primitives, from the power-source table of the
    # workspace they come from, are 81 for the rectangle and 216 for the hohlraum.
    t = visrad_target(ws)
    @test [c.name for c in t.components] == [:Rectangle_0, :Cyl_Hohlraum_0_wall, :Cyl_Hohlraum_0_cap_top,
        :Cyl_Hohlraum_0_cap_bottom, :Cyl_Hohlraum_0_leh_top, :Cyl_Hohlraum_0_leh_bottom, :CAD_0]
    np = [npatches(c.mesh) for c in t.components]
    @test np[1] == 81 && sum(np[2:6]) == 216 && np[7] == 4
    # Materials are given by object name, a String or a Symbol. A name that matches no
    # object is an error.
    tm = visrad_target(ws; materials = Dict(:Rectangle_0 => gold()))
    @test tm.components[1].material == gold() && tm.components[7].material == t.components[7].material
    @test_throws ArgumentError visrad_target(ws; materials = Dict(:Rectangle => gold()))
    # The foil is 4 × 4 mm at x = 1 mm, tilted 90° so that its +z normal turns to +x.
    e = t.comp_elems[1]
    @test all(n -> n ≈ Vec3(1, 0, 0), t.elem_normal[e])
    @test sum(t.elem_area[e]) ≈ 16
    @test sum(t.elem_area[i] * t.elem_centroid[i] for i in e) / 16 ≈ Vec3(1, 0, 0)
    # The hohlraum has radius 2.55, length 9.35 and LEH radius 1.52 mm, centered at
    # x = -4 mm.
    w = t.comp_elems[2]
    @test sum(t.elem_area[w]) ≈ 2π * 2.55 * 9.35 rtol = 1e-12        # exact (curved) areas
    @test t.components[5].kind === :aperture
    @test all(norm((t.elem_centroid[i] - Vec3(-4, 0, 0))[1:2]) ≈ 2.55 * cos(π / 12) for i in w)  # 12 chords
    @test all(dot(t.elem_normal[i], t.elem_centroid[i] - Vec3(-4, 0, 0)) < 0 for i in w)  # normals in
    # Primitives meshed at a given element size instead of the VisRad grid have the same
    # surfaces and places.
    rect = only(visrad_component(ws.objects[1]; primitive_h = 0.5))
    @test npatches(rect.mesh) == 8 * 8                                   # 4 mm / 0.5 mm
    tr = Target([rect])
    @test sum(tr.elem_area) ≈ 16 && all(n -> n ≈ Vec3(1, 0, 0), tr.elem_normal)
    hc = visrad_component(ws.objects[2]; primitive_h = 0.5)
    @test [c.name for c in hc] == [c.name for c in t.components[2:6]]
    cnt = hohlraum_counts(; length = 9.35, radius = 2.55, leh_radius = 1.52, h = 0.5)
    @test npatches(hc[1].mesh) == cnt.nz * cnt.nphi && npatches(hc[2].mesh) == cnt.nr_cap * cnt.nphi
    @test npatches(hc[4].mesh) == cnt.nr_leh * cnt.nphi && hc[4].kind === :aperture
    th = Target(hc)
    @test sum(th.elem_area[th.comp_elems[1]]) ≈ 2π * 2.55 * 9.35 rtol = 1e-12
    @test all(dot(th.elem_normal[i], th.elem_centroid[i] - Vec3(-4, 0, 0)) < 0 for i in th.comp_elems[1])
    @test sum(th.elem_area[th.comp_elems[2]]) ≈ sum(t.elem_area[t.comp_elems[3]]) rtol = 1e-12
    sph = only(visrad_component(ws.objects[5]; primitive_h = 0.2))
    @test npatches(sph.mesh) > npatches(only(visrad_component(ws.objects[5])).mesh)
    @test_throws ArgumentError visrad_component(ws.objects[1]; primitive_h = 0.0)
    # The CAD mesh has outward front faces and is two-sided on request.
    @test all(dot(t.elem_normal[i], t.elem_centroid[i] - cad.position) > 0 for i in t.comp_elems[7])
    t2 = visrad_target(ws; select = o -> o.kind === :mesh, two_sided = o -> true)
    @test length(t2.components) == 1 && length(t2.comp_elems[1]) == 8
    @test !t2.closed && visrad_target(ws; select = o -> o.kind === :mesh, closed = true).closed
    # Remeshed into elements of about 0.3 mm from faces that are 1 mm right triangles, the
    # surface is the same and still faces out. `coarsen` and `remesh` exclude each other.
    t3 = visrad_target(ws; select = o -> o.kind === :mesh, orient = true, toward = cad.position, remesh = 0.3)
    @test sum(t3.elem_area) ≈ sum(t.elem_area[t.comp_elems[7]]) rtol = 1e-12
    @test nelements(t3) > 4 * 4
    @test all(dot(t3.elem_normal[i], t3.elem_centroid[i] - cad.position) > 0 for i in 1:nelements(t3))
    @test_throws ArgumentError visrad_target(ws; select = o -> o.kind === :mesh, coarsen = 0.3, remesh = 0.3)
    # A tetrahedron contains no cylinder or sphere, so `fit`, on by default with `remesh`,
    # leaves the part whole, as `fit = false` does.
    t4 = visrad_target(ws; select = o -> o.kind === :mesh, orient = true, toward = cad.position, remesh = 0.3,
                       fit = false)
    @test [c.name for c in t4.components] == [c.name for c in t3.components] && t4.elem_area == t3.elem_area
    # beams
    b1, b2, b3 = ws.beams
    @test [b.name for b in ws.beams] == ["B113", "B111", "B121"]
    @test b1.group === :Ring_050 && b3.group === :Ring_045 && b1.fnumber == 20.755
    @test port_angles(b1)[1] ≈ 52.382 && port_angles(b1)[2] ≈ 37.056
    @test b1.aim ≈ Vec3(-0.245, 0.3775, 5.905) && b1.defocus ≈ -0.1
    # The power column is 1 TW under the "Fraction of Total Beam Power" red/green model
    # with f_G = f_R = 0.05 and green off, so the blue cone carries 0.9 TW. Under "None"
    # the blue cone carries all of it.
    @test b1.power ≈ 0.9 && b2.power == 1.0 && b3.power == 0.0
    # The red and green cones are off in this file. With them switched on in the rows,
    # the unconverted powers follow the model of each beam: fractions of the total for
    # B113, absolute powers (TW) for B111, fractions of the blue cone for B121, which has
    # no 3ω power and so no ratio.
    u0 = visrad_unconverted(ws)
    @test all(iszero, u0.power.omega1) && all(iszero, u0.ratio.omega2) && length(u0.ratio.omega1) == 3
    cols = collect(Briareus._VRW_BEAM_COLUMNS)
    col(n) = findfirst(==(n), cols)
    function lit(text, edits)
        ls = split(text, '\n')
        rows = [i for (i, l) in enumerate(ls) if length(split(l)) in (52, 53) && tryparse(Float64, split(l)[2]) !== nothing]
        for (j, e) in edits
            f = collect(String, split(ls[rows[j]]))
            for (n, v) in e
                f[col(n)] = string(v)
            end
            ls[rows[j]] = "    " * join(f, "     ")
        end
        join(ls, '\n')
    end
    @test length(split(lit(synthetic_workspace(), ()), '\n')) > 100
    pu = vrfile("lit.vrw", lit(synthetic_workspace(),
                               (1 => (:on_red => 1, :on_green => 1, :use_mult_red => 1, :mult_red => 2.0),
                                2 => (:rg_model => 1, :on_red => 1, :power_red => 0.3, :power_green => 0.2),
                                3 => (:rg_model => 3, :on_green => 1, :on_blue => 0))))
    wu = read_visrad_workspace(pu) |> visrad_unconverted
    wsu = read_visrad_workspace(pu)
    @test [b.power for b in wsu.beams] ≈ [0.9, 1.0, 0.0]
    @test wu.power.omega1 ≈ [2 * 0.05, 0.3, 0.0] && wu.power.omega2 ≈ [0.05, 0.0, 0.05 * wsu.rows[3].power_blue]
    # B121 fires no 3ω light, and its green fraction of the blue power (model 3) is its ratio.
    @test wu.ratio.omega1 ≈ [0.1 / 0.9, 0.3, 0.0] && wu.ratio.omega2 ≈ [0.05 / 0.9, 0.0, 0.05]
    @test wu.on.omega1 == [true, true, false] && wu.on.omega2 == [true, false, true]
    # Under the absolute model, a beam without 3ω power has no ratio for its green power.
    pz = vrfile("dark.vrw", lit(synthetic_workspace(), (3 => (:rg_model => 1, :on_green => 1, :on_blue => 0, :power_green => 0.2),)))
    wz = @test_logs (:warn, r"without 3ω power") match_mode = :any read_visrad_workspace(pz) |> visrad_unconverted
    @test wz.power.omega2[3] ≈ 0.2 && wz.ratio.omega2[3] == 0 && wz.on.omega2[3]
    # a quad of a template collects its beams
    wq = visrad_unconverted(read_visrad_workspace(pu; template = nif_quads()))
    iq = findfirst(b -> b.name == "Q11T", nif_quads())
    @test wq.power.omega1[iq] ≈ 0.1 + 0.3 && count(>(0), wq.power.omega1) == 1
    # The beam table stores cylindrical (r, z, φ) and spherical (r, θ, φ) aim points with
    # their angles in radians, here in the chamber and CAD_0 frames. B121 is aimed in the
    # frame of port 90-78, whose axes are the spherical basis (θ̂, φ̂, r̂) of the port.
    pa = lit(synthetic_workspace(),
             (1 => (:geometry => 1, :p1 => 0.3, :p2 => 0.05, :p3 => 2.0),
              2 => (:geometry => 2, :p1 => 0.2, :p2 => 1.0, :p3 => 0.5),
              3 => (:method => 2,)))
    pa = replace(pa, r"(B121\n[^\n]*\n[^\n]*\nRef\. Coord\. Sys\.:  )Target Chamber" => s"\1P  90 -  78")
    wa = read_visrad_workspace(vrfile("aims.vrw", pa))
    r̂, θ̂, φ̂ = Vec3(cosd(78), sind(78), 0), Vec3(0, 0, -1), Vec3(-sind(78), cosd(78), 0)
    @test wa.rows[3].ref == "P  90 -  78"
    @test wa.beams[1].aim ≈ Vec3(3cos(2.0), 3sin(2.0), 0.5)
    @test wa.beams[2].aim ≈ cad.rotation * (2 * Vec3(sin(1.0)cos(0.5), sin(1.0)sin(0.5), cos(1.0))) + cad.position
    @test wa.beams[3].aim ≈ θ̂ + 2φ̂ + 3r̂
    # Rev1-Outer-2w radii are HWHM, so the 1/e semi-axes are r/(ln 2)^(1/n). Rotation 0
    # puts the major axis along the φ̂ of the quad of the beam, found from its name
    # without a template.
    s = log(2)^(1 / 4.5)
    @test b1.spot.a ≈ 0.62 / s && b1.spot.b ≈ 0.36 / s && b1.spot.order == 4.5
    @test b1.quad == "Q11T" && b3.quad == "Q12T"
    @test mod(b1.spot.angle - _vr_reference_angle(b1), π) ≈ π / 2 && abs(_vr_reference_angle(b1)) > 0.01
    # A custom super-Gaussian is read at 1/e. Pointing in the frame of a component, a
    # 53-field row with a rotation ID, puts the aim at the origin of that component.
    @test b2.spot.a ≈ 0.3 && b2.spot.order == 2.0
    @test b2.aim ≈ cad.position
    @test ws.rows[2].rot_id == "R1" && ws.rows[1].rot_id == ""
    # With a template, the ports match the NIF table, the facility metadata is kept, and
    # absent beams are off.
    nifb = nif_beams()
    wt = read_visrad_workspace(p; template = nifb)
    nb = Dict(b.name => b for b in wt.beams)
    @test length(wt.beams) == length(nifb)
    @test nb["B113"].aim ≈ b1.aim && nb["B113"].power ≈ 0.9
    @test nb["B113"].quad == nifb[findfirst(b -> b.name == "B113", nifb)].quad
    @test nb["B113"].spot.angle ≈ b1.spot.angle atol = 1e-4     # the file's ports carry 3 decimals
    @test nb["B121"].power == 0 && nb["B468"].power == 0
    # The VisRad beam model takes the envelope ratios of the file, per beam.
    @test visrad_profile(ws).envelope["B113"] == 1.53645
    @test_throws ArgumentError read_visrad_workspace(vrfile("not.vrw", "{\"json\": 1}"))

    # The new pointing, focus, power and on/off state are written back into the
    # workspace in the frame of each row, and everything else is unchanged.
    edited = [remake(b1; aim = Vec3(0.3, -0.2, 5.5), defocus = 0.25, power = 2.5),
              remake(b2; aim = cad.position + Vec3(0.1, 0.0, 0.0)),        # in CAD_0's frame
              remake(b3; power = 1.5)]                                       # was off
    q = vrfile("back.vrw", "")
    write_visrad_workspace(q, p, edited)
    wb = read_visrad_workspace(q)
    for (x, y) in zip(edited, wb.beams)
        @test y.name == x.name
        @test y.aim ≈ x.aim atol = 1e-6
        @test y.defocus ≈ x.defocus atol = 1e-6
        @test y.power ≈ x.power rtol = 1e-4
    end
    @test wb.rows[3].on_blue == 1 && wb.rows[2].rot_id == "R1"
    @test wb.rows[1].power_blue ≈ 2.5 / 0.9 rtol = 1e-4                  # the total under model 2
    @test wb.rows[2].power_blue == 1.0
    old, new = readlines(p), readlines(q)
    changed = findall(k -> old[k] != new[k], eachindex(old))
    @test length(old) == length(new) && length(changed) == 3              # the three rows only
    @test all(k -> length(split(new[k])) == length(split(old[k])), changed)
    @test_throws ArgumentError write_visrad_workspace(q, p, [remake(b1; port = port_vector(60, 37))])
    @test_logs (:warn, r"no row") write_visrad_workspace(q, p, [edited[1]; Beam("B999"; theta = 10, phi = 0)])

    # The VisRad results are read back from the [Power Source Data] section of a computed
    # workspace (vrw_fixture.jl). A table of the same layout follows in another section,
    # which is not read.
    qcad = [10.0, 0.0, 2.5, 7.25]
    qrect = Float64.(1:81)                         # VisRad's row number, to find each row
    tables(; rect = qrect, hohl = zeros(216)) =
        ["Rectangle_0" => rect, "Cyl_Hohlraum_0" => hohl, "CAD_0" => qcad]
    decoy = replace(power_source_section(["Decoy" => [1.0]]), "[Power Source Data]" => "[Beam Capture-Clearance Data]",
                    "[End Power Source Data]" => "[End Beam Capture-Clearance Data]")
    computed(; kw...) = vrfile("computed.vrw", synthetic_workspace() * "\n" * power_source_section(tables(; kw...)) * decoy)
    pc = computed()
    ps = visrad_power_sources(pc)
    @test ps.time == 0 && sort(collect(keys(ps.tables))) == ["CAD_0", "Cyl_Hohlraum_0", "Rectangle_0"]
    tc = ps.tables["CAD_0"]
    @test keys(tc) == (:surface_index, :direct_laser_pwr_source, :uniform_source, :albedo, :x_ray_conv_efficiency,
                       :laser_reflectivity, :pre_reflect_laser_pwr, :n_red_cones_hitting_surf,
                       :n_blue_cones_hitting_surf, :min_angle_overlap_1w, :min_angle_overlap_3w)
    @test tc.surface_index == 0:3 && tc.surface_index isa Vector{Int} && tc.n_blue_cones_hitting_surf == [2, 0, 2, 2]
    @test tc.direct_laser_pwr_source == qcad && tc.albedo == fill(0.7, 4)
    @test ps.units[:direct_laser_pwr_source] == "TW/cm2" && ps.units[:pre_reflect_laser_pwr] == "TW/cm2"
    @test ps.units[:min_angle_overlap_3w] == "deg" && ps.units[:albedo] == ""
    @test length(ps.tables["Cyl_Hohlraum_0"].albedo) == 216
    # A workspace that is not computed, or has changed since, has no tables.
    ps0 = vrfile("stale.vrw", synthetic_workspace() * "\n" * power_source_section([]; up_to_date = false))
    @test_throws ArgumentError visrad_power_sources(ps0)
    @test visrad_power_sources(ps0; stale = :nothing) === nothing
    @test_throws ArgumentError visrad_power_sources(p)                     # no section
    # When beams are written into a computed workspace, its results belong to the old
    # beams.
    qc = joinpath(dirname(pc), "computed_rewritten.vrw")
    write_visrad_workspace(qc, pc, edited)
    @test visrad_power_sources(qc; stale = :nothing) === nothing
    @test occursin("Power sources are not up to date for time", read(qc, String))
    @test all(isapprox(y.aim, x.aim; atol = 1e-6) for (x, y) in zip(edited, read_visrad_workspace(qc).beams))

    # Mapped onto the target, power = source × area (TW/cm² × mm² / 100) per element.
    wc = read_visrad_workspace(pc)
    tc = visrad_target(wc)
    P = visrad_deposition(wc, tc)
    @test length(P) == nelements(tc) && P == visrad_deposition(pc)
    ec = elements(tc, :CAD_0)
    @test P[ec] ≈ qcad .* tc.elem_area[ec] ./ 100
    @test all(iszero, P[elements(tc, :Cyl_Hohlraum_0_wall, :Cyl_Hohlraum_0_cap_top)])
    # The rows of the rectangle run its local x fastest. Tilted 90°, local x is chamber
    # -z and local y is chamber y, with 9 × 9 elements of 4/9 mm.
    er = elements(tc, :Rectangle_0)
    vrow(c) = 9 * round(Int, (c[2] + 2) * 9 / 4 - 0.5) + round(Int, (-c[3] + 2) * 9 / 4 - 0.5) + 1
    @test P[er] ≈ [vrow(tc.elem_centroid[e]) * tc.elem_area[e] / 100 for e in er]
    @test sort(vrow.(tc.elem_centroid[er])) == 1:81
    # A two-sided part receives the power on its front elements.
    t2 = visrad_target(wc; select = o -> o.kind === :mesh, two_sided = true)
    P2 = @test_logs (:warn, r"Rectangle_0") match_mode = :any visrad_deposition(wc, t2)
    @test P2[t2.elem_side .== 1] ≈ qcad .* t2.elem_area[1:4] ./ 100 && all(iszero, P2[t2.elem_side .== -1])
    # The VisRad hohlraum element order is unknown, so a hohlraum with laser power is
    # refused unless it is left out of the target. Elements not from VisRad are refused.
    wh = read_visrad_workspace(computed(; hohl = ones(216)))
    @test_throws ArgumentError visrad_deposition(wh)
    th = visrad_target(wh; select = o -> o.kind in (:rectangle, :mesh))
    @test (@test_logs (:warn, r"Cyl_Hohlraum_0") visrad_deposition(wh, th)) == P[[er; ec]]
    @test_throws ArgumentError visrad_deposition(wc, visrad_target(wc; select = o -> o.kind === :mesh, remesh = 0.3))
    @test_throws ArgumentError visrad_deposition(wc, Target(visrad_component(wc.objects[1]; primitive_h = 0.5)))

    # The writer never overwrites VisRad results. A computed text workspace, also as the
    # template, or a JSON workspace is refused unless `overwrite = true`, and a JSON
    # template is refused.
    @test_throws ArgumentError write_visrad_workspace(pc, p, edited)
    @test_throws ArgumentError write_visrad_workspace(pc, pc, edited)
    qo = vrfile("overwritten.vrw", read(pc, String))
    write_visrad_workspace(qo, pc, edited; overwrite = true)
    @test visrad_power_sources(qo; stale = :nothing) === nothing
    write_visrad_workspace(q, p, edited)                                   # an uncomputed file: rewritten as before
    @test read_visrad_workspace(q).beams[1].aim ≈ edited[1].aim atol = 1e-6
end

@testset "workspace (.vrw): VisRad 21's JSON format" begin
    # The same workspace is given in the JSON form in which VisRad 21 saves a computed
    # workspace (vrw_fixture.jl), with its ports at full precision. Every object, mesh,
    # folder, beam row and beam equals that of the text reader, apart from the port digits.
    p = vrfile("work.vrw", synthetic_workspace())
    wt = read_visrad_workspace(p)
    full = Dict(r.name => (r.theta + 2.3e-4, r.phi - 4.1e-4, r.fnumber + 3.3e-4) for r in wt.rows)
    qrect = Float64.(1:81)
    qcad = [10.0, 0.0, 2.5, 7.25]
    src = Dict("Rectangle_0" => qrect, "Cyl_Hohlraum_0" => zeros(216), "CAD_0" => qcad)
    pj = vrfile("work_json.vrw", synthetic_json_workspace(wt; sources = src, ports = full))
    @test Briareus._vrw_is_json(pj) && !Briareus._vrw_is_json(p)
    wj = read_visrad_workspace(pj)
    @test wj.version == wt.version && wj.clusters == wt.clusters
    @test [o.name for o in wj.objects] == [o.name for o in wt.objects]
    @test [(o.kind, o.type, o.folder) for o in wj.objects] == [(o.kind, o.type, o.folder) for o in wt.objects]
    @test all((o.albedo, o.conversion, o.reflectivity, o.radiosity, o.laser, o.visible, o.color) ==
              (u.albedo, u.conversion, u.reflectivity, u.radiosity, u.laser, u.visible, u.color) for (o, u) in zip(wj.objects, wt.objects))
    @test all(isapprox(o.position, u.position; atol = 1e-12) && isapprox(o.rotation, u.rotation; atol = 1e-12)
              for (o, u) in zip(wj.objects, wt.objects))
    cj, ct = wj.objects[4].mesh, wt.objects[4].mesh
    @test cj.triangles == ct.triangles && cj.patches == ct.patches && isapprox(cj.vertices, ct.vertices; atol = 1e-12)
    # The text table rounds the ports and cone_max to 3 decimals and lists the power table
    # of a beam even when it is empty. The JSON reader keeps only non-empty tables.
    tabs(r) = filter(!isempty ∘ last, r.tables)
    same(r, s) = tabs(r) == tabs(s) &&
                 all(k -> k in (:theta, :phi, :fnumber, :cone_max, :tables) || isequal(r[k], s[k]), keys(s))
    @test length(wj.rows) == length(wt.rows) && all(same(r, s) for (r, s) in zip(wj.rows, wt.rows))
    @test all((r.theta, r.phi, r.fnumber) == full[r.name] for r in wj.rows)        # the JSON file's digits
    @test all(r.cone_max ≈ atand(1 / (2r.fnumber)) && r.cone_min == 0 for r in wj.rows)
    @test all(x.name == y.name && isapprox(x.aim, y.aim; atol = 1e-12) && x.power == y.power &&
              x.defocus == y.defocus for (x, y) in zip(wj.beams, wt.beams))
    # with a template too, as for text
    @test [b.power for b in read_visrad_workspace(pj; template = nif_beams()).beams] ==
          [b.power for b in read_visrad_workspace(p; template = nif_beams()).beams]
    # The targets are the same, so the VisRad results map onto either.
    tj, tt = visrad_target(wj), visrad_target(wt)
    @test [c.name for c in tj.components] == [c.name for c in tt.components] && tj.elem_area ≈ tt.elem_area
    # The power sources are per object in the order of the components, with the columns
    # and units of the text reader.
    ps = visrad_power_sources(pj)
    @test ps.time == 0 && sort(collect(keys(ps.tables))) == sort([o.name for o in wt.objects])
    tc = ps.tables["CAD_0"]
    @test keys(tc) == (:surface_index, :direct_laser_pwr_source, :uniform_source, :albedo, :x_ray_conv_efficiency,
                       :laser_reflectivity, :pre_reflect_laser_pwr, :n_red_cones_hitting_surf,
                       :n_blue_cones_hitting_surf, :min_angle_overlap_1w, :min_angle_overlap_3w)
    @test tc.direct_laser_pwr_source == qcad && tc.surface_index == 0:3 && tc.n_blue_cones_hitting_surf == [2, 0, 2, 2]
    @test tc.n_blue_cones_hitting_surf isa Vector{Int}
    @test ps.units[:direct_laser_pwr_source] == "TW/cm2" && ps.units[:min_angle_overlap_3w] == "deg" && ps.units[:albedo] == ""
    # They are mapped onto the target exactly as the tables of the text format are.
    pt = vrfile("work_text_computed.vrw", synthetic_workspace() * "\n" *
                power_source_section(["Rectangle_0" => qrect, "Cyl_Hohlraum_0" => zeros(216), "CAD_0" => qcad]))
    @test visrad_deposition(wj, tj) == visrad_deposition(read_visrad_workspace(pt), tt)
    # A workspace that is not computed has no tables.
    ps0 = vrfile("stale_json.vrw", synthetic_json_workspace(wt))
    @test_throws ArgumentError visrad_power_sources(ps0)
    @test visrad_power_sources(ps0; stale = :nothing) === nothing
    # the writer patches text only, and never writes over a JSON workspace
    @test_throws ArgumentError write_visrad_workspace(vrfile("from_json.vrw", ""), pj, wj.beams)
    @test_throws ArgumentError write_visrad_workspace(pj, p, wt.beams)
    @test Briareus._vrw_is_json(pj)                                            # left as it was
    # The errors cover JSON that is not a VisRad workspace and a mismatched power-source
    # count.
    @test_throws ArgumentError read_visrad_workspace(vrfile("other.json", "{\"json\": 1}"))
    bad = replace(read(pj, String), r"\"Number of target components\": \d+" => "\"Number of target components\": 9")
    @test_throws ArgumentError read_visrad_workspace(vrfile("bad.vrw", bad))
end

@testset "workspace (.vrw): inconsistent CAD windings" begin
    # The tetrahedron has one face wound against the others. Read one-sided as stored, it
    # makes visrad_target warn with the area share of that face; orient = true and
    # two_sided do not warn.
    txt = synthetic_workspace()
    a = findfirst("Surface element connectivity:", txt)
    b = findnext("End Parameters", txt, last(a))
    conn = txt[last(a)+1:first(b)-1]
    flipped = replace(conn, r"\n(\s+)3(\s+)1(\s+)2(\s+)3(\s+)-1" => s"\n\g<1>3\g<2>1\g<3>3\g<4>2\g<5>-1")
    @test flipped != conn
    w = read_visrad_workspace(vrfile("miswound.vrw", txt[1:last(a)] * flipped * txt[first(b):end]))
    sel = o -> o.kind === :mesh
    f = Briareus._vrw_miswound(only(o for o in w.objects if o.kind === :mesh))
    @test f ≈ (sqrt(3) / 2 * 0.01) / (3 * 0.005 + sqrt(3) / 2 * 0.01) rtol = 1e-6 # the slanted face's share
    @test_logs (:warn, r"1 VisRad CAD meshes are wound inconsistently.*CAD_0 36\.6%") visrad_target(w; select = sel)
    @test_logs visrad_target(w; select = sel, orient = true, toward = w.objects[4].position)
    @test_logs visrad_target(w; select = sel, two_sided = true)
    @test Briareus._vrw_miswound(only(o for o in read_visrad_workspace(vrfile("w.vrw", txt)).objects if o.kind === :mesh)) == 0
end

@testset "workspace (.vrw): required and optional keys" begin
    txt = synthetic_workspace()
    edit(f) = vrfile("keys.vrw", f(txt))
    # The edit replaces the line of `key` in the block of object `name`, and `nothing`
    # removes the line.
    function rekey(name, key, value)
        return t -> begin
            a = last(findfirst("Begin Parameters for Object = $name", t))
            b = first(findnext("End Parameters for Object: $name", t, a))
            blk = replace(t[a+1:b-1], Regex("\\n\\s*" * replace(key, "." => "\\.") * "\\s*=[^\\n]*") =>
                          value === nothing ? "" : "\n   $key = $value")
            t[1:a] * blk * t[b:end]
        end
    end
    msg(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    # A missing radius is refused when the primitive is meshed, and the error names the
    # key and the object.
    ws = read_visrad_workspace(edit(rekey("Cyl_Hohlraum_0", "Length 1 value", nothing)))
    m = msg(() -> visrad_target(ws))
    @test occursin("Cyl_Hohlraum_0", m) && occursin("Length 1 value", m)
    # A malformed or missing position and a missing albedo are refused on reading.
    m = msg(() -> read_visrad_workspace(edit(rekey("Rectangle_0", "Position 2", "abc"))))
    @test occursin("Rectangle_0", m) && occursin("Position 2", m) && occursin("abc", m)
    # The marker is excluded from VisRad's calculations, so it is skipped with a warning.
    wm = @test_logs (:warn, r"Marker is not imported.*Position 2.*abc") match_mode = :any read_visrad_workspace(
        edit(rekey("Marker", "Position 2", "abc")))
    @test !any(o -> o.name == "Marker", wm.objects) && any(o -> o.name == "Rectangle_0", wm.objects)
    m = msg(() -> read_visrad_workspace(edit(rekey("CAD_0", "Position 1", nothing))))
    @test occursin("CAD_0", m) && occursin("Position 1", m)
    @test occursin("Albedo value", msg(() -> read_visrad_workspace(edit(rekey("Rectangle_0", "Albedo value", nothing)))))
    # a mesh count that is not an integer
    ws = read_visrad_workspace(edit(rekey("Rectangle_0", "Number of mesh pts 1", "9.5")))
    @test occursin("not an integer", msg(() -> visrad_target(ws)))
    # The optional keys color, visibility and normals have defaults.
    ws0 = read_visrad_workspace(vrfile("keys0.vrw", txt))
    ws = read_visrad_workspace(edit(t -> rekey("Rectangle_0", "Normals in/out", nothing)(
                                          rekey("Rectangle_0", "Red value", nothing)(
                                          rekey("Rectangle_0", "Object visibility", nothing)(t)))))
    r, r0 = ws.objects[1], ws0.objects[1]
    @test r.color == (0.7, 0.5, 0.0) && r.visible && r.position == r0.position
    @test visrad_target(ws).elem_normal == visrad_target(ws0).elem_normal
end

@testset "workspace (.vrw): cylinders, disks, and key points" begin
    # Object blocks as the readers pass them on, with made-up values. Lengths are in cm in
    # a block and in mm in the components.
    function block(name, type; lengths = zeros(6), pts = (0, 0, 0), pos = (0, 0, 0), angles = (0, 0, 0), key = 0,
                   ref = "Target Chamber", flip = 0, include = 1)
        p = Dict{String,String}("Object type" => string(type), "Normals in/out" => string(flip),
                                "Reference coord. system name" => ref, "Set position of ID" => string(key),
                                "Coord. sys. geometry type" => "0", "Tilt angle" => string(angles[1]),
                                "Rotation angle" => string(angles[2]), "Spin angle" => string(angles[3]),
                                "Albedo value" => "0.7", "Xray conv. effic. value" => "0.6",
                                "Laser reflectivity value" => "0", "Include in radiosity calc." => string(include),
                                "Include in dir laser dep calc." => string(include))
        for k in 1:6
            p["Length $k value"] = string(lengths[k])
        end
        for k in 1:3
            p["Number of mesh pts $k"] = string(pts[k])
            p["Position $k"] = string(pos[k])
        end
        return (; name, params = p, nodes = Briareus.Vec3[], faces = Vector{Int}[])
    end
    objects(blocks...) = Briareus._vrw_build_objects(collect(blocks), Dict{String,String}())
    part(blk) = only(visrad_component(only(objects(blk))))
    span(c, k) = extrema(v[k] for v in c.mesh.vertices)
    msg(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end

    # A tube along +x, 1 mm in radius and 2 mm long, positioned at x = 3.2 mm by its
    # centroid, its top (the +z end of the object), or its bottom.
    tube(key) = part(block("Tube", 2; lengths = [0.1, 0.2, 0, 360, 0, 0], pts = (11, 12, 3), pos = (0.32, 0, 0),
                           angles = (90, 0, 0), key))
    @test all(span(tube(0), 1) .≈ (2.2, 4.2)) && all(span(tube(1), 1) .≈ (1.2, 3.2)) &&
          all(span(tube(2), 1) .≈ (3.2, 5.2))
    t = Target(tube(2))
    @test nelements(t) == 10 * 12 && tube(2).surface isa CylinderSurface
    @test all(v -> hypot(v[2], v[3]) ≈ 1.0, tube(2).mesh.vertices)
    @test all(e -> t.elem_normal[e][2] * t.elem_centroid[e][2] + t.elem_normal[e][3] * t.elem_centroid[e][3] > 0,
              1:nelements(t))                                                # outward
    # A band of 320° with flipped normals: mesh points 2 counts the azimuthal nodes.
    band = part(block("Band", 2; lengths = [0.9, 0.1, 0, 320, 0, 0], pts = (3, 9, 3), flip = 1))
    t = Target(band)
    φ = [mod(atand(c[2], c[1]), 360) for c in t.elem_centroid]
    @test nelements(t) == 2 * 8 && all(span(band, 3) .≈ (-0.5, 0.5)) && maximum(φ) ≈ 300 && minimum(φ) ≈ 20
    @test all(e -> t.elem_normal[e][1] * t.elem_centroid[e][1] + t.elem_normal[e][2] * t.elem_centroid[e][2] < 0,
              1:nelements(t))                                                # inward
    # A washer in the object's x-y plane facing +z, or -z with flipped normals.
    washer(flip) = part(block("Washer", 3; lengths = [0.5, 0.2, 0, 360, 180, 0], pts = (4, 12, 0), pos = (0, 0, 0.3), flip))
    t = Target(washer(0))
    @test nelements(t) == 3 * 12 && all(n -> n[3] ≈ 1, t.elem_normal) && all(span(washer(0), 3) .≈ (3.0, 3.0))
    @test sum(t.elem_area) ≈ π * (5^2 - 2^2) && all(n -> n[3] ≈ -1, Target(washer(1)).elem_normal)
    @test occursin("partial disks", msg(() -> part(block("Sector", 3; lengths = [0.5, 0, 0, 90, 180, 0], pts = (4, 12, 0)))))
    @test occursin("azimuthal limits", msg(() -> part(block("Arc", 2; lengths = [0.5, 0.1, 90, 90, 0, 0], pts = (4, 12, 0)))))

    # An object placed by a key point or in a frame that is not read is refused when VisRad
    # includes it in its calculations and skipped with a warning otherwise.
    corner(include) = block("Plate", 4; lengths = [0.4, 0.4, 0, 360, 180, 0], pts = (10, 10, 0), key = 3, include)
    marker(include) = block("Marker", 2; lengths = [0.01, 0.1, 0, 360, 0, 0], pts = (11, 12, 3), ref = "Mount A", include)
    @test occursin("key point", msg(() -> objects(corner(1)))) && occursin("reference coordinate system", msg(() -> objects(marker(1))))
    kept = @test_logs (:warn, r"Plate is not imported") (:warn, r"Marker is not imported") objects(corner(0), marker(0), block("Disk", 3; lengths = [0.5, 0, 0, 360, 180, 0], pts = (4, 12, 0)))
    @test [o.name for o in kept] == ["Disk"] && only(kept).kind === :disk

    # A port frame "P θ - φ" has its origin at TCC, z toward the port, and x along the
    # port's θ̂. The unit vectors below are the spherical basis at θ = 90°, φ = 78°.
    r̂, θ̂, φ̂ = Vec3(cosd(78), sind(78), 0), Vec3(0, 0, -1), Vec3(-sind(78), cosd(78), 0)
    o = only(objects(block("Plate", 4; lengths = [0.4, 0.6, 0, 360, 180, 0], pts = (10, 10, 0),
                           pos = (0.1, 0.2, 0.3), ref = "P  90 -  78")))
    @test o.position ≈ θ̂ + 2φ̂ + 3r̂ && o.rotation ≈ hcat(θ̂, φ̂, r̂)
end

@testset "workspace results: element tables, radiosity and modes" begin
    # A CAD capsule, an outward sphere with r = 0.5 mm 1 mm below the chamber center, lies
    # beside the tetrahedron, which receives the VisRad laser power.
    sm = sphere_mesh(0.5; ntheta = 16, nphi = 24)
    nodes = [Tuple(v ./ 10) for v in sm.vertices]
    faces = [(a - 1, b - 1, c - 1) for (a, b, c) in sm.triangles]
    nc = length(faces)
    qcad = [10.0, 0.0, 2.5, 7.25]
    txt = synthetic_workspace(; meshes = [("Capsule_0", nodes, faces, (0.0, 0.0, -0.1))]) * "\n" *
          power_source_section(["Rectangle_0" => zeros(81), "Cyl_Hohlraum_0" => zeros(216), "CAD_0" => qcad,
                                "Capsule_0" => zeros(nc)])
    ws = read_visrad_workspace(vrfile("results.vrw", txt))
    t = visrad_target(ws; select = o -> o.kind === :mesh)
    sol = solve(RadiationModel(t), visrad_deposition(ws, t))
    ec, es = elements(t, :CAD_0), elements(t, :Capsule_0)
    # The VisRad capsule export lists the rows in reverse order (0-based surface index).
    # It holds an axisymmetric field f₀(1 + a₁P₁ + a₂P₂) about the capsule center at each
    # centroid.
    f0, a1, a2 = 0.5, 0.04, 0.1
    μ = [normalize(t.elem_centroid[e] - Vec3(0, 0, -1))[3] for e in es]
    f = f0 .* (1 .+ a1 .* legendre.(1, μ) .+ a2 .* legendre.(2, μ))
    io = IOBuffer()
    println(io, "Radius (cm)  Surf Index  Rad T (eV)  Flux In (TW/cm2)")
    for k in reverse(1:nc)
        println(io, "0.05  ", k - 1, "  ", radiation_temperature(f[k] / 100), "  ", f[k])
    end
    pcap = vrfile("capsule.sed", String(take!(io)))
    # The export of the tetrahedron has 1-based indices, reversed, with Flux Out 2% above
    # that of Briareus.
    B = sol.B[ec]
    io = IOBuffer()
    println(io, "Surf Index  Flux Out (TW/cm2)")
    for k in 4:-1:1
        println(io, k, "  ", 102 * B[k])
    end
    ptet = vrfile("tetra.sed", String(take!(io)))

    V = visrad_element_values(ws, t, Dict("Capsule_0" => pcap), r"flux\s*in"i)
    @test V[es] ≈ f ./ 100 && all(isnan, V[ec])                     # TW/cm² → TW/mm², rows by index
    @test visrad_element_values(ws, t, Dict(:CAD_0 => ptet), r"flux\s*out"i)[ec] ≈ 1.02 .* B
    @test visrad_element_values(ws, t, Dict("Capsule_0" => pcap), r"rad\s*t"i)[es] ≈ radiation_temperature.(f ./ 100)

    out = IOBuffer()
    cmp = compare_visrad(ws, sol; elements = Dict("Capsule_0" => pcap, "CAD_0" => ptet), observe = :Capsule_0, io = out)
    row(q) = only(r for r in cmp.rows if r.quantity == q)
    stat(o, q) = only(s for s in cmp.elements if s.object == o && s.quantity == q)
    # The modes of the VisRad field, by exact solid angles, give the Legendre ratios of the
    # field.
    @test abs(row("P1/P0 [Capsule_0]").visrad - 100a1) < 0.02
    @test abs(row("P2/P0 [Capsule_0]").visrad - 100a2) < 0.05
    @test abs(row("mode amplitude l=2 [Capsule_0]").visrad - 100a2) < 0.05
    # Centroid samples held constant over 16 rings leak 0.2 pp of the P2 into P4.
    @test all(abs(row("mode amplitude l=$l [Capsule_0]").visrad) < 0.3 for l in (3, 4))
    @test row("Rad T [Capsule_0]").visrad ≈ radiation_temperature(f0 / 100) rtol = 1e-3
    @test row("Incident Rad Pwr [Capsule_0]").briareus ≈ sum(sol.H[es] .* t.elem_area[es]) rtol = 1e-12
    # The tetrahedron is 2% above everywhere, so the rms is 0.02 B over the mean of 1.02 B.
    s = stat("CAD_0", "Flux Out")
    A = t.elem_area[ec]
    @test s.n == 4
    @test s.rms ≈ sqrt(sum(A .* (0.02B) .^ 2) / sum(A)) / (sum(A .* 1.02B) / sum(A)) rtol = 1e-12
    @test s.max ≈ maximum(0.02B) / (sum(A .* 1.02B) / sum(A)) rtol = 1e-12
    @test s.correlation ≈ 1
    @test row("Emitted Rad Pwr [CAD_0]").relative ≈ 0.02 rtol = 1e-9
    # The laser deposition comes from the VisRad power sources in this test, so the
    # difference is zero.
    @test row("Laser Pwr Dep [CAD_0]").visrad ≈ sum(qcad .* A ./ 100) rtol = 1e-12
    @test row("Laser Pwr Dep [CAD_0]").difference == 0 && stat("CAD_0", "Laser").rms == 0
    @test !any(r -> occursin("Rectangle_0", r.quantity), cmp.rows)               # not in the target
    @test occursin("P2/P0 [Capsule_0]", String(take!(out)))
    # Element residuals, Briareus less VisRad, of the same tables.
    els = Dict("Capsule_0" => pcap, "CAD_0" => ptet)
    ro = visrad_residuals(ws, sol; quantity = :flux_out, elements = els)
    @test ro.residual[ec] ≈ -0.02 .* B rtol = 1e-9
    @test all(isnan, ro.residual[es]) && ro.unit == "TW/mm2"    # the capsule table has no Flux Out
    ri = visrad_residuals(ws, sol; quantity = :flux_in, elements = els)
    @test ri.residual[es] ≈ sol.H[es] .- f ./ 100 && ri.visrad[es] ≈ f ./ 100
    rt = visrad_residuals(ws, sol; quantity = :rad_t, elements = els)
    @test rt.residual[es] ≈ radiation_temperature.(sol.H[es]) .- radiation_temperature.(f ./ 100) && rt.unit == "eV"
    rr = visrad_residuals(ws, sol; quantity = :flux_out, elements = els, relative = true)
    @test rr.residual[ec] ≈ -0.02 .* B ./ maximum(1.02 .* B) rtol = 1e-9
    rl = visrad_residuals(ws, sol)
    @test all(==(0), rl.residual[ec])
    @test rl.visrad[ec] ≈ qcad ./ 100 rtol = 1e-12
    @test visrad_residuals(ws, t, sol.laser).residual[ec] == rl.residual[ec]
    half = visrad_residuals(ws, t, 0.5 .* sol.laser)
    @test half.residual[ec] ≈ -0.5 .* qcad ./ 100 rtol = 1e-12
    # Resampled onto another mesh of the same objects: a refined tetrahedron takes the
    # VisRad value of the facet whose plane holds each centroid.
    cad = only(c for c in t.components if c.name === :CAD_0)
    fine = Mesh()
    for (i, j, k) in cad.mesh.triangles
        a, b, c = cad.mesh.vertices[i], cad.mesh.vertices[j], cad.mesh.vertices[k]
        m = (a + b + c) / 3
        foreach(p -> add_polygon!(fine, collect(p)), ((a, b, m), (b, c, m), (c, a, m)))
    end
    tf = Target(Component(:CAD_0, fine, cad.material))
    @test nelements(tf) == 12
    lf = collect(range(0.1, 1.2; length = 12))
    rf = visrad_residuals(ws, tf, lf; resample = true)
    facet(c) = argmin(k -> abs(dot(t.elem_normal[ec[k]], c - t.elem_centroid[ec[k]])), 1:4)
    @test rf.visrad ≈ [qcad[facet(c)] / 100 for c in tf.elem_centroid] rtol = 1e-12
    @test rf.residual ≈ lf ./ tf.elem_area .- rf.visrad && isempty(rf.skipped)
    # the summary of the object: the powers of both sides, the VisRad one on the four
    # facets, and the means over the refined facets, which partition them
    o = only(rf.objects)
    Af = sum(tf.elem_area)
    @test o.object == "CAD_0" && o.n == 12 && isapprox(o.power_briareus, sum(lf); rtol = 1e-12)
    @test o.power_visrad ≈ sum(qcad[k] / 100 * t.elem_area[ec[k]] for k in 1:4) rtol = 1e-12
    @test isapprox(o.briareus, 100 * sum(lf) / Af; rtol = 1e-12) && isapprox(o.visrad, 100 * o.power_visrad / Af; rtol = 1e-12)
    same = only(visrad_residuals(ws, tf, rf.visrad .* tf.elem_area; resample = true).objects)
    @test same.rms < 1e-12 && same.max < 1e-12 && isapprox(same.correlation, 1; rtol = 1e-12)
    @test_throws ArgumentError visrad_residuals(ws, sol; quantity = :nothing)
    # A 1-based index is found from the largest index, and ambiguous tables are refused.
    part = (; header = ["Surf Index", "Flux Out (TW/cm2)"], labels = fill("", 3), data = [1.0 1; 2 2; 3 3])
    @test_throws ArgumentError visrad_element_values(ws, t, Dict("CAD_0" => part), r"flux\s*out"i)
    vp = visrad_element_values(ws, t, Dict("CAD_0" => part), r"flux\s*out"i; index_base = 1)[ec]
    @test vp[1:3] ≈ [0.01, 0.02, 0.03] && isnan(vp[4])
    @test_throws ArgumentError visrad_element_values(ws, t, Dict("CAD_0" => (; header = ["Flux Out (TW/cm2)"], labels = ["", ""],
                                                                             data = [1.0; 2;;])), r"flux\s*out"i)
    @test_throws ArgumentError visrad_element_values(ws, t, Dict("Nothing" => ptet), r"flux\s*out"i)
    @test_throws ArgumentError compare_visrad(ws, sol; elements = Dict("Capsule_0" => (; header = ["Surf Index", "Flux In (TW/cm2)"],
                                                                                       labels = ["", ""], data = [0.0 1; 1 1])),
                                              observe = :Capsule_0)
end

end
