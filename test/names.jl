# Name arguments given as strings: every call below passes a part, group, field, or option
# value as a string and must return exactly what the same call returns with Symbols.

@testset "names as strings" begin
    t = hohlraum(length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9)
    quads = nif_quads(power = 8.0)
    ring(b) = b.group in (:inner23, :inner30) ? :inner : :outer
    p = GroupPointing(quads; by = ring, fields = (:z, :power), unit = :quad)
    ps = GroupPointing(quads; by = ring, fields = ("z", "power"), unit = "quad")
    @test p.fields == ps.fields && p.keys == ps.keys
    @test GroupPointing(quads; by = "group").keys == GroupPointing(quads; by = :group).keys
    s = Scenario(t, p; observe = :capsule)
    ss = Scenario(t, ps; observe = "capsule")
    @test s.observed == ss.observed
    @test Scenario(t, p; observe = ("capsule", :wall)).observed == Scenario(t, p; observe = (:capsule, :wall)).observed
    x = initial_parameters(p)
    ev = evaluate(s, x)
    c = flux_ylm(ev; lmax = 4)
    @test flux_moments(evaluate(ss, x); lmax = 4) == flux_moments(ev; lmax = 4)
    @test elements(t, "capsule", :wall) == elements(t, :capsule, :wall)
    @test part_pieces(t, "wall") == part_pieces(t, :wall)
    @test all([power_fraction(ev, "capsule") == power_fraction(ev, :capsule),
               clipped_fraction(ev, "wall") == clipped_fraction(ev, :wall),
               light_fraction(ev, "wall") == light_fraction(ev, :wall),
               peak_irradiance(ev, "wall") == peak_irradiance(ev, :wall),
               irradiance_norm(ev, "wall") == irradiance_norm(ev, :wall),
               mode_rms(c, 4; m = "zero") == mode_rms(c, 4; m = :zero),
               mode_departure(c, c; m = "nonzero") == mode_departure(c, c; m = :nonzero),
               component_power(ev.deposition, t; by = "component") == component_power(ev.deposition, t; by = :component)])
    J = symmetry_objective(direct_names = (:capsule,))
    Js = symmetry_objective(direct_names = ("capsule",))
    @test Js(ev) == J(ev)
    lc, lcs = light_ceiling(0.05, :wall), light_ceiling(0.05, "wall")
    @test lcs.f(ev) == lc.f(ev)
    @test_throws KeyError elements(t, "no_such_part")
    k, ks = ApertureKeepOut(t; apertures = (:leh_top,)), ApertureKeepOut(t; apertures = ("leh_top",))
    @test aperture_clearance(ks, quads) == aperture_clearance(k, quads)
end

@testset "names as strings outside a scenario" begin
    @test ablator("CH").name === :CH && albedo(ablator("CH")) == albedo(ablator(:CH))
    @test Material("foam"; albedo = 0.5).name === :foam
    @test diagnostic_ports("nif") == diagnostic_ports(:nif)
    @test coords_of((1.0, 1.0, √2), "spherical") == coords_of((1.0, 1.0, √2), :spherical)
    @test filter_transmission(("Be" => 0.2, :Al => 0.01), 1.5) == filter_transmission((:Be => 0.2, :Al => 0.01), 1.5)
    @test filter_transmission(["Mg" => 0.022], 1.2; table = "henke") == filter_transmission([:Mg => 0.022], 1.2; table = :henke)
    @test string(RocketModel("n240210")) == string(RocketModel(:n240210))
    pp = PerPhase("a" => 1, "b" => 2)
    @test pp[:a] == 1 && pp["b"] == 2
    @test roe_drive(case = "hot").case === :hot
end
