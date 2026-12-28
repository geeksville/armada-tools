# workstreams/asterwake — Asterwake (Switch 2 / Switch 1 games) on ARM64 Linux

`projects/asterwake` is [`Link-248/asterwake`](https://github.com/Link-248/asterwake) on `main`
(GPL-3.0/MIT): the Banana Native line (nativizer → Banana Native → Asterwake) with its own
Linux host in `linux/`. Like Banana Native it emulates no hardware — the game's own ARM64
code runs on the CPU, Asterwake supplies the system services and translates graphics to
Vulkan — and it plays packs prepared from your own `.nup` dump. What is different from
Banana Native on Linux:

- **One host per game**: the game profile is compiled in (`linux/build/<title ID>/nxhost_<title ID>`),
  as on Android. Name the games to build with `ASTERWAKE_IDS`.
- **No FFmpeg**: H.264/AAC are missing in its Linux host (`linux/shim/shim_media.c` is a stub).
- **Second screen** (AYN Thor's lower panel), `NX_COMPANION*` settings.
- The launcher keeps its state under `~/.local/share/asterwake`, `~/.config/asterwake`,
  `~/Games/Asterwake`. Its `AppRun` **moves the `banananative`/`BananaNative` folders there
  on first start** and leaves symlinks behind (`mv_old`), so a device that used the
  BananaNative workstream keeps working through the links.

Linux is experimental: `linux/README.md` in the clone is the upstream reference (build, run
variables, prepare, AppImage, device notes).

This workstream builds the tree **bare** on the device: no AppImage, no `appimagetool`, no
squashfs. `asterwake-bare.sh build` assembles in a podman container on odin3 the AppDir that
`linux/appimage/build-appimage.sh` would put inside an AppImage, and `run`/`selftest` run that
AppDir's `AppRun` directly.

| File | What |
| --- | --- |
| `container/Containerfile` | Ubuntu 24.04 aarch64 build image: clang/cmake/ninja, SDL3 build deps, spirv-tools, `rsvg-convert`, fontTools, .NET 10 SDK 10.0.404 (pinned) |
| `tools/asterwake-bare.sh` | Workstation driver (ssh to `ASTERWAKE_HOST`, default odin3) |
| `tools/asterwake-sync.sh` | Device: `~/asterwake/src` = upstream `main` + this clone's own diff |
| `tools/asterwake-build-run.sh` | Device, under `systemd-run --user`: container image if missing, then the build in it |
| `tools/asterwake-build.sh` | In the container: translator/lock/headers, SDL3, `nxhost_<ID>` per game, the AppDir of `build-appimage.sh` |
| `tools/asterwake-pack.sh` | Device: the packer (`linux-pack.sh`) in the container (the device's Python 3.15 has no `lz4` wheel) |
| `tools/asterwake-dev.sh` | Device: run the staged `AppDir/AppRun` with the KDE session's environment |

## Quick start

```bash
./install.py --only asterwake
workstreams/asterwake/tools/asterwake-bare.sh sync
workstreams/asterwake/tools/asterwake-bare.sh build --detach     # default one game: Mario Kart World
workstreams/asterwake/tools/asterwake-bare.sh logs -f            # or: status
workstreams/asterwake/tools/asterwake-bare.sh selftest           # Vulkan self-test of the host, no game
workstreams/asterwake/tools/asterwake-bare.sh games              # packs the picker finds
workstreams/asterwake/tools/asterwake-bare.sh install            # KDE menu entries (picker + prepared packs)

# more games (each is its own host build, ~2 min each on odin3):
ASTERWAKE_IDS="0400C3F00006E000 040074A01BF12000" \
  workstreams/asterwake/tools/asterwake-bare.sh build --detach
```

Preparing and playing (a dump named with its title ID in brackets, as upstream expects):

```bash
# packer in the container: downloads Python packages and the .NET 10 runtime once (~800 MB)
workstreams/asterwake/tools/asterwake-bare.sh prepare "Games/Game [0400C3F00006E000] v1.0.0.nup"
workstreams/asterwake/tools/asterwake-bare.sh games        # the pack appears with its folder
workstreams/asterwake/tools/asterwake-bare.sh run "<pack folder>"

# a long pack: detached, then follow its log
workstreams/asterwake/tools/asterwake-bare.sh prepare --detach "Games/roms/Game.nup" -j 4 -J 6
workstreams/asterwake/tools/asterwake-bare.sh logs -f pack

# optional, once per source tree: the translator as a library, so packing uses every core
# (Mario Kart World: 169 s instead of 405 s upstream; see "What is in the build")
workstreams/asterwake/tools/asterwake-bare.sh xlate-lib
```

`prepare` takes the packer's own options after the file (`--program 1` for a paired NUP,
`-j 4 -J 6`, `--out ...`); with no `--out` the pack goes to `<title ID>-work/android-pack`
beside the `.nup`. `run <pack folder> [game file]` is AppRun's own invocation.


## What lands on the device

| Path (odin3) | What |
| --- | --- |
| `~/asterwake/src` | upstream `main` @ head + this clone's diff; `linux/build/` survives a sync |
| `~/asterwake/src/linux/build/<ID>/nxhost_<ID>` | the host of one game (upstream's layout) |
| `~/asterwake/src/linux/build/appimage/AppDir` | the staged AppDir: `AppRun`, `usr/bin/nxhost_<ID>`, `usr/lib/sdl3`, `usr/share/asterwake/{source,fonts,launcher.py,steam_shortcut.py,known_transitions.tsv,...}` |
| `~/asterwake/home` | `HOME` inside the container: .NET/NuGet and the packer's environment (`~/.local/share/asterwake/packer` there) |
| `~/asterwake/build.log` | the last build's log (`asterwake-bare.sh logs`) |
| `~/.local/share/asterwake/{launcher.log,<ID>/}` | launcher log, saves, caches (AppRun's own paths) |
| `~/.config/asterwake/{settings.env,<ID>.env}` | settings (AppRun reads them) |

## What is in the build

- **Upstream's steps, natively.** `linux/build.sh <title ID>` builds a host in its Docker
  cross image; the container here is aarch64 Ubuntu 24.04, so the same `cmake -S linux/host
  -DGAME=<id>` (with `aarch64-clang.cmake`) runs natively into `linux/build/<id>/`. SDL3 is
  built from source as upstream's `linux/build-sdl3.sh` does, for the AppDir's fallback
  library.
- **The shader chain.** At `main` `d9d6cf75` the lock matches the shipped translator, so
  nothing is rebuilt; `asterwake-build.sh` still checks the lock's `xlate_source` row against
  the sources (and would `dotnet publish` the translator and rewrite the lock's rows) and
  rewrites both headers (`dmsh_chain.py --header`, `vk_android_build.py --header`), as a
  release does.
- **The AppDir** is upstream `build-appimage.sh` minus `appimagetool`: the same
  `usr/bin/nxhost_<ID>` binaries, `AppRun`, `asterwake.desktop`, icon, licence, governor
  helper, `source` stamp, `known_transitions.tsv`, `launcher.py`, `steam_shortcut.py` and the
  font stand-ins (`nintendo_ext.ttf` via fontTools).
- **The packer runs in the container** (`asterwake-bare.sh prepare`): upstream's
  `linux-pack.sh` (no pinned Python of its own) makes its venv with the system Python and
  installs wheels only — odin3's Python 3.15 has no `lz4==4.4.5` wheel, so on the device it
  would stop at setup. The container's Python 3.12 has them, and `spirv-val`; the packer
  environment lives in the container's HOME (`~/asterwake/home`). AppRun's own **Prepare**
  (the picker window) still uses the device's Python and so will not set up there; use
  `asterwake-bare.sh prepare`.
- **Packing on every core.** The shader build runs its Python half in one worker interpreter
  per core when it has the translator **library** (`linux-pack.sh lib`) and SPIRV-Tools'
  **shared** library; those workers need Python 3.14 (`concurrent.interpreters`), which the
  container's 3.12 lacks. `asterwake-pack-run.sh` therefore makes the packer's venv from a
  pinned python-build-standalone **3.14.11** (sha256 checked; the same pin the BananaNative
  community build uses), and `asterwake-bare.sh xlate-lib` builds the translator library in
  the container and stages the device's `libSPIRV-Tools-shared.so` (from
  `spirv-tools-libs`, which loads in the Ubuntu 24.04 container) at
  `~/asterwake/home/share/`, where `asterwake-pack-run.sh` points `SPIRV_VAL`. The packer's
  log then says `shader build: the translator and SPIRV-Tools libraries, 8 worker
  interpreters`; without `xlate-lib` it says `the translator program, on about one core for
  its Python half`.


## Upscaling (plan)

`docs/plans/asterwake-upscale.md`: a Vela FSR 4 stand-in on the DLSS/NDSR path (Vela's provider +
`VELANPU1`, the `VelaNpuCmd` marker that `VK_LAYER_VELA_npu` serves on the Hexagon NPU, as Machlator does),
with OoT rendering its 3D at 540p (default) or 720p into a 1080p picture. `asterwake-oot.sh` currently carries
the temporary `VK_LAYER_VELA_npusr` (spatial) settings the plan supersedes.

## State (2026-12-27)

- Builds and runs on odin3 with upstream `main` @ `d9d6cf75` (`./install.py` +
  `asterwake-bare.sh sync`). Image build ~7 min once (2.7 GB); then SDL3 from source and one
  host (`nxhost_0400C3F00006E000`, 391 objects, 63 MB) in ~2.5 min on the device's 8 cores;
  repeat builds are incremental (ninja in `~/asterwake/src/linux/build`).
- `asterwake-bare.sh selftest` → `vk selftest: 0`, "60 frames presented to the window ...
  passed", SDL Wayland window 1920x1080 on the KDE desktop (Turnip, Mesa 26.3.1).
- `prepare` runs the packer in the container and its setup is verified: translator
  `7316b83422981976 (the tree expects 7316b83422981976)`, packer env in
  `~/asterwake/home/.local/share/asterwake/packer` (Python 3.12 venv with capstone, lz4, zbic
  + .NET 10 runtime, 126 MB, all user-owned — the container runs `--userns=keep-id` so a
  downloaded tarball's ownership is not kept); a fake `.nup` was rejected as it should be
  ("no base/exefs/main.npdm").
- Not yet: an actual dump/pack/play (no `.nup` on the device); the Zenity/PyQt6 picker
  window; `linux-pack.sh lib` (translator library for multi-core packing — the Prepare log
  says "the translator program, on about one core for its Python half").

### Ocarina of Time ran (2026-12-27)

`~/Games/roms/The_Legend_of_Zelda_Ocarina_of_Time_U1.1.1.nup` (25.6 GB, title ID
`0400486024DEC000`, update v131072):

- `ASTERWAKE_IDS="0400C3F00006E000 0400486024DEC000" asterwake-bare.sh build` → second host in
  the AppDir (`nxhost_0400486024DEC000`, selftest passed).
- `asterwake-bare.sh xlate-lib` (translator library
  `~/asterwake/home/.local/share/asterwake/packer/xlate/c0c47441d7956834/libdmsh_xlate.so` +
  the device's `libSPIRV-Tools-shared.so` staged in `~/asterwake/home/share/`).
- `asterwake-bare.sh prepare --detach "Games/roms/The_Legend_of_Zelda_Ocarina_of_Time_U1.1.1.nup" -j 4 -J 6`
  → code rewrite (main/subsdk0/sdk), 42,848 shaders translated (the shader split from the
  25.6 GB dump took a few minutes; the library form kept ~30-35 shaders/s), pack
  `~/Games/roms/0400486024DEC000-work/android-pack` (784 MB, `shaders/v-afeb2fcd504c`).
  Without `xlate-lib` the same build was ~17 shaders/s.
- Run: `asterwake-bare.sh run <pack> <nup>` (the `.nup` must be the second argument: AppRun's
  `find_nup` wants the title ID in brackets in the file name). Started under
  `systemd-run --user --setenv=DM_VK_PREPARE_MAX_S=90` so the boot hold ends after 90 s and
  the prewarm threads continue beside the game; without it the hold waits for its list.
  - `fps: 60.0 game frames a second, 60.0 presented` at the title/menus; once the 3D scene
    starts `fps: 37.0–37.2 (27.0 ms)` with 11.5 GB of 14.9 GB RAM used (3.4 GB available),
    `[longframe]` 364 times.
  - Stress-testing knobs (all in the host, shared with the Mac/Android hosts, no OoT route
    exists yet): `NX_OVERLAY=1` (MangoHud on screen: fps, frametime, temps, ram),
    `DM_KEYS="<s>:A+Down~0.5,..."` or `=@<file>` scripted input, `DM_REC=<file>` to record your
    own pad input as `DM_KEYS` steps, `DM_NVN_TSV=<file>` (+`DM_NVN_TSV_CALLS=0`) per-frame
    timing rows and a `[nvn] timing up to frame N` p50/p95/max line every 300 frames (later
    ones need `DM_LOG=perf`), `DM_CTL=<file>` with `shot <png>` for screenshots.
    `scripts/bench.py` (routes in `dm/games/<id>/bench.tsv`) is Mac-host only and only
    Breath of the Wild has routes (`zora-pan`, `zora-stand`, `probe`).
  - Prewarm: 5,596 pipeline keys; the first start built ~100 in 2 min, the second run found
    4,091 in the saved pipeline cache (`~/.local/share/asterwake/0400486024DEC000/temp/vk_pipelines-fp0.bin`)
    and built 2,104 in 90 s (`prepare: the game goes on ...`), the rest on the frame path.
  - The only `[RED]` line is `replay thread priority -8 ... errno 13` (a hard limit on the
    device, harmless).

## Device notes

- odin3 (Armada OS, glibc 2.44, KDE/Wayland desktop session, Turnip Mesa 26.3.1) has SDL3
  3.4.22, `libdrm`, `libwayland-client` and `spirv-tools-libs` (for the packer's
  `libSPIRV-Tools-shared.so`); no `spirv-val` binary, no PyQt6 (AppRun falls back to its
  zenity picker).
- The AppImage build (`linux/appimage/build-appimage.sh`) runs on x86_64 or arm64 with Docker or Podman
  (`linux/common.sh` falls back to podman on Armada OS), picks appimagetool for the build machine's architecture,
  and runs `rsvg-convert` / the pinned fontTools inside its build image. The devcontainer has no container runtime
  by default (`docs/devcontainer.md`), so build on odin3: clone fork `main` (`geeksville/asterwake`), run
  `linux/appimage/build-appimage.sh [title IDs...]`, then copy the result to
  `/var/home/armada/app-images/asterwake.AppImage`. The AppImage `AppRun` carries the non-OoT-specific Armada
  defaults (`DM_VK_NDSR=6`, `DM_VK_OCCLUSION=0` + `DM_VK_OCCLUSION_FORCE=1`, `DM_VK_PREPARE_MAX_S=90`,
  `DISABLE_VELA_NPUSR=1`) and does not auto-load OoT. Built 2026-12-27 from fork `main@c19231d9` with hosts
  `0400C3F00006E000` (Mario Kart World) and `0400486024DEC000` (Ocarina of Time); both `--selftest` pass and the
  installed image is `/var/home/armada/app-images/asterwake.AppImage` (39 MB, sha256
  `fdf2d09c3e7d789d60f85743eb8dba9dc48776936406569778ebba16ae667fe8`).
- `ASTERWAKE_IMAGE=banana-build:24.04 asterwake-bare.sh build` reuses the BananaNative
  workstream's image instead of building a second one (its packages are a superset of what
  Asterwake needs).
- The first `asterwake-bare.sh build` after this workstream was written rebuilt the image with
  `python3-venv` added, so the packer's `linux-pack.sh setup` no longer falls back to its
  `get-pip.py` path (it worked either way).
- Local edits made in `projects/asterwake` are carried to the device by
  `asterwake-bare.sh sync` as `~/asterwake/local.patch`; a new upstream `main` resets the
  tree (keeping `linux/build`).
