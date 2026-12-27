#!/usr/bin/env bash
# On the device: run the staged Asterwake AppDir bare - the AppRun of the build, no AppImage
# runtime, no squashfs. `asterwake-bare.sh build` assembles it at
# ~/asterwake/src/linux/build/appimage/AppDir; over ssh there is no display in the
# environment, so this takes the KDE session's from systemd --user (the launcher and SDL3
# need WAYLAND_DISPLAY/DISPLAY, and dbus for the portals).
#
#   asterwake-dev.sh                             the game picker (a window; needs the session)
#   asterwake-dev.sh --selftest [ID]             the host's Vulkan self-test (no game needed)
#   asterwake-dev.sh --list                      title IDs the AppDir has hosts for
#   asterwake-dev.sh --games                     prepared packs found
#   asterwake-dev.sh --install                   desktop entries (KDE menu) for the picker and packs
#   asterwake-dev.sh <pack folder> [game.nup]    play a prepared pack
# Prepare (a pack from a .nup) is `asterwake-bare.sh prepare`: the packer runs in the build
# container there, since the device's Python (3.15) has no lz4 wheel.
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
APPDIR=${ASTERWAKE_APPDIR:-$W/src/linux/build/appimage/AppDir}
[ -x "$APPDIR/AppRun" ] || { echo "asterwake-dev.sh: no AppDir at $APPDIR (run asterwake-bare.sh build)" >&2; exit 2; }
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ] && command -v systemctl >/dev/null 2>&1; then
  while IFS= read -r line; do
    case "$line" in
      WAYLAND_DISPLAY=*|DISPLAY=*|XAUTHORITY=*|XDG_RUNTIME_DIR=*|DBUS_SESSION_BUS_ADDRESS=*|XDG_CURRENT_DESKTOP=*)
        export "${line%%=*}=${line#*=}" ;;
    esac
  done < <(systemctl --user show-environment 2>/dev/null || true)
fi
exec "$APPDIR/AppRun" "$@"
