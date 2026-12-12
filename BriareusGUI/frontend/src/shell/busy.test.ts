import { describe, expect, it } from "vitest";
import { elapsedText } from "./busy";

describe("elapsedText", () => {
  it("counts whole seconds below 90 s", () => {
    expect(elapsedText(0)).toBe("0 s");
    expect(elapsedText(2.9)).toBe("2 s");
    expect(elapsedText(89.99)).toBe("89 s");
  });
  it("shows minutes with one decimal from 90 s", () => {
    expect(elapsedText(90)).toBe("1.5 min");
    expect(elapsedText(600)).toBe("10.0 min");
  });
  it("shows a negative time as zero", () => {
    expect(elapsedText(-3)).toBe("0 s");
  });
});
