// Layout functions for the three engineering drawings: the 1ω beamlet slice, the keep-out
// map, and the chamber port map. The session server sends each drawing as data with
// formatted labels (`Controllers.slice_drawing`, `corridor_drawing`, `roe_port_drawing`).
// These functions convert that data to pixel coordinates for a pane of a given size.

/** A slice plane across a 1ω beamlet. Lengths are in mm, and `window` is `p0, p1, q0, q1`. */
export interface SliceDrawing {
  window: number[];
  /** The 10% contour square, as its center `p`, `q` and its half side. */
  nominal: number[];
  /** The worst-case square, in the same form. */
  worst: number[];
  /** The hardware cross-section, with four numbers per segment. */
  hardware: number[];
  /** The end points of the shortest-distance segment. */
  caliper: number[];
  distance_text: string;
  bar: number;
  bar_text: string;
  caption: string;
}

/** The keep-out map on a sphere or a plane, with one class digit per sample. */
export interface CorridorDrawing {
  surface: "sphere" | "plane";
  nu: number;
  nv: number;
  fills: string;
  legend: { class: number; label: string }[];
  notes: string[];
}

/** One beam port or quad on the port map, positioned on its hemisphere's unit disk. */
export interface PortMark {
  name: string;
  x: number;
  y: number;
  upper: boolean;
  tier: string;
  beam: string;
  picked: boolean;
  badge: string;
  text: string;
}

/** A port map from `Controllers.roe_port_drawing` has marks and a legend with tiers and notes. */
export interface PortDrawing {
  marks: PortMark[];
  legend: { tiers: { tier: string; label: string }[]; notes: string[] };
}

/** One criterion's score for the units picked on the port map (`roeOutageRows`). The texts come formatted from the server. */
export interface OutageRow {
  criterion: string;
  score: string;
  green: string;
  amber: string;
  tier: string;
  /** Whether this criterion sets the outage's tier. */
  binding: boolean;
}

/** The fill color for each keep-out class, from class 1 to class 6. */
export const CORRIDOR_COLORS = ["#0072B2", "#D55E00", "#CC79A7", "#F0E442", "#B7E3D4", "#BBBBBB"] as const;

const TIER_COLORS: Record<string, string> = { red: "#D55E00", amber: "#E69F00", green: "#009E73" };

/** The fill color for an outage tier. A mark without a tier is gray. */
export function tierColor(tier: string): string {
  return TIER_COLORS[tier] ?? "#BBBBBB";
}

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface Label {
  x: number;
  y: number;
  text: string;
}

// Format a path coordinate, rounded to a tenth of a pixel.
const n = (value: number): string => String(Math.round(value * 10) / 10);

export interface SliceLayout {
  side: number;
  nominal: Rect;
  worst: Rect;
  /** All hardware segments as a single path. */
  hardware: string;
  caliper: { x1: number; y1: number; x2: number; y2: number };
  distance: Label;
  bar: { x1: number; x2: number; y: number; label: Label };
}

/** Lay out a slice in a square of `side` pixels, with `p` to the right and `q` upward. */
export function sliceLayout(drawing: SliceDrawing, side: number): SliceLayout {
  const [p0, p1, , q1] = drawing.window;
  const scale = side / (p1 - p0);
  const x = (p: number) => (p - p0) * scale;
  const y = (q: number) => (q1 - q) * scale;
  const square = ([p, q, half]: number[]): Rect => ({ x: x(p - half), y: y(q + half), width: 2 * half * scale, height: 2 * half * scale });
  const segments: string[] = [];
  for (let i = 0; i + 3 < drawing.hardware.length; i += 4) {
    const h = drawing.hardware;
    segments.push(`M${n(x(h[i]))} ${n(y(h[i + 1]))}L${n(x(h[i + 2]))} ${n(y(h[i + 3]))}`);
  }
  const c = drawing.caliper;
  const caliper = { x1: x(c[0]), y1: y(c[1]), x2: x(c[2]), y2: y(c[3]) };
  return {
    side,
    nominal: square(drawing.nominal),
    worst: square(drawing.worst),
    hardware: segments.join(""),
    caliper,
    distance: { x: (caliper.x1 + caliper.x2) / 2 + 6, y: (caliper.y1 + caliper.y2) / 2 - 6, text: drawing.distance_text },
    bar: { x1: 4, x2: 4 + drawing.bar * scale, y: side - 8, label: { x: 4, y: side - 14, text: drawing.bar_text } },
  };
}

export interface Circle {
  cx: number;
  cy: number;
  r: number;
}

export interface CorridorLayout {
  width: number;
  height: number;
  /** One path per class, from class 1 to class 6. The path is "" for a class without samples. */
  classes: string[];
  rings: Circle[];
  /** The zero-azimuth line on each hemisphere, as `x1, y1, x2, y2`. */
  spokes: [number, number, number, number][];
  /** The outline of a plane map. */
  frame: Rect | null;
  notes: Label[];
}

/**
 * Lay out a keep-out map in a pane of `width` by `height` pixels. A sphere map is drawn
 * as two disks, one per hemisphere, with the polar angle as the radial distance from the
 * disk center. A plane map is drawn as a square. Adjacent samples of the same class in a
 * row are merged into one polygon.
 */
export function corridorLayout(drawing: CorridorDrawing, width: number, height: number): CorridorLayout {
  const { nu, nv, fills } = drawing;
  const cls = (i: number, j: number) => fills.charCodeAt(i + nu * j) - 48;
  const classes: string[][] = CORRIDOR_COLORS.map(() => []);
  const add = (c: number, path: string) => classes[c - 1]?.push(path);
  const layout: CorridorLayout = { width: 0, height: 0, classes: [], rings: [], spokes: [], frame: null, notes: [] };
  if (drawing.surface === "sphere") {
    const size = Math.max(0, Math.min(width / 2 - 6, height - 18));
    const radius = size / 2 - 2;
    const dTheta = 180 / nu;
    const dPhi = (2 * Math.PI) / nv;
    for (let h = 0; h < 2 && radius > 0; h++) {
      const cx = h * (size + 12) + size / 2;
      const cy = size / 2;
      for (let i = 0; i < nu; i++) {
        // The second disk shows the lower hemisphere, with θ = 180° at its center.
        const from = h === 0 ? i * dTheta : 180 - (i + 1) * dTheta;
        const to = h === 0 ? (i + 1) * dTheta : 180 - i * dTheta;
        if (from >= 90 - 1e-9) continue;
        const r0 = (radius * from) / 90;
        const r1 = (radius * Math.min(to, 90)) / 90;
        for (let j = 0; j < nv; ) {
          const c = cls(i, j);
          let k = j;
          while (k + 1 < nv && cls(i, k + 1) === c) k++;
          // Emit the run as a polygon with one corner per sample on each arc.
          const points: string[] = [];
          for (let a = j; a <= k + 1; a++) points.push(`${n(cx + r1 * Math.cos(a * dPhi))} ${n(cy - r1 * Math.sin(a * dPhi))}`);
          for (let b = k + 1; b >= j; b--) points.push(`${n(cx + r0 * Math.cos(b * dPhi))} ${n(cy - r0 * Math.sin(b * dPhi))}`);
          add(c, `M${points.join("L")}Z`);
          j = k + 1;
        }
      }
      for (let g = 1; g <= 3; g++) layout.rings.push({ cx, cy, r: (radius * g) / 3 });
      layout.spokes.push([cx, cy, cx + radius, cy]);
      layout.notes.push({ x: cx - radius, y: size + 12, text: drawing.notes[h] ?? "" });
    }
    layout.width = 2 * size + 12;
    layout.height = size + 18;
  } else {
    const side = Math.max(0, Math.min(width, height - 18));
    const cell = side / nu;
    for (let j = 0; j < nv && side > 0; j++) {
      for (let i = 0; i < nu; ) {
        const c = cls(i, j);
        let k = i;
        while (k + 1 < nu && cls(k + 1, j) === c) k++;
        add(c, `M${n(i * cell)} ${n(side - (j + 1) * cell)}h${n((k + 1 - i) * cell)}v${n(cell)}h${n(-(k + 1 - i) * cell)}Z`);
        i = k + 1;
      }
    }
    layout.frame = { x: 0.5, y: 0.5, width: Math.max(0, side - 1), height: Math.max(0, side - 1) };
    layout.notes.push({ x: 2, y: side + 12, text: drawing.notes[0] ?? "" });
    layout.width = side;
    layout.height = side + 18;
  }
  layout.classes = classes.map((paths) => paths.join(""));
  return layout;
}

export interface PortSpot {
  mark: PortMark;
  x: number;
  y: number;
  fill: string;
  /** The inner dot's fill color, for a mark whose single beams have a different tier. */
  inner: string | null;
}

export interface PortLayout {
  width: number;
  height: number;
  /** The mark radius in pixels. */
  r: number;
  rings: Circle[];
  spots: PortSpot[];
  /** Hemisphere captions are centered on `x`. */
  notes: Label[];
}

/** Lay out the port map in a pane, with the upper hemisphere on the left and the lower hemisphere on the right. */
export function portLayout(marks: readonly PortMark[], width: number, height: number): PortLayout {
  const size = Math.max(0, Math.min(width / 2 - 8, height - 18));
  const radius = Math.max(0, size / 2 - 8);
  const center = (upper: boolean): [number, number] => (upper ? [size / 2, size / 2] : [size * 1.5 + 16, size / 2]);
  const rings: Circle[] = [];
  const notes: Label[] = [];
  for (const upper of [true, false]) {
    const [cx, cy] = center(upper);
    for (let g = 1; g <= 3; g++) rings.push({ cx, cy, r: (radius * g) / 3 });
    notes.push({ x: cx, y: size + 12, text: upper ? "Upper hemisphere" : "Lower hemisphere, from above" });
  }
  const spots = marks.map((mark): PortSpot => {
    const [cx, cy] = center(mark.upper);
    const differs = mark.beam !== "none" && mark.beam !== mark.tier;
    return { mark, x: cx + radius * mark.x, y: cy - radius * mark.y, fill: tierColor(mark.tier), inner: differs ? tierColor(mark.beam) : null };
  });
  return { width: 2 * size + 16, height: size + 18, r: Math.max(4, Math.min(9, size / 40)), rings, spots, notes };
}

/** Parse a drawing from a presenter property. The property contains JSON text, or "" when there is no drawing. */
export function parseDrawing<T>(text: string | undefined): T | null {
  if (text === undefined || text === "") return null;
  try {
    return JSON.parse(text) as T;
  } catch {
    return null;
  }
}
