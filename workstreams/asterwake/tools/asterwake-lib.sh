#!/usr/bin/env bash
# On the device: build the translator as a library (asterwake-bare.sh xlate-lib), so the
# packer translates shaders on every core (docs/reference/packing.md: "The Linux packer's
# shader build runs on about one core"). Also stages SPIRV-Tools' libSPIRV-Tools-shared.so
# from the device's spirv-tools-libs into ~/asterwake/home/share/, where the container loads
# it: linux-pack.sh uses the library form only when both are found (SPIRV_VAL).
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
IMAGE=${ASTERWAKE_IMAGE:-asterwake-build:24.04}
mkdir -p "$W/home/share"
for so in /usr/lib64/libSPIRV-Tools-shared.so /usr/lib/libSPIRV-Tools-shared.so \
          /usr/lib/aarch64-linux-gnu/libSPIRV-Tools-shared.so; do
  [ -f "$so" ] || continue
  cp -f "$so" "$W/home/share/libSPIRV-Tools-shared.so"
  echo "staged $so -> $W/home/share/libSPIRV-Tools-shared.so"
  break
done
[ -f "$W/home/share/libSPIRV-Tools-shared.so" ] ||
  echo "note: no libSPIRV-Tools-shared.so on this device (spirv-tools-libs); the packer keeps one core" >&2
podman run --rm --userns=keep-id -v "$W:/w:Z" -w /w/src -e HOME=/w/home \
  "$IMAGE" bash /w/bin/asterwake-lib-run.sh
