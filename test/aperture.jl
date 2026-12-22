# The aperture of a beam (`Beam.aperture`, :round, :square, or :quad) sets the shape of
# its spot away from best focus, which is the focal profile convolved with the aperture
# image. References: the second moments of a uniform square and disk, the closed form of a
# Gaussian spot convolved with a uniform square, integrated exactly over square cells, and
# for a quad the sum of that closed form over the four beam directions of the LMF table.

using SpecialFunctions: erf

@testset "beam aperture" begin
    F, P, a, b, s = 8.0, 2.0, 0.45, 0.3, 6.0
    sq = Beam("s"; theta = 0, phi = 0, power = P, spot = SuperGaussianSpot(a, b), fnumber = F,
              aperture = :square, defocus = -s)
    rd = remake(sq; aperture = :round)
    @test sq.aperture === :square && rd.aperture === :round
    @test Beam("d"; theta = 0, phi = 0).aperture === :round && remake(sq; power = 1.0).aperture === :square
    @test_throws ArgumentError Beam("x"; theta = 0, phi = 0, aperture = :hexagon)
    @test_throws ArgumentError remake(sq; aperture = :hexagon)

    # The directions of a square aperture form an m × m grid with the smallest m² ≥ n. Their
    # slopes, in units of the half-width 1/(2F), lie inside the square and have the second
    # moments of a uniform square, 1/3 along each side and no cross moment.
    k = direction(sq)
    s1, s2 = Briareus._square_axes(sq)
    h = 1 / (2F)
    slopes(beam, n) = [(dot(d, s1), dot(d, s2)) ./ (h * dot(d, k)) for d in Briareus.cone_directions(beam, n)[1]]
    @test [length(Briareus.cone_directions(sq, n)[1]) for n in (1, 2, 4, 5, 9, 10, 13, 16, 17)] ==
          [1, 4, 4, 9, 9, 16, 16, 16, 25]
    moments(p) = (sum(x -> x[1]^2, p), sum(x -> x[2]^2, p), sum(x -> x[1] * x[2], p)) ./ length(p)
    square_moments(n) = (m = moments(slopes(sq, n));
                         isapprox(m[1], 1 / 3; rtol = 1e-12) && isapprox(m[2], 1 / 3; rtol = 1e-12) && abs(m[3]) < 1e-12)
    @test all(square_moments, (4, 9, 16, 121))
    @test all(n -> all(p -> abs(p[1]) < 1 && abs(p[2]) < 1, slopes(sq, n)), (4, 9, 16, 121))
    @test all(n -> sum(Briareus.cone_directions(sq, n)[2]) ≈ 1, (1, 4, 9, 16))
    # A round aperture has n directions with the second moment of a disk, ⟨r²⟩ = 1/2.
    pr = slopes(rd, 13)
    @test length(pr) == 13 && isapprox(sum(x -> x[1]^2 + x[2]^2, pr) / 13, 1 / 2; rtol = 1e-12)

    # The sides of the square lie along θ̂ and φ̂ of the port. The four beams of a NIF quad
    # share the sides of the quad port, which are turned 1.6–5.3° from those of each beam.
    eθ, eφ = Briareus.port_basis(sq.port)
    @test s1 ≈ eθ && s2 ≈ eφ
    nb = nif_beams(; aperture = :square)[1:4]
    qθ, qφ = Briareus.port_basis(Briareus._nif_quad_port(nb[1].quad))
    ax = [Briareus._square_axes(beam) for beam in nb]
    @test all(beam -> beam.aperture === :square && beam.quad == nb[1].quad, nb)
    @test all(i -> abs(dot(ax[i][1], direction(nb[i]))) < 1e-12 && dot(ax[i][1], qθ) > 0.998 &&
                   dot(ax[i][2], qφ) > 0.998, 1:4)
    turn(i) = (e = Briareus.port_basis(nb[i].port); abs(atand(dot(ax[i][1], e[2]), dot(ax[i][1], e[1]))))
    @test all(i -> 1.5 < turn(i) < 5.4, 1:4)

    # NIF beams are square and NIF quads are arrays of four square beams by default, and
    # OMEGA beams are round. The conversions between quads and beams exchange the quad
    # array with the square beam and keep a round aperture, and the beam table stores the
    # aperture.
    @test all(beam -> beam.aperture === :square, nif_beams()) && all(beam -> beam.aperture === :quad, nif_quads()) &&
          all(beam -> beam.aperture === :round, omega_beams())
    @test all(beam -> beam.aperture === :quad, nif_quads(nb))
    @test all(beam -> beam.aperture === :square, nif_beams(nif_quads()[1:2]))
    @test all(beam -> beam.aperture === :round, nif_beams(nif_quads(; aperture = :round)[1:2])) &&
          all(beam -> beam.aperture === :round, nif_quads(nif_beams(; aperture = :round)[1:8]))
    path = joinpath(mktempdir(), "beams.csv")
    write_beam_table(path, [sq, rd])
    @test [beam.aperture for beam in read_beam_table(path)] == [:square, :round]

    # A Gaussian spot convolved with a uniform square of half-width H = s/(2F) is a product
    # of error-function differences, and its power on a rectangle is a product of
    # differences of G(x) = x erf(x) + exp(-x²)/√π. The foil is normal to the beam, s past
    # best focus, and its elements are triangles, two per square cell.
    width, n = 8.0, 60
    tf = Target(foil(:f, (0, 0, 0), (0, 0, 1); width, n))
    w, H = width / n, s / (2F)
    cells(E) = (M = zeros(n, n);
                for (e, c) in enumerate(tf.elem_centroid)
                    M[floor(Int, (c[1] + width / 2) / w)+1, floor(Int, (c[2] + width / 2) / w)+1] += E[e]
                end;
                M)
    G(x) = x * erf(x) + exp(-x^2) / sqrt(π)
    strip(u1, u2, r) = (r / 2) * ((G((u2 + H) / r) - G((u2 - H) / r)) - (G((u1 + H) / r) - G((u1 - H) / r)))
    xs = [-width / 2 + i * w for i in 0:n]
    exact = [P / (4H^2) * strip(xs[i], xs[i+1], a) * strip(xs[j], xs[j+1], b) for i in 1:n, j in 1:n]
    @test isapprox(sum(exact), P; rtol = 1e-9)
    off(E) = sum(abs, cells(E) .- exact) / P
    op = DepositionOperator(tf, [sq])
    E = deposit(op, [sq]).element
    @test length(op.dirs[1]) == 16
    @test isapprox(sum(E), P; rtol = 1e-4)
    @test off(E) < 0.015                                         # 0.009
    @test off(raytrace_deposition(tf, [sq]; nspot = 121, ncone = 400).element) < 0.03   # 0.017
    # The round aperture of the same width is 9% of the beam power off this reference.
    @test off(deposit(DepositionOperator(tf, [rd]), [rd]).element) > 0.05
    # A dual beam lights the same points and deposits the same values.
    Ed = ForwardDiff.value.(deposit(op, [remake(sq; aim = ForwardDiff.Dual.(sq.aim, 1.0))]).element)
    @test (Ed .!= 0) == (E .!= 0) && isapprox(Ed, E; rtol = 1e-12)
    # A foil tilted 40° intercepts the whole beam and absorbs its power.
    tilt = Target(foil(:f, (0, 0, 0), (sind(40), 0, cosd(40)); width, n))
    @test isapprox(sum(deposit(DepositionOperator(tilt, [sq]), [sq]).element), P; rtol = 1e-3)

    # The moment-matched envelope profile (`intensity`) has the second moment of the
    # convolution, a²/2 + s² h² m for a Gaussian, with m = 1/3 for a square and 1/4 for a
    # disk, and the power of the beam.
    e1, e2 = spot_axes(sq)
    us = -3:0.02:3
    plane(beam) = [intensity(beam, Vec3(beam.aim) + u * e1 + v * e2) for u in us, v in us]
    Is, Ir = plane(sq), plane(rd)
    u2(I) = sum(I .* us .^ 2) / sum(I)
    @test isapprox(sum(Is) * 0.02^2, P; rtol = 1e-6) && isapprox(sum(Ir) * 0.02^2, P; rtol = 1e-6)
    @test isapprox(u2(Is), a^2 / 2 + s^2 * h^2 / 3; rtol = 1e-6)
    @test isapprox(u2(Ir), a^2 / 2 + s^2 * h^2 / 4; rtol = 1e-6)
end

# A NIF quad is four square beams at f/20.7 along the beam directions of the LMF table.
# The four beams cross at the aim point, and each has best focus on its axis, so a
# defocused quad is four overlapped defocused beams. The reference is the closed form of
# the square aperture summed over the four beams, with the beam directions taken from the
# beam ports, and integrated over each element on 64 sub-triangles.
@testset "quad aperture" begin
    P, a, b, F = 8.0, 0.45, 0.3, 20.7
    h = 1 / (2F)
    q0 = remake(nif_quads(; power = P)[3]; spot = SuperGaussianSpot(a, b; angle = 0.0))
    k = direction(q0)
    eθ, eφ = Briareus.port_basis(q0.port)
    members = nif_beams([q0])
    @test q0.aperture === :quad && length(members) == 4
    # The slopes of the beam axes from the quad axis, along the sides of the quad.
    cs = [(dot(direction(m), eθ), dot(direction(m), eφ)) ./ dot(direction(m), k) for m in members]
    @test all(c -> isapprox(abs(c[1]), 0.0411; atol = 1e-4) && isapprox(abs(c[2]), 0.0362; atol = 2e-4), cs)
    @test abs(sum(first, cs)) < 1e-3 && abs(sum(last, cs)) < 1e-3
    # The array is f/7.7 along θ̂ and f/8.3 along φ̂, near the f/7.9 cone of the quad.
    @test isapprox(1 / (2 * (maximum(c -> abs(c[1]), cs) + h)), 7.66; atol = 0.01) &&
          isapprox(1 / (2 * (maximum(c -> abs(c[2]), cs) + h)), 8.28; atol = 0.01)

    # The directions are an m × m grid in each beam, with m ≥ 2 and the smallest 4m² ≥ n.
    # Each group of directions has the axis of its beam as its mean slope and the second
    # moment of a square of half-width h about it.
    @test [length(Briareus.cone_directions(q0, n)[1]) for n in (1, 2, 13, 16, 17, 36, 400)] == [1, 16, 16, 16, 36, 36, 400]
    slope(d) = (dot(d, eθ), dot(d, eφ)) ./ dot(d, k)
    function groups_match(n)
        sl = slope.(Briareus.cone_directions(q0, n)[1])
        per = length(sl) ÷ 4
        return all(1:4) do i
            g = sl[(i-1)*per+1:i*per]
            mx, my = sum(first, g) / per, sum(last, g) / per
            isapprox(mx, cs[i][1]; atol = 1e-12) && isapprox(my, cs[i][2]; atol = 1e-12) &&
                isapprox(sum(p -> (p[1] - mx)^2, g) / per, h^2 / 3; rtol = 1e-10) &&
                isapprox(sum(p -> (p[2] - my)^2, g) / per, h^2 / 3; rtol = 1e-10)
        end
    end
    @test all(groups_match, (13, 36, 400))
    @test all(i -> Briareus._cone_axes(q0, 16)[4i] ≈ direction(members[i]), 1:4)
    @test Briareus._cone_axes(remake(q0; aperture = :round), 13) == fill(k, 13)
    # A quad aperture needs the name of a NIF quad, and one beam of a quad cannot have it.
    @test_throws ArgumentError Briareus.cone_directions(remake(omega_beams()[1]; aperture = :quad), 13)
    @test_throws ArgumentError Briareus.cone_directions(nif_beams(; aperture = :quad)[1], 13)
    # A quad moved to another port keeps its array, with the sides along θ̂ and φ̂ there.
    moved = Beam(q0.name; theta = 62.0, phi = 140.0, power = q0.power, spot = q0.spot, fnumber = q0.fnumber,
                 aperture = :quad, group = q0.group, quad = q0.quad)
    mθ, mφ = Briareus.port_basis(moved.port)
    @test all(Briareus._square_axes(moved) .≈ (mθ, mφ)) && all(Briareus._square_axes(q0) .≈ (eθ, eφ))
    moved_slopes = [(dot(d, mθ), dot(d, mφ)) ./ dot(d, direction(moved)) for d in Briareus.cone_directions(moved, 16)[1]]
    @test all(p -> all(isapprox.(p[1], p[2]; atol = 1e-12)), zip(moved_slopes, slope.(Briareus.cone_directions(q0, 16)[1])))

    # The closed form on a plate normal to the quad axis through the origin.
    width, n = 8.0, 60
    plate = Target(foil(:f, (0, 0, 0), Tuple(-k); width, n))
    profile(U, H, r) = H > 1e-9 ? (erf((U + H) / r) - erf((U - H) / r)) / (4H) :
                       exp(-(U / r)^2) / (r * sqrt(π))
    function density(q, x)
        focus = Vec3(q.aim) + q.defocus * k
        acc = 0.0
        for c in cs
            ni = sqrt(1 + c[1]^2 + c[2]^2)
            d = x - (focus + q.defocus * ((k + c[1] * eθ + c[2] * eφ) / ni - k))   # from the focus of the beam
            s = dot(d, k)
            acc += profile(dot(d, eθ) - s * c[1], abs(s) * h, a) * profile(dot(d, eφ) - s * c[2], abs(s) * h, b)
        end
        return q.power / 4 * acc
    end
    K = 8
    bary = vcat([((i + 1 / 3) / K, (j + 1 / 3) / K) for i in 0:K-1 for j in 0:K-1-i],
                [((i + 2 / 3) / K, (j + 2 / 3) / K) for i in 0:K-2 for j in 0:K-2-i])
    # The front of the plate faces the quad, and the back elements receive no light.
    exact(q) = [plate.elem_side[e] == 1 ?
                sum(plate.tri_area[tr] / K^2 *
                    sum(p -> density(q, plate.tri_v0[tr] + p[1] * plate.tri_e1[tr] + p[2] * plate.tri_e2[tr]), bary)
                    for tr in plate.elem_tris[e]) : 0.0 for e in 1:nelements(plate)]
    off(E, ref) = sum(abs, E .- ref) / P
    # Defocused by 6 mm at the aim point, and focused 6 mm before the plate.
    defocused = remake(q0; aim = (0.0, 0.0, 0.0), defocus = -6.0)
    spread = remake(q0; aim = Tuple(-6.0 * k), defocus = 0.0)
    refs = (exact(defocused), exact(spread))
    @test all(r -> isapprox(sum(r), P; rtol = 1e-6), refs)
    ops = (DepositionOperator(plate, [defocused]), DepositionOperator(plate, [spread]))
    Es = (deposit(ops[1], [defocused]).element, deposit(ops[2], [spread]).element)
    @test length(ops[1].dirs[1]) == 16
    @test all(E -> isapprox(sum(E), P; rtol = 1e-4), Es)
    @test off(Es[1], refs[1]) < 0.01 && off(Es[2], refs[2]) < 0.01                      # 0.004, 0.002
    @test off(raytrace_deposition(plate, [defocused]; nspot = 121, ncone = 400).element, refs[1]) < 0.02 &&
          off(raytrace_deposition(plate, [spread]; nspot = 121, ncone = 400).element, refs[2]) < 0.02
    # The resolved CBET models spread a beam over the cells of a crossing plane by the same
    # f-cone sum (`RayBypass`). On the planes of an entrance hole, 1.9 and 3.5 mm along the
    # quad from its aim point, the cell weights match the closed form, and 11 mm away the
    # 16 directions are within 3%. The moment-matched profile is 0.6% and 35% off.
    function plane_off(aim_z, zL)
        q = remake(q0; aim = (0.0, 0.0, aim_z))
        pts, _ = Briareus._bypass_grid([q], zL, 0.1)
        ref = [density(q, x) for x in pts]
        return sum(abs, Briareus._bypass_weights(Float64, [q], pts, nothing, false)[:, 1] .- ref ./ sum(ref))
    end
    @test plane_off(3.3, 5.05) < 1e-3 && plane_off(3.3, 6.55) < 1e-3 && plane_off(-5.0, 5.05) < 0.03   # 2e-5, 1e-4, 0.020
    # The four beams overlap at the aim point, so the defocused quad has the footprint of
    # one beam of its power defocused at f/20.7 to within the 3° between the beam axes. The
    # round f/7.9 cone spreads the same quad over 2.6 times the width.
    one_beam = Beam("b"; theta = 0, phi = 0, power = P, spot = SuperGaussianSpot(a, b), fnumber = F,
                    aperture = :square, defocus = -6.0)
    square_plate = Target(foil(:f, (0, 0, 0), (0, 0, 1); width, n))
    peak_one = maximum(deposit(DepositionOperator(square_plate, [one_beam]), [one_beam]).element ./ square_plate.elem_area)
    @test isapprox(maximum(Es[1] ./ plate.elem_area), peak_one; rtol = 0.01)
    rq = remake(defocused; aperture = :round)
    @test off(deposit(DepositionOperator(plate, [rq]), [rq]).element, refs[1]) > 0.2

    # The quad deposits as its four facility beams do with the same directions.
    split = nif_beams([defocused]; spot_frame = :quad)
    @test all(m -> m.aperture === :square && m.aim == defocused.aim && m.defocus == defocused.defocus, split)
    @test off(deposit(DepositionOperator(plate, split; ncone = 4), split).element, Es[1]) < 0.005

    # The defocus of a dual quad moves the focus of each beam along its axis. The
    # derivative of a weighted sum of the deposition matches a central difference.
    wts = [sin(3 * c[1]) + cos(2 * c[2]) for c in plate.elem_centroid]
    total(δ) = dot(wts, deposit(ops[1], [remake(defocused; defocus = δ)]).element)
    @test isapprox(ForwardDiff.derivative(total, -6.0), (total(-6.0 + 1e-4) - total(-6.0 - 1e-4)) / 2e-4; rtol = 1e-5)
    Ed = ForwardDiff.value.(deposit(ops[1], [remake(defocused; defocus = ForwardDiff.Dual(-6.0, 1.0))]).element)
    @test (Ed .!= 0) == (Es[1] .!= 0) && isapprox(Ed, Es[1]; rtol = 1e-12)

    # The envelope profile (`intensity`) has the power of the quad. Its second moments add
    # the spread of each beam from best focus and that of the beam axes from the aim point.
    far = remake(q0; aim = Tuple(-4.0 * k), defocus = -6.0)       # the plate is 10 mm past best focus
    us = -4:0.02:4
    I = [intensity(far, u * eθ + v * eφ) for u in us, v in us]
    r2 = sum(I[i, j] * (us[i]^2 + us[j]^2) for i in eachindex(us), j in eachindex(us)) / sum(I)
    @test isapprox(sum(I) * 0.02^2, P; rtol = 1e-6)
    @test isapprox(r2, (a^2 + b^2) / 2 + 2 * 10.0^2 * h^2 / 3 + 4.0^2 * sum(c -> c[1]^2 + c[2]^2, cs) / 4; rtol = 1e-4)
end
