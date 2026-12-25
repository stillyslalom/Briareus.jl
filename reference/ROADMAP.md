# Roadmap

Open work only. Each item states where it stands, what remains and what data would settle
it. What has been done is in the git history and in the research notes
(`reference/notes/`; `reference/research-notes.md` lists every section by file), under
the sections named here. Items marked *(survey)* come from the code survey of 2026-11-02;
those under "Correctness" were read in the code, the rest are leads to confirm first.

Items are grouped by theme, and an item keeps its number for as long as it is open: code
comments, data headers and the literature reviews cite items by number. A closed item
leaves a gap (1, 3, 5, 25, and 38 are closed), and a new item takes the next free number wherever
its theme puts it (34–36 under "Pointing design and optimization", 37 under "Correctness",
and 39 under "Physics against shot data"). The next free number is 40.

Two other documents track related work: [userbase-roadmap.md](userbase-roadmap.md) covers
shot review, outages, the command line, and releases, and
[tauri-gui-roadmap.md](tauri-gui-roadmap.md) covers the browser frontend and the desktop
window.

**Scope** (user, 2026-12-23). Briareus remains flexible, and design studies remain separate
from it. The package supplies general physics models, operators, constraints, and an
optimizer, and a study for a particular platform or shot belongs in a package that depends on
Briareus. The following rules are proposed to maintain that boundary.

- The physics models accept any set of beams, with any aims, powers, spots, and gaps. A
  model does not contain a special case for one beam configuration.
- A feature enters the core when unrelated uses need it, such as symmetry tuning, a
  frustraum pointing, a backlighter, or direct drive. Code that serves one study remains
  with that study.
- Examples, tests, and validation cases use public mock-ups and published shots.
- A need that arises in a downstream study is recorded here as a general requirement,
  without the goals, dimensions, or results of the study.

**Priorities** (proposed 2026-12-23, not yet reviewed by the user; they replace the review
of 2026-11-18).

1. Laser–plasma physics that responds correctly to the beam configuration, with a stated
   uncertainty (the gold bubble in item 10, CBET in item 11, and the parameter
   sensitivities in item 39).
2. The energetics and the wall and spectral closures (items 12, 4, 13, and 17).
3. The reliability of the general constrained optimizer (item 36), and the remaining
   pointing API and clearance rules (items 34 and 35).
4. The release, CAD, and GUI items.

## Release

2. **Desktop launch.**
   - The Tauri installers (`dev/release/README.md`) build on CI: a 163 MB Windows setup
     program and a 221 MB macOS disk image, signed ad hoc. The cold launch of an installed
     window and the signing and notarization path with real certificates remain
     unchecked, and the disk image exceeds the 200 MB target.
   - The precompile workload changes the default drive at the round-off level (P0 is
     5e-17 with it against 7e-17 built without it). The change is harmless and
     unexplained.

## Correctness

4. **Engineering closures to validate.** Three closures need validation: the radiosity
   clamp of the re-heated wall (≥ 0, albedo 0, no emission; `history.jl`, eae01d4), the
   conversion of overlapping colors at the flux of each color, and the liner blend in
   `WallLossAlbedo`. *Data:* a radiation-hydrodynamics run of a wall heated, cooled and
   heated again (a prepulse and gap).
   The wall albedo of a fixed-time scenario also needs a check. A standalone `solve`
   evaluates `WallLossAlbedo` at the time since the pulse start (0.754 mean over the
   wall at 1 ns in an ignition-scale picket), while `drive_history` follows the
   temperature history of each element (0.607 at the same time). A phase scenario uses
   the per-element albedos of the history through `history_state(target, history,
   time)`, with the wall mean as an option. `Scenario`
   and `remake` take its `time` and `albedo`, so one target is used for every phase, with
   the windows intact or burned through. On a public mock-up the drive of the standalone
   solve is 0.85–1.44 of the history's at four times of a pulse, and its P2/P0 is off by
   1.1–2.8 points; the wall mean of the history, used as one constant, is within 0.7%
   and 0.5 points ("Drive histories: sliver steps and
   the albedo of a phase"). A `Scenario` with a response on a `WallLossAlbedo` target
   (or a `BurnthroughAlbedo` over one) without `albedo` takes the 250 eV reference
   temperature (drive up to 1.64 of the history's mid-pulse) and now warns at
   construction, naming `history_state`; `albedo = :reference` marks the reference
   temperature as intended ("Inner-run options, a wall-loss scenario warning and laser
   delivery figures").
37. **Very short steps of `drive_history` on a cooling wall.** The planner no longer creates
    such steps ("Drive histories: sliver steps and the albedo of a phase"). *Remains:* a
    caller can still pass steps much shorter than `min_step`. The implicit part of the
    wall's release scales as Δ^(b−1), so these steps stiffen the radiosity system until
    GMRES does not converge (documented). A bound on the short-step factor in the
    wall-release kernel would be a physics change (user).

## VisRad parity and facility practice

*Data on hand (2026-11-18):* many VisRad runs are saved outside the repository: hohlraum
workspaces with VisRad's computed results at several mesh sizes, the probe kits, SST
pointing exports and a TaLIS report. They are non-public. Models may be tuned to and
checked against them; the files and their contents stay out of the repository, and the
notes describe them generically. Check them before listing a run as missing.

6. **VisRad deposition: shadowing and beam totals.** *State:* `VisRadProfile` is the
   VisRad profile law. It agrees with VisRad to 0.1–0.3% rms per element on plates and
   0.45–0.7% on hohlraum walls ("VisRad probe kits (2026-10-27): results"). *Remains:*
   - VisRad rescales each beam's total after shadowing: to its power when every ray hits
     something (per-plane normalization is +0.2–2.2% high on steep foils), and to a share
     within ±2.5% of the geometric one when part of the beam hits nothing (grid not
     identified).
   - VisRad's shadow rays lean outward in proportion to spot position (a virtual source
     12–19 mm upstream); axis shadowing misses by ~30% rms behind occluders. An
     aim-dependent mask conflicts with an operator built once per geometry.
   - The leak through the LEH washer (≤ 7 × 10⁻⁴ TW/cm²) is not reproduced.

   *Data:* occluders ~2 and 10 mm upstream and a foil off focus; the Laser Beam Summary
   export of the spot-rotation workspace (`read_visrad_summary` end to end).
7. **Benchmark against VisRad.** *State:* the saved runs contain only VisRad's deposition.
   Their radiosity and view-factor sections are empty in every file ("VisRad benchmark
   beyond deposition: the saved runs"). With VisRad's deposition as the source, Briareus on
   VisRad's profile law differs after the same radiosity solve by 0.13–0.17% rms on the
   gold, −0.05 to −0.08% in the capsule's flux and ≤ 0.03 pp in P2, and all of the
   difference comes from the deposition (the drive level follows VisRad's per-beam totals,
   item 6). The VisRad view factors, visibility and closure are not yet compared.
   `compare_visrad(workspace, solution; elements)` compares radiosity, temperatures, drive
   and modes element by element once VisRad exports them (aa19750). *Remains:* in VisRad,
   compute the radiosities of one saved hohlraum run at ~0.6 mm and one at 0.1 mm, save, and
   export the Surface Element Properties of the gold objects and the capsule with the Power
   Summary; then run `compare_visrad`, confirm the export's index base and write a reader
   for the populated radiosity section. `write_visrad_kit` cases are needed only for what
   the saved runs lack: primitives with curved surfaces, a closed entrance hole, a
   temperature-dependent albedo. A 0.1 mm run's `:sampled` view factors (60k elements) take
   more than 5 minutes on 16 threads; the comparison there used `:centroid` visibility.
8. **VisRad import and export: what is skipped.** Each case is warned about or refused;
   most need a sample workspace that uses the feature.
   - Beams: the green and red powers under the absolute and blue-relative models and
     the color multipliers are read (`visrad_unconverted`) but unchecked against a computed
     workspace, and the application holds one ratio per color, so differing fractions
     become their power-weighted mean; time-dependent powers
     (power mode ≠ 0; VisRad's time unit is seconds), energy-normalized beams, named
     pulse shapes; DPR beams; pointing method 1; target-mount and custom diagnostic-port
     frames (chamber-port frames are read); objects placed by a key point other than the
     centroid or a cylinder's top or bottom; quad beams pointed differently are averaged
     to one aim (warning only).
   - Objects: the `Time-Dependent …` tables, laser reflectivity, power self-emission;
     wall thickness, partial spheres and disks, and the primitives without a reader (cone,
     box, polygon, halfraum, rugby and slotted hohlraums, surfaces of revolution, and
     multi-element objects); the element order of primitive spheres, cylinders, disks, and
     hohlraums (no VisRad element table was compared for the cylinder and disk grids);
     `remesh`/`coarsen` do not reach primitive objects (they stay on VisRad's grid).
   - Workspace details to check on one small workspace with a rotated cylinder and a
     rotated CAD part: the Rotation/Spin mapping (tested on a 90° tilt only), primitive
     grid spacing, custom profiles' spot-size definition, and the units of a spherical
     beam aim (radians assumed, as for cylindrical aims); the export's column spellings,
     table order, fit weighting and odd-M sign.
   - Export: spot halos are dropped (VisRad has none); the GUI exports only an imported
     workspace.
   - Frames phase 4 (`reference/frames-design.md`): `Ref. Coord. Sys.` export, object
     hierarchies as anchored parts, and pointing method 1 (a distance toward a
     diagnostic port).
9. **Confirm against facility practice.** The items to confirm are the TaLIS 0.5° pivot
   per component (TCC or the mount), the side and shape of the 1ω footprint, which quads
   count as open for the 20° reflection rule, the NIF CMT XML schema, the SST preamble, and
   the element-export layout ("To verify with real files at work"), and the NIF cone
   pointing of the GUI presets and the 7700 mm lens distance (unsourced in
   `beam_table.jl`, `beam_geometry.jl`).

## Physics against shot data

Items 10–15 follow the 2026-10-22 literature review against Kritcher et al. 2024
("Literature review against Kritcher et al. 2024"; `reference/litreview/`).

10. **The P2 swing (N221204, PRE 109 Fig. 10).** *State:* nothing is fitted to Fig. 10. The
    swing reaches −0.156 at 5.25 ns and turns positive at 6.13 ns (Fig. 10: −0.170 at 5.6
    ns, 6.67 ns). Both outer cones are the bubble footprint since 2026-12-18 ("Both outer
    cones as the bubble footprint"). With the 50° cone as the footprint the swing reached
    −0.181 and turned positive at 6.19 ns, and the sensitivities in this item were measured
    on that footprint. Every published input tried moves the crossing by −0.10 to +0.16 ns;
    ~0.4 ns remains, which only the least constrained bubble inputs can carry ("The P2 swing",
    "Inner-cone SBS time histories"). A remeasurement on 874dcca without new data ("The
    swing and the bubble without new data"; `litreview/bubble_drivers.md`) found the swing
    unchanged since 2026-10-25. Lips held at a thermal-band depth (0.30–0.36 mm, an
    estimate) move the crossing by ≤ 0.02 ns, the wrong way. A tip slowed through the trough
    (a 0.5 ns delay) puts the crossing at 6.58 ns but deepens the minimum by 0.04, and
    N221204's trough contrast (16× total, 12× outer) lies at Izumi 2023's 15× ballistic
    criterion, so the slowed tip is not adopted. *Remains:* a HYBRID-E bubble speed and
    collision time (none found published); a thermal-band LEH radius or the warm lip's
    opacity; the rise (0.072 above Fig. 10 at 4.5 ns and 0.054 below at 5.0 ns, since the
    model falls into the minimum later and more steeply) and the foot at 3–4 ns (0.016–0.054
    above). `BubbleAbsorption(; profile)` and `plume_bubble` (2026-12-19, "Gold bubble
    validation, shaped walls, and alternate models") implement shaped axisymmetric walls
    (`HohlraumProfile` for frustraums and Robey 2018 recessed-pocket I-Raums) and a 3D
    parabolic-dome chord-integrated model calibrated to Izumi 2021 Fig. 10a (`opacity =
    0.219` mm⁻¹ at `dome_width = 0.9` mm, HYDRA rms 0.012 vs. 0.018 single-plane). On
    N221204, thin planes per cone (removed 2026-12-22) and the unrefracted 3D parabolic
    dome shift the upward zero crossing by −0.01 to +0.04 ns and 8 ns P2/P0 by +0.002 to
    +0.007.
    Enabling differential iris spot-and-ridge shadowing and first-principles Kruer dome
    refraction (`plume_bubble(; ne_tip = 0.036)`, corresponding to gold at `T_e ≈ 3` keV
    and `Z ≈ 50` at `opacity = 0.219` mm⁻¹ without fitting to N221204) moves the
    N221204 upward zero crossing from 6.18 to 6.61 ns on the uniform cut (6.67 ns in
    Fig. 10, `rms` 0.047 to 0.039; 6.56 ns and `rms` 0.038 on Kemp `history`; minimum
    −0.171 and crossing 6.49 ns on `measured`, with 8 ns Dante 1 at 291.8 / 315.2 eV),
    while lowering 6 ns capsule M-band P2/P0 from +0.149 to +0.113. The
    benchmark retains the hand-set picket ratio and unrefracted default, and comparisons of
    two pointings use the link relative to the reference design (user, 2026-11-18). The link (46d88e6, §5 of the same
    section) is opt-in: `picket_fluence`, `picket_ratio`, and `remake(bubble; picket_ratio)`
    compute the bubble speed from the energy-weighted picket fluence of the outer cones on the
    wall. On N221204 a ±0.5 mm re-pointing of the outer cones along z changes that fluence
    by ≤ 1% and the crossing through the bubble by ≤ 0.013 ns; unsplit outer quads raise it
    19% (−0.19 ns). The benchmark pointing gives a ratio of 1.147 against the calibration
    platform (1.1 when set by hand), on a proxy pointing and a digitized picket energy;
    ratios between pointings converge to < 1%. On the Izumi 2021 basecamp geometry with
    `z_b = 3.00` mm, splitting outer quads and cones lowers `picket_fluence.mean` by 27%
    (matching N180117), and the `1.5×` picket, `0.15` mg/cm³ fill, and `0.73×` split-picket
    trends predict −24.1, +11.7, and +18.2 µm (measured −21 to −24, +10 to +15, and +10 to
    +16 µm). Peak picket fluence does not bound the mean. With the outer cones
    moved +0.5 mm in z, the peak changes by ×1.000 and the mean by ×1.010. Ralph 2018's
    18.5% high-foot cone-fraction anchor is bracketed at 19.0%–19.1% on the 6.72 × 11.3 mm
    hohlraum at measured peak wall radius with z-scaled aims (17.7% at Young's 85% static
    radii). Validation
    remains against Young's dynamic albedo (requiring N170827's delivered per-beam
    powers), the N210808 proxy, and Callahan 2018's 39-shot curve (`callahan_p2_metric`
    implements Callahan's Eq. 4 figure of merit for relative design ranking). *Data:* bubble-tip or
    inner-spot histories (thin-wall or G-LEH), a HYBRID-E LEH-radius history, the 2DConA
    in-flight shell P2, the HYDRA multipliers behind Fig. 10, N221204's shell thickness at
    5–7 ns and per-cone backscatter history, and a tip position during the trough.

    Azimuthal localization (2026-12-07; constrained 2026-12-19). `BubbleAbsorption(; azimuthal_width)` (also
    through `remake`) assigns each active footprint beam a Gaussian kernel in azimuth. The depth
    tracks the local picket (`E e(φ)`, weighted by each footprint beam's picket power, or 1
    for each beam present when `picket = nothing`, so a gap of missing outer quads grows a shallower bubble). Each
    inner spot point is clipped and absorbed at the crossing azimuth, absorbed
    power transfers to nearby active outer beams, and the ridge band is localized around the
    crossing. Under the 4-fold 50° picket phasing of Izumi et al., Phys. Plasmas 30, 032706
    (2023), four of eight upper 50° quads hit within 5.6° of the 23.5° crossings, and
    `azimuthal_width = 15°` reproduces the measured +300 / −500 µm spikes and troughs (+283 /
    −510 µm at 5.5 ns), whereas 45° damps the modulation below 10 µm. On the symmetric NIF pointing with
    both outer cones in the footprint, 15° shifts the mean absorbed fraction by < 10⁻³.
    Since 2026-12-22 the local fluence is relative to a required `reference` pointing, and
    the bubble height is local in azimuth ("The local gold bubble with missing or moved
    quads"). A missing 44.5° quad lowers the absorption of the inner quad facing it from
    0.81 to 0.62 at 6 ns (0.72 at 45°). The default remains axisymmetric. A minimum depth
    from x-ray ablation in a gap changes the capsule modes by at most 0.05% and is not
    needed. `PicketLinkedBubble` with a finite width uses the local fluence of the wall
    deposition map (0.1–0.3% in l = 1 and 2 against the picket power per beam), and
    `beam_resolved_lpi` builds it together with the ray bypass normalized at the full design.
    *Open:* the lag of the wall behind a missing quad (up to 0.3%) and an azimuthal dome
    model. *Data:* 3D bubble or inner-spot images with missing or repointed outer quads.
11. **Shot-data calibration (CBET and effective parameters).** *State:* `n221204_cbet()`
    and `hybride_cbet_iraum()` share one builder since d72ed90 ("Joint
    multi-shot CBET calibration"; "CBET without new data: the Δλ slope and the Te
    history"). The models' dCF/dΔλ, 2–3× steeper than HYDRA's cross-shot response, is
    not shown to be a model defect. On the one step with the pulse held (from N220919 to
    N221204) the models give a hot-spot P2 step of +10.7 to +13.6 µm, the measurement
    +11.1 µm and HYDRA's runs +3.8 µm, and no model term (the clamp, a local depletion,
    the plasma state, the outside zone) reaches HYDRA's slope. A Te(t) that follows the
    Dante drive removes the fitted Te's dip at 5.5 ns, but it doubles the loss and
    worsens the Fig. 10 check on three shots, so it is not adopted. No parameter is fitted
    to Fig. 10, but the check is no longer blind, because model choices such as this one
    have been judged against it. The clamp
    limits the ion wave of a pair of quads since 2026-12-18 ("CBET validation, the
    quad-level clamp, and the Langdon effect"): a quad and its four beams give the same
    clamped transfer, and the fitted peak clamps (5.7×10⁻⁴ and 1.9×10⁻³) lie inside the
    range of HYDRA decks. The pair gains reproduce the 24-quad rates of Michel 2013 within
    2% over most of its Δλ scan. `CBET(...; electron_order)` with `langdon_order` adds
    the Langdon effect, which lowers the peak cone fraction by 0.03–0.10 at a fixed
    plasma state and is off by default because HYDRA's CBET is Maxwellian. *Remains:*
    - Fit effective parameters (cone multipliers, CBET multiplier and clamp, bubble
      transparency, wall speed, albedo) to measured in-flight and hot-spot P2/P4 and
      keyhole symmetry, with uncertainty, through a flux-P2 to hot-spot-P2 transfer.
      HYDRA's flat cross-shot dCF/dΔλ is no longer a target (user, 2026-11-18).
    - Ruof 2026's asymmetric rise cone-fraction response (the reduced CBET amplifies
      both cuts and raises, 1.2–1.5×) remains open.
    - Te is at the 5.5 keV fit bound at 8 ns; a laser-power Te prior is not run.
    - Ray-bypass CBET (2026-12-07). The reduced CBET lets every pair of beams at an LEH
      exchange as if they overlapped fully, so every quad of a cone gets the same exchange
      whatever its pointing. `RayBypass(reference = beams)` spreads each beam over cells of
      the crossing plane by its profile (the f-cone sum by default), runs the clamped
      exchange per cell at the local intensities, so that rays missing a partner keep their
      power, and normalizes the gain of each pair of cones to the reduced model's exchange
      between them at the reference pointing (a joint Broyden solve, 3–8 cell solutions).
      The calibrations therefore carry over at that pointing, and a move changes both the
      cone totals and the distribution over the quads of each cone. A 23.5° quad aimed 1 mm to the side keeps 24% more power than its cone in the
      tests. Where the reduced exchange moves most of a cone's power, the overlaps cannot
      carry it and the cones exchange less (13% less on the tests' uncalibrated smooth
      clamp). Against `VolumeCBET` on the same plasma its response to five re-pointing
      moves agrees within 2–20%, and `GaussianOverlap` is 20–37% low on the cone moves
      (2026-12-18). For azimuthally nonuniform sets of beams, the bypass is within 1.1–1.7%
      rms per quad and 4.8% at most ("Missing bundles with re-pointing"). These are
      comparisons between models of one prescribed plasma, and no published shot tests
      them. *Remains:* the plasma of each cell (one state per zone, as in the
      reduced model), and a check against CBET ray-traced through a simulated plasma.
    - `VolumeCBET` with a graded flow (`throat > 0`). With opposed flows in the two zones
      and a wide throat, no factors reproduce the zone exchange, and the model throws an
      error ("Reference factors with a throat"). The check excludes pairs that the reduced
      zone does not exchange, and the volume then transfers up to 0.64 TW between the outer
      cones without a target. A graded-flow study needs a normalization that does not
      match each pair in each region, such as one factor per region.
    - A Langdon order per cell in `VolumeCBET` from the local overlapped intensity.
    - Plasma-state tables as inputs, an inner-quad SBS proxy and the 23.5°/30° split
      remain. No resolved model moves the inner split toward HYDRA's (2026-12-18).
      *Data:* N230729
    transfer curves; per-shot plasma states. Haines et al., Phys. Plasmas 33, 112712
    (2026), Fig. 9, is such a curve for the neutron image against a flux P2 fixed in
    time. It is flat for applied P2/P0 of −0.03 to +0.035 on the ignition cliff, so a
    linear transfer needs in-flight shapes, and three nominal repeats of one design span 0.046
    in the inferred applied P2/P0, which bounds what a same-pulse P2 step can calibrate
    ("Drive asymmetry inferred from post-shot capsule simulations: Haines 2026").
    *Remains from it:* a fixed-in-time equivalent of a drive history's P2 (a weighted
    time average of `drive_history`'s capsule modes; the weight to be chosen), to set
    beside the three inferred values as a check.
12. **Absolute energetics on N221204** (`reference/litreview/energetics.md`,
    `late_time_drive.md`; "Absolute energetics without new data: the early peak and the
    missing sinks"). *State* (coarse mesh, 2026-12-18, both outer cones as the bubble
    footprint): the capsule share is 13.8% and the LEH share 24.2% (HYDRA 16.2 / 25.2);
    Dante 1 at 8 ns gives 292.5 / 315.9 eV over the initial / open area (310.1 measured);
    the whole-field view equals the view through the hole on N221204 within 0.1 eV. The
    numbers below that this State does not repeat were measured with the 50° cone as the
    footprint, which gave 13.9%, 289.7 / 312.9 eV and a Dante 1 about 3 eV lower through the
    flat top. *Remains:*
    - The rise through the peak: Dante rises 72 eV from 5 to 8 ns, the model 49 eV over
      the initial area and 60 eV over the open area. The "early peak" (13–20 eV above
      Dante at 5.0–5.5 ns) is the open-area face of this one error; on the Dante
      convention the model is within 6 eV there and 0.07 ns early. No existing input
      within its documented range adds more than 4 eV to the rise. *Data:* a
      thermal-band LEH radius, or HYDRA's loss history through the peak. A second
      public history to check the rise on: N230729's laser power and Dante temperature
      (Haines et al. 2026, Fig. 1(a)); its pointing is not public, so the check would
      use a mock-up pointing. An energy audit (`dev/hohlraum/blowoff.md`; "Wall blow-off,
      stagnation, and the Dante energy audit") shows that the initial-area deficit is not
      an energy deficit: matching it requires an x-ray source of 99–106% of the delivered
      laser power at the end of the flat top on three shots. On the open area the error is
      a store, with 89–161 kJ withdrawn on the rise and 103–174 kJ returned by 9.35 ns.
      No wall variant lowers the drive on the rise. *Data:* a conversion-efficiency
      history for a shaped pulse, since `nif_conversion()` uses absolute time and Lindl's
      fit is for a 1 ns pulse.
    - The drive after the laser falls: 27 / 35 / 45 eV low at 8.5 / 9.0 / 9.35 ns (35–54
      eV at 9 ns on three shots); the missing ~250–450 kJ is in the plasma, with an
      unpublished return rate (also limits quantitative modeling of long-coast designs such
      as Weber et al. 2026's 6.9 ns CH coast). Part of the return is now computed. The wall
      blow-off contains about 250 kJ of kinetic energy at 9.35 ns on N221204, and stopping
      it 0.86 mm from the wall (the ridge distance of Izumi 2023) returns 66 kJ. The Dante
      peak then moves from 8.0 to 8.25 ns, and the fall from 8.0 to 9.0 ns decreases from
      25.9 to 19.8 eV against 8.6 eV measured. The same stop changes the fall on N191118 and
      N210601 by less than 4 eV, because their pulses end before the blow-off arrives.
      *Data:* HYDRA's energy inventory through the coast, a
      post-shot synthetic Dante, Dante spectra between laser-off and bang, gated LEH
      images after laser-off.
    - A one-dimensional ablating wall in `drive_history` was built and removed
      (2026-12-16 to 2026-12-22; "The ablating wall: flux limiter, corona, and release"
      and "Model survey and removals"). After a foot, the effective-time closure loses
      10–31% more than that wall. With gas and corona, the wall raised Dante 1 on N221204
      by 6–7 eV from 6 to 8 ns, but it raised the capsule Tr to 315 eV against about 300
      in HYDRA, and Dante 1 remained 36 eV low at 9.35 ns. With a missing bundle it
      changed the l = 1 response of the capsule flux by 5% of its value. Published work
      attributes the drive deficit to the NLTE emission of gold, which such a wall does
      not compute. *Remains:* the late deficit, and the sink that holds the capsule near
      HYDRA while Dante rises. *Data:* a published internal Tr history to check the level,
      HYDRA's gas and corona energy history, and the corona's emission or cooling time
      after the laser falls.
    - Hydrodynamic scaling (`examples/hydro_scaling.jl`, "Hydrodynamic scaling, CH ablator
      albedo, and NLTE drive deficit"): at fixed static geometry and `du_wall_loss()`,
      constant peak $T_r$ across $S = 1 \to 1.8$ scales as $P_L \propto S^{1.85}$ (constant
      $\eta = 0.9$) or $S^{1.75}$ (`nif_conversion()`), vs. Weber et al. 2026's $S^{1.6}$
      in 2D HYDRA; `WallMotion`, `LipClosure`, `BubbleAbsorption`, and `nif_conversion()`
      have NIF-scale ($S = 1$) defaults. Chen et al. 2025 and Farmer et al. 2025 trace the
      hohlraum drive deficit and M-band overprediction to gold NLTE atomic rates.
    - The capsule share is 2.4–4.2 points below HYDRA. It and the LEH share move against
      each other under every input except a lower wall loss, which the DU calibration
      rules out. *Data:* the blow-off opacity or HYDRA's absorbing radius; the shell
      thickness at 5–7 ns; the radius histories.
    - Some sinks are sized from published numbers and not modeled: LEH windows, diffusely
      scattered laser light (5–9% of the light not absorbed at the first hit; one bounce
      sends 72% of it back to the wall) and specular glint, each under 2 eV. The He gas
      absorbs 4.5% in HYDRA. In the ablating-wall study it was not a drive sink.
    - The LEH difference of the Zylstra pair is 2–4 eV too large (N191118's pointing and
      cone fraction are unpublished), and the hot-spot velocity needs per-quad delivered
      powers.
13. **Spectral radiosity and diagnostics** (`reference/diagnostics-design.md`).
    - Dante needs measured Ni XRD and thin-filter transmissions; the angle scale,
      roughness and surface layer of the SiO₂ mirror (assumed or fitted; extrapolated
      below 2.2 keV); the within-group spectral shape (finer groups); the hardware and
      fields of Dante 2 and of Omega's Dante, which look through the hole because their
      fields are not public (`dante2()` assumes Dante 1's channels); time response and
      per-channel uncertainty, and an uncertainty band from `dante_unfold`; recording
      modes other than `history`; and field-of-view checks against Chen 2024, the BAH 27%
      ring occlusion and May 2015's cosine ratio. Sessions saved before 46d8a76 keep
      their through-hole Dante 1.
    - Diagnostic definitions phase 5 covers the SXI soft channel of the imagers,
      per-pixel gate times and near-pinhole perspective, and whether SXI and G-LEH 3–5 keV
      images need a non-thermal spot model. It also covers backlit radiography in the GUI
      (definitions are listed and can be ticked but record nothing), with ARC, opacity
      and streaked radiographs and a continuum, satellites, photon noise and scatter in
      the radiograph, and streaked VISAR and SOP. Only three diagnostic kinds are
      registered.
    - The radiosity needs a measured soft spectrum of spots in a cavity; the angle
      dependence of the M-band (Dewald 2020) and its emission from the outer bubble; the
      emission of the closing LEH plasma; a time-resolved M-band P2 against Dewald's
      Fig. 10; and a consumer of the M-band of the `CapsuleDrive` handover (item 18). `_ALPHA_M` rests on one
      observable (Dewald 2020 F_M). The spectral solve is Float64 only, so M-band and Dante
      objectives have no gradients. Block-GMRES and thermalized solves raise an error on
      non-convergence.
14. **Implosion metrics and UQ.** `RocketModel` / `RocketRadius` / `rocket_implosion`
    (Weber et al. 2026 App. A blowoff-inertia rocket), `asymmetry_cliff` (Johnson et al.
    2026 Eq. 10), and `mode_rke_fraction` (Hurricane et al. 2025 Eq. 6) are now implemented
    ("Blowoff-inertia rocket model and extended piston metrics"). Time-dependent error budgets
    and multi-shot trending
    are missing, as are focus, spot-size and timing errors beside pointing, power and
    positioning (linear propagation, Monte Carlo as the check). Groups over both
    hemispheres are refused. `burn_amplification` refuses Y_amp 40–80 (a gap in the
    published fits). `flat_kernel` stands in for Young's mode-1 Green's function. The
    sign convention from Yₗₘ to Young's Cartesian vector needs a check before vectors are
    compared (`litreview/asymmetry_transfer.md` §7).
15. **Backlighter physics and retune.** Open items are the low-Z end of He-α CE (one Ti
    point; no V/Sc data at 351 nm); pulse length and spot size as variables (CE ignores
    both); and continuum and higher lines in the filter pass band, detector response and
    the transmission of the object. The retune (core `retune_drive` with
    `FoilIrradiance`/`FaceFlux`, level held; "Retuning faces and foils; the held level")
    reports peak-to-mean but does not optimize it. It holds the albedos of the reference
    (linearized) and retunes powers; the pointing is not retuned.
16. **Unconverted light over time.** *State:* `unconverted_history` and
    `irradiance_history` exist, with `specular_check` and `preplasma_check` against the
    User Guide's 10⁸ W/cm², the *Irradiance* chart of the GUI's Time tab, and the
    prepulse in the Tr of the drive history ("Unconverted light over time", "The prepulse
    in the drive history"). *Remains:*
    - pointing or geometry that changes in time (a deposition per configuration);
    - a fluence-based damage criterion beside the irradiance threshold, and where the
      specular 1ω reflection goes (the check tests the threshold only);
    - the footprint's phase-plate edge blur (a flat-top square now).

    *Data:* the unconverted fraction vs. pulse shape and the prepulse level; plasma,
    damage and specularity thresholds of Au, Al and Si at 1ω and 2ω.
17. **Per-color sources and a materials library.** *State:* `solve`, `drive_history`,
    `flux_response` and `retune_drive` take per-color sources, and the drive, histories and
    capsule retune of the GUI take the ratios and prepulse of the Drive panel ("Unconverted
    light: absorption and conversion vs. wavelength"). *Remains:*
    - the M-band of unconverted light (the M-band stays the 3ω light's);
    - data on the conversion of overlapping colors (each color at its flux is an
      engineering default) and on whether the 3ω intensity table applies to 1ω and 2ω
      (Mead's Iλ² scaling would shift it);
    - materials: `material_library()` holds the defaults that have a source, each quantity
      with its source and uncertainty (154a4c5; "Material defaults and their sources").
      Since aa7135f (user decisions, 2026-11-18) `gold()` and `uranium()` convert at 0.9
      (Young 2020's static NIF setting; the capsule Tr of the default hohlraum rose 4.66%,
      with P2 unchanged), the GUI's hohlraum is `gold()`, and foils take `foil_material()`:
      gold at 0.8/0.8 (Dewald 2008 at 10¹⁵ W/cm², Lindl's wall loss), the mid-Z backlighter
      foils on a suggested range (conversion 0.1–0.6, albedo 0.3–0.8, which are not
      measurements). Left: a measured 3ω broadband conversion for the mid-Z foils and the
      ablators (CH, HDC, Be), and an albedo specific to Be (`ablator(:HDC)` = 2/7 and
      `ablator(:CH)` = 2/9 now use Landen et al. 2024's simulation scaling; none found
      public for Be); the
      capsule conversion 0.3 (user); a Help entry for the foil ranges if the GUI lists foil
      materials. Since 2026-11-19 the default efficiency of `Conversion()` is 0.9, as for
      `gold()` ("Defaults changed (2026-11-19)").

39. **Uncertainty of the laser–plasma models.** *State:* `ModelEnsemble` and
    `ensemble_spread` evaluate any result over a set of bubble and CBET models, with sourced
    ranges in `bubble_parameter_ranges` and a field for each scaling exponent. Sensitivities
    on four public configurations are in `examples/lpi_sensitivity.jl` (research notes,
    "Uncertainty of the laser–plasma models (2026-12-23)"). `AblatorAbsorption` adds the
    plasma ablated from the capsule, which accounts for most of the capsule-radius effect
    ("Ablator plasma and the capsule radius (2026-12-23)"). Errors in the form of the models
    exceed the parameter uncertainty, and `InnerLossError` represents them. The six varied
    symcaps of Izumi et al. determine its range ("Error in the form of the models"). The check
    below is met for the bubble model at five of the six times from 5.0 to 7.5 ns and for the
    time average of N221204. It is not met before 5 ns, at 8.0 and 8.5 ns, or for the ablator
    plasma on N221204. The time-averaged P2 of a new design without a tuning shot has a half-range
    of about 5% of P0. `displacement_kernel` converts the flux P2 to µm without a fit to a shape
    ("Conversion from the flux P2 to the hot-spot P2"), and the six symcaps then agree within
    4.7 µm rms with the ablator plasma. The kernel includes the lateral motion of the shell, which
    causes the response to early flux ("Lateral motion of the shell in `displacement_kernel`").
    The wall albedo of the shape studies follows from the pulse of each shot with
    `uniform_drive_history` ("Wall albedo against time in the shape studies").
    *Remains:*
    - the conversion of the flux P2 to an absolute shape. For six HYDRA flux histories,
      `displacement_kernel` computes a shell that is 12 ± 9 µm more prolate than the published
      shell, which corresponds to 1% of flux P2 with an unknown cause. The hot spot is a further 5 to
      27 µm more oblate, because the stagnation reverses the effect of the foot. The kernel has no model
      of the stagnation. For two implosions of Masse et al., the computed shell P2 is 1.6 to 2.5
      times the simulation, and a one-dimensional hydrodynamic calculation also exceeds it. A
      two-dimensional capsule simulation with a known flux history would separate these causes;
    - the hot-spot P2 of N171212 (1.5 times the picket), which changes less than measured although
      its computed loss changes more than the thin-wall signals show;
    - the inner-power loss in the larger hohlraum of N221204, which is too large between 5.5
      and 7 ns with the bubble and ablator plasma together. The CBET model, HYDRA's bubble
      trajectory, and the picket ratio are excluded as causes ("N221204 with the inputs of
      HYDRA"). The interaction of the bubble with the ablator plasma is also excluded
      ("Coupling of the bubble to the ablator plasma"): the ram pressure slows the tip by
      0.01 mm at 6 ns, and confinement by the bubble increases the loss. The scaling of the bubble
      optical depth is excluded as well ("Scaling of the bubble optical depth"), because the gold
      would have to be 2 to 4 times hotter than on the basecamp. The bubble alone nearly
      accounts for the total inner loss that HYDRA requires on N221204, which leaves almost none
      for the ablator plasma. The remaining candidates are the re-emission of the power absorbed
      in the ablator plasma and an offset of the flux P2 with another cause. The public data do
      not separate them;
    - the P2 of N221204 at 2–4.5 ns, before the bubble absorbs much inner power, and at 8.0 and
      8.5 ns. The loss error does not cover these times;
    - further shots with a measured shape and a published pulse, which would narrow the range
      of the loss error or show that it depends on the platform. A review found about 24
      (`reference/litreview/symmetry_shots.md`). The range contains the changes among five HDC
      symcaps in a 6.2 mm hohlraum, with an rms error of 3.7 µm against 7.4 µm without absorption.
      HYBRID-B is the next test, because its capsule radius and fill vary at a nearly constant
      cone fraction;
    - the emitting wall in a pointing change ("Wall motion, emission angles, and the outer
      pointing"). With a fixed wall and plausible aims, the response of P2 to the outer pointing
      agrees with published values within the uncertainty of the aims. `moving_hohlraum` at its
      full displacement reduces this response by a factor of about 4 in a cylinder, and
      isotropic emission restores a third to two thirds of the loss. `wall_parameter_ranges`
      represents both in a `ModelEnsemble` ("The wall in the ensemble"). For 0.1 mm of the
      outer cones, the wall causes a standard deviation of 1.5 to 1.9 µm in the change of core
      P2 of symcaps without cross-beam transfer, and about 0.1% of P0 in the flux P2 of a
      HYBRID-E cylinder with transfer. The symcaps with the ablator plasma prefer a smaller
      displacement than the LASNEX simulation of BigFoot. A measured angular distribution of the wall emission at
      peak power would reduce the spread;
    - the error of the inner loss in a pointing change ("Small and large pointing changes",
      `examples/pointing_change.jl`). `change` of `InnerLossError` represents it in proportion to
      the computed change of the loss. It dominates the uncertainty of small and large shifts and
      of a missing quad: 4.0% of P0 in P2 for 0.5 mm of the outer cones, against about 1%
      from all other sources together. Its range is extrapolated from ten symcaps that vary
      the target, pulse, and quad splitting. A literature search found one direct measurement for a
      change of the pointing, the thin-wall signals of N180117, and the computed loss change agrees
      with them within about 1 in units of `change` ("Thin-wall signals and the split pointing").
      The cones of that shot move only 0.2 mm, in opposite directions. For the frustum
      pairs of Baker et al. (2023) with shifts of 0.1 and 0.2 mm, the bubble and transfer models
      compute 17 to 23 µm per 0.1 mm for wall fractions of 0.5 and 1, against 7 to 12 µm measured.
      No combination of plausible aims, cone fractions, and wall fractions agrees with the measurement
      ("Frustum: timing of the transfer and unpublished aims"). No public measurement or
      simulation of the loss was found for shifts of several tenths of a millimeter in one direction;
    - the response of the frustum to the wall angle, which is 28 to 34 µm against 38 to 52 µm
      measured. Its ratio to the pointing response is too small by a factor of 1.7 or more for all
      sampled inputs. The probable cause is the direction of the wall plasma, on which the
      cross-beam transfer does not depend in the model;
    - the response to the cone fraction, which agrees for the frustum (2.7 to 3.8 µm per 0.01
      against 3.5) and is too large for the BigFoot cylinders (2.9 to 4.3 µm, against 1.9 to 2.8 µm
      measured and 2.9 to 3.1 µm in HYDRA). The wall
      motion increases the BigFoot response by 25 to 50%, and a LASNEX simulation supports about 0.6
      of the full displacement. A separate displacement of the inner spots reduces the slope by only 3
      to 14% ("Displacement of the inner spots"). Inner aims 0.5 to 1 mm farther from the waist than
      assumed would account for the excess over HYDRA. The kernel is an improbable cause, because its
      integral at peak drive agrees with the simulations of Pak et al.;
    - published absolute aims for the shots of the review, because the response changes by a
      factor of 2 to 3 within the range of plausible aims.

    *Check:* the ensemble spread on N221204 and the Izumi cases contains the measurements
    that were not used in a calibration. *Data:* 3D bubble or inner-spot images with
    nonuniform outer beams. Two literature searches found none, so the bubble in an
    azimuthal gap between spots rests on the phasing experiment of Izumi et al., Phys.
    Plasmas 30, 032706 (2023).

## Pointing design and optimization

Items 34–36 cover the general tools for choosing aims and powers under limits on drive
shape, peak irradiance, clearance, and power, at one time or over several phases of a pulse.
The public examples are the pointing tutorials in `docs/literate/`.

34. **Pointing API.** *State:* the public API covers grouped, held, and scaled parameters,
    subsets of the beams, several phases of one pulse (`PhasedScenario`), gates and
    ceilings, pulse shapes, and summaries. The research notes describe it ("Re-pointing
    studies on the public API"; "One pointing over several phases of a pulse"; "Multi-phase
    re-pointing pieces as API"; "Gate floors, scale regularization, and summary counts as API"). *Remains:*
    - **Geometry queries.** Overlap and reach estimates need `closest_hit` as a method on the
      target (it takes the internal `BVH`), and the beam section at a plane as a
      `beam_section(beam, point, normal)` (`_beam_at_plane` is shaped for CBET).
    - **Parameterizations.** A wrapper's values cannot be read off beams.
    - **Phases.** A power scale cannot be shared across phases, `shift_objective` has no
      method for a `PerPhase`, and no tutorial runs a `PhasedScenario` (over a minute of
      build time).
    - **Pulse shapes.** `pulse_shape_groups` has no weights per phase (user), and an
      optimization with the grouped scales as its parameters takes several calls.
    - **Evaluation cost** ("Evaluation cost, measured (2026-11-19)"; "The aperture
      keep-out's exact interval minima (2026-11-20)"). The rim search of the aperture
      keep-out on values, repeated in every chunk of a gradient, is now its whole cost
      (1.8 ms for 46 quads on one thread). A cache across chunks would reduce that to about
      a fifth, but it would add state to the keep-out.
35. **Capture and clearance rules in the optimization.** *State:* `clearance` and
    `talis_check` check a finished design on the worst case over pointing, positioning and
    focus errors (reports, not differentiable), and `placement_sweep` runs the capture and
    clearance checks at each step. For the optimizer, since 2c1825c ("Capture and clearance
    rules as optimization quantities"), these exist: the keep-out terms as public quantities
    (`keepout_clearance`, `keepout_penalty`, `direct_fraction`); the light on named parts
    for floors and ceilings (`power_fraction` with `clipped_fraction(ev, names...)`);
    `HardwareKeepOut`, the exact worst-case distance from a beam's envelope to named
    hardware, smooth in the beams and within 1e-6 mm of `clearance` (lower by up to 0.4 mm
    where `clearance` skips points hidden from the beam, as `talis_check` does not); and the
    TaLIS rules that carry a margin, each within 1e-7 mm of `talis_check` on a mock-up
    (every row, since `_ellipse_distance` became exact next to the major axis, 98efc9a): the
    3ω clearance (`HardwareKeepOut` with `tolerance`, the 0.5° term inside the
    minimization), 3ω capture (`CaptureKeepIn`), incidence (`IncidenceRule`) and the 1ω
    clearance (`Omega1KeepOut`). Each has a `keepout_clearance` method, so each can be used
    as a penalty or as a constraint (item 36). *Remains:*
    - a loop that runs `clearance` and `talis_check` on the result and tightens the
      minimums until the review passes (item 21);
    - capture fractions per beam (today's are totals over the beams);
    - the 1ω clearance by an exact search (branch and bound now: ~3.5 ms per beam, three
      depositions' worth for 48 quads);
    - 1ω management, the diagnostics-to-1ω rule, the TAS stay-in rule and the LEH review
      tier have no quantity;
    - `ApertureKeepOut`'s clearance is a smooth minimum over the rim since 2026-11-19
      (`softness`, 1e-4 mm: at most 0.18 µm below the exact minimum on NIF quads; the
      largest slope change over 144 scans 0.002 instead of a kink of 0.21; "Defaults
      changed (2026-11-19)"). Left: the residual slope change where one rim interval
      holds two local minima of the distance.

    *Check:* each surrogate against `clearance` or `talis_check` on the worst case, as
    the tutorial does for the aperture keep-out (agreement to a few micrometers); a
    re-pointed design that passes `talis_check` without repair by hand.
36. **The constrained optimizer.** *State:* `optimize_pointing(...; constraints)` solves
    inequality `Constraint`s with an augmented Lagrangian around L-BFGS-B. The result
    reports each constraint against its limit, the stopping reason, a verdict on conflicting
    constraints, and the iterate of least violation ("Constrained re-pointing: an irradiance
    ceiling and mode gates"; "Mode gates in physical units"; "Inner-run options, a wall-loss
    scenario warning and laser delivery figures"; "Least violation, capped inner runs and
    phase 1's budget"). *Remains:*
    - **Convergence with hundreds of parameters.** An inner run can spend hundreds of
      evaluations on a small gain in the objective while limits remain violated. A cap that
      starts at 10 iterations and doubles per outer iteration saves 18–56% of the evaluations
      on three public cases, but it costs drive on the pointing tutorial ("Re-pointing
      tools: inner budget, smallest shift, and pulse-shape budget"). The default remains
      until a public mock-up with several phases and hundreds of parameters converges under
      this schedule or under `inner_evaluations` (user).
    - **Conflicting constraints.** `relaxation = true` costs one solve per constraint and can
      exceed the time limit.
    - **Sensitivity to a bound.** The reported value is unreliable for a design that is short
      of stationarity. A restart with the bound moved, through `from`, would estimate it
      directly.
    - **Gate tolerances** (user). A P2/P0 tolerance of 0.5% is the modelers' repeat
      uncertainty, and l = 1, 3, and 4 have no published number.
    - **Picket measures.** The published bubble scalings use the outer picket energy over a
      fixed area, and `PicketLinkedBubble` uses the energy-weighted fluence (user,
      2026-11-18), which reproduces the split-quad shot of Izumi et al., Phys. Plasmas 28,
      022706 (2021) ("The published picket fluence, the trough and the inner-beam corridor").
      Two choices remain: a ceiling on a picket measure or the time-dependent P2 swing as an
      objective (user), and the mean or peak of the corridor fluence as the proxy for the
      spikes of Izumi 2023. *Data:* a bubble trajectory at fixed energy with uneven quad
      powers.
    - **Engineering defaults** (user review). These are `feasibility = 1e-3`, `p = 64`,
      `outer = 30`, the stall rule (1% over 100 evaluations), and the constraint scales
      (1 mm in `clearance_floor`, and the limit or at least 1e-3 of the delivered power in
      `light_ceiling` and `light_floor`).

    *Check:* the public mock-up above meets its gates under the exact peak in one call.

## Coupling and new modes

18. **Briareus → CompactLES** (`reference/litreview/hydro_coupling.md`; "Capsule drive
    hand-over and CompactLES stage 0"). *State:* `CompactLESBriareusExt` is on CompactLES
    main; stage 0 runs in 1-D, r–z and 3-D, with the r–θ P2 history and r–z/3-D on refined
    levels; the N221204 drive gives 340 km/s and stagnation 10.2 ns (bang 9.53); the late
    lag is the rocket closure (CompactLES A22, branch `briareus-drive-2`, two commits
    unmerged; Weber et al. 2026 App. A shows omitting subsonic blowoff inertia $M_b$
    overpredicts velocity gain by 27–33% at fixed ablation constants, now modeled in
    `src/rocket.jl`). *Next:* a 1 µm 3-D shell (blocked by the tiled levels and the timestep);
    stage 1, gray flux-limited diffusion with a Marshak boundary, validated on Shestakov
    1998 and then Kritcher 2024 Table III; stage 2, multigroup with the M-band.
    `CapsuleDrive` carries a two-band drive (2026-12-07): `mband_flux`, `mband_modes`
    and `mband_ylm`, the flux above the M-band edge in the form of the gray drive (the
    thermal band is the difference), and `sphere_radius`, the radius of the observed
    sphere at each time, which follows the mesh of a `moving_hohlraum(...; capsule_shrink)`
    history. The CompactLES extension reads only the gray drive and `radius` so far.
19. **Polar direct drive** (`reference/litreview/polar_direct_drive.md`). *State:* stage 0
    (hard-sphere illumination, `mode_rms`, spherical pointing, the LMJ fixture), the corona
    operator (stage 1) with its absorbed power per steradian and radius (`shells`) and the
    Ba24 P_abl proxy, the Ba24 σ₁ comparison and optimization. *Remains:* the
    CompactLES snapshot example;
    OMEGA fixtures (`omega_ports` is an idealized icosahedron, not chamber coordinates or
    port IDs; OMEGA EP, LMJ beyond the fixture and Z are absent); stages 2–3 (a corona
    time series, direct-drive CBET; the corona is static, inverse bremsstrahlung only);
    open decisions 2, 10 and 13–15 in the review. The corona has no `Scenario` field (an
    objective captures the `CoronaOperator`, at the cost of the scenario's unused surface
    deposition per evaluation), and the proxies are not wired into `evaluate`.
20. **Photometric forward modeling of x-ray sources.** From a source's spectrum and
    history (a backlighter's He-α chain, the hohlraum's re-emission, `spectral.jl`)
    through cold opacities of filters, shields and the object to a detector's response,
    to aid design and the choice of diagnostics:
    - the best scintillator, and the best gate time for time-integrated detectors;
    - the expected signal on film and image plates;
    - the shielding a radiograph needs next to an igniting hohlraum.

    It builds on `backlighter_signal` and "Backlighter conversion efficiency and the
    photometric chain". *Data:* public cold opacities (Henke, NIST XCOM), detector
    responses (image plate, film, scintillators), the x-ray, neutron and γ backgrounds of
    igniting shots.
21. **Beam and pointing models.** Beams carry an elliptical super-Gaussian spot (and an
    optional halo) only: no tabulated far fields, polarization or SSD/bandwidth fields
    (SSD is a clearance smear); at most 16 f-cone directions (`UInt16` mask);
    `VisRadProfile` is measured at f/20.755 only; the off-focus `intensity` widens moments
    at a fixed order (used by clearance and keep-outs). `Beam.aperture` (`:round`,
    `:square`, `:quad`) sets the shape of the f-cone quadrature, and the NIF tables
    default to the geometric model (`:quad` quads, `:square` beams; notes, "Beam aperture
    shape in the f-cone model"). Open with it: the clearance, keep-out, and TaLIS
    envelopes are round for every aperture, and the corners of a quad array reach
    0.089 rad against the 0.063 rad of the f/7.9 cone; the 16 directions resolve a
    defocused quad within 5% only to 12 mm; and the window has no aperture control.
    `RayBypass` and `VolumeCBET` use the same f-cone sum on the crossing plane. The
    optimizer is a local L-BFGS-B method with penalties or an augmented Lagrangian, without
    multistart. The `uncertainty` keyword of the mode objectives adds pointing and power
    errors to linear order, and no other objective or constraint includes them;
    `placement_sweep` is 1-D translation only.

## Targets, CAD and the GUI

22. **Assemblies: phase E and leftovers** (`reference/assemblies-design.md`). Phases A–D
    and C2, the placement triad, piece roles and the package seams are built. *Remains:*
    - Phase E, the double backlighter with ARC: the starter, ARC beams as a facility beam
      set (public description only; mock-up timing), per-foil results if one active foil
      is not enough.
    - Profiles: windows on cones and across breaks, fillets on a profile; the tentless
      membranes; NIF presets re-aimed when a hohlraum part's profile is switched in
      place (the frustraum pointing applies on load, New target and Insert only).
    - Roles: several observed surfaces (decision 3, "later"; an observed capsule and a
      foil are reported together, and a CAD capsule keeps its place in the tree); roles on
      VisRad and CAD pieces (only hohlraum-part pieces have separate roles); an observed
      washer, cylinder, cone or flat CAD face; a map of a curved CAD foil along its arc
      (a cylinder primitive is unrolled, and a CAD face is projected along its mean
      normal); per-cavity albedo and energy series; a Dante field centered on a part from
      the GUI; VisRad primitive pieces have no frames.
    - Triad: several selected parts.
    - Tree: duplicate, expanded nodes saved.
    - Removing a part keeps the survivors' places when their remaining placement steps
      are relations; one left with relative steps (Offset, Rotate) keeps its placement
      fields and may move (`Controllers.remove_parts!`).
23. **GUI: workflow gaps** *(survey)*.
    - Modes stop at l = 4 in the tables, weights and retune.
    - Beams: spot shape, f-number, wavelength and port are saved but not editable; aims
      are Cartesian only; VisRad profiles and focal lengths only from an import; no OMEGA
      EP preset (choosing OMEGA EP empties the table for an import); applying SST or a
      beam summary needs a preset first.
    - Starters by facility (user review, 2026-11-13): File ▸ New target lists them under
      NIF and OMEGA and loads the facility's beams, but OMEGA has only the backlighter
      foil. *Data:* published dimensions for an OMEGA-scale hohlraum and capsule (none
      found in two searches; the research notes hold Nova's scale-1 cylinder only); a
      direct-drive starter waits for a direct-drive analysis in the window (item 19).
    - Quads as units (user review, 2026-11-13): a split quad keeps one row, one aim
      point (aim r and the tangential offset in the quad's port azimuth, `GroupPointing`'s
      `unit = :quad`: the rows, the 192-beam preset, the optimizer) and a per-quad power
      (the rows; a pulse table's cone and quad columns, `Controllers.PULSE_UNITS`; the
      retune's result), and a click on its beams selects it while its row is closed.
      Left: in the core, `with_pulses`,
      `cone_fraction_pulses` and the pulse tables are per beam (the N221204 benchmark
      fires 192 beams on them): the per-quad reading is the window's;
      a quad's four beams pointed apart ("split quads" in the pointing sense) have no
      quad-level display of their spread (the row shows the mean).
    - Time: no pulse editing; no Time node in the Analyses tree (its prepulse and
      threshold settings sit in Drive).
    - Views: *Save view as image* draws the main canvas and the measurement labels, but not
      the frame names; a beam within the pick distance wins over a nearer surface. The
      measure tool and the pointer coordinates pick the drawn facets (a point on an exact
      curved surface lies inside it by up to the facet sag), and they cannot pick a
      cutaway's cut faces, because the cut is applied when drawing. (Look from lists the NIF manipulator ports
      and searches every diagnostic port by name; OMEGA has no diagnostic-port table,
      since its TIM port assignments are not public.)
24. **GUI: Help, tooltips and layout** *(survey, and the user review of 2026-11-13; the
    rule: a tooltip is a one-line hint, an explanation belongs in Help, written as short
    structured entries (`BriareusGUI/frontend/src/help/topics.ts`), never page paragraphs)*.
    - Controls outside the survey's list still without tooltips: Target, Component,
      Frames and placement-step properties, the model tree's dialogs, Look from port.
26. **GUI responsiveness** *(survey)*. The measurements of 2026-11-03 used the Qt window,
    which the browser frontend replaced on 2026-12-08. *Remains:*
    - a repeat of the refresh, undo, and session-restore timings through the session server
      and the browser frontend;
    - a part undo, which rebuilds the target (CAD designs depend on the target cache), and
      a sweep, which rebuilds it at every step in a background job;
    - targets under 30k triangles, which build in the command instead of a background job
      (about 30 ms on the Qt window's thread).
27. **Backlighter geometry (optional).** The shield's mounting sector (the sheet runs past
    9.2 mm there); backlighter beams aimed off the foil center, or foils off the equator
    (both expressible with `backlighter_foil(los)` and `FramePointing`; neither explored).
    *Data:* a shot's real backlighter dimensions.
28. **Diagnostic windows.** The expanded foil's density (held at 1 g/cm³), a backing that
    absorbs and re-emits part of what the gold transmits, a computed gap-closure time
    (the one public datum: a gap between window and wall of at most 400 µm as built,
    expected to close to 200 µm, on a shot that matched its nominal prediction; Haines
    et al., Phys. Plasmas 33, 112712 (2026), which also gives the windows as "≈ 3 µm"
    of gold against the Letter's 2.5 µm), the capsule asymmetry of an open gap of given
    width as an uncertainty term, and
    the windows' l = 4, which neither quad powers nor pointing removed. Two questions
    have measurements:
    - The burnthrough time of a backed foil. The bare heat front (`HeatFront`, Hammer &
      Rosen) puts a 2.5 µm gold window backed by 35 µm of epoxy through at 4.8 ns on the
      ignition-scale pulse whose window-emergent flux Lester et al. (Phys. Rev. E 114,
      L023201 (2026)) measured leading at 7.5 ns (8 ns predicted): 2.7 ns early. The
      tamper holding the gold dense is the likely cause; no term models it. Calibrated to
      that edge, a fitted heat-front coefficient (×0.43) and a constant offset (+2.7 ns)
      put 2 µm of gold through 0.45 ns apart (6.6 and 7.05 ns), mid-peak either way.
      "Backed windows" (`examples/tamped_foil.jl`, `litreview/window_burnthrough.md`)
      accounts for the 2.7 ns with nothing fitted to that edge. The backing does not hold
      the gold back: a backed foil starts transmitting slightly earlier than a bare
      one in a 1-D model. With the corrected flux limiter (2026-12-22), the onset of that
      model precedes the half signal of Nova's bare foils by 0.02–0.11 ns, except for one
      foil at 0.01 ns late. The measured
      edge is the flux emerging through gold and backing, and the backing burns through
      1.7–2.6 ns (35 µm of epoxy, at the measured ablation rate of polyimide) or 2.6–3.4 ns
      (50 µm of Be) after the gold. The prediction for 2.5 µm of gold and 35 µm of epoxy is
      6.61 ns (6.33–7.08 over the uncertainty of the rate) on the N221204 drive and 7.03 ns
      (6.74–7.53) on the published drive of the windows' 1-D design calculations, which
      rise at 7.3 ns. The drive and the as-built epoxy thickness (0.35 ns per 10 µm) are
      therefore as important as the burn rate. For the hohlraum the
      loss through the window starts when the gold burns through, about 2 ns before the
      flux emerges, so both calibrations to the edge start the loss that much too late.
      No backing option was added (the albedo does not depend on the backing). The
      docstring now carries the caution for ignition-scale drives. `DiffusionTransmission`
      is the default transmitted fraction since 2026-12-22 (steady diffusion through
      a foil whose opacity falls as T^−1.5 across it; no fitted parameter; Lester's eq. 2
      at a constant opacity). It gives 0.17–0.175 for 2.5 µm, against the Letter's
      extracted 0.18 (not fitted) and 0.235 for the earlier constant default. On a public
      mock-up the peak loss of the windows is 7.0 TW instead of 10.4 TW, and their peak δ₂
      is 1.45% instead of 2.17%. An intact foil whose `before` is
      a `WallLossAlbedo` now follows the wall history of its element under
      `wall_history`, since an intact window has no reason to be brighter than the wall
      (user, 2026-11-19). Before burnthrough it equals the wall around it (the δ₂ of the
      windows there was up to 0.96% on a mock-up, now zero), the transition blends from
      the albedo of the history, and the stored energy that a burned-through foil
      re-emits is scaled as its albedo is (a choice left to the user). *Remains:* the
      onset under an ignition-scale drive (the 1-D foil starts transmitting later than the
      default law and transmits more later in the peak, so its energy over 4–9 ns is
      1.04–1.11 of the law's energy; the Nova-calibrated `width` is unchanged); what the backing
      absorbs against what leaves, in `drive_history`'s accounts. *Data:* emergence
      through the same gold with another backing (Be emerges 0.9–1.0 ns after epoxy),
      then another gold thickness; the Letter's window flux with its solid angle
      calibrated.
    - The burned-through windows' symmetry against Lester et al.'s eq. 3 estimate of a −0.9%
      drive P2 for 2.5 µm of gold. Reconciled
      ("Backed windows"): eq. 3 is the magnitude of the axial P2 of the windows' flux deficit;
      about the hohlraum axis the drive's P2 is positive, and a public mock-up of that
      scale gives √5 c₂₀/c₀₀ of +0.92 to +1.04% for wall albedos of 0.80–0.88 against
      the 0.9%, with a closed form on a sphere held in `test/windows.jl` (c₂₀ to 1%).
      The m = ±2 part carries three quarters of the l = 2 power. *Remains:* the
      smoothing factor of a cylinder in eq. 3's form (a sphere's overstates it by 13%);
      the windows' l = 4. *Data:* their N250622
      against N230729 (core P2 −1% against 9% prolate; M2/M0 12% along the window
      axis) as a check, not a fit target.
    - Laser light on a window (2026-12-07). `BurnthroughAlbedo` kept the conversion of
      intact gold on a laser-lit window after burnthrough. A literature pass found the
      3ω light absorbed in the gold corona even once burned through (an
      inverse-bremsstrahlung optical depth of 40–80 for 2 µm spread over 1 mm), and the
      loss in the inward half of the conversion layer's emission, which the foil now
      transmits: `η = η_Au [1 − s f α_b/(1 + α_b)]` (Mishra & Ghosh, Phys. Plasmas (2022),
      doi:10.1063/5.0091996, eq. 2), 9–13% of the window's conversion. `conversion_leak`
      applies it and books the leak as transmitted; `laser_front` (0–1) adds that inward
      half to the heat front's drive (thin gold lit at 0.35 µm burns through by the
      radiation wave of its conversion layer: Davis et al., doi:10.1063/1.5036934). Both are off by default.
      A form `(1 − s f) η_Au` overstates the loss about twofold (all the converted x-rays,
      not the inward half), and a conversion falling to zero has no support in-pulse.
      *Remains:* the foil's transmission of the conversion layer's harder spectrum (the
      leak takes the hohlraum flux's `f`, which errs low); the foot-time share of the
      laser in the heat front. *Data:* a 2-D foil run with and without laser on the
      window, reporting the laser absorbed per material and the burnthrough time; the
      thickness scans of Goldstone et al., Phys. Rev. Lett. 59, 56 (1987).
29. **CAD.**
    - A transmitting thin-film option for CAD tents and LEH windows, so the cavity can
      include the tent region.
    - Remeshed CAD: receivers through an element's outline; an adaptive `angle` for thin
      rods and fillets; closing cracks where two faces tessellate one edge differently.
    - Fits: rims on the outer half of a torus stay second order; one surface shared
      across parts; a quadrature at a cone apex; TaLIS curvature kinds for cones and tori;
      free-form faces stay facets; the cover and rms constants are tuned on NIF parts
      only.
    - View factors: mid-tier flat pairs by the double contour; circular plane families for
      the NIF halves; `_earclip`'s fallback on pinched outlines ("Near flat pairs by the
      double contour").
    - Cost: laser deposition on sliver CAD in `any_hit` (~5 s per beam on the 157k-element
      NIF CAD target); `fit_surfaces` on a variable-radius fillet is quadratic (16–50k
      facets: 16–107 s) and takes 1278 s on the 133k-facet mount.
    - Input: STL, and STEP with exact surfaces through `read_step` when Gmsh is loaded
      ("STEP import"). The application does not open STEP files, because it cannot load
      Gmsh on demand. OBJ and PLY have no reader.
    - Fitted apertures ("Fitted apertures on CAD cavities"). `fit_apertures` finds
      openings only along rims of the selected surfaces. When a selection continues past
      an entrance hole onto outer faces, the cut therefore closes the larger pocket beyond
      the hole. Candidates along sharp convex edges would also find the bore's end. Rim
      chains that do not close, such as the fragmented waist slot along a NIF capsule
      tent, receive no aperture.
30. **GUI on CAD.** The drive fits apertures to an open CAD cavity, but on a NIF workspace
    the fitted apertures still leave 2.9% of the rays leaking, above the 1% limit
    (`CAVITY_MAX_LEAK`, "Fitted apertures on CAD cavities"). Hardware elements that face
    the backs of their part give 1.3%, and the waist slot's open rim chains give 1.0%.
    Closing those chains, and leaving such hardware out of the selection, would let the
    drive balance that cavity. Partial curved fits of CAD parts (wait for a workspace
    that benefits);
    the first import's commit tick (1.5 s) and first field coloring and selection (0.2 s
    each); the CAD capsule's remesh (1.0–2.0 s, now clustering); a "fit the hohlraum
    template to CAD parts" action, which would give a CAD hohlraum piece roles (a CAD wall
    part already reports the Tr of the cavity it bounds). Confirm in the window that the foil
    objective moves with one shared `FramePointing` (frames phase 1 should have fixed the
    stuck case), then drop it. *Split CAD parts* (2026-12-14): the VisRad comparison
    matches objects by name, so it skips the pieces of a split VisRad object; splitting a
    part that is in the checks only puts its pieces in the drive (the split action skips
    such parts); a piece of an object whose name is not an identifier, such as one that
    starts with digits, is named `piece_<name>_<k>`. A CAD cavity's walls are the faces
    that see the wall part's center, so wall area hidden from that point, such as a pocket
    behind a shield, is left out of the cavity's mean flux. The import traces the firing
    beams into the cavity around TCC and uses the whole target when none reaches it, as
    for a sealed package at TCC beside a halfraum. A workspace whose beams the user powers
    after the import keeps the cavity, and the drive notes then name it as a cavity
    without flux.
31. **GUI requests.** Clipping volumes; an x-ray image that follows the camera; adaptive
    refinement of the radiation mesh where deposition varies fastest. *An imager along
    the view* (user review, 2026-11-13): Compute ▸ X-ray image along the view as a
    recordable diagnostic of the Diagnostics tab, so that a drive history records it per
    step and the export writes it. It needs a diagnostic kind without an optic or a
    detector response (a line of sight, a field and a sampling: the unfiltered radiance
    image), a definition made from the camera and saved with the session (the tab
    already keeps session definitions), and its place among the x-ray imagers; the
    image view's current image is exported meanwhile (`image.csv`).
32. **Scale.** Segments between the capsule's balls (~21M rays left in the 11.4k bored
    cavity's `:sampled` build, ≲ 7% of it); GPU mat-vecs (≲ 25% end to end; not worth
    CUDA.jl yet) ("H-matrix visibility certificates", "Prism certificates for the waist
    gap"); a cheaper predictor for ACA give-ups (~20% of assembly) and near-field
    quadrature reuse; `storage = Float64` densifies an `HMatrix` without warning;
    `Keyframes` build a deposition operator at every time. *Solver by right-hand sides*
    (2026-12-13): below `LARGE_MODEL[]` a hierarchical model factors for every solve, but
    unpreconditioned GMRES is faster for one right-hand side at every size measured (at
    5k elements a solve takes 0.05 s against 0.44 s, and a 6-step history 0.43 s against
    1.43 s), and LU is faster only for many (the full flux response, 0.2 s against 11 s).
    `solve` and `drive_history` could iterate while `flux_response` factors. *A grazing
    pair*: one capsule–wall pair of the 15.3k hohlraum is hidden in the dense matrix and
    visible in the `HMatrix` at every `tol` (entry 1e-5, 9e-6 of that element's flux),
    against the claim that certificates decide as the ray does ("Storage and solver as
    separate choices").
33. **Code health** *(survey; cleanup of 2026-11-25)*. GUI radiography is untested (it
    records nothing yet). `TabulatedCurve` interpolates as v₁ + w (v₂ − v₁), not through
    `_interp`: switching changes its values at the last bit, so it waits for a change that
    remeasures the Dante responses. Left open by the cleanup of 2026-11-25:
    - **Include order.** On 2026-11-25, 31 pairs of files referred forward, counted by
      name over `src/`. They are functions only, except
      `DanteResponse` and `PlacementReport`. What remains is mutual by design: the
      constraints and the keep-outs, the optimizer and the constrained solver, the
      workspace and JSON readers of VisRad, `dante.jl` and `dante_response.jl`,
      `frames.jl` and `placement.jl`. Removing those means merging or re-cutting files.
    - **Export surface** (owner's decision). `Briareus` exports 601 names (2026-12-23,
      after the removals of 2026-12-22), against 520 when this item was written. New
      reduced-order model families follow a shared
      3-part convention (calibration struct with `source` and `remake`, Symbol presets on
      constructors to avoid extra exported preset functions, and results subtyping existing
      interfaces such as `RadiusSchedule`). Submodules for the VisRad names, the
      diagnostic names, and standalone implosion scalings (mirroring `Briareus.Benchmarks`)
      would keep interface types at root while trimming the export list during a full API
      triage.
    - **Declined, with the reasons** (2026-11-25; the items of the cleanup plan that are
      closed without the change).
      - *A type parameter for `Scenario.lpi`.* The plan wanted `Scenario{P,M,L}` so that
        the reference-model check of a constraint could be inferred. `_ReferenceModel{L}`
        gives the check the type on the constraint side, and it passes JET `report_opt`
        with `lpi::Any`. A parameter on the scenario would compile the optimizer and the
        gradient drivers once per model type, and every `remake(s; lpi)` and every CBET
        schedule given as a closure is a new type. "Compile latency (2026-10-25)"
        measured that cost on the history march, 52 s of inference in the suite.
      - *Type parameters for `Scenario.model` and `Evaluation.scenario`.* The fields
        that an objective takes through `ev.scenario` (the target, the contracted
        responses) are concretely typed, so they are inferred through the abstract
        field. JET `report_opt` finds no dispatch in `asymmetry_objective` on Float64 or
        duals, and one call of `symmetry_objective` on a cached evaluation takes 0.17 µs
        and 112 bytes. The model is used only when the full flux is built, once per
        scenario. The parameters would compile every objective once per scenario type
        for no measurable gain.
      - *The exact ellipse distance in `ApertureKeepOut` and `SphereKeepOut`.* Measured:
        the first-order distance never overstates a clearance and falls short by at
        most 6 µm for clearances up to 0.2 mm and 29 µm up to 0.5 mm ("The ellipse
        distance of the keep-outs (2026-11-25)").
      - *Merging the line parser of the VisRad readers into `read_csv`.* `read_csv`
        scans the whole file by character, since a quoted field may hold line breaks,
        takes the first line that is not a comment as the header and keeps quoted text
        as written. The VisRad readers work by line, find the header after a preamble
        of free text, strip quoted fields and accept columns separated by blanks in the
        result tables. One function for both would hold two parsers. The digitized
        tables of data/ do share one loader (`_data_table`).
