# BUILD-WHEN-APPROVED: Android arm64 build + headless phone boot (M18)

Status at 05:57 local: everything up to configure is done (CP0-CP2). The build (CP3-CP5) needs **`ninja.exe`**. Its first launch raised a permission prompt that timed out while the user was away, so nothing has been compiled with ninja yet. One approval of the script below runs CP3 through CP7 end to end.

## TL;DR: one command
```powershell
cd <workspace>\build\agent18\android-build
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_and_run.ps1
```
- Stages run in order: `probe` (CP3), `sdk` (CP4), `link` (CP5), `smoke` (CP6), `boot` (CP7). The script stops at the first failure.
- To run a subset: `-From link -To link`. Other options: `-Jobs 4|8` (default auto: 4 if another clang/ninja/cl is running, else 8), `-BootSeconds 600`, `-MinMemAvailMB 300`.
- PC writes stay under `build\agent18\android-build\` (`out\a64`, `out\logs`, plus SDK libs in `src\DimensionsRecomp\rexglue-sdk\out\linux-arm64`).
- Phone writes stay under `/data/local/tmp/lego/` (`bin/`, `logs/`, `user/`). No root, no APK, no settings changes.
- Logs go to `out\logs\cp*.log|txt`.

## Exact commands, if run by hand
`$N = "C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe"`, working directory `build\agent18\android-build`.

| CP | Command | Expected |
|---|---|---|
| (re)configure, optional, already done | `"C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe" -S src\DimensionsRecomp\rexlego -B out\a64` (cached: NDK 27.1 toolchain, arm64-v8a, android-34, c++_shared, Release, `REXGLUE_SKIP_CODEGEN=ON`, `LEGODIMENSIONS_NATIVE_GPU=OFF`, Tracy/tests off) | about 12 s, 1250 TUs |
| CP3 probe | `& $N -C out\a64 -j4 CMakeFiles/legodimensions_recomp.dir/cmake_pch.hxx.pch CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.0.cpp.o CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.106.cpp.o CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.437.cpp.o rexglue-sdk/src/core/CMakeFiles/rexcore.dir/fiber_posix.cpp.o rexglue-sdk/src/core/CMakeFiles/rexcore.dir/memory_posix.cpp.o rexglue-sdk/src/core/CMakeFiles/rexcore.dir/mapped_memory_posix.cpp.o rexglue-sdk/src/core/CMakeFiles/rexcore.dir/threading_posix.cpp.o rexglue-sdk/src/core/CMakeFiles/rexcore.dir/timer_queue.cpp.o CMakeFiles/legodimensions.dir/28c39c9dacae54a0c532762b54fefebc/build/agent18/android-build/src/DimensionsRecomp/rexglue-sdk/src/ui/headless_main.cpp.o` | 5-10 min. The PCH and 3 recomp TUs (the fenced one, 106, included) compile at `-O3`. |
| CP4 SDK libs | `& $N -C out\a64 -j4 rexruntime rexgpu-xenos` | 20-40 min at -j4 (SDL3, FFmpeg, glslang, the rex* libs). Produces `rexglue-sdk\out\linux-arm64\librexruntime.so` and `librexgpu-xenos.so`. |
| CP5 link | `& $N -C out\a64 -j4 legodimensions` (not `all`: that also builds the unneeded arm64 `rexglue` CLI) | The remaining ~437 recomp TUs plus GAME sources, then the link. 1.2-1.8 h at -j4, 35-55 min at -j8. Then: `llvm-readelf -d out\a64\legodimensions` should show NEEDED librexruntime.so, libc++_shared.so, libc, libm, libdl, liblog, libandroid. |
| CP6 smoke | Push `out\a64\legodimensions`, `librexruntime.so`, `librexgpu-xenos.so`, NDK `sysroot\usr\lib\aarch64-linux-android\libc++_shared.so`, `tools\phone\run_boot.sh` and `mon.sh` to `/data/local/tmp/lego/bin/`, `chmod 755`. Then run `cd /data/local/tmp/lego/bin && LD_LIBRARY_PATH=$PWD timeout 60 ./legodimensions --game_data_root=/nonexistent --headless=true --log_file=../logs/cp6.log` | Under 1 min. PASS means a clean logged error exit: no linker error and no SIGSEGV/SIGBUS. |
| CP7 boot | `head -5 /proc/meminfo`, then `nohup sh run_boot.sh > ../logs/cp7.stdout 2>&1 &`. Every 10 s `sh mon.sh <pid>` reports VmRSS, VmSwap, Threads, MemAvailable, SwapFree and the last log line. The run stops (SIGTERM, then SIGKILL) on timeout (600 s) or when MemAvailable < 300 MB. Then pull `cp7.log` and grep logcat for lmkd/tombstone lines. | Guest boot milestones in `cp7.log`: content mount (disc + TU23), XEX load, kernel init, guest main thread start, then guest threads running with no GPU. Expect the guest to stall waiting on the GPU (no GPU emulation headless), so a timeout here is a PASS if milestones were reached. |

`run_boot.sh` sets `LEGO_NATIVE_LOCK_ELIDE=0 LEGO_NATIVE_MEMOPS=0 LEGO_NATIVE_LIGHT_MARKERS=0` (x86-TSO-dependent fast paths off) and runs:
```
./legodimensions --game_data_root=/data/local/tmp/lego/game/disc --update_data_root=/data/local/tmp/lego/game/tu23 \
  --user_data_root=/data/local/tmp/lego/user --gpu_plugin= --headless=true --updates_check=false --discord_rpc=false \
  --toypad_app_autostart=false --invalid_function_nonfatal=true --log_file=/data/local/tmp/lego/logs/cp7.log --log_flush_interval=1
```

## Already verified without ninja
- **Patches:** 18 diffs in `patches\` (see `patches\README.md`). `tools\verify_patches.ps1` re-applies them to the original files and gets byte-identical results to the copy.
- **Syntax checks** (NDK clang++ `-fsyntax-only` with the real flags):
  - SDK + GAME + small third-party libraries: 396 TUs.
  - SDL3 + FFmpeg: 406 TUs.
  - All 440 generated recomp TUs (fenced ones included).
  - All pass except two headers that ninja generates at build time.
- **Fibers on the phone:** the aarch64 asm fiber switch passed `fibertest` (`/data/local/tmp/lego/test/fibertest`).
- **Content on the phone:**
  - Location: `/data/local/tmp/lego/game/{disc,tu23}`, 33 files, 9,619,218,330 bytes.
  - All 31 manifest hashes match. `default.xex` sha256 `86dca0c4…ef7bb` matches on PC and phone.
  - The monitor script was tested on the phone: MemAvailable about 4.6 GB, SwapFree about 7.7 GB.

## Risks to watch
- **CP3:**
  - The `-O3` aarch64 compile of very large recomp TUs (memory per clang process). The PC has 31.7 GB RAM, with about 10.7 GB free at 05:58 while other agents' work was running. Prefer `-Jobs 4` unless the machine is otherwise idle.
  - Generated headers: `glslang/build_info.h` (uses `C:\Users\<user>\AppData\Local\Microsoft\WindowsApps\python3.exe`, Python 3.11.9, verified) and codegen `embedded_templates.h` (cmake -P).
- **CP5:**
  - Link size and relocation range of the huge recomp binary (`-mcmodel=small`, ±4 GiB ADRP range; it should fit).
  - `-fexperimental-library` is set only on SDK targets. If GAME code uses jthread or stop_token, add it to the GAME too.
- **CP7:**
  - **De-risked at 06:03 by `tools\phone\memprobe.cpp`** (NDK clang++, run from `/data/local/tmp/lego/test/`; output in `out\phone-memprobe.txt`). It mirrors `xmemory.cpp` `map_info`/`MapViews` and the patch 04 memfd code, but maps with `MAP_FIXED_NOREPLACE`. Results, all PASS:
    - memfd plus a 0x120001000-byte ftruncate works.
    - The 9 views map at base `1<<32`, with physical memory at `0x200000000`. No candidate base from `1<<32` to `1<<47` overlaps an existing mapping, so the SDK's plain `MAP_FIXED` would not clobber anything in a process like this.
    - The A0/C0/physical, E0 to physical+0x1000, and 80/90 aliases all work.
    - A SIGSEGV write-watch fault resumes correctly.
    - Touching 256 MiB cost 256 MiB of MemAvailable, and all of it was returned on exit with no leftover process.
  - Still untested on the phone: the real binary's address-space layout. It loads at a high PIE address, so a collision is not expected.
  - GAME `OnPostSetup` side features (discord, updates, toypad) are disabled through cvars.
  - Signal-based MMIO and write-watch handlers on bionic.
  - No GPU headless, so a stall after boot is expected. CP8 (Vulkan without a surface) is the next step.

## Phase 2 findings not in android-build-plan.md (the plan is unchanged, sha8 a8fae9b1)
- **libc++ 18 (NDK r27.1, `_LIBCPP_VERSION` 180000) gaps:**
  - No `std::atomic_ref` (fixed by 16/17).
  - No floating-point `std::from_chars` (fixed by 12/17). The GAME's `double&` calls silently bound to the deleted `bool` overload.
  - No `clock_cast` (fixed by 12).
  - `jthread`/`stop_token` are experimental-only (fixed by 15).
  - NDK 28.2 (libc++ 19) would remove most of these. It is a fallback if more gaps appear at link time.
- **bionic:** no robust mutexes (13), no `ucontext` (07), no `shm_open` (04).
- **Codegen re-run hazard:** the GEN custom command has `restat` and there was no `.ninja_log`, so the first ninja run would have re-run codegen and overwritten the fenced sources. Fixed by 14 plus `-DREXGLUE_SKIP_CODEGEN=ON`. `build.ninja` was checked: there is no codegen rule.
- **robocopy `/XJ`** also skips file symlinks (15 libmspack files). They were copied in by hand.
- **Shared SDK outputs** land in `src\DimensionsRecomp\rexglue-sdk\out\linux-arm64\` (`librexruntime.so`, `librexgpu-xenos.so` and the static third-party libraries), not in `out\a64`.

## Vulkan memory probe (Adreno 619)
See vk-zero-copy-probe.md: KGSL commits eagerly, no sparse residency, so the shared-memory buffer costs a full ~513-522 MiB; zero-copy via OPAQUE_FD dma-buf works but is CPU-uncached (133 ns vs 7 ns loads), so keep the memfd guest backing.

