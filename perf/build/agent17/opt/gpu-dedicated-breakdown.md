# GPU memory breakdown: xenos Vulkan backend (LEGO Dimensions, PC proxy toward the OnePlus Nord N30)

E17.4 for M17. Code cites are into `build\agent17\sdk-src` (the unpatched SDK). Anything marked **(est.)** is a static estimate, not a measurement.
Measured context (`vk-run\readout.md`, android profile on an MX570 at the title screen): GPU dedicated ≈1141 MiB, GPU shared ≈254-334 MiB, working set ≈1.65 GiB. With defaults: 1218 / 414 MiB.

## How the two Task Manager numbers map to Vulkan memory

- **GPU dedicated** = device-local heap allocations made by the process (`vkAllocateMemory` into a DEVICE_LOCAL type), plus driver-internal device memory (shader/pipeline code heaps, descriptor heaps, command-buffer and query pools), plus WSI swapchain images. The last two never go through the app's `vkAllocateMemory`.
- **GPU shared** = host-visible system-memory allocations: upload pools, readback buffers and staging. Upload uses the lowest-index host-visible non-cached type and readback a host-cached type (`include/rex/ui/vulkan/util.h:51-63`). On NVIDIA both land in the system heap, so they show up as "shared", not in the 256 MiB BAR heap. WDDM may also demote device allocations to shared under pressure.
- On the Nord N30 (unified memory) both numbers come out of the same LPDDR budget, so they add up.

## Breakdown table (android profile, resolution_scale 1, sparse off)

| # | Category | Heap | Size | Cite |
|---|---|---|---|---|
| 1 | Shared-memory buffer (guest 512 MiB, non-sparse) | device | **512 MiB** (exact, one allocation) | `shared_memory.h:30-31` kBufferSize=1<<29; `src/graphics/vulkan/shared_memory.cpp:143` |
| 2 | Host render targets (color + depth, MSAA) | device | **10 MiB per 32bpp RT, 20 MiB per 64bpp RT; ≈100-300 MiB total (est.)** | `render_target_cache.cpp:1911`; height rule `pipeline/render_target/cache.cpp:790-811` |
| 3 | Texture cache: allocations counted by the limit | device | ≤ soft 160 / hard 320 MiB (cvar), plus render-to-texture 24 | `texture_cache.cpp:1197,1995` (vmaCreateImage), size counted at `:1840`, eviction `pipeline/texture/cache.cpp:256-306` |
| 4 | Texture cache: VMA block slack (NOT counted by the limit) | device | VMA blocks of up to 256 MiB, so **≈30-130 MiB slack (est.)** | `src/ui/vulkan/vulkan_mem_alloc.cpp:38-104` (no preferredLargeHeapBlockSize ⇒ VMA_DEFAULT_LARGE_HEAP_BLOCK_SIZE 256 MiB) |
| 5 | Texture null images / scaled-resolve buffer | device | null images < 1 MiB; scaled resolve 0 at scale 1 | `texture_cache.cpp:3023,3077,3095`; `:2072-2137,2223` |
| 6 | EDRAM buffer | device | **10 MiB** (kEdramSizeBytes × scale²) | `render_target_cache.cpp:479` |
| 7 | Scratch buffer | device | grows in 16 MiB steps, never shrinks: **0-32 MiB (est.)** | `command_processor.h:721`, `command_processor.cpp:3474` |
| 8 | Resolve downscale buffer | device | 0 at scale 1 | `command_processor.cpp:4526` |
| 9 | Converted-index upload pool | host | **~12 MiB pages** because of the C1 bug, ≥3 pages in flight ⇒ **≈36-50 MiB (est.)** | `primitive_processor.h:195-196`, `src/graphics/vulkan/primitive_processor.cpp:72-75` |
| 10 | Shared-memory upload pool | host | 2 MiB pages × peak in-flight upload volume: **≈10-60 MiB (est.)** (pages never freed in stock code) | `shared_memory.cpp:164`, `graphics_upload_buffer_pool.h:30` |
| 11 | Uniform pool | host | 2 MiB pages: **≈6-20 MiB (est.)** | `command_processor.cpp:805` |
| 12 | RT transfer vertex pool | host | 2 MiB pages: **≈2-6 MiB (est.)** | `render_target_cache.cpp:705` |
| 13 | Resolve/memexport readback (profile: vulkan_readback_resolve=true, memexport=true) | host (cached) | 2 buffers per (address, length) key. Sizes ≥4 MiB round **up to 16 MiB** each. Evicted after 60 frames. **≈40-200 MiB (est.)** | `command_processor.h:446-475`; `command_processor.cpp:4403-4690`, evict `:4692-4731` |
| 14 | Occlusion readback, gamma ramp, gamma upload | host/device | < 1 MiB | `command_processor.cpp:4758,1160,1186,1194` |
| 15 | Presenter guest-output images (mailbox 3) | device | 3 × 1280×720×4 ≈ **11 MiB (est.)** | `src/ui/vulkan/vulkan_presenter.cpp:1502`, `presenter.h:398` |
| 16 | Swapchain images (WSI, not vkAllocateMemory) | device | window size × 4 B × 2-3 images ≈ **8-25 MiB (est.)** | `vulkan_presenter.cpp:1320` (created by the driver) |
| 17 | Immediate drawer (ImGui font/vertex) | device+host | ≈2-6 MiB (est.) | `vulkan_immediate_drawer.cpp:141,847,927` |
| 18 | Descriptor pools | driver | linked pools of 32768 sets each (uniform ×kConstantBufferCount, storage ×2, texture ×2+sampler): **≈5-30 MiB (est.)** | `command_processor.h:589`, `command_processor.cpp:566-595` |
| 19 | Pipelines / shader code, command buffers, query pools | driver | **≈50-150 MiB (est.)** (grows with the pipeline count) | — (driver internal) |

### Reconciliation (est.)

- Dedicated ≈1141 MiB ≈ 512 (1) + 100-300 (2) + 160-320 (3) + 30-130 (4) + 10 (6) + 0-32 (7) + ~20-35 (15-17) + 55-180 (18-19). The midpoints sum to ≈1.1 GiB, consistent with the measurement.
- Shared ≈254-334 MiB ≈ index pool 36-50 + shared-memory upload 10-60 + uniform 6-20 + readback 40-200, plus driver staging. That points at readback and the C1 index pool as the main host-visible consumers (est.).

## Notes per item

- **Host RTs (2)**: each host RT is sized to span all 2048 EDRAM tiles from its base (`tile_rows = kEdramTileCount / pitch_tiles`, `pipeline/render_target/cache.cpp:797`). A 1280-px-pitch 32bpp target is 1280×2048×4 B = 10 MiB whatever its MSAA (with 2x/4x MSAA the height in pixels halves, but the sample count doubles). 64bpp formats are 20 MiB. Host RTs are only dropped on cache clear (`pipeline/render_target/cache.cpp:379-389`), so the count follows the number of distinct (base, pitch, format, msaa) keys seen. native_2x_msaa doesn't change the bytes. This is probably the largest unmeasured chunk after the shared-memory buffer and the texture cache. The `render_target` tag in the stats log measures it exactly.
- **Texture cache (3, 4)**: the limit counts `vmaGetAllocationInfo().size` per texture (`texture_cache.cpp:1840`), not VMA block bytes. VMA sizes its first blocks at 1/8, 1/4, 1/2 of the preferred 256 MiB block, so slack between the allocated bytes and the VMA blocks of up to ≈128 MiB stays uncounted (est.). Patch 02 caps blocks at 32 MiB.
- **Index pool (9)**: `kMinRequiredConvertedIndexBufferSize = 4 * 65533 * 3 * +16` = 12,582,336 B. The `* +` makes the SIMD padding a ×16 multiplier. The largest real request is `index_size*index_count + SIMD` ≤ 786,412 B (16-bit guest count, `primitive_processor.cpp:217-220`), so 2 MiB pages suffice. The pool keeps every page it ever needed (`graphics_upload_buffer_pool.cpp`, Reclaim only moves pages to the free list).
- **Readback (13)**: the key includes the exact length (`MakeReadbackResolveKey`), so a buffer is never reused for another size. Rounding ≥4 MiB requests up to 16 MiB therefore only wastes memory: a 7 MiB 64bpp 720p resolve costs 2×16 = 32 MiB instead of 2×7 = 14 MiB. Patch 04 aligns to 1 MiB.

## Measuring it directly (v3 run)

Set the following in the toml (opt bin only):

```
vulkan_log_memory_stats = true
vulkan_log_memory_stats_interval = 300
```

Every N presents and at shutdown the log prints `[memstats]` lines:
- tracked `vkAllocateMemory` total/peak, per heap (device-local / host) and per tag: shared_memory, shared_memory_upload_pool, edram, render_target, rt_transfer_pool, texture (VMA blocks), texture_scaled_resolve, texture_other, index_pool, uniform_pool, readback, scratch, swap, presenter, upload_pool_other, untagged;
- texture cache count + bytes counted by the limit;
- VMA blocks vs allocations (= slack);
- readback key count/bytes, scratch and downscale sizes;
- `VK_EXT_memory_budget` heapUsage/heapBudget per heap, or "memory_budget: unavailable".

Then **Task Manager dedicated − tracked device-local total = driver + WSI overhead (items 16, 18, 19)**, and **shared − tracked host total = driver staging / WDDM demotion**. On the phone (no memory_budget) the tracker lines still work.
