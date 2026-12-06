// Starts a session server and the Vite development server, and prints the page address
// with the server's port and token:
//
//     npm run dev [-- design.briar]

import { createServer } from "vite";
import { startServer } from "./serve.mjs";

const design = process.argv[2];
console.log("Starting the session server…");
const server = await startServer({ design });
const vite = await createServer();
await vite.listen();
const address = vite.resolvedUrls?.local[0] ?? "http://127.0.0.1:5173/";
console.log(`\nOpen ${address}?port=${server.port}&token=${server.token}\n`);

const stop = async () => {
  server.stop();
  await vite.close();
  process.exit(0);
};
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
server.process.once("exit", () => {
  console.log("The session server stopped.");
  void stop();
});
