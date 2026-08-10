[CmdletBinding()]
param(
    [switch]$FinalizeExistingArtifacts
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$results = Join-Path $repo 'results\ton_value_learning_i6b2'
$logPath = Join-Path $results 'final_full_regression_i6b2.log'
$summaryPath = Join-Path $results 'final_full_regression_i6b2.json'
$regression = Join-Path $repo 'verification\run_full_regression.ps1'
$baseCommit = 'f9ab0edefcf67d55504096cbefd80594b2d33e6e'

function Write-EvidenceFile {
    param(
        [Parameter(Mandatory)][string[]]$Lines,
        [Parameter(Mandatory)][hashtable]$Summary
    )
    [IO.File]::WriteAllText(
        $logPath,
        (($Lines -join "`n") + "`n"),
        [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText(
        $summaryPath,
        (($Summary | ConvertTo-Json -Depth 8) + "`n"),
        [Text.UTF8Encoding]::new($false))
}

if ($FinalizeExistingArtifacts) {
    $equivalencePath = Join-Path $repo 'results\equivalence\equivalence_summary.json'
    $jointPath = Join-Path $repo 'results\equivalence\joint_cosim_summary.json'
    $closedPath = Join-Path $repo 'results\equivalence\closed_loop_ab_metrics.json'
    $auditPath = Join-Path $repo 'results\equivalence\model_audit_summary.json'
    $rtlStatusPath = Join-Path $repo 'results\rtl_equivalence_status.txt'
    $shaPath = Join-Path $repo 'results\equivalence\SHA256SUMS.txt'
    $modelSimLogPath = Join-Path $repo 'results\modelsim_equivalence.log'
    $closedPlotPath = Join-Path $repo 'results\equivalence\closed_loop_ab.png'
    $required = @($equivalencePath, $jointPath, $closedPath, $auditPath,
        $rtlStatusPath, $shaPath, $modelSimLogPath, $closedPlotPath)
    foreach ($path in $required) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Missing final regression artifact: $path"
        }
    }

    $equivalence = Get-Content -LiteralPath $equivalencePath -Raw | ConvertFrom-Json
    $joint = Get-Content -LiteralPath $jointPath -Raw | ConvertFrom-Json
    $closed = Get-Content -LiteralPath $closedPath -Raw | ConvertFrom-Json
    $audit = Get-Content -LiteralPath $auditPath -Raw | ConvertFrom-Json
    $rtlStatus = Get-Content -LiteralPath $rtlStatusPath -Raw
    $shaCount = @(Get-Content -LiteralPath $shaPath | Where-Object {
        $_ -match '^[0-9a-fA-F]{64} [ *]'
    }).Count

    $checks = [ordered]@{
        rtl_status_pass = $rtlStatus -match '^PASS cycles=12000'
        native_rtl_pass = [bool]$equivalence.pass
        native_rtl_total_mismatches = [int]$equivalence.total_mismatches
        native_rtl_unknown_count = [int]$equivalence.unknown_count
        joint_cosim_pass = [bool]$joint.pass
        joint_cosim_total_mismatches = [int]$joint.total_mismatches
        joint_cosim_unknown_count = [int]$joint.unknown_count
        closed_loop_pass = [bool]$closed.pass
        closed_loop_q_mismatch = [int]$closed.q_mismatch_count
        closed_loop_internal_mismatch = [int]$closed.internal_mismatch_count
        closed_loop_vout_max_delta_mV = [double]$closed.vout_max_abs_delta_mV
        closed_loop_phase_current_max_delta_A = [double]$closed.phase_current_max_abs_delta_A
        final_model_audit_pass = [bool]$audit.pass
        final_model_parameter_mismatch = [int]$audit.critical_block_parameter_mismatch_count
        equivalence_sha256_record_count = $shaCount
    }
    $passed = $checks.rtl_status_pass -and $checks.native_rtl_pass -and
        $checks.native_rtl_total_mismatches -eq 0 -and
        $checks.native_rtl_unknown_count -eq 0 -and
        $checks.joint_cosim_pass -and
        $checks.joint_cosim_total_mismatches -eq 0 -and
        $checks.joint_cosim_unknown_count -eq 0 -and
        $checks.closed_loop_pass -and
        $checks.closed_loop_q_mismatch -eq 0 -and
        $checks.closed_loop_internal_mismatch -eq 0 -and
        $checks.closed_loop_vout_max_delta_mV -eq 0 -and
        $checks.closed_loop_phase_current_max_delta_A -eq 0 -and
        $checks.final_model_audit_pass -and
        $checks.final_model_parameter_mismatch -eq 0 -and
        $checks.equivalence_sha256_record_count -eq 70
    if (-not $passed) {
        throw 'Existing final regression artifacts do not satisfy the frozen PASS gates.'
    }

    $snapshotDir = Join-Path $results 'final_regression_artifacts'
    if (-not (Test-Path -LiteralPath $snapshotDir -PathType Container)) {
        New-Item -ItemType Directory -Path $snapshotDir | Out-Null
    }
    $snapshotMap = [ordered]@{
        'equivalence_summary.json' = $equivalencePath
        'joint_cosim_summary.json' = $jointPath
        'closed_loop_ab_metrics.json' = $closedPath
        'model_audit_summary.json' = $auditPath
        'rtl_equivalence_status.txt' = $rtlStatusPath
        'equivalence_SHA256SUMS.txt' = $shaPath
        'modelsim_equivalence.log' = $modelSimLogPath
        'closed_loop_ab.png' = $closedPlotPath
    }
    foreach ($entry in $snapshotMap.GetEnumerator()) {
        Copy-Item -LiteralPath $entry.Value -Destination `
            (Join-Path $snapshotDir $entry.Key) -Force
    }

    $lines = @(
        'FINAL_REGRESSION_EVIDENCE_MODE=POST_RUN_ARTIFACT_VALIDATION',
        'NATIVE_RTL_TOTAL_MISMATCH=0',
        'NATIVE_RTL_UNKNOWN_COUNT=0',
        'NATIVE_RTL_EQUIVALENCE_PASS=1',
        'JOINT_COSIM_TOTAL_MISMATCH=0',
        'JOINT_COSIM_UNKNOWN_COUNT=0',
        'JOINT_COSIM_EQUIVALENCE_PASS=1',
        'AB_MAX_DV_MV=0',
        'AB_MAX_DI_PHASE_A=0',
        'AB_Q_MISMATCH=0',
        'AB_INTERNAL_MISMATCH=0',
        'CLOSED_LOOP_AB_PASS=1',
        'FINAL_MODEL_AUDIT_PARAMETER_MISMATCH=0',
        'FINAL_MODEL_AUDIT_PASS=1',
        'SHA256_FILE_COUNT=70',
        'FULL_REGRESSION_PASS=1'
    )
    $summary = [ordered]@{
        schema_version = 'i6b2.final_full_regression.v1'
        completed_utc = [DateTime]::UtcNow.ToString('o')
        pass = $true
        FULL_REGRESSION_PASS = 1
        evidence_mode = 'POST_RUN_ARTIFACT_VALIDATION'
        first_wrapper_execution_failure =
            'WRITE_HOST_INFORMATION_STREAM_NOT_CAPTURED_RECOVERED'
        preserved_failure_log =
            'results/ton_value_learning_i6b2/logs/final_regression_wrapper_capture_failure_20260810.log'
        preserved_failure_summary =
            'results/ton_value_learning_i6b2/logs/final_regression_wrapper_capture_failure_20260810.json'
        protected_baseline_commit = $baseCommit
        checks = $checks
        source_artifacts = @(
            'results/ton_value_learning_i6b2/final_regression_artifacts/equivalence_summary.json',
            'results/ton_value_learning_i6b2/final_regression_artifacts/joint_cosim_summary.json',
            'results/ton_value_learning_i6b2/final_regression_artifacts/closed_loop_ab_metrics.json',
            'results/ton_value_learning_i6b2/final_regression_artifacts/model_audit_summary.json',
            'results/ton_value_learning_i6b2/final_regression_artifacts/rtl_equivalence_status.txt',
            'results/ton_value_learning_i6b2/final_regression_artifacts/equivalence_SHA256SUMS.txt',
            'results/ton_value_learning_i6b2/final_regression_artifacts/modelsim_equivalence.log',
            'results/ton_value_learning_i6b2/final_regression_artifacts/closed_loop_ab.png'
        )
    }
    Write-EvidenceFile -Lines $lines -Summary $summary
    Write-Output 'I6B2_FINAL_REGRESSION_ARTIFACT_VALIDATION=PASS'
    Write-Output 'I6B2_FINAL_FULL_REGRESSION=PASS'
    exit 0
}

$started = [DateTime]::UtcNow
$lines = [Collections.Generic.List[string]]::new()
$passed = $false
$failure = $null
try {
    & $regression *>&1 | ForEach-Object {
        $text = $_.ToString()
        Write-Host $text
        [void]$lines.Add($text)
    }
    $markerSeen = $lines | Where-Object {
        $_.Trim() -match '^FULL_REGRESSION_PASS=1$'
    }
    if (-not $markerSeen) {
        throw 'Final regression did not emit FULL_REGRESSION_PASS=1.'
    }
    $passed = $true
}
catch {
    $failure = $_.Exception.Message
    [void]$lines.Add("I6B2_FINAL_REGRESSION_FAILURE=$failure")
    throw
}
finally {
    $summary = [ordered]@{
        schema_version = 'i6b2.final_full_regression.v1'
        started_utc = $started.ToString('o')
        completed_utc = [DateTime]::UtcNow.ToString('o')
        full_regression_pass = $passed
        expected_marker = 'FULL_REGRESSION_PASS=1'
        failure = $failure
        protected_baseline_commit = $baseCommit
    }
    Write-EvidenceFile -Lines $lines -Summary $summary
}
Write-Output 'I6B2_FINAL_FULL_REGRESSION=PASS'
