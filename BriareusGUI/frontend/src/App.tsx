import { useEffect, useState } from "react";
import { useStore } from "zustand";
import { browserHost, desktopHost, HostContext, inDesktopWindow, suppressPageMenu, tauriApi, useHost, type Host } from "./host";
import { plotSpec, plotWindowRequest, type PlotId, type PlotView } from "./plots/catalog";
import { requestDock } from "./plots/channel";
import { PlotPane, hasPlotPane } from "./plots/PlotPane";
import { Session, SessionContext, useProperty, useSession } from "./session/session";
import type { DockviewApi } from "dockview-react";
import { MenuBar } from "./shell/MenuBar";
import { OverlayProvider } from "./shell/overlays";
import { Shell } from "./shell/Shell";
import { TimeBar } from "./timebar/TimeBar";

function StatusBar() {
  const session = useSession();
  const status = useProperty("status") ?? "";
  const busy = useProperty("busy") ?? "";
  const canUndo = useProperty("canUndo") ?? false;
  const canRedo = useProperty("canRedo") ?? false;
  return (
    <footer className="status">
      <button disabled={!canUndo} onClick={() => void session.client.call("br_undo")}>
        Undo
      </button>
      <button disabled={!canRedo} onClick={() => void session.client.call("br_redo")}>
        Redo
      </button>
      {/* The analyses that run in the background. */}
      {busy !== "" && (
        <span className="status-busy" title="Stop these analyses with Compute ▸ Cancel running analyses">
          <span className="spinner" aria-hidden="true" />
          {busy}
        </span>
      )}
      <span className="status-text" title={status}>
        {status}
      </span>
    </footer>
  );
}

function Workspace() {
  const session = useSession();
  const connection = useStore(session.store, (s) => s.connection);
  const reason = useStore(session.store, (s) => s.closedReason);
  const title = useProperty("title");
  const host = useHost();
  const [dock, setDock] = useState<DockviewApi | null>(null);
  useEffect(() => {
    if (title !== undefined) host.setTitle(title);
  }, [title, host]);
  if (connection === "connecting") return <p className="notice">Connecting to the session server…</p>;
  return (
    <div className="workspace">
      {connection === "closed" && <div className="banner">The session ended{reason === "" ? "." : `: ${reason}.`}</div>}
      <MenuBar dock={dock} />
      <main className="dock">
        <Shell onDock={setDock} />
      </main>
      <TimeBar />
      <StatusBar />
    </div>
  );
}

// A window that shows a single plot. The plot updates with the session exactly as a docked
// pane does, and *Dock back* returns it to the main window with its view state.
function PlotWindow({ id, view: first }: { id: PlotId; view: PlotView }) {
  const session = useSession();
  const host = useHost();
  const connection = useStore(session.store, (s) => s.connection);
  const [view, setView] = useState(first);
  useEffect(() => host.setTitle(`${plotSpec(id).title}, Briareus`), [host, id]);
  if (connection === "connecting") return <p className="notice">Connecting to the session server…</p>;
  const dockBack = () => {
    if (host.endpoint !== null) requestDock(host.endpoint.port, { id, view });
    host.closeWindow();
  };
  return (
    <div className="plot-window">
      {connection === "closed" && <div className="banner">The session ended. This plot shows its last state.</div>}
      <PlotPane id={id} view={view} setView={setView} placement="window" move={dockBack} />
    </div>
  );
}

/** The page once its host is known: the session and the workspace, or why there is none. */
function Hosted({ host }: { host: Host }) {
  const [session, setSession] = useState<Session | null>(null);
  const endpoint = host.endpoint;
  useEffect(() => {
    if (endpoint === null) return;
    const opened = new Session(endpoint);
    setSession(opened);
    return () => opened.close();
  }, [endpoint]);
  if (endpoint === null) {
    return (
      <p className="notice">
        This page needs a session server. Start one with <code>briareus serve</code>, and open this page with the
        server's <code>port</code> and <code>token</code> as query parameters.
      </p>
    );
  }
  if (session === null) return null;
  // A plot window is identified by the `plot` parameter in its address.
  const plot = plotWindowRequest(window.location.search);
  return (
    <HostContext.Provider value={host}>
      <SessionContext.Provider value={session}>
        <OverlayProvider>{plot !== null && hasPlotPane(plot.id) ? <PlotWindow id={plot.id} view={plot.view} /> : <Workspace />}</OverlayProvider>
      </SessionContext.Provider>
    </HostContext.Provider>
  );
}

type Start = { host: Host } | { error: string } | null;

/**
 * In a browser the host is known immediately. In the desktop window the host is known
 * once the shell's session server listens, which takes a while for a server that Julia
 * starts from a checkout.
 */
export function App() {
  const [start, setStart] = useState<Start>(() => (inDesktopWindow() ? null : { host: browserHost(window.location.search) }));
  useEffect(() => {
    if (!inDesktopWindow()) return;
    let current = true;
    suppressPageMenu();
    tauriApi()
      .then(desktopHost)
      .then(
        (host) => current && setStart({ host }),
        (error: unknown) => current && setStart({ error: error instanceof Error ? error.message : String(error) }),
      );
    return () => {
      current = false;
    };
  }, []);
  if (start === null) return <p className="notice">Starting the session server…</p>;
  if ("error" in start) {
    return (
      <div className="notice">
        <p>The session server did not start.</p>
        <pre>{start.error}</pre>
      </div>
    );
  }
  return <Hosted host={start.host} />;
}
