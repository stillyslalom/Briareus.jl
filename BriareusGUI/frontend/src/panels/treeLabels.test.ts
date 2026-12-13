import { describe, expect, it } from "vitest";
import { sharedPrefix, shownLabels } from "./treeLabels";

const row = (id: string, depth: number, kind: string, label: string) => ({ id, depth, kind, label });

describe("shortened part labels", () => {
  it("shortens a prefix that ends at a separator and leaves at least three characters", () => {
    expect(sharedPrefix(["5550001234-XY_1", "5550001234-XY_2", "5550001234-XY_10"])).toBe("5550001234-");
    expect(sharedPrefix(["drawing 42 wall", "drawing 42 cap"])).toBe("drawing 42 ");
  });

  it("leaves short, unshared, and single names", () => {
    expect(sharedPrefix(["can_1", "can_2"])).toBe("");
    expect(sharedPrefix(["wall", "capsule"])).toBe("");
    expect(sharedPrefix(["5550001234-XY_1"])).toBe("");
    expect(sharedPrefix(["assembly1", "assembly2"])).toBe("");
  });

  it("shortens only the parts directly under an assembly", () => {
    const rows = [
      row("target", 0, "target", "Target"),
      row("assembly:A", 1, "assembly", "A"),
      row("part:5550001234-XY_1", 2, "part", "5550001234-XY_1"),
      row("component:5550001234-XY_1.a", 3, "component", "5550001234-XY_1.a"),
      row("part:5550001234-XY_2", 2, "part", "5550001234-XY_2"),
      row("part:5550001234-XY_3", 1, "part", "5550001234-XY_3"),
    ];
    const shown = shownLabels(rows);
    expect([...shown.entries()]).toEqual([
      ["part:5550001234-XY_1", "…XY_1"],
      ["part:5550001234-XY_2", "…XY_2"],
    ]);
  });
});
