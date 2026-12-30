# Prewarm kit final bundle review (candpw1 pin)

M10, 2026-11-26 15:52. Delta on top of my kit review prewarm-kit-review.md (E8344F8C) and the gates reviews; the Overseer asked me to focus on the pin delta, PSO_STATS and the candpw1 refusals.

## Base

- Earlier draft: new\gameplay-run.ps1 9B6F20B7 (51211 B, pins empty), already pre-read for the candpw1 arm.
- M2's BUILT for prewarm1 rev c: BUILT-20261126-154548.txt 235BC2AD, VERDICT PASS. My B6/RC2 cross-check CONFIRMED it.
- Live kit (old\): gameplay-run.ps1 A7EDD929, RUN-GAMEPLAY D1CD4BB2, RUN-EXPLORE 5E9B523C, RUN-MANUAL 9FFBEFEE.

## Files

| File (build\agent3\prewarm\ unless noted) | sha256 |
|---|---|
| new\gameplay-run.ps1 | 505EA89A1534DB502D50836B6D2F95ADAFA39BC2741992E00B68ACF053FD63AA |
| new\RUN-GAMEPLAY.cmd | 092B0648B8E0FCCE79ADCCE5A27EBC8CC57B362088B332D12B6A86C72C4D8143 |
| new\RUN-EXPLORE.cmd | B26D56EA652263EEC83E15E43FAA194E90DE402EFA817654A46F3E33DA0D23FA |
| new\RUN-MANUAL.cmd | 9714AD1C36BCEAAD3F481EE3F302A8EE51DAD8B366406D7AD0AB891D9ABA3D0C |
| prewarm.diff | 4C6B8FBE6A38F3E4D96A3FA2CFEBF67CC94932E131CFC9FED9B2945CCB415228 |
| install-prewarm.ps1 | 14094119099B3F1F4582FF3B273F9732D3B984F466D93594FDDE485A5C22B803 |
| check-prewarm.ps1 | F1E499E83010DCD20495B5D9ECDBB85DE10535BD7B12709BC269CD3E350A81E9 |
| check-prewarm-out.txt | 722109F525721BA12421C5DC994BD642164C063A2DD7E1031217C6AFD6D835C4 |
| build\agent2\prewarm1-bin\MANIFEST.txt | 59862A3824CAB2DF8A8222BDEEBCA823694C67356BA4766FDEC2F5B475D39CC5 |
| build\agent2\prewarm1-bin\legodimensions.exe | FE3DA7420A6A00FDFC7F1A7FD1D7B7187AB415AE0A44E01D65C88F0436A1520D |

## Verdict

**SAFE-IF**, and the install is **GO-OK**. The verdict and GO-OK were sent to the Overseer at 15:51, before this file was written.

## What I checked

1. **Pin delta.**
   - L115 sets `$Pw1Manifest`, `$Pw1Exe` and `$Pw1Fp`. I compared them with a regex on the full value against Get-FileHash of prewarm1-bin\MANIFEST.txt and legodimensions.exe on disk: both match. `$Pw1Fp` = d661042fc0499120, which matches BUILT L5 "fingerprint d661042fc0499120".
   - The file grew from 51211 B to 51355 B. The +144 B are exactly the three pin values (64 + 64 + 16).
   - All candpw1 line numbers are unchanged from the draft: L89-90, 115-119, 210-216, 223, 240-244, 359-360, 369, 449-453 and 550. The pin line is the only change.
   - CR count is 0.
2. **Refusals (exit 2, before the lock).**
   - L116: with cand5 or cand6.
   - L117: with manual, explore or dump.
   - L118: without nativeonly, or with xenosonly.
   - L119: unpinned.
   - L237-238: MANIFEST is not the pin; verify-bins fails.
   - L240-244: "candpw1 exe is not the pin".
   - check-prewarm §5b checks all 7 word combos exit 2, with identical output for the unpinned and pinned copies. It also checks the 3 unpinned runs give the "not pinned yet" text, and that the 3 pinned runs print the CANDPW1 line and the PSO line / stage leaf.
3. **PSO_STATS.**
   - It has 2 code lines, both under `if ($CandPw1)`: the L369 `-Env` add and the L223 CANDPW1 log line.
   - The L369 add sits inside `if ($arm.trace)`. The native arm (L198) has `trace = $true`, so every candpw1 run gets it: C0, C1 and W1.
   - check-prewarm §7 evaluates the plans: for pso '', 'seed' and 'warm', each candpw1 plan equals the cand6 plan with -BinDir set to bin-nativepw1 (or pso-stage-<stamp>\bin-nativepw1), trace-nativepw1, tag gppw1/gppw1s/gppw1w-native, and LEGO_NATIVE_PSO_STATS=1 exactly once.
   - PW-S1 holds: the PREPARE/WARM thread vars are set nowhere.
4. **Arm wiring.**
   - pinned = build\agent2\prewarm1-bin; copy = kit bin-nativepw1, so bin-native is not touched.
   - The real-run post (L466) uses `--expect-fp $nativeFp`, where `$nativeFp` = `$Pw1Fp` for candpw1 (L216).
   - The dryrun wiring stand-in keeps `$wiringFp` 39129c4c (L217, L428). That is correct: it tests M16's smoke run, not the candidate.
   - The stage is per run: pso-stage-<stamp>\<copy leaf> (L353, K-S1). Remove-PsoStage deletes only pso-stage-* (L319-322).
5. **check-prewarm-out 722109F5.**
   - 130 `ok` lines, 0 `FAIL`, CHECK ALL PASS.
   - It confirms old\ = live, and that old\ + prewarm.diff applies byte-true to new\.
   - Formats and parse are clean, with 0 parse errors.
   - The 3 cmds keep 25 pins each; only GPPIN_01 changes, to 505EA89A.
   - All 20 old exit-2 combos give identical output.
   - The OFF word sets give output identical to old.
   - The installer table has oldSha = live and newSha = bundle, with -Rollback, the game/RUN/GO gates and a final hash check.
   - I did not re-run check-prewarm. I read its output and grepped the code it checks.
6. **Installer.** install-prewarm.ps1 L13-16 pins oldSha to the live 4 shas and newSha to the bundle's 4 shas. L7 records the candpw1 pins.

## Conditions

1. **K-F1:** After install, the live `dryrun nativeonly zone candpw1 psoseed=<seed>` must end in DRY RUN ALL PASS with 0 refusal notes. It must log "candpw1 pinned exe sha256 FE3DA742... = pin", MANIFEST "= pin", verify-bins exit 0 for prewarm1-bin, and the C1 PSO line with the seed fp = d661042fc0499120. This is the first time the pin-equal path runs: in check-prewarm §5b the pinned test copies stop at "FAIL missing".
2. **K-F2:** Check the installed kit hashes against the bundle (the installer's final hash check). If anything fails, roll back with `install-prewarm.ps1 -Rollback` to A7EDD929/D1CD4BB2/5E9B523C/9FFBEFEE.
3. G3 and G5 hold as the Overseer accepted them. P10 needs PSO_STATS present in the run logs (G2).
4. Keep the earlier kit conditions K1-K3 and K-S1 from E8344F8C, with the pin part of K1 now met.

## Findings

- **NIT K-F-N1:** 'candpw1 nativeonly zone dump' is refused by the dump rule, not the candpw1 rule. It still exits 2 before the lock, so this is fine.
- **NIT K-F-N2:** The first check-prewarm run had 3 §7 fails from a regex bug in the check itself. The Overseer says the check was fixed with no bundle change. I verified only the final output 722109F5 and the current check-prewarm.ps1 F1E499E8.
