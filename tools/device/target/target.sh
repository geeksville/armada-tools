#!/usr/bin/env bash
# target.sh -- run commands, scripts and files on a remote ARM64 target over SSH,
# or locally in this container (TARGET_LOCAL=1).
#
# It is not tied to one device or one project: the target is named by
# TARGET_HOST (default: odin3), and the commands are generic:
#
#   tools/device/target/target.sh check [APPID]        read-only environment facts
#   tools/device/target/target.sh provision-java [VER] pinned ARM64 Temurin JRE
#   tools/device/target/target.sh push  <local> [remote]
#   tools/device/target/target.sh pull  <remote> <local>
#   tools/device/target/target.sh script <local-script> [args...]
#   tools/device/target/target.sh exec [--timeout N] [--workdir DIR] [--] <cmd...>
#   tools/device/target/target.sh shell
#   tools/device/target/target.sh logs
#
# `script` streams a local script over stdin (`bash -s`) so tools that live in
# this repo need nothing pre-installed on the device; it forwards the
# environment variables listed in TARGET_FORWARD_ENV (SIM_*, GAME_*, NATIVIZER_*,
# ... by default) and returns the script's exit code. `exec` runs a command (or
# argv) directly on the target under a timeout. Every `check`, `provision-java`,
# `script` and `exec` run writes to artifacts/target/<UTC>-<command>/.
#
# Configuration (environment variables):
#   TARGET_HOST      SSH host/alias of the target     (default: odin3)
#   TARGET_USER      remote user; empty = ssh config  (default: empty)
#   TARGET_SSH_OPTS  extra ssh options (default: batch mode, 10 s connect,
#                    ControlMaster socket under /tmp so read-only ~/.ssh works)
#   TARGET_WORKDIR   remote work dir (push/pull default)  (default: ~/armada-tools)
#   TARGET_TIMEOUT   seconds before an `exec` is killed   (default: 120)
#   TARGET_ARTIFACTS local artifact root              (default: <repo>/artifacts/target)
#   TARGET_LOCAL=1   skip ssh; run the "remote" side in this container
#   TARGET_FORWARD_ENV  space-separated env names forwarded by `script`
#                    (default below; empty string disables forwarding)
#   ODIN_HOST/USER/SSH_OPTS/WORKDIR/TIMEOUT/ARTIFACTS/LOCAL
#                    legacy aliases, still honoured
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
REMOTE_DIR="$REPO_ROOT/tools/device/target/remote"

TARGET_HOST="${TARGET_HOST:-${ODIN_HOST:-odin3}}"
TARGET_USER="${TARGET_USER:-${ODIN_USER:-}}"
TARGET_DEST="${TARGET_USER:+$TARGET_USER@}${TARGET_HOST}"
# ControlMaster matters on wifi handhelds: the first connection can take ~15 s,
# every later ssh/rsync reuses the master socket (milliseconds). The socket lives
# under /tmp so a read-only ~/.ssh mount in a container still works.
TARGET_SSH_OPTS="${TARGET_SSH_OPTS:-${ODIN_SSH_OPTS:--o BatchMode=yes -o ConnectTimeout=10 -o ControlMaster=auto -o ControlPath=${TMPDIR:-/tmp}/target-ssh-%C -o ControlPersist=120 -T}}"
TARGET_TIMEOUT="${TARGET_TIMEOUT:-${ODIN_TIMEOUT:-120}}"
TARGET_LOCAL="${TARGET_LOCAL:-${ODIN_LOCAL:-0}}"
TARGET_ARTIFACTS="${TARGET_ARTIFACTS:-${ODIN_ARTIFACTS:-$REPO_ROOT/artifacts/target}}"

if [[ "$TARGET_LOCAL" == "1" ]]; then
    TARGET_WORKDIR="${TARGET_WORKDIR:-${ODIN_WORKDIR:-$HOME/.cache/armada-tools/target-local}}"
else
    TARGET_WORKDIR="${TARGET_WORKDIR:-${ODIN_WORKDIR:-~/armada-tools}}"
fi

DEFAULT_FORWARD_ENV="SIM_JAVA SIM_RUNTIME SIM_DEPOT SIM_MODE SIM_PREEXTRACT SIM_LWJGL_VERSION \
SIM_KEEP_LD_PRELOAD SIM_STATE_DIR SIM_JAVA_OPTS SIM_EXTRA_CP SIM_STEAM SIM_DISPLAY \
SIM_XDG_RUNTIME_DIR SIM_NATIVIZER SIM_NATIVIZER_ARGS \
NATIVIZER_JAVA NATIVIZER_FORCE_SWAP NATIVIZER_NO_FALLBACK NATIVIZER_STEAMWORKS_LIB \
NATIVIZER_LWJGL_LIBS NATIVIZER_LIBGDX_LIBS NATIVIZER_STEAM_STUB NATIVIZER_STEAM_STUB_DIR \
GAME_JAVA_ARGS GAME_COMMAND GAME_DISPLAY GAME_XDG_RUNTIME_DIR GAME_ALLOW_INSTALL STEAM_ROOT \
JAVA_RUNTIME_ROOT QEMU_AARCH64 QEMU_SYSROOT ARMOR_LINUX_CACHE ARMOR_STATS ARMOR_TSO ARMOR_MAPS_CHECK"
TARGET_FORWARD_ENV="${TARGET_FORWARD_ENV-$DEFAULT_FORWARD_ENV}"

die() { printf 'target.sh: %s\n' "$*" >&2; exit 1; }
info() { printf '== %s\n' "$*"; }
is_local() { [[ "$TARGET_LOCAL" == "1" ]]; }
mode_label() { if is_local; then echo "local (this container)"; else echo "ssh ($TARGET_DEST)"; fi; }

expand_home() {
    # ~ is deliberately quoted: the local shell must not expand it; this helper
    # expands it for local mode, and the remote shell expands it for ssh mode.
    # shellcheck disable=SC2088
    case "$1" in
        "~/"*) printf '%s/%s' "$HOME" "${1#\~/}" ;;
        *) printf '%s' "$1" ;;
    esac
}

new_artifact_dir() {
    local stamp dir n=0
    stamp="$(date -u +%Y%m%dT%H%M%S)"
    dir="$TARGET_ARTIFACTS/$stamp-$1"
    while [[ -e "$dir" ]]; do
        n=$((n + 1))
        dir="$TARGET_ARTIFACTS/$stamp-$1-$n"
    done
    mkdir -p "$dir"
    printf '%s\n' "$dir"
}

# Build the env NAME=VALUE list forwarded to remote scripts: every name in
# TARGET_FORWARD_ENV that is set locally, plus any extra NAME or NAME=VALUE
# passed on the command line.
forward_env() {
    local name envs=()
    local -a names=()
    # shellcheck disable=SC2206  # whitespace-separated list on purpose
    names=($TARGET_FORWARD_ENV)
    for name in "${names[@]}" "$@"; do
        [[ -n "$name" ]] || continue
        case "$name" in
            *=*) envs+=("$name") ;;
            *) [[ -n "${!name:-}" ]] && envs+=("$name=${!name}") ;;
        esac
    done
    if ((${#envs[@]})); then
        printf '%s\n' "${envs[@]}"
    fi
}

# Runs a local script (local mode) with the forwarded env from an env file.
run_local_script() {
    local script="$1" envfile="$2"
    shift 2
    local -a envs=()
    mapfile -t envs < "$envfile"
    if ((${#envs[@]})); then
        env "${envs[@]}" bash "$script" "$@"
    else
        bash "$script" "$@"
    fi
}

# Streams a local script over stdin to the target (`bash -s -- args`), with the
# forwarded env prefixed. Arguments are quoted so they survive ssh's remote-shell
# parsing (ssh does not forward the local environment).
stream_script() {
    local script="$1" envfile="$2"
    shift 2
    local -a envs=() quoted=()
    mapfile -t envs < "$envfile"
    local arg prefix=""
    for arg in "$@"; do
        quoted+=("$(printf '%q' "$arg")")
    done
    if ((${#envs[@]})); then
        prefix="env"
        for arg in "${envs[@]}"; do
            prefix+=" $(printf '%q' "$arg")"
        done
        prefix+=" "
    fi
    # shellcheck disable=SC2086
    ssh $TARGET_SSH_OPTS "$TARGET_DEST" "${prefix}bash -s -- ${quoted[*]:-}" < "$script"
}

cmd_check() {
    local appid="${APPID:-}" dir
    if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
        appid="$1"
    fi
    dir="$(new_artifact_dir check)"
    info "checking target: $(mode_label)${appid:+ (appid $appid)}"
    set +e
    if is_local; then
        bash "$REMOTE_DIR/facts.sh" "$appid" | tee "$dir/facts.txt"
    else
        # shellcheck disable=SC2086
        ssh $TARGET_SSH_OPTS "$TARGET_DEST" "bash -s -- $(printf '%q' "$appid")" \
            < "$REMOTE_DIR/facts.sh" | tee "$dir/facts.txt"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    printf '%s\n' "$rc" > "$dir/exit-code"
    info "facts: $dir/facts.txt"
    if grep -q '^FACTS_DONE' "$dir/facts.txt"; then
        info "target reachable"
    else
        die "target did not finish reporting facts (rc=$rc)"
    fi
    return "$rc"
}

cmd_provision_java() {
    local version="${1:-17.0.21.1+2}" dir envfile
    dir="$(new_artifact_dir provision-java)"
    envfile="$dir/forwarded-env"
    forward_env > "$envfile"
    info "provisioning ARM64 JRE $version on $(mode_label)"
    set +e
    if is_local; then
        run_local_script "$REMOTE_DIR/provision-java.sh" "$envfile" "$version" 2>&1 | tee "$dir/console.log"
    else
        stream_script "$REMOTE_DIR/provision-java.sh" "$envfile" "$version" 2>&1 | tee "$dir/console.log"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    rm -f "$envfile"
    printf '%s\n' "$rc" > "$dir/exit-code"
    info "artifacts: $dir"
    return "$rc"
}

cmd_push() {
    local src="${1:?usage: target.sh push <local> [remote]}"
    local dst="${2:-$TARGET_WORKDIR/$(basename "$src")}"
    [[ -e "$src" ]] || die "missing local path: $src"
    local rsync_opts=(-a)
    [[ -d "$src" ]] && rsync_opts+=(--delete)
    info "pushing $src -> $dst ($(mode_label))"
    if is_local; then
        mkdir -p "$(expand_home "$dst")"
        rsync "${rsync_opts[@]}" "$src" "$(expand_home "$dst")"
    else
        # The remote shell expands ~ in the destination path.
        # shellcheck disable=SC2086
        rsync "${rsync_opts[@]}" -e "ssh $TARGET_SSH_OPTS" "$src" "$TARGET_DEST:$dst"
    fi
}

cmd_pull() {
    local src="${1:?usage: target.sh pull <remote> <local>}"
    local dst="${2:?usage: target.sh pull <remote> <local>}"
    mkdir -p "$dst"
    info "pulling $src -> $dst ($(mode_label))"
    if is_local; then
        local srcp
        srcp="$(expand_home "$src")"
        [[ -e "$srcp" ]] || { info "nothing at $srcp"; return 0; }
        rsync -a "$srcp" "$dst/"
    else
        # shellcheck disable=SC2086
        rsync -a -e "ssh $TARGET_SSH_OPTS" "$TARGET_DEST:$src" "$dst/"
    fi
}

cmd_script() {
    local -a extra_env=() args=()
    while (($#)); do
        case "$1" in
            --env) extra_env+=("${2:?--env needs a NAME or NAME=VALUE}"); shift 2 ;;
            --) shift; break ;;
            -*) die "script: unknown option $1" ;;
            *) break ;;
        esac
    done
    local script="${1:?usage: target.sh script [--env NAME[=VALUE]]... <local-script> [args...]}"
    shift
    args=("$@")
    [[ -f "$script" ]] || die "missing script: $script"
    local base dir envfile
    base="$(basename "$script" .sh)"
    dir="$(new_artifact_dir "$base")"
    envfile="$dir/forwarded-env"
    forward_env "${extra_env[@]}" > "$envfile"

    info "running $base on $(mode_label): $script ${args[*]:-}"
    set +e
    if is_local; then
        run_local_script "$script" "$envfile" "${args[@]}" 2>&1 | tee "$dir/console.log"
    else
        stream_script "$script" "$envfile" "${args[@]}" 2>&1 | tee "$dir/console.log"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    rm -f "$envfile"
    printf '%s\n' "$rc" > "$dir/exit-code"
    info "exit code: $rc"
    info "artifacts: $dir"
    return "$rc"
}

cmd_exec() {
    local timeout="$TARGET_TIMEOUT" workdir=""
    local -a extra_env=() args=()
    while (($#)); do
        case "$1" in
            --timeout) timeout="${2:?--timeout needs seconds}"; shift 2 ;;
            --workdir) workdir="${2:?--workdir needs a directory}"; shift 2 ;;
            --env) extra_env+=("${2:?--env needs a NAME or NAME=VALUE}"); shift 2 ;;
            --) shift; break ;;
            *) break ;;
        esac
    done
    args=("$@")
    ((${#args[@]})) || die "usage: target.sh exec [--timeout N] [--workdir DIR] [--] <cmd...>"
    local dir envfile
    dir="$(new_artifact_dir exec)"
    envfile="$dir/forwarded-env"
    forward_env "${extra_env[@]}" > "$envfile"
    local -a envs=()
    mapfile -t envs < "$envfile"
    local -a prefix=() tmo=()
    if ((${#envs[@]})); then
        prefix=(env "${envs[@]}")
    fi
    if [[ -n "$timeout" && "$timeout" != "0" ]]; then
        tmo=(timeout --signal=TERM --kill-after=5 "$timeout")
    fi
    info "exec on $(mode_label): ${args[*]}"
    set +e
    if is_local; then
        (
            [[ -n "$workdir" ]] && cd "$(expand_home "$workdir")"
            "${tmo[@]}" "${prefix[@]}" "${args[@]}"
        ) 2>&1 | tee "$dir/console.log"
    else
        local cmd arg full=""
        cmd="$(printf '%q' "${args[0]}")"
        for arg in "${args[@]:1}"; do
            cmd+=" $(printf '%q' "$arg")"
        done
        [[ -n "$workdir" ]] && full="cd $(printf '%q' "$workdir") && "
        if ((${#tmo[@]})); then
            full+="${tmo[*]} "
        fi
        if ((${#prefix[@]})); then
            local p
            for p in "${prefix[@]}"; do full+="$(printf '%q' "$p") "; done
        fi
        full+="$cmd"
        # shellcheck disable=SC2086
        ssh $TARGET_SSH_OPTS "$TARGET_DEST" "$full" 2>&1 | tee "$dir/console.log"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    rm -f "$envfile"
    printf '%s\n' "$rc" > "$dir/exit-code"
    info "exit code: $rc"
    info "artifacts: $dir"
    return "$rc"
}

cmd_shell() {
    if is_local; then
        exec "${SHELL:-bash}" -l
    fi
    # shellcheck disable=SC2086
    exec ssh $TARGET_SSH_OPTS "$TARGET_DEST"
}

cmd_logs() {
    local dir
    dir="$(ls -1d "$TARGET_ARTIFACTS"/*/ 2>/dev/null | sort | tail -n1 || true)"
    [[ -n "$dir" ]] || die "no artifacts yet"
    info "latest artifacts: $dir"
    if [[ -f "$dir/console.log" ]]; then
        tail -n 80 "$dir/console.log"
    elif [[ -f "$dir/facts.txt" ]]; then
        cat "$dir/facts.txt"
    else
        ls -la "$dir"
    fi
}

usage() {
    cat <<EOF
usage: $0 <command> [options] [args...]

commands:
  check [APPID]    connectivity + environment facts from the target
  facts            alias for check
  provision-java [VERSION]
                   install a pinned ARM64 Temurin JRE on the target
  push  <local> [remote]
                   rsync a local file/dir to the target (default $TARGET_WORKDIR/)
  pull  <remote> <local>
                   rsync a remote file/dir back to this machine
  script [--env NAME[=VALUE]]... <local-script> [args...]
                   stream a local script over ssh (bash -s), forwarding env,
                   collecting artifacts/target/<UTC>-<script>/
  exec [--timeout N] [--workdir DIR] [--env NAME[=VALUE]]... -- <cmd...>
                   run a command on the target under a timeout
  shell            interactive shell on the target
  logs             show the newest collected run/facts
  help             this text

examples:
  TARGET_LOCAL=1 $0 check            # validate the harness here
  $0 check                           # $TARGET_HOST over ssh
  $0 provision-java                  # ARM64 Temurin 17 JRE
  $0 push build/app '~/apps/app' && $0 exec -- '~/apps/app/app --version'
  $0 script path/to/run-on-device.sh arg1 arg2

configuration: TARGET_HOST, TARGET_USER, TARGET_SSH_OPTS, TARGET_WORKDIR,
TARGET_TIMEOUT, TARGET_ARTIFACTS, TARGET_LOCAL, TARGET_FORWARD_ENV
(legacy ODIN_* aliases work)
EOF
}

main() {
    local command="${1:-help}"
    shift || true
    if [[ "${1:-}" == "--" ]]; then
        shift
    fi
    case "$command" in
        check | facts) cmd_check "$@" ;;
        provision-java) cmd_provision_java "$@" ;;
        push) cmd_push "$@" ;;
        pull) cmd_pull "$@" ;;
        script) cmd_script "$@" ;;
        exec) cmd_exec "$@" ;;
        shell) cmd_shell ;;
        logs) cmd_logs ;;
        help | -h | --help) usage ;;
        *) printf 'target.sh: unknown command: %s\n\n' "$command" >&2; usage >&2; exit 2 ;;
    esac
}

main "$@"
