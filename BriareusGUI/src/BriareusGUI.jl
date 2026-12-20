"""
    BriareusGUI

The Briareus window (`briareus`): a laser-target design tool in the manner of a CAD
program. A target (a hohlraum with diagnostic windows, a backlighter foil, or free
parts), its beams, and analyses run on them in any order: the laser and x-ray drive, a pointing optimization, beam clearance and the
TaLIS target-configuration rules, and the drive in time (pulse tables, drive histories,
and a time cursor on the 3D view). Use `Controllers` to do the same from a script
without a window. Controller state is exposed through `Observables`.

The window is a web page (`frontend/`) that a session server ([`serve_session`](@ref))
drives over a local WebSocket. The desktop application shows the page in a native window,
and [`briareus`](@ref) opens it in the default browser. The package itself loads no
graphics library.

The package is also the `briareus` command (a Pkg app, `[apps.briareus]` in its
`Project.toml`), installed as the BriareusGUI README describes:

    briareus                       # the window in the browser, on a fresh design
    briareus design.briar          # on a saved session
    briareus serve design.briar    # the session server only, for the desktop application
    briareus talis design.vrw --out talis.csv --json      # the TaLIS checks, no window
    briareus review-1w design.briar --out review/         # the 1ω review packet (HTML, SVG)
    briareus roe design.briar --out roe/                  # the beam rules of engagement
    briareus run script.jl                                # a script with Briareus loaded

`briareus --help` lists the commands. The commands that take a design read a saved
session or a VisRad workspace (`.vrw`).
"""
module BriareusGUI

using Briareus
using Printf

# The framework-free controller layer: the design session and its edits, which the
# presenter and the headless commands share.
module Controllers

using Briareus
using Observables
using Printf
using LinearAlgebra: dot, norm, normalize, cross, eigen, Symmetric, qr, ColumnNorm
import TOML
using SHA: sha256
using ZipArchives: ZipWriter, ZipReader, zip_newfile, zip_commitfile, zip_findlast_entry, zip_readentry

include("controllers/shared.jl")
include("controllers/mesh_spec.jl")           # element sizes
include("controllers/part_spec.jl")           # windows and parts as specifications, their components
include("controllers/cad_cache.jl")           # part meshes, CAD files, targets and their caches
include("controllers/target_setup.jl")        # the setup, its build and summary
include("controllers/windows.jl")             # window edits
include("controllers/parts.jl")               # part edits, hohlraum sections
include("controllers/part_frames.jl")         # user frames, placement steps, moves and turns
include("controllers/roles.jl")               # part and piece roles, the capsule fit
include("controllers/starters.jl")            # starters
include("controllers/assemblies.jl")          # assemblies and membership in the model tree
include("controllers/beam_table.jl")
include("controllers/user_frames.jl")         # port frames' ports, the coordinate transform
include("controllers/drive.jl")
include("controllers/optimizer.jl")
include("controllers/review.jl")
include("controllers/talis.jl")
include("controllers/corridor.jl")            # the keep-out map of the 3D view
include("controllers/roe.jl")                 # the beam rules of engagement
include("controllers/beam_geometry.jl")
include("controllers/view.jl")
include("controllers/cutaway.jl")            # the cut regions and clipped triangles
include("controllers/sweep.jl")               # placement sweeps
include("controllers/session.jl")             # links the parts
include("controllers/cad_prep.jl")            # the guided preparation of a CAD target
include("controllers/session_drive.jl")       # the scenario, cavities, VisRad workspaces, exports
include("controllers/session_retune.jl")      # pulses retuned to a reference drive
include("controllers/session_tasks.jl")       # optimization, checks, new targets
include("controllers/timeline.jl")            # pulses, drive histories, the time cursor
include("controllers/time_models.jl")
include("controllers/timeline_diagnostics.jl") # recorded diagnostics, the history export
include("controllers/workspace.jl")           # session files, undo and redo
include("controllers/script_export.jl")       # the session as a Julia script
include("controllers/placement_triad.jl")     # the 3D view's placement triad
include("controllers/scene_layers.jl")        # the 3D scene as data, and picking in it
include("controllers/measure.jl")             # the measure tool and the distance between parts
include("controllers/rz.jl")                  # meridional section and projected beams
include("controllers/plots.jl")               # the plots as data, and their exports

export display_number
export import_visrad_workspace!, export_visrad_workspace, export_results, retune_pulses,
       visrad_parity, visrad_parity_rows, ROEState, roe_tiers, roe_beam_text, start_roe!, roe_stale,
       roe_stands_for, roe_summary, roe_criterion_label, roe_value_text, diagnostic_sights, look_from_diagnostic, sight_image,
       CAD_PREP_STEPS, CAD_PREP_LABELS, cad_prep_rows, split_cad_part!, suggest_cad_roles, apply_cad_roles!,
       curvature_preview, roe_marks, roe_port_drawing, roe_outage_rows, roe_outage_text, pick_outage!, clear_outage!,
       retune_to_reference!, session_state, restore!, save_session, load_session!, session_script,
       write_session_script, cad_source, relink_cad!,
       reload_cad_sources!, EditHistory, record!, undo!,
       redo!, can_undo, can_redo, undo_text, redo_text, reset_history!
export TargetSetup, MeshSpec, MESH_PRESETS,
       MESH_RESOLUTIONS, build_target, new_target!,
       set_resolution!, edit_mesh!, target_summary, component_names, surface_names,
       target_ready, await_target!, BACKGROUND_TRIANGLES, clear_caches!, LEH_CLOSURE_FIELDS, set_leh_closure!,
       is_lip, shown_component, with_lips
export PartSpec, PartGeometry, PART_KINDS, PART_KIND_LABELS, PART_FIELDS, PART_SIZE_FIELDS, part_component,
       part_axis, part_center, add_part!, remove_part!, remove_parts!, replaced_parts, remove_nodes!,
       edit_part!, set_part_flag!, part_index,
       FRAME_LABELS, part_frame_def, is_port_frame, user_frames, frame_users, add_frame!,
       add_port_frame!, port_choices, facility_ports, find_port, transform_coordinates, add_frame_from_transform!,
       part_frames, set_part_frame!, nudge_part!, turn_part!, nudged_parts, turned_parts,
       set_excluded!, PART_STEP_KINDS,
       PART_STEP_LABELS, step_kind, add_part_step!, remove_part_step!, move_part_step!,
       edit_part_step!, part_placement,
       PART_COORDINATES, PART_POSITION_FIELDS, part_position, set_part_coords!, part_components,
       all_component_names, PART_ROLES, PART_ROLE_LABELS, part_role, set_part_role!, set_part_roles!,
       PIECE_ROLES, PIECE_ROLE_LABELS, piece_role, piece_roles, set_piece_role!,
       foil_names, active_foil, set_active_foil!, foil_components, observed_name, observed_flat, wall_names, rename_map,
       observed_components, wall_components, cavity_walls, observed_cavity,
       export_target_stl, add_stl_parts!, fit_sphere, part_size_tip
export HOHLRAUM_VALUES, HOHLRAUM_ENDS, HOHLRAUM_PROFILES, hohlraum_profile, edit_hohlraum_break!,
       add_hohlraum_break!, remove_hohlraum_break!,
       SPHERE_VALUES, hohlraum_pieces, piece_name, piece_frame_defs, piece_frame,
       STARTERS, STARTER_LABELS, STARTER_PRESETS, starter_parts, insert_starter!
export TOP_LEVEL, is_assembly, assemblies, check_tree, assembly_children, assembly_members, assembly_parts,
       assembly_frame, add_assembly!, move_into_assembly!, ungroup_assembly!
export WindowSpec, WINDOW_FIELDS, add_window!, remove_window!, edit_window!, set_window_open!,
       set_window_round!,
       window_name, hohlraum_windows
export FACILITIES, FACILITY_LABELS, FACILITY_PRESETS, facility_of, set_facility!, session_tasks
export set_aim_frame!, follow_frames!, frame_point, beam_frames, preset_pointing,
       HOHLRAUM_PRESETS, facing_lehs, aim_in_lehs!
export TRIAD_HANDLES, TRIAD_AXES, TRIAD_AXES_LABELS, TRIAD_TURN_STEP, TRIAD_FINE, triad_subject, triad_target, triad_frame, triad_parts,
       commit_triad!, move_with_triad!, triad_snap, triad_preview, triad_moves, triad_text,
       TRIAD_FINE_TURN_STEP
export SweepState, SWEEP_QUALITY, SWEEP_AXES, SWEEP_MAX_STEPS, SWEEP_MODES, set_sweep!, set_sweep_step!,
       edit_sweep!, sweep_values, step_numbers, step_number,
       sweep_subjects, sweep_subject, sweep_frame, sweep_los, sweep_los_object, start_sweep!, cancel_sweep!,
       sweep_stale, apply_sweep_step!, sweep_brief, sweep_rows, sweep_chart, select_sweep_step!,
       sweep_ghost
export BeamTable, BEAM_PRESETS, BEAM_GROUPINGS, BEAM_FIELDS, PRESET_LABELS, preset_beams,
       load_preset!, set_beams!, set_grouping!, beam_rows, edit_beams!, set_enabled!,
       beam_node, edit_beam_node!, set_node_enabled!, SET_FIELDS, beam_set_values,
       edit_beam_set!, set_set_enabled!, participates, set_participation!, clusters, set_cluster!, rename_cluster!, split_quad!,
       merge_quad!, split_quads!, merge_quads!, quads_to_split, quads_to_merge, power_unit, beams_label,
       BEAM_SORT_COLUMNS, beam_row_order, sort_beam_rows!,
       active_beams, display_beams, import_beams!, export_beams, beams_summary
export import_visrad_sst!, import_visrad_summary!, export_visrad_sst, export_visrad_summary
export DriveState, DriveResult, DRIVE_FIELDS, DRIVE_FIELD_LABELS, MODE_DEGREES, set_field!, xray_image!,
       set_side_view!, set_cavity!, cavity_rows, cavity_summary, cavity_sealed, fitted_openings,
       set_view!, flux_lookup, flux_map, foil_map, power_rows, element_values, drive_summary,
       BEAM_MODELS, BEAM_MODEL_LABELS, set_beam_model!, set_unconverted_ratio!, unconverted_ratios,
       unconverted_summary, drive_cavity, set_drive_cavity!, drive_notes, roled_parts, DRIVE_NOTE_SHARE, SHIELD_FLUX_SHARE, delivered_text,
       surface_mean_text, flux_map_reason, drive_problem
export TimeState, DriveHistory, TIME_CHARTS, TIME_CHART_LABELS, set_chart!, load_pulses!,
       use_pulse_shape!, PULSE_SHAPES, PULSE_SHAPE_LABELS, PULSE_UNITS, set_pulse_unit!, start_history!,
       cancel_history!, history_stale,
       export_history, set_time_cursor!,
       set_time_step!, time_step, time_power, cursor_values, cursor_range, time_label, time_chart,
       DEFAULT_DIAGNOSTICS, refresh_diagnostics!, diagnostic_catalog, set_diagnostic!, use_path_diagnostic!,
       diagnostic_folders, add_diagnostic_folder!, remove_diagnostic_folder!, diagnostic_images,
       diagnostic_instruments, set_instrument!, set_configuration!, diagnostic_here, diagnostic_image,
       show_diagnostic_image!, DEFAULT_PREPULSE, DEFAULT_THRESHOLD, set_prepulse!,
       set_irradiance_threshold!, start_irradiance!, irradiance_stale, irradiance_checks
export OptimizeState, OptimizeResult, OBJECTIVES, OBJECTIVE_LABELS, OPTIMIZE_FIELDS, set_free!,
       edit_optimize!, set_objective!, start_optimize!, cancel_optimize!, clear_optimize!, optimize_progress, optimize_stale,
       parameter_rows
export ReviewState, REVIEW_QUALITY, REVIEW_VIEWS, review_batch, default_selection!, set_role!,
       set_review_view!, edit_review!, clearance_kwargs, start_clearance!, cancel_clearance!,
       clearance_rows, worst_rows, clearance_findings, clearance_reason, reflected_share, beam_summary, review_brief, export_clearance, review_stale,
       clearance_problem
export TaLISState, TALIS_PIVOTS, TALIS_RULE_LABELS, TALIS_TOLERANCE_NOTE, TALIS_SCOPE_NOTE, set_talis_role!,
       set_talis_pivot!, edit_talis!, talis_kwargs, talis_references, start_talis!, cancel_talis!, talis_rows,
       DISPOSITION_MODES, DISPOSITION_COLORS, DISPOSITION_RANGE, disposition_kwargs, set_disposition_filter!,
       disposition_of, disposition_status, disposition_info, focus_talis_row!, clear_talis_focus!,
       talis_focus_text, talis_view!, pinch_approaches, set_talis_pinch!, pick_disposition!, disposition_label, slice_drawing, slice_text,
       talis_rule_rows, talis_notes, talis_brief, export_talis, talis_stale,
       talis_role, FINDING_STATUSES, TALIS_DEFERRED_NOTE, talis_findings, open_findings
export PORT_MARK_ANGLE, OMEGA1_CONTOURS, set_omega1_contour!
export CorridorState, CORRIDOR_COLORS, CORRIDOR_OPACITY, corridor_kwargs, update_corridor!, clear_corridor!,
       corridor_stale, corridor_text, corridor_surface, corridor_sight_lines, corridor_omitted, show_corridor!, set_corridor_radius!,
       set_corridor_surface!, edit_corridor!, corridor_extent, corridor_drawing
export PLOT_FORMATS, plot_data, plot_payload, json_ready, export_plot, write_chart_csv, write_image_csv,
       write_slice_svg
export BEAM_STYLES, BeamPath, beam_path, beam_paths, aperture_axes, beam_volume, beam_hit_distance,
       has_unconverted, unconverted_footprint, unconverted_beamlets, unconverted_square,
       closest_approach_surface, reflection_cone, daylight_view, grazing_view,
       unconverted_light
export ViewState, COLOR_MODES, COLOR_LABELS, BEAM_COLORINGS, PART_COLORS, GROUP_COLORS, SELECTION_COLOR, component_colors,
       default_cut, set_cut!, is_cut, CUT_KINDS, set_cut_plane!, cut_offset, CutRegion,
       cut_region, cut_pieces, cut_triangle, cut_angles, set_cut_line!, flip_cut!, CUT_FLATNESS,
       component_plane, cut_through_component!, DISPLAY_MODES, DISPLAY_LABELS, display_mode, set_display!,
       beam_drawn, set_beams_drawn!, beam_matrix,
       cluster_colors, TreeRow, select!, select_add!, select_range!, selected_ids, toggle_expanded!, set_tree_filter!,
       set_color_scale!, picked_beam_id,
       selected_components, node_components,
       selection_kind, component_id, beam_id, model_tree, node_beams, selected_beams,
       selected_component, component_label, component_text, piece_label, window_of, part_node_id, frame_detail,
       set_triad!, drawn_triads
export SceneLayers, SCENE_LAYERS, scene_layers, scene_layer, layer_revision, on_layers, ScenePoint, SceneColor,
       SceneTriangles, SceneSegments, ScenePoints, SceneLabels, scene_color, show_sight!, clear_sight!,
       show_comparison!, clear_comparison!, PICK_PIXELS, pick_surface, pick_ghost, pick_beam, pick_scene, pick_text,
       select_pick!, selection_bounds, selection_center, scene_bounds, beam_status
export MeasurePoint, SNAP_PIXELS, PAIR_AUTO_TRIANGLES, TOUCH_DISTANCE, point_text, measure_text, set_measuring!,
       measuring, snap_points, measure_point, measure_move!, measure_click!, built_components, built_center,
       built_axis, selected_part_pair, part_distance
export DesignSession, TASKS, TASK_LABELS, task_status, run_task!, follow_renames!, set_color!, drive_stale,
       build_scenario!, cancel_drive!, accept_optimum!, radiation_size, include_components!,
       set_part_included!, part_in_drive, part_in_checks,
       RADIATION_MAX_ELEMENTS

end # module Controllers

using .Controllers

export DesignSession, briareus, task_status, set_color!, build_scenario!, start_optimize!,
       cancel_optimize!, accept_optimum!, start_clearance!, cancel_clearance!, start_talis!,
       cancel_talis!
export TargetSetup, new_target!, set_resolution!, edit_mesh!, add_window!,
       add_part!, edit_part!, remove_part!,
       edit_window!, set_window_open!, remove_window!, BeamTable, load_preset!,
       set_grouping!, beam_rows, edit_beams!, set_enabled!, import_beams!, export_beams,
       import_visrad_sst!, import_visrad_summary!, export_visrad_sst, export_visrad_summary,
       set_field!, set_view!, export_clearance, export_talis

include("app/commands.jl")             # the headless commands of `briareus`

# The presenter contains the window's state and commands without a window toolkit.
using LinearAlgebra: norm, dot, cross, normalize
using Observables: on
import JSON
include("presenter/view.jl")           # changes, view commands, and the command list
include("presenter/models.jl")         # row types of the presenter models
include("presenter/dirty.jl")          # the dirty domains of the panels
include("presenter/presenter.jl")      # the presenter and the refresh, one function per panel
include("presenter/commands.jl")       # the tick and the `br_*` commands

# The session server exposes the presenter to local clients over a WebSocket and HTTP.
import HTTP
import Random
import Sockets
include("server/protocol.jl")          # the messages and the client requests
include("server/buffers.jl")           # the scene layers as binary buffers
include("server/server.jl")            # the server and the `briareus serve` command
include("server/typescript.jl")        # the generated TypeScript types of the protocol
export SessionServer, serve_session, session_url, layer_url, page_url, window_page, encode_layer, layer_buffer,
       typescript_protocol, write_typescript_protocol

include("app/app.jl")                  # the `briareus` command and `briareus()`

using PrecompileTools: @setup_workload, @compile_workload

# The workload runs the controllers on a coarse hohlraum, as the session server and the
# headless commands do.
@setup_workload begin
    # BRIAREUSGUI_NO_WORKLOAD=true skips the workload (faster rebuilds while developing)
    get(ENV, "BRIAREUSGUI_NO_WORKLOAD", "") == "true" || @compile_workload begin
        sess = DesignSession(resolution = :coarse)
        edit_part!(sess.target, 1, :length, "10.0")
        add_window!(sess.target)
        edit_window!(sess.target, 1, :z, "0.5")
        remove_window!(sess.target, 1)
        set_grouping!(sess.beams, :quad)
        beam_rows(sess.beams)
        edit_beams!(sess.beams, 1, :z, "3.2")
        set_grouping!(sess.beams, :group)
        add_part!(sess.target, :disk; z = 7.0)
        # the capsule role's sphere fit (0.65 s to compile at the first CAD capsule)
        Controllers._fit_capsule(part_components(PartSpec(:sphere; name = :s), 0.3), :s)
        # the first undo and redo (0.3 s of compilation otherwise)
        record!(sess)
        edit_part!(sess.target, 1, :length, "10.2")
        record!(sess)
        undo!(sess)
        redo!(sess)
        model_tree(sess)
        for task in TASKS
            task_status(sess, task)
        end
        # a drive on the cavity, its result and summaries (the window's first drive
        # compiled these on the GUI thread)
        set_cavity!(sess.drive, true)
        build_scenario!(sess)
        drive_summary(sess.drive.result[])
        cavity_summary(sess.drive)
        element_values(sess.drive.result[], :incident)
        for task in TASKS
            task_status(sess, task)
        end
        # The time panel runs pulses, a short drive history and its charts.
        use_pulse_shape!(sess; step = 3.0)
        start_history!(sess)
        for c in TIME_CHARTS
            time_chart(sess, c)
        end
        set_time_cursor!(sess, 6.0)
        time_power(sess)
        # a placement-triad drag's preview (compiled during the first drag otherwise)
        triad_moves(sess, triad_parts(sess.target.parts[], 1, (:move, 3), 0.1))
        triad_moves(sess, triad_parts(sess.target.parts[], 1, (:turn, 3), 15.0))
        triad_text((:plane, 1), (0.1, 0.2), :tcc)
        # as in a window (jobs on workers, their results queued for the GUI thread):
        # leaving a part out of the calculations and putting it back (0.3 s of compilation
        # on the GUI thread at the first), and a workspace import's call (its body: one
        # compiled copy for every `done`; this file is missing, so it stops at the read)
        queue = Channel{Any}(Inf)
        sess.deliver[] = f -> put!(queue, f)
        sess.spawn[] = true
        function drain()
            t0 = time()
            while !(isempty(sess.meshing[]) && target_ready(sess.target)) || isready(queue)
                time() - t0 > 60 && break
                isready(queue) ? take!(queue)() : sleep(0.01)
            end
        end
        part = sess.target.parts[][end].name
        include_components!(sess, [part], false)
        drain()
        include_components!(sess, [part], true)
        drain()
        import_visrad_workspace!(sess, joinpath(@__DIR__, "missing.vrw"); done = () -> nothing)
        drain()
        # The presenter on this session runs its first refresh, a command, and a tick.
        sh = Presenter(sess; queue)
        with_presenter(() -> br_select("target"), sh)
        tick!(sh)
        # The session server builds its messages and layer buffers, without a socket.
        layers = scene_layers(sess)
        view = ServerView(layers)
        sh.view = view
        JSON.json(state_message(sh, layers))
        handle_request(sh, view, JSON.parse("{\"call\": \"br_select\", \"args\": [\"part:hohlraum\"]}"))
        handle_request(sh, view, JSON.parse("{\"call\": \"bounds\"}"))
        tick!(sh)
        JSON.json(changes_message(sh, take_changes!(sh), layers, SCENE_LAYERS))
        foreach(name -> layer_buffer(layers, name), SCENE_LAYERS)
    end
    # an import's beams (0.17 s of its commit on the GUI thread)
    kw = NamedTuple{(:preset, :enabled, :cluster),Tuple{Symbol,Vector{Bool},Vector{Symbol}}}
    precompile(Core.kwcall, (kw, typeof(set_beams!), BeamTable, Vector{Beam}))
end

end # module BriareusGUI
