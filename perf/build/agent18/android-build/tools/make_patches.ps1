# Regenerates build\agent18\android-build\patches\*.diff from the isolated copy vs the original
# working tree (read-only on the original; git diff --no-index, so no repo/index is touched).
# Paths in the diffs are rewritten to a/<rel> b/<rel> relative to the DimensionsRecomp root, so
# each patch applies with:  cd DimensionsRecomp; git apply -p1 <patch>   (or patch -p1)
$ErrorActionPreference = 'Continue'
$Root = '<workspace>'
$OrigRel = 'DimensionsRecomp'                                   # original (read only)
$CopyRel = 'build/agent18/android-build/src/DimensionsRecomp'   # copy
$P = "$Root\build\agent18\android-build\patches"
New-Item -ItemType Directory -Force $P | Out-Null
Remove-Item "$P\*.diff" -ErrorAction SilentlyContinue
Push-Location $Root

$map = [ordered]@{
  '01-sdk-ui-cmake-no-x11-on-android'   = @('rexglue-sdk/src/ui/CMakeLists.txt')
  '02-sdk-surface-android'              = @('rexglue-sdk/include/rex/ui/surface_android.h', 'rexglue-sdk/src/ui/window_sdl.cpp')
  '03-sdk-main-android-api-level'       = @('rexglue-sdk/include/rex/main_android.h')
  '04-sdk-memory-posix-memfd'           = @('rexglue-sdk/src/core/memory_posix.cpp')
  '05-sdk-core-cmake-bionic-libs'       = @('rexglue-sdk/src/core/CMakeLists.txt')
  '06-sdk-content-uri-stub'             = @('rexglue-sdk/src/core/mapped_memory_posix.cpp')
  '07-sdk-fiber-aarch64-asm'            = @('rexglue-sdk/include/rex/thread/fiber.h', 'rexglue-sdk/src/core/fiber_posix.cpp')
  '08-game-updates-wcsncasecmp'         = @('rexlego/src/updates.cpp')
  '09-game-native-memops-phys-offset'   = @('rexlego/src/native_memops.cpp')
  '10-game-cmake-android'               = @('rexlego/CMakeLists.txt')
}
# Extra entries can be listed in patches\extra-map.txt as: name<TAB>relpath;relpath
$extra = "$P\extra-map.txt"
if (Test-Path $extra) {
  Get-Content $extra | Where-Object { $_ -match "`t" } | ForEach-Object {
    $n, $files = $_ -split "`t", 2; $map[$n] = $files -split ';'
  }
}

# git writes the diff bytes itself (--output), so CRLF/LF content survives; only the
# path prefixes are rewritten. Files are written as UTF-8 without BOM.
$Tmp = "$P\.tmp.diff"
$Utf8 = New-Object System.Text.UTF8Encoding($false)
function Get-RelDiff([string]$aRel, [string]$bRel, [string]$rel) {
  $aArg = if (Test-Path $aRel) { $aRel } else { 'NUL' }
  Remove-Item $Tmp -ErrorAction SilentlyContinue
  git -c core.quotepath=off -c core.autocrlf=false diff --no-index --no-color --output=$Tmp -- $aArg $bRel 2>$null
  if (-not (Test-Path $Tmp)) { return '' }
  $s = [IO.File]::ReadAllText($Tmp)
  $s.Replace("a/$aRel", "a/$rel").Replace("b/$bRel", "b/$rel").Replace("a/$bRel", "a/$rel").Replace('a/NUL', "a/$rel")
}
function Write-Patch([string]$name, [string[]]$parts) {
  [IO.File]::WriteAllText("$P\$name.diff", ($parts -join ''), $Utf8)
}

# A file touched by several patches: patches\snapshots\<name>\<rel> holds its state after <name>;
# the next patch touching it diffs from that snapshot instead of the original.
$Snap = 'build/agent18/android-build/patches/snapshots'
$last = @{}
foreach ($name in $map.Keys) {
  $out = foreach ($rel in $map[$name]) {
    $a = if ($last.ContainsKey($rel)) { $last[$rel] } else { "$OrigRel/$rel" }
    $b = if (Test-Path "$Snap/$name/$rel") { "$Snap/$name/$rel" } else { "$CopyRel/$rel" }
    $last[$rel] = $b
    Get-RelDiff $a $b $rel
  }
  Write-Patch $name $out
}
# 00: GEN fence pass (original GEN == baseline GEN, verified by hash)
$tsv = Import-Csv "$Root\build\agent18\android-build\tools\fence_pass_changed.tsv" -Delimiter "`t"
$g = foreach ($row in $tsv) {
  $rel = "rexlego/generated/default/$($row.file)"
  Get-RelDiff "$OrigRel/$rel" "$CopyRel/$rel" $rel
}
Write-Patch '00-gen-memory-fences' $g
# 14: GEN rexglue.cmake REXGLUE_SKIP_CODEGEN option
$rel = 'rexlego/generated/rexglue.cmake'
Write-Patch '14-gen-skip-codegen-option' @(Get-RelDiff "$OrigRel/$rel" "$CopyRel/$rel" $rel)
Remove-Item $Tmp -ErrorAction SilentlyContinue; Pop-Location
Get-ChildItem $P\*.diff | Select-Object Name, Length
