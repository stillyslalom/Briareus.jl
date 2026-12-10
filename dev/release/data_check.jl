# The data-file check of the smoke test (smoke.sh), run by the built `briareus run`. The
# application reads data/ from share/briareus/data beside its launcher, so the files load
# on a machine without the build checkout. The check reads one file of each kind there:
# the NIF beam table, one digitized table, one Henke table, the Dante responses, and
# built-in diagnostic definitions.
dir = Briareus._datadir()
app = normpath(Sys.BINDIR, "..")
startswith(dir, app) || error("the data folder $dir is outside the application $app")
length(nif_beams()) == 192 || error("the NIF beam table has $(length(nif_beams())) beams")
isempty(Briareus.kshell_ce_data()[1]) && error("the K-shell table is empty")
isempty(Briareus._henke(:Au)[1]) && error("the Henke table of gold is empty")
isempty(Briareus._rubery_dante()) && error("the Dante responses are empty")
any(endswith(".toml"), readdir(Briareus._builtin_diagnostics())) || error("no built-in diagnostics")
println("data files read from ", dir)
