# install-promote6.ps1 - installs promote6\new\ (4 files) over the live kit, or with -Rollback puts promote6\old\ back.
# Refuses (exit 4, nothing written) if a game / kit process is running, the s5 waiter has an active RUN (last RUN line
# without a later END) or a pending GO.txt, or the live files are not the expected shas. Never starts a game or a dryrun:
# checks are 'RUN-*.cmd pincheck' (pins only), a PS parse and 3 tamper tests. Any failure after the copy restores old\.
param([switch]$Rollback)
$ErrorActionPreference = 'Stop'
$d = $PSScriptRoot; $k = Split-Path $d -Parent; $ws = (Resolve-Path (Join-Path $k '..\..\..')).Path
$files = 'gameplay-run.ps1', 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
$cmds = 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
$oldSha = @{ 'gameplay-run.ps1' = '82EBF1BCE9E64346D1A0381F4A9C58F46138088B68186FA703A60328C587183B'; 'RUN-GAMEPLAY.cmd' = 'B1F4BF65145298BE1B74E06CCBFA1FFE5DB6B03BE4EBEC062326140DAC470924'
             'RUN-EXPLORE.cmd' = '5800E81B0BC73451CFE353DEF175FB6C4AED7C45A66F4A88B18487285E814242'; 'RUN-MANUAL.cmd' = '9C4B18D40817CBF93F37BE0C706EC1454A1183160F530DE51C925AF2BD4450DB' }
$newSha = @{ 'gameplay-run.ps1' = 'A7EDD929CD712BAF3D02EB8A8EDEEEDF5C70137C13E490E57B4DA15647B1EA6C'; 'RUN-GAMEPLAY.cmd' = 'D1CD4BB250FF966AA1CC81E7747BBEF89B4EC7A697B349924443B99689601FFD'
             'RUN-EXPLORE.cmd' = '5E9B523CE614CF56D768F98CF5B9C1F54A3D70B16E685188BEE33B26DD6EFBAF'; 'RUN-MANUAL.cmd' = '9FFBEFEED13F14D6F743B5BB137FADD31EDBD181057FC87AD4E418FF542C97A9' }
$fromDir = if ($Rollback) { "$d\old" } else { "$d\new" }; $fromSha = if ($Rollback) { $oldSha } else { $newSha }
$expectLive = if ($Rollback) { $newSha } else { $oldSha }
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Refuse([string]$why) { "REFUSED: $why (nothing written)"; exit 4 }
function Gate {
    $g = @(Get-Process -Name legodimensions -ErrorAction SilentlyContinue); if ($g.Count) { Refuse "game running: pid $(($g | ForEach-Object Id) -join ',')" }
    $kp = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe' OR Name='cmd.exe' OR Name='python.exe' OR Name='py.exe'" |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'gameplay-run\.ps1|RUN-(GAMEPLAY|EXPLORE|MANUAL)\.cmd|prompt_sidecar\.py|toypad_sidecar\.py|gameplay-watch\.ps1' -and $_.CommandLine -notmatch 'install-promote6' })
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
"install-promote6 $(if ($Rollback) { 'ROLLBACK' } else { 'INSTALL' }) $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Gate
foreach ($f in $files) {
    if ((Sha "$k\$f") -ne $expectLive[$f]) { Refuse "live $f is $(Sha "$k\$f"), expected $($expectLive[$f])" }
    if ((Sha "$fromDir\$f") -ne $fromSha[$f]) { Refuse "$fromDir\$f is not $($fromSha[$f])" }
}
"live = expected and source = expected for all 4"
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'; $bk = Join-Path $d "backup-$stamp"; New-Item -ItemType Directory -Force -Path $bk | Out-Null
foreach ($f in $files) { [IO.File]::Copy("$k\$f", "$bk\$f", $false); "backup $f -> backup-$stamp $(Sha "$bk\$f")" }
Gate   # again right before the copy
foreach ($f in $files) { [IO.File]::Copy("$fromDir\$f", "$k\$f", $true) }
foreach ($f in $files) { $ok = (Sha "$k\$f") -eq $fromSha[$f]; "live $f $(Sha "$k\$f") = $(if ($Rollback) { 'old' } else { 'new' }): $ok"; if (-not $ok -and -not $Rollback) { Restore "copy hash $f" } }
$tmp = Join-Path $env:TEMP "promote6-$stamp"; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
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
$bn = Join-Path $k 'bin-native\MANIFEST.txt'
"info: bin-native\MANIFEST.txt $(if (Test-Path -LiteralPath $bn) { Sha $bn } else { 'absent' }) (native6pack pin 6D841C1E7D03B8A4...; not checked here, M2's swap owns bin-native)"
foreach ($f in $files) { "final $f $(Sha "$k\$f")" }
"$(if ($Rollback) { 'ROLLBACK' } else { 'INSTALL' }) OK"; exit 0
