# Tools index

One line per tool: path — what it does (device/Docker/network needs) — skill / doc.
"device" = talks to a handheld over SSH (`TARGET_HOST`, default `odin3`; `TARGET_LOCAL=1`
tests the harness locally). Outputs go under `artifacts/` unless noted.

## `tools/device/`

| Tool | Does | Needs |
| --- | --- | --- |
| `target/target.sh` | Generic SSH harness: `check`, `facts`, `provision-java`, `push`, `pull`, `script`, `exec`, `shell`, `logs` | device |
| `backup/odin3-backup.sh`, `backup/odin3_backup.py` | Back up / restore a device's non-Steam state to the SD card (`backup`, `status --verify`, `restore`, `uninstall`, `groups`) | device, sudo on device |
| `armada-btrfs.sh` | Make the SD card a btrfs zstd:3 Steam library + install the generic `/etc` automount | device, **formats** non-btrfs cards |
| `xfocus.py`, `xgrab.py`, `xinput.py`, `xshot.py` | Raise/activate windows, grab pointer/keyboard, inject input, screenshot (X11 over SSH) | device, X server |
| `core-dump-map.py`, `core-notes-analysis.py` | Map core-dump addresses to modules/build-ids and read programme headers | local files |
| `redact-fex-capture.py` | Scrub Steam IDs / persona names / home paths from a FEX capture before sharing | local files |
| `run-under-pty.py` | Run a command under a pty and log it (for interactive tools) | local |

## `tools/build/`

All build scripts run in a podman/docker container **on the device** against a
persistent `$HOME` tree, except `armor-build.sh` which is a devcontainer cross-build.
See the `target-container-build` and `armor-translator` skills.

| Tool | Does | Needs |
| --- | --- | --- |
| `armor-build.sh` | Cross-build Armor (`armor-linux`, `libwow64armor.dll`, `libarm64ecarmor.dll`) from `projects/armor` → `artifacts/armor-build/<sha>/` | rustup 1.99.1 + targets + clang/llvm (devcontainer image) |
| `armada-proton-build.sh` | Build Armada Proton in Valve's arm64 SDK image on the device (persistent tree) | device, podman, network |
| `fex-rebuild.sh` | Rebuild only FEX inside the armada-proton tree (~minutes) | device, podman |
| `fex-trace-instrument.py` | Instrument FEX source with `FEX_TRACE_SMC` logging | local source tree |
| `wine-patch-build.sh`, `wine-rebuild.sh` | Apply the `NtCurrentTeb()` segv-guard patch and rebuild ntdll | device, podman |
| `wine-segv-teb-guard.py` | Patch wine `ntdll.so` segv handler (diagnostic; see `docs/bug-reports/wine-arm64-segv-handler-no-teb.md`) | local source tree |
| `mesa-main-build.sh`, `mesa-sym-build.sh`, `mesa-fix-build.sh` | Build Mesa (main / symbolised / fixed `libgallium`) on the device | device, podman |
| `mesa-hash-guard.py`, `mesa-fix-*.py`, `mesa-instrument-*.py`, `mesa-stack-symbolise.py`, `mesa-exp-flush-ref.py` | Patchers/instrumentation for the freedreno submit UAF investigation (`docs/bug-reports/mesa-freedreno-submit-bo-table-uaf.md`) | local source tree |

## `tools/capture/` — `perf_capture` skill

| Tool | Does | Needs |
| --- | --- | --- |
| `perf_capture.py` | Start/status/snapshot/stop a generic Steam-game performance capture on the device: 1 Hz samples (game GPU ms/s, CPU, RSS, FPS, DPU), context/debugfs dumps, logs, `report.md` + `summary.json` under `artifacts/perf-capture/<session>/` | device (rootless read of debugfs via `sudo -n` where available) |
| `perf_capture_remote.py` | Device-side helper (copied to the target by `perf_capture.py`; stdlib only) | — |

## `tools/bench/` — `benchmarking` skill

| Tool | Does | Needs |
| --- | --- | --- |
| `factorio_bench.py` | Factorio 2.1.28 headless `--benchmark` on the factoriobench map comparing FEX / Armor `proven\|game` / Machlator / native; UPS, cycles, RSS; checksum-gated, AB/BA blocks | device (runs on the handheld) |

## `tools/investigations/eden/`

Crash-capture scripts from the Eden Crafters / FEX investigation
(`docs/plans/eden-fex-crash.md`): `eden-stock-launch.sh`, `eden-sym-launch.sh`,
`eden-crash-capture.sh`, `eden-core-gdb.sh`, `eden-gdb-attach.sh`,
`eden-ctx-run.sh`, `eden-exp-run.sh`, `eden-apitrace-launch.sh`,
`eden-apitrace-collect.sh`. Device-side, evidence preserved.

## `tools/scratch/`

One-off investigation scripts kept as evidence (Eden, Machlator/NMS, Valheim,
Gamescope/MangoHud staging). `tools/scratch/README.md` indexes every script.
Not part of `just test`; paths inside are device/historical.

## `tools/probes/`

Small probe experiments and recon tools (moved from nativizer's `probes/`).

| Tool | Does | Needs |
| --- | --- | --- |
| `inspect-steam-game.sh` | Read-only recon of a Steam game install: depot type, JRE, jars, LWJGL/steamworks4j natives, launch command, optional hashes/JNI symbols (`APPID=… [--hashes] [--symbols]`) | local Steam install |
| `fex-cpu-probe/` | Differential CPU/JIT conformance probe: runs one `.class` in the guest x86-64 JVM (through Proton/FEX) and in a native JVM and compares 13 checksummed sections (`CpuProbe`), plus `SteamProbe` (headless JNI/IO/threads probe), `ExitDumpAgent`, and the Eden crash-capture scripts; see its `README.md` and `docs/plans/eden-fex-crash.md` | JDK 17 container (build), device |
| `NetworkingProbe.java` | Exercises the FAIR-only Steamworks JNI entry points (SteamNetworkingMessages, utils debug hook, apps callback) against a real Steam client | JDK 17, FAIR jar, Steam |
| `SteamInitProbe.java` | Reports what `SteamAPI.init()` does in a Necesse-shaped depot layout (failure path, `initEx`, restart behaviour) | JDK 17, depot jars, Steam |

## `workstreams/machlator/tools/` — `mac-on-arm-linux` skill

| Tool | Does | Needs |
| --- | --- | --- |
| `build-machlator.sh` | Build unstripped Machlator (`projects/machlator` + `workstreams/machlator/patches/`) in upstream's cross image; `--install` copies to `machlator-dev` on `MAC_HOST` | Docker/Podman (opt-in), device for `--install` |
| `build-vela-fsr4.sh` | Build Vela's `libvela_fsr4.so` (FSR 4 provider) from the pinned Vela commit; `--install` stages it on the device | Docker/Podman, network |
| `nms.sh` | Workstation wrapper for No Man's Sky triage: run/collect/symbolize/steam | device |
| `run-nms.sh`, `run-pz.sh` | On-device launchers for NMS / Project Zomboid under Machlator | device |
| `symbolize.py` | Symbolize `No Man's Sky+0x…` and `machlator+0x…` frames | local files |

## `workstreams/banananative/tools/` — BananaNative bare build

| Tool | Does | Needs |
| --- | --- | --- |
| `banana-bare.sh` | Workstation driver for the bare (no AppImage) BananaNative host on the device: `sync`, `build`, `status`, `logs`, `selftest`, `games`, `prepare`, `run`, `install` | device (ssh), `projects/banananative` + `banananative-appimage` clones |
| `banana-sync.sh` | Device-side: `~/banana/src` at upstream `android` + the AppImage build's `patches/` + the clone's own diff (keeps `linux/build`) | device, git, network |
| `banana-build-run.sh` | Device-side, under `systemd-run --user`: builds the container image if missing, then runs `banana-build.sh` in it | device, podman |
| `banana-build.sh` | In the container: shader-chain headers/translator, SDL3, FFmpeg, `nxhost` (catalog), then the AppDir of `linux/appimage/build-appimage.sh` (no appimagetool) | `container/Containerfile` image, network first time |
| `banana-dev.sh` | Device-side: run the staged `AppDir/AppRun` bare with the KDE session's `WAYLAND_DISPLAY`/`DISPLAY`/dbus env | device, KDE session |
| `container/Containerfile` | Ubuntu 24.04 aarch64 image: clang/cmake/ninja/glslc/spirv-tools, SDL3/FFmpeg build deps, rsvg-convert, fontTools, .NET 10 SDK (pinned) | podman on device |

## `workstreams/asterwake/tools/` — Asterwake bare build

| Tool | Does | Needs |
| --- | --- | --- |
| `asterwake-bare.sh` | Workstation driver for the bare (no AppImage) Asterwake host on the device: `sync`, `build`, `status`, `logs`, `selftest`, `games`, `list`, `prepare [--detach]`, `xlate-lib`, `run`, `install` | device (ssh), `projects/asterwake` clone |
| `asterwake-sync.sh` | Device-side: `~/asterwake/src` at upstream `main` + the clone's own diff (keeps `linux/build`) | device, git, network |
| `asterwake-build-run.sh` | Device-side, under `systemd-run --user`: builds the container image if missing, then runs `asterwake-build.sh` in it | device, podman |
| `asterwake-build.sh` | In the container: shader-chain lock/headers, SDL3, one `nxhost_<ID>` per game, then the AppDir of `linux/appimage/build-appimage.sh` (no appimagetool) | `container/Containerfile` image, network first time |
| `asterwake-pack.sh` | Device-side: prepare a pack with `linux/tools/linux-pack.sh` in the container (the device's Python 3.15 has no lz4 wheel); the game file's folder is mounted at `/games` | device, podman, a `.nup` |
| `asterwake-pack-run.sh` | In the container: packer setup, a pinned Python 3.14.11 venv (worker interpreters, `compression.zstd`), `SPIRV_VAL` to the staged SPIRV-Tools library, then the pack | network first time |
| `asterwake-lib.sh`, `asterwake-lib-run.sh` | Device/container: build the translator library (`linux-pack.sh lib`) + stage the device's `libSPIRV-Tools-shared.so`, so packing runs on every core | device, podman, network |
| `asterwake-dev.sh` | Device-side: run the staged `AppDir/AppRun` bare with the KDE session's `WAYLAND_DISPLAY`/`DISPLAY`/dbus env | device, KDE session |
| `container/Containerfile` | Ubuntu 24.04 aarch64 image: clang/cmake/ninja, SDL3 build deps, spirv-tools, rsvg-convert, fontTools, .NET 10 SDK (pinned) | podman on device |

## Repo utilities

| Tool | Does |
| --- | --- |
| `install.py` (+ `projects.json`) | Clone/update `projects/` (no submodules); `--list`, `--only`, `--update`, `--ssh`, `--dry-run`, `--workspace` |
| `tools/check-no-pii.sh` | PII guard: repository worktree/staged (`--staged`) or history (`--history`) |
| `tools/device/target/remote/facts.sh`, `provision-java.sh` | Device-side helpers streamed by `target.sh` |
