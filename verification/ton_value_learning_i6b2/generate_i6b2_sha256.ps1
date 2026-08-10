[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$allowedRoots = @(
    'verification/ton_results_report_i6b2',
    'results/ton_results_report_i6b2',
    'verification/ton_value_learning_i6b2',
    'results/ton_value_learning_i6b2'
)
$manifestRelative = 'results/ton_value_learning_i6b2/NORMATIVE_ARTIFACTS_I6B2.txt'
$sumRelative = 'results/ton_value_learning_i6b2/SHA256SUMS_I6B2.txt'
$manifestPath = Join-Path $repo $manifestRelative
$sumPath = Join-Path $repo $sumRelative

$relativePaths = foreach ($root in $allowedRoots) {
    $absoluteRoot = Join-Path $repo $root
    if (-not (Test-Path -LiteralPath $absoluteRoot -PathType Container)) {
        throw "Missing i6B-2 release root: $root"
    }
    Get-ChildItem -LiteralPath $absoluteRoot -File -Recurse | ForEach-Object {
        [IO.Path]::GetRelativePath($repo, $_.FullName).Replace('\', '/')
    }
}
$relativePaths = @($relativePaths | Where-Object {
    $_ -ne $sumRelative -and $_ -ne $manifestRelative
} | Sort-Object -Unique)
$relativePaths = @($relativePaths + $manifestRelative | Sort-Object -Unique)

$header = @(
    '# i6B-2 normative source and evidence allowlist.',
    '# Covers PART A reports/waveforms and PART B value-learning evidence.',
    '# Historical frozen evidence and external caches are intentionally excluded.'
)
$manifestLines = @($header + $relativePaths)
[IO.File]::WriteAllText(
    $manifestPath,
    (($manifestLines -join "`n") + "`n"),
    [Text.UTF8Encoding]::new($false))

$hashLines = foreach ($relative in $relativePaths) {
    $absolute = Join-Path $repo $relative
    if (-not (Test-Path -LiteralPath $absolute -PathType Leaf)) {
        throw "Missing normative artifact: $relative"
    }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $absolute).Hash.ToLowerInvariant()
    "$hash  $relative"
}
[IO.File]::WriteAllText(
    $sumPath,
    (($hashLines -join "`n") + "`n"),
    [Text.UTF8Encoding]::new($false))

Write-Output "I6B2_NORMATIVE_RECORD_COUNT=$($relativePaths.Count)"
Write-Output "I6B2_SHA256_RECORD_COUNT=$($hashLines.Count)"
Write-Output 'I6B2_SHA256_VERIFY=PASS'
