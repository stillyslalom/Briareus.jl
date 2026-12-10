import type { ReactNode } from "react";
import { useProperty } from "../session/session";
import { BeamPage, BeamsPage, TargetPage } from "./BeamPages";
import { Button, Buttons, EditedFieldScope, Info, Note, useCall } from "./controls";
import { AssemblyPage, ComponentPage, FramePage, FramesPage, PartPage, WindowPage } from "./PartPages";
import { ClearancePage, DrivePage, OptimizePage, SweepPage, TalisPage } from "./TaskPages";

interface Page {
  title: string;
  /** The Help topic that introduces the page. */
  help: string;
  body: ReactNode;
}

const TASK_TITLES: Record<string, string> = {
  drive: "Drive",
  optimize: "Pointing optimization",
  clearance: "Beam clearance",
  sweep: "Placement sweep",
  talis: "TaLIS rules",
};

const TASK_PAGES: Record<string, () => ReactNode> = {
  drive: DrivePage,
  optimize: OptimizePage,
  clearance: ClearancePage,
  sweep: SweepPage,
  talis: TalisPage,
};

/**
 * The page of a selection. `kind` and `key` are the presenter's selection kind and key,
 * and `title` is the presenter's title for a named node. Returns `null` when nothing is
 * selected and for a kind without a page.
 */
export function pageOf(kind: string, key: string, title: string): Page | null {
  switch (kind) {
    case "target":
      return { title: "Target", help: "target.new", body: <TargetPage /> };
    case "comp":
      return { title, help: "component.intro", body: <ComponentPage /> };
    case "window":
      return { title, help: "part.windows", body: <WindowPage /> };
    case "part":
      return { title, help: "part.placement", body: <PartPage /> };
    case "assembly":
      return { title, help: "assembly.intro", body: <AssemblyPage /> };
    case "frame":
      return { title, help: "frames.intro", body: <FramePage /> };
    case "frames":
      return { title: "Frames", help: "frames.intro", body: <FramesPage /> };
    case "beams":
      return { title: "Beams", help: "beams.intro", body: <BeamsPage /> };
    case "group":
    case "quad":
    case "beam":
      return { title, help: "beams.nodes", body: <BeamPage /> };
    case "task": {
      const taskTitle = TASK_TITLES[key];
      const TaskPage = TASK_PAGES[key];
      return taskTitle === undefined || TaskPage === undefined ? null : { title: taskTitle, help: `${key}.intro`, body: <TaskPage /> };
    }
    default:
      return null;
  }
}

/** The pane content without a selection: the summaries and buttons for the two pages that every design has. */
function NoSelection() {
  const call = useCall();
  const target = useProperty("targetSummary") ?? "";
  const beams = useProperty("beamsSummary") ?? "";
  return (
    <>
      <Note text={target} />
      <Note text={beams} />
      <Buttons>
        <Button text="Target" tip="Mesh settings and part insertion" onClick={() => call("br_select", "target")} />
        <Button text="Beams" tip="Facility, presets, and beam drawing" onClick={() => call("br_select", "beams")} />
      </Buttons>
    </>
  );
}

/** The Properties pane: a title for the selection, and the selection's page. */
export function Inspector() {
  const kind = useProperty("selKind") ?? "";
  const key = useProperty("selKey") ?? "";
  const title = useProperty("selTitle") ?? "";
  const page = pageOf(kind, key, title);
  return (
    <div className="inspector">
      <h2>
        <span>{page === null ? "Nothing selected" : page.title}</span>
        <Info topic={page === null ? "start.select" : page.help} />
      </h2>
      {page === null ? <NoSelection /> : <EditedFieldScope page={`${kind}:${key}`}>{page.body}</EditedFieldScope>}
    </div>
  );
}
