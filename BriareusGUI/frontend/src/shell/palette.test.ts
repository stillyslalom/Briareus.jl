import { describe, expect, it } from "vitest";
import { groupSights, matchScore, menuEntries, rankEntries, sightEntries, treeEntries, type PaletteEntry } from "./palette";

const entry = (text: string, where = ""): PaletteEntry => ({ text, where, run: () => undefined });
const texts = (entries: readonly PaletteEntry[]) => entries.map((e) => e.text);

describe("the palette's entries", () => {
  it("lists each enabled menu line with its menu path", () => {
    const done: string[] = [];
    const entries = menuEntries([
      {
        title: "File",
        items: [
          { text: "Open session…", run: () => done.push("open") },
          null,
          { text: "Export results…", enabled: false, run: () => done.push("export") },
          { text: "New target", items: [{ text: "NIF", items: [{ text: "Hohlraum with capsule", run: () => done.push("hohlraum") }] }] },
        ],
      },
    ]);
    expect(entries.map((e) => [e.text, e.where])).toEqual([
      ["Open session…", "File"],
      ["Hohlraum with capsule", "File ▸ New target ▸ NIF"],
    ]);
    entries[1].run();
    expect(done).toEqual(["hohlraum"]);
  });

  it("selects a tree row, and looks along a beam row from its port", () => {
    const done: string[] = [];
    const actions = { select: (id: string, kind: string) => done.push(`select ${id} ${kind}`), lookAlong: (id: string) => done.push(`look ${id}`) };
    const entries = treeEntries(["part:shield\tpart\tshield\tSTL mesh", "beam:Q15T\tbeam\tQ15T\t8 beams", "\t\t\t", "target\ttarget\tTarget\t"], actions);
    expect(entries.map((e) => [e.text, e.where])).toEqual([
      ["shield", "Part, STL mesh"],
      ["Q15T", "Beam, 8 beams"],
      ["Look along Q15T from its port", "View"],
      ["Target", "Target"],
    ]);
    entries.forEach((e) => e.run());
    expect(done).toEqual(["select part:shield part", "select beam:Q15T beam", "look beam:Q15T", "select target target"]);
    const sights = sightEntries(["dante1\tNIF Dante 1"], (id) => done.push(`sight ${id}`));
    expect(sights[0].text).toBe("Look from NIF Dante 1");
    sights[0].run();
    expect(done.at(-1)).toBe("sight dante1");
  });

  it("separates the instruments of a group for a submenu", () => {
    const lines = ["dante1\tNIF Dante 1\t", "spider\tNIF SPIDER", "grh\tNIF GRH\tNuclear", "mrs\tNIF MRS\tNuclear"];
    const { plain, groups } = groupSights(lines);
    expect(plain.map((s) => s.id)).toEqual(["dante1", "spider"]);
    expect(groups).toEqual([["Nuclear", [{ id: "grh", name: "NIF GRH", group: "Nuclear" }, { id: "mrs", name: "NIF MRS", group: "Nuclear" }]]]);
    const entries = sightEntries(lines, () => undefined);
    expect(entries.map((e) => e.where)).toEqual(["Diagnostic view", "Diagnostic view", "Diagnostic view, nuclear", "Diagnostic view, nuclear"]);
  });
});

describe("the palette's search", () => {
  it("matches the letters of each word in order", () => {
    expect(matchScore("hohl", entry("Hohlraum with capsule"))).not.toBeNull();
    expect(matchScore("hwc", entry("Hohlraum with capsule"))).not.toBeNull();
    expect(matchScore("chw", entry("Hohlraum with capsule"))).toBeNull();
    // every word must match, in the text or in the menu path
    expect(matchScore("nif hohl", entry("Hohlraum with capsule", "File ▸ New target ▸ NIF"))).not.toBeNull();
    expect(matchScore("omega hohl", entry("Hohlraum with capsule", "File ▸ New target ▸ NIF"))).toBeNull();
  });

  it("ranks word starts, runs of letters, and matches in the text first", () => {
    const entries = [entry("Export Julia script…", "File"), entry("Open session…", "File"), entry("Save session", "File"), entry("Session notes", "Help ▸ Sessions")];
    expect(texts(rankEntries(entries, "save"))[0]).toBe("Save session");
    expect(texts(rankEntries(entries, "ses"))).toEqual(["Session notes", "Save session", "Open session…"]);
    expect(texts(rankEntries([entry("Quadrant (90°)"), entry("Q15T", "Quad")], "q15"))).toEqual(["Q15T"]);
    // an empty query keeps the order, and the limit holds
    expect(texts(rankEntries(entries, " ", 2))).toEqual(["Export Julia script…", "Open session…"]);
  });
});
