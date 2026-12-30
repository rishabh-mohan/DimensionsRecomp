# M17 phase 2: external memory sampler for RUN-VK. 1 s cadence until the game exits.
# Waits for a legodimensions process whose exe lives under -RunsRoot, then logs
# Private Bytes / Working Set (Get-Process) and GPU Process Memory Dedicated/Shared Usage
# (perf counters, summed over the pid's adapter instances) into -Out. Screenshots of the
# game window every -ShotEverySec into -ShotDir (skipped if the window has no size).
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [Parameter(Mandatory = $true)][string]$RunsRoot,
    [string]$ShotDir = '',
    [int]$ShotEverySec = 120,
    [int]$WaitStartSec = 120,
    [int]$MaxSec = 1200
)
$ErrorActionPreference = 'Continue'
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Drawing; using System.Drawing.Imaging;
public static class M17Shot {
    [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
    public static string Grab(IntPtr h, string path) {
        R r; if (h == IntPtr.Zero || !GetWindowRect(h, out r)) return "no window";
        int w = r.Rt - r.L, ht = r.B - r.T; if (w < 64 || ht < 64) return "window too small";
        using (var bmp = new Bitmap(w, ht)) { using (var g = Graphics.FromImage(bmp)) g.CopyFromScreen(r.L, r.T, 0, 0, new Size(w, ht)); bmp.Save(path, ImageFormat.Png); }
        return "ok";
    }
}
'@
$root = (Resolve-Path -LiteralPath $RunsRoot).Path
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = $null
while (-not $p -and $sw.Elapsed.TotalSeconds -lt $WaitStartSec) {
    $p = Get-Process -Name legodimensions -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -like "$root\*" } catch { $false } } | Select-Object -First 1
    if (-not $p) { Start-Sleep -Milliseconds 250 }
}
$w = New-Object IO.StreamWriter($Out, $false)
$w.AutoFlush = $true
$w.WriteLine('t_s,pid,private_mb,ws_mb,gpu_dedicated_mb,gpu_shared_mb,gpu_instances,note')
if (-not $p) { $w.WriteLine("0,,,,,,,no game process under $root within $WaitStartSec s"); $w.Close(); exit 1 }
$gamePid = $p.Id
$paths = @("\GPU Process Memory(pid_${gamePid}_*)\Dedicated Usage", "\GPU Process Memory(pid_${gamePid}_*)\Shared Usage")
$t0 = $sw.Elapsed.TotalSeconds; $nextShot = $ShotEverySec; $shotN = 0
while ($sw.Elapsed.TotalSeconds - $t0 -lt $MaxSec) {
    $t = $sw.Elapsed.TotalSeconds - $t0
    try { $p.Refresh(); if ($p.HasExited) { break } } catch { break }
    $note = ''
    $ded = $null; $sh = $null; $n = 0
    try {
        $cs = (Get-Counter -Counter $paths -ErrorAction Stop).CounterSamples
        $ded = ($cs | Where-Object { $_.Path -like '*dedicated usage' } | Measure-Object CookedValue -Sum).Sum / 1MB
        $sh = ($cs | Where-Object { $_.Path -like '*shared usage' } | Measure-Object CookedValue -Sum).Sum / 1MB
        $n = @($cs | Where-Object { $_.Path -like '*dedicated usage' }).Count
    } catch { $note = 'gpu counters unavailable' }
    if ($ShotDir -and $t -ge $nextShot) {
        $nextShot += $ShotEverySec; $shotN++
        try { $r = [M17Shot]::Grab($p.MainWindowHandle, (Join-Path $ShotDir ('shot-{0:D2}-{1:F0}s.png' -f $shotN, $t))); $note = ($note + " shot $shotN $r").Trim() } catch { $note = ($note + ' shot failed').Trim() }
    }
    $w.WriteLine(('{0:F1},{1},{2:F1},{3:F1},{4},{5},{6},{7}' -f $t, $gamePid, ($p.PrivateMemorySize64 / 1MB), ($p.WorkingSet64 / 1MB),
        $(if ($null -ne $ded) { '{0:F1}' -f $ded }), $(if ($null -ne $sh) { '{0:F1}' -f $sh }), $n, $note))
    $ms = 1000 - (($sw.ElapsedMilliseconds - [long]($t0 * 1000)) % 1000)
    Start-Sleep -Milliseconds ([math]::Max(50, $ms))
}
$w.Close()
exit 0
