# Compare thermal memory under prescribed incident temperature (heV), time (ns),
# and net wall energy (MJ/cm²). Run from the repository root with
# julia --project=. -t 8 dev/hohlraum/wall.jl
module WallComparison

using Test
include(joinpath(@__DIR__, "../../examples/late_time_wall.jl"))

# Integrate boundary flux on the actual hydro steps. End a step exactly at each
# requested time so that a short window never includes a neighboring interval.
function reference(T, times)
    w = Wall()
    t = E = 0.0
    return map(times) do stop
        while stop - t > 1e-12
            dt = min(0.002, hydro_dt(w), stop - t)
            hydro!(w, dt)
            E += dt * rad!(w, T(t + dt), dt)
            t += dt
        end
        E
    end
end

# Infer a common constant-drive law E = K T^a t^b for all three closures.
function calibrate()
    e31, e32 = reference(t -> 3.0, (1.0, 2.0))
    e22 = only(reference(t -> 2.0, (2.0,)))
    b = log2(e32 / e31)
    a = log(e32 / e22) / log(1.5)
    return (; K = e32 / (3^a * 2^b), a, b)
end

# A trial energy law using the HeatFront history integral. The entire heated
# mass responds to the current surface temperature. No delay or release fit.
function front_energy(T, times, fit, front = HeatFront())
    (; K, a, b) = fit
    g = front.temperature_exponent / front.time_exponent
    a > g*b || throw(ArgumentError("the trial law needs a positive temperature exponent"))
    I = 0.0
    last = 0.0
    rate = T(0.0)^g
    return map(times) do t
        temp = T(t)
        next = temp^g
        I += (t - last) * (rate + next) / 2
        last, rate = t, next
        K * temp^(a - g*b) * I^b
    end
end

# Superpose the constant-temperature step response on the entire history.
# Integrate the kernel exactly on each interval using midpoint temperature.
function memory_energy(T, times, stop, fit)
    (; K, a, b) = fit
    last = E = 0.0
    for t in times
        t > stop && break
        E += K * T((t+last)/2)^a * ((stop - last)^b - (stop - t)^b)
        last = t
    end
    last == stop || throw(ArgumentError("stop must be a grid point"))
    return E
end

function current_flux(T, times, fit)
    (; K, a, b) = fit
    c = Closure(WallLossAlbedo(; coefficient = b*K/σ1, temperature_exponent = a-4,
                               time_exponent = b-1, range = (-Inf, 1.0), t0 = 1e-6))
    return map(times) do t
        h = history(c, t)
        F = flux(c, h, 100T(t))
        advance!(c, h, t, 100T(t))
        F
    end
end

function compare(T, times, start, fit)
    i = findfirst(==(start), times)
    energy = front_energy(T, times, fit)
    F = current_flux(T, times, fit)
    memory(t) = memory_energy(T, times, t, fit)
    return (current = ∫(times[i:end], F[i:end]), front = energy[end] - energy[i],
            memory = memory(times[end]) - memory(start))
end

function study()
    fit = calibrate()
    @show fit
    @testset "Thermal history" begin
        grid = 0.025:0.025:4.0
        @test front_energy(t -> 2.0, grid, fit) ≈ fit.K * 2^fit.a .* grid.^fit.b
        @test all(isfinite, current_flux(t -> 2.0, grid, fit))
        @test memory_energy(t -> 2.0, grid, 4.0, fit) ≈ fit.K * 2^fit.a * 4^fit.b
        @test memory_energy(t -> t < 1 ? 1.0 : 0.0, grid, 4.0, fit) ≈ fit.K * (4^fit.b - 3^fit.b)
        println("case,reference,current_50ps,front_50ps,memory_50ps,current_25ps,front_25ps,memory_25ps")
        for (label, drop, fall, reheat) in (("flat", 0.0, 1.0, false),
                                            ("mild", 0.1, 0.5, false),
                                            ("moderate", 0.3, 1.0, false),
                                            ("large", 0.5, 0.5, false),
                                            ("reheat", 0.3, 0.5, true))
            # The first three cooling profiles reproduce the reference example.
            T(t) = 1 + 2clamp(t - 4, 0, 1) - 3drop * (clamp((t - 8)/fall, 0, 1) -
                   (reheat ? clamp((t - 9)/0.5, 0, 1) : 0))
            initial, final = reference(T, (8.0, 9.5))
            coarse = compare(T, 0.05:0.05:9.5, 8.0, fit)
            fine = compare(T, 0.025:0.025:9.5, 8.0, fit)
            @test all(isfinite, (initial, final, coarse..., fine...))
            @printf("%s,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f\n", label, final-initial,
                    coarse.current, coarse.front, coarse.memory, fine.current, fine.front, fine.memory)
            flush(stdout)
        end
    end
end

abspath(PROGRAM_FILE) == (@__FILE__) && study()
end
