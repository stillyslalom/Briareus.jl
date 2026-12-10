import { describe, expect, it } from "vitest";
import type { ChangesMessage, StateMessage } from "../protocol";
import { endpointFromQuery } from "./client";
import { decodeLayer, field, value } from "./layers";
import { applyChanges, applyState, initialState } from "./store";

// Encode a layer as `encode_layer` in `src/server/buffers.jl` does. The buffer starts with
// the magic number and the header's byte count, followed by the JSON header padded to four
// bytes and the little-endian arrays.
function encode(header: object, data: ArrayBuffer): ArrayBuffer {
  let text = JSON.stringify(header);
  text += " ".repeat((4 - ((8 + text.length) % 4)) % 4);
  const out = new Uint8Array(8 + text.length + data.byteLength);
  out.set([..."BRL1"].map((c) => c.charCodeAt(0)));
  new DataView(out.buffer).setUint32(4, text.length, true);
  out.set(new TextEncoder().encode(text), 8);
  out.set(new Uint8Array(data), 8 + text.length);
  return out.buffer;
}

describe("the layer decoder", () => {
  const data = new ArrayBuffer(64);
  new Float32Array(data, 0, 9).set([0, 0, 0, 1, 0, 0, 0, 1, 0]);
  new Float32Array(data, 36, 4).set([0.1, 0.2, 0.3, 1]);
  new Int32Array(data, 52, 1).set([7]);
  new Uint8Array(data, 56, 3).set([1, 0, 1]);
  const header = {
    layer: "body",
    revision: 12,
    fields: {
      opaque: {
        kind: "triangles",
        positions: { dtype: "float32", offset: 0, length: 3, size: 3 },
        normals: { dtype: "float32", offset: 0, length: 3, size: 3 },
        faces: { dtype: "int32", offset: 52, length: 0, size: 3 },
        colors: { dtype: "float32", offset: 36, length: 1, size: 4 },
      },
      opaque_source: { kind: "array", dtype: "int32", offset: 52, length: 1, size: 1 },
      drawn: { kind: "array", dtype: "uint8", offset: 56, length: 3, size: 1 },
      style: { kind: "value", value: "rays" },
      names: { kind: "labels", positions: { dtype: "float32", offset: 0, length: 1, size: 3 }, texts: ["TCC"] },
    },
  };

  it("returns typed arrays that view the buffer", () => {
    const buffer = encode(header, data);
    const layer = decodeLayer(buffer);
    expect(layer.name).toBe("body");
    expect(layer.revision).toBe(12);
    const opaque = field(layer, "opaque", "triangles")!;
    expect([...opaque.positions]).toEqual([0, 0, 0, 1, 0, 0, 0, 1, 0]);
    expect(opaque.faces.length).toBe(0);
    expect(opaque.colors[2]).toBeCloseTo(0.3, 6);
    expect(opaque.positions.buffer).toBe(buffer);
    expect([...field(layer, "opaque_source", "array")!.data]).toEqual([7]);
    expect([...field(layer, "drawn", "array")!.data]).toEqual([1, 0, 1]);
    expect(value<string>(layer, "style")).toBe("rays");
    expect(field(layer, "names", "labels")!.texts).toEqual(["TCC"]);
    expect(field(layer, "style", "triangles")).toBeUndefined();
  });

  it("rejects a buffer without the magic bytes", () => {
    expect(() => decodeLayer(new ArrayBuffer(16))).toThrow();
  });
});

describe("the session store", () => {
  const state = {
    type: "state",
    protocol: 1,
    properties: { status: "ready", ortho: false },
    rows: { treeModel: [{ id: "target", selected: false }], beamModel: [] },
    layers: { body: 1, coloring: 1 },
  } as unknown as StateMessage;

  it("takes the state message whole", () => {
    const s = applyState(initialState, state);
    expect(s.connection).toBe("open");
    expect(s.properties.status).toBe("ready");
    expect(s.layers.body).toBe(1);
  });

  it("merges the changes of every domain and keeps unchanged members", () => {
    const before = applyState(initialState, state);
    const changes = {
      type: "changes",
      domains: {
        shell: { properties: { status: "selected" }, rows: {} },
        tree: { properties: {}, rows: { treeModel: [{ id: "target", selected: true }] } },
      },
      reshow: [],
      layers: { coloring: 2 },
    } as unknown as ChangesMessage;
    const after = applyChanges(before, changes);
    expect(after.properties).toEqual({ status: "selected", ortho: false });
    expect(after.rows.treeModel![0].selected).toBe(true);
    expect(after.rows.beamModel).toBe(before.rows.beamModel);
    expect(after.layers).toEqual({ body: 1, coloring: 2 });
    expect(after.reshow).toBe(before.reshow);
  });

  it("counts a request to show a row again and keeps the rest", () => {
    const before = applyState(initialState, state);
    const after = applyChanges(before, { type: "changes", domains: {}, reshow: [{ model: "beamModel", index: 0 }], layers: {} });
    expect(after.reshow).toBe(before.reshow + 1);
    expect(after.properties).toBe(before.properties);
    expect(after.layers).toBe(before.layers);
  });

  it("counts each request, also one that repeats the value of the last", () => {
    const request: ChangesMessage = { type: "changes", domains: { shell: { properties: { helpRequest: "topic:part.triad", status: "" }, rows: {} } }, reshow: [], layers: {} };
    const once = applyChanges(initialState, request);
    expect(once.requests).toEqual({ helpRequest: 1 });
    const twice = applyChanges(once, request);
    expect(twice.requests).toEqual({ helpRequest: 2 });
    expect(twice.properties.helpRequest).toBe("topic:part.triad");
    // A message without a request keeps the counts' identity.
    const other = applyChanges(twice, { type: "changes", domains: { shell: { properties: { status: "ready" }, rows: {} } }, reshow: [], layers: {} });
    expect(other.requests).toBe(twice.requests);
  });
});

describe("the endpoint", () => {
  it("comes from the page's query", () => {
    expect(endpointFromQuery("?port=4123&token=abc")).toEqual({ host: "127.0.0.1", port: 4123, token: "abc" });
    expect(endpointFromQuery("?port=4123")).toBeNull();
    expect(endpointFromQuery("?port=x&token=abc")).toBeNull();
  });
});
