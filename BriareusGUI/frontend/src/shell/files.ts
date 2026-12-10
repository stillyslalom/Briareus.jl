// The paths of files and folders that the session server reads or writes. The desktop
// window opens a native dialog. A browser gives a page no file paths, so the page prompts
// for the path as text, which works because the server runs on the same machine.

import { useCallback } from "react";
import { useHost, type FileRequest, type SaveRequest } from "../host";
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

/** Ask for the path of a file to write and run `write` with it. A canceled dialog runs nothing. */
export type SaveFile = (request: SaveRequest, write: (path: string) => void) => void;

export function useSaveFile(): SaveFile {
  const host = useHost();
  const overlays = useOverlays();
  return useCallback<SaveFile>(
    (request, write) => {
      if (host.saveFile !== undefined) {
        void host.saveFile(request).then((path) => {
          if (path !== null) write(path);
        });
        return;
      }
      overlays.askText({ title: request.title, label: "File path on this computer", placeholder: request.name, accept: write });
    },
    [host, overlays],
  );
}

/** Ask for a folder and run `accept` with its path. A canceled dialog runs nothing. */
export type OpenFolder = (title: string, accept: (path: string) => void) => void;

export function useOpenFolder(): OpenFolder {
  const host = useHost();
  const overlays = useOverlays();
  return useCallback<OpenFolder>(
    (title, accept) => {
      if (host.openFolder !== undefined) {
        void host.openFolder(title).then((path) => {
          if (path !== null) accept(path);
        });
        return;
      }
      overlays.askText({ title, label: "Folder path on this computer", accept });
    },
    [host, overlays],
  );
}

export const CAD_FILES: FileRequest["filters"] = [{ name: "CAD files", extensions: ["stl", "vrw"] }];
export const STL_FILES: FileRequest["filters"] = [{ name: "STL mesh", extensions: ["stl"] }];
export const CSV_FILES: FileRequest["filters"] = [{ name: "CSV table", extensions: ["csv"] }];
