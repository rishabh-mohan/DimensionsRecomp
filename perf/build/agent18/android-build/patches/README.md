# Android arm64 bring-up patches (M18)

Each `NN-*.diff` is one fix. Together they turn the `perf/opt` tree (SDK = `rexglue-sdk`, GAME = `rexlego`) into the isolated copy at `build\agent18\android-build\src\DimensionsRecomp`, which configures for `android-arm64` (NDK r27.1, API 34) as a headless executable launched with `adb shell`.

- **Paths:** paths are relative to the `DimensionsRecomp` root (`a/<rel>`, `b/<rel>`). Diffs were generated with `git diff --no-index` from the original tree (read-only) against the copy (`tools\make_patches.ps1`).
- **Apply order:** apply in numeric order, from `DimensionsRecomp\`:
  ```
  git -c core.autocrlf=false apply --whitespace=nowarn patches\NN-name.diff
  ```
- **Verified:** `tools\verify_patches.ps1` copies the original versions of all touched files into `scratch\applytest`, applies the 29 applied patches (00-17, 19-29) in order and compares each result with the copy by SHA-256. Result: all patches apply and every file matches.
- **Android-only changes:** every code change is inside `__ANDROID__`, `REX_PLATFORM_ANDROID`, `ANDROID` or `ANDROID_ABI` guards, or a new file only used there. The Windows and Linux builds are unchanged. The one exception is 00, which edits generated code and is meant only for the copy.

| # | File(s) | Purpose |
|---|---|---|
| 00 | GEN `rexlego/generated/default/legodimensions_recomp.*.cpp` (39 TUs) | Memory-ordering safety on ARM's weak memory model. PPC `sync`/`lwsync`/`eieio` and the `lwarx`/`stwcx.` reservation pairs get real fences: 77 `std::atomic_thread_fence` insertions made by `tools\fence_pass.py`. The list is in `tools\fence_pass_changed.tsv`. On x86 these were no-ops because of TSO. No regeneration needed. |
| 01 | SDK `src/ui/CMakeLists.txt` | Don't require X11/Wayland on Android; link `android` and `log` instead. |
| 02 | SDK `include/rex/ui/surface_android.h` (new), `src/ui/window_sdl.cpp` | `ANativeWindow` surface type that the SDL window code expects on Android. |
| 03 | SDK `include/rex/main_android.h` (new) | `GetAndroidApiLevel()` (reads `ro.build.version.sdk`), which the SDK referenced but never defined. |
| 04 | SDK `src/core/memory_posix.cpp` | `memfd_create` for the guest physical-memory backing on bionic (no `shm_open`). |
| 05 | SDK `src/core/CMakeLists.txt` | bionic has no `-lpthread`/`-lrt`; link `dl` and `log`. |
| 06 | SDK `src/core/mapped_memory_posix.cpp` | Stub for the content-URI path (SAF), which needs a JavaVM. Plain file paths work. |
| 07 | SDK `include/rex/thread/fiber.h`, `src/core/fiber_posix.cpp` | bionic has no `ucontext` (`makecontext`/`swapcontext`), so fibers use an aarch64 asm context switch. The standalone `fibertest` passed on the phone. |
| 08 | GAME `src/updates.cpp` | `_wcsnicmp` becomes `wcsncasecmp` off Windows. |
| 09 | GAME `src/native_memops.cpp` | Uses `REX_PHYS_HOST_OFFSET` instead of the Windows-only physical-offset constant. |
| 10 | GAME `CMakeLists.txt` | `if(WIN32 AND NOT ANDROID_ABI)` around the `.rc`/Windows-only block, and aarch64 `-O3` flags. |
| 11 | SDK `cmake/rexglue_helpers.cmake`, `src/ui/headless_main.cpp` (new), `src/ui/rex_app.cpp`, `include/rex/ui/windowed_app.h` | `REXGLUE_HEADLESS_MAIN`, on by default on Android. It is a `main()` with no SDL, window or JNI. It uses the nop audio and input backends, runs no GPU plugin, and forces the kernel `headless` cvar on so guest XAM dialogs auto-answer. SIGINT/SIGTERM flush the log and exit. |
| 12 | SDK `include/rex/string/numeric.h`, `include/rex/chrono/chrono.h` | libc++ 18 (NDK r27) has no float `std::from_chars` and no `clock_cast`. The existing portable fallbacks are now also enabled on `__ANDROID__`. |
| 13 | SDK `src/core/threading_posix.cpp` (3 sites) | bionic has no robust mutexes, so the `PTHREAD_MUTEX_ROBUST` and `EOWNERDEAD` paths are compiled only on Linux and skipped on Android. |
| 14 | GEN `rexlego/generated/rexglue.cmake` | `option(REXGLUE_SKIP_CODEGEN)`. When ON, `legodimensions_codegen` is an empty target. Without it, the first ninja run would re-run codegen and overwrite the fenced GEN sources from 00. Configure with `-DREXGLUE_SKIP_CODEGEN=ON`. |
| 15 | SDK `CMakeLists.txt` | On Android, adds `-fexperimental-library` (C++ only). libc++ 18 keeps `std::jthread` and `std::stop_token` (used by `timer_queue.cpp`) behind the experimental gate. Both are header-only there. |
| 16 | SDK `include/rex/atomic_ref.h` (new), `src/system/xmemory.cpp`, `src/system/xobject.cpp` | `rex::atomic_ref<T>` is `std::atomic_ref` when `__cpp_lib_atomic_ref` is defined, otherwise an equivalent built on the `__atomic` builtins (libc++ 18 lacks `atomic_ref`). |
| 17 | GAME `src/compat_from_chars.h` (new), `src/settings_{config,registry,frontend}.cpp`, `src/native_atomics.cpp` | `lego_from_chars` sends float parses to the SDK fallback on Android. Without it a `double&` silently binds to the deleted `bool` overload. `native_atomics` uses `rex::atomic_ref`. |
| 18 (candidate, pending test) | SDK `include/rex/graphics/flags.h`, `src/graphics/{,d3d12/,vulkan/}command_processor.cpp` | `../../vk-readback-max-kb.patch` (sha8 52C83E4A; not applied or built). Makes `readback_resolve_max_kb` a common cvar that Vulkan honours (D3D12 parity). H1 (dark in-level lighting) was REFUTED by M17 T1/T1b: this is NOT the dark-level fix. It remains a possible memory cap (T1 saved -173 MiB median / -244 MiB peak in-level). Apply only with user approval. |
| 19 | SDK `src/core/dbg_posix.cpp` | Android only: `debug::Break()` logs a CRITICAL line plus an `_Unwind_Backtrace`/`dladdr` backtrace, flushes, and returns unless a debugger is attached. The SIGTRAP killed CP7 (rc=133) and suppressed the debuggerd tombstone. |
| 20 | SDK `src/audio/nop/nop_audio_system.cpp` | Android only: the nop audio system creates a null `AudioDriver` that discards frames and releases the client semaphore at 256 samples / 48 kHz (5.333 ms) on a pacer thread. `DestroyDriver` deletes it. Before this, `CreateDriver` returned NOT_IMPLEMENTED, the guest XAudio2 init failed and teardown hit R6025 (pure virtual) -> KeBugCheck in CP7. |
| 21 | SDK `src/ui/rex_app.cpp`, `src/system/runtime.cpp`, `src/graphics/vulkan/command_processor.cpp` | Android only: headless mode loads the GPU plugin (`--gpu_plugin`/`--gpu_backend`) and fails if it can't. The runtime skips presentation when the `headless` cvar is set. Vulkan `IssueSwap` without a presenter submits the frame and logs `Headless swap #N` (N=1, then every 300). Without a GPU, CP7 stuck on CS 0x84959edc. |
| 22 | SDK `include/rex/graphics/primitive_processor.h` | M17 opt 01 (index pool size), from `build\\agent17\\patches\\`, applied unmodified. |
| 23 | SDK `src/ui/vulkan/vulkan_mem_alloc.cpp` | M17 opt 02 (VMA block-size cvar), applied unmodified. |
| 24 | SDK `src/ui/graphics_upload_buffer_pool.cpp` | M17 opt 03 (upload pool trim), applied unmodified. |
| 25 | SDK `include/rex/graphics/vulkan/command_processor.h`, `src/graphics/vulkan/command_processor.cpp` | M17 opt 04 (readback align/evict), applied unmodified. |
| 26 | SDK `src/input/nop/nop_input_driver.cpp`, `src/ui/rex_app.cpp` | Android only: the nop input driver listens on 127.0.0.1:`REXGLUE_VPAD_PORT` (default 9192) for one line per pad state (`<buttons> <lt> <rt> <lx> <ly> <rx> <ry>`) and releases all buttons on disconnect; headless mode attaches the `EmulatedToypad` portal (TCP 9191) when `toypad_emulation` is set. Driven from the PC by `tools\route_run.ps1`/`tools\route_runner.py` with M17's route-v3 and prompt_sidecar over adb forward. Needs the rex_app snapshot for 21 (`patches\snapshots\21-sdk-headless-gpu-no-presenter`). |
| 27 | SDK `src/graphics/vulkan/texture_cache.cpp`, `src/graphics/vulkan/command_processor.cpp` | Android only: headless frame dump. With `--headless_shot_interval_s=N` (default 0 = off), the no-presenter swap path re-requests the swap source every N s, copies mip 0 to a readback buffer (own command pool and fence, after EndSubmission) and writes a half-size uncompressed RGB PNG to `headless_shot_dir` (default `/data/local/tmp/lego/logs/shots`), logging mean luma. RGBA8/BGRA8/A2B10G10R10 sources only. Needs the command_processor snapshot for 25 (`patches\snapshots\25-sdk-opt04-readback-align-evict`). |
| 28 | SDK `src/system/xthread.cpp` | Android only, diagnostic: cvar `kthread_kernel_time_tick` (default true) starts one host thread that writes a big-endian 1 ms tick into X_KTHREAD+0x58 (`unk_58`, KernelTime on the console) of every live guest thread. The title's D3D ring-buffer spin (sub_83FAF180) reads it as its timeout clock against the threshold at 0x847F9AC0; left at 0 that spin never times out. |
| 29 | SDK `include/rex/graphics/vulkan/command_processor.h`, `src/graphics/vulkan/command_processor.cpp` | Android only, diagnostic: cvar `vk_gpu_timing_log_s` (int, default 0 = off). When >0, each submission's command buffer gets a TOP_OF_PIPE/BOTTOM_OF_PIPE timestamp pair (ring of 256 submissions in a `VK_QUERY_TYPE_TIMESTAMP` pool, created on first use), read with `vkGetQueryPoolResults` when its fence completes; the blocking `vkWaitForFences` in `CheckSubmissionFenceAndDeviceLoss` (also behind `AwaitAllQueueOperationsCompletion`) is timed with `steady_clock`. Every N s of wall time it logs `vk_gpu_timing: wall=5.00s gpu_busy=4.71s (94%) gpu_union=4.50s (90%) submissions=812 avg_gpu=5.8ms max_gpu=31.0ms fence_wait=3.90s (78%) skipped=0` (busy = sum of per-submission intervals, union = non-overlapping part). Disables itself with one warning if the graphics queue family reports `timestampValidBits` 0. Needs the snapshots `patches\snapshots\27-sdk-headless-shot-dump` (`command_processor.cpp`) and `patches\snapshots\25-sdk-opt04-readback-align-evict` (`command_processor.h`). |

Files touched by more than one patch (`rex_app.cpp`: 11, 21; Vulkan `command_processor.cpp`: 21, 25, 27, 29; Vulkan `command_processor.h`: 25, 29) have their post-patch state under `patches\\snapshots\\<patch>\\<rel>`. `tools\\make_patches.ps1` diffs each later patch against that snapshot.

## Copy-only fixes (not diffs)
- **libmspack symlinks:** robocopy `/XJ` skipped 15 symlinked files under `rexglue-sdk/thirdparty/libmspack` (lzxd.c, cabextract, ...). They were copied in as regular files with the same content. The original tree is untouched.
- **Configure command:** see `../BUILD-WHEN-APPROVED.md`. It needs `-DREXGLUE_SKIP_CODEGEN=ON`, `-DLEGODIMENSIONS_NATIVE_GPU=OFF` and `-DREXGLUE_HOST_CODEGEN_EXECUTABLE=` (frozen Windows codegen; never run because of 14).

## Static verification (NDK r27.1 clang++ `-fsyntax-only`, the exact flags from `compile_commands.json`)
- SDK `src/` + GAME `src/` + small third-party libraries: 396 TUs. All pass after fixes 12-17, except two generated headers that ninja creates at build time (`glslang/build_info.h`, made by `python3 build_info.py`; and codegen `embedded_templates.h`).
- SDL3 + FFmpeg: 406 TUs, all pass. Assembly (`.S`) files were not checked.
- Generated recomp: all 440 GEN TUs pass, fenced ones included (36.7 min at -j4).
- Logs are in `out\syntax\<tag>\`.
