#!/usr/bin/env bash
# Smoke test of a built `briareus` (build.jl) as a user without Julia would run it: the
# launcher alone, with no Julia on PATH and an empty depot. It checks that the package's
# data files load from the application (data_check.jl), writes a starter design
# with `briareus run`, runs the headless commands on it and checks their files, and
# prints the wall time of each command.
#
#     dev/release/smoke.sh build/Briareus [work dir]
set -euo pipefail
app="$(cd "$1" && pwd)"
work="${2:-$(mktemp -d)}"
mkdir -p "$work"
exe="$app/bin/briareus"
[ -x "$exe" ] || exe="$app/bin/briareus.exe"
here="$(cd "$(dirname "$0")" && pwd)"
export JULIA_DEPOT_PATH="$work/depot"
export PATH="$app/bin:/usr/bin:/bin"
timed() { local t0=$SECONDS s=0; "$@" || s=$?; echo "  $(( SECONDS - t0 )) s: ${*:2}"; return $s; }
timed "$exe" --help > /dev/null
timed "$exe" run "$here/data_check.jl"
timed "$exe" run "$here/fixture.jl" "$work/design.briar"
timed "$exe" talis "$work/design.briar" --out "$work/talis.csv" || [ $? -eq 2 ]
timed "$exe" review-1w "$work/design.briar" --out "$work/review"
timed "$exe" roe "$work/design.briar" --out "$work/roe"
# the session server that the desktop application starts: its ready line, then a stop at
# the end of its input
timed "$exe" serve "$work/design.briar" --exit-on-eof < /dev/null > "$work/serve.txt"
grep -q '"briareus":"serve"' "$work/serve.txt" || { echo "no ready line from briareus serve"; exit 1; }
for f in design.briar talis.csv review/review-1w.html roe/roe.html roe/ports.svg; do
    [ -s "$work/$f" ] || { echo "missing: $f"; exit 1; }
done
[ -s "$app/share/briareus/page/index.html" ] || { echo "missing: the window page"; exit 1; }
echo "smoke test passed in $work"
