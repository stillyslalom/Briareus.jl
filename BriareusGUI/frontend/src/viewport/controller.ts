// The controller of the 3D view. It loads the scene layers that changed, sends the
// pointer's gestures to the camera, sends clicks to the server as picks, and runs the
// server's view commands.

import { SCENE_LAYERS, type SceneLayerName, type ViewMessage } from "../protocol";
import type { PickResult, SceneBounds } from "../session/client";
import { fetchLayer } from "../session/layers";
import type { Session } from "../session/session";
import { tweenPose, type Button, type Pixel, type Pose, type Vec3 } from "./camera";
import { handleShift, segmentDistance } from "./cut";
import { measureClick } from "./measure";
import type { SceneView } from "./scene";
import { TriadMode } from "./triadMode";
import { quarterTurn, type Turn } from "./ViewCube";

const BUTTONS: Button[] = ["left", "middle", "right"];
/** How long (ms) an animated change of view takes. */
const TURN_TIME = 260;
/** How near (pixels) to the section plane's handle a press grabs it. */
const HANDLE_REACH = 9;

/** A drag of the section plane's handle. */
interface PlaneDrag {
  /** The handle's base and tip on the screen, and its length (mm), at the press. */
  a: Pixel;
  b: Pixel;
  length: number;
  start: Pixel;
  /** At the press: the plane's offset as the cut layer has it, and as the presenter's `cutOffset`. */
  offset: number;
  shift: number;
  /** The `cutOffset` that the server received last, and the newest one to send. */
  sent: number | null;
  wanted: number | null;
  sending: boolean;
}

/** How long (ms) the pointer rests before the view requests a readout of the point under it. */
const HOVER_DELAY = 60;
/** How long (ms) the camera rests before the server receives its pose. */
const POSE_DELAY = 150;

export class ViewportController {
  private readonly loaded = new Map<SceneLayerName, number>();
  private readonly loading = new Set<SceneLayerName>();
  private readonly cleanup: (() => void)[] = [];
  private bounds: SceneBounds | null = null;
  private fitted = false;
  private poseTimer: ReturnType<typeof setTimeout> | null = null;
  private disposed = false;
  // The number of the latest animated turn. A turn stops when a newer one or a gesture
  // raises the number.
  private turn = 0;
  /**
   * Runs on a right click, with the id of the node under the pointer (`""` over the empty
   * view) and the pointer position in the window.
   */
  onMenu: (id: string, clientX: number, clientY: number) => void = () => {};
  /** Runs with the server's text for what lies under the resting pointer (`""` for nothing). */
  onHover: (text: string) => void = () => {};
  private planeDrag: PlaneDrag | null = null;
  private hoverPixel: Pixel | null = null;
  private hoverTimer: ReturnType<typeof setTimeout> | null = null;
  private describing = false;
  // Whether the measure tool is active (the presenter's `measuring`), and whether the
  // point under the resting pointer snaps to a feature (Ctrl turns snapping off).
  private measuring = false;
  private hoverSnap = true;
  /** The placement triad, which takes a press on one of its handles before the camera does. */
  readonly triad: TriadMode;

  constructor(
    private readonly view: SceneView,
    private readonly session: Session,
    private readonly canvas: HTMLCanvasElement,
  ) {
    const camera = view.camera;
    this.triad = new TriadMode(view, session);
    this.cleanup.push(() => this.triad.dispose());
    camera.pivot = () => this.bounds?.selection?.center ?? null;
    camera.onChange = () => {
      view.invalidate();
      this.schedulePose();
    };

    this.cleanup.push(session.store.subscribe((state) => this.syncLayers(state.layers)));
    this.cleanup.push(session.store.subscribe((state) => this.setMeasuring(state.properties.measuring === true)));
    this.cleanup.push(session.onView((message) => this.runViewCommand(message)));
    this.syncLayers(session.store.getState().layers);
    this.setMeasuring(session.store.getState().properties.measuring === true);

    const listen = <K extends keyof HTMLElementEventMap>(type: K, handler: (event: HTMLElementEventMap[K]) => void, options?: AddEventListenerOptions) => {
      canvas.addEventListener(type, handler, options);
      this.cleanup.push(() => canvas.removeEventListener(type, handler, options));
    };
    listen("pointerdown", (event) => {
      if (event.button > 2) return;
      this.turn++;
      canvas.setPointerCapture(event.pointerId);
      // A left press on a handle of the placement triad or on the section plane's handle
      // drags that handle; any other press is the camera's.
      if (event.button === 0 && this.triad.press(this.pixel(event))) {
        this.clearHover();
        canvas.style.cursor = "grabbing";
        return;
      }
      if (event.button === 0 && this.grabHandle(this.pixel(event))) return;
      camera.press(this.pixel(event), BUTTONS[event.button], { shift: event.shiftKey, ctrl: event.ctrlKey || event.metaKey });
    });
    listen("pointermove", (event) => {
      if (this.triad.dragging) {
        this.triad.move(this.pixel(event), event);
        return;
      }
      if (this.planeDrag !== null) {
        this.dragHandle(this.pixel(event));
        return;
      }
      camera.move(this.pixel(event));
      // A pointer that moves with no button pressed requests the readout under it.
      if (event.buttons === 0) {
        const onTriad = this.triad.hover(this.pixel(event));
        this.hoverSnap = !(event.ctrlKey || event.metaKey);
        if (onTriad) this.clearHover();
        else this.hover(this.pixel(event));
        canvas.style.cursor = onTriad || this.overHandle(this.pixel(event)) ? "grab" : this.measuring ? "crosshair" : "";
      } else {
        this.clearHover();
      }
    });
    listen("pointerleave", () => this.clearHover());
    listen("pointerup", (event) => {
      if (canvas.hasPointerCapture(event.pointerId)) canvas.releasePointerCapture(event.pointerId);
      if (this.triad.dragging) {
        canvas.style.cursor = "";
        void this.triad.release(this.pixel(event), event);
        return;
      }
      if (this.planeDrag !== null) {
        void this.releaseHandle();
        return;
      }
      const release = camera.release(this.pixel(event), event.timeStamp / 1000);
      // In the measure tool, a click places a point and leaves the selection unchanged.
      const point = this.measuring ? measureClick(release) : null;
      if (point !== null) void this.measureAt(point.pixel, point.snap);
      else if (release.kind === "click") void this.pick(release.pixel, release.ctrl);
      else if (release.kind === "double") void this.pick(release.pixel, false).then(() => this.fitSelection());
      else if (release.kind === "menu") void this.openMenu(release.pixel, event.clientX, event.clientY);
    });
    listen("pointercancel", () => {
      this.triad.cancel();
      if (this.planeDrag !== null) void this.releaseHandle();
      camera.cancel();
    });
    listen("wheel", (event) => {
      event.preventDefault();
      this.turn++;
      const notches = event.deltaMode === WheelEvent.DOM_DELTA_PIXEL ? event.deltaY / 100 : event.deltaY / 3;
      camera.scroll(this.pixel(event), -notches);
    }, { passive: false });
    listen("contextmenu", (event) => event.preventDefault());

    const observer = new ResizeObserver(() => this.resize());
    observer.observe(canvas);
    this.cleanup.push(() => observer.disconnect());
    this.resize();
  }

  private pixel(event: MouseEvent): Pixel {
    const box = this.canvas.getBoundingClientRect();
    return [event.clientX - box.left, event.clientY - box.top];
  }

  private resize(): void {
    this.view.resize(this.canvas.clientWidth, this.canvas.clientHeight, window.devicePixelRatio);
  }

  // Load each layer whose revision differs from the drawn one. A layer that changes again
  // while its request runs is requested again.
  private syncLayers(revisions: Partial<Record<SceneLayerName, number>>): void {
    for (const name of SCENE_LAYERS) {
      const revision = revisions[name];
      if (revision === undefined || this.loaded.get(name) === revision || this.loading.has(name)) continue;
      this.loading.add(name);
      void this.load(name);
    }
  }

  private async load(name: SceneLayerName): Promise<void> {
    try {
      const layer = await fetchLayer(this.session.client.layerUrl(name));
      if (this.disposed) return;
      this.loaded.set(name, layer.revision);
      this.view.setLayer(layer);
    } catch (error) {
      console.error(`the scene layer ${name} did not load`, error);
      return;
    } finally {
      this.loading.delete(name);
    }
    if (this.loading.size === 0) await this.updateBounds();
    this.syncLayers(this.session.store.getState().layers);
  }

  // The camera's spheres from the server: the target for the home view, and every drawn
  // layer for the clip planes. The first target also sets the first view.
  private async updateBounds(): Promise<void> {
    const bounds = await this.session.client.bounds();
    if (this.disposed) return;
    this.bounds = bounds;
    const camera = this.view.camera;
    if (bounds.target !== null) camera.home = bounds.target;
    const overlay = bounds.overlay ?? bounds.target;
    if (overlay !== null) camera.bounds = overlay;
    if (!this.fitted && bounds.target !== null && this.loaded.has("body")) {
      this.fitted = true;
      camera.orient("iso");
    }
    this.view.invalidate();
  }

  private async pick(pixel: Pixel, add: boolean, select = true): Promise<PickResult> {
    const { origin, direction } = this.view.camera.pixelRay(pixel);
    const camera = this.view.camera;
    const result = await this.session.client.pick(origin, direction, {
      select,
      add,
      pixel,
      matrix: this.view.viewProjection(),
      viewport: [camera.width, camera.height],
    });
    if (select) await this.updateBounds();
    return result;
  }

  // The drawn handle of the section plane as two pixels, or `null` without a plane cut.
  private handlePixels(): { a: Pixel; b: Pixel; length: number } | null {
    const handle = this.view.cutHandle();
    if (handle === null) return null;
    return { a: this.view.camera.project(handle.base), b: this.view.camera.project(handle.tip), length: handle.length };
  }

  private overHandle(pixel: Pixel): boolean {
    const handle = this.handlePixels();
    return handle !== null && segmentDistance(pixel, handle.a, handle.b) <= HANDLE_REACH;
  }

  // Start a drag of the section plane when the press is on its handle. The drag stores the
  // handle's pixels and the plane's offsets from the press, because the camera rests.
  private grabHandle(pixel: Pixel): boolean {
    const handle = this.handlePixels();
    if (handle === null || segmentDistance(pixel, handle.a, handle.b) > HANDLE_REACH) return false;
    this.clearHover();
    this.planeDrag = {
      ...handle,
      start: pixel,
      offset: this.view.cutRegion().offset,
      shift: this.session.store.getState().properties.cutOffset ?? 0,
      sent: null,
      wanted: null,
      sending: false,
    };
    this.canvas.style.cursor = "grabbing";
    return true;
  }

  // The view follows the pointer immediately through the shader's offset. The server
  // receives the newest offset as soon as the previous one is answered, so the cut's edge
  // segments follow at the server's pace.
  private dragHandle(pixel: Pixel): void {
    const drag = this.planeDrag;
    if (drag === null) return;
    const change = handleShift(drag.a, drag.b, drag.length, [pixel[0] - drag.start[0], pixel[1] - drag.start[1]]);
    this.view.dragCutOffset(drag.offset + change);
    drag.wanted = drag.shift + change;
    void this.sendOffset(drag);
  }

  private async sendOffset(drag: PlaneDrag): Promise<void> {
    if (drag.sending) return;
    drag.sending = true;
    try {
      while (drag.wanted !== null && drag.wanted !== drag.sent) {
        drag.sent = drag.wanted;
        await this.session.client.call("br_cut_offset", drag.sent);
      }
    } catch {
      // A closed connection ends the drag at the last offset that the server has.
    } finally {
      drag.sending = false;
    }
  }

  // The release sends the last offset, and the view then returns to the server's cut layer.
  private async releaseHandle(): Promise<void> {
    const drag = this.planeDrag;
    if (drag === null) return;
    this.planeDrag = null;
    this.canvas.style.cursor = "";
    // The send loop runs until the server has the newest offset.
    void this.sendOffset(drag);
    while (drag.sending) await new Promise((resolve) => setTimeout(resolve, 20));
    if (!this.disposed && this.planeDrag === null) this.view.dragCutOffset(null);
  }

  // The readout under a resting pointer. One request runs at a time: a pointer that moved
  // during the request is asked about again when the reply arrives, and a reply for an
  // older position is not shown.
  private hover(pixel: Pixel): void {
    this.hoverPixel = pixel;
    if (this.hoverTimer !== null) clearTimeout(this.hoverTimer);
    this.hoverTimer = setTimeout(() => {
      this.hoverTimer = null;
      void this.describe();
    }, HOVER_DELAY);
  }

  private async describe(): Promise<void> {
    if (this.describing || this.hoverPixel === null) return;
    const pixel = this.hoverPixel;
    this.describing = true;
    try {
      const { origin, direction } = this.view.camera.pixelRay(pixel);
      const camera = this.view.camera;
      const options = { pixel, matrix: this.view.viewProjection(), viewport: [camera.width, camera.height] as [number, number] };
      // In the measure tool, the server moves the measurement's pointer and returns the distance to it.
      const result = this.measuring
        ? await this.session.client.measure(origin, direction, { ...options, snap: this.hoverSnap })
        : await this.session.client.pick(origin, direction, { ...options, describe: true });
      if (this.disposed || this.hoverPixel === null) return;
      if (this.hoverPixel === pixel) this.onHover(result.text ?? "");
    } catch {
      // A closed connection leaves the last readout in place.
    } finally {
      this.describing = false;
    }
    if (this.hoverPixel !== null && this.hoverPixel !== pixel && this.hoverTimer === null) void this.describe();
  }

  private clearHover(): void {
    if (this.hoverTimer !== null) clearTimeout(this.hoverTimer);
    this.hoverTimer = null;
    if (this.hoverPixel !== null) this.onHover("");
    this.hoverPixel = null;
  }

  // The presenter starts and ends the measure tool. The readout under the pointer changes
  // its meaning with the tool, so the old readout is removed.
  private setMeasuring(on: boolean): void {
    if (on === this.measuring) return;
    this.measuring = on;
    this.clearHover();
    this.canvas.style.cursor = on ? "crosshair" : "";
  }

  // Place a point of the measurement at a clicked pixel. The server returns the status line
  // for the click, which the readout shows until the pointer moves.
  private async measureAt(pixel: Pixel, snap: boolean): Promise<void> {
    const { origin, direction } = this.view.camera.pixelRay(pixel);
    const camera = this.view.camera;
    try {
      const result = await this.session.client.measure(origin, direction, {
        click: true,
        snap,
        pixel,
        matrix: this.view.viewProjection(),
        viewport: [camera.width, camera.height],
      });
      if (!this.disposed && result.text !== "") this.onHover(result.text);
    } catch {
      // A closed connection places no point.
    }
  }

  // A right click requests the menu of the node under the pointer, or of the empty view.
  private async openMenu(pixel: Pixel, clientX: number, clientY: number): Promise<void> {
    const result = await this.pick(pixel, false, false);
    if (!this.disposed) this.onMenu(result.kind === "none" ? "" : result.id, clientX, clientY);
  }

  private async fitSelection(): Promise<void> {
    await this.updateBounds();
    const sphere = this.bounds?.selection ?? this.bounds?.target;
    if (sphere != null) this.animate(() => this.view.camera.fit(sphere));
  }

  // Fit the target. The command can arrive before the bounds of a new target, so the
  // bounds are read first.
  private async fitHome(): Promise<void> {
    await this.updateBounds();
    if (!this.disposed) this.animate(() => this.view.camera.fit());
  }

  /** Look along `direction` with the chamber's z axis up, fitted to the target. */
  lookAlong(direction: Vec3): void {
    this.animate(() => this.view.camera.orient(direction));
  }

  /** Turn the view by a quarter turn toward a screen direction ([`quarterTurn`]). */
  turnView(turn: Turn): void {
    const camera = this.view.camera;
    const { forward, up } = quarterTurn(camera.frame(), turn, camera.turntable);
    this.animate(() => camera.orient(forward, up));
  }

  // Run a change of view as a short turn from the current pose to the new one, so the
  // eye can follow where the view went. A gesture during the turn ends it, and so does
  // any other change of the camera (the first fit when the bounds arrive, for one), which
  // the turn would otherwise overwrite with a pose computed before that change.
  private animate(change: () => void): void {
    const camera = this.view.camera;
    const start: Pose = { eye: camera.eye, lookat: camera.lookat, up: camera.frame().up };
    const notify = camera.onChange;
    camera.onChange = () => {};
    change();
    camera.onChange = notify;
    const end: Pose = { eye: camera.eye, lookat: camera.lookat, up: camera.up };
    const turn = ++this.turn;
    const began = performance.now();
    let last = end;
    const step = (now: number) => {
      if (this.disposed || turn !== this.turn) return;
      if (camera.eye !== last.eye || camera.lookat !== last.lookat || camera.up !== last.up) return;
      const t = Math.min(1, Math.max(0, (now - began) / TURN_TIME));
      last = tweenPose(start, end, t * t * (3 - 2 * t));
      camera.eye = last.eye;
      camera.lookat = last.lookat;
      camera.up = last.up;
      camera.onChange();
      if (t < 1) requestAnimationFrame(step);
    };
    step(began);
  }

  private runViewCommand(message: ViewMessage): void {
    const camera = this.view.camera;
    const [first] = message.args;
    switch (message.command) {
      case "standard_view":
        this.animate(() => camera.orient(String(first)));
        break;
      case "fit_all":
      case "fit_target":
        void this.fitHome();
        break;
      case "fit_selection":
        void this.fitSelection();
        break;
      case "projection":
        camera.ortho = Boolean(first);
        camera.onChange();
        break;
      case "turntable":
        camera.turntable = Boolean(first);
        if (camera.turntable) camera.level();
        break;
      case "look_from_port": {
        // The view from a port at the polar angle θ and the azimuth φ (degrees).
        const theta = (Number(message.args[0]) * Math.PI) / 180;
        const phi = (Number(message.args[1]) * Math.PI) / 180;
        const port: Vec3 = [Math.sin(theta) * Math.cos(phi), Math.sin(theta) * Math.sin(phi), Math.cos(theta)];
        this.animate(() => camera.orient([-port[0], -port[1], -port[2]]));
        break;
      }
      case "look_along_beam":
      case "look_from_sight": {
        // Look along a beam from its port, or along a line of sight from its
        // instrument. The server sends the view direction, look-at point, and radius
        // of the sphere that the view fits.
        const direction = message.options.direction as Vec3 | undefined;
        const center = message.options.center as Vec3 | undefined;
        const radius = Number(message.options.radius);
        if (direction === undefined || center === undefined || !(radius > 0)) break;
        const up: Vec3 = Math.abs(direction[2]) < 0.95 ? [0, 0, 1] : [1, 0, 0];
        this.animate(() => {
          camera.orient(direction, up);
          camera.fit({ center, radius });
        });
        break;
      }
      default:
        break;
    }
  }

  private schedulePose(): void {
    if (this.poseTimer !== null) clearTimeout(this.poseTimer);
    this.poseTimer = setTimeout(() => {
      this.poseTimer = null;
      this.session.client.camera(this.view.camera.pose()).catch(() => undefined);
    }, POSE_DELAY);
  }

  dispose(): void {
    this.disposed = true;
    if (this.poseTimer !== null) clearTimeout(this.poseTimer);
    if (this.hoverTimer !== null) clearTimeout(this.hoverTimer);
    this.cleanup.forEach((f) => f());
    this.view.dispose();
  }
}
