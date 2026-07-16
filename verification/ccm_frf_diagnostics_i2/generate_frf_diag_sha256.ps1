[CmdletBinding()]
param(
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$resultsRoot = Join-Path $projectRoot 'results\ccm_frf_diagnostics_i2'
$sourceRoot = Join-Path $projectRoot 'verification\ccm_frf_diagnostics_i2'
$manifestPath = Join-Path $resultsRoot 'SHA256SUMS.txt'
$pathComparison = [System.StringComparison]::OrdinalIgnoreCase

if (-not (Test-Path -LiteralPath $resultsRoot -PathType Container)) {
    throw "Missing diagnostics result directory: $resultsRoot"
}

$resolvedResults = (Resolve-Path -LiteralPath $resultsRoot).Path
$resolvedSource = (Resolve-Path -LiteralPath $sourceRoot).Path
$cacheRoot = [System.IO.Path]::GetFullPath(
    (Join-Path $resolvedResults 'cache'))
$manifestFullPath = [System.IO.Path]::GetFullPath($manifestPath)
$projectPrefix = $projectRoot.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar

function Test-IsIncludedFile {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)

    $fullPath = [System.IO.Path]::GetFullPath($File.FullName)
    $cachePrefix = $cacheRoot.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    if ($fullPath.Equals($manifestFullPath, $pathComparison)) {
        return $false
    }
    if ($fullPath.StartsWith($cachePrefix, $pathComparison)) {
        return $false
    }
    if ($File.Extension -ieq '.log' -or $File.Name -ieq '.gitignore') {
        return $false
    }
    return $true
}

function Get-IncludedFiles {
    $files = @(
        Get-ChildItem -LiteralPath $resolvedResults -Recurse -File |
            Where-Object { Test-IsIncludedFile -File $_ }
        Get-ChildItem -LiteralPath $resolvedSource -Recurse -File |
            Where-Object { Test-IsIncludedFile -File $_ }
    ) | Sort-Object FullName -Unique
    return @($files)
}

function Get-RelativePath {
    param([Parameter(Mandatory)][string]$FullPath)

    $normalized = [System.IO.Path]::GetFullPath($FullPath)
    if (-not $normalized.StartsWith($projectPrefix, $pathComparison)) {
        throw "SHA256 input escapes project root: $normalized"
    }
    return $normalized.Substring($projectPrefix.Length).Replace('\', '/')
}

if ($Verify) {
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "Missing SHA256 manifest: $manifestPath"
    }

    $expected = @{}
    $lineNumber = 0
    foreach ($line in Get-Content -LiteralPath $manifestPath) {
        $lineNumber++
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }
        if ($line -notmatch '^(?<hash>[0-9a-fA-F]{64})  (?<path>.+)$') {
            throw "Malformed SHA256 line $lineNumber in $manifestPath"
        }
        $relative = $Matches.path.Replace('\', '/')
        if ($expected.ContainsKey($relative)) {
            throw "Duplicate SHA256 path in manifest: $relative"
        }
        $expected[$relative] = $Matches.hash.ToLowerInvariant()
    }

    $actualFiles = @(Get-IncludedFiles)
    $actualPaths = @($actualFiles | ForEach-Object {
        Get-RelativePath -FullPath $_.FullName
    })
    $expectedPaths = @($expected.Keys | Sort-Object)
    $setDifference = @(Compare-Object -ReferenceObject $expectedPaths -DifferenceObject @($actualPaths | Sort-Object))
    if ($setDifference.Count -ne 0) {
        $detail = ($setDifference | Out-String).Trim()
        throw "SHA256 manifest file set differs from deliverables:`n$detail"
    }

    foreach ($file in $actualFiles) {
        $relative = Get-RelativePath -FullPath $file.FullName
        $actualHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualHash -ne $expected[$relative]) {
            throw "SHA256 mismatch: $relative"
        }
    }
    Write-Output "FRF_DIAGNOSTICS_SHA256_VERIFY_COUNT=$($actualFiles.Count)"
    Write-Output 'FRF_DIAGNOSTICS_SHA256_VERIFY_PASS=1'
    exit 0
}

$files = @(Get-IncludedFiles)
$lines = foreach ($file in $files) {
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $relative = Get-RelativePath -FullPath $file.FullName
    "$hash  $relative"
}
Set-Content -LiteralPath $manifestPath -Value $lines -Encoding utf8NoBOM
Write-Output "FRF_DIAGNOSTICS_SHA256_COUNT=$($files.Count)"
Write-Output "FRF_DIAGNOSTICS_SHA256_MANIFEST=$manifestPath"
Write-Output 'FRF_DIAGNOSTICS_SHA256_GENERATE_PASS=1'
