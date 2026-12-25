# Devcontainer

`.devcontainer/` is a small, shared image with a deliberately small permission
footprint. It is built for people who just want to clone the repo, run the tools and
reach a handheld over SSH — no privileged mode, no X11/audio, no Steam, no Java.

Base image: **`mcr.microsoft.com/devcontainers/base:resolute`** — Ubuntu 26.04 LTS
from the devcontainers family (previously `noble` / 24.04). It keeps the non-root
`vscode` user, sudo and devcontainer feature support, and is multi-arch (amd64/arm64).

## What is in the image

| Tool | Why |
| --- | --- |
| `git`, `openssh-client`, `rsync`, `jq`, `ripgrep`, `file`, `less`, `unzip`, `curl`, `wget`, `gnupg` | repo + device tooling |
| `shellcheck` | `just test` |
| `python3` (+ `pip`, `venv`) | stdlib tools and throw-away scripts |
| `just` **1.59.0** (pinned upstream musl release, checksum-verified) | repo `Justfile` |
| `gh` **2.108.0** (pinned official release, multi-arch, checksum-verified) | GitHub CLI, git credential helper, `./install.py --ssh` |
| `clang`, `llvm`, `lld`, `binutils`, `gdb-multiarch`, `radare2` | Armor ARM64EC object + PE checks, ELF/AArch64 core symbolization, reverse-engineering skill |
| `rustup`: default **1.99.1**, `rustfmt`/`clippy`/`rust-analyzer`, targets `aarch64-unknown-linux-musl`, `aarch64-pc-windows-msvc`, `arm64ec-pc-windows-msvc` | `tools/build/armor-build.sh` (Armor pins 1.99.1 in `rust-toolchain.toml`; rustup auto-installs other toolchains a project asks for) |
| optional | `capstone` (`pip install --user capstone`) for Mach-O disassembly helpers |

Not included on purpose: Temurin JDK/Gradle, Steam, MangoHud, X11/GL/Wayland/ALSA
libraries, `qemu`, the aarch64 GCC cross toolchain (Armor uses `rust-lld` + `clang`).
If a tool needs one, add a commented line to the Dockerfile and this doc.

## Permissions

| Setting | Value | Why |
| --- | --- | --- |
| `runArgs` | `--network=host` | so `ssh odin3` resolves via the host's Tailscale MagicDNS (`systemd-resolved`'s stub is unreachable from a bridge network). Remove it if you use LAN IPs and set `TARGET_HOST=user@192.168.x.y` instead. |
| mounts | `~/.ssh` → `/home/vscode/.ssh` **read-only** | device tools and git-over-SSH use your keys; nothing is written into host `~/.ssh` (ssh ControlMaster sockets go to `/tmp`) |
| not used | `--privileged`, `--ipc=host`, `--pid=host`, `seccomp=unconfined`, `label=disable`, `--userns=keep-id`, X11/audio/dbus mounts, host gitconfig | none of the tools need them |
| git identity | not imported | set `git config --global user.name/user.email` in the container; `gh` credential helper is configured by post-create |

Notes:

- **Podman on Linux:** if file ownership looks wrong, add
  `"--userns=keep-id:uid=1000,gid=1000"` to `runArgs` (Podman only — do not add it
  when you use Docker).
- **No SSH keys mounted?** Remove the mount and either mount your agent
  (`"source=${localEnv:SSH_AUTH_SOCK},target=/tmp/ssh-agent.sock,type=bind"` with
  `remoteEnv.SSH_AUTH_SOCK=/tmp/ssh-agent.sock`) or use Tailscale SSH from the host.
- **Unknown host key:** `TARGET_SSH_OPTS` uses batch mode. Add the host key to the
  host's `~/.ssh/known_hosts`, or pass
  `TARGET_SSH_OPTS='-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -T'`.

## Optional: container builds (Docker/Podman opt-in)

Two workstream scripts build inside a container image and need a container runtime
available **inside** the devcontainer:

- `workstreams/machlator/tools/build-machlator.sh` (upstream's `machlator-linux-cross` image)
- `workstreams/machlator/tools/build-vela-fsr4.sh` (`ubuntu:24.04` + aarch64 cross tools)

The default devcontainer has no runtime. Pick one:

1. **Host Docker/Podman socket** — add to `mounts` in `devcontainer.json`:

   ```jsonc
   "source=/var/run/docker.sock,target=/var/run/docker.sock,type=bind"
   ```

   (For rootless Podman use the user socket, e.g.
   `${localEnv:XDG_RUNTIME_DIR}/podman/podman.sock`, and point `DOCKER`/`DOCKER_HOST`
   at it. The scripts read `DOCKER=`.)

2. **Rootless Podman inside the container** — add to `runArgs`:
   `"--privileged"`, `"--userns=keep-id:uid=1000,gid=1000"` (and Podman's
   `--device /dev/fuse`/`--security-opt label=disable` if your host needs them).

Everything else works without a runtime.

## Rebuild checklist (after changing the image)

1. `Dev Containers: Rebuild Container`.
2. In the container: `just test` passes.
3. `./install.py --list` works; `./install.py --only armor --dry-run` prints a plan.
4. `git -C projects/armada status` works after a clone.
5. `ssh -o BatchMode=yes odin3 true` (or your `TARGET_HOST`) works.
6. `rustc --version` is `1.99.1`; `rustup target list --installed` has the three
   Armor targets; `just armor-build` starts compiling.
