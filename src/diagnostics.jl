# This file handles diagnostic definitions, one TOML file per diagnostic. The files are
# read from a search path: the built-ins in data/diagnostics, then the directories of a
# user configuration file and of BRIAREUS_DIAGNOSTICS. Each file is checked against the
# schema of its kind, resolved through `extends` and built into an instrument. The design
# is in reference/diagnostics-design.md, and the public values are in the research notes,
# "Dante-family hardware and geometry: what is public".

"""
    DIAGNOSTIC_SCHEMA

The version of the diagnostic definition format that this release reads (the `schema`
key of every definition file).
"""
const DIAGNOSTIC_SCHEMA = 1

_builtin_diagnostics() = _datafile("diagnostics")

# ---- schema ------------------------------------------------------------------------------

"""
    DiagnosticField(type; required = false, doc = "")

One key of the schema of a diagnostic kind ([`register_diagnostic_kind`](@ref)). `type`
is `Real`, `Integer`, `String`, `Bool`, `:date`, `Vector{String}`, `Vector{Real}`, a
schema table (a `Dict{String,DiagnosticField}`) or a one-element vector that contains a
schema table (an array of tables). Keys ending in `_csv` name a CSV file, as a path
relative to the definition file.
"""
struct DiagnosticField
    type::Any
    required::Bool
    doc::String
end
DiagnosticField(type; required::Bool = false, doc::AbstractString = "") =
    DiagnosticField(type, required, String(doc))

# keys that every table may carry, which are source, confidence and note
const _PROVENANCE_KEYS = Dict("source" => DiagnosticField(String; doc = "citation"),
                              "confidence" => DiagnosticField(String; doc = "H, M or L"),
                              "note" => DiagnosticField(String))

# Top-level keys of every definition. Those below the line are not inherited through
# `extends`, since they belong to the file that states them.
const _HEADER_KEYS = Dict(
    "schema" => DiagnosticField(Integer; required = true, doc = "format version"),
    "id" => DiagnosticField(String; required = true, doc = "unique name, e.g. nif_dante1"),
    "kind" => DiagnosticField(String; doc = "a registered kind; inherited through extends"),
    "name" => DiagnosticField(String; doc = "display name"),
    "facility" => DiagnosticField(String),
    "instrument" => DiagnosticField(String; doc = "the instrument this definition is a configuration of"),
    "extends" => DiagnosticField(String; doc = "the id this definition modifies"),
    "public" => DiagnosticField(Bool; doc = "false for non-public detail"),
    "valid_from" => DiagnosticField(:date),
    "valid_to" => DiagnosticField(:date),
    "shots" => DiagnosticField(Vector{String}))
const _OWN_KEYS = ("schema", "id", "name", "extends", "public", "valid_from", "valid_to", "shots",
                   "source", "confidence", "note")

struct _Kind
    schema::Dict{String,DiagnosticField}
    build::Any
end

const _DIAGNOSTIC_KINDS = Dict{Symbol,_Kind}()
const _DIAGNOSTIC_KINDS_LOCK = ReentrantLock()

# The registered kind, or `nothing`; the names of the registered kinds.
_diagnostic_kind(kind::Symbol) = lock(() -> get(_DIAGNOSTIC_KINDS, kind, nothing), _DIAGNOSTIC_KINDS_LOCK)
_diagnostic_kind_names() = lock(() -> sort!(string.(keys(_DIAGNOSTIC_KINDS))), _DIAGNOSTIC_KINDS_LOCK)

"""
    register_diagnostic_kind(kind, schema::Dict{String,DiagnosticField}, build)

Make `kind` a diagnostic kind. Definition files with `kind = "<kind>"` are checked
against `schema` and built by `build(def::DiagnosticDefinition; kwargs...)`. The schema
covers the keys besides the header keys, which are `schema`, `id`, `kind`, `name`,
`facility`, `instrument`, `extends`, `public`, `valid_from`, `valid_to`, `shots`, and
`source`, `confidence` and `note` in every table. A kind registered again replaces the
earlier one.
"""
function register_diagnostic_kind(kind::Symbol, schema::Dict{String,DiagnosticField}, build)
    lock(() -> (_DIAGNOSTIC_KINDS[kind] = _Kind(schema, build)), _DIAGNOSTIC_KINDS_LOCK)
    return kind
end
register_diagnostic_kind(kind::AbstractString, schema::Dict{String,DiagnosticField}, build) =
    register_diagnostic_kind(Symbol(kind), schema, build)

"""
    DiagnosticIssue

A problem found in a definition file ([`check_diagnostics`](@ref)), with fields `file`,
`key` (the path to the value, e.g. `channel[6].filters[1].thickness_um`), `message` and
`level`. `level` is `:error` when the file cannot be used, `:missing` for a value that
the definition lacks to be built (e.g. one that is not public), or `:warning`.
"""
struct DiagnosticIssue
    file::String
    key::String
    message::String
    level::Symbol
end

Base.show(io::IO, i::DiagnosticIssue) =
    print(io, i.level, ": ", i.file, isempty(i.key) ? "" : " [" * i.key * "]", ": ", i.message)

_typename(t) = t === :date ? "a date" : t isa Dict ? "a table" :
               t isa Vector ? "an array of tables" : t === Real ? "a number" :
               t === Integer ? "an integer" : t === String ? "a string" : t === Bool ? "true or false" :
               t === Vector{String} ? "an array of strings" : t === Vector{Real} ? "an array of numbers" :
               string(t)

function _check_value(v, t)
    t === :date && return v isa Dates.Date
    t === Real && return v isa Real && !(v isa Bool)
    t === Integer && return v isa Integer && !(v isa Bool)
    t === String && return v isa AbstractString
    t === Bool && return v isa Bool
    t === Vector{String} && return v isa AbstractVector && all(x -> x isa AbstractString, v)
    t === Vector{Real} && return v isa AbstractVector && all(x -> x isa Real && !(x isa Bool), v)
    t isa Dict && return v isa AbstractDict
    t isa Vector && return v isa AbstractVector && all(x -> x isa AbstractDict, v)
    return false
end

# Checks table `d` against `spec` and pushes issues. `required` is checked only on
# request, since a file that extends another need not repeat what it inherits.
function _check_table!(issues, file, path, d::AbstractDict, spec::Dict{String,DiagnosticField};
                       required::Bool = true)
    for (k, v) in d
        f = get(spec, k, get(_PROVENANCE_KEYS, k, nothing))
        key = isempty(path) ? k : path * "." * k
        if f === nothing
            push!(issues, DiagnosticIssue(file, key, "unknown key; allowed keys are " *
                                          join(sort(collect(keys(spec))), ", "), :error))
        elseif !_check_value(v, f.type)
            push!(issues, DiagnosticIssue(file, key, "must be " * _typename(f.type), :error))
        elseif f.type isa Dict
            _check_table!(issues, file, key, v, f.type; required)
        elseif f.type isa Vector
            for (i, x) in enumerate(v)
                tag = haskey(x, "number") ? "[$(x["number"])]" : "[$i]"
                _check_table!(issues, file, key * tag, x, only(f.type); required)
            end
        end
    end
    if required
        for (k, f) in spec
            f.required && !haskey(d, k) && !_alternative_given(d, k) &&
                push!(issues, DiagnosticIssue(file, isempty(path) ? k : path * "." * k, "required", :missing))
        end
    end
    return issues
end

# ---- definitions ------------------------------------------------------------------------

"""
    DiagnosticDefinition

A diagnostic definition read from a file and resolved through `extends`. The fields
are `id`, `name`, `kind`, `file` (the file that defines it), `chain` (the files from
which it was resolved, the base first), `public` and `data`. `public` is `false` when any
file in the chain sets `public = false`, and `data` is the resolved table with CSV
paths made absolute. [`diagnostic`](@ref) builds the instrument.

`data["instrument"]`, when a file of the chain gives it, names the instrument of which
the definition is one configuration. For example, the channel sets of NIF Dante 1 for
several years and shots share `instrument = "NIF Dante 1"`. A definition that extends
another inherits the key, and a definition without it is a separate instrument
([`diagnostic_instrument`](@ref)).
"""
struct DiagnosticDefinition
    id::String
    name::String
    kind::Symbol
    file::String
    chain::Vector{String}
    public::Bool
    data::Dict{String,Any}
end

Base.show(io::IO, d::DiagnosticDefinition) =
    print(io, "DiagnosticDefinition(\"", d.id, "\", ", d.kind, ", ", basename(d.file),
          length(d.chain) > 1 ? " extending " * join(basename.(d.chain[1:end-1]), " ← ") : "", ")")

"""
    diagnostic_instrument(d::DiagnosticDefinition) -> String

The instrument of which `d` is a configuration. It is the `instrument` key of `d` (set
directly, or inherited through `extends`), or else its `name`. A list of diagnostics
shows each instrument once and offers its definitions as configurations.
"""
diagnostic_instrument(d::DiagnosticDefinition) = String(get(d.data, "instrument", d.name))

# a file as read, with its table and CSV paths made absolute
struct _Raw
    file::String
    data::Dict{String,Any}
end

function _absolute_csv!(d::AbstractDict, dir)
    for (k, v) in d
        if endswith(k, "_csv") && v isa AbstractString
            d[k] = normpath(isabspath(v) ? v : joinpath(dir, v))
        elseif v isa AbstractDict
            _absolute_csv!(v, dir)
        elseif v isa AbstractVector
            foreach(x -> x isa AbstractDict && _absolute_csv!(x, dir), v)
        end
    end
    return d
end

function _read_raw(file::AbstractString, issues)
    d = try
        TOML.parsefile(file)
    catch e
        push!(issues, DiagnosticIssue(file, "", "not valid TOML: " * sprint(showerror, e), :error))
        return nothing
    end
    return _raw(d, file, dirname(abspath(file)), issues)
end

# a parsed table, with its header checked and CSV paths made absolute against `dir`
function _raw(d::AbstractDict, file::AbstractString, dir::AbstractString, issues)
    for (k, f) in _HEADER_KEYS
        haskey(d, k) && !_check_value(d[k], f.type) &&
            (push!(issues, DiagnosticIssue(file, k, "must be " * _typename(f.type), :error)); return nothing)
        f.required && !haskey(d, k) &&
            (push!(issues, DiagnosticIssue(file, k, "required", :error)); return nothing)
    end
    d["schema"] == DIAGNOSTIC_SCHEMA ||
        (push!(issues, DiagnosticIssue(file, "schema", "this release reads schema $DIAGNOSTIC_SCHEMA", :error));
         return nothing)
    haskey(d, "kind") || haskey(d, "extends") ||
        (push!(issues, DiagnosticIssue(file, "kind", "required (or extends)", :error)); return nothing)
    return _Raw(String(file), _absolute_csv!(d, dir))
end

# Merges child into parent: tables key by key, channels by number, and other values
# replaced.
function _merge(parent::AbstractDict, child::AbstractDict)
    out = deepcopy(Dict{String,Any}(parent))
    for k in _OWN_KEYS
        delete!(out, k)
    end
    for (k, v) in child
        k in ("extends", "remove_channels") && continue
        if k == "channel" && haskey(out, "channel")
            # A channel of the same number takes the keys of the child, with each value
            # (filters, mirror) replaced whole, and a new number is added.
            byn = Dict(c["number"] => c for c in out["channel"] if haskey(c, "number"))
            for c in v
                n = get(c, "number", 0)
                byn[n] = haskey(byn, n) ? merge(byn[n], deepcopy(Dict{String,Any}(c))) : deepcopy(c)
            end
            out[k] = Any[byn[n] for n in sort(collect(keys(byn)))]
        elseif v isa AbstractDict && get(out, k, nothing) isa AbstractDict
            out[k] = _merge_table(out[k], v)
        else
            out[k] = deepcopy(v)
        end
    end
    if haskey(child, "remove_channels") && haskey(out, "channel")
        drop = Set(child["remove_channels"])
        out["channel"] = Any[c for c in out["channel"] if !(get(c, "number", 0) in drop)]
    end
    return out
end

# Keys that exclude each other, as alternatives within each group (a key, or keys given
# together). A file that gives one alternative drops the others that it inherits.
const _EXCLUSIVE_KEYS = ((("area_mm2",), ("area_part",), ("area_open",), ("area_history_csv",)),
                         (("center_part",), ("center_mm",)),
                         (("port",), ("theta_deg", "phi_deg")))

# the alternatives of each group that table `d` gives
_given_alternatives(d::AbstractDict) =
    [[alt for alt in group if any(k -> haskey(d, k), alt)] for group in _EXCLUSIVE_KEYS]

# Whether `d` gives another alternative of a group that contains key `k`. A required key
# is then not missing, since `port` stands for `theta_deg` and `phi_deg`.
_alternative_given(d::AbstractDict, k) =
    any(group -> any(alt -> k in alt, group) &&
                 any(alt -> !(k in alt) && any(x -> haskey(d, x), alt), group), _EXCLUSIVE_KEYS)

# returns the error, keyed by `path`, for a table that gives two alternatives of a group
function _check_exclusive(d::AbstractDict, path)
    for (group, given) in zip(_EXCLUSIVE_KEYS, _given_alternatives(d))
        length(given) > 1 &&
            throw(_KeyedError(path * "." * given[end][1],
                              "give one of " * join((join(a, " and ") for a in group), ", ")))
    end
end

function _merge_table(a::AbstractDict, b::AbstractDict)
    out = deepcopy(Dict{String,Any}(a))
    for (group, given) in zip(_EXCLUSIVE_KEYS, _given_alternatives(b))
        isempty(given) && continue
        foreach(alt -> alt in given || foreach(k -> delete!(out, k), alt), group)
    end
    for (k, v) in b
        out[k] = v isa AbstractDict && get(out, k, nothing) isa AbstractDict ? _merge_table(out[k], v) : deepcopy(v)
    end
    return out
end

function _resolve(id, raws::Dict{String,_Raw}, issues, seen = String[])
    r = raws[id]
    if id in seen
        push!(issues, DiagnosticIssue(r.file, "extends", "a cycle: " * join([seen; id], " → "), :error))
        return nothing
    end
    d = r.data
    if haskey(d, "extends")
        p = d["extends"]
        if !haskey(raws, p)
            push!(issues, DiagnosticIssue(r.file, "extends", "no definition \"$p\" on the search path", :error))
            return nothing
        end
        base = _resolve(p, raws, issues, [seen; id])
        base === nothing && return nothing
        data = _merge(base.data, d)
        chain = [base.chain; r.file]
        public = base.public && get(d, "public", true)
        name = get(d, "name", base.name)
    else
        data = deepcopy(d)
        delete!(data, "remove_channels")
        chain = [r.file]
        public = get(d, "public", true)
        name = get(d, "name", d["id"])
    end
    for k in ("id", "schema")
        data[k] = d[k]
    end
    return DiagnosticDefinition(d["id"], name, Symbol(data["kind"]), r.file, chain, public, data)
end

# ---- search path and configuration -----------------------------------------------------

"""
    diagnostic_config_path() -> String

The user configuration file that stores the diagnostic search path, under the key
`diagnostics.paths`. It is `BRIAREUS_CONFIG` if set, and otherwise
`%APPDATA%\\Briareus\\config.toml` on Windows,
`~/Library/Application Support/Briareus/config.toml` on macOS and
`\$XDG_CONFIG_HOME/briareus/config.toml` (default `~/.config`) elsewhere.
"""
function diagnostic_config_path()
    haskey(ENV, "BRIAREUS_CONFIG") && return ENV["BRIAREUS_CONFIG"]
    Sys.iswindows() && return joinpath(get(ENV, "APPDATA", homedir()), "Briareus", "config.toml")
    Sys.isapple() && return joinpath(homedir(), "Library", "Application Support", "Briareus", "config.toml")
    return joinpath(get(ENV, "XDG_CONFIG_HOME", joinpath(homedir(), ".config")), "briareus", "config.toml")
end

_read_config(file = diagnostic_config_path()) = isfile(file) ? TOML.parsefile(file) : Dict{String,Any}()

function _saved_paths()
    c = _read_config()
    p = get(get(c, "diagnostics", Dict{String,Any}()), "paths", String[])
    return String[x for x in p if x isa AbstractString]
end

const _SESSION_PATHS = String[]
const _PATHS_LOCK = ReentrantLock()

"""
    diagnostic_paths(; builtin = true) -> Vector{String}

The diagnostic search path, in order of precedence, where a later definition of an
`id` shadows an earlier one. The path consists of the built-in definitions
(`data/diagnostics`, unless `builtin = false`), the directories saved in the
configuration file ([`diagnostic_config_path`](@ref)), those of the environment
variable `BRIAREUS_DIAGNOSTICS` (separated by `;` on Windows, `:` elsewhere), and those
added for this Julia session ([`add_diagnostic_path`](@ref) with `save = false`).
"""
function diagnostic_paths(; builtin::Bool = true)
    env = filter(!isempty, split(get(ENV, "BRIAREUS_DIAGNOSTICS", ""), Sys.iswindows() ? ';' : ':'))
    p = String[]
    builtin && push!(p, _builtin_diagnostics())
    append!(p, _saved_paths())
    append!(p, String.(env))
    lock(() -> append!(p, _SESSION_PATHS), _PATHS_LOCK)
    return unique(p)
end

function _write_config(c)
    file = diagnostic_config_path()
    mkpath(dirname(file))
    open(io -> TOML.print(io, c; sorted = true), file, "w")
    return file
end

"""
    add_diagnostic_path(dir; save = true) -> Vector{String}

Add the directory `dir` to the diagnostic search path, after those already on it. With
`save = true`, the directory is stored in the configuration file
([`diagnostic_config_path`](@ref)), so later sessions find it. With `save = false`, it
is added only for this Julia session. Returns the search path
([`diagnostic_paths`](@ref)).
"""
function add_diagnostic_path(dir::AbstractString; save::Bool = true)
    isdir(dir) || throw(ArgumentError("no such directory: $dir"))
    d = normpath(abspath(dir))
    if save
        c = _read_config()
        t = get!(c, "diagnostics", Dict{String,Any}())
        p = String[x for x in get(t, "paths", String[])]
        d in p || push!(p, d)
        t["paths"] = p
        _write_config(c)
    else
        lock(() -> (d in _SESSION_PATHS || push!(_SESSION_PATHS, d)), _PATHS_LOCK)
    end
    return diagnostic_paths()
end

"""
    remove_diagnostic_path(dir; save = true) -> Vector{String}

Remove `dir` from the saved search path (`save = true`) or from the search path of this
session ([`add_diagnostic_path`](@ref)). Returns the search path.
"""
function remove_diagnostic_path(dir::AbstractString; save::Bool = true)
    d = normpath(abspath(dir))
    if save
        c = _read_config()
        t = get(c, "diagnostics", nothing)
        if t !== nothing && haskey(t, "paths")
            t["paths"] = String[x for x in t["paths"] if normpath(x) != d]
            _write_config(c)
        end
    else
        lock(() -> filter!(!=(d), _SESSION_PATHS), _PATHS_LOCK)
    end
    return diagnostic_paths()
end

# the definition files of a path entry, which is a file or the .toml files under a directory
function _definition_files(p::AbstractString)
    isfile(p) && return [p]
    isdir(p) || return String[]
    out = String[]
    for (root, dirs, files) in walkdir(p)
        sort!(dirs)
        append!(out, joinpath(root, f) for f in sort(files) if endswith(lowercase(f), ".toml"))
    end
    return out
end

# Reads every file on `paths`. Later ids shadow earlier ones, with a warning that names
# both, and two files in one entry with one id are an error.
function _read_all(paths, issues)
    raws = Dict{String,_Raw}()
    for p in paths
        isfile(p) || isdir(p) ||
            (push!(issues, DiagnosticIssue(p, "", "no such file or directory on the search path", :warning));
             continue)
        here = Dict{String,String}()
        for f in _definition_files(p)
            r = _read_raw(f, issues)
            r === nothing && continue
            id = r.data["id"]
            if haskey(here, id)
                push!(issues, DiagnosticIssue(f, "id", "\"$id\" is also defined in $(here[id])", :error))
                continue
            end
            here[id] = f
            haskey(raws, id) &&
                push!(issues, DiagnosticIssue(f, "id", "\"$id\" shadows $(raws[id].file)", :warning))
            raws[id] = r
        end
    end
    return raws
end

"""
    diagnostics(; paths = diagnostic_paths()) -> Dict{String,DiagnosticDefinition}

Every diagnostic definition on the search path (directories, read recursively, or
single files), resolved through `extends`, by `id`. A later definition of an `id`
shadows an earlier one, with a warning that names both files. A file with errors is
left out with a warning, and [`check_diagnostics`](@ref) reports all the errors.
"""
function diagnostics(; paths = diagnostic_paths())
    issues = DiagnosticIssue[]
    out = _definitions(paths, issues)
    for i in issues
        i.level === :missing && continue
        @warn sprint(show, i)
    end
    return out
end

_definitions(paths, issues) = _checked(_read_all(paths, issues), issues)

# Resolves and checks every definition of `raws`, leaving out those with errors or
# missing values.
function _checked(raws::Dict{String,_Raw}, issues)
    out = Dict{String,DiagnosticDefinition}()
    for id in sort(collect(keys(raws)))
        n = length(issues)
        d = _resolve(id, raws, issues)
        d === nothing && continue
        kind = _diagnostic_kind(d.kind)
        if kind === nothing
            push!(issues, DiagnosticIssue(d.file, "kind", "unknown kind \"$(d.kind)\"; registered kinds are " *
                                          join(_diagnostic_kind_names(), ", "), :error))
            continue
        end
        spec = kind.schema
        body = Dict(k => v for (k, v) in d.data if !haskey(_HEADER_KEYS, k) && !haskey(_PROVENANCE_KEYS, k) &&
                    k != "remove_channels")
        # The keys that the file sets come first, so that an error names the file, then
        # the resolved whole.
        own = Dict(k => v for (k, v) in raws[id].data if !haskey(_HEADER_KEYS, k) &&
                   !haskey(_PROVENANCE_KEYS, k))
        _check_table!(issues, d.file, "", own, spec; required = false)
        any(i -> i.level === :error, @view issues[n+1:end]) && continue
        _check_table!(issues, d.file, "", body, spec; required = true)
        any(i -> i.level in (:error, :missing), @view issues[n+1:end]) && continue
        out[id] = d
    end
    return out
end

"""
    diagnostic(id; paths = diagnostic_paths(), kwargs...)
    diagnostic(def::DiagnosticDefinition; kwargs...)

Build the instrument of definition `id` found on `paths` ([`diagnostics`](@ref)), or of
`def`, such as a [`DanteView`](@ref) for `kind = "xray_power"`. `kwargs` go to the
builder of the kind, for `xray_power` those of `DanteView` such as `pixels`, and replace
the values of the definition. A definition that lacks a value that the instrument needs,
such as a channel set that is not public, throws an error that names the key to supply.
"""
function diagnostic(id::AbstractString; paths = diagnostic_paths(), kwargs...)
    issues = DiagnosticIssue[]
    defs = _definitions(paths, issues)
    haskey(defs, id) && return diagnostic(defs[id]; kwargs...)
    mine = [i for i in issues if i.level !== :warning]
    throw(ArgumentError("no usable diagnostic \"$id\" on the search path" *
                        (isempty(mine) ? "" : ":\n" * join(sprint.(show, mine), "\n"))))
end

function diagnostic(def::DiagnosticDefinition; kwargs...)
    kind = _diagnostic_kind(def.kind)
    kind === nothing && throw(KeyError(def.kind))
    return kind.build(def; kwargs...)
end

"""
    check_diagnostics(; paths = diagnostic_paths()) -> Vector{DiagnosticIssue}

Read every definition on `paths`, resolve `extends`, check each definition against the
schema of its kind and build it, and return the problems found
([`DiagnosticIssue`](@ref)). The problems are errors (unknown keys, wrong types,
unreadable CSV files, unknown materials), values that a definition lacks to be built
(`:missing`) and warnings (shadowed ids, CSV tables that do not cover the energy range
of a channel). An empty result means that every definition builds.
"""
function check_diagnostics(; paths = diagnostic_paths())
    issues = DiagnosticIssue[]
    defs = _definitions(paths, issues)
    for id in sort(collect(keys(defs)))
        d = defs[id]
        try
            diagnostic(d)
        catch e
            e isa _MissingValue ? push!(issues, DiagnosticIssue(d.file, e.key, e.msg, :missing)) :
                push!(issues, DiagnosticIssue(d.file, e isa _KeyedError ? e.key : "",
                                              e isa _KeyedError ? e.msg : sprint(showerror, e), :error))
        end
        _coverage!(issues, d)
    end
    return issues
end

# errors a builder raises with the key that caused them
struct _MissingValue <: Exception
    key::String
    msg::String
end
struct _KeyedError <: Exception
    key::String
    msg::String
end
Base.showerror(io::IO, e::_MissingValue) = print(io, "[", e.key, "] ", e.msg)
Base.showerror(io::IO, e::_KeyedError) = print(io, "[", e.key, "] ", e.msg)

# CSV tables that do not cover 50 eV – 20 keV, the range of the unfold
function _coverage!(issues, d::DiagnosticDefinition)
    for c in get(d.data, "channel", Any[])
        for (k, f) in _csv_keys(c)
            isfile(f) || continue
            t = try TabulatedCurve(f) catch; continue end
            (t.E[1] > 50 || t.E[end] < 20_000) &&
                push!(issues, DiagnosticIssue(d.file, "channel[$(get(c, "number", "?"))].$k",
                                              "table spans $(t.E[1])–$(t.E[end]) eV instead of 50 eV–20 keV; " *
                                              (k == "response_csv" ? "values outside this range are zero" :
                                               "endpoint values are held outside this range"),
                                              :warning))
        end
    end
    return issues
end

function _csv_keys(d::AbstractDict, path = "")
    out = Pair{String,String}[]
    for (k, v) in d
        key = isempty(path) ? k : path * "." * k
        if endswith(k, "_csv") && v isa AbstractString
            push!(out, key => v)
        elseif v isa AbstractDict
            append!(out, _csv_keys(v, key))
        elseif v isa AbstractVector
            for (i, x) in enumerate(v)
                x isa AbstractDict && append!(out, _csv_keys(x, key * "[$i]"))
            end
        end
    end
    return out
end

# ---- standalone tables: a resolved definition carried elsewhere (a saved session) -------

"""
    diagnostic_table(def::DiagnosticDefinition; csv = identity) -> Dict{String,Any}

The resolved definition as a single standalone table, with no `extends`. It is the table of
a definition file that [`diagnostic_definition`](@ref) converts back to the same
definition. A session embeds its diagnostics this way, and `TOML.print` writes the table
as a file. Each CSV path (absolute in `def`) is replaced by `csv(path)`, e.g. the name of
a copy stored beside the table.
"""
function diagnostic_table(def::DiagnosticDefinition; csv = identity)
    d = deepcopy(def.data)
    d["name"] = def.name
    d["public"] = def.public
    _map_csv!(d, csv)
    return d
end

function _map_csv!(d::AbstractDict, f)
    for (k, v) in d
        if endswith(k, "_csv") && v isa AbstractString
            d[k] = String(f(v))
        elseif v isa AbstractDict
            _map_csv!(v, f)
        elseif v isa AbstractVector
            foreach(x -> x isa AbstractDict && _map_csv!(x, f), v)
        end
    end
    return d
end

"""
    diagnostic_definition(table; file = "", dir = pwd()) -> DiagnosticDefinition

The definition of a standalone table, which is the table of a definition file with
`kind` and no `extends` ([`diagnostic_table`](@ref)). The table is checked as a file on
the search path is, and CSV paths are relative to `dir`. `file` names the table in the
definition and in errors. Throws an `ArgumentError` that lists the problems when the
table has errors or lacks values that it needs.
"""
function diagnostic_definition(table::AbstractDict; file::AbstractString = "", dir::AbstractString = pwd())
    issues = DiagnosticIssue[]
    haskey(table, "extends") &&
        throw(ArgumentError("a standalone definition has no extends (\"$(table["extends"])\")"))
    r = _raw(deepcopy(Dict{String,Any}(table)), file, abspath(dir), issues)
    defs = r === nothing ? Dict{String,DiagnosticDefinition}() :
           _checked(Dict(r.data["id"] => r), issues)
    isempty(defs) && throw(ArgumentError("not a usable diagnostic definition:\n" *
                                         join(sprint.(show, issues), "\n")))
    return only(values(defs))
end

"""
    diagnostic_diff(a::DiagnosticDefinition, b::DiagnosticDefinition) -> Vector{String}

The keys whose values differ between two definitions (as in [`DiagnosticIssue`](@ref),
e.g. `channel[6].filters`), sorted. The result is empty when the definitions define the
same instrument and sources. CSV files are compared by content, and their paths are
ignored. `name` and `public` count as differences.
"""
function diagnostic_diff(a::DiagnosticDefinition, b::DiagnosticDefinition)
    fa, fb = _flat(diagnostic_table(a)), _flat(diagnostic_table(b))
    out = String[]
    for k in union(keys(fa), keys(fb))
        (haskey(fa, k) && haskey(fb, k) && isequal(_leaf(k, fa[k]), _leaf(k, fb[k]))) || push!(out, k)
    end
    return sort!(out)
end

# the value of a CSV path is its content
_leaf(k, v) = endswith(k, "_csv") && v isa AbstractString && isfile(v) ? read(v) : v

# Returns key paths => leaf values, with arrays of tables keyed by `number` where they have one.
function _flat(d::AbstractDict, path = "", out = Dict{String,Any}())
    for (k, v) in d
        key = isempty(path) ? k : path * "." * k
        if v isa AbstractDict
            _flat(v, key, out)
        elseif v isa AbstractVector && !isempty(v) && all(x -> x isa AbstractDict, v)
            for (i, x) in enumerate(v)
                _flat(x, key * (haskey(x, "number") ? "[$(x["number"])]" : "[$i]"), out)
            end
        else
            out[key] = v
        end
    end
    return out
end

# ---- kind "xray_power": broadband x-ray power diagnostics (Dante, Sentinel) ------------

const _FILTER_SPEC = Dict(
    "material" => DiagnosticField(String; doc = "a filter_transmission material, e.g. Mg, polyimide"),
    "thickness_um" => DiagnosticField(Real; doc = "µm"),
    "density_g_cm3" => DiagnosticField(Real; doc = "g/cm³; default the material's"),
    "transmission_csv" => DiagnosticField(String; doc = "measured transmission (energy eV, fraction)"))

const _MIRROR_SPEC = Dict(
    "kind" => DiagnosticField(String; doc = "SiO2 (calibrated), mlm (Rubery 2023's multilayer) or fresnel"),
    "angle_deg" => DiagnosticField(Real; doc = "grazing angle, degrees"),
    "material" => DiagnosticField(String; doc = "a fresnel mirror's material, e.g. C, Be, B4C"),
    "roughness_nm" => DiagnosticField(Real; doc = "a fresnel mirror's rms roughness; default 0"),
    "density_g_cm3" => DiagnosticField(Real; doc = "a fresnel mirror's density; default the material's"),
    "reflectivity_csv" => DiagnosticField(String; doc = "measured reflectivity (energy eV, fraction)"))

const _CHANNEL_SPEC = Dict(
    "number" => DiagnosticField(Integer; required = true),
    "energy_eV" => DiagnosticField(Real; doc = "nominal band energy; default the response's peak"),
    "solid_angle_sr" => DiagnosticField(Real; required = true),
    "filters" => DiagnosticField([_FILTER_SPEC]),
    "grid" => DiagnosticField(Real; doc = "open fraction of the grid or sieve; default 1"),
    "mirror" => DiagnosticField(_MIRROR_SPEC),
    "cathode" => DiagnosticField(String; doc = "XRD cathode: Al, Cr or Ni"),
    "sensitivity_csv" => DiagnosticField(String; doc = "measured detector sensitivity (energy eV, V/GW)"),
    "response_csv" => DiagnosticField(String; doc = "measured whole-channel response (energy eV, V/GW)"),
    "field_of_view_mm" => DiagnosticField(Real; doc = "collimated field of the channel, in place of the view field"))

# a line of sight, given as a NIF diagnostic port by name or as its angles
const _LOS_SPEC = Dict(
    "port" => DiagnosticField(String; doc = "a NIF diagnostic port, e.g. P143-274 (NIF_DIAGNOSTIC_PORTS); replaces theta_deg and phi_deg"),
    "theta_deg" => DiagnosticField(Real; required = true),
    "phi_deg" => DiagnosticField(Real; required = true))

const _XRAY_POWER_SPEC = Dict(
    "line_of_sight" => DiagnosticField(_LOS_SPEC; required = true),
    "view" => DiagnosticField(Dict(
        "through" => DiagnosticField(String; doc = "the aperture looked through (Tr's reference)"),
        "pixels" => DiagnosticField(Integer; doc = "rays per side"),
        "field_of_view_mm" => DiagnosticField(Real; doc = "collimated field: a disk of this diameter about the center"),
        "center_part" => DiagnosticField(String; doc = "the field's center: a part's centroid"),
        "center_mm" => DiagnosticField(Vector{Real}; doc = "the field's center: x, y, z"),
        "area_mm2" => DiagnosticField(Real; doc = "the area Tr is quoted over; default the aperture's"),
        "area_part" => DiagnosticField(String; doc = "Tr over this part's visible projected area"),
        "area_open" => DiagnosticField(Bool; doc = "Tr over the hole's open area at each time (its closure)"),
        "area_history_csv" => DiagnosticField(String; doc = "Tr over a measured area history (time ns, mm²)"))),
    "recording" => DiagnosticField(Dict(
        "mode" => DiagnosticField(String; doc = "history (a voltage history per channel)"))),
    "channel" => DiagnosticField([_CHANNEL_SPEC]; required = true),
    "remove_channels" => DiagnosticField(Vector{Real}; doc = "channel numbers to drop from the base"))

function _curve(path, key; extrapolate = :hold)
    try
        return TabulatedCurve(path; extrapolate)
    catch e
        throw(_KeyedError(key, "cannot read $path: " * sprint(showerror, e)))
    end
end

# Converts filter tables (`_FILTER_SPEC`) to `filter_transmission` pairs and measured
# curves, with `key(suffix)` naming a value in errors.
function _filters(fs::AbstractVector, key)
    filters = Pair{Symbol,Any}[]
    tables = TabulatedCurve[]
    for (i, f) in enumerate(fs)
        if haskey(f, "transmission_csv")
            (haskey(f, "material") || haskey(f, "thickness_um")) &&
                throw(_KeyedError(key("[$i]"), "give material and thickness_um, or transmission_csv"))
            push!(tables, _curve(f["transmission_csv"], key("[$i].transmission_csv")))
        else
            (haskey(f, "material") && haskey(f, "thickness_um")) ||
                throw(_KeyedError(key("[$i]"), "give material and thickness_um, or transmission_csv"))
            m = Symbol(f["material"])
            t = 1e-3 * f["thickness_um"]
            push!(filters, haskey(f, "density_g_cm3") ? m => (t, Float64(f["density_g_cm3"])) : m => t)
            try
                filter_transmission([filters[end]], 1.0; table = :henke)
            catch e
                throw(_KeyedError(key("[$i].material"), sprint(showerror, e)))
            end
        end
    end
    return filters, tables
end

# a mirror table (`_MIRROR_SPEC`) as a `DanteResponse` mirror
function _mirror(m::AbstractDict, key)
    if haskey(m, "reflectivity_csv")
        (haskey(m, "kind") || haskey(m, "angle_deg")) &&
            throw(_KeyedError(key(""), "give kind and angle_deg, or reflectivity_csv"))
        return _curve(m["reflectivity_csv"], key(".reflectivity_csv"))
    end
    (haskey(m, "kind") && haskey(m, "angle_deg")) ||
        throw(_KeyedError(key(""), "give kind and angle_deg, or reflectivity_csv"))
    k = Symbol(m["kind"])
    k in (:SiO2, :mlm, :fresnel) ||
        throw(_KeyedError(key(".kind"), "must be SiO2, mlm, or fresnel (or specify reflectivity_csv)"))
    k === :fresnel || all(x -> !haskey(m, x), ("material", "roughness_nm", "density_g_cm3")) ||
        throw(_KeyedError(key(""), "material, roughness_nm, and density_g_cm3 apply only to fresnel mirrors"))
    k === :mlm && m["angle_deg"] != 1.9 &&
        throw(_KeyedError(key(".angle_deg"),
                          "mlm reflectivity uses Rubery 2023 Fig. 8a at 1.9°; specify reflectivity_csv for other angles"))
    k === :fresnel || return (k, Float64(m["angle_deg"]))
    haskey(m, "material") || throw(_MissingValue(key(".material"), "missing Fresnel mirror material"))
    mat = Symbol(m["material"])
    try
        _composition(mat)
    catch e
        throw(_KeyedError(key(".material"), sprint(showerror, e)))
    end
    return GrazingMirror(mat, m["angle_deg"]; roughness = get(m, "roughness_nm", 0.0),
                         density = get(m, "density_g_cm3", nothing))
end

function _channel(c::AbstractDict)
    n = c["number"]
    key(k) = "channel[$n].$k"
    Ω = Float64(c["solid_angle_sr"])
    E0 = get(c, "energy_eV", NaN)
    fov = haskey(c, "field_of_view_mm") ? Float64(c["field_of_view_mm"]) : nothing
    fov === nothing || fov > 0 || throw(_KeyedError(key("field_of_view_mm"), "must be a positive diameter in mm"))
    if haskey(c, "response_csv")
        for k in ("filters", "grid", "mirror", "cathode", "sensitivity_csv")
            haskey(c, k) && throw(_KeyedError(key(k), "cannot be combined with response_csv"))
        end
        return _peak_energy(DanteResponse(n, E0; solid_angle = Ω, field_of_view = fov,
                                          response = _curve(c["response_csv"], key("response_csv"); extrapolate = :zero)))
    end
    filters, tables = _filters(get(c, "filters", Any[]), k -> key("filters" * k))
    mirror = haskey(c, "mirror") ? _mirror(c["mirror"], k -> key("mirror" * k)) : nothing
    if haskey(c, "sensitivity_csv")
        haskey(c, "cathode") && throw(_KeyedError(key("cathode"), "specify cathode or sensitivity_csv, not both"))
        cathode = _curve(c["sensitivity_csv"], key("sensitivity_csv"))
    else
        haskey(c, "cathode") || throw(_MissingValue(key("cathode"), "missing cathode or sensitivity_csv"))
        cathode = Symbol(c["cathode"])
        haskey(_XRD_FIT, cathode) ||
            throw(_KeyedError(key("cathode"), "no built-in XRD model for $cathode (Al, Cr, and Ni are supported); specify sensitivity_csv"))
    end
    g = Float64(get(c, "grid", 1.0))
    0 < g <= 1 || throw(_KeyedError(key("grid"), "must be an open fraction in (0, 1]"))
    return _peak_energy(DanteResponse(n, E0; filters, grid = g, mirror, cathode, solid_angle = Ω, tables,
                                      field_of_view = fov))
end

# a channel without a nominal energy takes the peak of its response
_peak_energy(c::DanteResponse) =
    isnan(c.energy) ? DanteResponse(c.number, c.E[argmax(c.R)], c.filters, c.tables, c.grid, c.mirror, c.cathode,
                                    c.response, c.solid_angle, c.E, c.R, c.field_of_view) : c

# Channels are built once per content, since the responses are costly to build. The cache
# is keyed on a copy of the channel tables, compared by content, and stores at most
# `_CHANNEL_CACHE_SIZE` sets. A full cache is emptied.
const _CHANNEL_CACHE = Dict{Any,Vector{DanteResponse}}()
const _CHANNEL_CACHE_LOCK = ReentrantLock()
const _CHANNEL_CACHE_SIZE = 64

function _channels(cs::AbstractVector)
    hit = lock(() -> get(_CHANNEL_CACHE, cs, nothing), _CHANNEL_CACHE_LOCK)
    hit === nothing || return hit
    numbers = [c["number"] for c in cs]
    allunique(numbers) || throw(_KeyedError("channel", "channel numbers must be unique"))
    ch = [_channel(c) for c in sort(cs; by = c -> c["number"])]
    lock(_CHANNEL_CACHE_LOCK) do
        length(_CHANNEL_CACHE) >= _CHANNEL_CACHE_SIZE && empty!(_CHANNEL_CACHE)
        _CHANNEL_CACHE[deepcopy(cs)] = ch
    end
    return ch
end

# Returns (θ, φ) of the line of sight of a definition, from its `port` in the NIF
# diagnostic port table (`port_angles(:nif, port)`) or from `theta_deg` and `phi_deg`.
# The diagnostic ports of Omega, H16I and the rest, are not tabulated.
function _line_of_sight(d::AbstractDict)
    los = d["line_of_sight"]
    _check_exclusive(los, "line_of_sight")
    haskey(los, "port") || return (los["theta_deg"], los["phi_deg"])
    haskey(d, "facility") || throw(_MissingValue("facility", "missing facility required to look up named port"))
    lowercase(d["facility"]) == "nif" ||
        throw(_KeyedError("line_of_sight.port", "no port table for facility \"$(d["facility"])\"; specify theta_deg and phi_deg"))
    try
        return port_angles(:nif, los["port"])
    catch e
        e isa KeyError || rethrow()
        throw(_KeyedError("line_of_sight.port", "no port \"$(los["port"])\" in the $(d["facility"]) port table"))
    end
end

function _build_xray_power(def::DiagnosticDefinition; kwargs...)
    d = def.data
    v = get(d, "view", Dict{String,Any}())
    mode = get(get(d, "recording", Dict{String,Any}()), "mode", "history")
    mode == "history" || throw(_KeyedError("recording.mode", "xray_power records a history"))
    cs = get(d, "channel", Any[])
    # (A definition without channels builds when the call supplies them, as `dante2()` does.)
    isempty(cs) && !haskey(kwargs, :channels) &&
        throw(_MissingValue("channel", "missing [[channel]] tables (extend \"$(def.id)\" to supply channels)"))
    _check_exclusive(v, "view")
    fov = haskey(v, "field_of_view_mm") ? Float64(v["field_of_view_mm"]) : nothing
    fov === nothing && (haskey(v, "center_part") || haskey(v, "center_mm")) &&
        throw(_KeyedError("view", "view center requires field_of_view_mm"))
    if haskey(v, "center_mm")
        length(v["center_mm"]) == 3 || throw(_KeyedError("view.center_mm", "must contain three coordinates in mm"))
        center = Vec3(Float64.(v["center_mm"])...)
    else
        center = haskey(v, "center_part") ? Symbol(v["center_part"]) : zero(Vec3)
    end
    # Without a field of view, the view looks through an aperture (by default the lower
    # entrance hole). With one, `through` is only the reference for Tr.
    through = haskey(v, "through") ? Symbol(v["through"]) : fov === nothing ? :leh_bottom : nothing
    area = haskey(v, "area_mm2") ? Float64(v["area_mm2"]) :
           haskey(v, "area_part") ? Symbol(v["area_part"]) :
           get(v, "area_open", false) ? :open :
           haskey(v, "area_history_csv") ? _curve(v["area_history_csv"], "view.area_history_csv") : nothing
    area === :open && through === nothing &&
        throw(_KeyedError("view.area_open", "requires through to define the open area"))
    kw = (; through, pixels = Int(get(v, "pixels", 400)), channels = isempty(cs) ? nothing : _channels(cs), area,
          field_of_view = fov, center)
    return DanteView(_line_of_sight(d)...; merge(kw, values(kwargs))...)
end

register_diagnostic_kind(:xray_power, _XRAY_POWER_SPEC, _build_xray_power)

# only the built-in definitions, which are the public ones and which user files cannot change
_builtin_diagnostic(id; kwargs...) = diagnostic(_builtin_definition(id); kwargs...)
function _builtin_definition(id)
    issues = DiagnosticIssue[]
    raws = _read_all([_builtin_diagnostics()], issues)
    defs = _checked(raws, issues)
    haskey(defs, id) && return defs[id]
    # A built-in may lack values that are not public, such as the channels of nif_dante2,
    # and is resolved for a constructor that supplies them. Errors in a built-in are
    # never expected.
    any(i -> i.level === :error, issues) && error("built-in diagnostic definitions: " * join(sprint.(show, issues), "\n"))
    return _resolve(id, raws, issues)
end

"""
    dante1(; kwargs...)

Returns NIF Dante 1, at port P143-274: θ 143.25°, φ 274°, 36.75° from the hohlraum axis
(NIF User Guide 2024-09, Table 5-1; [`NIF_DIAGNOSTIC_PORTS`](@ref)). The papers round the
angle to 37° (Rubery et al., RSI 2023; Rubery et al., PRL 132, 065104, 2024). The whole
target is viewed over the collimated field of 60 mm at TCC, which was ±30 mm in the 2004
design (Dewald et al., RSI 75, 3759, 2004). Tr is taken over the initial area of the
lower entrance hole, and the channels are those of [`dante1_responses`](@ref). The view
comes from the built-in definition `nif_dante1`, and `field_of_view = nothing` gives only
the view through the hole. Definitions on the search path do not change it;
`diagnostic("nif_dante1")` takes them ([`diagnostic`](@ref)). `kwargs` replace the
values of the definition with keywords of [`DanteView`](@ref).
"""
dante1(; kwargs...) = _builtin_diagnostic("nif_dante1"; kwargs...)

"""
    dante2(; kwargs...)

Returns NIF Dante 2, at port P64-350: θ 64°, φ 350° (NIF User Guide 2024-09, Table 5-1;
Rubery et al., RSI 2023). It is a shallow view through the upper entrance hole, from the
built-in definition `nif_dante2`. The channels and fields of view of Dante 2 are not
public, so the definition has none. The view therefore looks through the hole with the
channels of Dante 1 as an *assumption* ([`dante1_responses`](@ref)), without their
per-channel fields. `kwargs` replace these defaults with keywords of
[`DanteView`](@ref), such as the `channels` of a group. `diagnostic("nif_dante2")` takes
definitions from the search path, where the channels can be given in a file that
extends `nif_dante2`.

The built-in definition `nif_dante2_surrogate` is a second assumption for the same port.
It places the latest public Dante 1 configuration, with its 60 mm field of view, on the
Dante 2 line of sight, and `diagnostic("nif_dante2_surrogate")` builds it.
"""
dante2(; kwargs...) =
    _builtin_diagnostic("nif_dante2"; merge((; channels = _with_field.(dante1_responses(), nothing)), values(kwargs))...)

# ---- kind "xray_imager": pinhole x-ray imagers (SXI, G-LEH, GXD) -----------------------

const _XRAY_IMAGER_SPEC = Dict(
    "line_of_sight" => DiagnosticField(_LOS_SPEC; required = true),
    "optic" => DiagnosticField(Dict(
        "kind" => DiagnosticField(String; required = true, doc = "pinhole"),
        "diameter_um" => DiagnosticField(Real; required = true, doc = "µm"),
        "distance_mm" => DiagnosticField(Real; required = true, doc = "pinhole from the object (TCC), mm"),
        "magnification" => DiagnosticField(Real; required = true),
        "energy_eV" => DiagnosticField(Real; doc = "photon energy of the diffraction blur; default as XrayImager")); required = true),
    "filters" => DiagnosticField([_FILTER_SPEC]; required = true),
    "mirror" => DiagnosticField(_MIRROR_SPEC),
    "detector" => DiagnosticField(Dict(
        "kind" => DiagnosticField(String; doc = "ccd, hcmos, mcp or image_plate (descriptive)"),
        "pixel_um" => DiagnosticField(Real; doc = "detector pixel, µm"),
        "pixels" => DiagnosticField(Vector{Real}; doc = "detector pixels across and down"),
        "absorber" => DiagnosticField(String; doc = "the absorbing layer's material, e.g. Si"),
        "absorber_um" => DiagnosticField(Real; doc = "the absorbing layer's thickness, µm"),
        "efficiency_csv" => DiagnosticField(String; doc = "measured detection efficiency (energy eV, fraction)"));
        required = true),
    "view" => DiagnosticField(Dict(
        "width_mm" => DiagnosticField(Real; doc = "object-plane field; default the detector's extent / M"),
        "pixels" => DiagnosticField(Integer; doc = "object-plane samples per side; default 256"),
        "center_part" => DiagnosticField(String; doc = "the field's center: a part's centroid"),
        "center_mm" => DiagnosticField(Vector{Real}; doc = "the field's center: x, y, z"),
        "up" => DiagnosticField(Vector{Real}; doc = "the image's up, a chamber direction; default z"))),
    "recording" => DiagnosticField(Dict(
        "mode" => DiagnosticField(String; doc = "integrated or gated"),
        "times_ns" => DiagnosticField(Vector{Real}; doc = "gated: the frames' times"),
        "gate_ns" => DiagnosticField(Real; doc = "gated: the gate's FWHM"),
        "gate_shape" => DiagnosticField(String; doc = "gated: gaussian (default) or square"))))

# the absorbing layer or measured efficiency of the detector (a `detector` table), as
# `_detection` takes it
function _detector(det::AbstractDict)
    if haskey(det, "efficiency_csv")
        (haskey(det, "absorber") || haskey(det, "absorber_um")) &&
            throw(_KeyedError("detector.efficiency_csv", "give absorber and absorber_um, or efficiency_csv"))
        return _curve(det["efficiency_csv"], "detector.efficiency_csv")
    elseif haskey(det, "absorber") || haskey(det, "absorber_um")
        (haskey(det, "absorber") && haskey(det, "absorber_um")) ||
            throw(_KeyedError("detector", "give absorber and absorber_um together"))
        detector = (Symbol(det["absorber"]), 1e-3 * det["absorber_um"])
        try
            _detection(detector, 1000.0)
        catch e
            throw(_KeyedError("detector.absorber", sprint(showerror, e)))
        end
        return detector
    end
    throw(_MissingValue("detector", "missing detector absorber and absorber_um, or efficiency_csv"))
end

# the center of the object-plane field (a `view` table)
function _view_center(v::AbstractDict)
    haskey(v, "center_part") && haskey(v, "center_mm") &&
        throw(_KeyedError("view.center_mm", "specify either center_part or center_mm, not both"))
    return haskey(v, "center_part") ? Symbol(v["center_part"]) :
           haskey(v, "center_mm") ? Vec3(Float64.(v["center_mm"])...) : zero(Vec3)
end

# the mode and gates of the recording (a `recording` table), as keywords of the instrument
function _recording(rec::AbstractDict, kind)
    mode = Symbol(get(rec, "mode", "integrated"))
    mode in (:integrated, :gated) || throw(_KeyedError("recording.mode", "$kind must use integrated or gated recording"))
    if mode === :gated
        haskey(rec, "times_ns") || throw(_MissingValue("recording.times_ns", "missing gated frame times"))
        haskey(rec, "gate_ns") || throw(_MissingValue("recording.gate_ns", "missing gate FWHM"))
    end
    return (; mode, times = Float64.(get(rec, "times_ns", Float64[])), gate = Float64(get(rec, "gate_ns", 0.0)),
            gate_shape = Symbol(get(rec, "gate_shape", "gaussian")))
end

function _build_xray_imager(def::DiagnosticDefinition; kwargs...)
    d = def.data
    o, det = d["optic"], d["detector"]
    v = get(d, "view", Dict{String,Any}())
    rec = get(d, "recording", Dict{String,Any}())
    o["kind"] == "pinhole" || throw(_KeyedError("optic.kind", "must be pinhole (only pinhole optics are supported)"))
    M = Float64(o["magnification"])
    filters, tables = _filters(d["filters"], k -> "filters" * k)
    mirror = haskey(d, "mirror") ? _mirror(d["mirror"], k -> "mirror" * k) : nothing
    detector = _detector(det)
    pixel = 1e-3 * get(det, "pixel_um", 0.0)
    width = if haskey(v, "width_mm")
        Float64(v["width_mm"])
    elseif haskey(det, "pixels") && haskey(det, "pixel_um")
        maximum(det["pixels"]) * pixel / M
    else
        throw(_MissingValue("view.width_mm", "missing object-plane field width (or detector pixels and pixel_um)"))
    end
    kw = (; pinhole = 1e-3 * o["diameter_um"], distance = Float64(o["distance_mm"]), magnification = M,
          width, pixels = Int(get(v, "pixels", 256)), center = _view_center(v),
          up = Vec3(Float64.(get(v, "up", [0.0, 0.0, 1.0]))...), filters, tables, mirror, detector,
          detector_pixel = pixel, energy = haskey(o, "energy_eV") ? Float64(o["energy_eV"]) : nothing,
          _recording(rec, "xray_imager")...)
    return XrayImager(_line_of_sight(d)...; merge(kw, values(kwargs))...)
end

register_diagnostic_kind(:xray_imager, _XRAY_IMAGER_SPEC, _build_xray_imager)

# ---- kind "radiography": backlit radiographs (area backlighters, point projection) -------

const _RADIOGRAPHY_SPEC = Dict(
    "line_of_sight" => DiagnosticField(_LOS_SPEC; required = true),
    "backlighter" => DiagnosticField(Dict(
        "line" => DiagnosticField(String; doc = "the He-α element, e.g. Ge"),
        "line_keV" => DiagnosticField(Real; doc = "the line energy, in place of line"),
        "foil_part" => DiagnosticField(String; doc = "the backlighter foil's part; default backlighter"),
        "angular" => DiagnosticField(String; doc = "isotropic (default) or lambertian"),
        "prepulse" => DiagnosticField(Bool; doc = "the CE class with a picket or pre-pulse"),
        "ce" => DiagnosticField(Real; doc = "a conversion efficiency in place of the model's (fraction)"),
        "pulse_ns" => DiagnosticField(Real; doc = "the backlighter's flat-top pulse"),
        "start_ns" => DiagnosticField(Real; doc = "the pulse's start; default 0")); required = true),
    "optic" => DiagnosticField(Dict(
        "kind" => DiagnosticField(String; required = true, doc = "pinhole or projection"),
        "diameter_um" => DiagnosticField(Real; doc = "pinhole diameter, µm"),
        "distance_mm" => DiagnosticField(Real; doc = "pinhole from the object (TCC), mm"),
        "magnification" => DiagnosticField(Real; doc = "pinhole: the detector's distance is distance_mm (1 + M)"));
        required = true),
    "filters" => DiagnosticField([_FILTER_SPEC]; required = true),
    "detector" => DiagnosticField(Dict(
        "kind" => DiagnosticField(String; doc = "ccd, hcmos, mcp or image_plate (descriptive)"),
        "distance_mm" => DiagnosticField(Real; doc = "the detector from the object (TCC), mm"),
        "pixel_um" => DiagnosticField(Real; doc = "detector pixel, µm"),
        "pixels" => DiagnosticField(Vector{Real}; doc = "detector pixels across and down"),
        "absorber" => DiagnosticField(String; doc = "the absorbing layer's material, e.g. Si"),
        "absorber_um" => DiagnosticField(Real; doc = "the absorbing layer's thickness, µm"),
        "efficiency_csv" => DiagnosticField(String; doc = "measured detection efficiency (energy eV, fraction)"));
        required = true),
    "view" => DiagnosticField(Dict(
        "width_mm" => DiagnosticField(Real; doc = "object-plane field"),
        "pixels" => DiagnosticField(Integer; doc = "object-plane samples per side; default 128"),
        "center_part" => DiagnosticField(String; doc = "the field's center: a part's centroid"),
        "center_mm" => DiagnosticField(Vector{Real}; doc = "the field's center: x, y, z"),
        "up" => DiagnosticField(Vector{Real}; doc = "the image's up, a chamber direction; default z"))),
    "recording" => DiagnosticField(Dict(
        "mode" => DiagnosticField(String; doc = "integrated or gated"),
        "times_ns" => DiagnosticField(Vector{Real}; doc = "gated: the frames' times"),
        "gate_ns" => DiagnosticField(Real; doc = "gated: the gate's FWHM"),
        "gate_shape" => DiagnosticField(String; doc = "gated: gaussian (default) or square"))))

function _build_radiography(def::DiagnosticDefinition; kwargs...)
    d = def.data
    s, o, det = d["backlighter"], d["optic"], d["detector"]
    v = get(d, "view", Dict{String,Any}())
    haskey(s, "line") && haskey(s, "line_keV") &&
        throw(_KeyedError("backlighter.line_keV", "specify either line or line_keV, not both"))
    line = haskey(s, "line_keV") ? Float64(s["line_keV"]) :
           haskey(s, "line") ? Symbol(s["line"]) :
           throw(_MissingValue("backlighter.line", "missing backlighter He-α element"))
    line isa Symbol && !haskey(_HEALPHA_KEV, line) &&
        throw(_KeyedError("backlighter.line", "no built-in He-α line energy for $line; specify line_keV"))
    angular = Symbol(get(s, "angular", "isotropic"))
    angular in (:isotropic, :lambertian) || throw(_KeyedError("backlighter.angular", "must be isotropic or lambertian"))
    kind = o["kind"]
    kind in ("pinhole", "projection") || throw(_KeyedError("optic.kind", "must be pinhole or projection"))
    if kind == "pinhole"
        haskey(o, "diameter_um") || throw(_MissingValue("optic.diameter_um", "missing pinhole diameter"))
        haskey(o, "distance_mm") || throw(_MissingValue("optic.distance_mm", "missing pinhole distance from object"))
        haskey(o, "magnification") && haskey(det, "distance_mm") &&
            throw(_KeyedError("optic.magnification", "specify either optic.magnification or detector.distance_mm, not both"))
        p = Float64(o["distance_mm"])
        distance = haskey(o, "magnification") ? p * (1 + o["magnification"]) :
                   haskey(det, "distance_mm") ? Float64(det["distance_mm"]) :
                   throw(_MissingValue("detector.distance_mm", "missing detector distance (or optic.magnification)"))
        optic = (; pinhole = 1e-3 * o["diameter_um"], pinhole_distance = p)
    else
        for k in ("diameter_um", "distance_mm", "magnification")
            haskey(o, k) && throw(_KeyedError("optic." * k, "is not valid for a point projection"))
        end
        haskey(det, "distance_mm") || throw(_MissingValue("detector.distance_mm", "missing detector distance"))
        distance = Float64(det["distance_mm"])
        optic = (;)
    end
    filters, tables = _filters(d["filters"], k -> "filters" * k)
    detector = _detector(det)
    haskey(s, "pulse_ns") || throw(_MissingValue("backlighter.pulse_ns", "missing backlighter pulse length"))
    haskey(v, "width_mm") || throw(_MissingValue("view.width_mm", "missing object-plane field width"))
    kw = (; line, distance, optic..., width = Float64(v["width_mm"]), pixels = Int(get(v, "pixels", 128)),
          center = _view_center(v), up = Vec3(Float64.(get(v, "up", [0.0, 0.0, 1.0]))...), filters, tables,
          detector, detector_pixel = 1e-3 * get(det, "pixel_um", 0.0),
          foil = Symbol(get(s, "foil_part", "backlighter")), angular, prepulse = get(s, "prepulse", false),
          ce = haskey(s, "ce") ? Float64(s["ce"]) : nothing, pulse = Float64(s["pulse_ns"]),
          start = Float64(get(s, "start_ns", 0.0)), _recording(get(d, "recording", Dict{String,Any}()), "radiography")...)
    return Radiograph(_line_of_sight(d)...; merge(kw, values(kwargs))...)
end

register_diagnostic_kind(:radiography, _RADIOGRAPHY_SPEC, _build_radiography)

# ---- kind "line_of_sight": instruments defined by their line of sight only ---------------

const _LINE_OF_SIGHT_RADIATION = ("x-ray", "neutron", "gamma", "particle")

const _LINE_OF_SIGHT_SPEC = Dict(
    "line_of_sight" => DiagnosticField(_LOS_SPEC; required = true),
    "radiation" => DiagnosticField(String; doc = "the detected radiation: x-ray (default), neutron, gamma, or particle"),
    "view" => DiagnosticField(Dict(
        "field_of_view_mm" => DiagnosticField(Real; doc = "the field diameter at the center; default 0, a line"),
        "center_part" => DiagnosticField(String; doc = "the field's center: a part's centroid"),
        "center_mm" => DiagnosticField(Vector{Real}; doc = "the field's center: x, y, z"))))

function _build_line_of_sight(def::DiagnosticDefinition; kwargs...)
    r = get(def.data, "radiation", "x-ray")
    r in _LINE_OF_SIGHT_RADIATION ||
        throw(_KeyedError("radiation", "must be x-ray, neutron, gamma, or particle"))
    return sight_line(def; kwargs...)
end

register_diagnostic_kind(:line_of_sight, _LINE_OF_SIGHT_SPEC, _build_line_of_sight)
