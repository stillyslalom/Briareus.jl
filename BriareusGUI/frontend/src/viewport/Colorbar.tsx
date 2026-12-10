import type { MouseEvent } from "react";
import { useSession } from "../session/session";
import { useOverlays, type MenuItem } from "../shell/overlays";
import { colormapGradient, limitText } from "./colormaps";
import { rangeBounds } from "./cut";
import type { ColorScale } from "./scene";

/**
 * The color scale of the 3D view: the colormap, the server's texts at its low end, middle,
 * and high end, and the label. An adjustable scale has a menu that locks the range, sets
 * it from typed limits, returns to the range of the drawn values, and switches between a
 * linear and a logarithmic scale.
 */
export function Colorbar({ scale }: { scale: ColorScale }) {
  const { client } = useSession();
  const overlays = useOverlays();
  const [low, high] = scale.limits;

  const openMenu = (event: MouseEvent<HTMLButtonElement>) => {
    const box = event.currentTarget.getBoundingClientRect();
    const items: MenuItem[] = [
      { text: "Fit the range to the drawn values", checked: !scale.locked, run: () => void client.call("br_color_limits", "", "") },
      { text: "Lock the current range", checked: scale.locked, run: () => void client.call("br_color_limits", limitText(low), limitText(high)) },
      {
        text: "Set the range…",
        run: () =>
          overlays.askText({
            title: "Color scale range",
            label: "Minimum and maximum, separated by a comma",
            value: `${limitText(low)}, ${limitText(high)}`,
            accept: (text) => void client.call("br_color_limits", ...rangeBounds(text)),
          }),
      },
      null,
      { text: "Logarithmic color scale", checked: scale.log, run: () => void client.call("br_color_log", !scale.log) },
    ];
    // The scale sits at the bottom of the view, so the menu opens above the button: its
    // height is estimated from its rows.
    const height = items.reduce((sum, item) => sum + (item === null ? 11 : 24), 12);
    overlays.openMenu(box.left, box.top - height - 2, items);
  };

  const notes = [scale.locked ? "locked range" : "", scale.log ? "log scale" : ""].filter((note) => note !== "");
  return (
    <div className="colorbar">
      <div className="colorbar-scale">
        <div className="colorbar-ramp" style={{ background: colormapGradient(scale.colormap) }} />
        <div className="colorbar-texts">
          {[...scale.texts].reverse().map((text, k) => (
            <span key={k}>{text}</span>
          ))}
        </div>
      </div>
      <div className="colorbar-label">{scale.label}</div>
      {scale.adjustable && (
        <button className="colorbar-menu" title="Lock the color scale range, or switch to a logarithmic scale" onClick={openMenu}>
          {notes.length === 0 ? "Scale ▾" : `Scale: ${notes.join(", ")} ▾`}
        </button>
      )}
    </div>
  );
}
