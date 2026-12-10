// The placement triad as a mode of the 3D view. The mode shows the triad on the part
// selected in `triadStore`, tracks a handle drag with a preview from the session, and
// commits the drag on release as a single undoable edit. A click on a handle opens an
// entry box for an exact amount. The mode contains no placement arithmetic, because the
// session computes each preview and move.

import type { Session } from "../session/session";
import { CLICK_SLOP, type Pixel, type Vec3 } from "./camera";
import type { SceneView } from "./scene";
import { AXIS_NAMES, dragAmount, handleAt, snap, snapStep, startDrag, triadFrame, type Handle, type TriadDrag, type TriadFrame } from "./triad";
import type { TriadMove } from "./triadGizmo";
import { stopTriad, triadStore } from "./triadStore";

/** What `br_triad_preview` returns. */
interface Preview {
  ok: boolean;
  text: string;
  /** Whether the amount is nonzero. */
  moved: boolean;
  moves: TriadMove[];
  aims: Vec3[];
}

/** The text beside the pointer during a drag, which describes the drag's effect or the reason the design rejects it. */
export interface TriadReadout {
  text: string;
  error: boolean;
  pixel: Pixel;
}

/** The entry box of a handle: where it opens, and one label per amount. */
export interface TriadEntry {
  handle: Handle;
  pixel: Pixel;
  labels: string[];
  unit: string;
}

type Amount = number | string;

/** A preview request with the handle, the amounts, and the token of the requesting drag or entry. */
interface Request {
  handle: Handle;
  amounts: [Amount, Amount];
  token: number;
}

export interface ModifierKeys {
  shiftKey: boolean;
  ctrlKey: boolean;
  metaKey: boolean;
}

/** The labels and the unit of a handle's entry box. */
export function entryLabels(handle: Handle): { labels: string[]; unit: string } {
  const name = (k: number) => AXIS_NAMES[(k - 1) % 3];
  if (handle.kind === "move") return { labels: [`Move along ${name(handle.axis)}`], unit: "mm" };
  if (handle.kind === "turn") return { labels: [`Rotate about ${name(handle.axis)}`], unit: "°" };
  return { labels: [`Move along ${name(handle.axis + 1)}`, `Move along ${name(handle.axis + 2)}`], unit: "mm" };
}

export class TriadMode {
  /** Runs with the text to show beside the pointer, or `null` for none. */
  onReadout: (readout: TriadReadout | null) => void = () => {};
  /** Runs with the entry box to show, or `null` to close it. */
  onEntry: (entry: TriadEntry | null) => void = () => {};
  private part: string | null = null;
  private frame: TriadFrame | null = null;
  private hot: Handle | null = null;
  private drag: (TriadDrag & { press: Pixel; moved: boolean; amount: [number, number] }) | null = null;
  private entry: Handle | null = null;
  // The newest amounts to preview and the ones that the session received last. One
  // request runs at a time, so a fast drag sends only its newest amount.
  private wanted: Request | null = null;
  private sent: Request | null = null;
  private sending = false;
  private pointer: Pixel = [0, 0];
  // The number of the current drag or entry. A reply for an older one is not shown.
  private token = 0;
  private bodyRevision: number | undefined;
  private axes: number | undefined;
  private readonly cleanup: (() => void)[] = [];
  private disposed = false;

  constructor(
    private readonly view: SceneView,
    private readonly session: Session,
  ) {
    this.cleanup.push(
      triadStore.subscribe((state, before) => {
        if (state.part !== before.part) void this.setPart(state.part);
        else if (state.escapes !== before.escapes) this.escape();
      }),
    );
    // The triad's frame is read again after an edit moves the part (a new body revision)
    // and after a change to the triad axes.
    this.cleanup.push(
      session.store.subscribe((state) => {
        const revision = state.layers.body;
        const axes = state.properties.triadAxes;
        if (revision === this.bodyRevision && axes === this.axes) return;
        this.bodyRevision = revision;
        this.axes = axes;
        if (this.part !== null && this.drag === null) void this.readFrame();
      }),
    );
    this.bodyRevision = session.store.getState().layers.body;
    this.axes = session.store.getState().properties.triadAxes;
    void this.setPart(triadStore.getState().part);
  }

  /** Whether the triad is shown. */
  get active(): boolean {
    return this.frame !== null;
  }

  get dragging(): boolean {
    return this.drag !== null;
  }

  private async setPart(part: string | null): Promise<void> {
    this.part = part;
    this.endDrag();
    this.closeEntry();
    if (part === null) {
      this.frame = null;
      this.hot = null;
      this.view.setTriad(null);
      return;
    }
    await this.readFrame();
  }

  // Read the frame of the part's triad. A part that is no longer in the design ends the mode.
  private async readFrame(): Promise<void> {
    const part = this.part;
    if (part === null) return;
    let frame: TriadFrame | null = null;
    try {
      frame = triadFrame((await this.session.client.call("br_triad_frame", part)) as number[]);
    } catch {
      // A closed connection ends the mode.
    }
    if (this.disposed || this.part !== part) return;
    if (frame === null) {
      stopTriad();
      return;
    }
    this.frame = frame;
    if (this.drag === null) this.view.setTriad(frame, this.hot);
  }

  private handleAt(pixel: Pixel): Handle | null {
    return this.frame === null ? null : handleAt(this.view.camera, this.frame, this.view.triadLength(), pixel);
  }

  /** Highlight the handle under a pointer that moves with no button held. Returns whether it is over one. */
  hover(pixel: Pixel): boolean {
    if (this.frame === null || this.drag !== null) return false;
    const hot = this.handleAt(pixel);
    if (hot?.kind !== this.hot?.kind || hot?.axis !== this.hot?.axis) {
      this.hot = hot;
      this.view.setTriad(this.frame, hot ?? this.entry);
    }
    return hot !== null;
  }

  /** Start a drag when a left press falls on a handle. Returns whether the mode takes the press. */
  press(pixel: Pixel): boolean {
    const handle = this.handleAt(pixel);
    if (handle === null || this.frame === null) return false;
    this.closeEntry();
    this.token++;
    this.drag = { ...startDrag(this.view.camera, this.frame, handle, pixel), press: pixel, moved: false, amount: [0, 0] };
    this.hot = handle;
    this.view.setTriad(this.frame, handle);
    return true;
  }

  /** Follow the pointer of a drag: snap the amount and ask the session for its preview. */
  move(pixel: Pixel, keys: ModifierKeys): void {
    const drag = this.drag;
    if (drag === null) return;
    this.pointer = pixel;
    if (!drag.moved && Math.hypot(pixel[0] - drag.press[0], pixel[1] - drag.press[1]) < CLICK_SLOP) return;
    drag.moved = true;
    const moveStep = Number(this.session.store.getState().properties.moveStep);
    const step = snapStep(drag.handle.kind, moveStep, { shift: keys.shiftKey, ctrl: keys.ctrlKey || keys.metaKey });
    const [a, b] = dragAmount(this.view.camera, drag, pixel);
    const amount: [number, number] = [snap(a, step), snap(b, step)];
    if (amount[0] === drag.amount[0] && amount[1] === drag.amount[1] && this.wanted !== null) return;
    drag.amount = amount;
    this.preview(drag.handle, amount);
  }

  /**
   * End a drag. A press that stayed within the click slop opens the handle's entry box,
   * and a drag commits its amount as a single undoable edit.
   */
  async release(pixel: Pixel, keys: ModifierKeys): Promise<void> {
    const drag = this.drag;
    if (drag === null) return;
    this.move(pixel, keys);
    const part = this.part;
    if (!drag.moved) {
      this.endDrag();
      this.openEntry(drag.handle, pixel);
      return;
    }
    this.drag = null;
    this.onReadout(null);
    const [a, b] = drag.amount;
    if (part !== null && (a !== 0 || b !== 0)) await this.commit(part, drag.handle, a, b);
    this.finish();
  }

  // Apply a move, and keep its preview on the screen until the moved body arrives.
  private async commit(part: string, handle: Handle, a: Amount, b: Amount): Promise<void> {
    const token = this.token;
    const before = this.bodyRevision;
    try {
      await this.session.client.call("br_triad_move", part, handle.kind, handle.axis, a, b);
    } catch {
      return;
    }
    const arrived = () => this.session.store.getState().layers.body !== before && this.view.layer("body")?.revision === this.session.store.getState().layers.body;
    for (let waited = 0; waited < 1500 && !arrived() && token === this.token && !this.disposed; waited += 20) {
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
  }

  // After a drag or an entry: remove the preview and show the triad where the part now is.
  private finish(): void {
    if (this.disposed) return;
    this.token++;
    this.wanted = null;
    this.view.previewTriad(null);
    this.hot = null;
    this.view.setTriad(this.frame, this.entry);
    void this.readFrame();
  }

  /** End a drag without an edit. */
  cancel(): void {
    this.endDrag();
  }

  private endDrag(): void {
    if (this.drag === null) return;
    this.drag = null;
    this.token++;
    this.wanted = null;
    this.onReadout(null);
    this.view.previewTriad(null);
    this.view.setTriad(this.frame, null);
  }

  // Escape cancels a drag, then closes an entry box, then ends the mode.
  private escape(): void {
    if (this.drag !== null) this.endDrag();
    else if (this.entry !== null) this.closeEntry();
    else stopTriad();
  }

  private preview(handle: Handle, amounts: [Amount, Amount]): void {
    this.wanted = { handle, amounts, token: this.token };
    void this.sendPreview();
  }

  private async sendPreview(): Promise<void> {
    const part = this.part;
    if (this.sending || part === null) return;
    this.sending = true;
    try {
      while (this.wanted !== null && this.wanted !== this.sent) {
        const request = (this.sent = this.wanted);
        const { handle, amounts } = request;
        const reply = (await this.session.client.call("br_triad_preview", part, handle.kind, handle.axis, amounts[0], amounts[1])) as Preview | null;
        if (this.disposed) break;
        // A reply for a drag or an entry that has ended is not shown.
        if (reply === null || request.token !== this.token) continue;
        this.view.previewTriad(reply.ok ? reply.moves : null, reply.ok ? reply.aims : []);
        if (this.drag !== null || this.entry !== null) this.onReadout({ text: reply.text, error: !reply.ok, pixel: this.pointer });
      }
    } catch {
      // A closed connection ends the preview at the last reply.
    } finally {
      this.sending = false;
    }
  }

  private openEntry(handle: Handle, pixel: Pixel): void {
    this.entry = handle;
    this.token++;
    this.pointer = [pixel[0], pixel[1] + 30];
    this.view.setTriad(this.frame, handle);
    this.onEntry({ handle, pixel, ...entryLabels(handle) });
  }

  /** Preview the amounts typed in the entry box, as text that the session parses. */
  previewEntry(texts: readonly string[]): void {
    if (this.entry === null) return;
    if (texts.every((text) => text.trim() === "")) {
      this.wanted = null;
      this.token++;
      this.view.previewTriad(null);
      this.onReadout(null);
      return;
    }
    this.preview(this.entry, [texts[0]?.trim() || "0", texts[1]?.trim() || "0"]);
  }

  /** Apply the typed amounts as a single undoable edit. The box stays open when the design rejects them. */
  async commitEntry(texts: readonly string[]): Promise<void> {
    const handle = this.entry;
    const part = this.part;
    if (handle === null || part === null) return;
    const amounts: [string, string] = [texts[0]?.trim() || "0", texts[1]?.trim() || "0"];
    let reply: Preview | null = null;
    try {
      reply = (await this.session.client.call("br_triad_preview", part, handle.kind, handle.axis, amounts[0], amounts[1])) as Preview | null;
    } catch {
      return;
    }
    if (reply === null || this.entry !== handle) return;
    if (!reply.ok) {
      this.onReadout({ text: reply.text, error: true, pixel: this.pointer });
      return;
    }
    this.view.previewTriad(reply.moves, reply.aims);
    this.entry = null;
    this.onEntry(null);
    this.onReadout(null);
    if (reply.moved) await this.commit(part, handle, amounts[0], amounts[1]);
    this.finish();
  }

  closeEntry(): void {
    if (this.entry === null) return;
    this.entry = null;
    this.token++;
    this.wanted = null;
    this.onEntry(null);
    this.onReadout(null);
    this.view.previewTriad(null);
    this.view.setTriad(this.frame, this.hot);
  }

  dispose(): void {
    this.disposed = true;
    this.cleanup.forEach((f) => f());
  }
}
