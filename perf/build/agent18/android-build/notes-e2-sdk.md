# E18.2: rexglue-sdk on android-arm64, blocker list (headless adb exe)

How this was checked: read-only static reading of the SDK at HEAD `a7e79c0` plus the NDK sysroot headers and libs. **Nothing was built or configured.** Paths are relative to `DimensionsRecomp/rexglue-sdk`. Items marked "inferred" were not checked on a device.

## Toolchain

| Item | Finding |
|---|---|
| NDK clang | 27.0.12077973 = clang 18.0.1; 27.1.12297006 = 18.0.2; 28.2.13676358 = 19.0.1. All pass the Clang>=18 check (`CMakeLists.txt:119-122`). |
| CMake | `cmake_minimum_required(VERSION 3.25)` (`CMakeLists.txt:2`). SDL3 needs 3.24 for one block (`thirdparty/sdl3/CMakeLists.txt:2746`). The Android SDK CMake **3.22.1 is too old**. VS2022 has 3.28.3 at `...\VS\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe`, and no cmake is on PATH. Use that one, or install 3.25+, plus Ninja. |
| Downloads / host tools | Everything is vendored. The only FetchContent is FidelityFX, which is opt-in and OFF by default (`cmake/rexglue_fidelityfx.cmake:49-58`). `REXGLUE_HOST_CODEGEN_EXECUTABLE` and ExternalProject do not occur anywhere in CMakeLists/cmake/src. No host codegen exe is needed to build the SDK (the codegen runs offline on the game side). |
| STL | `rexruntime` (`src/system/CMakeLists.txt:51`), `rexgpu-xenos` (`src/graphics/CMakeLists.txt:101`) and TracyClient (`thirdparty/CMakeLists.txt:370`) are SHARED. Use **`-DANDROID_STL=c++_shared`**, because c++_static in several .so files gives duplicate RTTI and exception state. Push `libc++_shared.so` too. |

Recommended configure flags: `-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-34 -DANDROID_STL=c++_shared -DREXGLUE_ENABLE_TRACY=OFF -G Ninja`.

## Ordered blockers

| # | Stage | File:line | Why it fails | Minimal fix | Effort |
|---|---|---|---|---|---|
| 1 | configure | `CMakeLists.txt:2` | Needs CMake 3.25; the SDK ships 3.22.1. | Use the VS CMake 3.28 or install 3.25+. | S |
| 2 | configure | `src/ui/CMakeLists.txt:152-166` | `pkg_check_modules(REQUIRED x11-xcb / wayland-client)` runs for `UNIX AND NOT APPLE`, which includes Android. | Change it to `UNIX AND NOT APPLE AND NOT ANDROID`. | S |
| 3 | configure (cosmetic) | `CMakeLists.txt:193-201` | Android is treated as `REX_PLATFORM=linux-arm64` with `-DREX_PLATFORM_LINUX=1`, so output goes to `out/linux-arm64` and collides with real Linux builds. `platform.h:35-40` still derives `REX_PLATFORM_ANDROID=1` and `GNU_LINUX=0` from `__ANDROID__`, so the code compiles correctly. | Add an `if(ANDROID)` branch that sets `REX_PLATFORM=android-arm64`. | S |
| 4 | configure / link | `CMakeLists.txt:24`, `thirdparty/CMakeLists.txt:370`, `src/core/CMakeLists.txt:126-131`, `src/system/CMakeLists.txt:96-104` | Tracy is ON by default and builds a SHARED TracyClient that non-Release configs link. That means one more .so to push, and Tracy's Android code is untested here. | `-DREXGLUE_ENABLE_TRACY=OFF`. | S |
| 5 | compile | `src/ui/CMakeLists.txt:78-82` and `include/rex/ui/surface_gnulinux.h:15` | `surface_gnulinux.cpp` is built for every non-Win/Apple target and includes `<xcb/xcb.h>`, which the NDK does not have. | Exclude it when `ANDROID`. | S |
| 6 | compile | `src/ui/window_sdl.cpp:38-41`, `:411-431` | The `#else` branch includes `<X11/Xlib-xcb.h>` and `surface_gnulinux.h`, and calls XGetXCBConnection and the Wayland/XCB surfaces. | Add an `#elif REX_PLATFORM_ANDROID` branch that returns `nullptr` for the surface (later: an ANativeWindow from SDL props). | S |
| 7 | compile | `src/ui/vulkan/vulkan_presenter.cpp:36-37`, `:799-808` | Includes `rex/ui/surface_android.h`, which **does not exist**, and uses `AndroidNativeWindowSurface`. | Add a tiny `include/rex/ui/surface_android.h` (`AndroidNativeWindowSurface : Surface`, `window()` returns `ANativeWindow*`, `kTypeIndex_AndroidNativeWindow`), or `#if 0` that block. | S |
| 8 | compile | `src/core/threading_posix.cpp:47-52`, `:76` | Includes `<rex/main_android.h>`, which does not exist, and calls `rex::GetAndroidApiLevel()`. | Add a new `include/rex/main_android.h` with `inline int GetAndroidApiLevel(){ return android_get_device_api_level(); }` (`<android/api-level.h>`). | S |
| 9 | compile | `src/core/memory_posix.cpp:56-57`, `:94` | Same `GetAndroidApiLevel` call; the include is commented out. A git grep confirms it is **defined nowhere** in src/include. | Uncomment and include the header from #8. | S |
| 10 | compile | `src/core/fiber_posix.cpp:32,47,55,68` and `include/rex/thread/fiber.h:23,60` | Uses `getcontext/makecontext/swapcontext`. These are **absent from bionic**: in the NDK r27.1 sysroot, `ucontext.h` only pulls in `sys/ucontext.h`, which has the types but no functions. Fibers are mandatory (`xthread.cpp:666` ConvertCurrentThread for every guest thread; `kernel/crt/threading.cpp:91,162,243,328`). | Write an aarch64 asm context switch (save x19-x30, sp, d8-d15; about 40 lines of `.S`) behind the same Fiber API, or vendor libucontext (aarch64). | M |
| 11 | compile | `include/rex/ui/windowed_app.h:27-30`, `:166-183`; `src/ui/windowed_app_main_sdl.cpp:58` | `XE_UI_WINDOWED_APPS_IN_LIBRARY` is forced to 1 on Android, so `REX_DEFINE_APP` registers a creator and does **not** define `GetWindowedAppCreator()`. The SDL main then fails to compile or link. | Don't set it for the exe build (`&& !defined(REX_ANDROID_EXECUTABLE)`, or just drop it until there is an APK). | S |
| 12 | link | `src/core/CMakeLists.txt:103-104` | Links `pthread rt dl`. The NDK has **no libpthread.so / librt.so** (both are in libc), so you get `ld.lld: unable to find library -lpthread`. | Add an `elseif(ANDROID)` branch that links `dl log` (or use `Threads::Threads`). | S |
| 13 | link | `src/core/mapped_memory_posix.cpp:124-143` (call at `:137`) and `include/rex/filesystem.h:129-134` | `#if REX_PLATFORM_ANDROID` calls `filesystem::OpenAndroidContentFileDescriptor`, which is **never defined**. That is an undefined symbol in `librexruntime.so` (with `-Wl,--no-undefined`, which the NDK default sets) or when linking the exe. `IsAndroidContentUri`, `filesystem::AndroidInitialize` and `InitializeAndroidSystemForApplicationContext` (`include/rex/system.h:22-24`) are also undefined, but nothing references them. | Stub it to `return -1` in `filesystem_posix.cpp`, or `#if 0` the content-URI path. | S |
| 14 | first-run | `src/core/memory_posix.cpp:93`, `:434-458`; `src/core/threading_posix.cpp:75` | `memory::AndroidInitialize` and `thread::AndroidInitialize` have **no callers**, so `CreateFileMappingHandle` falls back to `/dev/ashmem`. Ashmem is restricted for targetSdk 29+, and its behaviour under the shell uid is unverified. The 4.5 GiB guest backing depends on this path. `shm_open` (absent from bionic) is only used in `!ANDROID` paths (`:479-496`), so that is OK. | On Android use `memfd_create(name, MFD_CLOEXEC)` (bionic API 30+, `sys/mman.h:196`) plus `ftruncate`. Sparse memory works and is not tmpfs-capped (inferred). Alternatively, call `AndroidInitialize(api)` at startup to use ASharedMemory. | S |
| 15 | first-run | `src/system/rex_app.cpp:456-460`, `:345`, `:429-431`; `src/input/sdl/sdl_input_driver.cpp:60,92`; `src/audio/sdl/sdl_audio_driver.cpp:46` | ReXApp **always creates an SDL window** (failure is fatal) and uses SDL audio and input. SDL's Android video, audio and joystick drivers expect a JavaVM from `JNI_OnLoad`, which a plain exe never gets, so null-JNIEnv crashes are likely (inferred). rexglue forces `SDL_DUMMYVIDEO/DUMMYAUDIO OFF` (`thirdparty/CMakeLists.txt:293-294`), but `SDL_OFFSCREEN` stays ON (`sdl3/CMakeLists.txt:381`). | Preferred: a headless entrypoint (see below) that never creates SDL video, audio or input. Stopgap: `--video_driver=offscreen` (`windowed_app_context_sdl.cpp:43-53`) plus null input/audio factories, and turn `SDL_DUMMYAUDIO` back ON. | M |
| 16 | first-run | `src/system/runtime.cpp:238-250`; `graphics_system.cpp:99-131`; `vulkan_provider.cpp:92-230` | Not a blocker. With no `app_context`, `with_presentation=false`, so Vulkan is created without surface extensions. With `config.graphics` null there is no GPU at all. The `gpu_plugin` default is `""` (`rex_app.cpp:61`). A named plugin that fails to load is fatal (`:435-445`). | Use `gpu_plugin=""` for the first boot, then `xenos` without presentation. | none |
| 17 | first-run | `src/system/gpu_plugin_loader.cpp:39-65` | Loads `<exe dir>/librexgpu-xenos[d\|rd].so`, and the postfix depends on the config. It also needs `librexruntime.so` and `libc++_shared.so` to be resolvable. | Push all .so files next to the exe and run with `LD_LIBRARY_PATH=/data/local/tmp/...` (or set RUNPATH to `$ORIGIN`). | S |
| 18 | first-run | `src/core/filesystem_posix.cpp:106-124` | Under adb, `HOME` is unset or not writable, so the user, config and cache folders land somewhere unwritable (inferred). | `export HOME=/data/local/tmp/rex` in the launch script; no code change. | S |
| 19 | first-run | `src/system/xmemory.cpp:366-414`; `src/system/runtime.cpp:152` vs `:175`; `exception_handler_posix.cpp:420-439` | The guest views use a fixed-address hint (`MapFileView`). Only macOS reserves the range first, so a busy arm64 address space may refuse the hint and boot fails. The SEH and signal handler are installed before memory init and don't chain. For an adb exe there is no ART sigchain, so this is low risk. | Watch the logs. If the base is refused, use the reserve-then-`MAP_FIXED` path (the `:366` macOS branch) on Android too. | S–M |
| 20 | first-run | prior study §a6 (`REX_PHYS_HOST_OFFSET`) | 16 KB-page kernels break 4 KB-granular guest mappings. | Check `getconf PAGE_SIZE` on the device; most current phones use 4 KB. | ? |

## Prior study (ANDROID-FEASIBILITY.md) re-verified

| Item | Status |
|---|---|
| a1 X11/Wayland pkg-config, surface_gnulinux, window_sdl X11 | **Confirmed** (#2, #5, #6). |
| a1 SDL forcing X11/ALSA/Pulse/PipeWire ON | **Harmless.** SDL only evaluates those in its `UNIX AND NOT APPLE` branch (`sdl3/CMakeLists.txt:1782`); its Android branch is `:1430-1665` and links `dl log android OpenSLES`. |
| a2 shm/ashmem | **Nuanced.** `shm_open` is only on `!ANDROID` paths. The real problem is AndroidInitialize never being called, so the code falls back to ashmem (#14). |
| a3 GetAndroidApiLevel / main_android.h | **Confirmed undefined** in both places (#8, #9). |
| a3 pthread_cancel | **Already handled.** It uses `pthread_kill` with kThreadTerminate (`threading_posix.cpp:1004-1012`), and `setcanceltype` is guarded (`:1420`). Affinity, `sigqueue` and `__GLIBC__` are guarded too (`:795-836`, `:896-901`, `:57-62`). |
| a6 16 KB pages | Unchanged (#20). |
| a7 surface_android.h | **Confirmed missing** (#7). |
| c1 GPU plugin / headless | Plugin loading works for an exe (#17). A headless runtime path exists (#16). |
| **New** | #1 CMake 3.25; #4 Tracy SHARED; #10 bionic has no ucontext functions; #11 `XE_UI_WINDOWED_APPS_IN_LIBRARY` breaks the main; #12 missing libpthread/librt; #13 undefined `OpenAndroidContentFileDescriptor`; #15 SDL JNI in a non-APK exe; c++_shared needed for the 3 SHARED libs. |

Other bionic checks, verified in the API-34 headers: `backtrace` (API 33), `iconv` (28), `posix_spawn` (28), `getpwuid_r`, `sysinfo`, `timerfd`, `eventfd`, `sched_setaffinity`, `pthread_setname_np`, `memfd_create` (30), `MAP_FIXED_NOREPLACE`, `mmap64` and `off64_t`/`fseeko64` are all present. `execinfo`, `wordexp`, `gnu_get_libc` and `pthread_getaffinity_np` are not used outside Android guards. FFmpeg arm64 NEON `.S` files (`thirdparty/CMakeLists.txt:451-454`, `:670-686`) should assemble with NDK clang (inferred). glslang, VMA, vulkan-headers and spirv-headers are vendored and portable. Vulkan cannot be turned off (`CMakeLists.txt:37-47`), but that is fine. libusb is WIN32-only (`thirdparty:718-737`).

## Headless entrypoint options

| Option | What | Pros / cons | Effort |
|---|---|---|---|
| **(b) recommended** | A new `src/ui/headless_main.cpp` (or game-side) that builds `rex::Runtime` directly. Copy `ConstructRuntime` (`rex_app.cpp:322-422`) with no `set_app_context`, then `register_modules`, `LoadXexImage`, `PrepareModuleLaunch` (`:581-640`, minus `CallInUIThreadDeferred`), `main_thread->Resume()`, then wait. Use null audio and input, and `config.graphics` set to null or the xenos plugin without presentation. Add the `--headless` cvar (`xam_ui.cpp:22`) to skip guest UI. | No SDL video, JNI or window at all, and Vulkan has no surface. Needs a CMake switch in `cmake/rexglue_helpers.cmake:69-81` so it is compiled instead of `windowed_app_main_sdl.cpp`. | M |
| (a) | Keep ReXApp with `--video_driver=offscreen --headless gpu_plugin=""`. | Fewer new lines, but the SDL window, input and audio still initialise, with JNI crash risk. The presenter path needs a surface. | S code, risky |

## SDK files to edit

`CMakeLists.txt` (#3), `src/core/CMakeLists.txt` (#12), `src/ui/CMakeLists.txt` (#2, #5), `thirdparty/CMakeLists.txt` (optional: SDL_DUMMYAUDIO/VIDEO), `src/core/threading_posix.cpp` (#8), `src/core/memory_posix.cpp` (#9, #14), `src/core/fiber_posix.cpp` + `include/rex/thread/fiber.h` (+ new `src/core/fiber_aarch64.S`) (#10), `src/core/mapped_memory_posix.cpp` or `filesystem_posix.cpp` (#13), `src/ui/window_sdl.cpp` (#6), `src/ui/vulkan/vulkan_presenter.cpp` (#7), `include/rex/ui/windowed_app.h` (#11), **new** `include/rex/main_android.h` (#8), **new** `include/rex/ui/surface_android.h` (#7), **new** `src/ui/headless_main.cpp` + `cmake/rexglue_helpers.cmake` (option b). Possibly `src/system/xmemory.cpp` (#19).

## Effort

- **Configure, compile and link** the SDK for arm64: about 1–1.5 days. That is 12 S items plus the fiber asm (M), with one or two configure/build iterations expected to show issues not visible by reading, especially in third-party code.
- **Headless entrypoint** (option b): about 0.5 day.
- **First-run bring-up** to guest boot (memfd, address-space base, SEH, plugin, storage paths): about 1–3 days. This is the uncertain part.
- **Total: about 3–5 days.**
