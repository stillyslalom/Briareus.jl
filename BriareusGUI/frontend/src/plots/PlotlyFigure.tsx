// A Plotly figure for the charts and images. The library is imported dynamically when the
// first figure mounts, so a session that opens no chart or image never loads it. Plotly
// provides box zoom, pan, hover readouts, and image export.

import { useEffect, useImperativeHandle, useRef, type Ref } from "react";
import type { Figure } from "./figures";
import { axisReset, dataUrlBytes } from "./plotlyHelpers";

type PlotlyModule = typeof import("plotly.js");

let library: Promise<PlotlyModule> | null = null;

function loadPlotly(): Promise<PlotlyModule> {
  library ??= import("plotly.js-cartesian-dist-min").then((module) => module.default);
  return library;
}

const CONFIG: Partial<import("plotly.js").Config> = {
  displaylogo: false,
  // The plot bar's File menu handles image export, and the charts have no point selection.
  modeBarButtonsToRemove: ["toImage", "select2d", "lasso2d"],
  scrollZoom: true,
  doubleClick: "reset",
};

export interface FigureHandle {
  /** Return the figure as SVG text. */
  svg(): Promise<string | null>;
  /** Return the figure as a PNG image at twice the pane resolution. */
  png(): Promise<Blob | null>;
  /** Restore the initial axis ranges. */
  resetZoom(): void;
  /** Fit the axes to the full data extent. */
  autoscale(): void;
}

export interface FigureEvents {
  /** Called on a click in the plot area, with the x value of the nearest point. */
  click?: (x: number) => void;
  /** Called with the names of the hidden series after a legend click changes them. */
  hidden?: (names: string[]) => void;
}

export interface PlotlyFigureProps {
  figure: Figure;
  /**
   * A key that identifies the figure's content. Plotly preserves the zoom and the hidden
   * series while the key is unchanged, so a cursor move or a new time step does not reset
   * the view.
   */
  subject: string;
  events?: FigureEvents;
  handle?: Ref<FigureHandle>;
}

function isDisplayed(element: HTMLElement): boolean {
  return element.clientWidth > 0 && element.clientHeight > 0;
}

export function PlotlyFigure({ figure, subject, events, handle }: PlotlyFigureProps) {
  const box = useRef<HTMLDivElement | null>(null);
  const plotly = useRef<PlotlyModule | null>(null);
  const listening = useRef(false);
  const latest = useRef({ figure, events });
  latest.current = { figure, events };

  useEffect(() => {
    let current = true;
    void loadPlotly().then(async (Plotly) => {
      const element = box.current;
      if (!current || element === null) return;
      plotly.current = Plotly;
      const plot = await Plotly.react(element, figure.data, { ...figure.layout, autosize: true, uirevision: subject }, CONFIG);
      if (listening.current) return;
      listening.current = true;
      plot.on("plotly_click", (event) => {
        const x = Number(event.points[0]?.x);
        if (Number.isFinite(x)) latest.current.events?.click?.(x);
      });
      plot.on("plotly_restyle", () => {
        const data = (plot as unknown as { data: { name?: string; visible?: unknown }[] }).data;
        latest.current.events?.hidden?.(data.filter((trace) => trace.visible === "legendonly").map((trace) => trace.name ?? ""));
      });
    });
    return () => {
      current = false;
    };
  }, [figure, subject]);

  // Plotly sizes a figure only when it draws, so resize the figure whenever the pane size
  // changes. An inactive dock tab is not displayed and has zero size, and Plotly rejects a
  // resize of an element that is not displayed, so the observer skips that case. The
  // observer fires again when the tab is activated.
  useEffect(() => {
    const element = box.current;
    if (element === null) return;
    const observer = new ResizeObserver(() => {
      if (plotly.current === null || !listening.current || !isDisplayed(element)) return;
      // `Plots.resize` returns a promise, although its type declaration gives `void`.
      void Promise.resolve(plotly.current.Plots.resize(element) as unknown).catch(() => undefined);
    });
    observer.observe(element);
    return () => {
      observer.disconnect();
      plotly.current?.purge(element);
    };
  }, []);

  useImperativeHandle(
    handle,
    () => ({
      async svg() {
        const element = box.current;
        if (plotly.current === null || element === null) return null;
        const address = await plotly.current.toImage(element, { format: "svg", width: element.clientWidth, height: element.clientHeight });
        return decodeURIComponent(address.slice(address.indexOf(",") + 1));
      },
      async png() {
        const element = box.current;
        if (plotly.current === null || element === null) return null;
        const address = await plotly.current.toImage(element, { format: "png", width: element.clientWidth, height: element.clientHeight, scale: 2 });
        return new Blob([dataUrlBytes(address)], { type: "image/png" });
      },
      resetZoom() {
        if (plotly.current !== null && box.current !== null) void plotly.current.relayout(box.current, axisReset(latest.current.figure.layout, false));
      },
      autoscale() {
        if (plotly.current !== null && box.current !== null) void plotly.current.relayout(box.current, axisReset(latest.current.figure.layout, true));
      },
    }),
    [],
  );

  return <div className="plot-figure" ref={box} />;
}
