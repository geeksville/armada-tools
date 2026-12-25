# Project Brief: `armada-tools`

A shared, GPL-3.0 toolbox for developing on ARM64 Linux gaming handhelds running
Armada OS (AYN Odin 3 and similar) — the general counterpart to the `nativizer`
runtime-swap project.

## What it contains

- **Device operations** — SSH target harness (`tools/device/target/`), odin3
  backup/restore (`tools/device/backup/`), btrfs SD-card Steam library tool
  (`tools/device/armada-btrfs.sh`), X11/core-dump helpers.
- **Build + instrumentation tooling** — Armor cross-build, on-device container
  builds/patches for Armada Proton, FEX, Wine, Mesa/freedreno (`tools/build/`).
- **Profiling + benchmarking** — generic Steam-game capture (`tools/capture/perf_capture.py`),
  Factorio CLI benchmark (`tools/bench/factorio_bench.py`), records in
  `docs/benchmarks.md`; skills under `.clinerules/skills/`.
- **Research record** — `docs/plans/`, `docs/reports/`, `docs/bug-reports/`.
- **Workstreams** — Machlator (macOS arm64 games) and turnip-ai patches/notes under
  `workstreams/`.
- **Projects** — armada/armor/machlator/vela (+ reference repos) cloned into
  `projects/` by `install.py` from `projects.json`; no git submodules.

## Ground rules

- GPL-3.0; no vendored binaries or game assets; privacy rules apply
  (`.clinerules/privacy-rules.md`).
- Low-permission devcontainer; no host or device package installs.
- Device-mutating tools are explicit and documented in `docs/safety.md`.
- Documentation for humans in `docs/`; agent instructions in `AGENTS.md`.
