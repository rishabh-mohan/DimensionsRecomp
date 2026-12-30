# install-prewarm.ps1 - installs build\agent3\prewarm\new\ (4 files: the PSO seed switch + the candpw1 arm) over the live
# kit build\agent3\gameplay\, or with -Rollback puts prewarm\old\ back. Same gates as install-promote6.ps1:
# refuses (exit 4, nothing written) if a game / kit process is running, the s5 waiter has an active RUN (last RUN line
# without a later END) or a pending GO.txt, or the live / source files are not the expected shas. Never starts a game or a
# dryrun: checks are 'RUN-*.cmd pincheck' (pins only), a PS parse and 3 tamper tests. Any failure after the copy restores
# old\. Ends with the live sha256 of all 4 files (post-install hash check) and INSTALL OK / ROLLBACK OK.
# candpw1 pins in new\gameplay-run.ps1: MANIFEST 59862A3824CAB2DF8A8222BDEEBCA823694C67356BA4766FDEC2F5B475D39CC5, exe FE3DA7420A6A00FDFC7F1A7FD1D7B7187AB415AE0A44E01D65C88F0436A1520D, fp d661042fc0499120
param([switch]$Rollback)
$ErrorActionPreference = 'Stop'
$d = $PSScriptRoot; $ws = (Resolve-Path (Join-Path $d '..\..\..')).Path; $k = Join-Path $ws 'build\agent3\gameplay'
$files = 'gameplay-run.ps1', 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
$cmds = 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
$oldSha = @{ 'gameplay-run.ps1' = 'A7EDD929CD712BAF3D02EB8A8EDEEEDF5C70137C13E490E57B4DA15647B1EA6C'; 'RUN-GAMEPLAY.cmd' = 'D1CD4BB250FF966AA1CC81E7747BBEF89B4EC7A697B349924443B99689601FFD'
             'RUN-EXPLORE.cmd' = '5E9B523CE614CF56D768F98CF5B9C1F54A3D70B16E685188BEE33B26DD6EFBAF'; 'RUN-MANUAL.cmd' = '9FFBEFEED13F14D6F743B5BB137FADD31EDBD181057FC87AD4E418FF542C97A9' }
$newSha = @{ 'gameplay-run.ps1' = '505EA89A1534DB502D50836B6D2F95ADAFA39BC2741992E00B68ACF053FD63AA'; 'RUN-GAMEPLAY.cmd' = '092B0648B8E0FCCE79ADCCE5A27EBC8CC57B362088B332D12B6A86C72C4D8143'
             'RUN-EXPLORE.cmd' = 'B26D56EA652263EEC83E15E43FAA194E90DE402EFA817654A46F3E33DA0D23FA'; 'RUN-MANUAL.cmd' = '9714AD1C36BCEAAD3F481EE3F302A8EE51DAD8B366406D7AD0AB891D9ABA3D0C' }
$fromDir = if ($Rollback) { "$d\old" } else { "$d\new" }; $fromSha = if ($Rollback) { $oldSha } else { $newSha }
$expectLive = if ($Rollback) { $newSha } else { $oldSha }
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Refuse([string]$why) { "REFUSED: $why (nothing written)"; exit 4 }
function Gate {
    $g = @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue); if ($g.Count) { Refuse "game running: pid $(($g | ForEach-Object Id) -join ',')" }
    $kp = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe' OR Name='cmd.exe' OR Name='python.exe' OR Name='py.exe'" |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'gameplay-run\.ps1|RUN-(GAMEPLAY|EXPLORE|MANUAL)\.cmd|prompt_sidecar\.py|toypad_sidecar\.py|gameplay-watch\.ps1' -and $_.CommandLine -notmatch 'install-prewarm' })
    if ($kp.Count) { Refuse "kit process running: $(($kp | ForEach-Object { "$($_.Name) pid $($_.ProcessId)" }) -join ', ')" }
    $sd = Join-Path $ws 'build\agent1\s5wait'; $st = @(Get-Content -LiteralPath (Join-Path $sd 'status.txt'))
    $lr = -1; $le = -1; for ($i = 0; $i -lt $st.Count; $i++) { if ($st[$i] -match '^\S+ \S+ RUN ') { $lr = $i } elseif ($st[$i] -match '^\S+ \S+ END ') { $le = $i } }
    if ($lr -gt $le) { Refuse "waiter has an active RUN: $($st[$lr])" }
    $go = Join-Path $sd 'GO.txt'; if ((Test-Path -LiteralPath $go) -and (Get-Item -LiteralPath $go).Length -gt 0) { Refuse "waiter GO.txt pending: $((Get-Content -LiteralPath $go) -join ' | ')" }
    "gate ok: no game, no kit process, waiter last RUN line $lr / END line $le ($(if ($le -ge 0) { $st[$le].Substring(0, 19) } else { 'none' })), no GO.txt"
}
function RunCmd([string]$c, [string]$w, [string]$out) {
    $p = Start-Process cmd.exe -ArgumentList '/c', "$c $w" -WorkingDirectory $k -RedirectStandardOutput $out -RedirectStandardError "$out.err" -PassThru -WindowStyle Hidden
    $null = $p.Handle; $p.WaitForExit(); $p.ExitCode
}
function Restore([string]$why) {
    foreach ($f in $files) { [IO.File]::Copy("$d\old\$f", "$k\$f", $true); "RESTORE $f $(Sha "$k\$f")" }
    "FAILED: $why (live restored from old\)"; exit 1
}
"install-prewarm $(if ($Rollback) { 'ROLLBACK' } else { 'INSTALL' }) $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Gate
foreach ($f in $files) {
    if ((Sha "$k\$f") -ne $expectLive[$f]) { Refuse "live $f is $(Sha "$k\$f"), expected $($expectLive[$f])" }
    if ((Sha "$fromDir\$f") -ne $fromSha[$f]) { Refuse "$fromDir\$f is not $($fromSha[$f])" }
    if ((Sha "$d\old\$f") -ne $oldSha[$f]) { Refuse "$d\old\$f is not $($oldSha[$f]) (needed for a restore)" }
}
"live = expected and source = expected for all 4"
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'; $bk = Join-Path $d "backup-$stamp"; New-Item -ItemType Directory -Force -Path $bk | Out-Null
foreach ($f in $files) { [IO.File]::Copy("$k\$f", "$bk\$f", $false); "backup $f -> backup-$stamp $(Sha "$bk\$f")" }
Gate   # again right before the copy
foreach ($f in $files) { [IO.File]::Copy("$fromDir\$f", "$k\$f", $true) }
foreach ($f in $files) { $ok = (Sha "$k\$f") -eq $fromSha[$f]; "live $f $(Sha "$k\$f") = $(if ($Rollback) { 'old' } else { 'new' }): $ok"; if (-not $ok -and -not $Rollback) { Restore "copy hash $f" } }
$tmp = Join-Path $env:TEMP "prewarm-$stamp"; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
foreach ($c in $cmds) { $rc = RunCmd $c 'pincheck' "$tmp\pc-$c.txt"; "$c pincheck exit=$rc (want 0): $((Get-Content "$tmp\pc-$c.txt") -join ' | ')"; if ($rc -ne 0 -and -not $Rollback) { Restore "pincheck $c" } }
$e = $null; $null = [System.Management.Automation.Language.Parser]::ParseFile("$k\gameplay-run.ps1", [ref]$null, [ref]$e); "parse errors: $($e.Count)"
if ($e.Count -and -not $Rollback) { Restore 'parse' }
if (-not $Rollback) {
    foreach ($c in $cmds) {
        [IO.File]::AppendAllText("$k\gameplay-run.ps1", ' ', (New-Object System.Text.UTF8Encoding($false)))
        $rc = RunCmd $c 'pincheck' "$tmp\t-$c.txt"
        [IO.File]::Copy("$d\new\gameplay-run.ps1", "$k\gameplay-run.ps1", $true)
        $ok = (Sha "$k\gameplay-run.ps1") -eq $newSha['gameplay-run.ps1']; $rc2 = RunCmd $c 'pincheck' "$tmp\r-$c.txt"
        "$c tamper (ps1 +1 B) exit=$rc (want 3); restored ok=$ok; pincheck exit=$rc2 (want 0)"
        if ($rc -ne 3 -or -not $ok -or $rc2 -ne 0) { Restore "tamper $c" }
    }
}
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
$st = @(Get-ChildItem -LiteralPath $k -Directory -Filter 'pso-stage-*' -ErrorAction SilentlyContinue)
"info: pso-stage-* dirs in the kit: $($st.Count)$(if ($st.Count) { ' (' + (($st | ForEach-Object Name) -join ', ') + ')' })"
$bad = 0
foreach ($f in $files) { $h = Sha "$k\$f"; $ok = $h -eq $fromSha[$f]; if (-not $ok) { $bad++ }; "final $f $h $(if ($ok) { '= ' + $(if ($Rollback) { 'old' } else { 'new' }) } else { 'NOT EXPECTED' })" }
if ($bad) { if (-not $Rollback) { Restore 'final hash check' }; "ROLLBACK FAILED: $bad file(s) not old"; exit 1 }
"$(if ($Rollback) { 'ROLLBACK' } else { 'INSTALL' }) OK"; exit 0
