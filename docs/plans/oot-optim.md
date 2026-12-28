# Plan: Ocarina of Time (Switch 2 / Asterwake) Optimization on Armada OS (`odin3`)

**Date:** 2026-12-27  
**Target device:** AYN Odin 3 (Snapdragon 8 Elite / Adreno 830, 1100 MHz max GPU OPP, 15 GiB unified LPDDR5X, Armada OS, Linux 7.2.x, Hexagon HTP v79 via `vela-npu`)  
**Game & host:** *The Legend of Zelda: Ocarina of Time* (`0400486024DEC000`, update `v131072`, build `e0f3ccfa`, Switch 2 NVN2 / Nintendo sead+agl+gsys) running on Asterwake (`projects/asterwake`, bare Linux / AppImage `f8697487`, shader chain `639a4ec90bab`, `DM_VK_NDSR=6` Armada Hexagon NPU CuNNy `960×540 → 1920×1080` async + native 1080p HUD)  
**Sources synthesized:**
- `projects/asterwake/dm/games/0400486024DEC000/README.md` (profile notes, Thor Adreno 740 / Adreno 840 GPU profiles, Castle Town / Hyrule Field / Zora's Domain bottlenecks)
- `projects/asterwake/dm/games/0400486024DEC000/game.tsv` (recommended Adreno 740 Turnip options, `mesh_occlusion` / `mesh_vegetation_cut` / `skip_layers` / `res_preset` rows)
- `projects/asterwake/docs/env_switches.tsv`, `dm/gfx/vk_android/vka_switches.h`, `vka_dev.c`, `linux/host/main_linux.c`, `linux/appimage/AppRun`
- `projects/armada/packages/armada-turnip/PATCHES.md` + `patches/0020-tu-emulate-mesh-shaders.patch`
- `docs/plans/asterwake-upscale.md` (M0–M1c measurements on `odin3`) and live `odin3` Game Mode runs on 2026-12-27

---

## 1. Executive Answer

**Yes — there are multiple concrete, low-effort levers in `dm/games/0400486024DEC000/README.md` and the host/driver stack that can add substantial FPS and cut frame-time spikes on `odin3`, especially in the heavier later scenes (Castle Town, Hyrule Field, Zora's Domain, Death Mountain).**

First, where we stand today in **Kokiri Forest** (`960×540 → 1920×1080` NPU CuNNy async, `DM_VK_OCCLUSION=0` + `DM_VK_OCCLUSION_FORCE=1`, 1100 MHz GPU):
- **System Turnip (`stable`, Mesa 26.3.1, no `VK_EXT_mesh_shader` → Asterwake `vka_memu.c`):** **40.5–50.1 fps** (`20.0–24.4 ms/frame`, GPU busy ~22.9 ms in dense Kokiri views, ~20 ms in lighter views; 4.5 GiB GPU resident, ~4.2 GiB `MemAvailable`).
- **Armada Experimental (`user:armada-turnip`, Mesa 27.0.0-devel `3cab3758`):** **37.3–42.6 fps** (noticeably *slower* than system Mesa 26.3.1 — explained in §2 below).

Second, what actually dominates GPU and CPU time in **later complex scenes** (per `README.md` §416–428):
1. **The game is overwhelmingly geometry- and draw-bound, NOT pixel-bound.** At Castle Town market (`960×540`, ~2,230 draws), cutting every draw's scissor to 1×1 pixel (`DM_VK_XP_SCISSOR=1`) saved only **~5–7 ms** out of 49 ms — and the main pass barely budged (`19.5 → 19.0 ms`). Dropping 3D scene resolution further (e.g. `360p`) therefore has diminishing returns in Castle Town / Hyrule Field.
2. **Five distinct cost buckets dominate late scenes:**
   - **Mesh-shader emulation path choice (~10–25% FPS swing right now):** Armada Experimental advertises compute-emulated `VK_EXT_mesh_shader` (`0020-tu-emulate-mesh-shaders.patch`), which forces **every render pass containing a mesh draw into Turnip SYSMEM mode** and bypasses Asterwake's own GMEM-friendly `vka_memu.c` batching and optimizations.
   - **Per-draw raw-load light-probe vertex shaders (~30–40% of Castle Town's GPU frame):** `direct_raw_loads` already cut the 201 straight-line vertex shaders by ~43% (`22.0 → 12.4 ms` on A740), leaving **26 vertex shaders with control flow in `main`** + **44 other vertex shaders >20 µs/draw** (e.g. `d14e32c25680db7b`, 102 draws in crowded Castle Town) untouched.
   - **Foliage / turf mesh draws & depth-unoccluded cells (Kokiri Forest, Hyrule Field, Zora's Domain):** In Zora's Domain, a single foliage mesh shader (`a76e4699`, task `b43c34b2a11c2142`) cost **13 ms** drawing leaves hidden behind cave walls; in Hyrule Field, mesh emulation's strided AoS vertex stores + 17-step task binary search cost **~16 ms** on A740.
   - **Dynamic shadow cascade 3 (`64..3000` units):** The game draws cascade 3 out to **3,000 game units** (~410 draws/frame in Castle Town, far more in Hyrule Field), even though `MainField`'s shadow pre-pass fades dynamic shadows completely to 0 at **200 units**.
   - **CPU replay/recording & memory-paging stalls in Castle Town / Hyrule Field:** At Castle Town gate (~3,100 draws/frame), replay recording became the bottleneck on A740, and area traversal causes hitches from guest yield loops, synchronous pool unmaps, and texture/atlas uploads — several proven Asterwake options for these are **missing from Linux defaults today**.


---

## 2. Why Armada Experimental Was Slower (and How to Unlock Its Actual Upside)

Live `odin3` runs on 2026-12-27 (`20261227-131933.log` vs `20261227-132752.log`) confirmed your eye test:
- **System Mesa 26.3.1 (`stable`):** `48.6–50.1 fps` (20.0–20.6 ms/frame)
- **Armada Experimental (`user:armada-turnip`, Mesa 27.0.0-devel `3cab3758`):** `37.3–42.6 fps` (23.4–26.8 ms/frame)

**Root cause (verified in code):**
1. Adreno 830 has **no native Turnip hardware mesh-shader backend** yet. Armada Experimental's `VK_EXT_mesh_shader` comes from **`projects/armada/packages/armada-turnip/patches/0020-tu-emulate-mesh-shaders.patch`**, whose commit message states:
   > *"Task and mesh shaders are compiled as compute shaders that write their outputs into a device-wide ring. A generated vertex shader then pulls one vertex per primitive corner out of the ring in a non-indexed draw, **so render passes containing mesh draws run in sysmem mode.**"*
2. In `vka_dev.c:215,443`, whenever a non-Qualcomm driver advertises `VK_EXT_mesh_shader`, Asterwake enables it (`V.task = 1`) and **turns OFF its own compute emulation (`V.memu = !V.task`)**.
3. That trades Asterwake's heavily OoT-tuned `vka_memu.c` (which pre-runs task/mesh compute *ahead* of the render pass, keeps the main render pass eligible for **Adreno GMEM**, aligns indirect args `DM_VK_MEMU_ARG_ALIGN=1`, crosses render conditions `DM_VK_MESH_EMU_COND=1`, and supports depth-pyramid culling `DM_VK_MESH_OCCLUSION=1` + SoA stores `DM_VK_MESH_EMU_SOA=1`) for Turnip's generic `0020` emulation, which forces the entire ~500-draw main pass into **SYSMEM** (on A740 in `README.md:424`, forcing SYSMEM slowed the main pass and GMEM/autotune beat both).
4. **The free test (zero code change):** Run **Armada Experimental (`user:armada-turnip`) WITH `DM_VK_MESH=0`**. That keeps `armada-turnip`'s real A830 Mesa 27 wins (`0019` early preamble / speculatable loads, `0023` A8xx bindless invalidation, `0024` A8xx LRZ reset after flush, `0025` skip coherent flush/invalidate, newer ir3 compiler) while forcing Asterwake to stay on its faster `vka_memu.c` path. *(Note: `user:gungnir` was removed from `odin3` as buggy / white-screen suspect and is excluded from all testing.)*


---

## 3. Ranked Optimization Opportunities for `odin3`

Levers are ranked by **expected FPS / pacing impact in heavy scenes (Castle Town, Hyrule Field, Zora's Domain, Death Mountain)** vs. **effort & visual trade-off**.

### Tier 1 — Zero-Code Config / Switch Wins (Test Live First)

These already exist in Asterwake's host (`nxhost_0400486024DEC000`) and can be tested immediately via `~/.config/asterwake/0400486024DEC000.env` or live `DM_CTL` (`echo "env KEY=VAL" > ctl.txt`).

| # | Lever | Expected Gain (Heavy Scenes) | Visual / Correctness Impact | Current Linux Status |
| --- | --- | --- | --- | --- |
| **1.1** | **`DM_VK_MESH=0` on `user:armada-turnip`** *(and A/B vs `stable` 26.3.1 and `user:droiddeck-turnip` + `DM_VK_MESH=0`)* | **+10–25% FPS** over stock `armada-turnip`; potentially **+3–8% over Mesa 26.3.1** by unlocking Mesa 27 ir3 + A830 `0019`/`0024`/`0025` without `0020`'s SYSMEM penalty | **None (lossless)** | Unset → `armada-turnip` falls into `0020` trap |
| **1.2** | **`DM_OOT_SHADOW_RANGE=200`** *(live; try `200` first, then `120–150`)* | **−10–20% draws/frame** in Hyrule Field (`2,650 → 2,093–2,382`), **~1–3+ ms GPU** in fields/Castle Town | **Zero in MainField gameplay** (`200` matches `DynamicShadowFarFadeEnd`; cascade 3 actually gets *sharper* because 1000×1000 covers `64..200` instead of `64..3000`). Minor pop-line only in `Common` scenes (title/cutscenes, which fade at 1000). | **Off** (`unset`) |
| **1.3** | **`DM_VK_MESH_EMU_SOA=1` + `DM_VK_MESH_EMU_SEARCH=1`** *(live, `vka_memu` only)* | **~1–4 ms GPU** in foliage/mesh-heavy scenes (Hyrule Field, Kokiri, Zora's Domain). Eliminates 32-lane strided AoS vertex stores/loads and cuts task binary search from fixed 17 steps to `log2(wgs)+1`. | **None (lossless)** — `vka_switches.h:295–296` | **Off** (`default 0`) |
| **1.4** | **`DM_VK_MESH_OCCLUSION=1`** *(live, `vka_memu` only)* | **Big win in occluded scenes** (up to **5–13 ms GPU** in Zora's Domain caves/canyons/Castle Town walls where turf/foliage tasks `99280b7b8aae78df` and `b43c34b2a11c2142` emit cells behind geometry) | **Verify in motion** (depth-pyramid cell culling; watch for slight grass pop on fast camera pans; confirm `shader_edits.bin` has the binding-384 task edit on our `639a4ec90bab` chain) | **Off** (`default 0`) |
| **1.5** | **Missing Adreno/Turnip pacing & CPU switches from `game.tsv:115`:**<br>• `DM_OOT_FPS_UNLOCK=1`<br>• `DM_OOT_SHORT_YIELD=1`<br>• `DM_VK_OOT_LIGHT_ATLAS_PREFETCH=1`<br>• `DM_VK_UNPLACE_ASYNC=1`<br>• `DM_MEM_KEEP_MB=8`<br>• `DM_VK_PSO_ASYNC=1` + `DM_VK_PREDICT=1` | **Major stutter & frame-pacing win** (on A740: `DM_OOT_SHORT_YIELD=1` cut yield bursts `122,528 → 310` and p99 `90.2 → 67.6 ms`; `DM_VK_UNPLACE_ASYNC=1` cut >83 ms gaps by 34%; `LIGHT_ATLAS_PREFETCH=1` stops Castle Town/Hyrule Field cliff flashes; `DM_VK_PREDICT=1` eliminates 2–5 s first-visit hitches in new areas) | **None** (`DM_VK_OOT_LIGHT_ATLAS_PREFETCH=1` *improves* visuals; `DM_VK_PSO_ASYNC=1` trades multi-second freezes in new areas for a few frames of late pop-in) | **All off / absent** from `main_linux.c` & `AppRun` |
| **1.6** | **`DM_VK_PUSH_DELTA=1` + `DM_VK_UB_JOIN=1` + `DM_VK_UB_SHADOWS=1` + `DM_VK_IMG_SAMP_MEMO=1` + `DM_VK_TEX_SCOPED=1`** | **CPU recording win in 3,000+ draw scenes** (Castle Town gate, where `vk-replay` hits ~15–20+ ms). `DM_VK_PUSH_DELTA=1` alone raised A740 Hyrule Field FPS by `+0.5–0.6 fps` and cut >66.7 ms gaps `36 → 25`. | **Test carefully on `odin3` Turnip** (`DM_VK_PUSH_DELTA=1` was left off in `main_linux.c` pending visual verification that Turnip doesn't corrupt descriptors). | **Off** |
| **1.7** | **`DM_VK_REPLAY_NICE=-8` (`errno 13` in log) + CPU governor** | **Modest CPU pacing win** in 3,000-draw scenes. Live logs show `[RED] vk: replay thread priority -8 (DM_VK_REPLAY_NICE): errno 13` (no `CAP_SYS_NICE` / `RLIMIT_NICE`). Also check `odin3` CPU clocks under Game Mode (`conservative` vs `schedutil`). | **None** | Failing with `EACCES` every launch |

### Tier 2 — Player-Tunable Visual/Quality Trade-Offs (Optional Presets for Heavy Areas)

| # | Lever | Expected Gain | Visual Trade-Off |
| --- | --- | --- | --- |
| **2.1** | **`DM_VK_VEGETATION=0` + `DM_VK_MESH_EMU_VCUT=1`** *(live)* | **~2.5–4 ms GPU (+10% FPS)** in Kokiri Forest, Hyrule Field, and castle grounds. *Critical detail from `env_switches.tsv:758`:* without `DM_VK_MESH_EMU_VCUT=1`, `vka_memu` still executes all compute work for the 7 cut vegetation pairs (~25% of mesh draws) and only drops them at draw time; pairing `DM_VK_MESH_EMU_VCUT=1` skips the compute dispatches too. | Noticeably sparser grass/foliage (keeps the 3 pairs that write guest memory) |
| **2.2** | **`DM_OOT_FOLIAGE_DISTANCE=50..75` + `DM_OOT_LOD_SCALE=0.5..0.7`** *(live)* | **~1–3 ms GPU** in wide outdoor views (Hyrule Field, Death Mountain) | Closer grass/bush pop-in; watch for distant Castle Town arch LOD flicker (`README.md:422` saw arch switches at `LOD_SCALE=0.5`, none at `1.0`) |
| **2.3** | **`NX_SCENE=360p`** (`640×360 → 1080p` via NPU or SGSR1) | **~2–5 ms GPU** in fragment-heavier scenes (smaller gain in Castle Town because Castle Town is 85%+ geometry-bound) | Softer 3D picture (`npu540` 960×540 is sharper and only slightly slower) |
| **2.4** | **`DM_FPS_LIMIT=40` or `30`** (on 120 Hz panel) | **Huge thermal & smoothness win:** `odin3` has a **120 Hz panel**, so **40 fps = exact 3-refresh pacing (25.0 ms)** and **30 fps = exact 4-refresh pacing (33.3 ms)**. Keeps SoC cooler and avoids 85–95 °C throttling in long sessions (`README.md:9`: 30 fps dropped phone temp by 11 °C). | Lower target FPS, but rock-solid frame pacing (`DM_OOT_FPS_UNLOCK=1` keeps game speed 1:1) |

### Tier 3 — High-Upside Engineering Work (Host / Translator / Turnip Patches)

If we want **locked 60 fps** in Kokiri Forest AND **40–60 fps** in Castle Town / Hyrule Field / Zora's Domain, the README points directly at the remaining big GPU buckets:

| # | Work Item | Where | Expected Gain | Notes |
| --- | --- | --- | --- | --- |
| **3.1** | **Extend `direct_raw_loads` to the remaining 26 control-flow vertex shaders + 44 >20 µs/draw vertex shaders** | `projects/asterwake/dm/gfx/tools/vk_android_spv.py` (`direct_raw_loads`) | **~3–8 ms GPU** in Castle Town / crowded scenes | `README.md:428` flags this as the #1 open GPU win: `direct_raw_loads` already cut 40 raw-load shaders from `22.0 → 12.4 ms` on A740, and explicitly lists **"the 26 modules with control flow in `main`, and the 44 other vertex shaders above 20 µs a draw (among them `d14e32c25680db7b`, 39 µs a draw over 102 draws when the market is crowded)"** — that single shader alone is ~4 ms on A740. |
| **3.2** | **Port Turnip `[tu-oq-wfi]` (`TU_OQ_WFI=1/2`) to `armada-turnip`** *(accuracy + Castle Town gate speed)* | `projects/armada/packages/armada-turnip/patches/` | **Preserves +11.2 ms GPU win while restoring real occlusion culling** | Today we get the +11.2 ms win via `DM_VK_OCCLUSION=0` (`DM_VK_OCCLUSION_FORCE=1`), which draws ~100–900 extra hidden objects/frame (fine in Kokiri Forest, *untested* at Castle Town gate where ~900 render conditions/frame test those queries — `README.md:188,388`). On A740, Turnip with `[tu-oq-wfi]` batched query waits matched `DM_VK_OCCLUSION=0` (`26.01` vs `26.05 fps`) while keeping real GPU occlusion culling active — in Castle Town gate, real culling + batched waits could **beat** `DM_VK_OCCLUSION=0`. |
| **3.3** | **Profile & optimize top unedited shaders on Adreno 830 (`IR3_SHADER_DEBUG` + `DM_VK_GPUPROF=40`)** | `projects/asterwake` (`shader_edits_optional.bin` / `vk_android_spv.py`) or `armada-turnip` `ir3` | **~2–6 ms GPU** | `README.md:416,418` proved `spirv-opt -O` gains nothing (Mesa already does it), so gains come from **structural SPIR-V rewrites** like `shader_edits_optional.bin`'s early-out on `ea764d91` / `a76e4699` (**−11.5 ms** at Zora's Domain). Candidates named in `README.md:416`: compute `ef4bdc971d323ee0` (184 KB), mesh `3439aaa071d868ae` (197 KB), and pixel shaders `5684f5e658eda176`, `e0eb0a0126fac432`, `774e502511a61a9c`, `15658a7d3ffe9d11` — check `ir3` register spills (`sc`/`lc`) and `mwpc` on Adreno 830 first. |
| **3.4** | **Turnip `HYBRID` A830 autotune (`a8xx-hybrid-autotune`) + `u_trace` pass audit** | `projects/armada` (`a8xx-hybrid-autotune` branch) | **~0–4 ms GPU** | Test `user:armada-turnip` (`DM_VK_MESH=0`) vs `stable` 26.3.1 with `TU_DEBUG=perf` / `DM_VK_GPUPROF=40`. `README.md:424` showed global `sysmem` (`52.6 ms`) and `gmem` (`79.7 ms`) both lost to per-pass autotune (`49.0 ms`) on A740; A830's 12 MB GMEM + `HYBRID` autotune may beat `BANDWIDTH`. |
| **3.5** | **Verify pack shader chain freshness (`v-afeb2fcd504c` vs host `639a4ec90bab`)** | `~/Games/roms/0400486024DEC000-work/android-pack` | **Correctness + shader-edit hit rate** | `pack.tsv` points to `shaders/v-afeb2fcd504c/dmsh_vk.lib` while the host prints `shader chain 639a4ec90bab`. Verify in runtime logs whether `DM_VK_PROFILE_EDITS=1` and `shader_edits_optional.bin` (which match by **module SHA-256 digest**) are matching all 47 + 3 edits on the current pack, or if chain drift skipped edits. |

---

## 4. What Is *Not* Worth Chasing (Already Ruled Out by `README.md`)

Avoid re-testing dead ends already disproven in `README.md`:
- **Running `spirv-opt -O` on translated pixel shaders (`README.md:418`):** 0 gain (`48.5 → 49.1 ms`); Mesa NIR already eliminates dead code and redundant loads.
- **Forcing `TU_DEBUG=gmem` or `TU_DEBUG=sysmem` globally (`README.md:424`):** Both are significantly worse than per-pass autotune (`49.0 ms` auto vs `52.6 ms` sysmem vs `79.7 ms` gmem).
- **Enabling `DM_VK_IMG_PARK=30` (`asterwake-upscale.md` M1b):** Caused pressure-gate eviction of live GPU targets → solid white frame on `odin3` Turnip. Keep off.
- **Enabling `DM_VK_SKIP_FS` (`skip_layers`):** Only `47eb514f6d5e9faf` remains (changed nothing in Castle Town A/B); `5684f5e658eda176` caused white-green glowing slabs on stalls/walls and was removed.
- **Enabling `DM_VK_OQ_SPLIT_PASS=1`:** Qualcomm-driver-only cave-wall workaround; explicitly has **no effect on Turnip** (`game.tsv:236`).
- **Using `armada-turnip` with `DM_VK_MESH=1` (default):** Forces Turnip's compute mesh-shader emulation (`0020`) + SYSMEM render passes, proven slower on `odin3` (37–42 fps vs 48–50 fps).


---

## 5. Phased Execution & Measurement Plan

### Phase 0 — Sanity & Baseline Audit (10 minutes, zero code changes)
1. **Verify `DM_VK_PROFILE_EDITS=1` + `DM_VK_PROFILE_EDITS_OPTIONAL=1` hit count** on `odin3` (launch with `DM_LOG=shader,dev,perf` for 30 s):
   - Confirm how many of the 47 + 3 edits in `shader_edits.bin` / `shader_edits_optional.bin` matched `v-afeb2fcd504c/dmsh_vk.lib` (missing edits cost **~2.5× GPU time** on A740).
   - Confirm `mesh shading` / `mesh draws through compute` lines and check CPU cluster clocks (`scaling_cur_freq`) so CPU recording is not silently throttled.
2. **Capture a clean `DM_VK_GPUPROF=40` + `DM_VK_GPUPROF_SPLIT=1` baseline** in Kokiri Forest AND (once a Castle Town / Hyrule Field / Zora's Domain save is reached) in a heavy outdoor/town scene, with `DM_NVN_TSV` enabled.

### Phase 1 — Controlled Driver & Zero-Code Switch Matrix (30 minutes, `odin3`)
Hold scene fixed, `NX_SCENE=npu540`, `DM_GRAPHICS_SCALE=0`, `DM_VK_NDSR=6`, `DM_VK_OCCLUSION=0`, `DM_VK_OCCLUSION_FORCE=1`, starting cool (<60 °C), 60 s per state:

1. **Driver A/B (with `DM_VK_MESH=0` explicitly set; `gungnir` uninstalled/excluded):**
   - **A:** `stable` (System Mesa 26.3.1)
   - **B:** `user:armada-turnip` (Mesa 27 `3cab3758`) + `DM_VK_MESH=0`
   - *(Control C: `user:armada-turnip` with `DM_VK_MESH=1` to confirm the exact `0020` penalty on the same spot.)*
2. **Lossless host switches on the winning driver (cumulative, live via `DM_CTL` where supported):**
   - `+ DM_VK_MESH_EMU_SOA=1 DM_VK_MESH_EMU_SEARCH=1`
   - `+ DM_OOT_SHADOW_RANGE=200` (verify screenshot diff = 0 in gameplay)
   - `+ DM_VK_MESH_OCCLUSION=1` (verify visual cleanliness in motion, especially Kokiri / Hyrule Field / Zora's Domain)
   - `+ DM_VK_PUSH_DELTA=1` (verify zero texture corruption across camera pans & area loads)
   - `+ DM_VK_UB_JOIN=1 DM_VK_UB_SHADOWS=1 DM_VK_IMG_SAMP_MEMO=1 DM_VK_TEX_SCOPED=1` (measure `vk-replay` CPU ms/frame)
3. **Pacing & traversal switches (route test across area transitions):**
   - `DM_OOT_FPS_UNLOCK=1 DM_OOT_SHORT_YIELD=1 DM_VK_OOT_LIGHT_ATLAS_PREFETCH=1 DM_VK_UNPLACE_ASYNC=1 DM_MEM_KEEP_MB=8 DM_VK_PSO_ASYNC=1 DM_VK_PREDICT=1`
   - Measure >50 ms / >83 ms frame gaps, p95/p99 frame time, and whether any dark/cliff flashes occur.
4. **Optional vegetation A/B (for players wanting 60 fps in fields/forest):**
   - `DM_VK_VEGETATION=0 DM_VK_MESH_EMU_VCUT=1` (compare FPS + screenshot against full vegetation).

### Phase 2 — Bake Verified Wins Into Asterwake Linux Defaults (`projects/asterwake`)
Promote only switches that pass both **measured gain** and **visual soak** on `odin3`:
- In `linux/host/main_linux.c` / `vka_dev.c`:
  - Consider defaulting `DM_VK_MESH=0` on Turnip (since Turnip has no native hardware mesh shaders on Adreno 8xx and `0020` compute emulation forces SYSMEM) until Turnip gets hardware mesh shading.
  - Add any verified lossless general switches (`DM_VK_MESH_EMU_SOA=1`, `DM_VK_MESH_EMU_SEARCH=1`, `DM_VK_PUSH_DELTA=1`, `DM_VK_UNPLACE_ASYNC=1`, `DM_MEM_KEEP_MB=8`).
- In `linux/appimage/AppRun` (or per-game `0400486024DEC000` defaults guarded by `DM_GAME_ID`):
  - Wire verified OoT-specific wins: `DM_OOT_FPS_UNLOCK=1`, `DM_OOT_SHORT_YIELD=1`, `DM_VK_OOT_LIGHT_ATLAS_PREFETCH=1`, `DM_OOT_SHADOW_RANGE=200`, and `DM_VK_MESH_OCCLUSION=1` (if visually clean).
- Rebuild & install the AppImage + push to `geeksville/asterwake:main` so CI builds the updated `armada-prerelease`.

### Phase 3 — Deep GPU Wins for Later Heavy Areas (Only If Needed After Phase 2)
Guided by the Phase 0/1 `DM_VK_GPUPROF=40` breakdown in **Castle Town** and **Hyrule Field**:
1. **Castle Town gate check (`DM_VK_OCCLUSION=0` vs `[tu-oq-wfi]`):**
   - Measure draw count and GPU ms at Castle Town gate (~900 render conditions). If drawing all ~900 occluded objects costs >4 ms, port the `[tu-oq-wfi]` batched query-wait patch into `armada-turnip` so we get *both* zero per-query WFI stalls *and* real GPU occlusion culling (`DM_VK_OCCLUSION=1` + `TU_OQ_WFI=2`).
2. **Extend `direct_raw_loads` (`vk_android_spv.py`):**
   - Target the 26 vertex shaders with control flow in `main` and the top >20 µs/draw vertex shaders (starting with `d14e32c25680db7b`). Validate every rewritten module in Asterwake's SPIR-V interpreter test suite (`test_vk_gmem_direct.py`) before benchmarking on `odin3`.
3. **Audit top unedited shaders on Adreno 830 (`IR3_SHADER_DEBUG`):**
   - Inspect `ef4bdc971d323ee0` (compute), `3439aaa071d868ae` (mesh), and top fragment shaders for `ir3` spills / early-out opportunities (analogous to `shader_edits_optional.bin`).

---

---

## 7. Phase 0 & Phase 1 Measured Results (2026-12-27, `odin3`)

All runs on `odin3` Game Mode via `asterwake oot` (`AppId 2894462562`, `nxhost_0400486024DEC000` built at `f8697487` with `DM_VK_NDSR=6` async `960×540 → 1920×1080` NPU CuNNy, `DM_VK_OCCLUSION=0` + `DM_VK_OCCLUSION_FORCE=1`, 1100 MHz GPU, isolated per-driver `DM_VK_PCACHE`, Kokiri Forest spawn `~2,400 draws/frame`).

### Phase 0 Audit Findings
- **Profile shader edits confirmed active:** `validated shader optimization applied` hit **57 times** on `shaders/v-afeb2fcd504c/dmsh_vk.lib` (chain `639a4ec90bab`, 42,848 shaders).
- **OoT observation gates verified present on Linux:** `linux/host/CMakeLists.txt:45` already globs `dm/host/android/*.c` (including `oot_shadow.c`, `oot_foliage.c`, `oot_wide.c`), and `main.obs.tsv` has the `0x712f60` `OBS_OOT_SHADOW` gate. In Phase 1 Run B2, the `oot shadow:` log line was only hidden because `misc` was not in `DM_LOG` (and Kokiri Forest has little far-cascade geometry; Hyrule Field / Castle Town gain the `−10–20%` draw drop).
- **`user:gungnir` uninstalled** from `~/.local/share/armada/turnip/gungnir` and `~/.cache/armada-turnip/gungnir.json`.

### Phase 1 Matrix (Kokiri Forest Spawn, Identical Binary `f8697487`)

| Run | Configuration | FPS | GPU busy p50/p90 | Frame p50/p95 | `passes` / `mesh` (`GPUPROF`) | Recording (CPU) | Visuals |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| **A** | `user:armada-turnip` + `DM_VK_MESH=1` (default `0020` SYSMEM) | **40.2–40.7** | **22.8 / 23.3 ms** | ~24.8 ms | `17.34 / 12.45 ms` | `21.9 (12.5) ms` | Clean (`luma 97.1`) |
| **C2** | `stable` System Mesa 26.3.1 (`vka_memu.c`, warm) | **44.4–44.6** | **20.8 / 21.2 ms** | ~22.4 ms | `10.92 / 4.65 ms` | `19.8 (13.8) ms` | Clean |
| **B0** | **`user:armada-turnip` + `DM_VK_MESH=0` (`vka_memu.c`)** | **44.9–45.3** | **20.3 / 20.7 ms** | ~22.2 ms | `10.47 / 4.65 ms` | `19.5 (13.8) ms` | Clean (`luma 94.1`) |
| **B1** | B0 + `DM_VK_MESH_EMU_SOA=1` + `DM_VK_MESH_EMU_SEARCH=1` | **45.8–46.3** | **20.1 / 20.5 ms** | ~21.6 ms | `10.50 / 4.55 ms` | `19.4 (13.8) ms` | Clean (`luma 95.2`) |
| **B3** | B1 + `DM_VK_MESH_OCCLUSION=1` | 45.5–45.9 | 20.2 / 20.6 ms | ~22.0 ms | `10.55 / 4.57 ms` | `19.6 (13.8) ms` | Clean (no gain in open Kokiri; re-test in Zora's Domain) |
| **B4** | B3 + `DM_VK_PUSH_DELTA=1` | 45.9–46.1 | 20.2 / 20.5 ms | ~21.9 ms | — | **`19.3 (13.3) ms`** | Clean (`luma 93.2`, zero corruption) |
| **D** | B4 + `UB_JOIN` + `UB_SHADOWS` + `IMG_SAMP_MEMO` + `TEX_SCOPED` + `LIGHT_ATLAS_PREFETCH` + `MEM_KEEP_MB=8` + `FPS_UNLOCK` + **`UNPLACE_ASYNC=1` + `SHORT_YIELD=1`** | 43.1–43.5 *(−2.5!)* | 20.1 / 20.4 ms | **22.53 / 27.29 ms** | `9.65 / 4.43 ms` | `17.8 (13.0) ms` | Clean (`luma 96.3`) — `UNPLACE_ASYNC`/`SHORT_YIELD` hurt pacing on Linux |
| **D2** | Same as D **without `UNPLACE_ASYNC`, `SHORT_YIELD`, `FPS_UNLOCK`** | **45.7–46.0** | **20.1 / 20.4 ms** | **21.54 / 23.91 ms** | **`10.03 / 4.47 ms`** | **`18.8 (12.7) ms`** | Clean (`luma 95.9`) |
| **D3** | **Winner (lossless):** D2 + **`DM_OOT_FPS_UNLOCK=1`** (no `GPUPROF`) | **46.3–46.6** *(+15% vs A!)* | **20.0 / 20.2 ms** | **21.38 / 23.73 ms** *(max 26.6)* | — | **`18.5 (12.5) ms`** (`7.78 µs/draw`) | **Pixel-identical to B0** (`artifacts/oot-p1/runD3-small.jpg`) |
| **B5** | Optional: B4 + `DM_VK_VEGETATION=0` + `DM_VK_MESH_EMU_VCUT=1` | **49.6–50.0** | **18.5 / 18.9 ms** | ~20.2 ms | `10.25 / 3.10 ms` | `17.7 (13.1) ms` | Strips tree-canopy leaves (bare branches; do NOT default) |

### Key Conclusions for Phase 2
1. **`DM_VK_MESH=0` on Turnip is a clear, lossless win (+4.6 fps / −2.5 ms GPU on `armada-turnip`)** and lets `user:armada-turnip` cleanly beat System Mesa 26.3.1 (`45.3` vs `44.5 fps`, `20.3` vs `20.8 ms` GPU).
2. **The full lossless D3 stack hits 46.3–46.6 fps (20.0/20.2 ms GPU, 21.38/23.73 ms frame time, −1.3 ms CPU recording)** with **pixel-identical visuals** (`artifacts/oot-p1/runD3-small.jpg` vs `runB0-m0-small.jpg`).
3. **Do NOT default `DM_VK_UNPLACE_ASYNC=1` or `DM_OOT_SHORT_YIELD=1` on Linux:** together they cost ~2.5 fps and +3.4 ms p95 frame time (leaving `VK_EXT_map_memory_placed` active in D2/D3 was both faster and tighter).
4. **Do NOT default `DM_VK_VEGETATION=0`:** it strips all tree canopies in Kokiri Forest (bare branches).
5. **Phase 2 completed & verified (2026-12-27, `projects/asterwake` commit `0cc21d24`):**
   - Baked the verified lossless D3 defaults (`DM_VK_MESH=0`, `DM_VK_MESH_EMU_SOA=1`, `DM_VK_MESH_EMU_SEARCH=1`, `DM_VK_PUSH_DELTA=1`, `DM_VK_UB_JOIN=1`, `DM_VK_UB_SHADOWS=1`, `DM_VK_IMG_SAMP_MEMO=1`, `DM_VK_TEX_SCOPED=1`, `DM_MEM_KEEP_MB=8`, plus OoT-guarded `DM_OOT_FPS_UNLOCK=1`, `DM_VK_OOT_LIGHT_ATLAS_PREFETCH=1`, `DM_OOT_SHADOW_RANGE=200`) into `projects/asterwake/linux/host/main_linux.c` with explicit comments noting they were tested only on OoT and other games might differ, and updated `linux/README.md`.
   - Verified end-to-end on `odin3` via Steam `asterwake oot` (`user:armada-turnip`) with **zero manual tuning overrides**: `DM_VK_MESH=0` active, `oot shadow: 3 cascades ... (shadow range 200)` firing cleanly, **45.6–46.1 fps**, **GPU busy p50/p90 20.1 / 20.5 ms**, **replay recording CPU 12.5 ms** (`7.71 µs/draw`), `NDSR Armada NPU` HTP avg **2.15 ms** (0 errors), and clean screenshot (`mean_luma=95.47`, `clip250=0.06%`, visually verified in `artifacts/oot-p1/p2-verify-small.jpg`).



### Live White-Screen & Missing-Speech-Bubble Forensics (2026-12-27)
During extended play on `odin3`, two upstream/experimental bugs were captured live via `DM_CTL` (`DM_VK_TEX_STATS`, `DM_VK_SB_PEEK`, `DM_VK_DISPATCH_SKIP_KEY`, `DM_VK_GPUPROF_LIST`):
1. **White screen (3D world blows out to pure white over ~5–20 s behind crisp 1080p HUD; occurs on both Mesa 26.3.1 and `armada-turnip`, with or without NPU, with or without `DM_VK_OCCLUSION=0`):**
   - **Not NaN/Inf:** `DM_VK_TEX_STATS` on tone-map `99d1ecbf2947464b` and prefilter `d8e44942cf959e13` showed **0 NaNs, 0 Infs**, but **finite HDR runaway**: the 128×128 dynamic environment cubemap (`serial 4315` → prefiltered `serial 4159`) climbed linearly forever at `~+0.066/frame` (`1984 → 2336 → 2880 → 3328 → 4288 → 9856`), pushing the 960×540 HDR target (`serial 13115`) to max `B10G11R11` (`65,024`).
   - **Exact two `AglShader.sharcb` compute shaders isolated live:**
     - Skipping **only `21d9f83e6027c565`** (SH sky-dome integration via `OpAtomicCompareExchange` into OoT's 192-byte SH lighting buffer `0x434a757f00`) **completely froze `serial 4315`'s growth** (`(9856, 12160, 15104)` flat across 360 frames, 0% growth).
     - Skipping **only `6e28359aa3558f61`** (`16×16` scene/exposure analysis via `OpAtomicCompareExchange` into `0x434fdfe000`) immediately dropped `serial 4315` by **an exact 8.00× (`2^3` EV stops)**: `9472 → 1184`, `6464 → 800`, `5760 → 720`, snapping back `×8` on re-enable.
   - **`DM_VK_SB_PEEK` finding (`20261227-160157.log`):** at frame 900 (normal), `21d9f83e6027c565` left normal SH sums (`0.813, 1.049, 1.614`) in words 12–35 of `0x434a757f00` and `6e28`'s buffer `0x434fdfe000` held `~103` (`word 4 = 0.574`); once white (frame 7458), `6e28`'s buffer had climbed to `120,810 / 164,242 / 264,510` (`word 4 = 426.68 → 426.74`, growing every frame).
2. **Missing speech bubbles during NPC dialogue (`20261227-160555.log`):**
   - `DM_VK_TEX_STATS=2f9948fcc9c860a7` showed the 140×96 R8 GPU-rendered dialogue mask (`serial 103620`, `flags 0x8`, `gpu_owned 1`) was **100% zero (`max x 0`)**, while the font atlas (`serial 4973`) was normal (`max 0.79`).
3. **Action taken in `main_linux.c`:** trimmed defaults back to the upstream-safe core (`DM_VK_MESH=0` + `PROFILE_EDITS` + `RAWLOAD` + `RC_GPU` + `MESH_PAYLOAD_DIRECT` + `REPLAY_HOT` + `FIRST_EDGES_AFTER_UPLOAD` + `DM_MEM_KEEP_MB=8`, plus OoT `LIGHT_ATLAS_PREFETCH` + `SHADOW_RANGE=200`), dropping all 7 experimental upstream-off switches (`PUSH_DELTA`, `UB_JOIN`, `UB_SHADOWS`, `IMG_SAMP_MEMO`, `TEX_SCOPED`, `MESH_EMU_SOA`, `MESH_EMU_SEARCH`) and `DM_OOT_FPS_UNLOCK` to eliminate them as corruption suspects while keeping the full `+4.6 fps` `DM_VK_MESH=0` win.

## 6. Success Criteria & Guardrails

- **Kokiri Forest (`960×540 → 1080p` NPU CuNNy):** Target **55–60 fps** sustained (up from 40–50 fps today, 25.1 fps M0 baseline).
- **Heavy later areas (Hyrule Field / Castle Town / Zora's Domain):** Target **40+ fps** sustained (clean 3-refresh lock on Odin 3's 120 Hz panel) with zero >100 ms traversal hitches once pipelines are warm.
- **Correctness guardrails:**
  - Every switch change verified with screenshots + `mean_luma` + visual check in motion (no white frames, no missing foliage, no cliff/lighting flashes, no descriptor corruption).
  - Always check `/proc/<pid>/maps` (`libvulkan_freedreno.so` path) and `/etc/armada/game-tweaks.json` before recording numbers.
  - Record validated A/B tables in `docs/benchmarks.md` and keep raw logs/screenshots under git-ignored `artifacts/`.


