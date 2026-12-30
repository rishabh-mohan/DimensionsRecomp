# Native PSO pre-warm: phase 2 (M16)

Base: DimensionsRecomp working tree at HEAD e9262ea7. The 5 target files are clean vs HEAD, and `stage/a` is byte-equal to the repo.
Check: `git -c core.autocrlf=false apply --check prewarm-phase2.diff` → exit 0 (apply-check.log).
No C++ compile has been done yet; M2 builds.

## Files
- `prewarm-phase2.diff`: the combined diff, CRLF bodies, `a/`/`b/` repo paths. Per-file copies are in `diffs/`.
- `tools/gpu-aot/pso_seed_merge.py` + `test_pso_seed_merge.py`: CRLF, also added as new files in the diff.
- `test_pso_seed_merge.log`: 8 tests, OK.
- `seed/native-pso-seed.bin`: fp e5c874ca2b87a59d, 1132 recipes, 780 shaders, 9,839,813 B. `seed/seed-build.log`.

## D-item → hunk (new-file line numbers in pipeline_library.cpp unless noted)
| Item | Hunk |
|---|---|
| D1 | No in-place writes. SaveRecipes (`.<pid>.tmp` + MoveFileExW REPLACE_EXISTING) and the blob (`.tmp` + std::filesystem::rename) are unchanged. `@@ -555 +747` splits Save into SaveRecipes + SaveLibrary. Flush (`@@ -350 +415`) calls them, recipes first. |
| D2 | `@@ -350 +415` Flush: it saves only after winning the `saving_` CAS. It waits for an in-flight save until the deadline, then logs "flush skipped" and returns, so it never starts a second Save. Budget 0 → skip. Library save only if time remains. |
| D3 | `@@ -151 +167` Open(): deletes `native-pso*.tmp` in the cache dir before reading. |
| D4 | `@@ -221 +248`: commit takes `mutex_`. `@@ -258 +285`: library loads and the seed_names_ fill run under `mutex_`, and the removal pass holds the lock. `@@ -290 +347`: resident is read under the lock, and the workers start after it. SeedWorker (`@@ -350 +415`): checks stop + stored_names_ under the lock before compiling, and again at commit before Store and `warmed_.emplace`. `@@ -499 +681`: Store() inserts into stored_names_ before StorePipeline, so a failure (the name exists) counts too. |
| D5 | `@@ -258 +285`: every name of each accepted seed file goes into seed_names_ before any load or compile. |
| D6 | pipeline_recipes.h `@@ -70`: static_assert 88/492. pipeline_recipes.h `@@ -231/-244/-287`: Read(allow_foreign_build) is used only by seed reads. Magic, counts, sizes and the per-record rehash are unchanged, and any bad record still rejects the whole file. `@@ -499 +681`: logs "seed {} fp X != build fp Y". SeedWorker drain log: compiled/failed/skipped_stored/of/stopped. kMagic is unchanged (the format didn't change). |
| D7 | `@@ -350 +415`: SeedJob holds `shared_ptr<const PipelineRecipes>` + `shared_ptr<const PipelineRecipe>`. StartSeedWorkers copies device_/root_ into ComPtr seed_device_/seed_root_. Workers use only those (never device_/root_/recipes_). seed_jobs_ is never cleared. |
| D8 | `@@ -339 +403`: Stop() calls StopSeedWorkers(500 ms) first (stop flag, bounded wait, warn on timeout). This covers both device.cpp paths (L876, L949) through StopPipelineLibrary→Stop, with no device.cpp change. kRemoved in a worker sets seed_stop_ for all. The last worker resets its ComPtrs. |
| D9 | legodimensions_app.h `@@ -182 +183`: the flush comes after StopNativeSettings(true), DetachNativeOverlays and toypad StopIfStarted, with budget min(150, 200 − elapsed since entry). Flush sets the worker stop flag first. `@@ -277 +286`: native_quit flushes (150) before ExitNativeGameNow, inside `#ifdef LEGODIMENSIONS_NATIVE_GPU`. |
| D11 | The test plan (phase 3); not in the diff. |
| PW-S1 | `@@ -114 +120`: SeedThreads() reads LEGO_NATIVE_PSO_SEED_THREADS (default 3, 0 = synchronous old path, capped at min(8, cores)). LEGO_NATIVE_PSO_PREPARE_THREADS is unchanged. |
| PW-N1 | Fixed in prewarm-design.md §a. |
| PW-N2 | `@@ -221 +248` / `@@ -258 +285`: the sync stage locks `mutex_` for its library calls and commits. |
| 15 s save | `@@ -327 +387` Frame: saves when quiet ≥3 s OR the oldest unsaved change is ≥15 s old. `first_unsaved_` resets at each save start, so a failing save retries at most every 15 s. Store/Record set it on the clean→dirty transition. |

## Notes
- package_native.py `--pso-seed` is optional and checks the magic. Shipping it to players needs user approval (PW-N4).
- A draw that needs a pipeline still queued or compiling misses and compiles it itself (today's behaviour). The worker then skips it or drops its copy.
- D10 (kit) and D12 (timed PASS) are for M3/M12 and the test phase.

## Rev 2 (M10 code review C968CB5F)

- S1: StartSeedWorkers wraps each std::thread start in try/catch(std::system_error); a failed start logs a WARN and decrements seed_active_ (running FinishSeedWorkers if it was the last count and some worker started). If none started, it logs a WARN and runs SeedWorker(false) on the calling thread (no priority change) = synchronous seed compile. Epilogue factored into FinishSeedWorkers(); +#include <system_error>.
- N3: Open() removes native-pso*.tmp only if last_write_time is older than 60 s (a per-entry error_code skips the file).
- Combined diff 0973BC76 (+678/-26); pipeline_library.cpp.diff EB3478C6 (+256/-18); other per-file diffs unchanged; apply --check vs e9262ea exit 0.
