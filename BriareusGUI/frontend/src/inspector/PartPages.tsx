// This file contains the Properties pages for target nodes: parts, assemblies, frames, the
// Frames folder, components, and diagnostic windows. The presenter supplies every label,
// value, and choice, so a page only arranges them.

import { Fragment, useState } from "react";
import { useStore } from "zustand";
import type { FieldRow, StepRow } from "../protocol";
import { EditBox } from "../panels/EditBox";
import { useProperty, useRows, useSession } from "../session/session";
import { CAD_FILES, useOpenFile } from "../shell/files";
import { PairSection } from "./PairSection";
import { useOverlays } from "../shell/overlays";
import { parsePorts, portListPrompt } from "../viewport/ports";
import { startTriad, stopTriad, triadStore } from "../viewport/triadStore";
import { Button, Buttons, CheckRow, Choice, ChoiceRow, ErrorText, Info, MIXED, Note, Row, Section, TextRow, indexOptions, useCall, type Call } from "./controls";

const COORDINATES = indexOptions(["Cartesian (x, y, z)", "Cylindrical (r, φ, z)", "Spherical (r, θ, φ)"]);
const AXES = indexOptions(["x", "y", "z"]);
const PROFILES = indexOptions(["Cylinder", "Frustraum", "Sections"]);
const ENDS = indexOptions(["Closed cap", "Entrance hole", "Open end"]);

/**
 * Return a test for the settings that differ among the selected parts, frames, and
 * assemblies. The argument is a presenter property or a field key. The presenter updates
 * the list only for those three selection kinds.
 */
function useMixed(): (key: string) => boolean {
  const mixed = useProperty("partMixed") ?? [];
  return (key) => mixed.includes(key);
}

/** Return the value of a list for index `value`, or no value when the setting is mixed. */
const pick = (value: number, mixed: boolean) => (mixed ? "" : String(value));

/** The presenter's fields of one section, in the presenter's order. */
function FieldRows({ fields, section, call }: { fields: readonly FieldRow[]; section: string; call: Call }) {
  return (
    <>
      {fields
        .filter((row) => row.section === section)
        .map((row) => (
          <TextRow key={row.key} label={row.label} value={row.value} unit={row.unit} tip={row.tip} placeholder={row.placeholder} onCommit={(text) => call("br_edit_part", row.key, text)} />
        ))}
    </>
  );
}

const hasFields = (fields: readonly FieldRow[], section: string) => fields.some((row) => row.section === section);

/** The selection's parent frame. A change leaves the selection in place. */
function PlacedIn({ what, call, help }: { what: string; call: Call; help?: string }) {
  const labels = useProperty("frameLabels") ?? [];
  const mixed = useMixed();
  // The presenter reports -1 after a rejected change, which shows the first frame.
  const frame = Math.max(0, useProperty("partFrame") ?? 0);
  return (
    <ChoiceRow
      label="Parent frame"
      help={help}
      tip={`The frame in which ${what} is placed; changing it does not move ${what}`}
      options={indexOptions(labels)}
      value={pick(frame, mixed("partFrame"))}
      placeholder={MIXED}
      onPick={(_, index) => call("br_part_frame", index)}
    />
  );
}

function PositionIn({ label, call }: { label: string; call: Call }) {
  const coords = useProperty("partCoords") ?? 0;
  const mixed = useMixed();
  return <ChoiceRow label={label} tip="The coordinates of the position fields" options={COORDINATES} value={pick(coords, mixed("partCoords"))} placeholder={MIXED} onPick={(_, index) => call("br_part_coords", index)} />;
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
          <Choice className="short" options={AXES} value={String(axis)} tip={`The axis along which ${what} moves`} onPick={(_, index) => call("br_move_axis", index)} />
          <span>of</span>
          <Choice options={indexOptions(frames)} value={String(frame)} tip="The frame that defines the move axis" onPick={(_, index) => call("br_move_frame", index)} />
        </span>
      </Row>
      <Row label="by" tip="Step size for nudge buttons and snapped triad moves">
        <span className="inline">
          <EditBox className="short" value={step} onCommit={(text) => call("br_move_step", text)} />
          <span className="row-unit">mm</span>
          <button type="button" className="square" title={`Move ${what} back along the axis`} onClick={() => call("br_nudge_part", -1)}>
            −
          </button>
          <button type="button" className="square" title={`Move ${what} forward along the axis`} onClick={() => call("br_nudge_part", 1)}>
            +
          </button>
        </span>
      </Row>
      <ChoiceRow label="Triad axes" help="part.triad" tip="Coordinate axes for triad translations and rotations" options={indexOptions(triadAxesLabels)} value={String(triadAxes)} onPick={(_, index) => call("br_triad_axes", index)} />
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
    <button type="button" className={on ? "pressed" : undefined} title={on ? "Hide the placement triad (Esc)" : "Move with the placement triad in the 3D view (G)"} onClick={() => (on ? stopTriad() : startTriad(subject))}>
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
                <button type="button" title="Sweep a parameter of this step through a range" onClick={() => call("br_step_sweep", row.step)}>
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
        <Button text="Add break" tip="Split the longest section at its middle without changing the shape" onClick={() => call("br_section_add")} />
      </div>
    </div>
  );
}

/**
 * How the 3D view draws the selected components. The calculations ignore this setting.
 * With `mixed`, the selected components have different modes.
 */
function DisplayRow({ call, mixed }: { call: Call; mixed?: boolean }) {
  const labels = useProperty("displayLabels") ?? [];
  const display = useProperty("compDisplay") ?? 0;
  const selection = useProperty("selection") ?? "";
  return (
    <ChoiceRow
      label="Draw as"
      help="view.display"
      tip="Opaque, semi-transparent, wireframe, or hidden; calculations are unaffected"
      options={indexOptions(labels)}
      value={pick(display, mixed === true)}
      placeholder={MIXED}
      onPick={(_, index) => call("br_set_display", selection, index)}
    />
  );
}

/**
 * The prompt to prepare a CAD target, shown on the target's page and on CAD parts while
 * no part of a design with CAD mesh parts has a role, as after an import.
 */
export function CadPrepPrompt() {
  const call = useCall();
  const unprepared = useProperty("cadUnprepared") ?? false;
  if (!unprepared) return null;
  return (
    <Section id="target.cadprep" title="CAD preparation" help="part.cad">
      <Note text="The CAD parts have no roles yet. Prepare CAD target splits them into pieces, suggests a role for each part, and previews the fitted curved faces." />
      <Buttons>
        <Button primary text="Prepare CAD target…" tip="Split pieces, assign roles, and preview curved-face fits" onClick={() => call("br_open_cad_prep")} />
      </Buttons>
    </Section>
  );
}

/** The CAD file of the selected parts, with the commands that change the file. */
function CadFile({ file, call }: { file: string; call: Call }) {
  const copy = useProperty("partCopy") ?? false;
  const exists = useProperty("partSourceExists") ?? false;
  const openFile = useOpenFile();
  return (
    <>
      <Note text={file} />
      {copy && <Note text={exists ? "Loaded from the copy saved in the session." : "Loaded from the copy saved in the session. The file is not on this computer."} />}
      <Buttons>
        <Button text="Relink…" tip="Load this file's parts from another file" onClick={() => openFile({ title: "Load the part's CAD from another file", filters: CAD_FILES }, (path) => call("br_relink_part", path))} />
        {copy && <Button text="Reload from file" tip="Load the file on disk instead of the saved copy" disabled={!exists} onClick={() => call("br_part_from_source")} />}
      </Buttons>
    </>
  );
}

/**
 * The read-only geometry of the selected part, measured on its built mesh in chamber
 * coordinates: the bounding box, and the parameters of an exact curved surface. The
 * presenter sends no rows for several parts.
 */
function GeometryRows() {
  const labels = useProperty("partGeometryLabels") ?? [];
  const values = useProperty("partGeometryValues") ?? [];
  if (labels.length === 0) return null;
  return (
    <Section id="part.geometry" title="Geometry" help="part.geometry">
      {labels.map((label, k) => (
        <Row key={label} label={label}>
          <span className="readout">{values[k] ?? ""}</span>
        </Row>
      ))}
    </Section>
  );
}

/**
 * A free part, or several. The sections are ordered by use: placement, geometry,
 * dimensions, material, role, mesh, display, and the source file. With several parts
 * selected, the page shows the settings that every part has, and a setting that differs
 * is marked.
 */
export function PartPage() {
  const call = useCall();
  const kind = useProperty("partKind") ?? "";
  const summary = useProperty("partSummary") ?? "";
  const anyHohlraum = useProperty("partHohlraum") ?? false;
  const count = useProperty("selectionCount") ?? 1;
  const name = useProperty("partName") ?? "";
  const file = useProperty("partFile") ?? "";
  const unprepared = useProperty("cadUnprepared") ?? false;
  const role = useProperty("partRole") ?? 0;
  const roles = useProperty("roleLabels") ?? [];
  const roleAllowed = useProperty("partRoleAllowed") ?? [];
  const includeError = useProperty("partIncludeError") ?? "";
  const foils = useProperty("foilNames") ?? [];
  const activeFoil = useProperty("activeFoil") ?? 0;
  const film = useProperty("partFilm") ?? false;
  const inDrive = useProperty("partInDrive") ?? true;
  const inChecks = useProperty("partInChecks") ?? true;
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
  const mixed = useMixed();
  const one = count <= 1;
  // The hohlraum controls need every selected part to be a hohlraum, and the role, film,
  // flag, and display controls need none.
  const hohlraum = kind === "Hohlraum";
  const sphere = kind === "Sphere";
  const surface = !anyHohlraum;
  return (
    <>
      <Note text={summary} help={kind === "VisRad object" ? "part.visrad" : hohlraum ? "part.hohlraum" : undefined} />
      {one && <TextRow label="Name" value={name} tip="Letters, digits, and _" onCommit={(text) => call("br_edit_part", "name", text)} />}
      {file !== "" && <CadPrepPrompt />}
      <Section id="part.placement" title="Placement" help="part.placement" actions={<TriadButton />}>
        <PlacedIn what="the part" call={call} />
        <PositionIn label="Position in" call={call} />
        <FieldRows fields={fields} section="placement" call={call} />
        <MoveAlong what="the part" call={call} triadHelp />
        <Buttons>
          <Button text="Sweep along this axis…" tip="Step the part along this axis and check each step" onClick={() => call("br_sweep_part")} />
        </Buttons>
      </Section>
      {one && <PlacementSteps call={call} />}
      <GeometryRows />
      <PairSection />
      {(hohlraum || hasFields(fields, "size")) && (
        <Section id="part.size" title="Dimensions" help={hohlraum ? "part.profile" : undefined}>
          {hohlraum && <ChoiceRow label="Profile" tip="The shape of the wall" options={PROFILES} value={pick(profile, mixed("partProfile"))} placeholder={MIXED} onPick={(value) => call("br_edit_part", "profile", value)} />}
          {hohlraum && one && profile === 2 && <SectionTable call={call} />}
          <FieldRows fields={fields} section="size" call={call} />
          {hohlraum && <ChoiceRow label="Top end" tip="Entrance hole, closed cap, or open end" options={ENDS} value={pick(topEnd, mixed("partTopEnd"))} placeholder={MIXED} onPick={(value) => call("br_edit_part", "top_end", value)} />}
          {hohlraum && <ChoiceRow label="Bottom end" tip="Entrance hole, closed cap, or open end" options={ENDS} value={pick(bottomEnd, mixed("partBottomEnd"))} placeholder={MIXED} onPick={(value) => call("br_edit_part", "bottom_end", value)} />}
          {hohlraum && (
            <CheckRow label="Closing entrance holes" help="part.leh_closure" tip="Plasma closes the holes to x-rays during the pulse" checked={closure} mixed={mixed("partLehClosure")} onToggle={(on) => call("br_edit_part", "leh_closure", on ? "1" : "0")} />
          )}
          <FieldRows fields={fields} section="closure" call={call} />
          {hohlraum && one && (
            <Buttons>
              <Button text="Add window" tip="A closed 1 mm window in the wall, at the midplane" onClick={() => call("br_add_window")} />
            </Buttons>
          )}
        </Section>
      )}
      {(surface || hasFields(fields, "material")) && (
        <Section id="part.material" title="Material and sidedness">
          <FieldRows fields={fields} section="material" call={call} />
          {surface && <CheckRow label="Two-sided" tip="Both sides radiate and absorb" checked={twoSided} mixed={mixed("partTwoSided")} disabled={aperture && !mixed("partAperture")} onToggle={(on) => call("br_part_flag", "two_sided", on)} />}
          {surface && (
            <CheckRow label="Flip radiating side" tip="Reverse the radiating and absorbing face of a one-sided part" checked={inward} mixed={mixed("partInward")} onToggle={(on) => call("br_part_flag", "inward", on)} />
          )}
          {surface && <CheckRow label="Aperture" tip="Transparent aperture: rays pass through, and flux is escaping flux" checked={aperture} mixed={mixed("partAperture")} onToggle={(on) => call("br_part_flag", "aperture", on)} />}
        </Section>
      )}
      <Section id="part.role" title="Role and inclusion" help="part.include">
        {surface && (
          <ChoiceRow
            label="Role"
            help="part.role"
            tip={one ? "Analysis role for this part (only one part can be Observed)" : "Analysis role for these parts (select a single part to set Observed)"}
            options={indexOptions(roles, roleAllowed)}
            value={pick(role, mixed("partRole"))}
            placeholder={MIXED}
            onPick={(_, index) => call("br_part_role", index)}
          />
        )}
        {one && role === 2 && foils.length > 1 && (
          <CheckRow label="Active foil" tip="Use this foil for drive and optimization statistics" checked={foils[activeFoil] === name} onToggle={(on) => on && call("br_active_foil", foils.indexOf(name))} />
        )}
        {surface && <CheckRow label="Translucent film" tip="Exclude a capsule tent or LEH window from the drive cavity" checked={film} mixed={mixed("partFilm")} onToggle={(on) => call("br_part_film", on)} />}
        <CheckRow label="Include in laser and x-ray drive" tip="Include this part in laser deposition and x-ray drive" checked={inDrive} mixed={mixed("partInDrive")} onToggle={(on) => call("br_part_include", "drive", on)} />
        <CheckRow label="Include in clearance and TaLIS checks" tip={aperture && !mixed("partAperture") ? "Checks apply to surfaces only, not apertures" : "Include this part in beam clearance and TaLIS checks"} checked={inChecks} mixed={mixed("partInChecks")} disabled={aperture && !mixed("partAperture")} onToggle={(on) => call("br_part_include", "checks", on)} />
        {includeError !== "" && (
          <p className="note error-text" role="alert">
            {includeError}
          </p>
        )}
        {file !== "" && !unprepared && (
          <Buttons>
            <Button text="Prepare CAD target…" tip="Split pieces, assign roles, and preview curved-face fits" onClick={() => call("br_open_cad_prep")} />
          </Buttons>
        )}
      </Section>
      {(sphere || hasFields(fields, "mesh")) && (
        <Section id="part.mesh" title="Mesh">
          <FieldRows fields={fields} section="mesh" call={call} />
          {sphere && <CheckRow label="Capsule mesh" tip="A geodesic mesh with the capsule element size" checked={capsuleMesh} mixed={mixed("partCapsuleMesh")} onToggle={(on) => call("br_edit_part", "capsule_mesh", on ? "1" : "0")} />}
        </Section>
      )}
      {/* The pieces of a hohlraum part have separate rows in the model tree, each with a display mode. */}
      {surface && (
        <Section id="part.display" title="Display">
          <DisplayRow call={call} mixed={mixed("compDisplay")} />
        </Section>
      )}
      {file !== "" && (
        <Section id="part.file" title="Source file" help="part.cad" collapsed>
          <CadFile file={file} call={call} />
        </Section>
      )}
      <ErrorText text={error} />
      <Buttons>
        <Button text={count > 1 ? `Remove ${count} selected` : "Remove part"} tip={count > 1 ? "Undo restores the removed items" : "Undo restores the removed part"} onClick={() => call("br_remove_selected")} />
        <Info topic="target.remove" />
      </Buttons>
    </>
  );
}

/** The assembly page, with the assembly name, parent frame, origin, axis angles, and commands. */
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
        <CheckRow label="Draw axes in the 3D view" help="frames.axes" tip="Draw the axes even when the frame is not selected; x is red, y is green, and z is blue" checked={axes} onToggle={(on) => call("br_set_triad", "", on)} />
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
        <Button text="Add child frame" tip="Add a user frame whose parent is this frame" onClick={() => call("br_add_frame")} />
        <Button text="Transform…" tip="Convert a point or direction between this frame and another" onClick={() => call("br_open_transform")} />
        <Button text="Remove frame" onClick={() => call("br_remove_selected")} />
      </Buttons>
    </>
  );
}

/** The Frames folder page, with commands for new user frames and port frames, and the coordinate transform. */
export function FramesPage() {
  const call = useCall();
  const count = useProperty("frameCount") ?? 0;
  const ports = useProperty("portChoices") ?? [];
  const error = useProperty("targetError") ?? "";
  const [port, setPort] = useState(0);
  const chosen = Math.min(port, Math.max(0, ports.length - 1));
  // "Other port…" opens the searchable list of beam ports and diagnostic ports that
  // Insert ▸ Port frame… also opens.
  const { client } = useSession();
  const overlays = useOverlays();
  const otherPort = () =>
    void client
      .call("br_port_list", "all")
      .then((value) => overlays.search(portListPrompt(parsePorts(value), "Add a port frame", (name) => call("br_add_named_port_frame", name))))
      .catch(() => undefined);
  return (
    <>
      <Note text={count === 0 ? "No user frames" : count === 1 ? "1 user frame" : `${count} user frames`} help="frames.intro" />
      <Buttons>
        <Button text="Add frame" tip="A user frame at TCC, with the chamber's axes" onClick={() => call("br_add_frame")} />
        <Button text="Transform…" tip="Convert a point or direction between any two frames" onClick={() => call("br_open_transform")} />
      </Buttons>
      <Section id="frames.port" title="Port frame" help="frames.port">
        <ChoiceRow label="Port" tip="A port of the beam set" options={indexOptions(ports)} value={String(chosen)} disabled={ports.length === 0} onPick={(_, index) => setPort(index)} />
        <Buttons>
          <Button text="Add port frame" disabled={ports.length === 0} onClick={() => call("br_add_port_frame", chosen)} />
          <Button text="Other port…" tip="Search the beam ports and diagnostic ports by name or angle" onClick={otherPort} />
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
      {roleable && <ChoiceRow label="Role" help="component.role" tip="How the analyses treat this piece" options={indexOptions(roles, allowed)} value={String(role)} onPick={(_, index) => call("br_piece_role", index)} />}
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
          <TextRow label="Azimuth φ" value={row.phi} unit="° from +x" tip="Azimuth of the window center from the part's +x axis" onCommit={edit("phi")} />
          <TextRow label="Center z" value={row.z} unit="mm" tip="Height of the window center along the axis" onCommit={edit("z")} />
          <CheckRow label="Round" tip="Disk on the unrolled wall (rectangle when unchecked)" checked={row.round} onToggle={(on) => call("br_window_round", number, on)} />
          <TextRow label={row.round ? "Diameter" : "Width"} value={row.width} unit={row.round ? "mm" : "mm of arc"} tip={row.round ? "Window diameter on the wall" : "Window width along the circumference"} onCommit={edit("width")} />
          {!row.round && <TextRow label="Height" value={row.height} unit="mm along z" tip="Window height along the hohlraum axis" onCommit={edit("height")} />}
        </Section>
      )}
      {row !== undefined && (
        <Section id="window.material" title="Material">
          <CheckRow label="Open" tip="Open windows transmit laser light and x-rays; closed windows act as wall patches" checked={row.open} onToggle={(on) => call("br_window_open", number, on)} />
          <TextRow label="Albedo" value={row.albedo} unit="fraction re-emitted" disabled={row.open} tip="Re-emitted fraction of incident x-ray flux" onCommit={edit("albedo")} />
          <TextRow label="Conversion" value={row.conversion} unit="laser to x-ray" disabled={row.open} tip="Fraction of absorbed laser power converted to x-rays" onCommit={edit("conversion")} />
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
