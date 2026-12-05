# Published data and benchmark fixtures

The submodule `Briareus.Benchmarks` contains the digitized figures and tables from the
papers that the models are fitted to or checked against. It also contains the fitted
CBET models for those shots and the mock-up pointing that the examples use. `Briareus`
does not export these names, so load them with `using Briareus.Benchmarks`. The data
files are in `data/*.csv`, each with its sources in the header, and every function cites
its paper.

```@autodocs
Modules = [Briareus.Benchmarks]
Pages = ["src/benchmarks.jl"]
Private = false
```
