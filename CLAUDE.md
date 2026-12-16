# CLAUDE.md

Briareus.jl — view-factor radiation and laser-pointing design for indirect-drive
hohlraums and backlighter foils. [README.md](README.md): scope and facility-data sources. [reference/ROADMAP.md](reference/ROADMAP.md): open work.
`reference/notes/` (index of section titles: `reference/research-notes.md`): every physics
default and measured constant, with its source and confidence; `reference/litreview/`: literature reviews by topic. Read the relevant
notes section before changing a default or a calibrated number.

## Commands

```bash
julia --project=. -t 8 -e 'using Pkg; Pkg.test()'       # full suite (~15 min on 4 threads)
BRIAREUS_TEST_SHARD=2 julia --project=. -t 8 -e 'using Pkg; Pkg.test()'     # a third (1|2|3)
julia --project=. test/docrefs.jl                        # docs guard, ~3 s
julia --project=docs -t auto docs/make.jl                # docs; runs every tutorial
julia --project=docs -t auto docs/literate/<name>.jl     # one tutorial as a script
julia --project=BriareusGUI -t 8 -e 'using Pkg; Pkg.test(; julia_args = ["--heap-size-hint=2G"])'     # GUI (~7 min)
julia --project=BriareusGUI -t 8 -e 'using BriareusGUI; exit(BriareusGUI._main(ARGS))'   # the window in a browser (after npm run build)
julia dev/prose/lint.jl [--fix] [files]                  # prose lint; --fix: spelling, %
cd BriareusGUI/frontend && npm run build && npm test     # frontend: types, bundle, unit tests
cd BriareusGUI/frontend && npm run dev                   # session server + page (prints the address)
cd BriareusGUI/frontend && npm run window                # the Tauri window (needs Rust); window:build for release
cd BriareusGUI/frontend/src-tauri && cargo test          # the window shell's unit tests
```

Run the tests with `-t 8` (the development machine's performance cores), not `-t auto`.
On Windows, every Julia thread commits stack memory, and each thread that calls BLAS also
commits a 128 MB OpenBLAS buffer: at 24 threads a GUI test process committed 10.3 GB
against 6.6 GB at 4 threads, for a 14% shorter run.

`BRIAREUS_NO_WORKLOAD=true` skips the precompile workload (end of `src/Briareus.jl`) for
quick rebuilds; caches don't key on it, and Julia 1.13 rebuilds on file content, not
timestamps (`touch` is not enough): change a source file's content before timing first results.
The shard map is at the top of `test/runtests.jl`: a new test file goes in it, and files
whose helpers others use share a shard. Expensive fixtures (deposition operators, view
factors) dominate the suite: build one per geometry and share it across testsets, and
release a global one after its last testset. Testsets go in included files, never the body
of runtests.jl's outer `@testset` (one top-level expression: its locals live to the end).

## Working rules

- Validate against independent references (closed forms, exact convolutions, converged
  quadrature, Monte Carlo, ray traces converged at nspot ≥ 121), never against the method
  under test. Published shot data used as a check (e.g. PRE 109 Fig. 10, Dante) is never
  also a fit target; say which data a calibration was fitted to.
- New paths must leave existing results unchanged to the last bit unless the change is
  the point: say so in the commit and measure the difference. Screens that skip work
  (zero weights, culled rays) must be exact on Float64. The package is 0.x: a better
  design is reason enough to break an API or change results (no compatibility shims, no
  parallel old option); "existing results don't change" is never the argument for
  keeping a worse one.
- Tests: tolerances no tighter than ~1e-12 relative on summed quantities (CI CPUs round
  differently); no `@test` inside loops over elements or points — check the collection
  with one `@test all(...)` (a per-element loop once tripled the suite's test count).
- New public names need a docstring rendered by some `@docs`/`@autodocs` block (new src
  files go in a reference page's `Pages`); `test/docrefs.jl` enforces this and that every
  `@ref` resolves. Docs follow CompactLES.jl: Literate tutorials in `docs/literate/`,
  registered in `docs/make.jl`, each ending in "What this checks" with exact references.
  The docs environment has no ForwardDiff/Optim, and `Vec3` clashes with Makie there.
- Prose style: follow [reference/prose-style.md](reference/prose-style.md) in full for
  user-facing text (`README.md`, `BriareusGUI/README.md`, `docs/src/`,
  `docs/literate/*.jl`, public docstrings, and GUI Help topics, tooltips, error messages,
  and labels), and follow Sections 2, 3, and 6–10 for internal text (code comments, test
  names, research notes, and commit messages). Do not imitate older surrounding text. A
  hook in `.claude/settings.json` blocks an edit that adds prose (Markdown text,
  docstrings, or comments) until the session has read that guide in full, and again after
  each compaction. Edits through the shell are banned: create and change files with the
  Write and Edit tools only, scratch scripts included. A second hook blocks shell commands
  that edit files, such as `sed -i`, a redirect or copy into the repository, and inline
  code or a scratch script that opens a file for writing. Write clear, unhurried technical
  English (short 3–5 sentence paragraphs, complete clauses, standard technical verbs,
  serial commas, one determiner per 3+ item list). Keep user-facing prose free of
  "we"/"you", using direct imperatives for user actions and active verbs with software
  subjects for code behavior instead of awkward passives. Avoid `of`-chains, verb-gapping,
  dropped nouns after possessives, nominal `what` clauses, mind verbs for software, folksy
  monosyllables or container verbs, and refactor history. Never point user-facing prose to
  unpublished research notes or internal files (`reference/notes/`,
  `reference/research-notes.md`, `ROADMAP.md`): either pull the findings and citations
  into published docs (or developer docs) or remove the reference.
- Hard prose lint (`dev/prose/lint.jl`, run on edits via `.claude/settings.json` and on
  commits with `git config core.hooksPath dev/githooks`): American spelling everywhere
  (comments and data headers included), no space before `%` (`0.5%`, including in output
  strings), no emphatic `own` (`its own`, `their own`, `'s own`), no doubled-noun idioms
  (`bit for bit`, `vertex for vertex`), no `alike`, `at once`, or `as one` / `as one edit`,
  and no "we"/"you" in docs or docstrings.
- Sources: docstrings state when a value is derived or an engineering default rather than
  a facility criterion; record sources and confidence in `reference/notes/`,
  and cite primary papers directly in published docs. Papers are cite-only (numbers with
  citations, never copied text or figures). Non-public data *never* enters the
  repository; public examples use mock-ups.
- Windows: Python `open()` defaults to cp1252 and writes CRLF in text mode — pass
  `encoding='utf-8', newline='\n'`, or use the Edit tool. Julia triple-quoted strings
  dedent, so multi-line `replace` patterns built from them miss indented code.

## Conventions

- Units: mm, ns, TW, TW/mm² (×1e14 → W/cm²), eV; angles in degrees at the API.
- Beams: direction fixed by the port (`k = -port`); pointing translates the axis through
  `aim`; best focus at `aim + defocus·k`; the spot `a` axis at `angle` from port θ̂ toward
  φ̂. `Beam.aperture` is `:round`, `:square` (a NIF beam), or `:quad` (a NIF quad): the
  four beams of a quad cross at `aim`, and each has its focus at `aim + defocus·kᵢ` on its
  axis, so code that sums over `cone_directions` takes each direction's focus from
  `_cone_foci` or `_cone_shifts`, never one focus for a quad. A `DepositionOperator` depends on geometry and ports only (not materials, aims,
  spots), is valid only while ports are unchanged, and serves every aim — so don't drop
  its points on a profile cut-off at construction.
- Elements are radiating patch sides; one-sided surfaces radiate from the front and their
  back side absorbs laser light as a per-component loss (`<name>_outside`). Apertures are
  transparent with α = η = 0. Patches must be planar (on a cylinder, mesh anything but
  chord rectangles as triangles); remeshed CAD elements are the one folded exception.
- Optimization path (`apply`, `deposit`, the flux response, moments, objectives): generic
  in the number type for ForwardDiff. Threaded loops go through a function barrier (a
  runtime eltype captured in a `Threads.@threads` closure boxes and allocates per point).
  Objectives must be thread-safe (gradient chunks run concurrently). Keep heterogeneous
  tuples out of generators and abstract-typed loops on hot paths (inference blow-ups).
- A long function that takes user callables (closures, objectives, callbacks, schedules
  like `beams_at`) is `Base.@nospecializeinfer` with `@nospecialize` on those arguments;
  `@nospecialize` alone still infers per closure type through the keyword wrapper, and
  each closure then recompiles the whole body. `test/inference.jl` guards this (compiled
  instances of the keyword body) and checks the optimization path on Float64 and the
  optimizer's duals with `@inferred` and JET (`report_opt`, `report_call`, `target_modules =
  (Briareus,)`): add a case there for each such function and each new hot-path function. A
  Float64 constant (`Inf`, `init = 0.0`) returned beside duals is the usual culprit.
- Mode analysis integrates Pₗ/Yₗₘ over each facet's exact solid angle; centroid × A cosθ/R²
  leaks P0 into P2 at 0.5%.
- Deposition sums the best-focus profile over the f-cone directions; the moment-matched
  `intensity` is for envelopes only (wrong shape far from focus).
- A `RadiationModel` computes hierarchical view factors (`HMatrix`) by default.
  `storage = Float64` is the dense reference for validation, and `Float32Matrix` is opt-in
  only (not precompiled). Storage and solver are independent: a model up to
  `LARGE_MODEL[]` (10k) elements factors the dense expansion of its radiosity matrix, and
  a larger one is never densified or factored. Go through `mul!`/`*`, and never index
  `m.F` element by element (an `HMatrix` entry searches the blocks). `RadiationModel{M}`
  is parametric, so loop over `m.F` only behind a function barrier.
- `Component.part` names the user's part (CAD fits split parts into pieces); name-taking
  APIs go through `parts`/`part_pieces`, and rebuilding a `Component` must pass `c.part`.
- Calibrated tables and constants (VisRad beam profiles, wall loss and re-emission, CBET,
  dynamics) are fitted to specific data recorded in the research notes; don't refit them
  to whatever run is at hand — remeasure against the data they came from.

## Layout

`src/Briareus.jl` includes the files in dependency order (the list there is the map):
roughly shared helpers (`utils.jl`, `csv.jl`), geometry, meshes and BVH → albedo models,
materials, targets and CAD fitting → beams, pulses, facilities, deposition, the
laser–plasma protocol (`lpi.jl`) → view factors
(`viewfactors.jl`, `storage.jl`, `hmatrix_tree.jl`, `hmatrix.jl`) → radiation → analysis,
imaging, optimization (`pointing.jl`, `scenario.jl`, `objectives.jl`, `optimizer.jl`,
`constraints.jl`, `al_solver.jl`) → time dependence (`spectral.jl`, `history.jl`, Dante,
`dynamics.jl`) → clearance, backlighters, uncertainty, implosion → bubble, VisRad and
I/O, CBET. Two submodules come last. `Briareus.Benchmarks` (`benchmarks.jl`) holds the
published shot data and fitted fixtures, which are not exported from `Briareus`: a new
digitized table goes there. `Briareus.GUIAPI` (`gui_api.jl`) lists every internal that
the application uses; the application calls no other `Briareus._name`. `examples/` holds
the facility studies (`n221204.jl` is the shot benchmark); `BriareusGUI/` is the GUI
subpackage. Its presenter (`src/presenter/`) holds the window's state and the `br_*`
commands without a window toolkit: a command acts on the calling task's presenter
(`with_presenter`), reports changes through `_set!` and `_sync_rows!`, and reaches the 3D
view only through `view_command!` and `view_camera`. `Controllers.scene_layers`
(`src/controllers/scene_layers.jl`) holds the 3D scene as data with a revision per layer,
and the picking functions: scene content and picking go there, and a renderer only draws
the layers. `src/controllers/plots.jl` holds each 2D plot as data (`plot_data`,
`plot_payload`) and the one export path (`export_plot`): a new plot or export format goes
there. The session server (`src/server/`, `briareus serve`) is a presenter consumer over a
WebSocket and HTTP: after a change to the presenter's rows, properties, or commands, run
`BriareusGUI.write_typescript_protocol()` to regenerate `frontend/src/protocol.ts`
(`test/test_server.jl` fails on a stale file). The browser frontend (`frontend/`, React,
TypeScript, and Three.js) is a client of that server: it draws the scene layers and shows
the presenter's text, so scene content, number formatting, and labels stay in Julia. Its
plot panes are in `frontend/src/plots/`: a new plot also needs a catalog entry
(`catalog.ts`) and a pane body (`PlotPane.tsx`) there. Its
Help topics are in `frontend/src/help/topics.ts`. The Tauri window
(`frontend/src-tauri/`) starts `briareus serve` and shows the page; a bare `briareus`
serves the built page (`frontend/dist`, or `window_page()`) and opens it in the browser.
What differs between the browser and the window goes through `frontend/src/host.ts`. Never
use a middle dot in GUI text; use periods for separate sentences, newlines for multi-line
tooltips, and commas or semicolons only for short parallel phrases. The package loads
no graphics package (`test/test_boundary.jl`). `npm run unused` lists presenter commands,
properties, and row models that no frontend source uses: a new one needs a consumer. Pkg
writes a `[sources]` entry into
`BriareusGUI/Project.toml` on `resolve` or `develop`; remove the entry before committing.
