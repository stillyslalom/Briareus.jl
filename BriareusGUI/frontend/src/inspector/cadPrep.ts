// The rows of the CAD preparation's step 2 (`br_cad_prep`), and the roles that the step's
// Assign button sends (`br_cad_assign`).

/** One row of step 2: a part with its detected kind, suggested role, and tooltip. */
export interface CadRoleRow {
  name: string;
  id: string;
  kind: string;
  role: number;
  current: number;
  checked: boolean;
  tip: string;
}

/** One part in the list of steps 1 and 3: its name, a line of detail, and its tree node id. */
export interface CadItem {
  name: string;
  detail: string;
  id: string;
}

/** A reply of `br_cad_prep`: the step's text, the rows of step 2, and the parts of steps 1 and 3. */
export interface CadPrepReply {
  text: string;
  rows: CadRoleRow[];
  items: CadItem[];
}

/** Return a reply of `br_cad_prep`, with an empty text, rows, or items where the value has none. */
export function cadPrepReply(value: unknown): CadPrepReply {
  const next = value as Partial<CadPrepReply> | null;
  return {
    text: typeof next?.text === "string" ? next.text : "",
    rows: Array.isArray(next?.rows) ? next.rows : [],
    items: Array.isArray(next?.items) ? next.items : [],
  };
}

/**
 * Return the parts of the checked rows and their role indices. `picked` contains the roles
 * chosen in the rows' lists, and `checked` contains the check boxes that the user changed;
 * other rows keep the suggested role and check state.
 */
export function checkedRoles(rows: readonly CadRoleRow[], picked: Readonly<Record<string, number>>, checked: Readonly<Record<string, boolean>>): [string[], number[]] {
  const chosen = rows.filter((row) => checked[row.name] ?? row.checked);
  return [chosen.map((row) => row.name), chosen.map((row) => picked[row.name] ?? row.role)];
}
