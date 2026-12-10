import { describe, expect, it } from "vitest";
import { toolsThatFit } from "./Hud";

describe("toolsThatFit", () => {
  const widths = [30, 90, 80, 90, 110, 160, 60];
  const drop = [6, 1, 2, 0, 3, 4, 5];

  it("returns true for every tool when all tools fit", () => {
    expect(toolsThatFit(widths, drop, 700, 24, 2).every((on) => on)).toBe(true);
  });

  it("hides tools in drop order and counts the overflow button width", () => {
    // All tools need 632 px with gaps. Without Save image and with the overflow button, the bar needs 596 px.
    expect(toolsThatFit(widths, drop, 600, 24, 2)).toEqual([true, true, true, true, true, true, false]);
    expect(toolsThatFit(widths, drop, 500, 24, 2)).toEqual([true, false, false, true, true, true, false]);
    expect(toolsThatFit(widths, drop, 300, 24, 2)).toEqual([false, false, false, false, true, true, false]);
  });

  it("hides every tool on a bar too narrow for any tool", () => {
    expect(toolsThatFit(widths, drop, 40, 24, 2).some((on) => on)).toBe(false);
  });
});
