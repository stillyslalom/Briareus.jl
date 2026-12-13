// The paths of files and folders that the session server reads or writes. The desktop
// window opens a native dialog. A browser gives a page no file paths, so the page prompts
// for the path as text, which works because the server runs on the same machine.

import { useCallback } from "react";
import { useHost, type FileRequest, type SaveRequest } from "../host";
import { useOverlays } from "./overlays";

/**
 * Return a typed path without surrounding whitespace and without one pair of surrounding
 * double or single quotes, which Windows' *Copy as path* adds.
 */
export function cleanPath(text: string): string {
  const path = text.trim();
  const quote = path.charAt(0);
  if (path.length >= 2 && (quote === '"' || quote === "'") && path.endsWith(quote)) return path.slice(1, -1).trim();
  return path;
}

/**
 * Return a typed path to write, with the save request's extension appended when the file
 * name has no extension. A request that lists one file type has an extension, taken from
 * the suggested name when that name ends in it (".briar.toml" for "design.briar.toml") and
 * from the file type otherwise. A request for several file types leaves the name unchanged.
 */
export function withExtension(path: string, request: SaveRequest): string {
  const name = path.split(/[\\/]/).pop() ?? "";
  if (name === "" || name.includes(".")) return path;
  const types = request.filters.flatMap((filter) => filter.extensions);
  if (types.length !== 1) return path;
  const suggested = request.name.split(/[\\/]/).pop() ?? "";
  const dot = suggested.indexOf(".");
  const suffix = dot > 0 ? suggested.slice(dot) : "";
  return path + (suffix.toLowerCase().endsWith(`.${types[0].toLowerCase()}`) ? suffix : `.${types[0]}`);
}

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
        label: "File path",
        placeholder: extensions.length > 0 ? extensions.join(", ") : undefined,
        wide: true,
        accept: (text) => accept(cleanPath(text)),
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
      // A typed path gets the request's extension. The path from the desktop window's dialog is passed unchanged.
      overlays.askText({ title: request.title, label: "File path", placeholder: request.name, wide: true, accept: (text) => write(withExtension(cleanPath(text), request)) });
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
      overlays.askText({ title, label: "Folder path", wide: true, accept: (text) => accept(cleanPath(text)) });
    },
    [host, overlays],
  );
}

export const CAD_FILES: FileRequest["filters"] = [{ name: "CAD files", extensions: ["stl", "vrw"] }];
export const STL_FILES: FileRequest["filters"] = [{ name: "STL mesh", extensions: ["stl"] }];
export const CSV_FILES: FileRequest["filters"] = [{ name: "CSV table", extensions: ["csv"] }];
