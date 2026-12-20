# Desktop application

The Briareus window, provided by the BriareusGUI package, brings the library's design loop
on screen in the manner of a CAD tool. Build or import a target and point the beams, and
the window updates the laser deposition, x-ray drive, and capsule drive symmetry after
every edit. The same window optimizes the pointing, checks beam clearance from the target
hardware and from the NIF TaLIS target-configuration rules, and solves the drive through
a pulse.

The window serves target designers who iterate on a design interactively, and anyone who
needs the library's results without writing a script. Every action in the window calls
the same functions that the scripts and tutorials use. The layout follows a CAD tool:
every command is reachable at any time, and each analysis reports when its result is out
of date.

The window is a web page that a Julia session server drives. The desktop application
shows the page in a native window and starts the server itself. The `briareus` command
starts the same server and opens the page in a web browser, so the window looks and
behaves the same way in both.

![The Briareus window shows the NIF hohlraum starter after a pointing optimization, cut away and colored by the incident x-ray flux, with the NIF quads drawn as rays colored by cone. The menu bar is at the top, the model tree is in the left pane, the drive properties are in the right pane, and the Drive results tab with the capsule modes and laser power accounting is in the bottom pane. The heads-up bar runs along the top of the 3D view, with the view cube in a corner and the color scale beside the target.](assets/gui/overview.png)

## Install

### Desktop application

The desktop application contains a compiled Briareus and needs no Julia installation.
Download the build of the latest release for the platform:

- Windows x64: [briareus-windows-x64-setup.exe](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-windows-x64-setup.exe)
- macOS on Apple silicon: [briareus-macos-arm64.dmg](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-macos-arm64.dmg)
- Linux x64, without an installer: [briareus-linux-x64.tar.gz](https://github.com/stillyslalom/Briareus.jl/releases/latest/download/briareus-linux-x64.tar.gz)

On Windows, run the installer. On macOS, open the disk image and drag Briareus.app into
the Applications folder. On Linux, unpack the archive and run `Briareus/bin/briareus`,
which serves the window in the default browser. The
[releases page](https://github.com/stillyslalom/Briareus.jl/releases) lists earlier
builds.

A release without a code signature triggers a warning from Windows SmartScreen or macOS
Gatekeeper on the first launch. On Windows, choose *More info* and then *Run anyway*. On
macOS, allow the application under System Settings ▸ Privacy & Security, and then open it
again.

The application opens the window on a fresh design. It starts its session server in the
background and stops the server when the window closes. A design file given on the
application's command line opens in the window. File ▸ Open session (Ctrl+O) opens any
other saved session.

### The `briareus` command

The `briareus` command runs the windowless commands described below from a terminal.
With a built window page, it also serves the window in a browser. It needs Julia 1.12.7
or later and no further Julia knowledge.

1. Install Julia through juliaup. On Windows, run `winget install --id 9NJNWW8PVKMN -e`
   (Julia from the Microsoft Store). On macOS or Linux, run
   `curl -fsSL https://install.julialang.org | sh`. Open a new terminal afterward.
2. Install and compile the app, which takes about ten minutes once:

   ```
   julia -e "using Pkg; Pkg.Apps.add(\"BriareusGUI\")"
   ```

   Alternatively, enter `pkg> app add BriareusGUI` in the package mode of the Julia
   prompt (`]`).
3. Put Julia's app folder on the `PATH`. The install issues a warning when the folder is
   missing. On Windows, run the following in PowerShell:

   ```powershell
   $p = [Environment]::GetEnvironmentVariable("Path", "User")
   [Environment]::SetEnvironmentVariable("Path", "$p;$HOME\.julia\bin", "User")
   ```

   On macOS (zsh), run `echo 'export PATH="$HOME/.julia/bin:$PATH"' >> ~/.zprofile`. On
   Linux (bash), append the same line to `~/.bashrc`. Open a new terminal afterward.

A bare `briareus` starts the session server, opens the window in the default browser, and
shows the page address in the terminal. `briareus design.briar` opens a saved session in
the window. `--port n` sets the server port, and `--no-browser` leaves the browser closed,
so that the address can be opened in any browser. The command stops when the last browser tab of the window closes, or at Ctrl+C.
It runs Julia on all threads (`--threads=auto`), and the first start after an update
compiles for a few minutes.

The registered package contains no window page. A bare `briareus` serves the page in the
folder that the environment variable `BRIAREUS_PAGE` names, or `BriareusGUI/frontend/dist`
in a development checkout after `npm run build`. The desktop application and the Linux
archive contain the page. Without a page, a bare `briareus` reports that the page is
missing, and the commands without a window still run.

`pkg> app update BriareusGUI` updates the app, and `pkg> app rm BriareusGUI` removes it.

### Commands without a window

The command also runs without a window. Each command takes a design, either a saved
session or a VisRad workspace (`.vrw`), and writes files that open without Briareus:

```
briareus talis design.vrw --out talis.csv --json       # the TaLIS checks; exit code 2 when a check fails
briareus review-1w design.briar --out review/          # the 1ω review: HTML, CSV, one SVG slice per tight pair
briareus roe design.briar --out roe/ --json            # the beam rules of engagement: HTML, CSV, Markdown, port map
briareus diff reference.briar design.briar --out diff/ # what changed: parts, beams, TaLIS margins, physics
briareus optimize design.briar --out opt/ --json       # the saved optimization: optimized session, SST pointing
briareus run script.jl args...                         # a script with Briareus and the controllers loaded
```

The `review-1w` command takes `--threshold`, the margin in mm below which the report draws
a passing pair (default 1.0). File ▸ Export 1ω review report writes the same packet from
the window, with the *Tight below* margin of the TaLIS page as the threshold. The packet
contains an HTML page and a CSV table, plus one SVG slice across the 1ω beamlet for each
tight pair.

The checks run with the settings saved in the design, through `Briareus.talis_check`,
`Briareus.omega1_review`, and `Briareus.roe_scan`, so a script that calls those functions
obtains the same numbers. The `roe` command scans the design's drive scenario against the
criteria that `Briareus.roe_default_criteria` selects from the observed part and the
foils. The sheet lists these criteria, and the scan also applies to a design without a
hohlraum. The thresholds are engineering defaults, so pass the experiment's criteria to
`roe_scan` from a script when preparing a shot sheet.

The `optimize` command runs the Optimization page's optimization with the objective, free
fields, bounds, and keep-outs saved in the design. It applies the optimum and writes the
optimized session (`optimized.briar`) and its pointing as a VisRad SST file. For a design
imported from a workspace, it also writes a copy of the workspace with the optimized
beams. When the optimization cannot run, the command reports the same reason as the
Optimization page.

The `diff` command compares a design with a reference through `Briareus.design_diff`. It
matches parts and beams by name, checks each design with the TaLIS settings saved in it,
and lists the newly failing rows first. In the window, File ▸ Compare with design loads a
saved design or a VisRad workspace as the reference and overlays it on the 3D view.
Parts that moved, changed, or disappeared appear as purple ghosts at their reference
positions, and a purple line runs from the reference aim to the current aim of each beam
that moved.

The status line counts the changes and the TaLIS rows that newly fail, are fixed, are
worse, or are better. File ▸ Clear design comparison removes the overlay. File ▸ Export
Julia script writes the design as a script for `briareus run`. The script contains the
session state as a literal, followed by the target, enabled beams, TaLIS check, and
drive as values that a sweep or optimization can change and evaluate again.
All of these commands load the same package as the window, and loading takes most of
their run time.

### From Julia

The window opens from any Julia session that finds a built window page, such as a session
in a development checkout or one with `BRIAREUS_PAGE` set. Start Julia with several
threads (`julia -t auto`), so that background jobs leave the window responsive:

```julia
pkg> add BriareusGUI

julia> using BriareusGUI

julia> s = briareus()                  # or briareus(DesignSession(resolution = :fine))

julia> page_url(s)                     # the address, to open in another browser

julia> close(s)                        # stops the session server
```

`briareus` starts a session server, opens the window in the default browser, and returns
the `SessionServer` immediately. `briareus(sess)` serves an existing `DesignSession`, and
the keyword `browser = false` leaves the browser closed. The function needs a built
window page, as the command does, and throws an `ArgumentError` without one. While the
server runs, the session's background jobs deliver their results to the server, so edit
the session through the window, or through the server's presenter (`s.presenter`) while
holding `s.lock`.

### From a development checkout

BriareusGUI lives in the `BriareusGUI/` directory of the Briareus repository, and the
window page lives in `BriareusGUI/frontend/`. Building the page needs Node.js 22 or later:

```
git clone https://github.com/stillyslalom/Briareus.jl
cd Briareus.jl/BriareusGUI/frontend
npm ci
npm run build      # checks the types and writes dist/, the page that briareus serves
npm run dev        # starts a session server from this checkout and prints the page address
npm run window     # the desktop window on the development server
```

`npm run dev` serves the page from source, so an edit to the frontend shows on a reload.
`npm run window` opens the same page in the desktop window and needs a Rust toolchain. To
install the `briareus` command from the checkout, run
`julia -e "using Pkg; Pkg.Apps.develop(path=\"Briareus.jl/BriareusGUI\")"`. That command
serves the page in `frontend/dist` once `npm run build` has written it. The
[BriareusGUI README](https://github.com/stillyslalom/Briareus.jl/tree/main/BriareusGUI)
describes the development Julia environment, tests, and frontend layout.

## A first session

The steps below design the drive for a NIF hohlraum from the *Hohlraum with capsule*
starter. Each step names the menu entries it uses, and [The window](@ref) describes the
panes.

1. **Open the starter.** A new window opens on the *Hohlraum with capsule* starter, which
   holds a hohlraum part and a capsule sphere, with the 48 NIF quads at illustrative
   example cone aims (`nif_quads`). The model tree lists the hohlraum part with its
   pieces (wall, caps, and entrance holes) beneath it, then the capsule, the beams by cone
   and quad, and the analyses.
2. **Inspect the target.** Select the hohlraum part in the tree to show its dimensions and
   wall material in Properties, and select *Target* to show the mesh. Target ▸ Mesh sets
   the element sizes. The mesh presets come from a work-precision study on the NIF
   hohlraum (`examples/mesh_convergence.jl`). They give the capsule P2/P0 and P4/P0 to
   about 0.5 (coarse), 0.1 (standard), and 0.02 (fine, converged) percentage points.
3. **Set the beams.** Select a cone, which is a beam group, in the tree to show its aim,
   defocus, and power. These values apply to all quads in the cone. Edit a quad or a
   single beam the same way, or use the *Beams* tab of the bottom pane, which lists all of
   them. *Beams ▾* ▸ *Volumes* in the heads-up bar of the 3D view, or View ▸ Beams ▸
   Volumes, draws the 5% contour of each beam along its f-cone, cut where it meets the
   target, so a beam that clips an entrance-hole lip or the capsule stands out.
4. **Compute the drive.** Choose Compute ▸ Drive (Ctrl+R), or color the target by a
   drive field such as *Color ▾* ▸ *Incident x-ray flux* in the heads-up bar. Either
   action computes the view factors on a worker thread, which takes seconds on the
   standard mesh. After that, every beam edit re-evaluates the drive immediately, because
   the view factors depend only on the target and the beam ports.
5. **Check P2/P0.** The *Drive* tab lists the capsule mode amplitudes ε₁…ε₄, the Legendre
   ratios ``P_l/P_0``, and the laser power accounting in the format of
   [`report`](@ref). The accounting gives the power absorbed in the wall, on the outer
   faces of the caps, and on the capsule. It groups the parts below 0.1% of the delivered
   power on one line and also lists the light that misses the target. For a foil, the tab
   lists the spot statistics instead. *Flux map* in the Drive tab, or *+ Plot* ▸
   *Flux Map* beside the 3D View tab, opens the capsule flux map as a plot tab.

   The delivered power above the accounting includes the unconverted 1ω and 2ω light,
   so it can exceed the 3ω total of the beam table, and the caption lists both. Notes
   above the tables point out a likely setup error, each with its remedy, and the model
   tree marks the Drive row for attention. The notes cover the following cases:

   - no part with the *Observed* role, in which case the tab lists the mean flux over all
     surfaces
   - an observed surface that receives no x-ray flux
   - an observed surface that receives less than 10% of the walls' mean incident flux,
     which usually means that an opaque part, such as a capsule tent modeled as a solid,
     lies between it and the walls. The note lists the parts that intercept the most rays
     from the surface toward the walls.
   - more than 20% of the delivered power absorbed on outside faces, which do not
     radiate, or by parts without a role
   - more than 20% of the delivered power missing every surface

   The Drive tab also shows the model that the last build computed, one statement per
   line: the element and beam counts, the cavity, the parts excluded from the drive, and
   the balance of the view factors.

   On the starter at equal power per quad, which is an inner-cone fraction of 1/3, P2/P0
   starts near −15%. A static solve without cross-beam energy transfer or hohlraum
   dynamics is not balanced at a fielded cone fraction. The static P2/P0 for the N221204
   benchmark at 5.5 ns is −28%, and the shot is balanced by wavelength-detuned transfer,
   wall motion, the gold bubble, and closing entrance holes.
6. **Optimize.** Compute ▸ Optimization shows the Optimization page in Properties, which
   sets the following:

   - The free parameters are the aim, defocus, and power per cone, quad, or beam, each
     within ± bounds.
   - The objective is one of the axisymmetric ``P_l`` modes, the all-m 3D modes
     (optionally with the drive level held), the RMS nonuniformity of a flat observed
     face ([`face_flux_objective`](@ref)) for a halfraum package or an opacity sample, or
     the nonuniformity of a foil spot. The face objective is measured relative to its
     starting value, so a weight of 1 balances it against the penalties on any face.
   - The keep-outs penalize beam envelopes that reach the capsule or the entrance-hole
     rims.

   *Optimize* starts [`optimize_pointing`](@ref) in the background, with a progress
   display and a *Cancel* button. The *Optimization* tab then compares the modes, the
   clipped power, and the capsule clearance before and after the run. It also lists every
   parameter against its bounds and marks each parameter that sits at a bound. *Apply
   result* on the page, or *Apply to the beam table* in the tab, writes the optimized
   pointing to the beam table, and the model tree marks the result out of date once the
   beam table changes.

   ![The Optimization tab after a run on the four cone aims, with z within ±2 mm and r within ±1 mm and the capsule and entrance-hole keep-outs on. The tab shows the modes before and after and the parameters against their bounds, and the Flux Map plot tab, docked beside the 3D view, shows the capsule θ–φ flux map of the applied result.](assets/gui/optimize.png)

7. **Check clearance.** Compute ▸ Clearance shows the Clearance page, whose *Check
   clearance* computes the worst-case beam-to-hardware clearance over pointing,
   positioning, and focus errors. Compute ▸ TaLIS shows the TaLIS page, whose *Run TaLIS
   checks* checks the NIF target-configuration rules on the NIF beams. Both checks run in
   the background and color the beams by their worst status. The tree marks a result out
   of date when the beams or the target change afterward.

   ![The TaLIS rules checked on every NIF quad of the starter hohlraum. The TaLIS tab shows the rule-tolerance note, per-rule summary, and notes on the left and every check with its margin on the right, and the beams in the 3D view are colored by their worst status. The 3ω incidence rule applies the 70° limit to the beam axis. A quad that passes on its axis is a review item when the steepest ray in its f/7.9 cone, 3.6° steeper, exceeds the limit, as for the 23.5° quads on the wall. VisRad's report measures incidence on that ray. The other review items are 3ω clearance at the entrance-hole edges.](assets/gui/talis.png)

8. **Save.** File ▸ Save session (Ctrl+S) writes the whole design, from the target to
   the analysis and view settings, to a `.briar` file. The file is a zip archive that
   contains the design as TOML and a copy of every CAD file the design loads (STL parts
   and VisRad workspaces), so it opens on another computer. File ▸ Save session as
   (Ctrl+Shift+S) writes the design to a new file. File ▸ Save session without CAD files
   writes only the TOML (`.briar.toml`), which refers to CAD files by path, for CAD that
   should not travel with the design. File ▸ Open session (Ctrl+O), or
   `briareus design.briar`, opens either form and computes the results again on load.

   An opened design loads the CAD copies saved with it. When a source file has changed on
   disk since the save, a dialog offers to reload the changed files or keep the saved
   copies. Afterward, *Relink…* in the part properties points the part at another file,
   and *Reload from file* loads it again from the source. Briareus loads session files
   in the current format only. It rejects a file in another format version with an error
   that names the version found and the version supported, and it does not convert
   earlier formats.

   A session also contains the definition of each diagnostic it records, including CSV
   files (see the Diagnostics tab below), and its histories use those definitions
   wherever the session is opened. When a saved definition differs from the definition
   with the same id in the diagnostic directories, its chip shows a `*` mark. The chip's
   tooltip names the differing keys, and the chip's menu switches to the definition in
   the directories. After a save, the status line names the definitions that come from
   outside the built-ins or are not public, which the file then stores.

   Edit ▸ Undo (Ctrl+Z) and Redo (Ctrl+Y) step through every edit to the saved state in
   a single history. The history covers design edits, whether typed, chosen from a menu,
   loaded from a file, or applied from an optimization. It also covers loaded pulses and
   view changes: display modes, the cutaway, the beam drawing, hidden beams, frame axes,
   and the beam table's row grouping. An undo therefore reverts the last action, and a
   part's view state follows the undo of its rename. Camera moves, selection changes, and
   diagnostics added for a drive history are not undo steps, and undoing a view change
   leaves the target unchanged. The Edit menu names the step that Undo or Redo applies,
   such as *Undo change to the beams*, and the status line reports the kind of step that
   Undo or Redo reverted, such as "Undid a change to the beams" or "Undid a view change
   (beam table rows)".

   A session also saves the 3D view as it was left, so the session reopens the same way.
   The saved state includes the camera pose and projection, whether the flux map or the
   x-ray image was shown (with the image's camera), and the chart that the Time Charts
   tab shows. The pane layout is not part of a session.

Two further steps reuse the drive's view factors without computing them again. Compute ▸
X-ray image from current view renders an x-ray image of the target, and the *Time* tab
solves the drive through a pulse.

![An x-ray image of the hohlraum seen through its top entrance hole, 20° off the axis, in the X-Ray Image plot tab, docked beside the 3D view with the beams drawn as volumes.](assets/gui/xray.png)

![The Time Charts plot tab after a drive history on the N221204 pulse shape. Its Drive chart plots the capsule radiation temperature, a synthetic Dante 1, and a₂/a₀ and a₄/a₀ against time. The 3D view beside it is colored by the history step at peak temperature, and the time bar under the panes shows that step on the total-power curve.](assets/gui/time_history.png)

To design a backlighter, start from File ▸ New target ▸ OMEGA ▸ Backlighter foil, which
loads the OMEGA backlighter beams. The *Backlighter foil* starter consists of a foil part
with the foil role, 6 mm from TCC and facing it, and an absorbing sphere at TCC that
represents the main target. The drive then reports the mean and peak intensity of the
foil spot, its nonuniformity, and the fraction of the power inside the spot. The
optimization offers the foil-uniformity objective.

![A backlighter foil 6 mm from the target chamber center with the OMEGA backlighter beams, colored by the absorbed laser intensity. The 3D view faces the front of the foil, the Flux Map plot tab beside it shows the foil face, and the spot statistics are in the Drive tab.](assets/gui/backlighter.png)

## The window

### Panes and menus

The window has a menu bar at the top, a status line at the bottom, and four pane groups
between them. The 3D view fills the center. The model tree occupies the left pane,
Properties the right pane, and the beam table and the results tabs the bottom pane, which
starts collapsed. The chevron at the right of an edge pane's tabs collapses the pane to a
strip or opens it again.

Every pane is a tab that docks and splits: drag a tab onto another group, or onto the
edge of a group to split it. The window keeps the pane layout between visits, in the
browser's storage for a browser and in the application's configuration directory for the
desktop application. A session file never contains the layout, and View ▸ Reset layout
restores the default arrangement without changing the session. Coordinate transform,
Retune to reference drive, and Cut settings open as floating panels that move, resize,
and dock like any other pane. Prepare CAD target opens as a tab beside Properties, so
that it does not cover the 3D view. While a design has CAD mesh parts and none of its
parts has a role, as after an import, Properties shows a Prepare CAD target button on the
target's page and on each CAD part. Help opens in a separate window.

The menu bar holds the commands that act on the whole session: File (sessions, new
targets, imports, and exports), Edit, Insert, Target, Beams, View, Compute, Tools, and
Help. A menu shows the current state of the session when it opens, so its check marks
and disabled lines always match the design.

The status line reports the outcome of the last command, in red for an error. A click on
the line opens the *Messages* list, which shows the session's recent status lines in
full, newest first, with errors marked. While a calculation runs in the
background, the 3D view has an orange frame, and the status line lists each running
calculation with its progress and elapsed time. *Cancel* beside a calculation stops it,
and Compute ▸ Cancel running analyses stops all of them. A canceled drive build finishes
on its worker, and the window discards its result.

Ctrl+K, or View ▸ Command palette, opens the command palette. The palette is a search box
over every enabled menu line, every model tree row (including the rows under collapsed
nodes), the view from each beam's port, and the view along each diagnostic line of
sight. It also lists the view from each manipulator port, such as *Look from DIM 90-78*,
and *Look from another port…*, which opens the list of every diagnostic port. A query matches when the letters of each word occur in order, and matches at word
starts rank first. Menu lines also match common physics terms: *intensity* finds the
absorbed-laser coloring, and *Tr* or *P2* finds Compute ▸ Drive. Enter runs the
highlighted line: a menu line runs its command, and a tree row is selected and fitted in
the 3D view.

The keyboard shortcuts act everywhere in the window, except that Ctrl+Z, Ctrl+Y, Delete,
and Shift+Space edit the text while a text box has the keyboard. Help ▸ Mouse and keys
lists them with the mouse bindings.

| Keys | Action |
|---|---|
| Ctrl+K | Command palette |
| Ctrl+O, Ctrl+S, Ctrl+Shift+S | Open, save, and save the session as |
| Ctrl+Z, Ctrl+Y | Undo and redo |
| Delete | Remove the selected parts, assemblies, frames, and windows |
| Esc | Clear the selection, or leave the placement triad |
| Ctrl+R | Compute the drive |
| G | Move the selected part with the placement triad |
| [ and ] | Step the drive history back and forward |
| Ctrl+B, Ctrl+I, Ctrl+J | Collapse or open the left, right, and bottom panes |
| Shift+Space | Collapse every open pane, or open them again |
| F1 | Help |

### Model tree

The left pane lists the target's parts, each with a box in its color in the 3D view,
so the tree also serves as the color key. A hohlraum part lists its pieces beneath it
(wall, caps, entrance holes, and diagnostic windows), followed by the capsule and the
other parts. The tree also lists the frames, the beams by group, quad, and beam, and the
analyses (drive, optimization, clearance, placement sweep, and TaLIS) with their state.
The search box above the tree lists the rows that contain every word of the query, with
their ancestors, including rows under collapsed nodes. Expanding a matching row lists its
children, such as the quads of a matching group.

A part row shows the part's role beside its name, such as *observed*, *wall*, or *foil*,
and *observed, fitted sphere* for a CAD capsule that the calculations replace with a
fitted sphere. When the parts of an assembly share a long name prefix, such as a drawing
number, the tree replaces the prefix with an ellipsis. The row's tooltip and Properties
show the full name.

Select a node to select it in the 3D view and show it in Properties. Ctrl+click adds
components or beams to the selection, and Shift+click adds a range. Properties then
edits the selected items together, and the 3D view highlights them together. Esc clears
the selection, and a double click fits the view to it. A right click on a row opens a
menu with only the commands that apply to that row, and the same menu opens on a right
click on the node in the 3D view.

*Remove* deletes all selected parts, assemblies, frames, and windows as a single undoable
edit (`Controllers.remove_nodes!`). Removing an assembly also removes its contents.
Anything placed in a removed frame, such as a capsule in the frame of its hohlraum, stays
where it is and moves into the nearest remaining frame above. Beams aimed in a removed
frame keep their aim points, and removing every part leaves an empty target. Drag a part
onto an assembly row to move the selected parts into that assembly, or onto the target
row to return them to the top level.

Participation in the calculations and drawing are separate settings. Each beam row shows
a 2 × 3 matrix of dots. The top row shows whether the 1ω (red), 2ω (green), and 3ω
(blue) light of the row's beams takes part in the calculations, and the bottom row shows
whether that light is drawn. A filled dot means on, a ring means off, and a pale dot means
on for some of the beams. A click toggles the dot for the row's beams, and the *Light*
section of the beam properties shows the same matrix as check boxes. *Show only these
beams* in the right-click menu of a group, quad, or beam draws that row's beams and hides
the others as a single undoable edit, and *Show all beams* on the Beams row draws every
beam again. The selection highlight draws only beams that are drawn.

3ω participation switches a beam on or off, and only beams that are on enter the drive,
the clearance check, and the optimization. Hide a beam to reveal the surface it
illuminates, or draw only its unconverted light to keep the beam out of the way. Neither
choice changes any result. The 1ω and 2ω calculation dots become active only after the
Drive page sets a power ratio for that color (see the Drive tab below).

For NIF quads and beams, the window draws the unconverted 1ω and 2ω light as
`unconverted_deposition` deposits it. For each beamlet, the drawing shows the
`nif_unconverted` footprint square at the 3ω best-focus plane, displaced toward the
beamlet's position in its quad, and the square beam converging to its focus. Outlines and
center lines are drawn as rays, and the converging beam as a volume. *Beams ▾* in the
heads-up bar, or View ▸ Beams, switches the drawn 1ω light from the nominal footprint to
the 10% contour used by the TaLIS rules, or to that contour grown by the default errors
and clearance ([`omega1_contour`](@ref)). This choice changes the drawing only.

![The beam matrix in the model tree. Each beam row shows 2 × 3 dots for 1ω, 2ω, and 3ω, with the top row for participation in the calculations and the bottom row for drawing. The Light section of the inner quad Q15T in Properties shows the same matrix as check boxes. With illustrative 1ω and 2ω power ratios of 5% each, the unconverted light of Q15T is drawn, with the outlines and center lines of each color as rays, while only its 3ω light takes part in the calculations. The rows for its group and for all beams show pale 1ω and 2ω drawing dots, because the light is drawn for one of their beams.](assets/gui/beam_matrix.png)

Each component has a box in its color that shows or hides it. The box fill shows the
display mode: solid for opaque, pale for semi-transparent, an outline for wireframe, and
empty when hidden. The context menu and Properties ▸ *Display* set the mode to opaque,
semi-transparent, wireframe, or invisible. A click in the 3D view selects through
semi-transparent and wireframe components to an opaque component behind them. The 3D
view draws the outline of the selection over the other parts: the edges that bound it
and the edges where its surface bends by more than 30°. A faint copy of the selected
surface is drawn over the other parts as well, which shows a smooth part without such
edges, such as a sphere. A small part behind others, such as a diagnostic window,
therefore remains visible when it is selected.
*Include in calculations* is a separate setting: a component left out is drawn as a gray
ghost and removed from the target, which becomes an open enclosure, and beams left out
are switched off. For a part, Properties ▸ *Role and inclusion* sets the laser and x-ray
drive and the clearance and TaLIS checks separately.

A click and the readout under the pointer pass through gray ghosts to the components in
the calculations. They select or describe a ghost only where no drawn component lies
under the pointer. A hidden component that the calculations use shows *hidden* in its
tree row, so a tree search for that word lists such components. View ▸ *Show all parts*
draws every hidden component opaque.

### Properties

The right pane edits the selection. When the geometry or a check rejects a value, the
page or the status line shows the reason. The pages group their fields into collapsible
sections, and tooltips give one-line hints. With nothing selected, the pane shows a
summary of the target and the beams. The analysis pages contain the settings and run
controls for the drive, optimization, clearance check, placement sweep, and TaLIS rules.

The part page orders its sections by use: Placement, Geometry, Dimensions, Material and
sidedness, Role and inclusion, Mesh, Display, and Source file. The read-only Geometry
section is measured on the built mesh in chamber coordinates. It gives the center and
size of the part's bounding box. For a part with an exact curved surface, it also gives
the surface's radius and center, a cylinder's axis and length, or a disk's normal. An
object imported from a VisRad workspace is placed in chamber coordinates with zero
position fields, so its location and size appear only in this section. The Source file
section contains the CAD file path with *Relink…* and *Reload from file*, and it is
collapsed until first opened. With several parts selected, the page shows the settings that every selected part
has. A setting whose value differs among the parts shows — or a partly filled check box,
and an edit to it applies to every selected part. For an imported mesh with the element
size 0, the Element size box shows the mesh's average element size in gray.

An ⓘ beside a page title, section heading, or control shows such a hint on hover and
opens its explanation in the Help window when clicked (Help ▸ Help, F1). Help is a
separate window, like a plot moved out of the main window, so it can stay open beside
the design or on another screen, and a later ⓘ click shows its topic in the same window.
The Help window lists the explanations by page, with a search field and the mouse and
key bindings. When the browser blocks the new window, Help opens as a floating panel in
the main window instead. Help ▸ Documentation opens this page.

![The Help topics at the page for the placement sweep, with the pages listed under a search field and the explanations behind the ⓘ marks beside them.](assets/gui/help.png)

#### Target page

The *Target* page sets the mesh, either by a preset (described in the first session
above) or by element sizes in mm for the walls and parts and for the capsule. A target
consists of parts. File ▸ New target starts from a ready-made target, listed under the
facility it is a mock-up for, and loads the beams of that facility. Imported beams are
kept.

The NIF starters are *Hohlraum with capsule*, *Frustraum with capsule* (a hohlraum part
with a frustraum profile), *Halfraum pair with shock tube*, and *Opacity halfraum*. In the
halfraum pair, two halfraums face each other across a cylinder package whose end faces
close them, and the top face is observed. The opacity halfraum has an observed sample
foil in its open end. The OMEGA starter is *Backlighter foil*, and *Empty* has no parts.
All starter dimensions are illustrative mock-ups.

The Insert menu, and the *Insert* section of the Target page, add spheres, disks,
washers, rectangles, cylinders, cones, bare hohlraum parts, and STL meshes, placed at
TCC. Insert also adds diagnostic windows in the wall of the selected hohlraum part,
assemblies of the selected parts, and frames. From a script, `insert_starter!` adds the
parts of a starter to an existing design.

#### Hohlraum parts

A hohlraum part is a cylindrical hohlraum ([`hohlraum`](@ref)) along the z axis of the
part, made of pieces named after the part (`hohlraum_wall`, `hohlraum_cap_top`, …). Its
properties are the length, radius, entrance-hole radius (the bottom hole radius may
differ), wall albedo and conversion, the closing entrance holes, and the windows. Each end
is an entrance hole, either closed by its cap or open. An open end has neither cap nor
hole, as in a halfraum, and whatever is placed there may or may not close it.

The cavity of each hohlraum part consists of the part pieces and the elements of other
parts inside it that face into it, such as a capsule or a package face that closes an
open end. Its view factors are balanced separately when under 1% of its rays leave it,
and elements in no cavity keep their raw view factors. The wall and caps have the *Wall*
role, which supplies the wall temperature for the drive history. The clearance and TaLIS
checks treat the caps, which form the entrance-hole edges, as hardware.

To give a piece another role, use its row in the model tree, either through its
properties or the right-click menu. A cap can be *Observed*, which gives it a face map and
flux statistics and removes it from the walls of its cavity. A wall section or a cap can
take the role *None*, and a closed window can take the role *Wall*. The entrance holes,
their lips, and open windows are apertures and take no role.

Each end has a frame (`hohlraum.leh_top`, `hohlraum.leh_bottom`) with its origin at the
center of the end and its z axis pointing out of the hohlraum, so one placement or aim
mirrors between the two ends. Each window has a frame at its center on the wall
(`hohlraum.window_1`). The *Profile* of the part is a cylinder, a frustraum, or sections.
A frustraum is two cones meeting at the waist, set by the waist radius and the radius of
each end ([`frustraum_profile`](@ref)).

Sections are a table of breaks, each a height and a wall radius, with the end breaks at
±length/2 ([`HohlraumProfile`](@ref)). The wall then consists of one piece per section
(`hohlraum_wall_1`, …), each with the *Wall* role. Windows go in cylindrical sections
only.

#### Wall windows

Insert ▸ *Diagnostic window*, or *Add window* in the hohlraum part properties, adds a
window ([`WallWindow`](@ref)) to the wall of a hohlraum part. A window has an azimuth, a
height, and a round or rectangular shape. The round shape is the default and has the
exact disk area. Each window is open or closed, with a separate albedo and conversion
efficiency, and the properties reject overlapping windows and windows that extend past
the end of the wall.

#### Parts and placement

Spheres, disks, washers, rectangles, cylinders, and cones can be placed anywhere, each
with a separate albedo, conversion, sidedness, aperture flag, and element size. They
model hardware such as shields, stalks, detector apertures, and second foils. Each part
is placed in a named frame ([`Frame`](@ref), resolved with [`resolve_frames`](@ref)),
which is the chamber frame, another part's frame, or a hohlraum part's end or window
frame. The frame of a part has its origin at the part center and its z axis along
the part axis, and on a foil, z is the front normal. A part moves and turns with its frame
when the part that defines the frame changes.

The position of a part is given in Cartesian, cylindrical, or spherical coordinates in
that frame ([`coords_of`](@ref)). Its orientation is given by the axis polar and azimuth
angles and a rotation, in VisRad's order ([`euler_rotation`](@ref)). Changing the frame
leaves the part where it is.

The *Move along* row steps the part by ± a distance along the x, y, or z axis of any
frame, one edit per click. The z axis of the part frame is the part axis. Parts placed in
the frame of the moved part, and beams aimed in that frame, move with it. *Sweep along
this axis…* sets up a placement sweep of the part along that axis (see the Sweep tab
below).

*Placement steps* then place the part relative to other frames, in order
([`PlacementStep`](@ref)). The available steps are coincidence with a point, lying on or
concentric with an axis, a distance from a point, facing a point, being parallel to an
axis, a roll from a direction, and relative offsets and rotations. The heading of each
step names what it fixes, and its buttons move the step earlier or later, remove it, or
sweep one of its parameters.

The page rejects a step that undoes an earlier one and names both steps
([`placement_report`](@ref)). The placement fields supply the degrees of freedom that no
step fixes. A new step starts with the part where it is, at the current point, distance,
and roll. The part tracks the frames that its steps refer to, just as it tracks the frame
it is placed in.

#### CAD parts

Insert ▸ Mesh from STL file creates a *mesh* part. The import scales the STL file to mm,
repairs its windings ([`orient_mesh`](@ref)), and remeshes its surface into elements of
the part element size ([`remesh_mesh`](@ref)). A multi-body ASCII STL of named solids
gives one part per solid. A *VisRad object* part is a component of an imported VisRad
workspace. A VisRad rectangle, sphere, cylinder, disk, or cylindrical hohlraum retains the
VisRad element grid unless the part is given an element size.

Target ▸ Prepare CAD target opens a panel beside Properties that guides the preparation
of a target fabrication export in three steps. A click on a part in any step selects
the part in the model tree and the 3D view.

1. *Orient and split* lists the CAD mesh parts, from STL files and from an imported
   VisRad workspace, with their facets. It also counts the connected pieces of each part
   ([`connected_pieces`](@ref)) and splits a part with several pieces into one part per
   piece, as members of an assembly named after the original part. A VisRad CAD object
   often contains several bodies, such as two halfraums and the package between them.
   Hardware that is in the clearance and TaLIS checks only is not split.
2. *Detect and assign* suggests roles from the geometry ([`cad_roles`](@ref)). It
   identifies the cavities with the parts that bound them, a closed and nearly spherical
   shell as the observed capsule, a sheet that an enabled beam aims at as a backlighter
   foil, and the rest as hardware. A capsule with a stalk or fill tube counts as a capsule
   when another part encloses it. Of nested closed shells, such as a capsule in a tent or
   holder, the innermost one is the capsule, and a thin shell around it, such as a tent,
   is a translucent film. Cavity detection searches from the target center and from the
   center of each enclosing part, so it finds each halfraum of a pair. It also searches
   from the center of a part that is open toward a package, such as a halfraum whose
   package closes it. A window or plug
   set flush into a cavity wall is suggested as a wall. A part that borders an entrance
   hole, such as an entrance-hole washer, is an LEH edge without a suggested role.
   Without enabled beams, every sheet is suggested as a foil.
3. *Preview fits* lists the cylinders, cones, spheres, and tori that the drive fits to
   each part with a role ([`curved_components`](@ref)), with the share of the part area
   left flat.

Step 2 lists one row per part, with the detected kind, a *Role* list preset to the
suggestion, and a check box. The row's tooltip gives the reason for the suggestion. A
click on a row selects the part in the model tree and the 3D view. The check box is
checked only for an unambiguous suggestion: the only capsule of the target, a wall or
flush window of the cavity around target chamber center, a sheet with a beam aim point on
it, or a film without the *Translucent film* setting. Choosing a role in a row checks the
row. *Assign checked roles* assigns the
role in each checked row as a single undoable edit, fits a sphere to a CAD capsule, and
applies the *Translucent film* setting to each checked film. When several rows are set to
*Observed*, the command skips those rows, applies the others, and lists the skipped parts
in the status line. The suggestions are heuristics, and each role can be changed afterward in
Properties.

#### Part roles

The *Role* of a part marks it for the analyses and leaves the part name unchanged. With
several parts selected, a role applies to every selected part as a single undoable edit,
and the list shows *mixed* while the parts have different roles. *Observed* is not
offered for several parts, since one part at a time has that role. The status line
names the new role, the part that lost the observed role, and the radius and center of a
sphere fitted to a CAD capsule.

- *Observed* marks the surface whose x-ray drive is analyzed, one part at a time. A sphere
  provides the capsule modes, θ–φ map, and keep-out that the drive and the optimization
  use. A flat face, such as a rectangle or disk for a package face or an opacity sample,
  gets a map of its incident flux, together with the mean, range, and RMS nonuniformity,
  but no capsule modes. A CAD capsule keeps its name and its place in the model tree.
  The calculations and the 3D view use the sphere fitted to it (`fit_sphere`), so a fill
  tube does not count, and the part returns to its CAD surface when it loses the role.
- *Backlighter foil* marks a flat part, cylinder, or mesh as a foil. The foil analyses use
  the foil side that absorbs more laser power, since a two-sided CAD foil can be lit from
  either side. For a CAD foil modeled as a thin slab, they use only the face toward the
  laser (`foil_layer`). The spot of a curved foil is centered on its surface
  (`foil_center`), and the map of a cylinder foil is unrolled into arc length and axial
  position. An observed capsule and a foil are reported together: the Drive tab lists the
  capsule modes and the foil spot, and *Foil map* opens the foil's map.
- *Wall* marks a re-emitting cavity surface. The surface enters the drive history's wall
  temperature, and the clearance and TaLIS checks treat it as a surface that intercepts
  the beams, as they treat a hohlraum part's wall. When a CAD part with this role bounds
  a cavity, such as a halfraum shell split from a CAD assembly, the Drive tab shows a
  wall temperature named after the part. The drive selects the free space around the
  part's center ([`Briareus.enclosure`](@ref)), and the cavity walls are the selected
  wall-part faces that see that center. The outer faces of a closed CAD solid therefore
  do not lower the temperature, and neither does a neighboring volume that the free
  space reaches through a narrow gap.
- *Translucent film* marks a thin film that a CAD file models as a solid, such as a
  capsule tent or an entrance-hole window. The beams and the x-rays pass through the
  part, so the drive and the checks exclude it, and *Include in laser and x-ray drive* is
  cleared for it, as is *Include in clearance and TaLIS checks*. Checking either box
  removes the film setting (see CAD workspaces and large targets below).

Two check boxes in the same section set the calculations that use the part
(`set_part_included!`). *Include in laser and x-ray drive* covers the laser deposition and
the x-ray drive, and *Include in clearance and TaLIS checks* covers the beam clearance
check and the TaLIS rules. A part in the checks only stays in the target, and the drive is
built without it, so beams and x-rays pass through it. A CAD part in the checks only is
built from the facets of its file and is not remeshed. A part in the drive only has no
role in either check. With both boxes cleared, the part is excluded from the target and
drawn as a gray ghost. A hohlraum part or a part with a role cannot be in the checks
without the drive. For such a part, set the role to *None* first, or clear the checks box
before the drive box. A rejected change is reported under the two boxes and in the
status line. A part edit that leaves a computed drive out of date, such as a flipped
radiating side or a new radius, reports the part and the new setting in the status line,
together with a note that the drive is out of date.

Any number of parts can be foils or walls. Choose the *active foil* with *Active foil* on
the Drive page, or with the check box in the part properties, which appears when there
are two or more foils. The drive and the optimization use the spot statistics, map, and
objective of the active foil, and the sweep checks its line of sight and captured power.
The clearance and TaLIS checks treat every foil as a surface that intercepts the beams. The
model tree marks every foil and, when there are several, the active one.

#### User frames

The Frames folder in the model tree contains user frames. These are named frames without
geometry, placed like parts by origin, axis angles, rotation, and placement steps, in any
frame. Insert ▸ *Child frame*, or *Add frame* on the folder page, places
one in the selected frame. Parts can be placed in a user frame, beams can aim in it, and
a sweep can step it, as with the frame of a part. When a frame is removed, everything
placed in it stays where it is.

A *port frame* has its origin at TCC and its z axis toward a port ([`port_frame`](@ref),
VisRad's diagnostic-port axis). Add one on the folder page for a port of the beam table or
for a NIF quad at the angles of [`port_angles`](@ref)`(:nif, quad)`. *Other port…* on that
page and Insert ▸ *Port frame…* open a searchable list of the beam ports and the
facility's diagnostic ports, and Enter adds the frame on the highlighted port. The status line gives the port's exact
angles. Only the frame's roll is editable. Tools ▸ *Coordinate transform* converts the coordinates of a point or direction
from one frame to another ([`transform_point`](@ref)), in Cartesian, cylindrical, or
spherical form, and *Create frame* makes a user frame at the result. The 3D view draws
the axes of the selected frame (x red, y green, z blue, with its name) and the axes of
the frames switched on in their page or menu.

#### Beam pages

The beam page edits the aim, defocus, power, and on/off state of the selected group,
quad, or beam, or of any Ctrl-selected set, and shows where the axis meets the target.
The aim is given relative to the ports (z, r, and a tangential offset), or as a common
aim point (x, y, z) in the *Aim frame* of the beams. The aim frame is the chamber frame, any user frame or part frame, or an
end or window frame of a hohlraum part. An end frame covers the entrance hole and cap,
and end and window frames are listed after their part. A field whose quads differ is
empty and shows *mixed*, as in the beam table, and an edit sets it on every selected
beam.

The beams keep their coordinates in the aim frame when it moves or turns, so an aim
0.3 mm off the center of a foil stays 0.3 mm off it. The coordinates also survive a
rename of the part or a change of its role. *Aim at the frame's center* points the beams
at the frame center, which for a part is its centroid. The OMEGA backlighter beams aim in
the frame of the active foil, and *Look along beam* views the target from the beam port.

Beams belong to groups. The group of a beam is its cone by
default, or any named set such as "backlighter". Move beams to a group with *Move* in
the *Group* section of the beam properties, or with *Move to group…* in the
right-click menu of the tree. A group is edited, switched, and optimized as a unit, and
its members keep their cone for the laser–plasma models.

A NIF quad held as a single beam splits into its four beams, each with a separate port and a
quarter of the power, so that the laser deposition is computed per beam. Split or merge
quads from the right-click menu of a row, from the *Quads* section of the beam
properties, or from the Beams menu. Each command applies to one quad, to the quads of a
group, or to every quad.
The quad remains the unit of pointing and power either way. Its row edits its beams
together, and the radial and tangential aim offsets are measured in the port azimuth of
the quad ([`GroupPointing`](@ref)'s `unit = :quad`).

The beams of a quad with equal values therefore share one aim point, which matches the
aim of the unsplit quad to under a micron. The mean of the four ports of a quad matches
the quad port to 0.004°. Measured in the azimuth of each beam instead, the aims of a
23.5° quad would lie 0.2 mm apart per mm of aim r. The cone and quad rows, the 192-beam
preset, and the per-cone or per-quad optimizer all keep one aim point per quad, so point
the beams of a quad apart only from their individual rows.

A click on one beam of a quad in the 3D view selects the quad while its row is collapsed
in the tree. A second click on a beam of the selected quad selects that beam. Rows of
whole quads give the power per quad (`Controllers.power_unit`), so a
split leaves the numbers in the beam table unchanged.

#### Beams page

The *Beams* page, which Beams ▸ Properties shows, selects NIF, OMEGA, OMEGA EP, or Other
under *Facility*, as Beams ▸ Facility does. The facility determines the beams, the
presets offered, the instruments that the Diagnostics tab lists, and the checks. The
TaLIS rules apply to NIF only. Loading the first preset of a facility replaces the preset
beams of another facility. While imported beams are loaded, the *Preset* list shows
*Imported beams* until a preset is chosen, and loading a preset replaces them as a single
undoable edit. OMEGA EP and Other have no built-in set, so selecting either
removes the preset beams of the previous facility, and a beam table must then be
imported.

Imported beams are kept when the facility changes. The NIF presets are quads or beams at
illustrative example cone aims. In the holes of a frustraum, the preset aims are derived
from those cone aims to keep the spot of each cone at the same fraction of the wall
height, where the hole allows. The OMEGA presets are the hohlraum and backlighter sets.
The page also switches every beam on or off, splits or merges every quad, sets how the
beams are drawn, and runs the outage scan (see Outage scan below).

### 3D view

The center pane draws the target and the beams and navigates like a CAD tool:

- The wheel zooms toward the point under the pointer.
- A left or middle drag orbits about the selection or the point under the pointer.
- A right drag, Shift+drag, or Ctrl+middle drag pans the view.
- A click selects a component or beam, and a double click fits the view to it.
- A right click opens the commands for the clicked node, or on empty space the view's
  menu with *Fit view* and the projection, orbit, and cutaway settings.

The near and far clipping planes follow the drawn scene and the eye, so no geometry is
clipped however close the view. The View menu contains *Fit all*, *Fit selection*, the
standard views, perspective or orthographic projection, turntable (z up) or free
rotation, and the cutaway, beam drawing, and target coloring. Switching turntable
rotation back on levels a view that free rotation has rolled. A view change from a
command runs as a short animated turn.

The heads-up bar along the top of the view contains the controls used most often. *Fit*
and *Fit selection* frame the target or the selection. *Fit*, the standard views, and
the views from a port frame the drawn parts of the target, so hidden parts and parts
outside the calculations do not shrink the view. A selected hidden part is highlighted
faintly, so that it does not cover the parts around it. *Look from ▾* lists views from the
selected beam's port, along each diagnostic line of sight, and from the facility's named
ports (see Named ports below). *Measure* starts the measure tool (see Measurements
below). *Cutaway* switches the cut on and off, and the ▾ beside it lists
the cut settings. *Beams ▾* sets the beam style, drawn length, beam coloring, and 1ω
contour, *Color ▾* sets the target coloring, and *Save image* saves the view as a PNG
image, as File ▸ Save view as image does.

The view cube turns with the camera. A click on the middle of a face looks straight at
that side of the target, and a click near an edge or a corner of a face looks at that
edge or corner. The arrows around the cube turn the view by a quarter turn, which
reaches the sides that a straight view hides. The buttons below the cube select the
isometric view, switch between the perspective and the orthographic projection, and
switch between turntable and free rotation.

When the target is colored by a field, the view shows the color scale with its limits.
The scale's menu locks the range, sets it from typed limits, returns to the range of the
drawn values, and switches between a linear and a logarithmic scale. While the pointer
rests on the view, a readout at the bottom left names what lies under it. The readout
gives a component with the value that colors it, the 1ω verdict of a facet in a 1ω color
mode, or a beam with its group and port angles. For a point on the target, the readout
ends with the point's chamber coordinates in millimeters from TCC, as in *Wall,
2.3e14 W/cm², at (1.204, −0.310, 3.050) mm*.

#### Diagnostic lines of sight

*Look from ▾* in the heads-up bar lists the facility instruments whose definitions give a
line of sight (`sight_line`), and the command palette lists the same views. Each
instrument appears once, because its configurations share the line of sight, and the
view uses the recorded configuration. A line of sight needs no channel data, so the list
includes an instrument whose response is not public, such as NIF Dante 2. The view
turns to look along the chosen line from the instrument.

The list also contains the fixed NIF instruments that are public by location only. The
x-ray instruments SPIDER, FFLEX, and EHXI appear with the others, and the *Nuclear
diagnostics* submenu lists the neutron imaging lines, the neutron time-of-flight lines,
MRS, GRH, and GCD. A nuclear line is useful for orientation: when one line reports an
asymmetry, the view shows the target as that detector faces it. No field of view is
public for these instruments, so the line of sight has no width. The view fits the whole
target, and the status line shows the direction and the parts that the line crosses on
the way to the instrument. The Diagnostics tab does not list these instruments,
because a drive history records nothing for them. The window selects the hardware
that enters the line-of-sight volume within the target positioning error and names it in
the status line, together with the observed parts. It also draws the outline of the
volume: the field of view at the center of the view and the generators toward the optic,
either a cone to the pinhole or a cylinder.

The diagnostic image (`sight_image`) is an orthographic image along the line of sight.
The window draws each pixel on the surface that its line of sight meets, so the image
covers the observed surfaces from every camera direction. Where the observed surfaces
span less than half of the field of view, the image covers only the region around them.
The image shows the drive field that colors the target, on the color scale of the
target, or otherwise the drive radiosity as a synthetic x-ray image. Without a drive, it
marks where the observed surface and the foils are visible, and the status line gives
that visible area as projected along the line of sight. A radiography line is drawn the
same way, so its image is the silhouette of the parts that it crosses. *Clear the
diagnostic overlay* in the *Look from ▾* menu removes the outline and the image.

#### Named ports

For NIF, *Look from ▾* lists the ports that carry a manipulator, labeled with the
manipulator and port: the diagnostic instrument manipulators (DIMs) at 0-0, 90-78, and
90-315, and the target and diagnostic manipulators (TANDMs) at 90-124 and 90-348
([`NIF_PORT_ROLES`](@ref); NIF User Guide, §5.3 and §5.4.3).

The guide's text and published diagnostic papers call the second TANDM port 90-124, while Table 5-1 lists no
90-124 and has P90-123 at φ 123.75°. Briareus treats the two names as one port
([`NIF_PORT_ALIASES`](@ref)). This identification is inferred from the angles and is not
stated in the guide: P90-123 is the only equatorial port in the table within 11° of
φ 124°, and the table's names truncate the azimuth where the text rounds it.

*Other port…* opens a searchable list of all 110 diagnostic ports in the User Guide's
Table 5-1 ([`NIF_DIAGNOSTIC_PORTS`](@ref)). Type part of a name or an angle to filter
the list, and press Enter to look from the highlighted port. Each entry shows the table
name with its label or kind and its angles, and typing either name of P90-123 finds it. A
facility without a diagnostic-port table, such as OMEGA, has no port section.

*A port by name or θ, φ…* accepts typed angles θ and φ separated by a comma, or a port
name. A diagnostic port name can be written as P90-78, 90-78, or 090-078, and 90-124
selects P90-123. A NIF quad or a beam port is given by its name, such as Q31B. The status
line gives the port name and its exact angles, for example *Looking from port P90-78
(θ 90°, φ 78.75°)*, so the view from P90-78 is at φ 78.75° and not at the 78° of the
name. For P90-123 it also gives the label, as in *Looking from port P90-123 (TANDM 90-124;
θ 90°, φ 123.75°)*. An unknown name leaves the view unchanged, and the status line lists
the accepted forms.

#### Placement triad

The placement triad moves a part, assembly, or user frame in the 3D view, along the axes
of its parent frame (Properties ▸ *Parent frame*). To show it, select the part
and press G, choose *Move with triad* in the right-click menu, or press *Move with triad*
in the heading of the Placement section. A selected piece or window moves its part.
Selecting a part does not show the triad. A bar over the view names the moved part, and
*Done* or Esc ends the mode.

Drag an arrow to move the part along that axis, or drag a square, one between each pair
of arrows, to move the part in that plane. Drag a ring to turn the part about that axis,
through the part origin. A drag follows the pointer. Hold Shift to snap a move to the
*Move along* step and a turn to 15°, and hold Ctrl with Shift to snap to a tenth of that
step and to 1°.

While dragging, a readout beside the pointer gives the amount, and the view draws the
moved components as a translucent copy. The release makes one edit (`nudge_part!` or
`turn_part!`, the same edits as the *Move along* buttons) that undoes as a unit, so the
placement stays parametric and the beams aimed in the moved frames follow. A click on a
handle without a drag opens a box for an exact amount, and *Apply* or Enter makes the
move.

#### Measurements

The measure tool measures the distance between two points in the 3D view. Press *Measure*
in the heads-up bar or choose View ▸ *Measure distance* to start it. While the tool is
active, a click places a point instead of selecting, and drags still orbit, pan, and zoom
the view. The first click sets the start, and a segment then follows the pointer with the
distance to the point under it. The second click fixes the measurement, and a third click
starts a new one. Esc or a second press of *Measure* ends the tool and clears the
measurement.

A fixed measurement shows the distance and its components, as in *3.000 mm (Δx 1.000,
Δy −2.000, Δz 2.000 mm)*, at the segment's midpoint and in the status line, so the
Messages list also contains it. A point snaps to the nearest feature within a few pixels
of the pointer: TCC, drawn beams' aim points, or shown parts' centers. The readout then
shows the feature's name. Hold Ctrl to place a point on the surface under the pointer without
snapping. A measurement is not an undo step and is not saved with the session. *Save
image* draws the distance label into the picture.

With exactly two parts selected, Properties shows a read-only *Between the two parts*
section. It lists the minimum distance between the parts' surfaces with the nearest point
on each part, the distance between the parts' bounding-box centers, and the angle between
the parts' axes when both parts have an exact surface with an axis or a
normal. The 3D view draws the minimum distance as a segment between the nearest points.
Parts that touch or intersect show *0 mm, the parts touch or intersect*. The distance
between two parts of several thousand triangles each takes a few milliseconds and is
computed on selection, and for larger parts *Measure* in the section computes it.

Both tools work on the drawn mesh. Curved surfaces are drawn as flat facets, so a picked
point or a nearest point can lie slightly inside an exact sphere, cylinder, or cone, by at
most the facet sag. The cut faces of a cutaway are not part of the mesh and cannot be
picked.

#### Cutaway

The cutaway is a pie slice or a section plane through the chosen components. *Cutaway* in
the heads-up bar, or View ▸ Cutaway, switches it on and off. The ▾ beside the button
lists the slice widths and facings, the section planes, the sector axis and range or the
plane offset and normal, the *Cut components* submenu, and *Cut settings…*. A slice has a center
azimuth and a width about the x, y, or z axis, optionally bounded along that axis. A
section plane removes the side its normal points to.

The plane normal is a preset (x, y, z, or toward the view), typed port angles θ and φ, or
a typed vector. The port angles follow the Briareus convention, with θ measured from +z
and φ from +x toward +y. The plane passes through a typed point, TCC by default, shifted
along the normal by an offset. *Flip* selects the other side of the same plane. A plane
cut also shows an arrow along its normal, and dragging the arrow moves the plane.

*Cut settings…*, in the cutaway menu and in the View menu, opens a floating panel with
every cut setting. The panel adds sliders for the sector azimuth and width, the plane
offset, and the rotation about a line of sight. Its *Components* section lists the
components with a check box each, which sets whether the cutaway cuts that component. A
plane can also come from the geometry:

- *Through* the selected component places the point at the component centroid and, for a
  flat component such as a window, foil, or disk, uses its mean normal.
- *Perpendicular to line of sight*, under *Line of sight*, points the normal toward a
  direction: a beam port picked from the list, a port name typed in *Port name* (or picked
  with *List…*), or typed θ, φ. A port name fills θ and φ with the port's exact angles.
- *Containing the line of sight* lays the plane along the line from TCC, or from the
  centroid of the selected component, toward that direction, turned about the line by the
  *Rotation* slider. At 0° the plane is vertical, and at 90° it contains the horizontal
  perpendicular to the line. This plane gives the section through a diagnostic window
  along its view, and the cut halves the window along the diagnostic line of sight.

The session saves the plane with its point and offset, and the line with its rotation. Cut
components are clipped exactly at the cut, without removing whole elements. The parts of
each element outside the removed region keep the color of their element, and the cut
edges are outlined.

![Display modes and a bounded sector cut on the starter hohlraum, colored by the incident x-ray flux. The top cap is drawn as a wireframe (its Display setting in Properties) and the bottom cap semi-transparent, and a 120° slice of the wall toward the view is removed between z = −3 mm and z = 3 mm, clipped exactly at the cut.](assets/gui/display_cut.png)

![A round diagnostic window 2 mm across in the wall at φ = 90°, z = 0, cut by the plane that contains its line of sight from the window centroid along θ = 90°, φ = 90°. At a rotation of 0° this is the vertical plane with normal −x, so the cut halves the window along the line. The drive, computed again with the window, deposits 4.47 TW (1.17%) of the 384 TW delivered on the window.](assets/gui/cut_plane.png)

![The Cut settings panel for that plane, with the normal θ = 90°, φ = 180° (the vector −1, 0, 0) through the window centroid at (0, 2.83, 0) mm, the offset slider, and, under Line of sight, the direction θ = 90°, φ = 90° whose line from the selected component the plane contains.](assets/gui/cut_settings.png)

#### Beam drawing and target coloring

Beams are drawn as rays or as volumes, or hidden, through *Beams ▾* in the heads-up bar,
View ▸ Beams, or the *Display* section of the Beams page. A ray runs along each beam axis
from the lens side to the surface it reaches, with the aim point marked. The drawn length
before the aim point is twice the target size by default, and the menu extends it as far
as the 5 m chamber radius.

A volume is the 5% contour of the spot at best focus, grown along the beam by the
aperture. The aperture is a circle for most beams and a square for a NIF beam or quad,
so a NIF volume has a square cross-section far from the target. Beams are colored by
group, by their worst clearance or TaLIS status in the colors of the tree, or by their
rules-of-engagement tier (see Outage scan below).

The target is colored by component, by absorbed laser intensity, by x-ray radiosity, or
by incident x-ray flux (W/cm²), through *Color ▾* in the heads-up bar, View ▸ Color
target by, or the Drive page. A drive coloring computes the drive when it is missing. For
a design imported from a VisRad workspace that saves its laser deposition, the coloring
*Absorbed laser, Briareus − VisRad* shows the absorbed-intensity difference on a
diverging scale. The VisRad values are resampled onto the mesh of the window.

The Drive tab of such a design adds a *VisRad comparison* table, which lists per object the
absorbed laser power from both codes and the area-weighted rms, largest difference, and
correlation of the absorbed flux. These are the laser rows of [`compare_visrad`](@ref),
with VisRad resampled ([`visrad_residuals`](@ref)).

### Plot tabs

The *+ Plot* button beside the 3D View tab lists the plots and opens the chosen one as a
tab in the 3D view's group, so a plot never replaces the 3D view. The plots are the
following:

- *Flux Map*: the capsule θ–φ flux map, the face map for a flat observed face, or the
  foil map for a design without an observed surface.
- *Foil Map*: the absorbed laser irradiance on the active foil, seen along the foil's
  mean normal. A design with an observed capsule and a foil has both maps.
- *X-Ray Image*: the radiance of the surfaces along the direction of the 3D view.
- *Time Charts*: the pulses, drive history, reduced-order models, energy, irradiance, and retune charts of the
  Time tab.
- *r–z View* shows the target section, projected beam axes, and active models at the
  selected time.
- *Diagnostics*: the recorded x-ray power waveforms and the images of the recorded
  imagers.
- *Placement Sweep*: the minimum clearance and the blocked line-of-sight fraction
  against the shift.
- *1ω Slice*: the plane across the 1ω beamlet of the TaLIS row under inspection.
- *Keep-Out Map*: the keep-out map of the Clearance page, drawn flat.
- *Port Map*: the chamber port map of the outage scan.

Buttons in the results tabs open the matching plot, and a command that shows the flux map
or the x-ray image opens its tab. A plot tab docks and splits like any other pane, so a
plot can sit beside the 3D view. The bar of each plot has a File menu, which saves the
plot as a PNG or SVG image, copies the image, and exports the plot data. The data is a
CSV table for a chart or an image and an SVG drawing for the slice and the two maps. The
View menu lists the plot's options, such as a logarithmic axis or color scale, a locked
color range, the color map, and *Reset zoom*.

In a chart or an image, the wheel zooms, a drag zooms to a box, and a double click
restores the view. *Pop out* moves a plot to a separate window that connects to the same
session and updates with it, and *Dock back* returns the plot to the main window with its
view state. In a browser, the plot window is a pop-up window, which a pop-up blocker can
stop. In the desktop application, the plot windows reopen at the next start where they
were left.

Compute ▸ X-ray image from current view (`xray_image!`) renders the x-ray image, and
*Render from current view* in the image's View menu renders it again for the current
view. The image keeps the framing of the 3D view and passes through transparent
apertures, so a hohlraum is imaged inside through its entrance holes. The image updates
with the drive as beams are edited.

### Results

The bottom pane holds the *Beams* tab and the results tabs: Drive, Time, Diagnostics,
Optimization, Clearance, Sweep, and TaLIS. The Properties page of each analysis, shown by
its row in the model tree or by its Compute command, contains its settings and run buttons.
The results tab shows the tables of the latest result, marked *Out of date* when the
design or a setting has changed. Compute ▸ Drive and Compute ▸ Drive history
open the bottom pane at their tab. Before the first result, a results tab shows the
analysis's run button, such as *Compute drive* or *Check clearance*, or its progress
while it runs. A run button that cannot start is disabled, and the reason is shown
beside it.

#### Beams tab

The *Beams* tab lists every cone, quad, or beam (*Rows*) with its pointing, defocus,
power, on/off state, and the frame that holds its aims, and it edits them in place. Click
a column heading to sort the rows, click it again to sort in descending order, and click
a third time to restore the table order. Sorting changes only the display order, and the
order of the beams in the design and the session is unchanged.

A group row that spans both hemispheres gives the polar angle from the nearer pole and
the aim z mirrored below TCC, so one value describes a symmetric cone. A group in one
hemisphere gives its true polar angle and signed aim z, as the beam pages do. A quad row
gives the angles of its quad's port, the mean of its beam ports, as the model tree does.
A group cell whose quads differ by more than 0.005 mm is empty and shows *mixed*,
and its tooltip gives the range. An edit of that cell sets every quad in the group, and
the status bar gives the number of quads and their previous range. A group row that spans
both hemispheres of a hohlraum, with each beam aimed in the frame of its nearer entrance
hole, shows the frame as *hohlraum ▸ facing LEH*.

#### Drive tab

The drive computes the view factors on a worker thread once per target and beam ports,
and beam edits then re-evaluate the drive immediately. *Compute drive* on the Drive page
starts it, as Compute ▸ Drive does. The *Drive* tab shows the capsule mode amplitudes and
``P_l/P_0``, hohlraum wall temperature, foil spot statistics, and laser power
accounting. To write a VisRad benchmark kit for the same case, call
[`write_visrad_kit`](@ref) from a script.

The Drive page takes the unconverted 1ω and 2ω power as fractions of the 3ω power of
each beam. An empty field means off, and there is no default, because the NIF User Guide
does not give a fraction. Beams whose 1ω or 2ω calculation dot is on then add the
absorbed power from [`unconverted_deposition`](@ref) to the 3ω deposition wherever that
deposition enters. These uses include the absorbed-laser coloring, the power accounting,
the back-side losses, and the x-ray source.

The tab lists the unconverted totals separately. The absorption and x-ray conversion of
the unconverted light are scaled by the wavelength factors `absorption` and `conversion`
of [`nif_unconverted`](@ref), relative to 3ω (see [`UnconvertedColor`](@ref)). The x-ray
source of this light is the material conversion efficiency times the `conversion` factor
of the color. The drive history and the retune include the unconverted light of the same
beams, through the `unconverted` keyword of `drive_history`, which takes a fraction per
beam when the light of only some beams takes part. The pointing optimization uses only the
3ω light.

#### Time tab

The *Time* tab solves the drive through a pulse. *Pulses ▾* sets the pulses that the
beams fire. They come either from a pulse table ([`read_pulse_table`](@ref)) of power
against time per cone group, quad, or beam, in which disabled beams stay off, or from a
published shape (`Controllers.PULSE_SHAPES`). The published shapes are the delivered
total power of N221204 ([`n221204_pulse`](@ref Briareus.Benchmarks.n221204_pulse)) and of
N191118 and N210601 ([`zylstra2022_fig2`](@ref Briareus.Benchmarks.zylstra2022_fig2)),
with each beam reaching its set power at the peak.

A table column for a cone or a quad gives the power per quad, shared by the beams of that
quad in the table, so the pulses fire the same total power whether quads are split or
not. The unit box beside *Pulses ▾* switches the columns to the power per beam
(`Controllers.PULSE_UNITS`), while `with_pulses` itself takes a table per beam. The
retune loads its reference table and writes its result in the same unit. A session saves
the pulses, including the table data, so it opens without the CSV file.

*Run history* solves the drive on the view factors of the drive at each pulse time
([`drive_history`](@ref)), and every 0.5 ns over the prepulse window (below). The prepulse
x-rays thus heat the wall and capsule, and the wall carries that heat into the main
pulse. Intervals between active pulse segments are solved as zero-power steps during
which the wall re-emits stored energy. The history also records the diagnostics added in
the Diagnostics tab. *Time charts* opens the Time Charts plot tab, which offers the
following charts, drawn in the colors of the tree:

- *Pulses* plots the power of each group and the total, in TW.
- *Drive* plots the Tᵣ of the capsule and of each recorded diagnostic ([`dante`](@ref))
  in eV, with a₂/a₀ and a₄/a₀ in % on the right axis. For a flat observed face, it plots
  the face Tᵣ from the area-mean flux, with the RMS nonuniformity and the peak and lowest
  flux relative to the mean on the right axis.
- *CBET* plots the power change in each cone before bubble absorption, in TW.
- *Bubble* plots the depth of the wall bubble in mm and its transmission in percent.
- *Rocket* plots the ablation-front radius in mm and inward shell speed in km/s.
- *Energy* plots the laser energy delivered by each time and where it went, in kJ
  ([`energy_budget`](@ref)).
- *Irradiance* plots the unconverted-light checks described below.
- *Retune* plots the latest retune before and after (see Retuning to a reference drive
  below).

To view the reduced-order models, start with *Hohlraum with capsule*, choose a pulse
shape, and select one or more models under *Reduced-order models*. Click *Run history*.
With no time selected, the 3D view opens at peak radiation temperature. Drag the time
slider or press Play to follow the overlays and numerical readouts. *Static* hides the overlays. The session
saves the model settings, and a change to them requires another history run.

- *CBET* applies [`CBET`](@ref) at the two entrance planes of a single hohlraum centered
  at TCC along the chamber z axis. Green segments mark gains and red segments mark
  losses. Their lengths scale with the absolute power change on each beam, normalized
  to the largest change over the history. The readout sums the gains. Adjust the gain
  multiplier for the shot under study.
- *Wall bubble* applies [`BubbleAbsorption`](@ref) after CBET and before deposition.
  Blue annuli show the absorbing regions at the outer beam footprints. The model
  requires a cylindrical hohlraum, a centered observed capsule, and NIF inner and
  outer cones. It uses the specified gas fill, equal picket weights for active outer
  beams, and a unit picket fluence ratio. The first positive outer-cone sample sets
  the turn-on time. Transmission refers to light crossing the bubble, which can
  intercept only part of a spot.
- *Capsule rocket* integrates [`rocket_implosion`](@ref) from the observed sphere's
  radiation temperature. Cyan circles trace the ablation front until the integration
  ends. The model uses the N240210 HDC fit. The initial masses are illustrative.
  Set the total shell mass, including fuel, and the fuel mass for the capsule.
  The drive and synthetic diagnostics use the fixed target mesh.

Click *r–z view* in the Time tab to inspect a section through the chamber axis at
y = 0 and x ≥ 0. Axial position z runs horizontally and radius r runs vertically,
both in millimeters at the same scale. The section shows the fixed mesh even before a
history run. Beam axes and CBET segments project from all azimuths, so multiple beams
can coincide. Click a legend entry to hide or restore a curve.

Drag the time slider to compare the cyan ablation front with the original observed
surface. Blue lines extend inward from the wall by the bubble depth at each outer
beam footprint. The pane uses the same step as the 3D view. *File* ▸ *Export data*
writes the plotted coordinates at that step to CSV.

*Run irradiance checks* computes the irradiance histories of the unconverted 1ω and 2ω
light on the drive target ([`unconverted_history`](@ref)). The histories use the ratios
set on the Drive page, on the beams whose light takes part, plus the prepulse. The
*Irradiance* chart plots the peak on each part against the plasma threshold on a log
axis, with the 3ω peak on the active foil. The Time tab reports one line per check with
its pass or fail.

*Specular* ([`specular_check`](@ref)) passes when every surface part stays below the
threshold and otherwise reports the first crossing ([`threshold_crossing`](@ref)). On a
target with a foil, *Pre-plasma* ([`preplasma_check`](@ref)) compares the onset of the
unconverted light on the foil with the arrival of the 3ω light at the foil, from
[`irradiance_history`](@ref). The Drive page sets the prepulse and the threshold. The
prepulse is a 1ω and a 2ω power per beam, flat over a window from −5 to 0 ns by default
(the `prepulse` keyword of `drive_history`, which the drive history and the retune also
use). The threshold is 10⁸ W/cm², the NIF User Guide's guideline for plasma onset on a
metal, used as an engineering default.

Once a drive history exists, the time bar appears under the panes. Its *Static* and
*History* switch sets what the 3D view shows. *Static* shows the drive at the powers set
on the beams, and *History* shows one history step on one color scale for the whole
history. The slider runs over a curve of the total laser power and places each step at
its time, because the steps are not evenly spaced. Drag the slider, type a time in ns,
press [ and ] or the step buttons, or press play, with *Loop* to start again at the end.

The 3D view, time-chart cursor, and diagnostics all show the time of the bar,
and a click on a time chart moves the bar there. Scrubbing through the steps computes
nothing. A beam, pulse, or target edit marks the history out of date, and the bar then
offers *Run again*. File ▸ Export results writes a current history together with the
drive (`Controllers.export_history`). The export contains the drive, the energy, and each
recorded diagnostic against time, the per-element fields at every step, and the images
from the imagers.

#### Diagnostics tab

The *Diagnostics* tab, which Tools ▸ Diagnostics also shows, lists the synthetic
diagnostics that a drive history records, by category: x-ray power, x-ray imagers, and
radiography. *Add ▾* lists the instruments in each category at the facility of the
session. They come from the diagnostic directories
([Diagnostic definitions](reference/diagnostics.md)) and from the definitions saved with
the session. The directories are the built-ins followed by the directories added with
*Add directory…* in the tab, which persist for later sessions. The tab lists the problems
found in the definitions ([`check_diagnostics`](@ref)), and *Refresh* loads them again.

Each instrument appears once, however many definitions it has. Its definitions share an
`instrument` key, as the Dante 1 channel sets of several years and shots do. Each
instrument is recorded in one configuration, which can be changed from the menu of its
chip (right click or double click). A new session records NIF Dante 1. An instrument
without a configuration that builds cannot be added. The channels of NIF Dante 2 are not
public, so the tab records it in a surrogate configuration, *Dante 1 response*, which
places the Dante 1 channels and field of view at the Dante 2 port. The intensity and Tᵣ
along that line of sight do not depend on the channels.

*Waveforms* opens the Diagnostics plot tab with the Tᵣ of each recorded diagnostic and
the intensity toward it in TW/sr on the right axis. For the x-ray imagers, the tab lists
the history images of each imager, at the time cursor or for the whole recording
(time-integrated, or one frame per gate). A click on an image opens it in the Diagnostics
plot tab. On a target with closing entrance holes, a line of sight through a lip is
weighted by the open fraction of the lip at each step, so the images dim behind the lip
as it closes. Radiography definitions are listed but do not record anything yet.

The intensity toward an x-ray power diagnostic does not depend on an aperture. It sums
every radiating surface in the view, including walls observed through a window gap, and
the flux that a burned-through window foil transmits toward the detector. Only Tᵣ needs a
reference hole, because it divides the intensity by the area of that hole. A definition
states the hole by name, such as the lower entrance hole of a hohlraum part. On a target
without that hole, such as a CAD cavity closed by fitted apertures, the history uses the
aperture through which the view observes the most surface. A line under *Waveforms*
then shows the aperture, its area, and its position. To choose a different reference,
record a definition whose `through` key is the name of that aperture.

![The Diagnostics tab on its x-ray imagers after a drive history. The tab lists the categories with the number recorded in each, shows the recorded instrument as a chip, and lists the history images of the lower SXI. The chosen image is open in the Diagnostics plot tab beside the 3D view.](assets/gui/diagnostics.png)

#### Optimization tab

The Optimization page holds the free parameters, objective, and limits described in the
first session, and the *Optimization* tab shows the latest result. A capsule keep-out
([`SphereKeepOut`](@ref), on by default) penalizes a worst-case beam envelope that reaches
the capsule, and an entrance-hole keep-out ([`ApertureKeepOut`](@ref)) penalizes one that
reaches the hole rims. The aims are free either in the chamber, as the z, r, and
tangential offset of [`GroupPointing`](@ref), or in the aim frame of each beam, as the u,
v, and w of [`FramePointing`](@ref).

In the foil frame, u and v run across the face and w along the normal. A group shares one
point in its frame, so the common point of a group converged on a foil moves across the
foil face. The run stops at the iteration or evaluation limit, whichever comes first.
After a cancel, the window keeps the best design found before the cancel.

#### Clearance tab

*Check clearance* on the Clearance page computes the worst-case beam-to-hardware
clearance ([`clearance`](@ref)) over pointing, positioning, hardware, and focus errors on
the chosen components. The page shows progress per batch of beams and a *Cancel* button,
and after a cancel it keeps the beams already checked. The run button and the envelope
settings are at the top of the page, and the component list below them is collapsed
and titled with its count.

The *Clearance* tab shows one line per component and status, so a component that many
beams approach appears once. The line lists the beams with that status and gives the
clearance, power, and peak intensity of the closest beam. Click a line to list its
beams, and click a component name or a beam list to select those items in the model tree
and the 3D view. *Show passing* also lists the components that every beam clears.

The status of a line depends on the light on the component and not on the clearance
distance. A pair fails when the peak intensity exceeds 10¹² W/cm² or the beam deposits
more than 0.1% of its power on the component, and it needs review above 10⁹ W/cm² or
0.001% ([`DEFAULT_CLEARANCE_THRESHOLDS`](@ref)). The power share counts the beam core and
halo, and it leaves out the far-angle scatter floor of the wings. The line below a
component states the threshold that set its status. A component can therefore need review
while the envelope clears it, and it can pass while the worst-case envelope overlaps it.

The summary counts the components that fail or need review, and the number of
beam–component pairs follows in parentheses. *Export CSV…* writes every pair
([`write_clearance_csv`](@ref)). The status bar reports a finished, failed, or canceled
check and the file that an export wrote.

The check uses the part roles. Walls, the observed capsule, and foils intercept the
beams, and the other parts are hardware. A part with the *Translucent film* setting,
such as a capsule tent, is excluded from the check, because the beams pass through it.
The diagnostic windows of a hohlraum part are the exception: they remain hardware with
the setting, because the beams should not intersect them. Hardware that
borders an entrance hole of the cavity, such as hohlraum caps and entrance-hole washers
([`entrance_edges`](@ref)), is an entrance-hole edge. Light on an edge is clipping at the
entrance hole, so a failing row there is a review item, as on the TaLIS page. Openings
in the walls narrower than 0.1 mm, such as the clearance around a window in its hole or
the joint between two wall halves, count as closed. When no roles have been assigned,
the first part is the fallback beam target, and the parts with roles replace it once
roles have been assigned.

The Clearance page also maps the shot keep-outs onto a sphere centered at target chamber
center ([`corridor_map`](@ref)) with a configurable radius. The sphere is blue where 3ω
light crosses it, vermilion in 1ω light, and purple in the line of sight of a selected
diagnostic. The open region, where new hardware such as stalks and shields fits, is
green, or yellow where its margin is below the tight threshold of the TaLIS page. The map
uses the errors of the clearance check and the rule tolerance of the TaLIS checks, and a
status line gives the open share of the sphere and the widest margin with its direction.

For a slice through the mounting zone, a plane through a point, with a configurable
normal and half-width, replaces the sphere. *Keep-out map* in the Clearance tab opens the
Keep-Out Map plot tab, which draws the map flat. The plot draws the two hemispheres on
disks with the polar angle measured from each center (as [`corridor_map_svg`](@ref) draws
them), or the plane on a square. The plot's File ▸ Export data writes that drawing
([`write_corridor_map_svg`](@ref)).

With *Shadowed by the target* (on by default), the target parts shadow the keep-outs.
Where every line of light that reaches a sample, through the focal spot and within the
f-cone, meets a part on the way from the lens, that beam does not keep the sample out.
Where no keep-out remains, the sample is drawn gray, and the status line gives the share
of the surface where the target shadows a keep-out and the share it leaves open. The map
is marked out of date when the beams, selected diagnostics, target, or settings change,
and the session does not save it.

#### Sweep tab

A placement sweep ([`placement_sweep`](@ref)) steps a part, or the foil of a backlighter
target, through a range of shifts along an axis of any frame. The parts placed in its
frame and the beams aimed in those frames move with it. *Sweep* on the Placement sweep
page starts it, and a worker thread checks each step for the following:

- the clearance, with the components, envelope, and errors of the clearance check;
- the line of sight from the foil through an object, by default from the foil center
  through the object center ([`line_of_sight`](@ref));
- the minimum beam power fraction captured by the foil;
- optionally, the pointing re-optimized with the optimization settings, warm-started from
  the previous step when the aims are free in their frames.

The default quick sampling keeps each of the many steps of a sweep short. The *Sweep* tab
lists the minimum clearance at each step and where it occurs, the failing and review
pairs, the line of sight, and the captured power. *Chart* opens the Placement Sweep plot
tab, which plots the minimum clearance and the blocked fraction of the line of sight
against the shift.

Instead of a shift, the sweep can step a parameter of one of the part's placement steps,
such as a distance, angle, or coordinate, set with *Sweep…* on the step heading. Every
part whose frame changes, including the parts facing it, then moves rigidly with it at
each value. A click on the chart or a row selects a step, drawn as an
orange ghost of the moved parts beside the design. *Apply step*, or a double click on a
row, moves the part there as a single undoable edit, with the re-optimized pointing when
the sweep re-optimized. The sweep is marked out of date when the design or a setting it
used changes.

![A placement sweep of the backlighter foil along its front normal, in 1 mm steps from 2 mm farther from the target chamber center to 2 mm nearer, which places the foil 8 mm to 4 mm from it. The sweep runs the clearance check, the line of sight from the foil through the main target, and the power the foil captures. The minimum clearance falls from −1.130 mm to −1.901 mm (beams B35 and B36 on the main target), the line of sight stays clear, and the minimum beam power fraction captured by the foil drops from 95.62% at zero shift to 63.50% at +2 mm. The step at +1 mm is selected in the Sweep tab, and the Placement Sweep plot tab charts the steps.](assets/gui/sweep.png)

#### Outage scan

*Scan outages*, in the Outages section of the Beams page, runs the beam rules of
engagement on the drive of the design with the default criteria
(`Briareus.roe_default_criteria`, engineering defaults). It colors each beam by tier:
green for a beam that may drop, amber for one whose loss needs approval, and red for one
whose loss delays the shot. The Beams page reports the scan. The Port Map plot tab draws
the chamber port map of the scan ([`port_map`](@ref)), with each quad or beam in its tier
color on two polar disks, one per hemisphere, and a mark under the pointer is described
under the map.

Click a mark to add it to a hypothetical outage, and click it again to remove it. The
table under the map scores the picked units together against every criterion of the
scan ([`roe_outage`](@ref)), with the criterion that sets the tier in bold, so three or
more units dropped together are checked before the shot. The plot's View ▸ Clear the
hypothetical outage removes every picked unit.

#### TaLIS tab

*Run TaLIS checks* on the TaLIS page runs the NIF target-configuration checks
([`talis_check`](@ref)). They cover 3ω capture, incidence, and clearance, 1ω clearance
and unconverted-light management, and the TAS stay-in zone. The checks run on the chosen
capture components, checked components, and diagnostics. Diagnostics are checked for 3ω
clearance and kept 10–25 mm from 1ω light.

The capture components together form the capture surface of every beam. A footprint that
spans two capture components, such as two wall halves or a wall and a flush window, is
captured, and capture components are not checked for clearance against each other. The
capture margin is measured to the edges where beam light can leave the capture surface,
including the rim where a closed solid turns away from the beam. The 3ω clearance check
skips hardware that beam light reaches only through the capture surface, such as a band
outside a hohlraum wall.

The incidence check applies the 70° limit to the beam axis, at the nominal aim and within
the pointing error of it. A check that passes is a review when the steepest ray of the
beam cone, at the axis angle plus the cone half-angle, exceeds the limit. The check
excludes faces that beam light does not reach and faces inside openings narrower than
0.1 mm, such as the sides of a joint between two pieces. It also excludes small steep
faces, such as the wall of a recess or the bore of a fill-tube hole. Steep faces count
only when they intercept at least the *Steep-face power* share of the beam power and cover
at least the *Steep-face area* of the beam cross-section. Both thresholds are engineering
defaults.

The 1ω clearance check requires the 1ω footprint of each beam to clear every checked
component by 0.2 mm. A component inside a footprint goes to the 1ω management check, which
passes it when its curvature scatters the light: a radius of curvature of at most 2 mm on
a cylinder or at most 5 mm on a sphere. Otherwise the specular reflection must stay more
than 20° from every open quad. The management check counts only lit surfaces, so the far
side of a solid and hardware behind a shield do not reflect.

For a CAD part, the management check fits planes, cylinders, cones, spheres, and tori to
the faces in the part's file and judges each face on its fitted surface. A dimpled shield
therefore passes on its dimple radius, and a flat face is checked as a mirror. The reason
of a management finding gives the lit area that reflects toward a quad and the reflected
share of the beam's 1ω light. It also gives the reflecting area on flat faces. A
reflection toward a quad from a CAD part is a review and not a failure.

The settings include the rule tolerance and how it becomes a distance: measured from the
target chamber center, from the aim point of the beam, the larger of the two, or from a
given point. The error stack and sampling match the clearance check.

The *TaLIS* tab shows the rule-tolerance note, per-rule summary, and notes on the left,
and the findings on the right. A finding groups the checks that share the same rule,
status, and reason, so a report with thousands of checks becomes a short list. The first
line of a finding counts its checks, lists the affected components and beams, and shows
the margin of the worst check. The second line states the reason. The summary and the
model tree count the findings that fail or need review.

Click a finding to list its components, and click a component to list its checks. Click
a component name or a beam list to select those items in the model tree and the 3D view.
*Show passing* also lists the findings that pass and the deferred 1ω clearance checks.
When 1ω light does not clear a component, the 1ω management check of the same beam and
component determines the outcome, and the 1ω clearance check is deferred.

The notes start with what the tolerance represents, then give the per-rule summary, the
error set, the checks not evaluated, and the requirements out of scope
([`TALIS_OUT_OF_SCOPE`](@ref)). A report is marked out of date when the target, the
beams, or any setting it used changes. *Export CSV…* writes the report as CSV
([`write_talis_csv`](@ref)), and the file header lists the settings, the checks not
evaluated, and the requirements out of scope.

With the 1ω rules on, the check also records the 1ω verdict for every facet of the
checked hardware ([`omega1_disposition`](@ref)), and the target coloring shows it in two
modes. *1ω disposition* draws clearing hardware in gray and hardware in a footprint that
scatters by its curvature in bluish green. Hardware in a footprint that surfaces upstream
shadow is gray as well, and a click on such a facet reports the shadow. It draws hardware that is tight, that clears
only by its reflection, or that needs review in amber, and failing hardware in
vermilion. *1ω clearance margin* draws the worst-case margin on a scale of ±5 mm about
zero.

*Tight below* sets the margin up to which clearing hardware counts as tight. A check box
draws the curved hardware as clear, which leaves only tight, review, and failing hardware
colored. Both settings change the drawing only. In a 1ω color mode, a click on a facet
gives its verdict, margin, beamlet, radii, and port angle in the status line. The
readout at the bottom left of the 3D view gives the same verdict while the pointer rests
on a facet.

Click a report row to put it under inspection, and click it again to release it. For a
1ω row, the 3D view then shows only the nearest side of the 1ω beamlet that sets the
margin. The view draws the outline of its 10% contour, the worst-case clearance plane as
a translucent sheet, and the caliper from the hardware point to the contour, and the
row's tooltip lists the terms of the margin. For a management row resolved by
reflection, the view also shows the incident and reflected rays, the direction to the
threatened port with a ring around it, and the cone that open ports must stay outside.

*Daylight view* turns the camera down that beamlet in orthographic projection, so the
visible gap is the transverse distance that the rule measures. *Grazing view* looks along
the nearest side with the beam running up the view. *Pinch* adds the nearest side of every
other beam whose 1ω margin to the same part is below the tight threshold, which shows the
beams that close in on a part without drawing their full 1ω volumes. With a 1ω row
selected, *1ω slice* opens the plane across the beamlet through the hardware point
([`omega1_slice`](@ref)) as a plot tab. The slice shows the 10% contour, the dashed
worst-case square, the hardware cross-section, and the caliper with its length.

### Files in and out

- **Beams.** File ▸ Import beam table and File ▸ Export beam table use
  [`read_beam_table`](@ref) and [`write_beam_table`](@ref). File ▸ Apply VisRad SST
  pointing loads a NIF VisRad SST pointing CSV with aim points and defocus
  ([`read_visrad_sst`](@ref)). File ▸ Apply VisRad beam summary loads a Laser Beam Summary
  CSV with pointing, defocus, power, and spot ([`read_visrad_summary`](@ref)), and both
  formats have matching Export entries. Beams that are off or absent in a file are
  switched off at their power, and the window lists the warnings from the readers.
- **VisRad workspaces.** File ▸ Import VisRad workspace loads the components of a
  workspace as VisRad object parts, together with its beams, on worker threads with a
  progress display. The imported design replaces the session, so a later Save session
  prompts for a file name. File ▸ Export VisRad workspace writes the beams into a copy of the
  imported workspace at a path that the user chooses ([`write_visrad_workspace`](@ref)),
  and it rejects the path of the imported workspace itself.
- **Results.** File ▸ Export target as STL writes the components in the calculations in
  mm ([`write_stl`](@ref)). File ▸ Export results writes the drive's per-element
  laser, radiosity, and flux, its power per component and per beam, and its capsule modes
  as CSV ([`write_results`](@ref)), together with the session that produced them.

Every file path refers to the computer that runs the session server. In the desktop
application, the file commands open native file and folder dialogs. A browser
gives a page no file paths, so in a browser the window prompts for the path as text. The
prompt accepts a path in quotes, as Windows *Copy as path* gives it, and a saved file
without an extension gets the extension of its type, such as `.briar` for a session. A
relative path refers to the session server's working folder.

### Retuning to a reference drive

Compute ▸ Retune to reference drive opens a floating panel that takes the pulse table
of a reference shot that fired every beam in the table. The retune adjusts the powers of
the enabled beams at each step of the drive history to restore the reference drive
([`retune_drive`](@ref)), within a limit relative to the reference powers and optionally
staying near them. The steps are the table times, prepulse window, and zero-power steps
between them, and the power is zero where the reference fires no 3ω light. The
disabled beams model the beams lost on the shot. The restored quantity depends on the
target:

- for an observed sphere, its level and modes through l = 4 ([`CapsuleModes`](@ref));
- for an observed flat face, the incident x-ray flux over its elements, and therefore its
  mean, RMS nonuniformity, and peak-to-mean ratio ([`FaceFlux`](@ref));
- without a radiation model, the absorbed 3ω irradiance of the active backlighter foil
  within the spot radius of the drive ([`FoilIrradiance`](@ref), laser only).

The retune writes the new pulses as a pulse table. For a capsule, the panel reports the
worst-time change in mode 1 and Tᵣ before and after. For a face or a foil, it reports the
worst RMS and the worst departure of the mean from the reference mean, before and after.
The *Retune* chart in the Time Charts tab plots the power of each group on the reference
and retuned pulses, with ε₁ before and after for a capsule. For a face or a spot, it
plots the RMS (before, after, and reference) and the departure of the mean from the
reference mean (before and after).

### CAD workspaces and large targets

A CAD workspace can contain hundreds of thousands of facets, most of them shields and
mounting hardware far from the target. On import, a CAD part that extends farther than
twice the farthest aim point of the beams that the workspace fires is in the clearance
and TaLIS checks only. The part is built from the facets of its file without remeshing,
and the drive leaves it out, so it adds no elements to the x-ray drive. It still shadows
and intercepts light in the checks, as a dimpled shield around the target must. The
status line names these parts, and *Include in laser and x-ray drive* in Properties adds
one to the drive, which remeshes it.

A CAD file models a capsule support tent as a thin closed shell around the capsule, and
VisRad includes it in its calculations as a solid. The import gives such a part the
*Translucent film* setting, because the beams and the x-rays pass through it. The model
tree marks the part *translucent film*, and the status line names it.

An object that the workspace hides is hidden after the import. VisRad's visibility flag
affects only the drawing, so a hidden object that VisRad includes stays in the
calculations, and the status line counts such objects. A hidden part can still intercept
laser power, so use View ▸ *Show all parts* to draw every hidden part before a check.
When most of the beams are off,
the beams that the workspace switched off are not drawn (View ▸ Beams ▸ Show beams that
are off).

When a VisRad workspace with CAD parts is imported, its drive runs on the cavity around
the target chamber center. When the target leaves the center in open space, as for a
pair of halfraums beside it, the drive runs on the whole target, and each cavity that
wall parts bound reports its wall temperature. The drive also runs on the whole target
when no firing beam reaches the cavity around the center, as for a sealed package at the
center beside the halfraum that the beams drive. The import status also names the firing beams whose
axis intersects no part, and it counts the beams that the workspace gives no power. The
import disables those beams, and entering a power enables them.

The *Cavity* section of the Drive page switches the cavity on or off and sets its point
([`Briareus.enclosure`](@ref)). The x-ray drive is computed on
the elements that bound the free space around the point. The outer faces of the assembly
stay in the drive as obstacles without elements, so beams and lines of sight still meet
them, and the laser power table lists the light on them as a loss of their part. A part
outside the cavity keeps its elements when it has the observed or foil role or when a
beam is aimed at it, so a backlighter foil shows its laser deposition and emission. Where
parts touch, the cavity ends at the contact edge: the face of a washer is cut where the
wall under it begins.

A thin film modeled as a solid that would seal the point into a pocket, such as a capsule
tent, is detected and left out, and the Drive page lists the portion of each part in the
cavity. When the point lies inside a closed shell, such as a hollow CAD capsule at the
target chamber center, the cavity is the free space outside the shell.

The drive balances the cavity view factors when apertures close its entrance holes and
under 1% of its rays leak (`CAVITY_MAX_LEAK`). Aperture parts close the holes when they
face into the cavity. When the aperture parts leave openings, as in a CAD hohlraum
imported without them, the drive fits apertures to the openings
([`fit_apertures`](@ref)) and outlines them in orange in the 3D view. Elements that see
less than 80% of the cavity, such as small parts in a slot whose rays leave through gaps,
have unbalanced view factors (`CAVITY_MIN_CLOSURE`), and the drive status lists the parts
that they lie on. A target whose x-ray view factors would not fit in half the memory
(`radiation_size`, about 160,000 elements on 32 GB) gets only the laser deposition, and
the status line gives the reason.

Remeshing a CAD part and building the ray-tracing hierarchy for a large target run on
worker threads. An edit takes effect immediately: the window draws the part from the
facets of its file, or shows the previous target, until the new one is ready. A drive
requested before then starts when the target is ready. The sphere fit for a CAD capsule
runs the same way.

A CAD part that forms a single cylinder or sphere as a whole, such as a tube or a shell
([`fit_surfaces`](@ref)), is integrated on that surface in the view factors. Parts with
several faces stay flat. The drive status names flat parts with more than 50 facets per
element, a sign of a curved face tessellated in slivers, which slows the view factors.

## Scripting the window

The controllers in `BriareusGUI.Controllers` run the steps of the window from a script
without a window, on a `DesignSession`. Text-field setters (`edit_*`) take the text of
the field. When the geometry or a check rejects the value, they return `false` and store
the reason in the `error` field of the controller. `briareus(sess)` then opens the
scripted session in the window, and `briareus run script.jl` runs such a script from the
command line.

```julia
using BriareusGUI, BriareusGUI.Controllers
sess = DesignSession(resolution = :coarse)       # hohlraum + NIF quads
add_window!(sess.target; phi = 60.0, open = true) # a 1 × 1 mm hole in the wall
add_part!(sess.target, :disk; z = 7.5, r1 = 2.5, theta = 180)   # a shield above the top LEH
edit_mesh!(sess.target, :capsule_h, "0.05")      # element sizes in mm
edit_beam_node!(sess.beams, :group, "inner23", :z, "3.2")   # inner 23.5° cone aim z (mm)
import_visrad_sst!(sess.beams, "pointing.csv")   # or apply a VisRad pointing file
build_scenario!(sess)                            # view factors + evaluation
drive_summary(sess.drive.result[])
start_optimize!(sess; spawn = false)             # blocks; spawn = true runs on a worker
accept_optimum!(sess)
start_clearance!(sess; spawn = false)
worst_rows(sess.review)
start_talis!(sess; spawn = false)                # TaLIS rules, same error stack
talis_rule_rows(sess.talis)
talis_notes(sess.talis)                          # the rule-tolerance note first
export_results(sess, "results")                  # per-element and per-mode CSV
retune_to_reference!(sess, "reference.csv", "retuned.csv")  # disabled beams are the dropped ones
load_pulses!(sess, "reference.csv")              # or use_pulse_shape!(sess): N221204's shape
start_history!(sess)                             # drive_history on the drive's view factors
set_diagnostic!(sess, "nif_dante1_2012")          # also record Dante 1 as fielded in 2012–14
time_chart(sess, :drive)                         # The other choices include :pulses, :diagnostics, :energy, :irradiance,
                                                # :retune, :cbet, :bubble, and :rocket
plot_data(sess, :rz)                             # r–z section at the selected step
set_time_cursor!(sess, 6.0)                      # the 3D view at the history step nearest 6 ns
set_prepulse!(sess.time, 2e-3, 0.0; start = -4.0, stop = 0.0)  # 1ω prepulse, TW per beam
start_irradiance!(sess)                          # unconverted irradiance histories and checks
irradiance_checks(sess)                          # specular and pre-plasma: pass, first crossing
nudge_part!(sess.target, 1, 0.5; frame = :leh_top, axis = :z)   # part 1 up 0.5 mm, one edit
turn_part!(sess.target, 1, 15.0; axis = :x)      # 15° about x of the frame it is placed in (the triad's rings)
set_aim_frame!(sess, 1:4, :disk_1; keep = false)     # four beams at the disk's center, following it
set_sweep!(sess.sweep; subject = :disk_1, frame = :tcc, axis = :x)
edit_sweep!(sess.sweep, :step, "0.25")           # shifts from start to stop, mm
start_sweep!(sess; spawn = false)                # placement_sweep with the window's checks
apply_sweep_step!(sess, 3)                       # the third step into the design, one edit
save_session("design.briar", sess)               # the design and its CAD files; load_session! reads it
save_session("design.briar.toml", sess)          # the design alone as TOML, CAD files by path
record!(sess); undo!(sess)                       # undo/redo steps (the window records them itself)
```

## The boundary with Briareus

The application calls the exported functions of Briareus and a short list of internals
that it reaches through one submodule. A test of the application fails when the
application source refers to any other private name in the core.

```@docs
Briareus.GUIAPI
```
