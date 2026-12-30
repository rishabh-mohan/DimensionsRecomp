<#
  prewarm1.ps1 - M2, build\agent2\prewarm1: launcher for prewarm1.py (plan | build); the native6pack.ps1 pattern.
  Sets Idle priority + affinity 0x3 on this PowerShell first (every child inherits both), dot-sources
  env\devshell.ps1 -Jobs 1 -Quiet (clang++ + MSVC env for the recompiles and the link), then runs
  python -B prewarm1.py with the same arguments. Exit code = prewarm1.py's.

  powershell -NoProfile -ExecutionPolicy Bypass -File build\agent2\prewarm1\prewarm1.ps1 plan
  powershell -NoProfile -ExecutionPolicy Bypass -File build\agent2\prewarm1\prewarm1.ps1 build
#>
$ErrorActionPreference = 'Stop'
$me = [System.Diagnostics.Process]::GetCurrentProcess()
$me.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Idle
$me.ProcessorAffinity = [IntPtr]3
$W = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $W 'env\devshell.ps1') -Jobs 1 -Quiet
$env:PYTHONDONTWRITEBYTECODE = '1'
$py = (Get-Command python -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
& $py -B (Join-Path $PSScriptRoot 'prewarm1.py') @args
exit $LASTEXITCODE
