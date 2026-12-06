import { describe, expect, it } from "vitest";
import { browserHost, desktopHost, type DesktopApi } from "./host";

/** A shell that records each call and answers from a table. */
function fakeShell(answers: Record<string, unknown>) {
  const calls: Array<[string, unknown]> = [];
  const titles: string[] = [];
  const api: DesktopApi = {
    invoke(command, args) {
      calls.push([command, args]);
      const answer = answers[command];
      return answer instanceof Error ? Promise.reject(answer) : Promise.resolve(answer);
    },
    async setTitle(title) {
      titles.push(title);
    },
  };
  return { api, calls, titles };
}

describe("the browser host", () => {
  it("reads the endpoint from the query", () => {
    expect(browserHost("?port=8123&token=abc").endpoint).toEqual({ host: "127.0.0.1", port: 8123, token: "abc" });
    expect(browserHost("").endpoint).toBeNull();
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

  it("sends a picture to the shell as bytes", async () => {
    const shell = fakeShell({ session_endpoint: { port: 1, token: "t" }, load_layout: null, save_picture: true });
    const host = await desktopHost(shell.api);
    await host.savePicture(new Blob([new Uint8Array([137, 80, 78, 71])]));
    const [command, bytes] = shell.calls.at(-1)!;
    expect(command).toBe("save_picture");
    expect(Array.from(bytes as Uint8Array)).toEqual([137, 80, 78, 71]);
  });
});
