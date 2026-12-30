# Prewarm gates review: M12 pw_gates.py + s5_gates.py (prewarm)

- Reviewer: M10, 2026-11-26 ~15:28 local
- Base: prewarm rev 2 (diff 0973BC76, post-image pipeline_library.cpp 98E0B05F); design review BAAF9849 (D10-D12); code review DA27DF84 (C3/C4); kit review E8344F8C (K-S1)
- Scope: code read only. I did not run M12's scripts; the selftest logs are M12's.

## Files

| File (WS-relative) | sha256 |
|---|---|
| build/agent12/prewarm/pw_gates.py | E5B339A42104AFCD8435CC7477D49D9B39242995571A3CCE1620B4FA5B62FBBC |
| build/agent12/prewarm/s5_gates.py | F01193A77150D29173A6E6697DC2A38FE57EE524E98168FBE51B20A4D5954450 |
| build/agent12/prewarm/s5_gates-prewarm.diff (vs v2) | B4D17BA907008756BC38D07488C6F386E40F00BB63EE0DF1E0142ADA8058EF73 |
| build/agent12/prewarm/pw-gates-selftest.txt | F95C2629DEAE8CCADDAAC86ED2B9724BF461963CE3357BC88D143ED144A6D06E |
| build/agent12/prewarm/s5-gates-selftest.txt | 669932DF21173C0BFE6DF0613A1DB4C002FAB8FBC7511124B67B225A3ED36AB7 |
| build/agent16/prewarm/stage/b/rexlego/src/gpu_native/pipeline_library.cpp (rev 2) | 98E0B05FD467E827EAAA4AD1D41A67049A39B6F969EBBD31AD79945CEA8896B9 |
| build/agent3/prewarm/new/gameplay-run.ps1 (current, see G4) | C4C2F585806CD218F7866CD822BFF4CAE38C05C79DCDB4A9FFAF591F7B4F18A4 |

## Verdict

**SAFE-IF G1-G4.** The log parsing matches rev 2 exactly, K-S1 is fixed at every bin use, and P1-P9 implement D12. One defect: the W check hard-FAILs a W1 run that requeues C1-failed recipes. Your ruling makes that a soft FLAG, so the code contradicts it (G1).

## What I checked

1. **Log strings vs rev 2.** I compared each pw_gates RX entry with the REXLOG calls in 98E0B05F. All of these match the rev 2 format:
   - seed_start (L476);
   - nostart, both variants (L484, L493);
   - device removed (L525);
   - drain `compiled= failed= skipped_stored= of= stopped= elapsed_ms= compile_ms=` (L547);
   - workers still compiling (L565);
   - seed fp mismatch (L719);
   - flush skipped, both variants (L432, L439);
   - flushed on close `library=done|skipped … elapsed_ms=` (L449);
   - seed line (L323);
   - startup line (L366);
   - cache opened / rejected (L218, L203);
   - saved recipes (L765).

   More detail:
   - `stopped={}` prints true/false, and `kv()` maps that to a bool.
   - stop_stats (`pipeline cache hits=`) does not match the flush line, which reads `flushed on close library=… hits=`.
   - "removed N stale pipeline cache temporaries" (L185) is not parsed (G-N2).
2. **Semantics vs the code.**
   - The startup line is logged **before** StartSeedWorkers (L366-369). C1's startup loaded=0 plus queued jobs, then the drain line, is therefore correct.
   - Sync mode (`LEGO_NATIVE_PSO_SEED_THREADS=0`) folds the seed into the startup counts, and P5 falls back to the startup line. That is correct.
   - The local recording drops seed names (L337-355), so W1 loaded ∈ [C1 saved, C1 saved + seed]. S2 is the right window.
3. **K-S1.**
   - `bin_of()` = seed_pso.stage_from, else bin_dir. It is used at:
     - renderer detection (L259);
     - out bin_dir (L248), which feeds arm grouping (L732);
     - the seed-source compare for seed_cache (L360-361);
     - the psowarm compare (L370).
   - bin_dir_raw is kept. The selftest has ks1-arm-set and PWjsonfallback, both ok.
4. **W1/W0.**
   - psowarm = mode warm is warm via `pso_warm_from`. VOID unless `--warm`; a source-bin mismatch gives FLAG.
   - A mode-warm record with no seed is W0, not seeded.
   - A W1 needs warm cache bytes > 0 plus the seed line.
   - S3 ties W1 to its C1 dir via warm_from (kit) or the exe dir.
5. **Seed detection.**
   - A record, native-pso-seed.bin, or any native-pso-seed\ dir (even an empty one) counts as seeded. A seeded run is never cold: s5_gates VOIDs it unless `--pso-seeded`, and pw_gates C0 VOIDs it. The record's sha256/bytes are checked against the file.
   - Absent seed_pso key → unseeded. A seed_pso.json fallback → FLAG.
   - For kit C1, the record path is the persistent seed source (kit L311). For W1 it is the source run dir, and the check falls back to the run dir's native-pso-seed.bin.
6. **P1-P9 vs D12.** P3 (startup→title ≥100 ms hitches, every pair), P7 (title fps ≥ 0.98), P8 (+150 MB) and P1/P2/P3 per pair are implemented as D12 asks. P6 needs a flush line in every run of every arm and prints close_method counts; skipped stays soft. P9 requires one fp and ≥ min-pairs. CAVEATS carry the D12 best-case and DXCache wording.
7. **Seed fail bound.** The bound is failed/of > 1 % → FLAG (D11d). The seed fp mismatch is info only (I1), which fits option A.
8. **Selftests (M12's logs).** pw_gates: 62 cases + axis + smoke on the real V3 run 20261126-141029: ok, 71 hitches = oracle, compile sum = summary. s5_gates: PASS. The case `W1queued` asserts `W … FAIL`, which confirms G1.

## Conditions

- **G1 (required before any W1 run is gated).** Apply your ruling.
  - In the W check, a W1 whose startup compiled = 0 and whose seed queued ≤ the paired C1's drain `failed` must be CHECK (soft), not FAIL. So must its drain compiled ≤ queued.
  - It stays FAIL when startup compiled > 0 or queued > C1 failed. That means C1's library or recipes did not persist.
  - The per-run `warm` gate already FLAGs.
  - Flip `W1queued` to expect PASS-WITH-CHECKS, and add a case with queued > C1 failed that expects FAIL.
- **G2 (code-review C3).**
  - Parse the PSO stats end line `PSO saves: … mutex held X ms in total, worst Y ms`. Report worst per run, and gate worst ≤ 5 ms in C0 and C1 (NODATA when stats are off).
  - Alternatively, write C3 as a separate report from the same runs. The timed phase must not close without C3.
  - Optional soft check: no ≥50 ms frame within ±1 frame of a `pipeline cache saved` line, beyond what C0 shows.
- **G3.** Always pass `--expect-fp` with the BUILT fp of the bin under test. For prewarm1 that is d661042fc0499120 (prewarm1-build-review B4654D35, B3). Without it, fp is only NODATA.
- **G4.** The kit has moved on: new\gameplay-run.ps1 is now C4C2F585, not the E8C91EB6 I rated. It names the stage `pso-stage-<stamp>\<arm copy name>` (K-S1 on the kit side) and still records stage_from. The gates work with both versions. The kit delta needs its own rating and pinned install before the gates read kit PSO runs.

## Findings

- **G-S1 (SHOULD, = G1)**: W hard-FAIL on requeued C1-failed recipes (pw_gates L551-562, selftest `W1queued`).
- **G-N1 (NIT)**: P6 counts flush lines per arm and prints close_method, but it doesn't require the Quit Game path. That path comes from D11c / code-review C4 (flush elapsed_ms is in the flush gate detail). Say so in the run report.
- **G-N2 (NIT)**: parse "removed N stale pipeline cache temporaries" as info. It is the D11a/C5 evidence that a cut-save orphan was cleaned. Remember N3's 60 s age rule.
- **G-N3 (NIT)**: P2 requires C1 < C0 in every pair (equality only at 0). That is stricter than "CI excludes 0", but it is what D12 says. Keep it; just state it in the report.
- **G-N4 (NIT)**: if the paired C1 has `library=skipped`, the W FAIL that follows should name that C1 flush as the likely cause in its detail.
- **Erratum (mine)**: design review BAAF9849 D10 said pipeline_library.cpp is an fp input. It is not: CMakeLists L604ff lists only headers from this change (app.h, pipeline_library.h, pipeline_recipes.h). The fp still changes, so the D10 conclusion holds.

## Delta re-rate: pw_gates E455D6CE (M10, 2026-11-26 ~15:40 local)

- Base: my SAFE-IF above (pw_gates E5B339A4: G1-G4, G-N1..N4). s5_gates F01193A7 is unchanged and was not re-read.
- Scope: I read the code and the selftest output. I ran nothing of M12's. I could not diff against E5B339A4 because no copy was kept, so I re-read the W, P10 and S6 blocks, the RX table and the summary parse.

### Files

| File (WS-relative) | sha256 |
|---|---|
| build/agent12/prewarm/pw_gates.py | E455D6CE4B737B3461ADAB921FA5D4A7F1F1D79DF57199CEC338BECA0E80B486 |
| build/agent12/prewarm/pw-gates-selftest.txt | 58DAB192D3195EFB53375985672A00703801AF6A86F50EB6A213010512BC58FC |
| build/agent12/prewarm/pw-gates-selftest.err.txt | E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855 (empty) |

### Verdict

**SAFE-IF** (G3, G4 still open; plus G5). G1 and G2 are resolved, and G-N1..N4 are done.

### What I checked

1. **G1, resolved** (W block L598-634).
   - Per W1 run: startup compiled > 0 → FAIL.
   - queued or drain compiled > 0 → CHECK only if the paired C1's drain `failed` is known and queued ≤ C1 failed and drain compiled ≤ queued; otherwise FAIL. C1 failed comes from the drain line, or from the startup line when the seed finished at startup (L609-611).
   - No startup/seed line at all → FAIL. W1 runs exist but none is live → FAIL.
   - This matches the Overseer ruling exactly.
   - Selftest (58DAB192 L40-43): `W1queued` → PASS-WITH-CHECKS with "requeued" in the detail; `W1queuedhi` (queued 5 > failed 2) → FAIL; `W1queuedC0` (no C1 failures) → FAIL; `W1libskip` → FAIL.
2. **G2, resolved.**
   - RX `sum_saves` (L112-114) matches the real format token for token: pipeline_stats.h `PSO saves: {} written ({} bytes), {} failed, {} postponed; mutex held {:.1f} ms in total, worst {:.1f} ms; copy …, allocation outside the mutex …, write …; {} retries, {} allocations under the mutex`.
   - It is matched on the raw line, so the logger prefix doesn't matter, and the last block is kept (L180-183). The axis check passes on a real line ("worst 0.2 ms").
   - P10 (L635-649): any C0/C1 worst > 5.0 ms → hard FAIL; a missing summary → NODATA soft CHECK; otherwise PASS. W1 runs are left out, which is fine.
   - Selftest: `P10` (6.0 ms) → FAIL; `P10nodata` and `nostats` → CHECK.
3. **Source check: the exit summary covers the close flush.** In rev 2 pipeline_library.cpp, StopPipelineLibrary logs `LogExitSummary()` after `g_library->Stop()` (L962-966). The native_quit flush has run before that, so the close-flush save time is inside "worst".
4. **S6** (L650-656) is a soft check: C1 runs with saves that have a ≥50 ms frame within ±1 frame must not exceed the most any C0 run shows. Selftest `S6savehitch` → CHECK; `S6none` → PASS.
5. **G-N1..N4.** The header documents them (L53-61, L65-67). I2 stale temporaries is info (L657-659). W detail names the paired C1 close flush as the likely cause (L612-616). P2 is strict and documented.
6. **Selftest:** `SELFTEST PASS (70 cases + axis + smoke)`; the err file is empty.

### Conditions

- **G3** (still open): always pass `--expect-fp`. For prewarm1 that is d661042fc0499120.
- **G4** (still open): the kit's new\gameplay-run.ps1 has moved again and is now 9B6F20B7 (was C4C2F585, both unrated). That draft already adds LEGO_NATIVE_PSO_STATS=1 to every candpw1 arm (L369) and creates no `pso-stats.now`. The gates may not read kit PSO runs until the kit delta is rated and installed.
- **G5 (new)**:
  - LEGO_NATIVE_PSO_STATS=1 must be set the same way in **every** arm of candpw1 (C0, C1 and W1). Stats on/off changes the per-frame bookkeeping and the P1 compile source; a mixed set would compare unlike runs.
  - A P10 NODATA CHECK does **not** close code-review C3 for the timed phase. C3 closes only on a P10 PASS with a value for every C0/C1 run.

### Findings

- **G2-N1 (NIT)**: a W1 whose paired C1 is VOID gets c1f = None. With any requeue it then hard-FAILs, while P-gates drop pairs with a VOID member. Failing closed is acceptable; say "C1 VOID" in the detail so the cause is clear.
- **G2-N2 (NIT)**: P10 keeps the **last** "PSO saves:" block. If the process hard-exits before StopPipelineLibrary, there is no exit summary. A `pso-stats.now` request block from mid-run (LogSummary "request", L736 in the repo) would then be used without notice. Suggest recording whether the kept block is the exit block, or requiring it to come after the close-flush line. The kit creates no trigger file (draft 9B6F20B7), so this is note only.
