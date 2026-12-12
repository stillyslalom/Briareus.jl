import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { has, hint, pageOf, pages } from "./entries";
import { helpStore, helpWindowQuery, helpWindowRequest, isHelpReady, onHelpReady, onHelpTopic, openHelp, readHelpTopic, requestedTopic, searchHelp, sendHelpTopic } from "./help";
import { parseMarkdown, parseSpans } from "./markdown";

// The topic keys that the frontend sources name: an ⓘ's `topic`, or a call that opens Help.
function namedTopics(): Set<string> {
  const root = fileURLToPath(new URL("..", import.meta.url));
  const named = new Set<string>();
  const walk = (dir: string): void => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      if (entry.isDirectory()) walk(path);
      else if (/\.tsx?$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name) && entry.name !== "topics.ts") {
        const source = readFileSync(path, "utf8");
        for (const match of source.matchAll(/(?:topic=|openHelp\()"([a-z_]+\.[a-z_]+)"/g)) named.add(match[1]);
      }
    }
  };
  walk(root);
  return named;
}

describe("the Help entries", () => {
  it("are grouped by page", () => {
    expect(pages.length).toBeGreaterThan(5);
    expect(pages.every((page) => page.items.length > 0 && page.items.every((item) => item.text !== ""))).toBe(true);
    expect(has("start.select")).toBe(true);
    expect(has("no.such.topic")).toBe(false);
    expect(hint("start.select")).not.toBe("");
    expect(pages[pageOf("beams.pointing")].items.some((item) => item.key === "beams.pointing")).toBe(true);
    const keys = pages.flatMap((page) => page.items.map((item) => item.key));
    expect(new Set(keys).size).toBe(keys.length);
  });

  it("cover every topic referenced by the window", () => {
    const named = namedTopics();
    expect(named.size).toBeGreaterThan(5);
    expect([...named].filter((key) => !has(key))).toEqual([]);
  });

  it("have a hint of one short line and no long paragraph", () => {
    const items = pages.flatMap((page) => page.items);
    expect(items.filter((item) => !(item.tip !== undefined && item.tip.length > 0 && item.tip.length <= 64)).map((item) => item.key)).toEqual([]);
    const long = items.filter((item) => item.text.split(/\n\s*\n/).some((paragraph) => paragraph.length >= 560));
    expect(long.map((item) => item.key)).toEqual([]);
  });

  it("use only the Markdown that the panel draws", () => {
    // Headings, links, and nested lists would show as plain text.
    const lines = pages.flatMap((page) => page.items.flatMap((item) => item.text.split("\n")));
    expect(lines.filter((line) => /^#|\]\(|^\s+[-\d]/.test(line))).toEqual([]);
  });
});

describe("a Help request", () => {
  it("opens the topic, and the first page for an unknown one", () => {
    const before = helpStore.getState().request;
    openHelp("beams.pointing");
    expect(helpStore.getState()).toEqual({ topic: "beams.pointing", request: before + 1 });
    openHelp("beams.pointing");
    expect(helpStore.getState().request).toBe(before + 2);
    openHelp("no.such.topic");
    expect(helpStore.getState().topic).toBe("");
  });

  it("reads the topic of the presenter's request", () => {
    expect(requestedTopic("topic:talis.tolerance")).toBe("talis.tolerance");
    expect(requestedTopic("")).toBe("");
  });
});

describe("the Help window", () => {
  it("reads the topic and the session from its address", () => {
    const query = helpWindowQuery("beams.pointing", 51234);
    expect(helpWindowRequest(`?${query}`)).toEqual({ topic: "beams.pointing", session: 51234 });
    // The address contains no server token, because the topics are static.
    expect([...new URLSearchParams(query).keys()].sort()).toEqual(["help", "session"]);
    expect(helpWindowRequest(`?${helpWindowQuery("", 0)}`)).toEqual({ topic: "", session: 0 });
    expect(helpWindowRequest(`?${helpWindowQuery("no.such.topic", 7)}`)).toEqual({ topic: "", session: 7 });
    expect(helpWindowRequest("?help=no.such.topic&session=x")).toEqual({ topic: "", session: 0 });
  });

  it("is no other window", () => {
    expect(helpWindowRequest("")).toBeNull();
    expect(helpWindowRequest("?port=8123&token=abc")).toBeNull();
    expect(helpWindowRequest("?port=8123&token=abc&plot=slice")).toBeNull();
  });

  it("reads a topic message and the ready message", () => {
    expect(readHelpTopic({ type: "topic", topic: "part.triad" })).toBe("part.triad");
    expect(readHelpTopic({ type: "topic", topic: "" })).toBe("");
    expect(readHelpTopic({ type: "topic", topic: "no.such.topic" })).toBe("");
    expect([null, "topic", { type: "topic" }, { type: "ready" }, { type: "dock", topic: "part.triad" }].map(readHelpTopic)).toEqual([null, null, null, null, null]);
    expect(isHelpReady({ type: "ready" })).toBe(true);
    expect([null, "ready", { type: "topic", topic: "part.triad" }].some(isHelpReady)).toBe(false);
  });

  it("receives the topics that the main window sends, and reports that it listens", async () => {
    const received = new Promise<string>((resolve) => {
      const stop = onHelpReady(4321, () => {
        // The main window answers the ready message with the requested topic.
        stop();
        sendHelpTopic(4321, "beams.pointing");
      });
      const close = onHelpTopic(4321, (topic) => {
        close();
        resolve(topic);
      });
    });
    expect(await received).toBe("beams.pointing");
    // A message for another session's Help window is not delivered.
    const topics: string[] = [];
    const close = onHelpTopic(4321, (topic) => topics.push(topic));
    sendHelpTopic(9, "part.triad");
    sendHelpTopic(4321, "start.keys");
    await new Promise((resolve) => setTimeout(resolve, 50));
    close();
    expect(topics).toEqual(["start.keys"]);
  });
});

describe("the Help search", () => {
  it("finds the topics that hold every word", () => {
    expect(searchHelp("  ")).toEqual([]);
    const found = searchHelp("Triad  arrow");
    expect(found.map(({ item }) => item.key)).toContain("part.triad");
    expect(found.every(({ item }) => /triad/i.test(item.title + item.tip + item.text) && /arrow/i.test(item.title + item.tip + item.text))).toBe(true);
    expect(searchHelp("zzzznotaword")).toEqual([]);
  });
});

describe("the Markdown of an entry", () => {
  it("splits a line into spans", () => {
    expect(parseSpans("Hold **Shift** to snap, or *Coincident* with `x`.")).toEqual([
      { text: "Hold ", style: "plain" },
      { text: "Shift", style: "bold" },
      { text: " to snap, or ", style: "plain" },
      { text: "Coincident", style: "italic" },
      { text: " with ", style: "plain" },
      { text: "x", style: "code" },
      { text: ".", style: "plain" },
    ]);
    // A lone asterisk is text.
    expect(parseSpans("2 * 3")).toEqual([{ text: "2 * 3", style: "plain" }]);
  });

  it("splits a text into paragraphs and lists", () => {
    const blocks = parseMarkdown("One line\nof a paragraph.\n\n- first\n- second\n\n1. step\n2. step\nThen text.");
    expect(blocks.map((block) => block.kind)).toEqual(["paragraph", "bullets", "numbers", "paragraph"]);
    expect(blocks[0]).toEqual({ kind: "paragraph", spans: [{ text: "One line of a paragraph.", style: "plain" }] });
    expect(blocks[1].kind === "bullets" && blocks[1].items.length).toBe(2);
    expect(blocks[2].kind === "numbers" && blocks[2].items.length).toBe(2);
  });
});
