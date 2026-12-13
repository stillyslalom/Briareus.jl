// The cutaway on the GPU. The server sends the body and the highlight as whole triangles
// and the `cut` layer as the region to remove (`scene_layers(sess; clip = false)`), and the
// materials of those objects discard the fragments that lie in the region. A change of
// the cut then updates a few uniforms, without new geometry. `isRemoved` is the same test
// on the CPU, for the ray cast under the pointer.

import * as THREE from "three";
import { field, value, type Layer } from "../session/layers";
import type { MenuItem } from "../shell/overlays";
import { dot, type Vec3 } from "./camera";

/** The region that the cutaway removes from the cut components (`CutRegion` in `cutaway.jl`). */
export interface CutRegion {
  kind: "none" | "sector" | "plane";
  /** The sector's axis, and the two directions that its azimuth is measured from and toward. */
  axis: Vec3;
  from: Vec3;
  toward: Vec3;
  /** The sector's center azimuth and its width (degrees). */
  azimuth: number;
  width: number;
  /** The sector's bounds along the axis (mm), infinite when unbounded. */
  low: number;
  high: number;
  /** The plane: the cut removes the points with `normal · p > offset`. */
  normal: Vec3;
  offset: number;
}

export const NO_CUT: CutRegion = {
  kind: "none",
  axis: [0, 0, 1],
  from: [1, 0, 0],
  toward: [0, 1, 0],
  azimuth: 0,
  width: 0,
  low: -Infinity,
  high: Infinity,
  normal: [1, 0, 0],
  offset: 0,
};

/** The region that a `cut` layer describes. A missing bound of the range is unbounded. */
export function cutRegionOf(layer: Layer | undefined): CutRegion {
  const kind = value<string>(layer, "kind");
  if (kind !== "sector" && kind !== "plane") return NO_CUT;
  const [low, high] = value<(number | null)[]>(layer, "range") ?? [null, null];
  return {
    kind,
    axis: value<Vec3>(layer, "axis") ?? NO_CUT.axis,
    from: value<Vec3>(layer, "from") ?? NO_CUT.from,
    toward: value<Vec3>(layer, "toward") ?? NO_CUT.toward,
    azimuth: value<number>(layer, "azimuth") ?? 0,
    width: value<number>(layer, "width") ?? 0,
    low: low ?? -Infinity,
    high: high ?? Infinity,
    normal: value<Vec3>(layer, "normal") ?? NO_CUT.normal,
    offset: value<number>(layer, "offset") ?? 0,
  };
}

/**
 * Whether the cut removes the point `p` of a cut component. A sector removes the points
 * within half its width of its center azimuth about the axis, and within its bounds along
 * the axis. A plane removes the points on the side that its normal points to.
 */
export function isRemoved(r: CutRegion, p: Vec3): boolean {
  if (r.kind === "plane") return dot(r.normal, p) > r.offset;
  if (r.kind !== "sector") return false;
  const z = dot(r.axis, p);
  if (z < r.low || z > r.high) return false;
  const x = dot(r.from, p);
  const y = dot(r.toward, p);
  const center = (r.azimuth * Math.PI) / 180;
  const along = x * Math.cos(center) + y * Math.sin(center);
  const across = y * Math.cos(center) - x * Math.sin(center);
  if (along === 0 && across === 0) return false;
  return Math.abs(Math.atan2(across, along)) < (r.width * Math.PI) / 360;
}

/**
 * One number per position, 1 where the cut applies: `source[i]` is the target triangle
 * (from 1, or 0 for none) of item `i`, which has `corners` positions, `component` is the
 * component index (from 1) of each target triangle, and `cut` marks the cut components.
 */
export function cutFlags(source: ArrayLike<number>, corners: number, component: ArrayLike<number> | undefined, cut: ArrayLike<number> | undefined): Float32Array {
  const out = new Float32Array(corners * source.length);
  if (component === undefined || cut === undefined) return out;
  for (let i = 0; i < source.length; i++) {
    const k = source[i];
    if (k > 0 && cut[component[k - 1] - 1] === 1) out.fill(1, corners * i, corners * (i + 1));
  }
  return out;
}

/** The cut components of a `cut` layer: one number per target component, 1 for a cut one. */
export function cutComponents(layer: Layer | undefined): ArrayLike<number> | undefined {
  return field(layer, "components", "array")?.data;
}

/**
 * The handle of a section plane: an arrow of `length` along the normal, from the point of
 * the plane that is nearest to `center`. A sector cut has no handle.
 */
export function planeHandle(r: CutRegion, center: Vec3, length: number): { base: Vec3; tip: Vec3 } | null {
  if (r.kind !== "plane") return null;
  const d = r.offset - dot(r.normal, center);
  const base: Vec3 = [center[0] + d * r.normal[0], center[1] + d * r.normal[1], center[2] + d * r.normal[2]];
  return { base, tip: [base[0] + length * r.normal[0], base[1] + length * r.normal[1], base[2] + length * r.normal[2]] };
}

/**
 * The change of a plane's offset (mm) for a pointer movement of `move` pixels, where the
 * handle of `length` mm is drawn from the pixel `a` to the pixel `b`: the movement along
 * the drawn arrow, at the arrow's scale. An arrow that points at the viewer is too short
 * on the screen to drag, and the change is then zero.
 */
export function handleShift(a: readonly [number, number], b: readonly [number, number], length: number, move: readonly [number, number]): number {
  const s = [b[0] - a[0], b[1] - a[1]];
  const size = s[0] * s[0] + s[1] * s[1];
  return size < 16 ? 0 : ((move[0] * s[0] + move[1] * s[1]) / size) * length;
}

/** The distance (pixels) from the pixel `p` to the segment from `a` to `b`. */
export function segmentDistance(p: readonly [number, number], a: readonly [number, number], b: readonly [number, number]): number {
  const s = [b[0] - a[0], b[1] - a[1]];
  const size = s[0] * s[0] + s[1] * s[1];
  const t = size > 0 ? Math.min(1, Math.max(0, ((p[0] - a[0]) * s[0] + (p[1] - a[1]) * s[1]) / size)) : 0;
  return Math.hypot(p[0] - a[0] - t * s[0], p[1] - a[1] - t * s[1]);
}

/**
 * Return the lower and upper sector bounds from the range-dialog text, which contains two
 * numbers separated by a comma. An empty bound means that the sector is unbounded on that
 * side. The bounds stay text, because the presenter parses them and reports a bound that
 * is not a number.
 */
export function rangeBounds(text: string): [string, string] {
  const [low = "", high = ""] = text.split(",").map((part) => part.trim());
  return [low, high];
}

/**
 * Return one checked line per component that the cutaway can cut, for the cutaway menu's
 * submenu. `choices` are the component names, `labels` their labels, and `cut` the names
 * that are cut. A line's command calls `toggle` with the component name and its new state.
 */
export function cutComponentItems(choices: readonly string[], labels: readonly string[], cut: readonly string[], toggle: (name: string, on: boolean) => void): MenuItem[] {
  return choices.map((name, k) => {
    const on = cut.includes(name);
    return { text: labels[k] ?? name, checked: on, run: () => toggle(name, !on) };
  });
}

/** A plane offset (mm) as the dialog shows it: at most four decimals, without trailing zeros. */
export function formatOffset(offset: number): string {
  return String(+offset.toFixed(4));
}

const VERTEX_DECLARATIONS = /* glsl */ `
attribute float cutFlag;
varying float vCutFlag;
varying vec3 vCutPosition;
`;

const VERTEX_BODY = /* glsl */ `
vCutFlag = cutFlag;
vCutPosition = (modelMatrix * vec4(position, 1.0)).xyz;
`;

// The test of `isRemoved`. The azimuth from the sector's center comes from the point's
// components along the center direction and across it, so no angle wraps around.
const FRAGMENT_DECLARATIONS = /* glsl */ `
uniform int cutKind;
uniform vec3 cutAxis;
uniform vec3 cutFrom;
uniform vec3 cutToward;
uniform vec2 cutCenter;
uniform float cutHalfWidth;
uniform vec2 cutRange;
uniform vec3 cutNormal;
uniform float cutOffset;
varying float vCutFlag;
varying vec3 vCutPosition;
bool cutRemoved(vec3 p) {
  if (cutKind == 2) return dot(cutNormal, p) > cutOffset;
  if (cutKind != 1) return false;
  float z = dot(cutAxis, p);
  if (z < cutRange.x || z > cutRange.y) return false;
  float x = dot(cutFrom, p);
  float y = dot(cutToward, p);
  float along = x * cutCenter.x + y * cutCenter.y;
  float across = y * cutCenter.x - x * cutCenter.y;
  if (along == 0.0 && across == 0.0) return false;
  return abs(atan(across, along)) < cutHalfWidth;
}
`;

const FRAGMENT_BODY = /* glsl */ `
if (vCutFlag > 0.5 && cutRemoved(vCutPosition)) discard;
`;

/** The shader's number for an unbounded end of the range, which a uniform cannot hold as infinity. */
const UNBOUNDED = 1e30;

/**
 * The uniforms of the cut, shared by every material that `applyTo` prepares. `set` moves
 * the cut for all of them.
 */
export class CutShader {
  private readonly uniforms = {
    cutKind: { value: 0 },
    cutAxis: { value: new THREE.Vector3(0, 0, 1) },
    cutFrom: { value: new THREE.Vector3(1, 0, 0) },
    cutToward: { value: new THREE.Vector3(0, 1, 0) },
    cutCenter: { value: new THREE.Vector2(1, 0) },
    cutHalfWidth: { value: 0 },
    cutRange: { value: new THREE.Vector2(-UNBOUNDED, UNBOUNDED) },
    cutNormal: { value: new THREE.Vector3(1, 0, 0) },
    cutOffset: { value: 0 },
  };

  set(r: CutRegion): void {
    const u = this.uniforms;
    const center = (r.azimuth * Math.PI) / 180;
    u.cutKind.value = r.kind === "sector" ? 1 : r.kind === "plane" ? 2 : 0;
    u.cutAxis.value.set(...r.axis);
    u.cutFrom.value.set(...r.from);
    u.cutToward.value.set(...r.toward);
    u.cutCenter.value.set(Math.cos(center), Math.sin(center));
    u.cutHalfWidth.value = (r.width * Math.PI) / 360;
    u.cutRange.value.set(Math.max(r.low, -UNBOUNDED), Math.min(r.high, UNBOUNDED));
    u.cutNormal.value.set(...r.normal);
    u.cutOffset.value = r.offset;
  }

  /**
   * Make a mesh or line material discard the removed region where the geometry's `cutFlag`
   * attribute is 1. The geometry needs that attribute, one number per position.
   */
  applyTo(material: THREE.Material): void {
    material.onBeforeCompile = (shader) => {
      Object.assign(shader.uniforms, this.uniforms);
      shader.vertexShader = shader.vertexShader
        .replace("#include <common>", `#include <common>${VERTEX_DECLARATIONS}`)
        .replace("#include <begin_vertex>", `#include <begin_vertex>${VERTEX_BODY}`);
      shader.fragmentShader = shader.fragmentShader
        .replace("#include <common>", `#include <common>${FRAGMENT_DECLARATIONS}`)
        .replace("#include <clipping_planes_fragment>", `#include <clipping_planes_fragment>${FRAGMENT_BODY}`);
    };
    // One program serves every material with the cut, and none without it.
    material.customProgramCacheKey = () => "briareus-cut";
  }
}
