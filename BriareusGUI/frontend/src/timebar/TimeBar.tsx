import { useCallback, useEffect, useRef, useState, type PointerEvent } from "react";
import { EditBox } from "../panels/EditBox";
import { useFlag } from "../prefs";
import { useProperty, useSession, type Session } from "../session/session";
import { StepTarget, playStep, sparklinePath, stepAt, stepFraction } from "./steps";

/** How long (ms) playback rests on a step after the session has shown it. */
const PLAY_REST = 110;
// The box of the curve under the slider. The drawing stretches to the slider's width.
const CURVE_WIDTH = 1000;
const CURVE_HEIGHT = 20;

/**
 * Show history step `step`. One request runs at a time, and a scrub sends only its newest
 * step when the session answers, so the bar never queues steps that the pointer has left.
 */
function useStepSender(session: Session): (step: number) => Promise<void> {
  const state = useRef<{ wanted: number | null; sent: number | null; running: Promise<void> | null }>({ wanted: null, sent: null, running: null });
  return useCallback(
    (step: number) => {
      const s = state.current;
      s.wanted = step;
      s.running ??= (async () => {
        try {
          while (s.wanted !== null && s.wanted !== s.sent) {
            s.sent = s.wanted;
            await session.client.call("br_time_step", s.sent);
          }
        } catch {
          // A closed connection ends the scrub at the last step that the session has.
        } finally {
          s.running = null;
          s.sent = null;
        }
      })();
      return s.running;
    },
    [session],
  );
}

const stepTargets = new WeakMap<Session, StepTarget>();

/** Step the history by one step for the `[` and `]` keys and the step buttons. Returns whether there is a history to step. */
export function stepHistory(session: Session, direction: 1 | -1): boolean {
  const p = session.store.getState().properties;
  if (p.timeHasHistory !== true || p.timeStale === true) return false;
  let target = stepTargets.get(session);
  if (target === undefined) {
    target = new StepTarget();
    stepTargets.set(session, target);
  }
  const step = target.next(p.timeStep ?? 0, p.timeSteps ?? 0, direction);
  void session.client
    .call("br_time_step", step)
    .catch(() => undefined)
    .finally(() => target.settle(step));
  return true;
}

/**
 * The time bar, which is the single control for the drive-history time. A scrub changes
 * the 3D view coloring, time-chart cursor, and diagnostics together, because all of them
 * use the session's time cursor. The bar is shown once the session has a history.
 */
export function TimeBar() {
  const session = useSession();
  const hasHistory = useProperty("timeHasHistory") ?? false;
  const mode = useProperty("timeMode") ?? "beams";
  const step = useProperty("timeStep") ?? 0;
  const steps = useProperty("timeSteps") ?? 0;
  const times = useProperty("timeTimes") ?? [];
  const power = useProperty("timePower") ?? [];
  const value = useProperty("timeValue") ?? "";
  const stale = useProperty("timeStale") ?? false;
  const running = useProperty("timeRunning") ?? false;
  const progress = useProperty("timeProgress") ?? "";
  const [loop, setLoop] = useFlag("time.loop", false);
  const [playing, setPlaying] = useState(false);
  const send = useStepSender(session);
  const call = session.client.call.bind(session.client);
  const usable = hasHistory && !stale;

  // Playback shows the next step once the session has shown the current one and the rest
  // has passed. It stops at the end of a history that does not loop.
  useEffect(() => {
    if (!playing) return;
    if (!usable) {
      setPlaying(false);
      return;
    }
    const next = playStep(step, steps, loop);
    if (next === null) {
      setPlaying(false);
      return;
    }
    const timer = setTimeout(() => void send(next), PLAY_REST);
    return () => clearTimeout(timer);
  }, [playing, usable, step, steps, loop, send]);

  if (!hasHistory) return null;

  const play = () => {
    if (playing) {
      setPlaying(false);
      return;
    }
    // Playback from the last step starts again from the first, once the session shows it.
    if (step >= steps) void send(1).then(() => setPlaying(true));
    else setPlaying(true);
  };
  const scrub = (event: PointerEvent<HTMLDivElement>) => {
    const box = event.currentTarget.getBoundingClientRect();
    void send(stepAt(times, (event.clientX - box.left) / Math.max(box.width, 1)));
  };
  const fraction = stepFraction(times, step);
  return (
    <div className="time-bar">
      <div className="segmented" role="group" aria-label="Drive in the 3D view">
        <button
          className={mode === "beams" ? "pressed" : undefined}
          title="Show static drive at current beam powers"
          onClick={() => {
            setPlaying(false);
            void call("br_time_mode", "beams");
          }}
        >
          Static
        </button>
        <button className={mode === "history" ? "pressed" : undefined} disabled={!usable} title="Show the drive history at the slider time" onClick={() => void call("br_time_mode", "history")}>
          History
        </button>
      </div>
      <button disabled={!usable} title="Step back ([)" aria-label="Step back" onClick={() => stepHistory(session, -1)}>
        ◂
      </button>
      <button disabled={!usable} className={playing ? "pressed" : undefined} title={playing ? "Pause" : "Play the history"} aria-label={playing ? "Pause" : "Play"} onClick={play}>
        {playing ? "❚❚" : "▶"}
      </button>
      <button disabled={!usable} title="Step forward (])" aria-label="Step forward" onClick={() => stepHistory(session, 1)}>
        ▸
      </button>
      <label className="time-loop" title="Restart playback when the history reaches the end">
        <input type="checkbox" checked={loop} onChange={(event) => setLoop(event.target.checked)} />
        Loop
      </label>
      <div
        className={usable ? "time-slider" : "time-slider disabled"}
        role="slider"
        aria-label="Drive history time"
        aria-valuemin={1}
        aria-valuemax={steps}
        aria-valuenow={step}
        aria-valuetext={value === "" ? undefined : `${value} ns`}
        title="Drag to set the drive history time"
        tabIndex={usable ? 0 : -1}
        onKeyDown={(event) => {
          if (!usable || (event.key !== "ArrowLeft" && event.key !== "ArrowRight")) return;
          event.preventDefault();
          setPlaying(false);
          stepHistory(session, event.key === "ArrowRight" ? 1 : -1);
        }}
        onPointerDown={(event) => {
          if (!usable || event.button !== 0) return;
          setPlaying(false);
          event.currentTarget.setPointerCapture(event.pointerId);
          scrub(event);
        }}
        onPointerMove={(event) => {
          if (event.currentTarget.hasPointerCapture(event.pointerId)) scrub(event);
        }}
      >
        <svg viewBox={`0 0 ${CURVE_WIDTH} ${CURVE_HEIGHT}`} preserveAspectRatio="none" aria-hidden="true">
          <path d={sparklinePath(times, power, CURVE_WIDTH, CURVE_HEIGHT)} />
        </svg>
        <div className="time-track" />
        {step > 0 && usable && <div className="time-thumb" style={{ left: `${100 * fraction}%` }} />}
      </div>
      <label className="time-field" title="The time shown in the 3D view, charts, and diagnostics">
        t
        <EditBox value={value} disabled={!usable} placeholder="static" onCommit={(text) => void call("br_time_at", text)} />
        <span className="row-unit">ns</span>
      </label>
      {stale && (
        <span className="time-stale" title="Design changed after this drive history was computed">
          History out of date
          <button disabled={running} title="Run the drive history again for this design" onClick={() => void call("br_time_run")}>
            Run again
          </button>
        </span>
      )}
      {running && <span className="time-progress">{progress}</span>}
    </div>
  );
}
