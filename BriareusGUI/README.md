# BriareusGUI.jl

**BriareusGUI** provides the Briareus window for [Briareus.jl](https://github.com/stillyslalom/Briareus.jl) laser-pointing
and view-factor radiation design. In one window, build a hohlraum or backlighter target,
point the beams, and inspect the laser deposition and the x-ray drive. The window also
optimizes the pointing, checks beam clearance from the hardware and from the TaLIS
target-configuration rules, and imports and exports VisRad pointing, beam-summary, and
workspace files. It runs as a desktop application or as a page in a web browser.

![The Briareus window](https://raw.githubusercontent.com/stillyslalom/Briareus.jl/main/docs/src/assets/gui/overview.png)

The [Desktop application](https://stillyslalom.github.io/Briareus.jl/dev/gui/) page of
the documentation describes the window, a first session, and every pane.

## Install the desktop application

The desktop application contains a compiled Briareus and needs no Julia installation.
Download the build of the latest release for the platform:

- Windows x64: [briareus-windows-x64-setup.exe](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-windows-x64-setup.exe)
- macOS on Apple silicon: [briareus-macos-arm64.dmg](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-macos-arm64.dmg)
- Linux x64, without an installer: [briareus-linux-x64.tar.gz](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-linux-x64.tar.gz)

On Windows, run the installer. On macOS, open the disk image and drag Briareus.app into
the Applications folder. On Linux, unpack the archive and run `Briareus/bin/briareus`,
which serves the window in the default browser. A release without a code signature
triggers a warning from Windows SmartScreen or macOS Gatekeeper on the first launch,
which the system's dialogs allow past. The
[releases page](https://github.com/stillyslalom/Briareus.jl/releases) lists earlier
builds.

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

`briareus` starts a session server, opens the window in the default browser, and stops
when the last browser tab closes or at Ctrl+C. `briareus design.briar` opens a saved
session, `--port n` sets the port, and `--no-browser` prints the address without opening
a browser. The registered package contains no window page, so the window needs a page
folder named by `BRIAREUS_PAGE` or a development checkout, which serves `frontend/dist`.
Without a page, a bare `briareus` reports the missing page. The
commands without a window (`talis`, `review-1w`, `roe`, `diff`, `optimize`, and `run`) need no
page, and `briareus --help` lists them.

## Open the window from Julia

`briareus()` needs a built window page, as the command does: run it in a development
checkout, or set `BRIAREUS_PAGE`.

```julia
pkg> add BriareusGUI

julia> using BriareusGUI   # in a session started with `julia -t auto`

julia> s = briareus()      # returns the SessionServer immediately

julia> close(s)            # stops the server; page_url(s) gives the page address
```

## Development

From the repository root, develop the Briareus checkout into the BriareusGUI
environment, run the tests, and build the window page:

```
julia --project=BriareusGUI -e 'using Pkg; Pkg.develop(path=".")'
git checkout BriareusGUI/Project.toml          # drop the [sources] entry develop wrote
julia --project=BriareusGUI -t 8 -e 'using Pkg; Pkg.test()'
cd BriareusGUI/frontend && npm ci && npm run build
julia -e 'using Pkg; Pkg.Apps.develop(path="BriareusGUI")'   # `briareus` from the checkout
```

A `briareus` command installed from the checkout serves the page in `frontend/dist`, so
run `npm run build` again after changing the frontend. `npm run dev` serves the page from
source instead, with a session server from this checkout (see the frontend section
below).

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

The Julia tests drive the controllers, presenter, and session server without a window or
a graphics context. `test/test_app.jl` checks the `briareus` command and the
commands without a window. `test/test_server.jl` drives a window scenario through a
WebSocket client. `test/test_boundary.jl` runs last and checks that the package calls no
private Briareus name outside `Briareus.GUIAPI` and that no graphics package was loaded.
`BRIAREUSGUI_NO_WORKLOAD=true` skips the precompile workload for faster rebuilds during
development.

### Controllers and presenter

The package follows the HammerheadGUI architecture. All state and logic live in the
framework-free `Controllers` submodule, which depends on Briareus and Observables.
`Controllers.scene_layers` returns the 3D scene as data: named layers of triangles,
segments, points, and colors, each with a revision that increases when the layer is
rebuilt. The picking functions (`pick_scene` and the functions it calls) cast rays into
the target BVH, and `pick_text` describes a pick in one line for the readout under the
pointer.

`Controllers.scene_bounds` returns the bounding spheres of the target and of all scene
layers, from which a 3D view sets its home view and clip planes. `plot_data` returns the
content of each 2D plot, and `plot_payload` converts that content to a JSON object for a
consumer that draws the plot. `export_plot` writes a plot to a CSV file or an SVG drawing,
and every view of a plot exports through this function. The placement triad moves the
part that the user interface names (`triad_target`), and the selection only determines
which part can take a triad (`triad_subject`).

The presenter (`src/presenter/`) defines the window's state and commands without a
window toolkit. A `Presenter` stores the displayed properties in a dictionary and the
table rows in vectors, and it reports each change to its consumer. The `br_*` functions
in `COMMANDS` edit the session through the presenter that `with_presenter` or
`use_presenter!` sets for the calling task. Camera and overlay requests reach the
consumer's 3D view through `view_command!`.

Background jobs run on worker threads and pass their observable updates to a queue that
the presenter's tick applies. Long core calls report progress and accept cancellation
through callbacks that run on the job's task. `optimize_pointing` calls one per objective
evaluation, and `clearance` calls one per batch of beams. `talis_check` takes no
callback, so its Cancel discards the result instead.

### Session server

The session server (`src/server/`) is the presenter's consumer. `briareus serve [design]`
starts it on 127.0.0.1, at a port that the operating system assigns, and prints one JSON
line with the port and a random token. Every request must carry the token. With
`--exit-on-eof`, the server stops when its standard input ends. The server runs the
presenter's tick 60 times a second, and a bare `briareus` or `briareus()` also serves the
built window page.

A client opens the WebSocket at `/session` and first receives a `state` message with
every property, the rows of every model, and each scene layer's revision. After each tick
with changes, the server sends a `changes` message that groups the changed properties and
row models by dirty domain. A client calls a `br_*` command by name, for example
`{"id": 1, "call": "br_select", "args": ["part:hohlraum"]}`. The server sends the
resulting changes before the reply, and each request is one undo step.

The `plot`, `pick`, `camera`, `bounds`, and `shutdown` methods serve the plot payloads,
pick along a ray, and store the client's camera. Camera commands such as *Fit all* reach
the clients as `view` messages. `GET /layer/<name>` returns a scene layer as a single
binary buffer of little-endian `Float32` and `Int32` arrays behind a JSON header, with the
layer's revision as the `ETag`.

`BriareusGUI.write_typescript_protocol()` writes `frontend/src/protocol.ts`, which
declares the row types, property keys, command signatures, and message shapes. Regenerate the file after changing the presenter's rows, properties, or commands.
`test/test_server.jl` fails while the file differs from the generated source.

### Frontend

The window page in `frontend/` (React, TypeScript, Three.js, Dockview, and Plotly, built
with Vite) is a client of the session server. It needs Node.js 22 or later:

```bash
cd BriareusGUI/frontend
npm ci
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
The page receives the server's `port` and `token` as query parameters. `src/session/`
contains the protocol client, state store, and layer decoder. `src/viewport/` contains
the camera and the Three.js scene, which draws the server's scene layers and defines no
scene content.

`src-tauri/` contains the desktop window, a Tauri v2 application that shows the same page in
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
the page prompts for the path as text, because a browser gives a page no file paths.
Help ▸ Documentation opens the documentation in the default browser, and the desktop
shell opens only web and file addresses.

The shell also restores the window's size. It restores the position only while that
position lies on an attached monitor, and the operating system places the window
otherwise.

`src/shell/` arranges the panes with Dockview. The 3D view occupies the central group,
and the model tree, properties, and results panes occupy edge groups at the left,
right, and bottom. Ctrl+B, Ctrl+I, and Ctrl+J collapse or open those panes, and
Shift+Space collapses every open pane and opens the same panes again. The layout is view
state: the host stores it, and a session file never contains it. A stored layout that
lacks one of the fixed panels is discarded in favor of the default.

The menu bar above the panes contains the commands that act on the whole session: File
(sessions, new targets, imports, and exports), Edit, Insert, Target, Beams, View,
Compute, Tools, and Help. `appMenu.ts` defines the menus as data from the session's
properties, so a menu always shows the current state when it opens. The menu bar also
handles Ctrl+O, Ctrl+S, Ctrl+Shift+S, Ctrl+Z, Ctrl+Y, Delete, Ctrl+R, Ctrl+K, and F1.
Ctrl+Z, Ctrl+Y, and Delete edit the text in a text box instead. The retune, CAD
preparation, coordinate transform, and cut settings open as floating panels. A
session whose CAD files changed on disk opens a dialog that loads the new files or retains
the saved copies.

Ctrl+K opens the command palette (`CommandPalette.tsx`), a search box over every enabled
menu line, every model tree row (including the rows of collapsed nodes, from
`br_palette_rows`), the view from each beam's port, and the view from each diagnostic. A
query matches when the letters of each word occur in order, and `palette.ts` ranks the
matches at word starts and in runs of letters first. Enter runs the highlighted line: a
menu line runs its command, and a tree row is selected and fitted in the 3D view.

`src/panels/` contains the model tree and the beam table. The model tree draws the
presenter's rows with a display box and a color swatch, and it adds the 1ω, 2ω, and 3ω
dots to each beam row. The search box passes its text to `br_tree_filter`, and the presenter then
lists the rows that contain every word, with their ancestors, including rows under a
collapsed node. Dragging a part onto the target row or onto an assembly row moves the
selected parts there with `br_move_into_assembly`. A right click on a tree row or on a
part in the 3D view opens the same menu, which `nodeMenu.ts` builds from the node's
`br_node_menu` flags, and a right click on the empty view opens the view's menu.

`src/results/` contains the results panes, which share the bottom group with the beam
table: Drive, Time, Diagnostics, Optimization, Clearance, Sweep, and TaLIS. Each pane
shows the tables from its analysis's latest result, and its buttons open the matching
plot tab or export a CSV file. The Time pane loads a pulse table or a published pulse
shape and runs the drive history and the irradiance checks. The Diagnostics pane selects
the instruments that the next history records, with a configuration for each, and lists
the directories that contain diagnostic definitions, with any problems found in them.

A click on a recorded image opens it in the Diagnostics plot tab. A command that starts
an analysis can set the presenter's `resultsRequest`, and the shell then opens the bottom
group and activates that analysis's pane. A click on a sweep step selects it, and a
double click applies it. A click on a TaLIS check selects that check for the 1ω slice and
the daylight and grazing views.

`src/inspector/` contains the Properties pane. `Inspector.tsx` selects one page for the
selected node, which can be the target or a part, piece, window, assembly, frame, beam
row, or analysis. Each page groups its fields into collapsible sections, and the
browser's local storage records the closed sections. A field row places the label beside the
control and moves the control below the label when the pane is too narrow for both, so
the pane shows every field whole at its 320 px minimum width. The ⓘ button beside a
section title or a label opens that topic in the Help window.

`src/help/` contains the Help topics and the page that shows them. `topics.ts` defines
every topic by page, with a one-line `tip` for the hover and a Markdown `text` for the
page. Help opens in a separate window (`host.openHelpWindow`), and the main window sends
each later topic to that window over a `BroadcastChannel`. When no window can open, the
same page opens as a floating panel in the main window. The presenter's `request_help`
opens Help at a topic key, and `help.test.ts` checks that every topic that the page names
exists.

`src/timebar/` contains the time bar, which appears under the panes once a drive history
exists. The bar switches the 3D view between the static drive and the history, steps and
plays through the history, and shows the total laser power as a curve under the slider.
The slider places each step at its time, because the steps are not evenly spaced.

The bracket keys step back and forward, and the time field accepts a time in ns through
`br_time_at`. Each change calls `br_time_step`, and the server's one `changes` message
then updates the 3D coloring, time-chart cursor, and diagnostics together.
While a reply is pending, the bar keeps only the newest requested step and sends it when
the reply arrives, so a slow step builds no queue.

`src/plots/` contains the eight plot panes, which `catalog.ts` lists. The *+ Plot* button
beside the 3D View tab lists the plots, and each plot opens as a tab in the 3D view's tab
group, so opening a plot never replaces the 3D view. A plot tab docks and splits like any
other pane. A command that switches the drive view to the flux map or the x-ray image
opens the corresponding tab.

Plotly draws the flux map, x-ray image, time charts, diagnostics, and placement sweep. `figures.ts` converts each plot payload to Plotly traces and a layout.
`usePlot.ts` requests a payload again whenever one of the plot's dirty domains changes, so
an open plot updates during a time scrub and after an edit. Clicking a time chart moves
the time cursor, and clicking the sweep chart selects the nearest step.

The 1ω slice, keep-out map, and port map are SVG drawings. The server publishes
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
window with its view state.

In the desktop window, the shell saves each plot window's bounds and reopens the plot
windows at the next start. A window whose saved title bar lies on no attached monitor,
for example after a second monitor is detached, reopens at the center of the primary
monitor.

The placement triad is a mode of the 3D view. Pressing G, choosing *Move with
triad* in the node menu, or clicking the button in a part's Placement section starts the
mode for one part, and Esc or *Done* ends it. `viewport/triad.ts` defines the handle geometry and the drag
arithmetic as pure functions, and `triadGizmo.ts` draws the handles in a second scene
after a depth clear, so neither the target nor a beam volume hides them.

A drag is smooth by default. Shift snaps a move to the *Move along* step and a turn to
15°, and Ctrl+Shift snaps to a tenth of that step and to 1°. During a drag,
`br_triad_preview` returns the rigid motion of each moved component and the status text
without editing the design, and the view draws the moved components as a translucent
copy. Releasing the handle commits one edit with `br_triad_move`. A click on a handle
without a drag opens a box for an exact amount, which the server parses.

The heads-up bar at the top of the 3D view fits the view, toggles the cutaway, selects
the target coloring, and saves the view as a PNG image. Its *Look from* menu lists the
selected beam, a port at typed angles, and each diagnostic that has a line of sight. Its
*Beams* menu sets the beam style, drawn length, beam coloring, and 1ω contour. For a view
along a beam or a line of sight, the server's `view` message carries the view direction,
center, and fit radius, because the client has no beam data.

The view cube turns with the camera. A click on the middle of a face selects that
standard view, a click near an edge or a corner of a face selects the view toward that
edge or corner, and the arrows turn the view by a quarter turn. A view change from a
command runs as a short animated turn.

When the coloring layer carries a scale, the view shows the colormap with the scale
texts that the server formats. The scale's menu locks the range, sets it from typed
limits, and switches to a logarithmic scale (`br_color_limits` and `br_color_log`), and
the layer's `log` field selects the mapping from values to colors. While the pointer
rests on the view, the client sends a `pick` request with the `describe` option, and the
readout at the bottom left shows the returned text. The text gives a component with its
value, a beam with its port, or the 1ω verdict.

The session server builds the scene layers with `clip = false`, so the body and the
highlight arrive as whole triangles, and the `cut` layer describes the removed sector or
half-space. The materials of those objects discard the fragments in that region
(`src/viewport/cut.ts`). A change of the cut therefore updates the shader uniforms and
the cut's edge segments without new body geometry.

The cutaway menu sets the sector's width, facing, axis, and range, and the section
plane's offset and normal. A plane cut also shows an arrow along the plane's normal, and
a drag along that arrow moves the plane. During the drag the shader tracks the pointer,
and `br_cut_offset` then updates the cut's edge segments.

*Cut settings…*, in the cutaway menu and in the View menu, opens a floating panel with
every cut setting. The panel adds sliders for sector azimuth and width, plane offset, and
rotation about a line of sight. It also accepts the plane's normal as
port angles θ and φ and the plane's point as coordinates. Under *Line of sight*, the
panel cuts with the plane that contains the line from the chamber center or from the
selected component toward a direction, which a beam port can supply. A slider sends only
its newest value while the server handles the previous one.

The 3D view needs depth precision from sub-millimeter target features to beams drawn to
the 5 m chamber radius, so it draws with a logarithmic depth buffer. A reversed depth
buffer draws overlapping beam volumes faster, but the canvas depth buffer has 24-bit
fixed-point values, which leave it too coarse away from the near plane: the far side of a
thin wall then shows through the near side (`preferredDepthMode`). The `depth` query
parameter (`reversed`, `logarithmic`, or `linear`) overrides the mode, and
`await window.briareus.benchmark()` in the browser console measures the frame time of
the current scene.

### Packaging

The release workflow builds the desktop installers and the compiled `briareus` backend
that they contain from the scripts in `dev/release/`, and `dev/release/README.md`
describes the build.
