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
# Over SSH in Game Mode (neither WAYLAND_DISPLAY nor DISPLAY set), pull DISPLAY from
# gamescope-environment so SDL creates an X11 fullscreen window at the panel's 1920x1080.
# Do NOT force gamescope's Wayland socket (gamescope-0): SDL_WINDOW_FULLSCREEN there stays
# 1280x720 and hides behind Steam's Xwayland focus.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ]; then
  gf=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/gamescope-environment
  if [ -f "$gf" ]; then
    disp=$(sed -n 's/^DISPLAY=//p' "$gf")
    [ -z "$disp" ] || export DISPLAY="$disp"
  fi
fi
# AppRun starts the host with HOME=$DATA/home (per game, ~/.local/share/asterwake/<id>/home),
# which hides the user's own Vulkan layers and ~/homebrew from the host process. Export
# NX_REAL_HOME for Armada runtime discovery and add real ~/.local/share to XDG_DATA_DIRS so
# the Vulkan loader finds ~/.local/share/vulkan/implicit_layer.d/VkLayer_VELA_npu.json.
export NX_REAL_HOME="${NX_REAL_HOME:-$HOME}"
case " ${XDG_DATA_DIRS:-} " in
  *":$HOME/.local/share:"*|*" $HOME/.local/share "*) ;;
  *) export XDG_DATA_DIRS="$HOME/.local/share${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}" ;;
esac
exec "$APPDIR/AppRun" "$@"
