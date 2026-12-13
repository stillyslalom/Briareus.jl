// This file contains the results panes in the bottom group, beside the beam table, for the
// drive, pointing optimization, beam clearance check, placement sweep, and TaLIS rule
// checks. Each pane shows the tables from its analysis's latest result. The settings and
// run buttons are on the Properties pages, and the charts are in the plot panes.

import type { DockviewApi } from "dockview-react";
import { useMemo, type ReactNode } from "react";
import { Button, ErrorText, Info, Note, useCall } from "../inspector/controls";
import { useFlag } from "../prefs";
import { useProperty, useRows } from "../session/session";
import { openPlot } from "../shell/layout";
import { CSV_FILES, useSaveFile } from "../shell/files";
import { GroupTable, SelectLink } from "./GroupTable";
import { isSettled, settledCount } from "./groups";

/** The class that colors a check's status: pass, review, or fail. A deferred check is muted. */
function statusClass(status: string): string {
  return status === "fail" ? "status-fail" : status === "review" ? "status-review" : status === "deferred" ? "muted" : "status-pass";
}

/** The tooltip of a link that selects a group's beams: the count per beam group, when the presenter gives it. */
function beamsTip(detail: string): string {
  return detail === "" ? "Select these beams in the model tree and the 3D view" : `${detail}; click to select these beams`;
}

/** The checkbox that also lists the groups that pass, with their number. */
function PassingToggle({ count, checked, tip, onToggle }: { count: number; checked: boolean; tip: string; onToggle: (on: boolean) => void }) {
  return (
    <label className="results-toggle" title={tip}>
      <input type="checkbox" checked={checked} disabled={count === 0} onChange={(event) => onToggle(event.target.checked)} />
      Show passing ({count})
    </label>
  );
}

interface Column<R> {
  head: string;
  cell: (row: R) => ReactNode;
  /** A class for the column's cells, for example a muted or colored text. */
  className?: (row: R) => string | undefined;
}

/** A table of result rows. A row can respond to a click and a double click. */
function Table<R>({
  columns,
  rows,
  rowKey,
  rowClass,
  rowTip,
  onClick,
  onDoubleClick,
}: {
  columns: readonly Column<R>[];
  rows: readonly R[];
  rowKey: (row: R, index: number) => string | number;
  rowClass?: (row: R, index: number) => string | undefined;
  rowTip?: (row: R, index: number) => string | undefined;
  onClick?: (row: R, index: number) => void;
  onDoubleClick?: (row: R, index: number) => void;
}) {
  return (
    <table className={onClick === undefined ? "result-table" : "result-table clickable"}>
      <thead>
        <tr>
          {columns.map((column) => (
            <th key={column.head}>{column.head}</th>
          ))}
        </tr>
      </thead>
      <tbody>
        {rows.map((row, index) => (
          <tr
            key={rowKey(row, index)}
            className={rowClass?.(row, index)}
            title={rowTip?.(row, index)}
            onClick={onClick === undefined ? undefined : () => onClick(row, index)}
            onDoubleClick={onDoubleClick === undefined ? undefined : () => onDoubleClick(row, index)}
          >
            {columns.map((column) => (
              <td key={column.head} className={column.className?.(row)}>
                {column.cell(row)}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** The bar at the top of a pane with a result, which shows the summary, Help link, progress of a new run, stale warning, and pane buttons. */
function ResultBar({ summary, help, stale, progress = "", children }: { summary: string; help: string; stale: boolean; progress?: string; children?: ReactNode }) {
  return (
    <div className="results-bar">
      <strong>{summary}</strong>
      <Info topic={help} />
      {progress !== "" && <span className="muted">{progress}</span>}
      <span className="results-bar-fill" />
      {stale && <span className="warning-text" title="The design or the settings changed since this result">Out of date</span>}
      {children}
    </div>
  );
}

/** A titled block of a pane, placed beside the other blocks. */
function Block({ title, help, children }: { title: string; help?: string; children: ReactNode }) {
  return (
    <section className="results-block">
      <h3>
        {title}
        {help !== undefined && <Info topic={help} />}
      </h3>
      {children}
    </section>
  );
}

/**
 * The body of a pane without a result: the running state while the analysis runs, and
 * otherwise a note and the analysis's run button. A blocked analysis disables the button and
 * shows the reason beside it.
 */
function EmptyResult({ text, help, running, action, blocked = "", error = "", onRun }: { text: string; help: string; running: boolean; action: string; blocked?: string; error?: string; onRun: () => void }) {
  return (
    <div className="results">
      <Note text={text} help={help} />
      {!running && (
        <div className="results-run">
          <Button text={action} primary disabled={blocked !== ""} tip={blocked === "" ? `${action} with the settings in Properties` : blocked} onClick={onRun} />
          {blocked !== "" && <span className="muted">{blocked}</span>}
        </div>
      )}
      <ErrorText text={error} />
    </div>
  );
}

/** The CSV export of a report, through a save dialog. */
function useCsvExport(command: "br_rv_export" | "br_tl_export", title: string, name: string): () => void {
  const call = useCall();
  const saveFile = useSaveFile();
  return () => saveFile({ title, name, filters: CSV_FILES }, (path) => call(command, path));
}

interface VisradRow {
  object: string;
  briareus: string;
  visrad: string;
  relative: string;
  rms: string;
  max: string;
  correlation: string;
}

function parseVisradRows(text: string): VisradRow[] {
  if (text === "") return [];
  try {
    const rows: unknown = JSON.parse(text);
    return Array.isArray(rows) ? (rows as VisradRow[]) : [];
  } catch {
    return [];
  }
}

const VISRAD_COLUMNS: Column<VisradRow>[] = [
  { head: "Object", cell: (row) => row.object },
  { head: "Briareus", cell: (row) => row.briareus },
  { head: "VisRad", cell: (row) => row.visrad },
  { head: "V − B", cell: (row) => row.relative },
  { head: "rms", cell: (row) => row.rms },
  { head: "max", cell: (row) => row.max },
  { head: "corr.", cell: (row) => row.correlation },
];

/** The drive results, with the capsule modes or observed face, hohlraum wall, foil spot, laser power, and VisRad comparison. */
export function DriveResults({ dock }: { dock: DockviewApi }) {
  const call = useCall();
  const hasResult = useProperty("driveHasResult") ?? false;
  const pending = useProperty("drivePending") ?? "";
  const blocked = useProperty("driveBlocked") ?? "";
  const status = useProperty("driveStatus") ?? "";
  const notes = useProperty("driveNotes") ?? [];
  const surfaceMean = useProperty("driveSurfaceMean") ?? "";
  const mean = useProperty("driveMean") ?? "";
  const face = useProperty("driveFace") ?? false;
  const cavityNames = useProperty("cavityNames") ?? [];
  const cavityIndex = useProperty("cavityIndex") ?? 0;
  const cavityTr = useProperty("cavityTr") ?? "";
  const spot = useProperty("spotText") ?? "";
  const hasFoil = useProperty("hasFoil") ?? false;
  const delivered = useProperty("delivered") ?? "";
  const visrad = parseVisradRows(useProperty("visradRows") ?? "");
  const modes = useRows("modeModel");
  const powers = useRows("powerModel");
  if (!hasResult) {
    return (
      <EmptyResult
        text={pending !== "" ? pending : status !== "" && status !== blocked ? status : "No drive yet."}
        help="drive.intro"
        running={pending !== ""}
        action="Compute drive"
        blocked={blocked}
        onRun={() => call("br_build")}
      />
    );
  }
  return (
    <div className="results">
      <div className="results-bar">
        {pending !== "" && <span className="muted">{pending}</span>}
        <span className="results-bar-fill" />
        <Button text="Flux map" tip="Open the map of the incident x-ray flux as a plot tab" onClick={() => openPlot(dock, "flux_map")} />
        {hasFoil && <Button text="Foil map" tip="Open the map of the laser irradiance on the active foil as a plot tab" onClick={() => openPlot(dock, "foil_map")} />}
      </div>
      {notes.map((note) => (
        <Note key={note} text={note} tone="warning" />
      ))}
      <div className="results-blocks">
        {surfaceMean !== "" && (
          <Block title="All surfaces">
            <p>Mean incident flux {surfaceMean}</p>
          </Block>
        )}
        {mean !== "" && (
          <Block title={face ? "Observed face" : "Capsule drive"} help={face ? undefined : "drive.modes"}>
            <p>Mean incident flux {mean}</p>
            {!face && (
              <Table
                columns={[
                  { head: "ℓ", cell: (row) => row.l },
                  { head: "εₗ", cell: (row) => row.epsilon },
                  { head: "Pₗ/P₀", cell: (row) => row.legendre },
                ]}
                rows={modes}
                rowKey={(row) => row.l}
              />
            )}
          </Block>
        )}
        {cavityNames.length > 0 && (
          <Block title="Hohlraum wall" help="drive.walls">
            {cavityNames.length > 1 && (
              <select value={cavityIndex} title="The hohlraum whose wall temperature is shown" onChange={(event) => call("br_drive_cavity", Number(event.target.value))}>
                {cavityNames.map((name, index) => (
                  <option key={name} value={index}>
                    {name}
                  </option>
                ))}
              </select>
            )}
            <p>Mean incident flux {cavityTr}</p>
          </Block>
        )}
        {spot !== "" && (
          <Block title="Foil spot">
            <p className="results-text">{spot}</p>
          </Block>
        )}
        {status !== "" && (
          <Block title="Model">
            <p className="results-text results-lines muted">{status}</p>
          </Block>
        )}
        <Block title="Laser power">
          <p className="muted">{delivered}</p>
          <Table
            columns={[
              { head: "Absorbed by", cell: (row) => row.name },
              { head: "Power (TW)", cell: (row) => row.power },
              { head: "Share of delivered", cell: (row) => row.percent },
            ]}
            rows={powers}
            rowKey={(row) => row.name}
          />
        </Block>
        {visrad.length > 0 && (
          <Block title="VisRad comparison">
            <p className="muted">Absorbed power (TW); flux by element</p>
            <Table columns={VISRAD_COLUMNS} rows={visrad} rowKey={(row) => row.object} />
          </Block>
        )}
      </div>
    </div>
  );
}

/** The optimization results, with the objective, modes before and after, and optimized parameters against their bounds. */
export function OptimizeResults() {
  const call = useCall();
  const hasResult = useProperty("optHasResult") ?? false;
  const running = useProperty("optRunning") ?? false;
  const progress = useProperty("optProgress") ?? "";
  const values = useProperty("optValues") ?? "";
  const stale = useProperty("optStale") ?? false;
  const clipped = useProperty("optClipped") ?? "";
  const spot = useProperty("optSpot") ?? "";
  const applied = useProperty("optApplied") ?? false;
  const driveCurrent = useProperty("driveCurrent") ?? false;
  const error = useProperty("optError") ?? "";
  const modes = useRows("optModeModel");
  const params = useRows("paramModel");
  if (!hasResult) {
    return (
      <EmptyResult
        text={running ? progress : "No optimization yet."}
        help="optimize.results"
        running={running}
        action="Optimize"
        blocked={driveCurrent ? "" : "Compute the drive first."}
        error={error}
        onRun={() => call("br_opt_start")}
      />
    );
  }
  return (
    <div className="results">
      <ResultBar summary={values} help="optimize.results" stale={stale} progress={running ? progress : ""}>
        <Button text={applied ? "Applied to the beam table" : "Apply to the beam table"} disabled={applied || running} tip="Write the optimized pointing into the beam table" onClick={() => call("br_opt_accept")} />
      </ResultBar>
      <Note text={clipped} />
      <Note text={spot} />
      <div className="results-blocks">
        {modes.length > 0 && (
          <Block title="Capsule modes">
            <Table
              columns={[
                { head: "ℓ", cell: (row) => row.l },
                { head: "εₗ before", cell: (row) => row.before },
                { head: "εₗ after", cell: (row) => row.after },
              ]}
              rows={modes}
              rowKey={(row) => row.l}
            />
          </Block>
        )}
        <Block title="Parameters">
          <Table
            columns={[
              { head: "Parameter", cell: (row) => row.name },
              { head: "Start", cell: (row) => row.start },
              { head: "Optimized", cell: (row) => (row.atBound ? `${row.optimized} (at bound)` : row.optimized), className: (row) => (row.atBound ? "status-review" : undefined) },
              { head: "Lower", cell: (row) => row.lower, className: () => "muted" },
              { head: "Upper", cell: (row) => row.upper, className: () => "muted" },
            ]}
            rows={params}
            rowKey={(row) => row.name}
          />
        </Block>
      </div>
    </div>
  );
}

/** This pane shows the clearance report with one line per component and status, and below it the thresholds that set the status. A click on a line lists its beams. */
export function ClearanceResults({ dock }: { dock: DockviewApi }) {
  const hasReport = useProperty("rvHasReport") ?? false;
  const running = useProperty("rvRunning") ?? false;
  const done = useProperty("rvDone") ?? 0;
  const total = useProperty("rvTotal") ?? 0;
  const brief = useProperty("rvBrief") ?? "";
  const stale = useProperty("rvStale") ?? false;
  const groupRows = useRows("clearGroupModel");
  const rows = useRows("clearModel");
  const blocked = useProperty("rvBlocked") ?? "";
  const error = useProperty("rvError") ?? "";
  const call = useCall();
  const exportCsv = useCsvExport("br_rv_export", "Export the clearance report", "briareus-clearance.csv");
  const [showPassing, setShowPassing] = useFlag("results.clearance.passing", false);
  const groups = useMemo(() => groupRows.map((group) => ({ ...group, level: 0, leaf: true })), [groupRows]);
  const owner = useMemo(() => rows.map((row) => row.group), [rows]);
  const open = groups.some((group) => !isSettled(group.status));
  if (!hasReport) {
    return (
      <EmptyResult
        text={running ? `Checked ${done} of ${total} beams` : "No clearance report yet."}
        help="clearance.results"
        running={running}
        action="Check clearance"
        blocked={blocked === "" ? "" : `${blocked}.`}
        error={error}
        onRun={() => call("br_rv_start")}
      />
    );
  }
  return (
    <div className="results">
      <ResultBar summary={brief} help="clearance.results" stale={stale} progress={running ? `Checked ${done} of ${total} beams` : ""}>
        <PassingToggle count={settledCount(groups)} checked={showPassing} tip="Also list the components that every beam clears" onToggle={setShowPassing} />
        <Button text="Keep-out map" tip="Open the keep-out map as a plot tab" onClick={() => openPlot(dock, "corridor")} />
        <Button text="Export CSV…" disabled={running} tip="Write every beam and component row to a CSV file" onClick={exportCsv} />
      </ResultBar>
      {!open && <Note text="Every beam clears every checked component." />}
      {(open || showPassing) && (
        <GroupTable
          head="Component"
          groups={groups}
          rows={rows}
          owner={owner}
          showSettled={showPassing}
          groupName={(group, index) => <SelectLink text={group.component} tip="Select this component in the model tree and the 3D view" onSelect={() => call("br_rv_select", index, "component")} />}
          rowName={(row) => row.beam}
          groupTip={(group) => (group.worst === "–" ? "No hardware point before the intercept" : undefined)}
          columns={[
            { head: "Beams", group: (group, index) => <SelectLink text={group.beams} tip={beamsTip(group.beamsTip)} onSelect={() => call("br_rv_select", index, "beams")} />, row: () => "" },
            { head: "Status", group: (group) => group.status, row: (row) => row.status, groupClass: (group) => statusClass(group.status), rowClass: (row) => statusClass(row.status) },
            {
              head: "Worst (mm)",
              group: (group) => (
                <>
                  {group.worst} <span className="muted">{group.beam}</span>
                </>
              ),
              row: (row) => row.worst,
            },
            { head: "Nominal (mm)", group: (group) => group.nominal, row: (row) => row.nominal, groupClass: () => "muted", rowClass: () => "muted" },
            { head: "Power (TW)", group: (group) => group.power, row: (row) => row.power },
            { head: "Peak (W/cm²)", group: (group) => group.intensity, row: (row) => row.intensity },
          ]}
          groupNote={(group) => group.reason}
        />
      )}
    </div>
  );
}

/** The sweep results: one row per step. A click selects a step, and a double click applies it. */
export function SweepResults({ dock }: { dock: DockviewApi }) {
  const call = useCall();
  const title = useProperty("swTitle") ?? "";
  const hasResult = useProperty("swHasResult") ?? false;
  const running = useProperty("swRunning") ?? false;
  const stale = useProperty("swStale") ?? false;
  const selected = useProperty("swSelected") ?? 0;
  const done = useProperty("swDone") ?? 0;
  const total = useProperty("swTotal") ?? 0;
  const subjects = useProperty("swSubjects") ?? [];
  const status = useProperty("swStatus") ?? "";
  const error = useProperty("swError") ?? "";
  const rows = useRows("sweepModel");
  const applicable = hasResult && selected > 0 && !stale && !running;
  // The presenter writes "–" for a step without an objective value.
  const objective = rows.some((row) => row.objective !== "" && row.objective !== "–");
  if (!hasResult) {
    return (
      <EmptyResult
        text={running ? `Step ${done} of ${total}` : status !== "" ? status : "No placement sweep yet."}
        help="sweep.results"
        running={running}
        action="Sweep"
        blocked={subjects.length > 0 ? "" : "Insert a part to move first."}
        error={error}
        onRun={() => call("br_sw_start")}
      />
    );
  }
  const ink = (row: (typeof rows)[number]) => (row.fails > 0 || row.los === "blocked" ? "status-fail" : row.reviews > 0 ? "status-review" : undefined);
  return (
    <div className="results">
      <ResultBar summary={title} help="sweep.results" stale={stale}>
        <Button text="Chart" tip="Open the chart of minimum clearance against step as a plot tab" onClick={() => openPlot(dock, "sweep_chart")} />
        <Button text="Apply step" disabled={!applicable} tip="Move the part to the selected step as a single undoable edit" onClick={() => call("br_sw_apply", selected)} />
      </ResultBar>
      {running && <progress className="task-progress" value={done} max={Math.max(1, total)} />}
      <Table
        columns={[
          { head: "Shift", cell: (row) => row.value },
          { head: "Clearance", cell: (row) => row.clearance },
          { head: "Worst", cell: (row) => row.worst },
          { head: "Fail", cell: (row) => row.fails },
          { head: "Review", cell: (row) => row.reviews },
          { head: "LOS", cell: (row) => (row.los === "" ? "–" : row.los) },
          { head: "Blocked", cell: (row) => row.blocked },
          { head: "Captured", cell: (row) => row.captured },
          ...(objective ? [{ head: "Objective", cell: (row: (typeof rows)[number]) => row.objective }] : []),
        ]}
        rows={rows}
        rowKey={(row) => row.number}
        rowClass={(row) => (row.number === selected ? "selected" : ink(row))}
        onClick={(row) => call("br_sw_select", row.number)}
        onDoubleClick={(row) => call("br_sw_apply", row.number)}
      />
    </div>
  );
}

/**
 * This pane shows the TaLIS report: the rule summary and the notes beside the findings. A
 * finding groups the checks that share the same rule, status, and reason. A click on a
 * finding lists its components or checks, and a click on a check selects it for the slice
 * and the views along its beamlet.
 */
export function TalisResults({ dock }: { dock: DockviewApi }) {
  const call = useCall();
  const hasReport = useProperty("tlHasReport") ?? false;
  const running = useProperty("tlRunning") ?? false;
  const brief = useProperty("tlBrief") ?? "";
  const stale = useProperty("tlStale") ?? false;
  const pinch = useProperty("tlPinch") ?? false;
  const focus = useProperty("tlFocus") ?? -1;
  const approach = useProperty("tlFocusApproach") ?? false;
  const focusText = useProperty("tlFocusText") ?? "";
  const slice = useProperty("tlSlice") ?? "";
  const sliceText = useProperty("tlSliceText") ?? "";
  const notes = useRows("noteModel");
  const rules = useRows("ruleModel");
  const findings = useRows("findingModel");
  const checks = useRows("talisModel");
  const exportCsv = useCsvExport("br_tl_export", "Export the TaLIS report", "briareus-talis.csv");
  const status = useProperty("tlStatus") ?? "";
  const error = useProperty("tlError") ?? "";
  const [showPassing, setShowPassing] = useFlag("results.talis.passing", false);
  const owner = useMemo(() => checks.map((row) => row.finding), [checks]);
  const open = findings.some((finding) => !isSettled(finding.status));
  const tolerance = notes.filter((note) => note.kind === "tolerance");
  const others = notes.filter((note) => note.kind !== "tolerance");
  const selectComponent = "Select this component in the model tree and the 3D view";
  if (!hasReport) {
    return (
      <EmptyResult
        text={running ? "Checking…" : status !== "" ? status : "No TaLIS report yet."}
        help="talis.intro"
        running={running}
        action="Run TaLIS checks"
        error={error}
        onRun={() => call("br_tl_start")}
      />
    );
  }
  return (
    <div className="results">
      <ResultBar summary={brief} help="talis.report" stale={stale} progress={running ? "Checking…" : ""}>
        <PassingToggle
          count={settledCount(findings)}
          checked={showPassing}
          tip="Also list the findings that pass and the deferred 1ω clearance checks"
          onToggle={setShowPassing}
        />
        <label className="results-toggle" title="With a 1ω row selected, also draw the nearest side of every other beam whose 1ω margin to the same part is below the tight threshold">
          <input type="checkbox" checked={pinch} onChange={(event) => call("br_tl_pinch", event.target.checked)} />
          Pinch
        </label>
        <Button
          text="Daylight view"
          disabled={!approach}
          tip="Look down the 1ω beamlet of the selected row in orthographic projection; the gap between the hardware and the contour is the rule's transverse distance"
          onClick={() => call("br_tl_view", "daylight")}
        />
        <Button text="Grazing view" disabled={!approach} tip="Look along the nearest side of the selected row's 1ω beamlet, with the beam running up the view" onClick={() => call("br_tl_view", "grazing")} />
        <Button text="1ω slice" disabled={slice === ""} tip="Open the plane across the selected row's 1ω beamlet as a plot tab" onClick={() => openPlot(dock, "slice")} />
        <Button text="Export CSV…" disabled={running} tip="Write every check to a CSV file" onClick={exportCsv} />
      </ResultBar>
      {focus >= 0 && <Note text={sliceText} />}
      <div className="results-split">
        <div className="results-side">
          {tolerance.map((note) => (
            <Note key={note.text} text={note.text} help="talis.tolerance" />
          ))}
          <h3>Rules</h3>
          {rules.map((rule) => (
            <div key={rule.label} className="results-rule" title={`${rule.requirement}\nworst ${rule.worst}; ${rule.where_}`}>
              <strong className={statusClass(rule.status)}>{rule.label}</strong>{" "}
              {rule.fail > 0 && <span className="status-fail">{rule.fail} fail, </span>}
              {rule.review > 0 && <span className="status-review">{rule.review} review, </span>}
              {rule.deferred > 0 && (
                <span className="muted" title="The 1ω management check of the same beam and part determines the outcome of these checks">
                  {rule.deferred} deferred,{" "}
                </span>
              )}
              <span>{rule.pass} pass</span>
              <div className="muted">
                worst {rule.worst}; {rule.where_}
              </div>
            </div>
          ))}
          <h3>Notes</h3>
          <ul className="results-list">
            {others.map((note) => (
              <li key={note.text} className={note.kind === "scope" || note.kind === "source" ? "muted" : undefined}>
                {note.text}
                {note.kind === "scope" && <Info topic="talis.scope" />}
              </li>
            ))}
          </ul>
        </div>
        <div className="results-main">
          {!open && <Note text="Every check passes." />}
          {(open || showPassing) && (
            <GroupTable
              head="Finding"
              groups={findings}
              rows={checks}
              owner={owner}
              showSettled={showPassing}
              groupName={(finding, index) =>
                finding.level === 0 ? <strong>{finding.label}</strong> : <SelectLink text={finding.label} tip={selectComponent} onSelect={() => call("br_tl_select", index, "component")} />
              }
              rowName={(row) => row.beam}
              groupTip={(finding) => finding.requirement}
              rowClass={(_, index) => (index === focus ? "selected" : focus >= 0 ? "dimmed" : undefined)}
              rowTip={(row, index) => (index === focus && focusText !== "" ? focusText : row.note || undefined)}
              onRowClick={(_, index) => call("br_tl_focus", index)}
              columns={[
                { head: "Checks", group: (finding) => finding.checks, row: () => "" },
                {
                  head: "Applies to",
                  group: (finding, index) => (
                    <>
                      {finding.onePart && finding.level === 0 ? <SelectLink text={finding.scope} tip={selectComponent} onSelect={() => call("br_tl_select", index, "component")} /> : finding.scope}
                      {finding.scope !== "" && "; "}
                      <SelectLink text={finding.beams} tip={beamsTip(finding.beamsTip)} onSelect={() => call("br_tl_select", index, "beams")} />
                    </>
                  ),
                  row: () => "",
                },
                { head: "Status", group: (finding) => finding.status, row: (row) => row.status, groupClass: (finding) => statusClass(finding.status), rowClass: (row) => statusClass(row.status) },
                {
                  head: "Margin",
                  group: (finding) => (
                    <>
                      {finding.margin} <span className="muted">{finding.where_}</span>
                    </>
                  ),
                  row: (row) => row.margin,
                },
                { head: "Worst", group: (finding) => finding.worst, row: (row) => row.worst, groupClass: () => "muted", rowClass: () => "muted" },
                { head: "Required", group: (finding) => finding.required, row: (row) => row.required, groupClass: () => "muted", rowClass: () => "muted" },
              ]}
              groupNote={(finding) => finding.reason}
            />
          )}
        </div>
      </div>
    </div>
  );
}
