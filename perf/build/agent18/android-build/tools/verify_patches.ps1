# Proves patches\*.diff reproduce the copy: copies the ORIGINAL versions of every patched file into
# scratch\applytest (outside any git repo), applies all patches in order with `git apply`, then
# compares each result with the copy by SHA-256. Read-only on DimensionsRecomp\.
$ErrorActionPreference = 'Continue'
$Root = '<workspace>'
$AB = "$Root\build\agent18\android-build"
$O = "$Root\DimensionsRecomp"; $C = "$AB\src\DimensionsRecomp"
$T = "$AB\scratch\applytest"
Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $T | Out-Null
$patches = Get-ChildItem "$AB\patches\*.diff" | Sort-Object Name
$rels = foreach ($p in $patches) {
  Select-String -Path $p.FullName -Pattern '^\+\+\+ b/(.+)$' | ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() }
}
$rels = $rels | Sort-Object -Unique
foreach ($rel in $rels) {
  $src = Join-Path $O $rel
  if (Test-Path $src) {
    $dst = Join-Path $T $rel
    New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    Copy-Item $src $dst
  }
}
Push-Location $T
$fail = 0
foreach ($p in $patches) {
  $msg = git -c core.autocrlf=false apply --whitespace=nowarn $p.FullName 2>&1
  if ($LASTEXITCODE -ne 0) { $fail++; "APPLY FAIL $($p.Name): $msg" } else { "applied $($p.Name)" }
}
Pop-Location
$diff = 0
foreach ($rel in $rels) {
  $a = (Get-FileHash (Join-Path $T $rel) -ErrorAction SilentlyContinue).Hash
  $b = (Get-FileHash (Join-Path $C $rel)).Hash
  if ($a -ne $b) { $diff++; "MISMATCH $rel" }
}
"files=$($rels.Count) patches=$($patches.Count) apply_failures=$fail mismatches=$diff"
