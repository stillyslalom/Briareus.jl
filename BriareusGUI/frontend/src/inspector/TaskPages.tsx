// This file contains the Properties pages for the analyses: the drive, pointing
// optimization, beam clearance check, placement sweep, and TaLIS rule checks. Each page
// shows the analysis settings, run and cancel buttons, and status line. The result charts
// and tables are in the results panes.

import type { ReactNode } from "react";
import { EditBox } from "../panels/EditBox";
import type { CompRow } from "../protocol";
import { useProperty, useRows } from "../session/session";
import { Button, Buttons, CheckRow, Choice, ChoiceRow, ErrorText, Note, Row, Section, TextRow, indexOptions, useCall, type Call, type Option } from "./controls";

const SAMPLING: Option[] = [
  { value: "quick", text: "Quick" },
  { value: "standard", text: "Standard (4× the points)" },
];

const AXES: Option[] = [
  { value: "0", text: "x" },
  { value: "1", text: "y" },
  { value: "2", text: "z" },
];

/** A row whose label is a check box. The check box switches the row on, and the text box contains its value. */
function CheckTextRow({
  label,
  checked,
  value,
  unit,
  tip,
  disabled,
  boxDisabled,
  onToggle,
  onCommit,
}: {
  label: string;
  checked: boolean;
  value: string;
  unit?: string;
  tip?: string;
  disabled?: boolean;
  /** Whether the text box is disabled while the check box stays enabled. */
  boxDisabled?: boolean;
  onToggle: (on: boolean) => void;
  onCommit: (text: string) => void;
}) {
  const check = (
    <label className="row-check">
      <input type="checkbox" checked={checked} disabled={disabled} onChange={(event) => onToggle(event.target.checked)} />
      <span>{label}</span>
    </label>
  );
  return (
    <Row label={check} tip={tip} unit={unit}>
      <EditBox value={value} onCommit={onCommit} disabled={disabled === true || boxDisabled === true} />
    </Row>
  );
}

/** The bar of a running job: the count of finished steps out of the total. */
function Progress({ done, total }: { done: number; total: number }) {
  return <progress className="task-progress" value={done} max={Math.max(1, total)} />;
}

/**
 * The status line of an analysis: the progress while it runs, a warning when the design
 * has changed since the result, and the outcome otherwise.
 */
function Status({ running, progress, stale, staleText, staleTip, text }: { running: boolean; progress: string; stale: boolean; staleText: string; staleTip: string; text: string }) {
  if (running) return <Note text={progress} />;
  if (stale) return <Note text={staleText} tip={staleTip} tone="warning" />;
  return <Note text={text} />;
}

/** One list per component: the role that the component has in a check. */
function RoleRows({ rows, roles, tip, disabled, onPick }: { rows: readonly CompRow[]; roles: readonly Option[]; tip: string; disabled: boolean; onPick: (name: string, role: string) => void }) {
  if (rows.length === 0) return <Note text="The target has no components." />;
  return (
    <>
      {rows.map((row) => (
        // A zero-width space after each underscore lets a long component name wrap there.
        <ChoiceRow key={row.name} label={row.label.replaceAll("_", "_​")} tip={tip} options={roles} value={row.role} disabled={disabled} onPick={(role) => onPick(row.name, role)} />
      ))}
    </>
  );
}

const BEAM_MODELS: Option[] = [
  { value: "fcone", text: "Briareus (f-cone)" },
  { value: "visrad", text: "VisRad profile" },
];

const COLOR_MODES: Option[] = [
  { value: "component", text: "Components" },
  { value: "laser", text: "Absorbed laser" },
  { value: "radiosity", text: "X-ray radiosity" },
  { value: "incident", text: "Incident x-ray flux" },
  { value: "omega1_disposition", text: "1ω disposition" },
  { value: "omega1_margin", text: "1ω clearance margin" },
  { value: "visrad_residual", text: "Absorbed laser, Briareus − VisRad" },
];

/** The drive page, with the view factors and x-ray drive, beam model, cavity, and unconverted light. */
export function DrivePage() {
  const call = useCall();
  const current = useProperty("driveCurrent") ?? false;
  const building = useProperty("driveBuilding") ?? false;
  // The drive at new beam settings is computed again in the background, without new view factors.
  const evaluating = useProperty("driveEvaluating") ?? false;
  const stale = useProperty("driveStale") ?? false;
  const status = useProperty("driveStatus") ?? "";
  const hasResult = useProperty("driveHasResult") ?? false;
  const summary = useProperty("driveSummary") ?? "";
  const beamModel = useProperty("beamModel") ?? "fcone";
  const cavity = useProperty("driveCavity") ?? false;
  const cavityPoint = useProperty("cavityPoint") ?? "";
  const cavitySummary = useProperty("cavitySummary") ?? "";
  const colorBy = useProperty("colorBy") ?? "component";
  const hasFoil = useProperty("hasFoil") ?? false;
  const foilNames = useProperty("foilNames") ?? [];
  const activeFoil = useProperty("activeFoil") ?? 0;
  const spotRadius = useProperty("spotRadius") ?? "";
  const ratio1 = useProperty("ucRatio1") ?? "";
  const ratio2 = useProperty("ucRatio2") ?? "";
  const prepulse1 = useProperty("ppOmega1") ?? "";
  const prepulse2 = useProperty("ppOmega2") ?? "";
  const prepulseStart = useProperty("ppStart") ?? "";
  const prepulseStop = useProperty("ppStop") ?? "";
  const threshold = useProperty("irrThreshold") ?? "";
  const unconverted = useProperty("unconvertedText") ?? "";
  return (
    <>
      <Buttons>
        <Button text={current ? "Compute again" : "Compute drive"} primary={!current} disabled={building} tip="Build the view factors and compute the drive (Ctrl+R)" onClick={() => call("br_build")} />
      </Buttons>
      <Status running={building || evaluating} progress={status} stale={stale} staleText="Out of date: compute again" staleTip="The target, ports, or settings changed" text={status} />
      {hasResult && summary !== "" && <p className="task-summary">{summary}</p>}
      <Section id="drive.model" title="Beam model" help="drive.model">
        <ChoiceRow label="Deposition" tip="How each beam deposits its light" options={BEAM_MODELS} value={beamModel} onPick={(value) => call("br_beam_model", value)} />
      </Section>
      <Section id="drive.cavity" title="Cavity" help="drive.cavity">
        <CheckRow label="Cavity around a point" tip="Compute the x-ray drive on the surfaces around the point only"checked={cavity} onToggle={(on) => call("br_cavity", on)} />
        {cavity && <TextRow label="Point" value={cavityPoint} unit="x, y, z mm" tip="A point in the cavity's free space" onCommit={(text) => call("br_cavity_point", text)} />}
        {cavity && <Note text={cavitySummary} />}
      </Section>
      <Section id="drive.show" title="Show">
        <ChoiceRow
          label="Color the target by"
          tip="Component, drive field (W/cm²), or the TaLIS check's 1ω verdict or margin"
          options={COLOR_MODES}
          value={colorBy}
          onPick={(value) => call("br_set_color", value)}
        />
        {foilNames.length > 1 && (
          <ChoiceRow label="Active foil" tip="The foil to which the drive and optimization results refer" options={indexOptions(foilNames)} value={String(activeFoil)} onPick={(_, index) => call("br_active_foil", index)} />
        )}
        {hasFoil && <TextRow label="Spot radius" value={spotRadius} unit="mm about the foil center" tip="The radius of the spot used for the foil statistics" onCommit={(text) => call("br_set_spot_radius", text)} />}
      </Section>
      <Section id="drive.unconverted" title="Unconverted light" help="drive.unconverted">
        <TextRow label="1ω power ratio" value={ratio1} unit="of each beam's 3ω power" tip="The 1ω power as a fraction of the 3ω power; leave blank to disable" onCommit={(text) => call("br_unconverted_ratio", 1, text)} />
        <TextRow label="2ω power ratio" value={ratio2} unit="of each beam's 3ω power" tip="The 2ω power as a fraction of the 3ω power; leave blank to disable" onCommit={(text) => call("br_unconverted_ratio", 2, text)} />
        <TextRow label="1ω prepulse" value={prepulse1} unit="TW per beam" tip="A flat 1ω power per beam over the prepulse window; leave blank to disable" onCommit={(text) => call("br_prepulse", 1, text)} />
        <TextRow label="2ω prepulse" value={prepulse2} unit="TW per beam" tip="A flat 2ω power per beam, on the beams with 2ω light switched on; leave blank to disable" onCommit={(text) => call("br_prepulse", 2, text)} />
        <TextRow label="Prepulse from" value={prepulseStart} unit="ns" tip="The start of the prepulse window" onCommit={(text) => call("br_prepulse", 3, text)} />
        <TextRow label="Prepulse to" value={prepulseStop} unit="ns" tip="The end of the prepulse window" onCommit={(text) => call("br_prepulse", 4, text)} />
        <TextRow label="Plasma threshold" value={threshold} unit="W/cm² (irradiance checks)" tip="The irradiance threshold for the checks (default 10⁸ W/cm²)" onCommit={(text) => call("br_irr_threshold", text)} />
        <Note text={unconverted} />
      </Section>
    </>
  );
}

const FREE_FIELDS = [
  { key: "z", label: "Aim z (chamber)", unit: "± mm", tip: "The aim z varies within ± this distance of the beam table value" },
  { key: "r", label: "Aim r (chamber)", unit: "± mm", tip: "The radial aim offset varies within ± this distance" },
  { key: "phi", label: "Tangential offset", unit: "± mm", tip: "The tangential aim offset varies within ± this distance" },
  { key: "u", label: "Aim u (frame x)", unit: "± mm in the aim frame", tip: "The aim along the aim frame's x axis (across the face for a foil frame)" },
  { key: "v", label: "Aim v (frame y)", unit: "± mm in the aim frame", tip: "The aim along the aim frame's y axis (across the face for a foil frame)" },
  { key: "w", label: "Aim w (frame z)", unit: "± mm in the aim frame", tip: "The aim along the aim frame's z axis (along the normal for a foil frame)" },
  { key: "defocus", label: "Defocus", unit: "± mm", tip: "The defocus varies within ± this distance of the beam table value" },
  { key: "power", label: "Power", unit: "± fraction of the start value", tip: "The power varies within ± this fraction of the beam table value" },
] as const;

type FreeField = (typeof FREE_FIELDS)[number];

/** One free field of the optimization: whether it is free, and how far it may move. */
function FreeRow({ field, disabled, call }: { field: FreeField; disabled: boolean; call: Call }) {
  const free = useProperty(`optFree_${field.key}`) ?? false;
  const delta = useProperty(`optDelta_${field.key}`) ?? "";
  return (
    <CheckTextRow
      label={field.label}
      checked={free}
      value={delta}
      unit={field.unit}
      tip={field.tip}
      disabled={disabled}
      onToggle={(on) => call("br_opt_free", field.key, on)}
      onCommit={(text) => call("br_opt_edit", field.key, text)}
    />
  );
}

const MODES = [1, 2, 3, 4] as const;

/** The weight of one Legendre degree in the objective. */
function ModeWeight({ degree, disabled, call }: { degree: (typeof MODES)[number]; disabled: boolean; call: Call }) {
  const weight = useProperty(`optW${degree}`) ?? "";
  return (
    <label title={`The weight of mode ℓ = ${degree}; 0 excludes the mode`}>
      <span className="row-unit">ℓ{degree}</span>
      <EditBox value={weight} disabled={disabled} onCommit={(text) => call("br_opt_edit", `w${degree}`, text)} />
    </label>
  );
}

const OBJECTIVES: Option[] = [
  { value: "legendre", text: "Capsule symmetry, axisymmetric (Pₗ/P₀)" },
  { value: "ylm", text: "Capsule symmetry, 3D (all m)" },
  { value: "face", text: "Observed face uniformity" },
  { value: "irradiance", text: "Foil spot uniformity" },
];

/** The pointing optimization page, with the free fields and their bounds, objective, keep-outs, and limits. */
export function OptimizePage() {
  const call = useCall();
  const running = useProperty("optRunning") ?? false;
  const hasQuads = useProperty("hasQuads") ?? false;
  const by = useProperty("optBy") ?? "group";
  const objective = useProperty("optObjective") ?? "legendre";
  const observedKind = useProperty("observedKind") ?? "";
  const hold = useProperty("optHold") ?? false;
  const capsule = useProperty("optCapsule") ?? false;
  const capsuleMin = useProperty("optCapsuleMin") ?? "";
  const keepout = useProperty("optKeepout") ?? false;
  const keepoutMin = useProperty("optKeepoutMin") ?? "";
  const uniformity = useProperty("optUniformity") ?? "";
  const spill = useProperty("optSpill") ?? "";
  const iterations = useProperty("optIterations");
  const evaluations = useProperty("optMaxEvaluations");
  const error = useProperty("optError") ?? "";
  const driveCurrent = useProperty("driveCurrent") ?? false;
  const hasResult = useProperty("optHasResult") ?? false;
  const applied = useProperty("optApplied") ?? false;
  const progress = useProperty("optProgress") ?? "";
  const groupings: Option[] = [{ value: "group", text: "Cone" }, ...(hasQuads ? [{ value: "quad", text: "Quad" }] : []), { value: "beam", text: "Beam" }];
  const modes = objective === "legendre" || objective === "ylm";
  const face = objective === "face";
  const foil = objective === "irradiance";
  return (
    <>
      <Section id="optimize.free" title="Free fields and bounds">
        <ChoiceRow label="Group by" tip="The beams that share one set of free values" options={groupings} value={by} disabled={running} onPick={(value) => call("br_opt_set_by", value)} />
        {FREE_FIELDS.map((field) => (
          <FreeRow key={field.key} field={field} disabled={running} call={call} />
        ))}
      </Section>
      <Section id="optimize.objective" title="Objective" help="optimize.weights">
        <ChoiceRow
          label="Minimize"
          tip="The quantity to minimize: the capsule modes, or the nonuniformity on the face or the foil"
          options={OBJECTIVES}
          value={objective}
          disabled={running}
          onPick={(value) => call("br_opt_objective", value)}
        />
        {modes && (
          <Row label="Mode weights" tip="The weight of each degree ℓ in the objective; 0 excludes the degree" fit>
            <span className="mode-weights">
              {MODES.map((degree) => (
                <ModeWeight key={degree} degree={degree} disabled={running} call={call} />
              ))}
            </span>
          </Row>
        )}
        {!foil && (
          <CheckRow
            label={face ? "Hold the mean face drive" : "Hold the mean capsule drive"}
            tip={face ? "Keep the face's area-mean x-ray flux at its start value" : "Keep the capsule's mean drive at its start value"}
            checked={hold}
            disabled={running}
            onToggle={(on) => call("br_opt_hold", on)}
          />
        )}
        {!foil && observedKind === "capsule" && (
          <CheckTextRow
            label="Capsule keep-out"
            checked={capsule}
            value={capsuleMin}
            unit="mm clearance"
            tip="The minimum clearance between each beam's worst-case envelope and the capsule"
            disabled={running}
            boxDisabled={!capsule}
            onToggle={(on) => call("br_opt_capsule", on)}
            onCommit={(text) => call("br_opt_edit", "capsule_min", text)}
          />
        )}
        {!foil && (
          <CheckTextRow
            label="LEH keep-out"
            checked={keepout}
            value={keepoutMin}
            unit="mm clearance"
            tip="The minimum clearance between each beam's worst-case envelope and the LEH rims"
            disabled={running}
            boxDisabled={!keepout}
            onToggle={(on) => call("br_opt_keepout", on)}
            onCommit={(text) => call("br_opt_edit", "keepout_min", text)}
          />
        )}
        {face && (
          <TextRow label="Uniformity weight" value={uniformity} unit="× (RMS/start RMS)²" tip="The weight on the face's nonuniformity; at 1, the drive shape takes priority" disabled={running} onCommit={(text) => call("br_opt_edit", "uniformity", text)} />
        )}
        {foil && <TextRow label="Spill weight" value={spill} unit="power outside the spot" tip="The weight on the power that misses the spot" disabled={running} onCommit={(text) => call("br_opt_edit", "spill", text)} />}
      </Section>
      <Section id="optimize.limits" title="Limits">
        <TextRow label="Iterations" value={iterations === undefined ? "" : String(iterations)} unit="L-BFGS-B iterations" tip="The maximum number of optimizer iterations" disabled={running} onCommit={(text) => call("br_opt_edit", "iterations", text)} />
        <TextRow
          label="Evaluations"
          value={evaluations === undefined ? "" : String(evaluations)}
          unit="of the objective"
          tip="The maximum number of objective evaluations, which bounds the run time"
          disabled={running}
          onCommit={(text) => call("br_opt_edit", "max_evaluations", text)}
        />
      </Section>
      <ErrorText text={error} />
      <Buttons>
        <Button text="Optimize" primary disabled={running || !driveCurrent} tip="Optimize the pointing in the background" onClick={() => call("br_opt_start")} />
        <Button text="Cancel" disabled={!running} tip="Stop the optimization and keep the best design found" onClick={() => call("br_opt_cancel")} />
        <Button text={applied ? "Applied" : "Apply result"} disabled={!hasResult || applied || running} tip="Write the optimized pointing into the beam table" onClick={() => call("br_opt_accept")} />
      </Buttons>
      {driveCurrent ? <Note text={progress} /> : <Note text="Compute the drive first (Compute ▸ Drive)." tone="warning" />}
    </>
  );
}

const CLEARANCE_ROLES: Option[] = [
  { value: "target", text: "Target" },
  { value: "hardware", text: "Check clearance" },
  { value: "none", text: "Ignore" },
];

const MAP_SURFACES: Option[] = [
  { value: "sphere", text: "Sphere about TCC" },
  { value: "plane", text: "Plane" },
];

/** The beam clearance page, with the component roles, envelope and errors, and keep-out map. */
export function ClearancePage() {
  const call = useCall();
  const components = useRows("compModel");
  const running = useProperty("rvRunning") ?? false;
  const talisRunning = useProperty("tlRunning") ?? false;
  const peak = useProperty("rvPeak") ?? "";
  const pointing = useProperty("rv_pointing") ?? "";
  const targetOffset = useProperty("rv_target_offset") ?? "";
  const hardware = useProperty("rv_hardware_tolerance") ?? "";
  const focus = useProperty("rv_focus") ?? "";
  const wings = useProperty("rvWings") ?? false;
  const quality = useProperty("rvQuality") ?? "quick";
  const error = useProperty("rvError") ?? "";
  const done = useProperty("rvDone") ?? 0;
  const total = useProperty("rvTotal") ?? 0;
  const stale = useProperty("rvStale") ?? false;
  const brief = useProperty("rvBrief") ?? "";
  const status = useProperty("rvStatus") ?? "";
  const blocked = useProperty("rvBlocked") ?? "";
  const mapShown = useProperty("cmShown") ?? false;
  const mapShadows = useProperty("cmShadows") ?? false;
  const mapSurface = useProperty("cmSurface") ?? "sphere";
  const mapRadius = useProperty("cmRadius") ?? "";
  const mapPoint = useProperty("cmPoint") ?? "";
  const mapNormal = useProperty("cmNormal") ?? "";
  const mapExtent = useProperty("cmExtent") ?? "";
  const mapError = useProperty("cmError") ?? "";
  const mapStale = useProperty("cmStale") ?? false;
  const mapText = useProperty("cmText") ?? "";
  const locked = running || talisRunning;
  const plane = mapSurface === "plane";
  return (
    <>
      <ErrorText text={error} />
      <Buttons>
        <Button text="Check clearance" primary disabled={running || blocked !== ""} tip={blocked === "" ? "Check the clearance in the background" : `${blocked}.`} onClick={() => call("br_rv_start")} />
        <Button text="Cancel" disabled={!running} tip="Stop the check and keep the results for the beams already checked" onClick={() => call("br_rv_cancel")} />
      </Buttons>
      {!running && blocked !== "" && <Note text={`${blocked}.`} tone="warning" />}
      {running && <Progress done={done} total={total} />}
      <Status
        running={running}
        progress={`Checked ${done} of ${total} beams`}
        stale={stale}
        staleText={`Out of date. ${brief}`}
        staleTip="The beams, target, or settings changed since this check"
        text={status}
      />
      <Section id="clearance.errors" title="Envelope and errors" help="clearance.errors">
        <TextRow label="Contour" value={peak} unit="of each spot's peak" tip="The spot contour that bounds the beam, as a fraction of the peak" disabled={locked} onCommit={(text) => call("br_rv_edit", "peak_fraction", text)} />
        <TextRow label="Pointing error" value={pointing} unit="mm" tip="The displacement of each aim point in any direction across the beam" disabled={locked} onCommit={(text) => call("br_rv_edit", "pointing", text)} />
        <TextRow label="Target positioning" value={targetOffset} unit="mm" tip="The displacement of the whole target from its nominal position" disabled={locked} onCommit={(text) => call("br_rv_edit", "target_offset", text)} />
        <TextRow label="Hardware tolerance" value={hardware} unit="mm" tip="The fabrication and assembly tolerance of the hardware" disabled={locked} onCommit={(text) => call("br_rv_edit", "hardware_tolerance", text)} />
        <TextRow label="Focus error" value={focus} unit="± mm" tip="The shift of best focus along each beam, both ways" disabled={locked} onCommit={(text) => call("br_rv_edit", "focus", text)} />
        <CheckRow label="Far-field wings" tip="Count the NIF far-field wings (1% halo, 10⁻³ scatter) in the envelope"checked={wings} disabled={locked} onToggle={(on) => call("br_rv_wings", on)} />
        <ChoiceRow label="Sampling" tip="Quick: coarser, faster sampling; Standard: finer sampling" options={SAMPLING} value={quality} disabled={locked} onPick={(value) => call("br_rv_quality", value)} />
      </Section>
      <Section id="clearance.components" title={`Components (${components.length})`} collapsed>
        <div className="bounded-list">
          <RoleRows rows={components} roles={CLEARANCE_ROLES} tip="Whether the component intercepts the beams, needs clearance from them, or is ignored" disabled={running} onPick={(name, role) => call("br_rv_role", name, role)} />
        </div>
      </Section>
      <Section id="clearance.map" title="Keep-out map">
        <CheckRow
          label="Show the keep-out map"
          tip="Color a sphere about TCC or a plane by the light and the lines of sight that cross it"
          checked={mapShown}
          onToggle={(on) => call("br_cm_show", on)}
        />
        <CheckRow label="Shadowed by the target" tip="Gray out the light and lines of sight that the target already blocks" checked={mapShadows} onToggle={(on) => call("br_cm_shadows", on)} />
        <ChoiceRow
          label="Surface"
          tip="Sphere: directions from TCC at one distance; Plane: a slice through the mounting zone"
          options={MAP_SURFACES}
          value={plane ? "plane" : "sphere"}
          onPick={(value) => call("br_cm_surface", value)}
        />
        {!plane && <TextRow label="Radius" value={mapRadius} unit="mm from TCC" tip="The planned hardware distance from TCC" onCommit={(text) => call("br_cm_radius", text)} />}
        {plane && <TextRow label="Point" value={mapPoint} unit="x, y, z mm" tip="A point on the plane, at the center of the map" onCommit={(text) => call("br_cm_edit", "point", text)} />}
        {plane && <TextRow label="Normal" value={mapNormal} unit="x, y, z" tip="The plane's normal vector" onCommit={(text) => call("br_cm_edit", "normal", text)} />}
        {plane && <TextRow label="Half-width" value={mapExtent} unit="mm" tip="The map spans this distance on each side of the point" onCommit={(text) => call("br_cm_edit", "extent", text)} />}
        <ErrorText text={mapError} />
        {mapShown &&
          (mapStale ? (
            <Note text={`Out of date. ${mapText}`} tip="The beams, diagnostics, or settings changed since this map; switch it off and on to update" tone="warning" />
          ) : (
            <Note text={mapText} />
          ))}
      </Section>
    </>
  );
}

const SWEEP_MODES: Option[] = [
  { value: "0", text: "Position along an axis" },
  { value: "1", text: "Placement step value" },
];

const SWEEP_SAMPLING: Option[] = [
  { value: "quick", text: "Quick" },
  { value: "standard", text: "Standard" },
];

/** A check of the sweep with its label that wraps. */
function SweepCheck({ label, tip, checked, disabled, name, call }: { label: ReactNode; tip: string; checked: boolean; disabled: boolean; name: string; call: Call }) {
  return <CheckRow label={label} tip={tip} checked={checked} disabled={disabled} onToggle={(on) => call("br_sw_check", name, on)} />;
}

/** The placement sweep page, with the moving part, values, and checks at each step. */
export function SweepPage() {
  const call = useCall();
  const running = useProperty("swRunning") ?? false;
  const subjects = useProperty("swSubjects") ?? [];
  const subject = useProperty("swSubject") ?? -1;
  const mode = useProperty("swMode") ?? 0;
  const stepChoices = useProperty("swStepChoices") ?? [];
  const stepIndex = useProperty("swStepIndex") ?? -1;
  const numbers = useProperty("swNumbers") ?? [];
  const number = useProperty("swNumber") ?? -1;
  const axis = useProperty("swAxis") ?? 2;
  const frames = useProperty("swFrames") ?? [];
  const frame = useProperty("swFrame") ?? 0;
  const start = useProperty("sw_start") ?? "";
  const stop = useProperty("sw_stop") ?? "";
  const step = useProperty("sw_step") ?? "";
  const stepUnit = useProperty("swUnit") ?? "";
  const steps = useProperty("swSteps") ?? 0;
  const clearance = useProperty("sw_clearance") ?? false;
  const los = useProperty("sw_los") ?? false;
  const capture = useProperty("sw_capture") ?? false;
  const optimize = useProperty("sw_optimize") ?? false;
  const hasFoil = useProperty("hasFoil") ?? false;
  const objects = useProperty("swObjects") ?? [];
  const object = useProperty("swObject") ?? 0;
  const losTheta = useProperty("sw_los_theta") ?? "";
  const losPhi = useProperty("sw_los_phi") ?? "";
  const quality = useProperty("swQuality") ?? "quick";
  const error = useProperty("swError") ?? "";
  const done = useProperty("swDone") ?? 0;
  const total = useProperty("swTotal") ?? 0;
  const stale = useProperty("swStale") ?? false;
  const brief = useProperty("swBrief") ?? "";
  const status = useProperty("swStatus") ?? "";
  const byStep = mode === 1;
  const unit = byStep ? stepUnit : "mm";
  const foilTip = "Needs a backlighter foil (a part with the foil role)";
  return (
    <>
      <Section id="sweep.move" title="Move">
        <ChoiceRow label="Part" tip="The part to move; parts placed in its frame move with it" options={indexOptions(subjects)} value={String(subject)} placeholder="(add a part)" disabled={running} onPick={(_, index) => call("br_sw_subject", index)} />
        <ChoiceRow label="Vary" help="sweep.steps" tip="Move along an axis, or vary a placement step" options={SWEEP_MODES} value={String(mode)} disabled={running} onPick={(_, index) => call("br_sw_mode", index)} />
        {byStep && (
          <ChoiceRow
            label="Step"
            tip="The placement step whose parameter the sweep varies"
            options={indexOptions(stepChoices)}
            value={String(stepIndex)}
            placeholder={stepChoices.length === 0 ? "(the part has no placement steps)" : "(choose a step)"}
            disabled={running}
            onPick={(_, index) => call("br_sw_step", index)}
          />
        )}
        {byStep && (
          <ChoiceRow label="Parameter" tip="The step parameter to vary" options={indexOptions(numbers)} value={String(number)} placeholder="(choose a step)" disabled={running} onPick={(_, index) => call("br_sw_number", index)} />
        )}
        {!byStep && (
          <Row label="Along" fit>
            <span className="inline">
              <Choice className="short" options={AXES} value={String(axis)} tip="The axis along which the part moves" disabled={running} onPick={(_, index) => call("br_sw_axis", index)} />
              <span>of</span>
              <Choice options={indexOptions(frames)} value={String(frame)} tip="The frame that defines the move axis" disabled={running} onPick={(_, index) => call("br_sw_frame", index)} />
            </span>
          </Row>
        )}
        <TextRow label="From" value={start} unit={byStep ? unit : "mm shift"} tip={byStep ? "The first value" : "The first shift from the current position"} disabled={running} onCommit={(text) => call("br_sw_edit", "start", text)} />
        <TextRow label="To" value={stop} unit={unit} tip="The last value" disabled={running} onCommit={(text) => call("br_sw_edit", "stop", text)} />
        <TextRow label="Increment" value={step} unit={steps > 0 ? `${unit}, ${steps} steps` : unit} tip="The change from one step to the next" disabled={running} onCommit={(text) => call("br_sw_edit", "step", text)} />
      </Section>
      <Section id="sweep.checks" title="Checks at each step">
        <SweepCheck name="clearance" label="Beam clearance (the clearance check's components, envelope, and errors)" tip="Check the beam clearance at each step" checked={clearance} disabled={running} call={call} />
        <SweepCheck
          name="los"
          label="Line of sight from the backlighter foil"
          tip={hasFoil ? "Check whether the target blocks the line of sight" : foilTip}
          checked={los}
          disabled={running || !hasFoil}
          call={call}
        />
        {los && (
          <div className="task-nested">
            <ChoiceRow label="Through" tip="The part that the line of sight crosses" options={indexOptions(objects)} value={String(object)} disabled={running} onPick={(_, index) => call("br_sw_object", index)} />
            <TextRow
              label="Toward θ"
              value={losTheta}
              unit="° (leave blank for the foil-to-object direction)"
              tip="The polar angle of the line of sight; a blank field uses the direction from the foil to the object"
              disabled={running}
              onCommit={(text) => call("br_sw_edit", "los_theta", text)}
            />
            <TextRow label="φ" value={losPhi} unit="°" tip="The azimuth of the line of sight" disabled={running} onCommit={(text) => call("br_sw_edit", "los_phi", text)} />
          </div>
        )}
        <SweepCheck
          name="capture"
          label="Power captured by the foil (minimum fraction per beam)"
          tip={hasFoil ? "The minimum fraction of a beam's power that the active foil absorbs" : foilTip}
          checked={capture}
          disabled={running || !hasFoil}
          call={call}
        />
        <SweepCheck name="optimize" label="Optimize the pointing again at each step (with the Optimization settings)" tip="Optimize the pointing again at each step (slow)" checked={optimize} disabled={running} call={call} />
        <ChoiceRow label="Sampling" tip="Quick: coarser, faster sampling; Standard: finer sampling" options={SWEEP_SAMPLING} value={quality === "standard" ? "standard" : "quick"} disabled={running} onPick={(value) => call("br_sw_quality", value)} />
      </Section>
      <ErrorText text={error} />
      <Buttons>
        <Button text="Sweep" primary disabled={running} tip="Check each step in the background" onClick={() => call("br_sw_start")} />
        <Button text="Cancel" disabled={!running} tip="Stop the sweep and keep the steps already checked" onClick={() => call("br_sw_cancel")} />
      </Buttons>
      {running && <Progress done={done} total={total} />}
      <Status running={running} progress={`Step ${done} of ${total}`} stale={stale} staleText={`Out of date. ${brief}`} staleTip="The design or the settings changed since this sweep" text={status} />
    </>
  );
}

const TALIS_ROLES: Option[] = [
  { value: "capture", text: "Capture" },
  { value: "hardware", text: "Check 3ω and 1ω clearance" },
  { value: "diagnostic", text: "Diagnostic: 3ω, and 10–25 mm from 1ω" },
  { value: "none", text: "Ignore" },
];

const PIVOTS: Option[] = [
  { value: "tcc", text: "TCC" },
  { value: "aim", text: "Aim point" },
  { value: "max", text: "TCC or aim point, whichever is farther" },
  { value: "point", text: "A point (x, y, z mm)" },
];

/** The TaLIS rule-check page, with the component roles, rule tolerance, and 1ω rules. */
export function TalisPage() {
  const call = useCall();
  const components = useRows("talisCompModel");
  const running = useProperty("tlRunning") ?? false;
  const sampling = useProperty("rvQuality") ?? "quick";
  const tolerance = useProperty("tlTolerance") ?? "";
  const pivot = useProperty("tlPivot") ?? "tcc";
  const pivotPoint = useProperty("tlPivotPoint") ?? "";
  const incidencePower = useProperty("tlIncidencePower") ?? "";
  const incidenceArea = useProperty("tlIncidenceArea") ?? "";
  const omega1 = useProperty("tlOmega1") ?? false;
  const tight = useProperty("tlTight") ?? "";
  const hideCurved = useProperty("tlHideCurved") ?? false;
  const error = useProperty("tlError") ?? "";
  const stale = useProperty("tlStale") ?? false;
  const brief = useProperty("tlBrief") ?? "";
  const status = useProperty("tlStatus") ?? "";
  return (
    <>
      <Section id="talis.components" title="Components">
        <RoleRows
          rows={components}
          roles={TALIS_ROLES}
          tip="Capture: capture and incidence rules; Hardware: 3ω and 1ω clearance; Diagnostic: 3ω clearance and 10–25 mm from 1ω light"
          disabled={running}
          onPick={(name, role) => call("br_tl_role", name, role)}
        />
      </Section>
      <Section id="talis.tolerance" title="Rule tolerance" help="talis.tolerance">
        <Note text={`The checks use the clearance check's errors and ${sampling} sampling.`} />
        <TextRow label="Tolerance" value={tolerance} unit="degrees (0 disables)" tip="The rotation of the component off nominal, in the worst direction" disabled={running} onCommit={(text) => call("br_tl_edit", "tolerance", text)} />
        <ChoiceRow label="Pivot for r" tip="The pivot of the tolerance rotation, from which r is measured" options={PIVOTS} value={pivot} disabled={running} onPick={(value) => call("br_tl_pivot", value)} />
        {pivot === "point" && <TextRow label="Pivot point" value={pivotPoint} unit="x, y, z (mm)" tip="In the chamber frame (TCC)" disabled={running} onCommit={(text) => call("br_tl_edit", "pivot_point", text)} />}
        <CheckRow label="1ω rules" tip="Also check the 1ω rules, which apply to NIF beams only"checked={omega1} disabled={running} onToggle={(on) => call("br_tl_omega1", on)} />
        {omega1 && (
          <TextRow
            label="Tight below"
            value={tight}
            unit="mm of 1ω margin (0 to 5)"
            tip="With the target colored by 1ω disposition, hardware within this margin of the 1ω footprints is drawn amber"
            disabled={running}
            onCommit={(text) => call("br_tl_tight", text)}
          />
        )}
        {omega1 && (
          <CheckRow
            label="Show hardware safe by curvature as clear"
            tip="Hardware with |R| < 2 or 5 mm is safe by curvature; with 1ω disposition coloring, only tight, review, and failing hardware stays colored"
            checked={hideCurved}
            disabled={running}
            onToggle={(on) => call("br_tl_hide_curved", on)}
          />
        )}
      </Section>
      <Section id="talis.incidence" title="Incidence" help="talis.incidence">
        <TextRow label="Steep-face power" value={incidencePower} unit="% of power (0 disables)" tip="Steep faces that intercept less of the beam power are excluded from the incidence rule" disabled={running} onCommit={(text) => call("br_tl_edit", "incidence_power", text)} />
        <TextRow label="Steep-face area" value={incidenceArea} unit="mm² (0 disables)" tip="Steep faces that cover less of the beam cross-section are excluded from the incidence rule" disabled={running} onCommit={(text) => call("br_tl_edit", "incidence_area", text)} />
      </Section>
      <ErrorText text={error} />
      <Buttons>
        <Button text="Run TaLIS checks" primary disabled={running} tip="Run the checks in the background" onClick={() => call("br_tl_start")} />
        <Button text="Cancel" disabled={!running} tip="Stop the checks" onClick={() => call("br_tl_cancel")} />
      </Buttons>
      <Status running={running} progress="Checking…" stale={stale} staleText={`Out of date. ${brief}`} staleTip="The beams, target, or settings changed since this check" text={status} />
    </>
  );
}
