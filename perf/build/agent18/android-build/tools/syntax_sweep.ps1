# Parallel -fsyntax-only sweep over compile_commands.json entries (no ninja, no objects).
# Usage: syntax_sweep.ps1 -Include '<regex on file>' [-Exclude '<regex>'] [-Jobs 4] -Tag name
param([string]$Include, [string]$Exclude = '/generated/', [int]$Jobs = 4, [string]$Tag = 'sweep')
$B = '<workspace>\build\agent18\android-build\out\a64'
$LogDir = "$B\..\syntax\$Tag"
New-Item -ItemType Directory -Force $LogDir | Out-Null
$cc = Get-Content "$B\compile_commands.json" -Raw | ConvertFrom-Json
$todo = @($cc | Where-Object { $f = $_.file -replace '\\', '/'; ($f -match $Include) -and -not ($Exclude -and $f -match $Exclude) -and ($f -match '\.(c|cc|cpp|cxx)$') })
"$($todo.Count) TUs, jobs=$Jobs, logs=$LogDir"
$t0 = Get-Date
$running = @(); $results = @(); $idx = 0
function Start-One($e, $n) {
  $toks = @([regex]::Matches($e.command, '"[^"]*"|\S+') | ForEach-Object { $_.Value })
  $a = New-Object System.Collections.Generic.List[string]
  for ($i = 1; $i -lt $toks.Count; $i++) {
    $t = $toks[$i]
    if ($t -eq '-o' -or $t -eq '-MF' -or $t -eq '-MT') { $i++; continue }
    if ($t -eq '-MD' -or $t -eq '-c') { continue }
    if ($t -eq '-Xclang' -and $toks[$i + 1] -eq '-include-pch') { $i += 3; continue }
    if ($t -eq '-Xclang' -and $toks[$i + 1] -eq '-include') { $a.Add('-include'); $a.Add($toks[$i + 3]); $i += 3; continue }
    $a.Add($t)
  }
  $a.Insert(0, '-fsyntax-only')
  $log = Join-Path $LogDir ("{0:d4}_{1}.log" -f $n, (Split-Path $e.file -Leaf))
  $p = Start-Process -FilePath ($toks[0].Trim('"')) -ArgumentList ($a -join ' ') -WorkingDirectory $e.directory `
       -RedirectStandardError $log -RedirectStandardOutput "$log.out" -NoNewWindow -PassThru
  $null = $p.Handle  # cache the handle so ExitCode is available after exit
  [pscustomobject]@{ P = $p; File = $e.file; Log = $log }
}
while ($idx -lt $todo.Count -or $running.Count -gt 0) {
  while ($running.Count -lt $Jobs -and $idx -lt $todo.Count) { $running += Start-One $todo[$idx] $idx; $idx++ }
  Start-Sleep -Milliseconds 300
  $still = @()
  foreach ($r in $running) {
    if ($r.P.HasExited) {
      $r.P.WaitForExit()
      $errs = @(Select-String -Path $r.Log -Pattern ' error: |fatal error:' -ErrorAction SilentlyContinue)
      $results += [pscustomobject]@{ File = $r.File; Rc = $r.P.ExitCode; Errors = $errs.Count; First = ($errs | Select-Object -First 3 | ForEach-Object { $_.Line }) -join "`n" }
    } else { $still += $r }
  }
  $running = $still
}
$bad = @($results | Where-Object { $_.Rc -ne 0 -or $_.Errors -gt 0 })
"done in {0:n1} min: {1} ok, {2} failing" -f ((Get-Date) - $t0).TotalMinutes, ($results.Count - $bad.Count), $bad.Count
foreach ($b in $bad) { "FAIL rc=$($b.Rc) errors=$($b.Errors) $($b.File)"; $b.First -split "`n" | ForEach-Object { '   ' + $_ } }
$results | Export-Csv -NoTypeInformation "$LogDir\results.csv"
