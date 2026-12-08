// Plot data requests to the session server. The server sends a plot payload only on
// request, so a pane requests it again whenever one of the plot's dirty domains changes.

import { useEffect, useRef, useState } from "react";
import { useStore } from "zustand";
import type { Domain, PlotName } from "../protocol";
import { useSession } from "../session/session";

export interface PlotOptions {
  chart?: string;
  id?: string;
  frame?: number;
}

export interface PlotData<T> {
  /** The plot payload, or `null` before the first reply and for a plot without content. */
  data: T | null;
  /** True until a reply arrives for the current plot and options. */
  pending: boolean;
  /** The server's error message for a failed request, or "". */
  error: string;
}

/**
 * Request the payload of plot `name` with `options`, and request it again after each
 * change in `domains`. Pass `null` as `name` for a pane that needs no data. Only one
 * request runs at a time. A change that arrives during a request triggers one follow-up
 * request after the reply, so a rapid series of changes, such as a time-bar scrub, never
 * queues requests on the server.
 */
export function usePlot<T>(name: PlotName | null, options: PlotOptions, domains: readonly Domain[]): PlotData<T> {
  const session = useSession();
  const open = useStore(session.store, (s) => s.connection === "open");
  const tick = useStore(session.store, (s) => domains.reduce((sum, domain) => sum + (s.ticks[domain] ?? 0), 0));
  const key = name === null ? "" : JSON.stringify([name, options.chart ?? "", options.id ?? "", options.frame ?? 0]);
  const [result, setResult] = useState<{ key: string; data: T | null; error: string }>({ key: "", data: null, error: "" });
  const wanted = useRef({ key, name, options, stamp: 0 });
  const running = useRef(false);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  useEffect(() => {
    wanted.current = { key, name, options, stamp: wanted.current.stamp + 1 };
    if (name === null || !open || running.current) return;
    running.current = true;
    void (async () => {
      // Repeat the request until a reply matches the most recent change.
      for (;;) {
        const request = wanted.current;
        if (request.name === null) break;
        let next: { key: string; data: T | null; error: string };
        try {
          next = { key: request.key, data: (await session.client.plot(request.name, request.options)) as T | null, error: "" };
        } catch (error) {
          next = { key: request.key, data: null, error: error instanceof Error ? error.message : String(error) };
        }
        if (!mounted.current) break;
        // Draw a reply for the current plot even when a newer change is pending, so the
        // plot updates during a scrub instead of only at its end.
        if (wanted.current.key === request.key) setResult(next);
        if (wanted.current.stamp === request.stamp) break;
      }
      running.current = false;
    })();
    // `key` encodes `name` and `options`.
  }, [key, tick, open, session]);
  if (name === null) return { data: null, pending: false, error: "" };
  // Discard a result that belongs to a different plot or to different options.
  const current = result.key === key;
  return { data: current ? result.data : null, pending: !current, error: current ? result.error : "" };
}
