// The plot pane catalog and the per-pane view state. A plot can open as a tab beside the
// 3D view, dock anywhere in the main window, or move to a separate window. Its content
// and menus are identical in all three placements.

import type { Domain } from "../protocol";

/** The rendering type of a plot. Plots are drawn as line charts, images with a color scale, or SVG drawings. */
export type PlotKind = "chart" | "image" | "drawing";

export interface PlotSpec {
  id: string;
  title: string;
  kind: PlotKind;
  /**
   * The dirty domains that affect the plot. A pane requests the plot again when any of
   * them changes.
   */
  domains: readonly Domain[];
  /** The message shown while the plot has no content. */
  empty: string;
}

export const PLOTS = [
  { id: "flux_map", title: "Flux Map", kind: "image", domains: ["drive", "time", "beams", "tree"], empty: "No flux map yet. Compute the drive first." },
  { id: "foil_map", title: "Foil Map", kind: "image", domains: ["drive", "time", "beams", "tree"], empty: "No foil map yet. Assign the Backlighter foil role to a part, then compute the drive." },
  { id: "xray_image", title: "X-Ray Image", kind: "image", domains: ["drive", "time", "view"], empty: "No x-ray image yet. Choose View ▸ Render from current view in this pane (or Compute ▸ X-ray image from current view)." },
  { id: "time_chart", title: "Time Charts", kind: "chart", domains: ["time", "drive", "beams", "optimize", "tree"], empty: "" },
  { id: "rz", title: "r–z View", kind: "chart", domains: ["time", "drive", "beams", "tree"], empty: "" },
  { id: "diagnostics", title: "Diagnostics", kind: "chart", domains: ["time", "drive"], empty: "" },
  { id: "sweep_chart", title: "Placement Sweep", kind: "chart", domains: ["sweep"], empty: "" },
  { id: "slice", title: "1ω Slice", kind: "drawing", domains: ["talis"], empty: "No slice yet. Click a 1ω row in the TaLIS report first." },
  { id: "corridor", title: "Keep-Out Map", kind: "drawing", domains: ["review", "talis"], empty: "No keep-out map yet. Select Show keep-out map in Clearance properties." },
  { id: "roe_ports", title: "Port Map", kind: "drawing", domains: ["view"], empty: "No port map yet. Click Scan outages in the Beams properties first." },
] as const satisfies readonly PlotSpec[];

export type PlotId = (typeof PLOTS)[number]["id"];

export function plotSpec(id: PlotId): PlotSpec {
  return PLOTS.find((plot) => plot.id === id) as PlotSpec;
}

export function isPlotId(id: string): id is PlotId {
  return PLOTS.some((plot) => plot.id === id);
}

const PANEL_PREFIX = "plot:";

/** The dock panel id for a plot. Each plot has at most one panel. */
export function plotPanelId(id: PlotId): string {
  return PANEL_PREFIX + id;
}

/** The plot shown by a dock panel, or `null` for any other panel. */
export function panelPlot(panelId: string): PlotId | null {
  const id = panelId.startsWith(PANEL_PREFIX) ? panelId.slice(PANEL_PREFIX.length) : "";
  return isPlotId(id) ? id : null;
}

/**
 * The view state of a plot pane. The saved layout stores the state of a docked pane, and
 * a plot window receives the state in its address, so the state survives docking and
 * popping out.
 */
export interface PlotView {
  /** The selected chart or image. When unset, the Time Charts pane shows the session's current chart. */
  chart?: string;
  /** A logarithmic value axis or color scale. */
  log?: boolean;
  /** The names of the hidden drawing parts or chart series. */
  hidden?: string[];
  /** The image color map. */
  colormap?: string;
  /** The locked color range of an image. When unset, the range spans the values of each image. */
  range?: [number, number];
}

/** Parse a view state from JSON text. Invalid text returns the empty state. */
export function parsePlotView(text: string | null | undefined): PlotView {
  if (text === null || text === undefined || text === "") return {};
  try {
    const value: unknown = JSON.parse(text);
    if (typeof value !== "object" || value === null || Array.isArray(value)) return {};
    const { chart, log, hidden, colormap, range } = value as Record<string, unknown>;
    const view: PlotView = {};
    if (typeof chart === "string") view.chart = chart;
    if (typeof log === "boolean") view.log = log;
    if (Array.isArray(hidden)) view.hidden = hidden.filter((name): name is string => typeof name === "string");
    if (typeof colormap === "string") view.colormap = colormap;
    if (Array.isArray(range) && range.length === 2 && range.every((limit) => typeof limit === "number" && Number.isFinite(limit))) {
      view.range = [range[0] as number, range[1] as number];
    }
    return view;
  } catch {
    return {};
  }
}

/** The query string of a plot window address, which encodes the server endpoint, plot, and view state. */
export function plotWindowQuery(endpoint: { host: string; port: number; token: string }, id: PlotId, view: PlotView): string {
  const query = new URLSearchParams({ host: endpoint.host, port: String(endpoint.port), token: endpoint.token, plot: id });
  if (Object.keys(view).length > 0) query.set("view", JSON.stringify(view));
  return query.toString();
}

/** The plot and view state named in a plot window address, or `null` for the main window. */
export function plotWindowRequest(query: string): { id: PlotId; view: PlotView } | null {
  const q = new URLSearchParams(query);
  const id = q.get("plot") ?? "";
  return isPlotId(id) ? { id, view: parsePlotView(q.get("view")) } : null;
}
