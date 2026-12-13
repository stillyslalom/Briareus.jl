import { useEffect, useMemo, useRef, useState, type MouseEvent } from "react";
import type { TreeItem } from "../protocol";
import { useProperty, useRows, useSession } from "../session/session";
import { canDrag, dropIndex } from "./treeDrop";
import { shownLabels } from "./treeLabels";
import { useNodeMenu } from "./useNodeMenu";

const HARMONIC_COLORS = ["#d62728", "#2ca02c", "#1f5fd6"];
const HARMONIC_NAMES = ["1ω", "2ω", "3ω"];

// A beam set's 2 × 3 matrix of dots. The top row shows whether its 1ω, 2ω, and 3ω light
// enters the calculations, and the bottom row shows whether that light is drawn. A filled
// dot means on, a ring means off, and a pale dot means on for some of the beams. A click
// switches the dot for the node's beams. A 1ω or 2ω calculation dot switches only when
// that color has a power ratio in the drive.
function BeamDots({ id, matrix }: { id: string; matrix: string }) {
  const { client } = useSession();
  const live = useProperty("ucLive") ?? [];
  return (
    <span className="beam-dots">
      {Array.from({ length: 6 }, (_, index) => {
        const harmonic = (index % 3) + 1;
        const use = index < 3;
        const state = matrix.charAt(index);
        const name = HARMONIC_NAMES[harmonic - 1];
        const color = HARMONIC_COLORS[harmonic - 1];
        const needsRatio = use && harmonic < 3 && live[harmonic - 1] !== true;
        const usable = state !== "-" && !needsRatio;
        const tip = state === "-" ? `No ${name} footprint for these beams` : needsRatio ? `Set the ${name} power ratio in Drive first` : use ? `${name} light in the calculations` : `${name} light drawn`;
        return (
          <span
            key={index}
            className="beam-dot"
            title={tip}
            style={{
              borderColor: color,
              background: state === "1" ? color : state === "2" ? `color-mix(in srgb, ${color} 40%, white)` : "transparent",
              opacity: state === "-" ? 0.15 : usable ? 1 : 0.35,
            }}
            onClick={(event) => {
              event.stopPropagation();
              if (usable) void client.call("br_beam_dot", id, use ? "use" : "draw", harmonic, state !== "1");
            }}
            onDoubleClick={(event) => event.stopPropagation()}
          />
        );
      })}
    </span>
  );
}

// A component's box, in its color. The fill shows the display mode: solid for opaque,
// pale for semi-transparent, an outline for wireframe, and empty for hidden. A part in
// pieces or an assembly has one box for its components together. A click shows or hides
// the components, and the row's menu sets the mode.
function DisplayBox({ row }: { row: TreeItem }) {
  const { client } = useSession();
  const base = row.color === "" ? "#8a9099" : row.color;
  const mixed = row.drawmode === "mixed";
  const shown = row.drawmode !== "invisible" && !mixed;
  const pale = `color-mix(in srgb, ${base} 35%, transparent)`;
  return (
    <span
      className={`display-box ${row.drawmode}`}
      title={mixed ? "Partly shown: click to show all" : shown ? "Click to hide" : "Click to show"}
      style={{
        background: row.drawmode === "opaque" ? base : row.drawmode === "transparent" || mixed ? pale : "transparent",
        borderColor: shown || mixed ? base : `color-mix(in srgb, ${base} 60%, transparent)`,
      }}
      onClick={(event) => {
        event.stopPropagation();
        void client.call("br_tree_on", row.id, !shown);
      }}
      onDoubleClick={(event) => event.stopPropagation()}
    >
      {mixed ? "–" : shown ? "✓" : ""}
    </span>
  );
}

// The drag in progress: the dragged row, and the row under the pointer that accepts it.
interface TreeDrag {
  dragged: TreeItem | null;
  over: string;
  start: (row: TreeItem) => void;
  hover: (id: string) => void;
  drop: (index: number) => void;
  end: () => void;
}

// One row of the model tree. The presenter sends the visible rows depth first, so the
// tree is a flat list with an indent per depth. A part row can be dragged onto an
// assembly row or onto the target row. `label` is the label shown (`shownLabels`), and
// the tooltip gives the full name.
function TreeRow({ row, label, drag }: { row: TreeItem; label: string; drag: TreeDrag }) {
  const { client } = useSession();
  const openMenu = useNodeMenu();
  const assemblies = useProperty("assemblyChoices") ?? [];
  const select = (event: MouseEvent) => {
    if (event.shiftKey) void client.call("br_select_range", row.id);
    else if (event.ctrlKey || event.metaKey) void client.call("br_select_add", row.id);
    else void client.call("br_select", row.id);
  };
  const target = drag.dragged !== null && drag.dragged.id !== row.id ? dropIndex(row, assemblies) : -1;
  const classes = ["tree-row", row.selected ? "selected" : "", drag.over === row.id ? "drop-target" : ""];
  return (
    <div
      className={classes.filter((name) => name !== "").join(" ")}
      style={{ paddingLeft: 6 + 14 * row.depth }}
      draggable={canDrag(row)}
      onDragStart={(event) => {
        event.dataTransfer.effectAllowed = "move";
        event.dataTransfer.setData("text/plain", row.label);
        drag.start(row);
      }}
      onDragEnd={drag.end}
      onDragOver={(event) => {
        if (target < 0) return;
        event.preventDefault();
        event.dataTransfer.dropEffect = "move";
        drag.hover(row.id);
      }}
      onDragLeave={() => drag.hover("")}
      onDrop={(event) => {
        if (target < 0) return;
        event.preventDefault();
        drag.drop(target);
      }}
      onClick={select}
      onDoubleClick={() => void client.call("br_select", row.id).then(() => client.call("br_fit_selection"))}
      onContextMenu={(event) => {
        event.preventDefault();
        void openMenu(row.id, event.clientX, event.clientY);
      }}
    >
      <span
        className="tree-chevron"
        onClick={(event) => {
          event.stopPropagation();
          if (row.expandable) void client.call("br_toggle_expand", row.id);
        }}
        onDoubleClick={(event) => event.stopPropagation()}
      >
        {row.expandable ? (row.expanded ? "▾" : "▸") : ""}
      </span>
      {row.matrix !== "" && <BeamDots id={row.id} matrix={row.matrix} />}
      {row.drawmode !== "" && <DisplayBox row={row} />}
      {row.status !== "" && <span className={`status-dot ${row.status}`} />}
      {row.color !== "" && row.drawmode === "" && <span className="tree-swatch" style={{ background: row.color }} />}
      <span className={row.depth === 0 ? "tree-label heading" : "tree-label"} title={row.label}>
        {label}
      </span>
      <span className="tree-detail" title={row.detail}>
        {row.detail}
      </span>
    </div>
  );
}

// The search box. The presenter filters the tree, so the search finds the rows under
// collapsed nodes too. The text goes to the server shortly after the last key stroke.
function TreeSearch() {
  const { client } = useSession();
  const applied = useProperty("treeFilter") ?? "";
  const [text, setText] = useState(applied);
  // The filter that this box last sent, trimmed as the presenter trims it.
  const sent = useRef(applied);
  useEffect(() => {
    // The box follows the server only when the filter changed elsewhere, so the reply to
    // a key stroke never overwrites the text in progress.
    if (applied !== sent.current) {
      sent.current = applied;
      setText(applied);
    }
  }, [applied]);
  useEffect(() => {
    const trimmed = text.trim();
    if (trimmed === sent.current) return;
    const timer = setTimeout(() => {
      sent.current = trimmed;
      void client.call("br_tree_filter", trimmed);
    }, 150);
    return () => clearTimeout(timer);
  }, [text, client]);
  return (
    <div className="tree-search">
      <input
        type="search"
        placeholder="Search the model"
        value={text}
        onChange={(event) => setText(event.target.value)}
        onKeyDown={(event) => {
          if (event.key === "Escape") setText("");
        }}
      />
    </div>
  );
}

/**
 * The model tree lists the target's components under their parts and assemblies, followed
 * by frames, beams by group and quad, and analyses. A click selects a row, in the 3D view
 * too. Ctrl + click adds to the selection, Shift + click adds a range, a double click fits
 * the view to the row, and a right click opens the row's commands. A part dragged onto an
 * assembly joins it with the other selected parts, and one dragged onto the target row
 * returns to the top level.
 */
export function ModelTree() {
  const { client } = useSession();
  const rows = useRows("treeModel");
  const count = useProperty("selectionCount") ?? 0;
  const filter = useProperty("treeFilter") ?? "";
  const labels = useMemo(() => shownLabels(rows), [rows]);
  const [dragged, setDragged] = useState<TreeItem | null>(null);
  const [over, setOver] = useState("");
  const drag: TreeDrag = {
    dragged,
    over,
    start: setDragged,
    hover: setOver,
    end: () => {
      setDragged(null);
      setOver("");
    },
    drop: (index) => {
      const row = dragged;
      setDragged(null);
      setOver("");
      if (row === null) return;
      // The move takes every selected part, so a dragged row outside the selection is selected first.
      const selected = row.selected ? Promise.resolve<unknown>(null) : client.call("br_select", row.id);
      void selected.then(() => client.call("br_move_into_assembly", index));
    },
  };
  return (
    <div className="tree">
      <TreeSearch />
      {count > 1 && (
        <div className="tree-count" title="Esc clears the selection">
          {count} selected
        </div>
      )}
      <div className="tree-rows">
        {rows.map((row) => (
          <TreeRow key={row.id} row={row} label={labels.get(row.id) ?? row.label} drag={drag} />
        ))}
        {rows.length === 0 && filter !== "" && <p className="tree-empty">No row matches the search.</p>}
      </div>
    </div>
  );
}
