import * as shared from "briareus-help";
import { describe, expect, it } from "vitest";
import { has, hint, pageOf, pages, REPLACED_KEYS } from "./entries";
import { helpStore, openHelp, requestedTopic, searchHelp } from "./help";
import { parseMarkdown, parseSpans } from "./markdown";

describe("the Help entries", () => {
  it("load from the Qt window's file", () => {
    expect(pages.length).toBeGreaterThan(5);
    expect(pages.every((page) => page.items.length > 0 && page.items.every((item) => item.text !== ""))).toBe(true);
    expect(has("start.select")).toBe(true);
    expect(has("no.such.topic")).toBe(false);
    expect(hint("start.select")).not.toBe("");
    expect(pages[pageOf("beams.pointing")].items.some((item) => item.key === "beams.pointing")).toBe(true);
  });

  it("replace the entries of the controls that differ in this window, in place", () => {
    expect(REPLACED_KEYS.length).toBeGreaterThan(0);
    expect(REPLACED_KEYS.every((key) => shared.has(key) && has(key))).toBe(true);
    // The pages keep their order and their keys, so a page index of the shared file holds.
    expect(pages.map((page) => page.items.map((item) => item.key))).toEqual(shared.pages.map((page) => page.items.map((item) => item.key)));
    const triad = pages[pageOf("part.triad")].items.find((item) => item.key === "part.triad");
    expect(triad?.text).toContain("**G**");
    expect(triad?.text).not.toBe(shared.text("part.triad"));
    expect(hint("part.triad")).toBe(triad?.tip);
  });

  it("use only the Markdown that the panel draws", () => {
    // A heading, a link, or a nested list would show as plain text.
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
