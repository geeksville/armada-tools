#!/usr/bin/env bash
# Asterwake's aarch64 Linux host, built and run bare (no AppImage) on the device.
#
# The device gets the tree at ~/asterwake/src (upstream main + this clone's own diff),
# builds it in a podman container there, and runs the assembled AppDir directly - no
# AppImage runtime. Asterwake compiles one host per game, so name the games to build
# (ASTERWAKE_IDS; default 0400C3F00006E000, Mario Kart World).
#
#   asterwake-bare.sh sync                 device tree to upstream main + this clone's diff
#                                         (keeps linux/build)
#   asterwake-bare.sh build [--detach]     build SDL3, the hosts and the AppDir in the container
#   asterwake-bare.sh status               build unit state + last lines of the log
#   asterwake-bare.sh logs [-f] [pack]     the build log (~/asterwake/build.log), or ~/asterwake/pack.log
#   asterwake-bare.sh selftest [ID]        the host's Vulkan self-test (no game needed)
#   asterwake-bare.sh games                prepared packs found (the picker's list)
#   asterwake-bare.sh prepare [--detach] <game.nup> [packer options]   pack a dump (in the container)
#   asterwake-bare.sh xlate-lib            build the translator library (packing on every core)
#   asterwake-bare.sh run <pack folder> [game file]   play a prepared pack
#   asterwake-bare.sh install              KDE desktop entries for the picker and the packs
#
# Env: ASTERWAKE_HOST (odin3), ASTERWAKE_WORK (~/asterwake on the device), ASTERWAKE_IDS
# (title IDs to build), ASTERWAKE_IMAGE (asterwake-build:24.04), ASTERWAKE_SSH_OPTS (default
# TARGET_SSH_OPTS or batch mode + a ControlMaster socket under /tmp), JOBS.
# Needs ./install.py to have cloned asterwake into projects/.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); exp=$(cd "$here/.." && pwd); repo=$(cd "$exp/../.." && pwd)
projects=${PROJECTS_DIR:-$repo/projects}
up=$projects/asterwake
host=${ASTERWAKE_HOST:-${TARGET_HOST:-odin3}}
image=${ASTERWAKE_IMAGE:-asterwake-build:24.04}
unit=${ASTERWAKE_UNIT:-asterwake-build}
pack_unit=${ASTERWAKE_PACK_UNIT:-asterwake-pack}
read -r -a ssh_opts <<< "${ASTERWAKE_SSH_OPTS:-${TARGET_SSH_OPTS:--o BatchMode=yes -o ConnectTimeout=10 -o ControlMaster=auto -o ControlPath=${TMPDIR:-/tmp}/asterwake-ssh-%C -o ControlPersist=120 -T}}"
ssh_() { ssh "${ssh_opts[@]}" "$host" "$@"; }
die() { echo "asterwake-bare.sh: $*" >&2; exit 2; }
usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; }

# The work directory on the device, absolute (rsync does not expand ~ on the far side).
device_work() {
  if [ -n "${ASTERWAKE_WORK:-}" ]; then printf '%s' "$ASTERWAKE_WORK"; return; fi
  local home; home=$(ssh_ 'printf %s "$HOME"') || die "cannot reach $host (ssh)"
  printf '%s/asterwake' "$home"
}

cmd_sync() {
  [ -d "$up/.git" ] || die "no project clone at $up (./install.py --only asterwake)"
  local w ref diff; w=$(device_work); ref=${ASTERWAKE_REF:-main}
  git -C "$up" fetch -q origin "$ref" 2>/dev/null || echo "asterwake-bare.sh: could not fetch origin $ref; using the clone as it is" >&2
  local from="origin/$ref"
  git -C "$up" rev-parse --verify --quiet "refs/remotes/$from" >/dev/null || from=HEAD
  diff=$(mktemp); trap 'rm -f "$diff"' RETURN
  git -C "$up" diff --binary "$from" -- . > "$diff" || die "cannot diff $up"
  ssh_ "mkdir -p '$w/bin' '$w/container'"
  rsync -a --delete "$here/asterwake-build.sh" "$here/asterwake-build-run.sh" "$here/asterwake-sync.sh" \
    "$here/asterwake-dev.sh" "$here/asterwake-pack.sh" "$here/asterwake-pack-run.sh" \
    "$here/asterwake-lib.sh" "$here/asterwake-lib-run.sh" "$here/asterwake-oot.sh" "$host:$w/bin/"
  rsync -a --delete "$exp/container/" "$host:$w/container/"
  rsync -a "$diff" "$host:$w/local.patch"
  if [ -s "$diff" ]; then echo "asterwake-bare.sh: pushing $(git -C "$up" diff --stat "$from" -- . | tail -1)"; fi
  ssh_ "ASTERWAKE_WORK='$w' bash '$w/bin/asterwake-sync.sh' '$ref'"
}

cmd_build() {
  local w detached=0; w=$(device_work)
  while [ $# -gt 0 ]; do
    case "$1" in
      --detach) detached=1; shift ;;
      *) die "build: unknown argument $1" ;;
    esac
  done
  ssh_ "systemctl --user reset-failed '$unit' >/dev/null 2>&1 || true"
  # detached under the user manager: logind kills an ssh session's scope when the session ends
  ssh_ "systemd-run --user --unit='$unit' --collect \
    --setenv=ASTERWAKE_WORK='$w' --setenv=ASTERWAKE_IMAGE='$image' \
    --setenv=ASTERWAKE_IDS='${ASTERWAKE_IDS:-}' --setenv=JOBS='${JOBS:-}' \
    /bin/sh -c 'exec bash \"$w/bin/asterwake-build-run.sh\" > \"$w/build.log\" 2>&1'"
  if [ "$detached" = 1 ]; then
    echo "asterwake-bare.sh: build started (unit $unit); follow: asterwake-bare.sh logs -f"
    return 0
  fi
  echo "asterwake-bare.sh: build started (unit $unit); following $w/build.log (Ctrl-C stops following, not the build)"
  local seen=0 state total
  sleep 2
  while :; do
    state=$(ssh_ "systemctl --user is-active '$unit' 2>/dev/null || true")
    total=$(ssh_ "wc -l < '$w/build.log' 2>/dev/null || echo 0")
    total=${total//[!0-9]/}
    if [ "${total:-0}" -gt "$seen" ]; then
      ssh_ "sed -n '$((seen + 1)),${total}p' '$w/build.log'"
      seen=$total
    fi
    case "$state" in active|activating|deactivating) sleep 5 ;; *) break ;; esac
  done
  cmd_status
}

cmd_status() {
  local w; w=$(device_work)
  echo "unit $unit: $(ssh_ "systemctl --user is-active '$unit' 2>/dev/null || true")"
  ssh_ "tail -n 25 '$w/build.log' 2>/dev/null || echo 'no build log yet'"
  echo "unit $pack_unit: $(ssh_ "systemctl --user is-active '$pack_unit' 2>/dev/null || true")"
  ssh_ "tail -n 15 '$w/pack.log' 2>/dev/null || echo 'no pack log yet'"
}

# logs [-f] [pack|build]: the build log by default
cmd_logs() {
  local w file=build.log follow=0; w=$(device_work)
  while [ $# -gt 0 ]; do
    case "$1" in
      -f) follow=1 ;;
      pack) file=pack.log ;;
      build) file=build.log ;;
      *) die "logs: build or pack" ;;
    esac
    shift
  done
  if [ "$follow" = 1 ]; then ssh_ "tail -n 100 -f '$w/$file'"; else ssh_ "tail -n 100 '$w/$file'"; fi
}

# prepare [--detach] <game.nup> [packer options]: the packer in the container; a long job
cmd_prepare() {
  local w detach=0 argv; w=$(device_work)
  while [ $# -gt 0 ]; do
    case "$1" in
      --detach) detach=1; shift ;;
      *) break ;;
    esac
  done
  [ $# -ge 1 ] || die "prepare needs the game file (.nup)"
  if [ "$detach" != 1 ]; then dev asterwake-pack.sh "$@"; return; fi
  argv=$(printf '%q ' "$@")
  ssh_ "systemctl --user reset-failed '$pack_unit' >/dev/null 2>&1 || true"
  ssh_ "systemd-run --user --unit='$pack_unit' --collect --setenv=ASTERWAKE_WORK='$w' \
    /bin/sh -c 'exec bash \"\$0/bin/asterwake-pack.sh\" \"\$@\" > \"\$0/pack.log\" 2>&1' '$w' $argv"
  echo "asterwake-bare.sh: pack started (unit $pack_unit); follow: asterwake-bare.sh logs -f pack"
}

# run one of the device-side scripts with the given arguments
dev() {
  local script=$1 w argv; shift
  w=$(device_work)
  argv=$(printf '%q ' "$@")
  ssh_ "ASTERWAKE_WORK='$w' bash '$w/bin/$script' $argv"
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case "$cmd" in
  sync) cmd_sync "$@" ;;
  build) cmd_build "$@" ;;
  status) cmd_status ;;
  logs) cmd_logs "$@" ;;
  selftest) dev asterwake-dev.sh --selftest "$@" ;;
  games) dev asterwake-dev.sh --games ;;
  list) dev asterwake-dev.sh --list ;;
  prepare) cmd_prepare "$@" ;;
  xlate-lib) dev asterwake-lib.sh ;;
  run) [ $# -ge 1 ] || die "run needs the pack folder"; dev asterwake-dev.sh "$@" ;;
  install) dev asterwake-dev.sh --install ;;
  ''|-h|--help|help) usage ;;
  *) die "unknown command '$cmd' (asterwake-bare.sh --help)" ;;
esac
