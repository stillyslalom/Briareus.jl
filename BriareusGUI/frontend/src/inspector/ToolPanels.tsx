// The floating panels that the Compute and Target menus open: the retune of the pulses to a
// reference drive, and the guided preparation of a CAD target.

import { useCallback, useEffect, useState } from "react";
import { useProperty, useSession } from "../session/session";
import { CSV_FILES, useOpenFile, useSaveFile } from "../shell/files";
import { Button, Buttons, ChoiceRow, ErrorText, Info, Note, Row, useCall, type Option } from "./controls";

const BY: Option[] = [
  { value: "quad", text: "Quad" },
  { value: "group", text: "Cone group" },
  { value: "beam", text: "Beam" },
];
const TARGETS: Option[] = [
  { value: "reference", text: "Reference shape" },
  { value: "uniform", text: "Uniform" },
];

/** A text box whose text is stored in the form until the form submits it. */
function Field({ value, placeholder, tip, onChange }: { value: string; placeholder?: string; tip?: string; onChange: (text: string) => void }) {
  return <input value={value} placeholder={placeholder} title={tip} onChange={(event) => onChange(event.target.value)} />;
}

/**
 * The retune of the enabled beams' pulses to a reference shot's drive. The reference is a
 * pulse table with every beam firing, and the retuned table is written to a file. The
 * retune runs in the background, and its status line reports the result.
 */
export function RetunePanel() {
  const call = useCall();
  const openFile = useOpenFile();
  const saveFile = useSaveFile();
  const current = useProperty("driveCurrent") ?? false;
  const running = useProperty("retuneRunning") ?? false;
  const status = useProperty("retuneStatus") ?? "";
  const kinds = useProperty("retuneKinds") ?? [];
  const labels = useProperty("retuneLabels") ?? [];
  const holds = useProperty("retuneOn") ?? [];
  const [table, setTable] = useState("");
  const [out, setOut] = useState("");
  const [by, setBy] = useState("quad");
  const [cap, setCap] = useState("1.3");
  const [stay, setStay] = useState("0");
  const [hold, setHold] = useState(0);
  const [target, setTarget] = useState("reference");
  const [level, setLevel] = useState("");
  const [load, setLoad] = useState(true);
  const choice = holds.length > 1 ? Math.min(hold, holds.length - 1) : 0;
  const kind = kinds[choice] ?? "";
  const pickTable = () =>
    openFile({ title: "Reference pulse table", filters: CSV_FILES }, (path) => {
      setTable(path);
      if (out === "") setOut(`${path.replace(/\.csv$/i, "")}_retuned.csv`);
    });
  const pickOut = () => saveFile({ title: "Write the retuned pulses", name: "retuned.csv", filters: CSV_FILES }, setOut);
  return (
    <div className="inspector tool-panel">
      <Note text="The enabled beams' pulses, retuned to a reference shot's drive" help="drive.retune" />
      <Row label="Reference pulses" tip="The reference shot's pulse table, with every beam firing">
        <span className="path-field">
          <Field value={table} placeholder="pulse table (CSV)" onChange={setTable} />
          <button type="button" onClick={pickTable}>
            Browse…
          </button>
        </span>
      </Row>
      <Row label="Retuned pulses" tip="The output file for the retuned pulse table">
        <span className="path-field">
          <Field value={out} placeholder="file to write" onChange={setOut} />
          <button type="button" onClick={pickOut}>
            Browse…
          </button>
        </span>
      </Row>
      <ChoiceRow label="One power per" tip="The beams that share one retuned power" options={BY} value={by} onPick={setBy} />
      <Row label="Power limit" unit="× reference" tip="The upper limit of each retuned power, as a multiple of its reference">
        <Field value={cap} onChange={setCap} />
      </Row>
      <Row label="Power change penalty" unit="weight" tip="Penalty weight on power changes from the reference; 0 disables the penalty, and 1e-4 is a typical start">
        <Field value={stay} onChange={setStay} />
      </Row>
      {holds.length > 1 && (
        <ChoiceRow
          label="Match"
          tip="The quantity to match: the observed surface's x-ray drive or the foil's laser spot"
          options={labels.map((text, index) => ({ value: String(index), text }))}
          value={String(choice)}
          onPick={(_, index) => setHold(index)}
        />
      )}
      <ChoiceRow label="Target" tip="Match the reference drive shape, or a uniform drive" options={TARGETS} value={target} onPick={setTarget} />
      {target === "uniform" && (
        <Row label="Level" unit={kind === "capsule" ? "Tᵣ (eV)" : "TW/mm²"} tip="The drive level at every time (leave blank to use the reference level)">
          <Field value={level} placeholder="reference level" onChange={setLevel} />
        </Row>
      )}
      <div className="check-row" title="Replace the session's pulses with the retuned pulses">
        <label>
          <input type="checkbox" checked={load} onChange={(event) => setLoad(event.target.checked)} />
          <span>Load retuned pulses into session</span>
        </label>
      </div>
      <Buttons>
        <Button
          text={running ? "Retuning…" : "Retune"}
          primary
          disabled={!current || running || table === "" || out === ""}
          tip={current ? "Runs in the background" : "Compute the drive first"}
          onClick={() => call("br_retune", table, out, by, cap, stay, holds.length > 1 ? holds[choice] : "auto", target, level, load)}
        />
      </Buttons>
      <Note text={status} />
    </div>
  );
}

const CAD_STEPS = [
  {
    title: "1. Orient and split",
    note: "The facets of each STL part face out of a closed solid, or toward the target center for an open sheet. A part of several bodies is split into one part per connected piece.",
    action: "Split every part into its pieces",
  },
  {
    title: "2. Detect",
    note: "Cavities, capsules, sheets, and hardware are found from the geometry, with rays from each part and from the target center. The suggestions are heuristics to confirm.",
    action: "Detect again",
  },
  {
    title: "3. Assign and preview",
    note: "This step assigns the suggested roles and fits a sphere to a CAD capsule. The list shows the curved surfaces that the drive fits to the parts with a role.",
    action: "Assign suggested roles",
  },
] as const;

/** The guided preparation of a CAD target in three steps. Each step shows the session's report on the parts. */
export function CadPrepPanel() {
  const session = useSession();
  const [step, setStep] = useState(0);
  const [report, setReport] = useState("");
  const [error, setError] = useState("");
  const show = useCallback(
    (command: "br_cad_prep" | "br_cad_prep_act", k: number) => {
      setError("");
      session.client.call(command, k).then(
        (text) => setReport(typeof text === "string" ? text : ""),
        (failure: unknown) => setError(failure instanceof Error ? failure.message : String(failure)),
      );
    },
    [session],
  );
  useEffect(() => show("br_cad_prep", step), [show, step]);
  const current = CAD_STEPS[step];
  return (
    <div className="inspector tool-panel">
      <div className="plot-choices">
        {CAD_STEPS.map((s, k) => (
          <button key={s.title} className={k === step ? "chosen" : ""} onClick={() => setStep(k)}>
            {s.title}
          </button>
        ))}
        <Info topic="part.cad" />
      </div>
      <p className="muted">{current.note}</p>
      <pre className="report">{report}</pre>
      <ErrorText text={error} />
      <Buttons>
        <Button text={current.action} onClick={() => show("br_cad_prep_act", step)} />
        <Button text="Next" disabled={step >= CAD_STEPS.length - 1} onClick={() => setStep(step + 1)} />
      </Buttons>
    </div>
  );
}
