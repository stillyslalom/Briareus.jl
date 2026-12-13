import { describe, expect, it } from "vitest";
import { CadCamera, DOUBLE_CLICK } from "./camera";
import { escapeMeasure, measureClick } from "./measure";

function camera(): CadCamera {
  const c = new CadCamera();
  c.width = 900;
  c.height = 600;
  c.home = c.bounds = { center: [0, 0, 0], radius: 3 };
  c.orient("iso");
  return c;
}

describe("the measure tool's clicks", () => {
  it("places a point on a click and snaps unless Ctrl is held", () => {
    const c = camera();
    c.press([200, 200], "left");
    expect(measureClick(c.release([201, 202], 1))).toEqual({ pixel: [201, 202], snap: true });
    c.press([300, 200], "left", { ctrl: true });
    expect(measureClick(c.release([300, 200], 5))).toEqual({ pixel: [300, 200], snap: false });
    // the second click of a double click places a point too
    c.press([300, 200], "left");
    expect(measureClick(c.release([300, 200], 5 + DOUBLE_CLICK / 2))).toEqual({ pixel: [300, 200], snap: true });
  });

  it("places no point at the end of a drag or on a right click", () => {
    const c = camera();
    c.press([200, 200], "left");
    c.move([260, 230]);
    expect(measureClick(c.release([260, 230], 1))).toBeNull();
    c.press([200, 200], "left", { shift: true });
    c.move([200, 260]);
    expect(measureClick(c.release([200, 260], 3))).toBeNull();
    c.press([200, 200], "right");
    expect(measureClick(c.release([200, 200], 5))).toBeNull();
  });
});

describe("Escape in the measure tool", () => {
  it("ends the tool while it is active and leaves Escape to the selection otherwise", () => {
    const ended: boolean[] = [];
    expect(escapeMeasure(true, () => void ended.push(true))).toBe(true);
    expect(escapeMeasure(false, () => void ended.push(true))).toBe(false);
    expect(escapeMeasure(undefined, () => void ended.push(true))).toBe(false);
    expect(ended).toEqual([true]);
  });
});
