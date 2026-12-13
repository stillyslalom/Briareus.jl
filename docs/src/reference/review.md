# Shot review

The review checks judge every result on the worst case over pointing, target
positioning, hardware tolerance, and focus errors, never on the nominal beams.
[`clearance`](@ref) computes the worst-case beam-to-hardware clearance, power, and
intensity. It builds intensity-contour envelopes, adds clearance-only spot wings
([`nif_wings`](@ref)), and sorts each beam–part pair into pass, review, and fail tiers.
The tiers depend on the peak intensity and on the fraction of the focused beam power on
the part, and not on the clearance distance ([`DEFAULT_CLEARANCE_THRESHOLDS`](@ref)).
The thresholds and wing models are engineering defaults. Replace them with the review
requirements and measured far fields of the facility.

[`talis_check`](@ref) applies NIF's published target-configuration rules. These rules
cover 3ω capture and incidence, 3ω and 1ω clearance, unconverted-light management, and
the TAS stay-in zone. [`unconverted_light_check`](@ref) checks the hardware against the
1ω and 2ω footprints and the 32 mm zone around TCC. [`unconverted_deposition`](@ref)
deposits the unconverted power on the target with shadowing. It models the light of each
beamlet and color as a uniform square beam and takes the unconverted fraction as an
input.

[`unconverted_history`](@ref) tracks that light through the pulses, with an unconverted
fraction and a prepulse that may vary in time. [`irradiance_history`](@ref) computes the
same history for the 3ω light. [`specular_check`](@ref) and [`preplasma_check`](@ref)
compare these histories with the NIF User Guide's plasma-onset guideline for metals,
10⁸ W/cm².

[`ApertureKeepOut`](@ref) adds the worst-case clearance of each beam from its entrance
hole to an optimization objective. [`SphereKeepOut`](@ref) adds the clearance from the
capsule, and [`HardwareKeepOut`](@ref) adds the clearance from named hardware.
[`keepout_clearance`](@ref) returns each clearance as a separate quantity for a
hand-written objective or constraint. [`clipped_fraction`](@ref) and
[`power_fraction`](@ref) return the fractions of the laser power on named parts in the
same way.

The TaLIS rules that carry a margin are available as quantities too, and each one
computes the same margin as the corresponding `talis_check` rule:

- The 3ω clearance is a `HardwareKeepOut` with the rule tolerance.
- [`CaptureKeepIn`](@ref) gives the 3ω capture margin ([`capture_margin`](@ref)).
- [`IncidenceRule`](@ref) gives the 3ω incidence angle ([`incidence_angle`](@ref)).
- [`Omega1KeepOut`](@ref) gives the 1ω clearance ([`omega1_clearance`](@ref)).

[`omega1_closest_approach`](@ref) returns the geometry behind a 1ω clearance as an
[`Omega1Approach`](@ref). The result contains the hardware point, the closest point on
the footprint square, and the beamlet, focal plane, and square side where that point
lies. It also lists the terms between the nominal distance and the margin.
[`omega1_contour`](@ref) supplies the footprint square to the rules, the keep-out, and
the desktop application, so all three use the same square.

[`omega1_reflection`](@ref) returns the specular reflection behind a 1ω management row
as an [`Omega1Reflection`](@ref). The result contains the reflected ray, the open port
that the reflection threatens, and the lit projected area that reflects toward that port.
The management rule counts only the surfaces that the 1ω light reaches, so the far side of
a solid and hardware behind a shield do not reflect.
[`omega1_reflected_power`](@ref) converts the share of 1ω light on that area into a
reflected power.

A CAD mesh needs no curvature entry. The management rule fits planes, cylinders, cones,
spheres, and tori to its faces with [`fit_surfaces`](@ref) and judges each facet on the
surface of its face. A dimpled shield therefore passes on its dimple radius, and a flat
face is checked as a mirror. For a remeshed part, pass the facets from which it was
remeshed as `references`.

[`omega1_disposition`](@ref) applies the same rules as a field over the hardware and
assigns each mesh triangle one verdict over all beams ([`Omega1Disposition`](@ref)). A
triangle is clear, tight, shadowed by surfaces upstream, curved enough to scatter, clear
by its reflection, marked for review, or failing. [`omega1_slice`](@ref) returns the plane across the beamlet through
the hardware point of an approach as 2-D geometry. [`write_omega1_slice_svg`](@ref)
draws that slice as a vector file without a graphics context.

[`corridor_map`](@ref) inverts the keep-outs to show where new hardware may be placed. It
samples a sphere around a point, or a plane, and computes the margin from each sample to
the 3ω envelopes, 1ω footprints, and diagnostic lines of sight
([`SightLine`](@ref), [`sight_line`](@ref)). The open region of the map is the space
available for new hardware. [`corridor_margin`](@ref) computes the margins at one point,
and [`write_corridor_map_svg`](@ref) draws the map. [`sight_intrusions`](@ref) computes
the margin from each target part to the volume of one line of sight, which identifies
hardware that enters the view of a diagnostic.

[`backlighter_foil`](@ref) places a foil on a diagnostic line of sight.
[`line_of_sight`](@ref) checks that no hardware, such as a shield, obstructs the x rays
from the foil through the object to the detector, and [`clearance`](@ref) checks the
heating beams against the same hardware. [`backlighter_signal`](@ref) carries the foil
deposition through a He-α conversion efficiency to the photons at the detector. The
conversion efficiency ([`kshell_ce`](@ref)) is fitted to published foil data.

```@autodocs
Modules = [Briareus]
Pages = ["src/clearance.jl", "src/backlighter.jl", "src/backlighter_signal.jl", "src/keepout.jl", "src/unconverted.jl", "src/talis.jl", "src/omega1_slice.jl", "src/corridor.jl", "src/design_rules.jl"]
Private = false
```
