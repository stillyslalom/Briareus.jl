import react from "@vitejs/plugin-react";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { defineConfig, type Plugin } from "vite";

const HELP_FILE = fileURLToPath(new URL("../src/qml/common/help.js", import.meta.url));
const HELP_MODULE = "briareus-help";
const HELP_ID = "\0briareus-help";

// The Help entries are in the Qt window's file until that window is removed. The file
// starts with a QML pragma, which is not JavaScript, and it exports nothing. The plugin
// serves the file as the module `briareus-help` without the pragma and with the file's
// names exported, so both windows read the same entries.
function qmlHelp(): Plugin {
  return {
    name: "briareus-qml-help",
    resolveId(source) {
      return source === HELP_MODULE ? HELP_ID : null;
    },
    async load(id) {
      if (id !== HELP_ID) return null;
      this.addWatchFile(HELP_FILE);
      const code = await readFile(HELP_FILE, "utf8");
      return code.replace(/^\.pragma library[ \t]*$/m, "") + "\nexport { pages, has, hint, text, pageOf };\n";
    },
  };
}

export default defineConfig({
  plugins: [qmlHelp(), react()],
  server: { host: "127.0.0.1", port: 5173 },
  build: { target: "es2022", chunkSizeWarningLimit: 1500 },
});
