import { useEffect, useRef, useState } from "react";
import { useNodeMenu } from "../panels/useNodeMenu";
import { useProperty, useSession, type Session } from "../session/session";
import { benchmark, type BenchmarkResult } from "./benchmark";
import type { Vec3 } from "./camera";
import { Colorbar } from "./Colorbar";
import { ViewportController } from "./controller";
import { Hud } from "./Hud";
import { SceneView, type ColorScale, type DepthMode } from "./scene";
import { cubeTransform, ViewCube, type Turn } from "./ViewCube";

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
  const canvas = useRef<HTMLCanvasElement>(null);
  const labels = useRef<HTMLDivElement>(null);
  const cube = useRef<HTMLDivElement>(null);
  const turn = useRef<(direction: Turn) => void>(() => {});
  const look = useRef<(direction: Vec3) => void>(() => {});
  const picture = useRef<() => Promise<void>>(async () => {});
  const [frame, setFrame] = useState("");
  const [scale, setScale] = useState<ColorScale | null>(null);
  const [hover, setHover] = useState("");
  const ortho = useProperty("ortho") ?? false;
  const turntable = useProperty("turntable") ?? true;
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
    // The picture is the 3D view as drawn, offered to the browser as a download.
    picture.current = async () => {
      const blob = await view.picture();
      if (blob === null) return;
      const link = document.createElement("a");
      link.href = URL.createObjectURL(blob);
      link.download = "briareus-view.png";
      link.click();
      URL.revokeObjectURL(link.href);
    };
    view.onScale = setScale;
    view.onFrame = (ms) => {
      const { calls, triangles } = view.stats();
      setFrame(`${triangles.toLocaleString("en-US")} triangles, ${calls} draw calls, ${ms.toFixed(1)} ms`);
      // The cube turns with the camera on every frame, without a render of the page.
      if (cube.current !== null) cube.current.style.transform = cubeTransform(view.camera.frame());
    };
    window.briareus = { view, controller, session, benchmark: (frames) => benchmark(view, frames) };
    return () => {
      delete window.briareus;
      controller.dispose();
    };
  }, [session]);

  const call = session.client.call.bind(session.client);
  return (
    <div className="viewport">
      <canvas ref={canvas} />
      <div className="scene-labels" ref={labels} />
      <Hud onPicture={() => void picture.current()} />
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
      {hover !== "" && <div className="hover-readout">{hover}</div>}
      <div className="frame-readout">{frame}</div>
    </div>
  );
}
