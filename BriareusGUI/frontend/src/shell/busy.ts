import { useEffect, useState } from "react";

/**
 * Elapsed seconds as text, in the format of the session's status lines. A negative
 * value, from a clock that differs from the session's, is shown as zero.
 */
export function elapsedText(seconds: number): string {
  const t = Math.max(seconds, 0);
  return t < 90 ? `${Math.floor(t)} s` : `${(t / 60).toFixed(1)} min`;
}

/** The Unix time in seconds, updated four times a second while `running` is true. */
export function useNow(running: boolean): number {
  const [now, setNow] = useState(() => Date.now() / 1000);
  useEffect(() => {
    if (!running) return;
    setNow(Date.now() / 1000);
    const timer = window.setInterval(() => setNow(Date.now() / 1000), 250);
    return () => window.clearInterval(timer);
  }, [running]);
  return now;
}
