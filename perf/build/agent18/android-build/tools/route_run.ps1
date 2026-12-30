# M18: headless Android gameplay run = build_and_run.ps1 boot stage + route_runner.py (scripted pad via adb forward)
# + M17's prompt_sidecar.py (Toy Pad tags via adb forward), the same route and sidecar arguments as RUN-VK3d.ps1.
#   route_run.ps1 -Tag r1opt -Seconds 2100 [-Toml cp8\android-profile.toml] [-RunArgs "..."]
# Run dir: out\runs\<stamp>-<Tag> (game.log mirror, input.csv, toypad-events.csv, sidecar output).
# Memory comes from the boot stage (out\logs\<Tag>-monitor.txt every 5 s, <Tag>-meminfo.txt every 30 s).
param(
    [Parameter(Mandatory = $true)][string]$Tag,
    [int]$Seconds = 2100,
    [string]$Toml = '',
    [string]$RunArgs = '--gpu_plugin=xenos --gpu_backend=vulkan',
    [int]$VpadPort = 19192,
    [int]$ToypadPort = 19191,
    [int]$HoldMs = 200,          # slow phone: minimum press duration (route_runner --hold-ms)
    [double]$TimeScale = 1.0,    # slow phone: sleep/gap/wait_log timeout multiplier (route_runner --time-scale)
    [string]$Route = '',         # default: M17's kit3\route-v3.txt
    [int]$ShotS = 0              # >0: patch 27 swap-source PNG every N s to lego/logs/shots, pulled to <run>\shots
)
$ErrorActionPreference = 'Stop'
$AB = Split-Path -Parent $PSScriptRoot
$Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$Serial = '7c2c1cc8'
$Kit = Join-Path $AB '..\..\agent17\vk-run\kit3' | Resolve-Path | % Path   # read-only: route, sidecar, tags
if (-not $Route) { $Route = Join-Path $Kit 'route-v3.txt' } else { $Route = (Resolve-Path $Route).Path }
$Psc = Join-Path $Kit 'gameplay\prompt_sidecar.py'
$Tags = Join-Path $Kit 'tags'
$Runs = Join-Path $AB 'out\runs'
New-Item -ItemType Directory -Force -Path $Runs | Out-Null
foreach ($p in $VpadPort, $ToypadPort) {
    if (Get-NetTCPConnection -LocalPort $p -ErrorAction SilentlyContinue) { throw "PC port $p is in use" }
}
$py = "$(& python -B -c 'import sys; print(sys.executable)' 2>$null | Select-Object -Last 1)".Trim()

$t0 = Get-Date
$run = Join-Path $Runs ("{0}-{1}" -f $t0.ToString('yyyyMMdd-HHmmss'), $Tag)
New-Item -ItemType Directory -Force -Path $run | Out-Null
& $Adb -s $Serial forward "tcp:$VpadPort" tcp:9192 | Out-Null
& $Adb -s $Serial forward "tcp:$ToypadPort" tcp:9191 | Out-Null
& $Adb -s $Serial forward --list | Set-Content (Join-Path $run 'adb-forward.txt')
if ($ShotS -gt 0) {
    & $Adb -s $Serial shell 'rm -rf /data/local/tmp/lego/logs/shots; mkdir -p /data/local/tmp/lego/logs/shots' | Out-Null
    $RunArgs = "$RunArgs --headless_shot_interval_s=$ShotS"
}

# 1. game + memory monitor (boot stage); it deletes old phone logs for this tag before launching
$bootArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AB 'tools\build_and_run.ps1'),
    '-From', 'boot', '-To', 'boot', '-BootSeconds', "$Seconds", '-Tag', $Tag, '-RunArgs', "`"$RunArgs`"")
if ($Toml) { $bootArgs += @('-Toml', "`"$((Resolve-Path $Toml).Path)`"") }
$boot = Start-Process -FilePath powershell.exe -ArgumentList $bootArgs -NoNewWindow -PassThru `
    -RedirectStandardOutput (Join-Path $run 'boot.out.txt') -RedirectStandardError (Join-Path $run 'boot.err.txt')
Start-Sleep -Seconds 6   # let the boot stage clear the old phone log first

# 2. route runner (log mirror + pad)
$rr = Start-Process -FilePath $py -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $run 'route.out.txt') `
    -RedirectStandardError (Join-Path $run 'route.err.txt') -ArgumentList @('-B', "`"$(Join-Path $AB 'tools\route_runner.py')`"",
    '--run-dir', "`"$run`"", '--route', "`"$Route`"", '--adb', "`"$Adb`"", '--serial', $Serial,
    '--phone-log', "/data/local/tmp/lego/logs/$Tag.log", '--vpad-port', "$VpadPort", '--seconds', "$($Seconds + 20)",
    '--hold-ms', "$HoldMs", '--time-scale', "$TimeScale")
$gm = Start-Process -FilePath powershell.exe -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $run 'gpumem.out.txt') `
    -RedirectStandardError (Join-Path $run 'gpumem.err.txt') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
    "`"$(Join-Path $AB 'tools\gpumem_sampler.ps1')`"", '-Tag', $Tag, '-Seconds', "$Seconds", '-Every', '15')

# 3. M17's prompt sidecar, RUN-VK3d.ps1 arguments, pointed at the forwarded Toy Pad port
$onSpecs = @('pad (?P<pad>[123]) mode 3 lit (00 00 16|00 00 05)=>batman@*', 'pad (?P<pad>[123]) mode 3 lit (F4 69 16|3D 1A 05)=>gandalf@*',
    'pad (?P<pad>[123]) mode 3 lit (F4 00 16|3D 00 05)=>wyldstyle@*')
$sArgs = @('-B', "`"$Psc`"", '--runs-root', "`"$Runs`"", '--tag', $Tag, '--not-before', $t0.ToString('o'), '--tags-dir', "`"$Tags`"",
    '--find-timeout', '60', '--timeout', "$($Seconds + 60)", '--delay', '2', '--boot', 'starter', '--port', "$ToypadPort")
foreach ($o in $onSpecs) { $sArgs += @('--on', "`"$o`"") }
$sArgs += @('--zone', '--zone-delay', '45')
$sc = Start-Process -FilePath $py -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $run 'sidecar.out.txt') `
    -RedirectStandardError (Join-Path $run 'sidecar.err.txt') -ArgumentList $sArgs
Write-Host "[$(Get-Date -Format HH:mm:ss)] $Tag run dir $run; boot pid $($boot.Id), route pid $($rr.Id), sidecar pid $($sc.Id)"

$boot.WaitForExit()
Start-Sleep -Seconds 5
foreach ($p in $rr, $sc, $gm) { if (-not $p.HasExited) { try { $p.Kill() } catch { } } }
Get-CimInstance Win32_Process -Filter "Name='adb.exe'" | Where-Object { $_.CommandLine -match "logs/$Tag\.log" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }   # route_runner's tail -F child
& $Adb -s $Serial forward --remove "tcp:$VpadPort" | Out-Null
& $Adb -s $Serial forward --remove "tcp:$ToypadPort" | Out-Null
if ($ShotS -gt 0) { & $Adb -s $Serial pull /data/local/tmp/lego/logs/shots (Join-Path $run 'shots') 2>&1 | Select-Object -Last 1 }
$marks = @(Import-Csv (Join-Path $run 'input.csv') | Where-Object { $_.cmd -eq 'mark' } | ForEach-Object { "$($_.args)@$([int][double]$_.t_s)s($($_.wall))" })
Write-Host "[$(Get-Date -Format HH:mm:ss)] $Tag done; marks: $($marks -join ' ')"
Get-Content (Join-Path $run 'boot.out.txt') -Tail 3
