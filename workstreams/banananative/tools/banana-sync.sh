#!/usr/bin/env bash
# On the device: put ~/banana/src at upstream's android head and apply the community build's
# patches (~/banana/patches, from projects/banananative-appimage) and the workstation clone's
# own diff (~/banana/local.patch). Driven by `banana-bare.sh sync`; idempotent.
# linux/build is kept across a reset: SDL3, FFmpeg, the ninja objects and the AppDir live there.
set -euo pipefail
W=${BANANA_WORK:-$HOME/banana}
SRC=$W/src
REF=${1:-android}
UPSTREAM=${BANANA_UPSTREAM:-https://git.eden-emu.dev/Wick3dPhant0m/BananaNative.git}
mkdir -p "$W"
if [ ! -d "$SRC/.git" ]; then
  echo "sync: shallow clone of upstream's $REF into $SRC"
  rm -rf "$SRC.part"
  git clone -q --depth 1 --no-tags -b "$REF" "$UPSTREAM" "$SRC.part"
  mv "$SRC.part" "$SRC"
fi
git -C "$SRC" fetch -q --depth 1 --no-tags origin "$REF"
want=$(git -C "$SRC" rev-parse FETCH_HEAD)
have=$(cat "$W/base" 2>/dev/null || true)
shopt -s nullglob
patches=("$W"/patches/*.patch)
shopt -u nullglob
want_sha=$( { cat "${patches[@]}" "$W/local.patch" 2>/dev/null || true; } | sha256sum | cut -d' ' -f1 )
if [ "$want" != "$have" ] || [ "$want_sha" != "$(cat "$W/state" 2>/dev/null || true)" ]; then
  git -C "$SRC" checkout -qf --detach "$want"
  git -C "$SRC" clean -fdq -e linux/build
  for p in "${patches[@]}"; do
    git -C "$SRC" apply "$p"
    echo "sync: $(basename "$p")"
  done
  if [ -s "$W/local.patch" ]; then
    git -C "$SRC" apply "$W/local.patch"
    echo "sync: the workstation clone's diff"
  fi
  printf '%s\n' "$want" > "$W/base"
  printf '%s\n' "$want_sha" > "$W/state"
fi
echo "sync: $SRC at $(git -C "$SRC" rev-parse --short HEAD) ($(git -C "$SRC" status --porcelain | wc -l) files changed by patches)"
