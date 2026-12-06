import { describe, expect, it } from "vitest";
import { colormapColor, limitText, scaleFraction } from "./colormaps";

describe("the color scale", () => {
  it("places a value along a linear and a logarithmic scale", () => {
    expect(scaleFraction(2.5, 0, 10, false)).toBeCloseTo(0.25, 12);
    expect(scaleFraction(1e13, 1e12, 1e14, true)).toBeCloseTo(0.5, 12);
    expect(scaleFraction(1e12, 1e12, 1e14, true)).toBeCloseTo(0, 12);
    expect(scaleFraction(1e14, 1e12, 1e14, true)).toBeCloseTo(1, 12);
    // a value at or below zero has no logarithm and takes the low end
    expect([scaleFraction(0, 1e12, 1e14, true), scaleFraction(-3, 1e12, 1e14, true)]).toEqual([0, 0]);
  });

  it("clamps a fraction outside the scale to its ends", () => {
    const below = new Float32Array(3);
    const low = new Float32Array(3);
    colormapColor("inferno", scaleFraction(1, 1e12, 1e14, true), below, 0);
    colormapColor("inferno", 0, low, 0);
    expect(Array.from(below)).toEqual(Array.from(low));
  });

  it("writes a limit as editable text", () => {
    expect([0, 1, -0.25, 8.5e14, 1234567.89, 0.00012345678, 99999.4].map(limitText)).toEqual(["0", "1", "-0.25", "8.5e14", "1.23457e6", "1.23457e-4", "99999.4"]);
  });
});
