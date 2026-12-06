import type { DockviewApi } from "dockview-react";
import { describe, expect, it } from "vitest";
import { isCollapsed, placeHeader, shortcutAction, toggleFocus, togglePane, type KeyStroke, type Pane } from "./layout";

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
  const api = { getEdgeGroup: (pane: Pane) => group(pane) } as unknown as DockviewApi;
  return { api, collapsed, header };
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
