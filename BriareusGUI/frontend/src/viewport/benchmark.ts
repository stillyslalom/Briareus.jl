// A frame-time measurement of the 3D view, for comparing the depth modes on a scene with
// long translucent beam volumes. Run it from the browser console:
//
//     await window.briareus.benchmark()
//
// The view orbits by a fixed angle per frame. The result reports the interval between
// animation frames, which the display's refresh rate bounds from below, and the time of
// one draw with the GPU's work included, which shows the margin under that bound.

import type { SceneView } from "./scene";

export interface BenchmarkResult {
  depth: string;
  frames: number;
  /** The drawing buffer's size (pixels). */
  width: number;
  height: number;
  triangles: number;
  drawCalls: number;
  /** The interval between animation frames (ms). */
  intervalMedian: number;
  intervalP95: number;
  framesPerSecond: number;
  /** The time of one draw, measured over several draws that end with a pixel read (ms). */
  drawMs: number;
}

function quantile(sorted: number[], q: number): number {
  return sorted[Math.min(sorted.length - 1, Math.floor(q * sorted.length))];
}

export async function benchmark(view: SceneView, frames = 240): Promise<BenchmarkResult> {
  const camera = view.camera;
  const onChange = camera.onChange;
  camera.onChange = () => undefined;
  const stamps: number[] = [];
  try {
    await new Promise<void>((resolve) => {
      const step = (now: number) => {
        stamps.push(now);
        camera.orbit((2 * Math.PI) / frames, 0.3 * Math.sin((4 * Math.PI * stamps.length) / frames) * ((2 * Math.PI) / frames));
        view.render();
        if (stamps.length <= frames) requestAnimationFrame(step);
        else resolve();
      };
      requestAnimationFrame(step);
    });
    const intervals = stamps.slice(1).map((t, i) => t - stamps[i]).sort((a, b) => a - b);
    // A pixel read waits for the GPU, so the elapsed time covers the fragment work.
    const gl = view.renderer.getContext();
    const pixel = new Uint8Array(4);
    const draws = 40;
    gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
    const start = performance.now();
    for (let i = 0; i < draws; i++) {
      camera.orbit(0.01, 0);
      view.render();
    }
    gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
    const drawMs = (performance.now() - start) / draws;
    const { calls, triangles } = view.stats();
    const median = quantile(intervals, 0.5);
    return {
      depth: view.depth,
      frames,
      width: gl.drawingBufferWidth,
      height: gl.drawingBufferHeight,
      triangles,
      drawCalls: calls,
      intervalMedian: median,
      intervalP95: quantile(intervals, 0.95),
      framesPerSecond: 1000 / median,
      drawMs,
    };
  } finally {
    camera.onChange = onChange;
    view.invalidate();
  }
}
