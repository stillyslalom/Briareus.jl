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

## Rocket implosion model

`rocket_implosion` integrates the spherical blowoff-inertia rocket model of C. R. Weber
et al. (arXiv:2612.00400 (2026), Appendix A) from a capsule radiation temperature history.
Including the subsonic blowoff mass between the ablation front and the sonic surface
accounts for the thrust shared with the accelerating blowoff plasma and avoids the 27–33%
velocity-gain overprediction of naive rocket models across hydrodynamic scales. The
returned `RocketRadius` subtypes [`RadiusSchedule`](@ref), so a single trajectory supplies
both implosion observables (peak shell velocity, mass logarithm, and remaining ablator
fraction) and the capsule radius schedule for [`CapsuleAlbedo`](@ref) or
[`moving_hohlraum`](@ref).

[`displacement_kernel`](@ref) linearizes the same model. It converts the history of a flux mode
to the mode of the shell radius in µm, without a fit to a measured shape. The kernel includes the
lateral motion of the shell elements, which the ablation pressure causes on a perturbed surface.
For three NIF gas-filled diamond capsules with initial radii of 0.9 to 1.07 mm, a constant flux
``P_2`` of 1% of ``P_0`` corresponds to a shell ``P_2`` of about −10 µm per mm of initial radius.
The result applies to the shell in flight, and the hot-spot ``P_2`` can differ from it by more
than 10 µm because stagnation changes the shape.

```@autodocs
Modules = [Briareus]
Pages = ["src/rocket.jl"]
Private = false
```
