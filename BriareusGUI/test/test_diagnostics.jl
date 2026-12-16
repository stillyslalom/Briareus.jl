# This file tests diagnostic definitions in the window: the list of definitions found
# (built-in, from a folder, from the session), several recorded per drive history, the
# folders preference, and the definitions saved with a session.

# A definition file in `dir`.
function _defn(dir, id, body)
    write(joinpath(dir, id * ".toml"), "schema = 1\nid = \"$id\"\n" * body)
    return joinpath(dir, id * ".toml")
end

@testset "diagnostic definitions: list, histories, folders, sessions (no GL)" begin
    root = mktempdir()
    withenv("BRIAREUS_CONFIG" => joinpath(root, "config.toml"), "BRIAREUS_DIAGNOSTICS" => nothing) do
        sess = DesignSession(resolution = :coarse)
        tm = sess.time
        @test tm.diagnostics[] == DEFAULT_DIAGNOSTICS
        rows = diagnostic_catalog(sess)
        byid = Dict(r.id => r for r in rows)
        @test byid["nif_dante1"].origin === :builtin && byid["nif_dante1"].usable && isempty(byid["nif_dante1"].changed)
        @test !byid["nif_dante2"].usable && occursin("channel", byid["nif_dante2"].problem)
        # The surrogate configuration of Dante 2 builds, with the Dante 1 response.
        @test byid["nif_dante2_surrogate"].usable && byid["nif_dante2_surrogate"].instrument == "NIF Dante 2" &&
              byid["nif_dante2_surrogate"].config == "Dante 1 response"
        @test all(r -> r.origin === :builtin, rows) && issorted([r.id for r in rows])
        @test isempty(diagnostic_folders())
        # The picker groups list every row once, by kind in the fixed order, with the
        # catalog order within a group and a heading on the first row of each group.
        gs = Controllers._diagnostic_groups(rows)
        @test sort([g.row.id for g in gs]) == sort([r.id for r in rows])
        @test unique([g.group for g in gs]) == ["X-ray power", "X-ray imagers", "Radiography", "Line of sight"]
        @test [g.group for g in gs if g.head] == unique([g.group for g in gs])
        @test all(g -> Controllers._diagnostic_group(g.row.kind) == g.group, gs)
        @test [g.row.id for g in gs if g.row.kind === :xray_power] == [r.id for r in rows if r.kind === :xray_power]
        @test Controllers._diagnostic_group(:neutron_yield) == "Neutron yield"
        # The first limits of the image view are the pixels above 1e-3 of the peak plus 15%,
        # at least 4 pixels, on each side. An image that fills the field, or an empty one,
        # gets no limits.
        xs = range(-10.0, 10.0; length = 201)
        img = zeros(201, 201)
        img[101:121, 91:101] .= 1.0                               # x 0..2, y -1..0
        img[150, 150] = 1e-4                                      # below the threshold
        @test all(Controllers._signal_window(xs, xs, img) .≈ (-0.4, 2.4, -1.4, 0.4))
        @test Controllers._signal_window(xs, xs, ones(201, 201)) === nothing
        @test Controllers._signal_window(xs, xs, zeros(201, 201)) === nothing

        # The folder of a group holds Dante 1 with a 12 mm field of view (Tr over the lower
        # hole), a measured channel from a CSV, and a view through a hole the target lacks.
        dir = mkpath(joinpath(root, "group"))
        write(joinpath(dir, "ch19.csv"), "energy_eV,response_V_per_GW\n50,0.0\n1000,0.2\n20000,0.0\n")
        _defn(dir, "group_dante1_fov", """
            extends = "nif_dante1"
            name = "Dante 1, 12 mm field"
            public = false
            [view]
            field_of_view_mm = 12
            through = "leh_bottom"
            [[channel]]
            number = 19
            energy_eV = 1000
            solid_angle_sr = 6.5e-7
            response_csv = "ch19.csv"
            """)
        _defn(dir, "group_blind", "extends = \"nif_dante1\"\n[view]\nthrough = \"no_such_hole\"\n")
        @test add_diagnostic_folder!(sess, dir)
        @test occursin("2 definitions", tm.status[])
        @test diagnostic_folders() == [(; path = normpath(dir), saved = true)]
        r = Dict(r.id => r for r in tm.catalog[])["group_dante1_fov"]
        @test r.origin === :user && r.usable && !r.public && length(r.chain) == 3
        @test !add_diagnostic_folder!(sess, joinpath(root, "nope"))

        # several diagnostics in one history, in the order ticked
        set_diagnostic!(sess, "group_dante1_fov")
        set_diagnostic!(sess, "group_blind")
        set_diagnostic!(sess, "nif_dante1", false)
        set_diagnostic!(sess, "nif_dante1")
        set_diagnostic!(sess, "nif_sxi_lower")                     # an imager, time-integrated
        @test tm.diagnostics[] == ["group_dante1_fov", "group_blind", "nif_dante1", "nif_sxi_lower"]
        use_pulse_shape!(sess; step = 2.0)
        start_history!(sess)
        h = tm.history[]
        @test [d.id for d in h.diagnostics] == tm.diagnostics[]
        fov, blind, d1, sxi = h.diagnostics
        # A view through a hole that the target lacks uses the aperture through which it
        # observes the most surface, which is the lower entrance hole for Dante 1, and the
        # note reports the substitution.
        @test blind.Tr == d1.Tr && blind.intensity == d1.intensity
        @test startswith(blind.note, "Tr uses the area of aperture hohlraum_leh_bottom (") &&
              endswith(blind.note, "because the target has no no_such_hole.")
        @test Controllers._diagnostic_notes(sess) == [blind.name * ": " * blind.note]
        @test isempty(fov.note) && isempty(d1.note) && all(isfinite, d1.Tr)
        # Independent of the definition path, a 12 mm field about TCC and the 60 mm field of
        # Dante 1 over the whole target see the same emission, since the walls radiate only
        # inward.
        k = argmax(d1.intensity)
        @test fov.intensity[k] ≈ d1.intensity[k] rtol = 2e-2
        @test fov.Tr[k] ≈ d1.Tr[k] rtol = 1e-2
        ch = time_chart(sess, :diagnostics)
        @test isempty(ch.empty) && length(ch.left.series) == 3 && length(ch.right.series) == 4
        # The integrated image of the imager is the time integral of the detected intensity;
        # the blur keeps the total of a target inside the field.
        @test sxi.kind === :xray_imager && isempty(sxi.note) && all(isnan, sxi.Tr) && maximum(sxi.intensity) > 0
        @test sxi.transmission === nothing                         # no closing lip: no open fractions kept
        a = (sxi.view.camera.width / sxi.view.camera.nx)^2
        @test sum(sxi.frames.images[1]) * a ≈
              sum((h.time[k+1] - h.time[k]) * (sxi.intensity[k] + sxi.intensity[k+1]) / 2
                  for k in 1:length(h.time)-1) rtol = 1e-6
        @test [r.frame for r in diagnostic_images(sess)] == [0, 1]
        show_diagnostic_image!(sess, "nif_sxi_lower", 1)
        im1 = sess.drive.image[]
        @test sess.drive.view[] === :image && im1.unit == "J/cm²/sr (detected)" && size(im1.values) == (1024, 1024)
        @test sum(im1.values) ≈ 1e5 * sum(sxi.frames.images[1]) rtol = 1e-12
        # The image opens on its region with signal, inside the field.
        w = im1.window
        @test w !== nothing && first(im1.x) - step(im1.x) <= w[1] < w[2] <= last(im1.x) + step(im1.x) &&
              first(im1.y) - step(im1.y) <= w[3] < w[4] <= last(im1.y) + step(im1.y)
        set_time_step!(sess, argmax(sxi.intensity))
        show_diagnostic_image!(sess, "nif_sxi_lower")
        @test sess.drive.image[].unit == "W/cm²/sr (detected)"
        @test sum(sess.drive.image[].values) * a ≈ to_Wcm2(maximum(sxi.intensity)) rtol = 1e-5
        @test [s.label for s in time_chart(sess, :drive).left.series] ==
              ["Capsule Tr", "Dante 1, 12 mm field", "NIF Dante 1", "NIF Dante 1"]

        # The session saves the definitions and the CSV they read.
        file = joinpath(root, "s.briar")
        save_session(file, sess)
        @test occursin("Includes non-built-in diagnostics: group_blind, group_dante1_fov", sess.status[]) &&
              occursin("Non-public diagnostics: group_dante1_fov", sess.status[])
        names = zip_names(ZipReader(read(file)))
        h19 = bytes2hex(open(sha256, joinpath(dir, "ch19.csv")))
        @test "diagnostics/$h19.csv" in names
        state = TOML.parse(zip_readentry(ZipReader(read(file)), "session.toml", String))
        @test state["time"]["diagnostics"] == tm.diagnostics[]
        @test Set(keys(state["diagnostic_definitions"])) == Set(tm.diagnostics[])
        @test state["diagnostic_definitions"]["group_dante1_fov"]["definition"]["channel"][end]["response_csv"] ==
              "diagnostics/$h19.csv"

        # a plain-text session references the CSV by path
        plain = joinpath(root, "s.briar.toml")
        save_session(plain, sess)
        st = TOML.parsefile(plain)
        @test st["diagnostic_definitions"]["group_dante1_fov"]["definition"]["channel"][end]["response_csv"] ==
              normpath(joinpath(dir, "ch19.csv"))
        # When the definition in the folder changes, the session definition is used and the
        # change is reported.
        orig = Controllers._definition(sess, "group_dante1_fov")
        f = joinpath(dir, "group_dante1_fov.toml")
        write(f, replace(read(f, String), "field_of_view_mm = 12" => "field_of_view_mm = 40"))
        s2 = DesignSession(resolution = :coarse)
        load_session!(s2, file)
        @test s2.time.diagnostics[] == tm.diagnostics[]
        @test occursin("differ from the search path: group_dante1_fov", s2.status[])
        r2 = Dict(r.id => r for r in s2.time.catalog[])
        @test r2["group_dante1_fov"].changed == ["view.field_of_view_mm"] && isempty(r2["nif_dante1"].changed)
        @test isempty(diagnostic_diff(Controllers._definition(s2, "group_dante1_fov"), orig))
        use_path_diagnostic!(s2, "group_dante1_fov")
        @test Controllers._definition(s2, "group_dante1_fov").data["view"]["field_of_view_mm"] == 40
        @test isempty(Dict(r.id => r for r in s2.time.catalog[])["group_dante1_fov"].changed)

        # Without the folder, only the session definitions remain, and they are still
        # recorded.
        remove_diagnostic_folder!(sess, dir)
        @test isempty(diagnostic_folders())
        s3 = DesignSession(resolution = :coarse)
        load_session!(s3, file)
        r3 = Dict(r.id => r for r in s3.time.catalog[])
        @test r3["group_dante1_fov"].origin === :session && r3["group_dante1_fov"].usable
        @test [d.id for d in Controllers._recorded_definitions(s3) if d.def !== nothing] == tm.diagnostics[]
        @test isempty(diagnostic_diff(Controllers._definition(s3, "group_dante1_fov"), orig))
    end
end

@testset "a diagnostic's center_part follows a renamed part in the session (no GL)" begin
    root = mktempdir()
    withenv("BRIAREUS_CONFIG" => joinpath(root, "config.toml"), "BRIAREUS_DIAGNOSTICS" => nothing) do
        sess = DesignSession(resolution = :coarse)
        tm, ts = sess.time, sess.target
        dir = mkpath(joinpath(root, "group"))
        id = "dante_on_capsule"
        file = _defn(dir, id, "extends = \"nif_dante1\"\n[view]\nfield_of_view_mm = 3\ncenter_part = \"capsule\"\n")
        text = read(file, String)
        @test add_diagnostic_folder!(sess, dir)
        set_diagnostic!(sess, id)
        @test !occursin("has no part", sess.status[])
        use_pulse_shape!(sess; step = 2.0)
        build_scenario!(sess)
        start_history!(sess)
        d1 = only(d for d in tm.history[].diagnostics if d.id == id)
        @test isempty(d1.note) && all(isfinite, d1.Tr)
        # When the capsule is renamed, the view in the session follows it and the user's
        # file does not.
        record!(sess)
        @test edit_part!(ts, part_index(ts, :capsule), :name, "ball")
        @test tm.view_parts[] == Dict(id => Dict("center_part" => "ball"))
        @test occursin("$id's view center part → ball", tm.status[])
        @test read(file, String) == text && Controllers._definition(sess, id).data["view"]["center_part"] == "capsule"
        @test only(d for d in Controllers._recorded_definitions(sess) if d.id == id).def.data["view"]["center_part"] == "ball"
        @test isempty(Controllers._missing_view_parts(sess))
        # the history records the same field about the renamed part
        build_scenario!(sess)
        start_history!(sess)
        d2 = only(d for d in tm.history[].diagnostics if d.id == id)
        @test isempty(d2.note) && isapprox(d2.Tr, d1.Tr; rtol = 1e-12) && isapprox(d2.intensity, d1.intensity; rtol = 1e-12)
        # The session saves the result, and an undo reverts the rename and the part in the
        # session.
        f = joinpath(root, "s.briar.toml")
        save_session(f, sess)
        @test TOML.parsefile(f)["time"]["view_parts"] == Dict(id => Dict("center_part" => "ball"))
        s2 = DesignSession(resolution = :coarse)
        load_session!(s2, f)
        @test s2.time.view_parts[] == tm.view_parts[]
        @test record!(sess) && undo!(sess) && isempty(tm.view_parts[]) && part_index(ts, :capsule) !== nothing
        @test !haskey(session_state(sess)["time"], "view_parts")       # (none saved: files as before)
        @test redo!(sess) && tm.view_parts[][id]["center_part"] == "ball"
        # A ticked definition that names a part the design lacks gives a warning in the
        # status bar.
        _defn(dir, "dante_on_bead", "extends = \"nif_dante1\"\n[view]\nfield_of_view_mm = 3\ncenter_part = \"bead\"\n")
        refresh_diagnostics!(sess)
        set_diagnostic!(sess, "dante_on_bead")
        @test occursin("Missing diagnostic view parts: bead (view center part for dante_on_bead)", sess.status[])
        @test Controllers._missing_view_parts(sess) == [("dante_on_bead", "center_part", "bead")]
    end
end

@testset "imager views through a closing entrance-hole lip (no GL)" begin
    root = mktempdir()
    withenv("BRIAREUS_CONFIG" => joinpath(root, "config.toml"), "BRIAREUS_DIAGNOSTICS" => nothing) do
        sess = DesignSession(resolution = :coarse)
        @test set_leh_closure!(sess.target, true)
        set_diagnostic!(sess, "nif_sxi_lower")
        use_pulse_shape!(sess; step = 1.0)
        start_history!(sess)
        h = sess.time.history[]
        d = only(d for d in h.diagnostics if d.id == "nif_sxi_lower")
        t = sess.drive.scenario[].target
        @test Controllers._closing_lips(t) && !Controllers._closing_lips(DesignSession(resolution = :coarse).target.target[])
        # The history keeps the open fraction of each step for the imager: on the lip
        # elements it is 1 before the closure (`leh_closure_time` ± `leh_closure_width`)
        # and 0 after it.
        v = only(p for p in sess.target.parts[] if p.kind === :hohlraum).values
        τ, w = v[:leh_closure_time], v[:leh_closure_width]
        lip = [(c = t.components[t.elem_comp[e]]; c.kind === :aperture && c.material.albedo isa GapClosure)
               for e in 1:nelements(t)]
        open, closed = findall(<(τ - w), h.time), findall(>(τ + w), h.time)
        @test any(lip) && size(d.transmission) == size(d.L) && !isempty(open) && !isempty(closed)
        @test all(==(1), d.transmission[lip, open]) && all(==(0), d.transmission[lip, closed])
        # The recording is the core record with the open fractions, dimmer than the
        # record without them.
        L, T = Float64.(d.L), Float64.(d.transmission)
        plain = imager_record(d.view, t, h.time, L).images[1]
        @test d.frames.images[1] == imager_record(d.view, t, h.time, L; transmission = T).images[1]
        @test sum(d.frames.images[1]) < (1 - 1e-3) * sum(plain)
        # The image at the cursor is the core image with the open fractions of its step:
        # the plain image while the lips are open, a dimmer one once they have closed.
        shown(img) = permutedims(to_Wcm2.(img)[end:-1:1, :])
        ko = last(open)
        set_time_step!(sess, ko)
        @test diagnostic_image(sess, "nif_sxi_lower").values == shown(imager_image(d.view, t, L[:, ko]))
        kc = closed[argmax(d.intensity[closed])]
        set_time_step!(sess, kc)
        im = diagnostic_image(sess, "nif_sxi_lower").values
        @test im == shown(imager_image(d.view, t, L[:, kc]; transmission = T[:, kc]))
        @test sum(im) < (1 - 1e-3) * sum(shown(imager_image(d.view, t, L[:, kc])))
        # The intensity series is the total of that image before the blur: each pixel's
        # radiance times the open fraction of the lip on its line of sight.
        P, Q = Briareus.GUIAPI.imager_view(d.view, t)
        px = (d.view.camera.width / d.view.camera.nx)^2
        total(k, attenuated) = px * sum(P[i] > 0 ? L[P[i], k] * (attenuated && Q[i] > 0 ? T[Q[i], k] : 1.0) : 0.0
                                        for i in eachindex(P))
        @test d.intensity[kc] ≈ total(kc, true) rtol = 1e-12
        @test d.intensity[kc] < (1 - 1e-3) * total(kc, false)
        @test d.intensity[ko] ≈ total(ko, false) rtol = 1e-12
        # The x-ray image of the drive takes the open fractions of its solution. The
        # static drive has no time, so its lips are open and the image is the plain one.
        xray_image!(sess; direction = (0.3, 0, 1), up = (0, 1, 0), width = 8.0, nx = 96)
        sol = sess.drive.result[].solution
        cam = OrthoCamera(sess.drive.image_request[].direction; up = (0, 1, 0), width = 8.0, nx = 96)
        ref = render(sol.model.target, radiance(sol), cam; transmission = sol.transmission, blocked = 0.0)
        @test isequal(sess.drive.image[].values, shown(ref)) && all(==(1), sol.transmission[lip])
    end
end
