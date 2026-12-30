# AB6 post-window tools rating (gates v2, confound, readout, READOUT-CMD)

- Who/when: M10, 2026-11-26 13:37 (after END; static, read-only; no python run by M10)
- Base: s5_gates.py D8D17C86 (live, build/agent12/s5/), s5_confound.py live (git blob eef5844), s5_readout.py C54664D7
- Scope: the post-window read-out of AB6 matrix ab6-20261126-1243. Non-gating for GO (GO already taken 12:43:17).

## Files

| File (build/agent12/s5/ab6/) | sha256/16 | Note |
|---|---|---|
| s5_gates.py (v2) | 12D601C8B71CEF8E | = announced; git blob 2496569 = diff "index ..2496569" |
| s5_gates-ab6.diff | 6FE7E8D287533C13 | base blob 998d5e5 = live s5_gates.py D8D17C86 |
| s5-gates-selftest.txt | 54C944D3C8FCCFB3 | 44/44 ok, SELFTEST PASS |
| scratch/regress-gates-1804.txt | ED8AA71CB516125E | 1804 regression |
| READOUT-CMD-AB6.txt | 726DC0B428D8A8ED | = announced |
| s5_confound.py | 96CBF9377CDD2701 | git blob ce88300 = diff "index eef5844..ce88300" |
| s5_confound-ab6.diff | 0EA6A2A5F85E5EBC | base blob eef5844 = live s5_confound.py |
| s5_readout.py | C54664D7A9DB8B9F | identical to live build/agent12/s5/s5_readout.py |

## Verdict

**SAFE** (all four). The gates v2 patch is required for AB6 and correct for the run.json shape that AB6 actually wrote. NITs only.

## What I checked

1. **Hashes.** All files on disk match the announced shas. The diff index lines tie both diffs to the live bases (git hash-object: gates 998d5e5 → 2496569, confound eef5844 → ce88300).
2. **Gates diff scope.** Code changes are in the cold gate only (L241-267). The other hunks are the doc header, 6 new selftest cases (AB6nowarmseeded, AB6warmseeded, AB6warmunseeded, AB6coldnull, AB6files1, AB6otherbin) and 4 AB6 dir names added to the runs-root filter test. `--warm` itself is not new; no other gate is touched.
3. **v2 logic** matches the Overseer's description:
   - seeded = seed_cache is an object (or truthy), or seed_xenos is non-null;
   - not seeded: PASS, or FLAG with `--warm`;
   - seeded without `--warm`: VOID;
   - seeded with `--warm`: FLAG if files ≠ 2, if the names ≠ {native-pso.bin, native-pso-recipes.bin}, if seed_cache is not an object, or if the source run.json bin_dir basename ≠ the run's; otherwise PASS "seeded from <src>".
4. **Real AB6 run.json shape** (1252-n6-r1, read only):
   - bin_dir is native6pack-bin; seed_xenos is the source run dir (1243-cold-n6);
   - seed_cache = {requested, source_dir, recipes_only false, dest = own run\cache, files: native-pso.bin 864614 B AB39DC44…, native-pso-recipes.bin 2683265 B 377DB496…};
   - cold run 1243-cold-n6 has seed_xenos and seed_cache empty.

   This is the shape the patch and its selftest `seed_rec()` use. The unpatched D8D17C86 without `--warm` would VOID every scored run, so the patch (or the fallback with `--warm`) is needed.
5. **Selftest** 54C944D3: 44 lines ok (41 cases + host-set, thermal-set, runs-root), all 6 AB6 cases give the expected cold result, and runs-root skips cold-n6/cold-nat. SELFTEST PASS.
6. **1804 regression:** ED8AA71C compared with p03/p03-gates.txt (the earlier D8D17C86 run on the same 1804 runs-root). Both have 254 lines; the only difference is 14 line pairs, all `cold PASS seed_xenos null (cold)` → `cold PASS unseeded (cold)`. No verdict changed.
7. **s5_confound 96CBF937:** the diff only makes the CONFOUND text generic (`%s` window label), adds `--window`, and writes `stmt` to the output and JSON. It is non-gating. Selftest 9F0BFBDA ends SELFTEST PASS.
8. **READOUT-CMD 726DC0B4:**
   - reads only `matrix\ab6-<stamp>` and writes only `build\agent12\s5\ab6\out\`; python runs at Idle priority;
   - steps: scored set → gates `--warm --span 120 --cap auto` → readout with ref native4bp (plain and `--exclude-flagged`) → confound `--vs n6:nat --vs n6U:natU` → err checks and hashes;
   - the uncapped contrast is labelled n 1 vs 1, difference only;
   - the fallback (D8D17C86 with `--warm` plus a manual seed_from check) is correct.

## Conditions

None for the tools. My run review will check A4 from results.csv seed_from, independently of the cold gate.

## Findings

- **NIT G-N1:** the seed-source bin check compares basenames only, and it is skipped silently (PASS) when the source run.json or its bin_dir is missing (`rjson` returns {}). Suggest FLAG "seed source bin unknown". This does not affect AB6: the two bins have distinct basenames (native6pack-bin / native4bp-bin), and the source run.json I checked has bin_dir.
- **NIT G-N2:** the gate does not tie the seed source to the same matrix or check the copied sha256 against the source cache. Out of scope here; the run review covers it (A4).
- **NIT R-N1:** READOUT-CMD step 1 prints `$_.tag`, but results.csv has no `tag` column (it has arm and rep), so that column prints blank. Cosmetic.
- **Info:** the `$mx` auto-pick is safe today, because only one `ab6-*` dir exists (ab6-20261126-1243).
