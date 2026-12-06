// The colormaps of the scalar fields, as stops at equal spacing with linear interpolation
// between them.

type Stops = readonly (readonly [number, number, number])[];

function stops(...hex: string[]): Stops {
  return hex.map((h) => [parseInt(h.slice(1, 3), 16) / 255, parseInt(h.slice(3, 5), 16) / 255, parseInt(h.slice(5, 7), 16) / 255] as const);
}

const COLORMAPS: Record<string, Stops> = {
  inferno: stops("#000004", "#1b0c42", "#4b0c6b", "#781c6d", "#a52c60", "#cf4446", "#ed6925", "#fb9a06", "#f7d03c", "#fcffa4"),
  RdBu: stops("#67001f", "#b2182b", "#d6604d", "#f4a582", "#fddbc7", "#f7f7f7", "#d1e5f0", "#92c5de", "#4393c3", "#2166ac", "#053061"),
};

/** A colormap as a CSS gradient from its low end at the bottom to its high end at the top. */
export function colormapGradient(name: string): string {
  const map = COLORMAPS[name] ?? COLORMAPS.inferno;
  const colors = map.map(([r, g, b]) => `rgb(${Math.round(255 * r)} ${Math.round(255 * g)} ${Math.round(255 * b)})`);
  return `linear-gradient(to top, ${colors.join(", ")})`;
}

/**
 * The fraction along a color scale from `lo` to `hi` at the value `x`. A logarithmic scale
 * (`log`, with positive limits) places a value at or below zero at the low end.
 */
export function scaleFraction(x: number, lo: number, hi: number, log: boolean): number {
  if (!log) return (x - lo) / (hi - lo);
  return x > 0 ? Math.log(x / lo) / Math.log(hi / lo) : 0;
}

/**
 * A limit of a color scale as editable text: six significant digits, with a power of ten
 * for a value from 100,000 or below 0.001 in magnitude.
 */
export function limitText(x: number): string {
  const rounded = Number(x.toPrecision(6));
  const size = Math.abs(rounded);
  return size !== 0 && (size >= 1e5 || size < 1e-3) ? rounded.toExponential().replace("e+", "e") : String(rounded);
}

/**
 * Write the color of the fraction `x` (0 to 1, clamped) on a colormap into `out` at
 * `offset` as red, green, and blue. An unknown name uses `inferno`.
 */
export function colormapColor(name: string, x: number, out: Float32Array, offset: number): void {
  const map = COLORMAPS[name] ?? COLORMAPS.inferno;
  const s = Math.min(Math.max(x, 0), 1) * (map.length - 1);
  const i = Math.min(Math.floor(s), map.length - 2);
  const f = s - i;
  const a = map[i];
  const b = map[i + 1];
  out[offset] = a[0] + f * (b[0] - a[0]);
  out[offset + 1] = a[1] + f * (b[1] - a[1]);
  out[offset + 2] = a[2] + f * (b[2] - a[2]);
}
