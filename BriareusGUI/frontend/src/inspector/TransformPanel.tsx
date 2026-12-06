import { useEffect } from "react";
import { EditBox } from "../panels/EditBox";
import { useProperty } from "../session/session";
import { Button, Buttons, ChoiceRow, ErrorText, indexOptions, useCall } from "./controls";

const SYSTEMS = indexOptions(["Cartesian (x, y, z)", "Cylindrical (r, φ, z)", "Spherical (r, θ, φ)"]);
const NAMES = [
  ["x", "y", "z"],
  ["r", "φ", "z"],
  ["r", "θ", "φ"],
] as const;
const UNITS = [
  ["mm", "mm", "mm"],
  ["mm", "°", "mm"],
  ["mm", "°", "°"],
] as const;
const KINDS = indexOptions(["Point", "Direction"]);

/**
 * The coordinate transform: a point or a direction given in one frame and read in
 * another, in any coordinates. *Create frame* makes a user frame from the result.
 */
export function TransformPanel() {
  const call = useCall();
  const frames = useProperty("tfFrames") ?? [];
  const from = useProperty("tfFrom") ?? 0;
  const to = useProperty("tfTo") ?? 0;
  const direction = useProperty("tfDirection") ?? false;
  const input = useProperty("tfInput") ?? 0;
  const output = useProperty("tfOutput") ?? 0;
  const given = useProperty("tfIn") ?? [];
  const result = useProperty("tfOut") ?? [];
  const error = useProperty("tfError") ?? "";
  // The panel starts from the selected frame each time it opens.
  useEffect(() => call("br_tf_open"), [call]);
  return (
    <div className="inspector transform">
      <ChoiceRow label="From" options={indexOptions(frames)} value={String(from)} onPick={(_, index) => call("br_tf_set", "from", index)} />
      <ChoiceRow label="To" options={indexOptions(frames)} value={String(to)} onPick={(_, index) => call("br_tf_set", "to", index)} />
      <ChoiceRow label="Of a" help="frames.transform" options={KINDS} value={direction ? "1" : "0"} onPick={(_, index) => call("br_tf_set", "direction", index === 1)} />
      <ChoiceRow label="Given in" options={SYSTEMS} value={String(input)} onPick={(_, index) => call("br_tf_set", "input", index)} />
      <ChoiceRow label="Result in" options={SYSTEMS} value={String(output)} onPick={(_, index) => call("br_tf_set", "output", index)} />
      <div className="transform-table">
        {[0, 1, 2].map((k) => (
          <div className="transform-row" key={k}>
            <span>{NAMES[input]?.[k]}</span>
            <EditBox value={given[k] ?? ""} onCommit={(text) => call("br_tf_set", `c${k + 1}`, text)} />
            <span className="muted">{UNITS[input]?.[k]}</span>
            <span>{NAMES[output]?.[k]}</span>
            {/* The result is text that can be selected and copied. */}
            <output>{result[k] ?? ""}</output>
            <span className="muted">{UNITS[output]?.[k]}</span>
          </div>
        ))}
      </div>
      <Buttons>
        <Button
          text="Create frame"
          tip={direction ? "A frame in the To frame, at its origin, with z along the direction" : "A frame in the To frame at the point, with the From frame's axes"}
          onClick={() => call("br_tf_create")}
        />
      </Buttons>
      <ErrorText text={error} />
    </div>
  );
}
