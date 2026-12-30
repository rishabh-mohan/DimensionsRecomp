Memory-cut patches for the rexglue SDK xenos Vulkan backend (E17.4 / M17).
Each patch is a unified diff against build\agent17\sdk-src (paths relative to the SDK root, a/ b/ prefixes).
Apply in order from the SDK root:  git apply 01-*.patch 02-*.patch 03-*.patch 04-*.patch 05-*.patch
(04 and 05 both touch command_processor.{h,cpp}; 05 is diffed on top of 04.)
The patched tree is build\agent17\sdk-src-opt (verified: applying 01-05 to sdk-src reproduces it, modulo CRLF).

01-index-pool-size.patch      C1: primitive_processor.h kMinRequiredConvertedIndexBufferSize had "* 3 * +SIMD_SIZE" (16x, ~12 MiB);
                              the SIMD term is additive padding (upstream Xenia: "* 3 + SIMD_SIZE"). Vulkan index pool page 12 MiB -> 2 MiB.
02-vma-block-size-cvar.patch  C7: VMA preferredLargeHeapBlockSize = cvar vulkan_vma_large_heap_block_size_mb [UI/Vulkan] (default 32; 0 = VMA 256 MiB).
                              Cuts the texture-cache VMA block slack that the texture cache limit does not count.
03-upload-pool-trim.patch     C4: cvar upload_buffer_pool_trim_age [GPU] (default 300; 0 = old behaviour). Reclaimed pages are reused LIFO and
                              spare pages idle for that many submissions (frames for the index pool) are freed.
04-readback-align-evict.patch C5: cvar vulkan_readback_buffer_align_kb [GPU/Vulkan] (default 1024; 0 = old 16 MiB) for >= 4 MiB readback buffers,
                              cvar vulkan_readback_eviction_frames [GPU/Vulkan] (default 60 = old; clamped >= 8).
05-memory-stats-log.patch     Diagnostics only: cvar vulkan_log_memory_stats [UI/Vulkan] (default false, init-only) wraps vkAllocateMemory/vkFreeMemory
                              with a per-tag/per-heap tracker; cvar vulkan_log_memory_stats_interval [GPU/Vulkan] (default 600 presents).
                              Logs "[memstats]" lines: tracker totals/heaps/tags, texture cache count+bytes, VMA blocks vs allocations,
                              readback/scratch, VK_EXT_memory_budget usage/budget (or "unavailable"). Also logs at shutdown.
