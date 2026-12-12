import { describe, expect, it } from "vitest";
import type { Layer, Triangles } from "../session/layers";
import { add, CadCamera, DOUBLE_CLICK, dot, norm, scale, sub, tweenPose, type Pixel, type Pose, type Vec3 } from "./camera";
import { anchorMeshes, raycast, raycastMeshes } from "./raycast";

const close = (a: number, b: number, tolerance = 1e-9) => Math.abs(a - b) <= tolerance * Math.max(1, Math.abs(a), Math.abs(b));
const closePixel = (a: Pixel, b: Pixel, tolerance = 1e-6) => Math.hypot(a[0] - b[0], a[1] - b[1]) < tolerance;

// The distance along a ray to the sphere of radius `r` about the origin, or `Infinity`.
function sphereHit(r: number) {
  return (o: Vec3, d: Vec3) => {
    const b = dot(o, d);
    const disc = b * b - (dot(o, o) - r * r);
    return disc < 0 ? Infinity : -b - Math.sqrt(disc);
  };
}

function camera(ortho = false): CadCamera {
  const c = new CadCamera();
  c.width = 900;
  c.height = 600;
  c.ortho = ortho;
  c.home = c.bounds = { center: [0.2, -0.1, 0.4], radius: 3 };
  c.orient("iso");
  return c;
}

describe("the camera's projection", () => {
  it.each([false, true])("sends the center pixel along the view direction (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const { direction } = c.pixelRay([450, 300]);
    expect(norm(sub(direction, c.frame().forward))).toBeLessThan(1e-12);
  });

  it.each([false, true])("projects a point on a pixel's ray back to the pixel (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const pixels: Pixel[] = [[0, 0], [123.5, 77.25], [450, 300], [899, 599]];
    const ok = pixels.every((px) => {
      const { origin, direction } = c.pixelRay(px);
      return closePixel(c.project(add(origin, scale(direction, 37.5))), px);
    });
    expect(ok).toBe(true);
  });

  it("counts pixels from the top left corner", () => {
    const c = camera();
    const { up, right } = c.frame();
    const top = c.project(add(c.lookat, up));
    const side = c.project(add(c.lookat, right));
    expect(top[1]).toBeLessThan(300);
    expect(side[0]).toBeGreaterThan(450);
  });

  it("fits a sphere at the distance where the view cone touches it", () => {
    const c = camera();
    c.fit({ center: [1, 2, 3], radius: 5 });
    const half = (Math.min(c.fov, c.fov * c.aspect) / 2) * (Math.PI / 180);
    expect(close(norm(sub(c.eye, c.lookat)), (1.08 * 5) / Math.sin(half))).toBe(true);
    expect(c.lookat).toEqual([1, 2, 3]);
  });

  it("encloses the bounding sphere between tight clip planes", () => {
    const c = camera();
    const { near, far } = c.clipPlanes(true);
    const depth = dot(sub(c.bounds.center, c.eye), c.frame().forward);
    expect(near).toBeGreaterThan(0);
    expect(near).toBeLessThanOrEqual(depth - c.bounds.radius);
    expect(far).toBeGreaterThanOrEqual(depth + c.bounds.radius);
  });

  it("keeps generous clip planes around a close view of a small target", () => {
    const c = camera();
    c.bounds = { center: [0, 0, 0], radius: 5000 };
    const { near, far } = c.clipPlanes(false);
    expect(near).toBeLessThanOrEqual(1e-4 * norm(sub(c.lookat, c.eye)) + 1e-3);
    expect(far).toBeGreaterThanOrEqual(50_000);
  });

  it("passes the bounding sphere's farthest point through a single-precision far plane", () => {
    // The eye looks at the chamber center from the distance `d`, or away from it from 60 mm.
    const distances = [0.1, 1, 15, 20, 100, 1e3, 1e4, 1e5, 3e6];
    const poses: [Vec3, Vec3][] = [...distances.map((d): [Vec3, Vec3] => [[0, -d, 0], [0, 0, 0]]), [[0, -60, 0], [0, -75, 0]]];
    const c = new CadCamera();
    const ok = [5, 2000, 5000].flatMap((radius) =>
      poses.map(([eye, lookat]) => {
        c.eye = eye;
        c.lookat = lookat;
        c.bounds = { center: [0, 0, 0], radius };
        const { near, far } = c.clipPlanes(false);
        const farthest = dot(sub(c.bounds.center, c.eye), c.frame().forward) + radius;
        // The clip test passes a point at the depth d while a·d − b ≤ d, with the matrix
        // entries a and b in single precision. The product a·d is rounded by up to 2⁻²⁴ d.
        const a = Math.fround((far + near) / (far - near));
        const b = Math.fround((2 * far * near) / (far - near));
        return near > 0 && far >= farthest && farthest * (a - 1 + 2 ** -24) < b;
      }),
    );
    expect(ok.every(Boolean)).toBe(true);
  });
});

describe("the camera's gestures", () => {
  it.each([false, true])("keeps the point under the pointer while zooming (ortho %s)", (ortho) => {
    const c = camera(ortho);
    c.pick = sphereHit(1.5);
    const px: Pixel = [520, 260];
    const { origin, direction } = c.pixelRay(px);
    const point = add(origin, scale(direction, c.pick(origin, direction)));
    c.scroll(px, 3);
    expect(closePixel(c.project(point), px)).toBe(true);
  });

  it("orbits about the press point at a constant distance and keeps z up", () => {
    const c = camera();
    c.pick = sphereHit(1.5);
    const px: Pixel = [450, 300];
    const { origin, direction } = c.pixelRay(px);
    const center = add(origin, scale(direction, c.pick(origin, direction)));
    const before = norm(sub(c.eye, center));
    c.press(px, "left");
    c.move([520, 340]);
    c.move([610, 250]);
    expect(c.release([610, 250], 10).kind).toBe("drag");
    expect(close(norm(sub(c.eye, center)), before)).toBe(true);
    expect(Math.abs(c.frame().right[2])).toBeLessThan(1e-9);
    expect(c.frame().up[2]).toBeGreaterThan(0);
  });

  it("orbits about the selection's center when there is one", () => {
    const c = camera();
    const pivot: Vec3 = [0.5, 0.5, 0];
    c.pivot = () => pivot;
    const before = norm(sub(c.eye, pivot));
    c.press([100, 100], "middle");
    c.move([300, 180]);
    expect(close(norm(sub(c.eye, pivot)), before)).toBe(true);
  });

  it.each([false, true])("orbits over empty space about the ray's point nearest to the target center (ortho %s)", (ortho) => {
    const c = camera(ortho);
    // Pans and zooms over empty space move the look-at point away from the target.
    c.pan(260, -120);
    c.zoom([80, 90], 0.4);
    const px: Pixel = [700, 150];
    const { origin, direction } = c.pixelRay(px);
    const pivot = add(origin, scale(direction, dot(sub(c.home.center, origin), direction)));
    expect(norm(sub(c.lookat, pivot))).toBeGreaterThan(0.5);
    const before = norm(sub(c.eye, pivot));
    c.press(px, "middle");
    c.move([760, 210]);
    c.move([640, 330]);
    expect(close(norm(sub(c.eye, pivot)), before)).toBe(true);
    // The orbit center is the one point that stays at its pixel.
    expect(closePixel(c.project(pivot), px)).toBe(true);
    expect(closePixel(c.project(c.lookat), c.project(pivot), 1)).toBe(false);
  });

  it.each([false, true])("zooms over empty space about the ray's point nearest to the target center (ortho %s)", (ortho) => {
    const c = camera(ortho);
    const px: Pixel = [640, 180];
    const { origin, direction } = c.pixelRay(px);
    const anchor = add(origin, scale(direction, c.missDistance(origin, direction)));
    expect(Math.abs(dot(sub(anchor, c.home.center), direction))).toBeLessThan(1e-9);
    const before = norm(sub(c.eye, anchor));
    c.scroll(px, 2);
    expect(closePixel(c.project(anchor), px)).toBe(true);
    if (!ortho) expect(close(norm(sub(c.eye, anchor)), 0.85 ** 2 * before)).toBe(true);
  });

  it("keeps the anchor over empty space in front of the eye", () => {
    const c = camera();
    const center = c.home.center;
    // The eye is beyond the target and looks away from it.
    c.eye = add(center, [0, 10, 0]);
    c.lookat = add(center, [0, 30, 0]);
    const ray = c.pixelRay([450, 300]);
    expect(dot(sub(center, ray.origin), ray.direction)).toBeLessThan(0);
    expect(c.missDistance(ray.origin, ray.direction)).toBeCloseTo(5, 12);
    c.zoom([450, 300], 0.5);
    expect(norm(sub(c.eye, add(center, [0, 12.5, 0])))).toBeLessThan(1e-9);
    // An eye at the target center anchors at half the target radius.
    c.eye = center;
    c.lookat = add(center, [0, 1, 0]);
    const ahead = c.pixelRay([450, 300]);
    expect(c.missDistance(ahead.origin, ahead.direction)).toBeCloseTo(0.5 * c.home.radius, 12);
  });

  it("orbits about a point on a part excluded from the calculations", () => {
    const c = camera();
    // The excluded part is a large triangle in the plane z = 1, between the eye and the target center.
    const part: Triangles = { kind: "triangles", positions: new Float32Array([-50, -50, 1, 50, -50, 1, 0, 80, 1]), normals: new Float32Array(), faces: new Int32Array(), colors: new Float32Array() };
    const ghost = { name: "ghost", revision: 1, fields: { triangles: part } } as Layer;
    c.pick = (o, d) => raycastMeshes(o, d, anchorMeshes(undefined, ghost));
    const px: Pixel = [450, 300];
    const { origin, direction } = c.pixelRay(px);
    const pivot = add(origin, scale(direction, c.pick(origin, direction)));
    expect(pivot[2]).toBeCloseTo(1, 12);
    expect(norm(sub(pivot, c.home.center))).toBeGreaterThan(1);
    const before = norm(sub(c.eye, pivot));
    c.press(px, "middle");
    c.move([520, 340]);
    c.move([610, 250]);
    expect(close(norm(sub(c.eye, pivot)), before)).toBe(true);
    expect(closePixel(c.project(pivot), px)).toBe(true);
  });

  it.each([false, true])("pans so that the grabbed point follows the pointer (ortho %s)", (ortho) => {
    const c = camera(ortho);
    c.pick = sphereHit(1.5);
    const px: Pixel = [430, 310];
    const { origin, direction } = c.pixelRay(px);
    const grabbed = add(origin, scale(direction, c.pick(origin, direction)));
    c.press(px, "right");
    c.move([500, 250]);
    expect(closePixel(c.project(grabbed), [500, 250], 1e-6)).toBe(true);
    c.cancel();
    c.press([500, 250], "left", { shift: true });
    c.move([400, 400]);
    expect(closePixel(c.project(grabbed), [400, 400], 1e-6)).toBe(true);
  });

  it("reports a click within the slop and a double click within the interval", () => {
    const c = camera();
    c.press([200, 200], "left", { ctrl: true });
    c.move([202, 201]);
    expect(c.release([202, 201], 1)).toEqual({ kind: "click", pixel: [202, 201], ctrl: true });
    c.press([202, 201], "left");
    expect(c.release([202, 201], 1 + DOUBLE_CLICK / 2).kind).toBe("double");
    c.press([202, 201], "left");
    expect(c.release([202, 201], 1 + DOUBLE_CLICK).kind).toBe("click");
    // the right button opens the menu unless it dragged, and the middle button never clicks
    c.press([202, 201], "right");
    expect(c.release([203, 201], 20)).toEqual({ kind: "menu", pixel: [203, 201] });
    c.press([202, 201], "right");
    c.move([260, 240]);
    expect(c.release([260, 240], 30).kind).toBe("drag");
    c.press([202, 201], "middle");
    expect(c.release([202, 201], 40).kind).toBe("drag");
  });

  it("turns from one pose to another along an arc about the look-at point", () => {
    const a: Pose = { eye: [0, -10, 0], lookat: [0, 0, 0], up: [0, 0, 1] };
    const b: Pose = { eye: [20, 0, 2], lookat: [0, 0, 2], up: [0, 0, 1] };
    expect(tweenPose(a, b, 0)).toBe(a);
    expect(tweenPose(a, b, 1)).toBe(b);
    const half = tweenPose(a, b, 0.5);
    expect(half.lookat).toEqual([0, 0, 1]);
    expect(norm(sub(half.eye, half.lookat))).toBeCloseTo(15, 12);
    const direction = scale(sub(half.eye, half.lookat), 1 / 15);
    expect(direction[0]).toBeCloseTo(Math.SQRT1_2, 12);
    expect(direction[1]).toBeCloseTo(-Math.SQRT1_2, 12);
    // opposite views turn about the up vector, at a constant distance
    const back: Pose = { eye: [0, 10, 0], lookat: [0, 0, 0], up: [0, 0, 1] };
    const quarter = tweenPose(a, back, 0.5);
    expect(norm(quarter.eye)).toBeCloseTo(10, 12);
    expect(Math.abs(quarter.eye[0])).toBeCloseTo(10, 12);
    expect(quarter.eye[2]).toBeCloseTo(0, 12);
  });

  it("levels the view without moving the eye", () => {
    const c = camera();
    c.turntable = false;
    c.orbit(0.4, 0.3);
    c.up = add(c.frame().up, scale(c.frame().right, 0.5));
    const eye = c.eye;
    c.level();
    expect(c.eye).toEqual(eye);
    expect(Math.abs(c.frame().right[2])).toBeLessThan(1e-9);
  });
});

describe("the ray cast", () => {
  // A unit square in the plane z = 2, as two triangles.
  const positions = new Float32Array([0, 0, 2, 1, 0, 2, 1, 1, 2, 0, 0, 2, 1, 1, 2, 0, 1, 2]);

  it("returns the distance to the first triangle from either side", () => {
    expect(raycast([0.25, 0.5, 0], [0, 0, 1], positions)).toBeCloseTo(2, 12);
    expect(raycast([0.75, 0.25, 5], [0, 0, -1], positions)).toBeCloseTo(3, 12);
  });

  it("misses outside the triangles and behind the origin", () => {
    expect(raycast([1.5, 0.5, 0], [0, 0, 1], positions)).toBe(Infinity);
    expect(raycast([0.5, 0.5, 3], [0, 0, 1], positions)).toBe(Infinity);
  });

  it("reads indexed triangles", () => {
    const corners = new Float32Array([0, 0, 2, 1, 0, 2, 1, 1, 2, 0, 1, 2]);
    const faces = new Int32Array([0, 1, 2, 0, 2, 3]);
    expect(raycast([0.25, 0.75, 0], [0, 0, 1], corners, faces)).toBeCloseTo(2, 12);
  });

  it("anchors on the body and on the parts excluded from the calculations", () => {
    // A unit square at the height `z`, with its corner at `x`.
    const square = (x: number, z: number): Triangles => ({
      kind: "triangles",
      positions: new Float32Array([x, 0, z, x + 1, 0, z, x + 1, 1, z, x, 1, z]),
      normals: new Float32Array(),
      faces: new Int32Array([0, 1, 2, 0, 2, 3]),
      colors: new Float32Array(),
    });
    const body = { name: "body", revision: 1, fields: { opaque: square(0, 2), translucent: square(5, 3) } } as Layer;
    // One excluded part is beside the body, and one is in front of the body's opaque square.
    const ghost = { name: "ghost", revision: 1, fields: { triangles: square(3, 1) } } as Layer;
    const front = { name: "ghost", revision: 1, fields: { triangles: square(0, 1.5) } } as Layer;
    const up: Vec3 = [0, 0, 1];
    const meshes = anchorMeshes(body, ghost);
    expect(raycastMeshes([0.5, 0.5, 0], up, meshes)).toBeCloseTo(2, 12);
    expect(raycastMeshes([5.5, 0.5, 0], up, meshes)).toBeCloseTo(3, 12);
    expect(raycastMeshes([3.5, 0.5, 0], up, meshes)).toBeCloseTo(1, 12);
    expect(raycastMeshes([3.5, 0.5, 0], up, anchorMeshes(body, undefined))).toBe(Infinity);
    expect(raycastMeshes([0.5, 0.5, 0], up, anchorMeshes(body, front))).toBeCloseTo(1.5, 12);
    expect(raycastMeshes([9, 9, 0], up, meshes)).toBe(Infinity);
    // The cut's test applies to the body, and an excluded part is never cut.
    const removed = anchorMeshes(body, ghost, () => () => false);
    expect(raycastMeshes([0.5, 0.5, 0], up, removed)).toBe(Infinity);
    expect(raycastMeshes([3.5, 0.5, 0], up, removed)).toBeCloseTo(1, 12);
  });
});
