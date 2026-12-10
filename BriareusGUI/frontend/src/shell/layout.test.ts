import type { DockviewApi } from "dockview-react";
import { describe, expect, it } from "vitest";
import { RESULT_PANELS, UNCLOSABLE_PANELS, addResultPanels, isCollapsed, resultPanels, placeHeader, shortcutAction, showResults, toggleFocus, togglePane, type KeyStroke, type Pane } from "./layout";

function stroke(key: string, modifiers: Partial<KeyStroke> = {}): KeyStroke {
  return { key, ctrlKey: false, metaKey: false, shiftKey: false, altKey: false, ...modifiers };
}

// A dock with the three edge panes and nothing else: the part of the Dockview API that the
// pane functions use.
function fakeDock(collapsed: Record<Pane, boolean>) {
  const header: Record<Pane, string> = { left: "top", right: "top", bottom: "top" };
  const group = (pane: Pane) => ({
    isCollapsed: () => collapsed[pane],
    collapse: () => void (collapsed[pane] = true),
    expand: () => void (collapsed[pane] = false),
    getHeaderPosition: () => header[pane],
    setHeaderPosition: (position: string) => void (header[pane] = position),
  });
  // Record the panels by id with the arguments used to add each panel, and the active panel.
  const panels = new Map<string, { options: Record<string, unknown> }>();
  const state = { active: "" };
  const panel = (id: string) => ({ id, api: { setActive: () => void (state.active = id), close: () => void panels.delete(id) } });
  const api = {
    getEdgeGroup: (pane: Pane) => group(pane),
    getPanel: (id: string) => (panels.has(id) ? panel(id) : undefined),
    addPanel: (options: { id: string } & Record<string, unknown>) => void panels.set(options.id, { options }),
  } as unknown as DockviewApi;
  return { api, collapsed, header, panels, state };
}

describe("shell shortcuts", () => {
  it("maps Ctrl+B, Ctrl+I, and Ctrl+J to the panes", () => {
    expect(shortcutAction(stroke("b", { ctrlKey: true }), false)).toBe("left");
    expect(shortcutAction(stroke("I", { ctrlKey: true }), false)).toBe("right");
    expect(shortcutAction(stroke("j", { metaKey: true }), true)).toBe("bottom");
  });

  it("leaves other strokes alone", () => {
    expect(shortcutAction(stroke("b"), false)).toBeNull();
    expect(shortcutAction(stroke("b", { ctrlKey: true, shiftKey: true }), false)).toBeNull();
    expect(shortcutAction(stroke("b", { ctrlKey: true, altKey: true }), false)).toBeNull();
    expect(shortcutAction(stroke("k", { ctrlKey: true }), false)).toBeNull();
  });

  it("maps Shift+Space to the focus mode outside a text box", () => {
    expect(shortcutAction(stroke(" ", { shiftKey: true }), false)).toBe("focus");
    expect(shortcutAction(stroke(" ", { shiftKey: true }), true)).toBeNull();
    expect(shortcutAction(stroke(" "), false)).toBeNull();
  });
});

describe("panes", () => {
  it("toggles one pane", () => {
    const dock = fakeDock({ left: false, right: false, bottom: true });
    togglePane(dock.api, "left");
    togglePane(dock.api, "bottom");
    expect(dock.collapsed).toEqual({ left: true, right: false, bottom: false });
    expect(isCollapsed(dock.api, "left")).toBe(true);
  });

  it("the focus mode collapses the open panes and opens the same panes again", () => {
    const dock = fakeDock({ left: false, right: false, bottom: true });
    const hidden = toggleFocus(dock.api, null);
    expect(hidden).toEqual(["left", "right"]);
    expect(dock.collapsed).toEqual({ left: true, right: true, bottom: true });
    expect(toggleFocus(dock.api, hidden)).toBeNull();
    expect(dock.collapsed).toEqual({ left: false, right: false, bottom: true });
  });

  it("puts the tabs of a collapsed side pane down its strip", () => {
    const dock = fakeDock({ left: true, right: false, bottom: true });
    for (const pane of ["left", "right", "bottom"] as const) placeHeader(dock.api, pane);
    expect(dock.header).toEqual({ left: "left", right: "top", bottom: "top" });
    dock.collapsed.left = false;
    placeHeader(dock.api, "left");
    expect(dock.header.left).toBe("top");
  });
});

describe("results panes", () => {
  it("adds each missing results pane beside the beam table, without activating it", () => {
    const dock = fakeDock({ left: false, right: false, bottom: true });
    dock.panels.set("beams", { options: {} });
    dock.panels.set("sweep", { options: {} });
    addResultPanels(dock.api);
    const added = RESULT_PANELS.map((panel) => panel.id).filter((id) => id !== "sweep");
    expect(added.every((id) => dock.panels.get(id)?.options.inactive === true)).toBe(true);
    expect(dock.panels.get("drive")?.options).toMatchObject({ component: "drive", title: "Drive", position: { referencePanel: "beams", direction: "within" } });
    expect(dock.panels.get("sweep")?.options).toEqual({});
  });

  it("shows only the results panes for analyses that apply", () => {
    const dock = fakeDock({ left: false, right: false, bottom: true });
    dock.panels.set("beams", { options: {} });
    addResultPanels(dock.api);
    expect(dock.panels.has("talis")).toBe(true);
    // An OMEGA design has no TaLIS check, so its pane is closed.
    addResultPanels(dock.api, ["drive", "optimize", "clearance", "sweep"]);
    expect(dock.panels.has("talis")).toBe(false);
    expect(["drive", "time", "diagnostics", "sweep"].every((id) => dock.panels.has(id))).toBe(true);
    // A NIF design adds the TaLIS pane again.
    addResultPanels(dock.api, ["drive", "optimize", "clearance", "sweep", "talis"]);
    expect(dock.panels.has("talis")).toBe(true);
    expect(resultPanels(["drive"]).map((panel) => panel.id)).toEqual(["drive", "time", "diagnostics"]);
  });

  it("opens the bottom pane and activates the requested results pane", () => {
    const dock = fakeDock({ left: false, right: false, bottom: true });
    dock.panels.set("sweep", { options: {} });
    showResults(dock.api, "sweep");
    expect(dock.collapsed.bottom).toBe(false);
    expect(dock.state.active).toBe("sweep");
    // A request for a pane that does not exist changes nothing.
    dock.collapsed.bottom = true;
    showResults(dock.api, "outages");
    expect(dock.collapsed.bottom).toBe(true);
  });

  it("gives the results panes no close button", () => {
    expect(RESULT_PANELS.every((panel) => UNCLOSABLE_PANELS.includes(panel.id))).toBe(true);
    expect(UNCLOSABLE_PANELS).toContain("beams");
  });
});
