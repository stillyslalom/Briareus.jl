# This file tests the plot payloads and the CSV writers (controllers/plots.jl) on plain
# data and on a session without results. The tests of each analysis check the plots with
# content: test_units.jl (flux map, time chart, and a diagnostic image),
# test_frames.jl (the sweep chart), and test_talis.jl (the three drawings).

@testset "plots: JSON payloads (no window)" begin
    J = BriareusGUI.JSON
    # symbols and ranges, a number that is not finite, and a matrix as rows of one y each
    A = [1.0 2.0; 3.0 NaN; 5.0 6.0]                    # A[i, j] at (x[i], y[j])
    p = json_ready((; kind = :capsule, x = 1:3, y = (0.5, 1.5), values = A, cursor = NaN, right = nothing,
                    series = [(; label = "a", style = :dash, n = 2, on = true)]))
    @test p isa Dict{String,Any} && p["kind"] == "capsule" && p["x"] == [1, 2, 3] && p["y"] == [0.5, 1.5]
    @test p["values"][1] == [1.0, 3.0, 5.0] && isequal(p["values"][2], [2.0, nothing, 6.0])
    @test p["cursor"] === nothing && p["right"] === nothing
    @test p["series"] == Any[Dict{String,Any}("label" => "a", "style" => "dash", "n" => 2, "on" => true)]
    text = J.json(p)
    @test !occursin("NaN", text) && J.parse(text)["values"][2][2] === nothing

    # The r–z section is available before any analysis runs.
    sess = DesignSession(resolution = :coarse)
    @test keys(PLOT_FORMATS) == (:flux_map, :foil_map, :xray_image, :time_chart, :sweep_chart, :diagnostic_image, :slice,
                                 :corridor, :roe_ports, :rz)
    rz = plot_payload(sess, :rz)
    @test rz["xlabel"] == "z (mm)" && rz["left"]["label"] == "r (mm)" && rz["cursor"] === nothing
    @test [s["label"] for s in rz["left"]["series"]] == ["Beam axes", "Target", "Observed surface"]
    @test all(s -> all(r -> r === nothing || r >= 0, s["y"]), rz["left"]["series"])
    @test !occursin("NaN", J.json(rz))
    tc = plot_payload(sess, :time_chart; chart = :pulses)
    @test tc["chart"] == "pulses" && tc["cursor"] === nothing && tc["right"] === nothing && !isempty(tc["empty"]) &&
          isempty(tc["left"]["series"])
    @test plot_payload(sess, :sweep_chart)["chart"] == "sweep"
    @test all(n -> plot_payload(sess, n) === nothing, (:flux_map, :foil_map, :xray_image, :diagnostic_image, :slice, :corridor, :roe_ports))
    @test_throws ArgumentError plot_payload(sess, :nowhere)
    @test_throws ArgumentError plot_payload(sess, :time_chart; chart = :nowhere)
    # Each empty plot reports the missing input before writing a file.
    path = joinpath(mktempdir(), "plot.out")
    msg(n) = try
        export_plot(sess, n, path)
        ""
    catch err
        err isa ArgumentError ? err.msg : rethrow()
    end
    @test all(n -> startswith(msg(n), "no ") && occursin("export", msg(n)), setdiff(keys(PLOT_FORMATS), (:rz,))) && !isfile(path)
    @test occursin("compute the drive first", msg(:flux_map)) && occursin("show the map first", msg(:corridor))
    @test_throws ArgumentError export_plot(sess, :nowhere, path)
end

@testset "Meridional sections and beam projection" begin
    # A ray through the axis has a minimum between its endpoints.
    line = Controllers._rz_line()
    Controllers._rz_project!(line, Controllers.Vec3(0, -1, -2), Controllers.Vec3(0, 1, 2), 1e-5)
    @test line.z == [-2, 0, 2] && line.r == [1, 0, 1]

    # Clip a mesh edge at x = 0 without reflecting its negative half.
    edge = Controllers._rz_line()
    Controllers._rz_edge!(edge, Controllers.Vec3(1, 0, 3), Controllers.Vec3(-1, 0, 1), 1e-9)
    @test edge.z == [2, 3] && edge.r == [0, 1]

    # The displaced front eventually contracts past the section plane.
    rocket = (; center = (0.0, 0.6, 2.0), radius = [1.0, 0.5])
    arc = Controllers._rz_front(rocket, 1)
    @test maximum(arc.r) ≈ 0.8 && first(arc.z) ≈ 1.2 && last(arc.z) ≈ 2.8
    @test isempty(Controllers._rz_front(rocket, 2).r)
end

@testset "plots: the CSV writers (no window)" begin
    dir = mktempdir()
    # a chart: three comment lines, then one row per point of each series on each axis
    chart = (; chart = :drive, title = "Drive", xlabel = "t (ns)", cursor = NaN, empty = "",
             left = (; label = "Tr (eV)", series = [(; label = "capsule", x = [0.0, 1.5], y = [10.0, 250.125]),
                                                    (; label = "Dante 1, upper", x = [0.5], y = [1 / 3])]),
             right = (; label = "(%)", series = [(; label = "a₂/a₀", x = [0.0, 1.5], y = [-1.0, 2.0])]))
    lines = readlines(write_chart_csv(joinpath(dir, "chart.csv"), chart))
    @test lines == ["# Drive", "# x: t (ns)", "# left: Tr (eV); right: (%)", "series,axis,x,y",
                    "capsule,left,0,10", "capsule,left,1.5,250.125", "\"Dante 1, upper\",left,0.5,0.333333",
                    "a₂/a₀,right,0,-1", "a₂/a₀,right,1.5,2"]
    one = (; chart..., right = nothing)
    @test readlines(write_chart_csv(joinpath(dir, "one.csv"), one))[3] == "# left: Tr (eV)"
    none = (; chart..., left = (; label = "", series = NamedTuple[]), right = nothing, empty = "No pulses yet")
    @test_throws ArgumentError("no chart to export: No pulses yet") write_chart_csv(joinpath(dir, "none.csv"), none)
    @test !isfile(joinpath(dir, "none.csv"))

    # An image file starts with a comment line and an x-coordinate line, followed by one
    # row per y.
    img = (; x = [-1.0, 0.0, 1.0], y = [10.0, 20.0], values = [1.0 4.0; 2.0 5.0; 3.0 6.0], title = "Image", unit = "W/cm²")
    @test readlines(write_image_csv(joinpath(dir, "image.csv"), img)) ==
          ["# Image, W/cm²; rows: y_mm, columns: x_mm", "y_mm\\x_mm,-1,0,1", "10,1,2,3", "20,4,5,6"]
    # a map names its axes, and a label with a comma is quoted in the header
    fm = (; x = [0.0, 90.0], y = [0.0], values = reshape([1.0, 2.0], 2, 1), title = "Flux", xlabel = "θ (deg)",
          ylabel = "φ, azimuth (deg)")
    @test readlines(write_image_csv(joinpath(dir, "map.csv"), fm)) ==
          ["# Flux; rows: φ, azimuth (deg), columns: θ (deg)", "\"φ, azimuth (deg)\\θ (deg)\",0,90", "0,1,2"]
end
