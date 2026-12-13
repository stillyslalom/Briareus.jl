// The parts of a Properties page: collapsible sections, and rows that each contain a
// label, control, and unit. A row is a two-column grid, and a unit that does not fit beside its box
// wraps under it, so no text and no box is clipped at the pane's smallest width.

import { hint, has } from "../help/entries";
import { createContext, useCallback, useContext, useEffect, useId, useMemo, useState, type Dispatch, type ReactNode, type SetStateAction, type SyntheticEvent } from "react";
import type { CommandName, Commands } from "../protocol";
import { openHelp } from "../help/help";
import { EditBox } from "../panels/EditBox";
import { useFlag } from "../prefs";
import { useSession } from "../session/session";

/** Run a `br_*` command without waiting for its reply. */
export type Call = <K extends CommandName>(name: K, ...args: Commands[K]) => void;

export function useCall(): Call {
  const { client } = useSession();
  return useCallback<Call>((name, ...args) => void client.call(name, ...args).catch(() => undefined), [client]);
}

/**
 * An ⓘ beside a heading or a control. A hover shows the topic's one-line hint, or `tip`
 * when given, and a click opens the Help window at the topic.
 */
export function Info({ topic, tip }: { topic: string; tip?: string }) {
  const known = has(topic);
  const text = tip ?? hint(topic);
  if (!known && text === "") return null;
  return (
    <button type="button" className="info" title={known ? `${text}\nClick for Help` : text} aria-label={`Help: ${text}`} onClick={() => known && openHelp(topic)}>
      ⓘ
    </button>
  );
}

/** The text shown in place of a value that differs among the selected parts. The presenter's field rows use the same text. */
export const MIXED = "mixed";

/**
 * A collapsible section of a page. `id` identifies the section's stored state, so a section
 * stays collapsed for every selection that shows it. `actions` contains the compact
 * heading buttons. With `collapsed`, the section is closed until it is first opened.
 */
export function Section({ id, title, help, actions, collapsed, children }: { id: string; title: string; help?: string; actions?: ReactNode; collapsed?: boolean; children: ReactNode }) {
  const [open, setOpen] = useFlag(`section.${id}`, collapsed !== true);
  const body = useId();
  return (
    <section className="inspector-section">
      <header>
        <button type="button" className="section-toggle" aria-expanded={open} aria-controls={body} onClick={() => setOpen(!open)}>
          <svg viewBox="0 0 12 12" width="10" height="10" aria-hidden="true" style={{ transform: open ? "rotate(90deg)" : undefined }}>
            <path d="M4.5 2.5 8 6 4.5 9.5" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          {title}
        </button>
        {help !== undefined && <Info topic={help} />}
        {actions !== undefined && <span className="section-actions">{actions}</span>}
      </header>
      {open && (
        <div className="section-body" id={body}>
          {children}
        </div>
      )}
    </section>
  );
}

/**
 * A row with the label, then the control with its unit. With `fit`, the control retains the
 * width of its content, and it moves under the label when the two do not fit on one
 * line. A list uses this, so the pane never cuts the chosen entry short.
 */
export function Row({ label, tip, unit, help, fit, children }: { label: ReactNode; tip?: string; unit?: string; help?: string; fit?: boolean; children: ReactNode }) {
  return (
    <div className="row" title={tip}>
      <span className="row-label">
        {label}
        {help !== undefined && <Info topic={help} />}
      </span>
      <span className={fit === true ? "row-value fit" : "row-value"}>
        {children}
        {unit !== undefined && unit !== "" && <span className="row-unit">{unit}</span>}
      </span>
    </div>
  );
}

/**
 * This context stores the page's error and the last edited text row. Each page passes its
 * error to `ErrorText`. The error is drawn under the edited row, or at the bottom of the
 * pane when no row has been edited since the last click on another control.
 */
export interface EditedField {
  /** This field is the last edited text row's `useId`, or `null` when no row is claimed. */
  row: string | null;
  setRow: (row: string | null) => void;
  error: string;
  setError: Dispatch<SetStateAction<string>>;
}

export const EditedFieldContext = createContext<EditedField | null>(null);

/**
 * Track the edited text row and the page's error for the rows in `children`. The claim is
 * released after a click or a change on any control other than a text box, so an error
 * caused by a button is shown at the bottom of the pane. The claim is also released when
 * `page`, the selection, changes.
 */
export function EditedFieldScope({ page, children }: { page: string; children: ReactNode }) {
  const [row, setRow] = useState<string | null>(null);
  const [error, setError] = useState("");
  useEffect(() => setRow(null), [page]);
  const release = (event: SyntheticEvent) => {
    const target = event.target as HTMLElement;
    if (!(target instanceof HTMLInputElement && target.type === "text")) setRow(null);
  };
  const value = useMemo(() => ({ row, setRow, error, setError }), [row, error]);
  return (
    <EditedFieldContext.Provider value={value}>
      <div className="edited-field-scope" onClickCapture={release} onChangeCapture={release}>
        {children}
      </div>
    </EditedFieldContext.Provider>
  );
}

/**
 * A row with a text box for a value that the presenter formats and parses. A rejected edit's
 * error is shown under the row. An empty box shows `placeholder` in gray.
 */
export function TextRow({ label, value, unit, tip, help, disabled, placeholder, onCommit }: { label: ReactNode; value: string; unit?: string; tip?: string; help?: string; disabled?: boolean; placeholder?: string; onCommit: (text: string) => void }) {
  const id = useId();
  const edited = useContext(EditedFieldContext);
  const commit = (text: string) => {
    edited?.setRow(id);
    onCommit(text);
  };
  const error = edited !== null && edited.row === id ? edited.error : "";
  return (
    <>
      <Row label={label} tip={tip} unit={unit} help={help}>
        <EditBox value={value} onCommit={commit} disabled={disabled} placeholder={placeholder === "" ? undefined : placeholder} />
      </Row>
      {error !== "" && (
        <p className="note error-text field-error" role="alert">
          {error}
        </p>
      )}
    </>
  );
}

export interface Option {
  value: string;
  text: string;
  disabled?: boolean;
}

/** The options of a choice by index: the values are "0", "1", and so on. */
export function indexOptions(labels: readonly string[], allowed?: readonly boolean[]): Option[] {
  return labels.map((text, k) => ({ value: String(k), text, disabled: allowed !== undefined && allowed[k] === false }));
}

/**
 * A drop-down list. A `value` that is not among the options shows `placeholder`, as for
 * a selection whose members differ.
 */
export function Choice({ options, value, placeholder, tip, disabled, className, onPick }: { options: readonly Option[]; value: string; placeholder?: string; tip?: string; disabled?: boolean; className?: string; onPick: (value: string, index: number) => void }) {
  const known = options.some((option) => option.value === value);
  return (
    <select
      className={className}
      value={known ? value : ""}
      title={tip}
      disabled={disabled}
      onChange={(event) => {
        const index = options.findIndex((option) => option.value === event.target.value);
        if (index >= 0) onPick(options[index].value, index);
      }}
    >
      {!known && (
        <option value="" disabled>
          {placeholder ?? ""}
        </option>
      )}
      {options.map((option) => (
        <option key={option.value} value={option.value} disabled={option.disabled}>
          {option.text}
        </option>
      ))}
    </select>
  );
}

export function ChoiceRow({ label, help, tip, ...choice }: { label: ReactNode; help?: string; tip?: string; options: readonly Option[]; value: string; placeholder?: string; disabled?: boolean; onPick: (value: string, index: number) => void }) {
  return (
    <Row label={label} tip={tip} help={help} fit>
      <Choice {...choice} tip={tip} />
    </Row>
  );
}

/**
 * A check box whose label wraps to the pane's width. With `mixed`, the box is drawn in the
 * indeterminate state, for a setting that differs among the selected parts. A click then
 * checks the box.
 */
export function CheckRow({ label, checked, mixed, tip, help, disabled, onToggle }: { label: ReactNode; checked: boolean; mixed?: boolean; tip?: string; help?: string; disabled?: boolean; onToggle: (on: boolean) => void }) {
  const indeterminate = mixed === true;
  return (
    <div className="check-row" title={tip}>
      <label>
        <input
          type="checkbox"
          checked={checked && !indeterminate}
          ref={(input) => {
            if (input !== null) input.indeterminate = indeterminate;
          }}
          disabled={disabled}
          onChange={(event) => onToggle(indeterminate || event.target.checked)}
        />
        <span>{label}</span>
      </label>
      {help !== undefined && <Info topic={help} />}
    </div>
  );
}

/** A short status line, such as a summary or an outcome. An empty text shows nothing. */
export function Note({ text, tip, tone, help }: { text: string; tip?: string; tone?: "warning"; help?: string }) {
  if (text === "") return null;
  return (
    <p className={tone === "warning" ? "note warning-text" : "note"} title={tip}>
      {text}
      {help !== undefined && <Info topic={help} />}
    </p>
  );
}

/**
 * Show a page's error. Inside an `EditedFieldScope`, the error is shown under the edited
 * text row when a row is claimed. Otherwise, it is shown on a line that remains visible at
 * the bottom of the pane.
 */
export function ErrorText({ text }: { text: string }) {
  const edited = useContext(EditedFieldContext);
  const setError = edited?.setError;
  // On a page with two error lines, the nonempty one is reported.
  useEffect(() => {
    if (setError === undefined || text === "") return;
    setError(text);
    return () => setError((shown) => (shown === text ? "" : shown));
  }, [setError, text]);
  if (text === "" || (edited !== null && edited.row !== null)) return null;
  return (
    <p className={edited === null ? "note error-text" : "note error-text sticky-error"} role="alert">
      {text}
    </p>
  );
}

/** A strip of buttons that wraps to the pane's width. */
export function Buttons({ children }: { children: ReactNode }) {
  return <div className="buttons">{children}</div>;
}

export function Button({ text, tip, disabled, primary, onClick }: { text: string; tip?: string; disabled?: boolean; primary?: boolean; onClick: () => void }) {
  return (
    <button type="button" className={primary === true ? "primary" : undefined} title={tip} disabled={disabled} onClick={onClick}>
      {text}
    </button>
  );
}
