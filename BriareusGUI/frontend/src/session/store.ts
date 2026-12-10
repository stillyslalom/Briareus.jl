// The client's copy of the presenter's state contains the presenter's properties, the rows
// for every model, and a revision number for every scene layer. The server's messages are the only source of
// this state, so no panel edits it directly.

import { createStore, type StoreApi } from "zustand/vanilla";
import type {
  ChangesMessage,
  Domain,
  DomainChanges,
  ModelName,
  Properties,
  PropertyKey,
  RowModels,
  SceneLayerName,
  StateMessage,
} from "../protocol";

export type ConnectionStatus = "connecting" | "open" | "closed";

export type Rows = { [M in ModelName]: RowModels[M][] };

export interface SessionState {
  connection: ConnectionStatus;
  /** Why the connection closed, or "". */
  closedReason: string;
  properties: Partial<Properties>;
  rows: Partial<Rows>;
  layers: Partial<Record<SceneLayerName, number>>;
  /** Counts the server's requests to show a row again after a rejected edit. */
  reshow: number;
  /**
   * Counts the changes of each request property, such as `helpRequest`. The presenter
   * sets such a property to request an action from the window, and a second request can
   * carry the value of the first, so the count distinguishes them.
   */
  requests: Partial<Record<PropertyKey, number>>;
  /**
   * The number of `changes` messages received for each dirty domain. The server sends plot
   * data only on request, so a plot pane requests its data again when the count for one of
   * its domains increases.
   */
  ticks: Partial<Record<Domain, number>>;
}

export const initialState: SessionState = {
  connection: "connecting",
  closedReason: "",
  properties: {},
  rows: {},
  layers: {},
  reshow: 0,
  requests: {},
  ticks: {},
};

/** Whether the presenter sets the property `key` to ask the window for an action. */
export function isRequestKey(key: string): boolean {
  return key.endsWith("Request");
}

/** The state after the message that a client receives on connection. */
export function applyState(state: SessionState, message: StateMessage): SessionState {
  return {
    ...state,
    connection: "open",
    closedReason: "",
    properties: message.properties,
    rows: message.rows,
    layers: message.layers,
  };
}

/** The state after the changes of one tick. Unchanged members keep their identity. */
export function applyChanges(state: SessionState, message: ChangesMessage): SessionState {
  let properties = state.properties;
  let rows = state.rows;
  let requests = state.requests;
  let ticks = state.ticks;
  for (const domain of Object.keys(message.domains) as Domain[]) ticks = { ...ticks, [domain]: (ticks[domain] ?? 0) + 1 };
  for (const changes of Object.values(message.domains) as DomainChanges[]) {
    const keys = Object.keys(changes.properties) as PropertyKey[];
    if (keys.length > 0) properties = { ...properties, ...changes.properties };
    if (Object.keys(changes.rows).length > 0) rows = { ...rows, ...changes.rows };
    for (const key of keys) {
      if (isRequestKey(key)) requests = { ...requests, [key]: (requests[key] ?? 0) + 1 };
    }
  }
  const layers = Object.keys(message.layers).length > 0 ? { ...state.layers, ...message.layers } : state.layers;
  const reshow = message.reshow.length > 0 ? state.reshow + 1 : state.reshow;
  return { ...state, properties, rows, layers, reshow, requests, ticks };
}

export type SessionStore = StoreApi<SessionState>;

export function createSessionStore(): SessionStore {
  return createStore<SessionState>(() => initialState);
}
