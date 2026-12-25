# Devices

The toolbox targets ARM64 Linux handhelds running **Armada OS** (AYN Odin 3 with
Snapdragon 8 Elite / Adreno 830 is the reference device). Everything talks to the
device over SSH; nothing needs to be installed on it.

## Connecting

- Default host: `odin3` (override with `TARGET_HOST=user@host` or an entry in
  `~/.ssh/config`). `TARGET_USER` is only needed when your `~/.ssh/config` does not
  set it; `TARGET_SSH_OPTS` overrides the ssh flags (batch mode, 10 s connect,
  ControlMaster socket under `/tmp`, no TTY).
- `TARGET_LOCAL=1` runs the "remote" half of `tools/device/target/target.sh` in this
  container instead of over ssh — useful for testing the harness itself.
- The author reaches `odin3` through Tailscale SSH/MagicDNS; in the devcontainer
  `--network=host` makes that resolve. On a LAN use `TARGET_HOST=armada@192.168.x.y`.

The generic harness is `tools/device/target/target.sh`:

```bash
tools/device/target/target.sh check [APPID]        # read-only environment facts
tools/device/target/target.sh provision-java       # pinned ARM64 Temurin 17 JRE
tools/device/target/target.sh push  <local> [remote]
tools/device/target/target.sh pull  <remote> <local>
tools/device/target/target.sh script <local-script> [args...]
tools/device/target/target.sh exec [--timeout N] [--workdir DIR] -- <cmd...>
tools/device/target/target.sh shell
tools/device/target/target.sh logs
```

`script` streams a local script over `ssh … bash -s`, so there is no install step on
the device; it forwards `SIM_*`, `GAME_*`, `NATIVIZER_*`, `JAVA_RUNTIME_ROOT`,
`ARMOR_*`, etc. (`TARGET_FORWARD_ENV` overrides the list) and returns its exit code.
Every run lands under `artifacts/target/<UTC>-<command>/`.

## Device rules

- **No package installs on the device.** `/usr` is immutable (rpm-ostree) and there
  is no compiler or gdb. Builds happen in a podman container against `$HOME` — see
  the `target-container-build` skill.
- **Keep big trees and logs off `/tmp`** (tmpfs on the device); use `$HOME`.
- **Long runs**: start them detached with `systemd-run --user --collect` so they
  survive the ssh session (logind kills the session scope).
- **Power profile**: benchmarks run under the Performance profile and restore
  Balanced afterwards; note the profile in every record.
- **/proc naming pitfalls**: the game process may rename its main thread (`comm`), so
  find it by `args`/`maps`, not `pgrep -x`.

## Backup and restore

`tools/device/backup/` backs up a device's non-Steam state to the SD card
(`<SD>/odin3-backup/`) and restores it after a reinstall:

```bash
tools/device/backup/odin3-backup.sh backup
tools/device/backup/odin3-backup.sh status --verify
tools/device/backup/odin3-backup.sh restore --dry-run
tools/device/backup/odin3-backup.sh restore
```

It covers `/etc/armada` config, sudoers, SSH host keys, Tailscale node state, Wi-Fi
profiles, the Vela NPU extension, homebrew plugins, Machlator dev tool and home
config; Steam/games are not included. See `tools/device/backup/README.md` for the
full runbook and the groups (`--help`). The backup directory contains secrets —
keep it private.

## SD card as a btrfs Steam library

Armada's stock automount only accepts ext4. `tools/device/armada-btrfs.sh` (run on
the device, sudo self-elevating) turns the SD card into a btrfs (zstd:3) Steam library
and installs a generic udev/systemd mounter under `/etc/armada/`:

```bash
scp tools/device/armada-btrfs.sh armada@odin3:
ssh -t armada@odin3 '~/armada-btrfs.sh'        # asks before formatting a non-btrfs card
```

Reasons for the mount options and btrfs choices: `docs/reports/btrfs.md`.
**This formats the card when it is not already btrfs** — see `docs/safety.md`.

## X11 and core-dump helpers

`tools/device/xfocus.py`, `xgrab.py`, `xinput.py`, `xshot.py` talk to the device's
X server from the workstation; `tools/device/core-dump-map.py` and
`core-notes-analysis.py` read ELF core dumps (aarch64) and map offsets to modules.
