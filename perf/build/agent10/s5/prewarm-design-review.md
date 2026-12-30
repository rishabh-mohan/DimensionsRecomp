# PSO pre-warm design review (M16 prewarm-design.md)

- Who/when: M10, 2026-11-26 ~14:50. Design-level, static, read-only. There is no diff yet.
- Base: DimensionsRecomp tree as is. I read pipeline_library.cpp (EACB098E), pipeline_recipes.h (3CC8D8BB), pipeline_snapshot.h (42318B84), pipeline_parallel.h (C779BB1B), legodimensions_app.h (L169-200, L274-290, L400-426) and device.cpp (L862-880, L938-956).
- Overseer decisions taken as given:
  - seed-only fp relax (option A);
  - 3 below-normal workers;
  - a 150 ms close flush inside the 250 ms watchdog;
  - a seed-staging switch in M3's kit.

## Files (WS\build\agent16\prewarm\)

| File | sha256/8 |
|---|---|
| prewarm-design.md (15591 B) | 7F44D16D |
| recipe_union_probe.py | CFE89A4F |
| recipe_union_probe.txt | 468C6E1D |
| recipe_crossfp_probe.txt | CB7DE37F |

## Verdict

SAFE-IF D1-D12. The design is sound, and most of the save path is already crash-safe. Two lifetime gaps would be real use-after-free bugs if the design were built literally:

- Prepare's stack-local seed data stays in use after Prepare returns.
- Device and root-signature teardown races detached workers.

D1-D12 close these gaps, the save-cut hazards and the gaps in the test plan.

## Answers to the five questions

### (1) A save cut off by the watchdog or _Exit

- Both files already use a temp file plus rename today:
  - `SaveRecipes` (L539-549) writes `native-pso-recipes.bin.<pid>.tmp`, then `MoveFileExW(..., REPLACE_EXISTING)`.
  - `Save` (L599-614) writes `native-pso.bin.tmp`, then `std::filesystem::rename`.
- A kill mid-write therefore leaves the old file intact plus an orphan .tmp file. A kill during the rename is atomic on NTFS.
- TerminateProcess and _Exit don't lose the OS file cache, so no FlushFileBuffers is needed for this hazard. Power loss is out of scope.
- **Read() survives truncation.** `PipelineRecipes::Read` (pipeline_recipes.h L247-291) parses into a temporary and publishes only if every record passes:
  - magic and fp match;
  - counts and per-shader sizes are bounded and stay ≤ file_size;
  - ids are in range;
  - every input name is NUL-terminated;
  - each name re-hashes to its content and is unique;
  - `tellg == file_size`.
- So a truncated or garbled file is rejected **whole**: a warning, then a cold boot, with no partial state and no crash.
- Correction to the design text (§a): one bad record rejects the whole file, not just that record. That is the safe direction.
- The driver blob is validated by `CreatePipelineLibrary`. A rejected blob is rebuilt (L162-175).
- Requirements: D1 (the existing temp+rename must stay on both paths, with no in-place write ever) and D2 (no two concurrent saves).

### (2) Worker and draw-thread races

- Today every library call is under `mutex_` (Load L368, StoreCompiled L400, Auxiliary L411, Serialize via the snapshot lock) except `PrepareOne`. That exception is safe only because it runs before any draw. The design keeps workers to `CreateGraphicsPipelineState` outside the lock and commits under `mutex_`. That is correct.
- Duplicate `StorePipeline` with the same name: D3D12 returns E_INVALIDARG when the name already exists. `Store()` (L512-519) already ignores the failure: it doesn't increment stored/unsaved and nothing breaks. A draw-versus-worker double compile is therefore harmless, just wasted CPU.
- Remaining races to close:
  - `stored_names_` and the skip check must be read under `mutex_` (an unordered_set isn't thread-safe). The check must be repeated at commit time, not only at pop. (D4)
  - A `warmed_` duplicate: if a draw compiled and stored the name first, a late worker must not emplace into `warmed_`. Otherwise a resident PSO sits there, never consumed, until Stop; the 512 cap bounds it. (D4)
  - `seed_names_` is currently built from the `prepared` set after the sync loop (L268-271). With async compiles that set is incomplete, so seed pipelines compiled later by workers, or by draws, get `Record()`ed into the user file. That bloats it, and the "removed seeded pipelines" pass doesn't catch them. (D5)

### (3) Is option A safe?

- Yes, with D6.
- The name is an XXH3-128 content hash over bytecode, state and input layout (L52-93), and Read re-hashes every record.
- `Describe()` always uses the current root signature. `Load()`'s warm path also requires `desc.pRootSignature == root_` (L370).
- A draw can therefore only ever use a seeded PSO whose name equals what it computes for its own current desc. A stale record either builds a PSO nobody asks for, or fails creation against the current root signature (failed++). It cannot render wrongly.
- The remaining risks are:
  - **Layout drift.** Option A relies on `kMagic` to version the record format. If RecipeState or RecipeInput changes without a magic bump, the re-hash almost certainly rejects the whole file. That is safe, but silent. (D6)
  - **Waste.** A largely stale seed costs up to ~1132 background compiles. Log the counts (D6).
  - The user file must stay strict. The design already says so.

### (4) Device removal and shutdown with detached workers

- Not safe as written. These need fixing:
  - Prepare's seed `PipelineRecipes` is a stack local (L263). `Describe()` returns pointers into its shader bytes and the `inputs` vector, so async workers need queue-owned data (shared_ptr). (D7)
  - `device_` is a raw, non-AddRef'd pointer. `root_` is a raw member that `Stop()` nulls.
  - `device.cpp` calls `StopPipelineLibrary()` on two paths:
    - L876, the init failure right after Prepare (then `return false`, and state is destroyed);
    - L949, Shutdown, then `g_state.reset()`, which releases the device and the pipeline layout.
  - A worker mid-`CreateGraphicsPipelineState` on either path is a use-after-free. (D8)
- On the close path the risk is lower:
  - The native watchdog uses `TerminateProcess` (L418), so no DLL detach runs.
  - The SDK's `std::_Exit` → ExitProcess kills the workers, then runs DLL detach. A worker killed inside the driver could make detach wait, but the 250 ms watchdog caps that.
  - Files written by temp+rename stay consistent, and the library object is intentionally leaked (L726-727).
- Device removed: one worker seeing `kRemoved` must stop **all** workers via the shared stop flag. (D8)

### (5) Is the test plan's PASS set sufficient?

- Not yet. Missing items:
  - a PASS bound for the startup and title-screen CPU-contention risk;
  - a cut-save and corrupt-file test;
  - the Quit Game path;
  - an option-A arm;
  - a negative test for the strict user file;
  - a memory bound;
  - the timing of the whole close handler;
  - a numeric failed bound.
- See D10-D12.

## Conditions

- D1: keep the temp+rename on both files. The flush reuses `SaveRecipes`/`Save` as they are, with recipes written first. No new write path may write in place.
- D2: Flush runs a save only after winning the `saving_` CAS.
  - If an in-flight Frame save outlasts the budget, Flush skips the save and logs that it did. It must never start a second `Save()`.
  - Both temp names are per-process (`.<pid>.tmp`) or fixed (`.tmp`), so two saves in one process would write the same temp file and could rename garbage into place.
- D3: Open() deletes stale `native-pso*.tmp` files in the cache dir, at least ones older than this process. Today every killed save leaves a ~10 MB orphan forever.
- D4: race closure:
  - all `stored_names_`, `warmed_` and `seed_names_` access goes under `mutex_`;
  - the commit re-checks `stored_names_` and the stop flag under the lock before `Store` and before the `warmed_.emplace`;
  - `Store()` marks the name stored on success **and** on E_INVALIDARG (the name exists).
- D5: `seed_names_` holds every recipe name of every accepted seed file, filled in the sync stage regardless of compile result. The local-recording cleanup then uses that full set.
- D6: option A is accepted only for seed files.
  - Magic and record sizes must match. Every record is still re-hashed, and the whole file is rejected on any bad record (no partial accept).
  - Log `seed fp X != build fp Y`, and at drain log seed `compiled / failed / skipped-already-stored`.
  - Bump `kMagic` in the same change whenever RecipeState, RecipeInput or the header change. Add a static_assert on the 492 B / 88 B sizes.
- D7: the async queue owns its data: `shared_ptr<const PipelineRecipes>` (or the recipe and shader shared_ptrs), a ComPtr on the root signature and a ComPtr on the device. Workers never read `root_`, `recipes_` or `device_` members.
- D8: `Stop()` sets the stop flag, then waits up to a bound (e.g. 500 ms, i.e. one in-flight compile) for workers to exit, **before** it clears state or returns to device.cpp. On timeout it logs, and the D7 references keep the device alive, since the library is leaked anyway. `kRemoved` sets the shared stop flag.
- D9: close flush placement and timing.
  - `OnWindowCloseRequested` already runs `StopNativeSettings(true)`, `DetachNativeOverlays` and `toypad_app::StopIfStarted` inside the same 250 ms.
  - Put the flush **after** them, with budget = min(150 ms, 200 ms − time already spent). It must never starve the settings/toypad stop, which may persist user state.
  - It signals the workers to stop first.
  - The `native_quit` lambda gets the same flush before `ExitNativeGameNow`.
  - The dirty ≥15 s staleness rule is fine. Report the snapshot `max_lock_us` from C0 to show the extra saves don't add draw-thread hitches (Serialize holds `mutex_`).
- D10: kit and gates (M3, plus M12's gates).
  - The seed switch is default off and copies the seed into the run's exe dir, never into bin-native or any pinned bin dir.
  - run.json records `seed_pso` (path, sha256, recipe count, fp).
  - Runs with a seed are never classed as cold. The AB6 cold/warm gates need a `seed_pso` term, alongside seed_cache and seed_xenos.
  - A stray `native-pso-seed\` dir counts as a seed.
  - The new bin (new fp, since pipeline_library.cpp and pipeline_recipes.h are fp inputs) goes through the usual new-bin gate (MANIFEST and fp pins) before any timed arm.
- D11: add these to the untimed phase, before timed runs:
  - (a) a cut-save test: force the flush budget to 0, or kill mid-save. Expect the old files intact, an orphan .tmp that is cleaned on the next Open, and a next boot that loads the old counts.
  - (b) a corrupt or truncated recipes file and seed: expect "ignoring invalid", a cold boot and no crash.
  - (c) a Quit Game close-save line.
  - (d) an option-A arm with the e5c874ca seed on the new-fp bin: expect the mismatch log, `failed` ≤ 1 % of the seed (stale-root failures, reported), proof5_post and e6_roles unchanged, and 0 late misses.
  - (e) a strict user file: a foreign-fp user recipes file is still rejected.
- D12: PASS additions for the timed phase:
  - C1 startup→title ≥100 ms hitch count ≤ C0 and title-band median fps within −2 %. This turns risk 2 into a gate.
  - C1 peak_ws ≤ C0 + 150 MB.
  - Hitch and compile PASS hold in every interleaved pair (or the CI excludes 0), not just in the mean.
  - "close-save line 3/3" applies per arm, both close paths.
  - State plainly that a C1 seed built from C0 runs of the same route is best-case coverage. The NVIDIA DXCache warmed by earlier arms affects every arm, so interleave and note it.

## Findings

- PW-S1 (SHOULD): the meaning of `LEGO_NATIVE_PSO_PREPARE_THREADS` changes from sync-parallel to async worker count. Either use a new variable (e.g. `LEGO_NATIVE_PSO_WARM_THREADS`) or document it, and check that no kit or harness toml sets the old variable.
- PW-N1 (NIT): the §a wording "rejects a record" should read "rejects the whole file" (see (1)).
- PW-N2 (NIT): the sync stage could take `mutex_` around its loads anyway. That is cheap and removes the "safe only because nothing else runs" assumption.
- PW-N3 (NIT): the snapshot retry is bounded (3 unlocked passes, then allocate under the lock), so continuous worker stores cannot spin it. No change needed.
- PW-N4 (NIT): `package_native.py --pso-seed` (shipping a seed to players) is out of scope for the A/B and needs the user's approval like any promotion.
