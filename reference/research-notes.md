# Research notes

These are literature findings gathered from public sources (October 2026) that set
Briareus models and defaults. Confidence levels:
- **H**: primary text read.
- **M**: abstract or secondary source only.
- **L**: inference.

Numbers marked *derived* are computed in this repository.

Sections are appended as work is done and are not rewritten afterwards: they are the
source record of every number they hold. When a later section changes a value, the earlier
one carries a **Superseded** callout naming the replacement section; numbers in a
superseded section are of their day. Cross-references quote section titles (a `##`/`###`
heading or a bold bullet title).

The sections are held in thematic files under `reference/notes/`, each section whole and
in the original order within its file. "Sections by file" below lists every section title
under the file that holds it, so a search of this index for a cited title gives the file.
A new section is appended to the file of its theme and added to that list.

## Sections by file

### [notes/lpi_cbet.md](notes/lpi_cbet.md)

Laser-plasma interaction and CBET.

- [Cross-beam energy transfer (CBET)](notes/lpi_cbet.md#cross-beam-energy-transfer-cbet)
- [Wavelength detuning (NIF)](notes/lpi_cbet.md#wavelength-detuning-nif)
- [Backscatter](notes/lpi_cbet.md#backscatter)
- [Unconverted light (NIF)](notes/lpi_cbet.md#unconverted-light-nif)
- [Two-zone CBET calibrated to PRE 109 Fig. 9 (2026-10-23) *derived*](notes/lpi_cbet.md#two-zone-cbet-calibrated-to-pre-109-fig-9-2026-10-23-derived)
- [Joint multi-shot CBET calibration (2026-10-24) *derived*](notes/lpi_cbet.md#joint-multi-shot-cbet-calibration-2026-10-24-derived)
- [Joint multi-shot CBET calibration: the null (2026-10-25) *derived*](notes/lpi_cbet.md#joint-multi-shot-cbet-calibration-the-null-2026-10-25-derived)
- [Inner-cone SBS time histories and the late-time refraction (2026-10-25) *derived*](notes/lpi_cbet.md#inner-cone-sbs-time-histories-and-the-late-time-refraction-2026-10-25-derived)
- [CBET without new data: the Δλ slope and the Te history (2026-11-18) *derived*](notes/lpi_cbet.md#cbet-without-new-data-the-δλ-slope-and-the-te-history-2026-11-18-derived)
- [CBET validation, the quad-level clamp, and the Langdon effect (2026-12-18) *derived*](notes/lpi_cbet.md#cbet-validation-the-quad-level-clamp-and-the-langdon-effect-2026-12-18-derived)
- [Callahan P2 metric and LASNEX Hohlraum Template common model (2026-12-05) *published*](notes/lpi_cbet.md#callahan-p2-metric-and-lasnex-hohlraum-template-common-model-2026-12-05-published)

### [notes/facility_visrad.md](notes/facility_visrad.md)

Facility data, pointing conventions and VisRad.

- [NIF quad names and bundles](notes/facility_visrad.md#nif-quad-names-and-bundles)
- [Pointing and alignment](notes/facility_visrad.md#pointing-and-alignment)
- [VisRad](notes/facility_visrad.md#visrad)
- [State of the art (pointing design and tools)](notes/facility_visrad.md#state-of-the-art-pointing-design-and-tools)
- [Beam clearance methodology](notes/facility_visrad.md#beam-clearance-methodology)
- [Later search (2026-10-16): LMF Shot RI Resources and the VisRad manual](notes/facility_visrad.md#later-search-2026-10-16-lmf-shot-ri-resources-and-the-visrad-manual)
- [VisRad interchange formats (2026-10-16)](notes/facility_visrad.md#visrad-interchange-formats-2026-10-16)
- [Example NIF cone pointing: unsourced (2026-10-27) *decision*](notes/facility_visrad.md#example-nif-cone-pointing-unsourced-2026-10-27-decision)
- [VisRad benchmark beyond deposition: the saved runs (2026-11-18) *measured*](notes/facility_visrad.md#visrad-benchmark-beyond-deposition-the-saved-runs-2026-11-18-measured)
- [Beam aperture shape in the f-cone model (2026-12-16) *derived*](notes/facility_visrad.md#beam-aperture-shape-in-the-f-cone-model-2026-12-16-derived)

### [notes/viewfactors_hmatrix.md](notes/viewfactors_hmatrix.md)

View factors, meshes, visibility and the H-matrix.

- [Hohlraum mesh work-precision (2026-10-16) *derived*](notes/viewfactors_hmatrix.md#hohlraum-mesh-work-precision-2026-10-16-derived)
- [Compact capsule mesh (2026-10-22) *derived*](notes/viewfactors_hmatrix.md#compact-capsule-mesh-2026-10-22-derived)
- [Partial visibility (2026-10-22) *derived*](notes/viewfactors_hmatrix.md#partial-visibility-2026-10-22-derived)
- [Monte Carlo radiosity reference for partial visibility (2026-10-22) *derived*](notes/viewfactors_hmatrix.md#monte-carlo-radiosity-reference-for-partial-visibility-2026-10-22-derived)
- [Balancing on the curved path against a continuum Monte Carlo (2026-10-22) *derived*](notes/viewfactors_hmatrix.md#balancing-on-the-curved-path-against-a-continuum-monte-carlo-2026-10-22-derived)
- [Default capsule mesh and visibility (2026-10-22) *decision*](notes/viewfactors_hmatrix.md#default-capsule-mesh-and-visibility-2026-10-22-decision)
- [Large radiation models (2026-10-24) *derived*](notes/viewfactors_hmatrix.md#large-radiation-models-2026-10-24-derived)
- [Hierarchical view factors (2026-10-24) *derived*](notes/viewfactors_hmatrix.md#hierarchical-view-factors-2026-10-24-derived)
- [The H-matrix's N^1.5 remainder (2026-10-25) *derived*](notes/viewfactors_hmatrix.md#the-h-matrixs-n15-remainder-2026-10-25-derived)
- [H-matrix near field: zero blocks and cut rows (2026-10-26) *derived*](notes/viewfactors_hmatrix.md#h-matrix-near-field-zero-blocks-and-cut-rows-2026-10-26-derived)
- [H-matrix near-field quadrature: where the time goes (2026-10-27) *derived*](notes/viewfactors_hmatrix.md#h-matrix-near-field-quadrature-where-the-time-goes-2026-10-27-derived)
- [Near flat pairs by the double contour (2026-10-27) *derived*](notes/viewfactors_hmatrix.md#near-flat-pairs-by-the-double-contour-2026-10-27-derived)
- [H-matrix visibility certificates (2026-10-27) *derived*](notes/viewfactors_hmatrix.md#h-matrix-visibility-certificates-2026-10-27-derived)
- [Near sector pairs by the double contour with arcs (2026-10-27) *derived*](notes/viewfactors_hmatrix.md#near-sector-pairs-by-the-double-contour-with-arcs-2026-10-27-derived)
- [Prism certificates for the waist gap (2026-10-26) *derived*](notes/viewfactors_hmatrix.md#prism-certificates-for-the-waist-gap-2026-10-26-derived)
- [Deposition-operator rays and sliver view factors (2026-10-25) *derived*](notes/viewfactors_hmatrix.md#deposition-operator-rays-and-sliver-view-factors-2026-10-25-derived)
- [Closure on bored, windowed and CAD cavities (2026-10-25) *derived*](notes/viewfactors_hmatrix.md#closure-on-bored-windowed-and-cad-cavities-2026-10-25-derived)
- [Compact capsule rows at capsule_h = h/3 (2026-10-25) *derived*](notes/viewfactors_hmatrix.md#compact-capsule-rows-at-capsule_h--h3-2026-10-25-derived)
- [Per-cavity balancing (2026-11-03) *derived*](notes/viewfactors_hmatrix.md#per-cavity-balancing-2026-11-03-derived)
- [Line-of-sight power on partly hidden elements (2026-11-03) *derived*](notes/viewfactors_hmatrix.md#line-of-sight-power-on-partly-hidden-elements-2026-11-03-derived)
- [Entrance holes at the caps' azimuthal count (2026-11-03) *derived*](notes/viewfactors_hmatrix.md#entrance-holes-at-the-caps-azimuthal-count-2026-11-03-derived)
- [Storage and solver as separate choices (2026-12-13) *derived*](notes/viewfactors_hmatrix.md#storage-and-solver-as-separate-choices-2026-12-13-derived)

### [notes/hohlraum_dynamics.md](notes/hohlraum_dynamics.md)

Hohlraum geometry in time: wall motion, bubbles, LEH closure and windows.

- [HYBRID-E (N210808) hohlraum and LEH size (2026-10-20)](notes/hohlraum_dynamics.md#hybrid-e-n210808-hohlraum-and-leh-size-2026-10-20)
- [Literature review against Kritcher et al. 2024 (2026-10-22)](notes/hohlraum_dynamics.md#literature-review-against-kritcher-et-al-2024-2026-10-22)
- [Moving wall on keyframes (2026-10-23) *derived*](notes/hohlraum_dynamics.md#moving-wall-on-keyframes-2026-10-23-derived)
- [Closing entrance holes (2026-10-23)](notes/hohlraum_dynamics.md#closing-entrance-holes-2026-10-23)
- [Inner-beam bubble absorption (2026-10-23)](notes/hohlraum_dynamics.md#inner-beam-bubble-absorption-2026-10-23)
- [Mock HYBRID-E pointing (2026-10-23) *derived*](notes/hohlraum_dynamics.md#mock-hybrid-e-pointing-2026-10-23-derived)
- [LEH shield (sombrero) (2026-10-24)](notes/hohlraum_dynamics.md#leh-shield-sombrero-2026-10-24)
- [Hohlraum dynamics calibrated to published data (2026-10-24) *derived*](notes/hohlraum_dynamics.md#hohlraum-dynamics-calibrated-to-published-data-2026-10-24-derived)
- [Computed LEH closure (2026-10-24) *calibrated*](notes/hohlraum_dynamics.md#computed-leh-closure-2026-10-24-calibrated)
- [The swing and the bubble without new data (2026-11-18) *derived*](notes/hohlraum_dynamics.md#the-swing-and-the-bubble-without-new-data-2026-11-18-derived)
- [Backed windows: what delays the emergent flux, and eq. 3 (2026-11-18) *derived*](notes/hohlraum_dynamics.md#backed-windows-what-delays-the-emergent-flux-and-eq-3-2026-11-18-derived)
- [The published picket fluence, the trough and the inner-beam corridor (2026-11-18) *derived*](notes/hohlraum_dynamics.md#the-published-picket-fluence-the-trough-and-the-inner-beam-corridor-2026-11-18-derived)
- [A diffusion transmission for burned-through windows (2026-11-18) *derived*](notes/hohlraum_dynamics.md#a-diffusion-transmission-for-burned-through-windows-2026-11-18-derived)
- [Intact windows follow the wall's history (2026-11-19) *derived*](notes/hohlraum_dynamics.md#intact-windows-follow-the-walls-history-2026-11-19-derived)
- [Both outer cones as the bubble footprint (2026-12-18) *derived*](notes/hohlraum_dynamics.md#both-outer-cones-as-the-bubble-footprint-2026-12-18-derived)
- [Gold bubble validation, shaped walls, and alternate models (2026-12-19) *derived*](notes/hohlraum_dynamics.md#gold-bubble-validation-shaped-walls-and-alternate-models-2026-12-19-derived)
- [The local gold bubble with missing or moved quads (2026-12-22) *derived*](notes/hohlraum_dynamics.md#the-local-gold-bubble-with-missing-or-moved-quads-2026-12-22-derived)
- [Model survey and removals (2026-12-22) *derived*](notes/hohlraum_dynamics.md#model-survey-and-removals-2026-12-22-derived)
- [Uncertainty of the laser–plasma models (2026-12-23) *derived*](notes/hohlraum_dynamics.md#uncertainty-of-the-laserplasma-models-2026-12-23-derived)
- [Ablator plasma and the capsule radius (2026-12-23) *derived*](notes/hohlraum_dynamics.md#ablator-plasma-and-the-capsule-radius-2026-12-23-derived)

### [notes/energetics_n221204.md](notes/energetics_n221204.md)

Wall loss, energetics and the N221204 benchmark.

- [Gold wall loss and thin-foil burnthrough (2026-10-16)](notes/energetics_n221204.md#gold-wall-loss-and-thin-foil-burnthrough-2026-10-16)
- [N221204 time-dependent benchmark (2026-10-23) *derived*](notes/energetics_n221204.md#n221204-time-dependent-benchmark-2026-10-23-derived)
- [PRE 109 Fig. 10 digitization (2026-10-24) *derived*](notes/energetics_n221204.md#pre-109-fig-10-digitization-2026-10-24-derived)
- [Young 2020 validation (2026-10-24) *derived*](notes/energetics_n221204.md#young-2020-validation-2026-10-24-derived)
- [Wall material, conversion and capsule energetics (2026-10-24) *derived*](notes/energetics_n221204.md#wall-material-conversion-and-capsule-energetics-2026-10-24-derived)
- [N221204 late-time drive (2026-10-24) *derived*](notes/energetics_n221204.md#n221204-late-time-drive-2026-10-24-derived)
- [Wall re-emission and the capsule radius (2026-10-24) *derived*](notes/energetics_n221204.md#wall-re-emission-and-the-capsule-radius-2026-10-24-derived)
- [Zylstra 2022 LEH pair, time-dependent (2026-10-25) *derived*](notes/energetics_n221204.md#zylstra-2022-leh-pair-time-dependent-2026-10-25-derived)
- [Energetics defaults and the capsule share (2026-10-25) *calibrated*](notes/energetics_n221204.md#energetics-defaults-and-the-capsule-share-2026-10-25-calibrated)
- [Late-time drive: the wall, the plasma and Dante (2026-10-25) *derived*](notes/energetics_n221204.md#late-time-drive-the-wall-the-plasma-and-dante-2026-10-25-derived)
- [The P2 swing: capsule radius, backscatter and the collision (2026-10-25) *derived*](notes/energetics_n221204.md#the-p2-swing-capsule-radius-backscatter-and-the-collision-2026-10-25-derived)
- [Capsule absorption, conversion and the ablating-wall release (2026-10-25) *derived*](notes/energetics_n221204.md#capsule-absorption-conversion-and-the-ablating-wall-release-2026-10-25-derived)
- [Capsule radius schedules: published histories and the API (2026-10-26) *derived*](notes/energetics_n221204.md#capsule-radius-schedules-published-histories-and-the-api-2026-10-26-derived)
- [Material defaults and their sources (2026-11-18)](notes/energetics_n221204.md#material-defaults-and-their-sources-2026-11-18)
- [Absolute energetics without new data: the early peak and the missing sinks (2026-11-18) *derived*](notes/energetics_n221204.md#absolute-energetics-without-new-data-the-early-peak-and-the-missing-sinks-2026-11-18-derived)
- [Drive histories: sliver steps and the albedo of a phase (2026-11-18) *measured*](notes/energetics_n221204.md#drive-histories-sliver-steps-and-the-albedo-of-a-phase-2026-11-18-measured)
- [Hydrodynamic scaling, CH ablator albedo, and NLTE drive deficit (2026-12-05) *published & derived*](notes/energetics_n221204.md#hydrodynamic-scaling-ch-ablator-albedo-and-nlte-drive-deficit-2026-12-05-published--derived)
- [Wall blow-off, stagnation, and the Dante energy audit (2026-12-16) *derived*](notes/energetics_n221204.md#wall-blow-off-stagnation-and-the-dante-energy-audit-2026-12-16-derived)
- [Ablating walls in `drive_history` and the helium tamper (2026-12-16) *derived*](notes/energetics_n221204.md#ablating-walls-in-drive_history-and-the-helium-tamper-2026-12-16-derived)
- [The ablating wall: flux limiter, corona, and release (2026-12-22) *derived*](notes/energetics_n221204.md#the-ablating-wall-flux-limiter-corona-and-release-2026-12-22-derived)

### [notes/diagnostics_spectral.md](notes/diagnostics_spectral.md)

Spectra, Dante, imagers and backlighters.

- [Spectral radiosity, M-band and a synthetic Dante (2026-10-24) *derived*](notes/diagnostics_spectral.md#spectral-radiosity-m-band-and-a-synthetic-dante-2026-10-24-derived)
- [Backlighter foil on the line of sight (2026-10-24) *derived*](notes/diagnostics_spectral.md#backlighter-foil-on-the-line-of-sight-2026-10-24-derived)
- [Backlighter conversion efficiency and the photometric chain (2026-10-24) *engineering*](notes/diagnostics_spectral.md#backlighter-conversion-efficiency-and-the-photometric-chain-2026-10-24-engineering)
- [Weighted He-α CE compilation (2026-10-26) *engineering*](notes/diagnostics_spectral.md#weighted-he-α-ce-compilation-2026-10-26-engineering)
- [He-α CE: saturating peak (2026-10-26) *engineering*](notes/diagnostics_spectral.md#he-α-ce-saturating-peak-2026-10-26-engineering)
- [Dante channel responses and the unfold (2026-10-24) *derived*](notes/diagnostics_spectral.md#dante-channel-responses-and-the-unfold-2026-10-24-derived)
- [Laser-spot spectrum (2026-10-24) *derived*](notes/diagnostics_spectral.md#laser-spot-spectrum-2026-10-24-derived)
- [Per-cone M-band in the drive history (2026-10-27) *derived*](notes/diagnostics_spectral.md#per-cone-m-band-in-the-drive-history-2026-10-27-derived)
- [Dante-family hardware and geometry: what is public (2026-10-29)](notes/diagnostics_spectral.md#dante-family-hardware-and-geometry-what-is-public-2026-10-29)
- [X-ray imagers, radiography and streaked diagnostics: what is public (2026-10-29)](notes/diagnostics_spectral.md#x-ray-imagers-radiography-and-streaked-diagnostics-what-is-public-2026-10-29)
- [Dante field of view and reference area (2026-10-29) *derived*](notes/diagnostics_spectral.md#dante-field-of-view-and-reference-area-2026-10-29-derived)
- [Several cavities: wall temperatures and the whole-target Dante (2026-11-02) *derived*](notes/diagnostics_spectral.md#several-cavities-wall-temperatures-and-the-whole-target-dante-2026-11-02-derived)
- [Named ports and per-channel fields (2026-11-03) *derived*](notes/diagnostics_spectral.md#named-ports-and-per-channel-fields-2026-11-03-derived)
- [Manipulator and positioner ports (2026-12-11)](notes/diagnostics_spectral.md#manipulator-and-positioner-ports-2026-12-11)
- [Fixed diagnostics defined by a line of sight (2026-12-15)](notes/diagnostics_spectral.md#fixed-diagnostics-defined-by-a-line-of-sight-2026-12-15)
- [Public diagnostic definitions and the time-dependent Tr area (2026-10-29) *derived*](notes/diagnostics_spectral.md#public-diagnostic-definitions-and-the-time-dependent-tr-area-2026-10-29-derived)
- [The x-ray pinhole imager model and its public definitions (2026-10-29) *derived*](notes/diagnostics_spectral.md#the-x-ray-pinhole-imager-model-and-its-public-definitions-2026-10-29-derived)
- [Backlit radiography: the model and its public definitions (2026-11-01) *derived*](notes/diagnostics_spectral.md#backlit-radiography-the-model-and-its-public-definitions-2026-11-01-derived)
- [Synthetic Dante tutorial: small holes, view angle and the line of sight (2026-12-03) *derived*](notes/diagnostics_spectral.md#synthetic-dante-tutorial-small-holes-view-angle-and-the-line-of-sight-2026-12-03-derived)

### [notes/implosion_direct_drive.md](notes/implosion_direct_drive.md)

Implosion metrics, hydrodynamics hand-over, direct drive and the corona.

- [Implosion metrics (2026-10-22)](notes/implosion_direct_drive.md#implosion-metrics-2026-10-22)
- [Capsule drive hand-over and CompactLES stage 0 (2026-10-24) *derived*](notes/implosion_direct_drive.md#capsule-drive-hand-over-and-compactles-stage-0-2026-10-24-derived)
- [Hard-sphere direct-drive illumination (2026-10-27) *derived*](notes/implosion_direct_drive.md#hard-sphere-direct-drive-illumination-2026-10-27-derived)
- [Corona model prototype: impact-parameter kernels vs 3-D ray tracing (2026-10-27) *measured*](notes/implosion_direct_drive.md#corona-model-prototype-impact-parameter-kernels-vs-3-d-ray-tracing-2026-10-27-measured)
- [Corona absorption operator (2026-10-27) *measured*](notes/implosion_direct_drive.md#corona-absorption-operator-2026-10-27-measured)
- [Corona deposition per radius and drive proxies (2026-11-02) *measured*](notes/implosion_direct_drive.md#corona-deposition-per-radius-and-drive-proxies-2026-11-02-measured)
- [Drive asymmetry inferred from post-shot capsule simulations: Haines 2026 (2026-11-18) *published; figure values read by eye*](notes/implosion_direct_drive.md#drive-asymmetry-inferred-from-post-shot-capsule-simulations-haines-2026-2026-11-18-published-figure-values-read-by-eye)
- [Symmetric OMEGA illumination: the direct-drive tutorial (2026-12-02) *derived*](notes/implosion_direct_drive.md#symmetric-omega-illumination-the-direct-drive-tutorial-2026-12-02-derived)
- [Blowoff-inertia rocket model and extended piston metrics (2026-12-05) *published & derived*](notes/implosion_direct_drive.md#blowoff-inertia-rocket-model-and-extended-piston-metrics-2026-12-05-published--derived)

### [notes/gui_cad.md](notes/gui_cad.md)

Target construction, frames, the GUI and compile latency.

- [Compile latency (2026-10-25) *measured*](notes/gui_cad.md#compile-latency-2026-10-25-measured)
- [GUI on CAD: import, parts and first frames, remeasured (2026-10-26) *measured*](notes/gui_cad.md#gui-on-cad-import-parts-and-first-frames-remeasured-2026-10-26-measured)
- [Frames and placement (2026-10-28)](notes/gui_cad.md#frames-and-placement-2026-10-28)
- [Halfraum ends and starters (2026-11-02) *derived*](notes/gui_cad.md#halfraum-ends-and-starters-2026-11-02-derived)
- [Hohlraum profiles: frustraums and multi-section walls (2026-11-02) *derived*](notes/gui_cad.md#hohlraum-profiles-frustraums-and-multi-section-walls-2026-11-02-derived)
- [Frustraum cone pointing: derived (2026-11-03) *derived*](notes/gui_cad.md#frustraum-cone-pointing-derived-2026-11-03-derived)
- [Frustraum pointing tutorial: clearance, power balance and drive (2026-12-03) *derived*](notes/gui_cad.md#frustraum-pointing-tutorial-clearance-power-balance-and-drive-2026-12-03-derived)
- [Visibility default on the GUI presets (2026-11-03) *measured*](notes/gui_cad.md#visibility-default-on-the-gui-presets-2026-11-03-measured)
- [Cavity selection: contact trimming, kept parts and obstacles (2026-12-11) *derived*](notes/gui_cad.md#cavity-selection-contact-trimming-kept-parts-and-obstacles-2026-12-11-derived)
- [Foil faces, curved foils, and films in open pockets (2026-12-11) *derived*](notes/gui_cad.md#foil-faces-curved-foils-and-films-in-open-pockets-2026-12-11-derived)
- [Fitted apertures on CAD cavities (2026-12-12) *derived*](notes/gui_cad.md#fitted-apertures-on-cad-cavities-2026-12-12-derived)
- [CAD halfraums away from TCC (2026-12-14) *derived*](notes/gui_cad.md#cad-halfraums-away-from-tcc-2026-12-14-derived)

### [notes/optimization_repointing.md](notes/optimization_repointing.md)

Error budgets, retuning and constrained re-pointing.

- [Beam-error budgets (2026-10-17) *derived*](notes/optimization_repointing.md#beam-error-budgets-2026-10-17-derived)
- [Retuning to a reference drive (2026-10-17) *derived*](notes/optimization_repointing.md#retuning-to-a-reference-drive-2026-10-17-derived)
- [Retuning faces and foils; the held level (2026-11-02) *derived*](notes/optimization_repointing.md#retuning-faces-and-foils-the-held-level-2026-11-02-derived)
- [Aperture keep-out rims (2026-11-03) *derived*](notes/optimization_repointing.md#aperture-keep-out-rims-2026-11-03-derived)
- [Re-pointing studies on the public API (2026-11-18)](notes/optimization_repointing.md#re-pointing-studies-on-the-public-api-2026-11-18)
- [Capture and clearance rules as optimization quantities (2026-11-18) *derived*](notes/optimization_repointing.md#capture-and-clearance-rules-as-optimization-quantities-2026-11-18-derived)
- [Constrained re-pointing: an irradiance ceiling and mode gates (2026-11-18) *measured*](notes/optimization_repointing.md#constrained-re-pointing-an-irradiance-ceiling-and-mode-gates-2026-11-18-measured)
- [Constrained re-pointing: convergence on a feasible, active start (2026-11-18) *measured*](notes/optimization_repointing.md#constrained-re-pointing-convergence-on-a-feasible-active-start-2026-11-18-measured)
- [Optimization defaults decided (2026-11-18) *measured*](notes/optimization_repointing.md#optimization-defaults-decided-2026-11-18-measured)
- [One pointing over several phases of a pulse (2026-11-18) *measured*](notes/optimization_repointing.md#one-pointing-over-several-phases-of-a-pulse-2026-11-18-measured)
- [Re-pointing tools: inner budget, smallest shift, and pulse-shape budget (2026-11-18) *measured*](notes/optimization_repointing.md#re-pointing-tools-inner-budget-smallest-shift-and-pulse-shape-budget-2026-11-18-measured)

### [notes/optimization_defaults.md](notes/optimization_defaults.md)

Optimizer internals, defaults and cost.

- [Mode gates in physical units (2026-11-19) *measured*](notes/optimization_defaults.md#mode-gates-in-physical-units-2026-11-19-measured)
- [Multipliers from the converged active set (2026-11-19) *measured*](notes/optimization_defaults.md#multipliers-from-the-converged-active-set-2026-11-19-measured)
- [Multi-phase re-pointing pieces as API (2026-11-19) *derived*](notes/optimization_defaults.md#multi-phase-re-pointing-pieces-as-api-2026-11-19-derived)
- [Inner-run options, a wall-loss scenario warning and laser delivery figures (2026-11-19) *measured*](notes/optimization_defaults.md#inner-run-options-a-wall-loss-scenario-warning-and-laser-delivery-figures-2026-11-19-measured)
- [Defaults changed (2026-11-19) *measured*](notes/optimization_defaults.md#defaults-changed-2026-11-19-measured)
- [Evaluation cost, measured (2026-11-19) *measured*](notes/optimization_defaults.md#evaluation-cost-measured-2026-11-19-measured)
- [The aperture keep-out's exact interval minima (2026-11-20) *measured*](notes/optimization_defaults.md#the-aperture-keep-outs-exact-interval-minima-2026-11-20-measured)
- [The dropped-bundle tutorial's long runs under rounding (2026-11-20) *measured*](notes/optimization_defaults.md#the-dropped-bundle-tutorials-long-runs-under-rounding-2026-11-20-measured)
- [Gate floors, scale regularization, and summary counts as API (2026-11-20) *derived*](notes/optimization_defaults.md#gate-floors-scale-regularization-and-summary-counts-as-api-2026-11-20-derived)
- [Least violation, capped inner runs and phase 1's budget (2026-11-20) *measured*](notes/optimization_defaults.md#least-violation-capped-inner-runs-and-phase-1s-budget-2026-11-20-measured)
- [The ellipse distance of the keep-outs (2026-11-25) *measured*](notes/optimization_defaults.md#the-ellipse-distance-of-the-keep-outs-2026-11-25-measured)
- [Beam rules of engagement (2026-11-25) *engineering default*](notes/optimization_defaults.md#beam-rules-of-engagement-2026-11-25-engineering-default)
- [Inner runs of at least 10 iterations on a constrained run (2026-12-09) *measured*](notes/optimization_defaults.md#inner-runs-of-at-least-10-iterations-on-a-constrained-run-2026-12-09-measured)

## Contents

Status: *current* unless marked; "in part" means some values were replaced later (the
callout in the section states which).

**Laser–plasma, facility data and file formats**
- Cross-beam energy transfer (CBET); Wavelength detuning (NIF); Backscatter; Unconverted
  light (NIF); NIF quad names and bundles; Pointing and alignment; VisRad; State of the
  art (pointing design and tools); Beam clearance methodology (clearance defaults).
- Later search (2026-10-16): LMF Shot RI Resources and the VisRad manual (NIF beam
  table, CPP spots, TaLIS rules, OMEGA).
- VisRad interchange formats (2026-10-16): SST, summary, power and workspace formats;
  "VisRad workspace files (2026-10-17)"; "VisRad JSON workspaces (2026-11-16)"; "VisRad deposition parity: hohlraum runs
  (2026-10-21)" (`VisRadProfile`: growth 0.67, measured plates, the faint wings); "CAD
  import, remeshing and surface fits" (bullets "Flat CAD elements", "Tori", "Cost of
  fitting faces of none of the kinds", "Fitting CAD by default", "Sampled visibility on
  folded elements", "Parts of fitted CAD", "STEP import"); result tables; items to verify at work.

**Radiation, meshes and scale**
- Gold wall loss and thin-foil burnthrough (2026-10-16); Hohlraum mesh work-precision
  (2026-10-16); Compact capsule mesh (2026-10-22); Partial visibility (2026-10-22); Monte
  Carlo radiosity reference for partial visibility (2026-10-22) (*in part*: balancing on
  flat facets); Balancing on the curved path against a continuum Monte Carlo
  (2026-10-22); Default capsule mesh and visibility
  (2026-10-22) *decision*.
- Large radiation models (2026-10-24) (*in part*: Float32 by default); Hierarchical view
  factors (2026-10-24) (*in part*: `tol`, thresholds); Storage and solver as separate
  choices (2026-12-13); The H-matrix's N^1.5 remainder (2026-10-25); H-matrix near field: zero
  blocks and cut rows (2026-10-26; vectorized sector contour; contiguous quadrature, dropped); H-matrix visibility certificates (2026-10-27); Prism certificates for the waist gap
  (2026-10-26); Deposition-operator rays
  and sliver view factors (2026-10-25); Compile latency (2026-10-25); Closure on bored,
  windowed and CAD cavities (2026-10-25); Compact capsule rows at capsule_h = h/3
  (2026-10-25); Halfraum ends and starters (2026-11-02); Hohlraum profiles: frustraums
  and multi-section walls (2026-11-02) (the frustraum starter's public dimensions);
  Frustraum cone pointing: derived (2026-11-03); Frustraum pointing tutorial: clearance,
  power balance and drive (2026-12-03).

**Design, errors and shot review**
- Beam-error budgets (2026-10-17); Retuning to a reference drive (2026-10-17); Implosion
  metrics (2026-10-22); Young 2020 validation (2026-10-24); LEH shield (sombrero)
  (2026-10-24); Backlighter foil on the line of sight (2026-10-24); Backlighter
  conversion efficiency and the photometric chain (2026-10-24); Weighted He-α CE
  compilation (2026-10-26); He-α CE: saturating peak (2026-10-26); Example NIF cone
  pointing: unsourced (2026-10-27) *decision* (the quick start's aims); Frames and
  placement (2026-10-28) (port-frame x̂, Euler order, `component_frame` rules).

**Hohlraum dynamics and CBET calibration** (HYBRID-E)
- HYBRID-E (N210808) hohlraum and LEH size (2026-10-20); Literature review against
  Kritcher et al. 2024 (2026-10-22); Mock HYBRID-E pointing (2026-10-23).
- Moving wall on keyframes (2026-10-23) (*in part*: speed); Closing entrance holes
  (2026-10-23); Inner-beam bubble absorption (2026-10-23) (*in part*: defaults); both
  refitted in Hohlraum dynamics calibrated to published data (2026-10-24); Computed LEH
  closure (2026-10-24).
- Two-zone CBET calibrated to PRE 109 Fig. 9 (2026-10-23) (`n221204_cbet`); Joint
  multi-shot CBET calibration (2026-10-24) (`hybride_cbet`); Joint multi-shot CBET
  calibration: the null (2026-10-25) (`hybride_cbet_iraum`); Inner-cone SBS time
  histories and the late-time refraction (2026-10-25); CBET validation, the quad-level
  clamp, and the Langdon effect (2026-12-18) (clamp values of the two joint fits
  multiplied by 4; `electron_order`).

**Energetics and the N221204 benchmark** (in order; read the last for the current state)
- N221204 time-dependent benchmark (2026-10-23) (numbers of their day); PRE 109 Fig. 10
  digitization (2026-10-24).
- Wall material, conversion and capsule energetics (2026-10-24) (*in part*); N221204
  late-time drive (2026-10-24) (`wall_history`; numbers of their day); Wall re-emission
  and the capsule radius (2026-10-24) (*in part*: `release`); Zylstra 2022 LEH pair,
  time-dependent (2026-10-25); Energetics defaults and the capsule share (2026-10-25)
  (*in part*; the DU factor is current); Late-time drive: the wall, the plasma and Dante
  (2026-10-25); The P2 swing: capsule radius, backscatter and the collision
  (2026-10-25); **Capsule absorption, conversion and the ablating-wall release
  (2026-10-25)** (the current energetics defaults and N221204 numbers); Capsule radius
  schedules: published histories and the API (2026-10-26).

**Spectra and diagnostics**
- Spectral radiosity, M-band and a synthetic Dante (2026-10-24); Dante channel responses
  and the unfold (2026-10-24); Laser-spot spectrum (2026-10-24) (α_M 0.55 with thermal
  spots); Per-cone M-band in the drive history (2026-10-27); Dante-family hardware and
  geometry: what is public (2026-10-29); X-ray imagers, radiography and streaked
  diagnostics: what is public (2026-10-29); Dante field of view and reference area
  (2026-10-29); Public diagnostic definitions and the time-dependent Tr area (2026-10-29);
  The x-ray pinhole imager model and its public definitions (2026-10-29); Backlit
  radiography: the model and its public definitions (2026-11-01); Synthetic Dante
  tutorial: small holes, view angle and the line of sight (2026-12-03).

**Hydrodynamics coupling**
- Capsule drive hand-over and CompactLES stage 0 (2026-10-24).

### Where the current defaults are set

| Default (src) | Value | Section |
|---|---|---|
| `WallLossAlbedo` `release` | 1.0 | Capsule absorption, conversion and the ablating-wall release §1 (closure: Wall re-emission and the capsule radius §1) |
| `drive_history` `wall_history`, `wall_release` | on | N221204 late-time drive; Wall re-emission and the capsule radius |
| `DU_LOSS_FACTOR` (`du_wall_loss`, `uranium`, `nif_uranium`) | 0.836 at 300 eV, T^-0.2, 0.7 µm Au liner | Energetics defaults and the capsule share (factor); Wall material, conversion and capsule energetics §1 (model) |
| `gold()`, `uranium()` conversion | 0.9 (0.75 until 2026-11-18) | Material defaults and their sources, "Decisions of 2026-11-18" (before: Capsule absorption, conversion and the ablating-wall release, "What changed") |
| `Conversion()` `efficiency` | 0.9 (0.75 until 2026-11-19) | Defaults changed (2026-11-19) §1 |
| `ApertureKeepOut` `softness` | 1e-4 mm (the exact minimum until 2026-11-19) | Defaults changed (2026-11-19) §3 |
| `optimize_pointing` `smooth_cut` | on: a hard-cut `VisRadProfile` scenario optimized at `taper = 1`, reported under the hard cut (since 2026-11-19) | Defaults changed (2026-11-19) §4 |
| `optimize_pointing` `phase1` | on (off until 2026-11-19); `relaxation` off | Defaults changed (2026-11-19) §5 |
| `foil_material()` (`foil`, `backlighter_foil`; GUI foil starter) | Au 0.8 / 0.8; mid-Z suggested 0.55 / 0.35 | Material defaults and their sources, "Decisions of 2026-11-18" |
| GUI hohlraum part, closed windows | 0.8 / 0.9 (`gold()`) | Material defaults and their sources, "Decisions of 2026-11-18" |
| `nif_conversion()` (`nif_gold`, `nif_uranium`) | 0.7 t^0.12 ≤ 0.95 | Wall material, conversion and capsule energetics §2 |
| `CapsuleAlbedo` | α_c 0.2, `outside_absorptance` 0 | Wall material, conversion and capsule energetics §3 (0.2); Capsule absorption, conversion and the ablating-wall release (`outside`) |
| `WallMotion` | 0.185 mm/ns from 0.8 ns, stopping 0.45 mm in | Hohlraum dynamics calibrated to published data |
| `BubbleAbsorption` | speed 0.36 mm/ns, delay 0.25 ns, q 1.8, opacity 0.111 | Hohlraum dynamics calibrated to published data |
| `ablator_plasma`, `AblatorAbsorption` | flux limit 0.15, wall speed 0.13 mm/ns, zones (360, 90), multiplier 1 (range 0.7–1.4); in no default | Ablator plasma and the capsule radius |
| `displacement_kernel` | shell at 0.2 of the initial radius, knots every 0.1 ns, `RocketModel()`, lateral motion for l = 2; −10.1 to −10.6 µm per % and per mm of radius for symcaps; 12 ± 9 µm more prolate than the shell of HYDRA simulations | "Lateral motion of the shell in `displacement_kernel`" and "Conversion from the flux P2 to the hot-spot P2" |
| `InnerLossError` shift | range ±0.9 with the bubble, ±0.3 with the ablator plasma; in no default | "Lateral motion of the shell in `displacement_kernel`" and "Conversion from the flux P2 to the hot-spot P2" |
| `InnerLossError` change | range ±4 with the bubble, ±3 with the ablator plasma, both extrapolated; in no default | "Small and large pointing changes"; test in "Thin-wall signals and the split pointing" |
| `plume_bubble` | opacity 0.219 mm⁻¹, `dome_width` 0.9 mm, 24 slices | Gold bubble validation, shaped walls, and alternate models |
| `LipClosure` | 0.022 mm/ns at 100 eV, depth 0.24 mm, hold 0.4 ns | Computed LEH closure |
| `VisRadProfile` | growth 0.67, measured plates | VisRad deposition parity: hohlraum runs (2026-10-21) |
| `hohlraum()` capsule mesh, `Target` visibility | `:compact`; `:centroid` (`:sampled` for CAD targets) | Default capsule mesh and visibility |
| `Target`/`hohlraum()` `closed`, `cad_target`/`visrad_target` `closed` | `hohlraum()` true; others false (declared when apertures close the cavity) | Closure on bored, windowed and CAD cavities |
| `fit_apertures`, `cad_target`/`visrad_target` `apertures` | `pair` 0.25, cut cost factor 4, 32 rays per element, contact reach a quarter element; `apertures` off | Fitted apertures on CAD cavities |
| `enforce_closure!` divergence test; GUI drive aperture fit | throws when a row ends more than 1e-3 from closed; the drive fits apertures when the parts leave more than `CAVITY_MAX_LEAK` and uses them within it | Fitted apertures on CAD cavities |
| `enforce_closure!` `min_closure`; GUI `CAVITY_MIN_CLOSURE`, `CAVITY_MAX_RAW` | 0 (every row balanced); the drive 0.8, and no balancing when raw rows cover more than 10% of a cavity's area | Fitted apertures on CAD cavities ("Rows left raw") || `curved_components` / CAD `fit` | fit on with `remesh`, `minfraction` 1e-3 | "Fitting CAD by default" (`minfraction`) and "Parts of fitted CAD" (fit on), under CAD import |
| `read_step` meshing, `step_components` | `size` 0.5 mm, `angle` 30°, `minsize` size/10, no size carried from edges; `minfraction` 0 | "STEP import", under CAD import |
| GUI `_CAD_CAVITY_ESCAPE`, `_CAD_CAVITY_SHARE`; `cad_roles` further cavity points | at most 0.5 of the rays escape, at least 0.25 of the wall part's area selected; centers of parts that 0.5 of the rays reach from the front | CAD halfraums away from TCC |
| `RadiationModel` storage and solver, `LARGE_MODEL[]`, `HMATRIX_DEFAULTS` | `HMatrix` at every size; LU up to 10,000 elements and GMRES above; `tol` 1e-6, η 1, leaf 48, maxrank 32 | Storage and solver as separate choices; Hierarchical view factors; The H-matrix's N^1.5 remainder (`tol`) |
| `nif_mband()` | outer 0.20, inner 0.042; materials Au and DU (its gold liner) | Spectral radiosity, M-band and a synthetic Dante §2; Per-cone M-band in the drive history (materials) |
| `mband_albedo` α_M | 0.55, thermalized | Laser-spot spectrum (recalibration); Spectral radiosity, M-band and a synthetic Dante §2 (first calibration) |
| `drive_history` `mband` (`MBandSplit`) | `nif_mband()`; edges [0, 1.8 keV, ∞], thermalized, α_M 0.55 (`mband_albedo`) | Per-cone M-band in the drive history ("On by default") |
| `spectral_solve` `spot` | `:radiation` | Laser-spot spectrum |
| `RocketModel` (`:n240210` / `:n240210_no_blowoff`) | Cj 3.657e-7, Cu 12.25, η 0.0771, γ 5/3 (no blowoff: 3.336e-7, 9.596, 0) | Blowoff-inertia rocket model and extended piston metrics |
| `ablator(:HDC)` / `ablator(:CH)` | α_c 2/7 (HDC), 2/9 (CH); conversion 0.3 | Hydrodynamic scaling, CH ablator albedo, and NLTE drive deficit |
