# Rating: M16 PSO pre-warm phase-2 code (static)

M10, 2026-11-26 ~15:05. Static review of the code; nothing was compiled or run.

Base: DimensionsRecomp HEAD e9262ea. stage\a matches the live repo (cpp EACB098E, h 2509DF65, recipes.h 3CC8D8BB, app.h F2E868DE, package_native FE1FB636). Design: prewarm-design.md 0682FB91, rated in prewarm-design-review.md BAAF9849 (SAFE-IF D1-D12).

## Files (WS\build\agent16\prewarm\)

| File | sha256/16 |
|---|---|
| prewarm-phase2.diff (+651/-26) | 3AB5DC70B7F98783 |
| prewarm-phase2.md (D-item map) | 3EEF729729E59E15 |
| apply-check.log (exit 0) | 16FD89EC55632590 |
| diffs\...pipeline_library.cpp.diff | DCE9C97524A2753F |
| diffs\...pipeline_library.h.diff | 6B9848E1676B4A15 |
| diffs\...pipeline_recipes.h.diff | 5EF64101FED80174 |
| diffs\...legodimensions_app.h.diff | 11AF93103A7AE95B |
| diffs\rexlego-installer__package_native.py.diff | B20F35A3F7B90551 |
| stage\b pipeline_library.cpp (950 lines) | B4964ACA16C7C2E5 |
| tools\gpu-aot\pso_seed_merge.py | EBDF25D147675A54 |
| tools\gpu-aot\test_pso_seed_merge.py | 425B7256870810A7 |
| test_pso_seed_merge.log (8 OK) | 3FC8E77D5273090E |
| seed\native-pso-seed.bin | CA83F45E44F37BB6 |

## Verdict

**SAFE-IF**, under conditions C1-C6. I found no BLOCKER: no use-after-free on the timeout path, no deadlock, and no way for a save that gets cut off to corrupt a cache. There is 1 SHOULD (S1) and 5 NITs.

## What I checked (all in the stage\b sources, which match the diffs)

- **D1, atomic saves: OK.** SaveRecipes still writes `.<pid>.tmp` and then calls MoveFileExW (L736). SaveLibrary still writes `.tmp` and then renames it. Save is now split into SaveRecipes + SaveLibrary. If the watchdog's TerminateProcess or `_Exit` lands mid-save, the worst case is an orphan tmp file; the old cache files stay intact.
- **D2, Flush (L421-446): OK.**
  - It sets seed_stop_ first. A budget of 0 logs "flush skipped" and returns.
  - It spins on a CAS of saving_ with 2 ms sleeps until the deadline, then gives up with a log line. It never starts a second save next to a running one.
  - SaveRecipes always runs. SaveLibrary runs only if the deadline has not passed. elapsed_ms is logged (L443).
  - **No deadlock.** The UI thread holds no lock while it waits on the CAS. Inside SaveRecipes/SaveLibrary it can block on mutex_ behind Auxiliary() (which compiles under mutex_, existing code) or behind a Frame save's Serialize. The budget is not enforced while it is blocked there. On the window-close path the 250 ms watchdog is the hard cap, and temp+rename protects the files.
- **D3, tmp cleanup on Open (L170-180): OK.** It deletes `native-pso*.tmp` files in the cache dir. See N3.
- **D4, races between workers and draws: OK.**
  - The sync commit lambda and load_seed both take mutex_.
  - A worker re-checks seed_stop_ and stored_names_ under the lock before compiling. It checks again at commit, before StorePipeline and before inserting into warmed_.
  - Store inserts the name into stored_names_ before StorePipeline, so a duplicate StorePipeline (E_INVALIDARG) can't come from a worker.
  - See N1 for the remaining window.
- **D5: OK.** All names of an accepted seed go into seed_names_ under the lock before any load or compile, including when SEED_THREADS=0.
- **D6, option A: OK.**
  - static_assert 88/492 is in place, with "a change here needs a new kMagic".
  - The foreign-fp acceptance (`ReadRecipes(path, *seed, true)`) is used only for the seed. User cache files stay strict.
  - The per-record rehash and the whole-file reject on any bad record are unchanged.
  - Mismatch log: "seed fp X != build fp Y; all N recipes passed the name check". The drain log reports compiled/failed/skipped_stored/stopped/elapsed/compile_ms.
- **D7, lifetimes on the 500 ms timeout path: OK.**
  - A SeedJob holds a shared_ptr to the PipelineRecipes, a shared_ptr to the recipe, and the name.
  - seed_jobs_ is never cleared, and the library object is leaked on purpose.
  - seed_device_ and seed_root_ are ComPtrs taken in StartSeedWorkers (L466-467).
  - The workers never read device_, root_ or recipes_.
  - After the 500 ms timeout, Stop (L405-416) saves and then clears warmed_, seed_names_, root_ and recipes_ under the lock. A worker still inside CreateGraphicsPipelineState touches only its own ComPtrs, its job's shared_ptrs, a local inputs vector, and members of the leaked object (mutex_, atomics, stored_names_). It sees seed_stop_ under the lock and stops before any Store. **Nothing it touches is freed.** See N2.
- **D8, device removal and shutdown: OK.**
  - Stop calls StopSeedWorkers(500 ms) first (L406) and warns on timeout.
  - The kRemoved path sets seed_stop_.
  - StopPipelineLibrary covers both device.cpp callers. See S1.
- **D9, close and Quit Game ordering: OK.**
  - app.h flushes after StopNativeSettings(true), DetachNativeOverlays and the toypad StopIfStarted, with budget = clamp(200 - elapsed, 0, 150), inside `#ifdef LEGODIMENSIONS_NATIVE_GPU`.
  - native_quit calls FlushPipelineLibrary(150) and then ExitNativeGameNow(). That order is correct. host.quit reaches the same flush through OnWindowCloseRequested. See N4.
- **15 s rule, Frame (L385-403).**
  - The present thread uses try_lock and never waits.
  - It saves when the cache has been quiet for 3 s, or when the oldest unsaved change is 15 s old. The second condition **can trigger a save during gameplay**, for example during a seed drain.
  - The detached save thread holds mutex_ for TakeSnapshot (µs) and for GetSerializedSize + Serialize of a ~3-10 MB blob (I estimate a few ms, up to 3 passes). While it holds the lock, render-thread Load, StoreCompiled and Auxiliary calls wait. This must be measured (C3).
- **PW-S1: OK.** LEGO_NATIVE_PSO_SEED_THREADS is a new variable; SeedThreads (L126) gives default 3, capped at min(requested, clamp(hw, 1, 8)). LEGO_NATIVE_PSO_PREPARE_THREADS is unchanged.
- **PW-N2: OK.** The sync prepare stage now takes the lock.
- **SEED_THREADS=0** uses the old synchronous `prepare(*seed)` path, so compile timing matches the old build. It is **not byte-identical** to the old build, because these parts are always on:
  - seed_names_ now includes the names that failed;
  - the commit takes mutex_;
  - the tmp cleanup on Open;
  - option-A seed acceptance;
  - Flush on close and the 15 s rule;
  - the stored_names_ bookkeeping.
- **package_native.py:** `--pso-seed` is optional; `struct` is already imported (stage\b L8).
  - It checks the size and magic 0x015350474F47454C.
  - It prints the fp and the sha256.
  - It installs the file as `game/native-pso-seed.bin`, beside the exe. That is not the cache dir, so it never mixes with user caches.
  - Without the flag, nothing changes.
- **pso_seed_merge.py: OK.**
  - parse() repeats Read's structure checks: magic; NUL-terminated fp; recipes ≤8192; shaders ≤ recipes×5; each shader 1 B to 2 MB; names exactly 32 lowercase hex digits with no duplicates; render targets ≤8; shader ids in range; inputs ≤32 with NUL-terminated semantic names; file ≤128 MB; the whole file is consumed with no trailing bytes.
  - merge() dedups by name (the first input wins) and dedups shaders by their bytes, renumbered in first-use order. Unused shaders are dropped.
  - It refuses an input fp that differs from `--fp` unless `--allow-fp-mismatch` is given. The caps are re-checked on the output, and the output is re-parsed before it is written.
  - write_atomic does `.<pid>.tmp` + fsync + os.replace, and the tmp is removed in finally. Bad input returns 1 before anything is written.
  - The tool trusts the names (it has no XXH3). That is acceptable because the game rehashes every record and rejects the whole file on a mismatch.
  - The 8 tests cover each of these points.
- **Seed CA83F45E:** 1132 recipes, 780 shaders, fp e5c874ca. pipeline_library.cpp and recipes.h are fp inputs, so the new bin will have a new fp. That makes this seed **foreign** on the new bin, so it will exercise option A in the first test.

## Conditions

- **C1.** M2's C++ build compiles cleanly (no compile has been done yet). The fp of the new bin is recorded.
- **C2.** Fix S1, or accept it in writing before the build.
- **C3.** Lock hold during gameplay saves: with the PSO stats on, in C0 and C1, log max_lock_us for every Frame save. PASS: the save hold is ≤5 ms at p99/max, and no new ≥50 ms hitch lines up with a save line.
- **C4.** Report the flush elapsed_ms and library=done/skipped for both a window close and a Quit Game (native_quit has no watchdog).
- **C5.** The D10-D12 tests from BAAF9849 are still required:
  - a save cut off mid-write leaves the old files loadable;
  - a corrupt or truncated seed and user file each give a whole-file reject with no crash;
  - the Quit Game close line;
  - the option-A arm with CA83F45E on the new fp: the mismatch log line appears, failed ≤1 %, and the user cache file is still strict;
  - kit and gates carry a seed_pso term (D10).
- **C6.** Run reports describe SEED_THREADS=0 as "old sync seed timing", not as the old build (see the list above).

## Findings

- **S1 (SHOULD).** At L469-472, seed_active_ is set to `threads` before `std::thread(...).detach()`. If thread creation throws std::system_error, the exception escapes into HostDevice::Create, and seed_active_ never reaches 0, so StopSeedWorkers waits the full 500 ms and warns. Fix: wrap each start in try/catch, decrement seed_active_ for every thread that failed to start, log it, and if none started, fall back to the sync prepare path. (The Frame save at L399 has the same pattern, but that code already existed.)
- **N1.** One window remains: a draw misses, a worker then commits, and the draw's own Store fails. warmed_ then keeps a PSO nobody uses. It is bounded by the 512 cap and is harmless.
- **N2.** The last worker releases seed_device_/seed_root_. After a Stop timeout, the final device Release can therefore run on a worker thread after g_state.reset(). This is deferred destruction on a background thread and may show up in debug-layer live-object reports. It is not a use-after-free.
- **N3.** The tmp cleanup on Open would also delete a tmp that another live instance is writing, if two instances share a cache dir. Unlikely here.
- **N4.** native_quit has no watchdog. If FlushPipelineLibrary(150) blocks on mutex_ behind Auxiliary() or a Serialize, it can run past 150 ms. Acceptable, but C4 covers it.
- **N5.** Stop L407 (`while (saving_.load())`) has no bound. Stop only runs at device teardown, not on close, and this matches the old behaviour.

## Rev 2 delta (M10, 2026-11-26 ~15:09)

Files:

| File | sha256/16 |
|---|---|
| prewarm-phase2.diff (+678/-26) | 0973BC76E21BD02B |
| diffs\...pipeline_library.cpp.diff (+256/-18) | EB3478C66DD7D53D |
| stage\b pipeline_library.cpp (977 lines) | 98E0B05FD467E827 |
| prewarm-phase2.md ("Rev 2" section) | 2D6E990082FB3358 |

The other 6 per-file diffs have the same shas as before. I ran `git -c core.autocrlf=false apply --check` of 0973BC76 against DimensionsRecomp HEAD e9262ea myself: exit 0.

**Delta verdict: SAFE.** S1 is resolved, so C2 is met. N3 is resolved. C1 and C3-C6 still stand.

### S1, thread start (L470-497, SeedWorker L501-543, FinishSeedWorkers L546-555)

- seed_active_ is set to N before any start is attempted. Every attempt decrements it exactly once: a started worker when its loop ends (L542), a failed start inside its catch (L487). There are N decrements in total, and fetch_sub is atomic, so exactly one caller sees the value 1. The count can't reach 0 while attempts are still pending, because it still includes them.
- **Epilogue race: no double FinishSeedWorkers.** Take the case where a failed start drops the count to 0 after every started worker has already finished. That catch is the only caller that saw 1, so it alone runs FinishSeedWorkers; the started workers saw values ≥2 and skipped it.
- If every start fails, the last catch sees 1 with started=0 and skips FinishSeedWorkers. The code then does store(1) and runs SeedWorker(false), whose own decrement runs FinishSeedWorkers once. No other thread touches the counter at that point. The device and root references are then reset on the calling thread.
- The sync fallback runs on the prepare thread after `lock.unlock()` (L357, L369), so SeedWorker's mutex_ locks can't self-deadlock. A close during the fallback sets seed_stop_, and the loop ends.
- **D-N1 (NIT).** The comment at L491 says "as with LEGO_NATIVE_PSO_SEED_THREADS=0". That path uses `prepare(*seed)` (parallel PREPARE_THREADS). The fallback is single-threaded SeedWorker, so startup is slower. It only runs when no thread can be created at all, so this is acceptable; fix the wording.
- **D-N2 (NIT).** Only std::system_error is caught. A std::bad_alloc from the thread start would still escape. This matches the rest of the file.

### N3, tmp cleanup on Open (L170-185)

- Open now removes only `native-pso*.tmp` files whose last_write_time is more than 60 s old. A failed time read on an entry skips that file; a failed remove is ignored. It logs the number removed.
- This affects test C5: a tmp left by a cut-off save is removed only at an Open that comes more than 60 s after the cut. In the cut-save test, either wait 60 s before the reboot or expect the tmp to survive the first reboot. In both cases the real files must load.