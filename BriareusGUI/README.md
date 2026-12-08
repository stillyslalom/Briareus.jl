# BriareusGUI.jl

**BriareusGUI** provides a desktop window for [Briareus.jl](https://github.com/stillyslalom/Briareus.jl) laser-pointing
and view-factor radiation design. In one window, build a hohlraum or backlighter target,
point the beams, and inspect the laser deposition and the x-ray drive. The window also
optimizes the pointing, checks beam clearance from the hardware and from the TaLIS
target-configuration rules, and imports and exports VisRad pointing, beam-summary, and
workspace files.

![The Briareus window](https://raw.githubusercontent.com/stillyslalom/Briareus.jl/main/docs/src/assets/gui/overview.png)

The [Desktop application](https://stillyslalom.github.io/Briareus.jl/dev/gui/) page of
the documentation describes the window, a first session, and every panel.

## Install the `briareus` command

1. Install Julia 1.12.7 or later through juliaup. On Windows, run `winget install --id
   9NJNWW8PVKMN -e`. On macOS or Linux, run `curl -fsSL https://install.julialang.org | sh`.
   Open a new terminal afterward.
2. Install and compile the app, which takes about ten minutes once. Run
   `julia -e "using Pkg; Pkg.Apps.add(\"BriareusGUI\")"`, or enter
   `pkg> app add BriareusGUI` at the Julia prompt.
3. Put Julia's app folder (`~/.julia/bin`) on the `PATH`. The install issues a warning
   when the folder is missing. On Windows, run the following in PowerShell:

   ```powershell
   $p = [Environment]::GetEnvironmentVariable("Path", "User")
   [Environment]::SetEnvironmentVariable("Path", "$p;$HOME\.julia\bin", "User")
   ```

   On macOS (zsh), run `echo 'export PATH="$HOME/.julia/bin:$PATH"' >> ~/.zprofile`. On
   Linux (bash), append the same line to `~/.bashrc`.
4. Run `briareus --shortcut` to add Briareus to the desktop and the applications menu.
   Run it again after `pkg> app update BriareusGUI`.

`briareus` opens the window on a fresh design, and `briareus design.briar` opens a saved
session. The window takes about 20 seconds to open. A shortcut shows a splash screen
while the window loads, whereas a terminal shows nothing until the window appears. A
shortcut writes its output to `%LOCALAPPDATA%\Briareus\briareus.log` on Windows and to
`~/Library/Logs/Briareus/` on macOS.

## Open the window from Julia

```julia
pkg> add BriareusGUI

julia> using BriareusGUI   # in a session started with `julia -t auto`

julia> sess = briareus()   # returns the session when the window closes
```

## Development

From the repository root, develop the Briareus checkout into the BriareusGUI
environment:

```
julia --project=BriareusGUI -e 'using Pkg; Pkg.develop(path=".")'
git checkout BriareusGUI/Project.toml          # drop the [sources] entry develop wrote
julia --project=BriareusGUI -t auto -e 'using Pkg; Pkg.test()'
julia --project=dev/window -e 'using Pkg; Pkg.instantiate()'
julia --project=dev/window -t auto -e 'using BriareusGUI; briareus()'   # the window
julia -e 'using Pkg; Pkg.Apps.develop(path="BriareusGUI")'   # `briareus` without the window
```

On the main branch, the window is a package extension, `BriareusGUIQtExt`
(`ext/BriareusGUIQtExt.jl`), which Julia loads together with GLMakie, QML, and QMLMakie.
The package, the controllers, and the windowless commands such as `briareus talis` load
without these packages. The `dev/window` environment contains the checkout and the three
window packages, and the test environment lists them as test dependencies. `briareus()`
loads the extension on its first call. `BriareusGUI.window_module()` returns the
extension module, which contains the canvases and the functions that script an open
window.

A `briareus` command installed from the checkout runs the windowless commands but cannot
open the window, because an app environment does not install weak dependencies. Release
0.4 in the registry lists the window packages as regular dependencies, so the
installation steps above apply to it unchanged.

`Project.toml` has no `[sources]` entry for Briareus and must not get one. An app
installed from the registry copies its `Project.toml` into the app environment and
resolves relative `[sources]` paths against the installed tree, dropping only the paths
that do not exist there. From `~/.julia/packages/BriareusGUI/<slug>/`, the path `..`
exists, because it is the package folder, which has no `Project.toml`. It would therefore
remain the source for Briareus, and the install would fail to resolve.

CI checks that the entry is absent. The manifest keeps the developed Briareus, but Pkg
writes the entry again whenever it rewrites `Project.toml` (`add`, `rm`, or `update` in
this environment). To keep the entry out, run `git checkout BriareusGUI/Project.toml`
after such a change, or check `git diff` before committing it.

The tests drive every controller without a window and render the canvases offscreen. The
first test group runs with only the package loaded and ends with a check that no window
package was loaded. The second group loads the extension and needs a GL context, so wrap
the tests in `xvfb-run` on a headless Linux machine. The Qt window test runs in a
separate process when `BRIAREUSGUI_QT_TESTS=true` is set on a machine with a display. Its
file, `test/qt_window.jl`, also runs by itself, and setting `BRIAREUSGUI_SHOTS` keeps its
window images.

`BRIAREUSGUI_NO_WORKLOAD=true` skips the precompile workload for faster rebuilds during
development. `test/test_app.jl` checks the command. `test/test_window_app.jl` checks the
shortcuts, the shortcut script (in temporary folders), and the splash screen. `julia
dev/gui_screenshots.jl` regenerates the documentation screenshots.

To shorten the time to the first window, the extension workload builds the window shell
and its item models, because the QML Qt application exists during precompilation. The
workload has no GL context, so precompiled signatures cover the first-frame rendering
path for the window's screen type. `julia dev/gui_first_frame.jl` records these
signatures into `src/qt/first_frame.jl`, and the workload replays them. Rerun the
recorder after updating GLMakie, QMLMakie, or Makie, or after changing what the canvases
plot.

Each recording replaces the list and omits signatures whose names change from one build
to the next, namely numbered anonymous closures and GUI closures
(`dev/gui_first_frame_filter.jl`). With `JULIA_DEBUG=BriareusGUIQtExt`, precompilation
logs how many signatures compiled and how many failed to resolve. Together, the workload
and the recorded signatures cut the time to the first frame by more than half. Most of
the remaining time goes to loading the package images, with GLMakie and QML taking about
equal shares, and to the QML `__init__`.

The window packages load after the app's `@main` starts, and loading them takes most of
the time to the first window. The splash screen therefore comes from the shortcut script
(`src/qt/shortcut.jl`), which starts Qt's `qml` tool on `src/qt/splash.qml` and then
starts the app. The app closes the splash screen through a status file once its window
appears.

The package follows the HammerheadGUI architecture. All state and logic live in the
framework-free `Controllers` submodule, which depends on Briareus and Observables and is
testable without a GL context. `Controllers.scene_layers` returns the 3D scene as data:
named layers of triangles, segments, points, and colors, each with a revision that
increases when the layer is rebuilt. The picking functions (`pick_scene` and the
functions it calls) cast rays into the target BVH.

`Controllers.scene_bounds` returns the bounding spheres of the target and of all scene
layers, from which a 3D view sets its home view and clip planes. `plot_data` returns the
content of each 2D plot, and `plot_payload` converts that content to a JSON object for a
consumer that draws the plot. `export_plot` writes a plot to a CSV file or an SVG drawing,
and every view of a plot exports through this function. The placement triad moves the
part that the user interface names (`triad_target`), and the selection only determines
which part can take a triad (`triad_subject`).

The canvases and the Qt layer below belong to the window extension. The Makie canvases
(`src/canvas/`) create every plot up front and afterward update only their inputs, and
the 3D canvas draws its plots from the scene layers. The 3D view sets its camera matrices
from a `CadCamera`, which takes its gestures from the mouse and keyboard events of the
scene. GLMakie windows (or offscreen renders) and the Qt window cannot share a process.

The presenter (`src/presenter/`) defines the window's state and commands without a
window toolkit, so it loads with the package. A `Presenter` stores the displayed
properties in a dictionary and the table rows in vectors, and it reports each change to
its consumer. The `br_*` functions in `COMMANDS` edit the session through the presenter
that `with_presenter` or `use_presenter!` sets for the calling task. Camera and overlay
requests reach the consumer's 3D view through `view_command!`.

The session server (`src/server/`) is a presenter consumer that loads without the window
packages. `briareus serve [design]` starts it on 127.0.0.1, at a port that the operating
system assigns, and prints one JSON line with the port and a random token. Every request
must carry the token. A client opens the WebSocket at `/session` and first receives a
`state` message with every property, the rows of every model, and each scene layer's
revision. After each tick with changes, the server sends a `changes` message that groups
the changed properties and row models by dirty domain.

A client calls a `br_*` command by name, for example `{"id": 1, "call": "br_select",
"args": ["part:hohlraum"]}`. The server sends the resulting changes before the reply, and
each request is one undo step. The `plot`, `pick`, `camera`, `bounds`, and `shutdown`
methods serve the plot payloads, pick along a ray, and store the client's camera. Camera
commands such as *Fit all* reach the clients as `view` messages. `GET /layer/<name>`
returns a scene layer as one binary buffer of little-endian `Float32` and `Int32` arrays
behind a JSON header, with the layer's revision as the `ETag`.

`BriareusGUI.write_typescript_protocol()` writes `frontend/src/protocol.ts`, which
declares the row types, the property keys, the command signatures, and the message
shapes. Regenerate the file after changing the presenter's rows, properties, or commands.
`test/test_server.jl` fails while the file differs from the generated source, and it
drives the scenario of the Qt window test through a WebSocket client.

The browser frontend in `frontend/` (React, TypeScript, and Three.js, built with Vite) is
a client of the session server. It needs Node.js 22 or later:

```bash
cd BriareusGUI/frontend
npm install
npm run dev [-- design.briar]   # starts a session server and prints the page address
npm run build                   # checks the types and writes dist/
npm test                        # unit tests, without a server
npm run test:server             # the client against a session server
npm run window                  # the desktop window on the development server
npm run window:build            # writes src-tauri/target/release/briareus-window
npm run unused                  # lists presenter commands and properties that no page uses
```

`npm run dev` and `npm run test:server` start the server with Julia from this checkout.
Set the environment variable `BRIAREUS_SERVE` to a built `briareus` executable to start
that executable instead. Both scripts start the server with `--exit-on-eof` and hold the
other end of its standard input, so the server stops when the script ends for any reason.
The page reads the server's `port` and `token` from its query parameters. `src/session/`
holds the protocol client, the state store, and the layer decoder. `src/viewport/` holds
the camera, which matches `src/canvas/cad_camera.jl`, and the Three.js scene, which draws
the server's scene layers and holds no scene content.

`src-tauri/` holds the desktop window, a Tauri v2 application that shows the same page in
the system's webview. The two `window` commands need a Rust toolchain, and on Windows the
WebView2 runtime. The window's shell process starts `briareus serve --exit-on-eof` in the
same way as `npm run dev`, reads the line with the port and the token, and passes both to
the page. A design file on the window's command line opens in that session. The shell
keeps the server's standard input open, so the server stops when the window closes and
also when the shell process ends for any other reason.

`src/host.ts` separates the page from the program around it. In a browser, the page keeps
the pane layout in local storage and offers a picture of the 3D view as a download. In
the desktop window, the shell stores the layout in the application's configuration
directory and saves a picture through a native file dialog. A command that reads or
writes a file or a directory opens a native dialog in the desktop window. In a browser,
the page asks for the path as text, because a browser gives a page no file paths. Help ▸
Documentation opens the documentation in the default browser; the desktop shell opens
only web and file addresses. The shell also restores the
window's size. It restores the position only while that position lies on an attached
monitor, and the operating system places the window otherwise.

`src/shell/` arranges the panes with Dockview. The 3D view occupies the central group,
and the model tree, the properties, and the results sit in edge groups at the left,
right, and bottom. Ctrl+B, Ctrl+I, and Ctrl+J collapse or open those panes, and
Shift+Space collapses every open pane and opens the same panes again. The layout is view
state: the browser's local storage keeps it, and a session file never contains it. A
stored layout that lacks one of the fixed panels is discarded in favor of the default.

The menu bar above the panes holds the commands that act on the whole session: File
(sessions, new targets, imports, and exports), Edit, Insert, Target, Beams, View,
Compute, Tools, and Help. `appMenu.ts` defines the menus as data from the session's
properties, so a menu always shows the current state when it opens. The menu bar also
handles Ctrl+O, Ctrl+S, Ctrl+Shift+S, Ctrl+Z, Ctrl+Y, Delete, Ctrl+R, Ctrl+K, and F1. Ctrl+Z,
Ctrl+Y, and Delete edit the text in a text box instead. The retune and the CAD
preparation open as floating panels, and a session whose CAD files changed on disk asks
whether to read the new files or keep the saved copies.

Ctrl+K opens the command palette (`CommandPalette.tsx`), a search box over every enabled
menu line, every model tree row (including the rows of collapsed nodes, from
`br_palette_rows`), the view from each beam's port, and the view from each diagnostic. A
query matches when the letters of each word occur in order, and `palette.ts` ranks the
matches at word starts and in runs of letters first. Enter runs the highlighted line: a
menu line runs its command, and a tree row is selected and fitted in the 3D view.

`src/panels/` holds the panes. The model tree draws the presenter's rows with a display
box, a color swatch, and the 1ω, 2ω, and 3ω dots of each beam row. The search box passes
its text to `br_tree_filter`, and the presenter then lists the rows that contain every
word, with their ancestors, including rows under a collapsed node. Dragging a part onto
the target row or onto an assembly row moves the selected parts there with
`br_move_into_assembly`. A right click on a tree row or on a part in the 3D view opens
the same menu, which `nodeMenu.ts` builds from the node's `br_node_menu` flags. A right
click on the empty view opens the view's menu.

`src/results/` holds the results panes, which sit beside the beam table in the bottom
group: Drive, Time, Diagnostics, Optimization, Clearance, Sweep, and TaLIS. Each pane
shows the tables from its analysis's latest result, and its buttons open the matching
plot tab or export a CSV file. The Time pane loads a pulse table or a published pulse
shape and runs the drive history and the irradiance checks. The Diagnostics pane selects
the instruments that the next history records, with a configuration for each, and lists
the directories that hold diagnostic definitions with the problems found in them. A click on
a recorded image opens it in the Diagnostics plot tab. A command that starts an analysis sets the presenter's `resultsRequest`, and the
shell then opens the bottom group and activates that analysis's pane. A click on a sweep
step selects it, and a double click applies it. A click on a TaLIS check selects that
check for the 1ω slice and the daylight and grazing views.

`src/inspector/` holds the Properties pane. `Inspector.tsx` selects one page for the
selected node: the target, a part, a piece, a window, an assembly, a frame, a beam row,
or an analysis. Each page groups its fields into collapsible sections, and the browser's
local storage keeps which sections are closed. A field row places the label beside the
control and moves the control below the label when the pane is too narrow for both, so
the pane shows every field whole at its 320 px minimum width. The ⓘ button beside a
section title or a label opens that topic in the Help panel.

`src/help/` draws the Help panel from the Qt window's entries in
`src/qml/common/help.js`, which Vite loads as a module. `entries.ts` replaces the entries
for controls that differ in this frontend, such as the triad and the time bar.

`src/timebar/` holds the time bar, which appears under the panes once a drive history
exists. The bar switches the 3D view between the static drive and the history, steps and
plays through the history, and shows the total laser power as a curve under the slider.
The slider places each step at its time, because the steps are not evenly spaced.

The bracket keys step back and forward, and the time field accepts a time in ns through
`br_time_at`. Each change calls `br_time_step`, and the server's one `changes` message
then updates the 3D coloring, the time charts' cursor, and the diagnostics together.
While a reply is pending, the bar keeps only the newest requested step and sends it when
the reply arrives, so a slow step builds no queue.

`src/plots/` contains the eight plot panes. The *+ Plot* button beside the 3D View tab
lists the plots, and each plot opens as a tab in the 3D view's tab group, so opening a
plot never replaces the 3D view. A plot tab docks and splits like any other pane. A
command that switches the drive view to the flux map or the x-ray image opens the
corresponding tab.

Plotly draws the flux map, the x-ray image, the time charts, the diagnostics, and the
placement sweep. `figures.ts` converts each plot payload to Plotly traces and a layout.
`usePlot.ts` requests a payload again whenever one of the plot's dirty domains changes, so
an open plot updates during a time scrub and after an edit. Clicking a time chart moves
the time cursor, and clicking the sweep chart selects the nearest step.

The 1ω slice, the keep-out map, and the port map are SVG drawings. The server publishes
their geometry and formatted labels as presenter properties, and `drawings.ts` converts
that data to pixel coordinates. Clicking a mark on the port map toggles that port or quad
in the hypothetical outage. A table under the map scores the picked units together
against every criterion of the scan, with the criterion that sets the outage's tier in
bold.

Every plot pane has the same bar (`PlotChrome.tsx`). The File menu saves the plot as a
PNG or SVG image, copies the image, and exports the plot data through `br_export_plot`.
The View menu lists the plot's options, such as a logarithmic scale, a locked color
range, and *Reset zoom*. *Pop out* moves the plot to a separate window that connects to
the same session and updates with it, and *Dock back* returns the plot to the main
window with its view state. In the desktop window, the shell saves each plot window's
bounds and reopens the plot windows at the next start. A window whose saved title bar
lies on no attached monitor, for example after a second monitor is detached, reopens at
the center of the primary monitor.

The placement triad is a mode of the 3D view. The G key, the node menu's *Move with
triad* line, or the button in a part's Placement section starts the mode for one part,
and Esc or *Done* ends it. `viewport/triad.ts` holds the handle geometry and the drag
arithmetic as pure functions, and `triadGizmo.ts` draws the handles in a second scene
after a depth clear, so neither the target nor a beam volume hides them.

A drag is smooth by default. Shift snaps a move to the *Move along* step and a turn to
15°, and Ctrl+Shift snaps to a tenth of that step and to 1°. During a drag, `br_triad_preview` returns the
rigid motion of each moved component and the status text without editing the design, and
the view draws the moved components as a translucent copy. Releasing the handle commits
one edit with `br_triad_move`. A click on a handle without a drag opens a box for an
exact amount, which the server parses.

The view bar at the top of the 3D view fits the view, toggles the cutaway, selects the
target coloring, and saves the view as a PNG image. Its *Look from* menu lists the
selected beam, a port at typed angles, and each diagnostic that has a line of sight. Its
*Beams* menu sets the beam style, the drawn length, the beam coloring, and the 1ω
contour. For a view along a beam or a line of sight, the server's `view` message carries
the view direction, the center, and the fit radius, because the client holds no beam
data.

The view cube turns with the camera. A click on the middle of a face selects that
standard view, a click near an edge or a corner of a face selects the view toward that
edge or corner, and the arrows turn the view by a quarter turn. A view change from a
command runs as a short animated turn.

When the coloring layer carries a scale, the view shows the colormap with the scale
texts that the server formats. The scale's menu locks the range, sets it from typed
limits, and switches to a logarithmic scale (`br_color_limits` and `br_color_log`), and
the layer's `log` field selects the mapping from values to colors. While the pointer
rests on the view, the client sends a `pick` request with the `describe` option, and the
readout at the bottom left shows the returned text: the component and its value, the
1ω verdict, or the beam and its port.

The session server builds the scene layers with `clip = false`, so the body and the
highlight arrive as whole triangles, and the `cut` layer describes the removed sector or
half-space. The materials of those objects discard the fragments in that region
(`src/viewport/cut.ts`). A change of the cut therefore updates the shader uniforms and
the cut's edge segments without new body geometry. The Qt window builds its layers with
`clip = true`, where the body holds the exactly clipped pieces.

The cutaway menu sets the sector's width, facing, axis, and range, and the section
plane's offset and normal. A plane cut also shows an arrow along the plane's normal, and
a drag along that arrow moves the plane. During the drag the shader follows the pointer,
and `br_cut_offset` then updates the cut's edge segments.

*Cut settings…*, in the cutaway menu and in the View menu, opens a floating panel with
every cut setting. The panel adds sliders for the sector's azimuth and width, the plane's
offset, and the rotation about a line of sight. It also accepts the plane's normal as
port angles θ and φ and the plane's point as coordinates. Under *Line of sight*, the
panel cuts with the plane that contains the line from the chamber center or from the
selected component toward a direction, which a beam port can supply. A slider sends only
its newest value while the server handles the previous one.

The 3D view needs depth precision from sub-millimeter target features to beams drawn to
the 5 m chamber radius. `preferredDepthMode` selects a reversed floating-point depth
buffer where the browser has the `EXT_clip_control` extension, and a logarithmic depth
buffer elsewhere. The `depth` query parameter (`reversed`, `logarithmic`, or `linear`)
overrides that selection, and `await window.briareus.benchmark()` in the browser console
measures the frame time of the current scene.

The files in `src/qt/` are the presenter's Qt consumer. The window shell copies each
change into one QML property map and the item models for the QML pages (`src/qml/`), and
it registers the commands as QML functions. Background jobs run on worker threads and
pass their observable updates to a queue that the 16 ms window tick applies on the GUI
thread. Long core calls report progress and
accept cancellation through callbacks that run on the job's task. `optimize_pointing`
calls one per objective evaluation, and `clearance` calls one per batch of beams.
`talis_check` takes no callback, so its Cancel discards the result instead.
