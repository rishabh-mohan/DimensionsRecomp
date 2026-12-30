# E17.4: stage the OPT Vulkan proxy build (vk-build-opt + sdk-src-opt out tree) into vk-bin-opt with MANIFEST/BUILT.
# Copy of stage-vkbin.ps1 adapted to the opt dirs; adds checks for the new memory cvars (patches\01-05).
$ErrorActionPreference = 'Stop'
$a = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $a)   # ...\lego-dimensions-recomp
$bld = Join-Path $a 'vk-build-opt'; $sdkOut = Join-Path $a 'sdk-src-opt\out\win-amd64'; $bin = Join-Path $a 'vk-bin-opt'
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
$m.Add("# build/agent17/vk-bin-opt - E17.4 OPT PC Vulkan proxy (memory cuts, patches\01-05). NATIVE_GPU=OFF, REXGLUE_USE_VULKAN=ON (+D3D12), Release, clang 23.1.6.")
$m.Add("# staged $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); build dir build\agent17\vk-build-opt; SDK = build\agent17\sdk-src-opt (sdk-src + patches\01-05).")
$m.Add("# name`tsize`tmtime`tsha256`tsource")
foreach ($k in $want.Keys) {
    $src = $want[$k]; if (-not $src -or -not (Test-Path -LiteralPath $src)) { $m.Add("# not staged: $k"); continue }
    Copy-Item -LiteralPath $src -Destination (Join-Path $bin $k)
    $fi = Get-Item -LiteralPath $src
    $m.Add("$k`t$($fi.Length)`t$($fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))`t$((Get-FileHash -LiteralPath $src).Hash)`t$($src.Substring($root.Length + 1))")
}
$m.Add('# checks:')
# The Vulkan instance/swapchain provider, VMA and the upload pool live in rexruntime (ui), the xenos Vulkan backend in rexgpu-xenos.
$checks = [ordered]@{ 'rexgpu-xenos.dll' = @('VulkanCommandProcessor', 'VulkanSharedMemory', 'vkCreateGraphicsPipelines', 'vulkan_sparse_shared_memory', 'vulkan_readback_resolve',
        'vulkan_readback_buffer_align_kb', 'vulkan_readback_eviction_frames', 'vulkan_log_memory_stats_interval', '[memstats]', 'memory_budget')
    'rexruntime.dll' = @('vulkan-1.dll', 'vkCreateInstance', 'VK_KHR_swapchain',
        'vulkan_log_memory_stats', 'vulkan_vma_large_heap_block_size_mb', 'upload_buffer_pool_trim_age', 'shared_memory_upload_pool') }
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
Copy-Item -LiteralPath (Join-Path $bld 'vk-build-opt.log') -Destination (Join-Path $bin 'vk-build-opt.log')
Copy-Item -LiteralPath (Join-Path $a 'patches') -Destination (Join-Path $bin 'patches') -Recurse
[IO.File]::WriteAllLines((Join-Path $bin 'BUILT.txt'), @("BUILT $(Get-Date -Format o) by E17.4 (M17); exe sha256 $((Get-FileHash -LiteralPath (Join-Path $bin 'legodimensions.exe')).Hash)", "script build\agent17\vk-build-opt.cmd; log vk-bin-opt\vk-build-opt.log; manifest vk-bin-opt\MANIFEST.txt; patches vk-bin-opt\patches"))
$m | ForEach-Object { Write-Host $_ }
if ($m -match 'FAIL') { exit 1 }
exit 0
