// The Properties pages of the target's nodes: a part, an assembly, a frame, the Frames
// folder, a component, and a diagnostic window. The presenter supplies every label, value,
// and choice, so a page only arranges them.

import { Fragment, useState } from "react";
import { useStore } from "zustand";
import type { FieldRow, StepRow } from "../protocol";
import { EditBox } from "../panels/EditBox";
import { useProperty, useRows } from "../session/session";
import { CAD_FILES, useOpenFile } from "../shell/files";
import { startTriad, stopTriad, triadStore } from "../viewport/triadStore";
import { Button, Buttons, CheckRow, Choice, ChoiceRow, ErrorText, Info, Note, Row, Section, TextRow, indexOptions, useCall, type Call } from "./controls";

const COORDINATES = indexOptions(["Cartesian (x, y, z)", "Cylindrical (r, φ, z)", "Spherical (r, θ, φ)"]);
const AXES = indexOptions(["x", "y", "z"]);
const PROFILES = indexOptions(["Cylinder", "Frustraum", "Sections"]);
const ENDS = indexOptions(["Closed (the cap covers it)", "Entrance hole", "Open (to a package)"]);

/** The presenter's fields of one section, in the presenter's order. */
function FieldRows({ fields, section, call }: { fields: readonly FieldRow[]; section: string; call: Call }) {
  return (
    <>
      {fields
        .filter((row) => row.section === section)
        .map((row) => (
          <TextRow key={row.key} label={row.label} value={row.value} unit={row.unit} tip={row.tip} onCommit={(text) => call("br_edit_part", row.key, text)} />
        ))}
    </>
  );
}

const hasFields = (fields: readonly FieldRow[], section: string) => fields.some((row) => row.section === section);

/** The frame that the selection is placed in. A change keeps the selection where it is. */
function PlacedIn({ what, call, help }: { what: string; call: Call; help?: string }) {
  const labels = useProperty("frameLabels") ?? [];
  // The presenter reports -1 after a rejected change, which shows the first frame.
  const frame = Math.max(0, useProperty("partFrame") ?? 0);
  return (
    <ChoiceRow
      label="Placed in"
      help={help}
      tip={`The frame that ${what} is placed in. A change keeps ${what} where it is.`}
      options={indexOptions(labels)}
      value={String(frame)}
      onPick={(_, index) => call("br_part_frame", index)}
    />
  );
}

function PositionIn({ label, call }: { label: string; call: Call }) {
  const coords = useProperty("partCoords") ?? 0;
  return <ChoiceRow label={label} tip="The coordinates of the position fields" options={COORDINATES} value={String(coords)} onPick={(_, index) => call("br_part_coords", index)} />;
}

/**
 * A move of the selection along an axis of any frame. Each click of − or + is one edit,
 * and the placement triad's snapped moves use the same step.
 */
function MoveAlong({ what, call, triadHelp }: { what: string; call: Call; triadHelp: boolean }) {
  const axis = useProperty("moveAxis") ?? 2;
  const frames = useProperty("moveFrames") ?? [];
  const frame = useProperty("moveFrame") ?? 0;
  const step = useProperty("moveStep") ?? "";
  const triadAxes = useProperty("triadAxes") ?? 0;
  const triadAxesLabels = useProperty("triadAxesLabels") ?? [];
  return (
    <>
      <Row label="Move along" help={triadHelp ? "part.triad" : undefined} fit>
        <span className="inline">
          <Choice className="short" options={AXES} value={String(axis)} tip={`The axis that ${what} moves along`} onPick={(_, index) => call("br_move_axis", index)} />
          <span>of</span>
          <Choice options={indexOptions(frames)} value={String(frame)} tip={`The frame whose axis ${what} moves along`} onPick={(_, index) => call("br_move_frame", index)} />
        </span>
      </Row>
      <Row label="by" tip="The step of each click, and of the placement triad's snapped moves">
        <span className="inline">
          <EditBox className="short" value={step} onCommit={(text) => call("br_move_step", text)} />
          <span className="row-unit">mm</span>
          <button type="button" className="square" title={`Move ${what} back along the axis (one edit)`} onClick={() => call("br_nudge_part", -1)}>
            −
          </button>
          <button type="button" className="square" title={`Move ${what} forward along the axis (one edit)`} onClick={() => call("br_nudge_part", 1)}>
            +
          </button>
        </span>
      </Row>
      <ChoiceRow label="Triad axes" help="part.triad" tip="The axes that the placement triad moves along and turns about" options={indexOptions(triadAxesLabels)} value={String(triadAxes)} onPick={(_, index) => call("br_triad_axes", index)} />
    </>
  );
}

/** The heading button that shows the placement triad on the selection, or removes it. */
function TriadButton() {
  const subject = useProperty("triadSubject") ?? "";
  const active = useStore(triadStore, (state) => state.part);
  if (subject === "") return null;
  const on = active === subject;
  return (
    <button type="button" className={on ? "pressed" : undefined} title={on ? "Remove the placement triad (Esc)" : "Move with the placement triad in the 3D view (G)"} onClick={() => (on ? stopTriad() : startTriad(subject))}>
      Move with triad
    </button>
  );
}

/** One placement step: its heading with the step's commands, then its fields. */
function StepRows({ rows, call }: { rows: readonly StepRow[]; call: Call }) {
  return (
    <>
      {rows.map((row, k) => {
        if (row.kind === "head") {
          return (
            <div className="step-head" key={k}>
              <span className="step-title">
                <strong>{row.label}</strong> <span className="muted">{row.value}</span>
              </span>
              <span className="section-actions">
                <button type="button" title="Sweep a number of this step through a range" onClick={() => call("br_step_sweep", row.step)}>
                  Sweep…
                </button>
                <button type="button" className="square" title="Apply this step earlier" disabled={row.step <= 1} onClick={() => call("br_step_move", row.step, -1)}>
                  ↑
                </button>
                <button type="button" className="square" title="Apply this step later" onClick={() => call("br_step_move", row.step, 1)}>
                  ↓
                </button>
                <button type="button" className="square" title="Remove this step" onClick={() => call("br_step_remove", row.step)}>
                  ✕
                </button>
              </span>
            </div>
          );
        }
        if (row.kind === "number") return <TextRow key={k} label={row.label} value={row.value} unit={row.unit} onCommit={(text) => call("br_step_edit", row.step, row.key, text)} />;
        if (row.kind === "choice") {
          return <ChoiceRow key={k} label={row.label} options={indexOptions(row.choices.split("|"))} value={String(row.pick)} onPick={(_, index) => call("br_step_choice", row.step, row.key, index)} />;
        }
        return <CheckRow key={k} label={row.label} checked={row.pick === 1} onToggle={(on) => call("br_step_choice", row.step, row.key, on ? 1 : 0)} />;
      })}
    </>
  );
}

/**
 * The placement steps of the selection, which the presenter applies in order after the
 * placement fields, and the list that adds a step.
 */
function PlacementSteps({ call }: { call: Call }) {
  const rows = useRows("stepModel");
  const kinds = useProperty("stepKindLabels") ?? [];
  const note = useProperty("placementNote") ?? "";
  return (
    <Section id="steps" title="Placement steps" help="part.steps">
      <StepRows rows={rows} call={call} />
      <Choice options={indexOptions(kinds)} value="" placeholder="Add a step…" onPick={(_, index) => call("br_step_add", index)} />
      <Note text={note} />
    </Section>
  );
}

/** The breaks of a hohlraum wall that is a list of sections: a height and a radius each. */
function SectionTable({ call }: { call: Call }) {
  const z = useProperty("partSectionZ") ?? [];
  const r = useProperty("partSectionR") ?? [];
  return (
    <div className="section-table">
      <span className="muted">Break</span>
      <span className="muted">z (mm)</span>
      <span className="muted">r (mm)</span>
      <span />
      {z.map((height, k) => {
        const inner = k > 0 && k < z.length - 1;
        return (
          <Fragment key={k}>
            <span>{k + 1}</span>
            <span title={inner ? undefined : "An end break lies at half the length. Edit the length to move it."}>
              <EditBox value={height} disabled={!inner} onCommit={(text) => call("br_section_edit", k, "z", text)} />
            </span>
            <EditBox value={r[k] ?? ""} onCommit={(text) => call("br_section_edit", k, "r", text)} />
            <button type="button" className="square" disabled={!inner} title="Remove this break and join the two sections beside it" onClick={() => call("br_section_remove", k)}>
              −
            </button>
          </Fragment>
        );
      })}
      <div className="section-table-foot">
        <Button text="Add break" tip="Split the longest section at its middle. The shape is unchanged." onClick={() => call("br_section_add")} />
      </div>
    </div>
  );
}

/** How the 3D view draws the selected components. The calculations ignore this setting. */
function DisplayRow({ call }: { call: Call }) {
  const labels = useProperty("displayLabels") ?? [];
  const display = useProperty("compDisplay") ?? 0;
  const selection = useProperty("selection") ?? "";
  return <ChoiceRow label="Draw as" help="view.display" tip="Draw the part opaque, semi-transparent, as a wireframe, or not at all; calculations are unaffected" options={indexOptions(labels)} value={String(display)} onPick={(_, index) => call("br_set_display", selection, index)} />;
}

/** The CAD file of a part that was read from one, with the commands that change the file. */
function CadFile({ call }: { call: Call }) {
  const file = useProperty("partFile") ?? "";
  const copy = useProperty("partCopy") ?? false;
  const exists = useProperty("partSourceExists") ?? false;
  const openFile = useOpenFile();
  if (file === "") return null;
  return (
    <>
      <Note text={`File: ${file}`} help="part.cad" />
      {copy && <Note text={exists ? "Read from the copy saved in the session." : "Read from the copy saved in the session. The file is not on this computer."} />}
      <Buttons>
        <Button text="Relink…" tip="Read this file's parts from another file" onClick={() => openFile({ title: "Read the part's CAD from another file", filters: CAD_FILES }, (path) => call("br_relink_part", path))} />
        {copy && <Button text="Read from the file" tip="Read the file on disk instead of the saved copy" disabled={!exists} onClick={() => call("br_part_from_source")} />}
      </Buttons>
    </>
  );
}

/** A free part: its identity and role, placement, dimensions, material, mesh, and display. */
export function PartPage() {
  const call = useCall();
  const kind = useProperty("partKind") ?? "";
  const info = useProperty("compInfo") ?? "";
  const count = useProperty("selectionCount") ?? 1;
  const name = useProperty("partName") ?? "";
  const role = useProperty("partRole") ?? 0;
  const roles = useProperty("roleLabels") ?? [];
  const foils = useProperty("foilNames") ?? [];
  const activeFoil = useProperty("activeFoil") ?? 0;
  const film = useProperty("partFilm") ?? false;
  const included = useProperty("compIncluded") ?? true;
  const selection = useProperty("selection") ?? "";
  const profile = useProperty("partProfile") ?? 0;
  const topEnd = useProperty("partTopEnd") ?? 1;
  const bottomEnd = useProperty("partBottomEnd") ?? 1;
  const closure = useProperty("partLehClosure") ?? false;
  const capsuleMesh = useProperty("partCapsuleMesh") ?? false;
  const twoSided = useProperty("partTwoSided") ?? false;
  const inward = useProperty("partInward") ?? false;
  const aperture = useProperty("partAperture") ?? false;
  const error = useProperty("targetError") ?? "";
  const fields = useRows("partFieldModel");
  const hohlraum = kind === "Hohlraum";
  const sphere = kind === "Sphere";
  return (
    <>
      <Note text={info === "" ? kind : `${kind}: ${info}`} help={kind === "VisRad object" ? "part.visrad" : hohlraum ? "part.hohlraum" : undefined} />
      {count > 1 && <Note text={`${count} components are selected. An edit applies to every selected part that has the field. The values shown are from the first part.`} />}
      <Section id="part.identity" title="Identity and role">
        <CadFile call={call} />
        <TextRow label="Name" value={name} tip="Letters, digits, and _" onCommit={(text) => call("br_edit_part", "name", text)} />
        {!hohlraum && <ChoiceRow label="Role" help="part.role" tip="What the analyses use the part as" options={indexOptions(roles)} value={String(role)} onPick={(_, index) => call("br_part_role", index)} />}
        {role === 2 && foils.length > 1 && (
          <CheckRow label="Active foil, which the foil analyses use" tip="The foil that the drive and the optimization report on" checked={foils[activeFoil] === name} onToggle={(on) => on && call("br_active_foil", foils.indexOf(name))} />
        )}
        {!hohlraum && <CheckRow label="Thin film, left out of the drive's cavity (a capsule tent or an LEH window)" tip="Keeps a thin film from sealing the drive's cavity" checked={film} onToggle={(on) => call("br_part_film", on)} />}
        <CheckRow label="Include in calculations (laser, x-ray drive, clearance)" tip="A part that is left out is drawn, but it enters no calculation" checked={included} onToggle={(on) => call("br_node_include", selection, on)} />
      </Section>
      <Section id="part.placement" title="Placement" help="part.placement" actions={<TriadButton />}>
        <PlacedIn what="the part" call={call} />
        <PositionIn label="Position in" call={call} />
        <FieldRows fields={fields} section="placement" call={call} />
        <MoveAlong what="the part" call={call} triadHelp />
        <Buttons>
          <Button text="Sweep along this axis…" tip="Step the part along this axis and check each step" onClick={() => call("br_sweep_part")} />
        </Buttons>
      </Section>
      {count <= 1 && <PlacementSteps call={call} />}
      {(hohlraum || hasFields(fields, "size")) && (
        <Section id="part.size" title="Dimensions" help={hohlraum ? "part.profile" : undefined}>
          {hohlraum && <ChoiceRow label="Profile" tip="The shape of the wall" options={PROFILES} value={String(profile)} onPick={(value) => call("br_edit_part", "profile", value)} />}
          {hohlraum && profile === 2 && <SectionTable call={call} />}
          <FieldRows fields={fields} section="size" call={call} />
          {hohlraum && <ChoiceRow label="Top end" tip="An entrance hole, a closed cap, or an open end" options={ENDS} value={String(topEnd)} onPick={(value) => call("br_edit_part", "top_end", value)} />}
          {hohlraum && <ChoiceRow label="Bottom end" tip="An entrance hole, a closed cap, or an open end" options={ENDS} value={String(bottomEnd)} onPick={(value) => call("br_edit_part", "bottom_end", value)} />}
          {hohlraum && <CheckRow label="Closing entrance holes" help="part.leh_closure" tip="Plasma closes the holes to x-rays during the pulse" checked={closure} onToggle={(on) => call("br_edit_part", "leh_closure", on ? "1" : "0")} />}
          <FieldRows fields={fields} section="closure" call={call} />
          {hohlraum && (
            <Buttons>
              <Button text="Add window" tip="A closed 1 mm window in the wall, at the midplane" onClick={() => call("br_add_window")} />
            </Buttons>
          )}
        </Section>
      )}
      {(!hohlraum || hasFields(fields, "material")) && (
        <Section id="part.material" title="Material and sidedness">
          <FieldRows fields={fields} section="material" call={call} />
          {!hohlraum && <CheckRow label="Two-sided (both sides radiate and absorb)" checked={twoSided} disabled={aperture} onToggle={(on) => call("br_part_flag", "two_sided", on)} />}
          {!hohlraum && <CheckRow label="Inward (radiates from the inside, or a flat part from its back)" checked={inward} onToggle={(on) => call("br_part_flag", "inward", on)} />}
          {!hohlraum && <CheckRow label="Aperture (transparent: rays pass, and its flux is the escaping flux)" checked={aperture} onToggle={(on) => call("br_part_flag", "aperture", on)} />}
        </Section>
      )}
      {(sphere || hasFields(fields, "mesh")) && (
        <Section id="part.mesh" title="Mesh">
          <FieldRows fields={fields} section="mesh" call={call} />
          {sphere && <CheckRow label="Capsule mesh (geodesic, with the capsule element size)" tip="Mesh the sphere as a capsule" checked={capsuleMesh} onToggle={(on) => call("br_edit_part", "capsule_mesh", on ? "1" : "0")} />}
        </Section>
      )}
      {/* The pieces of a hohlraum part have separate rows in the model tree, each with a display mode. */}
      {!hohlraum && (
        <Section id="part.display" title="Display">
          <DisplayRow call={call} />
        </Section>
      )}
      <ErrorText text={error} />
      <Buttons>
        <Button text={count > 1 ? `Remove ${count} selected` : "Remove part"} tip="Undo restores it" onClick={() => call("br_remove_selected")} />
        <Info topic="target.remove" />
      </Buttons>
    </>
  );
}

/** An assembly: its name, the frame that it is placed in, its origin and axis angles, and its commands. */
export function AssemblyPage() {
  const call = useCall();
  const info = useProperty("assemblyInfo") ?? "";
  const name = useProperty("partName") ?? "";
  const count = useProperty("selectionCount") ?? 1;
  const error = useProperty("targetError") ?? "";
  const fields = useRows("partFieldModel");
  return (
    <>
      <Note text={info} help="assembly.intro" />
      <Section id="assembly.identity" title="Identity">
        <TextRow label="Name" value={name} onCommit={(text) => call("br_edit_part", "name", text)} />
      </Section>
      <Section id="part.placement" title="Placement" actions={<TriadButton />}>
        <PlacedIn what="the assembly" call={call} />
        <PositionIn label="Origin in" call={call} />
        <FieldRows fields={fields} section="placement" call={call} />
        <MoveAlong what="the assembly and its members" call={call} triadHelp />
      </Section>
      {count <= 1 && <PlacementSteps call={call} />}
      <ErrorText text={error} />
      <Buttons>
        <Button text="Ungroup" tip="Remove the assembly and keep its members" onClick={() => call("br_ungroup_assembly")} />
        <Button text="Remove with its contents" tip="Remove the assembly and every part and assembly in it" onClick={() => call("br_remove_selected")} />
      </Buttons>
    </>
  );
}

/** A user frame or a port frame. A port frame has only its roll, because its axis belongs to the port. */
export function FramePage() {
  const call = useCall();
  const port = useProperty("framePort") ?? "";
  const info = useProperty("frameInfo") ?? "";
  const name = useProperty("partName") ?? "";
  const axes = useProperty("frameTriad") ?? false;
  const count = useProperty("selectionCount") ?? 1;
  const error = useProperty("targetError") ?? "";
  const fields = useRows("partFieldModel");
  const isPort = port !== "";
  return (
    <>
      <Note text={isPort ? `Port ${port}: ${info}` : info} help={isPort ? "frames.port" : "frames.intro"} />
      <Section id="frame.identity" title="Identity">
        <TextRow label="Name" value={name} onCommit={(text) => call("br_edit_part", "name", text)} />
        <CheckRow label="Draw its axes in the 3D view, also while it is not selected" help="frames.axes" tip="x is red, y is green, and z is blue, with the frame's name at its origin" checked={axes} onToggle={(on) => call("br_set_triad", "", on)} />
      </Section>
      <Section id="part.placement" title="Placement" actions={isPort ? undefined : <TriadButton />}>
        {!isPort && <PlacedIn what="the frame" call={call} />}
        {!isPort && <PositionIn label="Origin in" call={call} />}
        <FieldRows fields={fields} section="placement" call={call} />
        {!isPort && <MoveAlong what="the frame" call={call} triadHelp={false} />}
      </Section>
      {!isPort && count <= 1 && <PlacementSteps call={call} />}
      <ErrorText text={error} />
      <Buttons>
        <Button text="Frame in it" tip="Add a user frame placed in this one" onClick={() => call("br_add_frame")} />
        <Button text="Transform…" tip="Coordinates of a point or a direction between this frame and another" onClick={() => call("br_open_transform")} />
        <Button text="Remove frame" onClick={() => call("br_remove_selected")} />
      </Buttons>
    </>
  );
}

/** The Frames folder: a new user frame, a new port frame, and the coordinate transform. */
export function FramesPage() {
  const call = useCall();
  const count = useProperty("frameCount") ?? 0;
  const ports = useProperty("portChoices") ?? [];
  const error = useProperty("targetError") ?? "";
  const [port, setPort] = useState(0);
  const chosen = Math.min(port, Math.max(0, ports.length - 1));
  return (
    <>
      <Note text={count === 0 ? "No user frames" : count === 1 ? "1 user frame" : `${count} user frames`} help="frames.intro" />
      <Buttons>
        <Button text="Add frame" tip="A user frame at TCC, with the chamber's axes" onClick={() => call("br_add_frame")} />
        <Button text="Transform…" tip="Coordinates of a point or a direction between any two frames" onClick={() => call("br_open_transform")} />
      </Buttons>
      <Section id="frames.port" title="Port frame" help="frames.port">
        <ChoiceRow label="Port" tip="A port of the beam set" options={indexOptions(ports)} value={String(chosen)} disabled={ports.length === 0} onPick={(_, index) => setPort(index)} />
        <Buttons>
          <Button text="Add port frame" disabled={ports.length === 0} onClick={() => call("br_add_port_frame", chosen)} />
        </Buttons>
      </Section>
      <ErrorText text={error} />
    </>
  );
}

/** A component of the target: what it is, its role when it has one, and its display mode. */
export function ComponentPage() {
  const call = useCall();
  const info = useProperty("compInfo") ?? "";
  const roleable = useProperty("pieceRoleable") ?? false;
  const role = useProperty("pieceRole") ?? 0;
  const roles = useProperty("pieceRoleLabels") ?? [];
  const allowed = useProperty("pieceRoleAllowed") ?? [];
  return (
    <>
      <Note text={info} help="component.intro" />
      {roleable && <ChoiceRow label="Role" help="component.role" tip="What the analyses use this piece as" options={indexOptions(roles, allowed)} value={String(role)} onPick={(_, index) => call("br_piece_role", index)} />}
      <DisplayRow call={call} />
      <Buttons>
        <Button text="Target properties" onClick={() => call("br_select", "target")} />
      </Buttons>
    </>
  );
}

/** A diagnostic window in the hohlraum wall. */
export function WindowPage() {
  const call = useCall();
  const info = useProperty("compInfo") ?? "";
  const number = useProperty("windowNumber") ?? 0;
  const error = useProperty("targetError") ?? "";
  const row = useRows("windowModel").find((w) => w.number === number);
  const edit = (key: string) => (text: string) => call("br_edit_window", number, key, text);
  return (
    <>
      <Note text={info} help="part.windows" />
      {row !== undefined && (
        <Section id="window.shape" title="Position and shape">
          <TextRow label="Azimuth φ" value={row.phi} unit="° from +x" tip="The azimuth of the window's center, from the part's +x" onCommit={edit("phi")} />
          <TextRow label="Center z" value={row.z} unit="mm" tip="The height of the window's center along the axis" onCommit={edit("z")} />
          <CheckRow label="Round" tip="A disk on the unrolled wall. Otherwise the window is a rectangle." checked={row.round} onToggle={(on) => call("br_window_round", number, on)} />
          <TextRow label={row.round ? "Diameter" : "Width"} value={row.width} unit={row.round ? "mm" : "mm of arc"} tip={row.round ? "The diameter on the wall" : "The width along the circumference"} onCommit={edit("width")} />
          {!row.round && <TextRow label="Height" value={row.height} unit="mm along z" tip="The height along the hohlraum axis" onCommit={edit("height")} />}
        </Section>
      )}
      {row !== undefined && (
        <Section id="window.material" title="Material">
          <CheckRow label="Open (a hole: laser light and x-rays leave through it)" tip="An open window is a hole. A closed window is a wall patch." checked={row.open} onToggle={(on) => call("br_window_open", number, on)} />
          <TextRow label="Albedo" value={row.albedo} unit="fraction re-emitted" disabled={row.open} tip="The fraction of the incident x-ray flux that is re-emitted" onCommit={edit("albedo")} />
          <TextRow label="Conversion" value={row.conversion} unit="laser to x-ray" disabled={row.open} tip="The fraction of the absorbed laser power that is converted to x-rays" onCommit={edit("conversion")} />
        </Section>
      )}
      <Section id="part.display" title="Display">
        <DisplayRow call={call} />
      </Section>
      <ErrorText text={error} />
      <Buttons>
        <Button text="Remove window" tip="Remove this window from the hohlraum wall" onClick={() => call("br_remove_selected")} />
      </Buttons>
    </>
  );
}
