#!/usr/bin/env bash
# Asterwake's aarch64 Linux host, built bare (no AppImage). Runs INSIDE the container on the
# device (`asterwake-bare.sh build` -> `asterwake-build-run.sh`): what upstream's
# linux/build.sh does, natively instead of through its Docker cross image, then the AppDir
# that linux/appimage/build-appimage.sh assembles - everything but the appimagetool step.
# The result runs as ~/asterwake/src/linux/build/appimage/AppDir/AppRun
# (`asterwake-bare.sh run|selftest`), no AppImage runtime involved.
#
# Asterwake compiles the game profile into the host: one nxhost_<title ID> per game, built
# from linux/build/<title ID>/ (upstream's own layout). No FFmpeg: its linux/ host has no
# H.264/AAC decoder (linux/README.md, "What works and what is missing").
#
# Env:
#   ASTERWAKE_IDS  title IDs to build (default 0400C3F00006E000, Mario Kart World; a list, space separated)
#   JOBS           parallel jobs (default: nproc)
# Expects the synced tree at /w/src (asterwake-bare.sh sync) and the image's toolchain.
set -euo pipefail
ROOT=${ASTERWAKE_ROOT:-/w/src}
JOBS=${JOBS:-$(nproc)}
cd "$ROOT"
IDS=${ASTERWAKE_IDS:-0400C3F00006E000}
T=$ROOT/dm/gfx/tools
APPDIR=$ROOT/linux/build/appimage/AppDir
TOOLS=$ROOT/linux/build/appimage/tools
VER=$(git -C "$ROOT" describe --tags --always 2>/dev/null | sed 's/^v//'); VER=${VER:-dev}
step() { printf '\n== %s\n' "$*"; }

# --- the shader chain: translator against its lock, headers (docs/development.md) -------------------------
# The packer refuses a translator whose embedded source digest is not the lock's; the headers must name the
# chain this tree builds (dmsh_chain.py --header, vk_android_build.py --header - the steps a release does).
step "shader chain: translator, lock and headers"
XLATE_SHA=$(python3 -c 'import sys; sys.path.insert(0, "dm/gfx/tools"); import dmsh_chain; print(dmsh_chain.xlate_source_sha())')
LOCK_SHA=$(awk -F'\t' '$1=="xlate_source"{print $2}' "$T/dmsh_chain.lock")
if [ "$XLATE_SHA" != "$LOCK_SHA" ]; then
  echo "translator sources ($XLATE_SHA) are ahead of the lock ($LOCK_SHA): dotnet publish"
  X=$ROOT/linux/build/xlate-managed
  DOTNET_CLI_TELEMETRY_OPTOUT=1 dotnet publish "$T/dmsh_xlate/dmsh_xlate.csproj" -c Release -nologo -v quiet -o "$X"
  cp "$X"/*.dll "$X"/*.json "$X/dmsh_xlate.pdb" "$T/dmsh_xlate_bin/"   # (not the apphost: the repository's is the Mac's)
  ( cd "$T" && python3 - <<'PY'
import dmsh_chain, tool_lock, os
new = {d: tool_lock.sha16(os.path.join(dmsh_chain.XLATE_DIR, d)) for d in ("dmsh_xlate.dll", "Ryujinx.Graphics.Shader.dll", "Ryujinx.Common.dll")}
new["xlate_source"] = dmsh_chain.xlate_source_sha()
rows = [l if l.split("\t")[0] not in new else l.split("\t")[0] + "\t" + new[l.split("\t")[0]] + "\n" for l in open(dmsh_chain.LOCK)]
open(dmsh_chain.LOCK, "w").write("".join(rows))
PY
  )
fi
python3 "$T/dmsh_chain.py" --header >/dev/null
( cd "$T" && python3 vk_android_build.py --header >/dev/null )
echo "chain $(python3 "$T/dmsh_chain.py")  vk $(sed -n 's/^#define DMSH_VK_CHAIN "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")"

# --- SDL3 from source (linux/build-sdl3.sh), once ----------------------------------------------------------
SDL_OUT=$ROOT/linux/build/sdl3/out
if [ ! -f "$SDL_OUT/lib/libSDL3.so.0" ]; then
  step "SDL3 ${SDL3_VER:-release-3.4.2} from source"
  [ -d "$ROOT/linux/build/sdl3/src" ] || git clone -q --depth 1 -b "${SDL3_VER:-release-3.4.2}" \
    https://github.com/libsdl-org/SDL "$ROOT/linux/build/sdl3/src"
  cmake -S "$ROOT/linux/build/sdl3/src" -B "$ROOT/linux/build/sdl3/b" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$ROOT/linux/host/aarch64-clang.cmake" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$SDL_OUT" -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF \
    -DSDL_EXAMPLES=OFF -DSDL_KMSDRM=OFF -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF -DSDL_X11_XTEST=OFF \
    -DSDL_UNIX_CONSOLE_BUILD=OFF >/dev/null
  ninja -C "$ROOT/linux/build/sdl3/b" -j "$JOBS" install >/dev/null
fi
SYS=linux/sysroot
[ -f "$ROOT/$SYS/include/SDL3/SDL.h" ] || SYS=linux/build/sdl3/out

# --- one host per game (linux/build.sh <title ID>) ---------------------------------------------------------
for id in $IDS; do
  step "nxhost_$id (ninja -j$JOBS)"
  cmake -S linux/host -B "linux/build/$id" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$ROOT/linux/host/aarch64-clang.cmake" \
    -DGAME="$id" -DNX_SYSROOT="$ROOT/$SYS" >/dev/null
  ninja -C "linux/build/$id" -j "$JOBS"
done

# --- the AppDir of linux/appimage/build-appimage.sh, without appimagetool ---------------------------------
step "AppDir"
rm -rf "$APPDIR"; mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib/sdl3" "$TOOLS"
for id in $IDS; do
  cp "$ROOT/linux/build/$id/nxhost_$id" "$APPDIR/usr/bin/"
done
cp -L "$SDL_OUT/lib/libSDL3.so.0" "$APPDIR/usr/lib/sdl3/"
cp "$ROOT/linux/appimage/AppRun" "$APPDIR/AppRun"; chmod +x "$APPDIR/AppRun"
cp "$ROOT/linux/appimage/asterwake.desktop" "$APPDIR/"
rsvg-convert -w 256 -h 256 "$ROOT/android/images/logo.svg" -o "$APPDIR/asterwake.png"
cp "$ROOT/LICENSE" "$APPDIR/" 2>/dev/null || true
cp "$ROOT/linux/README.md" "$APPDIR/README.md"
SH=$APPDIR/usr/share/asterwake
mkdir -p "$SH"
cp "$ROOT/linux/tools/asterwake-governor" "$ROOT/linux/tools/install-governor-helper.sh" "$SH/"
printf 'commit %s\nurl %s\nversion %s\nchain %s\nabi %s\n' "$(git -C "$ROOT" rev-parse HEAD)" \
  "${NX_SOURCE_URL:-https://github.com/Link-248/asterwake}" "$VER" \
  "$(sed -n 's/^#define DMSH_VK_CHAIN "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")" \
  "$(sed -n 's/^#define DMSH_VK_ABI "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")" \
  > "$SH/source"
cp "$ROOT/dm/gfx/vk_android/vka_known_transitions.tsv" "$SH/known_transitions.tsv"
cp "$ROOT/linux/appimage/launcher.py" "$ROOT/linux/appimage/steam_shortcut.py" "$SH/"
# the shared-font stand-ins (dm/tools/make_ext_font.py; AppRun sets DM_FONT_DIR to them)
F=$SH/fonts; mkdir -p "$F"
cp "$ROOT/dm/third_party/fonts/NotoSans-Regular-subset.ttf" "$F/standard.ttf"
cp "$ROOT/dm/third_party/fonts/OFL.txt" "$F/OFL.txt"
python3 "$ROOT/dm/tools/make_ext_font.py" "$F/nintendo_ext.ttf" \
  "$ROOT/dm/third_party/fonts/NotoSans-Regular-subset.ttf" >/dev/null ||
  { rm -f "$F/nintendo_ext.ttf"; echo "[RED] nintendo_ext.ttf not made (fontTools): button icons in game text show as '?'"; }

date -u +%Y-%m-%dT%H:%M:%SZ > "$APPDIR/.built"
step "AppDir ready: $APPDIR ($(echo "$IDS" | wc -w) hosts, $VER)"
echo "next: asterwake-bare.sh selftest   (or: asterwake-bare.sh run <pack folder>)"
