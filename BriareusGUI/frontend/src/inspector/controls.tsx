// The parts of a Properties page: collapsible sections, and rows with a label, a control,
// and a unit. A row is a two-column grid, and a unit that does not fit beside its box
// wraps under it, so no text and no box is clipped at the pane's smallest width.

import { hint, has } from "../help/entries";
import { useCallback, useId, type ReactNode } from "react";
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
 * when given, and a click opens the Help panel at the topic.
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

/**
 * A collapsible section of a page. `id` names the section's stored state, so a section
 * stays collapsed for every selection that shows it. `actions` holds the compact buttons
 * of the heading.
 */
export function Section({ id, title, help, actions, children }: { id: string; title: string; help?: string; actions?: ReactNode; children: ReactNode }) {
  const [open, setOpen] = useFlag(`section.${id}`, true);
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
 * A row: the label, then the control with its unit. With `fit`, the control keeps the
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

/** A row with a text box for a value that the presenter formats and parses. */
export function TextRow({ label, value, unit, tip, help, disabled, onCommit }: { label: ReactNode; value: string; unit?: string; tip?: string; help?: string; disabled?: boolean; onCommit: (text: string) => void }) {
  return (
    <Row label={label} tip={tip} unit={unit} help={help}>
      <EditBox value={value} onCommit={onCommit} disabled={disabled} />
    </Row>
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

/** A check box whose label wraps to the pane's width. */
export function CheckRow({ label, checked, tip, help, disabled, onToggle }: { label: ReactNode; checked: boolean; tip?: string; help?: string; disabled?: boolean; onToggle: (on: boolean) => void }) {
  return (
    <div className="check-row" title={tip}>
      <label>
        <input type="checkbox" checked={checked} disabled={disabled} onChange={(event) => onToggle(event.target.checked)} />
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

export function ErrorText({ text }: { text: string }) {
  return text === "" ? null : <p className="note error-text">{text}</p>;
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
