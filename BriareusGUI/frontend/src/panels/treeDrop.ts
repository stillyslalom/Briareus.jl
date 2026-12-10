// Drag and drop in the model tree: a part row dragged onto an assembly joins that
// assembly, and one dragged onto the target row returns to the top level. The move is
// the presenter's `br_move_into_assembly`, which moves every selected part.

import type { TreeItem } from "../protocol";

/** Whether a row can be dragged. Only part rows can be dragged, because an assembly contains parts. */
export function canDrag(row: Pick<TreeItem, "kind">): boolean {
  return row.kind === "part";
}

/**
 * The `br_move_into_assembly` index of a drop on `row`, or -1 for a row that accepts no
 * drop. `assemblies` is the presenter's `assemblyChoices`: the top level first, then the
 * assembly names.
 */
export function dropIndex(row: Pick<TreeItem, "id" | "kind">, assemblies: readonly string[]): number {
  if (row.kind === "target") return assemblies.length > 0 ? 0 : -1;
  if (row.kind !== "assembly") return -1;
  const index = assemblies.indexOf(row.id.slice("assembly:".length), 1);
  return index;
}
