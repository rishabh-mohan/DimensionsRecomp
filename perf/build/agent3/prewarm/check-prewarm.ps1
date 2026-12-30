# check-prewarm.ps1 - light (no game, no bin copy, no run-game) checks of prewarm\new\ against the live kit.
# Read-only for the live kit, the bins and other agent dirs. Writes only under build\agent3\prewarm\ (test copies
# t-old.ps1 / t-new.ps1 at kit depth, fixtures, their logs; all removed at the end) and $env:TEMP (unit-test dirs).
# Never runs the live gameplay-run.ps1, a RUN-*.cmd, run-game or a game.
$ErrorActionPreference = 'Stop'
$d = $PSScriptRoot; $ws = (Resolve-Path (Join-Path $d '..\..\..')).Path; $k = Join-Path $ws 'build\agent3\gameplay'
$files = 'gameplay-run.ps1', 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
$bad = 0; function Check([bool]$ok, [string]$what) { "$(if ($ok) { 'ok  ' } else { 'FAIL' }) $what"; if (-not $ok) { $script:bad++ } }

"== 1 shas (old\ = live)"
foreach ($f in $files) { "old $f $(Sha "$d\old\$f")  new $(Sha "$d\new\$f")"; Check ((Sha "$d\old\$f") -eq (Sha "$k\$f")) "old\$f = live" }
"diff $(Sha "$d\prewarm.diff")"
foreach ($x in 'install-prewarm.ps1', 'prewarm-build.ps1', 'install-prewarm.template.ps1') { if (Test-Path -LiteralPath "$d\$x") { "$x $(Sha "$d\$x")" } }

"== 2 byte-true diff"
$t = Join-Path $env:TEMP "prewarm-apply-$PID"; New-Item -ItemType Directory -Force -Path $t | Out-Null
foreach ($f in $files) { [IO.File]::Copy("$d\old\$f", "$t\$f", $true) }
$null = & cmd /c "cd /d `"$t`" && git -c core.autocrlf=false apply -p2 --whitespace=nowarn `"$d\prewarm.diff`" 2>&1"
foreach ($f in $files) { Check ((Sha "$t\$f") -eq (Sha "$d\new\$f")) "git apply old\ + prewarm.diff = new\$f" }
Remove-Item -LiteralPath $t -Recurse -Force

"== 3 formats, parse, pins"
foreach ($f in $files) {
    $b = [IO.File]::ReadAllBytes("$d\new\$f"); $cr = @($b | Where-Object { $_ -eq 13 }).Count; $lf = @($b | Where-Object { $_ -eq 10 }).Count
    $want = if ($f -like '*.cmd') { $cr -eq $lf } else { $cr -eq 0 }
    Check ($want -and $b[0] -ne 0xEF -and -not @($b | Where-Object { $_ -gt 127 }).Count) "new\$f line endings as live (CR $cr, LF $lf), no BOM, ASCII"
}
$e = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile("$d\new\gameplay-run.ps1", [ref]$null, [ref]$e)
Check ($e.Count -eq 0) "new\gameplay-run.ps1 parse errors $($e.Count) (PS $($PSVersionTable.PSVersion))"
$hn = Sha "$d\new\gameplay-run.ps1"
foreach ($c in 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd') {
    $pn = @(Get-Content "$d\new\$c" | Where-Object { $_ -match '^set "GPPIN_\d+=' }); $po = @(Get-Content "$d\old\$c" | Where-Object { $_ -match '^set "GPPIN_\d+=' })
    $m = 0
    foreach ($l in $pn) {
        $h, $f = $l.Substring($l.IndexOf('=') + 1).TrimEnd('"').Split('|')
        $p = if ($f -eq 'build\agent3\gameplay\gameplay-run.ps1') { "$d\new\gameplay-run.ps1" } else { Join-Path $ws $f }
        if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Sha $p) -ne $h) { "  PIN MISMATCH $f"; $m++ }
    }
    $diffPins = @(Compare-Object $po $pn | Where-Object { $_.InputObject -notmatch '^set "GPPIN_01=' })
    $rem = @(Compare-Object (Get-Content "$d\old\$c") (Get-Content "$d\new\$c") | Where-Object { $_.SideIndicator -eq '=>' -and $_.InputObject -notmatch '^set "GPPIN_01=' })
    Check ($pn.Count -eq 25 -and $m -eq 0 -and $diffPins.Count -eq 0 -and $pn[0] -match $hn -and -not @($rem | Where-Object { $_.InputObject -notmatch '^rem ' -or $_.InputObject -match '[<>|]' }).Count) "new\$c pins $($pn.Count) (want 25), mismatches $m, GPPIN_01 -> new ps1 $($hn.Substring(0,8)), other pins changed $($diffPins.Count), other new lines $($rem.Count) (rem only, no <>|)"
}

# test copies at kit depth (build\agent3\prewarm = 3 below the WS, like build\agent3\gameplay)
$to = Join-Path $d 't-old.ps1'; $tn = Join-Path $d 't-new.ps1'
[IO.File]::Copy("$d\old\gameplay-run.ps1", $to, $true); [IO.File]::Copy("$d\new\gameplay-run.ps1", $tn, $true)
function RunT([string]$script, [string[]]$argv) {
    $ErrorActionPreference = 'Continue'
    $o = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $script @argv 2>&1 | ForEach-Object { "$_" }); $rc = $LASTEXITCODE
    [pscustomobject]@{ rc = $rc; out = (($o | ForEach-Object { $_ -replace '\[gameplay \d\d:\d\d:\d\d\]', '[gameplay T]' -replace '\d{8}-\d{6}', 'STAMP' }) -join "`n") }
}

"== 4 the 20 existing exit-2 word combos (from the dryrun block): old vs new, exit code + output"
$combos = @('zone manual', 'cand5 manual nativeonly', 'cand5 explore nativeonly', 'cand5 manual dump nativeonly', 'cand5', 'cand5 nativeonly xenosonly', 'dump', 'bogusword',
    'nativeonly cand5 dump', 'nativeonly zone dump', 'cand5 zone dump', 'nativeonly cand5 zone dump xenosonly', 'cand5 explore zone dump nativeonly',
    'cand6', 'cand6 nativeonly xenosonly', 'cand6 manual nativeonly', 'cand6 explore nativeonly', 'cand6 nativeonly zone dump', 'cand6 manual dump nativeonly', 'cand5 cand6 nativeonly zone')
foreach ($wc in $combos) { $a = RunT $to ($wc -split ' '); $b = RunT $tn ($wc -split ' '); Check ($a.rc -eq 2 -and $b.rc -eq 2 -and $a.out -eq $b.out) "'$wc': old $($a.rc) new $($b.rc), output $(if ($a.out -eq $b.out) { 'identical' } else { 'DIFFERENT' }): $($b.out)" }

# fixtures (only under prewarm\): a seed stand-in (a copy of the E run's recipes file) and fake run dirs for psowarm=
$fx = Join-Path $d 'fixtures'; New-Item -ItemType Directory -Force -Path $fx | Out-Null
$seedSrc = Join-Path $k 'runs\20261126-090944-gp6-native\cache\native-pso-recipes.bin'
$seed = Join-Path $fx 'seed-standin-090944-recipes.bin'; if (-not (Test-Path -LiteralPath $seed)) { [IO.File]::Copy($seedSrc, $seed) }
Check ((Sha $seed) -eq (Sha $seedSrc)) "seed stand-in = copy of build\agent3\gameplay\runs\20261126-090944-gp6-native\cache\native-pso-recipes.bin ($((Get-Item $seed).Length) B, $((Sha $seed).Substring(0,16)))"
$short = Join-Path $fx 'short.bin'; [IO.File]::WriteAllBytes($short, [byte[]](0x4C, 0x45, 0x47, 0x4F, 0x47, 0x50, 0x53, 1, 0x61))
$rr = Join-Path $d 'runs'
foreach ($n in 'fx-ok', 'fx-nocache', 'fx-seeddir', 'fx-subdir') { New-Item -ItemType Directory -Force -Path (Join-Path $rr $n) | Out-Null }
foreach ($n in 'fx-ok', 'fx-seeddir', 'fx-subdir') { New-Item -ItemType Directory -Force -Path (Join-Path $rr "$n\cache") | Out-Null; foreach ($c in 'native-pso.bin', 'native-pso-recipes.bin') { [IO.File]::WriteAllText((Join-Path $rr "$n\cache\$c"), "fake $n $c") } }
[IO.File]::WriteAllText((Join-Path $rr 'fx-ok\native-pso-seed.bin'), 'fake seed')
New-Item -ItemType Directory -Force -Path (Join-Path $rr 'fx-seeddir\native-pso-seed'), (Join-Path $rr 'fx-subdir\cache\x') | Out-Null

"== 5 new PSO word / source combos that must exit 2 (before the lock: no logs dir is created)"
$rel = $seed.Substring($ws.Length + 1)
$pcombos = @(
    @('nativeonly', "psoseed=$fx\missing.bin"), @('nativeonly', 'psoseed='), @("psoseed=$seed"), @('nativeonly', 'xenosonly', "psoseed=$seed"),
    @('manual', 'nativeonly', "psoseed=$seed"), @('explore', 'nativeonly', "psoseed=$seed"), @('nativeonly', 'cand5', 'zone', 'dump', "psoseed=$seed"),
    @('nativeonly', "psoseed=$seed", "psowarm=$rr\fx-ok"), @('nativeonly', "psoseed=$seed", "psoseed=$seed"), @('nativeonly', "psoseed=$d\old\gameplay-run.ps1"),
    @('nativeonly', "psoseed=$short"), @('nativeonly', "psoseed=$env:windir\win.ini"), @('nativeonly', "psoseed=$fx"), @('nativeonly', 'psoseed=..\..\..\..\x.bin'),
    @('nativeonly', "psowarm=$k\runs\20261126-090944-gp6-native"), @('nativeonly', "psowarm=$rr\fx-nocache"), @('nativeonly', "psowarm=$rr\fx-seeddir"),
    @('nativeonly', "psowarm=$rr\fx-subdir"), @('nativeonly', "psowarm=$rr\missing"), @('nativeonly', "psowarm=$seed"), @('xenosonly', "psowarm=$rr\fx-ok"),
    @('nativeonly', 'psoseed=a*b'))
if (Test-Path -LiteralPath (Join-Path $d 'logs')) { Remove-Item -LiteralPath (Join-Path $d 'logs') -Recurse -Force }
foreach ($pc in $pcombos) { $r = RunT $tn $pc; Check ($r.rc -eq 2 -and -not (Test-Path -LiteralPath (Join-Path $d 'logs'))) "'$($pc -join ' ')' exit $($r.rc): $($r.out)" }

"== 5b candpw1 word combos that must exit 2 (before the lock): unpinned copy t-unpin.ps1 and fake-pinned copy t-pin.ps1 (both from new\)"
$tp = Join-Path $d 't-pin.ps1'; $tu = Join-Path $d 't-unpin.ps1'; $pinLine = "`$Pw1Manifest = ''; `$Pw1Exe = ''; `$Pw1Fp = ''"
$fakeM = 'A' * 64; $fakeX = 'B' * 64; $fakeF = '0123456789abcdef'
$newTxt = [IO.File]::ReadAllText("$d\new\gameplay-run.ps1")
$pm = [regex]::Matches($newTxt, "(?m)^\`$Pw1Manifest = '([0-9A-F]{64})?'; \`$Pw1Exe = '([0-9A-F]{64})?'; \`$Pw1Fp = '([0-9a-f]{16})?'")
$pinned = $pm.Count -eq 1 -and $pm[0].Groups[1].Success
$pinOk = $pm.Count -eq 1 -and ($pm[0].Groups[1].Success -eq $pm[0].Groups[2].Success) -and ($pm[0].Groups[1].Success -eq $pm[0].Groups[3].Success)
if ($pinned) {
    $pb = Join-Path $ws 'build\agent2\prewarm1-bin'
    $pinOk = $pinOk -and (Test-Path -LiteralPath "$pb\MANIFEST.txt") -and (Sha "$pb\MANIFEST.txt") -eq $pm[0].Groups[1].Value -and (Sha "$pb\legodimensions.exe") -eq $pm[0].Groups[2].Value
}
Check $pinOk "new\gameplay-run.ps1 candpw1 pin line: $(if ($pinned) { "PINNED MANIFEST $($pm[0].Groups[1].Value.Substring(0,16)) exe $($pm[0].Groups[2].Value.Substring(0,16)) fp $($pm[0].Groups[3].Value) (= build\agent2\prewarm1-bin MANIFEST.txt / legodimensions.exe sha256 on disk)" } else { 'unpinned (all 3 empty)' })"
[IO.File]::WriteAllText($tu, $newTxt.Replace($pm[0].Value, $pinLine), (New-Object System.Text.UTF8Encoding($false)))
[IO.File]::WriteAllText($tp, $newTxt.Replace($pm[0].Value, "`$Pw1Manifest = '$fakeM'; `$Pw1Exe = '$fakeX'; `$Pw1Fp = '$fakeF'"), (New-Object System.Text.UTF8Encoding($false)))
$ccombos = @('candpw1', 'candpw1 nativeonly xenosonly', 'candpw1 manual nativeonly', 'candpw1 explore nativeonly', 'candpw1 cand5 nativeonly zone', 'candpw1 cand6 nativeonly zone', 'candpw1 nativeonly zone dump')
foreach ($wc in $ccombos) {
    $a = RunT $tu ($wc -split ' '); $b = RunT $tp ($wc -split ' ')
    Check ($a.rc -eq 2 -and $b.rc -eq 2 -and $a.out -eq $b.out -and $a.out -notmatch 'not pinned' -and -not (Test-Path -LiteralPath (Join-Path $d 'logs'))) "'$wc': unpinned $($a.rc) pinned $($b.rc), output $(if ($a.out -eq $b.out) { 'identical' } else { 'DIFFERENT' }): $($b.out)"
}
foreach ($wc in @('candpw1 nativeonly zone', 'nativeonly candpw1', 'dryrun candpw1 nativeonly zone')) {
    $a = RunT $tu ($wc -split ' ')
    Check ($a.rc -eq 2 -and $a.out -match 'not pinned yet' -and -not (Test-Path -LiteralPath (Join-Path $d 'logs'))) "unpinned '$wc' exit $($a.rc): $($a.out)"
}
foreach ($pc in @(@('nativeonly', 'candpw1', 'zone'), @('nativeonly', 'candpw1', 'zone', "psoseed=$seed"), @('nativeonly', 'candpw1', 'zone', "psowarm=$rr\fx-ok"))) {
    $b = RunT $tp $pc; $suf = if ($pc -match '^psoseed=') { 's' } elseif ($pc -match '^psowarm=') { 'w' } else { '' }
    $cl = @($b.out -split "`n" | Where-Object { $_ -match '\] CANDPW1: ' })
    $okc = $cl.Count -eq 1 -and $cl[0] -match [regex]::Escape("$ws\build\agent2\prewarm1-bin (MANIFEST $($fakeM.Substring(0,16)), exe $($fakeX.Substring(0,16))), copy $d\bin-nativepw1, tag gppw1$suf-native, trace trace-nativepw1-STAMP, post --expect-fp $fakeF")
    $okp = if ($suf) { @($b.out -split "`n" | Where-Object { $_ -match '\] PSO ' -and $_ -match [regex]::Escape("pso-stage-STAMP\bin-nativepw1") }).Count -eq 1 } else { $b.out -notmatch '\] PSO ' }
    Check ($b.rc -eq 2 -and $okc -and $okp -and $b.out -match 'FAIL missing' -and (($b.out -match [regex]::Escape("FAIL missing $ws\build\agent2\prewarm1-bin\MANIFEST.txt")) -eq (-not (Test-Path -LiteralPath "$ws\build\agent2\prewarm1-bin\MANIFEST.txt")))) "pinned '$($pc -join ' ')' exit $($b.rc): CANDPW1 line ok $okc, PSO line/stage leaf ok $okp, reaches 'FAIL missing' (incl. build\agent2\prewarm1-bin\MANIFEST.txt while M2's bin is absent)"
}
Remove-Item -LiteralPath $tp, $tu -Force

"== 6 to the precondition stage (test copies at prewarm\: kit files missing there, so both exit 2 at 'FAIL missing'):"
"   OFF word sets: old vs new output identical; PSO word sets: new prints the PSO line, then the same FAIL lines"
foreach ($wc in @('nativeonly zone', 'nativeonly cand6 zone', 'nativeonly cand5 zone dump', 'dryrun nativeonly zone', 'explore', 'manual', 'manual dump nativeonly', '', 'xenosonly')) {
    $argv = @($wc -split ' ' | Where-Object { $_ }); $a = RunT $to $argv; $b = RunT $tn $argv
    Check ($a.rc -eq 2 -and $b.rc -eq 2 -and $a.out -eq $b.out -and $b.out -match 'FAIL missing' -and $b.out -notmatch 'PSO') "OFF '$wc': old $($a.rc) new $($b.rc), output $(if ($a.out -eq $b.out) { 'identical' } else { 'DIFFERENT' }) ($(@($b.out -split "`n").Count) lines)"
}
foreach ($pc in @(@('nativeonly', 'zone', "psoseed=$seed"), @('nativeonly', 'zone', "psoseed=$rel"), @('nativeonly', 'zone', "PsoSeed=$rel"), @('nativeonly', 'cand6', 'zone', "psoseed=$seed"), @('nativeonly', 'zone', "psowarm=$rr\fx-ok\"), @('dryrun', 'nativeonly', 'zone', "psowarm=$rr\fx-ok"))) {
    $r = RunT $tn $pc
    $pl = @($r.out -split "`n" | Where-Object { $_ -match '\] PSO ' })
    $rest = (@($r.out -split "`n" | Where-Object { $_ -notmatch '\] PSO ' }) -join "`n")
    $restOff = (RunT $to @($pc | Where-Object { $_ -notmatch '^(?i)pso' })).out
    Check ($r.rc -eq 2 -and $pl.Count -eq 1 -and $rest -eq $restOff -and $r.out -match 'FAIL missing') "'$($pc -join ' ')' exit $($r.rc); other lines $(if ($rest -eq $restOff) { '= the OFF run' } else { 'DIFFERENT' }); $($pl[0])"
}
foreach ($x in 'logs', 'post', 'dryrun-runs') { if (Test-Path -LiteralPath (Join-Path $d $x)) { Remove-Item -LiteralPath (Join-Path $d $x) -Recurse -Force } }

"== 7 PlanOnly: Rg-Args / Sidecar-Args / tag, old vs new (functions + arm block + tag lines evaluated from each file)"
function Defs([string]$path) {
    $e2 = $null; $a2 = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$e2); $src = Get-Content $path
    $fn = @($a2.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Rg-Args', 'Sidecar-Args', 'Cmd-Line' }, $true) | ForEach-Object { $_.Extent.Text })
    $i0 = [Array]::IndexOf($src, '$allArms = @('); $i1 = @(0..($src.Count - 1) | Where-Object { $src[$_] -like '$nativeFp = *' })[0]
    $tg = @($src | Where-Object { $_ -like '$tagBase = if *' -or $_ -like 'if ($Pso) { $tagBase += *' })
    [scriptblock]::Create((($src[$i0..$i1] + $tg + $fn) -join "`n"))
}
$bo = Defs "$d\old\gameplay-run.ps1"; $bn = Defs "$d\new\gameplay-run.ps1"
$newSrc = Get-Content "$d\new\gameplay-run.ps1"
Check ($newSrc -contains "`$PsoStage = ''; `$psoRec = `$null") "new sets `$PsoStage = '' unconditionally before Rg-Args is used (OFF: -BinDir = arm copy)"
function Plan($block, [string]$w, [string]$pso, [string]$stage) {
    $kit = $k; $rg = Join-Path $ws 'harness\run-game.ps1'; $stamp = '20990101-000000'; $Seconds = 1500
    $words = @($w -split ' ' | Where-Object { $_ }); $Manual = $words -contains 'manual'; $Explore = $words -contains 'explore'; $Zone = $words -contains 'zone'
    $Dump = $words -contains 'dump'; $Cand5 = $words -contains 'cand5'; $Cand6 = $words -contains 'cand6'; if ($Manual) { $Seconds = 1200 }
    $CandPw1 = $words -contains 'candpw1'; $Pw1Manifest = 'A' * 64; $Pw1Exe = 'B' * 64; $Pw1Fp = '0123456789abcdef'
    $route = Join-Path $kit $(if ($Explore) { 'explore-route.txt' } else { 'gameplay-route.txt' }); $psc = Join-Path $kit 'prompt_sidecar.py'; $tags = Join-Path $kit 'tags'
    $onSpecs = @('a=>batman@*', 'b=>gandalf@*'); $Pso = $pso; $PsoStage = $stage
    . $block
    $out = foreach ($arm in $arms) { "tag $tagBase-$($arm.name)"; Cmd-Line (Rg-Args $arm (Join-Path $kit 'runs') (Join-Path $kit "trace-$($arm.tr)-$stamp") $false); (Sidecar-Args $arm (Join-Path $kit 'runs') ([datetime]'2099-01-01')) -join ' ' }
    $out -join "`n"
}
foreach ($w in @('', 'nativeonly', 'nativeonly zone', 'xenosonly', 'explore', 'explore zone', 'manual', 'manual dump nativeonly', 'nativeonly cand5 zone', 'nativeonly cand5 zone dump', 'nativeonly cand6 zone')) {
    $po = Plan $bo $w '' ''; $pn = Plan $bn $w '' ''
    Check ($po -eq $pn) "OFF plan '$w': old = new ($(@($pn -split "`n" | Where-Object { $_ -like 'tag *' }) -join ', '))"
}
$st = Join-Path $k 'pso-stage-20990101-000000'
foreach ($c in @(@('nativeonly zone', 'seed', 'gps-native'), @('nativeonly zone', 'warm', 'gpw-native'), @('nativeonly cand6 zone', 'seed', 'gp6s-native'), @('nativeonly cand5 zone', 'warm', 'gp5w-native'))) {
    $leaf = if ($c[0] -match 'cand6') { 'bin-native6' } elseif ($c[0] -match 'cand5') { 'bin-native5' } else { 'bin-native' }
    $po = Plan $bo $c[0] '' ''; $pn = Plan $bn $c[0] $c[1] "$st\$leaf"
    $exp = $po.Replace("$(Join-Path $k $leaf)", "$st\$leaf") -replace "(tag |-Tag |--tag )gp[56]?-native", "`$1$($c[2])"
    Check ($pn -eq $exp) "PSO plan '$($c[0])' pso=$($c[1]): = the OFF plan with only -BinDir -> pso-stage-<stamp>\$leaf (K-S1: same basename) and tag -> $($c[2])"
}
# candpw1 (new only): = the old cand6 plan with the copy dir, trace dir and tag renamed
$p6 = Plan $bo 'nativeonly cand6 zone' '' ''
foreach ($c in @(@('', '', 'gppw1-native'), @('seed', "$st\bin-nativepw1", 'gppw1s-native'), @('warm', "$st\bin-nativepw1", 'gppw1w-native'))) {
    $pn = Plan $bn 'nativeonly candpw1 zone' $c[0] $c[1]
    $exp = $p6.Replace("$(Join-Path $k 'bin-native6')", $(if ($c[1]) { $c[1] } else { Join-Path $k 'bin-nativepw1' })).Replace('trace-native6-', 'trace-nativepw1-') -replace "(tag |-Tag |--tag )gp6-native", "`$1$($c[2])"
    $exp = $exp -replace '(?m)-Env (LEGO_NATIVE_TRACE_DIR=\S+\\trace-nativepw1-20990101-000000)(?= |$)', '-Env "$1;LEGO_NATIVE_PSO_STATS=1"'
    Check ($pn -eq $exp -and $pn -notmatch 'bin-native6|gp6-' -and ([regex]::Matches($pn, 'LEGO_NATIVE_PSO_STATS=1')).Count -eq 1) "candpw1 plan pso='$($c[0])': = the cand6 plan with -BinDir -> $(if ($c[1]) { 'pso-stage-<stamp>\bin-nativepw1' } else { 'bin-nativepw1' }), trace-nativepw1, tag $($c[2]), -Env + LEGO_NATIVE_PSO_STATS=1"
}

"== 8 unit tests: Read-PsoHeader, New-PsoStage, Add-PsoRecord, Remove-PsoStage (functions from new\, temp dirs)"
$fns = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Read-PsoHeader', 'New-PsoStage', 'Add-PsoRecord', 'Remove-PsoStage' }, $true) | ForEach-Object { $_.Extent.Text })
. ([scriptblock]::Create($fns -join "`n"))
$sayLog = New-Object Collections.Generic.List[string]; function Say([string]$s) { $sayLog.Add($s) }
$hh = Read-PsoHeader $seed
Check ($hh -and $hh.fp -eq 'e5c874ca2b87a59d' -and $hh.shaders -eq 780 -and $hh.recipes -eq 1130) "Read-PsoHeader(seed stand-in): fp $($hh.fp), $($hh.shaders) shaders, $($hh.recipes) recipes (want e5c874ca2b87a59d, 780, 1130)"
Check ((-not (Read-PsoHeader $short)) -and (-not (Read-PsoHeader "$d\old\gameplay-run.ps1")) -and (-not (Read-PsoHeader "$fx\missing.bin"))) 'Read-PsoHeader: 9-byte file, text file, missing file -> $null'
Add-Type -Path (Join-Path $ws 'harness\winhelper.cs') -ReferencedAssemblies System.Drawing
$u = Join-Path $env:TEMP "prewarm-unit-$PID"; New-Item -ItemType Directory -Force -Path "$u\armcopy" | Out-Null
foreach ($n in 'legodimensions.exe', 'a.dll', 'MANIFEST.txt') { [IO.File]::WriteAllText("$u\armcopy\$n", "arm $n") }
$armHash = @(Get-ChildItem "$u\armcopy" -File | ForEach-Object { "$($_.Name) $(Sha $_.FullName)" }) -join ';'
$arm = [pscustomobject]@{ name = 'native'; copy = "$u\armcopy"; pinned = "$u\pinned" }
$nativeFp = 'e5c874ca2b87a59d'
# C1
$Pso = 'seed'; $psoSrc = $seed; $PsoStage = "$u\pso-stage-c1\bin-native"
$rec = New-PsoStage $arm $PsoStage
$ok = $rec -and (Sha "$PsoStage\native-pso-seed.bin") -eq (Sha $seed) -and @(Get-ChildItem $PsoStage -Recurse -File).Count -eq 4 -and $rec.arm -eq 'C1' -and $rec.cold -eq $false -and $rec.fp -eq 'e5c874ca2b87a59d' -and $rec.recipes -eq 1130 -and $rec.sha256 -eq (Sha $seed) -and $rec.stage_from -eq "$u\armcopy"
Check $ok "New-PsoStage C1: stage = 3 arm files + native-pso-seed.bin (sha256 = seed); record arm C1, cold false, fp/recipes/sha256 ok"
Check ((@(Get-ChildItem "$u\armcopy" -File | ForEach-Object { "$($_.Name) $(Sha $_.FullName)" }) -join ';') -eq $armHash -and -not (Test-Path "$u\armcopy\native-pso-seed.bin")) 'New-PsoStage C1: arm copy dir unchanged (no seed, same 3 files and shas)'
Check (-not (New-PsoStage $arm $PsoStage)) 'New-PsoStage refuses an existing stage root (pso-stage-c1)'
Check (-not (New-PsoStage $arm "$u\pso-stage-c1\other")) 'New-PsoStage refuses a second leaf under an existing stage root'
# run.json from a real kit run (copy), patched as after a run
$rd = "$u\run-c1"; New-Item -ItemType Directory -Force -Path "$rd\cache" | Out-Null
[IO.File]::Copy((Join-Path $k 'runs\20261126-141029-gp-native\run.json'), "$rd\run.json"); [IO.File]::Copy($seed, "$rd\native-pso-seed.bin")
[IO.File]::WriteAllText("$rd\cache\native-pso.bin", 'blob'); [IO.File]::WriteAllText("$rd\cache\native-pso-recipes.bin", 'recipes')
$j0 = Get-Content "$rd\run.json" -Raw | ConvertFrom-Json; $b0 = [IO.File]::ReadAllBytes("$rd\run.json")
$r1 = Add-PsoRecord $rd $rec
$b1 = [IO.File]::ReadAllBytes("$rd\run.json"); $j1 = Get-Content "$rd\run.json" -Raw | ConvertFrom-Json
$same = -not @(Compare-Object @($j0.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value | ConvertTo-Json -Depth 6 -Compress)" }) @($j1.PSObject.Properties | Where-Object { $_.Name -ne 'seed_pso' } | ForEach-Object { "$($_.Name)=$($_.Value | ConvertTo-Json -Depth 6 -Compress)" })).Count
Check ($r1 -eq 0 -and $b1[0] -eq 0xEF -and $b1[1] -eq 0xBB -and $b1[2] -eq 0xBF -and $same -and $j1.seed_pso.mode -eq 'seed' -and $j1.seed_pso.cold -eq $false -and $j1.seed_pso.sha256 -eq (Sha $seed) -and $j1.seed_pso.after.'native-pso-seed.bin'.sha256 -eq (Sha $seed) -and $j1.seed_pso.after.'cache\native-pso.bin'.bytes -eq 4) "Add-PsoRecord on a copy of runs\20261126-141029-gp-native\run.json: exit $r1, BOM kept, all $(@($j0.PSObject.Properties).Count) old keys unchanged, seed_pso parsed (mode seed, cold false, sha256, after sizes)"
$py = (python -c "import sys; print(sys.executable)").Trim()
$pyOut = & $py -B -c "import json,sys; j=json.load(open(sys.argv[1],encoding='utf-8-sig')); s=j['seed_pso']; print(s['mode'], s['arm'], s['cold'], s['fp'], s['recipes'], len(s['files']))" "$rd\run.json"
Check ("$pyOut" -eq 'seed C1 False e5c874ca2b87a59d 1130 1') "python json.load(utf-8-sig) as gameplay_post.py reads run.json: $pyOut"
Check ((Add-PsoRecord $rd $rec) -eq 1 -and ((Sha "$rd\run.json") -eq (Sha "$rd\run.json"))) 'Add-PsoRecord refuses a second seed_pso (returns 1)'
$rb = "$u\run-bad"; New-Item -ItemType Directory -Force -Path $rb | Out-Null; [IO.File]::WriteAllText("$rb\run.json", '{ "a": [1, 2 }')
$hb = Sha "$rb\run.json"; $r3 = Add-PsoRecord $rb $rec
Check ($r3 -eq 1 -and (Sha "$rb\run.json") -eq $hb -and (Test-Path "$rb\seed_pso.json")) 'Add-PsoRecord on a broken run.json: returns 1, run.json restored byte-for-byte, record in seed_pso.json'
Remove-PsoStage; Check (-not (Test-Path "$u\pso-stage-c1") -and (Test-Path "$u\armcopy\a.dll") -and (Sha "$u\armcopy\a.dll") -eq ($armHash -split ';' | Where-Object { $_ -like 'a.dll *' }).Split(' ')[1]) 'Remove-PsoStage: stage root pso-stage-c1 gone, arm copy files (hard-link sources) intact'
# Remove-PsoStage never deletes a root that is not pso-stage-*
$keep = $PsoStage; $PsoStage = "$u\notastage\bin-native"; New-Item -ItemType Directory -Force -Path $PsoStage | Out-Null; [IO.File]::WriteAllText("$PsoStage\x.txt", 'x'); $sayLog.Clear()
Remove-PsoStage; Check ((Test-Path "$u\notastage\bin-native\x.txt") -and ($sayLog -join ' ') -match 'not removed \(not a pso-stage-\* dir\)') "Remove-PsoStage refuses a root that is not pso-stage-* (kept; note line: $($sayLog -join ' '))"
Remove-Item -LiteralPath "$u\notastage" -Recurse -Force; $PsoStage = $keep
# W1 from the fake C1 run dir
$Pso = 'warm'; $psoSrc = $rd; $PsoStage = "$u\pso-stage-w1\bin-native"
$rec2 = New-PsoStage $arm $PsoStage
$ok = $rec2 -and $rec2.arm -eq 'W1' -and $rec2.warm_from -eq $rd -and @($rec2.files).Count -eq 3 -and (Sha "$PsoStage\cache\native-pso-recipes.bin") -eq (Sha "$rd\cache\native-pso-recipes.bin") -and (Sha "$PsoStage\native-pso-seed.bin") -eq (Sha $seed) -and -not (Test-Path "$PsoStage\user") -and -not (Test-Path "$PsoStage\run.json")
Check $ok "New-PsoStage W1: stage = arm files + native-pso-seed.bin + cache\* of the warm run (sha256 = source); no user\, no run.json; record arm W1, warm_from"
Remove-PsoStage; Check (-not (Test-Path "$u\pso-stage-w1")) 'Remove-PsoStage after W1: stage root pso-stage-w1 gone'
Remove-Item -LiteralPath $u -Recurse -Force

"== 9 D10 / PW-S1 static"
$writes = @($newSrc | Where-Object { $_ -match 'pso' -and $_ -cmatch '(\[IO\.File\]::Copy|Copy-Item|WriteAll|Set-Content|New-Item|HardLink|Remove-Item)' -and $_ -match '\$arm\.(copy|pinned)' -and $_ -notmatch 'HardLink\(\$x, \$f\.FullName\)' })
Check ($writes.Count -eq 0) "no PSO line writes into `$arm.copy / `$arm.pinned (only New-PsoStage reads `$arm.copy as hard-link source)"
$pw = @('harness\legodimensions.toml', 'harness\run-game.ps1') | ForEach-Object { Join-Path $ws $_ }
$pw += "$d\new\gameplay-run.ps1", "$d\new\RUN-GAMEPLAY.cmd", "$d\new\RUN-EXPLORE.cmd", "$d\new\RUN-MANUAL.cmd"
$pw += @(Get-ChildItem (Join-Path $ws 'build\agent16\pack\native6pack-bin'), (Join-Path $k 'bin-native') -File -Include *.toml, *.ini -Recurse -ErrorAction SilentlyContinue | ForEach-Object FullName)
$hits = @(Select-String -LiteralPath $pw -Pattern 'PSO_PREPARE_THREADS|PSO_WARM_THREADS' -ErrorAction SilentlyContinue)
Check ($hits.Count -eq 0) "PW-S1: LEGO_NATIVE_PSO_PREPARE_THREADS / _WARM_THREADS set nowhere in $($pw.Count) files (harness toml + run-game, new kit ps1 + 3 cmds, bin tomls/inis); kit -Env = LEGO_NATIVE_TRACE_DIR [+ LEGO_DUMP_MISSING_SHADERS] [+ LEGO_NATIVE_PSO_STATS=1 with candpw1]; run-game drops inherited LEGO_*"
$st1 = @($newSrc | Where-Object { $_ -match 'LEGO_NATIVE_PSO_STATS' -and $_ -notmatch '^\s*#' })
Check ($st1.Count -eq 2 -and -not @($st1 | Where-Object { $_ -notmatch '^\s*if \(\$CandPw1\) ' }).Count -and @($st1 | Where-Object { $_ -match "\`$e \+= ';LEGO_NATIVE_PSO_STATS=1'" }).Count -eq 1) "LEGO_NATIVE_PSO_STATS=1: $($st1.Count) code lines in new ps1, all under 'if (`$CandPw1)' (-Env add + CANDPW1 log line)"

"== 10 installer static (install-prewarm.ps1 is NOT run): parse, sha tables, gates present"
$ip = Join-Path $d 'install-prewarm.ps1'; $e3 = $null; $a3 = [System.Management.Automation.Language.Parser]::ParseFile($ip, [ref]$null, [ref]$e3)
Check ($e3.Count -eq 0) "install-prewarm.ps1 $(Sha $ip) parse errors $($e3.Count)"
$tbl = @{}
foreach ($as in @($a3.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -in '$oldSha', '$newSha' -and $n.Right.Expression -is [System.Management.Automation.Language.HashtableAst] }, $true))) {
    $tbl[$as.Left.Extent.Text] = & ([scriptblock]::Create($as.Right.Extent.Text))
}
foreach ($f in $files) {
    Check ($tbl['$oldSha'][$f] -eq (Sha "$k\$f") -and $tbl['$oldSha'][$f] -eq (Sha "$d\old\$f") -and $tbl['$newSha'][$f] -eq (Sha "$d\new\$f")) "installer table $f`: oldSha = live = old\ $($tbl['$oldSha'][$f].Substring(0,8)), newSha = new\ $($tbl['$newSha'][$f].Substring(0,8))"
}
$isrc = [IO.File]::ReadAllText($ip)
Check ($isrc -match "param\(\[switch\]\`$Rollback\)" -and $isrc -match 'Get-Process -Name legodimensions' -and $isrc -match 'waiter has an active RUN' -and $isrc -match 'GO\.txt pending' -and $isrc -match 'final \$f' -and $isrc -notmatch "RunCmd \S+ '(?!pincheck')" -and $isrc -notmatch 'run-game\.ps1|Start-Process [^c]') 'installer: -Rollback, game / waiter RUN / GO.txt gates, final hash check; RunCmd only with pincheck, no run-game, no other Start-Process'

Remove-Item -LiteralPath $to, $tn -Force
Remove-Item -LiteralPath $rr -Recurse -Force
"CHECK $(if ($bad) { "FAIL ($bad)" } else { 'ALL PASS' })"; exit $(if ($bad) { 1 } else { 0 })
