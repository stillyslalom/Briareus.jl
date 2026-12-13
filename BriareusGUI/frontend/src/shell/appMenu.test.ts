import { describe, expect, it } from "vitest";
import type { Properties } from "../protocol";
import { MENU_TITLES, OPEN_FILES, SAVE_FILES, appMenus, menuShortcut, runShortcut, type MenuActions } from "./appMenu";
import type { KeyStroke } from "./layout";
import type { MenuItem } from "./overlays";
import { menuEntries, rankEntries } from "./palette";

function stroke(key: string, modifiers: Partial<KeyStroke> = {}): KeyStroke {
  return { key, ctrlKey: false, metaKey: false, shiftKey: false, altKey: false, ...modifiers };
}

// Actions that record the menu's requests.
function recorder(quit = false) {
  const done: unknown[][] = [];
  const actions: MenuActions = {
    call: (...args) => void done.push(["call", ...args]),
    open: (kind) => void done.push(["open", kind]),
    save: (kind) => void done.push(["save", kind]),
    saveFolder: (kind) => void done.push(["saveFolder", kind]),
    saveSession: () => void done.push(["saveSession"]),
    showTask: (key) => void done.push(["showTask", key]),
    showResults: (key) => void done.push(["showResults", key]),
    showPanel: (panel) => void done.push(["showPanel", panel]),
    help: (topic) => void done.push(["help", topic]),
    docs: () => void done.push(["docs"]),
    saveView: () => void done.push(["saveView"]),
    quit: quit ? () => void done.push(["quit"]) : undefined,
    palette: () => void done.push(["palette"]),
    portFrame: () => void done.push(["portFrame"]),
    resetLayout: () => void done.push(["resetLayout"]),
  };
  return { done, actions };
}

type Line = Exclude<MenuItem, null>;

// The line of a menu at a path of line texts, such as ["New target", "NIF", "Opacity halfraum"].
function line(p: Partial<Properties>, actions: MenuActions, title: string, path: readonly string[]): Line {
  let items: readonly MenuItem[] = appMenus(p, actions).find((menu) => menu.title === title)?.items ?? [];
  let found: Line | undefined;
  for (const text of path) {
    found = items.find((item): item is Line => item !== null && item.text === text);
    if (found === undefined) throw new Error(`no line ${text}`);
    items = found.items ?? [];
  }
  return found!;
}

describe("application menu", () => {
  it("has the titles of the menu bar, in order", () => {
    expect(appMenus({}, recorder().actions).map((menu) => menu.title)).toEqual([...MENU_TITLES]);
  });

  it("groups the ready-made targets by facility", () => {
    const { done, actions } = recorder();
    line({}, actions, "File", ["New target", "NIF", "Opacity halfraum"]).run?.();
    line({}, actions, "File", ["New target", "OMEGA", "Backlighter foil"]).run?.();
    line({}, actions, "File", ["New target", "Empty"]).run?.();
    expect(done).toEqual([
      ["call", "br_new_target", "opacity"],
      ["call", "br_new_target", "foil"],
      ["call", "br_new_target", "empty"],
    ]);
  });

  it("enables lines by the session's state", () => {
    const { actions } = recorder();
    expect(line({ visradSource: "" }, actions, "File", ["Export VisRad workspace…"]).enabled).toBe(false);
    expect(line({ visradSource: "shot.vrw" }, actions, "File", ["Export VisRad workspace (shot.vrw copy)…"]).enabled).toBe(true);
    expect(line({ canUndo: false }, actions, "Edit", ["Undo"]).enabled).toBe(false);
    expect(line({ canUndo: true, undoLabel: "Undo view change (cutaway)" }, actions, "Edit", ["Undo view change (cutaway)"]).enabled).toBe(true);
    expect(line({ selKind: "part", selectionCount: 3 }, actions, "Edit", ["Remove 3 selected"]).enabled).toBe(true);
    expect(line({ selKind: "beam" }, actions, "Edit", ["Remove selected"]).enabled).toBe(false);
    expect(line({ facility: "omega" }, actions, "Beams", ["Load preset", "NIF quads (48)"]).enabled).toBe(false);
    expect(line({ facility: "omega" }, actions, "Compute", ["TaLIS…"]).enabled).toBe(false);
  });

  it("checks the current value of a setting", () => {
    const { done, actions } = recorder();
    expect(line({ colorBy: "laser" }, actions, "View", ["Color target by", "Absorbed laser"]).checked).toBe(true);
    expect(line({ colorBy: "laser" }, actions, "View", ["Color target by", "Components"]).checked).toBe(false);
    const ortho = line({ ortho: true }, actions, "View", ["Orthographic projection"]);
    expect(ortho.checked).toBe(true);
    ortho.run?.();
    expect(done).toEqual([["call", "br_projection", false]]);
  });

  it("opens the floating panels", () => {
    const { done, actions } = recorder();
    line({}, actions, "View", ["Cut settings…"]).run?.();
    line({}, actions, "Target", ["Prepare CAD target…"]).run?.();
    line({}, actions, "Tools", ["Coordinate transform…"]).run?.();
    expect(done).toEqual([
      ["showPanel", "cut"],
      ["showPanel", "cadprep"],
      ["showPanel", "transform"],
    ]);
  });

  it("opens the port list for a port frame from the Insert menu", () => {
    const { done, actions } = recorder();
    line({}, actions, "Insert", ["Port frame…"]).run?.();
    expect(done).toEqual([["portFrame"]]);
    expect(rankEntries(menuEntries(appMenus({}, actions)), "diagnostic port")[0]?.text).toBe("Port frame…");
  });

  it("shows every hidden part from the View menu", () => {
    const { done, actions } = recorder();
    line({}, actions, "View", ["Show all parts"]).run?.();
    expect(done).toEqual([["call", "br_show_all_parts"]]);
  });

  it("starts and ends the measure tool from the View menu", () => {
    const { done, actions } = recorder();
    const off = line({ measuring: false }, actions, "View", ["Measure distance"]);
    const on = line({ measuring: true }, actions, "View", ["Measure distance"]);
    expect([off.checked, on.checked]).toEqual([false, true]);
    off.run?.();
    on.run?.();
    expect(done).toEqual([
      ["call", "br_measure", true],
      ["call", "br_measure", false],
    ]);
    const entries = menuEntries(appMenus({}, actions));
    expect(["measure", "distance", "ruler", "dimension"].map((word) => rankEntries(entries, word)[0]?.text)).toEqual(Array(4).fill("Measure distance"));
  });

  it("resets the pane layout from the View menu", () => {
    const { done, actions } = recorder();
    line({}, actions, "View", ["Reset layout"]).run?.();
    expect(done).toEqual([["resetLayout"]]);
  });

  it("gives the command palette the physicist's words for menu lines", () => {
    const entries = menuEntries(appMenus({}, recorder().actions));
    expect(rankEntries(entries, "intensity")[0]?.text).toBe("Absorbed laser");
    expect(rankEntries(entries, "reset")[0]?.text).toBe("Reset layout");
    expect(rankEntries(entries, "Tr").some((entry) => entry.text === "Drive")).toBe(true);
    expect(rankEntries(entries, "P2").some((entry) => entry.text === "Drive")).toBe(true);
  });

  it("offers Quit only where the page can close its window", () => {
    expect(appMenus({}, recorder().actions)[0].items.some((item) => item?.text === "Quit")).toBe(false);
    expect(appMenus({}, recorder(true).actions)[0].items.some((item) => item?.text === "Quit")).toBe(true);
  });

  it("names a presenter command for every file it reads or writes", () => {
    const files = [...Object.values(OPEN_FILES), ...Object.values(SAVE_FILES)];
    expect(files.every((spec) => spec.command.startsWith("br_") && spec.filters.length > 0)).toBe(true);
  });
});

describe("menu shortcuts", () => {
  it("maps the standard keys to their commands", () => {
    expect(menuShortcut(stroke("o", { ctrlKey: true }), false)).toBe("open");
    expect(menuShortcut(stroke("S", { ctrlKey: true, shiftKey: true }), false)).toBe("saveAs");
    expect(menuShortcut(stroke("s", { metaKey: true }), true)).toBe("save");
    expect(menuShortcut(stroke("z", { ctrlKey: true }), false)).toBe("undo");
    expect(menuShortcut(stroke("Z", { ctrlKey: true, shiftKey: true }), false)).toBe("redo");
    expect(menuShortcut(stroke("y", { ctrlKey: true }), false)).toBe("redo");
    expect(menuShortcut(stroke("Delete"), false)).toBe("remove");
    expect(menuShortcut(stroke("F1"), false)).toBe("help");
    expect(menuShortcut(stroke("r", { ctrlKey: true }), false)).toBe("drive");
    // the palette opens from a text box too
    expect(menuShortcut(stroke("k", { ctrlKey: true }), true)).toBe("palette");
  });

  it("leaves text editing keys to a text box", () => {
    expect(menuShortcut(stroke("z", { ctrlKey: true }), true)).toBeNull();
    expect(menuShortcut(stroke("Delete"), true)).toBeNull();
    expect(menuShortcut(stroke("o", { ctrlKey: true, altKey: true }), false)).toBeNull();
    expect(menuShortcut(stroke("o"), false)).toBeNull();
  });

  it("removes only what Remove selected removes, and saves to the session file", () => {
    const { done, actions } = recorder();
    expect(runShortcut("remove", { selKind: "beam" }, actions)).toBe(false);
    expect(runShortcut("remove", { selKind: "part" }, actions)).toBe(true);
    expect(runShortcut("undo", { canUndo: false }, actions)).toBe(true);
    runShortcut("save", {}, actions);
    expect(done).toEqual([["call", "br_remove_selected"], ["saveSession"]]);
  });
});
