// The command palette's entries and search. The palette lists every enabled menu line and
// every model tree row, including rows of collapsed nodes. It also lists the views from
// each beam's port and from each diagnostic. A query matches an entry when each word of the query occurs in
// the entry's text, menu path, or search keywords in order, with gaps allowed, and the best matches come first.

import type { MenuItem } from "./overlays";

/** One line of the palette: what it shows and what it runs. */
export interface PaletteEntry {
  /** The searched text and the line's main text. */
  text: string;
  /** Where the entry comes from, such as a menu path or the tree row's kind. */
  where: string;
  /** Other words that the search matches, such as "intensity" for the absorbed laser coloring. The palette does not show them. */
  keywords?: string;
  run: () => void;
}

/** A menu of the menu bar, as `appMenus` returns it. */
interface Menu {
  title: string;
  items: readonly MenuItem[];
}

/** Every enabled menu line that runs a command, with its menu path. */
export function menuEntries(menus: readonly Menu[]): PaletteEntry[] {
  const out: PaletteEntry[] = [];
  const walk = (items: readonly MenuItem[], path: string) => {
    for (const item of items) {
      if (item === null || item.enabled === false) continue;
      if (item.items !== undefined) walk(item.items, `${path} ▸ ${item.text}`);
      else if (item.run !== undefined) out.push({ text: item.text, where: path, keywords: item.keywords, run: item.run });
    }
  };
  for (const menu of menus) walk(menu.items, menu.title);
  return out;
}

/** The names of the tree row kinds, for the palette. */
const KIND_NAMES: Record<string, string> = {
  target: "Target",
  comp: "Target component",
  window: "Window",
  part: "Part",
  piece: "Part piece",
  assembly: "Assembly",
  frames: "Frames",
  frame: "Frame",
  beams: "Beams",
  group: "Cone group",
  quad: "Quad",
  beam: "Beam",
  tasks: "Analyses",
  task: "Analysis",
};

/** The beam rows, whose port a view can look from. */
const BEAM_KINDS = ["group", "quad", "beam"];

/** The actions of a tree entry, which select the row or look along a beam row from its port. */
export interface TreeActions {
  select(id: string, kind: string): void;
  lookAlong(id: string): void;
}

/**
 * The entries for the model tree's rows. `rows` contains "id<TAB>kind<TAB>label<TAB>detail"
 * lines, as `br_palette_rows` returns them. A beam row also gives the view from its port.
 */
export function treeEntries(rows: readonly string[], a: TreeActions): PaletteEntry[] {
  const out: PaletteEntry[] = [];
  for (const line of rows) {
    const [id, kind = "", label = "", detail = ""] = line.split("\t");
    if (id === undefined || id === "" || label === "") continue;
    const name = KIND_NAMES[kind] ?? kind;
    out.push({ text: label, where: detail === "" ? name : `${name}, ${detail}`, run: () => a.select(id, kind) });
    if (BEAM_KINDS.includes(kind)) out.push({ text: `Look along ${label} from its port`, where: "View", run: () => a.lookAlong(id) });
  }
  return out;
}

/** An instrument with a line of sight. `group` is empty, or the name of the submenu that lists the instrument. */
export type Sight = { id: string; name: string; group: string };

/** The instruments of "id<TAB>name<TAB>group" lines, as `br_diagnostic_sights` returns them. */
export function parseSights(sights: readonly string[]): Sight[] {
  return sights.map((sight) => {
    const [id, name, group = ""] = sight.split("\t");
    return { id, name: name ?? id, group };
  });
}

/** The instruments without a group, and those of each group in the order of its first line. */
export function groupSights(sights: readonly string[]): { plain: Sight[]; groups: [string, Sight[]][] } {
  const plain: Sight[] = [];
  const groups = new Map<string, Sight[]>();
  for (const sight of parseSights(sights)) {
    if (sight.group === "") plain.push(sight);
    else groups.set(sight.group, [...(groups.get(sight.group) ?? []), sight]);
  }
  return { plain, groups: [...groups] };
}

/** The entries for the instruments with a line of sight. */
export function sightEntries(sights: readonly string[], look: (id: string) => void): PaletteEntry[] {
  return parseSights(sights).map((sight) => ({
    text: `Look from ${sight.name}`,
    where: sight.group === "" ? "Diagnostic view" : `Diagnostic view, ${sight.group.toLowerCase()}`,
    run: () => look(sight.id),
  }));
}

const isWordStart = (text: string, i: number) => i === 0 || /[\s▸,.:(/_-]/.test(text[i - 1]);

/**
 * The score of one query word in `text`, or `null` when the word's letters do not occur in
 * order. A letter at a word start or right after the previous letter scores more, so
 * "hohl" ranks "Hohlraum" above "half hohlraum" and "nt" ranks "New target" high. The
 * function scores each occurrence of the word's first letter and keeps the best score, and
 * a match at the start of the text scores a little more.
 */
function wordScore(word: string, text: string): number | null {
  let best: number | null = null;
  for (let start = text.indexOf(word[0]); start >= 0; start = text.indexOf(word[0], start + 1)) {
    const score = scoreFrom(word, text, start);
    if (score !== null && (best === null || score > best)) best = score;
  }
  return best;
}

/** The score of `word` in `text` with its first letter at `start` and the rest placed greedily. */
function scoreFrom(word: string, text: string, start: number): number | null {
  let score = (start === 0 ? 2 : 0) + 1 + (isWordStart(text, start) ? 4 : 0);
  let from = start + 1;
  let last = start;
  for (const letter of word.slice(1)) {
    // Prefer the next occurrence at a word start, then any occurrence.
    let at = -1;
    for (let i = text.indexOf(letter, from); i >= 0; i = text.indexOf(letter, i + 1)) {
      if (i === last + 1 || isWordStart(text, i)) {
        at = i;
        break;
      }
      if (at < 0) at = i;
    }
    if (at < 0) return null;
    score += 1 + (at === last + 1 ? 3 : 0) + (isWordStart(text, at) ? 4 : 0);
    last = at;
    from = at + 1;
  }
  return score;
}

/** The score of `query` against an entry, or `null` when some word of the query does not match. */
export function matchScore(query: string, entry: PaletteEntry): number | null {
  const words = query.toLowerCase().split(/\s+/).filter((w) => w !== "");
  const text = entry.text.toLowerCase();
  const full = `${text} ${entry.where.toLowerCase()} ${(entry.keywords ?? "").toLowerCase()}`;
  let total = 0;
  for (const word of words) {
    const inText = wordScore(word, text);
    const inFull = inText === null ? wordScore(word, full) : null;
    if (inText === null && inFull === null) return null;
    // A match in the entry's text counts more than one that needs its menu path, kind, or keywords.
    total += inText !== null ? inText + 2 : (inFull ?? 0);
  }
  // Among equal matches, the shorter text is the closer one.
  return total - text.length / 100;
}

/** The entries that match `query`, best first, at most `limit` of them. An empty query lists the entries in order. */
export function rankEntries(entries: readonly PaletteEntry[], query: string, limit = 60): PaletteEntry[] {
  if (query.trim() === "") return entries.slice(0, limit);
  const scored: Array<{ entry: PaletteEntry; score: number; index: number }> = [];
  entries.forEach((entry, index) => {
    const score = matchScore(query, entry);
    if (score !== null) scored.push({ entry, score, index });
  });
  scored.sort((a, b) => b.score - a.score || a.index - b.index);
  return scored.slice(0, limit).map((s) => s.entry);
}
