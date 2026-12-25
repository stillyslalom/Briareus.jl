# Plasma ablated from the capsule: the refracted ray trace against independent integrals, the
# hydrodynamics against conservation laws and a rarefaction, and the laser–plasma model.

# A slice with the spherical profiles `ne` and `rate` on the grid of `ablator_plasma`.
function _abl_slice(ne, rate; r0 = 0.3, dr = 0.025, rmax = 4.2)
    x = r0:dr:rmax
    μ = Briareus._ABLATOR_MU
    grid(f) = [Float64(f(r)) for r in x, _ in μ]
    return Briareus._AblatorSlice(r0, dr, μ[2] - μ[1], grid(ne), grid(rate))
end

@testset "ablator plasma: traced rays" begin
    trace(g, b; R = 2.8, scale = 1.0, step = 0.04) =
        Briareus._trace_ablator(g, Vec3(0.0, b, 0.0), Vec3(1.0, 0.0, 0.0), R, scale, step)
    # Without a density gradient, a ray is straight and loses the rate times the chord.
    k = 0.21
    flat = _abl_slice(r -> 0.0, r -> k)
    chord(b) = 2sqrt(2.8^2 - b^2)
    bs = [0.0, 0.7, 1.5, 2.4]
    @test maximum(abs(trace(flat, b)[1] / exp(-k * chord(b)) - 1) for b in bs) < 1e-10
    @test abs(trace(flat, 0.7; scale = 1.3)[1] / exp(-1.3k * chord(0.7)) - 1) < 1e-10
    # A ray that does not cross the plasma sphere is not traced.
    @test trace(flat, 4.5) === nothing

    # A spherical profile against the radial quadrature of the direct-drive ray trace, whose
    # rays also start and end at the outer radius.
    ne(r) = 0.35 * max(0.0, 1 - (r / 2.8)^2)
    rate(r) = 0.8 * ne(r)^2
    g = _abl_slice(ne, rate; dr = 0.0025)
    loss(b) = (r = Briareus._ray_deposits(ne, rate, 2.8, 0.05, b, 400); r[3])    # escaping fraction
    @test maximum(abs(trace(g, b; step = 0.01)[1] - loss(b)) for b in (0.6, 1.2, 1.8, 2.4)) < 1e-3
    # On the grid and ray step of the model
    coarse = _abl_slice(ne, rate)
    @test maximum(abs(trace(coarse, b)[1] - loss(b)) for b in (0.6, 1.2, 1.8, 2.4)) < 3e-3

    # Refraction bends a ray away from the capsule.
    d = Vec3(sind(60), 0.0, -cosd(60))
    tr, z, z0 = Briareus._trace_ablator(coarse, Vec3(0.0, 0.0, 1.5), d, 2.8, 1.0, 0.04)
    @test z0 ≈ 1.5 - 2.8 / tand(60) rtol = 1e-12
    @test z > z0 && 0 < tr < 1
end

@testset "ablator plasma: hydrodynamics" begin
    # Helium at rest with uniform pressure remains at rest, and a zero-power sector remains at
    # the radiation temperature.
    s = Briareus._AblatorSector(1.0, 0.1, 3.5, 6.0, 12.0, 0.3, 3.0, 100.0, 40, 20)
    m0 = sum(s.dm)
    @test m0 ≈ 4π / 3 * (3.5 * (1 - 0.9^3) + 3e-4 * (3.0^3 - 1)) rtol = 1e-12
    r0 = copy(s.r)
    Briareus._advance!(s, 0.0, 1.0, t -> 1.0, t -> 0.0, t -> 100.0, t -> 3.0, 3.5, 0.15)
    @test maximum(abs, s.r .- r0) < 1e-12
    @test all(T -> isapprox(T, 100.0; rtol = 1e-12), s.T)

    # Conduction conserves the energy in a sector at rest with the front and the wall fixed,
    # and makes the temperature uniform.
    s = Briareus._AblatorSector(1.0, 0.1, 3.5, 6.0, 12.0, 5.0, 3.0, 100.0, 40, 20)
    s.T[41:end] .= [i < 11 ? 900.0 : 1100.0 for i in 1:20]
    energy(s) = sum(1.5 * s.dm[i] * (s.Z[i] + 1) / s.A[i] * Briareus._KB_MP * s.T[i] for i in s.i0:length(s.T)) +
                sum(0.25 * (s.dm[i] + s.dm[i-1]) * s.u[i]^2 for i in s.i0+1:length(s.T))
    e0 = energy(s)
    Briareus._advance!(s, 0.0, 6.0, t -> 1.0, t -> 0.0, t -> 1.0, t -> 3.0, 3.5, 0.15)
    @test energy(s) ≈ e0 rtol = 0.01
    @test maximum(s.T[41:end]) / minimum(s.T[41:end]) < 1.02

    # The strong shock ahead of a piston in cold helium, with nearly planar geometry and no
    # conduction: for γ = 5/3, the density behind it is 4 times the initial density, the shock
    # moves at 4/3 of the piston speed u, and the temperature is A m_p u²/(3 (Z + 1) k_B).
    s = Briareus._AblatorSector(100.0, 0.1, 3.5, 6.0, 12.0, 0.3, 102.0, 1.0, 5, 200)
    ρ0, u = s.dm[end] / s.vol[end], 0.5
    Briareus._advance!(s, 0.0, 2.0, t -> 100.0 + u * t, t -> 0.0, t -> 1.0, t -> 102.0, 3.5, 1e-12)
    behind = [i for i in 6:205 if 101.05 < s.r[i] < 101.25]
    @test sum(s.dm[behind]) / sum(s.vol[behind]) / ρ0 ≈ 4 rtol = 0.02
    @test sum(s.T[behind]) / length(behind) ≈ 4 * u^2 / (3 * 3 * Briareus._KB_MP) rtol = 0.02
    front = s.r[findlast(i -> s.dm[i] / s.vol[i] > 2.5ρ0, 1:205)]
    @test front - 100 ≈ 4 / 3 * u * 2 rtol = 0.02

    # The heated plasma of a capsule: the contact is between the front and the wall plasma,
    # and the temperature is at least the radiation temperature.
    ts, Tr = collect(0.0:0.05:4.0), [150.0 + 30t for t in 0.0:0.05:4.0]
    beam = [remake(b; power = 5.0) for b in nif_quads() if b.group === :inner23]
    p = ablator_plasma(ts, Tr, t -> beam; radius = 0.9, thickness = 0.07, wall_radius = 2.9, save = 0.25)
    @test length(p.time) == 16 && p.time[end] ≈ 4.0
    @test size(p.ne) == size(p.rate) == size(p.Te) == (length(p.r), length(p.mu), length(p.time))
    @test all(p.contact .> p.front) && issorted(p.contact[4:end-4]) && all(p.contact .< p.wall)
    k = length(p.time)
    @test minimum(p.Te[:, :, k]) >= 0.999Tr[end]
    @test maximum(p.Te[:, :, k]) > 5Tr[end]
    @test occursin("16 times", sprint(show, p))

    # Without beams, only compression heats the plasma.
    q = ablator_plasma(ts, Tr, t -> beam[1:0]; radius = 0.9, thickness = 0.07, wall_radius = 2.9, save = 0.25)
    @test Tr[end] < maximum(q.Te[:, :, k]) < maximum(p.Te[:, :, k]) / 2
    # A history supplies the times and temperatures.
    h = (; t = ts, Tr)
    @test ablator_plasma(h, t -> beam[1:0]; radius = 0.9, thickness = 0.07, wall_radius = 2.9, save = 0.25).ne == q.ne

    kw = (; radius = 0.9, thickness = 0.07, wall_radius = 2.9)
    @test_throws ArgumentError ablator_plasma(ts, Tr, t -> beam; kw..., thickness = 1.0)
    @test_throws ArgumentError ablator_plasma(ts, Tr, t -> beam; kw..., wall_radius = 0.8)
    @test_throws ArgumentError ablator_plasma(ts, Tr, t -> beam; kw..., fill = 0.0)
    @test_throws ArgumentError ablator_plasma(ts, Tr, t -> beam; kw..., wall_speed = 1.0)
    @test_throws ArgumentError ablator_plasma(ts, Tr, t -> beam; kw..., save = 9.0)
end

@testset "ablator plasma: laser–plasma model" begin
    aims = Dict(:outer50 => (5.55, 0.0), :outer44 => (5.68, 0.0), :inner30 => (3.63, -0.60), :inner23 => (3.09, -1.09))
    gp = GroupPointing(nif_quads(power = 8.0); fields = (:z, :r))
    quads = apply(gp, reduce(vcat, [[aims[k]...] for k in gp.keys]))
    isin(b) = b.group in (:inner23, :inner30)
    P = izumi2021_pulses()
    ts = collect(0.25:0.05:5.5)
    Tr = [min(290.0, 80 + 50t) for t in ts]
    at(t) = [remake(b; power = isin(b) ? P.inner(t) / 16 : P.outer(t) / 32) for b in quads]
    plasma(r, δ; kw...) = ablator_plasma(ts, Tr, at; radius = r, thickness = δ, wall_radius = 2.875, kw...)
    p1, p2 = plasma(0.908, 0.064), plasma(1.068, 0.068)
    m = AblatorAbsorption(p1)
    t = 5.0
    f = ablator_fractions(m, quads, t)
    inn = findall(isin, quads)
    @test all(0 .< f.absorbed[inn] .< 1)
    @test all(iszero, f.absorbed[.!isin.(quads)]) && all(iszero, f.shift[.!isin.(quads)])
    # The light moves away from the waist on the entrance side of each beam.
    @test all(f.shift[i] * quads[i].port[3] > 0 for i in inn)
    # Beams of one cone and hemisphere lose the same fraction (axisymmetric plasma).
    same(g, s) = [f.absorbed[i] for i in inn if quads[i].group == g && sign(quads[i].port[3]) == s]
    @test maximum(same(:inner23, 1)) - minimum(same(:inner23, 1)) < 1e-3
    # The rays of the spot are not mirror images between the hemispheres.
    @test sum(same(:inner23, 1)) ≈ sum(same(:inner23, -1)) rtol = 5e-3
    # The larger capsule absorbs more, the 23.5° beams lose more than the 30° beams, and a
    # beam aimed closer to the waist loses more.
    f2 = ablator_fractions(remake(m; plasma = p2), quads, t)
    @test all(f2.absorbed[inn] .> f.absorbed[inn] .+ 0.02)
    @test minimum(same(:inner23, 1)) > maximum(same(:inner30, 1))
    b = quads[first(inn)]
    s = sign(b.port[3])
    toward = remake(b; aim = (b.aim[1], b.aim[2], b.aim[3] - 0.3s))
    @test ablator_fractions(m, [toward], t).absorbed[1] > ablator_fractions(m, [b], t).absorbed[1]

    # The effective beams
    eff = apply_lpi(m, quads, t)
    @test all(eff[i].power ≈ quads[i].power * (1 - f.absorbed[i]) for i in eachindex(quads))
    @test all(eff[i].aim[3] ≈ quads[i].aim[3] + f.shift[i] for i in eachindex(quads))
    @test all(iszero, ablator_fractions(remake(m; shift = false), quads, t).shift)
    off = apply_lpi(remake(m; multiplier = 0.0, shift = false), quads, t)
    @test all(off[i].power ≈ quads[i].power && off[i].aim == quads[i].aim for i in eachindex(quads))
    # A chain applies the plasma to the beams behind the bubble.
    bub = BubbleAbsorption(; radius = 2.875, turn_on = 0.25, capsule_radius = 0.908)
    chain = apply_lpi((bub, m), quads, t)
    @test [x.power for x in chain] ≈ [x.power for x in apply_lpi(m, apply_lpi(bub, quads, t), t)] rtol = 1e-14

    # Sampling: the default rays against a fine spot, and the plasma against finer zones
    fine = ablator_fractions(remake(m; nr = 10, nangle = 32, ncone = 21), [b], t)
    crude = ablator_fractions(m, [b], t)
    @test abs(fine.absorbed[1] - crude.absorbed[1]) < 0.005 && abs(fine.shift[1] - crude.shift[1]) < 0.02
    zones = ablator_fractions(AblatorAbsorption(plasma(0.908, 0.064; zones = (480, 120))), [b], t)
    @test abs(zones.absorbed[1] - crude.absorbed[1]) < 0.015

    # Derivatives with respect to the multiplier and the aim against central differences
    absorbed(k) = ablator_fractions(remake(m; multiplier = k), [b], t).absorbed[1]
    @test ForwardDiff.derivative(absorbed, 1.0) ≈ (absorbed(1.0 + 1e-5) - absorbed(1.0 - 1e-5)) / 2e-5 rtol = 1e-6
    moved(z) = ablator_fractions(m, [remake(b; aim = b.aim + z * Vec3(0.0, 0.0, 1.0))], t).absorbed[1]
    @test ForwardDiff.derivative(moved, 0.0) ≈ (moved(1e-5) - moved(-1e-5)) / 2e-5 rtol = 1e-3
    @test ForwardDiff.derivative(x -> apply_lpi(m, [remake(b; power = x)], t)[1].power, 8.0) ≈ 1 - crude.absorbed[1] rtol = 1e-12

    @test_throws ArgumentError AblatorAbsorption(p1; multiplier = -1)
    @test_throws ArgumentError AblatorAbsorption(p1; nangle = 0)
    @test occursin("multiplier = 1.0", sprint(show, m))

    # The digitized shot table and pulses
    d = izumi2021_symcaps()
    @test length(d.shot) == 7 && count(>(1), d.capsule) == 3
    @test P.inner(5.4) / (P.inner(5.4) + P.outer(5.4)) ≈ 0.33 atol = 0.01
    # The picket powers of 56 and 44 TW and the peak cone fractions are stated in the paper or
    # its figure. The two shots of one curve have equal pulses.
    s = berzakhopkins2018_symcaps()
    Q = Dict(n => berzakhopkins2018_pulses(n) for n in s.shot)
    total(n, t) = Q[n].inner(t) + Q[n].outer(t)
    @test length(s.shot) == 5 && s.fill[2] == 0.45 && s.p2[1] == -7.4
    @test maximum(t -> total("N170206", t), 0.3:0.1:1.5) ≈ 56 atol = 2
    @test maximum(t -> total("N170926", t), 0.3:0.1:1.5) ≈ 44 atol = 2
    @test Q["N170417"] == Q["N170702"]
    @test Q["N170731"].inner(5.0) / total("N170731", 5.0) ≈ 0.364 rtol = 1e-12
    @test_throws ArgumentError berzakhopkins2018_pulses("N170427")
    # Table I of Baker et al. (2023) states an energy of 1.6 MJ, rounded to 0.1 MJ. The cone
    # area for the radii of the figures is 280 mm², 4% more than the quoted wall area.
    b = baker2023_pulse()
    @test sum(b.power, 0.005:0.01:6.5) * 0.01 ≈ 1600 atol = 50
    @test maximum(b.Tr) == 290 && last(b.time) > 8
    @test baker2023_symmetry().low[1] == -12
    waist, pole = 4.63, 2.10
    @test 2π * (waist + pole) * hypot(6.12, waist - pole) ≈ 270 rtol = 0.04
    # The two published analyses of the BigFoot shots agree within 8 µm, and P2 increases with the
    # cone fraction for each combination of hohlraum and energy.
    c = baker2018_cone_fraction()
    @test length(c.p2) == 7 && maximum(abs, c.p2 .- c.p2_casey) < 8
    @test all(((d, e),) -> issorted(c.p2[c.diameter .== d .&& c.energy .== e]), ((5.4, 1.0), (5.75, 0.85)))
    h = haan2017_flux("N170109")
    @test issorted(h.time) && maximum(h.Tr) == 292 && minimum(filter(!isnan, h.p2)) == -11
    @test_throws ArgumentError haan2017_flux("N170110")
end
