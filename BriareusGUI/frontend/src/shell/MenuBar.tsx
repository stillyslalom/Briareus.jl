// The menu bar at the top of the main window. The menus are defined as data in
// `appMenu.ts`, and this component opens them, runs their commands, and handles their
// keyboard shortcuts. The bar also shows the session's prompt after a session opens with
// changed CAD files.

import type { DockviewApi } from "dockview-react";
import { useEffect, useMemo, useRef, useState, type MouseEvent } from "react";
import { openHelp } from "../help/help";
import { inDesktopWindow, useHost } from "../host";
import { useProperty, useSession } from "../session/session";
import { viewPicture } from "../viewport/picture";
import { MENU_TITLES, OPEN_FILES, PALETTE_LINE, SAVE_FILES, SAVE_FOLDERS, appMenus, menuShortcut, runShortcut, type MenuActions, type MenuPanel } from "./appMenu";
import { useOpenFile, useOpenFolder, useSaveFile } from "./files";
import { CAD_PREP_PANEL, CUT_PANEL, RETUNE_PANEL, TRANSFORM_PANEL, editingText, requestLayoutReset, showFloatingPanel, showResults, type FloatingPanel } from "./layout";
import { useOverlays } from "./overlays";
import { CommandPalette } from "./CommandPalette";
import { menuEntries, sightEntries, treeEntries, type PaletteEntry } from "./palette";
import { parsePorts, portListPrompt, portViewEntries } from "../viewport/ports";

const PANELS: Record<MenuPanel, FloatingPanel> = { transform: TRANSFORM_PANEL, retune: RETUNE_PANEL, cadprep: CAD_PREP_PANEL, cut: CUT_PANEL };

/** The tree rows that the palette fits the view to after it selects them. */
const FIT_KINDS = ["target", "comp", "window", "part", "piece", "assembly", "frame", "group", "quad", "beam"];

/**
 * The commands of the application menu, for the main window's dock. The palette command
 * passes the palette entries to `showPalette`. The menu lines come first, and the model
 * tree rows, beam ports, and diagnostic views follow once the session replies.
 */
function useMenuActions(dock: DockviewApi | null, showPalette: (update: (current: PaletteEntry[] | null) => PaletteEntry[] | null) => void): MenuActions {
  const session = useSession();
  const host = useHost();
  const openFile = useOpenFile();
  const saveFile = useSaveFile();
  const openFolder = useOpenFolder();
  const overlays = useOverlays();
  return useMemo<MenuActions>(() => {
    const call = (command: string, ...args: unknown[]) =>
      void (session.client.call as (name: string, ...rest: unknown[]) => Promise<unknown>)(command, ...args).catch(() => undefined);
    const actions: MenuActions = {
      call,
      open(kind) {
        const spec = OPEN_FILES[kind];
        openFile(spec, (path) => call(spec.command, path));
      },
      save(kind) {
        const spec = SAVE_FILES[kind];
        saveFile(spec, (path) => call(spec.command, path, ...spec.args));
      },
      saveFolder(kind) {
        const spec = SAVE_FOLDERS[kind];
        openFolder(spec.title, (path) => call(spec.command, path));
      },
      saveSession() {
        if ((session.store.getState().properties.sessionPath ?? "") === "") actions.save("session");
        else call("br_save_session", "", false);
      },
      showTask(key) {
        call("br_select", `task:${key}`);
        if (dock !== null) showResults(dock, key);
      },
      showResults(key) {
        if (dock !== null) showResults(dock, key);
      },
      showPanel(panel) {
        if (dock !== null) showFloatingPanel(dock, PANELS[panel]);
      },
      help: openHelp,
      resetLayout: requestLayoutReset,
      docs() {
        void session.client.call("br_docs_url").then((url) => typeof url === "string" && url !== "" && host.openUrl(url));
      },
      saveView() {
        void viewPicture.save?.().catch((error: unknown) => console.error(error));
      },
      quit: inDesktopWindow() ? () => host.closeWindow() : undefined,
      palette() {
        const client = session.client;
        const commands = menuEntries(appMenus(session.store.getState().properties, actions)).filter((entry) => entry.text !== PALETTE_LINE);
        showPalette(() => commands);
        const tree = {
          select(id: string, kind: string) {
            void client
              .call("br_select", id)
              .then(() => (FIT_KINDS.includes(kind) ? client.call("br_fit_selection") : undefined))
              .catch(() => undefined);
          },
          lookAlong(id: string) {
            void client
              .call("br_select", id)
              .then(() => client.call("br_look_along_beam"))
              .catch(() => undefined);
          },
        };
        const look = (id: string) => call("br_look_from_diagnostic", id);
        const lines = (value: unknown) => (Array.isArray(value) ? value.filter((x): x is string => typeof x === "string") : []);
        const lookFrom = (name: string) => call("br_look_from_port", name, "");
        void Promise.all([client.call("br_palette_rows"), client.call("br_diagnostic_sights"), client.call("br_port_list", "diagnostic")])
          .then(([rows, sights, value]) => {
            const ports = parsePorts(value);
            const openList = () => overlays.search(portListPrompt(ports, "Look from port", lookFrom));
            showPalette((current) => (current === null ? null : [...commands, ...treeEntries(lines(rows), tree), ...sightEntries(lines(sights), look), ...portViewEntries(ports, lookFrom, openList)]));
          })
          .catch(() => undefined);
      },
      portFrame() {
        void session.client
          .call("br_port_list", "all")
          .then((value) => overlays.search(portListPrompt(parsePorts(value), "Add port frame", (name) => call("br_add_named_port_frame", name))))
          .catch(() => undefined);
      },
    };
    return actions;
  }, [dock, host, openFile, openFolder, overlays, saveFile, session, showPalette]);
}

/**
 * After a session opens, show the session's prompt to read the CAD files that changed on
 * disk since the session was saved, or to use the copies saved with the session.
 */
function useCadPrompt(): void {
  const session = useSession();
  const overlays = useOverlays();
  const prompt = useProperty("cadPrompt") ?? "";
  useEffect(() => {
    if (prompt === "") return;
    const call = (name: "br_reload_cad_sources" | "br_keep_cad_copies") => void session.client.call(name).catch(() => undefined);
    overlays.confirm({
      title: "CAD files changed",
      text: prompt,
      acceptText: "Reload changed files",
      rejectText: "Keep saved copies",
      accept: () => call("br_reload_cad_sources"),
      reject: () => call("br_keep_cad_copies"),
    });
  }, [prompt, overlays, session]);
}

export function MenuBar({ dock }: { dock: DockviewApi | null }) {
  const session = useSession();
  const overlays = useOverlays();
  const [palette, setPalette] = useState<PaletteEntry[] | null>(null);
  const actions = useMenuActions(dock, setPalette);
  const [active, setActive] = useState<number | null>(null);
  // Whether a title's menu was open when the pointer went down on the title. A click on the
  // title of the open menu then closes the menu instead of opening it again.
  const wasOpen = useRef(false);
  useCadPrompt();

  // The menus are built when one opens, from the session's state at that time.
  const open = (index: number, title: HTMLElement) => {
    const menus = appMenus(session.store.getState().properties, actions);
    const box = title.getBoundingClientRect();
    overlays.openMenu(box.left, box.bottom, menus[index].items, () => setActive((current) => (current === index ? null : current)));
    setActive(index);
  };

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented) return;
      const command = menuShortcut(event, editingText(event.target));
      if (command === null) return;
      if (runShortcut(command, session.store.getState().properties, actions)) event.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [actions, session]);

  return (
    <nav className="menu-bar" role="menubar">
      {MENU_TITLES.map((title, index) => (
        <button
          key={title}
          type="button"
          role="menuitem"
          aria-haspopup="menu"
          aria-expanded={active === index}
          className={active === index ? "open" : undefined}
          onPointerDown={() => {
            wasOpen.current = active === index;
          }}
          onClick={(event: MouseEvent<HTMLButtonElement>) => {
            if (wasOpen.current) {
              wasOpen.current = false;
              return;
            }
            open(index, event.currentTarget);
          }}
          // With one menu open, moving to another title opens that title's menu.
          onPointerEnter={(event) => {
            if (active !== null && active !== index) open(index, event.currentTarget);
          }}
        >
          {title}
        </button>
      ))}
      <CommandPalette entries={palette} onClose={() => setPalette(null)} />
    </nav>
  );
}
