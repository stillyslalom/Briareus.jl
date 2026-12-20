import { useEffect, useRef, useState } from "react";
import { useHost } from "../host";
import { FRAME_STATS, getFlag, useFlag } from "../prefs";
import { useNodeMenu } from "../panels/useNodeMenu";
import { useProperty, useRows, useSession, type Session } from "../session/session";
import { benchmark, type BenchmarkResult } from "./benchmark";
import type { Vec3 } from "./camera";
import { Colorbar } from "./Colorbar";
import { ViewportController } from "./controller";
import { Hud } from "./Hud";
import { SceneView, type ColorScale, type DepthMode } from "./scene";
import type { TriadEntry, TriadMode, TriadReadout } from "./triadMode";
import { TriadOverlay } from "./TriadOverlay";
import { cubeTransform, ViewCube, type Turn } from "./ViewCube";
import { viewPicture } from "./picture";

declare global {
  interface Window {
    /** The 3D view and its session, for the benchmark and for inspection from the console. */
    briareus?: { view: SceneView; controller: ViewportController; session: Session; benchmark: (frames?: number) => Promise<BenchmarkResult> };
  }
}

/** The depth mode that the page's `depth` query parameter names, for the benchmark. */
export function depthModeFromQuery(query: string): DepthMode | undefined {
  const mode = new URLSearchParams(query).get("depth");
  return mode === "reversed" || mode === "linear" || mode === "logarithmic" ? mode : undefined;
}

export function Viewport() {
  const session = useSession();
  const host = useHost();
  const canvas = useRef<HTMLCanvasElement>(null);
  const labels = useRef<HTMLDivElement>(null);
  const cube = useRef<HTMLDivElement>(null);
  const turn = useRef<(direction: Turn) => void>(() => {});
  const look = useRef<(direction: Vec3) => void>(() => {});
  const picture = useRef<() => Promise<void>>(async () => {});
  const [frame, setFrame] = useState("");
  const [scale, setScale] = useState<ColorScale | null>(null);
  const [colorShown, setColorShown] = useState("component");
  const [hover, setHover] = useState("");
  const triad = useRef<TriadMode | null>(null);
  const [readout, setReadout] = useState<TriadReadout | null>(null);
  const [entry, setEntry] = useState<TriadEntry | null>(null);
  const ortho = useProperty("ortho") ?? false;
  const readouts = useProperty("timeReadouts") ?? [];
  const turntable = useProperty("turntable") ?? true;
  const [frameStats] = useFlag(FRAME_STATS, false);
  // Frame statistics are reported only when a frame is drawn, so draw one when they are turned on.
  useEffect(() => {
    if (frameStats) window.briareus?.view.invalidate();
  }, [frameStats]);
  // The 3D view outlives a render, so it reaches the current menu function through a ref.
  const menu = useNodeMenu();
  const openMenu = useRef(menu);
  openMenu.current = menu;

  useEffect(() => {
    if (canvas.current === null) return;
    const view = new SceneView(canvas.current, depthModeFromQuery(window.location.search));
    view.labelHost = labels.current;
    const controller = new ViewportController(view, session, canvas.current);
    controller.onMenu = (id, x, y) => void openMenu.current(id, x, y);
    turn.current = (direction) => controller.turnView(direction);
    look.current = (direction) => controller.lookAlong(direction);
    controller.onHover = setHover;
    controller.triad.onReadout = setReadout;
    controller.triad.onEntry = setEntry;
    triad.current = controller.triad;
    // The picture is the 3D view as drawn. The host saves it as a file.
    picture.current = async () => {
      const blob = await view.picture();
      if (blob !== null) await host.savePicture(blob);
    };
    viewPicture.save = () => picture.current();
    view.onScale = setScale;
    view.onColorMode = setColorShown;
    view.onFrame = (ms) => {
      if (getFlag(FRAME_STATS, false)) {
        const { calls, triangles } = view.stats();
        setFrame(`${triangles.toLocaleString("en-US")} triangles, ${calls} draw calls, ${ms.toFixed(1)} ms`);
      }
      // The cube turns with the camera on every frame, without a render of the page.
      if (cube.current !== null) cube.current.style.transform = cubeTransform(view.camera.frame());
    };
    window.briareus = { view, controller, session, benchmark: (frames) => benchmark(view, frames) };
    return () => {
      viewPicture.save = null;
      delete window.briareus;
      controller.dispose();
    };
  }, [session, host]);

  const call = session.client.call.bind(session.client);
  // An orange frame marks the 3D view while a calculation runs in the background.
  const calculating = useRows("busyModel").length > 0;
  return (
    <div className={calculating ? "viewport calculating" : "viewport"}>
      <canvas ref={canvas} />
      <div className="scene-labels" ref={labels} />
      <Hud colorShown={colorShown} onPicture={() => void picture.current().catch((error: unknown) => console.error(error))} />
      <ViewCube
        ref={cube}
        ortho={ortho}
        turntable={turntable}
        onView={(name) => void call("br_standard_view", name)}
        onLook={(direction) => look.current(direction)}
        onTurn={(direction) => turn.current(direction)}
        onProjection={(on) => void call("br_projection", on)}
        onTurntable={(on) => void call("br_turntable", on)}
      />
      {scale !== null && <Colorbar scale={scale} />}
      {readouts.length > 0 && <div className="model-readouts">{readouts.map((text) => <div key={text}>{text}</div>)}</div>}
      {hover !== "" && <div className="hover-readout">{hover}</div>}
      <TriadOverlay
        readout={readout}
        entry={entry}
        onPreview={(texts) => triad.current?.previewEntry(texts)}
        onCommit={(texts) => void triad.current?.commitEntry(texts)}
        onClose={() => triad.current?.closeEntry()}
      />
      {frameStats && frame !== "" && <div className="frame-readout">{frame}</div>}
    </div>
  );
}
