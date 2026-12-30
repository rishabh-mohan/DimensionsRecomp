# Android memory plan: LEGO Dimensions recomp on the OnePlus Nord N30 (xenos Vulkan, 30 fps)

M17, 2026-11-27. This is read-only research: nothing was built or run, and the phone wasn't touched.
- SDK = `DimensionsRecomp\rexglue-sdk\`, GAME = `DimensionsRecomp\rexlego\`. Citations are `file:line`, relative to those roots.
- **Every MB figure marked (est.) is an estimate.** No Vulkan build exists, so no figure here is measured on the xenos/Vulkan path.
- Detailed worker reports, all in this folder:
  - `e1-gpu-vulkan.md`: GPU inventory.
  - `e2-guest-runtime.md`: guest memory and runtime. See the correction in §0.
  - `e3-fps-build-measure.md`: fps cap, build and measurement.
- Device facts come from `android-n30-probe.md` and `scratch/phone/vkjson.json` in the Overseer's brain folder.

## 0. Headline findings

1. **The desktop 2.96-3.15 GB figure is not a proxy for Android.** It was measured on the native-D3D12 build (`LEGODIMENSIONS_NATIVE_GPU`). That build includes large native-only items that the xenos/Android build doesn't compile at all, because `src/gpu_native/*` is added only under `if(LEGODIMENSIONS_NATIVE_GPU)` (GAME `CMakeLists.txt:61-64,101-140`):
   - ≈258 MiB of DXIL archives, inflated at start-up and kept (GAME `src/gpu_native/shader_archive.cpp:367-403,475-488`);
   - a 10.76 MiB `.tls` array copied into every thread (`src/gpu_native/buffers.cpp:671`);
   - the native texture, pipeline and recording caches (`textures.cpp:177,329-331`, `pipeline_library.cpp:36`, `native_recording.cpp:151`).

   Separately, Windows commits 16 MiB per thread stack (SDK `src/core/threading_win.cpp:630-631`), which inflates private bytes there but not on Android. In return, xenos/Vulkan adds a 512 MiB GPU shared-memory copy plus the texture cache. E2's tally counted the native items for Android, and this plan drops them.
2. **The largest fixed GPU cost is the 512 MiB shared-memory buffer, fully committed on the N30.** Sparse residency is used only if `sparseResidencyBuffer` is present, and it is absent on this phone (`src/graphics/vulkan/shared_memory.cpp:64-65`). The fallback allocates the whole buffer (`:101-157`; log message `:103-107`). On unified memory this **duplicates** the guest's 512 MiB physical range, which already lives in ashmem.
3. **The texture cache already evicts least-recently-used textures** (`src/graphics/pipeline/texture/cache.cpp:29-44,256-306`). Its limits are the main knob. There's no BC on the N30, so DXT1 is decompressed to RGBA8 at 8× and DXT3/5 at 4× (`src/graphics/vulkan/texture_cache.cpp:2456-2512`).
4. **There's an existing 30 fps cap: `framerate_limit = 30`.** It's backend-agnostic and read every swap (`src/graphics/command_processor.cpp:60-66,1009-1047`, called at `:1085-1087`).
5. **No PC Vulkan build exists.** All 15 `CMakeCache.txt` files have `REXGLUE_USE_VULKAN=OFF`, and all 690 `rexgpu-xenos.dll` copies are D3D12-only (E3 §B1).

## 1. Memory inventory (xenos Vulkan path on the N30)

### 1a. GPU (all of it is system RAM on the N30; heap 0 is 7.2 GiB, and every memory type is DEVICE_LOCAL)

| # | Allocation | Size | Committed? | Cite |
|---|---|---|---|---|
| G1 | Shared memory (guest physical mirror) | **512 MiB** | **Fully committed**, because there's no sparse residency | `include/rex/graphics/shared_memory.h:30-31`; `src/graphics/vulkan/shared_memory.cpp:64-65,101-157` |
| G2 | Shared-memory upload pool | 2 MiB pages; only grows to its high-water mark | committed, host-visible | `vulkan/shared_memory.cpp:164-167,271-333`; `src/ui/vulkan/vulkan_upload_buffer_pool.cpp:64-167` |
| G3 | EDRAM buffer | 10 MiB × scale_x × scale_y | committed | `vulkan/render_target_cache.cpp:479-485` |
| G4 | Host render targets (FBO path) | ≈20-40 MiB at 1× (est.). 2× MSAA is native on the N30 (sample mask 7), so no 2×→4× promotion | committed; freed only by ClearCaches | `vulkan/render_target_cache.cpp:1859-1920` (2×→4× at `:1877-1878`) |
| G5 | Texture cache | LRU. Defaults: soft 384 / hard 768 MiB. The shipped toml uses 400/800. Limits count the real VMA size, BC inflation included | committed (VMA blocks) | `pipeline/texture/cache.cpp:29-44,256-306`; `vulkan/texture_cache.cpp:1840-1841` |
| G5a | BC fallback | DXT1 8×, DXT2-5 4×, DXN/DXT5A 2× vs native size | inside G5 | `vulkan/texture_cache.cpp:2456-2512` (TODOs `:2461-2464`) |
| G5b | Scaled-resolve buffer | 512 MiB × scale_x × scale_y, **only when scale > 1** | fully committed without sparse | `vulkan/texture_cache.cpp:2072-2137` |
| G6 | Frame index pool pages | **≈12 MiB per page because of a bug** (`* +SIMD_SIZE` instead of `+`); 2-3 pages ≈ 24-36 MiB (est.) | committed, host-visible | `include/rex/graphics/primitive_processor.h:195-196` |
| G7 | Uniform pool, RT-transfer vertex pool | 2 MiB pages; high-water | committed | `vulkan/command_processor.cpp:805-807`; `render_target_cache.cpp:705-708` |
| G8 | Readback buffers (resolve and memexport) | 2 slots per key. Sizes step at 256 KiB, 1 MiB and 16 MiB. Up to 256 keys, evicted after 60 idle frames. Worst case ≥128 MiB (est.) | committed, host-visible | `include/rex/graphics/vulkan/command_processor.h:446-466`; `vulkan/command_processor.cpp:4169-4300,4403-4483,4692-4730` |
| G9 | Scratch buffer and resolve-downscale buffer | grow in 16 MiB steps; never shrink | committed | `vulkan/command_processor.cpp:3453-3503,4522-4545` |
| G10 | Pipelines and descriptor pools | No VkPipelineCache. With `store_shaders`, stored pipelines are pre-created at boot. Driver memory: tens of MiB (est.) | driver | `vulkan/pipeline_cache.cpp:52,391-588`; `graphics_system.cpp:45` |
| G11 | Presenter | 3 guest-output images ≈10 MiB, plus a swapchain of ≥3 × 1080×2400×4 ≈ 30 MiB, plus FSR/CAS intermediates ≈10 MiB each when enabled (est.) | committed | `include/rex/ui/presenter.h:398,479-483`; `src/ui/vulkan/vulkan_presenter.cpp:1325-1329` |
| G12 | VMA slack | Default large-heap block ≈256 MiB, which leaves slack after frees (est.). The budget extension is absent on the N30 | — | `src/ui/vulkan/vulkan_mem_alloc.cpp:23-94` |

### 1b. Process and runtime

| # | Allocation | Size | Resident? | Cite |
|---|---|---|---|---|
| P1 | Guest arena: 0x120000000 (4.5 GiB) of ashmem plus views | **Reserved.** Pages are allocated on first touch, and commit is just `mprotect` | lazy | SDK `src/system/xmemory.cpp:182-195`; `src/core/memory_posix.cpp:436-458,287-313` |
| P1a | 512 MiB physical pre-commit | `mprotect` only, no touch | lazy | `xmemory.cpp:266-270` |
| P1b | Mirror views (A0/C0/E0/7F → physical; 00/40; 80/90) | They alias one backing file, so they inflate RSS but not PSS or real RAM | — | `xmemory.cpp:302-361` |
| P1c | **Decommit and release never free host pages**, so residency ratchets up to the high-water mark | — | grows only | `xmemory.cpp:1712-1740` (the VirtualFree is commented out), `:1748-1808` |
| P1d | Function table: (code_size + thunk reserve) × 2 ≈ 54 MiB, fully touched by `Zero()` | 54 MiB | resident | `xmemory.cpp:942-961` |
| P1e | Guest unique resident total | **≈600-750 MiB (est.)**. The title sees 512 MiB of physical memory (`src/kernel/xboxkrnl/xboxkrnl_memory.cpp:560-579`), plus the 54 MiB table, the 43.5 MiB XEX image and ratchet slack | — | E2 Q1 |
| P2 | Heap page tables and flags | ≈4.7 MiB | resident | `xmemory.cpp:1206`; `include/rex/system/xmemory.h:113-115` |
| P3 | Code: .so (est.) | Win exe .text is 154 MiB; .rdata is 131 MiB, mostly native-only DXIL and constant blobs. **arm64 .so ≈165-215 MiB (est.)**. It's file-backed and clean, with a hot set of ≈50-120 MiB (est.). The rexgpu-xenos .so with the SPIR-V translator and glslang is ≈5-15 MiB (est.) | file-backed | E2 Q2 (PE parse of the agent3 exe) |
| P4 | XMA audio | 320 contexts × 128 KiB av buffers = 40 MiB, plus ≈4.5 MiB inline, plus FFmpeg structs. ≈10-50 MiB depending on touch (est.) | lazy/partly | SDK `include/rex/audio/xma/decoder.h:84-85`; `src/audio/xma/xma_context.cpp:64-89` |
| P5 | Thread stacks (POSIX) | 16 MiB reserved per XThread, but lazy on POSIX, so <1 MiB resident each (est.) | lazy | `src/core/threading_posix.cpp:672`; `src/kernel/xthread.cpp:455` |
| P6 | GAME non-native diagnostics | `native_scene_diagnostics` defaults to true and drives a ≈2 MiB heap journal | resident | GAME `src/native_skin_diagnostics.cpp:14,80`; `src/native_heap_journal.h:40-41` |
| P7 | Android ART/app shell, libc++, SDL, driver (est.) | ≈100-250 MiB (est.) | — | not in repo |

## 2. Knobs (existing cvars)

| cvar | Default (cite) | Android | Saving (est.) | Risk |
|---|---|---|---|---|
| `texture_cache_memory_limit_soft` | 384 (`pipeline/texture/cache.cpp:34`); shipped 400 | **160** | 200-450 MiB at peak (est.) | re-decode stutter on revisits |
| `texture_cache_memory_limit_hard` | 768 (`:39`); shipped 800 | **320** | caps the worst case ≈450 MiB lower (est.) | thrashing if one frame needs more than the hard limit |
| `texture_cache_memory_limit_soft_lifetime` | 30 s (`:44`); shipped 40 | **10** | faster return to soft | stutter |
| `texture_cache_memory_limit_render_to_texture` | 24 (`:29`); shipped 40 | 24 | ≈16 MiB (est.) | low |
| `draw_resolution_scale_x/_y`, `resolution_scale` | 1 (`cache.cpp:66,70,74`) | **1 (mandatory)** | avoids +2 GiB at 2×2 (G5b) plus RTs ×4 | none |
| `native_2x_msaa` | true (`src/graphics/flags.cpp:18`) | **true (keep)** | false would promote 2× RTs to 4×, doubling MSAA RTs | — |
| `gamma_render_target_as_unorm16` | true (`flags.cpp:24`) | false | 5-15 MiB (est.) | banding in gamma-blended RTs |
| `readback_resolve` | "none" (`src/graphics/command_processor.cpp:97-104`); shipped `'fast'` under "Compatibility, do not change" | **keep `'fast'`** | 0. Turning it off would save G8, but the shipped config says the game needs it | crashes or missing effects if off |
| `readback_memexport` / `_fast` | true / true (`command_processor.cpp:111,116`); shipped `_fast=false` | keep the shipped compatibility values | — | correctness |
| `readback_resolve_max_kb` | shipped 256, but **D3D12-only** (`src/graphics/d3d12/command_processor.cpp:63`) | no Vulkan equivalent: see code change C5 | — | — |
| `present_effect` | "bilinear" (`src/ui/presenter.cpp:44`); shipped `'fsr'` | **'bilinear'** | 10-30 MiB of intermediates (est.), plus GPU time | softer image |
| `present_max_output_height` | 0 (`presenter.cpp:80`) | 720 | small memory; less GPU work in the output pass (est.) | softer image |
| `swap_post_effect` | "none" (`graphics_system.cpp:34`) | none | ≈10 MiB if FXAA was on (est.) | — |
| `vulkan_allow_present_mode_mailbox` | true (`src/ui/vulkan/vulkan_presenter.cpp:55`) | false | 0-1 swapchain image ≈10 MiB (est.) | — |
| `store_shaders` | true (`graphics_system.cpp:45`) | true (A/B test false) | false skips boot pre-creation: tens of MiB of driver memory (est.) | first-use stutter |
| `native_scene_diagnostics` | true (GAME `src/native_skin_diagnostics.cpp:14`) | false | ≈2 MiB plus hook CPU (est.) | none (diagnostics only) |
| `anisotropic_override` | 3 (`cache.cpp:52`); shipped 5 | 1-2 | 0 MiB; saves bandwidth | blurrier textures |
| `framerate_limit` | 0 (`command_processor.cpp:64`); shipped 60 | **30** | 0 MiB; CPU and GPU roughly halved (§4) | — |

There is no mip or LOD-bias cvar that drops top mips. The texture cache always loads full chains (E1 §2), so that would need a code change (C3b).

## 3. Code changes (no knob exists)

| # | Change | Where | Saving (est.) | Effort (est.) | Risk |
|---|---|---|---|---|---|
| C1 | **Fix the index-pool size bug**: `* +XE_GPU_PRIMITIVE_PROCESSOR_SIMD_SIZE` → `+` (cross-check against upstream Xenia) | `include/rex/graphics/primitive_processor.h:195-196` | 24-36 MiB | 0.1 d | low |
| C2 | **Zero-copy shared memory**: back the guest physical range (file offset 0x100000000-0x11FFFFFFF) with an AHardwareBuffer BLOB or dma-buf. Import it into Vulkan with `VK_ANDROID_external_memory_android_hardware_buffer`, which is present on the N30, and mmap the same fd at the physical views. G1 then aliases P1 instead of copying it, and the shared-memory uploads (G2) become no-ops. `VK_EXT_external_memory_host` is **absent** on the N30, so the plain host-pointer import isn't available | `vulkan/shared_memory.cpp:50-157`; `xmemory.cpp:302-361`; `memory_posix.cpp:436-458` | **≈512 MiB, plus most of G2** | 5-10 d, research-grade | high: cache coherency (the N30 offers a HOST_CACHED+COHERENT type, flags 15), whether a gralloc BLOB fd can be mmapped MAP_FIXED, and invalidation semantics |
| C3a | BC → RGB565 / RGBA4444 (an existing TODO) | `vulkan/texture_cache.cpp:2461-2494` plus new load shaders | ≈50% of BC texture memory: 100-300 MiB | 1-2 d | medium (banding, 4-bit alpha) |
| C3b | BC → ETC2/EAC transcode (DXT1→ETC2 RGB 1×, DXT5→ETC2 RGBA 1×, DXN→EAC RG11, DXT5A→EAC R11). Optionally skip the top mip on Android | same, plus load path `:59-64` | 60-85% of BC memory: 150-500 MiB | 5-15 d | high (encoder quality and load-time CPU) |
| C4 | Trim upload pools in `Reclaim` (keep N spare pages) and cap the per-submission shared-memory upload. Shrink scratch and downscale buffers after idle | `src/ui/graphics_upload_buffer_pool.cpp:25-60`; `vulkan/command_processor.cpp:3453-3503,4522-4545` | 40-250 MiB of burst high-water | 1-1.5 d | low |
| C5 | Vulkan readback budget: port `readback_resolve_max_kb` and add a global byte cap with a shorter idle eviction | `vulkan/command_processor.cpp:4403-4483,4692-4730`; reference `d3d12/command_processor.cpp:63` | 0-128 MiB worst case | 0.5 d | low |
| C6 | Call `ClearCaches` on level load and on Android `onTrimMemory`. Today nothing calls `GraphicsSystem::ClearCaches` | `src/graphics/graphics_system.cpp:365-366` → `vulkan/command_processor.cpp:601-605,5455-5485` | 50-300 MiB transient | 0.5 d plus Android glue | reload hitch |
| C7 | Set VMA `preferredLargeHeapBlockSize` to 32-64 MiB | `src/ui/vulkan/vulkan_mem_alloc.cpp:23-94` | 50-200 MiB of slack | 0.2 d | low |
| C8 | Real guest decommit: punch holes with `fallocate(PUNCH_HOLE)` or `madvise(MADV_REMOVE)` on the shm range in Decommit/Release | `xmemory.cpp:1712-1808`; `memory_posix.cpp:319-339` | 50-200 MiB of ratchet | 2-3 d | medium (touch-after-free, comment at `xmemory.cpp:1783-1785`) |
| C9 | Allocate XMA `av_buffer` lazily, or lower `kContextCount` | `xma_context.cpp:66`; `decoder.h:84-85` | ≤40 MiB | 0.5 d | low |
| C10 | A software budget, since there's no `VK_EXT_memory_budget`: sum the raw `vkAllocateMemory` calls plus VMA stats and drive the texture-cache limits from it | raw allocations listed in E3 §C2 | enabler | 1 d | low |

## 4. 30 fps cap

- **Mechanism.** The guest vblank thread fires at 1 kHz when `vsync=false` (the default), or at refresh/`frame_rate` when `vsync=true` (`src/graphics/graphics_system.cpp:156-194`, interval `:172-176`). `vsync=true` is init-only and **untested** (`command_processor.cpp:41-58`).
  - `framerate_limit` paces the guest swap on the GPU command thread: it sleeps to about 1 ms before the deadline, then spins (`command_processor.cpp:1009-1047`, called after `IssueSwap` at `:1085-1087`).
  - The present mode isn't a limiter (`vulkan_presenter.cpp:1379-1410`).
- **360 vs recomp.** The console game ran at 30, so `frame_rate` defaults to `"30"` (`graphics_system.cpp:41`; UI text GAME `src/ui_theme.cpp:148-150`). The recomp "unlocks" 60 without any game patch: vblank runs at 1 kHz and the installer writes `framerate_limit=60` and `frame_rate='60'` (`rexlego-installer/TomlConfig.cs:108-109`). No GAME fps patch was found.
- **Minimal cap, the same on Windows Vulkan and Android:** `framerate_limit = 30` in `legodimensions.toml`, or `--framerate_limit=30`. No code change. For the Android default, have the first-run toml write it, or change the default at `command_processor.cpp:64` under `REX_PLATFORM_ANDROID`. The native D3D12 path ignores it and uses `native_fps_limit` (GAME `src/gpu_native/device.cpp:75`), which doesn't matter for Android.
- **Pressure.** A cap throttles guest simulation through back-pressure, not just presentation (inferred). The title screen measured 3.52 cores uncapped vs 2.12 at a 60 cap (FAC:216,239); 30 should cut roughly another 40% (est.), and GPU load and power should roughly halve from 60 (est.). **Memory doesn't change**: frames in flight are fixed at `kMaxFramesInFlight=3` (`include/rex/graphics/vulkan/command_processor.h:533`).
- **Android caveats.**
  - Android usually offers only FIFO, and forcing FIFO starved the guest on desktop (`vulkan_presenter.cpp:1385-1388`). At 30 fps on a 60 Hz FIFO, each frame gets 2 vblanks, which should mostly hide this (est.). Test it in P1.
  - Set the panel to 60 Hz, or call `ANativeWindow_setFrameRate(30)`, so the 120 Hz mode doesn't waste power.
  - Swappy or `VK_GOOGLE_display_timing` would be a later polish step.

## 5. PC proxy measurement plan

**Existing build: none.** All `REXGLUE_USE_VULKAN=OFF`, and every `rexgpu-xenos.dll` is D3D12-only (E3 §B1). The SDK defaults are D3D12 ON and Vulkan OFF on WIN32 (SDK `CMakeLists.txt:34-47`).

**Build change (not run):**
```powershell
cd DimensionsRecomp\rexglue-sdk
cmake --preset win-amd64 -DREXGLUE_USE_VULKAN=ON -DREXGLUE_USE_D3D12=ON
cmake --build out/build/win-amd64 --config Release --target rexgpu-xenos rexruntime
cd ..; cmake -S rexlego -B <game-build> -DREXSDK_DIR=../rexglue-sdk -DLEGODIMENSIONS_NATIVE_GPU=OFF
cmake --build <game-build> --config Release
# stage rexgpu-xenos.dll next to the exe, or add GPU_PLUGINS xenos at rexlego/CMakeLists.txt:197
```
- Set `gpu_plugin='xenos'` and `gpu_backend='vulkan'` in the toml. The second one is required because `any` prefers D3D12 (`src/graphics/plugin_main.cpp:40-52`).
- Rebuild rexruntime too, because it branches on Vulkan (`src/core/CMakeLists.txt:122`).
- Keep FidelityFX on dx12 or off (`cmake/rexglue_fidelityfx.cmake:71-104`).
- Optionally add a `win-amd64-vulkan` preset.

**Measurement:**

| Step | What |
|---|---|
| 1 | Run the agent3 gameplay route with `perf/harness/run-game.ps1`. It already samples `WorkingSet64` and `PrivateMemorySize64` at 1 Hz (RG:280-288). Run it with the Android profile (§6) at the default limits, then at the Android limits |
| 2 | Run typeperf in parallel: `"\Process(legodimensions)\Private Bytes"`, `"\GPU Process Memory(pid_<PID>*)\Dedicated Usage"`, `"\GPU Process Memory(pid_<PID>*)\Shared Usage"` |
| 3 | Add a ~30-line hook behind a new cvar (e.g. `vulkan_log_memory_budget`): every 60 swaps, call `vkGetPhysicalDeviceMemoryProperties2` with `VkPhysicalDeviceMemoryBudgetPropertiesEXT` and log per-heap usage and budget. Use the driver query, not VMA, because most allocations bypass VMA (E3 §C2). Also log texture-cache `total_host_memory_usage` and the G8/G9 sizes |
| 4 | **Phone-equivalent total = private bytes − (threads × 16 MiB committed stacks, Windows-only) + device-local + host-visible usage.** Run with `vulkan_sparse_shared_memory=false` so the 512 MiB is fully committed, as on the N30 (cvar `vulkan/shared_memory.cpp:26`) |
| 5 | Optional unified-memory check: run on the integrated GPU (`vulkan_device=<idx>` at `src/ui/vulkan/vulkan_provider.cpp:25`, or `vulkan_prefer_discrete_gpu=false` at `:42`), if the PC has one (AF:95; unverified) |
| 6 | On the device later: `/proc/<pid>/smaps_rollup` (Pss_Anon, Pss_Shmem, Pss_File), `dumpsys meminfo <pkg>` (the Graphics/GL lines), `VK_EXT_device_memory_report` (**present on the N30**, per vkjson) for per-allocation GPU accounting, and the kgsl per-process mem node (root is available). Also set `log_guest_memory_interval=60` (SDK `src/kernel/xboxkrnl/xboxkrnl_memory.cpp:68-103`) |

## 6. Android profile

```toml
# legodimensions.toml: Android (N30) profile. Keys verified in SDK/GAME, except where noted.
gpu_plugin  = 'xenos'
gpu_backend = 'vulkan'
# Pacing
vsync = false                 # 1 kHz guest vblank; vsync=true is untested
framerate_limit = 30          # the cap (command_processor.cpp:64)
frame_rate = '30'             # console cadence if vsync is ever enabled
vulkan_allow_present_mode_mailbox = false
# Resolution / RTs
resolution_scale = 1          # mandatory: >1 adds a fully committed 512 MiB × scale² buffer
draw_resolution_scale_x = 1
draw_resolution_scale_y = 1
native_2x_msaa = true         # keep: false promotes 2x RTs to 4x
gamma_render_target_as_unorm16 = false
render_target_path_vulkan = ''   # FBO (no FSI on Adreno 619)
# Textures
texture_cache_memory_limit_render_to_texture = 24
texture_cache_memory_limit_soft = 160
texture_cache_memory_limit_hard = 320
texture_cache_memory_limit_soft_lifetime = 10
anisotropic_override = 2
# Presentation
present_effect = 'bilinear'
present_max_output_height = 720
present_dither = false
swap_post_effect = 'none'
# Compatibility (same as the shipped config; do not change)
readback_resolve = 'fast'
readback_resolve_half_pixel_offset = true
readback_memexport_fast = false
vulkan_readback_memexport = true   # Vulkan twin of d3d12_readback_memexport (vulkan/command_processor.cpp:54)
vulkan_readback_resolve = true     # Vulkan twin of d3d12_readback_resolve (:50); readback_resolve already overrides it
clear_memory_page_state = false
gpu_allow_invalid_fetch_constants = true
invalid_function_nonfatal = true
execute_unclipped_draw_vs_on_cpu = true
primitive_processor_cache_min_indices = 4096
non_seamless_cube_map = true      # ext absent on N30; harmless
# Diagnostics off
native_scene_diagnostics = false
```
Env: `LEGO_NATIVE_LOCK_ELIDE=0` for arm64 bring-up (study §2 a5). That's ordering, not memory.

### Expected totals (est.; process plus GPU, PSS-style, mirrors counted once)

| Bucket | Defaults / shipped toml (est. MiB) | Android profile, knobs only (est. MiB) | Plus C1, C3a, C4-C9 (est. MiB) | Plus C2 zero-copy (est. MiB) |
|---|---|---|---|---|
| Guest unique (P1e) | 600-750 | 600-750 | 500-650 | 500-650 |
| Shared memory G1 + upload pool G2 | 530-600 | 530-600 | 520-560 | 0-20 |
| Texture cache G5 | 250-800 | 150-320 | 100-220 | 100-220 |
| RT, EDRAM, index/uniform pools, readback, scratch (G3-G9) | 90-300 | 80-280 | 50-120 | 50-120 |
| Presenter, swapchain, pipelines (G10-G11) | 70-120 | 50-90 | 50-90 | 50-90 |
| VMA slack (G12) | 50-250 | 30-150 | 10-50 | 10-50 |
| Code hot set, audio, runtime misc, ART (P3-P7) | 180-420 | 180-420 | 150-380 | 150-380 |
| **Total** | **≈1.7-3.2 GiB** | **≈1.6-2.5 GiB** | **≈1.35-2.0 GiB** | **≈0.85-1.5 GiB** |

- Reading (est.): with the knobs alone, the expected range sits inside the 3.0-3.5 GiB target. The low-memory-killer risk is in the tails: texture spikes, the readback/scratch high-water mark, and guest ratchet.
- C1, C4-C7 and C10 are cheap insurance. C2 is the only change that frees half a gigabyte, and it's research-grade.
- **All of this rests on estimates.** The xenos/Vulkan path has never been measured. Step 1 of §5 is the gate.

## 7. Top 5 savings (est.)

| Rank | Item | Saving (est.) | Kind |
|---|---|---|---|
| 1 | C2: zero-copy shared memory through AHardwareBuffer/dma-buf | ≈512 MiB | code, 5-10 d, high risk |
| 2 | Texture-cache limits 160/320/10 s (vs 400/800/40 shipped) | 200-450 MiB at peak | knob |
| 3 | C3a/C3b: BC → 565/4444 or ETC2 instead of RGBA8 | 100-500 MiB | code, 1-15 d |
| 4 | C4 + C5 + C6 + C7: pool and readback trimming, ClearCaches on load/trim, smaller VMA blocks | 150-500 MiB combined (high-water and slack) | code, ~2.5 d |
| 5 | C8: real guest decommit (hole punching) | 50-200 MiB | code, 2-3 d |

Also: `resolution_scale` must stay at 1, which avoids **+2 GiB or more**. C1, the index-pool bug, saves 24-36 MiB in a one-line change.

## Open items
- No Vulkan build exists, so none of this is measured. Build per §5 and measure first.
- Whether LEGO needs `readback_resolve='fast'` and memexport readback on Vulkan. The shipped D3D12 config says yes, so they are kept.
- Real BC share of the texture working set: log texture formats on the PC proxy to size C3.
- C2 feasibility on Adreno: can a gralloc BLOB or dma-buf fd be mmapped MAP_FIXED, and is it coherent with the GPU?
- `vsync=true` and FIFO behaviour on Android at 30 fps.
