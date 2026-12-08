# Binds the built window page as the BriareusGUI artifact `briareus_page`, so that a bare
# `briareus` from a registered release can serve the page (`window_page`). The script packs
# BriareusGUI/frontend/dist into build/briareus-page.tar.gz and writes the artifact entry
# in BriareusGUI/Artifacts.toml. The entry points to a GitHub release tagged
# `BriareusGUI-page-v<version>`. Publish that exact file under the tag before registering
# the package (README.md in this folder).
#
#     cd BriareusGUI/frontend && npm ci && npm run build
#     julia dev/release/bind_page.jl [version]
#
# `version` defaults to the version in BriareusGUI/Project.toml.

using Pkg.Artifacts, TOML

const ROOT = dirname(dirname(@__DIR__))
const GUI = joinpath(ROOT, "BriareusGUI")
const DIST = joinpath(GUI, "frontend", "dist")
const REPO = "stillyslalom/Briareus.jl"

isfile(joinpath(DIST, "index.html")) ||
    error("the window page is missing: run `npm ci` and `npm run build` in BriareusGUI/frontend first")
version = isempty(ARGS) ? TOML.parsefile(joinpath(GUI, "Project.toml"))["version"] : ARGS[1]
tag = "BriareusGUI-page-v$version"

tree = create_artifact(dir -> cp(DIST, dir; force = true))
tarball = joinpath(ROOT, "build", "briareus-page.tar.gz")
mkpath(dirname(tarball))
sha = archive_artifact(tree, tarball)
url = "https://github.com/$REPO/releases/download/$tag/briareus-page.tar.gz"
bind_artifact!(joinpath(GUI, "Artifacts.toml"), "briareus_page", tree; download_info = [(url, sha)], force = true)

println("bound briareus_page ", bytes2hex(tree.bytes), " to ", url)
println("before registering, publish the file:")
println("    gh release create $tag build/briareus-page.tar.gz --title \"BriareusGUI page v$version\" --notes \"The window page of BriareusGUI v$version.\"")
