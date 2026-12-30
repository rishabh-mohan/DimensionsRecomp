# One-shot Android arm64 build + phone bring-up for the isolated copy (M18).
# Stages run in order from -From to -To:  probe (CP3)  sdk (CP4)  link (CP5)  push+smoke (CP6)  boot (CP7)
# Writes only under build\agent18\android-build\ (out\a64, out\logs) and /data/local/tmp/lego/ on the phone.
# Usage (PowerShell):
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_and_run.ps1                # everything
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_and_run.ps1 -From link -To link
param(
  [ValidateSet('probe', 'sdk', 'link', 'smoke', 'boot')][string]$From = 'probe',
  [ValidateSet('probe', 'sdk', 'link', 'smoke', 'boot')][string]$To = 'boot',
  [int]$Jobs = 0,                 # 0 = auto: 4 if another clang/ninja/cl is running, else 8
  [int]$BootSeconds = 600,        # CP7 wall-clock limit
  [int]$MinMemAvailMB = 300,      # CP7: SIGTERM the game if phone MemAvailable drops below this
  [string]$Serial = '7c2c1cc8',
  [string]$Tag = 'cp7',            # boot log/report name
  [string]$RunArgs = '',          # extra game flags for the boot stage
  [string]$Toml = ''              # PC path pushed as bin/legodimensions.toml for the boot stage
)
$ErrorActionPreference = 'Continue'   # native stderr (ninja/adb) must not become terminating errors
$AB = '<workspace>\build\agent18\android-build'
$Out = "$AB\out\a64"
$Logs = "$AB\out\logs"; New-Item -ItemType Directory -Force $Logs | Out-Null
$Ninja = 'C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe'
$Ndk = "$env:LOCALAPPDATA\Android\Sdk\ndk\27.1.12297006\toolchains\llvm\prebuilt\windows-x86_64"
$Readelf = "$Ndk\bin\llvm-readelf.exe"
$LibCxx = "$Ndk\sysroot\usr\lib\aarch64-linux-android\libc++_shared.so"
$SdkOut = "$AB\src\DimensionsRecomp\rexglue-sdk\out\linux-arm64"
$Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$PhoneRoot = '/data/local/tmp/lego'
$Stages = 'probe', 'sdk', 'link', 'smoke', 'boot'
$run = $Stages[$Stages.IndexOf($From)..$Stages.IndexOf($To)]

function Stamp { (Get-Date).ToString('HH:mm:ss') }
function Pick-Jobs {
  if ($Jobs -gt 0) { return $Jobs }
  $others = @(Get-Process clang*, ninja, cl -ErrorAction SilentlyContinue)
  if ($others.Count -gt 0) { Write-Host "[$(Stamp)] $($others.Count) other compiler/ninja processes running -> -j4"; return 4 }
  return 8
}
function Run-Ninja([string]$tag, [string[]]$targets) {
  $j = Pick-Jobs
  $log = "$Logs\$tag.log"
  Write-Host "[$(Stamp)] $tag : ninja -C out\a64 -j$j $($targets -join ' ')  (log $log)"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  & $Ninja -C $Out "-j$j" @targets 2>&1 | Tee-Object -FilePath $log | Select-String -Pattern 'error:|FAILED:|^\[\d+/\d+\]' |
    ForEach-Object { if ($_.Line -match 'error:|FAILED:') { Write-Host $_.Line } elseif ($_.Line -match '^\[(\d+)/(\d+)\]' -and ([int]$matches[1] % 50 -eq 0)) { Write-Host "  $($_.Line.Substring(0, [Math]::Min(120, $_.Line.Length)))" } }
  $rc = $LASTEXITCODE
  Write-Host ("[{0}] {1} rc={2} in {3:n1} min" -f (Stamp), $tag, $rc, $sw.Elapsed.TotalMinutes)
  if ($rc -ne 0) { throw "$tag failed (rc=$rc); see $log" }
}
function Adb([string]$cmd) { & $Adb -s $Serial shell $cmd }

if ($run -contains 'probe') {
  # CP3: precompiled header, three generated TUs (fenced 106 among them), the patched
  # posix core files and the headless entry point. ~5-10 min.
  Run-Ninja 'cp3-probe' @(
    'CMakeFiles/legodimensions_recomp.dir/cmake_pch.hxx.pch',
    'CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.0.cpp.o',
    'CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.106.cpp.o',
    'CMakeFiles/legodimensions_recomp.dir/generated/default/legodimensions_recomp.437.cpp.o',
    'rexglue-sdk/src/core/CMakeFiles/rexcore.dir/fiber_posix.cpp.o',
    'rexglue-sdk/src/core/CMakeFiles/rexcore.dir/memory_posix.cpp.o',
    'rexglue-sdk/src/core/CMakeFiles/rexcore.dir/mapped_memory_posix.cpp.o',
    'rexglue-sdk/src/core/CMakeFiles/rexcore.dir/threading_posix.cpp.o',
    'rexglue-sdk/src/core/CMakeFiles/rexcore.dir/timer_queue.cpp.o',
    'CMakeFiles/legodimensions.dir/28c39c9dacae54a0c532762b54fefebc/build/agent18/android-build/src/DimensionsRecomp/rexglue-sdk/src/ui/headless_main.cpp.o')
}
if ($run -contains 'sdk') {
  # CP4: SDK shared libs (and their static deps: SDL3, FFmpeg, glslang, ...). ~20-40 min at -j4.
  Run-Ninja 'cp4-sdk' @('rexruntime', 'rexgpu-xenos')
}
if ($run -contains 'link') {
  # CP5: the 437 generated TUs + GAME sources + final link. Do NOT build 'all' (it also builds the
  # arm64 rexglue CLI, which is not needed). ~30-55 min at -j8, 1.2-1.8 h at -j4.
  Run-Ninja 'cp5-link' @('legodimensions')
  & $Readelf -d "$Out\legodimensions" | Select-String 'NEEDED|RUNPATH|RPATH' | Tee-Object "$Logs\cp5-needed.txt"
  & $Readelf -h "$Out\legodimensions" | Select-String 'Machine|Type' | Tee-Object -Append "$Logs\cp5-needed.txt"
  Get-Item "$Out\legodimensions", "$SdkOut\librexruntime.so", "$SdkOut\librexgpu-xenos.so" | Select-Object Name, Length | Format-Table | Out-String | Write-Host
}
if ($run -contains 'smoke') {
  # CP6: push binaries; run with a bogus content root and expect a clean error exit (no crash/linker error).
  & $Adb -s $Serial get-state
  Adb "mkdir -p $PhoneRoot/bin $PhoneRoot/user $PhoneRoot/logs"
  foreach ($f in "$Out\legodimensions", "$SdkOut\librexruntime.so", "$SdkOut\librexgpu-xenos.so", $LibCxx, "$AB\tools\phone\run_boot.sh", "$AB\tools\phone\mon.sh") {
    & $Adb -s $Serial push $f "$PhoneRoot/bin/" | Write-Host
  }
  Adb "chmod 755 $PhoneRoot/bin/legodimensions $PhoneRoot/bin/run_boot.sh $PhoneRoot/bin/mon.sh"
  Write-Host "[$(Stamp)] CP6 smoke run (bogus content root, 60 s limit):"
  Adb "cd $PhoneRoot/bin && LD_LIBRARY_PATH=$PhoneRoot/bin timeout 60 ./legodimensions --game_data_root=/nonexistent --headless=true --log_file=$PhoneRoot/logs/cp6.log --log_flush_interval=1 > $PhoneRoot/logs/cp6.stdout 2>&1; echo rc=`$?" |
    Tee-Object "$Logs\cp6.txt"
  Adb "tail -n 40 $PhoneRoot/logs/cp6.stdout; echo ----; tail -n 40 $PhoneRoot/logs/cp6.log" | Tee-Object -Append "$Logs\cp6.txt"
}
if ($run -contains 'boot') {
  # CP7/CP8: headless guest boot from the pushed disc + TU23 content. -RunArgs adds flags (CP8: GPU plugin),
  # -Toml pushes bin/legodimensions.toml (otherwise any old one is removed), -Tag names the logs.
  $PL = "$PhoneRoot/logs/$Tag.log"
  Adb "rm -f $PhoneRoot/logs/$Tag.* $PhoneRoot/bin/legodimensions.toml; true"
  if ($Toml) { & $Adb -s $Serial push $Toml "$PhoneRoot/bin/legodimensions.toml" | Write-Host }
  & $Adb -s $Serial push "$AB\tools\phone\run_boot.sh" "$AB\tools\phone\mon.sh" "$PhoneRoot/bin/" | Write-Host
  Adb "chmod 755 $PhoneRoot/bin/run_boot.sh $PhoneRoot/bin/mon.sh"
  Adb 'head -5 /proc/meminfo' | Tee-Object "$Logs\$Tag-mem-before.txt"
  $t0 = (Adb "date '+%m-%d %H:%M:%S.000'" | Select-Object -Last 1).Trim()
  # adb shell with a background child blocks until the child exits, so the launcher adb runs detached.
  $launch = "cd $PhoneRoot/bin && LOG=$PL setsid nohup sh ./run_boot.sh $RunArgs > $PhoneRoot/logs/$Tag.stdout 2>&1 < /dev/null"
  $launcher = Start-Process -FilePath $Adb -ArgumentList @('-s', $Serial, 'shell', "`"$launch`"") -WindowStyle Hidden -PassThru
  Start-Sleep -Seconds 3
  $gamePid = (Adb 'pidof legodimensions' | Select-Object -Last 1)
  if (-not $gamePid) { Write-Host "[$(Stamp)] $Tag : no legodimensions process after 3 s"; Adb "tail -n 40 $PhoneRoot/logs/$Tag.stdout; tail -n 40 $PL" | Tee-Object "$Logs\$Tag-tail.txt"; throw "$Tag launch failed" }
  $gamePid = $gamePid.Trim().Split(' ')[0]
  Write-Host "[$(Stamp)] $Tag started, pid $gamePid; args '$RunArgs'; toml '$Toml'; limit $BootSeconds s; stop below $MinMemAvailMB MB MemAvailable"
  $sw = [Diagnostics.Stopwatch]::StartNew(); $reason = 'timeout'; $nextMeminfo = 0
  while ($sw.Elapsed.TotalSeconds -lt $BootSeconds) {
    Start-Sleep -Seconds 5
    $m = (Adb "sh $PhoneRoot/bin/mon.sh $gamePid $PL") -join ' '
    Write-Host "[$(Stamp)] $m"; Add-Content "$Logs\$Tag-monitor.txt" "$(Stamp) +$([int]$sw.Elapsed.TotalSeconds)s $m"
    if ($m -match 'EXITED') { $reason = 'exited'; break }
    if ($m -match 'MemAvailableKB=(\d+)' -and [int64]$matches[1] -lt $MinMemAvailMB * 1024) { $reason = 'low-memory'; break }
    if ($sw.Elapsed.TotalSeconds -ge $nextMeminfo) {
      $nextMeminfo += 30
      $mi = Adb "dumpsys meminfo $gamePid" | Select-String -Pattern 'Native Heap|Unknown|Graphics|GL mtrack|EGL mtrack|Other mtrack|TOTAL'
      Add-Content "$Logs\$Tag-meminfo.txt" ("==== $(Stamp) +$([int]$sw.Elapsed.TotalSeconds)s`n" + (($mi | ForEach-Object { $_.Line }) -join "`n"))
    }
  }
  if ($reason -ne 'exited') { Write-Host "[$(Stamp)] stopping pid $gamePid ($reason)"; Adb "kill -TERM $gamePid; sleep 3; kill -KILL $gamePid 2>/dev/null; true" }
  Start-Sleep -Seconds 1
  if ($launcher -and -not $launcher.HasExited) { $launcher.Kill() }
  Adb 'head -5 /proc/meminfo' | Tee-Object "$Logs\$Tag-mem-after.txt"
  Adb "tail -n 80 $PL; echo ---- stdout; tail -n 40 $PhoneRoot/logs/$Tag.stdout" | Tee-Object "$Logs\$Tag-tail.txt"
  & $Adb -s $Serial logcat -d -T "$t0" | Select-String -Pattern 'lowmemorykiller|lmkd|DEBUG|legodimensions|F libc|tombstone|Adreno|vulkan' | Tee-Object "$Logs\$Tag-logcat.txt"
  & $Adb -s $Serial pull $PL "$Logs\$Tag.log" | Out-Null
  Write-Host "[$(Stamp)] $Tag end: $reason after $([int]$sw.Elapsed.TotalSeconds) s; logs in $Logs"
}