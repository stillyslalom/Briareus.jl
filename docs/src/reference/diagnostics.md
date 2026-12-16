# Diagnostic definitions

A definition file describes a synthetic diagnostic. Each instrument has one TOML file
that holds its line of sight, hardware, and recording, with a source for every value.
The public definitions ship with the package in `data/diagnostics`, and a user group
keeps separate definitions, including non-public details, in directories on a search
path. To modify a public definition, extend it in a new file instead of copying the
public file. [`diagnostic`](@ref) builds the instrument from a definition, such as a
[`DanteView`](@ref) for [`dante`](@ref) in the case of the soft x-ray power kind, and
[`check_diagnostics`](@ref) reports every problem in the files on the search path, by
file and key.

## The search path

[`diagnostic_paths`](@ref) lists the directories that the package searches, in order
of precedence. The built-in definitions come first, followed by the directories saved in
the user configuration file ([`diagnostic_config_path`](@ref), key `diagnostics.paths`).
Next come the directories in the environment variable `BRIAREUS_DIAGNOSTICS`, which
serves batch jobs and separates directories with `;` on Windows and `:` elsewhere. The
directories added for the current session come last.

The package searches each directory recursively. A definition later on the path shadows
an earlier one with the same `id`, and a warning names both files. To add a directory
once and keep it for later sessions, call

```julia
add_diagnostic_path("//groupserver/briareus/diagnostics")
```

[`remove_diagnostic_path`](@ref) removes it again. The built-in constructors
([`dante1`](@ref), [`dante1_responses`](@ref)) load only the built-in definitions, so
user files do not change them. `diagnostic("nif_dante1")` uses the whole search path.

## A definition file

Every file starts with a header. The header requires `schema` (the format version,
[`DIAGNOSTIC_SCHEMA`](@ref)), `id`, and either `kind` or `extends`. The optional header
keys are `name`, `facility`, `instrument`, `public` (`false` for non-public detail), the
dates `valid_from` and `valid_to`, and `shots`. The source keys `source`, `confidence`,
and `note` may appear in the header and in every table. The `confidence` value is H for
a primary text, M for an abstract or secondary source, and L for an inference.

The `instrument` key names the instrument that a definition configures. For example, the
Dante 1 channel sets of several years and shots all carry `instrument = "NIF Dante 1"`,
and a file that extends one of them inherits that key ([`diagnostic_instrument`](@ref)).
A list of diagnostics, such as the Diagnostics tab of the desktop application, shows
each instrument once for the session `facility` and offers its definitions as
configurations. The package checks every key, and an unknown key or a value of the wrong
type is an error that names the file and the key. The key names carry the units
(`theta_deg`, `energy_eV`, `thickness_um`, `solid_angle_sr`).

The kind `xray_power` (Dante, Sentinel) takes these tables:

| Table | Keys |
|---|---|
| `[line_of_sight]` (required) | `port`, a NIF diagnostic port by name (`"P143-274"`, with `facility = "NIF"`; the angles of [`NIF_DIAGNOSTIC_PORTS`](@ref), the User Guide's Table 5-1), or `theta_deg` and `phi_deg`: the direction of the instrument from TCC |
| `[view]` | `field_of_view_mm` (the collimated field, a disk of this diameter normal to the line of sight; without it, only the aperture `through` is viewed), `center_part` or `center_mm` (the field center, at the centroid of a part or a point; default TCC), `through` (the aperture looked through, and the reference for Tr; default `leh_bottom` without a field of view, none with one), `pixels` (rays per side; default 400), `area_mm2` (the area Tr is quoted over; default the initial area of the aperture), `area_part` (Tr over the visible projected area of that part), `area_open = true` (Tr over the open area of the hole at each time, from the entrance-hole closure of the model) or `area_history_csv` (a measured area history, time in ns and area in mm²) |
| `[recording]` | `mode = "history"` |
| `[[channel]]` (one per channel) | `number` and `solid_angle_sr` (required); `energy_eV` (nominal band energy; default the peak of the response); `filters` (an array of `{ material, thickness_um }`, optionally `density_g_cm3`, or `{ transmission_csv }`); `grid` (open fraction; default 1); `mirror` (`{ kind = "SiO2", angle_deg }`, calibrated; `{ kind = "mlm", angle_deg = 1.9 }`; `{ kind = "fresnel", material, angle_deg }`, optionally `roughness_nm` and `density_g_cm3`, an uncalibrated [`GrazingMirror`](@ref) for C, Be, B₄C and other coatings; or `{ reflectivity_csv }`); `cathode` (`"Al"`, `"Cr"` or `"Ni"`, [`xrd_sensitivity`](@ref)) or `sensitivity_csv`; or a measured `response_csv` in place of all of these; `field_of_view_mm` (a per-channel field in place of the view field, such as the 12 mm of Dante 1's multilayer channel) |
| top level | `remove_channels` (numbers dropped from the definition extended) |

The kind `xray_imager` (the SXI, G-LEH, and gated imagers) builds an
[`XrayImager`](@ref) and takes these tables:

| Table | Keys |
|---|---|
| `[line_of_sight]` (required) | `port`, or `theta_deg` and `phi_deg` (as above) |
| `[optic]` (required) | `kind = "pinhole"`, `diameter_um`, `distance_mm` (the pinhole from the object), `magnification`; `energy_eV` (the photon energy of the diffraction blur) |
| top level | `filters` (required; as for a channel, an empty array for none), `mirror` (as for a channel) |
| `[detector]` (required) | `absorber` and `absorber_um` (the absorbing layer, e.g. Si 15 µm) or `efficiency_csv`; `kind`, `pixel_um`, `pixels` (across, down) |
| `[view]` | `width_mm` (the object-plane field; default the extent of the detector over the magnification), `pixels` (samples per side; default 256), `center_part` or `center_mm`, `up` (the up direction of the image, a chamber direction) |
| `[recording]` | `mode = "integrated"` (default) or `"gated"` with `times_ns`, `gate_ns` (FWHM) and `gate_shape` (`"gaussian"` or `"square"`) |

[`detected_radiance`](@ref) weights the radiance of each element by the imager
response over its spectrum. [`imager_image`](@ref) renders that radiance on the object
plane and blurs it by the pinhole. [`imager_record`](@ref) integrates the images of a
history over the gates of the recording.

The kind `radiography` covers backlit radiographs of an area backlighter, imaged through
a pinhole or by point projection. It builds a [`Radiograph`](@ref) for
[`radiograph`](@ref), which takes the target with its backlighter foil, the laser
deposition on the foil, and the object parts with their materials. The kind takes these
tables:

| Table | Keys |
|---|---|
| `[line_of_sight]` (required) | `port`, or `theta_deg` and `phi_deg`: from the object toward the detector |
| `[backlighter]` (required) | `line` (the He-α element, e.g. `"Ge"`) or `line_keV`; `pulse_ns` (the flat-top pulse) and `start_ns`; `foil_part` (default `backlighter`); `angular` (`"isotropic"` or `"lambertian"`); `prepulse` (the conversion-efficiency class); `ce` (in place of [`kshell_ce`](@ref)) |
| `[optic]` (required) | `kind = "pinhole"` with `diameter_um`, `distance_mm` (from the object) and `magnification` (or the `distance_mm` of the detector), or `kind = "projection"` |
| top level | `filters` (required; as for a channel) |
| `[detector]` (required) | `distance_mm` (from the object), `absorber` and `absorber_um` or `efficiency_csv`; `kind`, `pixel_um`, `pixels` |
| `[view]` | `width_mm` (the object-plane field), `pixels` (default 128), `center_part` or `center_mm`, `up` |
| `[recording]` | as for an imager |

The images give detected photons per mm² of detector. The result also contains the
open field, which is the image without the object, and the transmission, which is the
radiograph normalized by the open field. Each frame of a gated radiograph is the
emission recorded through its gate.

The kind `line_of_sight` covers an instrument that is defined by its line of sight only,
such as a neutron detector or an instrument whose response is not public. It builds a
[`SightLine`](@ref), which the keep-out maps and the views from an instrument use. The
kind accepts these tables:

| Table | Keys |
|---|---|
| `[line_of_sight]` (required) | `port`, or `theta_deg` and `phi_deg` |
| top level | `radiation`, which is `"x-ray"` (the default), `"neutron"`, `"gamma"`, or `"particle"` |
| `[view]` | `field_of_view_mm`, and `center_part` or `center_mm` |

Without `field_of_view_mm`, the line of sight has no width. A file that extends such a
definition can supply the field of view.

A field of view includes every target surface that faces the instrument, with occlusion
by any part. A NIF Dante field is ±30 mm at TCC in the 2004 design (Dewald et al. 2004),
which is wider than any hohlraum. Windows, packages, and shields therefore contribute to
the signal as they would on the shot. In an extending definition, giving one key of the
pairs `area_mm2` and `area_part`, `center_part` and `center_mm`, or `port` and
`theta_deg` with `phi_deg` drops the other key inherited from the base.

The response of a channel is the product of its parts ([`DanteResponse`](@ref)).
Measured curves are CSV files with a header line and two columns: the photon energy
(eV) and a value, which is a fraction, or V/GW for a sensitivity or a response. Each
path is relative to the definition file ([`TabulatedCurve`](@ref)). Outside the
tabulated range, a factor keeps its end values and a complete response is zero, and
[`check_diagnostics`](@ref) warns when a table does not cover 50 eV – 20 keV.

## Built-in definitions

The package contains the public configurations that the literature documents. Each
definition takes its values from a table in its source and is checked against the
energies that the source tabulates. The last column lists the values that are not
public, which [`check_diagnostics`](@ref) reports as missing.

| `id` | Instrument and configuration | Not public (reported as missing) |
|---|---|---|
| `nif_dante1` | NIF Dante 1, latest public configuration, viewing the whole target: a 60 mm field of view at TCC, ±30 mm as in the 2004 design (Dewald et al. 2004), Tr over the lower entrance hole (extends `nif_dante1_2021`) | the collimators as fielded |
| `nif_dante1_2021` | from October 2021 (Rubery et al. 2023, Fig. 4), the same field and Tr's reference | — |
| `nif_dante1_N180604`, `_N180129`, `_N170924` | single shots, 2017–18 (Kemp et al. 2020, Tables I–III) | — |
| `nif_dante1_2012` | 2012–14 (May et al. 2015, Table IV) | — |
| `nif_dante1_2009` | N091104 (Fournier et al. 2010, Table II) | — |
| `nif_dante2` | NIF Dante 2: port P64-350, through the upper entrance hole ([`dante2`](@ref) supplies Dante 1's channels, assumed) | the channels, the field of view |
| `nif_dante2_surrogate` | A surrogate for NIF Dante 2: the latest public Dante 1 configuration at port P64-350, with Tr over the upper entrance hole (extends `nif_dante1`). The channels and the 60 mm field are those of Dante 1, assumed | — |
| `nif_sentinel_N170924` | NIF Sentinel on N170924-003 (Kemp et al. 2020, Table II) | the equatorial DIM (`phi_deg`); the MiniXRD responses |
| `omega_dante` | Omega Dante (Rubery et al. 2023, Fig. 13) | the solid angles (the standoff) |
| `nif_sxi_lower` | NIF SXI lower, hard channel: 25 µm pinhole at 2×, Be 75 + Ti 50 µm, Si CCD (Schneider et al. 2010) | — |
| `nif_sxi_upper` | NIF SXI upper, hard channel (extends `nif_sxi_lower`; Schneider et al. 2012, a draft) | — |
| `nif_gleh2` | NIF G-LEH-2, gated, 1× (Chen et al. 2021, Table I) | the Ti filter, the absorbing layer of the sensor, frame times and gate |
| `nif_spider` | NIF SPIDER, the streaked x-ray burn history near 10 keV through the upper entrance hole: θ 7°, φ 90° (line of sight only) | — |
| `nif_fflex`, `nif_ehxi` | NIF FFLEX and the hard x-ray imager behind it: port P90-110 (line of sight only) | — |
| `nif_nis1`, `nif_nis2`, `nif_nis3` | NIF neutron imaging: port P90-315; θ 5°, φ 225°; and port P90-213 (line of sight only) | — |
| `nif_ntof_spec_e`, `_spec_a`, `_spec_sp`, `_spec_np`, `_spec_pl` | NIF neutron time-of-flight lines: ports P90-174, P116-316, P161-56, P18-303, and P63-70 (line of sight only) | — |
| `nif_mrs`, `nif_grh`, `nif_gcd` | NIF magnetic recoil spectrometer at θ 77°, φ 324°, and the gamma detectors at ports P64-20 and P64-275 (line of sight only) | — |
| `nif_inflight_radiography` | NIF in-flight radiography: Ge He-α area backlighter, pinholes at 8×, two gated MCP strips of ≈ 90 ps (Rygg et al. 2014) | equatorial port, pinhole diameter and distance, filters, detector efficiency, pulse, frame times, field |

The line-of-sight definitions take their locations from the NIF User Guide (2024-09,
Table 6-1 and Appendix E), which states no field of view for these instruments. The
guide disagrees with itself or with other sources in three places, and the definitions
record the choice made in each case:

- For the first neutron imager, Appendix E lists 93-315 and Table 6-1 lists 90-315.
  The definition uses port P90-315.
- For the third neutron imager, Appendix E lists 90-213 and Table 6-1 lists 90-124.
  The definition uses port P90-213, which is nearly orthogonal to the other two lines.
- Appendix E lists SPEC-A beside 90-174 and SPEC-E beside 116-316. Published
  presentations place SPEC-E at 90-174 and SPEC-A at 116-316 (Knauer, APS DPP 2013;
  Rinderknecht, APS DPP 2018), and the definitions use that assignment.

Compare these three lines with the shot records before relying on them.

A user group completes a built-in definition by extending it with the values that the
group holds. For Omega Dante, for example, the extension gives the solid angles in one
`[[channel]]` table per channel, with `number` and `solid_angle_sr`.

## Extending a definition

A file with `extends = "<id>"` starts from that definition and replaces the values
that the file gives. Within a table, each key given replaces the base key. Channels match
by `number`: the keys listed for a channel replace those of the base channel, and a new
number adds a channel. `remove_channels` drops channels. This complete file describes a
campaign that replaced the channel 6 filter of Dante 1, removed channel 16, and added a
calibrated channel:

```toml
schema = 1
id = "group_dante1_campaign"
extends = "nif_dante1"
name = "Dante 1, campaign configuration"
public = false
remove_channels = [16]

[[channel]]
number = 6
filters = [{ material = "Cu", thickness_um = 1.1 }]
source = "campaign shot sheet"

[[channel]]
number = 19
energy_eV = 1000
solid_angle_sr = 6.5e-7
response_csv = "calibrations/ch19.csv"
```

`DiagnosticDefinition.chain` lists the files from which the package resolved a
definition, and `public` is `false` when any of them sets `public = false`.
[`check_diagnostics`](@ref) reports a value that a definition needs but lacks as
`:missing`, with the key to supply. The channels of Dante 2, for example, are not
public. `nif_dante2_surrogate` is a separate definition that assumes the Dante 1
channels and field of view at the Dante 2 port, and [`dante2`](@ref) assumes the Dante 1
channels for the view through the hole.

## Definitions in sessions

A saved GUI session contains the definitions of the diagnostics that it records, so
the session records the same instruments on any computer. [`diagnostic_table`](@ref)
writes a resolved definition as a single standalone table without `extends`, with each CSV
path mapped, for example to a copy stored beside the session.
[`diagnostic_definition`](@ref) loads such a table and checks it in the same way as a
file on the search path. [`diagnostic_diff`](@ref) lists the keys in which two
definitions differ and compares CSV files by content.

When the application opens a session, it compares each saved definition with the
search-path definition of the same `id` and reports the keys that differ. The session
uses the saved definition by default. Select the search-path definition in the
application to use it instead.

## New kinds

[`register_diagnostic_kind`](@ref) adds a kind, given a schema of
[`DiagnosticField`](@ref)s and a builder function. The package then checks definition
files with that `kind` against the schema and builds their instruments with the builder.
Registering a kind again replaces the earlier registration.

```@autodocs
Modules = [Briareus]
Pages = ["src/diagnostics.jl", "src/imager.jl", "src/radiography.jl"]
Private = false
```
