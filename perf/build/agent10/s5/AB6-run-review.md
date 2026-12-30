# AB6 run review: matrix ab6-20261126-1243 (native6pack vs native4bp, attract-long, warm per-bin PSO)

- Who/when: M10, 2026-11-26 13:40 (static, read-only after END)
- Base: AB6-kit-rating.md D28581F4 (A1-A5, A-N1..N3); AB6-posttools-rating.md C7FEB71F (gates v2 SAFE)

## Files

| File | sha256/16 |
|---|---|
| matrix/ab6-20261126-1243/results.csv | 096B95F4305CDB7C |
| matrix/ab6-20261126-1243/summary.md | EC3F7445C32AC4D4 |
| matrix/ab6-20261126-1243/plan.txt | 56629AD1CBA1CDBD |
| logs/window-ab6-20261126-1243.txt | 55E16552DC0944CC |
| post-ab6/runcheck.txt (M8) | E5D664D4FA291F39 |
| agent12 out/ab6-gates.txt | 52A2286E87118B8E |
| agent12 out/ab6-readout.txt | 8038FC4CD943C87E |
| agent12 out/ab6-readout-noflag.txt | 31BCE5DBF3AC7FDE |
| agent12 out/ab6-confound.txt | 489B0225D11592D8 |

## Verdict

- **Run: VALID.** 10/10 OK; 8/8 scored runs gate PASS (gates v2 `--warm`); 0 excluded.
- **A1-A5: complied.**
- **Wording: CONFIRMED-WITH-CHANGES.** The substance is right; use the changes in "Wording" below.

## A1-A5 compliance

| Cond | Status | Evidence |
|---|---|---|
| A1 | OK | Window log L3: PINS-AB6 193E290B, 19 files checked. Preflight: WinSta0\Default, LogonUI not running. Both bin MANIFESTs = pin (L8, L12). |
| A2 | OK as far as visible | Preflight: no builds or game running. Per-run top nongame processes (confound table) show only MsMpEng ~0.9 cores, svchost, System, agy, vendor telemetry: no compiler, game or dryrun. Nongame 2.46-3.07 cores. |
| A3 | OK | Re-checked by M10 after END: PINS-AB6 19/19 match. native6pack-bin MANIFEST 6D841C1E and native4bp-bin C5181520, each with 8/8 files = MANIFEST sha256. M8 runcheck: every run's exe is the bin's file (nlink 6 / 14), pin ok. |
| A4 | OK | Every scored row has seed_from = an earlier run of the same bin; r1 seeded from its cold run (n6-r1 ← 1243-cold-n6, nat-r1 ← 1247-cold-nat); no cache_cold. The chain is n6: cold→r1→r2→r3→n6U and nat: cold→r1→r2→r3→natU. The caches differ by bin (native-pso.bin n6 AB39DC44… vs nat D777FD3E…), so nothing crossed bins. A-N2's live line is at window log L208 `seed chain: PSO cache from 1243-cold-n6`. All 8 scored game.logs show a warm load: `startup pipelines loaded=256 or 279 compiled=0 failed=0`. |
| A5 | needs the wording below | The scope is a timing A/B of two pinned bins on attract-long only, native frames, bilinear. Uncapped is a single pair in a fixed order. No promotion; N4 is the user's call. |

## Validity notes

1. **Caps applied:** cvar native_fps_limit 60/0 as expected, seen 60/0 (frames_csv). The cap gate PASSes; at cap60 the run is "below cap, GPU-bound" (fps 42.9-45.5).
2. **The cap60 window is about half cap-bound.** The at60 share is 0.49-0.54 in all 6 capped runs, and the capped median frame is 16.87-16.95 ms (that is, the 60 fps cap). So the cap60 fps and median contrast is compressed by the cap. Only the slow half of frames can differ, and the tails (p99, 1 % low) are not resolved either. Uncapped vs cap60 within a bin is +13.9 % (n6) and +18.6 % (nat), which shows how much the cap hides.
3. **Thermal covariate is shared by both arms.** All 8 runs were thermal-limited in the window (share 0.20-0.36, GPU 85-86 C; start temp 72-73 C after the cooldown). n6 had a lower thermal share (0.242 vs 0.292) and a higher clock (+3.9 %, CI crosses 0). Neither is resolved; both are listed as covariates.
4. **Host load:** confound check "not detected" (spread within 1.0 cores / 10 %). n6-r2 carries the info flag nongame_load (3.07 cores; not excluding). The readout with `--exclude-flagged` equals the plain one (0 excluded). MsMpEng ~0.9 cores is present in every run.
5. **PSO warm state was asymmetric in round 2 (NIT R6-N1).**
   - nat-r1 loaded 256 pipelines and saved nothing at close. Its game.log ends `Title terminated` with no `pipeline cache saved` line, whereas n6-r1 saved 23 new (279).
   - So round 2 ran nat-r2 at 256 vs n6-r2 at 279. Round 1, round 3 and uncapped were symmetric (256/256, 279/279, 279/279).
   - The 23 pipelines are probably outside the capped windows. This is inference from timing: the cold runs reached about ff+240 s and never needed them; nat-r1 closed at ff+270 s without reaching them; the capped gate windows end at about launch+234..241 s.
   - Correct M8's "caches stopped growing from r2 on" to "n6 stopped after r1, nat after r2 (nat-r1 saved nothing)".

## Wording

The proposal was "not resolved at cap60 (n=3, CI ±~5 %), uncapped n6 -2.7 % n=1 indicative". Suggested text:

> AB6 (attract-long, native frames, bilinear, warm per-bin PSO cache, pinned bins native6pack 6D841C1E vs native4bp C5181520): **no difference resolved at cap60**. n6/nat mean fps 44.44 vs 43.86, +1.3 %, bootstrap CI −4.7..+3.7 % (paired by round +0.1 %, −4.9..+5.4 %), n = 3 per arm; p99, 1 % low and max are also not resolved. This is not evidence of equivalence: the 60 fps cap binds about half of the window frames (at60 share 0.49-0.54), which compresses the fps contrast. **Uncapped (n = 1 each, fixed order n6U first): n6 −2.7 % fps (50.62 vs 52.02), p99 +9.6 %; indicative only.** A single-run gap of this size is inside the per-run spread of the cap60 runs (nat 42.9..45.5 fps, ~6 %). All runs were thermal-limited (share 0.20-0.36), the host-load confound check found nothing, and the timing deltas may still mix renderer effect with GPU thermals. No promotion; N4 stays with the user.

Changes against the proposal:
1. Quote the real CI (−4.7..+3.7 %) instead of "±~5 %".
2. Add "not equivalence" plus the cap-binding note.
3. Add the uncapped p99 and the fixed order (A-N3).
4. Add the thermal caveat.

## Findings

- **NIT R6-N1:** the round-2 PSO warm-state asymmetry (nat-r1 saved nothing), as in validity note 5. If the A/B is repeated, run one extra warm-up per bin until the saved count stops changing, or check `pipeline cache saved` before the scored rounds.
- **NIT R6-N2:** the thermal limit (85-86 C, share up to 0.36) is the dominant shared covariate. A longer cooldown or a lower start-temperature threshold would make the arms cleaner. Info only.
- **Open from earlier:** A-N1 (CRLF diffs) and A-N3 (rotate or repeat the uncapped pair if the number matters).
