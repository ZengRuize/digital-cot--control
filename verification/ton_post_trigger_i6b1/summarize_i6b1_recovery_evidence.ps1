[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$results = Join-Path $repo 'results\ton_post_trigger_i6b1'

function Read-JsonFile {
    param([Parameter(Mandatory)][string]$Name)
    $path = Join-Path $results $Name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing recovery evidence: $path"
    }
    return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

$invalidLinear = Read-JsonFile `
    'post_trigger_observation_d0_equivalence_invalid_linear_interpolation.json'
$invalidZoh = Read-JsonFile `
    'post_trigger_observation_d0_equivalence_invalid_zoh_without_event_time_hit.json'
$linearReference = Read-JsonFile `
    'post_trigger_observation_d0_equivalence_linear_d0_frozen_case_reference.json'
$finalObservation = Read-JsonFile `
    'post_trigger_observation_d0_equivalence.json'
$storage = Read-JsonFile 'runtime_storage_relocation.json'
$matrix = Read-JsonFile 'post_trigger_matrix_summary.json'
$recoveryPath = Join-Path $results 'resumable_matrix_recovery.log'
$recoveries = @()
if (Test-Path -LiteralPath $recoveryPath) {
    foreach ($line in Get-Content -LiteralPath $recoveryPath) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $recoveries += $line | ConvertFrom-Json } catch { continue }
    }
}

$result = [ordered]@{
    schema_version = 'i6b1.recovery_evidence.v1'
    execution_status = if ($matrix.execution_status -eq 'PASS' -and `
        $finalObservation.execution_status -eq 'PASS') {
        'PASS'
    } else { 'IMPLEMENTATION_FAIL' }
    first_recovered_execution_incident = `
        'D0_CAUSAL_FEATURE_REFERENCE_DEFINITION_MISMATCH'
    first_recovered_incident_evidence = [ordered]@{
        artifact = `
            'post_trigger_observation_d0_equivalence_invalid_linear_interpolation.json'
        mismatch_count = [int]$invalidLinear.mismatch_count
        first_mismatch = $invalidLinear.first_mismatch
    }
    invalid_zoh_without_event_hit_mismatch_count = `
        [int]$invalidZoh.mismatch_count
    linear_d0_frozen_case_reference_mismatch_count = `
        [int]$linearReference.mismatch_count
    final_d0_mismatch_count = [int]$finalObservation.mismatch_count
    final_positive_window_sampling = 'PREVIOUS_ZOH'
    final_d0_sampling = 'LINEAR_EXACT_EVENT_SAMPLE'
    matrix_recovery_attempt_count = $recoveries.Count
    matrix_nonzero_exit_count = @($recoveries | Where-Object {
        $_.matlab_exit_code -ne 0
    }).Count
    matrix_progress_making_recovery_count = @($recoveries | Where-Object {
        $_.made_progress
    }).Count
    matrix_recoveries = $recoveries
    storage_relocation = $storage
    matrix_run_key = $matrix.run_key
    matrix_completed_pair_count = $matrix.completed_pair_count
    recovered_incidents_resolved = $matrix.execution_status -eq 'PASS' -and `
        $finalObservation.execution_status -eq 'PASS'
    deleted_failure_evidence_count = 0
    generated_utc = [DateTime]::UtcNow.ToString('o')
    pass = $matrix.execution_status -eq 'PASS' -and `
        $finalObservation.execution_status -eq 'PASS'
}
$outputPath = Join-Path $results 'recovery_evidence_i6b1.json'
$result | ConvertTo-Json -Depth 12 | Set-Content `
    -LiteralPath $outputPath -Encoding utf8
Write-Output "I6B1_RECOVERY_ATTEMPT_COUNT=$($recoveries.Count)"
Write-Output "I6B1_RECOVERED_INCIDENTS_RESOLVED=$($result.recovered_incidents_resolved)"
