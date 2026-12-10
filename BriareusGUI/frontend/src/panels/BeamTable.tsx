import type { BeamRow } from "../protocol";
import { useProperty, useRows, useSession } from "../session/session";
import { EditBox } from "./EditBox";

// The columns that sort the table: the heading, the presenter's sort key, and what the
// tooltip says the column sorts by.
const LEADING = [
  ["On", "enabled", "on or off"],
  ["Name", "key", "name"],
  ["n", "count", "number of beams"],
  ["θ / φ (°)", "theta", "port polar angle"],
  ["Frame", "aim_frame", "the frame that holds the aims"],
] as const;

// The edited columns: the heading, the field that an edit sets, the sort key, and the
// row's text.
const EDITED = [
  ["Aim z", "z", "z", (row: BeamRow) => row.z],
  ["Aim r", "r", "r", (row: BeamRow) => row.r],
  ["Tangential", "phi", "phi_offset", (row: BeamRow) => row.phiOffset],
  ["Defocus", "defocus", "defocus", (row: BeamRow) => row.defocus],
] as const;

function Heading({ label, sortKey, what }: { label: string; sortKey: string; what: string }) {
  const { client } = useSession();
  const sort = useProperty("beamSort") ?? "";
  const descending = useProperty("beamSortDesc") ?? false;
  const mark = sort === sortKey ? (descending ? " ▼" : " ▲") : "";
  return (
    <th className={sort === sortKey ? "sorted" : undefined} title={`Sort by ${what} (display only)`} onClick={() => void client.call("br_sort_beams", sortKey)}>
      {label + mark}
    </th>
  );
}

/**
 * The beam table: pointing, defocus, power, and on or off for each cone, quad, or beam,
 * edited in place. A click on a row selects it in the tree and the 3D view. A click on a
 * heading sorts the rows on display and leaves the order of the beams unchanged.
 */
export function BeamTable() {
  const { client } = useSession();
  const rows = useRows("beamModel");
  const by = useProperty("beamsBy") ?? "group";
  const hasQuads = useProperty("hasQuads") ?? false;
  const powerUnit = useProperty("beamPowerUnit") ?? "";
  const summary = useProperty("beamsSummary") ?? "";
  const error = useProperty("beamsError") ?? "";
  const warnings = useProperty("beamsWarnings") ?? "";
  const selection = useProperty("selection") ?? "";
  const power = powerUnit === "quad" ? "TW/quad" : powerUnit === "beam" ? "TW/beam" : "TW";
  const prefix = by === "quad" ? "quad:" : by === "beam" ? "beam:" : "group:";
  return (
    <div className="beam-table">
      <div className="beam-table-bar">
        <label>
          Rows{" "}
          <select value={by} title="One row per cone, quad, or beam" onChange={(event) => void client.call("br_set_grouping", event.target.value)}>
            <option value="group">per cone</option>
            {hasQuads && <option value="quad">per quad</option>}
            <option value="beam">per beam</option>
          </select>
        </label>
        <span className="muted">{summary}</span>
      </div>
      {error !== "" && <p className="error-text">{error}</p>}
      {warnings !== "" && <p className="warning-text">{warnings}</p>}
      <div className="beam-table-scroll">
        <table>
          <thead>
            <tr>
              {LEADING.map(([label, sortKey, what]) => (
                <Heading key={sortKey} label={label} sortKey={sortKey} what={what} />
              ))}
              {EDITED.map(([label, , sortKey]) => (
                <Heading key={sortKey} label={label} sortKey={sortKey} what={label.toLowerCase()} />
              ))}
              <Heading label={power} sortKey="power" what="power" />
            </tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.key} className={selection === prefix + row.key ? "selected" : undefined} onClick={() => void client.call("br_select", prefix + row.key)}>
                <td>
                  <input
                    type="checkbox"
                    checked={row.on !== 0}
                    ref={(box) => {
                      if (box !== null) box.indeterminate = row.on === 2;
                    }}
                    onClick={(event) => event.stopPropagation()}
                    onChange={(event) => void client.call("br_set_beam_on", row.number, event.target.checked)}
                  />
                </td>
                <td>{row.key}</td>
                <td className="muted">{row.count}</td>
                <td className="muted">
                  {row.theta} / {row.phi}
                </td>
                <td className="muted" title={row.frameTip}>
                  {row.frame}
                </td>
                {EDITED.map(([, field, , text]) => (
                  <td key={field} onClick={(event) => event.stopPropagation()}>
                    <EditBox value={text(row)} onCommit={(edit) => void client.call("br_edit_beam", row.number, field, edit)} />
                  </td>
                ))}
                <td onClick={(event) => event.stopPropagation()}>
                  <EditBox value={row.power} onCommit={(edit) => void client.call("br_edit_beam", row.number, "power", edit)} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
