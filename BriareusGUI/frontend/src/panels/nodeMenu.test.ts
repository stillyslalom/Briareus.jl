import { describe, expect, it } from "vitest";
import { canDrag, dropIndex } from "./treeDrop";
import { trimSeparators } from "../shell/overlays";
import { nodeMenu, viewMenu, type NodeMenuInput, type NodeMenuLine } from "./nodeMenu";

const LABELS = { displayLabels: ["Opaque", "Semi-transparent", "Wireframe", "Hidden"], pieceRoleLabels: ["No role", "Observed", "Wall"] };

function menu(input: Partial<NodeMenuInput> & { id: string; flags: number[] }): NodeMenuLine[] {
  return trimSeparators(nodeMenu({ selectionCount: 1, ...LABELS, ...input }));
}

const texts = (lines: NodeMenuLine[]) => lines.map((line) => (line === null ? "-" : line.text));
const line = (lines: NodeMenuLine[], text: string) => lines.find((l) => l !== null && l.text === text) as Exclude<NodeMenuLine, null>;

describe("node menu", () => {
  it("lists a cone's light, view, and split commands", () => {
    const lines = menu({ id: "group:inner23", flags: [1, 0, 8, 0, 0, 0, 0, 0, 0, -1, 1] });
    expect(texts(lines)).toEqual(["Show 3ω light in the 3D view", "Show only these beams", "Include in calculations", "-", "Fit view", "Look along beam", "Move to group…", "-", "Split 8 quads into beams"]);
    // a checked line switches the state off, and an unchecked line switches it on
    expect(line(lines, "Show 3ω light in the 3D view")).toMatchObject({ checked: true, action: { call: ["br_node_show", "group:inner23", false] } });
    expect(line(lines, "Show only these beams").action).toEqual({ call: ["br_show_only_beams", "group:inner23"] });
    expect(line(lines, "Include in calculations")).toMatchObject({ checked: false, action: { call: ["br_node_include", "group:inner23", true] } });
    expect(line(lines, "Move to group…").action).toEqual({ ask: "group" });
  });

  it("ends the beams row without a trailing separator", () => {
    const lines = menu({ id: "beams", flags: [1, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1] });
    expect(texts(lines)).toEqual(["Show 3ω light in the 3D view", "Show all beams", "Include in calculations", "-", "Fit view"]);
    expect(line(lines, "Show all beams").action).toEqual({ call: ["br_show_only_beams", "beams"] });
  });

  it("lists a piece's display modes and the roles it can take", () => {
    const lines = menu({ id: "comp:hohlraum_cap_top", flags: [1, 1, 0, 0, 1, 2, 1, 0, 1, 2, 1] });
    expect(texts(lines)).toEqual(["Opaque", "Semi-transparent", "Wireframe", "Hidden", "-", "Include in calculations", "-", "Role: No role", "Role: Observed", "Role: Wall", "-", "Fit view"]);
    expect(line(lines, "Wireframe")).toMatchObject({ checked: true, action: { call: ["br_set_display", "comp:hohlraum_cap_top", "wireframe"] } });
    expect(line(lines, "Role: Observed").enabled).toBe(false);
    expect(line(lines, "Role: Wall")).toMatchObject({ checked: true, enabled: true });
  });

  it("checks no display mode when the components of a part differ", () => {
    const lines = menu({ id: "part:hohlraum", flags: [1, 1, 0, 0, 0, 0, 0, 0, 0, 4, 1] });
    expect(lines.filter((l) => l !== null && l.checked === true).map((l) => l!.text)).toEqual(["Include in calculations"]);
    expect(texts(lines).slice(-4)).toEqual(["New assembly from selection", "Move into assembly…", "Rename…", "Remove"]);
    expect(line(lines, "Rename…").action).toEqual({ ask: "rename", name: "hohlraum" });
  });

  it("acts on the whole selection", () => {
    const lines = menu({ id: "assembly:shield", flags: [1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1], selectionCount: 3 });
    expect(texts(lines).slice(-3)).toEqual(["New assembly from selection", "Move into assembly…", "Remove 3 selected"]);
    const one = menu({ id: "assembly:shield", flags: [1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1] });
    expect(texts(one).slice(-3)).toEqual(["Ungroup", "Rename…", "Remove with its contents"]);
  });

  it("offers the triad for one movable part, and marks the part that the triad is on", () => {
    const flags = [1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1];
    const part = menu({ id: "part:capsule", flags, triadSubject: "capsule" });
    expect(texts(part).slice(-6)).toEqual(["Move with triad", "-", "New assembly from selection", "Move into assembly…", "Rename…", "Remove"]);
    expect(line(part, "Move with triad")).toMatchObject({ checked: false, action: { triad: "capsule" } });
    expect(line(menu({ id: "part:capsule", flags, triadSubject: "capsule", triadPart: "capsule" }), "Move with triad").checked).toBe(true);
    // a piece moves its part
    expect(line(menu({ id: "comp:hohlraum_wall", flags, triadSubject: "hohlraum" }), "Move with triad").action).toEqual({ triad: "hohlraum" });
    // no line for a selection that the triad cannot move, for several nodes, or for a beam row
    const has = (input: Partial<Omit<NodeMenuInput, "flags">> & { id: string; flags?: number[] }) => texts(menu({ flags, ...input })).includes("Move with triad");
    expect(has({ id: "part:capsule" })).toBe(false);
    expect(has({ id: "part:capsule", triadSubject: "capsule", selectionCount: 2 })).toBe(false);
    expect(has({ id: "group:inner23", flags: [1, 0, 8, 0, 0, 0, 0, 0, 0, -1, 1], triadSubject: "capsule" })).toBe(false);
    expect(has({ id: "frame:stalk", flags: [0, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1], triadSubject: "capsule" })).toBe(false);
  });

  it("lists a frame's commands", () => {
    const lines = menu({ id: "frame:stalk", flags: [0, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1] });
    expect(texts(lines)).toEqual(["Draw axes in the 3D view", "Insert child frame", "Coordinate transform…", "-", "Rename…", "Remove"]);
    expect(line(lines, "Draw axes in the 3D view").action).toEqual({ call: ["br_set_triad", "frame:stalk", true] });
  });

  it("runs an analysis by its name", () => {
    expect(menu({ id: "task:drive", flags: [1, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1] })).toEqual([{ text: "Run", action: { call: ["br_run_task", "drive"] } }]);
  });

  it("gives the empty view the view's switches", () => {
    const lines = viewMenu({ ortho: true, turntable: false, cutaway: true });
    expect(texts(lines)).toEqual(["Fit view", "-", "Orthographic projection", "Turntable orbit", "Cutaway"]);
    expect(line(lines, "Orthographic projection")).toMatchObject({ checked: true, action: { call: ["br_projection", false] } });
    expect(line(lines, "Turntable orbit")).toMatchObject({ checked: false, action: { call: ["br_turntable", true] } });
  });
});

describe("drag and drop in the tree", () => {
  const assemblies = ["Top level", "stalk", "shield"];

  it("drags parts only", () => {
    expect(canDrag({ kind: "part" })).toBe(true);
    expect(["comp", "assembly", "frame", "group", "target"].some((kind) => canDrag({ kind }))).toBe(false);
  });

  it("drops onto an assembly or onto the target row for the top level", () => {
    expect(dropIndex({ id: "assembly:shield", kind: "assembly" }, assemblies)).toBe(2);
    expect(dropIndex({ id: "target", kind: "target" }, assemblies)).toBe(0);
    // an assembly that happens to be named as the top-level choice is not that choice
    expect(dropIndex({ id: "assembly:Top level", kind: "assembly" }, assemblies)).toBe(-1);
    expect(dropIndex({ id: "part:capsule", kind: "part" }, assemblies)).toBe(-1);
    expect(dropIndex({ id: "assembly:gone", kind: "assembly" }, assemblies)).toBe(-1);
    expect(dropIndex({ id: "target", kind: "target" }, [])).toBe(-1);
  });
});
