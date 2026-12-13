// This file computes the lines of a grouped result table: the groups, some nested one level,
// and the result rows under the open groups. The presenter groups the rows, and the table
// stores only which groups are open. Every group starts closed, because one failure can
// apply to every beam, and its rows would move the other groups out of view.

/** A group of result rows. A group at level 1 belongs to the nearest group at level 0 above it. */
export interface Group {
  /** The key is the same in a later report, so an open group stays open after a new run. */
  key: string;
  level: number;
  status: string;
  /** Whether the result rows are listed directly below this group. */
  leaf: boolean;
}

/** One line of the table: a group, or a result row by its index. */
export type Line = { kind: "group"; group: number; depth: number; open: boolean } | { kind: "row"; row: number; depth: number };

/**
 * Return whether groups with this status are listed only on request. These are the checks
 * that pass and the 1ω clearance checks whose outcome is the 1ω management check.
 */
export function isSettled(status: string): boolean {
  return status === "pass" || status === "deferred";
}

/**
 * Return the lines to draw. `owner[i]` is the index of the group that lists result row
 * `i`. A group at level 1 is listed while its parent is open, and the settled groups are
 * listed with `showSettled`.
 */
export function groupLines(groups: readonly Group[], owner: readonly number[], isOpen: (group: Group) => boolean, showSettled: boolean): Line[] {
  const members = new Map<number, number[]>();
  owner.forEach((group, row) => {
    const list = members.get(group);
    if (list === undefined) members.set(group, [row]);
    else list.push(row);
  });
  const lines: Line[] = [];
  let parentOpen = false;
  groups.forEach((group, index) => {
    if (group.level === 0) {
      const listed = showSettled || !isSettled(group.status);
      parentOpen = listed && isOpen(group);
      if (!listed) return;
    } else if (!parentOpen) {
      return;
    }
    const open = isOpen(group);
    lines.push({ kind: "group", group: index, depth: group.level, open });
    if (open && group.leaf) for (const row of members.get(index) ?? []) lines.push({ kind: "row", row, depth: group.level + 1 });
  });
  return lines;
}

/** Return the number of top-level groups with a settled status, which the table lists on request. */
export function settledCount(groups: readonly Group[]): number {
  return groups.filter((group) => group.level === 0 && isSettled(group.status)).length;
}
