// The client of a Briareus session server (`briareus serve`). It opens the WebSocket,
// passes the server's messages to its listener, and sends requests that resolve with the
// server's reply.

import {
  PROTOCOL_VERSION,
  type ChangesMessage,
  type CommandName,
  type Commands,
  type PlotName,
  type SceneLayerName,
  type ServerMessage,
  type ServerMethod,
  type StateMessage,
  type ViewMessage,
} from "../protocol";

/** The address of a session server and the token that every request carries. */
export interface Endpoint {
  host: string;
  port: number;
  token: string;
}

export type Vec3 = [number, number, number];

/** A bounding sphere in chamber coordinates (mm). */
export interface Sphere {
  center: Vec3;
  radius: number;
}

/** The result of the `bounds` method. A sphere is `null` when nothing has that extent. */
export interface SceneBounds {
  target: Sphere | null;
  overlay: Sphere | null;
  selection: Sphere | null;
}

/** The result of the `pick` method. `triangle` and `beam` count from 1, and 0 means none. */
export interface PickResult {
  kind: "beam" | "ghost" | "surface" | "none";
  id: string;
  triangle: number;
  beam: number;
  distance: number | null;
  /** The picked point on the drawn facet in chamber coordinates (mm), or `null` when the pick is a beam or is empty. */
  point: Vec3 | null;
  /** With the `describe` option: one line about the pick, as the server formats it. */
  text?: string;
}

export interface MeasureOptions {
  /** Place a point of the measurement, instead of moving the pointer. */
  click?: boolean;
  /** Snap to TCC, an aim point, or a part's center near the pointer (default `true`). */
  snap?: boolean;
  /** The pointer position from the view's top left corner (pixels). */
  pixel?: [number, number];
  /** The view-projection matrix as 16 numbers by column. */
  matrix?: number[];
  /** The view's width and height (pixels). */
  viewport?: [number, number];
}

/** The result of the `measure` method: the readout or status text, and the placed point (mm), or `null`. */
export interface MeasureResult {
  text: string;
  point: Vec3 | null;
}

export interface PickOptions {
  select?: boolean;
  add?: boolean;
  /** Ask for the `text` that describes the pick. */
  describe?: boolean;
  /** The pointer position from the view's top left corner (pixels). */
  pixel?: [number, number];
  /** The view-projection matrix as 16 numbers by column. */
  matrix?: number[];
  /** The view's width and height (pixels). */
  viewport?: [number, number];
}

/** The camera pose that the `camera` method stores on the server. */
export interface CameraPose {
  eye: Vec3;
  lookat: Vec3;
  up: Vec3;
  ortho: boolean;
  turntable: boolean;
  fov: number;
}

export interface SessionListener {
  state?(message: StateMessage): void;
  changes?(message: ChangesMessage): void;
  view?(message: ViewMessage): void;
  /** The connection closed. `reason` is empty after `close()`. */
  closed?(reason: string): void;
}

/** Parse the endpoint from a query string with `port` and `token`, and optionally `host`. */
export function endpointFromQuery(query: string): Endpoint | null {
  const q = new URLSearchParams(query);
  const port = Number(q.get("port"));
  const token = q.get("token") ?? "";
  if (!Number.isInteger(port) || port <= 0 || token === "") return null;
  return { host: q.get("host") ?? "127.0.0.1", port, token };
}

interface Pending {
  resolve(value: unknown): void;
  reject(error: Error): void;
}

export class SessionClient {
  readonly endpoint: Endpoint;
  private readonly listener: SessionListener;
  private readonly socket: WebSocket;
  private readonly pending = new Map<number, Pending>();
  private nextId = 1;
  private closing = false;
  private failure: string | null = null;
  /** Resolves with the state message, or rejects when the connection fails first. */
  readonly ready: Promise<StateMessage>;

  constructor(endpoint: Endpoint, listener: SessionListener = {}) {
    this.endpoint = endpoint;
    this.listener = listener;
    const { host, port, token } = endpoint;
    this.socket = new WebSocket(`ws://${host}:${port}/session?token=${encodeURIComponent(token)}`);
    this.ready = new Promise((resolve, reject) => {
      this.socket.addEventListener("message", (event) => {
        const message = JSON.parse(String(event.data)) as ServerMessage;
        if (message.type === "state") {
          if (message.protocol !== PROTOCOL_VERSION) {
            const error = new Error(`the server has protocol ${message.protocol}, and this client has ${PROTOCOL_VERSION}`);
            reject(error);
            this.fail(error.message);
            return;
          }
          this.listener.state?.(message);
          resolve(message);
        } else if (message.type === "changes") {
          this.listener.changes?.(message);
        } else if (message.type === "view") {
          this.listener.view?.(message);
        } else if (message.type === "reply") {
          this.settle(message.id, message.ok, message.result, message.error);
        }
      });
      this.socket.addEventListener("close", () => {
        const reason = this.failure ?? (this.closing ? "" : "the session server closed the connection");
        reject(new Error(reason || "the client closed the connection"));
        this.rejectPending(reason || "the client closed the connection");
        this.listener.closed?.(reason);
      });
    });
    // A caller that only listens for messages does not have to handle a failed start.
    this.ready.catch(() => undefined);
  }

  /** Run a `br_*` command. The server sends the resulting changes before the reply. */
  call<K extends CommandName>(name: K, ...args: Commands[K]): Promise<unknown> {
    return this.request(name, args);
  }

  /** The payload of a plot, or `null` when the plot has no content. */
  plot(name: PlotName, options: { chart?: string; id?: string; frame?: number } = {}): Promise<unknown> {
    return this.request("plot", [name, options]);
  }

  /** Pick the scene along a ray. With `select`, the server selects the picked node. */
  pick(origin: Vec3, direction: Vec3, options: PickOptions = {}): Promise<PickResult> {
    return this.request("pick", [origin, direction, options]) as Promise<PickResult>;
  }

  /** Move the measure tool's pointer along a ray, or place a point with `click`. */
  measure(origin: Vec3, direction: Vec3, options: MeasureOptions = {}): Promise<MeasureResult> {
    return this.request("measure", [origin, direction, options]) as Promise<MeasureResult>;
  }

  /** Store this client's camera pose for the commands that read it. */
  camera(pose: CameraPose): Promise<unknown> {
    return this.request("camera", [pose]);
  }

  bounds(): Promise<SceneBounds> {
    return this.request("bounds", []) as Promise<SceneBounds>;
  }

  /** Stop the server. */
  shutdown(): Promise<unknown> {
    this.closing = true;
    return this.request("shutdown", []);
  }

  /** The address of the binary buffer of a scene layer. */
  layerUrl(name: SceneLayerName): string {
    const { host, port, token } = this.endpoint;
    return `http://${host}:${port}/layer/${name}?token=${encodeURIComponent(token)}`;
  }

  close(): void {
    this.closing = true;
    this.socket.close();
  }

  private request(call: CommandName | ServerMethod, args: readonly unknown[]): Promise<unknown> {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const send = () => {
        this.pending.set(id, { resolve, reject });
        this.socket.send(JSON.stringify({ id, call, args }));
      };
      if (this.socket.readyState === WebSocket.OPEN) send();
      else if (this.socket.readyState === WebSocket.CONNECTING) this.socket.addEventListener("open", send, { once: true });
      else reject(new Error("the connection is closed"));
    });
  }

  private settle(id: number | string | null, ok: boolean, result: unknown, error: string | undefined): void {
    const pending = typeof id === "number" ? this.pending.get(id) : undefined;
    if (pending === undefined) return;
    this.pending.delete(id as number);
    if (ok) pending.resolve(result ?? null);
    else pending.reject(new Error(error ?? "the request failed"));
  }

  private rejectPending(reason: string): void {
    for (const pending of this.pending.values()) pending.reject(new Error(reason));
    this.pending.clear();
  }

  private fail(reason: string): void {
    this.failure = reason;
    this.socket.close();
  }
}
