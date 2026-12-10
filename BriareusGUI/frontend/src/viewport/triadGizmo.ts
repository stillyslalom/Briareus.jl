// The placement triad as Three.js objects. The 3D view draws the gizmo in a separate
// pass after it clears the depth buffer, so no part and no beam volume hides a handle. The
// preview of a drag shows the moved components at the place that the session returns.

import * as THREE from "three";
import { field, value, type Layer } from "../session/layers";
import type { Vec3 } from "./camera";
import { ARROW_START, PLANE_SPAN, RING_RADIUS, type Handle, type TriadFrame } from "./triad";

const AXIS_COLORS = [0xd43c3c, 0x2e9c48, 0x2f6fde] as const;
const HOT_COLOR = 0xffd91a;
const PREVIEW_COLOR = 0x1a99ff;
const PREVIEW_OPACITY = 0.35;
// Sizes as fractions of the arrow length.
const SHAFT_RADIUS = 0.018;
const HEAD_RADIUS = 0.06;
const HEAD_LENGTH = 0.2;
const RING_TUBE = 0.012;
const HOT_SCALE = 1.6;

/** A rigid move of some components: the names and a 3 × 4 matrix by column (`br_triad_preview`). */
export interface TriadMove {
  components: string[];
  matrix: number[];
}

const basic = (color: number, opacity = 1) =>
  new THREE.MeshBasicMaterial({ color, opacity, transparent: opacity < 1, depthWrite: opacity === 1, side: THREE.DoubleSide });

// The rotation that takes the gizmo's local axes (x, y, z) to axes k, k + 1, and k + 2 of the frame.
function cyclic(k: number): THREE.Matrix4 {
  const e = (j: number) => new THREE.Vector3().setComponent((((j - 1) % 3) + 3) % 3, 1);
  return new THREE.Matrix4().makeBasis(e(k), e(k + 1), e(k + 2));
}

interface Part {
  handle: Handle;
  meshes: THREE.Mesh[];
  /** The meshes whose thickness grows on the hot handle. */
  thin: THREE.Mesh[];
  color: number;
  opacity: number;
}

export class TriadGizmo {
  /** The gizmo, in a separate scene. */
  readonly scene = new THREE.Scene();
  private readonly root = new THREE.Group();
  private readonly parts: Part[] = [];
  private readonly aims = new THREE.Points(new THREE.BufferGeometry(), new THREE.PointsMaterial({ color: PREVIEW_COLOR, size: 7, sizeAttenuation: false }));
  /** The preview of a drag, which the 3D view adds to the scene of the target. */
  readonly preview = new THREE.Group();
  private previewKey = "";

  constructor() {
    for (let k = 1; k <= 3; k++) {
      const color = AXIS_COLORS[k - 1];
      const turn = cyclic(k);
      // An arrow along the local x axis: a shaft and a head.
      const shaftLength = 1 - ARROW_START - HEAD_LENGTH;
      const shaft = new THREE.Mesh(new THREE.CylinderGeometry(SHAFT_RADIUS, SHAFT_RADIUS, shaftLength, 12).rotateZ(-Math.PI / 2).translate(ARROW_START + shaftLength / 2, 0, 0), basic(color));
      const head = new THREE.Mesh(new THREE.ConeGeometry(HEAD_RADIUS, HEAD_LENGTH, 20).rotateZ(-Math.PI / 2).translate(1 - HEAD_LENGTH / 2, 0, 0), basic(color));
      this.add({ kind: "move", axis: k }, [shaft, head], [shaft], color, 1, turn);
      // A ring about the local x axis.
      const ring = new THREE.Mesh(new THREE.TorusGeometry(RING_RADIUS, RING_TUBE, 8, 96).rotateY(Math.PI / 2), basic(color));
      this.add({ kind: "turn", axis: k }, [ring], [], color, 1, turn);
      // A square in the local y–z plane.
      const [s, t] = PLANE_SPAN;
      const square = new THREE.Mesh(new THREE.PlaneGeometry(t - s, t - s).rotateY(Math.PI / 2).translate(0, (s + t) / 2, (s + t) / 2), basic(color, 0.4));
      this.add({ kind: "plane", axis: k }, [square], [], color, 0.4, turn);
    }
    this.aims.frustumCulled = false;
    this.aims.visible = false;
    this.root.visible = false;
    this.scene.add(this.root, this.aims);
  }

  private add(handle: Handle, meshes: THREE.Mesh[], thin: THREE.Mesh[], color: number, opacity: number, turn: THREE.Matrix4): void {
    for (const mesh of meshes) {
      mesh.geometry.applyMatrix4(turn);
      this.root.add(mesh);
    }
    this.parts.push({ handle, meshes, thin, color, opacity });
  }

  get visible(): boolean {
    return this.root.visible;
  }

  /** Show the triad at a frame with arrows `length` mm long, or hide it for `null`. */
  place(frame: TriadFrame | null, length: number): void {
    this.root.visible = frame !== null;
    if (frame === null) return;
    const [x, y, z] = frame.axes.map((e) => new THREE.Vector3(...e));
    this.root.matrix.makeBasis(x, y, z).scale(new THREE.Vector3(length, length, length)).setPosition(...frame.origin);
    this.root.matrixAutoUpdate = false;
    this.root.matrixWorldNeedsUpdate = true;
  }

  /** Draw one handle in the highlight color, or none for `null`. */
  highlight(hot: Handle | null): void {
    for (const part of this.parts) {
      const on = hot !== null && hot.kind === part.handle.kind && hot.axis === part.handle.axis;
      for (const mesh of part.meshes) {
        const material = mesh.material as THREE.MeshBasicMaterial;
        material.color.setHex(on ? HOT_COLOR : part.color);
        material.opacity = on && part.opacity < 1 ? 0.7 : part.opacity;
      }
      if (part.handle.kind === "turn") {
        // A torus has no axis to scale along, so the hot ring is drawn a little larger.
        part.meshes[0].scale.setScalar(on ? 1.015 : 1);
      }
      for (const mesh of part.thin) {
        const axis = (part.handle.axis - 1) % 3;
        mesh.scale.set(axis === 0 ? 1 : on ? HOT_SCALE : 1, axis === 1 ? 1 : on ? HOT_SCALE : 1, axis === 2 ? 1 : on ? HOT_SCALE : 1);
      }
    }
  }

  /**
   * Show the components of each move at their new place, as translucent copies of the
   * body layer's triangles and wires, and the moved aim points. `null` removes the preview.
   */
  setPreview(body: Layer | undefined, moves: readonly TriadMove[] | null, aims: readonly Vec3[] = []): void {
    const key = moves === null ? "" : moves.map((move) => move.components.join(",")).join(";");
    if (key !== this.previewKey) {
      this.previewKey = key;
      for (const child of [...this.preview.children]) {
        (child as THREE.Mesh).geometry.dispose();
        ((child as THREE.Mesh).material as THREE.Material).dispose();
        this.preview.remove(child);
      }
      for (const move of moves ?? []) this.preview.add(...previewObjects(body, new Set(move.components)));
    }
    let child = 0;
    for (const move of moves ?? []) {
      const m = move.matrix;
      const matrix = new THREE.Matrix4().set(m[0], m[3], m[6], m[9], m[1], m[4], m[7], m[10], m[2], m[5], m[8], m[11], 0, 0, 0, 1);
      // Each move has two objects: its triangles and its wires.
      for (let i = 0; i < 2; i++) {
        const object = this.preview.children[child++];
        object.matrix.copy(matrix);
        object.matrixWorldNeedsUpdate = true;
      }
    }
    this.aims.visible = aims.length > 0;
    this.aims.geometry.setAttribute("position", new THREE.BufferAttribute(Float32Array.from(aims.flat()), 3));
  }

  dispose(): void {
    this.setPreview(undefined, null);
    for (const part of this.parts) {
      for (const mesh of part.meshes) {
        mesh.geometry.dispose();
        (mesh.material as THREE.Material).dispose();
      }
    }
    this.aims.geometry.dispose();
    (this.aims.material as THREE.Material).dispose();
  }
}

// The positions of the drawn items of a body field whose component is one of `names`.
// An item has `corners` positions, and `source` gives the target triangle index for each item.
function pickPositions(body: Layer | undefined, positions: Float32Array | undefined, sourceKey: string, corners: number, names: ReadonlySet<string>): Float32Array {
  const source = field(body, sourceKey, "array")?.data;
  const component = field(body, "component", "array")?.data;
  const components = value<string[]>(body, "components") ?? [];
  if (positions === undefined || source === undefined || component === undefined) return new Float32Array();
  const span = 3 * corners;
  const out = new Float32Array(positions.length);
  let used = 0;
  for (let i = 0; i < source.length; i++) {
    if (!names.has(components[component[source[i] - 1] - 1])) continue;
    out.set(positions.subarray(span * i, span * (i + 1)), used);
    used += span;
  }
  return out.slice(0, used);
}

function previewObjects(body: Layer | undefined, names: ReadonlySet<string>): [THREE.Mesh, THREE.LineSegments] {
  const opaque = pickPositions(body, field(body, "opaque", "triangles")?.positions, "opaque_source", 3, names);
  const translucent = pickPositions(body, field(body, "translucent", "triangles")?.positions, "translucent_source", 3, names);
  const triangles = new Float32Array(opaque.length + translucent.length);
  triangles.set(opaque);
  triangles.set(translucent, opaque.length);
  const wires = pickPositions(body, field(body, "wire", "segments")?.positions, "wire_source", 2, names);
  const geometry = (positions: Float32Array) => new THREE.BufferGeometry().setAttribute("position", new THREE.BufferAttribute(positions, 3));
  const mesh = new THREE.Mesh(geometry(triangles), basic(PREVIEW_COLOR, PREVIEW_OPACITY));
  const lines = new THREE.LineSegments(geometry(wires), new THREE.LineBasicMaterial({ color: PREVIEW_COLOR }));
  for (const object of [mesh, lines]) {
    object.matrixAutoUpdate = false;
    object.frustumCulled = false;
  }
  return [mesh, lines];
}
