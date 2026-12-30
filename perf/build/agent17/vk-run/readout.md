# M17 PC Vulkan proxy: readout (default vs android)

Build: `build\agent17\vk-bin` (xenos Vulkan, `LEGODIMENSIONS_NATIVE_GPU=OFF`). Exe sha256 `3CF533C7…`, 170 MB on disk; the native-D3D12 exe is about 302 MiB. Launchers: `RUN-VK.cmd` (v1) and `RUN-VK2.cmd` (v2). Machine: NVIDIA MX570 (Optimus), Vulkan 1.4.341, swapchain 1920x1080.
Counters: Get-Counter Private Bytes, Working Set, and GPU Process Memory dedicated and shared (sum of `pid_<N>_luid_*` instances). The real cadence is about 2 s (299 samples per 600 s), not the 1 s in summary.txt.

## v1 pair: static install prompt, no input (lower bound)

Both v1 runs sat on the "install 536 MB of data … Xbox 360 Hard Drive" prompt for the whole run, with 0 draws and 0 vertices in perf.csv. The numbers below are therefore a **floor** (boot plus allocators plus the GPU backend at rest), not gameplay.

| run | samples | private peak / p95 / med (MiB) | WS peak / med | GPU ded peak / med | GPU shared peak / med | private+ded+shr peak / med | fps median | CPU avg cores | close / exit | log err |
|---|---|---|---|---|---|---|---|---|---|---|
| v1 default `20261127-054115-default` | 299 | 1884 / 1876 / 1874 | 985 / 977 | 739 / 739 | 148 / 148 | 2768 / 2759 | 60.0 | 1.01 | wm_close / 0 | 0 |
| v1 android `20261127-055135-android` | 300 | 1844 / 1844 / 1843 | 943 / 942 | 739 / 739 | 143 / 143 | 2726 / 2725 | 30.0 | 0.70 | wm_close / 0 | 0 |
| **delta (android − default)** | | **−40** | **−42** | **0** | **−5** | **−42** | −30 | **−31%** | | |

The table comes from `compare.ps1`; CPU is from runstats-summary.txt.

### v1 default: `runs\20261127-054115-default`
- Private: peak 1884 MiB, median 1874 MiB (1099 MiB at the first sample). Working set: peak 985 MiB, median 977 MiB.
- GPU dedicated 739 MiB (621 MiB at start); GPU shared 148 MiB (71 MiB at start). Private + dedicated + shared: peak **2768 MiB**.
- fps: median 60.0, mean 59.85, 1% low 57.2. The frame limiter holds 60.
- Clean exit: WM_CLOSE in 0.95 s, exit 0, no crash, no dumps. The log has 0 errors and 44 warnings, all benign ("Skipping Vulkan frame presentation due to async placeholder draw usage", and `NtCreateFile FAILED d:\INSTALL0_2.HDR`, which is the install check behind the prompt).
- Shots: the 4 PNGs are byte-identical (223874 B each), confirming a static frame. v1 also mis-captured them (the sampler was not DPI-aware); fixed in kit2.

### What the default floor tells us (est.)
| Item | Value | Basis |
|---|---|---|
| GPU dedicated 739 MiB | ≈ 512 MiB shared-memory buffer (non-sparse) + EDRAM 10 MiB + RT/swapchain/FSR/staging pools ≈ 200 MiB (est.) | plan §1 G1/G3 (`android-mem-plan.md:31,33`) |
| Private − WS ≈ 900 MiB | committed but untouched: Windows commits each `CreateThread` stack in full (no reservation flag, `rexglue-sdk/src/core/threading_win.cpp:630-631`), plus the 512 MiB guest physical pre-commit, which is mprotect-only and never touched (plan P1a, `android-mem-plan.md:51`) | does not translate to Android RSS |
| WS 977 MiB | the touched host set: code (≈170 MB exe + 19 MB DLLs mapped), guest memory actually touched, heaps | the best proxy for Android RSS, excluding GPU |

### v1 android: `runs\20261127-055135-android`
- The 30 fps cap works exactly: perf.csv shows a mean of 33.333 ms, p99 34.2 ms, max 42 ms, 0 frames over 50 ms, 1% low 29.3 fps. Every 10 s bucket reads 30.0. Default, for comparison, had a max of 1359 ms and 3 frames over 50 ms.
- CPU fell from 1.01 to 0.70 average cores (−31%) at the same static frame. That is the cap's CPU saving with 0 draws; the GPU saving can't be measured here.
- Memory is almost unchanged (−42 MiB in total). On a 0-draw screen the profile's levers (texture cache 320/160, render-to-texture 24, bilinear instead of FSR) have nothing to act on: the texture cache is empty (0 misses), and the remaining ≈40 MiB is FSR plus present-path buffers (est.). **The profile's savings are only visible once real scenes load, which is what v2 is for.**
- Clean exit (0.75 s), 0 errors, the same 44 benign warnings. The 4 shots are identical (sha `9E671E65`), showing the same install prompt.

**v1 conclusion:** the floor is ≈2.73-2.77 GiB of Windows process plus GPU. 739 MiB of GPU dedicated memory is fixed regardless of profile, with the non-sparse 512 MiB shared-memory buffer as its core (est.). The 30 fps cap is exact and cuts CPU by about 31%.

## v2 pair: scripted START/A/A through vpad, 660 s, window fitted

### v2 default: `runs\20261127-060217-default-v2` (waiter exit 1 = hang dump, see below)
- **Route:**
  - START at 58 s and A at 67 s and 76 s through vpad (`input.csv`). The pad passed the install prompt (v1 never did).
  - Then the WB logo (120 s), intro cutscenes with 3D LEGO scenes (180, 241 and 301 s), and the 3D animated title "Press START button" from about 361 s to the end (shots 06-10).
  - The scripted presses all landed before the title appeared, so the run never went past the title. Draws are 0 in perf.csv, but the shots clearly show 3D rendering, so the perf draw counter does not report on xenos (est.: native-only counter).
- **Window fit worked:** `fit 1792x1048 in 2240x1328` at 4 s; 10 good shots.
- **Memory** (mem.csv):

| t (s) | phase | private | WS | GPU ded | GPU shared | total |
|---|---|---|---|---|---|---|
| 30-90 | install prompt | 1820-1825 | 904-934 | 725 | 136 | ≈2.69 GiB |
| 120 | WB logo/movie | 2272 | 1366 | 961 | 253 | ≈3.40 GiB |
| 180-301 | intro cutscenes | 2639-2658 | 1726-1844 | 1121-1122 | 325-333 | ≈4.0-4.1 GiB |
| 361-630 | 3D title loop | 2826-2843 | 1923-1938 | 1218 | 414 | **≈4.37 GiB (peak 4476 MiB)** |

- **Peaks:** private 2843, WS 1938, GPU dedicated 1218, GPU shared 414; private+ded+shr 4476 MiB (median 4108). For comparison, desktop native-D3D12 peak working set in real gameplay is 2.96-3.15 GB. Vulkan WS is 1.94 GB at the title, plus 1.6 GiB of GPU.
- **fps:**
  - 60.0 on the install prompt (0-90 s);
  - **6-18 fps through the intro cutscenes** (90-420 s, 1% low 6.2, max frame 15.1 s);
  - then ≈29-30 on the title loop even with `framerate_limit=60`. The title itself is 30 Hz guest-paced (est.: the game presents every 2nd vblank in this scene).
  - Whole-run mean 25.1 fps, 3415 frames >50 ms.
- **Hang:** 3 STUCK-LOCK episodes, the first at 163.9 s (critical section 0x84959edc, owner tid 0x17 at lr 82BDD028; the GPU thread was executing PM4 0x22). The watchdog wrote `hang-2152.dmp` (64 MB). The game **recovered** and kept running. run-game exits 1 whenever a dump exists (`kit2\run-game.ps1:398`), hence the waiter's exit=1. The process itself closed cleanly (WM_CLOSE 6.1 s, exit 0). 1.86 average cores.
- **Takeaway (est.):** the gap between the cutscene and the title vs the install prompt (+1.0 GiB private, +0.5 GiB GPU dedicated, +0.28 GiB shared) is texture cache, render targets and guest assets. That is the part the android profile's texture-cache limits target.

### v2 android: `runs\20261127-061349-android-v2` (waiter exit 0)
- **Same route:** prompt passed, then WB logo, intro cutscenes (180-300 s), 3D title from about 360 s (shots 06-10). Fit `1792x1048`. `user_data_root` is the per-run `runs\<stamp>\user`, and `game\user` is untouched (last write 2026-11-21).
- **No STUCK-LOCK, no dump**, 0 log errors. The warnings are the same benign `INSTALL0_*.DAT` probes. WM_CLOSE took **30.3 s** (default: 6.1 s), still exit 0.
- **Visuals:** shots match default frame for frame at this size (bilinear vs FSR is not visibly different at 1792x1048). No missing textures or corruption visible. Both arms look dark in the cutscenes, which may be a Vulkan gamma difference vs native (unverified; also true of default).

### v2 comparison

| run | private peak / med | WS peak / med | GPU ded peak / med | GPU shared peak / med | total peak / med (MiB) | fps median / mean / 1% low | CPU cores | hang |
|---|---|---|---|---|---|---|---|---|
| default-v2 | 2843 / 2654 | 1938 / 1838 | 1218 / 1122 | 414 / 333 | **4476 / 4108** | 30.0 / 25.1 / 6.2 | 1.86 | 3 STUCK-LOCK + dump (recovered) |
| android-v2 | 2646 / 2567 | 1712 / 1643 | 1141 / 1141 | 334 / 254 | **4118 / 3963** | 29.6 / 21.3 / 4.7 | 1.55 | none |
| delta at peak | −197 | −226 | −77 | −80 | **−358 (−8%)** | | −17% | |
| delta, steady title loop (t ≥ 421 s) | −259 (2826→2567) | −280 (1923→1643) | −77 (1218→1141) | −160 (414→254) | **−496 (−11%)** (4458→3962) | 30 vs 29-30 | | |

What the profile bought (est.):
- **≈0.35-0.5 GiB less** at the title. Most of it is host side (WS −280) plus GPU shared −160: smaller texture cache (320/160 MiB, 10 s), render-to-texture 24 MiB, no FSR, present capped at 720p, aniso 2.
- GPU dedicated barely moves (−77) because its core is the fixed 512 MiB non-sparse shared-memory buffer plus EDRAM/RT (plan §1 G1/G3, `android-mem-plan.md:31,33`). **No knob removes it; only code change C2 (zero-copy shared memory, `android-mem-plan.md:93`) does.**
- **Cost:** cutscene fps is worse with the profile (2-12 fps vs 6-18 fps per 10 s window, 1% low 4.7 vs 6.2). Likely texture re-decode churn from the tighter limit and 10 s lifetime (est.). On a slow GPU, `texture_cache_memory_limit_soft_lifetime` 10 → 20-30 is the first knob to relax. The cutscene slowness in both arms suggests MX570 xenos-Vulkan is GPU or upload bound there. It is not a cap effect.
- **The 30 fps cap** is exact on 60 Hz scenes (v1: 33.33 ms mean, p99 34.2 ms; −31% CPU). On the title loop both arms already run at 30 because the game paces that scene itself, so the cap only bites on 60 Hz screens and on any gameplay the recomp runs at 60.

## Updated N30 estimate

Method (est.): phone ≈ host pages actually touched (≈ WS) + GPU dedicated (on the N30's unified memory this is RAM) + GPU shared (host-visible and staging). Windows-only commit is excluded: private − WS ≈ 920 MiB, mostly fully committed 16 MiB `CreateThread` stacks (`threading_win.cpp:630-631`) and the untouched guest pre-commit (P1a). WS and GPU shared may overlap (mapped host-visible buffers), so the sum is an upper bound.

| scene (PC proxy) | default arm | android profile | N30 equivalent, android profile (est.) |
|---|---|---|---|
| install prompt / boot (v1) | WS 985 + 739 + 148 = 1.82 GiB | 943 + 739 + 143 = 1.78 GiB | ≈1.6-1.8 GiB |
| intro cutscenes (v2, 180-300 s) | 1844 + 1122 + 333 = 3.22 GiB | 1697 + 1141 + 326 = 3.09 GiB | ≈2.8-3.1 GiB |
| 3D title loop (v2, steady) | 1923 + 1218 + 414 = 3.47 GiB | 1643 + 1141 + 254 = **2.97 GiB** | **≈2.7-3.0 GiB** |
| in-level gameplay (not reached) | — | — | ≈3.0-3.6 GiB (title + 0.3-0.6 GiB more level assets; est., by analogy to native gameplay WS 2.96-3.15 GB) |

**Verdict (est.):** with the profile, the N30 sits **at the 3.0-3.5 GiB ceiling, not comfortably under it.** The phase-1 estimate (≈1.6-2.5 GiB with the profile, `android-mem-plan.md:203`) was **too optimistic by about 0.5-1 GiB**. The proxy shows GPU dedicated at ≈1.1 GiB (vs a 512 MiB + small-pools assumption) and touched host memory at ≈1.65 GiB at the title alone.
- To get margin, **C2 (zero-copy shared memory, ≈−512 MiB)** moves from optional to required, followed by C1-class texture work (565/ETC2 instead of RGBA8).
- Keep `resolution_scale = 1`: >1 adds a fully committed 512 MiB × scale² buffer (`android-mem-plan.md:37,158`).

### Update 07:40: M18's on-device N30 Vulkan probe (`build\agent18\android-build\vk-zero-copy-probe.md`)
- **The shared-memory buffer costs its full size on the phone.** KGSL commits at `vkAllocateMemory`: a 512 MiB allocation drops MemAvailable by 513-522 MiB. There is no sparseResidencyBuffer, so the dedicated 512 MiB buffer is mandatory. maxStorageBufferRange is exactly 512 MiB and maxAllocation is 1 GiB. Budget **≈520 MiB, fixed**.
- **C2 zero-copy is possible but not viable as-is.**
  - VK_EXT_external_memory_host is absent, and AHB BLOB tops out at 255 MiB.
  - An OPAQUE_FD dma-buf export of 512 MiB does work: MAP_FIXED, aliasing, write-watch and GPU coherency all check out.
  - But every shareable mapping is **CPU-uncached**: 2.2 vs 14 GB/s sequential, and random loads are 19× slower. Putting guest RAM on it would wreck CPU performance.
  - Decision (M18): keep memfd guest RAM and pay the 520 MiB. The "C2 required" line above is withdrawn.
- **Measurement on the phone:** PSS does **not** include KGSL/GPU allocations. Use MemAvailable deltas (or `/sys/class/kgsl/.../proc` totals), not PSS/RSS.
- **Consequence for the fit.** The ~0.3-0.6 GiB of margin has to come from:
  - textures: 565/4444/ETC2 instead of the RGBA8 BC fallback, plus tighter cache limits;
  - RT/EDRAM sizing (resolution scale 1, gamma unorm16 off);
  - pool and readback trimming (patches 01-04);
  - guest decommit of memory the game frees (P-class items in `android-mem-plan.md`).

## v3 set: gameplay route (RUN-VK3b/3c, kit3\route-v3.txt + prompt sidecar), 1800 s cap

The first RUN-VK3 default (`runs\20261127-065057-default-v3`) is **invalid**. The sidecar's run-dir finder (`kit3\toypad\toypad_sidecar.py:146`, `"-"+tag in name`) latched onto the shots temp dir, so no tags were placed. The Overseer aborted that run. RUN-VK3b renames the shots dir, and RUN-VK3c is RUN-VK3b plus the `xd3d12` arm.

### v3 default: `runs\20261127-070038-default-v3` (waiter exit 1 = hang dump)
- **Route marks:** title 291 s, story 420 s, figure prompts (batman 422 s, gandalf 484 s, wyldstyle 622 s; 9 Toy Pad LOADs), **in-level 716 s**, two walk blocks, end 1229 s. 0 timeouts. The cap was 1841 s.
- **In-level memory (t ≥ 716 s, 535 samples, MiB), peak / median:**
  - private 3209 / 3158;
  - WS 2344 / 2296;
  - GPU dedicated 1250 / 1249;
  - GPU shared 529 / 460.
  - **WS + ded + shr (N30 proxy) = 4107 / 4006.**
  - Relative to the v2 default title loop: WS +406, ded +32, shr +118, ≈ +0.5 GiB in total.
- **fps** (limit 60): run median 16.4. In-level ≈16 (p10 10, p90 20; approximate, from perf.csv rows mapped linearly to time). MX570 xenos-Vulkan runs gameplay at about half of a 30 cap.
- **Hang:** STUCK-LOCK on CS 0x84959edc (GPU at PM4 0x22) at 437 s, dump `hang-37388.dmp`, plus a second episode at 07:10:56. Both recovered. It's the same CS as default-v2, so it recurs at heavy loads in the default arm.
- **Close:** WM_CLOSE took 41 s.
- **Visual:** the level is very dark; only emissive surfaces, lens flares and the HUD read clearly (`_shots-20261127-070028-default_v3\shot-15-900s.png`, `shot-20-1200s.png`). The title and vortex cutscene are bright, and the characters show shading, so this isn't a global gamma/present fault. There is no native in-level reference shot in the tree. The A/B is the `xd3d12` arm: the same exe and route with `gpu_backend='d3d12'`.
- Known cosmetic bug: summary.txt's "whole-run" memory block is garbled. The in-level block and `compare.ps1` are correct.

### v3 android-b: `runs\20261127-073211-android-b-v3` (waiter exit 0)
- Profile: the §6 profile plus framerate_limit 30, sparse off, soft_lifetime 25 (`toml-android-b.toml`).
- Route marks: title 300 s, story 434 s, in-level 727 s, end 1295 s. 0 timeouts, 9 LOADs.
- **Health:** 0 error/STUCK lines, no dump. WM_CLOSE in 14 s.
- **In-level memory (t ≥ 727 s, 536 samples, MiB), peak / median:**
  - private 2939 / 2873;
  - WS 2103 / 2043;
  - GPU dedicated 1154 / 1153;
  - GPU shared 361 / 291.
  - **WS + ded + shr (N30 proxy) = 3599 / 3487.**
- **Knob saving vs v3 default, in-level medians:** WS −253, ded −96, shr −169. **N30 proxy −519 MiB** (peak −508). Private + ded + shr −551.
- **fps** (limit 30): in-level median 20 (p10 14, p90 21; approximate) vs 16 on default. The lighter profile (bilinear instead of FSR, aniso 2, smaller caches) also speeds up the GPU-bound MX570. It still doesn't reach the cap.
- Visual: the same dark level look as default (`shots\shot-20-1200s.png`); the profile introduces no new artefacts visible at shot resolution.

| run (v3, in-level) | WS med | GPU ded med | GPU shr med | N30 proxy peak / med | fps med | errors |
|---|---|---|---|---|---|---|
| default | 2296 | 1249 | 460 | 4107 / 4006 | ≈16 | 2 STUCK-LOCK episodes + dump |
| android-b | 2043 | 1153 | 291 | 3599 / 3487 | ≈20 | 0 |

### Opt build patches (vk-bin-opt, exe 198F47CD…; `build\agent17\patches\`, sdk copy `sdk-src-opt`)
| patch | file(s) | change | expected saving (est.) |
|---|---|---|---|
| 01-index-pool-size | `include/rex/graphics/primitive_processor.h:196` | index pool page `*3*+SIMD` → `*3+SIMD`: 12 MiB → 2 MiB pages (largest request ≤786 KB, `vulkan/primitive_processor.cpp:217-220`) | −30-45 MiB shared/host |
| 02-vma-block-size-cvar | `src/ui/vulkan/vulkan_mem_alloc.cpp` | VMA preferredLargeHeapBlockSize was 256 MiB, now cvar `vulkan_vma_large_heap_block_size_mb` (default 32) | −30-120 MiB device slack |
| 03-upload-pool-trim | `src/ui/graphics_upload_buffer_pool.cpp` | LIFO reuse plus free spare pages idle > `upload_buffer_pool_trim_age` (300) submissions (stock never frees) | −10-40 MiB host |
| 04-readback-align-evict | `vulkan/command_processor.{h,cpp}` | readback buffers ≥4 MiB round to `vulkan_readback_buffer_align_kb` (1 MiB) instead of 16 MiB; `vulkan_readback_eviction_frames` (≥8) | −10-100 MiB host-cached |
| 05-memory-stats-log | device/command processor/caches | `vulkan_log_memory_stats` per-tag/per-heap vkAllocateMemory tracker plus VMA/budget `[memstats]` log | 0 (diagnostics) |

### v3 xd3d12 A/B: `runs\20261127-080419-xd3d12-v3` (080349 is the dryrun; waiter exit 1 = hang dump)
Same exe (vk-bin 3CF533C7…), route and toml as default, only `gpu_backend='d3d12'` (`toml-xd3d12.toml` 2B39F9C3…).
- **Route marks:** title 293 s, story 422 s, in-level 717 s, end 1204 s. 0 timeouts, 9 LOADs.
- **Dark level verdict: a Vulkan rendering bug, not the level's look.** At the same route point, D3D12 renders the level fully lit: red floor and walls, the LEGO plate, Gandalf and Wyldstyle all shaded (`runs\20261127-080419-xd3d12-v3\shots\shot-15-900s.png`). Vulkan default at 900 s (`runs\20261127-070038-default-v3\shots\shot-15-900s.png`) shows only emissive strips, flares and the HUD. android-b is equally dark, so the profile is not the cause. Title and cutscenes are bright on Vulkan, and the log has no Vulkan format or RT warnings. Hypothesis (unverified): a lit-scene pass loses its contribution on the Vulkan RT/EDRAM path, e.g. a 7e3/2_10_10_10_FLOAT light buffer, a resolve or a depth reload. This needs a RenderDoc capture; it's out of scope for the memory work, but it matters for Android, which is Vulkan-only.
- **STUCK-LOCK is not Vulkan-specific.** The same CS 0x84959edc fired at 08:11:33 (≈433 s, 11 s after the story mark, during figure loading; GPU at PM4 0x36), dump `hang-53440.dmp`, recovered. Now seen on Vulkan default (v2 and v3) and D3D12, but never on android-b, which points to load/timing in the heavier profile, not to the backend.
- **In-level memory (t ≥ 717 s, 534 samples, MiB), peak / median:**
  - private 2401 / 2390;
  - WS 1721 / 1720;
  - GPU dedicated 1079 / 1079;
  - GPU shared 178 / 177.
  - **WS + ded + shr = 2978 / 2976.**
- **fps** (limit 60): in-level median 27 (p10 18, p90 33) vs 15-16 on Vulkan default. Run median 28.2. Close took 60 s.

| run (v3, in-level, same settings) | private med | WS med | GPU ded med | GPU shr med | WS+ded+shr peak / med | fps med |
|---|---|---|---|---|---|---|
| Vulkan default | 3158 | 2296 | 1249 | 460 | 4107 / 4006 | ≈15-16 |
| D3D12 (xd3d12) | 2390 | 1720 | 1079 | 177 | 2978 / 2976 | ≈27 |
| Vulkan − D3D12 | +768 | +576 | +170 | +283 | **+1030** | −45 % |

Reading (est.):
- D3D12 maps the 512 MiB shared memory as a tiled/reserved resource and commits only touched tiles. The Vulkan arm runs with `vulkan_sparse_shared_memory=false` (to match the N30, which has no sparseResidencyBuffer, per M18), so it carries the full buffer. That accounts for much of the shared/dedicated delta.
- The remaining ≈+0.5 GiB private/WS is unattributed: Vulkan driver host allocations, pipeline/SPIR-V caches, and host-visible pools counted in private. The android-opt `[memstats]` log is the tool to split it.
- On PC, D3D12 is ~1 GiB lighter and ~1.8× faster, so the Vulkan backend has the most headroom to win back. The N30 can't use D3D12 or sparse, so this is the gap to close by code (pools/RT/texture/driver allocations), not by switching.

### v3 android-opt, attempt 1: `runs\20261127-083551-android-opt-v3` (waiter exit 0; menu only)
vk-bin-opt (exe 198F47CD…) + `toml-android-opt.toml` (84530EAB…) = android-b + opt keys 32/300/1024/30 + `vulkan_log_memory_stats=true`.
- **Route failed in the menu.** Title came at 281 s, but the menu presses drifted: the DLC notice was still up at 361 s, and from 420 s to the end the game sat in the "Level Pack" menu (`shots\shot-07-420s.png`). The story gate and two LOAD waits timed out (3 timeouts, 3 LOADs). So there's no in-level window. The Overseer queued a plain rerun (09:09).
- **Health:** 0 error/STUCK lines, no dump, WM_CLOSE 1.7 s (android-b took 14 s).
- **Same-phase comparison vs android-b (medians, MiB, 20 samples each; single run, est.):**

| window | arm | private | WS | GPU ded | GPU shr | WS+ded+shr |
|---|---|---|---|---|---|---|
| 250-290 s (intro/title) | android-b | 2621 | 1685 | 1122 | 323 | 3131 |
| | android-opt | 2501 | 1647 | 1050 | 279 | 2977 (**−154**) |
| 390-430 s (menus) | android-b | 2551 | 1637 | 1124 | 220 | 2981 |
| | android-opt | 2448 | 1580 | 1084 | 198 | 2862 (**−119**) |

  Patches 01-04 save about 120-155 MiB in front-end phases, in the lower half of the −80-300 estimate. The in-level number waits on the rerun. (Default ≈ android-b in these windows, so the knob savings only show in-level.)

### Measured GPU memory breakdown (patch 05 `[memstats]`, android-opt attempt 1, front-end phase, MiB)
Last periodic dump (09:05:50): tracked vkAllocateMemory 1063.8 in 83 allocations (run peak 1145.5); device-local heap 978, host heap 86. VK_EXT_memory_budget device-local usage is 1099.2, so ≈121 MiB is driver/implicit allocation outside the tracker.

| tag | now / peak | heap | note vs E4 estimate (`opt\gpu-dedicated-breakdown.md`) |
|---|---|---|---|
| shared_memory | 512 / 512 | device | full buffer (sparse off): as expected |
| render_target | 240.6 / 240.6 (23 allocs) | device | est. 100-300; **the largest cuttable item**, already this high in menus |
| texture (VMA) | 184 / 184 (7×32 MiB blocks; 158 used, slack 26) | device | soft limit 160 is respected; patch 02 keeps slack at 26 (it was up to 256 per block) |
| readback | 73.6 / **155.7** (37 allocs, 18 resolve keys) | host | est. 10-100; peak exceeds it, so the next pool to cap |
| scratch | 16 / 16 | device | |
| presenter | 15.3 / 15.3 | device | bilinear, 720p cap |
| upload / uniform pools | 4+4 / 14+14 | host | patch 03 trims idle pages back to 4 |
| edram | 10 / 10 | device | |
| rt_transfer_pool, index_pool | 2 / 4, 0.4 / 0.7 | | patch 01: index pool is now negligible |
| driver/implicit (budget − tracked) | ≈121 | device | est. 55-180 |

In-level figures (textures and RTs grow with the level) come from the rerun. For the N30, every device item lands in the same unified RAM, so the cuttable set is RT (241), texture (184), readback (156 peak), driver (≈121), and that's where the next savings come from.

### v3 android-opt, rerun: `runs\20261127-090911-android-opt-v3` (waiter exit 0) — the measured opt result
- **Route marks:** title 291 s, story 420 s, in-level 713 s. 0 timeouts, 9 LOADs.
- **Health:** 0 error/STUCK lines, no dump. WM_CLOSE in 4.1 s.
- **In-level memory (t ≥ 713 s, 543 samples, MiB), peak / median:**
  - private 2810 / 2769;
  - WS 1975 / 1941;
  - GPU dedicated 1146 / 1145;
  - GPU shared 287 / 226.
  - **WS + ded + shr (N30 proxy) = 3391 / 3313.**
- **Patch saving vs android-b (in-level medians):** WS −102, ded −8, shr −65, private −104. **N30 proxy −174 MiB (peak −208).** That's within the −80-300 estimate. Most of it is host/shared (patches 01/03/04). Dedicated barely moves because patch 02's VMA slack win is eaten by texture-block fragmentation (see below).
- **fps** (limit 30): in-level median 19 (p10 18, p90 20), the same as android-b's ≈20, so the patches cost nothing.
- **Visual:** still the dark level (the patches don't touch it; M18's H1 is resolve readback, tested by the RUN-VK3d `android-opt-rbn` arm).

**In-level `[memstats]` breakdown (last periodic dump, frame 30000, MiB):**
- tracked vkAllocateMemory 1122.8 in 101 allocations (run peak 1173.3): device-local 1012.8, host 110.1.
- VK_EXT_memory_budget device-local usage is 1160.1 (peak 1160.8). So **driver/implicit ≈ 147** sits outside the tracker.

| tag | in-level now / peak | heap | front-end (attempt 1) |
|---|---|---|---|
| shared_memory | 512 / 512 | device | 512 |
| render_target | **243.1 / 243.1** (24) | device | 240.6 |
| texture (VMA) | **216 / 216** (8×32 MiB blocks; 159.9 used by 355 textures, **slack 56**) | device | 184 (slack 26) |
| readback | **98.1 / 158.7** (53 allocs, 26 resolve keys) | host | 73.6 / 155.7 |
| scratch / presenter / edram | 16 / 15.3 / 10 | device | same |
| upload / uniform pools | 4 (peak 40) / 6 (peak 24) | host | 4 / 4 |
| index / rt_transfer pools | 0.4 / 2 | | same |
| driver/implicit (budget − tracked) | ≈147 | device | ≈121 |

**So GPU dedicated ≈1.15 GiB = 512 shared + 243 RT + 216 texture + 41 scratch/presenter/EDRAM + ≈147 driver**, which answers the phase-3 question with measured sizes. Readback (≈100-160) and the pools are host-visible and appear under GPU shared and WS.

## Final N30 table (v3, first story level, in-level medians; PC proxy → phone est.)

| arm | private | WS | GPU ded | GPU shr | proxy WS+ded+shr peak / med | fps (MX570) | health |
|---|---|---|---|---|---|---|---|
| default (shipped keys, limit 60) | 3158 | 2296 | 1249 | 460 | 4107 / 4006 | ≈15-16 | 2 STUCK-LOCK + dump |
| android-b (knobs only, limit 30) | 2873 | 2043 | 1153 | 291 | 3599 / 3487 (−519) | ≈20 | clean |
| **android-opt (knobs + patches 01-04)** | **2769** | **1941** | **1145** | **226** | **3391 / 3313 (−693)** | ≈19 | clean |
| D3D12 reference (default keys) | 2390 | 1720 | 1079 | 177 | 2978 / 2976 | ≈27 | 1 STUCK-LOCK + dump |

**Phone estimate (est.):** android-opt in-level ≈ **3.0-3.3 GiB**, against the 3.0-3.5 GiB ceiling.
- The proxy sum is an upper bound: WS and GPU shared overlap for mapped host-visible buffers, and Windows WS includes Windows-only pages.
- The 512 MiB buffer costs ≈520 MiB on KGSL (M18), the same as here.
- The NVIDIA driver's ≈147 MiB has an unknown Adreno equivalent.
- Measure on the phone with MemAvailable deltas, not PSS.
- **Verdict:** it fits at the low end of the ceiling with little margin, for the first level only. Heavier hubs and levels will add texture/RT churn.

Next cuts, measured sizes first:
1. Resolve readback: M18's H1 / T1 would remove the 26-key, ≈100-160 MiB readback set, and probably fix the lighting. That's one config line, if T1 shows no breakage.
2. Texture VMA fragmentation: slack 56 MiB at 32 MiB blocks. Try 16 MiB blocks or a dedicated small-texture pool (≈−30).
3. Render targets, 243 MiB in 24 allocations: RT cache eviction/sizing (≈−50-120, est.).
4. Texture format: 565/ETC2 instead of the RGBA8 fallback (the 160 MiB cache would hold more, or shrink to ≈80-100 at the same hit rate).
5. Guest decommit (P-class items, plan).

### RUN-VK3d T1/T1b (M18 H1 test; 1100 s cap; ran alongside M18's -j8 Android build, so fps is noisy)
Runs: `runs\20261127-131636-android-opt-rbn-v3` (T1) and `runs\20261127-133534-xd3d12-rb0-v3` (T1b). Both waiter exit 0, 0 timeouts, 9 LOADs, in-level from ≈700-713 s, 0 error/STUCK lines, no dump, WM_CLOSE 1.6 / 2.3 s.
- **H1 is refuted.**
  - T1 (Vulkan, readback_resolve='none' + vulkan_readback_resolve=false) is **still dark** in-level (`shots\shot-15-901s.png`). The memstats confirm readback really was off: 0 resolve keys, readback 0.1 MiB (peak 7.9).
  - T1b (D3D12, readback_resolve_max_kb=0, i.e. every resolve read back) is **still lit** (`shots\shot-15-901s.png`).
  - So resolve readback neither causes the dark Vulkan lighting nor breaks D3D12. The cause is elsewhere in the Vulkan path (RT/EDRAM/format/shader). Next step: a RenderDoc capture.
- **T1 memory** (same window 715-1095 s for both, MiB): android-opt-rbn proxy median **3136** / peak **3147**, vs android-opt **3309 / 3391**, which is **−173 median / −244 peak**.
  - shr −91, WS −82, ded ±0, private −88. Device-side tags are unchanged (RT 243, texture 216, budget 1160).
  - That's the whole readback set removed (98 MiB now and 159 peak in android-opt, vs 0.1 now and 7.9 peak here), plus host pool slack.
  - Functional: the route completed with all prompts and LOADs, and no new visible artefacts at shot resolution, but there's no targeted test of effects that read resolves on the CPU.
- **T1b memory:** D3D12 with every resolve read back = proxy 3212 / 3325 vs xd3d12 (max_kb 256) 2972 / 2978, so **+240 median**. Full-screen readback costs memory on both backends, and D3D12's 256 KB cap is what keeps it small there.
- **Profile consequence:** T1 is the biggest single knob after android-b. Proxy android-opt + T1 = 3136 MiB in-level (window above), phone est. ≈2.9-3.1 GiB. It stays a commented, gated line in `android-profile.toml` until a functional check on Android: the shipped toml sets 'fast' for compatibility. A safer middle path for later is a Vulkan port of `readback_resolve_max_kb` (it is D3D12-only, `d3d12/command_processor.cpp:63`).

## Open issues (as of 09:10)
- **Vulkan in-level lighting is broken** (dark level; D3D12 on the same exe is lit). This matters most for Android (Vulkan-only). Next step: a RenderDoc capture of one in-level frame on vk-bin, looking at the lit pass's RT formats and resolves.
- **STUCK-LOCK on CS 0x84959edc** during figure/story loading, on Vulkan default (v2 at 164 s, v3 at 437 s) and D3D12 (v3 at ≈433 s). It always recovered. Not seen on android-b or android-opt. Dumps: `hang-2152.dmp`, `hang-37388.dmp`, `hang-53440.dmp`. Owner is parked at lr 83FBF868; it needs a guest-side look (kernel/threading team), not a memory fix.
- **Vulkan is ~1 GiB heavier and ~45 % slower than D3D12 on PC** with the same settings (sparse off vs tiled; ≈0.5 GiB unattributed private/WS).
- **fps:** MX570 xenos-Vulkan in-level runs at 15-16 (default) and ≈20 (android-b). An Adreno 619 is weaker, so the 30 cap is not reachable without GPU-side work.
- **Route fragility:** menu presses are time-based. android-opt attempt 1 drifted into the Level Pack menu. A screen-state gate (like the story LED gate) before New Game would make it robust.
- **Tooling:**
  - the summary.txt "whole-run" memory block is garbled (use the in-level block or `compare.ps1`);
  - perf.csv draw/vertex counters read 0 on xenos, so runstats says "NO RENDERER";
  - WM_CLOSE takes 14-60 s on heavier arms (1.7 s on android-opt).
- **Codegen side effect:** building the game target re-stamps the gitignored `rexlego\legodimensions_manifest.toml` (content identical). Reported earlier; no further game builds were done.
