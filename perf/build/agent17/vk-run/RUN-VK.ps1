# M17 phase 2: PC Vulkan proxy run (xenos plugin, Vulkan backend, NATIVE_GPU=OFF build in ..\vk-bin).
#   RUN-VK.cmd default | android            stage + run ~600 s (title screen / attract loop, no input) + summary
#   RUN-VK.cmd dryrun default | android     stage only (mirror, toml, command line), no launch
# Run dir: vk-run\runs\<stamp>-<arm>\ (kit\run-game.ps1 = copy of DimensionsRecomp\perf\harness\run-game.ps1).
# Memory: kit\sampler.ps1 (1 s, external counters: Private Bytes, Working Set, GPU Process Memory
# Dedicated/Shared Usage) -> mem.csv; window screenshots every 120 s -> shots\.
# summary.txt = this script's readout; runstats.py's own summary is kept as runstats-summary.txt/.json.
# Exit: 0 ok, 1 crash/early error exit, 2 refused/bad args/missing bin.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$mode = 'run'; $arm = ''
if ($args.Count -ge 1 -and $args[0] -eq 'dryrun') { $mode = 'dryrun'; if ($args.Count -ge 2) { $arm = "$($args[1])" } }
elseif ($args.Count -ge 1) { $arm = "$($args[0])" }
if ($arm -notin @('default', 'android')) { Write-Host 'usage: RUN-VK.cmd [dryrun] default|android'; exit 2 }
$seconds = 600
if ($env:M17_VK_SECONDS) { $seconds = [int]$env:M17_VK_SECONDS }
$bin = if ($env:M17_VKBIN) { $env:M17_VKBIN } else { Join-Path (Split-Path -Parent $here) 'vk-bin' }
if (-not (Test-Path -LiteralPath (Join-Path $bin 'legodimensions.exe'))) { Write-Host "REFUSED: no legodimensions.exe in $bin (Vulkan proxy not built yet)"; exit 2 }
foreach ($dll in 'rexruntime.dll', 'rexgpu-xenos.dll') {
    if (-not (Test-Path -LiteralPath (Join-Path $bin $dll))) { Write-Host "REFUSED: no $dll in $bin"; exit 2 }
}
$toml = Join-Path $here "toml-$arm.toml"
$runs = Join-Path $here 'runs'
New-Item -ItemType Directory -Force -Path $runs | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$memTmp = Join-Path $runs "_mem-$stamp-$arm.csv"
$shotTmp = Join-Path $runs "_shots-$stamp-$arm"

$job = $null
if ($mode -eq 'run') {
    New-Item -ItemType Directory -Force -Path $shotTmp | Out-Null
    $job = Start-Job -FilePath (Join-Path $here 'kit\sampler.ps1') -ArgumentList $memTmp, $runs, $shotTmp, 120, 180, ($seconds + 300)
}
$rgArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $here 'kit\run-game.ps1'),
    '-BinDir', $bin, '-Toml', $toml, '-RunsRoot', $runs, '-Tag', $arm, '-Seconds', "$seconds", '-NoAnalyse')
if ($mode -eq 'dryrun') { $rgArgs += '-DryRun' }
$ErrorActionPreference = 'Continue'
$out = @(& powershell.exe @rgArgs 2>&1 | ForEach-Object { "$_" })
$rc = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$out | ForEach-Object { Write-Host $_ }
$runLine = $out | Where-Object { $_ -match '^run\s+(.+)$' } | Select-Object -First 1
$run = if ($runLine) { ($runLine -replace '^run\s+', '').Trim() } else { $null }
if ($job) { $null = Wait-Job $job -Timeout 60; Stop-Job $job -ErrorAction SilentlyContinue; Receive-Job $job -ErrorAction SilentlyContinue | Out-Null; Remove-Job $job -Force -ErrorAction SilentlyContinue }
if (-not $run -or -not (Test-Path -LiteralPath $run)) { Write-Host "no run dir (run-game exit $rc)"; if ($rc -eq 0) { $rc = 2 }; exit $rc }
Set-Content -LiteralPath (Join-Path $run 'run-vk.log') -Value $out -Encoding utf8

$S = New-Object System.Collections.Generic.List[string]
$S.Add("M17 PC Vulkan proxy - arm $arm - mode $mode - $(Get-Date -Format o)")
$S.Add("run dir   $run")
$S.Add("run-game  exit $rc")
$S.Add("bin       $bin  exe sha256 $((Get-FileHash -LiteralPath (Join-Path $bin 'legodimensions.exe')).Hash)")
$S.Add("toml      $toml  sha256 $((Get-FileHash -LiteralPath $toml).Hash)")
$rt = Get-Content -LiteralPath (Join-Path $run 'legodimensions.toml')
foreach ($key in 'gpu_plugin', 'gpu_backend', 'vulkan_sparse_shared_memory', 'framerate_limit', 'frame_rate', 'texture_cache_memory_limit_hard', 'present_effect') {
    $l = $rt | Where-Object { $_ -match "^\s*$key\s*=" } | Select-Object -First 1
    $S.Add(("  {0,-34} {1}" -f $key, $(if ($l) { ($l -split '=', 2)[1].Trim() } else { '(unset)' })))
}

if ($mode -eq 'run') {
    foreach ($n in 'summary.txt', 'summary.json') {
        $f = Join-Path $run $n
        if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination (Join-Path $run "runstats-$n") -Force }
    }
    if (Test-Path -LiteralPath $memTmp) { Move-Item -LiteralPath $memTmp -Destination (Join-Path $run 'mem.csv') -Force }
    if (Test-Path -LiteralPath $shotTmp) { Move-Item -LiteralPath $shotTmp -Destination (Join-Path $run 'shots') -Force }
    function Med($v) { $s = @($v | Sort-Object); if (-not $s.Count) { return $null }; $s[[int][math]::Floor(($s.Count - 1) / 2)] }
    function Pk($v) { $s = @($v); if (-not $s.Count) { return $null }; ($s | Measure-Object -Maximum).Maximum }
    $memCsv = Join-Path $run 'mem.csv'
    if (Test-Path -LiteralPath $memCsv) {
        $rows = @(Import-Csv -LiteralPath $memCsv | Where-Object { $_.private_mb })
        $S.Add("memory    mem.csv, $($rows.Count) samples at 1 s (MB = MiB)")
        $S.Add(('  {0,-20} {1,10} {2,10}' -f 'counter', 'peak', 'median'))
        foreach ($c in 'private_mb', 'ws_mb', 'gpu_dedicated_mb', 'gpu_shared_mb') {
            $v = @($rows | Where-Object { $_.$c -ne '' } | ForEach-Object { [double]$_.$c })
            $S.Add(('  {0,-20} {1,10} {2,10}' -f $c, (Pk $v), (Med $v)))
        }
        $tot = @($rows | Where-Object { $_.gpu_dedicated_mb -ne '' } | ForEach-Object { [double]$_.private_mb + [double]$_.gpu_dedicated_mb + [double]$_.gpu_shared_mb })
        $S.Add(('  {0,-20} {1,10} {2,10}' -f 'private+gpu_ded+shr', (Pk $tot), (Med $tot)))
    } else { $S.Add('memory    NO mem.csv (sampler did not find the game?)') }
    $sj = Join-Path $run 'runstats-summary.json'
    if (Test-Path -LiteralPath $sj) {
        $txt = Get-Content -LiteralPath $sj -Raw
        $fm = [regex]::Matches($txt, '"fps_median":\s*([0-9.]+)') | ForEach-Object { $_.Groups[1].Value }
        $fa = [regex]::Matches($txt, '"fps_mean":\s*([0-9.]+)') | ForEach-Object { $_.Groups[1].Value }
        $S.Add("fps       median $(@($fm) -join ' / ')   mean $(@($fa) -join ' / ')   (runstats-summary.json; frames then perf series)")
    } else { $S.Add('fps       no runstats-summary.json') }
    $rj = Join-Path $run 'run.json'
    if (Test-Path -LiteralPath $rj) {
        $j = Get-Content -LiteralPath $rj -Raw | ConvertFrom-Json
        $S.Add("process   elapsed $($j.elapsed_s) s; exited_early $($j.exited_early); exit $($j.exit_code_hex); close $($j.close_method) ($($j.close_seconds) s); wer $($j.wer_seen); crash events $(@($j.crash_events).Count); dumps $(@($j.dumps).Count); peak ws $($j.process.peak_ws_mb) MB, private $($j.process.peak_private_mb) MB, threads $($j.process.peak_threads)")
    }
    $gl = Join-Path $run 'game.log'
    if (Test-Path -LiteralPath $gl) {
        $hits = @(Select-String -LiteralPath $gl -Pattern '(?i)\berror\b|fatal|assert|device lost|VK_ERROR|out of memory' | ForEach-Object { $_.Line.Trim() })
        $S.Add("game.log  $((Get-Item -LiteralPath $gl).Length) bytes; $($hits.Count) error/fatal/assert lines; first 15:")
        $hits | Select-Object -First 15 | ForEach-Object { $S.Add('  ' + $(if ($_.Length -gt 220) { $_.Substring(0, 220) } else { $_ })) }
        $vk = @(Select-String -LiteralPath $gl -Pattern '(?i)vulkan' | Select-Object -First 6 | ForEach-Object { $_.Line.Trim() })
        $S.Add('vulkan lines (first 6):'); $vk | ForEach-Object { $S.Add('  ' + $(if ($_.Length -gt 220) { $_.Substring(0, 220) } else { $_ })) }
    } else { $S.Add('game.log  missing') }
    $shots = @(Get-ChildItem -LiteralPath (Join-Path $run 'shots') -Filter *.png -ErrorAction SilentlyContinue)
    $S.Add("shots     $($shots.Count) png in shots\")
} else {
    $S.Add('DRY RUN: staged only, game not launched.')
}
[IO.File]::WriteAllLines((Join-Path $run 'summary.txt'), $S)
$S | ForEach-Object { Write-Host $_ }
exit $rc
