# Vulkan dark in-level lighting: static analysis (M18)

Read-only analysis of `rexglue-sdk` (copy at `build\agent18\android-build\src\DimensionsRecomp\rexglue-sdk`; the 3 relevant files are byte-identical to `DimensionsRecomp\rexglue-sdk`). No builds were run. Paths below are relative to `rexglue-sdk\`.

## Symptom (from M17 runs)
- Vulkan: `runs\20261127-070038-default-v3\shots\shot-15-900s.png`. The geometry is drawn but almost black. Only emissive surfaces, additive effects (stars, flares, red laser grid) and the HUD look right.
- D3D12, same exe, same toml except `gpu_backend`: `runs\20261127-080419-xd3d12-v3\shots\shot-15-900s.png`, fully lit.
- `runs\20261127-073211-android-b-v3\shots\shot-15-901s.png` is just as dark with `gamma_render_target_as_unorm16=false`, so that cvar is **ruled out**.
- The pattern fits an engine that renders a light buffer, resolves it to a texture, then samples it in the material pass: if that light texture is wrong or black, everything goes black except unlit and emissive materials. Title screens and cutscenes (Bink video, simple passes) don't depend on it.

## Ranked hypotheses

### H1 (high): Vulkan ignores `readback_resolve_max_kb`, so full-screen resolves are overwritten with stale CPU data
Both runs use `readback_resolve='fast'` plus `readback_resolve_max_kb=256`. The max_kb cap is only implemented on D3D12.

**D3D12 path**
- `src/graphics/d3d12/command_processor.cpp:63`: `REXCVAR_DEFINE_UINT32(readback_resolve_max_kb, 0, "GPU/D3D12", ...)`. It is defined only in the D3D12 TU (the comment at :58-62 says it was ported from the xenia fork for this title).
- `d3d12/command_processor.cpp:3772-3775`: resolves larger than 256 KB return before any readback. Only small surfaces (e.g. luminance) are copied back.

**Vulkan path**
- `src/graphics/vulkan/command_processor.cpp:4403-4690` (`IssueCopy_ReadbackResolvePath`) has **no size cap**, so every resolve, full-screen ones included, goes through the readback.
- In `fast` mode, `:4652-4656` sets `read_index = 1 - write_index`. The data used is from the *previous* resolve with the same `(address, length)` key (`:4476`). There is no fence wait; that slot may even belong to an earlier resolve in the same, not yet submitted, command buffer.
- `:4682-4684` then `memcpy`s that stale data over guest memory at `written_address`.

**Why that blacks out lighting**
1. `render_target_cache_->Resolve` → `SharedMemory::RangeWrittenByGpu` (`src/graphics/shared_memory.cpp:315-338`) marks the pages valid and GPU-written. It then arms CPU write watches through `MakeRangeValid` → `EnablePhysicalMemoryAccessCallbacks(..., true, false)` (`:386-390`).
2. The host `memcpy` at vulkan `:4684` faults on those watched pages. `SharedMemory::MemoryInvalidationCallback` (`:563-641`) clears the valid and gpu_written bits and fires the texture watches (`:620-638`).
3. The next texture fetch of the resolved surface re-uploads guest memory, which now holds the stale copy (an earlier pass or frame with the same key, or a zeroed new buffer). This overwrites the correct GPU resolve output.
4. Engines reuse the same scratch EDRAM→texture address and size for several passes per frame, so the light-buffer texture gets data from a different pass → dark lighting.

On D3D12 the same mechanism exists, but the 256 KB cap stops it for full-screen targets.

**Corollaries**
- In a Vulkan-only (Android) build, `d3d12/command_processor.cpp` isn't compiled, so `readback_resolve_max_kb` doesn't even exist as a cvar there. The toml key is ignored.
- Also a perf and RAM cost on the phone: each full-screen key keeps 2 readback buffers (2 × ~3.5 MiB at 720p), plus a CPU memcpy and a page fault storm per resolve.
- `ProvidePhysicalMemory` (d3d12 `:3980`) is **not** a factor. The only data provider is the D3D12 on-demand memexport path (`d3d12/command_processor.cpp:1163`); Vulkan never registers one.

### H2 (low-medium): host-RT path float or ownership-transfer issue (7e3 / RGBA16F light buffer)
- Both backends use host render targets on NVIDIA:
  - Vulkan: `render_target_path_vulkan=''` → `kHostRenderTargets` (`vulkan/render_target_cache.cpp:209-213`).
  - D3D12: `''` → RTV on non-Intel (`d3d12/render_target_cache.cpp:176-192`).
- Both map `k_2_10_10_10_FLOAT(_AS_16_16_16_16)` to RGBA16 float (`vulkan/render_target_cache.cpp:1734-1736`, same in D3D12), so there is no format mismatch.
- The ownership-transfer and resolve shaders are separate implementations, though: Vulkan `:3290-3360`, `:3496-3580`, `:3640-3650`, `:3758-3795`. A Vulkan-only bug there would also darken a lighting accumulation target.
- The log shows no format or transfer-support warnings.
- Test T3 isolates this cheaply on NVIDIA. Adreno 619 has no FSI, so a fix would still have to be in the host-RT path.

### H3 (low): SPIR-V translator differences in lighting shaders (exp/log, kill, alpha-to-coverage)
- Not ruled out statically. It would need per-shader diffing.
- If T1/T2 and T3 don't change anything, go here: dump the light-pass pixel shaders and compare the DXBC vs SPIR-V translation.

### H4 (low): memexport readback
- `vulkan/command_processor.cpp:4169-4256`. With `readback_memexport_fast=false` this is the synchronous full path: it awaits the GPU, then memcpys correct data. So it causes invalidation but not stale data.
- Cheap to rule out (T4).

### H5 (low): async pipeline placeholders
- `vulkan/pipeline_cache.cpp:66-72`: the placeholder PS is `discard`, used while a pipeline compiles (`:1141-1204`).
- A failed real pipeline would log `vkCreateGraphicsPipelines failed` (`:3516`), and the Vulkan game.log has none. The 1007 "VS only" pipeline lines are depth-only or no-PS pipelines, not placeholders.
- Cheap test: T5.

### Ruled out or unlikely
- `gamma_render_target_as_unorm16`: ruled out by the android-b run (still dark with `false`).
- `non_seamless_cube_map=true` (`vulkan/texture_cache.cpp:36`): only changes cube-edge filtering and can't zero the lighting. Toggle only if everything else fails.
- Depth: `depth_float24_round` / `depth_float24_convert_in_pixel_shader` (`flags.cpp:19-20`) are shared defaults. D24S8 is supported on the MX570, so there is no D24FS8 fallback difference.
- Cvar defaults that differ by backend:
  - `d3d12_readback_*` vs `vulkan_readback_*` (both are set true in the toml);
  - `readback_resolve_max_kb`, which exists **only** for D3D12 (that is H1);
  - `readback_memexport_batched/on_demand` and `readback_resolve_log_sizes` (D3D12-only; all false/unused here).

## Cvar-only tests for M17 (Vulkan exe, same route point and shot-15)
Note: setting `readback_resolve='none'` **alone does not disable it**. `GetReadbackResolveMode` (`command_processor.cpp:221-231`) treats 'none' as "not overriding" because 'none' equals the default (`cvar.cpp:517-525` compares against the default value). It then falls back to `vulkan_readback_resolve=true` → fast. Set both.

| Test | toml change vs toml-default.toml | Expected if H1 is right |
|---|---|---|
| **T1** | `readback_resolve = 'none'` and `vulkan_readback_resolve = false` | Vulkan **lit** |
| **T1b** (cross-check on D3D12) | `gpu_backend = 'd3d12'`, `readback_resolve_max_kb = 0` | D3D12 goes **dark** like Vulkan |
| T2 | `readback_resolve = 'full'` (sync, slow) | lit, which shows the problem is stale data rather than readback as such. If T1 is lit but T2 is still dark, the readback copy itself is wrong (offset or region); the patch still avoids it for full-screen resolves |
| T3 | `render_target_path_vulkan = 'fsi'` (MX570 has FSI) | lit only if H2 is right instead |
| T4 | `vulkan_readback_memexport = false` | no change (H4 low) |
| T5 | `async_shader_compilation = false` | no change (H5 low) |

T1 and T1b are the decisive pair. T1 also previews Android performance without full-screen readbacks; check the HUD and auto-exposure. D3D12 at 256 KB still reads small targets, so T1 differs slightly from D3D12 parity; the patch gives exact parity.

## Candidate patch (not built)
`build\agent18\vk-readback-max-kb.patch`: unified diff, `-p1` from `rexglue-sdk\`. `git apply --check` passes against the current files.
- `include/rex/graphics/flags.h`: `REXCVAR_DECLARE(uint32_t, readback_resolve_max_kb);`
- `src/graphics/command_processor.cpp`: the definition moves here (category "GPU"), so it exists for every backend, including Android.
- `src/graphics/d3d12/command_processor.cpp`: the old definition is removed. Its use at :3772 is unchanged and now goes through the flags.h declaration.
- `src/graphics/vulkan/command_processor.cpp`: in `IssueCopy_ReadbackResolvePath`, the same `> max_kb*1024 → return true` check is added after the `!written_length` early-out (mirrors d3d12 :3772-3775).

With the existing toml (`readback_resolve_max_kb = 256`) this gives Vulkan the same readback behaviour as D3D12. For the Android copy it should become patch 18 once ninja is approved.
