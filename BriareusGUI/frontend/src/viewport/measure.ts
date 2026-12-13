// This file contains the click logic for the 3D view's measure tool. The server stores the tool's state and builds the
// `measure` layer from it, so the view only sends pointer rays: a move shows the distance to
// the point under the pointer, and a click places a point. Orbit, pan, and zoom work as
// usual while the tool is active, because a drag is not a click.

import type { Pixel, Release } from "./camera";

/** A point that a button release places in the measure tool, and whether it snaps to a feature. */
export interface MeasureClick {
  pixel: Pixel;
  snap: boolean;
}

/**
 * Return the point that a button release places while the measure tool is active, or
 * `null` when the release places none. A click or double click of the left button places a
 * point, and Ctrl turns snapping off. A drag ends as usual, and a right click opens the
 * menu.
 */
export function measureClick(release: Release): MeasureClick | null {
  if (release.kind !== "click" && release.kind !== "double") return null;
  return { pixel: release.pixel, snap: !release.ctrl };
}

/**
 * Pass an Escape press to the measure tool. While the tool is active, `end` runs and the
 * function returns `true`, so the key ends the tool and leaves the selection unchanged.
 */
export function escapeMeasure(measuring: boolean | undefined, end: () => void): boolean {
  if (measuring !== true) return false;
  end();
  return true;
}
