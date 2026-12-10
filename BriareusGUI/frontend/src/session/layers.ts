// Scene layers as typed arrays. The server encodes a layer as a single buffer
// (`encode_layer` in `src/server/buffers.jl`) with four magic bytes, the header byte count,
// a JSON header, and little-endian arrays. `decodeLayer` returns views into that buffer
// without a copy.

import { LAYER_MAGIC, type ArrayDescriptor, type LayerHeader, type SceneLayerName } from "../protocol";

export type NumberArray = Float32Array | Int32Array | Uint8Array;

export interface Triangles {
  kind: "triangles";
  /** Three numbers per position. */
  positions: Float32Array;
  /** One unit normal per position. */
  normals: Float32Array;
  /** Position indices from 0, three per triangle. Empty when each three positions form a triangle. */
  faces: Int32Array;
  /** Four numbers per color: one color per position, one color for all, or none. */
  colors: Float32Array;
}

export interface Segments {
  kind: "segments";
  /** Two positions per segment. */
  positions: Float32Array;
  colors: Float32Array;
}

export interface Points {
  kind: "points";
  positions: Float32Array;
  colors: Float32Array;
}

export interface Labels {
  kind: "labels";
  positions: Float32Array;
  texts: string[];
}

export interface ArrayField {
  kind: "array";
  data: NumberArray;
  /** The count of numbers per item. */
  size: number;
}

export interface ValueField {
  kind: "value";
  value: unknown;
}

export type LayerFieldData = Triangles | Segments | Points | Labels | ArrayField | ValueField;

export interface Layer {
  name: SceneLayerName;
  revision: number;
  fields: Record<string, LayerFieldData>;
}

function view(buffer: ArrayBuffer, start: number, d: ArrayDescriptor): NumberArray {
  const count = d.length * d.size;
  const offset = start + d.offset;
  if (d.dtype === "float32") return new Float32Array(buffer, offset, count);
  if (d.dtype === "int32") return new Int32Array(buffer, offset, count);
  return new Uint8Array(buffer, offset, count);
}

/** Decode a layer buffer. The typed arrays are views into `buffer`. */
export function decodeLayer(buffer: ArrayBuffer): Layer {
  const bytes = new Uint8Array(buffer);
  const magic = String.fromCharCode(...bytes.subarray(0, 4));
  if (bytes.length < 8 || magic !== LAYER_MAGIC) throw new Error("the buffer is not a scene layer");
  const headerLength = new DataView(buffer).getUint32(4, true);
  const start = 8 + headerLength;
  const header = JSON.parse(new TextDecoder().decode(bytes.subarray(8, start))) as LayerHeader;
  const fields: Record<string, LayerFieldData> = {};
  const f32 = (d: ArrayDescriptor) => view(buffer, start, d) as Float32Array;
  for (const [key, field] of Object.entries(header.fields)) {
    if (field.kind === "triangles") {
      fields[key] = {
        kind: "triangles",
        positions: f32(field.positions),
        normals: f32(field.normals),
        faces: view(buffer, start, field.faces) as Int32Array,
        colors: f32(field.colors),
      };
    } else if (field.kind === "segments" || field.kind === "points") {
      fields[key] = { kind: field.kind, positions: f32(field.positions), colors: f32(field.colors) };
    } else if (field.kind === "labels") {
      fields[key] = { kind: "labels", positions: f32(field.positions), texts: field.texts };
    } else if (field.kind === "array") {
      fields[key] = { kind: "array", data: view(buffer, start, field), size: field.size };
    } else {
      fields[key] = { kind: "value", value: field.value };
    }
  }
  return { name: header.layer, revision: header.revision, fields };
}

/** Request a layer's buffer from the server and decode it. */
export async function fetchLayer(url: string): Promise<Layer> {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`the layer request failed with status ${response.status}`);
  return decodeLayer(await response.arrayBuffer());
}

/** A field of a layer with the expected kind, or `undefined`. */
export function field<K extends LayerFieldData["kind"]>(
  layer: Layer | undefined,
  key: string,
  kind: K,
): Extract<LayerFieldData, { kind: K }> | undefined {
  const f = layer?.fields[key];
  return f !== undefined && f.kind === kind ? (f as Extract<LayerFieldData, { kind: K }>) : undefined;
}

/** The value of a `value` field. */
export function value<T>(layer: Layer | undefined, key: string): T | undefined {
  return field(layer, key, "value")?.value as T | undefined;
}
