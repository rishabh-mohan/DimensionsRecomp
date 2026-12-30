# promote6 re-pin rating (M3: gameplay-run.ps1 + RUN-*.cmd -> native6pack)

- Who/when: M10, 2026-11-26 ~14:07 (static, read-only)
- Base: live gameplay-run.ps1 82EBF1BC, RUN-GAMEPLAY B1F4BF65, RUN-EXPLORE 5800E81B, RUN-MANUAL 9C4B18D4 (= promote6\old\). The M2 swap is done: bin-native 6D841C1E, bin-native4bp C5181520, LATEST 41ECE4DC / E4E3079E (record D7A964CD).

## Files (WS\build\agent3\gameplay\promote6\)

| File | sha256/16 |
|---|---|
| new\gameplay-run.ps1 | A7EDD929CD712BAF |
| new\RUN-GAMEPLAY.cmd | D1CD4BB250FF966A |
| new\RUN-EXPLORE.cmd | 5E9B523CE614CF56 |
| new\RUN-MANUAL.cmd | 9FFBEFEED13F14D6 |
| promote6.diff | A8D1A21EC6F38CB9 |
| install-promote6.ps1 | 6E79A795E167FDB1 |
| check-promote6.ps1 | FB06EF09D88235E2 |
| check-promote6-out.txt | 8EA019910BC63861 |

All match the announcement.

## Verdict

SAFE-IF (RP1-RP4). The change is minimal and correct. `$wiringFp` 39129c4c staying unchanged is right.

## What I checked

- Diff scope (my own line diff old -> new):
  - ps1: 5 lines. The L31 and L42 comments; L138-139 pinned dir / manifest -> native6pack-bin / 6D841C1E; L153 `$nativeFp` default -> e5c874ca2b87a59d.
  - Each cmd: 2 lines, the rem L2 text and GPPIN_01 -> A7EDD929.
  - No other native4bp / C5181520 / 39129c4c mentions are left in the cmds.
- The pins agree with native6pack-bin: MANIFEST 6D841C1E, fp e5c874ca2b87a59d. They are also the same as the promoted bin-native.
- `$wiringFp` (L154) = 39129c4c is correct. It is used only at L268, in the dryrun wiring self-test against build\agent16\smoke4bp. That game.log shows `Native GPU [39129c4c059be5f0]`, so it is a native4bp run. Changing the value would break the self-test. It is not a run pin.
- check-promote6-out (CHECK ALL PASS):
  - old + diff applies to new for all 4 files;
  - line endings match live (ps1 LF, cmds CRLF), no BOM;
  - PS parse: 0 errors;
  - 25 pins, 0 mismatches;
  - plans: default, nativeonly zone, explore and manual -> native6pack-bin | bin-native | 6D841C1E | e5c874ca;
  - cand5 and cand6 are unchanged (cand6 -> bin-native6).
- install-promote6.ps1:
  - Gate, exit 4 on refusal: game process; kit processes (ps/cmd/python, including sidecars and watch); a waiter RUN without END in s5wait\status.txt; a non-empty pending GO.txt. The gate runs again right before the copy.
  - Checks before the copy: live and source sha checks, then a backup-<stamp>.
  - Checks after the copy: hash verify; 3x `RUN-*.cmd pincheck`; PS parse; tamper test (append 1 B to the live ps1, expect exit 3, restore from new\, expect pincheck 0).
  - Any failure restores old\ and exits 1. Nothing is deleted.
- Waiter state now: last line `13:34:23 END RUN-AB6.cmd exit=0`, and GO.txt is absent, so the gate would pass.

## Conditions

- RP1: install only via install-promote6.ps1 -> INSTALL OK. Report the final live shas (= new: A7EDD929 / D1CD4BB2 / 5E9B523C / 9FFBEFEE).
- RP2: V2 `RUN-GAMEPLAY dryrun nativeonly zone` via the waiter. Expect all of the following:
  - the CAND-less native line reads native6pack-bin 6D841C1E;
  - Sync-Copy reports `bin-native: 9 files, 0 copied`, with every sha equal to its source;
  - verify-bins: 0 FAIL;
  - wiring self-test PASS (39129c4c vs smoke4bp);
  - DRY RUN ALL PASS.
- RP3: V3 cold smoke boot, untimed. Expect:
  - a clean exit;
  - game.log `Native GPU [e5c874ca2b87a59d]` and post `--expect-fp` PASS;
  - 0 missing draws;
  - only the known AOT misses A58EBA12 / 93B9F93B;
  - no new error or critical lines;
  - verify-bins clean afterwards.
- RP4: promote6 P2 (no kit run between the swap and the re-pin) stays in force until RP1 and RP2 pass. Rollback means doing both `install-promote6.ps1 -Rollback` and `APPLY-PROMOTE6.ps1 -Rollback -Go`, never just one of them.

## Findings

- RP-N1 (NIT): the default tag gp-native / trace-native-<stamp> now means native6pack, while older dirs with the same tag are native4bp. Analyses must key on the run dir's MANIFEST / fp, not on the tag.
- RP-N2 (NIT): after L153, the `$nativeFp` elseif branch is redundant (cosmetic).
- RP-N3 (NIT): -Rollback mode has no auto-restore if one of its own checks fails. A manual copy from backup-<stamp> is the fallback.
- RP-N4 (NIT): the tamper test briefly modifies the live ps1. This is acceptable only because it runs under the gate (no kit, game or waiter run).
