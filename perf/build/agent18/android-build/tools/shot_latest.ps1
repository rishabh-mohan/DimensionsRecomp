# M18: pull the newest patch 27 headless shot to out\shots-live\<name> and print its path (viewing during a run).
$AB = Split-Path -Parent $PSScriptRoot
$Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$name = (& $Adb -s 7c2c1cc8 shell 'ls -t /data/local/tmp/lego/logs/shots | head -1').Trim()
if (-not $name) { Write-Host 'no shots'; exit 1 }
$dst = Join-Path $AB 'out\shots-live'
New-Item -ItemType Directory -Force -Path $dst | Out-Null
& $Adb -s 7c2c1cc8 pull "/data/local/tmp/lego/logs/shots/$name" (Join-Path $dst $name) 2>&1 | Out-Null
Join-Path $dst $name
