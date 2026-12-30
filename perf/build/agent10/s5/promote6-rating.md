# promote6 rating: native6pack-bin → default native bin (APPLY-PROMOTE6.ps1)

- Who/when: M10, 2026-11-26 14:03 (static, read-only; I ran nothing from promote6)
- Base: the user approved the promotion at 13:48 (per the Overseer). Evidence: E-run 090939 VALID (E-run-090939-review DA29A2B9); AB6 VALID, no difference resolved (AB6-run-review 3D51C8A8).

## Files

| File (build/agent2/promote6/) | sha256/16 | Tie |
|---|---|---|
| PLAN.md | FE38F14312BEC93F | = announced |
| APPLY-PROMOTE6.ps1 | 114269037AA98AA5 | = announced = "script sha256" line in the check log |
| test-promote6.py | 5B4744A9BB729C51 | = announced |
| test-promote6-out.txt | 65D57A01979D0447 | 25/25 PASS |
| logs/apply-check-20261126-135819.txt | 060BBE4C1912C685 | RESULT: CHECK OK |

Pins in the script, checked by M10 against disk:

| Item | Script | Disk / M10 recompute |
|---|---|---|
| native6pack-bin MANIFEST | 6D841C1E… | 6D841C1E… (8/8 files = MANIFEST, checked 13:39) |
| native6pack-bin exe | F5816ABE… | F5816ABE… |
| native4bp-bin MANIFEST / exe | C5181520… / FA761654… | same |
| live bin-native MANIFEST / exe | expects C5181520 | C5181520 / FA761654; 9 files, no subdirs |
| LATEST-bin / LATEST-pack (old) | 76D0EFB9 / AC7B9053 | same |
| LATEST new text | 41ECE4DC / E4E3079E | recomputed by M10 from the script's literal lines (UTF-8, no BOM, LF): 41ECE4DC / E4E3079E |
| verify-bins.py | 80FF4C5F | 80FF4C5F |
| pack run-20261126-085430, input pack-input-combined6-20261126-084753 | must exist | both exist |
| bin-native4bp | must not exist | absent (gameplay dir has bin-native, bin-native5, bin-native6) |

## Verdict

**SAFE-IF** (conditions P1-P5 below).

## What I checked

1. **Hash ties:** see the tables above. The sandbox copy (p6test/ws-1, 831AD58D) differs from the rated script only in the 7 pin constants (SRC_MF, SRC_EXE, OLD_MF, OLD_EXE, LBIN_OLD, LPACK_OLD, LBIN_NEW), as test-promote6.py L2 says. The tested logic is therefore the rated logic.
2. **Refusals (exit 3, before any write):**
   - a `legodimensions` process;
   - perf-notes WINDOW-HOLD or WINDOW-GO (both absent now);
   - a powershell/pwsh/cmd running `-File …gameplay-run|window-*|run-matrix|run-timing.ps1` or `RUN-(GAMEPLAY|EXPLORE|MANUAL|WINDOW|AB6)*.cmd`;
   - gameplay.lock held (probed by an exclusive open);
   - day launcher `running` or `waiting-for-quiet` (now: `ended`).

   Pre-check failures exit 2 with nothing written except the log, including the case where bin-native4bp already exists.
3. **No deletes:** the script has no Remove-Item, rmdir or Delete. The only writes are:
   - the rename bin-native → bin-native4bp;
   - a new bin-native dir;
   - LATEST-* (WriteAllText, or a Copy-Item -Force restore from the sha-checked backup);
   - the backup dir, logs and PROMOTED record under promote6.

   A failed copy is parked as `bin-native-failed-<stamp>`; a rolled-back native6 copy is parked as `bin-native6-parked-<stamp>`. Neither name collides with the existing bin-native6.
4. **Pinned sources are only read:**
   - native6pack-bin and native4bp-bin are read by FH, Copy-Item (source side) and verify-bins only;
   - the post step re-checks both MANIFEST shas and throws (auto-revert) if either changed;
   - the source must have no subdirs.

   The kit's old run dirs hardlink to bin-native's files. A rename does not touch those inodes, and the new bin-native is made of fresh copies.
5. **Apply order and auto-revert:**
   - order: LATEST backup (sha-checked) → rename → per-file copy with sha = source → new MANIFEST and exe check → LATEST write with sha check → verify-bins on 4 dirs → pinned MANIFESTs unchanged → record;
   - any throw: restore LATEST if it was written, park the partial copy, move bin-native4bp back, exit 4;
   - the test covers the LATEST write-verify failure: bin-native back to native4bp, LATEST restored, partial copy parked.
6. **Rollback completeness:**
   - pre-check: bin-native4bp = C5181520, bin-native = 6D841C1E, and the newest backup's LATEST = the old shas;
   - then: park native6 → rename bin-native4bp back → MANIFEST = C5181520 → restore LATEST with sha check → verify-bins;
   - the test covers rollback, re-apply after rollback, and the -NoLatest pair;
   - PLAN §5 has manual steps for a partial failure, plus the owner re-pin reverts (M3 82EBF1BC / 5800E81B / B1F4BF65 / 9C4B18D4).
7. **Check log 060BBE4C:**
   - guards clear;
   - all 3 MANIFESTs = pin;
   - verify-bins 0 FAIL on 3 dirs (8 rows each);
   - the PLAN lines show the 9-file copy and the two exact LATEST lines.

## Conditions

- **P1:** M2 runs check, then `-Go`, with this exact script (the log's `script sha256` line must read 11426903…), in a free slot: no game, window, kit run or dryrun. The Overseer confirms whether LATEST is written by the script (approved) or `-NoLatest` is used.
- **P2: no gameplay kit run of any kind (RUN-GAMEPLAY/EXPLORE/MANUAL, dryruns included) between `-Go` and M3's re-pinned gameplay-run.ps1 + RUN-*.cmd being installed and rated (R1/R2).** Otherwise Sync-Copy re-mirrors native4bp-bin into bin-native, which silently undoes the promotion and makes the rollback pre-check refuse (bin-native ≠ 6D841C1E). Any waiter that could launch a kit must be held until then. The reverse applies after a rollback: the kit pins must return before the next kit run.
- **P3:** M2 reports V1 verbatim:
  - the PROMOTED record and apply log shas;
  - bin-native MANIFEST 6D841C1E, bin-native4bp C5181520, both pinned MANIFESTs unchanged;
  - LATEST 41ECE4DC / E4E3079E;
  - verify-bins 0 FAIL on 4 dirs;
  - RESULT: APPLY OK, exit 0.

  Any exit 4: stop and report the log; no second -Go until it has been reviewed.
- **P4:** keep bin-native4bp, the promote6 backup dir and any parked dirs (never delete) until the user decides otherwise. Rollback only via `-Rollback` (check) then `-Rollback -Go`, or the PLAN §5 manual steps.
- **P5:** V3's first native6 boot is cold (recipes and seed are keyed by fp e5c874ca). Don't time it or use it as perf evidence; it is a smoke boot only (clean exit, `--expect-fp e5c874ca2b87a59d`, 0 missing draws, verify-bins after).

## Findings

- **NIT PR-N1:** the sandbox test covers the WINDOW-HOLD and kit-lock refusals, but not the game-process or kit-shell refusals. Both are simple, statically correct checks.
- **NIT PR-N2:** a rollback failure part-way (after step 1) has no auto-undo. The script logs the state and points to PLAN §5, which is acceptable because both dirs are only renamed.
- **NIT PR-N3:** the guards are a point-in-time check (TOCTOU of a few seconds before the rename). P1's free slot covers this.
- **Info:** LATEST-pack.txt keeps an absolute WS path, the same format as the current file. That is M16's existing convention, not a new leak.
