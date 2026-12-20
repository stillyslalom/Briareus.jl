import { describe, expect, it } from "vitest";
import { DIRTY_DOMAINS } from "../protocol";
import { PLOTS, panelPlot, parsePlotView, plotPanelId, plotWindowQuery, plotWindowRequest } from "./catalog";

describe("the plot catalog", () => {
  it("lists ten plots with distinct ids and known domains", () => {
    expect(PLOTS).toHaveLength(10);
    expect(new Set(PLOTS.map((plot) => plot.id)).size).toBe(PLOTS.length);
    for (const plot of PLOTS) {
      expect(plot.domains.length).toBeGreaterThan(0);
      for (const domain of plot.domains) expect(DIRTY_DOMAINS).toContain(domain);
    }
  });

  it("maps a plot to its dock panel and back", () => {
    expect(plotPanelId("slice")).toBe("plot:slice");
    expect(panelPlot("plot:slice")).toBe("slice");
    expect(panelPlot("plot:nothing")).toBeNull();
    expect(panelPlot("view3d")).toBeNull();
  });
});

describe("parsePlotView", () => {
  it("keeps the members with the expected types", () => {
    expect(parsePlotView('{"chart":"energy","log":true,"hidden":["worst",3],"other":1}')).toEqual({ chart: "energy", log: true, hidden: ["worst"] });
  });

  it("gives the empty state for text that is not a view state", () => {
    expect(parsePlotView(null)).toEqual({});
    expect(parsePlotView("")).toEqual({});
    expect(parsePlotView("[1]")).toEqual({});
    expect(parsePlotView("{")).toEqual({});
    expect(parsePlotView('{"chart":3}')).toEqual({});
  });
});

describe("a plot window's address", () => {
  const endpoint = { host: "127.0.0.1", port: 4100, token: "abc" };

  it("names the plot and carries its view state", () => {
    const query = plotWindowQuery(endpoint, "time_chart", { chart: "energy", log: true });
    expect(plotWindowRequest(query)).toEqual({ id: "time_chart", view: { chart: "energy", log: true } });
    expect(new URLSearchParams(query).get("port")).toBe("4100");
  });

  it("leaves out an empty view state", () => {
    expect(plotWindowQuery(endpoint, "slice", {})).toBe("host=127.0.0.1&port=4100&token=abc&plot=slice");
  });

  it("is the main window's address without a known plot", () => {
    expect(plotWindowRequest("port=4100&token=abc")).toBeNull();
    expect(plotWindowRequest("port=4100&token=abc&plot=nothing")).toBeNull();
  });
});
