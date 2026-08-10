[CmdletBinding()]
param(
    [ValidateRange(10, 300)]
    [int]$PollSeconds = 60,
    [ValidateRange(1, 72)]
    [int]$MaximumWaitHours = 24,
    [string]$RuntimeRoot = `
        'F:\DigitalCOTTemp\zengruize\i6b1_after_matrix'
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$verification = (Resolve-Path $PSScriptRoot).Path
$results = Join-Path $repo 'results\ton_post_trigger_i6b1'
$progressPath = `
    'E:\DigitalCOTCache\i6b1\case_bank\matrix_d554fc8c2b39ee86\progress.json'
$RuntimeRoot = [IO.Path]::GetFullPath($RuntimeRoot)
$statusPath = Join-Path $RuntimeRoot 'status.json'
$driverLog = Join-Path $RuntimeRoot 'driver.log'
$postStdout = Join-Path $results 'ton_post_trigger_i6b1.log'
$postStderr = Join-Path $results 'ton_post_trigger_i6b1.err.log'
$refreshStdout = Join-Path $RuntimeRoot 'report_refresh.out.log'
$refreshStderr = Join-Path $RuntimeRoot 'report_refresh.err.log'
$tempRoot = Join-Path $RuntimeRoot 'temp'
New-Item -ItemType Directory -Force -Path $RuntimeRoot, $tempRoot | `
    Out-Null
$env:TEMP = $tempRoot
$env:TMP = $tempRoot

function Write-DriverStatus {
    param(
        [Parameter(Mandatory)][string]$Phase,
        [Parameter(Mandatory)][string]$ExecutionStatus,
        [string]$Detail = '',
        [int]$CompletedPairs = 0
    )
    $value = [ordered]@{
        schema_version = 'i6b1.after_matrix_driver.v1'
        phase = $Phase
        execution_status = $ExecutionStatus
        detail = $Detail
        completed_pair_count = $CompletedPairs
        expected_pair_count = 1960
        matrix_run_key = `
            'd554fc8c2b39ee86dd4f537c7f745de80b277dd97a84c1e45305f1361e6e5ffd'
        process_id = $PID
        repo = $repo
        generated_utc = [DateTime]::UtcNow.ToString('o')
    }
    $statusTemporary = "$statusPath.tmp_$PID"
    try {
        $value | ConvertTo-Json -Depth 5 | Set-Content `
            -LiteralPath $statusTemporary -Encoding utf8
        Move-Item -LiteralPath $statusTemporary -Destination $statusPath `
            -Force
    }
    finally {
        Remove-Item -LiteralPath $statusTemporary -Force `
            -ErrorAction SilentlyContinue
    }
    Add-Content -LiteralPath $driverLog -Encoding utf8 -Value `
        (($value | ConvertTo-Json -Compress) + "`n")
}

function Read-MatrixProgress {
    if (-not (Test-Path -LiteralPath $progressPath -PathType Leaf)) {
        return $null
    }
    try {
        return Get-Content -LiteralPath $progressPath -Raw | `
            ConvertFrom-Json
    }
    catch {
        return $null
    }
}

function Test-MatrixWatchdogRunning {
    return @(
        Get-CimInstance Win32_Process | Where-Object {
            $_.CommandLine -match `
                'run_resumable_post_trigger_matrix_i6b1|run_post_trigger_ton_matrix_i6b1'
        }
    ).Count -gt 0
}

function Invoke-MatlabBatch {
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string]$Stdout,
        [Parameter(Mandatory)][string]$Stderr
    )
    $matlab = (Get-Command matlab -ErrorAction Stop).Source
    $batchArgument = '"' + $Command.Replace('"', '\"') + '"'
    $process = Start-Process -FilePath $matlab `
        -ArgumentList @('-batch', $batchArgument) `
        -WorkingDirectory $repo -WindowStyle Hidden -Wait -PassThru `
        -RedirectStandardOutput $Stdout -RedirectStandardError $Stderr
    return $process.ExitCode
}

try {
    $deadline = [DateTime]::UtcNow.AddHours($MaximumWaitHours)
    while ($true) {
        $progress = Read-MatrixProgress
        $completed = if ($null -eq $progress) {
            0
        } else { [int]$progress.completed_pair_count }
        if ($null -ne $progress -and $completed -eq 1960 -and `
                [bool]$progress.pass -and `
                $progress.execution_status -eq 'PASS') {
            break
        }
        if ([DateTime]::UtcNow -ge $deadline) {
            throw "Matrix wait exceeded $MaximumWaitHours hours at $completed/1960."
        }
        if (-not (Test-MatrixWatchdogRunning)) {
            throw "Matrix watchdog stopped before PASS at $completed/1960."
        }
        Write-DriverStatus -Phase 'WAIT_MATRIX' `
            -ExecutionStatus 'IN_PROGRESS' `
            -Detail 'Waiting for content-addressed matrix PASS.' `
            -CompletedPairs $completed
        Start-Sleep -Seconds $PollSeconds
    }

    Write-DriverStatus -Phase 'POSTPROCESS' `
        -ExecutionStatus 'IN_PROGRESS' -CompletedPairs 1960
    $repoMatlab = $repo.Replace('\', '/')
    $verificationMatlab = $verification.Replace('\', '/')
    $postCommand = "cd('$repoMatlab'); " + `
        "addpath('$verificationMatlab'); " + `
        "run_post_trigger_i6b1(RunStatic=true," + `
        "RebuildObservationAggregate=false,AggregateMatrix=true," + `
        "GenerateReport=true);"
    $postExit = Invoke-MatlabBatch -Command $postCommand `
        -Stdout $postStdout -Stderr $postStderr
    if ($postExit -ne 0) {
        throw "Post-trigger aggregate validation exited $postExit."
    }

    Write-DriverStatus -Phase 'ACCEPTANCE_GATE' `
        -ExecutionStatus 'IN_PROGRESS' -CompletedPairs 1960
    $finalSummaryPath = Join-Path $results `
        'ton_post_trigger_i6b1_summary.json'
    if (-not (Test-Path -LiteralPath $finalSummaryPath -PathType Leaf)) {
        throw 'Post-trigger final validation summary is missing.'
    }
    $finalSummary = Get-Content -Raw -LiteralPath $finalSummaryPath | `
        ConvertFrom-Json
    $acceptancePass = `
        $finalSummary.execution_status -eq 'PASS' -and `
        $finalSummary.acceptance_state -eq 'PASS' -and `
        [int]$finalSummary.false_safe_count -eq 0 -and `
        [int]$finalSummary.group_leakage -eq 0 -and `
        [int]$finalSummary.alias_leakage -eq 0 -and `
        [int]$finalSummary.future_posthoc_online_feature_count -eq 0 -and `
        $finalSummary.dataset_readiness -eq 'READY_FOR_VALUE_LEARNING'
    Add-Content -LiteralPath $driverLog -Encoding utf8 -Value `
        (($finalSummary | ConvertTo-Json -Compress -Depth 8) + "`n")
    if (-not $acceptancePass) {
        throw ('Formal acceptance gate failed: execution={0}, ' + `
            'acceptance={1}, false_safe={2}, group_leakage={3}, ' + `
            'alias_leakage={4}, future_feature={5}, dataset={6}.') -f `
            $finalSummary.execution_status, `
            $finalSummary.acceptance_state, `
            $finalSummary.false_safe_count, `
            $finalSummary.group_leakage, `
            $finalSummary.alias_leakage, `
            $finalSummary.future_posthoc_online_feature_count, `
            $finalSummary.dataset_readiness
    }

    Write-DriverStatus -Phase 'FULL_REGRESSION' `
        -ExecutionStatus 'IN_PROGRESS' -CompletedPairs 1960
    $regressionScript = Join-Path $verification `
        'run_final_regression_i6b1.ps1'
    $regressionOutput = @(& pwsh -NoProfile -File $regressionScript 2>&1)
    $regressionExit = $LASTEXITCODE
    $regressionOutput | Add-Content -LiteralPath $driverLog -Encoding utf8
    if ($regressionExit -ne 0) {
        throw "Final regression exited $regressionExit."
    }

    Write-DriverStatus -Phase 'REPORT_REFRESH' `
        -ExecutionStatus 'IN_PROGRESS' -CompletedPairs 1960
    $refreshCommand = "cd('$repoMatlab'); " + `
        "addpath('$verificationMatlab'); " + `
        "validate_post_trigger_i6b1(); " + `
        "generate_post_trigger_i6b1_report();"
    $refreshExit = Invoke-MatlabBatch -Command $refreshCommand `
        -Stdout $refreshStdout -Stderr $refreshStderr
    Get-Content -LiteralPath $refreshStdout -ErrorAction SilentlyContinue | `
        Add-Content -LiteralPath $postStdout -Encoding utf8
    Get-Content -LiteralPath $refreshStderr -ErrorAction SilentlyContinue | `
        Add-Content -LiteralPath $postStderr -Encoding utf8
    if ($refreshExit -ne 0) {
        throw "Final report refresh exited $refreshExit."
    }

    Write-DriverStatus -Phase 'SHA256' `
        -ExecutionStatus 'IN_PROGRESS' -CompletedPairs 1960
    $shaScript = Join-Path $verification 'generate_i6b1_sha256.ps1'
    $shaOutput = @(& pwsh -NoProfile -File $shaScript 2>&1)
    $shaExit = $LASTEXITCODE
    $shaOutput | Add-Content -LiteralPath $driverLog -Encoding utf8
    if ($shaExit -ne 0 -or `
            ($shaOutput -match '^I6B1_SHA256_VERIFY=PASS$').Count -eq 0) {
        throw "SHA256 generation/verification exited $shaExit."
    }

    Write-DriverStatus -Phase 'READY_TO_COMMIT' `
        -ExecutionStatus 'PASS' `
        -Detail 'All formal execution, regression, report, and worktree SHA stages passed.' `
        -CompletedPairs 1960
}
catch {
    $progress = Read-MatrixProgress
    $completed = if ($null -eq $progress) {
        0
    } else { [int]$progress.completed_pair_count }
    Write-DriverStatus -Phase 'STOPPED' `
        -ExecutionStatus 'IMPLEMENTATION_FAIL' `
        -Detail $_.Exception.Message -CompletedPairs $completed
    throw
}
