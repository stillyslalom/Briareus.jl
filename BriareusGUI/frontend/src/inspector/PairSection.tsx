// This file draws the part page's "Between the two parts" section. With exactly two parts
// selected, the presenter lists the minimum surface distance, nearest points, distance between bounding-box
// centers, and angle between axes as read-only rows.

import { useProperty } from "../session/session";
import { Button, Buttons, Row, Section, useCall } from "./controls";

export function PairSection() {
  const call = useCall();
  const labels = useProperty("pairLabels") ?? [];
  const values = useProperty("pairValues") ?? [];
  const pending = useProperty("pairPending") ?? false;
  if (labels.length === 0) return null;
  return (
    <Section id="part.between" title="Between the two parts" help="part.between">
      {labels.map((label, k) => (
        <Row key={label} label={label}>
          <span className="readout">{values[k] ?? ""}</span>
        </Row>
      ))}
      {pending && (
        <Buttons>
          <Button text="Measure" tip="Compute the minimum distance between the two parts' surfaces" onClick={() => call("br_measure_parts")} />
        </Buttons>
      )}
    </Section>
  );
}
