# Implosion metrics

Reduced models connect drive asymmetry to implosion observables. They express mode 1
as a hot-spot velocity and provide the yield factors of the piston model, P2 swing
metrics, and beam-error budgets in velocity. Each docstring cites the published fit
behind its model and identifies the sensitivities that are engineering defaults.

```@autodocs
Modules = [Briareus]
Pages = ["src/implosion.jl"]
Private = false
```

## Capsule drive for a hydrodynamics code

`capsule_drive` converts a `drive_history` into the drive that a capsule-only
hydrodynamics run takes, following LLNL's two-step method. Clark et al. (Phys. Plasmas
26, 050601 (2019)) describe the two-step method and its capsule-only runs. The drive
contains Tr(t), the capsule-averaged incident flux, and the Legendre ratios aₗ/a₀
(P2 > 0 pole-hot) on a uniform grid with a spacing of at most 50 ps. It also records the
radius at which the flux was evaluated and the sources of the drive. CompactLES takes
the drive in memory through its `CompactLESBriareusExt` extension
(`radiation_drive(drive)`), which loads when both packages are loaded.

```@autodocs
Modules = [Briareus]
Pages = ["src/capsule_drive.jl"]
Private = false
```
