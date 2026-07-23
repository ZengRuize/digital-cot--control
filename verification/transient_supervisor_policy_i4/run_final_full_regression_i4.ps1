[CmdletBinding()]
param(
    [string]$LogPath = ''
)

$ErrorActionPreference = 'Stop'
$VerificationDir = $PSScriptRoot
$ProjectRoot = Split-Path -Parent (Split-Path -Parent $VerificationDir)
$ResultsDir = Join-Path $ProjectRoot 'results\transient_supervisor_policy_i4'
$LogsDir = Join-Path $ResultsDir 'logs'
$RegressionScript = Join-Path $ProjectRoot 'verification\run_full_regression.ps1'
$EvidencePath = Join-Path $ResultsDir 'final_full_regression.json'
$TestedCommit = (
    git -C $ProjectRoot rev-parse HEAD
).Trim()

if (-not (Test-Path -LiteralPath $LogsDir)) {
    New-Item -ItemType Directory -Path $LogsDir | Out-Null
}
if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $Stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $LogPath = Join-Path $LogsDir "final_full_regression_$Stamp.log"
}
$LogPath = [System.IO.Path]::GetFullPath($LogPath)
$StartedAt = [DateTime]::UtcNow.ToString('o')
$Succeeded = $false
$Failure = ''

Push-Location $ProjectRoot
try {
    try {
        & pwsh -NoProfile -File $RegressionScript *>&1 |
            Tee-Object -FilePath $LogPath
        if ($LASTEXITCODE -ne 0) {
            throw "run_full_regression.ps1 exited with code $LASTEXITCODE."
        }
        $Succeeded = $true
    }
    catch {
        $Failure = $_.Exception.Message
    }

    $Text = Get-Content -LiteralPath $LogPath -Raw
    $Names = @(
        'NATIVE_RTL_TOTAL_MISMATCH',
        'NATIVE_RTL_UNKNOWN_COUNT',
        'JOINT_COSIM_TOTAL_MISMATCH',
        'JOINT_COSIM_UNKNOWN_COUNT',
        'AB_Q_MISMATCH',
        'AB_INTERNAL_MISMATCH',
        'AB_MAX_DV_MV',
        'AB_MAX_DI_A',
        'FINAL_MODEL_AUDIT_PARAMETER_MISMATCH',
        'FULL_REGRESSION_PASS'
    )
    $Metrics = [ordered]@{}
    $MarkerCounts = [ordered]@{}
    foreach ($Name in $Names) {
        $Matches = [regex]::Matches(
            $Text,
            "(?m)^$([regex]::Escape($Name))=([-+0-9.eE]+)\s*$"
        )
        $MarkerCounts[$Name] = $Matches.Count
        if ($Matches.Count -eq 1) {
            $Metrics[$Name] = [double]$Matches[0].Groups[1].Value
        }
        else {
            $Metrics[$Name] = $null
            if ([string]::IsNullOrWhiteSpace($Failure)) {
                $Failure = "$Name marker count is $($Matches.Count); expected 1."
            }
        }
    }

    $Expected = [ordered]@{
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
    $Pass = $Succeeded -and [string]::IsNullOrWhiteSpace($Failure)
    foreach ($Name in $Names) {
        $Pass = $Pass -and
            ($null -ne $Metrics[$Name]) -and
            ($Metrics[$Name] -eq $Expected[$Name])
    }
    if (-not $Pass -and [string]::IsNullOrWhiteSpace($Failure)) {
        $Failure = 'One or more frozen full-regression metrics differ.'
    }

    $RelativeLog = [System.IO.Path]::GetRelativePath(
        $ProjectRoot,
        $LogPath
    ).Replace('\', '/')
    $Evidence = [ordered]@{
        schema_version = 'transient-supervisor-policy-i4-regression-v1'
        lifecycle_state = 'FINAL'
        execution_status = if ($Pass) { 'PASS' } else { 'IMPLEMENTATION_FAIL' }
        tested_commit = $TestedCommit
        started_at = $StartedAt
        finished_at = [DateTime]::UtcNow.ToString('o')
        command = 'pwsh -NoProfile -File .\verification\run_full_regression.ps1'
        log_path = $RelativeLog
        log_sha256 = (
            Get-FileHash -LiteralPath $LogPath -Algorithm SHA256
        ).Hash.ToLowerInvariant()
        marker_counts = $MarkerCounts
        metrics = $Metrics
        expected = $Expected
        first_failure = $Failure
        pass = $Pass
    }
    $Json = $Evidence | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText(
        $EvidencePath,
        $Json + "`n",
        [System.Text.UTF8Encoding]::new($false)
    )
    if (-not $Pass) {
        throw $Failure
    }
    Write-Host 'TRANSIENT_I4_FINAL_REGRESSION_PASS=1'
    Write-Host "TRANSIENT_I4_FINAL_REGRESSION_LOG=$RelativeLog"
}
finally {
    Pop-Location
}
