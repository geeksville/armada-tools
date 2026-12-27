# armada-tools -- everyday development tasks.
#
# Everything here runs inside the repo devcontainer (`.devcontainer/`), which
# ships the pinned toolchain and `just` itself; see `docs/devcontainer.md`.
# Recipes run with the repo root as their working directory.
#
#   just                  list the recipes
#   just test             everything that needs no device and no network
#   just projects         show the project manifest and clone status
#   just projects-install clone/refresh the project repositories
#   just target-check     read-only facts from the device (TARGET_HOST=odin3)
#   just armor-build      cross-build Armor (projects/armor -> artifacts/armor-build)

set shell := ["bash", "-euo", "pipefail", "-c"]

target_bin := "tools/device/target/target.sh"

[doc('List the available recipes')]
default:
    @just --list

# --- Project clones ------------------------------------------------------------

[doc('Show projects.json and clone status')]
projects:
    ./install.py --list

[doc('Clone/refresh the project repositories into projects/')]
projects-install:
    ./install.py

[doc('Fetch and fast-forward clean project checkouts')]
projects-update:
    ./install.py --update

# --- Static checks (no device, no network) ------------------------------------

[doc('PII guard, shellcheck, python syntax, manifest/installer checks')]
test:
    tools/check-no-pii.sh
    shellcheck --severity=warning \
      tools/device/armada-btrfs.sh \
      tools/device/backup/odin3-backup.sh \
      tools/device/target/target.sh \
      tools/device/target/remote/*.sh \
      tools/build/*.sh \
      tools/probes/inspect-steam-game.sh \
      workstreams/machlator/tools/*.sh \
      workstreams/banananative/tools/*.sh \
      workstreams/asterwake/tools/*.sh \
      workstreams/turnip-ai/scripts/*.sh \
      .clinerules/skills/*/scripts/*.sh \
      .devcontainer/post-create.sh
    awk '/<<.MOUNTER_EOF./{f=1;next} /^MOUNTER_EOF$/{f=0} f' tools/device/armada-btrfs.sh > /tmp/sd-btrfs-mount.sh && shellcheck --severity=warning /tmp/sd-btrfs-mount.sh
    python3 -c 'import ast, pathlib, sys; [ast.parse(p.read_text(), filename=str(p)) for p in map(pathlib.Path, sys.argv[1:])]' \
      install.py \
      tools/build/*.py \
      tools/capture/*.py \
      tools/bench/*.py \
      tools/device/*.py \
      tools/device/backup/*.py \
      workstreams/machlator/tools/*.py \
      .clinerules/skills/*/scripts/*.py
    python3 -m json.tool projects.json >/dev/null
    python3 -m json.tool .vscode/settings.json >/dev/null
    ./install.py --list >/dev/null
    tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT; \
    ./install.py --only armor --projects-dir "$tmp" --dry-run >/dev/null

# --- Tool shortcuts ------------------------------------------------------------

[doc('Run the device target harness (just target check | exec -- uname -a)')]
target *args:
    {{target_bin}} {{args}}

[doc('Cross-build Armor (projects/armor) into artifacts/armor-build/<sha>/')]
armor-build *args:
    tools/build/armor-build.sh {{args}}

[doc('Generic Steam-game perf capture (start|status|snapshot|stop)')]
perf *args:
    python3 tools/capture/perf_capture.py {{args}}

[doc('Factorio translator/simulation benchmark (Class C)')]
factorio-bench *args:
    python3 tools/bench/factorio_bench.py {{args}}

[doc('Device backup/restore on the handheld (status | backup | restore)')]
backup *args:
    tools/device/backup/odin3-backup.sh {{args}}

[doc('Make an SD card a btrfs Steam library (run on the device)')]
btrfs *args:
    tools/device/armada-btrfs.sh {{args}}
