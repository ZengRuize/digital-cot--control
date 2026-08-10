[CmdletBinding()]
param(
    [string]$Commit = 'HEAD'
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$baseCommit = 'e6be5b9e102c27ca272b47d4a886c1c4da7032da'
$manifestPath = Join-Path $repo `
    'results\ton_post_trigger_i6b1\NORMATIVE_ARTIFACTS_I6B1.txt'
$sumPath = Join-Path $repo 'results\ton_post_trigger_i6b1\SHA256SUMS_I6B1.txt'
if (-not (Test-Path -LiteralPath $manifestPath) -or `
        -not (Test-Path -LiteralPath $sumPath)) {
    throw 'Missing i6B-1 normative manifest or SHA256SUMS file.'
}

$manifestPaths = @(
    Get-Content -LiteralPath $manifestPath | ForEach-Object {
        $relative = $_.Trim().Replace('\', '/')
        if ($relative -and -not $relative.StartsWith('#')) {
            $relative
        }
    }
)
$allowedPaths = @($manifestPaths + `
    'results/ton_post_trigger_i6b1/SHA256SUMS_I6B1.txt')
$changed = if ($Commit -eq ':') {
    @(& git -C $repo diff --cached --name-only --diff-filter=ACMR `
        $baseCommit)
} else {
    @(& git -C $repo diff --name-only --diff-filter=ACMR `
        $baseCommit $Commit)
}
if ($LASTEXITCODE -ne 0) {
    throw "Could not enumerate release paths for $Commit."
}
$changed = @($changed | ForEach-Object { $_.Trim().Replace('\', '/') } | `
    Where-Object { $_ })
$outsideScope = @($changed | Where-Object {
    -not ($_.StartsWith('verification/ton_post_trigger_i6b1/') -or `
        $_.StartsWith('results/ton_post_trigger_i6b1/'))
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

$checked = 0
foreach ($line in Get-Content -LiteralPath $sumPath) {
    if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') { continue }
    $expected = $Matches[1].ToLowerInvariant()
    $relative = $Matches[2]
    $objectSpec = if ($Commit -eq ':') {
        ":$relative"
    } else {
        "$Commit`:$relative"
    }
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
if ($checked -eq 0) {
    throw 'No SHA256 records were verified.'
}
Write-Output "I6B1_COMMIT_ARTIFACT_RECORD_COUNT=$checked"
Write-Output "I6B1_COMMIT_ARTIFACT_SOURCE=$Commit"
Write-Output "I6B1_RELEASE_SCOPE_CHANGED_COUNT=$($changed.Count)"
Write-Output 'I6B1_RELEASE_SCOPE_VERIFY=PASS'
Write-Output 'I6B1_COMMIT_ARTIFACT_VERIFY=PASS'
