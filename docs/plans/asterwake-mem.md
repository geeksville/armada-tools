# Asterwake Guest Pool Aliasing (`msm_gem_fault`) & 3D Slice Views Plan

## Goal

Fix two rendering correctness bugs in Asterwake running *The Legend of Zelda: Ocarina of Time* (`0400486024DEC000`) bare on ARM64 Linux handhelds with Qualcomm Adreno GPUs (`odin3`, Linux 7.4.0, Mesa Turnip / `msm` DRM):

1. **Black vertical terrain bars / spikes** (e.g. inside Deku Tree `2F` and after area transitions).
2. **Unbound `shape 0x9` (`sampler2DArray`) views of 3D textures** (`[RED] vk: shader 9b310b3349825e9a / c0aff0eee66cda0f ... has no view of shape 0x9`).

---

## Bug 1: Black Vertical Terrain Bars (`msm_gem_fault` Split-VMA Aliasing)

### Symptom

In Deku Tree `2F` (and after area loads), terrain depth-prepass shader pairs (`5ccdd001a21f5594` / `c85555a82fd0d009` and `77911cd343997d74` / `e55bcc53f003046a`) and matching colour passes draw tall black vertical spikes across the viewport. Skipping those terrain fragment shaders via `DM_VK_SKIP_FS` removes the black bars (`27,093/28,800` black pixels in the sample band drop to `445/28,800`), and forcing `DM_VK_TEX_RELOAD` on the `260x260` streamed terrain height/hole/blend textures (`IDs 6112..6123` at `0x437c26c000..0x437c7de000`) fills the screen with terrain spikes—proving CPU reads of those placed pool addresses return corrupted bytes.

### Root Cause

1. **Placed guest pools backed by `msm` GEM objects:** Asterwake maps NVN memory pools in-place at their guest virtual addresses using `VK_EXT_map_memory_placed` (`dm/gfx/vk_android/vka_mem.c`), which Turnip backs with `/dev/dri/renderD128` `msm` GEM buffer objects.
2. **VMA splitting from dirty-page tracking:** After uploading CPU-tracked textures, `dm/gfx/nvn/nvn_dirty.c` calls `mprotect(..., PROT_READ)` to trap subsequent guest CPU writes. Each `mprotect` splits the placed `/dev/dri/renderD128` VMA into separate sub-VMAs (e.g. 226 split pieces across a 201.95 MiB pool `[0x437bb40000, 0x4388532000)`).
3. **`msm_gem_fault` offset bug + shrinker PTE eviction:**
   - On Linux 7.4.0, `msm_gem_fault` computes the faulting page index inside the GEM buffer object using `(vmf->address - vma->vm_start) >> PAGE_SHIFT` rather than `vmf->pgoff - drm_vma_node_start(&obj->vma_node)`.
   - `vka_mem.c:prefault()` attempts to avoid split-VMA faults (originally encountered on Android `kgsl`) by reading every 4 KiB page while the placed mapping is still a single VMA (`MADV_POPULATE_READ` returns `EINVAL` on `/dev/dri/renderD128`).
   - During real gameplay area transitions, Linux memory reclaim runs `msm_gem_shrinker_scan` / `msm_gem_evict`, calling `drm_vma_node_unmap` (`unmap_mapping_range`) and zapping CPU PTEs of idle `MSM_MADV_WILLNEED` GEM objects while their VMAs remain split.
   - Any subsequent guest CPU write or host `memcpy` texture upload (`vka_tex.c`, `vka_draw.c:cpu_read`) on a split sub-VMA faults in `msm_gem_fault` and **aliases every split sub-VMA back to page 0 of the GEM buffer object**.
4. **Live verification:**
   - `DM_VK_RANGE_WATCH` on the live game process confirmed direct CPU/GPU divergence on split VMAs across multiple segments (`0x437bb40000` and `0x428fe70000`): at `0x437c338000` (texture ID `6114`), GPU `vkCmdCopyBuffer` from the segment's `VkBuffer` read valid `7f7fff80...` (`RGBA8`) texels while CPU `memcpy` read `00000003 00000000...` (matching page 0 at `0x437bb40000`).
   - Turnip's exported `OPAQUE_FD` / `DMA_BUF` (`vka_fd_alias.h`) also uses `msm_gem_vm_ops` (`msm_gem_fault`) and exhibits the same page-0 aliasing when split before faulting.
   - `/dev/dma_heap/system` DMA-BUFs use `system_heap_mmap` (honouring `vmf->pgoff` and immune to `msm_gem_evict` PTE zapping): standalone tests on `odin3` confirmed that splitting a `/dev/dma_heap/system` mapping with `mprotect` before touching any page—and mapping at non-zero `mmap` page offsets—faults every split VMA to its exact physical page, imports into Turnip cached host-visible `memType 1` (`DEVICE_LOCAL | HOST_VISIBLE | HOST_COHERENT | HOST_CACHED`) with `bufferDeviceAddress`, and is coherent both ways between CPU `mmap` and GPU commands.


### Where to Fix Bug 1: Turnip (`armada-turnip`) vs Armada Kernel (`drm/msm`) vs App (`Asterwake`)

Fixing `VK_EXT_map_memory_placed` below the application layer is strictly better than an Asterwake-only workaround: any Linux app on Adreno/`drm/msm` that uses `VK_EXT_map_memory_placed` together with page-granularity `mprotect` write-tracking or guard pages (FEX/Wine/ntdll, vkd3d-proton, DXVK, Eden/Yuzu, Asterwake) hits the exact same silent page-0 corruption whenever split sub-VMAs fault.

We evaluated all three layers against `odin3` (Linux 7.4.0, `projects/armada/packages/armada-turnip` at Mesa `3cab3758c7c1`, and `projects/armada/packages/kernel`):

#### Option 1 — Canonical 2-Line Upstream Linux Kernel Fix (`drm/msm`)

Upstream Linux recently fixed this exact bug in commit `417c66eeebc96421b0001542c5b8bb21f51860e9` (*"drm/msm/gem: Deal with partial mmap's in fault path"*, Rob Clark, post-7.4), which is not yet in `projects/armada/packages/kernel/patches/` (`BASE.env` = `VERSION=7.4`):

```diff
--- a/drivers/gpu/drm/msm/msm_gem.c
+++ b/drivers/gpu/drm/msm/msm_gem.c
@@ -391,8 +391,8 @@ vm_fault_t msm_gem_fault(struct vm_fault *vmf)
        goto out_unlock;
    }

-   /* We don't use vmf->pgoff since that has the fake offset: */
-   pgoff = linear_page_delta(vma, vmf->address);
+   pgoff = linear_page_index(vma, vmf->address) -
+       drm_vma_node_start(&obj->vma_node);

    /* Grab pages references now, as inserting pages below involves
     * reclaiming pages, which isn't safe to do while holding locks
```

- **Pros:** Fixes every native `msm` GEM mapping and exported `msm` DMA-BUF OS-wide in 2 lines; preserves `MSM_BO_CACHED_COHERENT` (`IOMMU_CACHE` / GPU SLC caching) and `MSM_BO_NO_SHARE` (shared `drm_gpuvm` `dma_resv` on `VM_BIND`); makes `vka_mem.c:prefault()` unnecessary for correctness because lazy faults and post-shrinker faults on split sub-VMAs compute the exact BO page index.
- **Cons:** Requires building and deploying a new Armada OS kernel image (`rpm-ostree` / boot image update) rather than hot-testing in userspace, and does not help users running Turnip on older kernels until they update. (Note also that `/dev/dri/renderD128` remains an on-demand `VM_PFNMAP` mapping where `MADV_POPULATE_READ` returns `EINVAL`.)

#### Option 2 — Surgical Fix to `VK_EXT_map_memory_placed` in Turnip (`armada-turnip`)

We verified live on `odin3` that if Turnip allocates a BO from `/dev/dma_heap/system` (`DMA_HEAP_IOCTL_ALLOC`), imports it into `dev->fd` via `drmPrimeFDToHandle`, and maps it through Turnip's existing `msm_bo_map()` path (`mmap(placed_addr, bo->size, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, dev->fd, MSM_INFO_GET_OFFSET)`):

1. **Bypasses `msm_gem_fault` completely and eliminates `prefault()`:** In the kernel, `drm_gem_mmap_obj` calls `msm_gem_object_mmap()`, which branches on `drm_gem_is_imported(obj)` and delegates directly to `dma_buf_mmap(obj->import_attach->dmabuf, vma, 0)` -> `system_heap_mmap()`. `system_heap_mmap()` calls `remap_pfn_range()` **eagerly during `vkMapMemory2KHR`**, installing every PTE synchronously with zero page faults, preserving exact physical page offsets across pre-touch/post-touch `mprotect` VMA splits, and making the mapping immune to `msm_gem_shrinker` / `msm_gem_evict` PTE zapping.
2. **Self-disabling runtime kernel probe (`needs_placed_dmaheap_workaround`):** At physical-device init (`tu_knl_drm_msm_load`), Turnip can run a ~20 µs 2-page (8 KiB) probe on `dev->fd`: allocate a 2-page `msm` GEM BO, `mmap` without touching, split page 1 with `mprotect(..., PROT_READ)` -> `PROT_READ | PROT_WRITE`, write distinct sentinels to page 1 and page 0, and check whether page 0 aliased page 1. On unpatched kernels (`<= 7.4`), the flag enables the `/dev/dma_heap/system` path; once a kernel carries `417c66eeebc9`, the probe passes and Turnip automatically uses native `msm` GEM BOs with zero overhead.

3. **Hardware cache coherency & `VM_BIND` constraints (verified on `odin3`):**
   - In `drivers/gpu/drm/msm/msm_gem.c:1328`, `msm_gem_import()` hardcodes `MSM_BO_WC` rather than `MSM_BO_CACHED_COHERENT`, so `msm_gem_prot()` omits `IOMMU_CACHE` on GPU Stage-1 SMMU PTEs (`ATTRINDX_NC` instead of `ATTRINDX_CACHE`), while `system_heap_mmap()` maps CPU PTEs Write-Back Cached (and Turnip sets `has_cached_non_coherent_memory = false` on ARM64 in `tu_device.cc:1794`).
   - We ran a pinned zero-syscall ARM64 assembly hot-L1D race probe on `odin3` (CPU 7 priming a `/dev/dma_heap/system` cacheline into L1D and spin-polling a GPU doorbell without syscalls while Adreno 830 overwrote the line via `vkCmdFillBuffer`): CPU 7 immediately observed the new GPU value (`primed=0x22222222 -> after_doorbell=0xdeadbeef`), confirming SM8750's `dma-coherent` GPU SMMU snoops CPU L1/L2 caches even without `IOMMU_CACHE`.
   - However, omitting `IOMMU_CACHE` bypasses SoC SLC caching for GPU accesses, and imported DMA-BUFs cannot set `MSM_BO_NO_SHARE` (`tu_knl_drm_msm.cc:679`), meaning each imported BO carries an external `dma_resv` lock per `VM_BIND` submit instead of sharing the single `drm_gpuvm` reservation object. Therefore, Turnip **must scope `/dev/dma_heap/system` strictly to placed-map candidates**, never all BOs.
4. **Two concrete Turnip implementation shapes (`tu_knl_drm_msm.cc`):**
   - **Shape 2A — Scoped `msm_bo_init` allocation (mirrors `tu_knl_kgsl.cc:bo_init_new_dmaheap`):** Because Vulkan's `vkAllocateMemory` has no `PLACED` flag (`VK_MEMORY_MAP_PLACED_BIT_EXT` only appears later at `vkMapMemory2KHR`), check `dev->physical_device->needs_placed_dmaheap_workaround && dev->vk.enabled_features.memoryMapPlaced` in `msm_bo_init` (for non-`TU_BO_ALLOC_INTERNAL_RESOURCE`, non-`TU_BO_ALLOC_GPU_READ_ONLY`, non-dedicated-`VkImage` host-visible allocations). Apps that do not enable `memoryMapPlaced` are 100% untouched; internal driver BOs and dedicated images keep `MSM_BO_CACHED_COHERENT | MSM_BO_NO_SHARE`; no `gem_handle` migration is needed; works on both `has_vm_bind` and legacy kernels.
   - **Shape 2B — Lazy backing swap inside `msm_bo_map(..., placed_addr != NULL)` (`has_vm_bind`):** Leave `msm_bo_init` untouched so even non-placed `VkBuffer`/`VkImage` heaps inside a `memoryMapPlaced` app keep `MSM_BO_CACHED_COHERENT | MSM_BO_NO_SHARE`. Only when `msm_bo_map` is actually called with `placed_addr != NULL` (and `needs_placed_dmaheap_workaround && has_vm_bind` on a non-imported, never-mapped BO), allocate a `/dev/dma_heap/system` fd, serialize `msm_common_gem_close(old_handle)` + `drmPrimeFDToHandle(dmabuf_fd, &new_handle)` under a device handle lock so DRM's `idr_alloc` reuses the same `bo->gem_handle` slot in `device->bo_map` (preserving all existing `struct tu_bo *` pointers already stored in `mem->bo` and `buffer->bo`), rebind `bo->iova` in place with `tu_map_vm_bind(dev, MSM_VM_BIND_OP_MAP, ..., bo->iova, bo->gem_handle, 0, bo->size)`, and proceed with `mmap(placed_addr, ..., dev->fd, offset)`. (If `new_handle != old_handle` or `/dev/dma_heap/system` is unavailable, gracefully fall back or keep `Shape 2A`.)

#### Option 3 — App-Only Workaround in Asterwake (`vka_mem.c`)

Allocating `/dev/dma_heap/system` directly in Asterwake's `vka_mem.c` (using the `fd_alias` unplace/join lifecycle) works without touching the driver or kernel, but duplicates driver memory management in one app and leaves FEX/Wine/vkd3d/DXVK/Eden exposed to the same `msm_gem_fault` bug on Linux 7.4.

#### Chosen Strategy (Turnip First + Upstream Kernel Backport; Keep Asterwake Clean)

1. **Primary immediate fix (`projects/armada/packages/armada-turnip`):** Craft a clean, self-contained patch in `armada-turnip` (`src/freedreno/vulkan/tu_knl_drm_msm.cc`) with the 2-page split-VMA startup probe (`needs_placed_dmaheap_workaround`) and `/dev/dma_heap/system` backing for placed mappings. Build and deploy it directly to `odin3` (`~/.cache/armada-turnip` / `~/.local/share/armada/turnip` via `VK_DRIVER_FILES`) so we can test live immediately without flashing the OS, and prepare the patch to send upstream to `armada-turnip` (and Mesa Turnip).
2. **Companion OS fix (`projects/armada/packages/kernel/patches/`):** Add a clean backport of upstream Linux commit `417c66eeebc96421b0001542c5b8bb21f51860e9` (*"drm/msm/gem: Deal with partial mmap's in fault path"*) so the next Armada OS kernel build fixes `msm_gem_fault` natively—at which point Turnip's startup self-test automatically steps aside.
3. **Asterwake (`projects/asterwake`):** Do **not** add `/dev/dma_heap/system` allocation plumbing to `vka_mem.c` if the Turnip patch resolves Bug 1 on `odin3`. Optionally gate off `vka_mem.c:prefault()` on Linux (`!NX_LINUX` or when eager PTE population is active) after verifying startup and gameplay latency, and keep Asterwake changes focused on Bug 2 (`VK_EXT_image_2d_view_of_3d` + 3D slice views).

---

## Bug 2: Unbound `shape 0x9` (`sampler2DArray`) Views of 3D Textures

### Symptom

Log reports:
`[RED] vk: shader 9b310b3349825e9a binding 257: texture ID 881 / 882 has no view of shape 0x9` (and `c0aff0eee66cda0f`), where `128x72x96` `R16F` 3D fog volumes (`NVN_TEXTURE_FLAGS_IMAGE`, serials `4258`, `4285`, `4286`) are sampled by a fragment shader as `sampler2DArray` (`shape 0x9`), falling back to the null view (zeros).

### Root Cause

1. **Missing `VK_EXT_image_2d_view_of_3d` device enablement:** Vulkan 1.1 `VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT` alone only permits 2D/2D-array views of 3D images as **framebuffer attachments**, not as sampled descriptors (`VUID-VkDescriptorImageInfo-imageView-06712` / `07796`), unless `VK_EXT_image_2d_view_of_3d` (`sampler2DViewOf3D` / `image2DViewOf3D` with `VK_IMAGE_CREATE_2D_VIEW_COMPATIBLE_BIT_EXT`) is enabled. Turnip on Adreno 830 advertises `VK_EXT_image_2d_view_of_3d` with both `image2DViewOf3D = VK_TRUE` and `sampler2DViewOf3D = VK_TRUE`, which `vka_dev.c` does not currently enable.
2. **3D slice flags & format-property fallback ordering in `vka_tex.c`:**
   - Uncompressed 3D images should request `VK_IMAGE_CREATE_2D_VIEW_COMPATIBLE_BIT_EXT` when `V.sampler2d_of_3d` or `V.image2d_of_3d` is enabled (in addition to `VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT` for slice attachments).
   - Format-property probing in `img_create_` must not prematurely strip 2D-slice view flags before checking whether `VK_IMAGE_USAGE_STORAGE_BIT` is the unsupported combination on drivers that reject `STORAGE + 2D_ARRAY_COMPATIBLE` (while preserving both `STORAGE_BIT` and 2D view compatibility on Turnip where all combinations succeed).
   - `image_create_view` must omit `VK_IMAGE_USAGE_STORAGE_BIT` (via `VkImageViewUsageCreateInfo`) from non-storage 2D / 2D-array slice views of 3D storage-capable images when `V.image2d_of_3d` is off or when `VK_IMAGE_VIEW_TYPE_2D_ARRAY` is used (as `image2DViewOf3D` only allows 2D storage views, not 2D-array storage views).

### Fix

1. In `dm/gfx/vk_android/vka_dev.c` and `vka.h`: enable `VK_EXT_IMAGE_2D_VIEW_OF_3D_EXTENSION_NAME` when advertised, chain `VkPhysicalDeviceImage2DViewOf3DFeaturesEXT`, and record `V.image2d_of_3d` and `V.sampler2d_of_3d`.
2. In `dm/gfx/vk_android/vka_tex.c`:
   - Set `VK_IMAGE_CREATE_2D_VIEW_COMPATIBLE_BIT_EXT` when `V.sampler2d_of_3d || V.image2d_of_3d` on uncompressed 3D images alongside `VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT`, and order format-property fallback so slice compatibility is preserved whenever supported.
   - Update `view_of()` and `image_create_view()` so sampled 2D / 2D-array views of 3D images work cleanly with `VK_IMAGE_CREATE_2D_VIEW_COMPATIBLE_BIT_EXT` / `VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT` and strip `VK_IMAGE_USAGE_STORAGE_BIT` on 2D-array views of 3D images.
   - Update `dm/tools/tests/test_vka_texture_replay.py` to test 3D sampled slice views and view-usage flags.

---

## Verification Checklist

- [ ] `tools/check-no-pii.sh` and `just test` pass in `armada-tools`.
- [ ] `armada-turnip` patch builds cleanly against Mesa `3cab3758c7c1`, passes a standalone `VK_EXT_map_memory_placed` + pre-touch `mprotect` split-VMA test on `odin3` (confirming eager PTE population without `prefault()` and automatic disablement when the kernel self-test passes), and kernel patch `417c66eeebc9` applies cleanly to Linux 7.4 in `projects/armada/packages/kernel/`.
- [ ] `DM_GAME=0400486024DEC000 python3 -m unittest discover -s dm/tools/tests -p 'test_vka_*.py'` and `python3 dm/tools/env_switches.py --check` pass in `projects/asterwake`.
- [ ] Incremental bare rebuild of `nxhost_0400486024DEC000` on `odin3` succeeds and `selftest` passes.
- [ ] Live Game Mode run on `odin3` into Deku Tree `2F` (using the patched `armada-turnip` ICD + Bug 2 fix in Asterwake, with unmodified placed-memory path in `vka_mem.c`) shows clean terrain (zero black vertical spikes), `DM_VK_RANGE_WATCH` confirms matching CPU/GPU bytes across split VMAs, and zero `has no view of shape 0x9` `[RED]` lines appear in the log.
