# Builds the relocatable `briareus` application with PackageCompiler: one system image
# holding Briareus, the controllers, the headless commands, and the session server, and a
# launcher `bin/briareus` (`bin/briareus.exe` on Windows) that needs no Julia installation
# on the machine that runs it. The built window page (BriareusGUI/frontend/dist, from `npm
# run build`) is copied to `share/briareus/page`, where `briareus` serves it, and the
# package's data files to `share/briareus/data`. The desktop
# installers bundle this folder (README.md in this folder).
#
#     julia --project=dev/release -e 'using Pkg; Pkg.instantiate()'
#     julia --project=dev/release dev/release/build.jl [out] [--cpu-target=<targets>] [--incremental]
#
# `out` defaults to build/Briareus. `--cpu-target` replaces PackageCompiler's default
# targets (a generic build with code for several x86 generations, which runs on any
# machine of the architecture); `--cpu-target=native` runs only on machines like the one
# that built it. `--incremental` builds on the system image of the Julia that runs the
# build. The system image is compiled without debug information (`-g0`), which lowers the
# compile's peak memory (README.md in this folder). The environment variable
# BRIAREUS_SYSIMAGE_ARGS replaces these flags of the compiling process, for example to
# measure another choice. The precompile run (precompile.jl) runs every headless command
# and the session server on a starter design.

using PackageCompiler

const ROOT = dirname(dirname(@__DIR__))
const GUI = joinpath(ROOT, "BriareusGUI")
const POSITIONAL = filter(a -> !startswith(a, "--"), ARGS)
const OUT = abspath(isempty(POSITIONAL) ? joinpath(ROOT, "build", "Briareus") : POSITIONAL[1])
const PAGE = joinpath(GUI, "frontend", "dist")

isfile(joinpath(PAGE, "index.html")) ||
    error("the window page is missing: run `npm ci` and `npm run build` in BriareusGUI/frontend first")

# The GUI environment finds the core package in this checkout, as in CI. Developing it
# writes a [sources] entry into BriareusGUI/Project.toml, which must not be committed
# (CI checks that it has none), so the file is put back after the build.
project = joinpath(GUI, "Project.toml")
saved = read(project, String)
try
    # PackageCompiler precompiles every package again with the flags of the system image,
    # so a precompile here would only add time (seven minutes on a CI runner).
    run(addenv(`$(Base.julia_cmd()) --project=$GUI -e "using Pkg; Pkg.develop(PackageSpec(path = raw\"$ROOT\")); Pkg.instantiate()"`,
               "JULIA_PKG_PRECOMPILE_AUTO" => "0"))
    cpu = [a[length("--cpu-target=")+1:end] for a in ARGS if startswith(a, "--cpu-target=")]
    kw = isempty(cpu) ? (;) : (; cpu_target = only(cpu))
    "--incremental" in ARGS && (kw = (; kw..., incremental = true))
    sysargs = String.(split(get(ENV, "BRIAREUS_SYSIMAGE_ARGS", "-g0")))
    kw = (; kw..., sysimage_build_args = Cmd(sysargs))
    t = @elapsed create_app(GUI, OUT; kw...,
                            executables = ["briareus" => "julia_main"],
                            precompile_execution_file = joinpath(@__DIR__, "precompile.jl"),
                            include_lazy_artifacts = true,
                            force = true)
    # The application reads the window page and the package's data files from share/,
    # since it has no package folder (`Briareus._datadir`).
    share = joinpath(OUT, "share", "briareus")
    mkpath(share)
    cp(PAGE, joinpath(share, "page"); force = true)
    cp(joinpath(ROOT, "data"), joinpath(share, "data"); force = true)
    println("built ", OUT, " in ", round(t / 60; digits = 1), " min")
finally
    write(project, saved)
end
