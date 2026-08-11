[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$resultsDir = Join-Path $repoRoot 'results\ton_prospective_validation_i6b4'
$driverLog = Join-Path $resultsDir 'formal_matrix_driver_i6b4.log'
$statusPath = Join-Path $resultsDir 'formal_matrix_driver_status_i6b4.json'
$tempRoot = 'F:\DigitalCOTTemp\zengruize\i6b4_runtime\temp'
$matlab = (Get-Command matlab -ErrorAction Stop).Source

function Write-AtomicJson {
    param(
        [Parameter(Mandatory)] [object] $Value,
        [Parameter(Mandatory)] [string] $Path
    )
    $temporary = "$Path.tmp_$PID"
    $Value | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $temporary -Encoding utf8
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

if (-not (Test-Path -LiteralPath $resultsDir)) {
    New-Item -ItemType Directory -Path $resultsDir | Out-Null
}
if (-not (Test-Path -LiteralPath $tempRoot)) {
    New-Item -ItemType Directory -Path $tempRoot | Out-Null
}

$active = Get-CimInstance Win32_Process | Where-Object {
    $_.Name -match '^MATLAB\.exe$' -and
    $_.CommandLine -like '*run_prospective_matrix_i6b4*' -and
    $null -ne (Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue)
}
if ($active) {
    $processes = $active | Select-Object ProcessId, CreationDate, CommandLine
    Write-AtomicJson -Value ([ordered]@{
        schema_version = 'i6b4.formal_matrix_driver.v1'
        execution_status = 'RUNNING'
        first_execution_failure = 'NONE'
        duplicate_launch_prevented = $true
        active_processes = $processes
        updated_utc = [DateTime]::UtcNow.ToString('o')
    }) -Path $statusPath
    throw 'An i6B-4 prospective matrix MATLAB process is already active.'
}

$head = (git -C $repoRoot rev-parse HEAD).Trim()
$branch = (git -C $repoRoot branch --show-current).Trim()
$batchCommand = "cd('F:/DigitalCOTTemp/zengruize/i6b4_prospective_validation'); addpath('verification/ton_prospective_validation_i6b4'); run_prospective_matrix_i6b4();"

Write-AtomicJson -Value ([ordered]@{
    schema_version = 'i6b4.formal_matrix_driver.v1'
    execution_status = 'RUNNING'
    first_execution_failure = 'NONE'
    driver_pid = $PID
    branch = $branch
    head = $head
    expected_pair_count = 1680
    driver_log = $driverLog
    temp_root = $tempRoot
    started_utc = [DateTime]::UtcNow.ToString('o')
    updated_utc = [DateTime]::UtcNow.ToString('o')
}) -Path $statusPath

$env:TEMP = $tempRoot
$env:TMP = $tempRoot
$exitCode = 1
Push-Location $repoRoot
try {
    "I6B4_FORMAL_MATRIX_DRIVER_START_UTC=$([DateTime]::UtcNow.ToString('o'))" |
        Tee-Object -FilePath $driverLog -Append
    & $matlab -batch $batchCommand 2>&1 | Tee-Object -FilePath $driverLog -Append
    $exitCode = $LASTEXITCODE
}
finally {
    Pop-Location
}

$summaryPath = Join-Path $resultsDir 'prospective_matrix_summary.json'
$summary = $null
if (Test-Path -LiteralPath $summaryPath) {
    $summary = Get-Content -Raw -LiteralPath $summaryPath | ConvertFrom-Json
}
$pass = $exitCode -eq 0 -and $null -ne $summary -and
    $summary.execution_status -eq 'PASS' -and
    [int]$summary.completed_pair_count -eq 1680

Write-AtomicJson -Value ([ordered]@{
    schema_version = 'i6b4.formal_matrix_driver.v1'
    execution_status = $(if ($pass) { 'PASS' } else { 'IMPLEMENTATION_FAIL' })
    first_execution_failure = $(if ($pass) { 'NONE' } else { 'FORMAL_MATRIX_DRIVER_OR_GATE_FAIL' })
    driver_pid = $PID
    branch = $branch
    head = $head
    expected_pair_count = 1680
    completed_pair_count = $(if ($null -ne $summary) { [int]$summary.completed_pair_count } else { 0 })
    matlab_exit_code = $exitCode
    driver_log = $driverLog
    summary_path = $summaryPath
    pass = $pass
    updated_utc = [DateTime]::UtcNow.ToString('o')
}) -Path $statusPath

exit $exitCode
