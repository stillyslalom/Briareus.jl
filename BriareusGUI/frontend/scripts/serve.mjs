// Starts a Briareus session server as a child process and reads the line that reports its
// port and token. The development script and the server tests share this file.

import { spawn } from "node:child_process";
import { dirname, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

const packageDir = resolve(dirname(fileURLToPath(import.meta.url)), "..", "..");

/**
 * Start `briareus serve` and resolve once the server listens.
 *
 * With the environment variable `BRIAREUS_SERVE` set to a built `briareus` executable,
 * that executable runs. Otherwise Julia runs the package from this checkout, which
 * takes longer to start.
 *
 * @param {{ design?: string, port?: number }} [options] a design file to open, and a fixed port
 * @returns {Promise<{ port: number, token: string, process: import("node:child_process").ChildProcess, stop: () => void }>}
 */
export function startServer(options = {}) {
  const args = ["serve"];
  if (options.design !== undefined) args.push(options.design);
  if (options.port !== undefined) args.push("--port", String(options.port));
  const executable = process.env.BRIAREUS_SERVE;
  const child = executable
    ? spawn(executable, args, { stdio: ["ignore", "pipe", "inherit"] })
    : spawn(
        process.env.JULIA ?? "julia",
        [`--project=${packageDir}`, "--threads=auto", "-e", "using BriareusGUI; exit(BriareusGUI._main(ARGS))", ...args],
        { stdio: ["ignore", "pipe", "inherit"] },
      );
  return new Promise((resolvePromise, reject) => {
    const lines = createInterface({ input: child.stdout });
    lines.once("line", (line) => {
      try {
        const info = JSON.parse(line);
        resolvePromise({ port: info.port, token: info.token, process: child, stop: () => child.kill() });
      } catch {
        reject(new Error(`the session server printed an unexpected line: ${line}`));
      }
    });
    child.once("error", reject);
    child.once("exit", (code) => reject(new Error(`the session server stopped with code ${code} before it listened`)));
  });
}
