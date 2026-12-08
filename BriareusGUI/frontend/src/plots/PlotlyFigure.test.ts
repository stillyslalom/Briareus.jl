import { describe, expect, it } from "vitest";
import { imageKey, parseImageKey } from "./imageKeys";
import { axisReset, dataUrlBytes } from "./plotlyHelpers";

describe("dataUrlBytes", () => {
  it("decodes the base64 content of a data address", () => {
    expect(Array.from(dataUrlBytes("data:image/png;base64,iVBORw=="))).toEqual([137, 80, 78, 71]);
  });
});

describe("axisReset", () => {
  const layout = { xaxis: { range: [-1, 1] }, yaxis: {}, font: {} };

  it("returns to the range that an axis opened with, or to its full extent", () => {
    expect(axisReset(layout, false)).toEqual({ "xaxis.range": [-1, 1], "yaxis.autorange": true });
  });

  it("shows the whole extent of every axis on request", () => {
    expect(axisReset(layout, true)).toEqual({ "xaxis.autorange": true, "yaxis.autorange": true });
    expect(axisReset({ xaxis: {}, yaxis: {}, yaxis2: {} }, true)).toHaveProperty(["yaxis2.autorange"], true);
  });
});

describe("the image keys of the Diagnostics pane", () => {
  it("round-trip an imager and a frame", () => {
    expect(parseImageKey(imageKey("nif_sxi_lower", 2))).toEqual({ id: "nif_sxi_lower", frame: 2 });
    expect(parseImageKey(imageKey("a:b", 0))).toEqual({ id: "a:b", frame: 0 });
  });

  it("give null for the waveforms", () => {
    expect(parseImageKey(undefined)).toBeNull();
    expect(parseImageKey("waveforms")).toBeNull();
  });
});
