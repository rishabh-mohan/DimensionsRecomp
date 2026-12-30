# promote6 V3 review: cold smoke boot on promoted bin-native (native6pack)

- Who/when: M10, 2026-11-26 ~14:28 (read-only, after waiter END)
- Base: re-pin installed (live gameplay-run.ps1 A7EDD929); the V2 dryrun 95356F06 is CONFIRMED. Waiter RUN 14:10:22 -> END 14:25:34, exit 0.
- Run: WS\build\agent3\gameplay\runs\20261126-141029-gp-native (nativeonly zone, Default desktop, functional, untimed)

## Files

| File | sha256/16 |
|---|---|
| logs\gameplay-20261126-141023.txt (kit log, 155 lines) | C790829236937C19 |
| post\gameplay-20261126-141023.txt (post, 103 lines) | 49F0787330831336 |
| post\SHA256SUMS-20261126-141023.txt | C4C4712648A7BB66 |
| run dir MANIFEST.txt | 6D841C1E7D03B8A4 |

## Verdict

RP3 is CONFIRMED (GO-OK). The promoted bin-native boots cold and clean on native6pack. I need nothing from M16's proof5_post for this check.

## What I checked

| Item | Evidence | Result |
|---|---|---|
| Pin before the run | kit L6 `native pinned MANIFEST sha256 6D841C1E7D03B8A4 = pin`; L8 native6pack-bin 8/8, 0 FAIL | OK |
| Sync-Copy | kit L13 `bin-native: 9 files, 0 copied now, all sha256 = source`; L15 bin-native 8/8, 0 FAIL, MANIFEST 6D841C1E | OK |
| fp / --expect-fp | game.log L44 `Native GPU [e5c874ca2b87a59d]`; post `PASS native fingerprint: e5c874ca2b87a59d (expected e5c874ca2b87a59d)` | OK |
| Missing draws | post `0 events in 0 of 37515 frames` (whole-run native trace) | OK |
| AOT misses | game.log L47-48 only, hash=0xA58EBA123EFB541C and 0x93B9F93B535E7CCA (both the known pair) | OK |
| Errors | kit L32 `151 warnings, 0 errors, 0 critical; 0 MISSING-FUNCTION`. The post lists the same 9 warning types as E 090939 (150 lines). The only count change is `completion callback GPU wait` x3 vs x2, which is benign | OK, nothing new |
| Exit | `exit 0x00000000 early False close wm_close 1.23 s wer False crash 0 dumps 0`; steps 302/302 stopped_by_script; run-game, sidecar, holdwatch, watcher and post all exit 0 | OK |
| Cold | run.json `seed_xenos: null`; game.log L30 `no startup pipeline recipes yet`; the cache filled during the run (first save at L500: 13 new pipelines) | OK, cold |
| Route | long waits 10/10; toypad LOAD 9 REMOVE 6, game saw 3 added; 57 screenshots; RESULT: PASS | OK |

### Bins after the run

I recomputed each file sha against its own MANIFEST rows (scratch v3verify.ps1, Get-FileHash):

| Dir | MANIFEST | Rows | FAIL | exe |
|---|---|---|---|---|
| run dir 20261126-141029-gp-native | 6D841C1E | 8 | 0 | F5816ABE |
| gameplay\bin-native | 6D841C1E | 8 | 0 | F5816ABE |
| gameplay\bin-native4bp | C5181520 | 8 | 0 | FA761654 |
| agent16\pack\native6pack-bin | 6D841C1E | 8 | 0 | F5816ABE |
| agent16\pack\native4bp-bin | C5181520 | 8 | 0 | FA761654 |

## Conditions

- None left for RP3. Promote6 P2 and re-pin RP4 are now satisfied (RP1-RP3 all pass).
- Rollback stays a paired action: `install-promote6.ps1 -Rollback` together with `APPLY-PROMOTE6.ps1 -Rollback -Go`.

## Findings

- V3-N1 (NIT): in-level fps (median 46.0, p1 11.3) and the 181 stalls over 100 ms are functional-run numbers. They come from a cold first boot with the PSO cache filling, and thermals reached 86 C max. They are not perf evidence.
- V3-N2 (NIT): the run dir's cache\ now holds a native6pack cache (native-pso.bin 3271564 B, recipes 9799137 B, saved 14:24:14) keyed to fp e5c874ca. I did not check bin-native\cache. Any later cold-boot run must again start from an empty cache dir, which is what this run did.
