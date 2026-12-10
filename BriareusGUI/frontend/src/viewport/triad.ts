// The placement triad's geometry and drag arithmetic, without a renderer. The triad has
// three arrows, three rings, and three squares along the axes that `br_triad_frame`
// returns, and it has a constant size on the screen. A drag gives an amount in mm or
// degrees, and the session applies the amount (`br_triad_preview`, `br_triad_move`).

import { TRIAD_SNAP } from "../protocol";
import { add, dot, scale, sub, type Pixel, type Vec3 } from "./camera";
import { segmentDistance } from "./cut";

export type HandleKind = "move" | "turn" | "plane";

/** A handle, which is an arrow along an axis, a ring about that axis, or the square normal to it. Axes count from 1. */
export interface Handle {
  kind: HandleKind;
  axis: number;
}

export const HANDLES: readonly Handle[] = (["move", "turn", "plane"] as const).flatMap((kind) => [1, 2, 3].map((axis) => ({ kind, axis })));

export const AXIS_NAMES = ["x", "y", "z"] as const;

/** The frame that the handles move in: the origin (mm) and the three unit axes. */
export interface TriadFrame {
  origin: Vec3;
  axes: [Vec3, Vec3, Vec3];
}

/** The frame from the 12 numbers of `br_triad_frame`, or `null` for a part without a triad. */
export function triadFrame(numbers: readonly number[]): TriadFrame | null {
  if (numbers.length !== 12 || !numbers.every(Number.isFinite)) return null;
  const at = (i: number): Vec3 => [numbers[i], numbers[i + 1], numbers[i + 2]];
  return { origin: at(0), axes: [at(3), at(6), at(9)] };
}

/** The arrow length on the screen (pixels). */
export const ARROW_PIXELS = 70;
/** The ring radius as a fraction of the arrow length. */
export const RING_RADIUS = 0.62;
/** Where a square's sides start and end along its two axes, as fractions of the arrow length. */
export const PLANE_SPAN = [0.2, 0.38] as const;
/** Where an arrow's shaft starts, as a fraction of the arrow length. */
export const ARROW_START = 0.18;
/** How near (pixels) to a handle's line a press grabs it. */
export const GRAB_PIXELS = 6;
const RING_SEGMENTS = 48;
// A drag without a snap rounds to these increments (mm and degrees), so the amount that
// the session records is a short decimal.
const SMOOTH_MOVE = 0.001;
const SMOOTH_TURN = 0.01;

/** The camera members (`CadCamera`) that the arithmetic uses. */
export interface TriadCamera {
  eye: Vec3;
  frame(): { forward: Vec3; right: Vec3; up: Vec3 };
  project(p: Vec3): Pixel;
  pixelRay(px: Pixel): { origin: Vec3; direction: Vec3 };
  pixelSize(p: Vec3): number;
}

/** The arrow length (mm) of a triad at `origin`, which is `ARROW_PIXELS` long on the screen. */
export const triadLength = (camera: TriadCamera, origin: Vec3): number => ARROW_PIXELS * camera.pixelSize(origin);

/** Axis `k` of a frame, counted from 1 and continued cyclically. */
export const axisOf = (frame: TriadFrame, k: number): Vec3 => frame.axes[(((k - 1) % 3) + 3) % 3];

/** The line of a handle as chamber points, for a triad with arrows `length` mm long. */
export function handlePolyline(frame: TriadFrame, length: number, handle: Handle): Vec3[] {
  const O = frame.origin;
  const k = handle.axis;
  const along = (a: number, e: Vec3, b = 0, f: Vec3 = e): Vec3 => add(add(O, scale(e, a * length)), scale(f, b * length));
  if (handle.kind === "move") return [along(ARROW_START, axisOf(frame, k)), along(1, axisOf(frame, k))];
  const a = axisOf(frame, k + 1);
  const b = axisOf(frame, k + 2);
  if (handle.kind === "plane") {
    const [s, t] = PLANE_SPAN;
    return [along(s, a, s, b), along(t, a, s, b), along(t, a, t, b), along(s, a, t, b), along(s, a, s, b)];
  }
  return Array.from({ length: RING_SEGMENTS + 1 }, (_, i) => {
    const angle = (2 * Math.PI * i) / RING_SEGMENTS;
    return along(RING_RADIUS * Math.cos(angle), a, RING_RADIUS * Math.sin(angle), b);
  });
}

/**
 * Whether the camera's direction allows a drag of the handle. An arrow along the line of
 * sight is shorter than 12 pixels on the screen, and a ring or a square seen edge-on has
 * its axis more than 81° from the line of sight.
 */
export function handleUsable(camera: TriadCamera, frame: TriadFrame, length: number, handle: Handle): boolean {
  const e = axisOf(frame, handle.axis);
  if (handle.kind === "move") {
    const a = camera.project(frame.origin);
    const b = camera.project(add(frame.origin, scale(e, length)));
    return Math.hypot(b[0] - a[0], b[1] - a[1]) >= 12;
  }
  return Math.abs(dot(e, camera.frame().forward)) >= 0.15;
}

// Whether a pixel lies inside the convex polygon `q`, whose last point repeats the first.
function insideConvex(px: Pixel, q: readonly Pixel[]): boolean {
  let side = 0;
  for (let j = 0; j + 1 < q.length; j++) {
    const z = (q[j + 1][0] - q[j][0]) * (px[1] - q[j][1]) - (q[j + 1][1] - q[j][1]) * (px[0] - q[j][0]);
    if (z === 0) continue;
    if (side === 0) side = Math.sign(z);
    else if (Math.sign(z) !== side) return false;
  }
  return side !== 0;
}

/**
 * The handle under a pixel, which is the handle whose line passes nearest within
 * `GRAB_PIXELS`, or the square that contains the pixel. The result is `null` for none.
 * Handles that the view cannot drag are skipped (`handleUsable`).
 */
export function handleAt(camera: TriadCamera, frame: TriadFrame, length: number, px: Pixel): Handle | null {
  const { forward } = camera.frame();
  const ahead = (p: Vec3) => dot(sub(p, camera.eye), forward) > 0;
  let best = GRAB_PIXELS;
  let hit: Handle | null = null;
  for (const handle of HANDLES) {
    if (!handleUsable(camera, frame, length, handle)) continue;
    const points = handlePolyline(frame, length, handle);
    if (handle.kind === "plane" && points.every(ahead) && insideConvex(px, points.map((p) => camera.project(p)))) {
      best = 0;
      hit = handle;
      continue;
    }
    for (let j = 0; j + 1 < points.length; j++) {
      if (!ahead(points[j]) || !ahead(points[j + 1])) continue;
      const d = segmentDistance(px, camera.project(points[j]), camera.project(points[j + 1]));
      if (d < best) {
        best = d;
        hit = handle;
      }
    }
  }
  return hit;
}

/** The position (mm) along the axis `e` through `origin` that lies nearest the pixel's ray. */
export function axisPosition(camera: TriadCamera, origin: Vec3, e: Vec3, px: Pixel): number {
  const ray = camera.pixelRay(px);
  const w = sub(origin, ray.origin);
  const b = dot(e, ray.direction);
  const den = 1 - b * b;
  return den < 1e-9 ? 0 : (b * dot(ray.direction, w) - dot(e, w)) / den;
}

/**
 * Where the pixel's ray meets the plane through the frame's origin normal to axis `k`, as
 * positions (mm) along axes `k + 1` and `k + 2`. A ray along the plane gives `[0, 0]`.
 */
export function planePosition(camera: TriadCamera, frame: TriadFrame, k: number, px: Pixel): [number, number] {
  const ray = camera.pixelRay(px);
  const n = axisOf(frame, k);
  const den = dot(ray.direction, n);
  if (Math.abs(den) < 1e-9) return [0, 0];
  const p = add(ray.origin, scale(ray.direction, dot(sub(frame.origin, ray.origin), n) / den));
  const d = sub(p, frame.origin);
  return [dot(d, axisOf(frame, k + 1)), dot(d, axisOf(frame, k + 2))];
}

// The angle (radians, counterclockwise on the screen) of a pixel about the frame's projected origin.
function screenAngle(camera: TriadCamera, frame: TriadFrame, px: Pixel): number {
  const o = camera.project(frame.origin);
  return Math.atan2(o[1] - px[1], px[0] - o[0]);
}

/** A drag in progress: the handle, the frame at the press, and where the press fell. */
export interface TriadDrag {
  handle: Handle;
  frame: TriadFrame;
  /** The press along the arrow, or in the square's plane (mm). */
  start: [number, number];
  /** The screen angle that a ring's drag has swept (radians), and the pointer's last angle. */
  swept: number;
  last: number;
}

export function startDrag(camera: TriadCamera, frame: TriadFrame, handle: Handle, px: Pixel): TriadDrag {
  const start: [number, number] =
    handle.kind === "move" ? [axisPosition(camera, frame.origin, axisOf(frame, handle.axis), px), 0] : handle.kind === "plane" ? planePosition(camera, frame, handle.axis, px) : [0, 0];
  return { handle, frame, start, swept: 0, last: screenAngle(camera, frame, px) };
}

/**
 * The amount of a drag with the pointer at `px`, before a snap. An arrow gives the move
 * (mm) along its axis, and a square gives the moves along its two axes. A ring gives the
 * turn (degrees, right-handed about its axis) that the pointer has swept about the
 * triad's origin on the screen, which the function accumulates in `drag`.
 */
export function dragAmount(camera: TriadCamera, drag: TriadDrag, px: Pixel): [number, number] {
  const { handle, frame } = drag;
  const e = axisOf(frame, handle.axis);
  if (handle.kind === "move") return [axisPosition(camera, frame.origin, e, px) - drag.start[0], 0];
  if (handle.kind === "plane") {
    const [a, b] = planePosition(camera, frame, handle.axis, px);
    return [a - drag.start[0], b - drag.start[1]];
  }
  const angle = screenAngle(camera, frame, px);
  let step = angle - drag.last;
  step -= 2 * Math.PI * Math.round(step / (2 * Math.PI));
  drag.swept += step;
  drag.last = angle;
  // Counterclockwise on the screen is a positive turn about an axis that points at the viewer.
  const sign = dot(e, camera.frame().forward) < 0 ? 1 : -1;
  return [(sign * drag.swept * 180) / Math.PI, 0];
}

/**
 * The increment that a drag snaps to. A drag follows the pointer smoothly, Shift snaps
 * an arrow to the Move-along step and a ring to the turn step, and Ctrl with Shift snaps
 * to the fine steps.
 */
export function snapStep(kind: HandleKind, moveStep: number, keys: { shift: boolean; ctrl: boolean }): number {
  const turn = kind === "turn";
  if (!keys.shift) return turn ? SMOOTH_TURN : SMOOTH_MOVE;
  if (turn) return keys.ctrl ? TRIAD_SNAP.fineTurn : TRIAD_SNAP.turn;
  const step = moveStep > 0 && Number.isFinite(moveStep) ? moveStep : SMOOTH_MOVE;
  return keys.ctrl ? step / TRIAD_SNAP.fineDivisor : step;
}

/** `x` as a whole number of steps, as a decimal with 12 significant digits (`triad_snap`). */
export function snap(x: number, step: number): number {
  const n = Math.round(x / step);
  return n === 0 ? 0 : Number((n * step).toPrecision(12));
}
