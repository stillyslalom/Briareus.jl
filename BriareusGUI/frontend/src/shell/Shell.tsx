import {
  DockviewDefaultTab,
  DockviewReact,
  themeLight,
  type DockviewApi,
  type DockviewReadyEvent,
  type IDockviewHeaderActionsProps,
  type IDockviewPanelHeaderProps,
} from "dockview-react";
import "dockview-react/dist/styles/dockview.css";
import { useEffect, useRef, useState } from "react";
import { helpStore, openHelp, requestedTopic } from "../help/help";
import { HelpPanel } from "../help/HelpPanel";
import { useHost } from "../host";
import { Inspector } from "../inspector/Inspector";
import { BeamTable } from "../panels/BeamTable";
import { ModelTree } from "../panels/ModelTree";
import { useRequest, useSession } from "../session/session";
import { stepHistory } from "../timebar/TimeBar";
import { escapeTriad, stopTriad, toggleTriad } from "../viewport/triadStore";
import { Viewport } from "../viewport/Viewport";
import { TransformPanel } from "../inspector/TransformPanel";
import { FIXED_PANELS, HELP_PANEL, PANES, TRANSFORM_PANEL, buildDefaultLayout, placeHeader, restoreLayout, shortcutAction, showFloatingPanel, toggleFocus, togglePane, type Pane } from "./layout";

const COMPONENTS = {
  viewport: () => <Viewport />,
  tree: () => <ModelTree />,
  properties: () => (
    <div className="pane-scroll">
      <Inspector />
    </div>
  ),
  beams: () => <BeamTable />,
  help: () => <HelpPanel />,
  transform: () => (
    <div className="pane-scroll">
      <TransformPanel />
    </div>
  ),
};

// The panels that every layout holds have no close button.
function Tab(props: IDockviewPanelHeaderProps) {
  return <DockviewDefaultTab {...props} hideClose={(FIXED_PANELS as readonly string[]).includes(props.api.id)} />;
}

const PANE_NAMES: Record<Pane, string> = { left: "left pane", right: "right pane", bottom: "bottom pane" };
const PANE_KEYS: Record<Pane, string> = { left: "Ctrl+B", right: "Ctrl+I", bottom: "Ctrl+J" };
// The chevron points the way the pane moves: toward its edge to collapse, away to open.
const CHEVRON_TURN: Record<Pane, number> = { left: 0, right: 180, bottom: 270 };

// The button in an edge pane's header that collapses the pane to its strip or opens it.
function PaneActions({ api, location }: IDockviewHeaderActionsProps) {
  const [collapsed, setCollapsed] = useState(api.isCollapsed());
  useEffect(() => {
    setCollapsed(api.isCollapsed());
    const listener = api.onDidCollapsedChange((event) => setCollapsed(event.isCollapsed));
    return () => listener.dispose();
  }, [api]);
  if (location?.type !== "edge" || location.position === "top") return null;
  const pane = location.position;
  const turn = CHEVRON_TURN[pane] + (collapsed ? 180 : 0);
  return (
    <button
      className="pane-toggle"
      title={`${collapsed ? "Open" : "Collapse"} the ${PANE_NAMES[pane]} (${PANE_KEYS[pane]})`}
      onClick={() => (collapsed ? api.expand() : api.collapse())}
    >
      <svg viewBox="0 0 12 12" width="12" height="12" style={{ transform: `rotate(${turn}deg)` }} aria-hidden="true">
        <path d="M7.5 2.5 4 6l3.5 3.5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </button>
  );
}

function editingText(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  return target.isContentEditable || target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT";
}

/**
 * The window's panes: the 3D view in the center, and the model tree, the properties, and
 * the results in collapsible panes at the left, right, and bottom. The layout is restored
 * from the store and saved to it after each change.
 */
export function Shell() {
  const session = useSession();
  const store = useHost().layout;
  const dock = useRef<DockviewApi | null>(null);
  // The panes that the focus mode collapsed, or `null` outside the focus mode.
  const focus = useRef<readonly Pane[] | null>(null);

  const onReady = (event: DockviewReadyEvent) => {
    const api = event.api;
    dock.current = api;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const save = () => {
      clearTimeout(timer);
      timer = setTimeout(() => store.save(JSON.stringify(api.toJSON())), 300);
    };
    if (!restoreLayout(api, store.load())) {
      buildDefaultLayout(api);
      // The default replaces a stored layout that was discarded.
      save();
    }
    api.onDidLayoutChange(save);
    for (const pane of PANES) {
      placeHeader(api, pane);
      api.getEdgeGroup(pane)?.onDidCollapsedChange(() => {
        placeHeader(api, pane);
        save();
      });
    }
  };

  // An ⓘ and the presenter's Help command both raise the store's request number, which
  // shows the Help panel.
  useRequest("helpRequest", (value) => openHelp(requestedTopic(value)));
  useEffect(
    () =>
      helpStore.subscribe((state, before) => {
        if (state.request !== before.request && dock.current !== null) showFloatingPanel(dock.current, HELP_PANEL);
      }),
    [],
  );
  // The presenter asks for a dialog by its name.
  useRequest("popupRequest", (name) => {
    if (name === "transform" && dock.current !== null) showFloatingPanel(dock.current, TRANSFORM_PANEL);
  });

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const api = dock.current;
      if (api === null) return;
      const editing = editingText(event.target);
      if (event.key === "Escape" && !editing && !event.defaultPrevented) {
        // Escape in the triad mode cancels a drag or ends the mode, and the selection stays.
        if (!escapeTriad()) void session.client.call("br_select", "");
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
    />
  );
}
