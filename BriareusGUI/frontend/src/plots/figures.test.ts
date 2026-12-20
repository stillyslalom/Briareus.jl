import { describe, expect, it } from "vitest";
import { chartFigure, colorscale, imageFigure, valueRange, type ChartPayload, type ImagePayload } from "./figures";

const chart: ChartPayload = {
  chart: "drive",
  title: "Capsule drive history",
  xlabel: "t (ns)",
  left: { label: "Tr (eV)", series: [{ label: "Capsule Tr", x: [0, 1, 2], y: [10, 200, 290], color: "#333333", style: "solid" }] },
  right: { label: "aₗ/a₀ (%)", series: [{ label: "a₂/a₀", x: [0, 1, 2], y: [1, null, -2], color: "#0072B2", style: "dash" }] },
  cursor: 1,
  empty: "",
};

describe("chartFigure", () => {
  it("preserves distances in the r–z view and identifies each overlay across steps", () => {
    const front = { label: "Ablation front", x: [0, 1], y: [1, 0], width: 3, color: "#009EAC", style: "solid" as const };
    const rz = { ...chart, chart: "rz", xlabel: "z (mm)", left: { label: "r (mm)", series: [front] }, right: null, cursor: null };
    const { data, layout } = chartFigure(rz, { log: true, hidden: [front.label] });
    expect(layout.yaxis).toMatchObject({ scaleanchor: "x", scaleratio: 1, rangemode: "tozero" });
    expect(layout.yaxis).not.toHaveProperty("type", "log");
    expect(layout.hovermode).toBe("closest");
    expect(data[0]).toMatchObject({ uid: front.label, visible: "legendonly", line: { width: 3 } });
  });

  it("draws one line per series, with the right axis and the cursor", () => {
    const { data, layout } = chartFigure(chart);
    expect(data.map((trace) => [trace.name, trace.yaxis])).toEqual([
      ["Capsule Tr", "y"],
      ["a₂/a₀", "y2"],
    ]);
    expect(data[1].line).toMatchObject({ color: "#0072B2", dash: "dash" });
    expect(data[1].y).toEqual([1, null, -2]);
    expect((layout.yaxis2 as { title: { text: string } }).title.text).toBe("aₗ/a₀ (%)");
    expect(layout.shapes).toMatchObject([{ type: "line", x0: 1, x1: 1, yref: "paper" }]);
  });

  it("leaves out the right axis and the cursor that a chart lacks", () => {
    const { data, layout } = chartFigure({ ...chart, right: null, cursor: null });
    expect(data).toHaveLength(1);
    expect(layout.yaxis2).toBeUndefined();
    expect(layout.shapes).toEqual([]);
  });

  it("keeps a hidden series in the legend", () => {
    const { data } = chartFigure(chart, { hidden: ["a₂/a₀"] });
    expect(data.map((trace) => trace.visible)).toEqual([true, "legendonly"]);
  });

  it("uses a logarithmic axis for a chart that has one and on request", () => {
    expect((chartFigure({ ...chart, scale: "log" }).layout.yaxis as { type?: string }).type).toBe("log");
    expect((chartFigure(chart, { log: true }).layout.yaxis as { type?: string }).type).toBe("log");
    expect((chartFigure(chart).layout.yaxis as { type?: string }).type).toBeUndefined();
  });

  it("shows no legend for a chart without series", () => {
    const empty = chartFigure({ ...chart, left: { label: "", series: [] }, right: null, cursor: null, empty: "No pulses yet" });
    expect(empty.data).toEqual([]);
    expect(empty.layout.showlegend).toBe(false);
  });
});

const image: ImagePayload = { x: [-1, 0, 1], y: [0, 1], values: [[0, 10, null], [100, 1000, 1]], title: "Image", unit: "W/cm²/sr" };

describe("valueRange", () => {
  it("spans the finite values, or the positive ones", () => {
    expect(valueRange(image.values)).toEqual([0, 1000]);
    expect(valueRange(image.values, true)).toEqual([1, 1000]);
    expect(valueRange([[null, null]])).toBeNull();
    expect(valueRange([[0, -1]], true)).toBeNull();
  });
});

describe("imageFigure", () => {
  it("draws a heat map with square pixels and the unit on the color bar", () => {
    const { data, layout } = imageFigure(image);
    expect(data[0]).toMatchObject({ type: "heatmap", x: image.x, y: image.y, z: image.values, zmin: 0, zmax: 1000 });
    expect((data[0].colorbar as { title: { text: string } }).title.text).toBe("W/cm²/sr");
    expect(data[0].colorbar).toMatchObject({ exponentformat: "power" });
    expect(layout.yaxis).toMatchObject({ scaleanchor: "x", title: { text: "y (mm)" } });
  });

  it("colors the logarithm of the positive values on a logarithmic scale", () => {
    const { data } = imageFigure(image, { log: true });
    expect(data[0].z).toEqual([[null, 1, null], [2, 3, 0]]);
    expect(data[0]).toMatchObject({ zmin: 0, zmax: 3 });
    expect(data[0].colorbar).toMatchObject({ tickprefix: "10<sup>", dtick: 1 });
  });

  it("keeps a locked range, and opens on the region with signal", () => {
    const { data, layout } = imageFigure({ ...image, window: [-0.5, 0.5, 0, 1] }, { range: [5, 50] });
    expect(data[0]).toMatchObject({ zmin: 5, zmax: 50 });
    expect((layout.xaxis as { range: number[] }).range).toEqual([-0.5, 0.5]);
    expect((layout.yaxis as { range: number[] }).range).toEqual([0, 1]);
    expect((imageFigure({ ...image, window: null }).layout.xaxis as { range?: number[] }).range).toBeUndefined();
  });

  it("fills the pane with a capsule map over two angles, with the map's axis labels", () => {
    const { layout } = imageFigure({ ...image, kind: "capsule", xlabel: "φ (°)", ylabel: "θ (°)" });
    expect((layout.yaxis as { scaleanchor?: string }).scaleanchor).toBeUndefined();
    expect(layout.xaxis).toMatchObject({ title: { text: "φ (°)" } });
  });
});

describe("colorscale", () => {
  it("runs from the low end of the color map to its high end", () => {
    const scale = colorscale("inferno", 3);
    expect(scale.map(([fraction]) => fraction)).toEqual([0, 0.5, 1]);
    expect(scale[0][1]).toBe("rgb(0,0,4)");
    expect(scale[2][1]).toBe("rgb(252,255,164)");
  });
});
