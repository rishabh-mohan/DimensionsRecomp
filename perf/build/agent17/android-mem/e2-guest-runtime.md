# E17.2: Guest memory, runtime, code size, audio, caches (Android memory budget)

Paths are relative to `DimensionsRecomp\` unless they start with `build\`. SDK = `rexglue-sdk\`, GAME = `rexlego\`. "(est.)" marks an estimate. "(inferred)" marks a claim based on Linux/Android kernel behaviour rather than this repo.

## 0. Desktop baseline

| Item | Value | Source |
|---|---|---|
| Peak working set | 2962 MB | `build\agent3\gameplay\logs\gameplay-20261126-161008.txt:32` |
| Peak private | 3583 MB (which Win32 counter is unknown; likely peak commit (est.)) | same `:32`, printed at `build\agent3\test\runstats\runstats.py:421-422` |
| Memory CSV in run dir | none (`perf.csv` has no memory columns) | `build\agent3\gameplay\runs\20261126-161014-gppw1-native\` |
| GPU | discrete (`uma=false`), so VRAM is **not** in the desktop WS. On the phone it counts. | `...\game.log:~23` |
| Threads | max active_threads 26 (perf.csv); 84 unique tids over the run | `perf.csv`, `game.log` |
| Arena | virtual base 0x100000000, physical base 0x200000000 | `game.log:10-11` |

Desktop WS and private are inflated by two Windows-only effects: committed 16 MiB thread stacks (§4) and the 10.76 MiB TLS template copied into every thread (§4). On the phone, GPU memory, the 258 MiB of inflated shader archives and the guest shmem all count against the budget.

## Q1. Guest memory

### Reserve vs commit

| Step | What happens | Resident cost | Cite |
|---|---|---|---|
| Backing object | Android: `ASharedMemory_create` (ashmem). Linux: `shm_open`+`ftruncate`. Windows: `CreateFileMapping` with SEC_RESERVE when commit=false. | 0 until pages are touched (lazy shmem) | `SDK\src\core\memory_posix.cpp:436-458`, `:460-488`; `memory_win.cpp:175-184` |
| Arena | one 0x120000000 + granule mapping, "reserved, uncommitted" | 0 | `SDK\src\system\xmemory.cpp:182-195` |
| Views | `MapViews` maps each `map_info` entry with MAP_SHARED\|MAP_FIXED | 0 (PTEs only) | `xmemory.cpp:302-361`, `:408-420`; `memory_posix.cpp:500-531` |
| First 64 KiB | committed | ≤64 KiB | `xmemory.cpp:252-256` |
| GPU writeback C0000000 | 16 MiB committed | lazy | `xmemory.cpp:262-264` |
| Physical 512 MiB pre-commit | POSIX: `AllocFixed(kCommit)` hits MAP_FIXED_NOREPLACE → EEXIST, then `IsRangeFullyMapped` (/proc/self/maps), then `mprotect`. No touch. | 0 until touched | `xmemory.cpp:266-270`; `memory_posix.cpp:240-317` (esp. `:287-313`) |
| Android takes the Linux path | `REX_PLATFORM_LINUX=1` on Android | n/a | `SDK\include\rex\platform.h:35-37` |
| Kernels < 4.17 | NOREPLACE is ignored, so a stray untouched 512 MiB VA region is leaked (est.) | 0 RSS | `memory_posix.cpp:287-313` |
| Guest heap commit | `mprotect` only, no memset | lazy | `xmemory.cpp:1506-1520` |
| Windows commit | `VirtualAlloc(MEM_COMMIT)`: charges commit/private, not WS | private only | `memory_win.cpp:102-115` |

**The game's commit ceiling.** The kernel reports 512 MiB of physical pages to the title (`SDK\src\kernel\xboxkrnl\xboxkrnl_memory.cpp:560-579`), so title allocations are sized for about 512 MiB of physical memory plus the virtual heaps.

**Decommit and release never return host pages.**
- `BaseHeap::Decommit` has its `VirtualFree` commented out (`xmemory.cpp:1712-1740`).
- `BaseHeap::Release` only re-protects the range, and only when `protect_on_release` is set (default false, `xmemory.cpp:40`, `:1748-1808`).
- `DeallocFixed(kDecommit)` would `mprotect`+`madvise(MADV_DONTNEED)` (`memory_posix.cpp:319-339`), but the heaps never call it.
- Result: guest RSS **ratchets up to the high-water mark of touched pages**.

### Backing ranges and views (aliasing)

| Backing file offset | Views mapped onto it | Cite |
|---|---|---|
| 0x00000000-0x7EFFFFFF | v00000000, v40000000 | `xmemory.cpp:302-361` |
| 0x80000000-0x8FFFFFFF | v80000000, v90000000 | same |
| 0x100000000-0x11FFFFFFF (512 MiB physical) | v7F000000 (GPU), vA0000000, vC0000000, vE0000000 (+0x1000), plus the raw physical view | same |

**Accounting (inferred).** A shmem page mapped in N views gets N PTEs.
- RSS (RssShmem) counts it N times.
- PSS splits it 1/N per mapping, so it counts once in total.
- Real RAM holds it once.
- lmkd picks victims by oom_score_adj first, then by size. With a high-adj foreground app, aliasing mostly affects the reported numbers and the kill order. It does not use extra RAM.
- Physical pages touched through both a CPU view (A0/E0) and the raw/GPU view show up at least 2× in RSS.
- Ashmem/shmem pages are anon-like: they can't be dropped, only swapped to zram.
- **Measure with `Pss_Shmem` in `/proc/<pid>/smaps_rollup`, not RSS.**

### Bookkeeping and zero-fill

| Item | Size | Cite |
|---|---|---|
| `page_table_` (8-byte `PageEntry` × heap_size/page_size) | v00 2 MiB, v40 126 KiB, v80 32 KiB, v90 512 KiB, physical 1 MiB, vA0 64 KiB, vC0 256 B, vE0 ~1018 KiB. **Total ≈ 4.7 MiB** | `xmemory.cpp:1206`; `SDK\include\rex\system\xmemory.h:113-115,282` |
| `system_page_flags_` | ≈ 48 KiB per physical heap | `xmemory.cpp:2102-2104`; `xmemory.h:364-372` |
| **Function table** | (code_size 0x1AF3BAC + 0x10000 thunk reserve) × 2 = **≈ 54 MiB**, committed in guest memory, then `Zero()` touches all of it, so all 54 MiB is resident shmem | `xmemory.cpp:942-972` (Zero at `:961`); `function_dispatcher.h:78` |
| XEX image 82000000-84B80000 | 43.5 MiB in guest memory (code range 82620000-84113BAC ≈ 27 MiB) | `game.log:16` |
| `SystemHeapAlloc` | zeroes each allocation (small allocations) | `xmemory.cpp:848-860` |
| `scribble_heap` 0xCD fill | off by default | `xmemory.cpp:43`, `:1542-1546`, `:1702-1706` |

**Guest unique resident (est.).** Title commits up to about 512 MiB, plus the 54 MiB function table, plus the 43.5 MiB XEX image, plus ratchet slack from the missing decommit. That gives **≈ 600-750 MiB unique (Pss_Shmem)**. RSS will read higher because of aliasing.

## Q2. Code size

Section sizes come from `build\agent3\gameplay\runs\20261126-161014-gppw1-native\legodimensions.exe` (316,924,416 B), parsed with a read-only PE parser.

| Section | Size (MiB) | Notes |
|---|---|---|
| .text | 154.05 | generated PPC→x64 code |
| .rdata | 130.62 | mostly shader/GPU blobs (table below) |
| .data | 7.36 virtual / 4.15 raw | |
| .pdata | 1.70 | x64 unwind data |
| **.tls** | **10.76** | one symbol (§4) |
| .rsrc / .reloc | 0.30 / 0.66 | |
| `rexruntime.dll` | 11.68 total (.text 6.91, .rdata 3.01) | |
| `rexgpu-xenos.dll` | 3.31 total | |

Largest .rdata symbols, from `legodimensions.map`:

| Symbol | Size | Use |
|---|---|---|
| g_compressedLinkedDxilCache | 65.74 MB | inflated to the heap (Q4) |
| g_instancedConstantsBlob | 44.36 MB | used in place (`rexlego\src\gpu_native\instanced_constants.cpp:16-22`), so file-backed |
| g_compressedDxilCache | 9.74 MB | inflated to the heap |
| g_floatBlendIndicesBlob | 7.39 MB | used in place (`float_blend_indices.cpp:15-33`) |
| kFunctionRegistrations | 2.64 MB | function pointers, so needs relocations in a PIC .so |
| FSR3 blobs | 2.27 MB | |

**arm64 .so (est.).**
- .text: 154 × 1.0-1.3 ≈ **155-200 MiB (est.)**.
- .rodata: ≈ 130 MiB (est.), assuming DXIL is swapped for SPIR-V/DXIL-equivalent blobs of similar size.
- Total ≈ 300-350 MiB (est.).
- Code and rodata pages are file-backed and clean (RssFile). They can be evicted under pressure and are not anon, so only the hot working set stays resident (est. 50-120 MiB).
- `kFunctionRegistrations` and other pointer tables become dirty RELRO pages after relocation (est. 3-6 MiB anon).

## Q3. Audio (XMA)

| Item | Count × size | Total | Cite |
|---|---|---|---|
| XMA contexts | `kContextCount` = 320 | n/a | `SDK\include\rex\audio\xma\decoder.h:84-85` |
| `av_buffer_alloc` per context | 320 × 128 KiB | **40 MiB** allocated; resident only if touched on POSIX (est.) | `SDK\src\audio\xma\xma_context.cpp:66` |
| Codec context, frame, packet per context | 320 × (FFmpeg structs) | est. 5-15 MiB | `xma_context.cpp:64-89` |
| Inline arrays (input 4088, frame 4097, 3 × 2048) | 320 × ≈ 14.3 KiB | ≈ 4.5 MiB | `context.h:285-293` |
| Guest context data | 320 × 64 B | 20 KiB (guest) | `xma_decoder.cpp:108-110` |
| Output max | 31 × 256 B per context | small | `context.h:191` |
| Audio queue | 64 frames, 8 clients; SDL frames 256 × channels floats | < 1 MiB | `audio_system.h:75,86`; `sdl_audio_driver.h:46-47`; `sdl_audio_driver.cpp:118` |
| XMA worker host thread | 128 KiB stack | small | `xma_decoder.cpp:129` |

Audio total: ≈ 10-50 MiB (est.), depending on how many contexts get touched.

## Q4. Host caches, threads, TLS

### Shader archives: the largest fixed host allocation

`BaseDxilArchive` and `LinkedDxilArchive` inflate whole archives into static `unique_ptr`s that are kept forever (`rexlego\src\gpu_native\shader_archive.cpp:367-384`, `:386-403`). `PrewarmDxilArchives` inflates all four at startup (`:475-488`); game.log reports "prepared 4/4 shader archives". Sizes below are u64 constants read from the exe.

| Archive | Compressed (MiB) | Inflated (MiB) |
|---|---|---|
| main base | 9.29 | 64.78 |
| runtime base | 0.24 | 0.92 |
| **main linked** | 62.69 | **190.36** |
| runtime linked | 0.77 | 2.33 |
| **Total** | 73.0 | **≈ 258 MiB of permanent anon heap** |

The compressed copy also stays in the binary, but it is file-backed.

### GAME (`rexlego\src\gpu_native`) caches: budgets/caps, not measured use

These may overlap with the GPU employee's report.

| Cache | Budget | Cite |
|---|---|---|
| Texture upload publication | 128 MiB | `textures.cpp:177` |
| Texture staging pool (env `LEGO_NATIVE_TEXTURE_STAGING_POOL`, default off) | 64 MiB | `textures.cpp:179-191` |
| Free texture cache | 256 MiB / 128 keys / 16 per key | `textures.cpp:329-331` |
| Buffer window LRU | ≤16 MiB per parent, 4096 entries; number of parents unbounded | `buffers.cpp:636-638` |
| Quad index cache | 16 MiB / 256 entries | `quad_index_cache.h:21-25` |
| Index snapshot cache | 8 MiB / 4096 entries | `index_snapshot_cache.h:27` |
| Texture decode scratch | 16 MiB per thread, retained | `texture_scratch.h:20` |
| Draw upload pages | 4 MiB per page × frame slots | `device.cpp:1233-1243` |
| Recording backlog | 64 MiB / 128 pending | `native_recording.cpp:151` |
| Pipeline library | max 512 MiB | `pipeline_library.cpp:36` |
| Recipe files | 128 MiB | `pipeline_recipes.h:27` |
| Shader packs | 64 / 256 MiB | `shader_archive.cpp:62-63` |
| Memory watch `g_page_versions` | 131072 × 8 = 1 MiB static | `memory_watch.cpp:22-26` |
| Footprint bitmap | 16 KiB | `footprint_index.h:32-33` |
| Native heap journal | 8192 × 256 B rings + state ≈ 2.03 MiB. Records while `native_scene_diagnostics` is on, which **defaults to true** | `native_heap_journal.h:40-41`; instance `native_skin_diagnostics.cpp:80`; cvar `:14`; hooks `:187-217` |
| Sample profiler | reserves 1M samples, only when profiling | `sample_profiler.cpp:273` |

### SDK VFS

| Item | Notes | Cite |
|---|---|---|
| Disc image device | mmaps the whole ISO (file-backed). Not used: this config reads an extracted dir (`game_data_root=game\disc`) | `SDK\src\filesystem\devices\disc_image_device.cpp:33`; `legodimensions.toml:20` |
| STFS hash-table cache | small | `stfs_container_device.cpp:721-785` |

### Threads and TLS

| Item | Windows | Android (POSIX) | Cite |
|---|---|---|---|
| Host stack per XThread | 16 MiB, **committed**: `CreateThread(NULL, stack_size, ...)` without `STACK_SIZE_PARAM_IS_A_RESERVATION`. 26 threads ≈ 416 MiB private (est.) | `pthread_attr_setstacksize`, lazy mmap, so only touched pages count (est. < 1 MiB per thread) | `SDK\src\kernel\xthread.cpp:455,1488`; `threading_win.cpp:630-631`; `threading_posix.cpp:672` |
| Guest stacks | 1 MB default from the XEX header; in guest memory | same | `user_module.cpp:169,208`; `xboxkrnl_threading.cpp:146-153` |
| **.tls 10.76 MiB**: `static thread_local std::array<…Entry…,4>,1024>,kNativeVertexStreams+1> entries` (11,141,120 B) in `ResolveBufferWindowCached` | The full TLS template is copied into every thread, so it is resident: 40-70 threads ≈ **430-750 MiB WS/private (est.)** | bionic dynamic TLS for a dlopen'd .so (inferred) allocates the block on first TLS access per thread. If it lands in .tbss, it is zero and lazily touched. Cost depends on the feature gate. | `rexlego\src\gpu_native\buffers.cpp:671`; gate env `LEGO_NATIVE_BUFFER_STREAM_CACHE` (default off) `:658-661` |
| Other thread_locals | small: draw.cpp:3954 13 KB, device.cpp:1070 10 KB, textures.cpp:1645/1744/2672, resource_registry.h:56, native_effects.cpp:94/138, integer_inputs.cpp:102, slot_growth.h:61 | same | as listed |

## Q5. Knobs

| Knob | Default (file:line) | Android value | Saving (est.) | Risk |
|---|---|---|---|---|
| `native_scene_diagnostics` | true, `rexlego\src\gpu_native\native_skin_diagnostics.cpp:14` | false | ~2 MiB plus hook CPU (est.) | low (diagnostics only) |
| `scribble_heap` | false, `SDK\src\system\xmemory.cpp:43` | keep false (true touches every allocation) | avoids +100s of MiB (est.) | none |
| `protect_on_release` | false, `xmemory.cpp:40` | keep false (it does not free pages anyway) | 0 | n/a |
| env `LEGO_NATIVE_BUFFER_STREAM_CACHE` | off, `buffers.cpp:658-661` | off | avoids touching up to 10.76 MiB per thread (est.) | none |
| env `LEGO_NATIVE_TEXTURE_STAGING_POOL` | off, `textures.cpp:179-191` | off | 64 MiB (est.) | none |
| `texture_cache_memory_limit_*` (xenos renderer only) | 24/384/768/30, `SDK\src\graphics\pipeline\texture\cache.cpp:29-44` (run toml 40/400/800/40) | soft 192, hard 384 if the xenos path is used | 200-400 MiB (est.) | more texture churn |
| `resolution_scale` / `draw_resolution_scale_*` | `cache.cpp:66-74` | 1 | big GPU saving at > 1 (est.) | none |
| `native_resolution_scale` | `rexlego\src\gpu_native\fsr3_settings.cpp:16` | < 1 (e.g. 0.67 + FSR) | render targets scale with the square of the factor (est. 30-100 MiB) | image quality |
| `rexcrt_heap_enable` | false (256 MiB from the guest heap), `SDK\src\kernel\crt\heap.cpp:22-26,191-215` | keep false | avoids 256 MiB guest | none |
| `gpu_native_buffer_watch` | true, `memory_watch.cpp:16` | keep (1 MiB static) | ~0 | correctness |
| `log_guest_memory_interval` | 0, `SDK\src\kernel\xboxkrnl\xboxkrnl_memory.cpp:68-103` | 60 for measurement only | n/a (measures used guest heap pages) | log spam |
| `log_max_file_size_mb` | 5, `SDK\src\core\logging.cpp:51` | 5 | 0 | none |

## Q6. Code changes

| Change | Saving (est.) | Effort | Risk | Cite |
|---|---|---|---|---|
| **Per-shader compressed entries with lazy inflate** (or store uncompressed in the .so/APK and use in place, so pages are file-backed and clean); drop `PrewarmDxilArchives` | **−200 to −258 MiB anon** | M | low (first-use hitch) | `shader_archive.cpp:367-403,475-488` |
| **Real guest decommit/release**: in `Decommit`/`Release`, call `madvise(MADV_REMOVE)` or `fallocate(PUNCH_HOLE)` on the shm range (MADV_DONTNEED alone does not free shared shmem pages (inferred)) | −50 to −200 MiB ratchet | M | the title may touch memory after release (comment `xmemory.cpp:1783-1785`); aliases must be punched together | `xmemory.cpp:1712-1808`; `memory_posix.cpp:319-339` |
| Heap-allocate the `buffers.cpp:671` TLS cache on demand (pointer in TLS) | desktop −430 to −750 MiB WS/private; Android small (insurance) | S | none | `buffers.cpp:671` |
| `STACK_SIZE_PARAM_IS_A_RESERVATION` on Windows `CreateThread` | desktop −400 MiB private; Android 0 | S | none | `threading_win.cpp:630-631` |
| Replace the guest-memory function table with a host sparse/file-backed table (or skip `Zero()` and only write populated entries) | up to −54 MiB (skipping `Zero()` alone saves little, since entries touch most pages) | H (S for skip-Zero) | dispatch correctness | `xmemory.cpp:942-972` |
| `madvise` away the XEX code range in guest memory (the host never executes it; data/rodata must stay) | ≈ −27 MiB | M | high if the title reads its own code (CRCs, vtables in the same range) | `game.log:16` |
| XMA: lazily allocate the 128 KiB `av_buffer` per context on first use, or lower `kContextCount` | ≤ −40 MiB | S | low | `xma_context.cpp:66`; `decoder.h:84-85` |
| Shrink cache budgets: free textures 256→64, upload publication 128→32, scratch 16 MiB per thread → shared 16 MiB, pipeline library 512→128 | −100 to −400 MiB at peak | S | re-upload/compile stutter | `textures.cpp:177,329-331`; `texture_scratch.h:20`; `pipeline_library.cpp:36` |
| Don't map unused mirror views (e.g. v40 or vC0 if never touched) | RSS only; PSS and real RAM unchanged | S | an access to a missing view faults | `xmemory.cpp:302-361` |

## Rough Android tally (est.)

| Bucket | est. MiB |
|---|---|
| Guest unique shmem | 600-750 |
| Shader archives (inflated) | 258 |
| Code/rodata resident (file-backed, evictable) | 50-120 |
| Host caches at budget (excluding GPU objects) | 100-400 |
| Audio | 10-50 |
| Page tables, bookkeeping, RELRO, misc | 10-20 |
| **Process excluding GPU** | **≈ 1.0-1.6 GiB** |

GPU memory is not included here; see the GPU report. With lazy shader archives and real decommit, about 0.25-0.45 GiB comes off.

## Open items (need the device)
1. Measure `/proc/<pid>/smaps_rollup`: Pss_Anon / Pss_Shmem / Pss_File, plus `dumpsys meminfo` and the GPU line.
2. Get real numbers with `log_guest_memory_interval=60`.
3. Count threads on the device.
4. Check whether the 10.76 MiB TLS block lands in .tbss under the arm64 toolchain.
5. Find which Win32 counter is behind "peak private" in runstats.
