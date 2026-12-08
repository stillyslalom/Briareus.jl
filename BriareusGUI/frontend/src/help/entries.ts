// Lookups into the Help topics of `topics.ts`.

import { pages } from "./topics";
import type { HelpItem, HelpPage } from "./topics";

export type { HelpItem, HelpPage };
export { pages };

const entries = new Map(pages.flatMap((page) => page.items.map((item) => [item.key, item] as const)));
const pageIndex = new Map(pages.flatMap((page, k) => page.items.map((item) => [item.key, k] as const)));

/** Whether `key` is a topic. */
export const has = (key: string): boolean => entries.has(key);

/** A topic's one-line hint: its `tip`, or else its title. `""` for an unknown topic. */
export function hint(key: string): string {
  const item = entries.get(key);
  return item === undefined ? "" : item.tip || item.title;
}

/** The index into `pages` of a topic's page, or 0 for an unknown topic. */
export const pageOf = (key: string): number => pageIndex.get(key) ?? 0;
