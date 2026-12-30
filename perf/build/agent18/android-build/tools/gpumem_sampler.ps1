# M18: per-process KGSL/GPU memory of the phone game every N s (dumpsys gpu --gpumem, read-only).
#   gpumem_sampler.ps1 -Tag r1opt -Seconds 2100 [-Every 15]  -> out\logs\<Tag>-gpumem.txt  (time, pid, bytes, MiB, global)
param([Parameter(Mandatory = $true)][string]$Tag, [int]$Seconds = 2100, [int]$Every = 15)
$AB = Split-Path -Parent $PSScriptRoot
$Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$out = Join-Path $AB "out\logs\$Tag-gpumem.txt"
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
    $r = & $Adb -s 7c2c1cc8 shell /data/local/tmp/lego/bin/gpumem.sh
    $gamePid = (($r | Select-String 'pid=(\d*)').Matches[0].Groups[1].Value)
    $proc = ($r | Select-String 'Proc \d+ total: (\d+)' | Select-Object -First 1)
    $glob = ($r | Select-String 'Global total: (\d+)' | Select-Object -First 1)
    if ($proc) {
        $b = [int64]$proc.Matches[0].Groups[1].Value
        $g = if ($glob) { [int64]$glob.Matches[0].Groups[1].Value } else { 0 }
        Add-Content $out ("{0} +{1}s pid={2} gpumem={3} ({4:n1} MiB) global={5:n1} MiB" -f (Get-Date -Format HH:mm:ss), [int]$sw.Elapsed.TotalSeconds, $gamePid, $b, ($b / 1MB), ($g / 1MB))
    }
    Start-Sleep -Seconds $Every
}
