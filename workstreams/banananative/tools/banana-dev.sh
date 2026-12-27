#!/usr/bin/env bash
# On the device: run the staged BananaNative AppDir bare - the AppRun of the build, no AppImage
# runtime, no squashfs. `banana-bare.sh build` assembles it at
# ~/banana/src/linux/build/appimage/AppDir; over ssh there is no display in the environment,
# so this takes the KDE session's from systemd --user (the launcher and SDL3 need
# WAYLAND_DISPLAY/DISPLAY, and dbus for the portals).
#
#   banana-dev.sh                             the game picker (a window; needs the session)
#   banana-dev.sh --selftest [ID]             the host's Vulkan self-test (no game needed)
#   banana-dev.sh --list                      title IDs the host has profiles for
#   banana-dev.sh --games                     prepared packs found
#   banana-dev.sh --prepare <game.nup>        make a pack from a game dump (no window)
#   banana-dev.sh --install                   desktop entries (KDE menu) for the picker and packs
#   banana-dev.sh <pack folder> [game.nup]    play a prepared pack
set -euo pipefail
W=${BANANA_WORK:-$HOME/banana}
APPDIR=${BANANA_APPDIR:-$W/src/linux/build/appimage/AppDir}
[ -x "$APPDIR/AppRun" ] || { echo "banana-dev.sh: no AppDir at $APPDIR (run banana-bare.sh build)" >&2; exit 2; }
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ] && command -v systemctl >/dev/null 2>&1; then
  while IFS= read -r line; do
    case "$line" in
      WAYLAND_DISPLAY=*|DISPLAY=*|XAUTHORITY=*|XDG_RUNTIME_DIR=*|DBUS_SESSION_BUS_ADDRESS=*|XDG_CURRENT_DESKTOP=*)
        export "${line%%=*}=${line#*=}" ;;
    esac
  done < <(systemctl --user show-environment 2>/dev/null || true)
fi
exec "$APPDIR/AppRun" "$@"
