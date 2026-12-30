# M17: compare RUN-VK run dirs -> markdown table (stdout). Usage: compare.ps1 <runDirA> [<runDirB> ...]
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Runs)
function Med($v) { $s = @($v | Sort-Object); if (-not $s.Count) { return '' }; [math]::Round($s[[int][math]::Floor(($s.Count - 1) / 2)], 0) }
function P95($v) { $s = @($v | Sort-Object); if (-not $s.Count) { return '' }; [math]::Round($s[[int][math]::Floor(($s.Count - 1) * 0.95)], 0) }
function Pk($v) { $s = @($v); if (-not $s.Count) { return '' }; [math]::Round(($s | Measure-Object -Maximum).Maximum, 0) }
'| run | samples | private peak / p95 / med (MiB) | WS peak / med | GPU ded peak / med | GPU shared peak / med | private+ded+shr peak / med | fps median (runstats) | close / exit | log err lines |'
'|---|---|---|---|---|---|---|---|---|---|'
foreach ($r in $Runs) {
    $rows = @(Import-Csv -LiteralPath (Join-Path $r 'mem.csv') | Where-Object { $_.private_mb })
    $g = { param($c) @($rows | Where-Object { $_.$c -ne '' } | ForEach-Object { [double]$_.$c }) }
    $pv = & $g 'private_mb'; $ws = & $g 'ws_mb'; $gd = & $g 'gpu_dedicated_mb'; $gs = & $g 'gpu_shared_mb'
    $tot = @($rows | Where-Object { $_.gpu_dedicated_mb -ne '' } | ForEach-Object { [double]$_.private_mb + [double]$_.gpu_dedicated_mb + [double]$_.gpu_shared_mb })
    $fps = ''; $sj = Join-Path $r 'runstats-summary.json'
    if (Test-Path -LiteralPath $sj) { $fps = (@([regex]::Matches((Get-Content -LiteralPath $sj -Raw), '"fps_median":\s*([0-9.]+)') | ForEach-Object { $_.Groups[1].Value }) -join ' / ') }
    $j = Get-Content -LiteralPath (Join-Path $r 'run.json') -Raw | ConvertFrom-Json
    $err = 0; $gl = Join-Path $r 'game.log'
    if (Test-Path -LiteralPath $gl) { $err = @(Select-String -LiteralPath $gl -Pattern '(?i)\berror\b|fatal|assert|device lost|VK_ERROR|out of memory').Count }
    "| $(Split-Path -Leaf $r) | $($rows.Count) | $(Pk $pv) / $(P95 $pv) / $(Med $pv) | $(Pk $ws) / $(Med $ws) | $(Pk $gd) / $(Med $gd) | $(Pk $gs) / $(Med $gs) | $(Pk $tot) / $(Med $tot) | $fps | $($j.close_method) / $($j.exit_code_hex) | $err |"
}
