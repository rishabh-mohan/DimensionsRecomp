# window-ab6.ps1 - AB6 timed A/B window (M8, 2026-11-26): native6pack (n6) vs native4bp (nat), perf-bilinear, attract-long
# route, warm per-bin PSO cache. Copy of window-s5.ps1 (112FD183) with the AB6 names, pins and one added check. Started
# by RUN-AB6.cmd (the Overseer's waiter). Self-contained, no prompts, exits by itself:
#   prechecks (PINS-AB6.txt, verify-bins + pinned MANIFEST sha256 per bin, harness toml + present_effect 'bilinear' ==
#   perf-bilinear.toml, no game, no Agent 8 runner, WINDOW-HOLD.txt, day launcher not busy, interactive desktop)
#   -> ab6-run-matrix.ps1 -Matrix matrix-ab6.json -NoPrompt -OutDir build\agent8\s5\matrix\ab6-<stamp>
#   -> exit code of the matrix (0 all OK, 1 some run not OK, 2 matrix error, 3 refused by a precheck).
# Words (any order): dryrun (prechecks reported, not enforced, then -PlanOnly; no game), allowhidden.
$ErrorActionPreference = 'Stop'
$words = @($args | ForEach-Object { "$_".ToLower().TrimStart('-') })
$DryRun = $words -contains 'dryrun'; $AllowHidden = $words -contains 'allowhidden'
$kit = $PSScriptRoot
$ws = (Resolve-Path (Join-Path $kit '..\..\..')).Path
$matrix = Join-Path $kit 'matrix-ab6.json'
$rm = Join-Path $kit 'ab6-run-matrix.ps1'
$vb = Join-Path $ws 'build\agent2\session3\verify-bins.py'
New-Item -ItemType Directory -Force -Path (Join-Path $kit 'logs') | Out-Null
$stamp = Get-Date -Format yyyyMMdd-HHmm
$log = Join-Path $kit "logs\window-ab6-$(if ($DryRun) { 'dryrun-' })$stamp.txt"
function Say([string]$s) { $l = "[window-ab6 $(Get-Date -Format HH:mm:ss)] $s"; Write-Host $l; Add-Content -LiteralPath $log -Value $l }
function Run-Logged([string]$exe, [string[]]$argv) {
    $ErrorActionPreference = 'Continue'   # native stderr through 2>&1 must not throw (PS 5.1)
    & $exe @argv 2>&1 | ForEach-Object { $l = "$_"; Write-Host $l; Add-Content -LiteralPath $log -Value $l }
    $LASTEXITCODE
}
# Pinned bins: MANIFEST.txt sha256 (Overseer 2026-11-26 12:27): native6pack exe F5816ABE, fp e5c874ca2b87a59d;
# native4bp (= bin-native MANIFEST) exe FA761654, fp 39129c4c059be5f0.
$pins = @(
    [pscustomobject]@{ bin = 'build\agent16\pack\native6pack-bin'; pin = '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6' },
    [pscustomobject]@{ bin = 'build\agent16\pack\native4bp-bin'; pin = 'C518152026695279993085A8497E7B14D318C1DFF54B57F2767670B90A7AA690' })
Say "AB6 window $(if ($DryRun) { 'DRY RUN (no game)' } else { 'REAL RUN' }); matrix $matrix"
Say "WS $ws; matrix sha256 $((Get-FileHash -LiteralPath $matrix -Algorithm SHA256).Hash.Substring(0,16)); runner sha256 $((Get-FileHash -LiteralPath $rm -Algorithm SHA256).Hash.Substring(0,16))"

$fail = @(); $refuse = @()
# Rated files: PINS-AB6.txt (sha256 + path relative to this folder). RUN-AB6.cmd pins PINS-AB6.txt itself and checks
# every line before it starts this script; this repeats the per-file check so a direct start is held to it too.
$pinsFile = Join-Path $kit 'PINS-AB6.txt'
if (-not (Test-Path -LiteralPath $pinsFile)) { $fail += "missing $pinsFile" }
else {
    foreach ($l in @(Get-Content -LiteralPath $pinsFile)) {
        if ($l -notmatch '^([0-9A-Fa-f]{64})\s+(\S.*)$') { continue }
        $pf = Join-Path $kit $Matches[2].Trim(); $want = $Matches[1].ToUpperInvariant()
        if (-not (Test-Path -LiteralPath $pf -PathType Leaf)) { $refuse += "rated file missing: $($Matches[2].Trim())" }
        elseif ((Get-FileHash -LiteralPath $pf -Algorithm SHA256).Hash -ne $want) { $refuse += "rated file changed: $($Matches[2].Trim()) (sha256 is not $($want.Substring(0,16)))" }
    }
    Say "rated files: PINS-AB6.txt sha256 $((Get-FileHash -LiteralPath $pinsFile -Algorithm SHA256).Hash.Substring(0,16)), $(@(Get-Content -LiteralPath $pinsFile | Where-Object { $_ -match '^[0-9A-Fa-f]{64}\s' }).Count) files checked"
}
$htoml = Join-Path $ws 'harness\legodimensions.toml'
$pbtoml = Join-Path $ws 'build\agent2\s5\native-fsr1\perf-bilinear.toml'
foreach ($p in @($matrix, $rm, (Join-Path $kit 'run-timing.ps1'), (Join-Path $kit 'score3d.py'), $vb, (Join-Path $ws 'harness\routes\attract-long.txt'), (Join-Path $ws 'harness\nvml.cs'), (Join-Path $ws 'build\agent3\vpad\xinput1_4.dll'), $htoml, $pbtoml)) {
    if (-not (Test-Path -LiteralPath $p)) { $fail += "missing $p" }
}
foreach ($b in $pins) { foreach ($f in @('legodimensions.exe', 'MANIFEST.txt')) { $p = Join-Path (Join-Path $ws $b.bin) $f; if (-not (Test-Path -LiteralPath $p)) { $fail += "missing $p" } } }
if ($fail.Count) { $fail | ForEach-Object { Say "FAIL $_" }; exit 2 }
# AB6: the run toml (common.ps1 Write-RunToml: harness toml, present_effect line replaced by the arm's toml value) must
# equal perf-bilinear.toml apart from user_data_root (set per run); line endings and trailing blanks normalised.
$ht = [IO.File]::ReadAllText($htoml)
$ht = [regex]::Replace($ht, '(?m)^present_effect[ \t]*=[^\r\n]*', "present_effect = 'bilinear'")
$norm = { param($x) ((($x -replace "`r`n", "`n") -split "`n") | Where-Object { $_ -notmatch '^user_data_root[ \t]*=' } | ForEach-Object { $_.TrimEnd() }) -join "`n" }
$tomlEq = ((& $norm $ht).TrimEnd() -ceq (& $norm ([IO.File]::ReadAllText($pbtoml))).TrimEnd())
Say "toml: harness legodimensions.toml + present_effect 'bilinear' $(if ($tomlEq) { '== perf-bilinear.toml' } else { 'DIFFERS from perf-bilinear.toml' }) (perf-bilinear sha256 $((Get-FileHash -LiteralPath $pbtoml -Algorithm SHA256).Hash.Substring(0,16)))"
if (-not $tomlEq) { $refuse += 'run toml would differ from perf-bilinear.toml' }
foreach ($b in $pins) {
    $abs = Join-Path $ws $b.bin
    $rc = Run-Logged 'python' @('-B', $vb, $abs)
    if ($rc -ne 0) { $refuse += "verify-bins FAIL for $($b.bin) (exit $rc)" }
    $ms = (Get-FileHash -LiteralPath (Join-Path $abs 'MANIFEST.txt') -Algorithm SHA256).Hash
    Say "$($b.bin): MANIFEST sha256 $($ms.Substring(0,16)) $(if ($ms -eq $b.pin) { '= pin' } else { 'NOT the pin ' + $b.pin.Substring(0,16) })"
    if ($ms -ne $b.pin) { $refuse += "$($b.bin) MANIFEST sha256 is not the pin" }
}
$hold = Join-Path $ws 'perf-notes\WINDOW-HOLD.txt'
if (Test-Path -LiteralPath $hold) { $refuse += "WINDOW-HOLD.txt present: $((Get-Content -LiteralPath $hold -TotalCount 1))" }
$stateFile = Join-Path $ws 'bench\agent5\day\status\state.txt'
if (Test-Path -LiteralPath $stateFile) {
    $st = (Get-Content -LiteralPath $stateFile -TotalCount 1)
    Say "day launcher: $st"
    if ($st -match '(?i)waiting-for-quiet|\brunning\b') { $refuse += "day launcher busy ($st)" }
}
$g = @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue)
if ($g.Count) { $refuse += "a game is running (pid $(($g | ForEach-Object Id) -join ','))" }
. (Join-Path $ws 'harness\guard.ps1')
$runners = @(Get-ActiveRunners)
if ($runners.Count) { $refuse += "Agent 8 runner active: $($runners -join '; ')" }
Add-Type -Path (Join-Path $ws 'harness\winhelper.cs') -ReferencedAssemblies System.Drawing
$desk = [LdHarness]::DesktopName()
Say "desktop $desk $(if ($desk -eq 'Default') { '(interactive: visible)' } else { '(hidden: not visible to the user)' })"
if ($desk -ne 'Default' -and -not $AllowHidden) { $refuse += "not on the interactive desktop ($desk)" }
if ($refuse.Count) {
    $refuse | ForEach-Object { Say "$(if ($DryRun) { 'note (a real run would refuse)' } else { 'REFUSED' }): $_" }
    if (-not $DryRun) { exit 3 }
}

$out = Join-Path $kit "matrix\ab6-$stamp"
$rmArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rm, '-Matrix', $matrix, '-NoPrompt', '-OutDir', $out)
if ($DryRun) { $rmArgs += '-PlanOnly' }
Say "START $(Get-Date -Format HH:mm:ss): powershell $($rmArgs -join ' ')"
$rc = Run-Logged 'powershell' $rmArgs
Say "runner exit $rc$(if (-not $DryRun) { "; out $out (results.csv, summary.md, summary3d.md)" })"
if (-not $DryRun -and (Test-Path -LiteralPath (Join-Path $out 'summary3d.md'))) { Get-Content -LiteralPath (Join-Path $out 'summary3d.md') -TotalCount 12 | ForEach-Object { Say $_ } }
Say "WINDOW-AB6 DONE exit $rc$(if ($DryRun -and $refuse.Count) { " (dry run: $($refuse.Count) precheck note(s) above would REFUSE a real run)" } elseif ($DryRun) { ' (dry run: ALL PASS)' })"
exit $rc
