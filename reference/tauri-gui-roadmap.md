# Briareus Tauri GUI Port & UX Redesign Roadmap

Created 2026-12-05 (split out from item E.2 of [userbase-roadmap.md](userbase-roadmap.md)).
This roadmap covers replacing the Qt/QML + GLMakie frontend (`BriareusGUI/src/qml/`,
`src/qt/`, `src/canvas/`, ~12.9k lines) with a **Tauri v2 + React/TypeScript + Dockview +
Three.js + Plotly.js** desktop and web frontend over the existing framework-free
`BriareusGUI.Controllers` backend (`src/controllers/`, ~15.9k lines).

The rewrite keeps the presentation layer, which is the framework-neutral presenter in
`src/presenter/` (`presenter.jl`, `commands.jl`, `models.jl`, and `dirty.jl`, ~3.2k
lines). The presenter defines the window's displayed state and command set: 321 property
keys, 24 row models, about 219 `br_*` commands, and 10 dirty domains. This layer becomes
the protocol (§6).

**Core rule:** Do not 1:1 clone the QML layout. Use the rewrite to eliminate the current
layout, viewport-clipping, triad, timeline, and multi-plot UX limitations on the first pass,
while keeping `Controllers` as the single source of truth.

## Status (2026-12-07)

Marks: **done**, **partial**, **open**.

| Phase | Scope | Status | Note |
|---|---|---|---|
| **T0 — Backend boundary, presenter & protocol** | Window moved to a package extension, presenter lifted from `src/qt/`, scene layers and picking in `Controllers`, the 3 boundary cleanups, local HTTP/WS server, slim system image measured | done | The six steps of §6.2 are done, and the T0 gate is met (`dev/release/README.md` records the packaging measurements). The window is the package extension `BriareusGUIQtExt`, and the package loads without Qt or GLMakie. The presenter is in `src/presenter/` and runs without a window. `Controllers` is isolated from Makie/Qt and provides the 3D scene as data (`scene_layers`), which the Makie canvas draws. `Controllers` also provides the scene bounds (`scene_bounds`), the plots as JSON payloads with one export path (`plot_payload`, `export_plot`), and a triad target that does not depend on the selection (`triad_target`). `briareus serve` (`src/server/`) serves the presenter over a WebSocket and the scene layers over HTTP, with generated TypeScript types. One piece still sits on the Qt side: `review_images`, which renders through GLMakie (§6.2) |
| **T1 — Shell, Model Tree & 3D Viewport** | Tauri v2 + React/TS + Dockview collapsible shell, Three.js WebGL2 (wide-range depth buffer), GPU clipping, ViewCube, HUD, context menus | done | The walking skeleton (`BriareusGUI/frontend/`) runs in a browser against `briareus serve`: the model tree with selection, every scene layer drawn in Three.js, the `cad_camera.jl` camera, picking through the server, frame labels, and a properties pane drawn from the presenter's field rows. The depth measurement is done (§3.1). The Dockview shell (`frontend/src/shell/`) holds the 3D view in the central group and the model tree, the properties, and the beam table in edge groups that collapse with a header button or Ctrl+B, Ctrl+I, and Ctrl+J; Shift+Space toggles the focus mode, and the layout persists in local storage. The model tree has the search (`br_tree_filter`), the `BeamDots`, the display boxes, and drag-and-drop into an assembly, and one right-click menu (`frontend/src/panels/nodeMenu.ts`) serves the tree and the 3D view. The 3D view has the Heads-Up bar (fit, *Look from* a beam, a port, or a diagnostic, the cutaway with its sector and plane settings, coloring with the 1ω filter, the beam style, length, coloring, and 1ω contour, and a picture of the view), the ViewCube with faces, edges, corners, quarter-turn arrows, and animated view changes, the colorbar with the server's scale texts, a range lock, and a logarithmic scale (`set_color_scale!`), the hover readout (`pick_text` through the `pick` method's `describe` option), and the GPU cutaway (§3.2). The gate's check ran locally on a 192-beam NIF workspace with CAD parts: with every 3ω and 1ω beam volume drawn to 5,000 mm (about 788,000 triangles), the view held 60 fps in Chrome on a desktop GPU at the target scale and at the chamber scale, with no clipped beam volume and no z-fighting, and the three outer panes collapsed and opened. A plane cut has a drag handle for its offset (§3.2). The Tauri wrapper (`frontend/src-tauri/`) starts `briareus serve --exit-on-eof` as a child process and passes the port and the token to the page, so the server stops with the window, including after a crash. The wrapper keeps the pane layout in `appConfigDir`, restores the window's bounds on an attached monitor, saves a picture through a native dialog, and opens a design file from the command line. The same 192-beam check in the built window (WebView2) held 60 fps at both scales. Open: a check of the tree's drag-and-drop with a real pointer, because the automated check sent scripted drag events. Pop-out windows come with the plot panes in T3, which are the first panes that need them. The inspector pages for beams and frames belong to T2, and the workspace presets to T4. The Qt window ignores a logarithmic color scale, which only this frontend can select |
| **T2 — Inspector, Global Time Bar & Triad** | Fluid CSS Grid inspector, persistent Global Time Bar, SolidWorks-style opt-in overlay triad (smooth default, `Shift` snap) | done | The three deliverables are built, and the gate is met. The Properties pane (`frontend/src/inspector/`) has a page with collapsible sections for the target, a part, a piece, a window, an assembly, a frame, a beam row, and each analysis. A check script found no clipped field, list, or text on any page at the 320 px minimum width. The triad (`frontend/src/viewport/triad*.ts`) starts only from G, the node menu, or the Placement section, draws after a depth clear over the beam volumes, drags smoothly with the Shift and Ctrl+Shift snaps, takes a typed amount after a click on a handle, and commits one edit per drag (`br_triad_preview`, `br_triad_move`). The time bar (`frontend/src/timebar/`) has the Static and History switch, play, step, loop, the slider over the total-power curve, the time field (`br_time_at`), and the stale warning. `test/test_server.jl` checks that one `br_time_step` sends one `changes` message that advances the 3D coloring and moves the cursor of the time chart and the diagnostics chart. On 2026-12-08 the time-scrub check ran in the built window after a 49-step N221204 history with NIF Dante 1 and the lower SXI recorded. The 3D view, colored by the incident flux, stayed in the main window, and the Time Charts and Diagnostics plots were popped out to separate windows. Each press of the time bar's step button, each `[` key, and a drag along the slider moved the 3D colorbar's time, the time chart's cursor, the Dante waveform's cursor, and the SXI image at the cursor to the same time. The same session checked the triad with real pointer and key events: G started it on a new sphere, a plain drag along x moved the sphere by 0.223 mm, a Shift drag moved it by exactly 0.2 mm, and one Ctrl+Z undid only the last drag. That check found that quick `[` or `]` presses lost steps, because each press stepped from the step on the screen; a press now steps from the step that an earlier press requested (`StepTarget`). The Drive page has no switch between the 3D target and the flux map, and the *+ Plot* button opens the flux map instead |
| **T3 — Unified 2D Plots & Native Pop-Outs** | Plotly.js scientific charts/heatmaps + interactive SVG engineering diagrams inside shared `PlotWindowChrome` with Tauri `WebviewWindow` pop-outs & monitor-safe persistence | done | All eight plot panes work in the browser and in the built window. The *+ Plot* button beside the 3D View tab opens a plot as a tab in the 3D view's tab group (`frontend/src/plots/`, `shell/layout.ts`). A command that switches the drive view to the flux map or the x-ray image opens the corresponding tab, so no plot replaces the 3D view. Plotly (`plotly.js-cartesian-dist-min`, imported on first use) draws the flux map, the x-ray image, the time charts, the diagnostics with the imager images, and the placement sweep from the figures that `figures.ts` builds. The 1ω slice, the keep-out map, and the port map are SVG drawings built from presenter properties, with labels formatted in Julia. Every pane has the shared bar (`PlotChrome.tsx`) with image export, data export through `br_export_plot`, view options, *Pop out*, and *Dock back*. `PLOT_FORMATS` has an eighth plot, `:xray_image`. The Tauri shell opens a plot window with `open_plot_window`, saves the list of open plot windows in `appConfigDir`, and reopens them at the next start. The window-state plugin restores a saved position when any window corner lies on an attached monitor, so the shell also moves a window whose title bar lies on no monitor to the center of the primary monitor (`title_bar_on_screen` in `src-tauri/src/lib.rs`). A check in Chrome against `briareus serve` on 2026-12-07 covered all eight panes, chart clicks that move the time cursor and select a sweep step, the color-range lock, and SVG and PNG export. A check in the built window on the same day covered the gate. Two popped-out plots followed a time scrub and showed the "out of date" badge after a beam edit, *Dock back* returned a plot to the main window, the open plot window reopened at the next start, and the imager images in the Diagnostics pane followed the time cursor. The development machine has one monitor, so the check simulated a detached monitor with saved bounds: a plot window saved beyond the screen edge reopened on the primary monitor, and a plot window and a main window whose saved title bars lay above and beside the screen reopened at its center. The native save dialogs of a plot window remain unchecked, and they use the same shell commands as the 3D view's picture and the data export |
| **Cut-over** | Qt extension, QML, and `canvas/` removed; docs and release workflow rewritten | done | Done on 2026-12-08. `BriareusGUI` has no extension, weak dependency, QML, `canvas/`, or `qt/` code, and `test/test_boundary.jl` checks that the package and its tests load no graphics package. `npm run unused` reports 0 of 214 commands, 0 of 340 property keys, and 0 of 21 row models unused. The scripting `request_help` keeps the Help request a consumer. The in-window 1ω review export (`br_tl_review`) writes the report directly instead of waiting for Qt canvas grabs, and the scene layers keep only the form that the frontend draws (whole triangles and a `:cut` layer). A bare `briareus` serves the built page and opens it in the default browser (`window_page`, `page_url`), and it stops at the last closed tab or Ctrl+C. `review-1w` writes HTML, CSV, and SVG slices without Daylight pictures. CI's GUI job needs no GL libraries or display. The Desktop application page, `BriareusGUI/README.md`, `dev/release/README.md`, and `Release.yml` describe only the new window; the screenshots in `docs/src/assets/gui/` still show the Qt window and need retaking from the built window. Before the cut-over, `frontend/scripts/unused.mjs` (`npm run unused`) listed 10 of 223 commands, 13 of 353 property keys, and 3 of 24 row models. Before that count, eleven names that the Qt window did not use either were deleted, and the frontend gained the results panes (`src/results/`: Drive, Time, Diagnostics, Optimization, Clearance, Sweep, and TaLIS), the menu bar (`src/shell/MenuBar.tsx` and `appMenu.ts`: sessions, new targets, imports and exports, design comparison, the retune and CAD preparation panels, and the shortcuts), the Cut settings panel (`src/viewport/CutPanel.tsx`), and the outage score table under the port map. Every name that remains serves only the Qt window and is removed with it. Those are the grab paths (`cutGrabPath` included), `mainCanvas`, size requests, and the legend models; the image or map in place of or beside the 3D view (`br_diag_image`, `br_diag_pick_image`, `diagImageIndex`, `br_close_image`, `br_set_view`, `br_side_view`, `sideView`, and `hasCapsule`), which plot tabs replace; the Qt chart titles and notes (`br_time_chart`, `timeTitle`, `timeEmpty`, `timeLabel`, and `swEmpty`), which the plot tabs and the time bar replace; `br_help`, `br_cm_export`, and `diagFolders`. Open: the menu bar's shortcuts and save dialogs ran in the built window through scripted events, and a check with a real keyboard and the native dialogs remains. Gate: every `br_*` command and property key has a frontend consumer |
| **T4 — Packaging, Polish & Web Sandbox** | Workspace presets, `Ctrl+K` command palette, slim headless `PackageCompiler` backend (no Qt/GLMakie), Windows/macOS Tauri installers, public web sandbox | partial | The `Ctrl+K` command palette is done (§5.3): `frontend/src/shell/CommandPalette.tsx` searches every enabled menu line, every model tree row with the rows of collapsed nodes (`br_palette_rows`), the view from each beam's port, and the view from each diagnostic, and `palette.ts` ranks the fuzzy matches. In the built window, Ctrl+K, a typed query, and Enter selected a beam, opened the Cut settings, and offered the Dante views. The packaging builds on CI. `dev/release/build.jl` builds the backend with the page in `share/briareus/page` and the package's data files in `share/briareus/data`. `npm run installer` (`src-tauri/tauri.bundle.conf.json`) bundles the backend as the app's `backend/` resource, and the shell starts it (`bundled_server`). `Release.yml` builds the page, the backend, an NSIS setup program on Windows, and Briareus.app with a disk image on macOS. The registered package carries no page (the `briareus_page` artifact was dropped on 2026-12-13), so the Pkg app serves the window only from `BRIAREUS_PAGE` or a checkout. The publish job marks the GUI release as the latest and names the installers without the version, for `releases/latest/download/<name>` links in the READMEs. The 2026-12-09 workflow run built every backend (Windows 53 min, Linux 42 min, macOS arm64 26 min on the 7 GB runner), and each passed `smoke.sh` with its data check. It also built the 163 MB Windows setup program, within the 150 to 200 MB target. A second run with ad hoc macOS signing (identity `-`) built a 221 MB disk image with an 817 MB Briareus.app. The cold launch of an installed window remains to measure. The workspace presets and the web sandbox remain. Replaces the 2.2 GB / 12.6 GB-RAM-to-build Qt bundle (`dev/release/README.md`) with a slim headless backend |

---

## Locked-In Architecture & UX Decisions

- **Desktop & Docking Shell:** **Tauri v2** + **React** + **TypeScript** + **Dockview** + **Zustand**.
- **3D Viewport:** **Three.js** (WebGL2 with a reversed floating-point depth buffer or, without `EXT_clip_control`, `logarithmicDepthBuffer: true` (§3.1), native GPU clipping planes, post-depth-clear overlay pass for gizmos).
- **2D Plotting:** **Plotly.js** for all standard scientific charts, heatmaps, and synthetic images (reusing built-in box-zoom, pan, autoscale, hover readouts, log/linear axes, and PNG/SVG export rather than maintaining custom plot widgets), paired with interactive **SVG** for Briareus's bespoke engineering diagrams (1ω transverse slice, safe-corridor keep-out map, clickable ROE chamber port map).
- **Placement Triad:** Explicit opt-in via right-click or `G` (never always-on when selecting); **smooth by default**, hold `Shift` to snap (`Ctrl+Shift` for fine snap), plus click-handle numeric entry.
- **Window & Pop-Out Persistence:** Persist main window bounds, Dockview layout, pane collapse states, and pop-out window positions in local user config (`appConfigDir`, never in `.briar` files). Validate against Tauri's `availableMonitors()` on restore so off-screen windows (unplugged secondary display, different resolution/DPI, or another machine) clamp onto a visible display or fall back to docked tabs.
- **Why this also solves Workstream E.1 packaging:** The Qt/GLMakie `PackageCompiler` build (`dev/release/README.md`) is 2.2 GB (1.2 GB sysimage), peaks at 12.6 GB RAM to compile (exceeding 7 GB macOS arm64 CI runners), requires `QT_QPA_PLATFORM=offscreen` for headless CLI commands on Linux, and takes ~15 s to first frame under Xvfb. Stripping `GLMakie`, `QML`, `QMLMakie`, and `Qt6_*_jll` from the Julia backend removes all four bottlenecks together.

### Decisions of 2026-12-05

- **Slim boundary by package extension:** The Qt window moves to a `BriareusGUI` package extension triggered by GLMakie, QML, and QMLMakie. The extension contains `src/canvas/`, the `src/qt/` Qt glue, `first_frame.jl`, and `review_images`. Those packages and the Qt libraries become weak dependencies, so Julia's package loader guarantees that the backend loads without them. Cut-over then deletes the extension.
- **No Qt releases from main:** `BriareusGUI` 0.4.x remains the Qt release. Qt fixes go on a release branch cut from the last commit before the extension split. The next release from main is the Tauri application.
- **Qt layout freeze:** The freeze is in effect, because the presenter is in place (§6.2, step 2). QML and canvas work is limited to bug fixes, and new `Controllers` features appear only in the new frontend. The redesign resolves the open layout and density items in [ROADMAP.md](ROADMAP.md) (23 to 26, 30, and 31), so none of them is done in QML.
- **Daylight pictures:** At cut-over, `briareus review-1w` writes its packet with the SVG slices but without the rendered Daylight pictures, and the application exports those pictures from the Three.js view. If the command needs pictures again, a depth-sorted SVG rendering of the orthographic Daylight view can be built from the scene layers.
- **Browser first:** Develop the frontend against `briareus serve` in a browser. The Tauri wrapper came at the end of T1 with the server start and the native dialogs, so the Rust toolchain was not needed before then. `frontend/src/host.ts` holds every difference between the browser and the window, and the page still runs in a browser. Pop-out windows are part of T3.
- **Measure logarithmic depth before building on it (done):** A logarithmic depth buffer disables early depth rejection, so 192 translucent beam volumes may not render at 60 fps. The T1 skeleton measured the 192-beam, 5,000 mm case (§3.1). Both the logarithmic buffer and a reversed floating-point buffer hold 60 fps, and the reversed buffer draws faster, so the view uses it where the browser supports it. The two-pass near/far render is not needed.

---

## 1. Reference-Software UI Audit

Briareus spans **mechanical CAD** (parametric/STL assemblies, frames, cutaways),
**optical/laser design** (beams, unconverted light, irradiance/flux maps, port views), and
**time-varying 3D physics** (drive histories, synthetic diagnostics). Each UI element in
the new shell maps to a concrete user need established in those domains:

| Reference Tool | UI Element | User Need It Serves | Briareus Tauri Equivalent |
|---|---|---|---|
| **SolidWorks / Onshape** | **Right-click context menu** on both 3D geometry and tree nodes | Reach frequent per-object actions without hunting menus or scrolling the inspector | Unified context menus for parts, beams/quads, frames, and empty viewport space (§5) |
| **SolidWorks** | **Explicit *Move with Triad* mode** (right-click to enter, `Esc`/Done to exit) | Prevent accidental moves when clicking parts for selection or inspection | Opt-in triad mode with overlay pass and smooth/snapped modifier drag (§4) |
| **SolidWorks / Onshape** | **Heads-Up View Toolbar** (compact translucent strip at top of 3D viewport) | Instant access to view toggles (Fit, Ortho, Cutaway, Beams, Color Field) on the canvas | Floating viewport HUD strip + interactive **ViewCube** orientation triad (§3.3) |
| **SolidWorks / FreeCAD** | **Interactive GPU Section-Plane Gizmo** | Drag a cut plane through a target at 60 fps instead of typing offsets in a popup | Three.js native GPU clipping planes + draggable plane handle (§3.2) |
| **Onshape / Blender** | **Collapsible side & bottom drawers** + **Isolate / Hide** | Reclaim space for 3D inspection or wide tables; inspect buried parts without toggling 20 boxes | Collapsible Left/Right/Bottom panes + right-click *Isolate* mode (§2.1, §5.1) |
| **Zemax OpticStudio / FRED / VisRad** | **Dockable & Pop-Out 2D Analysis Windows** with per-window toolbars | View 3D geometry beside 2D flux maps, slices, or port maps and export PNG/SVG/CSV directly from the plot | First-class dockable/pop-out Plot Panes (`WebviewWindow`) with shared `PlotWindowChrome` (§2.2) |
| **Zemax / VisRad** | **Linked Selection** between 3D rays/beams, tree, and beam table | Select a beam in 3D or a failing TaLIS row and inspect/edit it everywhere | Bidirectional selection bus over WebSocket synced with `Controllers.ViewState` (§6) |
| **ParaView / VisIt / Blender** | **Global Time Bar** (decoupled from analysis tabs) | Scrub `t` while watching 3D fields and time-varying diagnostics (Dante, X-ray imagers) update together | Persistent collapsible Timeline Bar pinned above the bottom drawer (§2.3) |
| **ParaView / VisIt** | **Viewport Scalar Bar (Colorbar) Controls** | Lock min/max scale, toggle log/linear, or filter categorical verdicts on the viewport | Interactive colorbar overlay inside the 3D viewport (§3.3) |
| **VS Code / Blender / Onshape** | **Command Palette (`Ctrl+K`)** | Reach any command, port view, diagnostic, part, or beam in 2–3 keystrokes | Fuzzy command palette indexing actions, ports, diagnostics, parts, and beams (§5.3) |

---

## 2. Workspace Shell, Docking & Pop-Out Plots

### 2.1 Collapsible & Dockable Shell

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│ Menu Bar (File · Edit · Insert · Target · Beams · View · Compute · Tools)    │
│ Workspace Presets: [Setup] [Drive & Time] [1ω / TaLIS] [ROE]   [⌘K Search]  │
├──────────────┬───────────────────────────────────────────────┬───────────────┤
│ ◀ Model Tree │ [3D View 📌] [Capsule Map ×] [1ω Slice ×] [+] │ Properties ▶  │
│  [Filter...] │ ┌───────────────────────────────────────────┐ │               │
│  ▾ Target    │ │   Viewport HUD (Fit|Ortho|Cut|Beams|Map)  │ │  ▸ Identity   │
│    ■ hohl... │ │                                 [ViewCube]│ │  ▸ Placement  │
│    ■ caps... │ │              3D Three.js Scene            │ │  ▸ Geometry   │
│  ▾ Beams     │ │          (or split side-by-side           │ │  ▸ Material   │
│    ●●● Inner │ │           with any 2D Plot pane)          │ │  ▸ Mesh       │
│  ▾ Frames    │ │                              [Colorbar]   │ │               │
│  ▾ Analyses  │ └───────────────────────────────────────────┘ │               │
├──────────────┴───────────────────────────────────────────────┴───────────────┤
│ ⏱ [▶] [◀][▶] ──●━━━━━━━━━━━━━ 6.40 ns / 12.0 ns  [Sparkline] [Static|Hist] ▼ │  ← Global Time Bar
├──────────────────────────────────────────────────────────────────────────────┤
│ ▼ Results: [Beams] [Drive] [Time] [Diagnostics] [Optimize] [Clearance] ...   │  ← Collapsible Bottom Drawer
│   (Sortable/filterable tables, summaries, inline controls)                   │
├──────────────────────────────────────────────────────────────────────────────┤
│ Status · Busy progress · Active hover readout · Gesture hint                 │
└──────────────────────────────────────────────────────────────────────────────┘
```

- **Collapsible panes:** Left (Model Tree, `Ctrl+B`), Right (Properties, `Ctrl+I`), and Bottom (Results, `Ctrl+J`) each collapse via edge chevron or shortcut; `Shift+Space` toggles viewport-only focus mode.
- **Never-clipped Properties inputs:** Enforce minimum open width (`>= 320 px`) and fluid CSS Grid rows (`grid-template-columns: minmax(96px, 40%) minmax(84px, 1fr) auto;`) so numeric boxes never clip. Group fields into collapsible accordions (*Identity & Role*, *Placement*, *Dimensions*, *Material & Sidedness*, *Mesh*) and move one-off actions (*Move with Triad*, *Sweep along axis*, *Relink CAD*, *Cut through part*) into context menus and compact section-header strips.
- **Workspace presets:** One-click arrangements (*Geometry & Setup*, *Drive & Diagnostics*, *1ω / TaLIS Shot Review*, *ROE Outage Review*), customizable and persisted locally.

### 2.2 First-Class Plot Panes & Native Pop-Out Windows

- **Pinned 3D Viewport:** `3D View 📌` stays anchored in the central Dockview group—opening a 2D plot never overwrites it without leaving a single-click tab back to CAD.
- **Flexible placement:** Any 2D plot can open as a central tab beside `3D View`, split side-by-side with `3D View`, dock in the bottom drawer, or pop out into a native Tauri `WebviewWindow` (`Pop Out ↗`).
- **Shared `PlotWindowChrome`:** Every plot (docked or popped out) wraps a standard compact menu/action bar: **File** (*Save PNG…*, *Save SVG…*, *Export Data CSV…*, *Copy Image*), **View** (*Reset Zoom*, *Autoscale*, *Log/Linear*, *Settings*), stale badge, and **Pop Out (↗) / Dock Back (↙)**.

| Plot / Visual Type | Renderer | Backing `Controllers` API | Specific Controls |
|---|---|---|---|
| **Capsule θ–φ / Face / Foil Flux Map** | Plotly.js (`heatmap` / `contour`) | `flux_map`, `drive_summary` | Field selector, colormap, range lock, log/linear |
| **Synthetic X-Ray Image (along view)** | Plotly.js (`heatmap` / RGBA) | `xray_image!` | Sync camera / Freeze view, contrast, log/linear |
| **Time Charts** (Pulses, Drive History, Energy, Irradiance, Retune) | Plotly.js (`scatter`) | `time_chart` | Series toggles, click/drag global time cursor |
| **Diagnostic Waveforms & X-Ray Imager / Radiograph** | Plotly.js (`scatter` / `heatmap`) | `diagnostic_image`, `diagnostic_here` | Instrument & config switcher, linked to Global Time Bar |
| **Placement Sweep Chart** | Plotly.js (`scatter`) | `sweep_chart` | Click step to preview ghost in 3D |
| **1ω Transverse Slice (`s*`)** | Interactive SVG | `slice_drawing`, `export_plot` | Contour toggles (10% / worst-case) |
| **Safe-Corridor Keep-Out Map** | Interactive SVG | `corridor_drawing`, `export_plot` | Shadowing toggle, sphere/plane toggle |
| **ROE Chamber Port Map** | Interactive SVG | `roe_port_drawing`, `pick_outage!` | Click ports for hypothetical outage, role badges |

- **Monitor-safe pop-out persistence:** Store main bounds, Dockview state, and pop-out bounds `(x, y, width, height, scaleFactor)` in Tauri `appConfigDir`. On startup, verify against `availableMonitors()` that each saved window's title bar intersects a live monitor work area; otherwise clamp/re-center onto the primary monitor or fall back to docking it in the main window.

### 2.3 Global Collapsible Time Bar

- Appears automatically (36 px bar between the central workspace and bottom drawer) whenever a drive history exists (`timeHasHistory`), collapsible/pinnable from `View`.
- Includes: `Static` vs. `History` toggle, Play/Pause, Step Back (`[`), Step Forward (`]`), Loop, scrub slider over a faint total-power pulse sparkline, numeric time field (`ns`), and stale warning.
- Scrubbing invokes `set_time_cursor!` once and updates the 3D color field, Time tab charts, and Diagnostics tab (Dante waveforms cursor + time-gated X-ray imager/radiograph frames) simultaneously—eliminating tab jumping.

---

## 3. 3D Viewport Architecture (Three.js / WebGL2)

### 3.1 Zero Viewport Clipping & Full-Chamber-Radius Stability

Fixes the two current GLMakie canvas bugs (`_camera_bounds!` omitting `beam_length` and 1ω footprints in `BriareusGUI/src/canvas/scene_canvas.jl`, and 24-bit linear depth collapse in `BriareusGUI/src/canvas/cad_camera.jl`):

1. **Wide-Range Depth Buffer:** The renderer resolves sub-mm capsule/hohlraum features alongside 5,000 mm chamber-radius beams and 7,700 mm optics distances without clipping or z-fighting. `preferredDepthMode` (`frontend/src/viewport/scene.ts`) selects `reversedDepthBuffer: true` (a reversed floating-point depth buffer, which needs `EXT_clip_control`) and falls back to `logarithmicDepthBuffer: true`.
   - **Measurement (2026-12-05):** The starter NIF hohlraum with its 48 quads split into 192 beams, drawn as volumes to 5,000 mm (228,000 triangles), in Chrome on Windows with a Radeon RX 6800 XT. `window.briareus.benchmark()` orbits the view and times the draws. At 1284 × 1174 pixels every mode holds the display's 60 fps, and one draw takes 1.1 to 1.2 ms. At nine times the pixels (3852 × 3522), one draw takes 3.5 ms with the reversed buffer, 4.4 to 5.9 ms with the linear buffer, and 5.9 to 6.6 ms with the logarithmic buffer. The logarithmic buffer therefore costs about 1.8 times the fragment work of the reversed buffer, which matters on an integrated GPU.
   - **Open:** The measurement on an integrated GPU and in the macOS WebView, and the gate's check on a real 192-beam workspace.
2. **Three Decoupled Bounding Spheres:**
   - **Target Home Bounds (`F` / `Fit Target`):** Target geometry only (`t.scale`). Extending beams to chamber radius never blows out camera framing or orbit sensitivity.
   - **Selection Bounds (`Fit Selection` / double-click):** Selected parts or beams.
   - **Render Frustum Bounds (`near` / `far`):** Union of all visible geometry—target, ghosts, 3ω/2ω/1ω footprints, closest-approach planes, reflection cones, port rings, and corridor maps—with generous padding (`near = max(1e-3, 1e-4 * distToPivot)`, `far = max(10 * renderRadius, 20_000)`).
3. **Beam Extent Control & Axial Fade:** Quick viewport popover selector (`Auto 2× target`, `50 mm`, `200 mm`, `Chamber radius (5 m)`) with subtle distance fade on long beam volumes so chamber-scale beams provide context without obscuring the target or hijacking raycast picks.

### 3.2 Native GPU Clipping Planes (Cutaway)

- **Done:** The session server builds its layers with `scene_layers(sess)`. The body and highlight layers contain whole triangles, and the `:cut` layer contains the removed region (a sector or a half-space), the cut components, and the cut's edge segments. The materials of the body and the highlight discard the fragments in that region (`frontend/src/viewport/cut.ts`), with one flag per position for the per-component `cutSet`. One fragment test serves the plane and the sector, because Three.js clipping planes act on a whole material and cannot express a sector narrower than 180°. A change of the cut rebuilds only the `:cut` layer. The cut-over removed the exactly clipped form (`clip = true`) that the Qt window used; the tests compare the cut's edges with an exact clip of every drawn triangle.
- **Done:** A plane cut shows a drag handle, an arrow along the plane's normal that is drawn over the scene. A drag along the arrow moves the plane: the shader's offset follows the pointer immediately, and `br_cut_offset` receives the newest offset as soon as the server has answered the previous one. The numeric controls are in the cutaway menu: the sector's axis and range, and the plane's offset and normal.
- **Open:** A handle that turns the plane's normal, and a handle for the sector's azimuth.

### 3.3 Viewport HUD, ViewCube & Colorbar

- **Top-center Heads-Up View Bar:** `Fit` · `Ortho/Persp` · `Cutaway ▾` · `Beams: Off/Rays/Vol ▾` (with 1ω/2ω/3ω toggles, contour mode, extent, beam coloring) · `Target Color ▾` · `Look From ▾` (Ports, Diagnostics, Selected Beam) · `📷`.
- **Top-right Interactive ViewCube:** Click faces/edges/corners for standard views with smooth animated transitions; compact `Persp/Ortho` and `Turntable/Free` toggles underneath.
- **Interactive Colorbar Overlay:** Shown when `colorBy !== "component"`; clickable min/max range lock, `Lin/Log` toggle, and interactive category filter chips in `1ω disposition` mode (e.g., 1-click *"Hide curved-safe"*).
- **Hover Readout Pill (bottom-left):** Component/beam identity + live scalar value or 1ω verdict (`margin`, `|R₁|, |R₂|`, port angle).

---

## 4. Placement Triad Redesign (SolidWorks-Style)

1. **Explicit Opt-In Mode:** Selecting a part highlights it without displaying a triad. Activate via right-click → **Move with Triad**, hotkey **`G`**, or the Placement section header button. Exit with **`Esc`** or the floating **Done** button.
2. **Never Obscured by Beams:** Render the triad in a dedicated overlay pass (`renderer.autoClear = false; renderer.clearDepth(); renderer.render(gizmoScene, camera);`) so neither opaque parts nor translucent beam volumes ever occlude arrows, rings, or planar squares.
3. **Smooth by Default + Modifier Snapping + Direct Numeric Input:**
   - **Default drag:** Continuous smooth translation (mm) and rotation (degrees)—`Controllers.triad_parts` and `commit_triad!` already accept arbitrary `Float64` values.
   - **Hold `Shift`:** Snap to discrete increments (`15°` rotation, current `Move-along` step for translation).
   - **Hold `Ctrl + Shift`:** Fine snap (`1°` rotation, `0.1×` step for translation).
   - **Click handle to type:** Clicking a handle focuses an inline numeric entry beside it for exact moves (`-2.5` + `Enter`).
   - **Single-undo commit:** Live preview during drag; mouse release commits one `nudge_part!` / `turn_part!` edit to `EditHistory`.

---

## 5. Right-Click Context Menus, Model Tree & Command Palette

### 5.1 Unified Context Menus (3D Viewport & Model Tree)

| Target | Context Menu Items |
|---|---|
| **Part / Component** | **Move with Triad** (`G`) · **Zoom to Part** (`Z`) · **Isolate** (hide others / exit isolate) · ─── · **Display Mode ▸** (*Opaque / Transparent / Wireframe / Hidden*) · **Cutaway Through Part** · **Include in Calculations** · ─── · **Role ▸** (*Wall / Observed / Foil / Hardware / Thin Film*) · **Sweep Along Axis…** · **Prepare CAD Target…** *(STL)* · ─── · **New Assembly from Selection** · **Move into Assembly…** · **Rename…** (`F2`) · **Delete** (`Del`) |
| **Beam / Quad / Group** | **Look Along Beam** · **Zoom to Beam** · **Highlight in Beam Table** · ─── · **Include in Calculations** · **Show 3ω / 2ω / 1ω** · **1ω Inspection ▸** (*Closest Approach / Daylight View / Grazing View*) · ─── · **Split Quad into Beams** / **Merge into Quad** · **Move to Group…** · **Add to Hypothetical ROE Outage** *(when ROE exists)* |
| **Frame** | **Move with Triad** *(user frame)* · **Show Axes in 3D** · **Insert Child Frame** · **Coordinate Transform…** · **Rename…** · **Delete** |
| **Empty 3D Viewport** | **Fit Target** (`F`) · **Fit All** (`Shift+F`) · **Standard Views ▸** · **Look From Port…** · **Look From Diagnostic…** · ─── · **Orthographic Projection** · **Cutaway** · **Clear Active Overlays** *(Diagnostic / Diff / 1ω Focus)* · **Save View as Image…** |
| **Analysis Node (Tree)** | **Run** · **Open Results Tab** · **Pop Out Plot Window** · **Export Report / CSV…** |

### 5.2 Model Tree Upgrades
- Preserve component display swatches and the `1ω/2ω/3ω` `BeamDots` matrix.
- Add a top **search/filter bar** (crucial for 192-beam NIF shots and multi-part CAD), **hover quick-actions** (visibility eye + zoom crosshair), and **drag-and-drop** into/out of assemblies and frames.

### 5.3 Command Palette (`Ctrl+K`)
- Fuzzy search across all commands, NIF/OMEGA ports, configured diagnostics, target parts, frames, and beams/quads.

---

## 6. Protocol & `Controllers` Boundary Prep

### 6.1 Thin-Client Multi-Window Protocol

```mermaid
flowchart LR
    subgraph Julia["Julia Headless Backend (Slim PackageCompiler Sysimage)"]
        C["BriareusGUI.Controllers (DesignSession)"]
        P["Presenter (property keys, row models, br_* commands, dirty domains)"]
        SRV["Local HTTP + WebSocket Server (127.0.0.1:ephemeral)"]
        C <--> P
        P <--> SRV
        C -->|"Scene layers"| SRV
    end

    subgraph Tauri["Tauri v2 Shell (Native Menus, Dialogs, Multi-Window)"]
        MAIN["Main WebviewWindow (Dockview + Three.js + Timeline + Inspector)"]
        POP1["Pop-Out WebviewWindow (Plotly.js Map / Chart)"]
        POP2["Pop-Out WebviewWindow (Diagnostics / SVG Slice)"]
    end

    SRV <-->|"JSON RPC + State Diffs (WS)<br/>Float32 Mesh/Field Buffers (HTTP)"| MAIN
    SRV <-->|"WS State Sub + Plot Data"| POP1
    SRV <-->|"WS State Sub + Plot Data"| POP2
```

- **Authoritative state:** `Controllers.DesignSession` holds all domain state; frontend stores only view/shell state (Dockview layout, collapse flags, active `triad_target`, pop-out handles, hover state).
- **The presenter is the protocol:** After each tick, the server sends the changed property keys and row models, grouped by dirty domain. A client calls a `br_*` command by name. Number, label, and unit formatting stays in Julia, so no panel derives its text in TypeScript. A generator writes the TypeScript row, key, and command types from the Julia definitions, and a test fails when the generated file is out of date.
- **One presenter per session:** The presenter is an instance with no global shell. The main window and each pop-out subscribe to the same session, and a hosted sandbox can later run one session per visitor.
- **Local access only:** The server binds 127.0.0.1 on an ephemeral port and requires a token that the Tauri shell passes to its webviews.
- **Fast mesh/field transport:** Serve triangulated geometry (`Float32Array` positions, normals, component IDs) and scalar fields over localhost HTTP with revision hashes so time-scrubbing and color-mode switches update only the scalar buffer.
- **Native exports:** Every plot's *Save PNG*, *Save SVG*, and *Export CSV/HTML* uses Tauri's native file dialogs (`@tauri-apps/plugin-dialog` + `plugin-fs`).

### 6.2 Pre-Port Backend Work (Phase T0)

Complete the steps in this order. The Qt window keeps working after each step.

1. **Package boundary (done):** The window is the package extension `BriareusGUI/ext/BriareusGUIQtExt.jl` (Decisions of 2026-12-05), and `BriareusGUI.window_module()` loads it on request. The first test group runs with only `BriareusGUI` loaded and ends with a check that no GLMakie, QML, or Qt library was loaded. The `dev/window` environment opens the Qt window from a checkout.
2. **Presenter (done):** `src/presenter/` contains the refresh (`presenter.jl`), the `br_*` commands (`commands.jl`), the row types (`models.jl`), and the dirty domains (`dirty.jl`), and it loads with the package. A `Presenter` stores properties in a dictionary and rows in vectors, and it reports each `Change` to an `emit` function or to a change log. A command acts on the calling task's presenter (`with_presenter`, `use_presenter!`), and `COMMANDS` lists the command names for a consumer to register. Camera and overlay requests go to the consumer's 3D view through `view_command!` and `view_camera`, so the presenter has no canvas. The Qt extension is one consumer: `src/qt/shell.jl` copies the changes into the QML property map and the item models. `test_presenter.jl` and `test_dirty.jl` run without a window package, and `qt_window.jl` passes on the Qt window.
3. **Scene layers and picking (done):** `Controllers.scene_layers(sess)` (`src/controllers/scene_layers.jl`) returns the 3D scene as data in 14 layers: the body pieces with their target triangles and component ids, a coloring with one color or scalar value per triangle, beam paths, rays, and volumes, the 1ω and 2ω light, ghosts, the selection, and the window, frame, TaLIS focus, corridor, comparison, and sight overlays. Each layer has a revision, and `on_layers` reports the rebuilt layer names, so a change of the displayed field rebuilds the coloring without the geometry. `pick_surface`, `pick_ghost`, `pick_beam`, `pick_scene`, and `select_pick!` pick and select without a camera type: a beam pick takes the renderer's projection as a function. The Makie canvas draws every plot from the layers. `test_scene_layers.jl` runs without a window package, and `test_canvas.jl` checks the layers through the canvas.
4. **Boundary cleanups (done):**
   - **Triad activation:** `triad_subject(sess)` only reports which part the selection can move. A user interface stores the part that its triad moves, and `triad_target(sess, part)` returns that part's triad frame after each edit. `move_with_triad!` commits a drag on a named part and reports the move on the status line. The presenter publishes the movable part as the `triadSubject` property, and the `br_triad_frame` and `br_triad_move` commands take the part name. The Qt window still shows the triad on every movable selection: its shell passes `triadSubject` to the canvas (`set_triad_target!`).
   - **Plot payloads and exports:** `Controllers.plot_data(sess, name)` (`src/controllers/plots.jl`) returns the content of the eight plots in `PLOT_FORMATS`, and `plot_payload` converts that content to a JSON object (`json_ready`). The three drawings (`slice_drawing`, `corridor_drawing`, `roe_port_drawing`) return data, and the presenter writes their JSON text for the Qt panels. `export_plot(sess, name, path)` is the one export path, and the `br_export_plot` command calls it. It writes the flux map and a diagnostic image with `write_image_csv`, the time and sweep charts with `write_chart_csv`, and the slice, the keep-out map, and the port map as the core SVG drawings.
   - **Target and overlay bounds:** Each scene layer records its greatest distance from TCC. `scene_bounds(layers)` returns the `target` sphere and the `overlay` sphere, which encloses every layer: the beams at their drawn length, the 1ω and 2ω light, the ghosts, the keep-out map, and the other overlays. The Makie canvas sets its home view and clip planes from the two spheres, so its clip planes enclose long beams and the 1ω footprints.
5. **Server (done):** `briareus serve [design] [--port n]` (`src/server/`, on HTTP.jl) serves one presenter to local clients. The server binds 127.0.0.1 at a port that the operating system assigns, prints the port and a random token as one JSON line, and rejects a request without the token.
   - **WebSocket protocol:** A client receives a `state` message with every property, the rows of every model, and each scene layer's revision. After each tick with changes, a `changes` message groups the changed properties and row models by dirty domain (`Change.domain`). A request names a `br_*` command or one of the `plot`, `pick`, `camera`, `bounds`, and `shutdown` methods. The changes that a request causes reach every client before the caller's reply, and each request is one undo step. Camera commands reach the clients as `view` messages, and the clients report their camera with the `camera` method.
   - **Binary endpoint:** `GET /layer/<name>` returns a scene layer as one buffer (`encode_layer`): a JSON header, then little-endian `Float32` positions, normals, and colors, `Int32` faces, component ids, and source triangles, and `Float32` scalar values. The `ETag` is the layer's revision. Encoding a 150k-triangle body layer takes about 9 ms on the development machine, and a scalar update takes under 1 ms.
   - **Generated types:** `write_typescript_protocol()` writes `BriareusGUI/frontend/src/protocol.ts` with the row interfaces, the property keys and types, the command signatures, and the message shapes. `test_server.jl` fails on a stale file.
   - **Tests:** `test_server.jl` runs without a window package. A WebSocket client drives the `qt_window.jl` scenario, checks the state that it received against a new client's state, and checks every received property against the generated types.
6. **Packaging spike (done):** `dev/release/build.jl` builds the windowless application, and `dev/release/README.md` records three builds on Windows x64. With the release settings (default CPU targets), the build takes 16 min and peaks at 13.0 GB, and the application is 1.0 GB with a 648 MB system image and compresses to 270 MB. For native code the peak is 8.5 GB and the application is 943 MB, against 12.6 GB and 2.2 GB for the build with the Qt window. `briareus serve` is ready 0.8 s after the process starts, and `dev/release/serve_check.jl` measures a 157,000-triangle body layer in 13 to 22 ms and a coloring update in 2 to 3 ms over HTTP. On CI the Windows setup program came to 163 MB, within the 150 to 200 MB installer target, and the macOS arm64 build, which compiles for one generic CPU target, completed on a 7 GB runner.

---

## 7. Phased Execution & Acceptance Gates

| Phase | Deliverables | Concrete Acceptance Gate |
|---|---|---|
| **T0 — Backend Boundary, Presenter & Protocol** | The six §6.2 steps: window in a package extension (zero `GLMakie`/`QML`/`Qt6_*_jll` in the backend), presenter in `src/presenter/`, scene layers and picking in `Controllers`, the 3 cleanups, local HTTP/WS server with binary `Float32` mesh/scalar endpoints, generated TypeScript types and unit tests, slim system image built and measured | `BriareusGUI` loads and passes every test that needs no graphics context without loading Qt or GLMakie; the Qt window passes `qt_window.jl` on the presenter and draws from the scene layers; a WebSocket test drives the `qt_window.jl` scenario; the server started from the slim system image is ready in < 2 s and serves 150k-tri CAD meshes + scalar updates in < 50 ms; the slim image's size, peak compile memory, and start time are recorded |
| **T1 — Core Shell, Tree & 3D Viewport** | Walking skeleton in a browser against `briareus serve` (tree with selection, one body layer, the `cad_camera.jl` camera, picking, and a generic properties renderer) and the logarithmic-depth measurement; then the Tauri v2 + React/TS + Dockview collapsible shell; searchable Model Tree (`BeamDots`, swatches, drag-and-drop); Three.js viewport (wide-range depth buffer, decoupled target/overlay bounds, GPU plane + sector cutaways, ViewCube, Heads-Up bar, Colorbar, unified right-click menus) | Full NIF `.vrw` with 192 beams extended to 5,000 mm chamber radius orbits at 60 fps with zero 1ω footprint clipping or z-fighting; all three outer panes collapse cleanly; right-click works identically in viewport and tree |
| **T2 — Inspector, Global Time Bar & Triad** | Fluid CSS Grid accordion inspector pages; persistent Global Time Bar with sparkline; SolidWorks-style opt-in overlay triad (`G` / right-click, smooth default, `Shift` snap, click-to-type, single-undo commit) | No clipped text fields at minimum inspector width; scrubbing time updates 3D view, Time charts, and Diagnostics tab simultaneously without switching tabs; triad is never obscured by translucent beams and never triggers on plain selection |
| **T3 — Unified 2D Plots & Native Pop-Outs** | All 8 plot/diagram types (Plotly.js + interactive SVG) wrapped in `PlotWindowChrome`; tabbed & split beside pinned `3D View`; Tauri `WebviewWindow` pop-outs with Save PNG/SVG/CSV menu bar; monitor-safe layout persistence | Opening any 2D plot preserves the 3D tab; popping out 2+ plots updates live on time scrub and edits; unplugging a secondary monitor restores saved pop-outs safely onto the primary screen or docked tabs |
| **Cut-over** | A script lists each `br_*` command and property key that no frontend code uses, and each one is wired or deleted; the extension, QML, `canvas/`, and the Qt dependencies are removed in one commit; the Desktop application docs, `BriareusGUI/README.md`, and `Release.yml` are rewritten; `review-1w` drops the Daylight pictures | No `br_*` command or property key is unused; `BriareusGUI` has no GLMakie, QML, or Qt dependency; the documentation describes only the new window |
| **T4 — Packaging, Polish & Web Sandbox** | Workspace presets; `Ctrl+K` command palette; slim `PackageCompiler` backend bundled inside Windows (`.msi`/`.exe`) and macOS (`.dmg` / `Briareus.app`) Tauri installers; hosted public web sandbox | Clean Windows x64 and macOS arm64 installers < 150–200 MB, cold launch < 2 s, CI builds fit comfortably on standard 7 GB macOS arm64 runners, and `briareus` CLI runs on headless Linux with no `QT_QPA_PLATFORM` workaround; the public sandbox comes last, behind a separate gate (one session per visitor, file access by upload) |

T2 and T3 port one dirty domain at a time (`:tree`, `:selection`, `:beams`, `:drive`,
`:time`, `:optimize`, `:review`, `:talis`, `:sweep`, and `:view`), because each domain maps
to one presenter refresh function and one panel group. `qml/common/help.js` carries over
unchanged, and `frontend/src/help/entries.ts` replaces the entries for controls that
differ in this frontend.

## 8. Testing

- **Protocol:** Julia tests drive a session over the WebSocket through the `qt_window.jl` scenario, and they replace that file at cut-over.
- **Frontend:** Vitest covers the stores and the protocol client. Playwright runs the frontend in a browser against a headless server with mock-up fixtures, so these tests need no Tauri build.
- **Facility workspaces:** The T1 check on a 192-beam NIF `.vrw` runs locally only, because those files never enter the repository.
