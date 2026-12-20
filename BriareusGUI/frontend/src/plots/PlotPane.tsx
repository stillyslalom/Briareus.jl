// A plot body with its bar. Dock panels and plot windows render the same component.

import { useCallback, useRef, useState, type ComponentType } from "react";
import { plotSpec, type PlotId, type PlotView } from "./catalog";
import { CorridorPlot, PortMapPlot, SlicePlot, type PlotBodyProps } from "./DrawingPlots";
import { DiagnosticsPlot, FluxMapPlot, FoilMapPlot, RZPlot, SweepPlot, TimeChartPlot, XrayImagePlot } from "./FigurePlots";
import { PlotChrome, type PlotActions, type PlotStatus } from "./PlotChrome";

const BODIES: Partial<Record<PlotId, ComponentType<PlotBodyProps>>> = {
  flux_map: FluxMapPlot,
  foil_map: FoilMapPlot,
  xray_image: XrayImagePlot,
  time_chart: TimeChartPlot,
  rz: RZPlot,
  diagnostics: DiagnosticsPlot,
  sweep_chart: SweepPlot,
  slice: SlicePlot,
  corridor: CorridorPlot,
  roe_ports: PortMapPlot,
};

/** Whether a pane exists for the plot. The plot menu lists only the plots that have one. */
export function hasPlotPane(id: PlotId): boolean {
  return BODIES[id] !== undefined;
}

export interface PlotPaneProps {
  id: PlotId;
  view: PlotView;
  setView: (view: PlotView) => void;
  placement: "docked" | "window";
  /** Move the plot to a separate window, or back to the main window. */
  move: () => void;
}

export function PlotPane({ id, view, setView, placement, move }: PlotPaneProps) {
  const spec = plotSpec(id);
  const actions = useRef<PlotActions>({});
  const [status, setStatus] = useState<PlotStatus>({ title: "", stale: false });
  const report = useCallback((next: PlotStatus) => setStatus((before) => (before.title === next.title && before.stale === next.stale ? before : next)), []);
  const Body = BODIES[id];
  return (
    <div className="plot-pane">
      <PlotChrome fileName={`briareus-${id.replaceAll("_", "-")}`} status={status} actions={actions} placement={placement} move={move} />
      {Body !== undefined && <Body view={view} setView={setView} actions={actions} report={report} empty={spec.empty} />}
    </div>
  );
}
