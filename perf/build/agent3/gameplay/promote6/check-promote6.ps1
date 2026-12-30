# check-promote6.ps1 - static (PlanOnly) check of promote6\new\ against the live kit. Read-only for the kit, the bins
# and every other agent dir; writes only a temp apply-test copy under $env:TEMP. Never runs gameplay-run.ps1 or a game.
$ErrorActionPreference = 'Stop'
$d = $PSScriptRoot; $k = Split-Path $d -Parent; $ws = (Resolve-Path (Join-Path $k '..\..\..')).Path
$files = 'gameplay-run.ps1', 'RUN-EXPLORE.cmd', 'RUN-GAMEPLAY.cmd', 'RUN-MANUAL.cmd'
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
$bad = 0; function Check([bool]$ok, [string]$what) { "$(if ($ok) { 'ok  ' } else { 'FAIL' }) $what"; if (-not $ok) { $script:bad++ } }
# 1 shas: old\ = live, new\, diff
foreach ($f in $files) { "old $f $(Sha "$d\old\$f")  new $(Sha "$d\new\$f")"; Check ((Sha "$d\old\$f") -eq (Sha "$k\$f")) "old\$f = live" }
"diff $(Sha "$d\promote6.diff")"
# 2 byte-true diff: git apply on a temp copy of old\ gives new\ exactly
$t = Join-Path $env:TEMP "promote6-apply-$PID"; New-Item -ItemType Directory -Force -Path $t | Out-Null
foreach ($f in $files) { [IO.File]::Copy("$d\old\$f", "$t\$f", $true) }
$null = & cmd /c "cd /d `"$t`" && git -c core.autocrlf=false apply -p2 --whitespace=nowarn `"$d\promote6.diff`" 2>&1"
foreach ($f in $files) { Check ((Sha "$t\$f") -eq (Sha "$d\new\$f")) "git apply old\ + promote6.diff = new\$f" }
Remove-Item -LiteralPath $t -Recurse -Force
# 3 formats + parse
foreach ($f in $files) {
    $b = [IO.File]::ReadAllBytes("$d\new\$f"); $cr = @($b | Where-Object { $_ -eq 13 }).Count; $lf = @($b | Where-Object { $_ -eq 10 }).Count
    $want = if ($f -like '*.cmd') { $cr -eq $lf } else { $cr -eq 0 }
    Check ($want -and $b[0] -ne 0xEF -and -not @($b | Where-Object { $_ -gt 127 }).Count) "new\$f line endings as live (CR $cr, LF $lf), no BOM, ASCII"
}
$e = $null; $null = [System.Management.Automation.Language.Parser]::ParseFile("$d\new\gameplay-run.ps1", [ref]$null, [ref]$e)
Check ($e.Count -eq 0) "new\gameplay-run.ps1 parse errors $($e.Count) (PS $($PSVersionTable.PSVersion))"
# 4 pins: GPPIN_01 = new ps1; the other 24 pins unchanged and still = the live files; 25 pins per cmd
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
    Check ($pn.Count -eq 25 -and $m -eq 0 -and $diffPins.Count -eq 0 -and $pn[0] -match $hn) "new\$c pins: $($pn.Count) (want 25), mismatches $m (GPPIN_01 -> new\gameplay-run.ps1 $($hn.Substring(0,8))), other pins changed $($diffPins.Count)"
}
# 5 PlanOnly: evaluate new\gameplay-run.ps1's arm block (from '$allArms = @(' to the '$nativeFp =' line) per word set
$src = Get-Content "$d\new\gameplay-run.ps1"
$i0 = [Array]::IndexOf($src, '$allArms = @('); $i1 = @(0..($src.Count - 1) | Where-Object { $src[$_] -like '$nativeFp = *' })[0]
$block = [scriptblock]::Create(($src[$i0..$i1] -join "`n"))
$kit = $k; $pin6 = '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6'
$cases = @(
    @{ w = ''; exp = 'native6pack-bin|bin-native|6D841C1E|native|e5c874ca2b87a59d' },
    @{ w = 'nativeonly zone'; exp = 'native6pack-bin|bin-native|6D841C1E|native|e5c874ca2b87a59d' },
    @{ w = 'explore'; exp = 'native6pack-bin|bin-native|6D841C1E|native|e5c874ca2b87a59d' },
    @{ w = 'manual dump nativeonly'; exp = 'native6pack-bin|bin-native|6D841C1E|native|e5c874ca2b87a59d' },
    @{ w = 'nativeonly cand5 zone'; exp = 'native5pack-bin|bin-native5|787CD694|native5|a349d5292f67b127' },
    @{ w = 'nativeonly cand5 zone dump'; exp = 'native5pack-bin|bin-native5|787CD694|native5d|a349d5292f67b127' },
    @{ w = 'nativeonly cand6 zone'; exp = 'native6pack-bin|bin-native6|6D841C1E|native6|e5c874ca2b87a59d' }
)
foreach ($c in $cases) {
    $words = @($c.w -split ' ' | Where-Object { $_ }); $Manual = $words -contains 'manual'; $Explore = $words -contains 'explore'
    $Dump = $words -contains 'dump'; $Cand5 = $words -contains 'cand5'; $Cand6 = $words -contains 'cand6'
    . $block
    $n = $allArms[0]; $got = "$(Split-Path $n.pinned -Leaf)|$(Split-Path $n.copy -Leaf)|$($n.manifest.Substring(0,8))|$($n.tr)|$nativeFp"
    Check ($got -eq $c.exp) "plan '$($c.w)': arms $(($arms | ForEach-Object name) -join ',') native = $got; xenos = $(Split-Path $allArms[1].pinned -Leaf) $($allArms[1].manifest.Substring(0,8))"
}
# 6 the new default pin vs the real bin (read-only hash of its MANIFEST only)
$m6 = Sha (Join-Path $ws 'build\agent16\pack\native6pack-bin\MANIFEST.txt')
Check ($m6 -eq $pin6) "build\agent16\pack\native6pack-bin\MANIFEST.txt $m6 = default native pin"
Check ($src -contains "`$wiringFp = '39129c4c059be5f0'   # dryrun native wiring stand-in: M16's native4bp smoke run (always 39129c4c)") 'dryrun wiring stand-in unchanged (M16 smoke4bp run, 39129c4c)'
"CHECK $(if ($bad) { "FAIL ($bad)" } else { 'ALL PASS' })"; exit $(if ($bad) { 1 } else { 0 })
