# The plots of a session as data, and their exports. `plot_data` returns what one plot
# shows, `plot_payload` converts that data to values that a JSON writer accepts, and
# `export_plot` writes the data to a file. A consumer draws a plot from the payload, and
# every view of a plot, docked or in a separate window, exports through `export_plot`.

"""
The plots that [`plot_data`](@ref), [`plot_payload`](@ref), and [`export_plot`](@ref)
accept, each with the file format that `export_plot` writes.
"""
const PLOT_FORMATS = (; flux_map = "csv", foil_map = "csv", xray_image = "csv", time_chart = "csv", sweep_chart = "csv",
                      diagnostic_image = "csv", slice = "svg", corridor = "svg", roe_ports = "svg", rz = "csv")

const _PLOT_LABELS = (; flux_map = "the flux map", foil_map = "the foil map", xray_image = "the x-ray image",
                      time_chart = "the time chart",
                      sweep_chart = "the sweep chart", diagnostic_image = "the diagnostic image", slice = "the 1ω slice",
                      corridor = "the keep-out map", roe_ports = "the port map", rz = "the r–z view")

_check_plot(name::Symbol) = haskey(PLOT_FORMATS, name) ? name :
    throw(ArgumentError("no plot $name; the plots are $(join(keys(PLOT_FORMATS), ", "))"))

"""
    plot_data(sess::DesignSession, name::Symbol; chart = sess.time.chart[], id = "", frame = 0)

Return what plot `name` of the session shows, or `nothing` when the plot has no content.

| Plot | Content |
|---|---|
| `:flux_map` | [`flux_map`](@ref) of the latest drive evaluation |
| `:foil_map` | [`foil_map`](@ref) of the latest drive evaluation |
| `:xray_image` | The image of the image view: the x-ray image along a view ([`xray_image!`](@ref)), or the diagnostic image shown there ([`show_diagnostic_image!`](@ref)) |
| `:time_chart` | [`time_chart`](@ref) for `chart`, one of `TIME_CHARTS` |
| `:rz` | The chamber section at y = 0 and x ≥ 0, projected beams, and active models at the cursor time |
| `:sweep_chart` | [`sweep_chart`](@ref) |
| `:diagnostic_image` | [`diagnostic_image`](@ref) of the recorded imager `id`, for `frame` |
| `:slice` | [`slice_drawing`](@ref) of the TaLIS row under inspection |
| `:corridor` | [`corridor_drawing`](@ref) of the keep-out map |
| `:roe_ports` | [`roe_port_drawing`](@ref) of the latest outage scan |

The charts always return a chart. A chart without series has a message in `empty`.
"""
function plot_data(sess::DesignSession, name::Symbol; chart::Symbol = sess.time.chart[], id::AbstractString = "",
                   frame::Integer = 0)
    _check_plot(name)
    name === :flux_map && return flux_map(sess.drive)
    name === :foil_map && return foil_map(sess.drive)
    name === :xray_image && return sess.drive.image[]
    name === :time_chart && return time_chart(sess, chart)
    name === :rz && return _rz_chart(sess)
    name === :sweep_chart && return sweep_chart(sess)
    name === :diagnostic_image && return diagnostic_image(sess, id, frame)
    if name === :slice
        f = sess.talis.focus[]
        return f === nothing || f.slice === nothing ? nothing : slice_drawing(f.slice, sess.target.target[])
    elseif name === :corridor
        m = sess.corridor.map[]
        return m === nothing ? nothing : corridor_drawing(m; tight = sess.talis.tight[])
    end
    return roe_port_drawing(sess.roe, sess.target.target[])
end

"""
    json_ready(x)

Convert plot data to values that a JSON writer accepts without options. A `NamedTuple` or
dictionary becomes a `Dict{String,Any}`, a symbol becomes a string, and a range or tuple
becomes a vector. A number that is not finite becomes `nothing`, which JSON writes as
`null`. A matrix `A` becomes a vector of rows, so that element `[j][i]` of the result is
`A[i, j]`. For an image with `values[i, j]` at `(x[i], y[j])`, each row then contains
the values at one `y`.
"""
json_ready(x::AbstractString) = String(x)
json_ready(x::Symbol) = String(x)
json_ready(x::Bool) = x
json_ready(x::Integer) = x
json_ready(x::Real) = isfinite(x) ? Float64(x) : nothing
json_ready(::Union{Nothing,Missing}) = nothing
json_ready(x::NamedTuple) = Dict{String,Any}(String(k) => json_ready(v) for (k, v) in pairs(x))
json_ready(x::AbstractDict) = Dict{String,Any}(String(k) => json_ready(v) for (k, v) in x)
json_ready(x::AbstractMatrix) = [json_ready(view(x, :, j)) for j in axes(x, 2)]
json_ready(x::AbstractVector{<:AbstractFloat}) =
    all(isfinite, x) ? collect(Float64, x) : Union{Float64,Nothing}[json_ready(v) for v in x]
json_ready(x::AbstractVector{<:AbstractString}) = collect(String, x)
json_ready(x::Union{AbstractVector,Tuple}) = Any[json_ready(v) for v in x]

"""
    plot_payload(sess::DesignSession, name::Symbol; kwargs...) -> Union{Nothing,Dict{String,Any}}

Return [`plot_data`](@ref) for plot `name` as a JSON object ([`json_ready`](@ref)), or
`nothing` when the plot has no content. The keys are the field names of the plot data.
The keyword arguments are those of `plot_data`.
"""
function plot_payload(sess::DesignSession, name::Symbol; kwargs...)
    data = plot_data(sess, name; kwargs...)
    return data === nothing ? nothing : json_ready(data)
end

# Return a CSV field, quoted when it contains commas, quotes, or line breaks (RFC 4180).
_csv_field(s::AbstractString) =
    any(c -> c in (',', '"', '\n', '\r'), s) ? "\"" * replace(s, "\"" => "\"\"") * "\"" : String(s)

# Join a title or label onto one comment line.
_one_line(s::AbstractString) = replace(s, r"\s*[\r\n]+\s*" => " ")

"""
    write_chart_csv(path, chart) -> path

Write a chart ([`time_chart`](@ref), [`sweep_chart`](@ref)) to `path` as CSV. Three comment
lines give the title, x-axis label, and y-axis labels. The table then has one row
per point, with the columns `series`, `axis` (`left` or `right`), `x`, and `y`, because
the series of one chart can have different x values. A chart without series throws an
`ArgumentError` with the chart's `empty` message.
"""
function write_chart_csv(path::AbstractString, chart)
    sides = Pair{String,Any}["left" => chart.left]
    chart.right === nothing || push!(sides, "right" => chart.right)
    any(a -> !isempty(a[2].series), sides) ||
        throw(ArgumentError("no chart to export" * (isempty(chart.empty) ? "" : ": " * chart.empty)))
    open(path, "w") do io
        println(io, "# ", _one_line(chart.title))
        println(io, "# x: ", _one_line(chart.xlabel))
        println(io, "# ", join((side * ": " * _one_line(a.label) for (side, a) in sides), "; "))
        println(io, "series,axis,x,y")
        for (side, a) in sides, s in a.series, k in eachindex(s.x)
            println(io, _csv_field(s.label), ",", side, ",", @sprintf("%.6g", s.x[k]), ",", @sprintf("%.6g", s.y[k]))
        end
    end
    return path
end

"""
    write_image_csv(path, image) -> path

Write an image or map to `path` as CSV. The image is `(; x, y, values, title)` with
`values[i, j]` at `(x[i], y[j])`, as returned by [`flux_map`](@ref) and
[`diagnostic_image`](@ref). A comment line gives the title, with the image's `unit` when
it has one. The header row contains the x coordinates, and each later row contains one y
coordinate and the values at that `y`. The first header cell names both axes, from the
image's `ylabel` and `xlabel`, or as `y_mm` and `x_mm` when the image has no labels.
"""
function write_image_csv(path::AbstractString, image)
    xl = hasproperty(image, :xlabel) ? _one_line(image.xlabel) : "x_mm"
    yl = hasproperty(image, :ylabel) ? _one_line(image.ylabel) : "y_mm"
    title = _one_line(image.title) * (hasproperty(image, :unit) ? ", " * image.unit : "")
    x, y, values = image.x, image.y, image.values
    open(path, "w") do io
        println(io, "# ", title, "; rows: ", yl, ", columns: ", xl)
        println(io, _csv_field(yl * "\\" * xl), ",", join((@sprintf("%.6g", a) for a in x), ","))
        for j in eachindex(y)
            println(io, @sprintf("%.6g", y[j]), ",", join((@sprintf("%.6g", values[i, j]) for i in eachindex(x)), ","))
        end
    end
    return path
end

"""
    write_slice_svg(path, slice) -> path

Write the plane across a 1ω beamlet (`Briareus.omega1_slice`) to `path` as an SVG drawing
(`Briareus.omega1_slice_svg`).
"""
write_slice_svg(path::AbstractString, slice) = (write(path, omega1_slice_svg(slice)); path)

"""
    export_plot(sess::DesignSession, name::Symbol, path; kwargs...) -> path

Write plot `name` of the session to `path` in the plot's format ([`PLOT_FORMATS`](@ref)),
and report the file on the status line. The keyword arguments are those of
[`plot_data`](@ref). A plot without content throws an `ArgumentError`.

| Plot | File |
|---|---|
| `:flux_map`, `:foil_map`, `:xray_image`, `:diagnostic_image` | [`write_image_csv`](@ref) |
| `:time_chart`, `:sweep_chart`, `:rz` | [`write_chart_csv`](@ref) |
| `:slice` | [`write_slice_svg`](@ref) |
| `:corridor` | `Briareus.write_corridor_map_svg`, with the tight threshold of the TaLIS settings |
| `:roe_ports` | `Briareus.write_port_map_svg`, with the units colored by tier |
"""
function export_plot(sess::DesignSession, name::Symbol, path::AbstractString; kwargs...)
    _check_plot(name)
    label = _PLOT_LABELS[name]
    none(hint) = throw(ArgumentError("no $(label[5:end]) to export: " * hint))
    if name === :slice
        f = sess.talis.focus[]
        (f === nothing || f.slice === nothing) && none("inspect a 1ω row of the TaLIS report first")
        write_slice_svg(path, f.slice)
    elseif name === :corridor
        m = sess.corridor.map[]
        m === nothing && none("show the map first")
        write_corridor_map_svg(path, m; tight = sess.talis.tight[])
    elseif name === :roe_ports
        r = sess.roe.report[]
        r === nothing && none("run the outage scan first")
        write_port_map_svg(path, r, sess.roe.inputs[][2])
    elseif name in (:time_chart, :sweep_chart, :rz)
        write_chart_csv(path, plot_data(sess, name; kwargs...))
    else
        image = plot_data(sess, name; kwargs...)
        image === nothing && none(name === :flux_map ? "compute the drive first" :
                                  name === :foil_map ? "compute the drive of a design with a backlighter foil first" :
                                  name === :xray_image ? "show an x-ray image first" : "record the imager in a drive history first")
        write_image_csv(path, image)
    end
    sess.status[] = "Exported $label to $(basename(path))"
    return path
end
