import { pageOf, pages } from "./entries";
import { useEffect, useRef, useState } from "react";
import { useStore } from "zustand";
import { helpStore, searchHelp } from "./help";
import { Markdown } from "./markdown";

/**
 * The content of the Help window, with the pages on the left and the topics of one page on
 * the right. The search box lists the topics of every page that contain its words. A
 * request for a topic shows the topic's page and scrolls to the topic. The main window
 * shows the same content in a floating panel when the Help window cannot open.
 */
export function HelpPanel() {
  const topic = useStore(helpStore, (state) => state.topic);
  const request = useStore(helpStore, (state) => state.request);
  const [page, setPage] = useState(() => pageOf(topic));
  const [marked, setMarked] = useState(topic);
  const [query, setQuery] = useState("");
  const topics = useRef<HTMLDivElement>(null);

  useEffect(() => {
    setQuery("");
    setPage(pageOf(topic));
    setMarked(topic);
  }, [topic, request]);

  // Scroll to the marked topic once its page is drawn.
  useEffect(() => {
    if (marked === "" || query.trim() !== "") return;
    const entry = topics.current?.querySelector(`[data-topic="${CSS.escape(marked)}"]`);
    if (entry === null || entry === undefined) topics.current?.scrollTo({ top: 0 });
    else entry.scrollIntoView({ block: "start" });
  }, [marked, page, request, query]);

  const found = searchHelp(query);
  const searching = query.trim() !== "";
  const shown = searching ? found.map(({ item, page: title }) => ({ item, title: `${title} ▸ ${item.title}` })) : pages[page].items.map((item) => ({ item, title: item.title }));
  return (
    <div className="help">
      <nav className="help-pages">
        <input type="search" placeholder="Search Help" value={query} onChange={(event) => setQuery(event.target.value)} />
        {pages.map((entry, k) => (
          <button
            key={entry.key}
            className={!searching && k === page ? "current" : undefined}
            onClick={() => {
              setQuery("");
              setPage(k);
              setMarked("");
            }}
          >
            {entry.title}
          </button>
        ))}
      </nav>
      <div className="help-topics" ref={topics}>
        {searching && found.length === 0 && <p className="muted">No topics match the search.</p>}
        {shown.map(({ item, title }) => (
          <section key={item.key} data-topic={item.key} className={!searching && item.key === marked ? "marked" : undefined}>
            <h3>{title}</h3>
            <Markdown text={item.text} />
          </section>
        ))}
      </div>
    </div>
  );
}
