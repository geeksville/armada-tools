# Workflows

The four loops this toolbox exists for. Each links the skill with the full procedure.

## 1. Capture how a Steam game performs (`perf-capture` skill)

```bash
python3 tools/capture/perf_capture.py resolve --app "Stray"   # find appid/install on device
python3 tools/capture/perf_capture.py start  --app "Stray"    # launch + start 1 Hz logger
# ... play to the scene you care about (optionally --wait-to-capture + R3, see skill)
python3 tools/capture/perf_capture.py snapshot --label busy --seconds 30
python3 tools/capture/perf_capture.py stop                    # pull artifacts + report.md/summary.json
```

Read `artifacts/perf-capture/<session>/report.md` first: it gives FPS, game GPU
ms/s and fraction of wall, CPU cores, RSS, GPU clock residency, DPU planes, and
bottleneck hints (game vs compositor vs driver). The game is left running.

Skill: `.clinerules/skills/perf-capture/SKILL.md`.

## 2. Benchmark translators / runtimes (`benchmarking` skill)

Classes:

- **B — headless CLI compute**: CoreMark, Dhrystone, zstd, primesieve, STREAM,
  c-ray, FEX vs Armor (`projects/armor/benchmarks/` on its branch; `benchwrap`).
- **C — deterministic game simulation**: Factorio 2.1.28 headless:

  ```bash
  python3 tools/bench/factorio_bench.py --engines fex,armor:proven --save <map> --ticks 1000 --runs 5
  python3 tools/bench/factorio_bench.py --engines machlator,native --save <map> --ticks 1000 --runs 5
  ```

  Needs the device setup described in the script's `--help` (factorio binaries,
  machlator, proton prefix, benchwrap). Checksum-gated, AB/BA blocks.
- **A — interactive Steam game swap vs FEX**: protocol/records live in the
  `nativizer` repo (its `nativizer --measure` reports and `compare.py`); this repo's
  skill documents the shared rules and the Class B/C tools.

Record results in `docs/benchmarks.md` (format at the bottom of the file); raw runs
stay in git-ignored `artifacts/`. Method: 5 min per run for interactive, 30 s
warm-up, AB/BA order, one power profile (Performance, restored Balanced), report
validation, significance thresholds in the skill.

Skill: `.clinerules/skills/benchmarking/SKILL.md`.

## 3. Triage a crash / hang across stacked runtimes (`debug-stacked-runtimes` skill)

Steam game → Proton/Wine → FEX/Armor → Mesa/Turnip → Gamescope/DPU. The skill tells
you how to identify which layer owns the failure from logs, core dumps, `/proc`,
maps and PMU/telemetry, and when to fall into `target-container-build` (instrument a
system library in a podman container on the device) or `reverse-engineering`
(reimplement/stub a vendor binary).

Useful helpers here:

- `tools/device/target/target.sh check` — device facts (Steam, DRM, Gamescope, sensors).
- `tools/device/armada-btrfs.sh --dry-run`, `backup status` — read-only device checks.
- `tools/device/redact-fex-capture.py` — scrub captures before sharing.
- `tools/device/core-dump-map.py` — map a core dump; `x*` helpers for X11 windows.

Skill: `.clinerules/skills/debug-stacked-runtimes/SKILL.md`.

## 4. Build or instrument a component on/for the device

- **Armor** (cross-build here): `just armor-build` →
  `artifacts/armor-build/<sha>/`; deploy/swap per the `armor-translator` skill.
- **Machlator / Vela** (container build, needs the opt-in Docker/Podman capability
  from `docs/devcontainer.md`): `workstreams/machlator/tools/build-machlator.sh
  [--install]`, `.../build-vela-fsr4.sh [--install]`. Refresh
  `projects/machlator`'s `upstream-main` first.
- **Armada / Proton / FEX / Wine / Mesa** (built in a podman container on the
  device against `$HOME`): `tools/build/{armada-proton-build,fex-rebuild,
  mesa-*-build,wine-*-build}.sh` and the patch/instrument scripts; procedure in
  `target-container-build`.

Skills: `.clinerules/skills/target-container-build/SKILL.md`,
`.clinerules/skills/armor-translator/SKILL.md`,
`.clinerules/skills/mac-on-arm-linux/SKILL.md`.

## Working with the projects

- `./install.py --list` then `./install.py` (see `docs/projects.md`).
- Refresh Machlator base before any Machlator test (see `docs/projects.md`).
- After moving files in this repo, update paths and sweep:
  `rg -n 'mac-experiment/|assets/vela|tools/odin3-backup|tools/perf_capture' .`
