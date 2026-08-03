param(
    [ValidateSet("initial", "final")]
    [string]$Stage,
    [string]$ProjectRoot = ""
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
$tempRoot = "E:\Temp\zengruize"
if (Test-Path -LiteralPath "E:\" -PathType Container) {
    New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
    $env:TEMP = $tempRoot
    $env:TMP = $tempRoot
}

$results = Join-Path $ProjectRoot "results\ton_code_only_vivado_cosim_i6a"
$logs = Join-Path $results "logs"
New-Item -ItemType Directory -Force -Path $logs | Out-Null

$timestamp = [DateTimeOffset]::UtcNow.ToString("yyyyMMddTHHmmssfffZ")
$logPath = Join-Path $logs "${Stage}_full_regression_${timestamp}.log"
$regressionScript = Join-Path $ProjectRoot "verification\run_full_regression.ps1"
$started = [DateTimeOffset]::UtcNow

$output = @(& pwsh -NoProfile -File $regressionScript 2>&1)
$exitCode = $LASTEXITCODE
$logLines = @($output | ForEach-Object { $_.ToString() })
[IO.File]::WriteAllLines(
    $logPath,
    $logLines,
    [Text.UTF8Encoding]::new($false)
)

$text = $logLines -join "`n"
$matches = [regex]::Matches($text, "FULL_REGRESSION_PASS=(\d+)")
$fullPass = 0
if ($matches.Count -gt 0) {
    $fullPass = [int]$matches[$matches.Count - 1].Groups[1].Value
}
$expected = [ordered]@{
    NATIVE_RTL_TOTAL_MISMATCH = 0
    NATIVE_RTL_UNKNOWN_COUNT = 0
    JOINT_COSIM_TOTAL_MISMATCH = 0
    JOINT_COSIM_UNKNOWN_COUNT = 0
    AB_Q_MISMATCH = 0
    AB_INTERNAL_MISMATCH = 0
    AB_MAX_DV_MV = 0
    AB_MAX_DI_A = 0
    FINAL_MODEL_AUDIT_PARAMETER_MISMATCH = 0
    FULL_REGRESSION_PASS = 1
}
$metrics = [ordered]@{}
foreach ($name in @(
        "NATIVE_RTL_TOTAL_MISMATCH",
        "NATIVE_RTL_UNKNOWN_COUNT",
        "JOINT_COSIM_TOTAL_MISMATCH",
        "JOINT_COSIM_UNKNOWN_COUNT",
        "AB_Q_MISMATCH",
        "AB_MAX_DV_MV",
        "FINAL_MODEL_AUDIT_PARAMETER_MISMATCH",
        "FULL_REGRESSION_PASS")) {
    $metricMatches = [regex]::Matches(
        $text, "(?m)^$([regex]::Escape($name))=([-+0-9.eE]+)\s*$")
    if ($metricMatches.Count -gt 0) {
        $metrics[$name] = [double]$metricMatches[
            $metricMatches.Count - 1].Groups[1].Value
    } else {
        $metrics[$name] = $null
    }
}
$abMetricsPath = Join-Path $ProjectRoot `
    "results\equivalence\closed_loop_ab_metrics.json"
if (Test-Path -LiteralPath $abMetricsPath -PathType Leaf) {
    $abMetrics = Get-Content -LiteralPath $abMetricsPath -Raw |
        ConvertFrom-Json
    $metrics["AB_INTERNAL_MISMATCH"] = [double](
        $abMetrics.internal_mismatch_count)
    $metrics["AB_MAX_DI_A"] = [double](
        $abMetrics.phase_current_max_abs_delta_A)
} else {
    $metrics["AB_INTERNAL_MISMATCH"] = $null
    $metrics["AB_MAX_DI_A"] = $null
}
$firstFailure = "NONE"
foreach ($name in $expected.Keys) {
    if ($null -eq $metrics[$name] -or
            [double]$metrics[$name] -ne [double]$expected[$name]) {
        $firstFailure = $name
        break
    }
}
if ($firstFailure -eq "NONE" -and $exitCode -ne 0) {
    $firstFailure = "FULL_REGRESSION_NONZERO_EXIT"
}
$pass = ($exitCode -eq 0 -and $fullPass -eq 1 -and
    $firstFailure -eq "NONE")
$relativeLog = ([IO.Path]::GetRelativePath(
    $ProjectRoot, $logPath)).Replace('\', '/')
$artifact = [ordered]@{
    schema_version = "i6a.full_regression.v1"
    stage = $Stage
    execution_status = $(if ($pass) { "PASS" } else { "IMPLEMENTATION_FAIL" })
    first_execution_failure = $(if ($pass) { "NONE" } else { $firstFailure })
    command = "pwsh -NoProfile -File .\verification\run_full_regression.ps1"
    project_root = $ProjectRoot
    temp_root = $env:TEMP
    branch = (& git -C $ProjectRoot branch --show-current).Trim()
    head = (& git -C $ProjectRoot rev-parse HEAD).Trim()
    started_utc = $started.ToString("o")
    finished_utc = [DateTimeOffset]::UtcNow.ToString("o")
    exit_code = $exitCode
    FULL_REGRESSION_PASS = $fullPass
    metrics = $metrics
    expected = $expected
    log_path = $relativeLog
    log_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $logPath).Hash.ToLowerInvariant()
    pass = $pass
}
$artifactPath = Join-Path $results "${Stage}_full_regression.json"
$json = $artifact | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText(
    $artifactPath,
    $json + "`n",
    [Text.UTF8Encoding]::new($false)
)

$logLines | ForEach-Object { Write-Output $_ }
Write-Output "I6A_$($Stage.ToUpperInvariant())_FULL_REGRESSION_PASS=$fullPass"
if (-not $pass) {
    exit 1
}
