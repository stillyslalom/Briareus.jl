import { describe, expect, it } from "vitest";
import { MESSAGE_LIMIT, addMessage, isErrorStatus, messageTime, type StatusMessage } from "./messages";

describe("status messages", () => {
  it("lists the newest line first and skips empty lines and repeats", () => {
    let list: readonly StatusMessage[] = [];
    list = addMessage(list, "Imported shot.vrw: 3 objects, 2 beams", 1);
    list = addMessage(list, "", 2);
    list = addMessage(list, "Error: no such part", 3);
    list = addMessage(list, "Error: no such part", 4);
    expect(list.map((m) => [m.text, m.error, m.time])).toEqual([
      ["Error: no such part", true, 3],
      ["Imported shot.vrw: 3 objects, 2 beams", false, 1],
    ]);
  });

  it("keeps the newest lines up to the limit", () => {
    let list: readonly StatusMessage[] = [];
    for (let k = 0; k < MESSAGE_LIMIT + 5; k++) list = addMessage(list, `line ${k}`, k);
    expect(list.length).toBe(MESSAGE_LIMIT);
    expect(list[0].text).toBe(`line ${MESSAGE_LIMIT + 4}`);
    expect(list[MESSAGE_LIMIT - 1].text).toBe("line 5");
  });

  it("marks the presenter's error lines", () => {
    expect(isErrorStatus("Error: the radius must be positive")).toBe(true);
    expect(isErrorStatus("Import of shot.vrw failed: VisRad workspace not found: shot.vrw")).toBe(true);
    expect(isErrorStatus("The workspace target was rejected: every component is excluded from calculations")).toBe(true);
    expect(isErrorStatus("Imported shot.vrw: 3 objects, 2 beams")).toBe(false);
    expect(isErrorStatus("Drive computed; no beam failed the checks")).toBe(false);
  });

  it("formats the clock time", () => {
    expect(messageTime(new Date(2026, 0, 2, 3, 4, 5).getTime())).toBe("03:04:05");
  });
});
