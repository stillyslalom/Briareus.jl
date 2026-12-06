// A session: the client of one session server together with the store that mirrors the
// presenter's state. The panels read the store and send commands through the client.

import { createContext, useContext } from "react";
import { useStore } from "zustand";
import type { ModelName, Properties, PropertyKey, RowModels, ViewMessage } from "../protocol";
import { SessionClient, type Endpoint } from "./client";
import { applyChanges, applyState, createSessionStore, type SessionStore } from "./store";

type ViewListener = (message: ViewMessage) => void;

export class Session {
  readonly store: SessionStore = createSessionStore();
  readonly client: SessionClient;
  private readonly viewListeners = new Set<ViewListener>();

  constructor(endpoint: Endpoint) {
    this.client = new SessionClient(endpoint, {
      state: (message) => this.store.setState((s) => applyState(s, message)),
      changes: (message) => this.store.setState((s) => applyChanges(s, message)),
      view: (message) => this.viewListeners.forEach((listener) => listener(message)),
      closed: (reason) => this.store.setState({ connection: "closed", closedReason: reason }),
    });
  }

  /** Listen for the server's commands to the 3D view. Returns the function that stops listening. */
  onView(listener: ViewListener): () => void {
    this.viewListeners.add(listener);
    return () => this.viewListeners.delete(listener);
  }

  close(): void {
    this.client.close();
  }
}

export const SessionContext = createContext<Session | null>(null);

export function useSession(): Session {
  const session = useContext(SessionContext);
  if (session === null) throw new Error("no session is open");
  return session;
}

/** A property of the presenter, or `undefined` before the state message arrives. */
export function useProperty<K extends PropertyKey>(key: K): Properties[K] | undefined {
  return useStore(useSession().store, (s) => s.properties[key]);
}

const NO_ROWS: readonly never[] = [];

/** The rows of a presenter model. */
export function useRows<M extends ModelName>(model: M): readonly RowModels[M][] {
  return useStore(useSession().store, (s) => (s.rows[model] as RowModels[M][] | undefined) ?? NO_ROWS);
}
