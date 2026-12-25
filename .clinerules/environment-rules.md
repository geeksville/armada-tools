# Environment Rules (read before running any command)

## Work in the devcontainer

The development environment is this repo's **devcontainer** (`.devcontainer/`). It
carries the shared toolchain (see `docs/devcontainer.md`): git/ssh/rsync/jq/ripgrep,
shellcheck, python3 (+pip/venv), `just`, clang/LLVM/lld, binutils/gdb-multiarch,
radare2, and rustup with toolchain 1.99.1 plus the ARM64/ARM64EC targets. A shell
inside it usually shows `REMOTE_CONTAINERS=true`.

Run builds and tests directly in the container:

```bash
just test                                   # PII, shellcheck, python AST, manifest
./install.py                                # clone/update projects/
tools/device/target/target.sh check         # TARGET_LOCAL=1 runs it here
tools/build/armor-build.sh                  # cross-build Armor (projects/armor)
```

Inside the container, installing a throw-away Ubuntu dev tool with
`sudo apt-get install -y ...` is acceptable for an investigation. Anything a build
or test depends on must be added to `.devcontainer/Dockerfile` and `docs/devcontainer.md`.
Do not attempt to install packages on the **host** or on the **handheld**.

## Permissions are deliberately small

The devcontainer does not run `--privileged`, does not share host PID/IPC, and does
not override seccomp. The only host shares are `--network=host` (so `ssh <device>`
resolves via Tailscale MagicDNS) and `~/.ssh` read-only (keys/config/known_hosts).
Container builds (Machlator/Vela via `docker`/`podman`) are opt-in — see
`docs/devcontainer.md`; do not add a Docker socket or `--privileged` to the default
config.

## python3 is fair game for throw-away scripts

Python 3 is in the image for parsing/glue/analysis. Write one-off scripts anywhere
under `/tmp` and run them directly. The system Python is externally managed (PEP 668):
install third-party packages into a venv (`python3 -m venv /tmp/venv && /tmp/venv/bin/pip install ...`).
Real tools belong in `tools/` (stdlib-only, committed, indexed in `docs/tools.md`).

## The handheld is not a build box

The ARM64 device (default host `odin3`) has **no compiler and no gdb** and an
immutable `/usr` (Armada OS / rpm-ostree). Never `dnf`/`apt` install on the device.
On-device builds happen in a podman container against a persistent `$HOME` tree
(`target-container-build` skill); artifacts are loaded with `LD_LIBRARY_PATH` or copied
into place, never by replacing `/usr` files.

Device access:

- `TARGET_HOST` (default `odin3`), `TARGET_USER`, `TARGET_SSH_OPTS`, `TARGET_LOCAL=1`.
- `tools/device/target/target.sh` is the generic SSH harness (`check`, `provision-java`,
  `push`, `pull`, `script`, `exec`, `shell`, `logs`); everything it runs lands in
  `artifacts/target/<UTC>-<command>/`.
- ControlMaster sockets live under `/tmp` (`~/.ssh` is read-only in the container).
- Device paths described in docs use `$HOME`-relative paths like `~/armor/...`; keep
  logs and big trees off `/tmp` (tmpfs) on the device.

## Never mutate the host

The developer's machine is effectively read-only for package management (rpm-ostree).
Do not install rpms/debs there, and do not ask the human to. Do not run destructive
device commands without asking; see `docs/safety.md`.

## Docker / Podman (opt-in)

A few build scripts (`workstreams/machlator/tools/build-machlator.sh`,
`build-vela-fsr4.sh`) need a container runtime. The default devcontainer has none:
`docs/devcontainer.md` shows how to mount a Docker socket or run rootless Podman if
you want those flows. Without it they fail with "docker/podman not found" — that is
expected, not a bug to work around by installing a runtime on the host.
