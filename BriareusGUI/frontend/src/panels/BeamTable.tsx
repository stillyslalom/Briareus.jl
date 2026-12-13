import type { BeamRow } from "../protocol";
import { useProperty, useRows, useSession } from "../session/session";
import { EditBox } from "./EditBox";

// Each sortable column has a heading, the presenter's sort key, and the column's meaning
// for the tooltip.
const LEADING = [
  ["On", "enabled", "Whether the row's beams are on"],
  ["Name", "key", "The group, quad, or beam name"],
  ["n", "count", "The number of beams in the row"],
  ["θ / φ (°)", "theta", "Port polar angle and azimuth; a group in both hemispheres gives the angle from the nearer pole"],
  ["Frame", "aim_frame", "The frame of the aim coordinates"],
] as const;

// Each edited column has a heading, the field that an edit sets, its sort key, the
// column's meaning, and its index into `BeamRow.spread` and `cellText`.
const EDITED = [
  ["Aim z", "z", "z", "Aim along the hohlraum axis (mm); mirrored below TCC for a group in both hemispheres", 0],
  ["Aim r", "r", "r", "Radial aim offset toward the quad's port azimuth (mm)", 1],
  ["Tangential", "phi", "phi_offset", "Aim offset across the quad's port azimuth, counterclockwise about z (mm)", 2],
  ["Defocus", "defocus", "defocus", "Distance from the aim point to best focus (mm); positive values place focus beyond the aim", 3],
] as const;

// The text of edited column `k` (0 to 3, then 4 for the power).
const cellText = (row: BeamRow, k: number) => [row.z, row.r, row.phiOffset, row.defocus, row.power][k] ?? "";

function Heading({ label, sortKey, tip }: { label: string; sortKey: string; tip: string }) {
  const { client } = useSession();
  const sort = useProperty("beamSort") ?? "";
  const descending = useProperty("beamSortDesc") ?? false;
  const mark = sort === sortKey ? (descending ? " ▼" : " ▲") : "";
  return (
    <th className={sort === sortKey ? "sorted" : undefined} title={`${tip}; click to sort the rows (display only)`} onClick={() => void client.call("br_sort_beams", sortKey)}>
      {label + mark}
    </th>
  );
}

/**
 * An edited cell. A cone row whose quads differ in the value has an empty box with the
 * placeholder "mixed", and its tooltip gives the range. An edit still sets every beam in
 * the row.
 */
function EditedCell({ row, k, onCommit }: { row: BeamRow; k: number; onCommit: (text: string) => void }) {
  const spread = row.spread[k] ?? "";
  return (
    <td title={spread === "" ? undefined : spread} onClick={(event) => event.stopPropagation()}>
      <EditBox value={cellText(row, k)} placeholder={spread === "" ? undefined : "mixed"} onCommit={onCommit} />
    </td>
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
              {LEADING.map(([label, sortKey, tip]) => (
                <Heading key={sortKey} label={label} sortKey={sortKey} tip={tip} />
              ))}
              {EDITED.map(([label, , sortKey, tip]) => (
                <Heading key={sortKey} label={label} sortKey={sortKey} tip={tip} />
              ))}
              <Heading label={power} sortKey="power" tip={powerUnit === "quad" ? "The 3ω power of each quad, shared by its beams" : powerUnit === "beam" ? "The 3ω power of each beam" : "The 3ω power per quad in rows of whole quads, and per beam otherwise"} />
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
                {EDITED.map(([, field, , , k]) => (
                  <EditedCell key={field} row={row} k={k} onCommit={(edit) => void client.call("br_edit_beam", row.number, field, edit)} />
                ))}
                <EditedCell row={row} k={4} onCommit={(edit) => void client.call("br_edit_beam", row.number, "power", edit)} />
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
