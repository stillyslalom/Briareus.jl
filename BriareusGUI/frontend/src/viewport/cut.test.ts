import { describe, expect, it } from "vitest";
import type { Layer } from "../session/layers";
import type { Vec3 } from "./camera";
import { cutComponentItems, cutFlags, cutRegionOf, formatOffset, handleShift, isRemoved, NO_CUT, planeHandle, rangeBounds, segmentDistance, type CutRegion } from "./cut";
import { raycast } from "./raycast";

const sector = (azimuth: number, width: number, more: Partial<CutRegion> = {}): CutRegion => ({ ...NO_CUT, kind: "sector", azimuth, width, ...more });
// The point at the azimuth `degrees` about z, at the radius 2 and the height `z`.
const at = (degrees: number, z = 0): Vec3 => [2 * Math.cos((degrees * Math.PI) / 180), 2 * Math.sin((degrees * Math.PI) / 180), z];

describe("the cut region", () => {
  it("removes a sector about the axis", () => {
    const quadrant = sector(225, 90);
    expect([181, 225, 269].every((a) => isRemoved(quadrant, at(a)))).toBe(true);
    expect([179, 271, 45, 0].some((a) => isRemoved(quadrant, at(a)))).toBe(false);
    // the axis itself stays, and so does every point outside the bounds along the axis
    expect(isRemoved(quadrant, [0, 0, 3])).toBe(false);
    const bounded = sector(225, 90, { low: -1, high: 1 });
    expect(isRemoved(bounded, at(225, 0.5))).toBe(true);
    expect(isRemoved(bounded, at(225, 2)) || isRemoved(bounded, at(225, -2))).toBe(false);
  });

  it("measures the azimuth across the wrap at 360°", () => {
    const narrow = sector(350, 40);
    expect([331, 359, 0, 9].every((a) => isRemoved(narrow, at(a)))).toBe(true);
    expect([329, 11, 180].some((a) => isRemoved(narrow, at(a)))).toBe(false);
    const wide = sector(0, 270);
    expect([-134, 0, 134].every((a) => isRemoved(wide, at(a)))).toBe(true);
    expect([136, 180, 224].some((a) => isRemoved(wide, at(a)))).toBe(false);
  });

  it("measures the azimuth in the basis of the axis", () => {
    // about x, the azimuth runs from +y toward +z
    const aboutX = sector(90, 90, { axis: [1, 0, 0], from: [0, 1, 0], toward: [0, 0, 1] });
    expect(isRemoved(aboutX, [5, 0, 1])).toBe(true);
    expect(isRemoved(aboutX, [5, 1, 0]) || isRemoved(aboutX, [5, 0, -1])).toBe(false);
  });

  it("removes the side of a plane that the normal points to", () => {
    const plane: CutRegion = { ...NO_CUT, kind: "plane", normal: [0, 0, 1], offset: 0.5 };
    expect(isRemoved(plane, [3, -2, 0.6])).toBe(true);
    expect(isRemoved(plane, [3, -2, 0.4]) || isRemoved(plane, [0, 0, 0.5])).toBe(false);
    expect(isRemoved(NO_CUT, [1, 1, 1])).toBe(false);
  });

  it("reads a cut layer", () => {
    const fields: Layer["fields"] = {};
    const values = { kind: "sector", axis: [0, 0, 1], from: [1, 0, 0], toward: [0, 1, 0], azimuth: 225, width: 90, range: [null, 2.5], normal: [1, 0, 0], offset: 0 };
    for (const [key, v] of Object.entries(values)) fields[key] = { kind: "value", value: v };
    const layer = { name: "cut", revision: 1, fields } as Layer;
    expect(cutRegionOf(layer)).toEqual({ ...NO_CUT, kind: "sector", azimuth: 225, width: 90, high: 2.5 });
    fields.kind = { kind: "value", value: "none" };
    expect(cutRegionOf(layer)).toBe(NO_CUT);
    expect(cutRegionOf(undefined)).toBe(NO_CUT);
  });

  it("places and drags the handle of a section plane", () => {
    const plane: CutRegion = { ...NO_CUT, kind: "plane", normal: [0, 0, 1], offset: 1.5 };
    // the base is the plane's point nearest to the center, and the arrow follows the normal
    expect(planeHandle(plane, [2, -1, 0.5], 3)).toEqual({ base: [2, -1, 1.5], tip: [2, -1, 4.5] });
    expect(planeHandle(sector(0, 90), [0, 0, 0], 3)).toBeNull();
    // an arrow of 3 mm drawn over 60 pixels: 20 pixels along it move the plane by 1 mm
    expect(handleShift([100, 200], [100, 140], 3, [0, -20])).toBeCloseTo(1, 12);
    expect(handleShift([100, 200], [100, 140], 3, [35, 0])).toBeCloseTo(0, 12);
    expect(handleShift([100, 200], [148, 164], 3, [-8, 6])).toBeCloseTo(-0.5, 12);
    // an arrow that points at the viewer cannot be dragged
    expect(handleShift([100, 200], [102, 201], 3, [50, 50])).toBe(0);
    expect(segmentDistance([5, 3], [0, 0], [10, 0])).toBeCloseTo(3, 12);
    expect(segmentDistance([-4, 3], [0, 0], [10, 0])).toBeCloseTo(5, 12);
    expect(segmentDistance([1, 1], [2, 2], [2, 2])).toBeCloseTo(Math.SQRT2, 12);
  });

  it("reads the texts of the cut dialogs", () => {
    expect(rangeBounds("-1, 2.5")).toEqual(["-1", "2.5"]);
    expect(rangeBounds(", 3")).toEqual(["", "3"]);
    expect(rangeBounds("-2")).toEqual(["-2", ""]);
    expect(rangeBounds("")).toEqual(["", ""]);
    expect([formatOffset(0), formatOffset(-0.25), formatOffset(1.234567)]).toEqual(["0", "-0.25", "1.2346"]);
  });

  it("marks the positions of the cut components", () => {
    // four triangles of the target triangles 1, 2, none, and 3, whose components are 1, 2, and 2
    const flags = cutFlags([1, 2, 0, 3], 3, [1, 2, 2], [0, 1]);
    expect(Array.from(flags)).toEqual([0, 0, 0, 1, 1, 1, 0, 0, 0, 1, 1, 1]);
    expect(Array.from(cutFlags([1, 2], 2, undefined, undefined))).toEqual([0, 0, 0, 0]);
  });

  it("lets a ray pass through a removed triangle", () => {
    const positions = new Float32Array([0, 0, 1, 1, 0, 1, 0, 1, 1, 0, 0, 2, 1, 0, 2, 0, 1, 2]);
    const origin: Vec3 = [0.25, 0.25, 0];
    const direction: Vec3 = [0, 0, 1];
    expect(raycast(origin, direction, positions)).toBeCloseTo(1, 12);
    const plane: CutRegion = { ...NO_CUT, kind: "plane", normal: [0, 0, -1], offset: -1.5 };
    const kept = (_position: number, distance: number) => !isRemoved(plane, [0.25, 0.25, distance]);
    expect(raycast(origin, direction, positions, undefined, kept)).toBeCloseTo(2, 12);
    expect(raycast(origin, direction, positions, undefined, (position) => position !== 0 && position !== 3)).toBe(Infinity);
  });
});

describe("the cut components submenu", () => {
  it("lists every component with its state, and a line switches that state", () => {
    const calls: [string, boolean][] = [];
    const items = cutComponentItems(["hohlraum_wall", "shield"], ["Wall"], ["hohlraum_wall"], (name, on) => calls.push([name, on]));
    expect(items.map((item) => [item?.text, item?.checked])).toEqual([
      ["Wall", true],
      ["shield", false],
    ]);
    items.forEach((item) => item?.run?.());
    expect(calls).toEqual([
      ["hohlraum_wall", false],
      ["shield", true],
    ]);
  });
});
