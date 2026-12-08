// Messages between the main window and the plot windows of one session. A plot window
// sends a dock request, and the main window then opens that plot as a docked pane.

import { isPlotId, parsePlotView, type PlotId, type PlotView } from "./catalog";

export interface DockRequest {
  id: PlotId;
  view: PlotView;
}

// All windows of one session share a channel, which is named after the server port.
const channelName = (port: number): string => `briareus-plots-${port}`;

/** Parse a channel message. Returns `null` for anything other than a dock request. */
export function readDockRequest(data: unknown): DockRequest | null {
  if (typeof data !== "object" || data === null) return null;
  const { type, id, view } = data as Record<string, unknown>;
  if (type !== "dock" || typeof id !== "string" || !isPlotId(id)) return null;
  return { id, view: parsePlotView(typeof view === "string" ? view : null) };
}

/** Send a dock request to the main window of the session at `port`. */
export function requestDock(port: number, request: DockRequest): void {
  const channel = new BroadcastChannel(channelName(port));
  channel.postMessage({ type: "dock", id: request.id, view: JSON.stringify(request.view) });
  channel.close();
}

/** Call `handler` for each dock request in the session at `port`. Returns a function that removes the listener. */
export function onDockRequest(port: number, handler: (request: DockRequest) => void): () => void {
  const channel = new BroadcastChannel(channelName(port));
  channel.onmessage = (event) => {
    const request = readDockRequest(event.data);
    if (request !== null) handler(request);
  };
  return () => channel.close();
}
