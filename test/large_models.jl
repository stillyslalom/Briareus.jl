# Large radiation models: iterative (factorization-free) solves, forced on at small N
# against the direct path on the same dense view factors.

@testset "block GMRES" begin
    rng = Xoshiro(3)
    n = 120
    M = I + 0.3 .* rand(rng, n, n) ./ n
    B = rand(rng, n, 5)
    B[:, 3] .= 0                                   # a zero column stays zero
    op!(Y, X) = mul!(Y, M, X)
    X = Briareus._gmres_block(op!, B, zero(B))
    @test norm(M * X - B) <= 1e-12 * norm(B) && iszero(X[:, 3])
    @test Briareus._gmres_block(op!, B, zero(B); maxiter = 1) === nothing
    # A warm start at the solution takes zero iterations.
    Briareus._reset_solve_stats!()
    @test Briareus._gmres_block(op!, B, X) == X && Briareus._SOLVE_STATS.iterations[] == 0
end

@testset "large radiation models (forced on)" begin
    wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8)
    t = hohlraum(; nz = 10, nphi = 16, capsule_ntheta = 8, capsule_nphi = 12, wall)
    q = [remake(b; aim = (0.0, 0.0, sign(b.port[3]) * 4.0)) for b in nif_quads()]
    op = DepositionOperator(t, q)
    dep = deposit(op, q)
    N = nelements(t)
    cap = elements(t, :capsule)
    rel(x, y) = maximum(abs.(x .- y)) / maximum(abs.(y))

    m =RadiationModel(t; storage = Float64)                # small, so the solver is LU
    @test m.F isa Matrix{Float64} && !m.iterative
    mi = RadiationModel(t; storage = Float64, solver = :iterative)
    @test mi.F isa Matrix{Float64} && mi.iterative && mi.F == m.F
    @test sprint(show, m) == "RadiationModel($N elements)" &&
          sprint(show, mi) == "RadiationModel($N elements, iterative)"
    # the automatic solver above the threshold, whatever the storage
    old = Briareus.LARGE_MODEL[]
    try
        Briareus.LARGE_MODEL[] = N - 1
        ma = RadiationModel(t)
        @test ma.F isa HMatrix && ma.iterative
        @test RadiationModel(t, m.F).iterative && RadiationModel(t; storage = Float64).iterative
        @test !RadiationModel(t; storage = Float64, solver = :direct).iterative
    finally
        Briareus.LARGE_MODEL[] = old
    end
    # A given matrix is not copied, and a matrix of another type is converted to Float64.
    @test RadiationModel(t; F = m.F, closed = false).F === m.F
    @test RadiationModel(t; F = Float32.(m.F), closed = false).F isa Matrix{Float64}
    @test_throws ArgumentError RadiationModel(t; storage = Float32)
    @test_throws ArgumentError RadiationModel(t, m.F; solver = :lu)

    # The solves iterate a temperature-dependent albedo on each model.
    s = solve(m, dep; time = 2.0)
    si = solve(mi, dep; time = 2.0)
    @test maximum(abs.(si.albedo .- s.albedo)) <= 1e-12
    @test rel(si.B, s.B) <= 1e-10 && rel(si.H, s.H) <= 1e-10
    @test si.B ≈ si.source .+ si.albedo .* si.H rtol = 1e-11    # the GMRES residual
    @test isempty(mi.cache.keys)                                   # no factorizations
    eb, ebi = energy_balance(s), energy_balance(si)
    @test abs(ebi.lost) < 1e-9 * ebi.source && ebi.source == eb.source
    # warm start from a guess
    g = solve(mi, dep; time = 1.0)
    @test rel(solve(mi, 1.3 .* dep.element; time = 2.0, guess = g).H,
              solve(m, 1.3 .* dep.element; time = 2.0, guess = solve(m, dep; time = 1.0)).H) <= 1e-9

    # flux response, contracted and full
    α = albedos(t, 2.0)
    W = legendre_weights(t, cap; lmax = 4)
    R = flux_response(m, cap; time = 2.0, weights = W)
    @test rel(flux_response(mi, cap; time = 2.0, weights = W), R) <= 1e-10
    @test rel(flux_response(mi, cap; albedo = α), flux_response(m, cap; albedo = α)) <= 1e-10

    # Derivatives pass through the iterative solve, with dual sources carrying the value
    # and partials as columns.
    f(mod) = p -> sum(solve(mod, p .* dep.element; albedo = α).H[cap])
    p0 = ones(N)
    @test rel(ForwardDiff.gradient(f(mi), p0), ForwardDiff.gradient(f(m), p0)) <= 1e-9
    @test_throws ArgumentError Briareus._iterative_radiosity(mi, α, big.(dep.element), nothing)

    # drive history and a scenario on the large path
    times = range(1.0, 3.0; length = 4)
    h = drive_history(m, op, τ -> q, times)
    hi = drive_history(mi, op, τ -> q, times)
    @test rel(hi.moments, h.moments) <= 1e-9 && rel(hi.Tr, h.Tr) <= 1e-9
    sc = Scenario(t, q; observe = :capsule, model = m, albedo = :reference)
    sci = Scenario(t, q; observe = :capsule, model = mi, albedo = :reference)
    @test sci.model === mi
    @test_throws ArgumentError Scenario(hohlraum(nz = 6, nphi = 8), q; observe = :capsule, model = m)
    x0 = initial_parameters(sc.param)
    obj = symmetry_objective(; modes = (2 => 1.0, 4 => 1.0))
    gr = ForwardDiff.gradient(x -> obj(evaluate(sc, x)), x0)
    @test rel(ForwardDiff.gradient(x -> obj(evaluate(sci, x)), x0), gr) <= 1e-8
    e, ei = evaluate(sc, x0), evaluate(sci, x0)
    @test rel(ei.flux, e.flux) <= 1e-9                            # one solve; the response is not used
    @test getfield(sci, :_response).R === nothing
    @test rel(flux_moments(ei), flux_moments(e)) <= 1e-9

    # multigroup radiosity
    sp = spectral_solve(s; edges = [0, 1000, 2000, Inf])
    spi = spectral_solve(si; edges = [0, 1000, 2000, Inf])
    @test rel(spi.H, sp.H) <= 1e-9

    # The interpolation between equal keyframes returns the same dense view factors.
    Fi = Briareus._interpolate_exchange(m.F, m.F, t.elem_area, t.elem_area, t.elem_area, 0.25)
    @test Fi isa Matrix{Float64}
    @test Fi ≈ m.F rtol = 1e-14
end
