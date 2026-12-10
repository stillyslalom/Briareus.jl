# This file tests the time panel's data without GL:
#
# - plotted pulses
# - drive history and the fields stored per step
# - time cursor and its step
# - staleness
# - background job
# - retune power histories

@testset "time panel: pulses and charts (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    tm = sess.time
    for c in TIME_CHARTS
        ch = time_chart(sess, c)
        @test !isempty(ch.empty) && isempty(ch.left.series) && isnan(ch.cursor)
    end
    @test_throws ArgumentError time_chart(sess, :nope)
    start_history!(sess)                                       # nothing to fire yet
    @test occursin("Load a pulse table", tm.status[]) && tm.history[] === nothing

    beams = sess.beams.beams[]
    pul = cone_fraction_pulses(beams, [0.0, 1.0, 2.0, 3.0, 4.0], [0.0, 100.0, 200.0, 300.0, 0.0],
                               [0.3, 0.3, 0.28, 0.25, 0.25])
    dir = mktempdir()
    table = write_pulse_table(joinpath(dir, "pulses.csv"), pul)
    load_pulses!(sess, table)
    @test tm.pulses[].by === :group && tm.chart[] === :pulses
    # In the pulses chart the power of each group is the sum over its enabled beams.
    ch = time_chart(sess)
    @test ch.left.label == "Laser power (TW)" && ch.xlabel == "t (ns)" && isempty(ch.empty)
    groups = unique(sess.beams.cluster[])
    @test [s.label for s in ch.left.series] == [String.(groups); "total"]
    @test ch.left.series[end].style === :dash
    @test [r.label for r in ch.legend] == [s.label for s in ch.left.series]
    cc = cluster_colors(sess.beams)
    for (g, s) in zip(groups, ch.left.series)
        n = count(b -> b.group === g, beams)
        @test s.x == [0.0, 1.0, 2.0, 3.0, 4.0]
        @test s.y ≈ [n * pul[g](τ) for τ in s.x]
        @test s.color == cc[g]                                  # the model tree's swatch
    end
    @test ch.left.series[end].y ≈ sum(s.y for s in ch.left.series[1:end-1])
    # a disabled beam leaves its group's power
    g1 = groups[1]
    i = findfirst(b -> b.group === g1, beams)
    en = copy(sess.beams.enabled[]); en[i] = false; sess.beams.enabled[] = en
    s1 = time_chart(sess).left.series[1]
    @test s1.y ≈ [(count(b -> b.group === g1, beams) - 1) * pul[g1](τ) for τ in s1.x]
    en[i] = true; sess.beams.enabled[] = en
    # a table whose columns are not the beams' groups, quads or names
    bad = write_pulse_table(joinpath(dir, "bad.csv"), Dict(:x => PulseShape([0.0, 1.0], [1.0, 1.0])))
    @test_throws ArgumentError load_pulses!(sess, bad)
end

@testset "time panel: pulses in sessions and undo (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    tm = sess.time
    record!(sess)
    beams = sess.beams.beams[]
    pul = cone_fraction_pulses(beams, [0.0, 1.0, 2.5, 4.0], [0.0, 100.0 / 3, 300.0, 0.0],
                               [0.3, 0.3, 0.28, 0.25])
    dir = mktempdir()
    csv = write_pulse_table(joinpath(dir, "pulses.csv"), pul)
    load_pulses!(sess, csv)
    loaded = tm.pulses[]
    # The session saves the data of the table instead of its path. It opens with the CSV
    # file gone, and its pulses are unchanged.
    for f in (joinpath(dir, "p.briar.toml"), joinpath(dir, "p.briar"))
        save_session(f, sess)
    end
    rm(csv)
    for f in (joinpath(dir, "p.briar.toml"), joinpath(dir, "p.briar"))
        s2 = DesignSession(resolution = :coarse)
        load_session!(s2, f)
        p = s2.time.pulses[]
        @test p.kind === :table && p.by === loaded.by && p.label == "pulses.csv" && p.times == loaded.times
        @test p.table == loaded.table                             # PulseShape equality: times and powers
        @test session_state(s2) == session_state(sess)
    end
    # Loading pulses is an edit, so undo returns to no pulses and redo to the table.
    @test record!(sess)
    @test undo!(sess) && tm.pulses[] === nothing
    @test redo!(sess) && tm.pulses[].table == loaded.table
    # The step of the pulse shape round-trips.
    use_pulse_shape!(sess; step = 0.5)
    record!(sess)
    f = joinpath(dir, "shape.briar.toml")
    save_session(f, sess)
    s3 = DesignSession(resolution = :coarse)
    load_session!(s3, f)
    @test s3.time.pulses[].kind === :shape && s3.time.pulses[].times == tm.pulses[].times &&
          s3.time.pulses[].shape == tm.pulses[].shape
    @test undo!(sess) && tm.pulses[].kind === :table
end

@testset "time panel: drive history and the time cursor (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    tm = sess.time
    use_pulse_shape!(sess; step = 1.0)
    @test tm.pulses[].kind === :shape && tm.pulses[].times == collect(0.0:1.0:9.0)
    @test time_step(tm) === nothing
    # Without a drive yet, the drive is computed first (inline in this test) and then the
    # history.
    start_history!(sess)
    @test sess.drive.result[] !== nothing && !tm.queued[] && !tm.running[]
    h = tm.history[]
    @test h isa DriveHistory && tm.chart[] === :drive && startswith(tm.status[], "$(length(h.time)) steps")
    @test tm.progress[] == (length(h.time), length(h.time))
    shape = tm.pulses[].shape
    @test h.time == filter(τ -> shape(τ) > 0, 0.0:1.0:9.0)
    @test all(M -> size(M) == (nelements(sess.drive.scenario[].target), length(h.time)), values(h.fields))
    @test Set(keys(h.fields)) == Set(DRIVE_FIELDS)

    # For the independent check, the albedo of gold is constant, so each step is the
    # drive at the powers of the table scaled by the pulse shape at that time.
    res = sess.drive.result[]
    for (k, τ) in enumerate(h.time)
        f = shape(τ)
        @test h.fields[:incident][:, k] ≈ f .* to_Wcm2.(res.solution.H) rtol = 1e-4
        @test h.Tr[k] ≈ radiation_temperature(f * res.mean_flux) rtol = 1e-4
        @test h.legendre[2, k] ≈ res.modes[2].legendre atol = 1e-6
    end
    lf = element_values(res, :laser)
    @test all(isnan.(h.fields[:laser][:, 1]) .== isnan.(lf))
    d1 = only(h.diagnostics)
    @test d1.id == "nif_dante1" && isempty(d1.note) && isfinite(d1.Tr[1]) &&
          0.5 < d1.Tr[argmax(h.Tr)] / maximum(h.Tr) < 1.5
    # The energy split is cumulative and accounts for the laser energy.
    E = Dict(s.name => s.values for s in h.energy)
    @test Set(keys(E)) == Set([:laser, :wall, :capsule, :holes])
    @test E[:laser][end] ≈ sum((h.time[k+1] - h.time[k]) * (h.history.setup[k] + h.history.setup[k+1]) / 2
                               for k in 1:length(h.time)-1)
    @test all(v -> issorted(v), values(E))
    # The time bar's curve is the total laser power at each step, which is the total of
    # the pulses chart at the times that the two share.
    tot = time_chart(sess, :pulses).left.series[end]
    Pt = time_power(sess)
    shared = [(findfirst(==(x), h.time), y) for (x, y) in zip(tot.x, tot.y) if x in h.time]
    @test length(Pt) == length(h.time) && maximum(Pt) > 0 && !isempty(shared) &&
          all(isapprox(Pt[k], y; rtol = 1e-9, atol = 1e-12) for (k, y) in shared)
    @test 0.9 < (E[:wall][end] + E[:capsule][end] + E[:holes][end]) / E[:laser][end] < 1.001   # (view-factor closure)
    for c in (:drive, :energy)
        ch = time_chart(sess, c)
        @test isempty(ch.empty) && all(s -> length(s.x) == length(s.y) == length(h.time), ch.left.series)
    end
    ch = time_chart(sess, :drive)
    @test [s.label for s in ch.left.series] == ["Capsule Tr", "NIF Dante 1"]
    @test [s.label for s in ch.right.series] == ["a₂/a₀", "a₄/a₀"]
    @test ch.right.series[1].y ≈ 100 .* h.legendre[2, :]
    @test ch.left.label == "Tr (eV)" && ch.right.label == "aₗ/a₀ (%)"
    @test time_chart(sess, :energy).left.label == "Energy (kJ)"

    # The cursor goes to the nearest solved time, clamped to the history, and colors the
    # 3D view.
    @test sess.view.color[] === :component
    set_time_cursor!(sess, 3.4)
    @test time_step(tm) == findfirst(==(3.0), h.time) && time_label(sess) == "t = 3.00 ns"
    @test sess.view.color[] === :incident                     # from the components
    @test cursor_values(sess, :incident) == Float64.(h.fields[:incident][:, time_step(tm)])
    @test cursor_range(sess, :incident) == h.range[:incident]
    @test h.range[:incident][2] ≈ maximum(h.fields[:incident])
    @test time_chart(sess).cursor == 3.0
    set_time_cursor!(sess, -5.0)
    @test time_step(tm) == 1
    set_time_cursor!(sess, 50.0)
    @test time_step(tm) == length(h.time)
    set_time_step!(sess, 2)
    @test tm.cursor[] == h.time[2]
    set_color!(sess, :radiosity)
    @test cursor_values(sess, :radiosity) == Float64.(h.fields[:radiosity][:, 2])
    set_time_cursor!(sess, NaN)                                # back to the table's powers
    @test time_step(tm) === nothing && cursor_values(sess, :radiosity) === nothing && time_label(sess) == ""
    @test sess.view.color[] === :radiosity

    # a beam edit makes the history stale: the 3D view leaves it
    set_time_step!(sess, 3)
    @test !history_stale(sess)
    edit_beams!(sess.beams, 1, :power, "1.0")
    @test history_stale(sess) && cursor_values(sess, :radiosity) === nothing && time_label(sess) == ""
    @test occursin("out of date", time_chart(sess, :drive).title)
    start_history!(sess)
    @test !history_stale(sess) && tm.history[] !== h
    @test tm.history[].time[3] == 2.0 && time_label(sess) == "t = 2.00 ns"
    # A target without an observed surface (a shock tube, an opacity sample's halfraum)
    # has a history too: its headline is the mean Tr of every surface without walls, and
    # it has no modes; the time cursor shows its fields.
    new_target!(sess, :foil)
    use_pulse_shape!(sess; step = 1.0)
    @test observed_name(sess.target) === nothing
    start_history!(sess)
    h = tm.history[]
    @test h isa DriveHistory && h.label == "Mean Tr" && occursin("peak mean Tr", tm.status[])
    @test size(h.legendre, 1) == 0 && h.face === nothing && maximum(h.Tr) > 0
    ch = time_chart(sess, :drive)
    @test ch.left.series[1].label == "Mean Tr" && ch.right === nothing && isempty(ch.empty)
    set_time_step!(sess, 2)
    @test cursor_values(sess, :incident) !== nothing
end

@testset "time panel: a hohlraum without an observed surface (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    ts = sess.target
    @test set_part_role!(ts, findfirst(p -> p.observed, ts.parts[]), :none)
    @test observed_name(ts) === nothing && !isempty(wall_names(ts))
    # the drive solves the x-rays: its summary gives the walls' Tr
    build_scenario!(sess)
    res = sess.drive.result[]
    @test res.solution !== nothing && isempty(res.modes)
    @test occursin("wall Tr", drive_summary(res)) && startswith(drive_summary(res; short = true), "wall Tr")
    use_pulse_shape!(sess; step = 1.0)
    start_history!(sess)
    h = sess.time.history[]
    @test h.label == "Wall Tr" && h.Tr == h.history.wall_Tr && maximum(h.Tr) > 100
    @test occursin("peak wall Tr", sess.time.status[])
end

@testset "time panel: the history on a worker (no GL)" begin
    q = Channel{Any}(Inf)
    sess = DesignSession(resolution = :coarse, deliver = f -> put!(q, f))
    sess.spawn[] = true
    tm = sess.time
    use_pulse_shape!(sess; step = 0.5)
    start_history!(sess)                          # the drive first, on a worker
    @test tm.queued[] && sess.drive.building[]
    drain_until(() -> tm.running[], q)            # then the history, queued behind it
    n = tm.progress[][2]
    @test n == count(τ -> tm.pulses[].shape(τ) > 0, tm.pulses[].times)
    seen = Int[]
    on(p -> push!(seen, p[1]), tm.progress)
    drain_until(() -> !tm.running[], q)
    @test tm.history[] isa DriveHistory && length(tm.history[].time) == n
    @test issorted(seen) && last(seen) == n
    # When canceled, nothing is kept.
    h = tm.history[]
    use_pulse_shape!(sess; step = 0.1)
    start_history!(sess)
    @test tm.running[]
    cancel_history!(sess)
    drain_until(() -> !tm.running[], q)
    @test tm.status[] == "Drive history canceled" && tm.history[] === h
end

@testset "time panel: the retune's power histories (no GL)" begin
    s = DesignSession(resolution = :coarse)
    dir = mktempdir()
    beams = s.beams.beams[]
    pul = cone_fraction_pulses(beams, [0.0, 1.0, 3.0, 4.0], [0.0, 100.0, 300.0, 0.0],
                               [0.3, 0.3, 0.25, 0.25])
    table = write_pulse_table(joinpath(dir, "reference.csv"), pul)
    out = joinpath(dir, "retuned.csv")
    build_scenario!(s)
    s.beams.enabled[] = [nif_bundle(b) != "31" for b in beams]          # bundle 31 down
    record!(s)
    retune_to_reference!(s, table, out; cap = 1.5)
    @test isfile(out)                                                   # the CSV, as before
    tm = s.time
    @test tm.chart[] === :retune && tm.retune[] !== nothing
    # the beams fire the retuned pulses, keyed by quad (the dropped quads' columns zero),
    # as loading the written table does to its rounding
    @test tm.pulses[].by === :quad && tm.pulses[].label == "retuned.csv" && tm.pulses[].table == tm.retune[].pulses
    @test all(iszero(tm.pulses[].table[Symbol(b.quad)].p) for b in beams if nif_bundle(b) == "31")
    written = read_pulse_table(out)
    @test keys(written) == keys(tm.pulses[].table) &&
          all(isapprox(written[k].p, tm.pulses[].table[k].p; rtol = 1e-6, atol = 1e-12) for k in keys(written))
    # a drive history on them is the retuned drive: the enabled beams on the retune's powers
    @test [b.power for b in Controllers._pulse_beams(tm.pulses[], beams, s.beams.enabled[], 3.0)] ==
          [on ? tm.retune[].pulses[Symbol(b.quad)](3.0) : 0.0 for (b, on) in zip(beams, s.beams.enabled[])]
    # The pulses are an edit, so undo takes them back to none and redo fires them again.
    @test record!(s) && undo!(s) && tm.pulses[] === nothing
    @test redo!(s) && tm.pulses[].label == "retuned.csv"
    # without loading, the pulses stay as they were
    use_pulse_shape!(s; step = 1.0)
    retune_to_reference!(s, table, out; cap = 1.5, load = false)
    @test tm.pulses[].kind === :shape && tm.retune[] !== nothing && tm.chart[] === :retune
    ch = time_chart(s)
    groups = unique(s.beams.cluster[])
    ref, new = ch.left.series[1:length(groups)], ch.left.series[length(groups)+1:end]
    @test all(r -> r.style === :dash, ref) && all(r -> r.style === :solid, new)
    @test [r.label for r in ref] == [r.label for r in new] == String.(groups)
    back = read_pulse_table(out)
    for (g, r, n) in zip(groups, ref, new)
        @test r.y ≈ [count(b -> b.group === g, beams) * pul[g](τ) for τ in r.x]
        # The retuned powers are those of the enabled beams on the written pulses.
        @test n.y ≈ [sum(back[Symbol(b.quad)](τ) for (b, on) in zip(beams, s.beams.enabled[]) if on && b.group === g)
                     for τ in n.x]
        @test all(n.y .<= 1.5 .* r.y .+ 1e-9)
    end
    @test ch.right.label == "ε₁ (%)" && [x.label for x in ch.right.series] == ["ε₁ before", "ε₁ retuned"]
    @test maximum(ch.right.series[2].y) < maximum(ch.right.series[1].y) / 10
    @test any(r -> r.label == "reference (dashed)", ch.legend)
end

@testset "time panel: a backlighter foil's retune (no GL)" begin
    # the first beam down, the others retuned to the reference's laser irradiance over
    # the foil's spot (no radiation solve)
    s = DesignSession(starter = :foil, resolution = :coarse)
    build_scenario!(s)
    sc = s.drive.scenario[]
    @test isempty(sc.observed)                                # nothing observed, since the foil is held
    beams = s.beams.beams[]
    dir = mktempdir()
    pul = Dict(Symbol(b.name) => PulseShape([0.0, 0.5, 1.0, 1.5], [0.0, 0.3, 0.5, 0.0]) for b in beams)
    table = write_pulse_table(joinpath(dir, "reference.csv"), pul)
    out = joinpath(dir, "retuned.csv")
    s.beams.enabled[] = [i != 1 for i in eachindex(beams)]
    retune_to_reference!(s, table, out; by = :beam, cap = 2.0)
    r = s.time.retune[]
    @test r.kind === :foil && isfile(out) && occursin("foil spot worst RMS", s.drive.retune_status[])
    # The independent check deposits the enabled beams at the retuned powers over the
    # front elements within the spot radius of the front centroid of the foil.
    t = sc.target
    foil = active_foil(s.target)
    front = [e for e in elements(t, foil) if t.elem_side[e] == 1]
    c0 = sum(t.elem_area[front] .* t.elem_centroid[front]) / sum(t.elem_area[front])
    es = [e for e in front if sqrt(sum(abs2, t.elem_centroid[e] - c0)) <= s.drive.spot_radius[]]
    A = t.elem_area[es]
    kept = findall(s.beams.enabled[])
    Is = [deposit(sc.deposition[kept], with_pulses(beams[kept], r.pulses, τ; by = :beam)).element[es] ./ A
          for τ in r.after.time]
    μ = [sum(I .* A) / sum(A) for I in Is]
    @test isapprox(r.after.mean, 1e14 .* μ; rtol = 1e-12)
    @test isapprox(r.after.rms, [sqrt(sum(A .* (I .- m) .^ 2) / sum(A)) / m for (I, m) in zip(Is, μ)]; rtol = 1e-12)
    # the mean restored (within the power cap), from a deficit before
    Δ(f) = maximum(abs.(f.mean ./ r.reference.mean .- 1))
    @test Δ(r.after) < 1e-6 < 0.01 < Δ(r.before)
    ch = time_chart(s, :retune)
    @test ch.right.label == "Foil spot RMS, mean − reference (%)" && ch.right.series[2].y == 100 .* r.after.rms

    # A uniform target at a set level holds the mean of the reference at 1 ns at both
    # firing steps; a power limit of 3× reaches it at 0.5 ns too.
    enabled = s.beams.enabled[]
    kw = (; by = :beam, cap = 3.0, foil, spot_radius = s.drive.spot_radius[])
    rref = retune_pulses(sc, beams, enabled, pul; kw...)
    k1 = findfirst(==(1.0), rref.retune.time)
    I0 = rref.retune.level[k1]
    ru = retune_pulses(sc, beams, enabled, pul; kw..., target = :uniform, level = I0)
    rr = retune_pulses(sc, beams, enabled, pul; kw..., target = :reference, level = I0)
    # the core's retune called with the same arguments: the reference shot's depositions
    # (every beam) at the steps, one power per beam within 3× its reference power
    times = ru.retune.time
    ref = (; time = times, deposition = [deposit(sc.deposition, with_pulses(beams, pul, τ; by = :beam)) for τ in times])
    core = retune_drive(FoilIrradiance(foil; radius = s.drive.spot_radius[]), sc.deposition[kept], beams[kept], ref;
                        by = :beam, limits = (k, τ) -> (0.0, 3.0 * pul[k](τ)), target = :uniform, level = I0)
    @test core.keys == ru.retune.keys && isapprox(core.power, ru.retune.power; rtol = 1e-12)
    solved = isfinite.(core.residual)
    @test count(solved) == 2 && all(abs.(ru.retune.drive[solved] .- 1) .< 1e-10)
    # the level held, from depositions at the retuned powers (the GUI's `after`), and the
    # uniform target's RMS below the reference shape's at the same level
    @test all(abs.(ru.after.mean[solved] ./ (1e14 * I0) .- 1) .< 1e-10)
    @test all(abs.(rr.retune.drive[solved] .- 1) .< 1e-10)
    @test all(ru.retune.rms[solved] .< rr.retune.rms[solved]) &&
          isapprox(ru.after.rms[solved], ru.retune.rms[solved]; rtol = 1e-12)
    # Through the session, the mean in the chart is checked against the level, with zero
    # where the retune solved.
    retune_to_reference!(s, table, out; kw.by, kw.cap, target = :uniform, level = I0)
    r = s.time.retune[]
    @test r.target === :uniform && r.level == I0 && occursin("uniform, ", s.drive.retune_status[])
    @test keys(r.pulses) == keys(ru.pulses) &&
          all(isapprox(r.pulses[k].p, ru.pulses[k].p; rtol = 1e-12) for k in keys(ru.pulses))
    ch = time_chart(s, :retune)
    @test ch.right.label == "Foil spot RMS, mean − level (%)"
    @test all(abs.(ch.right.series[5].y[solved]) .< 1e-8) && all(isnan, ch.right.series[5].y[.!solved])
    # the dialog's level text: empty is the reference's; a capsule's is its Tᵣ in eV
    @test Controllers._retune_level(:foil, " ") === nothing && Controllers._retune_level(:face, "0.02") == 0.02
    @test radiation_temperature(Controllers._retune_level(:capsule, "250")) ≈ 250 rtol = 1e-12
    @test_throws ArgumentError Controllers._retune_level(:foil, "-1")
end

@testset "time panel: the retune's quantity chosen (no GL)" begin
    # the foil starter with its main sphere observed: a capsule (lit by the foil's x-rays)
    # and the foil both can be held
    s = DesignSession(starter = :foil, resolution = :coarse)
    @test Controllers._retune_quantities(s) == NamedTuple[]                 # no scenario yet
    build_scenario!(s)
    @test [q.on for q in Controllers._retune_quantities(s)] == [:foil]
    @test set_part_role!(s.target, part_index(s.target, :main), :observed)
    build_scenario!(s)
    qs = Controllers._retune_quantities(s)
    @test [(q.on, q.kind) for q in qs] == [(:observed, :capsule), (:foil, :foil)]
    @test [q.label for q in qs] == ["main's modes", "foil's irradiance"]
    beams = s.beams.beams[]
    dir = mktempdir()
    pul = Dict(Symbol(b.name) => PulseShape([0.0, 0.5, 1.0, 1.5], [0.0, 0.3, 0.5, 0.0]) for b in beams)
    table = write_pulse_table(joinpath(dir, "reference.csv"), pul)
    out = joinpath(dir, "retuned.csv")
    s.beams.enabled[] = [i != 1 for i in eachindex(beams)]
    sc = s.drive.scenario[]
    kw = (; by = :beam, cap = 2.0, foil = active_foil(s.target), spot_radius = s.drive.spot_radius[])
    # auto holds the observed capsule; the foil when chosen, as retune_pulses on the foil
    retune_to_reference!(s, table, out; by = :beam, cap = 2.0)
    @test s.time.retune[].kind === :capsule
    retune_to_reference!(s, table, out; by = :beam, cap = 2.0, on = :foil)
    r = s.time.retune[]
    v = retune_pulses(sc, beams, s.beams.enabled[], pul; kw..., on = :foil)
    @test r.kind === :foil && v.kind === :foil && keys(r.pulses) == keys(v.pulses) &&
          all(isapprox(r.pulses[k].p, v.pulses[k].p; rtol = 1e-12) for k in keys(v.pulses))
    @test occursin("foil spot worst RMS", s.drive.retune_status[])
    # a choice the design lacks is refused with a status message
    s2 = DesignSession(starter = :foil, resolution = :coarse)
    build_scenario!(s2)
    retune_to_reference!(s2, table, out; on = :observed)
    @test s2.time.retune[] === nothing && occursin("no observed surface", s2.drive.retune_status[])
end
