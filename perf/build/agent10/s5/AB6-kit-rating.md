# AB6 timed A/B kit rating (M8)

- Who/when: M10, 2026-11-26 ~12:43
- Base: rated S5 window kit (run-matrix.ps1 8D647918, window-s5.ps1 112FD183, RUN-WINDOW-S5.cmd 2B22FD00); window 20261125-1804 as reference behaviour

## Files (WS\build\agent8\s5)

| File | sha256/16 |
|---|---|
| RUN-AB6.cmd | 5D5A1342B496F1EF |
| PINS-AB6.txt (19 files) | 193E290BB03E8A12 |
| window-ab6.ps1 | 0FCB6FABE3B06DD4 |
| ab6-run-matrix.ps1 | C4C70700E1BDA19D |
| matrix-ab6.json | 7A8F71CA6FF14D23 |
| ab6-run-matrix.diff | 5C3E2E78643726A1 |
| window-ab6.diff | E89F1850E5776F6F |
| SHA256SUMS-AB6.txt | 2E27C8C24A7AC4AE |
| logs\window-ab6-dryrun-20261126-1236.txt | 1C4E8D6DC55DC5E6 |

## Verdict

SAFE-IF (conditions A1-A5). There are no BLOCKERs. The kit is a narrow copy of the rated S5 runner, and its new seed path writes only inside each new run dir.

## What I checked (Overseer items 1-8)

1. **Hashes:** all 9 files match on disk. SHA256SUMS-AB6 lists the same values. All 19 PINS-AB6 entries were recomputed at 12:41 with 0 mismatches. RUN-AB6.cmd embeds PINS sha 193E290B and refuses with exit 3 on a mismatch, a missing file or fewer than 19 entries. window-ab6.ps1 repeats the per-file check.
2. **Diff scope:** I used `git diff --no-index` on the real files as the authority.
   - ab6-run-matrix.ps1 is +43/-6 against run-matrix.ps1 8D647918. The changes are only: a header comment; `measure_s`, `last` and `seed_chain` added to ArmKeys with bool/number checks; `measure_s > 0`; a rule against `seed_chain` together with `seed_cache`; the extra 'last' rounds in Build-Plan, with rep/tag numbered within those rounds; two plan-text lines; and the seed_chain source pick plus the `cache_cold` note.
   - Per-arm `measure_s` was already honoured by Get-Val (arm, then top level), in both Get-RunEstimate and the run splat; only the key whitelist changed.
   - window-ab6.ps1 against window-s5.ps1 changes only names, pins (native6pack added; devfinal2 and nativefinal2 dropped), the matrix and runner paths, the new toml-equality precheck, the `ab6-` out-dir prefix and log wording.
   - The provided .diff files are CRLF while both sources are LF, so `git apply` on them fails. Apart from the path headers, their content equals the true diff (NIT A-N1).
3. **seed_chain:**
   - The source is picked only from this matrix's own `$rows`. It must be an arm whose `bin_abs` equals this arm's bin (case-folded), with status OK or PROFILE, a run_dir, and both `cache\native-pso.bin` and `cache\native-pso-recipes.bin` present. The latest such row wins, so caches never cross bins.
   - run-timing.ps1 (pinned 72B8C69C) copies exactly those two names into `<new run dir>\cache`, which it creates; the run dir is also the exe dir.
   - New-RunDir hardlinks only exe/dll/map. The pinned bins contain no `cache\` dir, so the cache copy can't land on a hardlinked inode, and nothing writes into the bin dirs.
   - With no source, the run is unseeded and gets the note `cache_cold: ...`. If a source file vanished, run-timing exits 1 before launch (NOT STARTED) and the matrix continues.
   - Evidence that a seeded native boot is safe: agent16 psorows `20261126-005859-w-ref-t1` (native4bp) logged `startup pipelines loaded=285 compiled=0 failed=0 ... elapsed_ms=121`, under 0.2 s before D3D12 ready. In 1804 every native run wrote both files (0.5-2.9 MB), so the chain will have sources.
4. **Toml:**
   - All 4 arms carry `toml present_effect='bilinear'`.
   - Harness toml B763DABB differs from perf-bilinear FA47B1E3 only in `present_effect = 'fsr'` versus `'bilinear'` (my git diff).
   - Write-RunToml replaces the existing line and sets user_data_root per run. The window precheck compares the toml after both substitutions, ignoring user_data_root, and refuses on a difference. The dryrun reports `== perf-bilinear.toml`.
   - The cap goes through the `native_fps_limit` cvar, not the toml. 1804 natU showed cap_seen 0 and 99-114 fps with the same harness `framerate_limit = 60`, so the uncapped arms really are uncapped.
5. **Pins:** native6pack-bin is pinned at 6D841C1E and native4bp-bin at C5181520. In the dryrun, verify-bins reports 0 FAIL on both and both MANIFESTs `= pin`.
6. **Out dir and S5 files:** the out dir is `matrix\ab6-<yyyyMMdd-HHmm>`, and the runner adds a `-N` suffix if it already exists, so it is always new. Only `20261125-1804` exists now. The rated S5 files (run-matrix.ps1 8D647918, window-s5.ps1 112FD183, RUN-WINDOW-S5.cmd 2B22FD00, PINS-S5 BE96CED7, matrix-s5-baseline 57255790) are untouched, with mtimes from 11-25.
7. **Budget:**
   - Per-run estimate: warm capped 12+90+180+5+10+45 = 342 s; cold 25+60+180+5+10+45 = 325 s; uncapped 12+90+230+5+10+45 = 392 s; plus post.
   - 6 × 342 + 2 × 325 + 2 × 392 = 3486 s, about 58 min plus post, which matches the plan's 59 min ending around 13:35 from 12:36.
   - Realistic worst case: if every cooldown hits its 60 s timeout instead of the 45 s estimate, that adds 2.5 min, giving about 61.5 min. 1804 boots took 4-9 s against the 12 s estimate.
   - Every wait is bounded:
     - boot is capped at 240 s (NO FIRST FRAME, then the run is not OK and the matrix moves on);
     - close sends WM_CLOSE, then kills after 60 s;
     - cooldown times out at 60 s with a flag;
     - the window length is fixed.
   - Only repeated boot or close failures could push it past 62 min, and each costs at most about 5 min.
8. **Forbidden actions:** grep over all kit scripts and the pinned helpers found no registry writes, Defender, powercfg, netsh, web clients, shutdown, schtasks or break_on_error. The only HKCU access is a read of the screensaver setting, inherited from the rated runner.

## Conditions

- A1: start only through `RUN-AB6.cmd` (the pin check) on the visible Default desktop. A hidden-desktop refusal must not be bypassed (no `allowhidden`).
- A2: exclusive window. No builds, game runs, dryruns or heavy I/O by any agent until WINDOW-AB6 DONE. The waiter stop_at of 23:30 is fine.
- A3: no edits to any of the 19 pinned files or the two bins before or during the run.
- A4: in the readout, every scored row must show `seed_from` pointing at a run of the same bin, or the `cache_cold` note. Any cross-bin seed_from, or a scored row without either, invalidates that row. r1 of each arm should seed from its cold run.
- A5: scope. The result is a timing A/B of two pinned bins on attract-long only. n6U/natU are a single pair in a fixed order (n6U first), after 6 capped runs: report them as indicative only. There is no promotion; N4 is the user's call.

## Findings

- NIT A-N1: regenerate the .diff files with LF and paths that apply to the files on disk, so they are byte-true.
- NIT A-N2: seed_chain runs only in real mode; the dryrun's PlanOnly never exercises it. The first scored row's console line `seed chain: PSO cache from <cold run>` is the live proof; M8 should quote it in the post.
- NIT A-N3: the uncapped pair always runs in the order n6U then natU. If the uncapped numbers matter later, rotate the pair or repeat it.
