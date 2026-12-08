import { describe, expect, it } from "vitest";
import { StepTarget, neighborStep, playStep, sparklinePath, stepAt, stepFraction } from "./steps";

// Steps that are not evenly spaced in time, as a history with a prepulse window has.
const TIMES = [0, 0.5, 1, 3, 4];

describe("the slider", () => {
  it("places a step by its time", () => {
    expect([1, 2, 3, 4, 5].map((k) => stepFraction(TIMES, k))).toEqual([0, 0.125, 0.25, 0.75, 1]);
    // No step is shown at the beam powers, and a step past the end is the last one.
    expect(stepFraction(TIMES, 0)).toBe(0);
    expect(stepFraction(TIMES, 9)).toBe(1);
    expect(stepFraction([], 1)).toBe(0);
    expect(stepFraction([2], 1)).toBe(0);
  });

  it("names the step nearest the pointer, and holds the ends", () => {
    expect([-0.2, 0, 0.1, 0.2, 0.49, 0.51, 0.9, 1, 1.4].map((f) => stepAt(TIMES, f))).toEqual([1, 1, 2, 3, 3, 4, 5, 5, 5]);
    expect(stepAt([], 0.5)).toBe(0);
  });

  it("returns each step from the fraction that the step is drawn at", () => {
    expect([1, 2, 3, 4, 5].map((k) => stepAt(TIMES, stepFraction(TIMES, k)))).toEqual([1, 2, 3, 4, 5]);
  });
});

describe("stepping", () => {
  it("steps by one, holds the ends, and enters the history from the beam powers", () => {
    expect(neighborStep(3, 5, 1)).toBe(4);
    expect(neighborStep(3, 5, -1)).toBe(2);
    expect(neighborStep(5, 5, 1)).toBe(5);
    expect(neighborStep(1, 5, -1)).toBe(1);
    expect(neighborStep(0, 5, 1)).toBe(1);
    expect(neighborStep(0, 5, -1)).toBe(5);
    expect(neighborStep(0, 0, 1)).toBe(0);
  });

  it("adds up presses that come before the session shows the previous one", () => {
    const target = new StepTarget();
    // The screen shows step 32 for all three presses, because no answer has arrived.
    expect([target.next(32, 49, -1), target.next(32, 49, -1), target.next(32, 49, -1)]).toEqual([31, 30, 29]);
    // An earlier request that finishes does not reset a newer target.
    target.settle(31);
    expect(target.next(31, 49, 1)).toBe(30);
    // Once the newest request finishes, a press starts from the step on the screen.
    target.settle(30);
    expect(target.next(30, 49, 1)).toBe(31);
  });

  it("plays to the end, and again from the start only with the loop", () => {
    expect(playStep(0, 5, false)).toBe(1);
    expect(playStep(4, 5, false)).toBe(5);
    expect(playStep(5, 5, false)).toBeNull();
    expect(playStep(5, 5, true)).toBe(1);
    expect(playStep(1, 0, true)).toBeNull();
  });
});

describe("the curve under the slider", () => {
  it("draws the power against time, scaled to its peak and closed along the bottom", () => {
    expect(sparklinePath(TIMES, [0, 1, 2, 4, 0], 100, 10)).toBe("M0,10 L0.00,10.00 L12.50,7.50 L25.00,5.00 L75.00,0.00 L100.00,10.00 L100,10 Z");
  });

  it("is empty without two steps or without power", () => {
    expect(sparklinePath([], [], 100, 10)).toBe("");
    expect(sparklinePath([1], [3], 100, 10)).toBe("");
    expect(sparklinePath(TIMES, [0, 0, 0, 0, 0], 100, 10)).toBe("");
  });
});
