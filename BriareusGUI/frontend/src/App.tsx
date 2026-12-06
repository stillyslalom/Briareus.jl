import { useEffect, useState } from "react";
import { useStore } from "zustand";
import { browserHost, desktopHost, HostContext, inDesktopWindow, suppressPageMenu, tauriApi, useHost, type Host } from "./host";
import { Session, SessionContext, useProperty, useSession } from "./session/session";
import { OverlayProvider } from "./shell/overlays";
import { Shell } from "./shell/Shell";
import { TimeBar } from "./timebar/TimeBar";

function StatusBar() {
  const session = useSession();
  const status = useProperty("status") ?? "";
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
      <span>{status}</span>
    </footer>
  );
}

function Workspace() {
  const session = useSession();
  const connection = useStore(session.store, (s) => s.connection);
  const reason = useStore(session.store, (s) => s.closedReason);
  const title = useProperty("title");
  const host = useHost();
  useEffect(() => {
    if (title !== undefined) host.setTitle(title);
  }, [title, host]);
  if (connection === "connecting") return <p className="notice">Connecting to the session server…</p>;
  return (
    <div className="workspace">
      {connection === "closed" && <div className="banner">The session ended{reason === "" ? "." : `: ${reason}.`}</div>}
      <main className="dock">
        <Shell />
      </main>
      <TimeBar />
      <StatusBar />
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
  return (
    <HostContext.Provider value={host}>
      <SessionContext.Provider value={session}>
        <OverlayProvider>
          <Workspace />
        </OverlayProvider>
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
