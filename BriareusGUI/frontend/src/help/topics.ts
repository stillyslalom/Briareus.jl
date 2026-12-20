// The window's Help contains one entry per topic, grouped by page. The Help window shows
// the pages, and an ⓘ shows its topic's `tip` on hover and opens the Help window at the
// topic on a click.
//
// In each entry, `tip` is one short line for the hover. `text` is Markdown written for a
// user who is stuck. Use short sentences with one idea each, lists for steps and choices,
// and the control name in bold where it helps to find the control. Describe what a
// control does and when to use it, and leave derivations and sources to the documentation.

export interface HelpItem {
  key: string;
  title: string;
  /** One line for a hover. */
  tip?: string;
  /** The explanation, as Markdown. */
  text: string;
}

export interface HelpPage {
  key: string;
  title: string;
  items: HelpItem[];
}

// Trim each line of a text block written with the code's indentation, so that Markdown
// finds paragraphs and list items at the left margin.
const md = (s: string): string =>
  s
    .split("\n")
    .map((line) => line.trim())
    .join("\n")
    .trim();

export const pages: HelpPage[] = [
    { key: "start", title: "Getting around", items: [
        { key: "start.layout", title: "The window",
          tip: "Model Tree, 3D view, Properties, and the bottom tabs",
          text: md(`
            - **Model Tree** (left): the target's parts, frames, beams, and analyses.
            - **3D view** (center): the target and the beams.
            - **Properties** (right): the settings for the selection.
            - **Bottom tabs**: the **Beams** table, then one tab for each analysis's results.

            Nothing has to be done in a fixed order. An analysis that no longer matches the design is marked out of date; run it again when needed.

            Drag a tab to rearrange the panes. **View ▸ Reset layout** restores the default arrangement and leaves the session unchanged.`) },
        { key: "start.select", title: "Selecting",
          tip: "Click to select; Ctrl or Shift + click for several; Esc clears",
          text: md(`
            Click a row in the Model Tree, or an object in the 3D view, to select it. Its settings appear in Properties.

            - **Ctrl + click** adds a row to the selection or removes it.
            - **Shift + click** in the tree selects the range from the selected row.
            - **Esc**, or a click on empty space in the 3D view, clears the selection.

            Selection is restricted to one item kind at a time: parts with parts, beams with beams, and frames with frames. The 3D view highlights everything selected. Edits in Properties, right-click commands, and Remove apply to all selected items.

            With several parts selected, Properties shows the settings that every part has. A setting whose value differs among the parts shows **mixed**.`) },
        { key: "start.keys", title: "Mouse and keys",
          tip: "Navigation and keyboard shortcuts",
          text: md(`
            **3D view**

            - Wheel: zoom toward the pointer.
            - Left or middle drag: orbit about the selection, or about the point under the pointer.
            - Right drag, Shift + drag, or Ctrl + middle drag: pan.
            - Click: select. Ctrl + click: add or remove. Esc: clear the selection.
            - Double-click: fit the view to the clicked object. Right-click: open the clicked object's commands.
            - G: move the selected part with the triad.

            **Charts and images**

            - Wheel: zoom. Drag: zoom to a box. Double-click: restore the view.

            **Keyboard**

            - Ctrl + K: search the commands, parts, beams, ports, and diagnostics.
            - Ctrl + Z, Ctrl + Y: undo, redo.
            - Delete: remove the selected parts, assemblies, frames, and windows.
            - Ctrl + S, Ctrl + Shift + S, Ctrl + O: save, save as, open a session.
            - Ctrl + R: compute the drive.
            - [ and ]: step the drive history back and forward.
            - Ctrl + B, Ctrl + I, Ctrl + J: collapse or expand the left, right, and bottom panes. Shift + Space collapses or expands all panes.
            - F1: open Help in a separate window.

            In the Ctrl + K search, physics terms such as *intensity*, *Tr*, or *P2* also find the matching commands.`) },
        { key: "start.turntable", title: "Turntable orbit",
          tip: "Keeps z up while orbiting",
          text: md(`
            With **View ▸ Turntable orbit**, the view orbits about the chamber's z axis, which stays vertical on the screen. It is on by default.

            When turned off, the view rotates freely about the screen axes and can roll. Turning it back on levels the view so that z points up again.`) },
        { key: "start.files", title: "Sessions and exports",
          tip: "Saving the design and writing results",
          text: md(`
            - **File ▸ Save session** writes the whole design (.briar), including the target, beams, settings, and CAD files that it uses.
            - **Save session without CAD files** refers to the CAD files by path instead.
            - **Export results…** writes the drive to a folder: fields per element, power per part and per beam, capsule modes, and a copy of the session.

            With a current drive history, Export results also writes the history:

            - drive, energy, and recorded diagnostics against time (history.csv)
            - fields per element at every step
            - imager images

            An image open in the X-Ray Image plot tab is also written.`) },
        { key: "start.docs", title: "Documentation",
          tip: "Opens the documentation page for this window",
          text: md(`
            **Documentation** opens the Desktop application page of the Briareus documentation: a first session, every panel, and the methods behind the numbers.`) }
    ] },
    { key: "target", title: "Target", items: [
        { key: "target.new", title: "New target",
          tip: "A ready-made target with its facility's beams",
          text: md(`
            **File ▸ New target** replaces the target with a ready-made one and loads its facility's beams.

            **NIF**

            - *Hohlraum with capsule*: a cylindrical hohlraum with two entrance holes and a capsule.
            - *Frustraum with capsule*: the same with a frustraum wall.
            - *Halfraum pair with shock tube*: two halfraums facing each other across a package.
            - *Opacity halfraum*: one halfraum with a sample in its open end.

            **OMEGA**

            - *Backlighter foil*: a foil 6 mm from a sphere that represents the main target.

            **Empty** starts with no parts. Use the **Insert** menu to add parts.

            The dimensions are illustrative mock-ups and do not represent any facility design. Imported beams are preserved.`) },
        { key: "target.insert", title: "Inserting parts",
          tip: "Insert adds a part, window, assembly, or frame",
          text: md(`
            The **Insert** menu adds these items to the target.

            - **Part**: sphere, disk, washer, rectangle, cylinder, cone, bare hohlraum, or mesh from an STL file.
            - **Diagnostic window**: an opening in the selected hohlraum's wall.
            - **Assembly**: a group of the selected parts.
            - **Frame**: a named origin with axes.

            A new part appears at the chamber center (TCC), selected. Set its size and position in Properties.`) },
        { key: "target.remove", title: "Removing",
          tip: "Remove deletes everything selected",
          text: md(`
            Select parts, assemblies, frames, or windows, then right-click ▸ **Remove** (or press Delete). Everything selected is removed as a single undoable edit, and Undo restores it.

            - An assembly is removed with its contents.
            - Parts placed in a removed part's frame retain their positions and move to the parent frame. For example, a capsule whose hohlraum is removed is placed at TCC.
            - Beams aimed in a removed frame retain their aim points.
            - A hohlraum's pieces (wall, caps, entrance holes) cannot be removed; hide them or change the hohlraum's ends instead.`) },
        { key: "target.mesh", title: "Mesh",
          tip: "Element sizes: accuracy against time",
          text: md(`
            The mesh preset sets the element sizes of the whole target.

            - **Coarse**: about 0.5% error in the capsule P2 and P4, under a second.
            - **Standard**: about 0.1%, a few seconds.
            - **Fine**: converged, tens of seconds.

            The capsule element size sets the accuracy of P4. Each part can override the global element size in its Properties.`) }
    ] },
    { key: "assembly", title: "Assemblies", items: [
        { key: "assembly.intro", title: "Assemblies",
          tip: "A group of parts that moves together",
          text: md(`
            An assembly groups parts and other assemblies. It has a frame, and its members are placed in that frame, so moving the assembly moves them and the beams aimed at them.

            - The assembly's box shows or hides everything in it. A dash means partly shown.
            - **Include in calculations** includes or excludes all of it.
            - A member can still be placed in another frame, such as a capsule in its hohlraum's frame.

            The analyses use only the parts; assemblies only organize the tree.`) },
        { key: "assembly.commands", title: "Tree commands",
          tip: "Right-click a row for its commands",
          text: md(`
            Right-click a row in the Model Tree for these commands:

            - **New assembly from selection** groups the selected parts.
            - **Move into assembly…** moves them to another assembly or to the top level. Their positions in space do not change.
            - **Ungroup** removes the assembly and preserves its members.
            - **Rename…** renames a part, assembly, or frame, and updates every reference to it.
            - **Remove** removes everything selected.

            An imported VisRad workspace or multi-body STL file becomes a single assembly named after the file.`) }
    ] },
    { key: "component", title: "Hohlraum pieces", items: [
        { key: "component.intro", title: "Pieces",
          tip: "Wall, caps, entrance holes, and windows",
          text: md(`
            A hohlraum part is drawn as pieces: wall sections, caps, entrance holes, and windows. Their sizes come from the part, so select the part to change them.

            A piece can be shown, hidden, or drawn semi-transparent separately from its part. However it is drawn, it stays in the calculations.`) },
        { key: "component.role", title: "A piece's role",
          tip: "Wall, observed face, or none",
          text: md(`
            By default the wall and the caps are **Wall**: they count toward the hohlraum's wall temperature. The other pieces have no role.

            - **Observed** on a cap makes it the observed surface: a flat face with a dedicated flux map. Only one surface is observed at a time.
            - **None** on a wall section or cap excludes it from the wall temperature.
            - **Wall** on a closed window adds it to the walls.

            Entrance holes and open windows are openings and have no role.`) }
    ] },
    { key: "frames", title: "Frames", items: [
        { key: "frames.intro", title: "Frames",
          tip: "A named origin and axes for placing parts and aiming beams",
          text: md(`
            A frame is a named origin with axes and no geometry. Parts can be placed in it, and beams can aim in it. Both move with the frame.

            - **Insert ▸ Frame** adds one in the selected frame, or at TCC.
            - Place it like a part: position, tilt of its z axis (θ, φ), rotation about z, then placement steps.
            - Every part also has a frame named after it, with z along its axis.

            Removing a frame leaves its contents in place.`) },
        { key: "frames.port", title: "Port frames",
          tip: "Origin at TCC, z toward a port",
          text: md(`
            A port frame has its origin at TCC and its z axis toward a port. For a beam port, the port's beams travel along −z.

            - **Port frame** on the Frames page lists the beam ports.
            - **Other port…** on that page and **Insert ▸ Port frame…** search the beam ports and the facility's diagnostic ports, such as P90-78.

            Only its roll about z can be edited. To work at a distance along the port axis, place another frame in it.`) },
        { key: "frames.transform", title: "Coordinate transform",
          tip: "Convert a point or direction between frames",
          text: md(`
            **Tools ▸ Coordinate transform** converts a point or a direction from one frame to another, in Cartesian, cylindrical, or spherical coordinates (mm and degrees).

            A direction rotates with the frames but ignores their origins.

            **Create frame** adds a frame at the point (or with z along the direction).`) },
        { key: "frames.axes", title: "Frame axes",
          tip: "x red, y green, z blue",
          text: md(`
            The 3D view draws the selected frame's axes (x in red, y in green, and z in blue) with its name at the origin.

            **Draw axes in the 3D view** shows a frame's axes even when the frame is not selected.`) }
    ] },
    { key: "part", title: "Parts", items: [
        { key: "part.placement", title: "Placing a part",
          tip: "Position, tilt, and rotation in a frame",
          text: md(`
            **Parent frame** sets the frame in which a part is placed: TCC, a user frame, or another part's frame.

            - **x, y, z**: its center in that frame. **Position in** switches to cylindrical or spherical coordinates.
            - **θ, φ**: the direction of its axis (its local z).
            - **Rotation**: its rotation angle about that axis.

            A disk, washer, or rectangle faces along its axis. Choosing another frame leaves the part in place.

            To move a part by a step, use **Move along** or drag the triad in the 3D view.`) },
        { key: "part.triad", title: "Moving with the triad",
          tip: "Press G, then drag an arrow to move or a ring to rotate",
          text: md(`
            The triad moves the selected part in the 3D view. **Triad axes** in the Placement section sets the axes that it uses:

            - **Part**: the part axes, as placed. This is the default.
            - **Parent frame**: the axes of the part's parent frame.
            - **Chamber**: the target chamber axes.

            To show the triad, select a part and press **G**, right-click the part and pick **Move with triad**, or click **Move with triad** in the Placement section. Selecting a part does not show the triad.

            - Drag an **arrow** to move the part along that axis.
            - Drag a **square** to move the part in that plane.
            - Drag a **ring** to rotate the part about that axis.

            During a drag, the part moves with the pointer. Hold **Shift** to snap a move to the **Move along** step and a rotation to 15°. Hold **Ctrl** with **Shift** to snap to a tenth of that step and to 1°.

            Click a handle to type an exact amount. Each drag or typed amount is one undo step. **Done** or **Esc** hides the triad.`) },
        { key: "part.steps", title: "Placement steps",
          tip: "Relations and moves applied after the placement fields",
          text: md(`
            Placement steps position a part relative to other frames. They apply in order, after the placement fields.

            **Relations** constrain the part:

            - *Coincident*: places the origin at a frame point.
            - *On axis*: places the origin on a frame axis.
            - *Concentric*: places the origin on the axis and aligns the local z axis with it.
            - *Distance*: places the origin at a specified distance from a point.
            - *Facing*: points the local z axis toward a point.
            - *Parallel*: aligns the local z axis with a frame axis.
            - *Roll*: sets the local x axis angle relative to a reference axis.

            **Offset** and **Rotate** apply additional translations or rotations after the constraints.

            The placement fields set whatever the steps leave free. The note under the steps lists the coordinates that are still free. A step that contradicts an earlier one is rejected; reorder or remove one of them.`) },
        { key: "part.role", title: "Role",
          tip: "How the analyses treat the part",
          text: md(`
            A role sets how the analyses treat a part.

            - **Observed**: the surface whose x-ray drive is analyzed. A sphere is treated as a capsule (modes, θ–φ map), and a flat one-sided part is treated as a face (flux map). Only one surface is observed at a time.
            - **Foil**: a backlighter foil, analyzed for its laser spot on the side that absorbs more laser power. With several foils, the drive and the optimization report on the **active foil**.
            - **Wall**: a re-emitting surface that counts toward the wall temperature.
            - **None**: plain hardware.

            A CAD capsule retains its name while calculations use a sphere fitted to it. A foil is a flat part, cylinder, or mesh. A design can have an observed capsule and a foil together.

            With several parts selected, a role applies to all of them as a single undoable edit, and **Observed** is not offered. The status line reports the part that lost the observed role.

            A part excluded from the calculations loses its role until it is included again.`) },
        { key: "part.include", title: "Inclusion in the calculations",
          tip: "Which calculations use the part",
          text: md(`
            Two check boxes set the calculations that use a part.

            - **Include in laser and x-ray drive**: the laser deposition and the x-ray drive use the part. Without it, beams and x-rays pass through the part.
            - **Include in clearance and TaLIS checks**: the beam clearance check and the TaLIS rules use the part. Without it, the part has no role in either check.

            Clear the drive box for hardware that matters only for clearance, such as a shield or a stalk far from the cavity. Clear the checks box for a part that the checks should ignore.

            Both boxes are cleared for a part with the **Translucent film** setting, such as a capsule tent, because the beams and the x-rays pass through it. A VisRad import applies that setting to a thin closed shell around the capsule. Checking either box removes the setting.

            A part with both boxes cleared is drawn as a gray ghost. **Include in calculations** in the model tree's context menu sets both boxes together.

            Hohlraum parts and parts with an assigned role cannot be included in checks while excluded from the drive. Set **Role** to **None** first, or clear the checks box before clearing the drive box. A part excluded from the drive is re-included automatically if a role is assigned.`) },
        { key: "part.hohlraum", title: "Hohlraum parts",
          tip: "A hohlraum along its z axis, in pieces",
          text: md(`
            A hohlraum part lies along its local z axis. Each end is one of:

            - **Entrance hole**: a cap with a hole of the LEH radius.
            - **Closed cap**: a full cap.
            - **Open end**: no cap at all, as on a halfraum closed by a package.

            Each end has a frame with z pointing out of the hohlraum, and each window has one at its center. Beams aim in these frames and move with the hohlraum.`) },
        { key: "part.profile", title: "Wall profile",
          tip: "Cylinder, frustraum, or sections",
          text: md(`
            - **Cylinder**: one radius.
            - **Frustraum**: two cones that meet at the waist. Set the waist radius and the end radius.
            - **Sections**: a list of breaks, each with a height and a radius. Unequal radii give a cone between them; two breaks at one height give a step.

            Windows can only be cut into cylindrical sections.`) },
        { key: "part.windows", title: "Diagnostic windows",
          tip: "A patch or hole in the hohlraum wall",
          text: md(`
            A diagnostic window is placed in the hohlraum wall at azimuth φ and height z.

            - **Shape**: round or rectangular.
            - **Closed**: a wall patch with separate albedo and conversion.
            - **Open**: an opening through which laser light and x-rays escape.

            **Insert ▸ Diagnostic window** adds a closed 1 mm window at the midplane, at the first free azimuth.`) },
        { key: "part.leh_closure", title: "Closing entrance holes",
          tip: "Plasma closes the holes to x-rays during the pulse",
          text: md(`
            With **Closing entrance holes** on, each hole has an open radius for x-rays, and the lip outside that radius closes during the pulse:

            - before the closure time, the lip transmits x-rays;
            - over the closure duration, it transitions to wall-like plasma re-emission.

            Laser light passes throughout. The drive history models the closure over time.

            The defaults are 0.84 of the LEH radius, closing from 5 ns over 0.5 ns. Set them per design.`) },
        { key: "part.cad", title: "Parts from CAD files",
          tip: "STL meshes, remeshed to the element size",
          text: md(`
            **Insert ▸ Mesh from STL file** adds a part from a CAD export. Its surface is remeshed to the part's element size. Set **Scale** to the file's unit in mm (25.4 for inches).

            A session saved with its CAD files loads the saved copies. In the **Source file** section of Properties, **Reload from file** loads the file on disk again, and **Relink…** points the part at another file.

            With the element size 0, the part uses the target's element size, and the box shows the mesh's average element size in gray.

            **Target ▸ Prepare CAD target** opens beside Properties and works on STL parts and VisRad CAD meshes in three steps:

            1. **Orient and split**: lists the mesh parts and splits multi-body parts into connected pieces. A VisRad CAD object often contains several bodies, such as two halfraums and the package between them.
            2. **Detect and assign**: suggests a role for each part and assigns the roles in the checked rows.
            3. **Preview fits**: lists the curved surfaces fitted to parts with assigned roles.

            In step 2, check the rows to assign, adjust any row's role if needed, and click **Assign checked roles**. Choosing a role for a row also checks it. In every step, clicking a part selects it. Only unambiguous suggestions start checked, and a sheet is suggested as a foil only when an enabled beam aims at it.

            A window or plug set flush into the wall is suggested as a wall. A thin shell around the capsule, such as a tent, is suggested as a translucent film, and assigning its row selects **Translucent film**.`) },
        { key: "part.visrad", title: "VisRad objects",
          tip: "Objects imported from a VisRad workspace",
          text: md(`
            Objects from an imported VisRad workspace retain VisRad's grid unless given an element size. Each object is placed in chamber coordinates, so its position fields show 0. The **Geometry** section shows the object's location and size.

            Mounting hardware far from the target is only drawn after an import. In Properties, select **Include in laser and x-ray drive** or **Include in clearance and TaLIS checks** to use such a part in those calculations.

            An object that VisRad hides is hidden after the import. Hiding changes only the drawing, so a hidden object that VisRad includes in its calculations is still in the calculations. The status line reports the number of such objects, and **View ▸ Show all parts** draws them.`) },
        { key: "part.geometry", title: "Geometry",
          tip: "The part's center and size in chamber coordinates",
          text: md(`
            The **Geometry** section is read-only. It is measured on the part's mesh in chamber coordinates (TCC).

            - **Center (TCC)** and **Size (x, y, z)**: the center and the edge lengths of the box around the part, along the chamber axes.
            - A part with an exact curved surface also lists that surface: a sphere's radius and center, a cylinder's radius, length, and axis, or a disk's radius, center, and normal.

            To move or resize a part, use the Placement and Dimensions sections.`) },
        { key: "part.between", title: "Between the two parts",
          tip: "The distance and angle between two selected parts",
          text: md(`
            Select exactly two parts to show this read-only section. Briareus measures the parts' meshes in chamber coordinates (TCC).

            - **Minimum distance**: the shortest distance between the two parts' surfaces. The 3D view draws it as a segment between the nearest points. Parts that touch or intersect show 0 mm.
            - **Nearest point** on each part, or the **Contact point** of parts that touch.
            - **Distance between box centers**: the distance between the parts' bounding-box centers.
            - **Angle between axes**: shown when both parts have an exact surface with an axis or a normal, such as a cylinder, cone, or disk.

            The distance is computed on the meshes, so a curved surface is measured on its flat facets. For large parts, press **Measure** to compute the distance.`) }
    ] },
    { key: "beams", title: "Beams", items: [
        { key: "beams.intro", title: "The beam set",
          tip: "The facility's beams, by cone, quad, and beam",
          text: md(`
            The **Beams** row in the Model Tree contains every beam, grouped by cone, then by quad (NIF), then by beam.

            - Select it to load a preset, switch all beams on or off, and set how beams are drawn.
            - Edit pointing and power row by row in the **Beams** tab at the bottom.
            - Import and export beam tables and VisRad pointing files from the **File** menu.`) },
        { key: "beams.facility", title: "Facility",
          tip: "Sets the beams, diagnostics, and checks",
          text: md(`
            **Beams ▸ Facility** sets which facility the design is for.

            - **NIF**, **OMEGA**: loads the facility's beams. The Diagnostics tab lists its instruments, and the TaLIS rules apply to NIF only.
            - **OMEGA EP**, **Other**: no built-in beams. The beam table is emptied; import one with **File ▸ Import beam table**.

            Imported beams are preserved when the facility changes.`) },
        { key: "beams.nodes", title: "Groups, quads, and beams",
          tip: "A row edits all the beams under it",
          text: md(`
            Select a group, quad, or beam to see its pointing and power in Properties. An edit sets that value on every beam under the row.

            - The **dots** stand for the 1ω, 2ω, and 3ω light. A dot in the top row is filled when that light is in the calculations, and a dot in the bottom row is filled when it is drawn. A pale dot means that only some of the beams are included.
            - Click a dot to switch it. To switch beams on or off, click the top-right dot (3ω, calculations) or select the **On** box in the **Beams** tab.
            - **Show only these beams**, in the row's right-click menu, draws the row's beams and hides the others. **Show all beams**, on the Beams row, draws every beam again.

            Clicking a beam in the 3D view selects its quad while the quad's row is collapsed in the tree. Click the beam again, or expand the quad's row, to select single beams.`) },
        { key: "beams.table", title: "Beam table",
          tip: "Pointing and power per cone, quad, or beam",
          text: md(`
            The **Beams** tab has one row per cone, quad, or beam; choose which with **Rows**. Edit a cell to set that value on every beam in the row.

            - **On**: whether the row's beams fire.
            - **θ / φ**: the port angles. A quad row shows its quad's port, and a group row shows the mean polar angle.
            - **Frame**: the frame in which the aim points are defined.
            - **Aim z**, **Aim r**, **Tangential**: the aim point in mm, with r and the tangential offset measured in the quad's port azimuth.
            - **Defocus**: the distance from the aim point to best focus (mm).
            - **TW/quad** or **TW/beam**: the power. NIF rows show the power per quad.

            A group in both hemispheres shows the polar angle from the nearer pole and aim z mirrored below TCC. A group in one hemisphere shows its true polar angle and signed aim z.

            A group cell whose quads differ is empty and shows **mixed**, with its tooltip showing the range. An edit sets every beam in the row.

            Click a heading to sort. Sorting changes the display only.`) },
        { key: "beams.preset", title: "Presets",
          tip: "A facility's beams, aimed for this target",
          text: md(`
            A preset replaces the beams with a facility's set, aimed for the current target. While imported beams are loaded, the list shows **Imported beams** until a preset is chosen. Loading a preset replaces the imported beams, and Undo restores them.

            - Hohlraum presets aim into the entrance holes and move with the hohlraum.
            - The OMEGA backlighter set aims at the active foil.

            The pointing is an illustrative default; no shot used it.`) },
        { key: "beams.display", title: "Rays and volumes",
          tip: "How beams are drawn",
          text: md(`
            - **Rays**: each beam's axis, up to its intercept with the target (diamond). The dot is the aim point.
            - **Volumes**: each beam's envelope, cut where it meets the target. Clipping on a lip or capsule shows directly. A NIF beam or quad has a square cross-section away from best focus.
            - **Hidden**: no beams drawn.

            Drawing never changes a calculation.`) },
        { key: "beams.pointing", title: "Pointing",
          tip: "Aim offsets, defocus, and power of the selection",
          text: md(`
            Each field shows the value shared by the selected quads. A field whose quads differ is empty and shows **mixed**, with its tooltip showing the range. Editing sets that field on every selected beam without changing other fields, and the status bar reports the previous range.

            **Aim z** is the signed aim z when the beams are in one hemisphere. For beams in both hemispheres, it is mirrored below TCC, so one value describes a symmetric cone.

            A beam's direction is fixed by its port; pointing moves its aim point.`) },
        { key: "beams.aim", title: "Aim point and aim frame",
          tip: "Point the selection at one spot, in a frame",
          text: md(`
            **x, y, z** point every selected beam at one spot, in the coordinates of the **aim frame**.

            Beams aimed in a part's frame move with the part. Choosing another aim frame leaves the aim point in place. **Aim at frame center** moves it to the frame's origin.`) },
        { key: "beams.group", title: "Groups",
          tip: "Named sets of beams edited together",
          text: md(`
            A group is a named set of beams: a cone by default. Groups are pointed, powered, and switched together, and the optimizer can treat each group as a unit.

            To make a new group, type a name and press **Move**.`) },
        { key: "beams.quad", title: "Quads and beams",
          tip: "Split quads for per-beam deposition",
          text: md(`
            A NIF quad can be represented as one beam or as its four beams.

            - **Split into beams** gives each beam a separate port, so the laser deposition is computed per beam.
            - **Merge into quads** restores one beam per quad.

            Both work on a quad, a group, or all beams (right-click the row).

            The quad stays the unit either way:

            - Its row sets one aim point for its beams. Aim r and the tangential offset are measured in the quad's port azimuth.
            - Its power is given per quad and shared by its beams.
            - Pulse tables with cone or quad columns give the power per quad.
            - The per-cone and per-quad optimizers assign one aim point to each quad's beams.

            To point a quad's beams apart, expand its row and edit single beams. Compute the drive again after a split or merge.`) }
    ] },
    { key: "drive", title: "Drive", items: [
        { key: "drive.intro", title: "Computing the drive",
          tip: "Laser deposition and x-ray drive on the target",
          text: md(`
            **Compute ▸ Drive** (Ctrl + R) builds the view factors and the laser deposition for the target and the beam ports. This takes seconds on the standard mesh.

            After that, pointing and power edits update the drive immediately. Changing the target or the ports marks it out of date.

            The **Drive** tab shows the capsule modes, wall temperature, and absorbed laser power on each part.

            The delivered power includes unconverted 1ω and 2ω light, so it can exceed the beam table's 3ω total.

            Notes above the tables point out a likely setup error and its remedy:

            - no part with the **Observed** role
            - no x-ray flux on the observed surface
            - an observed surface shielded from the walls (receiving less than 10% of their mean flux), listing the obstructing parts
            - more than 20% of the laser power absorbed on outside faces or by parts without a role
            - more than 20% of the laser power missing every surface

            The **Model** section of the Drive tab shows the last build's element and beam counts, cavity, and view-factor balance, one statement per line.`) },
        { key: "drive.model", title: "Beam model",
          tip: "How a beam deposits its light",
          text: md(`
            - **Briareus (f-cone)**: sums the focal spot over the directions of the beam's cone.
            - **VisRad profile**: VisRad's beam model, for comparing a design with VisRad.`) },
        { key: "drive.cavity", title: "Cavity",
          tip: "Limit the drive to the surfaces around a point",
          text: md(`
            With **Cavity around a point**, the x-ray drive is computed on the surfaces that bound the free space around that point. The outer faces and mounting hardware of a CAD assembly receive no x-ray elements, though they still block beams and lines of sight.

            A part outside the cavity retains its elements when it has the observed or foil role, or when a beam is aimed at it. A backlighter foil then shows its laser deposition.

            The view factors are balanced when apertures close the cavity. When the aperture parts leave openings, such as the entrance holes of a CAD hohlraum, the drive fits apertures to them. The 3D view outlines the fitted apertures in orange, and the drive removes the surfaces beyond them. If the fit leaves more than 1% of the rays leaking, the drive does not use it and leaves the view factors unbalanced. In that case, add aperture parts to the openings.

            The drive does not balance the view factors of elements that see less than 80% of the cavity, because balancing their rows would not converge. Such elements are often small parts in a slot or pocket, whose rays leave through gaps. The drive status lists the parts that they lie on.

            Thin films drawn as solids, such as a capsule tent or an LEH window, would enclose the point. Select **Translucent film** on those parts.

            The drive, with or without a cavity, and the clearance and TaLIS checks exclude parts with the **Translucent film** setting, because the beams and the x-rays pass through them. The diagnostic windows of a hohlraum part remain in the checks as hardware.`) },
        { key: "drive.unconverted", title: "Unconverted light",
          tip: "1ω and 2ω light in the drive",
          text: md(`
            Set a **1ω** or **2ω power ratio** (a fraction of each beam's 3ω power) to include that light. Then switch it on per beam with the top-row dots in the Model Tree.

            The **prepulse** fields add light that is not proportional to the 3ω pulse. This light enters the drive history and the irradiance checks.

            Only NIF beams have unconverted-light footprints.`) },
        { key: "drive.walls", title: "Hohlraum wall",
          tip: "The wall's radiation temperature",
          text: md(`
            The wall temperature is the radiation temperature that corresponds to the mean x-ray flux on a hohlraum's wall pieces.

            A CAD part with the **Wall** role that bounds a cavity, such as a halfraum shell split from a CAD assembly, also has a wall temperature, named after the part. It uses only the faces inside the cavity, not the outer faces of the solid.

            A target with several cavities displays one wall temperature per cavity; choose which one to display. The drive history charts all of them.`) },
        { key: "drive.modes", title: "Capsule modes",
          tip: "εₗ: the drive asymmetry at mode l",
          text: md(`
            **εₗ** is the mode-l amplitude of the capsule's x-ray flux, relative to the mean and taken over all azimuthal orders.

            **Pₗ/P₀** is the axisymmetric (Legendre) part. The two agree for an axisymmetric drive.`) },
        { key: "drive.retune", title: "Retune to reference drive",
          tip: "Recover a reference shot's drive with fewer beams",
          text: md(`
            **Compute ▸ Retune to reference drive** adjusts the enabled-beam pulses to reproduce a reference shot's drive.

            1. Disable the beams this shot loses.
            2. Choose the reference shot's pulse table, with all beams firing.
            3. Choose one power per quad, cone, or beam, and a power limit.
            4. Press **Retune**. The result is written as a new pulse table.

            **Target** sets the drive to match: the reference drive, or a uniform drive at the reference level or at a set level. **Load retuned pulses into session** replaces the session's pulses with the result.

            Cone and quad columns give the power per quad, in the reference table and in the new one. If the Time tab is set to **TW per beam**, both are per beam.`) }
    ] },
    { key: "time", title: "Time", items: [
        { key: "time.pulses", title: "Pulses",
          tip: "The laser power of each group against time",
          text: md(`
            **Pulses ▾** sets the beam pulses:

            - **Pulse table (CSV)…** loads a CSV file with power in TW against time in ns (column \`time_ns\`) and one column per cone, quad, or beam.
            - **Published shapes** scales a published NIF pulse to the beams, each reaching its power at the peak.

            A cone column or quad column specifies power **per quad**, shared across the quad's beams, so pulses deliver the same power whether quads are split or merged. Switch the selector beside Pulses ▾ to **TW per beam** if the table specifies per-beam power.

            The chart shows the power of each group and the total. **Run history** then computes the drive at each time.`) },
        { key: "time.models", title: "Reduced-order models",
          tip: "CBET, wall bubble absorption, and capsule implosion",
          text: md(`
            Select models before **Run history**. Drag the time slider or press Play to view the results at each step. **Time charts** plots each model separately. **Static** hides the overlays.

            Open **r–z view** for a section through the chamber axis at y = 0 and x ≥ 0. The axes show axial position z and radius r in millimeters at equal scales. Beam axes and CBET segments project from all azimuths, so different beams can overlap. Click a legend entry to hide or restore a curve.

            **CBET** exchanges beam power at each entrance hole before deposition. Green segments show gains and red segments show losses. Length scales with power change across the history. The readout sums the gains. Use a single hohlraum centered at TCC along the chamber z axis.

            **Wall bubble** applies after CBET. Blue annuli show the absorbing region under the outer beams. Use a cylindrical hohlraum with a centered observed capsule and NIF inner and outer cones. The model uses equal picket weights for firing outer beams and a unit picket fluence ratio.

            **Capsule rocket** uses the observed sphere's radiation temperature. Cyan circles trace the ablation front until integration ends. Total shell mass includes fuel. The masses are illustrative. The drive calculation uses the original capsule geometry.`) },
        { key: "time.drive", title: "Drive history",
          tip: "Tr and symmetry through the pulse",
          text: md(`
            After **Run history**, the chart shows the radiation temperature of the observed surface and the drive symmetry: a₂/a₀ and a₄/a₀ for a capsule, or the nonuniformity for a flat face.

            A target with several hohlraums also shows each wall temperature.`) },
        { key: "time.energy", title: "Energy",
          tip: "Delivered laser energy and its distribution over time",
          text: md(`
            The chart shows the laser energy delivered by each time and its distribution (kJ) among the walls, observed surface, entrance holes, and windows.`) },
        { key: "time.retune", title: "Retune chart",
          tip: "Powers and symmetry before and after a retune",
          text: md(`
            The chart shows each group's power in the reference pulses (dashed) and in the pulses from the latest retune, and the asymmetry before and after the retune.`) },
        { key: "time.cursor", title: "Drive in the 3D view",
          tip: "Beam powers, or a time of the drive history",
          text: md(`
            The 3D view colors the target by one of two drives:

            - **Static**: the drive at the powers set on the beams. Pointing and power edits show immediately.
            - **History**: the drive at one time of the latest drive history.

            The time bar appears under the panes once a history has run. The curve under its slider is the total laser power.

            - Drag the slider, or type a time in ns.
            - Press **[** and **]** to step back and forward.
            - Press play to run through the history, with **Loop** to start again at the end.

            The 3D view, time charts, and diagnostics all show the time set on the bar. The History view is unavailable while the history is out of date. **Run again** computes the history for the current design.`) },
        { key: "time.irradiance", title: "Irradiance checks",
          tip: "Unconverted light against the plasma threshold",
          text: md(`
            **Run irradiance checks** computes the irradiance of the unconverted 1ω and 2ω light on each part through the pulse and compares it with the plasma threshold (Drive properties, 10⁸ W/cm² by default).

            - **Specular** passes while every part stays below the threshold.
            - **Pre-plasma** fails when unconverted light reaches the threshold on the active foil before the 3ω light does.

            The threshold is an engineering default for metals. A gray dot means the checks are out of date.`) }
    ] },
    { key: "diagnostics", title: "Diagnostics", items: [
        { key: "diagnostics.record", title: "Recording diagnostics",
          tip: "Add instruments, then run the drive history",
          text: md(`
            The **Diagnostics** tab records synthetic diagnostics in the drive history.

            1. Choose a category: x-ray power, x-ray imagers, or radiography.
            2. Press **Add ▾** and pick an instrument. It appears as a chip.
            3. Run the drive history (Time tab).

            The list shows the instruments for the session's facility. **✕** on a chip stops recording that instrument. A dimmed instrument cannot be built, and its tooltip shows the reason.`) },
        { key: "diagnostics.config", title: "Configurations",
          tip: "Right-click a chip to change its configuration",
          text: md(`
            An instrument can have several configurations, such as Dante's channel sets from different years and shots. It is listed once and recorded in one configuration.

            Right-click or double-click its chip to choose another configuration.

            A configuration marked * was saved with the session and differs from the directory definition. **Use directory definition** switches to the directory copy.`) },
        { key: "diagnostics.chart", title: "X-ray power",
          tip: "Each recorded diagnostic's Tr and intensity",
          text: md(`
            The chart shows each recorded power diagnostic's radiation temperature (eV) and the intensity toward that diagnostic (TW/sr, dashed) against time.

            The intensity sums every radiating surface in the view. Tr divides it by the area of a reference hole.

            On a target without the hole of the definition, such as a CAD cavity, Tr uses the aperture through which the view observes the most surface. A line under **Waveforms** shows that aperture.

            Click or drag on the chart to move the time cursor.`) },
        { key: "diagnostics.images", title: "X-ray imagers",
          tip: "Images recorded in the drive history",
          text: md(`
            Each recorded imager produces:

            - an image **at the cursor**, detected at the cursor time;
            - its **recording**: one time-integrated image, or one frame per gate.

            Click an entry to open it in the Diagnostics plot tab, which supports zooming and tracks the time cursor.`) },
        { key: "diagnostics.folders", title: "Diagnostic directories",
          tip: "Directories that contain diagnostic definitions",
          text: md(`
            Diagnostics are defined in TOML files. The directories that contain them are listed under **Diagnostic directories**, at the right of the **Diagnostics** tab. The built-in definitions are read first.

            - **Add directory…** adds a directory and saves it for later sessions.
            - **Refresh** reloads every definition.
            - **Problems** lists the errors found, with their files.

            A definition with the same id as an earlier one replaces it. A session saves the definitions it records, so it opens without the directories.`) }
    ] },
    { key: "optimize", title: "Pointing optimization", items: [
        { key: "optimize.intro", title: "Optimized parameters",
          tip: "Pointing and power, within bounds, for an objective",
          text: md(`
            The optimization varies the pointing fields that are checked as free, within ± bounds around the current values, to minimize an objective. It runs in the background, and **Cancel** applies the best design found up to that point.

            - Parameters are per cone, quad, or beam.
            - Aims are free either in the chamber (z, r, tangential offset) or in each beam's aim frame.

            It needs a current drive.`) },
        { key: "optimize.weights", title: "Objective weights",
          tip: "How much each term counts",
          text: md(`
            Each mode's weight multiplies its squared amplitude. A weight of 0 ignores the mode.

            The penalties for clipped, missed, and direct light use a weight of 10 on the squared power fraction. A drive weight of 1 prioritizes drive shape, while smaller drive weights increase the penalty on lost light.`) },
        { key: "optimize.results", title: "Results",
          tip: "Before and after, and each parameter",
          text: md(`
            The **Optimization** tab shows the objective, modes before and after, clipping, and each free parameter with its bounds. A value at a bound is marked.

            **Apply to the beam table** writes the result into the beams.`) }
    ] },
    { key: "clearance", title: "Beam clearance", items: [
        { key: "clearance.intro", title: "The check",
          tip: "Worst-case clearance of each beam from the hardware",
          text: md(`
            The check finds how close each enabled beam comes to the hardware in the worst case over the pointing, positioning, hardware, and focus errors.

            Give each component a role: **Target** for surfaces that intercept the beams, **Check clearance** for hardware that the beams must clear, or **Ignore**. Only hardware that a beam passes before it reaches a target is checked.

            - Translucent films, such as a capsule tent, are removed from the check.
            - Hardware at the edge of an entrance hole, such as caps and LEH washers, is at most a review item.
            - Gaps under 0.1 mm between target surfaces, such as around a window, count as closed.

            The fail and review thresholds are engineering defaults.`) },
        { key: "clearance.errors", title: "Envelope and errors",
          tip: "The beam envelope and the error set",
          text: md(`
            The envelope is each spot's contour at the specified fraction of its peak, swept along the beam cone. Enabling **Far-field wings** includes the far-field halo and scatter.

            The errors add linearly. The TaLIS checks use the same errors and sampling.`) },
        { key: "clearance.results", title: "Results",
          tip: "The components to review, each with its closest beam",
          text: md(`
            The **Clearance** tab shows one line per component and status. The line lists the beams with that status and gives the clearance, power, and peak intensity of the closest beam.

            The status depends on the light on the component, not on the clearance distance:

            - **Fail**: the peak intensity exceeds 10¹² W/cm², or a beam deposits more than 0.1% of its power.
            - **Review**: the peak intensity exceeds 10⁹ W/cm², or a beam deposits more than 0.001% of its power.
            - **Pass**: the light stays below both review thresholds, even where the envelope overlaps the component.

            The line below a component states the threshold that set its status. The power share includes the beam core and halo and excludes the far-angle scatter floor of the wings, which still contributes to the power and peak intensity columns.

            - Click a line to list its beams.
            - Click a component name or a beam list to select those items in the model tree and the 3D view.
            - Check **Show passing** to list the components that every beam clears.

            The summary counts the components that fail or need review. The number of beam–component pairs follows in parentheses.

            **Export CSV…** writes every pair.`) }
    ] },
    { key: "sweep", title: "Placement sweep", items: [
        { key: "sweep.intro", title: "The sweep",
          tip: "Step a part along an axis and check each step",
          text: md(`
            A sweep moves a part along an axis in steps and checks each position in the background for beam clearance, backlighter line of sight, captured foil power, and optionally a re-optimized pointing.

            Parts placed in the moving part's frame, and beams aimed in it, move with it.`) },
        { key: "sweep.steps", title: "Sweeping a placement step",
          tip: "Vary one parameter of a placement step instead",
          text: md(`
            Instead of moving along an axis, a sweep can vary one parameter of a placement step, such as a distance, angle, or coordinate. Everything that depends on the part moves with it at each value, rotations included.`) },
        { key: "sweep.results", title: "Results",
          tip: "One row per step",
          text: md(`
            Each row is one step, with the minimum clearance and its location, failing pairs, line of sight, captured power, and objective.

            Click a row or the chart to select a step. Double-click a row, or press **Apply step**, to move the part there.`) }
    ] },
    { key: "talis", title: "TaLIS rules", items: [
        { key: "talis.intro", title: "The checks",
          tip: "NIF's target-configuration rules, per beam",
          text: md(`
            The TaLIS checks apply NIF's target-configuration rules to each enabled beam: 3ω capture, incidence, and clearance, 1ω clearance and unconverted light, and the TAS stay-in zone.

            Each check uses the worst case over the clearance check's errors plus the rule tolerance.`) },
        { key: "talis.capture", title: "Capture surface",
          tip: "The Target components form a single surface for each beam",
          text: md(`
            The components with the **Target** role form a single capture surface. A footprint that spans two of them, such as two wall halves or a wall and a flush window, is captured, and they are not checked for clearance against each other.

            - **Capture margin**: the distance to the edges where beam light can leave the surface.
            - **Incidence**: the angle between the beam axis and the surface normal, on faces that beam light reaches outside openings narrower than 0.1 mm.
            - **3ω clearance**: the distance to hardware that beam light reaches outside the capture surface.`) },
        { key: "talis.incidence", title: "Incidence",
          tip: "The beam axis must be within 70° of the surface normal",
          text: md(`
            The incidence check fails when the beam axis is 70° or more from the surface normal, at the nominal aim or anywhere within the pointing error of it.

            A check that passes is a review when the steepest ray of the beam cone exceeds 70°. That ray is at the axis angle plus the cone half-angle, 1.38° on NIF. The note lists the beam power and the beam cross-section on the steep faces.

            Small steep faces, such as the wall of a recess or the bore of a fill-tube hole, are excluded. Steep faces count only when they reach both thresholds:

            - **Steep-face power**: the share of the beam power that the faces intercept.
            - **Steep-face area**: the beam cross-section that the faces cover.

            Both thresholds are engineering defaults.`) },
        { key: "talis.omega1", title: "Unconverted light",
          tip: "The 1ω footprint and the reflections from hardware inside it",
          text: md(`
            Each beam also carries unconverted 1ω light in a square footprint beside the 3ω spot.

            - **1ω clearance**: the footprint must clear each checked component by 0.2 mm.
            - **1ω management**: a component inside the footprint must scatter the light or reflect it away from the beam ports.

            A component scatters the light when its radius of curvature is at most 2 mm on a cylinder or at most 5 mm on a sphere. Otherwise its specular reflection must stay more than 20° from every open quad.

            Only lit surfaces count. The far side of a solid and hardware behind a shield do not reflect.

            Each face of a CAD part is judged on the surface fitted to it. A curved face, such as a dimple or a stalk, scatters when its fitted radius is within the limit. A flat face is checked as a mirror.

            A management finding states the projected lit area that reflects toward a quad, the reflecting flat-face area, and the intercepted share of beam 1ω power. A reflection toward a quad from a CAD part is marked for review rather than failure.`) },
        { key: "talis.tolerance", title: "Rule tolerance",
          tip: "A rotation of the component, as a lateral allowance",
          text: md(`
            The rule tolerance is an angle: the component rotated off nominal in the least favorable direction, as when a target is inserted rotated or assembled off-square.

            It becomes a lateral allowance r·tan(tolerance) at each hardware point, with r measured from the chosen pivot. For a component assembled off-square, set the pivot to its mount.

            It applies to the clearances and the capture margin. The 70° incidence limit does not include it.`) },
        { key: "talis.report", title: "The report",
          tip: "Rules on the left, findings on the right",
          text: md(`
            - **Left**: each rule with its pass, review, and fail counts and its worst check, then the notes.
            - **Right**: the findings that fail or need review.

            A finding groups the checks that share the same rule, status, and reason. One finding can cover many beams and components.

            Each finding has two lines:

            - The first line counts the checks, lists the affected components and beams, and shows the margin of the worst check.
            - The second line states the reason.

            To inspect a finding:

            - Click the finding to list its components, and click a component to list its checks.
            - Click a check to select it for the 1ω slice and views.
            - Click a component name or a beam list to select those items in the model tree and the 3D view.
            - Check **Show passing** to list the findings that pass.

            When 1ω light does not clear a component, the 1ω management check of the same beam and component determines the outcome. The 1ω clearance check is then *deferred*, and **Show passing** lists it.

            **Export CSV…** writes every check.`) },
        { key: "talis.scope", title: "Out of scope",
          tip: "Requirements these checks do not cover",
          text: md(`
            The following items from the TCC Configuration Requirements are not evaluated because the relevant hardware is not modeled:

            - positioner clearance inside and outside the CIVS field of view;
            - targets to the TAS, and the TAS withdrawal envelope;
            - diagnostics to the target shroud's swept volume;
            - ARC beams crossing a NIF beam footprint on a target feature.`) }
    ] },
    { key: "view", title: "3D view", items: [
        { key: "view.cutaway", title: "Cutaway",
          tip: "Hide part of the target to see inside",
          text: md(`
            **Cutaway** removes part of the target from the drawing. Calculations still use the whole target.

            - A **sector** removes a slice about an axis: set its center azimuth and width.
            - A **plane** removes one side: set its normal, point, and offset.

            Press **▾** beside the Cutaway button for common cuts and **Cut settings…**. Choose the components to cut in its **Cut components** submenu or in the **Components** section of **Cut settings…**.`) },
        { key: "view.cut", title: "Cutaway angles",
          tip: "Azimuth runs from +x toward +y about z",
          text: md(`
            The azimuth about z runs from +x toward +y. The azimuth about x runs from +y toward +z, and the azimuth about y runs from +z toward +x.`) },
        { key: "view.ports", title: "Named ports",
          tip: "Look from or cut along a port by its name",
          text: md(`
            A port name gives a direction with the port's exact angles. P90-78, for example, is at θ 90°, φ 78.75°.

            - Diagnostic ports: P90-78, 90-78, or 090-078 (NIF only).
            - The second TANDM port: 90-124, the User Guide's text name, or P90-123, its name in the port table. Briareus treats them as one port, an identification inferred from the angles.
            - NIF quads: Q31B. Other beam ports: the beam's name.

            **Look from ▾** lists the NIF manipulator ports (DIM and TANDM), and **Other port…** searches all 110 diagnostic ports by name or angle. **Port by name or θ, φ…** accepts a name or two angles. In **Cut settings…**, **Port name** sets the line of sight.

            **Look from ▾** also lists each facility instrument that has a line of sight.

            - Instruments with a field of view, such as Dante and SXI: the view shows the field outline and the image over that field.
            - Fixed instruments known by location only, such as SPIDER, FFLEX, and EHXI: the view shows the whole target, and the status line lists the parts that the line of sight crosses.
            - **Nuclear diagnostics**: the neutron imaging and time-of-flight lines, MRS, GRH, and GCD, shown the same way.`) },
        { key: "view.display", title: "Display modes",
          tip: "Opaque, semi-transparent, wireframe, or hidden",
          text: md(`
            Each component can be drawn opaque, semi-transparent, or wireframe, or hidden. Set the mode in the component's properties or its right-click menu.

            The display mode changes only the drawing. **Include in calculations** sets whether the calculations use a component. For a part, Properties sets the drive and the checks separately.

            Hidden components included in calculations are marked **hidden** in the Model Tree. Type *hidden* in the tree's search box to filter for them. **View ▸ Show all parts** draws every hidden component opaque.

            **Fit** and the standard views frame the drawn parts only. A selected hidden part is highlighted faintly.

            The outline of the selection is drawn over the other parts, so a selected part behind others, such as a diagnostic window, remains visible. The outline contains the edges that bound the selection and the edges where its surface bends by more than 30°. A faint copy of the selected surface, also drawn over the other parts, shows a smooth part such as a sphere.`) },
        { key: "view.image", title: "Maps and images",
          tip: "Wheel zooms, drag zooms to a box, double-click restores",
          text: md(`
            The flux map, x-ray image, and diagnostic images open as plot tabs beside the 3D view. Each zooms with the wheel or a dragged box, and a double-click restores the view.

            **Pop out** moves a plot to a separate window, and **Dock back** returns it.`) },
        { key: "view.pointer", title: "Coordinates under the pointer",
          tip: "The point under the pointer, in millimeters from TCC",
          text: md(`
            When the pointer rests on the target, the readout at the bottom of the 3D view shows the part's name and the point under the pointer in chamber coordinates (millimeters from TCC).

            The point lies on the drawn mesh. A curved surface is drawn as flat facets, so a point on a sphere or cylinder can lie slightly inside the exact surface. The cut faces of a cutaway are not part of the mesh and cannot be picked.`) },
        { key: "view.measure", title: "Measure distance",
          tip: "Click two points to measure the distance between them",
          text: md(`
            Press **Measure** in the view bar, or choose **View ▸ Measure distance**, to start the tool. While it is active, a click places a point instead of selecting.

            1. Click the first point. A segment follows the pointer and shows the distance to the point under it.
            2. Click the second point. The distance and its x, y, and z components are shown at the segment's midpoint and in the status line. The result also stays in the Messages list.
            3. Click again to start a new measurement.

            A point snaps to the nearest feature within a few pixels of the pointer: TCC, beam aim points, or part centers. The readout then shows the feature's name. Hold **Ctrl** to place a point on the surface without snapping. Dragging still orbits, pans, and zooms the view. Press **Esc** or **Measure** again to end the tool and clear the measurement.

            A measurement is not an undo step and is not saved with the session. **Save image** includes the distance label. Picked points lie on the mesh facets, and cutaway faces cannot be picked.`) }
    ] }
];
