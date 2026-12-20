// The Time and Diagnostics panes in the bottom group. The Time pane loads the beam pulses,
// runs the drive history, and runs the irradiance checks. The Diagnostics pane sets the
// instruments that a drive history records and the directories that contain their
// definitions. The time bar sets the time cursor, and the Time Charts and Diagnostics plot
// tabs draw the results.

import type { DockviewApi } from "dockview-react";
import type { MouseEvent } from "react";
import { openHelp } from "../help/help";
import { Button, CheckRow, Info, Note, Row, useCall } from "../inspector/controls";
import { EditBox } from "../panels/EditBox";
import { imageKey } from "../plots/imageKeys";
import type { DiagRow } from "../protocol";
import { useProperty, useRows } from "../session/session";
import { CSV_FILES, useOpenFile, useOpenFolder } from "../shell/files";
import { openPlot } from "../shell/layout";
import { useOverlays, type MenuItem } from "../shell/overlays";

/** Open a menu under the button that was clicked. */
function useMenuAt(): (event: MouseEvent<HTMLElement>, items: readonly MenuItem[]) => void {
  const overlays = useOverlays();
  return (event, items) => {
    const box = event.currentTarget.getBoundingClientRect();
    overlays.openMenu(box.left, box.bottom + 2, items);
  };
}

function HistoryModels({ disabled }: { disabled: boolean }) {
  const call = useCall();
  const cbet = useProperty("timeCBET") ?? false;
  const bubble = useProperty("timeBubble") ?? false;
  const rocket = useProperty("timeRocket") ?? false;
  const gain = useProperty("timeGain") ?? "";
  const fill = useProperty("timeFill") ?? "";
  const mass = useProperty("timeMass") ?? "";
  const fuel = useProperty("timeFuel") ?? "";
  const set = (key: string, value: boolean | string) => call("br_time_model", key, value);
  const input = (key: string, value: string) => <EditBox value={value} disabled={disabled} resetOnCommit onCommit={(x) => set(key, x)} />;
  return (
    <section className="results-block history-models">
      <h3>Reduced-order models <Info topic="time.models" /></h3>
      <CheckRow label="CBET" checked={cbet} disabled={disabled} tip="Exchange power between beams at each laser entrance hole" onToggle={(on) => set("cbet", on)} />
      {cbet && <Row label="Gain multiplier">{input("multiplier", gain)}</Row>}
      <CheckRow label="Wall bubble" checked={bubble} disabled={disabled} tip="Transfer absorbed inner-cone power to the outer beam footprints" onToggle={(on) => set("bubble", on)} />
      {bubble && <Row label="Gas fill" unit="mg/cm³">{input("fill", fill)}</Row>}
      <CheckRow label="Capsule rocket" checked={rocket} disabled={disabled} tip="Integrate the ablation front from capsule Tr on the fixed drive mesh" onToggle={(on) => set("rocket", on)} />
      {rocket && (
        <>
          <Row label="Total shell" unit="mg" tip="Initial ablator and fuel mass combined">{input("mass", mass)}</Row>
          <Row label="Fuel" unit="mg">{input("fuel_mass", fuel)}</Row>
          <p className="muted">Default masses are illustrative.</p>
        </>
      )}
    </section>
  );
}

/** The Time pane, with the pulses, drive-history run, and irradiance checks. */
export function TimeResults({ dock }: { dock: DockviewApi }) {
  const call = useCall();
  const openFile = useOpenFile();
  const menuAt = useMenuAt();
  const pulses = useProperty("pulsesLabel") ?? "";
  const shapeKeys = useProperty("pulseShapeKeys") ?? [];
  const shapeLabels = useProperty("pulseShapeLabels") ?? [];
  const unit = useProperty("pulseUnit") ?? "";
  const hasPulses = useProperty("timeHasPulses") ?? false;
  const running = useProperty("timeRunning") ?? false;
  const fraction = useProperty("timeFraction") ?? 0;
  const progress = useProperty("timeProgress") ?? "";
  const status = useProperty("timeStatus") ?? "";
  const checking = useProperty("timeChecking") ?? false;
  const building = useProperty("driveBuilding") ?? false;
  const texts = useProperty("irrTexts") ?? [];
  const passes = useProperty("irrPass") ?? [];
  const tips = useProperty("irrTips") ?? [];
  const checksStale = useProperty("irrStale") ?? false;

  const pulseMenu = (event: MouseEvent<HTMLElement>) =>
    menuAt(event, [
      { text: "Pulse table (CSV)…", run: () => openFile({ title: "Load a pulse table (power in TW against time_ns)", filters: CSV_FILES }, (path) => call("br_time_pulses", path)) },
      null,
      { text: "Published shapes", enabled: false, run: () => undefined },
      ...shapeKeys.map((key, index) => ({ text: shapeLabels[index] ?? key, run: () => call("br_time_shape", key) })),
    ]);

  return (
    <div className="results">
      <div className="results-bar">
        <button type="button" title={pulses === "" ? "Load a pulse table or a published shape" : pulses} onClick={pulseMenu}>
          Pulses ▾
        </button>
        {unit !== "" && (
          <select value={unit === "beam" ? "beam" : "quad"} title="Power unit for cone and quad columns" onChange={(event) => call("br_time_unit", event.target.value)}>
            <option value="quad">TW per quad</option>
            <option value="beam">TW per beam</option>
          </select>
        )}
        {running ? (
          <Button text="Cancel" tip="Stop the drive history" onClick={() => call("br_time_cancel")} />
        ) : (
          <Button text="Run history" primary disabled={!hasPulses || building} tip={hasPulses ? "Compute the drive at each pulse time" : "Load pulses first"} onClick={() => call("br_time_run")} />
        )}
        <Button
          text={checking ? "Checking…" : "Run irradiance checks"}
          disabled={!hasPulses || building || checking}
          tip={hasPulses ? "Check the unconverted light against the plasma threshold" : "Load pulses first"}
          onClick={() => call("br_time_checks")}
        />
        <span className="results-bar-fill" />
        <Button text="r–z view" tip="Show the target section, projected beams, and models at the selected time" onClick={() => openPlot(dock, "rz")} />
        <Button text="Time charts" tip="Open the pulse, drive, model, energy, irradiance, and retune charts" onClick={() => openPlot(dock, "time_chart")} />
      </div>
      {running && (
        <div className="results-progress">
          <progress className="task-progress" value={fraction} max={1} />
          <span className="muted">{progress}</span>
        </div>
      )}
      <div className="results-blocks">
        <section className="results-block">
          <h3>
            Pulses
            <Info topic="time.pulses" />
          </h3>
          <p>{pulses === "" ? "No pulses loaded" : pulses}</p>
          {status !== "" && <p className="muted results-text">{status}</p>}
        </section>
        <HistoryModels disabled={running || building} />
        <section className="results-block">
          <h3>
            Irradiance checks
            <Info topic="time.irradiance" />
          </h3>
          {texts.length === 0 ? (
            <p className="muted">Not run</p>
          ) : (
            <ul className="results-checks">
              {texts.map((text, index) => (
                <li key={text} title={tips[index]} className={checksStale ? "muted" : undefined}>
                  <span className={checksStale ? "muted" : passes[index] === true ? "status-pass" : "status-fail"}>●</span> {text}
                </li>
              ))}
            </ul>
          )}
          {checksStale && texts.length > 0 && <p className="warning-text">Inputs changed since last run</p>}
        </section>
      </div>
    </div>
  );
}

/** The label on an instrument chip, with the name, configuration, and a mark when the definition differs from the one in the directories. */
function chipLabel(row: DiagRow): string {
  return `${row.name}${row.config === "" ? "" : `, ${row.config}`}${row.changed ? " *" : ""}`;
}

/** The Diagnostics pane, with the recorded instruments by category, their images, and the diagnostic directories. */
export function DiagnosticsResults({ dock }: { dock: DockviewApi }) {
  const call = useCall();
  const menuAt = useMenuAt();
  const openFolder = useOpenFolder();
  const kinds = useProperty("diagKinds") ?? [];
  const kindLabels = useProperty("diagKindLabels") ?? [];
  const counts = useProperty("diagCounts") ?? [];
  const category = useProperty("diagCategory") ?? "";
  const title = useProperty("diagTitle") ?? "";
  const empty = useProperty("diagEmpty") ?? "";
  const notes = useProperty("diagNotes") ?? [];
  const count = useProperty("diagCount") ?? 0;
  const issues = useProperty("diagIssues") ?? 0;
  const rows = useRows("diagModel");
  const images = useRows("diagImageModel");
  const folders = useRows("folderModel");
  const problems = useRows("issueModel");
  const choices = rows.filter((row) => row.first && row.kind === category);
  const recorded = rows.filter((row) => row.ticked && row.kind === category);

  const addMenu = (event: MouseEvent<HTMLElement>) =>
    menuAt(
      event,
      choices.length === 0
        ? [{ text: "No instruments of this kind for this facility", enabled: false, run: () => undefined }]
        : choices.map((row) => ({ text: row.name, checked: row.ticked, enabled: row.usable || row.ticked, run: () => call("br_diag_record", row.name, !row.ticked) })),
    );

  const chipMenu = (event: MouseEvent<HTMLElement>, row: DiagRow) => {
    event.preventDefault();
    const ids = row.configIds === "" ? [] : row.configIds.split("|");
    const labels = row.configLabels.split("|");
    const configs: MenuItem[] = ids.length > 1 ? ids.map((id, index) => ({ text: labels[index] ?? id, checked: id === row.id, run: () => call("br_diag_config", row.id, id) })) : [];
    menuAt(event, [
      ...configs,
      ...(configs.length > 0 ? [null] : []),
      { text: "Use directory definition", enabled: row.changed, run: () => call("br_diag_use_path", row.id) },
      { text: "Stop recording", run: () => call("br_time_diagnostic", row.id, false) },
      null,
      { text: "About configurations", run: () => openHelp("diagnostics.config") },
    ]);
  };

  return (
    <div className="results">
      <div className="results-bar">
        <div className="plot-choices">
          {kinds.map((kind, index) => (
            <button key={kind} className={kind === category ? "chosen" : ""} title={`${counts[index] ?? 0} recorded`} onClick={() => call("br_diag_category", kind)}>
              {kindLabels[index] ?? kind}
              {(counts[index] ?? 0) > 0 ? ` (${counts[index]})` : ""}
            </button>
          ))}
        </div>
        <button type="button" title="Record an instrument in the next drive history" onClick={addMenu}>
          Add ▾
        </button>
        {recorded.map((row) => (
          <span
            key={row.id}
            className={row.usable && !row.foreign ? "diag-chip" : "diag-chip muted"}
            title={`${row.foreign ? "Instrument from another facility\n" : ""}${row.tip}${row.configIds.includes("|") ? "\nRight-click for configurations" : ""}`}
            onContextMenu={(event) => chipMenu(event, row)}
            onDoubleClick={(event) => chipMenu(event, row)}
          >
            {chipLabel(row)}
            <button type="button" className="diag-chip-close" title="Stop recording" aria-label={`Stop recording ${row.name}`} onClick={() => call("br_time_diagnostic", row.id, false)}>
              ✕
            </button>
          </span>
        ))}
        <Info topic="diagnostics.record" />
      </div>
      <div className="results-split">
        <div className="results-main">
          {category === "xray_power" && (
            <>
              <h3 className="results-heading">
                {title}
                <Info topic="diagnostics.chart" />
              </h3>
              <Note text={empty} />
              {empty === "" && <Button text="Waveforms" tip="Open recorded x-ray power waveforms in a plot tab" onClick={() => openPlot(dock, "diagnostics", { chart: undefined })} />}
              {notes.map((note) => (
                <Note key={note} text={note} />
              ))}
            </>
          )}
          {category === "xray_imager" && (
            <>
              <h3 className="results-heading">
                Recorded images
                <Info topic="diagnostics.images" />
              </h3>
              {images.length === 0 ? (
                <Note text={recorded.length > 0 ? "No images yet. Run the drive history in the Time tab." : "No imager recorded. Add one, then run the drive history in the Time tab."} />
              ) : (
                <ul className="results-list results-links">
                  {images.map((row) => (
                    <li key={imageKey(row.id, row.frame)}>
                      <button
                        type="button"
                        className="link"
                        title={row.frame === 0 ? "Detected radiance at the time cursor (W/cm²/sr)" : "Detected fluence over the recording (J/cm²/sr)"}
                        onClick={() => openPlot(dock, "diagnostics", { chart: imageKey(row.id, row.frame) })}
                      >
                        {row.label}
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </>
          )}
          {category === "radiography" && <Note text="Radiography definitions can be added, but drive histories do not record them yet." />}
        </div>
        <div className="results-side">
          <h3>
            Diagnostic directories
            <Info topic="diagnostics.folders" />
          </h3>
          <p className="muted">{count} definitions found</p>
          {folders.length === 0 ? (
            <p className="muted">Built-in definitions only</p>
          ) : (
            <ul className="results-list">
              {folders.map((folder) => (
                <li key={folder.path} title={folder.path}>
                  <span className="results-path">{folder.path}</span>{" "}
                  {folder.saved ? (
                    <button type="button" className="link" title="Remove this directory from the list" onClick={() => call("br_diag_remove_folder", folder.path)}>
                      Remove
                    </button>
                  ) : (
                    <span className="muted">from the environment</span>
                  )}
                </li>
              ))}
            </ul>
          )}
          <div className="buttons">
            <Button text="Add directory…" tip="Load definitions from another directory and save it for later sessions" onClick={() => openFolder("Directory of diagnostic definitions (.toml)", (path) => call("br_diag_add_folder", path))} />
            <Button text="Refresh" tip="Reload every definition" onClick={() => call("br_diag_reload")} />
          </div>
          {issues > 0 && (
            <>
              <h3>Problems ({issues})</h3>
              <ul className="results-list">
                {problems.map((problem, index) => (
                  <li key={index} title={problem.file} className={problem.level === "error" ? "status-fail" : undefined}>
                    {problem.level}: {problem.where_}: {problem.message}
                  </li>
                ))}
              </ul>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
