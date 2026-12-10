# Prose Style Guide

This guide applies to all user-facing text: `README.md`, `BriareusGUI/README.md`,
Documenter pages in `docs/src/`, Literate tutorials in `docs/literate/*.jl`, public
docstrings in `src/`, and GUI Help topics, tooltips, error messages, and labels.
Sections 2, 3, and 6–10 also apply to internal repository text, including code comments,
test names, research notes, and commit messages.

Much of the older text in the repository breaks these rules. Follow this guide when
writing new text, and do not imitate the sentences around an edit.

## Target voice

Write like a clear, unhurried *Physics of Plasmas* methods section or standard Julia
package documentation. Aim for direct, readable technical English. Avoid both marketing
language ("seamless", "comprehensive", "robust", "leverage") and affected, telegraphic
terseness. Clarity always beats word-count compression.

## Structure rules (first pass)

### 1. Paragraph shape and lists
Keep paragraphs cohesive at 3–5 sentences (roughly 60–110 words). Avoid both walls of
text and strings of 1–2 sentence micro-paragraphs: group related caveats into one
paragraph, or use a bullet list when presenting four or more independent items (such as
limitations, CLI subcommands, or UI features). Keep table cells concise and move
multi-sentence caveats below the table.

When writing lists:
- **Keep sibling bullets grammatically parallel.** Do not mix imperatives ("Build…"),
  passives ("…are integrated"), and declaratives ("Briareus computes…") in the same list.
- **Avoid repeating the package name** ("Briareus also…") as the subject of consecutive
  bullets.
- **Leave a blank line before every bullet or numbered list** (a bare `#` line in
  Literate `.jl` files), because Julia's `Markdown` parser otherwise treats `- ` as a
  paragraph continuation.
- **Skip formulaic counting lead-ins** such as "extends this core in three directions:" or
  "checks its results against four kinds of reference:". Introduce the list directly, or
  rely on the heading.

### 2. One main idea per sentence, with natural cadence
If a sentence has more than two clauses, a chain of semicolons, or more than one
parenthetical aside, split it into separate sentences. Avoid tucking caveats, formulas,
and cross-references into stacked parentheses; promote real caveats to a separate
sentence. Never put a colon or a multi-part definition inside parentheses ("(`triad_moves`:
the component names and a matrix ...)"); write it as a separate sentence. Keep
parentheticals to brief glosses, units, or short example lists.
Vary sentence length naturally so a paragraph does not turn into a staccato sequence of
identical short Subject–Verb–Object sentences.

### 3. Write complete clauses
Start sections, paragraphs, and docstrings with complete sentences, not verbless
fragments. Repeat the verb in parallel clauses rather than gapping it out.

- **No fragment-plus-colon openings in prose.** Do not open a docstring or paragraph
  comment with a noun phrase and a colon ("Where the triad is drawn: at the part origin,
  ..."). Write "Return the frame where the triad is drawn" or "The triad is drawn at the
  part origin". Short UI labels (`Status: ready`) are exempt.
- **No dropped nouns after a possessive.** Write "a user frame's name or a part's name",
  not "a user frame's or a part's name", and "the port's axis", not "its port's".
- **No gapped verbs.** Write "Parts use `PART_COLORS`, and beam groups use
  `GROUP_COLORS`", not "Parts use `PART_COLORS`, beam groups `GROUP_COLORS`".
- **No "else" as a conjunction.** Write "the chosen frame if the design has it, or the
  chamber otherwise", not "the chosen one while the design has it, else the chamber's".
- **No "for no Y".** Write "`false` when no cavity is present" or "`false` without a
  cavity", not "`false` for no cavity". The short form treats "no cavity" as a thing and
  can be misread: "an entry for no color" can mean an entry that names no color or the
  case in which no color is given.

### 4. Make the actor clear without using "we" or "you"
Keep user-facing prose free of first- and second-person pronouns ("we", "us", "our", "you",
"your"), but do not force instructions into the passive voice. Passive instructions hide
whether the user or the software performs the step.

- **Code behavior:** use an active verb with the function, type, or tool as subject
  ("`solve` computes the gray diffuse radiosity").
- **User actions, workflows, and traps:** use direct imperatives ("Divide a 1ω NIF
  detuning by 3 before passing it to `Beam`"; "Re-run `briareus --shortcut` after
  updating").
- **Passive voice:** reserve it for cases where the actor is genuinely irrelevant ("View
  factors are cached per target and port layout").

### 5. Keep user docs self-contained and current
User-facing documentation must be self-contained on the published docs site and GitHub.

- **No pointers to unpublished research notes or internal files.** Do not cite
  `reference/notes/`, `reference/research-notes.md`, `reference/ROADMAP.md`,
  `reference/*-design.md`, or quoted internal section headings (such as
  `(research notes, "...")` or `"To verify with real files at work"`) in user-facing
  prose. Either pull the relevant findings, justifications, and primary paper citations
  into the published docs (or developer docs, if contributor-facing), or remove the
  reference.
- **Cite primary sources directly.** When documenting a default or calibration, cite the
  published paper directly or state plainly that the value is an engineering default or a
  derived model.
- **No refactor archaeology.** Describe how the package works today. Cut historical
  leftovers such as "(earlier profile)", "the tabulated profile this law replaced", or
  "`insert_starter!` still adds...". If a numerical result or claim is cut because it
  belongs to a superseded implementation, flag the removal in your summary rather than
  dropping it silently.
- **No machine-specific timings.** Omit fragile timings like `(1.6 s)`. If runtime
  matters to a user, state an order of magnitude ("a few seconds on a desktop").

## Phrasing rules (second pass)

### 6. Eliminate `of`-chains and `that of` / `those of`
Prefer idiomatic noun compounds ("beam axis", "capsule-flux P2", "shortcut script",
"target BVH", "reference drive"). When a compound is awkward, a normal possessive ("the
window's screen type", "Qt's `qml` tool") reads far better than chaining `of` phrases.
Never write `the X of the Y of the Z`, and avoid `that of` / `those of` when repeating or
compounding the noun is clearer.

### 7. Use standard technical verbs
- **No mind or body verbs for software.** Software does not ask, say, decide, think, want,
  care, refuse, believe, or swallow.
- **No folksy container verbs for inanimate objects.** Do not make a file, layer, list,
  table, history, or quantity `hold`, `name`, `keep`, `take`, or `land` ("this file holds
  the rest", "the layer names the mode", "the history holds its wall flux", "the power
  lands on the wall"). Use a plain state ("is stored in", "contains", "is deposited on")
  or make a function the subject of a standard technical verb. Standard academic verbs
  for figures and tables ("Table 1 shows", "the plot displays") are fine.
- **No folksy monosyllables or quaint idioms.** Do not over-correct into strained plain
  words (`takes out`, `gives back`, `hands to`, `leaves dark`, `hits nothing`, `fits
  nothing`, `follows` for `models`/`tracks`, `steps back to take in`, `turns around`,
  `puts ... on`, `at once`, `by eye`, `to choose`, `as one edit`, `alike`, `meanwhile`,
  clipped `alone`).
- **Use ordinary technical verbs:** *computes, returns, removes, deletes, applies,
  deposits, stores, tracks, excludes, restores, updates, rejects, immediately,
  configurable, only*.

### 8. Keep relative clauses natural
Keep `that` whenever dropping it creates a garden-path clause ("the beams that the
workspace enables", or simpler, "enabled beams"). Avoid stranding prepositions or
auxiliaries at the end of a clause ("the instrument a definition is one configuration of",
"only `irradiance_norm` is", "the frame it is placed in"). Write "the part's parent frame"
instead. Avoid "what" clauses used as nouns ("What a row of the table is", "what the drag
does"); name the thing directly ("Row grouping", "the drag's effect").

### 9. Mechanical rules
- **American spelling** everywhere, including comments and data headers.
- **Serial (Oxford) commas** in lists of three or more items (`a, b, and c`).
- **No space before `%`** (`0.5%`, including in formatted output strings).
- **Banned phrases:**
  - `"its own"`, `"'s own"`, and every other emphatic `own`, such as `their own`,
    `my own`, `of its own`, and `on their own`. Drop the word, or write `separate`,
    `individual`, or `per-part`.
  - Doubled-noun idioms such as `bit for bit` and `vertex for vertex`. Write `matches`,
    `is unchanged`, or `at every vertex`.
  - `alike`, `at once`, and `as one` / `as one edit`. Write `both ... and ...`,
    `simultaneously`, `together`, or `as a single undoable edit`.
- **No arrows in running prose:** write `from i to j`. Keep `→` inside math, code, tables,
  and program output.

### 10. One determiner per list
In lists of three or more items, do not repeat the same article or determiner (`the`,
`a`/`an`, `its`, `their`, `each`, `this`) on every item ("the wall, the cap, and the LEH";
"a number, a string, or a short list"). Instead, use one of these forms:

- one determiner for the whole list: "the wall, cap, and LEH"
- plurals: "such as shields, stalks, and diagnostic snouts", or "numbers, strings, or short
  lists"
- a grouping noun: "every per-target result: TaLIS checks, clearance counts, and sweep
  results"
- bullets, for four or more items

The rule also applies to bulleted lists. Stacking items vertically does not remove the
repetition, so do not start every noun-phrase item with "the":

```
# Return, at the rim point `x` with tangent `t` (dx/dτ):
# - distance to the envelope
# - τ-slope of the Sampson part
# - axial position s and its τ-slope
```

For pairs, keep both articles when omitting the second sounds clipped or blurs two
distinct items ("the walls and the capsule", "a handle and an amount", "the angle between
the beam axis and the line of sight"). Drop the second article only when the pair forms a
tight unit ("the name and value"). Parallel clauses are not lists; use an article in each
clause ("A filled dot means on, and a ring means off").

## Before and after

These examples come from actual Briareus docs and show the level of rewriting expected.

### `of`-chains to compounds or natural possessives
- **Before:** The rendering code of the first frame on the screen type of the window comes
  from `precompile` signatures.
- **After:** Precompiled signatures cover the first-frame rendering path for the window's
  screen type.

- **Before:** The least fraction of the power of a beam on the foil drops from 95.62% at
  no shift to 63.50% at +2 mm.
- **After:** The minimum beam power fraction captured by the foil drops from 95.62% at
  zero shift to 63.50% at +2 mm.

- **Before:** Larger ones give back mode 1 for powers of the other quads within about 15%
  of those of the reference.
- **After:** Larger weights allow slightly more mode-1 residual while keeping the other
  quad powers within about 15% of the reference pulse.

### Ambiguous passives to imperatives or explicit subjects
- **Before:** A NIF detuning quoted at 1ω is divided by 3 before it is passed.
- **After:** Divide a 1ω NIF detuning by 3 before passing it to `Beam`.

- **Before:** The CBET model assumes uniform LEH plasma and full pairwise overlap; its
  unsaturated coupling overpredicts transfer, so it is calibrated with `calibrate_cbet`
  before its magnitudes are trusted.
- **After:** The CBET model assumes a uniform LEH plasma and full pairwise beam overlap.
  Its unsaturated coupling overpredicts transfer, so calibrate it with `calibrate_cbet`
  before relying on quantitative transfer magnitudes.

- **Before:** A cavity is looked for at the target center and at the center of each part
  that encloses it.
- **After:** Cavity detection searches from the target center and from the center of each
  enclosing part.

- **Before:** A shortcut runs a script that names the Qt libraries of the installed app
  for its splash, so `briareus --shortcut` is run again after an update.
- **After:** The desktop shortcut launches a script that points to the installed app's Qt
  libraries for the splash screen. Re-run `briareus --shortcut` after updating BriareusGUI.

### Telegraphic gapping and crammed clauses to complete sentences
- **Before:** `view_factors` computes occlusion-aware view factors (the exact
  point-to-polygon kernel near the emitter, adaptive toward shared edges; about 0.4 s for
  a 3,000-element hohlraum), and `solve` the gray diffuse radiosity.
- **After:** `view_factors` computes occluded view factors using an exact point-to-polygon
  kernel near the emitter and adaptive quadrature along shared edges. `solve` then
  computes the gray diffuse radiosity.

- **Before:** A time between two times that fire, where nothing fires, is solved as a
  zero-power step, in which the wall re-emits what it stored.
- **After:** Intervals between active pulse segments are solved as zero-power steps during
  which the wall re-emits stored energy.

### Folksy monosyllables to standard technical verbs
- **Before:** *Remove* takes out every selected part, assembly, frame and window in one
  edit.
- **After:** *Remove* deletes all selected parts, assemblies, frames, and windows as a
  single undoable edit.

- **Before:** The retune takes the mode 1 out at every time and gives back the drive the
  ceiling took.
- **After:** Retuning removes the mode-1 asymmetry at every time step and restores the
  drive lost to the power ceiling.

- **Before:** The clearance page also draws the keep-outs of the shot on a sphere about
  the target chamber center, at a radius to choose.
- **After:** The Clearance page also maps shot keep-outs onto a sphere centered at target
  chamber center with a configurable radius.

### Folksy container verbs to plain states
- **Before:** The coloring layer names the mode that it shows.
- **After:** The coloring layer's `mode` is the color mode drawn on the body.

- **Before:** A renderer maps the pointer to a handle and an amount; this file holds the
  rest.
- **After:** The renderer converts the pointer position to a handle and an amount. The
  remaining triad logic is in this file.

### Repeated determiners to one per list
- **Before:** The reset clears the drive, the clearance counts, and the TaLIS checks.
- **After:** The reset clears the drive, clearance counts, and TaLIS checks.

- **Before:** A `value` entry holds a number, a string, or a short list.
- **After:** `value` entries contain numbers, strings, or short lists.

### Lists, lead-ins, and cadence
- **Before:** Briareus extends this core in three directions: [followed by bullets]
- **After:** Beyond that core, Briareus adds differentiable optimization, worst-case
  clearance checks, and time-dependent drive modeling: *(or introduce the bullets directly
  without counting them).*

- **Before:**
  - **Targets**: Build hohlraums, foils, and windows…
  - **Radiation**: Briareus computes occluded view factors…
  - **Analysis**: Legendre and real spherical-harmonic moments are integrated…
- **After:** *(parallel noun-phrase or verb-phrase bullets throughout)*
  - **Targets**: Exact curved hohlraums, foils, and windows, plus CAD import from STL or
    VisRad bundles (orientation, cavity extraction, remeshing, and surface fitting).
  - **Radiation**: Occluded view factors and gray or multigroup radiosity with Marshak
    wall loss and re-emission, using Float32 or hierarchical matrices above 10⁴ elements.
  - **Analysis**: Legendre and real spherical-harmonic moments integrated over each
    facet's exact solid angle, energy balance, and synthetic x-ray and laser images.

### Unpublished internal references to self-contained prose
- **Before:** The HYBRID-E designs run a peak cone fraction near 33% (research notes,
  "Wavelength detuning (NIF)").
- **After:** HYBRID-E designs typically operate near a 33% peak inner-cone fraction
  (Kritcher et al., Phys. Rev. E 109, 025204 (2024)).

- **Before:** The research notes record the setup and the items still to confirm on real
  files ("To verify with real files at work").
- **After:** Remove the internal pointer, or state the specific unverified format
  assumptions directly in the documentation table where users encounter them.

## Two-pass editing procedure

Do not declaudify by swapping individual flagged tokens in place. Rewrite structurally in
two passes:

1. **Pass 1 — Architecture and content:**
   - Split paragraphs longer than ~110 words, and merge related 1–2 sentence stubs into
     cohesive 3–5 sentence paragraphs (or a bullet list for 4+ independent items).
   - Break dense prose lists of functions, flags, or UI controls into parallel bullet
     lists, subheadings, or tables without formulaic counting lead-ins.
   - Fix any broken Markdown formatting (such as collapsed list items).
   - Convert ambiguous passive instructions into imperatives or active sentences with an
     explicit subject.
   - Remove pointers to unpublished research notes and internal planning files; where a
     referenced finding matters to users, pull the finding and its published citation into
     the docs (or developer docs).
2. **Pass 2 — Sentences and wording:**
   - Rewrite each sentence from its meaning rather than patching word by word, varying
     sentence length for natural cadence.
   - Replace `of`-chains and `that of` / `those of` with compounds or natural possessives.
   - Restore gapped verbs and eliminate verbless fragments.
   - Replace folksy monosyllables and mind verbs with plain technical verbs, and avoid
     folksy container verbs for inanimate objects.
   - Use one determiner per list, and restore dropped nouns and verbs.
   - Unstack parentheticals and semicolon chains.
3. **Verification:**
   - Preserve every technical fact, physical distinction (such as flux vs. intensity),
     numerical value, unit, equation, citation, code block, and `@ref` link. Flag any
     intentionally dropped stale claim in your summary.
   - Edit tutorials in `docs/literate/*.jl`, never the generated `docs/src/tutorials/*.md`.
   - Run `julia --project=. test/docrefs.jl` to verify all `@ref` links and docstrings,
     and `julia dev/prose/lint.jl <files>` to check mechanical rules.
