// The Cut settings panel shows every cutaway setting in a floating panel that stays open
// while the view turns. The HUD's cutaway menu contains the common choices, and this panel
// adds typed values, sliders, a plane that contains a line of sight, and the list of
// components to cut.

import { useCallback, useEffect, useRef, useState } from "react";
import { Button, Buttons, CheckRow, ChoiceRow, Note, Row, Section, TextRow, useCall, type Option } from "../inspector/controls";
import { EditBox } from "../panels/EditBox";
import { useProperty, useSession } from "../session/session";
import { useOverlays } from "../shell/overlays";
import { parsePorts, portListPrompt } from "./ports";

const KINDS: Option[] = [
  { value: "sector", text: "Sector around axis" },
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
  const overlays = useOverlays();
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
  const choices = useProperty("cutChoices") ?? [];
  const labels = useProperty("cutLabels") ?? [];
  const cutSet = useProperty("cutSet") ?? [];

  // The line-of-sight direction is a form: a port fills it, and a button applies it.
  const [dirTheta, setDirTheta] = useState(lineTheta);
  const [dirPhi, setDirPhi] = useState(linePhi);
  useEffect(() => setDirTheta(lineTheta), [lineTheta]);
  useEffect(() => setDirPhi(linePhi), [linePhi]);
  const [fromSelected, setFromSelected] = useState(!atTcc);
  useEffect(() => setFromSelected(!atTcc), [atTcc]);
  const lineFrom = fromSelected && selected !== "" ? "selected" : "tcc";

  // A port name fills the form through the presenter's lookup, which reports an unknown
  // name in the status line and returns empty strings.
  const [portName, setPortName] = useState("");
  const takeNamedPort = (name: string) => {
    if (name.trim() === "") return;
    void session.client
      .call("br_find_port", name)
      .then((found) => {
        if (Array.isArray(found) && found[0] !== "") {
          setPortName(String(found[0]));
          setDirTheta(String(found[1]));
          setDirPhi(String(found[2]));
        }
      })
      .catch(() => undefined);
  };
  const listPorts = () =>
    void session.client
      .call("br_port_list", "all")
      .then((value) => overlays.search(portListPrompt(parsePorts(value), "Line of sight along a port", takeNamedPort)))
      .catch(() => undefined);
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
      <CheckRow label="Cutaway" checked={cutaway} tip="Cut open the target to inspect its interior" help="view.cutaway" onToggle={(on) => call("br_set_cutaway", on)} />
      <ChoiceRow label="Cut" tip="Remove a sector around a coordinate axis, or clip the side toward a plane normal" options={KINDS} value={kind} onPick={(k) => call("br_cut_kind", k)} />
      {kind === "sector" ? (
        <>
          <ChoiceRow label="About" tip="Coordinate axis for the sector cut" options={AXES} value={axis} onPick={(a) => call("br_cut_axis", a)} />
          <SliderRow label="Center azimuth" tip="Center azimuth of the removed sector" value={azimuth} min={0} max={360} step={5} format={degrees} command="br_cut_azimuth" />
          <SliderRow label="Width" tip="Azimuthal width of the removed sector" value={width} min={5} max={360} step={5} format={degrees} command="br_cut_width" />
          <TextRow label="From" unit="mm" tip="Lower axial bound of the removed sector; blank means unbounded" value={lo} onCommit={(text) => call("br_cut_range", text, hi)} />
          <TextRow label="To" unit="mm" tip="Upper axial bound of the removed sector; blank means unbounded" value={hi} onCommit={(text) => call("br_cut_range", lo, text)} />
        </>
      ) : (
        <>
          <Row label="Normal" tip={`Removes the side toward the normal (${normal})`}>
            <span className="cut-buttons">
              {(["x", "y", "z"] as const).map((a) => (
                <button key={a} type="button" title={`Normal along +${a}: removes +${a}`} onClick={() => call("br_cut_plane", a)}>
                  {a}
                </button>
              ))}
              <button type="button" title="Normal toward camera: removes near side" onClick={() => call("br_cut_plane", "view")}>
                View
              </button>
              <button type="button" title="Reverse normal: removes opposite side" onClick={() => call("br_cut_plane", "flip")}>
                Flip
              </button>
            </span>
          </Row>
          <Row label="Normal θ, φ" unit="°" tip="Plane normal polar angle and azimuth">
            <span className="cut-fields">
              <EditBox value={theta} onCommit={(text) => call("br_cut_angles", text, phi)} />
              <EditBox value={phi} onCommit={(text) => call("br_cut_angles", theta, text)} />
            </span>
          </Row>
          <TextRow label="Normal vector" unit="x, y, z" tip="Plane normal vector (any nonzero length)" value={normal} onCommit={(text) => call("br_cut_normal", text)} />
          <Row label="Through point" unit="mm" tip="Reference point on the plane at zero offset">
            <span className="cut-fields">
              {[0, 1, 2].map((index) => (
                <EditBox key={index} value={point[index] ?? "0"} onCommit={(text) => setPoint(index, text)} />
              ))}
              <button type="button" title="Place plane through target chamber center (0, 0, 0)" onClick={() => call("br_cut_point", "0", "0", "0")}>
                TCC
              </button>
            </span>
          </Row>
          <Buttons>
            <Button
              text={selected === "" ? "Through selected component" : `Through ${selected}`}
              disabled={selected === ""}
              tip="Place the plane through the selected component's center (and align its normal for flat components)"
              onClick={() => call("br_cut_through_selected")}
            />
          </Buttons>
          <SliderRow label="Offset" tip="Plane offset from the reference point along the normal" value={offset} min={-scale} max={scale} step={scale / 200} format={(value) => `${value.toFixed(2)} mm`} command="br_cut_offset" />
          <Section id="cut.line" title="Line of sight" help="view.cutaway">
            {beamNames.length > 0 && (
              <ChoiceRow label="Beam port" tip="Set direction from a beam port" options={beamNames.map((name, index) => ({ value: String(index), text: name }))} value="" placeholder="Choose a port…" onPick={(_, index) => takePort(index)} />
            )}
            <Row label="Port name" help="view.ports" tip="Type a diagnostic or beam port name (e.g., P90-78 or Q31B) and press Enter to use its direction">
              <span className="cut-fields">
                <input value={portName} placeholder="P90-78" onChange={(event) => setPortName(event.target.value)} onKeyDown={(event) => event.key === "Enter" && takeNamedPort(portName)} />
                <button type="button" title="Search ports by name or angle" onClick={listPorts}>
                  List…
                </button>
              </span>
            </Row>
            <Row label="θ, φ" unit="°" tip="Line-of-sight polar angle and azimuth">
              <span className="cut-fields">
                <input value={dirTheta} onChange={(event) => setDirTheta(event.target.value)} />
                <input value={dirPhi} onChange={(event) => setDirPhi(event.target.value)} />
              </span>
            </Row>
            <ChoiceRow
              label="Line from"
              tip="Line-of-sight origin"
              options={[
                { value: "tcc", text: "Chamber center" },
                { value: "selected", text: selected === "" ? "Selected component" : selected, disabled: selected === "" },
              ]}
              value={lineFrom}
              onPick={(from) => setFromSelected(from === "selected")}
            />
            <Buttons>
              <Button text="Perpendicular to line of sight" tip="Align the plane normal with this direction and clip the side toward it" onClick={() => call("br_cut_angles", dirTheta, dirPhi)} />
              <Button text="Containing line of sight" tip="Place the plane through the line of sight starting from the chosen origin" onClick={() => call("br_cut_line", dirTheta, dirPhi, lineFrom === "selected", rotation)} />
            </Buttons>
            <SliderRow label="Rotation" tip="Rotation of the plane around the line of sight" value={rotation} min={0} max={360} step={5} disabled={!line} format={degrees} command="br_cut_rotation" />
            <Note text={line ? `Line of sight: ${lineText}` : ""} />
          </Section>
        </>
      )}
      {choices.length > 0 && (
        <Section id="cut.components" title="Components" help="view.cutaway">
          {choices.map((name, k) => (
            <CheckRow key={name} label={labels[k] ?? name} tip="Checked components are cut; unchecked components remain uncut" checked={cutSet.includes(name)} onToggle={(on) => call("br_cut_component", name, on)} />
          ))}
        </Section>
      )}
    </div>
  );
}
