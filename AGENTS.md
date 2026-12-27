# AGENTS.md — instructions for AI coding agents (and humans)

`armada-tools` is a shared toolbox for ARM64/Armada handheld development: device
operations, profiling/benchmarking, translator and driver build tooling, and a body
of worked-on skills. It works on other repositories (`projects/`) without vendoring
them and without git submodules.

This file is the canonical agent entry point. `CLAUDE.md`, `.github/copilot-instructions.md`,
`.clinerules/` and `.kilo` all point here or mirror it.

## Hard rules

- **Privacy:** never write Steam account IDs / SteamID64 / login names / host paths /
  emails into docs, commits or captures. Redact at capture time; run
  `tools/check-no-pii.sh` before committing (see `.clinerules/privacy-rules.md`).
- **No package installs on the host** (the developer's machine) and **never install
  packages on the handheld**: the device's `/usr` is immutable (rpm-ostree); builds on
  the device happen in a podman container against `$HOME` (see the
  `target-container-build` skill). Inside the devcontainer, `sudo apt-get install -y`
  for a one-off investigation is fine; durable tools belong in `.devcontainer/Dockerfile`.
- **Devices are shared and easy to break.** Anything that formats storage, writes to
  `/etc`, restarts services or reboots is destructive: ask first, prefer read-only
  checks, back up with `tools/device/backup/` before touching a device. See
  `docs/safety.md`.
- **Don't commit third-party binaries, game assets, or cloned repos.** `projects/` and
  `artifacts/` are git-ignored; patch files and scripts are plain text.
- **Git:** short lowercase commit summaries. Do not push, open PRs or rewrite
  published history unless the human explicitly asks; upstream PRs are drafted in the
  conversation. `gh` is authenticated as a real person.
- **No upstream PR churn** from working in `projects/*`: commit on a branch, push WIP
  branches to `origin` (the fork) when asked, and keep patches as `git format-patch`
  files under `workstreams/<name>/patches/`.

## Layout

```text
tools/device/       SSH harness (tools/device/target), backup, btrfs SD card, X11 helpers
tools/build/        armor-build, armada-proton/fex/wine/mesa build+instrument scripts
tools/capture/      perf_capture.py (+ remote helper) — generic Steam-game capture
tools/bench/        factorio_bench.py — Factorio translator/simulation benchmark
tools/scratch/      one-off investigation scripts (kept; README.md indexes them)
tools/probes/       probe experiments: fex-cpu-probe, NetworkingProbe/SteamInitProbe, inspect-steam-game.sh
tools/investigations/eden/  Eden Crafters crash-capture evidence scripts
workstreams/        research + exported patches for machlator, turnip-ai
projects/           cloned repos: armada, armor, machlator, vela (+ reference clones)
docs/               human docs + docs/{plans,reports,bug-reports} research record
.clinerules/        Cline rules + skills/ (canonical skill location, plain Markdown)
.devcontainer/      low-permission shared devcontainer (see docs/devcontainer.md)
install.py, projects.json  clone/update projects/ (no submodules)
```

## Skills — read the relevant one first

| Skill | Use when |
| --- | --- |
| `.clinerules/skills/benchmarking/SKILL.md` | comparing translators/runtimes (Class B CLI compute, Class C Factorio; Class A protocol lives in the nativizer repo) and recording results in `docs/benchmarks.md` |
| `.clinerules/skills/perf-capture/SKILL.md` | collecting performance data on a Steam game on the device (start/snapshot/stop, report) |
| `.clinerules/skills/debug-stacked-runtimes/SKILL.md` | deciding which layer owns a failure (game / Wine / FEX / driver / compositor) |
| `.clinerules/skills/target-container-build/SKILL.md` | building/patching/instrumenting a system library on the device in a podman container |
| `.clinerules/skills/mac-on-arm-linux/SKILL.md` | Machlator: macOS arm64 games on ARM64 Linux, patches, debugging |
| `.clinerules/skills/asterwake-debug/SKILL.md` | Asterwake: bare Linux build, Steam Game Mode launching, DM_KEYS/DM_CTL/DM_LOG, NPU fallback testing, Vulkan/Turnip debugging |
| `.clinerules/skills/armor-translator/SKILL.md` | Armor translator: build, prefix swap, diagnostics, optimization rules |
| `.clinerules/skills/reverse-engineering/SKILL.md` | reimplementing or stubbing a vendor native, JNI/probes |

The skills are plain Markdown with scripts beside them; any agent can read them.
Other agent tools (Claude Code via `CLAUDE.md`, GitHub Copilot via
`.github/copilot-instructions.md`, Codex/Cursor/Gemini via `AGENTS.md`) all resolve to
this file, and the skills live at the same `.clinerules/skills/` path.

## Projects (`projects/`)

- `./install.py` clones/updates the repos in `projects.json` into `projects/<name>`
  (`kind: fork` gets `origin` = fork and `upstream` = upstream; `--ssh`, `--only`,
  `--update`, `--dry-run`, `--workspace`, `--list`).
- Scripts resolve a project via `PROJECTS_DIR` (default `<repo>/projects`) then
  `$PROJECTS_DIR/<name>` — never hard-code a checkout path.
- Branch conventions: work on a branch in `projects/<name>`, push WIP/PR branches to
  `origin`, PR against `upstream`, never commit on a detached HEAD. Pins/bases live in
  the relevant skill.
- VS Code shows each clone as its own repo (`git.repositoryScanMaxDepth: 3` in
  `.vscode/settings.json`); `./install.py --workspace` can also write a multi-root
  `.code-workspace`.

## Tool conventions

- Python: **stdlib only** unless documented; `python3 -m ast` parsed by `just test`.
- Shell: `bash`, `set -euo pipefail`, `shellcheck --severity=warning` clean.
- Outputs go under `artifacts/` (git-ignored); long-lived docs under `docs/`.
- Device tools talk SSH (`TARGET_HOST`, default `odin3`; `TARGET_LOCAL=1` runs the
  "remote" side here). Generic harness: `tools/device/target/target.sh`
  (`check`, `provision-java`, `push`, `pull`, `script`, `exec`, `shell`, `logs`).
- Markdown docs: keep paths accurate; after moving files run a path sweep
  (`rg -n 'projects/|tools/|docs/'`).

## Recording results

- Benchmark records: `docs/benchmarks.md` (Classes B/C; format at the bottom of the
  file). Raw runs stay in git-ignored `artifacts/`.
- Plans: `docs/plans/`; writeups: `docs/reports/`; bug reports: `docs/bug-reports/`.
- Keep workflow state short in `.clinerules/activeContext.md` (per workstream, not a
  session log).

## Common commands

```bash
just test                         # PII, shellcheck, python AST, manifest checks
just projects                     # manifest + clone status
./install.py                      # clone/refresh projects/
just target check                 # read-only device facts
python3 tools/capture/perf_capture.py start --app "Stray"
just armor-build                  # cross-build Armor from projects/armor
```

