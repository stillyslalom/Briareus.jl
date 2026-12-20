// The client against a running session server. `npm run test:server` starts
// `briareus serve` (see `scripts/serve.mjs`) and drives it over the WebSocket and HTTP.

import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { startServer } from "../scripts/serve.mjs";
import type { ViewMessage } from "../src/protocol";
import type { ChartPayload } from "../src/plots/figures";
import { SessionClient } from "../src/session/client";
import { decodeLayer, fetchLayer, field, value } from "../src/session/layers";
import { applyChanges, applyState, initialState, type SessionState } from "../src/session/store";
import { cutRegionOf, isRemoved } from "../src/viewport/cut";

let server: Awaited<ReturnType<typeof startServer>>;
let client: SessionClient;
let state: SessionState = initialState;
const views: ViewMessage[] = [];
let onDisconnect: () => void;
const disconnected = new Promise<void>((resolve) => { onDisconnect = resolve; });

beforeAll(async () => {
  server = await startServer();
  client = new SessionClient(
    { host: "127.0.0.1", port: server.port, token: server.token },
    {
      state: (message) => (state = applyState(state, message)),
      changes: (message) => (state = applyChanges(state, message)),
      view: (message) => views.push(message),
      closed: () => onDisconnect(),
    },
  );
  await client.ready;
}, 600_000);

afterAll(async () => {
  try {
    if (client) {
      client.close();
      await disconnected;
    }
  } finally {
    server?.stop();
  }
});

describe("a session server", () => {
  it("sends the state on connection", () => {
    expect(state.connection).toBe("open");
    expect(state.rows.treeModel!.length).toBeGreaterThan(0);
    expect(state.rows.treeModel![0].id).toBe("target");
    expect(state.layers.body).toBeGreaterThan(0);
    expect(typeof state.properties.status).toBe("string");
  });

  it("serves the body layer as typed arrays", async () => {
    const layer = await fetchLayer(client.layerUrl("body"));
    expect(layer.revision).toBe(state.layers.body);
    const opaque = field(layer, "opaque", "triangles")!;
    const source = field(layer, "opaque_source", "array")!;
    expect(opaque.positions.length).toBeGreaterThan(0);
    expect(opaque.positions.length).toBe(9 * source.data.length);
    expect(opaque.normals.length).toBe(opaque.positions.length);
    const n = opaque.normals;
    let unit = true;
    for (let i = 0; i < n.length; i += 3) unit &&= Math.abs(Math.hypot(n[i], n[i + 1], n[i + 2]) - 1) < 1e-4;
    expect(unit).toBe(true);
    const coloring = await fetchLayer(client.layerUrl("coloring"));
    const colors = field(coloring, "colors", "array")!;
    expect(colors.size).toBe(4);
    expect(Math.max(...source.data)).toBeLessThanOrEqual(colors.data.length / 4);
  });

  it("serves whole triangles and the cut as data", async () => {
    const body = await fetchLayer(client.layerUrl("body"));
    const cut = await fetchLayer(client.layerUrl("cut"));
    // every drawn triangle arrives once, uncut, and the cut layer contains the region
    const source = Array.from(field(body, "opaque_source", "array")!.data);
    expect(new Set(source).size).toBe(source.length);
    const region = cutRegionOf(cut);
    expect(region.kind).toBe("sector");
    expect(region.width).toBe(state.properties.cutWidth);
    expect(region.azimuth).toBe(state.properties.cutAzimuth);
    const components = field(cut, "components", "array")!.data;
    const names = value<string[]>(body, "components")!;
    expect(components.length).toBe(names.length);
    const cutNames = names.filter((_, i) => components[i] === 1);
    expect([...cutNames].sort()).toEqual([...state.properties.cutSet!].sort());
    const sections = field(cut, "sections", "segments")!;
    expect(sections.positions.length).toBeGreaterThan(0);
    // The edges of a quadrant cut lie on its two bounding half-planes, where the test of
    // the removed region changes sides.
    const p = sections.positions;
    let onBoundary = true;
    for (let i = 0; i < p.length; i += 3) {
      const out = Math.hypot(p[i], p[i + 1]) * 1e-4;
      const near = [-1, 1].map((s) => isRemoved(region, [p[i] + s * out * p[i + 1], p[i + 1] - s * out * p[i], p[i + 2]]));
      onBoundary &&= near[0] !== near[1];
    }
    expect(onBoundary).toBe(true);
    // a change of the cut leaves the body as it is
    const before = { ...state.layers };
    await client.call("br_cut_width", 180);
    expect(state.layers.cut).toBeGreaterThan(before.cut!);
    expect(state.layers.body).toBe(before.body);
    expect(cutRegionOf(await fetchLayer(client.layerUrl("cut"))).width).toBe(180);
    await client.call("br_cut_width", 90);
  });

  it("rejects a layer request without the token", async () => {
    const response = await fetch(`http://127.0.0.1:${server.port}/layer/body`);
    expect(response.status).toBe(401);
    expect(() => decodeLayer(new ArrayBuffer(4))).toThrow();
  });

  it("sends a command's changes before its reply", async () => {
    await client.call("br_select", "target");
    expect(state.rows.treeModel!.find((row) => row.id === "target")!.selected).toBe(true);
    expect(state.properties.selection).toBe("target");
  });

  it("picks and selects along a ray", async () => {
    const pick = await client.pick([0, -40, 0.3], [0, 1, 0], { select: true });
    expect(pick.kind).toBe("surface");
    expect(pick.triangle).toBeGreaterThan(0);
    expect(pick.distance).toBeGreaterThan(0);
    expect(state.properties.selection).toBe(pick.id);
    const miss = await client.pick([0, -40, 400], [0, 1, 0]);
    expect(miss.kind).toBe("none");
    // the readout text comes only on request
    expect(pick.text).toBeUndefined();
    expect((await client.pick([0, -40, 0.3], [0, 1, 0], { describe: true })).text).toMatch(
      /^Wall, at \(0\.000, −\d+\.\d{3}, 0\.300\) mm$/,
    );
    expect((await client.pick([0, -40, 400], [0, 1, 0], { describe: true })).text).toBe("");
  });

  it("sends the view along a selected beam with its direction", async () => {
    const group = state.rows.treeModel!.find((row) => row.id.startsWith("group:"))!;
    await client.call("br_select", group.id);
    views.length = 0;
    await client.call("br_look_along_beam");
    const look = views.find((message) => message.command === "look_along_beam")!;
    const direction = look.options.direction as number[];
    expect(Math.hypot(...direction)).toBeCloseTo(1, 12);
    expect(direction[2]).toBeLessThan(0); // the first group enters from above
    expect(look.options.center).toHaveLength(3);
    expect(look.options.radius as number).toBeGreaterThan(0);
  });

  it("sets the cut plane and the color scale from commands", async () => {
    await client.call("br_cut_plane", "x");
    await client.call("br_cut_offset", -1.25);
    const plane = cutRegionOf(await fetchLayer(client.layerUrl("cut")));
    expect(plane.kind).toBe("plane");
    expect(plane.normal).toEqual([1, 0, 0]);
    expect(plane.offset).toBeCloseTo(-1.25, 12);
    await client.call("br_cut_width", 90);
    // a coloring by component has no adjustable scale
    const coloring = await fetchLayer(client.layerUrl("coloring"));
    expect(value<boolean>(coloring, "adjustable")).toBe(false);
    expect(value<boolean>(coloring, "log")).toBe(false);
  });

  it("reports the scene's spheres", async () => {
    const bounds = await client.bounds();
    expect(bounds.target!.radius).toBeGreaterThan(0);
    expect(bounds.overlay!.radius).toBeGreaterThanOrEqual(bounds.target!.radius);
    expect(bounds.selection!.radius).toBeGreaterThan(0);
  });

  it("rejects an unknown request and keeps the connection", async () => {
    // @ts-expect-error the name is not a command
    await expect(client.call("br_no_such_command")).rejects.toThrow();
    expect((await client.bounds()).target).not.toBeNull();
  });

  it("synchronizes model overlays and charts with the history slider", async () => {
    await client.call("br_set_resolution", "coarse");
    await client.call("br_time_shape", "n221204");
    for (const key of ["cbet", "bubble", "rocket"]) await client.call("br_time_model", key, true);
    await client.call("br_time_run");
    await vi.waitFor(() => expect(state.properties.timeHasHistory, state.properties.timeStatus).toBe(true), { timeout: 240_000, interval: 100 });
    expect(state.properties.timeReadouts).toHaveLength(3);
    const peak = await fetchLayer(client.layerUrl("models"));
    expect(field(peak, "cbet", "segments")!.positions.length).toBeGreaterThan(0);
    expect(field(peak, "bubble", "triangles")!.positions.length).toBeGreaterThan(0);
    const radius = field(peak, "rocket", "segments")!.positions[0];
    const section = async () => (await client.plot("rz") as ChartPayload).left.series;
    const atPeak = await section();
    expect(atPeak.map((s) => s.label)).toEqual(expect.arrayContaining(["CBET gain", "CBET loss", "Wall bubble"]));
    expect(Math.max(...atPeak.find((s) => s.label === "Ablation front")!.y.map(Number))).toBeCloseTo(radius, 6);
    await client.call("br_time_step", 1);
    const first = await fetchLayer(client.layerUrl("models"));
    expect(first.revision).toBeGreaterThan(peak.revision);
    expect(field(first, "rocket", "segments")!.positions[0]).toBeGreaterThan(radius);
    const atStart = await section();
    expect(atStart.some((s) => s.label === "Wall bubble")).toBe(false);
    expect(Math.max(...atStart.find((s) => s.label === "Ablation front")!.y.map(Number))).toBeGreaterThan(radius);
    for (const chart of ["cbet", "bubble", "rocket"]) {
      expect(await client.plot("time_chart", { chart })).toMatchObject({ chart, cursor: state.properties.timeTimes![0], empty: "" });
    }
    await client.call("br_time_mode", "beams");
    expect(state.properties.timeReadouts).toEqual([]);
    expect((await section()).some((s) => s.label === "Ablation front")).toBe(false);
    expect(field(await fetchLayer(client.layerUrl("models")), "rocket", "segments")!.positions).toHaveLength(0);
  }, 300_000);
});
