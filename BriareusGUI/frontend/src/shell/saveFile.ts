// The path request for a file that the session server writes. The desktop window opens a
// native save dialog. A browser does not expose file paths to a page, so the page prompts
// for the path as text instead.

import { useCallback } from "react";
import { useHost, type SaveRequest } from "../host";
import { useOverlays } from "./overlays";

/**
 * Returns a function that requests a path for `request` and calls `write` with the path.
 * `write` is not called when the user cancels.
 */
export function useSaveFile(): (request: SaveRequest, write: (path: string) => void) => void {
  const host = useHost();
  const overlays = useOverlays();
  return useCallback(
    (request, write) => {
      if (host.saveFile !== undefined) {
        void host.saveFile(request).then((path) => {
          if (path !== null) write(path);
        });
      } else {
        overlays.askText({ title: request.title, label: "File path on this computer", placeholder: request.name, accept: write });
      }
    },
    [host, overlays],
  );
}
