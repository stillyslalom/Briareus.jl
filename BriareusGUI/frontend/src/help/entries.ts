// The Help entries of this window. The texts come from the Qt window's file (the module
// `briareus-help`), so the two windows explain the design in the same words. An entry
// below replaces the one with the same key where this window works differently.

import * as shared from "briareus-help";
import type { HelpItem, HelpPage } from "briareus-help";

export type { HelpItem, HelpPage };

const lines = (text: string): string =>
  text
    .split("\n")
    .map((line) => line.trim())
    .join("\n")
    .trim();

const REPLACED: readonly HelpItem[] = [
  {
    key: "start.keys",
    title: "Mouse and keys",
    tip: "Navigation and keyboard shortcuts",
    text: lines(`
      **3D view**

      - Wheel: zoom toward the pointer.
      - Left or middle drag: orbit about the selection, or about the point under the pointer.
      - Right drag, Shift + drag, or Ctrl + middle drag: pan.
      - Click: select. Ctrl + click: add or remove. Esc: clear the selection.
      - Double click: fit the view to what was clicked. Right click: the commands for what was clicked.
      - G: move the selected part with the triad.

      **Charts and images**

      - Wheel: zoom. Drag: zoom to a box. Double click: restore the view.

      **Keyboard**

      - Ctrl + K: search the commands, parts, beams, ports, and diagnostics.
      - Ctrl + Z, Ctrl + Y: undo, redo.
      - Delete: remove the selected parts, assemblies, frames, and windows.
      - Ctrl + S, Ctrl + Shift + S, Ctrl + O: save, save as, open a session.
      - Ctrl + R: compute the drive.
      - [ and ]: step the drive history back and forward.
      - Ctrl + B, Ctrl + I, Ctrl + J: collapse or open the left, right, and bottom panes. Shift + Space: all of them.
      - F1: Help.`),
  },
  {
    key: "part.triad",
    title: "Moving with the triad",
    tip: "Press G, then drag an arrow to move or a ring to turn",
    text: lines(`
      The triad moves the selected part in the 3D view, along the axes of the frame that the part is placed in.

      To show the triad, select a part and press **G**, right-click the part and pick **Move with triad**, or press **Move with triad** in the Placement section. Selecting a part does not show the triad.

      - Drag an **arrow** to move the part along that axis.
      - Drag a **square** to move the part in that plane.
      - Drag a **ring** to turn the part about that axis.

      A drag follows the pointer. Hold **Shift** to snap a move to the **Move along** step and a turn to 15°. Hold **Ctrl** with **Shift** to snap to a tenth of that step and to 1°.

      Click a handle to type an exact amount. Each drag or typed amount is one undo step. **Done** or **Esc** leaves the triad.`),
  },
  {
    key: "time.cursor",
    title: "What the 3D view shows",
    tip: "Beam powers, or a time of the drive history",
    text: lines(`
      The 3D view colors the target by one of two drives:

      - **Static**: the drive at the powers set on the beams. Pointing and power edits show immediately.
      - **History**: the drive at one time of the latest drive history.

      The time bar appears under the panes once a history has run. The curve under its slider is the total laser power.

      - Drag the slider, or type a time in ns.
      - Press **[** and **]** to step back and forward.
      - Press play to run through the history, with **Loop** to start again at the end.

      The 3D view, the time charts, and the diagnostics all show the time of the bar. The History view is unavailable while the history is out of date. **Run again** computes the history for the current design.`),
  },
];

const replaced = new Map(REPLACED.map((item) => [item.key, item]));

export const pages: HelpPage[] = shared.pages.map((page) => ({ ...page, items: page.items.map((item) => replaced.get(item.key) ?? item) }));

const entries = new Map(pages.flatMap((page) => page.items.map((item) => [item.key, item] as const)));

/** Whether `key` is a topic. */
export const has = (key: string): boolean => entries.has(key);

/** A topic's one-line hint: its `tip`, or else its title. `""` for an unknown topic. */
export function hint(key: string): string {
  const item = entries.get(key);
  return item === undefined ? "" : item.tip || item.title;
}

/** The index into `pages` of a topic's page, or 0 for an unknown topic. */
export const pageOf = shared.pageOf;

/** The keys that this window replaces, for the check that each still names an entry of the shared file. */
export const REPLACED_KEYS: readonly string[] = REPLACED.map((item) => item.key);
