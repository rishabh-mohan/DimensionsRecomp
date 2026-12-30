# Rating: M3 PSO seed-switch kit change (prewarm)

M10, 2026-11-26 ~15:12. A static review, plus a read of M3's check output and the heavy shadow dryrun report. I ran nothing myself.

Base: the live kit build\agent3\gameplay\ (gameplay-run.ps1 A7EDD929, RUN-GAMEPLAY D1CD4BB2, RUN-EXPLORE 5E9B523C, RUN-MANUAL 9FFBEFEE). I hashed old\ against live: they match. Design: prewarm-design-review.md BAAF9849, item D10.

## Files (WS\build\agent3\prewarm\)

| File | sha256/16 |
|---|---|
| prewarm.diff | 7A4A9EFDE2FB45F3 |
| new\gameplay-run.ps1 | E8C91EB66C34A307 |
| new\RUN-GAMEPLAY.cmd | B53AE03703EF83A4 |
| new\RUN-EXPLORE.cmd | 1B976165F397E1AD |
| new\RUN-MANUAL.cmd | 791AFD6BBC5E880D |
| check-prewarm.ps1 | 6D1761F7F4CDAF9E |
| check-prewarm-out.txt (CHECK ALL PASS) | C7D186D8D659619D |
| shadow-dryrun.ps1 | 01D400A7941F27E1 |
| shadow-dryrun-report.txt | BD8CA1CBD348569F |
| shadow-D2.txt / D3 / D4 / D5 | 0F2AE2B6 / 6A041CD3 / 3E5B76EC / A49F58DD |

## Verdict

**SAFE-IF**, under conditions K1-K3. No BLOCKER. The OFF path (C0) is unchanged, and **D10 is met**: no pinned or copy bin dir is ever written. There is 1 SHOULD (K-S1, for the analysis tools) and 4 NITs.

## What I checked

### C0 (no PSO word) is unchanged

- The check log shows that applying the diff to old\ gives exactly new\ (`git apply`).
- In the 3 cmds, only GPPIN_01 changes, to the new ps1. RUN-GAMEPLAY.cmd also gains 6 rem lines. All other 24 pins are unchanged.
- Line endings, BOM and ASCII match live. The ps1 has 0 parse errors.
- All 20 existing exit-2 word combos give the same exit code and output in old and new.
- 9 OFF word sets reach the precondition stage with identical output in old and new.
- The run-game arguments and tags for 11 OFF word sets are the same in old and new. `$PsoStage = ''` is set unconditionally, so in C0 `-BinDir` is still the arm copy.
- Shadow dryrun, words `dryrun nativeonly zone`: D2 (old OFF) and D3 (new OFF) both exit 0 with DRY RUN ALL PASS and 318 lines each. The 10 lines that differ are only timestamps the normaliser doesn't strip (the `# verify-bins <date time>` header and the `[watch dry hh:mm:ss.fff] SELFTEST` lines). **C0 is CONFIRMED identical.**
- The 1 refusal note (not on the interactive desktop), the st0 `dumps 1` line and the toypad-tags FAIL lines are the known lines of a hidden dryrun. They appear in old and new alike.

### Word handling

- `pso(seed|warm)=` is parsed case-insensitively and removed from `$words` before the unknown-word check. Only one PSO word is allowed per run.
- A PSO word needs `nativeonly`, and is refused together with xenosonly, manual, explore or dump.
- The source path is checked before the lock and before any file work. It must lie under the WS.
- psoseed: the file must exist and start with the 33-byte `LEGOGPS\x01` header.
- psowarm: the dir must be under `<kit>\runs` and hold both cache files, with no `native-pso-seed\` dir and no subdirs in cache\.
- Section 5 of the check runs 22 refusal combos, all exit 2. The dryrun repeats 12 of them, all exit 2.
- Tags get the suffix s or w (gps-native, gpw-native, gp6s, ...), so a seeded run can never be read as a cold run.

### D10: the per-run stage dir (New-PsoStage, Remove-PsoStage)

- **What it is.** The stage is `<kit>\pso-stage-<stamp>`. It is refused if it already exists. It holds hard links to the flat arm copy's files, with a plain copy as fallback. The arm copy is built by Sync-Copy from the pinned dir and checked by verify-bins first. The PSO files are **plain copies**, each sha256-checked against its source, and the copy is refused if it would overwrite an arm file.
- **Seed and cache isolation.** run-game mirrors the stage into the new run dir with hard links (run-game.ps1 L104-110). The run dir's seed and cache files therefore share storage only with the stage copies, never with the source seed or the psowarm run. The game replaces its cache files by rename and only reads the seed.
- **Exe-dir links.** The links to the arm copy's exe-dir files carry the same exposure as run-game's own mirror today, and verify-bins after the run still covers it. The arm copy's files are Archive-only, not read-only, so `Remove-Item -Force` on the links can't change their attributes.
- **Nothing written to bin dirs.** No PSO line writes into `$arm.copy` or `$arm.pinned` (check section 9).
  - In the dryrun, the run dir holds the staged files with sha = source, and the bin dirs hold no seed or cache (D4/D5).
  - After every shadow dryrun, the shadow bin-native and native6pack-bin hold no seed or cache, and no stage is left behind.
  - Live verify-bins (L45-47) and Sync-Copy fail on any extra file or subdir in a bin dir or the arm copy. So a stray seed or cache would make even a C0 run refuse. **That makes a missing `seed_pso` key a reliable sign of a cold run.**
- **Cleanup.** Remove-PsoStage deletes only `$PsoStage`, a path this run created. It runs in finally, after the dryrun, and when staging fails (that path exits 2). The shadow logs show "PSO stage removed" for D4 and D5.
- **Verdict on D10: satisfied.** The stage is passed as `-BinDir`, but it is a per-run, single-use dir. It is never pinned, never reused (unique stamp, refused if it exists) and never shared with C0.

### Run records

- The `seed_pso` record has mode, arm, cold=false, path, sha256, bytes, header fp, shaders, recipes, fp_expected, warm_from, stage, stage_from, files, and after-run sha/size.
- It is inserted into run.json as text before the final `}`, keeping the BOM, then parsed back. On a parse failure the original bytes are restored and the record goes to seed_pso.json (check sections 8 and 110-113).
- The kit log gets a PSO_SEED line, and LATEST.txt gets ` psoseed` / ` psowarm`.
- Shadow D4 (C1): 9 links, the seed is staged as EB077F70 and recorded. D5 (W1): seed + recipes + library (C963198F) staged and recorded.
- **fp mismatch is only logged.** I accept that: option A has the game accept a seed with a different fp, and the record keeps both `fp` and `fp_expected`, so gates and readouts can classify the run (see K1).

## Conditions

- **K1. The native arm must be re-pinned to the prewarm bin first.** That re-pin is M2's build from prewarm 0973BC76, with a new MANIFEST and fp, and it needs its own rating. Only after it does a psoseed/psowarm run count as the pre-warm A/B. Until then the native arm is native6pack (old code). That build already reads `native-pso-seed.bin` strictly and prepares it synchronously at startup (stage\a pipeline_library.cpp L152, L259-270). So a C1 run on the current pin measures **the old synchronous seed prepare**, not the background workers, and must be labelled so. After the re-pin, the CA83F45E seed (fp e5c874ca) is foreign, and C1 should log the mismatch line (design C5).
- **K2.** Fix K-S1 before s5_gates or the S5 readout read any PSO run.
- **K3.** Install the usual way, under an Overseer GO: pinned install with old = live checked first, then hash the live files afterwards and compare with E8C91EB6 / B53AE037 / 1B976165 / 791AFD6B. Each real C1/W1 run's kit log must show the PSO stage line, "seed_pso recorded" and "PSO stage removed".

## Findings

- **K-S1 (SHOULD, analysis side).** In PSO runs, run.json `bin_dir` is the deleted stage path (`pso-stage-<stamp>`). The real dir is only in `seed_pso.stage_from`. gameplay_post.py doesn't read bin_dir, but s5_gates.py does in three places:
  - L160 detects the renderer by `'native' in bin_dir`. The stage name lacks 'native', so detection falls back to the frame data.
  - L606 groups arms by `basename(bin_dir)`, so every PSO run would form its own arm.
  - L259-262 compare the seed source's bin with the run's bin, so the comparison would FLAG.

  Cheapest fix, on the kit side: make the stage `<kit>\pso-stage-<stamp>\<arm copy name>` (for example `...\bin-native`), so `basename(bin_dir)` keeps today's value. Otherwise, make the gates prefer `seed_pso.stage_from`.
- **K-N1.** If the run is hard-killed (console closed), finally doesn't run and the stage stays behind. That is harmless: it is only hard links, never reused, and doesn't count as a bin dir. Still, the next run or dryrun could report stale `pso-stage-*` dirs.
- **K-N2.** W1 also stages the C1 run's seed, so a W1 boot means "library + recipes + seed", where nearly every seed job should come out skipped_stored. That matches the design; reports should say so.
- **K-N3.** run.json gets a `seed_pso` key added after run-game exits, and the PSO_SEED line carries absolute paths, as the existing run.json keys already do. Anything that hashes run.json must hash it after the arm, which the post already does.
- **K-N4.** The check output and the dryrun logs show absolute user paths. They are local logs, so nothing needs to change; just don't quote them into shared ratings.
