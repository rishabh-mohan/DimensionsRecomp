# shadow-dryrun.ps1 - the HEAVY "OFF is identical" dryrun proof for prewarm\new\gameplay-run.ps1, run in a SHADOW kit
# (build\agent3\prewarm itself: 3 levels below the WS like the live kit, so $ws resolves the same). It never touches the
# live kit (no live gameplay-run.ps1 / RUN-*.cmd, no live bin-native, no live logs\gameplay.lock): the shadow kit has
# its own copies of the kit files (sha256 = live), its own bin-native copy (Sync-Copy from the pinned native6pack-bin,
# read-only), lock, logs, dryrun-runs. No game: dryrun only (run-game -DryRun).
# Without -Go it only prints the plan. With -Go (needs the Overseer's release: ~1.5 GB of reads per dryrun, x5):
#   D1 old OFF (warm-up: fills the shadow bin-native), D2 old OFF, D3 new OFF  -> D2 vs D3 log diff (normalised stamps/times)
#   D4 new psoseed=<seed stand-in>, D5 new psowarm=<shadow C1 run dir>       -> DRY RUN ALL PASS + the PSO checks
# Words for every dryrun: 'dryrun nativeonly zone' (the real A/B route: nativeonly zone; cand6 not needed, it is the default bin).
# -CandPw1 (after the candpw1 pin; new\ must be the pinned build): P1 candpw1 OFF (warm-up: fills the shadow bin-nativepw1 from
#   the pinned build\agent2\prewarm1-bin, read-only), P2 candpw1 psoseed=build\agent2\prewarm1-seed\native-pso-seed.bin
#   (stand-in if absent), P3 candpw1 psowarm=<shadow C1 run dir> -> DRY RUN ALL PASS + CANDPW1 / exe pin / PSO stage lines.
param([switch]$Go, [switch]$Keep, [switch]$CandPw1)
$ErrorActionPreference = 'Stop'
$d = $PSScriptRoot; $ws = (Resolve-Path (Join-Path $d '..\..\..')).Path; $k = Join-Path $ws 'build\agent3\gameplay'
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
$kitFiles = @('gameplay-watch.ps1', 'gameplay_post.py', 'gen_gameplay_route.py', 'explore-route.txt', 'gameplay-route.txt', 'prompt_sidecar.py', 'selftest_prompt.py', 'tags\batman.bin', 'tags\gandalf.bin', 'tags\wyldstyle.bin')
$seed = Join-Path $d 'fixtures\seed-standin-090944-recipes.bin'
$eRun = Join-Path $k 'runs\20261126-090944-gp6-native'
$c1 = Join-Path $d 'runs\shadow-c1-gps-native'
$words = @('dryrun', 'nativeonly', 'zone')
$plan = @(
    @{ id = 'D1'; s = 'old\gameplay-run.ps1'; extra = @(); note = 'old OFF warm-up (fills the shadow bin-native)' },
    @{ id = 'D2'; s = 'old\gameplay-run.ps1'; extra = @(); note = 'old OFF' },
    @{ id = 'D3'; s = 'new\gameplay-run.ps1'; extra = @(); note = 'new OFF' },
    @{ id = 'D4'; s = 'new\gameplay-run.ps1'; extra = @("psoseed=$($seed.Substring($ws.Length + 1))"); note = 'new C1 (psoseed= stand-in, WS-relative)' },
    @{ id = 'D5'; s = 'new\gameplay-run.ps1'; extra = @("psowarm=$c1"); note = 'new W1 (psowarm= shadow C1 run dir)' })
if ($CandPw1) {
    $pwSeed = 'build\agent2\prewarm1-seed\native-pso-seed.bin'
    if (-not (Test-Path -LiteralPath (Join-Path $ws $pwSeed) -PathType Leaf)) { $pwSeed = $seed.Substring($ws.Length + 1) }
    $plan = @(
        @{ id = 'P1'; s = 'new\gameplay-run.ps1'; extra = @('candpw1'); note = 'candpw1 C0 OFF warm-up (fills the shadow bin-nativepw1)' },
        @{ id = 'P2'; s = 'new\gameplay-run.ps1'; extra = @('candpw1', "psoseed=$pwSeed"); note = "candpw1 C1 (psoseed=$pwSeed)" },
        @{ id = 'P3'; s = 'new\gameplay-run.ps1'; extra = @('candpw1', "psowarm=$c1"); note = 'candpw1 W1 (psowarm= shadow C1 run dir)' })
}
"shadow kit: $d"
foreach ($p in $plan) { "$($p.id) $($p.note): powershell -File $d\shadow-run.ps1 (= $($p.s)) $(($words + $p.extra) -join ' ')" }
if (-not $Go) { 'plan only (no -Go): nothing done'; exit 0 }
if ($CandPw1 -and (Select-String -LiteralPath (Join-Path $d 'new\gameplay-run.ps1') -SimpleMatch "`$Pw1Manifest = ''; `$Pw1Exe = ''; `$Pw1Fp = ''" -Quiet)) { 'REFUSED: new\gameplay-run.ps1 is not pinned for candpw1 yet'; exit 3 }

# --- guards: nothing else of ours running, no game ---
if (@(Get-Process -Name legodimensions -ErrorAction SilentlyContinue).Count) { 'REFUSED: a game is running'; exit 3 }
$kp = @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and "$($_.CommandLine)" -match '(?i)gameplay-run\.ps1|shadow-run\.ps1|RUN-(GAMEPLAY|EXPLORE|MANUAL)\.cmd' })
if ($kp.Count) { "REFUSED: kit processes running: $(($kp | ForEach-Object { "$($_.Name) $($_.ProcessId)" }) -join '; ')"; exit 3 }
# --- shadow kit files (sha256 = live) ---
New-Item -ItemType Directory -Force -Path (Join-Path $d 'tags'), (Join-Path $d 'runs') | Out-Null
foreach ($f in $kitFiles) { [IO.File]::Copy((Join-Path $k $f), (Join-Path $d $f), $true); if ((Sha (Join-Path $d $f)) -ne (Sha (Join-Path $k $f))) { "FAIL copy $f"; exit 2 } }
if (-not (Test-Path -LiteralPath $seed)) { New-Item -ItemType Directory -Force -Path (Split-Path $seed) | Out-Null; [IO.File]::Copy((Join-Path $eRun 'cache\native-pso-recipes.bin'), $seed) }
New-Item -ItemType Directory -Force -Path (Join-Path $c1 'cache') | Out-Null   # a C1-like run dir: E run's real cache + the seed stand-in
foreach ($n in 'native-pso.bin', 'native-pso-recipes.bin') { [IO.File]::Copy((Join-Path $eRun "cache\$n"), (Join-Path $c1 "cache\$n"), $true) }
[IO.File]::Copy($seed, (Join-Path $c1 'native-pso-seed.bin'), $true)
$res = @()
foreach ($p in $plan) {
    [IO.File]::Copy((Join-Path $d $p.s), (Join-Path $d 'shadow-run.ps1'), $true)
    $out = Join-Path $d "shadow-$($p.id).txt"
    $pr = Start-Process powershell -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $d 'shadow-run.ps1')) + $words + $p.extra) -RedirectStandardOutput $out -RedirectStandardError "$out.err" -PassThru -WindowStyle Hidden
    $null = $pr.Handle; try { $pr.PriorityClass = 'BelowNormal' } catch { }; $pr.WaitForExit()
    $last = (Get-Content -LiteralPath $out | Select-String 'DRY RUN (ALL PASS|FAILED)' | Select-Object -Last 1).Line
    $res += "$($p.id) $($p.note): exit $($pr.ExitCode); $last"
    $binDirs = if ($CandPw1) { @((Join-Path $d 'bin-nativepw1'), (Join-Path $ws 'build\agent2\prewarm1-bin')) } else { @((Join-Path $d 'bin-native'), (Join-Path $ws 'build\agent16\pack\native6pack-bin')) }
    foreach ($n in @('native-pso-seed.bin', 'native-pso-seed', 'cache')) { foreach ($bd in $binDirs) { if (Test-Path -LiteralPath (Join-Path $bd $n)) { $res += "  FAIL bin dir $bd has $n" } } }
    if (@(Get-ChildItem -LiteralPath $d -Directory -Filter 'pso-stage-*').Count) { $res += '  FAIL a pso-stage dir was left behind' }
    if ($CandPw1) {
        $o = Get-Content -LiteralPath $out
        $want = @('\] CANDPW1: native arm = ', 'candpw1 pinned exe sha256 [0-9A-F]{64} = pin', 'native pinned MANIFEST sha256 [0-9A-F]{16} = pin', 'COMMAND \(real run, arm native\): .*;LEGO_NATIVE_PSO_STATS=1', '^env .*LEGO_NATIVE_PSO_STATS=1')
        if ($p.extra -match '^pso') { $want += '\] PSO stage .*pso-stage-\d{8}-\d{6}\\bin-nativepw1', 'PSO stage removed: ' }
        foreach ($w in $want) { $res += "  $(if (@($o | Where-Object { $_ -match $w }).Count) { 'ok  ' } else { 'FAIL' }) line /$w/" }
    }
}
if ($CandPw1) { $res += 'candpw1 mode: no old/new comparison (candpw1 is new only)' }
else {
function Norm([string]$f) { @(Get-Content -LiteralPath $f | ForEach-Object { $_ -replace '\[gameplay \d\d:\d\d:\d\d\]', '[gameplay T]' -replace '\d{8}-\d{6}', 'STAMP' -replace '\d+ copied now', 'N copied now' -replace 'RAM free [\d.]+ GB', 'RAM free X GB' -replace '(?i)--not-before \S+', '--not-before T' -replace 'pid \d+', 'pid N' }) }
$a = Norm (Join-Path $d 'shadow-D2.txt'); $b = Norm (Join-Path $d 'shadow-D3.txt')
$dl = @(Compare-Object $a $b -SyncWindow 5)
$res += "D2 (old OFF) vs D3 (new OFF) normalised dryrun output: $($a.Count) vs $($b.Count) lines, $($dl.Count) differing lines $(if ($dl.Count) { '(listed below)' } else { '(IDENTICAL)' })"
$res += @($dl | ForEach-Object { "  $($_.SideIndicator) $($_.InputObject)" })
}
$rep = Join-Path $d $(if ($CandPw1) { 'shadow-candpw1-report.txt' } else { 'shadow-dryrun-report.txt' })
$res | Set-Content -LiteralPath $rep -Encoding ascii; $res
if (-not $Keep) { foreach ($x in @('bin-native', 'bin-nativepw1', 'runs', 'dryrun-runs', 'shadow-run.ps1', 'tags') + $kitFiles) { $p = Join-Path $d $x; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force } } }
