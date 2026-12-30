# APPLY-PROMOTE6.ps1 - M2 (S5, 2026-11-26): promote native6pack-bin to the default native bin (PLAN.md in this dir).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File build\agent2\promote6\APPLY-PROMOTE6.ps1            check only (default)
#   ... APPLY-PROMOTE6.ps1 -Go                    apply   (only after the Overseer's GO)
#   ... APPLY-PROMOTE6.ps1 -Rollback              rollback check only
#   ... APPLY-PROMOTE6.ps1 -Rollback -Go          rollback
#   -NoLatest   do not touch build\agent16\pack\LATEST-bin.txt / LATEST-pack.txt (both directions)
#
# Apply  : (1) back up LATEST-bin/LATEST-pack to promote6\backup\<stamp>\ (sha-checked)
#          (2) RENAME build\agent3\gameplay\bin-native -> bin-native4bp (kept intact, never deleted)
#          (3) new bin-native = file-by-file copy of build\agent16\pack\native6pack-bin (each sha256 = source)
#          (4) write LATEST-bin / LATEST-pack (the lines native6pack.py logged as "not written", LF, no BOM)
#          (5) post: verify-bins on native6pack-bin, native4bp-bin, bin-native, bin-native4bp = 0 FAIL; pinned MANIFESTs
#              unchanged; record promote6\PROMOTED-<stamp>.txt
# Rollback: bin-native -> bin-native6-parked-<stamp> (never deleted), bin-native4bp -> bin-native, LATEST-* restored
#          from the newest promote6\backup\<stamp>\ (sha = the old pins).
# Pinned dirs build\agent16\pack\native6pack-bin and native4bp-bin are only read, in both directions.
# Refuses (exit 3): a legodimensions process, WINDOW-HOLD.txt / WINDOW-GO.txt, a running gameplay-run / window-* /
#   run-matrix / run-timing shell, the gameplay kit lock held, the day launcher busy.
# Exit: 0 OK; 2 a pre-check failed (nothing written); 3 refused; 4 an action failed (auto-revert attempted, see log).
param([switch]$Go, [switch]$Rollback, [switch]$NoLatest)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$ws = (Resolve-Path (Join-Path $here '..\..\..')).Path
$stamp = Get-Date -Format yyyyMMdd-HHmmss
New-Item -ItemType Directory -Force -Path (Join-Path $here 'logs') | Out-Null
$log = Join-Path $here ("logs\{0}-{1}{2}.txt" -f $(if ($Rollback) { 'rollback' } else { 'apply' }), $(if ($Go) { '' } else { 'check-' }), $stamp)
function Say([string]$s) { $l = "[promote6 $(Get-Date -Format HH:mm:ss)] $s"; Write-Host $l; Add-Content -LiteralPath $log -Value $l -Encoding UTF8 }

# --- pins ---
$SRC      = Join-Path $ws 'build\agent16\pack\native6pack-bin'
$SRC_MF   = '431406281CD9CCBCC26D7E07A9D5FE91CEEDFE79D0EBA89CA7D01B60363B8B0E'
$SRC_EXE  = '542E7AE95B6C5366778D82743C97379C9CAE4BCB294967AC78FB5BB8398F9673'
$SRC_FP   = 'e5c874ca2b87a59d'
$OLD      = Join-Path $ws 'build\agent16\pack\native4bp-bin'
$OLD_MF   = 'A714DE651B1EBC1A680B4C7C1CAA503A22C94032ADDBF7F3F0CD59D53C2E4DA7'
$OLD_EXE  = '194016EE792E880D9E6BBB949548E4BEEC58EED819F34A87CE4210EF3EDEF121'
$LIVE     = Join-Path $ws 'build\agent3\gameplay\bin-native'
$BAK      = Join-Path $ws 'build\agent3\gameplay\bin-native4bp'
$LBIN     = Join-Path $ws 'build\agent16\pack\LATEST-bin.txt'
$LPACK    = Join-Path $ws 'build\agent16\pack\LATEST-pack.txt'
$LBIN_OLD  = '0726FD17DAB3D5B8EE62379FE7BD5C955709136DFD1469EEA4937E7DDCBC313F'
$LPACK_OLD = '84ED5B016BB56B2E2D1AE632060FB7067BCDD482EAA379233E95DF80AAB5BF5A'
$LBIN_TXT  = "native6pack-bin PASS 08:57:11 MANIFEST=$SRC_MF fingerprint=$SRC_FP pack=build\agent16\pack\run-20261126-085430`n"
$LPACK_TXT = "run-20261126-085430 PASS 08:54:44 containers=148 input=<workspace>\build\agent16\dump\pack-input-combined6-20261126-084753`n"
$LBIN_NEW  = 'A67F53C850C5D2CBFF6B0022BA246F721865408AF4A5752E38BF8FD1ED51DA67'
$LPACK_NEW = 'E4E3079E50008E9EF42329B20816445F9E0A978633D7BAFA3A40712DC13D760E'
$VB = Join-Path $ws 'build\agent2\session3\verify-bins.py'
$VB_SHA = '80FF4C5F581C4B1BC02C8E98039CBA6A62BEB4CE5F0E267885F9DA7F17C9B95E'

function FH([string]$p) { if (Test-Path -LiteralPath $p -PathType Leaf) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash } else { 'MISSING' } }
function S16([string]$h) { if ($h.Length -ge 16) { $h.Substring(0, 16) } else { $h } }
function VerifyBins([string[]]$dirs) {
    $ErrorActionPreference = 'Continue'
    & $py -B $VB @dirs 2>&1 | ForEach-Object { Say "  $_" }
    $rc = $LASTEXITCODE; $ErrorActionPreference = 'Stop'; $rc
}
function MfPin([string]$dir, [string]$want, [string]$name) {
    $h = FH (Join-Path $dir 'MANIFEST.txt'); $ok = ($h -eq $want)
    Say "$name MANIFEST $(S16 $h) $(if ($ok) { '= pin' } else { 'NOT the pin ' + (S16 $want) })"; $ok
}
function WriteLf([string]$p, [string]$txt) { [IO.File]::WriteAllText($p, $txt, (New-Object Text.UTF8Encoding $false)) }

Say "mode $(if ($Rollback) { 'ROLLBACK' } else { 'APPLY' }) $(if ($Go) { 'GO (writes)' } else { 'CHECK ONLY (no writes outside promote6\logs)' })$(if ($NoLatest) { '; -NoLatest' })"
Say "WS $ws; script sha256 $(FH $PSCommandPath)"

# --- guards (exit 3) ---
$refuse = @()
$g = @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue)
if ($g.Count) { $refuse += "a game is running (pid $(($g | ForEach-Object Id) -join ','))" }
foreach ($f in 'WINDOW-HOLD.txt', 'WINDOW-GO.txt') { if (Test-Path -LiteralPath (Join-Path $ws "perf-notes\$f")) { $refuse += "perf-notes\$f present" } }
$busy = @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.Name -match '^(?i)(powershell|pwsh|cmd)\.exe$' -and
    "$($_.CommandLine)" -match '(?i)(-File\s+"?[^"]*(gameplay-run|window-[a-z0-9]+|run-matrix|run-timing)\.ps1)|(RUN-(GAMEPLAY|EXPLORE|MANUAL|WINDOW|AB6)[^\s"]*\.cmd)' })
if ($busy.Count) { $refuse += "kit/window running: $(($busy | ForEach-Object { "$($_.Name) pid $($_.ProcessId)" }) -join '; ')" }
$lockPath = Join-Path $ws 'build\agent3\gameplay\logs\gameplay.lock'
if (Test-Path -LiteralPath $lockPath) {
    try { $lk = [IO.File]::Open($lockPath, 'Open', 'Read', 'None'); $lk.Close() } catch { $refuse += 'gameplay kit lock held (a gameplay-run instance is active)' }
}
$stateFile = Join-Path $ws 'bench\agent5\day\status\state.txt'
if (Test-Path -LiteralPath $stateFile) { $st = Get-Content -LiteralPath $stateFile -TotalCount 1; if ($st -match '(?i)waiting-for-quiet|\brunning\b') { $refuse += "day launcher busy ($st)" } }
if ($refuse.Count) { $refuse | ForEach-Object { Say "REFUSED: $_" }; exit 3 }
Say 'guards: no game, no HOLD/GO file, no kit/window shell, kit lock free, day launcher idle'

# --- pre-checks (exit 2, nothing written) ---
$ErrorActionPreference = 'Continue'
$py = "$(& python -B -c 'import sys; print(sys.executable)' 2>$null | Select-Object -Last 1)".Trim()
$ErrorActionPreference = 'Stop'
$fail = @()
if (-not $py -or -not (Test-Path -LiteralPath $py -PathType Leaf)) { Say "FAIL python not found ('$py')"; exit 2 }
if ((FH $VB) -ne $VB_SHA) { $fail += "verify-bins.py sha $(S16 (FH $VB)) != $(S16 $VB_SHA)" }
if (-not (MfPin $SRC $SRC_MF 'native6pack-bin (pinned source)')) { $fail += 'source MANIFEST' }
if ((FH (Join-Path $SRC 'legodimensions.exe')) -ne $SRC_EXE) { $fail += 'source exe sha' }
if (-not (Select-String -LiteralPath (Join-Path $SRC 'MANIFEST.txt') -SimpleMatch "fingerprint $SRC_FP" -Quiet)) { $fail += "source MANIFEST lacks fingerprint $SRC_FP" }
if (@(Get-ChildItem -LiteralPath $SRC -Directory).Count) { $fail += 'source has subdirectories' }
if (-not (MfPin $OLD $OLD_MF 'native4bp-bin (pinned old)')) { $fail += 'old pinned MANIFEST' }
if ((FH (Join-Path $OLD 'legodimensions.exe')) -ne $OLD_EXE) { $fail += 'old pinned exe sha' }
if (-not $Rollback) {
    if (-not (Test-Path -LiteralPath $LIVE)) { $fail += "missing $LIVE" } elseif (-not (MfPin $LIVE $OLD_MF 'bin-native (live, expected native4bp)')) { $fail += 'bin-native is not native4bp' }
    if (Test-Path -LiteralPath $BAK) { $fail += "$BAK already exists (never overwritten)" }
    if (-not $NoLatest) {
        if ((FH $LBIN) -ne $LBIN_OLD) { $fail += "LATEST-bin.txt $(S16 (FH $LBIN)) != old pin $(S16 $LBIN_OLD)" }
        if ((FH $LPACK) -ne $LPACK_OLD) { $fail += "LATEST-pack.txt $(S16 (FH $LPACK)) != old pin $(S16 $LPACK_OLD)" }
        if (-not (Test-Path -LiteralPath (Join-Path $ws 'build\agent16\pack\run-20261126-085430'))) { $fail += 'pack run-20261126-085430 missing' }
    }
    $vdirs = @($SRC, $OLD) + $(if (Test-Path -LiteralPath $LIVE) { @($LIVE) } else { @() })
} else {
    if (-not (Test-Path -LiteralPath $BAK)) { $fail += "missing $BAK (nothing to roll back to)" } elseif (-not (MfPin $BAK $OLD_MF 'bin-native4bp (backup)')) { $fail += 'backup is not native4bp' }
    if (-not (Test-Path -LiteralPath $LIVE)) { $fail += "missing $LIVE" } elseif (-not (MfPin $LIVE $SRC_MF 'bin-native (live, expected native6pack)')) { $fail += 'bin-native is not native6pack' }
    $bk = @(Get-ChildItem -LiteralPath (Join-Path $here 'backup') -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if (-not $NoLatest) {
        if (-not $bk.Count) { $fail += 'no promote6\backup\<stamp> dir' }
        else {
            $bkd = $bk[0].FullName; Say "LATEST backup dir $bkd"
            if ((FH (Join-Path $bkd 'LATEST-bin.txt')) -ne $LBIN_OLD) { $fail += 'backup LATEST-bin.txt != old pin' }
            if ((FH (Join-Path $bkd 'LATEST-pack.txt')) -ne $LPACK_OLD) { $fail += 'backup LATEST-pack.txt != old pin' }
        }
        if ((FH $LBIN) -ne $LBIN_NEW) { Say "note: live LATEST-bin.txt $(S16 (FH $LBIN)) is not the promote6 line $(S16 $LBIN_NEW) (restored anyway)" }
        if ((FH $LPACK) -ne $LPACK_NEW) { Say "note: live LATEST-pack.txt $(S16 (FH $LPACK)) is not the promote6 line $(S16 $LPACK_NEW) (restored anyway)" }
    }
    $vdirs = @($SRC, $OLD) + @(@($LIVE, $BAK) | Where-Object { Test-Path -LiteralPath $_ })
}
Say "verify-bins (pre) on $($vdirs.Count) dirs"
if ((VerifyBins $vdirs) -ne 0) { $fail += 'verify-bins pre-check FAIL' }
if ($fail.Count) { $fail | ForEach-Object { Say "FAIL $_" }; Say 'RESULT: PRE-CHECK FAIL (nothing written)'; exit 2 }
Say 'pre-checks: ALL PASS'

if (-not $Go) {
    if (-not $Rollback) {
        Say "PLAN: backup LATEST-* -> promote6\backup\$stamp\ $(if ($NoLatest) { '(skipped: -NoLatest)' })"
        Say "PLAN: rename $LIVE -> $BAK"
        Say "PLAN: copy $SRC -> $LIVE ($(@(Get-ChildItem -LiteralPath $SRC -File).Count) files, sha256-checked), verify-bins"
        if (-not $NoLatest) { Say "PLAN: LATEST-bin.txt -> $(S16 $LBIN_NEW): $($LBIN_TXT.TrimEnd())"; Say "PLAN: LATEST-pack.txt -> $(S16 $LPACK_NEW): $($LPACK_TXT.TrimEnd())" }
    } else {
        Say "PLAN: rename $LIVE -> ${LIVE}6-parked-$stamp; rename $BAK -> $LIVE; $(if ($NoLatest) { 'LATEST-* untouched' } else { 'restore LATEST-* from ' + $bkd })"
    }
    Say 'RESULT: CHECK OK (no writes; rerun with -Go after the Overseer''s GO)'; exit 0
}

# --- actions ---
$rec = Join-Path $here "PROMOTED-$stamp.txt"
if (-not $Rollback) {
    $bkd = Join-Path $here "backup\$stamp"; $moved = $false; $copied = $false; $latestDone = $false
    try {
        if (-not $NoLatest) {
            New-Item -ItemType Directory -Force -Path $bkd | Out-Null
            Copy-Item -LiteralPath $LBIN, $LPACK -Destination $bkd
            if ((FH (Join-Path $bkd 'LATEST-bin.txt')) -ne $LBIN_OLD -or (FH (Join-Path $bkd 'LATEST-pack.txt')) -ne $LPACK_OLD) { throw 'LATEST backup sha mismatch' }
            Say "backup LATEST-bin $(S16 $LBIN_OLD) + LATEST-pack $(S16 $LPACK_OLD) -> $bkd OK"
        }
        Move-Item -LiteralPath $LIVE -Destination $BAK; $moved = $true
        if (-not (MfPin $BAK $OLD_MF 'bin-native4bp (backup)')) { throw 'backup MANIFEST after rename' }
        New-Item -ItemType Directory -Path $LIVE | Out-Null; $copied = $true
        foreach ($f in @(Get-ChildItem -LiteralPath $SRC -File)) {
            $t = Join-Path $LIVE $f.Name; Copy-Item -LiteralPath $f.FullName -Destination $t
            $hs = FH $f.FullName; $ht = FH $t
            if ($hs -ne $ht) { throw "copy sha mismatch $($f.Name): $(S16 $hs) vs $(S16 $ht)" }
            Say "copied $($f.Name) $(S16 $ht) = source"
        }
        if (-not (MfPin $LIVE $SRC_MF 'bin-native (new)')) { throw 'new bin-native MANIFEST' }
        if ((FH (Join-Path $LIVE 'legodimensions.exe')) -ne $SRC_EXE) { throw 'new bin-native exe sha' }
        if (-not $NoLatest) {
            WriteLf $LBIN $LBIN_TXT; WriteLf $LPACK $LPACK_TXT; $latestDone = $true
            if ((FH $LBIN) -ne $LBIN_NEW) { throw "LATEST-bin.txt written sha $(S16 (FH $LBIN)) != $(S16 $LBIN_NEW)" }
            if ((FH $LPACK) -ne $LPACK_NEW) { throw "LATEST-pack.txt written sha $(S16 (FH $LPACK)) != $(S16 $LPACK_NEW)" }
            Say "LATEST-bin.txt $(S16 $LBIN_NEW), LATEST-pack.txt $(S16 $LPACK_NEW) written OK"
        }
        Say 'verify-bins (post) on native6pack-bin, native4bp-bin, bin-native, bin-native4bp'
        if ((VerifyBins @($SRC, $OLD, $LIVE, $BAK)) -ne 0) { throw 'verify-bins post FAIL' }
        if ((FH (Join-Path $SRC 'MANIFEST.txt')) -ne $SRC_MF -or (FH (Join-Path $OLD 'MANIFEST.txt')) -ne $OLD_MF) { throw 'a pinned MANIFEST changed' }
    } catch {
        Say "FAIL $($_.Exception.Message); auto-revert:"
        try {
            if ($latestDone) { Copy-Item -LiteralPath (Join-Path $bkd 'LATEST-bin.txt'), (Join-Path $bkd 'LATEST-pack.txt') -Destination (Split-Path $LBIN) -Force; Say "  LATEST-* restored: bin $(S16 (FH $LBIN)) pack $(S16 (FH $LPACK))" }
            if ($copied -and (Test-Path -LiteralPath $LIVE)) { $park = "$LIVE-failed-$stamp"; Move-Item -LiteralPath $LIVE -Destination $park; Say "  partial copy parked at $park (not deleted)" }
            if ($moved) { Move-Item -LiteralPath $BAK -Destination $LIVE; Say "  bin-native restored: MANIFEST $(S16 (FH (Join-Path $LIVE 'MANIFEST.txt')))" }
        } catch { Say "  REVERT FAILED: $($_.Exception.Message) - fix by hand (PLAN.md rollback)" }
        Say 'RESULT: APPLY FAIL'; exit 4
    }
    $lines = @("# promote6 APPLY $stamp (M2) - script sha256 $(FH $PSCommandPath)",
        "bin-native       $LIVE  MANIFEST $(FH (Join-Path $LIVE 'MANIFEST.txt'))  (was $OLD_MF)",
        "bin-native4bp    $BAK  MANIFEST $(FH (Join-Path $BAK 'MANIFEST.txt'))  (backup, never delete)",
        "native6pack-bin  MANIFEST $(FH (Join-Path $SRC 'MANIFEST.txt'))  exe $(FH (Join-Path $SRC 'legodimensions.exe'))  fp $SRC_FP (unchanged)",
        "native4bp-bin    MANIFEST $(FH (Join-Path $OLD 'MANIFEST.txt'))  exe $(FH (Join-Path $OLD 'legodimensions.exe'))  (unchanged)",
        "LATEST-bin.txt   $(FH $LBIN)  (was $LBIN_OLD)$(if ($NoLatest) { ' -NoLatest' })",
        "LATEST-pack.txt  $(FH $LPACK)  (was $LPACK_OLD)$(if ($NoLatest) { ' -NoLatest' })",
        "LATEST backup    $(if ($NoLatest) { '-' } else { $bkd })", "log $log")
    WriteLf $rec (($lines -join "`n") + "`n")
    Say "record $rec $(FH $rec)"; Say 'RESULT: APPLY OK'; exit 0
} else {
    $park = "${LIVE}6-parked-$stamp"; $step = 0
    try {
        Move-Item -LiteralPath $LIVE -Destination $park; $step = 1; Say "bin-native (native6pack) parked at $park (not deleted)"
        Move-Item -LiteralPath $BAK -Destination $LIVE; $step = 2
        if (-not (MfPin $LIVE $OLD_MF 'bin-native (restored)')) { throw 'restored MANIFEST' }
        if (-not $NoLatest) {
            Copy-Item -LiteralPath (Join-Path $bkd 'LATEST-bin.txt'), (Join-Path $bkd 'LATEST-pack.txt') -Destination (Split-Path $LBIN) -Force
            if ((FH $LBIN) -ne $LBIN_OLD -or (FH $LPACK) -ne $LPACK_OLD) { throw 'restored LATEST sha mismatch' }
            Say "LATEST-bin $(S16 $LBIN_OLD), LATEST-pack $(S16 $LPACK_OLD) restored from $bkd"
        }
        if ((VerifyBins @($SRC, $OLD, $LIVE, $park)) -ne 0) { throw 'verify-bins post FAIL' }
    } catch {
        Say "FAIL $($_.Exception.Message) at step $step; state: bin-native $(S16 (FH (Join-Path $LIVE 'MANIFEST.txt'))), parked $park, backup $(Test-Path -LiteralPath $BAK)"
        Say 'RESULT: ROLLBACK FAIL - finish by hand (PLAN.md rollback, manual steps)'; exit 4
    }
    WriteLf $rec ("# promote6 ROLLBACK $stamp (M2)`nbin-native MANIFEST $(FH (Join-Path $LIVE 'MANIFEST.txt'))`nparked $park`nLATEST-bin $(FH $LBIN)`nLATEST-pack $(FH $LPACK)`nlog $log`n")
    Say "record $rec $(FH $rec)"; Say 'RESULT: ROLLBACK OK'; exit 0
}
