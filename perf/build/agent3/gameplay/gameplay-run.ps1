# gameplay-run.ps1 - M3 gameplay task: scripted LEGO Dimensions gameplay route (functional + visual, NEVER timed).
# Words (any order):
#   explore      the exploration route (explore-route.txt: front-end-marker-gated boot -> New Game -> the story's 3 figure
#                prompts -> 120 s observe -> single probes -> walk/fight probe loop, a mark + screenshot at every step);
#                -Seconds 1500 (a cap: the route stops itself); arms default to native only.
#                Without it: gameplay-route.txt (the same gated boot + prompts, then a walk/fight route) on native, then
#                xenos; -Seconds 1500 per arm (a cap: the route stops itself).
#   manual       an untimed hand-driven session: no route, no -InputScript (so the game keeps its default SDL input:
#                keyboard to the FOCUSED visible window, or a real pad), -Seconds 1200, native only by default,
#                tag gpman-<arm>; the sidecar still places the 3 tags (no v-replace) and answers the story's pad prompts;
#                Toypad by hand: one command per file in <run>\toypad-ctl\NNN.cmd (place <tag> <pad> | remove <tag> |
#                move <tag> <pad> | swap <a> <b> | replace <tag> | status; pads 1 centre 2 left 3 right); no watcher, no post.
#   nativeonly | xenosonly   one arm only.
#   dump         DIAGNOSTIC, only with 'manual', or with all of 'cand5' + 'zone' + 'nativeonly' (M16 PLAN-dump6; native arm):
#                adds LEGO_DUMP_MISSING_SHADERS=<kit>\shader-dumps-native-<stamp> (M16 PLAN-story-dump option A: miss cache
#                off + pool-copy hash check, so the run's timing is invalid); the run log says DIAGNOSTIC.
#   zone         not with 'manual': the prompt sidecar gets --zone --zone-delay 45 (answers the story's zone step from the
#                Toy Pad LEDs: pad 3 Wyldstyle, pad 2 Gandalf, pad 1 Batman; see prompt_sidecar.py; first pad 3 command at
#                T0 + 45 s, M10 Z-S1: earliest evidenced accept ~T0 + 48.5 s) and the route mark v-replace is
#                not wired (it would reshuffle the figures during the step). Off unless this word is given.
#                Explore and route runs always pass --led-shots (the watcher also shoots the sidecar's LED-state rows).
#   cand5        M16 proof5 candidate (PLAN-proof5), ONLY with 'nativeonly' (exit 2 with manual / explore /
#                xenosonly or without nativeonly; 'dump' only together with 'zone'): the native arm runs build\agent16\pack\native5pack-bin (MANIFEST
#                787CD694..46A1, exe 90BF6B45..EE7D, fp a349d5292f67b127) from its own copy bin-native5 (bin-native is
#                not touched), tag gp5-native, trace dir trace-native5-<stamp>, post --expect-fp a349d5292f67b127.
#                With 'dump' (DIAGNOSTIC, PLAN-dump6): tag gp5d-native, trace dir trace-native5d-<stamp>.
#   cand6        M16 native6pack candidate (PLAN-dump6 step E), ONLY with 'nativeonly' (exit 2 with cand5 / dump / manual /
#                explore / xenosonly or without nativeonly): the native arm runs build\agent16\pack\native6pack-bin (MANIFEST
#                6D841C1E..D9A6, fp e5c874ca2b87a59d) from its own copy bin-native6 (bin-native and bin-native5 are not touched),
#                tag gp6-native, trace dir trace-native6-<stamp>, post --expect-fp e5c874ca2b87a59d.
#                Without cand5 / cand6 nothing changes (native6pack-bin, bin-native, gp-native, trace-native-<stamp>, e5c874ca).
#   dryrun       no game: preconditions (reported), pin + copy checks, the real command lines, run-game -DryRun per arm
#                (also parses the route), route = generator output, prompt sidecar --help + self-test + tag check, watcher + post
#                self-tests; removes dryrun-runs. Prints DRY RUN ALL PASS and exits 0 when everything passes.
#                HEAVY: it copies + sha256-checks the pinned bins (native ~382 MB, xenos ~225 MB) and runs verify-bins
#                twice per arm, even when a real run would refuse. Run it only when the PC is free for I/O.
#   allowhidden  run even if not on the interactive desktop ('Default') (no screenshots then).
#   psoseed=<file>  PSO pre-warm A/B arm C1 = cold + seed (M16 prewarm-design, M10 D10; default off): ONLY with
#                'nativeonly' (exit 2 with manual / explore / dump / xenosonly or together with psowarm=); <file> is
#                WS-relative or absolute, must be under the WS, exist and start with the LEGOGPS header (exit 2 otherwise,
#                before the lock). After the bin copy checks a per-run stage dir <kit>\pso-stage-<stamp>\<arm copy name>
#                (e.g. ...\bin-native, so run.json bin_dir keeps the arm's basename; M10 K-S1) is built: hard
#                links to the arm copy's files + a plain sha256-checked copy of <file> named native-pso-seed.bin. run-game
#                gets the stage as -BinDir, so the seed lands only next to the exe in the new run dir (no pinned or copy
#                bin dir is written); pso-stage-<stamp> is deleted after the arm. Tag suffix 's' (gps-native, gp5s, gp6s): a seeded
#                run never reads as cold. run.json gets "seed_pso" (mode, arm, cold false, path, sha256, bytes, header
#                fp/shaders/recipes, staged files, after-run sha256/sizes); the kit log a PSO_SEED line; LATEST ' psoseed'.
#   psowarm=<run dir>  arm W1 = a second boot of a C1 run's PSO state: <run dir> must be under <kit>\runs and hold
#                cache\native-pso.bin + cache\native-pso-recipes.bin (no native-pso-seed\ dir, no cache subdirs); it is only
#                read. The stage gets plain copies of its native-pso-seed.bin (if any) and of every file in its cache\, so
#                the new run dir starts with that run's exe-relative PSO state but a fresh <run>\user (the old save would
#                change the New Game route). Same rules as psoseed=; tag suffix 'w' (gpw-native); seed_pso mode warm.
#                Without psoseed= / psowarm= nothing changes (arm C0: a new run dir has no cache\ and no seed).
#   candpw1      PSO pre-warm candidate (M2's prewarm build), ONLY with 'nativeonly' (exit 2 with cand5 / cand6 / dump /
#                manual / explore / xenosonly or without nativeonly): the native arm runs build\agent2\prewarm1-bin
#                (pinned below: MANIFEST sha256 $Pw1Manifest, exe sha256 $Pw1Exe, fp $Pw1Fp; exit 2 while they are empty)
#                from its own copy bin-nativepw1 (bin-native is not touched), tag gppw1-native (gppw1s / gppw1w with
#                psoseed= / psowarm=), trace dir trace-nativepw1-<stamp>, post --expect-fp $Pw1Fp, and -Env adds
#                LEGO_NATIVE_PSO_STATS=1 (pre-warm gates; every candpw1 run, C0 / C1 / W1 alike; run.json env lists it).
#                Without it nothing changes.
# Arm: harness\run-game.ps1 -BinDir <kit copy> -Seconds <1500, manual 1200> -GpuLog -Tag <tag> -RunsRoot build\agent3\gameplay\runs
#      -InputScript <route> -Cvar <cap> [-Env LEGO_NATIVE_TRACE_DIR=<abs>]; each run gets a fresh <run>\user (sandbox
#      profile/saves: the user's own profile is never read or written). VPad = harness default
#      build\agent3\vpad\xinput1_4.dll (read-only; nothing under build\agent3\vpad is touched).
#   native: build\agent16\pack\native6pack-bin (MANIFEST 6D841C1E..D9A6, fp e5c874ca2b87a59d; promote6, was native4bp-bin), native_fps_limit=60, trace on
#           (with 'cand5': native5pack-bin; with 'cand6': native6pack-bin; see above).
#   xenos : build\agent2\devfinal2-bin (MANIFEST 4A4A13ED..982D, BIN-PINS.md), framerate_limit=60.
#   (caps as M8's build\agent8\s5\matrix-s5-baseline.json). Pinned dirs are only read: sha256-checked copies in
#   build\agent3\gameplay\bin-<arm> are what runs.
# Beside each arm (started and stopped by this script only): prompt_sidecar.py (this kit; imports build\agent3\toypad
# read-only) with --tags-dir build\agent3\gameplay\tags (places the virtual
# Batman/Gandalf/Wyldstyle tags 2 s after the front end's all-pads-white line; at the route mark v-replace it REMOVEs and
# re-LOADs them; on the story's pad prompts (pad N mode 3 lit <colour> pulses) it re-places / moves the asked figure onto
# that pad; route marks tp-<cmd>-<args> and ctl files <run>\toypad-ctl\*.cmd (place/remove/move/swap/replace/status, one
# command per line; renamed .done/.err) drive it mid-game; logs <run>\toypad-events.csv), build\agent3\s4b\holdwatch.ps1 (stops OUR game if
# perf-notes\WINDOW-HOLD.txt appears), gameplay-watch.ps1 (a JPEG of the game window at every route mark).
# Then gameplay_post.py -> post\gameplay-<stamp>.txt (+ SHA256SUMS, LATEST.txt).
# Refuses (exit 3): another instance of this kit (logs\gameplay.lock), a pin mismatch, verify-bins FAIL,
# WINDOW-HOLD.txt or WINDOW-GO.txt, a running window-s5.ps1 / RUN-WINDOW-S5 / run-matrix, day launcher state
# waiting-for-quiet/running, a running game, an Agent 8 runner (harness\guard.ps1), a hidden desktop (unless
# allowhidden), < 6 GB RAM free.
# Exit 2 = missing file / copy problem. run-game only closes the PID it launched. If this script stops early (error,
# Ctrl-C), its finally block closes OUR game (legodimensions under the runs dir, started by this run; WM_CLOSE, kill
# after 30 s) and stops the helpers it started, by their held handles. A closed console window can't run it.
$ErrorActionPreference = 'Stop'
$words = @($args | ForEach-Object { "$_".ToLower().TrimStart('-') })
$psoArgs = @($args | ForEach-Object { "$_".TrimStart('-') } | Where-Object { $_ -match '^(?i)pso(seed|warm)=' })   # PSO A/B (default off)
if ($psoArgs.Count) { $words = @($words | Where-Object { $_ -notmatch '^pso(seed|warm)=' }) }
$CandPw1 = $words -contains 'candpw1'   # PSO pre-warm candidate arm (default off; kept out of the unknown-word list text)
if ($CandPw1) { $words = @($words | Where-Object { $_ -ne 'candpw1' }) }
$known = @('explore', 'manual', 'nativeonly', 'xenosonly', 'dryrun', 'allowhidden', 'dump', 'zone', 'cand5', 'cand6')
$unknown = @($words | Where-Object { $known -notcontains $_ })
if ($unknown.Count) { Write-Host "unknown word(s): $($unknown -join ' ') (known: $($known -join ' '))"; exit 2 }
$DryRun = $words -contains 'dryrun'; $AllowHidden = $words -contains 'allowhidden'; $Explore = $words -contains 'explore'
$Manual = $words -contains 'manual'
if ($Manual -and $Explore) { Write-Host "'manual' and 'explore' exclude each other"; exit 2 }
$Dump = $words -contains 'dump'   # FUNCTIONAL ONLY: LEGO_DUMP_MISSING_SHADERS (miss cache OFF, pool-copy hash check)
if ($Dump -and -not ($Manual -or (($words -contains 'cand5') -and ($words -contains 'zone')))) { Write-Host "'dump' is allowed only with 'manual', or with all of 'cand5' + 'zone' + 'nativeonly' (functional, untimed)"; exit 2 }
if ($Dump -and ($words -contains 'xenosonly')) { Write-Host "'dump' needs the native arm (not with 'xenosonly')"; exit 2 }
$Zone = $words -contains 'zone'   # prompt sidecar --zone (Toy Pad actions from the LEDs); explore / route only
if ($Zone -and $Manual) { Write-Host "'zone' is not allowed with 'manual' (there the ctl files drive the zone step)"; exit 2 }
$Cand5 = $words -contains 'cand5'   # M16 proof5: native arm = native5pack-bin (copy bin-native5, tag gp5, fp a349d529)
if ($Cand5 -and ($Manual -or $Explore)) { Write-Host "'cand5' is not allowed with 'manual' or 'explore' (route runs with 'nativeonly' only)"; exit 2 }
if ($Cand5 -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'cand5' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
$Cand6 = $words -contains 'cand6'   # M16 step E: native arm = native6pack-bin (copy bin-native6, tag gp6, fp e5c874ca2b87a59d)
if ($Cand6 -and $Cand5) { Write-Host "'cand5' and 'cand6' exclude each other"; exit 2 }
if ($Cand6 -and ($Manual -or $Explore -or $Dump)) { Write-Host "'cand6' is not allowed with 'manual', 'explore' or 'dump' (route runs with 'nativeonly' only)"; exit 2 }
if ($Cand6 -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'cand6' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
$Pso = ''; $PsoPath = ''   # PSO A/B: 'seed' = C1, 'warm' = W1, '' = C0 (today's run)
if ($psoArgs.Count -gt 1) { Write-Host 'only one psoseed=<file> or psowarm=<run dir> per run'; exit 2 }
if ($psoArgs.Count) { $Pso = $psoArgs[0].Substring(3, 4).ToLower(); $PsoPath = $psoArgs[0].Substring(8) }
if ($Pso -and -not $PsoPath) { Write-Host "'pso$Pso=' needs a path"; exit 2 }
if ($Pso -and ($Manual -or $Explore -or $Dump)) { Write-Host "'pso$Pso=' is not allowed with 'manual', 'explore' or 'dump' (route runs with 'nativeonly' only)"; exit 2 }
if ($Pso -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'pso$Pso=' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
$Pw1Manifest = '59862A3824CAB2DF8A8222BDEEBCA823694C67356BA4766FDEC2F5B475D39CC5'; $Pw1Exe = 'FE3DA7420A6A00FDFC7F1A7FD1D7B7187AB415AE0A44E01D65C88F0436A1520D'; $Pw1Fp = 'd661042fc0499120'   # candpw1 pins: M2's build\agent2\prewarm1-bin (MANIFEST.txt sha256, legodimensions.exe sha256, native GPU fp)
if ($CandPw1 -and ($Cand5 -or $Cand6)) { Write-Host "'candpw1' excludes 'cand5' and 'cand6'"; exit 2 }
if ($CandPw1 -and ($Manual -or $Explore -or $Dump)) { Write-Host "'candpw1' is not allowed with 'manual', 'explore' or 'dump' (route runs with 'nativeonly' only)"; exit 2 }
if ($CandPw1 -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'candpw1' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
if ($CandPw1 -and -not ($Pw1Manifest -and $Pw1Exe -and $Pw1Fp)) { Write-Host "'candpw1' is not pinned yet (MANIFEST / exe sha256 and fp of build\agent2\prewarm1-bin are set by a rated re-pin)"; exit 2 }
$Seconds = if ($Manual) { 1200 } else { 1500 }   # explore + route: a cap (the route's 'stop' ends it, ~900 s)
$kit = $PSScriptRoot                                   # build\agent3\gameplay
$ws = (Resolve-Path (Join-Path $kit '..\..\..')).Path
function Read-PsoHeader([string]$p) {
    # LEGOGPS recipe/seed header (pipeline_library.cpp): 'LEGOGPS' 0x01, fp char[17] (16 hex + NUL), u32 shaders @25, u32 recipes @29
    try { $fs = [IO.File]::OpenRead($p); try { $b = New-Object byte[] 33; $n = $fs.Read($b, 0, 33) } finally { $fs.Dispose() } } catch { return $null }
    if ($n -lt 33 -or [Text.Encoding]::ASCII.GetString($b, 0, 8) -ne "LEGOGPS$([char]1)") { return $null }
    [ordered]@{ fp = [Text.Encoding]::ASCII.GetString($b, 8, 16); shaders = [BitConverter]::ToUInt32($b, 25); recipes = [BitConverter]::ToUInt32($b, 29) }
}
$psoSrc = ''
if ($Pso) {   # PSO A/B: check the source before the lock and any file work (exit 2); it is only read
    try { $psoSrc = [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($PsoPath)) { $PsoPath } else { Join-Path $ws $PsoPath })).TrimEnd('\') } catch { Write-Host "pso$Pso= bad path: $PsoPath"; exit 2 }
    if (-not $psoSrc.StartsWith("$ws\", [StringComparison]::OrdinalIgnoreCase)) { Write-Host "pso$Pso= path is not under the WS: $psoSrc"; exit 2 }
    if ($Pso -eq 'seed') {
        if (-not (Test-Path -LiteralPath $psoSrc -PathType Leaf)) { Write-Host "psoseed= file missing: $psoSrc"; exit 2 }
        if (-not (Read-PsoHeader $psoSrc)) { Write-Host "psoseed= file has no LEGOGPS header: $psoSrc"; exit 2 }
    } else {
        $wr = Join-Path $kit 'runs'
        if (-not ($psoSrc.StartsWith("$wr\", [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $psoSrc -PathType Container))) { Write-Host "psowarm= must be a run dir under $wr`: $psoSrc"; exit 2 }
        foreach ($n in @('cache\native-pso.bin', 'cache\native-pso-recipes.bin')) { if (-not (Test-Path -LiteralPath (Join-Path $psoSrc $n) -PathType Leaf)) { Write-Host "psowarm= run dir has no $n`: $psoSrc"; exit 2 } }
        if (Test-Path -LiteralPath (Join-Path $psoSrc 'native-pso-seed')) { Write-Host "psowarm= run dir has a native-pso-seed\ dir (not supported): $psoSrc"; exit 2 }
        if (@(Get-ChildItem -LiteralPath (Join-Path $psoSrc 'cache') -Directory).Count) { Write-Host "psowarm= run dir has subdirectories in cache\ (not supported): $psoSrc"; exit 2 }
    }
}
$rg = Join-Path $ws 'harness\run-game.ps1'
$vb = Join-Path $ws 'build\agent2\session3\verify-bins.py'
$hw = Join-Path $ws 'build\agent3\s4b\holdwatch.ps1'
$sidecar = Join-Path $ws 'build\agent3\toypad\toypad_sidecar.py'   # read-only: prompt_sidecar.py imports it (+ ldtag, toypad_client)
$psc = Join-Path $kit 'prompt_sidecar.py'
$pst = Join-Path $kit 'selftest_prompt.py'
$fake = Join-Path $ws 'build\agent3\toypad\fake_listener.py'        # read-only: the prompt self-test's stand-in listener
# the story's pad prompts (manual run 20261125-204323: each pulses 120 s, then the game's failsafe goes on without it)
$onSpecs = @('pad (?P<pad>[123]) mode 3 lit (00 00 16|00 00 05)=>batman@*', 'pad (?P<pad>[123]) mode 3 lit (F4 69 16|3D 1A 05)=>gandalf@*',
    'pad (?P<pad>[123]) mode 3 lit (F4 00 16|3D 00 05)=>wyldstyle@*')
$post = Join-Path $kit 'gameplay_post.py'
$watch = Join-Path $kit 'gameplay-watch.ps1'
$gen = Join-Path $kit 'gen_gameplay_route.py'
$tags = Join-Path $kit 'tags'                          # N4: copies of build\agent3\toypad\tags (nothing written outside the kit)
$route = Join-Path $kit $(if ($Explore) { 'explore-route.txt' } else { 'gameplay-route.txt' })
$runsRoot = Join-Path $kit $(if ($DryRun) { 'dryrun-runs' } else { 'runs' })
$stamp = Get-Date -Format yyyyMMdd-HHmmss
$shots = Join-Path $kit "shots\$stamp"
New-Item -ItemType Directory -Force -Path (Join-Path $kit 'logs'), (Join-Path $kit 'post'), $runsRoot | Out-Null
$log = Join-Path $kit "logs\gameplay-$(if ($DryRun) { 'dryrun-' })$stamp.txt"
function Say([string]$s) { $l = "[gameplay $(Get-Date -Format HH:mm:ss)] $s"; Write-Host $l; Add-Content -LiteralPath $log -Value $l }
function Run-Logged([string]$exe, [string[]]$argv) {
    $ErrorActionPreference = 'Continue'
    & $exe @argv 2>&1 | ForEach-Object { $l = "$_"; Write-Host $l; Add-Content -LiteralPath $log -Value $l }
    $LASTEXITCODE
}
# N1: one instance of this kit at a time (dryrun included); the lock is held until this process exits
try { $lock = [IO.File]::Open((Join-Path $kit 'logs\gameplay.lock'), 'OpenOrCreate', 'ReadWrite', 'None') }
catch { Say 'REFUSED: another gameplay-run instance holds logs\gameplay.lock'; exit 3 }
# N5: the real interpreter (not the WindowsApps alias), so a Start-Process PID is the python that runs the sidecar
$ErrorActionPreference = 'Continue'
$py = "$(& python -B -c 'import sys; print(sys.executable)' 2>$null | Select-Object -Last 1)".Trim()
$ErrorActionPreference = 'Stop'
if (-not $py -or -not (Test-Path -LiteralPath $py -PathType Leaf)) { Say "FAIL cannot resolve the python interpreter ('$py')"; exit 2 }
Say "python $py"
function Sync-Copy([string]$src, [string]$dst) {
    # mirror the flat bin dir $src into $dst (sha256-checked; reused when identical); returns the problem count
    $files = @(Get-ChildItem -LiteralPath $src -File)
    if (@(Get-ChildItem -LiteralPath $src -Directory).Count) { Say "FAIL $src has subdirectories (not expected)"; return 1 }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    $bad = 0; $n = 0
    foreach ($f in $files) {
        $t = Join-Path $dst $f.Name; $hs = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        if (-not ((Test-Path -LiteralPath $t) -and (Get-FileHash -LiteralPath $t -Algorithm SHA256).Hash -eq $hs)) { Copy-Item -LiteralPath $f.FullName -Destination $t -Force; $n++ }
        if ((Get-FileHash -LiteralPath $t -Algorithm SHA256).Hash -ne $hs) { Say "FAIL copy hash $($f.Name)"; $bad++ }
    }
    foreach ($e in @(Get-ChildItem -LiteralPath $dst -File | Where-Object { $files.Name -notcontains $_.Name })) { Say "FAIL extra file in $dst`: $($e.Name)"; $bad++ }
    foreach ($e in @(Get-ChildItem -LiteralPath $dst -Directory)) { Say "FAIL extra subdirectory in $dst`: $($e.Name)"; $bad++ }
    Say "copy $dst`: $($files.Count) files, $n copied now, $(if ($bad) { "$bad PROBLEMS" } else { 'all sha256 = source' })"
    $bad
}

$allArms = @(
    [pscustomobject]@{ name = 'native'; pinned = (Join-Path $ws 'build\agent16\pack\native6pack-bin'); copy = (Join-Path $kit 'bin-native')
        manifest = '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6'; cvar = 'native_fps_limit=60'; trace = $true; tr = 'native' },
    [pscustomobject]@{ name = 'xenos'; pinned = (Join-Path $ws 'build\agent2\devfinal2-bin'); copy = (Join-Path $kit 'bin-xenos')
        manifest = '4A4A13EDFBFF6A5F32798837A4156256A5A58A2C44579F272B5147768E50982D'; cvar = 'framerate_limit=60'; trace = $false; tr = 'xenos' }
)
if ($Cand5) {   # arm name stays 'native' (post: --arm native=..., native fingerprint check)
    $allArms[0].pinned = Join-Path $ws 'build\agent16\pack\native5pack-bin'; $allArms[0].copy = Join-Path $kit 'bin-native5'
    $allArms[0].manifest = '787CD694F0B884D99D1D1E3C807642B33CBA22D79A8F9253C071A8898D1446A1'; $allArms[0].tr = $(if ($Dump) { 'native5d' } else { 'native5' })
}
if ($Cand6) {   # arm name stays 'native' (post: --arm native=..., native fingerprint check)
    $allArms[0].pinned = Join-Path $ws 'build\agent16\pack\native6pack-bin'; $allArms[0].copy = Join-Path $kit 'bin-native6'
    $allArms[0].manifest = '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6'; $allArms[0].tr = 'native6'
}
if ($CandPw1) {   # PSO pre-warm candidate; arm name stays 'native' (post: --arm native=..., native fingerprint check)
    $allArms[0].pinned = Join-Path $ws 'build\agent2\prewarm1-bin'; $allArms[0].copy = Join-Path $kit 'bin-nativepw1'
    $allArms[0].manifest = $Pw1Manifest; $allArms[0].tr = 'nativepw1'
}
$want = if ($words -contains 'nativeonly') { @('native') } elseif ($words -contains 'xenosonly') { @('xenos') } elseif ($Explore -or $Manual) { @('native') } else { @('native', 'xenos') }
$arms = @($allArms | Where-Object { $want -contains $_.name })
$nativeFp = if ($Cand5) { 'a349d5292f67b127' } elseif ($Cand6) { 'e5c874ca2b87a59d' } elseif ($CandPw1) { $Pw1Fp } else { 'e5c874ca2b87a59d' }
$wiringFp = '39129c4c059be5f0'   # dryrun native wiring stand-in: M16's native4bp smoke run (always 39129c4c)
Say "gameplay $(if ($Manual) { 'MANUAL' } elseif ($Explore) { 'EXPLORE' } else { 'ROUTE' }) $(if ($DryRun) { 'DRY RUN (no game)' } else { 'REAL RUN' }); arms $($want -join ', '); route $(if ($Manual) { 'none (manual: no -InputScript, default SDL input)' } else { $route }); -Seconds $Seconds; WS $ws"
if ($Dump) { Say "DIAGNOSTIC: dump run, timing invalid, miss cache OFF (LEGO_DUMP_MISSING_SHADERS=$(Join-Path $kit "shader-dumps-native-$stamp"))" }
if ($Zone) { Say 'ZONE: prompt sidecar --zone --zone-delay 45 on (zone step answered from the Toy Pad LEDs); route mark v-replace not wired' }
if ($Cand5) { Say "CAND5: native arm = $($allArms[0].pinned) (MANIFEST $($allArms[0].manifest.Substring(0,16))), copy $($allArms[0].copy), tag $(if ($Dump) { 'gp5d' } else { 'gp5' })-native, trace trace-$($allArms[0].tr)-$stamp, post --expect-fp $nativeFp" }
if ($Cand6) { Say "CAND6: native arm = $($allArms[0].pinned) (MANIFEST $($allArms[0].manifest.Substring(0,16))), copy $($allArms[0].copy), tag gp6-native, trace trace-$($allArms[0].tr)-$stamp, post --expect-fp $nativeFp" }
if ($CandPw1) { Say "CANDPW1: native arm = $($allArms[0].pinned) (MANIFEST $($Pw1Manifest.Substring(0,16)), exe $($Pw1Exe.Substring(0,16))), copy $($allArms[0].copy), tag gppw1$(if ($Pso -eq 'seed') { 's' } elseif ($Pso) { 'w' })-native, trace trace-$($allArms[0].tr)-$stamp, post --expect-fp $nativeFp, env LEGO_NATIVE_PSO_STATS=1 (all candpw1 arms)" }
if ($Pso -eq 'seed') { $ph = Read-PsoHeader $psoSrc; Say "PSO C1 (cold + seed; never counted as cold): psoseed=$psoSrc ($((Get-Item -LiteralPath $psoSrc).Length) B, sha256 $((Get-FileHash -LiteralPath $psoSrc -Algorithm SHA256).Hash.Substring(0,16)), fp $($ph.fp) $(if ($ph.fp -eq $nativeFp) { '= native fp' } else { "DIFFERENT from the native fp $nativeFp" }), $($ph.shaders) shaders, $($ph.recipes) recipes) -> native-pso-seed.bin in the new run dir only (stage $(Join-Path $kit "pso-stage-$stamp\$(Split-Path -Leaf $arms[0].copy)"); no bin dir is written); tag suffix s" }
if ($Pso -eq 'warm') { Say "PSO W1 (second boot of a run's PSO state; never counted as cold): psowarm=$psoSrc (read only) -> its native-pso-seed.bin (if any) + cache\* copied into the new run dir only (stage $(Join-Path $kit "pso-stage-$stamp\$(Split-Path -Leaf $arms[0].copy)")), fresh user dir; tag suffix w" }

# --- preconditions ---
$fail = @(); $refuse = @()
foreach ($p in @($rg, $vb, $hw, $sidecar, $psc, $pst, $fake, $post, $watch, $gen, $route, (Join-Path $tags 'batman.bin'), (Join-Path $tags 'gandalf.bin'), (Join-Path $tags 'wyldstyle.bin'))) { if (-not (Test-Path -LiteralPath $p)) { $fail += "missing $p" } }
foreach ($arm in $arms) { if (-not (Test-Path -LiteralPath (Join-Path $arm.pinned 'MANIFEST.txt'))) { $fail += "missing $($arm.pinned)\MANIFEST.txt" } }
if ($fail.Count) { $fail | ForEach-Object { Say "FAIL $_" }; exit 2 }
$rc = Run-Logged $py @('-B', $gen, '--check')
if ($rc -ne 0) { Say "FAIL route files differ from gen_gameplay_route.py output (exit $rc)"; exit 2 }
foreach ($arm in $arms) {
    $ms = (Get-FileHash -LiteralPath (Join-Path $arm.pinned 'MANIFEST.txt') -Algorithm SHA256).Hash
    Say "$($arm.name) pinned MANIFEST sha256 $($ms.Substring(0,16)) $(if ($ms -eq $arm.manifest) { '= pin' } else { 'NOT the pin ' + $arm.manifest.Substring(0,16) })"
    if ($ms -ne $arm.manifest) { $refuse += "$($arm.name) MANIFEST is not the pin" }
    else { $rc = Run-Logged $py @('-B', $vb, $arm.pinned); if ($rc -ne 0) { $refuse += "verify-bins FAIL for $($arm.pinned) (exit $rc)" } }
}
if ($CandPw1) {   # candpw1: the pinned exe itself too (the MANIFEST pin + verify-bins cover it; this names it in the log)
    $xs = Join-Path $allArms[0].pinned 'legodimensions.exe'
    $xh = if (Test-Path -LiteralPath $xs -PathType Leaf) { (Get-FileHash -LiteralPath $xs -Algorithm SHA256).Hash } else { 'MISSING' }
    Say "candpw1 pinned exe sha256 $xh $(if ($xh -eq $Pw1Exe) { '= pin' } else { 'NOT the pin ' + $Pw1Exe })"
    if ($xh -ne $Pw1Exe) { $refuse += 'candpw1 exe is not the pin' }
}
$hold = Join-Path $ws 'perf-notes\WINDOW-HOLD.txt'
if (Test-Path -LiteralPath $hold) { $refuse += "WINDOW-HOLD.txt present: $((Get-Content -LiteralPath $hold -TotalCount 1))" }
$wgo = Join-Path $ws 'perf-notes\WINDOW-GO.txt'
if (Test-Path -LiteralPath $wgo) { $refuse += "WINDOW-GO.txt present (a timing window is armed)" }
# S3: a timing window's own scripts (guard.ps1 covers only run-matrix / run-timing / first-boot). D1: only a shell that
# RUNS one (powershell/pwsh -File <...>.ps1, or cmd with the .cmd), so an agent shell that merely greps the names passes
$win = @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.Name -match '^(?i)(powershell|pwsh|cmd)\.exe$' -and
    "$($_.CommandLine)" -match '(?i)(-File\s+"?[^"]*(window-s5|run-matrix)\.ps1)|(RUN-WINDOW-S5[^\s"]*\.cmd)' })
if ($win.Count) { $refuse += "timing window running: $(($win | ForEach-Object { "$($_.Name) pid $($_.ProcessId)" }) -join '; ')" }
$stateFile = Join-Path $ws 'bench\agent5\day\status\state.txt'
if (Test-Path -LiteralPath $stateFile) {
    $st = (Get-Content -LiteralPath $stateFile -TotalCount 1); Say "day launcher: $st"
    if ($st -match '(?i)waiting-for-quiet|\brunning\b') { $refuse += "day launcher busy ($st)" }
}
$g = @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue)
if ($g.Count) { $refuse += "a game is running (pid $(($g | ForEach-Object Id) -join ','))" }
. (Join-Path $ws 'harness\guard.ps1')
$runners = @(Get-ActiveRunners)
if ($runners.Count) { $refuse += "Agent 8 runner active: $($runners -join '; ')" }
Add-Type -Path (Join-Path $ws 'harness\winhelper.cs') -ReferencedAssemblies System.Drawing
$desk = [LdHarness]::DesktopName()
Say "desktop $desk $(if ($desk -eq 'Default') { '(interactive: visible)' } else { '(hidden: not visible to the user, no screenshots)' })"
if ($desk -ne 'Default' -and -not $AllowHidden) { $refuse += "not on the interactive desktop ($desk)" }
$free = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
Say ("RAM free {0:0.0} GB" -f $free)
if ($free -lt 6) { $refuse += ("only {0:0.0} GB RAM free (< 6)" -f $free) }
if ($refuse.Count) {
    $refuse | ForEach-Object { Say "$(if ($DryRun) { 'note (a real run would refuse)' } else { 'REFUSED' }): $_" }
    if (-not $DryRun) { exit 3 }
}

# --- work copies (pinned dirs are only read) ---
$bad = 0
foreach ($arm in $arms) {
    $b = Sync-Copy $arm.pinned $arm.copy
    if (-not $b) { $rc = Run-Logged $py @('-B', $vb, $arm.copy); if ($rc -ne 0) { Say "FAIL verify-bins on $($arm.copy)"; $b++ } }
    $bad += $b
}
if ($bad) { exit 2 }
function New-PsoStage($arm, [string]$dst) {
    # PSO A/B stage (run-game's -BinDir for this arm only): hard links to the arm copy's files (as run-game's own mirror)
    # + plain sha256-checked copies of the PSO files. $dst = <root>\<arm copy name>; the root must not exist yet.
    # Returns the seed_pso record, or $null on a problem.
    $root = Split-Path -Parent $dst
    if (Test-Path -LiteralPath $root) { Say "FAIL PSO stage exists: $root"; return $null }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    $nl = 0; $nc = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $arm.copy -File)) { $x = Join-Path $dst $f.Name; if ([LdHarness]::HardLink($x, $f.FullName)) { $nl++ } else { [IO.File]::Copy($f.FullName, $x); $nc++ } }
    $pairs = @()
    if ($Pso -eq 'seed') { $pairs += , @($psoSrc, 'native-pso-seed.bin') }
    else {
        $s0 = Join-Path $psoSrc 'native-pso-seed.bin'; if (Test-Path -LiteralPath $s0 -PathType Leaf) { $pairs += , @($s0, 'native-pso-seed.bin') }
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $psoSrc 'cache') -File)) { $pairs += , @($f.FullName, "cache\$($f.Name)") }
    }
    $files = @()
    foreach ($pr in $pairs) {
        $x = Join-Path $dst $pr[1]
        if (Test-Path -LiteralPath $x) { Say "FAIL PSO stage: $($pr[1]) would overwrite an arm copy file"; return $null }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $x) | Out-Null
        [IO.File]::Copy($pr[0], $x); [IO.File]::SetAttributes($x, [IO.FileAttributes]::Normal)
        $hs = (Get-FileHash -LiteralPath $pr[0] -Algorithm SHA256).Hash
        if ((Get-FileHash -LiteralPath $x -Algorithm SHA256).Hash -ne $hs) { Say "FAIL PSO stage copy hash $($pr[1])"; return $null }
        $files += [ordered]@{ name = $pr[1]; source = $pr[0]; bytes = (Get-Item -LiteralPath $x).Length; sha256 = $hs }
    }
    $sd = @($files | Where-Object { $_.name -eq 'native-pso-seed.bin' })
    $h = if ($sd.Count) { Read-PsoHeader (Join-Path $dst 'native-pso-seed.bin') } else { $null }
    Say "PSO stage $dst`: $($nl + $nc) arm copy files ($nl hard links, $nc copies), $($files.Count) PSO file(s) copied: $(($files | ForEach-Object { "$($_.name) $($_.bytes) B $($_.sha256.Substring(0,16))" }) -join '; '); all sha256 = source"
    [ordered]@{ mode = $Pso; arm = $(if ($Pso -eq 'seed') { 'C1' } else { 'W1' }); cold = $false; path = $psoSrc
        sha256 = $(if ($sd.Count) { $sd[0].sha256 } else { $null }); bytes = $(if ($sd.Count) { $sd[0].bytes } else { $null })
        fp = $(if ($h) { $h.fp } else { $null }); shaders = $(if ($h) { $h.shaders } else { $null }); recipes = $(if ($h) { $h.recipes } else { $null })
        fp_expected = $nativeFp; warm_from = $(if ($Pso -eq 'warm') { $psoSrc } else { $null }); stage = $dst; stage_from = $arm.copy; files = $files }
}
function Remove-PsoStage {
    # deletes the stage root pso-stage-<stamp> (the parent of $PsoStage) that this run created; nothing else
    if (-not $PsoStage) { return }
    $root = Split-Path -Parent $PsoStage
    if ((Split-Path -Leaf $root) -notlike 'pso-stage-*') { Say "note: PSO stage root not removed (not a pso-stage-* dir): $root"; return }
    if (-not (Test-Path -LiteralPath $root)) { return }
    try { Remove-Item -LiteralPath $root -Recurse -Force; Say "PSO stage removed: $root" } catch { Say "note: PSO stage not removed ($root): $($_.Exception.Message)" }
}
function Add-PsoRecord([string]$dir, $rec) {
    # run.json "seed_pso": inserted as text before its final '}' (run-game's BOM + layout kept), then parsed back; 0 = ok
    $after = [ordered]@{}
    foreach ($n in @('native-pso-seed.bin', 'cache\native-pso.bin', 'cache\native-pso-recipes.bin')) {
        $p = Join-Path $dir $n
        $after[$n] = $(if (Test-Path -LiteralPath $p -PathType Leaf) { [ordered]@{ bytes = (Get-Item -LiteralPath $p).Length; sha256 = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash } } else { $null })
    }
    $rec['after'] = $after
    $line = $rec | ConvertTo-Json -Depth 5 -Compress
    Say "PSO_SEED $line"
    $jf = Join-Path $dir 'run.json'
    if (-not (Test-Path -LiteralPath $jf -PathType Leaf)) { Say "FAIL PSO: no run.json in $dir"; return 1 }
    $raw = [IO.File]::ReadAllBytes($jf); $bom = ($raw.Length -ge 3) -and ($raw[0] -eq 0xEF) -and ($raw[1] -eq 0xBB) -and ($raw[2] -eq 0xBF)
    $o = if ($bom) { 3 } else { 0 }; $txt = [Text.Encoding]::UTF8.GetString($raw, $o, $raw.Length - $o)
    $i = $txt.LastIndexOf('}')
    if ($i -lt 1 -or $txt.Contains('"seed_pso"')) { Say "FAIL PSO: run.json not patchable ($jf)"; return 1 }
    $nt = $txt.Substring(0, $i).TrimEnd() + ",`r`n    `"seed_pso`":  " + $line + "`r`n" + $txt.Substring($i)
    [IO.File]::WriteAllText($jf, $nt, (New-Object Text.UTF8Encoding($bom)))
    $ok = $false; try { $ok = ((Get-Content -LiteralPath $jf -Raw | ConvertFrom-Json).seed_pso.mode -eq $rec.mode) } catch { }
    if (-not $ok) {
        [IO.File]::WriteAllBytes($jf, $raw); [IO.File]::WriteAllText((Join-Path $dir 'seed_pso.json'), $line, (New-Object Text.UTF8Encoding($false)))
        Say "FAIL PSO: run.json did not parse with seed_pso: restored; the record is in $dir\seed_pso.json"; return 1
    }
    Say "PSO run.json seed_pso recorded: $jf"; 0
}
$PsoStage = ''; $psoRec = $null
if ($Pso) {   # PSO A/B (default off): a per-run stage dir as run-game's -BinDir, so the seed lands only in the new run dir
    $PsoStage = Join-Path $kit "pso-stage-$stamp\$(Split-Path -Leaf $arms[0].copy)"   # K-S1: run.json bin_dir keeps the arm copy's basename
    foreach ($x in @(Get-ChildItem -LiteralPath $kit -Directory -Filter 'pso-stage-*')) { Say "note: stale PSO stage from an earlier run (hard-killed?), not used: $($x.FullName)" }
    $psoRec = New-PsoStage $arms[0] $PsoStage
    if (-not $psoRec) { Remove-PsoStage; exit 2 }
}

$tagBase = if ($Manual) { 'gpman' } elseif ($Explore) { 'gpexp' } elseif ($Cand5) { if ($Dump) { 'gp5d' } else { 'gp5' } } elseif ($Cand6) { 'gp6' } elseif ($CandPw1) { 'gppw1' } else { 'gp' }
if ($Pso) { $tagBase += $(if ($Pso -eq 'seed') { 's' } else { 'w' }) }   # PSO A/B: gps / gpw (gp5s, gp6s, gppw1s, ...): never read as a cold run
function Rg-Args($arm, [string]$root, [string]$trace, [bool]$dry) {
    $x = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rg, '-BinDir', $(if ($PsoStage) { $PsoStage } else { $arm.copy }), '-Seconds', "$Seconds", '-GpuLog',
        '-Tag', "$tagBase-$($arm.name)", '-RunsRoot', $root)
    if (-not $Manual) { $x += @('-InputScript', $route) }   # manual: no vpad, no xinput backend: the game's default SDL input
    $x += @('-Cvar', $arm.cvar)
    if ($arm.trace) {
        $e = "LEGO_NATIVE_TRACE_DIR=$trace"   # run-game splits -Env on ';' (no ';' in these kit paths)
        if ($Dump) { $e += ";LEGO_DUMP_MISSING_SHADERS=$(Join-Path $kit "shader-dumps-$($arm.name)-$stamp")" }
        if ($CandPw1) { $e += ';LEGO_NATIVE_PSO_STATS=1' }   # pre-warm gates (P1 / P10): every candpw1 run (C0 / C1 / W1 alike)
        $x += @('-Env', $e)
    }
    if ($dry) { $x += '-DryRun' }; $x
}
function Cmd-Line([string[]]$x) { 'powershell ' + (($x | ForEach-Object { if ("$_" -match '[\s;]') { "`"$_`"" } else { "$_" } }) -join ' ') }
function Sidecar-Args($arm, [string]$root, [datetime]$t0) {
    $s = @('-B', $psc, '--runs-root', $root, '--tag', "$tagBase-$($arm.name)", '--not-before', $t0.ToString('o'), '--tags-dir', $tags,
        '--timeout', "$($Seconds + 240)", '--delay', '2', '--boot', 'starter')
    foreach ($o in $onSpecs) { $s += @('--on', $o) }
    if (-not $Manual) { $s += '--led-shots'; if ($Zone) { $s += @('--zone', '--zone-delay', '45') } else { $s += @('--then-mark', 'v-replace', '--then-delay', '1', '--then-action', 'replace') } }; $s
}

if ($DryRun) {
    $bad = 0
    foreach ($arm in $arms) {
        $tr = Join-Path $kit "trace-$($arm.tr)-$stamp"
        Say "COMMAND (real run, arm $($arm.name)): $(Cmd-Line (Rg-Args $arm (Join-Path $kit 'runs') $tr $false))"
        $sca = @((Sidecar-Args $arm (Join-Path $kit 'runs') (Get-Date)) | ForEach-Object { if ("$_" -match '\s') { '"' + $_ + '"' } else { "$_" } })
        Say "SIDECAR (real run, arm $($arm.name)): $py $($sca -join ' ')"
        $rc = Run-Logged 'powershell' (Rg-Args $arm $runsRoot $tr $true)
        Say "run-game -DryRun ($($arm.name)) exit $rc"; if ($rc -ne 0) { $bad++ }
        $dd = Join-Path $kit "shader-dumps-$($arm.name)-$stamp"
        if (Test-Path -LiteralPath $dd) { Say "FAIL dryrun left a dump dir: $dd"; $bad++ }
        if ($Pso) {   # PSO A/B: the dry run dir must hold the staged PSO files (sha256 = source); its run.json takes seed_pso
            $dr = @(Get-ChildItem -LiteralPath $runsRoot -Directory -Filter "*-$tagBase-$($arm.name)" | Sort-Object CreationTime | Select-Object -Last 1)
            if (-not $dr.Count) { Say 'FAIL PSO: no dry run dir'; $bad++ }
            else {
                foreach ($pf in $psoRec.files) {
                    $x = Join-Path $dr[0].FullName $pf.name
                    $ok = (Test-Path -LiteralPath $x -PathType Leaf) -and ((Get-FileHash -LiteralPath $x -Algorithm SHA256).Hash -eq $pf.sha256)
                    Say "PSO dry run dir: $($pf.name) $(if ($ok) { 'present, sha256 = source' } else { 'MISSING or DIFFERENT' })"; if (-not $ok) { $bad++ }
                }
                foreach ($bd in @($arm.copy, $arm.pinned)) { foreach ($n in @('native-pso-seed.bin', 'native-pso-seed', 'cache')) { if (Test-Path -LiteralPath (Join-Path $bd $n)) { Say "FAIL PSO: bin dir $bd has $n"; $bad++ } } }
                $bad += Add-PsoRecord $dr[0].FullName $psoRec
            }
        }
    }
    $ErrorActionPreference = 'Continue'
    $h = @(& $py -B $psc --help 2>&1 | ForEach-Object { "$_" }); $hrc = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $okh = ($hrc -eq 0) -and (($h -join ' ') -match '--then-mark') -and (($h -join ' ') -match '--then-action') -and (($h -join ' ') -match '--on ') -and (($h -join ' ') -match '--zone ') -and (($h -join ' ') -match '--led-shots')
    Say "prompt sidecar --help exit $hrc, then-mark/then-action/on/zone/led-shots flags $(if ($okh) { 'present' } else { 'MISSING' })"; if (-not $okh) { $bad++ }
    $rc = Run-Logged $py @('-B', $pst)
    Say "prompt sidecar self-test (fake listener: boot, prompts, ctl place/remove/move/swap/replace/status, route marks, bad --on, zone step + retry/stop, led shots) exit $rc"; if ($rc -ne 0) { $bad++ }
    $tc = "import sys; sys.path.insert(0, r'$(Split-Path -Parent $sidecar)'); import ldtag, toypad_client as tc; t = tc.starter_tags(r'$tags'); print('tags ok: ' + ', '.join('%s id=%d pad=%d index=%d' % (n, ldtag.figure_id(x), p, i) for n, p, i, x in t)); sys.exit(0 if len(t) == 3 else 1)"
    $rc = Run-Logged $py @('-B', '-c', $tc)
    Say "starter tag check exit $rc"; if ($rc -ne 0) { $bad++ }
    $old = Join-Path $ws 'build\agent3\runs\20261122-221447-s4b-20-m1-level'
    $old2 = Join-Path $ws 'build\agent3\runs\20261122-210059-s4b-L0-off-level'
    $rc = Run-Logged 'powershell' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $watch, '-Arm', 'dry', '-OutDir', (Join-Path $kit 'logs\watch-selftest'), '-SelfTest', '-SelfTestCsv', (Join-Path $old 'input.csv'))
    Say "watcher self-test exit $rc"; if ($rc -ne 0) { $bad++ }
    $rc = Run-Logged $py @('-B', $post, '--selftest', $old, '--selftest', $old2, '--out', (Join-Path $kit "logs\post-selftest-$stamp.txt"))
    Say "gameplay_post self-test exit $rc"; if ($rc -ne 0) { $bad++ }
    # native wiring: M16's native4bp smoke run (read-only) as a stand-in native arm (no vortex there: its RESULT FAILs by design)
    $m16 = Join-Path $ws 'build\agent16\smoke4bp'
    $nr = Join-Path $m16 'runs\20261125-174131-smoke-4bp'; $nt = Join-Path $m16 'trace-4bp-20261125-174125'; $ns = Join-Path $m16 'shots\20261125-174125'
    if ((Test-Path -LiteralPath $nr) -and (Test-Path -LiteralPath $nt)) {
        $wo = Join-Path $kit "logs\post-native-wiring-$stamp.txt"
        $rc = Run-Logged $py @('-B', $post, '--arm', "native=$nr,$nt,$ns", '--expect-fp', $wiringFp, '--out', $wo)
        $txt = Get-Content -LiteralPath $wo -Raw -ErrorAction SilentlyContinue
        $ok = ($rc -eq 0) -and ($txt -match 'PASS native fingerprint') -and ($txt -match 'missing draws \(native trace') -and ($txt -match '(?m)^RESULT: ')
        Say "post native wiring (M16 smoke run as stand-in) exit $rc, fingerprint + trace + RESULT $(if ($ok) { 'ok' } else { 'BAD' })"; if (-not $ok) { $bad++ }
    } else { Say 'note: M16 smoke run not found: native wiring test skipped' }
    # word combos that must exit 2 (they exit in the word checks, before the lock, python and any file work)
    foreach ($wc in @('zone manual', 'cand5 manual nativeonly', 'cand5 explore nativeonly', 'cand5 manual dump nativeonly', 'cand5', 'cand5 nativeonly xenosonly', 'dump', 'bogusword',
        'nativeonly cand5 dump', 'nativeonly zone dump', 'cand5 zone dump', 'nativeonly cand5 zone dump xenosonly', 'cand5 explore zone dump nativeonly',
        'cand6', 'cand6 nativeonly xenosonly', 'cand6 manual nativeonly', 'cand6 explore nativeonly', 'cand6 nativeonly zone dump', 'cand6 manual dump nativeonly', 'cand5 cand6 nativeonly zone')) {
        $rc = Run-Logged 'powershell' (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath) + @($wc -split ' '))
        Say "word combo '$wc' exit $rc $(if ($rc -eq 2) { '(expected 2: ok)' } else { '(expected 2: BAD)' })"; if ($rc -ne 2) { $bad++ }
    }
    if ($Pso) {   # PSO A/B word combos that must exit 2 (word + source checks, before the lock and any file work)
        $pm = Join-Path $kit "pso-missing-$stamp.bin"
        foreach ($wc in @("nativeonly psoseed=$pm", 'nativeonly psoseed=', "psoseed=$psoSrc", "nativeonly xenosonly psoseed=$psoSrc", "manual nativeonly psoseed=$psoSrc",
            "explore nativeonly psoseed=$psoSrc", "nativeonly cand5 zone dump psoseed=$psoSrc", "nativeonly psoseed=$psoSrc psowarm=$psoSrc", "nativeonly psowarm=$kit",
            "nativeonly psoseed=$route", "nativeonly psoseed=$env:windir\win.ini", "nativeonly psowarm=$pm")) {
            $rc = Run-Logged 'powershell' (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath) + @($wc -split ' '))
            Say "PSO word combo '$wc' exit $rc $(if ($rc -eq 2) { '(expected 2: ok)' } else { '(expected 2: BAD)' })"; if ($rc -ne 2) { $bad++ }
        }
    }
    if ($CandPw1) {   # candpw1 word combos that must exit 2 (before the lock)
        foreach ($wc in @('candpw1', 'candpw1 nativeonly xenosonly', 'candpw1 manual nativeonly', 'candpw1 explore nativeonly', 'candpw1 cand5 nativeonly zone',
            'candpw1 cand6 nativeonly zone', 'candpw1 nativeonly zone dump')) {
            $rc = Run-Logged 'powershell' (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath) + @($wc -split ' '))
            Say "CANDPW1 word combo '$wc' exit $rc $(if ($rc -eq 2) { '(expected 2: ok)' } else { '(expected 2: BAD)' })"; if ($rc -ne 2) { $bad++ }
        }
    }
    if (Test-Path -LiteralPath $runsRoot) {
        $rp = @(Get-ChildItem -LiteralPath $runsRoot -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
        if ($rp.Count) { Say 'dryrun-runs has reparse points: NOT deleted'; $bad++ } else { Remove-Item -LiteralPath $runsRoot -Recurse -Force; Say 'dryrun-runs removed' }
    }
    if ($Pso) { Remove-PsoStage }
    Say "DRY RUN $(if ($bad) { "FAILED ($bad)" } else { 'ALL PASS' })$(if ($refuse.Count) { " ($($refuse.Count) refusal note(s): a real run now would refuse)" })"
    exit $(if ($bad) { 1 } else { 0 })
}

# --- real run ---
$postArgs = @('-B', $post, '--expect-fp', $nativeFp)
$rcAll = 0
$runStart = Get-Date; $armsDone = $false; $helpers = @()
function Stop-Ours {
    # S2: the run stopped early (error / Ctrl-C). Close OUR game: legodimensions whose exe is under $runsRoot and that
    # started after this run began (the same filter as holdwatch); the handle is taken first and the start time checked
    # again through it. Then the helpers this script started, by their held handles. Nothing else is touched.
    $ErrorActionPreference = 'Continue'
    foreach ($g in @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue)) {
        try {
            if (-not ($g.Path -like "$runsRoot\*")) { continue }
            $null = $g.Handle
            if ($g.StartTime -lt $runStart.AddSeconds(-2)) { continue }
            Say "ABORT cleanup: closing our game pid $($g.Id) ($($g.Path))"
            $null = $g.CloseMainWindow()
            if (-not $g.WaitForExit(30000)) { Say "ABORT cleanup: game pid $($g.Id) still open after 30 s: kill"; $g.Kill(); $null = $g.WaitForExit(15000) }
            Say "ABORT cleanup: game pid $($g.Id) exited: $($g.HasExited)"
        } catch { Say "ABORT cleanup: game pid $($g.Id): $($_.Exception.Message)" }
    }
    foreach ($h in $script:helpers) {
        try { if ($h -and -not $h.HasExited) { Say "ABORT cleanup: stopping helper pid $($h.Id) (started by this script)"; $h.Kill(); $null = $h.WaitForExit(10000) } }
        catch { Say "ABORT cleanup: helper pid $($h.Id): $($_.Exception.Message)" }
    }
}
try {
foreach ($arm in $arms) {
    if (Test-Path -LiteralPath $hold) { Say "WINDOW-HOLD.txt appeared: arm $($arm.name) not started"; $rcAll = 3; break }
    $tr = Join-Path $kit "trace-$($arm.tr)-$stamp"
    $tag = "$tagBase-$($arm.name)"
    $base = Join-Path $kit "logs\$stamp-$($arm.name)"
    $x = Rg-Args $arm $runsRoot $tr $false
    $t0 = Get-Date
    $marker = "$base.hold-abort.txt"
    # holdwatch + sidecar share this console with redirected output (as build\agent3\toypad\explore.ps1): no extra windows
    # N2: holdwatch looks for the game for up to 300 s (run-game's bin mirror + launch can take > 150 s)
    $hp = Start-Process -FilePath 'powershell' -NoNewWindow -PassThru -RedirectStandardOutput "$base.holdwatch.out.txt" -RedirectStandardError "$base.holdwatch.err.txt" `
        -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$hw`"", '-RunsRoot', "`"$runsRoot`"", '-NotBefore', $t0.ToString('o'), '-Marker', "`"$marker`"", '-FindTimeoutSec', '300')
    $null = $hp.Handle; $script:helpers = @($hp)
    $sp = Start-Process -FilePath $py -NoNewWindow -PassThru -RedirectStandardOutput "$base.sidecar.out.txt" -RedirectStandardError "$base.sidecar.err.txt" `
        -ArgumentList @((Sidecar-Args $arm $runsRoot $t0) | ForEach-Object { if ("$_" -match '\s') { "`"$_`"" } else { "$_" } })
    $null = $sp.Handle; $script:helpers += $sp
    $wp = $null
    if (-not $Manual) {   # manual: no marks, so no watcher (the session's screenshots are taken by hand)
        $wp = Start-Process -FilePath 'powershell' -WindowStyle Hidden -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            "`"$watch`"", '-Arm', $arm.name, '-RunsRoot', "`"$runsRoot`"", '-Tag', $tag, '-OutDir', "`"$shots`"", '-Seconds', "$Seconds")
        $null = $wp.Handle; $script:helpers += $wp   # held handles: ExitCode stays readable and Kill() can't hit a reused PID
    }
    Say "arm $($arm.name): holdwatch pid $($hp.Id), sidecar pid $($sp.Id), watcher $(if ($wp) { "pid $($wp.Id)" } else { 'off (manual)' })"
    Say "Toypad ctl dir: <run>\toypad-ctl under $runsRoot (exact path: the ctl-dir line in $base.sidecar.out.txt)"
    Say "START $($arm.name): $(Cmd-Line $x)"
    $rc = Run-Logged 'powershell' $x
    if ($rc -ne 0) { $rcAll = 1 }
    $run = @(Get-ChildItem -LiteralPath $runsRoot -Directory -Filter "*-$tag" | Where-Object { $_.CreationTime -ge $t0.AddSeconds(-5) } | Sort-Object CreationTime | Select-Object -Last 1)
    $runDir = if ($run.Count) { $run[0].FullName } else { '' }
    Say "run-game ($($arm.name)) exit $rc, run $(if ($runDir) { $runDir } else { '?' }), $([int]((Get-Date) - $t0).TotalSeconds) s"
    if ($Pso) { if (-not $runDir) { Say 'FAIL PSO: no run dir: seed_pso not recorded'; $rcAll = 1 } elseif (Add-PsoRecord $runDir $psoRec) { $rcAll = 1 } }
    foreach ($pp in @(@($sp, 'sidecar', 240), @($hp, 'holdwatch', 30), @($wp, 'watcher', 60))) {
        if (-not $pp[0]) { continue }
        if (-not $pp[0].WaitForExit($pp[2] * 1000)) { Say "$($pp[1]) $($pp[0].Id) still running after $($pp[2]) s: stopping it (started by this script)"; try { $pp[0].Kill() } catch { } }
        else { Say "$($pp[1]) exit $($pp[0].ExitCode)" }
    }
    $script:helpers = @()
    if (Test-Path -LiteralPath $marker) { Say "HOLD ABORT: WINDOW-HOLD.txt appeared during arm $($arm.name) (holdwatch stopped the game)"; $rcAll = 3 }
    if ($runDir) { $postArgs += @('--arm', "$($arm.name)=$runDir,$(if ($arm.trace) { $tr }),$shots") }
    if ($rcAll -eq 3) { break }
}
$armsDone = $true
} finally {
    if (-not $armsDone) { Say 'ABORTED (error or Ctrl-C) during an arm: cleanup of what this run started'; Stop-Ours }
    if ($Pso) { Remove-PsoStage }
}
if ($Manual) {   # no marks -> no post report; the run dir (game.log, toypad-events.csv, user\) is the record
    Set-Content -LiteralPath (Join-Path $kit 'LATEST.txt') -Value "$stamp manual exit=$rcAll runs=$runsRoot (no post)$(if ($Dump) { ' DIAGNOSTIC dump on, timing invalid' })" -Encoding ascii
    Say "GAMEPLAY MANUAL DONE: run-game $(if ($rcAll) { "exit code $rcAll" } else { 'exit 0' }); no post (manual session)"
    exit $rcAll
}
$postOut = Join-Path $kit "post\gameplay-$stamp.txt"
$postArgs += @('--out', $postOut)
$prc = Run-Logged $py $postArgs
$verdict = (Select-String -LiteralPath $postOut -Pattern '^RESULT: ' -ErrorAction SilentlyContinue | Select-Object -Last 1).Line
$sums = Join-Path $kit "post\SHA256SUMS-$stamp.txt"
$items = @(Get-Item -LiteralPath $postOut -ErrorAction SilentlyContinue)
if (Test-Path -LiteralPath $shots) { $items += Get-ChildItem -LiteralPath $shots -File }
$items | ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)  $($_.Length)  $($_.FullName.Substring($ws.Length + 1))" } | Set-Content -LiteralPath $sums -Encoding ascii
Set-Content -LiteralPath (Join-Path $kit 'LATEST.txt') -Value "$stamp $(if ($Explore) { 'explore' } else { 'route' })$(if ($Cand5) { ' cand5' })$(if ($Cand6) { ' cand6' })$(if ($CandPw1) { ' candpw1' })$(if ($Pso) { " pso$Pso" })$(if ($Dump) { ' DIAGNOSTIC dump on, timing invalid' }) exit=$rcAll post=$prc shots=$shots report=$postOut $verdict" -Encoding ascii
Say "GAMEPLAY DONE: run-game $(if ($rcAll) { "exit code $rcAll" } else { 'exit 0' }); post exit $prc; $verdict; shots $shots; report $postOut"
exit $(if ($rcAll -ne 0 -or $prc -ne 0) { $(if ($rcAll -eq 3) { 3 } else { 1 }) } else { 0 })
