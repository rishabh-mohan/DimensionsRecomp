@echo off
rem RUN-AB6.cmd - AB6 timed A/B window (M8, 2026-11-26): build\agent8\s5\ab6-run-matrix.ps1 on matrix-ab6.json
rem (n6 = native6pack-bin vs nat = native4bp-bin, perf-bilinear, attract-long pad route, 3D-only score; one unscored
rem cold/warm-up run per bin, then 3 rotating rounds at cap60, then n6U + natU uncapped = 10 runs; every non-cold run
rem seeds the PSO cache from the latest completed run of its own bin; about 59 min estimated). No prompts, self-closing.
rem Refuses (exit 3) when PINS-AB6.txt or any file it lists is not the rated sha256, or on a precheck in window-ab6.ps1
rem (bin pins, toml == perf-bilinear, game running, hidden desktop, day launcher busy, WINDOW-HOLD.txt).
rem   RUN-AB6.cmd           real run (interactive desktop)
rem   RUN-AB6.cmd dryrun    no game: prechecks reported + -PlanOnly; exit 0 = pass
setlocal
set "KIT=%~dp0"
set "PINS_SHA=193E290BB03E8A128BEC21999BCA624A9094ACC6EED324616F75BA5E0171FACB"
set "DRY="
for %%A in (%*) do if /i "%%~A"=="dryrun" set "DRY=1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$k=$env:KIT; $p=Join-Path $k 'PINS-AB6.txt'; if (-not (Test-Path -LiteralPath $p)) { Write-Host '[ab6] PINS-AB6.txt missing'; exit 3 }; if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $env:PINS_SHA) { Write-Host '[ab6] PINS-AB6.txt is not the rated sha256'; exit 3 }; $n=0; $bad=0; foreach ($l in @(Get-Content -LiteralPath $p)) { if ($l -match '^([0-9A-Fa-f]{64})\s+(\S.*)$') { $n++; $r=$Matches[2].Trim(); $w=$Matches[1].ToUpperInvariant(); $f=Join-Path $k $r; if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { Write-Host ('[ab6] PIN FAIL missing ' + $r); $bad++ } elseif ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $w) { Write-Host ('[ab6] PIN FAIL changed ' + $r); $bad++ } } }; if ($n -lt 19) { Write-Host ('[ab6] PINS-AB6.txt lists ' + $n + ' files, expected 19'); exit 3 }; if ($bad) { exit 3 }; Write-Host ('[ab6] rated files ok: ' + $n + ' pins match')"
if errorlevel 1 goto refused
powershell -NoProfile -ExecutionPolicy Bypass -File "%KIT%window-ab6.ps1" %*
set "RC=%ERRORLEVEL%"
goto done
:refused
echo [ab6] refused: rated files do not match PINS-AB6.txt (nothing started)
set "RC=3"
:done
echo [ab6] exit %RC%
if not defined DRY timeout /t 15 >nul 2>&1
exit /b %RC%
