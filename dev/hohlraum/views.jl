# Idealized incident flux on a sphere. The angular radius is a sensitivity
# variable, not a detector specification. Run with julia --project=. -t 8 dev/hohlraum/views.jl
module ViewComparison

using Briareus, LinearAlgebra, Test, Printf
include("emission.jl")
using .EmissionComparison: cavity, bands

function infer(pole, equator)
    pole >= 0 && equator >= 0 && pole + equator > 0 ||
        throw(ArgumentError("the two fluxes must be nonnegative with a positive sum"))
    return 2(pole - equator)/(pole + 2equator)
end

# Average a Legendre polynomial over a circular patch around the pole.
# The spherical addition theorem multiplies this factor by P_l(cos θ)
# for a patch centered at polar angle θ.
function cap_factor(l, δ)
    c = cosd(δ)
    (l == 0 || c == 1) && return 1.0
    return (legendre(l-1, c) - legendre(l+1, c)) / ((2l+1)*(1-c))
end

function sampled(moments, δ)
    0 <= δ <= 90 || throw(ArgumentError("patch radius must lie in [0,90] degrees"))
    pole = equator = 0.0
    for l in 0:2:length(moments)-1
        x = moments[l+1] * cap_factor(l, δ)
        pole += x
        equator += x * legendre(l, 0.0)
    end
    return infer(pole, equator)
end

# Direct check using subfacets, without reconstructing the Legendre series.
# Pair opposite polar views and average equatorial views over azimuth.
function patches(t, es, H, δ; level = 3)
    c = cosd(δ)
    p = q = wp = wq = 0.0
    for e in es, (ω, u) in Briareus._facet_samples(t, e, zero(Vec3), level)
        if abs(u[3]) >= c
            p += ω*H[e]
            wp += ω
        end
        # Fraction of equatorial patch centers for which the point lies in the patch.
        r = hypot(u[1], u[2])
        if r > c
            w = ω * acos(c/r) / π
            q += w*H[e]
            wq += w
        end
    end
    return infer(p/wp, q/wq)
end

function study()
    @testset "Two-view inference" begin
        @test_throws ArgumentError infer(0, 0)
        @test sampled([1, 0, 0.12], 0) ≈ 0.12
        @test abs(sampled([1, 0, 0.12], 90)) < 1e-14
        @test cap_factor(2, 30) ≈ cosd(30)*(1 + cosd(30))/2
        @test all(isapprox(sampled([1,0,p,0,q], 0), (p + 5q/12)/(1 + 7q/12); atol = 1e-14)
                  for p in (-0.1, 0.0, 0.1), q in (-0.01, 0.0, 0.01))
        println("nz,P2,P4,two_l4,two_l16,cap15_l16,cap15_direct,cap15_finer")
        for n in (12, 18, 24)
            m = cavity(n, 0.6)
            t = m.target
            @test_throws ArgumentError EmissionComparison.incident(t, [zero(Vec3)])
            H = solve(m, bands(t)).H
            es = elements(t, :capsule)
            a = legendre_moments(H, t, es; lmax = 16)
            fine = patches(t, es, H, 15; level = 4)
            direct = patches(t, es, H, 15)
            # The two subfacet resolutions should agree within 0.01 percentage points.
            @test abs(direct - fine) < 1e-4
            @test abs(sampled(a, 15) - fine) < 1e-3
            @printf("%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f\n", n, a[3]/a[1],
                    a[5]/a[1], sampled(a[1:5], 0), sampled(a, 0), sampled(a, 15), direct, fine)
        end
    end
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
