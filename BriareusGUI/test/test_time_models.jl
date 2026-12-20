@testset "Reduced-order models in the drive history" begin
    P = BriareusGUI
    sess = DesignSession(resolution = :coarse)
    tm = sess.time
    layers = scene_layers(sess)
    overlays() = scene_layer(layers, :models)
    section() = Dict(s.label => s for s in plot_data(sess, :rz).left.series)
    static = section()
    sh = P.Presenter(sess)
    setting(k, x) = P.with_presenter(() -> P.br_time_model(k, x), sh)
    use_pulse_shape!(sess; step = 1.0)
    start_history!(sess)
    base = tm.history[]
    @test all(isnothing, base.models) && all(isempty, overlays())
    @test !haskey(session_state(sess)["time"], "models")
    @test_throws ArgumentError Controllers._set_time_models!(tm, (; mass = "0.1"))
    @test_throws ArgumentError Controllers._set_time_models!(tm, (; fill = "NaN"))
    record!(sess)
    setting("cbet", true)
    setting("bubble", true)
    setting("rocket", true)
    setting("multiplier", "0.5")
    @test history_stale(sess) && record!(sess)
    @test undo!(sess) && tm.models[] == Controllers._MODEL_DEFAULTS
    @test redo!(sess) && tm.models[].multiplier == 0.5
    mktempdir() do dir
        path = joinpath(dir, "models.briar.toml")
        save_session(path, sess)
        copy = DesignSession(resolution = :coarse)
        load_session!(copy, path)
        @test copy.time.models[] == tm.models[]
    end
    start_history!(sess)
    h = tm.history[]
    @test h !== base && !history_stale(sess) && time_step(tm) == argmax(h.Tr)
    @test h.Tr != base.Tr && h.history.setup == base.history.setup
    (; cbet, bubble, rocket) = h.models
    @test maximum(cbet.gained) > 0 && maximum(abs, sum(cbet.delta; dims = 1)) < 1e-10
    @test bubble.depth[1] == 0 && 0 < bubble.depth[end] < bubble.radius
    @test bubble.transmission[1] == 1 && bubble.transmission[end] < 1
    @test rocket.radius[1] ≈ 0.9 && 0 < rocket.radius[end] < rocket.radius[1]
    @test iszero(rocket.velocity[1]) && rocket.velocity[end] > 0
    @test all(!isempty, overlays())
    peak = section()
    @test all(key -> haskey(peak, key), ("CBET gain", "CBET loss", "Wall bubble", "Ablation front"))
    @test contains(plot_data(sess, :rz).title, time_label(sess))
    @test first(peak["Wall bubble"].x) in bubble.z
    @test minimum(filter(isfinite, peak["Wall bubble"].y)) ≈ bubble.radius - bubble.depth[time_step(tm)]
    @test maximum(peak["Ablation front"].y) ≈ rocket.radius[time_step(tm)]
    @test all(key -> isequal(peak[key], static[key]), keys(static))
    P.tick!(sh)
    @test sh.shown["timeCBET"] && length(sh.shown["timeReadouts"]) == 3
    set_time_step!(sess, 1)
    @test isempty(overlays().bubble) && first(overlays().rocket.positions)[1] ≈ 0.9f0
    @test !haskey(section(), "Wall bubble") && maximum(section()["Ablation front"].y) ≈ 0.9
    set_time_step!(sess, length(h.time))
    @test !isempty(overlays().bubble) && first(overlays().rocket.positions)[1] ≈ Float32(last(rocket.radius))
    @test all(c -> time_chart(sess, c).cursor == last(h.time), (:cbet, :bubble, :rocket))
    @test time_chart(sess, :rocket).right.series[1].y == rocket.velocity
    @test time_chart(sess, :bubble).right.series[1].y == 100 .* bubble.transmission
    @test length(time_chart(sess, :cbet).left.series) == 4
    mktempdir() do dir
        export_history(sess, dir)
        csv = read(export_plot(sess, :rz, joinpath(dir, "rz.csv")), String)
        @test occursin(time_label(sess), csv) && occursin("Ablation front,left", csv)
        head = readline(joinpath(dir, "history.csv"))
        @test all(s -> occursin(s, head), ("cbet_inner23_delta_TW", "bubble_depth_mm", "rocket_radius_mm"))
    end
    set_time_cursor!(sess, NaN)
    @test all(isempty, overlays())
    @test isequal(section(), static)
    set_time_step!(sess, 3)
    setting("bubble", false)
    P.tick!(sh)
    @test history_stale(sess) && all(isempty, overlays()) && isempty(sh.shown["timeReadouts"])
    @test isequal(section(), static)
    setting("rocket", false)
    start_history!(sess)
    # Turning off absorption preserves the exchange at the earlier CBET stage.
    @test tm.history[].models.cbet.delta == cbet.delta && tm.history[].Tr != h.Tr
    @test !isempty(overlays().cbet) && isempty(overlays().bubble) && isempty(overlays().rocket)
    setting("cbet", false)
    setting("rocket", true)
    start_history!(sess)
    @test tm.history[].Tr == base.Tr && tm.chart[] === :rocket
    @test isempty(overlays().cbet) && isempty(overlays().bubble) && !isempty(overlays().rocket)
    # A thin ablator burns through before the pulse ends. There is no trajectory
    # to draw after that time, and the chart has a gap.
    setting("mass", "0.23")
    start_history!(sess)
    set_time_step!(sess, length(h.time))
    @test tm.history[].models.rocket.stop < last(h.time) && isempty(overlays().rocket)
    @test !haskey(section(), "Ablation front")
    @test last(plot_payload(sess, :time_chart; chart = :rocket)["left"]["series"][1]["y"]) === nothing
    setting("rocket", false)
    setting("bubble", true)
    start_history!(sess)
    @test tm.chart[] === :bubble && !isempty(overlays().bubble)
    # Before launch, the wall bubble has no effect on the drive.
    @test tm.history[].Tr[1] == base.Tr[1] && tm.history[].Tr[end] != base.Tr[end]
    table = Dict(g => PulseShape([0.0, 1.0, 2.0], [0.0, g === :outer50 ? 0.0 : 1.0, 0.0])
                 for g in unique(b.group for b in sess.beams.beams[]))
    src = Controllers._table_pulses(table, :group, "cones")
    beams = sess.beams.beams[]
    enabled = copy(sess.beams.enabled[])
    enabled[findfirst(b -> b.group === :outer44, beams)] = false
    picket = Controllers._bubble_picket(src, beams, enabled)
    @test picket.turn_on == 1.0
    @test all(picket.picket[b.name] == (on && b.group !== :outer50) for (b, on) in zip(beams, enabled))
    @test new_target!(sess, :foil) && tm.models[] == Controllers._MODEL_DEFAULTS
    use_pulse_shape!(sess; step = 1.0)
    setting("rocket", true)
    start_history!(sess)
    @test tm.history[] === nothing && occursin("spherical observed capsule", tm.status[])
end
