// This file contains the Properties pages for the target, beam set, and selected beams.

import { useEffect, useId, useState } from "react";
import { EditBox } from "../panels/EditBox";
import { useProperty } from "../session/session";
import { STL_FILES, useOpenFile } from "../shell/files";
import { Button, Buttons, Choice, ChoiceRow, ErrorText, MIXED, Note, Row, Section, TextRow, indexOptions, useCall, type Call, type Option } from "./controls";

const RESOLUTIONS: Option[] = [
  { value: "coarse", text: "Coarse: about 0.5% in P2 and P4, under 1 s" },
  { value: "standard", text: "Standard: about 0.1%, a few seconds" },
  { value: "fine", text: "Fine: converged, tens of seconds" },
  { value: "custom", text: "Custom element sizes", disabled: true },
];

const PART_KINDS = [
  ["sphere", "Sphere"],
  ["disk", "Disk"],
  ["annulus", "Washer"],
  ["rectangle", "Rectangle"],
  ["cylinder", "Cylinder"],
  ["cone", "Cone"],
  ["hohlraum", "Hohlraum"],
] as const;

/** The target: the mesh element sizes, and the commands that insert parts, windows, assemblies, and frames. */
export function TargetPage() {
  const call = useCall();
  const openFile = useOpenFile();
  const summary = useProperty("targetSummary") ?? "";
  const parts = useProperty("partCount") ?? 0;
  const resolution = useProperty("targetResolution") ?? "standard";
  const h = useProperty("mesh_h") ?? "";
  const capsuleH = useProperty("mesh_capsule_h") ?? "";
  const hasHohlraum = useProperty("hasHohlraum") ?? false;
  const error = useProperty("targetError") ?? "";
  return (
    <>
      <Note text={summary} />
      {parts === 0 && <Note text="The target is empty. Insert a part below, or start from a ready-made target." />}
      <Section id="target.mesh" title="Mesh" help="target.mesh">
        <ChoiceRow label="Preset" options={RESOLUTIONS} value={resolution} onPick={(value) => call("br_set_resolution", value)} />
        <TextRow label="Element size" value={h} unit="mm (walls, caps, parts)" tip="The largest element side, unless a part sets another" onCommit={(text) => call("br_edit_mesh", "h", text)} />
        <TextRow label="Capsule element size" value={capsuleH} unit="mm" tip="The element size on capsule spheres, which sets the accuracy of P4" onCommit={(text) => call("br_edit_mesh", "capsule_h", text)} />
      </Section>
      <Section id="target.insert" title="Insert" help="target.insert">
        <Buttons>
          {PART_KINDS.map(([kind, text]) => (
            <Button key={kind} text={text} tip="Insert at TCC" onClick={() => call("br_add_part", kind)} />
          ))}
          <Button text="STL mesh…" tip="Insert a part from a CAD export" onClick={() => openFile({ title: "Insert a part from an STL mesh", filters: STL_FILES }, (path) => call("br_add_stl", path))} />
        </Buttons>
        <Buttons>
          <Button text="Diagnostic window" disabled={!hasHohlraum} tip={hasHohlraum ? "A closed 1 mm window in the hohlraum's wall" : "A window needs a hohlraum"} onClick={() => call("br_add_window")} />
          <Button text="Assembly" tip="Group the selected parts" onClick={() => call("br_new_assembly")} />
          <Button text="Frame" tip="A named origin and axes" onClick={() => call("br_add_frame")} />
        </Buttons>
      </Section>
      <ErrorText text={error} />
    </>
  );
}

const BEAM_STYLES: Option[] = [
  { value: "rays", text: "Rays (axis to intercept)" },
  { value: "volumes", text: "Volumes (envelope)" },
  { value: "off", text: "Hidden" },
];

const BEAM_COLORS: Option[] = [
  { value: "group", text: "Cone" },
  { value: "clearance", text: "Clearance status" },
  { value: "talis", text: "TaLIS status" },
  { value: "roe", text: "Outage tier" },
];

/** The beam set: the facility and its presets, switching every beam, and how the beams are drawn. */
export function BeamsPage() {
  const call = useCall();
  const summary = useProperty("beamsSummary") ?? "";
  const facility = useProperty("facility") ?? "";
  const facilityKeys = useProperty("facilityKeys") ?? [];
  const facilityLabels = useProperty("facilityLabels") ?? [];
  const presetKeys = useProperty("presetKeys") ?? [];
  const presetLabels = useProperty("presetLabels") ?? [];
  const preset = useProperty("preset") ?? "";
  const beamCount = useProperty("beamCount") ?? 0;
  const hasQuads = useProperty("hasQuads") ?? false;
  const style = useProperty("beamStyle") ?? "rays";
  const color = useProperty("beamColor") ?? "group";
  const length = useProperty("beamLength") ?? "";
  const roeText = useProperty("roeText") ?? "";
  const roeBeamText = useProperty("roeBeamText") ?? "";
  const error = useProperty("beamsError") ?? "";
  const warnings = useProperty("beamsWarnings") ?? "";
  // The preset to load: the loaded one until the user picks another. Imported beams do
  // not match any preset, so the list shows a placeholder until a preset is picked.
  const [picked, setPicked] = useState(preset);
  useEffect(() => setPicked(preset), [preset, facility]);
  const presets = presetKeys.map((value, k) => ({ value, text: presetLabels[k] ?? value }));
  const chosen = presetKeys.includes(picked) ? picked : "";
  const unloaded = beamCount === 0 ? "None loaded" : "Imported beams";
  return (
    <>
      <Note text={summary} />
      <Section id="beams.facility" title="Facility" help="beams.facility">
        <ChoiceRow
          label="Facility"
          tip="Sets the beams, listed diagnostics, and checks"
          options={facilityKeys.map((value, k) => ({ value, text: facilityLabels[k] ?? value }))}
          value={facility}
          onPick={(value) => call("br_set_facility", value)}
        />
        {beamCount === 0 && <Note text="This facility has no built-in beam set. Import a beam table." />}
        {presets.length > 0 && (
          <Row label="Preset" help="beams.preset" tip="The facility's beam sets, aimed for this target" fit>
            <span className="inline">
              <Choice options={presets} value={chosen} placeholder={unloaded} onPick={setPicked} />
              <button type="button" title={chosen === "" ? "Choose a preset to load" : "Replace the beams with this preset"} disabled={chosen === ""} onClick={() => call("br_load_preset", chosen)}>
                Load
              </button>
            </span>
          </Row>
        )}
      </Section>
      <Section id="beams.switch" title="Switch">
        <Buttons>
          <Button text="All on" tip="Switch every beam on" onClick={() => call("br_tree_on", "beams", true)} />
          <Button text="All off" tip="Switch every beam off" onClick={() => call("br_tree_on", "beams", false)} />
          {hasQuads && <Button text="Split quads" tip="Represent every quad as its four beams" onClick={() => call("br_split_quads", "beams")} />}
          {hasQuads && <Button text="Merge quads" tip="Represent every quad as one beam" onClick={() => call("br_merge_quads", "beams")} />}
        </Buttons>
      </Section>
      <Section id="beams.display" title="Display" help="beams.display">
        <ChoiceRow label="Draw beams as" tip="Draw the beams as rays or volumes, or hide them; calculations are unaffected" options={BEAM_STYLES} value={style} onPick={(value) => call("br_beam_style", value)} />
        <ChoiceRow label="Color beams by" tip="Cone, status in the latest check, or outage tier" options={BEAM_COLORS} value={color} onPick={(value) => call("br_beam_color", value)} />
        <TextRow label="Drawn length" value={length} unit="mm before the aim" tip="Leave empty for an automatic length" onCommit={(text) => call("br_beam_length", text)} />
      </Section>
      <Section id="beams.outages" title="Outages">
        <Buttons>
          <Button text="Scan outages" tip="Score the effect of losing each beam and quad" onClick={() => call("br_roe_start")} />
        </Buttons>
        <Note text={roeText} />
        <Note text={roeBeamText} />
      </Section>
      <ErrorText text={error} />
      <Note text={warnings} tone="warning" />
    </>
  );
}

const HARMONICS = ["1ω", "2ω", "3ω"] as const;

/**
 * The selected beams' light by harmonic, with one row for the calculations and one for the
 * drawing. `matrix` contains one character per box, calculation row first: "1" for on, "0"
 * for off, "2" for mixed, and "-" for a harmonic without a footprint.
 */
function LightMatrix({ matrix, live, mixedOn, selection, call }: { matrix: string; live: readonly boolean[]; mixedOn: boolean; selection: string; call: Call }) {
  const box = (at: number) => {
    const state = matrix.charAt(at);
    const harmonic = at % 3;
    const use = at < 3;
    const none = state === "-";
    // The 1ω and 2ω light is in the drive only after its power ratio is set in the Drive properties.
    const waiting = use && harmonic < 2 && live[harmonic] !== true;
    const name = HARMONICS[harmonic];
    const tip = none
      ? `These beams have no ${name} footprint`
      : waiting
        ? `Set the ${name} power ratio in the Drive properties first`
        : use
          ? harmonic === 2
            ? mixedOn
              ? "Some of these beams are off"
              : "The beams are on"
            : `${name} light in the drive`
          : harmonic === 2
            ? "Draw the beams (drawing only)"
            : `Draw the ${name} footprint`;
    return (
      <input
        key={at}
        type="checkbox"
        title={tip}
        aria-label={`${name}, ${use ? "in calculations" : "drawn"}`}
        checked={state === "1" || state === "2"}
        ref={(input) => {
          if (input !== null) input.indeterminate = state === "2";
        }}
        disabled={none || waiting}
        onChange={(event) => call("br_beam_dot", selection, use ? "use" : "draw", harmonic + 1, event.target.checked)}
      />
    );
  };
  return (
    <div className="light-matrix">
      <span />
      {HARMONICS.map((name, k) => (
        <strong key={name} className={`harmonic-${k + 1}`}>
          {name}
        </strong>
      ))}
      <span>In calculations</span>
      {[0, 1, 2].map(box)}
      <span>Drawn</span>
      {[3, 4, 5].map(box)}
    </div>
  );
}

/** The group of the selected beams, and the box that moves them to another group. */
function GroupRows({ call }: { call: Call }) {
  const cluster = useProperty("bnCluster") ?? "";
  const names = useProperty("clusterNames") ?? [];
  const selKind = useProperty("selKind") ?? "";
  const selKey = useProperty("selKey") ?? "";
  const count = useProperty("selectionCount") ?? 1;
  const [target, setTarget] = useState(cluster);
  useEffect(() => setTarget(cluster), [cluster]);
  const list = useId();
  const name = target.trim();
  return (
    <>
      <Note text={cluster === "" ? "The selection spans several groups." : `In group ${cluster}.`} />
      <Row label="Move to" tip="An existing group, or a new name">
        <span className="inline">
          <input value={target} list={list} onChange={(event) => setTarget(event.target.value)} />
          <datalist id={list}>
            {names.map((group) => (
              <option key={group} value={group} />
            ))}
          </datalist>
          <button type="button" title="Move the selected beams to this group" disabled={name === "" || name === cluster} onClick={() => call("br_set_cluster", name)}>
            Move
          </button>
        </span>
      </Row>
      {selKind === "group" && count === 1 && (
        <Row label="Rename group" tip="A new name for this group">
          <EditBox value={selKey} onCommit={(text) => call("br_rename_cluster", text)} />
        </Row>
      )}
    </>
  );
}

/** The page for the selected beams, which can be groups, quads, or beams. An edit changes only its field, for every selected beam. */
export function BeamPage() {
  const call = useCall();
  const info = useProperty("bnInfo") ?? "";
  const matrix = useProperty("bnMatrix") ?? "";
  const live = useProperty("ucLive") ?? [];
  const on = useProperty("bnOn") ?? 1;
  const selection = useProperty("selection") ?? "";
  const mirrored = useProperty("bnMirrored") ?? false;
  const powerUnit = useProperty("bnPowerUnit") ?? "beam";
  const z = useProperty("bn_z") ?? "";
  const r = useProperty("bn_r") ?? "";
  const phi = useProperty("bn_phi") ?? "";
  const defocus = useProperty("bn_defocus") ?? "";
  const power = useProperty("bn_power") ?? "";
  const aimChoices = useProperty("aimChoices") ?? [];
  const aimFrame = useProperty("bnAimFrame") ?? 0;
  const aimLabel = useProperty("bnAimFrameLabel") ?? "";
  const aimX = useProperty("bn_aim_x") ?? "";
  const aimY = useProperty("bn_aim_y") ?? "";
  const aimZ = useProperty("bn_aim_z") ?? "";
  const split = useProperty("bnSplit") ?? 0;
  const merge = useProperty("bnMerge") ?? 0;
  const spread = useProperty("bnSpread") ?? [];
  const error = useProperty("beamsError") ?? "";
  const edit = (field: string) => (text: string) => call("br_edit_node", field, text);
  // A field whose quads differ is empty, with the placeholder "mixed" and the range as its
  // tooltip; `at` indexes `bnSpread`, which follows the presenter's `SET_FIELDS`.
  const mixed = (at: number, tip: string) => {
    const range = spread[at] ?? "";
    return range === "" ? { tip } : { tip: range, placeholder: "mixed" };
  };
  const aimTip = `Aim point coordinate (${aimLabel})`;
  const perQuad = powerUnit === "quad";
  return (
    <>
      <Note text={info} />
      <Section id="beam.light" title="Light">
        <LightMatrix matrix={matrix} live={live} mixedOn={on === 2} selection={selection} call={call} />
      </Section>
      <Section id="beam.pointing" title="Pointing" help="beams.pointing">
        <TextRow label="Aim z" value={z} unit={mirrored ? "mm, mirrored below TCC" : "mm"} {...mixed(0, mirrored ? "The aim along the hohlraum axis, mirrored for the lower beams" : "The aim along the hohlraum axis")} onCommit={edit("z")} />
        <TextRow label="Aim r" value={r} unit="mm toward the port azimuth" {...mixed(1, "The radial aim offset in the port azimuth (on NIF, the quad's azimuth)")} onCommit={edit("r")} />
        <TextRow label="Tangential offset" value={phi} unit="mm, counterclockwise" {...mixed(2, "The aim offset across that azimuth")} onCommit={edit("phi")} />
        <TextRow label="Defocus" value={defocus} unit="mm, + beyond the aim" {...mixed(3, "The distance from the aim point to best focus; positive values place focus beyond the aim")} onCommit={edit("defocus")} />
        <TextRow label="Power" value={power} unit={perQuad ? "TW per quad" : "TW per beam"} {...mixed(4, perQuad ? "The 3ω power of each selected quad, shared by its beams" : "The 3ω power of each selected beam")} onCommit={edit("power")} />
      </Section>
      <Section id="beam.aim" title="Aim point" help="beams.aim">
        <ChoiceRow
          label="Aim frame"
          tip="The frame of the aim point; the beams move with this frame"
          options={indexOptions(aimChoices)}
          value={String(aimFrame)}
          placeholder={MIXED}
          onPick={(_, index) => call("br_aim_frame", index)}
        />
        <TextRow label="x" value={aimX} unit="mm" {...mixed(5, aimTip)} onCommit={edit("aim_x")} />
        <TextRow label="y" value={aimY} unit="mm" {...mixed(6, aimTip)} onCommit={edit("aim_y")} />
        <TextRow label="z" value={aimZ} unit="mm" {...mixed(7, aimTip)} onCommit={edit("aim_z")} />
        <Buttons>
          <Button text="Aim at the frame's center" disabled={aimFrame < 0} tip="Point the beams at the frame's origin" onClick={() => call("br_aim_at_frame")} />
        </Buttons>
        <ErrorText text={error} />
      </Section>
      <Section id="beam.group" title="Group" help="beams.group">
        <GroupRows call={call} />
      </Section>
      {(split > 0 || merge > 0) && (
        <Section id="beam.quads" title="Quads" help="beams.quad">
          <Buttons>
            {split > 0 && <Button text={split === 1 ? "Split into beams" : `Split ${split} quads into beams`} tip="Four beams per quad, each from a separate port" onClick={() => call("br_split_quads", "")} />}
            {merge > 0 && <Button text={merge === 1 ? "Merge into quad" : `Merge into ${merge} quads`} tip="Restore one beam per quad" onClick={() => call("br_merge_quads", "")} />}
          </Buttons>
        </Section>
      )}
      <Section id="beam.view" title="View">
        <Buttons>
          <Button text="Look along beam" tip="View the target from the beam's port" onClick={() => call("br_look_along_beam")} />
          <Button text="Fit selection" tip="Fit the 3D view to the selected beams" onClick={() => call("br_fit_selection")} />
        </Buttons>
      </Section>
    </>
  );
}
