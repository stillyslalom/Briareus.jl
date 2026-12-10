import { describe, expect, it } from "vitest";
import { TRIAD_SNAP } from "../protocol";
import { add, CadCamera, scale, type Pixel, type Vec3 } from "./camera";
import { ARROW_PIXELS, axisOf, dragAmount, handleAt, handlePolyline, HANDLES, handleUsable, snap, snapStep, startDrag, triadFrame, triadLength, type Handle, type TriadFrame } from "./triad";
import { entryLabels } from "./triadMode";
import { escapeTriad, startTriad, stopTriad, toggleTriad, triadStore } from "./triadStore";

function camera(ortho = false): CadCamera {
  const c = new CadCamera();
  c.width = 900;
  c.height = 600;
  c.ortho = ortho;
  c.home = c.bounds = { center: [0, 0, 0], radius: 4 };
  c.orient("iso");
  return c;
}

// A frame off the chamber's origin, turned 30° about z.
const C = Math.cos(Math.PI / 6);
const S = Math.sin(Math.PI / 6);
const FRAME = triadFrame([0.4, -0.3, 0.6, C, S, 0, -S, C, 0, 0, 0, 1]) as TriadFrame;
const handle = (kind: Handle["kind"], axis: number): Handle => ({ kind, axis });
const pointAt = (frame: TriadFrame, a: number, b: number, c: number): Vec3 => add(add(add(frame.origin, scale(frame.axes[0], a)), scale(frame.axes[1], b)), scale(frame.axes[2], c));

describe("the triad's frame", () => {
  it("reads the origin and the axes from the session's 12 numbers", () => {
    expect(FRAME.origin).toEqual([0.4, -0.3, 0.6]);
    expect(FRAME.axes[1]).toEqual([-S, C, 0]);
    expect(axisOf(FRAME, 4)).toBe(FRAME.axes[0]);
    expect(axisOf(FRAME, 5)).toBe(FRAME.axes[1]);
  });

  it("is absent for a part without a triad", () => {
    expect(triadFrame([])).toBeNull();
    expect(triadFrame([1, 2, 3])).toBeNull();
  });

  it.each([false, true])("keeps the arrow length on the screen (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const lengths = [1, 0.4, 3].map((zoom) => {
      c.eye = add(c.lookat, scale(add(c.eye, scale(c.lookat, -1)), zoom));
      const L = triadLength(c, FRAME.origin);
      // A segment of the arrow's length across the line of sight covers `ARROW_PIXELS` pixels.
      const a = c.project(FRAME.origin);
      const b = c.project(add(FRAME.origin, scale(c.frame().right, L)));
      return Math.hypot(b[0] - a[0], b[1] - a[1]);
    });
    expect(lengths.every((pixels) => Math.abs(pixels - ARROW_PIXELS) < 1e-6)).toBe(true);
  });
});

describe("the handle under the pointer", () => {
  it.each([false, true])("is the handle whose line the pixel lies on (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const L = triadLength(c, FRAME.origin);
    const found = HANDLES.map((h) => {
      const points = handlePolyline(FRAME, L, h);
      // A point on the handle that no other handle passes: three fifths of the way along
      // an arrow, the middle of a square, and a ring's point 30° from an axis.
      const p: Vec3 =
        h.kind === "move"
          ? add(points[0], scale(add(points[1], scale(points[0], -1)), 0.6))
          : h.kind === "plane"
            ? scale(add(points[0], points[2]), 0.5)
            : points[4];
      return handleAt(c, FRAME, L, c.project(p));
    });
    expect(found).toEqual(HANDLES);
  });

  it("is none away from the triad", () => {
    const c = camera();
    const L = triadLength(c, FRAME.origin);
    const o = c.project(FRAME.origin);
    expect(handleAt(c, FRAME, L, [o[0] + 3 * ARROW_PIXELS, o[1]])).toBeNull();
  });

  it("skips an arrow along the line of sight, and the rings and squares seen edge-on", () => {
    const c = camera(true);
    c.orient("top");
    const frame = triadFrame([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]) as TriadFrame;
    const L = triadLength(c, frame.origin);
    const usable = HANDLES.filter((h) => handleUsable(c, frame, L, h)).map((h) => `${h.kind}${h.axis}`);
    expect(usable).toEqual(["move1", "move2", "turn3", "plane3"]);
  });
});

describe("a drag", () => {
  it.each([false, true])("moves by the distance between the points under the pointer (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const amounts = [1, 2, 3].map((k) => {
      const drag = startDrag(c, FRAME, handle("move", k), c.project(add(FRAME.origin, scale(axisOf(FRAME, k), 0.5))));
      return dragAmount(c, drag, c.project(add(FRAME.origin, scale(axisOf(FRAME, k), 0.5 + 0.37))))[0];
    });
    expect(amounts.every((amount) => Math.abs(amount - 0.37) < 1e-9)).toBe(true);
  });

  it.each([false, true])("moves in a square's plane along its two axes (ortho %s)", (ortho) => {
    const c = camera(ortho);
    // The square normal to z moves along x and y.
    const drag = startDrag(c, FRAME, handle("plane", 3), c.project(pointAt(FRAME, 0.3, 0.3, 0)));
    const [a, b] = dragAmount(c, drag, c.project(pointAt(FRAME, 0.3 + 0.21, 0.3 - 0.4, 0)));
    expect(Math.abs(a - 0.21)).toBeLessThan(1e-9);
    expect(Math.abs(b + 0.4)).toBeLessThan(1e-9);
  });

  it("turns by the angle that the pointer sweeps about the origin, past a half turn", () => {
    const c = camera(true);
    c.orient("top");
    // From above, the z axis points at the viewer, so a counterclockwise sweep is positive.
    const drag = startDrag(c, FRAME, handle("turn", 3), c.project(pointAt(FRAME, 1, 0, 0)));
    const angles = [40, 80, 120, 160, 200, 240].map((degrees) => {
      const t = (degrees * Math.PI) / 180;
      return dragAmount(c, drag, c.project(pointAt(FRAME, Math.cos(t), Math.sin(t), 0)))[0];
    });
    expect(angles.every((angle, i) => Math.abs(angle - 40 * (i + 1)) < 1e-9)).toBe(true);
    // From below, the pointer follows the same points clockwise on the screen, and the turn is the same.
    c.orient("bottom");
    const below = startDrag(c, FRAME, handle("turn", 3), c.project(pointAt(FRAME, 1, 0, 0)));
    const t = Math.PI / 4;
    expect(dragAmount(c, below, c.project(pointAt(FRAME, Math.cos(t), Math.sin(t), 0)))[0]).toBeCloseTo(45, 9);
  });
});

describe("snapping", () => {
  it("follows the pointer without a key, and snaps to the session's steps with Shift", () => {
    const off = { shift: false, ctrl: false };
    const on = { shift: true, ctrl: false };
    const fine = { shift: true, ctrl: true };
    expect(snapStep("move", 0.25, off)).toBeLessThanOrEqual(0.001);
    expect(snapStep("turn", 0.25, off)).toBeLessThanOrEqual(0.01);
    expect(snapStep("move", 0.25, on)).toBe(0.25);
    expect(snapStep("plane", 0.25, on)).toBe(0.25);
    expect(snapStep("turn", 0.25, on)).toBe(TRIAD_SNAP.turn);
    expect(snapStep("move", 0.25, fine)).toBe(0.25 / TRIAD_SNAP.fineDivisor);
    expect(snapStep("turn", 0.25, fine)).toBe(TRIAD_SNAP.fineTurn);
    // Ctrl without Shift does not snap.
    expect(snapStep("turn", 0.25, { shift: false, ctrl: true })).toBe(snapStep("turn", 0.25, off));
    // A Move-along step that is no positive number leaves the drag smooth.
    expect(snapStep("move", Number.NaN, on)).toBe(snapStep("move", 0.25, off));
  });

  it("rounds to whole steps as short decimals", () => {
    expect(snap(0.29, 0.1)).toBe(0.3);
    expect(snap(-0.31, 0.1)).toBe(-0.3);
    expect(snap(0.04, 0.1)).toBe(0);
    expect(Object.is(snap(-0.04, 0.1), 0)).toBe(true);
    expect(snap(37, 15)).toBe(30);
    expect(snap(38, 15)).toBe(45);
  });
});

describe("the triad mode", () => {
  it("starts on request only, and Escape reaches the mode while it is on", () => {
    stopTriad();
    expect(triadStore.getState().part).toBeNull();
    expect(escapeTriad()).toBe(false);
    startTriad("");
    expect(triadStore.getState().part).toBeNull();
    toggleTriad("hohlraum");
    expect(triadStore.getState().part).toBe("hohlraum");
    const before = triadStore.getState().escapes;
    expect(escapeTriad()).toBe(true);
    expect(triadStore.getState().escapes).toBe(before + 1);
    toggleTriad("capsule");
    expect(triadStore.getState().part).toBe("capsule");
    toggleTriad("capsule");
    expect(triadStore.getState().part).toBeNull();
  });

  it("labels a handle's entry box with its axes and unit", () => {
    expect(entryLabels(handle("move", 2))).toEqual({ labels: ["Move along y"], unit: "mm" });
    expect(entryLabels(handle("turn", 3))).toEqual({ labels: ["Rotate about z"], unit: "°" });
    expect(entryLabels(handle("plane", 2))).toEqual({ labels: ["Move along z", "Move along x"], unit: "mm" });
  });
});

// The pixels of the tests lie inside the view.
const inside = (px: Pixel) => px[0] >= 0 && px[0] <= 900 && px[1] >= 0 && px[1] <= 600;
it("draws the test frame inside the view", () => {
  expect(inside(camera().project(FRAME.origin))).toBe(true);
});
