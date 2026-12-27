# Active Context — armada-tools

*(Compact, per-workstream state. Long-form knowledge lives in the skills,
`docs/plans/`, `docs/reports/` and `docs/benchmarks.md`.)*

## Repo state (2026-12-25)

- Created from the general parts of the `nativizer` repository: tools, skills,
  research docs and patches were moved here; `nativizer` keeps the runtime-swap
  project (`swapper/`, `probes/`, Steamworks build) and links here.
- Repos that used to be in `nativizer` submodules/embedded clones are now plain
  clones under `projects/` managed by `./install.py` + `projects.json`:
  `armada`, `armor`, `machlator` (on `upstream-main` = `upstream/main`), `vela`
  (`origin` = geeksville fork, `upstream` = zrprod9-cmyk); reference clones
  `gamescope`, `mangohud`, optional `mesa`.
- Devcontainer is the shared low-permission one (no privileged, no IPC, no X11);
  optional container-runtime capability is documented in `docs/devcontainer.md`.

## Workstream notes

- **Armor** (`projects/armor`, `docs/plans/armor*.md`, skill `armor-translator`):
  Stage 1–2 done; Factorio vs FEX measured (FEX wins, armor-optim plan open:
  frontend-bound code cache). Build: `tools/build/armor-build.sh`.
- **Machlator** (`projects/machlator`, `workstreams/machlator/`, skill
  `mac-on-arm-linux`): Factorio, NMS, Len's Island, Valheim working; upstream PRs
  `pr-factorio`, `pr-lens-l2`, `pr-valheim`, `pr-8fps`, etc. Base = `upstream-main`
  tracking `upstream/main` (refresh before any build/test).
- **BananaNative** (`projects/banananative`, `banananative-appimage`,
  `workstreams/banananative/`): Switch game host built *bare* on the device (AppDir of
  upstream's AppImage build, run without the AppImage runtime); sync/build/selftest/prepare/run
  via `workstreams/banananative/tools/banana-bare.sh`. odin3 in KDE/Wayland desktop mode.
  Builds + Vulkan selftest pass; prepare env ready, no game dump yet.
- **Vela** (`projects/vela`, `docs/plans/enshrouded-optim.md`,
  `docs/bug-reports/pr-vela-*.md`): FSR4 NPU upscaling; PR branches
  `pr-enshrouded`, `pr-vela-fgeable`, `pr-vela-vk-handback`, `pr-dxgi-spoof-arm64ec`.
- **Turnip / driver tuning** (`workstreams/turnip-ai/`): Gungnir port findings;
  A8xx hybrid autotune in `projects/armada` branch `a8xx-hybrid-autotune`.
- **Armada OS** (`projects/armada`, `docs/reports/*`, `tools/device/`): btrfs SD
  automount, backup/restore, gamescope/mangohud overlay bandwidth work.
- **Device/state:** primary target `odin3` (AYN Odin 3, Armada OS, Adreno 830);
  `tools/device/backup/` backs up to the SD card. Steam Frame notes remain in the
  nativizer repo.

## Housekeeping

- Run `just test` before committing; `tools/check-no-pii.sh` is part of it.
- `projects/` and `artifacts/` are git-ignored; never commit clones or binaries.
