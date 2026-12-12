// The camera of the 3D view, with its pose, gestures, and projection. Pixels are counted
// from the view's top left corner. The camera has no graphics state, so the tests run it
// directly.

export type Vec3 = [number, number, number];
export type Pixel = [number, number];

export const add = (a: Vec3, b: Vec3): Vec3 => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
export const sub = (a: Vec3, b: Vec3): Vec3 => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
export const scale = (a: Vec3, s: number): Vec3 => [a[0] * s, a[1] * s, a[2] * s];
export const dot = (a: Vec3, b: Vec3): number => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
export const cross = (a: Vec3, b: Vec3): Vec3 => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];
export const norm = (a: Vec3): number => Math.hypot(a[0], a[1], a[2]);
export const normalized = (a: Vec3): Vec3 => scale(a, 1 / norm(a));

/** Rotate `v` about the unit vector `axis` by `angle` radians. */
export function rotate(v: Vec3, axis: Vec3, angle: number): Vec3 {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  return add(add(scale(v, c), scale(cross(axis, v), s)), scale(axis, dot(axis, v) * (1 - c)));
}

// The unit vector at the fraction `t` along the great arc from `a` to `b` (unit vectors).
// Opposite vectors have no unique arc, so the arc then turns about `pole`.
function slerp(a: Vec3, b: Vec3, t: number, pole: Vec3): Vec3 {
  const c = Math.min(1, Math.max(-1, dot(a, b)));
  if (c > 1 - 1e-9) return b;
  let axis = cross(a, b);
  if (norm(axis) < 1e-6) axis = norm(cross(pole, a)) > 1e-6 ? cross(a, cross(pole, a)) : cross(a, [1, 0, 0]);
  return rotate(a, normalized(axis), Math.acos(c) * t);
}

/** Where a camera is and how it is turned. */
export interface Pose {
  eye: Vec3;
  lookat: Vec3;
  up: Vec3;
}

/**
 * The pose at the fraction `t` of the way from `a` to `b`. The look-at point and the
 * distance move in a straight line, and the view direction and the up vector turn along
 * great arcs, so the target stays in view during a change of view.
 */
export function tweenPose(a: Pose, b: Pose, t: number): Pose {
  if (t <= 0) return a;
  if (t >= 1) return b;
  const mix = (p: Vec3, q: Vec3): Vec3 => add(scale(p, 1 - t), scale(q, t));
  const fromA = sub(a.eye, a.lookat);
  const fromB = sub(b.eye, b.lookat);
  const lookat = mix(a.lookat, b.lookat);
  const direction = slerp(normalized(fromA), normalized(fromB), t, normalized(a.up));
  const distance = norm(fromA) * (1 - t) + norm(fromB) * t;
  const up = slerp(normalized(a.up), normalized(b.up), t, normalized(fromA));
  return { eye: add(lookat, scale(direction, distance)), lookat, up };
}

/** Radians of orbit per view height of drag. */
export const ORBIT_RATE = Math.PI;
/** The distance factor per wheel notch. */
export const ZOOM_STEP = 0.85;
/** How far (pixels) a press may move and still be a click. */
export const CLICK_SLOP = 4;
/** The longest time (seconds) between the two clicks of a double click. */
export const DOUBLE_CLICK = 0.4;

/** The standard views: the direction that the camera looks along, and the up direction. */
export const STANDARD_VIEWS: Record<string, [Vec3, Vec3]> = {
  iso: [[1, 1, -0.75], [0, 0, 1]],
  front: [[0, 1, 0], [0, 0, 1]],
  back: [[0, -1, 0], [0, 0, 1]],
  right: [[-1, 0, 0], [0, 0, 1]],
  left: [[1, 0, 0], [0, 0, 1]],
  top: [[0, 0, -1], [0, 1, 0]],
  bottom: [[0, 0, 1], [0, 1, 0]],
};

export interface Sphere {
  center: Vec3;
  radius: number;
}

export type Button = "left" | "middle" | "right";

/**
 * The kind of button release: the end of a drag, a click or double click of the left
 * button, or a click of the right button, which opens the menu.
 */
export type Release = { kind: "drag" } | { kind: "click" | "double"; pixel: Pixel; ctrl: boolean } | { kind: "menu"; pixel: Pixel };

type Mode = "none" | "orbit_pending" | "pan_pending" | "orbit" | "pan";

export class CadCamera {
  eye: Vec3 = [1, 1, 1];
  lookat: Vec3 = [0, 0, 0];
  up: Vec3 = [0, 0, 1];
  /** The vertical field of view (degrees). */
  fov = 30;
  /** Orthographic projection, at the scale that the perspective view has at the look-at distance. */
  ortho = false;
  /** Keep chamber `z` up while orbiting. Otherwise the rotation is free about the screen axes. */
  turntable = true;
  /** The sphere that contains everything drawn. It sets the near and far planes. */
  bounds: Sphere = { center: [0, 0, 0], radius: 1 };
  /** The sphere that `fit` shows by default: the target. */
  home: Sphere = { center: [0, 0, 0], radius: 1 };
  width = 800;
  height = 600;

  /**
   * The distance along a ray to the first drawn surface, or `Infinity`. The zoom, orbit,
   * and pan gestures anchor at that surface point.
   */
  pick: (origin: Vec3, direction: Vec3) => number = () => Infinity;
  /** The rotation center to use (the selection's center), or `null`. */
  pivot: () => Vec3 | null = () => null;
  /** Runs after every pose change. */
  onChange: () => void = () => undefined;

  private mode: Mode = "none";
  private button: Button = "left";
  private pressPos: Pixel = [0, 0];
  private lastPos: Pixel = [0, 0];
  private center: Vec3 = [0, 0, 0];
  private grab: Vec3 = [0, 0, 0];
  private lastClick = -Infinity;
  private clickCtrl = false;

  constructor() {
    this.orient("iso");
  }

  get aspect(): number {
    return this.width / Math.max(this.height, 1);
  }

  private get tanHalf(): number {
    return Math.tan((this.fov * Math.PI) / 360);
  }

  /** The camera frame: forward (toward the look-at point), right, and true up. */
  frame(): { forward: Vec3; right: Vec3; up: Vec3 } {
    const forward = normalized(sub(this.lookat, this.eye));
    let right = cross(forward, this.up);
    if (norm(right) < 1e-9) right = cross(forward, Math.abs(forward[2]) < 0.9 ? [0, 0, 1] : [1, 0, 0]);
    right = normalized(right);
    return { forward, right, up: cross(right, forward) };
  }

  /**
   * The near and far distances. With `tight`, the planes enclose the bounding sphere as
   * closely as a linear depth buffer needs. Otherwise the planes are generous, for a depth
   * buffer that retains its precision over a large range. The near plane is then a small
   * fraction of the look-at distance, and the far plane lies well beyond the bounding sphere.
   *
   * The graphics card clips with a single-precision projection matrix, in which the far
   * plane's position has a relative error of about `1.2e-7 far / (2 near)`. The generous
   * far plane is therefore at least twice the depth of the farthest point of the bounding
   * sphere, and the near plane is at least `2.5e-7` of that depth. With both bounds, the
   * clip test passes every point of the sphere that lies beyond the near plane.
   */
  clipPlanes(tight: boolean): { near: number; far: number } {
    const { center, radius } = this.bounds;
    const { forward } = this.frame();
    const depth = dot(sub(center, this.eye), forward);
    let far = depth + 1.02 * radius;
    if (this.ortho) return { near: depth - 1.02 * radius, far };
    const distance = norm(sub(this.lookat, this.eye));
    if (!tight) {
      const farthest = Math.max(depth + radius, 0);
      return { near: Math.max(1e-3, 1e-4 * distance, 2.5e-7 * farthest), far: Math.max(2 * farthest, 10 * radius, 20_000) };
    }
    far = Math.max(far, 1e-6);
    const near = Math.max(depth - 1.02 * radius, 1e-3 * distance, 1e-5 * far);
    return { near: Math.min(near, 0.5 * far), far };
  }

  /** The half height of the view at the look-at distance (mm). */
  halfHeight(): number {
    return norm(sub(this.lookat, this.eye)) * this.tanHalf;
  }

  /** The ray through a pixel. */
  pixelRay(px: Pixel): { origin: Vec3; direction: Vec3 } {
    const { forward, right, up } = this.frame();
    const x = (2 * px[0]) / this.width - 1;
    const y = 1 - (2 * px[1]) / this.height;
    const t = this.tanHalf;
    if (this.ortho) {
      const hh = this.halfHeight();
      const onPlane = add(add(this.eye, scale(right, x * hh * this.aspect)), scale(up, y * hh));
      return { origin: sub(onPlane, scale(forward, 10 * this.bounds.radius)), direction: forward };
    }
    const direction = normalized(add(add(forward, scale(right, x * t * this.aspect)), scale(up, y * t)));
    return { origin: this.eye, direction };
  }

  /** The pixel position of a point. */
  project(p: Vec3): Pixel {
    const { forward, right, up } = this.frame();
    const d = sub(p, this.eye);
    const s = this.ortho ? this.halfHeight() : Math.max(dot(d, forward), 1e-12) * this.tanHalf;
    const x = dot(d, right) / (s * this.aspect);
    const y = dot(d, up) / s;
    return [((x + 1) * this.width) / 2, ((1 - y) * this.height) / 2];
  }

  /**
   * The distance along a pixel's ray to the gesture anchor when the ray crosses no surface.
   * The anchor is the ray's point nearest to the target center (the center of `home`), so
   * a drag over empty space orbits about a point at the target's depth. The look-at point
   * is not used, because pans and zooms can move it far from the target.
   *
   * In a perspective view, the anchor lies in front of the eye. Its distance is at least
   * half the eye's distance to the target center, and at least half the target radius.
   * These bounds apply when the target center is behind the eye or far to one side of the ray.
   */
  missDistance(origin: Vec3, direction: Vec3): number {
    const toCenter = sub(this.home.center, origin);
    const nearest = dot(toCenter, direction);
    if (this.ortho) return nearest;
    return Math.max(nearest, 0.5 * norm(toCenter), 0.5 * this.home.radius);
  }

  // The anchor of a gesture at a pixel: the surface point under the pixel, or the point at
  // `missDistance` on the pixel's ray.
  private pointUnder(px: Pixel): Vec3 {
    const { origin, direction } = this.pixelRay(px);
    const distance = this.pick(origin, direction);
    return add(origin, scale(direction, Number.isFinite(distance) ? distance : this.missDistance(origin, direction)));
  }

  /** Scale the eye's distance by `factor` about the point under a pixel, which stays under the pointer. */
  zoom(px: Pixel, factor: number): void {
    const point = this.pointUnder(px);
    this.eye = add(point, scale(sub(this.eye, point), factor));
    this.lookat = add(point, scale(sub(this.lookat, point), factor));
    this.onChange();
  }

  /**
   * Rotate the view about `center` by `dx` radians about chamber `z` (turntable) or the
   * screen's up axis, and by `dy` radians about the screen's right axis.
   */
  orbit(dx: number, dy: number, center: Vec3 = this.lookat): void {
    const { right, up } = this.frame();
    const axis1: Vec3 = this.turntable ? [0, 0, 1] : up;
    const axis2 = normalized(rotate(right, axis1, -dx));
    const rot = (v: Vec3) => rotate(rotate(v, axis1, -dx), axis2, -dy);
    this.eye = add(center, rot(sub(this.eye, center)));
    this.lookat = add(center, rot(sub(this.lookat, center)));
    this.up = rot(up);
    this.onChange();
  }

  /** The length (mm) that one pixel covers at a point. */
  pixelSize(p: Vec3): number {
    const depth = this.ortho ? norm(sub(this.lookat, this.eye)) : Math.max(dot(sub(p, this.eye), this.frame().forward), 1e-9);
    return (2 * this.tanHalf * depth) / Math.max(this.height, 1);
  }

  /** Translate the view so that a point at `depth` moves by `(dx, dy)` pixels with the pointer. */
  pan(dx: number, dy: number, depth: number = norm(sub(this.lookat, this.eye))): void {
    const { right, up } = this.frame();
    const s = (2 * this.tanHalf * (this.ortho ? norm(sub(this.lookat, this.eye)) : depth)) / this.height;
    const shift = add(scale(right, -s * dx), scale(up, s * dy));
    this.eye = add(this.eye, shift);
    this.lookat = add(this.lookat, shift);
    this.onChange();
  }

  /** Look at a sphere from the current direction, at the distance that shows the whole sphere. */
  fit(sphere: Sphere = this.home): void {
    const { forward } = this.frame();
    const half = Math.min(this.fov, this.fov * this.aspect) / 2;
    const distance = (1.08 * sphere.radius) / Math.sin((half * Math.PI) / 180);
    this.lookat = [sphere.center[0], sphere.center[1], sphere.center[2]];
    this.eye = sub(this.lookat, scale(forward, distance));
    this.onChange();
  }

  /** Remove the view's roll, so that chamber `z` points up on the screen. */
  level(): void {
    const { forward } = this.frame();
    const z: Vec3 = [0, 0, 1];
    const u = sub(z, scale(forward, dot(z, forward)));
    if (norm(u) > 1.7e-3) this.up = normalized(u);
    this.onChange();
  }

  /** Look along a standard direction or a given one, fitted to the home sphere. */
  orient(view: string | Vec3, up?: Vec3): void {
    const [direction, viewUp] = typeof view === "string" ? STANDARD_VIEWS[view] : [view, up ?? [0, 0, 1]];
    const forward = normalized(direction);
    let u: Vec3 = [viewUp[0], viewUp[1], viewUp[2]];
    if (Math.abs(dot(forward, normalized(u))) > 0.999) u = Math.abs(forward[2]) < 0.9 ? [0, 0, 1] : [0, 1, 0];
    this.up = u;
    const distance = Math.max(norm(sub(this.lookat, this.eye)), 1e-6);
    this.eye = sub(this.lookat, scale(forward, distance));
    this.fit();
  }

  /** The pose as the server's `camera` method takes it. */
  pose(): { eye: Vec3; lookat: Vec3; up: Vec3; ortho: boolean; turntable: boolean; fov: number } {
    return { eye: this.eye, lookat: this.lookat, up: this.frame().up, ortho: this.ortho, turntable: this.turntable, fov: this.fov };
  }

  // ---------------------------------------------------------------- gestures
  //
  // The wheel zooms toward the point under the pointer. A left or middle drag orbits about
  // the selection's center if there is a selection, or otherwise about the point under the
  // pointer at the press. A right drag, Shift + left or middle drag, or Ctrl + middle drag
  // pans, and the grabbed point tracks the pointer. Over empty space, the point under the
  // pointer is the point at `missDistance` on the pointer's ray. A press released within
  // the click slop is a click.

  press(px: Pixel, button: Button, mods: { shift?: boolean; ctrl?: boolean } = {}): void {
    this.pressPos = this.lastPos = [px[0], px[1]];
    this.button = button;
    this.clickCtrl = mods.ctrl ?? false;
    const pan = button === "right" || mods.shift === true || (mods.ctrl === true && button === "middle");
    const point = this.pointUnder(px);
    if (pan) {
      this.grab = point;
      this.mode = "pan_pending";
    } else {
      this.center = this.pivot() ?? point;
      this.mode = "orbit_pending";
    }
  }

  /** Returns whether a press is in progress. */
  move(px: Pixel): boolean {
    if (this.mode === "none") return false;
    if (this.mode === "orbit_pending" || this.mode === "pan_pending") {
      if (Math.hypot(px[0] - this.pressPos[0], px[1] - this.pressPos[1]) < CLICK_SLOP) return true;
      this.mode = this.mode === "orbit_pending" ? "orbit" : "pan";
    }
    const dx = px[0] - this.lastPos[0];
    const dy = px[1] - this.lastPos[1];
    this.lastPos = [px[0], px[1]];
    if (this.mode === "orbit") {
      const s = ORBIT_RATE / Math.max(this.height, 1);
      this.orbit(s * dx, s * dy, this.center);
    } else {
      const { forward } = this.frame();
      this.pan(dx, dy, Math.max(dot(sub(this.grab, this.eye), forward), 1e-6));
    }
    return true;
  }

  /** `now` is the time of the release in seconds. */
  release(px: Pixel, now: number): Release {
    const mode = this.mode;
    this.mode = "none";
    if (mode !== "orbit_pending" && mode !== "pan_pending") return { kind: "drag" };
    const pixel: Pixel = [px[0], px[1]];
    if (this.button === "right") return { kind: "menu", pixel };
    if (this.button !== "left") return { kind: "drag" };
    if (now - this.lastClick < DOUBLE_CLICK) {
      this.lastClick = -Infinity;
      return { kind: "double", pixel, ctrl: this.clickCtrl };
    }
    this.lastClick = now;
    return { kind: "click", pixel, ctrl: this.clickCtrl };
  }

  /** Forget a drag in progress, for when the view loses the pointer. */
  cancel(): void {
    this.mode = "none";
  }

  scroll(px: Pixel, notches: number): void {
    this.zoom(px, ZOOM_STEP ** notches);
  }
}
