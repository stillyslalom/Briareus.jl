// The window's pane layout places the 3D view in the central group, and the model tree,
// properties, and results in collapsible groups at the left, right, and bottom edges.
// The layout is view state, so it stays on the user's machine and never enters a session
// file.

import type { DockviewApi } from "dockview-react";
import { panelPlot, plotPanelId, plotSpec, type PlotId, type PlotView } from "../plots/catalog";

/** The collapsible panes at the window's edges. */
export type Pane = "left" | "right" | "bottom";
export const PANES: readonly Pane[] = ["left", "right", "bottom"];

/** The shell action of a keyboard shortcut, which toggles one pane or the focus mode. */
export type ShellAction = Pane | "focus";

/** The panels that every layout contains. A saved layout without one of them is discarded. */
export const FIXED_PANELS = ["view3d", "tree", "properties", "beams"] as const;

/**
 * The results panes, in their order after the beam table. The panel id is also the key
 * that the presenter's `resultsRequest` names and the panel's component name. A pane with
 * `analysis` set is shown only when the presenter's `analyses` list includes its id.
 */
export const RESULT_PANELS = [
  { id: "drive", title: "Drive", analysis: true },
  { id: "time", title: "Time", analysis: false },
  { id: "diagnostics", title: "Diagnostics", analysis: false },
  { id: "optimize", title: "Optimization", analysis: true },
  { id: "clearance", title: "Clearance", analysis: true },
  { id: "sweep", title: "Sweep", analysis: true },
  { id: "talis", title: "TaLIS", analysis: true },
] as const;

/** The panels without a close button: the fixed panels and the results panes. */
export const UNCLOSABLE_PANELS: readonly string[] = [...FIXED_PANELS, ...RESULT_PANELS.map((panel) => panel.id)];

/**
 * Return the results panes that apply to the design. A pane without an analysis always
 * applies, and an analysis pane applies when `analyses` includes its id. When `analyses`
 * is undefined, every pane applies.
 */
export function resultPanels(analyses?: readonly string[]): (typeof RESULT_PANELS)[number][] {
  return RESULT_PANELS.filter((panel) => !panel.analysis || analyses === undefined || analyses.includes(panel.id));
}

/**
 * Add each missing applicable results pane beside the beam table, and close the panes for
 * analyses that do not apply (see `resultPanels`). Layouts saved before a pane existed
 * also receive the new pane.
 */
export function addResultPanels(api: DockviewApi, analyses?: readonly string[]): void {
  const beams = api.getPanel("beams");
  const shown = resultPanels(analyses);
  for (const panel of RESULT_PANELS) {
    if (shown.includes(panel)) continue;
    api.getPanel(panel.id)?.api.close();
  }
  for (const panel of shown) {
    if (api.getPanel(panel.id) !== undefined) continue;
    api.addPanel({
      id: panel.id,
      component: panel.id,
      title: panel.title,
      inactive: true,
      position: beams === undefined ? undefined : { referencePanel: beams.id, direction: "within" },
    });
  }
}

/** Show a results pane: open the bottom pane if it is collapsed, and activate the results tab. */
export function showResults(api: DockviewApi, id: string): void {
  const panel = api.getPanel(id);
  if (panel === undefined) return;
  setCollapsed(api, "bottom", false);
  panel.api.setActive();
}

export interface KeyStroke {
  key: string;
  ctrlKey: boolean;
  metaKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
}

/**
 * The shell action of a key stroke: Ctrl+B, Ctrl+I, and Ctrl+J toggle the left, right, and
 * bottom panes, and Shift+Space toggles the focus mode. `editing` is true when a text box has
 * the keyboard, where Shift+Space types a space.
 */
export function shortcutAction(stroke: KeyStroke, editing: boolean): ShellAction | null {
  if (stroke.altKey) return null;
  const command = stroke.ctrlKey || stroke.metaKey;
  if (command && !stroke.shiftKey) {
    const key = stroke.key.toLowerCase();
    if (key === "b") return "left";
    if (key === "i") return "right";
    if (key === "j") return "bottom";
    return null;
  }
  if (!command && stroke.shiftKey && stroke.key === " " && !editing) return "focus";
  return null;
}

/** Whether a key event's target is a text box or a list box, which uses the keys itself. */
export function editingText(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  return target.isContentEditable || target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT";
}

/** Where the layout is kept between visits. */
export interface LayoutStore {
  load(): string | null;
  save(text: string): void;
}

const LAYOUT_KEY = "briareus.layout.1";

/** The browser's local storage. A browser that blocks storage saves no layout. */
export const browserLayoutStore: LayoutStore = {
  load() {
    try {
      return window.localStorage.getItem(LAYOUT_KEY);
    } catch {
      return null;
    }
  },
  save(text) {
    try {
      window.localStorage.setItem(LAYOUT_KEY, text);
    } catch {
      // The layout is a convenience, so a full or disabled store is not an error.
    }
  },
};

/** Build the default layout in an empty dock. */
export function buildDefaultLayout(api: DockviewApi): void {
  api.addPanel({ id: "view3d", component: "viewport", title: "3D View", renderer: "always" });
  const left = api.addEdgeGroup("left", { id: "left", initialSize: 270, minimumSize: 180 });
  api.addPanel({ id: "tree", component: "tree", title: "Model Tree", position: { referenceGroup: left.id } });
  // The properties keep 320 px, the width at which no number box is clipped.
  const right = api.addEdgeGroup("right", { id: "right", initialSize: 340, minimumSize: 320 });
  api.addPanel({ id: "properties", component: "properties", title: "Properties", position: { referenceGroup: right.id } });
  const bottom = api.addEdgeGroup("bottom", { id: "bottom", initialSize: 240, minimumSize: 120, collapsed: true });
  api.addPanel({ id: "beams", component: "beams", title: "Beams", position: { referenceGroup: bottom.id } });
  addResultPanels(api);
  api.getPanel("beams")?.api.setActive();
  for (const pane of PANES) placeHeader(api, pane);
  api.getPanel("view3d")?.api.setActive();
}

/**
 * Put a pane's header where its state needs it. An open pane has its tabs along the top.
 * A collapsed side pane is a strip too narrow for tabs along the top, so its tabs run down
 * the strip.
 */
export function placeHeader(api: DockviewApi, pane: Pane): void {
  const group = api.getEdgeGroup(pane);
  if (group === undefined) return;
  const position = pane !== "bottom" && group.isCollapsed() ? pane : "top";
  if (group.getHeaderPosition() !== position) group.setHeaderPosition(position);
}

/**
 * Restore a saved layout. Returns `false`, with the dock left empty, when the text is not
 * a layout of this application. A layout from an older version may refer to panels that
 * no longer exist, or lack a panel that every layout contains.
 */
export function restoreLayout(api: DockviewApi, text: string | null): boolean {
  if (text === null) return false;
  try {
    api.fromJSON(JSON.parse(text));
    const complete = FIXED_PANELS.every((id) => api.getPanel(id) !== undefined) && PANES.every((pane) => api.getEdgeGroup(pane) !== undefined);
    if (complete) {
      addResultPanels(api);
      return true;
    }
  } catch {
    // An unreadable layout is discarded like an incomplete one.
  }
  clearLayout(api);
  return false;
}

/** Close every panel and remove the edge groups, which leaves the dock empty. */
function clearLayout(api: DockviewApi): void {
  api.clear();
  for (const pane of PANES) if (api.getEdgeGroup(pane) !== undefined) api.removeEdgeGroup(pane);
}

/**
 * Replace the current pane arrangement with the default layout. The results panes are the
 * ones that apply to `analyses` (see `addResultPanels`), and plot tabs and floating panels
 * close. The session is unchanged.
 */
export function resetLayout(api: DockviewApi, analyses?: readonly string[]): void {
  clearLayout(api);
  buildDefaultLayout(api);
  addResultPanels(api, analyses);
}

const resetListeners = new Set<() => void>();

/** Request a layout reset from the window's dock. The menu and the palette call this function. */
export function requestLayoutReset(): void {
  for (const listener of [...resetListeners]) listener();
}

/** Run `listener` on each layout reset request. Returns the function that removes the listener. */
export function onLayoutReset(listener: () => void): () => void {
  resetListeners.add(listener);
  return () => void resetListeners.delete(listener);
}

/**
 * A panel that opens on request: its id, title, and first size. It floats over the panes,
 * or with `beside` set, it opens as a tab beside that fixed panel, so that it does not
 * cover the 3D view.
 */
export interface FloatingPanel {
  id: string;
  title: string;
  width: number;
  height: number;
  beside?: "properties";
}

/** Help in the main window, for a host that cannot open the Help window. */
export const HELP_PANEL: FloatingPanel = { id: "help", title: "Help", width: 620, height: 640 };
export const TRANSFORM_PANEL: FloatingPanel = { id: "transform", title: "Coordinate transform", width: 400, height: 330 };
export const RETUNE_PANEL: FloatingPanel = { id: "retune", title: "Retune to reference drive", width: 520, height: 520 };
// The CAD steps refer to the parts in the 3D view, so the panel opens beside Properties.
export const CAD_PREP_PANEL: FloatingPanel = { id: "cadprep", title: "Prepare CAD target", width: 640, height: 460, beside: "properties" };
export const CUT_PANEL: FloatingPanel = { id: "cut", title: "Cut settings", width: 440, height: 520 };

/**
 * Show a floating panel. The first request opens it near the window's top right corner,
 * or for a panel with `beside`, as a tab beside that panel in an expanded pane. The user
 * can move, resize, dock, or close it. A later request brings the open panel to the front
 * where the user left it. The panel's component has the panel's id.
 */
export function showFloatingPanel(api: DockviewApi, panel: FloatingPanel): void {
  const open = api.getPanel(panel.id);
  if (open !== undefined) {
    open.api.setActive();
    return;
  }
  const beside = panel.beside === undefined ? undefined : api.getPanel(panel.beside);
  if (beside !== undefined) {
    setCollapsed(api, "right", false);
    api.addPanel({ id: panel.id, component: panel.id, title: panel.title, position: { referencePanel: beside.id, direction: "within" } });
    return;
  }
  const width = Math.min(panel.width, Math.max(320, api.width - 80));
  const height = Math.min(panel.height, Math.max(240, api.height - 80));
  api.addPanel({
    id: panel.id,
    component: panel.id,
    title: panel.title,
    floating: { width, height, x: Math.max(20, api.width - width - 40), y: 40 },
  });
}

/** The component name for plot dock panels. */
export const PLOT_COMPONENT = "plot";

/**
 * Open a plot as a tab in the 3D view's group, so the plot never replaces the 3D view. If
 * the plot is already open, its panel is activated in its current location. The panel
 * retains its view state unless `view` is passed.
 */
export function openPlot(api: DockviewApi, id: PlotId, view?: PlotView): void {
  const open = api.getPanel(plotPanelId(id));
  if (open !== undefined) {
    if (view !== undefined) open.api.updateParameters({ plot: id, view });
    open.api.setActive();
    return;
  }
  const home = api.getPanel("view3d");
  api.addPanel({
    id: plotPanelId(id),
    component: PLOT_COMPONENT,
    title: plotSpec(id).title,
    params: { plot: id, view: view ?? {} },
    position: home === undefined ? undefined : { referencePanel: home.id, direction: "within" },
  });
}

/** The plots that currently have a dock panel. */
export function openPlots(api: DockviewApi): PlotId[] {
  return api.panels.map((panel) => panelPlot(panel.id)).filter((id): id is PlotId => id !== null);
}

/** Whether a pane is collapsed to its strip. A layout without the pane counts as collapsed. */
export function isCollapsed(api: DockviewApi, pane: Pane): boolean {
  return api.getEdgeGroup(pane)?.isCollapsed() ?? true;
}

export function setCollapsed(api: DockviewApi, pane: Pane, collapsed: boolean): void {
  const group = api.getEdgeGroup(pane);
  if (group === undefined) return;
  if (collapsed) group.collapse();
  else group.expand();
}

export function togglePane(api: DockviewApi, pane: Pane): void {
  setCollapsed(api, pane, !isCollapsed(api, pane));
}

/**
 * Toggle the focus mode, in which the 3D view has the whole window. `hidden` is `null`
 * outside the focus mode, and inside it the panes that the mode collapsed. Returns the new
 * value: entering the mode collapses every open pane, and leaving it opens those panes
 * again.
 */
export function toggleFocus(api: DockviewApi, hidden: readonly Pane[] | null): readonly Pane[] | null {
  if (hidden === null) {
    const open = PANES.filter((pane) => !isCollapsed(api, pane));
    for (const pane of open) setCollapsed(api, pane, true);
    return open;
  }
  for (const pane of hidden) setCollapsed(api, pane, false);
  return null;
}
