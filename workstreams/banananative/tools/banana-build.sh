#!/usr/bin/env bash
# BananaNative's aarch64 Linux host, built bare (no AppImage). Runs INSIDE the container on
# the device (`banana-bare.sh build` -> `banana-build-run.sh`): what upstream's
# linux/build.sh does per step, natively instead of through its Docker cross image, then
# the AppDir that linux/appimage/build-appimage.sh assembles - everything but the
# appimagetool step. The result runs as ~/banana/src/linux/build/appimage/AppDir/AppRun
# (`banana-bare.sh run|selftest|prepare`), no AppImage runtime involved.
#
# Env:
#   BANANA_IDS        title IDs to build into the one host (default: nxGames of the Android app)
#   BANANA_XLATE_LIB  1: also build the translator as a library (linux-pack.sh lib), which
#                     lets Prepare translate shaders on every core (slower first build)
#   JOBS              parallel jobs (default: nproc)
# Expects the synced, patched tree at /w/src (banana-bare.sh sync) and the image's toolchain.
set -euo pipefail
ROOT=${BANANA_ROOT:-/w/src}
W=${BANANA_WORK:-/w}
JOBS=${JOBS:-$(nproc)}
cd "$ROOT"
IDS=${BANANA_IDS:-$(sed -n 's/^nxGames=//p' android/app/gradle.properties | tr ',' ' ')}
[ -n "$IDS" ] || { echo "banana-build.sh: no title IDs (BANANA_IDS or nxGames)" >&2; exit 2; }
T=$ROOT/dm/gfx/tools
APPDIR=$ROOT/linux/build/appimage/AppDir
TOOLS=$ROOT/linux/build/appimage/tools
VER=$(git -C "$ROOT" describe --tags --always 2>/dev/null | sed 's/^v//'); VER=${VER:-dev}
FF_VER=${FFMPEG_VER:-8.1.4}
FF_SHA=${FFMPEG_SHA256:-8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac}
FFK=linux/build/ffmpeg/$FF_VER-$(printf %.12s "$FF_SHA")-h264-aac
SPIRV_TOOLS_DEB=pool/universe/s/spirv-tools/spirv-tools_2025.1~rc1-1~ubuntu0.24.04.2_arm64.deb
SPIRV_TOOLS_SHA256=b517115f549e7d8379ff2c7cfebffcdd2f48f3aa7791dc0107bc5f561137a96c
step() { printf '\n== %s\n' "$*"; }

# --- the release steps upstream's build.sh does between releases -------------------------------------------
# The packer refuses a tree whose shipped translator is behind its sources, and its headers must name the
# chain built from this tree. Same commands as the community build's build.sh (patches/README.md).
step "shader chain: translator, lock and headers"
XLATE_SHA=$(python3 "$T/dmsh_chain.py" --xlate-source-sha)
if ! grep -q "^xlate_source	$XLATE_SHA\$" "$T/dmsh_chain.lock"; then
  echo "the translator's sources changed since it was built: dotnet publish (XlateSourceSha=$XLATE_SHA)"
  X=$ROOT/linux/build/xlate-managed
  DOTNET_CLI_TELEMETRY_OPTOUT=1 dotnet publish "$T/dmsh_xlate/dmsh_xlate.csproj" -c Release -nologo -v quiet \
    -p:XlateSourceSha="$XLATE_SHA" -o "$X"
  cp "$X"/*.dll "$X"/*.json "$X/dmsh_xlate.pdb" "$T/dmsh_xlate_bin/"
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
echo "chain $(sed -n 's/^#define DMSH_VK_CHAIN "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")"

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

# --- FFmpeg's H.264/AAC decoders (linux/build-ffmpeg.sh), native, once -------------------------------------
FF=$ROOT/$FFK/out
if [ ! -f "$ROOT/$FFK/done" ]; then
  step "FFmpeg $FF_VER (h264, aac decoders, static; linux/build-ffmpeg.sh)"
  D=$ROOT/$FFK; A=$ROOT/linux/build/ffmpeg/ffmpeg-$FF_VER.tar.xz
  mkdir -p "$D/src" "$D/b"
  ok() { echo "$FF_SHA  $A" | sha256sum -c - >/dev/null 2>&1; }
  ok || { curl -fsSL -o "$A.part" "https://ffmpeg.org/releases/ffmpeg-$FF_VER.tar.xz" && mv "$A.part" "$A"; }
  ok || { echo "[RED] $A: not the pinned sha256, nothing built" >&2; exit 1; }
  rm -rf "$D/src" "$D/b" "$D/out"; mkdir -p "$D/src" "$D/b"
  tar -xJf "$A" -C "$D/src" --strip-components=1
  ( cd "$D/b" && "$D/src/configure" --prefix="$D/out" --arch=aarch64 --target-os=linux --cc=clang --host-cc=clang \
      --enable-pic --enable-static --disable-shared --disable-autodetect --disable-everything \
      --disable-programs --disable-doc --disable-avdevice --disable-avformat --disable-avfilter \
      --disable-swscale --disable-swresample --disable-network --disable-debug \
      --enable-decoder=h264,aac --enable-parser=h264 >/dev/null && make -j"$JOBS" >/dev/null && make install >/dev/null )
  : > "$D/done"
fi

# --- nxhost, one binary with every profile (linux/build.sh all) --------------------------------------------
step "nxhost: $(echo "$IDS" | wc -w) game profiles (ninja -j$JOBS)"
SYS=linux/sysroot
[ -f "$ROOT/$SYS/include/SDL3/SDL.h" ] || SYS=linux/build/sdl3/out
cmake -S linux/host -B linux/build/catalog -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ROOT/linux/host/aarch64-clang.cmake" \
  -DNX_GAMES="$(echo "$IDS" | tr ' ' ',')" -UGAME -DNX_SYSROOT="$ROOT/$SYS" -DNX_FFMPEG="$FF" >/dev/null
ninja -C linux/build/catalog -j "$JOBS"

# --- the AppDir of linux/appimage/build-appimage.sh, without appimagetool ---------------------------------
step "AppDir"
rm -rf "$APPDIR"; mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib/sdl3" "$TOOLS"
cp "$ROOT/linux/build/catalog/nxhost" "$APPDIR/usr/bin/"
for id in $IDS; do ln -s nxhost "$APPDIR/usr/bin/nxhost_$id"; done
cp -L "$SDL_OUT/lib/libSDL3.so.0" "$APPDIR/usr/lib/sdl3/"
cp "$ROOT/linux/appimage/AppRun" "$APPDIR/AppRun"; chmod +x "$APPDIR/AppRun"
cp "$ROOT/linux/appimage/banananative.desktop" "$APPDIR/"
rsvg-convert -w 256 -h 256 "$ROOT/android/images/logo.svg" -o "$APPDIR/banananative.png"
cp "$ROOT/LICENSE" "$APPDIR/" 2>/dev/null || true
cp "$ROOT/linux/README.md" "$APPDIR/README.md"
SH=$APPDIR/usr/share/banananative
mkdir -p "$SH"
cp "$ROOT/linux/tools/banananative-governor" "$ROOT/linux/tools/install-governor-helper.sh" "$SH/"
printf 'commit %s\nurl %s\nversion %s\nchain %s\nabi %s\n' "$(git -C "$ROOT" rev-parse HEAD)" \
  "${NX_SOURCE_URL:-https://git.eden-emu.dev/Wick3dPhant0m/BananaNative}" "$VER" \
  "$(sed -n 's/^#define DMSH_VK_CHAIN "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")" \
  "$(sed -n 's/^#define DMSH_VK_ABI "\([0-9a-f]*\)".*/\1/p' "$ROOT/dm/gfx/nvn/dmsh_chain_vk.h")" \
  > "$SH/source"
cp "$ROOT/dm/gfx/vk_android/vka_known_transitions.tsv" "$SH/known_transitions.tsv"
for f in launcher.py steam_shortcut.py layer_watch.py pack_swap.py pack_run.py; do
  cp "$ROOT/linux/appimage/$f" "$SH/"
done
mkdir -p "$APPDIR/usr/share/licenses/ffmpeg"
cp "$ROOT/$FFK/src/COPYING.LGPLv2.1" "$ROOT/$FFK/src/LICENSE.md" "$APPDIR/usr/share/licenses/ffmpeg/"
# the shared-font stand-ins (dm/tools/make_ext_font.py; AppRun sets DM_FONT_DIR to them)
F=$SH/fonts; mkdir -p "$F"
cp "$ROOT/dm/third_party/fonts/NotoSans-Regular-subset.ttf" "$F/standard.ttf"
cp "$ROOT/dm/third_party/fonts/OFL.txt" "$F/OFL.txt"
python3 "$ROOT/dm/tools/make_ext_font.py" "$F/nintendo_ext.ttf" \
  "$ROOT/dm/third_party/fonts/NotoSans-Regular-subset.ttf" >/dev/null ||
  { rm -f "$F/nintendo_ext.ttf"; echo "[RED] nintendo_ext.ttf not made (fontTools): button icons in game text show as '?'"; }
# patch 0001: the packer's source as it is in this tree (tarball prefix src/, no pictures, only the
# profiles of the built games) and spirv-val (the pinned Ubuntu package, sha256 checked)
( cd "$ROOT" && { git ls-files -z | grep -zvE '^dm/games/[0-9A-Fa-f]{16}/'; for id in $IDS; do git ls-files -z "dm/games/$id"; done; } |
    grep -zvE '\.(png|jpg)$' | XZ_OPT=-T0 tar --null -T - --transform 'flags=rh;s,^,src/,' -cJf "$SH/source.tar.xz" )
deb=$TOOLS/$(basename "$SPIRV_TOOLS_DEB"); mkdir -p "$TOOLS/spirv" "$SH/tools"
[ -f "$deb" ] || curl -fsSL -o "$deb" "http://ports.ubuntu.com/ubuntu-ports/$SPIRV_TOOLS_DEB"
echo "$SPIRV_TOOLS_SHA256  $deb" | sha256sum -c - >/dev/null || { echo "[RED] $deb: not the pinned sha256" >&2; exit 1; }
( cd "$TOOLS/spirv" && ar x "$deb" data.tar.zst && tar --zstd -xf data.tar.zst ./usr/bin/spirv-val )
cp "$TOOLS/spirv/usr/bin/spirv-val" "$SH/tools/"

# --- optional: the translator as a library (patch 0003: Prepare translates on every core) ------------------
if [ "${BANANA_XLATE_LIB:-0}" = 1 ]; then
  step "translator library (linux-pack.sh lib)"
  # The packer environment lives under the container's HOME (/w/home, the device's ~/banana/home);
  # the library goes into the AppDir, where AppRun's Prepare copies it for the packer.
  PE=${NX_PACK_ENV:-$W/home/.local/share/banananative/packer}
  NX_PACK_ENV=$PE "$ROOT/linux/tools/linux-pack.sh" lib
  tree=$(cd "$T" && python3 xlate_tree.py)
  mkdir -p "$SH/tools/xlate/$tree"
  cp "$PE/xlate/$tree/libdmsh_xlate.so" "$SH/tools/xlate/$tree/"
  echo "translator library: $tree"
fi

date -u +%Y-%m-%dT%H:%M:%SZ > "$APPDIR/.built"
step "AppDir ready: $APPDIR ($(echo "$IDS" | wc -w) games, $VER)"
echo "next: banana-bare.sh selftest   (or: banana-bare.sh run <pack folder>)"
