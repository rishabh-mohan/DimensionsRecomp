# E17.3: 30 fps cap, PC Vulkan build, memory measurement

Read-only research. Paths are relative to `DimensionsRecomp\` unless absolute. SDK = `rexglue-sdk`, GAME = `rexlego`. FAC = `perf-notes/FINDINGS-AND-CHANGES.md`. "(est.)" marks an estimate; "(inferred)" marks a conclusion drawn from code, not tested.

## TL;DR
- **Cap at 30 fps:** set `framerate_limit = 30` (toml, or `--framerate_limit=30`). It is read on every swap, works on xenos D3D12 and Vulkan alike, and needs no code change (`rexglue-sdk/src/graphics/command_processor.cpp:60-66,1014,1085-1087`).
- **The 60 fps "unlock" is not a game patch.** With `vsync=false` (the default) the guest vblank fires at 1 kHz, and `framerate_limit=60` is the only cap (FAC:248-251). `frame_rate='30'/'60'` has no effect while vsync is off (inferred, `graphics_system.cpp:172-176`).
- **No Vulkan build exists.** All 15 CMakeCaches have `REXGLUE_USE_VULKAN=OFF`, and all 690 `rexgpu-xenos.dll` copies are D3D12-only (byte scan). The build recipe is in §B.
- **Measurement:** `perf/harness/run-game.ps1` already samples working set and private bytes. Add GPU Process Memory counters and a small `VK_EXT_memory_budget` log hook (§C). Phone-relevant number = private + device-local + host-visible.

---

## A. Frame pacing and the 30 fps cap

### A1. Pacing mechanisms
| Mechanism | Where | Default | Effect |
|---|---|---|---|
| Guest vblank thread | `rexglue-sdk/src/graphics/graphics_system.cpp:156-194` (interval 172-176, `MarkVblank` 342) | — | Interval = `vsync ? (1/refresh)/vblanks_per_refresh : 1 ms`. Refresh comes from `video_mode_refresh_rate`, default 60 (`src/ui/window.cpp:78`; clamped 24-240 at `src/kernel/xboxkrnl/xboxkrnl_video.cpp:76-79`) |
| `frame_rate` cvar | `graphics_system.cpp:38-43` | `"30"` | `"60"` → 2 vblanks per refresh. Comment: a 30 fps title swaps on every 2nd vblank; "30" keeps the console cadence. UI text: `rexlego/src/ui_theme.cpp:148-150` ("30 as on the console"). **Only matters when vsync=true** (inferred) |
| `vsync` cvar | `rexglue-sdk/src/graphics/command_processor.cpp:41-58` | false, kInitOnly | Controls guest vblank pacing and the GPU-thread wait policy (`:1175-1193`), **not host vsync**. The `true` path is untested (`:47-50`) |
| `framerate_limit` cvar | `command_processor.cpp:60-66`; `LimitFramerate()` `:1006-1047`; called after `IssueSwap` in `ExecutePacketType3_XE_SWAP` `:1051-1091` (call `:1085-1087`) | 0 (off), range 0-1000 | Sleeps to about 1 ms before the deadline, spins the rest, re-anchors after stalls. Runs on the GPU command thread and is backend-agnostic |
| Kernel `VdSwap` | `src/kernel/xboxkrnl/xboxkrnl_video.cpp:440-521` | — | Only writes a `PM4_XE_SWAP` packet; no pacing |
| Vulkan present mode | `src/ui/vulkan/vulkan_presenter.cpp:52-59` (cvars `vulkan_allow_present_mode_{immediate,mailbox,fifo_relaxed}`, all true); order IMMEDIATE→MAILBOX→FIFO_RELAXED→FIFO `:1389-1410` | IMMEDIATE when available | Not a limiter. Comment `:1385-1388`: forcing FIFO was reverted because "the presenter shares the guest's queue, and a vsync-gated present starves the guest" |
| Native D3D12 (Windows only) | `rexlego/src/gpu_native/device.cpp:75` `native_fps_limit`=240; env `LEGO_NATIVE_FPS_LIMIT` `:1786-1796`; `LimitFrameRate` `:1797-1822` (call `:1884`); `native_vsync` `:77,863-868` | 240 | The native path ignores `framerate_limit`, which it never registers (`device.cpp:1660-1661`). Irrelevant to Android |

### A2. 360 vs recomp
| Question | Answer |
|---|---|
| Did the 360 game run at 30 fps? | Yes, per the SDK and UI comments (`graphics_system.cpp:38-43`, `ui_theme.cpp:148-150`) |
| How does the recomp reach 60? | 1 kHz vblank (vsync off) plus `framerate_limit=60`. The installer writes `framerate_limit=60`, `frame_rate='60'` (`rexlego-installer/TomlConfig.cs:108-109`). Sample toml: `perf/build/agent11/selftest/default-20261122-020455/run-ok/legodimensions.toml:34-36,55-56`. Uncapped title screen runs at about 100-230 fps (FAC:248-251). No game-side fps/vblank patch found (grep of `rexlego/src`) |
| Measured cost | Uncapped devoff2: 163 fps, median 7.07 ms, 3.52 cores (FAC:216). 60 fps cap: 16.66 ms, 2.12 cores (FAC:239). These are title-screen runs from different windows, so the comparison is indicative only |

### A3. Smallest way to cap at 30
| Option | Change | Notes |
|---|---|---|
| **1 (recommended)** | `framerate_limit = 30` in `legodimensions.toml`, or `--framerate_limit=30` | No code change. Read every swap (`command_processor.cpp:1014`), so it applies live. Same on Windows xenos-Vulkan and Android |
| 2 | `vsync = true` + `frame_rate = '30'` | Console cadence (2 vblanks per swap at 60 Hz), but kInitOnly and **untested** (`command_processor.cpp:47-50`) |
| 3 (Android default) | Change the `framerate_limit` default at `command_processor.cpp:64` under `#if REX_PLATFORM_ANDROID`, or have the Android first-run toml write `framerate_limit=30` | One-line change (est.) |
| Later | Swappy / `VK_GOOGLE_display_timing` for display-locked pacing | (est.) Android often exposes only FIFO, which risks the starvation in `vulkan_presenter.cpp:1385-1388` |

### A4. Does a cap reduce pressure?
| Resource | Effect | Basis |
|---|---|---|
| Guest simulation | Fewer guest frames simulated, not just fewer presented. The GPU thread blocks in the limiter, so the guest is throttled by back-pressure | (inferred) FAC:249; FAC:196 (the game stays at most 1 frame ahead) |
| CPU | 3.52 → 2.12 cores going from uncapped to 60 (FAC:216, 239). 30 fps is about another ~40% less (est.) | |
| GPU / power / bandwidth | Roughly halved going from 60 to 30 (est.) | |
| Memory footprint | **No change.** Frames in flight are fixed: `kMaxFramesInFlight=3` (`include/rex/graphics/vulkan/command_processor.h:533`), D3D12 `kQueueFrames=3` (`include/rex/graphics/d3d12/command_processor.h:246`). Swapchain `minImageCount = max(kSubmissionCount, caps.min)` (`vulkan_presenter.cpp:1325-1329`). Texture cache limits are independent | code |

---

## B. PC Vulkan build

### B1. Existing builds: none
| Check | Result |
|---|---|
| `CMakeCache.txt` under `build\` (15 found) | SDK caches all have `REXGLUE_USE_D3D12=ON`, `REXGLUE_USE_VULKAN=OFF`: `build\sdk`, `build\sdk-dev`, `build\dev`, `build\agent2\snap1-sdk`, `build\agent2\s5\ffx-a\b`. The rest only carry `LEGODIMENSIONS_NATIVE_GPU` |
| `rexgpu-xenos.dll` under `build\` | 690 copies, 12 distinct sizes (3.37-3.45 MB). Byte scan: 0 Vulkan symbols (`VulkanCommandProcessor`, `vkCreateGraphicsPipelines`, `VulkanGraphicsSystem`) and 39-43 D3D12 symbols in each, so **all are D3D12-only** |
| SDK option defaults | `rexglue-sdk/CMakeLists.txt:34-47`: on WIN32, D3D12 ON and Vulkan OFF; on other platforms D3D12 forced OFF and Vulkan ON |

### B2. Relevant build facts
| Item | Location |
|---|---|
| Vulkan sources in plugin | `rexglue-sdk/src/graphics/CMakeLists.txt:46-56`, added `:90-91`; `add_library(rexgpu-xenos SHARED)` `:101`; links `Vulkan::Headers` + VMA `:143-147` |
| rexruntime also branches on Vulkan | `rexglue-sdk/src/core/CMakeLists.txt:122`, so rebuild it too (inferred) |
| Backend choice | `src/graphics/plugin_main.cpp:40-52`: `gpu_backend="any"` prefers D3D12 if compiled in, so **set `gpu_backend='vulkan'`** (`src/ui/rex_app.cpp:66-69`; `gpu_plugin` `:61-64`, kInitOnly; load `:435-436`) |
| Plugin load | `src/system/gpu_plugin_loader.cpp:31-46,57-65`: loads `rexgpu-xenos{,d,rd}.dll` from the exe folder |
| Game staging | `rexlego/CMakeLists.txt:197` `rexglue_setup_target(legodimensions)` without `GPU_PLUGINS` (macro `rexlego/generated/rexglue.cmake:77-108`; loop `rexglue-sdk/cmake/rexglue_helpers.cmake:145-167`). In practice the DLL is copied by hand (`README-dev.md:210-211,254,339-349`, which also warns about stale copies) |
| Native GPU must be OFF | `rexlego/CMakeLists.txt:61-63` (native GPU is Windows D3D12 only); Plume Vulkan excluded `:94-98` |
| Presets | SDK `rexglue-sdk/CMakePresets.json:10-31` (windows-base: Ninja Multi-Config, clang, `out/build/${presetName}`), `win-amd64` `:108`. GAME `rexlego/CMakePresets.json:6-19`, `win-amd64-release` `:86`. Game configure: `README-dev.md:191-197` |
| FidelityFX | With both backends on, auto selects dx12 (`cmake/rexglue_fidelityfx.cmake:71-104`). Vulkan FFX needs LunarG SDK ≥ 1.3.250 (`:13-36`). Keep FFX off or dx12 at first |

### B3. Recipe (not run)
```powershell
# 1. SDK with both backends (Vulkan headers/VMA are vendored per graphics/CMakeLists.txt:143-147 (inferred))
cd DimensionsRecomp\rexglue-sdk
cmake --preset win-amd64 -DREXGLUE_USE_VULKAN=ON -DREXGLUE_USE_D3D12=ON
cmake --build out/build/win-amd64 --config Release --target rexgpu-xenos rexruntime
cmake --install out/build/win-amd64 --config Release        # if the game consumes the install tree

# 2. Game, standard xenos path
cd ..
cmake -S rexlego -B <game-build> -DREXSDK_DIR=../rexglue-sdk -DLEGODIMENSIONS_NATIVE_GPU=OFF
cmake --build <game-build> --config Release

# 3. Stage the plugin (or add `GPU_PLUGINS xenos` to rexglue_setup_target at rexlego/CMakeLists.txt:197)
Copy-Item rexglue-sdk\out\build\win-amd64\Release\rexgpu-xenos.dll <game-build>\Release\
```
`legodimensions.toml`:
```toml
gpu_plugin  = "xenos"
gpu_backend = "vulkan"
framerate_limit = 30      # phone-like pacing
```
Optional: add a `win-amd64-vulkan` preset inheriting `win-amd64` with `"cacheVariables": {"REXGLUE_USE_VULKAN": "ON"}`.
Risk: Vulkan SPIR-V shader translation/bytecode availability on this build has not been checked (est.).

---

## C. Memory measurement

### C1. Existing tooling
| Tool | What it records | Location |
|---|---|---|
| `perf/harness/run-game.ps1` | 1 s samples of `WorkingSet64` and `PrivateMemorySize64` into `samples.csv`; `peak_ws_mb`/`peak_private_mb` in `summary.json`; `-GpuLog` NVML `gpu.csv` has **no memory columns** | RG:23, 280-288, 371; gpu.csv 217-229, 289 |
| Source of the ~3 GB figure | `build\agent3\gameplay\runs\*\summary.json`: peak_ws 2415-3154 MB. Run `20261126-155419-gppw1s-native`: peak_ws 3154, peak_private 3679 MB. Printed by `gameplay_post.py:221-222`. **These are native D3D12 runs, not xenos/Vulkan** | |
| agent8 bench | ws, peak_ws, commit (= PrivateMemorySize64), peak_commit | `perf/bench/agent8/run/common.ps1:144-157` |
| synth_test | `K32GetProcessMemoryInfo` | `perf/bench/agent8/profiler/synth_test.py:502-509` |
| gpu-aot | DXGI `QueryVideoMemoryInfo` LOCAL | `tools/gpu-aot/native_compatibility.cpp:98` |
| `perf_log_csv` | No memory counters | `rexglue-sdk/src/core/perf/counter.cpp:22-52` |

### C2. Vulkan memory accounting in the SDK
| Fact | Location |
|---|---|
| VMA is created with `VMA_ALLOCATOR_CREATE_EXT_MEMORY_BUDGET_BIT` when the extension is present | `src/ui/vulkan/vulkan_mem_alloc.cpp:66-72`; ext flag `vulkan_device.cpp:192`, `include/rex/ui/vulkan/device.h:193` |
| VMA is only used by the texture cache | `texture_cache.cpp:1197,1995,2331` |
| Raw `vkAllocateMemory` calls bypass VMA | `shared_memory.cpp:143,247`; `texture_cache.cpp:2223,3023,3077,3095`; `vulkan_upload_buffer_pool.cpp:145`; `vulkan_util.cpp:94,153`; `command_processor.cpp:1160` |
| Shared memory: 512 MB sparse device-local buffer | `vulkan/shared_memory.cpp:26-27,50-91`; cvar `vulkan_sparse_shared_memory` default true |

So `vmaGetHeapBudgets`/`vmaCalculateStatistics` would undercount. Use the driver-wide budget query instead.

### C3. Proposed plan (Windows, xenos+Vulkan build from §B)
| Step | Action |
|---|---|
| 1 | Run the existing `run-game.ps1` scenario (same save/route as the agent3 gameplay runs) with `gpu_backend='vulkan'`, both uncapped/60 and 30 |
| 2 | In parallel, at 1 s: `typeperf "\Process(legodimensions)\Private Bytes" "\GPU Process Memory(pid_<PID>*)\Dedicated Usage" "\GPU Process Memory(pid_<PID>*)\Shared Usage" -si 1 -o mem.csv` (or `Get-Counter` with the same paths) |
| 3 | **VK budget hook** (code change, est. ~30 lines): in the Vulkan command processor's swap path, every N swaps (e.g. 60), call `vkGetPhysicalDeviceMemoryProperties2` with a chained `VkPhysicalDeviceMemoryBudgetPropertiesEXT`. Log per heap `heapUsage`, `heapBudget` and the `DEVICE_LOCAL` flag; gate it behind a new cvar such as `vulkan_log_memory_budget` (est.). The same hook works on Android |
| 4 | Report peak and p95 of: private bytes, device-local usage, host-visible (non-device-local heap) usage, and **phone total = private + device-local + host-visible** |
| 5 | Repeat with texture-cache limits at SDK defaults 24/384/768 vs shipped 40/400/800 (`cache.cpp:29-44`; sample toml `:45-48`) to size the Android limits |

### C4. Emulating unified memory on a discrete GPU
| Method | Notes |
|---|---|
| Sum the counters | Discrete VRAM is **not** in the working set or private bytes, so add device-local usage to private bytes |
| Tighter texture-cache limits | Mimic a phone budget (est.) |
| `vulkan_sparse_shared_memory=false` | Gives a realistic full commit of the 512 MB shared memory rather than sparse binding (est.) |
| Job Object memory cap | Hard-limit the process commit, e.g. 4-5 GB, to emulate the 8 GB phone (AF:645 R7) (est.). Does not cover VRAM |
| Run on the Iris Xe iGPU | The user's PC has an MX570 plus Iris Xe (AF:95). Iris Xe is a true unified-memory device, so heap usage there approximates the phone. Select it with the Vulkan device-index cvar or the Windows per-app GPU preference (est.) |

### Caveats
- FAC fps/core figures are title-screen runs from different windows.
- The ~3 GB peaks are native D3D12. Xenos-Vulkan adds 512 MB shared memory plus texture cache, so it is likely higher (est.).
- `vsync=true` is untested; the FIFO-starvation risk applies on Android.
