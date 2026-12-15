# Checks every VisRad workspace (.vrw) in a folder the way the window imports one, as a
# check on real files before a release: the test suite has synthetic workspaces only.
# The workspaces are only read, and the report goes to standard output.
#
#   julia --project=BriareusGUI -t 8 dev/visrad_check.jl <folder> [--drive <TW per beam>]
#
# For each workspace, the report lists the import status, the CAD parts that contain
# several bodies, and the firing beams whose axis intersects no part. With `--drive`, the
# check also prepares the target as the guided CAD preparation does: it splits each
# multi-body CAD part and assigns the suggested roles. It then sets the beams that the
# workspace fires, and the beams aimed into a wall part, to the given power (TW per beam)
# and computes the drive. It then reports the
# delivered and absorbed laser power and the wall temperature of each cavity. The script exits
# with status 1 when a workspace fails to import, a firing beam intersects no part, or a
# drive fails.

using BriareusGUI, BriareusGUI.Controllers, BriareusGUI.Briareus
using LinearAlgebra, Printf
const C = BriareusGUI.Controllers

function check_workspace(path::AbstractString; drive::Union{Nothing,Float64} = nothing)
    println("\n== ", basename(path))
    sess = DesignSession(starter = :none)
    sess.spawn[] = false
    t0 = time()
    try
        import_visrad_workspace!(sess, path; spawn = false)
    catch err
        println("import failed: ", sprint(showerror, err))
        return false
    end
    @printf("imported in %.1f s\n", time() - t0)
    println(sess.status[])
    ts, bt = sess.target, sess.beams
    ok = true
    for r in cad_prep_rows(ts)
        r.pieces > 1 && println("  CAD part ", r.name, ": ", r.pieces, " bodies, ", r.facets, " facets")
    end
    t = ts.target[]
    fired = copy(bt.enabled[])
    far = Set{Symbol}(p.name for p in ts.parts[] if !part_in_drive(sess, p.name))
    missed = C._missing_beams(t, [b for (b, on) in zip(bt.beams[], bt.enabled[]) if on], far)
    isempty(missed) || (println("  firing beams that intersect no part: ", join(missed, ", ")); ok = false)
    drive === nothing && return ok
    # Split the multi-body CAD parts in the drive, starting from the last part so that the
    # indices remain valid.
    for r in reverse(cad_prep_rows(ts))
        r.pieces > 1 && !(r.name in far) && split_cad_part!(ts, r.index)
    end
    C.await_target!(ts)
    sug = suggest_cad_roles(sess)
    println("  ", replace(sug.text, "\n" => "\n  "))
    # Assign every suggested role, as a user who confirms the suggestions does.
    apply_cad_roles!(sess, [r for r in sug.rows if r.role !== :none && part_in_drive(sess, r.name)])
    C.await_target!(ts)
    t = ts.target[]
    # Power the beams that the workspace fires and the beams aimed into the bounding box
    # of a wall part, such as halfraum drive beams that the workspace leaves off. The box
    # grows by a tenth of its diagonal, since VisRad often aims at the entrance-hole plane.
    boxes = map(C._cad_walls(ts)) do p
        cs = [t.elem_centroid[e] for e in 1:nelements(t) if t.components[t.elem_comp[e]].part === p]
        lo, hi = reduce((a, b) -> min.(a, b), cs), reduce((a, b) -> max.(a, b), cs)
        m = 0.1 * norm(hi - lo)
        (lo .- m, hi .+ m)
    end
    inbox(a) = any(((lo, hi),) -> all(lo .<= a .<= hi), boxes)
    aimed = [i for (i, b) in enumerate(bt.beams[]) if fired[i] || inbox(b.aim)]
    bs = copy(bt.beams[])
    foreach(i -> bs[i] = remake(bs[i]; power = drive), aimed)
    C._set_aims!(bt, bs)
    isempty(aimed) || C.set_set_enabled!(bt, aimed, true)
    t0 = time()
    build_scenario!(sess)
    res = sess.drive.result[]
    if res === nothing
        println("  drive failed: ", sess.drive.status[])
        return false
    end
    @printf("  drive in %.1f s: %s\n", time() - t0, C.drive_summary(res))
    println("  ", replace(sess.drive.status[], "\n" => "\n  "))
    d = res.evaluation.deposition
    @printf("  %d beams at %.3g TW, %.4g TW delivered, %.4g TW absorbed\n", count(bt.enabled[]), drive,
            d.delivered, sum(d.per_beam))
    for c in res.cavities
        @printf("  cavity %s: %.4g W/cm², Tr %.1f eV\n", c.name, to_Wcm2(c.flux), c.Tr)
    end
    for n in drive_notes(res; observed = observed_name(ts), roled = roled_parts(ts),
                         cavity = sess.drive.enclosure[] !== nothing)
        println("  note: ", n.text)
    end
    return ok
end

function main(args)
    isempty(args) && (println("usage: visrad_check.jl <folder> [--drive <TW per beam>]"); return 2)
    dir = args[1]
    k = findfirst(==("--drive"), args)
    drive = k === nothing ? nothing : parse(Float64, args[k+1])
    files = sort!([joinpath(root, f) for (root, _, fs) in walkdir(dir) for f in fs if endswith(lowercase(f), ".vrw")])
    isempty(files) && (println("no .vrw files in ", dir); return 2)
    bad = [f for f in files if !check_workspace(f; drive)]
    println("\n", length(files) - length(bad), " of ", length(files), " workspaces passed")
    foreach(f -> println("  failed: ", f), bad)
    return isempty(bad) ? 0 : 1
end

exit(main(ARGS))
