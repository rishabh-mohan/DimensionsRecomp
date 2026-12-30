# Static syntax check of patched TUs with the exact NDK clang++ command from compile_commands.json,
# with "-o <obj>" removed and -fsyntax-only added. PCH flags (if any) are replaced by -include of the
# CMake-generated cmake_pch.hxx. No ninja, no objects written.
param([string]$Patterns, [string]$PatternFile)
if ($PatternFile) { $PatList = @(Get-Content $PatternFile | Where-Object { $_.Trim() }) }
else { $PatList = @($Patterns -split ';') }
$B = '<workspace>\build\agent18\android-build\out\a64'
$cc = Get-Content "$B\compile_commands.json" -Raw | ConvertFrom-Json
Set-Location $B
foreach ($p in $PatList) {
  $e = $cc | Where-Object { $_.file -match $p } | Select-Object -First 1
  if (-not $e) { "NOENTRY $p"; continue }
  $toks = [regex]::Matches($e.command, '"[^"]*"|\S+') | ForEach-Object { $_.Value }
  $exe = $toks[0]; $args2 = New-Object System.Collections.Generic.List[string]
  for ($i = 1; $i -lt $toks.Count; $i++) {
    $t = $toks[$i]
    if ($t -eq '-o' -or $t -eq '-MF' -or $t -eq '-MT') { $i++; continue }
    if ($t -eq '-MD') { continue }
    if ($t -eq '-Xclang' -and $toks[$i+1] -eq '-include-pch') { $i += 3; continue }
    if ($t -eq '-Xclang' -and $toks[$i+1] -eq '-include') { $args2.Add('-include'); $args2.Add($toks[$i+3]); $i += 3; continue }
    $args2.Add($t)
  }
  $args2.Insert(0, '-fsyntax-only')
  $t0 = Get-Date
  $out = & $exe @args2 2>&1
  $errs = ($out | Select-String -Pattern ' error: ').Count
  "{0} rc={1} errors={2} {3:n1}s" -f (Split-Path $e.file -Leaf), $LASTEXITCODE, $errs, ((Get-Date) - $t0).TotalSeconds
  $out | Select-String -Pattern ' error: |fatal error' | Select-Object -First 12 | ForEach-Object { '   ' + $_.Line }
}
