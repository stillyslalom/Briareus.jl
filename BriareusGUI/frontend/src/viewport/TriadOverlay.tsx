import { useEffect, useRef, useState } from "react";
import { useStore } from "zustand";
import { openHelp } from "../help/help";
import type { TriadEntry, TriadReadout } from "./triadMode";
import { stopTriad, triadStore } from "./triadStore";

/**
 * The page elements drawn over the 3D view in the triad mode. They are the bar that shows
 * the moved part's name and ends the mode, the text beside the pointer during a drag, and
 * the entry box for a clicked handle.
 */
export function TriadOverlay({
  readout,
  entry,
  onPreview,
  onCommit,
  onClose,
}: {
  readout: TriadReadout | null;
  entry: TriadEntry | null;
  onPreview: (texts: string[]) => void;
  onCommit: (texts: string[]) => void;
  onClose: () => void;
}) {
  const part = useStore(triadStore, (state) => state.part);
  if (part === null) return null;
  return (
    <>
      <div className="triad-bar" title="Drag an arrow, ring, or square; hold Shift to snap, Ctrl + Shift for fine steps; click a handle to type an amount">
        <span>
          Moving <b>{part}</b> with the triad
        </span>
        <button className="info" title="Help: the placement triad" onClick={() => openHelp("part.triad")}>
          ⓘ
        </button>
        <button title="Leave the triad (Esc)" onClick={stopTriad}>
          Done
        </button>
      </div>
      {entry !== null && <EntryBox key={`${entry.handle.kind}${entry.handle.axis}`} entry={entry} onPreview={onPreview} onCommit={onCommit} onClose={onClose} />}
      {readout !== null && (
        <div className={readout.error ? "triad-readout error" : "triad-readout"} style={{ left: readout.pixel[0] + 16, top: readout.pixel[1] + 18 }}>
          {readout.text}
        </div>
      )}
    </>
  );
}

function EntryBox({ entry, onPreview, onCommit, onClose }: { entry: TriadEntry; onPreview: (texts: string[]) => void; onCommit: (texts: string[]) => void; onClose: () => void }) {
  const [texts, setTexts] = useState(() => entry.labels.map(() => ""));
  const first = useRef<HTMLInputElement>(null);
  useEffect(() => first.current?.focus(), []);
  const change = (index: number, text: string) => {
    const next = texts.map((old, i) => (i === index ? text : old));
    setTexts(next);
    onPreview(next);
  };
  return (
    <form
      className="triad-entry"
      style={{ left: entry.pixel[0] + 12, top: entry.pixel[1] - 14 }}
      onSubmit={(event) => {
        event.preventDefault();
        onCommit(texts);
      }}
      onKeyDown={(event) => {
        if (event.key !== "Escape") return;
        event.preventDefault();
        event.stopPropagation();
        onClose();
      }}
    >
      {entry.labels.map((label, index) => (
        <label key={label}>
          <span>{label}</span>
          <input ref={index === 0 ? first : undefined} value={texts[index]} placeholder="0" onChange={(event) => change(index, event.target.value)} />
          <span className="row-unit">{entry.unit}</span>
        </label>
      ))}
      <button type="submit" className="primary" title="Apply the move (Enter)">
        Apply
      </button>
    </form>
  );
}
