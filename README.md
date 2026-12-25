# armada-tools

A shared toolbox for hacking on **ARM64 Linux gaming handhelds running Armada OS**
(primarily the AYN Odin 3, Snapdragon 8 Elite / Adreno 830): device operations,
profiling and benchmarking, translator/driver build tooling, research notes and
reusable AI skills. It is the general toolbox that grew out of the `nativizer`
runtime-swap experiment.

The repo is mostly Bash/Python tools plus Markdown (*"everything is a script and
a skill"*). Larger code bases it works on — Armada OS, Armor, Machlator, Vela — are
cloned into `projects/` by `./install.py`; nothing is vendored and there are no git
submodules.

> **Careful:** some tools in `tools/device/` change a handheld: `armada-btrfs.sh`
> can format an SD card, `backup`/`restore` writes to the device, builds install
> into `$HOME`. Read `docs/safety.md` first; everything else is read-only.

## Quick start

```bash
git clone https://github.com/geeksville/armada-tools
cd armada-tools
code .                          # "Reopen in Container" (see docs/devcontainer.md)
./install.py                    # clone projects/ (armada, armor, machlator, vela, ...)
just test                       # PII guard, shellcheck, python syntax, manifest checks
just projects                   # what is cloned and on which branch
just target check               # read-only facts from the device (TARGET_HOST=odin3)
```

No container? Any Linux/macOS with the packages in `docs/devcontainer.md` works; the
tools do not need it (only the Armor cross-build needs rustup + clang).

## What is in here

| Path | Contents |
| --- | --- |
| `tools/device/` | SSH target harness (`target/`), odin3 backup/restore (`backup/`), btrfs SD-card Steam library (`armada-btrfs.sh`), X11 and core-dump helpers |
| `tools/build/` | Armor cross-build (`armor-build.sh`); on-device container builds/instrumentation for Armada Proton, FEX, Wine, Mesa/freedreno |
| `tools/capture/` | `perf_capture.py` — generic Steam-game performance capture on the device (+ `perf_capture_remote.py`) |
| `tools/bench/` | `factorio_bench.py` — Factorio headless translator/simulation benchmark |
| `tools/investigations/eden/` | crash-capture scripts from the Eden Crafters/FEX investigation |
| `tools/scratch/` | index of one-off investigation scripts (kept as evidence) |
| `workstreams/` | `machlator/` (macOS arm64 games on ARM64 Linux; plans, patches, tools), `turnip-ai/` (Mesa/Turnip experiments) |
| `projects/` | git-ignored clones managed by `install.py` (`projects.json`) |
| `docs/` | human docs, plus `docs/plans/`, `docs/reports/`, `docs/bug-reports/` research record |
| `docs/benchmarks.md` | benchmark results (Class B CLI compute, Class C Factorio) |
| `.clinerules/` | agent rules + **`skills/`** (perf-capture, benchmarking, target-container-build, armor-translator, mac-on-arm-linux, debug-stacked-runtimes, reverse-engineering) |
| `.devcontainer/` | low-permission devcontainer (see `docs/devcontainer.md`) |

## Projects

`projects.json` + `install.py` replace submodules. `./install.py` is idempotent and
never deletes or resets an existing clone:

```bash
./install.py --list                  # manifest + status
./install.py --only armor,armada     # subset
./install.py --update                # fetch + fast-forward clean checkouts
./install.py --ssh                   # use git@github.com: URLs
./install.py --workspace             # write a multi-root armada-tools.code-workspace
```

| Project | What it is | Default branch | Used by |
| --- | --- | --- | --- |
| `armada` | Armada OS packages/image | `a8xx-hybrid-autotune` | `docs/plans/armor*.md`, per-title tweaks |
| `armor` | x86-64/i386 → AArch64 translator | `odin3-benchmarks` | `tools/build/armor-build.sh`, `armor-translator` skill |
| `machlator` | macOS arm64 games on ARM64 Linux | `upstream-main` (tracks `upstream/main`) | `workstreams/machlator/tools/` |
| `vela` | NPU upscaling / FSR 4 | `pr-vela-vk-handback` | Vela plans/bug reports |
| `gamescope`, `mangohud` | reference only | default | overlay work notes |
| `mesa` | reference only (large, opt-in) | default | Turnip/Mesa work |

Fork projects get `origin` = our fork and `upstream` = the upstream repo, so `git
push` goes to the fork and PRs target upstream. VS Code shows each clone as its own
repository (`.vscode/settings.json`).

## Documentation

- `docs/getting-started.md` — first clone, devcontainer, first commands
- `docs/devcontainer.md` — what is in the image, permission footprint, opt-in Docker/Podman
- `docs/devices.md` — connecting to a handheld, SSH/Tailscale, backup/restore, btrfs SD cards
- `docs/projects.md` — project-by-project notes and build entry points
- `docs/tools.md` — one-line index of every tool
- `docs/workflows.md` — capture, benchmark, crash-triage and build loops
- `docs/safety.md` — which commands mutate a device
- `docs/benchmarks.md` — recorded results
- `docs/plans/`, `docs/reports/`, `docs/bug-reports/` — the research record
- `AGENTS.md` — canonical instructions for AI agents (also a good human summary);
  skills in `.clinerules/skills/` (also visible as `.kilo/skills/`; `CLAUDE.md` and
  `.github/copilot-instructions.md` point at `AGENTS.md`)

## License

GPL-3.0 (see `LICENSE`). The toolbox is built on GPL-3.0 Armor/Vela, GPL Armada and
MIT Machlator; patches in `workstreams/` are our own work. No third-party binaries are
redistributed.
