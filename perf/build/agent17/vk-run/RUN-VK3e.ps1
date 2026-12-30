# M17 RUN-VK3e = RUN-VK3d with two audio arms, cap 1100 s (past the fire cutscene: v3 marks gandalf ~481-495 s, wyldstyle ~619-634 s, in-level ~713 s):
#   android-opt-nullaudio = ..\vk-bin-null (vk-bin-opt exe + rexruntime.dll with patches\06) + toml-android-opt-nullaudio.toml (audio_null_driver=true: M18 patch 20 NullAudioDriver, the phone's audio path)
#   android-opt-sdldummy  = ..\vk-bin-opt + toml-android-opt.toml + env SDL_AUDIO_DRIVER=dummy (SDL path, no device)
# summary.txt adds: shot md5s (identical consecutive frames = freeze) and audio log lines.
# was: RUN-VK3d = RUN-VK3c + arms android-opt-rbn (toml-android-opt-rbn: T1 readback off, vk-bin-opt) and xd3d12-rb0 (toml-xd3d12-rb0: readback_resolve_max_kb 0), cap 1100 s.
# v3b (= v3 + fix: the shots temp dir name matched the sidecar's run-dir search, so v3's sidecar tailed it
# instead of the run dir and never placed the tags). PC Vulkan proxy GAMEPLAY run (xenos plugin, Vulkan backend, NATIVE_GPU=OFF build).
#   RUN-VK3c.cmd default | android-b | android-opt | xd3d12          stage + run (1800 s cap) with the gameplay route + summary
#   RUN-VK3c.cmd dryrun default | android-b | android-opt | xd3d12   stage only (mirror, toml, command line, route + sidecar check), no launch
# Arms: default     = ..\vk-bin     + toml-default.toml   (shipped compat keys, vulkan, sparse off, framerate_limit 60)
#       android-b   = ..\vk-bin     + toml-android-b.toml (plan section 6 + framerate_limit 30 + sparse off + soft_lifetime 25)
#       android-opt = ..\vk-bin-opt + toml-android-opt.toml (android-b + the opt build's patches / cvars)
#       xd3d12      = ..\vk-bin     + toml-xd3d12.toml (= toml-default but gpu_backend='d3d12': same exe, xenos D3D12 backend; A/B for Vulkan-only rendering issues)
# v3 vs v2: route kit3\route-v3.txt goes title -> New Game -> story -> the 3 figure prompts -> ~8 min of walk/fight in
# the first level. Gates are Toy Pad LED lines (the Vulkan arms log no 'Native frontend transition' lines). Beside the
# game it runs kit3\gameplay\prompt_sidecar.py (copy of build\agent3\gameplay\prompt_sidecar.py; imports the copies in
# kit3\toypad) with Agent 3's gameplay-run.ps1 arguments: starter tags 2 s after the all-pads-white line, the 3 story
# prompts from the LEDs, --zone --zone-delay 45. It talks to the game's Toy Pad emulation on 127.0.0.1:9191 (no desktop
# input) and writes <run>\toypad-events.csv. Pad input: virtual XInput pad (kit3\vpad, shared state file).
# Memory: kit3\sampler.ps1 (1 s, external counters) -> mem.csv; window screenshots every 60 s -> shots\.
# summary.txt adds route progress (marks reached, LOAD count) and an IN-LEVEL memory window (from the in-level mark).
# Exit: 0 ok, 1 crash/early exit/dump (run-game), 2 refused/bad args/missing bin.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$mode = 'run'; $arm = ''
if ($args.Count -ge 1 -and $args[0] -eq 'dryrun') { $mode = 'dryrun'; if ($args.Count -ge 2) { $arm = "$($args[1])" } }
elseif ($args.Count -ge 1) { $arm = "$($args[0])" }
if ($arm -notin @('android-opt-nullaudio', 'android-opt-sdldummy')) { Write-Host 'usage: RUN-VK3e.cmd [dryrun] android-opt-nullaudio|android-opt-sdldummy'; exit 2 }
$seconds = 1100
if ($env:M17_VK_SECONDS) { $seconds = [int]$env:M17_VK_SECONDS }
$root = Split-Path -Parent $here
$bin = if ($arm -eq 'android-opt-nullaudio') { Join-Path $root 'vk-bin-null' } else { Join-Path $root 'vk-bin-opt' }
if (-not (Test-Path -LiteralPath (Join-Path $bin 'legodimensions.exe'))) { Write-Host "REFUSED: no legodimensions.exe in $bin"; exit 2 }
foreach ($dll in 'rexruntime.dll', 'rexgpu-xenos.dll') {
    if (-not (Test-Path -LiteralPath (Join-Path $bin $dll))) { Write-Host "REFUSED: no $dll in $bin"; exit 2 }
}
$kit = Join-Path $here 'kit3'
$route = Join-Path $kit 'route-v3.txt'; $vpad = Join-Path $kit 'vpad\xinput1_4.dll'
$psc = Join-Path $kit 'gameplay\prompt_sidecar.py'; $tags = Join-Path $kit 'tags'
$tomlName = if ($arm -eq 'android-opt-sdldummy') { 'toml-android-opt.toml' } else { "toml-$arm.toml" }
$toml = Join-Path $here $tomlName
if (-not (Test-Path -LiteralPath $toml)) { Write-Host "REFUSED: no $toml"; exit 2 }
foreach ($p in @($route, $vpad, $psc, (Join-Path $kit 'toypad\toypad_sidecar.py'), (Join-Path $tags 'batman.bin'), (Join-Path $tags 'gandalf.bin'), (Join-Path $tags 'wyldstyle.bin'))) {
    if (-not (Test-Path -LiteralPath $p)) { Write-Host "REFUSED: missing $p"; exit 2 }
}
$tag = "$arm-v3"
$runs = Join-Path $here 'runs'
New-Item -ItemType Directory -Force -Path $runs | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$memTmp = Join-Path $runs "_mem-$stamp-$tag.csv"
$shotTmp = Join-Path $runs "_shots-$stamp-$($arm)_v3"   # v3b: must NOT contain "-<tag>" (the sidecar's find_run matches "-" + tag in any dir name)
$scOut = Join-Path $runs "_sidecar-$stamp-$tag.out.txt"; $scErr = Join-Path $runs "_sidecar-$stamp-$tag.err.txt"

# the real python (not the WindowsApps alias), so the Start-Process pid is the sidecar itself
$ErrorActionPreference = 'Continue'
$py = "$(& python -B -c 'import sys; print(sys.executable)' 2>$null | Select-Object -Last 1)".Trim()
$ErrorActionPreference = 'Stop'
if (-not $py -or -not (Test-Path -LiteralPath $py -PathType Leaf)) { Write-Host "REFUSED: cannot resolve python ('$py')"; exit 2 }
$onSpecs = @('pad (?P<pad>[123]) mode 3 lit (00 00 16|00 00 05)=>batman@*', 'pad (?P<pad>[123]) mode 3 lit (F4 69 16|3D 1A 05)=>gandalf@*',
    'pad (?P<pad>[123]) mode 3 lit (F4 00 16|3D 00 05)=>wyldstyle@*')
function Sidecar-Args([datetime]$t0) {
    $s = @('-B', $psc, '--runs-root', $runs, '--tag', $tag, '--not-before', $t0.ToString('o'), '--tags-dir', $tags,
        '--find-timeout', '300', '--timeout', "$($seconds + 240)", '--delay', '2', '--boot', 'starter')
    foreach ($o in $onSpecs) { $s += @('--on', $o) }
    $s + @('--zone', '--zone-delay', '45')
}
function Quote([string[]]$x) { $x | ForEach-Object { if ("$_" -match '[\s|<>]') { '"' + $_ + '"' } else { "$_" } } }

$pre = New-Object System.Collections.Generic.List[string]
$pre.Add("python    $py")
$ErrorActionPreference = 'Continue'
$null = & $py -B $psc --help 2>&1; $hrc = $LASTEXITCODE
$tc = "import sys; sys.path.insert(0, r'$(Join-Path $kit 'toypad')'); import ldtag, toypad_client as tc; t = tc.starter_tags(r'$tags'); print('tags ok: ' + ', '.join('%s id=%d pad=%d' % (n, ldtag.figure_id(x), p) for n, p, i, x in t)); sys.exit(0 if len(t) == 3 else 1)"
$tco = @(& $py -B -c $tc 2>&1 | ForEach-Object { "$_" }); $trc = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$pre.Add("sidecar   --help exit $hrc; $($tco -join ' ') (exit $trc)")
if ($hrc -ne 0 -or $trc -ne 0) { $pre | ForEach-Object { Write-Host $_ }; Write-Host 'REFUSED: prompt sidecar check failed'; exit 2 }

$job = $null; $sp = $null
$t0 = Get-Date
if ($mode -eq 'run') {
    New-Item -ItemType Directory -Force -Path $shotTmp | Out-Null
    $job = Start-Job -FilePath (Join-Path $kit 'sampler.ps1') -ArgumentList $memTmp, $runs, $shotTmp, 60, 180, ($seconds + 300), 1
    $sp = Start-Process -FilePath $py -NoNewWindow -PassThru -RedirectStandardOutput $scOut -RedirectStandardError $scErr -ArgumentList @(Quote (Sidecar-Args $t0))
    $null = $sp.Handle
    $pre.Add("sidecar   pid $($sp.Id): $py $((Quote (Sidecar-Args $t0)) -join ' ')")
} else {
    $pre.Add("sidecar   (dry run, not started): $py $((Quote (Sidecar-Args $t0)) -join ' ')")
}
$rgArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $kit 'run-game.ps1'),
    '-BinDir', $bin, '-Toml', $toml, '-RunsRoot', $runs, '-Tag', $tag, '-Seconds', "$seconds", '-NoAnalyse',
    '-InputScript', $route, '-VPadDll', $vpad)
if ($mode -eq 'dryrun') { $rgArgs += '-DryRun' }
if ($arm -eq 'android-opt-sdldummy') { $env:SDL_AUDIO_DRIVER = 'dummy'; $env:SDL_AUDIODRIVER = 'dummy' }   # inherited by run-game -> game
$pre.Add("audio     arm $arm; bin $bin; toml $tomlName; SDL_AUDIO_DRIVER='$($env:SDL_AUDIO_DRIVER)'")
$ErrorActionPreference = 'Continue'
$out = @(& powershell.exe @rgArgs 2>&1 | ForEach-Object { "$_" })
$rc = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$out | ForEach-Object { Write-Host $_ }
$runLine = $out | Where-Object { $_ -match '^run\s+(.+)$' } | Select-Object -First 1
$run = if ($runLine) { ($runLine -replace '^run\s+', '').Trim() } else { $null }
$scRc = 'n/a'
if ($sp) {
    if (-not $sp.WaitForExit(45000)) { try { $sp.Kill() } catch { }; $scRc = 'killed after 45 s (started by this script)' } else { $scRc = "exit $($sp.ExitCode)" }
}
if ($job) { $null = Wait-Job $job -Timeout 60; Stop-Job $job -ErrorAction SilentlyContinue; Receive-Job $job -ErrorAction SilentlyContinue | Out-Null; Remove-Job $job -Force -ErrorAction SilentlyContinue }
if (-not $run -or -not (Test-Path -LiteralPath $run)) { $pre | ForEach-Object { Write-Host $_ }; Write-Host "no run dir (run-game exit $rc)"; if ($rc -eq 0) { $rc = 2 }; exit $rc }
Set-Content -LiteralPath (Join-Path $run 'run-vk.log') -Value ($pre + $out) -Encoding utf8

$S = New-Object System.Collections.Generic.List[string]
$S.Add("M17 PC Vulkan proxy v3 (route kit3\route-v3.txt + prompt sidecar) - arm $arm - mode $mode - $(Get-Date -Format o)")
$pre | ForEach-Object { $S.Add($_) }
$out | Where-Object { $_ -match '^input\s|^\s+pad loaded|bad -InputScript' } | ForEach-Object { $S.Add($_.Trim()) }
$S.Add("run dir   $run")
$S.Add("run-game  exit $rc")
$S.Add("bin       $bin  exe sha256 $((Get-FileHash -LiteralPath (Join-Path $bin 'legodimensions.exe')).Hash)")
$S.Add("toml      $toml  sha256 $((Get-FileHash -LiteralPath $toml).Hash)")
$rt = Get-Content -LiteralPath (Join-Path $run 'legodimensions.toml')
foreach ($key in 'gpu_plugin', 'gpu_backend', 'vulkan_sparse_shared_memory', 'framerate_limit', 'frame_rate', 'texture_cache_memory_limit_soft', 'texture_cache_memory_limit_hard', 'texture_cache_memory_limit_soft_lifetime', 'present_effect') {
    $l = $rt | Where-Object { $_ -match "^\s*$key\s*=" } | Select-Object -First 1
    $S.Add(("  {0,-40} {1}" -f $key, $(if ($l) { ($l -split '=', 2)[1].Trim() } else { '(unset)' })))
}

if ($mode -eq 'run') {
    foreach ($n in 'summary.txt', 'summary.json') {
        $f = Join-Path $run $n
        if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination (Join-Path $run "runstats-$n") -Force }
    }
    if (Test-Path -LiteralPath $memTmp) { Move-Item -LiteralPath $memTmp -Destination (Join-Path $run 'mem.csv') -Force }
    if (Test-Path -LiteralPath $shotTmp) { Move-Item -LiteralPath $shotTmp -Destination (Join-Path $run 'shots') -Force }
    foreach ($f in @($scOut, $scErr)) { if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination (Join-Path $run ((Split-Path -Leaf $f) -replace '^_sidecar-\d{8}-\d{6}-[^.]+', 'sidecar')) -Force } }
    $S.Add("sidecar   $scRc; output sidecar.out.txt / sidecar.err.txt; events toypad-events.csv")
    # route progress
    $inLevelT = $null
    $ic = Join-Path $run 'input.csv'
    if (Test-Path -LiteralPath $ic) {
        $ir = @(Import-Csv -LiteralPath $ic)
        $marks = @($ir | Where-Object { $_.cmd -eq 'mark' } | ForEach-Object { "$($_.args)@$([int][double]$_.t_s)" })
        $tos = @($ir | Where-Object { $_.result -like 'TIMEOUT*' } | ForEach-Object { "L$($_.line) $($_.cmd) $($_.args)" })
        $S.Add("route     $($ir.Count - 1) steps run; marks (label@s): $($marks -join ' ')")
        $S.Add("route     $($tos.Count) timeouts: $(($tos | Select-Object -First 8) -join ' | ')")
        $il = $ir | Where-Object { $_.cmd -eq 'mark' -and $_.args -eq 'in-level' } | Select-Object -First 1
        if ($il) { $inLevelT = [double]$il.t_s }
    }
    $gl = Join-Path $run 'game.log'
    if (Test-Path -LiteralPath $gl) {
        $loads = @(Select-String -LiteralPath $gl -Pattern 'Toypad listener: LOAD').Count
        $story = (Select-String -LiteralPath $gl -Pattern 'pad 3 mode 3 lit 00 00 00 \(on 0 off 0 count 1 speed 3\)' | Select-Object -First 1)
        $title = (Select-String -LiteralPath $gl -Pattern 'pad 3 mode 3 lit FF 00 00 \(on 0 off 0 count 1 speed 30\)' | Select-Object -First 1)
        $S.Add("markers   title $(if ($title) { $title.Line.Substring(12, 12) } else { 'NOT SEEN' }); story $(if ($story) { $story.Line.Substring(12, 12) } else { 'NOT SEEN' }); Toypad LOADs $loads")
    }
    function Med($v) { $s = @($v | Sort-Object); if (-not $s.Count) { return $null }; $s[[int][math]::Floor(($s.Count - 1) / 2)] }
    function Pk($v) { $s = @($v); if (-not $s.Count) { return $null }; ($s | Measure-Object -Maximum).Maximum }
    $memCsv = Join-Path $run 'mem.csv'
    if (Test-Path -LiteralPath $memCsv) {
        $all = @(Import-Csv -LiteralPath $memCsv | Where-Object { $_.private_mb -and $_.gpu_dedicated_mb -ne '' })
        $windows = @(@('whole run', $all))
        if ($null -ne $inLevelT) { $windows += , @("in-level (t >= $([int]$inLevelT) s)", @($all | Where-Object { [double]$_.t_s -ge $inLevelT })) }
        foreach ($w in $windows) {
            $rows = @($w[1])
            $S.Add("memory    $($w[0]): $($rows.Count) samples at 1 s (MB = MiB)")
            $S.Add(('  {0,-22} {1,10} {2,10}' -f 'counter', 'peak', 'median'))
            foreach ($c in 'private_mb', 'ws_mb', 'gpu_dedicated_mb', 'gpu_shared_mb') {
                $v = @($rows | ForEach-Object { [double]$_.$c })
                $S.Add(('  {0,-22} {1,10} {2,10}' -f $c, (Pk $v), (Med $v)))
            }
            $tot = @($rows | ForEach-Object { [double]$_.private_mb + [double]$_.gpu_dedicated_mb + [double]$_.gpu_shared_mb })
            $ph = @($rows | ForEach-Object { [double]$_.ws_mb + [double]$_.gpu_dedicated_mb + [double]$_.gpu_shared_mb })
            $S.Add(('  {0,-22} {1,10} {2,10}' -f 'private+gpu_ded+shr', (Pk $tot), (Med $tot)))
            $S.Add(('  {0,-22} {1,10} {2,10}' -f 'ws+gpu_ded+shr (N30)', (Pk $ph), (Med $ph)))
        }
        if ($null -eq $inLevelT) { $S.Add('memory    in-level window: the in-level mark was NOT reached') }
    } else { $S.Add('memory    NO mem.csv (sampler did not find the game?)') }
    $sj = Join-Path $run 'runstats-summary.json'
    if (Test-Path -LiteralPath $sj) {
        $txt = Get-Content -LiteralPath $sj -Raw
        $fm = [regex]::Matches($txt, '"fps_median":\s*([0-9.]+)') | ForEach-Object { $_.Groups[1].Value }
        $fa = [regex]::Matches($txt, '"fps_mean":\s*([0-9.]+)') | ForEach-Object { $_.Groups[1].Value }
        $S.Add("fps       median $(@($fm) -join ' / ')   mean $(@($fa) -join ' / ')   (runstats-summary.json)")
    } else { $S.Add('fps       no runstats-summary.json') }
    $rj = Join-Path $run 'run.json'
    if (Test-Path -LiteralPath $rj) {
        $j = Get-Content -LiteralPath $rj -Raw | ConvertFrom-Json
        $S.Add("process   elapsed $($j.elapsed_s) s; exited_early $($j.exited_early); exit $($j.exit_code_hex); close $($j.close_method) ($($j.close_seconds) s); wer $($j.wer_seen); crash events $(@($j.crash_events).Count); dumps $(@($j.dumps).Count); peak ws $($j.process.peak_ws_mb) MB, private $($j.process.peak_private_mb) MB, threads $($j.process.peak_threads)")
    }
    if (Test-Path -LiteralPath $gl) {
        $hits = @(Select-String -LiteralPath $gl -Pattern '(?i)\berror\b|fatal|assert|device lost|VK_ERROR|out of memory|STUCK' | ForEach-Object { $_.Line.Trim() })
        $S.Add("game.log  $((Get-Item -LiteralPath $gl).Length) bytes; $($hits.Count) error/fatal/assert/stuck lines; first 15:")
        $hits | Select-Object -First 15 | ForEach-Object { $S.Add('  ' + $(if ($_.Length -gt 220) { $_.Substring(0, 220) } else { $_ })) }
    } else { $S.Add('game.log  missing') }
    $shots = @(Get-ChildItem -LiteralPath (Join-Path $run 'shots') -Filter *.png -ErrorAction SilentlyContinue)
    $S.Add("shots     $($shots.Count) png in shots\")
    $prev = ''; $same = 0; $md = New-Object System.Collections.Generic.List[string]
    foreach ($sh in ($shots | Sort-Object Name)) { $h = (Get-FileHash -Algorithm MD5 -LiteralPath $sh.FullName).Hash.Substring(0, 8).ToLower(); if ($h -eq $prev) { $same++ }; $prev = $h; $md.Add("$($sh.BaseName)=$h") }
    $S.Add("shot md5  $same consecutive identical pairs; $($md -join ' ')")
    if (Test-Path -LiteralPath $gl) {
        $au = @(Select-String -LiteralPath $gl -Pattern '(?i)audio_null_driver|NullAudio|AudioWorker|AudioSystem|XAudio|\bapu\b|R6025|BugCheck|SDL.*audio' | ForEach-Object { $_.Line.Trim() })
        $S.Add("audio log $($au.Count) lines; first 12:")
        $au | Select-Object -First 12 | ForEach-Object { $S.Add('  ' + $(if ($_.Length -gt 200) { $_.Substring(0, 200) } else { $_ })) }
    }
} else {
    $S.Add('DRY RUN: staged only, game and sidecar not launched.')
}
[IO.File]::WriteAllLines((Join-Path $run 'summary.txt'), $S)
$S | ForEach-Object { Write-Host $_ }
exit $rc
