// Named ports for the Look from menu, the port lists, and the command palette. The
// presenter's `br_port_list` supplies the ports with their labels and angle text, and
// these functions only arrange them as menu lines and searchable entries.

import type { MenuItem, SearchPrompt } from "../shell/overlays";
import type { PaletteEntry } from "../shell/palette";

/** One port, as `br_port_list` returns it. */
export interface PortInfo {
  /** The port name, such as "P90-78" or "Q31B", which `find_port` accepts. */
  name: string;
  /** The manipulator on the port, such as "DIM", or "". */
  role: string;
  /** The port's other name, such as "P90-124" for P90-123, or "". */
  alias: string;
  /** The menu label of a port with a role, such as "DIM 90-78" or "TANDM 90-124", or "". */
  label: string;
  /** The angles, such as "θ 90°, φ 78.75°". */
  detail: string;
  /** "Diagnostic port" or "Beam port". */
  kind: string;
}

const text = (value: unknown) => (typeof value === "string" ? value : "");

/** The ports in a `br_port_list` reply. Entries without a name are dropped. */
export function parsePorts(value: unknown): PortInfo[] {
  if (!Array.isArray(value)) return [];
  return value
    .filter((x): x is Record<string, unknown> => typeof x === "object" && x !== null)
    .map((x) => ({ name: text(x.name), role: text(x.role), alias: text(x.alias), label: text(x.label), detail: text(x.detail), kind: text(x.kind) }))
    .filter((port) => port.name !== "");
}

/** The text of the menu line that opens the list of every diagnostic port. */
export const OTHER_PORT_LINE = "Other port…";

/**
 * The Look from menu's port section: one line per port with a role, then a line that opens
 * the list of every port. A facility without diagnostic ports has no section.
 */
export function namedPortItems(ports: readonly PortInfo[], look: (name: string) => void, openList: () => void): MenuItem[] {
  if (ports.length === 0) return [];
  return [...ports.filter((port) => port.label !== "").map((port): MenuItem => ({ text: port.label, run: () => look(port.name) })), { text: OTHER_PORT_LINE, run: openList }];
}

/** The digits of a name such as "P90-78" in the zero-padded form "090-078". */
function paddedName(name: string): string {
  const m = /^P?(\d+)-(\d+)$/.exec(name);
  return m === null ? "" : `${m[1].padStart(3, "0")}-${m[2].padStart(3, "0")}`;
}

/** The search words for a port's names: each name without its "P", and zero-padded. */
function nameWords(port: PortInfo): string {
  return [port.name, port.alias]
    .filter((name) => name !== "")
    .map((name) => `${name.replace(/^P/, "")} ${paddedName(name)}`)
    .join(" ");
}

/**
 * The entries of a searchable port list. An entry shows the table name, then the label or
 * port kind with the angles. The search matches both names of a port with an alias, each
 * with or without its "P" or zero padding, the role, and the angles. Running an entry calls
 * `pick` with the table name.
 */
export function portEntries(ports: readonly PortInfo[], pick: (name: string) => void): PaletteEntry[] {
  return ports.map((port) => ({
    text: port.name,
    where: `${port.label === "" ? port.kind : port.label}, ${port.detail}`,
    keywords: `${nameWords(port)} ${port.alias} ${port.kind}`,
    run: () => pick(port.name),
  }));
}

/**
 * The command palette's port views: one entry per port with a role, such as "Look from
 * DIM 90-78", and an entry that opens the list of every port.
 */
export function portViewEntries(ports: readonly PortInfo[], look: (name: string) => void, openList: () => void): PaletteEntry[] {
  if (ports.length === 0) return [];
  return [
    ...ports.filter((port) => port.label !== "").map((port) => ({ text: `Look from ${port.label}`, where: "View", keywords: `${port.name} ${port.alias} ${nameWords(port)} port ${port.detail}`, run: () => look(port.name) })),
    { text: "Look from another port…", where: "View", keywords: "diagnostic port list", run: openList },
  ];
}

/** The searchable list of `ports`, titled `label`. Picking a port calls `pick` with its name. */
export function portListPrompt(ports: readonly PortInfo[], label: string, pick: (name: string) => void): SearchPrompt {
  return { label, placeholder: "Search ports by name or angle, such as 90-78 or 78.75", entries: portEntries(ports, pick) };
}
