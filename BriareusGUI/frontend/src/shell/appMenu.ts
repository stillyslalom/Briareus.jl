// The application menu: the menus of the menu bar as data, the files that their commands
// read and write, and their keyboard shortcuts. `MenuBar.tsx` draws the menus and runs the
// commands.

import type { FileRequest } from "../host";
import { FRAME_STATS, getFlag, setFlag } from "../prefs";
import type { Properties } from "../protocol";
import type { MenuItem } from "./overlays";
import type { KeyStroke } from "./layout";

/** The files that a menu command reads, with the presenter command that reads each. */
export const OPEN_FILES = {
  session: { title: "Open Briareus session", filters: [{ name: "Briareus session", extensions: ["briar", "toml"] }], command: "br_open_session" },
  vrw: { title: "Import VisRad workspace", filters: [{ name: "VisRad workspace", extensions: ["vrw"] }], command: "br_import_visrad_workspace" },
  beams: { title: "Import beam table", filters: [{ name: "Beam table", extensions: ["csv", "tsv", "txt"] }], command: "br_import_beams" },
  sst: { title: "Apply NIF SST pointing file", filters: [{ name: "SST pointing", extensions: ["csv", "tsv", "txt"] }], command: "br_import_sst" },
  summary: { title: "Apply VisRad laser beam summary", filters: [{ name: "Beam summary", extensions: ["csv", "tsv", "txt"] }], command: "br_import_summary" },
  compare: { title: "Compare with saved design or VisRad workspace", filters: [{ name: "Designs", extensions: ["briar", "vrw"] }], command: "br_compare_design" },
  stl: { title: "Insert part from STL mesh", filters: [{ name: "STL mesh", extensions: ["stl"] }], command: "br_add_stl" },
} as const satisfies Record<string, FileRequest & { command: string }>;

/** The files that menu commands write, each with a dialog title, suggested name, filters, and command with extra arguments. */
export const SAVE_FILES = {
  session: { title: "Save session with embedded CAD files", name: "design.briar", filters: [{ name: "Briareus session", extensions: ["briar"] }], command: "br_save_session", args: [false] },
  sessionRefs: { title: "Save session with CAD file paths", name: "design.briar.toml", filters: [{ name: "Briareus session (CAD paths only)", extensions: ["toml"] }], command: "br_save_session", args: [true] },
  vrw: { title: "Export VisRad workspace copy with current beams", name: "design.vrw", filters: [{ name: "VisRad workspace", extensions: ["vrw"] }], command: "br_export_visrad_workspace", args: [] },
  beams: { title: "Export beam table", name: "beams.csv", filters: [{ name: "CSV table", extensions: ["csv"] }], command: "br_export_beams", args: [] },
  sst: { title: "Export NIF SST pointing file", name: "pointing.csv", filters: [{ name: "CSV table", extensions: ["csv"] }], command: "br_export_sst", args: [] },
  summary: { title: "Export VisRad laser beam summary", name: "beam-summary.csv", filters: [{ name: "CSV table", extensions: ["csv"] }], command: "br_export_summary", args: [] },
  stl: { title: "Export target as STL (mm)", name: "target.stl", filters: [{ name: "STL mesh", extensions: ["stl"] }], command: "br_export_stl", args: [] },
  script: { title: "Export design as Julia script", name: "design.jl", filters: [{ name: "Julia script", extensions: ["jl"] }], command: "br_export_script", args: [] },
} as const satisfies Record<string, FileRequest & { name: string; command: string; args: readonly unknown[] }>;

/** The folders that a menu command writes into. */
export const SAVE_FOLDERS = {
  results: { title: "Select folder for results (drive and drive history, if computed)", command: "br_export_results" },
  review: { title: "Select folder for 1ω review report (HTML, CSV, and SVG slices)", command: "br_tl_review" },
} as const;

export type OpenKind = keyof typeof OPEN_FILES;
export type SaveKind = keyof typeof SAVE_FILES;
export type FolderKind = keyof typeof SAVE_FOLDERS;

/** The floating panels that a menu command opens. */
export type MenuPanel = "transform" | "retune" | "cadprep" | "cut";

/** The actions behind the menu commands, which `MenuBar.tsx` supplies. */
export interface MenuActions {
  call(command: string, ...args: unknown[]): void;
  open(kind: OpenKind): void;
  save(kind: SaveKind): void;
  saveFolder(kind: FolderKind): void;
  /** Save the session to its file, or ask for a file when the session has none. */
  saveSession(): void;
  showTask(key: string): void;
  showResults(key: string): void;
  showPanel(panel: MenuPanel): void;
  help(topic: string): void;
  docs(): void;
  saveView(): void;
  /** Close the window. Undefined in a browser, where a page cannot close its tab. */
  quit?: () => void;
  /** Open the command palette. */
  palette(): void;
  /** Open the list of beam and diagnostic ports, and add a port frame on the chosen port. */
  portFrame(): void;
  /** Restore the default pane layout. */
  resetLayout(): void;
}

/** The menu bar's titles, in the order of `appMenus`. */
export const MENU_TITLES = ["File", "Edit", "Insert", "Target", "Beams", "View", "Compute", "Tools", "Help"] as const;

/** One menu of the menu bar. */
export interface AppMenu {
  title: string;
  items: MenuItem[];
}

/** The menu line that opens the command palette, which the palette excludes from its list. */
export const PALETTE_LINE = "Command palette…";

/** The menu commands that have a keyboard shortcut. */
export type ShortcutCommand = "open" | "save" | "saveAs" | "undo" | "redo" | "remove" | "drive" | "help" | "palette";

/** The menu lines' shortcut labels. */
export const SHORTCUT_LABELS: Record<ShortcutCommand, string> = {
  open: "Ctrl+O",
  save: "Ctrl+S",
  saveAs: "Ctrl+Shift+S",
  undo: "Ctrl+Z",
  redo: "Ctrl+Y",
  remove: "Delete",
  drive: "Ctrl+R",
  help: "F1",
  palette: "Ctrl+K",
};

/**
 * The menu command of a key stroke. `editing` is true when a text box has the keyboard, where
 * Ctrl+Z, Ctrl+Y, and Delete edit the text.
 */
export function menuShortcut(stroke: KeyStroke, editing: boolean): ShortcutCommand | null {
  if (stroke.altKey) return null;
  const command = stroke.ctrlKey || stroke.metaKey;
  const key = stroke.key.toLowerCase();
  if (!command) {
    if (stroke.key === "F1") return "help";
    if (stroke.key === "Delete" && !stroke.shiftKey && !editing) return "remove";
    return null;
  }
  if (key === "o" && !stroke.shiftKey) return "open";
  if (key === "s") return stroke.shiftKey ? "saveAs" : "save";
  if (key === "r" && !stroke.shiftKey) return "drive";
  if (key === "k" && !stroke.shiftKey) return "palette";
  if (editing) return null;
  if (key === "z") return stroke.shiftKey ? "redo" : "undo";
  if (key === "y" && !stroke.shiftKey) return "redo";
  return null;
}

/** The selection kinds that *Remove selected* removes. */
const REMOVABLE = ["part", "assembly", "window", "frame"];

/** Run a shortcut's command. Returns whether the command applies in the current state. */
export function runShortcut(command: ShortcutCommand, properties: Partial<Properties>, a: MenuActions): boolean {
  switch (command) {
    case "open":
      a.open("session");
      return true;
    case "save":
      a.saveSession();
      return true;
    case "saveAs":
      a.save("session");
      return true;
    case "undo":
      if (properties.canUndo === true) a.call("br_undo");
      return true;
    case "redo":
      if (properties.canRedo === true) a.call("br_redo");
      return true;
    case "remove":
      if (!REMOVABLE.includes(properties.selKind ?? "")) return false;
      a.call("br_remove_selected");
      return true;
    case "drive":
      if (properties.driveBuilding !== true) {
        a.call("br_build");
        a.showResults("drive");
      }
      return true;
    case "help":
      a.help("start.layout");
      return true;
    case "palette":
      a.palette();
      return true;
  }
}

/** A line that checks one value of a setting. `keywords` are other words that the command palette searches. */
function choice(text: string, current: string | undefined, value: string, run: () => void, enabled?: boolean, keywords?: string): MenuItem {
  return { text, checked: current === value, run, enabled, keywords };
}

/** The menus of the menu bar for the session's current state. */
export function appMenus(properties: Partial<Properties>, a: MenuActions): AppMenu[] {
  const history = properties.timeHasHistory === true && properties.timeStale !== true;
  const count = properties.selectionCount ?? 0;
  const nif = properties.facility === "nif";
  const omega = properties.facility === "omega";
  const file: MenuItem[] = [
    { text: "Open session…", shortcut: SHORTCUT_LABELS.open, run: () => a.open("session") },
    { text: "Save session", shortcut: SHORTCUT_LABELS.save, run: () => a.saveSession() },
    { text: "Save session as…", shortcut: SHORTCUT_LABELS.saveAs, run: () => a.save("session") },
    { text: "Save session without CAD files…", run: () => a.save("sessionRefs") },
    null,
    // Ready-made targets, grouped by the facility they model: each comes with that facility's beams.
    {
      text: "New target",
      items: [
        {
          text: "NIF",
          items: [
            { text: "Hohlraum with capsule", run: () => a.call("br_new_target", "hohlraum") },
            { text: "Frustraum with capsule", run: () => a.call("br_new_target", "frustraum") },
            { text: "Halfraum pair with shock tube", run: () => a.call("br_new_target", "shock_tube") },
            { text: "Opacity halfraum", run: () => a.call("br_new_target", "opacity") },
          ],
        },
        { text: "OMEGA", items: [{ text: "Backlighter foil", run: () => a.call("br_new_target", "foil") }] },
        null,
        { text: "Empty", run: () => a.call("br_new_target", "empty") },
      ],
    },
    null,
    { text: "Import VisRad workspace…", run: () => a.open("vrw") },
    {
      // The export writes a copy of the imported workspace and never overwrites it.
      text: properties.visradSource === undefined || properties.visradSource === "" ? "Export VisRad workspace…" : `Export VisRad workspace (${properties.visradSource} copy)…`,
      enabled: properties.visradSource !== undefined && properties.visradSource !== "",
      run: () => a.save("vrw"),
    },
    null,
    { text: "Import beam table…", run: () => a.open("beams") },
    { text: "Apply VisRad SST pointing…", run: () => a.open("sst") },
    { text: "Apply VisRad beam summary…", run: () => a.open("summary") },
    null,
    { text: "Export beam table…", run: () => a.save("beams") },
    { text: "Export VisRad SST pointing…", run: () => a.save("sst") },
    { text: "Export VisRad beam summary…", run: () => a.save("summary") },
    { text: history ? "Export results with drive history…" : "Export results…", enabled: properties.driveCurrent === true, run: () => a.saveFolder("results") },
    { text: "Export target as STL…", run: () => a.save("stl") },
    { text: "Export Julia script…", run: () => a.save("script") },
    { text: "Export 1ω review report…", enabled: nif, run: () => a.saveFolder("review") },
    null,
    { text: "Compare with design…", run: () => a.open("compare") },
    { text: "Clear design comparison", run: () => a.call("br_clear_comparison") },
    null,
    { text: "Save view as image…", run: () => a.saveView() },
  ];
  if (a.quit !== undefined) file.push(null, { text: "Quit", run: a.quit });
  return [
    { title: "File", items: file },
    {
      title: "Edit",
      items: [
        // The presenter names the edit, as in "Undo view change (cutaway)".
        { text: properties.undoLabel || "Undo", shortcut: SHORTCUT_LABELS.undo, enabled: properties.canUndo === true, run: () => a.call("br_undo") },
        { text: properties.redoLabel || "Redo", shortcut: SHORTCUT_LABELS.redo, enabled: properties.canRedo === true, run: () => a.call("br_redo") },
        null,
        {
          text: count > 1 ? `Remove ${count} selected` : "Remove selected",
          shortcut: SHORTCUT_LABELS.remove,
          enabled: REMOVABLE.includes(properties.selKind ?? ""),
          run: () => a.call("br_remove_selected"),
        },
        { text: "Deselect", shortcut: "Esc", enabled: (properties.selKind ?? "") !== "", run: () => a.call("br_select", "") },
      ],
    },
    {
      title: "Insert",
      items: [
        { text: "Sphere", run: () => a.call("br_add_part", "sphere") },
        { text: "Disk", run: () => a.call("br_add_part", "disk") },
        { text: "Washer (annulus)", run: () => a.call("br_add_part", "annulus") },
        { text: "Rectangle", run: () => a.call("br_add_part", "rectangle") },
        { text: "Cylinder (tube)", run: () => a.call("br_add_part", "cylinder") },
        { text: "Cone (frustum)", run: () => a.call("br_add_part", "cone") },
        { text: "Hohlraum", run: () => a.call("br_add_part", "hohlraum") },
        { text: "Mesh from STL file…", run: () => a.open("stl") },
        null,
        { text: "Diagnostic window", enabled: properties.hasHohlraum === true, run: () => a.call("br_add_window") },
        null,
        { text: "Assembly from selected parts", run: () => a.call("br_new_assembly") },
        { text: "Child frame", keywords: "frame in selected frame coordinate", run: () => a.call("br_add_frame") },
        { text: "Port frame…", keywords: "diagnostic port axis DIM TANDM", run: () => a.portFrame() },
      ],
    },
    {
      title: "Target",
      items: [
        { text: "Properties", run: () => a.call("br_select", "target") },
        { text: "Prepare CAD target…", run: () => a.showPanel("cadprep") },
        {
          text: "Mesh",
          items: [
            choice("Coarse", properties.targetResolution, "coarse", () => a.call("br_set_resolution", "coarse")),
            choice("Standard", properties.targetResolution, "standard", () => a.call("br_set_resolution", "standard")),
            choice("Fine (converged)", properties.targetResolution, "fine", () => a.call("br_set_resolution", "fine")),
          ],
        },
      ],
    },
    {
      title: "Beams",
      items: [
        { text: "Properties", run: () => a.call("br_select", "beams") },
        {
          text: "Facility",
          items: [
            choice("NIF", properties.facility, "nif", () => a.call("br_set_facility", "nif")),
            choice("OMEGA", properties.facility, "omega", () => a.call("br_set_facility", "omega")),
            choice("OMEGA EP", properties.facility, "omega_ep", () => a.call("br_set_facility", "omega_ep")),
            choice("Other", properties.facility, "custom", () => a.call("br_set_facility", "custom")),
          ],
        },
        {
          text: "Load preset",
          items: [
            { text: "NIF quads (48)", enabled: nif, run: () => a.call("br_load_preset", "nif_quads") },
            { text: "NIF beams (192)", enabled: nif, run: () => a.call("br_load_preset", "nif_beams") },
            { text: "OMEGA hohlraum (40)", enabled: omega, run: () => a.call("br_load_preset", "omega_hohlraum") },
            { text: "OMEGA backlighter", enabled: omega, run: () => a.call("br_load_preset", "omega_backlighter") },
          ],
        },
        null,
        { text: "Split all quads into beams", enabled: properties.hasQuads === true, run: () => a.call("br_split_quads", "beams") },
        { text: "Merge all beams into quads", enabled: properties.hasQuads === true, run: () => a.call("br_merge_quads", "beams") },
        null,
        { text: "All on", run: () => a.call("br_tree_on", "beams", true) },
        { text: "All off", run: () => a.call("br_tree_on", "beams", false) },
      ],
    },
    {
      title: "View",
      items: [
        { text: PALETTE_LINE, shortcut: SHORTCUT_LABELS.palette, run: () => a.palette() },
        { text: "Reset layout", keywords: "panes panels tabs restore default arrangement", run: () => a.resetLayout() },
        null,
        { text: "Fit all", run: () => a.call("br_fit_all") },
        { text: "Fit selection", run: () => a.call("br_fit_selection") },
        {
          text: "Standard view",
          items: [
            { text: "Isometric", run: () => a.call("br_standard_view", "iso") },
            { text: "Front (along +y)", run: () => a.call("br_standard_view", "front") },
            { text: "Back (along −y)", run: () => a.call("br_standard_view", "back") },
            { text: "Right (along −x)", run: () => a.call("br_standard_view", "right") },
            { text: "Left (along +x)", run: () => a.call("br_standard_view", "left") },
            { text: "Top (along −z)", run: () => a.call("br_standard_view", "top") },
            { text: "Bottom (along +z)", run: () => a.call("br_standard_view", "bottom") },
          ],
        },
        null,
        { text: "Orthographic projection", checked: properties.ortho === true, run: () => a.call("br_projection", properties.ortho !== true) },
        { text: "Turntable orbit", checked: properties.turntable === true, run: () => a.call("br_turntable", properties.turntable !== true) },
        { text: "Cutaway", keywords: "section clip hide", checked: properties.cutaway === true, run: () => a.call("br_set_cutaway", properties.cutaway !== true) },
        { text: "Cut settings…", keywords: "section clip", run: () => a.showPanel("cut") },
        { text: "Show all parts", keywords: "unhide hidden visible", run: () => a.call("br_show_all_parts") },
        { text: "Measure distance", keywords: "measure distance ruler dimension", checked: properties.measuring === true, run: () => a.call("br_measure", properties.measuring !== true) },
        { text: "Frame statistics", checked: getFlag(FRAME_STATS, false), run: () => setFlag(FRAME_STATS, !getFlag(FRAME_STATS, false)) },
        null,
        {
          text: "Beams",
          items: [
            choice("Rays", properties.beamStyle, "rays", () => a.call("br_beam_style", "rays")),
            choice("Volumes", properties.beamStyle, "volumes", () => a.call("br_beam_style", "volumes")),
            choice("Hidden", properties.beamStyle, "off", () => a.call("br_beam_style", "off"), undefined, "hide beams"),
            null,
            { text: "Show disabled beams", keywords: "hidden off beams", checked: properties.showOff === true, run: () => a.call("br_show_off", properties.showOff !== true) },
            null,
            choice("Color by cone", properties.beamColor, "group", () => a.call("br_beam_color", "group")),
            choice("Color by clearance", properties.beamColor, "clearance", () => a.call("br_beam_color", "clearance")),
            choice("Color by TaLIS", properties.beamColor, "talis", () => a.call("br_beam_color", "talis")),
            choice("Color by rules-of-engagement tier", properties.beamColor, "roe", () => a.call("br_beam_color", "roe")),
            null,
            choice("1ω light: nominal footprint", properties.omega1Contour, "nominal", () => a.call("br_omega1_contour", "nominal")),
            choice("1ω light: TaLIS 10% contour", properties.omega1Contour, "talis_10pct", () => a.call("br_omega1_contour", "talis_10pct")),
            choice("1ω light: worst-case contour", properties.omega1Contour, "talis_worst", () => a.call("br_omega1_contour", "talis_worst")),
          ],
        },
        {
          text: "Color target by",
          items: [
            choice("Components", properties.colorBy, "component", () => a.call("br_set_color", "component")),
            choice("Absorbed laser", properties.colorBy, "laser", () => a.call("br_set_color", "laser"), undefined, "intensity irradiance deposition W/cm²"),
            choice("X-ray radiosity", properties.colorBy, "radiosity", () => a.call("br_set_color", "radiosity"), undefined, "emission flux"),
            choice("Incident x-ray flux", properties.colorBy, "incident", () => a.call("br_set_color", "incident"), undefined, "irradiance temperature Tr drive"),
            null,
            choice("1ω disposition", properties.colorBy, "omega1_disposition", () => a.call("br_set_color", "omega1_disposition")),
            choice("1ω clearance margin", properties.colorBy, "omega1_margin", () => a.call("br_set_color", "omega1_margin")),
            choice(
              "Absorbed laser, Briareus − VisRad",
              properties.colorBy,
              "visrad_residual",
              () => a.call("br_set_color", "visrad_residual"),
              properties.visradSource !== undefined && properties.visradSource !== "",
            ),
          ],
        },
      ],
    },
    {
      title: "Compute",
      items: [
        {
          text: "Drive",
          keywords: "x-ray flux radiation temperature Tr symmetry modes P2 view factors",
          shortcut: SHORTCUT_LABELS.drive,
          enabled: properties.driveBuilding !== true,
          run: () => {
            a.call("br_build");
            a.showResults("drive");
          },
        },
        { text: "Optimization…", keywords: "pointing symmetry P2 uniformity", run: () => a.showTask("optimize") },
        { text: "Clearance…", keywords: "envelope hardware keep-out interference collision", run: () => a.showTask("clearance") },
        { text: "Placement sweep…", run: () => a.showTask("sweep") },
        { text: "TaLIS…", enabled: nif, run: () => a.showTask("talis") },
        { text: "X-ray image from current view", keywords: "radiance render", run: () => a.call("br_xray_image") },
        null,
        {
          text: "Drive history",
          keywords: "time pulse radiation temperature Tr",
          enabled: properties.timeHasPulses === true && properties.timeRunning !== true,
          run: () => {
            a.call("br_time_run");
            a.showResults("time");
          },
        },
        { text: "Retune to reference drive…", enabled: properties.driveCurrent === true, run: () => a.showPanel("retune") },
        null,
        { text: "Cancel running analyses", run: () => a.call("br_cancel_all") },
      ],
    },
    {
      title: "Tools",
      items: [
        { text: "Coordinate transform…", run: () => a.showPanel("transform") },
        { text: "Frames", run: () => a.call("br_select", "frames") },
        null,
        { text: "Diagnostics", run: () => a.showResults("diagnostics") },
      ],
    },
    {
      title: "Help",
      items: [
        { text: "Help", shortcut: SHORTCUT_LABELS.help, run: () => a.help("start.layout") },
        { text: "Mouse and keys", run: () => a.help("start.keys") },
        { text: "Documentation", run: () => a.docs() },
      ],
    },
  ];
}
