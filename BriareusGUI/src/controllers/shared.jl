# This file contains small helpers shared by the controllers: error messages, text-field
# parsing, number display, and the background-job runner. Long jobs cancel through the
# core callbacks, since `optimize_pointing` and `clearance` stop when their callback
# returns `true`.

# Return the first line of an exception's message for the window, without the exception
# type that `showerror` prints first, such as "ArgumentError: ". The full error is written
# to the debug log.
function _errmsg(err)
    text = sprint(showerror, err)
    @debug "error shown in the window" text
    line = String(first(split(text, '\n')))
    prefix = string(nameof(typeof(err)), ": ")
    return startswith(line, prefix) ? line[ncodeunits(prefix)+1:end] : line
end

# Return whether `path` is an existing file. `isfile` throws an `IOError` on Windows for a
# path on a network share that cannot be reached, and this function returns `false` there.
function _file_exists(path::AbstractString)
    try
        return isfile(path)
    catch err
        err isa Base.IOError || rethrow()
        return false
    end
end

# Run a background computation, capturing its outcome as `(; value, err)`.
_try_job(job) = try
    (; value = job(), err = nothing)
catch err
    (; value = nothing, err)
end

# Run `job` on a worker thread (`spawn`) or inline. The function is not specialized on
# `job`, because inferring the inline branch for a job closure inferred the whole job on
# the calling (GUI) thread before the spawn. That took 0.6–0.9 s at the first CAD import
# or the first restored part.
Base.@nospecializeinfer _run_job(@nospecialize(job), spawn::Bool) =
    spawn ? errormonitor(Threads.@spawn job()) : job()

# Pass a worker's outcome `out` to the GUI thread (`deliver`) as `apply(out)`, compiled
# here first. Otherwise, the first call of a commit compiles on the GUI thread, which
# takes most of a second for a workspace import commit. Once the method is compiled,
# `precompile` only looks it up.
function _deliver_compiled(deliver, apply, out)
    precompile(apply, (typeof(out),))
    deliver(() -> apply(out))
end

# Return the runner for background computations. It runs them inline, or with `spawn[]`
# on a worker whose result is applied on the GUI thread through `deliver[]`.
function _runner(spawn::Base.RefValue{Bool}, deliver::Base.RefValue{Any})
    return function (job, apply)
        d = deliver[]
        _run_job(() -> (out = _try_job(job); d(() -> apply(out))), spawn[])
        return nothing
    end
end

"""
    display_number(x) -> String

Format a number as text-field text. The text is the shortest decimal form when that is
short, or the value rounded to 6 significant digits otherwise. The stored value stays exact
until the field is edited.
"""
function display_number(x::Real)
    x isa Integer && return string(x)
    isinteger(x) && abs(x) < 1e15 && return string(Int(x))
    s = string(x)
    return length(s) <= 8 ? s : @sprintf("%.6g", x)
end

# Parse a number text field entry (finite; positive / nonnegative when asked).
function _parse_number(str::AbstractString, what::AbstractString; positive::Bool = false,
                       nonnegative::Bool = false)
    v = tryparse(Float64, strip(str))
    (v === nothing || !isfinite(v)) && throw(ArgumentError("$what must be a number"))
    positive && v <= 0 && throw(ArgumentError("$what must be positive"))
    nonnegative && v < 0 && throw(ArgumentError("$what must not be negative"))
    return v
end
_parse_number(x::Real, what::AbstractString; kwargs...) = _parse_number(string(x), what; kwargs...)

"""
    counted(n, word, plural = word * "s") -> String

Format count `n` with `word` in the singular or with `plural`, as in "1 beam" and
"3 beams". Pass `plural` for an irregular plural: `counted(2, "line of sight", "lines of
sight")` returns "2 lines of sight".
"""
counted(n::Integer, word::AbstractString, plural::AbstractString = word * "s") =
    string(n, " ", n == 1 ? word : plural)

# Flux in TW/mm² as W/cm² text, or an en dash for an undefined flux.
_wcm2(x::Real) = _or_dash(v -> @sprintf("%.3g", to_Wcm2(v)), x)

# Return `f(x)` when `x` is finite, and an en dash otherwise. Every quantity that the
# window shows and that can be undefined, such as a nonuniformity of zero flux, goes
# through this function, so that no "NaN" or "Inf" reaches the window.
_or_dash(f, x::Real) = isfinite(x) ? f(x) : "–"

# Return a fraction as a percentage with `d` decimals, or an en dash when it is undefined.
_pct_or_dash(x::Real, d::Integer = 1) = _or_dash(v -> @sprintf("%.*f%%", d, 100v), x)

# Return a number with `d` significant digits, or an en dash when it is undefined.
_sig_or_dash(x::Real, d::Integer = 4) = _or_dash(v -> @sprintf("%.*g", d, v), x)

# Seconds as elapsed-time text.
_seconds(t::Real) = t < 90 ? @sprintf("%.0f s", t) : @sprintf("%.1f min", t / 60)

# Write an observable only when its value changes (Observables notify on every write).
_assign!(obs, v) = (isequal(obs[], v) || (obs[] = v); obs)
