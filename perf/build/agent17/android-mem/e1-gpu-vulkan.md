# E17.1: Vulkan GPU backend memory on Android (Adreno 619 / OnePlus Nord N30)

All paths are relative to `rexglue-sdk/`. "(est.)" marks an estimate. All findings come from reading the code; nothing was built or run.
Device constraints: no sparseBinding/sparseResidencyBuffer, no BC formats, no VK_EXT_memory_budget, unified memory.

## TL;DR
- **Shared memory: 512 MiB, fully committed** on the N30, because sparse residency isn't available (`src/graphics/vulkan/shared_memory.cpp:64-65,101-157`). This is the single largest fixed cost.
- **draw_resolution_scale must stay at 1.** Any scale above 1 creates a scaled-resolve buffer of 512 MiB × scale_x × scale_y. Without sparse it is fully committed, so ≥2 GiB at 2x2 (`src/graphics/vulkan/texture_cache.cpp:2072-2137`).
- **Texture cache has LRU eviction with soft/hard limits** (384/768 MiB defaults). Limits count real allocation size, so BC→RGBA8 inflation counts against them (`src/graphics/pipeline/texture/cache.cpp:29-44,256-306`; `vulkan/texture_cache.cpp:1840-1841`).
- **BC textures are decompressed to RGBA8/RG8/R8** (4–8x memory). There is no ETC2/ASTC path, only TODOs (`vulkan/texture_cache.cpp:2456-2512`).
- **Likely bug:** `kMinRequiredConvertedIndexBufferSize` uses `* +SIMD_SIZE`, which makes each frame-index-pool page ≈12 MiB instead of ≈0.75 MiB (`include/rex/graphics/primitive_processor.h:195-196`).
- **Upload pools never shrink** until a cache clear. Nothing in the SDK calls `GraphicsSystem::ClearCaches` (`src/ui/graphics_upload_buffer_pool.cpp:25-76`; `src/graphics/graphics_system.cpp:365-366`).
- GPU total at defaults ≈ 1.0–1.5 GiB (est.). With the knobs and cheap fixes below it is ≈ 0.75–0.9 GiB (est.).

## 1. Memory inventory

| # | Item | Size | Mem type | Sparse / committed | Citation |
|---|---|---|---|---|---|
| 1 | Shared memory buffer (guest physical mirror) | 512 MiB (`kBufferSize = 1<<29`) | device-local, dedicated | Sparse only if `vulkan_sparse_shared_memory` && `sparseResidencyBuffer` (4 MiB granularity). **N30: fully committed 512 MiB** | `include/rex/graphics/shared_memory.h:30-31,118`; `src/graphics/vulkan/shared_memory.cpp:26,64-65,79-81,101-157` (log at `:103-107`) |
| 1a | Shared-memory host tracking (valid/gpu_written bitmaps, atomics, watch pools) | ~16 KiB ×2 + 16 KiB + small. +1 MiB hashes only if `physical_protect_keep_watch_verify` | host RAM | — | `src/graphics/shared_memory.cpp:43,64,72-74,701`; `shared_memory.h:250-251` |
| 1b | Shared-memory upload pool | 2 MiB pages, grows to the burst high-water mark. No per-submission cap | host-visible, dedicated, persistently mapped | committed | `vulkan/shared_memory.cpp:164-167,271-333`; `src/ui/vulkan/vulkan_upload_buffer_pool.cpp:64-167` |
| 2 | EDRAM buffer | 10 MiB × scale_x × scale_y | device-local, dedicated | committed | `src/graphics/vulkan/render_target_cache.cpp:479-485` |
| 3 | Host render targets (FBO path, default) | per key: guest W×H × scale × samples × bpp. 2x MSAA becomes **4x** if 2x is unsupported or `native_2x_msaa=false`. Gamma = RGBA16 (8 B/px) when `gamma_render_target_as_unorm16`. ≈20–40 MiB at 1x 720p (est.) | device-local, dedicated per image | committed; freed only by ClearCache/shutdown | `render_target_cache.cpp:40-42,209-239,246-247,320-330,373-386,1723-1729,1859-1920` (extent `:1871-1873`, 2x→4x `:1877-1878`); `src/graphics/pipeline/render_target/cache.cpp:343-394` |
| 3a | RT transfer vertex pool | upload pool, 2 MiB pages | host-visible | committed, high-water | `render_target_cache.cpp:705-708` |
| 4 | Texture cache (guest textures) | LRU limited: soft 384 / hard 768 MiB (defaults). Counted by actual VMA size | VMA `AUTO_PREFER_DEVICE` | committed (VMA blocks) | `src/graphics/pipeline/texture/cache.cpp:29-44,256-306`; `vulkan/texture_cache.cpp:1192-1198,1840-1841,1991-1995` |
| 4a | BC decompression fallback | DXT1→RGBA8 **8x**; DXT2/3, DXT4/5→RGBA8 4x; DXN→RG8 2x; DXT5A→R8 2x | (within 4) | — | `vulkan/texture_cache.cpp:2456-2512` (TODOs `:2461-2464`), unaligned variants `:403-430,3181-3207`, load shaders `:59-64` |
| 4b | Other format fallbacks | YUV422→RGBA8, 565/4444→RGBA8 if not filterable, 10_11_11/11_11_10→RGBA16 (each ~2x) | (within 4) | — | `vulkan/texture_cache.cpp:188-195,2350-2455` |
| 4c | Scaled resolve buffer (scale >1 only) | 512 MiB × scale_x × scale_y | device-local, dedicated | sparse needs `sparseResidencyBuffer`. **N30: fully committed** | `vulkan/texture_cache.cpp:1167-1170,2072-2076,2095,2122-2137`; page bitmap `pipeline/texture/cache.cpp:219-221` |
| 5 | Uniform buffer pool | 2 MiB pages, high-water | host-visible | committed | `src/graphics/vulkan/command_processor.cpp:805-807`; `include/rex/ui/graphics_upload_buffer_pool.h:30` |
| 6 | Frame index buffer pool (primitive processor) | page = `kMinRequiredConvertedIndexBufferSize` = 4·65533·3·16 ≈ **12 MiB**. ≥2–3 pages in flight ≈ 24–36 MiB (est.) | host-visible | committed, high-water | `include/rex/graphics/primitive_processor.h:39-42,195-196`; `src/graphics/vulkan/primitive_processor.cpp:72-75` |
| 6a | Builtin index buffer | small (<1 MiB) (est.) | device-local + staging | committed | `vulkan/primitive_processor.cpp:149-192`; `src/graphics/primitive_processor.cpp:159-191` |
| 7 | Readback buffers (memexport / resolve) | 2 slots per key. Size rounded to 256 KiB/1 MiB/16 MiB steps. ≤256 keys, evicted after 60 idle frames. Worst case ≥128 MiB (est.) | host-visible, dedicated | committed | `include/rex/graphics/vulkan/command_processor.h:446-466`; `vulkan/command_processor.cpp:4169-4300,4403-4483,4692-4730` |
| 7a | Resolve downscale buffer | grows only | device-local | committed | `vulkan/command_processor.cpp:4522-4545` |
| 8 | Scratch buffer | grows in 16 MiB steps, freed only on cache clear | device-local | committed | `command_processor.h:721`; `command_processor.cpp:3453-3503,5458` |
| 9 | Descriptor pools | `kLinkedTypeDescriptorPoolSetCount=32768` sets/pool. Driver memory a few MB (est.) | driver | — | `command_processor.h:589` |
| 10 | Pipeline cache | No VkPipelineCache. All stored shaders/pipelines are precreated at startup when `store_shaders`. Driver memory tens of MB (est.) | driver / host | — | `vulkan/pipeline_cache.cpp:52,391-588`; `src/graphics/graphics_system.cpp:45,375` |
| 11 | Guest output mailbox | 3 × W×H × 4 B (A2B10G10R10) ≈ 10.5 MiB at 720p (est.) | device-local images | committed | `include/rex/ui/presenter.h:398`; `include/rex/ui/vulkan/presenter.h:71` |
| 12 | Presenter paint-effect intermediates (FSR/CAS/bilinear) | up to `kFsrMaxUpscalingPassesMax+2`−1 images at output size. ≈10 MiB each at 1080×2400 (est.) | device-local | committed when the effect is enabled | `include/rex/ui/presenter.h:479-483`; `src/ui/vulkan/vulkan_presenter.cpp:330-380` |
| 13 | Swapchain | minImageCount = max(3, surface min) ≈ 3 × 10 MiB at 1080×2400 (est.) | WSI | committed | `src/ui/vulkan/vulkan_presenter.cpp:1325-1329`; `include/rex/ui/vulkan/presenter.h:300` |
| 14 | FXAA destination image | output size × 4 B when `swap_post_effect` = fxaa | device-local | committed | `src/graphics/command_processor.cpp:1485-1488,2735-2737` |
| 15 | Gamma ramp | tiny | — | — | `vulkan/command_processor.cpp:1116,1186-1211` |
| — | VMA | Default block sizes (no `preferredLargeHeapBlockSize`): large-heap blocks ≈256 MiB, so freed textures leave slack (est.). Budget extension unused on N30 | — | — | `src/ui/vulkan/vulkan_mem_alloc.cpp:23-94` (budget `:69-71`) |

Cache clear path: `VulkanCommandProcessor::ClearCaches` sets a flag (`vulkan/command_processor.cpp:601-605`). The flag is handled at `:5455-5485` and frees textures, RTs, the uniform/primitive/shared-memory upload pools and the scratch buffer. `GraphicsSystem::ClearCaches` (`src/graphics/graphics_system.cpp:365-366`) has no callers in the SDK.

### Baseline at defaults (est.)
| Item | MiB (est.) |
|---|---|
| Shared memory | 512 |
| Textures (inflated by BC fallback) | 200–768 |
| RTs + EDRAM | 30–50 |
| Upload pools (index 24–36 + uniform + shmem high-water) | 40–100 |
| Readback / scratch | 0–150 |
| Presenter + swapchain | 40–60 |
| **Total GPU** | **≈ 0.9–1.6 GiB** |

## 2. Knobs (cvars)

| cvar | Default (file:line) | Android value | Saving (est.) | Risk |
|---|---|---|---|---|
| `draw_resolution_scale_x` / `_y` | 1 (`src/graphics/pipeline/texture/cache.cpp:66,70`) | **1** (mandatory) | avoids +2 GiB (2x2) scaled-resolve + EDRAM/RT ×4 | none at 1 |
| `resolution_scale` | 1 (`pipeline/texture/cache.cpp:74`) | **1** | same as above | none |
| `native_2x_msaa` | true (`src/graphics/flags.cpp:18`) | **true** (keep) | false makes 2x RTs 4x (+100% for MSAA RTs) | none |
| `gamma_render_target_as_unorm16` | true (`flags.cpp:24`) | false | 50% of gamma RTs ≈ 5–15 MiB | precision/banding in gamma-blended RTs |
| `texture_cache_memory_limit_soft` | 384 (`pipeline/texture/cache.cpp:34`) | 128–192 | 200–400 MiB peak | more re-upload/decompress stutter |
| `texture_cache_memory_limit_hard` | 768 (`:39`) | 256–384 | caps worst case by ~400 MiB | thrash if one frame's working set > hard |
| `texture_cache_memory_limit_soft_lifetime` | 30 s (`:44`) | 10 s | faster drop to soft limit | stutter on revisits |
| `texture_cache_memory_limit_render_to_texture` | 24 (`:29`) | 24 (keep) | — | — |
| `anisotropic_override` | 3 (`:52`) | 0–1 (perf only) | 0 memory | blurrier textures |
| `render_target_path_vulkan` | "" (FBO) (`vulkan/render_target_cache.cpp:40-42`) | "" / fbo. FSI needs fragment-shader interlock (`:203-208`), likely absent on Adreno 619 (est.) | — | — |
| `vulkan_sparse_shared_memory` | true (`vulkan/shared_memory.cpp:26`) | irrelevant (no sparse) | 0 | — |
| `readback_resolve` | "none" (`src/graphics/command_processor.cpp:97-104`, override `:221-231`) | none | avoids resolve readback buffers (`vulkan/command_processor.cpp:4403-4483`) | games that CPU-read resolves break |
| `vulkan_readback_resolve` | false (`vulkan/command_processor.cpp:50`) | false | same | same |
| `readback_memexport` | true (`command_processor.cpp:111`) | keep true unless the game proves fine without it | 0–tens of MiB (est.) | memexport data lost when off |
| `readback_memexport_fast` | true (`command_processor.cpp:116`) | true (avoids the full-path temp buffer `:4187-4260`) | small | — |
| `vulkan_readback_memexport` | false (`vulkan/command_processor.cpp:54`) | false | — | — |
| `swap_post_effect` | "none" (`src/graphics/graphics_system.cpp:34`) | none | ≈10 MiB (FXAA image) | — |
| Presenter upscaling effect (FSR/CAS) | see `include/rex/ui/presenter.h:479-483` | bilinear/none | ≈10–30 MiB | softer image |
| `vulkan_allow_present_mode_mailbox` | true (`src/ui/vulkan/vulkan_presenter.cpp:55`) | false (prefer FIFO) | maybe 1 swapchain image ≈10 MiB (est.) | — |
| `vulkan_allow_present_mode_immediate` / `_fifo_relaxed` | true (`vulkan_presenter.cpp:52,58`) | false/true | ~0 | tearing |
| `store_shaders` | true (`graphics_system.cpp:45`) | true (trade-off) | false avoids precreating all cached pipelines at boot: tens of MiB driver memory (est.) | first-use shader stutter |
| `vulkan_pipeline_creation_threads` | -1 (`vulkan/pipeline_cache.cpp:52`) | 1–2 | small transient memory (est.) | slower precreate |
| `physical_protect_keep_watch_verify` | false (`src/graphics/shared_memory.cpp:43`) | false | 1 MiB | — |
| No memory effect | `vulkan_dynamic_rendering` (`vulkan/command_processor.cpp:67`), `vulkan_submit_on_primary_buffer_end` (`:63`), `occlusion_query_enable` (`command_processor.cpp:94`), `non_seamless_cube_map` (`vulkan/texture_cache.cpp:36`), `primitive_processor_cache_min_indices` (`src/graphics/primitive_processor.cpp:39`) | — | 0 | — |

## 3. Code changes (no knob exists)

| Change | Where | Saving (est.) | Effort (est.) | Risk |
|---|---|---|---|---|
| Fix `* +XE_GPU_PRIMITIVE_PROCESSOR_SIMD_SIZE` → `+` (12 MiB → ~0.75 MiB index pages) | `include/rex/graphics/primitive_processor.h:195-196` | 24–36 MiB host-visible | 0.1 d | low (check against upstream Xenia first) |
| Call `ClearCaches` on level load / memory pressure (frees RTs, textures, all pools, scratch) | hook to `src/graphics/graphics_system.cpp:365-366` → `vulkan/command_processor.cpp:601-605,5455-5485` | 50–300 MiB transient high-water | 0.5 d | reload hitch |
| Trim free upload-pool pages in `Reclaim` (keep N spare pages) + cap per-submission shared-memory upload | `src/ui/graphics_upload_buffer_pool.cpp:25-60`; `vulkan/shared_memory.cpp:271-333` | 20–200 MiB burst | 1 d | low |
| Cap total readback memory (global byte budget, shorter eviction than 60 frames) | `include/rex/graphics/vulkan/command_processor.h:457-466`; `command_processor.cpp:4692-4730` | 0–128 MiB worst case | 0.5 d | low |
| Shrink/trim scratch + resolve downscale buffers after idle | `command_processor.cpp:3453-3503,4522-4545` | 16–64 MiB | 0.5 d | low |
| VMA `preferredLargeHeapBlockSize` = 32–64 MiB | `src/ui/vulkan/vulkan_mem_alloc.cpp:23-94` | 50–200 MiB slack | 0.2 d | low (more allocations) |
| Interim: DXT1→RGB565, DXT3/5→RGBA4444 (existing TODO) | `vulkan/texture_cache.cpp:2461-2494` + new load shaders | ~50% of BC texture memory: 100–300 MiB | 1–2 d | medium (banding, alpha precision) |
| BC→ETC2/EAC transcode (DXT1→ETC2 RGB8 4 bpp = 1x, DXT5→ETC2 RGBA8 8 bpp = 1x, DXN→EAC RG11, DXT5A→EAC R11) | `vulkan/texture_cache.cpp:2456-2512`, load path `:59-64` | 60–85% of BC texture memory: 150–500 MiB | 5–15 d (CPU transcoder easier; good GPU ETC2 compute encoder is hard) | high (quality, CPU time on load) |
| ASTC transcode | same | similar to ETC2 | >10 d | high |
| Shared memory without sparse: (a) smaller buffer if the title touches less physical memory (needs address remap; shaders index the 512 MiB range); (b) host-visible/lazy unified-memory type with on-demand commit is not possible in core Vulkan 1.1 without sparse | `vulkan/shared_memory.cpp:101-157`; `include/rex/graphics/shared_memory.h:30-31` | up to 256+ MiB | 3–10 d | high (correctness, maxStorageBufferRange 512 MiB still binds) |

## 4. Presenter / swapchain extra images
- Guest output mailbox: 3 images in A2B10G10R10 (`include/rex/ui/presenter.h:398`; `include/rex/ui/vulkan/presenter.h:71`), ≈10.5 MiB at 720p (est.).
- Paint-effect intermediates: FSR EASU/RCAS, CAS and bilinear add up to `kFsrMaxUpscalingPassesMax+2`−1 output-sized images (`include/rex/ui/presenter.h:479-483`). The temporal upscaler adds its own source/output images (`src/ui/vulkan/vulkan_presenter.cpp:330-380`). Each is ≈10 MiB at 1080×2400 (est.). Disable these on Android.
- FXAA (`swap_post_effect`) adds a storage image in the command processor (`src/graphics/command_processor.cpp:1485-1488,2735-2737`).
- Swapchain: ≥3 images (`vulkan_presenter.cpp:1325-1329`), ≈30 MiB at 1080×2400 (est.). Presenting at 720p with a scaled surface would cut this by about 2.8x (est.).

## Open items
- Actual guest physical memory use and the real texture footprint (BC share) are unmeasured. They need a runtime log of `texture_cache` usage on device.
- Whether the Adreno 619 supports 2x MSAA for all RT formats is unverified. If it doesn't, 2x→4x applies regardless of `native_2x_msaa` (`render_target_cache.cpp:373-386`).
- Whether LEGO Dimensions needs `readback_memexport` is unknown.
