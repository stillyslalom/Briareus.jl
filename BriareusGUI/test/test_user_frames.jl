# This file tests user frames: the Frames folder (add, rename, remove), parts placed and
# beams aimed in a user frame, port frames, the coordinate transform against hand
# computations, the drawn axes, and sessions (round trip, version 8).

using LinearAlgebra: I, norm

const U3 = Briareus.Vec3

@testset "user frames: add, place, aim, rename, remove (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts, bt = s.target, s.beams
    n0, sum0 = nelements(ts.target[]), target_summary(ts)
    # a frame at (1, 0, 0) with z along chamber +x (θ = 90°): x is chamber -z, y chamber +y
    @test add_frame!(ts; x = 1.0, theta = 90.0)
    @test [p.name for p in user_frames(ts)] == [:frame_1] && nelements(ts.target[]) == n0
    @test part_frames(ts)[:frame_1] ≈ Frame([0.0 0 1; 0 1 0; -1 0 0], U3(1, 0, 0))
    @test target_summary(ts) == sum0                               # not a part of the target
    # the Frames folder lists it once expanded
    rows = model_tree(s)
    @test only(r for r in rows if r.id == "frames").detail == "1"
    toggle_expanded!(s.view, "frames")
    @test only(r for r in model_tree(s) if r.id == "frame:frame_1").detail == "in TCC"
    # a part placed in it: 0.5 mm along its z is chamber (1.5, 0, 0)
    @test add_part!(ts, :disk; name = :shield, frame = :frame_1, z = 0.5, r1 = 0.3)
    @test part_frames(ts)[:shield].origin ≈ U3(1.5, 0, 0) atol = 1e-15
    # beams aimed in it, at local (0, 0.2, 0): chamber (1, 0.2, 0)
    idx = findall(==(:outer50), bt.cluster[])[1:2]
    set_aim_frame!(s, idx, :frame_1)
    edit_beam_set!(bt, idx, :aim_x, "0")
    edit_beam_set!(bt, idx, :aim_y, "0.2")
    edit_beam_set!(bt, idx, :aim_z, "0")
    @test all(i -> bt.beams[][i].aim ≈ U3(1, 0.2, 0), idx)
    # When the frame moves, the part and the beams follow exactly.
    i = part_index(ts, :frame_1)
    @test edit_part!(ts, i, :x, "1.25")
    @test all(i -> isapprox(bt.beams[][i].aim, U3(1.25, 0.2, 0); atol = 1e-15), idx)
    @test part_frames(ts)[:shield].origin ≈ U3(1.75, 0, 0) atol = 1e-15
    # When the frame is renamed, the parts placed in it, beams aimed in it, and its drawn
    # axes are updated.
    set_triad!(s.view, :frame_1, true)
    @test edit_part!(ts, i, :name, "mount")
    @test ts.parts[][part_index(ts, :shield)].frame === :mount && all(==(:mount), bt.aim_frame[][idx])
    @test s.view.triads[] == Set([:mount]) && drawn_triads(s) == [:mount]
    @test !edit_part!(ts, i, :name, "shield") && occursin("defined twice", ts.error[])
    # A frame does not have surface fields or a role.
    @test !edit_part!(ts, i, :albedo, "0.5") && occursin("no field", ts.error[])
    @test !set_part_role!(ts, i, :foil)
    # While a part is placed in the frame, removing the frame would place the part
    # elsewhere. Once nothing is in it, the frame is removed and its beams keep their aims.
    @test frame_users(ts, :mount) == [:shield] && replaced_parts(ts, [:mount]) == [:shield]
    @test remove_part!(ts, part_index(ts, :shield))
    a = [bt.beams[][i].aim for i in idx]
    @test remove_part!(ts, part_index(ts, :mount))
    @test isempty(user_frames(ts)) && all(==(:tcc), bt.aim_frame[][idx]) && [bt.beams[][i].aim for i in idx] == a
    @test drawn_triads(s) == Symbol[]
    # A frame placed in a hohlraum piece frame, and the drawn axes of the selection.
    @test add_frame!(ts; name = :lip, frame = Symbol("hohlraum.leh_top"), z = 0.4)
    L = ts.parts[][part_index(ts, :hohlraum)].values[:length]
    @test part_frames(ts)[:lip].origin ≈ U3(0, 0, L / 2 + 0.4) atol = 1e-14
    select!(s.view, "frame:lip")
    @test drawn_triads(s) == [:lip]
end

@testset "port frames (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts, bt = s.target, s.beams
    ports = port_choices(bt)
    @test length(ports) == 48
    q = only(p for p in ports if p.name == "Q31B")
    @test (q.theta, q.phi) == (150.0, 236.25)                     # the NIF port table's port 67
    @test add_port_frame!(ts, q.name, q.theta, q.phi)
    p = ts.parts[][end]
    @test p.name === :port_Q31B && is_port_frame(p) && p.object == "Q31B"
    @test part_frames(ts)[:port_Q31B] == port_frame(:nif, "Q31B")
    i = part_index(ts, :port_Q31B)
    # its origin, axis, frame and steps are its port's
    @test !edit_part!(ts, i, :theta, "10") && occursin("port frame", ts.error[])
    @test !edit_part!(ts, i, :x, "1") && occursin("port frame", ts.error[])
    @test !set_part_frame!(ts, i, :hohlraum) && occursin("port frame", ts.error[])
    @test !add_part_step!(ts, i, :offset) && occursin("port frame", ts.error[])
    @test !nudge_part!(ts, i, 1.0) && occursin("port frame", ts.error[])
    # the roll turns x about the port axis
    @test edit_part!(ts, i, :rotation, "30")
    @test part_frames(ts)[:port_Q31B] == port_frame(:nif, "Q31B"; roll = 30.0)
    # a frame 5 mm out along the port, and the port's beam aimed on its axis there
    @test add_frame!(ts; name = :out5, frame = :port_Q31B, z = 5.0)
    @test part_frames(ts)[:out5].origin ≈ 5 * port_vector(150.0, 236.25) atol = 1e-14
    b = findfirst(x -> x.quad == "Q31B", bt.beams[])
    set_aim_frame!(s, [b], :port_Q31B)
    edit_beam_set!(bt, [b], :aim_x, "0")
    edit_beam_set!(bt, [b], :aim_y, "0")
    edit_beam_set!(bt, [b], :aim_z, "2")
    @test bt.beams[][b].aim ≈ 2 * port_vector(150.0, 236.25) atol = 1e-14
    @test occursin("port Q31B, roll 30°", only(r for r in (toggle_expanded!(s.view, "frames"); model_tree(s))
                                               if r.id == "frame:port_Q31B").detail)
    # beams without quads (OMEGA): each beam's port, by the beam's name, at its angles
    o = DesignSession(starter = :foil, resolution = :coarse)
    bo = o.beams.beams[]
    @test all(c -> (c.theta, c.phi) == port_angles(bo[findfirst(x -> x.name == c.name, bo)]), port_choices(o.beams))
end

# A view that records the presenter's view commands.
struct PortView
    calls::Vector{Any}
end
BriareusGUI.view_command!(v::PortView, name::Symbol, args...; kwargs...) = (push!(v.calls, (name, args...)); nothing)

@testset "named ports: lookup, lists, views, port frames (no GL)" begin
    P = BriareusGUI
    s = DesignSession(resolution = :coarse)
    bt = s.beams
    # the facility's diagnostic ports, with the manipulators of NIF_PORT_ROLES
    fp = facility_ports(bt)
    @test [p.name for p in fp] == [r[1] for r in NIF_DIAGNOSTIC_PORTS]
    @test Dict(p.name => p.role for p in fp if p.role != "") == Dict(NIF_PORT_ROLES)
    # one lookup for diagnostic ports, quads, and beam ports, in each name form
    q = find_port(bt, "90-78")
    @test q == (; name = "P90-78", theta = 90.0, phi = 78.75, role = "DIM", alias = "", label = "DIM 90-78", beam = false)
    @test find_port(bt, " 090-078 ") == find_port(bt, "p90-78") == find_port(bt, "P 90-78") == q
    @test find_port(bt, "q31b") == (; name = "Q31B", theta = 150.0, phi = 236.25, role = "", alias = "", label = "", beam = true)
    # the second TANDM port by the User Guide's text name 90-124 and by its table name P90-123
    t = find_port(bt, "90-124")
    @test t == (; name = "P90-123", theta = 90.0, phi = 123.75, role = "TANDM", alias = "P90-124", label = "TANDM 90-124", beam = false)
    @test find_port(bt, "P90-124") == find_port(bt, "090-124") == find_port(bt, "P90-123") == t
    msg = try
        find_port(bt, "P91-315")
    catch err
        err.msg
    end
    @test occursin("no port named \"P91-315\"", msg) && occursin("(P90-78, 90-78, or 090-078)", msg) && occursin("(Q31B)", msg)
    # a facility without a diagnostic-port table: beam ports only
    o = DesignSession(starter = :foil, resolution = :coarse)
    b = first(port_choices(o.beams))
    @test isempty(facility_ports(o.beams)) &&
          find_port(o.beams, lowercase(b.name)) == (; b..., role = "", alias = "", label = "", beam = true)
    msg = try
        find_port(o.beams, "P90-78")
    catch err
        err.msg
    end
    @test !occursin("diagnostic", msg) && occursin("($(b.name))", msg)

    # the commands, through a presenter without a window
    sh = P.Presenter(s)
    v = PortView(Any[])
    sh.view = v
    P.with_presenter(sh) do
        P.br_look_from_port("P90-78", "")
        @test v.calls[end] == (:look_from_port, 90.0, 78.75) && s.status[] == "Looking from port P90-78 (θ 90°, φ 78.75°)"
        P.br_look_from_port("90", "78")
        @test v.calls[end] == (:look_from_port, 90.0, 78.0)
        P.br_look_from_port("90-124", "")
        @test v.calls[end] == (:look_from_port, 90.0, 123.75) &&
              s.status[] == "Looking from port P90-123 (TANDM 90-124; θ 90°, φ 123.75°)"
        n = length(v.calls)
        P.br_look_from_port("90-79", "")
        @test length(v.calls) == n && startswith(s.status[], "Error: no port named \"90-79\"")
        # the port lists: the diagnostic ports in table order, after the beam ports for "all"
        L = P.br_port_list("diagnostic")
        @test length(L) == length(NIF_DIAGNOSTIC_PORTS)
        @test [d["label"] for d in L if d["label"] != ""] == ["DIM 0-0", "DIM 90-78", "TANDM 90-124", "DIM 90-315", "TANDM 90-348"]
        @test L[findfirst(d -> d["name"] == "P90-78", L)] ==
              Dict("name" => "P90-78", "role" => "DIM", "alias" => "", "label" => "DIM 90-78", "detail" => "θ 90°, φ 78.75°",
                   "kind" => "Diagnostic port")
        @test L[findfirst(d -> d["name"] == "P90-123", L)] ==
              Dict("name" => "P90-123", "role" => "TANDM", "alias" => "P90-124", "label" => "TANDM 90-124",
                   "detail" => "θ 90°, φ 123.75°", "kind" => "Diagnostic port")
        A = P.br_port_list("all")
        @test length(A) == 48 + length(L) && all(d -> d["kind"] == "Beam port", A[1:48]) && A[49:end] == L
        # the cut panel's lookup: name and exact angles, or empty strings and the reason
        @test P.br_find_port("090-078") == ["P90-78", "90", "78.75"]
        @test P.br_find_port("nowhere") == ["", "", ""] && occursin("no port named \"nowhere\"", s.status[])
        # a port frame on a diagnostic port: z toward the port, and the exact angles in the status line
        P.br_add_named_port_frame("90-124")
        p = s.target.parts[][end]
        @test p.name === :port_P90_123 && is_port_frame(p) && p.object == "P90-123"
        @test part_frames(s.target)[:port_P90_123] == port_frame(:nif, "P90-123")
        @test s.status[] == "Added port frame port_P90_123: z toward port P90-123 (TANDM 90-124; θ 90°, φ 123.75°), origin at TCC"
        P.br_add_named_port_frame("P0-0")
        @test s.status[] == "Added port frame port_P0_0: z toward port P0-0 (θ 0°, φ 0°), origin at TCC"
        @test P.br_find_port("90-124") == ["P90-123", "90", "123.75"]
        P.br_add_named_port_frame("Q31B")
        @test s.target.parts[][end].name === :port_Q31B && part_frames(s.target)[:port_Q31B] == port_frame(:nif, "Q31B")
    end
    # without a diagnostic-port table, the lists contain the beam ports only
    P.with_presenter(P.Presenter(o)) do
        @test isempty(P.br_port_list("diagnostic")) && length(P.br_port_list("all")) == length(port_choices(o.beams))
    end
end

@testset "coordinate transform (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts = s.target
    # the frame at (1, 0, 0) with z = +x, x = -z, y = +y
    @test add_frame!(ts; name = :fx, x = 1.0, theta = 90.0)
    # By hand, (2, 3, 4) - (1, 0, 0) = (1, 3, 4), which maps to (x·d, y·d, z·d) = (-4, 3, 1).
    @test all(isapprox.(transform_coordinates(ts, :tcc, :fx, (2, 3, 4)), (-4.0, 3.0, 1.0); atol = 1e-15))
    # In spherical coordinates, r = √26, θ = acos(1/√26) and φ = 180° - atan(3/4).
    @test all(isapprox.(transform_coordinates(ts, :tcc, :fx, (2, 3, 4); output = :spherical),
                        (√26, acosd(1 / √26), 180 - atand(3 / 4)); atol = 1e-12))
    # cylindrical in, Cartesian out: r = 2, φ = 90°, z = 1 in fx is (0, 2, 1) local, (2, 2, 0) chamber
    @test all(isapprox.(transform_coordinates(ts, :fx, :tcc, (2, 90, 1); input = :cylindrical), (2.0, 2.0, 0.0);
                        atol = 1e-15))
    # As a direction, the z of fx is chamber +x, whatever the origins.
    @test all(isapprox.(transform_coordinates(ts, :fx, :tcc, (0, 0, 1); direction = true), (1.0, 0.0, 0.0);
                        atol = 1e-15))
    @test_throws ArgumentError transform_coordinates(ts, :tcc, :nowhere, (0, 0, 0))
    # A frame from a point lies in fx, at the point, with the axes of TCC.
    @test add_frame_from_transform!(ts, :tcc, :fx, (2, 3, 4); name = :at)
    p = ts.parts[][part_index(ts, :at)]
    @test p.frame === :fx && part_frames(ts)[:at] ≈ Frame(Matrix(1.0I, 3, 3), U3(2, 3, 4))
    # A frame from a direction lies in fx, at its origin, with z along chamber +y.
    @test add_frame_from_transform!(ts, :tcc, :fx, (0, 1, 0); direction = true, name = :up)
    F = part_frames(ts)[:up]
    @test F.origin ≈ U3(1, 0, 0) && F.R[:, 3] ≈ U3(0, 1, 0)
    @test !add_frame_from_transform!(ts, :tcc, :fx, (0, 0, 0); direction = true) && occursin("nonzero", ts.error[])
end

@testset "user frames in sessions (no GL)" begin
    s = DesignSession(resolution = :coarse)
    ts = s.target
    @test add_frame!(ts; name = :mount, x = 2.0, phi = 30.0, theta = 45.0, rotation = 10.0)
    @test add_port_frame!(ts, "Q31B", port_angles(:nif, "Q31B")...; roll = 15.0)
    @test add_part!(ts, :disk; name = :shield, frame = :mount, z = 0.5, r1 = 0.3)
    set_aim_frame!(s, [1, 2], :port_Q31B)
    set_triad!(s.view, :mount, true)
    f = joinpath(mktempdir(), "frames.briar.toml")
    save_session(f, s)
    saved = TOML.parsefile(f)
    @test saved["version"] == Controllers.SESSION_VERSION && saved["view"]["triads"] == ["mount"]
    @test count(p -> p["kind"] == "frame", saved["target"]["parts"]) == 2
    s2 = DesignSession(resolution = :coarse)
    load_session!(s2, f)
    @test session_state(s2) == session_state(s)
    @test part_frames(s2.target) == part_frames(ts) && s2.beams.aim_frame[][1:2] == [:port_Q31B, :port_Q31B]
    @test is_port_frame(s2.target.parts[][part_index(s2.target, :port_Q31B)])
end
