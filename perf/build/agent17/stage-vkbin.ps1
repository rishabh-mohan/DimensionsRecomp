# M17 phase 2: stage the Vulkan proxy build (vk-build + sdk-src out tree) into vk-bin with MANIFEST/BUILT.
$ErrorActionPreference = 'Stop'
$a = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $a)   # ...\lego-dimensions-recomp
$bld = Join-Path $a 'vk-build'; $sdkOut = Join-Path $a 'sdk-src\out\win-amd64'; $bin = Join-Path $a 'vk-bin'
$readobj = Join-Path $root 'toolchain\llvm-23.1.6\bin\llvm-readobj.exe'
function Find1([string]$name) {
    foreach ($d in @($bld, $sdkOut, (Join-Path $sdkOut 'Release'))) { $p = Join-Path $d $name; if (Test-Path -LiteralPath $p) { return $p } }
    $f = Get-ChildItem -LiteralPath $bld -Recurse -Filter $name -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($f) { return $f.FullName }; return $null
}
$want = [ordered]@{
    'legodimensions.exe' = (Find1 'legodimensions.exe'); 'legodimensions.map' = (Find1 'legodimensions.map')
    'rexruntime.dll' = (Find1 'rexruntime.dll'); 'rexgpu-xenos.dll' = (Find1 'rexgpu-xenos.dll')
    'achievement_unlocked.wav' = (Find1 'achievement_unlocked.wav')
    'FiraSans-Regular.ttf' = (Join-Path $root 'DimensionsRecomp\rexlego\res\FiraSans-Regular.ttf')
}
foreach ($k in 'legodimensions.exe', 'rexruntime.dll', 'rexgpu-xenos.dll') { if (-not $want[$k]) { Write-Host "MISSING $k"; exit 2 } }
if (Test-Path -LiteralPath $bin) { Remove-Item -LiteralPath $bin -Recurse -Force }
New-Item -ItemType Directory -Force -Path $bin | Out-Null
$m = New-Object System.Collections.Generic.List[string]
$m.Add("# build/agent17/vk-bin - M17 phase 2 PC Vulkan proxy. NATIVE_GPU=OFF, REXGLUE_USE_VULKAN=ON (+D3D12), Release, clang 23.1.6.")
$m.Add("# staged $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); build dir build\agent17\vk-build; SDK = copy build\agent17\sdk-src of DimensionsRecomp\rexglue-sdk.")
$m.Add("# name`tsize`tmtime`tsha256`tsource")
foreach ($k in $want.Keys) {
    $src = $want[$k]; if (-not $src -or -not (Test-Path -LiteralPath $src)) { $m.Add("# not staged: $k"); continue }
    Copy-Item -LiteralPath $src -Destination (Join-Path $bin $k)
    $fi = Get-Item -LiteralPath $src
    $m.Add("$k`t$($fi.Length)`t$($fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))`t$((Get-FileHash -LiteralPath $src).Hash)`t$($src.Substring($root.Length + 1))")
}
$m.Add('# checks:')
# The Vulkan instance/swapchain provider lives in rexruntime (ui), the xenos Vulkan backend in rexgpu-xenos.
$checks = [ordered]@{ 'rexgpu-xenos.dll' = @('VulkanCommandProcessor', 'VulkanSharedMemory', 'vkCreateGraphicsPipelines', 'vulkan_sparse_shared_memory', 'vulkan_readback_resolve')
    'rexruntime.dll' = @('vulkan-1.dll', 'vkCreateInstance', 'VK_KHR_swapchain') }
foreach ($f in $checks.Keys) {
    $s = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $bin $f)))
    foreach ($needle in $checks[$f]) { $m.Add("#   $(if ($s.Contains($needle)) { 'PASS' } else { 'FAIL' }) $f contains '$needle'") }
}
if (Test-Path -LiteralPath $readobj) {
    foreach ($f in 'legodimensions.exe', 'rexruntime.dll', 'rexgpu-xenos.dll') {
        $imp = @(& $readobj --coff-imports (Join-Path $bin $f) 2>$null | Select-String -Pattern '^\s*Name:\s*(\S+\.dll)' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
        $m.Add("#   $f imports: $($imp -join ', ')")
    }
}
[IO.File]::WriteAllLines((Join-Path $bin 'MANIFEST.txt'), $m)
Copy-Item -LiteralPath (Join-Path $a 'vk-build.log') -Destination (Join-Path $bin 'vk-build.log')
[IO.File]::WriteAllLines((Join-Path $bin 'BUILT.txt'), @("BUILT $(Get-Date -Format o) by M17; exe sha256 $((Get-FileHash -LiteralPath (Join-Path $bin 'legodimensions.exe')).Hash)", "script build\agent17\vk-build.cmd; log vk-bin\vk-build.log; manifest vk-bin\MANIFEST.txt"))
$m | ForEach-Object { Write-Host $_ }
if ($m -match 'FAIL') { exit 1 }
exit 0
