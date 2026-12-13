# Release builds

The files in this folder build the Briareus desktop installers and the relocatable
`briareus` backend. The backend is a PackageCompiler application: one system image that
contains Briareus, controllers, headless commands, and session server, plus the Julia
runtime, all artifacts, and a launcher `bin/briareus` (`bin/briareus.exe` on Windows)
that needs no Julia installation. `build.jl` also copies the built window page to
`share/briareus/page`, so a bare `briareus` from the folder serves the window in a browser.
It copies the package's `data/` folder to `share/briareus/data`, because a path that the
package builds from its source folder would name the build machine inside the
application.
The installers wrap the backend and the Tauri window (`BriareusGUI/frontend/src-tauri/`),
which starts the bundled `briareus serve` and shows the page.

```bash
cd BriareusGUI/frontend && npm ci && npm run build && cd ../..   # the window page
julia --project=dev/release -e 'using Pkg; Pkg.instantiate()'
julia --project=dev/release dev/release/build.jl build/Briareus  # the backend
dev/release/smoke.sh build/Briareus                              # the launcher, with no Julia on PATH
cd BriareusGUI/frontend && npm run installer -- --bundles nsis   # Windows; app,dmg on macOS
```

`build.jl` develops the core package of this checkout into the GUI environment and
restores `BriareusGUI/Project.toml` afterward, since that step writes a `[sources]` entry
that CI rejects. A build that stops before it finishes leaves the entry in place, so
remove it by hand. That step skips precompilation, since PackageCompiler precompiles
every package again with the system image flags. `precompile.jl` runs every headless
command on a starter design and a session server with one client, so a first call
compiles nothing. `smoke.sh` first runs `data_check.jl`, which reads each kind of data
file and fails if the data folder lies outside the application. It then writes a design
with `briareus run fixture.jl` and runs `talis`, `review-1w`, `roe`, and `serve` on it.
Finally it checks their files and the page, and it prints the time of each command.

`npm run installer` runs `tauri build` with `src-tauri/tauri.bundle.conf.json`, which
turns bundling on and copies `build/Briareus` into the application's resources as
`backend/`. The Tauri shell starts `backend/bin/briareus serve` when that file exists.
The environment variable `BRIAREUS_SERVE` names a different `briareus` executable, and
without either the shell runs `julia` on the checkout's BriareusGUI package. The built
executable reads its thread count only from `JULIA_NUM_THREADS`. When that variable is
unset or empty, the shell sets it for the server to the number of physical performance
cores (8 on a Core i9-12900K, which has 24 CPU threads). On Windows,
the NSIS installer installs for the current user and needs no administrator rights.

`.github/workflows/Release.yml` runs these steps on Windows x64, macOS arm64, and Linux
x64 for a tag `BriareusGUI-v*` or on a manual dispatch. It keeps the per-platform backend
archives, Windows setup program, and macOS disk image as workflow artifacts for 30 days.
For a tag, a last job attaches the same files to the GitHub release of the tag, which
TagBot creates together with the tag, and adds a link to them to the notes of the core
release `v<version>`, the one that GitHub shows as the latest. A manual dispatch keeps
only the workflow artifacts. Linux has no installer. Its archive contains the backend,
whose bare `briareus` serves the window in a browser.

The `CI` workflow runs on a root tag `v*` too, but only its documentation job, which
deploys the versioned documentation. The push of the tagged commit to `main` has already
run the tests.

## The page for registered releases

A bare `briareus` from the Pkg app (`Pkg.Apps.add`) loads the window page from the
`briareus_page` artifact of BriareusGUI. Bind the artifact before registering a release:

```bash
cd BriareusGUI/frontend && npm ci && npm run build && cd ../..
julia dev/release/bind_page.jl              # writes BriareusGUI/Artifacts.toml
gh release create BriareusGUI-page-v<version> build/briareus-page.tar.gz --title "BriareusGUI page v<version>" --notes "The window page of BriareusGUI v<version>."
```

`bind_page.jl` prints the exact `gh` command. Commit `Artifacts.toml` with the version
bump, and publish the tarball before the registration, because Pkg downloads the artifact
when it installs the package. The packed page is about 1 MB.

## Steps left to the maintainers

- **Signing secrets.** Windows Authenticode signing of the launcher and the setup program
  runs when the repository secrets `WINDOWS_CERTIFICATE` (a .pfx, base64) and
  `WINDOWS_CERTIFICATE_PASSWORD` are set. On macOS, `sign_macos.sh` signs every library
  and executable in the backend when `MACOS_CERTIFICATE` (a .p12, base64),
  `MACOS_CERTIFICATE_PASSWORD`, and `MACOS_IDENTITY` are set. The Tauri bundler then signs
  Briareus.app with the same identity and notarizes it with `APPLE_ID`, `APPLE_TEAM_ID`,
  and `APPLE_APP_PASSWORD`. This macOS path has not run yet. Without the secrets, the
  installers are unsigned, and SmartScreen and Gatekeeper warn on first launch.

## What was measured

These backend builds ran on Windows 11 x64 with a Core i9-12900K and 32 GB of memory,
on Julia 1.13.3 with PackageCompiler 2.4.5 and `-g0`. They predate the copy of the page
into `share/briareus/page`, which adds about 3 MB. The peak memory is the largest working
set of the compiling process, sampled every 2 s.

| CPU targets | `JULIA_IMAGE_THREADS` | Build time | Peak memory | Application | System image |
|---|---|---|---|---|---|
| `native` | default | 6.5 min | 8.5 GB | 943 MB | 570 MB |
| default | default | 10.2 min | 13.2 GB | 1,018 MB | 648 MB |
| default | 1, as in Release.yml | 16.0 min | 13.0 GB | 1,018 MB | 648 MB |

The build with the release settings is the third row, and its folder compresses to a
270 MB `.tar.gz` archive. The default CPU targets compile the code for several x86
generations, which adds 4.7 GB to the peak of the native build. One image thread lowers
the peak by only 0.2 GB and adds six minutes. The system image is compiled without debug
information (`-g0`), because debug information adds several gigabytes to the peak.

`smoke.sh` passes on each build, with one to two seconds per command, and `briareus
--help` returns in 0.5 s. `serve_check.jl` measures the session server from inside the
built application:

```bash
build/Briareus/bin/briareus run dev/release/serve_check.jl build/Briareus/bin/briareus
```

`briareus serve` prints its ready line 0.75 to 0.85 s after the process starts, and a
client that connects then receives the state message immediately. For a disk meshed
into 157,000 triangles, a request for the body layer returns 12.7 MB of positions,
normals, and component ids in 13 to 22 ms. A request for the coloring layer returns
2.5 MB in 2 to 3 ms. Both figures include the HTTP client in the same process.

Two workflow runs on December 9, 2026 built every platform with the release settings.
Each backend passed `smoke.sh`, including the data check, with at most 6 s per command.
The build times below span both runs.

| Runner | Backend build | Archive | Installer |
|---|---|---|---|
| Windows x64 | 30 to 53 min | 251 MB `.zip` | 163 MB NSIS setup program |
| Linux x64 | 31 to 42 min | 246 MB `.tar.gz` | none |
| macOS arm64 (macos-15) | 20 to 26 min | about 165 MB `.tar.gz` | 221 MB disk image (817 MB app) |

The Windows setup program falls within the 150 to 200 MB target, and the macOS disk image
exceeds it by 21 MB. The cold launch of an installed window has not been measured. On
arm64, PackageCompiler compiles for the single CPU target `generic`, and the 7 GB macOS
runner completes the compile. Without a certificate, the Tauri bundler signs Briareus.app
ad hoc (identity `-`), so Gatekeeper warns on first launch.

On the Windows runner, the compiler system image takes 19 minutes, and the final system
image takes 27 minutes. The package precompile takes 4 minutes, and the precompile run
takes 3 minutes. The develop step takes 1 minute, since it skips the precompile that
PackageCompiler repeats with the system image flags.
