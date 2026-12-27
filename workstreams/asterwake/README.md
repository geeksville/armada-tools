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

## Device notes

- odin3 (Armada OS, glibc 2.44, KDE/Wayland desktop session, Turnip Mesa 26.3.1) has SDL3
  3.4.22, `libdrm`, `libwayland-client` and `spirv-tools-libs` (for the packer's
  `libSPIRV-Tools-shared.so`); no `spirv-val` binary, no PyQt6 (AppRun falls back to its
  zenity picker).
- The AppImage build (`linux/appimage/build-appimage.sh`) needs Docker, `rsvg-convert` and
  .NET 10 on an **x86_64** machine (`appimagetool` is x86_64-only); the devcontainer has no
  Docker runtime by default (`docs/devcontainer.md`).
- `ASTERWAKE_IMAGE=banana-build:24.04 asterwake-bare.sh build` reuses the BananaNative
  workstream's image instead of building a second one (its packages are a superset of what
  Asterwake needs).
- The first `asterwake-bare.sh build` after this workstream was written rebuilt the image with
  `python3-venv` added, so the packer's `linux-pack.sh setup` no longer falls back to its
  `get-pip.py` path (it worked either way).
- Local edits made in `projects/asterwake` are carried to the device by
  `asterwake-bare.sh sync` as `~/asterwake/local.patch`; a new upstream `main` resets the
  tree (keeping `linux/build`).
