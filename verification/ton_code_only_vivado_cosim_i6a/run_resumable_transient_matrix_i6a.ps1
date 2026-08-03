param(
    [string]$LegacyRunKey = "",
    [int]$MaximumAttempts = 24,
    [int]$MaximumNoProgressAttempts = 3,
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
if (-not [string]::IsNullOrWhiteSpace($LegacyRunKey) -and
        $LegacyRunKey -notmatch '^[0-9a-fA-F]{64}$') {
    throw "LegacyRunKey must be exactly 64 hexadecimal digits."
}

$results = Join-Path $ProjectRoot "results\ton_code_only_vivado_cosim_i6a"
$logs = Join-Path $results "logs"
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$timestamp = [DateTimeOffset]::UtcNow.ToString("yyyyMMddTHHmmssfffZ")
$statusPath = Join-Path $logs "resumable_matrix_${timestamp}_status.json"
$matlab = "D:\MATLAB\bin\matlab.exe"
$started = [DateTimeOffset]::UtcNow
$attemptRows = @()
$runKey = ""
$noProgressAttempts = 0

function Get-MatrixProgress {
    param([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) {
        return $null
    }
    $path = Join-Path $results ("case_bank\transient_" +
        $Key.Substring(0, 16) + "\progress.json")
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }
    return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

function Get-CompletedCount {
    param($Progress)
    if ($null -eq $Progress) {
        return 0
    }
    return [int]$Progress.completed_pair_count
}

function Write-RunnerStatus {
    param(
        [string]$ExecutionStatus,
        [string]$FirstExecutionFailure,
        [string]$Detail,
        [int]$ExitCode
    )
    $artifact = [ordered]@{
        schema_version = "i6a.resumable_matrix_runner.v1"
        execution_status = $ExecutionStatus
        first_execution_failure = $FirstExecutionFailure
        legacy_run_key = $LegacyRunKey
        destination_run_key = $runKey
        maximum_attempts = $MaximumAttempts
        maximum_no_progress_attempts = $MaximumNoProgressAttempts
        temp_root = $env:TEMP
        attempts = $attemptRows
        detail = $Detail
        exit_code = $ExitCode
        started_utc = $started.ToString("o")
        finished_utc = [DateTimeOffset]::UtcNow.ToString("o")
        pass = ($ExecutionStatus -eq "PASS")
    }
    [IO.File]::WriteAllText(
        $statusPath,
        ($artifact | ConvertTo-Json -Depth 8) + "`n",
        [Text.UTF8Encoding]::new($false))
}

try {
    if (-not (Test-Path -LiteralPath $matlab -PathType Leaf)) {
        throw "MATLAB executable is missing: $matlab"
    }
    $rootForward = $ProjectRoot.Replace('\', '/')
    for ($attempt = 1; $attempt -le $MaximumAttempts; $attempt++) {
        $before = Get-CompletedCount (Get-MatrixProgress $runKey)
        $attemptToken = "{0:D2}" -f $attempt
        $stdout = Join-Path $logs `
            "formal_resume_${timestamp}_attempt_${attemptToken}_stdout.log"
        $stderr = Join-Path $logs `
            "formal_resume_${timestamp}_attempt_${attemptToken}_stderr.log"
        if ([string]::IsNullOrWhiteSpace($LegacyRunKey)) {
            $validatorCall = "validate_ton_transient_matrix_i6a();"
        } else {
            $validatorCall = "validate_ton_transient_matrix_i6a(" +
                "LegacyRunKey='$LegacyRunKey');"
        }
        $batch = @"
cd('$rootForward');
addpath(fullfile(pwd,'verification','ton_code_only_vivado_cosim_i6a'));
$validatorCall
"@ -replace "`r?`n", " "

        & $matlab -batch $batch 1> $stdout 2> $stderr
        $matlabExit = $LASTEXITCODE
        $stdoutText = $(if (Test-Path -LiteralPath $stdout) {
            Get-Content -LiteralPath $stdout -Raw
        } else { "" })
        $stderrText = $(if (Test-Path -LiteralPath $stderr) {
            Get-Content -LiteralPath $stderr -Raw
        } else { "" })
        $matches = [regex]::Matches(
            $stdoutText, 'I6A_TRANSIENT_RUN_KEY=([0-9a-fA-F]{64})')
        if ($matches.Count -gt 0) {
            $runKey = $matches[$matches.Count - 1].Groups[1].Value.ToLowerInvariant()
        }
        if ([string]::IsNullOrWhiteSpace($runKey)) {
            throw "Transient validator did not report a destination run key."
        }

        $progress = Get-MatrixProgress $runKey
        $after = Get-CompletedCount $progress
        $summaryPath = Join-Path $results "ton_transient_matrix_summary.json"
        $summary = $null
        if (Test-Path -LiteralPath $summaryPath -PathType Leaf) {
            $candidate = Get-Content -LiteralPath $summaryPath -Raw |
                ConvertFrom-Json
            if ([string]$candidate.run_key -eq $runKey) {
                $summary = $candidate
            }
        }
        $accessViolation = ($stdoutText + "`n" + $stderrText) -match
            '(?i)(0xc0000005|access violation)'
        $attemptRows += [ordered]@{
            attempt = $attempt
            destination_run_key = $runKey
            completed_before = $before
            completed_after = $after
            matlab_exit_code = $matlabExit
            access_violation = $accessViolation
            stdout_log = [IO.Path]::GetRelativePath(
                $ProjectRoot, $stdout).Replace('\', '/')
            stderr_log = [IO.Path]::GetRelativePath(
                $ProjectRoot, $stderr).Replace('\', '/')
        }

        if ($matlabExit -eq 0 -and $null -ne $summary -and
                $summary.execution_status -eq "PASS" -and
                [bool]$summary.pass -and
                [int]$summary.pair_count -eq 1960) {
            break
        }
        if ($null -ne $summary -and
                [string]$summary.error_identifier -eq
                'Simulink:dialog:ParameterCrossValidationFailure') {
            throw "Deterministic load-profile parameter validation failed."
        }
        if ($after -gt $before) {
            $noProgressAttempts = 0
        } else {
            $noProgressAttempts++
        }
        if ($noProgressAttempts -ge $MaximumNoProgressAttempts) {
            throw "Transient matrix made no progress for $noProgressAttempts consecutive attempts."
        }
        if ($attempt -eq $MaximumAttempts) {
            throw "Transient matrix exhausted $MaximumAttempts attempts."
        }
        Start-Sleep -Seconds 5
    }

    $matrixSummary = Get-Content -LiteralPath (
        Join-Path $results "ton_transient_matrix_summary.json") -Raw |
        ConvertFrom-Json
    if ($matrixSummary.execution_status -ne "PASS" -or
            -not [bool]$matrixSummary.pass -or
            [int]$matrixSummary.pair_count -ne 1960 -or
            [string]$matrixSummary.run_key -ne $runKey) {
        throw "Formal matrix did not satisfy its final PASS gate."
    }

    $postStdout = Join-Path $logs `
        "post_matrix_${timestamp}_stdout.log"
    $postStderr = Join-Path $logs `
        "post_matrix_${timestamp}_stderr.log"
    $postBatch = @"
cd('$rootForward');
addpath(fullfile(pwd,'verification','ton_code_only_vivado_cosim_i6a'));
run_ton_code_only_vivado_i6a(AggregateOnly=true,RunFinalRegression=true);
"@ -replace "`r?`n", " "
    & $matlab -batch $postBatch 1> $postStdout 2> $postStderr
    $postExit = $LASTEXITCODE
    if ($postExit -ne 0) {
        throw "Ordered post-matrix validation exited with code $postExit."
    }

    $projectSummary = Get-Content -LiteralPath (
        Join-Path $results "ton_code_only_vivado_summary.json") -Raw |
        ConvertFrom-Json
    $regression = Get-Content -LiteralPath (
        Join-Path $results "final_full_regression.json") -Raw |
        ConvertFrom-Json
    if ($projectSummary.execution_status -ne "PASS" -or
            -not [bool]$projectSummary.pass -or
            [string]$projectSummary.TON_CODE_ONLY_VIVADO_AI_READINESS -ne
                "PASS" -or
            [int]$regression.FULL_REGRESSION_PASS -ne 1 -or
            -not [bool]$regression.pass) {
        throw "Post-matrix scientific acceptance or final regression gate failed."
    }
    Write-RunnerStatus -ExecutionStatus "PASS" `
        -FirstExecutionFailure "NONE" -Detail `
        "Matrix, ordered post-matrix validation, and final regression passed." `
        -ExitCode 0
    exit 0
}
catch {
    $message = $_.Exception.Message
    Write-RunnerStatus -ExecutionStatus "IMPLEMENTATION_FAIL" `
        -FirstExecutionFailure "RESUMABLE_MATRIX_RUNNER_FAIL" `
        -Detail $message -ExitCode 1
    exit 1
}
