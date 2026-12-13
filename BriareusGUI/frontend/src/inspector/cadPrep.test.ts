import { describe, expect, it } from "vitest";
import { cadPrepReply, checkedRoles, type CadRoleRow } from "./cadPrep";

const row = (name: string, role: number, checked: boolean): CadRoleRow => ({ name, id: `part:${name}`, kind: "sheet", role, current: 0, checked, tip: "" });

describe("CAD preparation rows", () => {
  it("sends the checked rows with their suggested roles", () => {
    const rows = [row("capsule", 1, true), row("disk", 2, false), row("can", 3, true)];
    expect(checkedRoles(rows, {}, {})).toEqual([["capsule", "can"], [1, 3]]);
  });

  it("applies the roles picked in the lists and the changed check boxes", () => {
    const rows = [row("capsule", 1, true), row("disk", 2, false), row("can", 3, true)];
    expect(checkedRoles(rows, { disk: 0, can: 0 }, { disk: true, capsule: false })).toEqual([["disk", "can"], [0, 0]]);
  });

  it("reads a reply without rows, items, or text as empty", () => {
    expect(cadPrepReply({ text: "Cavity 1" })).toEqual({ text: "Cavity 1", rows: [], items: [] });
    expect(cadPrepReply(null)).toEqual({ text: "", rows: [], items: [] });
    const item = { name: "plate", detail: "plate.stl, 2 facets, 1 piece", id: "part:plate" };
    expect(cadPrepReply({ text: "", items: [item] }).items).toEqual([item]);
  });
});
