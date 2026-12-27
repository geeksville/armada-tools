#!/usr/bin/env bash
# On the device: put ~/asterwake/src at upstream's main head and apply the workstation clone's
# own diff (~/asterwake/local.patch). Driven by `asterwake-bare.sh sync`; idempotent.
# linux/build is kept across a reset: SDL3, the per-game ninja objects and the AppDir live there.
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
SRC=$W/src
REF=${1:-main}
UPSTREAM=${ASTERWAKE_UPSTREAM:-https://github.com/Link-248/asterwake.git}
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
want_sha=$(sha256sum < "$W/local.patch" 2>/dev/null | cut -d' ' -f1 || true)
if [ "$want" != "$have" ] || [ "$want_sha" != "$(cat "$W/state" 2>/dev/null || true)" ]; then
  git -C "$SRC" checkout -qf --detach "$want"
  git -C "$SRC" clean -fdq -e linux/build
  if [ -s "$W/local.patch" ]; then
    git -C "$SRC" apply "$W/local.patch"
    echo "sync: the workstation clone's diff"
  fi
  printf '%s\n' "$want" > "$W/base"
  printf '%s\n' "$want_sha" > "$W/state"
fi
echo "sync: $SRC at $(git -C "$SRC" rev-parse --short HEAD) ($(git -C "$SRC" status --porcelain | wc -l) files changed)"
