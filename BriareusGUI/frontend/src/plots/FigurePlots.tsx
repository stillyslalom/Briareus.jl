// Plotly draws these plot panes. The flux map and the x-ray image are heat maps, and the
// time charts, diagnostics, and placement sweep are line charts. Each pane requests its
// payload from the session server and requests it again when the plot's domains change.

import { useLayoutEffect, useMemo, useRef, type ReactNode } from "react";
import type { PlotName } from "../protocol";
import { useProperty, useRows, useSession } from "../session/session";
import type { MenuItem } from "../shell/overlays";
import { plotSpec, type PlotId } from "./catalog";
import { useReport, type PlotBodyProps } from "./DrawingPlots";
import { chartFigure, imageFigure, valueRange, type ChartPayload, type ImagePayload } from "./figures";
import { imageKey, parseImageKey } from "./imageKeys";
import { PlotlyFigure, type FigureHandle } from "./PlotlyFigure";
import { usePlot, type PlotOptions } from "./usePlot";

/** The charts available in the Time Charts pane, in button order. */
export const TIME_CHART_CHOICES = [
  ["pulses", "Pulses"],
  ["drive", "Drive"],
  ["cbet", "CBET"],
  ["bubble", "Bubble"],
  ["rocket", "Rocket"],
  ["energy", "Energy"],
  ["irradiance", "Irradiance"],
  ["retune", "Retune"],
] as const;

const COLORMAPS = [
  ["inferno", "Inferno"],
  ["RdBu", "Red to blue"],
] as const;

const STALE = "(out of date";

// The text shown in place of a figure: the server's reason for an empty plot, a request
// error, or a loading notice.
function Message({ text }: { text: string }) {
  return (
    <div className="plot-drawing">
      <p className="plot-empty">{text}</p>
    </div>
  );
}

interface ChartBodyProps extends PlotBodyProps {
  id: PlotId;
  name: PlotName;
  options: PlotOptions;
  /** The handler for a click at an x value. Omit it for a chart without a click action. */
  click?: (x: number, chart: ChartPayload) => void;
  /** The selector row above the chart. */
  header?: ReactNode;
  /** Extra View menu items for this pane. */
  viewItems?: MenuItem[];
}

function ChartBody({ id, name, options, click, header, viewItems, view, setView, actions, report }: ChartBodyProps) {
  const { data, error } = usePlot<ChartPayload>(name, options, plotSpec(id).domains);
  const figure = useMemo(() => (data === null ? null : chartFigure(data, { log: view.log, hidden: view.hidden })), [data, view.log, view.hidden]);
  const handle = useRef<FigureHandle | null>(null);
  const hasFigure = figure !== null && figure.data.length > 0;
  useReport(report, data?.title ?? "", data?.title.includes(STALE) ?? false);
  useLayoutEffect(() => {
    actions.current = {
      svg: hasFigure ? () => handle.current?.svg() ?? null : undefined,
      png: hasFigure ? () => handle.current?.png() ?? Promise.resolve(null) : undefined,
      resetZoom: hasFigure ? () => handle.current?.resetZoom() : undefined,
      exported: () => (hasFigure ? { name, key: options.chart } : null),
      viewItems: () => id === "rz" ? [] : [
        // A chart with `scale: "log"` is always logarithmic, so the item is checked and disabled.
        { text: "Logarithmic axis", checked: view.log === true || data?.scale === "log", enabled: data?.scale !== "log", run: () => setView({ ...view, log: !view.log }) },
        ...(viewItems ?? []),
      ],
    };
  });
  const events = useMemo(
    () => ({
      click: click === undefined || data === null ? undefined : (x: number) => click(x, data),
      hidden: (names: string[]) => setView({ ...view, hidden: names }),
    }),
    [click, data, setView, view],
  );
  return (
    <div className="plot-column">
      {header}
      {error !== "" ? (
        <Message text={error} />
      ) : data === null ? (
        <Message text="Loading chart…" />
      ) : !hasFigure ? (
        <Message text={data.empty} />
      ) : (
        <PlotlyFigure figure={figure} subject={`${name}:${data.chart}`} events={events} handle={handle} />
      )}
    </div>
  );
}

function Choices({ choices, value, choose }: { choices: readonly (readonly [string, string])[]; value: string; choose: (key: string) => void }) {
  return (
    <div className="plot-choices">
      {choices.map(([key, label]) => (
        <button key={key} className={key === value ? "chosen" : ""} onClick={() => choose(key)}>
          {label}
        </button>
      ))}
    </div>
  );
}

// Clicking a time chart moves the session's time cursor. The handler is undefined until a
// drive history exists.
function useTimeClick(): ((x: number) => void) | undefined {
  const session = useSession();
  const hasHistory = useProperty("timeHasHistory") ?? false;
  return useMemo(() => (hasHistory ? (x: number) => void session.client.call("br_time_at", String(x)).catch(() => undefined) : undefined), [hasHistory, session]);
}

export function TimeChartPlot(props: PlotBodyProps) {
  const shown = useProperty("timeChart") ?? "drive";
  // Until the user selects a chart in this pane, the pane shows the session's current chart.
  const chart = props.view.chart ?? (TIME_CHART_CHOICES.some(([key]) => key === shown) ? shown : "drive");
  const click = useTimeClick();
  const options = useMemo(() => ({ chart }), [chart]);
  return (
    <ChartBody
      {...props}
      id="time_chart"
      name="time_chart"
      options={options}
      click={click}
      header={<Choices choices={TIME_CHART_CHOICES} value={chart} choose={(key) => props.setView({ ...props.view, chart: key, hidden: [] })} />}
    />
  );
}

const WAVEFORMS = "waveforms";

export function DiagnosticsPlot(props: PlotBodyProps) {
  const images = useRows("diagImageModel");
  const click = useTimeClick();
  const chosen = parseImageKey(props.view.chart);
  // Fall back to the waveforms when the selected image is no longer available, for example
  // after a history rerun without its imager.
  const image = chosen !== null && images.some((row) => row.id === chosen.id && row.frame === chosen.frame) ? chosen : null;
  const choices = useMemo(() => [[WAVEFORMS, "Waveforms"] as const, ...images.map((row) => [imageKey(row.id, row.frame), row.label] as const)], [images]);
  const header = (
    <Choices choices={choices} value={image === null ? WAVEFORMS : imageKey(image.id, image.frame)} choose={(key) => props.setView({ ...props.view, chart: key === WAVEFORMS ? undefined : key, hidden: [] })} />
  );
  const waveforms = useMemo(() => ({ chart: "diagnostics" }), []);
  if (image !== null) return <ImageBody {...props} id="diagnostics" name="diagnostic_image" options={image} header={header} />;
  return <ChartBody {...props} id="diagnostics" name="time_chart" options={waveforms} click={click} header={header} />;
}

export function RZPlot(props: PlotBodyProps) {
  const options = useMemo(() => ({}), []);
  const readouts = useProperty("timeReadouts") ?? [];
  const header = readouts.length > 0 && (
    <div className="rz-readouts">
      {readouts.map((text) => <span key={text}>{text}</span>)}
    </div>
  );
  return <ChartBody {...props} id="rz" name="rz" options={options} header={header} />;
}

export function SweepPlot(props: PlotBodyProps) {
  const session = useSession();
  // Clicking the chart selects the nearest sweep step, and the 3D view then shows that
  // step as a ghost.
  const click = useMemo(
    () => (x: number, chart: ChartPayload) => {
      const steps = (chart.left.series[0] ?? chart.right?.series[0])?.x ?? [];
      let nearest = -1;
      steps.forEach((value, k) => {
        if (nearest < 0 || Math.abs(value - x) < Math.abs(steps[nearest] - x)) nearest = k;
      });
      if (nearest >= 0) void session.client.call("br_sw_select", nearest + 1).catch(() => undefined);
    },
    [session],
  );
  const options = useMemo(() => ({}), []);
  return <ChartBody {...props} id="sweep_chart" name="sweep_chart" options={options} click={click} />;
}

interface ImageBodyProps extends PlotBodyProps {
  id: PlotId;
  name: PlotName;
  options: PlotOptions;
  header?: ReactNode;
  viewItems?: MenuItem[];
}

function ImageBody({ id, name, options, header, viewItems, view, setView, actions, report, empty }: ImageBodyProps) {
  const { data, error, pending } = usePlot<ImagePayload>(name, options, plotSpec(id).domains);
  const figure = useMemo(
    () => (data === null ? null : imageFigure(data, { log: view.log, colormap: view.colormap, range: view.range })),
    [data, view.log, view.colormap, view.range],
  );
  const handle = useRef<FigureHandle | null>(null);
  const unit = data?.unit ?? "";
  useReport(report, data === null ? "" : unit === "" ? data.title : `${data.title}, ${unit}`, data?.title.includes(STALE) ?? false);
  useLayoutEffect(() => {
    const has = figure !== null;
    actions.current = {
      svg: has ? () => handle.current?.svg() ?? null : undefined,
      png: has ? () => handle.current?.png() ?? Promise.resolve(null) : undefined,
      resetZoom: has ? () => handle.current?.resetZoom() : undefined,
      autoscale: has ? () => handle.current?.autoscale() : undefined,
      exported: () => (has ? { name, key: options.id, frame: options.frame } : null),
      viewItems: () => [
        { text: "Logarithmic color scale", checked: view.log === true, run: () => setView({ ...view, log: !view.log, range: undefined }) },
        {
          // Locking stores the current image's range and applies it to later images, such as other history steps.
          text: "Lock color range",
          checked: view.range !== undefined,
          enabled: data !== null,
          run: () => setView({ ...view, range: view.range !== undefined || data === null ? undefined : (valueRange(data.values, view.log === true) ?? undefined) }),
        },
        null,
        ...COLORMAPS.map(([key, label]) => ({ text: label, checked: (view.colormap ?? "inferno") === key, run: () => setView({ ...view, colormap: key }) })),
        ...(viewItems !== undefined ? [null, ...viewItems] : []),
      ],
    };
  });
  // The zoom persists across history steps and resets when the image kind, imager, or frame changes.
  const subject = `${name}:${options.id ?? ""}:${options.frame ?? 0}:${data?.kind ?? ""}`;
  return (
    <div className="plot-column">
      {header}
      {error !== "" ? <Message text={error} /> : figure === null ? <Message text={pending ? "Loading image…" : empty} /> : <PlotlyFigure figure={figure} subject={subject} handle={handle} />}
    </div>
  );
}

const NO_OPTIONS: PlotOptions = {};

export function FluxMapPlot(props: PlotBodyProps) {
  // The server gives the reason for a missing map, such as a drive without an observed part.
  const reason = useProperty("fluxMapEmpty") ?? "";
  return <ImageBody {...props} empty={reason === "" ? props.empty : reason} id="flux_map" name="flux_map" options={NO_OPTIONS} />;
}

export function FoilMapPlot(props: PlotBodyProps) {
  return <ImageBody {...props} id="foil_map" name="foil_map" options={NO_OPTIONS} />;
}

export function XrayImagePlot(props: PlotBodyProps) {
  const session = useSession();
  const viewItems = useMemo<MenuItem[]>(() => [{ text: "Render from current view", run: () => void session.client.call("br_xray_image").catch(() => undefined) }], [session]);
  return <ImageBody {...props} id="xray_image" name="xray_image" options={NO_OPTIONS} viewItems={viewItems} />;
}
