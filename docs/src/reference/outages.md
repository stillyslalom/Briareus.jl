# Outages and review packets

This page covers the beam rules of engagement and the self-contained review packets
that carry a review to readers who do not have the package. The [Shot review](review.md)
page documents the clearance and TaLIS checks that the 1ω packet runs.

## Beam rules of engagement

[`roe_scan`](@ref) determines, before the shot day, which beams and quads a shot can
lose. An outage is a set of beams at zero power with every other beam as planned. The
scan scores each outage against a list of criteria ([`ROECriterion`](@ref)), each a
function of an evaluation with a green and an amber threshold. It covers every beam,
every quad, pairs of them, and pre-planned companion drops, and on request it also
covers triples of units that drop safely in pairs. The scan sorts each unit into a tier:
green units may drop without a request, amber units need approval, and red units hold
the shot.

The physics lies in the criteria, so the same scan applies to these kinds of design:

- A capsule in a hohlraum (`roe_drive`, `roe_mode`, `roe_hotspot_velocity`,
  `roe_yield`).
- A package face or the wall of one cavity (`roe_face_flux`, `roe_face_nonuniformity`,
  `roe_temperature`, `roe_flux_balance`).
- A backlighter foil (`roe_foil_irradiance`, `roe_foil_nonuniformity`,
  `roe_foil_centroid`, `roe_backlighter_signal`).
- Direct drive (`roe_illumination_rms`, `roe_corona_rms`, `roe_ablation_pressure`).

Any other function of an evaluation can serve as a criterion of the same kind. Several
cases in one scan cover the epochs of a pulse and several observed faces. The default
thresholds of the built-in criteria are engineering defaults.
[`roe_default_criteria`](@ref) selects a starting set of criteria from the contents of a
design.

A beam that represents several facility beams, such as a NIF quad held as one beam, is
scanned both as a quad and as one of its beams (the `stands_for` keyword of
[`roe_scan`](@ref)). [`roe_outage`](@ref) scores any other set of units, such as three
beams or a quad with a beam of another quad, against the criteria and baseline of a
report. [`roe_table`](@ref), [`write_roe_csv`](@ref), and [`roe_markdown`](@ref) export
the sheet by role and tier, with the scores behind each tier and the pairs that are
worse together. [`port_map_svg`](@ref) draws the beam ports of any facility on two polar
disks, one per hemisphere. It colors the ports by the tiers of a report or by any value
per beam or quad.

## Review packets

A packet is a folder that a reviewer opens without the package. [`omega1_review`](@ref)
runs the TaLIS check and collects the 1ω disposition and the closest approach of every
failing or tight pair. [`write_omega1_review`](@ref) writes the review as one
self-contained HTML page with the slice drawings inline. It also writes the CSV file of
the check, one SVG file per slice, and optionally a JSON file. [`write_roe_packet`](@ref)
writes the rules-of-engagement sheet in the same forms, with the chamber port map.

The pages refer to no other file and to no network resource, and the same input always
gives the same text. [`design_diff`](@ref) compares two designs. It reports the parts
that moved, the re-pointed beams, the TaLIS rows that newly fail or were fixed, and the
physics of every role that either design has. [`write_design_diff`](@ref) writes the
result as a page.

```@autodocs
Modules = [Briareus]
Pages = ["src/roe.jl", "src/roe_criteria.jl", "src/roe_export.jl", "src/port_map.jl", "src/review_packets.jl",
         "src/design_diff.jl"]
Private = false
```
