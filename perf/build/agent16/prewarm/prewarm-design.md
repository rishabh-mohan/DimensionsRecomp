# Native PSO pre-warm: Phase 1 design (M16)

Status: DESIGN ONLY. No repo edits, no builds, no launches. Repo = `DimensionsRecomp` at its current tree; line numbers are from that tree.
Evidence files in this folder:
- `recipe_union_probe.py`: a read-only parser for native-pso-recipes.bin.
- `recipe_union_probe.txt`, `recipe_crossfp_probe.txt`: its outputs.

## Key data (measured, read-only)

| Source (fp) | recipes | shaders | note |
|---|---|---|---|
| E run 090944-gp6 cold (e5c874ca) | 1130 | 780 | 56 saves, 1141 pipelines stored over 14 min (the storm) |
| V3 141029-gp cold (e5c874ca) | 1125 | 777 | 54 saves, 1136 stored |
| AB6 1322-n6U-r1 (e5c874ca) | 285 | 263 | short AB route; a strict subset |
| **UNION e5c874ca** | **1132** | **780** | ~9.8 MB file |
| 082653-gp5d (a349d529, native5pack) | 1129 | 775 | **1127 of its names are in the e5c874ca set** |
| 070559-gp (39129c4c, native4bp) | 1058 | 712 | **all 1058 of its names are in the e5c874ca set** |

- The parser reads every file exactly to EOF, which confirms the on-disk format:
  - header: u64 magic, char fp[17], u32 shaders, u32 recipes = 33 B;
  - shader records: u32 size + bytes;
  - recipe records: name wchar[32], RecipeState 492 B, u32 ids[5], u32 n, then n × 88 B.
- The AB6 recipe set (285) is NOT the fullest set. The gameplay-zone route records about 4× more.
- The machine has an i7-1255U (2P+8E, 12 logical cores) and an MX570.
- Cold PSO cost: agent6 measured ~51 ms per CreateGraphicsPipelineState, single thread (d3d12_library_probe.md), and the NVIDIA DXCache cold→warm halves it (116→58 ms). So 1132 recipes ≈ 55-65 CPU-s with a cold DXCache. **Unmeasured for this bin**: (f) measures it.

## (a) Keying and invalidation

- **The pipeline name is a content hash.** It is XXH3-128 over:
  - kVersion=2;
  - the VS/PS/GS/HS/DS bytecode;
  - blend, sample mask, rasterizer and depth-stencil state, IB strip cut, topology, RT count and formats, DSV format, sample desc, node mask, flags;
  - the input layout.
  
  The root signature is not part of it (pipeline_library.cpp L52-96). Aux pipelines are prefixed "aux-" and also hash the root blob.
- **The recipe file is gated by the fp.** `PipelineRecipes::Read` (pipeline_recipes.h L247-291) rejects the whole file if the magic, the fp, the counts or the size are wrong. It also rehashes every record and rejects the whole file if any record's name does not match its content.
- **What the fp is.** `kNativeGpuBuildFingerprint` is the first 16 hex chars of a SHA256 over the SHA256 of every file in `LEGO_NATIVE_GPU_FINGERPRINT_INPUTS` (rexlego/CMakeLists.txt ~L604-798). The inputs are:
  - the rexlego CMakeLists and config toml;
  - the generated recomp .cpp files;
  - all `src/gpu_native/*.h` and most gpu_native .cpp files;
  - plume_d3d12 and its patches;
  - settings/frontend sources;
  - every shader cache and bank (AOT shader cache, microcode index, linked/runtime caches, prelinked, temporal, float-blend and instanced banks).
- **Consequence:** any renderer edit or AOT pack change yields a new fp, and a shipped seed is then silently dropped with "ignoring invalid or incompatible pipeline recipes". native5pack→native6pack did exactly this (a349d529→e5c874ca).
- **But the content barely changes.** 1127/1129 of the native5pack names and 1058/1058 of the native4bp names are still valid under native6pack. The fp gate orphans more than 99 % good recipes. A stale recipe can only ever build a PSO nobody asks for (its name is its content). Describe() always uses the *current* root signature, so a stale one cannot cause wrong rendering, only a wasted compile or a logged failed=1.
- **The driver blob** `cache\native-pso.bin` (ID3D12PipelineLibrary) is specific to the driver and adapter, and is rebuilt when stale (L162-175). Never ship it.

## (b) Mechanism

**Most of this exists already** (pipeline_library.cpp):
- `seed_path_` = `<exe dir>\native-pso-seed.bin`, plus `<exe dir>\native-pso-seed\*.bin` (L152, L483-500).
- `Prepare()` reads the user recipes and then each seed. For each recipe it tries `LoadGraphicsPipeline` from the driver library, then falls back to `CreateGraphicsPipelineState` + `StorePipeline`.
- The first 512 pipelines stay resident (`warmed_`).
- Seed names are dropped from local recording, so the user recipe file holds only novel pipelines.
- Nothing ships a seed today. `package_native.py` has no seed entry.

**The gap:** `Prepare()` runs synchronously inside `HostDevice::Create` (device.cpp L870-871), before the window and guest run. With a 1132-recipe seed and a cold library, that is roughly 60 s of black screen at the default of 1 thread, or about 20 s at 3 threads. **Dropping a seed in today would be a first-boot regression.**

**Proposal (phase 2):**
1. **Sync stage (unchanged cost).** Read the user recipes and the seeds. Do `LoadGraphicsPipeline` for every recipe on the current thread (warm: ~0.3 ms each, measured 77 ms/256). Queue each one that misses the library, in file order. File order is first-seen order on the route, so front-end and title pipelines come first.
2. **Async stage (new).** If the queue is non-empty, start N detached workers:
   - N = `LEGO_NATIVE_PSO_PREPARE_THREADS`, or default clamp(cores/4, 1, 3) = 3 here.
   - Thread priority BELOW_NORMAL.
   - Each worker pops a recipe, skips it if the name is already in `stored_names_` (a draw beat it), and calls **only** `device->CreateGraphicsPipelineState` (free-threaded, no library call).
   - Commit under `mutex_`: `Store` (already tolerates "name exists"), then `warmed_.emplace` while there are fewer than 512 resident.
   - All library calls stay under `mutex_`, so ID3D12PipelineLibrary's one rule (no concurrent calls on the same name) holds. Today `PrepareOne` calls `LoadGraphicsPipeline` without `mutex_`, which is only safe because nothing else runs yet.
   - It logs `seed prepare done compiled=N failed=M elapsed_ms=…` when the queue drains.
   - `Stop()`/Flush set a stop flag. Workers check it per item, and no one waits for them.
3. **A draw that needs a pipeline still in the queue or in flight.** Today's path: `GetPipeline` (draw.cpp L1696) → Plume → `load()` misses → synchronous compile on the render thread → `store()`. That cost is no worse than today's cold boot.
   - Optional v2: a `pending_` set plus a condition variable in `Load()`, so a draw waits up to ~100 ms for an in-flight worker instead of compiling twice. Leave it out of v1 for a smaller diff.
   - `LEGO_NATIVE_PSO_ASYNC` (skip-draw) stays default-off. Don't depend on it, because of the visual-glitch risk.
4. **Seed fp gate.** Two options for phase 2. I recommend **A**.
   - **A (game change, ~10 lines).** For seed files only, accept a fp mismatch when the magic and record format match. The per-record name rehash still applies. Log `seed fp X != build fp Y; using content-verified recipes`. Keep the user recipe file strict, because it pairs with the blob. The seed then survives rebuilds (>99 % reuse, measured above).
   - **B (tool only).** The seed tool `--rekey`s the header to the release bin's fp. Zero game risk, but every release needs the tool run against the exact fp.
   - Either way the release step regenerates the seed from runs of the release bin, so stale recipes are only a fallback.

## (c) Why the close-save was missed, and the fix

- **The root cause is confirmed in code.** Window close → `OnWindowCloseRequested` (legodimensions_app.h L181) arms a 250 ms `TerminateProcess` watchdog, then the SDK's `ReXApp::OnClosing` runs `TerminateTitle` → logs "Title terminated; hard-exiting process." → `std::_Exit(0)`.
  - `OnShutdown` → `HostDevice::Shutdown` → `StopPipelineLibrary` → `Stop()` (which does the final `Save()` and logs "pipeline cache hits=…") **never runs**. No AB6, E or V3 log has the "hits=" line.
  - Quit Game (`native_quit` → `ExitNativeGameNow`, native_process_exit.h) is a bare `TerminateProcess`.
- **The only saves are opportunistic.** `Frame()` starts a detached `Save()` once something is dirty **and** 3 s have passed since the last store (`kQuietBeforeSave`, L37, L325-339).
- **AB6 evidence:**
  - n6-r1 saved its 23 late pipelines at 12:56:51.348, with the close at about 51.71 (a 0.36 s margin).
  - nat-r2 saved at 13:06:55.256, close at about 55.40 (0.15 s).
  - nat-r1 recorded the same 23 late pipelines but closed before its 3 s quiet expired: no save line, and cache files stayed at 12:51:39. nat-r2 therefore started at 256.
  - So it is a race against the route-end close, and nat-r1 lost it.
- **Fix:**
  1. Add `FlushPipelineLibrary(budget)` to pipeline_library.h/.cpp. It:
     - signals the seed workers to stop;
     - waits up to `budget` for an in-flight `saving_`;
     - claims `saving_`;
     - runs `SaveRecipes()` first (a snapshot of shared_ptrs and a ~10 MB write+rename), then the library `Save()` (Serialize ~3 MB) if time is left;
     - logs `pipeline cache flushed on close recipes=… new=… hits=… misses=… stored=…`. This also gives tests a per-run counter line.
  2. Call it in `OnWindowCloseRequested` right after `StartShutdownWatchdog()`, with a 150 ms budget. The watchdog (250 ms) stays the hard cap. The atomic temp+rename means a kill mid-write leaves the old file intact, which is no worse than today.
  3. Call it in the `native_quit` lambda (legodimensions_app.h L280) before `ExitNativeGameNow()`.
  4. Add a max-staleness rule to `Frame()`: save when dirty and (quiet ≥3 s **or** dirty ≥15 s). This covers crashes, kills and the title-initiated SDK exit, which has no game hook.
- I/O cost at close is ≤ ~30 ms on SSD. Recipes alone are enough to rebuild the blob on the next boot (load or compile), so recipes are saved first.

## (d) Building the seed

- **Tool:** `tools/pso_seed_merge.py` (new). It takes N recipe files and writes one seed:
  - parses the format (as `recipe_union_probe.py` does, which is already validated to EOF on 8 files);
  - dedups recipes by name and shaders by bytes, and re-indexes shader ids;
  - keeps first-seen order (cold-route files first);
  - writes the header with `--fp <release fp>` and refuses inputs with another fp unless `--allow-fp-mismatch` (option B);
  - enforces the caps (≤8192 recipes, ≤2 MB per shader, ≤128 MB) and writes atomically;
  - prints counts and a sha256.
- Python has no xxhash module here, so the tool trusts the names. The game re-verifies every record on read and rejects the file if any name is wrong. The self-test: round-trip a file and compare bytes, union two fixtures, and use the game's warm boot as the oracle (loaded == seed count).
- **Seed for e5c874ca:** the union of 090944-gp6 + 141029-gp (+ the AB6 n6 chain, which adds 0) = **1132 recipes, 780 shaders**.
- **Release flow:**
  1. Build the release bin.
  2. Do 1-2 cold gameplay-zone runs with it, plus any extra levels.
  3. Run the merge.
  4. Run `package_native.py --pso-seed`.
- Any gpu_native edit (including this one) changes the fp, so the seed must come from runs of the final bin, or from option A/B.

## (e) Files, size, risks

| File | Change | ~lines |
|---|---|---|
| `rexlego/src/gpu_native/pipeline_library.cpp` | split `Prepare` into a sync load stage and an async compile queue; `stored_names_`; `FlushPipelineLibrary`; the staleness rule; seed fp relax (A) | 120-160 |
| `rexlego/src/gpu_native/pipeline_library.h` | declare `FlushPipelineLibrary(std::chrono::milliseconds)` | 3 |
| `rexlego/src/gpu_native/pipeline_recipes.h` | `Read(..., bool allow_foreign_fp)` (A only) | 6 |
| `rexlego/src/legodimensions_app.h` | flush in `OnWindowCloseRequested` and in `native_quit` | 6 |
| `rexlego-installer/package_native.py` | optional `--pso-seed` → `game/native-pso-seed.bin` | 6 |
| `tools/pso_seed_merge.py` (new) + self-test | merge tool | 120 + 60 |
| device.cpp | none (it calls the same `PreparePipelineLibrary`) | 0 |

The total is ~150-180 lines of C++ and ~180 of Python. No SDK (rexglue-sdk) change.

**Risks:**
1. **The fp changes**, because pipeline_library.cpp/.h and pipeline_recipes.h are fp inputs, so current caches and seeds are orphaned for this bin. That is expected: all A/B arms use the new bin.
2. **CPU contention.** 3 below-normal workers for ~20 s run during intro/title on a 2P+8E laptop, which could raise title-screen frame times. That is why (f) measures startup and title hitches.
3. **A gameplay draw arriving before its worker** compiles synchronously, as today. A duplicate compile at worst, and only during the warm-up window.
4. **Same-name library concurrency.** Mitigated: all library calls go under `mutex_`, and workers never call the library outside it.
5. **Close flush versus wedge.** The UI thread could block on `mutex_` if a thread holding it is wedged. The 250 ms watchdog still kills; the result is no save (today's behaviour).
6. **Memory.** The 512 resident cap is unchanged. The other ~620 are kept only in the driver library, and `Load` from it is sub-ms.
7. **Seed staleness under option A** costs wasted background compiles, never wrong output.
8. **Device removed during the async compile.** The worker stops on `kRemoved`.
9. **The kit:** the cache is exe-relative (`CachePath`, L99-105) and the harness copies the exe into each run dir. The seed must therefore be staged next to the exe in the run dir. The kit/stager is owned by M3; it needs a small switch (see f).

## (f) Test plan (phase 2, via the waiter, after M2 builds alone)

**Arms** (same new bin, gameplay-zone route, cache dir deleted before each cold rep):
- **C0 cold-noseed:** no seed file. The baseline storm (expect ~1140 stores, like the E run).
- **C1 cold-seed:** `native-pso-seed.bin` (1132, regenerated for the new fp, or e5c874ca via option A) staged next to the exe.
- **W1 warm:** a second boot of C1's run dir, untouched. Expect loaded = novel + seed, compiled = 0.
- **Close-save check (all arms):** the "flushed on close" line is present in 100 % of runs. Each warm boot's loaded count equals the previous run's recipes.

**Metrics** (the existing posts plus `LEGO_NATIVE_PSO_STATS=1`, read by psorows `pso_post.py`):
1. PSO creations in gameplay windows (done→red bands, W1a/W1b/W2): compiles, compile_ms and blocking_ms per interval, plus the close-line counters.
2. Hitches: frames ≥100 ms (and ≥50 ms) from events.tsv / frames.csv, split into startup→title, title→gameplay and the gameplay bands.
3. Startup:
   - process start → "D3D12 ready" (sync stage; must stay within +0.5 s of C0);
   - → first present;
   - → "seed prepare done" (async drain time; compare it with the time to reach gameplay);
   - → gameplay start marker.
4. Correctness: route 7/7; proof5_post/e6_roles unchanged (0 late misses); no new warnings beyond the known 2 "shader not present in AOT cache"; no "failed=" > 0 except stale-seed entries.

**Order:**
1. **Untimed** (1× C0, C1, W1): correctness, the counts, close lines, drain time.
2. **Timed** via the waiter: n ≥ 3 per arm, interleaved C0/C1. Compare cold only with cold and warm only with warm (AB-PLAN §2).

**Proposed PASS:**
- C1 gameplay-band compiles ≤ 5 % of C0;
- C1 gameplay ≥100 ms hitches < C0;
- C1 time-to-D3D12-ready ≤ C0 + 0.5 s;
- seed drain completes before gameplay start;
- close-save line 3/3;
- no correctness regressions.

**Limits:**
- Our NVIDIA DXCache is warm for these shaders, so the absolute compile ms are optimistic (a real first install is ~2× per PSO). Clearing DXCache touches the user's system cache dir, so ask the user before doing it.
- Keep wording to "route-only" for untimed results.
