[CmdletBinding()]
param(
    [string]$Commit = 'HEAD'
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$baseCommit = 'f9ab0edefcf67d55504096cbefd80594b2d33e6e'
$manifestPath = Join-Path $repo `
    'results\ton_value_learning_i6b2\NORMATIVE_ARTIFACTS_I6B2.txt'
$sumPath = Join-Path $repo `
    'results\ton_value_learning_i6b2\SHA256SUMS_I6B2.txt'
$sumRelative = 'results/ton_value_learning_i6b2/SHA256SUMS_I6B2.txt'
$allowedPrefixes = @(
    'verification/ton_results_report_i6b2/',
    'results/ton_results_report_i6b2/',
    'verification/ton_value_learning_i6b2/',
    'results/ton_value_learning_i6b2/'
)
$protectedRoots = @(
    'model',
    'rtl',
    'verification/ton_code_only_vivado_cosim_i6a',
    'results/ton_code_only_vivado_cosim_i6a',
    'verification/ton_value_learning_i6b',
    'results/ton_value_learning_i6b',
    'verification/ton_post_trigger_i6b1',
    'results/ton_post_trigger_i6b1'
)

if (-not (Test-Path -LiteralPath $manifestPath) -or
        -not (Test-Path -LiteralPath $sumPath)) {
    throw 'Missing i6B-2 normative manifest or SHA256SUMS file.'
}
$manifestPaths = @(
    Get-Content -LiteralPath $manifestPath | ForEach-Object {
        $relative = $_.Trim().Replace('\', '/')
        if ($relative -and -not $relative.StartsWith('#')) { $relative }
    }
)
$allowedPaths = @($manifestPaths + $sumRelative)
$changed = if ($Commit -eq ':') {
    @(& git -C $repo diff --cached --name-only --diff-filter=ACMR $baseCommit)
} else {
    @(& git -C $repo diff --name-only --diff-filter=ACMR $baseCommit $Commit)
}
if ($LASTEXITCODE -ne 0) {
    throw "Could not enumerate release paths for $Commit."
}
$changed = @($changed | ForEach-Object { $_.Trim().Replace('\', '/') } |
    Where-Object { $_ })
$outsideScope = @($changed | Where-Object {
    $path = $_
    -not ($allowedPrefixes | Where-Object { $path.StartsWith($_) })
})
$unlisted = @($changed | Where-Object { $_ -notin $allowedPaths })
$missing = @($allowedPaths | Where-Object { $_ -notin $changed })
if ($outsideScope.Count -gt 0) {
    throw "Release contains out-of-scope paths: $($outsideScope -join ', ')"
}
if ($unlisted.Count -gt 0) {
    throw "Release contains unlisted paths: $($unlisted -join ', ')"
}
if ($missing.Count -gt 0) {
    throw "Release is missing normative paths: $($missing -join ', ')"
}

$protectedDiff = if ($Commit -eq ':') {
    @(& git -C $repo diff --cached --name-only $baseCommit -- $protectedRoots)
} else {
    @(& git -C $repo diff --name-only $baseCommit $Commit -- $protectedRoots)
}
if ($LASTEXITCODE -ne 0) { throw 'Could not audit protected roots.' }
$protectedDiff = @($protectedDiff | Where-Object { $_ })
if ($protectedDiff.Count -gt 0) {
    throw "Protected roots changed: $($protectedDiff -join ', ')"
}

$checked = 0
foreach ($line in Get-Content -LiteralPath $sumPath) {
    if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') { continue }
    $expected = $Matches[1].ToLowerInvariant()
    $relative = $Matches[2]
    $objectSpec = if ($Commit -eq ':') { ":$relative" } else { "$Commit`:$relative" }
    $temporary = [IO.Path]::GetTempFileName()
    try {
        & git -C $repo show $objectSpec 2>$null > $temporary
        if ($LASTEXITCODE -ne 0) { throw "Missing commit artifact: $relative" }
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $temporary).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { throw "Commit artifact SHA mismatch: $relative" }
        $checked++
    }
    finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
}
if ($checked -eq 0) { throw 'No SHA256 records were verified.' }

Write-Output "I6B2_COMMIT_ARTIFACT_RECORD_COUNT=$checked"
Write-Output "I6B2_COMMIT_ARTIFACT_SOURCE=$Commit"
Write-Output "I6B2_RELEASE_SCOPE_CHANGED_COUNT=$($changed.Count)"
Write-Output 'I6B2_PROTECTED_DIFF_COUNT=0'
Write-Output 'I6B2_RELEASE_SCOPE_VERIFY=PASS'
Write-Output 'I6B2_COMMIT_ARTIFACT_VERIFY=PASS'
