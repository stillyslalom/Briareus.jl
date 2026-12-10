import type { MouseEvent } from "react";
import { useProperty, useSession } from "../session/session";
import { useOverlays, type MenuItem } from "../shell/overlays";
import { formatOffset, rangeBounds } from "./cut";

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
  ["talis_10pct", "1ω light: 10% contour of the TaLIS rules"],
  ["talis_worst", "1ω light: worst-case contour"],
] as const;

const COLOR_MODES = [
  ["component", "Components"],
  ["laser", "Absorbed laser"],
  ["radiosity", "X-ray radiosity"],
  ["incident", "Incident x-ray flux"],
  ["omega1_disposition", "1ω disposition"],
  ["omega1_margin", "1ω clearance margin"],
  ["visrad_residual", "Laser, Briareus − VisRad"],
] as const;

const labelOf = (pairs: readonly (readonly [string, string])[], key: string) => pairs.find(([k]) => k === key)?.[1] ?? key;

/**
 * The view bar at the top of the 3D view: fitting, the cutaway, how the beams are drawn,
 * and what colors the target. Each menu lists the presenter's choices and marks the
 * current one. `colorShown` is the color mode drawn on the target, and the color
 * button label uses it. It differs from the chosen mode when a drive field is chosen and
 * no drive is computed.
 * `onPicture` saves the view as an image.
 */
export function Hud({ colorShown, onPicture }: { colorShown: string; onPicture: () => void }) {
  const { client } = useSession();
  const overlays = useOverlays();
  const selKind = useProperty("selKind") ?? "";
  const cutaway = useProperty("cutaway") ?? false;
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

  // The views along a direction: the selected beam from its port, and each diagnostic
  // that has a line of sight. The presenter lists those diagnostics as "id<TAB>name".
  const lookMenu = async (button: HTMLButtonElement) => {
    const box = button.getBoundingClientRect();
    const sights = ((await client.call("br_diagnostic_sights")) as string[] | null) ?? [];
    const items: MenuItem[] = [
      { text: "The selected beam, from its port", enabled: ["group", "quad", "beam"].includes(selKind), run: () => void client.call("br_look_along_beam") },
      null,
      ...sights.map((sight): MenuItem => {
        const [id, name] = sight.split("\t");
        return { text: name ?? id, run: () => void client.call("br_look_from_diagnostic", id) };
      }),
      null,
      {
        text: "A port at θ, φ…",
        run: () =>
          overlays.askText({
            title: "Look from a port",
            label: "Polar angle θ and azimuth φ (degrees), separated by a comma",
            placeholder: "90, 78.75",
            accept: (text) => void client.call("br_look_from_port", ...rangeBounds(text)),
          }),
      },
      null,
      { text: "Clear the diagnostic overlay", run: () => void client.call("br_clear_sight") },
    ];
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
      { text: cutSelected === "" ? "Section plane through the selected part" : `Section plane through ${cutSelected}`, enabled: cutSelected !== "", run: () => void client.call("br_cut_through_selected") },
      null,
      ...(sector
        ? [
            ...(["x", "y", "z"] as const).map((axis): MenuItem => ({ text: `Sector about the ${axis} axis`, checked: cutAxis === axis, run: () => void client.call("br_cut_axis", axis) })),
            {
              text: cutLo === "" && cutHi === "" ? "Sector range along the axis…" : `Sector range along the axis (${cutLo === "" ? "−∞" : cutLo} to ${cutHi === "" ? "∞" : cutHi} mm)…`,
              run: () =>
                overlays.askText({
                  title: "Sector range along the axis",
                  label: "Lower and upper bound (mm), separated by a comma; leave a bound empty for no limit",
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
                  label: "Distance along the normal from the plane's point (mm)",
                  value: formatOffset(cutOffset),
                  accept: (text) => Number.isFinite(Number(text)) && text.trim() !== "" && void client.call("br_cut_offset", Number(text)),
                }),
            },
            {
              text: `Plane normal (${cutNormal})…`,
              run: () =>
                overlays.askText({
                  title: "Plane normal",
                  label: "The side that the cut removes, as a vector x, y, z",
                  value: cutNormal,
                  accept: (text) => void client.call("br_cut_normal", text),
                }),
            },
            { text: "Keep the other side", run: () => void client.call("br_cut_plane", "flip") },
          ]),
      null,
      ...cutChoices.map((name, k): MenuItem => {
        const cut = cutSet.includes(name);
        return { text: `Cut ${cutLabels[k] ?? name}`, checked: cut, run: () => void client.call("br_cut_component", name, !cut) };
      }),
      null,
      { text: "Cut settings…", run: () => void client.call("br_open_cut_settings") },
    ];
  };

  const beamMenu = (): MenuItem[] => [
    ...BEAM_STYLES.map(([style, text]): MenuItem => ({ text, checked: beamStyle === style, run: () => void client.call("br_beam_style", style) })),
    null,
    { text: "Draw the beams that are off", checked: showOff, run: () => void client.call("br_show_off", !showOff) },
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
      ? [null, { text: "Draw curved-safe hardware as clear", checked: hideCurved, run: () => void client.call("br_tl_hide_curved", !hideCurved) }]
      : []),
  ];

  return (
    <div className="hud">
      <button title="Fit the whole target" onClick={() => void client.call("br_fit_all")}>
        Fit
      </button>
      <button title="Fit the selection (or double-click it)" onClick={() => void client.call("br_fit_selection")}>
        Fit selection
      </button>
      <button title="Look along the selected beam or along a diagnostic's line of sight" onClick={(event) => void lookMenu(event.currentTarget)}>
        Look from ▾
      </button>
      <span className="hud-separator" />
      <button className={cutaway ? "pressed" : undefined} title="Cut the target open to see inside" aria-pressed={cutaway} onClick={() => void client.call("br_set_cutaway", !cutaway)}>
        Cutaway
      </button>
      <button className="hud-more" title="Cutaway options" aria-label="Cutaway options" onClick={(event) => below(event, cutMenu())}>
        ▾
      </button>
      <span className="hud-separator" />
      <button title="Draw the beams as rays, as volumes, or not at all" onClick={(event) => below(event, beamMenu())}>
        Beams: {labelOf(BEAM_STYLES, beamStyle)} ▾
      </button>
      <button
        title={colorShown === colorBy ? "Color by component, by a drive field, or by the 1ω check" : `${labelOf(COLOR_MODES, colorBy)} is drawn after the drive is computed`}
        onClick={(event) => below(event, colorMenu())}
      >
        Color: {labelOf(COLOR_MODES, colorShown)} ▾
      </button>
      <span className="hud-separator" />
      <button title="Save the 3D view as a PNG image" onClick={onPicture}>
        Picture
      </button>
    </div>
  );
}
