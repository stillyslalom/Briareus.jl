# Prose lint for Briareus: American spelling, percent spacing, and banned phrases
# (emphatic "own", doubled-noun idioms like "bit for bit", "alike", "at once", "as one")
# everywhere, and the docs register (no "we"/"you", no software as the subject of verbs
# for minds or bodies, discouraged words and constructions as warnings) in READMEs, docs
# pages, tutorial comments, src docstrings, and GUI help topics (src and help-file
# comments get the first set only). Base Julia only, so it runs in a hook without a
# project environment (`--compile=min`: under a second).
# The mind-verb check is a lexicon of inflected forms, a heuristic: it reads no syntax.
#
#   julia dev/prose/lint.jl [--fix] [paths...]   report every hit (default: all tracked files);
#                                                --fix corrects spelling and percent spacing
#   julia dev/prose/lint.jl --staged             pre-commit: hits on lines added since HEAD;
#                                                mind verbs and discouraged hits warn, the
#                                                rest fail
#   julia dev/prose/lint.jl --hook               Claude Code PostToolUse: tool JSON on stdin;
#                                                hard errors (spelling, %, banned, we/you) go
#                                                to stderr, exit 2; heuristics do not block
#   julia dev/prose/lint.jl --guide              Claude Code PreToolUse: blocks an edit that
#                                                adds prose (exit 2) until the session has
#                                                read reference/prose-style.md
#   julia dev/prose/lint.jl --guide-read         PostToolUse on Read: records a full read
#   julia dev/prose/lint.jl --guide-forget       SessionStart (clear, compact) and
#                                                PostCompact: removes the session's record
#   julia dev/prose/lint.jl --shell              PreToolUse on Bash and PowerShell: blocks a
#                                                command that edits files (exit 2)
#
# Only prose is read: Markdown outside code, Julia comments and docstrings (outside code
# blocks and inline code), `#` lines of TOML and CSV files. Quoted text is exempt from the
# register checks. ALLOW holds lines that are never flagged.

const FIXED = Dict(
    "centre" => "center", "centres" => "centers", "centred" => "centered",
    "centring" => "centering", "centreline" => "centerline", "centrelines" => "centerlines",
    "colour" => "color", "colours" => "colors", "coloured" => "colored", "colouring" => "coloring",
    "behaviour" => "behavior", "behaviours" => "behaviors", "favour" => "favor",
    "favours" => "favors", "favoured" => "favored", "favourable" => "favorable",
    "neighbour" => "neighbor", "neighbours" => "neighbors", "neighbouring" => "neighboring",
    "flavour" => "flavor", "vapour" => "vapor", "labour" => "labor", "honour" => "honor",
    "rumour" => "rumor", "metre" => "meter", "metres" => "meters", "millimetre" => "millimeter",
    "millimetres" => "millimeters", "micrometre" => "micrometer", "micrometres" => "micrometers",
    "centimetre" => "centimeter", "centimetres" => "centimeters", "kilometre" => "kilometer",
    "kilometres" => "kilometers", "nanometre" => "nanometer", "nanometres" => "nanometers",
    "litre" => "liter", "litres" => "liters", "fibre" => "fiber", "fibres" => "fibers",
    "labelled" => "labeled", "labelling" => "labeling", "modelled" => "modeled",
    "modelling" => "modeling", "cancelled" => "canceled", "cancelling" => "canceling",
    "travelled" => "traveled", "travelling" => "traveling", "signalled" => "signaled",
    "signalling" => "signaling", "totalled" => "totaled", "totalling" => "totaling",
    "fuelled" => "fueled", "levelled" => "leveled", "levelling" => "leveling",
    "tunnelling" => "tunneling", "channelled" => "channeled", "funnelled" => "funneled",
    "analyse" => "analyze", "analysed" => "analyzed", "analysing" => "analyzing",
    "catalyse" => "catalyze", "paralyse" => "paralyze",
    "analogue" => "analog", "analogues" => "analogs", "catalogue" => "catalog",
    "catalogues" => "catalogs", "programme" => "program", "programmes" => "programs",
    "licence" => "license", "defence" => "defense", "grey" => "gray", "greys" => "grays",
    "artefact" => "artifact", "artefacts" => "artifacts", "towards" => "toward",
    "whilst" => "while", "amongst" => "among", "aluminium" => "aluminum", "sulphur" => "sulfur",
    "judgement" => "judgment", "ageing" => "aging", "focussed" => "focused",
    "focussing" => "focusing", "manoeuvre" => "maneuver", "tyre" => "tire", "mould" => "mold",
    "sceptical" => "skeptical", "learnt" => "learned", "spelt" => "spelled", "fulfil" => "fulfill",
)
# -ise/-isation become -ize/-ization, except words spelled -ise in American English too
const ISE = r"^([a-z]{3,}?)is(e|ed|es|ing|ation|ations|er|ers)$"
const ISE_OK = Set(split("""
    rise rises risen rising arise arises noise noises raise raises raised raising premise
    premises imprecise precise concise disguise revise revised revises exercise exercises
    promise promises comprise comprises comprised compromise advise advised surprise surprised
    surprising surprisingly expertise supervise devise devised enterprise franchise improvise
    chastise despise praise poise cruise treatise paradise merchandise demise excise incise
    apprise reprise valise anise mortise televise precisely concisely"""))

# verbs for minds and bodies, third person singular only: base forms are mostly imperatives
# or plurals with human subjects, and past forms mostly participles ("decided per block",
# "the pairs tried"); "agrees", "aims", "assumes" and "knows" are left out: academic usage
# for quantities and models ("the two agree", "the model assumes")
const MIND = Set(split("""
    asks says tells explains claims argues decides thinks wants tries seeks intends expects
    believes prefers swallows cares refuses insists promises remembers forgets learns chooses
    worries likes hates hopes wishes feels complains"""))
# base forms, flagged after a plural noun ("the pieces remember", "the priors expect")
const MIND_BASE = Set(split("""
    ask say tell explain claim argue decide think want try seek intend expect believe prefer
    swallow care refuse insist promise remember forget learn choose worry hate hope wish
    feel complain"""))
# words in -s that are not plural nouns
const NOT_PLURAL = Set(split("""
    this its his is was has does as us thus plus less unless across always perhaps whereas yes
    sometimes ones others axis basis analysis gas lens mass bias radius focus status"""))
# words before a mind verb that make it a person's (or a citation's)
const HUMAN = Set(split("""
    i he she they who user users author authors reader readers one someone people al. al
    physicists experimenters designers"""))
const PERSON = Set(["we", "us", "our", "ours", "ourselves", "you", "your", "yours", "yourself"])

# (file, substring): lines never flagged
const ALLOW = [
    ("reference/notes/facility_visrad.md", "moves the lens towards the target"),  # a quotation
]
const EXTS = (".jl", ".md", ".toml", ".txt", ".csv")
const HELP_FILES = ("BriareusGUI/frontend/src/help/topics.ts",)
const REGISTER = r"^(README\.md|BriareusGUI/README\.md|docs/src/.*\.md|docs/literate/.*\.jl|(?:BriareusGUI/)?src/.*\.jl|BriareusGUI/frontend/src/help/topics\.ts)$"

# --- prose masks: same-length Char vectors, non-prose replaced by spaces ---

blank!(cs, r) = (cs[r] .= ' '; cs)

"Mask inline code, math, link targets and HTML tags in one Markdown line."
function mask_inline!(cs::Vector{Char})
    s = String(cs)
    for re in (r"``.*?``", r"`[^`]*`", r"\$[^$]*\$", r"\]\([^)]*\)", r"<[^>]*>", r"https?://\S+")
        for m in eachmatch(re, s)
            link = m.match[1] == ']'              # keep the link text's closing bracket
            a = length(s, 1, m.offset) - 1 + link
            blank!(cs, a+1:a+length(m.match)-link)
        end
        s = String(cs)
    end
    cs
end

"""Per line: a Char vector with everything but prose blanked, and whether it is a Julia
comment. Lines outside `only` (all lines if `nothing`) come back empty."""
function prose(rel::String, lines::Vector{String}, only = nothing)
    out = fill(Char[], length(lines))      # never mutated: masks below are built from collect
    comment = falses(length(lines))
    ext = lowercase(splitext(rel)[2])
    help = rel in HELP_FILES
    fence = false        # inside ``` in Markdown (or in a docstring / comment block)
    doc = false          # inside a Julia triple-quoted string
    in_md = false        # inside md(`...`) in GUI help topics
    # the lines asked for and those that can change the state (the hook runs interpreted,
    # where a pass over every line of a long file costs a second)
    marks = findall(l -> occursin("```", l) || occursin("\"\"\"", l) ||
                         (help && occursin('`', l)), lines)
    visit = only === nothing ? eachindex(lines) : sort!(collect(union(only, marks)))
    for i in visit
        l = lines[i]
        cs = only === nothing || i in only ? collect(l) : Char[]
        st = lstrip(l)
        if help
            if in_md
                m = match(r"(?<!\\)`\)", l)
                if m !== nothing
                    in_md = false
                    if !isempty(cs)
                        a = length(l, 1, m.offset) - 1
                        blank!(cs, a+1:length(cs))
                        out[i] = mask_inline!(cs)
                    end
                elseif !isempty(cs)
                    out[i] = mask_inline!(cs)
                end
            elseif (m = match(r"\bmd\(`", l)) !== nothing
                after = m.offset + ncodeunits(m.match)
                close = after <= ncodeunits(l) ? match(r"(?<!\\)`\)", l, after) : nothing
                if close === nothing
                    in_md = true
                    if !isempty(cs)
                        a = length(l, 1, m.offset) - 1 + length(m.match)
                        blank!(cs, 1:a)
                        out[i] = mask_inline!(cs)
                    end
                elseif !isempty(cs)
                    a = length(l, 1, m.offset) - 1 + length(m.match)
                    b = length(l, 1, close.offset) - 1
                    blank!(cs, 1:a)
                    blank!(cs, b+1:length(cs))
                    out[i] = mask_inline!(cs)
                end
            elseif (m = match(r"^\s*tip:\s*\"((?:[^\"\\]|\\.)*)\"", l)) !== nothing
                if !isempty(cs)
                    s_off = m.offsets[1]
                    a = length(l, 1, s_off) - 1
                    b = a + length(m.captures[1])
                    blank!(cs, 1:a)
                    blank!(cs, b+1:length(cs))
                    out[i] = mask_inline!(cs)
                end
            elseif startswith(st, "//")
                if !isempty(cs)
                    k = something(findfirst("//", l), 1:2)
                    blank!(cs, 1:length(l, 1, last(k)))
                    out[i] = mask_inline!(cs)
                end
                comment[i] = true
            else
                out[i] = blank!(cs, 1:length(cs))
            end
        elseif ext == ".md" || ext == ".txt"
            if startswith(st, "```")
                fence = !fence
                out[i] = blank!(cs, 1:length(cs))
            else
                # (the docs use fenced code only: indented lines are list continuations)
                out[i] = fence ? blank!(cs, 1:length(cs)) : mask_inline!(cs)
            end
        elseif ext == ".jl"
            if startswith(st, "\"\"\"") || endswith(rstrip(l), "\"\"\"") && doc
                single = length(st) > 6 && endswith(rstrip(st), "\"\"\"") && startswith(st, "\"\"\"")
                if single && !isempty(cs)
                    out[i] = mask_inline!(cs)
                    k = something(findfirst("\"\"\"", l), 1:3)
                    blank!(cs, 1:length(l, 1, last(k)))
                    blank!(cs, max(1, length(cs) - 2):length(cs))
                elseif !single
                    doc = !doc
                    fence = false
                    out[i] = blank!(cs, 1:length(cs))
                end
            elseif doc
                if startswith(st, "```")
                    fence = !fence
                    out[i] = blank!(cs, 1:length(cs))
                else
                    out[i] = fence || startswith(l, "        ") ? blank!(cs, 1:length(cs)) :
                             mask_inline!(cs)
                end
            elseif occursin(r"^\s*\"[^\"]+\"\s*$", l)      # one-line docstring
                out[i] = mask_inline!(cs)
            else
                out[i] = mask_comment!(cs, l)
                comment[i] = true
            end
        elseif ext == ".toml" || ext == ".csv"
            out[i] = startswith(st, "#") ? mask_inline!(cs) : blank!(cs, 1:length(cs))
        else
            out[i] = blank!(cs, 1:length(cs))
        end
    end
    out, comment
end

"Keep a Julia line's comment (outside string literals, approximately), blank the code."
function mask_comment!(cs::Vector{Char}, l::String)
    quotes = 0
    for (j, c) in enumerate(cs)
        c == '"' && (quotes += 1)
        if c == '#' && iseven(quotes) && get(cs, j + 1, ' ') != '='
            blank!(cs, 1:j)
            return mask_inline!(cs)
        end
    end
    blank!(cs, 1:length(cs))
end

# --- checks ---

struct Hit
    line::Int
    col::Int          # Char index of the word
    kind::Symbol      # :spelling, :person, :mind, :banned, :percent, :discouraged
    word::String
    fix::String       # the replacement (spelling, percent) or the reason (banned, discouraged)
end

function american(w::AbstractString)
    any(isuppercase, w[nextind(w, 1):end]) && !all(isuppercase, w) && return nothing  # CamelCase: a name
    lw = lowercase(w)
    a = get(FIXED, lw, nothing)
    if a === nothing
        m = match(ISE, lw)
        (m === nothing || lw in ISE_OK || endswith(lw, "wise")) && return nothing
        a = m[1] * "iz" * m[2]
    end
    all(isuppercase, w) ? uppercase(a) : isuppercase(w[1]) ? uppercasefirst(a) : a
end

"Blank quoted text (straight and curly double quotes) for the register checks."
function unquote(cs::Vector{Char})
    cs = copy(cs)
    s = String(cs)
    for m in eachmatch(r"\"[^\"]*\"|“[^”]*”", s)
        a = length(s, 1, m.offset) - 1
        blank!(cs, a+1:a+length(m.match))
    end
    cs
end

function words(cs::Vector{Char})
    out = Tuple{Int,String}[]          # (start column, word)
    j = 1
    while j <= length(cs)
        if isletter(cs[j])
            k = j
            while k < length(cs) && isletter(cs[k+1])     # "colour's" -> "colour", "s"
                k += 1
            end
            push!(out, (j, String(cs[j:k])))
            j = k + 1
        else
            j += 1
        end
    end
    out
end

"Hits in `text` (file `rel`), on the lines in `only` (all if `nothing`)."
function lint(rel::String, text::String, only = nothing)
    lines = split(text, '\n') .|> String
    masks, comment = prose(rel, lines, only)
    register = occursin(REGISTER, rel)
    allow = [s for (f, s) in ALLOW if f == rel]
    hits = Hit[]
    for i in (only === nothing ? eachindex(lines) : sort!(collect(only)))
        cs = masks[i]
        any(s -> occursin(s, lines[i]), allow) && continue
        for (j, w) in words(cs)
            a = american(w)
            a === nothing || push!(hits, Hit(i, j, :spelling, w, a))
        end
        banned!(hits, i, cs)
        # comments in src/ and help/topics.ts are notes for developers; the register is for docs, docstrings, and Help text
        (register && !(comment[i] && (occursin(r"^(?:BriareusGUI/)?src/", rel) || rel in HELP_FILES))) || continue
        ws = words(unquote(cs))
        for (n, (j, w)) in enumerate(ws)
            lw = lowercase(w)
            if lw in PERSON
                push!(hits, Hit(i, j, :person, w, ""))
            else
                prev = n > 1 ? lowercase(ws[n-1][2]) : ""
                next = n < length(ws) ? lowercase(ws[n+1][2]) : ""
                before = rstrip(String(cs[1:j-1]))
                # "states" is a verb before a complementizer ("the document states that")
                mind = lw in MIND || lw == "states" && next in ("that", "which", "what", "how",
                                                                 "whether", "only")
                # a base form after a plural noun ("the pieces remember")
                mind |= lw in MIND_BASE && length(prev) > 3 && endswith(prev, 's') &&
                        prev ∉ NOT_PLURAL && endswith(before, prev)
                # a person or citation as subject ("Barlow et al.", "(2024)", "Ba24"); a
                # capitalized word begins a sentence or heading (no subject on this line)
                skip = prev in HUMAN || isuppercase(w[1]) || prev in ("the", "a", "an") ||
                       occursin(r"\d{4}[a-z]?\)$|[A-Za-z]\d{2,4}$", before)
                mind && !skip && push!(hits, Hit(i, j, :mind, w, ""))
            end
        end
        # "cannot tell", "can't tell": what a quantity does not separate
        s = lowercase(String(unquote(cs)))
        for m in eachmatch(r"\b(cannot|can't|can not) tell\b", s)
            push!(hits, Hit(i, length(s, 1, m.offset), :mind, m.match, ""))
        end
        so = String(unquote(cs))
        for (re, why) in DISCOURAGED
            for m in eachmatch(re, so)
                push!(hits, Hit(i, length(so, 1, m.offset), :discouraged, m.match, why))
            end
        end
    end
    hits
end

# banned everywhere prose is linted (errors in --staged); the percent spacing is fixable
const BANNED = [
    (r"(?i)(?:\b(?:its|their|our|my|your|his|her)|['’]s|s') own\b",
     "emphatic \"own\" (drop it, or write separate, individual, or per-part)"),
    # "bit for bit", "vertex for vertex"; not a comprehension ("x for x in xs"), a symbol
    # ("thr/N for N components") or a compound ("time for time-integrated")
    (r"(?i)\b(\p{L}{2,}) for \1\b(?! in\b| ∈| =|-)", "\"x for x\""),
    (r"(?i)\balike\b", "\"alike\" (write both ... and ...)"),
    (r"(?i)\bat once\b", "\"at once\" (write simultaneously or immediately)"),
    # "as one edit" or bare "as one" at a clause boundary, not "as one beam" or "as one of"
    (r"(?i)\bas one(?:\s+edit\b|(?=[.,;:)\]]|$))",
     "\"as one\" (write together or as a single undoable edit)"),
]
# a space (plain, no-break, thin or narrow no-break) between a number and %; built with
# `Regex` from literal characters: `r""` hands `\x{a0}` to PCRE as the letters x, {, a, 0, }
const PERCENT = Regex("(?<=[0-9⁰¹²³⁴⁵⁶⁷⁸⁹)])[    ]%")

# discouraged in the docs register (warnings in --staged and report; never block --hook)
const DISCOURAGED = [
    (r"(?i)\bprovenance\b", "\"provenance\" (say references or sources)"),
    (r"(?i)\b(reads|prints|printed)\b", "\"reads\"/\"prints\" (literal file I/O is fine)"),
    (r"(?i)\bto round-?off\b", "\"to round-off\""),
    (r"(?i)\bbitwise\b", "\"bitwise\" (say matches, identical to, the same, unchanged)"),
    (r"(?i): its \p{L}+ and its\b", "\"the can: its wall and its lid\" (the wall and lid of the can)"),
    (r"(?i)\b(seen|so far seen|known) so far\b", "\"seen so far\" (vague; say which)"),
    (r"(?i)\ban? [\p{L}-]+(?: [\p{L}-]+)?, an? [\p{L}-]+(?: [\p{L}-]+)?,(?: and| or)? an? [\p{L}-]+",
     "repeated determiner in a list (use one determiner or plurals)"),
    (r"(?i)\b(the|its|their|each) [\p{L}-]+(?: [\p{L}-]+)?, \1 [\p{L}-]+(?: [\p{L}-]+)?,(?: and| or)? \1 [\p{L}-]+",
     "repeated determiner in a list (use one determiner or plurals)"),
    (r"(?i),\s+else\b", "\", else\" as a conjunction (write \", or ... otherwise\")"),
    (r"(?i)\bthe (former|latter)\b", "\"the former/latter\" (name the thing)"),
    (r"\([^()]*\p{L}: \p{L}[^()]*\)", "colon inside parentheses (make the aside a sentence)"),
    (r"(?:^|\s)\([^()=:]*\p{L}; [\p{L}\p{N}][^()=:]* \p{L}[^()=:]*\)",
     "semicolon inside parentheses (make the aside a sentence)"),
    (r"\(\d+(\.\d+)? ?(s|ms|min)\)", "timing claim (machine specific)"),
    (r"(?i:\bresearch notes\b)|\bROADMAP\b|reference/(notes|research-notes|ROADMAP)",
     "unpublished internal reference (pull findings into published docs or remove)"),
]

"Banned phrases and percent spacing in one masked line."
function banned!(hits, i, cs)
    s = String(unquote(cs))
    for (re, why) in BANNED, m in eachmatch(re, s)
        push!(hits, Hit(i, length(s, 1, m.offset), :banned, m.match, why))
    end
    s = String(cs)
    for m in eachmatch(PERCENT, s)
        push!(hits, Hit(i, length(s, 1, m.offset), :percent, m.match, "%"))
    end
    hits
end

const LABEL = Dict(:spelling => "British spelling", :person => "we/you",
                   :mind => "verb for a mind or body", :banned => "banned phrase",
                   :percent => "space before %", :discouraged => "discouraged")

function describe(rel, lines, h::Hit)
    what = h.kind == :spelling ? "\"$(h.word)\" -> \"$(h.fix)\"" :
           h.kind in (:banned, :discouraged) ? h.fix * ": \"$(h.word)\"" :
           h.kind == :percent ? "(write \"0.5%\")" : "\"$(h.word)\""
    "$rel:$(h.line): $(LABEL[h.kind]) $what: $(strip(lines[h.line]))"
end

# --- git ---

gitout(dir, args...) = try
    String(readchomp(pipeline(`git -C $dir $args`; stderr = devnull)))
catch
    nothing
end

head_text(root, rel) = something(gitout(root, "show", "HEAD:$rel"), "")
tracked(root) = split(something(gitout(root, "ls-files"), ""), '\n') .|> String

lintable(rel) = (any(e -> endswith(lowercase(rel), e), EXTS) || rel in HELP_FILES) &&
                !endswith(rel, "Manifest.toml") && rel != "dev/prose/lint.jl"

"Hits on lines of `new` that are not lines of `old`."
function added_hits(rel, old, new)
    seen = Set(strip.(split(old, '\n')))
    lines = split(new, '\n')
    lint(rel, new, Set(i for (i, l) in enumerate(lines) if strip(l) ∉ seen))
end

# --- modes ---

function report(root, paths, fix)
    files = tracked(root)
    rels = isempty(paths) ? files : String[]
    for p in paths                                   # a directory stands for its tracked files
        rel = replace(relpath(abspath(p), root), '\\' => '/')
        if rel == "."
            append!(rels, files)
        elseif isdir(joinpath(root, rel))
            append!(rels, filter(r -> startswith(r, rel * "/"), files))
        else
            push!(rels, rel)
        end
    end
    n = 0
    for rel in filter(lintable, rels)
        path = joinpath(root, rel)
        isfile(path) || continue
        text = read(path, String)
        hits = lint(rel, text)
        lines = split(text, '\n')
        foreach(h -> println(describe(rel, lines, h)), hits)
        n += length(hits)
        sp = filter(h -> h.kind in (:spelling, :percent), hits)
        if fix && !isempty(sp)
            ls = [collect(l) for l in lines]
            for h in sort(sp; by = h -> (h.line, -h.col))
                cs = ls[h.line]
                ls[h.line] = vcat(cs[1:h.col-1], collect(h.fix), cs[h.col+length(h.word):end])
            end
            write(path, join(String.(ls), '\n'))
        end
    end
    println(n, " hits", fix ? " (spelling and percent spacing fixed)" : "")
    n
end

function staged(root)
    files = split(something(gitout(root, "diff", "--cached", "--name-only", "--diff-filter=AM"), ""), '\n')
    fail = false
    for rel in filter(r -> !isempty(r) && lintable(r), String.(files))
        new = something(gitout(root, "show", ":$rel"), "")
        lines = split(new, '\n')
        for h in added_hits(rel, head_text(root, rel), new)
            warn = h.kind in (:mind, :discouraged)
            println(stderr, warn ? "warning: " : "error: ", describe(rel, lines, h))
            fail |= !warn
        end
    end
    fail && println(stderr, "prose lint: fix the errors above (julia dev/prose/lint.jl --fix " *
                            "<file> corrects spelling and percent spacing); quoted text is exempt")
    fail ? 1 : 0
end

"A JSON string value for `key` in `json` (first occurrence as an object key)."
function json_string(json::String, key::String)
    m = match(Regex("[{,]\\s*\"$key\"\\s*:\\s*\""), json)
    m === nothing && return nothing
    io = IOBuffer()
    i = m.offset + ncodeunits(m.match)
    while i <= ncodeunits(json)
        c = json[i]
        if c == '"'
            return String(take!(io))
        elseif c == '\\'
            e = json[i+1]
            if e == 'u'
                u = parse(UInt16, json[i+2:i+5]; base = 16)
                i += 6
                if 0xd800 <= u < 0xdc00 && json[i] == '\\'   # surrogate pair
                    lo = parse(UInt16, json[i+2:i+5]; base = 16)
                    print(io, Char(0x10000 + (UInt32(u - 0xd800) << 10) + (lo - 0xdc00)))
                    i += 6
                else
                    print(io, Char(u))
                end
                continue
            end
            print(io, get(Dict('n' => '\n', 't' => '\t', 'r' => '\r', 'b' => '\b', 'f' => '\f'),
                          e, e))
            i += 2
            continue
        end
        print(io, c)
        i = nextind(json, i)
    end
    nothing
end

function hook()
    json = read(stdin, String)
    file = json_string(json, "file_path")
    file === nothing && return 0
    file = abspath(file)
    isfile(file) || return 0
    root = gitout(dirname(file), "rev-parse", "--show-toplevel")
    (root === nothing || !isfile(joinpath(root, "dev", "prose", "lint.jl"))) && return 0
    rel = replace(relpath(file, root), '\\' => '/')
    lintable(rel) || return 0
    new = read(file, String)
    lines = split(new, '\n')
    edit = json_string(json, "tool_name") == "Edit" && json_string(json, "new_string") !== nothing
    hits = if edit                                                # Edit: the edited lines
        ns, os = json_string(json, "new_string"), something(json_string(json, "old_string"), "")
        edited = Set{Int}()
        for r in findall(ns, new)
            l0 = length(split(SubString(new, 1, first(r)), '\n'))  # count() runs interpreted
            union!(edited, l0:l0+count(==('\n'), ns))
        end
        # only what this edit added: hits whose word occurs more often in new than old text
        count_in(t, w) = count(Regex("\\b" * w * "\\b", "i"), t)
        filter(h -> count_in(ns, h.word) > count_in(os, h.word), lint(rel, new, edited))
    else                                              # Write, MultiEdit: lines new since HEAD
        added_hits(rel, head_text(root, rel), new)
    end
    # Only block edits on hard mechanical rules; soft heuristics never force retries.
    hard = filter(h -> !(h.kind in (:mind, :discouraged)), hits)
    isempty(hard) && return 0
    msg = ["Prose lint (dev/prose/lint.jl) on text just written:";
           [describe(rel, lines, h) for h in hard];
           "Hard rules: American spelling throughout, no space before %, no emphatic \"own\" " *
           "(\"its own\", \"their own\", \"'s own\"), no doubled-noun idioms (\"bit for bit\"), " *
           "no \"alike\"/\"at once\"/\"as one\", and no we/you in docs or docstrings " *
           "(use imperatives for user actions and active verbs with software subjects). " *
           "See reference/prose-style.md for full prose guidance."]
    println(stderr, join(msg, '\n'))
    2
end

# --- style guide check: a session reads the guide before the first edit that adds prose ---

const GUIDE = "reference/prose-style.md"
# File types with whole-line `#` or `//` comments. The lint does not read these files.
const COMMENT_EXTS = (".ts", ".tsx", ".rs", ".js", ".py", ".sh", ".yml", ".yaml")

guided(rel) = any(e -> endswith(lowercase(rel), e), (EXTS..., COMMENT_EXTS...)) &&
              !endswith(rel, "Manifest.toml")

"The prose on each line of `text` that `other` lacks, with `text` read as the file `rel`."
function prose_on(rel::String, text::AbstractString, other::AbstractString)
    seen = Set(strip.(split(other, '\n')))
    lines = String.(split(text, '\n'))
    only = [i for (i, l) in enumerate(lines) if strip(l) ∉ seen]
    isempty(only) && return String[]
    texts = if !(rel in HELP_FILES) && any(e -> endswith(lowercase(rel), e), COMMENT_EXTS)
        found = [match(r"^\s*(?:#(?!!)|//)(.*)$", lines[i]) for i in only]
        String[strip(m[1]) for m in found if m !== nothing]
    else
        masked = first(prose(rel, lines, Set(only)))
        String[strip(replace(String(masked[i]), r"\s+" => " ")) for i in only]
    end
    filter!(t -> any(isletter, t), texts)
end

"The prose lines that `new` adds to `old`, with both texts read as the file `rel`."
added_prose(rel, old, new) = setdiff(prose_on(rel, new, old), prose_on(rel, old, new))

guide_key(id::AbstractString) = replace(id, r"[^A-Za-z0-9_-]" => "_")

"""The file that records a guide read for the session in the hook input `json`, or
`nothing` without a session. A subagent has a separate record, because a subagent does
not share the session's context."""
function guide_marker(json::String)
    id = json_string(json, "session_id")
    id === nothing && return nothing
    agent = json_string(json, "agent_id")
    joinpath(tempdir(), "briareus-prose-guide",
             guide_key(agent === nothing ? id : id * "-" * agent))
end

# PreToolUse on Edit, Write, and MultiEdit.
function guide_check()
    json = read(stdin, String)
    marker = guide_marker(json)
    (marker === nothing || isfile(marker)) && return 0
    file = json_string(json, "file_path")
    file === nothing && return 0
    file = abspath(file)
    dir = dirname(file)
    while !isdir(dir) && dirname(dir) != dir      # Write creates missing folders
        dir = dirname(dir)
    end
    root = gitout(dir, "rev-parse", "--show-toplevel")
    (root === nothing || !isfile(joinpath(root, GUIDE))) && return 0
    rel = replace(relpath(file, root), '\\' => '/')
    guided(rel) || return 0
    old = isfile(file) ? replace(read(file, String), "\r\n" => "\n") : ""
    tool = json_string(json, "tool_name")
    new = if tool == "Edit"
        os, ns = json_string(json, "old_string"), json_string(json, "new_string")
        # the Edit tool reports an edit that does not apply
        (os === nothing || ns === nothing || !occursin(os, old)) && return 0
        every = occursin(r"\"replace_all\"\s*:\s*true", json)
        replace(old, os => ns; count = every ? typemax(Int) : 1)
    elseif tool == "Write"
        something(json_string(json, "content"), "")
    else
        nothing                                   # MultiEdit: every edit counts
    end
    added = new === nothing ? String[] : added_prose(rel, old, new)
    new === nothing || !isempty(added) || return 0
    msg = ["Prose guide check (dev/prose/lint.jl --guide): this edit adds prose to $rel, and " *
           "no full read of the style guide is recorded for this session since it started " *
           "or was last compacted.",
           "Read $(replace(joinpath(root, GUIDE), '\\' => '/')) in full with the Read tool, " *
           "then repeat the edit. Follow the guide when writing new comments, docstrings, " *
           "and Markdown text, and do not imitate nearby older text."]
    isempty(added) || push!(msg, "First added prose line: \"" * first(first(added), 100) * "\"")
    println(stderr, join(msg, '\n'))
    2
end

# PostToolUse on Read. A read with an offset or a limit shorter than the guide is not recorded.
function guide_read()
    json = read(stdin, String)
    file = json_string(json, "file_path")
    (file === nothing || !endswith(replace(file, '\\' => '/'), "/" * GUIDE)) && return 0
    marker = guide_marker(json)
    (marker === nothing || !isfile(file)) && return 0
    input = match(r"\"tool_input\"\s*:\s*\{[^{}]*\}", json)
    if input !== nothing
        function number(key)
            m = match(Regex("\"$key\"\\s*:\\s*(\\d+)"), input.match)
            m === nothing ? nothing : parse(Int, m[1])
        end
        n = countlines(file)
        (something(number("offset"), 1) > 1 || something(number("limit"), n) < n) && return 0
    end
    dir = dirname(marker)
    mkpath(dir)
    for f in readdir(dir; join = true)            # records that old sessions left behind
        time() - mtime(f) > 30 * 86400 && rm(f; force = true)
    end
    touch(marker)
    0
end

# SessionStart (clear, compact) and PostCompact: the guide has left the session's context.
function guide_forget()
    id = json_string(read(stdin, String), "session_id")
    dir = joinpath(tempdir(), "briareus-prose-guide")
    (id === nothing || !isdir(dir)) && return 0
    for f in readdir(dir)
        startswith(f, guide_key(id)) && rm(joinpath(dir, f); force = true)
    end
    0
end

# --- shell edit check: files change through the Edit and Write tools, which run the checks above ---

const INTERPRETERS = ("python", "python3", "py", "julia", "node", "perl", "ruby", "bash", "sh",
                      "zsh", "pwsh", "powershell")
const SHELLS = ("bash", "sh", "zsh")
const SCRIPT_EXTS = (".py", ".jl", ".js", ".sh", ".ps1", ".pl", ".rb")
const FILE_CMDLETS = ("set-content", "add-content", "out-file", "clear-content")
const WRITE_CALLS = [
    r"\.write_(?:text|bytes)\s*\(" => "a Python `write_text` or `write_bytes` call",
    r"\bshutil\.(?:copy\w*|move)\s*\(" => "a `shutil` copy or move",
    r"\b(?:write|append)File(?:Sync)?\s*\(" => "a Node file write",
    r"(?<![\w.])write\s*\(\s*(?:\"|joinpath\s*\()" => "a Julia `write` to a path",
    r"(?<![\w.])(?:cp|mv)\s*\(" => "a Julia `cp` or `mv` call",
    r"\b(?:Set-Content|Add-Content|Out-File|Clear-Content)\b"i => "a PowerShell file write",
    r"\bIO\.File\]::(?:Write|Append)\w+" => "a .NET file write",
]

"The top-level arguments of the call whose opening parenthesis is directly before index `i`."
function call_args(code::AbstractString, i::Int)
    args, depth, from, quoted = String[], 0, i, '\0'
    stop = min(lastindex(code), i + 2000)
    while i <= stop
        c = code[i]
        if quoted != '\0'
            c == '\\' ? (i = nextind(code, i)) : c == quoted && (quoted = '\0')
        elseif c == '"' || c == '\''
            quoted = c
        elseif c in "([{"
            depth += 1
        elseif c in ")]}"
            depth == 0 && return push!(args, strip(SubString(code, from, prevind(code, i))))
            depth -= 1
        elseif (c == ',' || c == ';') && depth == 0
            push!(args, strip(SubString(code, from, prevind(code, i))))
            from = nextind(code, i)
        end
        i = nextind(code, i)
    end
    args
end

"Whether `code` has an `open` call with a write mode or with a Julia write keyword."
function opens_for_writing(code::AbstractString)
    mode = r"^(?:mode\s*=\s*)?[\"'][rwaxbt+]*[wax+][rwaxbt+]*[\"']$"
    keyword = r"^(?:write|append|truncate|create)\s*=\s*true$"
    for m in eachmatch(r"\bopen\s*\(", code)
        args = call_args(code, m.offset + ncodeunits(m.match))
        method = m.offset > 1 && code[prevind(code, m.offset)] == '.'
        for (k, a) in enumerate(args)
            k == 1 && !method && continue             # the first argument is the file
            (occursin(mode, a) || occursin(keyword, a)) && return true
        end
    end
    false
end

"A description of the first file write in `code`, or `nothing`."
function write_call(code::AbstractString)
    opens_for_writing(code) && return "an `open` call with a write mode"
    for (re, what) in WRITE_CALLS
        occursin(re, code) && return what
    end
    nothing
end

"""The shell text `cmd` without the heredoc bodies, and each body with the command that
reads it. The heredoc markers stay in the text."""
function split_heredocs(cmd::AbstractString)
    bodies = Tuple{String,String}[]
    out = IOBuffer()
    pos, past = 1, ncodeunits(cmd) + 1
    while pos < past
        m = match(r"(?<!<)<<(?!<)-?[ \t]*(['\"]?)([A-Za-z_]\w*)\1", cmd, pos)
        m === nothing && break
        eol = findnext('\n', cmd, m.offset)
        eol === nothing && break
        last = match(Regex("^[ \\t]*\\Q$(m[2])\\E[ \\t]*\\r?\$", "m"), cmd, eol + 1)
        stop = last === nothing ? past : last.offset
        start = something(findprev('\n', cmd, m.offset), 0) + 1
        reader = match(r"(?:^|[;&|(])\s*([^\s;&|()]+)[^;&|(]*$", SubString(cmd, start, prevind(cmd, m.offset)))
        push!(bodies, (reader === nothing ? "" : String(reader[1]),
                       String(SubString(cmd, eol + 1, prevind(cmd, stop)))))
        write(out, SubString(cmd, pos, eol))
        pos = last === nothing ? past : last.offset + ncodeunits(last.match)
    end
    write(out, SubString(cmd, pos, prevind(cmd, past)))
    String(take!(out)), bodies
end

struct ShellCommand
    words::Vector{String}      # the command and its arguments, without quotes
    targets::Vector{String}    # the files that `>` and `>>` write
end

"""The simple commands in the shell text `cmd`. The reader handles quotes, comments,
redirections, and command separators, and it expands nothing. `escape` is the escape
character: a backslash in POSIX shells and a backtick in PowerShell."""
function shell_commands(cmd::AbstractString, escape::Char = '\\')
    cmds = ShellCommand[]
    words, targets = String[], String[]
    word = IOBuffer()
    inword = false
    next = :word                    # the next word is an argument, a target, or dropped
    function endword()
        inword || return nothing
        w = String(take!(word))
        next === :word ? push!(words, w) : next === :target && push!(targets, w)
        inword = false
        next = :word
        nothing
    end
    function endcmd()
        endword()
        (isempty(words) && isempty(targets)) || push!(cmds, ShellCommand(words, targets))
        words, targets = String[], String[]
        next = :word
        nothing
    end
    i, n, past = firstindex(cmd), lastindex(cmd), ncodeunits(cmd) + 1
    while i <= n
        c = cmd[i]
        if c == '\''
            j = something(findnext('\'', cmd, nextind(cmd, i)), past)
            write(word, SubString(cmd, nextind(cmd, i), prevind(cmd, j)))
            inword = true
            i = j
        elseif c == '"'
            j = i
            while true
                j = findnext('"', cmd, nextind(cmd, j))
                j === nothing && break
                k, escapes = prevind(cmd, j), 0
                while k > i && cmd[k] == escape
                    escapes += 1
                    k = prevind(cmd, k)
                end
                iseven(escapes) && break
            end
            j = something(j, past)
            write(word, replace(SubString(cmd, nextind(cmd, i), prevind(cmd, j)),
                                string(escape, '"') => "\""))
            inword = true
            i = j
        elseif c == escape
            j = nextind(cmd, i)
            if j <= n && cmd[j] != '\n'
                write(word, cmd[j])
                inword = true
            end
            i = min(j, past)
        elseif c == '\n' || c == ';' || c == '|' || c == '(' || c == ')'
            endcmd()
        elseif c == '&'
            j = nextind(cmd, i)
            j <= n && cmd[j] == '>' ? endword() : endcmd()
        elseif c == ' ' || c == '\t' || c == '\r'
            endword()
        elseif c == '#' && !inword
            j = findnext('\n', cmd, i)
            i = j === nothing ? past : prevind(cmd, j)
        elseif c == '<'
            endword()
            rest = SubString(cmd, i)
            m = match(r"^<<-?[ \t]*(['\"]?)[A-Za-z_]\w*\1", rest)
            if m !== nothing                          # split_heredocs removed the body
                i += ncodeunits(m.match) - 1
            elseif startswith(rest, "<<<")
                i += 2
            else
                next = :skip
            end
        elseif c == '>'
            if inword                                 # a descriptor number directly before `>`
                w = String(take!(word))
                inword = false
                if !all(isdigit, w)
                    write(word, w)
                    inword = true
                    endword()
                end
            end
            j = nextind(cmd, i)
            j <= n && (cmd[j] == '>' || cmd[j] == '|') && (j = nextind(cmd, j))
            if j <= n && cmd[j] == '&'                # `>&2` and `>&-` write no file
                j = nextind(cmd, j)
                next = j <= n && (isdigit(cmd[j]) || cmd[j] == '-') ? :skip : :target
            else
                next = :target
            end
            i = prevind(cmd, j)
        else
            write(word, c)
            inword = true
        end
        i = i > n ? i : nextind(cmd, i)
    end
    endcmd()
    cmds
end

"Replace `\$NAME` and `\${NAME}` in the shell word `w` from `vars` and the environment."
shell_expand(w::AbstractString, vars) = replace(w, r"\$\{?[A-Za-z_]\w*\}?" => function (s)
    name = String(strip(s, ['$', '{', '}']))
    get(() -> get(ENV, name, String(s)), vars, name)
end)

"""The absolute path for the shell word `p` in the folder `base`, or `nothing` when the
word is not a literal file path."""
function shell_path(p::AbstractString, base::AbstractString)
    (isempty(p) || occursin(r"[$`*?<>|]", p)) && return nothing
    p = replace(p, '\\' => '/')
    startswith(p, "~/") && (p = replace(homedir(), '\\' => '/') * p[2:end])
    if Sys.iswindows()
        m = match(r"^/([A-Za-z])(/.*)?$", p)          # a Git Bash drive path
        m !== nothing && (p = uppercase(m[1]) * ":" * something(m[2], "/"))
        startswith(p, "/") && return nothing          # /dev/null and /tmp
    else
        startswith(p, "/dev/") && return nothing
    end
    normpath(isabspath(p) ? p : joinpath(base, p))
end

const ROOTS = Dict{String,Union{Nothing,String}}()

"The root of the checkout that contains `path`, or `nothing` without the style guide there."
function guide_root(path::AbstractString)
    dir = path
    while !isdir(dir) && dirname(dir) != dir
        dir = dirname(dir)
    end
    get!(ROOTS, dir) do
        root = gitout(dir, "rev-parse", "--show-toplevel")
        root !== nothing && isfile(joinpath(root, GUIDE)) ? root : nothing
    end
end

"The reason why the shell text `cmd`, run in the folder `base`, edits files, or `nothing`."
function shell_reason(cmd::AbstractString, base::AbstractString; escape::Char = '\\', depth::Int = 0)
    text, bodies = split_heredocs(cmd)
    for (reader, body) in bodies
        reader == "cat" && continue                   # `cat` copies the text and runs nothing
        what = reader in SHELLS && depth < 2 ? shell_reason(body, base; depth = depth + 1) :
               write_call(body)
        what === nothing || return reader in SHELLS ? what : "a heredoc contains $what"
    end
    vars = Dict{String,String}()
    into(p) = p !== nothing && guided(p) && guide_root(p) !== nothing
    command(w) = lowercase(replace(basename(replace(w, '\\' => '/')), r"\.exe$"i => ""))
    for c in shell_commands(text, escape)
        words = String[shell_expand(w, vars) for w in c.words]
        while !isempty(words)
            if occursin(r"^[A-Za-z_]\w*=", words[1])
                k, v = split(popfirst!(words), '='; limit = 2)
                vars[k] = v
            elseif words[1] in ("time", "exec", "command", "nohup", "env")
                popfirst!(words)
            else
                break
            end
        end
        for t in c.targets
            p = shell_path(shell_expand(t, vars), base)
            into(p) && return "the command redirects output into $(basename(p))"
        end
        isempty(words) && continue
        name, args = command(words[1]), words[2:end]
        plain = filter(a -> !startswith(a, "-"), args)
        if name in ("xargs", "find")                  # `find -exec sed -i` and `xargs sed -i`
            k = findfirst(a -> command(a) in ("sed", "perl"), args)
            k === nothing || ((name, args) = (command(args[k]), args[k+1:end]))
        end
        if name in ("cd", "pushd", "set-location")
            p = isempty(plain) ? nothing : shell_path(plain[end], base)
            p === nothing || (base = p)
        elseif name == "sed" && any(a -> occursin(r"^(?:-[A-Za-z]*i|--in-place)", a), args)
            return "`sed -i` edits a file in place"
        elseif name == "perl" && any(a -> occursin(r"^-[plnae0-9]*i", a), args)
            return "`perl -i` edits a file in place"
        elseif name == "patch"
            return "`patch` edits files"
        elseif name == "git"
            k = 1
            while k <= length(args) && startswith(args[k], "-")
                k += args[k] in ("-C", "-c") ? 2 : 1
            end
            k <= length(args) && args[k] == "apply" && return "`git apply` edits files from a patch"
        elseif name in FILE_CMDLETS
            return "`$(words[1])` writes a file"
        elseif name == "tee"
            any(a -> into(shell_path(a, base)), plain) && return "`tee` writes a file in the repository"
        elseif name in ("cp", "mv", "copy-item", "move-item") && length(plain) >= 2
            dest = shell_path(plain[end], base)
            if dest !== nothing && guide_root(dest) !== nothing
                for a in plain[1:end-1]
                    src = shell_path(a, base)
                    src === nothing && continue
                    guided(isdir(dest) ? src : dest) && guide_root(src) === nothing &&
                        return "`$name` brings $(basename(src)) into the repository"
                end
            end
        end
        script = lowercase(splitext(words[1])[2]) in SCRIPT_EXTS
        name in INTERPRETERS || script || continue
        if name in INTERPRETERS
            for k in 1:length(args)-1
                args[k] in ("-c", "-e", "-E", "--eval", "-Command", "-command") || continue
                nested = name in SHELLS && depth < 2
                what = nested ? shell_reason(args[k+1], base; depth = depth + 1) : write_call(args[k+1])
                what === nothing || return nested ? what : "the inline $name code contains $what"
            end
        end
        # A script in a checkout changes through Edit and Write. A script outside one is read here.
        for a in (script ? words[1:1] : plain)
            p = shell_path(a, base)
            (p === nothing || !isfile(p) || !(lowercase(splitext(p)[2]) in SCRIPT_EXTS)) && continue
            if guide_root(p) === nothing && filesize(p) < 1_000_000
                nested = endswith(lowercase(p), ".sh") && depth < 2
                what = nested ? shell_reason(read(p, String), base; depth = depth + 1) :
                       write_call(read(p, String))
                what === nothing ||
                    return "the script $(basename(p)) " * (nested ? "runs a banned command: " : "contains ") * what
            end
            break
        end
    end
    nothing
end

# PreToolUse on Bash and PowerShell.
function shell_check()
    json = read(stdin, String)
    cmd = json_string(json, "command")
    cmd === nothing && return 0
    base = something(json_string(json, "cwd"), pwd())
    powershell = json_string(json, "tool_name") == "PowerShell"
    why = powershell && occursin(WRITE_CALLS[end][1], cmd) ? "the command contains a .NET file write" :
          shell_reason(cmd, base; escape = powershell ? '`' : '\\')
    why === nothing && return 0
    println(stderr, "Shell edit check (dev/prose/lint.jl --shell): $why.\n",
            "This repository bans file edits through the shell (CLAUDE.md, Working rules). ",
            "Create and change files with the Write and Edit tools, which run the prose ",
            "checks. This rule covers scratch files and scripts. Print results to standard ",
            "output, or redirect command output to a path outside the repository.")
    2
end

function main(args)
    root = something(gitout(pwd(), "rev-parse", "--show-toplevel"), pwd())
    # a bug here must not get in the way of editing: report it and pass
    for (flag, f) in ("--hook" => hook, "--guide" => guide_check, "--guide-read" => guide_read,
                      "--guide-forget" => guide_forget, "--shell" => shell_check)
        flag in args && return try
            f()
        catch e
            println(stderr, "dev/prose/lint.jl $flag failed: ", sprint(showerror, e))
            0
        end
    end
    "--staged" in args && return staged(root)
    report(root, filter(a -> !startswith(a, "--"), args), "--fix" in args)
    0
end

exit(main(ARGS))
