// Shortened part labels in the model tree. CAD exports often name every part of an
// assembly with one long prefix, such as a drawing number, so the tree shows that prefix
// as an ellipsis. The row's tooltip and Properties show the full name.

import type { TreeItem } from "../protocol";

/** The shortest shared prefix that the tree shortens, in characters. */
export const MIN_SHARED_PREFIX = 6;

/** The fewest characters that remain after a shortened prefix. */
const MIN_REST = 3;

const SEPARATORS = new Set(["-", "_", " ", ".", ":"]);

/**
 * Return the longest prefix that every label shares and that ends with a separator. The
 * prefix is at least `MIN_SHARED_PREFIX` characters long, and at least three characters
 * of each label follow it. The result is "" when no prefix qualifies or when fewer than
 * two labels are given.
 */
export function sharedPrefix(labels: readonly string[]): string {
  if (labels.length < 2) return "";
  let common = labels[0];
  for (const label of labels.slice(1)) {
    let n = 0;
    while (n < common.length && n < label.length && common[n] === label[n]) n++;
    common = common.slice(0, n);
  }
  const shortest = Math.min(...labels.map((label) => label.length));
  for (let end = common.length; end >= MIN_SHARED_PREFIX; end--) {
    if (SEPARATORS.has(common[end - 1]) && shortest - end >= MIN_REST) return common.slice(0, end);
  }
  return "";
}

/**
 * Return the shortened labels of the model tree by row id. For the part rows directly
 * under an assembly row, an ellipsis replaces their shared prefix (`sharedPrefix`). Rows
 * without an entry show their label.
 */
export function shownLabels(rows: readonly Pick<TreeItem, "id" | "depth" | "kind" | "label">[]): Map<string, string> {
  const shown = new Map<string, string>();
  rows.forEach((row, index) => {
    if (row.kind !== "assembly") return;
    const parts = [];
    for (let k = index + 1; k < rows.length && rows[k].depth > row.depth; k++) {
      if (rows[k].depth === row.depth + 1 && rows[k].kind === "part") parts.push(rows[k]);
    }
    const prefix = sharedPrefix(parts.map((part) => part.label));
    if (prefix === "") return;
    for (const part of parts) shown.set(part.id, `…${part.label.slice(prefix.length)}`);
  });
  return shown;
}
