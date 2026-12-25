# Contributing

Thanks for helping! This is a small toolbox repo — issues and PRs for tools, docs
and skills are welcome.

## Ground rules

- License: **GPL-3.0** (new files are covered by the repo `LICENSE`).
- No third-party binaries, game assets, vendor SDKs or cloned repositories in git.
  `projects/` and `artifacts/` are ignored; patch files are plain text.
- **No PII:** no Steam account IDs / SteamID64 / login names / emails / real home
  paths in code, docs, commits or captures. Run `tools/check-no-pii.sh` (part of
  `just test`).
- Devices are shared: device-mutating tools must be explicit, documented in
  `docs/safety.md`, and safe by default (dry-run/status first).

## Style

- Shell: `bash`, `set -euo pipefail`, clean under
  `shellcheck --severity=warning`.
- Python: standard library only (unless clearly justified), formatted normally,
  parseable by `python3 -m ast`.
- One tool = one purpose; add it to `docs/tools.md` and, if it belongs to a
  workflow, to the owning skill in `.clinerules/skills/`.
- Scripts resolve a project as `${PROJECTS_DIR:-<repo>/projects}/<name>`; outputs go
  under `artifacts/`; long-lived docs under `docs/`.
- Commit messages: short lowercase summaries.

## Before you send a PR

```bash
just test            # PII, shellcheck, python syntax, manifest checks
```

- Device-dependent changes: describe the device/OS/build you tested on and paste the
  relevant `artifacts/` output (redacted).
- Benchmark claims: follow the `benchmarking` skill and add the record to
  `docs/benchmarks.md` (best and median, same build/checksum, AB/BA order).
- Moving files? Update path references and run the sweep in `docs/troubleshooting.md`.

## AI-assisted contributions

Most of this repo was written with AI coding agents. `AGENTS.md` is the canonical
instruction file; `.clinerules/skills/` holds the domain procedures. If you use
another agent, `CLAUDE.md` and `.github/copilot-instructions.md` point to the same
file.
