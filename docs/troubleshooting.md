# Troubleshooting

## SSH / the device

| Symptom | Fix |
| --- | --- |
| `ssh odin3` fails to resolve in the devcontainer | `--network=host` is needed for Tailscale MagicDNS; or set `TARGET_HOST=armada@<lan-ip>`; check the host's `~/.ssh/config` (mounted read-only). |
| `Host key verification failed` | Add the key to the host's `~/.ssh/known_hosts`, or pass `TARGET_SSH_OPTS='-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -T'`. |
| `Permission denied (publickey)` | The container mounts `~/.ssh` read-only; make sure the key exists on the host and has mode 600/400. Or use an SSH agent mount (docs/devcontainer.md). |
| First connection hangs ~15 s | Normal on wifi handhelds; the `ControlMaster` socket in `/tmp` makes later calls instant. |
| Command dies when the ssh session ends | Start long runs with `systemd-run --user --collect ...` (logind kills the ssh scope). |

## Devcontainer

| Symptom | Fix |
| --- | --- |
| `docker: command not found` / `podman: command not found` from `build-machlator.sh` or `build-vela-fsr4.sh` | Expected: the default container has no runtime. See "Optional: container builds" in `docs/devcontainer.md`. |
| Files owned by root / wrong ownership (Podman) | Add `--userns=keep-id:uid=1000,gid=1000` to `runArgs` (Podman only). |
| `git push` asks for a password | Run `gh auth login` in the container (post-create configured the `gh` credential helper), or use `./install.py --ssh` with a mounted key. |
| `gh auth login` missing `gh` | `gh` is installed by the image (pinned release, `docs/devcontainer.md`); rebuild the container (`Dev Containers: Rebuild Container`) and check `gh --version`. |

## Projects / git

| Symptom | Fix |
| --- | --- |
| `projects/armor is missing` from `armor-build.sh` | `./install.py --only armor` |
| VS Code does not show `projects/<name>` as a repo | Check `.vscode/settings.json` (`git.repositoryScanMaxDepth: 3`) and reload the window; `git.autoRepositoryDetection` must be true. |
| A branch in a clone is not on a remote | Local-only branches are not recreated by a fresh clone; push them from the clone that has them (`git push -u origin <branch>`) or keep the clone. |
| Machlator build complains about patches / base | Refresh `projects/machlator` `upstream-main` from `upstream/main` first (docs/projects.md). |

## Running tools

| Symptom | Fix |
| --- | --- |
| `just test` fails on `projects.json`/installer | `python3 -m json.tool projects.json`; run `./install.py --dry-run` to see the plan. |
| `shellcheck` or `pii` failure | Fix the reported file; never suppress the PII guard. |
| `perf_capture.py` says "no active session" | Run `start --app "<Game>"` first; state lives on the device (`~/nativizer/perf/...` for the nativizer flavor of the session id). |
| `perf_capture.py` can't read debugfs | The target helper uses `sudo -n`; a device without passwordless sudo simply has fewer DPU fields in the report. |
| `target.sh check` says target did not finish | Run `TARGET_LOCAL=1 tools/device/target/target.sh check` to verify the harness; otherwise check ssh access and `~/.ssh`. |

## Finding things

- Stale paths after the move from nativizer: `rg -n 'mac-experiment/|assets/vela|tools/odin3-backup|tools/perf_capture|tools/factorio_bench' .`
- Device state naming pitfall: processes may rename their main thread, so `pgrep -x`
  can miss them — find by `args`/`maps`.
- `pkill -f` can match its own shell command; check with `pgrep -af` first.
