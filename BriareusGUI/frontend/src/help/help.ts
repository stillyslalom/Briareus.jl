// The requested Help topic, the address of the Help window, and the messages that carry a
// topic to that window. An ⓘ and the presenter's `br_help` command both request a topic
// through the store. The main window then opens the Help window, or sends the topic to the
// open one. The in-window Help panel is the fallback when no window can open.

import { has, pages, type HelpItem } from "./entries";
import { createStore } from "zustand/vanilla";

export interface HelpState {
  /** The topic to show, or "" for the first page. */
  topic: string;
  /** Counts the requests, so a second request for the same topic shows Help again. */
  request: number;
}

export const helpStore = createStore<HelpState>(() => ({ topic: "", request: 0 }));

/** Request Help at `topic`. An unknown topic requests the first page. */
export function openHelp(topic: string): void {
  helpStore.setState((state) => ({ topic: has(topic) ? topic : "", request: state.request + 1 }));
}

/** The topic of the presenter's `helpRequest` value, which is "" or "topic:<key>". */
export function requestedTopic(request: string): string {
  return request.startsWith("topic:") ? request.slice("topic:".length) : "";
}

/** The topic and the session of a Help window. `session` is the session server's port, or 0 without one. */
export interface HelpWindowRequest {
  topic: string;
  session: number;
}

/**
 * The query string of a Help window address. The Help window shows static topics, so the
 * address contains no server token. The session number separates the Help windows and the
 * topic messages of two sessions.
 */
export function helpWindowQuery(topic: string, session: number): string {
  return new URLSearchParams({ help: has(topic) ? topic : "", session: String(session) }).toString();
}

/** The topic and session in a Help window address, or `null` for any other window. */
export function helpWindowRequest(query: string): HelpWindowRequest | null {
  const q = new URLSearchParams(query);
  const topic = q.get("help");
  if (topic === null) return null;
  const session = Number(q.get("session") ?? "");
  return { topic: has(topic) ? topic : "", session: Number.isInteger(session) && session > 0 ? session : 0 };
}

// The main window and the Help window of one session share a channel. The main window
// sends topic messages, and the Help window sends a ready message once it listens.
const channelName = (session: number): string => `briareus-help-${session}`;

function post(session: number, message: Record<string, string>): void {
  const channel = new BroadcastChannel(channelName(session));
  channel.postMessage(message);
  channel.close();
}

function listen(session: number, handler: (data: unknown) => void): () => void {
  const channel = new BroadcastChannel(channelName(session));
  channel.onmessage = (event) => handler(event.data);
  return () => channel.close();
}

const messageType = (data: unknown): unknown => (typeof data === "object" && data !== null ? (data as Record<string, unknown>).type : undefined);

/** Parse a channel message. Returns the topic, or `null` for anything other than a topic message. */
export function readHelpTopic(data: unknown): string | null {
  if (messageType(data) !== "topic") return null;
  const { topic } = data as Record<string, unknown>;
  if (typeof topic !== "string") return null;
  return has(topic) ? topic : "";
}

/** Whether a channel message is the Help window's ready message. */
export function isHelpReady(data: unknown): boolean {
  return messageType(data) === "ready";
}

/** Send a topic to the open Help window of `session`. Without an open window, the message has no effect. */
export function sendHelpTopic(session: number, topic: string): void {
  post(session, { type: "topic", topic });
}

/**
 * Call `handler` for each topic sent to the Help window of `session`, and report to the
 * main window that this window listens. Returns a function that removes the listener.
 */
export function onHelpTopic(session: number, handler: (topic: string) => void): () => void {
  const stop = listen(session, (data) => {
    const topic = readHelpTopic(data);
    if (topic !== null) handler(topic);
  });
  post(session, { type: "ready" });
  return stop;
}

/**
 * Call `handler` when the Help window of `session` starts to listen. A topic sent while
 * that window was loading did not reach it, so the main window sends the topic again.
 * Returns a function that removes the listener.
 */
export function onHelpReady(session: number, handler: () => void): () => void {
  return listen(session, (data) => {
    if (isHelpReady(data)) handler();
  });
}

export interface FoundTopic {
  item: HelpItem;
  /** The title of the topic's page. */
  page: string;
}

/**
 * The topics of every page whose title, hint, or text contains each word of `query`. An
 * empty query finds nothing.
 */
export function searchHelp(query: string): FoundTopic[] {
  const words = query.toLowerCase().split(/\s+/).filter((word) => word !== "");
  if (words.length === 0) return [];
  const found: FoundTopic[] = [];
  for (const page of pages) {
    for (const item of page.items) {
      const text = `${item.title} ${item.tip ?? ""} ${item.text}`.toLowerCase();
      if (words.every((word) => text.includes(word))) found.push({ item, page: page.title });
    }
  }
  return found;
}
