// The command palette (Ctrl+K) is a search box over menu commands, model tree rows, beam
// ports, and diagnostic views. `palette.ts` builds and ranks the entries.

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { rankEntries, type PaletteEntry } from "./palette";

const PALETTE_PLACEHOLDER = "Search commands, parts, beams, ports, and diagnostics";

/**
 * The palette, open while `entries` is not null. The arrow keys move the highlight, Enter
 * runs the highlighted entry, and Escape or a click outside closes the palette. A
 * searchable list such as the port list uses the same box with a different `label` and
 * `placeholder`, and `limit` caps the number of lines shown.
 */
export function CommandPalette({
  entries,
  onClose,
  label = "Command palette",
  placeholder = PALETTE_PLACEHOLDER,
  limit,
}: {
  entries: readonly PaletteEntry[] | null;
  onClose: () => void;
  label?: string;
  placeholder?: string;
  limit?: number;
}) {
  const dialog = useRef<HTMLDialogElement | null>(null);
  const list = useRef<HTMLUListElement | null>(null);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const open = entries !== null;
  const shown = open ? rankEntries(entries, query, limit) : [];

  useEffect(() => {
    const element = dialog.current;
    if (element === null) return;
    if (open && !element.open) {
      setQuery("");
      setActive(0);
      element.showModal();
    } else if (!open && element.open) element.close();
  }, [open]);

  // Keep the highlighted line in view.
  useLayoutEffect(() => {
    list.current?.children[active]?.scrollIntoView({ block: "nearest" });
  }, [active, query]);

  const run = (entry: PaletteEntry | undefined) => {
    if (entry === undefined) return;
    onClose();
    entry.run();
  };

  return (
    <dialog
      className="palette"
      ref={dialog}
      aria-label={label}
      onClose={onClose}
      onPointerDown={(event) => {
        // A press on the backdrop lands on the dialog element itself.
        if (event.target === dialog.current) onClose();
      }}
    >
      <input
        className="palette-query"
        value={query}
        placeholder={placeholder}
        aria-label="Search"
        autoFocus
        onChange={(event) => {
          setQuery(event.target.value);
          setActive(0);
        }}
        onKeyDown={(event) => {
          if (event.key === "ArrowDown" || event.key === "ArrowUp") {
            event.preventDefault();
            const n = shown.length;
            if (n > 0) setActive((k) => (k + (event.key === "ArrowDown" ? 1 : n - 1)) % n);
          } else if (event.key === "Enter") {
            event.preventDefault();
            run(shown[active]);
          }
        }}
      />
      <ul className="palette-list" ref={list} role="listbox">
        {shown.map((entry, index) => (
          <li
            key={`${entry.where}\u0000${entry.text}\u0000${index}`}
            role="option"
            aria-selected={index === active}
            className={index === active ? "active" : undefined}
            onPointerMove={() => setActive(index)}
            onClick={() => run(entry)}
          >
            <span className="palette-text">{entry.text}</span>
            <span className="palette-where">{entry.where}</span>
          </li>
        ))}
        {open && shown.length === 0 && <li className="palette-none">No matches</li>}
      </ul>
    </dialog>
  );
}
