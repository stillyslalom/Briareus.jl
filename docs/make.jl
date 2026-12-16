const T_MAKE_START = time()

using Briareus
using Documenter
using Literate
using Printf

# Tutorials are Literate scripts in `literate/`, converted to markdown in
# `src/tutorials/` (generated, gitignored) and executed by Documenter through their
# `@example` blocks, so the documentation build runs every tutorial end to end. They
# are registered here rather than discovered, so that adding a script never adds an
# expensive page to every build. Each page reports its execution time: the
# conversion wraps it in a pair of hidden `@setup` blocks that run in the page's module
# and record the elapsed time in `Main.PAGE_TIMES`.
const LITERATE_DIR = joinpath(@__DIR__, "literate")
const TUTORIAL_DIR = joinpath(@__DIR__, "src", "tutorials")
const TUTORIALS = [
    "laser_spot.jl",
    "integrating_sphere.jl",
    "pointing_design.jl",
    "frustum_pointing.jl",
    "leh_power_balance.jl",
    "cad_hohlraum.jl",
    "diagnostic_windows.jl",
    "retune.jl",
    "omega_direct_drive.jl",
    "polar_direct_drive.jl",
    "backlighter_sweep.jl",
    "synthetic_dante.jl",
    "beam_errors.jl",
    "implosion_metrics.jl",
]

const PAGE_TIMES = Dict{String,Float64}()
const PHASES = Tuple{String,Float64}[]

macro phase(name, ex)
    quote
        local t0 = time()
        local val = $(esc(ex))
        push!(PHASES, ($(esc(name)), time() - t0))
        val
    end
end

"Wrap a Literate-generated page so it reports its execution time."
function time_tutorial(name)
    start = "\n```@setup $name\nMain.PAGE_TIMES[\"$name\"] = -time()\n```\n"
    stop = "\n```@setup $name\nMain.PAGE_TIMES[\"$name\"] += time()\n```\n"
    return function (markdown)
        cut = findfirst("```\n", markdown)
        at = startswith(markdown, "```@meta") && cut !== nothing ? last(cut) : 0
        return markdown[1:at] * start * markdown[at+1:end] * stop
    end
end

push!(PHASES, ("load", time() - T_MAKE_START))

@phase "literate" begin
    mkpath(TUTORIAL_DIR)
    for file in TUTORIALS
        name = splitext(file)[1]
        Literate.markdown(joinpath(LITERATE_DIR, file), TUTORIAL_DIR;
                          documenter = true, credit = true,
                          postprocess = time_tutorial(name))
    end
end

tutorial_page(file) = joinpath("tutorials", splitext(file)[1] * ".md")

# The logo of the documentation is the icon of the desktop application (written by
# `make_icons.jl`), copied into the assets (gitignored) so that one file is kept.
cp(joinpath(@__DIR__, "..", "BriareusGUI", "frontend", "src-tauri", "icons", "briareus.svg"),
   joinpath(@__DIR__, "src", "assets", "logo.svg"); force = true)

@phase "makedocs" makedocs(;
    sitename = "Briareus.jl",
    modules = [Briareus, Briareus.Benchmarks],
    authors = "Alex Ames",
    repo = Remotes.GitHub("stillyslalom", "Briareus.jl"),
    format = Documenter.HTML(; prettyurls = get(ENV, "CI", "false") == "true", edit_link = "main",
                             canonical = "https://stillyslalom.github.io/Briareus.jl/stable/",
                             assets = ["assets/favicon.ico"],
                             size_threshold = 400 * 1024, example_size_threshold = 0),
    pages = [
        "Home" => "index.md",
        "Desktop application" => "gui.md",
        "Tutorials" => [
            "Fundamentals" => [
                "Laser spot on a foil" => tutorial_page("laser_spot.jl"),
                "Integrating sphere" => tutorial_page("integrating_sphere.jl"),
            ],
            "Indirect drive" => [
                "Designing a hohlraum pointing" => tutorial_page("pointing_design.jl"),
                "Pointing a frustraum from a cylinder pointing" => tutorial_page("frustum_pointing.jl"),
                "Entrance-hole size and the power balance" => tutorial_page("leh_power_balance.jl"),
                "Radiation in an imported CAD hohlraum" => tutorial_page("cad_hohlraum.jl"),
                "Diagnostic windows in the hohlraum wall" => tutorial_page("diagnostic_windows.jl"),
                "Retuning a drive to a reference shot" => tutorial_page("retune.jl"),
            ],
            "Direct drive" => [
                "Direct-drive illumination uniformity on OMEGA" => tutorial_page("omega_direct_drive.jl"),
                "Polar direct drive: a published NIF pointing" => tutorial_page("polar_direct_drive.jl"),
            ],
            "Backlighters and diagnostics" => [
                "Backlighter placement sweep" => tutorial_page("backlighter_sweep.jl"),
                "Radiation temperature and a synthetic Dante" => tutorial_page("synthetic_dante.jl"),
            ],
            "Uncertainty and implosion response" => [
                "Pointing and power errors" => tutorial_page("beam_errors.jl"),
                "From drive asymmetry to implosion metrics" => tutorial_page("implosion_metrics.jl"),
            ],
        ],
        "Explanation" => [
            "Physics background" => "explanation/background.md",
            "Verification and validation" => "explanation/verification-validation.md",
            "Working with VisRad files" => "explanation/visrad.md",
            "Scripting reference for language models" => "llms.md",
        ],
        "Reference" => [
            "Geometry and targets" => "reference/geometry.md",
            "Material defaults" => "reference/materials.md",
            "Beams and facilities" => "reference/beams.md",
            "Laser deposition" => "reference/deposition.md",
            "Radiation" => "reference/radiation.md",
            "Mode analysis" => "reference/analysis.md",
            "Optimization" => "reference/optimization.md",
            "Frames and placement" => "reference/frames.md",
            "Implosion metrics" => "reference/implosion.md",
            "Laser–plasma models" => "reference/lpi.md",
            "Shot review" => "reference/review.md",
            "Outages and review packets" => "reference/outages.md",
            "Diagnostic definitions" => "reference/diagnostics.md",
            "Input and output" => "reference/io.md",
            "VisRad interchange" => "reference/visrad.md",
            "Published data" => "reference/benchmarks.md",
        ],
    ],
    checkdocs = :exports,
    warnonly = false,
)

if get(ENV, "CI", "false") == "true"
    @phase "deploy" deploydocs(; repo = "github.com/stillyslalom/Briareus.jl.git",
                               devbranch = "main", push_preview = false)
end

println("\nDocumentation build times")
for (name, seconds) in PHASES
    @printf("  %-10s %7.1f s\n", name, seconds)
end
for name in sort(collect(keys(PAGE_TIMES)); by = n -> -PAGE_TIMES[n])
    @printf("  tutorial  %-22s %7.1f s\n", name, PAGE_TIMES[name])
end
