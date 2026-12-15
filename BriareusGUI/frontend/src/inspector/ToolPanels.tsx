// The floating panels that the Compute and Target menus open: the retune of the pulses to a
// reference drive, and the guided preparation of a CAD target.

import { useCallback, useEffect, useState } from "react";
import { useProperty, useSession } from "../session/session";
import { CSV_FILES, useOpenFile, useSaveFile } from "../shell/files";
import { cadPrepReply, checkedRoles, type CadItem, type CadPrepReply, type CadRoleRow } from "./cadPrep";
import { Button, Buttons, Choice, ChoiceRow, ErrorText, Info, Note, Row, indexOptions, useCall, type Option } from "./controls";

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
  const pickOut = () => saveFile({ title: "Save retuned pulses", name: "retuned.csv", filters: CSV_FILES }, setOut);
  return (
    <div className="inspector tool-panel">
      <Note text="Retune enabled beam pulses to match a reference shot's drive" help="drive.retune" />
      <Row label="Reference pulses" tip="Reference pulse table with all beams firing">
        <span className="path-field">
          <Field value={table} placeholder="pulse table (CSV)" onChange={setTable} />
          <button type="button" onClick={pickTable}>
            Browse…
          </button>
        </span>
      </Row>
      <Row label="Retuned pulses" tip="Output CSV file for retuned pulses">
        <span className="path-field">
          <Field value={out} placeholder="output CSV path" onChange={setOut} />
          <button type="button" onClick={pickOut}>
            Browse…
          </button>
        </span>
      </Row>
      <ChoiceRow label="Group by" tip="Beams that share a single retuned power curve" options={BY} value={by} onPick={setBy} />
      <Row label="Power limit" unit="× reference" tip="Maximum retuned power as a multiple of the reference power">
        <Field value={cap} onChange={setCap} />
      </Row>
      <Row label="Power change penalty" unit="weight" tip="Penalty weight on power changes from the reference (0 disables, 1e-4 is typical)">
        <Field value={stay} onChange={setStay} />
      </Row>
      {holds.length > 1 && (
        <ChoiceRow
          label="Match"
          tip="Target quantity to match: observed x-ray drive or foil laser spot"
          options={labels.map((text, index) => ({ value: String(index), text }))}
          value={String(choice)}
          onPick={(_, index) => setHold(index)}
        />
      )}
      <ChoiceRow label="Target" tip="Match the reference drive shape or a uniform drive" options={TARGETS} value={target} onPick={setTarget} />
      {target === "uniform" && (
        <Row label="Level" unit={kind === "capsule" ? "Tᵣ (eV)" : "TW/mm²"} tip="Constant drive level across all time steps (leave blank to match reference level)">
          <Field value={level} placeholder="reference level" onChange={setLevel} />
        </Row>
      )}
      <div className="check-row" title="Replace current session pulses with retuned pulses">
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
    note: "Inspect CAD mesh parts imported from STL files and VisRad workspaces. Closed solids are oriented outward, and open sheets face target center. Multi-body CAD parts can be split into separate connected pieces. Click a part to select it.",
    action: "Split multi-body CAD parts",
  },
  {
    title: "2. Detect and assign",
    note: "Detect cavities, capsules, sheets, and hardware from target geometry. Sheets are suggested as backlighter foils only when an enabled beam aims at them. Because suggestions are heuristic, review each checked row and click a row to select that part.",
    action: "Re-detect",
  },
  {
    title: "3. Preview fits",
    note: "Review the curved surfaces fitted to parts with assigned roles for the drive calculation.",
    action: "",
  },
] as const;

/** The parts of steps 1 and 3. A click on a part selects it. */
function CadItems({ items }: { items: readonly CadItem[] }) {
  const call = useCall();
  if (items.length === 0) return null;
  return (
    <ul className="cad-items">
      {items.map((item) => (
        <li key={item.name} title="Select this part" onClick={() => item.id !== "" && call("br_select", item.id)}>
          <span className="cad-item-name">{item.name}</span>
          <span className="muted">{item.detail}</span>
        </li>
      ))}
    </ul>
  );
}

/** The rows of step 2, one per part. */
function CadRoleRows({ rows, picked, checked, onPick, onCheck }: { rows: readonly CadRoleRow[]; picked: Record<string, number>; checked: Record<string, boolean>; onPick: (name: string, role: number) => void; onCheck: (name: string, on: boolean) => void }) {
  const call = useCall();
  const roles = useProperty("roleLabels") ?? [];
  if (rows.length === 0) return null;
  return (
    <div className="cad-roles">
      {rows.map((row) => (
        <div key={row.name} className="cad-role-row" title={row.tip} onClick={() => call("br_select", row.id)}>
          <input type="checkbox" checked={checked[row.name] ?? row.checked} aria-label={`Assign role for ${row.name}`} onClick={(event) => event.stopPropagation()} onChange={(event) => onCheck(row.name, event.target.checked)} />
          <span className="cad-role-name">{row.name}</span>
          <span className="muted">{row.kind}</span>
          <span onClick={(event) => event.stopPropagation()}>
            <Choice options={indexOptions(roles)} value={String(picked[row.name] ?? row.role)} tip={row.tip} onPick={(_, index) => onPick(row.name, index)} />
          </span>
        </div>
      ))}
    </div>
  );
}

/** The guided preparation of a CAD target in three steps. Each step shows the session's report on the parts. */
export function CadPrepPanel({ onClose }: { onClose?: () => void }) {
  const session = useSession();
  const [step, setStep] = useState(0);
  const [reply, setReply] = useState<CadPrepReply>({ text: "", rows: [], items: [] });
  const [picked, setPicked] = useState<Record<string, number>>({});
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [error, setError] = useState("");
  const show = useCallback(
    (run: () => Promise<unknown>) => {
      setError("");
      run().then(
        (value) => {
          setReply(cadPrepReply(value));
          setPicked({});
          setChecked({});
        },
        (failure: unknown) => setError(failure instanceof Error ? failure.message : String(failure)),
      );
    },
    [],
  );
  useEffect(() => show(() => session.client.call("br_cad_prep", step)), [show, session, step]);
  const current = CAD_STEPS[step];
  const last = step >= CAD_STEPS.length - 1;
  const [names, roles] = checkedRoles(reply.rows, picked, checked);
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
      <Buttons>
        {current.action !== "" && <Button text={current.action} onClick={() => show(() => session.client.call("br_cad_prep_act", step))} />}
        {step === 1 && (
          <Button text="Assign checked roles" primary disabled={names.length === 0} tip="Assign the selected role to each checked part as a single undoable edit" onClick={() => show(() => session.client.call("br_cad_assign", names, roles))} />
        )}
        {last ? <Button text="Close" disabled={onClose === undefined} onClick={() => onClose?.()} /> : <Button text="Next" onClick={() => setStep(step + 1)} />}
      </Buttons>
      <ErrorText text={error} />
      {reply.text !== "" && <p className="report">{reply.text}</p>}
      <CadItems items={reply.items} />
      <CadRoleRows
        rows={reply.rows}
        picked={picked}
        checked={checked}
        onPick={(name, role) => {
          // choosing a role checks the row, so that Assign checked roles assigns it
          setPicked({ ...picked, [name]: role });
          setChecked({ ...checked, [name]: true });
        }}
        onCheck={(name, on) => setChecked({ ...checked, [name]: on })}
      />
    </div>
  );
}
