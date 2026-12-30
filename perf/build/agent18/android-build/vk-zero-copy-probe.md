# Adreno 619 Vulkan memory / zero-copy probe (M18, 2026-11-27)

Device: OnePlus Nord N30 (`7c2c1cc8`), Android 14, Adreno 619, Vulkan 1.1.128. Probe: `tools/phone/vkmemprobe.cpp`. It is a standalone NDK binary (no surface), run from `/data/local/tmp/lego/test` through `tools/phone/run_vkmemprobe.sh` and `run_vkmode.sh <mode>`. Raw output is in `out/phone-vkmemprobe.txt`; `L` numbers below are line numbers in that file. MemAvailable never dropped below 3.35 GB. No process was left over after any run.

## Verdict

- **Zero-copy is technically possible.** An OPAQUE_FD export from Vulkan is a dma-buf. All 512 MiB of it can be MAP_FIXED into a reservation, with aliases, views at 4 KiB granularity and mprotect write-watch, and the GPU stays coherent.
- **It is not worth it for guest RAM.** Every GPU-shareable mapping is CPU-uncached:
  - Random-load latency on a cache-resident 256 KiB working set: **133 ns vs 7 ns** for memfd (19×).
  - Streaming read bandwidth: **2.2 GB/s vs 14 GB/s** (L737–744, L761–768).
  - Backing guest physical memory with it would slow every guest CPU access to that memory.
- **Recommendation:** keep the memfd guest backing. Budget the shared-memory buffer as a full, eagerly committed **~513–522 MiB**. The SDK's sparse path can't be used here because the device reports `sparseResidencyBuffer=0` (L758).

## 1. Heaps, types, limits

| Item | Value | Ref |
|---|---|---|
| maxStorageBufferRange | 536870912 (**512 MiB exactly**) | L8 |
| maxMemoryAllocationSize | 1 GiB | L9 |
| Heap 0 | 7386 MiB DEVICE_LOCAL | L12 |
| Heap 1 | 256 MiB (protected) | L13 |
| Type 0, type 3 | DEVICE_LOCAL | L14, L17 |
| Type 1 | DL\|HV\|CACHED (non-coherent) | L15 |
| Type 2 | DL\|HV\|COHERENT\|CACHED | L16 |
| Type 4 | DL\|HV\|COHERENT | L18 |
| UMA (DL\|HV\|HC type) | YES | L20 |
| Plain storage buffer memoryTypeBits | 0x5 (types 0, 2) | L31 |
| sparseBinding / sparseResidencyBuffer | 0 / 0 | L758 |

## 2. Commit behaviour (512 MiB)

- **KGSL commits eagerly at `vkAllocateMemory`.** MemAvailable drops by 522 MiB (type 0) or 513 MiB (type 2) right after the alloc (L34, L40). Bind, map, a 128 MiB CPU touch and a 128 MiB GPU fill add nothing more (L35–44).
- **GPU memory doesn't show up in Rss/PSS.** `dumpsys meminfo` "Gfx dev" counts only pages the CPU has touched through a mapping (L43). Use MemAvailable or the KGSL counters for budgeting, not PSS.
- **A single allocation over 512 MiB works.** 1 GiB in type 2 allocates and binds, at a cost of −1132 MiB (L49–51). A storage descriptor still can't exceed 512 MiB (L8).
- **When memory is freed:**
  - Native allocations free immediately (L37, L46).
  - Exported and AHB memory frees lazily: still −526 MiB right after free, recovered within 3 s (L693–694).

## 3. Zero-copy paths

| Path | Result | Ref |
|---|---|---|
| `VK_EXT_external_memory_host` (import malloc/memfd pointer) | **Not supported**; `VK_EXT_external_memory_dma_buf` is not supported either | L24, L55 |
| AHB BLOB ≤ 255 MiB | Storage-buffer import ok (memoryTypeBits 0x18 → types 3/4), `AHardwareBuffer_lock` ok, GPU↔CPU coherent, dma-buf fd mmap alias and offset view ok | L298–307, L644–654 |
| AHB BLOB 256 / 384 / 511 MiB | `AHardwareBuffer_allocate` fails (error 3) | L336–337 and following |
| AHB BLOB ≥ 512 MiB | **SIGABRT** in QTI gralloc mapper (`QtiMapper::ValidDescriptor`), rc=134; `AHardwareBuffer_isSupported` aborts the same way | L58–59, L423–424 |
| 4 × 128 MiB AHB chunks MAP_FIXED back to back | All 4 import, each chunk coherent, cross-chunk contiguous CPU write ok | L659–667 |
| **OPAQUE_FD export** (DEDICATED_ONLY, needs `VkMemoryDedicatedAllocateInfo`) | fd is a `/dmabuf`; full 512 MiB MAP_FIXED ok; aliases, offset views and 4 KiB views ok; mprotect write-watch ok; coherent | L27, L681–694 |
| Exportable buffer memory types | memoryTypeBits 0x19; only host-visible choice is **type 4 (uncached, coherent)** | L709 |

## 4. CPU cost of each backing (the deciding factor)

| Backing | Write | Read | Latency, 256 KiB ws | Latency, 32 MiB ws | Ref |
|---|---|---|---|---|---|
| memfd MAP_SHARED (current guest backing) | 14.2 GB/s | 14.1 GB/s | 7.1 ns | 132 ns | L736, L761–762 |
| anonymous mmap | 12.9 | 12.7 | – | – | L735 |
| vkMap type 1 (CACHED, non-coherent) | 14.0 | 14.1 | 5.6 ns | 127 ns | L739, L763–764 |
| vkMap type 2 (COHERENT\|CACHED) | 10.4 | **2.24** | **133 ns** | 146 ns | L737, L765–766 |
| vkMap type 4 / exported dma-buf | 10.3 | **2.23** | **133 ns** | 146 ns | L738, L740, L767–768 |
| AHB, any usage (lock ptr or dma-buf mmap) | 10.4 | **2.24** | – | – | L741–744 |

**What this means:**
- Type 2 is advertised as CACHED, but the CPU sees it uncached; its latency doesn't change with working-set size.
- Type 1 is the only fast host-visible type. It is **not exportable** (not in 0x19), and it is non-coherent, so it needs vkFlush/InvalidateMappedMemoryRanges.
- So no shareable mapping is CPU-cached on this driver.

## 5. Options for the 512 MiB shared-memory buffer

| Option | Phone RAM | Guest CPU cost | SDK change | Verdict |
|---|---|---|---|---|
| **A. As-is:** memfd guest RAM, plus a full non-sparse device-local buffer (type 0) with upload copies | +~513–522 MiB, eager | none | none: the SDK falls back automatically, because `sparseResidencyBuffer=0` fails the check at `rexglue-sdk/src/graphics/vulkan/shared_memory.cpp:64-65` and drops to the full buffer at `:101-157` | **Recommended for bring-up and likely final** |
| B. Guest physical memory backed by the OPAQUE_FD dma-buf (type 4), with views MAP_FIXED from that fd | saves ~512 MiB | all guest reads uncached: 19× latency, 6× bandwidth | `rexglue-sdk/src/system/xmemory.cpp:207-225`: views are mapped from one shm fd, with physical memory at file offset 0x100000000 (`:225`, `:357`). The views would have to come from the dma-buf fd at offset `target-0x100000000`. `src/core/memory_posix.cpp:500-519` (MapFileView MAP_FIXED) works as-is with any fd. Also needs `VulkanSharedMemory` to import the memory instead of allocating it. | Rejected: CPU-bound game |
| C. 4 × ≤255 MiB AHB chunks as guest physical memory | saves ~512 MiB | same uncached penalty as B | B, plus 4 buffers or descriptors in the shaders | Rejected |
| D. Host-pointer import of memfd | – | – | – | Impossible (no extension) |
| E. Smaller or partial shared buffer (residency without sparse, e.g. only GPU-used ranges) | could save a few hundred MiB | none | Large: shaders address one 512 MiB storage buffer | Only if A doesn't fit |

**Budget note for M17's estimate:**
- Guest memfd memory commits lazily, on touch.
- The GPU shared buffer commits eagerly: the full ~0.5 GiB at device creation.
- The PC proxy is only valid if its build also ran without sparse. If it used sparse residency there, the phone will need up to about +512 MiB minus the resident pages.
- Of the ~4.4 GB MemAvailable on the phone at rest, about 3.9 GB remains after the shared buffer.

## Reproduce

```
clang++ --target=aarch64-linux-android34 -O2 -std=c++17 -static-libstdc++ -o out/phone/vkmemprobe tools/phone/vkmemprobe.cpp -lvulkan -landroid -ldl
adb push out/phone/vkmemprobe tools/phone/run_vkmode.sh /data/local/tmp/lego/test/ ; adb shell chmod 755 /data/local/tmp/lego/test/vkmemprobe
adb shell /data/local/tmp/lego/test/run_vkmode.sh {export|bw|lat|chunks 4 128|ahb <MiB> <variant> 0}
```
