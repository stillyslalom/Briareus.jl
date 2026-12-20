// The Three.js scene of the 3D view. `SceneView` draws only the scene layers that the
// server sends (`Controllers.scene_layers`), and it rebuilds a layer's objects when that
// layer arrives at a new revision.

import * as THREE from "three";
import type { SceneLayerName } from "../protocol";
import { field, value, type Layer, type Points, type Segments, type Triangles } from "../session/layers";
import { CadCamera, dot, sub, type Vec3 } from "./camera";
import { colormapColor, scaleFraction } from "./colormaps";
import { cutComponents, cutFlags, cutRegionOf, CutShader, isRemoved, NO_CUT, planeHandle, type CutRegion } from "./cut";
import { anchorMeshes, raycastMeshes } from "./raycast";
import { triadLength, type Handle, type TriadFrame } from "./triad";
import { TriadGizmo, type TriadMove } from "./triadGizmo";

/**
 * The depth-buffer method that preserves precision from the target's sub-millimeter
 * features to beams drawn to the chamber radius. `linear` is the plain depth buffer, which
 * needs tight clip planes.
 */
export type DepthMode = "logarithmic" | "reversed" | "linear";

/**
 * Return the depth mode of the view, which is the logarithmic depth buffer. The reversed
 * mode retains early depth rejection, which draws overlapping beam volumes faster, but its
 * precision comes from a floating-point depth buffer, and the canvas has a 24-bit
 * fixed-point one. There the depth step at distance `z` is about `z² / (near · 2²⁴)`, with the near plane at
 * 10⁻⁴ of the look-at distance: some 0.1 mm at 200 mm. That step is as thick as a
 * hohlraum wall, so the far side of a CAD wall showed through the near side, and beam
 * volumes flickered in front of and behind the target. The logarithmic buffer maintains a
 * relative step of about 10⁻⁶ over the whole range.
 */
export function preferredDepthMode(): DepthMode {
  return "logarithmic";
}

/** The opacity of the semi-transparent components (`TRANSLUCENT_ALPHA` in `scene_layers.jl`). */
const TRANSLUCENT_ALPHA = 0.3;
const DEFAULT_COLOR = [0.55, 0.55, 0.55, 1] as const;
const BACKGROUND = 0xf4f5f7;
// The handle of the section plane: its color, and its length as a fraction of the target radius.
const HANDLE_COLOR = 0x1f6feb;
const HANDLE_LENGTH = 0.45;
// The handle is drawn over the scene, so no part and no beam volume hides it.
const handleMaterial = () => new THREE.MeshBasicMaterial({ color: HANDLE_COLOR, depthTest: false, depthWrite: false, transparent: true });

// `LAYER_ORDER` ranks the layers' translucent surfaces from the first drawn to the last.
// Surfaces attached to the parts come first, and the volumes that pass through the parts
// follow.
const LAYER_ORDER: Record<SceneLayerName, number> = {
  ghost: 1,
  body: 2,
  openings: 3,
  highlight: 4,
  sweep: 5,
  comparison: 6,
  corridor: 7,
  sight: 8,
  unconverted: 9,
  beams: 10,
  selected_beams: 11,
  focus: 12,
  windows: 13,
  frames: 14,
  cut: 15,
  coloring: 16,
  measure: 17,
  models: 18,
};
const LINE_ORDER = 100;
// The positions of one pixel of a diagnostic image, which is drawn as two triangles.
const PIXEL_CORNERS = 6;

/** Whether `values` image values are one value per pixel of triangles with `coordinates` position coordinates. */
export function matchesPixels(values: number, coordinates: number): boolean {
  return values > 0 && 3 * PIXEL_CORNERS * values === coordinates;
}
// The measurements are drawn over the scene without a depth test, after every other layer,
// so no part hides a measured segment or its ends.
const OVERLAY_ORDER = 1000;
/** The opacity of the selected surface drawn over the parts in front of it. */
const XRAY_OPACITY = 0.2;
/** The layers whose text labels a saved picture of the view contains. */
const PICTURE_LABELS: readonly SceneLayerName[] = ["measure"];
// The triad's drag preview and the section plane's handle are drawn after every layer,
// because their groups have a higher order than the layers' groups, whose order is 0.
const PREVIEW_GROUP_ORDER = 1;
const HANDLE_GROUP_ORDER = 2;

/**
 * The `renderOrder` of a layer's object, which fixes the draw order of the translucent
 * objects. The renderer draws every opaque object first, with depth writes. A translucent
 * object is depth-tested against the opaque ones and writes no depth, so its color blends
 * over each translucent object drawn before it. Every object is at the origin, so without
 * this number Three.js would draw the translucent objects in their creation order, which
 * changes whenever a layer is rebuilt. The surfaces are drawn in the order of
 * `LAYER_ORDER`, and the translucent lines and points follow in the same layer order.
 */
export function drawOrder(layer: SceneLayerName, surface: boolean): number {
  return LAYER_ORDER[layer] + (surface ? 0 : LINE_ORDER);
}

// Colors pass through the renderer as display values, without a conversion to linear light.
THREE.ColorManagement.enabled = false;

interface Coloring {
  /** Write the color of target triangle `k` (from 1) into `out` at `offset` as four numbers. */
  write(k: number, out: Float32Array, offset: number): void;
}

/** The scale of a coloring by values, with its colormap, label, and tick texts. */
export interface ColorScale {
  colormap: string;
  label: string;
  /** The texts at the low end, middle, and high end, as the server formats them. */
  texts: string[];
  /** The values at the low end and the high end. */
  limits: [number, number];
  /** Whether the scale is logarithmic, and whether the user locked its limits. */
  log: boolean;
  locked: boolean;
  /** Whether the scale accepts a locked range and a logarithmic scale. */
  adjustable: boolean;
}

/** The color scale that a coloring layer specifies for display, or `null` for none. */
export function colorScaleOf(layer: Layer | undefined): ColorScale | null {
  if (value<boolean>(layer, "colorbar") !== true) return null;
  return {
    colormap: value<string>(layer, "colormap") ?? "inferno",
    label: value<string>(layer, "label") ?? "",
    texts: value<string[]>(layer, "scale") ?? [],
    limits: value<[number, number]>(layer, "limits") ?? [0, 1],
    log: value<boolean>(layer, "log") === true,
    locked: value<boolean>(layer, "locked") === true,
    adjustable: value<boolean>(layer, "adjustable") === true,
  };
}

// The coloring that a layer specifies. `byValues` selects the coloring by values on the
// layer's colormap, which the coloring layer states in its `kind`. The image of a
// diagnostic has values and no `kind`, so its caller sets `byValues`.
function coloringOf(layer: Layer | undefined, byValues = value<string>(layer, "kind") === "values"): Coloring {
  const colors = field(layer, "colors", "array")?.data;
  const values = field(layer, "values", "array")?.data;
  if (byValues && values !== undefined) {
    const [lo, hi] = value<[number, number]>(layer, "limits") ?? [0, 1];
    const colormap = value<string>(layer, "colormap") ?? "inferno";
    const nan = value<number[]>(layer, "nan_color") ?? [...DEFAULT_COLOR];
    const log = value<boolean>(layer, "log") === true;
    return {
      write(k, out, offset) {
        const x = values[k - 1];
        if (Number.isFinite(x)) {
          colormapColor(colormap, scaleFraction(x, lo, hi, log), out, offset);
          out[offset + 3] = 1;
        } else {
          out.set(nan, offset);
        }
      },
    };
  }
  return {
    write(k, out, offset) {
      if (colors !== undefined && 4 * k <= colors.length) out.set(colors.subarray(4 * k - 4, 4 * k), offset);
      else out.set(DEFAULT_COLOR, offset);
    },
  };
}

// Expand one color per item to one color per position. An item has `corners` positions,
// and `source[i]` is the index of the target triangle for item `i`.
function sourceColors(coloring: Coloring, source: ArrayLike<number>, corners: number, alpha?: number): Float32Array {
  const out = new Float32Array(4 * corners * source.length);
  for (let i = 0; i < source.length; i++) {
    const first = 4 * corners * i;
    coloring.write(source[i], out, first);
    // MOCK-UP: an opacity above 1.5 marks a hatched triangle, and the mark survives the override.
    if (alpha !== undefined) out[first + 3] = out[first + 3] > 1.5 ? alpha + 2 : alpha;
    for (let c = 1; c < corners; c++) out.copyWithin(first + 4 * c, first, first + 4);
  }
  return out;
}

function hasAlpha(colors: Float32Array): boolean {
  for (let i = 3; i < colors.length; i += 4) if (colors[i] < 1) return true;
  return false;
}

// The geometry colors and the material settings for a primitive's colors: one color per
// position, one color for every item, or no color. A primitive is translucent when a
// color has an opacity below 1, and `translucent` overrides that rule. An opaque
// primitive writes depth. A translucent one is depth-tested and writes no depth, so it
// never hides an object behind it (`drawOrder`).
function colorSetup(geometry: THREE.BufferGeometry, colors: Float32Array, positionCount: number, translucent?: boolean) {
  const perPosition = colors.length === 4 * positionCount && positionCount > 1;
  if (perPosition) geometry.setAttribute("color", new THREE.BufferAttribute(colors, 4));
  const single = !perPosition && colors.length >= 4 ? colors : DEFAULT_COLOR;
  const transparent = translucent ?? (perPosition ? hasAlpha(colors) : single[3] < 1);
  return {
    vertexColors: perPosition,
    color: perPosition ? new THREE.Color(1, 1, 1) : new THREE.Color().setRGB(single[0], single[1], single[2], THREE.SRGBColorSpace),
    opacity: perPosition ? 1 : single[3],
    transparent,
    depthTest: true,
    depthWrite: !transparent,
  };
}

/**
 * The mesh of a triangle field with the given colors, or `null` for an empty field.
 * `translucent` overrides the translucency that the colors imply (`colorSetup`).
 */
export function meshOf(t: Triangles, colors: Float32Array = t.colors, translucent?: boolean): THREE.Mesh | null {
  if (t.positions.length === 0) return null;
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(t.positions, 3));
  geometry.setAttribute("normal", new THREE.BufferAttribute(t.normals, 3));
  if (t.faces.length > 0) geometry.setIndex(new THREE.BufferAttribute(new Uint32Array(t.faces), 1));
  const material = new THREE.MeshLambertMaterial({ side: THREE.DoubleSide, ...colorSetup(geometry, colors, t.positions.length / 3, translucent) });
  return new THREE.Mesh(geometry, material);
}

function linesOf(s: Segments, colors: Float32Array = s.colors): THREE.LineSegments | null {
  if (s.positions.length === 0) return null;
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(s.positions, 3));
  return new THREE.LineSegments(geometry, new THREE.LineBasicMaterial(colorSetup(geometry, colors, s.positions.length / 3)));
}

function pointsOf(p: Points): THREE.Points | null {
  if (p.positions.length === 0) return null;
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(p.positions, 3));
  const material = new THREE.PointsMaterial({ size: 6, sizeAttenuation: false, ...colorSetup(geometry, p.colors, p.positions.length / 3) });
  return new THREE.Points(geometry, material);
}

/**
 * Draw text labels on a 2D canvas as the label host shows the measurement labels: each text
 * on a white box, above and right of its point. `scale` is the number of canvas pixels per
 * view pixel, and `font` is the label host's font.
 */
export function drawLabels(context: CanvasRenderingContext2D, labels: readonly { text: string; x: number; y: number }[], scale: number, font: string): void {
  context.save();
  context.scale(scale, scale);
  context.font = font === "" ? "12px sans-serif" : font;
  context.textBaseline = "bottom";
  const height = 1.3 * Number(/([\d.]+)px/.exec(context.font)?.[1] ?? 12);
  for (const { text, x, y } of labels) {
    const width = context.measureText(text).width;
    context.fillStyle = "rgba(255, 255, 255, 0.85)";
    context.fillRect(x, y - height - 2, width + 8, height + 2);
    context.fillStyle = "#0b4f94";
    context.fillText(text, x + 4, y - 1);
  }
  context.restore();
}

function disposeGroup(group: THREE.Group): void {
  for (const child of [...group.children]) {
    const object = child as THREE.Mesh;
    object.geometry?.dispose();
    (object.material as THREE.Material | undefined)?.dispose();
    group.remove(child);
  }
}

export class SceneView {
  readonly camera = new CadCamera();
  readonly depth: DepthMode;
  readonly renderer: THREE.WebGLRenderer;
  private readonly scene = new THREE.Scene();
  private readonly perspective = new THREE.PerspectiveCamera();
  private readonly orthographic = new THREE.OrthographicCamera();
  private readonly headlight = new THREE.DirectionalLight(0xffffff, 0.42 * Math.PI);
  private readonly groups = new Map<SceneLayerName, THREE.Group>();
  private readonly layers = new Map<SceneLayerName, Layer>();
  private readonly cut = new CutShader();
  private region: CutRegion = NO_CUT;
  // The offset of the section plane while its handle is dragged, ahead of the server's.
  private draggedOffset: number | null = null;
  // The handle's shaft and head are unit shapes along +y, scaled to the handle's length.
  private readonly handle = new THREE.Group();
  private readonly handleShaft = new THREE.Mesh(new THREE.CylinderGeometry(1, 1, 1, 12), handleMaterial());
  private readonly handleHead = new THREE.Mesh(new THREE.ConeGeometry(1, 1, 20), handleMaterial());
  private frame = 0;
  // The placement triad, drawn in a separate pass over the scene.
  private readonly gizmo = new TriadGizmo();
  private triad: TriadFrame | null = null;
  /** Runs when the coloring changes, with the scale to show or `null` for none. */
  onScale: (scale: ColorScale | null) => void = () => {};
  /** Called with the color mode drawn on the body whenever the coloring changes. */
  onColorMode: (mode: string) => void = () => {};
  /** The element over the canvas that contains the layers' text labels. */
  labelHost: HTMLElement | null = null;
  /** Runs after each drawn frame, with the time that the draw calls took (ms). */
  onFrame: (ms: number) => void = () => undefined;

  constructor(canvas: HTMLCanvasElement, depth: DepthMode = preferredDepthMode()) {
    this.depth = depth;
    this.renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: true,
      logarithmicDepthBuffer: depth === "logarithmic",
      reversedDepthBuffer: depth === "reversed",
    });
    // The layer colors are display colors, so the renderer passes them through unconverted.
    this.renderer.outputColorSpace = THREE.LinearSRGBColorSpace;
    this.renderer.setClearColor(BACKGROUND);
    this.scene.add(new THREE.AmbientLight(0xffffff, 0.62 * Math.PI), this.headlight, this.headlight.target);
    this.handle.renderOrder = HANDLE_GROUP_ORDER;
    this.gizmo.preview.renderOrder = PREVIEW_GROUP_ORDER;
    this.handle.add(this.handleShaft, this.handleHead);
    this.handle.visible = false;
    this.scene.add(this.handle, this.gizmo.preview);
    this.camera.pick = (origin, direction) => this.raycast(origin, direction);
    this.camera.onChange = () => this.invalidate();
  }

  /** Draw a layer at a new revision. The body takes its colors from the coloring layer. */
  setLayer(layer: Layer): void {
    this.layers.set(layer.name, layer);
    if (layer.name === "coloring") {
      this.recolorBody();
      this.onScale(colorScaleOf(layer));
      this.onColorMode(value<string>(layer, "mode") ?? "component");
    } else {
      this.build(layer);
    }
    this.invalidate();
  }

  layer(name: SceneLayerName): Layer | undefined {
    return this.layers.get(name);
  }

  private group(name: SceneLayerName): THREE.Group {
    let group = this.groups.get(name);
    if (group === undefined) {
      group = new THREE.Group();
      group.name = name;
      this.groups.set(name, group);
      this.scene.add(group);
    }
    disposeGroup(group);
    return group;
  }

  private build(layer: Layer): void {
    const group = this.group(layer.name);
    const put = (key: string, object: THREE.Object3D | null) => {
      if (object === null) return;
      object.name = key;
      object.renderOrder = drawOrder(layer.name, object instanceof THREE.Mesh);
      group.add(object);
    };
    if (layer.name === "body") {
      this.buildBody(layer, put);
      this.flagCut();
      return;
    }
    for (const [key, f] of Object.entries(layer.fields)) {
      if (f.kind === "triangles") put(key, this.valueMesh(layer, key, f) ?? meshOf(f));
      else if (f.kind === "segments") put(key, linesOf(f));
      else if (f.kind === "points") put(key, pointsOf(f));
    }
    if (layer.name === "highlight") {
      const triangles = group.getObjectByName("triangles") as THREE.Mesh | undefined;
      if (triangles !== undefined) {
        this.cut.applyTo(triangles.material as THREE.Material);
        // A faint copy of the selected surface over the parts in front of it shows a
        // smooth part, such as a sphere, whose outline has no edges. The copy shares the
        // geometry and with it the cut flags.
        const xray = new THREE.Mesh(
          triangles.geometry,
          new THREE.MeshBasicMaterial({ vertexColors: true, transparent: true, opacity: XRAY_OPACITY, depthTest: false, depthWrite: false, side: THREE.DoubleSide }),
        );
        xray.name = "xray";
        xray.renderOrder = OVERLAY_ORDER - 2;
        this.cut.applyTo(xray.material);
        group.add(xray);
      }
      // The selection's outline shows through the parts in front of it, so a small part
      // behind others remains visible. It is drawn after the other layers, like the
      // measurements, and the cut removes it with its part.
      const outline = group.getObjectByName("outline") as THREE.LineSegments | undefined;
      if (outline !== undefined) {
        const material = outline.material as THREE.Material;
        material.depthTest = false;
        material.depthWrite = false;
        material.transparent = true;
        outline.renderOrder = OVERLAY_ORDER - 1;
        this.cut.applyTo(material);
      }
      this.flagCut();
    }
    if (layer.name === "cut") {
      // The layer's segments (the edges of the cut) are drawn above, and the region goes to the shaders.
      this.region = cutRegionOf(layer);
      this.cut.set(this.cutRegion());
      this.flagCut();
    }
    if (layer.name === "beams") {
      const rays = group.getObjectByName("rays");
      if (rays !== undefined) rays.visible = value<string>(layer, "style") === "rays";
    }
    if (layer.name === "measure" || layer.name === "models") {
      for (const object of group.children) {
        const material = (object as THREE.Mesh).material as THREE.Material;
        material.depthTest = false;
        material.depthWrite = false;
        material.transparent = true;
        object.renderOrder = layer.name === "models" ? OVERLAY_ORDER - 3 : OVERLAY_ORDER;
      }
    }
  }

  // The image that a diagnostic sees: one value per pixel on the layer's colormap. A pixel
  // is two triangles, which are six positions.
  private valueMesh(layer: Layer, key: string, t: Triangles): THREE.Mesh | null {
    const values = field(layer, "values", "array")?.data;
    if (layer.name !== "sight" || key !== "pixels" || values === undefined) return null;
    if (!matchesPixels(values.length, t.positions.length)) return null;
    const source = Int32Array.from(values, (_, i) => i + 1);
    const opacity = value<number>(layer, "opacity") ?? 1;
    return meshOf(t, sourceColors(coloringOf(layer, true), source, PIXEL_CORNERS, opacity));
  }

  private buildBody(body: Layer, put: (key: string, object: THREE.Object3D | null) => void): void {
    const coloring = coloringOf(this.layers.get("coloring"));
    const source = (key: string) => (field(body, key, "array")?.data ?? new Int32Array()) as Int32Array;
    const opaque = field(body, "opaque", "triangles");
    const translucent = field(body, "translucent", "triangles");
    const wire = field(body, "wire", "segments");
    const cut = (object: THREE.Mesh | THREE.LineSegments | null) => {
      if (object !== null) this.cut.applyTo(object.material as THREE.Material);
      return object;
    };
    // MOCK-UP: hatch the triangles whose color has 2 added to its opacity. The stripes lie
    // on the surface, along one of the three diagonal directions chosen by the face normal.
    // Their period is a power of two in mm, chosen so that a stripe pair covers 7 to 14
    // pixels, so the stripes stay on the face while the view turns.
    const hatch = (object: THREE.Mesh | THREE.LineSegments | null) => {
      if (object === null) return object;
      const material = object.material as THREE.Material;
      const before = material.onBeforeCompile;
      material.onBeforeCompile = (shader, renderer) => {
        before.call(material, shader, renderer);
        shader.fragmentShader = shader.fragmentShader.replace(
          "#include <color_fragment>",
          `#include <color_fragment>
          #ifdef USE_COLOR_ALPHA
          if (vColor.a > 1.5) {
            vec3 hatchNormal = abs(normalize(cross(dFdx(vCutPosition), dFdy(vCutPosition))));
            float hatchAt = hatchNormal.z >= hatchNormal.x && hatchNormal.z >= hatchNormal.y
              ? vCutPosition.x + vCutPosition.y
              : (hatchNormal.x >= hatchNormal.y ? vCutPosition.y + vCutPosition.z : vCutPosition.x + vCutPosition.z);
            float hatchPixel = max(fwidth(hatchAt), 1e-9);
            float hatchPeriod = exp2(ceil(log2(7.0 * hatchPixel)));
            float hatchWave = abs(fract(hatchAt / hatchPeriod) - 0.5) * 2.0;
            float hatchEdge = hatchPixel / hatchPeriod;
            float band = smoothstep(0.5 - hatchEdge, 0.5 + hatchEdge, hatchWave);
            diffuseColor.rgb = mix(diffuseColor.rgb, vec3(1.0, 0.82, 0.78), band);
            diffuseColor.a -= 2.0;
          }
          #endif`,
        );
      };
      material.customProgramCacheKey = () => "briareus-cut-hatch";
      return object;
    };
    // The display mode sets each mesh's translucency, and the coloring's opacities do not change it.
    if (opaque !== undefined) put("opaque", hatch(cut(meshOf(opaque, sourceColors(coloring, source("opaque_source"), 3), false))));
    if (translucent !== undefined) {
      put("translucent", hatch(cut(meshOf(translucent, sourceColors(coloring, source("translucent_source"), 3, TRANSLUCENT_ALPHA), true))));
    }
    if (wire !== undefined) put("wire", cut(linesOf(wire, sourceColors(coloring, source("wire_source"), 2))));
  }

  // New colors on the body's objects, which keep their positions.
  private recolorBody(): void {
    const body = this.layers.get("body");
    const group = this.groups.get("body");
    if (body === undefined || group === undefined) return;
    const coloring = coloringOf(this.layers.get("coloring"));
    const recolor = (key: string, sourceKey: string, corners: number, alpha?: number) => {
      const object = group.getObjectByName(key) as THREE.Mesh | undefined;
      const source = field(body, sourceKey, "array")?.data;
      if (object === undefined || source === undefined) return;
      object.geometry.setAttribute("color", new THREE.BufferAttribute(sourceColors(coloring, source, corners, alpha), 4));
    };
    recolor("opaque", "opaque_source", 3);
    recolor("translucent", "translucent_source", 3, TRANSLUCENT_ALPHA);
    recolor("wire", "wire_source", 2);
  }

  // Mark the positions that the cut applies to, on the body's objects and the highlight.
  // The marks come from three layers (body components, cut components, and highlight
  // triangles), so each layer sets the marks again when it arrives.
  private flagCut(): void {
    const body = this.layers.get("body");
    const component = field(body, "component", "array")?.data;
    const cut = cutComponents(this.layers.get("cut"));
    const flag = (name: SceneLayerName, key: string, sourceKey: string, corners: number) => {
      const object = this.groups.get(name)?.getObjectByName(key) as THREE.Mesh | undefined;
      if (object === undefined) return;
      const count = object.geometry.getAttribute("position").count;
      const source = field(this.layers.get(name), sourceKey, "array")?.data;
      const fits = source !== undefined && corners * source.length === count;
      const flags = fits ? cutFlags(source, corners, component, cut) : new Float32Array(count);
      object.geometry.setAttribute("cutFlag", new THREE.BufferAttribute(flags, 1));
    };
    flag("body", "opaque", "opaque_source", 3);
    flag("body", "translucent", "translucent_source", 3);
    flag("body", "wire", "wire_source", 2);
    flag("highlight", "triangles", "source", 3);
    flag("highlight", "outline", "outline_source", 2);
  }

  /** The cut region as drawn, which is the server's region with the offset of any handle drag in progress. */
  cutRegion(): CutRegion {
    return this.draggedOffset === null ? this.region : { ...this.region, offset: this.draggedOffset };
  }

  /**
   * Draw the section plane at `offset` while its handle is dragged, before the server's
   * cut layer follows. `null` returns to the server's offset.
   */
  dragCutOffset(offset: number | null): void {
    this.draggedOffset = offset;
    this.cut.set(this.cutRegion());
    this.invalidate();
  }

  /**
   * The handle of the section plane (`planeHandle`), drawn from the plane's point nearest
   * to the target center over a fraction of the target radius. `null` without a plane cut.
   */
  cutHandle(): { base: Vec3; tip: Vec3; length: number } | null {
    const { center, radius } = this.camera.home;
    const length = HANDLE_LENGTH * radius;
    const ends = planeHandle(this.cutRegion(), center, length);
    return ends === null ? null : { ...ends, length };
  }

  // The handle's arrow follows the plane and the target's size on every frame.
  private placeHandle(): void {
    const handle = this.cutHandle();
    this.handle.visible = handle !== null;
    if (handle === null) return;
    const length = handle.length;
    this.handle.position.set(...handle.base);
    this.handle.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), new THREE.Vector3(...this.region.normal));
    this.handleShaft.scale.set(0.022 * length, 0.74 * length, 0.022 * length);
    this.handleShaft.position.set(0, 0.37 * length, 0);
    this.handleHead.scale.set(0.075 * length, 0.26 * length, 0.075 * length);
    this.handleHead.position.set(0, 0.87 * length, 0);
  }

  /** Show the placement triad at a frame with one handle highlighted, or hide it for `null`. */
  setTriad(frame: TriadFrame | null, hot: Handle | null = null): void {
    this.triad = frame;
    this.gizmo.highlight(hot);
    this.invalidate();
  }

  /** The arrow length (mm) of the triad as drawn, which gives the triad a constant size on the screen. */
  triadLength(): number {
    return this.triad === null ? 0 : triadLength(this.camera, this.triad.origin);
  }

  /**
   * Preview a triad drag: the components of each move at their new place, and the moved
   * aim points. `null` removes the preview.
   */
  previewTriad(moves: readonly TriadMove[] | null, aims: readonly Vec3[] = []): void {
    this.gizmo.setPreview(this.layers.get("body"), moves, aims);
    this.invalidate();
  }

  /**
   * The distance along a ray to the first drawn surface, or `Infinity`. The surfaces are
   * the target and the parts excluded from the calculations (`anchorMeshes`), and the ray
   * passes through the regions that the cut removes. The camera anchors its gestures at
   * this point. Selection picks do not use it, because the server computes them.
   */
  raycast(origin: Vec3, direction: Vec3): number {
    const group = this.groups.get("body");
    const region = this.cutRegion();
    const kept = (key: string) => {
      const flags = (group?.getObjectByName(key) as THREE.Mesh | undefined)?.geometry.getAttribute("cutFlag")?.array;
      if (region.kind === "none" || flags === undefined) return undefined;
      return (position: number, distance: number) =>
        flags[position] !== 1 ||
        !isRemoved(region, [origin[0] + distance * direction[0], origin[1] + distance * direction[1], origin[2] + distance * direction[2]]);
    };
    return raycastMeshes(origin, direction, anchorMeshes(this.layers.get("body"), this.layers.get("ghost"), kept));
  }

  resize(width: number, height: number, pixelRatio: number): void {
    this.camera.width = Math.max(width, 1);
    this.camera.height = Math.max(height, 1);
    this.renderer.setPixelRatio(pixelRatio);
    this.renderer.setSize(width, height, false);
    this.invalidate();
  }

  /** The Three.js camera at the pose of `camera`. */
  syncCamera(): THREE.Camera {
    const c = this.camera;
    const { near, far } = c.clipPlanes(this.depth === "linear");
    const { forward, right, up } = c.frame();
    const camera = c.ortho ? this.orthographic : this.perspective;
    camera.position.set(...c.eye);
    camera.up.set(...up);
    camera.lookAt(...c.lookat);
    camera.near = near;
    camera.far = far;
    if (c.ortho) {
      const hh = c.halfHeight();
      this.orthographic.top = hh;
      this.orthographic.bottom = -hh;
      this.orthographic.right = hh * c.aspect;
      this.orthographic.left = -hh * c.aspect;
    } else {
      this.perspective.fov = c.fov;
      this.perspective.aspect = c.aspect;
    }
    camera.updateProjectionMatrix();
    camera.updateMatrixWorld();
    // The light comes from behind the viewer's shoulder.
    this.headlight.position.set(
      -forward[0] + 0.35 * up[0] + 0.25 * right[0],
      -forward[1] + 0.35 * up[1] + 0.25 * right[1],
      -forward[2] + 0.35 * up[2] + 0.25 * right[2],
    );
    return camera;
  }

  /** The view-projection matrix as 16 numbers by column, for the server's `pick` method. */
  viewProjection(): number[] {
    const camera = this.syncCamera() as THREE.PerspectiveCamera | THREE.OrthographicCamera;
    return new THREE.Matrix4().multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse).toArray();
  }

  /** Draw the scene on the next animation frame. */
  invalidate(): void {
    if (this.frame !== 0) return;
    this.frame = requestAnimationFrame(() => {
      this.frame = 0;
      this.render();
    });
  }

  /** Draw the scene, and the placement triad over it unless `triad` is `false`. */
  render(triad = true): void {
    const start = performance.now();
    this.placeHandle();
    const camera = this.syncCamera();
    this.renderer.render(this.scene, camera);
    this.gizmo.place(triad ? this.triad : null, this.triadLength());
    if (this.gizmo.visible) {
      // The triad's pass starts from an empty depth buffer, so the scene hides no handle.
      this.renderer.autoClear = false;
      this.renderer.clearDepth();
      this.renderer.render(this.gizmo.scene, camera);
      this.renderer.autoClear = true;
    }
    this.placeLabels();
    this.onFrame(performance.now() - start);
  }

  /**
   * Return the current view as a PNG image with the measurement labels, and without the
   * page's other overlays (the bar, cube, scale, and frame names). The scene is drawn first,
   * because the browser clears the drawing buffer after each frame, and the labels are
   * then drawn over a copy of it.
   */
  picture(): Promise<Blob | null> {
    this.render(false);
    const source = this.renderer.domElement;
    const labels = this.labels().filter((label) => label.ahead && PICTURE_LABELS.includes(label.layer));
    const canvas = document.createElement("canvas");
    const context = labels.length > 0 ? canvas.getContext("2d") : null;
    if (context === null) return new Promise((resolve) => source.toBlob(resolve, "image/png"));
    canvas.width = source.width;
    canvas.height = source.height;
    context.drawImage(source, 0, 0);
    drawLabels(context, labels, source.width / this.camera.width, getComputedStyle(this.labelHost ?? source).font);
    return new Promise((resolve) => canvas.toBlob(resolve, "image/png"));
  }

  // Return the layers' text labels at their projected pixels, with whether each point lies
  // in front of the eye.
  private labels(): { layer: SceneLayerName; text: string; x: number; y: number; ahead: boolean }[] {
    const { forward } = this.camera.frame();
    const out: { layer: SceneLayerName; text: string; x: number; y: number; ahead: boolean }[] = [];
    for (const layer of this.layers.values()) {
      for (const f of Object.values(layer.fields)) {
        if (f.kind !== "labels") continue;
        for (let i = 0; i < f.texts.length; i++) {
          const p: Vec3 = [f.positions[3 * i], f.positions[3 * i + 1], f.positions[3 * i + 2]];
          const [x, y] = this.camera.project(p);
          out.push({ layer: layer.name, text: f.texts[i], x, y, ahead: this.camera.ortho || dot(sub(p, this.camera.eye), forward) > 0 });
        }
      }
    }
    return out;
  }

  // The text labels of the layers, as elements of the label host at the projected points.
  private placeLabels(): void {
    const host = this.labelHost;
    if (host === null) return;
    const labels = this.labels();
    labels.forEach((label, used) => {
      const node = (host.children[used] as HTMLElement | undefined) ?? host.appendChild(document.createElement("span"));
      node.textContent = label.text;
      node.dataset.layer = label.layer;
      node.style.transform = `translate(${label.x.toFixed(1)}px, ${label.y.toFixed(1)}px)`;
      node.style.display = label.ahead ? "" : "none";
    });
    while (host.children.length > labels.length) host.lastElementChild?.remove();
  }

  /** The counts of the last drawn frame. */
  stats(): { calls: number; triangles: number } {
    const { calls, triangles } = this.renderer.info.render;
    return { calls, triangles };
  }

  dispose(): void {
    if (this.frame !== 0) cancelAnimationFrame(this.frame);
    for (const group of this.groups.values()) disposeGroup(group);
    this.gizmo.dispose();
    this.renderer.dispose();
  }
}
