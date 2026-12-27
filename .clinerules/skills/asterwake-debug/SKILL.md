---
name: asterwake-debug
description: Build, launch, control, profile and debug Asterwake (Switch 2 / Switch 1 bare Linux host in projects/asterwake/) on ARM64 Linux handhelds (AYN Odin 3 / Armada OS) — including Steam Game Mode launching (DISPLAY=:1, Fossilize pipeline cache preservation), scripted DM_KEYS navigation, live DM_CTL screenshots/env toggles, DM_LOG channel selection, safe LD_PRELOAD NPU/daemon fallback testing, and Asterwake Vulkan replay/encoder/Turnip gotchas. Use when building, testing, profiling, or debugging any Asterwake game or host change on the device.
---

# Building, Launching, and Debugging Asterwake on ARM64 Linux

Asterwake (`projects/asterwake`, upstream `Link-248/asterwake`) runs Switch 2 / Switch 1 game ARM64 code directly on ARM64 Linux (`linux/host/nxhost_<TITLE_ID>`, one compiled host binary per game) with NVN→Vulkan translation (`dm/gfx/vk_android/`). On Armada OS (`odin3`), we build it **bare** inside a podman container (`workstreams/asterwake/tools/asterwake-bare.sh`) into an unpacked AppDir (`~/asterwake/src/linux/build/appimage/AppDir`) — no AppImage runtime, no squashfs.

Not this skill: `mac-on-arm-linux` (Machlator), `armor-translator` (Armor), `perf-capture` (generic Steam GPU/DPU attribution), `target-container-build` (rebuilding Mesa/Wine/Proton), `benchmarking` (recording formal benchmarks).

---

## 1. Fast Edit → Sync → Build Loop

```bash
# Sync local projects/asterwake diff (against upstream main) to the device
workstreams/asterwake/tools/asterwake-bare.sh sync

# Rebuild ONLY the game(s) you are working on (incremental ninja: ~15 s for 1 .c file!)
ASTERWAKE_IDS="0400486024DEC000" workstreams/asterwake/tools/asterwake-bare.sh build --detach
workstreams/asterwake/tools/asterwake-bare.sh status       # or: logs -f

# Vulkan self-test (no game dump needed)
workstreams/asterwake/tools/asterwake-bare.sh selftest 0400486024DEC000
```

- `~/asterwake/src/linux/build/` survives `sync`, so incremental rebuilds stay fast.
- `workstreams/asterwake/tools/asterwake-oot.sh` is deployed to `~/asterwake/bin/asterwake-oot.sh` on `sync`.
- Never commit `projects/asterwake/` changes into `armada-tools`; keep work on a branch in `projects/asterwake` and export patches into `workstreams/asterwake/patches/`.
- Always check `projects/asterwake` diffs for local hostnames or `/var/home/...` paths before pushing or opening upstream PRs.

---

## 2. CRITICAL: Launch Properly via Steam in Game Mode

**Never launch a Game Mode test by running `systemd-run --user ... asterwake-oot.sh` directly over SSH** unless you explicitly want a non-Steam KDE desktop run. Launching outside Steam while Game Mode is active causes **four cascading bugs**:

1. **Wrong Xwayland display (`DISPLAY=:0` instead of `DISPLAY=:1`):** `/run/user/1000/gamescope-environment` sets `DISPLAY=:0` (Steam UI's Xwayland). Steam launches games on **`DISPLAY=:1`** (gamescope's game Xwayland), giving the game focus, native `1920x1080` presentation, and `#SettingsController_SteamController`.
2. **Pipeline cache clobber (`vk_pipelines-fp0.bin`) + 80–90 s cold prewarm:** Steam launches non-Steam shortcuts via `/usr/libexec/armada/armada-game-launch`, which selects the configured Turnip driver (`user:armada-turnip`) and injects Steam's Fossilize shader cache (`~/.local/share/Steam/steamapps/shadercache/<appid>/fozpipelinesv6/`), so warm prewarm takes **~2.1–2.3 seconds**. Running `nxhost` directly outside Steam loads the system Turnip driver (different driver UUID), misses Fossilize, and **overwrites `vk_pipelines-fp0.bin` on exit** — forcing a 78–90 s full re-prewarm on BOTH that run and the very next Steam run!
3. **Never override `WAYLAND_DISPLAY=gamescope-0` or `ENABLE_GAMESCOPE_WSI=1`:** forcing gamescope's Wayland socket pins SDL fullscreen to `1280x720` behind Steam's Xwayland focus; enabling gamescope WSI causes thousands of swapchain recreations and hangs. Keep `DISABLE_GAMESCOPE_WSI=1` (`AppRun` default) and let X11/XCB present `1920x1080` 1:1.
4. **`AppRun` rewrites `HOME`:** `AppRun` starts `nxhost` with `HOME=~/.local/share/asterwake/<TITLE_ID>/home`, hiding real `~/.local/share/vulkan/implicit_layer.d` and `~/homebrew/`. `asterwake-dev.sh` already compensates by exporting `NX_REAL_HOME="$HOME"` and prepending real `$HOME/.local/share` to `XDG_DATA_DIRS`.

### Correct Steam launch command (non-Steam shortcut)

Compute the 64-bit `rungameid` for a non-Steam shortcut from its 32-bit `appid` in `shortcuts.vdf`:

```text
rungameid = (appid << 32) | 0x02000000
```

For the `asterwake oot` shortcut (`appid = 2894462562`), `rungameid = 12431622043319926784`.

```bash
# Launch via the running Steam client on DISPLAY=:0; Steam spawns the game on DISPLAY=:1
ssh odin3 'DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/1000 nohup steam steam://rungameid/12431622043319926784 >/tmp/steam-launch.out 2>&1 &'
```

Verify the launch landed cleanly in Game Mode by checking the newest lines of `~/.local/share/asterwake/launcher.log` and the game's log:
- `launcher.log` shows `DISPLAY=:1` (NOT `:0`).
- Game log shows `Fossilize INFO: Overriding serialization path: ".../2894462562/..."` and `prepare: the game goes on (every key checked) after 2.x s` (once cache is warm).

### Stopping cleanly over SSH (avoid killing your own SSH command!)

```bash
# ALWAYS use the [n] bracket trick so pkill -f never matches the ssh/bash command line itself!
ssh odin3 'pkill -TERM -f "[n]xhost_0400486024DEC000" 2>/dev/null || true; sleep 2; pgrep -af "[n]xhost_" || echo stopped'
```

Always send `SIGTERM` (never `SIGKILL` unless hung) and wait 2 s so `nxhost` logs `graceful exit done` and flushes `vk_pipelines-fp0.bin`.

---

## 3. Passing Test Environment Variables Cleanly

`AppRun` loads `~/.config/asterwake/<TITLE_ID>.env` and `~/.config/asterwake/settings.env`, **but only keys matching `DM_*|NX_*|SDL_*|NXHOST_*`**, and an already-set environment variable wins over those files.

- For `DM_*` / `NX_*` switches (`DM_LOG`, `DM_KEYS`, `DM_CTL`, `DM_VK_*`, `DM_NVN_TSV`): put them temporarily in `~/.config/asterwake/<TITLE_ID>.env` or inject them into a backed-up copy of `~/asterwake/bin/asterwake-oot.sh` right before `exec bash`.
- For non-`DM_*` variables (such as `LD_PRELOAD` or `TU_DEBUG`): inject them into the backed-up `~/asterwake/bin/asterwake-oot.sh` right before `exec bash`.
- **Always back up and restore:** `cp ~/asterwake/bin/asterwake-oot.sh /tmp/asterwake-oot.sh.bak` before editing, and `mv /tmp/asterwake-oot.sh.bak ~/asterwake/bin/asterwake-oot.sh && chmod +x ~/asterwake/bin/asterwake-oot.sh` immediately after the test. Verify with `diff -u ~/asterwake/bin/asterwake-oot.sh - < workstreams/asterwake/tools/asterwake-oot.sh`.

---

## 4. Logs, Channels, Automated Input, and Live Control

### Where logs live
- Game logs: `~/.local/share/asterwake/<TITLE_ID>/logs/YYYYMMDD-HHMMSS.log` (newest 9 kept).
- Memory trace: `~/.local/share/asterwake/<TITLE_ID>/logs/YYYYMMDD-HHMMSS.mem` (1 Hz `MemAvailable`, RSS, DRM GPU memory, page faults, disk read MiB/s).
- Launcher log: `~/.local/share/asterwake/launcher.log`.

### Log channels (`DM_LOG`) — **don't get fooled by silent `VLOGQ`!**
By default, `DM_LOG` only prints `[RED]`, `[longframe]`, and periodic `fps:` lines. Lines logged with `VLOGQ(present, ...)` (upscaler selection, NPU connect/fallback, SGSR 1 replacement) or `VLOGQ(perf, ...)` (`pace up to frame`, GPU busy p50/p90, draw/encoder breakdown) **are suppressed unless enabled**!

```bash
export DM_LOG="present,perf"   # Essential for upscaler, fallback, and frame-pacing verification
```

Known harmless `[RED]` lines on Armada Linux (do not mistake for new regressions):
- `[RED] vk: replay thread priority -8 (DM_VK_REPLAY_NICE): errno 13` (unprivileged nice limit).
- `[RED] vk: raw loads: a module's wide raw load helper not rewritten ... (DM_VK_RAWLOAD=1)`.

### Scripted navigation (`DM_KEYS`)
Parsed by `dm/host/hle_hid.c`:
- Frame-stepped format: `f<frame>:<keys>[~f<hold_frames>][*<count>/<step_frames>]` (comma-separated).
- Button names: `A B X Y LS RS L R ZL ZR Plus Minus Left Up Right Down`; sticks: `LLeft LUp LRight LDown RLeft RUp RRight RDown` or `L<x>/<y>` (`-1..1`).
- **Ocarina of Time (`0400486024DEC000`) boot → Kokiri Forest:**
  ```bash
  export DM_KEYS="f300:A~f10*5/150"
  ```
  Advances past logos, title screen, and file select slot 1 into live 3D Kokiri Forest by frame ~800–910.
- To record your own route from gamepad input: `DM_REC=/path/to/route.keys`, replay via `DM_KEYS=@/path/to/route.keys`.

### Live control & screenshots (`DM_CTL`)
Point `DM_CTL` at a fresh empty file (e.g. `~/asterwake/bench/ctl.txt`; truncate with `: >` before launch). `hle_hid.c` polls it every 100 ms and executes appended lines on the next frame boundary:

```bash
# Capture the exact presented 1920x1080 frame (no compositor/grim capture needed!)
echo "shot $HOME/asterwake/bench/test.png" >> ~/asterwake/bench/ctl.txt

# Live-toggle VKS_LIVE switches at the next frame boundary
echo "env DM_VK_NDSR=4" >> ~/asterwake/bench/ctl.txt
echo "env DM_VK_NDSR=6" >> ~/asterwake/bench/ctl.txt
echo "env DM_VK_NDSR_NPU_MODEL=hq" >> ~/asterwake/bench/ctl.txt
echo "env DM_VK_NDSR_NPU_TONEMAP=0" >> ~/asterwake/bench/ctl.txt

# Enable a log channel live, dump stats, or dump GPU passes
echo "logs present on" >> ~/asterwake/bench/ctl.txt
echo "stats" >> ~/asterwake/bench/ctl.txt
echo "passdump 1" >> ~/asterwake/bench/ctl.txt
```

### Inspecting screenshots from the devcontainer
Full `1920x1080` PNGs (~3.8–4.1 MB) exceed the image-reader size limit if opened raw. Always:
1. Check brightness/whiteout numerically on the raw PNG (normal Kokiri Forest: `mean_luma ~95–98`, `clip250 <0.1%`; exposure whiteout shows `mean_luma >200`, `clip250 >50%`).
2. Downscale on the device with `ffmpeg` (`ffmpeg -y -loglevel error -i ~/asterwake/bench/test.png -vf scale=960:540 /tmp/test-small.jpg`) or crop 1:1 patches (`-vf crop=480:360:720:360`) before `scp` + visual inspection.

### Deep GPU / frame-time diagnostics
- `DM_VK_GPUPROF=40` — per-pass GPU timing breakdown (render passes, mesh passes, compute, upscaler).
- `DM_NVN_TSV=~/asterwake/bench/run.tsv` + `DM_NVN_TSV_CALLS=0` — per-frame timing TSV + p50/p95/max summary every 300 frames.
- `DM_VK_NANSCAN=1` — scans shader outputs for NaN/Inf (crucial for exposure-lock whiteouts).
- `DM_VK_OCCLUSION_LOG=1` — logs per-frame occlusion query counts.


---

## 5. Testing NPU / Daemon Fallback Safely (Without Stopping `vela-npu.service`)

Never `systemctl stop vela-npu.service` on the handheld just to test fallback behavior — isolate the single test process with a tiny aarch64 `LD_PRELOAD` shim compiled in the devcontainer (no target compiler needed):

```c
// /tmp/fail_fsr4npud_connect.c
typedef unsigned int socklen_t;
struct sockaddr { unsigned short sa_family; char sa_data[14]; };
extern long syscall(long number, ...);
extern int *__errno_location(void);
extern long write(int fd, const void *buf, unsigned long count);
#define AF_UNIX_ 1
#define SYS_connect_aarch64 203
#define ECONNREFUSED_ 111
int connect(int fd, const struct sockaddr *addr, socklen_t len) {
    if (addr && addr->sa_family == AF_UNIX_ && len > 10 && addr->sa_data[0] == 0) {
        const char *p = addr->sa_data + 1;
        static const char pre[] = "fsr4npud";
        int ok = 1;
        for (unsigned i = 0; i < sizeof pre - 1; i++) if (p[i] != pre[i]) { ok = 0; break; }
        if (ok) {
            static const char msg[] = "fail_fsr4npud_connect: refusing fsr4npud connect\n";
            write(2, msg, sizeof msg - 1);
            *__errno_location() = ECONNREFUSED_;
            return -1;
        }
    }
    return (int)syscall(SYS_connect_aarch64, fd, addr, len);
}
```

```bash
clang --target=aarch64-linux-gnu -shared -fPIC -nostdlib -fuse-ld=lld \
  -o /tmp/fail_fsr4npud_connect.so /tmp/fail_fsr4npud_connect.c
ssh odin3 'cat > ~/asterwake/fail_fsr4npud_connect.so && chmod +x ~/asterwake/fail_fsr4npud_connect.so' \
  < /tmp/fail_fsr4npud_connect.so
```

Sanity-test the shim with a 1-second Python `AF_UNIX`/`SOCK_SEQPACKET` connect before launching the game, then inject `LD_PRELOAD`, `DM_LOG="present,perf"`, `DM_KEYS`, and `DM_CTL` into the backed-up `asterwake-oot.sh` and launch via Steam.

What a clean fallback must prove:
- `NDSR upscaler: DM_VK_NDSR=6 (Armada NPU SR)` requested.
- `NDSR Armada NPU: @... not listening (SGSR 1 fallback)` logged **exactly once** (exponential backoff 3→6→12→30 s, no log spam).
- `NDSR upscaler replaced by SGSR 1: ...` active immediately on the same frame.
- Zero NPU compute pipelines / `VkEvent`s / worker threads created when `connect()` fails (`anpu_connect_graph` runs before `anpu_pipes_ready`).
- Zero `[RED]` NPU errors, zero device lost, visually verified screenshot with clean luma.
- Remove `~/asterwake/fail_fsr4npud_connect.so` and restore `asterwake-oot.sh` afterwards.


---

## 6. Asterwake Vulkan / Turnip / OoT Gotchas

- **Async command encoder (`vka_enc.c`, default `DM_VK_ENC=1`):** Replay-thread `vk.*` `vkCmd*` calls are queued onto a background encoder thread via an 8 MiB ring. Commands **not** in `ENC_FNS` (e.g., `vkCmdSetEvent`, `vkCmdWaitEvents`, `vkCmdResetEvent`, or external provider `ffxDispatch`) will race concurrently on `g_cb` unless routed via `vka_enc_call(...)` or bracketed by `vka_gbar_settle(g_cb); vka_enc_sync(); ... vka_compute_push_invalidate();`. Always test with both `DM_VK_ENC=1` and `DM_VK_ENC=0`.
- **Two distinct upscaler hooks:**
  - `DM_VK_NDSR` (`vka_draw.c`): Nintendo `agl` colour-only spatial neural SR (OoT, Donkey Kong Bananza) — no depth, no motion vectors, no jitter. `E5B9G9R9` `sqrt(colour)` → `B10G11R11` linear.
  - `DM_VK_DLSS` (`vka_exec.c:dlss_eval`): NVN2 temporal DLSS stand-in (Fire Emblem, Fast Fusion, Star Fox) — real depth, motion vectors, jitter, pre-exposure.
- **`DM_VK_IMG_PARK` causes white screens on Linux/Turnip:** Do not enable `DM_VK_IMG_PARK` in Linux defaults — pressure-gate eviction of live GPU render targets corrupts OoT's targets into a solid white frame.
- **OoT exposure-lock whiteout:** Any NaN/Inf in NDSR output (`B10G11R11`) or a 1-frame stale/mismatched async NPU output across a scene transition poisons OoT's exposure adaptation into a persistent white screen. Keep `DM_VK_NDSR_NPU_ASYNC=0` (until slot/transition synchronization is proven race-free) and `DM_VK_NDSR_NPU_TONEMAP=0` (bounded direct `sqrt` domain with finite clamp).
- **Issue #28 (`DM_VK_OCCLUSION=0` on Adreno 8xx Turnip):** Upstream `vka_exec.c` blocks `DM_VK_OCCLUSION=0` on all Adreno 8xx Turnip due to hangs on an old Android Turnip build (`AK Turnip 1.20 GS Rutabaga`). On Armada OS Mesa 26.3.1 Turnip (Adreno 830), `DM_VK_OCCLUSION=0` with `DM_VK_OCCLUSION_FORCE=1` ran 35,000+ frames with 0 hangs and reclaimed ~11.2 ms/frame (~1,800–2,200 precise queries/frame).
- **`vka_dev.c` `dext[]` capacity:** Keep `dext[48]` (was `32`, nearly full at 26+ extensions) before adding external-memory or descriptor-buffer extensions, and verify `vka_hold_device()` still succeeds.

---

## 7. Upstream PR Checklist (`Link-248/asterwake`)

Before opening a PR against `Link-248/asterwake`:
1. **One concern per PR** (branch from current `origin/main`; keep Linux defaults, Issue #28 occlusion hatch, and Armada NPU SR separate — do not split a feature and its own bugfix into separate PRs).
2. **Source only:** no binaries, no `.so`/`.dll`/APKs, no `dmsh_chain.lock`, no edits under `dm/third_party/`, no local hostnames or `/var/home/...` paths in comments or docs.
3. **Reproducible shaders:** any committed SPIR-V header must have a generator script with `--check` (modeled on `dm/tools/fsr3_shaders.py`).
4. **Docs & switches:** update `docs/env_switches.tsv`, `docs/reference/<subsystem>.md` (Symptom / Cause / Fix / Found on), and `dm/games/<id>/README.md`, then run:
   ```bash
   python3 dm/tools/env_switches.py --check
   python3 dm/tools/docs_symptoms.py
   python3 dm/tools/pr_risk.py main <branch>
   ```
5. **Tests:**
   ```bash
   make -C dm/host/tests GAME=0400486024DEC000 run
   make -C dm/gfx/tests GAME=0400486024DEC000 run
   DM_GAME=0400486024DEC000 python3 -m unittest discover -s dm/tools/tests
   ```
6. **Honest `Checked` section:** use `.github/pull_request_template.md`; report exact device, Mesa/Turnip version, frame counts, before/after metrics, and explicitly note what was **not** checked (e.g. Android test app `dev.nxnative.android`).

