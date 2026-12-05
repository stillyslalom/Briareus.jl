# Implosion metrics

Reduced models connect drive asymmetry to implosion observables: mode 1 as a hot-spot
velocity, the yield factors of the piston model, P2 swing metrics, and beam-error budgets
in velocity. Each docstring cites the published fit behind its model and identifies which
sensitivities are engineering defaults.

```@autodocs
Modules = [Briareus]
Pages = ["src/implosion.jl"]
Private = false
```

## Capsule drive for a hydrodynamics code

`capsule_drive` turns a `drive_history` into the drive a capsule-only hydrodynamics
run takes (LLNL's two-step method): Tr(t), the capsule-averaged incident flux,
Legendre ratios aₗ/a₀ (P2 > 0 pole-hot) on a uniform ≤ 50 ps grid, the radius the flux
was evaluated on, and its sources. CompactLES takes it in memory through its
`CompactLESBriareusExt` extension (`radiation_drive(drive)`, loaded when both packages
are). Clark et al. (Phys. Plasmas 26, 050601 (2019)) describe the two-step method and
its capsule-only runs.

```@autodocs
Modules = [Briareus]
Pages = ["src/capsule_drive.jl"]
Private = false
```
