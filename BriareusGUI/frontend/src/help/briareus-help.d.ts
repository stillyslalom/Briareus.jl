// The Help entries of `src/qml/common/help.js`, which `vite.config.ts` loads as a module.
declare module "briareus-help" {
  export interface HelpItem {
    key: string;
    title: string;
    /** One line for a hover. */
    tip?: string;
    /** The explanation, as Markdown. */
    text: string;
  }
  export interface HelpPage {
    key: string;
    title: string;
    items: HelpItem[];
  }
  export const pages: HelpPage[];
  /** Whether `key` is a topic. */
  export function has(key: string): boolean;
  /** A topic's one-line hint: its `tip`, or else its title. */
  export function hint(key: string): string;
  export function text(key: string): string;
  /** The index into `pages` of a topic's page, or 0 for an unknown topic. */
  export function pageOf(key: string): number;
}
