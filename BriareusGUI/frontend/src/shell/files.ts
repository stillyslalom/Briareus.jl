// Asking for a file that the session server reads. The desktop window opens a native file
// dialog. A browser gives a page no file paths, so the page asks for the path as text,
// which works because the server runs on the same machine.

import { useCallback } from "react";
import { useHost, type FileRequest } from "../host";
import { useOverlays } from "./overlays";

/** Ask for a file and run `accept` with its path. A canceled dialog runs nothing. */
export type OpenFile = (request: FileRequest, accept: (path: string) => void) => void;

export function useOpenFile(): OpenFile {
  const host = useHost();
  const overlays = useOverlays();
  return useCallback<OpenFile>(
    (request, accept) => {
      if (host.openFile !== undefined) {
        void host.openFile(request).then((path) => {
          if (path !== null) accept(path);
        });
        return;
      }
      const extensions = request.filters.flatMap((filter) => filter.extensions.map((extension) => `.${extension}`));
      overlays.askText({
        title: request.title,
        label: "File path on this computer",
        placeholder: extensions.length > 0 ? extensions.join(", ") : undefined,
        accept,
      });
    },
    [host, overlays],
  );
}

export const CAD_FILES: FileRequest["filters"] = [{ name: "CAD files", extensions: ["stl", "vrw"] }];
export const STL_FILES: FileRequest["filters"] = [{ name: "STL mesh", extensions: ["stl"] }];
