// The bar at the top of every plot pane, docked or in a separate window. It contains the File
// and View menus, the plot title, an out-of-date badge, and the button that moves the plot
// between the main window and a separate window.

import { useCallback, type MouseEvent, type RefObject } from "react";
import { useHost } from "../host";
import { PLOT_FORMATS, type PlotName } from "../protocol";
import { useSession } from "../session/session";
import { trimSeparators, useOverlays, type MenuItem } from "../shell/overlays";
import { copyPicture, svgBlob, svgToPng } from "./exports";

/** The actions that a plot body provides to the bar. The bar reads them each time a menu opens. */
export interface PlotActions {
  /** Return the plot as SVG text. Undefined while the body has no content. */
  svg?: () => Promise<string | null> | string | null;
  /** Return the plot as a PNG image. When undefined, the bar renders the PNG from the SVG text. */
  png?: () => Promise<Blob | null>;
  resetZoom?: () => void;
  autoscale?: () => void;
  /** Extra View menu items for this plot. */
  viewItems?: () => MenuItem[];
  /** The server plot that *Export data* writes, with its chart or imager key and its frame. */
  exported?: () => { name: PlotName; key?: string; frame?: number } | null;
}

/** The status that a plot body reports to the bar. */
export interface PlotStatus {
  title: string;
  stale: boolean;
}

export interface PlotChromeProps {
  /** The default base name for saved files. */
  fileName: string;
  status: PlotStatus;
  actions: RefObject<PlotActions>;
  placement: "docked" | "window";
  /** Move the plot to a separate window, or back to the main window. */
  move: () => void;
}

const FILE_TYPES: Record<string, string> = { csv: "CSV table", svg: "SVG drawing" };

export function PlotChrome({ fileName, status, actions, placement, move }: PlotChromeProps) {
  const session = useSession();
  const host = useHost();
  const overlays = useOverlays();

  const picture = useCallback(async (): Promise<Blob | null> => {
    const current = actions.current;
    if (current.png !== undefined) return current.png();
    const text = await current.svg?.();
    return text === null || text === undefined ? null : svgToPng(text);
  }, [actions]);

  const exportData = useCallback(() => {
    const exported = actions.current.exported?.();
    if (exported === null || exported === undefined) return;
    const extension = PLOT_FORMATS[exported.name];
    const write = (path: string) => void session.client.call("br_export_plot", exported.name, path, exported.key ?? "", exported.frame ?? 0).catch(() => undefined);
    const request = { title: "Export the plot's data", name: `${fileName}.${extension}`, filters: [{ name: FILE_TYPES[extension], extensions: [extension] }] };
    if (host.saveFile !== undefined) {
      void host.saveFile(request).then((path) => {
        if (path !== null) write(path);
      });
    } else {
      overlays.askText({ title: request.title, label: "File path on this computer", placeholder: request.name, accept: write });
    }
  }, [actions, fileName, host, overlays, session]);

  const openFile = (event: MouseEvent<HTMLButtonElement>) => {
    const current = actions.current;
    const hasPicture = current.svg !== undefined || current.png !== undefined;
    const box = event.currentTarget.getBoundingClientRect();
    overlays.openMenu(box.left, box.bottom + 2, [
      {
        text: "Save PNG…",
        enabled: hasPicture,
        run: () => void picture().then((blob) => (blob === null ? undefined : host.savePicture(blob, `${fileName}.png`))),
      },
      {
        text: "Save SVG…",
        enabled: current.svg !== undefined,
        run: () => void Promise.resolve(current.svg?.()).then((text) => (text === null || text === undefined ? undefined : host.savePicture(svgBlob(text), `${fileName}.svg`))),
      },
      { text: "Export data…", enabled: current.exported?.() != null, run: exportData },
      null,
      { text: "Copy image", enabled: hasPicture, run: () => void picture().then((blob) => (blob === null ? undefined : copyPicture(blob))) },
    ]);
  };

  const openView = (event: MouseEvent<HTMLButtonElement>) => {
    const current = actions.current;
    const box = event.currentTarget.getBoundingClientRect();
    const items: (MenuItem | null)[] = [];
    if (current.resetZoom !== undefined) items.push({ text: "Reset zoom", run: current.resetZoom });
    if (current.autoscale !== undefined) items.push({ text: "Autoscale", run: current.autoscale });
    items.push(null, ...(current.viewItems?.() ?? []));
    const trimmed = trimSeparators(items);
    overlays.openMenu(box.left, box.bottom + 2, trimmed.length > 0 ? trimmed : [{ text: "No view options", enabled: false, run: () => undefined }]);
  };

  return (
    <div className="plot-chrome">
      <button className="plot-menu" onClick={openFile}>
        File
      </button>
      <button className="plot-menu" onClick={openView}>
        View
      </button>
      <span className="plot-title" title={status.title}>
        {status.title}
      </span>
      {status.stale && (
        <span className="plot-stale" title="The design changed after this result. Run the analysis again to update the plot.">
          out of date
        </span>
      )}
      <button className="plot-move" onClick={move} title={placement === "docked" ? "Move this plot to a separate window" : "Move this plot back to the main window"}>
        {placement === "docked" ? "Pop out ↗" : "Dock back ↙"}
      </button>
    </div>
  );
}
