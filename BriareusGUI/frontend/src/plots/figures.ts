// Figure builders for the charts and images. Each function converts a plot payload
// (`Controllers.time_chart`, `sweep_chart`, `flux_map`, and the images) to the traces and
// layout that Plotly draws. The functions return plain data and do not import Plotly.

import { colormapColor } from "../viewport/colormaps";

export interface ChartSeries {
  label: string;
  x: number[];
  y: (number | null)[];
  color: string;
  style: "solid" | "dash" | "dot";
  width?: number;
}

export interface ChartAxis {
  label: string;
  series: ChartSeries[];
}

/** A chart payload: series on the left axis and on an optional right axis, with a shared x axis. */
export interface ChartPayload {
  chart: string;
  title: string;
  xlabel: string;
  left: ChartAxis;
  right: ChartAxis | null;
  /** The x value of the cursor line, or `null` when the chart has no cursor. */
  cursor: number | null;
  /** The message to show when the chart has no series, or "". */
  empty: string;
  /** "log" when the left axis is logarithmic. */
  scale?: string;
}

/** An image or map payload, with `values[j][i]` at `(x[i], y[j])`. */
export interface ImagePayload {
  x: number[];
  y: number[];
  values: (number | null)[][];
  title: string;
  unit?: string;
  xlabel?: string;
  ylabel?: string;
  /** The flux map kind. A "capsule" map has the azimuth on x and the polar angle on y. */
  kind?: string;
  /** The region with signal as `x0, x1, y0, y1`, used as the initial view. `null` shows the whole image. */
  window?: number[] | null;
}

export type Trace = Record<string, unknown>;
export type Layout = Record<string, unknown>;

export interface Figure {
  data: Trace[];
  layout: Layout;
}

const FONT = { family: "Inter Variable, Inter, sans-serif", size: 12, color: "#1c2026" };
const GRID = "#e4e7ec";
const CURSOR = "#6a7280";

const axis = (title: string, more: Record<string, unknown> = {}) => ({
  title: { text: title, standoff: 6 },
  gridcolor: GRID,
  zeroline: false,
  linecolor: "#aab0ba",
  ticks: "outside",
  automargin: true,
  exponentformat: "power",
  ...more,
});

export interface ChartOptions {
  /** Use logarithmic value axes. A chart with `scale: "log"` is always logarithmic. */
  log?: boolean;
  /** The labels of the hidden series. */
  hidden?: readonly string[];
}

/**
 * Build a chart figure that draws one line per series and a vertical line at the cursor,
 * and that overlays a right axis when the payload has one. A hidden series remains in the legend, and
 * clicking its legend entry shows it again.
 */
export function chartFigure(chart: ChartPayload, options: ChartOptions = {}): Figure {
  const hidden = options.hidden ?? [];
  const log = options.log === true || chart.scale === "log";
  const trace = (series: ChartSeries, side: "y" | "y2"): Trace => ({
    type: "scatter",
    mode: "lines",
    name: series.label,
    x: series.x,
    y: series.y,
    yaxis: side,
    line: { color: series.color, dash: series.style, width: series.width ?? 1.6 },
    visible: hidden.includes(series.label) ? "legendonly" : true,
  });
  const data = [...chart.left.series.map((s) => trace(s, "y")), ...(chart.right?.series ?? []).map((s) => trace(s, "y2"))];
  const layout: Layout = {
    font: FONT,
    margin: { l: 56, r: chart.right === null ? 16 : 56, t: 10, b: 44 },
    paper_bgcolor: "#ffffff",
    plot_bgcolor: "#ffffff",
    hovermode: "x unified",
    showlegend: data.length > 0,
    legend: { orientation: "h", x: 0, y: 1, yanchor: "bottom" },
    xaxis: axis(chart.xlabel),
    yaxis: axis(chart.left.label, log ? { type: "log" } : {}),
    shapes:
      chart.cursor === null
        ? []
        : [{ type: "line", xref: "x", yref: "paper", x0: chart.cursor, x1: chart.cursor, y0: 0, y1: 1, line: { color: CURSOR, width: 1, dash: "dot" } }],
  };
  if (chart.right !== null) layout.yaxis2 = axis(chart.right.label, { overlaying: "y", side: "right", showgrid: false, ...(log ? { type: "log" } : {}) });
  if (chart.chart === "rz") {
    layout.hovermode = "closest";
    layout.xaxis = axis(chart.xlabel, { constrain: "domain" });
    layout.yaxis = axis(chart.left.label, { scaleanchor: "x", scaleratio: 1, constrain: "domain", rangemode: "tozero" });
    for (const line of data) {
      line.uid = line.name;
      line.hovertemplate = "z = %{x:.3f} mm<br>r = %{y:.3f} mm<extra>%{fullData.name}</extra>";
    }
  }
  return { data, layout };
}

/** A Plotly color scale sampled from a 3D-view color map at `stops` evenly spaced fractions. */
export function colorscale(name: string, stops = 33): [number, string][] {
  const rgb = new Float32Array(3);
  const byte = (v: number) => Math.round(Math.min(1, Math.max(0, v)) * 255);
  return Array.from({ length: stops }, (_, k): [number, string] => {
    const fraction = k / (stops - 1);
    colormapColor(name, fraction, rgb, 0);
    return [fraction, `rgb(${byte(rgb[0])},${byte(rgb[1])},${byte(rgb[2])})`];
  });
}

/**
 * The minimum and maximum finite values of an image, or `null` when the image has none.
 * With `positive`, only values above zero count.
 */
export function valueRange(values: readonly (readonly (number | null)[])[], positive = false): [number, number] | null {
  let lo = Infinity;
  let hi = -Infinity;
  for (const row of values) {
    for (const v of row) {
      if (v === null || !Number.isFinite(v) || (positive && v <= 0)) continue;
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
  }
  return lo <= hi ? [lo, hi] : null;
}

export interface ImageOptions {
  /** Color by the base-10 logarithm of the value. Zero and negative values are left blank. */
  log?: boolean;
  colormap?: string;
  /** The color range. When unset, the range spans the image values. */
  range?: [number, number] | null;
}

/**
 * Build an image figure: a heat map with a color bar. An image in mm has a 1:1 aspect
 * ratio, and a capsule map over two angles fills the pane. On a logarithmic scale, the
 * heat map colors the base-10 logarithm of the positive values, and the color bar labels
 * each decade as a power of ten.
 */
export function imageFigure(image: ImagePayload, options: ImageOptions = {}): Figure {
  const log = options.log === true;
  const z = log ? image.values.map((row) => row.map((v) => (v !== null && v > 0 ? Math.log10(v) : null))) : image.values;
  const range = options.range ?? valueRange(image.values, log);
  const limits = range === null ? {} : { zmin: log ? Math.log10(range[0]) : range[0], zmax: log ? Math.log10(range[1]) : range[1] };
  const angles = image.kind === "capsule";
  const data: Trace[] = [
    {
      type: "heatmap",
      x: image.x,
      y: image.y,
      z,
      ...limits,
      colorscale: colorscale(options.colormap ?? "inferno"),
      hoverongaps: false,
      colorbar: {
        title: { text: image.unit ?? "", side: "right" },
        thickness: 14,
        len: 0.9,
        // Plotly's default labels use SI prefixes, which read 3.5 × 10¹⁴ as "350T".
        exponentformat: "power",
        ...(log ? { tickprefix: "10<sup>", ticksuffix: "</sup>", dtick: 1 } : {}),
      },
    },
  ];
  const w = Array.isArray(image.window) && image.window.length === 4 ? image.window : null;
  const layout: Layout = {
    font: FONT,
    margin: { l: 56, r: 16, t: 10, b: 44 },
    paper_bgcolor: "#ffffff",
    plot_bgcolor: "#ffffff",
    xaxis: axis(image.xlabel ?? "x (mm)", { showgrid: false, ...(w !== null ? { range: [w[0], w[1]] } : {}) }),
    yaxis: axis(image.ylabel ?? "y (mm)", {
      showgrid: false,
      ...(angles ? {} : { scaleanchor: "x", scaleratio: 1 }),
      ...(w !== null ? { range: [w[2], w[3]] } : {}),
    }),
  };
  return { data, layout };
}
