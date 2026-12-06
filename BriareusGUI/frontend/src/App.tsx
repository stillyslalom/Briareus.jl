import { useEffect, useState } from "react";
import { useStore } from "zustand";
import { endpointFromQuery } from "./session/client";
import { Session, SessionContext, useProperty, useSession } from "./session/session";
import { OverlayProvider } from "./shell/overlays";
import { Shell } from "./shell/Shell";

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
  useEffect(() => {
    if (title !== undefined) document.title = title;
  }, [title]);
  if (connection === "connecting") return <p className="notice">Connecting to the session server…</p>;
  return (
    <div className="workspace">
      {connection === "closed" && <div className="banner">The session ended{reason === "" ? "." : `: ${reason}.`}</div>}
      <main className="dock">
        <Shell />
      </main>
      <StatusBar />
    </div>
  );
}

export function App() {
  const [session, setSession] = useState<Session | null>(null);
  const endpoint = endpointFromQuery(window.location.search);
  const key = endpoint === null ? "" : `${endpoint.host}:${endpoint.port}:${endpoint.token}`;
  useEffect(() => {
    if (endpoint === null) return;
    const opened = new Session(endpoint);
    setSession(opened);
    return () => opened.close();
    // The endpoint's text identifies it, so a new object with the same text reuses the session.
  }, [key]);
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
    <SessionContext.Provider value={session}>
      <OverlayProvider>
        <Workspace />
      </OverlayProvider>
    </SessionContext.Provider>
  );
}
