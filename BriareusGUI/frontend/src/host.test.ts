import { afterEach, describe, expect, it, vi } from "vitest";
import { browserHost, desktopHost, type DesktopApi } from "./host";

/** A shell that records each call and answers from a table. */
function fakeShell(answers: Record<string, unknown>) {
  const calls: Array<[string, unknown]> = [];
  const headers: Array<Record<string, string> | undefined> = [];
  const titles: string[] = [];
  let closed = 0;
  const api: DesktopApi = {
    invoke(command, args, options) {
      calls.push([command, args]);
      headers.push(options?.headers);
      const answer = answers[command];
      return answer instanceof Error ? Promise.reject(answer) : Promise.resolve(answer);
    },
    async setTitle(title) {
      titles.push(title);
    },
    async close() {
      closed += 1;
    },
  };
  return { api, calls, headers, titles, closed: () => closed };
}

describe("the browser host", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("reads the endpoint from the query", () => {
    expect(browserHost("?port=8123&token=abc").endpoint).toEqual({ host: "127.0.0.1", port: 8123, token: "abc" });
    expect(browserHost("").endpoint).toBeNull();
  });

  it("opens one Help window, and focuses it for a later topic", async () => {
    const popup = { closed: false, focused: 0, focus: () => void (popup.focused += 1) };
    const opened: string[][] = [];
    const open = (address: string, name: string, features: string) => {
      opened.push([address, name, features]);
      return popup;
    };
    vi.stubGlobal("window", { location: { pathname: "/app/" }, open });
    const host = browserHost("?port=8123&token=abc");
    expect(await host.openHelpWindow("beams.pointing")).toBe(true);
    expect(opened).toHaveLength(1);
    const [address, name, features] = opened[0];
    // The address contains the topic and the session, and no server token.
    expect(address).toBe("/app/?help=beams.pointing&session=8123");
    expect(name).toBe("briareus-help-8123");
    expect(features).toContain("popup");
    // The open window is focused and not loaded again, and a closed one opens again.
    expect(await host.openHelpWindow("part.triad")).toBe(true);
    expect(opened).toHaveLength(1);
    expect(popup.focused).toBe(2);
    popup.closed = true;
    expect(await host.openHelpWindow("part.triad")).toBe(true);
    expect(opened.map(([next]) => next)).toEqual(["/app/?help=beams.pointing&session=8123", "/app/?help=part.triad&session=8123"]);
  });

  it("reports a blocked Help window", async () => {
    vi.stubGlobal("window", { location: { pathname: "/" }, open: () => null });
    expect(await browserHost("?port=8123&token=abc").openHelpWindow("beams.pointing")).toBe(false);
  });
});

describe("the desktop host", () => {
  it("connects to the shell's session server", async () => {
    const shell = fakeShell({ session_endpoint: { port: 51234, token: "abc" }, load_layout: null });
    const host = await desktopHost(shell.api);
    expect(host.endpoint).toEqual({ host: "127.0.0.1", port: 51234, token: "abc" });
    expect(host.layout.load()).toBeNull();
    host.setTitle("Briareus | hohlraum");
    expect(shell.titles).toEqual(["Briareus | hohlraum"]);
  });

  it("keeps the layout in memory and sends each save to the shell", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: '{"saved":1}' });
    const host = await desktopHost(shell.api);
    expect(host.layout.load()).toBe('{"saved":1}');
    host.layout.save('{"saved":2}');
    expect(host.layout.load()).toBe('{"saved":2}');
    expect(shell.calls).toContainEqual(["save_layout", { text: '{"saved":2}' }]);
  });

  it("starts without a layout when the shell cannot read one", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: new Error("no file") });
    expect((await desktopHost(shell.api)).layout.load()).toBeNull();
  });

  it("reports a server that did not start", async () => {
    const shell = fakeShell({ session_endpoint: new Error("The program `julia` did not run: program not found"), load_layout: null });
    await expect(desktopHost(shell.api)).rejects.toThrow("`julia` did not run");
  });

  it("opens the shell's file dialog, and returns no path when the user cancels", async () => {
    const request = { title: "Open a CAD file", filters: [{ name: "CAD files", extensions: ["step", "stp"] }] };
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, pick_file: "C:/parts/shield.step" });
    const host = await desktopHost(shell.api);
    expect(await host.openFile?.(request)).toBe("C:/parts/shield.step");
    expect(shell.calls.at(-1)).toEqual(["pick_file", request]);
    const canceled = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, pick_file: null });
    expect(await (await desktopHost(canceled.api)).openFile?.(request)).toBeNull();
    // a page in a browser has no file dialog
    expect(browserHost("?port=1&token=t").openFile).toBeUndefined();
  });

  it("opens the shell's folder dialog", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, pick_folder: "C:/diagnostics" });
    const host = await desktopHost(shell.api);
    expect(await host.openFolder?.("Add a folder")).toBe("C:/diagnostics");
    expect(shell.calls.at(-1)).toEqual(["pick_folder", { title: "Add a folder" }]);
    expect(browserHost("?port=1&token=t").openFolder).toBeUndefined();
  });

  it("has the shell open the documentation outside the window", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, open_url: null });
    const host = await desktopHost(shell.api);
    host.openUrl("https://example.org/docs/gui/");
    expect(shell.calls.at(-1)).toEqual(["open_url", { url: "https://example.org/docs/gui/" }]);
  });

  it("sends a picture to the shell as bytes", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, save_picture: true });
    const host = await desktopHost(shell.api);
    await host.savePicture(new Blob([new Uint8Array([137, 80, 78, 71])]));
    const [command, bytes] = shell.calls.at(-1)!;
    expect(command).toBe("save_picture");
    expect(Array.from(bytes as Uint8Array)).toEqual([137, 80, 78, 71]);
    // the suggested name travels in a header, and a plot's picture has the plot's name
    expect(shell.headers.at(-1)).toEqual({ "file-name": "briareus-view.png" });
    await host.savePicture(new Blob(["<svg/>"]), "briareus-slice.svg");
    expect(shell.headers.at(-1)).toEqual({ "file-name": "briareus-slice.svg" });
  });

  it("gets the path for a server-written file from the shell", async () => {
    const request = { title: "Export the plot's data", name: "briareus-slice.svg", filters: [{ name: "SVG drawing", extensions: ["svg"] }] };
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, pick_save_file: "C:/out/slice.svg" });
    const host = await desktopHost(shell.api);
    expect(await host.saveFile?.(request)).toBe("C:/out/slice.svg");
    expect(shell.calls.at(-1)).toEqual(["pick_save_file", request]);
    expect(browserHost("?port=1&token=t").saveFile).toBeUndefined();
  });

  it("opens a plot window through the shell, with the plot and its view state in the address", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, open_plot_window: null });
    const host = await desktopHost(shell.api);
    expect(await host.openPlotWindow("slice", { hidden: ["worst"] }, "1ω Slice")).toBe(true);
    const [command, args] = shell.calls.at(-1)!;
    expect(command).toBe("open_plot_window");
    expect(args).toMatchObject({ plot: "slice", title: "1ω Slice" });
    expect(new URLSearchParams((args as { query: string }).query).get("view")).toBe('{"hidden":["worst"]}');
    // a shell that cannot open the window leaves the plot docked
    const failing = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, open_plot_window: new Error("no window") });
    expect(await (await desktopHost(failing.api)).openPlotWindow("slice", {}, "1ω Slice")).toBe(false);
    host.closeWindow();
    expect(shell.closed()).toBe(1);
  });

  it("opens the Help window through the shell, with the topic and the session in the address", async () => {
    const shell = fakeShell({ session_endpoint: { port: 51234, token: "t" }, load_layout: null, open_help_window: null });
    const host = await desktopHost(shell.api);
    expect(await host.openHelpWindow("start.keys")).toBe(true);
    expect(shell.calls.at(-1)).toEqual(["open_help_window", { query: "help=start.keys&session=51234" }]);
    // a shell that cannot open the window leaves Help to the panel in the main window
    const failing = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, open_help_window: new Error("no window") });
    expect(await (await desktopHost(failing.api)).openHelpWindow("start.keys")).toBe(false);
  });
});
