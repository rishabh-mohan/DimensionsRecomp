# prewarm-build.ps1 - builds prewarm\new\ (gameplay-run.ps1 + 3 cmds) and prewarm\install-prewarm.ps1 from the live kit.
# -Pw1Manifest / -Pw1Exe (sha256, 64 hex) and -Pw1Fp (16 hex): the candpw1 pins (M2's build\agent2\prewarm1-bin); all empty = unpinned
# (candpw1 then exits 2), all set = pinned.
param([string]$Pw1Manifest = '', [string]$Pw1Exe = '', [string]$Pw1Fp = '')
$ErrorActionPreference = 'Stop'
$Pw1Manifest = $Pw1Manifest.ToUpper(); $Pw1Exe = $Pw1Exe.ToUpper(); $Pw1Fp = $Pw1Fp.ToLower()
$pinsSet = @($Pw1Manifest, $Pw1Exe, $Pw1Fp | Where-Object { $_ }).Count
if ($pinsSet -ne 0 -and $pinsSet -ne 3) { throw 'give all 3 candpw1 pins or none' }
if ($pinsSet -eq 3 -and -not ($Pw1Manifest -cmatch '^[0-9A-F]{64}$' -and $Pw1Exe -cmatch '^[0-9A-F]{64}$' -and $Pw1Fp -cmatch '^[0-9a-f]{16}$')) { throw 'bad candpw1 pin format' }
$ws = '<workspace>'
$k = Join-Path $ws 'build\agent3\gameplay'
$pw = Join-Path $ws 'build\agent3\prewarm'
$old = Join-Path $pw 'old'; $new = Join-Path $pw 'new'
New-Item -ItemType Directory -Force -Path $old, $new | Out-Null
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
$live = [ordered]@{
    'gameplay-run.ps1' = 'A7EDD929CD712BAF3D02EB8A8EDEEEDF5C70137C13E490E57B4DA15647B1EA6C'
    'RUN-GAMEPLAY.cmd' = 'D1CD4BB250FF966AA1CC81E7747BBEF89B4EC7A697B349924443B99689601FFD'
    'RUN-EXPLORE.cmd'  = '5E9B523CE614CF56D768F98CF5B9C1F54A3D70B16E685188BEE33B26DD6EFBAF'
    'RUN-MANUAL.cmd'   = '9FFBEFEED13F14D6F743B5BB137FADD31EDBD181057FC87AD4E418FF542C97A9'
}
foreach ($n in $live.Keys) {
    $src = Join-Path $k $n
    if ((Sha $src) -ne $live[$n]) { throw "live $n is not $($live[$n].Substring(0,8))" }
    [IO.File]::Copy($src, (Join-Path $old $n), $true)
    if ((Sha (Join-Path $old $n)) -ne $live[$n]) { throw "old copy $n bad" }
}
$enc = New-Object Text.UTF8Encoding($false)
function Rep([string]$txt, [string]$target, [string]$repl, [string]$what) {
    $c = ([regex]::Matches($txt, [regex]::Escape($target))).Count
    if ($c -ne 1) { throw "Rep '$what': target found $c times" }
    $i = $txt.IndexOf($target, [StringComparison]::Ordinal)
    $txt.Substring(0, $i) + $repl + $txt.Substring($i + $target.Length)
}
function L([string]$s) { $s = $s -replace "`r`n", "`n"; if (-not $s.EndsWith("`n")) { $s += "`n" }; $s }

# ---------------- gameplay-run.ps1 (LF, no BOM, ASCII) ----------------
$t = [IO.File]::ReadAllText((Join-Path $old 'gameplay-run.ps1'))
if ($t.Contains("`r")) { throw 'ps1 has CR' }

$a = "#   allowhidden  run even if not on the interactive desktop ('Default') (no screenshots then).`n"
$t = Rep $t $a ($a + (L @'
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

'@))

$a = "`$words = @(`$args | ForEach-Object { `"`$_`".ToLower().TrimStart('-') })`n"
$t = Rep $t $a ($a + (L @'
$psoArgs = @($args | ForEach-Object { "$_".TrimStart('-') } | Where-Object { $_ -match '^(?i)pso(seed|warm)=' })   # PSO A/B (default off)
if ($psoArgs.Count) { $words = @($words | Where-Object { $_ -notmatch '^pso(seed|warm)=' }) }
$CandPw1 = $words -contains 'candpw1'   # PSO pre-warm candidate arm (default off; kept out of the unknown-word list text)
if ($CandPw1) { $words = @($words | Where-Object { $_ -ne 'candpw1' }) }

'@))

$a = "if (`$Cand6 -and ((`$words -notcontains 'nativeonly') -or (`$words -contains 'xenosonly'))) { Write-Host `"'cand6' needs 'nativeonly' (and not 'xenosonly')`"; exit 2 }`n"
$t = Rep $t $a ($a + (L @'
$Pso = ''; $PsoPath = ''   # PSO A/B: 'seed' = C1, 'warm' = W1, '' = C0 (today's run)
if ($psoArgs.Count -gt 1) { Write-Host 'only one psoseed=<file> or psowarm=<run dir> per run'; exit 2 }
if ($psoArgs.Count) { $Pso = $psoArgs[0].Substring(3, 4).ToLower(); $PsoPath = $psoArgs[0].Substring(8) }
if ($Pso -and -not $PsoPath) { Write-Host "'pso$Pso=' needs a path"; exit 2 }
if ($Pso -and ($Manual -or $Explore -or $Dump)) { Write-Host "'pso$Pso=' is not allowed with 'manual', 'explore' or 'dump' (route runs with 'nativeonly' only)"; exit 2 }
if ($Pso -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'pso$Pso=' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
$Pw1Manifest = '@@PW1MANIFEST@@'; $Pw1Exe = '@@PW1EXE@@'; $Pw1Fp = '@@PW1FP@@'   # candpw1 pins: M2's build\agent2\prewarm1-bin (MANIFEST.txt sha256, legodimensions.exe sha256, native GPU fp)
if ($CandPw1 -and ($Cand5 -or $Cand6)) { Write-Host "'candpw1' excludes 'cand5' and 'cand6'"; exit 2 }
if ($CandPw1 -and ($Manual -or $Explore -or $Dump)) { Write-Host "'candpw1' is not allowed with 'manual', 'explore' or 'dump' (route runs with 'nativeonly' only)"; exit 2 }
if ($CandPw1 -and (($words -notcontains 'nativeonly') -or ($words -contains 'xenosonly'))) { Write-Host "'candpw1' needs 'nativeonly' (and not 'xenosonly')"; exit 2 }
if ($CandPw1 -and -not ($Pw1Manifest -and $Pw1Exe -and $Pw1Fp)) { Write-Host "'candpw1' is not pinned yet (MANIFEST / exe sha256 and fp of build\agent2\prewarm1-bin are set by a rated re-pin)"; exit 2 }

'@))

$a = "`$ws = (Resolve-Path (Join-Path `$kit '..\..\..')).Path`n"
$t = Rep $t $a ($a + (L @'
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

'@))

$a = "    `$allArms[0].manifest = '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6'; `$allArms[0].tr = 'native6'`n}`n"
$t = Rep $t $a ($a + (L @'
if ($CandPw1) {   # PSO pre-warm candidate; arm name stays 'native' (post: --arm native=..., native fingerprint check)
    $allArms[0].pinned = Join-Path $ws 'build\agent2\prewarm1-bin'; $allArms[0].copy = Join-Path $kit 'bin-nativepw1'
    $allArms[0].manifest = $Pw1Manifest; $allArms[0].tr = 'nativepw1'
}
'@))

$t = Rep $t "elseif (`$Cand6) { 'e5c874ca2b87a59d' } else { 'e5c874ca2b87a59d' }" "elseif (`$Cand6) { 'e5c874ca2b87a59d' } elseif (`$CandPw1) { `$Pw1Fp } else { 'e5c874ca2b87a59d' }" 'nativeFp'

$a = "    else { `$rc = Run-Logged `$py @('-B', `$vb, `$arm.pinned); if (`$rc -ne 0) { `$refuse += `"verify-bins FAIL for `$(`$arm.pinned) (exit `$rc)`" } }`n}`n"
$t = Rep $t $a ($a + (L @'
if ($CandPw1) {   # candpw1: the pinned exe itself too (the MANIFEST pin + verify-bins cover it; this names it in the log)
    $xs = Join-Path $allArms[0].pinned 'legodimensions.exe'
    $xh = if (Test-Path -LiteralPath $xs -PathType Leaf) { (Get-FileHash -LiteralPath $xs -Algorithm SHA256).Hash } else { 'MISSING' }
    Say "candpw1 pinned exe sha256 $xh $(if ($xh -eq $Pw1Exe) { '= pin' } else { 'NOT the pin ' + $Pw1Exe })"
    if ($xh -ne $Pw1Exe) { $refuse += 'candpw1 exe is not the pin' }
}
'@))

$a = "if (`$Cand6) { Say `"CAND6: native arm = "
$i = $t.IndexOf($a, [StringComparison]::Ordinal); if ($i -lt 0) { throw 'CAND6 Say not found' }
$j = $t.IndexOf("`n", $i) + 1
$cand6Say = $t.Substring($i, $j - $i)
$t = Rep $t $cand6Say ($cand6Say + (L @'
if ($CandPw1) { Say "CANDPW1: native arm = $($allArms[0].pinned) (MANIFEST $($Pw1Manifest.Substring(0,16)), exe $($Pw1Exe.Substring(0,16))), copy $($allArms[0].copy), tag gppw1$(if ($Pso -eq 'seed') { 's' } elseif ($Pso) { 'w' })-native, trace trace-$($allArms[0].tr)-$stamp, post --expect-fp $nativeFp, env LEGO_NATIVE_PSO_STATS=1 (all candpw1 arms)" }
if ($Pso -eq 'seed') { $ph = Read-PsoHeader $psoSrc; Say "PSO C1 (cold + seed; never counted as cold): psoseed=$psoSrc ($((Get-Item -LiteralPath $psoSrc).Length) B, sha256 $((Get-FileHash -LiteralPath $psoSrc -Algorithm SHA256).Hash.Substring(0,16)), fp $($ph.fp) $(if ($ph.fp -eq $nativeFp) { '= native fp' } else { "DIFFERENT from the native fp $nativeFp" }), $($ph.shaders) shaders, $($ph.recipes) recipes) -> native-pso-seed.bin in the new run dir only (stage $(Join-Path $kit "pso-stage-$stamp\$(Split-Path -Leaf $arms[0].copy)"); no bin dir is written); tag suffix s" }
if ($Pso -eq 'warm') { Say "PSO W1 (second boot of a run's PSO state; never counted as cold): psowarm=$psoSrc (read only) -> its native-pso-seed.bin (if any) + cache\* copied into the new run dir only (stage $(Join-Path $kit "pso-stage-$stamp\$(Split-Path -Leaf $arms[0].copy)")), fresh user dir; tag suffix w" }
'@))

$a = "if (`$bad) { exit 2 }`n`n`$tagBase ="
$t = Rep $t $a ("if (`$bad) { exit 2 }`n" + (L @'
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

$tagBase =
'@).TrimEnd("`n"))

$a = "elseif (`$Cand6) { 'gp6' } else { 'gp' }`n"
$t = Rep $t $a ("elseif (`$Cand6) { 'gp6' } elseif (`$CandPw1) { 'gppw1' } else { 'gp' }`n" + (L @'
if ($Pso) { $tagBase += $(if ($Pso -eq 'seed') { 's' } else { 'w' }) }   # PSO A/B: gps / gpw (gp5s, gp6s, gppw1s, ...): never read as a cold run
'@))

$t = Rep $t "'-File', `$rg, '-BinDir', `$arm.copy, '-Seconds'" "'-File', `$rg, '-BinDir', `$(if (`$PsoStage) { `$PsoStage } else { `$arm.copy }), '-Seconds'" 'Rg-Args BinDir'

$a = L @'
        if ($Dump) { $e += ";LEGO_DUMP_MISSING_SHADERS=$(Join-Path $kit "shader-dumps-$($arm.name)-$stamp")" }
'@
$t = Rep $t $a ($a + (L @'
        if ($CandPw1) { $e += ';LEGO_NATIVE_PSO_STATS=1' }   # pre-warm gates (P1 / P10): every candpw1 run (C0 / C1 / W1 alike)
'@)) 'Rg-Args candpw1 env'

$a = "        if (Test-Path -LiteralPath `$dd) { Say `"FAIL dryrun left a dump dir: `$dd`"; `$bad++ }`n"
$t = Rep $t $a ($a + (L @'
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
'@))

$a = "        Say `"word combo '`$wc' exit `$rc `$(if (`$rc -eq 2) { '(expected 2: ok)' } else { '(expected 2: BAD)' })`"; if (`$rc -ne 2) { `$bad++ }`n    }`n"
$t = Rep $t $a ($a + (L @'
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
'@))

$a = "        if (`$rp.Count) { Say 'dryrun-runs has reparse points: NOT deleted'; `$bad++ } else { Remove-Item -LiteralPath `$runsRoot -Recurse -Force; Say 'dryrun-runs removed' }`n    }`n"
$t = Rep $t $a ($a + "    if (`$Pso) { Remove-PsoStage }`n")

$a = "    Say `"run-game (`$(`$arm.name)) exit `$rc, run `$(if (`$runDir) { `$runDir } else { '?' }), `$([int]((Get-Date) - `$t0).TotalSeconds) s`"`n"
$t = Rep $t $a ($a + (L @'
    if ($Pso) { if (-not $runDir) { Say 'FAIL PSO: no run dir: seed_pso not recorded'; $rcAll = 1 } elseif (Add-PsoRecord $runDir $psoRec) { $rcAll = 1 } }
'@))

$a = "    if (-not `$armsDone) { Say 'ABORTED (error or Ctrl-C) during an arm: cleanup of what this run started'; Stop-Ours }`n"
$t = Rep $t $a ($a + "    if (`$Pso) { Remove-PsoStage }`n")

$t = Rep $t "`$(if (`$Cand6) { ' cand6' })`$(if (`$Dump) { ' DIAGNOSTIC dump on, timing invalid' }) exit=`$rcAll post=" "`$(if (`$Cand6) { ' cand6' })`$(if (`$CandPw1) { ' candpw1' })`$(if (`$Pso) { `" pso`$Pso`" })`$(if (`$Dump) { ' DIAGNOSTIC dump on, timing invalid' }) exit=`$rcAll post=" 'LATEST'

foreach ($pp in @(@('@@PW1MANIFEST@@', $Pw1Manifest), @('@@PW1EXE@@', $Pw1Exe), @('@@PW1FP@@', $Pw1Fp))) { $t = Rep $t $pp[0] $pp[1] $pp[0] }
"candpw1 pins: $(if ($pinsSet) { "MANIFEST $Pw1Manifest exe $Pw1Exe fp $Pw1Fp" } else { 'none (candpw1 exits 2 until pinned)' })"

if ($t.Contains("`r")) { throw 'new ps1 has CR' }
if ($t -match '[^\x00-\x7F]') { throw 'new ps1 not ASCII' }
$np = Join-Path $new 'gameplay-run.ps1'
[IO.File]::WriteAllText($np, $t, $enc)
$psSha = Sha $np
"new gameplay-run.ps1 $psSha"

# ---------------- cmds (CRLF ASCII) ----------------
foreach ($n in @('RUN-GAMEPLAY.cmd', 'RUN-EXPLORE.cmd', 'RUN-MANUAL.cmd')) {
    $c = [IO.File]::ReadAllText((Join-Path $old $n))
    $c = Rep $c "set `"GPPIN_01=A7EDD929CD712BAF3D02EB8A8EDEEEDF5C70137C13E490E57B4DA15647B1EA6C|" "set `"GPPIN_01=$psSha|" "$n GPPIN_01"
    if ($n -eq 'RUN-GAMEPLAY.cmd') {
        $a = "rem                post fp e5c874ca2b87a59d; default off)`r`n"
        $add = @(
            'rem                psoseed=FILE (PSO pre-warm A/B arm C1, only with nativeonly; exit 2 with manual,',
            'rem                explore, dump or xenosonly; FILE under the WS with the LEGOGPS header, else exit 2;',
            'rem                copied as native-pso-seed.bin into the new run dir only, via a per-run stage dir,',
            'rem                never into a bin dir; tag suffix s; run.json seed_pso; default off)',
            'rem                psowarm=RUNDIR (arm W1: a run dir under runs, only read; its seed and cache files',
            'rem                are copied into the new run dir, fresh user dir; tag suffix w; default off)',
            'rem                candpw1 (only with nativeonly; exit 2 with cand5, cand6, dump, manual, explore or',
            'rem                xenosonly: native arm = the PSO pre-warm candidate build\agent2\prewarm1-bin,',
            'rem                copy bin-nativepw1, tag gppw1, trace-nativepw1; MANIFEST, exe and fp pinned in the',
            'rem                ps1, exit 2 while unpinned; env LEGO_NATIVE_PSO_STATS=1; default off)')
        foreach ($x in $add) { if ($x -match '[<>|]') { throw "rem line has <>|: $x" } }
        $c = Rep $c $a ($a + (($add -join "`r`n") + "`r`n")) 'GAMEPLAY rem'
    }
    if ($c -match '[^\x00-\x7F]') { throw "$n not ASCII" }
    if (([regex]::Matches($c, "(?<!`r)`n")).Count) { throw "$n has bare LF" }
    [IO.File]::WriteAllText((Join-Path $new $n), $c, (New-Object Text.ASCIIEncoding))
    "new $n $(Sha (Join-Path $new $n))"
}

# ---------------- installer (LF, ASCII) ----------------
$it = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'install-prewarm.template.ps1')) -replace "`r`n", "`n"
$it = Rep $it '@@NEW_PS1@@' (Sha (Join-Path $new 'gameplay-run.ps1')) 'NEW_PS1'
$it = Rep $it '@@NEW_GAMEPLAY@@' (Sha (Join-Path $new 'RUN-GAMEPLAY.cmd')) 'NEW_GAMEPLAY'
$it = Rep $it '@@NEW_EXPLORE@@' (Sha (Join-Path $new 'RUN-EXPLORE.cmd')) 'NEW_EXPLORE'
$it = Rep $it '@@NEW_MANUAL@@' (Sha (Join-Path $new 'RUN-MANUAL.cmd')) 'NEW_MANUAL'
$it = Rep $it '@@PINS@@' $(if ($pinsSet) { "MANIFEST $Pw1Manifest, exe $Pw1Exe, fp $Pw1Fp" } else { 'NONE (candpw1 exits 2 until a re-pin)' }) 'PINS'
if ($it -match '[^\x00-\x7F]') { throw 'installer not ASCII' }
$ip = Join-Path $pw 'install-prewarm.ps1'; [IO.File]::WriteAllText($ip, $it, $enc)
$e = $null; $null = [System.Management.Automation.Language.Parser]::ParseFile($ip, [ref]$null, [ref]$e); if ($e.Count) { throw "installer parse errors $($e.Count)" }
"install-prewarm.ps1 $(Sha $ip)"
