using Test
using BriareusGUI
using BriareusGUI.Controllers
using BriareusGUI.Controllers.Observables: on, off, notify
using BriareusGUI.Briareus
using SHA: sha256
using ZipArchives: ZipReader, zip_names, zip_readentry
using TOML

# Drain a window-style delivery queue until `done()` (background-job tests).
function drain_until(done, queue; timeout = 300)
    t0 = time()
    while !done()
        time() - t0 > timeout && error("timed out waiting for a background job")
        while isready(queue)
            take!(queue)()
        end
        sleep(0.02)
    end
    while isready(queue)
        take!(queue)()
    end
    return true
end

# Whether the drive balances the view factors of every cavity of the design (one per
# hohlraum part), on its built target, and it has one.
closed_design(ts) = (cs = Controllers._closed_cavities(ts); !isempty(cs) && all(c -> c.balanced, cs))

# test_boundary.jl, the last file, checks that no graphics package was loaded.
@testset "BriareusGUI.jl" begin
    include("test_controllers.jl")      # Target and Beams steps (no GL)
    include("test_session.jl")          # Drive, Optimize, Review, background jobs (no GL)
    include("test_talis.jl")            # Review step: TaLIS checks (no GL)
    include("test_workspace.jl")        # session files, undo and redo (no GL)
    include("test_frames.jl")           # frames, aims in frames, the placement sweep (no GL)
    include("test_user_frames.jl")      # user and port frames, the coordinate transform (no GL)
    include("test_hohlraum.jl")         # the hohlraum part, its pieces and frames, starters (no GL)
    include("test_halfraum.jl")         # open ends, the flat observed face, the halfraum starters (no GL)
    include("test_profiles.jl")         # frustraums and section lists, the frustraum starter (no GL)
    include("test_assemblies.jl")       # model-tree assemblies, their commands, sessions (no GL)
    include("test_cad_prep.jl")         # the guided preparation of a CAD target (no GL)
    include("test_cad_workflow.jl")     # a CAD workspace away from TCC: split, walls, drive, history (no GL)
    include("test_display.jl")          # participation, visibility, cutaway (no GL)
    include("test_regressions.jl")      # the survey's fixes: Run, renames, undo, the default cut, flat faces (no GL)
    include("test_triad.jl")            # the edits of the placement triad (no GL)
    include("test_time.jl")             # pulses, drive histories, the time cursor (no GL)
    include("test_time_models.jl")
    include("test_time_unconverted.jl") # drive histories and retunes with 1ω, 2ω light (no GL)
    include("test_diagnostics.jl")      # diagnostic definitions, their list, folders and sessions (no GL)
    include("test_units.jl")            # quads as units, facilities, instruments, pulse shapes, the history export (no GL)
    include("test_app.jl")              # the `briareus` command: argument parsing and the headless commands (no GL)
    include("test_scene_layers.jl")     # the 3D scene as data: layers, revisions, picking (no GL)
    include("test_measure.jl")          # coordinates under the pointer, part distances, the measure tool (no GL)
    include("test_plots.jl")            # the plots as data: JSON payloads, the CSV writers (no GL)
    include("test_presenter.jl")        # the presenter: changes, commands, view commands, the tick (no GL)
    include("test_dirty.jl")            # the presenter's dirty domains, partial against full refreshes (no GL)
    include("test_server.jl")           # the session server: messages, layer buffers, the page, a window scenario (no GL)
    include("test_boundary.jl")         # no private Briareus name outside GUIAPI, and no graphics package loaded
end
