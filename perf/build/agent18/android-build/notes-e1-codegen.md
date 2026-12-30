# E18.1 — Generated-code portability & memory ordering for Android arm64

Paths: SDK = `DimensionsRecomp/rexglue-sdk`, GAME = `DimensionsRecomp/rexlego`, GEN = `GAME/generated/default` (junction → baseline).
Method: read-only regex scans of all 886 GEN files (no rg; PowerShell/.NET). Confirms and refines `perf/notes/ANDROID-FEASIBILITY.md` §2 a4 (250-278) / a5 (280-321).

## 1. Portability of generated code

### 1a. x86/MSVC-isms in GEN/** (all .cpp + .h)
| Pattern | Hits |
|---|---|
| raw `_mm_` / `__m128` / `__m256` / `__m64` (non-`simde_`) | 0 |
| `<immintrin.h> <xmmintrin.h> <emmintrin.h> <intrin.h> <x86intrin.h>` | 0 |
| `__rdtsc`, `__cpuid`, `asm(`/`__asm`, `_BitScan*`, `__debugbreak` | 0 |
| `__declspec`, `_byteswap_*`, `__forceinline`, `_Interlocked*`, `__builtin_ia32_*` | 0 |
| `_MSC_VER`, `_M_X64`, `__x86_64__`, `__AVX2__`, `__SSE4_1__`, `_WIN32` | 0 (only `REX_PLATFORM_WIN32` at `legodimensions_pch.h:119`) |
| `long` keyword | 0 (fixed-width types only) |

All 8 preprocessor conditionals in GEN live in `legodimensions_pch.h`; the only arch-relevant one is `:119` (`REX_PLATFORM_WIN32 || (MAC && ARM64)` → `REX_PHYS_HOST_OFFSET`).
Builtins used are clang/GCC-portable: `__builtin_bswap16/32/64`, `__builtin_rotateleft64`, `__builtin_assume` (pch ~:101), GNU statement-expressions in `REX_MM_LOAD_*` (pch:197-231), `__sync_bool_compare_and_swap` (stwcx sites), `__attribute__((alias, weak))` for `DEFINE_REX_FUNC` on non-Apple (pch ~:74-78, fine on ELF). `REX_UNIMPLEMENTED` throws (pch:290-291) → keep exceptions on (NDK default).

### 1b. Include chain
- `legodimensions_recomp.N.cpp:1` → `#include "legodimensions_funcs.N.h"` → `funcs.N.h:3` → `legodimensions_pch.h`. `legodimensions_init.h:7-8` → pch + funcs.h.
- pch:24-38 → `rex/ppc.h`, `image_info.h`, `logging.h`, `chrono/clock.h`, `perf/counter.h`, `thread/mutex.h`, `system/mmio_handler.h`, `<atomic> <cassert> <csetjmp> <cstdlib> <stdexcept> <string_view> <unordered_map>`; tracy only under profiling (pch:86).
- `SDK/include/rex/ppc.h` → hook.h, types.h, ppc/context.h, function.h, intrinsics.h, stack.h.

### 1c. SDK headers — arch guards
| Header:line | Content | aarch64 status |
|---|---|---|
| `include/rex/platform.h:35-37` | `__ANDROID__` → `REX_PLATFORM_ANDROID` + `LINUX` | OK |
| `platform.h:77-80` | `REX_ARCH_ARM64` | OK |
| `platform.h:87-91` | `<intrin.h>` only WIN32, `<x86intrin.h>` only AMD64 | guarded |
| `platform.h:113-118` | debugtrap polyfill, GNUC, arch-guarded | OK |
| `ppc/context.h:24-26` | SIMDe avx / sse / sse4.1 | portable (SIMDe→NEON) |
| `ppc/intrinsics.h:20-23` | SIMDe avx/avx2/sse/sse4.1 | portable |
| `ppc/intrinsics.h:25-27` | `#if __aarch64__ \|\| _M_ARM64` `<arm_neon.h>` | aarch64 branch present (include only) |
| `ppc/intrinsics.h:256-316` | `#if SIMDE_X86_AVX2_NATIVE` native AVX2 (257-280) `#else` SSE4.1 pshufb/mullo emulation (281-316) | aarch64 takes the `#else` (SSE4.1-via-SIMDe) path: correct, possibly slower than SIMDe's NEON avx2 sllv. Not broken. |
| `ppc/function.h:418` | `asm volatile("" ::: "memory")` | compiler barrier, fine on clang aarch64 |
| `templates/codegen/pch_h.inja:127-145` (MM ~155-239) | template of the pch macros | same as pch |

No `__AVX2__`/`__SSE4_1__` gating in GEN; SIMDe picks NEON automatically. `simde_mm_pause` → `isb` on ARM (`thirdparty/simde/simde/x86/sse2.h` ~4770-4784); only emitted for db16cyc if config `db16cycPause` (`src/codegen/builders/system.cpp:51-59`).
No `SIMDE_FAST_*` defines found → exact x86 NaN/convert semantics are emulated (slower but correct). Keep it that way: `intrinsics.h:181-187` (vctsxs) relies on x86 cvttps INT_MIN sentinel — do not define `SIMDE_FAST_CONVERSION_RANGE`.

**Expected compile blockers in GEN for `aarch64-linux-android34`: none found.**

### 1d. Build flags worth changing
- `SDK/cmake/rexglue_helpers.cmake:48-55` sets `-march=armv8-a` for UNIX aarch64 (Android included) → no LSE; the stwcx CAS becomes an LL/SC loop. Target SoCs are ≥ v8.2 → use `-march=armv8.2-a+rcpc` (LSE CASAL, LDAPR).
- GAME's `-O3` for recomp TUs is x86-only (feasibility note: GAME CMakeLists 849-851) → extend to Android.
- .so/-fPIC: ~all `sub_XXXXXXXX` are default-visibility weak → calls via PLT/interposable. Use `-fvisibility=hidden` or `-Wl,-Bsymbolic-functions` + `-fno-semantic-interposition`. lld adds range thunks if .text > 128 MB (fine).

## 2. UNIMPLEMENTED / isync
- `REX_UNIMPLEMENTED` / `UNIMPLEMENTED:` in GEN: **0** sites (only the `#define` at pch:290).
- isync: **0** sites in GEN (no `// isync` comment either). Dispatch has no isync entry (`src/codegen/instruction_dispatch.cpp:319-320` only SYNC/LWSYNC; decoder `opcode.cpp:145`; unimplemented fallback `instruction_dispatch.cpp:657-661`). → non-issue for this title.

## 3. Memory ordering

### 3a. Builders (SDK `src/codegen/builders`)
| Insn | Builder | Emits |
|---|---|---|
| sync | `system.cpp:33-37` | nothing ("x86 has strong ordering") |
| lwsync | `system.cpp:39-43` | nothing |
| eieio | `system.cpp:45-49` | nothing (`context.cpp:25-27,152,158` uses it only for MMIO detection) |
| mfmsr / mtmsrd | `system.cpp:257` / `:325` | `std::atomic_thread_fence(seq_cst)` (+ global mutex) — only real fences |
| lwarx/ldarx | `memory.cpp:209-216` → `helpers.h:286-296` | plain load `ctx.reserved.u32 = *(uint32_t*)REX_RAW_ADDR(ea);` + bswap (inline text) |
| stwcx./stdcx. | `memory.cpp:412-419` → `helpers.h:308-325` | inline `ctx.cr0.eq = __sync_bool_compare_and_swap((uint32_t*)REX_RAW_ADDR(ea), ctx.reserved.s32, __builtin_bswap32(rS));` |

### 3b. What GEN actually contains
| Insn | Sites in GEN | Sample | Text |
|---|---|---|---|
| sync | 14 | `legodimensions_recomp.106.cpp:35713` | `\t// sync` then `return;` — comment only |
| lwsync | 48 | `recomp.116.cpp:35988` | comment only |
| eieio | 15 | `recomp.140.cpp:36920` | comment around `REX_MM_STORE_U32` |
| isync | 0 | — | — |
| lwarx / ldarx | 217 / 25 | `recomp.1.cpp:5774` / `recomp.116.cpp:36005` | plain load |
| stwcx./stdcx. | 255 / 49 | `recomp.1.cpp:5780` / `recomp.116.cpp:36013` | `__sync_bool_compare_and_swap` (304 total, first `recomp.1.cpp:5784`) |
| mfmsr/mtmsrd fences | 788 | `recomp.1.cpp:5768` | `std::atomic_thread_fence(std::memory_order_seq_cst);` |
| dcbz | 4 | `recomp.394.cpp:34500` | `memset` 32 B |
| dcbt / dcbf / dcbtst | 2037 / 79 / 6 | — | no-op |

The 77 barrier sites are all of form `^\t// (sync|lwsync|eieio)` (regex scan; list in my scratch `barriers.txt`). Guest loads/stores: `REX_LOAD_U8..64` (volatile + bswap) / `REX_STORE_U8..64` pch:125-137; `REX_MM_*` pch:145-231. Site counts: REX_LOAD_U8/16/32/64 = 60049/32153/954121/93844, REX_STORE_U8/16/32/64 = 59277/30092/755342/90811 (~2.08 M scalar sites), REX_MM_* = 32. Vector guest accesses bypass the macros: `simde_mm_load_si128((simde__m128i*)REX_RAW_ADDR…)` 24906, `simde_mm_store_si128(…REX_RAW_ADDR…)` 13680 (e.g. `recomp.0.cpp:6936`, `:6781`); `memset(REX_RAW_ADDR…)` 91 (`recomp.102.cpp:37964`).

Net: on ARM, **no hardware barrier is emitted for any guest sync/lwsync/eieio**; ordering exists only at stwcx (full-barrier CAS) and mfmsr/mtmsrd. lwarx→load→… sequences followed by `lwsync` (acquire idiom) and `lwsync; stw` (release-unlock idiom) are therefore unordered on aarch64 → real race risk (lock-protected data read before lock acquired / written after unlock).

### 3c. GAME native atomics / lock elision
- `GAME/src/native_atomics.cpp`: env `LEGO_NATIVE_ATOMICS` (:17-26); `Add()` = `std::atomic_ref` CAS seq_cst (:35-48); hooks `sub_82A2A160/138/0E8` (:52-72). ARM-safe.
- `GAME/src/native_lock_elide.cpp` (generated by `tools/native-cpu/gen_lock_elide.py`, :1-2): env `LEGO_NATIVE_LOCK_ELIDE`, **default ON** (:40-46); `LockElidedMsr()` (:49) skips the global mutex but keeps seq_cst fences at mfmsr/mtmsrd (e.g. :87, :90, :107, :121) and `__sync_bool_compare_and_swap` (:104, :118); hooks at :322, :520, :807, :1064, :1610, :1840, :2326. No explicit TSO text, but it removes a mutex's acq/rel ordering — fences remain, so probably OK; still set `LEGO_NATIVE_LOCK_ELIDE=0` for first bring-up.

### 3d. Options without/with regeneration
| Opt | What | Regen? | Cost / risk | Verdict |
|---|---|---|---|---|
| (a) | Redefine `REX_LOAD_*`→`__atomic_load_n(ACQUIRE)` (ldar/ldapr), `REX_STORE_*`→`__atomic_store_n(RELEASE)` (stlr) in an isolated pch copy | No | Every guest access ordered; ldar/stlr only base-reg addressing (+add each); est. 1.2-2× slowdown on memory-heavy code. **ldar/stlr/ldapr fault on misaligned addresses** (except LSE2 within 16 B) while guest lwz/stw may be unaligned → needs alignment branch. Doesn't cover lwarx plain load, vector, memcpy/memset. | Not first choice; fallback for heisenbugs |
| (b) | Make stwcx CAS / lwarx seq_cst | — | stwcx is inline `__sync_bool_compare_and_swap` in GEN (not an SDK header helper) and is **already a full barrier** (ldaxr/stlxr loop or CASAL). lwarx plain load is fine because the CAS validates. | Nothing to do |
| (c) | Codegen: emit `std::atomic_thread_fence(seq_cst)` for sync/lwsync(/eieio) when target is arm64 (`system.cpp:33-49`), regenerate | Yes | Codegen ~130 s for 883-887 files/467 MB (`perf/notes/SESSION2.md:212`, `agent2-baseline.md:851`, `agent9-codegen.md:2382`); tool rebuild < 1 min; end-to-end ~4-6 min (`agent9-codegen.md:2027`); then full game rebuild (~21 min -j10 on x86, `agent3-run-harness.md:283`). | Proper fix |
| (d) | Text post-process of an isolated GEN copy: after each `\t// sync`, `\t// lwsync`, `\t// eieio` line insert `std::atomic_thread_fence(std::memory_order_seq_cst);` (77 sites) | No | Seconds; zero cost elsewhere (77 dmb ish). Semantically = faithful barrier translation; PPC code already carries needed barriers and ARMv8 (multi-copy atomic) is stronger than POWER. lwsync could be `acq_rel` (dmb ish anyway). | **Recommended for bring-up** |
| (e) | Pin all guest threads to one core (sched_setaffinity) | No | Trivially SC; slow | Triage only |

**Recommendation:** (d) on an isolated copy (or (c) gated on arm64 if regen is acceptable — cheap) + leave stwcx CAS as is + `-march=armv8.2-a+rcpc` + `LEGO_NATIVE_LOCK_ELIDE=0` initially; keep (a) as a heavier fallback, (e) for triage. Caveat: (d)/(c) are only correct if the guest code is properly barriered for POWER, which an Xbox 360 title must be (Xenon is weakly ordered).

## 4. Other arch assumptions
- `REX_PHYS_HOST_OFFSET` (pch:119-123; `pch_h.inja:127-130`) = 0 on Android. Runtime `src/.../xmemory.cpp:2087-2095` uses host offset 0x1000 for the 0xE0000000 physical heap iff `allocation_granularity() > 0x1000`; POSIX granularity = page size (`src/core/memory_posix.cpp:114-118`); views mapped with granularity mask (`xmemory.cpp:408-417`). → consistent on 4 KB-page devices; **mismatch on 16 KB-page Android (Android 15+ 16K mode)**: add a startup check (abort if `page_size() > 4096`) or make the offset Android-aware.
- Alignment: plain unaligned `ldr/str` are fine on Normal memory in Android userspace. Exclusive/atomic ops need alignment, but PPC lwarx/stwcx are aligned by ISA. Option (a) would introduce misalignment faults (see above).
- `__builtin_ia32_*`: 0 in GEN.
