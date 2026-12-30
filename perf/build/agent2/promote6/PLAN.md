# promote6: make native6pack the default native bin (M2 plan, 2026-11-26 13:58)

The USER approved this at 13:48. Source: `build\agent16\pack\native6pack-bin`.
- MANIFEST 6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6
- exe F5816ABE79CAD93673D256615D4CA544F01BD6529A0FF652397D6789513FCA0A
- fp e5c874ca2b87a59d

Evidence: E-run 090939 VALID (0 missing draws); AB6 VALID (no measurable perf difference vs native4bp C5181520).

Status: **PLAN ONLY. Nothing is applied.** `APPLY-PROMOTE6.ps1 -Go` runs only after the Overseer's GO.

## 0. How the previous promotion worked (native4bp, 2026-11-25 17:51)

There was no physical rename. Promotion consisted of:
- (a) M16's `native4bp.py` writing `build\agent16\pack\LATEST-bin.txt` and `LATEST-pack.txt`;
- (b) the Overseer's announcement;
- (c) the kits pinning the bin by path plus MANIFEST sha.

Here is what "the default native bin" means today:

| what | where | today |
|---|---|---|
| LATEST pointers | `build\agent16\pack\LATEST-bin.txt` / `LATEST-pack.txt` (M16) | native4bp-bin / run-20261125-173813 |
| gameplay kit native arm | `build\agent3\gameplay\gameplay-run.ps1` L138-139 + L153 (M3) | pinned `native4bp-bin`, copy `bin-native`, manifest C5181520, fp 39129c4c059be5f0 |
| kit work copy | `build\agent3\gameplay\bin-native` | byte-identical to native4bp-bin (MANIFEST C5181520) |
| timed-run references | `build\agent8\s5\matrix-ab6.json`, `matrix-s5-baseline.json`, `window-ab6.ps1`, `window-s5.ps1` (M8) | native4bp-bin C5181520 |

The older procedure, `build\agent4\repin\REPIN.md` (native4b), worked the same way: pin record, boot check, matrix. If something failed, the bin was parked and never deleted.

> [!IMPORTANT]
> `bin-native` is a cache. On every run, gameplay-run.ps1 `Sync-Copy` (L120-135) re-mirrors the **pinned** dir (L138) into it. If bin-native is swapped while gameplay-run.ps1 still points to native4bp-bin, the next default kit run silently copies native4bp back. The promotion only lasts once M3 re-pins gameplay-run.ps1 (section 2, R1).

## 1. Files and dirs the script changes (old → new)

| # | path | old | new |
|---|---|---|---|
| C1 | `build\agent3\gameplay\bin-native4bp\` (new dir) | (absent) | RENAME of the current bin-native. MANIFEST C518152026695279993085A8497E7B14D318C1DFF54B57F2767670B90A7AA690, exe FA761654D665BC928B9FC82AC5DCE58E25EE2E87BF60ED519CC5480A3012187C. **Backup; never delete.** |
| C2 | `build\agent3\gameplay\bin-native\` | MANIFEST C5181520… (native4bp) | file-by-file copy of native6pack-bin, MANIFEST 6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6 |
| C2a | └ legodimensions.exe | FA761654D665BC92… | F5816ABE79CAD936… |
| C2b | └ legodimensions.map | 493DA6DA… | 21ACBA16… |
| C2c | └ rexruntime.dll 641BD225, rexgpu 9A7CC3F4, amd_fidelityfx 12A50812, Tracy 85044850, Fira C29556A2, wav A7070191 | same | same |
| C3 | `build\agent16\pack\LATEST-bin.txt` | 76D0EFB9F59DD2679735A5857B2D7805F8FE4C0091940E13DE4CC8C0A2AEE82E | 41ECE4DC92A38AD65ED7744560EA870869D1C6D984AE4DCC95EA559EA2C33B22 |
| C4 | `build\agent16\pack\LATEST-pack.txt` | AC7B9053C05BB53A9BD62CF191093F72CE85E9A4253FAE6987992D1C3E75E320 | E4E3079E50008E9EF42329B20816445F9E0A978633D7BAFA3A40712DC13D760E |
| C5 | `build\agent2\promote6\backup\<stamp>\LATEST-*.txt`, `PROMOTED-<stamp>.txt`, `logs\` | (absent) | backup and record (M2's dir) |

New LATEST text: these are the exact lines `native6pack.py` logged as "not written". They use LF, no BOM, and the same format as the current files.
- `LATEST-bin.txt`: `native6pack-bin PASS 08:57:11 MANIFEST=6D841C1E…D9A6 fingerprint=e5c874ca2b87a59d pack=build\agent16\pack\run-20261126-085430`
- `LATEST-pack.txt`: `run-20261126-085430 PASS 08:54:44 containers=148 input=C:\…\build\agent16\dump\pack-input-combined6-20261126-084753`. The pack dir and the input dir both exist.

C3/C4 are M16's files. The Overseer decides whether the script writes them. With `-NoLatest`, the script skips C3/C4/C5-backup and M16 can write them instead.

Never written, in either direction:
- the pinned `native6pack-bin` and `native4bp-bin` (read-only; the script re-checks their MANIFESTs afterwards);
- `bin-native5`, `bin-native6`;
- the repo, plume, snap1/final2, harness, verify-bins.py.

## 2. Re-pins needed afterwards (owners; the script does NOT do these)

| id | owner | file (sha now) | change |
|---|---|---|---|
| R1 | M3 | `build\agent3\gameplay\gameplay-run.ps1` (82EBF1BCE9E64346D1A0381F4A9C58F46138088B68186FA703A60328C587183B) | **Required.** Default native arm: L138 `pinned` → `build\agent16\pack\native6pack-bin` (copy stays `bin-native`); L139 manifest → 6D841C1E…D9A6; L153 default `$nativeFp` → `e5c874ca2b87a59d`. Update the comments at L31/L42. Keep `$wiringFp` at L154; it only matters for dryruns. `-Cand6` is now redundant, so keep it or drop it. A new tr/tag name (e.g. `native6`) is optional. |
| R2 | M3 | `RUN-EXPLORE.cmd` 5800E81B…, `RUN-GAMEPLAY.cmd` B1F4BF65…, `RUN-MANUAL.cmd` 9C4B18D4… | `GPPIN_01=<new gameplay-run.ps1 sha>`, giving new cmd shas. Edit them by replacement, not mkpins regeneration, because mkpins HEAD lacks the noshots line. |
| R3 | Overseer / waiter | waiter GO lines | Use the new RUN-*.cmd shas from R2. |
| R4 | M8 | `build\agent8\s5\matrix-ab6.json` 7A8F71CA, `window-ab6.ps1` 0FCB6FAB (L29-30), `matrix-s5-baseline.json` 57255790 (n4bp60), `window-s5.ps1` 112FD183 (L30), `PINS-AB6.txt` 193E290B, `PINS-S5.txt` BE96CED7 | **Future timed runs only.** If native6pack becomes the reference row, re-pin matrix → window → PINS. The AB6/S5 records stay historical, so nothing changes for past results. (D1 still applies: window-s5 never goes on a command line.) |
| R5 | M16 | `dtime\dtime-run.ps1` 412898CB (L35-36), `natcmp\cmp-run.ps1` 41A3F7BC (L50), `psorows\rows-run.ps1` E59F2C9B (L45-46), `psobin\psobin.py` 853DEE8A (L38/L93) | They pin native4bp as a **fixed comparison reference**. Keep them as they are, unless M16 is told to run them on the promoted bin. |
| R6 | M16 | `pack\native5pack_check.py` F57713CE, `pack\native6pack_check.py` A9D12AA1 (check C3: LATEST-bin 76D0EFB9 / LATEST-pack AC7B9053 "unchanged") | These checks FAIL after C3/C4. That is expected and historical. Re-pin them or mark them superseded. |
| R7 | none | verify-bins (`build\agent2\session3\verify-bins.py` 80FF4C5F…) | No change. It is generic and takes bin dirs as arguments. |
| R8 | none | day launcher `bench\agent5\day\run-day.ps1` | No stored bin pins: it hashes the exe and MANIFEST at start, and L268-271 accepts only `build/agent2/<name>-bin`. To run native6pack there, one more step would make an M2 copy `build\agent2\native6pack-bin` (verify-bins = source). That is not in this plan. |
| R9 | none | M2 RT kit (natives5fsr1p, MANIFEST 15A92E4D) | Unchanged. The user chose bilinear (P6/Q2). |
| R10 | none | `build\agent10\gpchk\*.cmd` | bin-native appears only in comments. |

## 3. Backup

Three backups, none of them deleted:
- `build\agent3\gameplay\bin-native4bp\` is the renamed old work copy. The script checks MANIFEST C5181520 after the rename, and the post verify-bins checks it again.
- `build\agent16\pack\native4bp-bin\` is the authoritative pinned copy. It is untouched and is the source of truth.
- `build\agent2\promote6\backup\<stamp>\LATEST-bin.txt` (76D0EFB9) and `LATEST-pack.txt` (AC7B9053) are sha-checked before anything else is written.

The script refuses to apply if `bin-native4bp` already exists, so it never overwrites it.

## 4. Script `APPLY-PROMOTE6.ps1`

```
powershell -NoProfile -ExecutionPolicy Bypass -File build\agent2\promote6\APPLY-PROMOTE6.ps1             # check only (default)
powershell -NoProfile -ExecutionPolicy Bypass -File build\agent2\promote6\APPLY-PROMOTE6.ps1 -Go         # apply, after GO
... -Rollback            # rollback check
... -Rollback -Go        # rollback
... -NoLatest            # leave LATEST-* alone (both directions)
```

**Guards (exit 3; nothing is written):**
- any `legodimensions` process;
- `perf-notes\WINDOW-HOLD.txt` or `WINDOW-GO.txt`;
- a powershell/cmd running gameplay-run / window-* / run-matrix / run-timing `.ps1` or a `RUN-(GAMEPLAY|EXPLORE|MANUAL|WINDOW|AB6)*.cmd`;
- `gameplay.lock` held;
- day launcher state `running` / `waiting-for-quiet`.

**Pre-checks (exit 2; nothing is written):**
- the verify-bins.py sha;
- the source MANIFEST, exe and fp line;
- the old pinned MANIFEST and exe;
- live bin-native = C5181520;
- no bin-native4bp yet;
- LATEST = old shas;
- the pack run dir exists;
- verify-bins 0 FAIL on source, old and live.

**Apply:**
1. Back up LATEST.
2. Rename bin-native → bin-native4bp and check its MANIFEST.
3. Copy native6pack-bin into a new bin-native, comparing each file's sha256 with the source.
4. Check the new MANIFEST and exe.
5. Write LATEST and check the new shas.
6. Run verify-bins 0 FAIL on 4 dirs, and confirm both pinned MANIFESTs are unchanged.
7. Write the record `PROMOTED-<stamp>.txt`.

If any step fails, the script reverts automatically and exits 4: LATEST is restored, the partial copy is parked as `bin-native-failed-<stamp>`, and bin-native4bp is renamed back to bin-native.

## 5. Rollback

**Scripted.** Run `APPLY-PROMOTE6.ps1 -Rollback` (check), then `-Rollback -Go`. It uses the same guards, then:
1. bin-native (native6) → `bin-native6-parked-<stamp>` (not deleted);
2. bin-native4bp → bin-native, checked as C5181520;
3. LATEST-* restored from the newest `promote6\backup\<stamp>\`, checked as 76D0EFB9 / AC7B9053;
4. verify-bins 0 FAIL.

**Manual,** if the script cannot run. Only with no game running and outside any window:
1. `Rename-Item build\agent3\gameplay\bin-native bin-native6-parked-<stamp>`
2. `Rename-Item build\agent3\gameplay\bin-native4bp bin-native`
3. Copy `promote6\backup\<stamp>\LATEST-*.txt` over `build\agent16\pack\`.
4. `python -B build\agent2\session3\verify-bins.py build\agent3\gameplay\bin-native build\agent16\pack\native4bp-bin` → 0 FAIL, MANIFEST C5181520.

If even bin-native4bp were lost, bin-native can be rebuilt from the pinned `native4bp-bin`: any gameplay-run with the old pin re-mirrors it.

**Owner re-pins:**
- M3 restores gameplay-run.ps1 82EBF1BC… and the three RUN-*.cmd (5800E81B / B1F4BF65 / 9C4B18D4), and the waiter GO lines return to the old cmd shas.
- M8 and M16 revert only what they re-pinned.

## 6. Verification

- **V0 (done, pre-GO).** Sandbox test `test-promote6.py` on fake bins (`promote6\p6test\ws-1..4`) passed **25/25**. Cases: check, apply, apply twice (refused), rollback check, rollback, re-apply, WINDOW-HOLD refusal, kit-lock refusal, corrupt live copy, LATEST verify fail with auto-revert, and `-NoLatest` apply/rollback. Output: `test-promote6-out.txt`.
- **V0b (done, pre-GO).** A real check-mode run passed (`logs\apply-check-20261126-135819.txt`, RESULT: CHECK OK):
  - all guards clear;
  - all pins match;
  - verify-bins 0 FAIL on native6pack-bin / native4bp-bin / bin-native (8 rows each);
  - the new LATEST shas were recomputed independently in Python: 41ECE4DC / E4E3079E.
- **V1 (at GO, by the script).** MANIFEST recompute: bin-native = 6D841C1E, bin-native4bp = C5181520. verify-bins 0 FAIL on 4 dirs. Pinned MANIFESTs unchanged. LATEST = 41ECE4DC / E4E3079E. Record sha reported.
- **V2 (after R1/R2, M3, in a slot; heavy I/O).** Kit dryrun with the new gameplay-run.ps1. Expect Sync-Copy to report `bin-native: 9 files, 0 copied now, all sha256 = source` against native6pack-bin. 0 copied means the APPLY copy already matches.
- **V3 (Overseer-scheduled smoke boot).** Default native arm (RUN-EXPLORE or nativeonly):
  - clean exit;
  - game.log `Native GPU [e5c874ca2b87a59d]`;
  - post `--expect-fp e5c874ca2b87a59d` PASS;
  - 0 missing draws;
  - only the 2 known root AOT misses (A58EBA12 / 93B9F93B);
  - 0 new error/critical lines;
  - verify-bins on bin-native afterwards.
  - The first boot is **cold**, because native-pso-recipes/seed are keyed by fp e5c874ca. Early marks may be late, so don't time this boot.

## 7. Order at GO

1. Confirm no game, no window, a free slot. The Overseer decides on LATEST (script writes them, or `-NoLatest`).
2. M2: `APPLY-PROMOTE6.ps1` (check), then `-Go`, then report the record and log shas (V1).
3. M3: R1 + R2 (new gameplay-run.ps1 and cmd shas); Overseer: R3.
4. M3: V2 dryrun in a slot.
5. Overseer: V3 smoke boot.
6. M8/M16: R4-R6 when needed.
7. On any failure: rollback (section 5), park, never delete.

## Files

| file | sha256 |
|---|---|
| `APPLY-PROMOTE6.ps1` | 114269037AA98AA5AD9839B41510F769087195A5B01F32EC7A033C56376007DD |
| `test-promote6.py` | 5B4744A9BB729C5108F671426CEDFD5C44BCDE55275170992FFF02CA290ED84C |
| `test-promote6-out.txt` | 65D57A01979D04475A8D47D53766913EE2CF43E25B802B0F3463D18D427082E7 |
| `logs\apply-check-20261126-135819.txt` | 060BBE4C1912C6852AB521BC55B49D0D319B4FA7E1B0651D963048F0618D1ED3 |
