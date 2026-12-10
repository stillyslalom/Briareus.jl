// SVG panes for the three engineering drawings: the 1ω beamlet slice, the keep-out map,
// and the chamber port map. The presenter publishes each drawing as a property, so these
// panes update on every change without a plot request. Colors are set as SVG attributes
// instead of CSS rules, so a saved file renders without a style sheet.

import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { useProperty, useSession } from "../session/session";
import type { PlotView } from "./catalog";
import { CORRIDOR_COLORS, corridorLayout, parseDrawing, portLayout, sliceLayout, tierColor, type CorridorDrawing, type OutageRow, type PortDrawing, type SliceDrawing } from "./drawings";
import { DRAWING_INK, svgOfElement } from "./exports";
import type { PlotActions, PlotStatus } from "./PlotChrome";

export interface PlotBodyProps {
  view: PlotView;
  setView: (view: PlotView) => void;
  actions: RefObject<PlotActions>;
  report: (status: PlotStatus) => void;
  /** The message shown while the plot has no content. */
  empty: string;
}

/** Track an element's size in pixels across resizes. */
export function useSize<T extends HTMLElement>(): [RefObject<T | null>, { width: number; height: number }] {
  const ref = useRef<T | null>(null);
  const [size, setSize] = useState({ width: 0, height: 0 });
  useLayoutEffect(() => {
    const element = ref.current;
    if (element === null) return;
    // The drawing size excludes the element's padding.
    const measure = () => {
      const style = getComputedStyle(element);
      const width = element.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      const height = element.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
      setSize((before) => (before.width === width && before.height === height ? before : { width, height }));
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  return [ref, size];
}

/** Return the view state with the visibility of one drawing part toggled. */
export function toggleHidden(view: PlotView, name: string): PlotView {
  const hidden = view.hidden ?? [];
  return { ...view, hidden: hidden.includes(name) ? hidden.filter((other) => other !== name) : [...hidden, name] };
}

// Report the title and the out-of-date flag to the plot bar whenever either changes.
export function useReport(report: (status: PlotStatus) => void, title: string, stale: boolean): void {
  useEffect(() => report({ title, stale }), [report, title, stale]);
}

function Frame({ children, empty, shown }: { children: ReactNode; empty: string; shown: boolean }) {
  return shown ? <>{children}</> : <p className="plot-empty">{empty}</p>;
}

const hairline = { fill: "none", stroke: DRAWING_INK, strokeWidth: 0.5 } as const;

export function SlicePlot({ view, setView, actions, report, empty }: PlotBodyProps) {
  const drawing = parseDrawing<SliceDrawing>(useProperty("tlSlice"));
  const [box, size] = useSize<HTMLDivElement>();
  const svg = useRef<SVGSVGElement | null>(null);
  const hidden = view.hidden ?? [];
  useReport(report, drawing?.caption ?? "", false);
  useLayoutEffect(() => {
    actions.current = {
      svg: () => (svg.current === null ? null : svgOfElement(svg.current)),
      exported: () => (drawing === null ? null : { name: "slice" }),
      viewItems: () => [
        { text: "10% contour", checked: !hidden.includes("nominal"), run: () => setView(toggleHidden(view, "nominal")) },
        { text: "Worst-case footprint", checked: !hidden.includes("worst"), run: () => setView(toggleHidden(view, "worst")) },
      ],
    };
  });
  const side = Math.floor(Math.min(size.width, size.height));
  const layout = drawing !== null && side >= 20 ? sliceLayout(drawing, side) : null;
  return (
    <div className="plot-drawing" ref={box}>
      <Frame shown={drawing !== null} empty={empty}>
        {layout !== null && (
          <svg ref={svg} width={side} height={side} viewBox={`0 0 ${side} ${side}`}>
            <clipPath id="slice-region">
              <rect width={side} height={side} />
            </clipPath>
            <g clipPath="url(#slice-region)">
              {!hidden.includes("worst") && <rect {...layout.worst} fill="#D55E00" fillOpacity={0.12} stroke="#D55E00" strokeWidth={1} strokeDasharray="6 4" />}
              {!hidden.includes("nominal") && <rect {...layout.nominal} fill="none" stroke="#D55E00" strokeWidth={2} />}
              <path d={layout.hardware} fill="none" stroke={DRAWING_INK} strokeWidth={1.5} />
              <line {...layout.caliper} stroke="#0072B2" strokeWidth={1.5} />
              <circle cx={layout.caliper.x1} cy={layout.caliper.y1} r={3} fill="#0072B2" />
              <circle cx={layout.caliper.x2} cy={layout.caliper.y2} r={3} fill="#0072B2" />
              <text x={layout.distance.x} y={layout.distance.y} fill="#0072B2" fontSize={12}>
                {layout.distance.text}
              </text>
            </g>
            <line x1={layout.bar.x1} y1={layout.bar.y} x2={layout.bar.x2} y2={layout.bar.y} stroke={DRAWING_INK} strokeWidth={2} />
            <text x={layout.bar.label.x} y={layout.bar.label.y} fill={DRAWING_INK} fontSize={12}>
              {layout.bar.label.text}
            </text>
            <rect x={0.5} y={0.5} width={side - 1} height={side - 1} {...hairline} />
          </svg>
        )}
      </Frame>
    </div>
  );
}

export function CorridorPlot({ actions, report, empty }: PlotBodyProps) {
  const session = useSession();
  const drawing = parseDrawing<CorridorDrawing>(useProperty("cmMap"));
  const text = useProperty("cmText") ?? "";
  const stale = useProperty("cmStale") ?? false;
  const shadows = useProperty("cmShadows") ?? false;
  const surface = useProperty("cmSurface") ?? "";
  const [box, size] = useSize<HTMLDivElement>();
  const svg = useRef<SVGSVGElement | null>(null);
  useReport(report, text, stale);
  useLayoutEffect(() => {
    actions.current = {
      svg: () => (svg.current === null ? null : svgOfElement(svg.current)),
      exported: () => (drawing === null ? null : { name: "corridor" }),
      viewItems: () => [
        { text: "On a sphere", checked: surface === "sphere", run: () => void session.client.call("br_cm_surface", "sphere") },
        { text: "On a plane", checked: surface === "plane", run: () => void session.client.call("br_cm_surface", "plane") },
        null,
        { text: "Shadows of the hardware", checked: shadows, run: () => void session.client.call("br_cm_shadows", !shadows) },
      ],
    };
  });
  const layout = drawing !== null ? corridorLayout(drawing, size.width, size.height) : null;
  return (
    <div className="plot-column">
      <div className="plot-drawing" ref={box}>
        <Frame shown={drawing !== null} empty={empty}>
          {layout !== null && layout.width >= 20 && (
            <svg ref={svg} width={layout.width} height={layout.height} viewBox={`0 0 ${layout.width} ${layout.height}`}>
              {layout.classes.map((path, k) => path !== "" && <path key={k} d={path} fill={CORRIDOR_COLORS[k]} stroke={CORRIDOR_COLORS[k]} strokeWidth={0.5} />)}
              <g opacity={0.5}>
                {layout.rings.map((ring, k) => (
                  <circle key={k} {...ring} {...hairline} />
                ))}
                {layout.spokes.map(([x1, y1, x2, y2], k) => (
                  <line key={k} x1={x1} y1={y1} x2={x2} y2={y2} {...hairline} />
                ))}
              </g>
              {layout.frame !== null && <rect {...layout.frame} {...hairline} />}
              {layout.notes.map((note) => (
                <text key={note.text} x={note.x} y={note.y} fill={DRAWING_INK} fontSize={11}>
                  {note.text}
                </text>
              ))}
            </svg>
          )}
        </Frame>
      </div>
      {drawing !== null && (
        <div className="plot-legend">
          {drawing.legend.map((entry) => (
            <span key={entry.class}>
              <i style={{ background: CORRIDOR_COLORS[entry.class - 1] }} />
              {entry.label}
            </span>
          ))}
        </div>
      )}
    </div>
  );
}

export function PortMapPlot({ actions, report, empty }: PlotBodyProps) {
  const session = useSession();
  const ports = parseDrawing<PortDrawing>(useProperty("roePorts"));
  const marks = ports?.marks ?? null;
  const text = useProperty("roeText") ?? "";
  const outage = useProperty("roeOutageText") ?? "";
  const scores = parseDrawing<OutageRow[]>(useProperty("roeOutageRows")) ?? [];
  const [box, size] = useSize<HTMLDivElement>();
  const svg = useRef<SVGSVGElement | null>(null);
  const [hover, setHover] = useState("");
  // The scan summary has several lines, so it is shown above the map, not in the title.
  const stale = text.endsWith("(out of date)");
  useReport(report, "", stale);
  useLayoutEffect(() => {
    actions.current = {
      svg: () => (svg.current === null ? null : svgOfElement(svg.current)),
      exported: () => (marks === null ? null : { name: "roe_ports" }),
      viewItems: () => [{ text: "Clear the hypothetical outage", enabled: outage !== "", run: () => void session.client.call("br_roe_clear") }],
    };
  });
  const layout = marks !== null ? portLayout(marks, size.width, size.height) : null;
  return (
    <div className="plot-column port-map">
      {marks !== null && text !== "" && <div className="plot-summary">{stale ? text.slice(0, -" (out of date)".length) : text}</div>}
      <div className="plot-drawing" ref={box}>
        <Frame shown={marks !== null} empty={empty}>
          {layout !== null && layout.width >= 100 && (
            <svg ref={svg} width={layout.width} height={layout.height} viewBox={`0 0 ${layout.width} ${layout.height}`} onPointerLeave={() => setHover("")}>
              <g opacity={0.5}>
                {layout.rings.map((ring, k) => (
                  <circle key={k} {...ring} {...hairline} />
                ))}
              </g>
              {layout.notes.map((note) => (
                <text key={note.text} x={note.x} y={note.y} fill={DRAWING_INK} fontSize={11} textAnchor="middle">
                  {note.text}
                </text>
              ))}
              {layout.spots.map((spot) => (
                <g
                  key={spot.mark.name}
                  className="port-mark"
                  onPointerEnter={() => setHover(spot.mark.text)}
                  onClick={() => void session.client.call("br_roe_pick", spot.mark.name)}
                >
                  {/* A transparent hit target twice the mark radius, so small marks are easy to click. */}
                  <circle cx={spot.x} cy={spot.y} r={2 * layout.r} fill="#ffffff" fillOpacity={0} />
                  <circle cx={spot.x} cy={spot.y} r={layout.r} fill={spot.fill} stroke={spot.mark.picked ? DRAWING_INK : "#000000"} strokeWidth={spot.mark.picked ? 3 : 0.5} />
                  {spot.inner !== null && <circle cx={spot.x} cy={spot.y} r={0.55 * layout.r} fill={spot.inner} />}
                  {spot.mark.badge !== "" && (
                    <text x={spot.x + 0.7 * layout.r} y={spot.y - 0.7 * layout.r} fontSize={8} fontWeight="bold" fill={DRAWING_INK} stroke="#ffffff" strokeWidth={2.5} paintOrder="stroke">
                      {spot.mark.badge}
                    </text>
                  )}
                </g>
              ))}
            </svg>
          )}
        </Frame>
      </div>
      {ports !== null && (
        <div className="plot-legend port-legend">
          {ports.legend.tiers.map((entry) => (
            <span key={entry.tier}>
              <i className="tier-swatch" style={{ background: tierColor(entry.tier) }} />
              {entry.label}
            </span>
          ))}
          {ports.legend.notes.map((note) => (
            <span key={note} className="legend-note">
              {note}
            </span>
          ))}
        </div>
      )}
      {marks !== null && <div className="plot-note">{hover !== "" ? hover : outage !== "" ? outage : "Click a disk to add it to the hypothetical outage, and click it again to remove it."}</div>}
      {marks !== null && scores.length > 0 && (
        <div className="outage-scores" title="Picked-unit scores for each criterion; the outage tier is set by the criterion in bold">
          <table className="result-table">
            <thead>
              <tr>
                <th>Criterion</th>
                <th>Score</th>
                <th>Green ≤</th>
                <th>Amber ≤</th>
                <th>Tier</th>
              </tr>
            </thead>
            <tbody>
              {scores.map((row) => (
                <tr key={row.criterion} className={row.binding ? "binding" : undefined}>
                  <td>{row.criterion}</td>
                  <td>{row.score}</td>
                  <td className="muted">{row.green}</td>
                  <td className="muted">{row.amber}</td>
                  <td style={{ color: tierColor(row.tier) }}>{row.tier}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
