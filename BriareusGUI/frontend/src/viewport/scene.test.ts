import type * as THREE from "three";
import { describe, expect, it } from "vitest";
import { SCENE_LAYERS } from "../protocol";
import type { Triangles } from "../session/layers";
import { drawOrder, matchesPixels, meshOf } from "./scene";

// One triangle, with the given colors.
const triangle = (colors: number[]): Triangles => ({
  kind: "triangles",
  positions: new Float32Array([0, 0, 0, 1, 0, 0, 0, 1, 0]),
  normals: new Float32Array([0, 0, 1, 0, 0, 1, 0, 0, 1]),
  faces: new Int32Array(),
  colors: new Float32Array(colors),
});

const depth = (mesh: THREE.Mesh | null) => {
  const { transparent, depthTest, depthWrite } = mesh!.material as THREE.Material;
  return { transparent, depthTest, depthWrite };
};

describe("the draw order of the scene", () => {
  it("gives every layer a separate place, with all surfaces before the lines", () => {
    const surfaces = SCENE_LAYERS.map((name) => drawOrder(name, true));
    const lines = SCENE_LAYERS.map((name) => drawOrder(name, false));
    expect(new Set([...surfaces, ...lines]).size).toBe(2 * SCENE_LAYERS.length);
    expect(Math.max(...surfaces)).toBeLessThan(Math.min(...lines));
    // The excluded parts are drawn first, and the beam volumes are drawn over the parts.
    const order = (["ghost", "body", "highlight", "sight", "unconverted", "beams"] as const).map((name) => drawOrder(name, true));
    expect(order).toEqual([...order].sort((a, b) => a - b));
  });

  it("writes depth for an opaque mesh and tests depth for every mesh", () => {
    const opaque = { transparent: false, depthTest: true, depthWrite: true };
    const translucent = { transparent: true, depthTest: true, depthWrite: false };
    expect(depth(meshOf(triangle([0.5, 0.5, 0.5, 1])))).toEqual(opaque);
    expect(depth(meshOf(triangle([0.6, 0.6, 0.65, 0.18])))).toEqual(translucent);
    // One translucent position makes a mesh with a color per position translucent.
    expect(depth(meshOf(triangle([1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 0.22])))).toEqual(translucent);
    expect(depth(meshOf(triangle([1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1])))).toEqual(opaque);
    // The body states the translucency of its meshes.
    expect(depth(meshOf(triangle([]), new Float32Array([1, 0, 0, 0.5, 0, 1, 0, 0.5, 0, 0, 1, 0.5]), false))).toEqual(opaque);
    expect(depth(meshOf(triangle([]), new Float32Array([1, 0, 0, 1]), true))).toEqual(translucent);
    expect(meshOf({ ...triangle([]), positions: new Float32Array() })).toBeNull();
  });

  it("colors a diagnostic image with one value per pixel of two triangles", () => {
    // The server sends six positions per pixel, which are 18 coordinates.
    expect(matchesPixels(1, 18)).toBe(true);
    expect(matchesPixels(90, 90 * 18)).toBe(true);
    expect(matchesPixels(2, 18)).toBe(false);
    expect(matchesPixels(0, 0)).toBe(false);
  });
});
