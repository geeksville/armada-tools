#!/usr/bin/env bash
# BananaNative's aarch64 Linux host, built and run bare (no AppImage) on the device.
#
# The device gets the patched tree at ~/banana/src (upstream android + the community build's
# patches/ from projects/banananative-appimage + this clone's own diff), builds it in a
# podman container there, and runs the assembled AppDir directly - no AppImage runtime.
#
#   banana-bare.sh sync                 device tree to upstream android head + patches +
#                                       the workstation clone's diff (keeps linux/build)
#   banana-bare.sh build [--detach]     build SDL3, FFmpeg, nxhost and the AppDir in the container
#   banana-bare.sh status               build unit state + last lines of the log
#   banana-bare.sh logs [-f]            the build log (~/banana/build.log)
#   banana-bare.sh selftest [ID]        the host's Vulkan self-test (no game needed)
#   banana-bare.sh games                prepared packs found (the picker's list)
#   banana-bare.sh prepare <game.nup>   make a pack from a game dump (no window)
#   banana-bare.sh run <pack folder> [game file]   play a prepared pack
#   banana-bare.sh install              KDE desktop entries for the picker and the packs
#
# Env: BANANA_HOST (odin3), BANANA_WORK (~/banana on the device), BANANA_IDS (title IDs built
# into the host; default every game of the Android app), BANANA_XLATE_LIB=1 (also build the
# translator library), BANANA_IMAGE (banana-build:24.04), BANANA_SSH_OPTS (default
# TARGET_SSH_OPTS or batch mode + a ControlMaster socket under /tmp), JOBS.
# Needs ./install.py to have cloned banananative and banananative-appimage into projects/.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); exp=$(cd "$here/.." && pwd); repo=$(cd "$exp/../.." && pwd)
projects=${PROJECTS_DIR:-$repo/projects}
up=$projects/banananative
appimg=$projects/banananative-appimage
host=${BANANA_HOST:-${TARGET_HOST:-odin3}}
image=${BANANA_IMAGE:-banana-build:24.04}
unit=${BANANA_UNIT:-banana-build}
read -r -a ssh_opts <<< "${BANANA_SSH_OPTS:-${TARGET_SSH_OPTS:--o BatchMode=yes -o ConnectTimeout=10 -o ControlMaster=auto -o ControlPath=${TMPDIR:-/tmp}/banana-ssh-%C -o ControlPersist=120 -T}}"
ssh_() { ssh "${ssh_opts[@]}" "$host" "$@"; }
die() { echo "banana-bare.sh: $*" >&2; exit 2; }
usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

# The work directory on the device, absolute (rsync does not expand ~ on the far side).
device_work() {
  if [ -n "${BANANA_WORK:-}" ]; then printf '%s' "$BANANA_WORK"; return; fi
  local home; home=$(ssh_ 'printf %s "$HOME"') || die "cannot reach $host (ssh)"
  printf '%s/banana' "$home"
}
cmd_sync() {
  [ -d "$up/.git" ] || die "no project clone at $up (./install.py --only banananative,banananative-appimage)"
  [ -d "$appimg/patches" ] || die "no patches at $appimg/patches (./install.py --only banananative-appimage)"
  local w ref diff; w=$(device_work); ref=${BANANA_REF:-android}
  git -C "$up" fetch -q origin "$ref" 2>/dev/null || echo "banana-bare.sh: could not fetch origin $ref; using the clone as it is" >&2
  local from="origin/$ref"
  git -C "$up" rev-parse --verify --quiet "refs/remotes/$from" >/dev/null || from=HEAD
  diff=$(mktemp); trap 'rm -f "$diff"' RETURN
  git -C "$up" diff --binary "$from" -- . > "$diff" || die "cannot diff $up"
  ssh_ "mkdir -p '$w/bin' '$w/container' '$w/patches'"
  rsync -a --delete "$here/banana-build.sh" "$here/banana-build-run.sh" "$here/banana-sync.sh" \
    "$here/banana-dev.sh" "$host:$w/bin/"
  rsync -a --delete "$exp/container/" "$host:$w/container/"
  rsync -a --delete "$appimg/patches/" "$host:$w/patches/"
  rsync -a "$diff" "$host:$w/local.patch"
  if [ -s "$diff" ]; then echo "banana-bare.sh: pushing $(git -C "$up" diff --stat "$from" -- . | tail -1)"; fi
  ssh_ "BANANA_WORK='$w' bash '$w/bin/banana-sync.sh' '$ref'"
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
    --setenv=BANANA_WORK='$w' --setenv=BANANA_IMAGE='$image' \
    --setenv=BANANA_IDS='${BANANA_IDS:-}' --setenv=BANANA_XLATE_LIB='${BANANA_XLATE_LIB:-0}' \
    --setenv=JOBS='${JOBS:-}' \
    /bin/sh -c 'exec bash \"$w/bin/banana-build-run.sh\" > \"$w/build.log\" 2>&1'"
  if [ "$detached" = 1 ]; then
    echo "banana-bare.sh: build started (unit $unit); follow: banana-bare.sh logs -f"
    return 0
  fi
  echo "banana-bare.sh: build started (unit $unit); following $w/build.log (Ctrl-C stops following, not the build)"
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
}

cmd_logs() {
  local w; w=$(device_work)
  if [ "${1:-}" = -f ]; then ssh_ "tail -n 100 -f '$w/build.log'"; else ssh_ "tail -n 100 '$w/build.log'"; fi
}

# run the device-side AppRun wrapper with the given arguments
dev() {
  local w argv; w=$(device_work)
  argv=$(printf '%q ' "$@")
  ssh_ "BANANA_WORK='$w' bash '$w/bin/banana-dev.sh' $argv"
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case "$cmd" in
  sync) cmd_sync "$@" ;;
  build) cmd_build "$@" ;;
  status) cmd_status ;;
  logs) cmd_logs "$@" ;;
  selftest) dev --selftest "$@" ;;
  games) dev --games ;;
  list) dev --list ;;
  prepare) [ $# -ge 1 ] || die "prepare needs the game file (.nup)"; dev --prepare "$@" ;;
  run) [ $# -ge 1 ] || die "run needs the pack folder"; dev "$@" ;;
  install) dev --install ;;
  ''|-h|--help|help) usage ;;
  *) die "unknown command '$cmd' (banana-bare.sh --help)" ;;
esac
