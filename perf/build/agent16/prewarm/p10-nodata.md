# P10/C3: no "PSO saves" line in C1 (prewarm1, fp d661042fc0499120)

Run: `build\agent3\gameplay\runs\20261126-155419-gppw1s-native`. LEGO_NATIVE_PSO_STATS=1 was on (game.log L29 "PSO stats on"). Close method: wm_close.
Source: HEAD e9262ea `pipeline_stats.h` plus the stage\b `pipeline_library.cpp` (diff rev2 0973BC76).

## Cause: the close path never reaches the summary

- "PSO saves: … worst Y ms" is printed only from `pso_stats::LogSummary()` (pipeline_stats.h L456-463), and it is printed **unconditionally** there. No saves>N gate exists, and the stats gate (`Enabled()`) is the same everywhere.
- `LogSummary` has exactly three callers:
  1. `LogExitSummary()`, called only from `StopPipelineLibrary()` (pipeline_library.cpp stage\b L958/L966);
  2. `LogPipelineStats()` (on request);
  3. the `<exe>\cache\pso-stats.now` trigger, polled every 2 s on the present thread (L526-535).
- On wm_close the order is: `OnWindowCloseRequested` → `FlushPipelineLibrary(150)` (game.log L9303 "flushed on close library=done … elapsed_ms=0") → "Window closing" → "Title terminated; hard-exiting process." That is `_Exit`, backed by the 250 ms TerminateProcess watchdog. `device.cpp` L949 `StopPipelineLibrary()` never runs, so `LogExitSummary` never runs either.
- Flush() logs only its own one-line summary. I left out a LogSummary("close") call on purpose in phase 2 so the kit-parsed output would not change.
- The 25 newest gameplay run dirs have no "Native GPU PSO stats (" line at all. This is not new with prewarm1: agent8's `matrix-native-pso.json` already documents the gap ("native WM_CLOSE terminates the process 250 ms later, so the PSO exit summary is usually lost").

## Note on the data itself, before any fix

- C1 made **one** save in the whole run: game.log L155 at 15:54:28, "pipeline cache saved, 1143 new pipelines". That is the 3 s-quiet save about 5.6 s after boot, right after the seed drain (seed done at 15:54:23, 1131 compiled).
- Flush found nothing dirty: saves stays at 1 and elapsed_ms=0. All 12 draw misses therefore happened before 15:54:28.
- So C1 had **zero saves during gameplay**. Even with the summary, C3's "save during gameplay" sample would be that one startup save. Its `worst` number is still useful as an upper bound for C3. For C0 (cold, no seed) gameplay saves should occur, so C0 is the real C3 test.

## Ways to get the number

1. **No code, already exists:** `DimensionsRecomp\perf\bench\agent8\run\drivers\pso-stats-at-end.ps1`.
   - Before WM_CLOSE it creates `<run>\cache\pso-stats.now` and waits up to 15 s for "Native GPU PSO stats (pso-stats.now)" plus the "PSO frames" line.
   - That summary includes "PSO saves: … mutex held X ms in total, worst Y ms". Y is `save_max_lock_ns`, the longest single hold, which is the C3 metric.
   - The agent3 gameplay kit would call it (or touch the file) at route end, before close. That is a kit change, not a game change, and needs no rebuild.
   - Bench `stats_off_cost.cpp` L190-205 already covers the trigger.
   - **Recommended for the next C0/C1 runs.**
2. **No code, partial:** aggregating the per-save lines doesn't work. "pipeline cache saved, N new pipelines, B bytes" carries no lock time.
3. **Smallest code fix**, if wanted, for a future rebuild:
   - In `PipelineLibrary::Flush()`, after the "flushed on close" log line, add `if (pso_stats::Enabled()) pso_stats::LogExitSummary();`. This is +1 line, or 2 more for the early-return paths.
   - `g_exit_logged` makes it once-only, so a later StopPipelineLibrary won't duplicate it.
   - It runs only with stats on, so stats-off output is unchanged.
   - Cost: about 10 log lines plus minute rows inside the close budget (200 ms before the watchdog). That is fine, because Flush used 0 ms here. The summary should come after the saves, so it never eats the save budget.
   - It applies to both wm_close and native_quit, since both call Flush.

## Open (side observation, not P10)

- `cache\native-pso-recipes.bin` does not exist after C1 (run.json `after` = null; the cache dir holds only native-pso.bin).
- There were 12 draw misses, and only 1 was a seed name (skipped_stored=1). If the other 11 were draw pipelines, one would expect a recipes file.
- Possible explanations: they were auxiliary pipelines (stored but not recorded as recipes), or the recipes save is skipped. Worth a short check before C0/C1 conclusions about second boots.

## Answer to the open item: why C1 left no native-pso-recipes.bin (expected)

**Verdict: expected, not a bug.** C1 recorded no new recipe beyond the seed, so `recipes_dirty_` was never set and `SaveRecipes()` returned early (stage\b L752 `if (!recipes_dirty_) return;`). There is also no "saved N startup pipeline recipes" line anywhere in the C1 game.log.

How recipes are recorded:
- `Record()` runs only on the draw path: `Load` library hit (L593) and `StoreCompiled` (L611).
- It records only if all of these hold: `root_ && desc.pRootSignature == root_ && !seed_names_.contains(name) && recipes_.Record(...)` (L739-746).
- That rule is byte-identical to HEAD e9262ea L521-523; prewarm did not change it.
- Auxiliary pipelines (`Auxiliary`, L616-633, names `aux-…`) only call `Store()`, never `Record()`. Draw pipelines on a root signature other than `root_` are not recorded either.
- Seed names are excluded by design: the seed supplies them on every boot (D5).

Accounting for C1's 12 draw-side stores (stored=1143 = 1131 seed-worker commits + 12):
- 1 was a seed name a draw compiled before the worker got to it (`skipped_stored=1`). It is a seed name, so it was not recorded.
- 11 were never recordable: aux pipelines or a foreign root. Cold boots of the same route without a seed show the same set:
  - E run 090944 (native6pack): the first save is "12 new pipelines" with "saved 1 startup pipeline recipes" (game.log L372-373), so 11 pipelines were stored without a recipe.
  - V3 run 141029: the first save is "13 new pipelines" with 2 recipes (L499-500), again 11 without a recipe.
- C1 made all 12 stores before its only save at 15:54:28 ("1143 new pipelines"), which is the title/startup phase. That matches that set.
- Over the rest of the run (to 16:09) there were 0 further misses. **The seed covered every recordable draw pipeline on the route.**

What this means for a second boot:
- The driver blob (3,282,458 B, 1143 pipelines incl. the 11 aux/foreign-root ones) plus the always-present seed is enough.
  - Prepare loads the seed names from the blob.
  - The 11 aux/foreign-root pipelines are loaded on demand by name, as before.
- A missing recipes file only means "no locally learned recipes". The same happens today on any install whose route is fully covered by the seed.
- Kits and posts should not treat a missing `native-pso-recipes.bin` as a failure in seeded arms. The check is the "saved N startup pipeline recipes" line, or misses>0 after the seed drain.