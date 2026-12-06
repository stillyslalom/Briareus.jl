import type { FieldRow } from "../protocol";
import { useProperty, useRows, useSession } from "../session/session";
import { EditBox } from "./EditBox";

// One field of the selected part: a label, a text box, and a unit.
function Field({ row }: { row: FieldRow }) {
  const { client } = useSession();
  return (
    <label className="field" title={row.tip}>
      <span className="field-label">{row.label}</span>
      <EditBox value={row.value} onCommit={(text) => void client.call("br_edit_part", row.key, text)} />
      <span className="field-unit">{row.unit}</span>
    </label>
  );
}

/** The properties of the selection, drawn from the presenter's field rows. */
export function Properties() {
  const title = useProperty("selTitle") ?? "";
  const kind = useProperty("selKind") ?? "none";
  const info = useProperty("compInfo") ?? "";
  const fields = useRows("partFieldModel");
  // The presenter keeps the last title, info, and fields after the selection is cleared,
  // so the selection kind states whether they apply.
  if (kind === "none" || title === "") {
    return (
      <div className="properties">
        <h2>No selection</h2>
      </div>
    );
  }
  return (
    <div className="properties">
      <h2>{title}</h2>
      {info !== "" && <p className="properties-info">{info}</p>}
      {fields.map((row) => (
        <Field key={row.key} row={row} />
      ))}
    </div>
  );
}
