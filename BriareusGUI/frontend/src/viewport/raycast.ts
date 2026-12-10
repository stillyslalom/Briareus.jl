// A ray cast against triangle arrays. The camera uses it for the point under the pointer
// (the zoom anchor and the orbit center). Selection picks go to the server, which also
// picks beams and the parts left out of the drawing.

import type { Vec3 } from "./camera";

/**
 * The distance along a ray to the first triangle that it crosses, or `Infinity`.
 * `positions` contains three numbers per position. With empty `faces`, each three positions
 * form a triangle. Otherwise `faces` contains three position indices per triangle. Both
 * triangle sides count. With `accept`, a crossing counts only where `accept(position,
 * distance)` holds, for the index of the triangle's first position: the ray passes
 * through the other crossings, as it does through a part that a cutaway removes.
 */
export function raycast(
  origin: Vec3,
  direction: Vec3,
  positions: Float32Array,
  faces?: Int32Array,
  accept?: (position: number, distance: number) => boolean,
): number {
  const [ox, oy, oz] = origin;
  const [dx, dy, dz] = direction;
  const indexed = faces !== undefined && faces.length > 0;
  const count = indexed ? faces.length / 3 : Math.floor(positions.length / 9);
  let best = Infinity;
  for (let t = 0; t < count; t++) {
    const a = indexed ? 3 * faces[3 * t] : 9 * t;
    const b = indexed ? 3 * faces[3 * t + 1] : a + 3;
    const c = indexed ? 3 * faces[3 * t + 2] : a + 6;
    const ax = positions[a], ay = positions[a + 1], az = positions[a + 2];
    const e1x = positions[b] - ax, e1y = positions[b + 1] - ay, e1z = positions[b + 2] - az;
    const e2x = positions[c] - ax, e2y = positions[c + 1] - ay, e2z = positions[c + 2] - az;
    // Möller and Trumbore's test
    const px = dy * e2z - dz * e2y, py = dz * e2x - dx * e2z, pz = dx * e2y - dy * e2x;
    const det = e1x * px + e1y * py + e1z * pz;
    if (det > -1e-12 && det < 1e-12) continue;
    const inv = 1 / det;
    const sx = ox - ax, sy = oy - ay, sz = oz - az;
    const u = (sx * px + sy * py + sz * pz) * inv;
    if (u < 0 || u > 1) continue;
    const qx = sy * e1z - sz * e1y, qy = sz * e1x - sx * e1z, qz = sx * e1y - sy * e1x;
    const v = (dx * qx + dy * qy + dz * qz) * inv;
    if (v < 0 || u + v > 1) continue;
    const distance = (e2x * qx + e2y * qy + e2z * qz) * inv;
    if (distance > 1e-9 && distance < best && (accept === undefined || accept(a / 3, distance))) best = distance;
  }
  return best;
}
