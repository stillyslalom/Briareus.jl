import { describe, expect, it } from "vitest";
import { groupLines, isSettled, settledCount, type Group, type Line } from "./groups";

// Two failing checks on one part, a review on two parts with three checks, and a passing group.
const groups: Group[] = [
  { key: "fail/capture", level: 0, status: "fail", leaf: true },
  { key: "review/management", level: 0, status: "review", leaf: false },
  { key: "review/management/wall", level: 1, status: "review", leaf: true },
  { key: "review/management/shield", level: 1, status: "review", leaf: true },
  { key: "pass/capture", level: 0, status: "pass", leaf: true },
];
const owner = [0, 0, 2, 2, 3, 4];

const text = (lines: readonly Line[]) => lines.map((line) => (line.kind === "group" ? `${"  ".repeat(line.depth)}${groups[line.group].key}${line.open ? " open" : ""}` : `${"  ".repeat(line.depth)}row ${line.row}`));

describe("grouped result lines", () => {
  it("lists the groups that fail or need review, and the rows of an open group", () => {
    expect(text(groupLines(groups, owner, () => false, false))).toEqual(["fail/capture", "review/management"]);
    expect(text(groupLines(groups, owner, (group) => group.status === "fail", false))).toEqual(["fail/capture open", "  row 0", "  row 1", "review/management"]);
  });

  it("lists the parts of an open group and the rows of an open part", () => {
    const open = new Set(["review/management", "review/management/wall"]);
    expect(text(groupLines(groups, owner, (group) => open.has(group.key), false))).toEqual([
      "fail/capture",
      "review/management open",
      "  review/management/wall open",
      "    row 2",
      "    row 3",
      "  review/management/shield",
    ]);
  });

  it("does not list an open part while its parent is closed", () => {
    expect(text(groupLines(groups, owner, (group) => group.level === 1, false))).toEqual(["fail/capture", "review/management"]);
  });

  it("lists the settled groups on request", () => {
    expect(settledCount(groups)).toBe(1);
    expect(isSettled("deferred") && isSettled("pass") && !isSettled("review") && !isSettled("fail")).toBe(true);
    const lines = text(groupLines(groups, owner, () => true, true));
    expect(lines.slice(-2)).toEqual(["pass/capture open", "  row 5"]);
    expect(lines.length).toBe(11);
  });
});
