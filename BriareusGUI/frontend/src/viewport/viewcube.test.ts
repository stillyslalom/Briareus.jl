import { describe, expect, it } from "vitest";
import { CadCamera, cross, dot, STANDARD_VIEWS, type Vec3 } from "./camera";
import { CUBE_FACES, cubeDirection, cubeTransform, faceFrame, quarterTurn } from "./ViewCube";

const FRONT = { right: [1, 0, 0] as Vec3, up: [0, 0, 1] as Vec3, forward: [0, 1, 0] as Vec3 };

describe("the view cube", () => {
  it("puts each face on the side that its standard view looks at", () => {
    expect(faceFrame("front")).toEqual({ u: [1, 0, 0], v: [-0, -0, -1], n: [-0, -1, -0] });
    expect(faceFrame("top").n).toEqual([-0, -0, 1]);
    // Every frame is orthonormal, and left-handed as CSS coordinates are (y points down).
    const frames = CUBE_FACES.map(faceFrame);
    expect(frames.every(({ u, v, n }) => Math.abs(dot(cross(u, v), n) + 1) < 1e-12 && Math.abs(dot(u, v)) < 1e-12)).toBe(true);
  });

  it("looks at the edges and the corners of a face", () => {
    const near = (a: Vec3, b: Vec3) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) < 1e-12;
    // the middle of a face is its standard view
    expect(CUBE_FACES.every((face) => near(cubeDirection(face, 0, 0), STANDARD_VIEWS[face][0]))).toBe(true);
    // the front face shows the −y side, with +x to the right and +z up
    const s3 = 1 / Math.sqrt(3);
    expect(near(cubeDirection("front", -1, -1), [s3, s3, -s3])).toBe(true);
    expect(near(cubeDirection("front", 1, 0), [-Math.SQRT1_2, Math.SQRT1_2, 0])).toBe(true);
    // an edge between two faces gives the same view from either face
    expect(near(cubeDirection("front", 0, -1), cubeDirection("top", 0, 1))).toBe(true);
    expect(near(cubeDirection("front", 1, 0), cubeDirection("right", -1, 0))).toBe(true);
  });

  it("turns with the camera", () => {
    // In the front view, chamber x is to the right, chamber z is up, and the −y side faces the viewer.
    expect(cubeTransform(FRONT)).toBe("matrix3d(1,0,0,0,0,0,-1,0,0,-1,0,0,0,0,0,1)");
  });

  it("turns the view by a quarter turn toward each screen direction", () => {
    const near = (a: Vec3, b: Vec3) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) < 1e-12;
    expect(quarterTurn(FRONT, "up")).toEqual({ forward: [-0, -0, -1], up: [0, 1, 0] });
    expect(quarterTurn(FRONT, "down")).toEqual({ forward: [0, 0, 1], up: [-0, -1, -0] });
    expect(near(quarterTurn(FRONT, "left").forward, STANDARD_VIEWS.left[0])).toBe(true);
    expect(near(quarterTurn(FRONT, "right").forward, STANDARD_VIEWS.right[0])).toBe(true);
    // four turns to the right return to the first view
    const camera = new CadCamera();
    camera.orient("front");
    const start = camera.frame();
    for (let k = 0; k < 4; k++) {
      const { forward, up } = quarterTurn(camera.frame(), "right");
      camera.orient(forward, up);
    }
    const end = camera.frame();
    expect(dot(start.forward, end.forward)).toBeCloseTo(1, 12);
    expect(dot(start.up, end.up)).toBeCloseTo(1, 12);
  });

  it("keeps the z axis up in a turntable view", () => {
    const near = (a: Vec3, b: Vec3) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) < 1e-12;
    const camera = new CadCamera();
    camera.orient("iso");
    const iso = camera.frame();
    // a turn to the right is a quarter turn about z at the same elevation
    const side = quarterTurn(iso, "right", true);
    expect(side.up).toEqual([0, 0, 1]);
    expect(side.forward[2]).toBeCloseTo(iso.forward[2], 12);
    expect(near(side.forward, [-iso.forward[1], iso.forward[0], iso.forward[2]])).toBe(true);
    // a turn up looks straight down, with the former heading up on the screen
    const top = quarterTurn(iso, "up", true);
    expect(top.forward).toEqual([-0, -0, -1]);
    expect(near(top.up, [Math.SQRT1_2, Math.SQRT1_2, 0])).toBe(true);
    // from the view straight down, a turn down returns to a level view along that heading
    const level = quarterTurn({ forward: top.forward, up: top.up, right: cross(top.forward, top.up) }, "down", true);
    expect(near(level.forward, top.up)).toBe(true);
    expect(level.up).toEqual([0, 0, 1]);
  });
});
