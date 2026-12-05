# VisRad interchange

This page documents the readers and writers for the files that VisRad (Prism
Computational Sciences, VISRAD 21.1.1) imports and exports. These files include NIF SST
pointing, the Laser Beam Summary table, time-dependent beam powers, element and
power-summary tables, and workspaces (`.vrw`, with target components, bundled CAD, and
beams). The page also documents a benchmark kit that writes everything needed to
rebuild a Briareus case in VisRad, together with the Briareus results for comparison.

The formats follow the [VisRad manual](https://prism-cs.com/Manuals/VisRad/). The
docstrings label as an *assumption* each detail that the manual does not fix, such as
the radius definition in the GEKKO spot table.

```@autodocs
Modules = [Briareus]
Pages = ["src/visrad_io.jl", "src/visrad_kit.jl", "src/visrad_workspace.jl", "src/visrad_json.jl", "src/visrad_results.jl"]
Private = false
```
