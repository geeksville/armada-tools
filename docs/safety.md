# Safety

Most tools here are read-only against a device. The ones below **change** it; read
the linked doc/skill, prefer a `--dry-run` or `status`, and back up first.

| Tool | What it changes | Before you run |
| --- | --- | --- |
| `tools/device/armada-btrfs.sh` | **Formats** a non-btrfs SD card as GPT+btrfs (after a prompt), writes Steam volume metadata, installs `/etc/armada/sd-btrfs-mount.sh` + `/etc/udev/rules.d/99-zz-armada-sd-btrfs.rules` (sudo) | `--dry-run` first; copy anything you care about off the card; docs/devices.md |
| `tools/device/backup/odin3-backup.sh backup` | Writes a backup (secrets: ssh host keys, Tailscale state, Wi-Fi PSK, password hash) under `<SD>/odin3-backup/` | keep the backup directory private (0700 root, 0600 tars) |
| `tools/device/backup/odin3-backup.sh restore` / `uninstall` | Restores `/etc`, sudoers, SSH host keys, Tailscale state, Wi-Fi profiles, NPU extension, homebrew plugins, home config; may change armada's password hash; enables services; `--keep-password` avoids the hash change | `restore --dry-run` first; read `tools/device/backup/README.md` |
| `tools/device/target/target.sh provision-java` | Downloads a pinned Temurin JRE into `~/.local/share/.../runtimes/` (default armada-tools dir; `JAVA_RUNTIME_ROOT` overrides) | network + disk on the device |
| `tools/device/target/target.sh push --delete` | rsync `--delete` of the destination directory on the device | check the destination path |
| `tools/bench/factorio_bench.py` | For the `armor` engines it copies the Armor DLLs into the game prefix's `system32` (backup kept) and rewrites the prefix's `HKLM\Software\Microsoft\Wow64\{amd64,x86}` registry values; restores `fex` state afterwards | it is prefix-local, but read `--help` and the Class C section in the benchmark skill |
| `tools/build/*` (device container builds) | Builds in a podman container against `$HOME` trees; producing/installing a library may replace files in `$HOME` build dirs or `compatibilitytools.d` (scripts keep backups where needed) | read the `target-container-build` skill; never touch `/usr` |
| `tools/capture/perf_capture.py start/stop` | Launches the game via Steam and starts/stops a logger; reads debugfs via `sudo -n` where needed | game left running after `stop` |
| `workstreams/machlator/tools/* --install` | Copies a built binary into `~/.local/share/Steam/compatibilitytools.d/` on `MAC_HOST` | does not touch the installed Armada packages |

## Never

- Never install packages on the handheld or on the developer host.
- Never run `format`/`restore`/`uninstall` style tools on a device you do not own or
  have not backed up.
- Never commit captures or backups: they contain Steam identifiers, tokens or
  secrets (`.clinerules/privacy-rules.md`, `tools/check-no-pii.sh`).
- Never write inside `steamapps/common/<game>` from a tool; patches stick to prefix
  state or `$HOME`/XDG dirs.

## Good practice

- Prefer read-only checks first: `target check`, `backup status --verify`,
  `armada-btrfs.sh --dry-run`, `perf_capture.py status`.
- Put the device on the same power profile for before/after comparisons and restore
  it (usually Balanced) afterwards.
- Long device runs: `systemd-run --user --collect` so they survive ssh disconnects.
