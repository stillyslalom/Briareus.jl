# Inference and compilation guards for the hot paths (CLAUDE.md, "Optimization path").
#
# 1. Functions that take user callables are compiled once for every callable. A second call
#    with new closure types does not add a method instance to the body
#    (`Base.@nospecializeinfer` with `@nospecialize`). `@nospecialize` by itself still
#    infers, and so instantiates, the body per closure type. Counting instances is
#    deterministic, unlike compile times. JET checks dispatch and inference but not
#    recompilation per closure.
# 2. The optimization path infers concrete types on Float64 and on the duals of the
#    optimizer (`@inferred`). JET finds no runtime dispatch in it (`report_opt`) and no
#    possible error (`report_call`) in it, the solves or the drive history.
# 3. The threaded deposition kernel allocates per task; behind the function barrier it
#    does not allocate per point.
# Add a case to 1 for each new function that takes closures, objectives or callbacks,
# and to 2 for each new function on the optimization path.
# The calls of the fixture have the argument types of the precompile workload, so they
# are fast with it. JET is a test-only dependency (Project.toml [extras]). In a standalone
# run without JET, its checks are skipped with a warning.

const _INF_JET = Base.find_package("JET") !== nothing
_INF_JET && @eval using JET

# Method instances of the body of keyword function `f` (its only method), inference-only
# ones included (`Base.bodyfunction` and `Base.specializations` are internal, present
# from Julia 1.10).
function _inf_body_instances(f)
    body = Base.bodyfunction(only(methods(f)))
    body === nothing && error("$f has no keyword body")
    return sum(m -> count(_ -> true, Base.specializations(m)), methods(body))
end

# Whether the JET analysis `report` (`JET.report_opt` or `JET.report_call`) of `f(args...)`
# reports nothing in Briareus frames; prints the reports otherwise. Base, Optim and
# ForwardDiff internals are outside this package.
function _inf_jet_clean(report, f, args...)
    r = report(f, Base.typesof(args...); target_modules = (Briareus,))
    ok = isempty(JET.get_reports(r))
    ok || show(stdout, r)
    return ok
end

# Bytes allocated by the threaded deposition kernel (warmed), behind a function barrier.
function _inf_kernel_allocs(op, beams, split = nothing)
    T = typeof(first(beams).power)
    frames = [Briareus.BeamFrame(b) for b in beams]
    screens = [Briareus._screen_frame(f, b) for (f, b) in zip(frames, beams)]
    slopes = [Briareus._cone_slopes(op.dirs[bi], frames[bi]) for bi in eachindex(beams)]
    nblock, nback = size(op.plan.boff, 1) - 1, length(op.plan.back)
    E = zeros(T, nelements(op.target))
    PB, LB, SB = zeros(T, length(beams), nblock), zeros(T, length(op.target.components), nback), zeros(T, nback)
    run() = Briareus._deposit_units!(E, PB, LB, SB, op, frames, screens, slopes, nothing, split)
    run()
    return minimum(@allocated(run()) for _ in 1:3)
end

# The same for the pass over beam sets that differ only in power (`_deposit_sets`), such as
# the phases of a phased scenario on one operator, with every beam live in every set.
function _inf_sets_allocs(op, sets, splits)
    b1 = first(sets)
    T = typeof(first(b1).power)
    frames = [Briareus.BeamFrame(remake(b; power = one(T))) for b in b1]
    screens = [Briareus._screen_frame(f, b) for (f, b) in zip(frames, b1)]
    slopes = [Briareus._cone_slopes(op.dirs[bi], frames[bi]) for bi in eachindex(b1)]
    nblock, nback, nk = size(op.plan.boff, 1) - 1, length(op.plan.back), length(sets)
    E = [zeros(T, nelements(op.target)) for _ in 1:nk]
    PB, SB = zeros(T, length(b1), nblock), zeros(T, nback)
    LB = [zeros(T, length(op.target.components), nback) for _ in 1:nk]
    P = [T[b.power for b in bs] for bs in sets]
    live = [collect(1:nk) for _ in b1]
    run() = Briareus._deposit_sets_units!(E, PB, LB, SB, op, frames, screens, slopes, P, splits, live)
    run()
    return minimum(@allocated(run()) for _ in 1:3)
end

# Method instances of the positional function `f` (all its methods), inference-only ones
# included.
_inf_instances(f) = sum(m -> count(_ -> true, Base.specializations(m)), methods(f))

# The optimizer's duals at `x` (its tag and chunk size; see `optimize_pointing`).
function _inf_duals(x)
    N = min(length(x), 12)
    D = ForwardDiff.Dual{ForwardDiff.Tag{Briareus._PointingTag,Float64}}
    return D.(x, Ref(ForwardDiff.Partials(ntuple(i -> Float64(i == 1), N))))
end

@testset "inference guards" begin
    geometry = (; length = 10.1, radius = 2.875, leh_radius = 1.55, capsule_radius = 0.9,
                h = 2.0, capsule_h = 0.9)
    t = hohlraum(; geometry...)
    quads = nif_quads(power = 8.0)
    p = GroupPointing(quads; fields = (:z, :r, :power))
    x0 = initial_parameters(p)
    xo = parameters(p; outer44 = (z = 5.20,), outer50 = (z = 5.01,))   # outer quads into the holes
    s = Scenario(t, p; observe = :capsule, viewfactor_kw = (; closed = true))
    keepout = (ApertureKeepOut(t), SphereKeepOut(t))
    objectives = (symmetry_objective(; drive = 1.0, keepout), asymmetry_objective(; keepout),
                  face_flux_objective(; flux = 1.0, rms_scale = 0.1, keepout))   # the capsule's elements as a "face"
    hardware = HardwareKeepOut(t, (:cap_top, :cap_bottom); targets = (:wall, :capsule))   # named parts
    # The TaLIS rules are 3ω clearance with the rule tolerance, which is about the aim and
    # so in the number type of the beams, and 3ω capture. Capture is checked landed on the
    # wall and continued past the outline onto the caps.
    talis_rules = (HardwareKeepOut(t, (:cap_top, :cap_bottom); targets = (:wall, :capsule), tolerance = 0.5,
                                   pivot = :aim, miss = :all),
                   CaptureKeepIn(t, (:wall, :cap_top, :cap_bottom)), CaptureKeepIn(t, (:cap_top, :cap_bottom); pivot = :aim),
                   IncidenceRule(t, (:wall, :capsule)), Omega1KeepOut(t, (:cap_top, :cap_bottom); resolution = 1e-6))
    tw =hohlraum(; geometry..., wall = Material(:Au; albedo = WallLossAlbedo(), conversion = 0.8))
    mw = RadiationModel(tw; F = s.model.F, closed = true)
    pulse = PulseShape([0.0, 1.0, 2.0], [0.0, 4.0, 4.0])
    history(beams_at, times; kw...) = drive_history(mw, s.deposition, beams_at, times; kw...)
    # spherical pointing fields on the capsule (absolute, and relative with split quads)
    ps = GroupPointing(quads; fields = (:theta_s, :dphi_s, :defocus, :power), radius = 0.9)
    xs0 = initial_parameters(ps)
    psr = GroupPointing(nif_beams(power = 2.0)[1:16]; by = :quad, relative = true, radius = 0.9,
                        fields = (:theta_s, :dphi_s, :split_theta, :split_phi))
    # a quad's beams split about its aim point (`:split`), absolute and relative
    psp = [GroupPointing(nif_beams(power = 2.0)[1:16]; by = :quad, fields = (:z, :r, :phi, :split), relative)
           for relative in (false, true)]
    xsp0 = initial_parameters(psp[1]) .+ 0.1
    # A corona surrounds the capsule; the quad spots reach it, so rays are live on both
    # paths. Pointing is in the frames of the entrance holes, with the bottom one mirrored
    # and one local aim per cone.
    L = geometry.length
    lehs = (Frame(Matrix(1.0I, 3, 3), (0.0, 0.0, L / 2)), Frame(Diagonal([1.0, -1.0, -1.0]), (0.0, 0.0, -L / 2)))
    pf = FramePointing(quads, b -> b.port[3] > 0 ? lehs[1] : lehs[2]; fields = (:u, :v, :w, :power))
    xf0 = initial_parameters(pf)
    # The composed parameterization holds the radial aims and has a power scale per cone
    # pair.
    pc = HeldParameters(PowerScales(p; by = b -> b.group in (:inner23, :inner30) ? :inner : :outer),
                        n -> endswith(n, ".r"))
    xc0 = initial_parameters(pc)
    # its subset with a cone dropped (`subset`'s default for the wrappers)
    pcs = subset(remake(s; parameterization = pc), findall(b -> b.group !== :inner23, quads)).param
    xcs0 = initial_parameters(pcs)
    corona = CoronaOperator(CoronaProfile(; critical_radius = 0.9, scale_length = 0.2, absorption = 0.9),
                            quads; ncone = 1, lmax = 4, spacing = 0.2, panels = 20)
    coronas = CoronaOperator(corona.profile, quads; ncone = 1, lmax = 4, spacing = 0.2, panels = 20,
                             shells = [0.7, 0.9, 1.2, 3.7])
    # VisRad's beam model with its cut tapered (`VisRadProfile(; taper)`)
    opv = DepositionOperator(t, quads; profile = VisRadProfile(; taper = 1.0))
    # the drive proxies of a deposition, made positive everywhere (types unchanged)
    _inf_positive(d) = (; ylm = d.ylm .+ 10 .* (eachindex(d.ylm) .== 1),
                        shell_ylm = d.shell_ylm .+ 10 .* (axes(d.shell_ylm, 1) .== 1))
    # The constraints are the wall-irradiance ceiling and the mode gate of the start,
    # with the augmented Lagrangian of an objective with both.
    ev_ref = evaluate(s, x0)
    c_ref = flux_ylm(ev_ref)
    ceilc, gatec = irradiance_ceiling(ev_ref, :wall), mode_gate(c_ref, fill(0.05, 4))
    dobj = drive_objective(; drive = 1.0, keepout)
    aug = Briareus._Augmented(objectives[2], (ceilc, gatec), ([0.5], [0.1, 0.0, 0.2, 0.0]), 3.0)
    # a keep-out's clearance per beam and the light on named parts as constraints
    clf, lightc = clearance_floor(hardware), light_ceiling(ev_ref, :cap_top, :cap_bottom)
    aug2 = Briareus._Augmented(dobj, (clf, lightc), (fill(0.1, length(quads)), [0.2]), 3.0)
    kktv = Briareus._KKTValues(objectives[2], (ceilc, gatec))   # objective and violations, stacked
    # the picket ceilings and the bubble linked to the picket (outer quads into the holes)
    pkw = (; pulses = pulse, window = (0.5, 1.5))
    pceil = picket_ceiling(evaluate(s, xo), :wall; pkw...)
    pmean = picket_ceiling(evaluate(s, xo), :wall; pkw..., measure = :weighted)
    # the published average (own powers, net of the scenario's model) and the corridor
    pavg = picket_ceiling(evaluate(s, xo), :wall; measure = :average, lpi = true)
    pcor = picket_ceiling(evaluate(s, xo), :wall; pkw..., measure = :corridor)
    bubble = BubbleAbsorption(radius = 2.875)
    bubble_shaped = BubbleAbsorption(profile = frustraum_profile(length = 10.1, waist_radius = 2.875, end_radius = 2.3))
    bubble_az = remake(bubble; azimuthal_width = 15.0, reference = quads)
    bubble_shaped_az = remake(bubble_shaped; azimuthal_width = 15.0, reference = quads)
    bubble_pl = plume_bubble(radius = 2.875)
    bubble_rf = plume_bubble(radius = 2.875, ne_tip = 0.036)
    heated = ablator_plasma([4.0, 6.4], [280.0, 290.0], t -> quads; radius = 1.1, thickness = 0.1, wall_radius = 2.875,
                            save = 0.6, zones = (10, 10))
    ablated = AblatorAbsorption(heated; inner = unique(b.group for b in quads))
    uncertain = InnerLossError(bubble, 0.5; inner = bubble.inner)
    # with the error in proportion to the change of the loss
    changed = InnerLossError(bubble, 0.5; change = 1.0, reference = quads, inner = bubble.inner)
    linked = PicketLinkedBubble(bubble, t, apply(p, xo); pkw...)
    linked_shaped = PicketLinkedBubble(bubble_shaped, t, apply(p, xo); pkw...)
    linked_az = PicketLinkedBubble(bubble_az, t, apply(p, xo); pkw...)
    linked_shaped_az = PicketLinkedBubble(bubble_shaped_az, t, apply(p, xo); pkw...)
    # phase 1's infeasibility and a relaxation's objective; the mode gate and the drive
    # floor from a reference evaluation
    infeas = Briareus._Infeasibility((ceilc, gatec, clf))
    relaxg = Briareus._Relaxed(gatec, 64.0)
    gatee, dfl = mode_gate(ev_ref, fill(0.05, 4)), drive_floor(ev_ref; fraction = 0.9)
    # one pointing over two phases (the second at fixed powers), and the augmented
    # Lagrangian of phase-bound objective and constraints
    pph = PhasedScenario(p, Phase(:a, s), Phase(:b, s; power = 6.0, scaled = false))
    xph = initial_parameters(pph.param)
    augph = Briareus._Augmented(in_phase(:a, objectives[2]), (in_phase(:a, ceilc), in_phase(:b, gatec)),
                                ([0.5], [0.1, 0.0, 0.2, 0.0]), 3.0)
    # the least re-pointing's objective (weights per cone)
    shobj = shift_objective(quads; weight = b -> b.group === :outer44 ? 2.0 : 1.0)
    # the pieces of a multi-phase re-pointing: the drive's ceiling, a shifted gate,
    # phases with separate powers (power scales read inside an objective), a keep-out
    # over every phase, and a picket ceiling measured on another target than its
    # reference's
    dcl = drive_ceiling(ev_ref; fraction = 1.1)
    gsh = mode_gate(ev_ref, fill(0.05, 4); shift = (2 => 0.01, (3, 1) => -0.005))
    pph2 = PhasedScenario(p, Phase(:a, s; power = 4.0), Phase(:b, s; power = 6.0, scaled = false))
    xph2 = initial_parameters(pph2.param) .+ 0.01
    regph = ev -> sum(abs2, power_scales(pph2, ev) .- 1)
    regw = power_scale_objective(pph2; reference = 1.1, weight = b -> b.group === :outer44 ? 2.0 : 1.0)
    augph2 = Briareus._Augmented(regph, (clf, in_phase(:a, dcl)), (fill(0.1, length(quads)), [0.2]), 3.0)
    clfa = clearance_floor(keepout[1])     # an aperture keep-out over the phases (one skipped)
    # the laser's limit on the written pulse of a phased design
    pcap = pulse_ceiling(pph2; pulses = PulseShape([0.0, 1.0, 2.0, 3.0], [3.0, 4.0, 5.0, 5.0]), times = (a = 1.0,),
                         power_max = 8.0, peak = 2.0)
    sw = Scenario(tw, p)
    pcross = picket_ceiling(evaluate(s, xo), :wall; measure = :average, lpi = true)
    # ceilings at the beam powers read from the deposition in the evaluation (the
    # optimizer's split scenario)
    pown = picket_ceiling(evaluate(s, xo), :wall)
    ssp = Briareus._with_split(s, Briareus._split_request((pavg, pown)))

    @testset "closures compile once" begin
        history(τ -> with_pulses(quads, pulse, τ), [0.5, 1.0]; record = sol -> sol)
        # the march and its parts: setup, step, loop, and records
        parts() = (_inf_body_instances(Briareus._init_history_state), _inf_instances(Briareus._solve_history_step!),
                   _inf_instances(Briareus._march_history!), _inf_instances(Briareus._record_history_step!))
        n, np = _inf_body_instances(Briareus._drive_history), parts()
        # new `beams_at`, `record` and `times` types
        history(τ -> with_pulses(quads, pulse, 0.9τ), 0.5:0.5:1.0; record = sol -> sol.H[1])
        @test _inf_body_instances(Briareus._drive_history) == n && parts() == np
        # options that are `nothing` or a value reuse the march (`_HistoryOptions`)
        history(τ -> with_pulses(quads, pulse, τ), [0.5, 1.0]; flux_change = 0.5, transition = 0.5, mband = nothing)
        @test _inf_instances(Briareus._march_history!) == np[3]
        # For unconverted light, new fraction functions reuse the body, whether given for
        # every beam, keyed, or one per beam.
        uq(r) = history(τ -> with_pulses(quads, pulse, τ), [0.5, 1.0]; unconverted = (omega1 = r, omega2 = 0.0))
        uq(τ -> 0.05)
        n = _inf_body_instances(Briareus._drive_history)
        uq(PulseShape([0.0, 1.0], [0.05, 0.02]))
        uq(τ -> 0.04τ)
        uq(Dict(g => (τ -> 0.03) for g in unique(b.group for b in quads)))
        uq([isodd(i) ? 0.05 : 0.0 for i in eachindex(quads)])
        @test _inf_body_instances(Briareus._drive_history) == n
        # and new prepulse functions, one for all beams or keyed
        up(pre) = history(τ -> with_pulses(quads, pulse, τ), [0.5, 1.0]; unconverted = (omega1 = 0.05, omega2 = 0.0),
                          prepulse = (omega1 = pre,))
        up(τ -> 1e-3)
        n = _inf_body_instances(Briareus._drive_history)
        up(PulseShape([0.0, 1.0], [1e-3, 0.0]))
        up(Dict(g => (τ -> 2e-3) for g in unique(b.group for b in quads)))
        @test _inf_body_instances(Briareus._drive_history) == n

        # For retuning, new limit, nominal, fraction and prepulse functions reuse the body.
        rref = history(τ -> with_pulses(quads, pulse, τ), [0.5, 1.0]; ylm = true, keep_albedo = true, mband = nothing)
        rt(lim, nom, r) = retune_drive(CapsuleModes(mw), s.deposition, quads, rref; limits = lim, nominal = nom,
                                       stay = 0.1, unconverted = (omega1 = r, omega2 = 0.0),
                                       prepulse = (omega1 = τ -> 0.0,))
        rt((k, τ) -> (0.0, 10.0), (k, τ) -> 4.0, 0.0)
        n = _inf_body_instances(retune_drive)
        rt((k, τ) -> (0.0, 9.0), (k, τ) -> 3.0, τ -> 0.0)
        rt((k, τ) -> (0.0, 8.0), (k, τ) -> 3.0, [isodd(i) ? (τ -> 0.0) : 0.0 for i in eachindex(quads)])
        # and new level functions, another quantity type, a uniform target
        ru(q, L) = retune_drive(q, s.deposition, quads, rref; target = :uniform, level = L)
        ru(CapsuleModes(mw), τ -> 1e-3)
        ru(CapsuleModes(mw; modes = (2 => 1.0,)), 2e-3)
        ru(FaceFlux(mw, :capsule), τ -> 1e-3 * τ)
        @test _inf_body_instances(retune_drive) == n

        # For a rules-of-engagement scan, new criterion, role and companion functions
        # reuse the body.
        roe(f, roles, companions) = roe_scan(s, quads, [ROECriterion(:c, f; green = 1, amber = 2)];
                                             pairs = :none, roles, companions)
        roe(ev -> mean_flux(ev), :part, nothing)
        n = _inf_body_instances(Briareus._roe_scan)
        roe(ev -> 2 * mean_flux(ev), b -> b.group, name -> nothing)
        roe(ev -> 3 * mean_flux(ev), b -> :drive, :opposite)
        @test _inf_body_instances(Briareus._roe_scan) == n

        # The beam schedule and laser–plasma models of the ablator plasma
        plasma_with(f; kw...) = ablator_plasma([4.0, 4.4], [280.0, 290.0], f; radius = 1.1, thickness = 0.1,
                                               wall_radius = 2.875, zones = (10, 10), kw...)
        plasma_with(t -> quads)
        n, np = _inf_instances(Briareus._ablator_plasma), _inf_instances(Briareus._ablator_heating!)
        plasma_with(t -> quads[1:4]; lpi = BubbleAbsorption(radius = 2.875))
        @test _inf_instances(Briareus._ablator_plasma) == n && _inf_instances(Briareus._ablator_heating!) == np

        optimize_pointing(s, objectives[1]; x0, iterations = 1, evaluations = 2)
        n = _inf_body_instances(optimize_pointing)
        # a new objective type and a callback
        optimize_pointing(s, asymmetry_objective(; drive = 1.0); x0, iterations = 1,
                          evaluations = 2, callback = st -> false)
        @test _inf_body_instances(optimize_pointing) == n
        # For constrained runs, new objective, constraint and callback types reuse the
        # bodies.
        optimize_pointing(s, objectives[1]; x0, iterations = 10, evaluations = 3, constraints = (ceilc, gatec))
        n = _inf_body_instances(optimize_pointing)
        nc = _inf_body_instances(Briareus._constrained_pointing)
        nl = _inf_body_instances(Briareus._lbfgsb)
        npr = _inf_body_instances(Briareus._pointing_result)
        nam = _inf_instances(Briareus._active_set_multipliers)
        cr = optimize_pointing(s, dobj; x0, iterations = 10, evaluations = 3, callback = st -> false,
                               constraints = [Constraint(:power, ev -> sum(b.power for b in ev.beams); upper = 400.0), clf])
        # a warm restart from a result, under a time limit, at a tighter inner tolerance
        # with an inner evaluation cap
        optimize_pointing(s, objectives[2]; from = cr, iterations = 10, evaluations = 3, time_limit = 1e3,
                          inner_reltol = 1e-12, inner_evaluations = 2,
                          constraints = [Constraint(:power, ev -> sum(b.power for b in ev.beams); upper = 390.0), clf])
        @test _inf_body_instances(optimize_pointing) == n
        @test _inf_body_instances(Briareus._constrained_pointing) == nc
        @test _inf_body_instances(Briareus._lbfgsb) == nl
        @test _inf_body_instances(Briareus._pointing_result) == npr
        @test _inf_instances(Briareus._active_set_multipliers) == nam
        # For phase 1 and the relaxations, new objective, constraint and callback types
        # reuse the bodies. A power cap below the box gives a verdict, and then each
        # violated constraint is relaxed until the budget ends.
        optimize_pointing(s, objectives[1]; x0, evaluations = 60, relaxation = true,
                          constraints = (Constraint(:power, ev -> sum(b.power for b in ev.beams); upper = 1.0), gatec))
        n1, nr = _inf_body_instances(Briareus._phase1), _inf_body_instances(Briareus._relaxations)
        optimize_pointing(s, dobj; x0, evaluations = 60, relaxation = true, callback = st -> false,
                          constraints = [Constraint(:power, ev -> sum(b.power^2 for b in ev.beams); upper = 2.0),
                                         gatee, dfl])
        @test _inf_body_instances(Briareus._phase1) == n1 && _inf_body_instances(Briareus._relaxations) == nr
        @test _inf_body_instances(Briareus._constrained_pointing) == nc
        # the bound sensitivities' gradient and the multipliers' Jacobian: new objective
        # and constraint types reuse the compiled bodies
        Briareus._scenario_gradient(s, objectives[1], x0)
        ng = _inf_instances(Briareus._scenario_gradient)
        Briareus._scenario_gradient(s, dobj, x0)
        @test _inf_instances(Briareus._scenario_gradient) == ng
        Briareus._scenario_jacobian(s, kktv, x0)
        nj, npj = _inf_instances(Briareus._scenario_jacobian), _inf_instances(Briareus._pointing_jacobian)
        Briareus._scenario_jacobian(s, Briareus._KKTValues(dobj, (clf, lightc)), x0)
        @test _inf_instances(Briareus._scenario_jacobian) == nj && _inf_instances(Briareus._pointing_jacobian) == npj
        # For a phased scenario, new objective, constraint and callback types reuse the
        # bodies.
        optimize_pointing(pph, in_phase(:a, objectives[1]); x0 = xph, iterations = 1, evaluations = 2)
        n = _inf_body_instances(optimize_pointing)
        optimize_pointing(pph, in_phase(:b, dobj); x0 = xph, iterations = 1, evaluations = 2, callback = st -> false)
        @test _inf_body_instances(optimize_pointing) == n
        optimize_pointing(pph, in_phase(:a, objectives[1]); x0 = xph, iterations = 10, evaluations = 3,
                          constraints = (in_phase(:a, ceilc), in_phase(:b, gatec)))
        nc = _inf_body_instances(Briareus._constrained_pointing)
        optimize_pointing(pph, ev -> dobj(ev[:b]); x0 = xph, iterations = 10, evaluations = 3, callback = st -> false,
                          constraints = [in_phase(:a, clf), in_phase(:b, dfl)])
        @test _inf_body_instances(Briareus._constrained_pointing) == nc
        # VisRad's hard cut (`smooth_cut`): the tapered run and its report under the cut,
        # new objective, constraint and callback types reuse the bodies
        sv = remake(s; deposition_kw = (; profile = VisRadProfile()))
        rv = optimize_pointing(sv, objectives[1]; x0, iterations = 1, evaluations = 2)
        @test isfinite(rv.tapered_value)
        n, nh = _inf_body_instances(optimize_pointing), _inf_instances(Briareus._hard_cut_result)
        optimize_pointing(sv, dobj; x0, iterations = 10, evaluations = 3, callback = st -> false,
                          constraints = (ceilc, gatec))
        @test _inf_body_instances(optimize_pointing) == n && _inf_instances(Briareus._hard_cut_result) == nh

        # For a placement sweep, new design and callback types reuse the compiled sweep.
        foilt = Target([backlighter_foil((90.0, 0.0); standoff = 5.0, n = 2)])
        sweep(d, cb) = placement_sweep(d, [0.0]; callback = cb)
        sweep(v -> (; target = foilt, beams = quads[1:1]), st -> false)
        n = _inf_instances(Briareus._sweep)
        sweep(v -> (; target = foilt, beams = quads[1:2]), st -> st.done > 5)
        @test _inf_instances(Briareus._sweep) == n

        # For unconverted-light histories, new fraction and prepulse functions reuse the
        # body.
        uh(r, pre) = unconverted_history(foilt, quads[1:1], pulse, [0.5, 1.0];
                                         ratio = (omega1 = r, omega2 = 0.0), prepulse = (omega1 = pre,))
        uh(τ -> 0.05, τ -> 0.0)
        n = _inf_body_instances(unconverted_history)
        uh(τ -> 0.04τ, PulseShape([0.0, 1.0], [0.0, 1e-4]))
        uh(Dict(quads[1].group => τ -> 0.03), τ -> 0.0)
        uh([τ -> 0.02], τ -> 0.0)
        @test _inf_body_instances(unconverted_history) == n

        # For pulse-shape groups, new class functions reuse the compiled grouping.
        mg = [1.0 + 0.1i + 0.01j for i in 1:6, j in 1:2]
        pulse_shape_groups(mg, 1:6; shapes = 2, class = i -> i <= 3)
        n = _inf_instances(Briareus._pulse_shape_groups)
        pulse_shape_groups(mg, 1:6; shapes = 2, class = i -> isodd(i))
        @test _inf_instances(Briareus._pulse_shape_groups) == n
    end

    @testset "optimization path infers" begin
        for x in (x0, _inf_duals(x0))   # Float64 and the optimizer's duals
            T = eltype(x)
            beams = @inferred apply(p, x)
            @test beams isa Vector{Beam{T}}
            @test (@inferred deposit(s.deposition, beams)).element isa Vector{T}
            @test (@inferred deposit(s.deposition, beams; absorption = T(0.9))).element isa Vector{T}
            @test (@inferred deposit(corona, beams)).ylm isa Vector{T}
            @test (@inferred aperture_clearance(keepout[1], beams)) isa Vector{T}
            @test (@inferred sphere_clearance(keepout[2], beams)) isa Vector{T}
            @test (@inferred hardware_clearance(hardware, beams)) isa Vector{T}
            @test (@inferred keepout_penalty((keepout..., hardware), beams)) isa T
            @test all(r -> (@inferred keepout_clearance(r, beams)) isa Vector{T}, talis_rules)
            @test (@inferred keepout_penalty(talis_rules, beams)) isa T
            dc = _inf_positive(@inferred deposit(coronas, beams))
            @test dc.shell_ylm isa Matrix{T}
            @test (@inferred ablation_pressure_proxy(coronas, dc)) isa Vector{T}
            ev = evaluate(s, x)   # `Scenario.lpi` is dynamic by design: one dispatch per call
            @test (@inferred flux_moments(ev)) isa Vector{T}
            @test (@inferred mean_flux(ev)) isa T
            @test (@inferred objectives[1](ev)) isa T
            @test (@inferred objectives[2](ev)) isa T
            @test (@inferred objectives[3](ev)) isa T
            @test (@inferred face_mean_flux(ev)) isa T
            @test (@inferred face_nonuniformity(ev)) isa T
            c = flux_ylm(ev)
            @test (@inferred mode_rms(c, 6)) isa T
            @test (@inferred mode_rms(c, 6; m = :nonzero)) isa T
            # constraints
            @test (@inferred peak_irradiance(ev, :wall)) isa T
            @test (@inferred irradiance_norm(ev, :wall)) isa T
            # names given as strings convert where they enter
            @test (@inferred peak_irradiance(ev, "wall")) isa T
            @test (@inferred light_fraction(ev, "wall")) isa T
            @test (@inferred mode_rms(c, 6; m = "nonzero")) isa T
            @test (@inferred mode_departure(ev, c_ref; m = "zero")) isa Vector{T}
            @test (@inferred mode_departure(ev, c_ref)) isa Vector{T}
            @test (@inferred ceilc.f(ev)) isa T
            @test (@inferred gatec.f(ev)) isa Vector{T}
            @test (@inferred dobj(ev)) isa T
            @test (@inferred aug(ev)) isa T
            @test (@inferred clf.f(ev)) isa Vector{T}
            @test (@inferred lightc.f(ev)) isa T
            @test (@inferred aug2(ev)) isa T
            @test (@inferred kktv(ev)) isa Vector{T}
            @test (@inferred infeas(ev)) isa T
            @test (@inferred relaxg(ev)) isa T
            @test (@inferred gatee.f(ev)) isa Vector{T}
            @test (@inferred dfl.f(ev)) isa T
            @test (@inferred shobj(ev)) isa T
        end
        # The phased path covers the beams per phase, the constraint and objective of a
        # phase, and the augmented Lagrangian over the phases.
        for x in (xph, _inf_duals(xph))
            T = eltype(x)
            @test (@inferred apply(pph.param, x)) isa PerPhase{Vector{Beam{T}}}
            ev = evaluate(pph, x)
            @test (@inferred in_phase(:a, gatec).f(ev)) isa Vector{T}
            @test (@inferred in_phase(:b, dobj)(ev)) isa T
            @test (@inferred augph(ev)) isa T
            # its phases on one operator in one pass (`_deposit_sets`), one keeping a group set
            bp = apply(pph.param, x)
            sets = [bp[:a], bp[:b]]
            spl = [Briareus._GroupSplit([[:outer44, :outer50]], bp[:a], nelements(t), T),
                   Briareus._GroupSplit(Vector{Symbol}[], bp[:b], nelements(t), T)]
            @test (@inferred Briareus._deposit_sets(s.deposition, sets, spl)) isa Vector{Briareus.Deposition{T}}
        end
        # the pieces of a multi-phase re-pointing:
        # - drive ceiling;
        # - shifted gate;
        # - power scales in an objective;
        # - keep-out over every phase;
        # - picket ceiling on a target other than the reference target.
        for x in (xph2, _inf_duals(xph2))
            T = eltype(x)
            ev = evaluate(pph2, x)
            @test (@inferred power_scales(pph2, ev)) isa Vector{T}
            @test (@inferred power_scales(pph2, apply(pph2.param, x))) isa Vector{T}
            @test (@inferred clf.f(ev)) isa Vector{T} && (@inferred clfa.f(ev)) isa Vector{T}
            @test (@inferred augph2(ev)) isa T
            @test (@inferred dcl.f(ev[:a])) isa T && (@inferred gsh.f(ev[:a])) isa Vector{T}
            @test (@inferred regw(ev)) isa T && (@inferred mode_departure(ev[:a], c_ref; m = :zero)) isa Vector{T}
            @test (@inferred pcap.f(ev)) isa Vector{T}
        end
        # the outer picket fluence and the bubble's picket ratio from it (outer quads aimed
        # into the entrance holes)
        for x in (xo, _inf_duals(xo))
            T = eltype(x)
            fl = @inferred picket_fluence(s.deposition, apply(p, x))
            @test fl isa PicketFluence{T} && (@inferred picket_ratio(fl, fl; at = 1.1)) isa T
            @test (@inferred remake(BubbleAbsorption(radius = 2.875); picket_ratio = fl.mean / fl.mean)) isa
                  BubbleAbsorption{T}
            # the picket ceilings and the linked bubble
            ev, bs = evaluate(s, x), apply(p, x)
            @test (@inferred picket_irradiance(ev, :wall; pkw...)) isa T
            @test (@inferred pceil.f(ev)) isa T && (@inferred pmean.f(ev)) isa T
            @test (@inferred pavg.f(ev)) isa T && (@inferred pcor.f(ev)) isa T
            @test (@inferred pcross.f(evaluate(sw, x))) isa T        # on another target
            evs = evaluate(ssp, x)                                     # from the evaluation's split
            @test (@inferred pavg.f(evs)) isa T && (@inferred pown.f(evs)) isa T
            @test (@inferred Briareus._deposit(s.deposition, bs, getfield(evs, :_split))).element isa Vector{T}
            @test (@inferred linked_bubble(linked, bs)) isa BubbleAbsorption{T}
            @test all(m -> (@inferred linked_bubble(m, bs)) isa BubbleAbsorption{T}, (linked_shaped, linked_az, linked_shaped_az))
            # The bubble and the linked bubble act on the beams at 6 ns, with clipping and
            # the ridge stop.
            @test all(m -> (@inferred apply_lpi(m, bs, 6.0)) isa Vector{Beam{T}},
                      (bubble, bubble_shaped, bubble_az, bubble_shaped_az, bubble_pl, bubble_rf, linked, linked_shaped,
                       linked_az, linked_shaped_az, ablated, uncertain, changed))
            @test all(m -> (@inferred lpi_deposit(m, s.deposition, bs, 6.0)).element isa Vector{T},
                      (bubble, bubble_rf, linked, uncertain))
        end
        # pointing on the capsule sphere (polar direct drive), with split quads
        for x in (xs0, _inf_duals(xs0))
            T = eltype(x)
            beams = @inferred apply(ps, x)
            @test beams isa Vector{Beam{T}}
            @test (@inferred deposit(s.deposition, beams)).element isa Vector{T}
            @test (@inferred apply(psr, zeros(T, nparams(psr)))) isa Vector{Beam{T}}
        end
        # a quad's split
        for x in (xsp0, _inf_duals(xsp0)), q in psp
            @test (@inferred apply(q, x)) isa Vector{Beam{eltype(x)}}
        end
        # pointing in frames
        for x in (xf0, _inf_duals(xf0))
            T = eltype(x)
            beams = @inferred apply(pf, x)
            @test beams isa Vector{Beam{T}}
            @test (@inferred deposit(s.deposition, beams)).element isa Vector{T}
            @test (@inferred to_chamber(lehs[2], x[1:3])) isa Briareus.SVector{3,T}
        end
        # composed parameterizations
        for x in (xc0, _inf_duals(xc0))
            @test (@inferred apply(pc, x)) isa Vector{Beam{eltype(x)}}
        end
        for x in (xcs0, _inf_duals(xcs0))
            @test (@inferred apply(pcs, x)) isa Vector{Beam{eltype(x)}}
        end
        # VisRad's beam model, tapered
        for x in (x0, _inf_duals(x0))
            T = eltype(x)
            beams = apply(p, x)
            @test (@inferred deposit(opv, beams)).element isa Vector{T}
            @test (@inferred intensity(opv.profile, beams[1], Vec3(0.0, 0.0, 4.0))) isa T
        end
        @test (@inferred flux_response(s.model, s.observed)) isa Matrix{Float64}
        # a dual absorption on Float64 beams promotes the deposition
        ηd = only(_inf_duals([0.9]))
        @test (@inferred deposit(s.deposition, quads; absorption = ηd)).element isa Vector{typeof(ηd)}
        # blowoff-inertia rocket model on Float64 and ForwardDiff duals
        rt_ts, rt_Tr = [0.0, 2.0, 5.0, 8.0], [0.0, 120.0, 290.0, 300.0]
        for f in (1.0, only(_inf_duals([1.0])))
            Tf = typeof(f)
            rr = @inferred rocket_implosion(rt_ts, rt_Tr; radius = 1.1, mass = 4.0,
                                            fuel_mass = 0.22, flux_scale = f, dt = 0.05)
            @test rr isa RocketRadius{Tf}
            @test (@inferred radius_fraction(rr, 6.0)) isa Tf
            @test (@inferred asymmetry_cliff(2.0 * f)).nRKE isa Tf
            @test (@inferred mode_rke_fraction(2, 0.4 * f)) isa Tf
            @test (@inferred mode_rke_fraction(2, -0.4 * f)) isa Tf
            @test (@inferred callahan_p2_metric(; picket_fluence = 1.1 * f, fill = 0.45,
                                                pulse_length = 7.7, capsule_radius = 1.076,
                                                hohlraum_radius = 3.36)) isa Tf
        end
    end

    if _INF_JET
        @testset "JET" begin
            # The operator build has no runtime dispatch. JET follows the serial branch of
            # `_tforeach_slot` into the per-unit sampling (`_operator_points`), the back
            # sides and the join of the units (from 1.11, as the deposition below).
            if VERSION >= v"1.11"
                @test _inf_jet_clean(JET.report_opt, DepositionOperator, t, quads)
                @test _inf_jet_clean(JET.report_opt, (t, q) -> DepositionOperator(t, q; profile = VisRadProfile()),
                                     t, quads)
            end
            dep = deposit(s.deposition, quads)
            for x in (x0, _inf_duals(x0))
                beams, ev = apply(p, x), evaluate(s, x)
                # no runtime dispatch in the per-evaluation kernels (the objectives
                # dispatch by design on `Evaluation.scenario` in the uncached moments,
                # as the solves do on albedo models and the model's storage). Julia 1.10's
                # inference leaves per-beam setup dynamic (a comprehension capturing `T`,
                # `Union{Nothing,…}` profile fields) that later versions resolve, so the
                # deposition and keep-out checks run from 1.11.
                @test _inf_jet_clean(JET.report_opt, apply, p, x)
                if VERSION >= v"1.11"
                    @test _inf_jet_clean(JET.report_opt, deposit, s.deposition, beams)
                    @test _inf_jet_clean(JET.report_opt, (o, b, η) -> deposit(o, b; absorption = η),
                                         s.deposition, beams, eltype(x)(0.9))
                    @test _inf_jet_clean(JET.report_opt, keepout_penalty, keepout, beams)
                    @test _inf_jet_clean(JET.report_call, aperture_clearance, keepout[1], beams)
                    @test _inf_jet_clean(JET.report_opt, hardware_clearance, hardware, beams)
                    @test _inf_jet_clean(JET.report_call, hardware_clearance, hardware, beams)
                    @test all(r -> _inf_jet_clean(JET.report_opt, keepout_clearance, r, beams) &&
                                   _inf_jet_clean(JET.report_call, keepout_clearance, r, beams), talis_rules)
                    @test _inf_jet_clean(JET.report_opt, deposit, corona, beams)
                    @test _inf_jet_clean(JET.report_opt, deposit, coronas, beams)
                end
                # no possible errors
                @test _inf_jet_clean(JET.report_call, (o, b, η) -> deposit(o, b; absorption = η),
                                     s.deposition, beams, eltype(x)(0.9))
                @test _inf_jet_clean(JET.report_call, deposit, corona, beams)
                dc = _inf_positive(deposit(coronas, beams))
                @test _inf_jet_clean(JET.report_opt, ablation_pressure_proxy, coronas, dc)
                @test _inf_jet_clean(JET.report_call, ablation_pressure_proxy, coronas, dc)
                @test _inf_jet_clean(JET.report_call, evaluate, s, x)
                @test _inf_jet_clean(JET.report_call, flux_moments, ev)
                @test _inf_jet_clean(JET.report_call, objectives[1], ev)
                @test _inf_jet_clean(JET.report_call, objectives[2], ev)
                @test _inf_jet_clean(JET.report_call, objectives[3], ev)
                @test _inf_jet_clean(JET.report_call, mode_rms, flux_ylm(ev), 6)
                # For constraints, the per-element and per-degree kernels have no dispatch,
                # and the constraint values and the augmented Lagrangian have no possible
                # errors.
                P = evaluate(s, x).deposition.element
                @test _inf_jet_clean(JET.report_opt, Briareus._irradiance_norm, P, t, elements(t, :wall), 32.0)
                @test _inf_jet_clean(JET.report_opt, mode_departure, flux_ylm(ev), c_ref)
                @test _inf_jet_clean(JET.report_opt, Briareus._al_term, flux_ylm(ev)[1:4], zeros(4), 2.0)
                @test _inf_jet_clean(JET.report_call, ceilc.f, ev)
                @test _inf_jet_clean(JET.report_call, gatec.f, ev)
                @test _inf_jet_clean(JET.report_call, dobj, ev)
                @test _inf_jet_clean(JET.report_call, aug, ev)
                @test _inf_jet_clean(JET.report_call, clf.f, ev)
                @test _inf_jet_clean(JET.report_call, lightc.f, ev)
                @test _inf_jet_clean(JET.report_opt, lightc.f, ev)
                @test _inf_jet_clean(JET.report_call, aug2, ev)
                @test _inf_jet_clean(JET.report_call, kktv, ev)
                # For phase 1 and the relaxations, the kernels have no dispatch and the
                # objectives have no possible errors. The gate and the floor come from an
                # evaluation.
                @test _inf_jet_clean(JET.report_opt, Briareus._hinge2, flux_ylm(ev)[1:4])
                @test _inf_jet_clean(JET.report_opt, Briareus._positive_norm, flux_ylm(ev)[1:4], 64.0)
                @test _inf_jet_clean(JET.report_call, infeas, ev)
                @test _inf_jet_clean(JET.report_call, relaxg, ev)
                @test _inf_jet_clean(JET.report_call, gatee.f, ev)
                @test _inf_jet_clean(JET.report_call, dfl.f, ev)
                @test _inf_jet_clean(JET.report_opt, Briareus._mean_shift2, shobj, ev.beams)
                @test _inf_jet_clean(JET.report_call, shobj, ev)
            end
            # The outer picket fluence has no dispatch (from 1.11, as for the deposition)
            # and no errors.
            for x in (xo, _inf_duals(xo))
                VERSION >= v"1.11" && @test _inf_jet_clean(JET.report_opt, picket_fluence, s.deposition, apply(p, x))
                @test _inf_jet_clean(JET.report_call, picket_fluence, s.deposition, apply(p, x))
                # the picket ceilings and the linked bubble: no dispatch (from 1.11), no errors
                ev, bs = evaluate(s, x), apply(p, x)
                if VERSION >= v"1.11"
                    @test _inf_jet_clean(JET.report_opt, pceil.f, ev) && _inf_jet_clean(JET.report_opt, pmean.f, ev)
                    @test _inf_jet_clean(JET.report_opt, pavg.f, ev) && _inf_jet_clean(JET.report_opt, pcor.f, ev)
                    @test _inf_jet_clean(JET.report_opt, pcross.f, evaluate(sw, x))      # on another target
                    evs = evaluate(ssp, x)                                                # from the split
                    @test _inf_jet_clean(JET.report_opt, pavg.f, evs) && _inf_jet_clean(JET.report_opt, pown.f, evs)
                    @test _inf_jet_clean(JET.report_opt, Briareus._deposit, s.deposition, bs, getfield(evs, :_split))
                    @test _inf_jet_clean(JET.report_opt, linked_bubble, linked, bs)
                    @test all(m -> _inf_jet_clean(JET.report_opt, linked_bubble, m, bs), (linked_shaped, linked_az, linked_shaped_az))
                    @test all(m -> _inf_jet_clean(JET.report_opt, (q, b) -> apply_lpi(q, b, 6.0), m, bs),
                              (linked, linked_shaped, linked_az, linked_shaped_az))
                    @test all(m -> _inf_jet_clean(JET.report_opt, (q, o, b) -> lpi_deposit(q, o, b, 6.0), m, s.deposition, bs),
                              (bubble, bubble_shaped, bubble_pl, bubble_rf, linked, linked_shaped))
                end
                # The clipping of the bubble has no dispatch on either version.
                @test all(m -> _inf_jet_clean(JET.report_opt, (q, b) -> apply_lpi(q, b, 6.0), m, bs),
                          (bubble, bubble_shaped, bubble_az, bubble_shaped_az, bubble_pl, bubble_rf, uncertain))
                @test all(m -> _inf_jet_clean(JET.report_call, (q, b) -> apply_lpi(q, b, 6.0), m, bs),
                          (ablated, uncertain, changed))
                @test _inf_jet_clean(JET.report_opt, Briareus._ablator_rays, ablated,
                                     Briareus._ablator_slice(heated, 6.0)..., bs[1], typeof(bs[1].power))
                @test _inf_jet_clean(JET.report_call, pceil.f, ev) && _inf_jet_clean(JET.report_call, pmean.f, ev)
                @test _inf_jet_clean(JET.report_call, pavg.f, ev) && _inf_jet_clean(JET.report_call, pcor.f, ev)
                @test _inf_jet_clean(JET.report_call, pcross.f, evaluate(sw, x))
                @test _inf_jet_clean(JET.report_call, evaluate, ssp, x)
                @test _inf_jet_clean(JET.report_call, pavg.f, evaluate(ssp, x)) &&
                      _inf_jet_clean(JET.report_call, pown.f, evaluate(ssp, x))
                @test all(m -> _inf_jet_clean(JET.report_call, (q, b) -> apply_lpi(q, b, 6.0), m, bs) &&
                               _inf_jet_clean(JET.report_call, (q, o, b) -> lpi_deposit(q, o, b, 6.0), m, s.deposition, bs),
                          (bubble, bubble_shaped, bubble_pl, bubble_rf, linked, linked_shaped))
            end
            # Spherical pointing fields have no dispatch (from 1.11, as for the deposition
            # checks above) and no possible errors.
            for x in (xs0, _inf_duals(xs0))
                if VERSION >= v"1.11"
                    @test _inf_jet_clean(JET.report_opt, apply, ps, x)
                    @test _inf_jet_clean(JET.report_opt, deposit, s.deposition, apply(ps, x))
                    @test _inf_jet_clean(JET.report_opt, apply, psr, zeros(eltype(x), nparams(psr)))
                end
                @test _inf_jet_clean(JET.report_call, apply, ps, x)
                @test _inf_jet_clean(JET.report_call, apply, psr, zeros(eltype(x), nparams(psr)))
            end
            # a quad's split: no dispatch, no possible errors
            for x in (xsp0, _inf_duals(xsp0)), q in psp
                @test _inf_jet_clean(JET.report_opt, apply, q, x)
                @test _inf_jet_clean(JET.report_call, apply, q, x)
            end
            # Pointing in frames has no dispatch and no possible errors.
            for x in (xf0, _inf_duals(xf0))
                @test _inf_jet_clean(JET.report_call, apply, pf, x)
                if VERSION >= v"1.11"
                    @test _inf_jet_clean(JET.report_opt, apply, pf, x)
                    @test _inf_jet_clean(JET.report_opt, deposit, s.deposition, apply(pf, x))
                end
            end
            # Composed parameterizations have no dispatch and no possible errors.
            for (q, x) in ((pc, xc0), (pc, _inf_duals(xc0)), (pcs, xcs0), (pcs, _inf_duals(xcs0)))
                @test _inf_jet_clean(JET.report_opt, apply, q, x)
                @test _inf_jet_clean(JET.report_call, apply, q, x)
            end
            # VisRad's beam model, tapered: no dispatch (from 1.11, as the deposition
            # checks above), no possible errors
            for x in (x0, _inf_duals(x0))
                VERSION >= v"1.11" && @test _inf_jet_clean(JET.report_opt, deposit, opv, apply(p, x))
                @test _inf_jet_clean(JET.report_call, deposit, opv, apply(p, x))
            end
            @test _inf_jet_clean(JET.report_call, flux_response, s.model, s.observed)
            @test _inf_jet_clean(JET.report_call, solve, s.model, dep)
            @test _inf_jet_clean(JET.report_call, (m, d) -> solve(m, d; time = 1.0), mw, dep)
            # per-color x-ray sources of unconverted light
            ucp = (omega1 = 0.01 .* dep.element, omega2 = 0.002 .* dep.element, colors = nif_unconverted())
            @test _inf_jet_clean(JET.report_call, (m, d, u) -> solve(m, d; unconverted = u), s.model, dep, ucp)
            @test _inf_jet_clean(JET.report_call, (m, o, u) -> flux_response(m, o; unconverted = u),
                                 s.model, s.observed, ucp)
            @test _inf_jet_clean(JET.report_call, history,
                                 τ -> with_pulses(quads, pulse, τ), [0.5, 1.0])
            # the history's deposition with the M-band's per-group split (from 1.11, as
            # the deposition checks above)
            if VERSION >= v"1.11"
                @test _inf_jet_clean(JET.report_opt, Briareus._deposit, s.deposition, quads,
                                     Briareus._mband_split(nif_mband(), t, quads))
            end
            @test _inf_jet_clean(JET.report_call, (s, o, x) -> optimize_pointing(s, o; x0 = x),
                                 s, objectives[1], x0)
            @test _inf_jet_clean(JET.report_call, (s, o, x, c) -> optimize_pointing(s, o; x0 = x, constraints = c),
                                 s, objectives[1], x0, (ceilc, gatec))
            @test _inf_jet_clean(JET.report_call,
                                 (s, o, x, c) -> optimize_pointing(s, o; x0 = x, constraints = c, relaxation = true),
                                 s, objectives[1], x0, (ceilc, gatec))
            # On the phased path, the beams per phase have no dispatch, and they, the
            # evaluations, the augmented Lagrangian and a constrained run have no possible
            # errors.
            for x in (xph, _inf_duals(xph))
                @test _inf_jet_clean(JET.report_opt, apply, pph.param, x)
                @test _inf_jet_clean(JET.report_call, apply, pph.param, x)
                @test _inf_jet_clean(JET.report_call, evaluate, pph, x)
                @test _inf_jet_clean(JET.report_call, augph, evaluate(pph, x))
                # the phases' one deposition pass: no dispatch (from 1.11, as the deposition)
                if VERSION >= v"1.11"
                    bp = apply(pph.param, x)
                    T = eltype(x)
                    spl = [Briareus._GroupSplit([[:outer44, :outer50]], bp[:a], nelements(t), T),
                           Briareus._GroupSplit(Vector{Symbol}[], bp[:b], nelements(t), T)]
                    @test _inf_jet_clean(JET.report_opt, Briareus._deposit_sets, s.deposition, [bp[:a], bp[:b]], spl)
                end
            end
            @test _inf_jet_clean(JET.report_call, (s, o, x, c) -> optimize_pointing(s, o; x0 = x, constraints = c),
                                 pph, in_phase(:a, objectives[1]), xph, (in_phase(:a, ceilc), in_phase(:b, gatec)))
            # the pieces of a multi-phase re-pointing: no possible errors; no dispatch in
            # reading the scales
            for x in (xph2, _inf_duals(xph2))
                ev = evaluate(pph2, x)
                @test _inf_jet_clean(JET.report_opt, Briareus._read_scales, pph2.param, apply(pph2.param, x).values)
                @test _inf_jet_clean(JET.report_call, power_scales, pph2, ev)
                @test _inf_jet_clean(JET.report_call, clf.f, ev) && _inf_jet_clean(JET.report_call, augph2, ev)
                @test _inf_jet_clean(JET.report_call, clfa.f, ev)
                VERSION >= v"1.11" && @test _inf_jet_clean(JET.report_opt, clfa.f, ev)
                @test _inf_jet_clean(JET.report_call, dcl.f, ev[:a]) && _inf_jet_clean(JET.report_call, gsh.f, ev[:a])
                @test _inf_jet_clean(JET.report_call, regw, ev) && _inf_jet_clean(JET.report_opt, regw, ev)
                @test _inf_jet_clean(JET.report_call, pcap.f, ev) && _inf_jet_clean(JET.report_opt, pcap.f, ev)
                @test _inf_jet_clean(JET.report_opt, (e, c) -> mode_departure(e, c; m = :nonzero), flux_ylm(ev[:a]), c_ref)
            end
            # a warm restart from a constrained result
            r1 = optimize_pointing(s, objectives[1]; x0, iterations = 10, evaluations = 2, constraints = (ceilc, gatec))
            @test _inf_jet_clean(JET.report_call, (s, o, r, c) -> optimize_pointing(s, o; from = r, constraints = c,
                                                                                     inner_reltol = 1e-12, inner_evaluations = 2),
                                 s, objectives[1], r1, (ceilc, gatec))
            # blowoff-inertia rocket model: no runtime dispatch and no possible errors
            rt_ts, rt_Tr = [0.0, 2.0, 5.0, 8.0], [0.0, 120.0, 290.0, 300.0]
            for f in (1.0, only(_inf_duals([1.0])))
                @test _inf_jet_clean(JET.report_opt,
                                     (ts, Tr, fs) -> rocket_implosion(ts, Tr; radius = 1.1, mass = 4.0,
                                                                      fuel_mass = 0.22, flux_scale = fs, dt = 0.05),
                                     rt_ts, rt_Tr, f)
                @test _inf_jet_clean(JET.report_call,
                                     (ts, Tr, fs) -> rocket_implosion(ts, Tr; radius = 1.1, mass = 4.0,
                                                                      fuel_mass = 0.22, flux_scale = fs, dt = 0.05),
                                     rt_ts, rt_Tr, f)
                @test _inf_jet_clean(JET.report_opt, asymmetry_cliff, 2.0 * f)
                @test _inf_jet_clean(JET.report_call, asymmetry_cliff, 2.0 * f)
                @test _inf_jet_clean(JET.report_opt, mode_rke_fraction, 2, -0.4 * f)
                @test _inf_jet_clean(JET.report_call, mode_rke_fraction, 2, -0.4 * f)
                @test _inf_jet_clean(JET.report_opt,
                                     x -> callahan_p2_metric(; picket_fluence = x, fill = 0.45,
                                                             pulse_length = 7.7, capsule_radius = 1.076,
                                                             hohlraum_radius = 3.36), 1.1 * f)
                @test _inf_jet_clean(JET.report_call,
                                     x -> callahan_p2_metric(; picket_fluence = x, fill = 0.45,
                                                             pulse_length = 7.7, capsule_radius = 1.076,
                                                             hohlraum_radius = 3.36), 1.1 * f)
            end
        end
    else
        @warn "JET is not in the environment: test/inference.jl skips its JET checks"
    end

    @testset "volume CBET march" begin
        # The factors are Float64 or duals, and the exchange between groups is optional.
        two = TwoZoneCBET(leh_z = 5.05, outside = (; clamp = 5e-4), inside = (; clamp = 5e-4))
        vol = VolumeCBET(two; cell = 0.3, dz = 0.5)
        for D in (Float64, eltype(_inf_duals(x0)))
            bl = [remake(b; aim = D.(b.aim)) for b in quads if b.port[3] > 0][1:4]
            gr = unique(b.group for b in bl)
            setup = Briareus._volume_setup(D, vol, vol.profile, bl, gr, 0.0)
            λ = ones(D, 2length(gr), 2length(gr))
            @test (@inferred Briareus._volume_run(setup, λ)).gain isa Vector{D}
            if _INF_JET
                for args in ((setup, λ), (setup, λ, zero(λ)))
                    VERSION >= v"1.11" && @test _inf_jet_clean(JET.report_opt, Briareus._volume_run, args...)
                    @test _inf_jet_clean(JET.report_call, Briareus._volume_run, args...)
                end
            end
        end
    end

    @testset "threaded kernel allocates per task" begin
        # a boxed capture allocates per point (1.8 million here); the tasks' overhead
        # is ~1 kB each
        bound = 4096 * (Threads.nthreads() + 1)
        @test _inf_kernel_allocs(s.deposition, apply(p, x0)) < bound
        @test _inf_kernel_allocs(s.deposition, apply(p, _inf_duals(x0))) < bound
        # with the per-group (M-band) split of `drive_history`
        sp = Briareus._mband_split(nif_mband(), t, quads)
        @test _inf_kernel_allocs(s.deposition, quads, sp) < bound
        # with the group sets' split of `evaluate`, on duals
        bd = apply(p, _inf_duals(x0))
        @test _inf_kernel_allocs(s.deposition, bd, getfield(evaluate(ssp, _inf_duals(x0)), :_split)) < bound
        # VisRad's beam model, tapered
        @test _inf_kernel_allocs(opv, apply(p, _inf_duals(x0))) < bound
        # phases on one operator in one pass, on duals, one keeping a group set
        bp = apply(pph.param, _inf_duals(xph))
        Td = eltype(_inf_duals(xph))
        spl = [Briareus._GroupSplit([[:outer44, :outer50]], bp[:a], nelements(t), Td),
               Briareus._GroupSplit(Vector{Symbol}[], bp[:b], nelements(t), Td)]
        @test _inf_sets_allocs(s.deposition, [bp[:a], bp[:b]], spl) < bound
    end
end
