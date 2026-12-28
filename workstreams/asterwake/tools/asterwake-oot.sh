#!/usr/bin/env bash
# Asterwake: The Legend of Zelda: Ocarina of Time (0400486024DEC000) - the "exe" to give
# Steam's Add a Non-Steam Game (Steam then gives it the display environment and focus).
# Runs the bare staged AppDir with the pack and the game file.
#
# Scene resolution & upscaling (see docs/plans/asterwake-upscale.md):
#   - OOT_SCENE=540 (default): 1080p window crop (DM_GRAPHICS_SCALE=0) with 3D scene fixed at
#     960x540 (scene_res/npu540 overlay), native 1080p HUD/UI.
#   - OOT_SCENE=720: 1080p window crop with 3D scene fixed at 1280x720 (scene_res/medium).
#   - OOT_SCENE=quality: 1080p window crop with the game's dynamic resolution palette.
#   - OOT_SCENE=perf720: 720p window crop with 3D scene fixed at 540p (scene_res/performance).
#   - DM_VK_NDSR (default 6 = Armada Hexagon NPU CuNNy 4x32; 4 = SGSR 1 fallback).
#
# Env overrides: DM_VK_PREPARE_MAX_S (90), OOT_SCENE (540|720|quality|perf720), DM_VK_NDSR (6),
# DM_VK_NDSR_NPU_MODEL (balanced|hq|fast|light), ASTERWAKE_OOT_PACK / ASTERWAKE_OOT_NUP (paths).
set -euo pipefail
W=${ASTERWAKE_WORK:-$HOME/asterwake}
PACK=${ASTERWAKE_OOT_PACK:-$HOME/Games/roms/0400486024DEC000-work/android-pack}
NUP=${ASTERWAKE_OOT_NUP:-$HOME/Games/roms/The_Legend_of_Zelda_Ocarina_of_Time_U1.1.1.nup}
[ -f "$PACK/pack.tsv" ] || { echo "asterwake-oot.sh: no pack at $PACK" >&2; exit 2; }
[ -f "$NUP" ] || { echo "asterwake-oot.sh: no game file at $NUP" >&2; exit 2; }

# Never stack gamescope WSI or Vela's swapchain npusr layer on top of Asterwake's 1080p present.
unset ENABLE_GAMESCOPE_WSI GAMESCOPE_WSI_FORCE_BYPASS \
      VELA_NPUSR VELA_NPUSR_MODEL VELA_NPUSR_RES VELA_NPUSR_IN_RES \
      VELA_NPUSR_SHARP VELA_NPUSR_EDGEAA VELA_NPUSR_LIVE_FILE VELA_NPUSR_LOG_FILE
export DISABLE_GAMESCOPE_WSI=1
export DISABLE_VELA_NPUSR=1

# First start: end the shader-pipeline boot hold after 90 s, prewarm threads continue beside the game.
export DM_VK_PREPARE_MAX_S=${DM_VK_PREPARE_MAX_S:-90}
export DM_OPMODE=${DM_OPMODE:-handheld}
# Armada Linux defaults (also set in linux/host/main_linux.c; kept here so launcher env is explicit).
export DM_VK_OCCLUSION=${DM_VK_OCCLUSION:-0}
export DM_VK_OCCLUSION_FORCE=${DM_VK_OCCLUSION_FORCE:-1}

case "${OOT_SCENE:-540}" in
  540)
    export DM_GRAPHICS_SCALE=${DM_GRAPHICS_SCALE:-0}
    if [ -z "${DM_ROMFS_OVERLAY:-}" ] && [ -d "$PACK/scene_res/npu540" ]; then
      export DM_ROMFS_OVERLAY="$PACK/scene_res/npu540"
    fi
    ;;
  720)
    export DM_GRAPHICS_SCALE=${DM_GRAPHICS_SCALE:-0}
    if [ -z "${DM_ROMFS_OVERLAY:-}" ] && [ -d "$PACK/scene_res/medium" ]; then
      export DM_ROMFS_OVERLAY="$PACK/scene_res/medium"
    fi
    ;;
  quality)
    export DM_GRAPHICS_SCALE=${DM_GRAPHICS_SCALE:-0}
    ;;
  perf720)
    export DM_GRAPHICS_SCALE=${DM_GRAPHICS_SCALE:-2}
    if [ -z "${DM_ROMFS_OVERLAY:-}" ] && [ -d "$PACK/scene_res/performance" ]; then
      export DM_ROMFS_OVERLAY="$PACK/scene_res/performance"
    fi
    ;;
  *)
    echo "asterwake-oot.sh: unknown OOT_SCENE='$OOT_SCENE' (expected 540|720|quality|perf720)" >&2
    exit 2
    ;;
esac

export DM_VK_NDSR=${DM_VK_NDSR:-6}
# Persistent zero-overhead live-control channel so we can bisect/inspect any live run over SSH.
if [ -z "${DM_CTL:-}" ]; then
  ctl_dir="${XDG_DATA_HOME:-$HOME/.local/share}/asterwake/0400486024DEC000"
  mkdir -p "$ctl_dir"
  : > "$ctl_dir/ctl.txt"
  export DM_CTL="$ctl_dir/ctl.txt"
fi
exec bash "$W/bin/asterwake-dev.sh" "$PACK" "$NUP"
