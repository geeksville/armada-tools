#!/usr/bin/env bash
# On the device: prepare a game pack with upstream's packer (linux/tools/linux-pack.sh)
# inside the build container. The device's own Python is 3.15, which has no lz4 wheel
# (the packer installs wheels only), so the packer's environment is made by the
# container's Python 3.12; it lives under the container's HOME, ~/asterwake/home.
#
#   asterwake-pack.sh <game.nup> [pack_android.py options...]
#
# The game file's folder is mounted at /games, so the pack lands beside the game file
# (<title ID>-work/android-pack) where AppRun's picker looks for it.
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
IMAGE=${ASTERWAKE_IMAGE:-asterwake-build:24.04}
[ $# -ge 1 ] || { echo "usage: asterwake-pack.sh <game.nup> [pack_android.py options...]" >&2; exit 2; }
case "$1" in /*) nup=$1 ;; *) nup=$PWD/$1 ;; esac
nup=$(cd "$(dirname "$nup")" && pwd)/$(basename "$nup")
[ -f "$nup" ] || { echo "asterwake-pack.sh: no such file: $1" >&2; exit 2; }
dir=$(dirname "$nup"); base=$(basename "$nup"); shift
podman image exists "$IMAGE" >/dev/null 2>&1 ||
  { echo "asterwake-pack.sh: no image $IMAGE (run asterwake-bare.sh build once)" >&2; exit 2; }
# --userns=keep-id: the packer downloads tarballs (.NET) that root would extract with their
# archive ownership (unremovable by the user); as the user, tar keeps the user's ownership.
# asterwake-pack-run.sh runs inside the container (packer setup, its venv's zstd module, the pack).
podman run --rm --userns=keep-id -v "$W:/w:Z" -v "$dir:/games:Z" -w /w/src -e HOME=/w/home \
  "$IMAGE" bash /w/bin/asterwake-pack-run.sh "/games/$base" "$@"
