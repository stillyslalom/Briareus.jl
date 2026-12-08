import { describe, expect, it } from "vitest";
import { readDockRequest } from "./channel";

describe("readDockRequest", () => {
  it("reads a plot and its view state", () => {
    expect(readDockRequest({ type: "dock", id: "slice", view: '{"hidden":["worst"]}' })).toEqual({ id: "slice", view: { hidden: ["worst"] } });
    expect(readDockRequest({ type: "dock", id: "corridor" })).toEqual({ id: "corridor", view: {} });
  });

  it("gives null for any other message", () => {
    expect(readDockRequest(null)).toBeNull();
    expect(readDockRequest("dock")).toBeNull();
    expect(readDockRequest({ type: "dock", id: "nothing" })).toBeNull();
    expect(readDockRequest({ type: "other", id: "slice" })).toBeNull();
  });
});
