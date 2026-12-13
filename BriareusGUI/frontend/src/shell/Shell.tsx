import {
  DockviewDefaultTab,
  DockviewReact,
  themeLight,
  type DockviewApi,
  type DockviewReadyEvent,
  type IDockviewHeaderActionsProps,
  type IDockviewPanelHeaderProps,
  type IDockviewPanelProps,
} from "dockview-react";
import "dockview-react/dist/styles/dockview.css";
import { useEffect, useRef, useState } from "react";
import { helpStore, onHelpReady, openHelp, requestedTopic, sendHelpTopic } from "../help/help";
import { HelpPanel } from "../help/HelpPanel";
import { useHost } from "../host";
import { Inspector } from "../inspector/Inspector";
import { BeamTable } from "../panels/BeamTable";
import { ModelTree } from "../panels/ModelTree";
import { useRequest, useSession } from "../session/session";
import { stepHistory } from "../timebar/TimeBar";
import { escapeTriad, stopTriad, toggleTriad } from "../viewport/triadStore";
import { escapeMeasure } from "../viewport/measure";
import { Viewport } from "../viewport/Viewport";
import { TransformPanel } from "../inspector/TransformPanel";
import { PLOTS, isPlotId, panelPlot, plotSpec, type PlotView } from "../plots/catalog";
import { onDockRequest } from "../plots/channel";
import { PlotPane, hasPlotPane } from "../plots/PlotPane";
import { ClearanceResults, DriveResults, OptimizeResults, SweepResults, TalisResults } from "../results/ResultPanes";
import { DiagnosticsResults, TimeResults } from "../results/TimePanes";
import { CadPrepPanel, RetunePanel } from "../inspector/ToolPanels";
import { CutPanel } from "../viewport/CutPanel";
import {
  addResultPanels,
  CAD_PREP_PANEL,
  CUT_PANEL,
  editingText,
  HELP_PANEL,
  RETUNE_PANEL,
  PANES,
  PLOT_COMPONENT,
  TRANSFORM_PANEL,
  UNCLOSABLE_PANELS,
  buildDefaultLayout,
  onLayoutReset,
  openPlot,
  openPlots,
  placeHeader,
  resetLayout,
  restoreLayout,
  shortcutAction,
  showFloatingPanel,
  showResults,
  toggleFocus,
  togglePane,
  type Pane,
} from "./layout";
import { useOverlays } from "./overlays";

const COMPONENTS = {
  viewport: () => <Viewport />,
  tree: () => <ModelTree />,
  properties: () => (
    <div className="pane-scroll">
      <Inspector />
    </div>
  ),
  beams: () => <BeamTable />,
  drive: ({ containerApi }: IDockviewPanelProps) => <DriveResults dock={containerApi} />,
  time: ({ containerApi }: IDockviewPanelProps) => <TimeResults dock={containerApi} />,
  diagnostics: ({ containerApi }: IDockviewPanelProps) => <DiagnosticsResults dock={containerApi} />,
  optimize: () => <OptimizeResults />,
  clearance: ({ containerApi }: IDockviewPanelProps) => <ClearanceResults dock={containerApi} />,
  sweep: ({ containerApi }: IDockviewPanelProps) => <SweepResults dock={containerApi} />,
  talis: ({ containerApi }: IDockviewPanelProps) => <TalisResults dock={containerApi} />,
  help: () => <HelpPanel />,
  transform: () => (
    <div className="pane-scroll">
      <TransformPanel />
    </div>
  ),
  retune: () => (
    <div className="pane-scroll">
      <RetunePanel />
    </div>
  ),
  cadprep: ({ api }: IDockviewPanelProps) => (
    <div className="pane-scroll">
      <CadPrepPanel onClose={() => api.close()} />
    </div>
  ),
  cut: () => (
    <div className="pane-scroll">
      <CutPanel />
    </div>
  ),
  [PLOT_COMPONENT]: DockedPlot,
};

// A plot in a dock panel. The panel parameters store the plot and its view state, so the
// saved layout restores both.
function DockedPlot({ api, params }: IDockviewPanelProps<{ plot?: string; view?: PlotView }>) {
  const host = useHost();
  const id = params.plot !== undefined && isPlotId(params.plot) && hasPlotPane(params.plot) ? params.plot : null;
  if (id === null) return null;
  const view = params.view ?? {};
  // Move the plot to a separate window, and close the panel only if the window opened.
  const popOut = () => void host.openPlotWindow(id, view, plotSpec(id).title).then((opened) => opened && api.close());
  return <PlotPane id={id} view={view} setView={(next) => api.updateParameters({ plot: id, view: next })} placement="docked" move={popOut} />;
}

// The panels that every layout contains and the results panes have no close button.
function Tab(props: IDockviewPanelHeaderProps) {
  return <DockviewDefaultTab {...props} hideClose={UNCLOSABLE_PANELS.includes(props.api.id)} />;
}

const PANE_NAMES: Record<Pane, string> = { left: "left pane", right: "right pane", bottom: "bottom pane" };
const PANE_KEYS: Record<Pane, string> = { left: "Ctrl+B", right: "Ctrl+I", bottom: "Ctrl+J" };
// The chevron points the way the pane moves: toward its edge to collapse, away to open.
const CHEVRON_TURN: Record<Pane, number> = { left: 0, right: 180, bottom: 270 };

// The plot menu button beside the 3D View tab. Selecting a plot opens it as a tab in that
// group, or activates its panel if the plot is already open.
function PlotMenu({ dock }: { dock: DockviewApi }) {
  const overlays = useOverlays();
  return (
    <button
      className="pane-toggle plot-add"
      title="Open a plot as a tab beside the 3D view"
      onClick={(event) => {
        const box = event.currentTarget.getBoundingClientRect();
        const open = openPlots(dock);
        const items = PLOTS.filter((plot) => hasPlotPane(plot.id)).map((plot) => ({ text: plot.title, checked: open.includes(plot.id), run: () => openPlot(dock, plot.id) }));
        overlays.openMenu(box.left, box.bottom + 2, items);
      }}
    >
      + Plot
    </button>
  );
}

// The buttons to the right of a group's tabs. The 3D view's group has the plot menu, and
// an edge pane has the button that collapses the pane to its strip or expands it.
function PaneActions({ api, containerApi, panels, location }: IDockviewHeaderActionsProps) {
  const [collapsed, setCollapsed] = useState(api.isCollapsed());
  useEffect(() => {
    setCollapsed(api.isCollapsed());
    const listener = api.onDidCollapsedChange((event) => setCollapsed(event.isCollapsed));
    return () => listener.dispose();
  }, [api]);
  if (panels.some((panel) => panel.id === "view3d")) return <PlotMenu dock={containerApi} />;
  if (location?.type !== "edge" || location.position === "top") return null;
  const pane = location.position;
  const turn = CHEVRON_TURN[pane] + (collapsed ? 180 : 0);
  return (
    <button
      className="pane-toggle"
      title={`${collapsed ? "Expand" : "Collapse"} the ${PANE_NAMES[pane]} (${PANE_KEYS[pane]})`}
      onClick={() => (collapsed ? api.expand() : api.collapse())}
    >
      <svg viewBox="0 0 12 12" width="12" height="12" style={{ transform: `rotate(${turn}deg)` }} aria-hidden="true">
        <path d="M7.5 2.5 4 6l3.5 3.5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </button>
  );
}

/**
 * The window's panes, with the 3D view in the center and the model tree, properties, and
 * results in collapsible panes at the left, right, and bottom. The layout is restored
 * from the store and saved to it after each change.
 */
export function Shell({ onDock }: { onDock?: (api: DockviewApi) => void }) {
  const session = useSession();
  const host = useHost();
  const store = host.layout;
  const port = host.endpoint?.port;
  const dock = useRef<DockviewApi | null>(null);
  // The panes that the focus mode collapsed, or `null` outside the focus mode.
  const focus = useRef<readonly Pane[] | null>(null);

  // Panels opened while the start-up layout is restored are not announced to screen
  // readers. Only changes made by the user are announced.
  const quiet = useRef(true);
  // The function that stores the layout shortly after a change.
  const saveLayout = useRef<() => void>(() => undefined);
  // Place each edge pane's header, and place it again and store the layout when the pane
  // collapses or expands. A layout reset creates new edge groups, which need new listeners.
  const watchPanes = (api: DockviewApi) => {
    for (const pane of PANES) {
      placeHeader(api, pane);
      api.getEdgeGroup(pane)?.onDidCollapsedChange(() => {
        placeHeader(api, pane);
        saveLayout.current();
      });
    }
  };
  const onReady = (event: DockviewReadyEvent) => {
    const api = event.api;
    dock.current = api;
    quiet.current = true;
    setTimeout(() => (quiet.current = false), 0);
    let timer: ReturnType<typeof setTimeout> | undefined;
    const save = () => {
      clearTimeout(timer);
      timer = setTimeout(() => store.save(JSON.stringify(api.toJSON())), 300);
    };
    saveLayout.current = save;
    if (!restoreLayout(api, store.load())) {
      buildDefaultLayout(api);
      // The default replaces a stored layout that was discarded.
      save();
    }
    // A layout saved by another version can contain a plot panel that this version does not support.
    for (const panel of [...api.panels]) {
      if (panel.api.component !== PLOT_COMPONENT) continue;
      const plot = panelPlot(panel.id);
      if (plot === null || !hasPlotPane(plot)) panel.api.close();
    }
    // Add results panes for the analyses that apply to the current design.
    addResultPanels(api, session.store.getState().properties.analyses);
    api.onDidLayoutChange(save);
    watchPanes(api);
    onDock?.(api);
  };
  // View ▸ Reset layout restores the default panes without a page reload.
  useEffect(
    () =>
      onLayoutReset(() => {
        const api = dock.current;
        if (api === null) return;
        focus.current = null;
        resetLayout(api, session.store.getState().properties.analyses);
        watchPanes(api);
        saveLayout.current();
      }),
    // `watchPanes` reads only refs, so the listener stays valid across renders.
    [session],
  );

  // An ⓘ and the presenter's Help command both raise the store's request number. Each
  // request opens the Help window, or focuses the open window and sends it the topic. The
  // Help panel floats over the panes only when no window can open, and it closes once a
  // window does.
  useRequest("helpRequest", (value) => openHelp(requestedTopic(value)));
  useEffect(
    () =>
      helpStore.subscribe((state, before) => {
        if (state.request === before.request) return;
        const showPanel = () => {
          if (dock.current !== null) showFloatingPanel(dock.current, HELP_PANEL);
        };
        void host.openHelpWindow(state.topic).then((opened) => {
          if (!opened) return showPanel();
          sendHelpTopic(port ?? 0, state.topic);
          dock.current?.getPanel(HELP_PANEL.id)?.api.close();
        }, showPanel);
      }),
    [host, port],
  );
  // A Help window that finished loading receives the newest requested topic, because a
  // request made during the load reached no listener.
  useEffect(
    () =>
      onHelpReady(port ?? 0, () => {
        const { topic, request } = helpStore.getState();
        if (request > 0) sendHelpTopic(port ?? 0, topic);
      }),
    [port],
  );
  // Open the flux map or the x-ray image as a tab when a command switches `driveView` to
  // it, so the plot never replaces the 3D view. The `driveView` value received at
  // connection is skipped, so reconnecting to a session does not open a tab.
  useEffect(
    () =>
      session.store.subscribe((state, before) => {
        const view = state.properties.driveView;
        if (before.connection !== "open" || view === before.properties.driveView || dock.current === null) return;
        if (view === "map") openPlot(dock.current, "flux_map");
        else if (view === "image") openPlot(dock.current, "xray_image");
      }),
    [session],
  );
  // Update the results panes when the applicable analyses change. For example, the TaLIS
  // pane is shown only for NIF beams.
  useEffect(
    () =>
      session.store.subscribe((state, before) => {
        const analyses = state.properties.analyses;
        if (analyses === before.properties.analyses || dock.current === null) return;
        addResultPanels(dock.current, analyses);
      }),
    [session],
  );
  // Dock a plot when its plot window sends a dock request.
  useEffect(() => {
    if (port === undefined) return;
    return onDockRequest(port, (request) => {
      if (dock.current !== null && hasPlotPane(request.id)) openPlot(dock.current, request.id, request.view);
    });
  }, [port]);
  // A command that starts an analysis can request the analysis's results pane.
  useRequest("resultsRequest", (key) => {
    if (dock.current !== null && key !== "") showResults(dock.current, key);
  });
  // The presenter requests a dialog by its name.
  useRequest("popupRequest", (name) => {
    if (dock.current === null) return;
    if (name === "transform") showFloatingPanel(dock.current, TRANSFORM_PANEL);
    else if (name === "retune") showFloatingPanel(dock.current, RETUNE_PANEL);
    else if (name.startsWith("cadprep")) showFloatingPanel(dock.current, CAD_PREP_PANEL);
  });
  // The HUD's cutaway menu and `request_cut_settings` open the cut settings.
  useRequest("cutSettingsRequest", (on) => {
    if (on === true && dock.current !== null) showFloatingPanel(dock.current, CUT_PANEL);
  });

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const api = dock.current;
      if (api === null) return;
      const editing = editingText(event.target);
      if (event.key === "Escape" && !editing && !event.defaultPrevented) {
        // Escape in the triad mode cancels a drag or ends the mode, and the selection stays.
        // In the measure tool, Escape ends the tool and clears the measurement.
        const endMeasure = () => void session.client.call("br_measure", false);
        if (!escapeTriad() && !escapeMeasure(session.store.getState().properties.measuring, endMeasure)) void session.client.call("br_select", "");
        return;
      }
      // G shows the placement triad on the selected part, or ends the mode on that part.
      if (event.key.toLowerCase() === "g" && !editing && !event.ctrlKey && !event.metaKey && !event.altKey) {
        const subject = session.store.getState().properties.triadSubject ?? "";
        if (subject !== "") toggleTriad(subject);
        else stopTriad();
        return;
      }
      // The bracket keys step the drive history back and forward.
      if ((event.key === "[" || event.key === "]") && !editing && !event.ctrlKey && !event.metaKey && !event.altKey) {
        if (stepHistory(session, event.key === "]" ? 1 : -1)) event.preventDefault();
        return;
      }
      const action = shortcutAction(event, editing);
      if (action === null) return;
      event.preventDefault();
      if (action === "focus") {
        focus.current = toggleFocus(api, focus.current);
      } else {
        // A pane toggled by hand ends the focus mode, so the mode never opens a pane later
        // that the user has since closed.
        focus.current = null;
        togglePane(api, action);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [session]);

  return (
    <DockviewReact
      className="shell"
      theme={themeLight}
      components={COMPONENTS}
      defaultTabComponent={Tab}
      rightHeaderActionsComponent={PaneActions}
      onReady={onReady}
      getAnnouncement={() => (quiet.current ? null : undefined)}
      // A floating panel is dragged by its tab bar, so no blank title bar is drawn above it.
      floatingGroupDragHandle="tabbar"
    />
  );
}
