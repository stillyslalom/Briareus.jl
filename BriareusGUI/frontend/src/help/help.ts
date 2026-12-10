// Which Help topic is open. An ⓘ and the presenter's `br_help` command both open the Help
// panel through this store, and the shell shows the panel when the request number rises.

import { has, pages, type HelpItem } from "./entries";
import { createStore } from "zustand/vanilla";

export interface HelpState {
  /** The topic to show, or "" for the first page. */
  topic: string;
  /** Counts the requests, so a second request for the same topic opens the panel again. */
  request: number;
}

export const helpStore = createStore<HelpState>(() => ({ topic: "", request: 0 }));

/** Open the Help panel at `topic`. An unknown topic opens the first page. */
export function openHelp(topic: string): void {
  helpStore.setState((state) => ({ topic: has(topic) ? topic : "", request: state.request + 1 }));
}

/** The topic of the presenter's `helpRequest` value, which is "" or "topic:<key>". */
export function requestedTopic(request: string): string {
  return request.startsWith("topic:") ? request.slice("topic:".length) : "";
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
