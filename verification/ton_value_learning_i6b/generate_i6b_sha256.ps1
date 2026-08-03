param(
    [string]$ProjectRoot = "",
    [switch]$Verify
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
$verification = Join-Path $ProjectRoot "verification\ton_value_learning_i6b"
$results = Join-Path $ProjectRoot "results\ton_value_learning_i6b"
$checksumPath = Join-Path $results "SHA256SUMS_I6B.txt"
$normativePath = Join-Path $results "NORMATIVE_ARTIFACTS_I6B.txt"

$requiredVerification = @(
    "README_CN.md",
    "ton_value_learning_i6b_config.m",
    "audit_ton_causal_identifiability_i6b.m",
    "validate_ton_causal_identifiability_i6b.m",
    "run_ton_causal_identifiability_i6b.m",
    "i6b_sha256_file.m",
    "i6b_write_json.m",
    "i6b_write_text.m",
    "generate_i6b_sha256.ps1"
)
$requiredResults = @(
    "ton_causal_alias_classes_i6b.csv",
    "ton_causal_identifiability_summary_i6b.json",
    "ton_causal_identifiability_validation_i6b.json",
    "TON_CAUSAL_IDENTIFIABILITY_REPORT_I6B.md",
    "ton_causal_identifiability_i6b.log",
    "logs\first_execution_failure_20260803T033323Z.log"
)

$files = [Collections.Generic.List[string]]::new()
foreach ($relative in $requiredVerification) {
    $path = Join-Path $verification $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing required i6B verification file: $relative"
    }
    $files.Add($path)
}
foreach ($relative in $requiredResults) {
    $path = Join-Path $results $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing required i6B result: $relative"
    }
    $files.Add($path)
}
$failureLogDir = Join-Path $results "logs"
if (Test-Path -LiteralPath $failureLogDir -PathType Container) {
    foreach ($failureLog in Get-ChildItem -LiteralPath $failureLogDir `
            -Filter "*.log" -File) {
        $files.Add($failureLog.FullName)
    }
}
$files = @($files | Sort-Object -Unique)

if (-not $Verify) {
    $relativeFiles = @($files | ForEach-Object {
        ([IO.Path]::GetRelativePath($ProjectRoot, $_)).Replace('\', '/')
    })
    $normativeArtifacts = @($relativeFiles) + @(
        "results/ton_value_learning_i6b/NORMATIVE_ARTIFACTS_I6B.txt",
        "results/ton_value_learning_i6b/SHA256SUMS_I6B.txt"
    )
    $normativeLines = @(
        "# i6B-0 normative artifact allowlist",
        "# SHA256SUMS_I6B.txt is normative but cannot hash itself.",
        "# Archived prior-run logs are preserved as normative evidence.",
        ""
    ) + @($normativeArtifacts | Sort-Object -Unique)
    [IO.File]::WriteAllText(
        $normativePath, (($normativeLines -join "`n") + "`n"),
        [Text.UTF8Encoding]::new($false))
}
if (-not (Test-Path -LiteralPath $normativePath -PathType Leaf)) {
    throw "Missing NORMATIVE_ARTIFACTS_I6B.txt"
}
$files += $normativePath
$files = @($files | Sort-Object -Unique)

if ($Verify) {
    if (-not (Test-Path -LiteralPath $checksumPath -PathType Leaf)) {
        throw "Missing SHA256SUMS_I6B.txt"
    }
    $expected = @{}
    foreach ($line in Get-Content -LiteralPath $checksumPath) {
        if ($line -match '^([0-9a-fA-F]{64})  (.+)$') {
            $expected[$Matches[2]] = $Matches[1].ToLowerInvariant()
        }
    }
    foreach ($file in $files) {
        $relative = ([IO.Path]::GetRelativePath(
            $ProjectRoot, $file)).Replace('\', '/')
        if (-not $expected.ContainsKey($relative)) {
            throw "Checksum entry missing: $relative"
        }
        $actual = (Get-FileHash -LiteralPath $file `
            -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected[$relative]) {
            throw "Checksum mismatch: $relative"
        }
    }
    $listed = @(Get-Content -LiteralPath $normativePath |
        Where-Object { $_ -and -not $_.StartsWith('#') } |
        Sort-Object -Unique)
    $expectedListed = @(@($expected.Keys) +
        "results/ton_value_learning_i6b/SHA256SUMS_I6B.txt" |
        Sort-Object -Unique)
    if (Compare-Object $listed $expectedListed) {
        throw "NORMATIVE_ARTIFACTS_I6B.txt does not match SHA allowlist"
    }
    Write-Output "I6B_SHA256_VERIFY=PASS"
    Write-Output "I6B_SHA256_FILE_COUNT=$($files.Count)"
    exit 0
}

$lines = foreach ($file in $files) {
    $relative = ([IO.Path]::GetRelativePath(
        $ProjectRoot, $file)).Replace('\', '/')
    $hash = (Get-FileHash -LiteralPath $file `
        -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $relative"
}
[IO.File]::WriteAllText(
    $checksumPath, (($lines -join "`n") + "`n"),
    [Text.UTF8Encoding]::new($false))
Write-Output "I6B_SHA256_GENERATE=PASS"
Write-Output "I6B_SHA256_FILE_COUNT=$($files.Count)"
