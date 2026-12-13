# Surface and optically thin volume sources in a convex hollow cylinder.
# julia --project=. -t 8 dev/hohlraum/emission.jl
module EmissionComparison

using Briareus, LinearAlgebra, Printf, Test

# A synthetic cylinder in mm, open at both ends. All cases emit 1 TW in total.
const R, L, hole = 2.0, 6.0, 1.2
const center_z, halfwidth = 1.5, 0.5
const inner, outer = 0.55R, 0.90R
const angles = (16, 20, 42)

function cavity(n, rc = 0.0)
    t = hohlraum(; radius = R, length = L, leh_radius = hole, capsule_radius = rc,
                  nphi = 2n, nz = n, nr_cap = n ÷ 6, nr_leh = n ÷ 6,
                  capsule_h = rc == 0 ? nothing : 4rc/n,
                  wall = gold(; albedo = 0.8, conversion = 1.0))
    return RadiationModel(t)
end

# Pair of uniform bands. Multiples of six axial cells resolve the edges exactly.
function bands(t)
    P = zeros(nelements(t))
    for e in elements(t, :wall)
        abs(abs(t.elem_centroid[e][3]) - center_z) < halfwidth && (P[e] = t.elem_area[e])
    end
    return P / sum(P)
end

# Uniform emissivity in two interior annuli with the same axial extent as the
# surface bands. Midpoints in r² give equal volumes. Offset each azimuthal grid
# to reduce repeated alignments with the edge of the projected aperture.
function annuli(n)
    points = Vec3[]
    for s in (-1, 1), i in 1:n, j in 1:2n, k in 0:8n-1
        r = sqrt(inner^2 + (outer^2-inner^2)*(i-0.5)/n)
        φ = 2π*(k + mod((i + n*j)*sqrt(2), 1))/(8n)
        push!(points, Vec3(r*cos(φ), r*sin(φ), s*(center_z + halfwidth*((j-0.5)/n - 1))))
    end
    return points
end

# Independent continuous-cylinder check. At each height the top aperture
# projects onto the source plane as a displaced disk.
function overlap(a, b, d)
    d >= a+b && return 0.0
    d <= abs(a-b) && return π*min(a,b)^2
    segment(r, x) = r^2 * acos(clamp(x/r, -1, 1)) - x*sqrt(max(0, r^2-x^2))
    x = (a^2-b^2+d^2)/(2d)
    return segment(a, x) + segment(b, d-x)
end

function projected_fraction(θ, aperture; slices = 4096)
    area = 0.0
    for s in (-1, 1), j in 1:slices
        z = s*(center_z + halfwidth*((2j-1)/slices - 1))
        d = (L/2 - z)*tand(θ)
        area += overlap(outer, aperture, d) - overlap(inner, aperture, d)
    end
    return area / (2slices * π * (outer^2-inner^2))
end

# Each source element radiates isotropically. The vacuum cylinder is convex, so
# every face is visible. An internal capsule would invalidate this integral.
function incident(t, points)
    isempty(points) && throw(ArgumentError("empty source"))
    all(c -> c.name in (:wall, :cap_top, :cap_bottom, :leh_top, :leh_bottom), t.components) ||
        throw(ArgumentError("the cavity must be empty"))
    H = zeros(nelements(t))
    Threads.@threads for e in eachindex(H)
        H[e] = sum(p -> solid_angle(t, e, p), points) / (4π * length(points) * t.elem_area[e])
    end
    isapprox(dot(H, t.elem_area), 1.0; atol = 1e-10) || error("first flight does not close")
    return H
end

# H = Hvol + F*B, B = S + α*H. The aperture elements absorb in the
# radiosity equations and count as escape in the budget.
function mixed(m, wall, Hvol, fraction)
    0 <= fraction <= 1 || throw(ArgumentError("invalid volume fraction"))
    area = m.target.elem_area
    α = wall.albedo
    direct = fraction * Hvol
    rhs = (1 - fraction) * wall.source + α .* direct
    B = Briareus._radiosity_lu(m, α) \ rhs
    H = direct + m.F * B
    holes = elements(m.target, :leh_top, :leh_bottom)
    escaped = dot(area[holes], H[holes])
    sinks = dot(area, (1 .- α) .* H)
    return (; B, H, escaped, sinks, fraction)
end

# Radiant intensity in TW/sr. The footprint integrates wall radiance only.
# A ray from an interior emitter contributes directly if it misses all opaque faces.
direct_fraction(t, view, points) =
    count(p -> !Briareus.any_hit(t.bvh, p, view.direction), points) / length(points)

function brightness(t, view, state, points)
    Iwall = Briareus._los_intensity(Briareus._footprint(view, t), state.B, zeros(nelements(t)))
    Ivol = state.fraction * direct_fraction(t, view, points) / (4π)
    return Iwall + Ivol
end

function run_geometry(n, orders; pixels = 384)
    m = cavity(n)
    t = m.target
    wall = solve(m, bands(t))
    views = [DanteView(θ, 0; through = :leh_top, pixels) for θ in angles]
    # The centered point sees two disks. Bound the polygonal approximation
    # between their inscribed and circumscribed disks.
    H0 = incident(t, [zero(Vec3)])
    holes = elements(t, :leh_top, :leh_bottom)
    cone(r) = 1 - L/2 / hypot(L/2, r)
    @test cone(hole*cospi(1/(2n))) - 1e-12 <= dot(t.elem_area[holes], H0[holes]) <= cone(hole) + 1e-12
    for order in orders
        points = annuli(order)
        Hvol = incident(t, points)
        pure = mixed(m, wall, Hvol, 1.0)
        @test dot(Hvol, t.elem_area) ≈ 1.0 atol = 1e-11
        if order >= 12
            for (θ, v) in zip(angles, views)
                # The aperture polygon lies between its inscribed and circumscribed disks.
                lo = projected_fraction(θ, hole*cospi(1/(2n)))
                hi = projected_fraction(θ, hole)
                @test lo - 0.001 <= direct_fraction(t, v, points) <= hi + 0.001
            end
        end
        for f in (0.0, 0.5, 1.0)
            state = mixed(m, wall, Hvol, f)
            @test state.sinks ≈ 1.0 atol = 1e-8
            @test state.H ≈ (1-f)*wall.H + f*pure.H
            @test minimum(state.H) >= 0
            I = [brightness(t, v, state, points) for v in views]
            if f == 0
                @test I ≈ [dante(v, wall).intensity for v in views]
            end
            @printf("%d,%d,%.1f,%.6f,%.6f,%.6f,%.6f\n", n, order, f, state.escaped,
                    I[1], I[2], I[3])
        end
        flush(stdout)
    end
end

function study()
    @testset "Surface and volume emission" begin
        println("nz,order,volume_fraction,escaped_TW,I16_TW_sr,I20_TW_sr,I42_TW_sr")
        run_geometry(12, (4, 8))
        run_geometry(18, (8, 12))
        run_geometry(24, (12,); pixels = 768)
    end
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
