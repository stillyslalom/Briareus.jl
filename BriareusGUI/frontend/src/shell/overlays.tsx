// The window's transient layers: the context menu and the small dialogs that a menu
// command opens. One provider holds them, so the model tree and the 3D view open the
// same menu.

import { createContext, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react";

/** One line of a menu. `null` is a separator. */
export type MenuItem = null | {
  text: string;
  run: () => void;
  /** A check mark, for a line that switches a state. Leave it out for a plain command. */
  checked?: boolean;
  enabled?: boolean;
};

/** A dialog that asks for one line of text. */
export interface TextPrompt {
  title: string;
  label: string;
  value?: string;
  placeholder?: string;
  accept: (text: string) => void;
}

/** A dialog that asks for one of several choices. `accept` receives the choice's index. */
export interface ChoicePrompt {
  title: string;
  label: string;
  choices: readonly string[];
  note?: string;
  accept: (index: number) => void;
}

export interface Overlays {
  openMenu(x: number, y: number, items: readonly MenuItem[]): void;
  askText(prompt: TextPrompt): void;
  askChoice(prompt: ChoicePrompt): void;
}

const OverlayContext = createContext<Overlays | null>(null);

export function useOverlays(): Overlays {
  const overlays = useContext(OverlayContext);
  if (overlays === null) throw new Error("no overlay provider");
  return overlays;
}

/**
 * Drop the separators that separate nothing: a leading one, a trailing one, and one that
 * follows another.
 */
export function trimSeparators<T>(items: readonly (T | null)[]): (T | null)[] {
  const out: (T | null)[] = [];
  for (const item of items) {
    if (item === null && (out.length === 0 || out[out.length - 1] === null)) continue;
    out.push(item);
  }
  if (out.length > 0 && out[out.length - 1] === null) out.pop();
  return out;
}

interface OpenMenu {
  x: number;
  y: number;
  items: (MenuItem | null)[];
}

function Menu({ menu, close }: { menu: OpenMenu; close: () => void }) {
  const box = useRef<HTMLDivElement>(null);
  const [position, setPosition] = useState({ left: menu.x, top: menu.y });
  // Keep the menu inside the window: a menu opened near the right or bottom edge moves in.
  useLayoutEffect(() => {
    const size = box.current?.getBoundingClientRect();
    if (size === undefined) return;
    setPosition({
      left: Math.max(0, Math.min(menu.x, window.innerWidth - size.width - 4)),
      top: Math.max(0, Math.min(menu.y, window.innerHeight - size.height - 4)),
    });
  }, [menu]);
  useEffect(() => {
    const onDown = (event: PointerEvent) => {
      if (box.current !== null && !box.current.contains(event.target as Node)) close();
    };
    // Escape closes the menu and goes no further, so it does not also clear the selection.
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      event.stopPropagation();
      event.preventDefault();
      close();
    };
    window.addEventListener("pointerdown", onDown, true);
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("blur", close);
    window.addEventListener("resize", close);
    return () => {
      window.removeEventListener("pointerdown", onDown, true);
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("blur", close);
      window.removeEventListener("resize", close);
    };
  }, [close]);
  return (
    <div className="menu" role="menu" ref={box} style={position} onContextMenu={(event) => event.preventDefault()}>
      {menu.items.map((item, index) =>
        item === null ? (
          <div key={index} className="menu-separator" role="separator" />
        ) : (
          <button
            key={index}
            role={item.checked === undefined ? "menuitem" : "menuitemcheckbox"}
            aria-checked={item.checked}
            disabled={item.enabled === false}
            onClick={() => {
              close();
              item.run();
            }}
          >
            <span className="menu-check">{item.checked === true ? "✓" : ""}</span>
            {item.text}
          </button>
        ),
      )}
    </div>
  );
}

function Dialog({ title, children, accept, close }: { title: string; children: ReactNode; accept: () => void; close: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    dialog.current?.showModal();
  }, []);
  return (
    <dialog className="dialog" ref={dialog} onClose={close}>
      <form
        method="dialog"
        onSubmit={(event) => {
          event.preventDefault();
          accept();
          close();
        }}
      >
        <h2>{title}</h2>
        {children}
        <div className="dialog-buttons">
          <button type="button" onClick={close}>
            Cancel
          </button>
          <button type="submit" className="primary">
            OK
          </button>
        </div>
      </form>
    </dialog>
  );
}

function TextDialog({ prompt, close }: { prompt: TextPrompt; close: () => void }) {
  const [text, setText] = useState(prompt.value ?? "");
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => {
    input.current?.focus();
    input.current?.select();
  }, []);
  const accept = () => {
    if (text.trim() !== "") prompt.accept(text.trim());
  };
  return (
    <Dialog title={prompt.title} accept={accept} close={close}>
      <label>
        {prompt.label}
        <input ref={input} value={text} placeholder={prompt.placeholder} onChange={(event) => setText(event.target.value)} />
      </label>
    </Dialog>
  );
}

function ChoiceDialog({ prompt, close }: { prompt: ChoicePrompt; close: () => void }) {
  const [index, setIndex] = useState(0);
  return (
    <Dialog title={prompt.title} accept={() => prompt.accept(index)} close={close}>
      <label>
        {prompt.label}
        <select value={index} onChange={(event) => setIndex(Number(event.target.value))}>
          {prompt.choices.map((choice, k) => (
            <option key={k} value={k}>
              {choice}
            </option>
          ))}
        </select>
      </label>
      {prompt.note !== undefined && <p className="muted">{prompt.note}</p>}
    </Dialog>
  );
}

export function OverlayProvider({ children }: { children: ReactNode }) {
  const [menu, setMenu] = useState<OpenMenu | null>(null);
  const [text, setText] = useState<TextPrompt | null>(null);
  const [choice, setChoice] = useState<ChoicePrompt | null>(null);
  const closeMenu = useCallback(() => setMenu(null), []);
  const overlays = useMemo<Overlays>(
    () => ({
      openMenu(x, y, items) {
        const trimmed = trimSeparators(items);
        setMenu(trimmed.length === 0 ? null : { x, y, items: trimmed });
      },
      askText: setText,
      askChoice: setChoice,
    }),
    [],
  );
  return (
    <OverlayContext.Provider value={overlays}>
      {children}
      {menu !== null && <Menu menu={menu} close={closeMenu} />}
      {text !== null && <TextDialog prompt={text} close={() => setText(null)} />}
      {choice !== null && <ChoiceDialog prompt={choice} close={() => setChoice(null)} />}
    </OverlayContext.Provider>
  );
}
