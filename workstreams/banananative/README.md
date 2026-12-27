# workstreams/banananative — BananaNative (Switch games) on ARM64 Linux

`projects/banananative` is upstream [`Wick3dPhant0m/BananaNative`](https://git.eden-emu.dev/Wick3dPhant0m/BananaNative)
on its `android` branch: an experimental native aarch64 Linux host (`linux/`) that plays
Switch game packs made from your own `.nup` dump. No CPU emulation — the host replays the
game's own ARM64 code on Turnip/Vulkan, like a native port.

`projects/banananative-appimage` is the community AppImage build
([`endSly/BananaNative-AppImage`](https://git.eden-emu.dev/endSly/BananaNative-AppImage)):
`build.sh` takes upstream's `android` head, applies its `patches/`, does the release steps
upstream leaves for release time (shader-chain lock, headers, translator rebuild), and wraps
the result in an AppImage with `appimagetool` — an **x86_64** program, in Docker.

This workstream builds the same tree **bare** on the device: no AppImage, no `appimagetool`,
no squashfs. `banana-bare.sh build` assembles in a podman container on odin3 the AppDir that
`linux/appimage/build-appimage.sh` would put inside an AppImage, and `run`/`selftest`/`prepare`
run that AppDir's `AppRun` directly (it is upstream's own launcher, with the community
patches applied).

| File | What |
| --- | --- |
| `container/Containerfile` | Ubuntu 24.04 aarch64 build image: clang/cmake/ninja/glslc/spirv-tools, SDL3+FFmpeg build deps, `rsvg-convert`, fontTools, .NET 10 SDK 10.0.404 (pinned) |
| `tools/banana-bare.sh` | Workstation driver (ssh to `BANANA_HOST`, default odin3) |
| `tools/banana-sync.sh` | Device: `~/banana/src` = upstream `android` + `patches/` + the clone's own diff |
| `tools/banana-build-run.sh` | Device, under `systemd-run --user`: container image if missing, then the build in it |
| `tools/banana-build.sh` | In the container: `linux/build.sh`'s steps natively + the AppDir of `build-appimage.sh` |
| `tools/banana-dev.sh` | Device: run the staged `AppDir/AppRun` with the KDE session's environment |

## Quick start

```bash
./install.py --only banananative,banananative-appimage   # or plain ./install.py
workstreams/banananative/tools/banana-bare.sh sync
workstreams/banananative/tools/banana-bare.sh build --detach
workstreams/banananative/tools/banana-bare.sh logs -f    # or: status
workstreams/banananative/tools/banana-bare.sh selftest   # Vulkan self-test of the host, no game
workstreams/banananative/tools/banana-bare.sh games      # packs the picker finds
workstreams/banananative/tools/banana-bare.sh install    # KDE menu entries (picker + prepared packs)
```

Preparing and playing (once you have a dump, named with its title ID in brackets):

```bash
# prepare: 3-10 min the first time; downloads the pinned Python 3.14.11 + .NET 10 runtime once
workstreams/banananative/tools/banana-bare.sh prepare "$HOME/Games/Game [0400C3F00006E000] v1.0.0.nup"
workstreams/banananative/tools/banana-bare.sh run "$HOME/Games/BananaNative/packs/0400C3F00006E000"
```

The pack goes to `~/Games/BananaNative/packs/<title ID>` (AppRun's own layout). `run` without
a pack, `games` and `prepare` are AppRun's own commands (`--games`, `--prepare`), see
`projects/banananative/linux/README.md`.

## What lands on the device

| Path (odin3) | What |
| --- | --- |
| `~/banana/src` | upstream `android` @ head + `patches/*.patch` + the workstation clone's diff; `linux/build/` survives a sync |
| `~/banana/src/linux/build/appimage/AppDir` | the staged AppDir: `AppRun`, `usr/bin/nxhost` + `nxhost_<ID>` links, `usr/lib/sdl3`, `usr/share/banananative/{source,source.tar.xz,tools/spirv-val,fonts,launcher.py,layer_watch.py,...}` |
| `~/banana/home` | `HOME` inside the container: .NET/NuGet caches |
| `~/banana/build.log` | the last build's log (`banana-bare.sh logs`) |
| `~/.local/share/banananative/packer` | the packer's own Python + .NET runtime (first `prepare`) |
| `~/.local/share/banananative/{launcher.log,<ID>/}` | launcher log, saves, caches |
| `~/.config/banananative/{settings.env,switch.env,switch2.env,<ID>.env}` | settings (AppRun reads them, same as the AppImage) |

## What is in the build

- **Upstream's steps, natively.** `linux/build.sh` builds `nxhost` in a Docker cross image;
  the container here is aarch64 Ubuntu 24.04, so the same `cmake -S linux/host` (with the
  same `aarch64-clang.cmake` toolchain file, `-DNX_GAMES=<every nxGames title>`) runs
  natively. SDL3 is built from source (`linux/build-sdl3.sh`) for the AppDir's fallback
  library; FFmpeg's H.264/AAC decoders are built static (`linux/build-ffmpeg.sh`'s configure
  line).
- **The release steps.** Upstream's `android` head ships a translator (`dmsh_xlate_bin`) and
  headers older than its sources; the packer refuses to prepare with such a tree. Like the
  community `build.sh`, `banana-build.sh` runs `dotnet publish` of the translator when the
  lock's `xlate_source` row is behind, rewrites the lock's translator rows, then
  `dmsh_chain.py --header` and `vk_android_build.py --header`.
- **The patches.** All four `projects/banananative-appimage/patches/*.patch` are applied, as
  the AppImage build does: the `AppRun`/`launcher.py`/`build-appimage.sh` changes are inert
  or useful bare (the carried `source.tar.xz` and `spirv-val` make `prepare` work without a
  network fetch of a tree no repository holds), `0002` sets `DM_VK_PREPARE_SLOTS=4` in
  `AppRun`, and `0004` gives the packer its own pinned Python (Armada OS' Python 3.15 has no
  `lz4` wheel).
- **What the AppImage adds that this skips:** `appimagetool` (x86_64 only) and the type-2
  runtime. Everything inside the AppDir is the same; `banana-bare.sh run` sets none of the
  AppImage runtime's variables.

## State (2026-12-27)

- Builds and runs on odin3 with upstream `android` @ `752888d` + the four patches
  (`./install.py` clones; `banana-bare.sh sync`). The image build (Ubuntu 24.04 + toolchain +
  .NET 10 SDK) took ~7 min once (2.05 GB); a full build after that (translator publish, SDL3,
  FFmpeg, `nxhost` — 369 objects, 121 game profiles — and the AppDir) took **2 min 8 s** on
  the device's 8 cores; repeat builds are incremental (ninja in `~/banana/src/linux/build`).
- `banana-bare.sh selftest 0400C3F00006E000` → `vk selftest: 0`, "60 frames presented to
  the window ... passed" on the KDE/Wayland desktop (Turnip, Mesa 26.3.1). No game needed.
- The `prepare` plumbing is verified as far as it goes without a dump: AppRun unpacked the
  carried `source.tar.xz`, `linux-pack.sh setup` downloaded the pinned Python 3.14.11 and
  the .NET 10 runtime, found `spirv-val` from the AppDir, and reported
  `translator: 7dd5951c07c1d6ea (the tree expects 7dd5951c07c1d6ea)` — the rebuilt
  translator matches the tree. A fake `.nup` was rejected as it should be ("no
  base/exefs/main.npdm"), so the packer env (~/.local/share/banananative/packer, 799 MB) is
  in place for the first real dump.
- Not yet: an actual pack and play (no `.nup` on the device), the PyQt6 launcher window
  (no PyQt6 on odin3, so the picker is AppRun's zenity list), and `BANANA_XLATE_LIB=1`
  (translator library for multi-core Prepare — the current Prepare log says "the translator
  program, on about one core for its Python half").

## Device notes

- odin3 (Armada OS, glibc 2.44, Turnip Mesa 26.3.1) has SDL3 3.4.22 in `/usr/lib64`; the host
  is linked against the container's SDL3 3.4.2 and `AppRun` prefers the system library when
  `ldconfig` has `libSDL3.so.0`, else the AppDir copy (`usr/lib/sdl3`).
- `spirv-val` is in the AppDir (`usr/share/banananative/tools`, patch 0001, added to `PATH`
  by `AppRun`); `libSPIRV-Tools-shared.so` comes from the device's `spirv-tools-libs`
  package, which is what lets `prepare` translate shaders on every core once the translator
  library is built (`BANANA_XLATE_LIB=1 banana-bare.sh build`, off by default: it costs a
  .NET NativeAOT build and a NuGet restore).
- `banana-dev.sh` takes `WAYLAND_DISPLAY`/`DISPLAY`/`XAUTHORITY`/`XDG_RUNTIME_DIR`/dbus from
  `systemctl --user show-environment` when started over ssh (odin3 runs KDE/Wayland in
  Desktop Mode: `wayland-1`, `DISPLAY=:0`).
- The launcher writes `~/.local/share/banananative/launcher.log`; saves and shader caches go
  to `~/.local/share/banananative/<title ID>/`, as with the AppImage.
- `banana-bare.sh sync` resets the device tree when upstream `android` or the patch set
  changes (`linux/build/` kept, so SDL3/FFmpeg/ninja objects survive); local edits to
  `projects/banananative` are carried over as `~/banana/local.patch`.
- The AppImage build (`projects/banananative-appimage/build.sh`) itself needs Docker and
  `rsvg-convert` (and a .NET 10 SDK when the translator is behind) on an x86_64 machine —
  the devcontainer has no Docker runtime by default (`docs/devcontainer.md`).
- Asterwake (`workstreams/asterwake/`) is the successor in the same line; its `AppRun` moves
  `~/.local/share/banananative`, `~/.config/banananative` and `~/Games/BananaNative` to the
  `asterwake`/`Asterwake` names on first start and leaves symlinks behind, so running it on
  odin3 renames the directories this workstream created (they keep working through the
  links; a BananaNative `prepare` then sets up its packer env again).
