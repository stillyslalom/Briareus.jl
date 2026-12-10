// The Cut settings panel shows every cutaway setting in a floating panel that stays open
// while the view turns. The HUD's cutaway menu contains the common choices, and this panel
// adds typed values, sliders, and a plane that contains a line of sight.

import { useCallback, useEffect, useRef, useState } from "react";
import { Button, Buttons, CheckRow, ChoiceRow, Note, Row, Section, TextRow, useCall, type Option } from "../inspector/controls";
import { EditBox } from "../panels/EditBox";
import { useProperty, useSession } from "../session/session";

const KINDS: Option[] = [
  { value: "sector", text: "Sector about an axis" },
  { value: "plane", text: "Plane" },
];
const AXES: Option[] = ["x", "y", "z"].map((axis) => ({ value: axis, text: `${axis} axis` }));

/** The cut commands that take one number and that a slider sends while it moves. */
type LiveCommand = "br_cut_azimuth" | "br_cut_width" | "br_cut_offset" | "br_cut_rotation";

/**
 * A sender for a slider's command. While the server handles one value, the sender stores
 * only the newest value, and it sends that value when the server replies. A drag
 * therefore never queues more than one call.
 */
function useLiveSender(name: LiveCommand): (value: number) => void {
  const session = useSession();
  const state = useRef<{ busy: boolean; next: number | null }>({ busy: false, next: null });
  return useCallback(
    (value: number) => {
      const s = state.current;
      s.next = value;
      if (s.busy) return;
      s.busy = true;
      void (async () => {
        while (s.next !== null) {
          const v = s.next;
          s.next = null;
          await session.client.call(name, v).catch(() => undefined);
        }
        s.busy = false;
      })();
    },
    [session, name],
  );
}

/** A slider row. It shows the dragged value until the server reports a new one. */
function SliderRow({ label, tip, value, min, max, step, disabled, format, command }: { label: string; tip: string; value: number; min: number; max: number; step: number; disabled?: boolean; format: (value: number) => string; command: LiveCommand }) {
  const send = useLiveSender(command);
  const [draft, setDraft] = useState<number | null>(null);
  const dragging = useRef(false);
  useEffect(() => {
    if (!dragging.current) setDraft(null);
  }, [value]);
  const shown = draft ?? value;
  return (
    <Row label={label} tip={tip}>
      <span className="cut-slider">
        <input
          type="range"
          min={min}
          max={max}
          step={step}
          value={shown}
          disabled={disabled}
          onPointerDown={() => (dragging.current = true)}
          onPointerUp={() => (dragging.current = false)}
          onChange={(event) => {
            const v = Number(event.target.value);
            setDraft(v);
            send(v);
          }}
        />
        <span className="cut-slider-value">{format(shown)}</span>
      </span>
    </Row>
  );
}

const degrees = (value: number) => `${Math.round(value)}°`;

/** Every setting of the cutaway: the sector, or the plane with its point, offset, and line of sight. */
export function CutPanel() {
  const call = useCall();
  const session = useSession();
  const cutaway = useProperty("cutaway") ?? false;
  const kind = useProperty("cutKind") ?? "sector";
  const axis = useProperty("cutAxis") ?? "z";
  const azimuth = useProperty("cutAzimuth") ?? 0;
  const width = useProperty("cutWidth") ?? 90;
  const lo = useProperty("cutLo") ?? "";
  const hi = useProperty("cutHi") ?? "";
  const normal = useProperty("cutNormal") ?? "";
  const theta = useProperty("cutTheta") ?? "";
  const phi = useProperty("cutPhi") ?? "";
  const point = useProperty("cutPoint") ?? ["0", "0", "0"];
  const offset = useProperty("cutOffset") ?? 0;
  const scale = useProperty("cutScale") ?? 1;
  const selected = useProperty("cutSelected") ?? "";
  const atTcc = useProperty("cutAtTcc") ?? true;
  const line = useProperty("cutLine") ?? false;
  const lineText = useProperty("cutLineText") ?? "";
  const lineTheta = useProperty("cutLineTheta") ?? "90";
  const linePhi = useProperty("cutLinePhi") ?? "0";
  const rotation = useProperty("cutRotation") ?? 0;
  const beamNames = useProperty("beamNames") ?? [];

  // The line-of-sight direction is a form: a port fills it, and a button applies it.
  const [dirTheta, setDirTheta] = useState(lineTheta);
  const [dirPhi, setDirPhi] = useState(linePhi);
  useEffect(() => setDirTheta(lineTheta), [lineTheta]);
  useEffect(() => setDirPhi(linePhi), [linePhi]);
  const [fromSelected, setFromSelected] = useState(!atTcc);
  useEffect(() => setFromSelected(!atTcc), [atTcc]);
  const lineFrom = fromSelected && selected !== "" ? "selected" : "tcc";

  const takePort = (index: number) =>
    void session.client
      .call("br_port_angles", index)
      .then((angles) => {
        if (Array.isArray(angles) && angles[0] !== "") {
          setDirTheta(String(angles[0]));
          setDirPhi(String(angles[1]));
        }
      })
      .catch(() => undefined);
  const setPoint = (index: number, text: string) => {
    const p = [...point];
    p[index] = text;
    call("br_cut_point", p[0] ?? "0", p[1] ?? "0", p[2] ?? "0");
  };

  return (
    <div className="inspector tool-panel">
      <CheckRow label="Cutaway" checked={cutaway} tip="Cut the target open to see inside" help="view.cutaway" onToggle={(on) => call("br_set_cutaway", on)} />
      <ChoiceRow label="Cut" tip="Remove a slice about a coordinate axis, or the side of a plane toward its normal" options={KINDS} value={kind} onPick={(k) => call("br_cut_kind", k)} />
      {kind === "sector" ? (
        <>
          <ChoiceRow label="About" tip="The axis about which the slice is cut" options={AXES} value={axis} onPick={(a) => call("br_cut_axis", a)} />
          <SliderRow label="Center azimuth" tip="The azimuth at the center of the removed slice" value={azimuth} min={0} max={360} step={5} format={degrees} command="br_cut_azimuth" />
          <SliderRow label="Width" tip="The azimuthal width of the removed slice" value={width} min={5} max={360} step={5} format={degrees} command="br_cut_width" />
          <TextRow label="From" unit="mm" tip="The slice's lower bound along the axis; an empty field removes the bound" value={lo} onCommit={(text) => call("br_cut_range", text, hi)} />
          <TextRow label="To" unit="mm" tip="The slice's upper bound along the axis; an empty field removes the bound" value={hi} onCommit={(text) => call("br_cut_range", lo, text)} />
        </>
      ) : (
        <>
          <Row label="Normal" tip={`The cut removes the side toward the normal (${normal})`}>
            <span className="cut-buttons">
              {(["x", "y", "z"] as const).map((a) => (
                <button key={a} type="button" title={`Normal along +${a}: removes +${a}`} onClick={() => call("br_cut_plane", a)}>
                  {a}
                </button>
              ))}
              <button type="button" title="Normal toward the camera: removes the near side" onClick={() => call("br_cut_plane", "view")}>
                View
              </button>
              <button type="button" title="Reverse the normal: removes the other side" onClick={() => call("br_cut_plane", "flip")}>
                Flip
              </button>
            </span>
          </Row>
          <Row label="Normal θ, φ" unit="°" tip="The normal's polar angle and azimuth">
            <span className="cut-fields">
              <EditBox value={theta} onCommit={(text) => call("br_cut_angles", text, phi)} />
              <EditBox value={phi} onCommit={(text) => call("br_cut_angles", theta, text)} />
            </span>
          </Row>
          <TextRow label="Normal vector" unit="x, y, z" tip="The normal's direction, of any length" value={normal} onCommit={(text) => call("br_cut_normal", text)} />
          <Row label="Through point" unit="mm" tip="A point on the plane at offset 0">
            <span className="cut-fields">
              {[0, 1, 2].map((index) => (
                <EditBox key={index} value={point[index] ?? "0"} onCommit={(text) => setPoint(index, text)} />
              ))}
              <button type="button" title="The plane through the chamber center" onClick={() => call("br_cut_point", "0", "0", "0")}>
                TCC
              </button>
            </span>
          </Row>
          <Buttons>
            <Button
              text={selected === "" ? "Through the selected component" : `Through ${selected}`}
              disabled={selected === ""}
              tip="A plane through the selected component's center; a flat component's normal sets the plane normal"
              onClick={() => call("br_cut_through_selected")}
            />
          </Buttons>
          <SliderRow label="Offset" tip="The plane's distance from its point along the normal" value={offset} min={-scale} max={scale} step={scale / 200} format={(value) => `${value.toFixed(2)} mm`} command="br_cut_offset" />
          <Section id="cut.line" title="Line of sight" help="view.cutaway">
            {beamNames.length > 0 && (
              <ChoiceRow label="Beam port" tip="Use a beam port's direction" options={beamNames.map((name, index) => ({ value: String(index), text: name }))} value="" placeholder="Choose a port…" onPick={(_, index) => takePort(index)} />
            )}
            <Row label="θ, φ" unit="°" tip="The direction's polar angle and azimuth">
              <span className="cut-fields">
                <input value={dirTheta} onChange={(event) => setDirTheta(event.target.value)} />
                <input value={dirPhi} onChange={(event) => setDirPhi(event.target.value)} />
              </span>
            </Row>
            <ChoiceRow
              label="Line from"
              tip="The start point of the line of sight"
              options={[
                { value: "tcc", text: "Chamber center" },
                { value: "selected", text: selected === "" ? "Selected component" : selected, disabled: selected === "" },
              ]}
              value={lineFrom}
              onPick={(from) => setFromSelected(from === "selected")}
            />
            <Buttons>
              <Button text="Perpendicular to line of sight" tip="A plane with its normal along the direction; removes the side toward the direction" onClick={() => call("br_cut_angles", dirTheta, dirPhi)} />
              <Button text="Containing the line of sight" tip="The plane through the line from its start toward the direction" onClick={() => call("br_cut_line", dirTheta, dirPhi, lineFrom === "selected", rotation)} />
            </Buttons>
            <SliderRow label="Rotation" tip="The plane's rotation about the line of sight" value={rotation} min={0} max={360} step={5} disabled={!line} format={degrees} command="br_cut_rotation" />
            <Note text={line ? `Line of sight: ${lineText}` : ""} />
          </Section>
        </>
      )}
    </div>
  );
}
