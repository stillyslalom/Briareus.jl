# The drive, optimization and clearance analyses through a DesignSession, inline (as a
# script would run them) and through a window-style delivery queue. A coarse hohlraum keeps
# the view factors to seconds.

using LinearAlgebra: norm

const SESS = DesignSession(resolution = :coarse)

@testset "drive (no GL)" begin
    sess = SESS
    @test task_status(sess, :drive) == (:todo, "Not computed")
    @test task_status(sess, :optimize)[1] === :todo
    @test task_status(sess, :clearance)[1] === :todo
    @test task_status(sess, :talis)[1] === :todo
    @test_throws ArgumentError task_status(sess, :results)

    build_scenario!(sess)                                # inline, since spawn[] is false
    dr = sess.drive
    @test dr.scenario[] isa Scenario && !dr.building[] && !drive_stale(sess)
    @test occursin("Built in", dr.status[])
    res = dr.result[]
    @test res isa DriveResult
    @test [m.l for m in res.modes] == collect(MODE_DEGREES)
    # the example cone pointing is mirrored top/bottom: no odd Legendre moments; the
    # ports' azimuths are not mirror images, so odd m ≠ 0 modes stay small
    m = Dict(r.l => r for r in res.modes)
    @test abs(m[1].legendre) < 1e-9 && abs(m[3].legendre) < 1e-9
    @test m[1].epsilon < 0.01 && m[3].epsilon < 0.01
    @test 0 < m[2].epsilon < 0.2
    @test m[2].epsilon ≈ abs(m[2].legendre) rtol = 0.05        # nearly axisymmetric
    @test 1e14 < to_Wcm2(res.mean_flux) < 1e16
    @test occursin("capsule", drive_summary(res)) && occursin("ε₂", drive_summary(res))
    @test task_status(sess, :drive)[1] === :ok && startswith(task_status(sess, :drive)[2], "Tr ")
    # power accounting sums to the delivered power, less a residual below 1e-3 of it;
    # parts below that fraction share one row, as in `report`
    P = res.evaluation.deposition.delivered
    @test sum(p.power for p in res.power) ≈ P rtol = 1e-3
    @test any(p -> p.name == "Wall", res.power)
    @test all(p -> abs(p.power) >= 1e-3 * P || occursin(" < ", p.name), res.power)
    @test count(p -> occursin(" < ", p.name), res.power) <= 1
    # element fields (W/cm²)
    t = sess.target.target[]
    lv = element_values(res, :laser)
    @test length(lv) == nelements(t)
    @test all(isnan, lv[elements(t, :hohlraum_leh_top)]) && maximum(filter(isfinite, lv)) > 1e13
    @test all(isfinite, element_values(res, :radiosity)) && all(isfinite, element_values(res, :incident))
    @test_throws ArgumentError set_field!(dr, :temperature)
    set_field!(dr, :radiosity)
    @test dr.field[] === :radiosity
    # the capsule θ–φ map: the observed flux on a regular grid
    mp = flux_map(dr)
    @test mp.kind === :capsule && size(mp.values) == (length(mp.x), length(mp.y))
    # The map comes from the radiosity solve, and the flux response agrees within
    # round-off.
    @test all(isapprox.(extrema(mp.values), extrema(to_Wcm2.(res.evaluation.flux)); rtol = 1e-9))
    set_view!(dr, :map)
    @test dr.view[] === :map
    @test_throws ArgumentError set_view!(dr, :movie)
    set_view!(dr, :scene)

    # pointing edits re-evaluate without a rebuild; on/off too
    s0 = dr.scenario[]
    edit_beams!(sess.beams, 1, :z, "3.4")
    @test dr.scenario[] === s0 && dr.result[] !== res
    P = dr.result[].evaluation.deposition.delivered
    set_enabled!(sess.beams, 1, false)
    @test dr.scenario[] === s0
    @test dr.result[].evaluation.deposition.delivered ≈ P - 8 * 8.0
    set_enabled!(sess.beams, 1, true)
    edit_beams!(sess.beams, 1, :z, "3.09")

    # a target change makes the scenario stale and clears the evaluation
    t10 = sess.target.target[]
    edit_part!(sess.target, 1, :length, "10.0")
    @test drive_stale(sess) && dr.result[] === nothing
    @test task_status(sess, :drive)[1] === :attention
    edit_part!(sess.target, 1, :length, "10.1")
    @test sess.target.target[] === t10                       # the same parts give the same Target, found again
    build_scenario!(sess)
    @test !drive_stale(sess) && dr.result[] isa DriveResult
end

@testset "optimization (no GL)" begin
    sess = SESS
    st = sess.optimize
    @test_throws ArgumentError set_free!(st, :spot, true)
    set_free!(st, :power, true)
    set_free!(st, :power, false)
    @test st.fields[] == [:z, :r]
    @test edit_optimize!(st, :z, "0.5") && st.deltas[][:z] == 0.5
    @test !edit_optimize!(st, :power, "1.5") && occursin("fraction", st.error[])
    @test !edit_optimize!(st, :w2, "-1")
    @test edit_optimize!(st, :w1, "0") && st.weights[][1] == 0
    @test edit_optimize!(st, :iterations, "4") && st.iterations[] == 4
    @test_throws ArgumentError set_objective!(st, :drive)
    @test !edit_optimize!(st, :nonsense, "1")

    start_optimize!(sess; spawn = false)
    r = st.result[]
    @test r isa OptimizeResult && r.completed && !st.running[]
    @test occursin(r"^(Converged|Reached iteration limit)", st.status[])
    @test length(r.names) == 8 && r.names[1] == "inner23.z"
    @test r.value <= r.initial_value
    @test all(r.lower .<= r.x .<= r.upper)
    @test r.evaluations > 0 && st.evaluations[] == r.evaluations
    @test r.iterations isa Int && 0 < r.iterations <= 4         # from optimize_pointing
    @test r.reason in (:converged, :iterations)
    # the capsule keep-out is on by default and reported before and after
    @test st.capsule_keepout[] && isfinite(r.after.capsule_clearance)
    @test r.after.capsule >= 0
    @test length(r.before.modes) == 4 && length(r.after.modes) == 4
    rows = parameter_rows(r)
    @test length(rows) == 8 && rows[1].start ≈ 3.09
    @test task_status(sess, :optimize)[1] === :attention       # not applied yet

    accept_optimum!(sess)
    @test r.applied && task_status(sess, :optimize)[1] === :ok
    rws = beam_rows(sess.beams)
    @test rws[1].z ≈ r.x[1] && rws[1].r ≈ r.x[2]
    @test sess.drive.result[].modes[2].epsilon ≈ r.after.modes[2].epsilon rtol = 1e-6
    # a beam table that no longer holds the optimized beams marks the result stale
    bs0 = sess.beams.beams[]
    sess.beams.beams[] = reverse(bs0)
    @test task_status(sess, :optimize)[1] === :attention
    sess.beams.beams[] = bs0
    @test task_status(sess, :optimize)[1] === :ok

    # 3D objective with the LEH keep-out, on a subset of beams (dropped cone)
    set_objective!(st, :ylm)
    st.keepout[] = true
    set_enabled!(sess.beams, 4, false)
    st.iterations[] = 2
    start_optimize!(sess; spawn = false)
    r2 = st.result[]
    @test r2.completed && length(r2.beams) == 48 - beam_rows(sess.beams)[4].count
    @test r2.indices == findall(sess.beams.enabled[])
    # The keep-out sees the two entrance holes of the hohlraum part separately, although
    # its pieces share `Component.part`, and the pointing clears them.
    ko = ApertureKeepOut(sess.drive.scenario[].target)
    @test ko.names == [:hohlraum_leh_top, :hohlraum_leh_bottom] && all(c -> abs(abs(c[3]) - 5.05) < 1e-9, ko.centers)
    @test r2.before.clipped < 1e-9
    set_enabled!(sess.beams, 4, true)
    st.keepout[] = false
    set_objective!(st, :legendre)

    # the foil objective needs a foil
    set_objective!(st, :irradiance)
    start_optimize!(sess; spawn = false)
    @test occursin("requires a foil", st.status[])
    set_objective!(st, :legendre)

    # cancel only sets the flag the core callback returns
    job_st = OptimizeState()
    cancel_optimize!(job_st)
    @test job_st.cancel[] && !job_st.running[]

    # cancel through optimize_pointing's callback, inline: the progress delivered
    # after the first objective evaluation cancels, and the callback stops there
    st.iterations[] = 50
    idx = findall(sess.beams.enabled[])
    seen = Int[]
    cancel_after_first = f -> (f(); push!(seen, st.evaluations[]);
                               st.evaluations[] >= 1 && cancel_optimize!(st))
    start_optimize!(st, sess.drive.scenario[], sess.beams.beams[][idx], idx;
                    deliver = cancel_after_first, spawn = false)
    rc = st.result[]
    @test !rc.completed && rc.reason === :callback && rc.evaluations == 1
    @test first(seen) == 1                                   # progress reached `deliver`
    @test rc.value ≈ rc.initial_value                        # the start is the best so far
    @test rc.x ≈ rc.x0 && occursin("Canceled (kept best design)", st.status[])
    @test task_status(sess, :optimize)[1] === :attention

    scen = sess.drive.scenario[]
    new_target!(sess, :hohlraum)                             # File ▸ New target
    @test st.result[] === nothing && isempty(st.status[]) && sess.drive.scenario[] === nothing

    # clearing (a new or reopened target) forgets the result and discards a run in flight:
    # the run cleared at its first progress delivers nothing
    clear_after_first = f -> (f(); st.evaluations[] >= 1 && st.running[] && clear_optimize!(st))
    start_optimize!(st, scen, sess.beams.beams[][idx], idx;
                    deliver = clear_after_first, spawn = false)
    @test st.result[] === nothing && isempty(st.status[]) && !st.running[] && st.cancel[]

    # the evaluation budget ends a run whatever the line searches do
    st.iterations[] = 50
    @test edit_optimize!(st, :max_evaluations, "3") && st.max_evaluations[] == 3
    build_scenario!(sess)                                    # the new target needs a drive
    start_optimize!(sess; spawn = false)
    rb = st.result[]
    @test rb.reason === :evaluations && rb.evaluations == 3 && rb.completed
    @test occursin("evaluation limit", st.status[])
    st.max_evaluations[] = 1000
end

@testset "capsule keep-out in the optimization (no GL)" begin
    # inner cones pulled toward the waist put their envelopes on the capsule; with the
    # keep-out the optimizer moves them off
    sess = DesignSession(resolution = :coarse)
    for (cone, z, r) in (("inner23", "2.2", "-0.5"), ("inner30", "2.4", "-0.3"))
        edit_beam_node!(sess.beams, :group, cone, :z, z)
        edit_beam_node!(sess.beams, :group, cone, :r, r)
    end
    build_scenario!(sess)
    st = sess.optimize
    st.iterations[] = 40
    st.weights[] = Dict(1 => 0.0, 2 => 1.0, 3 => 0.0, 4 => 1.0)
    start_optimize!(sess; spawn = false)
    on = st.result[]
    @test on.before.capsule_clearance < 0
    @test on.after.capsule_clearance > -0.02 && on.after.capsule < 1e-4
    st.capsule_keepout[] = false
    start_optimize!(sess; spawn = false)
    off = st.result[]
    @test off.after.capsule_clearance < on.after.capsule_clearance
end

@testset "clearance (no GL)" begin
    sess = SESS
    rv = sess.review
    @test rv.targets[] == [:hohlraum_wall, :capsule] && rv.hardware[] == [:hohlraum_cap_top, :hohlraum_cap_bottom]
    @test_throws ArgumentError set_role!(rv, :hohlraum_wall, :ignore)
    set_role!(rv, :capsule, :none)
    @test rv.targets[] == [:hohlraum_wall]
    set_role!(rv, :capsule, :target)
    @test !edit_review!(rv, :peak_fraction, "2")
    @test edit_review!(rv, :peak_fraction, "1e-3") && rv.peak_fraction[] == 1e-3
    @test !edit_review!(rv, :pointing, "-0.1")
    @test edit_review!(rv, :focus, "0.5") && rv.errors[][:focus] == 0.5
    kw = clearance_kwargs(rv)
    @test kw.targets == (:hohlraum_wall, :capsule) && kw.level == 1 && kw.focus == 0.5

    # three quads
    bt = sess.beams
    keep = [1, 9, 17]
    for i in eachindex(bt.enabled[])
        bt.enabled[][i] = i in keep
    end
    notify(bt.enabled)
    start_clearance!(sess; spawn = false)
    rep = rv.report[]
    @test rep isa ClearanceReport && length(rep.rows) == 3 * 2
    @test rv.progress[] == (3, 3) && startswith(rv.status[], "Done")
    @test Set(x.beam for x in rep.rows) == Set(b.name for b in bt.beams[][keep])
    rows = clearance_rows(rv)
    rank(s) = s === :fail ? 0 : s === :review ? 1 : 2
    @test issorted([(rank(x.status), x.clearance) for x in rows])
    @test [x.component for x in worst_rows(rv)] == [:hohlraum_cap_top, :hohlraum_cap_bottom]
    @test occursin("3 beams", review_brief(rv))
    # The groups partition the rows by status and component, each in order of clearance,
    # and the summary and the model tree count the groups.
    fs = clearance_findings(rv)
    @test sort!(reduce(vcat, [f.members for f in fs])) == collect(eachindex(rows))
    @test all(f -> all(i -> rows[i].status === f.status && rows[i].component === f.component, f.members) &&
                   f.worst === rows[f.members[1]] && issorted([rows[i].clearance for i in f.members]), fs)
    @test allunique([f.key for f in fs]) && issorted([(rank(f.status), f.worst.clearance) for f in fs])
    nf, nr = count(f -> f.status === :fail, fs), count(f -> f.status === :review, fs)
    npairs(st) = count(x -> x.status === st, rows)
    tally(n, st) = n == 0 ? "0 $st" : "$n $st ($(npairs(st)) pair$(npairs(st) == 1 ? "" : "s"))"
    @test startswith(review_brief(rv), "3 beams checked; components: $(tally(nf, :fail)), $(tally(nr, :review)); worst clearance ")
    @test occursin(r"(components? fails?|to review|All components pass); worst -?\d", task_status(sess, :clearance)[2])
    @test clearance_problem(rv, active_beams(bt)) == ""
    @test !rep.canceled
    # The reason of a group gives the thresholds that set its status, here for a report of
    # known rows: a hot part, an entrance-hole edge above the fail thresholds, a plate under
    # review by two beams, a rod that the envelope overlaps, and a part far from the beams.
    pair(b, c, d, share, peak, st) = ClearanceRow(b, c, d, d, Briareus.Vec3(0, 0, 0), 0.0, share, share, peak, st)
    rv.report[] = ClearanceReport([pair("a", :hot, -1.0, 0.5, 5e13, :fail), pair("a", :edge, -0.5, 2.7e-3, 2.7e12, :review),
                                   pair("a", :plate, 3.0, 0.0, 3.8e10, :review), pair("b", :plate, 3.5, 4.2e-5, 5e7, :review),
                                   pair("a", :rod, -0.05, 2e-6, 5e7, :pass), pair("a", :far, 4.0, 0.0, 0.0, :pass)],
                                  rep.contour, rep.transverse, rep.errors, rep.margin, rep.targets,
                                  DEFAULT_CLEARANCE_THRESHOLDS, false, [:edge], Symbol[], 0.1)
    reason(c) = clearance_reason(rv, only(f for f in clearance_findings(rv) if f.component === c))
    @test reason(:hot) == "The peak intensity reaches 5 × 10¹³ W/cm², above the fail threshold of 10¹² W/cm². " *
                          "A beam deposits up to 50.0% of its power on the component, above the fail threshold of 0.1%."
    @test reason(:edge) == "The peak intensity reaches 2.7 × 10¹² W/cm², above the fail threshold of 10¹² W/cm². " *
                           "A beam deposits up to 0.27% of its power on the component, above the fail threshold of 0.1%. " *
                           "An entrance-hole edge is at most a review item."
    @test reason(:plate) == "The peak intensity reaches 3.8 × 10¹⁰ W/cm², above the review threshold of 10⁹ W/cm². " *
                            "A beam deposits up to 0.0042% of its power on the component, above the review threshold of 0.001%."
    @test startswith(reason(:rod), "The worst-case envelope overlaps the component") && reason(:far) == ""
    rv.report[] = rep
    # the batched check equals one clearance call without a callback
    ref = clearance(sess.target.target[], active_beams(bt); clearance_kwargs(rv)...)
    key(r) = sort([(x.beam, x.component, x.clearance) for x in r.rows])
    a, b = key(rep), key(ref)
    @test [x[1:2] for x in a] == [x[1:2] for x in b] && all(((x, y),) -> x[3] ≈ y[3], zip(a, b))
    path = joinpath(mktempdir(), "clearance.csv")
    export_clearance(rv, path)
    @test countlines(path) == 1 + length(rep.rows)
    @test !review_stale(sess)
    # a setting changed since the check also makes it stale, and changing it back does not
    @test edit_review!(rv, :pointing, "0.2") && review_stale(sess)
    @test edit_review!(rv, :pointing, "0.05") && !review_stale(sess)
    edit_beams!(bt, 1, :z, "3.2")
    @test review_stale(sess) && task_status(sess, :clearance)[1] === :attention

    # cancel through clearance's callback, inline: after the first batch of 2 beams
    progress = Tuple{Int,Int}[]
    cancel_after_batch = f -> (f(); push!(progress, rv.progress[]);
                               rv.progress[][1] >= 2 && cancel_clearance!(rv))
    four = active_beams(bt)[1:3]
    start_clearance!(rv, sess.target.target[], [four; bt.beams[][25]]; spawn = false, batch = 2,
                     deliver = cancel_after_batch)
    rc = rv.report[]
    @test progress[1:2] == [(0, 4), (2, 4)]                   # done = 0 first, then per batch
    @test rc.canceled && length(unique(x.beam for x in rc.rows)) == 2
    @test rv.status[] == "Canceled after 2 of 4 beams" && !rv.running[]
    @test occursin("canceled, partial", review_brief(rv))
    @test task_status(sess, :clearance)[1] === :attention
    # Canceled before any beam, the check gives no report.
    start_clearance!(rv, sess.target.target[], four; spawn = false, batch = 2,
                     deliver = f -> (f(); cancel_clearance!(rv)))
    @test rv.report[] === nothing && rv.status[] == "Canceled after 0 of 3 beams"

    rv2 = ReviewState()
    start_clearance!(rv2, sess.target.target[], Beam{Float64}[]; spawn = false)
    @test rv2.status[] == "No beams are enabled" && rv2.report[] === nothing
    @test_throws ArgumentError export_clearance(rv2, path)
    fill!(bt.enabled[], true)
    notify(bt.enabled)
end

@testset "parts in the drive only or in the checks only (no GL)" begin
    s = DesignSession(resolution = :coarse)
    # A 3 mm plate above the top entrance hole blocks the upper beams.
    add_part!(s.target, :rectangle)
    k = length(s.target.parts[])
    foreach(((key, v),) -> edit_part!(s.target, k, key, v), ((:z, "6"), (:r1, "3"), (:r2, "3")))
    state() = (part_in_drive(s, :rectangle_1), part_in_checks(s, :rectangle_1),
               :rectangle_1 in s.target.excluded[], :rectangle_1 in s.drive.omitted[])
    checked(name) = name in s.review.hardware[] && name in s.talis.hardware[]
    plate_rows() = count(r -> r.component === :rectangle_1, s.review.report[].rows)
    build_scenario!(s)
    t = s.target.target[]
    n, nplate = nelements(t), length(elements(t, :rectangle_1))
    # the capsule's mean flux, and whether the plate absorbs laser power in the drive
    flux() = s.drive.result[].mean_flux
    lit() = any(r -> r.name == "rectangle_1" && r.power > 1, s.drive.result[].power)
    F0 = flux()
    @test state() == (true, true, false, false) && checked(:rectangle_1) && s.drive.scenario[].target === t && lit()
    start_clearance!(s; spawn = false)
    @test plate_rows() > 0

    # In the checks only: the part stays in the target with its roles, and the drive is
    # built on the target without it. The plate no longer shadows the wall.
    set_part_included!(s, [:rectangle_1], :drive, false)
    @test state() == (false, true, false, true) && drive_stale(s) && s.target.target[] === t && checked(:rectangle_1)
    build_scenario!(s)
    sc = s.drive.scenario[]
    index = s.drive.cavity_index[]
    @test !drive_stale(s) && nelements(sc.target) == n - nplate && !(:rectangle_1 in Briareus.parts(sc.target))
    # Each drive element is its target element, and no drive element is on the plate.
    @test allunique(index) && isempty(intersect(index, elements(t, :rectangle_1))) &&
          sc.target.elem_centroid == t.elem_centroid[index] && sc.target.elem_area == t.elem_area[index]
    @test flux() > 1.05 * F0 && !lit() && occursin("1 part excluded from the drive", s.drive.status[])
    detail() = only(r.detail for r in model_tree(s; all_rows = true) if r.id == "part:rectangle_1")
    @test detail() == "checks only"
    start_clearance!(s; spawn = false)
    @test plate_rows() > 0

    # In neither group, the part is excluded from the target, and it returns to the drive
    # without a role in either check.
    set_part_included!(s, [:rectangle_1], :checks, false)
    @test state() == (false, false, true, false) && s.target.ghost[] !== nothing
    set_part_included!(s, [:rectangle_1], :drive, true)
    @test state() == (true, false, false, false) && !(:rectangle_1 in s.review.hardware[]) &&
          !(:rectangle_1 in s.talis.hardware[])
    @test detail() == "drive only" && s.status[] == "Included rectangle_1 in the laser and x-ray drive"
    start_clearance!(s; spawn = false)
    @test plate_rows() == 0
    build_scenario!(s)
    @test s.drive.scenario[].target === s.target.target[] && isapprox(flux(), F0; rtol = 1e-9) && lit()
    set_part_included!(s, [:rectangle_1], :checks, true)
    @test state() == (true, true, false, false) && checked(:rectangle_1) && detail() == "" &&
          s.status[] == "Included rectangle_1 in the clearance and TaLIS checks"
    # From neither group, the checks restore the part to the target without the drive.
    set_part_included!(s, [:rectangle_1], :checks, false)
    set_part_included!(s, [:rectangle_1], :drive, false)
    set_part_included!(s, [:rectangle_1], :checks, true)
    @test state() == (false, true, false, true) && checked(:rectangle_1)
    # Including the part as a whole puts it in both groups.
    include_components!(s, [:rectangle_1], true)
    @test state() == (true, true, false, false)

    # A hohlraum and a part with a role cannot be in the checks only, in either order.
    # The message lists the parts, reason, and remedy, and the status line shows the same text.
    without = " in the clearance and TaLIS checks without the laser and x-ray drive."
    @test !set_part_included!(s, [:capsule, :hohlraum, :rectangle_1], :drive, false) && isempty(s.drive.omitted[]) &&
          s.target.error[] == "The part capsule has a role, so it cannot be" * without *
                              " Set Role to None first, or exclude it from checks before excluding it from the drive." *
                              " The hohlraum part hohlraum cannot be" * without * " Exclude it from checks before excluding it from the drive." &&
          s.status[] == s.target.error[]
    @test !set_part_included!(s, [:hohlraum], :drive, false) && isempty(s.drive.omitted[]) &&
          s.target.error[] == "The hohlraum part hohlraum cannot be" * without * " Exclude it from checks before excluding it from the drive."
    @test set_part_included!(s, [:capsule], :checks, false) && isempty(s.target.error[])
    set_part_included!(s, [:capsule], :drive, false)
    @test :capsule in s.target.excluded[]
    @test !set_part_included!(s, [:capsule], :checks, true) && :capsule in s.target.excluded[] &&
          s.target.error[] == "The part capsule has a role, so it cannot be" * without *
                              " Set Role to None first, or include it in the drive first."
    set_part_included!(s, [:capsule], :drive, true)
    set_part_included!(s, [:capsule], :checks, true)
    @test part_in_drive(s, :capsule) && part_in_checks(s, :capsule) && :capsule in s.review.targets[]

    # The checks use surfaces only. An aperture is in the drive or excluded as a whole.
    add_part!(s.target, :disk)
    set_part_flag!(s.target, length(s.target.parts[]), :aperture, true)
    @test part_in_drive(s, :disk_1) && !part_in_checks(s, :disk_1)
    set_part_included!(s, [:disk_1], :checks, true)
    set_part_included!(s, [:disk_1], :checks, false)
    @test part_in_drive(s, :disk_1) && !(:disk_1 in s.target.excluded[]) && isempty(s.drive.omitted[])
    set_part_included!(s, [:disk_1], :drive, false)
    @test :disk_1 in s.target.excluded[] && isempty(s.drive.omitted[])
    set_part_included!(s, [:disk_1], :checks, true)
    @test :disk_1 in s.target.excluded[]
    set_part_included!(s, [:disk_1], :drive, true)
    @test part_in_drive(s, :disk_1) && isempty(s.target.excluded[])

    # A part in the checks only returns to the drive when it gets a role.
    set_part_included!(s, [:rectangle_1], :drive, false)
    @test set_part_role!(s.target, part_index(s.target, :rectangle_1), :wall) && isempty(s.drive.omitted[]) &&
          part_in_drive(s, :rectangle_1)
    set_part_role!(s.target, part_index(s.target, :rectangle_1), :none)

    # The setting is saved with the session and follows a rename.
    set_part_included!(s, [:rectangle_1], :drive, false)
    @test session_state(s)["drive"]["omitted"] == ["rectangle_1"]
    edit_part!(s.target, part_index(s.target, :rectangle_1), :name, "shield")
    @test s.drive.omitted[] == Set([:shield])
    set_part_included!(s, [:capsule], :checks, false)
    mktempdir() do dir
        path = joinpath(dir, "omitted.briar.toml")
        save_session(path, s)
        s2 = DesignSession(resolution = :coarse)
        load_session!(s2, path)
        @test s2.drive.omitted[] == Set([:shield]) && !part_in_drive(s2, :shield) && part_in_checks(s2, :shield)
        @test part_in_drive(s2, :capsule) && !part_in_checks(s2, :capsule) && part_in_checks(s2, :hohlraum)
    end
end

@testset "background jobs through a delivery queue (no GL)" begin
    # As in the window, jobs run on workers and their updates wait in a queue for the GUI
    # thread. Nothing changes until the queue is drained.
    q = Channel{Any}(Inf)
    sess = DesignSession(resolution = :coarse, deliver = f -> put!(q, f))
    sess.spawn[] = true
    build_scenario!(sess)
    @test sess.drive.building[]
    @test task_status(sess, :drive)[1] === :busy
    drain_until(() -> sess.drive.result[] !== nothing, q)
    @test !sess.drive.building[] && sess.drive.scenario[] isa Scenario

    # A stale build result is dropped, and the later request wins.
    build_scenario!(sess)
    g = sess.drive.generation[]
    build_scenario!(sess)
    @test sess.drive.generation[] == g + 1
    drain_until(() -> !sess.drive.building[] && !sess.drive.evaluating[], q)
    @test sess.drive.result[] isa DriveResult

    # optimize on a worker, cancel once it reports progress: the best design so far
    st = sess.optimize
    st.iterations[] = 200
    set_free!(st, :defocus, true)
    start_optimize!(sess; spawn = true)
    @test st.running[]
    drain_until(() -> st.evaluations[] > 0 || !st.running[], q)
    cancel_optimize!(sess)
    drain_until(() -> !st.running[], q)
    r = st.result[]
    @test r isa OptimizeResult
    @test !r.completed && occursin("Canceled", st.status[]) || r.completed
    @test r.value <= r.initial_value
    @test length(r.x) == 12

    # clearance on a worker with progress, canceled after the first batch
    bt = sess.beams
    for i in eachindex(bt.enabled[])
        bt.enabled[][i] = i <= 4
    end
    notify(bt.enabled)
    rv = sess.review
    start_clearance!(sess; spawn = true, batch = 2)
    @test rv.running[] && task_status(sess, :clearance)[1] === :busy
    drain_until(() -> rv.progress[][1] > 0 || !rv.running[], q)
    cancel_clearance!(sess)
    drain_until(() -> !rv.running[], q)
    @test rv.report[] isa ClearanceReport
    n = length(unique(x.beam for x in rv.report[].rows))
    @test n == 2 && rv.report[].canceled && occursin("Canceled", rv.status[]) ||
          n == 4 && !rv.report[].canceled
    @test review_batch() >= 4
    Controllers._abandon_jobs!(sess)
    @test !sess.drive.building[]
end

@testset "an observed capsule and a foil together (no GL)" begin
    # The starter hohlraum has a capsule. A two-sided foil beside it faces along y, and
    # one quad is aimed at the foil side that faces away from the target center.
    sess = DesignSession(resolution = :coarse)
    ts, bt, dr = sess.target, sess.beams, sess.drive
    ports = [b.port for b in bt.beams[]]
    k = argmin(i -> ports[i][2], eachindex(ports))
    edit_beam_set!(bt, [k], :aim_y, "-8.0")
    z0 = bt.beams[][k].aim[3]
    @test add_part!(ts, :rectangle; name = :backlighter, two_sided = true, y = -8.0, z = z0, r1 = 2.0, r2 = 1.0,
                    h = 0.25, theta = 90.0, phi = 90.0)
    @test set_part_role!(ts, part_index(ts, :backlighter), :foil) && active_foil(ts) === :backlighter
    set_cavity!(dr, false)
    build_scenario!(sess)
    res = dr.result[]
    t = res.evaluation.scenario.target
    P = res.evaluation.deposition.element
    es = elements(t, :backlighter)
    lit = [e for e in es if t.elem_normal[e][2] < -0.99]
    @test sum(P[lit]) > 0.5 * bt.beams[][k].power && sum(P[setdiff(es, lit)]) == 0
    # the capsule and the foil are both reported
    fm, cm = foil_map(dr), flux_map(dr)
    @test cm.kind === :capsule && !isempty(res.modes) && fm.kind === :foil
    @test (fm.xlabel, fm.ylabel) == ("x (mm)", "z (mm)") && minimum(fm.x) ≈ -0.5 && maximum(fm.y) - z0 ≈ 1   # the foil edges
    @test maximum(fm.values) ≈ 1e14 * maximum(P[lit] ./ t.elem_area[lit])
    @test res.spot.fraction ≈ sum(P[[e for e in lit if norm(t.elem_centroid[e] - Briareus.Vec3(0, -8, z0)) <= res.spot.radius]]) /
                              res.evaluation.deposition.delivered
    @test occursin("capsule", drive_summary(res)) && occursin("; foil spot", drive_summary(res))
    @test plot_payload(sess, :foil_map)["kind"] == "foil" && plot_payload(sess, :flux_map)["kind"] == "capsule"
    # the lit side is the side with more absorbed power, and the front without any
    side = only(unique(t.elem_side[lit]))
    @test Controllers._foil_side(t, :backlighter, P) == side && Controllers._foil_side(t, :backlighter, zero(P)) == 1 &&
          Controllers._foil_side(t, :backlighter, [e in lit ? 0.0 : 1.0 for e in eachindex(P)]) == -side
    # A foil turned 30° from the chamber axes is mapped in its plane about its centroid.
    @test edit_part!(ts, part_index(ts, :backlighter), :phi, "60")
    lk = Controllers._foil_lookup(ts.target[], :backlighter)
    @test (lk.front.xlabel, lk.front.ylabel) == ("u (mm)", "v (mm)") && lk.back !== nothing &&
          minimum(lk.front.x) ≈ -0.5 && maximum(lk.front.y) ≈ 1
end

@testset "a curved backlighter foil (no GL)" begin
    # A two-sided band about the z axis, 3 mm in radius and 1 mm tall. One quad is aimed at
    # its outer face on the x axis, and the other quads have no power.
    sess = DesignSession(starter = :none, resolution = :coarse)
    ts, bt, dr = sess.target, sess.beams, sess.drive
    @test add_part!(ts, :cylinder; name = :band, two_sided = true, r1 = 3.0, length = 1.0, h = 0.25)
    @test set_part_role!(ts, part_index(ts, :band), :foil) && active_foil(ts) === :band
    ports = [b.port for b in bt.beams[]]
    k = argmax(i -> ports[i][1], eachindex(ports))
    edit_beam_set!(bt, setdiff(eachindex(ports), [k]), :power, "0")
    edit_beam_set!(bt, [k], :aim_x, "3.0")
    edit_beam_set!(bt, [k], :aim_z, "0.0")
    aim = bt.beams[][k].aim
    set_cavity!(dr, false)
    build_scenario!(sess)
    res = dr.result[]
    t = res.evaluation.scenario.target
    P = res.evaluation.deposition.element
    es = elements(t, :band)
    outer = [e for e in es if t.elem_normal[e][1] * t.elem_centroid[e][1] + t.elem_normal[e][2] * t.elem_centroid[e][2] > 0]
    @test norm(aim - Briareus.Vec3(3, 0, 0)) < 1e-9 && sum(P[outer]) > 0.2 * bt.beams[][k].power && sum(P[setdiff(es, outer)]) == 0
    # The map is the lit face unrolled into arc length and axial position. Its extent is
    # the band's circumference and height.
    fm = foil_map(dr)
    @test (fm.xlabel, fm.ylabel) == ("arc length (mm)", "axial position (mm)") && fm == flux_map(dr)
    @test isapprox(maximum(fm.x) - minimum(fm.x), 2π * 3; rtol = 0.01) &&
          isapprox(minimum(fm.y), -0.5; atol = 0.01) && isapprox(maximum(fm.y), 0.5; atol = 0.01)
    @test maximum(fm.values) ≈ 1e14 * maximum(P[outer] ./ t.elem_area[outer])
    # The band's center lies on its axis, so the spot is taken about the laser spot.
    side = only(unique(t.elem_side[outer]))
    c = Controllers._spot_center(t, :band, side, P)
    @test Controllers._spot_elements(t, :band, res.spot.radius, side) === nothing && norm(c - aim) < 0.5
    near = [e for e in outer if norm(t.elem_centroid[e] - c) <= res.spot.radius]
    @test res.spot.fraction ≈ sum(P[near]) / res.evaluation.deposition.delivered && res.spot.mean > 0
end

@testset "foil target (no GL)" begin
    sess = DesignSession(starter = :foil, resolution = :coarse)
    @test sess.beams.preset[] === :omega_backlighter
    @test sess.review.targets[] == [:foil] && sess.review.hardware[] == [:main]
    build_scenario!(sess)
    res = sess.drive.result[]
    @test isempty(res.modes) && isnan(res.mean_flux)
    @test res.spot !== nothing && res.spot.mean > 0 && 0 < res.spot.fraction <= 1
    @test occursin("spot", drive_summary(res))
    mp = flux_map(sess.drive)
    @test mp.kind === :foil && maximum(mp.values) > 0
    sess.drive.spot_radius[] = 0.3
    @test sess.drive.result[].spot.radius == 0.3              # re-evaluated

    st = sess.optimize
    set_objective!(st, :irradiance)
    st.fields[] = [:r, :phi]
    st.by[] = :beam
    st.iterations[] = 2
    start_optimize!(sess; spawn = false)
    r = st.result[]
    @test r.completed && r.value <= r.initial_value
    @test r.before.spot !== nothing && r.after.spot !== nothing
    set_objective!(st, :legendre)
    start_optimize!(sess; spawn = false)
    @test occursin("requires a hohlraum", st.status[])

    # Back on a hohlraum, the NIF quads return.
    @test new_target!(sess, :hohlraum)
    @test sess.beams.preset[] === :nif_quads && sess.drive.scenario[] === nothing && !drive_stale(sess)
    @test sess.review.hardware[] == [:hohlraum_cap_top, :hohlraum_cap_bottom]
end

@testset "windows in the drive (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    # A closed and an open window are separate components and give a valid closed
    # enclosure.
    @test add_window!(sess.target)
    @test add_window!(sess.target; phi = 200.0, z = 2.0, width = 1.5, height = 1.5, open = true)
    build_scenario!(sess)
    res = sess.drive.result[]
    t = sess.target.target[]
    @test res isa DriveResult && res.evaluation.scenario.target === t
    @test sum(p.power for p in res.power) ≈ res.evaluation.deposition.delivered rtol = 1e-3
    @test any(p -> p.name == "window_1", res.power)
    @test all(isfinite, element_values(res, :radiosity))
    @test all(isnan, element_values(res, :laser)[elements(t, :hohlraum_window_2)])    # a hole
    # x-rays leave through the open window: its incident flux is a loss
    @test sum(res.solution.H[e] * t.elem_area[e] for e in elements(t, :hohlraum_window_2)) > 0
end

@testset "drive notes on a shielded capsule (no GL)" begin
    # A capsule under a one-sided disk whose radiating front faces away from it. One quad
    # from the top heats the front, so no surface that the capsule sees radiates, and the
    # capsule flux is exactly zero.
    sess = DesignSession(starter = :none, resolution = :coarse)
    ts, bt, dr, rv = sess.target, sess.beams, sess.drive, sess.review
    @test drive_problem(sess) == "The target is empty: insert a part first"
    @test clearance_problem(rv, Beam{Float64}[]) == "No beams are enabled"
    @test add_part!(ts, :sphere; name = :capsule, r1 = 1.0)
    @test add_part!(ts, :disk; name = :shield, z = 3.0, r1 = 3.0)
    @test drive_problem(sess) == ""
    ports = [b.port for b in bt.beams[]]
    k = argmax(i -> ports[i][3], eachindex(ports))
    edit_beam_set!(bt, setdiff(eachindex(ports), [k]), :power, "0")
    edit_beam_set!(bt, [k], :aim_x, "0.0")
    edit_beam_set!(bt, [k], :aim_y, "0.0")
    edit_beam_set!(bt, [k], :aim_z, "3.0")
    set_cavity!(dr, false)
    build_scenario!(sess)
    res = dr.result[]
    t = res.evaluation.scenario.target
    @test all(e -> t.elem_normal[e][3] > 0.99, elements(t, :shield))
    notes() = drive_notes(dr.result[]; observed = observed_name(ts), roled = roled_parts(ts))
    shorts() = [n.short for n in notes()]
    # Without an observed part, the drive gives the mean flux on all surfaces, and the
    # shield, which has no role, absorbs the light.
    @test "no observed surface" in shorts() && any(s -> occursin(r"^(99|100)\.\d% absorbed by parts without a role$", s), shorts())
    @test occursin(r": shield (99|100)\.\d%\.", only(n.text for n in notes() if endswith(n.short, "without a role")))
    @test occursin("on all surfaces", drive_summary(res)) && occursin(r"W/cm², Tr \d", surface_mean_text(res))
    @test startswith(flux_map_reason(res; observed = observed_name(ts)), "No flux map: no part has the Observed role")
    @test flux_map_reason(nothing) == "No flux map yet. Compute the drive first."
    @test occursin("delivered at 3ω by the enabled beams", delivered_text(res))
    @test task_status(sess, :drive)[1] === :attention && occursin("; no observed surface", task_status(sess, :drive)[2])

    # The observed capsule receives no flux. The summary and the tree show dashes, never
    # NaN, and the note gives the cause.
    @test set_part_role!(ts, part_index(ts, :capsule), :observed)
    @test set_part_role!(ts, part_index(ts, :shield), :wall)
    build_scenario!(sess)
    res = dr.result[]
    @test res.mean_flux == 0 && flux_map_reason(res; observed = observed_name(ts)) == ""
    @test shorts() == ["no flux on the observed surface"]
    @test occursin("no visible surface absorbs laser light", only(notes()).text)
    status = task_status(sess, :drive)
    @test !any(s -> occursin("NaN", s), (drive_summary(res), drive_summary(res; short = true), status[2]))
    @test status[1] === :attention && endswith(status[2], "; no flux on the observed surface")

    # Flipped, the shield absorbs the light on its outside face, which does not radiate.
    @test set_part_flag!(ts, part_index(ts, :shield), :inward, true)
    build_scenario!(sess)
    @test any(s -> occursin(r"^\d+(\.\d+)?% absorbed on outside faces$", s), shorts())

    # Unconverted light adds to the delivered power.
    set_participation!(bt, [k], 1, true)
    set_unconverted_ratio!(dr, 0.05, 0.0)
    @test occursin("unconverted", delivered_text(dr.result[]))
end

@testset "a note on an observed capsule shielded from the walls (no GL)" begin
    sess = DesignSession(resolution = :coarse)
    ts, dr = sess.target, sess.drive
    notes() = drive_notes(dr.result[]; observed = observed_name(ts), roled = roled_parts(ts))
    # In the hohlraum, the capsule receives about the walls' flux.
    build_scenario!(sess)
    @test dr.result[].shielding === nothing && !any(n -> occursin("shielded", n.short), notes())
    # An opaque shell without a role surrounds the capsule, as a capsule tent modeled as a
    # solid would. The capsule's flux then falls below the threshold share of the walls'
    # flux. Every ray from the capsule toward the walls intercepts the shell first, and the
    # note lists the shell.
    cap = ts.parts[][part_index(ts, :capsule)]
    @test add_part!(ts, :sphere; name = :tent, r1 = cap.values[:r1] + 0.3)
    build_scenario!(sess)
    sh = dr.result[].shielding
    @test sh !== nothing && sh.share < SHIELD_FLUX_SHARE && first(sh.parts) == (:tent, 1.0) && !sh.cavity
    n = only(n for n in notes() if startswith(n.short, "observed surface shielded"))
    @test n.short == "observed surface shielded by tent" &&
          occursin(r"^The observed surface receives .+% of the wall mean incident x-ray flux because tent \(100\.0% of wall rays\) lies between them\. For a capsule tent or entrance-hole window, enable Translucent film",
                   n.text)
    @test task_status(sess, :drive)[1] === :attention
    # With the Translucent film setting, the shell is in neither the drive nor the checks.
    # The drive on the whole target is built without it, and the capsule again receives
    # about the wall flux.
    @test part_in_drive(sess, :tent) && part_in_checks(sess, :tent)
    set_cavity!(dr, false; films = [:tent])
    @test drive_stale(sess) && !part_in_drive(sess, :tent) && !part_in_checks(sess, :tent)
    build_scenario!(sess)
    @test dr.result[].shielding === nothing && !(:tent in component_names(dr.scenario[].target)) &&
          :tent in component_names(ts.target[])
    # Excluding a film from the drive changes nothing, and including it removes the setting.
    @test set_part_included!(sess, [:tent], :drive, false) && dr.films[] == Set([:tent]) && isempty(ts.excluded[])
    @test set_part_included!(sess, [:tent], :drive, true) && isempty(dr.films[])
    @test part_in_drive(sess, :tent) && part_in_checks(sess, :tent) && drive_stale(sess)
    # The film setting of a part with a role applies only to a cavity selection.
    set_cavity!(dr, false; films = [:capsule])
    @test part_in_drive(sess, :capsule) && isempty(Controllers._omitted_parts(sess, ts.target[]))
end
