#!/usr/bin/env bash
# On the device, in the user manager (`asterwake-bare.sh build` starts it with systemd-run):
# build the container image if it is not there, then `asterwake-build.sh` inside it.
# The tree is ~/asterwake/src, mounted at /w/src; HOME in the container is /w/home (the
# device's ~/asterwake/home) so the packer's .NET/NuGet caches persist on the device.
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
IMAGE=${ASTERWAKE_IMAGE:-asterwake-build:24.04}
mkdir -p "$W/home"
if ! podman image exists "$IMAGE" >/dev/null 2>&1; then
  echo "== building the image $IMAGE (Ubuntu 24.04 + clang/cmake + .NET 10 SDK; once, several minutes)"
  podman build -t "$IMAGE" -f "$W/container/Containerfile" "$W/container"
fi
echo "== building in $IMAGE at $(date -u +%FT%TZ)"
podman run --rm -v "$W:/w:Z" -w /w/src -e HOME=/w/home \
  -e ASTERWAKE_IDS="${ASTERWAKE_IDS:-}" -e JOBS="${JOBS:-}" \
  "$IMAGE" bash /w/bin/asterwake-build.sh
