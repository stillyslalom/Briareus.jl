// This file contains the grouped result table of the TaLIS and Clearance panes. The table
// lists the groups that the presenter forms, such as one rule and reason over many beams,
// and a click on a group lists its parts or its result rows.

import { Fragment, useState, type ReactNode } from "react";
import { groupLines, type Group } from "./groups";

/** A column after the first one. `group` and `row` give the cell of a group line and of a result row. */
export interface GroupColumn<G, R> {
  head: string;
  group: (group: G, index: number) => ReactNode;
  row: (row: R, index: number) => ReactNode;
  groupClass?: (group: G) => string | undefined;
  rowClass?: (row: R) => string | undefined;
}

/**
 * A table of groups and their result rows. The first column contains the disclosure
 * arrow and the name of the group or row, indented by its depth. `owner` gives the group
 * of each row, and `showSettled` also lists the groups that pass.
 */
export function GroupTable<G extends Group, R>({
  head,
  columns,
  groups,
  rows,
  owner,
  showSettled,
  groupName,
  rowName,
  groupTip,
  groupNote,
  rowTip,
  rowClass,
  onRowClick,
}: {
  head: string;
  columns: readonly GroupColumn<G, R>[];
  groups: readonly G[];
  rows: readonly R[];
  owner: readonly number[];
  showSettled: boolean;
  groupName: (group: G, index: number) => ReactNode;
  rowName: (row: R, index: number) => ReactNode;
  groupTip?: (group: G) => string | undefined;
  /** A sentence about the group, drawn on a line of the full table width below the group. */
  groupNote?: (group: G) => string | undefined;
  rowTip?: (row: R, index: number) => string | undefined;
  rowClass?: (row: R, index: number) => string | undefined;
  onRowClick?: (row: R, index: number) => void;
}) {
  // The groups that the user opened, by key. A key is the same in a later report, so an
  // open group stays open after a new run.
  const [opened, setOpened] = useState<Record<string, boolean>>({});
  const isOpen = (group: Group) => opened[group.key] ?? false;
  const lines = groupLines(groups, owner, isOpen, showSettled);
  return (
    <table className="result-table group-table">
      <thead>
        <tr>
          <th>{head}</th>
          {columns.map((column) => (
            <th key={column.head}>{column.head}</th>
          ))}
        </tr>
      </thead>
      <tbody>
        {lines.map((line) => {
          if (line.kind === "group") {
            const group = groups[line.group];
            const toggle = () => setOpened((current) => ({ ...current, [group.key]: !line.open }));
            const note = groupNote?.(group) ?? "";
            return (
              <Fragment key={`g ${group.key}`}>
                <tr className={line.depth === 0 ? "group-line top" : "group-line"} title={groupTip?.(group)} onClick={toggle}>
                  <td style={{ paddingLeft: 8 + 16 * line.depth }}>
                    <button
                      type="button"
                      className="group-toggle"
                      aria-expanded={line.open}
                      aria-label={line.open ? "Collapse" : "Expand"}
                      onClick={(event) => {
                        event.stopPropagation();
                        toggle();
                      }}
                    >
                      <svg viewBox="0 0 12 12" width="10" height="10" aria-hidden="true" style={{ transform: line.open ? "rotate(90deg)" : undefined }}>
                        <path d="M4.5 2.5 8 6 4.5 9.5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
                      </svg>
                    </button>
                    {groupName(group, line.group)}
                  </td>
                  {columns.map((column) => (
                    <td key={column.head} className={column.groupClass?.(group)}>
                      {column.group(group, line.group)}
                    </td>
                  ))}
                </tr>
                {note !== "" && (
                  <tr className="group-line group-note" onClick={toggle}>
                    <td colSpan={columns.length + 1} style={{ paddingLeft: 8 + 16 * line.depth + 14 }}>
                      <div className="group-note-text">{note}</div>
                    </td>
                  </tr>
                )}
              </Fragment>
            );
          }
          const row = rows[line.row];
          const click = onRowClick;
          const classes = [click === undefined ? "" : "clickable-line", rowClass?.(row, line.row) ?? ""].filter((name) => name !== "").join(" ");
          return (
            <tr key={`r ${line.row}`} className={classes === "" ? undefined : classes} title={rowTip?.(row, line.row)} onClick={click === undefined ? undefined : () => click(row, line.row)}>
              <td style={{ paddingLeft: 8 + 16 * line.depth + 14 }}>{rowName(row, line.row)}</td>
              {columns.map((column) => (
                <td key={column.head} className={column.rowClass?.(row)}>
                  {column.row(row, line.row)}
                </td>
              ))}
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

/**
 * A link in a group line that selects the group's beams or component in the model tree and
 * the 3D view. The click does not open or close the group.
 */
export function SelectLink({ text, tip, onSelect }: { text: string; tip: string; onSelect: () => void }) {
  return (
    <button
      type="button"
      className="link"
      title={tip}
      onClick={(event) => {
        event.stopPropagation();
        onSelect();
      }}
    >
      {text}
    </button>
  );
}
