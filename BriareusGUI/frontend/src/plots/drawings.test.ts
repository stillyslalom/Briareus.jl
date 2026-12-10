import { describe, expect, it } from "vitest";
import { corridorLayout, parseDrawing, portLayout, sliceLayout, tierColor, type CorridorDrawing, type PortMark, type SliceDrawing } from "./drawings";

const slice: SliceDrawing = {
  window: [-2, 2, -2, 2],
  nominal: [0, 0, 0.5],
  worst: [0.5, -0.5, 1],
  hardware: [-2, 1, 2, 1, 1, -2, 1, 2],
  caliper: [0, 0.5, 0, 1],
  distance_text: "0.500 mm",
  bar: 1,
  bar_text: "1 mm",
  caption: "B1 / shield",
};

describe("sliceLayout", () => {
  it("puts p to the right and q upward at one scale", () => {
    const layout = sliceLayout(slice, 400);
    expect(layout.nominal).toEqual({ x: 150, y: 150, width: 100, height: 100 });
    expect(layout.worst).toEqual({ x: 150, y: 150, width: 200, height: 200 });
    expect(layout.caliper).toEqual({ x1: 200, y1: 150, x2: 200, y2: 100 });
    expect(layout.hardware).toBe("M0 100L400 100M300 400L300 0");
  });

  it("places the texts that the server formatted", () => {
    const layout = sliceLayout(slice, 400);
    expect(layout.distance).toEqual({ x: 206, y: 119, text: "0.500 mm" });
    expect(layout.bar).toEqual({ x1: 4, x2: 104, y: 392, label: { x: 4, y: 386, text: "1 mm" } });
  });
});

describe("corridorLayout", () => {
  const plane: CorridorDrawing = { surface: "plane", nu: 3, nv: 2, fills: "115" + "555", legend: [], notes: ["±5 mm about the point"] };

  it("merges the samples of one class along a row of a plane", () => {
    const layout = corridorLayout(plane, 300, 318);
    expect(layout.width).toBe(300);
    // the first row is at the bottom: two samples of class 1, then one of class 5
    expect(layout.classes[0]).toBe("M0 200h200v100h-200Z");
    expect(layout.classes[4]).toBe("M200 200h100v100h-100Z" + "M0 100h300v100h-300Z");
    expect(layout.classes[1]).toBe("");
    expect(layout.frame).toEqual({ x: 0.5, y: 0.5, width: 299, height: 299 });
    expect(layout.notes).toEqual([{ x: 2, y: 312, text: "±5 mm about the point" }]);
  });

  it("draws a sphere as two hemispheres with one ring of polygons per polar step", () => {
    // two polar steps and four azimuth steps: the upper step is class 1, and the lower is class 2
    const sphere: CorridorDrawing = { surface: "sphere", nu: 2, nv: 4, fills: "12121212", legend: [], notes: ["θ < 90°", "θ > 90°"] };
    const layout = corridorLayout(sphere, 412, 218);
    expect(layout.width).toBe(412);
    expect(layout.rings).toHaveLength(6);
    expect(layout.spokes).toEqual([
      [100, 100, 198, 100],
      [312, 100, 410, 100],
    ]);
    // each hemisphere contains only the polar step on its side, as a single run around the disk
    expect(layout.classes[0].match(/M/g)).toHaveLength(1);
    expect(layout.classes[1].match(/M/g)).toHaveLength(1);
    expect(layout.classes[0].startsWith("M198 100L")).toBe(true);
    expect(layout.classes[1].startsWith("M410 100L")).toBe(true);
    expect(layout.notes.map((note) => note.text)).toEqual(["θ < 90°", "θ > 90°"]);
  });

  it("draws nothing in a pane too small for a map", () => {
    expect(corridorLayout(plane, 300, 10).classes.every((path) => path === "")).toBe(true);
  });
});

describe("portLayout", () => {
  const mark = (over: Partial<PortMark>): PortMark => ({ name: "Q11", x: 0, y: 0, upper: true, tier: "green", beam: "none", picked: false, badge: "", text: "", ...over });

  it("places the upper hemisphere at the left and the lower one at the right", () => {
    const layout = portLayout([mark({ x: 1, y: 0 }), mark({ upper: false, x: 0, y: 1 })], 816, 418);
    expect(layout.r).toBe(9);
    expect(layout.spots[0]).toMatchObject({ x: 392, y: 200 });
    expect(layout.spots[1]).toMatchObject({ x: 616, y: 8 });
    expect(layout.notes.map((note) => note.text)).toEqual(["Upper hemisphere", "Lower hemisphere, from above"]);
  });

  it("shows the tier of single beams as an inner dot only when it differs", () => {
    const layout = portLayout([mark({ tier: "amber", beam: "red" }), mark({ tier: "amber", beam: "amber" }), mark({})], 400, 300);
    expect(layout.spots.map((spot) => spot.inner)).toEqual([tierColor("red"), null, null]);
    expect(layout.spots[0].fill).toBe(tierColor("amber"));
    expect(tierColor("none")).toBe("#BBBBBB");
  });
});

describe("parseDrawing", () => {
  it("returns null without a drawing and for text that is not JSON", () => {
    expect(parseDrawing(undefined)).toBeNull();
    expect(parseDrawing("")).toBeNull();
    expect(parseDrawing("{")).toBeNull();
    expect(parseDrawing<{ a: number }>('{"a":1}')).toEqual({ a: 1 });
  });
});
