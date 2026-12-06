// Which part the placement triad moves. The triad is a mode of the 3D view that the user
// enters on request, so a selection alone never shows it. The Properties pane, the menus,
// and the G key start the mode, and the 3D view draws the triad and ends the mode.

import { createStore } from "zustand/vanilla";

export interface TriadState {
  /** The name of the part that the triad moves, or `null` outside the mode. */
  part: string | null;
  /** The count of Escape presses in the mode. The 3D view cancels a drag or ends the mode on each. */
  escapes: number;
}

export const triadStore = createStore<TriadState>(() => ({ part: null, escapes: 0 }));

/** Show the placement triad on the part named `part`. */
export function startTriad(part: string): void {
  if (part !== "") triadStore.setState({ part });
}

export function stopTriad(): void {
  triadStore.setState({ part: null });
}

/** Start the mode on `part`, or end it when the triad is already on that part. */
export function toggleTriad(part: string): void {
  if (triadStore.getState().part === part) stopTriad();
  else startTriad(part);
}

/** Pass an Escape press to the mode. Returns whether the mode was on, and so took the key. */
export function escapeTriad(): boolean {
  const { part, escapes } = triadStore.getState();
  if (part === null) return false;
  triadStore.setState({ escapes: escapes + 1 });
  return true;
}
