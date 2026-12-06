// What the page needs from the program around it. In a browser, the page reads the session
// server's endpoint from its address, keeps the pane layout in the browser's storage, and
// offers a picture as a download. In the desktop window (`src-tauri/`), the shell process
// starts the session server, keeps the layout in the application's configuration
// directory, and saves a picture through a native dialog.

import { createContext, useContext } from "react";
import { endpointFromQuery, type Endpoint } from "./session/client";
import { browserLayoutStore, type LayoutStore } from "./shell/layout";

export interface Host {
  /** The session server to connect to, or `null` for a page without one. */
  endpoint: Endpoint | null;
  /** Where the pane layout is kept between visits. */
  layout: LayoutStore;
  /** Show the session's title on the window or the browser tab. */
  setTitle(title: string): void;
  /** Save a PNG picture under a name that the user chooses or the browser assigns. */
  savePicture(picture: Blob): Promise<void>;
  /**
   * Ask for a file that the session server reads. Resolves to the file's path, or to
   * `null` when the user cancels. A browser gives a page no file paths, so the browser
   * host has no such dialog, and the page asks for the path as text instead.
   */
  openFile?(request: FileRequest): Promise<string | null>;
}

/** A file dialog's title and its list of file types. */
export interface FileRequest {
  title: string;
  filters: readonly { name: string; extensions: readonly string[] }[];
}

/** The name that a saved picture starts with. */
export const PICTURE_NAME = "briareus-view.png";

/** The host of a page in a browser, with the page's query string. */
export function browserHost(query: string): Host {
  return {
    endpoint: endpointFromQuery(query),
    layout: browserLayoutStore,
    setTitle(title) {
      document.title = title;
    },
    async savePicture(picture) {
      const link = document.createElement("a");
      link.href = URL.createObjectURL(picture);
      link.download = PICTURE_NAME;
      link.click();
      URL.revokeObjectURL(link.href);
    },
  };
}

/** The shell's commands (`src-tauri/src/lib.rs`) and the window's title. */
export interface DesktopApi {
  invoke(command: string, args?: Record<string, unknown> | Uint8Array): Promise<unknown>;
  setTitle(title: string): Promise<void>;
}

/**
 * The host of the desktop window. The promise resolves once the session server listens,
 * and it rejects with the shell's message when the server does not start.
 *
 * The layout is read once here, because the dock reads it synchronously. Each save
 * updates that copy and then the file.
 */
export async function desktopHost(api: DesktopApi): Promise<Host> {
  const [endpoint, saved] = await Promise.all([
    api.invoke("session_endpoint") as Promise<{ port: number; token: string }>,
    api.invoke("load_layout").catch(() => null) as Promise<string | null>,
  ]);
  let layout = saved;
  return {
    endpoint: { host: "127.0.0.1", port: endpoint.port, token: endpoint.token },
    layout: {
      load: () => layout,
      save(text) {
        layout = text;
        // The layout is a convenience, so a failed write is not an error.
        void api.invoke("save_layout", { text }).catch(() => undefined);
      },
    },
    setTitle(title) {
      void api.setTitle(title).catch(() => undefined);
    },
    async savePicture(picture) {
      await api.invoke("save_picture", new Uint8Array(await picture.arrayBuffer()));
    },
    async openFile(request) {
      return ((await api.invoke("pick_file", { title: request.title, filters: request.filters })) as string | null) ?? null;
    },
  };
}

/** Whether the page runs in the desktop window. */
export function inDesktopWindow(): boolean {
  return "__TAURI_INTERNALS__" in globalThis;
}

/** The desktop window's API. The Tauri modules load only in the desktop window. */
export async function tauriApi(): Promise<DesktopApi> {
  const [{ invoke }, { getCurrentWindow }] = await Promise.all([import("@tauri-apps/api/core"), import("@tauri-apps/api/window")]);
  const current = getCurrentWindow();
  return { invoke: (command, args) => invoke(command, args), setTitle: (title) => current.setTitle(title) };
}

const editable = (target: EventTarget | null): boolean =>
  target instanceof HTMLElement && (target.isContentEditable || target.tagName === "INPUT" || target.tagName === "TEXTAREA");

/**
 * Keep the webview's page menu (reload, print, and inspect) out of the desktop window.
 * Text boxes keep their menu with cut, copy, and paste.
 */
export function suppressPageMenu(): void {
  document.addEventListener("contextmenu", (event) => {
    if (!editable(event.target)) event.preventDefault();
  });
}

export const HostContext = createContext<Host | null>(null);

export function useHost(): Host {
  const host = useContext(HostContext);
  if (host === null) throw new Error("no host in this component tree");
  return host;
}
