# E18.3: GAME (rexlego) Android arm64 build study

Scope: read-only source inspection and greps of `DimensionsRecomp\rexlego` (GAME) and the relevant `rexglue-sdk` files. Nothing was built or configured.
Paths below are relative to GAME unless they are prefixed with `sdk/` (= `DimensionsRecomp\rexglue-sdk`).

## 1. CMake / SDK consumption

| Topic | Finding | file:line |
|---|---|---|
| cmake_minimum_required | 3.25 | `CMakeLists.txt:5` |
| Languages | `CXX RC` on WIN32, `CXX` elsewhere; C++23 | `CMakeLists.txt:8-14` |
| Generated include | `include(generated/rexglue.cmake)` | `CMakeLists.txt:17` |
| NATIVE_GPU option | `LEGODIMENSIONS_NATIVE_GPU` defaults OFF. Setting it ON on non-WIN32 is a FATAL error | `CMakeLists.txt:22`, `:62` |
| SDK discovery | Cache var **`REXSDK_DIR`** (not REXGLUE_SDK_DIR). If set: `add_subdirectory(${REXSDK_DIR} rexglue-sdk)`, an in-tree build that needs **no prior install**. Otherwise `find_package(rexglue 0.10.0 CONFIG)` (or the exact `REXSDK_VERSION`) through CMAKE_PREFIX_PATH, FATAL if not found | `generated/rexglue.cmake:9-26` |
| Recomp flags | `/EHa` / `-fasync-exceptions` on WIN32 only; `-gline-tables-only` by default (`REXGLUE_RECOMP_DEBUG_INFO`) | `generated/rexglue.cmake:38-54` |
| Generated sources | `generated/default/sources.cmake` (886 files, about 467 MB) | `generated/rexglue.cmake:57-65` |
| Target setup | `rexglue_setup_target` creates the OBJECT lib `<t>_recomp` with PCH `generated/default/legodimensions_pch.h`. Both targets get `add_dependencies(... legodimensions_codegen)` | `generated/rexglue.cmake:70-73, 78-109 (89-91, 96, 108)` |
| Codegen at configure? | **No.** It is a build-time `add_custom_command` (`codegen --pointer_table_scan legodimensions_manifest.toml`, DEPFILE `generated/default/codegen.d`). The stamp already exists, so it only reruns when inputs change, but the command is still a DEPENDS | `generated/rexglue.cmake:131-151` |
| Codegen executable | `REXGLUE_HOST_CODEGEN_EXECUTABLE` (FILEPATH, FATAL if the file is missing). The fallback is target `rex::rexglue`, which a cross build compiles for arm64 and then **cannot run on Windows**. **Pass `-DREXGLUE_HOST_CODEGEN_EXECUTABLE=<host x64 rexglue.exe>`** | `generated/rexglue.cmake:113-123` |
| dll_targets | Included only if the file exists | `generated/rexglue.cmake:154-156` |
| SDK arch flags | UNIX && !APPLE && aarch64 → `-march=armv8-a`. The NDK reports CMAKE_SYSTEM_PROCESSOR=`aarch64`, so this matches. The x86 flags (`-mcmodel=large`, `-msse4.1`) are guarded | `sdk/cmake/rexglue_helpers.cmake:47-63 (54)` |
| SDK entry point | `rexglue_configure_target` always adds `windowed_app_main_sdl.cpp` and `rex_app.cpp`, so the app is SDL3-based. It sets the `$ORIGIN` RPATH on UNIX. DLL/FidelityFX copies are WIN32-only. GPU_PLUGINS staging happens only if plugins are passed | `sdk/cmake/rexglue_helpers.cmake:77-172 (80-82, 87-91, 104-143, 147-167)` |

**Windows/x86 bits in GAME CMake when NATIVE_GPU=OFF.** None of these break an Android build:

| Item | Guard | file:line |
|---|---|---|
| `.rc` resource | WIN32 | `CMakeLists.txt:190-192` |
| `/MAP` link flag | WIN32 | `:198-201` |
| plume / d3d12 / llvm-mc COFF shader banks / FSR3 / fingerprint | entire `if(LEGODIMENSIONS_NATIVE_GPU)` block, skipped | `:61-141`, `:203-832` |
| `TT_LOCK_TRACE` | OFF by default; FATAL on non-WIN32 | `:144-154` |
| `gpu_wait_backoff.cpp` added | NATIVE_GPU OFF (the TU is empty off Windows) | `:184-188` |
| POST_BUILD copy of `res/achievement_unlocked.wav` | unconditional, but `cmake -E` is portable | `:837-843` |
| ThinLTO linker opts | WIN32-only; ThinLTO is OFF by default | `:884`, `:902-906` |
| **`-march=x86-64-v3` and `-O3`** | only in the `x86_64\|AMD64` branch. **On aarch64 the recomp target gets no `-O3`.** For perf builds, add an aarch64 branch with `-O3` | `:862-879` |

GAME calls `rexglue_setup_target(legodimensions)` **without GPU_PLUGINS** (`CMakeLists.txt:197`).

## 2. GAME compile blockers (android-arm64, NATIVE_GPU=OFF)

`src/gpu_native/*` is compiled only inside `if(LEGODIMENSIONS_NATIVE_GPU)` (`CMakeLists.txt:61-141`). Its headers are included only under `_WIN32 && LEGODIMENSIONS_NATIVE_GPU`:
- `main.cpp:23`: `native_direct_startup.h` contains unguarded `windows.h`, `CreateProcessW` and `_putenv_s`, but it is reached only under that guard.
- `legodimensions_app.h:37-53`

**Ordered blockers.** The grep found only one unguarded blocker:

| # | file:line | Issue | Minimal fix | Effort |
|---|---|---|---|---|
| 1 | `src/updates.cpp:198` | `_wcsnicmp` inside `RelocateMovedInstall` (`:179-235`), which is called from `OnConfigurePaths` (`legodimensions_app.h:223`) | `#ifdef _WIN32` `_wcsnicmp` `#else` `wcsncasecmp` (bionic has it). Alternatively, make it a no-op on POSIX, since it only relocates a moved Windows install | S |
| (note) | `src/updates.cpp:190-209` | Uses `std::wstring`. wchar_t is 4 bytes on Android, but it is only used to compare path prefixes, so it compiles and the logic is fine | none | – |

**Already guarded.** Each of these has an `#else` branch or becomes an empty TU on Android:

| File | Guarded ranges |
|---|---|
| `crash_popup.cpp` | 10-186 (whole file under `_WIN32`) |
| `discord_presence.cpp` | 36-40, 165-400, 404-436 (`#else` at 429) |
| `gpu_wait_backoff.cpp` | 61-423 (`_mm_pause` at 289 is inside) |
| `sample_profiler.cpp` | 21-326 |
| `settings_config.cpp` | 17-29, 86-153 (POSIX fcntl/unistd path, OK on bionic) |
| `cheat_engine.cpp` | 21, 154-181, 189-199, 206-215 |
| `toypad_app.cpp` | 17-21, 102-198, 205-221, 234-256 |
| `updates.cpp` | 21-23, 52-76, 116-176 |
| `native_process_exit.h` | 4-15 |
| `native_heap_journal.h` | 6-7, 56-57 (`_mm_pause` under an x86 guard) |
| `main.cpp` | 16-21 (`__declspec(dllexport)` under `_WIN32`) |
| `legodimensions_app.h` | 50, 73, 413 |

**Not found** in src outside gpu_native and probes: SEH `__try`, `_aligned_malloc`, `__debugbreak`, `sprintf_s`, `strcpy_s`, `fopen_s`, `LoadLibrary`. The raw grep is in the scratch file `grep1.txt`.

**Generated code:**
- Uses SIMDe `simde_mm_*`, which is portable.
- The PCH defines `REX_PHYS_HOST_OFFSET` as 0x1000 only for WIN32 or (APPLE && ARM64), and as **0** otherwise, which includes Android.
- Uses setjmp/longjmp and the global lock macros.
- The main cost is compile time and memory for 467 MB of sources.

## 3. native_memops +0x1000 bug: STILL PRESENT

- `src/native_memops.cpp:29` sets `kPhysicalWindow = 0xE0000000`.
- `:31` has `u8* Host(u8* base,u32 address){ return base + address + (address >= kPhysicalWindow ? 0x1000u : 0u); }`.
- It is used at `:66, :88, :118, :142`.
- On Linux/Android, the generated code (PCH `REX_PHYS_HOST_OFFSET`) and the SDK (`sdk/include/rex/system/xmemory.h:41-47` `PhysicalHostOffset`, `:57-59` `GuestPtr`) use offset **0**. memops would therefore read and write 4 KB off for E0+ addresses.
- **Fix:**
  ```cpp
  u8* Host(u8* base, u32 address) { return base + address + REX_PHYS_HOST_OFFSET(address); }
  ```
  `REX_PHYS_HOST_OFFSET` comes from `legodimensions_pch.h`, already included at `:1`. `rex::memory::GuestPtr(base, address)` also works.
- Leave `:52` (the `PhysicalKey` +0x1000) and `native_heap_journal.h:70` alone. They model guest-physical aliasing (the E0 view is physical+0x1000), not the host mapping.
- Workaround without a code change: `LEGO_NATIVE_MEMOPS=0` (`:21`).
- **Related risk:** the SDK runtime picks `host_address_offset=0x1000` when `allocation_granularity()>0x1000` (`sdk/src/.../xmemory.cpp:2091-2094`). On POSIX, granularity is the page size (`memory_posix.cpp:117`). A **16 KB-page device** would therefore disagree with the compile-time 0 in the generated code. Check `adb shell getconf PAGESIZE` and require 4096.

## 4. gpu_plugin / headless path

| Topic | Finding | file:line |
|---|---|---|
| Where `gpu_plugin` is defined | SDK cvar, default `""` (= no GPU emulation), kInitOnly. `gpu_backend` defaults to "any" | `sdk/src/ui/rex_app.cpp:61-64`, `:66-69` |
| Plugin load | If the cvar is non-empty, `LoadGpuPlugin` runs and failure is fatal | `sdk/src/ui/rex_app.cpp:428-445` |
| Who sets `xenos` | **Not GAME code.** `OnPreSetup` is overridden only under NATIVE_GPU (`legodimensions_app.h:108-116`). The value comes from the runtime toml next to the exe: `harness\legodimensions.toml` has `gpu_plugin='xenos'`, `gpu_backend='d3d12'` | toml |
| Staging | GAME CMake does **not** stage rexgpu-xenos (no GPU_PLUGINS, `CMakeLists.txt:197`). It is staged by hand or by the harness | |
| `legodimensions_config.toml` | A codegen-overrides file ([functions], midasm hooks), not runtime config | |
| Plugin needed to boot? | **No.** With an empty gpu_plugin, `xboxkrnl_video.cpp:83` logs "no GPU emulation loaded (gpu_plugin not set); call ignored". The guest boots headless-GPU | `sdk/.../xboxkrnl_video.cpp:83` |
| Window requirement | `Window::Create` is **unconditional**, and failure makes setup return false. Headless adb needs either an SDK change (a stub window) or SDL's dummy/offscreen video driver (`SDL_VIDEODRIVER=dummy`, untested) | `sdk/src/ui/rex_app.cpp:455-460` |
| ImGui / UI | With no graphics provider, `OnCreateImmediateDrawer` returns null, so overlays (ui_theme `OnConfigureStyle`/`Fonts`, mod_menu, cheats, main_menu dialogs) are skipped | `sdk/src/ui/rex_app.cpp:493-516` |
| GAME main | `REX_DEFINE_APP(legodimensions, LegodimensionsApp::Create)`; app name "legodimensions" | `main.cpp:33`, `legodimensions_app.h:61` |
| OnPostSetup | Cheats, skip_cutscenes, discord (Windows pipe only), updates check (Windows only), toypad | `legodimensions_app.h:71-103` |
| OnPostInitLogging | Reads cvar `present_effect`. Confirm this cvar is linked in without a plugin | `legodimensions_app.h:440-458` |

**Smallest headless path:** default build (NATIVE_GPU=OFF), empty `gpu_plugin`, `updates_check=false`, `discord_rpc=false`, `toypad_emulation=true`, plus a headless window solution (SDK patch or SDL dummy driver).

## 5. Runtime paths

| Item | Behaviour | file:line |
|---|---|---|
| Config | `<exe_dir>/legodimensions.toml`, loaded before the path cvars. CLI `--flag=value` overrides the toml | `sdk/src/ui/rex_app.cpp:210-225` |
| `game_data_root` | Required; FATAL if empty or missing | `rex_app.cpp:322-334` |
| `user_data_root` | Default `GetUserFolder()/legodimensions` | `rex_app.cpp:239` |
| `update_data_root` | Opt-in (TU23) | `rex_app.cpp:243-247` |
| `cache_root` / `metadata_root` | Default under user | `rex_app.cpp:~240-250` |
| Logs | `log_file`; if empty, logs go to `<exe_dir>/logs` | `rex_app.cpp:288-291` |
| XEX | `game:\default.xex` → `<game_data_root>/default.xex`, checked with `is_regular_file`. **The PC file is `Default.xex`**, so on case-sensitive `/data/local/tmp` you must rename or symlink it. `/sdcard` (FUSE) is case-insensitive | `rex_app.cpp:381-403` |
| GAME path hook | `OnConfigurePaths` → `updates::RelocateMovedInstall` and `mods::ResolveUpdateRoot` | `legodimensions_app.h:222-228` |

**PC content** (`<workspace>\harness\legodimensions.toml`, also copied into the selftest-run tomls):
- `game_data_root = ...\lego-dimensions-recomp\game\disc` (about 7.0 GB: Default.xex/.xexp, GAME*.DAT/HDR, INSTALL0_*, NxeArt, \_\_DISC\_\_)
- `update_data_root = ...\lego-dimensions-recomp\game\tu23` (Default.xexp, PATCH*.DAT/HDR, DLC8)
- `user_data_root = ...\lego-dimensions-recomp\game\user`
- `hid_mappings_file = ...\DimensionsRecomp\rexlego\res\gamecontrollerdb.txt`
- Other keys: `updates_check=false`, `toypad_emulation=true`, `invalid_function_nonfatal=true`, `license_mask=4294967295`, `gpu_plugin='xenos'`, `gpu_backend='d3d12'`

**Launch sketch:**
```
cd /data/local/tmp/lego && SDL_VIDEODRIVER=dummy LEGO_NATIVE_LOCK_ELIDE=0 LEGO_NATIVE_MEMOPS=0 \
  ./legodimensions --game_data_root=/sdcard/lego/disc --update_data_root=/sdcard/lego/tu23 \
  --user_data_root=/data/local/tmp/lego/user --log_file=/data/local/tmp/lego/lego.log \
  --gpu_plugin= --updates_check=false --discord_rpc=false --invalid_function_nonfatal=true
```

## 6. Native-hook env toggles for the first arm64 bring-up

| Env var | Read at | Default | Concern | Bring-up |
|---|---|---|---|---|
| `LEGO_NATIVE_LOCK_ELIDE` | `src/native_lock_elide.cpp:40-46` | ON unless "0" | lwarx becomes a plain load (`:94`), stwcx a `__sync_bool_compare_and_swap`, mfmsr is faked (`:49`). Safety was argued under **x86 TSO** | **=0** |
| `LEGO_NATIVE_MEMOPS` | `src/native_memops.cpp:21` | ON | +0x1000 bug (§3) | **=0** until fixed |
| `LEGO_NATIVE_MEMOPS_VALIDATE` | `native_memops.cpp:23` | off | Runs both forms and compares them | Optional |
| `LEGO_NATIVE_ATOMICS` | `src/native_atomics.cpp:17-26` | ON | seq_cst `atomic_ref` CAS (`:35-72`), portable | Keep (0 for A/B) |
| `LEGO_NATIVE_SAVEREST` (+`_VALIDATE`) | `src/native_saverest.cpp:31,33` | ON | Plain host pointers for frames ≤0xE0000000 (`:57`), offset-free | Keep (0 if in doubt) |
| `LEGO_NATIVE_LIGHT_MARKERS` | `src/native_markers.cpp:17` | – | Volatile bswap loads | 0 for bring-up |
| `LEGO_NATIVE_CONSTANT_PUBLISHER` (+`_FILE`) | `src/native_constants.cpp:21,34` | – | – | Leave default |
| `LEGO_NATIVE_PRESENT`, `LEGO_NATIVE_720P` | `src/settings_registry.cpp:136,151,155` | – | Native-GPU related | Unset |
| `LEGO_NATIVE_INPUT_AUDIT` | `legodimensions_app.h:342` | – | Diagnostics | Unset |
| `LEGO_GPU_WAIT_*`, `LEGO_SAMPLE_PROFILE` | gpu_wait_backoff / sample_profiler | – | Windows-only TUs | n/a |

**GAME cvars to set for bring-up:**

| Cvar | Defined at | Set to |
|---|---|---|
| `discord_rpc` | `discord_presence.cpp:48` | false |
| `updates_check` | `updates.cpp:27` | false |
| `skip_cutscenes` | `skip_cutscenes.cpp:27` (default true) | keep |
| `toypad_app_autostart` | `toypad_app.cpp:25` | false |
| `native_scene_diagnostics` | `native_skin_diagnostics.cpp:14` (default true) | false, to reduce noise |

## Open risks / to-do

1. **Headless window:** `Window::Create` is mandatory (`rex_app.cpp:455-460`). Needs an SDL dummy driver or an SDK stub.
2. **Page size:** a 16 KB device flips the runtime `host_address_offset` to 0x1000, but the generated code compiles in 0. Require 4 KB pages.
3. **XEX file name:** `Default.xex` vs the `default.xex` lookup on a case-sensitive filesystem.
4. **No `-O3` on aarch64** (`CMakeLists.txt:862-879`), so a debug-speed recomp unless patched.
5. **Codegen:** `REXGLUE_HOST_CODEGEN_EXECUTABLE` must point at the host x64 rexglue, or the cross build tries to run an arm64 binary.
6. **SDK:** choose `REXSDK_DIR` (in-tree `add_subdirectory`, simplest for cross) over an installed prefix, which would need a separate arm64 install of the SDK.
7. **GAME code fixes:** `updates.cpp:198` (`_wcsnicmp`) and `native_memops.cpp:31` (offset) are the only GAME source fixes found.
8. **Cross-check against ANDROID-FEASIBILITY.md:** the b7 (Windows-isms) and §8 memops claims still hold. The memops bug was re-confirmed present, and the GAME Windows-isms were narrowed down to a single unguarded call.
