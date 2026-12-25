# Getting started

## Prerequisites

- **Git** and **Python 3** (stdlib only; no pip packages needed for the tools).
- For the full toolchain: **VS Code + Docker or Podman** to open `.devcontainer/`
  (see `docs/devcontainer.md`), or a plain Linux machine with the packages listed
  there (`git`, `openssh-client`, `rsync`, `jq`, `ripgrep`, `shellcheck`, `just`,
  `python3`, `clang/llvm/lld`, `binutils`, `gdb-multiarch`, `radare2`, `rustup`).
- A handheld to run things on (optional): default SSH host `odin3`, override with
  `TARGET_HOST=user@host`. Nothing here needs the device for `just test`.

## 1. Clone and open

```bash
git clone https://github.com/geeksville/armada-tools
cd armada-tools
code .            # then: "Reopen in Container"
```

The devcontainer is deliberately low-permission (see `docs/devcontainer.md`). If you
do not use VS Code, run the same commands in any shell.

## 2. Check the repo

```bash
just test          # PII guard, shellcheck, python syntax, manifest/installer checks
```

`just test` needs no device, no network and no container runtime.

## 3. Clone the projects you will work on

```bash
./install.py --list          # shows the manifest and clone status
./install.py                 # clones projects/{armada,armor,machlator,vela,gamescope,mangohud}
./install.py --only mesa     # optional large reference clone (mesa)
```

`projects/` is git-ignored. Each clone is a normal git repo: commit there, push
branches to `origin` (our fork), PR against `upstream`. See `docs/projects.md`.

## 4. First read-only commands

```bash
just target check                              # environment facts from the device
TARGET_LOCAL=1 just target check               # same, but about this container
python3 tools/capture/perf_capture.py resolve --app "Stray"   # find a Steam app on the device
tools/device/backup/odin3-backup.sh status --verify           # device backup state (read-only)
tools/device/armada-btrfs.sh --dry-run                        # what the SD-card tool would do
```

Device-mutating tools are listed in `docs/safety.md`; read it before using them.

## 5. Where things go

| What | Where |
| --- | --- |
| Build/run outputs, captures, target logs | `artifacts/` (git-ignored) |
| Cloned repositories | `projects/` (git-ignored) |
| Long-lived plans / reports / bug reports | `docs/plans/`, `docs/reports/`, `docs/bug-reports/` |
| Benchmark results | `docs/benchmarks.md` |

## Next steps

- `docs/workflows.md` for the common loops (perf capture, benchmarking, crash
  triage, on-device container builds).
- `.clinerules/skills/` for the detailed procedure of each domain (the skill table
  is in `AGENTS.md`).
