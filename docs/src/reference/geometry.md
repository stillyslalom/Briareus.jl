# Geometry and targets

Targets are assembled from meshed primitives (cylinder, annulus or disk, sphere,
rectangle, and frustum) with per-component materials, and [`hohlraum`](@ref) and
[`foil`](@ref) build the common targets. Surfaces are one- or two-sided, and laser
entrance holes are transparent apertures that measure the escaping x-ray flux. A
component can carry the exact surface that its mesh approximates
([`SphereSurface`](@ref), [`CylinderSurface`](@ref), [`DiskSurface`](@ref)), and the
radiation model then integrates over the true curved surface. Hohlraums carry exact
surfaces by default. A [`HohlraumProfile`](@ref) gives a hohlraum a radius at each break
instead of a single radius, which describes a frustraum ([`frustraum_profile`](@ref)) or
a multi-section wall whose sections are cylinders, cones ([`ConeSurface`](@ref)), or
flat steps.

[`WallWindow`](@ref) cuts rectangular or round diagnostic windows, with optional assembly
gaps, into a hohlraum wall at exact areas, and the mesh conforms to the window edges.
Closed windows re-emit with the window material, and open windows are apertures. A
thin-foil window burns through when the Marshak heat front reaches its back
([`BurnthroughAlbedo`](@ref)). It then transmits the gray Eddington fraction
``4/(3\tau + 2)`` of the incident flux (Lester et al., Phys. Rev. E 114, L023201
(2026)). The optical depth can track the radiation temperature
([`RosselandTransmission`](@ref)), or the model can also track the temperature profile
in the foil ([`DiffusionTransmission`](@ref)). Gaps can close during the pulse
([`GapClosure`](@ref)), and [`Sombrero`](@ref) adds LEH shields.

[`cad_target`](@ref) turns CAD parts, for example the solids of a multi-solid STL file,
into a radiation-ready target in one call. It repairs the windings into closed solids
that face out of their material ([`orient_mesh`](@ref)) and keeps the cavity around a
point ([`enclosure`](@ref)). It then remeshes the surface into compact, near-planar
elements of a chosen size ([`remesh_mesh`](@ref)) and fits cylinders, spheres, cones,
and tori ([`fit_surfaces`](@ref)). The remeshing also cuts up the long slivers into
which CAD software tessellates curved walls, whereas [`coarsen_mesh`](@ref) only merges
whole facets. Primitive components can be passed together with the CAD parts, and the
tutorial [Radiation in an imported CAD hohlraum](@ref) walks through each step.

STEP files keep the exact geometry that STL discards. [`read_step`](@ref) loads the
solids of a STEP file through OpenCASCADE, meshes their faces, and assigns each plane,
cylinder, cone, sphere, and torus the surface stored in the file ([`StepSolid`](@ref),
[`StepFace`](@ref)). [`step_components`](@ref) and [`cad_target`](@ref) then build the
components with the exact surfaces and no fit. The reader is a package extension that
loads with the Gmsh package (`using Gmsh`). Gmsh is licensed under the GPL, so it is not
a dependency of Briareus. Install it separately with `using Pkg; Pkg.add("Gmsh")`.

```@docs
Briareus
```

```@autodocs
Modules = [Briareus]
Pages = ["src/geometry.jl", "src/meshops.jl", "src/albedo.jl", "src/materials.jl", "src/target.jl", "src/targets.jl", "src/cadfit.jl", "src/step.jl"]
Private = false
```
