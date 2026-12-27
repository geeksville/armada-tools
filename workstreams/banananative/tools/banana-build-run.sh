#!/usr/bin/env bash
# On the device, in the user manager (`banana-bare.sh build` starts it with systemd-run):
# build the container image if it is not there, then `banana-build.sh` inside it.
# The tree is ~/banana/src, mounted at /w/src; HOME in the container is /w/home (the device's
# ~/banana/home) so the packer's .NET/NuGet caches persist on the device, not in the container.
set -euo pipefail
W=${BANANA_WORK:-$HOME/banana}
IMAGE=${BANANA_IMAGE:-banana-build:24.04}
mkdir -p "$W/home"
if ! podman image exists "$IMAGE" >/dev/null 2>&1; then
  echo "== building the image $IMAGE (Ubuntu 24.04 + clang/cmake + .NET 10 SDK; once, several minutes)"
  podman build -t "$IMAGE" -f "$W/container/Containerfile" "$W/container"
fi
echo "== building in $IMAGE at $(date -u +%FT%TZ)"
# --userns=keep-id: what the build downloads and unpacks (the .NET SDK for BANANA_XLATE_LIB) would
# otherwise keep its archive ownership, which the user cannot remove afterwards.
podman run --rm --userns=keep-id -v "$W:/w:Z" -w /w/src -e HOME=/w/home \
  -e BANANA_IDS="${BANANA_IDS:-}" -e BANANA_XLATE_LIB="${BANANA_XLATE_LIB:-0}" -e JOBS="${JOBS:-}" \
  "$IMAGE" bash /w/bin/banana-build.sh
