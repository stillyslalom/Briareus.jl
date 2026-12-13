// The commands of a node, for the right-click menu of a model tree row and of the same
// node in the 3D view. The menu is built for the node clicked, so it lists only the
// commands that apply to it. The lines are data: a command with its arguments, or a
// dialog to open.

import type { CommandName, Commands } from "../protocol";

/** One command with its arguments. */
export type Invocation = { [K in CommandName]: [K, ...Commands[K]] }[CommandName];

/** The action of a menu line, which runs a command or opens a dialog that runs one. */
export type NodeAction = { call: Invocation } | { ask: "rename"; name: string } | { ask: "group" } | { ask: "assembly" } | { triad: string };

export type NodeMenuLine = null | { text: string; action: NodeAction; checked?: boolean; enabled?: boolean };

export interface NodeMenuInput {
  id: string;
  /**
   * The numbers of `br_node_menu` for the nodes that the menu acts on: shown, included,
   * the quads to split, the quads to merge, whether a piece can take a role, the piece's
   * role, whether each of the three roles is allowed, the shared display mode (-1 for a
   * node without components), and whether the node is selected.
   */
  flags: readonly number[];
  selectionCount: number;
  displayLabels: readonly string[];
  pieceRoleLabels: readonly string[];
  /** The part that the selection can move with the placement triad (`triadSubject`), or `""`. */
  triadSubject?: string;
  /** The part that the triad is on, or `null` outside the triad mode. */
  triadPart?: string | null;
}

export const DISPLAY_MODES = ["opaque", "transparent", "wireframe", "invisible"] as const;

const call = (...invocation: Invocation): NodeAction => ({ call: invocation });

export function nodeMenu({ id, flags, selectionCount, displayLabels, pieceRoleLabels, triadSubject = "", triadPart = null }: NodeMenuInput): NodeMenuLine[] {
  const colon = id.indexOf(":");
  const kind = colon < 0 ? id : id.slice(0, colon);
  const name = id.slice(colon + 1);
  const several = selectionCount > 1;
  const [shown, included, toSplit, toMerge, roleable, role] = flags;
  const display = flags[9] ?? -1;
  const beamRow = kind === "beams" || kind === "group" || kind === "quad" || kind === "beam";
  const treeNode = kind === "part" || kind === "assembly";
  const lines: NodeMenuLine[] = [];
  if (beamRow) {
    lines.push({ text: "Show 3ω light in the 3D view", checked: shown === 1, action: call("br_node_show", id, shown !== 1) });
    // Draw these beams and hide the others; on the Beams row, draw every beam.
    lines.push({ text: kind === "beams" ? "Show all beams" : "Show only these beams", action: call("br_show_only_beams", id) });
    lines.push({ text: "Include in calculations", checked: included === 1, action: call("br_node_include", id, included !== 1) });
    lines.push(null);
    lines.push({ text: "Fit view", action: call("br_fit_selection") });
    if (kind !== "beams") {
      lines.push({ text: "Look along beam", action: call("br_look_along_beam") });
      lines.push({ text: "Move to group…", action: { ask: "group" } });
    }
    lines.push(null);
    if (toSplit > 0) lines.push({ text: toSplit === 1 ? "Split quad into beams" : `Split ${toSplit} quads into beams`, action: call("br_split_quads", id) });
    if (toMerge > 0) lines.push({ text: toMerge === 1 ? "Merge beams into quad" : `Merge beams into ${toMerge} quads`, action: call("br_merge_quads", id) });
  } else if (display >= 0) {
    DISPLAY_MODES.forEach((mode, k) => lines.push({ text: displayLabels[k] ?? mode, checked: display === k, action: call("br_set_display", id, mode) }));
    lines.push(null);
    lines.push({ text: "Include in calculations", checked: included === 1, action: call("br_node_include", id, included !== 1) });
    if (roleable === 1) {
      lines.push(null);
      for (let k = 0; k < 3; k++) {
        lines.push({ text: `Role: ${pieceRoleLabels[k] ?? k}`, checked: role === k, enabled: flags[6 + k] === 1, action: call("br_piece_role", k) });
      }
    }
    lines.push(null);
    lines.push({ text: "Fit view", action: call("br_fit_selection") });
  } else if (kind === "frame") {
    lines.push({ text: "Draw axes in the 3D view", checked: shown === 1, action: call("br_set_triad", id, shown !== 1) });
    lines.push({ text: "Insert child frame", action: call("br_add_frame") });
    lines.push({ text: "Coordinate transform…", action: call("br_open_transform") });
  } else if (kind === "frames") {
    lines.push({ text: "Insert frame", action: call("br_add_frame") });
    lines.push({ text: "Coordinate transform…", action: call("br_open_transform") });
  } else if (kind === "target") {
    lines.push({ text: "Fit view", action: call("br_fit_all") });
    lines.push({ text: "New assembly", action: call("br_new_assembly") });
  } else if (kind === "task") {
    lines.push({ text: "Run", action: call("br_run_task", name) });
  }
  // The triad moves the part that the selection names, so the line is for a single part,
  // an assembly, or a piece of a part.
  if (triadSubject !== "" && !several && (treeNode || kind === "comp" || kind === "window")) {
    lines.push(null);
    lines.push({ text: "Move with triad", checked: triadPart === triadSubject, action: { triad: triadSubject } });
  }
  if (treeNode) {
    lines.push(null);
    lines.push({ text: "New assembly from selection", action: call("br_new_assembly") });
    lines.push({ text: "Move into assembly…", action: { ask: "assembly" } });
    if (kind === "assembly" && !several) lines.push({ text: "Ungroup", action: call("br_ungroup_assembly") });
  }
  if ((treeNode || kind === "frame") && !several) {
    if (kind === "frame") lines.push(null);
    lines.push({ text: "Rename…", action: { ask: "rename", name } });
  }
  if (treeNode || kind === "window" || kind === "frame") {
    if (kind === "window") lines.push(null);
    const text = several ? `Remove ${selectionCount} selected` : kind === "assembly" ? "Remove with its contents" : "Remove";
    lines.push({ text, action: call("br_remove_selected") });
  }
  return lines;
}

/** The menu of the empty 3D view. */
export function viewMenu(view: { ortho: boolean; turntable: boolean; cutaway: boolean }): NodeMenuLine[] {
  return [
    { text: "Fit view", action: call("br_fit_all") },
    null,
    { text: "Orthographic projection", checked: view.ortho, action: call("br_projection", !view.ortho) },
    { text: "Turntable orbit", checked: view.turntable, action: call("br_turntable", !view.turntable) },
    { text: "Cutaway", checked: view.cutaway, action: call("br_set_cutaway", !view.cutaway) },
  ];
}
