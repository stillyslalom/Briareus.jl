import { useLayoutEffect, useRef, useState, type MouseEvent, type ReactNode } from "react";
import { useProperty, useSession } from "../session/session";
import { useOverlays, type MenuItem } from "../shell/overlays";
import { groupSights, type Sight } from "../shell/palette";
import { cutComponentItems, formatOffset, rangeBounds } from "./cut";
import { namedPortItems, parsePorts, portListPrompt } from "./ports";

const BEAM_STYLES = [
  ["rays", "Rays"],
  ["volumes", "Volumes"],
  ["off", "Hidden"],
] as const;

// How far before the aim point a beam is drawn (mm). 0 is the presenter's default length,
// and the longest choice reaches the wall of a 5 m chamber.
const BEAM_LENGTHS = [
  [0, "Length: twice the target"],
  [50, "Length: 50 mm"],
  [200, "Length: 200 mm"],
  [5000, "Length: chamber radius (5 m)"],
] as const;

const BEAM_COLORINGS = [
  ["group", "Color by cone"],
  ["clearance", "Color by clearance"],
  ["talis", "Color by TaLIS"],
  ["roe", "Color by rules-of-engagement tier"],
] as const;

const OMEGA1_CONTOURS = [
  ["nominal", "1ω light: nominal footprint"],
  ["talis_10pct", "1ω light: TaLIS 10% contour"],
  ["talis_worst", "1ω light: worst-case contour"],
] as const;

const COLOR_MODES = [
  ["component", "Components"],
  ["laser", "Absorbed laser"],
  ["radiosity", "X-ray radiosity"],
  ["incident", "Incident x-ray flux"],
  ["omega1_disposition", "1ω disposition"],
  ["omega1_margin", "1ω clearance margin"],
  ["visrad_residual", "Absorbed laser, Briareus − VisRad"],
] as const;

const labelOf = (pairs: readonly (readonly [string, string])[], key: string) => pairs.find(([k]) => k === key)?.[1] ?? key;

/**
 * Draw the view bar at the top of the 3D view, with tools for fitting, cutaway, beam
 * drawing, and target color. Each menu has the presenter's choices, with the current one
 * checked. `onPicture` saves the view as an image. The bar is kept left of the view cube,
 * and tools that do not fit there are moved to an overflow menu.
 *
 * `colorShown` is the color mode drawn on the target, and the color button's label uses
 * it. It differs from the chosen mode when a drive field is chosen and no drive is
 * computed.
 */
export function Hud({ colorShown, onPicture }: { colorShown: string; onPicture: () => void }) {
  const { client } = useSession();
  const overlays = useOverlays();
  const selKind = useProperty("selKind") ?? "";
  const cutaway = useProperty("cutaway") ?? false;
  const measuring = useProperty("measuring") ?? false;
  const cutKind = useProperty("cutKind") ?? "sector";
  const cutWidth = useProperty("cutWidth") ?? 90;
  const cutAxis = useProperty("cutAxis") ?? "z";
  const cutAzimuth = useProperty("cutAzimuth") ?? 0;
  const cutNormal = useProperty("cutNormal") ?? "";
  const hideCurved = useProperty("tlHideCurved") ?? false;
  const cutOffset = useProperty("cutOffset") ?? 0;
  const cutLo = useProperty("cutLo") ?? "";
  const cutHi = useProperty("cutHi") ?? "";
  const cutSelected = useProperty("cutSelected") ?? "";
  const cutChoices = useProperty("cutChoices") ?? [];
  const cutLabels = useProperty("cutLabels") ?? [];
  const cutSet = useProperty("cutSet") ?? [];
  const beamStyle = useProperty("beamStyle") ?? "rays";
  const showOff = useProperty("showOff") ?? true;
  const beamLength = useProperty("beamLength") ?? "";
  const beamColor = useProperty("beamColor") ?? "group";
  const omega1Contour = useProperty("omega1Contour") ?? "nominal";
  const colorBy = useProperty("colorBy") ?? "component";

  const below = (event: MouseEvent<HTMLButtonElement>, items: MenuItem[]) => {
    const box = event.currentTarget.getBoundingClientRect();
    overlays.openMenu(box.left, box.bottom + 2, items);
  };

  // The views along a direction: the selected beam from its port, each diagnostic that has
  // a line of sight, and the facility's named ports. The presenter lists those diagnostics
  // as "id<TAB>name<TAB>group", and the lines with a group form a submenu. A port name
  // goes to the presenter as the first bound with an empty second one, and the presenter
  // looks the name up.
  const lookItems = async (): Promise<MenuItem[]> => {
    const [sights, ports] = await Promise.all([client.call("br_diagnostic_sights"), client.call("br_port_list", "diagnostic")]);
    const lookFrom = (name: string) => void client.call("br_look_from_port", name, "");
    const portList = parsePorts(ports);
    const { plain, groups } = groupSights((sights as string[] | null) ?? []);
    const sightItem = (sight: Sight): MenuItem => ({ text: sight.name, run: () => void client.call("br_look_from_diagnostic", sight.id) });
    return [
      { text: "Selected beam from its port", enabled: ["group", "quad", "beam"].includes(selKind), run: () => void client.call("br_look_along_beam") },
      null,
      ...plain.map(sightItem),
      ...groups.map(([group, lines]): MenuItem => ({ text: `${group} diagnostics`, items: lines.map(sightItem) })),
      null,
      ...namedPortItems(portList, lookFrom, () => overlays.search(portListPrompt(portList, "Look from a port", lookFrom))),
      null,
      {
        text: "Port by name or θ, φ…",
        run: () =>
          overlays.askText({
            title: "Look from a port",
            label: "Port name, or polar angle θ and azimuth φ in degrees separated by a comma",
            placeholder: "P90-78 or 90, 78.75",
            accept: (text) => void client.call("br_look_from_port", ...rangeBounds(text)),
          }),
      },
      null,
      { text: "Clear diagnostic overlay", run: () => void client.call("br_clear_sight") },
    ];
  };
  const lookMenu = async (button: HTMLButtonElement) => {
    const box = button.getBoundingClientRect();
    const items = await lookItems();
    overlays.openMenu(box.left, box.bottom + 2, items);
  };

  const cutMenu = (): MenuItem[] => {
    const sector = cutKind === "sector";
    const width = (text: string, w: number): MenuItem => ({ text, checked: sector && cutWidth === w, run: () => void client.call("br_cut_width", w) });
    const facing = (text: string, a: number): MenuItem => ({ text, checked: sector && cutAxis === "z" && cutAzimuth === a, run: () => void client.call("br_cut_azimuth", a) });
    const plane = (axis: "x" | "y" | "z", normal: string): MenuItem => ({
      text: `Section plane ${axis} (removes +${axis})`,
      checked: !sector && cutNormal === normal,
      run: () => void client.call("br_cut_plane", axis),
    });
    return [
      width("Quadrant (90°)", 90),
      width("Half (180°)", 180),
      width("Three quarters (270°)", 270),
      null,
      { text: "Facing the current view", run: () => void client.call("br_cut_toward_view") },
      facing("Facing −x −y", 225),
      facing("Facing −y", 270),
      facing("Facing +x", 0),
      null,
      plane("x", "1, 0, 0"),
      plane("y", "0, 1, 0"),
      plane("z", "0, 0, 1"),
      { text: "Section plane facing the view", run: () => void client.call("br_cut_plane", "view") },
      { text: cutSelected === "" ? "Section plane through the selected component" : `Section plane through ${cutSelected}`, enabled: cutSelected !== "", run: () => void client.call("br_cut_through_selected") },
      null,
      ...(sector
        ? [
            ...(["x", "y", "z"] as const).map((axis): MenuItem => ({ text: `Sector around ${axis} axis`, checked: cutAxis === axis, run: () => void client.call("br_cut_axis", axis) })),
            {
              text: cutLo === "" && cutHi === "" ? "Sector range along axis…" : `Sector range along axis (${cutLo === "" ? "−∞" : cutLo} to ${cutHi === "" ? "∞" : cutHi} mm)…`,
              run: () =>
                overlays.askText({
                  title: "Sector range along axis",
                  label: "Lower and upper bounds in mm, separated by a comma (leave either blank for unbounded)",
                  value: cutLo === "" && cutHi === "" ? "" : `${cutLo}, ${cutHi}`,
                  placeholder: "-1, 1",
                  accept: (text) => void client.call("br_cut_range", ...rangeBounds(text)),
                }),
            },
          ]
        : [
            {
              text: `Plane offset (${formatOffset(cutOffset)} mm)…`,
              run: () =>
                overlays.askText({
                  title: "Plane offset",
                  label: "Distance along the normal from the plane origin (mm)",
                  value: formatOffset(cutOffset),
                  accept: (text) => Number.isFinite(Number(text)) && text.trim() !== "" && void client.call("br_cut_offset", Number(text)),
                }),
            },
            {
              text: `Plane normal (${cutNormal})…`,
              run: () =>
                overlays.askText({
                  title: "Plane normal",
                  label: "Removed-side normal vector (x, y, z)",
                  value: cutNormal,
                  accept: (text) => void client.call("br_cut_normal", text),
                }),
            },
            { text: "Flip cut side", run: () => void client.call("br_cut_plane", "flip") },
          ]),
      null,
      // One line per component would make the menu as long as the parts list, so the components are in a submenu.
      { text: "Cut components", enabled: cutChoices.length > 0, items: cutComponentItems(cutChoices, cutLabels, cutSet, (name, on) => void client.call("br_cut_component", name, on)) },
      { text: "Cut settings…", run: () => void client.call("br_open_cut_settings") },
    ];
  };

  const beamMenu = (): MenuItem[] => [
    ...BEAM_STYLES.map(([style, text]): MenuItem => ({ text, checked: beamStyle === style, run: () => void client.call("br_beam_style", style) })),
    null,
    { text: "Show disabled beams", checked: showOff, run: () => void client.call("br_show_off", !showOff) },
    null,
    ...BEAM_LENGTHS.map(([length, text]): MenuItem => ({ text, checked: Number(beamLength === "" ? 0 : beamLength) === length, run: () => void client.call("br_beam_length", length === 0 ? "" : String(length)) })),
    null,
    ...BEAM_COLORINGS.map(([mode, text]): MenuItem => ({ text, checked: beamColor === mode, run: () => void client.call("br_beam_color", mode) })),
    null,
    ...OMEGA1_CONTOURS.map(([mode, text]): MenuItem => ({ text, checked: omega1Contour === mode, run: () => void client.call("br_omega1_contour", mode) })),
  ];

  // The 1ω disposition has one filter: curved hardware that the rules count as safe is
  // drawn as clear.
  const colorMenu = (): MenuItem[] => [
    ...COLOR_MODES.map(([mode, text]): MenuItem => ({ text, checked: colorBy === mode, run: () => void client.call("br_set_color", mode) })),
    ...(colorBy === "omega1_disposition" || colorBy === "omega1_margin"
      ? [null, { text: "Show curved-safe hardware as clear", checked: hideCurved, run: () => void client.call("br_tl_hide_curved", !hideCurved) }]
      : []),
  ];

  const beamsText = `Beams: ${labelOf(BEAM_STYLES, beamStyle)}`;
  const colorText = `Color: ${labelOf(COLOR_MODES, colorShown)}`;
  const colorTip = colorShown === colorBy ? "Color by component, drive field, or 1ω check" : `${labelOf(COLOR_MODES, colorBy)} is drawn after the drive is computed`;
  // The tools are listed in bar order. Tools with equal `section` values are grouped
  // between separators, and `overflow` returns a tool's entries in the overflow menu.
  const tools: { key: string; section: number; buttons: ReactNode; overflow: () => MenuItem[] | Promise<MenuItem[]> }[] = [
    {
      key: "fit",
      section: 0,
      buttons: (
        <button title="Fit the whole target" onClick={() => void client.call("br_fit_all")}>
          Fit
        </button>
      ),
      overflow: () => [{ text: "Fit", run: () => void client.call("br_fit_all") }],
    },
    {
      key: "fitSelection",
      section: 0,
      buttons: (
        <button title="Fit the selection (or double-click it)" onClick={() => void client.call("br_fit_selection")}>
          Fit selection
        </button>
      ),
      overflow: () => [{ text: "Fit selection", run: () => void client.call("br_fit_selection") }],
    },
    {
      key: "look",
      section: 0,
      buttons: (
        <button title="Look along the selected beam, a diagnostic's line of sight, or a port axis" onClick={(event) => void lookMenu(event.currentTarget)}>
          Look from ▾
        </button>
      ),
      overflow: async () => [{ text: "Look from", items: await lookItems() }],
    },
    {
      key: "measure",
      section: 0,
      buttons: (
        <button className={measuring ? "pressed" : undefined} title={MEASURE_TIP} aria-pressed={measuring} onClick={() => void client.call("br_measure", !measuring)}>
          Measure
        </button>
      ),
      overflow: () => [{ text: "Measure distance", checked: measuring, run: () => void client.call("br_measure", !measuring) }],
    },
    {
      key: "cutaway",
      section: 1,
      buttons: (
        <>
          <button className={cutaway ? "pressed" : undefined} title="Cut the target open to see inside" aria-pressed={cutaway} onClick={() => void client.call("br_set_cutaway", !cutaway)}>
            Cutaway
          </button>
          <button className="hud-more" title="Cutaway options" aria-label="Cutaway options" onClick={(event) => below(event, cutMenu())}>
            ▾
          </button>
        </>
      ),
      overflow: () => [
        { text: "Cutaway", checked: cutaway, run: () => void client.call("br_set_cutaway", !cutaway) },
        { text: "Cutaway options", items: cutMenu() },
      ],
    },
    {
      key: "beams",
      section: 2,
      buttons: (
        <button title="Draw the beams as rays or volumes, or hide them" onClick={(event) => below(event, beamMenu())}>
          {beamsText} ▾
        </button>
      ),
      overflow: () => [{ text: beamsText, items: beamMenu() }],
    },
    {
      key: "color",
      section: 2,
      buttons: (
        <button title={colorTip} onClick={(event) => below(event, colorMenu())}>
          {colorText} ▾
        </button>
      ),
      overflow: () => [{ text: colorText, items: colorMenu() }],
    },
    {
      key: "picture",
      section: 3,
      buttons: (
        <button title="Save the 3D view as a PNG image" onClick={onPicture}>
          Save image
        </button>
      ),
      overflow: () => [{ text: "Save image", run: onPicture }],
    },
  ];

  // The bar is limited to the space left of the view cube. Tool widths are measured on a
  // hidden copy of the bar, and tools that do not fit are moved to the overflow menu.
  const lane = useRef<HTMLDivElement>(null);
  const measure = useRef<HTMLDivElement>(null);
  const [shown, setShown] = useState<readonly boolean[]>(() => tools.map(() => true));
  useLayoutEffect(() => {
    const laneBox = lane.current;
    const measureBox = measure.current;
    if (laneBox === null || measureBox === null) return;
    const fit = () => {
      const widths = Array.from(measureBox.querySelectorAll<HTMLElement>("[data-tool]"), (element) => element.offsetWidth);
      const more = measureBox.querySelector<HTMLElement>("[data-more]")?.offsetWidth ?? 0;
      const next = toolsThatFit(widths, TOOL_DROP_ORDER, laneBox.clientWidth - HUD_CHROME, more, HUD_GAP);
      setShown((current) => (current.length === next.length && current.every((on, k) => on === next[k]) ? current : next));
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(laneBox);
    observer.observe(measureBox);
    return () => observer.disconnect();
  }, []);

  const hidden = tools.filter((_, k) => shown[k] === false);
  const openOverflow = async (button: HTMLButtonElement) => {
    const box = button.getBoundingClientRect();
    const items: MenuItem[] = [];
    let section = -1;
    for (const tool of hidden) {
      if (section !== -1 && tool.section !== section) items.push(null);
      section = tool.section;
      items.push(...(await tool.overflow()));
    }
    overlays.openMenu(box.left, box.bottom + 2, items);
  };
  // Place a separator before each shown tool that starts a new section.
  const row = (keep: (k: number) => boolean) => {
    let section = -1;
    return tools.map((tool, k) => {
      if (!keep(k)) return null;
      const separator = section !== -1 && tool.section !== section;
      section = tool.section;
      return (
        <span key={tool.key} className="hud-tool" data-tool={tool.key}>
          {separator && <span className="hud-separator" />}
          {tool.buttons}
        </span>
      );
    });
  };

  return (
    <div className="hud-lane" ref={lane}>
      <div className="hud">
        {row((k) => shown[k] !== false)}
        {hidden.length > 0 && (
          <button className="hud-overflow" title="More view tools" aria-label="More view tools" onClick={(event) => void openOverflow(event.currentTarget)}>
            ⋯
          </button>
        )}
      </div>
      <div className="hud hud-measure" ref={measure} aria-hidden inert>
        {row(() => true)}
        <button className="hud-overflow" data-more>
          ⋯
        </button>
      </div>
    </div>
  );
}

// Tools are moved to the overflow menu in this order as the bar narrows. Picture is moved
// first, then Fit selection, Look from, Measure, Fit, Cutaway, Beams, and Color.
const TOOL_DROP_ORDER = [7, 1, 2, 3, 0, 4, 5, 6];
const MEASURE_TIP = "Measure the distance between two clicked points; hold Ctrl to place a point without snapping";
// HUD_CHROME is the bar padding plus border width, and HUD_GAP is the gap between bar
// items, both in pixels.
const HUD_CHROME = 8;
const HUD_GAP = 2;

/**
 * Return which tools stay on a bar `available` pixels wide. `widths` has the tool widths
 * in bar order, and `drop` has the tool indices in the order that tools are moved to the
 * overflow menu. The overflow button is `more` pixels wide, and neighboring items are
 * `gap` pixels apart.
 */
export function toolsThatFit(widths: readonly number[], drop: readonly number[], available: number, more: number, gap: number): boolean[] {
  const shown = widths.map(() => true);
  const width = () => {
    const items = widths.filter((_, k) => shown[k]);
    const overflow = shown.some((on) => !on);
    const count = items.length + (overflow ? 1 : 0);
    return items.reduce((sum, w) => sum + w, 0) + (overflow ? more : 0) + Math.max(0, count - 1) * gap;
  };
  for (const k of drop) {
    if (width() <= available) break;
    shown[k] = false;
  }
  return shown;
}
