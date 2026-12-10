// The time-bar arithmetic computes these quantities.
// - slider position of each history step
// - step nearest a pointer position
// - curve under the slider
// - next step for playback
// The history is stored in the session, and the bar only sets the step to show.

/** The fraction (0 to 1) of the slider at history step `step` (from 1), by the step's time. */
export function stepFraction(times: readonly number[], step: number): number {
  const n = times.length;
  if (n === 0 || step < 1) return 0;
  const span = times[n - 1] - times[0];
  if (!(span > 0)) return n > 1 ? (Math.min(step, n) - 1) / (n - 1) : 0;
  return (times[Math.min(step, n) - 1] - times[0]) / span;
}

/** The history step (from 1) whose time lies nearest a fraction of the slider, or 0 without a history. */
export function stepAt(times: readonly number[], fraction: number): number {
  const n = times.length;
  if (n === 0) return 0;
  const t = times[0] + Math.min(1, Math.max(0, fraction)) * (times[n - 1] - times[0]);
  let best = 0;
  for (let k = 1; k < n; k++) if (Math.abs(times[k] - t) < Math.abs(times[best] - t)) best = k;
  return best + 1;
}

/**
 * The step after `step` for the `[` and `]` keys and the step buttons: `direction` is 1
 * or -1. From the drive at the beam powers (step 0), a step forward shows the first step
 * and a step back shows the last one. The ends hold.
 */
export function neighborStep(step: number, steps: number, direction: 1 | -1): number {
  if (steps < 1) return 0;
  if (step < 1) return direction > 0 ? 1 : steps;
  return Math.min(steps, Math.max(1, step + direction));
}

/**
 * The target of the `[` and `]` keys and the step buttons. A press that arrives before the
 * session has shown the previous press's step starts from that step, not from the step on
 * the screen, so quick presses add up.
 */
export class StepTarget {
  private pending: number | null = null;

  /** The step to request for a press, given the step that the session shows. */
  next(shown: number, steps: number, direction: 1 | -1): number {
    const step = neighborStep(this.pending ?? shown, steps, direction);
    this.pending = step;
    return step;
  }

  /** The request for `step` has finished; a later press starts from the step on the screen. */
  settle(step: number): void {
    if (this.pending === step) this.pending = null;
  }
}

/** The step that playback shows after `step`, or `null` at the end of a history that does not loop. */
export function playStep(step: number, steps: number, loop: boolean): number | null {
  if (steps < 1) return null;
  if (step < steps) return Math.max(1, step + 1);
  return loop ? 1 : null;
}

/**
 * The curve under the slider as an SVG path in a box `width` by `height`: the total laser
 * power against time, closed along the bottom so that it can be filled. Empty without a
 * history of at least two steps.
 */
export function sparklinePath(times: readonly number[], power: readonly number[], width: number, height: number): string {
  const n = Math.min(times.length, power.length);
  const peak = Math.max(0, ...power.slice(0, n).filter(Number.isFinite));
  if (n < 2 || !(peak > 0)) return "";
  const point = (k: number) => {
    const x = stepFraction(times, k + 1) * width;
    const y = height * (1 - (Number.isFinite(power[k]) ? Math.max(0, power[k]) / peak : 0));
    return `${x.toFixed(2)},${y.toFixed(2)}`;
  };
  const points = Array.from({ length: n }, (_, k) => point(k));
  return `M0,${height} L${points.join(" L")} L${width},${height} Z`;
}
