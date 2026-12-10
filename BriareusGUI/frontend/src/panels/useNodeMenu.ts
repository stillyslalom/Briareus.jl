import { useCallback } from "react";
import { useSession } from "../session/session";
import { useOverlays, type MenuItem } from "../shell/overlays";
import { toggleTriad, triadStore } from "../viewport/triadStore";
import { nodeMenu, viewMenu, type NodeAction, type NodeMenuLine } from "./nodeMenu";

/**
 * Returns the function that opens a node's menu at a point in the window. The menu acts
 * on the selection, so a node outside the selection is selected first. An empty id opens
 * the menu of the empty 3D view.
 */
export function useNodeMenu(): (id: string, x: number, y: number) => Promise<void> {
  const session = useSession();
  const overlays = useOverlays();
  return useCallback(
    async (id, x, y) => {
      const { client, store } = session;
      const run = (action: NodeAction) => {
        if ("call" in action) {
          void (client.call as (...invocation: unknown[]) => Promise<unknown>)(...action.call);
        } else if ("triad" in action) {
          toggleTriad(action.triad);
        } else if (action.ask === "rename") {
          overlays.askText({
            title: "Rename",
            label: "New name (letters, digits, and _)",
            value: action.name,
            accept: (text) => void client.call("br_rename_node", text),
          });
        } else if (action.ask === "group") {
          overlays.askText({
            title: "Move the selected beams to a group",
            label: "Group name (an existing group, or a new one such as \"backlighter\")",
            placeholder: "backlighter",
            accept: (text) => void client.call("br_set_cluster", text),
          });
        } else {
          overlays.askChoice({
            title: "Move into assembly",
            label: "Target assembly",
            choices: store.getState().properties.assemblyChoices ?? [],
            note: "The members keep their positions in space.",
            accept: (index) => void client.call("br_move_into_assembly", index),
          });
        }
      };
      const items = (lines: NodeMenuLine[]): MenuItem[] => lines.map((line) => (line === null ? null : { text: line.text, checked: line.checked, enabled: line.enabled, run: () => run(line.action) }));
      if (id === "") {
        const p = store.getState().properties;
        overlays.openMenu(x, y, items(viewMenu({ ortho: p.ortho ?? false, turntable: p.turntable ?? true, cutaway: p.cutaway ?? false })));
        return;
      }
      let flags = (await client.call("br_node_menu", id)) as number[];
      if (flags[10] !== 1) {
        await client.call("br_select", id);
        flags = (await client.call("br_node_menu", id)) as number[];
      }
      const p = store.getState().properties;
      overlays.openMenu(
        x,
        y,
        items(
          nodeMenu({
            id,
            flags,
            selectionCount: p.selectionCount ?? 0,
            displayLabels: p.displayLabels ?? [],
            pieceRoleLabels: p.pieceRoleLabels ?? [],
            triadSubject: p.triadSubject ?? "",
            triadPart: triadStore.getState().part,
          }),
        ),
      );
    },
    [session, overlays],
  );
}
