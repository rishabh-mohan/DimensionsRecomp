# Android arm64 build plan: LEGO Dimensions recomp on the OnePlus Nord N30

**M18, phase 1, read-only. 2026-11-27, 04:47-05:05 CST.**

**What was done.** Phase 1 only read the source. Nothing was built or configured, no git writes were made, and no adb shell commands were run. The one exception is a single `adb devices` listing, which showed `7c2c1cc8 device`.

**Sources.** My own reads, plus three read-only Employees. Their notes are in this folder:
- `notes-e1-codegen.md`: generated code and memory ordering;
- `notes-e2-sdk.md`: SDK blockers;
- `notes-e3-game.md`: GAME blockers, paths and content.

I spot-checked about 15 of their citations against the source. One path was wrong: `rex_app.cpp` is in `src/ui/`, not `src/system/` (fixed below).

**Paths and baseline.**
- SDK = `DimensionsRecomp/rexglue-sdk` at HEAD `a7e79c0`. It is a standalone clone with its own `.git`. Local changes: `m thirdparty/simde`, `? thirdparty/fmt`.
- GAME = `DimensionsRecomp/rexlego`; the superproject is at `perf/opt` `e9262ea`.
- GEN = `GAME/generated/default`. `GAME/generated` is a **junction** to `lego-dimensions-recomp/baseline/DimensionsRecomp/rexlego/generated`. It holds 886 files, 467 MB, 438 recomp TUs.
- AF = `DimensionsRecomp/perf/notes/ANDROID-FEASIBILITY.md`.

---

## TL;DR

| Question | Answer |
|---|---|
| Is the generated code portable? | **Yes, as-is.** GEN has no raw x86 intrinsics, x86 headers, `__rdtsc`/`cpuid`, inline asm, `__declspec`, MSVC builtins or `long`. The only arch `#if` is `legodimensions_pch.h:119` (`REX_PHYS_HOST_OFFSET`). SIMD goes through SIMDe, which maps to NEON. |
| Memory ordering | `sync`, `lwsync` and `eieio` are **comments only** in GEN (77 sites). stwcx./stdcx. is already a full-barrier `__sync_bool_compare_and_swap`. **The minimal fix needs no regeneration:** a text pass over the *isolated copy* of GEN inserts `std::atomic_thread_fence(std::memory_order_seq_cst);` after each of the 77 barrier comments. Also set `LEGO_NATIVE_LOCK_ELIDE=0`. |
| Isolation | A **plain robocopy** to `build/agent18/android-build/src/DimensionsRecomp` (≈1.3-1.9 GB, under 1 min), with GEN copied as a real directory. Not `git worktree`: the SDK is a separate clone with broken submodule mappings, and GEN is untracked. |
| Toolchain | NDK **27.1.12297006** (clang 18.0.2; meets the Clang ≥18 requirement), with 28.2 (clang 19.0.1) as the fallback. CMake: the **VS 2022 bundled 3.28.3** (SDK and GAME need ≥3.25; the Android SDK's 3.22.1 is too old). Ninja 1.11 from VS. Flags: `ANDROID_ABI=arm64-v8a`, `ANDROID_PLATFORM=android-34`, `ANDROID_STL=c++_shared`. |
| Top blockers | (1) X11/Wayland pkg-config REQUIRED; (2) no ucontext in bionic, so fibers need asm; (3) missing `main_android.h`, `surface_android.h`, `GetAndroidApiLevel` and `OpenAndroidContentFileDescriptor`; (4) `-lpthread -lrt`; (5) `XE_UI_WINDOWED_APPS_IN_LIBRARY` breaks the main; (6) ReXApp always creates an SDL window, which needs JNI, so a **headless main** is required; (7) GAME `_wcsnicmp`; (8) the `native_memops` +0x1000 bug. In total ≈20 SDK items plus 2 GAME items. Most are S; the fibers and the headless main are M. |
| Build time | Windows data: GAME **1339 s at -j8** (462 steps, 438 recomp TUs) and 1039.5 s at -j10; SDK **1155.6 s** for a full build (264 steps). Estimate for android-arm64 on this i7-1255U: **≈35-55 min at -j8, ≈1.2-1.8 h at -j4** for SDK + GAME together. |
| Content | `lego-dimensions-recomp/game/disc` (7.04 GB, 22 files) and `game/tu23` (1.92 GB, 11 files), **8.96 GB** in total. adb push to `/data/local/tmp/lego/game/` takes ≈5-10 min over USB 2.0. `default.xex` needs a symlink there because that filesystem is case-sensitive. |
| Effort to guest boot | ≈3-5 working days by the estimate. Autonomously, the compile and link part (CP2-CP5 below) could plausibly be done in one long session. |

---

## 1. How code generation works, and whether the output is portable

**Pipeline.** Codegen is a *build-time* custom command, not a configure step:
- `GAME/generated/rexglue.cmake:131-151` runs `<codegen> codegen --pointer_table_scan legodimensions_manifest.toml`, with DEPFILE `generated/default/codegen.d`.
- The executable comes from `REXGLUE_HOST_CODEGEN_EXECUTABLE` (`rexglue.cmake:113-123`). Otherwise it falls back to the `rex::rexglue` target, which a cross build would compile for arm64 and then fail to run on Windows.
- **Use `build/agent2/codegen-frozen/codegen-frozen.exe`.** It is a verified no-op stand-in that only checks that the pinned GEN files exist (`build/agent2/codegen-frozen/codegen_frozen.c:1-39`). It was used for every agent2 snapshot build (`build/agent2/snap4b-steps.txt`, game-configure line). It also guarantees that the fence-patched GEN is never overwritten.

**What gets compiled.**
- GEN is an OBJECT library `<t>_recomp` with PCH `generated/default/legodimensions_pch.h` (`rexglue.cmake:78-109`).
- Include chain: `recomp.N.cpp:1` → `funcs.N.h:3` → pch → `rex/ppc.h` → `ppc/intrinsics.h`, `context.h` and others (`notes-e1 §1b`).

**Portability scan of all 886 GEN files** (`notes-e1 §1a`):

| Pattern | Hits |
|---|---|
| raw `_mm_`, `__m128`, `__m256` (not `simde_`-prefixed) | 0 |
| `immintrin.h`, `xmmintrin.h`, `emmintrin.h`, `intrin.h`, `x86intrin.h` | 0 |
| `__rdtsc`, `__cpuid`, `asm(`, `_BitScan`, `__debugbreak`, `__declspec`, `_byteswap_`, `__builtin_ia32_*`, `_Interlocked*` | 0 |
| `_MSC_VER`, `_M_X64`, `__x86_64__`, `__AVX2__`, `_WIN32` | 0. The only platform conditional is `REX_PLATFORM_WIN32` at `legodimensions_pch.h:119`. |
| `long` | 0 (fixed-width types only) |
| `REX_UNIMPLEMENTED` sites; `isync` | 0; 0. Dispatch has no isync entry (SDK `src/codegen/instruction_dispatch.cpp:319-320`), but nothing emits one. |

**The SDK headers GEN pulls in are arch-guarded:**
- `include/rex/platform.h:35-37`: `__ANDROID__` gives `REX_PLATFORM_ANDROID` plus `LINUX`.
- `platform.h:77-80`: ARM64.
- `platform.h:87-91`: x86 headers only on WIN32 or AMD64.
- `include/rex/ppc/intrinsics.h:25-27`: `arm_neon.h` on aarch64.
- `intrinsics.h:256-316`: aarch64 takes the SSE4.1-via-SIMDe `#else` path, not the native AVX2 one. It is correct, possibly slower.

**Do not define `SIMDE_FAST_CONVERSION_RANGE`.** `intrinsics.h:181-187` relies on the x86 INT_MIN sentinel.

**Builtins used:** `__builtin_bswap*`, `__builtin_rotateleft64`, GNU statement-expressions, `__attribute__((alias,weak))`. All of these are fine on ELF with clang.

**Verdict:** I found no compile blocker in GEN for `aarch64-linux-android34`. CP3 below proves it cheaply by compiling a few TUs before the full build.

**Flags to fix for speed (later, not for bring-up):**
- GAME's `-O3`/`-march` are only in the x86_64 branch (`GAME/CMakeLists.txt:862-879`), so aarch64 needs its own `-O3` branch.
- The SDK sets `-march=armv8-a` for aarch64 (`cmake/rexglue_helpers.cmake:47-63`), so there is no LSE. The SD695 (A78/A55) is ARMv8.2, so `-march=armv8.2-a+rcpc` is possible later.
- Use `-fvisibility=hidden` or `-Wl,-Bsymbolic-functions`, because `sub_*` functions are default-visibility weak and are called through the PLT (`notes-e1 §1d`).

## 2. The memory-ordering gap, and the minimal safe bring-up approach

**Current state** (verified):

| PPC instruction | Builder | What GEN contains |
|---|---|---|
| sync / lwsync / eieio | SDK `src/codegen/builders/system.cpp:33-37` / `:39-43` / `:45-49`: "x86 has strong ordering so this is a no-op", returns true | **comment only.** 14 / 48 / 15 sites. Example: `legodimensions_recomp.106.cpp:35713` is `\t// sync ` (trailing space) followed by `return;`. |
| lwarx / ldarx | `src/codegen/builders/memory.cpp:209-216` → `helpers.h:286-296` | plain load into `ctx.reserved` (217 / 25 sites) |
| stwcx. / stdcx. | `memory.cpp:412-419` → `helpers.h:308-325` | inline `__sync_bool_compare_and_swap` (255 / 49 sites). This is already a **full-barrier CAS** on arm64. |
| mfmsr / mtmsrd | `system.cpp:257` / `:325` | `std::atomic_thread_fence(seq_cst)` (788 sites). These are the only real fences. |
| guest loads and stores | pch `REX_LOAD_*`/`REX_STORE_*` (`legodimensions_pch.h:125-137`); `REX_MM_*` (`:145-231`) | volatile plus bswap, about 2.08 M scalar sites. Vector accesses use `simde_mm_load/store_si128` on `REX_RAW_ADDR` directly (24.9k + 13.7k). |

So on arm64 no hardware barrier is emitted for guest sync/lwsync/eieio. A lock release (`lwsync; stw`) or an acquire (`stwcx.; lwsync`) is then unordered with respect to the protected data.

**Options:**

| Option | Regenerate? | Cost and risk | Verdict |
|---|---|---|---|
| **(d) Text pass over the isolated GEN copy.** After every line matching `^\t// (sync\|lwsync\|eieio)\s*$`, insert `\tstd::atomic_thread_fence(std::memory_order_seq_cst);`. Expect exactly 77 insertions; abort if the count differs. | **No** | Takes seconds, and only those 77 `dmb ish` cost anything at runtime. It is a faithful barrier translation, and ARMv8 is multi-copy atomic and stronger than POWER, so properly barriered guest code is covered. `<atomic>` is already included by the pch (`legodimensions_pch.h:24-38`). Only the 77 TUs that contain a site rebuild. | **Recommended for bring-up** |
| (c) Make the codegen emit fences for arm64 (`system.cpp:33-49`), then regenerate | Yes | Codegen ≈130 s (`perf/notes/SESSION2.md:212`); about 4-6 min end to end (`agent9-codegen.md:2027`), plus a full GAME rebuild. It touches the SDK codegen and needs the real codegen exe and the manifest. | The proper long-term fix. Gate it on arm64 so x86 output stays byte-identical. |
| (a) Redefine `REX_LOAD_*`/`REX_STORE_*` as `__atomic` acquire/release in the copied pch | No | All ≈2.08 M sites become ordered, for an estimated 1.2-2× slowdown. ldar/stlr **fault on misaligned addresses**, and this misses vector accesses and memset. | Fallback only, for heisenbugs |
| (b) Make lwarx and stwcx. seq_cst | – | stwcx. is already a full barrier, and the CAS validates the plain lwarx load. | Nothing to do |
| (e) Pin all guest threads to one core | No | Trivially sequentially consistent, but slow | Triage only |

**Native hooks** (GAME):
- `LEGO_NATIVE_LOCK_ELIDE` defaults **ON** (`src/native_lock_elide.cpp:40-46`). It keeps the seq_cst fences and CAS, but its safety was argued on x86. **Set it to 0** for bring-up.
- `LEGO_NATIVE_MEMOPS` must be **0** until the +0x1000 bug is fixed (§4, G2; `src/native_memops.cpp:21`).
- `native_atomics.cpp` uses a seq_cst `atomic_ref` CAS (`:35-48`) and is ARM-safe; keep it.
- Set `LEGO_NATIVE_LIGHT_MARKERS=0` (`native_markers.cpp:17`) to reduce noise.

**Answer:** yes, it can be done without regenerating: use (d) plus `LEGO_NATIVE_LOCK_ELIDE=0`.

## 3. Isolated build setup

**Why not `git worktree`:**
1. GEN is gitignored (`GAME/.gitignore`: `generated/`; `git ls-files rexlego/generated` → 0) and is a junction into `baseline/`.
2. The SDK is a standalone clone (`git -C rexglue-sdk rev-parse --show-toplevel` = itself; the superproject shows `-a7e79c0 rexglue-sdk`). Its submodule mapping is broken (`git submodule status` → "no submodule mapping found … thirdparty/FidelityFX-SDK"), so a worktree would need submodule re-initialisation and network access.
3. A worktree writes `.git/worktrees` metadata, and the brief bans touching the perf/opt tree's git.

A plain copy also reproduces the SDK's local simde/fmt state exactly.

**Method.** This follows agent2's snapshot recipe (`build/agent2/snapB-prep.txt`, `snapB-robocopy.log`: 24,095 files, 1.13 GB copied in 34 s with `/MT:8 /XJ`).

```powershell
$R  = '<workspace>'
$S  = "$R\DimensionsRecomp"
$D  = "$R\build\agent18\android-build\src\DimensionsRecomp"
# 1. sources (no build outputs, no junction, no research/installer folders)
robocopy $S\rexglue-sdk $D\rexglue-sdk /E /COPY:DAT /DCOPY:DAT /MT:8 /XJ /R:1 /W:1 /NFL /NDL /NP /XD out FidelityFX-SDK
robocopy $S\rexlego     $D\rexlego     /E /COPY:DAT /DCOPY:DAT /MT:8 /XJ /R:1 /W:1 /NFL /NDL /NP /XD out generated
robocopy $S\thirdparty  $D\thirdparty  /E /COPY:DAT /DCOPY:DAT /MT:8 /R:1 /W:1 /NFL /NDL /NP
# 2. GEN as a REAL directory (from the junction target), then hash-compare file count/size
robocopy "$R\baseline\DimensionsRecomp\rexlego\generated" $D\rexlego\generated /E /COPY:DAT /DCOPY:DAT /MT:8 /R:1 /W:1 /NFL /NDL /NP
```

**Notes on the copy:**
- `/XD FidelityFX-SDK` saves 552 MB; it is opt-in and OFF (`CMakeLists.txt:23`). Keep `.git` inside the SDK copy (153 MB) so `git -C <copy> diff` can produce the Android patch set. That only reads the copy's own `.git`.
- Long paths: `LongPathsEnabled=1`. The longest path in the tree is 229 characters relative to `DimensionsRecomp`, and that one is under `research/`, which is not copied.

**Disk:**

| Item | Size |
|---|---|
| source copy | ≈0.7 GB SDK (without FidelityFX) + 0.47 GB GEN + 0.05 GB other ≈ **1.3 GB** |
| build tree `build/agent18/android-build/out/a64` | GAME objects ≈1.2-1.5 GB (the Windows `rexlego/out` is 1.2 GB) + SDK ≈0.5-1 GB |
| **Total** | **≈4-5 GB**, against 138 GB free on C: |

**Toolchain** (checked on this PC):
- NDK `27.0.12077973` = clang 18.0.1, `27.1.12297006` = 18.0.2, `28.2.13676358` = 19.0.1 (each `toolchains/llvm/prebuilt/windows-x86_64/AndroidVersion.txt`). The SDK requires Clang ≥18 (`CMakeLists.txt:114-127`; check at `:119-122`), so all three pass. **Use 27.1.** 28.2 is the fallback if a clang-18 bug appears.
- CMake: `cmake_minimum_required(3.25)` in both the SDK (`CMakeLists.txt:2`) and GAME (`CMakeLists.txt:5`). The SDK's `cmake/3.22.1` is too old. There is no cmake, ninja or clang on PATH. Use `C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe` (3.28.3) and `…\CMake\Ninja\ninja.exe` (1.11.0). vcvars isn't needed for an NDK build.
- adb: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe` (37.0.1).

**Configure: one GAME tree with the SDK in-tree.** GAME supports `REXSDK_DIR`, which calls `add_subdirectory` and needs no install (`generated/rexglue.cmake:9-26`). That also avoids the NDK find-root-path problem with `find_package`.

```powershell
$NDK='C:\Users\<user>\AppData\Local\Android\Sdk\ndk\27.1.12297006'
$VSC='C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake'
& "$VSC\CMake\bin\cmake.exe" -S "$D\rexlego" -B "$R\build\agent18\android-build\out\a64" -G Ninja `
  -DCMAKE_MAKE_PROGRAM="$VSC\Ninja\ninja.exe" `
  -DCMAKE_TOOLCHAIN_FILE="$NDK\build\cmake\android.toolchain.cmake" `
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-34 -DANDROID_STL=c++_shared `
  -DCMAKE_BUILD_TYPE=Release `
  -DREXSDK_DIR="$D\rexglue-sdk" -DREXGLUE_ENABLE_TRACY=OFF -DREXGLUE_BUILD_TESTS=OFF `
  -DLEGODIMENSIONS_NATIVE_GPU=OFF `
  -DREXGLUE_HOST_CODEGEN_EXECUTABLE="$R\build\agent2\codegen-frozen\codegen-frozen.exe" `
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
```

Why these values:
- **c++_shared**, because `rexruntime` (`src/system/CMakeLists.txt:51`), `rexgpu-xenos` (`src/graphics/CMakeLists.txt:101`) and TracyClient (`thirdparty/CMakeLists.txt:370`) are SHARED. c++_static in several `.so` files duplicates RTTI and exception state.
- **Tracy OFF**: it defaults ON (`CMakeLists.txt:24`) and adds another shared library.
- Vulkan is ON by default off Windows (`CMakeLists.txt:37-43`); D3D12 is Windows-only.
- The NDK sets `CMAKE_SYSTEM_PROCESSOR=aarch64`, so `rexglue_helpers.cmake:47-63` picks `-march=armv8-a`.

## 4. Ordered compile, link and first-run blockers for an android-arm64 SDK + GAME build

Target: a **headless executable launched with `adb shell` from `/data/local/tmp`**. Effort: S <1 h, M 1-4 h, L >4 h. SDK paths unless prefixed GAME.

| # | Stage | file:line | Problem | Minimal fix | Effort |
|---|---|---|---|---|---|
| 1 | configure | `CMakeLists.txt:2`; GAME `CMakeLists.txt:5` | needs CMake 3.25 | use the VS CMake 3.28.3 | S (0) |
| 2 | configure | `src/ui/CMakeLists.txt:152-166` | `pkg_check_modules(REQUIRED x11-xcb wayland-client)` runs for `UNIX AND NOT APPLE` | add `AND NOT ANDROID` | S |
| 3 | configure (cosmetic) | `CMakeLists.txt:174-213` (`:193-201`) | Android falls into linux-arm64. The code still compiles correctly via `platform.h:35-40`. | optional `if(ANDROID)` branch with `REX_PLATFORM=android-arm64` | S |
| 4 | configure / link | `CMakeLists.txt:24`; `thirdparty/CMakeLists.txt:370` | Tracy SHARED | `-DREXGLUE_ENABLE_TRACY=OFF` | S (0) |
| 5 | compile | `src/ui/CMakeLists.txt:69-82` (`:78-82`); `include/rex/ui/surface_gnulinux.h:15` | `surface_gnulinux.cpp` includes `<xcb/xcb.h>`, which the NDK lacks | exclude it `if(ANDROID)` | S |
| 6 | compile | `src/ui/window_sdl.cpp:38-41`, `:411-431` | the X11/Wayland/XCB `#else` branch | add an `#elif REX_PLATFORM_ANDROID` branch: no X11 include, surface → `nullptr` | S |
| 7 | compile | `src/ui/vulkan/vulkan_presenter.cpp:36-37`, `:799-808` | `rex/ui/surface_android.h` doesn't exist | new `include/rex/ui/surface_android.h` with an `AndroidNativeWindowSurface` that exposes `ANativeWindow* window()` (the type exists in `include/rex/ui/surface.h:30-31,42`) | S |
| 8 | compile | `src/core/threading_posix.cpp:47-52`, `:76` | `rex/main_android.h` is missing. `rex::GetAndroidApiLevel` is **defined nowhere**: a grep finds only the calls at `threading_posix.cpp:76` and `memory_posix.cpp:94`. | new `include/rex/main_android.h`: `inline int GetAndroidApiLevel(){ return android_get_device_api_level(); }` | S |
| 9 | compile | `src/core/memory_posix.cpp:56-57`, `:94` | same call; the include is commented out | include the #8 header | S |
| 10 | compile | `src/core/fiber_posix.cpp:3,32,47,55,68`; `include/rex/thread/fiber.h:23,60` | bionic has **no** getcontext/makecontext/swapcontext: 0 declarations in the NDK 27.1 sysroot `usr/include`. Fibers are mandatory (`src/system/xthread.cpp:663-666`; `src/kernel/crt/threading.cpp:91,162,243,328`). | aarch64 `.S` context switch (save x19-x30, sp, d8-d15) behind the same Fiber API, or vendor libucontext | **M** |
| 11 | compile | `include/rex/ui/windowed_app.h:27-30`; `src/ui/windowed_app_main_sdl.cpp:58` | `XE_UI_WINDOWED_APPS_IN_LIBRARY` is forced to 1 on Android, so `GetWindowedAppCreator()` is never defined | don't force it for the executable build | S |
| 12 | link | `src/core/CMakeLists.txt:101-105` (`:103-104`) | `pthread rt dl`: the NDK has no libpthread or librt | `elseif(ANDROID)` → `dl log` | S |
| 13 | link | `src/core/mapped_memory_posix.cpp:137`; `include/rex/filesystem.h:133` | `OpenAndroidContentFileDescriptor` is declared and called but **never defined** | stub returning −1, or `#if 0` the content-URI path | S |
| G1 | compile | GAME `src/updates.cpp:198` (lambda `:194-203`, outside the `_WIN32` blocks `:21-23,52-76,116-176`) | `_wcsnicmp` | `#ifdef _WIN32 … #else wcsncasecmp` (bionic has it) | S |
| G2 | first run | GAME `src/native_memops.cpp:29-31` | `Host()` hard-codes `+0x1000` for addresses ≥0xE0000000. Android's `REX_PHYS_HOST_OFFSET` is 0 (`legodimensions_pch.h:119-123`). | `return base + address + REX_PHYS_HOST_OFFSET(address);`, or run with `LEGO_NATIVE_MEMOPS=0` | S |
| G3 | perf | GAME `CMakeLists.txt:862-879` | `-O3` only on x86_64 | add an aarch64 `-O3` branch (needed for usable speed, not for bring-up) | S |
| 14 | first run | `src/core/memory_posix.cpp:93-103`, `:434-458`; `threading_posix.cpp:75` | `AndroidInitialize` has no callers, so the 4.5 GiB guest backing falls back to `/dev/ashmem` | on Android use `memfd_create(MFD_CLOEXEC)` + `ftruncate` (bionic API 30+) | S |
| 15 | first run | `src/ui/rex_app.cpp:455-460` (window is fatal), `:428-445` (plugin); SDL input/audio drivers | **ReXApp always creates an SDL window**, and SDL's Android video, audio and joystick code expects a JavaVM from `JNI_OnLoad`, which a plain executable never gets *(inferred)* | **Headless entrypoint** (below) | **M** |
| 16 | first run | `src/system/gpu_plugin_loader.cpp:39-65` | loads `<exe dir>/librexgpu-xenos.so` | push all `.so` files next to the executable; `LD_LIBRARY_PATH=$PWD` (an `$ORIGIN` RPATH is already set on UNIX, `rexglue_helpers.cmake:87-91`) | S |
| 17 | first run | `src/core/filesystem_posix.cpp:106-124` | no usable `HOME` under adb | `export HOME=/data/local/tmp/lego/home` | S (0) |
| 18 | first run | `src/system/xmemory.cpp:366-414`; the MAP_FIXED base probe (AF §2 a6) | fixed-address guest views without a reservation | watch the log; if the base is refused, reuse the macOS reserve-then-`MAP_FIXED` branch at `:366` | S-M |
| 19 | first run | `src/system/runtime.cpp:127` vs `:149-150`; `src/core/exception_handler_posix.cpp:420,436,439` | SEH/MMIO signal handlers don't chain (AF §2 a7). There is no ART sigchain in an adb executable, so the risk is lower. | leave it for bring-up; fix the chaining if hangs appear | S-M |
| 20 | first run | `src/system/xmemory.cpp:2087-2095` vs `legodimensions_pch.h:119-123` | a 16 KB page size would switch the runtime offset to 0x1000 while GEN has 0 compiled in | check `getconf PAGE_SIZE` = 4096 at CP0. The user says 4 KiB. | S (0) |

**Headless path** (SDK `notes-e2` "Headless entrypoint options"):
- **(b) Recommended: a new `headless_main.cpp`** (in the SDK `src/ui`, or in GAME), selected by a CMake switch in `cmake/rexglue_helpers.cmake:77-91`, which today always adds `windowed_app_main_sdl.cpp` and `rex_app.cpp`. It would:
  1. build `rex::Runtime` the way `ConstructRuntime` does (`src/ui/rex_app.cpp:322-422`), without `set_app_context`;
  2. call `LoadXexImage`/`PrepareModuleLaunch` (`:581-640`) without `CallInUIThreadDeferred`;
  3. resume the main thread and wait.
  It would use null input and audio factories.
- **GPU in headless mode.** With no app context, `with_presentation=false`, and Vulkan is created without surface extensions (`src/system/runtime.cpp:238-250`; `graphics_system.cpp:99-131`). The first boot uses `gpu_plugin=""`: the guest boots, and VdSwap and friends only warn (`src/kernel/xboxkrnl/xboxkrnl_video.cpp:83`). The second step uses `gpu_plugin=xenos` without presentation to exercise Vulkan device creation on the Adreno 619.
- **Guest UI.** The `--headless` kernel cvar (`src/kernel/xam/xam_ui.cpp:22`) auto-answers guest UI. With no graphics provider, the ImGui, mod_menu and ui_theme overlays are skipped (`src/ui/rex_app.cpp:493-516`).
- **(a) Stopgap, about 10 min to try:** keep ReXApp and use `--video_driver=offscreen` (`src/ui/windowed_app_context_sdl.cpp:43-53`; SDL_OFFSCREEN stays ON). The risk is JNI crashes in SDL init, because rexglue forces SDL_DUMMYAUDIO/DUMMYVIDEO OFF (`thirdparty/CMakeLists.txt:293-294`).
- **If headless proves impossible:** the smallest surface path is the vendored SDL3 `android-project` (SDLActivity, `SDL_main`), plus a `window_sdl.cpp` Android branch that reads `SDL_PROP_WINDOW_ANDROID_WINDOW_POINTER` into #7's surface (AF §4 c2). That is an APK, ≈2-3 days more.

**Already fine, so no work needed** (`notes-e2`):
- SDL's forced X11/ALSA options are ignored in its Android branch (`thirdparty/sdl3/CMakeLists.txt:1430-1665` vs `:1782`).
- `pthread_cancel` is already avoided (`threading_posix.cpp:1004-1012`).
- `shm_open` is only used on `!ANDROID` paths (`memory_posix.cpp:479-496`).
- These bionic API-34 functions are present: backtrace, iconv, posix_spawn, timerfd, eventfd, sched_setaffinity, `memfd_create`, `MAP_FIXED_NOREPLACE`.
- libusb is WIN32-only (`thirdparty/CMakeLists.txt:718-737`).
- GAME Windows-isms are all guarded except G1 (`notes-e3 §2`).
- `gpu_native` is excluded when `LEGODIMENSIONS_NATIVE_GPU=OFF` (GAME `CMakeLists.txt:61-141`, `:203-832`).

**Open compile risk:** I couldn't predict FFmpeg's aarch64 `.S` files (`thirdparty/CMakeLists.txt:451-454`, `:670-686`) or SDL3's 3.5.0-prerelease checkout under the NDK by reading alone. Expect 1-2 surprises in third-party code.

## 5. Build-time estimate (i7-1255U, 2P+8E, 32 GB)

**Measured on Windows** (clang 23 for x86-64-v3, `-O3`):

| Build | Steps | Wall | Source |
|---|---|---|---|
| SDK full (win-amd64, with D3D12) | 264 | **1155.6 s** | `build/agent2/snap1-steps.txt` ("END sdk-build … wall=1155.6s"); step count from `snap1-sdk-build.log` (`[264/264]`) |
| SDK near-full | 223 | 1263.5 s at -j8 | `snap4b-steps.txt` |
| GAME full (NATIVE_GPU=OFF) | 462 (438 recomp TUs) | **1339 s at -j8** | `snap4b-steps.txt`; `snap4b-game-build.log` `[462/462]` |
| GAME full | 471 (430 TUs) | 1039.5 s at -j10 | `snapB-steps.txt` |
| GAME | 479 (438 TUs) | 789.6 s | `snap1-steps.txt` |
| CPU-seconds, full game | – | 7,680-10,020 CPU-s | `perf-notes/agent2-baseline.md:730` (AF §4 c1) |

**Android-arm64 estimate:**
- SDK: no D3D12 or DXBC, but Vulkan, glslang, SPIR-V and FFmpeg C. About 12-20 min at -j8.
- GAME: the same 438 TUs. NDK clang 18 should be comparable per TU. SIMDe's NEON lowering of SSE/AVX inlines more code, so allow +10-30%. **About 18-30 min at -j8.**
- **Total for the first build: ≈35-55 min at -j8, ≈1.2-1.8 h at -j4.**
- Incremental: the 77 fence-patched TUs plus relink take ≈5-8 min; SDK-only edits take 1-3 min.
- M17 is building a PC Vulkan tree at the same time, so I suggest **-j6** to share the CPU. The P-cores are capped near 1.9 GHz (`perf-notes/BRIEF.md:48`).
- RAM: the largest TU is 1.87 MB and `register.cpp` is 8.6 MB (AF §3 b8). At -j6/-j8 that should fit in 32 GB.

## 6. Game content: where it is and how to get it onto the phone

**On the PC**, from `harness/legodimensions.toml` (copied into every run dir, e.g. `build/agent16/dtime/runs/20261126-053809-d-timing/legodimensions.toml:20-23`):

| Key | Value |
|---|---|
| `game_data_root` | `<workspace>\game\disc`: **7.04 GB**, 22 files (Default.xex, Default.xexp, GAME*.DAT/HDR, INSTALL0_*, NxeArt, `__DISC__`) |
| `update_data_root` | `…\game\tu23`: **1.92 GB**, 11 files (Default.xexp, PATCH*.DAT/HDR, DLC8; `game/manifest-tu23.tsv`) |
| `user_data_root` | `…\game\user` (empty) |
| Other keys | `gpu_plugin='xenos'`, `gpu_backend='d3d12'` (`:55-56`); `hid_mappings_file` |

The source ISO is `ld rom/LEGO Dimensions (USA, Europe) (En,Fr,De,Es,Nl,Da).iso` (8.74 GB). It isn't needed because the extracted files are ready.

**On the phone.** It is rooted, and `/data` has 86 GB free. `/sdcard` is FUSE on top of `/data/media`, so both are the same partition.
- Use **`/data/local/tmp/lego/game/{disc,tu23}`**: native f2fs/ext4, no FUSE overhead, and the shell can execute binaries here.
- Case: `game:\default.xex` is checked with `is_regular_file` (`src/ui/rex_app.cpp:381-403`, `notes-e3 §5`), so add `ln -s Default.xex default.xex` (and the same for `.xexp` in both folders). The VFS lookup is case-insensitive for everything else (`src/filesystem/devices/host_path_device.cpp:59-108`).
- Push: `adb push game\disc /data/local/tmp/lego/game/` and `adb push game\tu23 …`. 8.96 GB over USB 2.0 at ≈25-40 MB/s takes **≈4-8 min**. Verify with `sha256sum` against `game/manifest-*.tsv` (they list sha256 values).
- Config: the executable reads `<exe_dir>/legodimensions.toml`, and CLI `--flag=value` overrides it (`src/ui/rex_app.cpp:210-225`). `game_data_root` is required (`:322-334`). Logs default to `<exe_dir>/logs` (`:288-291`).

## 7. Phase 2: step-by-step plan with checkpoints

Every step writes only under `build/agent18/android-build/`, except the phone steps, which write only under `/data/local/tmp/lego` on the device. No perf/opt git writes. **Stop and report at any checkpoint that fails in a way that needs a design decision.**

| CP | Step | Commands / actions | Pass mark | Est. |
|---|---|---|---|---|
| **CP0** | Phone facts (adb read-only) | `adb shell getconf PAGE_SIZE; getprop ro.build.version.sdk; uname -m; df -h /data; su -c id` | 4096, 34, aarch64, ≥20 GB free, root works | 2 min |
| **CP1** | Isolated copy | the robocopy commands in §3; then compare GEN with the baseline (count 886, total bytes, plus sha256 of 5 sample files) | copy complete; GEN identical | 3 min |
| **CP1b** | Fence pass on the copied GEN | a Python script in `build/agent18/android-build/tools/fence_pass.py` inserts `std::atomic_thread_fence(std::memory_order_seq_cst);` after each `^\t// (sync\|lwsync\|eieio)\s*$`. It writes a `.orig` list and the changed-file list. | exactly 77 insertions in the expected files; the baseline is untouched | 5 min |
| **CP2** | SDK + GAME patches (§4 #2, 5-13, G1, G2, G3) in the copy, then configure (§3 command) | edits under `src/DimensionsRecomp/...`; save the patch set as `android-patches.diff` (`git -C <copy>/rexglue-sdk diff` + a GAME diff, both read-only on the copy) | configure succeeds; `compile_commands.json` shows aarch64-linux-android34 | 1-2 h |
| **CP3** | Compile probe (no link) | `ninja -C out/a64 <pch obj> legodimensions_recomp.0.cpp.o …106… …437…`, plus `fiber_posix` and `memory_posix` | all compile; this **proves GEN portability** | 10 min |
| **CP4** | SDK libraries | `ninja -C out/a64 rexcore rexruntime rexgpu-xenos …` (-j6); iterate on third-party surprises (FFmpeg .S, SDL3) | SDK libs build | 20-40 min plus fixes |
| **CP5** | Headless entrypoint plus full link | add `headless_main.cpp` and its CMake switch (§4 #15); `ninja -C out/a64 legodimensions` | ELF aarch64 PIE; `llvm-readelf -d` NEEDED lists only `libc++_shared`, `librexruntime`, `libdl`, `liblog`, `libm`, `libc`, `libvulkan`(?) | 30-55 min build + 2-4 h code |
| **CP6** | Smoke run, no content | push the executable, `*.so` and `$NDK/…/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so` to `/data/local/tmp/lego/`; run with `HOME=… LD_LIBRARY_PATH=$PWD ./legodimensions --game_data_root=/nonexistent` | logging starts; clean FATAL "game_data_root missing" (`rex_app.cpp:322-334`); no linker errors | 10 min |
| **CP7** | Content push plus headless guest boot (no GPU) | push 8.96 GB (§6), add the symlinks; run `LEGO_NATIVE_LOCK_ELIDE=0 LEGO_NATIVE_MEMOPS=0 LEGO_NATIVE_LIGHT_MARKERS=0 ./legodimensions --game_data_root=… --update_data_root=… --user_data_root=… --log_file=… --gpu_plugin= --headless=true --updates_check=false --discord_rpc=false --toypad_app_autostart=false --invalid_function_nonfatal=true` | XEX + TU loaded; 4.5 GiB guest memory mapped (memfd); guest main thread running; guest threads created; GAME*.DAT reads in the log. **This is the target milestone.** | 15 min + debug 1-3 days |
| **CP8** | Vulkan without a surface | same, with `--gpu_plugin=xenos --gpu_backend=vulkan` | the Vulkan device is created on the Adreno 619, or the log names the missing feature or format (`vulkan_device.cpp:95-139`, `render_target_cache.cpp:278-415`; cvar fallbacks per AF §2 a3) | 30 min |
| CP9 | Report | summarise the results, the patch set, timings and the next step (APK surface path or Turnip) | – | – |

**Rollback and safety:**
- Everything lives in `build/agent18/android-build/{src,out,tools}` and in `/data/local/tmp/lego` on the phone. To remove it, delete those folders.
- The baseline GEN junction target is only read.
- The phone-side writes are confined to `/data/local/tmp/lego` and don't need root. Root is used only to read diagnostics (logcat, dmesg) if needed.

**Coordination with M17:** M17 owns the memory fit and the 30 fps cap. CP7 and CP8 will report RSS (`/proc/<pid>/status`) so M17 can use it. I won't touch M17's PC Vulkan tree.

## 8. Unverified

- Nothing is compile-tested. CP3 and CP4 will show the real error list.
- SDL3 3.5.0-prerelease and FFmpeg `.S` under NDK clang 18.
- That memfd-backed 4.5 GiB shared mapping and the fixed-base guest views work under the shell uid.
- That the guest progresses far without a GPU plugin. It may block on vblank or GPU interrupts after boot. That still counts as "reaches guest boot", but it limits what CP7 can show.
- Adreno 619 Vulkan 1.1 features and formats (required: independentBlend, fragmentStoresAndAtomics, vertexPipelineStoresAndAtomics, geometryShader, fillModeNonSolid; `vulkan_device.cpp:95-139`).
- The phone's page size: the user says 4 KiB, and CP0 confirms it.
