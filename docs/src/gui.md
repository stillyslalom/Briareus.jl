# Desktop application

The Briareus window, provided by the BriareusGUI package and its `briareus` command, brings
the library's design loop on screen in the manner of a CAD tool such as VisRad. Build or
import a target and point the beams, and the window updates the laser deposition, the
x-ray drive, and the capsule drive symmetry after every edit. The same window optimizes
the pointing and checks beam clearance from the target hardware and from the NIF TaLIS
target-configuration rules. It also solves the drive through a pulse and imports and
exports VisRad pointing, beam-summary, and workspace files.

The window serves target designers who would otherwise iterate in VisRad, and anyone who
needs the library's results without writing a script. Every action in the window calls
the same functions that the scripts and tutorials use. The layout follows a CAD tool:
every command is reachable at any time, and each analysis reports when its result is out
of date.

![The Briareus window shows the NIF hohlraum starter after a pointing optimization, cut away and colored by the incident x-ray flux, with the NIF quads drawn as rays colored by cone. The model tree is on the left, the drive properties are on the right, and the capsule modes and laser power accounting are in the results panel below.](assets/gui/overview.png)

## Install

### The `briareus` command

The command needs Julia 1.12.7 or later and no further Julia knowledge.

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
4. Run `briareus --shortcut` to add Briareus to the desktop and the applications menu. On
   Windows, the command creates Start-menu and desktop shortcuts. On macOS, it creates
   `~/Applications/Briareus.app`, which Launchpad and Spotlight list, and on Linux it adds
   a menu entry.

The shortcut, or `briareus` in a terminal, opens the window on a fresh design, and
`briareus design.briar` opens a saved session. The window takes about 20 seconds to open,
and the first start after an update compiles for a few minutes. A shortcut shows a splash
screen within about a second while the window loads. In a terminal, `briareus` shows
nothing until the window appears, because the command's code runs only after BriareusGUI
and its graphics libraries have loaded.

The command runs Julia on all threads (`--threads=auto`) and returns when the window
closes. A shortcut has no terminal, so its output goes to
`%LOCALAPPDATA%\Briareus\briareus.log` on Windows and to `~/Library/Logs/Briareus/` on
macOS. When the window fails to start, the splash screen shows the failure and the log
location. To open the window on a results tab, pass `--tab` with one of `beams`, `drive`,
`time`, `diagnostics`, `optimize`, `clearance`, `sweep`, `outages`, or `talis`, as in
`briareus design.briar --tab talis`. A session written by a script can then be inspected
visually in one step.

`pkg> app update BriareusGUI` updates the app, and `pkg> app rm BriareusGUI` removes it.
Delete the shortcuts by hand after removing the app. The desktop shortcut launches a
script that points to the installed app's Qt libraries for the splash screen, so re-run
`briareus --shortcut` after updating BriareusGUI.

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
a passing pair (default 1.0). With `--images`, the page also shows a rendered Daylight
view of up to 24 pairs, tightest first. File ▸ Export 1ω review report writes the same
packet from the window, with the same pictures. To capture them, the 3D view turns to the
Daylight view of each pair in turn, copies it into the page, and then returns to the
previous view. These pictures have the proportions of the 3D view, so their framing
differs from the command's images.

The checks run with the settings saved in the design, through `Briareus.talis_check`,
`Briareus.omega1_review`, and `Briareus.roe_scan`, so a script that calls those functions
obtains the same numbers. The `roe` command scans the design's drive scenario against the
criteria that `Briareus.roe_default_criteria` selects from the observed part and the
foils. The sheet lists these criteria, and the scan also applies to a design without a
hohlraum. The thresholds are engineering defaults, so pass the experiment's criteria to
`roe_scan` from a script when preparing a shot sheet.

The `optimize` command runs the Optimize page's optimization with the objective, free
fields, bounds, and keep-outs saved in the design. It applies the optimum and writes the
optimized session (`optimized.briar`) and its pointing as a VisRad SST file. For a design
imported from a workspace, it also writes a copy of the workspace with the optimized
beams. When the optimization cannot run, the command reports the same reason as the
Optimize page.

The `diff` command compares a design with a reference through `Briareus.design_diff`. It
matches parts and beams by name, checks each design with the TaLIS settings saved in it,
and lists the newly failing rows first. In the window, File ▸ Compare with design loads a
saved design or a VisRad workspace as the reference and overlays it on the 3D view.
Parts that moved, changed, or disappeared appear as purple ghosts at their reference
positions, and a purple line runs from the reference aim to the current aim of each beam
that moved.

The status line counts the changes and the TaLIS rows that newly fail, are fixed, are
worse, or are better. View ▸ Clear design comparison removes the overlay. File ▸ Export
Julia script writes the design as a script for `briareus run`. The script holds the
session state as a literal, followed by the target, the enabled beams, the TaLIS check,
and the drive as values that a sweep or an optimization can change and evaluate again.
All of these commands load the same package as the window, and loading takes most of
their run time.

### From Julia

The window opens from any Julia session started with several threads (`julia -t auto`),
so that background jobs leave it responsive:

```julia
pkg> add BriareusGUI

julia> using BriareusGUI

julia> sess = briareus()                   # or briareus(resolution = :fine)
```

`briareus` blocks while the window is open, because Qt runs its event loop on the calling
thread, and returns the session when the window closes. The window needs a graphical
session. It cannot share a process with a GLMakie window or an offscreen GLMakie render.

### From a development checkout

BriareusGUI lives in the `BriareusGUI/` directory of the Briareus repository. On the
main branch, the window is a package extension that Julia loads together with GLMakie,
QML, and QMLMakie. The repository's `dev/window` environment contains the checkout and
these packages:

```
git clone https://github.com/stillyslalom/Briareus.jl
julia --project=Briareus.jl/dev/window -e "using Pkg; Pkg.instantiate()"
julia --project=Briareus.jl/dev/window -t auto -e "using BriareusGUI; briareus()"
```

The package, the controllers, and the windowless commands such as `briareus talis` load
without the window packages. To install the `briareus` command from the checkout, run
`julia -e "using Pkg; Pkg.Apps.develop(path=\"Briareus.jl/BriareusGUI\")"`. That command
runs the windowless commands but cannot open the window, because an app environment does
not install weak dependencies. Release 0.4 in the registry lists the window packages as
regular dependencies, so the installation steps above apply to it unchanged.

## A first session

The steps below design the drive for a NIF hohlraum from the *Hohlraum with capsule*
starter. Each step names the menu entries it uses, and [The window](@ref) describes the
panels.

1. **Open the starter.** `briareus` opens on the *Hohlraum with capsule* starter, which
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
   single beam the same way, or use the *Beam table* tab, which lists all of them. View ▸
   Beams ▸ Volumes draws the 5% contour of each beam along its f-cone, cut where it meets
   the target, so a beam that clips an entrance-hole lip or the capsule stands out.
4. **Compute the drive.** Choose Compute ▸ Drive (Ctrl + R), or color the target by a
   drive field such as View ▸ Color target by ▸ Incident x-ray flux. Either action
   computes the view factors on a worker thread, which takes seconds on the standard
   mesh. After that, every beam edit re-evaluates the drive immediately, because the view
   factors depend only on the target and the beam ports.
5. **Check P2/P0.** The *Drive* tab lists the capsule mode amplitudes ε₁…ε₄, the Legendre
   ratios ``P_l/P_0``, and the laser power accounting in the format of
   [`report`](@ref). The accounting gives the power absorbed in the wall, on the outer
   faces of the caps, and on the capsule. It groups the parts below 0.1% of the delivered
   power on one line and also lists the light that misses the target. For a foil, the tab
   lists the spot statistics instead. *Capsule θ–φ map* in the Drive properties, or View ▸
   Capsule θ–φ map, replaces the 3D view with the capsule flux map.

   On the starter at equal power per quad, which is an inner-cone fraction of 1/3, P2/P0
   starts near −15%. A static solve without cross-beam energy transfer or hohlraum
   dynamics is not balanced at a fielded cone fraction. The static P2/P0 for the N221204
   benchmark at 5.5 ns is −26%, and the shot is balanced by wavelength-detuned transfer,
   wall motion, the gold bubble, and closing entrance holes.
6. **Optimize.** Compute ▸ Optimization opens the optimization task, which sets the
   following:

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
   display and a Cancel button. The tab then compares the modes, the clipped power, and
   the capsule clearance before and after the run. It also lists every parameter against
   its bounds and marks each parameter that sits at a bound. *Apply result* writes the
   optimized pointing to the beam table, and the model tree marks the result out of date
   once the beam table changes.

   ![The Optimization tab after a run on the four cone aims, with z within ±2 mm and r within ±1 mm and the capsule and entrance-hole keep-outs on. The tab shows the modes before and after and the parameters against their bounds, and the capsule θ–φ flux map of the applied result replaces the 3D view.](assets/gui/optimize.png)

7. **Check clearance.** Compute ▸ Clearance computes the worst-case beam-to-hardware
   clearance over pointing, positioning, and focus errors. Compute ▸ TaLIS (NIF) checks
   the NIF target-configuration rules on the NIF beams. Both checks run in the background
   and color the beams by their worst status. The tree marks a result out of date when
   the beams or the target change afterward.

   ![The TaLIS rules checked on every NIF quad of the starter hohlraum. The report shows the rule-tolerance note, the per-rule summary, and every check with its margin, and the beams are colored by their worst status. On the optimized pointing, the eight 23.5° quads fail 3ω incidence on the wall. Their axes meet the wall at 69.9°, and the steepest ray in the f/7.9 cone of a quad is 3.6° steeper. VisRad's report measures incidence on that ray. The 48 review items are 3ω clearance at the entrance-hole edges.](assets/gui/talis.png)

8. **Save.** File ▸ Save session (Ctrl + S) writes the whole design, from the target to
   the analysis and view settings, to a `.briar` file. The file is a zip archive that
   contains the design as TOML and a copy of every CAD file the design loads (STL parts
   and VisRad workspaces), so it opens on another computer. File ▸ Save session without
   CAD files writes only the TOML (`.briar.toml`), which refers to CAD files by path, for
   CAD that should not travel with the design. File ▸ Open session (Ctrl + O), or
   `briareus design.briar`, opens either form and computes the results again on load.

   An opened design loads the CAD copies saved with it. When a source file has changed on
   disk since the save, the window offers the changed file in place of the saved copy,
   and the part properties can relink the file or load it again from the source.
   Briareus loads session files in the current format only. It rejects a file in another
   format version with an error that names the version found and the version supported,
   and it does not convert earlier formats.

   A session also contains the definition of each diagnostic it records, including CSV
   files (see the Diagnostics tab below), and its histories use those definitions
   wherever the session is opened. When a saved definition differs from the definition
   with the same id in the diagnostic directories, its chip shows a `*` mark. The chip's
   tooltip names the differing keys, and the chip's menu switches to the definition in
   the directories. After a save, the status line names the definitions that come from
   outside the built-ins or are not public, which the file then stores.

   Edit ▸ Undo (Ctrl + Z) and Redo (Ctrl + Y) step through every edit to the saved state
   in a single history. The history covers design edits, whether typed, chosen from a
   menu, loaded from a file, or applied from an optimization. It also covers loaded pulses
   and view changes: display modes, the cutaway, the beam drawing, hidden beams, and frame
   axes. An undo therefore reverts the last action, and a part's view state follows the
   undo of its rename. The camera, the selection, and the diagnostics added for a drive
   history are not undo steps, and undoing a view change leaves the target unchanged.

   A session also saves the window as it was left, so the session reopens the same way.
   The saved state includes the camera pose and projection, the view that the drive shows
   (the 3D view, the map, or the x-ray image with its camera), and the Time tab's chart.

Two further steps reuse the drive's view factors without computing them again. Compute ▸
X-ray image along the view renders an x-ray image of the target, and the *Time* tab
solves the drive through a pulse.

![An x-ray image of the hohlraum seen through its top entrance hole, 20° off the axis, beside the 3D view with the beams drawn as volumes.](assets/gui/xray.png)

![The Time tab after a drive history on the N221204 pulse shape. The chart plots the capsule radiation temperature, a synthetic Dante 1, and a₂/a₀ and a₄/a₀ against time, and the 3D view is colored by the history step at peak temperature.](assets/gui/time_history.png)

To design a backlighter, start from File ▸ New target ▸ OMEGA ▸ Backlighter foil, which
loads the OMEGA backlighter beams. The *Backlighter foil* starter consists of a foil part
with the foil role, 6 mm from TCC and facing it, and an absorbing sphere at TCC that
represents the main target. The drive then reports the mean and peak intensity of the
foil spot, its nonuniformity, and the fraction of the power inside the spot. The
optimization offers the foil-uniformity objective.

![A backlighter foil 6 mm from the target chamber center with the OMEGA backlighter beams, colored by the absorbed laser intensity. The 3D view faces the front of the foil, the foil face is shown beside it, and the spot statistics are in the Drive tab.](assets/gui/backlighter.png)

## The window

### Model tree

The left panel lists the target's parts, each with a swatch of its color in the 3D view,
so the tree also serves as the color key. A hohlraum part lists its pieces beneath it
(wall, caps, entrance holes, and diagnostic windows), followed by the capsule and the
other parts. The tree also lists the beams by group, quad, and beam, and the analyses
(drive, optimization, clearance, and TaLIS) with their state.

Select a node to select it in the 3D view and show it in Properties. Ctrl + click adds
components or beams to the selection, and Shift + click adds a range. Properties then
edits the selected items together, and the 3D view highlights them together. Esc clears
the selection, and a double click fits the view to it. A right click on a row opens a
menu with only the commands that apply to that row.

*Remove* deletes all selected parts, assemblies, frames, and windows as a single undoable
edit (`Controllers.remove_nodes!`). Removing an assembly also removes its contents.
Anything placed in a removed frame, such as a capsule in the frame of its hohlraum, stays
where it is and moves into the nearest remaining frame above. Beams aimed in a removed
frame keep their aim points, and removing every part leaves an empty target.

Participation in the calculations and drawing are separate settings. Each beam row shows
VisRad's 2 × 3 matrix of dots. The top row shows whether the 1ω (red), 2ω (green), and 3ω
(blue) light of the row's beams takes part in the calculations, and the bottom row shows
whether that light is drawn. A filled dot means on, a ring means off, and a pale dot means
on for some of the beams. A click toggles the dot for the row's beams, or for the whole
selection when the row belongs to it, and the beam properties show the same matrix as
check boxes.

3ω participation switches a beam on or off, and only beams that are on enter the drive,
the clearance check, and the optimization. Hide a beam to reveal the surface it
illuminates, or draw only its unconverted light to keep the beam out of the way. Neither
choice changes any result. The 1ω and 2ω calculation dots become active only after the
Drive properties set a power ratio for that color (see the Drive tab below).

For NIF quads and beams, the window draws the unconverted 1ω and 2ω light as
`unconverted_deposition` deposits it. For each beamlet, the drawing shows the
`nif_unconverted` footprint square at the 3ω best-focus plane, displaced toward the
beamlet's position in its quad, and the square beam converging to its focus. Outlines and
center lines are drawn as rays, and the converging beam as a volume. View ▸ Beams
switches the drawn 1ω light from the nominal footprint to the 10% contour used by the
TaLIS rules, or to that contour grown by the default errors and clearance
([`omega1_contour`](@ref)). This choice changes the drawing only.

![The beam matrix in the model tree. Each beam row shows 2 × 3 dots for 1ω, 2ω, and 3ω, with the top row for participation in the calculations and the bottom row for drawing. The properties of the inner quad Q15T show the same matrix as check boxes. With illustrative 1ω and 2ω power ratios of 5% each, the unconverted light of Q15T is drawn, with the outlines and center lines of each color as rays, while only its 3ω light takes part in the calculations. The rows for its group and for all beams show pale 1ω and 2ω drawing dots, because the light is drawn for one of their beams.](assets/gui/beam_matrix.png)

Each component has a box in its color that shows or hides it. The box fill shows the
display mode: solid for opaque, pale for semi-transparent, an outline for wireframe, and
empty when hidden. The context menu and Properties ▸ *Display* set the mode to opaque,
semi-transparent, wireframe, or invisible. A click in the 3D view selects through
semi-transparent and wireframe components to an opaque component behind them.
*Include in calculations* is a separate setting: a component left out is drawn as a gray
ghost and removed from the target, which becomes an open enclosure, and beams left out
are switched off.

### Properties

The right panel edits the selection. When the geometry or a check rejects a value, the
status line shows the reason. The pages contain controls and short status lines, and
tooltips give one-line hints. The analysis pages hold the settings and run controls for
the drive, the optimization, the clearance check, the placement sweep, and the TaLIS
rules.

An ⓘ beside a page title, a section heading, or a control shows such a hint on hover and
opens its explanation in the Help window when clicked (Help ▸ Help, F1). The Help window
is separate and resizable, and it stays open beside the design. It contains the
explanations by page, a search field, and the mouse and key bindings. Help ▸
Documentation opens this page.

![The Help window at the page for the placement sweep, with the explanations behind the ⓘ marks listed by page and a link to this documentation.](assets/gui/help.png)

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

The Insert menu, and the Target page, add spheres, disks, washers, rectangles, cylinders,
cones, bare hohlraum parts, and STL meshes, placed at TCC. Insert also adds diagnostic
windows in the wall of the selected hohlraum part, assemblies of the selected parts, and
frames. From a script, `insert_starter!` adds the parts of a starter to an existing
design.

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
which is the chamber frame, the frame of another part, or an end or window frame of a
hohlraum part. The frame of a part has its origin at the part center and its z axis along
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
step names what it fixes.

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
workspace. A VisRad rectangle, sphere, or cylindrical hohlraum retains the VisRad element
grid unless the part is given an element size.

Target ▸ Prepare CAD target guides the preparation of a target fabrication export:

1. *Orient and split* lists the STL parts with their facets and connected pieces
   ([`connected_pieces`](@ref)). It splits each part with several pieces into one part
   per piece, as members of an assembly named after the original part.
2. *Detect cavities, foils and hardware* suggests roles from the geometry
   ([`cad_roles`](@ref)). It identifies the cavities with the parts that bound them, a
   round closed part as the observed capsule, a sheet as a backlighter foil, and the rest
   as hardware. Cavity detection searches from the target center and from the center of
   each enclosing part, so it finds each halfraum of a pair.
3. *Assign roles and preview curvature fits* applies the suggested roles and fits a
   sphere to a CAD capsule. It lists the cylinders, cones, spheres, and tori that the
   drive fits to each part with a role ([`curved_components`](@ref)), with the share of
   the part area left flat.

The suggestions are heuristics, and each role can be changed afterward in Properties.

#### Part roles

The *Role* of a part marks it for the analyses and leaves the part name unchanged:

- *Observed* marks the surface whose x-ray drive is analyzed, one part at a time. A sphere
  provides the capsule modes, θ–φ map, and keep-out that the drive and the optimization
  use. A flat face, such as a rectangle or disk for a package face or an opacity sample,
  gets a map of its incident flux, together with the mean, range, and RMS nonuniformity,
  but no capsule modes. In the calculations, a sphere fitted to a CAD capsule
  (`fit_sphere`) replaces the capsule, so a fill tube does not count.
- *Backlighter foil* marks a flat part or a mesh as a foil.
- *Wall* marks a re-emitting cavity surface. The surface enters the wall temperature of
  the drive history, and the clearance and TaLIS checks treat it as a surface that the
  beams land on, as for the wall of a hohlraum part.
- *Thin film* leaves the part out of the drive cavity (see CAD workspaces and large
  targets below).

Any number of parts can be foils or walls. Choose the *active foil* with *Active foil* in
the Drive properties, or with the check box in the part properties, which appears when
there are two or more foils. The drive and the optimization use the spot statistics,
map, and objective of the active foil, and the sweep checks its line of sight and
captured power. The clearance and TaLIS checks treat every foil as a surface that the
beams land on. The model tree marks the foils, and the active one among several.

#### User frames

The Frames folder in the model tree contains user frames. These are named frames without
geometry, placed like parts by origin, axis angles, rotation, and placement steps, in any
frame. Insert ▸ *Frame*, or *Add frame* on the folder page, places one in the selected
frame. Parts can be placed in a user frame, beams can aim in it, and a sweep can step it,
as with the frame of a part. When a frame is removed, everything placed in it stays where
it is.

A *port frame* has its origin at TCC and its z axis toward a port ([`port_frame`](@ref),
VisRad's diagnostic-port axis). Add one on the folder page for a port of the beam table or
for a NIF quad at the angles of [`port_angles`](@ref)`(:nif, quad)`. Only its roll is
editable. Tools ▸ *Coordinate transform* converts the coordinates of a point or direction
from one frame to another ([`transform_point`](@ref)), in Cartesian, cylindrical, or
spherical form, and *Create frame* makes a user frame at the result. The 3D view draws
the axes of the selected frame (x red, y green, z blue, with its name) and the axes of
the frames switched on in their page or menu.

#### Beam pages

The beam page edits the aim, defocus, power, and on/off state of the selected group,
quad, or beam, or of any Ctrl-selected set, and shows where the axis lands. The aim is
given relative to the ports (z, r, and a tangential offset), or as a common aim point
(x, y, z) in the *Aim frame* of the beams, as VisRad points a cluster at a reference
point. The aim frame is the chamber, a user frame, a part, or an end (its entrance hole
and cap) or a window of a hohlraum part, listed after their part.

The beams keep their coordinates in the aim frame when it moves or turns, so an aim
0.3 mm off the center of a foil stays 0.3 mm off it. The coordinates also survive a
rename of the part or a change of its role. *Aim at the frame's center* points the beams
at the frame center, which for a part is its centroid. The OMEGA backlighter beams aim in
the frame of the active foil, and *Look along beam* views the target from the beam port.

Beams belong to groups, as in VisRad's clusters. The group of a beam is its cone by
default, or any named set such as "backlighter". Move beams to a group with *Move* in
the *Group* section of the beam properties, or with *Move to a new group…* in the
right-click menu of the tree. A group is edited, switched, and optimized as a unit, and
its members keep their cone for the laser–plasma models.

A NIF quad held as one beam splits into its four beams, each with a separate port and a
quarter of the power, so that the laser deposition is computed per beam. Split or merge
quads from the right-click menu of a row, from the *Quads* section of the beam
properties, or from the Beams menu, for one quad, the quads of a group, or every quad.
The quad remains the unit of pointing and power either way. Its row edits its beams
together, and the radial and tangential aim offsets are measured in the port azimuth of
the quad ([`GroupPointing`](@ref)'s `unit = :quad`).

The beams of a quad with equal values therefore share one aim point, which matches the
aim of the unsplit quad to under a micron. The mean of the four ports of a quad matches
the quad port to 0.004°. Measured in the azimuth of each beam instead, the aims of a
23.5° quad would land 0.2 mm apart per mm of aim r. The cone and quad rows, the 192-beam
preset, and the per-cone or per-quad optimizer all keep one aim point per quad, so point
the beams of a quad apart only from their individual rows.

A click on one beam of a quad in the 3D view selects the quad while its row is collapsed
in the tree. Rows of whole quads give the power per quad (`Controllers.power_unit`), so a
split leaves the numbers in the Beam table unchanged.

#### Facility page

Beams ▸ Facility, or the Beams properties, selects NIF, OMEGA, OMEGA EP, or Other. The
facility determines the beams, the presets offered, the instruments that the Diagnostics
tab lists, and the checks. The TaLIS rules apply to NIF only. Loading the first preset of
a facility replaces the preset beams of another facility. OMEGA EP and Other have no
built-in set, so selecting either removes the preset beams of the previous facility, and
a beam table must then be imported.

Imported beams are kept when the facility changes. The NIF presets are quads or beams at
illustrative example cone aims. In the holes of a frustraum, the preset aims are derived
from those cone aims to keep the spot of each cone at the same fraction of the wall
height, where the hole allows. The OMEGA presets are the hohlraum and backlighter sets.

### 3D view

The center canvas navigates like a CAD tool:

- The wheel zooms toward the point under the pointer.
- A left or middle drag orbits about the selection or the point under the pointer.
- A right drag, Shift + drag, or Ctrl + middle drag pans the view.
- A click selects a component or beam, and a double click fits the view to it.
- `f` fits everything, and the arrow keys orbit by 15°.

The near and far clipping planes track the eye, so no geometry is clipped however close
the view. The View menu contains the standard views, perspective or orthographic
projection, turntable (z up) or free rotation, the cutaway, Look from port (the port of a
beam or any θ, φ), and Look from diagnostic. Switching turntable rotation back on levels
a view that free rotation has rolled. File ▸ Save view as image saves the view, and
Help ▸ Mouse and keys lists the bindings.

#### Diagnostic lines of sight

View ▸ Look from diagnostic lists the facility diagnostics whose definitions give a line
of sight (`sight_line`). The view turns to look along the chosen line from the
instrument. The window selects the hardware that enters the line-of-sight volume within
the target positioning error and names it in the status line, together with the observed
parts. It also draws the outline of the volume: the field of view at the center of the
view and the generators toward the optic, either a cone to the pinhole or a cylinder.

The diagnostic image (`sight_image`) is laid over the geometry in the plane through the
center of the view, with one square per pixel of an orthographic image along the line of
sight. The image shows the drive field that colors the target, on the color scale of the
target, or otherwise the drive radiosity as a synthetic x-ray image. Without a drive, it
marks where the observed surface and the foils are visible, and the status line gives
that visible area as projected along the line of sight. A radiography line is drawn the
same way, so its image is the silhouette of the parts that it crosses. View ▸ Clear
diagnostic overlay removes the outline and the image.

#### Placement triad

A placement triad appears on the selected part, piece, or assembly, aligned with the axes
of the frame it is placed in (Properties ▸ *Placed in*). Drag an arrow to move the part
along that axis in whole multiples of the *Move along* step. Drag a square, one between
each pair of arrows, to move the part in that plane as a single move, with each component
in those steps. Drag a ring to turn the part about that axis, through the part origin, in
15° steps, and hold Ctrl at the press to snap to a tenth of either step.

The handle under the pointer is drawn brighter and thicker. While dragging, the view
previews the moved parts and the beams aimed in their frames. The release makes one edit
(`nudge_part!` or `turn_part!`, the same edits as the *Move along* buttons) that undoes as
a unit, so the placement stays parametric and the beams aimed in the moved frames follow.
A press on a handle that is released without moving acts as a click. The triad is hidden
when nothing, several items, or a beam is selected.

#### Cutaway

The cutaway is a pie slice or a section plane through the chosen components. The context
menu of the Cutaway button offers presets, the list of components to cut, and *Cut
settings…*. A slice has a center azimuth and a width about the x, y, or z axis,
optionally bounded along that axis. A section plane removes the side its normal points
to.

The plane normal is a preset (x, y, z, or toward the view), typed port angles θ and φ, or
a typed vector. The port angles follow the Briareus convention, with θ measured from +z
and φ from +x toward +y. The plane passes through a typed point, TCC by default, shifted
along the normal by an offset slider. *Flip* selects the other side of the same plane. A
plane can also come from the geometry:

- *Through* the selected component places the point at the component centroid and, for a
  flat component such as a window, foil, or disk, uses its mean normal.
- *Facing it* turns the normal toward a direction, either a beam port picked from the
  table or typed θ, φ.
- *Containing the line of sight* lays the plane along the line from TCC, or from the
  centroid of the selected component, toward that direction, turned about the line by a
  rotation slider. At 0° the plane is vertical, and at 90° it contains the horizontal
  perpendicular to the line. This plane gives the section through a diagnostic window
  along its view, and the cut halves the window along the diagnostic line of sight.

The session saves the plane, its point and offset, and the line and rotation. Cut
components are clipped exactly at the cut, without removing whole elements. The planes
that bound the removed region split each triangle, the pieces outside that region keep
the color of their element, and the cut edges are outlined. A slice narrower than 180°
removes the intersection of two half-spaces, so the remaining region is a union that a
single set of GPU clip planes cannot express. Splitting the triangles also keeps picking
and the outline exact.

![Display modes and a bounded sector cut on the starter hohlraum, colored by the incident x-ray flux. The top cap is drawn as a wireframe (its Display setting in Properties) and the bottom cap semi-transparent, and a 120° slice of the wall toward the view is removed between z = −3 mm and z = 3 mm, clipped exactly at the cut.](assets/gui/display_cut.png)

![A round diagnostic window 2 mm across in the wall at φ = 90°, z = 0, cut by the plane that contains its line of sight from the window centroid along θ = 90°, φ = 90°. At a rotation of 0° this is the vertical plane with normal −x, so the cut halves the window along the line. The drive, computed again with the window, deposits 4.47 TW (1.17%) of the 384 TW delivered on the window.](assets/gui/cut_plane.png)

![The Cut settings popup for that plane, with the normal θ = 90°, φ = 180° (the vector −1, 0, 0) through the window centroid at (0, 2.83, 0) mm, the offset slider, and the direction θ = 90°, φ = 90° whose line from the selected component the plane contains.](assets/gui/cut_settings.png)

#### Beam drawing and target coloring

Beams are drawn as rays or as volumes. A ray runs along each beam axis from the lens side
to the surface it reaches, with the aim point marked. Beams are colored by group, by
their worst clearance or TaLIS status in the colors of the tree, or by their
rules-of-engagement tier (see the Outages tab below).

The target is colored by component, by absorbed laser intensity, by x-ray radiosity, or
by incident x-ray flux (W/cm²), and a drive coloring computes the drive when it is
missing. For a design imported from a VisRad workspace that saves its laser deposition,
the coloring *Absorbed laser, Briareus − VisRad* shows the absorbed-intensity difference
on a diverging scale. The VisRad values are resampled onto the mesh of the window. The
Drive tab of such a design adds an *Against VisRad* table, which lists per object the
absorbed laser power from both codes and the area-weighted rms, largest difference, and
correlation of the absorbed flux. These are the laser rows of [`compare_visrad`](@ref),
with VisRad resampled ([`visrad_residuals`](@ref)).

Two further views share the canvas. One is the capsule θ–φ flux map, the face map for a
flat observed face, or the foil face for a foil. The other is an x-ray image (Compute ▸
X-ray image along the view, `xray_image!`) that shows the radiance of the surfaces along
the direction of the 3D view. The image keeps the framing of the 3D view and passes
through transparent apertures, so a hohlraum is imaged inside through its entrance holes.
The image updates with the drive as beams are edited, and View ▸ Map or image beside the
3D view shows either view in a second canvas next to the target.

### Results

The bottom panel holds the results tabs described below.

#### Beam table tab

The *Beam table* tab lists every cone, quad, or beam with its pointing, defocus, power,
on/off state, and the frame that holds its aims, and it edits them in place. Click a
column heading to sort the rows, click it again to sort in descending order, and click a
third time to restore the table order. Sorting changes only the display order, and the
order of the beams in the design and the session is unchanged.

#### Drive tab

The drive computes the view factors on a worker thread once per target and beam ports,
and beam edits then re-evaluate the drive immediately. The *Drive* tab shows the capsule
mode amplitudes and ``P_l/P_0``, the foil spot statistics, and the laser power
accounting. To write a VisRad benchmark kit for the same case, call
[`write_visrad_kit`](@ref) from a script.

The Drive properties take the unconverted 1ω and 2ω power as fractions of the 3ω power of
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
the Diagnostics tab. The tab offers the following charts, drawn in the colors of the
tree:

- *Pulses* plots the power of each group and the total, in TW.
- *Drive history* plots the Tᵣ of the capsule and of each recorded diagnostic
  ([`dante`](@ref)) in eV, with a₂/a₀ and a₄/a₀ in % on the right axis. For a flat
  observed face, it plots the face Tᵣ from the area-mean flux, with the RMS nonuniformity
  and the peak and lowest flux relative to the mean on the right axis.
- *Energy* plots the laser energy delivered by each time and where it went, in kJ
  ([`energy_budget`](@ref)).
- *Irradiance* plots the unconverted-light checks described below.
- *Retune* plots the latest retune before and after (see Retuning to a reference drive
  below).

On the *Irradiance* chart, *Run checks* computes the irradiance histories of the
unconverted 1ω and 2ω light on the drive target ([`unconverted_history`](@ref)). The
histories use the ratios set in the Drive properties, on the beams whose light takes
part, plus the prepulse. The chart plots the peak on each part against the plasma
threshold on a log axis, with the 3ω peak on the active foil. Above the chart, one line
per check reports pass or fail.

*Specular* ([`specular_check`](@ref)) passes when every surface part stays below the
threshold and otherwise reports the first crossing ([`threshold_crossing`](@ref)). On a
target with a foil, *Pre-plasma* ([`preplasma_check`](@ref)) compares the onset of the
unconverted light on the foil with the arrival of the 3ω light at the foil, from
[`irradiance_history`](@ref). The Drive properties set the prepulse and the threshold.
The prepulse is a 1ω and a 2ω power per beam, flat over a window from −5 to 0 ns by
default (the `prepulse` keyword of `drive_history`, which the drive history and the
retune also use). The threshold is 10⁸ W/cm², the NIF User Guide's guideline for plasma
onset on a metal, used as an engineering default.

The row under the chart sets what the 3D view shows. *Beam powers* shows the drive at
the powers set on the beams. *Drive history* shows one history step, chosen with the
slider or by a click or drag on the chart, on one color scale for the whole history.
Scrubbing through the steps computes nothing.

A beam, pulse, or target edit marks the history out of date. File ▸ Export results
writes a current history together with the drive (`Controllers.export_history`). The
export contains the drive, the energy, and each recorded diagnostic against time, the
per-element fields at every step, and the images from the imagers.

#### Diagnostics tab

The *Diagnostics* tab lists the synthetic diagnostics that a drive history records, by
category: x-ray power, x-ray imagers, and radiography. *Add ▾* lists the instruments in
each category at the facility of the session. They come from the diagnostic directories
([Diagnostic definitions](reference/diagnostics.md)) and from the definitions saved with
the session. The directories are the built-ins followed by the directories set in
Diagnostics ▸ Diagnostic directories…, which persist for later sessions. The dialog for
the directories lists the problems found in the definitions ([`check_diagnostics`](@ref)),
and Diagnostics ▸ Refresh loads them again.

Each instrument appears once, however many definitions it has. Its definitions share an
`instrument` key, as the Dante 1 channel sets of several years and shots do. Each
instrument is recorded in one configuration, which can be changed from the menu of its
chip (right click or double click). A new session records NIF Dante 1. An instrument that
cannot be built cannot be added, as with Dante 2, whose channels are not public.

*X-ray power* charts the Tᵣ of each recorded diagnostic, with the intensity toward it in
TW/sr on the right axis. *X-ray imagers* shows the history images of each imager one at a
time, at the time cursor or for the whole recording (time-integrated, or one frame per
gate), and opens a chosen image in the main image view. On a target with closing entrance
holes, a line of sight through a lip is weighted by the open fraction of the lip at each
step, so the images dim behind the lip as it closes. Radiography definitions are listed
but do not record anything yet.

![The Diagnostics tab on its x-ray imagers after a drive history. The tab shows the categories with the number recorded in each, the recorded instrument as a chip, the history images of the lower SXI in a list, and the image chosen beside it.](assets/gui/diagnostics.png)

#### Optimization tab

The *Optimization* tab holds the free parameters, objective, and limits described in the
first session. A capsule keep-out ([`SphereKeepOut`](@ref), on by default) penalizes a
worst-case beam envelope that reaches the capsule, and an entrance-hole keep-out
([`ApertureKeepOut`](@ref)) penalizes one that reaches the hole rims. The aims are free
either in the chamber, as the z, r, and tangential offset of [`GroupPointing`](@ref), or
in the aim frame of each beam, as the u, v, and w of [`FramePointing`](@ref).

In the foil frame, u and v run across the face and w along the normal. A group shares one
point in its frame, so the common point of a group converged on a foil moves across the
foil face. The run stops at the iteration or evaluation limit, whichever comes first.
After a cancel, the window keeps the best design found before the cancel.

#### Clearance tab

The *Clearance* tab computes the worst-case beam-to-hardware clearance
([`clearance`](@ref)) over pointing, positioning, hardware, and focus errors on the
chosen components. It shows progress per batch of beams and a Cancel button, and after a
cancel it keeps the beams already checked. The rows are colored pass, review, or fail,
and the tab lists the closest beam per component. The rows export as CSV
([`write_clearance_csv`](@ref)).

The Clearance page also maps the shot keep-outs onto a sphere centered at target chamber
center ([`corridor_map`](@ref)) with a configurable radius. The sphere is blue where 3ω
light crosses it, vermilion in 1ω light, and purple in the line of sight of a ticked
diagnostic. The open region, where new hardware such as stalks and shields fits, is
green, or yellow where its margin is below the tight threshold of the TaLIS page. The map
uses the errors of the clearance check and the rule tolerance of the TaLIS checks, and a
status line gives the open share of the sphere and the widest margin with its direction.

When the map is switched on from a closer view, the camera zooms out to frame the sphere.
For a slice through the mounting zone, a plane through a point, with a configurable
normal and half-width, replaces the sphere. The Clearance tab draws the map flat, either
as the two hemispheres on disks with the polar angle measured from each center (as
[`corridor_map_svg`](@ref) draws them) or as the plane on a square. Export SVG writes that
drawing ([`write_corridor_map_svg`](@ref)).

With *Shadowed by the target* (on by default), the target parts shadow the keep-outs.
Where every line of light that reaches a sample, through the focal spot and within the
f-cone, meets a part on the way from the lens, that beam does not keep the sample out.
Where no keep-out remains, the sample is drawn gray, and the status line gives the share
of the surface where the target shadows a keep-out and the share it leaves open. The map
is marked out of date when the beams, the ticked diagnostics, the target, or a setting
changes, and the session does not save it.

#### Sweep tab

A placement sweep ([`placement_sweep`](@ref)) steps a part, or the foil of a backlighter
target, through a range of shifts along an axis of any frame. The parts placed in its
frame and the beams aimed in those frames move with it. A worker thread checks each step
for the following:

- the clearance, with the components, envelope, and errors of the clearance check;
- the line of sight from the foil through an object, by default from the foil center
  through the object center ([`line_of_sight`](@ref));
- the minimum beam power fraction captured by the foil;
- optionally, the pointing re-optimized with the optimization settings, warm-started from
  the previous step when the aims are free in their frames.

The default quick sampling keeps each of the many steps of a sweep short. The table lists
the minimum clearance at each step and where it occurs, the failing and review pairs, the
line of sight, and the captured power. The chart plots the minimum clearance and the
blocked fraction of the line of sight against the shift.

Instead of a shift, the sweep can step a number in one of the placement steps of the
part, such as a distance, an angle, or a coordinate, set with *Sweep…* on the step
heading. Every part whose frame changes, including the parts facing it, then moves
rigidly with it at each value. A click on the chart or a row selects a step, drawn as an
orange ghost of the moved parts beside the design. *Apply step*, or a double click, moves
the part there as a single undoable edit, with the re-optimized pointing when the sweep
re-optimized. The sweep is marked out of date when the design or a setting it used
changes.

![A placement sweep of the backlighter foil along its front normal, in 1 mm steps from 2 mm farther from the target chamber center to 2 mm nearer, which places the foil 8 mm to 4 mm from it. The sweep runs the clearance check, the line of sight from the foil through the main target, and the power the foil captures. The minimum clearance falls from −1.130 mm to −1.901 mm (beams B35 and B36 on the main target), the line of sight stays clear, and the minimum beam power fraction captured by the foil drops from 95.62% at zero shift to 63.50% at +2 mm. The step at +1 mm is selected.](assets/gui/sweep.png)

#### Outages tab

*Scan outages*, in the Beams properties or the Outages tab, runs the beam rules of
engagement on the drive of the design with the default criteria
(`Briareus.roe_default_criteria`, engineering defaults). It colors each beam by tier:
green for a beam that may drop, amber for one whose loss needs approval, and red for one
whose loss delays the shot. A selected beam shows the criterion that binds it and its
quad, with the score and the thresholds. The *Outages* tab draws the chamber port map of
the scan ([`port_map`](@ref)), with each quad or beam in its tier color on two polar
disks, one per hemisphere.

Click a mark to add it to a hypothetical outage, and click it again to remove it. The
table beside the map scores the picked units together against every criterion of the
scan ([`roe_outage`](@ref)), so three or more units dropped together are checked before
the shot.

#### TaLIS tab

The *TaLIS* tab runs the NIF target-configuration checks ([`talis_check`](@ref)). They
cover 3ω capture, incidence, and clearance, 1ω clearance and unconverted-light
management, and the TAS stay-in zone. The checks run on the chosen capture components,
checked components, and diagnostics. Diagnostics are checked for 3ω clearance and kept
10–25 mm from 1ω light.

The settings include the rule tolerance and how it becomes a distance: measured from the
target chamber center, from the aim point of the beam, the larger of the two, or from a
given point. The error stack and sampling match the clearance check. The report shows
the notes and a per-rule summary beside every check, colored by status with its margin,
with a draggable split between the two. Each note takes one line, and the whole note
shows on hover.

The notes start with what the tolerance represents, then give the per-rule summary, the
error set, the checks not evaluated, and the requirements out of scope
([`TALIS_OUT_OF_SCOPE`](@ref)). A report is marked out of date when the target, the
beams, or any setting it used changes. [`write_talis_csv`](@ref) exports the report as
CSV, and the file header lists the settings, the checks not evaluated, and the
requirements out of scope.

With the 1ω rules on, the check also records the 1ω verdict for every facet of the
checked hardware ([`omega1_disposition`](@ref)), and *Color target by* shows it in two
modes. *1ω disposition* draws clearing hardware in gray and hardware in a footprint that
scatters by its curvature in bluish green. It draws hardware that is tight, that clears
only by its reflection, or that needs review in amber, and failing hardware in
vermilion. *1ω clearance margin* draws the worst-case margin on a scale of ±5 mm about
zero.

*Tight below* sets the margin up to which clearing hardware counts as tight. A check box
draws the curved hardware as clear, which leaves only tight, review, and failing hardware
colored. Both settings change the drawing only. In a 1ω color mode, a click on a facet
gives its verdict, margin, beamlet, radii, and port angle in the status line. The same
verdict appears as a label beside the pointer while it rests on a facet, one clause per
line.

Click a report row to put it under inspection, and click it again to release it. For a
1ω row, the 3D view then shows only the nearest side of the 1ω beamlet that sets the
margin. The view draws the outline of its 10% contour, the worst-case clearance plane as
a translucent sheet, and the caliper from the hardware point to the contour, and the
terms of the margin show on hover. For a management row resolved by reflection, the view
also shows the incident and reflected rays, the direction to the threatened port with a
ring around it, and the cone that open ports must stay outside. The hover text gives the
port angles.

*Daylight view* turns the camera down that beamlet in orthographic projection, so the
visible gap is the transverse distance that the rule measures. *Grazing view* looks along
the nearest side with the beam running up the view. *Pinch* adds the nearest side of every
other beam whose 1ω margin to the same part is below the tight threshold, which shows the
beams that close in on a part without drawing their full 1ω volumes. With a 1ω row
selected, the tab also draws the plane across the beamlet through the hardware point
([`omega1_slice`](@ref)). The slice shows the 10% contour, the dashed worst-case square,
the hardware cross-section, and the caliper with its length.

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
  progress display. File ▸ Export VisRad workspace writes the beams back into a copy of
  the imported workspace ([`write_visrad_workspace`](@ref)).
- **Results.** File ▸ Export target as STL writes the components in the calculations in
  mm ([`write_stl`](@ref)). File ▸ Export results writes the per-element laser,
  radiosity, and flux of the drive, the power per component and per beam, and the capsule
  modes as CSV ([`write_results`](@ref)), together with the session that produced them.

### Retuning to a reference drive

Compute ▸ Retune to a reference drive takes the pulse table of a reference shot that
fired every beam in the table. It retunes the powers of the enabled beams at each step of
the drive history to restore the reference drive ([`retune_drive`](@ref)), within a
limit relative to the reference powers and optionally staying near them. The steps are
the table times, the prepulse window, and the zero-power steps between them, and the
power is zero where the reference fires no 3ω light. The disabled beams model the beams
lost on the shot. The restored quantity depends on the target:

- for an observed sphere, its level and modes through l = 4 ([`CapsuleModes`](@ref));
- for an observed flat face, the incident x-ray flux over its elements, and therefore its
  mean, RMS nonuniformity, and peak-to-mean ratio ([`FaceFlux`](@ref));
- without a radiation model, the absorbed 3ω irradiance of the active backlighter foil
  within the spot radius of the drive ([`FoilIrradiance`](@ref), laser only).

The retune writes the new pulses as a pulse table. For a capsule, the dialog reports the
worst-time change in mode 1 and Tᵣ before and after. For a face or a foil, it reports the
worst RMS and the worst departure of the mean from the reference mean, before and after.
The *Retune* chart in the Time tab plots the power of each group on the reference and
retuned pulses, with ε₁ before and after for a capsule. For a face or a spot, it plots
the RMS (before, after, and reference) and the departure of the mean from the reference
mean (before and after).

### CAD workspaces and large targets

A CAD workspace can contain hundreds of thousands of facets, most of them mounting
hardware far from the target. On import, a CAD part that extends farther than twice the
farthest aim point of the beams that the workspace fires is drawn only, from the facets
of its file without remeshing, and is left out of the calculations. The status line names
these parts, and *Include in calculations* restores one. When most of the beams are off,
the beams that the workspace switched off are not drawn (View ▸ Beams ▸ Show beams that
are off).

When a VisRad workspace with CAD parts is imported, its drive runs on the cavity around
the target chamber center. The *Cavity* section of the Drive properties switches the
cavity on or off and sets its point ([`Briareus.enclosure`](@ref)). The cavity consists
of the elements that bound the free space around the point, without the outer faces of
the assembly. A thin film modeled as a solid that would seal the point into a pocket,
such as a capsule tent, is detected and left out, and the Drive properties list what the
cavity kept of each part.

The cavity view factors are balanced once aperture parts that face into the cavity close
its entrance holes and under 1% of its rays leak (`CAVITY_MAX_LEAK`). A target whose
x-ray view factors would not fit in half the memory (`radiation_size`, about 160,000
elements on 32 GB) gets only the laser deposition, and the status line gives the reason.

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

`briareus` returns its session (a `DesignSession`) when the window closes, and the
controllers in `BriareusGUI.Controllers` run the steps of the window from a script
without a window. Text-field setters (`edit_*`) take the text of the field. When the
geometry or a check rejects the value, they return `false` and store the reason in the
`error` field of the controller.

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
time_chart(sess, :drive)                         # what the Time tab plots (also :pulses, :diagnostics, :energy, :irradiance, :retune)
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
record!(sess); undo!(sess)                       # undo/redo steps (a window records them itself)
```

The `dev/gui_screenshots.jl` script in the repository produces the screenshots on this
page. It drives the real window through the same callbacks as the menus.

## The boundary with Briareus

The application calls the exported functions of Briareus and a short list of internals
that it reaches through one submodule. A test of the application fails when the
application source refers to any other private name in the core.

```@docs
Briareus.GUIAPI
```
