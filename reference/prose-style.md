# Prose Style Guide

This guide applies to all user-facing text: `README.md`, `BriareusGUI/README.md`,
Documenter pages in `docs/src/`, Literate tutorials in `docs/literate/*.jl`, public
docstrings in `src/`, and GUI Help topics, tooltips, error messages, status lines, and
labels. Sections 2, 3, and 6–10 also apply to internal repository text (code comments,
test names, research notes, and commit messages).

Older text in the repository often breaks these rules. Follow this guide when writing new
text, and do not imitate surrounding sentences.

## Target voice

Write like a clear, unhurried *Physics of Plasmas* methods section or standard Julia
package documentation. Aim for direct technical English—avoid both marketing language
("seamless", "comprehensive", "robust", "leverage") and affected, telegraphic terseness.
Clarity beats word-count compression.

## Structure rules (first pass)

### 1. Paragraph shape and lists
Keep paragraphs cohesive at 3–5 sentences (roughly 60–110 words). Group related caveats
into one paragraph rather than strings of 1–2 sentence stubs, or use a bullet list for
four or more independent items. Keep table cells concise and move multi-sentence caveats
below the table.

- **Keep sibling bullets grammatically parallel.** Do not mix imperatives, passives, and
  declaratives in the same list, and do not repeat the package name as the subject of
  consecutive bullets.
- **Leave a blank line before every list** (a bare `#` line in Literate `.jl` files), or
  Julia's `Markdown` parser merges `- ` into the preceding paragraph.
- **Skip counting lead-ins** such as "extends this core in three directions:". Introduce
  the list directly or rely on the heading.

### 2. One main idea per sentence, with natural cadence
Split any sentence with more than two clauses, a chain of semicolons, or more than one
parenthetical aside. Never put a colon, a semicolon, or a multi-part definition inside
parentheses (`(projected along the beam; 0 mm² on flat faces)`, `(triad_moves: ...)`);
promote real caveats to separate sentences and restrict parentheticals to brief glosses,
units, or short example lists. Vary sentence length so paragraphs do not turn into
staccato Subject–Verb–Object strings.

### 3. Write complete clauses
Start sections, paragraphs, and docstrings with complete sentences, not verbless
fragments, and repeat the verb rather than gapping it out.

- **No fragment-plus-colon openings in prose.** Write "The triad is drawn at the part
  origin", not "Where the triad is drawn: at the part origin". Short UI labels
  (`Status: ready`) are exempt.
- **No dropped nouns after a possessive.** Write "a user frame's name or a part's name"
  and "the port's axis", not "a user frame's or a part's name" or "its port's".
- **No gapped verbs.** Write "Parts use `PART_COLORS`, and beam groups use
  `GROUP_COLORS`", not "Parts use `PART_COLORS`, beam groups `GROUP_COLORS`".
- **No `else` as a conjunction, no `for no Y`, and no dangling `since`.** Write "the
  chosen frame, or the chamber otherwise", "`false` without a cavity", and "Inputs changed
  since last run"—not "else the chamber's", "`false` for no cavity", or "Inputs changed
  since".
- **Use prescriptive validation errors.** Write `"axis must be :x, :y, or :z"` and
  `"missing pinhole diameter"`, not declarative `"an axis is :x, :y or :z"` or a bare
  noun fragment `"the pinhole's diameter"`. Write `"different beams from"`, not
  `"other beams than"`.

### 4. Make the actor clear without first- or second-person pronouns
Keep user-facing prose free of "we", "us", "our", "you", and "your", without hiding the
actor in awkward passives.

- **Software behavior:** active verb with the function, type, or tool as subject
  ("`solve` computes the gray diffuse radiosity").
- **User actions and traps:** direct imperatives ("Divide a 1ω NIF detuning by 3 before
  passing it to `Beam`").
- **Passive voice:** use only when the actor is genuinely irrelevant ("View factors are
  cached per target and port layout").

### 5. Keep user docs self-contained and current
- **No internal file pointers.** Never cite `reference/notes/`, `reference/research-notes.md`,
  `reference/ROADMAP.md`, `reference/*-design.md`, or quoted internal headings in
  user-facing prose. Pull needed findings and primary paper citations into published docs,
  or state plainly that a value is an engineering default.
- **No refactor archaeology.** Describe how the package works today; cut leftovers like
  "(earlier profile)" or "the table this law replaced". Flag any intentionally dropped
  stale numerical claim in a summary.
- **No machine-specific timings.** Omit fragile numbers like `(1.6 s)`; state an order of
  magnitude ("a few seconds on a desktop") when runtime matters.

## Phrasing rules (second pass)

### 6. Eliminate `of`-chains and `that of` / `those of`
Prefer idiomatic noun compounds ("beam axis", "capsule-flux P2", "target BVH") or a plain
possessive ("the window's screen type"). Never chain `the X of the Y of the Z`, and
replace `that of` / `those of` by repeating or compounding the noun.

### 7. Use standard technical verbs
- **No mind or body verbs for software.** Software does not ask, say, decide, think, want,
  care, refuse, believe, see, or swallow.
- **No folksy container verbs for inanimate objects.** Do not make a file, layer, list,
  table, tooltip, diagnostic, or quantity `hold`, `name`, `keep`, `take`, `give`, `get`,
  or `land` ("this file holds", "the tooltip gives the range", "the power lands on the
  wall", "faces get no elements"). Use plain states (`is stored in`, `contains`, `shows`,
  `specifies`, `receives`, `is deposited on`). Standard academic verbs for figures and
  tables ("Table 1 shows") are fine.
- **No folksy monosyllables or quaint idioms.** Avoid `takes out`, `gives back`,
  `hands to`, `leaves dark`, `hits nothing`, `leaves out`, `go up`, `stays` (for
  `remains`), `follows` (for `models`/`tracks`), `about TCC` (use `centered at TCC`),
  `at once`, `by eye`, `as one edit`, `alike`, `meanwhile`, and clipped `alone`. Use
  ordinary technical verbs: *computes, returns, removes, deletes, applies, deposits,
  stores, tracks, excludes, restores, updates, rejects, increases, remains*.

### 8. Keep relative clauses natural
Keep `that` whenever dropping it creates a garden-path clause ("choose the object that the
line of sight crosses"). Avoid stranded prepositions or auxiliaries ("the frame it is
placed in", "from a surface that does", "Differs from the directory definition in:") and
nominal `what` clauses ("What a row of the table is" → "Row grouping").

### 9. Mechanical rules
- **American spelling** everywhere, including comments and data headers.
- **Serial (Oxford) commas** in lists of three or more items (`a, b, and c`).
- **No space before `%`** (`0.5%`, including formatted output strings).
- **Banned phrases:** any emphatic `own` (`its own`, `their own`, `'s own`—drop it or
  write `separate`, `individual`, or `per-part`); doubled-noun idioms (`bit for bit`,
  `vertex for vertex`); `alike`, `at once`, and `as one` / `as one edit`.
- **No arrows in running prose:** write `from i to j`. Keep `→` inside math, code,
  tables, and program output.

### 10. One determiner per list
In lists of three or more items (inline or bulleted), do not repeat `the`, `a`/`an`,
`its`, `their`, `each`, or `this` on every item ("the wall, the cap, and the LEH" → "the
wall, cap, and LEH"; "a number, a string, or a short list" → "numbers, strings, or short
lists"). For pairs, keep both articles when omitting the second sounds clipped ("the
walls and the capsule") and drop the second for tight units ("the name and value").

## GUI copy

GUI text—labels, menus, tooltips, status lines, table notes, and core `ArgumentError` or
report strings surfaced in the UI—follows the rules above plus five UI-specific rules:

- **Do not pack multiple facts into one semicolon or colon chain.** Use short separate
  sentences (periods) in status bars and table notes, newlines (`\n`) in multi-line
  tooltips and focus panes, and omit facts already shown by adjacent columns or chips (do
  not append `: TaLIS additional review` when the Status column already shows `review`).
- **Keep control labels and unit columns bare.** Put explanations in tooltips, not in
  parentheses on checkbox labels (`Beam clearance`, not
  `Beam clearance (the clearance check's components, envelope, and errors)`) or unit
  fields.
- **Drop stiff definite articles on UI labels, menus, and buttons.** Write
  `Color target by`, `Show keep-out map`, `Auto-fit range`, and `Export plot data`—not
  `Color the target by` or `Fit the range to the drawn values`.
- **Keep Julia API syntax out of strings that reach the GUI.** Core notes and
  `ArgumentError`s shown in the UI must use domain terms—never raw symbols
  (`management_1w`, `omega1 = false`), tuple constructors (`(:dimpled, r, half_side)`),
  internal function names (`(orient_mesh)`), or `"pass it as a keyword"`.
- **Do not chain `; click to ...` onto existing tooltips.** Place secondary interaction
  hints on a separate line (`\nClick to sort (display only)`).

## Before and after

### `of`-chains and stacked clauses
- **Before:** The least fraction of the power of a beam on the foil drops from 95.62% at
  no shift to 63.50% at +2 mm.
- **After:** The minimum beam power fraction captured by the foil drops from 95.62% at
  zero shift to 63.50% at +2 mm.

- **Before:** `view_factors` computes occlusion-aware view factors (the exact
  point-to-polygon kernel near the emitter, adaptive toward shared edges; about 0.4 s for
  a 3,000-element hohlraum), and `solve` the gray diffuse radiosity.
- **After:** `view_factors` computes occluded view factors using an exact point-to-polygon
  kernel near the emitter and adaptive quadrature along shared edges. `solve` then
  computes the gray diffuse radiosity.

### Ambiguous passives and folksy verbs
- **Before:** A NIF detuning quoted at 1ω is divided by 3 before it is passed.
- **After:** Divide a 1ω NIF detuning by 3 before passing it to `Beam`.

- **Before:** The retune takes the mode 1 out at every time and gives back the drive the
  ceiling took.
- **After:** Retuning removes the mode-1 asymmetry at every time step and restores the
  drive lost to the power ceiling.

- **Before:** The coloring layer names the mode that it shows.
- **After:** The coloring layer's `mode` is the color mode drawn on the body.

### GUI copy and core-to-GUI notes
- **Before:** CAD mesh, excluding the faces that scatter by their curvature; specular 1ω
  reflection within 20.0° of an open quad from 67.1 of the 70.4 mm² of lit specular
  surface in the footprint (projected along the beam; 0 mm² on flat faces), 9.2% of the
  beam's 1ω light: TaLIS additional review, may not be allowed
- **After:** CAD mesh (curved scattering faces excluded). Specular 1ω reflection falls
  within 20° of an open quad from 67.1 of 70.4 mm² projected lit area (0 mm² flat),
  intercepting 9.2% of beam 1ω power.

- **Before:** Sphere of 50 mm about TCC: 45.2% open, 30.1% with more than 1 mm of margin;
  the target shadows keep-outs over 10.0%, leaving 5.0% more open; widest margin 12.3 mm
  at θ 90°, φ 45°; 48 beams, 2 lines of sight
- **After:** Sphere (radius 50 mm, centered at TCC): 45.2% open (30.1% with >1 mm margin).
  Target shadows keep-outs over 10.0% (+5.0% open). Widest margin 12.3 mm at θ 90°,
  φ 45°. 48 beams, 2 lines of sight.

- **Before:**
  - `Fit the range to the drawn values`
  - `Cannot be built: the pinhole's diameter`
  - `diagnostic "d" does not give center: pass it as a keyword`
- **After:**
  - `Auto-fit range`
  - `Cannot be built: missing pinhole diameter`
  - `diagnostic "d" does not specify a fixed center point`

## Two-pass editing procedure

Rewrite structurally rather than patching individual tokens in place:

1. **Pass 1 — Structure and content:** fix paragraph lengths, parallelize lists, convert
   ambiguous passives to imperatives or active subjects, remove internal note pointers,
   and break up overstuffed GUI strings.
2. **Pass 2 — Sentences and wording:** rewrite sentences from meaning—removing
   `of`-chains, gapped verbs, folksy verbs, repeated determiners, and colons or semicolons
   inside parentheses.
3. **Verification:** preserve every technical fact, physical distinction, numerical value,
   unit, equation, citation, code block, and `@ref` link (edit tutorials in
   `docs/literate/*.jl`, never generated `docs/src/tutorials/*.md`). Run
   `julia --project=. test/docrefs.jl` and `julia dev/prose/lint.jl <files>`.
