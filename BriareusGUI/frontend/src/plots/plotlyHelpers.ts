// Pure helpers for the Plotly figure component. They run without Plotly and without a DOM.

/** Decode the base64 content of a `data:` URL to bytes. */
export function dataUrlBytes(address: string): Uint8Array<ArrayBuffer> {
  const text = atob(address.slice(address.indexOf(",") + 1));
  const bytes = new Uint8Array(new ArrayBuffer(text.length));
  for (let i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
  return bytes;
}

/**
 * The `relayout` update that resets a figure's axes. Each axis returns to its initial
 * layout range. With `full`, or for an axis without an initial range, the axis fits the
 * full data extent instead.
 */
export function axisReset(layout: Record<string, unknown>, full: boolean): Record<string, unknown> {
  const changes: Record<string, unknown> = {};
  for (const name of ["xaxis", "yaxis", "yaxis2"]) {
    const axis = layout[name] as { range?: unknown } | undefined;
    if (axis === undefined) continue;
    if (!full && Array.isArray(axis.range)) changes[`${name}.range`] = axis.range;
    else changes[`${name}.autorange`] = true;
  }
  return changes;
}
