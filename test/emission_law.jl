# The angular distribution of the converted x-rays (`Material(; emission_exponent)`), checked
# against a quadrature of a ring source, the Monte Carlo, and the energy balance.

# P0 and P2 of the flux on a sphere of radius a from a ring of unit power at the height z on a
# wall of radius R, whose power per steradian is proportional to cos(θ)^β.
function _ring_moments(z, R, a, β; n = 400, m = 180)
    F0 = F2 = 0.0
    for i in 1:n, j in 1:m
        μ, φ = -1 + (2i - 1) / n, 2π * (j - 0.5) / m
        normal = Vec3(sqrt(1 - μ^2) * cos(φ), sqrt(1 - μ^2) * sin(φ), μ)
        d = Vec3(R, 0.0, z) - a * normal
        l = norm(d)
        c = dot(d, normal) / l
        c > 0 || continue
        f = c / l^2 * (d[1] / l)^β * (β + 1) / 2π / (n * m)
        F0 += f
        F2 += 5 * f * (3μ^2 - 1) / 2
    end
    return F0, F2
end

@testset "angular distribution of the converted x-rays" begin
    @test gold().emission_exponent == 1.0
    @test_throws ArgumentError Material(:x; emission_exponent = -0.1)
    @test_throws ArgumentError Material(:x; emission_exponent = Inf)

    geom = (length = 9.4, radius = 2.7, leh_radius = 1.7, capsule_radius = 0.9, h = 0.55, capsule_h = 0.3)
    target(β; albedo = 0.8, αc = 0.3) = hohlraum(; geom..., wall = gold(; albedo, emission_exponent = β),
                                                 capsule = ablator(albedo = αc))
    t1 = target(1.0)
    model = RadiationModel(t1)
    remodel(t) = RadiationModel(t, model.F)
    cap, wall = elements(t1, :capsule), elements(t1, :wall)
    W = legendre_weights(t1, cap; lmax = 2)
    # one ring of wall elements near z = 3 mm, on both sides of the equator
    z0 = argmin(z -> abs(z - 3.0), [abs(t1.elem_centroid[e][3]) for e in wall])
    lit = [e for e in wall if isapprox(abs(t1.elem_centroid[e][3]), z0; atol = 1e-6) &&
                              hypot(t1.elem_centroid[e][1], t1.elem_centroid[e][2]) > 2.5]
    P = zeros(nelements(t1))
    P[lit] .= t1.elem_area[lit] ./ sum(t1.elem_area[lit])

    @testset "direct flux of a ring" begin
        # The walls and the capsule are black, so only the first flight reaches the capsule. The
        # elements of the capsule average over 0.3 mm, which reduces P2 by 3–4% for every
        # exponent, and the moments are therefore relative to those of Lambertian emission.
        moments(β) = (m = W * solve(remodel(target(β; albedo = 0.0, αc = 0.0)), P).H[cap]; (m[1], m[3]))
        m1, F1 = moments(1.0), 0.9 .* _ring_moments(z0, 2.7, 0.9, 1.0)
        @test m1[1] ≈ F1[1] rtol = 0.01
        for β in (0.0, 0.5, 2.0)
            m, F = moments(β), 0.9 .* _ring_moments(z0, 2.7, 0.9, β)
            @test all(isapprox.(m ./ m1, F ./ F1; rtol = 0.006))
        end
    end

    @testset "energy, response, and derivatives" begin
        t = target(0.3)
        m = remodel(t)
        sol = solve(m, P)
        A = t.elem_area
        # The redirected flux adds no power, and the balance of the radiosity remains closed.
        G = sol.H .- m.F * sol.B
        @test maximum(abs, G[cap]) > 0.01 * maximum(sol.H[cap])
        @test abs(sum(G .* A)) < 1e-6 * sum(sol.source .* A)
        @test sol.B ≈ sol.source .+ sol.albedo .* sol.H
        bal = energy_balance(sol)
        @test sum(values(bal.absorbed)) + sum(values(bal.escaped)) ≈ bal.source rtol = 1e-3
        # the adjoint response, in full and for moments, and both solvers
        @test flux_response(m, cap) * P ≈ sol.H[cap] rtol = 1e-9
        @test flux_response(m, cap; weights = W) * P ≈ W * sol.H[cap] rtol = 1e-9
        mi = RadiationModel(t, model.F; solver = :iterative)
        @test solve(mi, P).H ≈ sol.H rtol = 1e-8
        @test flux_response(mi, cap; weights = W) * P ≈ W * sol.H[cap] rtol = 1e-8
        # The flux is linear in the power, so its derivative is the flux itself.
        @test ForwardDiff.derivative(s -> sum(solve(m, s .* P).H[cap]), 1.0) ≈ sum(sol.H[cap]) rtol = 1e-9
        # The groups of a spectral solve add up to the gray flux.
        s2 = spectral_solve(sol; edges = [0.0, 800.0, Inf], thermalize = true)
        @test vec(sum(s2.H; dims = 2)) ≈ sol.H rtol = 1e-6
        s3 = spectral_solve(sol; edges = [0.0, 800.0, Inf], thermalize = true, albedo = Dict(:wall => [nothing, 0.2]))
        @test vec(sum(s3.H; dims = 2)) ≈ sol.H rtol = 1e-6
        # Without thermalization, each group is a radiosity system of its albedo.
        s4 = spectral_solve(sol; edges = [0.0, 800.0, Inf], albedo = Dict(:wall => [nothing, 0.2]))
        @test s4.B ≈ s4.source .+ s4.albedo .* s4.H rtol = 1e-6
        # A Lambertian model has no operator, and its flux is the product with F.
        @test Briareus._emission_law(model) === nothing
        @test solve(model, P).H ≈ model.F * solve(model, P).B rtol = 1e-12
        # The dense operator is refused for models that are too large to factor.
        limit = Briareus.LARGE_MODEL[]
        Briareus.LARGE_MODEL[] = nelements(t) - 1
        try
            @test_throws ArgumentError solve(remodel(t), P)
        finally
            Briareus.LARGE_MODEL[] = limit
        end
        # The product with the operator is inferred for the number types of the optimizer.
        law = Briareus._emission_law(m)
        @test (@inferred Briareus._redirected(law, sol.source)) ≈ G rtol = 1e-9
        duals = ForwardDiff.Dual{:tag}.(sol.source, 2 .* sol.source)
        @test ForwardDiff.partials.((@inferred Briareus._redirected(law, duals)), 1) ≈ 2 .* G rtol = 1e-9
    end

    @testset "Monte Carlo" begin
        # The paths evaluate the law at their angles, on every surface and at every point of the
        # elements, without the angles between centroids.
        flat(t) = Target([Component(c.name, c.mesh, c.material; kind = c.kind, two_sided = c.two_sided)
                          for c in t.components]; closed = t.closed)
        F = RadiationModel(flat(t1)).F         # the paths intersect flat facets
        change = map((1.0, 0.3)) do β
            t = flat(target(β))
            sol = W * solve(RadiationModel(t; F), P).H[cap]
            _, batch = montecarlo_incident(t, P, cap; paths = 16_000)
            mc = batch * W'
            (; sol, mc = vec(sum(mc; dims = 1)) ./ size(mc, 1))
        end
        (a, b) = change
        dp0 = b.sol[1] / a.sol[1], b.mc[1] / a.mc[1]
        dp2 = b.sol[3] / b.sol[1] - a.sol[3] / a.sol[1], b.mc[3] / b.mc[1] - a.mc[3] / a.mc[1]
        # With 120,000 paths, the ratios of P0 are 0.9723 and 0.9714 ± 0.0004, and the changes of
        # P2/P0 are -0.0468 and -0.0461 ± 0.0009. The sampling errors here are 0.001 and 0.0025.
        @test abs(dp0[1] - dp0[2]) < 0.005
        @test abs(dp2[1] - dp2[2]) < 0.01
        @test dp2[2] < -0.03
    end
end
