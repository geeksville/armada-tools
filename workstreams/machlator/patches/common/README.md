# patches/common — general Darwin & Foundation fixes for Machlator

Game-agnostic fixes for upstream Machlator `main`, applied by `tools/build-machlator.sh`.

**The first eleven patches (`0001`–`0011`) are merged upstream** via
[K1rAQu/Machlator#83](https://github.com/K1rAQu/Machlator/pull/83) ("games in Java
(Project Zomboid)", merge commit `a09a507`, 11 commits `e872da4`..`82be4ee` on
upstream `main` `d5088dd`), so their `.patch` files were deleted on 2026-12-19.
For the record:

| Merged patch | Upstream commit |
| --- | --- |
| `0001` `dladdr()` from the guest image-range table | `e872da4` |
| `0002` register `___clear_cache` alongside `sys_icache_invalidate` | `531c1c7` |
| `0003` track non-RWX `MAP_JIT` reservations so JIT fault dispatch sees committed chunks | `011dde7` |
| `0004` `CFStringCreateMutable`, `CFStringAppendCString`, `CFStringNormalize` | `bc1fe16` |
| `0005` honour requested encoding in `CFStringGetCString` / `CFStringGetCStringPtr` | `170cb84` |
| `0006` parse top-level string `<array>` values in `Contents/Info.plist` | `febc685` |
| `0007` implement `NSBlockOperation` | `5593b9b` |
| `0008` implement the `objc/runtime.h` reflection API | `add4044` |
| `0009` system-framework CFBundles (OpenGL/Cocoa/HIToolbox), `NSSelectorFromString`, TIS & CGDisplay shims | `e539a82` |
| `0010` `iokit_hid`: virtual Xbox 360 `VersionNumber` 0 + HID Hat Switch for the D-pad | `37a1780` |
| `0011` export `_mach_task_self()` alongside `_mach_task_self_` | `82be4ee` |

**Merged upstream (PR #105 / PR #106; patch files deleted 2026-12-20):**

| Merged patch | Upstream commit |
| --- | --- |
| `0012` Linux XRandR display refresh rate (`set_screen_rate`) | `4dd9759` (PR #105, merge `c17d97b`) |
| `0013` `addScheduledHandler:` runs on submit (`mlr-mtl-sched`) | `6f5ad27` (PR #105) |
| `0014` Linux `GAMESCOPE_FPS_LIMIT` / `MLR_FPS_LIMIT` frame limit | `53019de` (PR #105, merge `0859696`) |
| `0015` drawable-present worker skips `in_flight::wait()` | `06547e6` |
| `0016` ask for a 4th swapchain image when the surface allows it | `9555967` |
| `0017` gate `GAMESCOPE_FPS_LIMIT` on `GAMESCOPE_LIMITER_FEEDBACK` | `43674df` (PR #106, merge `bb396e7`, 2026-12-21) |

**Merged upstream (PR #118 / PR #128; patch files deleted 2026-12-21):**

| Merged patch | Upstream commit |
| --- | --- |
| `optimize/0004` prove non-negative scalar allocas + fold `(x * C) / C` | `19431dd` (PR #118, merge `32f8645`, follow-up `43ba868`) |
| `optimize/0005` selective push-descriptor `uvec4` loop UBOs on Turnip | `6de3ff1` (PR #118, merge `32f8645`) |
| `fixes/0001` match `CAMetalLayer.pixelFormat` sRGB on direct-swapchain presents | `e1ae448` (PR #128, merge `857a75d`, follow-up `2439b49` "no sRGB swapchain on Android or with generated frames") |

**Merged upstream (PR #155, merge `7226e81`; patch files deleted 2026-12-31):**

| Merged patch | Upstream commit |
| --- | --- |
| `fixes/0001` refuse allocations past the device limits or the RAM headroom (alloc guard) | `1b4481c` |
| `fixes/0002` `-[NSData initWithBytesNoCopy:length:freeWhenDone:]` | `2965902` |
| `fixes/0003` decode PNG and JPEG in `NSBitmapImageRep -bitmapData` | `9c7178f` |
| `fixes/0004` MSL `size_t` template parameters (`spvUnsafeArray`) and matrix helper return types | `348bae7` |
| `fixes/0005` release `NSBitmapImageRep` with the caller's autorelease pool | `75ee27d` |
| `fixes/0006` register `___fpclassify*`, `_mblen` and missing `__Unwind_*` symbols | `e383cf9` |

All six were verified present in upstream `main` `250e0c3` (`0.6.72`) on 2026-12-31 by marker
grep (`MACHLATOR_MEM_RESERVE_MIB`/`never_fits`, both `initWithBytesNoCopy` inits registered,
`img::decode_image` inside `bitmap_rep_pixels`, `ptrdiff_t`/`ret_matrix`/`saturationMatrix`,
`set_pool_managed(rep`, the full `___fpclassify*`/`_mblen`/`__Unwind_*` registrations).

The `pr-zomboid` fork branch (`geeksville/Machlator`, `82be4ee`) was the source of
the merged eleven-commit series; upstream `main` contains it, PR #77
(OpenGL-over-host-EGL, `1f35646`), PR #105, PR #106, PR #118, PR #128, PR #129 and PR #155.
The dev base refreshed on 2026-12-24 was `8db20c3` (`0.5.93`); **the dev base refreshed on
2026-12-31 is upstream `main` `250e0c3` (`0.6.72`, 316 commits after `8db20c3`).**

**Still applied on top of upstream `250e0c3`** (re-verified 2026-12-31: each applies cleanly
with `git am -3`, no manual resolution; `kShaderCacheVersion` is bumped from upstream
`73 → 74` by `optimize/0001`; the exported files apply cleanly in this order):

| Patch | What it fixes |
| --- | --- |
| `optimize/0001-air-lower-StageArgs-slot-loads-through-one-shared-re.patch` | Lower `StageArgs` slot loads through one shared read-only array deref (NIR vectorizes adjacent texture/sampler/buffer slots into `ldg.u32 ..., 4`; preamble shrinks ~15–30%; `kShaderCacheVersion` `73 → 74`) |
| `optimize/0002-linux-detect-Turnip-via-VK_DRIVER_FILES-VK_ICD_FILEN.patch` | On a Linux system Vulkan loader (`cfg.vk_driver_lib` empty), detect Turnip via `VK_DRIVER_FILES`/`VK_ICD_FILENAMES` so Mesa's `shader_cache/driver_cache` is enabled without forcing `TU_DEBUG=sysmem` (rebased onto the `compiler_cache_tag()` code) |
| `optimize/0003-metal-sort-a-render-pass-s-PSOs-by-use-in-the-GPU-pr.patch` | GPU profile pass trace tracks per-PSO draws/vertices, sorts the pass description heaviest-first (so `GPU top` and `dump_heavy_shaders` name the workhorse PSOs instead of Draw 0/1) and logs a one-time `GPU pass PSOs` breakdown; validated on Len's Island Phase 2 (`docs/plans/lens-optim.md`) |

The `pr-factorio` fork branch (`geeksville/Machlator:pr-factorio`, `e383cf9`, based on `8db20c3`)
was merged upstream as [K1rAQu/Machlator#155](https://github.com/K1rAQu/Machlator/pull/155)
(merge `7226e81`). The earlier fork branches `pr-8fps`, `pr-lens-l2`, `pr-speedups`,
`pr-valheim` and local `pr-presentation` remain in history. A build of `250e0c3` + these 3
`optimize/` patches + 1 `patches/jvm/` patch is `machlator-dev 0.6.72-dev+g250e0c3`
(built and installed on `odin3` 2026-12-31; the A/B against the packaged 0.6.53-1 is recorded
in `docs/plans/odin3-gpu-bottleneck-plan.md` §5.6).

Rebase notes for `8db20c3` (all three were authored against `2439b49`; re-verified and
**re-exported with `git format-patch` against `250e0c3` on 2026-12-31** after a `git am -3`
rebase in a scratch worktree — each now applies cleanly with plain `git apply`):

- `optimize/0001`: upstream added `emit_exact_ubo_load()` / `row_number()` / `emit_row_load()` right
  after `emit_stage_args_load()` in `air_lower_memory.cpp`, the spot where our patch inserts
  `emit_stage_args_word()` — resolution keeps both (upstream's three functions first).
- `optimize/0002`: upstream rewrote the `driver_cache` comment ("one per driver package"); our
  `turnip_cache` logic is unchanged (`cfg.vk_driver_lib.empty()` + `VK_DRIVER_FILES`/`VK_ICD_FILENAMES`).
- `optimize/0003`: applied cleanly, no changes.
- `patches/jvm/fixes/0001` (`-XX:+UseZGC` from a game's `JVMOptions`) is **obsolete and deleted**:
  0.5.93's `runtime/engines/java/java_vm.cpp` turns ZGC off itself (`-XX:-UseZGC` in `_JAVA_OPTIONS`)
  when the 4 TiB heap address cannot be mapped. See `patches/jvm/README.md`.
