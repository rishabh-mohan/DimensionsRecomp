# prewarm1 build script: delta rating vs. the rated native6pack procedure

- Reviewer: M10, 2026-11-26 ~15:22 local
- Base: native6pack procedure (rated earlier), native6pack-bin MANIFEST 6D841C1E, fp e5c874ca2b87a59d; prewarm rev 2 diff 0973BC76
- Scope: script and plan review only. I ran no build, compile or script of M2's.

## Files

| File (WS-relative) | sha256 |
|---|---|
| build/agent2/prewarm1/prewarm1.py | 8EA3DAB1EF97DB3E10602D4E3C5D48AAB07509032C203C9F940EC8386F9D0237 |
| build/agent2/prewarm1/prewarm1.ps1 | DB323D5055C55790D748A8A2962727C40E9612F5866F940972BE54A5C7FF507B |
| build/agent2/prewarm1/test/test_prewarm1.py | AC8939DB0B9956D9AFD8634DCDA72E6829B1436C52EE2CFF514E2E328E96EC43 |
| build/agent2/prewarm1/plan-20261126-151731.txt | 58983FA44496EA0AB59DCC1E885CC34406AE2AF187DE04CFDA50582A542B6DCB |
| build/agent2/prewarm1/research/deps_query.py | 46A292EE7F8552E036C32ADBB0C200801779F9D434F8003DDA5E98646D829C91 |
| build/agent2/prewarm1/test/t-20261126-151627/on/fp.cmake | EFBC3A877F5580838672E84D5164270B924A2EC30E7820EA5E821F879908BB28 |
| build/agent2/prewarm1/test/t-20261126-151627/ctl/fp.cmake | 8343E837FC009FEA5E72F6DA873179713DD25690A4D1D4BC9C376CBB780319ED |
| build/agent16/prewarm/prewarm-phase2.diff (rev 2) | 0973BC76E21BD02B8AD57BFE8B5B38F44712FD1AA6D81C39AC2E591136EE918C |

## Verdict

**SAFE-IF** (B1-B6 below). The 6-TU selection is complete; I checked it independently. The procedure writes only its three output roots and checks the end state. The one question I still had (the fp inputs) is resolved: the script is correct as written.

## What I checked

1. **Focus question: can the 6-TU set miss an includer of a changed header? No.**
   - I scanned all 532 `ninja -t deps` records of snap1-on (research/snap1-on-deps.txt) with my own script, not M2's deps_query.py. All 532 are VALID; 79 are legodimensions.dir objects.
   - Includers per changed header:

     | Changed header | Included by |
     |---|---|
     | pipeline_recipes.h | pipeline_library.cpp |
     | pipeline_library.h | depth_resample, device, native_overlay_gpu, pipeline_library |
     | legodimensions_app.h | main.cpp |
     | native_gpu_build_info.h / build_info.h (fp-carrying gen headers) | device, pipeline_library, shader_archive |

   - The union is exactly the 6 TUs in `TUS`: main, device, pipeline_library, shader_archive, depth_resample, native_overlay_gpu.
   - Rev 2 adds one include edge, `gpu_native/pipeline_library.h` into legodimensions_app.h. Only main.cpp includes app.h, and main.cpp is already selected. The pipeline_library.h and pipeline_recipes.h hunks add no includes.
   - Relink rsp, 523 objs. Objects with no deps record are: the 6 replaced objs; the 5 reused binwork objs (index, rsc, rlsc, shaders, linked-bank); and the data banks. The binwork inputs include only shader_archive.h, shader_cache.h and linked_shader_cache.h, none of which changed.
   - The -M include gate (`deps_gates`, L765-791) runs only on the 6 TUs. It cannot detect a missing TU, so completeness rests on the scan above. That scan is clean.
2. **Pre-images.** `git hash-object` of the 4 compiled diff targets in snap1 and in the repo both equal the diff's pre blobs: 716146b, 918e702, 236114d, 19fecb2. package_native.py (4bd7692) is repo-only. It is not a TU and not an fp input, so skipping the pack step loses nothing. The overlay post-image blob gate (L445-447) ties the overlay to the diff's post blobs.
3. **fp inputs.** I split the single-line `LEGO_NATIVE_GPU_FINGERPRINT_INPUTS` on `;`. CTL has 271 entries and ON has 271.
   - CTL and ON differ in exactly the 3 `FP_SWAP` headers (snap1 → overlay).
   - pipeline_library.cpp is **not** an fp input. Upstream CMakeLists L604ff does not list it; it appears only in the source list at L107. package_native.py and pso_seed_merge.py are not fp inputs either.
   - So a 3-header swap is exactly what a repo build of rev 2 would hash. The expected fp `d661042fc0499120` comes from the ON python recompute in tests 151613, 151627 and 151745. The script does not pin it: it gates cmake == python and != e5c874ca/1616ce65/a349d529. B3 adds the pin check at BUILT time.
4. **CTL.** The CTL fp must equal e5c874ca, with native_gpu_build_info.h and native-gpu-build.txt byte-identical to binwork gen (L603-607). The CTL relink must equal native6pack except TimeDateStamp (L631-633). Each is a hard raise on failure.
5. **ON compile.** The include-first flags come right after the compiler in all 6 commands, and the macro-prefix-map flags are present (L614-619). main.cpp and pipeline_library.cpp compile from the overlay, the other 4 from snap1 (L620-624). The script requires no error/pch text in the compile logs.
6. **Exe gates (L640-680).**
   - The new fp is present and the 3 old fps are absent.
   - The 3 needles are in the ON exe and absent from native6pack.
   - No agent2/prewarm1 or final2/b path bytes appear in exe or map.
   - The import delta is additions only, inside already-imported DLLs that match the CRT/STL/kernel32 allow list. Nothing may be removed, no new DLL is allowed, and exports must be equal.
   - mapcheck --mode same.
7. **Output.**
   - stage-variant uses `--base native6pack-bin --out build/agent2/prewarm1-bin` and replaces only the exe and map. native6pack-bin holds no seed file (9 files listed), so the new bin holds none either. D10 holds.
   - verify-bins runs on 4 bins (L703-709).
   - The seed is copied to build/agent2/prewarm1-seed with a sha gate and an fp = e5c874ca gate.
8. **End-state proof (L725-738).** The script checks repo HEAD, `status --porcelain` and the 5 target files against the start state, takes a listing diff of 19 watched dirs, and re-checks the full pins.
   - The BUILT record holds the MANIFEST, exe and map shas, the fp, the seed, and the diff/script/log shas.
   - Guards: the HOLD file (L804), Idle priority with affinity 0x3 from the ps1 (inherited by children), and jobs ≤ 2.
9. The plan log 58983FA4 ends PLAN OK, with all pins ok. I did not re-run the 37 tests.

## Conditions

- **B1**: run with CTL (no `--no-ctl`). CTL fp e5c874ca and CTL relink PASS are required.
- **B2**: all -M include gates PASS. The ON ⊇ CTL coverage must show `lost 0` for all 6 TUs.
- **B3**: the BUILT fingerprint must be `d661042fc0499120`. Anything else means the overlay or fp inputs differ from the tested ones: stop and report it.
- **B4**: pe-check (or the allow-list import delta) and mapcheck PASS. The added import names go to me with the BUILT record.
- **B5**: `repo unchanged`, `side effects: none` and `pins unchanged` all PASS, and VERDICT PASS.
- **B6**: send me the BUILT record and build-log sha for the post-build cross-check. prewarm1-bin goes into no kit arm until the K1 re-pin is rated (prewarm-kit-review E8344F8C).

## Findings

- **PB-N1 (NIT)**: the expected fp is not pinned in the script. B3 covers it by hand. A `--expect-fp` would make it self-checking.
- **PB-N2 (NIT)**: prewarm1.ps1 dot-sources devshell with `-Jobs 1`, while prewarm1.py defaults to `--jobs 2`. Both are within the ≤ 2 limit. Note only.
- **PB-N3 (NIT)**: the test dirs t-2026112615*\ hold 0-byte stub objs and test fp.cmake files. They are test artifacts and must never be taken as build inputs. The script pins real inputs by full sha, so there is no risk.

## Rev b delta (M10, 2026-11-26 ~15:37 local)

- Base: my SAFE-IF above (prewarm1.py 8EA3DAB1). Rev b changes how the CTL/ON recompile is split. It changes no gate threshold.
- Scope: I read the script, the plan and test logs, the trial objects and the failed run's exe/map. I ran no script of M2's. My own classifier is brain scratch revb_classify.py C2DDF00B, output 101A4F6E.

### Files

| File (WS-relative) | sha256 |
|---|---|
| build/agent2/prewarm1/prewarm1.py | 99F2D495F5D65175F23280B8F08B26A8B59C5DC70D9915D86796791E1DA99D04 |
| build/agent2/prewarm1/test/test_prewarm1.py | 13557F1DF59BD0FA77B41F960E1DBC03A667E7631DD3840EB53AACFDA9F218DF |
| build/agent2/prewarm1/test/t-20261126-153225/test-log.txt | 6DD84D017F3CAF8E43EFDDD113C8E05CB30B4F7EF35DE5F8C38460EE248595A7 |
| build/agent2/prewarm1/plan-20261126-153237.txt | 3B36D7E6583FEDA6FDCBDDBA7F1A33EFDDB56499143FC67945923C2A917959E8 |
| build/agent2/prewarm1/research/nfr_trial.py | B98072898B00B6FEA8912E9140B91AEF9AC6DDF2F76EA65A9D24E4E2036A6001 |
| build/agent2/prewarm1/research/exediff_pw.py | 68B31F73E9373EBEE4D30960C69E2EA2C4D5C7C28C4A02C9CCF460398CB419C2 |
| build/agent2/prewarm1/research/mapdiff_pw.py | AF523C8C4438C7CD5CEBBBD7033E0FD7F15F239557271C966D92BDE05361EBEA |
| build/agent2/prewarm1/work-20261126-152344/build-log.txt | E8DC0DC50785054337EEA99211872DA0D2E6CC41C04E97ABBDD0AD50FED872AD |
| build/agent2/prewarm1/flagtest-20261126-152959/A_nomap_real.obj | 2487F5B322DA29F6B46CF0C08E143AE3CD53EA4E99E46C4D47A6B9A8D867DFBF |
| build/agent2/prewarm1/flagtest-20261126-152959/B_map_real.obj | EC74AD6B34EEC9727BEE8D5A0B541A867245EA4260B393B0B65909450F4407A8 |
| build/agent2/prewarm1/flagtest-20261126-152959/C_map_nfr_real.obj | 2487F5B322DA29F6B46CF0C08E143AE3CD53EA4E99E46C4D47A6B9A8D867DFBF |
| build/agent2/prewarm1/flagtest-20261126-152959/D_ovmap_nfr_ov.obj | 2487F5B322DA29F6B46CF0C08E143AE3CD53EA4E99E46C4D47A6B9A8D867DFBF |

### Verdict

**SAFE-IF** (B1-B6 above still apply, plus RB1-RB2). The fix targets the cause and is the smallest change that works. The exact CTL gate is still the backstop and is not loosened.

### What I checked

1. **Failure classification, re-derived on my own.** I compared native6pack-bin with work-20261126-152344/ctl/link and got the same totals as M2:
   - The exe sizes are equal. **41 differing bytes in 12 runs**:
     - 2 bytes in the PE TimeDateStamp (0x80-0x81), which the gate ignores;
     - 9 runs in the 2 `__FILE__` path strings. native6pack has the mixed form `C:/…/snap1/DimensionsRecomp/rexlego/src\gpu_native/crash_reporter.h`; CTL has all backslashes;
     - 2 RTTI names with `?A0x` anonymous-namespace hashes (`Bindings`, `Upload`).
   - Map: 138 differing lines besides the timestamp line (relink.py also reports 138) = 2 `??_C@` string-literal symbols + 136 anon-hash-only lines.
   - All map differences are in **main.cpp.obj (2), depth_resample.cpp.obj (19) and native_overlay_gpu.cpp.obj (117)**, i.e. exactly group b. Group a objects linked identically, so their flags must stay as they are.
2. **The fix.** Rev b adds `NFR = '-fno-file-reproducible'` (L161). It is passed only as group b's extra `--flag` (L162) in both variants: recompile is called once per group (L576-580), and the CTL and ON commands come from the same loop.
   - The pinned recompile.py 855BCC79 already accepts `--flag` (action append, L47). The tool is unchanged.
   - Plan log L49/L55: `--flag=-fno-file-reproducible` appears only in the `ctl-recompile-b` and `on-recompile-b` commands. L48/L54 (group a) are as before.
3. **Group membership comes from the source, not from a hand-made list.** The test (L45-47) asserts that group a = the replace keys in binwork on/replace.txt (device, pipeline_library, shader_archive) and that group b = the rest. That matches native6pack, which recompiled group a and linked group b from the snap1-on ninja objects.
4. **New gates.**
   - L639-642: NFR appears exactly once in each group b command and in no group a command, for CTL and ON.
   - The include-first, prefix-map and error-log gates now cover the commands and logs of both groups (L631-652).
   - The deps step checks that the command order matches TUO (L595-597).
   - Test log 6DD84D01: **RESULT 40/40 PASS**, including the NFR placement for both variants and `ON fp d661042fc0499120`.
5. **The exact CTL gate is unchanged.** L655-658 still requires `PASS compare` and `PASS map` from relink.py `--compare/--compare-map` against native6pack-bin (TimeDateStamp only). B1 still applies.
6. **Trial.** The A, C and D objects are **byte-identical** (2487F5B3); only B (map without the flag) differs (EC74AD6B). That is stronger than M2's strings/hash claim. D compiles the overlay copy with the ov->real map and gives the same object as compiling real with no map, including a quoted include of an overlay header.
7. **ON fp is unaffected.** fp.cmake hashes file contents; compiler flags are not inputs. The rev b test still gives d661042fc0499120. B3 is unchanged.
8. **Path leaks.** With the flag, group b ON keeps the `__FILE__` text as written after remapping. The ov path is remapped to snap1 by `ovmap`, and the ON path-bytes gate (L675-678, `agent2/prewarm1` and `agent2/final2/b/`) still hard-fails any overlay or final2 path in the exe or map.
9. **No side effects from the failed run.**
   - DimensionsRecomp HEAD is e9262ea; status shows only the existing `rexglue-sdk` / `thirdparty/plume` submodule entries.
   - The 5 diff files are 3CC8D8BB / 2509DF65 / EACB098E / F2E868DE / FE1FB636, the same as that run's recorded pre-state.
   - prewarm1-bin and prewarm1-seed do not exist, and there is no HOLD file.

### Conditions (in addition to B1-B6)

- **RB1**: the CTL relink must PASS exactly, with no compare tolerance added and no group b object reused from snap1-on in place of the recompile. If CTL still differs, stop and send me the classifier output; do not change flags again without a re-rate.
- **RB2**: the build log must show the NFR placement gate PASS for **both** CTL and ON, and both ON path-bytes gates PASS.

### Findings

- **RB-N1 (NIT)**: on a failed build, the step-8 end checks (repo state, watched dirs, pins) do not run. The 152344 log goes straight from `FAIL ctl relink` to `VERDICT FAIL`. I checked the repo state by hand (item 9). Running the end checks in `finally` would make a failed build prove it left nothing behind too.
- **RB-N2 (NIT)**: the trial covers a quoted include of an overlay header, not one resolved through `--include-first -I`. Any leak from that route is caught by the hard path-bytes gate, so this is note only.
- **RB-N3 (NIT)**: the previous prewarm1.py 8EA3DAB1 was not kept, so I could not diff the revisions. I re-read every changed region instead (header L27-36, L147-163, L393-395, L474-489, L546-552, L570-658). Please keep `prewarm1.py.<sha8>` copies when you revise. The flagtest dir is at prewarm1/, not research/.

## Rev c delta (M10, 2026-11-26 ~15:46 local)

- Base: rev b SAFE-IF above (99F2D495). The rev b run 20261126-153753 passed every build gate: CTL exact, NFR placement, path bytes, fp d661042fc0499120, pe-check with imports equal, and mapcheck. It failed only the end check "side effects".
- Scope: I read the diffs, the code, the logs and the test output. I ran no script of M2's.

### Files

| File (WS-relative) | sha256 |
|---|---|
| build/agent2/prewarm1/prewarm1.py | 8EE06BFB7171E71B3BEFF34AFDDF16327A51976F2BB45942A06369A68741A848 |
| build/agent2/prewarm1/prewarm1-revb-99F2D495.py (kept copy, RB-N3 done) | 99F2D495F5D65175F23280B8F08B26A8B59C5DC70D9915D86796791E1DA99D04 |
| build/agent2/prewarm1/revc-script.diff | 09651D44DE4F4AB735E8CC3528E5D4D9D5E79FA4C18374097EECE92E2BBE56FF |
| build/agent2/prewarm1/revc-test.diff | 310108F70C207F554A0F301ABA6DB8A53491CF539954E83801E16D965C019377 |
| build/agent2/prewarm1/test/test_prewarm1.py | 228A048849C91A8DAF6F4360EC4DC217B6D4497495E59E09C89D10E3ED1313AB |
| build/agent2/prewarm1/test/t-20261126-154255/test-log.txt | 9F10A6BEF8D0C22C557DBD3420D6CF4D52D31F6F37CC9541DF6783B3A37D6195 |
| build/agent2/prewarm1/plan-20261126-154311.txt | 874CDFE1AA98F026CA363CC94D3C212AC02FF7550412F41D0C604A77C273923C |
| build/agent2/prewarm1/work-20261126-153753/build-log.txt | 24DF62C63823B3371A7FC4C7D3BB0B6A1FFC57F2210CE0D6B92C8CA50DB89FDB |
| build/agent2/prewarm1/work-20261126-153753/side-effects.txt | F20B2F29578CBE2625160F19F63A2C71EEC2167F5CEFCF1B3C60DAD8242AB49C |
| build/agent2/prewarm1/work-20261126-153753/failed-out/MOVED.txt | 1B0CFDD51B38EC5C1BAE05CBC49AB33C3862F50AF2CB364CD750997CBB3402F5 |

### Verdict

**SAFE-IF** (B1-B6, RB1-RB2, plus RC1-RC2). Both changes are read-only or logging-only. Neither touches a build input, a compile flag, a gate condition or an output path.

### What I checked

1. **The diff is complete.** I ran my own `git diff --no-index` from the kept rev b copy to prewarm1.py: 34+/14−, and its +/− lines are identical to revc-script.diff (48 lines, 0 differences). The plan log runs sha 8EE06BFB and gives PLAN OK.
2. **The rev b failure.** side-effects.txt holds exactly one entry: the mtime of `DimensionsRecomp\.git` (one `<` and one `>` line). Everything else in the 19 watched dirs is unchanged.
   - The build log shows `PASS repo unchanged` (HEAD, porcelain, 5 files) and `PASS pins unchanged (0 bad)` around the side-effects FAIL (L218-261).
   - An index refresh by `git status` (index.lock create, then rename) is a plausible cause and fits the timing: the mtime moved during the end check.
   - I made no git call on the repo during that run (15:37:53-15:39:24). My last repo call was at 15:36:19, before the run started.
3. **Lock-free git.** `git()` now runs `git --no-optional-locks -c core.autocrlf=false -C REPO …` with `GIT_OPTIONAL_LOCKS=0` in a copy of the environment, so the process env is not modified. This is git's documented way to stop `status` from writing the index. repo_state uses only `rev-parse HEAD` and `status --porcelain`.
   - Test: 4 calls, all with the flag and env (log L95).
   - Test: repo_state ×2 gives equal results, and the DimensionsRecomp top-level listing, .git mtime included, is unchanged (L96).
4. **RB-N1, end checks in finally.**
   - `end_checks()` holds exactly the old step-8 code, moved into a function. It marks itself as run first, so it runs only once.
   - The success path calls it at the old place and still raises when a gate fails.
   - On an exception, `finally` runs it once (not for plan runs), catches any error it raises, and only then writes `VERDICT FAIL`. The return code stays 1.
   - It can never turn a FAIL into a PASS. The `return 0` path is reached only after the end checks already passed inside the try.
   - Scope: the try starts at L577, after `rs0` (L525) and `before` (L545), so the closure never sees an unbound name. The only other return inside the try is the plan return at L686, and finally skips the end checks for plan runs.
   - Test (forced early stop in build_overlay, with PW redirected to the test dir): rc 1; `FAIL test: forced early stop`, then the finally end checks, then exactly one VERDICT line, last. The tail shows PASS repo / side effects / pins, and no output dir was created (L97-99). 45/45 PASS.
5. **Rev b outputs.** They were moved to work-20261126-153753/failed-out/. MOVED.txt lists the 9 bin files (exe E5103353…, MANIFEST E4402BA0…) and the 2 seed files (seed CA83F45E…, SEED.txt). prewarm1-bin and prewarm1-seed are now absent, which the out-dirs-absent guard needs.

### Conditions (in addition to B1-B6 and RB1-RB2)

- **RC1**: failed-out/ is evidence only. It never becomes a bin or seed source, is never staged, and is not deleted until the rev c BUILT record has been cross-checked (B6).
- **RC2**: in the B6 cross-check I will compare the rev c exe and map with failed-out. Both runs use the same inputs and flags, so they should be equal except for the PE TimeDateStamp. Any other difference means a non-deterministic input; stop and report it.

### Findings

- **RC-N1 (NIT)**: the side-effects gate still watches the mtime of `.git`. Any outside git client that refreshes the index during the ~90 s build (e.g. an editor's git polling) would cause a false FAIL. If that happens, report it; do not loosen the gate without a re-rate. A false FAIL fails closed, so it is not a safety issue.
- **RC-N2 (NIT, mine)**: I will use `--no-optional-locks` for my own read-only git calls from now on.
