import { useCallback, useEffect, useState } from "react";
import { useStore } from "zustand";
import logo from "../src-tauri/icons/briareus.svg";
import { helpWindowRequest, onHelpTopic, openHelp, type HelpWindowRequest } from "./help/help";
import { HelpPanel } from "./help/HelpPanel";
import { browserHost, desktopHost, HostContext, inDesktopWindow, suppressPageMenu, tauriApi, useHost, type Host } from "./host";
import { plotSpec, plotWindowRequest, type PlotId, type PlotView } from "./plots/catalog";
import { requestDock } from "./plots/channel";
import { PlotPane, hasPlotPane } from "./plots/PlotPane";
import { Session, SessionContext, useProperty, useRows, useSession } from "./session/session";
import { elapsedText, useNow } from "./shell/busy";
import type { DockviewApi } from "dockview-react";
import { MenuBar } from "./shell/MenuBar";
import { addMessage, isErrorStatus, messageTime, type StatusMessage } from "./shell/messages";
import { OverlayProvider } from "./shell/overlays";
import { Shell } from "./shell/Shell";
import { TimeBar } from "./timebar/TimeBar";

/**
 * The calculations that run in the background. Each one shows its progress and elapsed
 * time, which is counted here from the start time so that it advances between updates
 * from the session.
 */
function BusyTasks() {
  const session = useSession();
  const tasks = useRows("busyModel");
  const now = useNow(tasks.length > 0);
  if (tasks.length === 0) return null;
  return (
    <span className="status-busy" role="status">
      <span className="spinner" aria-hidden="true" />
      {tasks.map((task) => (
        <span className="busy-task" key={task.id}>
          {task.label}
          {task.progress === "" ? "" : ` ${task.progress}`}, {elapsedText(now - task.started)}
          {task.cancel && (
            <button title="Cancel this calculation" onClick={() => void session.client.call("br_cancel_task", task.id)}>
              Cancel
            </button>
          )}
        </span>
      ))}
    </span>
  );
}

/** The recent status lines in full, newest first, in a panel above the status bar. */
function MessageList({ messages, onClose }: { messages: readonly StatusMessage[]; onClose: () => void }) {
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);
  return (
    <div className="messages" role="log" aria-label="Messages">
      <header>
        <strong>Messages</strong>
        <button type="button" title="Close the list (Esc)" onClick={onClose}>
          Close
        </button>
      </header>
      {messages.length === 0 ? (
        <p className="muted">No messages in this session</p>
      ) : (
        <ol>
          {messages.map((message, index) => (
            <li key={index} className={message.error ? "error" : undefined}>
              <span className="message-time">{messageTime(message.time)}</span>
              {message.error && <span className="message-mark">Error</span>}
              <span className="message-text">{message.text}</span>
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}

/**
 * The status bar shows the newest status line, in red for an error. A click on the line
 * opens the Messages list, which collects the session's status lines from the presenter's
 * `status` property.
 */
function StatusBar() {
  const session = useSession();
  const status = useProperty("status") ?? "";
  const canUndo = useProperty("canUndo") ?? false;
  const canRedo = useProperty("canRedo") ?? false;
  const [messages, setMessages] = useState<readonly StatusMessage[]>([]);
  const [open, setOpen] = useState(false);
  useEffect(() => {
    const add = (text: string | undefined) => {
      if (text !== undefined) setMessages((list) => addMessage(list, text, Date.now()));
    };
    add(session.store.getState().properties.status);
    return session.store.subscribe((state, previous) => {
      if (state.properties.status !== previous.properties.status) add(state.properties.status);
    });
  }, [session]);
  const close = useCallback(() => setOpen(false), []);
  return (
    <footer className="status">
      <button disabled={!canUndo} onClick={() => void session.client.call("br_undo")}>
        Undo
      </button>
      <button disabled={!canRedo} onClick={() => void session.client.call("br_redo")}>
        Redo
      </button>
      <BusyTasks />
      <button type="button" className={isErrorStatus(status) ? "status-text error" : "status-text"} title="Show the recent messages in full" aria-expanded={open} onClick={() => setOpen(!open)}>
        {status}
      </button>
      {open && <MessageList messages={messages} onClose={close} />}
    </footer>
  );
}

/** The main window's start screen, which is shown until the session connects. */
function Splash() {
  return (
    <div className="splash" role="status">
      <img src={logo} alt="" />
      <h1>Briareus</h1>
      <p>Starting the session…</p>
    </div>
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
  if (connection === "connecting") return <Splash />;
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

// The Help window shows the static Help topics and needs no session server. It opens at
// the topic in its address, and the main window sends each later topic.
function HelpWindow({ request }: { request: HelpWindowRequest }) {
  useEffect(() => {
    document.title = "Help, Briareus";
    if (inDesktopWindow()) suppressPageMenu();
    // F1 has no effect here, so the browser's Help page does not open in its place.
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "F1") event.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    openHelp(request.topic);
    const stop = onHelpTopic(request.session, openHelp);
    return () => {
      window.removeEventListener("keydown", onKey);
      stop();
    };
  }, [request]);
  return (
    <div className="help-window">
      <HelpPanel />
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
  // A plot window is identified by the `plot` parameter in its address.
  const plot = plotWindowRequest(window.location.search);
  if (session === null) return plot === null ? <Splash /> : null;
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
function SessionWindow() {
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
  if (start === null) {
    // The main window shows the start screen, and a plot window shows a plain line.
    return plotWindowRequest(window.location.search) === null ? <Splash /> : <p className="notice">Starting the session…</p>;
  }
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

/** Every window loads this page, and the address selects the window's role: Help, one plot, or the main window. */
export function App() {
  const [help] = useState(() => helpWindowRequest(window.location.search));
  return help === null ? <SessionWindow /> : <HelpWindow request={help} />;
}
