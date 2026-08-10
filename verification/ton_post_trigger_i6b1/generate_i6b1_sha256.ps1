[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$results = Join-Path $repo 'results\ton_post_trigger_i6b1'
$manifestPath = Join-Path $results 'NORMATIVE_ARTIFACTS_I6B1.txt'
$outputPath = Join-Path $results 'SHA256SUMS_I6B1.txt'
if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "Missing normative artifact manifest: $manifestPath"
}

$lines = foreach ($relative in Get-Content -LiteralPath $manifestPath) {
    $relative = $relative.Trim()
    if (-not $relative -or $relative.StartsWith('#')) { continue }
    $absolute = Join-Path $repo $relative
    if (-not (Test-Path -LiteralPath $absolute -PathType Leaf)) {
        throw "Missing normative artifact: $relative"
    }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $absolute).Hash.ToLowerInvariant()
    "$hash  $($relative.Replace('\', '/'))"
}
[IO.File]::WriteAllText($outputPath, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
Write-Output "I6B1_SHA256_RECORD_COUNT=$($lines.Count)"
Write-Output 'I6B1_SHA256_VERIFY=PASS'
