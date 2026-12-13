import { describe, expect, it } from "vitest";
import { rankEntries } from "../shell/palette";
import { OTHER_PORT_LINE, namedPortItems, parsePorts, portEntries, portListPrompt, portViewEntries, type PortInfo } from "./ports";

// A reply of `br_port_list`, shortened: two DIMs, two TANDMs (one known by its alias),
// two plain diagnostic ports, and a beam port.
const REPLY = [
  { name: "Q31B", role: "", alias: "", label: "", detail: "θ 150°, φ 236.25°", kind: "Beam port" },
  { name: "P0-0", role: "DIM", alias: "", label: "DIM 0-0", detail: "θ 0°, φ 0°", kind: "Diagnostic port" },
  { name: "P64-350", role: "", alias: "", label: "", detail: "θ 64°, φ 350°", kind: "Diagnostic port" },
  { name: "P90-78", role: "DIM", alias: "", label: "DIM 90-78", detail: "θ 90°, φ 78.75°", kind: "Diagnostic port" },
  { name: "P90-123", role: "TANDM", alias: "P90-124", label: "TANDM 90-124", detail: "θ 90°, φ 123.75°", kind: "Diagnostic port" },
  { name: "P90-348", role: "TANDM", alias: "", label: "TANDM 90-348", detail: "θ 90°, φ 348.75°", kind: "Diagnostic port" },
  { name: "P143-274", role: "", alias: "", label: "", detail: "θ 143.25°, φ 274°", kind: "Diagnostic port" },
];
const PORTS: PortInfo[] = parsePorts(REPLY);

describe("named ports", () => {
  it("reads the presenter's port list and drops malformed entries", () => {
    expect(PORTS).toEqual(REPLY);
    expect(parsePorts(null)).toEqual([]);
    expect(parsePorts([{ role: "DIM" }, "P0-0", { name: "P7-0" }])).toEqual([{ name: "P7-0", role: "", alias: "", label: "", detail: "", kind: "" }]);
  });

  it("lists the ports with a role in the Look from menu, then the line to every port", () => {
    const done: string[] = [];
    const items = namedPortItems(PORTS, (name) => done.push(name), () => done.push("list"));
    expect(items.map((item) => item?.text)).toEqual(["DIM 0-0", "DIM 90-78", "TANDM 90-124", "TANDM 90-348", OTHER_PORT_LINE]);
    items[1]?.run?.();
    items[2]?.run?.();
    items[4]?.run?.();
    expect(done).toEqual(["P90-78", "P90-123", "list"]);
    // a facility without diagnostic ports has no section
    expect(namedPortItems([], () => undefined, () => undefined)).toEqual([]);
  });

  it("filters the port list by name, padded name, role, or angle", () => {
    const picked: string[] = [];
    const entries = portEntries(PORTS, (name) => picked.push(name));
    expect(entries.map((e) => e.text)).toEqual(PORTS.map((p) => p.name));
    expect(rankEntries(entries, "90-78")[0]?.text).toBe("P90-78");
    expect(rankEntries(entries, "090-078")[0]?.text).toBe("P90-78");
    expect(rankEntries(entries, "p143")[0]?.text).toBe("P143-274");
    expect(rankEntries(entries, "tandm").map((e) => e.text)).toEqual(["P90-123", "P90-348"]);
    // a port with an alias: both names match, and the entry shows the table name and the label
    const tandm = entries.find((e) => e.text === "P90-123");
    expect(tandm?.where).toBe("TANDM 90-124, θ 90°, φ 123.75°");
    expect(["90-124", "P90-124", "090-124", "90-123", "090-123"].map((q) => rankEntries(entries, q)[0]?.text)).toEqual(Array(5).fill("P90-123"));
    expect(rankEntries(entries, "236.25")[0]?.text).toBe("Q31B");
    rankEntries(entries, "64-350")[0]?.run();
    expect(picked).toEqual(["P64-350"]);
    // the list shows every port, past the palette's 60 lines
    const many = parsePorts(Array.from({ length: 110 }, (_, k) => ({ name: `P${k}-0`, detail: "θ 0°, φ 0°", kind: "Diagnostic port" })));
    const prompt = portListPrompt(many, "Look from a port", () => undefined);
    expect(prompt.entries.length).toBe(110);
    expect(rankEntries(prompt.entries, "", Infinity).length).toBe(110);
  });

  it("gives the command palette the ports with a role and the line to every port", () => {
    const done: string[] = [];
    const entries = portViewEntries(PORTS, (name) => done.push(name), () => done.push("list"));
    expect(entries.map((e) => e.text)).toEqual(["Look from DIM 0-0", "Look from DIM 90-78", "Look from TANDM 90-124", "Look from TANDM 90-348", "Look from another port…"]);
    rankEntries(entries, "P90-78")[0]?.run();
    rankEntries(entries, "P90-123")[0]?.run();
    rankEntries(entries, "another port")[0]?.run();
    expect(done).toEqual(["P90-78", "P90-123", "list"]);
    expect(portViewEntries([], () => undefined, () => undefined)).toEqual([]);
  });
});
